import AppKit
import SQLite3
import Testing
@testable import Flare

struct PreferencesTests {
    @Test func missingSettingsStartAtTheirDefault() throws {
        let name = "FlareTests-\(UUID().uuidString)"
        let store = try #require(UserDefaults(suiteName: name))
        defer { store.removePersistentDomain(forName: name) }
        #expect(Preferences.load(from: store) == Preferences())
        store.set(["trigger": ";", "disabledApps": ["a.b"]], forKey: "preferences")
        var expected = Preferences()
        expected.trigger = ";"
        expected.disabledApps = ["a.b"]
        #expect(Preferences.load(from: store) == expected)
        expected.browseShortcut = .init(key: 49, modifiers: 1, label: "Space")
        expected.save(to: store)
        #expect(Preferences.load(from: store) == expected)
    }

    @Test(arguments: [
        ("slack.com", "https://app.slack.com/client/1", true), ("slack.com", "https://notslack.com/", false),
        ("https://www.notion.so", "https://www.notion.so/page", true), ("github.com/apple", "https://github.com/apple/swift", true),
        ("github.com/apple", "https://github.com/applesauce", false), ("github.com/apple", "https://github.com/", false)
    ])
    func websitesCoverWhatIsUnderThem(entry: String, page: String, isCovered: Bool) {
        #expect(Focus.covers(entry, URL(string: page)!) == isCovered)
    }
}

struct SnippetTests {
    @Test func fillsInDatesAndTimes() {
        let date = Date(timeIntervalSince1970: 1_798_650_123)
        func expand(_ text: String) -> String { Snippet.expand(text, at: date, locale: Locale(identifier: "en_US"), zone: .gmt) }
        #expect(expand("On {{ best_date }} at {{ best_time }}") == "On 2026-12-30 at 17-02-03")
        #expect(expand("{{ date_long }}, {{ time_24h }}") == "December 30, 2026, 17:02")
        #expect(expand("{{ date_time_iso }}") == "2026-12-30T17:02:03Z")
        #expect(expand("{{ nope }} {{best_date}}") == "{{ nope }} {{best_date}}")
    }
}

struct RocketImportTests {
    private let search = Search(items: [
        Item(kind: .emoji, category: "", content: "✍️", name: "", shortcodes: ["writing_hand"], tones: ["✍🏻", "✍🏼", "✍🏽", "✍🏾", "✍🏿"]),
        Item(kind: .emoji, category: "", content: "🤷", name: "", shortcodes: ["shrug"]),
        Item(kind: .emoji, category: "", content: "🤷‍♂️", name: "", shortcodes: ["man-shrugging"])
    ], uses: [:])

    @Test func addsUpCountsAndKeepsOldShortcuts() throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).db")
        defer { try? FileManager.default.removeItem(at: file) }
        var connection: OpaquePointer?
        sqlite3_open(file.path, &connection)
        sqlite3_exec(connection, """
            create table content (id integer primary key, content text);
            create table short_name (phrase text, content integer, usage_count integer, user_defined integer);
            insert into content values (1, '✍️'), (2, '✍'), (3, '✍🏽'), (4, '🤷‍♂️'), (5, '🤷'), (6, 'gone');
            insert into short_name values ('writing-hand', 1, 70, 0), ('writing-hand', 2, 5, 0), ('writing-hand', 3, 2, 0),
                ('shrug', 4, 93, 0), ('shrug', 5, 1, 0), ('dunno', 5, 0, 1), ('unused', 5, 0, 0), ('gone', 6, 8, 0);
            """, nil, nil, nil)
        sqlite3_close(connection)
        let rocket = try RocketImport(database: file, search: search)
        #expect(rocket.uses == ["✍️": 77, "🤷‍♂️": 93, "🤷": 1])
        #expect(rocket.shortcuts == ["🤷‍♂️": ["shrug"], "🤷": ["dunno"]])
    }

    @Test func readsSettings() {
        let saved: [String: Any] = ["hot-key-b8-iaK-thyib-yoV-Kep-It": ";", "preferred-skin-tone": 8, "use-fuzzy-search": false,
                                    "typeahead-view-size": "large", "deactivated-apps": ["Notes", "Gone"], "deactivated-website-patterns": ["trello.com"]]
        let result = RocketImport.preferences(Preferences(), from: saved) { $0 == "Notes" ? "com.apple.Notes" : nil }
        #expect(result.trigger == ";")
        #expect(result.skinTone == 3)
        #expect(!result.skippedLetters)
        #expect(result.popupSize == .large)
        #expect(result.disabledApps == Preferences().disabledApps + ["com.apple.Notes"])
        #expect(result.disabledWebsites.last == "trello.com")
        #expect(RocketImport.preferences(Preferences(), from: ["preferred-skin-tone": 1]).skinTone == 0)
    }
}

@MainActor
struct ClipboardTests {
    private let board = NSPasteboard(name: .init("FlareTests-\(UUID().uuidString)"))

    private func wait(until isDone: () -> Bool) async throws {
        for _ in 0..<300 where !isDone() { try await Task.sleep(for: .milliseconds(10)) }
    }

    @Test func givesBackWhatWasCopied() async throws {
        defer { board.releaseGlobally() }
        let copied: Clipboard.Contents = [.string: Data("mine".utf8), .html: Data("<b>mine</b>".utf8)]
        Clipboard.copy(copied, on: board)
        var isDone = false
        var pasted: String?
        Clipboard.lend([.string: Data("Best,\nSam".utf8)], on: board, press: { pasted = board.string(forType: .string) }, onDone: { isDone = true })
        #expect(pasted == "Best,\nSam")
        try await wait { isDone }
        #expect(board.string(forType: .string) == "mine")
        #expect(board.data(forType: .html) == copied[.html])
    }

    @Test func aSecondLoanGivesBackTheOriginal() async throws {
        defer { board.releaseGlobally() }
        Clipboard.copy([.string: Data("mine".utf8)], on: board)
        var done = 0
        for text in ["one", "two"] { Clipboard.lend([.string: Data(text.utf8)], on: board, press: { _ = board.string(forType: .string) }, onDone: { done += 1 }) }
        try await wait { done == 2 }
        #expect(board.string(forType: .string) == "mine")
    }

    @Test func leavesACopiedPasswordAlone() {
        defer { board.releaseGlobally() }
        Clipboard.copy([.string: Data("secret".utf8), .init("org.nspasteboard.ConcealedType"): Data()], on: board)
        let change = board.changeCount
        var isDone = false
        Clipboard.lend([.string: Data("lent".utf8)], on: board, press: { Issue.record("pasted") }, onDone: { isDone = true })
        #expect(isDone)
        #expect(board.changeCount == change)
    }

    @Test func keepsSomethingCopiedInTheMeantime() async throws {
        defer { board.releaseGlobally() }
        Clipboard.copy([.string: Data("old".utf8)], on: board)
        var isDone = false
        Clipboard.lend([.string: Data("lent".utf8)], on: board, press: { _ = board.string(forType: .string) }, onDone: { isDone = true })
        Clipboard.copy([.string: Data("new".utf8)], on: board)
        try await wait { isDone }
        #expect(isDone)
        #expect(board.string(forType: .string) == "new")
    }
}
