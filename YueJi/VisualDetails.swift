import SwiftUI

/// Small visual and motion details shared across screens: the app's ring, a counting amount, a checkmark that draws itself, the goal
/// sweep, one-off symbol effects, category choices with their icons, and the chips that stand
/// above a list. Everything that moves honours Reduce Motion and the Animations setting.

// MARK: - The month dial

/// A month's budget against the month itself: how much of the budget is used, and how much
/// of the month has passed.
struct BudgetPace: Equatable {
    let spent: Int
    let budget: Int
    let days: Int
    /// Days passed, today included: none for a month still to come, all once it has ended.
    let daysPassed: Int
    /// Whether today is in the month.
    let ongoing: Bool

    init(spent: Int, budget: Int, month: Date, now: Date = Date(), calendar: Calendar = InsightCalendar.make()) {
        self.spent = spent
        self.budget = budget
        days = max(1, calendar.range(of: .day, in: .month, for: month)?.count ?? 30)
        guard let interval = calendar.dateInterval(of: .month, for: month) else {
            daysPassed = 0; ongoing = false; return
        }
        ongoing = now >= interval.start && now < interval.end
        if now >= interval.end {
            daysPassed = days
        } else if ongoing {
            let before = calendar.dateComponents([.day], from: interval.start, to: calendar.startOfDay(for: now)).day ?? 0
            daysPassed = min(days, max(1, before + 1))
        } else {
            daysPassed = 0
        }
    }

    /// Budget used: from 0, above 1 when over budget.
    var used: Double { budget > 0 ? Double(max(0, spent)) / Double(budget) : 0 }
    /// The month passed by the end of today, 0–1.
    var elapsed: Double { Double(daysPassed) / Double(days) }
    /// Spending at least ten points ahead of the month, from the 5th, while it runs and
    /// before the budget is used up (the budget's own status says so then).
    var ahead: Bool { ongoing && daysPassed >= 5 && spent < budget && used > elapsed + 0.1 }
}

