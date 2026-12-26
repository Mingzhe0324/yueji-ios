import SwiftUI

/// The month as a path of stars, opened from the days in a row at the top of the Overview. Each day written down has its
/// star, a gold thread ties together those that follow one another, and the moon hops along the last few to today. A day
/// that is missing can still be filled in: its star then joins the others. At the end of the path hangs the month's own
/// moon, as full as the month is written down.

// MARK: - Where everything stands

/// The path's plan: a point for each day, winding from side to side, with a banner before each week. In points, for a page
/// of a given width.
struct StarPathPlan: Equatable {
    struct Day: Identifiable, Equatable {
        let number: Int
        let place: CGPoint
        var id: Int { number }
    }
    struct Week: Identifiable, Equatable {
        /// From 1.
        let index: Int
        let first: Int
        let last: Int
        let top: CGFloat
        var id: Int { index }
    }
    static let banner: CGFloat = 60
    let days: [Day]
    let weeks: [Week]
    let width: CGFloat
    let height: CGFloat

    init(first: Int, count: Int, today: Int, width: CGFloat, firstWeekday: Int = Calendar.app.firstWeekday) {
        let middle: CGFloat = width / 2
        let swing: CGFloat = min(96, width * 0.23)
        var y: CGFloat = 8, phase: Double = 0.4
        var days: [Day] = [], weeks: [Week] = []
        for number in first..<(first + max(0, count)) {
            if number == first || DayNumber.weekStart(number, firstWeekday: firstWeekday) == number {
                if number > first { y += 14 }
                let last: Int = min(first + count - 1, DayNumber.weekStart(number, firstWeekday: firstWeekday) + 6)
                weeks.append(Week(index: weeks.count + 1, first: number, last: last, top: y))
                y += Self.banner + 62
            }
            days.append(Day(number: number, place: CGPoint(x: middle + swing * CGFloat(sin(phase)), y: y)))
            phase += 0.82
            // Today is larger and needs more room on both sides.
            y += number == today || number == today - 1 ? 104 : 88
        }
        self.days = days
        self.weeks = weeks
        self.width = width
        height = y
    }
    /// A day's words stand beside its star, on the side with more room: where they begin and how much space they have.
    static func words(at place: CGPoint, isToday: Bool, width: CGFloat) -> (leading: Bool, edge: CGFloat, room: CGFloat) {
        let away: CGFloat = isToday ? 56 : 44
        guard place.x >= width / 2 else { return (false, place.x + away, max(40, width - 16 - place.x - away)) }
        return (true, place.x - away, max(40, place.x - away - 16))
    }
    /// Where the moon rests beside a day's star: across from it and a little higher when nothing stands there, otherwise
    /// the nearest place that leaves the stars, the days' words and the weeks' titles uncovered. `named` are the days ahead
    /// that have words too: the festivals.
    func rest(beside today: Int, size: CGFloat, words: CGSize, named: Set<Int> = []) -> CGPoint {
        guard let day = days.first(where: { $0.number == today }) else { return .zero }
        let onLeft: Bool = day.place.x > width / 2
        let near: [Day] = days.filter { abs($0.number - today) <= 3 }
        var best = CGPoint(x: onLeft ? 14 + size / 2 : width - 14 - size / 2, y: day.place.y - 70)
        var least: CGFloat = .infinity
        for across in [true, false] {
            for step in 0..<3 {
                let inset: CGFloat = 14 + CGFloat(step) * 16
                let x: CGFloat = across == onLeft ? inset + size / 2 : width - inset - size / 2
                for height in -10...10 {
                    let up: CGFloat = CGFloat(height) * 10
                    let place = CGPoint(x: x, y: day.place.y + up)
                    let room: CGFloat = clearance(around: place, reach: size * 0.45, near: near, today: today, words: words, named: named)
                    var price: CGFloat = max(0, 8 - room) * 50 + abs(up + 70)
                    price += (across ? 0 : 60) + (inset - 14) / 2
                    if price < least { least = price; best = place }
                }
            }
        }
        return best
    }
    /// How far a circle stays from the stars, words and titles around it; below zero it covers one of them.
    func clearance(around place: CGPoint, reach: CGFloat, near: [Day], today: Int, words: CGSize, named: Set<Int> = []) -> CGFloat {
        func gap(_ box: CGRect) -> CGFloat {
            let x: CGFloat = max(box.minX - place.x, 0, place.x - box.maxX), y: CGFloat = max(box.minY - place.y, 0, place.y - box.maxY)
            return hypot(x, y) - reach
        }
        var room: CGFloat = place.y - reach
        for day in near {
            let disc: CGFloat = day.number == today ? 46 : (day.number > today && !named.contains(day.number) ? 23 : 32)
            room = min(room, hypot(place.x - day.place.x, place.y - day.place.y) - reach - disc)
            guard day.number <= today || named.contains(day.number) else { continue }
            let space = Self.words(at: day.place, isToday: day.number == today, width: width)
            let long: CGFloat = min(words.width, space.room)
            room = min(room, gap(CGRect(x: space.leading ? space.edge - long : space.edge, y: day.place.y - words.height / 2, width: long, height: words.height)))
        }
        for week in weeks { room = min(room, gap(CGRect(x: 16, y: week.top, width: width - 32, height: Self.banner))) }
        return room
    }
    /// Days written down that follow one another, two at least.
    func runs(_ has: (Int) -> Bool) -> [[Day]] {
        var found: [[Day]] = [], run: [Day] = []
        for day in days {
            if has(day.number) { run.append(day); continue }
            if run.count > 1 { found.append(run) }
            run = []
        }
        if run.count > 1 { found.append(run) }
        return found
    }
    /// Where a run lies among the days.
    func stretch(_ run: [Day]) -> ClosedRange<Int> {
        let start: Int = (run.first?.number ?? 0) - (days.first?.number ?? 0)
        return start...(start + max(0, run.count - 1))
    }
}

