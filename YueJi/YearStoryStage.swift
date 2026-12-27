import SwiftUI

/// The story of a year or a month as one journey of the app's own moon through the night: what each scene shows and says at a moment,
/// where the moon is, and how the view travels from one scene to the next. Everything follows from the scene and its
/// clock, so the story can be held anywhere, goes on from there, and any moment of it can be looked at in a test.

// MARK: - Moments

/// Where the moon is: the middle of its face on the page, the width of its box and how far it leans, in degrees.
struct StorySeat: Equatable {
    var x: Double
    var y: Double
    var size: Double
    var tilt: Double = 0

    func moved(to end: StorySeat, _ part: Double) -> StorySeat {
        StorySeat(x: StoryEase.mix(x, end.x, part), y: StoryEase.mix(y, end.y, part), size: StoryEase.mix(size, end.size, part), tilt: StoryEase.mix(tilt, end.tilt, part))
    }
}

/// The scene the view is coming from: how far its clock had gone and where the moon was.
struct StoryLeaving: Equatable {
    let card: MoonStory.Card
    let time: Double
    let seat: StorySeat
    let forward: Bool
}

struct StoryMoment: Equatable {
    let card: MoonStory.Card
    let time: Double
    var before: StoryLeaving?
    /// Seconds since the story began, for what goes on through all of it.
    var whole: Double = 0
    /// With Reduce Motion a scene stands finished and the next one fades in over it.
    var still = false

    static let travel: Double = 0.95
    /// How far the view has come from the scene before, 0–1.
    var come: Double {
        guard before != nil else { return 1 }
        return still ? StoryEase.part(time, 0, 0.35) : StoryEase.both(StoryEase.part(time, 0, Self.travel))
    }
}

/// Which scene is on and for how long. It can be held, and goes on where it stopped.
struct StoryClock: Equatable {
    private var began = Date()
    private var heldAt: Double?
    /// The time of all scenes before this one.
    private var earlier: Double = 0
    var held: Bool { heldAt != nil }
    func time(_ now: Date) -> Double { heldAt ?? max(0, now.timeIntervalSince(began)) }
    func whole(_ now: Date) -> Double { earlier + time(now) }
    /// The next scene begins.
    mutating func restart(_ now: Date = Date()) {
        earlier += time(now)
        began = now
        heldAt = nil
    }
    mutating func hold(_ now: Date = Date()) {
        if heldAt == nil { heldAt = time(now) }
    }
    /// Stands still at a moment.
    mutating func stand(at time: Double) { heldAt = time }
    mutating func go(_ now: Date = Date()) {
        guard let heldAt else { return }
        began = now.addingTimeInterval(-heldAt)
        self.heldAt = nil
    }
}

/// Something that happens at one moment of a scene.
struct StoryBeat: Equatable {
    enum Cue: Equatable {
        case mood(MoonMood), look(CGPoint), hop(Double)
        /// Its star is back from writing.
        case star
        case touch(Feel), sound(FeedbackSounds.Cue)
        /// The buttons at the end.
        case ends
        case next
    }
    let at: Double
    let cue: Cue
}

/// What a scene says.
struct StoryText: Equatable {
    enum Count { case money, calm, written }
    let caption: String
    /// As it reads at the end.
    let headline: String?
    let details: [String]
    /// It counts up to its headline.
    var counts: Count?
    /// When each line comes in: the caption, the headline, then the details.
    let times: [Double]
    /// How wide its headline is at its full size, for one that counts.
    var wide: Double = 0
    /// For VoiceOver, which would read the dots of a hidden amount one by one.
    var spoken: String {
        ([caption] + [headline].compactMap { $0 } + details).joined(separator: ". ")
            .replacingOccurrences(of: DashboardView.maskedAmount, with: tr("金额已隐藏", "amount hidden", "amaun disembunyikan"))
    }
}

// MARK: - The stage

/// All that the story is told with, worked out once.
struct StoryStage {
    let story: MoonStory
    let cards: [MoonStory.Card]
    let town: StoryTown
    /// What the star draws at the beginning: the year, or a month's days around the moon.
    let trail: any StarTrail
    let planets: [StoryPlanet]
    let texts: [MoonStory.Card: StoryText]
    /// The festival a month is known for: its snow or its lanterns are in the sky of the whole story.
    let festival: Festival?

