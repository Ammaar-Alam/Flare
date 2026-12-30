import CoreGraphics
import Testing
@testable import Flare

struct TypingTests {
    private let typing = Typing(search: Search(items: [
        Item(kind: .emoji, category: "", content: "😭", name: "", shortcodes: ["sob"]),
        Item(kind: .emoji, category: "", content: "🆘", name: "", shortcodes: ["sos"]),
        Item(kind: .emoji, category: "", content: "🤷🏽‍♂️", name: "", shortcodes: ["man-shrugging"])
    ], uses: [:]))

    /// Types into an empty pretend text field and returns what it ends up with
    private func type(_ text: String, then keys: [CGKeyCode] = [], flags: CGEventFlags = []) -> String {
        var field = ""
        typing.reset()
        func deliver(_ event: CGEvent) {
            guard event.type == .keyDown else { return }
            if event.getIntegerValueField(.keyboardEventKeycode) == 51 { field = String(field.dropLast()) } else { field += event.text }
        }
        func press(_ event: CGEvent) {
            if typing.handle(event, post: deliver) { deliver(event) }
        }
        for character in text {
            let event = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: true)!
            let units = Array(String(character).utf16)
            event.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
            press(event)
        }
        for key in keys {
            let event = CGEvent(keyboardEventSource: nil, virtualKey: key, keyDown: true)!
            event.flags = flags
            if key != 51 { event.keyboardSetUnicodeString(stringLength: 1, unicodeString: [UniChar(key == 36 ? 13 : 0xF700)]) }
            press(event)
        }
        return field
    }

    @Test func closingTriggerInserts() {
        #expect(type("so sad :sob: really") == "so sad 😭 really")
        #expect(type(":man-shrugging::sob:") == "🤷🏽‍♂️😭")
    }

    @Test func unknownShortcodesStay() {
        #expect(type("a :nope: b") == "a :nope: b")
    }

    @Test func returnInsertsTheSelection() {
        #expect(type("hi :so", then: [36]) == "hi 😭")
        #expect(type("hi :so", then: [125, 36]) == "hi 🆘")
        #expect(type("hi :so", then: [126, 36]) == "hi 🆘")
    }

    @Test func returnIsUntouchedWithoutMatches() {
        #expect(type("hi", then: [36]) == "hi\r")
        #expect(type(":so", then: [53, 36]) == ":so\r")
        #expect(type(":so", then: [51, 51, 36]) == ":\r")
    }

    @Test func pausedDoesNothing() {
        typing.isPaused = true
        #expect(type(":sob:") == ":sob:")
    }

    @Test func longTextArrivesWhole() {
        var typed = ""
        let text = String(repeating: "👨‍👩‍👧‍👦🏴󠁧󠁢󠁥󠁮󠁧󠁿a", count: 5)
        Inserter.replace(0, with: text) { if $0.type == .keyDown { typed += $0.text } }
        #expect(typed == text)
    }
}

struct PopupTests {
    private let size = CGSize(width: 260, height: 200)
    private let screen = CGRect(x: 0, y: 0, width: 1512, height: 949)

    @Test func opensBelowThenAbove() {
        #expect(Popup.origin(for: size, at: CGRect(x: 100, y: 500, width: 8, height: 18), in: screen) == CGPoint(x: 100, y: 294))
        #expect(Popup.origin(for: size, at: CGRect(x: 1500, y: 40, width: 8, height: 18), in: screen) == CGPoint(x: 1252, y: 64))
    }
}

private extension CGEvent {
    var text: String {
        var length = 0
        var units = [UniChar](repeating: 0, count: 64)
        keyboardGetUnicodeString(maxStringLength: 64, actualStringLength: &length, unicodeString: &units)
        return String(utf16CodeUnits: units, count: length)
    }
}
