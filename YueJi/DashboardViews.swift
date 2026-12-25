import SwiftUI
import UniformTypeIdentifiers
import UIKit

private let ink = IslandTheme.accent

/// Pages the Overview's quick actions and section links open.
enum OverviewRoute: Hashable { case receipt, automation, savings, travel, protection, insights, comparison(Date), year(Date), stars }

struct DashboardView: View {
    @Environment(\.locale) private var uiLocale
    @Environment(\.ambientActive) private var isActive
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Shows Ledger on the given month; "View all" on the recent entries calls it.
    var openLedger: (Date) -> Void = { _ in }
    @Namespace private var navigationMotion
    @EnvironmentObject var model: LedgerModel
    @SceneStorage("overviewShownMonth") private var monthTimestamp: Double = ShownMonth.followsCalendar
    /// Changes when the day does, so the month, today's spending and the date are drawn again.
    @State private var today = Date()
    /// Hides the spending summary's amounts and the trend values.
    @AppStorage("hideOverviewAmounts") private var hideAmounts = false
    @AppStorage(DailyStars.settingKey) private var starred = true
    @AppStorage(Festival.settingKey) private var festivals = true
    @AppStorage(Festival.previewKey) private var festivalPreview = ""
    private var festive: Bool { festivals && Festival.showing(on: today, preview: festivalPreview) != nil }
    /// On iOS 26 and later the greeting sits under the title. A festival's card, and earlier systems, keep a row for it.
    private var greetsInRow: Bool {
        if #available(iOS 26.0, *) { return festive }
        return true
    }
    /// The header amount, larger than a title like a banking app's balance; scales with Dynamic Type.
    @ScaledMetric(relativeTo: .largeTitle) private var heroSize: CGFloat = 44
    /// Every page the Overview opens by route, Insights & plans included, so Back always returns one step.
    @State private var path = NavigationPath()
    @State private var adding = false
    /// A recent payment being edited, split or repeated.
    @State private var entryForm: EntryForm?
    @State private var deletingExpense: Expense?
    @State private var budgetText = ""
    @State private var budgeting = false
    /// Income or a transfer, from the quick actions.
    @State private var quickForm: QuickForm?
    @State private var focusedSave: UUID?
    /// The year's story while it plays, from mid-December to the end of January.
    @State private var story: StoryOpening?
    private var savedFocusTarget: String? {
        guard isActive, !adding, entryForm == nil, path.isEmpty,
              loadedSummary == model.overviewQuery(month: month),
              let feedback = model.restoredFeedback, feedback.id != focusedSave,
              feedback.date.timeIntervalSinceNow > -15, let id = feedback.savedExpenseID,
              recentEntries.contains(where: { $0.id == id }) else { return nil }
        return "expense:" + id
    }
    private var month: Date { model.isPreview ? Date() : ShownMonth.date(monthTimestamp) }
    private var monthBinding: Binding<Date> { Binding(get: { month }, set: { monthTimestamp = ShownMonth.stored($0) }) }
    @State private var summary = OverviewSnapshot()
    @State private var loadedSummary: LedgerTimelineQuery?
    @State private var showingSettings = false
    @State private var trend: [SpendingTrendPoint] = []
    @State private var loadedTrend: LedgerTimelineQuery?
    /// What is unusual about the month's spending, and the month it was found for.
    @State private var alerts: [SpendingAlert] = []
    @State private var alertsMonth: String?
    /// Bumped when this month's budget passes 80%, is reached or is exceeded, so the status
    /// symbol wiggles once. Not on a month change or the first load.
    @State private var budgetAlertBeat = 0
    private var entries: [Expense] { summary.entries }
    private var personal: Int { summary.personal }
    private var budgetSpent: Int { entries.filter { $0.countsTowardDailyBudget }.reduce(0) { $0 + $1.personalSpending } }
    private var outsideBudget: Int { entries.filter { $0.tripID == nil && $0.excludedFromBudget == true }.reduce(0) { $0 + $1.personalSpending } }
    private var travelSpent: Int { entries.filter { $0.tripID != nil }.reduce(0) { $0 + $1.personalSpending } }
    private var monthBudget: MonthlyBudget { model.ledger.monthlyBudget(monthKey(month)) }
    /// Settings opens from the gear on the Overview, kept out of the body so its long modifier chain stays quick to check.
    private var settingsSheet: some View {
        SettingsView(onClose: { showingSettings = false })
            .environmentObject(model)
            .modifier(YueJiBarAppearance())
            .ledgerFeedback(modal: true)
    }
    /// Base monthly budget plus the income the person added to this month.
    private var budget: Int { monthBudget.total }
    /// Green while there's room, orange from 80%, red once over.
    private var budgetTint: Color {
        guard budget > 0 else { return ink }
        if budgetSpent > budget { return IslandPalette.coral }
        return Double(budgetSpent) / Double(budget) >= 0.8 ? IslandPalette.pumpkin : IslandPalette.mint
    }
    private var budgetStatus: String {
        if budgetSpent > budget { return tr("超出预算", "Over budget", "Melebihi bajet") }
        if budgetSpent == budget { return tr("已达预算", "Budget reached", "Bajet dicapai") }
        if Double(budgetSpent) / Double(max(budget, 1)) >= 0.8 { return tr("接近预算", "Approaching limit", "Menghampiri had") }
        return tr("预算充足", "On track", "Dalam bajet")
    }
    private var budgetSymbol: String {
        budgetSpent >= budget ? "exclamationmark.circle.fill" : (Double(budgetSpent) / Double(max(budget, 1)) >= 0.8 ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
    }
    private var budgetUsedPercent: Int { budget > 0 ? budgetSpent * 100 / budget : 0 }
    private struct BudgetStage: Equatable {
        let month: String
        let loaded: Bool
        /// 0 below 80%, 1 from 80%, 2 reached, 3 over.
        let level: Int
    }
    private var budgetStage: BudgetStage {
        var level = 0
        if budget > 0 {
            if budgetSpent > budget { level = 3 }
            else if budgetSpent == budget { level = 2 }
            else if budgetSpent * 5 >= budget * 4 { level = 1 }
        }
        let key = monthKey(month)
        return BudgetStage(month: key, loaded: loadedSummary?.month == key, level: level)
    }
    /// How far through the month: "77% of the month gone", or that spending is ahead of it.
    private func paceText(_ pace: BudgetPace) -> String {
        let gone = Int((pace.elapsed * 100).rounded())
        if !pace.ongoing {
            return pace.daysPassed >= pace.days ? tr("本月已结束", "Month ended", "Bulan telah berakhir")
                : tr("本月尚未开始", "Month not started", "Bulan belum bermula")
        }
        if pace.ahead {
            return tr("花得比时间快 · 本月已过 \(gone)%", LocalizedPhrase("Ahead of the month · \(gone)% gone"), "Mendahului bulan · \(gone)% berlalu")
        }
        return tr("本月已过 \(gone)%", LocalizedPhrase("\(gone)% of the month gone"), "\(gone)% bulan berlalu")
    }
    /// The dial beside its figures; stacked at accessibility text sizes.
    private var dialLayout: AnyLayout {
        typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 14))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 18))
    }
    private var owed: Int { summary.owed }
    /// The trend shows the latest six months while the selected month is among them, so
    /// tapping a bar keeps the bars in place; older months show the six ending there.
    private var trendEnd: Date {
        let calendar = Calendar.app
        let now = Date()
        guard let selected = calendar.dateInterval(of: .month, for: month)?.start,
              let current = calendar.dateInterval(of: .month, for: now)?.start,
              let gap = calendar.dateComponents([.month], from: selected, to: current).month else { return month }
        return (0..<6).contains(gap) ? now : month
    }
    static let maskedAmount = "RM ••••"
    private var hiddenAmountLabel: String { tr("金额已隐藏", "Amount hidden", "Amaun disembunyikan") }
    @ViewBuilder private func amount(_ cents: Int) -> some View {
        if hideAmounts {
            Text(Self.maskedAmount).accessibilityLabel(hiddenAmountLabel)
        } else {
            AnimatedMoney(cents: cents)
        }
    }
    private func amountText(_ cents: Int) -> String { hideAmounts ? Self.maskedAmount : money(cents) }
    @ViewBuilder private func screen(for route: OverviewRoute) -> some View {
        switch route {
        case .receipt: ReceiptScanView()
        case .automation: AutomationSetupView()
        case .savings: SavingsGoalsView()
        case .travel: TravelBooksView()
        case .protection: LedgerProtectionView()
        case .insights: insightsPage
        case .comparison(let month): SpendingComparisonView(month: month)
        case .year(let month): YearReviewView(month: month)
        case .stars: StarPathView()
        }
    }
    /// Worked out once per ledger change, not on every redraw of the Overview.
    private var watchItems: MoneyWatchItems {
        let dismissed: String = UserDefaults.standard.string(forKey: ChargeWatch.dismissedKey) ?? ""
        return DerivedCache.shared.value("overview.watch|" + dismissed, revision: model.ledgerRevision) {
            MoneyWatchItems(ledger: model.ledger, dismissed: ChargeWatch.parse(dismissed))
        }
    }
    var body: some View {
        let _ = uiLocale.identifier
        let _ = today
        loadingFigures(NavigationStack(path: $path) {
            ScrollViewReader { scroll in
            List {
                headerSection
                LedgerProtectionCard()
                PendingBookkeepingCard()
                budgetSection
                // Below the budget: directly under the header its night sky would lie behind the tab bar whenever the
                // page opens, and the bar's dark labels couldn't be read on it.
                StorySeasonCard(today: today, growth: navigationMotion, opening: $story)
                // One "Needs attention" card: unusual spending, last month's review, the BUDI95 quota and
                // charges worth a look. Absent when there is nothing.
                UnusualSpendingSection(alerts: alertsMonth == monthKey(month) ? alerts : [], month: month, hidden: hideAmounts, watch: watchItems)
                recentCard
                travelSection
                Section {
                    NavigationLink(value: OverviewRoute.insights) {
                        SimpleSettingsRow(title: tr("分析与计划", "Insights & plans", "Analisis & rancangan"), subtitle: tr("分类、趋势与储蓄", "Categories, trends and savings", "Kategori, trend dan simpanan"), symbol: "chart.bar.xaxis", color: IslandPalette.leaf)
                    }.accessibilityIdentifier("overview.insights")
                }
            }.yuejiDashboardSurface()
            .modifier(MoonPullReader())
            .onChange(of: model.restoredFeedback?.id) { _, _ in carrySavedEntry() }
            .navigationDestination(for: LedgerExpenseDestination.self) { destination in
                ExpenseDetailView(id: destination.id, embeddedInNavigation: true)
                    .yuejiZoom(id: "expense:" + destination.id, namespace: navigationMotion)
            }
            .task(id: savedFocusTarget) {
                guard let target = savedFocusTarget else { return }
                await Task.yield()
                guard !Task.isCancelled, savedFocusTarget == target else { return }
                withAnimation(!reduceMotion && ElegantMotion.enabled ? YueJiMotion.content : nil) {
                    scroll.scrollTo(target, anchor: .center)
                }
                focusedSave = model.restoredFeedback?.id
            }
            .navigationDestination(for: OverviewRoute.self) { route in screen(for: route) }
            .onChange(of: budgetStage) { old, new in
                // Only a change within the month already shown: new spending, not navigation.
                if old.month == new.month, old.loaded, new.loaded, new.level > old.level {
                    // After the entry's own chime, never over it.
                    ArrivalCue.shared.follow { budgetAlertBeat += 1; Feedback.play(.caution) }
                }
            }
            .navigationTitle(tr("概览", "Overview", "Ringkasan")).navigationBarTitleDisplayMode(.large)
            .modifier(OverviewSubtitle(festive: festive, settingsOpen: showingSettings))
            .toolbar { bar }
            .toolbar(.hidden, for: .bottomBar)
            .sheet(isPresented: $adding) {
                ExpenseEditor(original: nil, initialDate: dateForNewExpense(in: month))
            }
            .sheet(isPresented: $showingSettings) { settingsSheet }
            .sheet(item: $entryForm) { form in form.editor }
            .modifier(ExpenseDeletionConfirmation(expense: $deletingExpense))
            .alert(tr("月度预算 · MYR", "Monthly budget · MYR", "Bajet bulanan · MYR"), isPresented: $budgeting) {
                TextField("1500.00", text: $budgetText).keyboardType(.decimalPad)
                Button(tr("保存", "Save", "Simpan")) { do { let n = try toCents(budgetText); let key = monthKey(month); model.change { $0.budgets[key] = n } } catch { model.error = error.localizedDescription } }
                Button(tr("移除预算", "Remove budget", "Buang bajet"), role: .destructive) { let key = monthKey(month); model.change { $0.budgets.removeValue(forKey: key) } }
                Button(tr("取消", "Cancel", "Batal"), role: .cancel) {}
            } message: {
                if monthBudget.income > 0 {
                    Text(tr("这是基本预算。本月加入的收入 " + money(monthBudget.income) + " 另外计算，不受影响。", "This is the base budget. Income added this month (" + money(monthBudget.income) + ") stays on top of it.", "Ini bajet asas. Pendapatan yang ditambah bulan ini (" + money(monthBudget.income) + ") kekal di atasnya."))
                }
            }
            .sheet(item: $quickForm) { form in form.editor }
            }
        })
        .modifier(CalendarFollower(today: $today, storedMonth: $monthTimestamp))
        // While the story plays, the moon underneath it rests; the story's own moon doesn't.
        .environment(\.ambientActive, isActive && story == nil)
        .modifier(StoryDoor(opening: $story, growth: navigationMotion))
    }
    /// Loads the month's figures. The tasks belong to the whole stack, not to the Overview's list: Insights & plans changes
    /// the month too, and while it covers the list, the list's own tasks don't run.
    private func loadingFigures(_ stack: some View) -> some View {
        let requestedMonth = month
        let summaryQuery = model.overviewQuery(month: requestedMonth)
        let trendMonth = trendEnd
        let trendQuery = model.overviewQuery(month: trendMonth)
        return stack
            .task(id: summaryQuery) {
                guard loadedSummary != summaryQuery else { return }
                do {
                    let fresh = try await model.preparedOverview(month: requestedMonth, query: summaryQuery)
                    guard !Task.isCancelled, model.overviewQuery(month: month) == summaryQuery else { return }
                    // Animate the completed snapshot, never a stale/intermediate month.
                    let changingMonth = loadedSummary.map { $0.month != summaryQuery.month } ?? false
                    let changingEmptyState = loadedSummary != nil && (summary.entries.isEmpty != fresh.entries.isEmpty)
                    let removingRows = loadedSummary?.month == summaryQuery.month &&
                        !Set(summary.entries.map(\.id)).subtracting(Set(fresh.entries.map(\.id))).isEmpty
                    let returningRows = model.restoredFeedback.map {
                        $0.date.timeIntervalSinceNow > -3 && !$0.expenseIDs.intersection(Set(fresh.entries.map(\.id))).subtracting(Set(summary.entries.map(\.id))).isEmpty
                    } ?? false
                    withAnimation(!reduceMotion && ElegantMotion.enabled && (changingMonth || changingEmptyState || returningRows || removingRows) ? YueJiMotion.rows : nil) {
                        summary = fresh; loadedSummary = summaryQuery
                    }
                } catch is CancellationError { return }
                catch { model.error = error.localizedDescription }
            }
            .task(id: summaryQuery) {
                do {
                    let found = try await model.preparedSpendingAlerts(month: requestedMonth)
                    guard !Task.isCancelled, model.overviewQuery(month: month) == summaryQuery else { return }
                    withAnimation(reduceMotion || alertsMonth != summaryQuery.month ? nil : YueJiMotion.rows) {
                        alerts = found; alertsMonth = summaryQuery.month
                    }
                } catch {
                    // Supplementary, like the trend: the monthly summary reports ledger errors.
                    return
                }
            }
            .task(id: trendQuery) {
                guard loadedTrend != trendQuery else { return }
                do {
                    let points = try await model.preparedSpendingTrend(endingAt: trendMonth)
                    guard !Task.isCancelled, model.overviewQuery(month: trendEnd) == trendQuery else { return }
                    withAnimation(reduceMotion || loadedTrend == nil ? nil : YueJiMotion.content) {
                        trend = points; loadedTrend = trendQuery
                    }
                } catch {
                    // Supplementary: a cancelled or stale request waits for the next one, and the
                    // monthly summary above already reports ledger errors.
                    return
                }
            }
    }
    /// Insights & plans: where the month went, the trend, savings and payment details. The Overview's bar of
    /// categories and the last row both open it.
    private var insightsPage: some View {
        List {
            Section { MonthPicker(month: monthBinding).pageRow() }.listSectionSpacing(8)
            categoriesCard
            trendSection
            savingsSection
            balancesCard
            Section {
                NavigationLink { BudgetSavingsView(initialMonth: month, hidden: hideAmounts) } label: {
                    Label(tr("每月与全年预算结余", "Monthly & annual budget savings", "Baki bajet bulanan & tahunan"), systemImage: "chart.bar.xaxis")
                }.accessibilityIdentifier("overview.budgetSavings")
            }
        }.yuejiDashboardSurface().navigationTitle(tr("分析与计划", "Insights & plans", "Analisis & rancangan"))
    }
    /// The header sits on the page itself, like a banking app's balance: the month, its total beside the moon, where
    /// it went, today, then the quick actions. The cards follow. Its words line up with the title and the cards; the
    /// list rounds the section's corners, so the first and last rows keep a little clear of them.
    private var headerSection: some View {
        Section {
            Group {
                if greetsInRow {
                    OverviewGreeting()
                        .listRowInsets(EdgeInsets(top: festive ? 0 : 12, leading: 0, bottom: 8, trailing: 0))
                }
                MonthPicker(month: monthBinding)
                    .modifier(Arrives(order: 0))
                    .listRowInsets(EdgeInsets(top: 3, leading: 0, bottom: 0, trailing: 0))
                overviewHero
                    .modifier(Arrives(order: 1))
                    .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 6, trailing: 0))
                if personal > 0 {
                    CategoryRibbonRow(content: CategoryRibbonParts(totals: summary.categoryTotals), color: model.ledger.categoryTint) {
                        path.append(OverviewRoute.insights)
                    }
                    .modifier(Arrives(order: 2))
                    .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                }
                if showsThisMonth {
                    TodaySpendingRow(day: today) { addEntry() }
                        .modifier(Arrives(order: 3))
                        .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 8, trailing: 0))
                }
                quickActions
                    .listRowInsets(EdgeInsets(top: 10, leading: 0, bottom: 12, trailing: 0))
            }
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .listSectionSpacing(18)
        }
    }
    private var showsThisMonth: Bool { Calendar.app.isDate(month, equalTo: today, toGranularity: .month) }
    private var recentEntries: [Expense] { summary.recent }
    private var recentCard: some View {
        Section {
            if recentEntries.isEmpty {
                Text(tr("这个月还没有账目，记下第一笔吧。", "No entries this month. Add your first expense.", "Tiada rekod bulan ini. Tambah belanja pertama anda."))
                    .foregroundStyle(.secondary)
                    .transition(.opacity)
            }
            ForEach(recentEntries) { entry in
                NavigationLink(value: LedgerExpenseDestination(id: entry.id)) {
                    ExpenseRow(entry: entry).foregroundStyle(.primary)
                        .yuejiZoomSource(id: "expense:" + entry.id, namespace: navigationMotion)
                }
                .id("expense:" + entry.id)
                .modifier(ExpenseContextActions(entry: entry,
                    open: { form in guard !adding, entryForm == nil else { return }; entryForm = form },
                    delete: { deletingExpense = entry }))
            }
        } header: {
            DashboardSectionHeader(title: tr("最近账目", "Recent entries", "Rekod terkini"),
                                   actionTitle: recentEntries.isEmpty ? nil : viewAllTitle) {
                openLedger(month)
            }
        }
    }
    private var viewAllTitle: String { tr("查看全部", "View all", "Lihat semua") }
    /// Shortcuts as round buttons, like the quick actions of a banking app. They end the page's header.
    private var quickActions: some View {
        QuickActionBar {
            QuickActionButton(title: tr("扫描收据", "Scan receipt", "Imbas resit"), symbol: "doc.viewfinder", tint: IslandPalette.lagoon) {
                path.append(OverviewRoute.receipt)
            }.modifier(Arrives(order: 4, pops: true))
            QuickActionButton(title: tr("记收入", "Income", "Pendapatan"), symbol: "arrow.down.left", tint: IncomeStyle.tint,
                              identifier: "overview.recordIncome") { quickForm = .income }
                .modifier(Arrives(order: 5, pops: true))
            // Moving money needs two accounts; until then the place goes to setting up automatic recording.
            if model.ledger.bankAccounts.count > 1 {
                QuickActionButton(title: tr("转账", "Transfer", "Pindah wang"), symbol: "arrow.left.arrow.right", tint: IslandPalette.sky,
                                  identifier: "overview.transfer") { quickForm = .transfer }
                    .modifier(Arrives(order: 6, pops: true))
            } else {
                QuickActionButton(title: tr("自动记账", "Automation", "Automasi"), symbol: "bolt.fill", tint: IslandPalette.sky) {
                    path.append(OverviewRoute.automation)
                }.modifier(Arrives(order: 6, pops: true))
            }
            QuickActionButton(title: tr("储蓄目标", "Savings", "Simpanan"), symbol: "target", tint: IslandPalette.berry) {
                path.append(OverviewRoute.savings)
            }.modifier(Arrives(order: 7, pops: true))
        }
    }
    private func editBudget() {
        // Only the base is edited here; income added to the month stays as allocated.
        let base = monthBudget.base
        budgetText = base > 0 ? Currency.input(base, "MYR") : ""
        budgeting = true
    }
    /// The month's personal spending as a banking app shows a balance: a caption with the eye that hides amounts, the
    /// amount in large type, and what it already leaves out. The moon beside it says how much of the month is left.
    private var overviewHero: some View {
        VStack(alignment: .leading, spacing: 4) {
            heroLayout {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 0) {
                        Text(tr("本月个人消费", "Personal spending", "Belanja peribadi"))
                            .font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        HideAmountsButton()
                    }
                    heroAmount
                        .modifier(MonthSummaryMotion(month: loadedSummary?.month))
                }
                // The words take all the room the moon leaves. A spacer between them would share it out and shrink the amount.
                .frame(maxWidth: .infinity, alignment: .leading)
                MonthMoonColumn(month: month, today: today, resting: moonMood, facts: moonFacts,
                                mayGreet: { !model.isPreview && model.feedbackOwners.isVisible(nil) },
                                offer: storyOffer, growth: navigationMotion) { returnToThisMonth() }
            }
            Text(heroFootnote)
                .font(.footnote).foregroundStyle(.secondary)
                .contentTransition(.opacity)
                .modifier(MonthSummaryMotion(month: loadedSummary?.month))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    /// The gear, the days in a row and the +.
    @ToolbarContentBuilder private var bar: some ToolbarContent {
        // Tools has its own tab; Settings opens from here.
        ToolbarItem(placement: .topBarLeading) {
            Button { showingSettings = true } label: { ToolbarSymbol(name: "gearshape") }
                .accessibilityLabel(tr("设置", "Settings", "Tetapan"))
                .accessibilityIdentifier("overview.settings")
        }
        if starred {
            ToolbarItem(placement: .topBarTrailing) {
                StarChip(days: model.writtenDays, today: DayNumber.of(today), sample: model.isPreview) { path.append(OverviewRoute.stars) }
            }
            if #available(iOS 26.0, *) { ToolbarSpacer(.fixed, placement: .topBarTrailing) }
        }
        ToolbarItem(placement: .topBarTrailing) {
            NewEntryButton { addEntry() }
                .accessibilityIdentifier("overview.manualEntry")
        }
    }
    private func storyOffer() -> MoonOffer? {
        StorySeason.offer(model) { story = StoryOpening(story: $0, from: StoryOpening.moon) }
    }
    private func addEntry() {
        guard !adding else { return }
        adding = true
    }
    /// How the moon beside the total feels about the month in view.
    private var moonMood: MoonMood {
        let pace = BudgetPace(spent: budgetSpent, budget: budget, month: month)
        let written: Bool = !starred || model.writtenDays.has(DayNumber.of(today))
        return MoonMood.resting(pace, hour: Calendar.app.component(.hour, from: Date()), written: written)
    }
    /// What it can tell about it.
    private var moonFacts: [MoonFact] {
        guard showsThisMonth, loadedSummary != nil else { return [] }
        let ledger: Ledger = model.ledger
        let content = CategoryRibbonParts(totals: summary.categoryTotals)
        let first: CategoryRibbonParts.Part? = content.parts.first { !$0.id.isEmpty }
        let top: (name: String, percent: Int)? = first.map { (categoryLabel($0.id), content.percent($0)) }
        let share: TodayBudget? = DerivedCache.shared.value("overview.today", revision: model.ledgerRevision) {
            TodayBudget(BudgetSnapshot(ledger: ledger, now: today), now: today)
        }
        return MoonFact.all(pace: BudgetPace(spent: 0, budget: 0, month: month, now: today), spent: personal, today: share,
                            run: starred ? model.writtenDays.run(on: DayNumber.of(today)) : 0, top: top, hidden: hideAmounts)
    }
    /// The amount beside the moon; the moon goes underneath at accessibility text sizes.
    private var heroLayout: AnyLayout {
        typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 12))
    }
    /// How many expenses make up the total, and what it leaves out, in one line.
    private var heroFootnote: String {
        let count: String = tr("\(entries.count) 笔消费", LocalizedPhrase("\(entries.count) expenses"), "\(entries.count) belanja")
        let without: String = summary.reimbursementClaimed > 0
            ? tr("已扣除退款、朋友份额与报销", "after refunds, friends’ shares and claims", "selepas pulangan, bahagian rakan dan tuntutan")
            : tr("已扣除退款与朋友份额", "after refunds and friends’ shares", "selepas pulangan dan bahagian rakan")
        return count + " · " + without
    }
    /// A new or changed entry of the month in view: a star takes it to the total, which rolls as it lands. The page then
    /// stays where it is, instead of moving down to the entry's row.
    private func carrySavedEntry() {
        // Saved on another tab, which has shown it already: this page keeps its place, with the total in view.
        guard isActive else { focusedSave = model.restoredFeedback?.id; return }
        guard path.isEmpty, !hideAmounts, !reduceMotion, ElegantMotion.enabled,
              let feedback = model.restoredFeedback, let id = feedback.savedExpenseID, let entry = model.expense(id: id),
              Calendar.app.isDate(entry.date, equalTo: month, toGranularity: .month), entry.personalSpending != 0 else { return }
        if MoonStage.shared.carrySaved(to: 0) { focusedSave = feedback.id }
    }
    private func returnToThisMonth() {
        FeedbackHaptics.selection()
        // As the month picker does: the figures move by themselves, the page stays put.
        withTransaction(Transaction(animation: nil)) { monthTimestamp = ShownMonth.followsCalendar }
    }
    /// Show the actual total immediately, including on first launch.
    private var heroAmount: some View {
        LandingFigure(value: personal) { shown in
            HeroAmount(cents: hideAmounts ? nil : shown, size: heroSize)
        }
            .modifier(StarLanding(tab: 0))
            // Until the ledger is read its space is kept and empty; then the total stands there, never rolled up from zero.
            .id(loadedSummary == nil)
            .opacity(loadedSummary == nil && !hideAmounts ? 0 : 1)
            .foregroundStyle(.primary).minimumScaleFactor(0.5).lineLimit(1)
            .accessibilityLabel(hideAmounts ? hiddenAmountLabel : money(personal))
    }
    /// The month's budget as the month dial: the budget used inside, the month's days around
    /// it, so it shows at a glance whether the money is going faster than the month. Travel
    /// is kept apart and claims still to come back are listed.
    private var budgetSection: some View {
        Section {
            if budget > 0 {
                VStack(alignment: .leading, spacing: 12) {
                    let pace = BudgetPace(spent: budgetSpent, budget: budget, month: month)
                    dialLayout {
                        MonthBudgetDial(pace: pace, tint: budgetTint) {
                            VStack(spacing: 0) {
                                Text(String(budgetUsedPercent) + "%")
                                    .font(.title3.weight(.bold)).monospacedDigit()
                                    .contentTransition(reduceMotion ? .identity : .numericText(value: Double(budgetUsedPercent)))
                                Text(tr("已用", "used", "digunakan"))
                                    .font(.caption2).foregroundStyle(.secondary)
                            }
                            .lineLimit(1).minimumScaleFactor(0.7)
                        }
                        VStack(alignment: .leading, spacing: 6) {
                            Text(budgetSpent > budget ? tr("超出预算", "Over budget", "Melebihi bajet") : tr("预算剩余", "Remaining", "Baki bajet"))
                                .font(.subheadline).foregroundStyle(.secondary)
                            amount(abs(budget - budgetSpent))
                                .font(.title2.weight(.bold)).lineLimit(1).minimumScaleFactor(0.6)
                            Label(budgetStatus, systemImage: budgetSymbol)
                                .labelStyle(.tight)
                                .font(.footnote.weight(.medium))
                                .foregroundStyle(budgetTint)
                                .contentTransition(reduceMotion ? .opacity : .symbolEffect(.replace))
                                .modifier(AttentionWiggle(trigger: budgetAlertBeat))
                            Text(paceText(pace))
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .accessibilityElement(children: .combine)
                    if monthBudget.income > 0 {
                        // Base + income added − eligible spending = remaining.
                        MonthlyBudgetBreakdown(budget: monthBudget, spent: budgetSpent, amount: amountText)
                            .transition(.opacity)
                    }
                }
                .padding(.vertical, 6)
                .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
                .animation(reduceMotion ? nil : YueJiMotion.tone, value: budgetTint)
                .animation(reduceMotion ? nil : YueJiMotion.content, value: monthBudget)
            } else {
                Button(action: editBudget) {
                    Label(tr("设置每月预算", "Set a monthly budget", "Tetapkan bajet bulanan"), systemImage: "gauge.with.dots.needle.33percent")
                }
            }
            if outsideBudget > 0 {
                NavigationLink { LedgerStoryEntries(entries: entries.filter { $0.tripID == nil && $0.excludedFromBudget == true }) } label: {
                    LabeledContent(tr("预算外支出", "Outside budget", "Belanja luar bajet"), value: amountText(outsideBudget))
                }
            }
            if travelSpent > 0 {
                LabeledContent(tr("旅行消费 · 独立预算", "Travel · separate budget", "Perjalanan · bajet berasingan"), value: amountText(travelSpent))
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            if summary.reimbursementClaimed > 0 {
                NavigationLink { ReimbursementsView() } label: {
                    LabeledContent(tr("本月账目待报销", "Outstanding claims on this month's entries", "Tuntutan rekod bulan ini belum diterima"), value: amountText(summary.reimbursementOutstanding))
                        .font(.subheadline)
                }
            }
        } header: {
            DashboardSectionHeader(title: tr("预算", "Budget", "Bajet"),
                                   actionTitle: budget > 0 ? tr("调整", "Edit", "Ubah") : nil) {
                editBudget()
            }
        }
    }
    /// Trips keep their own budgets, so they sit beside the monthly budget: the trip under
    /// way (else the next one, else the latest) as a card row against its budget, with every
    /// travel book under "View all".
    @ViewBuilder private var travelSection: some View {
        if let trip = featuredTrip { tripSection(trip) }
    }
    private func tripSection(_ trip: TravelBook) -> some View {
        Section {
            NavigationLink { TravelBookDetail(id: trip.id) } label: {
                TripRow(trip: trip, spent: model.ledger.tripSpending(trip.id), hidden: hideAmounts)
            }
        } header: {
            DashboardSectionHeader(title: tr("旅行账本", "Travel books", "Buku perjalanan"), actionTitle: viewAllTitle) {
                path.append(OverviewRoute.travel)
            }
        }
    }
    /// The trip under way today, else the next one within two months, else one that ended in the last two weeks. The rest
    /// of the year a trip has nothing to say here: every travel book is in Tools.
    private var featuredTrip: TravelBook? {
        let calendar = Calendar.app
        let today = calendar.startOfDay(for: Date())
        let trips = model.ledger.trips
        if let current = trips.first(where: { calendar.startOfDay(for: $0.start) <= today && today <= calendar.startOfDay(for: $0.end) }) {
            return current
        }
        let soon: Date = calendar.date(byAdding: .day, value: 60, to: today) ?? today
        let lately: Date = calendar.date(byAdding: .day, value: -14, to: today) ?? today
        if let next = trips.filter({ $0.start > today && $0.start <= soon }).min(by: { $0.start < $1.start }) { return next }
        return trips.filter { $0.end >= lately && $0.end < today }.max(by: { $0.end < $1.end })
    }
    /// The goal still being saved for (else the first) as a card row, with every goal under
    /// "View all".
    private var savingsSection: some View {
        Section {
            NavigationLink { SavingsGoalsView() } label: {
                HStack(spacing: 12) {
                    IslandIconTile(symbol: "target", color: IslandPalette.berry, size: 40)
                        .accessibilityHidden(true)
                    if let goal = model.ledger.savingsGoals.first(where: { $0.balance < $0.target }) ?? model.ledger.savingsGoals.first {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(goal.name).font(.body.weight(.semibold)).lineLimit(1)
                                Spacer(minLength: 8)
                                Text(amountText(goal.balance)).font(.subheadline.weight(.semibold)).monospacedDigit()
                            }
                            SpendingMeter(value: goal.balance, total: max(1, goal.target),
                                          color: goal.balance >= goal.target ? IslandPalette.mint : ink)
                            Text(tr("目标 ", "Target ", "Sasaran ") + amountText(goal.target))
                                .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                        }
                    } else {
                        Text(tr("为想做的事，存下第一笔。", "Set aside your first contribution.", "Asingkan simpanan pertama anda.")).font(.subheadline).foregroundStyle(.secondary)
                    }
                }.padding(.vertical, 6)
            }
        } header: {
            DashboardSectionHeader(title: tr("储蓄目标", "Savings goals", "Matlamat simpanan"),
                                   actionTitle: model.ledger.savingsGoals.count > 1 ? viewAllTitle : nil) {
                path.append(OverviewRoute.savings)
            }
        }
    }
    private var trendSection: some View {
        Section {
            if trend.isEmpty {
                Color.clear.frame(height: 180).accessibilityHidden(true)
            } else {
                SpendingTrendChart(points: trend, selected: month, hidden: hideAmounts) { chosen in
                    // Same as the month picker: amounts and bars animate locally, layout stays put.
                    withTransaction(Transaction(animation: nil)) { monthTimestamp = ShownMonth.stored(chosen) }
                }
                .padding(.vertical, 8)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(tr("消费趋势", "Spending trend", "Trend perbelanjaan"))
                .accessibilityValue(trendAccessibilityValue)
            }
            Button { path.append(OverviewRoute.year(month)) } label: {
                Label(yearReviewTitle, systemImage: "calendar")
            }
            .accessibilityIdentifier("overview.yearReview")
        } header: {
            DashboardSectionHeader(title: tr("消费趋势", "Spending trend", "Trend perbelanjaan"),
                                   actionTitle: tr("对比", "Compare", "Banding")) {
                path.append(OverviewRoute.comparison(month))
            }
        } footer: {
            Text(tr("近六个月 · 点按柱形查看该月", "Six months · tap a bar to view that month", "Enam bulan · ketik bar untuk melihat bulan itu"))
        }
    }
    /// "See the whole year · 2026", for the selected month's year.
    private var yearReviewTitle: String {
        let year = String(InsightCalendar.make().component(.year, from: month))
        return tr("看看整年 · ", "See the whole year · ", "Lihat setahun · ") + year
    }
    private var trendAccessibilityValue: String {
        guard !hideAmounts else { return hiddenAmountLabel }
        let locale = Locale(identifier: AppLanguage.localeID)
        let parts: [String] = trend.map { point in
            point.month.formatted(.dateTime.month(.wide).locale(locale)) + " " + money(point.cents)
        }
        return parts.joined(separator: ", ")
    }
    private var balancesCard: some View {
        Section {
            LabeledContent(tr("我付的本月消费款", "Purchases paid by me", "Belanja dibayar oleh saya"), value: amountText(summary.paid))
            if summary.refunded > 0 {
                LabeledContent(tr("这些付款已退金额", "Refunded on these payments", "Bayaran ini dipulangkan"), value: amountText(summary.refunded))
            }
            let incoming = summary.incoming
            if incoming > 0 {
                NavigationLink { TNGInboxView() } label: {
                    LabeledContent(tr("银行 / TNG 本月收到", "Bank / TNG received this month", "Bank / TNG diterima bulan ini"), value: hideAmounts ? Self.maskedAmount : "+" + money(incoming))
                        .foregroundStyle(IncomeStyle.tint)
                }
            }
            NavigationLink { FriendSummaryView() } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Label(tr("对方待还", "Friends owe", "Hutang rakan"), systemImage: "person.2.fill")
                        Text(tr("全部月份", "All months", "Semua bulan")).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(amountText(owed)).monospacedDigit().fontWeight(.semibold)
                }.foregroundStyle(.primary)
            }
        } header: {
            DashboardSectionHeader(title: tr("收支明细", "Payment details", "Butiran bayaran"))
        }
    }
    private var categoriesCard: some View {
        SpendingCategoryBreakdown(totals: summary.categoryTotals, total: personal, month: month, hidden: hideAmounts)
    }
}