    init(story: MoonStory, ledger: Ledger, hidden: Bool, festive: Bool = Festival.themed) {
        self.story = story
        cards = story.cards
        let calendar: Calendar = Self.calendar
        let lastSpent: Int = (story.spent.lastIndex { $0 > 0 } ?? 0) + 1
        let town: StoryTown
        if let month = story.month {
            trail = DayRing(days: story.written, today: story.today, full: story.full)
            town = StoryTown(days: story.spent, through: max(story.last, lastSpent))
            festival = festive ? Festival.of(month: month, year: story.year) : nil
        } else {
            trail = WrittenYear(story.year)
            town = StoryTown(months: story.spent, through: max(story.last, lastSpent), names: calendar.shortStandaloneMonthSymbols, letters: calendar.veryShortStandaloneMonthSymbols)
            festival = nil
        }
        self.town = town
        let whole = Double(max(1, story.total))
        planets = story.categories.map { item in
            StoryPlanet(tone: StoryTone(ledger.categoryTint(item.category)), symbol: ledger.categorySymbol(item.category), share: Double(item.cents) / whole)
        }
        var texts: [MoonStory.Card: StoryText] = [:]
        for card in story.cards {
            var text: StoryText = Self.text(card, story: story, town: town, hidden: hidden)
            if text.counts != nil, let headline = text.headline { text.wide = Self.wide(headline) }
            texts[card] = text
        }
        self.texts = texts
    }
    /// The month's name, with the year where that isn't clear.
    static func name(of story: MoonStory) -> String {
        guard let month = story.month, let first = calendar.date(from: DateComponents(year: story.year, month: month, day: 1)) else { return String(story.year) }
        return first.appFormatted(Date.FormatStyle().month(.wide))
    }
    /// What the bar above the scenes says.
    var title: String {
        guard let month = story.month, let first = Self.calendar.date(from: DateComponents(year: story.year, month: month, day: 1)) else { return String(story.year) }
        return first.appFormatted(Date.FormatStyle().month(.wide).year())
    }
    /// The width of a headline in points, as `StoryWords` sets it.
    private static func wide(_ headline: String) -> Double {
        let plain = UIFont.monospacedDigitSystemFont(ofSize: 46, weight: .bold)
        let font: UIFont = plain.fontDescriptor.withDesign(.rounded).map { UIFont(descriptor: $0, size: 46) } ?? plain
        return Double((headline as NSString).size(withAttributes: [.font: font]).width) + 4
    }
    private static var calendar: Calendar {
        var calendar = InsightCalendar.make()
        calendar.locale = Locale(identifier: AppLanguage.localeID)
        return calendar
    }

    // MARK: Time

    /// How long a scene stays, unless someone moves on first. The last one stays.
    func length(_ card: MoonStory.Card) -> Double {
        switch card {
        case .opening: return 6.6
        case .total: return town.done + 3
        case .busiest: return 4.8
        case .category: return 6.6
        case .place, .biggest: return 5.9
        case .calm: return 6.2
        case .stars: return 6.6
        case .closing: return 3
        }
    }
    /// The moment at which a scene is complete, for when nothing moves.
    func rest(_ card: MoonStory.Card) -> Double {
        switch card {
        case .opening: return 6
        case .total: return town.done + 1.6
        case .busiest: return 4
        case .category, .place, .biggest: return 5
        case .calm: return 3.6
        case .stars: return 4.6
        case .closing: return 2.2
        }
    }
    /// How long each scene stays with Reduce Motion.
    static let stillLength: Double = 5

