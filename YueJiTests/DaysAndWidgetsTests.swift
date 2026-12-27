import XCTest
import Accelerate
import SwiftUI
import UserNotifications
@testable import YueJi

/// Days as numbers, which of them have something written down, the daily reminder that asks about the others, and what the
/// widgets are told.
final class DaysAndWidgetsTests: XCTestCase {
    private let malaysia = TimeZone(identifier: "Asia/Kuala_Lumpur")!
    private func number(_ year: Int, _ month: Int, _ day: Int) -> Int { DayNumber.of(year: year, month: month, day: day) }
    /// Christmas Day 2026, a Friday.
    private var today: Int { number(2026, 12, 25) }

    // MARK: Days as numbers

    func testDaysInARowAreNumbersInARow() {
        XCTAssertEqual(number(1970, 1, 1), 0)
        XCTAssertEqual(number(2027, 1, 1) - number(2026, 12, 31), 1)
        XCTAssertEqual(number(2028, 3, 1) - number(2028, 2, 28), 2, "A leap year")
        XCTAssertEqual(number(2100, 3, 1) - number(2100, 2, 28), 1, "No leap year")
        for day in stride(from: 0, through: 60_000, by: 17) {
            let parts = DayNumber.parts(day)
            XCTAssertEqual(DayNumber.of(year: parts.year, month: parts.month, day: parts.day), day)
        }
    }

    /// The same day as the phone's own calendar says, everywhere and on the days when clocks change.
    func testADayIsTheOneOnThePhone() {
        for name in ["Asia/Kuala_Lumpur", "America/New_York", "Europe/London", "Pacific/Auckland", "Pacific/Honolulu", "Asia/Kathmandu"] {
            let zone = TimeZone(identifier: name)!
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = zone
            var moment = calendar.date(from: DateComponents(year: 2026, month: 1, day: 1, hour: 0, minute: 1))!
            for step in 0..<420 {
                let parts = calendar.dateComponents([.year, .month, .day, .weekday], from: moment)
                let day: Int = DayNumber.of(moment, zone: zone)
                XCTAssertEqual(day, number(parts.year!, parts.month!, parts.day!), "\(name) \(moment)")
                XCTAssertEqual(DayNumber.weekday(day), parts.weekday!, name)
                XCTAssertEqual(DayNumber.of(DayNumber.noon(day, zone: zone), zone: zone), day, name)
                moment = moment.addingTimeInterval(step % 2 == 0 ? 86_280 : 120) // Just before midnight, then just after.
            }
        }
    }

    func testDaysAreKeptAsText() {
        XCTAssertEqual(DayNumber.text(today), "2026-12-25")
        XCTAssertEqual(DayNumber.number("2026-12-25"), today)
        XCTAssertNotNil(DayNumber.number("2028-02-29"))
        for wrong in ["2026-02-29", "2026-13-01", "2026-00-10", "2026-1-1", "26-12-2025", "2026-12-32", "yesterday!", "", "2026/12/25", "-026-12-25", "2026-12-2５"] {
            XCTAssertNil(DayNumber.number(wrong), wrong)
        }
    }

    func testAWeekBeginsWhereTheCalendarSays() {
        XCTAssertEqual(DayNumber.weekday(today), 6)
        XCTAssertEqual(DayNumber.weekStart(today, firstWeekday: 1), number(2026, 12, 20))
        XCTAssertEqual(DayNumber.weekStart(today, firstWeekday: 2), number(2026, 12, 21))
        XCTAssertEqual(DayNumber.weekStart(today, firstWeekday: 6), today)
        XCTAssertEqual(DayNumber.weekStart(today, firstWeekday: 7), number(2026, 12, 19))
    }

    // MARK: Which days are written down

    func testWhatCountsAsWrittenDown() throws {
        func noon(_ back: Int) -> Date { DayNumber.noon(today - back, zone: malaysia) }
        var ledger = Ledger()
        ledger.expenses = [Expense(merchant: "Tealive", cents: 1_190, date: noon(0)),
                           Expense(merchant: "Netflix", cents: 5_500, date: noon(1), recurringKey: "rule:4"),
                           Expense(merchant: "Dinner", cents: 5_000, date: noon(2), paidByFriend: "Amy")]
        ledger.incomes = [IncomeEntry(source: "Acme", cents: 480_000, date: noon(3))]
        ledger.bankTransfers = [BankTransfer(fromAccountID: "a", toAccountID: "b", cents: 100, date: noon(4))]
        ledger.quietDays = [DayNumber.text(today - 5)]
        let days = WrittenDays(ledger: ledger, zone: malaysia)
        XCTAssertEqual((0...6).map { days.has(today - $0) }, [true, false, true, true, true, true, false], "What a schedule posts by itself says nothing about the day")
        XCTAssertEqual(days.first, today - 5)
        XCTAssertNil(WrittenDays().first)
    }

