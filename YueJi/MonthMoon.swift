import SwiftUI

/// The Overview's moon and the bars beside it. The app's own smiling moon (MoonFriend.swift) lives beside the total: its
/// face says how the month is going, and the words under it how much of the month is left. Everything here honours Reduce
/// Motion and the Animations setting.

// MARK: - The moon of the month

/// The lit side of a moon, from new (0) to full (1), lit from the right: the limb's half circle closed by the
/// terminator, half an ellipse that narrows to a line at half moon and swells past it.
struct MoonLitSide: Shape {
    var fraction: Double
    var animatableData: Double {
        get { fraction }
        set { fraction = newValue }
    }
    func path(in rect: CGRect) -> Path {
        let lit: Double = min(max(fraction, 0), 1)
        var path = Path()
        guard lit > 0.001 else { return path }
        let r: CGFloat = min(rect.width, rect.height) / 2
        let c = CGPoint(x: rect.midX, y: rect.midY)
        // Where the terminator crosses the middle: on the lit limb at new moon, on the far one at full moon.
        let k: CGFloat = r * CGFloat(1 - 2 * lit)
        let bend: CGFloat = 0.5523
        path.move(to: CGPoint(x: c.x, y: c.y - r))
        path.addArc(center: c, radius: r, startAngle: .degrees(-90), endAngle: .degrees(90), clockwise: false)
        path.addCurve(to: CGPoint(x: c.x + k, y: c.y),
                      control1: CGPoint(x: c.x + k * bend, y: c.y + r), control2: CGPoint(x: c.x + k, y: c.y + r * bend))
        path.addCurve(to: CGPoint(x: c.x, y: c.y - r),
                      control1: CGPoint(x: c.x + k, y: c.y - r * bend), control2: CGPoint(x: c.x + k * bend, y: c.y - r))
        path.closeSubpath()
        return path
    }
}

/// The moon itself, from new (0) to full (1): photographs of the real one (NASA's Scientific Visualization Studio), its
/// light toned in the app's gold and coming from the lower left, like the crescent of the app's icon. By day the dark side
/// takes the sky's colour, by night it is midnight blue. Between two photographs one fades into the next, so it waxes
/// without a step.
struct MoonPhotograph: View, Animatable {
    static let phases = 32
    var phase: Double
    var animatableData: Double {
        get { phase }
        set { phase = newValue }
    }
    /// Which photographs a phase lies between, and how far along.
    static func place(_ phase: Double) -> (lower: Int, upper: Int, blend: Double) {
        let along: Double = min(max(phase, 0), 1) * Double(phases - 1)
        let lower: Int = min(Int(along), phases - 1)
        return (lower, min(lower + 1, phases - 1), along - Double(lower))
    }
    static func name(_ index: Int) -> String { "Moon/" + (index < 10 ? "0" : "") + String(index) }
    var body: some View {
        let place = Self.place(phase)
        ZStack {
            Image(Self.name(place.lower)).resizable()
            if place.blend > 0.001 { Image(Self.name(place.upper)).resizable().opacity(place.blend) }
        }
        .aspectRatio(1, contentMode: .fit)
        .clipShape(Circle())
        .accessibilityHidden(true)
    }
}

/// The app's moon beside the Overview's total, with the days left this month underneath, today included. How it looks says
/// something true about the month (`MoonMood.resting`). A tap makes it hop and tell one thing more; on any other month the
/// tap leads back to this one.
struct MonthMoonColumn: View {
    let month: Date
    let today: Date
    /// How it feels while nothing happens.
    var resting: MoonMood = .happy
    /// What it can tell, one thing for each tap.
    var facts: [MoonFact] = []
    /// Whether nothing lies over the page, so that it may speak first. Only for its one greeting.
    var mayGreet: () -> Bool = { false }
    /// Something it has to show, once: from mid-December the year's story, which then grows out of the moon.
    var offer: () -> MoonOffer? = { nil }
    var growth: Namespace.ID?
    let returnToThisMonth: () -> Void
    static let size: CGFloat = 112
    /// All of the glow is inside the column: a list row cuts off whatever leaves it.
    static let width: CGFloat = 120
    @Environment(\.locale) private var uiLocale
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @Environment(\.ambientActive) private var active
    @ObservedObject private var stage = MoonStage.shared
    @ObservedObject private var heart = MoonHeart.shared
    @State private var told = 0
    private var pace: BudgetPace { BudgetPace(spent: 0, budget: 0, month: month, now: today) }