    /// What happens in a scene, in order.
    func beats(_ card: MoonStory.Card, still: Bool) -> [StoryBeat] {
        guard !still else {
            var beats: [StoryBeat] = [StoryBeat(at: 0, cue: .mood(settled(card)))]
            beats.append(card == .closing ? StoryBeat(at: 0, cue: .ends) : StoryBeat(at: Self.stillLength, cue: .next))
            return beats
        }
        var beats: [StoryBeat] = moments(card)
        if card != .closing { beats.append(StoryBeat(at: length(card), cue: .next)) }
        return beats.enumerated().sorted { $0.element.at < $1.element.at || ($0.element.at == $1.element.at && $0.offset < $1.offset) }.map(\.element)
    }
    private func settled(_ card: MoonStory.Card) -> MoonMood {
        switch card {
        case .calm: return .sleepy
        case .busiest, .stars: return .proud
        case .closing: return .cheer
        default: return .happy
        }
    }
    private func moments(_ card: MoonStory.Card) -> [StoryBeat] {
        func beat(_ at: Double, _ cue: StoryBeat.Cue) -> StoryBeat { StoryBeat(at: at, cue: cue) }
        let ahead: StoryBeat.Cue = .look(.zero)
        switch card {
        case .opening:
            let done: Double = StoryPen.flash
            var list: [StoryBeat] = [beat(0, .mood(.sleepy)), beat(0.12, .sound(.flight)), beat(StoryPen.ends - 0.1, .mood(.curious)), beat(StoryPen.ends - 0.1, .look(CGPoint(x: 0, y: -12))),
                    beat(done, .sound(.festive)), beat(done, .touch(.landed)), beat(StoryPen.ends + 0.45, .star), beat(StoryPen.ends + 0.45, .touch(.press)),
                    beat(done + 0.2, .look(.zero)), beat(done + 0.2, .mood(.cheer)), beat(done + 0.2, .hop(1)), beat(done + 2, .mood(.happy))]
            if story.month != nil {
                // Its eyes follow the star around, and the hand feels it pass.
                list += (1...7).map { step in
                    let part: Double = Double(step) / 8, at: CGPoint = trail.pen(part)
                    return beat(StoryPen.moment(part), .look(CGPoint(x: at.x / 14, y: at.y / 14)))
                }
                list += (0..<8).map { step in beat(StoryPen.moment((Double(step) + 0.5) / 8), .touch(.tick(0.08 + 0.05 * Double(step)))) }
                list.append(beat(StoryPen.begins, .mood(.curious)))
            }
            return list
        case .total:
            // A light tap in the hand for each month, heavier the more it was. Days rise so quickly that a tap for each would
            // be a buzz: there it is for the highest of a few.
            let few: Int = max(1, Int((0.16 / town.step).rounded(.up)))
            var list: [StoryBeat] = stride(from: 0, to: town.towers.count, by: few).compactMap { first in
                let group: Range<Int> = first..<min(first + few, town.towers.count)
                guard let most = group.max(by: { town.towers[$0].cents < town.towers[$1].cents }), town.towers[most].cents > 0 else { return nil }
                return beat(StoryTown.begins + town.step * Double(most) + 0.24, .touch(.tick(0.1 + 0.55 * town.towers[most].tall)))
            }
            let done: Double = town.done - 0.25
            list += [beat(0, .mood(.happy)), beat(0.4, .look(CGPoint(x: 6, y: 10))), beat(done, ahead), beat(done, .mood(.cheer)), beat(done, .hop(0.8)),
                     beat(done, .sound(.landed)), beat(done, .touch(.landed)), beat(done + 1.8, .mood(.happy))]
            return list
        case .busiest:
            return [beat(0, .mood(.curious)), beat(0, .look(CGPoint(x: 0, y: 11))), beat(0.85, ahead), beat(0.85, .mood(.cheer)), beat(0.85, .hop(0.7)),
                    beat(0.85, .sound(.landed)), beat(0.85, .touch(.landed)), beat(2.6, .mood(.proud))]
        case .category:
            let near: Double = StoryPlanet.chosen + 0.85
            return [beat(0, .mood(.curious)), beat(1, .look(CGPoint(x: 9, y: 6))), beat(1.7, .look(CGPoint(x: -9, y: 6))), beat(2.4, .look(CGPoint(x: 0, y: 10))), beat(2.7, .mood(.happy)),
                    beat(near, .touch(.landed)), beat(near, .sound(.landed)), beat(3.3, .mood(.cheer)), beat(3.3, .hop(0.8)), beat(5, .mood(.happy)), beat(5, ahead)]
        case .place:
            let there: Double = StoryShop.arrives
            var list: [StoryBeat] = (1...3).map { beat(StoryStage.firstHop + StoryStage.hop * Double($0), .touch(.tick(0.35))) }
            list += [beat(0, .mood(.happy)), beat(0.7, .look(CGPoint(x: 9, y: -4)))]
            list += [beat(there, .mood(.cheer)), beat(there, .hop(0.7)), beat(there, .sound(.landed)), beat(3.6, .mood(.happy)), beat(4.4, ahead)]
            return list
        case .biggest:
            let lands: Double = StoryComet.lands, opens: Double = StoryComet.opens
            return [beat(0, .mood(.curious)), beat(0, .look(CGPoint(x: 11, y: -11))), beat(lands, .look(CGPoint(x: 11, y: 3))), beat(lands, .touch(.saved(1))), beat(lands, .sound(.landed)),
                    beat(lands + 0.2, .mood(.cheer)), beat(lands + 0.2, .hop(1)), beat(opens, .sound(.festive)), beat(opens + 0.35, .hop(0.7)), beat(4, .mood(.happy)), beat(4.6, ahead)]
        case .calm:
            return [beat(0, .mood(.sleepy)), beat(0.5, .sound(.moon)), beat(0.5, .touch(.moon))]
        case .stars:
            var list: [StoryBeat] = (0..<8).map { number in
                beat(StoryGalaxy.begins + StoryGalaxy.seconds * (Double(number) + 0.5) / 8, .touch(.tick(0.05 + 0.05 * Double(number))))
            }
            list += [beat(0, .mood(.curious)), beat(0.4, .look(CGPoint(x: -9, y: -8))), beat(1.2, .look(CGPoint(x: 10, y: -4))), beat(2, .look(CGPoint(x: 0, y: 11))), beat(2.9, ahead)]
            list += [beat(3, .mood(.cheer)), beat(3, .hop(0.7)), beat(3, .sound(.landed)), beat(3, .touch(.landed)), beat(4.6, .mood(.proud))]
            return list
        case .closing:
            return [beat(0, .mood(.happy)), beat(0.7, .mood(.cheer)), beat(0.7, .hop(1.1)), beat(0.7, .sound(.goal)), beat(0.7, .touch(.reached)), beat(1.3, .ends), beat(1.7, .hop(0.9)),
                    beat(3.4, .mood(.happy)), beat(5, .mood(.cheer)), beat(5, .hop(0.9)), beat(7, .mood(.happy))]
        }
    }

