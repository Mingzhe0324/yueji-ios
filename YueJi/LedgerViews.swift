import SwiftUI
import UniformTypeIdentifiers
import UIKit

extension AccountDirection {
    var amountColor: Color { self == .incoming ? IncomeStyle.tint : (self == .outgoing ? .red : .primary) }
}

/// Use the same signs and colors for manual entries, bank notices and settlements.
struct TransactionAmount: View {
    @Environment(\.locale) private var uiLocale
    let cents: Int
    let direction: AccountDirection
    var body: some View {
        let _ = uiLocale.identifier
        Text(direction.formattedAmount(cents)).foregroundStyle(direction.amountColor).monospacedDigit()
            .ledgerAmountMotion(direction == .outgoing ? -cents : cents)
    }
}

/// Source symbols describe how a record arrived, independently of its category.
private func ledgerSourceSymbol(_ source: String) -> String {
    if source == "手动" { return "square.and.pencil" }
    if source == "Apple Pay" || source == "Grab Card" { return "creditcard.fill" }
    if source == "固定消费" { return "repeat" }
    if source == "交易截图" { return "doc.viewfinder" }
    if ["TNG", "GrabPay", "ShopeePay"].contains(financialProvider(source) ?? source) { return "wallet.pass.fill" }
    if financialProvider(source) != nil { return "building.columns.fill" }
    return "doc.text"
}

/// The time of a record in a list, or nothing when only its day is known (a record made without a time sits at
/// midnight exactly).
func recordTime(_ date: Date) -> String? {
    let parts = Calendar.app.dateComponents([.hour, .minute, .second], from: date)
    guard (parts.hour ?? 0) + (parts.minute ?? 0) + (parts.second ?? 0) > 0 else { return nil }
    return date.formatted(.dateTime.hour().minute().locale(Locale(identifier: AppLanguage.localeID)))
}

/// The day of a record in a list that mixes days: "Today", "Yesterday", then its date.
func recordDay(_ date: Date, now: Date = Date()) -> String {
    let calendar = Calendar.app
    if calendar.isDate(date, inSameDayAs: now) { return tr("今天", "Today", "Hari ini") }
    if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: yesterday) {
        return tr("昨天", "Yesterday", "Semalam")
    }
    return dateLabel(date, now: now)
}

/// The shape every record in a list shares: an icon tile, the name with its amount, then quieter lines. Rows line up,
/// so a month reads as one column of names and one of amounts.
struct RecordRow<Amount: View, Details: View>: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let symbol: String
    let color: Color
    let title: String
    @ViewBuilder let amount: () -> Amount
    @ViewBuilder let details: () -> Details
    private var large: Bool { typeSize.isAccessibilitySize }
    private var rowLayout: AnyLayout {
        large ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
    }
    private var headingLayout: AnyLayout {
        large ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
    }
    var body: some View {
        rowLayout {
            IslandIconTile(symbol: symbol, color: color, size: 44)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                headingLayout {
                    Text(title).font(.body.weight(.semibold)).lineLimit(large ? nil : 2)
                    if !large { Spacer(minLength: 0) }
                    amount().font(.body.weight(.semibold)).monospacedDigit().fixedSize(horizontal: true, vertical: false)
                }
                details()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
        }
        .padding(.vertical, 5)
    }
}

