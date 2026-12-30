import Foundation
import Testing
@testable import Flare

private let resources = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../Resources")
private let english = try! Item.catalog(at: resources.appending(path: "catalog-en.tsv"))

struct SearchTests {
    private func find(_ query: String, fuzzy: Bool = false, uses: [String: Int] = [:]) -> [String] {
        Search(items: english, uses: uses).matches(query, fuzzy: fuzzy, limit: 8).map(\.content)
    }

    @Test func findsWordsByTheirStart() {
        #expect(find("rock").contains("🚀"))
        #expect(find("floor").contains("🤣"))
        #expect(!find("ocket").contains("🚀"))
    }

    @Test func spellingOfShortcodesDoesNotMatter() {
        #expect(find("rolling_ey") == find("Rolling-Ey"))
        #expect(find("rolling_ey").first == "🙄")
    }

    @Test func shortcodesComeBeforeKeywords() {
        let found = find("sad", uses: ["😭": 5000])
        #expect(found.contains("😭"))
        #expect(found.first != "😭")
    }

    @Test func mostUsedComesFirst() {
        #expect(find("ro").first != "🚀")
        #expect(find("ro", uses: ["🚀": 1]).first == "🚀")
    }

    @Test func fuzzyFindsSkippedLetters() {
        #expect(find("rckt", fuzzy: true).contains("🚀"))
        #expect(find("rckt").isEmpty)
    }

    @Test func emojiComeBeforeSymbols() {
        // both kinds have shortcodes with this word
        let found = Search(items: english, uses: [:]).matches("arrow", fuzzy: false, limit: 500)
        let kinds = found.filter { $0.shortcodes.contains { $0.contains("arrow") } }.map(\.kind)
        #expect(kinds.contains(.symbol))
        #expect(kinds.firstIndex(of: .symbol)! > kinds.lastIndex(of: .emoji)!)
    }

    @Test(arguments: [("sob", "😭"), ("+1", "👍"), ("100", "💯"), ("x", "❌"), ("yawning-face", "🥱"), ("cmd", "⌘"), ("tableflip", "(╯°□°)╯︵ ┻━┻")])
    func exactShortcodes(shortcode: String, content: String) {
        #expect(Search(items: english, uses: [:]).item(named: shortcode)?.content == content)
    }

    @Test func partOfAShortcodeIsNotExact() {
        #expect(Search(items: english, uses: [:]).item(named: "so") == nil)
    }

    @Test func accentsDoNotMatter() throws {
        let french = try Item.catalog(at: resources.appending(path: "catalog-fr.tsv"))
        #expect(Search(items: french, uses: [:]).matches("fusée", fuzzy: false, limit: 3).first?.content == "🚀")
    }

    @Test func everyEmojiHasAShortcodeAndNoneOrFiveTones() {
        #expect(Set(english.map(\.id)).count == english.count)
        for item in english {
            #expect(!item.shortcodes.isEmpty && [0, 5].contains(item.tones.count), "\(item.content)")
        }
    }
}

struct LibraryTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "FlareTests-\(UUID().uuidString)")

    @Test func remembersUses() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try Library(catalog: english, folder: folder).recordUse(of: "😭")
        let library = Library(catalog: english, folder: folder)
        #expect(library.uses == ["😭": 1])
        #expect(library.search.matches("so", fuzzy: false, limit: 1).first?.content == "😭")
    }

    @Test func mergingTwiceChangesNothing() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let library = Library(catalog: english, folder: folder)
        try library.recordUse(of: "🚀")
        for _ in 0..<2 { try library.merge(uses: ["😭": 5964, "🚀": 0], shortcuts: ["🤮": ["vomit"]]) }
        #expect(library.uses == ["😭": 5964, "🚀": 1])
        #expect(library.shortcuts == ["🤮": ["vomit"]])
        #expect(library.search.item(named: "vomit")?.content == "🤮")
    }

    @Test func ownShortcutWinsOverBuiltIn() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let library = Library(catalog: english, folder: folder)
        try library.merge(uses: [:], shortcuts: ["🚀": ["sob"]])
        #expect(library.search.item(named: "sob")?.content == "🚀")
    }

    @Test func damagedFileIsKept() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("{\"😭\": 59".utf8).write(to: folder.appending(path: "usage.json"))
        try Library(catalog: english, folder: folder).recordUse(of: "🚀")
        let kept = try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.contains("damaged") }
        #expect(kept.count == 1)
    }
}
