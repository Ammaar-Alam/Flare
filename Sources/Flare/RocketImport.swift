import AppKit
import SQLite3

/// Reads what Rocket saved, without changing it
struct RocketImport {
    private(set) var uses: [Item.ID: Int] = [:]
    /// Shortcuts that find something else in Flare, or nothing
    private(set) var shortcuts: [Item.ID: [String]] = [:]

    private static let app = "net.matthewpalmer.Rocket"
    private static let database = URL.applicationSupportDirectory.appending(path: "Rocket/rocket.db")

    static var isAvailable: Bool { FileManager.default.fileExists(atPath: database.path) }
    private static var saved: [String: Any] { UserDefaults.standard.persistentDomain(forName: app) ?? [:] }
    static var opensAtLogin: Bool { saved["launch-at-login"] as? Bool ?? false }

    /// Both apps would answer the same keys
    static func quitRocket() {
        NSRunningApplication.runningApplications(withBundleIdentifier: app).forEach { $0.terminate() }
    }

    init(database: URL = Self.database, search: Search) throws {
        var connection: OpaquePointer?
        defer { sqlite3_close(connection) }
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        // most used first, so the first item to claim a shortcut is the right one
        let query = """
            select content.content, short_name.phrase, short_name.usage_count from short_name join content on content.id = short_name.content
            where short_name.usage_count > 0 or short_name.user_defined = 1 order by short_name.usage_count desc
            """
        guard sqlite3_open_v2(database.path, &connection, SQLITE_OPEN_READONLY, nil) == SQLITE_OK,
              sqlite3_prepare_v2(connection, query, -1, &statement, nil) == SQLITE_OK else { throw CocoaError(.fileReadCorruptFile) }
        // Rocket counts every skin tone and spelling of an emoji separately
        let ids = Dictionary(search.items.flatMap { item in ([item.content] + item.tones).map { (Self.bare($0), item.id) } }) { first, _ in first }
        var claimed: Set<[UInt8]> = []
        var step = sqlite3_step(statement)
        while step == SQLITE_ROW {
            defer { step = sqlite3_step(statement) }
            guard let id = ids[Self.bare(String(cString: sqlite3_column_text(statement, 0)))] else { continue }
            let phrase = Library.shortcode(from: String(cString: sqlite3_column_text(statement, 1)))
            uses[id, default: 0] += Int(sqlite3_column_int64(statement, 2))
            guard !phrase.isEmpty, claimed.insert(Search.fold(phrase)).inserted, search.item(named: phrase)?.id != id else { continue }
            shortcuts[id, default: []].append(phrase)
        }
        // anything else means only a part was read
        guard step == SQLITE_DONE else { throw CocoaError(.fileReadUnknown) }
        uses = uses.filter { $0.value > 0 }
    }

    /// Rocket's settings on top of the current ones
    static func preferences(_ current: Preferences, from saved: [String: Any] = Self.saved, appID: (String) -> String? = Self.appID) -> Preferences {
        var result = current
        if let trigger = saved["hot-key-b8-iaK-thyib-yoV-Kep-It"] as? String, trigger.count == 1 { result.trigger = trigger }
        if let isDouble = saved["use-double-trigger"] as? Bool { result.isDoubleTrigger = isDouble }
        if let isFuzzy = saved["use-fuzzy-search"] as? Bool { result.skippedLetters = isFuzzy }
        if let copies = saved["leave-on-clipboard"] as? Bool { result.copiesToClipboard = copies }
        if let betas = saved["rocket-updater-use-beta"] as? Bool { result.includesBetas = betas }
        if let ignores = saved["override-system-voiceover"] as? Bool { result.speaksWithVoiceOver = !ignores }
        // one bit per tone, the lowest is no tone
        if let tone = saved["preferred-skin-tone"] as? Int, tone > 0 { result.skinTone = min(tone.trailingZeroBitCount, 5) }
        if let theme = (saved["theme-iaK-thyib-yoV-Kep-It"] as? String).flatMap(Preferences.Theme.init) { result.theme = theme }
        if let size = (saved["typeahead-view-size"] as? String).flatMap(Preferences.PopupSize.init) { result.popupSize = size }
        let apps = (saved["deactivated-apps"] as? [String] ?? []).compactMap(appID)
        result.disabledApps += apps.filter { !result.disabledApps.contains($0) }
        let websites = (saved["deactivated-website-patterns"] as? [String] ?? []).filter { $0.contains(".") && !$0.contains("*") }
        result.disabledWebsites += websites.filter { !result.disabledWebsites.contains($0) }
        return result
    }

    /// Rocket stores the names of apps
    private static func appID(named name: String) -> String? {
        let folders = ["/Applications", "/Applications/Utilities", "/System/Applications", "/System/Applications/Utilities", NSHomeDirectory() + "/Applications"]
        return folders.lazy.compactMap { Bundle(path: "\($0)/\(name).app")?.bundleIdentifier }.first
    }

    /// Some sources leave out the invisible character that asks for color
    private static func bare(_ emoji: String) -> String {
        String(String.UnicodeScalarView(emoji.unicodeScalars.filter { $0.value != 0xFE0F }))
    }
}