private struct SpendingCategoryBreakdown: View {
    @Environment(\.locale) private var uiLocale
    @EnvironmentObject private var model: LedgerModel
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    let totals: [String: Int]
    let total: Int
    let month: Date
    /// The Overview's eye: masks the card's amount like the header's.
    var hidden = false
    /// The category picked in the donut or its chips.
    @State private var selectedCategory: String?
    /// The pick, while that category still has spending this month.
    private var activeSelection: String? {
        guard let selectedCategory, slices.contains(where: { $0.category == selectedCategory }) else { return nil }
        return selectedCategory
    }
    /// Largest first, as the chips above; equal amounts keep the app's order.
    private var rankedCategories: [String] {
        let names: [String] = model.ledger.categoryNames
        let ranked = names.enumerated().sorted { a, b in
            let left: Int = totals[a.element] ?? 0
            let right: Int = totals[b.element] ?? 0
            return left == right ? a.offset < b.offset : left > right
        }
        return ranked.map(\.element)
    }
    private func pick(_ category: String?) {
        withAnimation(reduceMotion ? nil : YueJiMotion.standard) { selectedCategory = category }
    }
    var body: some View {
        let _ = uiLocale.identifier
        Section {
            if total == 0 {
                Label(tr("暂无个人消费", "No personal spending yet", "Belum ada belanja peribadi"), systemImage: "leaf")
                    .foregroundStyle(.secondary)
                Text(tr("记录消费后，这里会显示你的分类占比。", "Your category breakdown will appear here.", "Pecahan kategori anda akan dipaparkan di sini."))
                    .font(.subheadline).foregroundStyle(.secondary)
            } else {
                // The expenses card of the kit's Mobile Banking app: the month's spending
                // and its dates beside the donut, then each category's share as a chip.
                VStack(alignment: .leading, spacing: 16) {
                    summaryLayout {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(tr("消费", "Spending", "Belanja")).font(.headline)
                            Text(monthRange).font(.footnote).foregroundStyle(.secondary)
                            Group {
                                if hidden {
                                    Text(DashboardView.maskedAmount)
                                        .accessibilityLabel(tr("金额已隐藏", "Amount hidden", "Amaun disembunyikan"))
                                } else {
                                    AnimatedMoney(cents: total)
                                }
                            }
                            .font(.title.weight(.bold)).lineLimit(1).minimumScaleFactor(0.6)
                            .padding(.top, 10)
                        }
                        .accessibilityElement(children: .combine)
                        if !typeSize.isAccessibilitySize { Spacer(minLength: 8) }
                        SpendingDonutChart(slices: slices, selection: activeSelection) { next in pick(next) }
                    }
                    ScrollView(.horizontal) {
                        HStack(spacing: 8) {
                            ForEach(slices.sorted { $0.cents > $1.cents }) { slice in
                                Button {
                                    FeedbackHaptics.selection()
                                    pick(activeSelection == slice.category ? nil : slice.category)
                                } label: {
                                    CategoryShareChip(text: share(slice.cents) + " " + categoryLabel(slice.category), color: slice.color,
                                                      selected: activeSelection == slice.category)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .scrollIndicators(.hidden)
                    // The rows below read the same shares.
                    .accessibilityHidden(true)
                }
                .padding(.vertical, 8)
                // Another month starts with nothing picked.
                .onChange(of: monthKey(month)) { _, _ in selectedCategory = nil }
            }
            if let selected = activeSelection {
                NavigationLink { CategoryPaymentsView(category: selected, month: month) } label: {
                    Label(categoryLabel(selected) + " · " + tr("查看账目", "View entries", "Lihat rekod"), systemImage: "list.bullet")
                }.transition(.opacity)
            }
            // One row per category, as Messages lists conversations: the category's tinted
            // icon, its name and share of the month, and the amount.
            ForEach(rankedCategories, id: \.self) { category in
                let value = totals[category] ?? 0
                if value > 0 {
                    NavigationLink {
                        CategoryPaymentsView(category: category, month: month)
                    } label: {
                        HStack(spacing: 12) {
                            IslandIconTile(symbol: model.ledger.categorySymbol(category), color: model.ledger.categoryTint(category), size: 36)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(categoryLabel(category)).font(.body.weight(.semibold))
                                Text(share(value)).font(.subheadline).monospacedDigit().foregroundStyle(Color.secondary)
                            }
                            .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
                            Spacer(minLength: 8)
                            Group {
                                if hidden {
                                    Text(DashboardView.maskedAmount)
                                        .accessibilityLabel(tr("金额已隐藏", "Amount hidden", "Amaun disembunyikan"))
                                } else {
                                    AnimatedMoney(cents: value)
                                }
                            }.font(.body.weight(.semibold))
                        }.foregroundStyle(Color.primary).frame(minHeight: 44).contentShape(Rectangle())
                    }.buttonStyle(.borderless)
                        .accessibilityIdentifier("overview.category.select." + category)
                        .transition(reduceMotion ? .identity : .opacity)
                }
            }
        } header: {
            DashboardSectionHeader(title: tr("钱花在哪里", "Where it went", "Ke mana belanja"))
        }
    }
    /// The amount beside the donut; stacked above it at accessibility text sizes.
    private var summaryLayout: AnyLayout {
        typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 16))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 16))
    }
    /// The month's dates, as the kit's card shows its period: the current month runs to today.
    private var monthRange: String {
        let calendar = Calendar.app
        guard let interval = calendar.dateInterval(of: .month, for: month) else { return "" }
        let last = calendar.date(byAdding: .day, value: -1, to: interval.end) ?? interval.start
        let end = min(last, max(interval.start, Date()))
        let style = Date.FormatStyle().day().month(.abbreviated).locale(Locale(identifier: AppLanguage.localeID))
        return interval.start.formatted(style) + " – " + end.formatted(style.year())
    }
    private var slices: [CategorySlice] {
        model.ledger.categoryNames.compactMap { category in
            let value = totals[category] ?? 0
            return value > 0 ? CategorySlice(category: category, cents: value, color: model.ledger.categoryTint(category)) : nil
        }
    }
    private func share(_ value: Int) -> String {
        String(format: "%.0f%%", Double(value) / Double(max(total, 1)) * 100)
    }
}

