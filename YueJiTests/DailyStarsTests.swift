import XCTest
import SwiftUI
import UserNotifications
@testable import YueJi

/// A star for each day that is written down: which days count, how days in a row are found, what is told and when, and
/// where everything stands. And the living moon that tells it.
final class DailyStarsTests: XCTestCase {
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
        ledger.setQuiet(today - 5, true)
        let days = WrittenDays(ledger: ledger, zone: malaysia)
        XCTAssertEqual(days.star(today, today: today), .written)
        XCTAssertEqual(days.star(today - 1, today: today), .missing, "What a schedule posts by itself says nothing about the day")
        XCTAssertEqual(days.star(today - 2, today: today), .written)
        XCTAssertEqual(days.star(today - 3, today: today), .written)
        XCTAssertEqual(days.star(today - 4, today: today), .written)
        XCTAssertEqual(days.star(today - 5, today: today), .quiet)
        XCTAssertEqual(days.star(today + 1, today: today), .ahead)
        XCTAssertEqual(WrittenDays().star(today, today: today), .open)
        XCTAssertEqual([DayStar.written, .quiet, .open, .missing, .ahead].map(\.earned), [true, true, false, false, false])
    }

    func testDaysInARow() {
        // Yesterday and the eleven before it, one of them without spending; then a missing day and seven more.
        var entries = Set((1...12).map { today - $0 }).subtracting([today - 3])
        entries.formUnion((14...20).map { today - $0 })
        var days = WrittenDays(entries: entries, quiet: [today - 3])
        XCTAssertEqual(days.run(on: today), 12, "Today is still open: the run stands where yesterday left it")
        XCTAssertEqual(days.best(on: today), 12)
        XCTAssertEqual(days.run(on: today + 1), 0, "A whole day was missed")
        XCTAssertEqual(days.best(on: today + 1), 12)
        days = WrittenDays(entries: entries.union([today]), quiet: [today - 3])
        XCTAssertEqual(days.run(on: today), 13)
        // The missing day is filled in: the two runs are one.
        days = WrittenDays(entries: entries.union([today]), quiet: [today - 3, today - 13])
        XCTAssertEqual(days.run(on: today), 21)
        XCTAssertEqual(days.best(on: today), 21)
        // Something dated ahead changes nothing.
        XCTAssertEqual(WrittenDays(entries: [today + 1, today + 2, today + 3]).run(on: today), 0)
        XCTAssertEqual(WrittenDays(entries: [today + 1, today + 2, today + 3]).best(on: today), 0)
        XCTAssertEqual(WrittenDays().run(on: today), 0)
        XCTAssertEqual(WrittenDays().best(on: today), 0)
        XCTAssertEqual(days.week(of: today, firstWeekday: 1), [.written, .written, .quiet, .written, .written, .written, .ahead])
    }

    /// Days without spending belong to the ledger, so they are backed up and synced with it. A ledger that has none is
    /// written exactly as before.
    func testDaysWithoutSpendingAreKept() throws {
        XCTAssertNil(Ledger().quietDays)
        let plain = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(Ledger())) as? [String: Any])
        XCTAssertNil(plain["quietDays"], "An older app and the server see no difference")
        var ledger = Ledger()
        ledger.setQuiet(today, true)
        ledger.setQuiet(today - 2, true)
        ledger.setQuiet(today, true)
        XCTAssertEqual(ledger.quietDays, ["2026-12-25", "2026-12-23"])
        let again = try JSONDecoder().decode(Ledger.self, from: JSONEncoder().encode(ledger)).validated()
        XCTAssertEqual(again.quietDays, ledger.quietDays)
        ledger.setQuiet(today, false)
        XCTAssertEqual(ledger.quietDays, ["2026-12-23"])
        // The same days in another order are the same ledger.
        var one = Ledger(), other = Ledger()
        for day in 0..<40 { one.setQuiet(today - day, true) }
        for day in (0..<40).reversed() { other.setQuiet(today - day, true) }
        XCTAssertEqual(try CloudFingerprint.make(one), try CloudFingerprint.make(other))
        XCTAssertNotEqual(try CloudFingerprint.make(one), try CloudFingerprint.make(Ledger()))
        // Nonsense is refused, not kept.
        ledger.quietDays = ["2026-02-30"]
        XCTAssertThrowsError(try ledger.validated())
        ledger.quietDays = Set((0..<5_001).map { DayNumber.text(today - $0) })
        XCTAssertThrowsError(try ledger.validated())
    }

    // MARK: The months' moons

    /// The first months fill an album that also has places for those still to come; later the last twelve are kept.
    func testTheShelfHoldsAYearOfMoons() {
        let new = ShelfMonth.shelf(WrittenDays(entries: [today, today - 1]), today: today)
        XCTAssertEqual(new.count, 12)
        XCTAssertEqual(new.first?.first, number(2026, 12, 1))
        XCTAssertEqual(new.first?.written, 2)
        XCTAssertEqual(new.first?.ahead, false)
        XCTAssertTrue(new.dropFirst().allSatisfy { $0.ahead && $0.written == 0 && !$0.full })
        XCTAssertEqual(new.last?.first, number(2027, 11, 1))
        // Every day of October and November, one of them without spending, and one day two years ago.
        var entries: Set<Int> = Set(number(2026, 10, 1)...number(2026, 11, 30))
        entries.remove(number(2026, 11, 8))
        entries.insert(number(2024, 12, 31))
        entries.insert(today + 3)
        let old = ShelfMonth.shelf(WrittenDays(entries: entries, quiet: [number(2026, 11, 8)]), today: today)
        XCTAssertEqual(old.map(\.first), (1...12).map { number(2026, $0, 1) })
        XCTAssertEqual(old.map(\.count), [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31])
        XCTAssertEqual(old.filter(\.full).map(\.first), [number(2026, 10, 1), number(2026, 11, 1)])
        XCTAssertEqual(old.last?.written, 0, "A day that hasn't come yet doesn't count")
        XCTAssertFalse(old.contains(where: \.ahead))
        XCTAssertEqual(old[9].light, 1); XCTAssertEqual(old[0].light, 0)
        // Nothing at all yet: the album begins now.
        XCTAssertEqual(ShelfMonth.shelf(WrittenDays(), today: today).first?.first, number(2026, 12, 1))
    }

    // MARK: The reminder

    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        Calendar.app.date(bySettingHour: hour, minute: minute, second: 0, of: DayNumber.noon(day)) ?? DayNumber.noon(day)
    }
    /// Only days with nothing written down are asked about, for two weeks, and the last time the moon says goodbye.
    func testTheReminderAsksOnlyAboutOpenDays() {
        let days = WrittenDays(entries: Set((1...6).map { today - $0 }))
        let morning = MoonReminder.plan(days, now: at(today, 9), minutes: 21 * 60, stars: true)
        XCTAssertEqual(morning.map(\.day), Array(today..<(today + 14)))
        XCTAssertEqual(morning[0].date, at(today, 21))
        XCTAssertEqual(morning[0].identifier, "yueji.daily-reminder.2026-12-25")
        // Today is written down: tomorrow is the first one asked about.
        let written = WrittenDays(entries: Set((0...6).map { today - $0 }))
        XCTAssertEqual(MoonReminder.plan(written, now: at(today, 9), minutes: 21 * 60, stars: true).map(\.day), Array((today + 1)..<(today + 14)))
        // Its time has passed.
        XCTAssertEqual(MoonReminder.plan(days, now: at(today, 21, 5), minutes: 21 * 60, stars: true).first?.day, today + 1)
        // Never two evenings alike.
        for (one, next) in zip(morning, morning.dropFirst()) { XCTAssertNotEqual(one.title, next.title) }
        XCTAssertEqual(Set(morning.map(\.identifier)).count, 14)
        XCTAssertFalse(morning.contains { $0.title.isEmpty || $0.body.isEmpty || ($0.title + $0.body).contains("RM") })
    }
    /// It knows how many days there are in a row, but only for the next one: after that the run would be broken.
    func testTheReminderKnowsTheRun() {
        let store = UserDefaults.standard
        let before = store.object(forKey: "appLanguage")
        defer { store.set(before, forKey: "appLanguage") }
        store.set("en", forKey: "appLanguage")
        func next(_ run: Int, stars: Bool = true) -> MoonReminder.Planned? {
            MoonReminder.plan(WrittenDays(entries: Set((1...max(1, run)).map { today - $0 }.prefix(run))), now: at(today, 9), minutes: 1_260, stars: stars).first
        }
        XCTAssertEqual(next(4)?.title, "4 days in a row!")
        XCTAssertEqual(next(4)?.body, "Tell me about today and I'll light star number 5.")
        XCTAssertEqual(next(6)?.title, "One more day for the Big Dipper")
        XCTAssertEqual(next(29)?.title, "One more day makes 30")
        XCTAssertEqual(next(4, stars: false)?.title.contains("row"), false, "Nothing about stars once they are turned off")
        XCTAssertEqual(next(1)?.title.contains("row"), false)
        XCTAssertEqual(next(0)?.title.contains("row"), false)
        let all = MoonReminder.plan(WrittenDays(entries: Set((1...4).map { today - $0 })), now: at(today, 9), minutes: 1_260, stars: true)
        XCTAssertEqual(all.filter { $0.title.contains("in a row") }.count, 1)
        XCTAssertEqual(all.last?.title, "I'll be quiet for a while")
    }
    /// A request that already says the same at the same time stays; the old repeating one doesn't count as one of them.
    func testReminderRequestsAreKeptUntilTheyChange() throws {
        let item = try XCTUnwrap(MoonReminder.plan(WrittenDays(), now: at(today, 9), minutes: 1_290, stars: true).first)
        let request = MoonReminder.request(item)
        XCTAssertTrue(MoonReminder.isCurrent(request, item))
        XCTAssertEqual(request.content.categoryIdentifier, "yueji.daily")
        XCTAssertEqual(request.content.userInfo[MoonReminder.dayKey] as? Int, today)
        let trigger = try XCTUnwrap(request.trigger as? UNCalendarNotificationTrigger)
        XCTAssertFalse(trigger.repeats)
        XCTAssertEqual(trigger.dateComponents.hour, 21); XCTAssertEqual(trigger.dateComponents.minute, 30)
        let later = try XCTUnwrap(MoonReminder.plan(WrittenDays(), now: at(today, 9), minutes: 1_291, stars: true).first)
        XCTAssertFalse(MoonReminder.isCurrent(request, later))
        let plain = try XCTUnwrap(MoonReminder.plan(WrittenDays(), now: at(today, 9), minutes: 1_290, stars: false).first)
        XCTAssertFalse(MoonReminder.isCurrent(request, plain))
        XCTAssertFalse(MoonReminder.isCurrent(nil, item))
        XCTAssertNotEqual(item.identifier, MoonReminder.prefix)
        XCTAssertEqual(MoonReminder.categories.first { $0.identifier == MoonReminder.category }?.actions.map(\.identifier), ["add", "nothing"])
    }

    // MARK: What is told

    func testTheDaysCardShowsTheWeekBeforeTodaysStar() {
        let days = WrittenDays(entries: Set((0...12).map { today - $0 }))
        let done = DayDone(days: days, today: today, firstWeekday: 1)
        XCTAssertEqual(done.before, 12)
        XCTAssertEqual(done.run, 13)
        XCTAssertTrue(done.best)
        XCTAssertEqual(done.place, 5, "Friday, in a week from Sunday")
        XCTAssertEqual(done.week, [.written, .written, .written, .written, .written, .open, .ahead], "Its own star lands on the card")
        // Not the longest there has been.
        let earlier = WrittenDays(entries: Set((0...3).map { today - $0 }).union((40...60).map { today - $0 }))
        XCTAssertFalse(DayDone(days: earlier, today: today, firstWeekday: 1).best)
        XCTAssertEqual(DayDone(days: earlier, today: today, firstWeekday: 1).run, 4)
        // The very first day.
        let first = DayDone(days: WrittenDays(entries: [today]), today: today, firstWeekday: 2)
        XCTAssertEqual(first.before, 0); XCTAssertEqual(first.run, 1); XCTAssertEqual(first.place, 4)
        XCTAssertLessThan(DayDone.lands(after: 6), 0.7, "Seven stars are told in less than a second")
    }

    func testRunsWorthStoppingFor() {
        XCTAssertEqual(DailyStars.crossed(from: 6, to: 7), 7)
        XCTAssertNil(DailyStars.crossed(from: 7, to: 8))
        XCTAssertEqual(DailyStars.crossed(from: 5, to: 31), 30, "Two runs joined past several: the longest is told")
        XCTAssertNil(DailyStars.crossed(from: 12, to: 12))
        XCTAssertNil(DailyStars.crossed(from: 20, to: 8))
        XCTAssertEqual(DailyStars.crossed(from: 364, to: 365), 365)
        XCTAssertEqual(DailyStars.milestones, DailyStars.milestones.sorted())
    }

    /// Today's star is told once, in front of the person; what was recorded while the app was away only lands.
    @MainActor func testTodaysStarIsToldOnce() async throws {
        let store = UserDefaults.standard
        let keys: [String] = ["dailyStar.seen.v1", "dailyStar.reached.v1", DailyStars.settingKey]
        let before: [Any?] = keys.map { store.object(forKey: $0) }
        defer { for (key, value) in zip(keys, before) { store.set(value, forKey: key) } }
        keys.forEach { store.removeObject(forKey: $0) }
        let open = WrittenDays(entries: [today - 1]), done = WrittenDays(entries: [today - 1, today])

        let stars = DailyStars()
        stars.look(at: open, today: today) { true }
        XCTAssertTrue(stars.isOpen(open, today: today))
        XCTAssertFalse(stars.holding)
        stars.look(at: done, today: today) { true }
        XCTAssertTrue(stars.holding, "The page still shows the question until the star lands")
        XCTAssertTrue(stars.isOpen(done, today: today))
        XCTAssertFalse(stars.isOpen(done, today: today, sample: true), "The guide's own ledger waits for nothing")
        for _ in 0..<60 where stars.card == nil { try await Task.sleep(for: .milliseconds(100)) }
        XCTAssertEqual(stars.card?.run, 2)
        XCTAssertNil(stars.milestone)
        XCTAssertEqual(stars.landings, 0)
        stars.closeCard()
        XCTAssertNil(stars.card)
        XCTAssertEqual(stars.landings, 1)
        XCTAssertFalse(stars.isOpen(done, today: today))
        // A second entry on the same day.
        stars.look(at: WrittenDays(entries: [today - 1, today, today - 9]), today: today) { true }
        try await Task.sleep(for: .milliseconds(400))
        XCTAssertNil(stars.card)
        XCTAssertEqual(stars.landings, 1)

        // The seventh day in a row: the sky instead of the card, once.
        let six = WrittenDays(entries: Set((1...6).map { today + 1 - $0 })), seven = WrittenDays(entries: Set((0...6).map { today + 1 - $0 }))
        stars.look(at: six, today: today + 1) { true }
        stars.look(at: seven, today: today + 1) { true }
        for _ in 0..<60 where stars.milestone == nil { try await Task.sleep(for: .milliseconds(100)) }
        XCTAssertEqual(stars.milestone, 7)
        XCTAssertNil(stars.card)
        stars.closeMilestone()
        XCTAssertEqual(stars.landings, 2)

        // Recorded while the app was away, by a notification or a widget: its star is just seen to land.
        store.removeObject(forKey: "dailyStar.seen.v1")
        let later = DailyStars()
        later.front(true)
        later.look(at: done, today: today) { true }
        XCTAssertTrue(later.holding)
        for _ in 0..<40 where later.landings == 0 { try await Task.sleep(for: .milliseconds(100)) }
        XCTAssertEqual(later.landings, 1)
        XCTAssertNil(later.card)

        // Switched off: nothing is told.
        store.removeObject(forKey: "dailyStar.seen.v1")
        store.set(false, forKey: DailyStars.settingKey)
        let quiet = DailyStars()
        quiet.look(at: open, today: today) { true }
        quiet.look(at: done, today: today) { true }
        XCTAssertFalse(quiet.holding)
    }

    /// An entry taken back before its star arrived leaves the question where it was.
    @MainActor func testAnEntryTakenBackKeepsTheQuestion() async throws {
        let store = UserDefaults.standard
        let before: Any? = store.object(forKey: "dailyStar.seen.v1")
        defer { store.set(before, forKey: "dailyStar.seen.v1") }
        store.removeObject(forKey: "dailyStar.seen.v1")
        let open = WrittenDays(entries: [today - 1]), done = WrittenDays(entries: [today - 1, today])
        let stars = DailyStars()
        stars.look(at: open, today: today) { false }
        stars.look(at: done, today: today) { false } // The entry form is still over the page.
        XCTAssertTrue(stars.holding)
        stars.look(at: open, today: today) { true }
        XCTAssertFalse(stars.holding)
        XCTAssertTrue(stars.isOpen(open, today: today))
        try await Task.sleep(for: .milliseconds(600))
        XCTAssertNil(stars.card)
        XCTAssertEqual(stars.landings, 0)
    }

    func testTheMoonsWordsFitTheRun() {
        XCTAssertNotEqual(StarWords.cheer(run: 1, best: true, today: today), StarWords.cheer(run: 9, best: true, today: today))
        XCTAssertNotEqual(StarWords.cheer(run: 9, best: false, today: today), StarWords.cheer(run: 9, best: true, today: today))
        XCTAssertTrue(StarWords.run(12).contains("12"))
        for first in 1...7 { XCTAssertEqual(StarWords.letters(firstWeekday: first).count, 7) }
        XCTAssertEqual(StarWords.letters(firstWeekday: 2), Array(StarWords.letters(firstWeekday: 1)[1...]) + [StarWords.letters(firstWeekday: 1)[0]])
        for days in DailyStars.milestones { XCTAssertFalse(StarWords.figure(days).isEmpty) }
    }

    // MARK: Where everything stands

    /// On every phone each star of the path is inside the page, below the one before it and clear of the week's banner.
    func testThePathFitsEveryPhone() {
        for width in [320.0, 375, 393, 402, 440, 820] as [CGFloat] {
            for (year, month, count) in [(2026, 12, 31), (2027, 2, 28), (2028, 2, 29), (2026, 6, 30)] {
                for firstWeekday in [1, 2, 7] {
                    let first: Int = number(year, month, 1)
                    let plan = StarPathPlan(first: first, count: count, today: first + 14, width: width, firstWeekday: firstWeekday)
                    XCTAssertEqual(plan.days.map(\.number), Array(first..<(first + count)))
                    XCTAssertEqual(plan.weeks.first?.first, first)
                    XCTAssertEqual(plan.weeks.last?.last, first + count - 1)
                    XCTAssertEqual(plan.weeks.reduce(0) { $0 + $1.last - $1.first + 1 }, count, "Each day belongs to one week")
                    for (day, next) in zip(plan.days, plan.days.dropFirst()) { XCTAssertGreaterThanOrEqual(next.place.y - day.place.y, 80) }
                    for day in plan.days {
                        XCTAssertGreaterThan(day.place.x, 46 + 16); XCTAssertLessThan(day.place.x, width - 46 - 16)
                        XCTAssertLessThan(day.place.y + 40, plan.height)
                        for week in plan.weeks {
                            let banner = CGRect(x: 0, y: week.top, width: width, height: StarPathPlan.banner)
                            XCTAssertFalse(banner.insetBy(dx: 0, dy: -38).contains(day.place), "Day \(day.number) in a banner at \(width)")
                        }
                    }
                }
            }
        }
    }

    /// Beside today's star, whichever day that is, the moon covers no star, no day's words and no week's title.
    func testTheMoonRestsWhereNothingStands() {
        let sizes: [(moon: CGFloat, words: CGSize)] = [(92, CGSize(width: 84, height: 36)), (70, CGSize(width: 150, height: 62))]
        for width in [320, 375, 402, 440] as [CGFloat] {
            for count in [28, 31] {
                for shift in 0..<7 {
                    let first: Int = number(2026, 12, 1) + shift
                    for day in first..<(first + count) {
                        let plan = StarPathPlan(first: first, count: count, today: day, width: width, firstWeekday: 1)
                        let near: [StarPathPlan.Day] = plan.days.filter { abs($0.number - day) <= 3 }
                        for (moon, words) in sizes {
                            let rest: CGPoint = plan.rest(beside: day, size: moon, words: words)
                            let room: CGFloat = plan.clearance(around: rest, reach: moon * 0.45, near: near, today: day, words: words)
                            if room < 3 { XCTFail("Day \(day - first + 1) of \(count) at \(width): \(room)") }
                            if rest.x < moon / 2 || rest.x > width - moon / 2 { XCTFail("Day \(day - first + 1) at \(width) leaves the page: \(rest)") }
                        }
                    }
                }
            }
        }
    }

    func testTheGoldThreadTiesDaysThatFollowOneAnother() {
        let first: Int = number(2026, 12, 1)
        let plan = StarPathPlan(first: first, count: 31, today: today, width: 402, firstWeekday: 1)
        let written: Set<Int> = Set([0, 1, 2, 4, 6, 7].map { first + $0 })
        XCTAssertEqual(plan.runs { written.contains($0) }.map { $0.map { $0.number - first } }, [[0, 1, 2], [6, 7]], "One day alone has no thread")
        XCTAssertEqual(plan.runs { _ in false }.count, 0)
        XCTAssertEqual(plan.runs { _ in true }.map(\.count), [31])
        // Its line goes through every star.
        let points: [CGPoint] = plan.days.map(\.place)
        let end: CGPoint = StarRoad(points: points).path(in: .zero).currentPoint ?? .zero
        XCTAssertEqual(end.x, points[30].x, accuracy: 0.01); XCTAssertEqual(end.y, points[30].y, accuracy: 0.01)
        XCTAssertTrue(StarRoad(points: []).path(in: .zero).isEmpty)
        // A stretch of it lies on the road itself, from its first star to its last.
        let runs = plan.runs { written.contains($0) }
        XCTAssertEqual(runs.map { plan.stretch($0) }, [0...2, 6...7])
        let whole: Path = StarRoad(points: points).path(in: .zero)
        // The road's first ten days, a place for every point of it.
        let road: [CGPoint] = (1...900).compactMap { whole.trimmedPath(from: 0, to: Double($0) / 3_000).currentPoint }
        for run in runs {
            let part: Path = StarRoad(points: points, stretch: plan.stretch(run)).path(in: .zero)
            XCTAssertEqual(part.currentPoint?.x ?? 0, run.last?.place.x ?? -1, accuracy: 0.01)
            for step in 1..<20 {
                guard let place = part.trimmedPath(from: 0, to: Double(step) / 20).currentPoint else { XCTFail("No thread"); continue }
                let aside: CGFloat = road.map { hypot($0.x - place.x, $0.y - place.y) }.min() ?? .infinity
                XCTAssertLessThan(aside, 1, "\(place) lies beside the road")
            }
        }
        XCTAssertTrue(StarRoad(points: points, stretch: 40...41).path(in: .zero).isEmpty)
        XCTAssertTrue(StarRoad(points: points, stretch: 4...4).path(in: .zero).boundingRect.isEmpty)
    }

    /// One star for each day, none on top of another, all on the screen.
    func testLongRunsDrawTheirFigures() {
        for days in [7, 30, 50, 100, 200, 365] {
            let figure = StarFigure(days: days)
            XCTAssertEqual(figure.places.count, days)
            for place in figure.places { XCTAssertLessThan(hypot(place.x, place.y), 175, "\(days)") }
            var nearest: CGFloat = 1_000
            for (index, place) in figure.places.enumerated() {
                for other in figure.places[(index + 1)...] { nearest = min(nearest, hypot(place.x - other.x, place.y - other.y)) }
            }
            XCTAssertGreaterThan(nearest, 6, "\(days)")
            XCTAssertTrue(figure.lines.allSatisfy { figure.places.indices.contains($0) })
            // Each has a place to go to when the moon has come, still on the screen.
            XCTAssertEqual(figure.wide.count, days)
            for place in figure.wide { XCTAssertLessThan(abs(place.x), 190, "\(days)"); XCTAssertLessThan(abs(place.y), 200, "\(days)") }
            // However many there are, the last arrives before they all flash.
            XCTAssertLessThan(MilestoneSky.arrival(figure.places.count - 1, of: figure), 2.58, "\(days)")
        }
        XCTAssertEqual(StarFigure(days: 1_000).places.count, StarFigure.most)
    }

    // MARK: The moon

    @MainActor func testTheMoonIsInTheAppAtEverySize() {
        for name in ["small", "medium", "large"] { XCTAssertNotNil(UIImage(named: "MoonFriend/" + name), name) }
        var last: Double = 9
        for size in stride(from: 20.0, through: 320, by: 4) {
            let scale: Double = MoonFace.scale(for: size)
            XCTAssertLessThanOrEqual(scale, last, "The smaller the moon, the larger its face")
            XCTAssertGreaterThanOrEqual(scale, 1)
            last = scale
        }
    }

    /// Every step from one expression to another is a whole face.
    func testAFaceIsWholeAtEveryStep() {
        for from in MoonMood.allCases {
            for to in MoonMood.allCases {
                let a: SpringNumbers = MoonPose.of(from).numbers, b: SpringNumbers = MoonPose.of(to).numbers
                for part in stride(from: -0.2, through: 1.2, by: 0.1) { // A spring goes a little too far.
                    var step: SpringNumbers = b - a
                    step.scale(by: part)
                    var pose = MoonPose()
                    pose.numbers = a + step
                    let eye: CGRect = MoonFace.eyePath(open: pose.open, arc: pose.arc).boundingRect
                    XCTAssertTrue(eye.width > 30 && eye.width < 60 && eye.height > 1 && eye.height < 80, "\(from) to \(to) at \(part): eye \(eye)")
                    let mouth: CGRect = MoonFace.mouthPath(smile: pose.smile, open: pose.mouth, wide: pose.wide).boundingRect
                    XCTAssertTrue(mouth.width > 8 && mouth.width < 90 && mouth.height < 70, "\(from) to \(to) at \(part): mouth \(mouth)")
                }
            }
        }
        var pose = MoonPose.of(.cheer)
        let kept: SpringNumbers = pose.numbers
        pose.numbers = kept
        XCTAssertEqual(pose, MoonPose.of(.cheer))
        XCTAssertGreaterThan(kept.magnitudeSquared, 0)
    }

    /// How the moon looks says something true about the month.
    func testTheMoonFeelsWhatTheMonthIsLike() {
        let calendar = InsightCalendar.make()
        func date(_ month: Int, _ day: Int) -> Date { calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: 12))! }
        func pace(_ spent: Int, _ budget: Int, month: Int = 12) -> BudgetPace { BudgetPace(spent: spent, budget: budget, month: date(month, 1), now: date(12, 10)) }
        XCTAssertEqual(MoonMood.resting(pace(20_000, 150_000), hour: 14, written: true), .happy)
        XCTAssertEqual(MoonMood.resting(pace(20_000, 0), hour: 14, written: false), .happy)
        XCTAssertEqual(MoonMood.resting(pace(150_000, 150_000), hour: 14, written: true), .worried)
        XCTAssertEqual(MoonMood.resting(pace(140_000, 150_000), hour: 14, written: true), .worried, "Nearly gone, long before the month is")
        XCTAssertEqual(MoonMood.resting(pace(20_000, 150_000), hour: 21, written: false), .curious, "Was there anything today?")
        XCTAssertEqual(MoonMood.resting(pace(20_000, 150_000), hour: 21, written: true), .happy)
        XCTAssertEqual(MoonMood.resting(pace(20_000, 150_000), hour: 1, written: true), .sleepy)
        XCTAssertEqual(MoonMood.resting(pace(90_000, 150_000, month: 11), hour: 14, written: true), .proud, "A month that kept to its budget")
        XCTAssertEqual(MoonMood.resting(pace(190_000, 150_000, month: 11), hour: 14, written: true), .curious)
        XCTAssertEqual(MoonMood.resting(pace(0, 150_000, month: 1), hour: 14, written: true), .proud)
    }

    /// What it says when tapped is true, one thing for each tap, and gives no amount away while they are hidden.
    @MainActor func testWhatTheMoonSays() {
        let calendar = InsightCalendar.make()
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 10, hour: 12))!
        let pace = BudgetPace(spent: 40_000, budget: 150_000, month: now, now: now)
        let open: [MoonFact] = MoonFact.all(pace: pace, spent: 40_000, today: nil, run: 12, top: ("Food", 45), hidden: false)
        XCTAssertEqual(open.count, 3)
        XCTAssertTrue(open[0].words.contains("10") && open[0].words.contains("31") && open[0].words.contains("40.00"), open[0].words)
        XCTAssertTrue(open[1].words.contains("12"), open[1].words)
        XCTAssertTrue(open[2].words.contains("Food") && open[2].words.contains("45"), open[2].words)
        let hidden: [MoonFact] = MoonFact.all(pace: pace, spent: 40_000, today: nil, run: 0, top: nil, hidden: true)
        XCTAssertEqual(hidden.count, 2)
        for fact in hidden { XCTAssertFalse(fact.words.contains("RM"), fact.words) }
        XCTAssertEqual(Set(open.map(\.words)).count, open.count)
    }

    // MARK: - The moon on the Home Screen

    /// What the widget is told stays true on the days after, when the app has not been opened.
    func testTheWidgetCountsOnWithoutTheApp() {
        let twelve = StarSnapshot(WrittenDays(entries: Set((0..<12).map { today - $0 })), today: today)
        XCTAssertEqual(twelve.run, 12)
        XCTAssertEqual(twelve.run(on: today), 12)
        XCTAssertEqual(twelve.run(on: today + 1), 12, "Tomorrow is still open")
        XCTAssertEqual(twelve.run(on: today + 2), 0, "A day nobody wrote down ends it")
        let open = StarSnapshot(WrittenDays(entries: Set((1..<5).map { today - $0 })), today: today)
        XCTAssertEqual(open.run(on: today), 4, "Today can still be written down")
        XCTAssertEqual(open.run(on: today + 1), 0)
        XCTAssertFalse(open.has(today))
        for firstWeekday in [1, 2, 7] {
            for days in [twelve, open] {
                let week: [DayStar] = days.week(of: today, firstWeekday: firstWeekday)
                XCTAssertEqual(week.count, 7)
                let place: Int = today - DayNumber.weekStart(today, firstWeekday: firstWeekday)
                XCTAssertEqual(week[place], days == twelve ? .written : .open)
                for index in 0..<7 where index > place { XCTAssertEqual(week[index], .ahead) }
            }
        }
        // Three weeks are kept, not the whole ledger.
        XCTAssertEqual(StarSnapshot(WrittenDays(entries: Set((0..<400).map { today - $0 })), today: today).days.count, 22)
        XCTAssertEqual(StarSnapshot(WrittenDays(entries: Set((0..<400).map { today - $0 })), today: today).run, 400)
    }

    func testTheWidgetsMoonFollowsTheHour() throws {
        func moment(_ hour: Int, written: Bool, counts: Bool = true, language: String = "en") throws -> MoonMoment {
            let noon: Date = DayNumber.noon(today)
            let date: Date = try XCTUnwrap(Calendar.app.date(bySettingHour: hour, minute: 10, second: 0, of: noon))
            let days = WrittenDays(entries: Set(((written ? 0 : 1)...6).map { today - $0 }))
            let snapshot = BudgetSnapshot(month: BudgetSnapshot.monthKey(noon), day: Calendar.app.startOfDay(for: noon), budget: 0, spent: 0, todaySpent: 0,
                                          language: language, hidden: false, updatedAt: noon, stars: counts ? StarSnapshot(days, today: today) : nil)
            return MoonMoment(snapshot: snapshot, date: date)
        }
        let morning = try moment(9, written: false)
        XCTAssertEqual(morning.mood, .happy); XCTAssertFalse(morning.asks, "It lets the day begin first"); XCTAssertEqual(morning.words, "Good morning!")
        XCTAssertEqual(morning.title, "6 days in a row")
        let noon = try moment(13, written: false)
        XCTAssertTrue(noon.asks); XCTAssertEqual(noon.words, "Did you spend anything today?")
        XCTAssertEqual(try moment(21, written: false).mood, .curious)
        let done = try moment(21, written: true)
        XCTAssertEqual(done.mood, .proud); XCTAssertFalse(done.asks); XCTAssertEqual(done.title, "7 days in a row"); XCTAssertEqual(done.words, "Today's star is lit.")
        for hour in [23, 0, 4] {
            let night = try moment(hour, written: false)
            XCTAssertEqual(night.mood, .sleepy); XCTAssertFalse(night.asks, "Nobody is asked at night")
        }
        // With the daily star off there is no question and nothing is counted.
        for hour in [9, 13, 21, 23] {
            let plain = try moment(hour, written: false, counts: false)
            XCTAssertNil(plain.run); XCTAssertNil(plain.week); XCTAssertFalse(plain.asks); XCTAssertFalse(plain.title.isEmpty); XCTAssertFalse(plain.words.isEmpty)
        }
        // Each language has its own words; one the app does not speak falls back to English.
        let said: [String] = try ["zh", "en", "ms"].map { try moment(13, written: false, language: $0).words }
        XCTAssertEqual(Set(said).count, 3)
        XCTAssertEqual(try moment(13, written: false, language: "ja").words, said[1])
        for language in ["zh", "en", "ms"] {
            let week = try moment(13, written: true, language: language)
            XCTAssertEqual(week.letters.count, 7); XCTAssertFalse(week.letters.contains(""))
            XCTAssertTrue((0..<7).contains(week.place))
        }
        // Nothing written by the app yet: the moon is there all the same.
        XCTAssertFalse(MoonMoment(snapshot: nil, date: Date()).title.isEmpty)
    }

    /// Files written by the versions before, and the days in a new one.
    func testTheWidgetReadsOldAndNewFiles() throws {
        let encoder = JSONEncoder(), decoder = JSONDecoder()
        encoder.dateEncodingStrategy = .iso8601; decoder.dateDecodingStrategy = .iso8601
        let noon = Date(timeIntervalSince1970: 1_798_171_200)
        var snapshot = BudgetSnapshot(month: "2026-12", day: noon, budget: 150_000, spent: 62_000, todaySpent: 1_850, language: "en", hidden: false, updatedAt: noon)
        let old: Data = try encoder.encode(snapshot)
        XCTAssertFalse(String(decoding: old, as: UTF8.self).contains("stars"))
        XCTAssertNil(try decoder.decode(BudgetSnapshot.self, from: old).stars)
        snapshot.stars = StarSnapshot(today: today, run: 3, days: [today - 2, today - 1, today])
        XCTAssertEqual(try decoder.decode(BudgetSnapshot.self, from: encoder.encode(snapshot)), snapshot)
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
        // Worked out once, and the same as in the app.
        var physics = JarPhysics()
        physics.settle(0.62)
        for _ in 0..<2 {
            let stars: [JarPhysics.Star] = JarPhysics.settled(0.62)
            XCTAssertEqual(stars.map(\.x), physics.stars.map(\.x)); XCTAssertEqual(stars.map(\.y), physics.stars.map(\.y))
        }
        XCTAssertTrue(JarPhysics.settled(0).isEmpty)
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

    @MainActor func testTheMoonCalmsDownByItself() async throws {
        let heart = MoonHeart()
        heart.feel(.cheer, for: 0.2)
        heart.say("Hello", for: 0.2)
        heart.hop(0.5)
        XCTAssertEqual(heart.mood, .cheer); XCTAssertEqual(heart.words, "Hello"); XCTAssertEqual(heart.hops, 1); XCTAssertEqual(heart.high, 0.5)
        for _ in 0..<40 where heart.mood != nil || heart.words != nil { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertNil(heart.mood); XCTAssertNil(heart.words)
        heart.say("Again", for: 9)
        heart.hush()
        XCTAssertNil(heart.words)
    }
}

/// What is in the sky on an ordinary day.
final class SkyTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = Festival.zone
        return calendar
    }
    private func day(_ year: Int, _ month: Int, _ day: Int) -> Date { calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))! }

    /// Every day of the week has a sky of its own, the full moon has the lanterns, and one kept in Settings stays.
    func testEveryDayHasItsSky() {
        let days: [Date] = (27...31).map { day(2026, 12, $0) } + (1...2).map { day(2027, 1, $0) }
        let week: [SkyScene] = days.map { SkyScene.of($0, calendar: calendar) }
        XCTAssertEqual(week, [.kites, .planes, .seeds, .bubbles, .butterflies, .blossoms, .balloons])
        for (index, scene) in week.enumerated() { XCTAssertEqual(scene.weekday, index + 1, scene.rawValue) }
        XCTAssertEqual(SkyScene.of(day(2026, 12, 23), calendar: calendar), .lanterns, "The fifteenth of the lunar month")
        XCTAssertEqual(SkyScene.of(day(2027, 1, 22), calendar: calendar), .lanterns)
        XCTAssertNil(SkyScene.lanterns.weekday)
        XCTAssertEqual(SkyScene.showing(on: day(2026, 12, 28), choice: "lanterns"), .lanterns)
        XCTAssertEqual(SkyScene.showing(on: day(2026, 12, 28), choice: "rain"), SkyScene.of(day(2026, 12, 28)), "An unknown one follows the week")
    }

    /// Each has a name, a day and something for the moon to say in every language, short enough for its bubble.
    func testEverySkyHasWords() {
        let store = UserDefaults.standard
        let before = store.object(forKey: "appLanguage")
        defer { store.set(before, forKey: "appLanguage") }
        for language in ["zh", "en", "ms"] {
            store.set(language, forKey: "appLanguage")
            XCTAssertEqual(Set(SkyScene.allCases.map(\.title)).count, SkyScene.allCases.count, language)
            XCTAssertEqual(Set(SkyScene.allCases.map(\.when)).count, SkyScene.allCases.count, language)
            for scene in SkyScene.allCases {
                for dark in [false, true] {
                    let words: String = scene.words(dark: dark)
                    XCTAssertFalse(words.isEmpty, scene.rawValue)
                    XCTAssertLessThan(words.count, 48, words)
                }
            }
            XCTAssertNotEqual(SkyScene.butterflies.words(dark: true), SkyScene.butterflies.words(dark: false), "By night they are fireflies")
        }
    }

    func testTheSkySwaysAndComesToRest() {
        XCTAssertEqual(SkyStage.stir(-1), 0)
        XCTAssertEqual(SkyStage.stir(SkyStage.stirring), 0)
        let after: [Double] = stride(from: 0.2, to: SkyStage.stirring, by: 0.1).map { SkyStage.stir($0) }
        XCTAssertGreaterThan(after.first ?? 0, 0.7)
        XCTAssertEqual(after, after.sorted(by: >), "Strong at the touch, then fading")
        XCTAssertEqual(SkyStage.part(1, of: 2), 0.5)
        XCTAssertEqual(SkyStage.part(9, of: 2), 1)
        XCTAssertEqual(SkyStage.part(-1, of: 2), 0)
    }

    /// A festival has the sky first; Settings can turn either off, and says what is on.
    @MainActor func testAFestivalHasTheSkyFirst() {
        let store = UserDefaults.standard
        let keys: [String] = [SkyScene.settingKey, SkyScene.choiceKey, Festival.settingKey, Festival.previewKey, "appLanguage"]
        let before: [Any?] = keys.map { store.object(forKey: $0) }
        defer { for (key, value) in zip(keys, before) { store.set(value, forKey: key) } }
        store.set("en", forKey: "appLanguage")
        store.set(true, forKey: SkyScene.settingKey)
        store.set("planes", forKey: SkyScene.choiceKey)
        store.set(true, forKey: Festival.settingKey)
        store.set("christmas", forKey: Festival.previewKey)
        XCTAssertNil(SkyScene.now)
        XCTAssertEqual(SkyPageView.summary(skies: true, choice: "planes", festivals: true, preview: "christmas"), "Christmas")
        store.set(false, forKey: Festival.settingKey)
        XCTAssertEqual(SkyScene.now, .planes)
        XCTAssertEqual(MoonFact.sky(on: day(2026, 7, 1), dark: false).map(\.words), [SkyScene.planes.words(dark: false)])
        XCTAssertEqual(SkyPageView.summary(skies: true, choice: "planes", festivals: false, preview: "christmas"), "Paper planes")
        XCTAssertEqual(SkyPageView.summary(skies: true, choice: "", festivals: false, preview: ""), "Changes every day")
        store.set(false, forKey: SkyScene.settingKey)
        XCTAssertNil(SkyScene.now)
        XCTAssertEqual(SkyPageView.summary(skies: false, choice: "planes", festivals: true, preview: ""), "Off")
    }

    /// Within three weeks of it, the moon looks forward to a festival.
    @MainActor func testTheMoonLooksForwardToAFestival() {
        XCTAssertEqual(Festival.next(after: day(2026, 12, 10)), .christmas)
        XCTAssertEqual(Festival.next(after: day(2026, 12, 27)), .newYear)
        XCTAssertNil(Festival.next(after: day(2026, 7, 1)))
    }

    /// Every sky, its flourish and its small picture are there in the light and in the dark. Before a sky comes in and
    /// after a flourish there is nothing left on the page.
    @MainActor func testEverySkyIsDrawn() throws {
        let page = CGSize(width: 201, height: 437), small = CGSize(width: 110, height: 76)
        let from = CGPoint(x: 160, y: 120)
        for scene in SkyScene.allCases {
            for dark in [false, true] {
                let name: String = scene.rawValue + (dark ? ", dark" : ", light")
                let here = SkyMoment(time: scene.still, dark: dark, width: 201, height: 437)
                var early: SkyMoment = here
                early.come = 0
                let shown: Double = try covered(page) { SkyPainter.paint(scene, here, in: $0) }
                let ahead: Double = try covered(page) { SkyPainter.paint(scene, early, in: $0) }
                let flourish: Double = try covered(page) { SkyShow.paint(scene, 1.2, from: from, dark: dark, size: page, in: $0) }
                let over: Double = try covered(page) { SkyShow.paint(scene, SkyShow.seconds, from: from, dark: dark, size: page, in: $0) }
                let picture: Double = try covered(small) { SkyPicture.paint(scene, dark: dark, size: small, in: $0) }
                XCTAssertGreaterThan(shown, 0.02, name)
                XCTAssertLessThan(ahead, 0.002, name)
                XCTAssertGreaterThan(flourish, 0.02, name)
                XCTAssertLessThan(over, 0.002, name)
                XCTAssertGreaterThan(picture, 0.05, name)
            }
        }
    }
    /// New Year has fireworks: behind the page, across it and on its card, and nothing is left once they are over.
    @MainActor func testNewYearHasFireworks() throws {
        XCTAssertTrue(FestivalSky.drawn(.newYear))
        XCTAssertFalse(FestivalSky.drawn(.christmas), "It has its snow")
        XCTAssertEqual(Festival.current(on: day(2027, 1, 3)), .newYear, "Through the weekend after it")
        XCTAssertNil(Festival.current(on: day(2027, 1, 4)))
        let page = CGSize(width: 201, height: 437), card = CGSize(width: 92, height: 58)
        let from = CGPoint(x: 160, y: 120)
        for dark in [false, true] {
            let name: String = dark ? "dark" : "light"
            let here = SkyMoment(time: FestivalSky.still, dark: dark, width: 201, height: 437)
            var early: SkyMoment = here
            early.come = 0
            let shown: Double = try covered(page) { FestivalSky.paint(.newYear, here, in: $0) }
            let ahead: Double = try covered(page) { FestivalSky.paint(.newYear, early, in: $0) }
            let flourish: Double = try covered(page) { FestivalSky.show(.newYear, 1.2, from: from, dark: dark, size: page, in: $0) }
            let over: Double = try covered(page) { FestivalSky.show(.newYear, SkyShow.seconds, from: from, dark: dark, size: page, in: $0) }
            let picture: Double = try covered(card) { FestivalSky.picture(.newYear, nil, dark: dark, size: card, in: $0) }
            XCTAssertGreaterThan(shown, 0.02, name)
            XCTAssertLessThan(ahead, 0.002, name)
            XCTAssertGreaterThan(flourish, 0.05, name)
            XCTAssertLessThan(over, 0.002, name)
            XCTAssertGreaterThan(picture, 0.05, name)
        }
    }
    /// How much of a page has something on it, 0–1.
    @MainActor private func covered(_ size: CGSize, _ draw: @escaping (GraphicsContext) -> Void) throws -> Double {
        let renderer = ImageRenderer(content: Canvas { context, _ in draw(context) }.frame(width: size.width, height: size.height))
        let picture: CGImage = try XCTUnwrap(renderer.cgImage)
        let width: Int = picture.width, height: Int = picture.height
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let copied: Bool = bytes.withUnsafeMutableBytes { space in
            guard let copy = CGContext(data: space.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                       space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            copy.draw(picture, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        XCTAssertTrue(copied)
        var there = 0
        for index in stride(from: 3, to: bytes.count, by: 4) where bytes[index] > 8 { there += 1 }
        return Double(there) / Double(width * height)
    }
}
