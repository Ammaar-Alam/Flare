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
    private var library: Library!
    private var typing: Typing!
    private var popup: Popup!
    private var focus: Focus?

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = .menuBarMark
        let menu = NSMenu()
        menu.addItem(withTitle: "Quit Flare", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        statusItem.menu = menu
        loadLibrary()
        if AXIsProcessTrusted() { startTyping() } else { showWelcome() }
    }

    private func loadLibrary() {
        guard let url = Bundle.main.url(forResource: "catalog-en", withExtension: "tsv"), let catalog = try? Item.catalog(at: url) else {
            fatalError("The emoji list is missing from the app")
        }
        library = Library(catalog: catalog, folder: .applicationSupportDirectory.appending(path: "Flare"))
        typing = Typing(search: library.search)
        popup = Popup { [typing] item in typing?.perform { $0.insert(item) } }
        typing.onMatches = { [popup] items, selected in popup?.show(items, selected: selected) }
        typing.onInsert = { [library] item in
            do { try library?.recordUse(of: item.id) } catch { NSLog("Could not save use counts: %@", error.localizedDescription) }
        }
    }

    private func startTyping() {
        guard focus == nil else { return }
        typing.start()
        focus = Focus { [typing] isAllowed in
            typing?.perform {
                $0.reset()
                $0.isPaused = !isAllowed
            }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showWelcome()
        return false
    }

    private func showWelcome() {
        if AXIsProcessTrusted() { startTyping() }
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
            smile.move(to: NSPoint(x: 9, y: 16.5))
            smile.line(to: NSPoint(x: 11.1, y: 16.5))
            smile.curve(to: NSPoint(x: 11.1, y: 1.5), controlPoint1: NSPoint(x: 14.9, y: 12.5), controlPoint2: NSPoint(x: 14.9, y: 5.5))
            smile.line(to: NSPoint(x: 9, y: 1.5))
            smile.curve(to: NSPoint(x: 9, y: 16.5), controlPoint1: NSPoint(x: 12.2, y: 5.5), controlPoint2: NSPoint(x: 12.2, y: 12.5))
            smile.fill()
            for y in [5.8, 12.2] { NSBezierPath(ovalIn: NSRect(x: 3.6, y: y - 1.6, width: 3.2, height: 3.2)).fill() }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Flare"
        return image
    }()
}