    // MARK: Words

    private static func text(_ card: MoonStory.Card, story: MoonStory, town: StoryTown, hidden: Bool) -> StoryText {
        func amount(_ cents: Int) -> String { hidden ? DashboardView.maskedAmount : money(cents) }
        if story.month != nil, let text = month(card, story: story, town: town, hidden: hidden) { return text }
        let year: String = String(story.year)
        switch card {
        case .opening:
            let count: Int = story.entries
            return StoryText(caption: story.ongoing ? tr("今年到目前为止", "Your year so far", "Tahun anda setakat ini") : tr("你在 MoneyTrack 的一年", "Your year in MoneyTrack", "Tahun anda dalam MoneyTrack"), headline: nil,
                             details: [tr("记了 \(count) 笔消费", LocalizedPhrase("\(count) payments recorded"), "\(count) bayaran direkod")], times: [3.35, 3.6])
        case .total:
            let average: String = amount(story.average)
            let monthly: String = tr("平均每月 \(average)", LocalizedPhrase("About \(average) a month"), "Kira-kira \(average) sebulan")
            let details: [String] = [change(story), monthly].compactMap { $0 }
            let ready: [Double] = details.indices.map { town.done + 0.2 + 0.25 * Double($0) }
            return StoryText(caption: tr("你一共花了", "You spent", "Anda berbelanja"), headline: amount(story.total), details: details, counts: hidden ? nil : .money, times: [0.7, 0.7] + ready)
        case .busiest:
            let name: String = calendar.standaloneMonthSymbols[(story.busiest ?? 1) - 1]
            return StoryText(caption: tr("花得最多的月份", "Your biggest month", "Bulan belanja terbesar"), headline: name, details: [amount(story.busiestCents)], times: [0.75, 0.9, 1.1])
        case .category:
            let share: Int = Int((story.topShare * 100).rounded())
            let spent: String = amount(story.topCategory?.cents ?? 0)
            return StoryText(caption: tr("花得最多的是", "Most of it went to", "Paling banyak untuk"), headline: categoryLabel(story.topCategory?.category ?? ""),
                             details: [tr("占你消费的 \(share)% · \(spent)", LocalizedPhrase("\(share)% of your spending · \(spent)"), "\(share)% daripada belanja anda · \(spent)")], times: [2.9, 3.05, 3.3])
        case .place:
            let visits: Int = story.favourite?.visits ?? 0
            let spent: String = amount(story.favourite?.cents ?? 0)
            return StoryText(caption: tr("你最常去的地方", "Your favourite place", "Tempat kegemaran anda"), headline: story.favourite?.name ?? "",
                             details: [tr("去了 \(visits) 次 · \(spent)", LocalizedPhrase("\(visits) visits · \(spent)"), "\(visits) kali · \(spent)")], times: [0.9, 1.05, 1.6])
        case .biggest:
            let day: String = (story.biggest?.date ?? Date()).formatted(.dateTime.weekday(.abbreviated).day().month(.wide).locale(Locale(identifier: AppLanguage.localeID)))
            return StoryText(caption: tr("最大的一笔", "Your biggest buy", "Belian terbesar anda"), headline: story.biggest?.name ?? "", details: [amount(story.biggest?.cents ?? 0) + " · " + day], times: [1.75, 1.9, 2.15])
        case .calm:
            return StoryText(caption: tr("没有花钱的日子", "Days without spending", "Hari tanpa berbelanja"), headline: days(story.noSpendDays), details: run(story.longestNoSpend), counts: .calm, times: [0.7, 0.85, 3.2])
        case .stars:
            return StoryText(caption: tr("你记下了", "You wrote down", "Anda mencatat"), headline: days(story.daysWritten), details: run(story.longestWritten), counts: .written, times: [0.7, 0.85, 3.2])
        case .closing:
            let next: String = String(story.year + 1)
            return StoryText(caption: story.ongoing ? tr("这一年还没结束", "The year isn't over yet", "Tahun ini belum berakhir") : tr("这就是你的 \(year)", LocalizedPhrase("That was your \(year)"), "Itulah \(year) anda"),
                             headline: story.ongoing ? tr("继续加油", "Keep going", "Teruskan") : tr("\(next) 见", LocalizedPhrase("See you in \(next)"), "Jumpa pada \(next)"), details: [], times: [0.8, 0.95])
        }
    }
    /// What only a month says, or says in other words than a year.
    private static func month(_ card: MoonStory.Card, story: MoonStory, town: StoryTown, hidden: Bool) -> StoryText? {
        func amount(_ cents: Int) -> String { hidden ? DashboardView.maskedAmount : money(cents) }
        let name: String = Self.name(of: story)
        switch card {
        case .opening:
            let count: Int = story.entries, written: Int = story.daysWritten, passed: Int = story.today + 1
            var details: [String] = [tr("记了 \(count) 笔消费", LocalizedPhrase("\(count) payments recorded"), "\(count) bayaran direkod")]
            if story.counts, written > 0 { details.append(tr("\(passed) 天里记下了 \(written) 天", LocalizedPhrase("\(written) of \(passed) days written down"), "\(written) daripada \(passed) hari dicatat")) }
            return StoryText(caption: story.ongoing ? tr("这个月到目前为止", "Your month so far", "Bulan anda setakat ini") : tr("你在 MoneyTrack 的一个月", "Your month in MoneyTrack", "Bulan anda dalam MoneyTrack"), headline: name,
                             details: details, times: [0.35, 0.5, StoryPen.flash, StoryPen.flash + 0.25])
        case .total:
            let average: String = amount(story.average)
            let daily: String = tr("平均每天 \(average)", LocalizedPhrase("About \(average) a day"), "Kira-kira \(average) sehari")
            let details: [String] = [change(story), daily].compactMap { $0 }
            let ready: [Double] = details.indices.map { town.done + 0.2 + 0.25 * Double($0) }
            return StoryText(caption: tr("你一共花了", "You spent", "Anda berbelanja"), headline: amount(story.total), details: details, counts: hidden ? nil : .money, times: [0.7, 0.7] + ready)
        case .busiest:
            let day: Date = calendar.date(from: DateComponents(year: story.year, month: story.month, day: story.busiest ?? 1)) ?? Date()
            return StoryText(caption: tr("花得最多的一天", "Your biggest day", "Hari belanja terbesar"), headline: day.appFormatted(Date.FormatStyle().weekday(.abbreviated).day().month(.wide)),
                             details: [amount(story.busiestCents)], times: [0.75, 0.9, 1.1])
        case .closing:
            let next: Date = calendar.date(from: DateComponents(year: story.year, month: (story.month ?? 1) + 1, day: 1)) ?? Date()
            let after: String = next.appFormatted(Date.FormatStyle().month(.wide))
            if story.full { return StoryText(caption: tr("一天都没有漏", "Not one day missing", "Tiada hari yang tertinggal"), headline: tr("满月！", "A full moon!", "Bulan penuh!"), details: [], times: [0.8, 0.95]) }
            return StoryText(caption: story.ongoing ? tr("这个月还没结束", "The month isn't over yet", "Bulan ini belum berakhir") : tr("这就是你的\(name)", LocalizedPhrase("That was your \(name)"), "Itulah \(name) anda"),
                             headline: story.ongoing ? tr("继续加油", "Keep going", "Teruskan") : tr("\(after)见", LocalizedPhrase("On to \(after)"), "Jumpa pada \(after)"), details: [], times: [0.8, 0.95])
        case .category, .place, .biggest, .calm, .stars: return nil
        }
    }
    static func days(_ days: Int) -> String { tr("\(days) 天", LocalizedPhrase("\(days) days"), "\(days) hari") }
    private static func run(_ streak: Int) -> [String] {
        guard streak >= 2 else { return [] }
        return [tr("最长连续 \(streak) 天", LocalizedPhrase("Longest run: \(streak) days in a row"), "Paling lama: \(streak) hari berturut-turut")]
    }
    /// "12% less than 2025", when the year before (or the month before) can be compared.
    private static func change(_ story: MoonStory) -> String? {
        guard let change = story.change else { return nil }
        let percent: Int = Int((abs(change) * 100).rounded())
        let last: String
        if let month = story.month, let before = calendar.date(from: DateComponents(year: story.year, month: month - 1, day: 1)) {
            last = before.appFormatted(Date.FormatStyle().month(.wide))
        } else {
            last = String(story.year - 1)
        }
        if percent == 0 { return tr("和 \(last) 差不多", LocalizedPhrase("About the same as \(last)"), "Lebih kurang sama seperti \(last)") }
        if change < 0 { return tr("比 \(last) 少 \(percent)%", LocalizedPhrase("\(percent)% less than \(last)"), "\(percent)% kurang daripada \(last)") }
        return tr("比 \(last) 多 \(percent)%", LocalizedPhrase("\(percent)% more than \(last)"), "\(percent)% lebih daripada \(last)")
    }
    /// The headline at a moment: some count up while the scene builds itself.
    func headline(_ card: MoonStory.Card, _ time: Double) -> String? {
        guard let text = texts[card] else { return nil }
        switch text.counts {
        case .money: return time < town.done ? money(town.counted(time)) : text.headline
        case .calm: return Self.days(Int((Double(story.noSpendDays) * StoryEase.part(time, StoryLake.begins, StoryLake.seconds)).rounded()))
        case .written: return Self.days(StoryGalaxy.lit(story.written, time))
        case nil: return text.headline
        }
    }
    /// How far a line has come in, 0–1.
    static func shown(_ line: Int, of text: StoryText, _ time: Double) -> Double {
        guard text.times.indices.contains(line) else { return 1 }
        return StoryEase.part(time, text.times[line], 0.5)
    }
    /// Where the words begin, as a part of the page's height.
    func wordsTop(_ card: MoonStory.Card) -> Double {
        switch card {
        // Under the ring of days there is more to say, and less room.
        case .opening: return story.month == nil ? 0.72 : 0.645
        case .closing: return story.month == nil ? 0.555 : 0.645
        default: return 0.7
        }
    }

