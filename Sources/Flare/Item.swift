import Foundation

/// Anything Flare can insert
struct Item: Codable, Equatable, Identifiable {
    enum Kind: String, Codable { case emoji, symbol, text, image }

    var kind: Kind
    var category: String
    /// The text to insert, or the file name of an image
    var content: String
    var name: String
    var shortcodes: [String]
    /// Extra words to find it by, lowercase without accents and separated by |
    var keywords = ""
    /// The same emoji from the lightest to the darkest skin tone, empty when it has none
    var tones: [String] = []
    /// Where the library keeps the image
    var file: URL?

    var id: String { content }

    private enum CodingKeys: CodingKey { case kind, category, content, name, shortcodes, keywords, tones }

    /// What inserting it gives right now
    func text(tone: Int) -> String {
        kind == .text ? Snippet.expand(content) : toned(tone)
    }

    /// 0 for no skin tone, then 1 to 5 from light to dark
    func toned(_ tone: Int) -> String {
        tone > 0 && tone <= tones.count ? tones[tone - 1] : content
    }

    /// Reads the bundled list that scripts/make-catalog.py writes
    static func catalog(at url: URL) throws -> [Item] {
        try String(contentsOf: url, encoding: .utf8).split(separator: "\n").compactMap { line in
            let columns = line.split(separator: "\t", omittingEmptySubsequences: false)
            guard columns.count == 7, let kind = Kind(rawValue: String(columns[0])) else { return nil }
            return Item(kind: kind, category: String(columns[1]), content: String(columns[2]), name: String(columns[3]),
                        shortcodes: columns[4].split(separator: "|").map(String.init), keywords: String(columns[5]),
                        tones: columns[6].split(separator: "|").map(String.init))
        }
    }
}
