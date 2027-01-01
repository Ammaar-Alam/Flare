import Foundation
import Testing
@testable import Flare

private let resources = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../Resources")
private let english = try! Item.catalog(at: resources.appending(path: "catalog-en.tsv"))

struct SearchTests {
    private func find(_ query: String, skippedLetters: Bool = false, uses: [String: Int] = [:]) -> [String] {
        Search(items: english, uses: uses).matches(query, skippedLetters: skippedLetters, limit: 8).map(\.item.content)
    }

    @Test func findsWordsByTheirStart() {
        #expect(find("rock").contains("🚀"))
        #expect(find("floor").contains("🤣"))
        #expect(!find("ocket").contains("🚀"))
    }

    @Test func everyShortcodeFindsItsItem() {
        let search = Search(items: english, uses: [:])
        for item in english {
            for shortcode in item.shortcodes { #expect(search.item(named: shortcode)?.id == item.id) }
        }
    }

    @Test func spellingOfShortcodesDoesNotMatter() {
        #expect(find("rolling_ey") == find("Rolling-Ey"))
        #expect(find("rolling_ey").first == "🙄")
    }

    @Test(arguments: [("suspicious", "🤨"), ("nervous", "😅"), ("sick", "😷"), ("mindblown", "🤯")])
    func findsRelatedWords(word: String, content: String) {
        #expect(find(word).first == content)
        #expect(Search(items: english, uses: [:]).matches(word, relatedWords: false, limit: 8).allSatisfy { $0.item.content != content })
    }

    @Test func showsWhatWasTyped() {
        let search = Search(items: english, uses: [:])
        #expect(search.matches("suspicious", limit: 1).first?.word == "suspicious")
        #expect(search.matches("loudly", limit: 1).first?.shortcode == "loudly_crying_face")
    }

    @Test func exactShortcodeBeatsTheMostUsed() {
        #expect(find("cry", uses: ["😭": 5000]).prefix(2) == ["😢", "😭"])
    }

    @Test func mostUsedComesFirst() {
        #expect(find("ro").first != "🚀")
        #expect(find("ro", uses: ["🚀": 1]).first == "🚀")
    }

    @Test func missingLettersCountOnlyWithoutOtherMatches() {
        #expect(find("rckt", skippedLetters: true).contains("🚀"))
        #expect(find("suspicous", skippedLetters: true).first == "🤨")
        #expect(find("rckt").isEmpty)
        #expect(find("rock", skippedLetters: true) == find("rock"))
        #expect(find("qzx", skippedLetters: true).isEmpty)
    }

    @Test func emojiComeBeforeSymbols() {
        // both kinds have shortcodes with this word
        let found = Search(items: english, uses: [:]).matches("arrow", limit: 500)
        let kinds = found.map(\.item.kind)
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
        #expect(Search(items: french, uses: [:]).matches("fusée", limit: 3).first?.item.content == "🚀")
    }

    @Test func everyEmojiHasAShortcodeAndNoneOrFiveTones() {
        #expect(Set(english.map(\.id)).count == english.count)
        for item in english {
            #expect(!item.shortcodes.isEmpty && [0, 5].contains(item.tones.count), "\(item.content)")
        }
    }
}

@MainActor
struct LibraryTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "FlareTests-\(UUID().uuidString)")

    @Test func remembersUses() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try Library(catalog: english, folder: folder).recordUse(of: "😭")
        let library = Library(catalog: english, folder: folder)
        #expect(library.uses == ["😭": 1])
        #expect(library.search.matches("so", limit: 1).first?.item.content == "😭")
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

    @Test func spellingDoesNotSplitAShortcut() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let library = Library(catalog: english, folder: folder)
        try library.addShortcut("rolling-eyes", to: "🚀")
        #expect(library.search.item(named: "rolling_eyes")?.id == "🚀")
    }

    @Test func mergingLeavesAMovedShortcutWhereItIs() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let library = Library(catalog: english, folder: folder)
        try library.merge(uses: [:], shortcuts: ["😭": ["zed"]])
        try library.addShortcut("zed", to: "🚀")
        try library.merge(uses: [:], shortcuts: ["😭": ["zed"]])
        #expect(library.shortcuts.filter { !$0.value.isEmpty } == ["🚀": ["zed"]])
    }

    @Test func ownShortcutWinsOverBuiltIn() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let library = Library(catalog: english, folder: folder)
        try library.merge(uses: [:], shortcuts: ["🚀": ["sob"]])
        #expect(library.search.item(named: "sob")?.content == "🚀")
    }

    @Test func ownTextKeepsItsShortcutAndCountWhenChanged() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let library = Library(catalog: english, folder: folder)
        try library.add(text: "hello", shortcut: ":My Greeting:")
        try library.recordUse(of: "hello")
        try library.change(library.search.item(named: "my-greeting")!, to: "hello there")
        let saved = Library(catalog: english, folder: folder)
        #expect(saved.search.item(named: "my-greeting")?.content == "hello there")
        #expect(saved.uses == ["hello there": 1])
        try saved.remove(saved.search.item(named: "my-greeting")!)
        #expect(saved.search.item(named: "my-greeting") == nil)
    }

    @Test func addingAnEmojiOnlyAddsTheShortcut() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let library = Library(catalog: english, folder: folder)
        try library.add(text: "🚀", shortcut: "ship")
        #expect(library.search.items.count == english.count)
        #expect(library.search.item(named: "ship")?.content == "🚀")
        try library.removeShortcut("ship", from: "🚀")
        #expect(library.search.item(named: "ship")?.content == "🚢")
    }

    @Test func imagesAreCopied() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let original = folder.appending(path: "Party Parrot.gif")
        try Data("gif".utf8).write(to: original)
        try Library(catalog: english, folder: folder).add(images: [original])
        try FileManager.default.removeItem(at: original)
        let item = try #require(Library(catalog: english, folder: folder).search.item(named: "party-parrot"))
        #expect(try Data(contentsOf: #require(item.file)) == Data("gif".utf8))
    }

    @Test func imageIsFoundByItsNameWithoutThatShortcut() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let original = folder.appending(path: "Party Parrot.gif")
        try Data("gif".utf8).write(to: original)
        let library = Library(catalog: english, folder: folder)
        try library.add(images: [original])
        let image = try #require(library.search.items.first { $0.kind == .image })
        try library.addShortcut("dance", to: image.id)
        try library.removeShortcut("party-parrot", from: image.id)
        #expect(library.search.matches("Party Parrot", limit: 8).first?.item.id == image.id)
    }

    @Test func imageNamedWithoutLettersIsKept() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let original = folder.appending(path: "🔥.png")
        try Data("png".utf8).write(to: original)
        try Library(catalog: english, folder: folder).add(images: [original])
        #expect(Library(catalog: english, folder: folder).search.items.contains { $0.kind == .image && $0.shortcodes.contains("image") })
    }

    @Test func unreadableFileIsNeverReplaced() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try Library(catalog: english, folder: folder).add(text: "mine", shortcut: "mine")
        func allow(_ permissions: Int) throws { try FileManager.default.setAttributes([.posixPermissions: permissions], ofItemAtPath: folder.path) }
        try allow(0)
        let library = Library(catalog: english, folder: folder)
        try allow(0o755)
        #expect(throws: CocoaError.self) { try library.add(text: "other", shortcut: "other") }
        #expect(Library(catalog: english, folder: folder).search.item(named: "mine")?.id == "mine")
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
