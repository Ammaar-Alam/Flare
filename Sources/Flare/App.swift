import AppKit
import ServiceManagement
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
    private let settings = Settings()
    private let windows = Windows()
    private let updates = Updates()
    private let guide = AccessGuide()
    private lazy var library = Library(catalog: Item.catalog(for: settings.current.language), folder: .applicationSupportDirectory.appending(path: "Flare"))
    private lazy var typing = Typing(search: library.search)
    private lazy var popup = Popup { [typing] item in typing.perform { $0.insert(item) } } onBrowse: { [typing] in typing.perform { $0.browse() } }
    private var statusItem: NSStatusItem!
    private var focus: Focus?
    private var paste: Paste?

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = .menuBarMark
        statusItem.menu = menu()
        NSApp.mainMenu = .editing
        connect()
        updates.start()
        startTyping()
        // access was turned on or off, readable a moment later
        DistributedNotificationCenter.default().addObserver(forName: .init("com.apple.accessibility.api"), object: nil, queue: .main) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self?.startTyping() }
        }
        if !AXIsProcessTrusted() || offersRocket { showWelcome() }
    }

    func applicationWillTerminate(_ notification: Notification) { Clipboard.settle() }

    private var offersRocket: Bool { RocketImport.isAvailable && !settings.current.hasOfferedRocket }

    /// Opening Flare again is the way back in when its menu bar icon is hidden
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        startTyping()
        if AXIsProcessTrusted() { showPreferences() } else { showWelcome() }
        return false
    }

    // MARK: connections

    private func connect() {
        library.onChange = { [typing] search in typing.perform { $0.search = search } }
        settings.onChange = { [weak self] old in self?.apply(replacing: old) }
        typing.onMatches = { [popup] matches, selected in popup.show(matches, selected: selected) }
        typing.onTrigger = { [settings] answer in answer(!Focus.isOn(settings.current.disabledWebsites)) }
        typing.select = Focus.select
        typing.destination = Focus.destination
        typing.onInsert = { [library, settings] item, text in
            // an alert here would interrupt typing
            do { try library.recordUse(of: item.id) } catch { NSLog("Could not save use counts: %@", error.localizedDescription) }
            if settings.current.copiesToClipboard, let text, let contents = item.clipboardContents(as: text) { Clipboard.copy(contents) }
        }
        typing.onPaste = { [weak self, settings] paste in
            self?.paste = paste
            guard let contents = paste.item.clipboardContents(as: paste.text), !paste.isCancelled() else { return paste.done() }
            guard settings.current.copiesToClipboard else { return Clipboard.lend(contents, press: paste.press, onDone: paste.done) }
            if Clipboard.copy(contents) { paste.press() }
            paste.done()
        }
        typing.onBrowse = { [weak self] query in self?.showBrowser(searching: query) }
        apply()
    }

    private func apply(replacing old: Preferences? = nil) {
        let preferences = settings.current
        NSApp.appearance = preferences.theme.appearance
        statusItem.isVisible = preferences.showsMenuBarIcon
        popup.preferences = preferences
        updates.includesBetas = preferences.includesBetas
        focus?.disabledApps = preferences.disabledApps
        typing.perform { $0.preferences = preferences }
        if let old, old.language != preferences.language { library.catalog = Item.catalog(for: preferences.language) }
    }

    /// Does nothing until Accessibility is on
    private func startTyping() {
        guard AXIsProcessTrusted() else { return }
        typing.start()
        guard focus == nil else { return }
        focus = Focus(disabledApps: settings.current.disabledApps) { [weak self, typing] isAllowed in
            // before the clipboard goes back, or Command-V could paste that
            self?.paste?.cancel()
            typing.perform {
                $0.isPaused = !isAllowed
                $0.reset()
            }
            Clipboard.settle()
        }
    }

    // MARK: windows

    private func menu() -> NSMenu {
        let menu = NSMenu()
        func add(_ title: String, _ action: Selector, _ key: String = "", to target: AnyObject? = nil) {
            menu.addItem(withTitle: title, action: action, keyEquivalent: key).target = target ?? self
        }
        add("Browse & Search…", #selector(browse))
        add("Stats…", #selector(showStats))
        add("Preferences…", #selector(showPreferences), ",")
        menu.addItem(.separator())
        add("Check for Updates…", #selector(Updates.check), to: updates)
        add("Help & Feedback…", #selector(openHelp))
        menu.addItem(.separator())
        add("Quit Flare", #selector(NSApplication.terminate(_:)), "q", to: NSApp)
        return menu
    }

    @objc private func browse() { showBrowser(searching: "") }

    @objc private func openHelp() { NSWorkspace.shared.open(URL(string: "https://github.com/Ammaar-Alam/Flare")!) }

    @objc private func showStats() {
        windows.show("Stats") { NSHostingController(rootView: StatsView(library: library, settings: settings)) }
    }

    @objc private func showPreferences() {
        windows.show("Preferences") { [settings, library] in
            PreferencesController(settings: settings, importRocket: { settings.importRocket(into: library) })
        }
    }

    private func showBrowser(searching query: String) {
        // starts over, so it searches for what was just typed
        if !query.isEmpty { windows.close("Browse") }
        windows.show("Browse") { $0.styleMask.insert(.resizable) } content: {
            let host = NSHostingController(rootView: BrowseView(library: library, settings: settings, query: query))
            host.sceneBridgingOptions = .toolbars
            return host
        }
    }

    private func showWelcome() {
        windows.close("Welcome")
        let step: WelcomeView.Step = !AXIsProcessTrusted() ? .access : offersRocket ? .rocket : .ready
        windows.show("Welcome") {
            $0.styleMask.insert(.fullSizeContentView)
            $0.titlebarAppearsTransparent = true
            $0.titleVisibility = .hidden
            $0.isMovableByWindowBackground = true
        } content: {
            NSHostingController(rootView: WelcomeView(step: step, settings: settings, allow: { [self] in
                guide.show { [self] in
                    startTyping()
                    showWelcome()
                }
            }, importRocket: { [settings, library] in
                settings.importRocket(into: library)
            }, skipRocket: { [settings] in
                settings.current.hasOfferedRocket = true
            }, finish: { [windows] in
                windows.close("Welcome")
            }))
        } onClose: { [guide] in
            guide.close()
        }
    }
}

/// Shows what went wrong instead of failing silently
@MainActor
func report(_ work: () throws -> Void) {
    do { try work() } catch { NSAlert(error: error).runModal() }
}

extension Settings {
    @MainActor
    /// Returns how many uses came along, nil when it failed
    func importRocket(into library: Library) -> Int? {
        var count: Int?
        report {
            let rocket = try RocketImport(search: library.search)
            try library.merge(uses: rocket.uses, shortcuts: rocket.shortcuts)
            var imported = RocketImport.preferences(current)
            imported.hasOfferedRocket = true
            current = imported
            RocketImport.quitRocket()
            count = rocket.uses.values.reduce(0, +)
            if RocketImport.opensAtLogin, SMAppService.mainApp.status != .enabled { try SMAppService.mainApp.register() }
        }
        return count
    }
}

extension Preferences.Theme {
    var appearance: NSAppearance? {
        switch self {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }
}

private extension Item {
    static func catalog(for language: Preferences.Language) -> [Item] {
        let isFrench = language == .french || language == .system && Locale.preferredLanguages.first?.hasPrefix("fr") == true
        guard let url = Bundle.main.url(forResource: isFrench ? "catalog-fr" : "catalog-en", withExtension: "tsv"), let items = try? catalog(at: url) else {
            fatalError("The emoji list is missing from the app")
        }
        return items
    }
}

private extension NSMenu {
    /// Never visible, but text fields and windows get their shortcuts from it
    static var editing: NSMenu {
        let edit = NSMenu()
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        edit.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        let app = NSMenu()
        app.addItem(withTitle: "Quit Flare", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let main = NSMenu()
        main.addItem(withTitle: "Flare", action: nil, keyEquivalent: "").submenu = app
        main.addItem(withTitle: "Edit", action: nil, keyEquivalent: "").submenu = edit
        return main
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
