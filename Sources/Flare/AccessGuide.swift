import AppKit
import SwiftUI

/// Opens the Accessibility settings and floats Flare's icon next to them, ready to drag into the list
@MainActor
final class AccessGuide {
    private var panel: NSPanel?
    private var timer: Timer?
    private var onGranted: (() -> Void)?

    private static let settings = "com.apple.systempreferences"

    func show(onGranted: @escaping () -> Void) {
        self.onGranted = onGranted
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
        guard panel == nil else { return }
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        let view = NSHostingView(rootView: AccessGuideView())
        panel.contentView = view
        panel.setContentSize(view.fittingSize)
        self.panel = panel
        // follows the settings window while it is open, and stops once access is on
        timer = Timer.scheduledTimer(withTimeInterval: 1 / 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.follow() }
        }
    }

    func close() {
        timer?.invalidate()
        timer = nil
        panel?.close()
        panel = nil
    }

    private func follow() {
        if AXIsProcessTrusted() {
            close()
            onGranted?()
            return
        }
        guard let panel else { return }
        guard let window = Self.settingsFrame(), let screen = NSScreen.screens.first(where: { $0.frame.intersects(window) }) else {
            panel.orderOut(nil)
            return
        }
        panel.setFrameOrigin(Self.origin(for: panel.frame.size, below: window, in: screen.visibleFrame))
        if !panel.isVisible { panel.orderFrontRegardless() }
    }

    /// Under the list on the right side of the window, or over its bottom edge when there is no room below
    nonisolated static func origin(for size: CGSize, below window: CGRect, in screen: CGRect) -> CGPoint {
        let sidebar: CGFloat = 215
        let x = window.minX + sidebar + (window.width - sidebar - size.width) / 2
        return CGPoint(x: min(max(x, screen.minX), screen.maxX - size.width),
                       y: max(window.minY - size.height - 10, screen.minY + 10))
    }

    /// Window positions are readable without any permission
    private static func settingsFrame() -> CGRect? {
        guard let pid = NSRunningApplication.runningApplications(withBundleIdentifier: settings).first?.processIdentifier,
              let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]],
              let window = windows.first(where: { $0[kCGWindowOwnerPID as String] as? pid_t == pid && $0[kCGWindowLayer as String] as? Int == 0 }),
              let bounds = window[kCGWindowBounds as String] as? NSDictionary,
              let frame = CGRect(dictionaryRepresentation: bounds),
              let primary = NSScreen.screens.first else { return nil }
        // the window list counts down from the top of the primary screen, AppKit up from its bottom
        return CGRect(x: frame.minX, y: primary.frame.maxY - frame.maxY, width: frame.width, height: frame.height)
    }
}

struct AccessGuideView: View {
    @State private var lifted = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 14) {
            AppIconDragSource()
                .frame(width: 56, height: 56)
                .offset(y: lifted ? -4 : 2)
            VStack(alignment: .leading, spacing: 2) {
                Text("Drag Flare into the list above").font(.system(size: 14, weight: .semibold))
                Text("That turns it on.").font(.system(size: 12)).foregroundStyle(.secondary)
            }
            Image(systemName: "arrow.up")
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(Color.flare)
                .offset(y: lifted ? -4 : 2)
                .accessibilityHidden(true)
        }
        .padding(.leading, 14)
        .padding(.trailing, 22)
        .padding(.vertical, 12)
        .glassEffect(.regular, in: .rect(cornerRadius: 22))
        .padding(12)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 0.9).repeatForever()) { lifted = true }
        }
    }
}

/// Flare's icon as a file that System Settings accepts, which SwiftUI's own dragging does not provide
private struct AppIconDragSource: NSViewRepresentable {
    func makeNSView(context: Context) -> DragView { DragView() }
    func updateNSView(_ view: DragView, context: Context) {}

    final class DragView: NSImageView, NSDraggingSource {
        init() {
            super.init(frame: .zero)
            image = NSApp.applicationIconImage
            imageScaling = .scaleProportionallyUpOrDown
            setAccessibilityLabel("Flare")
            setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        }

        required init?(coder: NSCoder) { nil }

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) {}
        override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }

        override func mouseDragged(with event: NSEvent) {
            guard alphaValue == 1 else { return }
            let item = NSDraggingItem(pasteboardWriter: Bundle.main.bundleURL as NSURL)
            item.setDraggingFrame(bounds, contents: image)
            beginDraggingSession(with: [item], event: event, source: self)
            alphaValue = 0.25
        }

        func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation { .copy }
        func draggingSession(_ session: NSDraggingSession, endedAt point: NSPoint, operation: NSDragOperation) { alphaValue = 1 }
    }
}
