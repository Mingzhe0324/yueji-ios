import SwiftUI

/// One question a day, and a star for each day that is written down. A day is written down once it has an entry, or once
/// the person says that nothing was spent; what a schedule posts by itself doesn't count. The days in a row are worked
/// out from the ledger each time, so they are there from the first day and a missing day can still be filled in.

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

// MARK: - Which days are written down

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

struct WrittenDays: Equatable {
    /// Days with an entry somebody made, or a payment made.
    private(set) var entries: Set<Int>
    /// Days marked "nothing spent".
    private(set) var quiet: Set<Int>

    init(entries: Set<Int> = [], quiet: Set<Int> = []) {
        self.entries = entries
        self.quiet = quiet
    }
    init(ledger: Ledger, zone: TimeZone = .current) {
        var found: Set<Int> = []
        // What a schedule posts by itself says nothing about the day.
        for entry in ledger.expenses where entry.recurringKey == nil { found.insert(DayNumber.of(entry.date, zone: zone)) }
        for entry in ledger.incomes { found.insert(DayNumber.of(entry.date, zone: zone)) }
        for entry in ledger.bankTransfers { found.insert(DayNumber.of(entry.date, zone: zone)) }
        entries = found
        quiet = Set((ledger.quietDays ?? []).compactMap(DayNumber.number))
    }

    func has(_ day: Int) -> Bool { entries.contains(day) || quiet.contains(day) }

    /// Days in a row up to today. While today is still open the run stands where yesterday left it.
    func run(on today: Int) -> Int {
        var day: Int = has(today) ? today : today - 1
        var count = 0
        while has(day) {
            count += 1
            day -= 1
        }
        return count
    }
    /// The longest run there has been, up to today.
    func best(on today: Int) -> Int {
        let all: Set<Int> = entries.union(quiet).filter { $0 <= today }
        var longest = 0
        for day in all where !all.contains(day - 1) {
            var length = 1
            while all.contains(day + length) { length += 1 }
            longest = max(longest, length)
        }
        return longest
    }
    func star(_ day: Int, today: Int) -> DayStar {
        guard day <= today else { return .ahead }
        if entries.contains(day) { return .written }
        if quiet.contains(day) { return .quiet }
        return day == today ? .open : .missing
    }
    /// The seven days of today's week.
    func week(of today: Int, firstWeekday: Int = Calendar.app.firstWeekday) -> [DayStar] {
        let start: Int = DayNumber.weekStart(today, firstWeekday: firstWeekday)
        return (0..<7).map { star(start + $0, today: today) }
    }
}

extension Ledger {
    /// Says that nothing was spent on a day, or takes it back.
    mutating func setQuiet(_ day: Int, _ quiet: Bool) {
        var days: Set<String> = quietDays ?? []
        if quiet { days.insert(DayNumber.text(day)) } else { days.remove(DayNumber.text(day)) }
        quietDays = days
    }
    func validateQuietDays() throws {
        guard let quietDays else { return }
        guard quietDays.count <= 5_000, quietDays.allSatisfy({ DayNumber.number($0) != nil }) else {
            throw LedgerError.invalid("Invalid days without spending")
        }
    }
}

// MARK: - Its words