/// One smooth line through points in turn.
struct StarRoad: Shape {
    let points: [CGPoint]
    /// A stretch of it, from one place to a later one. It bends as the whole road does there, so it keeps to its middle.
    var stretch: ClosedRange<Int>? = nil
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let first: Int = max(0, stretch?.lowerBound ?? 0)
        let last: Int = min(points.count - 1, stretch?.upperBound ?? points.count - 1)
        guard first <= last else { return path }
        path.move(to: points[first])
        guard first < last else { return path }
        for index in (first + 1)...last {
            let from: CGPoint = points[index - 1], to: CGPoint = points[index]
            let before: CGPoint = index > 1 ? points[index - 2] : from
            let after: CGPoint = index + 1 < points.count ? points[index + 1] : to
            path.addCurve(to: to,
                          control1: CGPoint(x: from.x + (to.x - before.x) / 6, y: from.y + (to.y - before.y) / 6),
                          control2: CGPoint(x: to.x - (after.x - from.x) / 6, y: to.y - (after.y - from.y) / 6))
        }
        return path
    }
}

/// From one place to the next in small jumps: whole numbers are places, and between them it is in the air.
private struct HopAlong: ViewModifier, Animatable {
    var along: Double
    let places: [CGPoint]
    var animatableData: Double {
        get { along }
        set { along = newValue }
    }
    func body(content: Content) -> some View {
        let last: Int = max(0, places.count - 1)
        let low: Int = min(max(Int(along.rounded(.down)), 0), last)
        let high: Int = min(low + 1, last)
        let part: Double = min(1, max(0, along - Double(low)))
        let from: CGPoint = places.isEmpty ? .zero : places[low], to: CGPoint = places.isEmpty ? .zero : places[high]
        let up: Double = 4 * part * (1 - part)
        content
            .rotationEffect(.degrees((to.x > from.x ? 9 : -9) * up))
            .position(x: from.x + (to.x - from.x) * CGFloat(part), y: from.y + (to.y - from.y) * CGFloat(part) - 34 * CGFloat(up))
    }
}

// MARK: - The page

/// A day something is being written down for.
private struct DayToWrite: Identifiable {
    let number: Int
    var id: Int { number }
}

struct StarPathView: View {
    @EnvironmentObject private var model: LedgerModel
    @Environment(\.locale) private var uiLocale
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @AppStorage("hideOverviewAmounts") private var hidden = false
    @ObservedObject private var stars = DailyStars.shared
    /// About as wide and as high as a day's words get.
    @ScaledMetric(relativeTo: .footnote) private var wordsWidth: CGFloat = 84
    @ScaledMetric(relativeTo: .footnote) private var wordsHeight: CGFloat = 36
    @State private var month: Date = {
        let parts: [Int] = (UserDefaults.standard.string(forKey: "previewPathMonth") ?? "").split(separator: "-").compactMap { Int($0) }
        return parts.count == 2 ? DayNumber.noon(DayNumber.of(year: parts[0], month: parts[1], day: 1)) : Date()
    }()
    @State private var now = Date()
    /// What the page shows. A day just filled in joins the others a moment later, so that it is seen to.
    @State private var shown: WrittenDays?
    /// The day whose card is open.
    @State private var asked: Int?
    @State private var writing: DayToWrite?
    @State private var opened: Int?
    @State private var showingMoments = false
    @State private var story: StoryOpening?
    @Namespace private var growth
    /// The gold thread, 0–1, and the last day whose star is lit; both run ahead of the moon as the page opens.
    @State private var drawn: Double = 0
    @State private var lit: Int = 0
    @State private var arrived = false
    @State private var along: Double = 0
    @State private var mood: MoonMood = .happy
    @State private var hops = 0
    /// Goes up for the day whose star has just been earned.
    @State private var beats: [Int: Int] = [:]
    @State private var chipBeat = 0

    private var today: Int { DayNumber.of(now) }
    private var isThisMonth: Bool { Calendar.app.isDate(month, equalTo: now, toGranularity: .month) }
    private var days: WrittenDays { shown ?? model.writtenDays }
    /// The month's first day and how many it has.
    private var span: (first: Int, count: Int) {
        let calendar = Calendar.app
        let parts = calendar.dateComponents([.year, .month], from: month)
        let count: Int = calendar.range(of: .day, in: .month, for: month)?.count ?? 30
        return (DayNumber.of(year: parts.year ?? 2026, month: parts.month ?? 1, day: 1), count)
    }
    /// What was spent on each day of the month, worked out once per ledger change.
    private var spending: [Int: Int] {
        DerivedCache.shared.value("stars.spent|" + monthKey(month), revision: model.ledgerRevision) {
            var found: [Int: Int] = [:]
            for entry in model.overview(in: month).entries { found[DayNumber.of(entry.date), default: 0] += entry.personalSpending }
            return found
        }
    }
    /// How a day's star stands on the page.
    private func star(_ number: Int) -> DayStar {
        if number == today, stars.isOpen(days, today: today, sample: model.isPreview) { return .open }
        return days.star(number, today: today)
    }

