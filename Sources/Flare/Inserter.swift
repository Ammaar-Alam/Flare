import CoreGraphics

/// Presses keys in the front app
enum Inserter {
    /// Marks Flare's own key events so the listener ignores them
    static let mark: Int64 = 0x464C4152

    // private, so a Shift key still held from the trigger does not change what is typed
    private static let source = CGEventSource(stateID: .privateState)

    static func delete(_ count: Int, post: (CGEvent) -> Void) {
        for _ in 0..<count { press(key: 51, post: post) }
    }

    static func type(_ text: String, post: (CGEvent) -> Void) {
        // one event carries at most 20 UTF-16 units, and splitting an emoji would break it
        var chunk: [UniChar] = []
        for character in text {
            let units = Array(String(character).utf16)
            if !chunk.isEmpty, chunk.count + units.count > 20 {
                press(key: 0, typing: chunk, post: post)
                chunk = []
            }
            chunk += units
        }
        if !chunk.isEmpty { press(key: 0, typing: chunk, post: post) }
    }

    /// Presses Command-V
    static func paste(post: (CGEvent) -> Void = { $0.post(tap: .cgSessionEventTap) }) {
        // the key that types v is somewhere else on some keyboards
        let key = (0..<50).first { CGEvent(keyboardEventSource: source, virtualKey: $0, keyDown: true)?.characters == "v" }
        press(key: key ?? 9, flags: .maskCommand, post: post)
    }

    private static func press(key: CGKeyCode, typing units: [UniChar] = [], flags: CGEventFlags = [], post: (CGEvent) -> Void) {
        for isDown in [true, false] {
            guard let event = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: isDown) else { continue }
            event.flags = flags
            event.setIntegerValueField(.eventSourceUserData, value: mark)
            if !units.isEmpty { event.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units) }
            post(event)
        }
    }
}