enum StarWords {
    static func run(_ days: Int) -> String {
        tr("连续 \(days) 天", LocalizedPhrase("\(days) days in a row"), "\(days) hari berturut-turut")
    }
    /// The line under it on the day's card.
    static func cheer(run: Int, best: Bool, today: Int) -> String {
        if run <= 1 { return tr("新的开始，明天见！", "A new run begins. See you tomorrow!", "Permulaan baharu. Jumpa esok!") }
        if best && run > 3 { return tr("你最长的一次！", "Your longest yet!", "Yang terpanjang setakat ini!") }
        let since: String = day(today - run + 1)
        return tr("从\(since)起，一天都没漏。", LocalizedPhrase("Nothing is missing since \(since)."), "Tiada yang tertinggal sejak \(since).")
    }
    /// "13 December".
    static func day(_ number: Int) -> String { DayNumber.noon(number).appFormatted(Date.FormatStyle().day().month(.wide)) }
    /// "Saturday, 12 December".
    static func fullDay(_ number: Int) -> String {
        DayNumber.noon(number).appFormatted(Date.FormatStyle().weekday(.wide).day().month(.wide))
    }
    /// "Sat 12".
    static func shortDay(_ number: Int) -> String {
        DayNumber.noon(number).appFormatted(Date.FormatStyle().weekday(.abbreviated)) + " " + String(DayNumber.parts(number).day)
    }
    /// One letter for each day of the week, from the calendar's first.
    static func letters(firstWeekday: Int = Calendar.app.firstWeekday) -> [String] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: AppLanguage.localeID)
        let symbols: [String] = calendar.veryShortStandaloneWeekdaySymbols
        guard symbols.count == 7 else { return Array(repeating: "", count: 7) }
        return (0..<7).map { symbols[(firstWeekday - 1 + $0) % 7] }
    }
    static var nothingToday: String { tr("今天没花", "Nothing today", "Tiada hari ini") }
    static var addIt: String { tr("记一笔", "Add it", "Tambah") }
    static var question: String { tr("今天花钱了吗？", "Did you spend anything today?", "Ada belanja hari ini?") }
}

// MARK: - What is being told

/// Today has just been completed: what its card shows.
struct DayDone: Identifiable, Equatable {
    let today: Int
    /// Days in a row before today's star and with it.
    let before: Int
    let run: Int
    /// The longest there has been.
    let best: Bool
    /// The week as it was, today still open.
    let week: [DayStar]
    /// Which of the seven is today.
    let place: Int
    var id: Int { today }

    /// On its card the week's stars are plucked one after another, so many seconds apart, and today's lands a little after.
    static let step: Double = 0.085
    static func lands(after stars: Int) -> Double { step * Double(stars) + 0.13 }

    init(days: WrittenDays, today: Int, firstWeekday: Int = Calendar.app.firstWeekday) {
        self.today = today
        run = days.run(on: today)
        before = max(0, run - 1)
        var earlier: Set<Int> = days.entries.union(days.quiet)
        earlier.remove(today)
        best = run > WrittenDays(entries: earlier).best(on: today)
        place = today - DayNumber.weekStart(today, firstWeekday: firstWeekday)
        var stars: [DayStar] = days.week(of: today, firstWeekday: firstWeekday)
        if stars.indices.contains(place) { stars[place] = .open }
        week = stars
    }
}

/// Tells a day's star once, when the day is completed in front of the person: first the entry's own star and chime, then
/// the day's card, then the star in the week. Never over an open page, and each day once.
@MainActor final class DailyStars: ObservableObject {
    static let shared = DailyStars()
    nonisolated static let settingKey = "dailyStar"
    nonisolated static var enabled: Bool { UserDefaults.standard.object(forKey: settingKey) as? Bool ?? true }
    private static let seenKey = "dailyStar.seen.v1"
    private static let reachedKey = "dailyStar.reached.v1"
    /// Runs worth stopping for.
    nonisolated static let milestones: [Int] = [7, 30, 50, 100, 200, 365, 500, 1_000]

    /// Today is written down, but its star is still on its way: the page shows the day as open until it lands.
    @Published private(set) var holding = false
    /// Goes up as today's star lands in the week.
    @Published private(set) var landings = 0
    @Published var card: DayDone?
    @Published private(set) var milestone: Int?

    private var known: (day: Int, written: Bool)?
    /// When the app last came to the front. What was recorded while it was away arrives a moment later.
    private var came: Double = 0
    private var telling: Task<Void, Never>?
    private var joining: Task<Void, Never>?
    private var seen: Int { UserDefaults.standard.integer(forKey: Self.seenKey) }

    /// Whether the page still shows today as open: nothing is written down yet, or its star has not landed.
    func isOpen(_ days: WrittenDays, today: Int, sample: Bool = false) -> Bool {
        guard days.has(today) else { return true }
        return !sample && (holding || seen < today)
    }