    var body: some View {
        let _ = uiLocale.identifier
        let pace: BudgetPace = self.pace
        let back: String = tr("回到本月", "This month", "Bulan ini")
        // One view for every month, so the moon keeps its identity and only its face changes.
        VStack(spacing: 2) {
            MoonFriend(mood: heart.mood ?? resting, size: Self.size, hops: heart.hops, high: heart.high,
                       // A star with a saved entry is on its way: it follows it with its eyes.
                       look: stage.holding ? CGPoint(x: -11, y: 8) : .zero)
                .frame(width: Self.width, height: Self.width)
                .background { MoonGlow(size: Self.width) }
                .modifier(StageMark(spot: .moon))
                .modifier(SkyMoonMark())
                .modifier(MoonNearer())
                .modifier(StoryGrowth(growth: growth))
                // The opening's moon is still on its way here.
                .opacity(stage.moonFlying ? 0 : 1)
            ZStack {
                if pace.ongoing {
                    Text(Self.daysLeft(pace)).foregroundStyle(.secondary)
                        .contentTransition(.opacity)
                        .transition(.asymmetric(insertion: .opacity, removal: .identity))
                } else {
                    Text(back).foregroundStyle(.primary)
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .background(Color.primary.opacity(0.09), in: Capsule())
                        .transition(.asymmetric(insertion: reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.86)), removal: .identity))
                }
            }
            .font(.caption.weight(.semibold)).monospacedDigit()
            .lineLimit(1).fixedSize()
            .animation(reduceMotion ? nil : YueJiMotion.pop, value: pace.ongoing)
        }
        .frame(minWidth: Self.width)
        .contentShape(Rectangle())
        .onTapGesture { if pace.ongoing { tell() } else { returnToThisMonth() } }
        // Its words are drawn over the page, so they go when the moon moves or another page comes.
        .onGeometryChange(for: CGFloat.self, of: { $0.frame(in: .global).minY.rounded() }) { _ in heart.hush() }
        .onChange(of: active) { _, now in if !now { heart.hush() } }
        .onDisappear { heart.hush() }
        .task(id: Waking(active: active, ready: !facts.isEmpty)) { await greet() }
        .task(id: active) { await showSky() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(pace.ongoing ? Self.dayOfMonth(pace) + ". " + Self.daysLeft(pace) : back)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { if pace.ongoing { tell() } else { returnToThisMonth() } }
        .accessibilityIdentifier("overview.moon")
    }
    /// Once, in its first days awake, it speaks without being asked: otherwise nobody finds out that it can be tapped.
    static let greetedKey = "moon.greeted.v1"
    /// It speaks once the month's figures are there, or it would have nothing to offer yet.
    private struct Waking: Equatable { let active: Bool; let ready: Bool }
    private func greet() async {
        let first: Bool = DailyStars.enabled && !UserDefaults.standard.bool(forKey: Self.greetedKey)
        guard active, pace.ongoing, first || offer() != nil else { return }
        do { try await Task.sleep(for: .seconds(2.4)) } catch { return }
        // Not under the guide of a new start or the day's card, and not while the moon is still on its way or out of sight.
        while !(mayGreet() && !stage.moonFlying && !stage.holding && DailyStars.shared.card == nil && heart.words == nil && (stage.moonFrame?.minY ?? 0) > 60) {
            do { try await Task.sleep(for: .milliseconds(600)) } catch { return }
        }
        guard first else {
            guard let offer = offer() else { return }
            heart.feel(.cheer, for: 10)
            heart.hop()
            heart.sparkle()
            heart.say(offer.words, for: 10, offering: offer)
            if UIAccessibility.isVoiceOverRunning { UIAccessibility.post(notification: .announcement, argument: offer.words) }
            // Scrolled or tapped away at once, it hasn't been seen yet, and comes again next time.
            do { try await Task.sleep(for: .seconds(3)) } catch { return }
            if heart.offer != nil { offer.seen() }
            return
        }
        UserDefaults.standard.set(true, forKey: Self.greetedKey)
        heart.feel(.cheer, for: 4.4)
        heart.hop(0.8)
        heart.say(tr("我醒啦！点我一下。", "I'm awake! Tap me.", "Saya sudah bangun! Ketik saya."), for: 4.8)
    }
    /// The first time each day, what the sky has today comes out from behind the moon once, when nothing else is going on.
    private func showSky() async {
        guard active, SkyStage.shared.owesGreeting else { return }
        do { try await Task.sleep(for: .seconds(1.9)) } catch { return }
        while !(mayGreet() && !stage.moonFlying && !stage.holding && DailyStars.shared.card == nil && (stage.moonFrame?.minY ?? 0) > 60) {
            do { try await Task.sleep(for: .milliseconds(600)) } catch { return }
        }
        guard SkyStage.shared.owesGreeting else { return }
        SkyStage.shared.greet()
        if !reduceMotion { heart.hop(0.5) }
    }
    private func tell() {
        UserDefaults.standard.set(true, forKey: Self.greetedKey)
        guard heart.offer == nil else { heart.accept(); return }
        PreviewMarks.mark("appTap"); Feedback.play(.moon)
        // The sky answers too: it sways, and more of it comes out from behind the moon.
        SkyStage.shared.play()
        let fact: MoonFact = facts.isEmpty ? MoonFact(words: Self.dayOfMonth(pace) + ".", mood: .happy) : facts[told % facts.count]
        told += 1
        heart.feel(fact.mood == .happy ? .proud : fact.mood, for: 2.8)
        heart.hop(0.7)
        heart.say(fact.words)
        if UIAccessibility.isVoiceOverRunning { UIAccessibility.post(notification: .announcement, argument: fact.words) }
    }
    static func dayOfMonth(_ pace: BudgetPace) -> String {
        let day: Int = min(max(pace.daysPassed, 1), pace.days)
        return tr("第 \(day)/\(pace.days) 天", LocalizedPhrase("Day \(day) of \(pace.days)"), "Hari \(day)/\(pace.days)")
    }
    static func daysLeft(_ pace: BudgetPace) -> String {
        let days: Int = max(1, pace.days - pace.daysPassed + 1)
        if days == 1 { return tr("本月最后一天", "Last day", "Hari terakhir") }
        return tr("还剩 \(days) 天", LocalizedPhrase("\(days) days left"), "\(days) hari lagi")
    }
}

