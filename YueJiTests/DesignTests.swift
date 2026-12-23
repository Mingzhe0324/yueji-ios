import XCTest
import SwiftUI
@testable import YueJi

/// The figures and shapes behind the Overview's header: the moon, the bar of categories, today's share and the sky.
final class DesignTests: XCTestCase {
    private let calendar = InsightCalendar.make()
    private func day(_ year: Int, _ month: Int, _ day: Int, hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    // MARK: The moon

    func testMoonIsNewAtTheStartAndFullAtTheEnd() {
        let rect = CGRect(x: 0, y: 0, width: 100, height: 100)
        XCTAssertTrue(MoonLitSide(fraction: 0).path(in: rect).isEmpty)
        // Lit from the right: a sliver on that limb first. Just above the middle, where the outline's curves join and
        // a point level with the joint can count as either side.
        let sliver = MoonLitSide(fraction: 0.1).path(in: rect)
        XCTAssertTrue(sliver.contains(CGPoint(x: 97, y: 46)))
        XCTAssertFalse(sliver.contains(CGPoint(x: 60, y: 46)))
        let half = MoonLitSide(fraction: 0.5).path(in: rect)
        XCTAssertTrue(half.contains(CGPoint(x: 55, y: 46)))
        XCTAssertFalse(half.contains(CGPoint(x: 45, y: 46)))
        let full = MoonLitSide(fraction: 1).path(in: rect)
        XCTAssertTrue(full.contains(CGPoint(x: 3, y: 46)))
        XCTAssertTrue(full.contains(CGPoint(x: 97, y: 46)))
        // Never outside the disc, whatever it is given.
        let bounds = MoonLitSide(fraction: 4).path(in: rect).boundingRect
        XCTAssertTrue(rect.insetBy(dx: -0.5, dy: -0.5).contains(bounds), "\(bounds)")
    }

    @MainActor func testMoonSaysHowManyDaysAreLeft() {
        let december = day(2026, 12, 1)
        let early = BudgetPace(spent: 0, budget: 0, month: december, now: day(2026, 12, 23))
        XCTAssertTrue(MonthMoonColumn.daysLeft(early).contains("9"))
        // The same count as the widget's, today included.
        XCTAssertEqual(BudgetSnapshot.daysLeft(at: day(2026, 12, 23), calendar: calendar), early.days - early.daysPassed + 1)
        let last = BudgetPace(spent: 0, budget: 0, month: december, now: day(2026, 12, 31))
        XCTAssertFalse(MonthMoonColumn.daysLeft(last).contains("1"))
    }

    // MARK: The headline amount

    func testHeadlineAmountSplitsCurrencyRinggitAndSen() {
        let plain = HeroAmount.parts("RM 1,234.50")
        XCTAssertEqual(plain.unit, "RM ")
        XCTAssertEqual(plain.whole, "1,234")
        XCTAssertEqual(plain.fraction, ".50")
        let refunded = HeroAmount.parts(money(-50))
        XCTAssertEqual(refunded.unit, "\u{2212}RM ")
        XCTAssertEqual(refunded.whole + refunded.fraction, "0.50")
        let hidden = HeroAmount.parts("RM ••••")
        XCTAssertEqual(hidden.unit + hidden.whole + hidden.fraction, "RM ••••")
        XCTAssertEqual(String(HeroAmount.styled("RM 1,234.50", size: 44).characters), "RM 1,234.50")
    }

    // MARK: Where the month went

    func testCategoryBarKeepsFiveAndPutsTheRestLast() {
        let totals = ["餐饮": 5000, "交通": 3000, "购物": 2000, "娱乐": 1500, "医疗": 1200, "教育": 800, "其他": 4000, "住房": 0]
        let content = CategoryRibbonParts(totals: totals)
        XCTAssertEqual(content.parts.map(\.id), ["餐饮", "交通", "购物", "娱乐", "医疗", ""])
        // Everything adds up to the month, the empty category left out.
        XCTAssertEqual(content.total, 17500)
        XCTAssertEqual(content.parts.reduce(0) { $0 + $1.cents }, content.total)
        XCTAssertEqual(content.parts.last?.cents, 4800)
        XCTAssertEqual(content.percent(content.parts[0]), 29)
        XCTAssertTrue(CategoryRibbonParts(totals: [:]).parts.isEmpty)
    }

    func testCategoryBarFillsItsWidthAndShowsTheSmallest() {
        let widths = CategoryRibbonParts.widths([100_000, 50_000, 40], across: 320, gap: 2)
        XCTAssertEqual(widths.reduce(0, +), 320 - 4, accuracy: 0.01)
        XCTAssertGreaterThanOrEqual(widths[2], 4)
        XCTAssertGreaterThan(widths[0], widths[1])
        XCTAssertEqual(CategoryRibbonParts.widths([900], across: 320, gap: 2), [320])
        XCTAssertTrue(CategoryRibbonParts.widths([], across: 320, gap: 2).isEmpty)
        // No room yet, as on the first layout pass: nothing negative.
        XCTAssertFalse(CategoryRibbonParts.widths([10, 10, 10], across: 0, gap: 2).contains { $0 < 0 })
    }

    // MARK: Today

    private func snapshot(budget: Int, spent: Int, today: Int, on date: Date) -> BudgetSnapshot {
        BudgetSnapshot(month: BudgetSnapshot.monthKey(date), day: Calendar.app.startOfDay(for: date), budget: budget, spent: spent,
                       todaySpent: today, language: "en", hidden: false, updatedAt: date)
    }

    func testTodayShowsWhatIsLeftOfItsShare() throws {
        let date = day(2026, 12, 22)
        // RM 1,000 less RM 500 before today leaves RM 500 for the ten days from the 22nd: RM 50 a day.
        let within = try XCTUnwrap(TodayBudget(snapshot(budget: 100_000, spent: 52_000, today: 2_000, on: date), now: date))
        XCTAssertEqual(within.left, 3_000)
        XCTAssertFalse(within.over)
        XCTAssertEqual(within.used, 0.4, accuracy: 0.0001)
        let over = try XCTUnwrap(TodayBudget(snapshot(budget: 100_000, spent: 58_000, today: 8_000, on: date), now: date))
        XCTAssertEqual(over.left, -3_000)
        XCTAssertTrue(over.over)
        XCTAssertEqual(over.used, 1)
        // The month's budget is already gone: nothing for today, and the meter is full rather than empty.
        let gone = try XCTUnwrap(TodayBudget(snapshot(budget: 100_000, spent: 120_000, today: 0, on: date), now: date))
        XCTAssertTrue(gone.over)
        XCTAssertEqual(gone.used, 1)
        XCTAssertNil(TodayBudget(snapshot(budget: 0, spent: 2_000, today: 2_000, on: date), now: date))
    }

    @MainActor func testAppAndWidgetReadTheSameBudget() {
        var ledger = Ledger()
        let now = day(2026, 12, 22)
        ledger.budgets[monthKey(now)] = 100_000
        ledger.expenses = [Expense(merchant: "Lunch", cents: 2_000, date: now, category: "餐饮"),
                           Expense(merchant: "Grab", cents: 1_500, date: day(2026, 12, 2), category: "交通"),
                           Expense(merchant: "November", cents: 9_900, date: day(2026, 11, 30), category: "交通")]
        let snapshot = BudgetSnapshot(ledger: ledger, now: now)
        XCTAssertEqual(snapshot.month, "2026-12")
        XCTAssertEqual(snapshot.budget, 100_000)
        XCTAssertEqual(snapshot.spent, 3_500)
        XCTAssertEqual(snapshot.todaySpent, 2_000)
        XCTAssertTrue(snapshot.isCurrent(at: now))
    }

    // MARK: The sky

    func testSkyChangesSmoothlyThroughTheDay() {
        for tab in 0..<5 {
            for layer in 0..<3 {
                var previous = DaylightPalette.rgb(hour: 0, tab: tab, layer: layer)
                for step in 1...(24 * 12) {
                    let now = DaylightPalette.rgb(hour: Double(step) / 12, tab: tab, layer: layer)
                    for (a, b) in [(previous.0, now.0), (previous.1, now.1), (previous.2, now.2)] {
                        XCTAssertTrue((0...1).contains(b))
                        // Five minutes never shift a colour enough to notice.
                        XCTAssertLessThan(abs(a - b), 0.03)
                    }
                    previous = now
                }
                let midnight = DaylightPalette.rgb(hour: 0, tab: tab, layer: layer)
                XCTAssertEqual(previous.0, midnight.0, accuracy: 0.0001)
                XCTAssertEqual(previous.2, midnight.2, accuracy: 0.0001)
            }
        }
        XCTAssertTrue(DaylightPalette.isNight(hour: 23))
        XCTAssertTrue(DaylightPalette.isNight(hour: 3))
        XCTAssertFalse(DaylightPalette.isNight(hour: 13))
    }

    // MARK: Days and times in lists

    func testRecordsNameTodayAndYesterdayThenTheDate() {
        let now = day(2026, 12, 23, hour: 9)
        XCTAssertEqual(recordDay(day(2026, 12, 23, hour: 1), now: now), tr("今天", "Today", "Hari ini"))
        XCTAssertEqual(recordDay(day(2026, 12, 22, hour: 23), now: now), tr("昨天", "Yesterday", "Semalam"))
        XCTAssertEqual(recordDay(day(2026, 12, 21), now: now), dateLabel(day(2026, 12, 21), now: now))
        // Yesterday was last year.
        XCTAssertEqual(recordDay(day(2026, 12, 31), now: day(2027, 1, 1)), tr("昨天", "Yesterday", "Semalam"))
    }

    func testLedgerHeadingsAddTheDateToTodayAndYesterday() {
        let now = day(2026, 12, 23)
        let today = ledgerDayTitle(day(2026, 12, 23, hour: 2), today: now)
        XCTAssertTrue(today.hasPrefix(tr("今天", "Today", "Hari ini")) && today.contains("23"), today)
        let yesterday = ledgerDayTitle(day(2026, 12, 22), today: now)
        XCTAssertTrue(yesterday.hasPrefix(tr("昨天", "Yesterday", "Semalam")) && yesterday.contains("22"), yesterday)
        let earlier = ledgerDayTitle(day(2026, 12, 21), today: now)
        XCTAssertTrue(earlier.contains("21") && !earlier.contains("·"), earlier)
    }

    func testMidnightExactlyMeansNoTimeWasGiven() {
        XCTAssertNil(recordTime(Calendar.app.startOfDay(for: day(2026, 12, 23))))
        XCTAssertNotNil(recordTime(day(2026, 12, 23, hour: 1)))
    }

    // MARK: The cache

    @MainActor func testCacheWorksOutAnOptionalTheFirstTime() {
        // A missing value must not read as a cached nil: "Left today" would never show.
        let key = "test.optional." + UUID().uuidString
        let first: Int? = DerivedCache.shared.value(key, revision: -7) { 5 }
        XCTAssertEqual(first, 5)
        var worked = 0
        let none: Int? = DerivedCache.shared.value(key + ".nil", revision: -7) { worked += 1; return nil }
        let again: Int? = DerivedCache.shared.value(key + ".nil", revision: -7) { worked += 1; return nil }
        XCTAssertNil(none)
        XCTAssertNil(again)
        XCTAssertEqual(worked, 1)
    }
}
