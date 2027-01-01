/// Follows typed characters and decides when they form a shortcode
struct Matcher {
    var trigger: Character = ":"
    var isDouble = false
    /// Characters after the trigger before the popup opens
    var popupLength = 2

    /// The characters after the trigger, nil when no shortcode is being typed
    private var shortcode: String?
    /// The character before the shortcode, nil at the start of a field or when it is unknown
    private var previous: Character?
    /// The first of two triggers was just typed
    private var isHalfOpen = false

    init(trigger: Character = ":", isDouble: Bool = false, popupLength: Int = 2) {
        self.trigger = trigger
        self.isDouble = isDouble
        self.popupLength = popupLength
    }

    /// The trigger was just typed
    var isOpening: Bool { shortcode == "" }

    /// The text to search for, nil while the popup should stay closed
    var query: String? {
        guard let shortcode, shortcode.count >= popupLength, let first = shortcode.first,
              first.isLetter || "+-".contains(first) else { return nil }
        return shortcode
    }

    /// The text an insert replaces
    var typed: String { String(repeating: trigger, count: isDouble ? 2 : 1) + (shortcode ?? "") }

    /// Returns the finished shortcode when the character is its closing trigger
    mutating func type(_ character: Character) -> String? {
        if let typed = shortcode {
            if character != trigger, character.isLetter || character.isNumber || "+-_".contains(character) {
                shortcode = typed + String(character)
                return nil
            }
            shortcode = nil
            previous = character
            return character == trigger && !typed.isEmpty ? typed : nil
        }
        if character == trigger, isHalfOpen || startsWord {
            isHalfOpen = isDouble && !isHalfOpen
            if !isHalfOpen { shortcode = "" }
            return nil
        }
        isHalfOpen = false
        previous = character
        return nil
    }

    mutating func delete() {
        if let typed = shortcode {
            shortcode = typed.isEmpty ? nil : String(typed.dropLast())
            isHalfOpen = isDouble && typed.isEmpty
        } else if isHalfOpen {
            isHalfOpen = false
        } else {
            previous = nil
        }
    }

    /// Call when the cursor may have moved or a shortcode was replaced
    mutating func reset() {
        shortcode = nil
        previous = nil
        isHalfOpen = false
    }

    private var startsWord: Bool {
        guard let previous else { return true }
        return previous.isWhitespace || "([{<\"'“‘«".contains(previous)
    }
}
