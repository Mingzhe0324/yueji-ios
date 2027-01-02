import SwiftUI
import UIKit
import AppIntents
import UserNotifications
import AVFoundation

@main
struct YueJiApp: App {
    @UIApplicationDelegateAdaptor(YueJiAppDelegate.self) private var appDelegate
    @StateObject private var model = LedgerModel.starting()
    @AppStorage("appLanguage") private var language = "system"
    @AppStorage("languagePackRevision") private var languagePackRevision = 0
    @AppStorage("appAppearance") private var appearance = "system"
    @AppStorage("playfulAnimations") private var animationsOn = true
    private var colorScheme: ColorScheme? { appearance == "dark" ? .dark : appearance == "light" ? .light : nil }
    private var selectedLocale: Locale {
        Locale(identifier: AppLanguage.localeID)
    }
    init() {
        // The dots under a paged guide: the current one in ink, so it can be seen on a light page.
        UIPageControl.appearance().currentPageIndicatorTintColor = .label
        UIPageControl.appearance().pageIndicatorTintColor = .tertiaryLabel
        UserDefaults.standard.register(defaults: ["automationNotifications": true]); UNUserNotificationCenter.current().delegate = LedgerNotifications.shared; LedgerNotifications.registerActions(); YueJiShortcuts.updateAppShortcutParameters()
        // A background relaunch for parking has no screen yet, so detection is restored here rather than by a view.
        Task { @MainActor in AutomaticParking.shared.restoreAfterLaunch() } }
    // Typography is the system's SF Pro throughout: clean and elegant, with no overrides.
    var body: some Scene { WindowGroup { CloudEntryView().id(language + ":" + String(languagePackRevision)).tint(IslandTheme.accent).environment(\.defaultMinListRowHeight, 50).environmentObject(model).environment(\.locale, selectedLocale).environment(\.calendar, .app).environment(\.yuejiAnimationsOn, animationsOn).environment(\.layoutDirection, AppLanguage.code == "ar" ? .rightToLeft : .leftToRight).preferredColorScheme(colorScheme).modifier(AutomaticParkingLifecycle()) } }
}
struct RestoredLedgerFeedback {
    let id = UUID()
    let date = Date()
    let expenseIDs: Set<String>
    let noticeIDs: Set<String>
    var savedExpenseID: String? = nil
}