    var body: some View {
        let _ = uiLocale.identifier
        GeometryReader { page in
            let plan = StarPathPlan(first: span.first, count: span.count, today: today, width: page.size.width)
            ScrollViewReader { scroll in
                ScrollView {
                    VStack(spacing: 0) {
                        header.padding(.horizontal, 16).padding(.bottom, 14)
                        trail(plan, width: page.size.width)
                        monthMoon.padding(.top, 34).padding(.bottom, spending.isEmpty ? 46 : 20)
                        if !spending.isEmpty { playMonth.padding(.bottom, 46) }
                    }
                    .id("top")
                }
                .mask { mist(top: page.safeAreaInsets.top, bottom: page.safeAreaInsets.bottom) }
                .onAppear { if isThisMonth && !arrived { scroll.scrollTo("start", anchor: .top) } }
                .task(id: monthKey(month)) { await arrive(plan, scroll: scroll) }
                .onChange(of: asked) { _, day in
                    guard let day else { return }
                    withAnimation(ElegantMotion.allowed(.smooth(duration: 0.5))) { scroll.scrollTo(Self.mark(day), anchor: UnitPoint(x: 0.5, y: 0.36)) }
                }
            }
        }
        .yuejiPageSurface(glow: true, softTop: true)
        .overlay { dayCard }
        .navigationTitle(tr("星星之路", "Star path", "Laluan bintang"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                StarChip(days: days, today: today, sample: model.isPreview, beat: chipBeat) { showingMoments = true }
            }
        }
        .navigationDestination(item: $opened) { number in StarDayEntries(day: number) }
        .sheet(item: $writing) { day in
            ExpenseEditor(original: nil, initialDate: day.number == today ? Date() : DayNumber.noon(day.number))
        }
        .sheet(isPresented: $showingMoments) {
            // A moon on its shelf leads to that month's path.
            StarMomentsView(days: model.writtenDays, today: today) { month = DayNumber.noon($0.first) }
        }
        .modifier(StoryDoor(opening: $story, growth: growth))
        .onAppear { if shown == nil { shown = model.writtenDays } }
        .onChange(of: model.writtenDays) { _, fresh in join(fresh) }
        .onChange(of: writing?.number) { _, open in if open == nil { join(model.writtenDays) } }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in now = Date() }
    }

    // MARK: Above and below the path

    /// The path dissolves into the sky just below the title, so that no star is ever behind its letters.
    private func mist(top: CGFloat, bottom: CGFloat) -> some View {
        let end: CGFloat = max(30, top + 2)
        return VStack(spacing: 0) {
            LinearGradient(stops: [
                Gradient.Stop(color: Color.clear, location: 0),
                Gradient.Stop(color: Color.clear, location: (end - 28) / end),
                Gradient.Stop(color: Color.black, location: 1),
            ], startPoint: .top, endPoint: .bottom)
                .frame(height: end)
            Color.black
        }
        // It reaches under the bars, where the page scrolls on.
        .padding(.top, -top).padding(.bottom, -bottom)
    }
    private var header: some View {
        VStack(spacing: 6) {
            MonthPicker(month: $month, latest: now, spending: false)
            Text(summary).font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
                .multilineTextAlignment(.center)
                .contentTransition(reduceMotion ? .identity : .numericText())
                .animation(reduceMotion ? nil : YueJiMotion.roll, value: summary)
        }
        .padding(.top, 6)
    }
    private var summary: String {
        let run: Int = days.run(on: today), best: Int = days.best(on: today)
        let first: String = StarWords.run(run)
        guard best > run else { return first }
        return first + " · " + tr("最长 \(best) 天", LocalizedPhrase("best \(best)"), "terbaik \(best)")
    }
    /// The month's own moon: it grows with every day written down and is full when none is missing.
    private var monthMoon: some View {
        let written: Int = (span.first..<(span.first + span.count)).filter { days.star($0, today: today).earned }.count
        let full: Bool = written == span.count
        let light: Double = Double(written) / Double(max(1, span.count))
        return VStack(spacing: 14) {
            MoonPhotograph(phase: light)
                .frame(width: 128, height: 128)
                .background { MoonHalo(size: 128).opacity(0.25 + 0.75 * light) }
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.9), value: light)
            VStack(spacing: 3) {
                Text(full ? tr("满月", "A full moon", "Bulan penuh") : tr("这个月的月亮", "This month's moon", "Bulan untuk bulan ini"))
                    .font(.headline)
                Text(full ? tr("整个月，一天都没漏。", "A whole month, written down.", "Sebulan penuh, semuanya dicatat.")
                     : tr("已记 \(written)/\(span.count) 天，全部记下就是满月。", LocalizedPhrase("\(written) of \(span.count) days written down. It is full when none is missing."), "\(written) daripada \(span.count) hari dicatat. Ia penuh apabila tiada yang tertinggal."))
                    .font(.footnote).foregroundStyle(.secondary).monospacedDigit()
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 40)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
    /// The moon tells the month of which these are the days.
    private var playMonth: some View {
        StoryPlayButton(title: StoryOpening.play(month), growth: growth) {
            story = StoryOpening(story: MoonStory(ledger: model.ledger, review: model.ledger.monthlyReview(month)), from: StoryOpening.button)
        }
        .frame(maxWidth: 340)
        .padding(.horizontal, 32)
        .accessibilityIdentifier("stars.story")
    }

    // MARK: The path

    private func trail(_ plan: StarPathPlan, width: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            StarRoad(points: plan.days.map(\.place))
                .stroke(StarPathStyle.road, style: StrokeStyle(lineWidth: 16, lineCap: .round, lineJoin: .round))
            ForEach(plan.runs { star($0).earned }, id: \.first?.number) { run in
                StarRoad(points: plan.days.map(\.place), stretch: plan.stretch(run))
                    .trim(from: 0, to: drawn)
                    .stroke(StarGold.thread, style: StrokeStyle(lineWidth: 7, lineCap: .round, lineJoin: .round))
                    .transition(.opacity)
            }
            ForEach(plan.weeks) { week in
                banner(week).padding(.horizontal, 16).offset(y: week.top)
            }
            let first: Int = days.first ?? today
            let marks: [Int: Festival] = feasts
            ForEach(plan.days) { day in
                let state: DayStar = star(day.number)
                PathDay(day: day, state: state, isToday: day.number == today, lit: !isThisMonth || arrived || day.number <= lit,
                        beat: beats[day.number] ?? 0, spent: hidden ? nil : spending[day.number], before: day.number < first, festival: marks[day.number], width: width) {
                    tap(day.number, state)
                }
            }
            if isThisMonth { companion(plan) }
            // Where the page is scrolled to.
            ruler(plan)
        }
        .frame(width: width, height: plan.height, alignment: .topLeading)
    }
    /// The festivals of the month's year, unless Settings turned their looks off.
    private var feasts: [Int: Festival] {
        Festival.themed ? Festival.days(in: DayNumber.parts(span.first).year) : [:]
    }
    private func ruler(_ plan: StarPathPlan) -> some View {
        let here: CGFloat = plan.days.first { $0.number == today }?.place.y ?? 0
        let start: CGFloat = plan.days.first { $0.number == max(span.first, today - 6) }?.place.y ?? 0
        return ZStack(alignment: .topLeading) {
            VStack(spacing: 0) {
                Color.clear.frame(width: 1, height: max(0, start - 150))
                Color.clear.frame(width: 1, height: 1).id("start")
            }
            VStack(spacing: 0) {
                Color.clear.frame(width: 1, height: max(0, here))
                Color.clear.frame(width: 1, height: 1).id("today")
            }
            ForEach(plan.days) { day in
                VStack(spacing: 0) {
                    Color.clear.frame(width: 1, height: max(0, day.place.y))
                    Color.clear.frame(width: 1, height: 1).id(Self.mark(day.number))
                }
            }
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }
    private static func mark(_ day: Int) -> String { "day." + String(day) }
    private func banner(_ week: StarPathPlan.Week) -> some View {
        let spent: Int = (week.first...week.last).reduce(0) { $0 + (spending[$1] ?? 0) }
        let begun: Bool = week.first <= today
        return HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text(tr("第 \(week.index) 周", LocalizedPhrase("Week \(week.index)"), "Minggu \(week.index)")).font(.callout.weight(.bold))
                Text(StarPathStyle.dates(week.first, week.last)).font(.footnote).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            if begun && !hidden {
                Text(money(spent)).font(.callout.weight(.semibold)).monospacedDigit()
            }
        }
        .lineLimit(1).minimumScaleFactor(0.7)
        .padding(.horizontal, 18)
        .frame(maxWidth: .infinity, minHeight: StarPathPlan.banner, maxHeight: StarPathPlan.banner)
        .background(IslandTheme.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
    /// The moon stands on each star in turn and comes to rest beside today's.
    private func companion(_ plan: StarPathPlan) -> some View {
        let size: CGFloat = typeSize.isAccessibilitySize ? 70 : 92
        let foot: CGFloat = (size - 92) * 0.45
        let past: [StarPathPlan.Day] = plan.days.filter { $0.number <= today }
        var places: [CGPoint] = past.map { CGPoint(x: $0.place.x, y: $0.place.y - ($0.number == today ? 76 : 68) - foot) }
        var look: CGPoint = .zero
        if let last = past.last {
            let rest: CGPoint = plan.rest(beside: today, size: size, words: CGSize(width: min(wordsWidth, 150), height: min(wordsHeight, 62)), named: Set(feasts.keys))
            places.append(rest)
            // While today is open it keeps an eye on its star.
            if arrived && star(today) == .open {
                look = CGPoint(x: last.place.x > rest.x ? 9 : -9, y: last.place.y > rest.y + 24 ? 8 : (last.place.y < rest.y - 24 ? -6 : 1))
            }
        }
        return MoonFriend(mood: mood, size: size, hops: hops, high: 0.8, look: look)
            .allowsHitTesting(false)
            .modifier(HopAlong(along: along, places: places))
    }

    // MARK: Opening the page

    /// The page glides to today while the gold thread is drawn, and the moon hops along the last days' stars, which light
    /// up under it one after another.
    private func arrive(_ plan: StarPathPlan, scroll: ScrollViewProxy) async {
        now = Date()
        let past: [StarPathPlan.Day] = plan.days.filter { $0.number <= today }
        guard isThisMonth, let last = past.last else {
            if arrived { withAnimation(ElegantMotion.allowed(.smooth(duration: 0.4))) { scroll.scrollTo("top", anchor: .top) } }
            // The thread of another month is drawn as well.
            drawn = 0
            try? await Task.sleep(for: .milliseconds(20))
            withAnimation(ElegantMotion.allowed(.smooth(duration: 0.9))) { drawn = 1 }
            return
        }
        let rest = Double(past.count)
        guard !arrived, !reduceMotion, ElegantMotion.enabled else {
            drawn = 1; lit = last.number; along = rest; arrived = true
            settle()
            scroll.scrollTo("today", anchor: Self.view)
            return
        }
        let first: Int = max(0, past.count - 1 - 5)
        lit = past[first].number
        along = Double(first)
        do {
            PreviewMarks.mark("appPath")
            try await Task.sleep(for: .milliseconds(260))
            withAnimation(.smooth(duration: 1.1)) { drawn = 1 }
            withAnimation(.smooth(duration: 1.15)) { scroll.scrollTo("today", anchor: Self.view) }
            for (step, day) in past.dropFirst(first + 1).enumerated() {
                withAnimation(.linear(duration: 0.21)) { along += 1 }
                try await Task.sleep(for: .milliseconds(205))
                lit = day.number
                guard star(day.number).earned else { continue }
                FeedbackSounds.shared.play(FeedbackSounds.Cue.plucks[min(step, 7)], volume: 0.5)
                FeedbackHaptics.play(.tick(0.12 + 0.05 * Double(step)))
            }
            // Down beside today's star.
            withAnimation(.linear(duration: 0.3)) { along = rest }
            try await Task.sleep(for: .milliseconds(290))
        } catch {
            drawn = 1; lit = last.number; along = rest; arrived = true
            return
        }
        FeedbackHaptics.play(.landed)
        arrived = true
        settle()
        if star(today).earned { hops += 1 }
    }
    /// Where today stands on the screen: a little below the middle, with the days that led to it above.
    private static let view = UnitPoint(x: 0.5, y: 0.6)
    private func settle() { mood = star(today) == .open ? .curious : .happy }

    // MARK: Answering

    private func tap(_ number: Int, _ state: DayStar) {
        switch state {
        case .written:
            FeedbackHaptics.selection()
            opened = number
        case .quiet, .missing, .open:
            FeedbackSounds.shared.play(.pluck2, volume: 0.6); FeedbackHaptics.tap()
            withAnimation(ElegantMotion.allowed(.spring(duration: 0.45, bounce: 0.18))) { asked = number }
        case .ahead: break
        }
    }
    private func closeCard() { withAnimation(ElegantMotion.allowed(.easeIn(duration: 0.22))) { asked = nil } }

    @ViewBuilder private var dayCard: some View {
        ZStack(alignment: .bottom) {
            if let asked {
                LinearGradient(colors: [Color.black.opacity(0), Color.black.opacity(0.3)], startPoint: .center, endPoint: .bottom)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture { closeCard() }
                    .transition(.opacity)
                    .accessibilityHidden(true)
                StarDayCard(day: asked, state: star(asked), isToday: asked == today) {
                    closeCard()
                    writing = DayToWrite(number: asked)
                } nothing: { quiet in
                    closeCard()
                    model.change { $0.setQuiet(asked, quiet) }
                } close: { closeCard() }
                    .transition(reduceMotion ? .opacity : .offset(y: 420))
            }
        }
    }

    /// The ledger has changed: a day that was missing gets its star, joins those beside it, and the days in a row grow.
    private func join(_ fresh: WrittenDays) {
        let old: WrittenDays = shown ?? fresh
        // While the entry form is open nothing here can be seen; it is done once it has gone.
        guard writing == nil, old != fresh else { return }
        let gained: [Int] = fresh.entries.union(fresh.quiet).filter { !old.has($0) && $0 <= today }.sorted()
        // Today's own star is told by its card.
        guard let filled = gained.last(where: { $0 != today }), !reduceMotion else {
            withAnimation(ElegantMotion.allowed(YueJiMotion.rows)) { shown = fresh }
            settle()
            return
        }
        let before: Int = old.run(on: today), after: Int = fresh.run(on: today)
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(320))
            withAnimation(.smooth(duration: 0.5)) { shown = fresh }
            PreviewMarks.mark("appJoin"); beats[filled, default: 0] += 1
            FeedbackSounds.shared.play(.restored); FeedbackHaptics.play(.returned)
            mood = .cheer
            hops += 1
            guard after > before else {
                try? await Task.sleep(for: .seconds(1.8))
                settle()
                return
            }
            // Two runs have become one.
            try? await Task.sleep(for: .milliseconds(420))
            chipBeat += 1
            Feedback.play(.reached)
            DailyStars.shared.joined(from: before, to: after, today: today)
            try? await Task.sleep(for: .seconds(1.8))
            settle()
        }
    }
}