/// A ring that fills to a share, with something in the middle. Every ring of the app is this one.
struct ProgressRing<Center: View>: View {
    let share: Double
    let tint: Color
    let size: CGFloat
    let line: CGFloat
    let center: Center
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @State private var shown: Double = 0
    init(share: Double, tint: Color, size: CGFloat, line: CGFloat? = nil, @ViewBuilder center: () -> Center) {
        self.share = share
        self.tint = tint
        self.size = size
        self.line = line ?? max(4, size * 0.09)
        self.center = center()
    }
    var body: some View {
        ZStack {
            Circle().stroke(tint.opacity(0.16), lineWidth: line)
            Circle().trim(from: 0, to: shown)
                .stroke(tint, style: StrokeStyle(lineWidth: line, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .opacity(shown > 0 ? 1 : 0)
            center.frame(width: max(0, size - line * 3.2))
        }
        .padding(line / 2)
        .frame(width: size, height: size)
        .animation(reduceMotion ? nil : YueJiMotion.tone, value: tint)
        .onChange(of: share, initial: true) { _, now in
            let goal: Double = min(1, max(0, now))
            withAnimation(reduceMotion || !ElegantMotion.enabled ? nil : .smooth(duration: 0.7)) { shown = goal }
        }
    }
}

/// The month beside its total: how much of the budget is used, or without one how much of the month has passed.
struct MonthRing: View {
    let month: Date
    let today: Date
    /// Above 1 once it is over; nil without a budget.
    let used: Double?
    let tint: Color
    let editBudget: () -> Void
    let returnToThisMonth: () -> Void
    static let size: CGFloat = 100
    @Environment(\.locale) private var uiLocale
    static func daysLeft(_ pace: BudgetPace) -> String {
        let days: Int = max(1, pace.days - pace.daysPassed + 1)
        if days == 1 { return tr("本月最后一天", "Last day", "Hari terakhir") }
        return tr("还剩 \(days) 天", LocalizedPhrase("\(days) days left"), "\(days) hari lagi")
    }
    var body: some View {
        let _ = uiLocale.identifier
        let pace = BudgetPace(spent: 0, budget: 0, month: month, now: today)
        let share: Double = used ?? pace.elapsed
        let percent: String = String(Int((share * 100).rounded())) + "%"
        let what: String = used == nil ? tr("已过", "passed", "berlalu") : tr("已用", "used", "digunakan")
        let back: String = tr("回到本月", "This month", "Bulan ini")
        VStack(spacing: 7) {
            ProgressRing(share: share, tint: used == nil ? IslandPalette.sky : tint, size: Self.size) {
                VStack(spacing: 0) {
                    Text(percent).font(.title3.weight(.bold)).monospacedDigit()
                    Text(what).font(.caption2).foregroundStyle(.secondary)
                }
                .lineLimit(1).minimumScaleFactor(0.6)
            }
            Group {
                if pace.ongoing {
                    Text(Self.daysLeft(pace)).foregroundStyle(.secondary)
                } else {
                    Text(back).padding(.horizontal, 10).padding(.vertical, 4)
                        .background(Color.primary.opacity(0.09), in: Capsule())
                }
            }
            .font(.caption.weight(.semibold)).monospacedDigit().lineLimit(1).fixedSize()
        }
        .frame(minWidth: Self.size)
        .contentShape(Rectangle())
        .onTapGesture { if pace.ongoing { editBudget() } else { returnToThisMonth() } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(percent + " " + what + ". " + (pace.ongoing ? Self.daysLeft(pace) : back))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { if pace.ongoing { editBudget() } else { returnToThisMonth() } }
        .accessibilityIdentifier("overview.ring")
    }
}

/// How much of a savings goal is there.
struct GoalRing: View {
    let share: Double
    let size: CGFloat
    var body: some View {
        let reached: Bool = share >= 1
        let tint: Color = reached ? IslandPalette.mint : IslandPalette.sky
        ProgressRing(share: share, tint: tint, size: size) {
            Image(systemName: reached ? "checkmark" : "target")
                .font(.system(size: size * 0.3, weight: .semibold)).foregroundStyle(tint)
        }
        .accessibilityHidden(true)
    }
}

/// A ring that turns while something loads.
struct RingSpinner: View {
    var size: CGFloat = 28
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @State private var turned = false
    var body: some View {
        let line: CGFloat = max(2, size * 0.12)
        ZStack {
            Circle().stroke(IslandPalette.sky.opacity(0.18), lineWidth: line)
            Circle().trim(from: 0, to: 0.28)
                .stroke(IslandPalette.sky, style: StrokeStyle(lineWidth: line, lineCap: .round))
                .rotationEffect(.degrees(turned ? 270 : -90))
        }
        .padding(line / 2)
        .frame(width: size, height: size)
        .onAppear {
            guard !reduceMotion, ElegantMotion.enabled, !turned else { return }
            withAnimation(.linear(duration: 0.9).repeatForever(autoreverses: false)) { turned = true }
        }
        .accessibilityHidden(true)
    }
}

/// The shape of everything that can be picked from a row, as the entry form shows its accounts: a white capsule on the
/// page, ringed once chosen.
struct ChipShape: ViewModifier {
    let chosen: Bool
    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(chosen ? IslandTheme.accent.opacity(0.16) : IslandTheme.card, in: Capsule())
            .overlay(Capsule().strokeBorder(IslandTheme.accent, lineWidth: 1.5).opacity(chosen ? 1 : 0))
            .frame(minHeight: 44).contentShape(Rectangle())
    }
}

/// A row of chips on the page itself. It runs on past the edge, where it dissolves instead of being cut off.
struct ChipRow<Chips: View>: View {
    @ViewBuilder let chips: () -> Chips
    /// Something of it has left at the front.
    @State private var scrolled = false
    var body: some View {
        ScrollView(.horizontal) {
            chips().padding(.trailing, 18)
        }
        .scrollIndicators(.hidden)
        .modifier(ScrolledFlag(scrolled: $scrolled))
        .mask {
            HStack(spacing: 0) {
                LinearGradient(colors: [Color.black.opacity(scrolled ? 0 : 1), Color.black], startPoint: .leading, endPoint: .trailing).frame(width: 18)
                Rectangle()
                LinearGradient(colors: [Color.black, Color.black.opacity(0)], startPoint: .leading, endPoint: .trailing).frame(width: 18)
            }
            .animation(.smooth(duration: 0.2), value: scrolled)
        }
    }
}
private struct ScrolledFlag: ViewModifier {
    @Binding var scrolled: Bool
    @ViewBuilder func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.onScrollGeometryChange(for: Bool.self) { $0.contentOffset.x > 2 } action: { _, now in scrolled = now }
        } else { content }
    }
}

