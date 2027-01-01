import AppKit

/// Pastes something that cannot be typed, then puts back what the person had copied
@MainActor
final class Clipboard: NSObject, NSPasteboardItemDataProvider {
    typealias Contents = [NSPasteboard.PasteboardType: Data]

    // clipboard managers skip contents marked like this
    private static let transient = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")

    /// Password managers mark passwords like this, and clear only the copy they made themselves
    private static let concealed = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")

    private static var current: Clipboard?

    private let board: NSPasteboard
    private let contents: Contents
    private let onDone: () -> Void
    private var previous: [Contents] = []
    private var change = 0
    private var ending: Timer?

    private init(_ contents: Contents, on board: NSPasteboard, onDone: @escaping () -> Void) {
        self.contents = contents
        self.board = board
        self.onDone = onDone
    }

    /// Calls press once the contents are ready, and onDone once the clipboard is back to what it was
    static func lend(_ contents: Contents, on board: NSPasteboard = .general, press: () -> Void, onDone: @escaping () -> Void) {
        // or the earlier loan would be mistaken for what the person copied
        settle()
        // the pasteboard keeps the loan until it takes the contents back
        let loan = Clipboard(contents, on: board, onDone: onDone)
        if board.types?.contains(concealed) == true {
            NSSound.beep()
            return onDone()
        }
        let change = board.changeCount
        let items = board.pasteboardItems
        loan.previous = (items ?? []).map { item in
            Contents(uniqueKeysWithValues: item.types.compactMap { type in item.data(forType: type).map { (type, $0) } })
        }
        // all of it has to be readable, or it could not be put back
        guard let items, zip(items, loan.previous).allSatisfy({ $0.types.count == $1.count }), !items.isEmpty || board.types?.isEmpty == true else {
            NSSound.beep()
            return onDone()
        }
        // something was copied while reading, which can take a while
        guard board.changeCount == change else { return lend(contents, on: board, press: press, onDone: onDone) }
        let item = NSPasteboardItem()
        item.setDataProvider(loan, forTypes: Array(contents.keys))
        item.setData(Data(), forType: transient)
        // stays off the person's other devices
        board.prepareForNewContents(with: .currentHostOnly)
        let isReady = board.writeObjects([item])
        loan.change = board.changeCount
        current = loan
        guard isReady else { return loan.giveBack() }
        loan.end(after: 2)
        press()
    }

    /// Returns whether it worked
    @discardableResult
    static func copy(_ contents: Contents, on board: NSPasteboard = .general) -> Bool {
        board.clearContents()
        return board.writeObjects([item(contents)])
    }

    nonisolated func pasteboard(_ pasteboard: NSPasteboard?, item: NSPasteboardItem, provideDataForType type: NSPasteboard.PasteboardType) {
        MainActor.assumeIsolated {
            if let data = contents[type] { item.setData(data, forType: type) }
            // apps read several types one after another
            end(after: 0.3)
        }
    }

    private func end(after delay: TimeInterval) {
        ending?.invalidate()
        let ending = Timer(timeInterval: delay, repeats: false) { _ in
            MainActor.assumeIsolated { self.giveBack() }
        }
        // common, so an open dialog does not hold it up
        RunLoop.main.add(ending, forMode: .common)
        self.ending = ending
    }

    /// Ends a loan early. Call before quitting, or the clipboard would be left empty, and when a paste is cancelled
    static func settle() { current?.giveBack() }

    private func giveBack() {
        ending?.invalidate()
        ending = nil
        Self.current = nil
        // something copied in the meantime stays
        if board.changeCount == change {
            board.prepareForNewContents(with: .currentHostOnly)
            // tried again, because nothing else has these contents any more
            _ = (0..<3).contains { _ in board.writeObjects(previous.map(Self.item)) }
        }
        onDone()
    }

    private static func item(_ contents: Contents) -> NSPasteboardItem {
        let item = NSPasteboardItem()
        for (type, data) in contents { item.setData(data, forType: type) }
        return item
    }
}

extension Item {
    /// What the clipboard holds for this item, nil when its image is missing
    func clipboardContents(as text: String) -> Clipboard.Contents? {
        guard kind == .image else { return [.string: Data(text.utf8)] }
        guard let file, let data = try? Data(contentsOf: file) else { return nil }
        var contents: Clipboard.Contents = [.fileURL: file.dataRepresentation]
        // chat apps attach the file, text editors take the picture itself
        if let type = try? file.resourceValues(forKeys: [.contentTypeKey]).contentType { contents[.init(type.identifier)] = data }
        return contents
    }
}
