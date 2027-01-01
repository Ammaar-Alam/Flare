import CoreGraphics
import Testing
@testable import Flare

struct TypingTests {
    private let typing = Typing(search: Search(items: [
        Item(kind: .emoji, category: "", content: "😭", name: "", shortcodes: ["sob"]),
        Item(kind: .emoji, category: "", content: "🆘", name: "", shortcodes: ["sos"]),
        Item(kind: .emoji, category: "", content: "🤷🏽‍♂️", name: "", shortcodes: ["man-shrugging"]),
        Item(kind: .emoji, category: "", content: "👋", name: "", shortcodes: ["wave"], tones: ["👋🏻", "👋🏼", "👋🏽", "👋🏾", "👋🏿"]),
        Item(kind: .text, category: "", content: "Best,\nSam", name: "", shortcodes: ["bye"])
    ], uses: [:]))

    init() {
        // nothing may reach the app in front
        typing.post = { _ in }
    }

    /// Types into an empty pretend text field and returns what it ends up with
    private func type(_ text: String, then keys: [CGKeyCode] = [], flags: CGEventFlags = []) -> String {
        var field = ""
        typing.preferences.disabledWebsites = []
        typing.reset()
        func deliver(_ event: CGEvent) {
            guard event.type == .keyDown else { return }
            if event.getIntegerValueField(.keyboardEventKeycode) == 51 { field = String(field.dropLast()) } else { field += event.characters }
        }
        func send(_ event: CGEvent) {
            if typing.handle(event, post: deliver) { deliver(event) }
        }
        for character in text {
            send(key(character))
        }
        for key in keys {
            let event = press(key)
            event.flags = flags
            if key != 51 { event.keyboardSetUnicodeString(stringLength: 1, unicodeString: [UniChar(key == 36 ? 13 : 0xF700)]) }
            send(event)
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
        #expect(type("hi :so", then: [126, 126, 36]) == "hi 🆘")
    }

    @Test func returnIsUntouchedWithoutMatches() {
        #expect(type("hi", then: [36]) == "hi\r")
        #expect(type(":so", then: [53, 36]) == ":so\r")
        #expect(type(":so", then: [51, 51, 36]) == ":\r")
    }

    @Test func lastRowBrowses() async {
        await confirmation { browsed in
            typing.onBrowse = { #expect($0 == "so"); browsed() }
            #expect(type("hi :so", then: [126, 36]) == "hi :so")
            await MainActor.run {}
        }
    }

    @Test func insertsThePreferredSkinTone() {
        typing.preferences.skinTone = 4
        #expect(type(":wave: :sob:") == "👋🏾 😭")
    }

    @Test @MainActor func keysWaitForAPasteAndArriveInOrder() async throws {
        var finish: (() -> Void)?
        typing.onPaste = { finish = $0.done }
        // the shortcode stays until the clipboard is ready
        #expect(type("a :bye:") == "a :bye")
        for _ in 0..<50 where finish == nil { try await Task.sleep(for: .milliseconds(10)) }
        #expect(finish != nil)
        var released = ""
        typing.post = { if $0.type == .keyDown { released += $0.characters } }
        for character in "abc" { #expect(!typing.handle(key(character), post: { _ in })) }
        finish?()
        #expect(released == ":abc")
    }

    @Test func textFromAnotherToolArrivesWhole() {
        #expect(type("SAFE:so") == "SAFE:so")
        #expect(type("a :so") == "a :so")
        let event = key("b")
        event.keyboardSetUnicodeString(stringLength: 4, unicodeString: Array("b:hi".utf16))
        #expect(typing.handle(event) { _ in Issue.record("typed") })
        // also when it comes as the Return key with the popup open
        #expect(type("a :so") == "a :so")
        event.setIntegerValueField(.keyboardEventKeycode, value: 36)
        #expect(typing.handle(event) { _ in Issue.record("typed") })
    }

    @Test func keysFromAPasteNeedNoWebsiteAnswer() {
        typing.preferences.disabledWebsites = ["slack.com"]
        let isPassedOn = ":sob:".map { typing.handle(key($0), isAllowed: true, post: { _ in }) }
        #expect(isPassedOn == [true, true, true, true, false])
    }

    @Test @MainActor func aCancelledPasteLeavesTheClipboardAlone() async throws {
        typing.onPaste = { _ in Issue.record("asked for the clipboard") }
        #expect(type("a :bye:") == "a :bye")
        typing.reset()
        try await Task.sleep(for: .milliseconds(50))
    }

    @Test @MainActor func aFailedPasteLeavesWhatWasTyped() async throws {
        var returned = ""
        typing.post = { if $0.type == .keyDown { returned += $0.characters } }
        typing.onPaste = { $0.done() }
        #expect(type("a :bye:") == "a :bye")
        try await Task.sleep(for: .milliseconds(100))
        #expect(returned == ":")
        // the closing trigger that came back is text, so these letters are no shortcode
        for character in "so" { _ = typing.handle(key(character), post: { _ in }) }
        #expect(typing.handle(key("\r"), post: { _ in Issue.record("inserted") }))
    }

    @Test @MainActor func anAppSwitchStopsAPaste() async throws {
        var app: pid_t = 1
        typing.destination = { app }
        typing.select = { _ in app = 2; return false }
        typing.post = { _ in Issue.record("typed into another app") }
        typing.onPaste = { $0.press(); $0.done() }
        #expect(type("a :bye:") == "a :bye")
        try await Task.sleep(for: .milliseconds(100))
        #expect(app == 2)
    }

    @Test @MainActor func aClickWhileSelectingStopsAPaste() async throws {
        var isDone = false
        typing.select = { [typing] _ in typing.stopInserting(); return false }
        typing.post = { _ in Issue.record("typed after a click") }
        typing.onPaste = { $0.press(); $0.done(); isDone = true }
        #expect(type("a :bye:") == "a :bye")
        for _ in 0..<50 where !isDone { try await Task.sleep(for: .milliseconds(10)) }
        #expect(isDone)
    }

    @Test func anAppSwitchWhileSelectingStopsTyping() {
        var app: pid_t = 1
        typing.preferences.disabledWebsites = []
        typing.destination = { app }
        typing.select = { _ in app = 2; return false }
        for character in ":sob" { _ = typing.handle(key(character), post: { _ in Issue.record("typed") }) }
        #expect(!typing.handle(key("\r"), post: { _ in Issue.record("typed into another app") }))
    }

    @Test @MainActor func anAppSwitchStopsHeldKeysHalfway() async throws {
        var app: pid_t = 1
        var finish: (() -> Void)?
        var released = ""
        typing.destination = { app }
        typing.onPaste = { $0.press(); finish = $0.done }
        #expect(type("a :bye:") == "a :bye")
        for _ in 0..<50 where finish == nil { try await Task.sleep(for: .milliseconds(10)) }
        for character in " :sob:secret" { #expect(!typing.handle(key(character), post: { _ in })) }
        typing.select = { _ in app = 2; return false }
        typing.post = { if $0.type == .keyDown { released += $0.characters } }
        finish?()
        #expect(released == " :sob")
    }

    @Test @MainActor func keysAfterAClickAskAboutTheWebsite() async throws {
        var finish: (() -> Void)?
        var released = ""
        typing.onPaste = { $0.press(); finish = $0.done }
        #expect(type("a :bye:") == "a :bye")
        for _ in 0..<50 where finish == nil { try await Task.sleep(for: .milliseconds(10)) }
        typing.preferences.disabledWebsites = ["slack.com"]
        typing.stopInserting()
        typing.reset()
        for character in " :sob:" { #expect(!typing.handle(key(character), post: { _ in })) }
        typing.post = { if $0.type == .keyDown { released += $0.characters } }
        finish?()
        #expect(released == " :sob:")
    }

    @Test @MainActor func keysAfterAClickWaitForTheClipboard() async throws {
        var finish: (() -> Void)?
        typing.onPaste = { $0.press(); finish = $0.done }
        #expect(type("a :bye:") == "a :bye")
        for _ in 0..<50 where finish == nil { try await Task.sleep(for: .milliseconds(10)) }
        #expect(!typing.handle(key("a"), post: { _ in }))
        typing.stopInserting()
        typing.reset()
        #expect(typing.isPasted)
        let paste = key("v")
        paste.flags = .maskCommand
        #expect(!typing.handle(paste, post: { _ in }))
        var released = ""
        typing.post = { if $0.type == .keyDown { released += $0.characters } }
        finish?()
        // the one from before the click is gone
        #expect(released == "v")
        #expect(!typing.isPasted)
    }

    @Test @MainActor func heldKeysStayOutOfAnotherApp() async throws {
        var app: pid_t = 1
        var finish: (() -> Void)?
        typing.destination = { app }
        typing.onPaste = { $0.press(); finish = $0.done }
        #expect(type("a :bye:") == "a :bye")
        for _ in 0..<50 where finish == nil { try await Task.sleep(for: .milliseconds(10)) }
        #expect(!typing.handle(key("a"), post: { _ in }))
        typing.post = { _ in Issue.record("typed into another app") }
        app = 2
        finish?()
        // the keyboard is back
        #expect(typing.handle(key("b"), post: { _ in }))
    }

    @Test func replacesASelectionInOneStep() {
        var keys = 0
        typing.preferences.disabledWebsites = []
        typing.select = { $0 == ":sob" }
        for character in ":sob" { _ = typing.handle(key(character), post: { _ in keys += 1 }) }
        let isPassedOn = typing.handle(key(":"), post: { _ in keys += 1 })
        #expect(!isPassedOn)
        // the emoji going down and up, no Backspace
        #expect(keys == 2)
    }

    @Test @MainActor func waitsForTheWebsiteAnswer() async throws {
        var answers: [(Bool) -> Void] = []
        typing.onTrigger = { answers.append($0) }
        typing.preferences.disabledWebsites = ["slack.com"]
        for character in ":sob: :sob" { #expect(typing.handle(key(character), post: { _ in })) }
        for _ in 0..<50 where answers.count < 2 { try await Task.sleep(for: .milliseconds(10)) }
        try #require(answers.count == 2)
        // a late answer for the first shortcode says nothing about the second
        answers[0](true)
        #expect(typing.handle(key("s"), post: { _ in }))
        #expect(typing.handle(press(51), post: { _ in }))
        answers[1](true)
        #expect(!typing.handle(key(":"), post: { _ in }))
    }

    @Test func aClickAfterThePopupClosedDoesNothing() {
        #expect(type("text :so", then: [53]) == "text :so")
        typing.post = { _ in Issue.record("typed") }
        typing.insert(Item(kind: .emoji, category: "", content: "😭", name: "", shortcodes: ["sob"]))
    }

    private func press(_ key: CGKeyCode) -> CGEvent {
        let event = CGEvent(keyboardEventSource: nil, virtualKey: key, keyDown: true)!
        // new events carry the modifiers held on the real keyboard
        event.flags = []
        return event
    }

    private func key(_ character: Character) -> CGEvent {
        let event = press(character == "\r" ? 36 : 0)
        let units = Array(String(character).utf16)
        event.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
        return event
    }

    @Test func pausedDoesNothing() {
        typing.isPaused = true
        #expect(type(":sob:") == ":sob:")
    }

    @Test func longTextArrivesWhole() {
        var typed = ""
        let text = String(repeating: "👨‍👩‍👧‍👦🏴󠁧󠁢󠁥󠁮󠁧󠁿a", count: 5)
        Inserter.type(text) { if $0.type == .keyDown { typed += $0.characters } }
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
