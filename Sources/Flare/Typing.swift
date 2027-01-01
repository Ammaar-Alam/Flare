import AppKit
import os

/// An item on its way through the clipboard
struct Paste {
    let item: Item
    let text: String
    let isCancelled: () -> Bool
    /// Call once the clipboard is ready
    let press: () -> Void
    let done: () -> Void
}

/// Listens to typing in every app, picks matches and inserts the chosen one
///
/// The listener has its own thread, so a busy window never delays typing. State belongs to that thread, use perform to change it
final class Typing {
    // all called on the main thread

    /// The matches to show and the selected row, where the row after the last match browses. Empty closes the popup
    var onMatches: (([Match], Int) -> Void)?
    /// A shortcode may be starting. Asks whether Flare may act here
    var onTrigger: ((_ answer: @escaping (Bool) -> Void) -> Void)?
    /// An item was inserted, as this text unless it was pasted
    var onInsert: ((Item, String?) -> Void)?
    /// Asks for the clipboard to hold an item that cannot be typed. Typing waits from here until done
    var onPaste: ((Paste) -> Void)?
    /// Asks for the browser, searching for what was typed
    var onBrowse: ((String) -> Void)?

    /// Selects the text before the cursor if the app allows it, called on the listener's thread
    var select: (String) -> Bool = { _ in false }

    /// The app that gets the keys right now, called on the listener's thread
    var destination: () -> pid_t? = { nil }

    /// Sends keys that do not answer one from the listener
    var post: (CGEvent) -> Void = { $0.post(tap: .cgSessionEventTap) }

    var search: Search
    var preferences = Preferences() { didSet { configure() } }
    var isPaused = false
    private var matcher = Matcher()
    private var matches: [Match] = []
    private var selected = 0
    /// Keys pressed during a paste, nil when there is none
    private var held: [CGEvent]?
    private var pasting: DispatchWorkItem?
    /// Command-V was sent and cannot be taken back, so the clipboard has to stay until the app has read it
    private(set) var isPasted = false
    /// Where the held keys belong
    private var target: (pid_t?, Int) = (nil, 0)
    /// Whether that is still where the paste went, and so a website Flare may act on
    private var isSamePlace = true
    private let moves = OSAllocatedUnfairLock(initialState: 0)
    /// Whether Flare is off on this website is not known yet
    private var isChecking = false
    /// Counts shortcodes, so a late answer for an earlier one is ignored
    private var checks = 0
    private var tap: CFMachPort?
    private var loop: CFRunLoop?

    init(search: Search) {
        self.search = search
    }

