import AppKit
import SwiftUI

/// The app's windows, each open at most once and freed when it closes
@MainActor
final class Windows: NSObject, NSWindowDelegate {
    private var open: [String: (window: NSWindow, onClose: () -> Void)] = [:]

    /// Brings the window with this title forward, or makes it
    func show(_ title: String, configure: (NSWindow) -> Void = { _ in }, content: () -> NSViewController, onClose: @escaping () -> Void = {}) {
        if let window = open[title]?.window {
            window.makeKeyAndOrderFront(nil)
        } else {
            let window = NSWindow(contentViewController: content())
            window.styleMask = [.titled, .closable, .miniaturizable]
            window.title = title
            window.isReleasedWhenClosed = false
            window.delegate = self
            configure(window)
            window.center()
            open[title] = (window, onClose)
            window.makeKeyAndOrderFront(nil)
        }
        // a plain request can be refused while the person is in another app
        NSApp.activate(ignoringOtherApps: true)
    }

    /// Leaves a window with an open sheet alone, which may hold something unsaved
    func close(_ title: String) {
        guard let window = open[title]?.window, window.attachedSheet == nil else { return }
        window.close()
    }

    func windowWillClose(_ notification: Notification) {
        guard let title = open.first(where: { $0.value.window === notification.object as? NSWindow })?.key else { return }
        // closing alone does not tell its views that they disappear
        open[title]?.window.contentViewController = nil
        open.removeValue(forKey: title)?.onClose()
    }
}
