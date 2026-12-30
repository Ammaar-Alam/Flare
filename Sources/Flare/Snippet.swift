import Foundation

/// Fills in {{ date_short }} and the other variables in the person's own text
enum Snippet {
    static let variables = [
        "date_short", "date_medium", "date_long", "date_full", "time_short", "time_medium", "time_long", "time_full",
        "time_24h", "date_time_iso", "best_date", "best_time"
    ]

    /// Unknown variables stay as written
    static func expand(_ text: String, at date: Date = .now, locale: Locale = .current, zone: TimeZone = .current) -> String {
        guard text.contains("{{") else { return text }
        return variables.reduce(text) { text, name in
            let written = "{{ \(name) }}"
            return text.contains(written) ? text.replacingOccurrences(of: written, with: value(of: name, date, locale, zone)) : text
        }
    }

    private static func value(of name: String, _ date: Date, _ locale: Locale, _ zone: TimeZone) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = zone
        let styles: [String: DateFormatter.Style] = ["short": .short, "medium": .medium, "long": .long, "full": .full]
        let formats = ["time_24h": "HH:mm", "date_time_iso": "yyyy-MM-dd'T'HH:mm:ssXXX", "best_date": "yyyy-MM-dd", "best_time": "HH-mm-ss"]
        if let format = formats[name] {
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = format
        } else {
            let style = styles[String(name.dropFirst(5))] ?? .none
            formatter.dateStyle = name.hasPrefix("date") ? style : .none
            formatter.timeStyle = name.hasPrefix("time") ? style : .none
        }
        return formatter.string(from: date)
    }
}
