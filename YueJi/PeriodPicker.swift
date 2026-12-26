import SwiftUI

/// The month or the year a page is about, as the entry form shows its kind of entry: one quiet capsule at the top. The
/// arrows go a step back or on; the month's name opens a year of months, where one tap chooses.

// MARK: - The capsule

private struct PeriodStep {
    let label: String
    var enabled = true
    let go: () -> Void
}

private struct PeriodCapsule<Name: View>: View {
    let back: PeriodStep
    let next: PeriodStep
    /// False where there is nothing to step to, so no dead arrows stand beside the name.
    var steps = true
    /// In a card the capsule is grey, like the chips there. On the page it is white, like the kind of entry.
    var inCard = false
    @ViewBuilder let name: () -> Name
    private func arrow(_ symbol: String, _ step: PeriodStep) -> some View {
        Button(action: step.go) {
            Image(systemName: symbol).font(.footnote.weight(.bold))
                .dynamicTypeSize(...DynamicTypeSize.xxLarge) // Its room stays the same, so the arrow does too.
                .foregroundStyle(step.enabled ? Color.primary : Color.secondary.opacity(0.35))
                .frame(width: 42, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(TilePressStyle())
        .disabled(!step.enabled)
        .accessibilityLabel(step.label)
    }
    var body: some View {
        HStack(spacing: 0) {
            if steps { arrow("chevron.left", back) }
            name().padding(.horizontal, steps ? 0 : 16)
            if steps { arrow("chevron.right", next) }
        }
        .font(.subheadline.weight(.semibold))
        .frame(minHeight: 44)
        // As high as the entry form's capsule; a finger has the whole row.
        .background { Capsule().fill(inCard ? Color(uiColor: .tertiarySystemFill) : IslandTheme.card).padding(.vertical, 3) }
    }
}

// MARK: - The month

struct MonthPicker: View {
    @Environment(\.locale) private var uiLocale
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @Binding var month: Date
    /// The last month that can be chosen, for pages about what has already happened.
    var latest: Date? = nil
    /// Pages about something else than spending show the months without what was spent in them.
    var spending = true
    var inCard = false
    @State private var direction = 1
    @State private var choosing = false
    private var atLatest: Bool { latest.map { monthKey(month) >= monthKey($0) } ?? false }
    private var name: String { MonthNames.full(month) }
    var body: some View {
        let _ = uiLocale.identifier
        PeriodCapsule(back: PeriodStep(label: tr("上个月", "Previous month", "Bulan sebelumnya")) { shift(-1) },
                      next: PeriodStep(label: tr("下个月", "Next month", "Bulan seterusnya"), enabled: !atLatest) { shift(1) },
                      inCard: inCard) { title }
            .sheet(isPresented: $choosing) {
                MonthSheet(shown: month, latest: latest, spending: spending) { choose($0) }
            }
    }
    /// As wide as the longest name of the year, so the arrows stay under the finger from one month to the next.
    private var title: some View {
        HStack(spacing: 6) {
            Text(MonthNames.widest(of: month)).hidden()
                .overlay {
                    // One text for every month: only the letters that change roll over, so two names never overlap.
                    Text(name)
                        .contentTransition(reduceMotion ? .identity : .numericText(countsDown: direction < 0))
                        .animation(reduceMotion ? nil : YueJiMotion.month, value: monthKey(month))
                }
            Image(systemName: "chevron.down").font(.caption2.weight(.bold)).foregroundStyle(Color.secondary)
        }
        .foregroundStyle(Color.primary)
        .lineLimit(1).minimumScaleFactor(0.7)
        .frame(minHeight: 44).contentShape(Rectangle())
        .accessibilityElement(children: .ignore).accessibilityLabel(name)
        .onTapGesture { open() }
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { open() }
        .simultaneousGesture(DragGesture(minimumDistance: 25).onEnded { value in
            let dx = value.translation.width, dy = value.translation.height
            guard abs(dx) > 45, abs(dx) > abs(dy) * 1.5 else { return }
            shift(dx < 0 ? 1 : -1)
        })
        .accessibilityHint(tr("显示全年的月份", "Shows the months of the year", "Menunjukkan bulan dalam setahun"))
        .accessibilityIdentifier("month.choose")
    }
    private func open() {
        FeedbackHaptics.selection()
        choosing = true
    }
    private func choose(_ value: Date) {
        guard monthKey(value) != monthKey(month) else { return }
        direction = value >= month ? 1 : -1
        withTransaction(Transaction(animation: nil)) { month = value }
    }
    private func shift(_ n: Int) {
        guard n < 0 || !atLatest else { return }
        direction = n
        FeedbackHaptics.selection()
        // Animate the label, amounts and bars locally; keep page/keyboard layout stable.
        withTransaction(Transaction(animation: nil)) { month = shiftedMonth(month, by: n) }
    }
}

/// The names of the months in the app's language.
enum MonthNames {
    static func full(_ month: Date) -> String {
        month.formatted(.dateTime.year().month(.wide).locale(Locale(identifier: AppLanguage.localeID)))
    }
    static func short(_ month: Date) -> String {
        month.formatted(.dateTime.month(.abbreviated).locale(Locale(identifier: AppLanguage.localeID)))
    }
    /// The twelve months of a year.
    static func year(_ year: Int, calendar: Calendar = .app) -> [Date] {
        (1...12).compactMap { calendar.date(from: DateComponents(year: year, month: $0, day: 1)) }
    }
    static func widest(of month: Date, calendar: Calendar = .app) -> String {
        let names: [String] = year(calendar.component(.year, from: month), calendar: calendar).map { full($0) }
        return names.max { $0.count < $1.count } ?? full(month)
    }
}

/// What every month came to, by its key, as the Overview counts it.
enum MonthTotals {
    static func of(_ expenses: [Expense], calendar: Calendar = .app) -> [String: Int] {
        var totals: [Int: Int] = [:]
        for expense in expenses {
            let parts = calendar.dateComponents([.year, .month], from: expense.date)
            totals[(parts.year ?? 0) * 100 + (parts.month ?? 0), default: 0] += expense.personalSpending
        }
        return Dictionary(uniqueKeysWithValues: totals.map { (key(year: $0.key / 100, month: $0.key % 100), $0.value) })
    }
    static func key(year: Int, month: Int) -> String {
        String(format: "%04d-%02d", locale: Locale(identifier: "en_US_POSIX"), year, month)
    }
    /// Short enough for a tile: whole ringgit, and thousands from RM 100,000.
    static func short(_ cents: Int) -> String {
        let sign: String = cents < 0 ? "−" : ""
        let ringgit: Int = Int((Double(abs(cents)) / 100).rounded())
        if ringgit >= 100_000 { return sign + "RM " + String(ringgit / 1000) + "k" }
        return sign + "RM " + ringgit.formatted(.number.locale(Locale(identifier: "en_US")))
    }
    /// How strongly a month's tile is tinted: the dearest month of the year the most.
    static func weight(_ cents: Int, of largest: Int) -> Double {
        guard cents > 0, largest > 0 else { return 0 }
        return 0.10 + 0.18 * min(1, Double(cents) / Double(largest))
    }
}

/// A year of months as tiles, like the kinds of an entry: a tap chooses. Each says what it cost and is tinted by it, so
/// the dear months stand out while looking for one.
private struct MonthSheet: View {
    let shown: Date
    let latest: Date?
    let spending: Bool
    let choose: (Date) -> Void
    @EnvironmentObject private var model: LedgerModel
    @AppStorage("hideOverviewAmounts") private var hidden = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var uiLocale
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .caption) private var line: CGFloat = 16
    @State private var year: Int
    /// The month just tapped. It fills before the sheet leaves, so it is seen which one it was.
    @State private var tapped: String?
    private let now = Date()
    init(shown: Date, latest: Date?, spending: Bool, choose: @escaping (Date) -> Void) {
        self.shown = shown
        self.latest = latest
        self.spending = spending
        self.choose = choose
        _year = State(initialValue: Calendar.app.component(.year, from: shown))
    }
    private var figures: Bool { spending && !hidden }
    private var totals: [String: Int] {
        guard figures else { return [:] }
        let expenses: [Expense] = model.ledger.expenses
        let key: String = (model.isPreview ? "preview|" : "") + "months.totals"
        return DerivedCache.shared.value(key, revision: model.ledgerRevision) { MonthTotals.of(expenses) }
    }
    private var lastYear: Int { latest.map { Calendar.app.component(.year, from: $0) } ?? 2100 }
    private func pick(_ month: Date) {
        guard tapped == nil else { return }
        tapped = monthKey(month)
        Task { @MainActor in
            if !reduceMotion { try? await Task.sleep(for: .milliseconds(180)) }
            // The page changes underneath while the sheet still covers it.
            choose(month)
            dismiss()
        }
    }
    private func turn(_ step: Int) {
        guard (2000...lastYear).contains(year + step) else { return }
        FeedbackHaptics.selection()
        withAnimation(reduceMotion ? nil : YueJiMotion.content) { year += step }
    }
    private func tile(_ month: Date, totals: [String: Int], largest: Int) -> some View {
        let key: String = monthKey(month)
        let chosen: Bool = key == (tapped ?? monthKey(shown))
        let current: Bool = key == monthKey(now)
        let open: Bool = latest.map { key <= monthKey($0) } ?? true
        let cents: Int = totals[key] ?? 0
        let tint: Double = MonthTotals.weight(cents, of: largest) * (scheme == .dark ? 1.6 : 1)
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        return Button { pick(month) } label: {
            VStack(spacing: 5) {
                Text(MonthNames.short(month)).font(.subheadline.weight(.semibold))
                    .foregroundStyle(chosen ? Color.white : current ? IslandTheme.accent : Color.primary)
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .frame(maxWidth: .infinity, minHeight: 46)
                    .background {
                        // White like the year above them; what a month cost lies over it as a wash.
                        shape.fill(IslandTheme.card)
                            .overlay { shape.fill(IslandTheme.accent.opacity(tint)) }
                            .overlay {
                                // It blooms from the middle, as the tiles of the entry form do.
                                shape.fill(IslandTheme.accent.gradient)
                                    .scaleEffect(chosen ? 1 : 0.5).opacity(chosen ? 1 : 0)
                            }
                    }
                if figures {
                    Text(cents == 0 ? " " : MonthTotals.short(cents))
                        .font(.caption.weight(chosen ? .semibold : .medium)).monospacedDigit()
                        .foregroundStyle(chosen ? Color.primary : Color.secondary)
                        .contentTransition(reduceMotion ? .identity : .numericText())
                        .lineLimit(1).minimumScaleFactor(0.7)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(TilePressStyle())
        .disabled(!open)
        .opacity(open ? 1 : 0.35)
        .accessibilityLabel(MonthNames.full(month))
        .accessibilityValue(cents == 0 ? "" : money(cents))
        .accessibilityAddTraits(chosen ? .isSelected : [])
        .accessibilityIdentifier("month." + key)
    }
    /// As tall as its tiles: three rows of them, the year and the bar.
    private var height: CGFloat { 3 * (figures ? 51 + line : 46) + 176 }
    var body: some View {
        let _ = uiLocale.identifier
        let totals: [String: Int] = self.totals
        let months: [Date] = MonthNames.year(year)
        let largest: Int = months.map { totals[monthKey($0)] ?? 0 }.max() ?? 0
        let large: Bool = typeSize.isAccessibilitySize
        let columns: [GridItem] = Array(repeating: GridItem(.flexible(), spacing: 8, alignment: .top), count: large ? 3 : 4)
        let detents: Set<PresentationDetent> = large ? [.large] : [.height(height), .large]
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    PeriodCapsule(back: PeriodStep(label: tr("上一年", "Previous year", "Tahun sebelumnya"), enabled: year > 2000) { turn(-1) },
                                  next: PeriodStep(label: tr("下一年", "Next year", "Tahun seterusnya"), enabled: year < lastYear) { turn(1) }) {
                        Text(String(year)).monospacedDigit()
                            .contentTransition(reduceMotion ? .identity : .numericText(value: Double(year)))
                            .frame(minWidth: 52)
                            .accessibilityAddTraits(.isHeader)
                    }
                    LazyVGrid(columns: columns, spacing: 14) {
                        ForEach(1...12, id: \.self) { number in
                            if months.indices.contains(number - 1) { tile(months[number - 1], totals: totals, largest: largest) }
                        }
                    }
                }
                .padding(.horizontal, 20).padding(.top, 2).padding(.bottom, 20)
            }
            .scrollBounceBehavior(.basedOnSize)
            .animation(reduceMotion ? nil : YueJiMotion.press, value: tapped)
            .yuejiHaptic(.selection, trigger: tapped)
            .navigationTitle(tr("选择月份", "Choose a month", "Pilih bulan"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(tr("取消", "Cancel", "Batal"), systemImage: "xmark") { dismiss() }
                }
                if monthKey(shown) != monthKey(now) {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button(tr("本月", "This month", "Bulan ini")) { year = Calendar.app.component(.year, from: now); pick(now) }
                            .accessibilityIdentifier("month.current")
                    }
                }
            }
        }
        .presentationDetents(detents)
        .yuejiSheetSurface()
        // Solid, as the sheet with the kinds of entry.
        .presentationBackground(Color(uiColor: .systemGroupedBackground))
    }
}

// MARK: - The year

/// The year at the top of a page: the same capsule as the month, for the years that have something to show.
struct YearPicker: View {
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    let year: Int
    let years: ClosedRange<Int>
    /// What kind of year it is, such as "YA" for a year of assessment.
    var kind = ""
    let choose: (Int) -> Void
    var body: some View {
        PeriodCapsule(back: PeriodStep(label: tr("上一年", "Previous year", "Tahun sebelumnya"), enabled: year > years.lowerBound) { choose(year - 1) },
                      next: PeriodStep(label: tr("下一年", "Next year", "Tahun seterusnya"), enabled: year < years.upperBound) { choose(year + 1) },
                      steps: years.count > 1) {
            Text(kind.isEmpty ? String(year) : kind + " " + String(year)).monospacedDigit()
                .frame(minWidth: years.count > 1 ? (kind.isEmpty ? 52 : 74) : 0)
                .contentTransition(reduceMotion ? .identity : .numericText(value: Double(year)))
                .accessibilityAddTraits(.isHeader)
        }
    }
}