private enum StarPathStyle {
    static let road = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 1, alpha: 0.12) : UIColor(white: 1, alpha: 0.74) })
    /// "14–20 December", or "28 December – 3 January" across two months.
    static func dates(_ first: Int, _ last: Int) -> String {
        let from: Date = DayNumber.noon(first), to: Date = DayNumber.noon(last)
        let formatter = DateIntervalFormatter()
        formatter.locale = Locale(identifier: AppLanguage.localeID)
        formatter.dateTemplate = "d MMMM"
        return first == last ? from.appFormatted(Date.FormatStyle().day().month(.wide)) : formatter.string(from: from, to: to)
    }
}

// MARK: - A day on the path

private struct PathDay: View {
    let day: StarPathPlan.Day
    let state: DayStar
    let isToday: Bool
    /// Off until the moon has come by.
    let lit: Bool
    /// Goes up when its star has just been earned.
    let beat: Int
    /// Nil when nothing was spent or amounts are hidden.
    let spent: Int?
    /// Before the first day written down, when nothing could be missing yet.
    let before: Bool
    /// The festival that falls on it.
    let festival: Festival?
    let width: CGFloat
    let tap: () -> Void
    @Environment(\.locale) private var uiLocale
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @Environment(\.ambientActive) private var active
    @State private var calling = false

