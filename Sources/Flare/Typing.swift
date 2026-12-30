import AppKit

/// Listens to typing in every app, picks matches and inserts the chosen one
///
/// The listener has its own thread, so a busy window never delays typing. State belongs to that thread, use perform to change it
final class Typing {
    /// Called on the main thread with the matches to show and the selected one, empty to close the popup
    var onMatches: (([Item], Int) -> Void)?
    /// Called on the main thread after an insert
    var onInsert: ((Item) -> Void)?

    var search: Search
    var isPaused = false
    private var matcher = Matcher()
    private var matches: [Item] = []
    private var selected = 0
    private var tap: CFMachPort?
    private var loop: CFRunLoop?

    init(search: Search) {
        self.search = search
    }

    func start() {
        guard loop == nil else { return }
        let isReady = DispatchSemaphore(value: 0)
        let thread = Thread { [self] in
            loop = CFRunLoopGetCurrent()
            listen()
            isReady.signal()
            CFRunLoopRun()
        }
        thread.name = "Typing"
        thread.qualityOfService = .userInteractive
        thread.start()
        isReady.wait()
    }

    /// Runs on the listener's thread
    func perform(_ change: @escaping (Typing) -> Void) {
        guard let loop else { return change(self) }
        CFRunLoopPerformBlock(loop, CFRunLoopMode.commonModes.rawValue) { change(self) }
        CFRunLoopWakeUp(loop)
    }

    func reset() {
        matcher.reset()
        show([])
    }

    func insert(_ item: Item, post: (CGEvent) -> Void = { $0.post(tap: .cgSessionEventTap) }) {
        insert(item, replacing: matcher.typedLength, post: post)
    }

    /// Returns whether the key goes on to the front app
    func handle(_ event: CGEvent, post: (CGEvent) -> Void) -> Bool {
        if isPaused || event.getIntegerValueField(.eventSourceUserData) == Inserter.mark { return true }
        if !event.flags.isDisjoint(with: [.maskCommand, .maskControl]) {
            reset()
            return true
        }
        let key = event.getIntegerValueField(.keyboardEventKeycode)
        if !matches.isEmpty {
            switch key {
            case 36, 48, 76: // return, tab, enter
                insert(matches[selected], post: post)
                return false
            case 53: // escape
                reset()
                return false
            case 125, 126: // down, up
                show(matches, selected: (selected + (key == 125 ? 1 : matches.count - 1)) % matches.count)
                return false
            default: break
            }
        }
        switch key {
        case 51 where !event.flags.contains(.maskAlternate): // delete
            matcher.delete()
        case 51, 115...117, 119, 121, 123...126: // option delete, forward delete, arrows and page keys
            matcher.reset()
        default:
            for character in event.characters {
                let length = matcher.typedLength
                if let shortcode = matcher.type(character), let item = search.item(named: shortcode) {
                    insert(item, replacing: length, post: post)
                    return false
                }
            }
        }
        show(matcher.query.map { search.matches($0, fuzzy: false, limit: 8) } ?? [])
        return true
    }

    private func insert(_ item: Item, replacing length: Int, post: (CGEvent) -> Void) {
        Inserter.replace(length, with: item.content, post: post)
        search.recordUse(of: item.id)
        reset()
        DispatchQueue.main.async { [onInsert] in onInsert?(item) }
    }

    private func show(_ items: [Item], selected: Int = 0) {
        guard !items.isEmpty || !matches.isEmpty else { return }
        matches = items
        self.selected = selected
        DispatchQueue.main.async { [onMatches] in onMatches?(items, selected) }
    }

    private func listen() {
        let callback: CGEventTapCallBack = { proxy, type, event, context in
            let typing = Unmanaged<Typing>.fromOpaque(context!).takeUnretainedValue()
            if type == .keyDown {
                return typing.handle(event, post: { $0.tapPostEvent(proxy) }) ? Unmanaged.passUnretained(event) : nil
            }
            // macOS switches a slow listener off. Without access it has to stay off, or the keyboard would hang
            if let tap = typing.tap, AXIsProcessTrusted() { CGEvent.tapEnable(tap: tap, enable: true) }
            return Unmanaged.passUnretained(event)
        }
        tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                eventsOfInterest: 1 << CGEventType.keyDown.rawValue, callback: callback,
                                userInfo: Unmanaged.passUnretained(self).toOpaque())
        guard let tap else { return }
        CFRunLoopAddSource(CFRunLoopGetCurrent(), CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes)
    }
}

private extension CGEvent {
    var characters: String {
        var length = 0
        var units = [UniChar](repeating: 0, count: 8)
        keyboardGetUnicodeString(maxStringLength: units.count, actualStringLength: &length, unicodeString: &units)
        return String(utf16CodeUnits: units, count: length)
    }
}
