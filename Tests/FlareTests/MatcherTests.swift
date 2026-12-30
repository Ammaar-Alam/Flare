import Testing
@testable import Flare

struct MatcherTests {
    // types the text and returns the last shortcode closed by the trigger
    private func type(_ text: String, into matcher: inout Matcher) -> String? {
        text.reduce(nil) { closed, character in matcher.type(character) ?? closed }
    }

    @Test(arguments: [":sob", "hi :sob", "(:sob", "\n:sob"])
    func searchesAtTheStartOfAWord(text: String) {
        var matcher = Matcher()
        _ = type(text, into: &matcher)
        #expect(matcher.query == "sob")
        #expect(matcher.typedLength == 4)
    }

    @Test(arguments: ["10:30", "https://example", "note:this", ":s", ":)", ":30", ":100", ": hi", "::sob"])
    func staysClosedInOrdinaryTyping(text: String) {
        var matcher = Matcher()
        _ = type(text, into: &matcher)
        #expect(matcher.query == nil)
    }

    @Test(arguments: ["x", "+1", "100", "man-shrugging", "yawning_face"])
    func closingTriggerFinishesAShortcode(shortcode: String) {
        var matcher = Matcher()
        #expect(type(":\(shortcode):", into: &matcher) == shortcode)
        #expect(matcher.query == nil)
    }

    @Test func timesNeverFinishAShortcode() {
        var matcher = Matcher()
        #expect(type("10:30:15", into: &matcher) == nil)
    }

    @Test func deletingNarrowsThenCloses() {
        var matcher = Matcher()
        _ = type("a :sob", into: &matcher)
        matcher.delete()
        #expect(matcher.query == "so")
        for _ in 0..<3 { matcher.delete() }
        #expect(matcher.query == nil)
        // the trigger is gone, the space before it still counts
        _ = type(":joy", into: &matcher)
        #expect(matcher.query == "joy")
    }

    @Test func resetForgetsWhatCameBefore() {
        var matcher = Matcher()
        _ = type("word", into: &matcher)
        matcher.reset()
        _ = type(":sob", into: &matcher)
        #expect(matcher.query == "sob")
    }

    @Test func doubleTriggerNeedsBoth() {
        var matcher = Matcher(isDouble: true)
        _ = type(":sob ", into: &matcher)
        #expect(matcher.query == nil)
        _ = type("::sob", into: &matcher)
        #expect(matcher.query == "sob")
        #expect(matcher.typedLength == 5)
        #expect(matcher.type(":") == "sob")
    }

    @Test func popupLengthDecidesWhenItOpens() {
        var matcher = Matcher(popupLength: 1)
        _ = type(":s", into: &matcher)
        #expect(matcher.query == "s")
        matcher = Matcher(popupLength: 3)
        _ = type(":so", into: &matcher)
        #expect(matcher.query == nil)
    }

    @Test func customTrigger() {
        var matcher = Matcher(trigger: "+")
        #expect(type("+sob+", into: &matcher) == "sob")
    }
}