/// One true thing the moon can say when it is tapped, and how it feels about it.
struct MoonFact: Equatable {
    let words: String
    var mood: MoonMood = .happy

    /// What there is to say about a month: today's share, the day of the month, the days in a row, where the money went.
    /// No amounts while they are hidden.
    static func all(pace: BudgetPace, spent: Int, today: TodayBudget?, run: Int, top: (name: String, percent: Int)?, hidden: Bool) -> [MoonFact] {
        var facts: [MoonFact] = []
        if let today, !hidden {
            facts.append(today.over
                ? MoonFact(words: tr("今天超出了 \(money(-today.left))，明天会好的。", LocalizedPhrase("Today went \(money(-today.left)) over. Tomorrow will be better."), "Hari ini lebih \(money(-today.left)). Esok pasti lebih baik."), mood: .worried)
                : MoonFact(words: tr("今天还可以花 \(money(today.left))。", LocalizedPhrase("You can still spend \(money(today.left)) today."), "Anda masih boleh belanja \(money(today.left)) hari ini."), mood: .proud))
        }
        let day: String = MonthMoonColumn.dayOfMonth(pace) + tr("。", ".", ".")
        if spent > 0, pace.daysPassed > 0, !hidden {
            let each: String = money(spent / pace.daysPassed)
            facts.append(MoonFact(words: day + tr("平均每天 \(each)。", LocalizedPhrase(" \(each) a day so far."), " \(each) sehari setakat ini.")))
        } else {
            facts.append(MoonFact(words: day))
        }
        if run > 1 {
            facts.append(MoonFact(words: tr("连续 \(run) 天了，我都数着呢！", LocalizedPhrase("\(run) days in a row. I'm counting!"), "\(run) hari berturut-turut. Saya kira!"), mood: .cheer))
        } else {
            facts.append(MoonFact(words: tr("今天就是开始的好日子。", "Today is a good day to start.", "Hari ini hari yang baik untuk bermula."), mood: .cheer))
        }
        if let top, top.percent > 0 {
            facts.append(MoonFact(words: tr("这个月花最多的是\(top.name)：\(top.percent)%。", LocalizedPhrase("\(top.name) took the most this month: \(top.percent)%."), "\(top.name) paling banyak bulan ini: \(top.percent)%."), mood: .curious))
        }
        return facts
    }
}