/// Suggestions under a field, one tap each, in a row that scrolls sideways. A finger may land a little above or below
/// them, while the row takes no more room in the form than its chips do.
struct FieldChips<Chips: View>: View {
    @ViewBuilder let chips: () -> Chips
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) { chips() }.padding(.vertical, FieldChipShape.reach)
        }
        .scrollClipDisabled()
        .padding(.vertical, -FieldChipShape.reach)
        .buttonStyle(TilePressStyle())
    }
}
/// One of them: a grey capsule in the form's card, ringed where it can be chosen.
struct FieldChipShape: ViewModifier {
    static let reach: CGFloat = 6
    var chosen = false
    func body(content: Content) -> some View {
        content
            .background(chosen ? IslandTheme.accent.opacity(0.16) : Color(uiColor: .tertiarySystemFill), in: Capsule())
            .overlay(Capsule().strokeBorder(IslandTheme.accent, lineWidth: 1.5).opacity(chosen ? 1 : 0))
            .fingerRoom(0, Self.reach)
    }
}

/// The few ways to look at one list, as chips above it: one of them is always chosen.
struct ChipPicker<Choice: Hashable>: View {
    /// What the row is called for VoiceOver.
    let title: String
    @Binding var selection: Choice
    let choices: [(choice: Choice, name: String)]
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    private var motion: Animation? { reduceMotion || !ElegantMotion.enabled ? nil : YueJiMotion.press }
    var body: some View {
        ChipRow {
            HStack(spacing: 8) {
                ForEach(choices, id: \.choice) { entry in chip(entry.choice, entry.name) }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }
    private func chip(_ choice: Choice, _ name: String) -> some View {
        let on: Bool = choice == selection
        return Button {
            guard !on else { return }
            FeedbackHaptics.selection()
            withAnimation(motion) { selection = choice }
        } label: {
            Text(name).font(.subheadline.weight(on ? .semibold : .medium)).foregroundStyle(Color.primary).lineLimit(1)
                .modifier(ChipShape(chosen: on))
        }
        .buttonStyle(TilePressStyle())
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// The Ledger's categories, each by its symbol and colour. A second tap on the chosen one shows everything again.
struct LedgerCategoryTabs: View {
    @Binding var selection: String
    let categories: [String]
    @EnvironmentObject private var model: LedgerModel
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    private var motion: Animation? { reduceMotion || !ElegantMotion.enabled ? nil : YueJiMotion.press }
    var body: some View {
        ScrollViewReader { row in
            ChipRow {
                HStack(spacing: 8) {
                    chip("")
                    ForEach(categories.filter { !$0.isEmpty }, id: \.self) { chip($0) }
                }
            }
            // Chosen from the filter menu, it may stand further along.
            .onChange(of: selection) { _, chosen in
                withAnimation(reduceMotion ? nil : YueJiMotion.content) { row.scrollTo(chosen, anchor: .center) }
            }
        }
    }
    private func chip(_ category: String) -> some View {
        let on: Bool = selection == category
        return Button {
            FeedbackHaptics.selection()
            withAnimation(motion) { selection = on ? "" : category }
        } label: {
            HStack(spacing: 6) {
                if !category.isEmpty {
                    Image(systemName: model.ledger.categorySymbol(category)).font(.footnote.weight(.semibold))
                        .foregroundStyle(model.ledger.categoryTint(category)).accessibilityHidden(true)
                }
                Text(category.isEmpty ? tr("全部", "All", "Semua") : categoryLabel(category))
                    .font(.subheadline.weight(on ? .semibold : .medium)).foregroundStyle(Color.primary).lineLimit(1)
            }
            .modifier(ChipShape(chosen: on))
        }
        .buttonStyle(TilePressStyle())
        .accessibilityAddTraits(on ? .isSelected : [])
        .id(category)
    }
}

// MARK: - A checkmark that draws itself

/// A checkmark drawn stroke by stroke as it appears, for "Saved" and goals reached.
struct DrawnCheckmark: View {
    var lineWidth: CGFloat = 2
    var color: Color = .white
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @AppStorage("playfulAnimations") private var animations = true
    @State private var progress: CGFloat = 0
    var body: some View {
        CheckmarkShape()
            .trim(from: 0, to: reduceMotion || !animations ? 1 : progress)
            .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
            .onAppear {
                guard progress == 0 else { return }
                guard !reduceMotion, animations else { progress = 1; return }
                withAnimation(.easeOut(duration: 0.28)) { progress = 1 }
            }
            .accessibilityHidden(true)
    }
}

/// A single, decorative convergence after a settlement has been committed.
/// Amounts and confirmation text stay readable throughout; this never delays saving.
struct SettlementConfirmationMark: View {
    let animate: Bool
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @AppStorage("playfulAnimations") private var animations = true
    @State private var revealed = false
    @State private var played = false
    private var showsResult: Bool { revealed || !animate || reduceMotion || !animations }

    var body: some View {
        ZStack {
            Circle().fill(IslandPalette.lagoon).frame(width: 7, height: 7)
                .offset(x: showsResult ? 0 : -8, y: showsResult ? 0 : -3)
                .opacity(showsResult ? 0 : 1)
            Circle().fill(IslandPalette.pumpkin).frame(width: 7, height: 7)
                .offset(x: showsResult ? 0 : 8, y: showsResult ? 0 : 3)
                .opacity(showsResult ? 0 : 1)
            Image(systemName: "checkmark.circle.fill").foregroundStyle(IslandPalette.mint)
                .scaleEffect(showsResult ? 1 : 0.75).opacity(showsResult ? 1 : 0)
        }
        .frame(width: 24, height: 24).accessibilityHidden(true)
        .task {
            guard !played else { return }
            played = true
            guard animate, !reduceMotion, animations else { revealed = true; return }
            await Task.yield()
            guard !Task.isCancelled else { revealed = true; return }
            withAnimation(.easeInOut(duration: 0.38)) { revealed = true }
        }
    }
}

private struct CheckmarkShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + rect.width * 0.16, y: rect.minY + rect.height * 0.54))
        path.addLine(to: CGPoint(x: rect.minX + rect.width * 0.41, y: rect.minY + rect.height * 0.78))
        path.addLine(to: CGPoint(x: rect.minX + rect.width * 0.86, y: rect.minY + rect.height * 0.25))
        return path
    }
}

