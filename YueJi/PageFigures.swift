import SwiftUI

/// The figures every page starts with: one large amount or count, a head for a page about one thing, the bar of
/// categories and a thin meter. Everything here honours Reduce Motion and the Animations setting.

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