    /// The app has come to the front, or left it.
    func front(_ here: Bool) {
        came = here ? ProcessInfo.processInfo.systemUptime : 0
        if !here { known = nil }
    }
    /// The ledger or the day has changed. `free` says whether the main screen is uncovered.
    func look(at days: WrittenDays, today: Int, free: @escaping @MainActor () -> Bool) {
        let written: Bool = days.has(today)
        let before = known
        known = (today, written)
        guard Self.enabled else { return }
        guard written else {
            // The entry was taken back before its star arrived.
            if holding && card == nil && milestone == nil { telling?.cancel(); holding = false }
            return
        }
        guard seen < today else { return }
        UserDefaults.standard.set(today, forKey: Self.seenKey)
        holding = true
        // Recorded while the app was away: the star is simply seen to land.
        let away: Bool = ProcessInfo.processInfo.systemUptime - came < 2.5
        guard let before, !away, !(before.day == today && before.written) else { landLater(); return }
        tell(DayDone(days: days, today: today), free: free)
    }
    private func landLater() {
        telling?.cancel()
        telling = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.9))
            guard !Task.isCancelled else { return }
            self?.land()
        }
    }
    private func tell(_ done: DayDone, free: @escaping @MainActor () -> Bool) {
        telling?.cancel()
        telling = Task { [weak self] in
            // Long enough to know whether a star carries the entry to the total; then a breath after its chime.
            try? await Task.sleep(for: .milliseconds(140))
            await withCheckedContinuation { (told: CheckedContinuation<Void, Never>) in
                ArrivalCue.shared.follow { told.resume() }
            }
            var patience = 60
            while !free() && patience > 0 && !Task.isCancelled {
                patience -= 1
                try? await Task.sleep(for: .milliseconds(120))
            }
            guard let self, !Task.isCancelled else { return }
            guard free() else { self.land(); return }
            if let reached = Self.crossed(from: done.before, to: done.run), self.firstTime(reached, start: done.today - done.run + 1) {
                self.milestone = reached
            } else {
                self.card = done
            }
        }
    }
    /// The largest milestone passed on the way.
    nonisolated static func crossed(from before: Int, to after: Int) -> Int? {
        milestones.last { $0 > before && $0 <= after }
    }
    /// Each milestone once for a run, which is known by its first day.
    private func firstTime(_ reached: Int, start: Int) -> Bool {
        var told: [String: Int] = UserDefaults.standard.dictionary(forKey: Self.reachedKey) as? [String: Int] ?? [:]
        guard told[String(reached)] != start else { return false }
        told[String(reached)] = start
        UserDefaults.standard.set(told, forKey: Self.reachedKey)
        return true
    }
    /// A missing day was filled in and the runs on either side of it joined: worth a milestone if one was passed.
    func joined(from before: Int, to after: Int, today: Int) {
        guard Self.enabled, let reached = Self.crossed(from: before, to: after), firstTime(reached, start: today - after + 1) else { return }
        joining?.cancel()
        joining = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.2))
            guard !Task.isCancelled else { return }
            self?.milestone = reached
        }
    }
    /// Plays a run's figure once more, or shows it from Settings.
    func replay(_ days: Int) {
        joining?.cancel()
        joining = Task { [weak self] in
            // The sheet it was asked from goes first.
            try? await Task.sleep(for: .milliseconds(420))
            guard !Task.isCancelled else { return }
            self?.milestone = days
        }
    }
    func closeCard() {
        guard card != nil else { return }
        card = nil
        land()
    }
    func closeMilestone() {
        guard milestone != nil else { return }
        milestone = nil
        land()
    }
    private func land() {
        guard holding else { return }
        // The day's card changes from its question to its figures, and its row with it.
        withAnimation(ElegantMotion.allowed(YueJiMotion.rows)) { holding = false }
        landings += 1
        FeedbackSounds.shared.play(.landed)
        FeedbackHaptics.play(.landed)
        MoonHeart.shared.feel(.proud, for: 2)
    }
}

