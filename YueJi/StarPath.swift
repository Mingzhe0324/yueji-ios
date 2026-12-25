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
        height = y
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
}

/// One smooth line through points in turn.
struct StarRoad: Shape {
    let points: [CGPoint]
    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard let first = points.first else { return path }
        path.move(to: first)
        for index in 1..<max(1, points.count) {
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
    @State private var month = Date()
    @State private var now = Date()
    /// What the page shows. A day just filled in joins the others a moment later, so that it is seen to.
    @State private var shown: WrittenDays?
    /// The day whose card is open.
    @State private var asked: Int?
    @State private var writing: DayToWrite?
    @State private var opened: Int?
    @State private var showingMoments = false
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
                        monthMoon.padding(.top, 34).padding(.bottom, 46)
                    }
                    .id("top")
                }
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
            StarMomentsView(days: model.writtenDays, today: today)
                .presentationDetents([.medium, .large]).yuejiSheetSurface()
        }
        .onAppear { if shown == nil { shown = model.writtenDays } }
        .onChange(of: model.writtenDays) { _, fresh in join(fresh) }
        .onChange(of: writing?.number) { _, open in if open == nil { join(model.writtenDays) } }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in now = Date() }
    }

    // MARK: Above and below the path

    private var header: some View {
        VStack(spacing: 6) {
            MonthPicker(month: $month, latest: now)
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

    // MARK: The path

    private func trail(_ plan: StarPathPlan, width: CGFloat) -> some View {
        let middle: CGFloat = width / 2
        return ZStack(alignment: .topLeading) {
            StarRoad(points: plan.days.map(\.place))
                .stroke(StarPathStyle.road, style: StrokeStyle(lineWidth: 16, lineCap: .round, lineJoin: .round))
            ForEach(plan.runs { star($0).earned }, id: \.first?.number) { run in
                StarRoad(points: run.map(\.place))
                    .trim(from: 0, to: drawn)
                    .stroke(StarGold.thread, style: StrokeStyle(lineWidth: 7, lineCap: .round, lineJoin: .round))
                    .transition(.opacity)
            }
            ForEach(plan.weeks) { week in
                banner(week).padding(.horizontal, 16).offset(y: week.top)
            }
            ForEach(plan.days) { day in
                let state: DayStar = star(day.number)
                PathDay(day: day, state: state, isToday: day.number == today, lit: !isThisMonth || arrived || day.number <= lit,
                        beat: beats[day.number] ?? 0, spent: hidden ? nil : spending[day.number], leading: day.place.x >= middle, width: width) {
                    tap(day.number, state)
                }
            }
            if isThisMonth { companion(plan, width: width) }
            // Where the page is scrolled to.
            ruler(plan)
        }
        .frame(width: width, height: plan.height, alignment: .topLeading)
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
    private func companion(_ plan: StarPathPlan, width: CGFloat) -> some View {
        let size: CGFloat = 92
        let past: [StarPathPlan.Day] = plan.days.filter { $0.number <= today }
        var places: [CGPoint] = past.map { CGPoint(x: $0.place.x, y: $0.place.y - ($0.number == today ? 76 : 68)) }
        if let last = past.last {
            let left: Bool = last.place.x > width / 2
            places.append(CGPoint(x: left ? 14 + size / 2 : width - 14 - size / 2, y: last.place.y - 82))
        }
        return MoonFriend(mood: mood, size: size, hops: hops, high: 0.8,
                          look: arrived && star(today) == .open ? CGPoint(x: (past.last?.place.x ?? 0) > width / 2 ? 9 : -9, y: 8) : .zero)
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
            // The page itself is still sliding in.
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
            beats[filled, default: 0] += 1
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
    /// Its words stand before it, when it is on the right half of the page.
    let leading: Bool
    let width: CGFloat
    let tap: () -> Void
    @Environment(\.locale) private var uiLocale
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @Environment(\.ambientActive) private var active
    @State private var calling = false

    private var disc: CGFloat { state == .ahead ? 46 : (isToday ? 80 : 64) }
    var body: some View {
        let _ = uiLocale.identifier
        if state == .ahead {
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
                .accessibilityLabel(StarWords.fullDay(day.number))
                .accessibilityValue(note)
                .accessibilityIdentifier("stars.day." + String(DayNumber.parts(day.number).day))
                .position(day.place)
            words
        }
    }
    private var face: some View {
        ZStack {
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
                        .overlay { SparkBurst(beat: beat, reach: 46) }
                } else {
                    DayStarMark(state: lit || state == .open ? state : .ahead, width: isToday ? 48 : 38, beat: beat)
                }
            }
        }
        .frame(width: disc, height: disc)
        .contentShape(Circle())
        .background { if isToday { ring } }
    }
    /// Today is ringed in gold.
    private var ring: some View {
        let moves: Bool = calling && active && !reduceMotion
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
        let away: CGFloat = disc / 2 + (isToday ? 16 : 12)
        let room: CGFloat = max(40, leading ? day.place.x - away - 16 : width - 16 - day.place.x - away)
        return VStack(alignment: leading ? .trailing : .leading, spacing: 1) {
            Text(isToday ? tr("今天", "Today", "Hari ini") : StarWords.shortDay(day.number)).font(.subheadline.weight(.bold))
            Text(note).font(.footnote).foregroundStyle(.secondary).monospacedDigit()
        }
        .lineLimit(1).minimumScaleFactor(0.7)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .contentShape(Rectangle())
        .onTapGesture(perform: tap)
        .accessibilityHidden(true)
        .frame(width: room, alignment: leading ? .trailing : .leading)
        .position(x: leading ? day.place.x - away - room / 2 : day.place.x + away + room / 2, y: day.place.y)
    }
    private var note: String {
        switch state {
        case .written:
            if let spent, spent != 0 { return money(spent) }
            return tr("已记", "Written down", "Dicatat")
        case .quiet: return tr("没有花钱", "Nothing spent", "Tiada belanja")
        case .open: return tr("还没记", "Not yet", "Belum lagi")
        case .missing: return tr("漏了", "Missing", "Tertinggal")
        case .ahead: return ""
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
private struct StarDayEntries: View {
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
                Text(tr("暂无记录", "No entries", "Tiada rekod")).foregroundStyle(.secondary)
            }
        }
        .yuejiListSurface()
        .navigationTitle(StarWords.fullDay(day)).navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - The figures of long runs

/// What a run of days has drawn in the sky so far, and what comes next. A tap on one that was reached plays it again.
struct StarMomentsView: View {
    let days: WrittenDays
    let today: Int
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var uiLocale
    @State private var hops = 0
    private static let shown: [Int] = [7, 30, 50, 100, 200, 365]
    var body: some View {
        let _ = uiLocale.identifier
        let run: Int = days.run(on: today), best: Int = days.best(on: today)
        let next: Int? = DailyStars.milestones.first { $0 > run }
        ScrollView {
            VStack(spacing: 22) {
                VStack(spacing: 4) {
                    MoonFriend(mood: run > 0 ? .proud : .happy, size: 132, hops: hops)
                        .background { MoonGlow(size: 176) }
                        .padding(.bottom, 6)
                        .moonTap { hops += 1; Feedback.play(.moon) }
                    Text(StarWords.run(run)).font(.title2.weight(.bold)).monospacedDigit()
                    if let next {
                        Text(tr("再 \(next - run) 天就到 \(next) 天", LocalizedPhrase("\(next - run) days to go until \(next)"), "\(next - run) hari lagi untuk mencapai \(next)"))
                            .font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
                    }
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 14, alignment: .top)], spacing: 18) {
                    ForEach(Self.shown, id: \.self) { goal in medal(goal, run: run, reached: best >= goal) }
                }
            }
            .padding(.horizontal, 20).padding(.top, 30).padding(.bottom, 24)
        }
        .overlay(alignment: .topTrailing) {
            Button { dismiss() } label: {
                Image(systemName: "xmark").font(.footnote.weight(.bold)).foregroundStyle(.secondary)
                    .frame(width: 32, height: 32).background(Color.primary.opacity(0.07), in: Circle())
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .padding(10)
            .accessibilityLabel(tr("关闭", "Close", "Tutup"))
        }
        .accessibilityIdentifier("stars.moments")
    }
    private func medal(_ goal: Int, run: Int, reached: Bool) -> some View {
        Button {
            guard reached else { return }
            dismiss()
            DailyStars.shared.replay(goal)
        } label: {
            VStack(spacing: 8) {
                StarMedal(days: goal, reached: reached, part: Double(min(run, goal)) / Double(goal))
                    .frame(width: 92, height: 92)
                Text(tr("\(goal) 天", LocalizedPhrase("\(goal) days"), "\(goal) hari"))
                    .font(.subheadline.weight(.semibold)).monospacedDigit()
                    .foregroundStyle(reached ? Color.primary : Color.secondary)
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

/// A small round of night sky with a run's figure in gold; pale, with the way there drawn around it, until it is reached.
private struct StarMedal: View {
    let days: Int
    let reached: Bool
    /// How much of the way the present run has come, 0–1.
    let part: Double
    var body: some View {
        let figure = StarFigure(days: min(days, 120))
        ZStack {
            if reached {
                Circle().fill(RadialGradient(colors: [Color(red: 44 / 255, green: 78 / 255, blue: 186 / 255), Color(red: 9 / 255, green: 21 / 255, blue: 80 / 255)],
                                             center: UnitPoint(x: 0.4, y: 0.3), startRadius: 0, endRadius: 70))
            } else {
                Circle().fill(Color.primary.opacity(0.06))
                Circle().stroke(Color.primary.opacity(0.08), lineWidth: 4).padding(2)
                Circle().trim(from: 0, to: part).stroke(StarGold.middle, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    .rotationEffect(.degrees(-90)).padding(2)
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
                    context.stroke(line, with: .color(reached ? StarGold.middle.opacity(0.6) : Color.primary.opacity(0.16)), lineWidth: 1)
                }
                for index in figure.places.indices {
                    let size: CGFloat = max(4.2, figure.star * scale * (figure.stays ? 2.2 : 1.35))
                    if reached {
                        StarGold.draw(in: context, at: place(index), size: size)
                    } else {
                        let at: CGPoint = place(index)
                        context.fill(Path(ellipseIn: CGRect(x: at.x - size / 5, y: at.y - size / 5, width: size / 2.5, height: size / 2.5)),
                                     with: .color(Color.primary.opacity(0.24)))
                    }
                }
            }
        }
        .accessibilityHidden(true)
    }
}
