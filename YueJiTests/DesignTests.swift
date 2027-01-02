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

    @MainActor func testMoonPhotographsCoverEveryPhase() {
        // Every phase falls between two photographs, and both are in the app.
        for step in 0...200 {
            let place = MoonPhotograph.place(Double(step) / 200)
            XCTAssertTrue((0..<MoonPhotograph.phases).contains(place.lower))
            XCTAssertTrue((place.lower...place.lower + 1).contains(place.upper))
            XCTAssertTrue((0...1).contains(place.blend))
        }
        XCTAssertEqual(MoonPhotograph.place(0).lower, 0)
        XCTAssertEqual(MoonPhotograph.place(1).lower, MoonPhotograph.phases - 1)
        XCTAssertEqual(MoonPhotograph.place(-3).lower, 0)
        XCTAssertEqual(MoonPhotograph.place(7).upper, MoonPhotograph.phases - 1)
        for index in 0..<MoonPhotograph.phases {
            XCTAssertNotNil(UIImage(named: MoonPhotograph.name(index)), MoonPhotograph.name(index))
        }
    }

    @MainActor func testMoonTellsTheDayWhenTapped() {
        let pace = BudgetPace(spent: 0, budget: 0, month: day(2026, 12, 1), now: day(2026, 12, 24))
        let words: String = MonthMoonColumn.dayOfMonth(pace)
        XCTAssertTrue(words.contains("24") && words.contains("31"), words)
    }

    /// The moon and the star start and end where they should, and a star only flies to a total that can be seen.
    func testFlightsEndWhereTheyShould() {
        let start = CGPoint(x: 200, y: 430), end = CGPoint(x: 330, y: 240), bend = CGPoint(x: 220, y: 180)
        XCTAssertEqual(MoonPath.point(from: start, to: end, bend: bend, at: 0), start)
        XCTAssertEqual(MoonPath.point(from: start, to: end, bend: bend, at: 1), end)
        XCTAssertLessThan(MoonPath.point(from: start, to: end, bend: bend, at: 0.5).y, start.y)
        let screen = CGSize(width: 402, height: 874)
        XCTAssertTrue(MoonStage.inView(CGRect(x: 20, y: 280, width: 220, height: 50), screen: screen))
        XCTAssertFalse(MoonStage.inView(CGRect(x: 20, y: -40, width: 220, height: 50), screen: screen))
        XCTAssertFalse(MoonStage.inView(CGRect(x: 20, y: 800, width: 220, height: 50), screen: screen))
        XCTAssertFalse(MoonStage.inView(.zero, screen: screen))
        // The star lands beside a figure, its 28 points clear of the digits, and on the screen.
        for figure in [CGRect(x: 16, y: 280, width: 190, height: 40), CGRect(x: 250, y: 500, width: 120, height: 24),
                       CGRect(x: 60, y: 300, width: screen.width - 70, height: 40), CGRect(x: 16, y: 300, width: screen.width - 32, height: 40)] {
            let there: CGRect = MoonStage.beside(figure, screen: screen)
            XCTAssertFalse(CGRect(x: there.midX - 14, y: there.midY - 14, width: 28, height: 28).intersects(figure))
            // Only over a figure that fills the whole line.
            XCTAssertEqual(there.midY, figure.minX < 32 && figure.width > screen.width - 44 ? figure.minY - 16 : figure.midY)
            XCTAssertTrue(there.minX >= 0 && there.maxX <= screen.width)
        }
    }
    /// A phone that is busy saving draws nothing for a while; the star's flight waits for it instead of being over unseen.
    @MainActor func testTheStarFliesOnlyWhileItIsDrawn() {
        let clock = StarClock(), start = Date(timeIntervalSince1970: 1_000)
        clock.begin()
        XCTAssertEqual(clock.along(at: start, seconds: 0.66), 0)
        // Nothing was drawn for two seconds: it has hardly moved.
        XCTAssertLessThan(clock.along(at: start.addingTimeInterval(2), seconds: 0.66), 0.05)
        XCTAssertFalse(clock.over)
        var pictures = 0, before: Double = 0
        while !clock.over && pictures < 200 {
            pictures += 1
            let along: Double = clock.along(at: start.addingTimeInterval(2 + Double(pictures) / 60), seconds: 0.66)
            XCTAssertGreaterThanOrEqual(along, before)
            before = along
        }
        XCTAssertEqual(Double(pictures) / 60, 0.61, accuracy: 0.03)
        XCTAssertEqual(before, 1, accuracy: 0.001)
        clock.begin()
        XCTAssertEqual(clock.along(at: start.addingTimeInterval(9), seconds: 0.66), 0, "The next one starts over")
    }
    /// Money moved between two accounts: each balance waits until the star has been to its card, the first before the second.
    @MainActor func testMoneyMovesFromCardToCard() async throws {
        let stage = MoonStage(), one = StagePlace(), two = StagePlace()
        one.frame = CGRect(x: 280, y: 320, width: 90, height: 26)
        two.frame = CGRect(x: 280, y: 400, width: 90, height: 26)
        stage.show(one, at: .card("a"))
        stage.show(two, at: .card("b"))
        stage.expectMove(from: "a", to: "a")
        stage.expectMove(from: "a", to: "c")
        XCTAssertTrue(stage.waiting.isEmpty, "A card that isn't there is not worth waiting for")
        stage.expectMove(from: "a", to: "b")
        XCTAssertEqual(stage.waiting, ["a", "b"])
        stage.forgetMove()
        stage.carryMove(from: "a", to: "b")
        XCTAssertNil(stage.starGoal, "It came to nothing")
        stage.expectMove(from: "a", to: "b")
        stage.carryMove(from: "a", to: "b")
        // Beside the balance, never on it.
        XCTAssertEqual(stage.starGoal, CGRect(x: 378, y: 323, width: 20, height: 20))
        var seen: [Set<String>] = [stage.waiting]
        let latest: Date = Date().addingTimeInterval(10)
        while !stage.waiting.isEmpty && Date() < latest {
            // As if a picture were drawn.
            if stage.starFlies { _ = stage.starClock.along(at: Date(), seconds: stage.starSeconds) }
            try await Task.sleep(for: .milliseconds(10))
            if seen.last != stage.waiting { seen.append(stage.waiting) }
        }
        XCTAssertEqual(seen, [["a", "b"], ["b"], []])
        XCTAssertEqual(stage.touches, ["a": 1, "b": 1])
        XCTAssertNil(stage.starGoal)
    }
    /// On its way to the total the star touches none of the words: not the month's switcher, not the line above the total with
    /// the Ledger's count at its end, not the total itself. Measured on both pages.
    func testTheStarGoesAroundTheWords() {
        for width: CGFloat in [375, 402, 440] {
            let screen = CGSize(width: width, height: 874)
            for total: CGFloat in [165, 195, 230] {
                let figure = CGRect(x: 16, y: 285, width: total, height: 39)
                let words: [CGRect] = [CGRect(x: 16, y: 214, width: 218, height: 40), CGRect(x: 16, y: 261, width: 164, height: 20),
                                       CGRect(x: width - 86, y: 262, width: 70, height: 18), figure]
                let there: CGRect = MoonStage.beside(figure, screen: screen)
                let end = CGPoint(x: there.midX, y: there.midY)
                // From the form's moon, or from the edge when no moon let it go.
                for from: CGPoint? in [CGPoint(x: width - 80, y: 197), nil] {
                    let way = StarWay.to(end, from: from, screen: screen)
                    if let from { XCTAssertEqual(way.point(at: 0), from) }
                    XCTAssertEqual(way.point(at: 1), end)
                    for step in 0...60 {
                        let along = Double(step) / 60
                        let star: CGRect = square(way.point(at: along), side: 40 - 12 * CGFloat(along))
                        XCTAssertFalse(words.contains { star.intersects($0) }, "\(width) \(total) \(along)")
                    }
                }
            }
        }
    }
    /// Between two bank cards it goes along their edge, behind the balances and on the screen.
    func testTheStarStaysBehindTheBalances() {
        for width: CGFloat in [375, 402, 440] {
            let screen = CGSize(width: width, height: 874)
            let one = CGRect(x: width - 152, y: 452, width: 120, height: 24), two = CGRect(x: width - 172, y: 522, width: 140, height: 24)
            let first: CGRect = MoonStage.beside(one, screen: screen), second: CGRect = MoonStage.beside(two, screen: screen)
            let start = CGPoint(x: first.midX, y: first.midY), end = CGPoint(x: second.midX, y: second.midY)
            for way in [StarWay.hop(from: start, to: end, screen: screen), StarWay.hop(from: end, to: start, screen: screen)] {
                for step in 0...40 {
                    let place: CGPoint = way.point(at: Double(step) / 40)
                    XCTAssertFalse(square(place, side: 28).intersects(one) || square(place, side: 28).intersects(two))
                    XCTAssertLessThanOrEqual(place.x, width)
                }
            }
            // It reaches the first card from above, past the shortcuts.
            let arrives = StarWay.to(start, from: CGPoint(x: width - 72, y: 170), screen: screen)
            let tile = CGRect(x: width - 86, y: 335, width: 50, height: 60)
            for step in 0...40 {
                let along = Double(step) / 40
                let star: CGRect = square(arrives.point(at: along), side: 40 - 12 * CGFloat(along))
                XCTAssertFalse(star.intersects(tile) || star.intersects(one), "\(width) \(along)")
            }
        }
    }
    private func square(_ middle: CGPoint, side: CGFloat) -> CGRect {
        CGRect(x: middle.x - side / 2, y: middle.y - side / 2, width: side, height: side)
    }
    /// The Overview and the Ledger make their total anew once the figures are read. The first one going away used to wipe out
    /// the second one's place, and then no star flew from Save.
    @MainActor func testATotalKeepsItsPlaceForAsLongAsItLives() {
        let stage = MoonStage()
        var first: StagePlace? = StagePlace()
        var second: StagePlace? = StagePlace()
        let place = CGRect(x: 20, y: 280, width: 220, height: 50)
        first?.frame = CGRect(x: 20, y: 280, width: 10, height: 50)
        second?.frame = place
        if let first { stage.show(first, at: .total(0)) }
        if let second { stage.show(second, at: .total(0)) }
        first = nil
        XCTAssertEqual(stage.frame(of: .total(0)), place)
        XCTAssertNil(stage.frame(of: .total(1)), "Each tab has its own total")
        second = nil
        XCTAssertNil(stage.frame(of: .total(0)), "Gone with its view")
    }

    /// The light on the cards follows a turn of the phone, stays within its bounds, and comes to rest however the phone is held.
    func testTiltFollowsTheHandAndComesToRest() {
        var lean = CGPoint.zero, rest = CGPoint(x: 0, y: -0.6)
        // Held still: nothing moves.
        for _ in 0..<30 {
            let step = PhoneTilt.next(lean: lean, rest: rest, reading: CGPoint(x: 0, y: -0.6))
            lean = step.lean; rest = step.rest
        }
        XCTAssertEqual(lean, .zero)
        // A quick turn to the right, held there.
        var most: CGFloat = 0
        for index in 0..<600 {
            let step = PhoneTilt.next(lean: lean, rest: rest, reading: CGPoint(x: 0.5, y: -0.6))
            lean = step.lean; rest = step.rest
            most = max(most, lean.x)
            XCTAssertLessThanOrEqual(abs(lean.x), 1); XCTAssertLessThanOrEqual(abs(lean.y), 1)
            if index == 12 { XCTAssertGreaterThan(lean.x, 0.8) }
        }
        XCTAssertGreaterThan(most, 0.9)
        XCTAssertLessThan(abs(lean.x), 0.02)
        // Across the back of the circle the short way is taken.
        let turned = PhoneTilt.next(lean: .zero, rest: CGPoint(x: 0, y: 3.1), reading: CGPoint(x: 0, y: -3.1))
        XCTAssertGreaterThan(turned.lean.y, 0); XCTAssertLessThan(turned.lean.y, 0.1)
    }

    /// Every festival has a sky of three colours.
    @MainActor func testEveryFestivalHasASky() {
        for festival in Festival.allCases { XCTAssertEqual(festival.palette.count, 3, festival.greeting) }
    }

    /// Things that come in together keep one clock: a row made a little later still joins the others, and one that is only
    /// seen once the page is scrolled is simply there. Wise's card at the end of the list used to pop up alone.
    func testWhatComesInTogetherKeepsStep() {
        XCTAssertEqual(Entrance.left(after: 0.25, passed: 0) ?? -1, 0.25, accuracy: 0.0001)
        XCTAssertEqual(Entrance.left(after: 0.25, passed: 0.1) ?? -1, 0.15, accuracy: 0.0001)
        XCTAssertEqual(Entrance.left(after: 0.25, passed: 0.4) ?? -1, 0, accuracy: 0.0001, "A little late: at once")
        XCTAssertNil(Entrance.left(after: 0.25, passed: 2), "Much later: nothing plays")
    }

    /// However many accounts there are, their cards come up as one movement, and the light that crosses them can be seen
    /// on every bank's colours: white light on Wise's pale green has to be stronger than on a dark card.
    @MainActor func testEveryBankCardComesUpAlike() {
        for index in 1...8 { XCTAssertEqual(DealtCard.after(index) - DealtCard.after(index - 1), 0.04, accuracy: 0.0001) }
        XCTAssertEqual(DealtCard.after(30), DealtCard.after(8), accuracy: 0.0001)
        XCTAssertLessThan(DealtCard.after(30) - DealtCard.after(0), 0.35)
        let white = CardTone(0xFFFFFF)
        func lightness(_ tone: CardTone) -> Double { 116 * pow(max(tone.luminance, 0.009), 1.0 / 3.0) - 16 }
        for (bank, look) in BankCardLook.banks {
            let strength: Double = CardLight.strength(pale: look.darkInk)
            for tone in [look.top, look.bottom] {
                XCTAssertGreaterThan(lightness(tone.mixed(with: white, strength)) - lightness(tone), 11, bank)
            }
        }
    }

    // MARK: Sound and touch

    @MainActor func testEveryTouchCanBePlayed() throws {
        let feels: [Feel] = [.press, .tick(0), .tick(1), .saved(0), .saved(0.5), .saved(1), .received, .reached, .removed, .returned,
                             .ready, .opening, .landed, .moon, .dealt(9), .caution, .refused, .stars(0), .stars(3), .stars(6), .stars(40)]
        for feel in feels {
            let beats: [TouchBeat] = feel.beats
            XCTAssertFalse(beats.isEmpty, "\(feel)")
            XCTAssertEqual(beats.map(\.at), beats.map(\.at).sorted(), "\(feel)")
            XCTAssertTrue(beats.allSatisfy { (0...1).contains($0.force) && (0...1).contains($0.edge) }, "\(feel)")
            XCTAssertLessThan((beats.map { $0.at + $0.length }.max() ?? 0), 1, "A touch is short: \(feel)")
            XCTAssertNoThrow(try Feel.pattern(beats), "\(feel)")
        }
        XCTAssertTrue(Feel.dealt(0).beats.isEmpty)
        XCTAssertEqual(Feel.dealt(40).beats.count, 9, "As many as come up together")
    }

    /// The more money was kept, the deeper it sounds and the heavier it feels.
    func testMoreMoneyIsDeeperAndHeavier() {
        XCTAssertEqual(Moment.weight(cents: 100), 0, accuracy: 0.0001)
        XCTAssertEqual(Moment.weight(cents: 100_000), 1, accuracy: 0.0001)
        XCTAssertEqual(Moment.weight(cents: -100_000), 1, accuracy: 0.0001, "Money going out weighs the same")
        let amounts: [Int] = [500, 1_250, 4_000, 12_000, 40_000, 100_000, 900_000]
        let weights: [Double] = amounts.map { Moment.weight(cents: $0) }
        XCTAssertEqual(weights, weights.sorted())
        XCTAssertEqual(Moment.saved(cents: 890).cue, .saved, "A coffee")
        XCTAssertEqual(Moment.saved(cents: 12_000).cue, .savedMid, "The week's groceries")
        XCTAssertEqual(Moment.saved(cents: 95_000).cue, .savedDeep, "The rent")
        let strongest: [Double] = weights.map { Feel.saved($0).beats.map(\.force).max() ?? 0 }
        XCTAssertEqual(strongest, strongest.sorted())
    }

    /// The chime of a save waits for the star that carries it to the total, and rings once.
    @MainActor func testTheChimeRingsOnceAsTheStarLands() async throws {
        var told: [Moment] = []
        let cue = ArrivalCue { told.append($0) }
        cue.offer(.saved(cents: 890))
        XCTAssertTrue(cue.carry())
        try await Task.sleep(for: .seconds(ArrivalCue.patience + 0.25))
        XCTAssertEqual(told, [], "Still on its way")
        // A budget now nearly used, then a goal reached: both are told, one after the other.
        var after: [Double] = []
        cue.follow { after.append(ProcessInfo.processInfo.systemUptime) }
        cue.follow { after.append(ProcessInfo.processInfo.systemUptime) }
        let landed: Double = ProcessInfo.processInfo.systemUptime
        cue.land()
        XCTAssertEqual(told, [.saved(cents: 890)])
        XCTAssertTrue(after.isEmpty, "What follows from it waits for the chime")
        cue.land()
        for _ in 0..<60 where after.count < 2 { try await Task.sleep(for: .milliseconds(100)) }
        XCTAssertEqual(told.count, 1, "Once")
        guard after.count == 2 else { return XCTFail("Both are told") }
        XCTAssertGreaterThan(after[0] - landed, ArrivalCue.breath * 0.95)
        XCTAssertGreaterThan(after[1] - landed, ArrivalCue.breath * 1.95)
        // No star: at once.
        XCTAssertFalse(cue.carry(), "Nothing to take")
        cue.offer(.received)
        try await Task.sleep(for: .seconds(ArrivalCue.patience + 0.3))
        XCTAssertEqual(told, [.saved(cents: 890), .received])
        // A star that never lands doesn't swallow it, and one with a longer way is given more time.
        cue.offer(.saved(cents: 1_200))
        XCTAssertTrue(cue.carry(atMost: 0.7))
        try await Task.sleep(for: .seconds(ArrivalCue.patience + 0.2))
        XCTAssertEqual(told.count, 2, "Still on its way")
        for _ in 0..<40 where told.count < 3 { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertEqual(told.last, .saved(cents: 1_200)); XCTAssertEqual(told.count, 3)
    }

    /// What comes too late no longer belongs to what is seen, and notes that had to wait never ring all at once.
    func testLateSoundsAreLeftOut() {
        let chime = FeedbackSounds.Cue.saved, pluck = FeedbackSounds.Cue.pluck3
        XCTAssertTrue(chime.fits(asked: 10, now: 10.3, lastPluck: 0))
        XCTAssertFalse(chime.fits(asked: 10, now: 10.6, lastPluck: 0))
        XCTAssertTrue(FeedbackSounds.Cue.launch.fits(asked: 10, now: 11, lastPluck: 0), "The opening waits for its chime")
        XCTAssertTrue(pluck.fits(asked: 10, now: 10.2, lastPluck: 0), "The first one sounds although the audio had to wake")
        XCTAssertFalse(pluck.fits(asked: 10.05, now: 10.201, lastPluck: 10.2), "The ones that waited behind it do not")
        XCTAssertTrue(pluck.fits(asked: 10.25, now: 10.25, lastPluck: 10.2))
    }

    @MainActor func testFestivalBellsFollowTheSettings() {
        let store = UserDefaults.standard
        let themes: Any? = store.object(forKey: Festival.settingKey), preview: Any? = store.object(forKey: Festival.previewKey)
        defer { store.set(themes, forKey: Festival.settingKey); store.set(preview, forKey: Festival.previewKey) }
        store.set("christmas", forKey: Festival.previewKey)
        store.set(true, forKey: Festival.settingKey)
        XCTAssertEqual(Festival.now, .christmas)
        store.set(false, forKey: Festival.settingKey)
        XCTAssertNil(Festival.now)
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

    @MainActor func testSavedMessageSaysWhatIsLeft() {
        let now = day(2026, 12, 22)
        var ledger = Ledger()
        ledger.budgets[monthKey(now)] = 100_000
        let lunch = Expense(id: "saved-lunch", merchant: "Nasi Lemak", cents: 1_200, date: now, category: "餐饮")
        ledger.expenses = [lunch]
        XCTAssertTrue(SavedWords.payment(lunch, hidden: false).contains("12.00"))
        XCTAssertFalse(SavedWords.payment(lunch, hidden: true).contains("12.00"))
        // RM 1,000 for the ten days from the 22nd is RM 100 a day; lunch took RM 12 of it.
        XCTAssertTrue(SavedWords.afterPayment(lunch, ledger: ledger, hidden: false, now: now).contains("88.00"))
        XCTAssertEqual(SavedWords.afterPayment(lunch, ledger: ledger, hidden: true, now: now), "Nasi Lemak")
        // An older payment and one outside the budget change nothing about today.
        var older = lunch; older.date = day(2026, 12, 20)
        XCTAssertEqual(SavedWords.afterPayment(older, ledger: ledger, hidden: false, now: now), "Nasi Lemak")
        var outside = lunch; outside.excludedFromBudget = true
        XCTAssertEqual(SavedWords.afterPayment(outside, ledger: ledger, hidden: false, now: now), "Nasi Lemak")
    }

    @MainActor func testSavedMessageAfterMoneyBetweenFriends() {
        XCTAssertTrue(SavedWords.friend(nil, name: "Amy").contains("Amy"))
        XCTAssertFalse(SavedWords.friend(nil, name: "Amy").contains("RM"))
        XCTAssertTrue(SavedWords.friend(FriendBalance(id: "amy", name: "Amy", owed: 5_000, payable: 3_000), name: "Amy").contains("20.00"))
        XCTAssertTrue(SavedWords.friend(FriendBalance(id: "amy", name: "Amy", owed: 0, payable: 700), name: "Amy").contains("7.00"))
        XCTAssertFalse(SavedWords.friend(FriendBalance(id: "amy", name: "Amy", owed: 700, payable: 700), name: "Amy").contains("0.00"))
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

    // MARK: Accounts

    /// A bank and a wallet with one of everything that moves a balance, both opened on 13 November.
    private func accounts() -> (ledger: Ledger, bank: BankAccount, wallet: BankAccount) {
        let opened = day(2026, 11, 13)
        let bank = BankAccount(id: "bank", name: "Maybank Savings", openingCents: 100_000, openingDate: opened, institution: "Maybank")
        let wallet = BankAccount(id: "wallet", name: "TNG eWallet", openingCents: 5_000, openingDate: opened, institution: "TNG")
        var ledger = Ledger()
        ledger.bankAccounts = [bank, wallet]
        ledger.expenses = [
            Expense(bankAccountID: "bank", id: "old", merchant: "Before", cents: 7_000, date: day(2026, 11, 1), category: "餐饮"),
            Expense(bankAccountID: "bank", id: "lunch", merchant: "Lunch", cents: 2_000, date: day(2026, 12, 20), category: "餐饮",
                    refunds: [RefundRecord(id: "back", cents: 500, date: day(2026, 12, 21), personalCents: 500, shares: [:])]),
            // Amy paid, so no account of mine moved.
            Expense(bankAccountID: "bank", id: "friend", merchant: "Dinner", cents: 9_900, date: day(2026, 12, 19), category: "餐饮", paidByFriend: "Amy"),
        ]
        ledger.incomes = [IncomeEntry(bankAccountID: "bank", id: "pay", source: "Acme", cents: 300_000, date: day(2026, 12, 1))]
        ledger.bankTransfers = [BankTransfer(id: "top", fromAccountID: "bank", toAccountID: "wallet", cents: 10_000, date: day(2026, 12, 10))]
        ledger.tngNotices = [TNGNotice(bankAccountID: "wallet", id: "amy", body: "RM 32.00 received from Amy", title: "Money in", date: day(2026, 12, 22),
                                       usesReceivedDate: false, kind: "incoming", status: "pending", cents: 3_200, party: "Amy")]
        return (ledger, bank, wallet)
    }

    func testAccountHistoryAgreesWithItsBalance() {
        let (ledger, bank, wallet) = accounts()
        let now = day(2026, 12, 23)
        XCTAssertEqual(ledger.bankBalance(bank), 388_500)
        XCTAssertEqual(ledger.bankBalance(wallet), 18_200)
        for account in [bank, wallet] {
            let history = BankHistory(ledger: ledger, account: account, now: now)
            XCTAssertEqual(history.balance, ledger.bankBalance(account))
            XCTAssertEqual(ledger.accountSummary(account, now: now).balance, ledger.bankBalance(account))
            XCTAssertEqual(history.entries.first?.after, history.balance)
            // Each entry starts from what the one before it left, down to the opening balance.
            for (newer, older) in zip(history.entries, history.entries.dropFirst()) {
                XCTAssertEqual((newer.after ?? 0) - newer.cents, older.after)
            }
            let first: BankHistory.Entry? = history.entries.last
            XCTAssertEqual((first?.after ?? 0) - (first?.cents ?? 0), account.openingCents)
            XCTAssertEqual(history.days.last?.balance, history.balance)
        }
        let summary = ledger.accountSummary(bank, now: now)
        XCTAssertEqual(summary.monthChange, 288_500)
        XCTAssertEqual(summary.last, day(2026, 12, 21))
        // Next month starts from no change.
        XCTAssertEqual(ledger.accountSummary(bank, now: day(2027, 1, 2)).monthChange, 0)
    }

    func testAccountHistoryListsWhatCountedNewestFirst() {
        let (ledger, bank, _) = accounts()
        let history = BankHistory(ledger: ledger, account: bank, now: day(2026, 12, 23))
        XCTAssertEqual(history.entries.map(\.record), [.refund(expense: "lunch", refund: "back"), .expense("lunch"), .transfer("top"), .income("pay")])
        XCTAssertEqual(history.entries.map(\.cents), [500, -2_000, -10_000, 300_000])
        // From before the opening balance: listed apart, and without a balance of its own.
        XCTAssertEqual(history.earlier.map(\.record), [.expense("old")])
        XCTAssertNil(history.earlier.first?.after)
        XCTAssertTrue(history.counts(.expense("lunch")))
        XCTAssertFalse(history.counts(.expense("friend")))
        XCTAssertFalse(history.counts(.expense("old")))
    }

    func testAccountBalanceDayByDay() {
        let (ledger, bank, _) = accounts()
        let now = day(2026, 12, 23)
        let days = BankHistory(ledger: ledger, account: bank, now: now).days
        // Since it was opened, both days included.
        XCTAssertEqual(days.count, 41)
        func balance(_ month: Int, _ date: Int) -> Int? {
            let start = Calendar.app.startOfDay(for: day(2026, month, date))
            return days.first { $0.date == start }?.balance
        }
        XCTAssertEqual(balance(11, 13), 100_000)
        XCTAssertEqual(balance(11, 30), 100_000)
        XCTAssertEqual(balance(12, 1), 400_000)
        XCTAssertEqual(balance(12, 10), 390_000)
        XCTAssertEqual(balance(12, 20), 388_000)
        XCTAssertEqual(balance(12, 23), 388_500)
        // A shorter look back starts from the balance of that day.
        let week = BankHistory(ledger: ledger, account: bank, now: now, span: 7).days
        XCTAssertEqual(week.count, 7)
        XCTAssertEqual(week.first?.balance, 390_000)
        // Nothing moved: no chart.
        let quiet = BankAccount(id: "quiet", name: "Quiet", openingCents: 900, openingDate: day(2026, 1, 1))
        XCTAssertTrue(BankHistory(ledger: ledger, account: quiet, now: now).days.isEmpty)
    }

    func testCorrectingABalanceLeavesTheRecordsAlone() throws {
        let (before, bank, wallet) = accounts()
        var ledger = before
        try ledger.correctBankBalance(id: "bank", to: 380_000)
        let corrected = try XCTUnwrap(ledger.bankAccounts.first { $0.id == "bank" })
        XCTAssertEqual(ledger.bankBalance(corrected), 380_000)
        XCTAssertEqual(corrected.openingCents, bank.openingCents - 8_500)
        XCTAssertEqual(ledger.bankBalance(wallet), before.bankBalance(wallet))
        XCTAssertEqual(ledger.expenses, before.expenses)
        XCTAssertEqual(ledger.incomes, before.incomes)
        XCTAssertEqual(ledger.bankTransfers, before.bankTransfers)
        XCTAssertThrowsError(try ledger.correctBankBalance(id: "gone", to: 1))
    }

    @MainActor func testBalanceChartKeepsRoomAndNeverInventsADebt() {
        func days(_ balances: [Int]) -> [BankHistory.DayBalance] {
            balances.enumerated().map { BankHistory.DayBalance(date: day(2026, 12, $0.offset + 1), balance: $0.element) }
        }
        let plain = AccountBalanceChart.range(days([10_000, 30_000]))
        XCTAssertEqual(plain.lowerBound, 70, accuracy: 0.001)
        XCTAssertEqual(plain.upperBound, 330, accuracy: 0.001)
        XCTAssertEqual(AccountBalanceChart.range(days([500, 50_000])).lowerBound, 0)
        XCTAssertLessThan(AccountBalanceChart.range(days([-5_000, 50_000])).lowerBound, -50)
    }

    func testEveryBankCardIsEasyToRead() {
        var looks: [(String, BankCardLook)] = BankCardLook.banks.map { ($0.key, $0.value) }
        looks.append(("cash", BankCardLook.cash))
        for (index, look) in BankCardLook.plain.enumerated() { looks.append(("plain " + String(index), look)) }
        let white = CardTone(0xFFFFFF)
        let dark = CardTone(0x1C1C1E)
        for (name, look) in looks {
            for tone in [look.top, look.bottom, look.top.mixed(with: look.bottom, 0.5)] {
                XCTAssertGreaterThanOrEqual(look.ink.contrast(with: tone), 4.5, name)
            }
            // The same colour as a line on the page's cards.
            XCTAssertGreaterThanOrEqual(look.line(dark: false).contrast(with: white), 3, name)
            XCTAssertGreaterThanOrEqual(look.line(dark: true).contrast(with: dark), 3, name)
        }
    }

    func testEveryDetailsCardIsEasyToRead() {
        let colours: [(String, Color)] = [("mint", IslandPalette.mint), ("sky", IslandPalette.sky), ("lavender", IslandPalette.lavender), ("pumpkin", IslandPalette.pumpkin),
                                          ("coral", IslandPalette.coral), ("berry", IslandPalette.berry), ("lagoon", IslandPalette.lagoon), ("leaf", IslandPalette.leaf), ("pebble", IslandPalette.pebble)]
        for (name, colour) in colours {
            let look: BankCardLook = .tinted(colour)
            for tone in [look.top, look.bottom, look.top.mixed(with: look.bottom, 0.5)] {
                XCTAssertGreaterThanOrEqual(look.ink.contrast(with: tone), 4.5, name)
            }
        }
        for group in NetWorthGroup.allCases {
            XCTAssertFalse(group.short.isEmpty || group.amountTitle.isEmpty, group.rawValue)
        }
    }

    func testAccountsFindTheirBanksColours() {
        XCTAssertEqual(BankIdentity.named("Maybank").look, BankCardLook.banks["Maybank"])
        XCTAssertEqual(BankIdentity.named("Maybank").logo, "BankMaybank")
        XCTAssertEqual(BankIdentity.named("Alliance Islamic Bank").look, BankCardLook.banks["Alliance Bank"])
        for name in ["Cash", "Tunai", "现金"] { XCTAssertEqual(BankIdentity.named(name).look, BankCardLook.cash, name) }
        // An unknown bank keeps one look of its own.
        let unknown = BankIdentity.named("Koperasi Kampung")
        XCTAssertTrue(BankCardLook.plain.contains(unknown.look))
        XCTAssertNil(unknown.logo)
        XCTAssertEqual(unknown, BankIdentity.named("Koperasi Kampung"))
        // Every logo named is in the app.
        for name in BankCardLook.banks.keys {
            if let logo = BankIdentity.named(name).logo { XCTAssertNotNil(UIImage(named: logo), logo) }
        }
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

    // MARK: - The entry form

    func testCategoryTilesKeepTheChosenOneAndTheLedgersOrder() {
        let names: [String] = ["a", "b", "c", "d", "e"]
        XCTAssertEqual(CategoryTiles.shown(names, uses: [:], selected: "a", room: 5), names)
        // The three used most, in the ledger's order.
        XCTAssertEqual(CategoryTiles.shown(names, uses: ["e": 9, "b": 5, "d": 2, "a": 1], selected: "b", room: 3), ["b", "d", "e"])
        // One that is hardly used still has its tile while it is chosen.
        XCTAssertEqual(CategoryTiles.shown(names, uses: ["e": 9, "b": 5, "d": 2, "a": 1], selected: "c", room: 3), ["b", "c", "e"])
        // A category that no longer exists takes nobody's place.
        XCTAssertEqual(CategoryTiles.shown(names, uses: ["e": 9, "b": 5, "d": 2], selected: "gone", room: 3), ["b", "d", "e"])
    }

    func testCategoryUsesCountOnlyTheLastMonths() {
        let now = Date()
        let old: Date = Calendar.app.date(byAdding: .month, value: -8, to: now) ?? now
        let expenses: [Expense] = [
            Expense(merchant: "A", cents: 100, date: now, category: "餐饮"), Expense(merchant: "B", cents: 100, date: now, category: "餐饮"),
            Expense(merchant: "C", cents: 100, date: old, category: "交通")]
        XCTAssertEqual(CategoryTiles.uses(expenses, now: now), ["餐饮": 2])
    }

    func testShopsOfferedWhileTyping() {
        let now = Date()
        let before: Date = now.addingTimeInterval(-86_400)
        var ledger = Ledger(expenses: [
            Expense(merchant: "Sushi King", cents: 100, date: before, category: "餐饮"), Expense(merchant: "sushi  king", cents: 100, date: now, category: "购物"),
            Expense(merchant: "Sushi Zanmai", cents: 100, date: now, category: "餐饮"), Expense(merchant: "Burger King", cents: 100, date: now, category: "餐饮"),
            Expense(merchant: "", cents: 100, date: now, category: "其他")])
        ledger.merchantCategories = ["burger king": "娱乐"]
        let shops: [KnownMerchant] = MerchantSuggestions.known(ledger)
        XCTAssertEqual(shops.count, 3, "One shop however it was typed, and none without a name")
        XCTAssertEqual(shops.first?.payments, 2)
        XCTAssertEqual(shops.first?.category, "购物", "Its latest category")
        XCTAssertEqual(shops.first { $0.id == "burger king" }?.category, "娱乐", "A remembered category comes first")
        // Beginning with it before a word inside; the most often paid first.
        XCTAssertEqual(MerchantSuggestions.matching("su", in: shops).map(\.id), ["sushi king", "sushi zanmai"])
        XCTAssertEqual(MerchantSuggestions.matching("king", in: shops).map(\.id), ["sushi king", "burger king"])
        XCTAssertTrue(MerchantSuggestions.matching("Burger King", in: shops).isEmpty, "Nothing to offer once it is complete")
        XCTAssertTrue(MerchantSuggestions.matching("  ", in: shops).isEmpty)
    }

    func testShopsThatWerePaidTheSameAmount() {
        let now = Date()
        func paid(_ shop: String, _ cents: Int, _ daysAgo: Double, _ category: String = "餐饮") -> Expense {
            Expense(merchant: shop, cents: cents, date: now.addingTimeInterval(-86_400 * daysAgo), category: category)
        }
        var ledger = Ledger(expenses: [
            paid("FamilyMart", 890, 1), paid("familymart ", 890, 9, "购物"), paid("Tealive", 890, 2), paid("Zus Coffee", 890, 3),
            paid("Mydin", 890, 4), paid("Lotus's", 1890, 0), paid("", 890, 0)])
        ledger.merchantCategories = ["tealive": "娱乐"]
        let shops: [KnownMerchant] = MerchantSuggestions.paying(890, in: ledger)
        XCTAssertEqual(shops.map(\.id), ["familymart", "tealive", "zus coffee"], "The most often paid, then the latest, three at most")
        XCTAssertEqual(shops.first?.payments, 2)
        XCTAssertEqual(shops.first?.category, "餐饮", "Its latest category")
        XCTAssertEqual(shops.first { $0.id == "tealive" }?.category, "娱乐", "A remembered category comes first")
        XCTAssertTrue(MerchantSuggestions.paying(0, in: ledger).isEmpty)
        XCTAssertTrue(MerchantSuggestions.paying(891, in: ledger).isEmpty)
    }

    func testAmountShrinksToStayInView() {
        XCTAssertEqual(EntryAmountRow<EmptyView>.size(52, characters: 0), 52)
        XCTAssertEqual(EntryAmountRow<EmptyView>.size(52, characters: 5), 52)
        XCTAssertLessThan(EntryAmountRow<EmptyView>.size(52, characters: 11), 45)
        XCTAssertEqual(EntryAmountRow<EmptyView>.size(120, characters: 3), 68, "Large text sizes stop at 68")
        XCTAssertGreaterThanOrEqual(EntryAmountRow<EmptyView>.size(52, characters: 40), 24)
        // Beside the moon there is less room: an everyday amount keeps its size, a long one gives way sooner.
        XCTAssertEqual(EntryAmountRow<EmptyView>.size(52, characters: 5, room: 187), 52, "12.50 on the narrowest phone")
        XCTAssertLessThan(EntryAmountRow<EmptyView>.size(52, characters: 8, room: 187), EntryAmountRow<EmptyView>.size(52, characters: 8))
        XCTAssertGreaterThanOrEqual(EntryAmountRow<EmptyView>.size(52, characters: 40, room: 187), 24)
    }

    func testMoonKnowsWhatAnAmountDoesToTheBudget() {
        func meaning(_ cents: Int?, today: Int? = 5_000, month: Int? = 50_000) -> AmountMeaning {
            AmountMeaning.of(cents, todayLeft: today, monthLeft: month, spent: 10_000)
        }
        XCTAssertEqual(meaning(nil), .empty)
        XCTAssertEqual(meaning(0), .empty)
        XCTAssertEqual(meaning(1_250), .fits(3_750))
        XCTAssertEqual(meaning(5_000), .fits(0), "All of today's share still fits")
        XCTAssertEqual(meaning(8_000), .overDay(3_000))
        XCTAssertEqual(meaning(50_000), .overDay(45_000), "All that the month has left")
        XCTAssertEqual(meaning(60_000), .overMonth(10_000))
        XCTAssertEqual(meaning(1_000, today: -2_000, month: -2_000), .overMonth(3_000), "The month's budget was gone already")
        XCTAssertEqual(meaning(1_000, today: -500, month: 20_000), .overDay(1_500), "Today's share was gone already")
        XCTAssertEqual(meaning(1_250, today: nil, month: nil), .month(11_250), "Without a budget: what the month comes to")
        // It worries only when the month hasn't got that much.
        XCTAssertEqual(meaning(60_000).mood, .worried)
        XCTAssertNil(meaning(8_000).mood)
        XCTAssertNil(meaning(1_250).mood)
    }

    func testMoonSaysNoAmountsWhileTheyAreHidden() {
        let all: [AmountMeaning] = [.empty, .month(11_250), .fits(3_750), .overDay(3_000), .overMonth(10_000)]
        for meaning in all { XCTAssertNil(meaning.words(hidden: true).rangeOfCharacter(from: .decimalDigits), "\(meaning)") }
        XCTAssertTrue(AmountMeaning.fits(3_750).words(hidden: false).contains("37.50"))
        XCTAssertTrue(AmountMeaning.overDay(3_000).words(hidden: false).contains("30.00"))
        XCTAssertTrue(AmountMeaning.overMonth(10_000).words(hidden: false).contains("100.00"))
        XCTAssertTrue(AmountMeaning.month(11_250).words(hidden: false).contains("112.50"))
    }

    // MARK: The savings jar

    func testJarHoldsExactlyWhatIsSaved() {
        XCTAssertTrue(JarPhysics.sizes(0).isEmpty)
        XCTAssertEqual(JarPhysics.sizes(0.3).count, 12)
        XCTAssertEqual(JarPhysics.sizes(1).count, JarPhysics.count)
        XCTAssertEqual(JarPhysics.sizes(1.4).count, JarPhysics.count, "A goal that is passed fills the jar, no more")
        let whole: Double = JarPhysics.whole * JarPhysics.whole
        for share in [0.013, 0.31, 0.5, 0.777, 0.99] {
            let room: Double = JarPhysics.sizes(share).reduce(0) { $0 + $1 * $1 }
            XCTAssertEqual(room / (whole * Double(JarPhysics.count)), share, accuracy: 0.006, "\(share)")
        }
        XCTAssertEqual([0, 0.001, 0.5, 0.999, 1, 1.4].map(MiniJar.count), [0, 1, 12, 22, 23, 23], "Something is always seen, and all of it only when it is reached")
    }

    /// However the phone is held, the stars come to rest inside the glass and beside each other.
    func testStarsStayInTheJar() {
        func check(_ jar: JarPhysics, _ note: String) {
            XCTAssertTrue(jar.asleep, note + ": still moving")
            for (place, star) in jar.stars.enumerated() {
                XCTAssertTrue(star.x.isFinite && star.y.isFinite && star.turn.isFinite, note)
                XCTAssertGreaterThan(JarPhysics.depth(star.x, star.y), star.radius - 1, note + ": in the glass")
                for other in jar.stars.dropFirst(place + 1) {
                    let dx: Double = star.x - other.x, dy: Double = star.y - other.y
                    XCTAssertGreaterThan((dx * dx + dy * dy).squareRoot(), star.radius + other.radius - 1.5, note + ": in each other")
                }
            }
        }
        func rest(_ jar: inout JarPhysics) {
            for _ in 0..<960 where !jar.asleep { jar.step() }
        }
        for share in [0.03, 0.3, 0.62, 1] {
            var jar = JarPhysics()
            jar.pour(JarPhysics.sizes(share), every: 0.022)
            rest(&jar)
            check(jar, "poured \(share)")
            XCTAssertGreaterThan(jar.takeHardest(), 0.2, "They are felt as they land")
            XCTAssertEqual(jar.takeHardest(), 0)
            for (x, y) in [(0.8, 0.6), (-1, 0), (0, -1), (0, 1)] {
                jar.pull = CGPoint(x: x, y: y)
                jar.wake()
                rest(&jar)
                check(jar, "\(share) held at \(x), \(y)")
            }
            jar.toss()
            rest(&jar)
            check(jar, "\(share) tossed")
        }
    }

    func testMoneyTakenOutLeavesTheJar() {
        var jar = JarPhysics()
        jar.settle(0.5)
        XCTAssertEqual(jar.stars.count, 20)
        XCTAssertTrue(jar.asleep)
        jar.take(downTo: 0.26)
        for _ in 0..<960 where !jar.asleep { jar.step() }
        XCTAssertEqual(jar.stars.map(\.radius).sorted(), JarPhysics.sizes(0.26).sorted())
        jar.take(downTo: 0)
        for _ in 0..<960 where !jar.asleep { jar.step() }
        XCTAssertTrue(jar.stars.isEmpty)
    }

    /// The full jar shines when the last star is in it, so a large amount must not take long.
    func testManyStarsFallAsAShower() {
        XCTAssertEqual(JarPhysics.gap(1), 0.09, accuracy: 0.0001, "A few can be counted")
        XCTAssertEqual(JarPhysics.gap(40) * 40, 1.5, accuracy: 0.0001)
        var jar = JarPhysics()
        XCTAssertFalse(jar.pouring)
        jar.pour(JarPhysics.sizes(1), every: JarPhysics.gap(JarPhysics.count), after: 0.28)
        XCTAssertTrue(jar.pouring)
        for _ in 0..<Int(2.1 / JarPhysics.step) { jar.step() }
        XCTAssertFalse(jar.pouring, "All of them have landed, also one that lies in the neck")
        jar.take(downTo: 0.5)
        XCTAssertFalse(jar.pouring, "Leaving isn't coming")
    }

    /// Stars that meet in the neck hop there; none is thrown up past the moon that lets them go.
    func testNoStarLeavesTheShower() {
        for share in [0.6, 0.95, 1] {
            var jar = JarPhysics()
            let sizes: [Double] = JarPhysics.sizes(share)
            jar.pour(sizes, every: JarPhysics.gap(sizes.count))
            var highest: Double = JarPhysics.bottom
            for _ in 0..<Int(3 / JarPhysics.step) {
                jar.step()
                for star in jar.stars { highest = min(highest, star.y) }
            }
            XCTAssertGreaterThan(highest, 25, "\(share)")
            XCTAssertFalse(jar.pouring, "\(share)")
        }
    }

    func testJarOnATable() {
        // Lying flat, nothing pulls the stars along the screen: they stay where they last fell.
        let flat: CGPoint = JarPhysics.fall(CGPoint(x: 0.02, y: 0.01), before: CGPoint(x: -1, y: 0))
        XCTAssertEqual(flat.x, -0.3, accuracy: 0.001)
        XCTAssertEqual(flat.y, 0, accuracy: 0.001)
        XCTAssertEqual(JarPhysics.fall(.zero, before: .zero).y, 0.3, accuracy: 0.001)
        // Shaken hard, they are thrown about, but not through the glass.
        let shaken: CGPoint = JarPhysics.fall(CGPoint(x: 9, y: 0), before: .zero)
        XCTAssertEqual(shaken.x, 2.4, accuracy: 0.001)
    }

    func testSettlementSuggestsTheAccountUsedLast() throws {
        let start = Date(timeIntervalSince1970: 1_780_000_000)
        let lent = Expense(merchant: "Dinner", cents: 6_000, date: start.addingTimeInterval(86_400), shares: [Share(name: "Amy", cents: 3_000)])
        var ledger = Ledger(expenses: [lent])
        XCTAssertNil(FriendTools.settlementAccount(ledger, friend: "amy"), "No account, nothing to suggest")
        ledger.bankAccounts = [BankAccount(id: "a", name: "First", openingCents: 0, openingDate: start)]
        XCTAssertEqual(FriendTools.settlementAccount(ledger, friend: "amy"), "a", "The only account there is")
        ledger.bankAccounts.append(BankAccount(id: "b", name: "Second", openingCents: 0, openingDate: start))
        XCTAssertNil(FriendTools.settlementAccount(ledger, friend: "amy"), "Two accounts and no settlement yet: ask")
        let plan = try ledger.settlementPlan(friend: "amy", selected: Set(ledger.friendDebtItems.map(\.id)), payment: 1_000, date: start.addingTimeInterval(200_000))
        let settlement = try ledger.confirmManualSettlement(plan, id: "part", accountID: "b")
        XCTAssertEqual(FriendTools.settlementAccount(ledger, friend: "Amy "), "b")
        XCTAssertNil(FriendTools.settlementAccount(ledger, friend: "ben"), "Another friend's settlement says nothing about this one")
        try ledger.undoSettlement(id: settlement)
        XCTAssertNil(FriendTools.settlementAccount(ledger, friend: "amy"), "An undone settlement is not a habit")
    }

    func testFriendWordsSayWhoOwes() {
        XCTAssertNotEqual(FriendWords.owes(100), FriendWords.owes(-100))
        XCTAssertNotEqual(FriendWords.owes(0), FriendWords.owes(100))
    }

    func testYearDrawsOnlyMonthsThatSaySomething() {
        func days(_ months: Int...) -> [Int] { (1...12).map { months.contains($0) ? 3 : 0 } }
        XCTAssertEqual(HeatMonthRange.months(spentDays: days(11, 12), through: 12), 11...12)
        XCTAssertEqual(HeatMonthRange.months(spentDays: days(1, 6), through: 9), 1...9, "Up to the month that has begun, quiet or not")
        XCTAssertEqual(HeatMonthRange.months(spentDays: days(4), through: 2), 4...4, "An entry dated ahead still shows")
        XCTAssertEqual(HeatMonthRange.months(spentDays: days(), through: 3), 1...3)
        XCTAssertEqual(HeatMonthRange.months(spentDays: [], through: 0), 1...1)
    }

    func testTripClockCountsItsDays() throws {
        let calendar = Calendar.app
        // Kept with whatever time the pickers gave: only the days count.
        let start: Date = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 22, hour: 18)))
        let end: Date = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 26, hour: 1)))
        func clock(on day: Int) throws -> TripClock {
            let today: Date = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: 9)))
            return TripClock(start: start, end: end, today: today)
        }
        XCTAssertEqual(try clock(on: 24).days, 5)
        XCTAssertEqual(try clock(on: 20).phase, .ahead(inDays: 2))
        XCTAssertEqual(try clock(on: 20).daysLeft, 5)
        XCTAssertEqual(try clock(on: 22).phase, .underWay(day: 1))
        XCTAssertEqual(try clock(on: 26).phase, .underWay(day: 5))
        XCTAssertEqual(try clock(on: 26).daysLeft, 1)
        XCTAssertEqual(try clock(on: 27).phase, .over)
        XCTAssertEqual(try clock(on: 27).daysLeft, 0)
    }
    func testTripPagesAddUp() throws {
        let calendar = Calendar.app
        func day(_ number: Int, _ hour: Int = 12) throws -> Date { try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: number, hour: hour))) }
        let today: Date = try day(24)
        let now = TravelBook(id: "now", name: "Penang", start: try day(22), end: try day(26), budget: 120_000)
        let next = TravelBook(id: "next", name: "Ipoh", start: try day(28), end: try day(29))
        let later = TravelBook(id: "later", name: "Japan", start: try day(30), end: try day(31))
        let past = TravelBook(id: "past", name: "Melaka", start: try day(1), end: try day(3))
        let recent = TravelBook(id: "recent", name: "Kuantan", start: try day(10), end: try day(12))
        let all: [TravelBook] = [later, past, now, next, recent]
        XCTAssertEqual(TripShelf.now.trips(in: all, today: today).map(\.id), ["now"])
        XCTAssertEqual(TripShelf.ahead.trips(in: all, today: today).map(\.id), ["next", "later"], "The next one first")
        XCTAssertEqual(TripShelf.over.trips(in: all, today: today).map(\.id), ["recent", "past"], "The latest first")

        // A flight booked before the trip counts for its categories, not for its days.
        let entries: [Expense] = [
            Expense(id: "flight", merchant: "AirAsia", cents: 20_000, date: try day(2), category: "交通"),
            Expense(id: "food", merchant: "Tek Sen", cents: 9_000, date: try day(23), category: "餐饮", shares: [Share(id: "s", name: "Amy", cents: 3_000)]),
            Expense(id: "taxi", merchant: "Grab", cents: 1_000, date: try day(24, 23), category: "交通")]
        XCTAssertEqual(TripMath.parts(entries).map(\.id), ["交通", "餐饮"])
        XCTAssertEqual(TripMath.parts(entries).map(\.cents), [21_000, 6_000], "My part only")
        XCTAssertEqual(TripMath.days(entries, trip: now).map(\.cents), [0, 6_000, 1_000, 0, 0])
        XCTAssertTrue(TripMath.days([entries[1]], trip: now).isEmpty, "One day alone needs no bars")
        XCTAssertTrue(TripMath.covers(now, try day(26, 23)))
        XCTAssertFalse(TripMath.covers(now, try day(27, 0)))

        // Three days are left on the 24th, today included.
        let clock = TripClock(now, today: today)
        let line: String = TripMath.budgetLine(spent: 60_000, budget: 120_000, clock: clock)
        XCTAssertTrue(line.contains(money(60_000).unbrokenAmounts), line)
        XCTAssertTrue(line.contains(money(20_000).unbrokenAmounts), line)
        XCTAssertTrue(TripMath.budgetLine(spent: 125_000, budget: 120_000, clock: clock).contains(money(5_000).unbrokenAmounts))
        XCTAssertTrue(TripMath.budgetLine(spent: 0, budget: 120_000, clock: clock).hasSuffix(tr("每天约 \(money(40_000))", LocalizedPhrase("about \(money(40_000)) a day"), "kira-kira \(money(40_000)) sehari").unbrokenAmounts))

        let debts: [TripMath.Debt] = TripMath.debts([
            FriendDebtItem(expense: entries[1], shareID: "s", friend: "Amy", balance: 3_000),
            FriendDebtItem(expense: entries[0], shareID: "a", friend: "amy ", balance: 1_000),
            FriendDebtItem(expense: entries[2], shareID: nil, friend: "Ben", balance: -9_000),
            FriendDebtItem(expense: entries[2], shareID: "b", friend: "Cara", balance: 0)])
        XCTAssertEqual(debts.map(\.cents), [-9_000, 4_000], "One line a friend, the largest first; nothing for what is settled")
        XCTAssertEqual(debts.last?.count, 2)
    }
    @MainActor func testTheNextPaymentStaysOnTheTrip() throws {
        let calendar = Calendar.app
        func day(_ number: Int, _ hour: Int = 12) throws -> Date { try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: number, hour: hour))) }
        let trip = TravelBook(id: "trip", name: "Penang", start: try day(22), end: try day(26), budget: 50_000)
        var ledger = Ledger(expenses: [Expense(id: "a", merchant: "Tek Sen", cents: 8_000, date: try day(23), category: "餐饮", tripID: "trip")])
        ledger.trips = [trip]
        XCTAssertEqual(TripMath.continuing(ledger, on: try day(24)), "trip")
        XCTAssertNil(TripMath.continuing(ledger, on: try day(28)), "The trip is over")
        XCTAssertEqual(TripMath.entryDate(trip, today: try day(24)), try day(24))
        XCTAssertEqual(TripMath.entryDate(trip, today: try day(20)), try day(20), "Booked before leaving")
        XCTAssertEqual(TripMath.entryDate(trip, today: try day(28)), trip.end, "Remembered afterwards")
        XCTAssertNil(TripMath.continuing(ledger, on: try day(22)), "Nothing recorded yet at that time")
        // A payment that recorded itself was never asked about the trip.
        ledger.expenses.append(Expense(id: "auto", merchant: "Grab", cents: 1_200, date: try day(23, 18), category: "交通", source: "TNG eWallet"))
        XCTAssertEqual(TripMath.continuing(ledger, on: try day(24)), "trip")
        // Once a payment was kept out of it, the next one starts outside as well.
        ledger.expenses.append(Expense(id: "b", merchant: "Shopee", cents: 2_000, date: try day(24, 9), category: "购物"))
        XCTAssertNil(TripMath.continuing(ledger, on: try day(24)))
        XCTAssertTrue(SavedWords.afterPayment(ledger.expenses[0], ledger: ledger, hidden: false).hasSuffix(TripMath.leftWords(trip, spent: 8_000)))
        XCTAssertTrue(TripMath.leftWords(trip, spent: 8_000).contains(money(42_000)))
        XCTAssertTrue(TripMath.leftWords(trip, spent: 51_000).contains(money(1_000)))
        XCTAssertFalse(SavedWords.afterPayment(ledger.expenses[0], ledger: ledger, hidden: true).contains("RM"))
    }
    func testComparisonPutsTheBiggestChangeFirst() {
        let changes: [CategoryChange] = CategoryChange.list(["购物": 42_340, "餐饮": 26_220, "交通": 5_000], ["购物": 9_280, "账单": 40_000, "交通": 5_000, "娱乐": 0])
        XCTAssertEqual(changes.map(\.id), ["账单", "购物", "餐饮", "交通"])
        XCTAssertEqual(changes.map(\.difference), [-40_000, 33_060, 26_220, 0])
        XCTAssertTrue(CategoryChange.words(42_340, 9_280).hasSuffix("+356%"))
        XCTAssertTrue(CategoryChange.words(5_000, 10_000).hasPrefix("−"))
        XCTAssertFalse(CategoryChange.words(26_220, 0).contains("%"), "Nothing to compare with")
    }
    func testDayStripFollowsTheMonth() throws {
        let calendar = Calendar.app
        let month = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 2, day: 10, hour: 12)))
        func on(_ day: Int) throws -> Date { try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 2, day: day, hour: 12))) }
        let days = LedgerTimelineItem.grouped(expenses: [
            Expense(merchant: "A", cents: 500, date: try on(3)), Expense(merchant: "B", cents: 700, date: try on(3)),
            Expense(merchant: "C", cents: 900, date: try on(28))], transfers: [])
        let amounts = LedgerDayStripPlan.amounts(days, month: month)
        XCTAssertEqual(amounts.count, 28)
        XCTAssertEqual(amounts[2], 1_200)
        XCTAssertEqual(amounts[27], 900)
        XCTAssertEqual(amounts.reduce(0, +), 2_100, "The bars add up to the month")
        XCTAssertEqual(LedgerDayStripPlan.nearest(5, among: [28, 3]), 3)
        XCTAssertEqual(LedgerDayStripPlan.nearest(4, among: [5, 3]), 5, "Equally near: the later day")
        XCTAssertNil(LedgerDayStripPlan.nearest(4, among: []))
    }

    func testIncomeSuggestionsKeepTheNewestOfEachPayer() {
        let day: TimeInterval = 86_400
        let start = Date(timeIntervalSince1970: 1_790_000_000)
        func income(_ id: String, _ source: String, _ days: Double, _ kind: IncomeKind = .salary) -> IncomeEntry {
            IncomeEntry(id: id, source: source, cents: 1_000, date: start.addingTimeInterval(days * day), kind: kind)
        }
        var ledger = Ledger()
        XCTAssertTrue(IncomeSuggestions.recent(ledger).isEmpty)
        ledger.incomes = [income("1", "Acme", 1), income("2", "acme ", 30, .bonus), income("3", "Maybank", 40, .interest),
                          income("4", "Shop", 20, .partTime), income("5", "Aunt", 10, .allowance), income("6", "Old", 0)]
        XCTAssertEqual(IncomeSuggestions.recent(ledger).map(\.id), ["2", "4", "5"], "One per payer, newest first; bank interest has no payer")
    }

    @MainActor func testChallengeLimitsSayWhatIsLeft() {
        XCTAssertEqual(ChallengesView.share(1, of: 4), 0.25)
        XCTAssertEqual(ChallengesView.share(9, of: 4), 1, "Past the limit the meter is full")
        XCTAssertEqual(ChallengesView.share(0, of: 0), 0)
        XCTAssertEqual(ChallengesView.share(1, of: 0), 1, "A limit of nothing is used up by anything")
        XCTAssertTrue(ChallengesView.capText(4_000, cap: 10_000).contains(money(6_000)))
        XCTAssertTrue(ChallengesView.capText(12_500, cap: 10_000).contains(money(2_500)))
        XCTAssertNotEqual(ChallengesView.capText(0, cap: 1_000), ChallengesView.capText(2_000, cap: 1_000))
    }

    func testPagesWriteRinggitOneWay() {
        XCTAssertEqual(Currency.shown(12_900, "MYR"), money(12_900))
        XCTAssertEqual(Currency.shown(123_456, "USD"), Currency.display(123_456, "USD"))
        XCTAssertEqual(Currency.shown(1_200, "JPY"), "JPY 1,200")
    }

    func testSplitOffersTheFriendsSplitWithMost() {
        var ledger = Ledger()
        XCTAssertTrue(SplitFriends.offered(ledger, taken: []).isEmpty)
        let day = Date(timeIntervalSince1970: 1_790_000_000)
        ledger.expenses = [
            Expense(merchant: "A", cents: 900, date: day, shares: [Share(name: "Amy", cents: 300), Share(name: "Ben", cents: 300)]),
            Expense(merchant: "B", cents: 900, date: day, shares: [Share(name: "ben ", cents: 300)]),
            Expense(merchant: "C", cents: 900, date: day, shares: [Share(name: "Chong", cents: 300)], paidByFriend: "Chong")]
        XCTAssertEqual(SplitFriends.offered(ledger, taken: []).map { friendKey($0) }, ["ben", "chong", "amy"])
        XCTAssertEqual(SplitFriends.offered(ledger, taken: ["Ben", ""]).map { friendKey($0) }, ["chong", "amy"], "Nobody is offered twice")
        XCTAssertEqual(SplitFriends.offered(ledger, taken: [], limit: 1).count, 1)
    }

    // MARK: Accounts and transfers

    private func accounts(_ start: Date) -> [BankAccount] {
        [BankAccount(id: "wallet", name: "TNG eWallet", openingCents: 0, openingDate: start, institution: MalaysianBanks.walletsAndPayments[0]),
         BankAccount(id: "bank", name: "Maybank", openingCents: 100_000, openingDate: start, institution: "Maybank"),
         BankAccount(id: "savings", name: "GXBank", openingCents: 0, openingDate: start, institution: "GXBank")]
    }

    func testAccountCardsStandFromTheLargestBalanceToTheSmallest() {
        let start = Date(timeIntervalSince1970: 1_790_000_000)
        var ledger = Ledger()
        ledger.bankAccounts = accounts(start) + [BankAccount(id: "card", name: "Credit card", openingCents: -20_000, openingDate: start)]
        func order() -> [String] {
            var summaries: [String: AccountSummary] = [:]
            for account in ledger.bankAccounts { summaries[account.id] = ledger.accountSummary(account) }
            return AccountOrder.largestFirst(ledger.bankAccounts, summaries).map(\.id)
        }
        XCTAssertEqual(order(), ["bank", "wallet", "savings", "card"], "Equal balances keep their saved order, debt comes last")
        // The balance now counts, not the opening one.
        ledger.bankTransfers = [BankTransfer(fromAccountID: "bank", toAccountID: "savings", cents: 70_000, date: start.addingTimeInterval(60))]
        XCTAssertEqual(order(), ["savings", "bank", "wallet", "card"])
        XCTAssertEqual(ledger.bankAccounts.map(\.id), ["wallet", "bank", "savings", "card"], "What is saved stays as it was")
        XCTAssertTrue(AccountOrder.largestFirst([], [:]).isEmpty)
    }
    /// Small words need 4.5 to 1 against what they stand on, in both looks.
    func testSmallWordsAreDarkEnoughToRead() {
        func parts(_ color: UIColor) -> (red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat) {
            var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
            color.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
            return (red, green, blue, alpha)
        }
        func light(_ values: [CGFloat]) -> CGFloat {
            let linear: [CGFloat] = values.map { $0 <= 0.03928 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
            return 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2]
        }
        for style in [UIUserInterfaceStyle.light, .dark] {
            let traits = UITraitCollection(userInterfaceStyle: style)
            let ink = parts(UIColor(IslandTheme.quiet).resolvedColor(with: traits))
            for ground in [UIColor.systemGroupedBackground, UIColor.secondarySystemGroupedBackground] {
                let under = parts(ground.resolvedColor(with: traits))
                let seen: [CGFloat] = [(ink.red, under.red), (ink.green, under.green), (ink.blue, under.blue)].map { $0.0 * ink.alpha + $0.1 * (1 - ink.alpha) }
                let one: CGFloat = light(seen) + 0.05
                let other: CGFloat = light([under.red, under.green, under.blue]) + 0.05
                XCTAssertGreaterThan(max(one, other) / min(one, other), 4.5, style == .dark ? "dark" : "light")
            }
        }
    }
    func testAQuestionIsAskedOnlyOnItsOwnRow() {
        struct Row: Identifiable { let id: String }
        var asked: Row? = Row(id: "a")
        let binding = Binding<Row?>(get: { asked }, set: { asked = $0 })
        XCTAssertTrue(binding.asks(about: "a").wrappedValue)
        XCTAssertFalse(binding.asks(about: "b").wrappedValue)
        // Another row going away must not close the question of this one.
        binding.asks(about: "b").wrappedValue = false
        XCTAssertEqual(asked?.id, "a")
        binding.asks(about: "a").wrappedValue = false
        XCTAssertNil(asked)
    }
    func testAMonthThatDoubledIsComparedByItsAmount() {
        XCTAssertTrue(MonthComparison.words(spent: 140_140, previous: 10_190).contains(money(129_950)))
        XCTAssertFalse(MonthComparison.words(spent: 140_140, previous: 10_190).contains("%"))
        XCTAssertTrue(MonthComparison.words(spent: 20_000, previous: 10_000).contains("100%"))
        XCTAssertTrue(MonthComparison.words(spent: 7_500, previous: 10_000).contains("25%"))
    }
    func testAccountCardsStayPutWhileAStarFlies() {
        let start = Date(timeIntervalSince1970: 1_790_000_000)
        let sorted: [BankAccount] = accounts(start)
        XCTAssertEqual(AccountOrder.keeping(["bank", "savings", "wallet"], sorted).map(\.id), ["bank", "savings", "wallet"])
        XCTAssertEqual(AccountOrder.keeping(["savings", "gone"], sorted).map(\.id), ["savings", "wallet", "bank"], "A new one follows, a deleted one is gone")
        XCTAssertEqual(AccountOrder.keeping([], sorted).map(\.id), ["wallet", "bank", "savings"])
    }

    func testLatestMovementsShowATransferOnceFromTheSideItLeft() {
        let start = Date(timeIntervalSince1970: 1_790_000_000)
        var ledger = Ledger()
        XCTAssertTrue(LatestMovement.of(ledger).isEmpty)
        ledger.bankAccounts = accounts(start)
        ledger.bankTransfers = [BankTransfer(id: "t", fromAccountID: "bank", toAccountID: "wallet", cents: 5_000, date: start.addingTimeInterval(7_200))]
        ledger.expenses = [Expense(bankAccountID: "wallet", id: "e", merchant: "Shop", cents: 900, date: start.addingTimeInterval(3_600)),
                           Expense(id: "cash", merchant: "No account", cents: 100, date: start.addingTimeInterval(9_000))]
        let latest = LatestMovement.of(ledger)
        XCTAssertEqual(latest.map(\.id), [.transfer("t"), .expense("e")])
        XCTAssertEqual(latest.first?.entry.cents, -5_000)
        XCTAssertEqual(latest.first?.account, "Maybank")
        XCTAssertEqual(LatestMovement.of(ledger, limit: 1).count, 1)
    }

    func testATransferStartsWithTheLastWayMoneyWent() {
        let start = Date(timeIntervalSince1970: 1_790_000_000)
        var ledger = Ledger()
        XCTAssertEqual(TransferDefaults.route(ledger).from, "")
        ledger.bankAccounts = accounts(start)
        XCTAssertEqual(TransferDefaults.route(ledger).from, "bank", "A wallet is filled from a bank")
        XCTAssertEqual(TransferDefaults.route(ledger).to, "wallet")
        XCTAssertEqual(TransferDefaults.route(ledger, from: "savings").from, "savings")
        ledger.bankTransfers = [BankTransfer(fromAccountID: "bank", toAccountID: "savings", cents: 30_000, date: start.addingTimeInterval(60)),
                                BankTransfer(fromAccountID: "bank", toAccountID: "wallet", cents: 3_000, date: start.addingTimeInterval(120))]
        XCTAssertEqual(TransferDefaults.route(ledger).to, "wallet")
        XCTAssertEqual(TransferDefaults.route(ledger, from: "savings").to, "savings")
        XCTAssertEqual(TransferDefaults.amounts(ledger, from: "bank", to: "wallet"), [3_000, 5_000, 10_000, 20_000])
        XCTAssertEqual(TransferDefaults.amounts(ledger, from: "wallet", to: "bank"), [5_000, 10_000, 20_000, 50_000])
    }

    func testChartDatesKeepTheFirstAndTheLast() {
        let start = Date(timeIntervalSince1970: 1_790_000_000)
        let days: [Date] = (0..<30).map { start.addingTimeInterval(Double($0) * 86_400) }
        let ticks = DayAxisMarks.spread(days, count: 4)
        XCTAssertEqual(ticks.count, 4)
        XCTAssertEqual(ticks.first, days.first)
        XCTAssertEqual(ticks.last, days.last)
        XCTAssertEqual(DayAxisMarks.spread(Array(days.prefix(3)), count: 4), Array(days.prefix(3)))
        XCTAssertTrue(DayAxisMarks.spread([], count: 4).isEmpty)
    }

    func testStocksShowTheirChineseNameOnlyInChinese() {
        XCTAssertEqual(ObservedStock.title("NVIDIA · 英伟达", chinese: false), "NVIDIA")
        XCTAssertEqual(ObservedStock.title("NVIDIA · 英伟达", chinese: true), "NVIDIA · 英伟达")
        XCTAssertEqual(ObservedStock.title("Genting · Berhad", chinese: false), "Genting · Berhad")
    }

    // MARK: What a notice was

    func testEveryAnswerAboutANoticeCanBeReached() {
        for kind in ["payment", "transfer", "unknown"] {
            for duplicate in [false, true] {
                let choices = NoticePurposeGrid.choices(kind: kind, possibleDuplicate: duplicate)
                let all: [String] = choices.usual + choices.others
                XCTAssertEqual(Set(all).count, all.count, kind)
                XCTAssertEqual(all.contains("duplicate"), duplicate, kind)
                XCTAssertTrue(Set(["income", "allowance", "ownTransfer", "refund", "reimbursement", "ignore"]).isSubset(of: all), kind)
                XCTAssertTrue(Set(["expense", "loan", "paidFor", "split", "passOn", "cashOut"]).isSubset(of: all), kind)
                XCTAssertEqual(all.contains("settlement"), kind != "unknown", kind)
                XCTAssertEqual(all.contains("friendRefund"), ["payment", "transfer"].contains(kind), kind)
                XCTAssertEqual(Set(all.map { PurposeAnswer.answer($0, incoming: false).title }).count, all.count, "No two tiles read the same")
                for id in ["held", "several", "cash"] { XCTAssertEqual(all.contains(id), kind == "unknown", kind + " " + id) }
                let symbols: [String] = all.map { PurposeAnswer.answer($0, incoming: false).symbol }
                XCTAssertTrue(symbols.allSatisfy { UIImage(systemName: $0) != nil }, "Every symbol exists: \(symbols)")
            }
        }
        // Money that came in has a page of its own, with every answer on it once.
        for duplicate in [false, true] {
            let all: [String] = IncomingPurposeGrid.choices(possibleDuplicate: duplicate)
            XCTAssertEqual(Set(all).count, all.count)
            XCTAssertEqual(all.contains("duplicate"), duplicate)
            XCTAssertTrue(Set(["repayment", "income", "allowance", "reimbursement", "refund", "held", "several", "cash", "ownTransfer", "ignored"]).isSubset(of: all))
            XCTAssertEqual(Set(all.map { PurposeAnswer.answer($0, incoming: true).title }).count, all.count, "No two tiles read the same")
            XCTAssertTrue(all.allSatisfy { UIImage(systemName: PurposeAnswer.answer($0, incoming: true).symbol) != nil })
        }
    }

    func testARecordedPaymentOffersEachOtherUseOnce() {
        var notice = TNGNotice(id: "n", body: "", title: "", date: Date(), usesReceivedDate: false, kind: "payment", status: "recorded", cents: 1_000, party: "Shop")
        notice.expenseID = "e"
        XCTAssertEqual(NoticeOtherUses.answers(notice, isLoan: false), ["ownTransfer", "paidFor", "loan", "settlement", "friendRefund"])
        XCTAssertEqual(NoticeOtherUses.answers(notice, isLoan: true), ["ownTransfer", "settlement", "friendRefund"])
        notice.status = "pending"
        XCTAssertTrue(NoticeOtherUses.answers(notice, isLoan: false).isEmpty, "A notice still waiting has its answers in the grid")
    }

    func testARefundOffersTheSameShopAndAmountFirst() {
        let day = Date(timeIntervalSince1970: 1_790_000_000)
        let entries = [Expense(id: "other", merchant: "Grab", cents: 2_590, date: day.addingTimeInterval(300)),
                       Expense(id: "shop", merchant: "Shopee", cents: 9_900, date: day.addingTimeInterval(200)),
                       Expense(id: "both", merchant: "Shopee", cents: 2_590, date: day),
                       Expense(id: "neither", merchant: "KFC", cents: 4_000, date: day.addingTimeInterval(400))]
        XCTAssertEqual(LinkedEntryRows.ranked(entries, party: "SHOPEE Sdn Bhd", cents: 2_590).map(\.id), ["both", "shop", "other", "neither"])
        XCTAssertEqual(LinkedEntryRows.likeness(entries[2], party: "shopee", cents: 2_590), 3)
        XCTAssertEqual(LinkedEntryRows.likeness(entries[2], party: "", cents: 1), 0, "No name matches no shop")
    }

    func testARepaymentTicksTheDebtsItCovers() {
        let day = Date(timeIntervalSince1970: 1_790_000_000)
        func lunch(_ id: String, _ days: Double, _ cents: Int) -> Expense {
            Expense(id: id, merchant: id, cents: cents * 2, date: day.addingTimeInterval(days * 86_400), shares: [Share(name: "Amy", cents: cents)])
        }
        var ledger = Ledger()
        ledger.expenses = [lunch("new", 3, 3_000), lunch("old", 1, 1_000), lunch("mid", 2, 2_000)]
        let now = day.addingTimeInterval(5 * 86_400), amy = friendKey("Amy")
        XCTAssertEqual(ledger.suggestedRepaymentDebts(friend: amy, cents: 2_000, date: now), ["mid"], "Exactly this one")
        XCTAssertEqual(ledger.suggestedRepaymentDebts(friend: amy, cents: 2_500, date: now), ["old", "mid"], "The oldest first until it is used up")
        XCTAssertEqual(ledger.suggestedRepaymentDebts(friend: amy, cents: 6_000, date: now), ["old", "mid", "new"])
        XCTAssertTrue(ledger.suggestedRepaymentDebts(friend: amy, cents: 0, date: now).isEmpty)
        XCTAssertTrue(ledger.suggestedRepaymentDebts(friend: friendKey("Ben"), cents: 2_000, date: now).isEmpty)
    }

    func testAClearRepaymentIsSavedFromOnePageLikeFromThree() throws {
        let day = Date(timeIntervalSince1970: 1_790_000_000)
        func lunch(_ id: String, _ days: Double, _ cents: Int, _ friend: String = "Amy") -> Expense {
            Expense(id: id, merchant: id, cents: cents * 2, date: day.addingTimeInterval(days * 86_400), shares: [Share(name: friend, cents: cents)])
        }
        let account = BankAccount(name: "Maybank", openingCents: 10_000, openingDate: day.addingTimeInterval(-86_400))
        var ledger = Ledger()
        ledger.bankAccounts = [account]
        ledger.expenses = [lunch("old", 1, 1_000), lunch("mid", 2, 2_000), lunch("ben", 2, 1_500, "Ben")]
        ledger.expenses.append(Expense(id: "ben paid", merchant: "KFC", cents: 800, date: day.addingTimeInterval(3 * 86_400), shares: [Share(name: "Ben", cents: 400)], paidByFriend: "Ben"))
        ledger = try ledger.validated()
        let now = day.addingTimeInterval(5 * 86_400), amy = friendKey("Amy")
        XCTAssertEqual(ledger.clearRepayment(friend: "Amy", cents: 3_000, date: now).map(\.applied), [1_000, 2_000])
        XCTAssertEqual(ledger.clearRepayment(friend: "amy ", cents: 1_500, date: now).map(\.applied), [1_000, 500], "Part of the second stays open")
        XCTAssertEqual(ledger.clearRepayment(friend: "Amy", cents: 2_000, date: now).map(\.expense.id), ["mid"], "Exactly this one")
        XCTAssertTrue(ledger.clearRepayment(friend: "Amy", cents: 3_001, date: now).isEmpty, "More than Amy owes: a question for the next page")
        XCTAssertTrue(ledger.clearRepayment(friend: "Ben", cents: 1_500, date: now).isEmpty, "Ben and I owe each other: it may be the difference")
        XCTAssertTrue(ledger.clearRepayment(friend: "Cara", cents: 500, date: now).isEmpty)
        XCTAssertTrue(ledger.clearRepayment(friend: "Amy", cents: 0, date: now).isEmpty)
        // One write from the form and the pages after it leave the same debts and the same balance.
        let lines = ledger.clearRepayment(friend: "Amy", cents: 1_500, date: now)
        let before: Int = ledger.bankBalance(account)
        let id = try ledger.addManualReceipt(id: "paid", sender: "Amy", cents: 1_500, date: now, accountID: account.id)
        XCTAssertEqual(ledger.clearRepayment(friend: "Amy", cents: 1_500, date: now), lines, "The money waiting for review changes no debt")
        try ledger.resolveTNGIncoming(id: id, purpose: "repayment", friend: amy, date: now, selectedExpenseIDs: Set(lines.map { $0.expense.id }))
        XCTAssertEqual(ledger.friendDebtItems.filter { friendKey($0.friend) == amy }.map(\.balance), [0, 1_500])
        XCTAssertEqual(ledger.tngNotices.first { $0.id == id }?.status, "repayment")
        XCTAssertEqual(ledger.bankBalance(account) - before, 1_500)
    }

    func testAQuickEntryIsCalledByItsCategoryAndCountsForNoShop() throws {
        let day = Date(timeIntervalSince1970: 1_790_000_000)
        let quick = Expense(merchant: " ", cents: 1_190, date: day, category: "餐饮")
        XCTAssertEqual(quick.displayName, categoryLabel("餐饮"))
        XCTAssertFalse(quick.isNamed)
        XCTAssertEqual(quick.merchantKey, "", "No shop, so never a subscription")
        XCTAssertNotEqual(quick.shopName, quick.displayName)
        let other = Expense(merchant: "", cents: 500, date: day, category: "其他")
        XCTAssertEqual(other.displayName, tr("消费", "Expense", "Belanja"))
        XCTAssertEqual(other.merchantKey, quick.merchantKey)
        let described = Expense(merchant: "", entryDescription: "Gift for Ben", cents: 500, date: day, category: "其他")
        XCTAssertTrue(described.isNamed)
        XCTAssertEqual(described.shopName, "Gift for Ben")
        XCTAssertEqual(described.merchantKey, "gift for ben")
        // In a category's list of shops they stand together under one name.
        let slices = MerchantSlice.split([quick, Expense(merchant: "KFC", cents: 900, date: day, category: "餐饮"), Expense(merchant: "", cents: 300, date: day, category: "餐饮")], category: "餐饮")
        XCTAssertEqual(slices.map(\.name), [quick.shopName, "KFC"])
        XCTAssertEqual(slices.map(\.cents), [1_490, 900])
    }

    func testAPartPaymentLeavesOpenWhatThePageSays() throws {
        let day = Date(timeIntervalSince1970: 1_790_000_000)
        var ledger = Ledger()
        ledger.expenses = [
            Expense(id: "a", merchant: "A", cents: 2_000, date: day, shares: [Share(name: "Amy", cents: 1_000)]),
            Expense(id: "b", merchant: "B", cents: 4_000, date: day.addingTimeInterval(86_400), shares: [Share(name: "Amy", cents: 2_000)]),
            Expense(id: "c", merchant: "C", cents: 1_200, date: day.addingTimeInterval(2 * 86_400), shares: [Share(name: "Amy", cents: 600)], paidByFriend: "Amy")]
        ledger = try ledger.validated()
        let items: [FriendDebtItem] = ledger.friendDebtItems.filter { $0.balance != 0 }
        XCTAssertEqual(items.map(\.balance).sorted(), [-600, 1_000, 2_000], "I owe 6.00 for what Amy paid")
        let now = day.addingTimeInterval(5 * 86_400)
        for payment in [0, 1, 900, 1_500, 2_400] {
            let plan = try ledger.settlementPlan(friend: "amy", selected: Set(items.map(\.id)), payment: payment, date: now)
            XCTAssertEqual(Ledger.settlementLines(items, payment: payment), plan.lines, "The page shows what will be saved")
            let left: Int = plan.lines.reduce(0) { $0 + $1.before - $1.applied }
            XCTAssertEqual(left, 2_400 - payment)
        }
    }

    @MainActor func testEveryKindOfEntryHasOneTileOfItsOwn() {
        let shown: [String] = EntryKindSheet.kinds.flatMap { $0 }
        XCTAssertEqual(Set(shown).count, shown.count, "No kind twice")
        let known: Set<String> = Set(EntryPurpose.allCases.map(\.rawValue)).union(EntryPurpose.receiptTypes).union(["friendPaid"])
        XCTAssertEqual(Set(shown), known, "Every kind the add screen has a form for")
        XCTAssertEqual(Set(shown.map { EntryKindButton.title($0) }).count, shown.count, "Names that can be told apart")
        for group in EntryKindSheet.kinds {
            let looks: [String] = group.map { EntryKindButton.look($0).symbol }
            XCTAssertEqual(Set(looks).count, looks.count, "Symbols beside each other differ: \(looks)")
            XCTAssertTrue(looks.allSatisfy { UIImage(systemName: $0) != nil }, "Every symbol exists: \(looks)")
        }
    }

    /// A long press on the app's icon: each shortcut waits like a tapped notification, until the app is ready to open it.
    func testIconShortcutsWaitUntilTheAppIsReady() {
        let key = "pendingNotificationDestination"
        let before = UserDefaults.standard.object(forKey: key)
        defer { UserDefaults.standard.set(before, forKey: key) }
        let items: [UIApplicationShortcutItem] = IconShortcut.items
        XCTAssertEqual(items.count, 4, "iOS shows four")
        XCTAssertEqual(Set(items.map(\.localizedTitle)).count, 4)
        var kinds: [String] = []
        for item in items {
            UserDefaults.standard.removeObject(forKey: key)
            XCTAssertTrue(IconShortcut.open(item))
            kinds.append(UserDefaults.standard.dictionary(forKey: key)?["kind"] as? String ?? "none")
        }
        XCTAssertEqual(kinds, ["add", "income", "transfer", "scan"])
        UserDefaults.standard.removeObject(forKey: key)
        XCTAssertFalse(IconShortcut.open(UIApplicationShortcutItem(type: "com.example.other", localizedTitle: "Other")))
        XCTAssertNil(UserDefaults.standard.object(forKey: key))
        // Right after an update nobody listens yet: What's new then says what to do first.
        let heard: Bool = IconShortcut.listening
        defer { IconShortcut.listening = heard }
        func line() -> String { WhatsNew.latest.first { $0.symbol == "hand.tap.fill" }?.detail ?? "" }
        IconShortcut.listening = true
        let usual: String = line()
        IconShortcut.listening = false
        XCTAssertFalse(usual.isEmpty)
        XCTAssertTrue(line().hasPrefix(usual))
        XCTAssertGreaterThan(line().count, usual.count)
    }

    /// A bank without its mark looks like a stranger among the others.
    @MainActor func testEveryWalletWearsItsOwnMark() throws {
        for name in MalaysianBanks.walletsAndPayments + MalaysianBanks.digital {
            let logo: String = try XCTUnwrap(BankIdentity.named(name).logo, name)
            XCTAssertNotNil(UIImage(named: logo), name)
        }
    }

    @MainActor func testBankTilesAreBanksTheListKnows() {
        let listed = Set(MalaysianBanks.conventional + MalaysianBanks.digital + MalaysianBanks.walletsAndPayments)
        XCTAssertTrue(BankTileGrid.common.allSatisfy { listed.contains($0) }, "A tile chooses the same name as the list below it")
    }
}
