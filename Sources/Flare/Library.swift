import Foundation

/// Every item, the person's own additions and how often each one is used
final class Library {
    private(set) var search: Search
    /// Times each item was inserted, by item id
    private(set) var uses: [String: Int]
    /// The person's own shortcuts for built-in items, by item id
    private(set) var shortcuts: [String: [String]]

    private let catalog: [Item]
    private let folder: URL

    init(catalog: [Item], folder: URL) {
        self.catalog = catalog
        self.folder = folder
        uses = Self.read([String: Int].self, "usage.json", in: folder) ?? [:]
        shortcuts = Self.read([String: [String]].self, "shortcuts.json", in: folder) ?? [:]
        search = Search(items: [], uses: [:])
        rebuild()
    }

    func recordUse(of id: Item.ID) throws {
        uses[id, default: 0] += 1
        search.recordUse(of: id)
        try write(uses, "usage.json")
    }

    /// Brings in counts and shortcuts from another app, safe to repeat because the larger count wins
    func merge(uses: [String: Int], shortcuts: [String: [String]]) throws {
        self.uses.merge(uses, uniquingKeysWith: max)
        for (id, codes) in shortcuts {
            let known = self.shortcuts[id] ?? []
            self.shortcuts[id] = known + codes.filter { !known.contains($0) }
        }
        rebuild()
        try write(self.uses, "usage.json")
        try write(self.shortcuts, "shortcuts.json")
    }

    private func rebuild() {
        // a shortcut the person chose belongs to that item alone
        let taken = Set(shortcuts.values.joined())
        let items = catalog.map { item in
            guard !taken.isEmpty else { return item }
            var item = item
            item.shortcodes = (shortcuts[item.id] ?? []) + item.shortcodes.filter { !taken.contains($0) }
            return item
        }
        search = Search(items: items, uses: uses)
    }

    // MARK: files

    private static func read<Value: Decodable>(_ type: Value.Type, _ name: String, in folder: URL) -> Value? {
        let url = folder.appending(path: name)
        guard let data = try? Data(contentsOf: url) else { return nil }
        if let value = try? JSONDecoder().decode(type, from: data) { return value }
        // kept aside, so the next save does not replace something that could be repaired
        try? FileManager.default.moveItem(at: url, to: folder.appending(path: "\(UUID().uuidString)-damaged-\(name)"))
        return nil
    }

    private func write(_ value: some Encodable, _ name: String) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(value).write(to: folder.appending(path: name), options: .atomic)
    }
}
