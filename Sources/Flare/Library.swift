import Foundation

/// Every item, the person's own additions and how often each one is used
@MainActor @Observable
final class Library {
    /// The category of everything the person added
    static let own = "Yours"

    private(set) var search = Search(items: [], uses: [:])
    /// Times each item was inserted, by item id
    private(set) var uses: [Item.ID: Int]
    /// The person's own shortcuts for any item, by item id
    private(set) var shortcuts: [Item.ID: [String]]
    private var additions: [Item]

    /// The bundled items
    var catalog: [Item] { didSet { rebuild() } }
    /// Called when items or shortcuts change, not when an item is used
    @ObservationIgnored var onChange: ((Search) -> Void)?
    private let folder: URL
    /// Files that could be neither read nor set aside, and must not be replaced
    private let locked: Set<String>

    init(catalog: [Item], folder: URL) {
        self.catalog = catalog
        self.folder = folder
        var locked: Set<String> = []
        uses = Self.read([String: Int].self, "usage.json", in: folder, locked: &locked) ?? [:]
        shortcuts = Self.read([String: [String]].self, "shortcuts.json", in: folder, locked: &locked) ?? [:]
        additions = Self.read([Item].self, "items.json", in: folder, locked: &locked) ?? []
        self.locked = locked
        rebuild()
    }

    func recordUse(of id: Item.ID) throws {
        uses[id, default: 0] += 1
        search.recordUse(of: id)
        try write(uses, "usage.json")
    }

    /// Brings in counts and shortcuts from another app, safe to repeat because the larger count wins
    func merge(uses: [Item.ID: Int], shortcuts: [Item.ID: [String]]) throws {
        self.uses.merge(uses, uniquingKeysWith: max)
        for (id, codes) in shortcuts {
            // one the person has moved to another item stays there
            let taken = taken(self.shortcuts)
            self.shortcuts[id, default: []] += codes.filter { !taken.contains(Search.fold($0)) }
        }
        try write(self.uses, "usage.json")
        try save()
    }

    // MARK: the person's own items

    /// Text that is already an item only gets the shortcut
    func add(text: String, shortcut: String) throws {
        if !search.items.contains(where: { $0.id == text }) {
            additions.append(Item(kind: .text, category: Self.own, content: text, name: "", shortcodes: []))
        }
        try addShortcut(shortcut, to: text)
    }

    /// Copies the files, so moving the originals does not matter. Each file name becomes a shortcut
    func add(images originals: [URL]) throws {
        try FileManager.default.createDirectory(at: images, withIntermediateDirectories: true)
        // the ones before a file that fails are kept
        let result = Result {
            for original in originals {
                let title = original.deletingPathExtension().lastPathComponent
                let name = "\(UUID().uuidString).\(original.pathExtension.lowercased())"
                try FileManager.default.copyItem(at: original, to: images.appending(path: name))
                additions.append(Item(kind: .image, category: Self.own, content: name, name: title, shortcodes: []))
                let shortcut = Self.shortcode(from: title)
                assign(shortcut.isEmpty ? "image" : shortcut, to: name)
            }
        }
        try save()
        try result.get()
    }

    /// Keeps the shortcuts and the count
    func change(_ item: Item, to text: String) throws {
        guard let index = additions.firstIndex(where: { $0.id == item.id }), !text.isEmpty, !search.items.contains(where: { $0.id == text }) else { return }
        additions[index].content = text
        shortcuts[text] = shortcuts.removeValue(forKey: item.id)
        uses[text] = uses.removeValue(forKey: item.id)
        try write(uses, "usage.json")
        try save()
    }

    func remove(_ item: Item) throws {
        additions.removeAll { $0.id == item.id }
        shortcuts[item.id] = nil
        uses[item.id] = nil
        try write(uses, "usage.json")
        try save()
        if let file = item.file { try FileManager.default.trashItem(at: file, resultingItemURL: nil) }
    }

    /// A shortcut belongs to one item, the newest one
    func addShortcut(_ text: String, to id: Item.ID) throws {
        let shortcut = Self.shortcode(from: text)
        guard !shortcut.isEmpty else { return }
        assign(shortcut, to: id)
        try save()
    }

    private func assign(_ shortcut: String, to id: Item.ID) {
        shortcuts = shortcuts.mapValues { $0.filter { Search.fold($0) != Search.fold(shortcut) } }.filter { !$0.value.isEmpty }
        shortcuts[id, default: []].append(shortcut)
    }

    func removeShortcut(_ shortcut: String, from id: Item.ID) throws {
        shortcuts[id]?.removeAll { $0 == shortcut }
        if shortcuts[id]?.isEmpty == true { shortcuts[id] = nil }
        try save()
    }

    /// Only what can be typed between two triggers
    nonisolated static func shortcode(from text: String) -> String {
        text.lowercased().split { !($0.isLetter || $0.isNumber || "+-_".contains($0)) }.joined(separator: "-")
    }

    /// As the search sees them, where rolling-eyes and rolling_eyes are the same
    private func taken(_ shortcuts: [Item.ID: [String]]) -> Set<[UInt8]> {
        Set(shortcuts.values.joined().map { Search.fold($0) })
    }

    private func rebuild() {
        // a shortcut the person chose belongs to that item alone
        let taken = taken(shortcuts)
        let items = (additions + catalog).map { item in
            guard !taken.isEmpty || item.kind == .image else { return item }
            var item = item
            item.shortcodes = (shortcuts[item.id] ?? []) + item.shortcodes.filter { !taken.contains(Search.fold($0)) }
            if item.kind == .image {
                item.file = images.appending(path: item.content)
                // found by it even when the shortcuts are others
                item.keywords = item.name
            }
            return item
        }
        search = Search(items: items, uses: uses)
        onChange?(search)
    }

    // MARK: files

    private var images: URL { folder.appending(path: "Images") }

    private func save() throws {
        rebuild()
        try write(additions, "items.json")
        try write(shortcuts, "shortcuts.json")
    }

    private static func read<Value: Decodable>(_ type: Value.Type, _ name: String, in folder: URL, locked: inout Set<String>) -> Value? {
        let url = folder.appending(path: name)
        do {
            return try JSONDecoder().decode(type, from: Data(contentsOf: url))
        } catch CocoaError.fileReadNoSuchFile {
            return nil
        } catch {
            // kept aside, so the next save does not replace something that could be repaired
            do { try FileManager.default.moveItem(at: url, to: folder.appending(path: "\(UUID().uuidString)-damaged-\(name)")) } catch { locked.insert(name) }
            return nil
        }
    }

    private func write(_ value: some Encodable, _ name: String) throws {
        if locked.contains(name) { throw CocoaError(.fileWriteNoPermission, userInfo: [NSFilePathErrorKey: folder.appending(path: name).path]) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(value).write(to: folder.appending(path: name), options: .atomic)
    }
}
