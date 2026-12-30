import Foundation

/// Finds items by shortcode and keyword
struct Search {
    let items: [Item]
    private var uses: [Int]
    // one block of text per item, every phrase as "\n phrase" with a final "\n"
    // so " so" finds words starting with so, and "\n sob\n" finds exactly sob
    private let shortcodes: [[UInt8]]
    private let keywords: [[UInt8]]

    /// Items that match equally well keep the order they are given in
    init(items: [Item], uses: [String: Int]) {
        self.items = items
        self.uses = items.map { uses[$0.id] ?? 0 }
        shortcodes = items.map { Self.block($0.shortcodes.map { $0[...] }) }
        keywords = items.map { Self.block($0.keywords.split(separator: "|")) }
    }

    func matches(_ query: String, fuzzy: Bool, limit: Int) -> [Item] {
        let query = Self.fold(query[...])
        guard !query.isEmpty else { return [] }
        let word = [Self.space] + query
        let ranked = items.indices.compactMap { index -> (step: Int, index: Int)? in
            if Self.contains(shortcodes[index], word) { return (0, index) }
            if Self.contains(keywords[index], word) { return (1, index) }
            if fuzzy, Self.resembles(shortcodes[index], query) { return (2, index) }
            return nil
        }
        return ranked
            .sorted { ($0.step, -uses[$0.index], $0.index) < ($1.step, -uses[$1.index], $1.index) }
            .prefix(limit)
            .map { items[$0.index] }
    }

    func item(named shortcode: String) -> Item? {
        let line = [Self.newline, Self.space] + Self.fold(shortcode[...]) + [Self.newline]
        return shortcodes.firstIndex { Self.contains($0, line) }.map { items[$0] }
    }

    mutating func recordUse(of id: Item.ID) {
        if let index = items.firstIndex(where: { $0.id == id }) { uses[index] += 1 }
    }

    // MARK: matching

    private static let space = UInt8(ascii: " ")
    private static let newline = UInt8(ascii: "\n")

    private static func block(_ phrases: [Substring]) -> [UInt8] {
        phrases.reduce(into: phrases.isEmpty ? [] : [newline]) { $0 += [space] + fold($1) + [newline] }
    }

    /// -, _ and accents make no difference
    private static func fold(_ text: Substring) -> [UInt8] {
        let isPlain = text.utf8.allSatisfy { $0 < 128 }
        let folded = isPlain ? text.lowercased() : text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        return folded.utf8.map { $0 == UInt8(ascii: "-") || $0 == UInt8(ascii: "_") ? space : $0 }
    }

    private static func contains(_ block: [UInt8], _ pattern: [UInt8]) -> Bool {
        block.withUnsafeBytes { block in
            pattern.withUnsafeBytes { memmem(block.baseAddress, block.count, $0.baseAddress, $0.count) != nil }
        }
    }

    /// One phrase has the letters in order, the first of them starting a word
    private static func resembles(_ block: [UInt8], _ query: [UInt8]) -> Bool {
        var next = 0
        var previous = newline
        for byte in block {
            if byte == newline { next = 0 }
            if byte == query[next], next > 0 || previous == space {
                next += 1
                if next == query.count { return true }
            }
            previous = byte
        }
        return false
    }
}