/// Lets the day's star know when the ledger or the day has changed, or the app has come to the front.
struct StarKeeper: ViewModifier {
    @EnvironmentObject private var model: LedgerModel
    /// The app is in front and its opening is over.
    let front: Bool
    private struct Look: Equatable { let revision: Int; let front: Bool }
    func body(content: Content) -> some View {
        content
            .onChange(of: front, initial: true) { _, here in DailyStars.shared.front(here) }
            .onChange(of: Look(revision: model.ledgerRevision, front: front), initial: true) { _, _ in
                guard front, model.loaded, !model.isPreview else { return }
                let model: LedgerModel = self.model
                DailyStars.shared.look(at: model.writtenDays, today: DayNumber.of(Date())) {
                    // No page over the main screen, and no opening still going away.
                    model.feedbackOwners.isVisible(nil) && !MoonStage.shared.moonFlying && UIApplication.shared.applicationState == .active
                }
            }
    }
}

extension LedgerModel {
    /// Worked out once per ledger change and day.
    var writtenDays: WrittenDays {
        DerivedCache.shared.value("stars.days", revision: ledgerRevision) { WrittenDays(ledger: ledger) }
    }
}

// MARK: - A week of stars

/// One day's star: gold once it is earned, outlined and waiting today, pale otherwise.
struct DayStarMark: View {
    let state: DayStar
    /// Its width; it is a little taller.
    var width: CGFloat = 26
    /// Goes up when it has just been earned, for its sparks.
    var beat = 0
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @Environment(\.ambientActive) private var active
    @State private var waiting = false
    var body: some View {
        let height: CGFloat = width * 1.13
        let calling: Bool = waiting && state == .open && active && !reduceMotion && !UserDefaults.standard.bool(forKey: "previewStill")
        ZStack {
            StarShape().fill(state == .open ? StarGold.wash.opacity(0.75) : Color.primary.opacity(0.08))
                .overlay { if state == .open { StarShape().stroke(StarGold.edge, lineWidth: max(1.2, width * 0.05)) } }
                .animation(calling ? .easeInOut(duration: 1.1).repeatForever(autoreverses: true) : .smooth(duration: 0.3)) {
                    $0.scaleEffect(calling ? 1.13 : 1).rotationEffect(.degrees(calling ? 6 : 0))
                }
                .opacity(state.earned ? 0 : 1)
            GoldStar()
                .scaleEffect(state.earned ? 1 : 0.05)
                .rotationEffect(.degrees(state.earned ? 0 : -70))
                .opacity(state.earned ? 1 : 0)
                .animation(reduceMotion ? nil : .spring(duration: 0.55, bounce: 0.46), value: state.earned)
        }
        .frame(width: width, height: height)
        .overlay { SparkBurst(beat: beat, reach: width * 1.15) }
        .accessibilityHidden(true)
        .task {
            // After the page has settled, so only this grows and shrinks.
            do { try await Task.sleep(for: .milliseconds(700)) } catch { return }
            waiting = true
        }
        .onDisappear { waiting = false }
    }
}

