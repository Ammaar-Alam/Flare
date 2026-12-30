import AppKit

/// Every setting with its default
struct Preferences: Codable, Equatable {
    enum Theme: String, Codable, CaseIterable { case system, light, dark }
    enum PopupSize: String, Codable, CaseIterable { case small, regular, large }
    enum Language: String, Codable, CaseIterable { case system, english, french }

    /// A key with its modifiers, as key events report them
    struct Shortcut: Codable, Equatable {
        var key: Int64
        var modifiers: UInt64
        var label: String
    }

    var trigger = ":"
    var isDoubleTrigger = false
    /// Characters after the trigger before the popup opens
    var popupLength = 2
    var relatedWords = true
    var skippedLetters = true
    /// 0 for none, then 1 to 5 from light to dark
    var skinTone = 0
    var copiesToClipboard = false

    var theme = Theme.system
    var popupSize = PopupSize.regular
    var language = Language.system
    var showsMenuBarIcon = true
    var browseShortcut: Shortcut?
    var speaksWithVoiceOver = true
    /// 0 to 1
    var speechRate = 0.5
    var includesBetas = false
    var hasOfferedRocket = false

    /// Bundle identifiers. Terminals and editors use colons for their own work, the chat apps have their own popup
    var disabledApps = [
        "com.apple.Terminal", "com.googlecode.iterm2", "com.mitchellh.ghostty", "dev.warp.Warp-Stable", "net.kovidgoyal.kitty",
        "org.alacritty", "com.github.wez.wezterm", "com.apple.dt.Xcode", "com.microsoft.VSCode", "com.todesktop.230313mzl4w4u92",
        "dev.zed.Zed", "com.sublimetext.4", "com.jetbrains.intellij", "com.jetbrains.pycharm", "com.jetbrains.WebStorm",
        "com.tinyspeck.slackmacgap", "com.hnc.Discord"
    ]
    /// A domain with its subdomains, optionally followed by a path
    var disabledWebsites = ["slack.com", "discord.com", "github.com"]
}

extension Preferences {
    private static let key = "preferences"

    /// Settings added in a later version start at their default
    static func load(from store: UserDefaults = .standard) -> Preferences {
        guard let saved = store.dictionary(forKey: key), var values = try? Preferences().values() else { return Preferences() }
        values.merge(saved) { $1 }
        guard let data = try? PropertyListSerialization.data(fromPropertyList: values, format: .binary, options: 0) else { return Preferences() }
        return (try? PropertyListDecoder().decode(Preferences.self, from: data)) ?? Preferences()
    }

    func save(to store: UserDefaults = .standard) {
        store.set(try? values(), forKey: Self.key)
    }

    private func values() throws -> [String: Any]? {
        try PropertyListSerialization.propertyList(from: PropertyListEncoder().encode(self), format: nil) as? [String: Any]
    }
}

/// The settings in use, saved on every change
@MainActor @Observable
final class Settings {
    var current = Preferences.load() {
        didSet {
            guard current != oldValue else { return }
            current.save()
            onChange?(oldValue)
        }
    }
    @ObservationIgnored var onChange: ((_ old: Preferences) -> Void)?
}