    private var disc: CGFloat { state == .ahead ? (festival == nil ? 46 : 64) : (isToday ? 80 : 64) }
    var body: some View {
        let _ = uiLocale.identifier
        if state == .ahead, let festival {
            // Something to look forward to: what the festival brings, and its name.
            FestivalMark(festival: festival, height: 42)
                .frame(width: disc, height: disc)
                .background(Color.primary.opacity(0.07), in: Circle())
                .accessibilityElement()
                .accessibilityLabel(StarWords.fullDay(day.number))
                .accessibilityValue(festival.title)
                .position(day.place)
            words
        } else if state == .ahead {
            Text(String(DayNumber.parts(day.number).day))
                .font(.subheadline.weight(.semibold)).foregroundStyle(.secondary).monospacedDigit()
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                .frame(width: disc, height: disc)
                .background(Color.primary.opacity(0.07), in: Circle())
                .position(day.place)
                .accessibilityHidden(true)
        } else {
            Button(action: tap) { face }
                .buttonStyle(TilePressStyle())
                .accessibilityLabel([StarWords.fullDay(day.number), festival?.title].compactMap { $0 }.joined(separator: ", "))
                .accessibilityValue(note)
                .accessibilityIdentifier("stars.day." + String(DayNumber.parts(day.number).day))
                .position(day.place)
            words
        }
    }
    private var face: some View {
        // Its sparks fly to the side where its words don't stand.
        let free: SparkWay = StarPathPlan.words(at: day.place, isToday: isToday, width: width).leading ? .right : .left
        return ZStack {
            if state == .missing {
                Circle().strokeBorder(Color.primary.opacity(0.2), style: StrokeStyle(lineWidth: 2.5))
                Image(systemName: "plus").font(.title3.weight(.semibold)).foregroundStyle(Color.primary.opacity(0.36))
            } else {
                Circle().fill(IslandTheme.card)
                if state == .quiet {
                    // Nothing was spent: a small moon rests here.
                    Image("MoonFriend/small").resizable().interpolation(.high).frame(width: 37, height: 37)
                        .scaleEffect(lit ? 1 : 0.05).opacity(lit ? 1 : 0)
                        .animation(reduceMotion ? nil : .spring(duration: 0.55, bounce: 0.46), value: lit)
                        .overlay { SparkBurst(beat: beat, reach: 46, way: free) }
                } else {
                    DayStarMark(state: lit || state == .open ? state : .ahead, width: isToday ? 48 : 38, beat: beat, sparks: free)
                }
            }
        }
        .frame(width: disc, height: disc)
        .contentShape(Circle())
        .background { if isToday { ring } }
        // The festival it was, on the side where no words stand.
        .overlay(alignment: free == .right ? .topTrailing : .topLeading) {
            if let festival {
                FestivalMark(festival: festival, height: 32)
                    .offset(x: free == .right ? 13 : -13, y: isToday ? -8 : -11)
                    .scaleEffect(lit ? 1 : 0.2).opacity(lit ? 1 : 0)
                    .animation(reduceMotion ? nil : .spring(duration: 0.55, bounce: 0.4), value: lit)
            }
        }
    }
    /// Today is ringed in gold.
    private var ring: some View {
        let moves: Bool = calling && active && !reduceMotion && !UserDefaults.standard.bool(forKey: "previewStill")
        return Circle().stroke(StarGold.middle, lineWidth: 4)
            .frame(width: 92, height: 92)
            .animation(moves ? .easeInOut(duration: 1.1).repeatForever(autoreverses: true) : .smooth(duration: 0.3)) {
                $0.scaleEffect(moves ? 1.07 : 1).opacity(moves ? 0.5 : 1)
            }
            .task {
                do { try await Task.sleep(for: .milliseconds(1200)) } catch { return }
                calling = true
            }
            .onDisappear { calling = false }
    }
    private var words: some View {
        let space = StarPathPlan.words(at: day.place, isToday: isToday, width: width)
        return VStack(alignment: space.leading ? .trailing : .leading, spacing: 1) {
            Text(isToday ? tr("今天", "Today", "Hari ini") : StarWords.shortDay(day.number)).font(.subheadline.weight(.bold))
            Text(note).font(.footnote).foregroundStyle(.secondary).monospacedDigit()
        }
        .lineLimit(1).minimumScaleFactor(0.7)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .contentShape(Rectangle())
        .onTapGesture(perform: tap)
        .accessibilityHidden(true)
        .frame(width: space.room, alignment: space.leading ? .trailing : .leading)
        .position(x: space.leading ? space.edge - space.room / 2 : space.edge + space.room / 2, y: day.place.y)
    }
    private var note: String {
        switch state {
        case .written:
            if let spent, spent != 0 { return money(spent) }
            return tr("已记", "Written down", "Dicatat")
        case .quiet: return tr("没有花钱", "Nothing spent", "Tiada belanja")
        case .open: return tr("还没记", "Not yet", "Belum lagi")
        case .missing: return before ? "" : tr("漏了", "Missing", "Tertinggal")
        case .ahead: return festival?.title ?? ""
        }
    }
}

