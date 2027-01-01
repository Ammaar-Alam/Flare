import Foundation

/// An item and the name to show for what was typed
struct Match: Equatable {
    let item: Item
    let shortcode: String
    /// The related word that was typed, nil when the shortcode has it
    var word: String?

    /// The person's own text has no name
    var label: String { item.name.isEmpty ? shortcode : item.name }
}

/// Finds items by shortcode and related words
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

    /// Letters may be skipped only when nothing else matches
    func matches(_ query: String, relatedWords: Bool = true, skippedLetters: Bool = true, limit: Int) -> [Match] {
        let query = Self.fold(query)
        guard !query.isEmpty else { return [] }
        let word = [Self.space] + query
        let whole = [Self.newline] + word + [Self.newline]
        var found = ranked { index in
            if Self.contains(shortcodes[index], whole) { return .exact }
            if Self.contains(shortcodes[index], word) { return .shortcode }
            guard relatedWords, Self.contains(keywords[index], word) else { return nil }
            return Self.contains(keywords[index], whole) ? .word : .partOfWord
        }
        if found.isEmpty, skippedLetters, query.count > 2 {
            found = ranked { index in
                Self.resembles(shortcodes[index], query) ? .shortcode : relatedWords && Self.resembles(keywords[index], query) ? .partOfWord : nil
            }
        }
        return found.prefix(limit).map { match(items[$0], word) }
    }

    private enum Fit { case exact, shortcode, word, partOfWord }

    private func ranked(_ fit: (Int) -> Fit?) -> [Int] {
        items.indices
            .compactMap { index -> (order: (Int, Int, Int), index: Int)? in
                guard let fit = fit(index) else { return nil }
                // a finished related word is as good as a started shortcode, then use decides
                let step = switch fit { case .exact: 0; case .shortcode, .word: 1; case .partOfWord: 2 }
                // symbols come after everything else
                return ((items[index].kind == .symbol ? step + 3 : step, -uses[index], fit == .shortcode ? 0 : 1), index)
            }
            .sorted { ($0.order.0, $0.order.1, $0.order.2, $0.index) < ($1.order.0, $1.order.1, $1.order.2, $1.index) }
            .map(\.index)
    }

    private func match(_ item: Item, _ word: [UInt8]) -> Match {
        func first(of phrases: [String]) -> String? { phrases.first { Self.contains(Self.block([$0[...]]), word) } }
        if let shortcode = first(of: item.shortcodes) { return Match(item: item, shortcode: shortcode) }
        return Match(item: item, shortcode: item.shortcodes.min { $0.count < $1.count } ?? item.name,
                     word: first(of: item.keywords.split(separator: "|").map(String.init)))
    }

    func item(named shortcode: String) -> Item? {
        let line = [Self.newline, Self.space] + Self.fold(shortcode) + [Self.newline]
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
    static func fold(_ text: some StringProtocol) -> [UInt8] {
        let isPlain = text.utf8.allSatisfy { $0 < 128 }
        let folded = isPlain ? text.lowercased() : text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        return folded.utf8.map { $0 == UInt8(ascii: "-") || $0 == UInt8(ascii: "_") ? space : $0 }
    }

    private static func contains(_ block: [UInt8], _ pattern: [UInt8]) -> Bool {
        block.withUnsafeBytes { block in
            pattern.withUnsafeBytes { memmem(block.baseAddress, block.count, $0.baseAddress, $0.count) != nil }
        }
    }

    /// One phrase has the letters in order, the first of them starting a word, with few others in between
    private static func resembles(_ block: [UInt8], _ query: [UInt8]) -> Bool {
        var next = 0
        var skipped = 0
        var previous = newline
        for byte in block {
            if byte == newline || skipped > 1 + query.count / 2 { (next, skipped) = (0, 0) }
            if byte == query[next], next > 0 || previous == space {
                next += 1
                if next == query.count { return true }
            } else if next > 0 {
                skipped += 1
            }
            previous = byte
        }
        return false
    }
}
