import AppKit
import Carbon

/// Where the person is typing, and whether Flare should act there
@MainActor
final class Focus: NSObject {
    /// Called when the cursor may have moved to another place
    private let onMove: (_ isAllowed: Bool) -> Void
    private var clicks: Any?

    // terminals and code editors, where colons are part of the work
    private static let disabledApps: Set = [
        "com.apple.Terminal", "com.googlecode.iterm2", "com.mitchellh.ghostty", "dev.warp.Warp-Stable", "net.kovidgoyal.kitty",
        "org.alacritty", "com.github.wez.wezterm", "com.apple.dt.Xcode", "com.microsoft.VSCode", "com.todesktop.230313mzl4w4u92",
        "dev.zed.Zed", "com.sublimetext.4", "com.jetbrains.intellij", "com.jetbrains.pycharm", "com.jetbrains.WebStorm"
    ]

    init(onMove: @escaping (Bool) -> Void) {
        self.onMove = onMove
        super.init()
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(moved), name: NSWorkspace.didActivateApplicationNotification, object: nil)
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(moved), name: .init(kTISNotifySelectedKeyboardInputSourceChanged as String), object: nil)
        clicks = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] _ in self?.moved() }
        moved()
    }

    @objc private func moved() {
        let app = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? ""
        onMove(!Self.disabledApps.contains(app) && !Self.isComposing)
    }

    /// Input methods such as Japanese build text themselves, a plain keyboard layout does not
    private static var isComposing: Bool {
        guard let source = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue(),
              let type = TISGetInputSourceProperty(source, kTISPropertyInputSourceType) else { return false }
        return Unmanaged<CFString>.fromOpaque(type).takeUnretainedValue() != kTISTypeKeyboardLayout
    }

    // MARK: cursor

    /// The text cursor in AppKit coordinates, nil when the app does not share it
    static func cursor() -> CGRect? {
        guard let app = NSWorkspace.shared.frontmostApplication, let primary = NSScreen.screens.first else { return nil }
        let element = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(element, 0.1)
        guard let value = copy(element, kAXFocusedUIElementAttribute) else {
            // Electron apps share their text only after being asked
            AXUIElementSetAttributeValue(element, "AXManualAccessibility" as CFString, kCFBooleanTrue)
            return nil
        }
        let field = value as! AXUIElement
        guard let frame = selection(in: field) ?? markers(in: field) else { return nil }
        // Accessibility counts down from the top of the primary screen, AppKit up from its bottom
        return CGRect(x: frame.minX, y: primary.frame.maxY - frame.maxY, width: frame.width, height: frame.height)
    }

    private static func selection(in field: AXUIElement) -> CGRect? {
        guard let value = copy(field, kAXSelectedTextRangeAttribute) else { return nil }
        var range = CFRange()
        AXValueGetValue(value as! AXValue, .cfRange, &range)
        guard range.location > 0 else { return nil }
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

    private static func copy(_ element: AXUIElement, _ attribute: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success ? value : nil
    }
}