struct CategoryPaymentsView: View {
    @Environment(\.locale) private var uiLocale
    @EnvironmentObject var model: LedgerModel
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    let category: String
    let month: Date
    @ScaledMetric(relativeTo: .largeTitle) private var heroSize: CGFloat = 32
    private var tint: Color { model.ledger.categoryTint(category) }
    @State private var summary = OverviewSnapshot()
    @State private var entries: [Expense] = []
    /// The category's month by merchant, for the donut and its rows.
    @State private var merchants: [MerchantSlice] = []
    /// The merchant tapped in the donut or its rows; the payments narrow to it.
    @State private var selectedMerchant: String?
    @State private var loadedQuery: LedgerTimelineQuery?
    private var selectedSlice: MerchantSlice? { merchants.first { $0.id == selectedMerchant } }
    /// All the category's payments, or with a merchant selected exactly the ones behind its
    /// sector, so the list matches the row's payment count.
    private var shownEntries: [Expense] {
        guard let selectedSlice else { return entries }
        return entries.filter {
            selectedSlice.merchants.contains(MerchantSlice.key(for: $0)) && $0.personalAmount(category: category) > 0
        }
    }
    var body: some View {
        let _ = uiLocale.identifier
        let query = model.overviewQuery(month: month)
        List {
            Section {
                // The category's own expenses card: its total beside the donut of where it
                // went, merchant by merchant.
                headerLayout {
                    VStack(alignment: .leading, spacing: 12) {
                        CategoryBadge(name: category).font(.headline)
                        Text(month.formatted(.dateTime.year().month(.wide).locale(Locale(identifier: AppLanguage.localeID))))
                            .font(.subheadline).foregroundStyle(.secondary)
                        // Its space is kept, but no figure shows until the month's own is known.
                        HeroAmount(cents: summary.categoryTotals[category] ?? 0, size: heroSize)
                            .lineLimit(1).minimumScaleFactor(0.5)
                            .opacity(loadedQuery == nil ? 0 : 1).accessibilityHidden(loadedQuery == nil)
                            .id(loadedQuery == nil)
                            .accessibilityLabel(money(summary.categoryTotals[category] ?? 0))
                        if loadedQuery == query {
                            Text(String(format: "%.1f%%", Double(summary.categoryTotals[category] ?? 0) / Double(max(summary.personal, 1)) * 100))
                                .font(.headline).monospacedDigit()
                                .accessibilityIdentifier("category.spending.percent")
                        }
                        Text(tr("我的分类消费", "My category spending", "Belanja kategori saya"))
                            .font(.caption).foregroundStyle(.secondary)
                        Text(tr("\(entries.count) 笔付款", LocalizedPhrase("\(entries.count) payments"), "\(entries.count) bayaran")).font(.caption).foregroundStyle(.secondary)
                            .opacity(loadedQuery == nil ? 0 : 1).accessibilityHidden(loadedQuery == nil)
                    }
                    if !merchants.isEmpty {
                        if !typeSize.isAccessibilitySize { Spacer(minLength: 8) }
                        MerchantDonutChart(slices: merchants, selection: $selectedMerchant)
                    }
                }.padding(.vertical, 8)
            } footer: {
                Text(tr("分类合计是扣除退款后的个人份额；付款记录显示整笔金额。", "The category total is your share after refunds; payment records show the full payment amount.", "Jumlah kategori ialah bahagian anda selepas pulangan; rekod bayaran menunjukkan amaun penuh."))
            }
            if !merchants.isEmpty {
                // The donut's legend and its figures: one row per merchant, largest first.
                Section {
                    ForEach(merchants) { slice in merchantRow(slice) }
                } header: {
                    DashboardSectionHeader(title: tr("按商户", "By merchant", "Mengikut peniaga"))
                }
            }
            Section {
                if shownEntries.isEmpty && loadedQuery == query {
                    IslandEmptyState(title: tr("暂无记录", "No entries", "Tiada rekod")).listRowBackground(Color.clear)
                }
                ForEach(shownEntries) { entry in
                    NavigationLink { ExpenseDetailView(id: entry.id, embeddedInNavigation: true) } label: {
                        VStack(alignment: .leading, spacing: 8) {
                            ExpenseRow(entry: entry)
                            LabeledContent(tr("此分类 · 我的份额", "This category · my share", "Kategori ini · bahagian saya")) {
                                TransactionAmount(cents: entry.personalAmount(category: category), direction: .outgoing)
                            }.font(.caption)
                        }
                    }.foregroundStyle(.primary)
                }
            } header: {
                DashboardSectionHeader(title: selectedSlice.map { tr("付款记录 · ", "Payments · ", "Bayaran · ") + $0.name } ?? tr("付款记录", "Payments", "Bayaran"))
            }
        }
            .underInlineTitle()
            .yuejiListSurface().underInlineTitle()
            .tint(tint)
            .navigationTitle(categoryLabel(category)).navigationBarTitleDisplayMode(.inline)
            .refreshable { await model.refresh(postRecurring: false) }
            .yuejiUpdating(loadedQuery != query)
            .task(id: query) {
                guard loadedQuery != query else { return }
                do {
                    let fresh = try await model.preparedOverview(month: month, query: query)
                    guard !Task.isCancelled, model.overviewQuery(month: month) == query else { return }
                    summary = fresh; entries = fresh.entries.filter { $0.hasCategory(category) }
                    merchants = MerchantSlice.split(entries, category: category)
                    // A merchant whose payments were all deleted or moved leaves the selection.
                    if let selected = selectedMerchant, !merchants.contains(where: { $0.id == selected }) { selectedMerchant = nil }
                    loadedQuery = query
                } catch is CancellationError { return }
                catch { model.error = error.localizedDescription }
            }
    }
    /// The total beside the donut; stacked above it at accessibility text sizes.
    private var headerLayout: AnyLayout {
        typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 16))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 16))
    }
    private func share(_ cents: Int) -> String {
        String(format: "%.0f%%", Double(cents) / Double(max(merchants.reduce(0) { $0 + $1.cents }, 1)) * 100)
    }
    /// A merchant's row, the donut's legend: its colour, name and payments, its share and
    /// amount. Tapping it selects it in the donut and narrows the payments to it; tapping it
    /// again shows them all.
    private func merchantRow(_ slice: MerchantSlice) -> some View {
        let selected = slice.id == selectedMerchant
        let payments = slice.payments == 1
            ? tr("1 笔付款", "1 payment", "1 bayaran")
            : String(slice.payments) + tr(" 笔付款", " payments", " bayaran")
        return Button {
            FeedbackHaptics.selection()
            withAnimation(reduceMotion ? nil : YueJiMotion.standard) { selectedMerchant = selected ? nil : slice.id }
        } label: {
            HStack(spacing: 12) {
                Circle().fill(slice.color).frame(width: 12, height: 12)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(slice.name).font(.body.weight(.semibold)).lineLimit(2)
                    Text(payments + " · " + share(slice.cents))
                        .font(.subheadline).monospacedDigit().foregroundStyle(Color.secondary)
                }
                .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
                Spacer(minLength: 8)
                Text(money(slice.cents)).font(.body.weight(.semibold)).monospacedDigit()
                if selected {
                    Image(systemName: "checkmark").font(.body.weight(.semibold)).foregroundStyle(tint)
                        .accessibilityHidden(true)
                }
            }
            .foregroundStyle(Color.primary).frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityHint(selected
            ? tr("显示这个分类的全部付款", "Shows all of this category's payments", "Tunjukkan semua bayaran kategori ini")
            : tr("只显示这家商户的付款", "Shows only this merchant's payments", "Tunjukkan bayaran peniaga ini sahaja"))
    }
}