struct ExpenseRow: View {
    @Environment(\.locale) private var uiLocale
    @EnvironmentObject private var model: LedgerModel
    @Environment(\.dynamicTypeSize) private var typeSize
    let entry: Expense
    var timeOnly = false
    private var symbol: String {
        if entry.fuel { return "fuelpump.fill" }
        if entry.recurringKey != nil { return "repeat" }
        return model.ledger.categorySymbol(entry.category)
    }
    private var categoryColor: Color {
        model.ledger.categoryTint(entry.category)
    }
    /// What sorts the payment: its category, when, and the account it was paid from.
    private var facts: String {
        var parts: [String] = [entry.categorySummary]
        if !timeOnly { parts.append(recordDay(entry.date)) } else if let time = recordTime(entry.date) { parts.append(time) }
        if let id = entry.bankAccountID, let account = model.ledger.bankAccounts.first(where: { $0.id == id }) { parts.append(account.name) }
        return parts.joined(separator: " · ")
    }
    private var purchaseAmount: some View {
        TransactionAmount(cents: entry.purchaseDisplayCents, direction: entry.purchaseDirection)
            .accessibilityLabel((entry.paidByFriend == nil ? tr("购买总额 ", "Purchase total ", "Jumlah pembelian ") : tr("我的消费 ", "My spending ", "Belanja saya ")) + entry.purchaseDirection.formattedAmount(entry.purchaseDisplayCents))
    }
    var body: some View {
        let _ = uiLocale.identifier
        RecordRow(symbol: symbol, color: categoryColor, title: entry.displayName) {
            purchaseAmount
        } details: {
            // The same line in every row, right under the name, so the eye runs straight down.
            Text(facts).font(.footnote).foregroundStyle(.secondary).lineLimit(typeSize.isAccessibilitySize ? nil : 2)
            details
        }
        .modifier(RestoredRecordHighlight(recordID: entry.id))
    }
    /// What only some payments have.
    @ViewBuilder private var details: some View {
        if !entry.merchant.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           let description = entry.entryDescription, !description.isEmpty {
            Text(description).font(.footnote).foregroundStyle(.secondary)
                .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
        }
        if let preview = entry.itemPreview {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(preview.names).lineLimit(1)
                    if preview.remaining > 0 { Text(preview.moreLabel).fixedSize() }
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(preview.names).lineLimit(2)
                    if preview.remaining > 0 { Text(preview.moreLabel) }
                }
            }.font(.footnote).foregroundStyle(.secondary)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("transaction.items.preview")
        }
        if entry.tripID == nil && entry.excludedFromBudget == true {
            Label(tr("预算外", "Outside budget", "Luar bajet"), systemImage: "tray")
                .labelStyle(.tight).font(.footnote).foregroundStyle(.secondary)
        }
        if let payer = entry.paidByFriend { Text(tr("朋友付款：", "Paid by friend: ", "Dibayar oleh rakan: ") + payer).font(.footnote).foregroundStyle(.secondary) }
        if let detail = model.readIndex.detail(id: entry.id), detail.settlements.contains(where: { $0.active }) {
            let remains = detail.payableToPayer + detail.shareBalances.values.reduce(0) { $0 + abs($1) }
            Label(remains == 0 ? tr("分账已结清", "Split settled", "Bahagian selesai") : tr("结算后尚欠：", "Outstanding after settlement: ", "Baki selepas penyelesaian: ") + money(remains), systemImage: remains == 0 ? "checkmark.circle" : "clock")
                .labelStyle(.tight).font(.footnote).foregroundStyle(.secondary)
        }
        if entry.refunded > 0 { Text(tr("购买退款：", "Purchase refunded: ", "Pembelian dipulangkan: ") + money(entry.refunded)).font(.footnote).foregroundStyle(.secondary) }
        if !entry.shares.isEmpty && !entry.isLoan {
            HStack(spacing: 4) {
                Text(tr("我的份额：", "My share: ", "Bahagian saya: "))
                TransactionAmount(cents: entry.personal, direction: .outgoing)
            }.font(.footnote)
        }
        if let claim = entry.reimbursement {
            ReimbursementStatusBadge(claim: claim)
                .accessibilityIdentifier("transaction.reimbursement.status")
        }
    }
}

private struct RestoredRecordHighlight: ViewModifier {
    @EnvironmentObject private var model: LedgerModel
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    let recordID: String
    var notice = false
    @State private var highlighted = false
    func body(content: Content) -> some View {
        content.overlay {
            RoundedRectangle(cornerRadius: 14).fill(Color.accentColor.opacity(highlighted ? 0.14 : 0))
                .allowsHitTesting(false).accessibilityHidden(true)
        }
        .task(id: model.restoredFeedback?.id) {
            highlighted = false
            guard let feedback = model.restoredFeedback,
                  feedback.date.timeIntervalSinceNow > (feedback.savedExpenseID == nil ? -3 : -15),
                  (notice ? feedback.noticeIDs : feedback.expenseIDs).contains(recordID) else { return }
            withAnimation(!reduceMotion && ElegantMotion.enabled ? .easeOut(duration: 0.18) : nil) { highlighted = true }
            do { try await Task.sleep(for: .milliseconds(1000)) }
            catch { highlighted = false; return }
            withAnimation(!reduceMotion && ElegantMotion.enabled ? .easeOut(duration: 0.28) : nil) { highlighted = false }
        }
    }
}

struct ExpenseContextActions: ViewModifier {
    @Environment(\.locale) private var uiLocale
    @EnvironmentObject private var model: LedgerModel
    let entry: Expense
    let edit: () -> Void
    let delete: () -> Void
    func body(content: Content) -> some View {
        let _ = uiLocale.identifier
        content
            .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: 20, style: .continuous))
            .contextMenu {
                Button(tr("编辑", "Edit", "Edit"), systemImage: "pencil", action: edit)
                Button(tr("删除", "Delete", "Padam"), systemImage: "trash", role: .destructive, action: delete)
            } preview: {
                ExpenseRow(entry: entry)
                    // Context previews are hosted separately from the navigation row.
                    // Supply the model used by category styling and restore feedback.
                    .environmentObject(model)
                    .padding(20).frame(idealWidth: 320, maxWidth: 360)
                    .fixedSize(horizontal: false, vertical: true)
                    .background(IslandTheme.card, in: RoundedRectangle(cornerRadius: 20))
                    .accessibilityElement(children: .combine)
            }
    }
}

private struct LedgerFilterChip: View {
    @Environment(\.locale) private var uiLocale
    let title: String
    let remove: () -> Void
    var body: some View {
        let _ = uiLocale.identifier
        Button(action: remove) {
            HStack(spacing: 6) {
                Text(title)
                Image(systemName: "xmark.circle.fill").accessibilityHidden(true)
            }.font(.subheadline).padding(.horizontal, 12).padding(.vertical, 9)
                .background(Color.accentColor.opacity(0.10), in: Capsule())
                .frame(minHeight: 44)
        }.buttonStyle(.borderless)
            .accessibilityLabel(tr("移除筛选：", "Remove filter: ", "Buang penapis: ") + title)
    }
}

