import AppKit
import Carbon

/// Where the person is typing, and whether Flare should act there
@MainActor
final class Focus: NSObject {
    /// Bundle identifiers of the apps to stay out of
    var disabledApps: [String] { didSet { moved() } }
    /// Called when the cursor may have moved to another place
    private let onMove: (_ isAllowed: Bool) -> Void
    private var clicks: [Any?] = []

    init(disabledApps: [String], onMove: @escaping (Bool) -> Void) {
        self.disabledApps = disabledApps
        self.onMove = onMove
        super.init()
        // an app that hangs must not hang Flare, for this and every element below it
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 0.1)
        // a swipe between full screen windows stays in the same app
        for name in [NSWorkspace.didActivateApplicationNotification, NSWorkspace.activeSpaceDidChangeNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(moved), name: name, object: nil)
        }
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(moved), name: .init(kTISNotifySelectedKeyboardInputSourceChanged as String), object: nil)
        let buttons: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        clicks = [
            NSEvent.addGlobalMonitorForEvents(matching: buttons) { [weak self] _ in self?.moved() },
            // Flare's own windows, but not the popup
            NSEvent.addLocalMonitorForEvents(matching: buttons) { [weak self] event in
                if event.window?.canBecomeKey == true { self?.moved() }
                return event
            }
        ]
        moved()
    }

    @objc private func moved() {
        let app = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? ""
        onMove(!disabledApps.contains(app) && !Self.isComposing)
    }

    /// Input methods such as Japanese build text themselves, a plain keyboard layout does not
    private static var isComposing: Bool {
        guard let source = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue(),
              let type = TISGetInputSourceProperty(source, kTISPropertyInputSourceType) else { return false }
        return Unmanaged<CFString>.fromOpaque(type).takeUnretainedValue() != kTISTypeKeyboardLayout
    }

    // MARK: website

    /// Whether the page the person is typing on is one of the websites
    static func isOn(_ websites: [String]) -> Bool {
        guard !websites.isEmpty, let page = page() else { return false }
        return websites.contains { covers($0, page) }
    }

    /// A domain covers its subdomains, a path covers everything under it
    nonisolated static func covers(_ website: String, _ page: URL) -> Bool {
        guard let entry = URL(string: website.contains("://") ? website : "https://\(website)"),
              let domain = entry.host()?.lowercased(), let host = page.host()?.lowercased() else { return false }
        func parts(_ url: URL) -> [Substring] { url.path().lowercased().split(separator: "/") }
        return (host == domain || host.hasSuffix("." + domain)) && parts(page).starts(with: parts(entry))
    }

    /// The address of the page around the text cursor
    private static func page() -> URL? {
        // Chrome tells this for the window before it shares any text
        if let app = app(), let window = copy(app, kAXFocusedWindowAttribute),
           let page = (copy(window as! AXUIElement, kAXDocumentAttribute) as? String).flatMap(URL.init), page.host() != nil { return page }
        var element = field()
        if element == nil { askToShare() }
        // text fields sit a few dozen levels deep on some pages
        for _ in 0..<100 {
            guard let current = element else { return nil }
            if copy(current, kAXRoleAttribute) as? String == "AXWebArea", let url = copy(current, kAXURLAttribute) as? URL, url.host() != nil { return url }
            element = copy(current, kAXParentAttribute).map { $0 as! AXUIElement }
        }
        return nil
    }

    // MARK: cursor

    nonisolated private static func app() -> AXUIElement? {
        NSWorkspace.shared.frontmostApplication.map { AXUIElementCreateApplication($0.processIdentifier) }
    }

    /// The app whose window is in front, known before macOS tells Flare about an app switch. Works from any thread
    nonisolated static func destination() -> pid_t? {
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
        return windows?.first { $0[kCGWindowLayer as String] as? Int == 0 }?[kCGWindowOwnerPID as String] as? pid_t
    }

    nonisolated private static func field() -> AXUIElement? {
        app().flatMap { copy($0, kAXFocusedUIElementAttribute) }.map { $0 as! AXUIElement }
    }

    /// Electron apps and Chrome share their text only after being asked. Once is enough, Chrome starts its delay over each time
    private static func askToShare() {
        guard let app = NSWorkspace.shared.frontmostApplication?.processIdentifier, app != asked else { return }
        asked = app
        let element = AXUIElementCreateApplication(app)
        if AXUIElementSetAttributeValue(element, "AXManualAccessibility" as CFString, kCFBooleanTrue) != .success {
            AXUIElementSetAttributeValue(element, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
        }
    }

    private static var asked: pid_t?

    /// Selects the text if it is right before the cursor. Works from any thread
    nonisolated static func select(_ text: String) -> Bool {
        // Accessibility would reach into Flare's own windows on the wrong thread
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier != getpid(), let field = field(),
              let cursor = selectedRange(in: field), cursor.length == 0 else { return false }
        let length = text.utf16.count
        var range = CFRange(location: cursor.location - length, length: length)
        var found: CFTypeRef?
        guard range.location >= 0, let value = AXValueCreate(.cfRange, &range),
              AXUIElementCopyParameterizedAttributeValue(field, kAXStringForRangeParameterizedAttribute as CFString, value, &found) == .success,
              found as? String == text else { return false }
        return AXUIElementSetAttributeValue(field, kAXSelectedTextRangeAttribute as CFString, value) == .success
    }

    nonisolated private static func selectedRange(in field: AXUIElement) -> CFRange? {
        var range = CFRange()
        guard let value = copy(field, kAXSelectedTextRangeAttribute), AXValueGetValue(value as! AXValue, .cfRange, &range) else { return nil }
        return range
    }

    /// The text cursor in AppKit coordinates, nil when the app does not share it
    static func cursor() -> CGRect? {
        guard let field = field() else {
            askToShare()
            return nil
        }
        guard let primary = NSScreen.screens.first else { return nil }
        guard let frame = selection(in: field) ?? markers(in: field) else { return nil }
        // Accessibility counts down from the top of the primary screen, AppKit up from its bottom
        return CGRect(x: frame.minX, y: primary.frame.maxY - frame.maxY, width: frame.width, height: frame.height)
    }

    private static func selection(in field: AXUIElement) -> CGRect? {
        guard let range = selectedRange(in: field), range.location > 0 else { return nil }
        // many apps give no size for an empty selection, so measure the character before it
        var previous = CFRange(location: range.location - 1, length: 1)
        return AXValueCreate(.cfRange, &previous).flatMap { bounds(field, kAXBoundsForRangeParameterizedAttribute, $0) }
    }

    /// Web pages describe the cursor with markers instead of a range
    private static func markers(in field: AXUIElement) -> CGRect? {
        copy(field, "AXSelectedTextMarkerRange").flatMap { bounds(field, "AXBoundsForTextMarkerRange", $0) }
    }

    private static func bounds(_ element: AXUIElement, _ attribute: String, _ range: CFTypeRef) -> CGRect? {
        var value: CFTypeRef?
        var frame = CGRect.zero
        guard AXUIElementCopyParameterizedAttributeValue(element, attribute as CFString, range, &value) == .success, let value,
              AXValueGetValue(value as! AXValue, .cgRect, &frame), frame.height > 0 else { return nil }
        return frame
    }

    nonisolated private static func copy(_ element: AXUIElement, _ attribute: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success ? value : nil
    }
}