/// What to do about a day: write something down, say that nothing was spent, or take that back.
private struct StarDayCard: View {
    let day: Int
    let state: DayStar
    let isToday: Bool
    let add: () -> Void
    let nothing: (Bool) -> Void
    let close: () -> Void
    @Environment(\.locale) private var uiLocale
    @Environment(\.dynamicTypeSize) private var typeSize
    private var message: String {
        switch state {
        case .quiet: return tr("这一天没有花钱。", "Nothing was spent on this day.", "Tiada belanja pada hari ini.")
        case .open: return StarWords.question
        default: return tr("这一天还没有记录。", "Nothing is written down for this day.", "Tiada apa-apa dicatat untuk hari ini.")
        }
    }
    var body: some View {
        let _ = uiLocale.identifier
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(isToday ? tr("今天", "Today", "Hari ini") : StarWords.fullDay(day)).font(.title3.weight(.bold))
                    Text(message).font(.subheadline).foregroundStyle(.secondary)
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Button(action: close) {
                    Image(systemName: "xmark").font(.footnote.weight(.bold)).foregroundStyle(.secondary)
                        .dynamicTypeSize(...DynamicTypeSize.xLarge)
                        .frame(width: 30, height: 30).background(Color.primary.opacity(0.07), in: Circle())
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(TilePressStyle())
                .padding(.top, -8).padding(.trailing, -10)
                .accessibilityLabel(tr("关闭", "Close", "Tutup"))
            }
            let row: AnyLayout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 10))
            row {
                AnswerPill(title: StarWords.addIt, gold: false, identifier: "stars.card.add", action: add)
                if state == .quiet {
                    AnswerPill(title: tr("取消标记", "Take it back", "Batalkan"), gold: true, identifier: "stars.card.undo") { nothing(false) }
                } else {
                    AnswerPill(title: isToday ? StarWords.nothingToday : tr("没有花钱", "Nothing spent", "Tiada belanja"), gold: true, identifier: "stars.card.nothing") { nothing(true) }
                }
            }
        }
        .padding(22)
        .frame(maxWidth: 460)
        .background(IslandTheme.card, in: RoundedRectangle(cornerRadius: 34, style: .continuous))
        .padding(.horizontal, 12).padding(.bottom, 12)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("stars.card")
    }
}