/// The filters in use, as chips under the ledger summary; each chip removes its filter.
/// Filters are chosen from the toolbar's filter menu.
private struct LedgerActiveFilters: View {
    @Environment(\.locale) private var uiLocale
    @Binding var filter: LedgerFilter
    @Binding var provider: String
    var body: some View {
        let _ = uiLocale.identifier
        if filter.active || provider != "all" {
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    if !filter.category.isEmpty {
                        LedgerFilterChip(title: categoryLabel(filter.category)) { filter.category = "" }
                    }
                    if provider != "all" {
                        LedgerFilterChip(title: sourceLabel(provider)) { provider = "all" }
                    }
                    if !filter.source.isEmpty {
                        LedgerFilterChip(title: tr("账目来源：", "Entry source: ", "Sumber rekod: ") + sourceLabel(filter.source)) { filter.source = "" }
                    }
                    if !filter.minimum.isEmpty {
                        LedgerFilterChip(title: "≥ RM " + filter.minimum) { filter.minimum = "" }
                    }
                    if !filter.maximum.isEmpty {
                        LedgerFilterChip(title: "≤ RM " + filter.maximum) { filter.maximum = "" }
                    }
                }
            }.scrollIndicators(.hidden).accessibilityIdentifier("ledger.filters.chips")
                .transition(.opacity)
        }
    }
}

private enum LedgerSheetRoute: Identifiable {
    case new(Date), filter, edit(Expense), income, categories([Expense])
    var id: String {
        switch self {
        case .new: return "manual-entry"
        case .filter: return "filters"
        case .edit(let entry): return "edit-" + entry.id
        case .income: return "manual-income"
        case .categories: return "quick-categories"
        }
    }
}

struct LedgerExpenseDestination: Hashable { let id: String }

/// A day of the Ledger: its date and what it cost me. The same personal spending the
/// month's total adds up, so the days of a month add up to it.
private struct LedgerDayHeader: View {
    let day: LedgerDayGroup
    let today: Date
    @Environment(\.dynamicTypeSize) private var typeSize
    var body: some View {
        let spent = day.spending
        let large: Bool = typeSize.isAccessibilitySize
        let layout: AnyLayout = large ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
        layout {
            Text(ledgerDayTitle(day.date, today: today)).font(.subheadline.weight(.semibold))
            if !large { Spacer(minLength: 8) }
            if spent > 0 {
                // Grey: the payments below carry the red, and a day is only their sum.
                Text(AccountDirection.outgoing.formattedAmount(spent)).font(.subheadline).monospacedDigit()
                    .ledgerAmountMotion(-spent)
            }
        }
        .foregroundStyle(Color.secondary)
        .textCase(nil)
        .accessibilityElement(children: .combine)
    }
}

/// What the strip of days needs from a month: what each day cost, and which day a tap means.
enum LedgerDayStripPlan {
    /// The month's spending, one figure a day from the 1st.
    static func amounts(_ days: [LedgerDayGroup], month: Date, calendar: Calendar = .app) -> [Int] {
        let length: Int = calendar.range(of: .day, in: .month, for: month)?.count ?? 31
        var result = [Int](repeating: 0, count: length)
        for day in days where calendar.isDate(day.date, equalTo: month, toGranularity: .month) {
            let index: Int = calendar.component(.day, from: day.date) - 1
            if result.indices.contains(index) { result[index] += max(0, day.spending) }
        }
        return result
    }
    /// The day with records nearest to the one under the finger: a bar is narrower than a fingertip. Two equally near:
    /// the later one, which is higher in the list.
    static func nearest(_ day: Int, among days: [Int]) -> Int? {
        days.min { (a: Int, b: Int) -> Bool in
            abs(a - day) == abs(b - day) ? a > b : abs(a - day) < abs(b - day)
        }
    }
}

/// The month as a row of thin bars, one a day. It shows where the expensive days are, and a tap goes to that day.
private struct LedgerDayStrip: View {
    let days: [LedgerDayGroup]
    let month: Date
    let today: Date
    let open: (LedgerDayGroup) -> Void
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .caption2) private var markHeight: CGFloat = 14
    private let height: CGFloat = 30
    var body: some View {
        let amounts: [Int] = LedgerDayStripPlan.amounts(days, month: month)
        let largest: Int = max(1, amounts.max() ?? 1)
        let current: Int = Calendar.app.isDate(month, equalTo: today, toGranularity: .month) ? Calendar.app.component(.day, from: today) : 0
        let marks: [Int] = typeSize.isAccessibilitySize ? [1, 15] : [1, 8, 15, 22, 29]
        VStack(spacing: 4) {
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(amounts.indices, id: \.self) { index in
                    let cents: Int = amounts[index]
                    Capsule()
                        .fill(cents == 0 ? Color.secondary.opacity(0.22) : IslandTheme.accent.opacity(index + 1 == current ? 1 : 0.5))
                        .frame(height: cents == 0 ? 3 : max(5, height * CGFloat(cents) / CGFloat(largest)))
                        .frame(maxWidth: .infinity)
                }
            }
            .frame(height: height, alignment: .bottom)
            .animation(reduceMotion ? nil : YueJiMotion.meter, value: amounts)
            HStack(spacing: 3) {
                ForEach(amounts.indices, id: \.self) { index in
                    // Only a few days are named; each name is centred under its own bar.
                    Color.clear.frame(maxWidth: .infinity).frame(height: 1)
                        .overlay(alignment: .top) {
                            if marks.contains(index + 1) { Text(String(index + 1)).fixedSize() }
                        }
                }
            }
            .font(.caption2).monospacedDigit().foregroundStyle(.secondary)
            .frame(height: markHeight, alignment: .top)
        }
        .overlay {
            GeometryReader { proxy in
                Color.clear.contentShape(Rectangle())
                    .onTapGesture { location in tap(at: location.x, width: proxy.size.width, count: amounts.count) }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("每天的消费", "Spending by day", "Belanja mengikut hari"))
        .accessibilityIdentifier("ledger.days")
    }
    private func tap(at x: CGFloat, width: CGFloat, count: Int) {
        guard width > 0, count > 0 else { return }
        let day: Int = min(count, max(1, Int(x / width * CGFloat(count)) + 1))
        let numbers: [Int] = days.map { Calendar.app.component(.day, from: $0.date) }
        guard let wanted = LedgerDayStripPlan.nearest(day, among: numbers), let index = numbers.firstIndex(of: wanted) else { return }
        FeedbackHaptics.selection()
        open(days[index])
    }
}