extension MoonMood {
    /// How the moon feels about a month while nothing happens. `written` says whether today is written down.
    static func resting(_ pace: BudgetPace, hour: Int, written: Bool) -> MoonMood {
        guard pace.ongoing else {
            // A month still to come is asleep; one that kept to its budget makes the moon proud.
            guard pace.daysPassed > 0 else { return .sleepy }
            guard pace.budget > 0 else { return .happy }
            return pace.spent <= pace.budget ? .proud : .curious
        }
        if pace.budget > 0, pace.spent >= pace.budget || (pace.ahead && pace.used >= 0.8) { return .worried }
        if hour >= 23 || hour < 5 { return written ? .sleepy : .curious }
        // In the evening it wonders whether there is something to write down.
        return hour >= 20 && !written ? .curious : .happy
    }
}

/// Moonlight on haze, a soft gold ring of it around a moon.
struct MoonHalo: View {
    let size: CGFloat
    /// How far it reaches from the centre, in moon widths.
    var reach: CGFloat = 0.72
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let strong: Double = scheme == .dark ? 0.44 : 0.5
        Circle()
            .fill(RadialGradient(stops: [
                Gradient.Stop(color: MoonGold.glow.opacity(strong), location: 0),
                Gradient.Stop(color: MoonGold.glow.opacity(strong * 0.32), location: 0.45),
                Gradient.Stop(color: MoonGold.glow.opacity(0), location: 1),
            ], center: .center, startRadius: size * 0.47, endRadius: size * reach))
            .frame(width: size * reach * 2, height: size * reach * 2)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

// MARK: - The headline amount

/// The Overview's total: the ringgit in large type with the currency and sen smaller beside it, so the figure that
/// matters is read first and a long one still fits. Digits roll when it changes; it never counts up from zero.
struct HeroAmount: View {
    /// Nil while amounts are hidden.
    let cents: Int?
    let size: CGFloat
    /// The figure's own colour: a bank's card gives it the card's ink.
    var tint: Color = .primary
    /// The currency's ink, quieter than the figure; on a bank's card it keeps the card's own.
    var unit: Color = .secondary
    /// Off while a finger moves from figure to figure: digits still rolling can't be read.
    var rolls = true
    @Environment(\.locale) private var uiLocale
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    var body: some View {
        let _ = uiLocale.identifier
        let still: Bool = reduceMotion || !rolls
        Text(Self.styled(cents.map { money($0) } ?? DashboardView.maskedAmount, size: size, ink: unit))
            .foregroundStyle(tint)
            .contentTransition(still ? .identity : .numericText(value: Double(cents ?? 0)))
            .animation(still ? nil : YueJiMotion.roll, value: cents)
            // Only a lack of width may shrink the figure; a row that offers little height would otherwise shrink it too.
            .fixedSize(horizontal: false, vertical: true)
    }
    /// "RM 1,234.50" in three parts: everything before the figure, the ringgit, and the sen.
    static func parts(_ text: String) -> (unit: String, whole: String, fraction: String) {
        guard let first = text.firstIndex(where: { $0.isNumber || $0 == "•" }) else { return ("", text, "") }
        let unit = String(text[..<first])
        let figure = text[first...]
        guard let point = figure.lastIndex(of: ".") else { return (unit, String(figure), "") }
        return (unit, String(figure[..<point]), String(figure[point...]))
    }
    static func styled(_ text: String, size: CGFloat, ink: Color = .secondary) -> AttributedString {
        let split = parts(text)
        var unit = AttributedString(split.unit)
        unit.font = .system(size: size * 0.52, weight: .semibold)
        unit.foregroundColor = ink
        var whole = AttributedString(split.whole)
        // Hidden figures are smaller dots, level with the unit beside them.
        let masked: Bool = split.whole.hasPrefix("•")
        whole.font = .system(size: masked ? size * 0.62 : size, weight: .bold)
        var fraction = AttributedString(split.fraction)
        fraction.font = .system(size: size * 0.58, weight: .bold)
        guard masked else { return unit + whole + fraction }
        // No width, but the line keeps the height it has with a figure in it.
        var strut = AttributedString("\u{200B}")
        strut.font = .system(size: size, weight: .bold)
        return unit + whole + strut
    }
}

/// A page's figure that isn't money: "58 L" of 300 L, "5" of 8 days. The figure is large, what it is measured by quieter.
struct HeroCount: View {
    let figure: String
    let rest: String
    @ScaledMetric(relativeTo: .largeTitle) private var size: CGFloat = 40
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(figure).font(.system(size: size, weight: .bold)).monospacedDigit()
            Text(rest).font(.title3.weight(.semibold)).monospacedDigit().foregroundStyle(.secondary)
        }
        .lineLimit(1).minimumScaleFactor(0.6)
    }
}