    // MARK: Where the moon is

    static let firstHop: Double = 0.7
    static let hop: Double = 0.42

    func seat(_ moment: StoryMoment, _ frame: StoryFrame) -> StorySeat {
        if moment.still {
            let here: StorySeat = seat(moment.card, rest(moment.card), from: nil, frame)
            guard let before = moment.before, moment.come < 0.5 else { return here }
            return before.seat
        }
        let from: StorySeat? = moment.before?.seat
        let here: StorySeat = seat(moment.card, moment.time, from: from, frame)
        guard let from, let before = moment.before, moment.time < 1, moment.card != .busiest, moment.card != .place else { return here }
        let part: Double = StoryEase.both(StoryEase.part(moment.time, 0, 1))
        var way: StorySeat = from.moved(to: here, part)
        // On its way up or down it swings out a little; along the ground it hops.
        let out: Double = 46 * frame.k * sin(part * Double.pi)
        if StorySky.height(before.card) == StorySky.height(moment.card) {
            way.y -= out * 1.3
        } else {
            way.x += here.x >= from.x ? -out : out
        }
        return way
    }
    private func seat(_ card: MoonStory.Card, _ time: Double, from: StorySeat?, _ frame: StoryFrame) -> StorySeat {
        let k: Double = frame.k, middle: Double = frame.middle, high: Double = frame.height, ground: Double = frame.ground
        switch card {
        case .opening where story.month != nil, .closing where story.month != nil: return StorySeat(x: middle, y: high * 0.37, size: 156 * k)
        case .opening: return StorySeat(x: middle, y: high * 0.59, size: 172 * k)
        case .total:
            let over: CGPoint = town.over(time, frame)
            let flying = StorySeat(x: Double(over.x), y: Double(over.y), size: 78 * k, tilt: 8 * cos(time * 5))
            return flying.moved(to: aboveTown(frame), StoryEase.both(StoryEase.part(time, town.done - 0.5, 1.1)))
        case .busiest:
            let begin: StorySeat = from ?? aboveTown(frame)
            guard let chosen = town.chosen else { return begin }
            let site: StoryTown.Site = town.site(chosen, frame)
            let part: Double = StoryEase.part(time, 0.1, 0.75)
            let x: Double = min(frame.width - 50 * k, max(50 * k, site.x))
            var way: StorySeat = begin.moved(to: StorySeat(x: x, y: ground - site.height * 1.05 - 45 * k, size: 108 * k), StoryEase.both(part))
            way.y -= 54 * k * sin(part * Double.pi)
            return way
        case .category:
            let part: Double = StoryEase.both(StoryEase.part(time, StoryPlanet.chosen, 0.95))
            return StorySeat(x: middle, y: high * StoryEase.mix(0.36, 0.25, part), size: StoryEase.mix(140, 112, part) * k)
        case .place:
            // Off to the left on its way down, then back in three hops to the door.
            let out = StorySeat(x: -64 * k, y: ground - 47 * k, size: 112 * k)
            if time < Self.firstHop, let from { return from.moved(to: out, StoryEase.both(StoryEase.part(time, 0, Self.firstHop))) }
            let hops: Double = min(3, max(0, (time - Self.firstHop) / Self.hop))
            let number: Double = min(2, hops.rounded(.down)), rest: Double = hops - number
            let door: Double = frame.width * 0.6 - 167 * k
            return StorySeat(x: StoryEase.mix(Double(out.x), door, (number + StoryEase.both(rest)) / 3), y: Double(out.y) - 46 * k * sin(rest * Double.pi), size: 112 * k)
        case .biggest: return StorySeat(x: frame.width * 0.56 - 149 * k, y: ground - 47 * k, size: 112 * k)
        case .calm: return StorySeat(x: middle, y: high * 0.32 + 5 * k * sin(time * 1.1), size: 180 * k)
        case .stars: return StorySeat(x: middle, y: high * 0.385, size: 108 * k)
        case .closing: return StorySeat(x: middle, y: high * 0.345, size: 216 * k)
        }
    }
    private func aboveTown(_ frame: StoryFrame) -> StorySeat { StorySeat(x: frame.middle, y: frame.height * 0.235, size: 118 * frame.k) }