// MARK: - One-off symbol effects

/// One wiggle of the symbols inside when `trigger` changes: a state that wants a glance,
/// such as a budget passing 80% or 100%. A bounce before iOS 18.
struct AttentionWiggle<Trigger: Equatable>: ViewModifier {
    let trigger: Trigger
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @ViewBuilder func body(content: Content) -> some View {
        if reduceMotion || !ElegantMotion.enabled {
            content
        } else if #available(iOS 18.0, *) {
            content.symbolEffect(.wiggle, options: .nonRepeating, value: trigger)
        } else {
            content.symbolEffect(.bounce, options: .nonRepeating, value: trigger)
        }
    }
}

/// One bounce of the symbols inside when `trigger` changes.
struct AttentionBounce<Trigger: Equatable>: ViewModifier {
    let trigger: Trigger
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @ViewBuilder func body(content: Content) -> some View {
        if reduceMotion || !ElegantMotion.enabled {
            content
        } else {
            content.symbolEffect(.bounce, options: .nonRepeating, value: trigger)
        }
    }
}

// MARK: - Category choices

/// A category as a choice in a picker: its symbol in the category's colour, then its name.
/// Menus show the symbol; navigation pickers show it tinted. VoiceOver reads the name only.
struct CategoryChoiceLabel: View {
    let name: String
    let symbol: String
    let tint: Color
    var body: some View {
        Label {
            Text(categoryLabel(name))
        } icon: {
            Image(systemName: symbol).foregroundStyle(tint).accessibilityHidden(true)
        }
    }
}