/// What a record's own page opens with, centred like a contact: its tile, its name, the amount, and quiet lines about it.
struct RecordHero: View {
    let symbol: String
    let color: Color
    let title: String
    let cents: Int
    var lines: [String] = []
    @ScaledMetric(relativeTo: .largeTitle) private var size: CGFloat = 44
    var body: some View {
        VStack(spacing: 6) {
            IslandIconTile(symbol: symbol, color: color, size: 72).accessibilityHidden(true).padding(.bottom, 6)
            Text(title).font(.title3.weight(.semibold))
            HeroAmount(cents: cents, size: size).minimumScaleFactor(0.5).lineLimit(1)
            ForEach(lines, id: \.self) { line in Text(line).font(.subheadline).foregroundStyle(.secondary) }
        }
        .multilineTextAlignment(.center).frame(maxWidth: .infinity).padding(.vertical, 20)
    }
}

/// A page's one figure that matters, on the page itself: what it is, the amount in large type, and a line about it.
struct PageHeadline<Note: View>: View {
    let title: String
    /// Nil while amounts are hidden.
    let cents: Int?
    /// An amount in another currency, already written out.
    var amount: String? = nil
    @ViewBuilder let note: () -> Note
    @ScaledMetric(relativeTo: .largeTitle) private var size: CGFloat = 40
    var body: some View {
        // Below zero the sign and the unit turn red with the figure; in grey the minus would be missed.
        let below: Bool = (cents ?? 0) < 0
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if let amount {
                Text(HeroAmount.styled(amount, size: size)).minimumScaleFactor(0.5).lineLimit(1).accessibilityLabel(amount)
            } else {
                HeroAmount(cents: cents, size: size, tint: below ? IslandPalette.coral : .primary,
                           unit: below ? IslandPalette.coral : .secondary)
                    .minimumScaleFactor(0.5).lineLimit(1)
                    .accessibilityLabel(cents.map { money($0) } ?? tr("金额已隐藏", "Amount hidden", "Amaun disembunyikan"))
            }
            note()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
extension PageHeadline where Note == EmptyView {
    init(title: String, cents: Int?) { self.init(title: title, cents: cents) { EmptyView() } }
    init(title: String, amount: String) { self.init(title: title, cents: nil, amount: amount) { EmptyView() } }
}

// MARK: - Where the month went, in one bar

/// A month's categories for the Overview's bar: the five largest in their own colours, then everything else together in
/// grey, always last. "Others" is grey wherever it appears, so it joins the rest.
struct CategoryRibbonParts: Equatable {
    struct Part: Identifiable, Equatable {
        /// The category, or "" for everything else.
        let id: String
        let cents: Int
    }
    let parts: [Part]
    let total: Int
    static let shown = 5

    init(totals: [String: Int], others: String = "其他") {
        let spent = totals.filter { $0.value > 0 }
        total = spent.values.reduce(0, +)
        let named = spent.filter { $0.key != others }.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }
        var result: [Part] = named.prefix(Self.shown).map { Part(id: $0.key, cents: $0.value) }
        let rest: Int = named.dropFirst(Self.shown).reduce(0) { $0 + $1.value } + (spent[others] ?? 0)
        if rest > 0 { result.append(Part(id: "", cents: rest)) }
        parts = result
    }

    /// Each part's share of the total as a whole percentage.
    func percent(_ part: Part) -> Int {
        guard total > 0 else { return 0 }
        return Int((Double(part.cents) / Double(total) * 100).rounded())
    }

    /// Widths for the parts across a bar: in proportion, with a hair's breadth for the smallest so none disappears,
    /// and always adding up to the bar less its gaps.
    static func widths(_ cents: [Int], across width: CGFloat, gap: CGFloat, least: CGFloat = 4) -> [CGFloat] {
        let total: Int = cents.reduce(0, +)
        let room: CGFloat = width - gap * CGFloat(max(cents.count - 1, 0))
        guard total > 0, room > least * CGFloat(cents.count) else { return cents.map { _ in max(0, room / CGFloat(max(cents.count, 1))) } }
        let raw: [CGFloat] = cents.map { room * CGFloat(Double($0) / Double(total)) }
        let short: CGFloat = raw.reduce(0) { $0 + max(0, least - $1) }
        let spare: CGFloat = raw.reduce(0) { $0 + max(0, $1 - least) }
        guard spare > 0 else { return raw }
        return raw.map { $0 < least ? least : $0 - ($0 - least) / spare * short }
    }
}

/// The parts as one thin bar with rounded ends and small gaps. It draws in from the leading edge the first time it is
/// seen; after that its parts grow and shrink in place, so a new entry shows as its category stretching.
struct CategoryRibbon: View {
    let content: CategoryRibbonParts
    let color: (String) -> Color
    var height: CGFloat = 8
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @State private var drawn: CGFloat
    @MainActor private static var played = false