    /// Days without spending belong to the ledger, so they are backed up and synced with it. A ledger that has none is
    /// written exactly as before.
    func testDaysWithoutSpendingAreKept() throws {
        XCTAssertNil(Ledger().quietDays)
        let plain = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(Ledger())) as? [String: Any])
        XCTAssertNil(plain["quietDays"], "An older app and the server see no difference")
        var ledger = Ledger()
        ledger.quietDays = ["2026-12-25", "2026-12-23"]
        let again = try JSONDecoder().decode(Ledger.self, from: JSONEncoder().encode(ledger)).validated()
        XCTAssertEqual(again.quietDays, ledger.quietDays)
        // The same days in another order are the same ledger.
        var one = Ledger(), other = Ledger()
        one.quietDays = Set((0..<40).map { DayNumber.text(today - $0) })
        other.quietDays = Set((0..<40).reversed().map { DayNumber.text(today - $0) })
        XCTAssertEqual(try CloudFingerprint.make(one), try CloudFingerprint.make(other))
        XCTAssertNotEqual(try CloudFingerprint.make(one), try CloudFingerprint.make(Ledger()))
        // Nonsense is refused, not kept.
        ledger.quietDays = ["2026-02-30"]
        XCTAssertThrowsError(try ledger.validated())
        ledger.quietDays = Set((0..<5_001).map { DayNumber.text(today - $0) })
        XCTAssertThrowsError(try ledger.validated())
    }

    // MARK: The reminder

    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        Calendar.app.date(bySettingHour: hour, minute: minute, second: 0, of: DayNumber.noon(day)) ?? DayNumber.noon(day)
    }
    /// Only days with nothing written down are asked about, for two weeks, and the last one says that they pause.
    func testTheReminderAsksOnlyAboutOpenDays() {
        let days = WrittenDays(entries: Set((1...6).map { today - $0 }))
        let morning = DailyReminder.plan(days, now: at(today, 9), minutes: 21 * 60)
        XCTAssertEqual(morning.map(\.day), Array(today..<(today + 14)))
        XCTAssertEqual(morning[0].date, at(today, 21))
        XCTAssertEqual(morning[0].identifier, "yueji.daily-reminder.2026-12-25")
        // Today is written down: tomorrow is the first one asked about.
        let written = WrittenDays(entries: Set((0...6).map { today - $0 }))
        XCTAssertEqual(DailyReminder.plan(written, now: at(today, 9), minutes: 21 * 60).map(\.day), Array((today + 1)..<(today + 14)))
        // Its time has passed.
        XCTAssertEqual(DailyReminder.plan(days, now: at(today, 21, 5), minutes: 21 * 60).first?.day, today + 1)
        // Never two evenings alike.
        for (one, next) in zip(morning, morning.dropFirst()) { XCTAssertNotEqual(one.title, next.title) }
        XCTAssertEqual(Set(morning.map(\.identifier)).count, 14)
        XCTAssertFalse(morning.contains { $0.title.isEmpty || $0.body.isEmpty || ($0.title + $0.body).contains("RM") })
        XCTAssertEqual(morning.last?.title, tr("提醒先暂停", "Reminders are paused", "Peringatan dijeda"))
    }
    /// A request that already says the same at the same time stays; the old repeating one doesn't count as one of them.
    func testReminderRequestsAreKeptUntilTheyChange() throws {
        let item = try XCTUnwrap(DailyReminder.plan(WrittenDays(), now: at(today, 9), minutes: 1_290).first)
        let request = DailyReminder.request(item)
        XCTAssertTrue(DailyReminder.isCurrent(request, item))
        XCTAssertEqual(request.content.categoryIdentifier, "yueji.daily.plain")
        XCTAssertEqual(request.content.userInfo[DailyReminder.dayKey] as? Int, today)
        let trigger = try XCTUnwrap(request.trigger as? UNCalendarNotificationTrigger)
        XCTAssertFalse(trigger.repeats)
        XCTAssertEqual(trigger.dateComponents.hour, 21); XCTAssertEqual(trigger.dateComponents.minute, 30)
        let later = try XCTUnwrap(DailyReminder.plan(WrittenDays(), now: at(today, 9), minutes: 1_291).first)
        XCTAssertFalse(DailyReminder.isCurrent(request, later))
        XCTAssertFalse(DailyReminder.isCurrent(nil, item))
        XCTAssertNotEqual(item.identifier, DailyReminder.prefix)
        XCTAssertEqual(DailyReminder.categories.first { $0.identifier == DailyReminder.category }?.actions.map(\.identifier), ["add"])
    }

    // MARK: The widgets

    /// Files written by the versions before, and the days in a new one.
    func testTheWidgetReadsOldAndNewFiles() throws {
        let encoder = JSONEncoder(), decoder = JSONDecoder()
        encoder.dateEncodingStrategy = .iso8601; decoder.dateDecodingStrategy = .iso8601
        let noon = Date(timeIntervalSince1970: 1_798_171_200)
        let snapshot = BudgetSnapshot(month: "2026-12", day: noon, budget: 150_000, spent: 62_000, todaySpent: 1_850, language: "en", hidden: false, updatedAt: noon)
        let old: Data = try encoder.encode(snapshot)
        XCTAssertEqual(try decoder.decode(BudgetSnapshot.self, from: old), snapshot)
        // Up to 3.0.0 the days in a row stood in the same file; they are passed over.
        var file = try XCTUnwrap(JSONSerialization.jsonObject(with: old) as? [String: Any])
        file["stars"] = ["today": today, "run": 3, "days": [today - 2, today - 1, today]] as [String: Any]
        XCTAssertEqual(try decoder.decode(BudgetSnapshot.self, from: JSONSerialization.data(withJSONObject: file)), snapshot)
    }

    /// The savings jars on the Home Screen: files from before them, and which goals a widget shows.
    func testAWidgetShowsTheJarsItHasRoomFor() throws {
        let encoder = JSONEncoder(), decoder = JSONDecoder()
        encoder.dateEncodingStrategy = .iso8601; decoder.dateDecodingStrategy = .iso8601
        let noon = Date(timeIntervalSince1970: 1_798_171_200)
        var snapshot = BudgetSnapshot(month: "2026-12", day: noon, budget: 0, spent: 0, todaySpent: 0, language: "en", hidden: false, updatedAt: noon)
        let old: Data = try encoder.encode(snapshot)
        XCTAssertFalse(String(decoding: old, as: UTF8.self).contains("goals"))
        XCTAssertEqual(try decoder.decode(BudgetSnapshot.self, from: old).jars(chosen: nil, room: 3), [])
        snapshot.goals = (1...4).map { JarSnapshot(id: "g\($0)", name: "Goal \($0)", saved: $0 * 10_000, target: 40_000) }
        XCTAssertEqual(try decoder.decode(BudgetSnapshot.self, from: encoder.encode(snapshot)), snapshot)
        XCTAssertEqual(snapshot.jars(chosen: nil, room: 3).map(\.id), ["g1", "g2", "g3"])
        XCTAssertEqual(snapshot.jars(chosen: "g4", room: 3).map(\.id), ["g4"], "The chosen goal stands alone")
        XCTAssertEqual(snapshot.jars(chosen: "gone", room: 1).map(\.id), ["g1"], "A deleted goal makes room for the first")
        // As on the goal's page: full only once it is reached.
        let nearly = JarSnapshot(id: "n", name: "N", saved: 59_999, target: 60_000)
        XCTAssertEqual(nearly.percent, 99); XCTAssertFalse(nearly.reached)
        let over = JarSnapshot(id: "o", name: "O", saved: 70_000, target: 60_000)
        XCTAssertEqual(over.percent, 100); XCTAssertEqual(over.share, 1); XCTAssertTrue(over.reached)
        let broken = JarSnapshot(id: "b", name: "B", saved: -500, target: 0)
        XCTAssertEqual(broken.percent, 0); XCTAssertEqual(broken.share, 0); XCTAssertFalse(broken.reached)
    }

    /// The goal somebody has put money in last comes first; those nothing was put in yet keep their places.
    func testTheJarSavedForLastComesFirst() {
        func goal(_ id: String, _ entries: [(cents: Int, daysAgo: Int)]) -> SavingsGoal {
            SavingsGoal(id: id, name: id, target: 100_000, entries: entries.map { SavingsEntry(cents: $0.cents, date: DayNumber.noon(today - $0.daysAgo)) })
        }
        let goals: [SavingsGoal] = [goal("empty", []), goal("old", [(5_000, 40), (2_500, 9)]), goal("new", [(1_000, 80), (30_000, 1)]), goal("other", [])]
        let jars: [JarSnapshot] = BudgetSnapshot.goals(of: goals)
        XCTAssertEqual(jars.map(\.id), ["new", "old", "empty", "other"])
        XCTAssertEqual(jars.map(\.saved), [31_000, 7_500, 0, 0])
        for (jar, id) in zip(jars, ["new", "old", "empty", "other"]) { XCTAssertEqual(jar.percent, goals.first { $0.id == id }?.percent) }
        XCTAssertEqual(BudgetSnapshot.goals(of: (0..<30).map { goal("g\($0)", []) }).count, 12)
        XCTAssertTrue(BudgetSnapshot.goals(of: []).isEmpty)
    }

    /// Links from the widgets, and what they open.
    @MainActor func testAWidgetsLinkOpensItsPage() throws {
        func opened(_ link: String) throws -> [String: String]? { MainView.destination(try XCTUnwrap(URL(string: link))) }
        XCTAssertEqual(try opened("yueji://goal?id=ABC-1"), ["recordID": "ABC-1", "kind": "goal", "action": "view"])
        XCTAssertEqual(try opened("yueji://goal"), ["recordID": "", "kind": "goal", "action": "view"], "The list of goals")
        for shortcut in IconShortcut.allCases {
            XCTAssertEqual(try opened("yueji://" + shortcut.rawValue), ["recordID": "new", "kind": shortcut.rawValue, "action": "view"])
        }
        XCTAssertNil(try opened("yueji://nowhere"))
        XCTAssertNil(try opened("https://goal?id=ABC-1"))
    }

}