/// "Today · 23 Dec", "Yesterday · 22 Dec", then "Monday 21 Dec". The month above the list gives the year.
func ledgerDayTitle(_ date: Date, today: Date) -> String {
    let calendar = Calendar.app
    let locale = Locale(identifier: AppLanguage.localeID)
    let short: String = date.formatted(.dateTime.day().month(.abbreviated).locale(locale))
    if calendar.isDate(date, inSameDayAs: today) { return tr("今天", "Today", "Hari ini") + " · " + short }
    if let yesterday = calendar.date(byAdding: .day, value: -1, to: today), calendar.isDate(date, inSameDayAs: yesterday) {
        return tr("昨天", "Yesterday", "Semalam") + " · " + short
    }
    return date.formatted(.dateTime.weekday(.wide).day().month(.abbreviated).locale(locale))
}

/// Heads a month of search matches from outside the month on screen; its button shows that month.
private struct LedgerOtherMonthHeader: View {
    let month: Date
    let first: Bool
    let show: () -> Void
    var body: some View {
        let name: String = month.formatted(.dateTime.year().month(.wide).locale(Locale(identifier: AppLanguage.localeID)))
        let title: String = first ? tr("其他月份 · ", "Other months · ", "Bulan lain · ") + name : name
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title)
            Spacer(minLength: 8)
            Button(tr("前往此月", "Go to month", "Pergi ke bulan"), action: show)
                .font(.footnote.weight(.semibold))
                .buttonStyle(.borderless)
                .accessibilityLabel(tr("前往 ", "Go to ", "Pergi ke ") + name)
        }
    }
}

// Scroll bookkeeping is not presentation state. Updating it must not invalidate
// the entire ledger list while rows move through the viewport.
private final class LedgerScrollAnchors {
    var values: [LedgerTimelineQuery: String] = [:]
}