    // MARK: Drawing

    /// Which way the view goes, in pages: up and down between the ground and the sky, sideways along the ground. Nil when
    /// both are the same town.
    static func way(from: MoonStory.Card, to: MoonStory.Card, forward: Bool) -> StoryWay? {
        let town: Set<MoonStory.Card> = [.total, .busiest]
        if town.contains(from) && town.contains(to) { return nil }
        let up: Double = StorySky.height(to) - StorySky.height(from)
        if up > 0 { return StoryWay(y: 1) }
        if up < 0 { return StoryWay(y: -1) }
        return StoryWay(x: forward ? -1 : 1)
    }
    /// Everything behind the moon, or what passes in front of it.
    func draw(_ moment: StoryMoment, seat: StorySeat, front: Bool, in context: GraphicsContext, frame: StoryFrame) {
        let come: Double = moment.come
        let way: StoryWay? = moment.before.flatMap { come < 1 ? Self.way(from: $0.card, to: moment.card, forward: $0.forward) : nil }
        if !front { sky(moment, come: come, way: way, in: context, frame: frame) }
        if let before = moment.before, let way {
            if moment.still {
                if !front { fade(before.card, rest(before.card), 1 - come, in: context, frame: frame) }
                fade(moment.card, rest(moment.card), come, front: front, in: context, frame: frame)
            } else {
                var old = context
                old.translateBy(x: CGFloat(way.x * come * frame.width), y: CGFloat(way.y * come * frame.height))
                scene(before.card, before.time + moment.time, nil, front: front, in: old, frame: frame)
                var new = context
                new.translateBy(x: CGFloat(-way.x * (1 - come) * frame.width), y: CGFloat(-way.y * (1 - come) * frame.height))
                if way.x != 0 {
                    // Along the ground one scene grows out of the other.
                    new.opacity = StoryEase.part(come, 0.1, 0.6)
                    new.drawLayer { layer in scene(moment.card, moment.time, before, front: front, in: layer, frame: frame) }
                } else {
                    scene(moment.card, moment.time, before, front: front, in: new, frame: frame)
                }
            }
        } else {
            scene(moment.card, moment.still ? rest(moment.card) : moment.time, moment.before, front: front, in: context, frame: frame)
        }
        guard !front else { return }
        // Moonlight around the moon; while its star is away writing, less of it.
        let bright: Double = moment.card == .opening && !moment.still ? 0.4 + 0.6 * StoryEase.part(moment.time, 3.2, 0.5) : 1
        StoryBrush.glow(context, seat.x, seat.y, seat.size * 0.66, StoryTone(255, 216, 122), 0.36 * bright)
    }
    private func fade(_ card: MoonStory.Card, _ time: Double, _ opacity: Double, front: Bool = false, in context: GraphicsContext, frame: StoryFrame) {
        guard opacity > 0.01 else { return }
        var pale = context
        pale.opacity = opacity
        pale.drawLayer { layer in scene(card, time, nil, front: front, in: layer, frame: frame) }
    }
    /// The night itself: its colours turn into the next scene's, and its stars pass by.
    private func sky(_ moment: StoryMoment, come: Double, way: StoryWay?, in context: GraphicsContext, frame: StoryFrame) {
        var tones: [StoryTone] = StorySky.tones(moment.card)
        var place: StoryWay = Self.place(moment.card)
        var rush = StoryWay()
        if let before = moment.before, come < 1 {
            tones = zip(StorySky.tones(before.card), tones).map { $0.0.mixed($0.1, come) }
            let last: StoryWay = Self.place(before.card)
            place = StoryWay(x: StoryEase.mix(last.x, place.x, come), y: StoryEase.mix(last.y, place.y, come))
            if let way, !moment.still {
                let speed: Double = 3_400 * sin(StoryEase.part(moment.time, 0, StoryMoment.travel) * Double.pi)
                rush = StoryWay(x: way.x * speed * 0.5, y: way.y * speed)
            }
        }
        StorySky.draw(tones, in: context, frame: frame)
        StorySky.dust(moment.still ? 2 : moment.whole, moved: place, rush: rush, in: context, frame: frame)
    }
    /// Where the stars have moved to by a scene, in points.
    private static func place(_ card: MoonStory.Card) -> StoryWay {
        let along: Double
        switch card {
        case .opening: along = 0
        case .total, .busiest, .category: along = 1
        case .place: along = 2
        case .biggest: along = 3
        case .calm, .stars, .closing: along = 4
        }
        return StoryWay(x: -along * 210, y: StorySky.height(card) * 420)
    }
    private func scene(_ card: MoonStory.Card, _ time: Double, _ before: StoryLeaving?, front: Bool, in context: GraphicsContext, frame: StoryFrame) {
        if front {
            if card == .category { StoryPlanet.draw(planets, time: time, front: true, in: context, frame: frame) }
            if card == .opening { pen(time, in: context, frame: frame) }
            return
        }
        switch card {
        case .opening: trail.draw(time, at: drawn(frame), scale: scale(frame), in: context)
        case .total: town.draw(time, focus: 0, snow: snow, in: context, frame: frame)
        case .busiest:
            // The town goes on as it was left; seen from elsewhere it stands already.
            let built: Double = before?.card == .total ? (before?.time ?? 0) + time * 2.5 : 20 + time
            town.draw(built, focus: StoryEase.both(StoryEase.part(time, 0.15, 0.7)), snow: snow, in: context, frame: frame)
        case .category: StoryPlanet.draw(planets, time: time, front: false, in: context, frame: frame)
        case .place: StoryShop.draw(time, name: story.favourite?.name ?? "", visits: story.favourite?.visits ?? 1, in: context, frame: frame)
        case .biggest: StoryComet.draw(time, in: context, frame: frame)
        case .calm: StoryLake.draw(time, days: story.noSpendDays, moon: frame.middle, in: context, frame: frame)
        case .stars: StoryGalaxy.draw(time, days: story.written, today: story.today, in: context, frame: frame)
        case .closing:
            // A month ends as it began, with its days around the moon.
            if story.month != nil { trail.draw(20 + time, at: drawn(frame), scale: scale(frame), in: context) }
            StoryFireworks.draw(time, in: context, frame: frame, words: frame.height * wordsTop(.closing), ring: story.month == nil ? nil : Double(drawn(frame).y))
        }
    }
    private var snow: Double { festival == .christmas ? 1 : 0 }
    /// The middle of what the star draws, and how large that is.
    private func drawn(_ frame: StoryFrame) -> CGPoint { CGPoint(x: frame.middle, y: frame.height * (story.month == nil ? 0.34 : 0.37)) }
    private func scale(_ frame: StoryFrame) -> Double { (story.month == nil ? 0.68 : 1) * frame.k }

