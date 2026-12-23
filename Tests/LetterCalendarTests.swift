import Foundation
import Testing
@testable import AlphabetixCore

private let days = LetterCalendar(zone: TimeZone(identifier: "America/New_York")!,
                                  locale: Locale(identifier: "en_US"))

private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0) -> Date {
    days.calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
}

@Test func cycle() {
    for (index, letter) in LetterCalendar.letters.enumerated() {
        #expect(days.letter(on: date(2020, 1, index + 1, 23)) == letter)
    }
    #expect(days.letter(on: date(2020, 1, 27)) == "A")
    #expect(days.letter(on: date(2021, 1, 1)) == "C")
    #expect(days.letter(on: date(2024, 2, 29)) == "M")
    #expect(days.letter(on: date(2100, 3, 1)) == "D")
}

@Test func localMidnight() {
    let instant = date(2026, 12, 22, 23)
    #expect(days.letter(on: instant) == "Z")
    #expect(LetterCalendar(zone: .gmt).letter(on: instant) == "A")
}

@Test func localizedGrid() {
    let british = LetterCalendar(zone: days.calendar.timeZone, locale: Locale(identifier: "en_GB"))
    let first = date(2024, 2, 1)
    #expect(days.cells(for: first).firstIndex(of: first) == 4)
    #expect(british.cells(for: first).firstIndex(of: first) == 3)
    #expect(days.cells(for: first).compactMap { $0 }.last == date(2024, 2, 29))
    #expect(days.cells(for: date(2100, 2, 1)).compactMap { $0 }.count == 28)
}

@Test func futureSlotsOnly() {
    let plans = days.reminders(after: date(2026, 12, 22, 12))
    #expect(plans.count == 58)
    #expect(plans[0].letter == "A")
    #expect(plans[0].components.hour == 0)
    #expect(plans[1].components.hour == 12)
    #expect(Set(plans.map(\.id)).count == plans.count)
    #expect(plans == days.reminders(after: date(2026, 12, 22, 23)))
}

@Test(arguments: [date(2024, 3, 9, 9), date(2024, 11, 2, 9)])
func daylightSaving(now: Date) {
    let plans = days.reminders(after: now)
    #expect(plans.count == 59)
    let dates = plans.map { days.calendar.date(from: $0.components)! }
    #expect(dates == dates.sorted())
    for (plan, fire) in zip(plans, dates) {
        #expect(fire > now)
        #expect(days.letter(on: fire) == plan.letter)
    }
    #expect(dates[3].timeIntervalSince(dates[1]) != 86400)
}