@MainActor final class LedgerModel: ObservableObject {
    let isPreview: Bool
    init(previewLedger: Ledger? = nil) {
        isPreview = previewLedger != nil
        ledgerRevision = LedgerModel.nextRevision()
        if let previewLedger { ledger = previewLedger; loaded = true; didFinishLaunch = true }
    }
    /// The ledger the screens open with. UI tests can ask for sample data instead (debug builds only), so the
    /// walkthrough sees a lived-in app. Every place that makes the main screens' model must start here.
    static func starting() -> LedgerModel {
        #if DEBUG
        if ScreenshotSample.enabled { return LedgerModel(previewLedger: ScreenshotSample.ledger()) }
        #endif
        return LedgerModel()
    }
    @Published var ledger = Ledger() {
        didSet {
            ledgerRevision = LedgerModel.nextRevision()
            overviewCache.removeAll(keepingCapacity: true)
            navigationIndex = nil
            refreshSignature = nil
        }
    }
    /// Never repeats, even across models: signing in to another account makes a new model, and a counter that started
    /// over could match the old account's cached figures (`DerivedCache`).
    private(set) var ledgerRevision = 0
    private static var lastRevision = 0
    private static func nextRevision() -> Int {
        lastRevision += 1
        return lastRevision
    }
    private var refreshSignature: Data?
    private var refreshRequest = UUID()
    private var overviewCache: [String: OverviewSnapshot] = [:]
    private let projectionWorker = LedgerProjectionWorker()
    // First-tab timeline reads must not queue behind overview charts and exports.
    private let timelineWorker = LedgerProjectionWorker()
    private var navigationIndex: LedgerNavigationIndex?
    @Published private(set) var operationKeys: Set<String> = []
    private var operations: [String: Task<Void, Never>] = [:]
    func isWorking(_ key: String) -> Bool { operationKeys.contains(key) }
    func waitForOperation(_ key: String) async { await operations[key]?.value }
    func perform<T>(key: String, using worker: LedgerRefreshWorker = .shared,
                    postRecurring: Bool = true,
                    action: @escaping @Sendable (inout Ledger) throws -> T,
                    completion: @escaping @MainActor (T) -> Void = { _ in },
                    failure: (@MainActor (Error) -> Void)? = nil) {
        guard !isPreview, !operationKeys.contains(key) else { return }
        operationKeys.insert(key)
        let task = Task {
            defer { operationKeys.remove(key); operations.removeValue(forKey: key) }
            do { let result = try await mutate(action, using: worker, postRecurring: postRecurring); completion(result) }
            catch is CancellationError { return }
            catch {
                Feedback.play(.refused)
                if let failure { failure(error) } else { self.error = error.localizedDescription }
            }
        }
        operations[key] = task
    }
    var readIndex: LedgerNavigationIndex {
        if let navigationIndex { return navigationIndex }
        let prepared = LedgerNavigationIndex(ledger: ledger)
        navigationIndex = prepared
        return prepared
    }
    var friends: [FriendBalance] {
        readIndex.friends
    }
    var debts: [FriendDebtItem] { readIndex.debts }
    func debts(friend: String) -> [FriendDebtItem] { readIndex.debts(friend: friend) }
    func notice(id: String) -> TNGNotice? { readIndex.notice(id: id) }
    func expense(id: String) -> Expense? { readIndex.expense(id: id) }
    func settlement(id: String) -> FriendSettlement? { readIndex.settlement(id: id) }
    func settlements(friend: String) -> [FriendSettlement] { readIndex.settlements(friend: friend) }
    func overviewQuery(month: Date) -> LedgerTimelineQuery {
        LedgerTimelineQuery(revision: ledgerRevision, month: month, search: "", filter: LedgerFilter(), provider: "all")
    }
    func preparedOverview(month: Date, query: LedgerTimelineQuery) async throws -> OverviewSnapshot {
        guard query.revision == ledgerRevision else { throw CancellationError() }
        let snapshot = try await projectionWorker.overview(ledger: ledger, month: month, query: query)
        try Task.checkCancellation()
        guard query.revision == ledgerRevision else { throw CancellationError() }
        return snapshot
    }
    /// Personal spending for the `count` months ending with `month`, oldest first.
    func preparedSpendingTrend(endingAt month: Date, count: Int = 6) async throws -> [SpendingTrendPoint] {
        let revision = ledgerRevision
        let months = (0..<count).map { shiftedMonth(month, by: $0 - (count - 1)) }
        let totals = try await projectionWorker.spendingTrend(ledger: ledger, months: months)
        guard !Task.isCancelled, revision == ledgerRevision, totals.count == months.count else { throw CancellationError() }
        return zip(months, totals).map { SpendingTrendPoint(month: $0, cents: $1) }
    }
    /// A year of personal spending for the year in review.
    func preparedYear(_ year: Int) async throws -> YearSnapshot {
        let revision = ledgerRevision
        let result = try await projectionWorker.year(ledger: ledger, year: year)
        guard !Task.isCancelled, revision == ledgerRevision else { throw CancellationError() }
        return result
    }
    /// What is unusual about a month's spending, for the Overview.
    func preparedSpendingAlerts(month: Date) async throws -> [SpendingAlert] {
        let revision = ledgerRevision
        let result = try await projectionWorker.spendingAlerts(ledger: ledger, month: month)
        guard !Task.isCancelled, revision == ledgerRevision else { throw CancellationError() }
        return result
    }
    func preparedStatement(friend: String, month: Date?) async throws -> String {
        let revision = ledgerRevision
        let result = try await projectionWorker.statement(ledger: ledger, friend: friend, month: month)
        guard !Task.isCancelled, revision == ledgerRevision else { throw CancellationError() }
        return result
    }
    func preparedEntries(month: Date?, tag: String? = nil, friend: String? = nil) async throws -> ExpenseCollectionSnapshot {
        let revision = ledgerRevision
        let result = try await projectionWorker.entries(ledger: ledger, month: month, tag: tag, friend: friend)
        guard !Task.isCancelled, revision == ledgerRevision else { throw CancellationError() }
        return result
    }
    func preparedUpcoming(month: Date) async throws -> [PlannedCharge] {
        let revision = ledgerRevision
        let result = try await projectionWorker.upcoming(ledger: ledger, month: month)
        guard !Task.isCancelled, revision == ledgerRevision else { throw CancellationError() }
        return result
    }
    func preparedFriendSpending(friend: String, month: Date?) async throws -> FriendSpending {
        let revision = ledgerRevision
        let result = try await projectionWorker.friendSpending(ledger: ledger, friend: friend, month: month)
        guard !Task.isCancelled, revision == ledgerRevision else { throw CancellationError() }
        return result
    }
    func preparedCSV(month: Date?, splits: Bool) async throws -> Data {
        let revision = ledgerRevision
        let result = try await projectionWorker.csv(ledger: ledger, month: month, splits: splits)
        guard !Task.isCancelled, revision == ledgerRevision else { throw CancellationError() }
        return result
    }
    @discardableResult func mutate<T>(_ action: @escaping @Sendable (inout Ledger) throws -> T,
                                      using worker: LedgerRefreshWorker = .shared, postRecurring: Bool = true) async throws -> T {
        guard !isPreview else { throw CancellationError() }
        refreshRequest = UUID()
        let result = try await worker.mutate(postRecurring: postRecurring, action)
        // Re-read the latest file after committing: another action or an App Intent may
        // have written meanwhile. The refresh's request/revision guards prevent an
        // older response from overwriting a newer published ledger.
        if Task.isCancelled {
            // Cancellation after a disk commit cannot turn a successful write into
            // a stale on-screen balance. This unstructured refresh finishes publication.
            await Task { await self.refresh(postRecurring: false, using: worker) }.value
        } else { await refresh(postRecurring: false, using: worker) }
        return result
    }
    func expenseDetail(id: String) -> ExpenseDetailSnapshot? {
        // Preview/direct in-memory changes have no storage refresh to prepare an index.
        readIndex.detail(id: id)
    }
    func timeline(month: Date, query: LedgerTimelineQuery) async throws -> LedgerTimelineSnapshot {
        guard query.revision == ledgerRevision else { throw CancellationError() }
        let snapshot = try await timelineWorker.timeline(ledger: ledger, month: month, query: query)
        try Task.checkCancellation()
        guard query.revision == ledgerRevision else { throw CancellationError() }
        return snapshot
    }
    func overview(in month: Date) -> OverviewSnapshot {
        let key = TimeZone.current.identifier + "|" + monthKey(month)
        if let cached = overviewCache[key] { return cached }
        let snapshot = OverviewSnapshot(ledger: ledger, month: month)
        if overviewCache.count >= 6 { overviewCache.removeAll(keepingCapacity: true) }
        overviewCache[key] = snapshot
        return snapshot
    }
    @Published var error: String?
    @Published var didFinishLaunch = false
    @Published var loaded = false
    /// A successful storage snapshot and optional opening are the only launch
    /// prerequisites. Hidden TabView appearance and scene callbacks must not gate it.
    @discardableResult
    func finishLaunchIfReady(openingEnabled: Bool, openingFinished: Bool) -> Bool {
        guard !didFinishLaunch, loaded, !openingEnabled || openingFinished else { return false }
        didFinishLaunch = true
        return true
    }
    @Published var feedbackOwners = FeedbackPresentationOwners()
    @Published var savedNotice: UUID?
    @Published var feedbackMessage = ""
    /// The second line of the message: what the saved record changed.
    @Published private(set) var feedbackDetail = ""
    /// The payment just saved, when it looks like one to share: the message then has a Split button.
    @Published private(set) var feedbackSplit: Expense?
    /// The payment "Saved" is about, for putting a slip right at once.
    @Published private(set) var feedbackEdit: Expense?
    @Published var newTNGCount = 0
    @Published private(set) var newTNGToken = UUID()
    @Published private(set) var foregroundNotice: ForegroundLedgerNotice?
    @Published private(set) var bannerInteraction: String?
    @Published private(set) var undoToken = UUID()
    @Published private(set) var undoEntries: [DeletedLedgerRecord] = []
    @Published private(set) var restoredFeedback: RestoredLedgerFeedback?
    @Published private(set) var deletionInFlight = false
    private var undoExpiry: Task<Void, Never>?
    private var undoExpiryPaused = false
    func deleteExpense(_ entry: Expense) async throws {
        guard !isPreview else { return }
        guard !deletionInFlight else { throw reviewError("请等待当前操作完成。", "Please wait for the current action.", "Tunggu tindakan semasa selesai.") }
        deletionInFlight = true; defer { deletionInFlight = false }
        let deletion = try await mutate({ try $0.deleteLedgerExpense(entry) }, postRecurring: false)
        finishDeletion([deletion])
    }
    /// Several at once; one Undo brings them all back.
    func deleteExpenses(_ entries: [Expense]) async throws {
        guard !isPreview else { return }
        guard !deletionInFlight else { throw reviewError("请等待当前操作完成。", "Please wait for the current action.", "Tunggu tindakan semasa selesai.") }
        deletionInFlight = true; defer { deletionInFlight = false }
        let deletions = try await mutate({ try $0.deleteLedgerExpenses(entries) }, postRecurring: false)
        finishDeletion(deletions)
    }
    func deleteAutomaticRecord(_ notice: TNGNotice) async throws {
        guard !isPreview else { return }
        guard !deletionInFlight else { throw reviewError("请等待当前操作完成。", "Please wait for the current action.", "Tunggu tindakan semasa selesai.") }
        deletionInFlight = true; defer { deletionInFlight = false }
        let deletion = try await mutate({ try $0.deleteAutomaticRecord(notice) }, postRecurring: false)
        finishDeletion([deletion])
    }
    private func finishDeletion(_ deletions: [DeletedLedgerRecord]) {
        undoEntries.append(contentsOf: deletions)
        undoToken = UUID()
        savedNotice = nil
        scheduleUndoExpiry()
        // The committed snapshot is already published; do not animate the whole navigation tree.
        Feedback.play(.removed)
    }
    func undoDeletion() async {
        guard !isPreview, !undoEntries.isEmpty, !deletionInFlight else { return }
        deletionInFlight = true; defer { deletionInFlight = false }
        do {
            let entries = undoEntries
            undoExpiry?.cancel()
            try await mutate({ try $0.restoreDeletedRecords(entries) }, postRecurring: false)
            restoredFeedback = RestoredLedgerFeedback(
                expenseIDs: Set(entries.flatMap { $0.before.map(\.id) }),
                noticeIDs: Set(entries.flatMap { $0.notices.map(\.id) }))
            undoExpiry?.cancel(); undoEntries = []
            showSaved(message: tr("已恢复", "Restored", "Dipulihkan"), moment: .returned)
        } catch { self.error = error.localizedDescription }
    }
    func highlightSavedExpense(_ id: String) {
        restoredFeedback = RestoredLedgerFeedback(expenseIDs: [id], noticeIDs: [], savedExpenseID: id)
    }
    func showSaved(message: String? = nil, detail: String = "", moment: Moment = .saved(cents: nil), firstEntry: Bool = false, split: Expense? = nil, edit: Expense? = nil) {
        feedbackMessage = message ?? tr("已保存", "Saved", "Disimpan")
        feedbackDetail = detail
        feedbackSplit = split
        feedbackEdit = edit
        if firstEntry && !isPreview { UserDefaults.standard.set(true, forKey: "celebratedFirstEntry") }
        savedNotice = UUID()
        if !isPreview {
            // A star may be about to carry it to the total: then the chime sounds as it lands.
            ArrivalCue.shared.offer(moment)
            if UIAccessibility.isVoiceOverRunning { UIAccessibility.post(notification: .announcement, argument: detail.isEmpty ? feedbackMessage : feedbackMessage + ". " + detail) }
        }
    }
    func reload(postRecurring: Bool = true) {
        guard !isPreview else { return }
        Task { await refresh(postRecurring: postRecurring) }
    }
    func refresh(postRecurring: Bool = true, using worker: LedgerRefreshWorker = .shared) async {
        guard !isPreview, !Task.isCancelled else { return }
        let revision = ledgerRevision
        let request = UUID()
        refreshRequest = request
        do {
            let snapshot = try await worker.snapshot(postRecurring: postRecurring)
            // An edit, restore or newer refresh must win over an older background read.
            guard !Task.isCancelled, revision == ledgerRevision, request == refreshRequest else { return }
            guard !loaded || refreshSignature != snapshot.signature else { return }
            let index = try await projectionWorker.index(ledger: snapshot.ledger, signature: snapshot.signature)
            guard !Task.isCancelled, revision == ledgerRevision, request == refreshRequest else { return }
            publish(snapshot, index: index)
        } catch is CancellationError { return }
        catch {
            guard !Task.isCancelled, revision == ledgerRevision, request == refreshRequest else { return }
            // Before the first read succeeds there is no app to show an alert over: the recovery screen takes its place.
            if loaded { self.error = error.localizedDescription } else { launchFailure = error.localizedDescription }
        }
    }
    /// Why the ledger couldn't be read when the app opened. While it is set and nothing has loaded, the recovery
    /// screen stands in for the app instead of an endless loading screen.
    @Published private(set) var launchFailure: String?
    private func publish(_ snapshot: (ledger: Ledger, signature: Data), index: LedgerNavigationIndex? = nil) {
        guard !loaded || refreshSignature != snapshot.signature else { return }
        let fresh = snapshot.ledger
        let ids = TNGReviewTracker.arrivals(fresh.tngNotices)
        let observed = UserDefaults.standard.stringArray(forKey: "viewedTNGNoticeIDs").map { Set($0) }
        let pending = Set(UserDefaults.standard.stringArray(forKey: "pendingTNGNoticeIDs") ?? [])
        var tracker = TNGReviewTracker(observed: observed, pending: pending)
        tracker.observe(ids)
        if pending != tracker.pending { newTNGToken = UUID() }
        if newTNGCount != tracker.pending.count { newTNGCount = tracker.pending.count }
        if observed != ids { UserDefaults.standard.set(Array(ids), forKey: "viewedTNGNoticeIDs") }
        if pending != tracker.pending { UserDefaults.standard.set(Array(tracker.pending), forKey: "pendingTNGNoticeIDs") }
        ledger = fresh
        navigationIndex = index
        refreshSignature = snapshot.signature
        if launchFailure != nil { launchFailure = nil }
        if !loaded { loaded = true }
        Task { await BudgetAlertService.shared.check() }
        Task { await UnusualSpendingNotifier.shared.check() }
        Task { await SubscriptionChangeNotifier.shared.check() }
        // Edits, matched payments and restores move expected payments; reminders follow.
        Task { await RenewalReminders.sync(fresh) }
        Task { await WarrantyReminders.sync(fresh) }
        Task { await HealthReminders.sync() }
        Task { await SigningReminders.sync() }
        let days: WrittenDays = writtenDays
        Task { await MoonReminderKeeper.shared.sync(days) }
        // Opening the app on a new day or month moves the widget's figures even without a change.
        WidgetBridge.publish(fresh)
        Task { await ChargeWatchNotifier.shared.check() }
        Task { await FuelSubsidyNotifier.shared.check() }
        Task { await MonthlyReviewReminder.sync() }
    }
    func dismissNewTNG() {
        newTNGToken = UUID()
        newTNGCount = 0
        if !isPreview { UserDefaults.standard.set([String](), forKey: "pendingTNGNoticeIDs") }
    }
    func receiveForegroundNotice(_ notice: ForegroundLedgerNotice) {
        foregroundNotice = notice
        if UIAccessibility.isVoiceOverRunning {
            UIAccessibility.post(notification: .announcement, argument: notice.title + ". " + notice.message)
        }
    }
    func dismissForegroundNotice(id: UUID) {
        guard foregroundNotice?.id == id else { return }
        foregroundNotice = nil
    }
    func dismissSavedNotice(id: UUID) {
        guard savedNotice == id else { return }
        savedNotice = nil
    }
    func dismissNewTNG(id: UUID) {
        guard newTNGToken == id else { return }
        dismissNewTNG()
    }
    func dismissDeletionFeedback(id: UUID) {
        guard undoToken == id else { return }
        // Dismissing the UI does not restore or delete any money records.
        undoExpiry?.cancel(); undoEntries = []
    }
    func setBannerInteraction(id: String, active: Bool) {
        if active { if bannerInteraction != id { bannerInteraction = id } }
        else if bannerInteraction == id { bannerInteraction = nil }
        if id == undoToken.uuidString, !undoEntries.isEmpty {
            if active { undoExpiry?.cancel() } else { scheduleUndoExpiry() }
        }
    }
    func pauseUndoExpiry(_ paused: Bool) {
        undoExpiryPaused = paused
        if paused { undoExpiry?.cancel() }
        else if !undoEntries.isEmpty, bannerInteraction != undoToken.uuidString { scheduleUndoExpiry() }
    }
    private func scheduleUndoExpiry() {
        undoExpiry?.cancel()
        guard !undoExpiryPaused, bannerInteraction != undoToken.uuidString else { return }
        let token = undoToken
        undoExpiry = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(BannerTiming.duration)) }
            catch { return }
            guard self?.undoToken == token else { return }
            self?.undoEntries = []
        }
    }
    func change(_ action: @escaping @Sendable (inout Ledger) throws -> Void) {
        perform(key: UUID().uuidString, action: action)
    }

    /// The compact prompt after income is saved or confirmed, or the one confirmation when the
    /// automatic setting already added part of it. Never shown for anything that isn't income.
    @Published private(set) var incomePrompt: IncomeBudgetPrompt?
    /// The amount sheet, presented by the screen that showed the prompt (`presenter`).
    @Published var allocationRequest: IncomeAllocationRequest?
    func presentIncomeOutcome(_ outcome: IncomeBudgetOutcome) {
        // This replaces the plain "Saved" banner: it already says the income was recorded.
        savedNotice = nil
        let prompt = IncomeBudgetPrompt(outcome: outcome)
        incomePrompt = prompt
        guard !isPreview else { return }
        Feedback.play(.received)
        if UIAccessibility.isVoiceOverRunning {
            UIAccessibility.post(notification: .announcement, argument: prompt.title + ". " + prompt.message)
        }
    }
    func dismissIncomePrompt(id: UUID) {
        guard incomePrompt?.id == id else { return }
        incomePrompt = nil
    }
    /// "Choose amount", "Review" or "Change": opens the amount sheet over the current screen.
    func chooseIncomeAmount(_ prompt: IncomeBudgetPrompt) {
        dismissIncomePrompt(id: prompt.id)
        // The prompt is only reachable when no amount sheet covers it, so this replaces any
        // request that never got a screen rather than being blocked by it.
        allocationRequest = IncomeAllocationRequest(source: prompt.outcome.source, presenter: feedbackOwners.modals.last)
    }
    /// "Add all": whatever is left of the income goes to the prompt's month in one write. A
    /// second tap finds nothing left, so it can never add the same money twice.
    func addAllIncome(_ prompt: IncomeBudgetPrompt) {
        let source = prompt.outcome.source, month = prompt.outcome.month
        perform(key: "allocation-" + source, action: { (ledger: inout Ledger) throws -> Int in
            let current = ledger.allocations(for: source).first(where: { $0.month == month })?.cents ?? 0
            let left = ledger.unallocated(for: source)
            guard left > 0 else {
                throw reviewError("这笔收入已全部加入预算。", "All of this income is already in a budget.", "Semua pendapatan ini sudah dalam bajet.")
            }
            try ledger.setIncomeAllocation(source: source, month: month, cents: current + left, expected: current)
            return left
        }, completion: { added in
            self.dismissIncomePrompt(id: prompt.id)
            self.showSaved(message: incomeAddedMessage(added, month: month), moment: .received)
        }, failure: { error in
            self.dismissIncomePrompt(id: prompt.id)
            self.error = error.localizedDescription
        })
    }
    func deleteIncome(_ entry: IncomeEntry) async throws {
        guard !isPreview else { return }
        guard !deletionInFlight else { throw reviewError("请等待当前操作完成。", "Please wait for the current action.", "Tunggu tindakan semasa selesai.") }
        deletionInFlight = true; defer { deletionInFlight = false }
        let deletion = try await mutate({ try $0.deleteIncome(entry) }, postRecurring: false)
        finishDeletion([deletion])
    }
}