struct ExpensesView: View {
    @Environment(\.locale) private var uiLocale
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .largeTitle) private var totalSize: CGFloat = 36
    @EnvironmentObject var model: LedgerModel
    var isActive: Bool = true
    /// A month to show, from the Overview's "View all"; cleared once shown.
    var monthRequest: Binding<LedgerMonthRequest?> = .constant(nil)
    @State private var filter = LedgerFilter()
    @State private var providerFilter = "all"
    @State private var deletingNotice: TNGNotice?
    @State private var deletingIncome: IncomeEntry?
    @Namespace private var expenseTransition
    @State private var sheet: LedgerSheetRoute?
    @State private var path = NavigationPath()
    @SceneStorage("ledgerShownMonth") private var monthTimestamp: Double = ShownMonth.followsCalendar
    /// Changes when the day does, so a new month is drawn.
    @State private var today = Date()
    private var month: Date {
        get { model.isPreview ? Date() : ShownMonth.date(monthTimestamp) }
        nonmutating set { monthTimestamp = ShownMonth.stored(newValue) }
    }
    /// Heads the total; only the current month is called "this month".
    private var totalTitle: String {
        if filtering || !search.isEmpty { return tr("筛选结果 · 我的消费", "Filtered · my spending", "Ditapis · belanja saya") }
        if Calendar.app.isDate(month, equalTo: today, toGranularity: .month) {
            return tr("本月 · 我的消费", "This month · my spending", "Bulan ini · belanja saya")
        }
        return tr("我的消费", "My spending", "Belanja saya")
    }
    private var monthBinding: Binding<Date> { Binding(get: { month }, set: { month = $0 }) }
    @State private var search = ""
    @State private var deleting: Expense?
    @State private var timeline = LedgerTimelineSnapshot()
    @State private var loadedQuery: LedgerTimelineQuery?
    @State private var scrollAnchors = LedgerScrollAnchors()
    @State private var focusedSave: UUID?
    // Never clear a filter or switch months just to play feedback.
    private var savedFocusTarget: String? {
        guard isActive, sheet == nil, path.isEmpty, loadedQuery == query,
              let feedback = model.restoredFeedback, feedback.id != focusedSave,
              feedback.date.timeIntervalSinceNow > -15, let id = feedback.savedExpenseID,
              timeline.expenses.contains(where: { $0.id == id }) else { return nil }
        return "expense:" + id
    }
    private var query: LedgerTimelineQuery {
        LedgerTimelineQuery(revision: model.ledgerRevision, month: month, search: search, filter: filter, provider: providerFilter)
    }
    private var filtering: Bool { filter.active || providerFilter != "all" }
    /// The month's total as the Overview writes it, with the number of records on the caption's line.
    private var monthTotal: some View {
        let count: String = tr("\(timeline.count) 笔记录", LocalizedPhrase("\(timeline.count) entries"), "\(timeline.count) rekod")
        let captions = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
        return VStack(alignment: .leading, spacing: 2) {
            captions {
                Text(totalTitle)
                    .font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                    .textCase(.uppercase)
                if !typeSize.isAccessibilitySize { Spacer(minLength: 8) }
                Text(count).font(.footnote).foregroundStyle(.secondary)
            }
            HeroAmount(cents: timeline.personal, size: totalSize)
                .id(loadedQuery == nil)
                .opacity(loadedQuery == nil ? 0 : 1)
                .minimumScaleFactor(0.6).lineLimit(1)
                .accessibilityLabel(money(timeline.personal))
            if timeline.reimbursementOutstanding > 0 {
                Text(tr("待报销垫付款：", "Outstanding advances: ", "Pendahuluan belum diterima: ") + money(timeline.reimbursementOutstanding))
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    private func clearFilters() {
        withAnimation(reduceMotion ? nil : YueJiMotion.rows) { filter = LedgerFilter(); providerFilter = "all" }
    }
    var body: some View {
        let _ = uiLocale.identifier
        let _ = today
        let requestedMonth = month
        let query = self.query
        let days = timeline.days
        let scrollKey = LedgerTimelineQuery(revision: 0, month: month, search: search, filter: filter, provider: providerFilter)
        NavigationStack(path: $path) {
            ScrollViewReader { listReader in
            List {
                // The month and its total head the list like a balance; the payments follow
                // as plain rows, as Messages lists conversations.
                Section {
                    MonthPicker(month: monthBinding)
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
                    monthTotal
                        .modifier(MonthSummaryMotion(month: loadedQuery?.month))
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                    if days.count > 2 && search.isEmpty {
                        LedgerDayStrip(days: days, month: days.first?.date ?? month, today: today) { day in
                            guard let first = day.entries.first else { return }
                            // Just under the day's heading, which stays pinned at the top.
                            withAnimation(!reduceMotion && ElegantMotion.enabled ? YueJiMotion.content : nil) {
                                listReader.scrollTo(first.id, anchor: UnitPoint(x: 0.5, y: 0.015))
                            }
                        }
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 2, trailing: 16))
                    }
                    LedgerActiveFilters(filter: $filter, provider: $providerFilter)
                        .listRowSeparator(.hidden)
                    LedgerCategoryTabs(selection: $filter.category, categories: model.ledger.categoryNames)
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 0))
                        .id("ledger-top")
                        .animation(reduceMotion ? nil : YueJiMotion.rows, value: filter)
                        .animation(reduceMotion ? nil : YueJiMotion.rows, value: providerFilter)
                        .listRowSeparator(.hidden)
                }
                .listRowBackground(Color.clear)
                if loadedQuery == nil {
                    ProgressView(tr("正在加载账本…", "Loading ledger…", "Memuatkan lejar…"))
                        .accessibilityIdentifier("ledger.loading")
                }
                if timeline.count == 0 && loadedQuery != nil && !timeline.otherMonths.isEmpty {
                    Text(tr("这个月没有符合的记录，下面是其他月份的结果。", "Nothing this month. Matches from other months are below.", "Tiada padanan bulan ini. Padanan dari bulan lain di bawah."))
                        .font(.footnote).foregroundStyle(.secondary)
                        .listRowBackground(Color.clear).listRowSeparator(.hidden)
                        .accessibilityIdentifier("ledger.otherMonthsOnly")
                }
                if timeline.count == 0 && loadedQuery != nil && timeline.otherMonths.isEmpty {
                    let filtered = filter.active || !search.isEmpty || providerFilter != "all"
                    IslandEmptyState(title: tr("暂无记录", "No entries", "Tiada rekod"),
                        message: filtered
                             ? tr("试试其他关键词，或清除筛选。", "Try another search or clear your filters.", "Cuba carian lain atau kosongkan penapis.")
                             : tr("为这个月记一笔，日期会保留在所选月份。", "Add an expense for the selected month.", "Tambah belanja untuk bulan dipilih."),
                        mood: filtered ? .worried : .sleepy) {
                        if filter.active || !search.isEmpty || providerFilter != "all" {
                            Button(tr("清除筛选与搜索", "Clear filters and search", "Kosongkan penapis dan carian")) { filter = LedgerFilter(); search = ""; providerFilter = "all" }
                        } else {
                            Button(tr("记一笔", "Add entry", "Tambah rekod")) { if sheet == nil { sheet = .new(dateForNewExpense(in: month)) } }.yuejiActionButton()
                        }
                    }.listRowBackground(Color.clear).listRowSeparator(.hidden).transition(.opacity)
                }
                ForEach(days) { day in
                    Section {
                        ForEach(day.entries) { item in
                            Group {
                            switch item {
                            case .accountTransfer(let transfer):
                                LedgerAccountTransferRow(transfer: transfer)
                            case .settlement(let record):
                                NavigationLink { SettlementDetailView(id: record.id).yuejiZoom(id: item.id, namespace: expenseTransition) } label: {
                                    SettlementPaymentRow(record: record, timeOnly: true)
                                        .yuejiZoomSource(id: item.id, namespace: expenseTransition)
                                }
                            case .transfer(let notice):
                                NavigationLink { TNGTimelineDetail(notice: notice).yuejiZoom(id: item.id, namespace: expenseTransition) } label: {
                                    TNGTimelineRow(notice: notice, repaymentPreview: timeline.repaymentPreviews[notice.id], timeOnly: true)
                                        .modifier(RestoredRecordHighlight(recordID: notice.id, notice: true))
                                        .yuejiZoomSource(id: item.id, namespace: expenseTransition)
                                }
                                .modifier(AutomaticRecordDeleteActions { deletingNotice = notice })
                            case .income(let entry):
                                NavigationLink { IncomeDetailView(id: entry.id).yuejiZoom(id: "income:" + entry.id, namespace: expenseTransition) } label: {
                                    IncomeRow(entry: entry, timeOnly: true)
                                        .yuejiZoomSource(id: "income:" + entry.id, namespace: expenseTransition)
                                }
                                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                    Button { deletingIncome = entry } label: {
                                        Label(tr("删除", "Delete", "Padam"), systemImage: "trash")
                                    }.tint(.red)
                                }
                            case .expense(let entry):
                            NavigationLink(value: LedgerExpenseDestination(id: entry.id)) {
                                ExpenseRow(entry: entry, timeOnly: true).foregroundStyle(.primary)
                                    .yuejiZoomSource(id: "expense:" + entry.id, namespace: expenseTransition)
                            }
                                .guideTarget(entry.id == "guide-lunch" ? "ledger.expense" : "ledger.other")
                                .swipeActions(edge: .leading, allowsFullSwipe: false) {
                                    Button { sheet = .categories([entry]) } label: {
                                        Label(tr("改分类", "Category", "Kategori"), systemImage: "tag")
                                    }.tint(.teal).disabled(!model.ledger.canQuickCategorise(entry))
                                }
                                // Two round actions, as in the kit's Messages swipe actions.
                                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                    Button { deleting = entry } label: {
                                        Label(tr("删除", "Delete", "Padam"), systemImage: "trash")
                                    }.tint(.red)
                                    Button { if sheet == nil { sheet = .edit(entry) } } label: {
                                        Label(tr("编辑", "Edit", "Edit"), systemImage: "pencil")
                                    }.tint(.indigo)
                                }
                                .modifier(ExpenseContextActions(entry: entry,
                                    edit: { if sheet == nil { sheet = .edit(entry) } },
                                    delete: { deleting = entry }))
                            }
                            }
                            .id(item.id)
                            .onGeometryChange(for: Bool.self) { geometry in
                                let frame = geometry.frame(in: .named("ledger-list"))
                                return frame.minY >= 0 && frame.minY < 100
                            } action: { atTop in
                                guard isActive, atTop, path.isEmpty, loadedQuery == query else { return }
                                if scrollAnchors.values.count > 24 { scrollAnchors.values.removeAll() }
                                scrollAnchors.values[scrollKey] = item.id
                            }
                        }
                        // On the rows only: a section's row background reaches its heading too, and would clear the one
                        // the system puts behind it while it is pinned over the rows.
                        .listRowBackground(Color.clear)
                    } header: { LedgerDayHeader(day: day, today: today) }
                }
                // A search also finds entries from other months, newest month first, each opening its own page.
                ForEach(timeline.otherMonths) { group in
                    Section {
                        ForEach(group.entries) { entry in
                            NavigationLink(value: LedgerExpenseDestination(id: entry.id)) {
                                ExpenseRow(entry: entry).foregroundStyle(.primary)
                                    .yuejiZoomSource(id: "expense:" + entry.id, namespace: expenseTransition)
                            }
                            .modifier(ExpenseContextActions(entry: entry,
                                edit: { if sheet == nil { sheet = .edit(entry) } },
                                delete: { deleting = entry }))
                        }
                        .listRowBackground(Color.clear)
                    } header: {
                        LedgerOtherMonthHeader(month: group.month, first: group.id == timeline.otherMonths.first?.id) {
                            month = group.month
                        }
                    }
                }
                if timeline.otherMonthsLimited {
                    Text(tr("只列出其他月份最近的 50 笔。输入更多字词可缩小范围。", "Only the 50 newest matches from other months are listed. Type more to narrow it down.", "Hanya 50 padanan terbaru dari bulan lain disenaraikan. Taip lagi untuk mengecilkan carian."))
                        .font(.footnote).foregroundStyle(.secondary)
                        .listRowBackground(Color.clear).listRowSeparator(.hidden)
                }
            }
                .coordinateSpace(name: "ledger-list")
                .task(id: savedFocusTarget) {
                    guard let target = savedFocusTarget else { return }
                    await Task.yield()
                    guard !Task.isCancelled, savedFocusTarget == target else { return }
                    withAnimation(!reduceMotion && ElegantMotion.enabled ? YueJiMotion.content : nil) {
                        listReader.scrollTo(target, anchor: .center)
                    }
                    focusedSave = model.restoredFeedback?.id
                }
                .navigationDestination(for: LedgerExpenseDestination.self) { destination in
                    ExpenseDetailView(id: destination.id, embeddedInNavigation: true)
                        .yuejiZoom(id: "expense:" + destination.id, namespace: expenseTransition)
                }
                .task(id: isActive ? query : nil) {
                    guard isActive, loadedQuery != query else { return }
                    do {
                        let fresh = try await model.timeline(month: requestedMonth, query: query)
                        guard !Task.isCancelled, isActive, self.query == query else { return }
                        // Commit only the latest completed result. Animate structural
                        // changes, not every search keystroke or background refresh.
                        let changingSelection = loadedQuery.map {
                            $0.month != query.month || $0.filter != query.filter || $0.provider != query.provider
                        } ?? false
                        let changingEmptyState = loadedQuery != nil && (timeline.count == 0) != (fresh.count == 0)
                        let removingRows = loadedQuery?.month == query.month && !changingSelection && loadedQuery?.search == query.search && (
                            !Set(timeline.expenses.map(\.id)).subtracting(Set(fresh.expenses.map(\.id))).isEmpty ||
                            !Set(timeline.transfers.map(\.id)).subtracting(Set(fresh.transfers.map(\.id))).isEmpty ||
                            timeline.count > fresh.count)
                        let returningRows = model.restoredFeedback.map { feedback in
                            let expenses = feedback.expenseIDs.intersection(Set(fresh.expenses.map(\.id))).subtracting(Set(timeline.expenses.map(\.id)))
                            let notices = feedback.noticeIDs.intersection(Set(fresh.transfers.map(\.id))).subtracting(Set(timeline.transfers.map(\.id)))
                            return feedback.date.timeIntervalSinceNow > -3 && (!expenses.isEmpty || !notices.isEmpty)
                        } ?? false
                        let savedAnchor = scrollAnchors.values[scrollKey]
                        withAnimation(!reduceMotion && (changingSelection || changingEmptyState || returningRows || removingRows) ? YueJiMotion.rows : nil) {
                            timeline = fresh
                            loadedQuery = query
                        }
                        if changingSelection {
                            await Task.yield()
                            guard !Task.isCancelled, self.query == query else { return }
                            let available = Set(fresh.days.flatMap { $0.entries.map(\.id) })
                            let target = savedAnchor.flatMap { available.contains($0) ? $0 : nil } ?? "ledger-top"
                            var transaction = Transaction(); transaction.disablesAnimations = true
                            withTransaction(transaction) { listReader.scrollTo(target, anchor: .top) }
                        }
                    } catch is CancellationError { return }
                    catch {
                        guard !Task.isCancelled, isActive, self.query == query else { return }
                        timeline = LedgerTimelineSnapshot(); loadedQuery = query
                        model.error = error.localizedDescription
                    }
                }
                .refreshable { await model.refresh(postRecurring: false) }
                .sheet(item: $sheet) { route in
                    switch route {
                    case .filter:
                        LedgerFilterEditor(value: filter) { value in
                            filter = value
                        }
                            .presentationDetents([.medium, .large])
                            .ledgerFeedback(modal: true)
                    case .new(let date): ExpenseEditor(original: nil, initialDate: date)
                    case .edit(let expense): ExpenseEditor(original: expense)
                    case .income: IncomeEditor()
                    case .categories(let entries): LedgerCategoryBatch(entries: entries).ledgerFeedback(modal: true)
                    }
                }
                .listSectionSpacing(4)
                .yuejiPlainListSurface().navigationTitle(tr("账本", "Ledger", "Lejar")).navigationBarTitleDisplayMode(.large)
                .searchable(text: $search, prompt: tr("商户、分类、转账对象", "Merchant, category, transfer party", "Peniaga, kategori, pihak pindahan"))
                .toolbar {
                    // A glass menu with checkmarks, like the filter menu of the kit's Messages.
                    ToolbarItem(placement: .topBarLeading) {
                        Menu {
                            Picker(selection: $filter.category) {
                                Text(tr("全部分类", "All categories", "Semua kategori")).tag("")
                                ForEach(model.ledger.categoryNames, id: \.self) { model.ledger.categoryChoice($0).tag($0) }
                            } label: {
                                Label(tr("分类", "Category", "Kategori"), systemImage: "square.grid.2x2")
                            }.pickerStyle(.menu)
                            Picker(selection: $providerFilter) {
                                Text(tr("全部来源", "All sources", "Semua sumber")).tag("all")
                                ForEach(timeline.sources, id: \.self) { Label(sourceLabel($0), systemImage: ledgerSourceSymbol($0)).tag($0) }
                            } label: {
                                Label(tr("来源", "Source", "Sumber"), systemImage: "tray.full")
                            }.pickerStyle(.menu)
                            Divider()
                            Button { if sheet == nil { sheet = .filter } } label: {
                                Label(tr("金额与更多条件", "Amount & more filters", "Amaun dan penapis lain"), systemImage: "slider.horizontal.3")
                            }
                            if filtering {
                                Button(role: .destructive) { clearFilters() } label: {
                                    Label(tr("清除筛选", "Clear filters", "Kosongkan penapis"), systemImage: "xmark.circle")
                                }
                            }
                        } label: {
                            Image(systemName: filtering ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                        }
                        .accessibilityLabel(filtering ? tr("筛选已启用", "Filters active", "Penapis aktif") : tr("筛选", "Filter", "Tapis"))
                        .accessibilityIdentifier("ledger.filters.toggle")
                        .guideTarget("ledger.filter")
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu {
                            Button { if sheet == nil { sheet = .income } } label: {
                                Label(tr("记录收入", "Record income", "Rekod pendapatan"), systemImage: "plus.circle.fill")
                            }
                            NavigationLink(tr("检查重复账目", "Review possible duplicates", "Semak rekod pendua")) { DuplicateReviewView() }
                        } label: { Image(systemName: "ellipsis.circle") }
                            .accessibilityLabel(tr("更多工具", "More tools", "Alat lain"))
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { if sheet == nil { sheet = .new(dateForNewExpense(in: month)) } } label: { Image(systemName: "plus") }
                            .accessibilityLabel(tr("记一笔", "Add entry", "Tambah rekod"))
                            .yuejiZoomSource(id: "new-expense", namespace: expenseTransition)
                    }
                }
                .modifier(ExpenseDeletionConfirmation(expense: $deleting))
                .modifier(AutomaticRecordDeletionConfirmation(notice: $deletingNotice))
                .modifier(IncomeDeletionConfirmation(entry: $deletingIncome))
                .onChange(of: monthRequest.wrappedValue, initial: true) { _, request in
                    guard let request else { return }
                    path = NavigationPath()
                    month = request.month
                    monthRequest.wrappedValue = nil
                }
            }
        }
        .modifier(CalendarFollower(today: $today, storedMonth: $monthTimestamp))
    }
}

