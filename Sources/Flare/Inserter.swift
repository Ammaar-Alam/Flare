import CoreGraphics

/// Types text into the front app without touching the clipboard
enum Inserter {
    /// Marks Flare's own key events so the listener ignores them
    static let mark: Int64 = 0x464C4152

    // private, so a Shift key still held from the trigger does not change what is typed
    private static let source = CGEventSource(stateID: .privateState)

    static func replace(_ count: Int, with text: String, post: (CGEvent) -> Void) {
        for _ in 0..<count { press(key: 51, post: post) }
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

    private static func press(key: CGKeyCode, typing units: [UniChar] = [], post: (CGEvent) -> Void) {
        for isDown in [true, false] {
            guard let event = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: isDown) else { continue }
            event.flags = []
            event.setIntegerValueField(.eventSourceUserData, value: mark)
            if !units.isEmpty { event.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units) }
            post(event)
        }
    }
}
