import Foundation

/// Days as numbers, and what the app tells its widgets about the days written down. This file is compiled into both the
/// app and the widget extension.

// MARK: - Days as numbers

/// A day as one number (days since 1 January 1970, by the clock where the phone is), so that days in a row are numbers
/// in a row.
enum DayNumber {
    static func of(_ date: Date, zone: TimeZone = .current) -> Int {
        Int(((date.timeIntervalSince1970 + Double(zone.secondsFromGMT(for: date))) / 86_400).rounded(.down))
    }
    static func of(year: Int, month: Int, day: Int) -> Int {
        let y: Int = month <= 2 ? year - 1 : year
        let era: Int = (y >= 0 ? y : y - 399) / 400
        let yearOfEra: Int = y - era * 400
        let dayOfYear: Int = (153 * (month + (month > 2 ? -3 : 9)) + 2) / 5 + day - 1
        let dayOfEra: Int = yearOfEra * 365 + yearOfEra / 4 - yearOfEra / 100 + dayOfYear
        return era * 146_097 + dayOfEra - 719_468
    }
    static func parts(_ number: Int) -> (year: Int, month: Int, day: Int) {
        let z: Int = number + 719_468
        let era: Int = (z >= 0 ? z : z - 146_096) / 146_097
        let dayOfEra: Int = z - era * 146_097
        let yearOfEra: Int = (dayOfEra - dayOfEra / 1_460 + dayOfEra / 36_524 - dayOfEra / 146_096) / 365
        let dayOfYear: Int = dayOfEra - (365 * yearOfEra + yearOfEra / 4 - yearOfEra / 100)
        let shifted: Int = (5 * dayOfYear + 2) / 153
        let day: Int = dayOfYear - (153 * shifted + 2) / 5 + 1
        let month: Int = shifted < 10 ? shifted + 3 : shifted - 9
        return (yearOfEra + era * 400 + (month <= 2 ? 1 : 0), month, day)
    }
    /// "2026-12-25", as the ledger keeps it.
    static func text(_ number: Int) -> String {
        let day = parts(number)
        return String(format: "%04d-%02d-%02d", day.year, day.month, day.day)
    }
    static func number(_ text: String) -> Int? {
        let pieces: [Substring] = text.split(separator: "-", omittingEmptySubsequences: false)
        guard text.utf8.count == 10, pieces.count == 3, pieces[0].count == 4,
              let year = Int(pieces[0]), let month = Int(pieces[1]), let day = Int(pieces[2]),
              (1970...2199).contains(year), (1...12).contains(month), (1...31).contains(day) else { return nil }
        let found: Int = of(year: year, month: month, day: day)
        // 31 February would come out as another day.
        return self.text(found) == text ? found : nil
    }
    /// A moment in the middle of the day.
    static func noon(_ number: Int, zone: TimeZone = .current) -> Date {
        let there = Date(timeIntervalSince1970: Double(number) * 86_400 + 43_200)
        return there.addingTimeInterval(-Double(zone.secondsFromGMT(for: there)))
    }
    /// 1 is Sunday and 7 Saturday, as in `Calendar`.
    static func weekday(_ number: Int) -> Int { ((number + 4) % 7 + 7) % 7 + 1 }
    /// The first day of its week.
    static func weekStart(_ number: Int, firstWeekday: Int = Calendar.app.firstWeekday) -> Int {
        number - ((weekday(number) - firstWeekday) % 7 + 7) % 7
    }
}

/// A day as its star shows it.
enum DayStar: Equatable {
    /// It has an entry.
    case written
    /// "Nothing spent", said by the person.
    case quiet
    /// Today, still open.
    case open
    case missing
    case ahead
    var earned: Bool { self == .written || self == .quiet }
}

/// The days written down, as far as the moon's widget needs them.
struct StarSnapshot: Codable, Equatable {
    /// The day this was written, as a number.
    var today: Int
    /// Days in a row up to that day, which may still be open.
    var run: Int
    /// The days written down in the three weeks before it, and that day itself.
    var days: [Int]

    func has(_ day: Int) -> Bool { days.contains(day) }
    /// Days in a row as of a day, which may be later than the one this was written on. A day nobody wrote down ends the
    /// run once it is over.
    func run(on day: Int) -> Int {
        if day == today { return run }
        return day == today + 1 && has(today) ? run : 0
    }
    /// The seven days of a day's week.
    func week(of day: Int, firstWeekday: Int = Calendar.app.firstWeekday) -> [DayStar] {
        let start: Int = DayNumber.weekStart(day, firstWeekday: firstWeekday)
        return (0..<7).map { offset -> DayStar in
            let number: Int = start + offset
            if number > day { return .ahead }
            if has(number) { return .written }
            return number == day ? .open : .missing
        }
    }
}