/// A day's entries, opened from its star.
struct StarDayEntries: View {
    let day: Int
    @EnvironmentObject private var model: LedgerModel
    @Environment(\.locale) private var uiLocale
    var body: some View {
        let _ = uiLocale.identifier
        let ledger: Ledger = model.ledger
        let spent: [Expense] = ledger.expenses.filter { DayNumber.of($0.date) == day }.sorted { $0.date > $1.date }
        let earned: [IncomeEntry] = ledger.incomes.filter { DayNumber.of($0.date) == day }
        let moved: [BankTransfer] = ledger.bankTransfers.filter { DayNumber.of($0.date) == day }
        List {
            if !spent.isEmpty {
                Section {
                    ForEach(spent) { entry in
                        NavigationLink { ExpenseDetailView(id: entry.id, embeddedInNavigation: true) } label: { ExpenseRow(entry: entry, timeOnly: true) }
                    }
                }
            }
            if !earned.isEmpty {
                Section(tr("收入", "Income", "Pendapatan")) {
                    ForEach(earned) { entry in
                        LabeledContent(entry.source) { Text("+" + money(entry.cents)).foregroundStyle(IncomeStyle.tint).monospacedDigit() }
                    }
                }
            }
            if !moved.isEmpty {
                Section(tr("转账", "Transfers", "Pindahan")) {
                    ForEach(moved) { entry in
                        LabeledContent(entry.note.isEmpty ? tr("账户之间", "Between accounts", "Antara akaun") : entry.note) { Text(money(entry.cents)).monospacedDigit() }
                    }
                }
            }
            if spent.isEmpty && earned.isEmpty && moved.isEmpty {
                IslandEmptyState(title: tr("暂无记录", "No entries", "Tiada rekod"))
                    .listRowBackground(Color.clear)
            }
        }
        .yuejiListSurface()
        .navigationTitle(StarWords.fullDay(day)).navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - The figures of long runs

/// What a run of days has drawn in the sky so far, and what comes next: a sheet of the same night sky.
/// A tap on one that was reached plays it again. Pulled up, it also has the months' moons.
struct StarMomentsView: View {
    let days: WrittenDays
    let today: Int
    /// One of the moons was tapped.
    var open: (ShelfMonth) -> Void = { _ in }
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var uiLocale
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @State private var hops = 0
    /// The rings are drawn, all of them together, once the sheet is up.
    @State private var drawn = false
    /// The moons wax once they are seen.
    @State private var waxed = false
    private static let shown: [Int] = [7, 30, 50, 100, 200, 365]
    var body: some View {
        let _ = uiLocale.identifier
        let run: Int = days.run(on: today), best: Int = days.best(on: today)
        let next: Int? = DailyStars.milestones.first { $0 > run }
        ScrollView {
            VStack(spacing: 24) {
                VStack(spacing: 4) {
                    MoonFriend(mood: run > 0 ? .proud : .happy, size: 128, hops: hops)
                        .background { MoonGlow(size: 196) }
                        .padding(.bottom, 6)
                        .moonTap { hops += 1; Feedback.play(.moon) }
                    Text(StarWords.run(run)).font(.title2.weight(.bold)).foregroundStyle(Color.white).monospacedDigit()
                    if let next {
                        Text(tr("再 \(next - run) 天就到 \(next) 天", LocalizedPhrase("\(next - run) days to go until \(next)"), "\(next - run) hari lagi untuk mencapai \(next)"))
                            .font(.subheadline).foregroundStyle(MilestoneSky.words).monospacedDigit()
                    }
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 14, alignment: .top)], spacing: 18) {
                    ForEach(Self.shown, id: \.self) { goal in medal(goal, run: run, reached: best >= goal) }
                }
                shelf
            }
            .padding(.horizontal, 20).padding(.top, 34).padding(.bottom, 20)
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize)
        .overlay(alignment: .top) {
            Capsule().fill(Color.white.opacity(0.34)).frame(width: 36, height: 5).padding(.top, 6)
                .allowsHitTesting(false).accessibilityHidden(true)
        }
        .overlay(alignment: .topTrailing) {
            Button { dismiss() } label: {
                Image(systemName: "xmark").font(.footnote.weight(.bold)).foregroundStyle(Color.white.opacity(0.86))
                    .dynamicTypeSize(...DynamicTypeSize.xLarge)
                    .frame(width: 32, height: 32).background(Color.white.opacity(0.16), in: Circle())
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .padding(10)
            .accessibilityLabel(tr("关闭", "Close", "Tutup"))
        }
        // A night sky is dark whatever the page is.
        .environment(\.colorScheme, .dark)
        .accessibilityIdentifier("stars.moments")
        // Both rows of figures fit, and the first moons rise over its lower edge; it is pulled up to see them all.
        .presentationDetents([.height(592), .large])
        .modifier(NightSheet())
        .task {
            guard !reduceMotion else { drawn = true; return }
            do { try await Task.sleep(for: .milliseconds(380)) } catch { return }
            hops += 1
            withAnimation(ElegantMotion.allowed(.easeOut(duration: 1.1))) { drawn = true }
        }
    }
    private var shelf: some View {
        let months: [ShelfMonth] = ShelfMonth.shelf(days, today: today)
        return MoonShelf(months: months, waxed: waxed) { month in
            FeedbackHaptics.selection()
            dismiss()
            open(month)
        }
        .padding(.top, 10)
        // Not yet while only their upper edge peeks in.
        .onGeometryChange(for: Bool.self) { geometry in
            geometry.frame(in: .global).minY < UIScreen.main.bounds.height - 140
        } action: { seen in
            guard seen, !waxed else { return }
            waxed = true
            guard !reduceMotion, months.contains(where: \.full) else { return }
            Task {
                try? await Task.sleep(for: .seconds(1))
                FeedbackHaptics.play(.tick(0.4))
            }
        }
    }
    private func medal(_ goal: Int, run: Int, reached: Bool) -> some View {
        Button {
            guard reached else { return }
            dismiss()
            DailyStars.shared.replay(goal)
        } label: {
            VStack(spacing: 8) {
                StarMedal(days: goal, reached: reached, part: Double(min(run, goal)) / Double(goal), drawn: drawn)
                    .frame(width: 92, height: 92)
                Text(tr("\(goal) 天", LocalizedPhrase("\(goal) days"), "\(goal) hari"))
                    .font(.subheadline.weight(.semibold)).monospacedDigit()
                    .foregroundStyle(reached ? Color.white : MilestoneSky.words.opacity(0.8))
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(TilePressStyle())
        .disabled(!reached)
        .accessibilityLabel(tr("\(goal) 天", LocalizedPhrase("\(goal) days"), "\(goal) hari"))
        .accessibilityValue(reached ? tr("已达成", "Reached", "Dicapai") : tr("还没达成", "Not yet", "Belum lagi"))
        .accessibilityHint(reached ? tr("再看一次", "Plays it again", "Mainkan semula") : "")
    }
}

/// The night behind that sheet: lightest where the moon stands, with far stars down to where the words begin.
struct MomentsSky: View {
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    var body: some View {
        ZStack {
            Canvas { context, size in
                context.fill(Path(CGRect(origin: .zero, size: size)),
                             with: .radialGradient(Gradient(colors: MilestoneSky.colors), center: CGPoint(x: size.width / 2, y: 100), startRadius: 0, endRadius: 520))
            }
            TimelineView(.animation(minimumInterval: 1.0 / 20, paused: reduceMotion)) { moment in
                let time: Double = reduceMotion ? 9 : moment.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1_000)
                Canvas { context, size in MilestoneSky.dust(time: time, words: 176, in: context, size: size) }
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}
/// It lies on that sky in the system's own shape. The system's handle is made for pale sheets and can't be seen on it.
private struct NightSheet: ViewModifier {
    @ViewBuilder func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.presentationDragIndicator(.hidden).presentationBackground { MomentsSky() }
        } else {
            content.presentationDragIndicator(.hidden).presentationCornerRadius(28).presentationBackground { MomentsSky() }
        }
    }
}

/// A run's figure in gold within a full ring; pale, with a star on its way round, until it is reached.
private struct StarMedal: View {
    let days: Int
    let reached: Bool
    /// How much of the way the present run has come, 0–1.
    let part: Double
    /// Whether its ring has been drawn.
    let drawn: Bool
    var body: some View {
        let figure = StarFigure(days: min(days, 120))
        let way: Double = !drawn ? 0 : (reached ? 1 : part)
        ZStack {
            if reached {
                Circle().fill(RadialGradient(colors: [Color(red: 78 / 255, green: 116 / 255, blue: 226 / 255), Color(red: 26 / 255, green: 48 / 255, blue: 138 / 255)],
                                             center: UnitPoint(x: 0.4, y: 0.3), startRadius: 0, endRadius: 70))
            } else {
                Circle().fill(Color.white.opacity(0.06))
            }
            Circle().stroke(Color.white.opacity(0.14), lineWidth: 4).padding(2)
            Circle().trim(from: 0, to: way).stroke(StarGold.middle, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                .rotationEffect(.degrees(-90)).padding(2)
            if !reached {
                GoldStar().frame(width: 16, height: 18).rotationEffect(.degrees(-360 * way))
                    .offset(y: -44).rotationEffect(.degrees(360 * way))
            }
            Canvas { context, size in
                let scale: CGFloat = size.width / 402
                let middle = CGPoint(x: size.width / 2, y: size.height / 2)
                func place(_ index: Int) -> CGPoint {
                    CGPoint(x: middle.x + figure.places[index].x * scale * 1.1, y: middle.y + figure.places[index].y * scale * 1.1)
                }
                if figure.lines.count > 1 {
                    var line = Path()
                    line.move(to: place(figure.lines[0]))
                    for index in figure.lines.dropFirst() { line.addLine(to: place(index)) }
                    context.stroke(line, with: .color(reached ? StarGold.middle.opacity(0.6) : Color.white.opacity(0.2)), lineWidth: 1)
                }
                for index in figure.places.indices {
                    let size: CGFloat = max(4.2, figure.star * scale * (figure.stays ? 2.2 : 1.35))
                    if reached {
                        StarGold.draw(in: context, at: place(index), size: size)
                    } else {
                        let at: CGPoint = place(index)
                        context.fill(Path(ellipseIn: CGRect(x: at.x - size / 5, y: at.y - size / 5, width: size / 2.5, height: size / 2.5)),
                                     with: .color(Color.white.opacity(0.42)))
                    }
                }
            }
        }
        .accessibilityHidden(true)
    }
}