    @MainActor init(content: CategoryRibbonParts, height: CGFloat = 8, color: @escaping (String) -> Color) {
        self.content = content
        self.color = color
        self.height = height
        let plays: Bool = !Self.played && ElegantMotion.allowed(YueJiMotion.tone) != nil
        _drawn = State(initialValue: plays ? 0 : 1)
    }

    var body: some View {
        let gap: CGFloat = 2
        GeometryReader { proxy in
            let widths: [CGFloat] = CategoryRibbonParts.widths(content.parts.map(\.cents), across: proxy.size.width, gap: gap)
            HStack(spacing: gap) {
                ForEach(Array(content.parts.enumerated()), id: \.element.id) { index, part in
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .fill(part.id.isEmpty ? IslandPalette.pebble : color(part.id))
                        .frame(width: index < widths.count ? widths[index] : 0)
                }
            }
            .frame(width: proxy.size.width, alignment: .leading)
            .overlay { RibbonLight() }
            .clipShape(Capsule())
            .mask(alignment: .leading) { Capsule().frame(width: proxy.size.width * drawn) }
        }
        .frame(height: height)
        .animation(reduceMotion ? nil : YueJiMotion.flow, value: content)
        .onAppear {
            guard drawn < 1 else { return }
            Self.played = true
            withAnimation(YueJiMotion.flow.delay(0.15)) { drawn = 1 }
        }
        .onChange(of: reduceMotion) { _, reduced in if reduced { drawn = 1 } }
        .accessibilityHidden(true)
    }
}

/// The bar with its three largest parts named, for the Overview: where the month went, without leaving the page. The
/// whole row opens Insights & plans.
struct CategoryRibbonRow: View {
    let content: CategoryRibbonParts
    let color: (String) -> Color
    let open: () -> Void
    @Environment(\.locale) private var uiLocale
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let _ = uiLocale.identifier
        Button(action: open) {
            VStack(alignment: .leading, spacing: 11) {
                CategoryRibbon(content: content, color: color)
                HStack(spacing: 8) {
                    // As many names as fit on the line, largest first.
                    if typeSize.isAccessibilitySize {
                        VStack(alignment: .leading, spacing: 6) { names(3) }
                    } else {
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 14) { names(3) }
                            HStack(spacing: 14) { names(2) }
                            HStack(spacing: 14) { names(1) }
                        }
                    }
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                }
            }
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(ElegantPressStyle())
        .accessibilityLabel(tr("钱花在哪里", "Where it went", "Ke mana belanja"))
        .accessibilityValue(spoken)
        .accessibilityIdentifier("overview.whereItWent")
    }

    private func name(_ part: CategoryRibbonParts.Part) -> String {
        part.id.isEmpty ? tr("其他", "Others", "Lain-lain") : categoryLabel(part.id)
    }
    private func names(_ count: Int) -> some View {
        ForEach(content.parts.prefix(count)) { part in
            HStack(spacing: 6) {
                Circle().fill(part.id.isEmpty ? IslandPalette.pebble : color(part.id)).frame(width: 8, height: 8)
                Text(name(part)).foregroundStyle(.primary)
                Text(String(content.percent(part)) + "%").foregroundStyle(.secondary).monospacedDigit()
                    .contentTransition(.numericText())
            }
            .font(.footnote.weight(.medium))
            .lineLimit(1).fixedSize()
        }
    }
    private var spoken: String {
        content.parts.map { name($0) + " " + String(content.percent($0)) + "%" }.joined(separator: ", ")
    }
}