/// More tools: four live tiles, then every tool once, as an icon grid in six groups.
struct OverviewToolsView: View {
    @Environment(\.locale) private var uiLocale
    @Environment(\.dynamicTypeSize) private var typeSize
    @EnvironmentObject private var model: LedgerModel
    @AppStorage("hideOverviewAmounts") private var hideAmounts = false
    @AppStorage(ChargeWatch.dismissedKey) private var chargeDismissed = ""
    /// Live figures under the tool names, worked out once per ledger change, language and day.
    private var badges: [ToolRoute: String] {
        let key: String = "tools.badges|" + AppLanguage.localeID + "|" + (hideAmounts ? "h" : "s") + "|" + chargeDismissed
        let hide: Bool = hideAmounts
        return DerivedCache.shared.value(key, revision: model.ledgerRevision) {
            ToolBadges.compute(model.ledger, chargeDismissed: ChargeWatch.dismissed, hideAmounts: hide)
        }
    }
    var month: Date = Date()
    @State private var selected: ToolOpening?
    @State private var showingRecurring = false
    @Namespace private var tiles
    /// Three tools a row; two at the largest text sizes so names stay readable.
    private var columns: [GridItem] {
        let count: Int = typeSize.isAccessibilitySize ? 2 : 3
        return Array(repeating: GridItem(.flexible(), spacing: 8), count: count)
    }
    var body: some View {
        let _ = uiLocale.identifier
        List {
            Section {
                ToolsGlance(namespace: tiles) { route in open(ToolOpening(route: route, tile: .glance)) }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
            } header: {
                DashboardSectionHeader(title: tr("一眼看懂", "At a glance", "Sekilas pandang"))
            }
            let live: [ToolRoute: String] = badges
            ForEach(ToolRoute.groups) { group in
                Section {
                    LazyVGrid(columns: columns, spacing: 12) {
                        ForEach(group.routes) { route in
                            tile(route, badge: live[route])
                        }
                    }
                    .padding(.vertical, 6)
                } header: {
                    DashboardSectionHeader(title: group.title)
                }
            }
        }
        // The same softly lit page as the other tabs, with the festival's colours and motion.
        .yuejiDashboardSurface().navigationTitle(tr("工具", "Tools", "Alat")).navigationBarTitleDisplayMode(.large)
        .navigationDestination(item: $selected) { opening in
            destination(opening.route).yuejiZoom(id: opening.id, namespace: tiles)
        }
        .sheet(isPresented: $showingRecurring) {
            RecurringView().ledgerFeedback(modal: true).presentationDragIndicator(.visible)
        }
    }
    private func tile(_ route: ToolRoute, badge: String?) -> some View {
        Button { open(ToolOpening(route: route)) } label: {
            ToolTile(route: route, badge: badge, namespace: tiles, order: Self.order[route] ?? 0)
        }
        .buttonStyle(TilePressStyle())
        .accessibilityIdentifier(route.identifier)
    }
    /// Each tool's place on the page.
    private static let order: [ToolRoute: Int] = {
        var places: [ToolRoute: Int] = [:]
        for route in ToolRoute.groups.flatMap(\.routes) { places[route] = places.count }
        return places
    }()
    private func open(_ opening: ToolOpening) {
        if opening.route == .recurring { showingRecurring = true } else { selected = opening }
    }
    private func destination(_ route: ToolRoute) -> AnyView {
        switch route {
        case .receipt: return AnyView(ReceiptScanView())
        case .screenshot: return AnyView(TransactionScreenshotBatchView())
        case .reimbursements: return AnyView(ReimbursementsView())
        case .recurring: return AnyView(EmptyView())
        case .upcoming: return AnyView(UpcomingView(initialMonth: month))
        case .prices: return AnyView(PriceTrackerView())
        case .parking: return AnyView(ParkingView())
        case .carCosts: return AnyView(CarCostsView())
        case .fuel: return AnyView(FuelSubsidyView())
        case .monthlyReview: return AnyView(MonthlyReviewView(month: MonthlyReviewReminder.previousMonth()))
        case .yearReview: return AnyView(YearReviewView(month: YearStory.reviewDate(month)))
        case .chargeWatch: return AnyView(ChargeWatchView())
        case .duplicates: return AnyView(DuplicateReviewView())
        case .savings: return AnyView(SavingsGoalsView())
        case .challenges: return AnyView(ChallengesView())
        case .debts: return AnyView(DebtPlannerView())
        case .budgetSavings: return AnyView(BudgetSavingsView(initialMonth: month, hidden: hideAmounts))
        case .health: return AnyView(MoneyHealthView())
        case .netWorth: return AnyView(NetWorthView())
        case .forecast: return AnyView(CashForecastView())
        case .market: return AnyView(InvestmentWatchView())
        case .taxRelief: return AnyView(TaxReliefView())
        case .warranties: return AnyView(WarrantiesView())
        case .travel: return AnyView(TravelBooksView())
        }
    }
}

