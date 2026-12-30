import AppKit
import SwiftUI

@main
struct FlareMain {
    @MainActor static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let guide = AccessGuide()
    private var statusItem: NSStatusItem!
    private var welcomeWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = .menuBarMark
        let menu = NSMenu()
        menu.addItem(withTitle: "Quit Flare", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        statusItem.menu = menu
        if !AXIsProcessTrusted() { showWelcome() }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showWelcome()
        return false
    }

    private func showWelcome() {
        let view = WelcomeView(isAllowed: AXIsProcessTrusted(), allow: { [weak self] in
            self?.guide.show { self?.showWelcome() }
        }, finish: { [weak self] in
            self?.welcomeWindow?.close()
        })
        if let host = welcomeWindow?.contentViewController as? NSHostingController<WelcomeView> {
            host.rootView = view
        } else {
            let window = NSWindow(contentViewController: NSHostingController(rootView: view))
            window.styleMask = [.titled, .closable, .fullSizeContentView]
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.title = "Flare"
            window.isMovableByWindowBackground = true
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.center()
            welcomeWindow = window
        }
        NSApp.activate()
        welcomeWindow?.makeKeyAndOrderFront(nil)
    }
}

extension AppDelegate: NSWindowDelegate {
    func windowWillClose(_ notification: Notification) {
        guide.close()
        welcomeWindow = nil
    }
}

private extension NSImage {
    /// The icon's colon and smile in one color, for the menu bar
    static let menuBarMark: NSImage = {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            let smile = NSBezierPath()
            smile.appendArc(withCenter: NSPoint(x: 6.5, y: 9), radius: 6.5, startAngle: -45, endAngle: 45)
            smile.lineWidth = 2
            smile.lineCapStyle = .round
            smile.stroke()
            for y in [6.5, 11.5] { NSBezierPath(ovalIn: NSRect(x: 4.8, y: y - 1.2, width: 2.4, height: 2.4)).fill() }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Flare"
        return image
    }()
}