// MARK: - Today's share of the budget

/// Today's part of the month's budget, the same figure as the widget's: the money left this morning spread evenly over
/// the days left, less what has been spent of it. Nil without a budget.
struct TodayBudget: Equatable {
    /// Negative once today's spending passes its share.
    let left: Int
    /// Spending today that counts toward the budget.
    let spent: Int
    init?(_ snapshot: BudgetSnapshot, now: Date) {
        guard let left = snapshot.todayLeft(at: now) else { return nil }
        self.left = left
        spent = snapshot.spentToday(at: now)
    }
    var over: Bool { left < 0 }
    /// How much of today's share is used, 0–1; all of it once the month's budget has gone.
    var used: Double {
        let share: Int = left + spent
        guard share > 0 else { return 1 }
        return min(1, Double(spent) / Double(share))
    }
}

// MARK: - A thin meter

/// How much of something is used, as a thin rounded bar on a lighter track of the same colour. Fills once from empty,
/// then moves from where it is.
struct ThinMeter: View {
    /// 0–1; anything past 1 shows as full.
    let value: Double
    let tint: Color
    var height: CGFloat = 6
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @State private var shown: Double = 0
    var body: some View {
        let target: Double = min(max(value, 0), 1)
        GeometryReader { proxy in
            let width: CGFloat = proxy.size.width * CGFloat(reduceMotion ? target : shown)
            ZStack(alignment: .leading) {
                Capsule().fill(tint.opacity(0.18))
                Capsule()
                    .fill(LinearGradient(colors: [tint.opacity(0.7), tint], startPoint: .leading, endPoint: .trailing))
                    .frame(width: target > 0 ? max(height, width) : 0)
            }
        }
        .frame(height: height)
        .animation(reduceMotion ? nil : YueJiMotion.tone, value: tint)
        .task(id: target) {
            guard !reduceMotion, ElegantMotion.enabled else { shown = target; return }
            if shown == 0 {
                do { try await Task.sleep(for: .milliseconds(16)) } catch { return }
            }
            withAnimation(YueJiMotion.flow) { shown = target }
        }
        .accessibilityHidden(true)
    }
}
