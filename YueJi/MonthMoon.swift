import SwiftUI

/// The Overview's moon of the month and the bars beside it. The opening draws the month as a moon that waxes; here the
/// same moon keeps the month's time, so a glance says how much of it has passed. Everything that moves runs once and
/// honours Reduce Motion and the Animations setting.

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

/// The moon's seas: a few soft patches that make a disc read as the moon.
struct MoonSeas: Shape {
    /// Centre and size of each patch in units of the radius.
    private static let patches: [(x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat)] = [
        (-0.30, -0.28, 0.52, 0.44), (0.22, -0.38, 0.40, 0.34), (0.34, 0.06, 0.44, 0.40),
        (-0.10, 0.20, 0.34, 0.28), (-0.42, 0.34, 0.26, 0.22), (0.12, 0.54, 0.24, 0.18),
    ]
    func path(in rect: CGRect) -> Path {
        let r: CGFloat = min(rect.width, rect.height) / 2
        var path = Path()
        for patch in Self.patches {
            path.addEllipse(in: CGRect(x: rect.midX + (patch.x - patch.w / 2) * r, y: rect.midY + (patch.y - patch.h / 2) * r,
                                       width: patch.w * r, height: patch.h * r))
        }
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

/// The month as a moon, lit as far as the month has passed: a sliver on the 1st, full on the last day. A month gone by
/// is a full moon and one still to come a new moon, so moving between months waxes and wanes it. Decorative: the words
/// beside it say the same.
struct MonthMoon: View {
    /// How far the glow reaches from the centre, in moon widths. A list row cuts off whatever leaves it, so the space
    /// around the moon has to hold all of it.
    static let glowReach: CGFloat = 0.72
    /// How much of the month has passed, 0–1.
    let lit: Double
    var size: CGFloat = 78
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    @State private var shown: Double
    /// It waxes from new only the first time it is seen; scrolling back to it doesn't play it again. The opening waxes it
    /// too, and then hands it over.
    @MainActor static var waxed = false
    /// Goes up when the moon should wax once more.
    var again = 0

    @MainActor init(lit: Double, size: CGFloat = 78, again: Int = 0) {
        self.lit = lit
        self.size = size
        self.again = again
        let plays: Bool = !Self.waxed && ElegantMotion.allowed(YueJiMotion.tone) != nil
        _shown = State(initialValue: plays ? 0 : lit)
    }

    var body: some View {
        MoonPhotograph(phase: shown)
        .frame(width: size, height: size)
        .background { MoonHalo(size: size, reach: Self.glowReach).opacity(0.3 + 0.7 * shown) }
        .task(id: lit) {
            guard shown != lit else { Self.waxed = true; return }
            guard !reduceMotion, ElegantMotion.enabled else { shown = lit; return }
            let first: Bool = !Self.waxed
            Self.waxed = true
            if first {
                do { try await Task.sleep(for: .milliseconds(120)) } catch { shown = lit; return }
            }
            withAnimation(first ? YueJiMotion.wax : YueJiMotion.phase) { shown = lit }
        }
        .task(id: again) {
            guard again > 0, !reduceMotion, ElegantMotion.enabled else { return }
            withAnimation(.easeIn(duration: 0.3)) { shown = 0 }
            do { try await Task.sleep(for: .milliseconds(320)) } catch { shown = lit; return }
            withAnimation(YueJiMotion.wax) { shown = lit }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The moon beside the Overview's total, with what it means underneath: the days left this month, today included. A tap
/// waxes it once more and says which day of the month it is; on any other month the tap leads back to this one.
struct MonthMoonColumn: View {
    let month: Date
    let today: Date
    let returnToThisMonth: () -> Void
    @Environment(\.locale) private var uiLocale
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @ObservedObject private var stage = MoonStage.shared
    @State private var taps = 0
    /// For a moment after a tap.
    @State private var telling = false
    private var pace: BudgetPace { BudgetPace(spent: 0, budget: 0, month: month, now: today) }

    var body: some View {
        let _ = uiLocale.identifier
        let pace: BudgetPace = self.pace
        let back: String = tr("回到本月", "This month", "Bulan ini")
        // One view for every month, so the moon keeps its identity and moves between phases.
        VStack(spacing: 12) {
            // The glow needs the room around it: a row cuts off whatever leaves it.
            MonthMoon(lit: pace.elapsed, again: taps)
                .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }) { MoonStage.shared.moonFrame = $0 }
                .onDisappear { MoonStage.shared.moonFrame = nil }
                .overlay { MoonRipple(size: 78, beat: taps + stage.moonLandings) }
                .modifier(MoonNearer())
                // The opening's moon is still on its way here.
                .opacity(stage.moonFlying ? 0 : 1)
                .padding(.top, 18)
            ZStack {
                if pace.ongoing {
                    Text(telling ? Self.dayOfMonth(pace) : Self.daysLeft(pace)).foregroundStyle(.secondary)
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
        .frame(minWidth: 112)
        .contentShape(Rectangle())
        .onTapGesture { if pace.ongoing { tell() } else { returnToThisMonth() } }
        .task(id: taps) {
            guard telling else { return }
            do { try await Task.sleep(for: .milliseconds(2800)) } catch { return }
            withAnimation(reduceMotion ? nil : YueJiMotion.content) { telling = false }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(pace.ongoing ? Self.dayOfMonth(pace) + ". " + Self.daysLeft(pace) : back)
        .accessibilityAddTraits(pace.ongoing ? [] : .isButton)
        .accessibilityAction { if !pace.ongoing { returnToThisMonth() } }
        .accessibilityIdentifier("overview.moon")
    }
    private func tell() {
        FeedbackHaptics.pop()
        withAnimation(reduceMotion ? nil : YueJiMotion.content) { telling = true }
        taps += 1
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

/// Moonlight on haze, a soft gold ring of it around a moon.
struct MoonHalo: View {
    let size: CGFloat
    /// How far it reaches from the centre, in moon widths.
    var reach: CGFloat = MonthMoon.glowReach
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
            .contentTransition(still ? .identity : .numericText(value: Double(cents ?? 0)))
            .animation(still ? nil : YueJiMotion.content, value: cents)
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
        unit.font = .system(size: size * 0.5, weight: .medium)
        unit.foregroundColor = ink
        var whole = AttributedString(split.whole)
        // Hidden figures are smaller dots, level with the unit beside them.
        let masked: Bool = split.whole.hasPrefix("•")
        whole.font = .system(size: masked ? size * 0.62 : size, weight: .semibold)
        // Large figures sit a little closer together, as in print.
        whole.kern = masked ? 0 : -size * 0.022
        var fraction = AttributedString(split.fraction)
        fraction.font = .system(size: size * 0.56, weight: .semibold)
        guard masked else { return unit + whole + fraction }
        // No width, but the line keeps the height it has with a figure in it.
        var strut = AttributedString("\u{200B}")
        strut.font = .system(size: size, weight: .semibold)
        return unit + whole + strut
    }
}

/// A page's one figure that matters, on the page itself: what it is, the amount in large type, and a line about it.
struct PageHeadline<Note: View>: View {
    let title: String
    /// Nil while amounts are hidden.
    let cents: Int?
    @ViewBuilder let note: () -> Note
    @ScaledMetric(relativeTo: .largeTitle) private var size: CGFloat = 40
    var body: some View {
        // Below zero the sign and the unit turn red with the figure; in grey the minus would be missed.
        let below: Bool = (cents ?? 0) < 0
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HeroAmount(cents: cents, size: size, unit: below ? IslandPalette.coral : .secondary)
                .foregroundStyle(below ? IslandPalette.coral : IslandTheme.ink)
                .minimumScaleFactor(0.5).lineLimit(1)
                .accessibilityLabel(cents.map { money($0) } ?? tr("金额已隐藏", "Amount hidden", "Amaun disembunyikan"))
            note()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
extension PageHeadline where Note == EmptyView {
    init(title: String, cents: Int?) { self.init(title: title, cents: cents) { EmptyView() } }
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