    /// Safe to repeat, for example after Accessibility was off for a while
    func start() {
        guard loop == nil else { return perform { $0.listen() } }
        let isReady = DispatchSemaphore(value: 0)
        let thread = Thread { [self] in
            loop = CFRunLoopGetCurrent()
            // keeps the thread alive while there is nothing to listen to
            RunLoop.current.add(Port(), forMode: .common)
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

    /// Call when the cursor moves, before reset. Takes effect at once, also while the listener waits for an app
    func stopInserting() { moves.withLock { $0 += 1 } }

    /// Changes with every move. Flare may not have heard of an app switch yet, so the app is part of it
    private func place() -> (pid_t?, Int) { (destination(), moves.withLock { $0 }) }

    func reset() {
        matcher.reset()
        isChecking = false
        show([])
        // the cursor moved during a paste, so neither it nor the keys may land there.
        // after Command-V new keys still wait, or another one could paste the same
        if isPasted { (held, target, isSamePlace) = ([], place(), false) } else { resume() }
    }

    private func check() {
        isChecking = true
        checks += 1
        let check = checks
        DispatchQueue.main.async { [self] in
            onTrigger? { isAllowed in
                self.perform {
                    guard $0.isChecking, $0.checks == check else { return }
                    guard isAllowed else { return $0.reset() }
                    $0.isChecking = false
                    $0.search(for: $0.matcher.query)
                }
            }
        }
    }

    /// Does nothing when the popup closed in the meantime
    func insert(_ item: Item) {
        guard matches.contains(where: { $0.item.id == item.id }) else { return }
        insert(item, replacing: matcher.typed, post: post)
    }

    /// Returns whether the key goes on to the front app. Keys from during a paste are still on the website it was allowed on
    func handle(_ event: CGEvent, isAllowed: Bool = false, post: (CGEvent) -> Void) -> Bool {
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
        // text from another tool has to arrive whole
        if event.characters.count > 1 {
            reset()
            return true
        }
        let key = event.getIntegerValueField(.keyboardEventKeycode)
        if !matches.isEmpty {
            switch key {
            case 36, 48, 76: // return, tab, enter
                if selected < matches.count { insert(matches[selected].item, replacing: matcher.typed, post: post) } else { browse() }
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
            if let character = event.characters.first {
                let typed = matcher.typed
                if let shortcode = matcher.type(character), !isChecking, let item = search.item(named: shortcode) {
                    insert(item, replacing: typed, closing: event.copy(), post: post)
                    return false
                }
                if matcher.isOpening, !isAllowed, !preferences.disabledWebsites.isEmpty { check() }
            }
        }
        search(for: matcher.query)
        return true
    }

    private func search(for query: String?) {
        guard !isChecking, let query else { return show([]) }
        show(search.matches(query, relatedWords: preferences.relatedWords, skippedLetters: preferences.skippedLetters, limit: 8))
    }

    private func insert(_ item: Item, replacing typed: String, closing: CGEvent? = nil, post: (CGEvent) -> Void) {
        let text = item.text(tone: preferences.skinTone)
        // a typed new line would send the message in chat apps
        if item.kind == .image || text.contains(where: \.isNewline) { return paste(item, text, replacing: typed, closing: closing) }
        // replacing a selection is one step, deleting shows every letter go in slower apps.
        // a field that cannot select it is usually still catching up, and the deletions arrive after the letters
        let start = place()
        let isSelected = select(typed)
        // selecting can take a while
        guard place() == start else { return reset() }
        if !isSelected { Inserter.delete(typed.count, post: post) }
        Inserter.type(text, post: post)
        search.recordUse(of: item.id)
        reset()
        DispatchQueue.main.async { [onInsert] in onInsert?(item, text) }
    }

    /// The shortcode stays until the clipboard is ready, and gets its closing trigger back when that fails
    private func paste(_ item: Item, _ text: String, replacing typed: String, closing: CGEvent?) {
        reset()
        // marked, so it comes back as text and does not start a shortcode
        closing?.setIntegerValueField(.eventSourceUserData, value: Inserter.mark)
        held = closing.map { [$0] } ?? []
        (target, isSamePlace) = (place(), true)
        // weak, because the work holds on to it too
        weak var current: DispatchWorkItem?
        // does nothing once the paste was cancelled or is over
        let whilePasting = { [self] (change: @escaping (Typing) -> Void) in perform { if let current, $0.pasting === current { change($0) } } }
        let work = DispatchWorkItem { [self] in
            let key = Inserter.pasteKey
            onPaste?(Paste(item: item, text: text, isCancelled: { current?.isCancelled ?? true }, press: {
                whilePasting {
                    let isSelected = $0.select(typed)
                    guard $0.place() == $0.target else { return $0.reset() }
                    $0.held?.removeFirst(closing == nil ? 0 : 1)
                    if !isSelected { Inserter.delete(typed.count, post: $0.post) }
                    Inserter.paste(with: key, post: $0.post)
                    $0.isPasted = true
                    $0.search.recordUse(of: item.id)
                    DispatchQueue.main.async { self.onInsert?(item, nil) }
                }
            }, done: { whilePasting { $0.release() } }))
        }
        (pasting, current) = (work, work)
        DispatchQueue.main.async(execute: work)
        // the keyboard always comes back, even when the clipboard does not answer
        DispatchQueue.global().asyncAfter(deadline: .now() + 3) { whilePasting { $0.release() } }
    }

    /// Continues with the keys pressed during a paste
    private func release() {
        let (start, isAllowed) = (target, isSamePlace)
        for event in resume() {
            // one of them may insert something, which can take a while
            guard place() == start else { return }
            guard handle(event, isAllowed: isAllowed, post: post) else { continue }
            event.setIntegerValueField(.eventSourceUserData, value: Inserter.mark)
            post(event)
            // the real one came while the key was held back
            event.type = .keyUp
            post(event)
        }
    }

    /// Returns the keys pressed during the paste
    @discardableResult
    private func resume() -> [CGEvent] {
        defer { (held, pasting, isPasted) = (nil, nil, false) }
        pasting?.cancel()
        return held ?? []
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
        if let tap, CFMachPortIsValid(tap) { return CGEvent.tapEnable(tap: tap, enable: true) }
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