/// The seven days of a week, tied together by a gold thread where they follow one another.
struct WeekStars: View {
    let week: [DayStar]
    /// Which of them is today.
    let place: Int
    var width: CGFloat = 26
    /// The one being plucked just now, on the day's card.
    var plucked: Int? = nil
    /// Goes up when today's star has just been earned.
    var beat = 0
    @Environment(\.locale) private var uiLocale
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    var body: some View {
        let _ = uiLocale.identifier
        let letters: [String] = StarWords.letters()
        VStack(spacing: 4) {
            HStack(spacing: 0) {
                ForEach(0..<7, id: \.self) { index in
                    Text(letters[index])
                        .foregroundStyle(index == place ? Color.primary : Color.secondary)
                        .frame(maxWidth: .infinity)
                }
            }
            .font(.system(size: max(11, width * 0.4), weight: .semibold))
            HStack(spacing: 0) {
                ForEach(0..<7, id: \.self) { index in
                    let up: Bool = plucked == index
                    DayStarMark(state: week.indices.contains(index) ? week[index] : .ahead, width: width, beat: index == place ? beat : 0)
                        .scaleEffect(up ? 1.16 : 1)
                        .offset(y: up ? -8 : 0)
                        .animation(reduceMotion ? nil : .spring(duration: 0.26, bounce: 0.3), value: up)
                        .frame(maxWidth: .infinity)
                }
            }
            .background { thread }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("本周", "This week", "Minggu ini"))
        .accessibilityValue(tr("\(week.filter(\.earned).count) 天已记", LocalizedPhrase("\(week.filter(\.earned).count) days written down"), "\(week.filter(\.earned).count) hari dicatat"))
    }
    /// From the middle of one star to the middle of the next, when both are earned.
    private var thread: some View {
        GeometryReader { proxy in
            let step: CGFloat = proxy.size.width / 7
            ForEach(0..<6, id: \.self) { index in
                let tied: Bool = week.indices.contains(index + 1) && week[index].earned && week[index + 1].earned
                Capsule().fill(StarGold.thread)
                    .frame(width: step, height: max(3, width * 0.115))
                    .scaleEffect(x: tied ? 1 : 0.01, anchor: .leading)
                    .opacity(tied ? 1 : 0)
                    .animation(reduceMotion ? nil : .smooth(duration: 0.4), value: tied)
                    .position(x: step * (CGFloat(index) + 1), y: proxy.size.height / 2)
            }
        }
    }
}

// MARK: - Answering

/// One of the two answers to the day's question: soft and flat, as wide as its half of the card.
struct AnswerPill: View {
    let title: String
    /// Gold with the star, or blue with a plus.
    let gold: Bool
    var identifier: String = ""
    let action: () -> Void
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                if gold { GoldStar().frame(width: 16, height: 18) }
                else { Image(systemName: "plus").font(.subheadline.weight(.bold)) }
                Text(title).lineLimit(1).minimumScaleFactor(0.75)
            }
            .font(.callout.weight(.semibold))
            .foregroundStyle(gold ? StarGold.ink : IslandTheme.accent)
            .frame(maxWidth: .infinity, minHeight: 46)
            .padding(.horizontal, 10)
            .background(gold ? StarGold.wash : IslandTheme.accent.opacity(scheme == .dark ? 0.24 : 0.14), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(TilePressStyle())
        .accessibilityIdentifier(identifier)
    }
}

/// Days in a row, in the bar at the top. It opens the month as a path of stars.
struct StarChip: View {
    let days: WrittenDays
    let today: Int
    /// The guide's own ledger, which waits for nothing.
    var sample = false
    /// Goes up when the days in a row have just grown by more than today.
    var beat = 0
    let open: () -> Void
    @ObservedObject private var stars = DailyStars.shared
    @Environment(\.locale) private var uiLocale
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    /// The star that is still on its way isn't counted yet.
    private var shown: Int {
        let run: Int = days.run(on: today)
        return days.has(today) && stars.isOpen(days, today: today, sample: sample) ? max(0, run - 1) : run
    }
    var body: some View {
        let _ = uiLocale.identifier
        Button(action: open) {
            HStack(spacing: 5) {
                DayStarMark(state: shown > 0 ? .written : .open, width: 17)
                    .keyframeAnimator(initialValue: 1.0, trigger: reduceMotion ? 0 : stars.landings + beat) { (view, size: Double) in
                        view.scaleEffect(size)
                    } keyframes: { _ in
                        KeyframeTrack {
                            CubicKeyframe(1.42, duration: 0.16)
                            SpringKeyframe(1.0, duration: 0.6, spring: Spring(duration: 0.4, bounce: 0.5))
                        }
                    }
                Text(String(shown))
                    .font(.body.weight(.bold)).monospacedDigit()
                    .foregroundStyle(Color.primary)
                    .contentTransition(reduceMotion ? .identity : .numericText(value: Double(shown)))
                    .animation(reduceMotion ? nil : YueJiMotion.roll, value: shown)
            }
            .padding(.horizontal, 5)
            .fixedSize()
        }
        .accessibilityLabel(StarWords.run(shown))
        .accessibilityHint(tr("打开星星之路", "Opens the star path", "Buka laluan bintang"))
        .accessibilityIdentifier("overview.stars")
    }
}