extension Ledger {
    func categoryChoice(_ name: String) -> CategoryChoiceLabel {
        CategoryChoiceLabel(name: name, symbol: categorySymbol(name), tint: categoryTint(name))
    }
}

// MARK: - Today's spending in the overview header

/// Today on the Overview: what has been spent and, with a budget, what is left to spend today, so whether something is
/// still affordable needs no working out. The widget shows the same figure.
struct TodaySpendingRow: View {
    let day: Date
    @Environment(\.locale) private var uiLocale
    @Environment(\.dynamicTypeSize) private var typeSize
    @EnvironmentObject private var model: LedgerModel
    /// The Overview's eye hides this amount too.
    @AppStorage("hideOverviewAmounts") private var hidden = false
    /// Today's personal spending, counted as the Overview counts the month.
    private var today: Int {
        let calendar = Calendar.app
        return model.overview(in: day).entries
            .filter { calendar.isDate($0.date, inSameDayAs: day) }
            .reduce(0) { $0 + $1.personalSpending }
    }
    /// Worked out once per ledger change and day.
    private var budget: TodayBudget? {
        let ledger: Ledger = model.ledger
        let moment: Date = day
        return DerivedCache.shared.value("overview.today", revision: model.ledgerRevision) {
            TodayBudget(BudgetSnapshot(ledger: ledger, now: moment), now: moment)
        }
    }
    var body: some View {
        let _ = uiLocale.identifier
        figures
            .padding(.horizontal, 20).padding(.vertical, 16)
            .background(IslandTheme.card, in: RoundedRectangle(cornerRadius: YueJiShape.card, style: .continuous))
    }
    private var figures: some View {
        let spent: Int = today
        let budget: TodayBudget? = self.budget
        return VStack(alignment: .leading, spacing: 12) {
            if let budget {
                layout {
                    figure(spentTitle, cents: spent)
                    if !typeSize.isAccessibilitySize { Spacer(minLength: 12) }
                    figure(Self.leftTitle(budget), cents: abs(budget.left), alignment: typeSize.isAccessibilitySize ? .leading : .trailing)
                }
                ThinMeter(value: budget.used, tint: budget.over ? IslandPalette.pumpkin : IslandPalette.mint)
            } else {
                // Without a budget there is nothing to compare with: one quiet line.
                HStack(spacing: 8) {
                    Text(spentTitle).foregroundStyle(.secondary)
                    Spacer(minLength: 8)
                    amount(spent).fontWeight(.semibold).lineLimit(1).minimumScaleFactor(0.7)
                }
                .font(.subheadline)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spentTitle)
        .accessibilityValue(hidden ? tr("今天的金额已隐藏", "Today's amount hidden", "Amaun hari ini disembunyikan") : Self.spoken(spent, budget))
        .accessibilityIdentifier("overview.todaySpending")
    }
    private var spentTitle: String { tr("今日消费", "Spent today", "Belanja hari ini") }
    static func leftTitle(_ budget: TodayBudget) -> String {
        budget.over ? tr("今天超出", "Over for today", "Lebih hari ini") : tr("今天还可花", "Left today", "Baki hari ini")
    }
    static func spoken(_ spent: Int, _ budget: TodayBudget?) -> String {
        let today: String = tr("今天 ", "Today ", "Hari ini ") + money(spent)
        guard let budget else { return today }
        return today + tr("，", ", ", ", ") + leftTitle(budget) + " " + money(abs(budget.left))
    }
    /// The two figures side by side; one above the other at accessibility text sizes.
    private var layout: AnyLayout {
        typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 0))
    }
    @ViewBuilder private func amount(_ cents: Int) -> some View {
        if hidden { Text(DashboardView.maskedAmount) } else { AnimatedMoney(cents: cents) }
    }
    private func figure(_ title: String, cents: Int, alignment: HorizontalAlignment = .leading) -> some View {
        VStack(alignment: alignment, spacing: 3) {
            Text(title).font(.footnote.weight(.medium)).foregroundStyle(.secondary)
                .contentTransition(.opacity)
            amount(cents).font(.title3.weight(.bold)).lineLimit(1).minimumScaleFactor(0.6)
        }
    }
}