struct DashboardLinkLabel: View {
    @Environment(\.locale) private var uiLocale
    let title: String
    let symbol: String
    var body: some View {
        let _ = uiLocale.identifier
        HStack(spacing: 12) {
            IslandIconTile(symbol: symbol, color: IslandPalette.leaf, size: 28, filled: true).accessibilityHidden(true)
            Text(title).foregroundStyle(.primary).frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
        }.font(.subheadline).padding(.vertical, 5).contentShape(Rectangle())
    }
}

struct ReceiptDetailsDisclosure: View {
    @Environment(\.locale) private var locale
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    let summary: String
    @State private var expanded = false
    var body: some View {
        let _ = locale.identifier
        DisclosureGroup(isExpanded: $expanded.animation(reduceMotion ? nil : YueJiMotion.month)) {
            if expanded { ReceiptPaper(summary: summary) }
        } label: {
            Text(tr("查看明细", "View details", "Lihat butiran"))
        }.accessibilityIdentifier("transaction.receipt.expand")
    }
}

private struct ReceiptPaper: View {
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    let summary: String
    @State private var revealed = false
    // Bound the number of text views while preserving every character of
    // long legacy summaries in the final block. No receipt data is reparsed.
    private var blocks: [String] {
        let lines = summary.components(separatedBy: "\n")
        guard lines.count > 40 else { return lines }
        return Array(lines.prefix(40)) + [lines.dropFirst(40).joined(separator: "\n")]
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, line in
                Text(line.isEmpty ? " " : line).font(.subheadline).monospacedDigit()
                    .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
            }
        }.padding(.vertical, 12)
            .opacity(reduceMotion || revealed ? 1 : 0)
            .offset(y: reduceMotion || revealed ? 0 : 6)
            .animation(reduceMotion ? nil : YueJiMotion.standard, value: revealed)
            .task {
                guard !reduceMotion else { revealed = true; return }
                do { try await Task.sleep(for: .milliseconds(16)) } catch { return }
                revealed = true
            }
    }
}

/// The system progress bar, tinted per category or goal.
struct SpendingMeter: View {
    @Environment(\.locale) private var uiLocale
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    let value: Int
    let total: Int
    let color: Color
    @State private var displayedFraction = 0.0
    private var fraction: Double { min(max(Double(value) / Double(max(total, 1)), 0), 1) }
    var body: some View {
        let _ = uiLocale.identifier
        ProgressView(value: reduceMotion ? fraction : displayedFraction)
            .progressViewStyle(.linear)
            .tint(color)
            .animation(reduceMotion ? nil : YueJiMotion.tone, value: color)
            .task(id: fraction) {
                guard !reduceMotion else { displayedFraction = fraction; return }
                // Give a new lazy row one frame at zero before revealing its
                // share. Later updates animate from the current rendered value.
                if displayedFraction == 0 {
                    do { try await Task.sleep(for: .milliseconds(16)) } catch { return }
                }
                guard !Task.isCancelled else { return }
                // A calm fill with almost no overshoot.
                withAnimation(YueJiMotion.meter) { displayedFraction = fraction }
            }
            .onChange(of: reduceMotion) { _, _ in
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) { displayedFraction = fraction }
            }
            .accessibilityHidden(true)
    }
}
