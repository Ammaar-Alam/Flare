import AppKit
import AVFAudio
import SwiftUI

/// The list of matches at the text cursor
@MainActor
final class Popup {
    var preferences = Preferences()
    private let onPick: (Item) -> Void
    private let onBrowse: () -> Void
    private var panel: NSPanel?
    private var cursor: CGRect?
    private lazy var speech = AVSpeechSynthesizer()

    init(onPick: @escaping (Item) -> Void, onBrowse: @escaping () -> Void) {
        self.onPick = onPick
        self.onBrowse = onBrowse
    }

    func show(_ matches: [Match], selected: Int) {
        guard !matches.isEmpty else {
            panel?.orderOut(nil)
            cursor = nil
            return
        }
        let panel = panel ?? makePanel()
        self.panel = panel
        // stays where it opened, or follows the pointer until the app shares its cursor
        cursor = cursor ?? Focus.cursor()
        let anchor = cursor ?? CGRect(origin: NSEvent.mouseLocation, size: .zero)
        guard let host = panel.contentView as? NSHostingView<PopupView>,
              let screen = NSScreen.screens.first(where: { $0.frame.intersects(anchor.insetBy(dx: -1, dy: -1)) }) ?? .main else { return }
        host.rootView = view(matches, selected: selected)
        let size = preferences.popupSize.frame(rows: matches.count)
        panel.setFrame(CGRect(origin: Self.origin(for: size, at: anchor, in: screen.visibleFrame), size: size), display: true)
        panel.orderFrontRegardless()
        speak(selected < matches.count ? matches[selected].item.name : PopupView.browse)
    }

    /// Under the cursor, or above it when there is no room below
    nonisolated static func origin(for size: CGSize, at cursor: CGRect, in screen: CGRect) -> CGPoint {
        let below = cursor.minY - size.height - 6
        return CGPoint(x: max(screen.minX, min(cursor.minX, screen.maxX - size.width)),
                       y: below >= screen.minY ? below : min(cursor.maxY + 6, screen.maxY - size.height))
    }

    /// VoiceOver does not follow a window that never takes the keyboard
    private func speak(_ name: String) {
        guard preferences.speaksWithVoiceOver, NSWorkspace.shared.isVoiceOverEnabled else { return }
        speech.stopSpeaking(at: .immediate)
        let words = AVSpeechUtterance(string: name)
        words.rate = Float(preferences.speechRate)
        speech.speak(words)
    }

    private func view(_ matches: [Match], selected: Int) -> PopupView {
        PopupView(matches: matches, selected: selected, tone: preferences.skinTone, size: preferences.popupSize, onPick: onPick, onBrowse: onBrowse)
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.level = .popUpMenu
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.contentView = NSHostingView(rootView: view([], selected: 0))
        return panel
    }
}

extension Preferences.PopupSize {
    var row: CGFloat { switch self { case .small: 24; case .regular: 30; case .large: 40 } }
    var text: CGFloat { switch self { case .small: 11; case .regular: 13; case .large: 16 } }
    var width: CGFloat { switch self { case .small: 220; case .regular: 260; case .large: 330 } }

    /// The browse row comes after the matches
    func frame(rows: Int) -> CGSize {
        CGSize(width: width, height: CGFloat(rows + 1) * row + PopupView.inset * 2)
    }
}

struct PopupView: View {
    static let inset: CGFloat = 6
    static let browse = "Browse all emoji"

    let matches: [Match]
    let selected: Int
    let tone: Int
    let size: Preferences.PopupSize
    let onPick: (Item) -> Void
    let onBrowse: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(matches.enumerated()), id: \.element.item.id) { index, match in
                row(index, action: { onPick(match.item) }) {
                    ItemGlyph(item: match.item, tone: tone, size: size.row * 0.6)
                    Text(match.shortcode)
                        .font(.system(size: size.text, weight: index == selected ? .semibold : .regular))
                        .truncationMode(.middle)
                    Spacer(minLength: 0)
                    if let word = match.word {
                        Text(word).font(.system(size: size.text - 1)).foregroundStyle(.secondary).fixedSize()
                    }
                }
            }
            row(matches.count, action: onBrowse) {
                Text("\(Self.browse)…").font(.system(size: size.text - 1)).foregroundStyle(.secondary)
                Spacer(minLength: 0)
            }
        }
        .lineLimit(1)
        .padding(Self.inset)
        .glassEffect(.regular, in: .rect(cornerRadius: 14))
    }

    private func row(_ index: Int, action: @escaping () -> Void, @ViewBuilder label: () -> some View) -> some View {
        Button(action: action) {
            HStack(spacing: 10, content: label)
                .padding(.horizontal, 8)
                .frame(height: size.row)
                .background(index == selected ? Color.flare.opacity(0.24) : .clear, in: .rect(cornerRadius: 8))
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(index == selected ? .isSelected : [])
    }
}

/// An item as a small picture: its emoji, symbol, image or the start of its text
struct ItemGlyph: View {
    let item: Item
    var tone = 0
    let size: CGFloat
    @State private var thumbnail: CGImage?

    var body: some View {
        switch item.kind {
        case .image:
            Group {
                if let thumbnail {
                    Image(thumbnail, scale: 1, label: Text(item.name)).resizable().scaledToFit()
                } else {
                    Color.clear
                }
            }
            .frame(width: size * 1.35, height: size * 1.35)
            .clipShape(.rect(cornerRadius: 3))
            .task(id: item.id) { thumbnail = item.file.flatMap(Self.thumbnail) }
        case .emoji, .symbol, .text:
            Text(item.toned(tone))
                .font(.system(size: item.content.count > 2 ? size * 0.72 : size))
                .lineLimit(1)
                .fixedSize(horizontal: item.content.count == 1, vertical: true)
                .frame(minWidth: size * 1.35)
        }
    }

    /// Small, so a large photo does not stay in memory
    private static func thumbnail(of file: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil) else { return nil }
        let options = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 160, kCGImageSourceCreateThumbnailWithTransform: true] as CFDictionary
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options)
    }
}