    /// The moon's own star leaves it, writes the year or goes around the days, and comes home.
    private func pen(_ time: Double, in context: GraphicsContext, frame: StoryFrame) {
        let begins: Double = StoryPen.begins, ends: Double = StoryPen.ends, k: Double = frame.k
        guard time < ends + 0.45 else { return }
        let seat: StorySeat = self.seat(.opening, time, from: nil, frame)
        let home = CGPoint(x: seat.x + seat.size * 0.179, y: seat.y - seat.size * 0.199)
        let middle: CGPoint = drawn(frame), scale: Double = self.scale(frame)
        func place(_ part: Double) -> CGPoint {
            let at: CGPoint = trail.pen(part)
            return CGPoint(x: Double(middle.x) + Double(at.x) * scale, y: Double(middle.y) + Double(at.y) * scale)
        }
        let whole: Double = seat.size * 0.21
        var at: CGPoint = home, size: Double = whole
        if time < begins {
            let part: Double = StoryEase.both(StoryEase.part(time, 0.12, begins - 0.12))
            let end: CGPoint = place(0)
            at = CGPoint(x: StoryEase.mix(home.x, end.x, part) - 60 * k * sin(part * Double.pi), y: StoryEase.mix(home.y, end.y, part))
            size = StoryEase.mix(whole, 30 * k, part)
        } else if time < ends {
            at = place(StoryPen.written(time))
            size = 30 * k
        } else {
            let part: Double = StoryEase.both(StoryEase.part(time, ends, 0.45))
            let start: CGPoint = place(1)
            at = CGPoint(x: StoryEase.mix(start.x, home.x, part) + 70 * k * sin(part * Double.pi), y: StoryEase.mix(start.y, home.y, part))
            size = StoryEase.mix(30 * k, whole, part)
        }
        // It turns as it flies, and is upright as it leaves and as it is home again.
        let turned: Double = StoryEase.part(time, 0.12, ends + 0.33)
        StoryBrush.glow(context, Double(at.x), Double(at.y), 46 * k, .pale, 0.85 * min(1, time / 0.3))
        StoryBrush.star(context, Double(at.x), Double(at.y), size, turn: turned * 1_440)
    }
}
