import Foundation

struct LetterCalendar {
    static let letters = "ABCDEFGHIJKLMNOPQRSTUVWXYZ".map(String.init)
    let calendar: Calendar
    let start: Date

    init(zone: TimeZone = .current, locale: Locale = .current) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = locale
        calendar.timeZone = zone
        self.calendar = calendar
        start = calendar.date(from: DateComponents(year: 2020, month: 1, day: 1))!
    }

    func letter(on date: Date) -> String {
        // Count civil days, including days that are shorter or longer than 24 hours.
        let days = calendar.dateComponents([.day], from: start, to: calendar.startOfDay(for: date)).day!
        let count = Self.letters.count
        return Self.letters[(days % count + count) % count]
    }

    func month(containing date: Date) -> Date {
        calendar.dateInterval(of: .month, for: date)!.start
    }

    func cells(for date: Date) -> [Date?] {
        let first = month(containing: date)
        let padding = (calendar.component(.weekday, from: first) - calendar.firstWeekday + 7) % 7
        let days = calendar.range(of: .day, in: .month, for: first)!
        return Array(repeating: nil, count: padding) + days.map {
            calendar.date(byAdding: .day, value: $0 - 1, to: first)
        }
    }

    struct Reminder: Equatable {
        let components: DateComponents
        let letter: String
        var id: String {
            "alphabetix.\(components.year!).\(components.month!).\(components.day!).\(components.hour!)"
        }
    }

    func reminders(after now: Date) -> [Reminder] {
        // Two slots per day, below the system limit of 64 pending notifications.
        (0..<30).flatMap { offset -> [Reminder] in
            guard let day = calendar.date(byAdding: .day, value: offset, to: now) else { return [] }
            return [0, 12].compactMap { hour in
                var parts = calendar.dateComponents([.year, .month, .day], from: day)
                parts.hour = hour
                parts.minute = 0
                parts.calendar = Calendar(identifier: .gregorian)
                guard let fire = calendar.date(from: parts), fire > now,
                      calendar.component(.hour, from: fire) == hour else { return nil }
                return Reminder(components: parts, letter: letter(on: fire))
            }
        }
    }
}