private struct TNGTimelineDetail: View {
    @Environment(\.locale) private var uiLocale
    @EnvironmentObject private var model: LedgerModel
    let notice: TNGNotice
    var body: some View {
        let _ = uiLocale.identifier
        Group {
            if let id = model.notice(id: notice.id)?.expenseID, model.expense(id: id) != nil {
                ExpenseDetailView(id: id, embeddedInNavigation: true)
            } else if notice.kind == "incoming" { TNGIncomingView(id: notice.id) }
            else { TNGNoticeView(id: notice.id) }
        }
    }
}

struct TNGTimelineRow: View {
    @Environment(\.locale) private var uiLocale
    let notice: TNGNotice
    var repaymentPreview: RepaymentPurchasePreview? = nil
    /// In the Ledger the day is already above the row.
    var timeOnly = false
    private var movementLabel: String {
        if notice.status == "reimbursement" { return tr("报销到账", "Reimbursement received", "Tuntutan diterima") }
        if notice.status == "repayment" { return tr("对方还款", "Friend repayment", "Bayaran balik rakan") }
        if notice.status == "settlement" { return tr("还款／结算", "Repayment / settlement", "Bayaran balik / penyelesaian") }
        switch notice.accountDirection {
        case .incoming: return tr("转入", "Incoming", "Masuk")
        case .outgoing: return tr("转出", "Outgoing", "Keluar")
        case .neutral: return tr("方向待确认", "Direction unconfirmed", "Arah belum disahkan")
        }
    }
    var body: some View {
        let _ = uiLocale.identifier
        let party: String = (notice.party ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let pending: Bool = notice.status == "pending"
        RecordRow(symbol: ledgerSourceSymbol(notice.provider), color: tint, title: party.isEmpty ? movementLabel : party) {
            TransactionAmount(cents: notice.cents ?? 0, direction: notice.accountDirection)
        } details: {
            Text(facts(named: !party.isEmpty)).font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if let repaymentPreview {
                Text(tr("用于：", "For: ", "Untuk: ") + repaymentPreview.label)
                    .font(.footnote).foregroundStyle(.secondary).lineLimit(3)
                    .accessibilityIdentifier("ledger.repayment.purchases")
            }
            Label(tngStatus(notice), systemImage: pending ? "clock.fill" : "checkmark.circle")
                .labelStyle(.tight).font(.footnote)
                .foregroundStyle(pending ? Color.orange : Color.secondary)
        }
    }
    private var tint: Color {
        switch notice.accountDirection {
        case .incoming: return IncomeStyle.tint
        case .outgoing: return IslandPalette.sky
        case .neutral: return IslandPalette.pebble
        }
    }
    /// What the movement is, through which account, and when; the name above it says with whom.
    private func facts(named: Bool) -> String {
        var parts: [String] = named ? [movementLabel] : []
        parts.append(sourceLabel(notice.provider) + (notice.accountSuffix.map { " ••••" + $0 } ?? ""))
        if !timeOnly { parts.append(recordDay(notice.date)) }
        if let time = recordTime(notice.date) { parts.append(time) }
        if notice.usesReceivedDate { parts.append(tr("接收时间", "received time", "masa diterima")) }
        return parts.joined(separator: " · ")
    }
}
