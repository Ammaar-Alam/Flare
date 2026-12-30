import AppKit

/// Listens to typing in every app, picks matches and inserts the chosen one
///
/// The listener has its own thread, so a busy window never delays typing. State belongs to that thread, use perform to change it
final class Typing {
    // all called on the main thread

    /// The matches to show and the selected row, where the row after the last match browses. Empty closes the popup
    var onMatches: (([Match], Int) -> Void)?
    /// A shortcode may be starting
    var onTrigger: (() -> Void)?
    /// An item was inserted as this text
    var onInsert: ((Item, String) -> Void)?
    /// Asks for an item that cannot be typed to be pasted. Typing waits until the last argument is called
    var onPaste: ((Item, String, @escaping () -> Void) -> Void)?
    /// Asks for the browser, searching for what was typed
    var onBrowse: ((String) -> Void)?

    var search: Search
    var preferences = Preferences() { didSet { configure() } }
    var isPaused = false
    private var matcher = Matcher()
    private var matches: [Match] = []
    private var selected = 0
    /// Keys pressed during a paste, nil when there is none
    private var held: [CGEvent]?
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
        if event.getIntegerValueField(.eventSourceUserData) == Inserter.mark { return true }
        if held != nil {
            if let copy = event.copy() { held?.append(copy) }
            return false
        }
        if let shortcut = preferences.browseShortcut, shortcut.matches(event) {
            browse("")
            return false
        }
        if isPaused { return true }
        if !event.flags.isDisjoint(with: [.maskCommand, .maskControl]) {
            reset()
            return true
        }
        let key = event.getIntegerValueField(.keyboardEventKeycode)
        if !matches.isEmpty {
            switch key {
            case 36, 48, 76: // return, tab, enter
                if selected < matches.count { insert(matches[selected].item, post: post) } else { browse() }
                return false
            case 53: // escape
                reset()
                return false
            case 125, 126: // down, up
                show(matches, selected: (selected + (key == 125 ? 1 : matches.count)) % (matches.count + 1))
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
                if matcher.isOpening { DispatchQueue.main.async { [onTrigger] in onTrigger?() } }
            }
        }
        show(matcher.query.map {
            search.matches($0, relatedWords: preferences.relatedWords, skippedLetters: preferences.skippedLetters, limit: 8)
        } ?? [])
        return true
    }

    private func insert(_ item: Item, replacing length: Int, post: (CGEvent) -> Void) {
        let text = item.kind == .text ? Snippet.expand(item.content) : item.toned(preferences.skinTone)
        // a typed new line would send the message in chat apps
        let isPasted = item.kind == .image || text.contains(where: \.isNewline)
        Inserter.replace(length, with: isPasted ? "" : text, post: post)
        search.recordUse(of: item.id)
        reset()
        if isPasted { held = [] }
        DispatchQueue.main.async { [self] in
            if isPasted { onPaste?(item, text) { self.perform { $0.release() } } }
            onInsert?(item, text)
        }
    }

    /// Continues with the keys pressed during a paste
    private func release(post: (CGEvent) -> Void = { $0.post(tap: .cgSessionEventTap) }) {
        let events = held ?? []
        held = nil
        for event in events where handle(event, post: post) {
            event.setIntegerValueField(.eventSourceUserData, value: Inserter.mark)
            post(event)
        }
    }

    func browse() { browse(matcher.query ?? "") }

    private func browse(_ query: String) {
        reset()
        DispatchQueue.main.async { [onBrowse] in onBrowse?(query) }
    }

    private func configure() {
        matcher = Matcher(trigger: preferences.trigger.first ?? ":", isDouble: preferences.isDoubleTrigger, popupLength: preferences.popupLength)
        show([])
    }

    private func show(_ found: [Match], selected: Int = 0) {
        guard !found.isEmpty || !matches.isEmpty else { return }
        matches = found
        self.selected = selected
        DispatchQueue.main.async { [onMatches] in onMatches?(found, selected) }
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

extension Preferences.Shortcut {
    private static let modifiers: CGEventFlags = [.maskCommand, .maskControl, .maskAlternate, .maskShift]

    init(key: UInt16, modifiers: NSEvent.ModifierFlags, label: String) {
        self.init(key: Int64(key), modifiers: CGEventFlags(rawValue: UInt64(modifiers.rawValue)).intersection(Self.modifiers).rawValue, label: label)
    }

    func matches(_ event: CGEvent) -> Bool {
        event.getIntegerValueField(.keyboardEventKeycode) == key && event.flags.intersection(Self.modifiers).rawValue == modifiers
    }
}

extension CGEvent {
    var characters: String {
        var length = 0
        var units = [UniChar](repeating: 0, count: 64)
        keyboardGetUnicodeString(maxStringLength: units.count, actualStringLength: &length, unicodeString: &units)
        return String(utf16CodeUnits: units, count: length)
    }
}
