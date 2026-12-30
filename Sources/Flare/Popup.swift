import AppKit
import SwiftUI

/// The list of matches at the text cursor
@MainActor
final class Popup {
    private let onPick: (Item) -> Void
    private var panel: NSPanel?
    private var cursor: CGRect?

    init(onPick: @escaping (Item) -> Void) {
        self.onPick = onPick
    }

    func show(_ items: [Item], selected: Int) {
        guard !items.isEmpty else {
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
        host.rootView = PopupView(items: items, selected: selected, onPick: onPick)
        let size = PopupView.size(for: items.count)
        panel.setFrame(CGRect(origin: Self.origin(for: size, at: anchor, in: screen.visibleFrame), size: size), display: true)
        panel.orderFrontRegardless()
    }

    /// Under the cursor, or above it when there is no room below
    nonisolated static func origin(for size: CGSize, at cursor: CGRect, in screen: CGRect) -> CGPoint {
        let below = cursor.minY - size.height - 6
        return CGPoint(x: max(screen.minX, min(cursor.minX, screen.maxX - size.width)),
                       y: below >= screen.minY ? below : min(cursor.maxY + 6, screen.maxY - size.height))
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.level = .popUpMenu
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.contentView = NSHostingView(rootView: PopupView(items: [], selected: 0, onPick: onPick))
        return panel
    }
}

struct PopupView: View {
    let items: [Item]
    let selected: Int
    let onPick: (Item) -> Void

    private static let row: CGFloat = 30
    private static let inset: CGFloat = 6

    static func size(for count: Int) -> CGSize {
        CGSize(width: 260, height: CGFloat(count) * row + inset * 2)
    }

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                Button { onPick(item) } label: {
                    HStack(spacing: 10) {
                        Text(item.content)
                            .font(.system(size: 18))
                            .lineLimit(1)
                            .fixedSize(horizontal: item.content.count == 1, vertical: true)
                            .frame(minWidth: 24)
                        Text(item.shortcodes.first ?? item.name)
                            .font(.system(size: 13, weight: index == selected ? .semibold : .regular))
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 8)
                    .frame(height: Self.row)
                    .background(index == selected ? Color.flare.opacity(0.24) : .clear, in: .rect(cornerRadius: 8))
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(index == selected ? .isSelected : [])
            }
        }
        .padding(Self.inset)
        .glassEffect(.regular, in: .rect(cornerRadius: 14))
    }
}
