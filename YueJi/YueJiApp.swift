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
    var body: some Scene { WindowGroup { PreviewDriverRoot { CloudEntryView() }.id(language + ":" + String(languagePackRevision)).tint(IslandTheme.accent).environment(\.defaultMinListRowHeight, 50).environmentObject(model).environment(\.locale, selectedLocale).environment(\.calendar, .app).environment(\.yuejiAnimationsOn, animationsOn).environment(\.layoutDirection, AppLanguage.code == "ar" ? .rightToLeft : .leftToRight).preferredColorScheme(colorScheme).modifier(AutomaticParkingLifecycle()) } }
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
        finishDeletion(deletion)
    }
    func deleteAutomaticRecord(_ notice: TNGNotice) async throws {
        guard !isPreview else { return }
        guard !deletionInFlight else { throw reviewError("请等待当前操作完成。", "Please wait for the current action.", "Tunggu tindakan semasa selesai.") }
        deletionInFlight = true; defer { deletionInFlight = false }
        let deletion = try await mutate({ try $0.deleteAutomaticRecord(notice) }, postRecurring: false)
        finishDeletion(deletion)
    }
    private func finishDeletion(_ deletion: DeletedLedgerRecord) {
        undoEntries.append(deletion)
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
    func showSaved(message: String? = nil, detail: String = "", moment: Moment = .saved(cents: nil), firstEntry: Bool = false, split: Expense? = nil) {
        feedbackMessage = message ?? tr("已保存", "Saved", "Disimpan")
        feedbackDetail = detail
        feedbackSplit = split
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
        finishDeletion(deletion)
    }
}
import ActivityKit
import PDFKit

#if DEBUG
// Design preview helper (design-preview branch only): opens a tab or a single screen, scrolls it, runs an action.
enum PreviewDriver {
    static var screen: String { UserDefaults.standard.string(forKey: "previewScreen") ?? "" }
    static var scroll: Double { UserDefaults.standard.double(forKey: "previewScroll") }
    static var action: String { UserDefaults.standard.string(forKey: "previewAction") ?? "" }
    @MainActor static func scrollViews(in view: UIView) -> [UIScrollView] {
        var found: [UIScrollView] = []
        if let scroll = view as? UIScrollView, scroll.frame.height > 300 { found.append(scroll) }
        for child in view.subviews { found += scrollViews(in: child) }
        return found
    }
    @MainActor static func scrollNow() {
        guard scroll > 0 else { return }
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            for window in scene.windows {
                for view in scrollViews(in: window) {
                    let bottom: CGFloat = max(0, view.contentSize.height + view.adjustedContentInset.bottom - view.bounds.height)
                    let y: CGFloat = min(bottom, CGFloat(scroll) - view.adjustedContentInset.top)
                    view.setContentOffset(CGPoint(x: view.contentOffset.x, y: y), animated: false)
                }
            }
        }
    }
}
enum PreviewSample {
    static var trip: TravelBook { TravelBook(id: "more-t1", name: "Penang with friends", destination: "George Town", start: Date(), end: Date().addingTimeInterval(4 * 86_400), budget: 120_000, companions: ["Amy", "Chong Wei", "Farah"]) }
}
/// A fuller made-up month for the pictures: everyday shops at everyday times.
enum PreviewExtras {
    /// Minutes after midnight for a day's sample record; today's stay early so none is in the future.
    static func minutes(_ back: Int) -> Int { back == 0 ? 25 : 60 * (9 + (back * 5) % 12) + (back * 17) % 60 }
    static func expenses(_ day: (Int) -> Date) -> [Expense] {
        let rows: [(String, Int, Int, String)] = [
            ("FamilyMart", 890, 0, "餐饮"), ("99 Speedmart", 2360, 1, "购物"), ("Tealive", 1190, 1, "餐饮"), ("PLUS Toll", 430, 1, "交通"),
            ("Village Park Nasi Lemak", 2480, 3, "餐饮"), ("Watsons", 4590, 4, "购物"), ("Shell", 5500, 9, "交通"), ("Kopitiam Lama", 760, 9, "餐饮"),
            ("Popular Bookstore", 3890, 11, "购物"), ("Klinik Mediviron", 6500, 13, "其他"), ("TGV Cinemas", 2800, 14, "娱乐"),
            ("Nasi Kandar Pelita", 1450, 15, "餐饮"), ("MR D.I.Y.", 1990, 16, "购物"), ("Oriental Kopi", 3320, 17, "餐饮"), ("Unifi", 12900, 19, "账单"),
            ("KFC", 2190, 20, "餐饮"), ("Grab", 1420, 21, "交通"), ("Parking Mid Valley", 500, 21, "交通"), ("Jaya Grocer", 7840, 22, "购物")]
        return rows.enumerated().map { index, row in
            Expense(id: "more-" + String(index), merchant: row.0, cents: row.1, date: day(row.2), category: row.3)
        }
    }
    /// Two years of everyday payments, three a day.
    static func twoYears(_ day: (Int) -> Date) -> [Expense] {
        let shops: [(String, String)] = [("FamilyMart", "餐饮"), ("99 Speedmart", "购物"), ("Grab", "交通"), ("Shell", "交通"), ("Tealive", "餐饮"), ("Mydin", "购物"), ("KFC", "餐饮"), ("Netflix", "娱乐"),
                                        ("Watsons", "购物"), ("Unifi", "账单"), ("Aeon", "购物"), ("Oriental Kopi", "餐饮"), ("Parking KLCC", "交通"), ("TGV Cinemas", "娱乐"), ("Guardian", "购物"), ("Kopitiam Lama", "餐饮")]
        var made: [Expense] = []
        for index in 0..<2_000 {
            let shop = shops[(index * 7) % shops.count]
            var entry = Expense(id: "big-" + String(index), merchant: shop.0, cents: 300 + (index * 137) % 9_000, date: day(32 + index / 3), category: shop.1)
            if index % 25 == 0 {
                entry.shares = [Share(id: "big-s" + String(index), name: "Amy", cents: entry.cents / 2, repayments: [Repayment(id: "big-r" + String(index), cents: entry.cents / 2, date: day(31))])]
            }
            made.append(entry)
        }
        return made
    }
    /// This year from a month on, for the story: `-previewYear 1` is a whole year, `-previewYear 10` began in October.
    static func year(from first: Int) -> [Expense] {
        let shops: [(String, String, Int)] = [("Tealive", "餐饮", 1_290), ("FamilyMart", "餐饮", 1_580), ("Grab", "交通", 1_640), ("Tealive", "餐饮", 1_190), ("99 Speedmart", "购物", 4_350), ("Village Park Nasi Lemak", "餐饮", 2_480),
                                               ("Shell", "交通", 6_000), ("Jaya Grocer", "购物", 9_840), ("Unifi", "账单", 12_900), ("TGV Cinemas", "娱乐", 3_200), ("Tealive", "餐饮", 1_450), ("Watsons", "购物", 5_290)]
        let zone = TimeZone.current
        let now = Date()
        let year: Int = Calendar.app.component(.year, from: now)
        let begin: Int = DayNumber.of(year: year, month: first, day: 1), today: Int = DayNumber.of(now, zone: zone)
        let busy: [Double] = [0.95, 0.78, 1.1, 0.9, 0.82, 1.18, 0.98, 1.42, 0.86, 1.08, 0.94, 0.8]
        var made: [Expense] = []
        guard begin <= today else { return [] }
        for day in begin...today {
            // Now and then a day without spending, and in spring some that nobody wrote down.
            if (day * 7) % 9 == 0 { continue }
            let month: Int = DayNumber.parts(day).month
            if month < 6 && (day * 13) % 7 < 2 { continue }
            for turn in 0..<(day == today ? 1 : 2 + day % 2) {
                let shop = shops[(day * 5 + turn * 7) % shops.count]
                let cents: Int = Int(Double(shop.2) * busy[month - 1] * (0.8 + 0.05 * Double((day + turn * 3) % 9)))
                made.append(Expense(id: "year-" + String(day) + "-" + String(turn), merchant: shop.0, cents: cents, date: DayNumber.noon(day, zone: zone).addingTimeInterval(Double(turn) * -5_400), category: shop.1))
            }
        }
        let buy: Int = DayNumber.of(year: year, month: 8, day: 15)
        if buy >= begin && buy <= today { made.append(Expense(id: "year-buy", merchant: "Apple Store", cents: 459_900, date: DayNumber.noon(buy, zone: zone), category: "购物")) }
        return made
    }
    /// A weekend under way, a journey ahead and one that is over.
    static func trips(_ ledger: inout Ledger, _ day: (Int) -> Date) {
        guard PreviewDriver.screen.hasPrefix("trip") || UserDefaults.standard.bool(forKey: "previewTrips") else { return }
        ledger.trips += [
            TravelBook(id: "more-t1", name: "Penang with friends", destination: "George Town", start: day(3), end: day(-2), budget: 120_000, companions: ["Amy", "Chong Wei", "Farah"]),
            TravelBook(id: "more-t2", name: "Japan", destination: "Kyoto", start: day(-41), end: day(-49), budget: 600_000, companions: ["Amy"]),
            TravelBook(id: "more-t3", name: "Cameron Highlands", destination: "Tanah Rata", start: day(152), end: day(150)),
            TravelBook(id: "more-t4", name: "Genting weekend", destination: "Genting Highlands", start: day(12), end: day(9), budget: 40_000)]
        func place(_ name: String, _ latitude: Double, _ longitude: Double) -> ExpensePlace { ExpensePlace(name: name, latitude: latitude, longitude: longitude) }
        ledger.expenses += [
            Expense(id: "more-t1a", merchant: "AirAsia", cents: 21_800, date: day(20), category: "交通", tripID: "more-t1"),
            Expense(id: "more-t1b", merchant: "Heritage Guesthouse", cents: 42_000, date: day(3), category: "其他",
                    shares: [Share(id: "more-t1b1", name: "Amy", cents: 14_000), Share(id: "more-t1b2", name: "Chong Wei", cents: 14_000)], place: place("Heritage Guesthouse", 5.4164, 100.3327), tripID: "more-t1"),
            Expense(id: "more-t1c", merchant: "Line Clear Nasi Kandar", cents: 4_650, date: day(2), category: "餐饮", place: place("Line Clear", 5.4205, 100.3308), tripID: "more-t1"),
            Expense(id: "more-t1d", merchant: "Entopia Butterfly Farm", cents: 15_600, date: day(2), category: "娱乐", place: place("Entopia", 5.4477, 100.2152), tripID: "more-t1"),
            Expense(id: "more-t1e", merchant: "Grab", cents: 2_380, date: day(1), category: "交通", tripID: "more-t1"),
            Expense(id: "more-t1f", merchant: "Tek Sen", cents: 13_800, date: day(1), category: "餐饮",
                    shares: [Share(id: "more-t1f1", name: "Farah", cents: 4_600)], place: place("Tek Sen", 5.4172, 100.3363), tripID: "more-t1"),
            Expense(id: "more-t1g", merchant: "Ghee Hiang", cents: 6_900, date: day(0), category: "购物", tripID: "more-t1"),
            Expense(id: "more-t3a", merchant: "Strawberry Park Hotel", cents: 38_000, date: day(151), category: "其他", tripID: "more-t3")]
    }
    /// The kinds of account people keep: two banks, a wallet, cash, money abroad, and a place the app has no logo for.
    /// Notices set aside, a friend's credit and a statement with lines to check.
    static func pages(_ ledger: inout Ledger, _ day: (Int) -> Date) {
        guard UserDefaults.standard.bool(forKey: "previewPages") else { return }
        if UserDefaults.standard.bool(forKey: "previewSettled") {
            let all: Set<String> = Set(ledger.friendDebtItems.filter { friendKey($0.friend) == friendKey("Amy") }.map(\.id))
            if let plan = try? ledger.settlementPlan(friend: "Amy", selected: all, payment: 3_200, date: day(1)) { _ = try? ledger.confirmManualSettlement(plan, id: "pages-settled", accountID: "tour-maybank") }
            _ = try? ledger.addRefund(expenseID: "tour-e8", cents: 1_200, date: day(2), custom: nil, receivedByMe: nil, bankAccountID: "tour-maybank")
        }
        ledger.dismissedSubscriptions = Set(ledger.subscriptionCandidates(includeHidden: true).prefix(2).map(\.id))
        // Something set aside, remembered or worth a look on each of the small pages.
        if let waiting = BookkeepingReviewItem.items(in: ledger, includingDismissed: true).first { try? ledger.setReviewDismissed(id: waiting.id, dismissed: true) }
        ledger.merchantCategories[merchantIdentity("Sushi King")] = "餐饮"
        ledger.merchantCategories[merchantIdentity("Jaya Grocer")] = "购物"
        ledger.expenses += [Expense(id: "pages-x1", merchant: "Shell Damansara", cents: 8_000, date: day(1), category: "交通"),
                            Expense(id: "pages-x2", merchant: "Shell Damansara", cents: 8_000, date: day(1).addingTimeInterval(420), category: "交通")]
        ledger.filteredNotifications += [
            FilteredNotification(body: "Get 20% off at Tealive with your card this weekend.", title: "Weekend treat", provider: "Maybank", date: day(1)),
            FilteredNotification(body: "Your login code is on its way. Never share it with anyone.", title: "Secure2u", provider: "Maybank", date: day(4)),
            FilteredNotification(body: "Reload RM 50 and collect points until Sunday.", title: "", provider: "TNG", date: day(6))]
        ledger.tngNotices += [
            TNGNotice(bankAccountID: "tour-maybank", id: "pages-c1", body: "RM 50.00 received from Farah.", title: "Money in", date: day(5), usesReceivedDate: false, kind: "incoming", status: "repayment", cents: 5_000, party: "Farah",
                      receiptParts: [ReceiptPart(id: "pages-p1", purpose: "credit", cents: 1_800, person: "Farah")]),
            TNGNotice(bankAccountID: "tour-maybank", id: "pages-c2", body: "RM 120.00 received from Amy.", title: "Money in", date: day(9), usesReceivedDate: false, kind: "incoming", status: "repayment", cents: 12_000, party: "Amy",
                      receiptParts: [ReceiptPart(id: "pages-p2", purpose: "credit", cents: 750, person: "Amy")])]
        let lines: [(String, Int, String, String, String?)] = [("Speedmart 0417", 4_260, "payment", "pending", "The day differs from the payment you wrote down."), ("INSTANT TRANSFER", 15_000, "unknown", "pending", nil),
                                                                    ("Unifi", 12_900, "payment", "recorded", nil), ("Grab", 1_420, "payment", "recorded", nil)]
        for (index, line) in lines.enumerated() {
            var notice = TNGNotice(bankAccountID: "tour-maybank", id: "pages-s" + String(index), body: line.0, title: "Statement", date: day(20 + index), usesReceivedDate: false, kind: line.2, status: line.3, cents: line.1, party: line.0)
            notice.reviewReason = line.4; notice.possibleDuplicate = index == 0
            notice.statementImport = StatementImportStamp(batch: "pages", count: lines.count, created: day(2), noticeHash: "", expenseHash: nil)
            ledger.tngNotices.append(notice)
        }
    }
    static func accounts(_ ledger: inout Ledger, _ day: (Int) -> Date) {
        if let bare = UserDefaults.standard.string(forKey: "previewBare") {
            ledger = Ledger()
            if bare == "first" {
                ledger.bankAccounts = [BankAccount(id: "tour-maybank", name: "Maybank Savings", openingCents: 325_040, openingDate: day(3), institution: "Maybank")]
                var meal = Expense(id: "tour-e1", merchant: "Restoran Ali Maju", cents: 1_250, date: day(0), category: "餐饮")
                meal.bankAccountID = "tour-maybank"
                ledger.expenses = [meal]
            }
            return
        }
        pages(&ledger, day)
        trips(&ledger, day)
        // Only for pictures: the unit tests check the app's own sample.
        let big: Bool = UserDefaults.standard.bool(forKey: "previewBig") || UserDefaults.standard.integer(forKey: "previewYear") > 0
        guard UserDefaults.standard.object(forKey: "previewTab") != nil || !PreviewDriver.screen.isEmpty || big else { return }
        if UserDefaults.standard.bool(forKey: "previewBig") { ledger.expenses += twoYears(day) }
        let first: Int = UserDefaults.standard.integer(forKey: "previewYear")
        if first > 0 {
            ledger.expenses = year(from: first)
            for back in stride(from: 9, to: 150, by: 9) { ledger.setQuiet(DayNumber.of(Date()) - back, true) }
        }
        // Goals this far, in percent: -previewGoals 30,62,100,0
        if let shares = UserDefaults.standard.string(forKey: "previewGoals") {
            let names = ["Japan trip", "Laptop", "Emergency fund", "New phone", "Wedding"], targets = [600_000, 450_000, 1_000_000, 480_000, 2_500_000]
            ledger.savingsGoals = shares.split(separator: ",").enumerated().map { place, text in
                let target: Int = targets[place % 5], saved: Int = target * (Int(text) ?? 0) / 100
                return SavingsGoal(name: names[place % 5], target: target, entries: saved == 0 ? [] : [SavingsEntry(cents: saved, date: day(3))], deadline: place == 0 ? day(-120) : nil)
            }
        }
        ledger.bankAccounts += [
            BankAccount(id: "more-cimb", name: "CIMB Bank", openingCents: 1_250_000, openingDate: day(60), institution: "CIMB Bank", automaticSource: "CIMB", automaticSuffix: "8812"),
            BankAccount(id: "more-cash", name: "Cash", openingCents: 18_000, openingDate: day(60)),
            BankAccount(id: "more-wise", name: "Wise", openingCents: 90_000, openingDate: day(60), institution: "Wise"),
            BankAccount(id: "more-koop", name: "Koperasi Guru", openingCents: 210_000, openingDate: day(60))]
        // How the cards come in with many accounts: Wise at the bottom, or among the first.
        if let place = UserDefaults.standard.string(forKey: "previewWise") {
            ledger.bankAccounts += [
                BankAccount(id: "more-rhb", name: "RHB Savings", openingCents: 330_000, openingDate: day(60), institution: "RHB Bank"),
                BankAccount(id: "more-hlb", name: "Hong Leong", openingCents: 72_000, openingDate: day(60), institution: "Hong Leong Bank"),
                BankAccount(id: "more-gx", name: "GXBank", openingCents: 45_000, openingDate: day(60), institution: "GXBank")]
            if place == "marks" {
                ledger.bankAccounts = ledger.bankAccounts.filter { $0.id == "more-wise" || $0.id == "tour-maybank" || $0.id == "tour-tng" } + [
                    BankAccount(id: "more-grab", name: "GrabPay", openingCents: 6_250, openingDate: day(60), institution: "GrabPay"),
                    BankAccount(id: "more-spay", name: "ShopeePay", openingCents: 3_180, openingDate: day(60), institution: "ShopeePay"),
                    BankAccount(id: "more-rakyat", name: "Bank Rakyat", openingCents: 54_000, openingDate: day(60), institution: "Bank Rakyat"),
                    BankAccount(id: "more-trip", name: "YouTrip", openingCents: 21_000, openingDate: day(60), institution: "YouTrip")]
            } else if let from = ledger.bankAccounts.firstIndex(where: { $0.id == "more-wise" }) {
                let wise = ledger.bankAccounts.remove(at: from)
                ledger.bankAccounts.insert(wise, at: place == "low" ? ledger.bankAccounts.count : 2)
            }
        }
        ledger.bankTransfers += [
            BankTransfer(id: "more-cash1", fromAccountID: "tour-maybank", toAccountID: "more-cash", cents: 20_000, date: day(27)),
            BankTransfer(id: "more-cash2", fromAccountID: "tour-maybank", toAccountID: "more-cash", cents: 15_000, date: day(7)),
            BankTransfer(id: "more-save", fromAccountID: "tour-maybank", toAccountID: "more-cimb", cents: 60_000, date: day(18))]
        ledger.incomes += [
            IncomeEntry(bankAccountID: "tour-maybank", id: "more-pay", source: "Acme Sdn Bhd", cents: 480_000, date: day(51)),
            IncomeEntry(bankAccountID: "more-cimb", id: "more-interest", source: "CIMB Bank", cents: 2_140, date: day(22), kind: .interest)]
        // Friends in every state: one who owes, one both ways, one the person owes.
        ledger.expenses += [
            Expense(id: "more-f1", merchant: "Airbnb Penang", cents: 48_000, date: day(24), category: "娱乐",
                    shares: [Share(id: "more-f1a", name: "Chong Wei", cents: 16_000), Share(id: "more-f1b", name: "Amy", cents: 16_000, repayments: [Repayment(id: "more-f1r", cents: 16_000, date: day(20))])]),
            Expense(id: "more-f2", merchant: "Jaya Grocer", cents: 9_000, date: day(4), category: "购物", shares: [Share(id: "more-f2a", name: "Chong Wei", cents: 4_500)]),
            Expense(id: "more-f3", merchant: "Haidilao", cents: 15_600, date: day(9), category: "餐饮", shares: [Share(id: "more-f3a", name: "Chong Wei", cents: 7_800)], paidByFriend: "Chong Wei"),
            Expense(id: "more-f4", merchant: "Grab", cents: 3_600, date: day(2), category: "交通", shares: [Share(id: "more-f4a", name: "Farah", cents: 1_800)], paidByFriend: "Farah")]
        ledger.expenses.append(Expense(id: "more-f5", merchant: "Concert tickets", cents: 40_000, date: day(12), category: "娱乐",
            shares: [Share(id: "more-f5a", name: "Diana", cents: 20_000, repayments: [Repayment(id: "more-f5r", cents: 20_000, date: day(10))], refundCents: 20_000)],
            refunds: [RefundRecord(id: "more-f5b", cents: 40_000, date: day(5), personalCents: 20_000, shares: ["more-f5a": 20_000])]))
        ledger.tngNotices += [
            TNGNotice(bankAccountID: "tour-tng", id: "more-n1", body: "Payment of RM 18.00 to Lunch Cafe", title: "Payment", date: day(1), usesReceivedDate: false, kind: "payment", status: "pending", cents: 1_800, party: "Lunch Cafe"),
            TNGNotice(bankAccountID: "tour-maybank", id: "more-n3", body: "Payment of RM 28.00 to TGV Cinemas", title: "Payment", date: day(14), usesReceivedDate: false, kind: "payment", status: "recorded", cents: 2_800, party: "TGV Cinemas", expenseID: "more-10"),
            TNGNotice(bankAccountID: "tour-maybank", id: "more-n2", body: "RM 82.00 received from Chong Wei.", title: "Money in", date: day(2), usesReceivedDate: false, kind: "incoming", status: "pending", cents: 8_200, party: "Chong Wei")]
        if PreviewDriver.screen == "detailpart" {
            ledger.expenses.append(Expense(id: "more-f6", merchant: "TGV Cinemas", cents: 9_600, date: day(3), category: "娱乐", shares: [
                Share(id: "more-f6a", name: "Amy", cents: 2_400, repayments: [Repayment(id: "more-f6r", cents: 1_000, date: day(1))]), Share(id: "more-f6b", name: "Ben", cents: 2_400),
                Share(id: "more-f6c", name: "Muhammad Hafizuddin bin Abdul Rahman", cents: 2_400, repayments: [Repayment(id: "more-f6s", cents: 2_400, date: day(1))])]))
        }
        if PreviewDriver.screen == "duplicatesfull" {
            ledger.expenses.append(Expense(id: "more-d1", merchant: "99 Speedmart", cents: 2_360, date: day(1), category: "购物"))
            ledger.expenses.append(Expense(id: "more-d2", merchant: "Grab", cents: 1_420, date: day(21), category: "交通"))
        }
        // Only for their own pages: they would change the total on the Overview.
        if PreviewDriver.screen.hasPrefix("claim") {
            var hotel = Expense(id: "more-c1", merchant: "Hotel Seri Malaysia", cents: 32_000, date: day(6), category: "旅行")
            hotel.reimbursement = ReimbursementClaim(recipient: "Acme Sdn Bhd", cents: 32_000, receipts: [ReimbursementReceipt(id: "more-c1r", cents: 12_000, date: day(2))])
            var toll = Expense(id: "more-c2", merchant: "PLUS Toll", cents: 1_860, date: day(8), category: "交通")
            toll.reimbursement = ReimbursementClaim(recipient: "Acme Sdn Bhd", cents: 1_860)
            ledger.expenses += [hotel, toll]
        }
        // Only for their own pages: they would change the count on the Overview.
        if PreviewDriver.screen.hasPrefix("notice") {
            ledger.tngNotices.append(TNGNotice(bankAccountID: "tour-maybank", id: "more-n4", body: "RM 89.90 received from Shopee.", title: "Money in", date: day(10), usesReceivedDate: false, kind: "incoming", status: "pending", cents: 8_990, party: "Shopee"))
            var twice = TNGNotice(bankAccountID: "tour-maybank", id: "more-n5", body: "Payment of RM 23.60 to 99 Speedmart", title: "Payment", date: day(1), usesReceivedDate: false, kind: "payment", status: "pending", cents: 2_360, party: "99 Speedmart")
            twice.possibleDuplicate = true
            ledger.tngNotices.append(twice)
        }
        let cash: Set<String> = ["more-0", "more-2", "more-7", "more-11", "more-13"]
        for index in ledger.expenses.indices where cash.contains(ledger.expenses[index].id) { ledger.expenses[index].bankAccountID = "more-cash" }
    }
}
struct PreviewDriverRoot<Content: View>: View {
    @StateObject private var model = LedgerModel.starting()
    @ViewBuilder let content: () -> Content
    var body: some View {
        Group {
            if SpeedLog.on { content().modifier(SpeedRun()) }
            else if PreviewDriver.screen.isEmpty { content() }
            else { PreviewScreens(name: PreviewDriver.screen).environmentObject(model) }
        }
        .task {
            // -previewTall YES: the open sheet pulled up to its full height, as a finger would.
            guard UserDefaults.standard.bool(forKey: "previewTall") else { return }
            try? await Task.sleep(for: .seconds(2.5))
            let scene: UIWindowScene? = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
            var top: UIViewController? = scene?.windows.first(where: \.isKeyWindow)?.rootViewController
            while let next = top?.presentedViewController { top = next }
            let sheet: UISheetPresentationController? = top?.sheetPresentationController
            sheet?.animateChanges { sheet?.selectedDetentIdentifier = .large }
        }
        .task {
            // -previewBanner SECONDS: a real notification then, and a second one sixteen seconds later for the Lock Screen.
            let wait: Double = UserDefaults.standard.double(forKey: "previewBanner")
            if wait > 0 {
                let center = UNUserNotificationCenter.current()
                _ = try? await center.requestAuthorization(options: [.alert, .sound])
                let content = UNMutableNotificationContent()
                content.title = tr("今天的消费记好了吗？", "Have you recorded today's spending?", "Sudah rekod belanja hari ini?")
                content.body = tr("打开月记，补上今天的消费，也检查自动记账有没有遗漏。", "Open YueJi to record today's spending and check for missing automatic entries.", "Buka YueJi untuk merekod belanja hari ini dan semak rekod automatik.")
                for (index, after) in [wait, wait + 16].enumerated() {
                    try? await center.add(UNNotificationRequest(identifier: "preview-banner-\(index)", content: content, trigger: UNTimeIntervalNotificationTrigger(timeInterval: after, repeats: false)))
                }
            }
            // -previewReminder SECONDS: the moon's own reminder then, as it would come in the evening.
            let ask: Double = UserDefaults.standard.double(forKey: "previewReminder")
            if ask > 0 {
                let center = UNUserNotificationCenter.current()
                _ = try? await center.requestAuthorization(options: [.alert, .sound])
                LedgerNotifications.registerActions()
                let run: Int = max(0, UserDefaults.standard.integer(forKey: "previewRun")), today: Int = DayNumber.of(Date())
                let days = WrittenDays(entries: Set((0..<run).map { today - 1 - $0 }))
                if let item = MoonReminder.plan(days, now: DayNumber.noon(today), minutes: 1_260, stars: true).first {
                    let content = MoonReminder.request(item).content
                    PreviewMarks.note("reminder: " + content.title + " | " + content.body)
                    try? await center.add(UNNotificationRequest(identifier: "preview-reminder", content: content, trigger: UNTimeIntervalNotificationTrigger(timeInterval: ask, repeats: false)))
                }
            }
            // A small REAL ledger, so that saving can be tried; the picture sample is read-only.
            if UserDefaults.standard.bool(forKey: "previewSeed"), !model.isPreview {
                let start = Date().addingTimeInterval(-20 * 86_400)
                _ = try? await model.mutate { ledger in
                    ledger = Ledger() // Nothing left over from the test before.
                    ledger.bankAccounts = [BankAccount(id: "seed-a", name: "Seed Bank", openingCents: 100_000, openingDate: start)]
                    ledger.expenses = [Expense(id: "seed-e", merchant: "Seed Dinner", cents: 9_600, date: start.addingTimeInterval(86_400), category: "餐饮",
                        shares: [Share(id: "seed-s", name: "Amy", cents: 3_200)])]
                    if UserDefaults.standard.bool(forKey: "previewCards") {
                        ledger.bankAccounts = [BankAccount(id: "seed-a", name: "Maybank", openingCents: 325_040, openingDate: start), BankAccount(id: "seed-b", name: "TNG eWallet", openingCents: 4_810, openingDate: start),
                                               BankAccount(id: "seed-c", name: "Wise", openingCents: 120_000, openingDate: start)]
                    }
                    if UserDefaults.standard.object(forKey: "previewRun") != nil {
                        // Days in a row up to yesterday, one of them without spending; before them one missing day, then more.
                        for key in ["dailyStar.seen.v1", "dailyStar.reached.v1", "opening.wokeDay"] { UserDefaults.standard.removeObject(forKey: key) }
                        let run: Int = UserDefaults.standard.integer(forKey: "previewRun"), today: Int = DayNumber.of(Date())
                        let shops: [(String, Int, String)] = [("Village Park", 2_480, "餐饮"), ("99 Speedmart", 2_360, "购物"), ("Grab", 1_420, "交通"), ("Tealive", 1_190, "餐饮"), ("Shell", 5_500, "交通"), ("Jaya Grocer", 7_840, "购物")]
                        ledger.expenses = []
                        for back in 1...(run + 8) where back != run + 1 {
                            if back == 3 { ledger.setQuiet(today - back, true); continue }
                            let shop = shops[back % shops.count]
                            ledger.expenses.append(Expense(id: "seed-d" + String(back), merchant: shop.0, cents: shop.1, date: DayNumber.noon(today - back), category: shop.2))
                        }
                        ledger.budgets[monthKey(Date())] = 150_000
                    }
                    if UserDefaults.standard.bool(forKey: "previewPlans") {
                        ledger.savingsGoals = [SavingsGoal(name: "Japan trip", target: 60_000, entries: [SavingsEntry(cents: 18_000)]), SavingsGoal(name: "Laptop", target: 300_000)]
                        ledger.recurring = [RecurringExpense(id: "seed-r", name: "Unifi", minor: 12_900, start: Date().addingTimeInterval(-3 * 86_400))]
                        ledger.expenses.append(Expense(id: "seed-u", merchant: "Unifi Fibre", cents: 13_900, date: Date().addingTimeInterval(-2 * 86_400), category: "账单"))
                    }
                    if UserDefaults.standard.bool(forKey: "previewJars") {
                        func goal(_ id: String, _ name: String, _ target: Int, _ saved: Int, _ ago: Double) -> SavingsGoal {
                            SavingsGoal(id: id, name: name, target: target, entries: saved == 0 ? [] : [SavingsEntry(cents: saved, date: Date().addingTimeInterval(-ago * 86_400))])
                        }
                        ledger.savingsGoals = [goal("jar-c", "Emergency fund", 500_000, 500_000, 9), goal("jar-b", "Laptop", 350_000, 105_000, 4), goal("jar-a", "Japan trip", 600_000, 372_000, 1), goal("jar-d", "New bike", 180_000, 0, 0)]
                    }
                    if UserDefaults.standard.bool(forKey: "previewNotice") {
                        ledger.expenses.append(Expense(id: "seed-f", merchant: "Seed Lunch", cents: 3_600, date: start.addingTimeInterval(3 * 86_400), category: "餐饮",
                            shares: [Share(id: "seed-t", name: "Amy", cents: 1_800)]))
                        var paid = TNGNotice(bankAccountID: "seed-a", id: "seed-n", body: "You received RM18.00 from Amy", title: "Money received", date: Date().addingTimeInterval(-7_200), usesReceivedDate: false, kind: "incoming", status: "pending", cents: 1_800, party: "Amy")
                        paid.sourceBank = "Maybank"
                        ledger.tngNotices.append(paid)
                    }
                }
            }
            for _ in 0..<3 {
                try? await Task.sleep(for: .milliseconds(900))
                PreviewDriver.scrollNow()
            }
            switch PreviewDriver.action {
            case "bubble":
                try? await Task.sleep(for: .seconds(1.6))
                MoonHeart.shared.feel(.proud, for: 60); MoonHeart.shared.say(UserDefaults.standard.string(forKey: "previewWords") ?? tr("今天还可以花 RM 57.31。", "You can still spend RM 57.31 today.", "Anda masih boleh belanja RM 57.31 hari ini."), for: 60)
            case "cheer":
                try? await Task.sleep(for: .seconds(1.6)); MoonHeart.shared.cheer(); MoonHeart.shared.sparkle()
            default: break
            }
        }
    }
}
/// How long the screen stands still: a stopwatch inside the app, away from a UI test, which slows everything down.
@MainActor final class SpeedLog: NSObject {
    static let shared = SpeedLog()
    static var on: Bool { UserDefaults.standard.bool(forKey: "previewSpeed") }
    private var link: CADisplayLink?
    private var last: CFTimeInterval = 0
    private var longest: CFTimeInterval = 0
    private var lost: CFTimeInterval = 0
    private var lines: [String] = []
    @objc private func tick() {
        let now: CFTimeInterval = CACurrentMediaTime()
        let gap: CFTimeInterval = now - last
        longest = max(longest, gap)
        if gap > 0.034 { lost += gap - 0.0167 }
        last = now
    }
    func measure(_ name: String, wait: Double = 1.4, _ act: () -> Void) async {
        if link == nil {
            let made = CADisplayLink(target: self, selector: #selector(tick))
            made.add(to: .main, forMode: .common)
            link = made
        }
        last = CACurrentMediaTime(); longest = 0; lost = 0
        act()
        try? await Task.sleep(for: .seconds(wait))
        add(name + "|" + String(Int(longest * 1000)) + "|" + String(Int(lost * 1000)))
    }
    func add(_ line: String) {
        lines.append(line)
        let folder: URL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        try? lines.joined(separator: "\n").write(to: folder.appendingPathComponent("speed.txt"), atomically: true, encoding: .utf8)
    }
}
struct SpeedPage: Identifiable, View {
    let id: String
    var body: some View {
        switch id {
        case "entry": ExpenseEditor(original: nil)
        case "transferform": NavigationStack { BankTransferForm(entryType: .constant("ownTransfer")) }
        case "billform": RecurringEditor(original: nil)
        case "accountform": BankAccountEditor()
        default: PreviewScreens(name: id)
        }
    }
}
struct SpeedRun: ViewModifier {
    @EnvironmentObject private var model: LedgerModel
    @State private var page: SpeedPage?
    func body(content: Content) -> some View {
        content
            .sheet(item: $page) { (shown: SpeedPage) in shown.environmentObject(model) }
            .task { if SpeedLog.on { await run() } }
    }
    private func ledgerList() -> UIScrollView? {
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            for window in scene.windows {
                if let found = PreviewDriver.scrollViews(in: window).first(where: { $0.window != nil && $0.contentSize.height > 3_000 }) { return found }
            }
        }
        return nil
    }
    private func run() async {
        try? await Task.sleep(for: .seconds(8))
        let log = SpeedLog.shared
        log.add("entries " + String(model.ledger.expenses.count))
        await log.measure("nothing at all", wait: 2) {}
        let names: [Int: String] = [0: "Overview", 1: "Ledger", 6: "Tools", 5: "Accounts", 3: "Friends"]
        for round in 1...3 {
            for tab in [1, 6, 5, 3, 0] {
                await log.measure("tab " + (names[tab] ?? "") + " " + String(round)) { NotificationCenter.default.post(name: Notification.Name("speedTab"), object: tab) }
                if tab == 1, let list = ledgerList() {
                    for step in 1...3 {
                        await log.measure("scroll Ledger " + String(step), wait: 1) { list.setContentOffset(CGPoint(x: 0, y: CGFloat(step) * 1_400), animated: true) }
                    }
                    list.setContentOffset(CGPoint(x: 0, y: -list.adjustedContentInset.top), animated: false)
                }
            }
        }
        let pages: [String] = ["entry", "settle", "friend", "detail", "transferform", "billform", "accountform", "scan", "scanned", "category", "review", "year", "health", "settings", "bills", "tax",
                               "networth", "car", "savings", "inbox", "incomingrepay", "challenges", "fuel", "shopping", "travel", "duplicates", "guide"]
        for name in pages {
            for round in 1...2 {
                await log.measure("open " + name + " " + String(round)) { page = SpeedPage(id: name) }
                await log.measure("close " + name + " " + String(round), wait: 1) { page = nil }
            }
        }
        let big: Ledger = model.ledger
        let saves: [String] = await Task.detached { SpeedRun.saves(big) }.value
        for line in saves { log.add(line) }
        log.add("done")
    }
    /// What a save costs with this ledger, and which part of it takes the time.
    nonisolated private static func saves(_ big: Ledger) -> [String] {
        var lines: [String] = []
        func time(_ name: String, _ work: () throws -> Void) {
            let start: CFTimeInterval = CACurrentMediaTime()
            var failed: String = ""
            do { try work() } catch { failed = " " + error.localizedDescription }
            lines.append("save " + name + "|" + String(Int((CACurrentMediaTime() - start) * 1000)) + "|0" + failed)
        }
        let store: LocalStore = LocalStore.shared
        time("whole ledger, first") { try store.change { $0 = big } }
        for index in 1...4 {
            time("one entry " + String(index)) { try store.change { $0.expenses.append(Expense(id: "speed-" + String(index), merchant: "Speed", cents: 100, date: Date())) } }
            time("read it back " + String(index)) { _ = try store.readSnapshot() }
        }
        var data = Data()
        time("part: encode") { data = try LocalStore.encode(big) }
        time("part: check") { _ = try big.validated() }
        time("part: decode and check") { _ = try LocalStore.decode(data) }
        time("part: snapshot copy") { _ = try LocalStore.exportData(big) }
        let file: URL = FileManager.default.temporaryDirectory.appendingPathComponent("speed.json")
        time("part: write the file") { try data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]) }
        time("part: file coordination") {
            var error: NSError?
            NSFileCoordinator().coordinate(writingItemAt: file, options: .forMerging, error: &error) { _ in }
        }
        time("part: page index") { _ = LedgerNavigationIndex(ledger: big) }
        lines.append("bytes " + String(data.count))
        return lines
    }
}
/// The month's moon at every age.
struct PreviewMoons: View {
    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3), spacing: 34) {
            ForEach([0, 0.032, 0.1, 0.2, 0.32, 0.42, 0.5, 0.6, 0.7, 0.8, 0.9, 1], id: \.self) { (lit: Double) in
                VStack(spacing: 22) { MoonPhotograph(phase: lit).frame(width: 78, height: 78); Text(String(lit)).font(.caption) }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
    }
}
/// Which of two buttons in one list row gets the tap: a link or button for the row and a small one in or on it.
struct TapLab: View {
    @State private var said = ""
    @State private var opened: String?
    @Namespace private var zoom
    private func pill(_ name: String) -> some View {
        Button { said += name + "! " } label: {
            Text("Do").padding(.horizontal, 12).padding(.vertical, 5).background(Color.blue.opacity(0.15), in: Capsule()).contentShape(Rectangle())
        }.accessibilityIdentifier("lab." + name)
    }
    private func words(_ name: String) -> some View { Text("Row " + name).frame(maxWidth: .infinity, alignment: .leading) }
    @ViewBuilder private func everything<Row: View>(_ name: String, _ row: Row) -> some View {
        row.yuejiZoomSource(id: name, namespace: zoom)
            .swipeActions(edge: .leading, allowsFullSwipe: true) { Button("Swipe") {} }
            .contextMenu { Button("Menu") {} }
    }
    var body: some View {
        NavigationStack {
            List {
                Text(said.isEmpty ? "nothing" : said).accessibilityIdentifier("lab.said")
                NavigationLink { Text("a").navigationTitle("Opened") } label: { HStack { words("a"); pill("a").buttonStyle(TilePressStyle()) } }
                NavigationLink { Text("b").navigationTitle("Opened") } label: { HStack { words("b"); pill("b").buttonStyle(TilePressStyle()) } }.contextMenu { Button("Menu") {} }
                NavigationLink { Text("c").navigationTitle("Opened") } label: { HStack { words("c"); pill("c").buttonStyle(TilePressStyle()) } }.yuejiZoomSource(id: "c", namespace: zoom)
                everything("d", NavigationLink { Text("d").navigationTitle("Opened") } label: { HStack { words("d"); pill("d").buttonStyle(.borderless) } })
                everything("e", NavigationLink { Text("e").navigationTitle("Opened") } label: { HStack { words("e"); pill("e").hidden().rowActionSpot() } }
                    .rowAction { pill("e").buttonStyle(TilePressStyle()) })
                everything("f", Button { opened = "f" } label: { HStack { words("f"); pill("f").hidden().rowActionSpot() }.contentShape(Rectangle()) }
                    .rowAction { pill("f").buttonStyle(TilePressStyle()) })
                everything("g", Button { opened = "g" } label: { HStack { words("g"); pill("g").hidden().rowActionSpot() }.contentShape(Rectangle()) }
                    .buttonStyle(ElegantPressStyle()).rowAction { pill("g").buttonStyle(TilePressStyle()) })
                everything("h", NavigationLink { Text("h").navigationTitle("Opened") } label: { HStack { words("h"); pill("h").buttonStyle(TilePressStyle()) } })
            }
            .navigationTitle("Lab").navigationBarTitleDisplayMode(.inline)
            .navigationDestination(item: $opened) { name in Text(name).navigationTitle("Opened") }
        }
    }
}
/// Every picture of the guide, six to a screen.
struct GuideWall: View {
    let page: Int
    private static var scenes: [GuideScene] {
        let plain: [GuideScene] = [.overviewAdd, .overviewScan, .overviewGear, .overviewWaiting, .entryForm, .entrySaved,
            .ledgerSearch, .ledgerDays, .ledgerCategory, .receiptChoose, .receiptCheck, .receiptItems,
            .receiptShares, .payment, .splitPage, .friendsOwed, .friendsSettle, .settleForm,
            .friendsSettled, .friendsOpen, .friendPage, .reminder, .tools, .toolsBills,
            .billsAdd, .billForm, .homeWidget, .controlCentre, .answer, .settingsAppearance,
            .settingsBackup, .appearance, .backupFolder]
        let pay: [GuideScene] = (0..<5).map { GuideScene.shortcut(.applePay, $0) }
        let tng: [GuideScene] = (0..<5).map { GuideScene.shortcut(.tng, $0) }
        return plain + pay + tng
    }
    var body: some View {
        let six: [GuideScene] = Array(Self.scenes.dropFirst(page * 6).prefix(6))
        VStack(spacing: 8) {
            ForEach(0..<3, id: \.self) { row in
                HStack(spacing: 8) {
                    ForEach(0..<2, id: \.self) { column in
                        let index: Int = row * 2 + column
                        if index < six.count { GuidePicture(scene: six[index], active: true) } else { Color.clear }
                    }
                }
            }
        }
        .padding(6)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
    }
}
/// What the seldom seen pages need: a place, a receipt, somebody an item belongs to.
struct PreviewRest {
    var owner: ItemOwnership? = nil
    var relief = "lifestyle"
    var brand = "Perodua"
    var claims: Set<String> = []
    /// The number a day has on the star path.
    var today: Int { DayNumber.of(Date()) }
    var paper: UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: 300, height: 420)).image { context in
            UIColor.white.setFill(); context.fill(CGRect(x: 0, y: 0, width: 300, height: 420))
            UIColor.darkGray.setFill()
            for line in 0..<14 { context.fill(CGRect(x: 30, y: 40 + line * 25, width: line % 3 == 2 ? 150 : 240, height: 7)) }
        }
    }
    func before(_ ledger: Ledger) -> [BankHistory.Entry] {
        guard let account = ledger.bankAccounts.first else { return [] }
        return Array(BankHistory(ledger: ledger, account: account).entries.suffix(6))
    }
    func itemized(_ all: [Expense]) -> Expense {
        var one: Expense = all.first { !($0.items ?? []).isEmpty } ?? all[0]
        if (one.items ?? []).isEmpty {
            one.items = [ExpenseItem(name: "Salmon sushi", cents: one.cents / 2, category: "餐饮"), ExpenseItem(name: "Green tea", cents: one.cents - one.cents / 2, category: "餐饮")]
        }
        return one
    }
    func placed(_ all: [Expense]) -> [Expense] {
        let spots: [(Double, Double)] = [(3.1490, 101.7130), (3.1177, 101.6774), (3.1310, 101.6700), (3.0733, 101.6070), (3.1579, 101.7120)]
        return zip(all, spots).map { one, spot in var here = one; here.place = ExpensePlace(name: one.merchant, latitude: spot.0, longitude: spot.1); return here }
    }
    func claimed(_ ledger: Ledger) -> Expense { ledger.openReimbursements().first ?? ledger.expenses[0] }
}
struct PreviewRestore: View {
    let ledger: Ledger
    private var preview: RestorePreview? {
        let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(ledger) else { return nil }
        return try? RestorePreview(data: data)
    }
    var body: some View { if let preview { RestorePreviewView(preview: preview, onRestored: {}) } else { Text("No copy") } }
}
struct PreviewRestScreens0: View {
    let screen: String
    @EnvironmentObject private var model: LedgerModel
    @State private var rest = PreviewRest()
    var body: some View {
        switch screen {
        case "x_earlier": NavigationStack { EarlierMovementsView(entries: rest.before(model.ledger)) }
        case "x_topups": NavigationStack { BankTransfersView(accountID: nil) }
        case "x_catpage": NavigationStack { CategoryListPage(selection: "餐饮") { _ in } }
        case "x_ownership": NavigationStack { ItemOwnershipPicker(ownership: $rest.owner, friendNames: ["Amy", "Ben", "Chong Wei"], payer: nil, lineCents: 2_400) }
        case "x_friendsum": NavigationStack { FriendSummaryView() }
        case "x_fuelcalc": NavigationStack { FuelCalculatorView() }
        case "x_shops": NavigationStack { MerchantRulesView() }
        case "x_friendstatement": NavigationStack { FriendStatementView(key: friendKey("Amy")) }
        case "x_storyentries": NavigationStack { LedgerStoryEntries(entries: Array(model.ledger.expenses.prefix(9))) }
        case "x_applepay": NavigationStack { ShortcutSetupGuide(provider: .applePay) }
        case "x_tng": NavigationStack { ShortcutSetupGuide(provider: .tng) }
        case "x_language": NavigationStack { AppLanguageSettings() }
        case "x_market": NavigationStack { MarketPricesView() }
        case "x_planpick": NavigationStack { PlanningExpensePicker(year: 2026) { _ in } }
        case "x_reliefcat": NavigationStack { TaxReliefCategoryView(categoryID: "lifestyle", year: 2026) }
        case "x_reliefpick": NavigationStack { TaxReliefCategoryPicker(year: 2026, selection: $rest.relief) }
        default: Text(screen)
        }
    }
}
struct PreviewRestScreens1: View {
    let screen: String
    @EnvironmentObject private var model: LedgerModel
    @State private var rest = PreviewRest()
    var body: some View {
        switch screen {
        case "x_chargewatch": NavigationStack { ChargeWatchView() }
        case "x_vehiclelist": NavigationStack { VehicleChoiceList(title: "Brand", choices: ["Perodua", "Proton", "Honda", "Toyota", "Mazda"], selection: $rest.brand) }
        case "x_pricehidden": NavigationStack { PriceHiddenView() }
        case "x_pricechecks": NavigationStack { PriceChecksListView() }
        case "x_pricecheck": NavigationStack { PriceCheckDetailView(id: model.ledger.priceChecks.first?.id ?? "") }
        case "x_hiddensubs": NavigationStack { HiddenSubscriptionsView() }
        case "x_claimmatch": NavigationStack { ReimbursementMatchPicker(cents: 5_000, selected: $rest.claims) }
        case "x_claimpick": NavigationStack { ReimbursementEntryPicker() }
        case "x_txshot": NavigationStack { TransactionScreenshotView() }
        case "x_credituse": NavigationStack { ReceiptCreditUseView(receiptID: "pages-c1", partID: "pages-p1") }
        case "x_settlelink": NavigationStack { SettlementPaymentLinkView(settlementID: model.ledger.settlements.first?.id ?? "") }
        case "x_noticefriends": NavigationStack { NoticeSettlementFriendView(noticeID: "tour-n1") }
        case "x_pricealerts": NavigationStack { PriceAlertsView() }
        case "x_openprices": NavigationStack { OpenPricesView() }
        case "x_barcode": NavigationStack { BarcodeLookupView() }
        case "x_starday": NavigationStack { StarDayEntries(day: rest.today) }
        default: Text(screen)
        }
    }
}
struct PreviewRestScreens2: View {
    let screen: String
    @EnvironmentObject private var model: LedgerModel
    @State private var rest = PreviewRest()
    var body: some View {
        switch screen {
        case "x_filtereditem": NavigationStack { FilteredNotificationDetail(item: model.ledger.filteredNotifications[0]) }
        case "x_ignored": NavigationStack { IgnoredBookkeepingView() }
        case "x_refunds": NavigationStack { RefundsView(expenseID: "more-f5") }
        case "x_tripmap": NavigationStack { TravelSpendingMap(entries: rest.placed(model.ledger.expenses)) }
        case "x_correct": Color(uiColor: .systemGroupedBackground).sheet(isPresented: .constant(true)) { BalanceCorrectionView(account: model.ledger.bankAccounts[0]) }
        case "x_gplace": Color(uiColor: .systemGroupedBackground).sheet(isPresented: .constant(true)) { GooglePlaceImportSheet { _ in } }
        case "x_place": Color(uiColor: .systemGroupedBackground).sheet(isPresented: .constant(true)) { ExpensePlaceMapSheet(initial: nil, merchantHint: "Sushi King", transactionDate: Date(), receiptAddress: "", receiptPhone: "", onSave: { _ in }) }
        case "x_items": Color(uiColor: .systemGroupedBackground).sheet(isPresented: .constant(true)) { ExpenseItemsEditor(original: rest.itemized(model.ledger.expenses), onClose: {}) }
        case "x_restore": Color(uiColor: .systemGroupedBackground).sheet(isPresented: .constant(true)) { PreviewRestore(ledger: model.ledger) }
        case "x_category": Color(uiColor: .systemGroupedBackground).sheet(isPresented: .constant(true)) { CategoryEditor(initial: CustomCategory(name: "Pets", icon: "pawprint.fill", color: "purple")) }
        case "x_filter": Color(uiColor: .systemGroupedBackground).sheet(isPresented: .constant(true)) { LedgerFilterEditor(value: LedgerFilter()) { _ in } }
        case "x_batch": Color(uiColor: .systemGroupedBackground).sheet(isPresented: .constant(true)) { LedgerCategoryBatch(entries: Array(model.ledger.expenses.prefix(5))) }
        case "x_payqr": Color(uiColor: .systemGroupedBackground).sheet(isPresented: .constant(true)) { PaymentQRView(amount: nil) }
        case "x_paydetails": Color(uiColor: .systemGroupedBackground).sheet(isPresented: .constant(true)) { PaymentDetailsView() }
        case "x_allocateincome": Color(uiColor: .systemGroupedBackground).sheet(isPresented: .constant(true)) { IncomeAllocationSheet(request: IncomeAllocationRequest(source: model.ledger.incomes[0].sourceKey)) }
        case "x_stockimport": Color(uiColor: .systemGroupedBackground).sheet(isPresented: .constant(true)) { StockImportForm(symbol: "NASDAQ:NVDA") { _ in } }
        case "x_langpack": Color(uiColor: .systemGroupedBackground).sheet(isPresented: .constant(true)) { if #available(iOS 18.0, *) { LanguagePackPreparation(option: AppLanguage.options[AppLanguage.options.count - 1]) } }
        default: Text(screen)
        }
    }
}
struct PreviewRestScreens3: View {
    let screen: String
    @EnvironmentObject private var model: LedgerModel
    @State private var rest = PreviewRest()
    var body: some View {
        switch screen {
        case "x_marketlink": Color(uiColor: .systemGroupedBackground).sheet(isPresented: .constant(true)) { MarketLinkPicker(itemName: "Eggs 10s") { _ in } }
        case "x_networthitem": Color(uiColor: .systemGroupedBackground).sheet(isPresented: .constant(true)) { NetWorthItemEditor(original: nil) }
        case "x_networthedit": Color(uiColor: .systemGroupedBackground).sheet(isPresented: .constant(true)) { NetWorthItemEditor(original: model.ledger.netWorthItems.first) }
        case "x_reliefclaim": Color(uiColor: .systemGroupedBackground).sheet(isPresented: .constant(true)) { TaxReliefClaimEditor(original: nil, draft: TaxReliefClaimDraft(category: "lifestyle", year: 2026)) }
        case "x_warranty": Color(uiColor: .systemGroupedBackground).sheet(isPresented: .constant(true)) { WarrantyEditor(original: nil) }
        case "x_debtterms": Color(uiColor: .systemGroupedBackground).sheet(isPresented: .constant(true)) { DebtTermsEditor(item: model.ledger.netWorthItems.first { $0.group == .loan } ?? model.ledger.netWorthItems[0]) }
        case "x_vehicle": Color(uiColor: .systemGroupedBackground).sheet(isPresented: .constant(true)) { ParkingVehicleEditor(store: ParkingStore.shared(scope: "preview"), plate: "WXY 1234", vehicle: ParkingVehicle()) }
        case "x_vehiclenew": Color(uiColor: .systemGroupedBackground).sheet(isPresented: .constant(true)) { ParkingVehicleEditor(store: ParkingStore.shared(scope: "preview"), plate: "", vehicle: ParkingVehicle(), adding: true) }
        case "x_photo": Color(uiColor: .systemGroupedBackground).sheet(isPresented: .constant(true)) { ReceiptPhotoViewer(image: rest.paper) }
        case "x_nextpayment": Color(uiColor: .systemGroupedBackground).sheet(isPresented: .constant(true)) { NextPaymentSheet(rule: model.ledger.recurring[0]) }
        case "x_receiptcompare": Color(uiColor: .systemGroupedBackground).sheet(isPresented: .constant(true)) { ReceiptComparisonView(image: rest.paper, item: ScannedReceipt.Item(name: "Nasi lemak", amount: "12.00"), unit: "12.00") }
        case "x_claimeditor": Color(uiColor: .systemGroupedBackground).sheet(isPresented: .constant(true)) { ReimbursementEditor(expense: model.ledger.expenses[2], receiptMode: false) }
        case "x_claimreceipt": Color(uiColor: .systemGroupedBackground).sheet(isPresented: .constant(true)) { ReimbursementEditor(expense: rest.claimed(model.ledger), receiptMode: true) }
        default: Text(screen)
        }
    }
}
struct PreviewScreens: View {
    let name: String
    @EnvironmentObject private var model: LedgerModel
    var body: some View {
        switch name {
        case "editor": Color(uiColor: .systemGroupedBackground).sheet(isPresented: .constant(true)) { ExpenseEditor(original: nil) }
        case "category": NavigationStack { CategoryPaymentsView(category: "餐饮", month: Date()) }
        case "year": NavigationStack { YearReviewView(month: Date()) }
        case "savings": NavigationStack { SavingsGoalsView() }
        case "kinds": Color(uiColor: .systemGroupedBackground).sheet(isPresented: .constant(true)) { ExpenseEditor(original: nil).sheet(isPresented: .constant(true)) { EntryKindSheet(selection: .constant("expense")) } }
        case "health": NavigationStack { MoneyHealthView() }
        case "detail": NavigationStack { ExpenseDetailView(id: "tour-e8", embeddedInNavigation: true) }
        case "settings": SettingsView(onClose: {})
        case "opening": OpeningAnimationView(sound: false, ready: true) {}
        case "moons": PreviewMoons()
        case "review": NavigationStack { MonthlyReviewView(month: Date()) }
        case "fuel": NavigationStack { FuelSubsidyView() }
        case "upcoming": NavigationStack { UpcomingView(initialMonth: Date()) }
        case "compare": NavigationStack { SpendingComparisonView(month: Date()) }
        case "debts": NavigationStack { DebtPlannerView() }
        case "warranties": NavigationStack { WarrantiesView() }
        case "claims": NavigationStack { ReimbursementsView() }
        case "bills": RecurringView()
        case "forecast": NavigationStack { CashForecastView() }
        case "tax": NavigationStack { TaxReliefView() }
        case "friend": NavigationStack { FriendDetailView(key: "amy") }
        case "chong": NavigationStack { FriendDetailView(key: "chong wei") }
        case "ben": NavigationStack { FriendDetailView(key: "ben") }
        case "settle": NavigationStack { SettlementSelectionView(friend: "chong wei") }
        case "settleamy": NavigationStack { SettlementSelectionView(friend: "amy") }
        case "settlereview":
            if let plan = try? model.ledger.settlementPlan(friend: "chong wei", selected: Set(model.ledger.friendDebtItems.filter { friendKey($0.friend) == "chong wei" && $0.balance != 0 }.map(\.id)), payment: 10_000, date: Date()) {
                NavigationStack { SettlementReviewView(plan: plan, suggestedAccountID: "tour-maybank") }
            }
        case "friendspending": NavigationStack { FriendSpendingView(friend: "chong wei") }
        case "refund": NavigationStack { RefundFriendPaymentView(expenseID: "more-f5", shareID: "more-f5a") }
        case "splits": NavigationStack { SplitHistoryView() }
        case "repay":
            if let entry = model.expense(id: "tour-e8"), let share = entry.shares.first { RepaymentView(target: RepayTarget(expense: entry, share: share)) }
        case "detail2": NavigationStack { ExpenseDetailView(id: "tour-e6", embeddedInNavigation: true) }
        // Paid by a friend; a share paid too much after a refund; one partly paid; every bank's mark.
        case "detailpaid": NavigationStack { ExpenseDetailView(id: "more-f3", embeddedInNavigation: true) }
        case "detailback": NavigationStack { ExpenseDetailView(id: "more-f5", embeddedInNavigation: true) }
        case "detailpart": NavigationStack { ExpenseDetailView(id: "more-f6", embeddedInNavigation: true) }
        case "marks": BankMarkWall()
        case "marks2": BankMarkWall(cards: true)
        case "loan": Color(uiColor: .systemGroupedBackground).sheet(isPresented: .constant(true)) { NavigationStack { LendingEntryView(entryType: .constant("loan")) } }
        case "scan": NavigationStack { ReceiptScanView() }
        case "networth": NavigationStack { NetWorthView() }
        case "car": NavigationStack { CarCostsView() }
        case "ai": NavigationStack { AIFeaturesSettingsView() }
        case "notify": NavigationStack { NotificationSettingsView() }
        case "categories": NavigationStack { CategoriesView() }
        case "income": Color(uiColor: .systemGroupedBackground).sheet(isPresented: .constant(true)) { IncomeEditor() }
        case "account": NavigationStack { BankAccountDetail(accountID: UserDefaults.standard.string(forKey: "previewAccount") ?? "tour-maybank") }
        case "backup": BackupWelcomeView {}
        case "protect": NavigationStack { LedgerProtectionView() }
        case "recovery": LedgerRecoveryView(failure: "The data couldn’t be read because it isn’t in the correct format.")
        case "challenges": NavigationStack { ChallengesView() }
        case "inbox": NavigationStack { TNGInboxView() }
        case "incoming": NavigationStack { TNGIncomingView(id: "more-n2") }
        case "incomingrepay": NavigationStack { TNGIncomingView(id: "tour-n1", initialPurpose: "repayment") }
        case "notice": NavigationStack { FinancialNoticeReviewView(id: "more-n1") }
        case "noticeincome": NavigationStack { FinancialNoticeReviewView(id: "more-n2", initialPurpose: "income") }
        case "noticerefund": NavigationStack { FinancialNoticeReviewView(id: "more-n4", initialPurpose: "refund") }
        case "noticetwice": NavigationStack { FinancialNoticeReviewView(id: "more-n5") }
        case "noticeloan": NavigationStack { FinancialNoticeReviewView(id: "more-n1", initialPurpose: "loan") }
        case "rates": NavigationStack { RatesView() }
        case "backupdetails": BackupDetailsView()
        case "recorded": NavigationStack { TNGNoticeView(id: "more-n3") }
        case "allocate": NavigationStack { ReceiptAllocationView(noticeID: "more-n2") }
        case "netsettle": NavigationStack { NoticeNetSettlementView(noticeID: "more-n2", friend: "chong wei") }
        case "addaccount": Color(uiColor: .systemGroupedBackground).sheet(isPresented: .constant(true)) { BankAccountEditor() }
        case "editaccount": BankAccountEditor(original: model.ledger.bankAccounts.first)
        case "split": Color(uiColor: .systemGroupedBackground).sheet(isPresented: .constant(true)) { ExpenseEditor(original: nil, initialDraft: Expense(merchant: "Haidilao", cents: 15_600, date: Date(), category: "餐饮", shares: [Share(name: "Amy", cents: 5_200), Share(name: "Ben", cents: 4_000)]), startWithSplit: true) }
        case "splitnew": Color(uiColor: .systemGroupedBackground).sheet(isPresented: .constant(true)) { ExpenseEditor(original: nil, startWithSplit: true) }
        case "shopping": NavigationStack { ShoppingListView() }
        case "transfer": Color(uiColor: .systemGroupedBackground).sheet(isPresented: .constant(true)) { BankTransferEditor() }
        case "transferedit": Color(uiColor: .systemGroupedBackground).sheet(isPresented: .constant(true)) { BankTransferEditor(original: model.ledger.bankTransfers.first) }
        case "transferentry": Color(uiColor: .systemGroupedBackground).sheet(isPresented: .constant(true)) { NavigationStack { BankTransferForm(entryType: .constant("ownTransfer")) } }
        case "travel", "trips": NavigationStack { TravelBooksView() }
        case "trip": NavigationStack { TravelBookDetail(id: "more-t1") }
        case "tripahead": NavigationStack { TravelBookDetail(id: "more-t2") }
        case "tripempty": NavigationStack { TravelBookDetail(id: "more-t4") }
        case "tripentry": Color(uiColor: .systemGroupedBackground).sheet(isPresented: .constant(true)) { ExpenseEditor(original: nil) }
        case "tripnew": Color(uiColor: .systemGroupedBackground).sheet(isPresented: .constant(true)) { TravelBookEditor(original: nil) }
        case "tripedit": Color(uiColor: .systemGroupedBackground).sheet(isPresented: .constant(true)) { TravelBookEditor(original: PreviewSample.trip) }
        case "trippick": Color(uiColor: .systemGroupedBackground).sheet(isPresented: .constant(true)) { TravelEntrySelection(tripID: "more-t1") }
        case "goalnew": Color(uiColor: .systemGroupedBackground).sheet(isPresented: .constant(true)) { SavingsGoalEditor() }
        case "widgets": WidgetGallery()
        case "taps": TapLab()
        case "moods": MoodWall()
        case "moonwidgets": MoonWidgetWall()
        case "jarwidgets": JarWidgetWall()
        case "jarwidgets2": JarWidgetWall(second: true)
        case "jarwidgets3": JarWidgetWall(third: true)
        case "moonwidgets2": MoonWidgetWall(second: true)
        case "moodsizes": MoodSizes()
        case "path": NavigationStack { StarPathView() }
        case "moments": NavigationStack { StarPathView() }.sheet(isPresented: .constant(true)) { StarMomentsView(days: PreviewStars.run(UserDefaults.standard.integer(forKey: "previewRun")), today: DayNumber.of(Date())) }
        case "milestone": MilestoneView(days: max(7, UserDefaults.standard.integer(forKey: "previewDays"))) {}.ignoresSafeArea()
        case "stars": StarWall()
        case "daycard": DayCardStage()
        case "reading": NavigationStack { ReadingStage() }
        case "working": NavigationStack { WaitingStage() }
        case "empty": EmptyWall()
        case "welcome": CloudWelcomeView()
        case "goal": NavigationStack { SavingsGoalDetail(id: model.ledger.savingsGoals.first?.id ?? "") }
        case "cheer": CheerStage()
        case "story", "scene": StoryPreview()
        case "poster": PosterPreview()
        case "guide": Color(uiColor: .systemGroupedBackground).sheet(isPresented: .constant(true)) { UsageGuideView().yuejiSheetSurface() }
        case "guidetopic": NavigationStack { GuideTopicPage(topic: GuideTopic.named(UserDefaults.standard.string(forKey: "previewTopic") ?? "expense") ?? GuideTopic.shortcut(.applePay), step: UserDefaults.standard.integer(forKey: "previewStep")) }
        case "guidewall": GuideWall(page: UserDefaults.standard.integer(forKey: "previewStep"))
        case "paysplit": Color(uiColor: .systemGroupedBackground).sheet(isPresented: .constant(true)) { ExpenseEditor(original: model.ledger.expenses.first { $0.id == "more-7" }, startWithSplit: true) }
        case "scanned": NavigationStack { ReceiptScanView(guideSection: 3) }
        case "settleentry": Color(uiColor: .systemGroupedBackground).sheet(isPresented: .constant(true)) { NavigationStack { ManualSettlementEntryView(entryType: .constant("settlement"), initialDate: Date()) } }
        case "received": Color(uiColor: .systemGroupedBackground).sheet(isPresented: .constant(true)) { NavigationStack { ManualReceiptEntryView(entryType: .constant("repayment"), initialDate: Date()) } }
        case "receivedincome": Color(uiColor: .systemGroupedBackground).sheet(isPresented: .constant(true)) { NavigationStack { ManualReceiptEntryView(entryType: .constant("income"), initialDate: Date()) } }
        case "receivedallowance": Color(uiColor: .systemGroupedBackground).sheet(isPresented: .constant(true)) { NavigationStack { ManualReceiptEntryView(entryType: .constant("allowance"), initialDate: Date()) } }
        case "returnmoney": NavigationStack { RefundFriendPaymentView() }
        case "billnew": Color(uiColor: .systemGroupedBackground).sheet(isPresented: .constant(true)) { RecurringEditor(original: nil) }
        case "noticefriend": NavigationStack { NoticeSettlementFriendView(noticeID: "more-n2") }
        case "flab": EffLab()
        case "entrynew": Color(uiColor: .systemGroupedBackground).sheet(isPresented: .constant(true)) { ExpenseEditor(original: nil) }
        case "about": SettingsView(guideDestination: "about")
        case "looks": SettingsView(guideDestination: "appearance")
        case "backups": SettingsView(guideDestination: "backup")
        case "duplicates", "duplicatesfull": NavigationStack { DuplicateReviewView() }
        case "screenshots": NavigationStack { TransactionScreenshotBatchView() }
        case "automation": NavigationStack { AutomationSetupView() }
        case "parking": ParkingStage()
        case "parked": ParkingStage(parked: true)
        case "parkdetail": ParkingStage(parked: true, detail: true)
        case "invest": NavigationStack { InvestmentWatchView() }
        case "stock": NavigationStack { StockChartView(stock: PreviewStocks.one) }
        case "stockpage": NavigationStack { StockResearchView(stock: PreviewStocks.one) }
        case "stockstart": NavigationStack { BeginnerInvestmentView() }
        case "stockcompare": NavigationStack { StockComparisonPicker() }
        case "stockhistory": NavigationStack { ResearchHistoryView() }
        case "stockcover": NavigationStack { InvestmentCoverageView() }
        case "stockscan": NavigationStack { LocalMarketScanView() }
        case "stockchat": NavigationStack { StockChatView() }
        case "prices": NavigationStack { PriceTrackerView() }
        case "guides": NavigationStack { UsageGuideView() }
        case "billpage": NavigationStack { RecurringDetailView(ruleID: model.ledger.recurring.first?.id ?? "") }
        case "claimpage": NavigationStack { ReimbursementDetailView(expenseID: "more-c1") }
        case "claimlist": NavigationStack { ReimbursementsView() }
        case "incomepage": NavigationStack { IncomeDetailView(id: "more-pay") }
        case "taxsum": TaxStage()
        case "pricescan": Color(uiColor: .systemGroupedBackground).sheet(isPresented: .constant(true)) { PriceScanView() }
        case "priceitem": if let item = PriceItemsCache.all(model).first { NavigationStack { PriceItemView(item: item) } }
        case "budgetsaved": NavigationStack { BudgetSavingsView(initialMonth: Date(), hidden: false) }
        case "export": NavigationStack { CSVExportView() }
        case "x_report1", "x_report2", "x_tax1", "x_tax2", "x_tax3", "x_tax4": PreviewPaper(screen: PreviewDriver.screen)
        case "x_parkcards": PreviewParkingCards()
        case "x_activity": PreviewActivity()
        case "x_airesult": NavigationStack { PreviewResearchResult() }
        case "x_aicompare": NavigationStack { PreviewResearchComparison() }
        case "x_earlier", "x_topups", "x_catpage", "x_ownership", "x_friendsum", "x_fuelcalc", "x_shops", "x_friendstatement", "x_storyentries", "x_applepay", "x_tng", "x_language", "x_market", "x_planpick", "x_reliefcat", "x_reliefpick": PreviewRestScreens0(screen: PreviewDriver.screen)
        case "x_chargewatch", "x_vehiclelist", "x_pricehidden", "x_pricechecks", "x_pricecheck", "x_hiddensubs", "x_claimmatch", "x_claimpick", "x_txshot", "x_credituse", "x_settlelink", "x_noticefriends", "x_pricealerts", "x_openprices", "x_barcode", "x_starday": PreviewRestScreens1(screen: PreviewDriver.screen)
        case "x_filtereditem", "x_ignored", "x_tripmap", "x_correct", "x_gplace", "x_place", "x_items", "x_restore", "x_category", "x_filter", "x_batch", "x_payqr", "x_paydetails", "x_allocateincome", "x_stockimport", "x_langpack": PreviewRestScreens2(screen: PreviewDriver.screen)
        case "x_marketlink", "x_networthitem", "x_networthedit", "x_reliefclaim", "x_warranty", "x_debtterms", "x_vehicle", "x_vehiclenew", "x_photo", "x_nextpayment", "x_receiptcompare", "x_claimeditor", "x_claimreceipt": PreviewRestScreens3(screen: PreviewDriver.screen)
        case "cloud": NavigationStack { CloudAccountView() }
        case "sky": NavigationStack { SkyPageView() }
        case "shortcuts": NavigationStack { HomeShortcutsView(place: 1) }
        case "cloudpassword": NavigationStack { AccountSecurityView() }
        case "cloudregister": NavigationStack { CloudRegistrationView() }
        case "recent": NotificationDestinationView(target: NotificationDestination(recordID: "all", kind: "summary", action: "view"))
        case "filtered": NavigationStack { FilteredNotificationsView() }
        case "credits": NavigationStack { ReceiptCreditList() }
        case "autostatus": NavigationStack { AutomationStatusView() }
        case "tngsetup": NavigationStack { TNGSetupView() }
        case "statement": NavigationStack { StatementImportView(accountID: "tour-maybank") }
        case "refunds": NavigationStack { RefundsView(expenseID: "tour-e8") }
        case "settled": NavigationStack { SettlementDetailView(id: model.ledger.settlements.first?.id ?? "") }
        case "months": Color(uiColor: .systemGroupedBackground).sheet(isPresented: .constant(true)) { MonthSheet(shown: Date(), latest: nil, spending: true) { _ in } }
        default: Text(name)
        }
    }
}
#endif

/// Why a line that starts with an f loses part of it: the same words in a page row, in a card's row and outside a list.
private struct EffLab: View {
    private let words: String = "Pick one and follow the pictures. Each takes a few taps. For friends, food and fuel, find a few of the first four."
    private let widths: [CGFloat] = [210, 250, 290, 330, 366]
    var body: some View {
        List {
            ForEach(widths, id: \.self) { width in
                Section {
                    Text(words).font(.subheadline).fixedSize(horizontal: false, vertical: true).frame(width: width, alignment: .leading).pageRow(top: 2, bottom: 2)
                }
            }
            Section {
                Text(words).font(.subheadline).frame(width: 290, alignment: .leading)
                Text(words).font(.subheadline).frame(width: 250, alignment: .leading)
            }
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Text(words).font(.subheadline).frame(width: 290, alignment: .leading)
                    Text(words).font(.subheadline).frame(width: 250, alignment: .leading)
                }
                .padding(.leading, 6).pageRow(top: 2, bottom: 2)
            }
        }
        .listSectionSpacing(4)
    }
}

/// The Home Screen and Lock Screen sizes on an iPhone 17 (364 pt wide) and an iPhone SE (321 pt wide).
private struct WidgetGallery: View {
    private func made(_ spent: Int, today: Int, budget: Int = 150_000, hidden: Bool = false) -> BudgetSnapshot {
        BudgetSnapshot(month: BudgetSnapshot.monthKey(Date()), day: Calendar.app.startOfDay(for: Date()), budget: budget, spent: spent, todaySpent: today,
                       language: AppLanguage.code, hidden: hidden, updatedAt: Date())
    }
    private func shown(_ snapshot: BudgetSnapshot?, _ size: WidgetFamily, _ width: CGFloat, _ height: CGFloat, linked: Bool = true) -> some View {
        BudgetWidgetView(entry: BudgetEntry(date: Date(), snapshot: snapshot, linked: linked), size: size)
            .padding(16).frame(width: width, height: height)
            .background(Color(uiColor: .systemBackground), in: RoundedRectangle(cornerRadius: 26, style: .continuous))
    }
    private func lock(_ snapshot: BudgetSnapshot?, _ size: WidgetFamily, _ width: CGFloat) -> some View {
        BudgetWidgetView(entry: BudgetEntry(date: Date(), snapshot: snapshot), size: size).frame(width: width, height: 76)
    }
    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                shown(made(121_450, today: 2_140), .systemMedium, 364, 170)
                HStack(spacing: 24) {
                    shown(made(121_450, today: 2_140), .systemSmall, 170, 170)
                    shown(made(162_000, today: 9_800), .systemSmall, 170, 170)
                }
                shown(made(162_000, today: 1_239_800), .systemMedium, 321, 148)
                HStack(spacing: 24) {
                    shown(made(12_145, today: 2_140, budget: 0), .systemSmall, 148, 148)
                    shown(nil, .systemSmall, 148, 148, linked: false)
                }
                shown(made(121_450, today: 2_140, hidden: true), .systemMedium, 364, 170)
                HStack(spacing: 20) {
                    lock(made(121_450, today: 2_140), .accessoryCircular, 76)
                    lock(made(121_450, today: 2_140), .accessoryRectangular, 172)
                }
            }
            .frame(maxWidth: .infinity).padding(.vertical, 12)
        }
        .background(LinearGradient(colors: [Color.indigo.opacity(0.35), Color.teal.opacity(0.35)], startPoint: .top, endPoint: .bottom).ignoresSafeArea())
    }
}

import AppIntents
import SwiftUI
import WidgetKit

/// Opens a new expense in the app; handled by the app's root view.
let quickAddURL = URL(string: "yueji://add")!
private let budgetBlue = Color.blue

/// The app's own three languages; any other falls back to English. Before the app has written anything the phone's
/// language decides.
private func label(_ zh: String, _ en: String, _ ms: String, _ language: String) -> String {
    language == "zh" ? zh : language == "ms" ? ms : en
}
private var deviceLanguage: String {
    let code = Locale.preferredLanguages.first.map { String($0.prefix(2)) } ?? "en"
    return ["zh", "ms"].contains(code) ? code : "en"
}
private func ringgit(_ cents: Int) -> String {
    let formatter = NumberFormatter()
    formatter.numberStyle = .decimal
    formatter.minimumFractionDigits = 2
    formatter.maximumFractionDigits = 2
    let units: Double = Double(abs(cents)) / 100
    let value: String = formatter.string(from: NSNumber(value: units)) ?? String(abs(cents) / 100)
    let sign: String = cents < 0 ? "−" : ""
    return "\(sign)RM \(value)"
}

/// What the medium widget's tiles open: the same four things as a long press on the app's icon (`IconShortcut`).
private struct QuickLink: Identifiable {
    /// The link's host: yueji://add
    let id: String
    let symbol: String
    let tint: Color
    let title: String
    var url: URL { URL(string: "yueji://" + id) ?? quickAddURL }
    static func all(_ language: String) -> [QuickLink] {
        [QuickLink(id: "add", symbol: "plus", tint: budgetBlue, title: label("记一笔", "Add", "Tambah", language)),
         QuickLink(id: "scan", symbol: "doc.viewfinder", tint: .teal, title: label("扫收据", "Scan", "Imbas", language)),
         QuickLink(id: "income", symbol: "arrow.down.left", tint: .green, title: label("记收入", "Income", "Pendapatan", language)),
         QuickLink(id: "transfer", symbol: "arrow.left.arrow.right", tint: .indigo, title: label("转账", "Transfer", "Pindah", language))]
    }
}

extension BudgetSnapshot {
    private static var sampleStars: StarSnapshot {
        let today: Int = DayNumber.of(Date())
        return StarSnapshot(today: today, run: 12, days: Array((today - 11)...today))
    }
    static var sample: BudgetSnapshot {
        BudgetSnapshot(month: monthKey(Date()), day: Calendar.app.startOfDay(for: Date()), budget: 150_000, spent: 62_000,
                       todaySpent: 1_850, language: deviceLanguage, hidden: false, updatedAt: Date(), stars: sampleStars, goals: sampleGoals)
    }
    private static var sampleGoals: [JarSnapshot] {
        [JarSnapshot(id: "sample-1", name: label("日本旅行", "Japan trip", "Percutian Jepun", deviceLanguage), saved: 372_000, target: 600_000),
         JarSnapshot(id: "sample-2", name: label("新电脑", "Laptop", "Komputer riba", deviceLanguage), saved: 105_000, target: 350_000),
         JarSnapshot(id: "sample-3", name: label("应急基金", "Emergency fund", "Dana kecemasan", deviceLanguage), saved: 500_000, target: 500_000)]
    }
}

struct BudgetEntry: TimelineEntry {
    let date: Date
    let snapshot: BudgetSnapshot?
    /// Whether a shared App Group folder opens at all; without one the app can never pass its totals.
    var linked = true
}

struct BudgetProvider: TimelineProvider {
    func placeholder(in context: Context) -> BudgetEntry { BudgetEntry(date: Date(), snapshot: .sample) }
    func getSnapshot(in context: Context, completion: @escaping (BudgetEntry) -> Void) {
        let saved = SharedStore.read()
        let linked: Bool = SharedStore.folder != nil
        completion(BudgetEntry(date: Date(), snapshot: context.isPreview ? (saved ?? .sample) : saved, linked: linked || context.isPreview))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<BudgetEntry>) -> Void) {
        let now = Date()
        let snapshot = SharedStore.read()
        let linked: Bool = SharedStore.folder != nil
        let calendar = Calendar.app
        var entries = [BudgetEntry(date: now, snapshot: snapshot, linked: linked)]
        // Today's share changes at midnight even when nothing new is recorded; the app reloads on every change.
        var day = calendar.startOfDay(for: now)
        for _ in 0..<3 {
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            entries.append(BudgetEntry(date: next, snapshot: snapshot, linked: linked))
            day = next
        }
        completion(Timeline(entries: entries, policy: .atEnd))
    }
}

struct BudgetWidgetView: View {
    @Environment(\.widgetFamily) private var placed
    let entry: BudgetEntry
    /// Set only to look at a size outside the Home Screen.
    var size: WidgetFamily?
    init(entry: BudgetEntry, size: WidgetFamily? = nil) { self.entry = entry; self.size = size }
    private var family: WidgetFamily { size ?? placed }
    private var snapshot: BudgetSnapshot? { entry.snapshot }
    private var language: String { snapshot?.language ?? deviceLanguage }
    private var current: Bool { snapshot?.isCurrent(at: entry.date) ?? false }
    private var today: Int? { snapshot?.todayLeft(at: entry.date) }
    private var month: Int? { snapshot?.monthLeft(at: entry.date) }
    private var spentToday: Int { snapshot?.spentToday(at: entry.date) ?? 0 }
    private func amount(_ cents: Int) -> String { snapshot?.hidden == true ? "RM ••••" : ringgit(cents) }

    var body: some View {
        switch family {
        case .accessoryInline: inline
        case .accessoryCircular: circular
        case .accessoryRectangular: rectangular
        case .systemMedium: medium
        default: small
        }
    }

    private var headline: String {
        today == nil ? label("今天已花", "Spent today", "Belanja hari ini", language) : label("今天还可花", "Left today", "Baki hari ini", language)
    }
    private var headlineAmount: Int { today ?? spentToday }
    private var stale: String {
        guard entry.linked else {
            return label("请用 AltStore 重新安装月记以连接小组件", "Reinstall YueJi with AltStore to link the widget", "Pasang semula YueJi dengan AltStore untuk menyambung widget", language)
        }
        return label("打开月记更新", "Open YueJi to update", "Buka YueJi untuk kemas kini", language)
    }
    /// What the month still has, and for how many days.
    private var monthParts: [String] {
        guard let month else { return [] }
        let days: Int = BudgetSnapshot.daysLeft(at: entry.date)
        let prefix: String = label("本月剩 ", "Month left ", "Baki bulan ", language)
        let remaining: String = label("\(days) 天", days == 1 ? "1 day" : "\(days) days", "\(days) hari", language)
        return [prefix + amount(month), remaining]
    }
    private var monthLine: String? { monthParts.isEmpty ? nil : monthParts.joined(separator: " · ") }
    /// One line, or two without a dot left hanging at the end of the first.
    @ViewBuilder private var monthText: some View {
        if let monthLine {
            ViewThatFits(in: .horizontal) {
                Text(monthLine).lineLimit(1)
                Text(monthParts.joined(separator: "\n")).lineLimit(2)
            }
            .font(.caption2).foregroundStyle(.secondary).minimumScaleFactor(0.8).privacySensitive()
            .accessibilityElement(children: .ignore).accessibilityLabel(monthLine)
        }
    }

    /// The amount as the app writes it: a small RM, large ringgit, small sen.
    private func figure(_ cents: Int, size: CGFloat) -> Text {
        let below: Bool = cents < 0 && today != nil
        let words: String = ringgit(cents)
        guard snapshot?.hidden != true, let unitEnd = words.range(of: "RM ")?.upperBound else {
            return Text(amount(cents)).font(.system(size: size * 0.8, weight: .bold))
        }
        let unit: Text = Text(String(words[..<unitEnd])).font(.system(size: size * 0.5, weight: .medium)).foregroundColor(below ? .red : .secondary)
        let whole: Text = Text(String(words[unitEnd...].dropLast(3))).font(.system(size: size, weight: .bold))
        let sen: Text = Text(String(words.suffix(3))).font(.system(size: size * 0.56, weight: .semibold))
        return unit + whole + sen
    }
    private func headlineFigure(size: CGFloat) -> some View {
        figure(headlineAmount, size: size).monospacedDigit().minimumScaleFactor(0.5).lineLimit(1)
            .foregroundStyle(headlineAmount < 0 && today != nil ? Color.red : Color.primary)
            .accessibilityLabel(amount(headlineAmount)).privacySensitive()
    }
    /// How much of the month's budget is used.
    @ViewBuilder private var meter: some View {
        if let snapshot, snapshot.budget > 0 {
            let tint: Color = snapshot.used > 1 ? .red : budgetBlue
            GeometryReader { space in
                Capsule().fill(tint).frame(width: max(6, space.size.width * min(snapshot.used, 1))).widgetAccentable()
            }
            .frame(height: 6).background(tint.opacity(0.18), in: Capsule())
            .accessibilityHidden(true)
        }
    }

    private var small: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(headline).font(.caption.weight(.medium)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 4)
                Image(systemName: "plus").font(.footnote.weight(.bold)).foregroundStyle(budgetBlue)
                    .frame(width: 28, height: 28).background(budgetBlue.opacity(0.14), in: Circle())
                    .widgetAccentable().accessibilityLabel(label("记一笔", "Add expense", "Tambah belanja", language))
            }
            if current {
                headlineFigure(size: 28)
                Spacer(minLength: 0)
                meter
                monthText
            } else {
                Spacer(minLength: 0)
                Text(stale).font(.footnote).foregroundStyle(.secondary)
            }
        }
        // A small widget has one tap target: it opens a new expense, as the plus says.
        .widgetURL(quickAddURL)
        .containerBackground(.background, for: .widget)
    }

    /// What is left on one side, the four things the app is opened for most on the other.
    private var medium: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text(headline).font(.caption.weight(.medium)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                if current {
                    headlineFigure(size: 30)
                    if today != nil {
                        Text(label("今天已花 ", "Spent today ", "Belanja hari ini ", language) + amount(spentToday))
                            .font(.caption2).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8).privacySensitive()
                    }
                    Spacer(minLength: 0)
                    meter
                    monthText.padding(.top, 2)
                } else {
                    Spacer(minLength: 0)
                    Text(stale).font(.footnote).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            quickLinks
        }
        .containerBackground(.background, for: .widget)
    }
    private var quickLinks: some View {
        let links: [QuickLink] = QuickLink.all(language)
        return VStack(spacing: 8) {
            HStack(spacing: 8) { ForEach(links.prefix(2)) { tile($0) } }
            HStack(spacing: 8) { ForEach(links.suffix(2)) { tile($0) } }
        }
        .frame(width: 144)
    }
    private func tile(_ link: QuickLink) -> some View {
        Link(destination: link.url) {
            VStack(spacing: 4) {
                Image(systemName: link.symbol).font(.system(size: 17, weight: .semibold)).foregroundStyle(link.tint)
                    .frame(height: 20).widgetAccentable()
                Text(link.title).font(.caption2.weight(.medium)).foregroundStyle(Color.primary).lineLimit(1).minimumScaleFactor(0.7)
            }
            .padding(.horizontal, 4)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(link.tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }

    private var circular: some View {
        Group {
            if current, let snapshot, snapshot.budget > 0 {
                Gauge(value: min(snapshot.used, 1)) {
                    Image(systemName: "creditcard")
                } currentValueLabel: {
                    Text("\(Int((snapshot.used * 100).rounded()))%").monospacedDigit()
                }
                .gaugeStyle(.accessoryCircularCapacity)
            } else {
                ZStack {
                    AccessoryWidgetBackground()
                    Image(systemName: "plus").font(.title2.weight(.semibold))
                }
            }
        }
        .widgetURL(quickAddURL)
        .containerBackground(Color.clear, for: .widget)
    }

    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(headline).font(.caption2).foregroundStyle(.secondary)
            if current {
                Text(amount(headlineAmount)).font(.headline).monospacedDigit().lineLimit(1).privacySensitive()
                if let monthLine { Text(monthLine).font(.caption2).lineLimit(1).privacySensitive() }
            } else {
                Text(stale).font(.caption)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .widgetURL(quickAddURL)
        .containerBackground(Color.clear, for: .widget)
    }

    private var inline: some View {
        Group {
            if current {
                Text(headline + " " + amount(headlineAmount)).privacySensitive()
            } else {
                Text(stale)
            }
        }
        .containerBackground(Color.clear, for: .widget)
    }
}

struct BudgetWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "YueJiBudget", provider: BudgetProvider()) { entry in
            BudgetWidgetView(entry: entry)
        }
        .configurationDisplayName(label("今日预算", "Today's budget", "Bajet hari ini", SharedStore.read()?.language ?? deviceLanguage))
        .description(label("今天还可花多少、本月预算剩多少。中号可一键记账、扫收据、记收入和转账。", "What's left to spend today and this month. The medium size adds, scans, records income and transfers in one tap.",
                           "Baki untuk dibelanjakan hari ini dan bulan ini. Saiz sederhana menambah, mengimbas, merekod pendapatan dan pindahan dengan satu ketikan.", SharedStore.read()?.language ?? deviceLanguage))
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

/// Control Center, Lock Screen and Action button: one tap opens a new expense.
@available(iOS 18.0, *)
struct QuickAddControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "YueJiQuickAdd") {
            ControlWidgetButton(action: OpenURLIntent(quickAddURL)) {
                Label(label("记一笔", "Add expense", "Tambah belanja", SharedStore.read()?.language ?? deviceLanguage), systemImage: "plus.circle.fill")
            }
        }
        .displayName(LocalizedStringResource(stringLiteral: label("月记 · 记一笔", "YueJi · Add expense", "YueJi · Tambah belanja", deviceLanguage)))
    }
}

/// The app's own moon on the Home Screen, under a sky that follows the hour: awake by day, wondering in the evening
/// whether there is something to write down, proud once there is, asleep at night. Beside it the days in a row.

/// Brings the Overview forward, where the same moon is.
private let moonURL = URL(string: "yueji://moon")!
/// Answers the day's question: nothing was spent. The app marks the day and lets its star land.
private let quietURL = URL(string: "yueji://quiet")!

struct MoonProvider: TimelineProvider {
    /// When the sky or the moon's face changes.
    private static let hours: [Int] = [0, 5, 8, 11, 17, 20, 23]
    func placeholder(in context: Context) -> BudgetEntry { BudgetEntry(date: Date(), snapshot: .sample) }
    func getSnapshot(in context: Context, completion: @escaping (BudgetEntry) -> Void) {
        let saved = SharedStore.read()
        completion(BudgetEntry(date: Date(), snapshot: context.isPreview ? (saved?.stars == nil ? .sample : saved) : saved))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<BudgetEntry>) -> Void) {
        let now = Date()
        let snapshot = SharedStore.read()
        let entries: [BudgetEntry] = ([now] + Self.changes(after: now)).map { BudgetEntry(date: $0, snapshot: snapshot) }
        completion(Timeline(entries: entries, policy: .atEnd))
    }
    /// The next times the sky or the moon's face changes, for three days.
    static func changes(after now: Date) -> [Date] {
        let calendar = Calendar.app
        let today: Date = calendar.startOfDay(for: now)
        var times: [Date] = []
        for day in 0..<3 {
            guard let morning = calendar.date(byAdding: .day, value: day, to: today) else { continue }
            for hour in hours {
                guard let moment = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: morning), moment > now else { continue }
                times.append(moment)
            }
        }
        return times
    }
}

// MARK: - The moon, standing still

/// Also on the rim of the jar's widget.
struct StillMoon: View {
    let mood: MoonMood
    /// The width of its box, as `MoonFriend` counts it.
    let size: CGFloat
    var glows = true
    var body: some View {
        let k: CGFloat = size / 832
        let gold = Color(red: 1, green: 222 / 255, blue: 130 / 255)
        ZStack(alignment: .topLeading) {
            if glows {
                Circle()
                    .fill(RadialGradient(colors: [gold.opacity(0.5), gold.opacity(0.42), gold.opacity(0)], center: .center, startRadius: 0, endRadius: size * 0.6))
                    .frame(width: size * 1.2, height: size * 1.2)
                    .offset(x: -size * 0.1, y: -size * 0.09)
            }
            ZStack {
                // It holds nobody's figures: it may show while the widget is still loading.
                Image("MoonFriend/medium").resizable().interpolation(.high).unredacted()
                MoonFace(pose: .of(mood), scale: MoonFace.scale(for: size))
            }
            .frame(width: 732 * k, height: 730 * k)
            .rotationEffect(.degrees(MoonPose.of(mood).tilt), anchor: UnitPoint(x: 0.5, y: 420 / 730))
            .offset(x: 50 * k, y: 70 * k)
            GoldStar().frame(width: 156 * k, height: 176 * k).position(x: 565 * k, y: 284 * k)
        }
        .frame(width: size, height: size * 830 / 832, alignment: .topLeading)
        .accessibilityHidden(true)
    }
}

// MARK: - The widget

struct MoonWidgetView: View {
    @Environment(\.widgetFamily) private var placed
    @Environment(\.widgetRenderingMode) private var rendering
    @Environment(\.colorScheme) private var scheme
    /// Off in StandBy and on a tinted or clear Home Screen, where iOS takes the sky away.
    @Environment(\.showsWidgetContainerBackground) private var onSky
    let entry: BudgetEntry
    /// Set only to look at a size outside the Home Screen.
    var size: WidgetFamily?
    init(entry: BudgetEntry, size: WidgetFamily? = nil) { self.entry = entry; self.size = size }
    private var family: WidgetFamily { size ?? placed }
    private var moment: MoonMoment { MoonMoment(snapshot: entry.snapshot, date: entry.date) }
    private var coloured: Bool { rendering == .fullColor }
    private var ink: Color { coloured && onSky ? MoonSky.ink(hour: moment.hour, dark: scheme == .dark) : .white }

    var body: some View {
        page
            // A widget can't grow with its words.
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }
    @ViewBuilder private var page: some View {
        switch family {
        case .accessoryInline: inline
        case .accessoryCircular: circular
        case .accessoryRectangular: rectangular
        case .systemMedium: medium
        default: small
        }
    }
    /// The sky behind a size, without stars where its words stand.
    static func sky(_ family: WidgetFamily, hour: Int, dark: Bool) -> MoonSky {
        let words: [CGRect] = family == .systemMedium
            ? [CGRect(x: 0.36, y: 0.06, width: 0.64, height: 0.48), CGRect(x: 0.36, y: 0.6, width: 0.64, height: 0.33)]
            : [CGRect(x: 0, y: 0, width: 0.82, height: 0.34)]
        return MoonSky(hour: hour, dark: dark, words: words)
    }

    // MARK: On the Home Screen

    private var small: some View {
        ZStack(alignment: .topLeading) {
            GeometryReader { space in
                moon(space.size.height * 0.86)
                    .frame(width: space.size.width, height: space.size.height, alignment: .bottomTrailing)
                    .offset(x: 6, y: 8)
            }
            count(30, small: true)
        }
        .padding(14)
        .foregroundStyle(ink)
        // A small widget has one tap target.
        .widgetURL(moonURL)
        .containerBackground(for: .widget) { Self.sky(.systemSmall, hour: moment.hour, dark: scheme == .dark) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(moment.title + ". " + moment.words)
    }

    private var medium: some View {
        HStack(spacing: 12) {
            GeometryReader { space in
                moon(min(space.size.width, space.size.height * 1.02))
                    .frame(width: space.size.width, height: space.size.height)
            }
            .frame(maxWidth: 124)
            VStack(alignment: .leading, spacing: 3) {
                count(28, small: false)
                // On one line, a little smaller if it must be: broken in two it left a word or two on the second.
                Text(moment.words).font(.footnote.weight(.medium)).opacity(0.86)
                    .lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength: 4)
                if moment.asks { answers } else if let week = moment.week { stars(week) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.leading, 12).padding(.trailing, 16).padding(.vertical, 15)
        .foregroundStyle(ink)
        .widgetURL(moonURL)
        .containerBackground(for: .widget) { Self.sky(.systemMedium, hour: moment.hour, dark: scheme == .dark) }
    }

    /// The moon in its own colours, also on a tinted or a clear Home Screen, where everything drawn turns white.
    @ViewBuilder private func moon(_ size: CGFloat) -> some View {
        if #available(iOS 18.0, *), !coloured, let picture = Self.picture(mood: moment.mood, size: size) {
            picture.resizable().widgetAccentedRenderingMode(.fullColor)
                .frame(width: size, height: size * 830 / 832)
                .accessibilityHidden(true)
        } else {
            StillMoon(mood: moment.mood, size: size)
        }
    }
    @MainActor private static func picture(mood: MoonMood, size: CGFloat) -> Image? {
        guard size > 4 else { return nil }
        let renderer = ImageRenderer(content: StillMoon(mood: mood, size: size, glows: false))
        renderer.scale = 3
        return renderer.uiImage.map { Image(uiImage: $0) }
    }

    /// The day's star, lit or waiting, with the days in a row. The small size has room for one word: a second line would
    /// run into the moon.
    @ViewBuilder private func count(_ size: CGFloat, small: Bool) -> some View {
        if let run = moment.run, run > 0 {
            HStack(alignment: .center, spacing: 6) {
                mark(moment.written ? .written : .open, width: size * 0.66)
                Text(String(run)).font(.system(size: size, weight: .bold)).monospacedDigit()
                    .contentTransition(.numericText(value: Double(run)))
                    .lineLimit(1).minimumScaleFactor(0.6)
                Text(small ? moment.unit : moment.inARow).font(.subheadline.weight(.semibold))
                    .lineLimit(1).minimumScaleFactor(0.7).padding(.top, 2)
            }
        } else {
            Text(moment.title).font(small ? .subheadline.weight(.bold) : .headline)
                .lineLimit(small ? 3 : 1).minimumScaleFactor(0.7)
                .frame(maxWidth: small ? 92 : .infinity, alignment: .leading)
        }
    }

    /// The two answers to the day's question; both open the app.
    private var answers: some View {
        HStack(spacing: 7) {
            Link(destination: quickAddURL) {
                pill { Image(systemName: "plus").font(.caption.weight(.bold)); Text(moment.addIt) }
                    .background(ink.opacity(0.14), in: Capsule())
            }
            Link(destination: quietURL) {
                pill { Text(moment.nothingToday) }
                    .foregroundStyle(coloured ? Color(red: 74 / 255, green: 46 / 255, blue: 0) : ink)
                    .background { if coloured { Capsule().fill(StarGold.fill) } else { Capsule().fill(ink.opacity(0.24)) } }
            }
        }
    }
    private func pill<Words: View>(@ViewBuilder _ words: () -> Words) -> some View {
        HStack(spacing: 4) { words() }
            .font(.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: 34)
    }

    private func stars(_ week: [DayStar]) -> some View {
        let letters: [String] = moment.letters
        let place: Int = moment.place
        return HStack(spacing: 0) {
            ForEach(0..<7, id: \.self) { index in
                VStack(spacing: 3) {
                    Text(letters[index]).font(.system(size: 10, weight: .semibold)).opacity(index == place ? 1 : 0.62)
                    mark(week[index], width: 19)
                        .background(alignment: .center) {
                            // The thread to the next day, when both are written down.
                            if index < 6, week[index].earned, week[index + 1].earned {
                                GeometryReader { space in
                                    Capsule().fill(StarGold.deep.opacity(0.75)).frame(width: 26, height: 2.4)
                                        .offset(x: space.size.width / 2, y: space.size.height / 2 - 1.2)
                                }
                            }
                        }
                }
                .frame(maxWidth: .infinity)
            }
        }
        .accessibilityHidden(true)
    }
    @ViewBuilder private func mark(_ state: DayStar, width: CGFloat) -> some View {
        Group {
            if state.earned {
                GoldStar()
            } else if state == .open {
                StarShape().fill(StarGold.pale.opacity(0.35)).overlay { StarShape().stroke(StarGold.edge, lineWidth: max(1.2, width * 0.07)) }
            } else {
                StarShape().fill(ink.opacity(0.18))
            }
        }
        .frame(width: width, height: width * 1.13)
        .widgetAccentable()
        .accessibilityHidden(true)
    }

    // MARK: On the Lock Screen

    private var circular: some View {
        ZStack {
            AccessoryWidgetBackground()
            VStack(spacing: 0) {
                lockStar(moment.written, width: 17)
                Text(String(moment.run ?? 0)).font(.system(.headline, weight: .bold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
            }
            .padding(6)
        }
        .widgetURL(moonURL)
        .containerBackground(Color.clear, for: .widget)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(moment.title)
    }
    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(moment.title).font(.headline).lineLimit(1).minimumScaleFactor(0.7)
            if let week = moment.week {
                HStack(spacing: 4) {
                    ForEach(0..<7, id: \.self) { index in lockStar(week[index].earned, width: 15, faint: index != moment.place) }
                }
            }
            Text(moment.words).font(.caption2).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .widgetURL(moonURL)
        .containerBackground(Color.clear, for: .widget)
    }
    /// One colour is all there is on the Lock Screen: a lit star is filled.
    @ViewBuilder private func lockStar(_ lit: Bool, width: CGFloat, faint: Bool = false) -> some View {
        Group {
            if lit { StarShape().fill(Color.primary) }
            else { StarShape().stroke(Color.primary, lineWidth: 1.3).opacity(faint ? 0.4 : 1) }
        }
        .frame(width: width, height: width * 1.13)
        .widgetAccentable()
        .accessibilityHidden(true)
    }
    private var inline: some View {
        Label(moment.title, systemImage: moment.written ? "star.fill" : "star")
            .containerBackground(Color.clear, for: .widget)
    }
}

struct MoonWidget: Widget {
    var body: some WidgetConfiguration {
        let language: String = SharedStore.read()?.language ?? MoonMoment.deviceLanguage
        return StaticConfiguration(kind: "YueJiMoon", provider: MoonProvider()) { entry in
            MoonWidgetView(entry: entry)
        }
        .configurationDisplayName(MoonMoment.say("月亮和星星", "Moon and stars", "Bulan dan bintang", language))
        .description(MoonMoment.say("月亮陪你过一天，旁边是连续记账的天数。中号可以直接回答今天有没有花钱。",
                                    "Your moon through the day, with your days in a row. The medium size can answer the day's question.",
                                    "Bulan anda sepanjang hari, bersama hari berturut-turut. Saiz sederhana boleh menjawab soalan hari ini.", language))
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline])
        // The sky reaches the edges and the page inside keeps its own.
        .contentMarginsDisabled()
    }
}

/// The savings jar on the Home Screen: the same stars as on a goal's page, with the moon on the rim, under the same sky as
/// the moon's own widget. The small size shows one goal, the medium one as many as three beside each other, or one goal with
/// its figures. A tap opens the goal, where the stars pour in.

// MARK: - Which goal

struct JarGoal: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "储蓄目标"
    static var defaultQuery = JarGoalQuery()
    var id: String
    var name: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}
struct JarGoalQuery: EntityQuery {
    private var all: [JarGoal] { (SharedStore.read()?.goals ?? []).map { JarGoal(id: $0.id, name: $0.name) } }
    func entities(for identifiers: [String]) async throws -> [JarGoal] { all.filter { identifiers.contains($0.id) } }
    func suggestedEntities() async throws -> [JarGoal] { all }
}
struct ChooseJar: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "储蓄目标"
    static var description = IntentDescription("选择要显示的储蓄目标。不选时，显示最近存过钱的。")
    @Parameter(title: "目标") var goal: JarGoal?
}

struct JarEntry: TimelineEntry {
    let date: Date
    let snapshot: BudgetSnapshot?
    var chosen: String? = nil
    /// Whether a shared App Group folder opens at all; without one the app can never pass its goals.
    var linked = true
}

struct JarProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> JarEntry { JarEntry(date: Date(), snapshot: .sample) }
    func snapshot(for configuration: ChooseJar, in context: Context) async -> JarEntry {
        let saved: BudgetSnapshot? = SharedStore.read()
        // In the gallery, somebody without a goal sees what it could be.
        let sample: Bool = context.isPreview && (saved?.goals ?? []).isEmpty
        return JarEntry(date: Date(), snapshot: sample ? .sample : saved, chosen: configuration.goal?.id, linked: sample || SharedStore.folder != nil)
    }
    func timeline(for configuration: ChooseJar, in context: Context) async -> Timeline<JarEntry> {
        let now = Date()
        let snapshot: BudgetSnapshot? = SharedStore.read()
        let linked: Bool = SharedStore.folder != nil
        // The jar changes only when the app writes; the sky over it and the moon's face change with the hour, but not at
        // midnight or at eleven, when only the moon's own widget has something new to say.
        let changes: [Date] = MoonProvider.changes(after: now).filter { ![0, 11].contains(Calendar.app.component(.hour, from: $0)) }
        let entries: [JarEntry] = ([now] + changes).map { date in
            JarEntry(date: date, snapshot: snapshot, chosen: configuration.goal?.id, linked: linked)
        }
        return Timeline(entries: entries, policy: .atEnd)
    }
}

// MARK: - The jar, standing still

struct StillJar: View {
    let share: Double
    let mood: MoonMood
    /// Its glass drawn light, for a dark sky.
    let night: Bool
    /// The width of the whole drawing, which leaves a sixth free at each side of the glass.
    let width: CGFloat
    private let stars: [JarPhysics.Star]
    init(share: Double, mood: MoonMood, night: Bool, width: CGFloat) {
        self.share = share
        self.mood = mood
        self.night = night
        self.width = width
        // Its stars have fallen and come to rest before it is drawn.
        stars = JarPhysics.settled(share)
    }
    static func height(_ width: CGFloat) -> CGFloat { width * JarPhysics.size.height / JarPhysics.size.width }
    var body: some View {
        let k: CGFloat = width / JarPhysics.size.width
        ZStack(alignment: .topLeading) {
            Canvas { context, _ in
                var scaled = context
                scaled.scaleBy(x: k, y: k)
                JarDrawing.draw(stars, dark: night, in: scaled)
            }
            StillMoon(mood: mood, size: 98 * k, glows: false).offset(x: 82 * k, y: -7 * k)
        }
        .frame(width: width, height: Self.height(width), alignment: .topLeading)
        .accessibilityHidden(true)
    }
}

// MARK: - The widget

struct JarWidgetView: View {
    @Environment(\.widgetFamily) private var placed
    @Environment(\.widgetRenderingMode) private var rendering
    @Environment(\.colorScheme) private var scheme
    /// Off in StandBy and on a tinted or clear Home Screen, where iOS takes the sky away.
    @Environment(\.showsWidgetContainerBackground) private var onSky
    let entry: JarEntry
    /// Set only to look at a size outside the Home Screen.
    var size: WidgetFamily?
    init(entry: JarEntry, size: WidgetFamily? = nil) { self.entry = entry; self.size = size }
    private var family: WidgetFamily { size ?? placed }
    private var moment: MoonMoment { MoonMoment(snapshot: entry.snapshot, date: entry.date) }
    private var coloured: Bool { rendering == .fullColor }
    private var ink: Color { coloured && onSky ? MoonSky.ink(hour: moment.hour, dark: scheme == .dark) : .white }
    private var night: Bool {
        guard coloured && onSky else { return true }
        switch MoonSky.light(hour: moment.hour, dark: scheme == .dark) {
        case .night, .dusk: return true
        case .day, .dawn: return false
        }
    }
    private func shown(_ room: Int) -> [JarSnapshot] { entry.snapshot?.jars(chosen: entry.chosen, room: room) ?? [] }
    private func say(_ zh: String, _ en: String, _ ms: String) -> String { MoonMoment.say(zh, en, ms, moment.language) }
    private func mood(_ jar: JarSnapshot?) -> MoonMood {
        if moment.asleep { return .sleepy }
        guard let jar, jar.saved > 0 else { return .curious }
        return jar.reached ? .proud : .happy
    }
    /// The goal's page, or the list of goals.
    private static func link(_ jar: JarSnapshot?) -> URL {
        var parts = URLComponents()
        parts.scheme = "yueji"
        parts.host = "goal"
        if let jar { parts.queryItems = [URLQueryItem(name: "id", value: jar.id)] }
        return parts.url ?? URL(string: "yueji://goal")!
    }

    var body: some View {
        page
            // A widget can't grow with its words.
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }
    @ViewBuilder private var page: some View {
        switch family {
        case .accessoryInline: inline
        case .accessoryCircular: circular
        case .accessoryRectangular: rectangular
        case .systemMedium: medium
        default: small
        }
    }
    /// The sky behind a size, without stars where its words stand.
    static func sky(_ family: WidgetFamily, hour: Int, dark: Bool, several: Bool = false) -> MoonSky {
        let words: [CGRect]
        if family == .systemMedium {
            words = several ? [CGRect(x: 0, y: 0.7, width: 1, height: 0.24)] : [CGRect(x: 0.42, y: 0.08, width: 0.58, height: 0.84)]
        } else {
            words = [CGRect(x: 0, y: 0.04, width: 1, height: 0.2), CGRect(x: 0, y: 0.62, width: 0.42, height: 0.32)]
        }
        return MoonSky(hour: hour, dark: dark, words: words)
    }

    // MARK: On the Home Screen

    private var small: some View {
        let jar: JarSnapshot? = shown(1).first
        return GeometryReader { space in
            // Under the name, as large as it can stand there; without a goal the words take two lines.
            let width: CGFloat = max(40, (space.size.height - (jar == nil ? 44 : 18)) * JarPhysics.size.width / JarPhysics.size.height)
            // What the glass leaves free at its left.
            let beside: CGFloat = max(36, space.size.width - width * 0.624 - 5)
            ZStack(alignment: .topLeading) {
                picture(jar, width: width)
                    .frame(width: space.size.width, height: space.size.height, alignment: .bottomTrailing)
                    .offset(x: width * 0.17, y: 4)
                VStack(alignment: .leading, spacing: 1) {
                    Text(jar?.name ?? empty).font(.subheadline.weight(.semibold))
                        .lineLimit(jar == nil ? 2 : 1).minimumScaleFactor(0.8)
                    Spacer(minLength: 0)
                    if let jar {
                        Group {
                            percent(jar, size: 25)
                            if entry.snapshot?.hidden != true {
                                Text(Self.whole(jar.saved)).font(.caption2.weight(.semibold)).monospacedDigit().opacity(0.86)
                                    .lineLimit(1).minimumScaleFactor(0.7)
                            }
                        }
                        .frame(maxWidth: beside, alignment: .leading)
                    }
                }
                .frame(width: space.size.width, height: space.size.height, alignment: .topLeading)
            }
        }
        .padding(14)
        .foregroundStyle(ink)
        .widgetURL(Self.link(jar))
        .containerBackground(for: .widget) { Self.sky(.systemSmall, hour: moment.hour, dark: scheme == .dark) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken(jar))
    }

    @ViewBuilder private var medium: some View {
        let jars: [JarSnapshot] = shown(3)
        Group {
            if jars.count > 1 { shelf(jars) } else { single(jars.first) }
        }
        .foregroundStyle(ink)
        .containerBackground(for: .widget) { Self.sky(.systemMedium, hour: moment.hour, dark: scheme == .dark, several: jars.count > 1) }
    }
    /// Jars beside each other, each with its goal's name.
    private func shelf(_ jars: [JarSnapshot]) -> some View {
        HStack(alignment: .bottom, spacing: 6) {
            ForEach(jars) { jar in
                Link(destination: Self.link(jar)) {
                    VStack(spacing: 2) {
                        GeometryReader { space in
                            let width: CGFloat = max(40, space.size.height * JarPhysics.size.width / JarPhysics.size.height)
                            picture(jar, width: width).frame(width: space.size.width, height: space.size.height, alignment: .bottom)
                        }
                        Text(jar.name).font(.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
                        Text(String(jar.percent) + "%").font(.caption2.weight(.semibold)).monospacedDigit().opacity(0.86)
                            .contentTransition(.numericText(value: Double(jar.percent)))
                    }
                    .frame(maxWidth: .infinity)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(spoken(jar))
            }
        }
        .padding(.horizontal, 12).padding(.top, 12).padding(.bottom, 13)
    }
    private func single(_ jar: JarSnapshot?) -> some View {
        HStack(spacing: 4) {
            GeometryReader { space in
                let width: CGFloat = max(40, space.size.height * JarPhysics.size.width / JarPhysics.size.height)
                picture(jar, width: width).frame(width: space.size.width, height: space.size.height, alignment: .center)
            }
            .frame(maxWidth: 122)
            VStack(alignment: .leading, spacing: 3) {
                Text(jar?.name ?? empty).font(.headline).lineLimit(2).minimumScaleFactor(0.8)
                if let jar {
                    percent(jar, size: 30)
                    meter(jar).padding(.vertical, 3)
                    if entry.snapshot?.hidden != true {
                        Text(say("目标 ", "Target ", "Sasaran ") + Self.whole(jar.target)).font(.footnote.weight(.medium)).monospacedDigit().opacity(0.86)
                            .lineLimit(1).minimumScaleFactor(0.7)
                        Text(jar.reached ? say("已达成", "Reached", "Tercapai") : say("还差 ", "Remaining ", "Baki ") + Self.whole(jar.target - jar.saved))
                            .font(.footnote.weight(.medium)).monospacedDigit().opacity(0.86).lineLimit(1).minimumScaleFactor(0.7)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.leading, 10).padding(.trailing, 18).padding(.vertical, 14)
        .widgetURL(Self.link(jar))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken(jar))
    }

    private func percent(_ jar: JarSnapshot, size: CGFloat) -> some View {
        Text(String(jar.percent) + "%").font(.system(size: size, weight: .bold)).monospacedDigit()
            .contentTransition(.numericText(value: Double(jar.percent)))
            .lineLimit(1).minimumScaleFactor(0.6)
    }
    private func meter(_ jar: JarSnapshot) -> some View {
        GeometryReader { space in
            ZStack(alignment: .leading) {
                Capsule().fill(ink.opacity(0.16))
                Capsule().fill(coloured ? StarGold.middle : ink).frame(width: max(6, space.size.width * jar.share)).widgetAccentable()
            }
        }
        .frame(height: 6)
    }
    /// The jar in its own colours, also on a tinted or a clear Home Screen, where everything drawn turns white.
    @ViewBuilder private func picture(_ jar: JarSnapshot?, width: CGFloat) -> some View {
        let share: Double = jar?.share ?? 0
        if #available(iOS 18.0, *), !coloured, let image = Self.image(share: share, mood: mood(jar), width: width) {
            image.resizable().widgetAccentedRenderingMode(.fullColor)
                .frame(width: width, height: StillJar.height(width))
                .accessibilityHidden(true)
        } else {
            StillJar(share: share, mood: mood(jar), night: night, width: width)
        }
    }
    @MainActor private static func image(share: Double, mood: MoonMood, width: CGFloat) -> Image? {
        let renderer = ImageRenderer(content: StillJar(share: share, mood: mood, night: true, width: width))
        renderer.scale = 3
        return renderer.uiImage.map { Image(uiImage: $0) }
    }

    /// Whole ringgit: there is no room for sen, and nobody saves in them.
    static func whole(_ cents: Int) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = 0
        let units: Int = max(0, cents) / 100
        return "RM " + (formatter.string(from: NSNumber(value: units)) ?? String(units))
    }
    private var empty: String {
        if !entry.linked { return say("打开月记更新", "Open YueJi to update", "Buka YueJi untuk kemas kini") }
        return say("第一个储蓄目标", "Your first savings goal", "Matlamat simpanan pertama")
    }
    private func spoken(_ jar: JarSnapshot?) -> String {
        guard let jar else { return empty }
        var words: [String] = [jar.name, String(jar.percent) + "%"]
        if entry.snapshot?.hidden != true { words.append(Self.whole(jar.saved)) }
        return words.joined(separator: ", ")
    }

    // MARK: On the Lock Screen

    private var circular: some View {
        let jar: JarSnapshot? = shown(1).first
        return Gauge(value: jar?.share ?? 0) {
            Image(systemName: "star.fill")
        } currentValueLabel: {
            VStack(spacing: -1) {
                Image(systemName: "star.fill").font(.system(size: 10))
                Text(String(jar?.percent ?? 0)).font(.system(.body, weight: .bold)).monospacedDigit().minimumScaleFactor(0.7)
            }
        }
        .gaugeStyle(.accessoryCircularCapacity)
        .widgetAccentable()
        .widgetURL(Self.link(jar))
        .containerBackground(Color.clear, for: .widget)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken(jar))
    }
    private var rectangular: some View {
        let jar: JarSnapshot? = shown(1).first
        return VStack(alignment: .leading, spacing: 3) {
            Label(jar?.name ?? empty, systemImage: "star.fill").font(.headline).lineLimit(1).minimumScaleFactor(0.7).widgetAccentable()
            if let jar {
                Gauge(value: jar.share) { EmptyView() }.gaugeStyle(.accessoryLinearCapacity).labelsHidden()
                Text(entry.snapshot?.hidden == true ? String(jar.percent) + "%" : Self.whole(jar.saved) + " · " + String(jar.percent) + "%")
                    .font(.caption).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .widgetURL(Self.link(jar))
        .containerBackground(Color.clear, for: .widget)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken(jar))
    }
    private var inline: some View {
        let jar: JarSnapshot? = shown(1).first
        return Label(jar.map { $0.name + " " + String($0.percent) + "%" } ?? empty, systemImage: "star.fill")
            .widgetURL(Self.link(jar))
            .containerBackground(Color.clear, for: .widget)
    }
}

struct JarWidget: Widget {
    var body: some WidgetConfiguration {
        let language: String = SharedStore.read()?.language ?? MoonMoment.deviceLanguage
        return AppIntentConfiguration(kind: "YueJiJar", intent: ChooseJar.self, provider: JarProvider()) { entry in
            JarWidgetView(entry: entry)
        }
        .configurationDisplayName(MoonMoment.say("储蓄罐", "Savings jar", "Balang simpanan", language))
        .description(MoonMoment.say("你的储蓄目标，一罐星星。小号显示一个目标，中号并排显示三个。",
                                    "Your savings goals as jars of stars. The small size shows one goal, the medium size up to three.",
                                    "Matlamat simpanan anda sebagai balang bintang. Saiz kecil menunjukkan satu, saiz sederhana hingga tiga.", language))
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline])
        // The sky reaches the edges and the page inside keeps its own.
        .contentMarginsDisabled()
    }
}

/// Days in a row for the pictures.
enum PreviewStars {
    static func run(_ days: Int) -> WrittenDays {
        let today: Int = DayNumber.of(Date())
        return WrittenDays(entries: Set((0..<max(0, days)).map { today - $0 }))
    }
}
/// Every bank's mark in the sizes the app uses, and on its own card.
private struct BankMarkWall: View {
    var cards = false
    private var banks: [String] { BankCardLook.banks.keys.sorted() + ["TNG Card", "Bank Muamalat"] }
    var body: some View {
        Group {
            if cards {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                    ForEach(banks, id: \.self) { bank in
                        let it: BankIdentity = BankIdentity.of(name: bank)
                        HStack(spacing: 10) { BankMark(identity: it, size: 34, onCard: true); Text(bank).font(.footnote.weight(.semibold)).lineLimit(1); Spacer(minLength: 0) }
                            .foregroundStyle(it.look.ink.color).padding(.horizontal, 10).padding(.vertical, 5).background { BankCardSurface(look: it.look) }
                    }
                }
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 5), spacing: 14) {
                    ForEach(banks, id: \.self) { bank in
                        VStack(spacing: 6) {
                            BankMark(identity: BankIdentity.of(name: bank), size: 46)
                                .overlay(RoundedRectangle(cornerRadius: 46 * 0.28, style: .continuous).strokeBorder(Color.primary.opacity(0.12), lineWidth: 1))
                            BankMark(identity: BankIdentity.of(name: bank), size: 26)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 14).frame(maxWidth: .infinity, maxHeight: .infinity).yuejiPageSurface()
    }
}
/// Every mood, as large as beside the total.
private struct MoodWall: View {
    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 14) {
            ForEach(MoonMood.allCases, id: \.self) { mood in
                VStack(spacing: 4) {
                    MoonFriend(mood: mood, size: 150).background { MoonGlow(size: 170) }
                    Text(mood.rawValue).font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity).yuejiPageSurface()
    }
}
private struct MoodSizes: View {
    private let sizes: [CGFloat] = [36, 40, 62, 78, 92, 116]
    var body: some View {
        VStack(spacing: 18) {
            HStack(alignment: .bottom, spacing: 8) { ForEach(sizes, id: \.self) { MoonFriend(mood: .happy, size: $0) } }
            HStack(alignment: .bottom, spacing: 8) { ForEach(sizes, id: \.self) { MoonFriend(mood: .cheer, size: $0) } }
            HStack(alignment: .bottom, spacing: 8) { ForEach(sizes, id: \.self) { MoonFriend(mood: .worried, size: $0) } }
            MoonFriend(mood: .happy, size: 262).background { MoonGlow(size: 310) }
            HStack(spacing: 14) { MoonFriend(mood: .proud, size: 132); MoonFriend(mood: .curious, size: 194) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity).yuejiPageSurface()
    }
}
/// Weeks, chips and pills.
private struct StarWall: View {
    private let today: Int = DayNumber.of(Date())
    var body: some View {
        let week: [DayStar] = [.written, .written, .quiet, .missing, .written, .open, .ahead]
        VStack(spacing: 24) {
            VStack(spacing: 20) {
                WeekStars(week: week, place: 5)
                WeekStars(week: week, place: 5, width: 34)
                HStack(spacing: 14) { ForEach([DayStar.written, .open, .missing, .ahead], id: \.self) { DayStarMark(state: $0, width: 48) } }
                HStack(spacing: 10) {
                    AnswerPill(title: StarWords.addIt, gold: false) {}
                    AnswerPill(title: StarWords.nothingToday, gold: true) {}
                }
            }
            .padding(18).background(IslandTheme.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            HStack(spacing: 20) { ForEach([0, 1, 12, 365], id: \.self) { days in StarChip(days: PreviewStars.run(days), today: today, sample: true) {} } }
            ReadingRow(label: "Reading and checking amounts…")
            GoldStar().frame(width: 100, height: 113)
        }
        .padding(16).frame(maxWidth: .infinity, maxHeight: .infinity).yuejiPageSurface()
    }
}
/// The day's card over the Overview, at rest.
private struct DayCardStage: View {
    @EnvironmentObject private var model: LedgerModel
    var body: some View {
        let today: Int = DayNumber.of(Date()), run: Int = max(1, UserDefaults.standard.integer(forKey: "previewRun"))
        DashboardView()
            .overlay { DayCardLayer() }
            .task {
                try? await Task.sleep(for: .seconds(1))
                DailyStars.shared.card = DayDone(days: PreviewStars.run(run), today: today)
            }
    }
}
/// A page at work, and waits inside a page.
private struct WaitingStage: View {
    var body: some View {
        List {
            Section("Market price") { ReadingRow(label: "Loading market prices…", size: 56) }
            Section("Shops nearby") { ReadingRow(label: "Loading prices at shops nearby…", size: 56, patient: true) }
            Section("Entry") { Text("Lunch"); Text("RM 12.50"); Text("Food"); Text("Touch 'n Go"); Text("Today") }
        }
        .yuejiListSurface().disabled(true)
        .moonAtWork(true, "Saving")
        .navigationTitle("Incoming money").navigationBarTitleDisplayMode(.inline)
    }
}
private struct ReadingStage: View {
    private var paper: UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: 300, height: 420)).image { context in
            UIColor.white.setFill(); context.fill(CGRect(x: 0, y: 0, width: 300, height: 420))
            UIColor.darkGray.setFill()
            for line in 0..<14 { context.fill(CGRect(x: 30, y: 40 + line * 25, width: line % 3 == 2 ? 150 : 240, height: 7)) }
        }
    }
    var body: some View {
        List {
            Section { ReceiptScanningCard(image: paper, label: "Reading and checking amounts…") }
            Section { ReadingRow(label: "Reading screenshot…") }
            Section { ReadingRow(label: "Reading on device", size: 40) }
        }
        .yuejiListSurface()
    }
}
/// A goal just reached.
private struct CheerStage: View {
    @State private var beat = 0
    var body: some View {
        NavigationStack { SavingsGoalsView() }
            .celebration(trigger: beat, message: "Goal reached: Japan trip")
            .task { try? await Task.sleep(for: .seconds(1)); beat += 1 }
    }
}
/// The year's story: playing, or one moment of one scene (`-previewScreen scene -previewScene month -previewAt 2`).
private struct StoryPreview: View {
    @EnvironmentObject private var model: LedgerModel
    static func story(_ model: LedgerModel) -> MoonStory {
        let asked: [Int] = (UserDefaults.standard.string(forKey: "previewStoryMonth") ?? "").split(separator: "-").compactMap { Int($0) }
        if asked.count == 2, let month = Calendar.app.date(from: DateComponents(year: asked[0], month: asked[1], day: 1)) {
            return MoonStory(ledger: model.ledger, review: model.ledger.monthlyReview(month))
        }
        let year: Int = Calendar.app.component(.year, from: Date()) - (UserDefaults.standard.bool(forKey: "previewLastYear") ? 1 : 0)
        return MoonStory(ledger: model.ledger, snapshot: YearSnapshot(ledger: model.ledger, year: year))
    }
    var body: some View {
        let kept = UserDefaults.standard
        let hidden: Bool = kept.bool(forKey: "previewHidden")
        if PreviewDriver.screen == "scene", let card = MoonStory.Card(rawValue: kept.string(forKey: "previewScene") ?? "") {
            let from: MoonStory.Card? = kept.string(forKey: "previewFrom").flatMap { MoonStory.Card(rawValue: $0) }
            MoonStoryView(story: Self.story(model), hidden: hidden, still: StoryStill(card: card, time: kept.double(forKey: "previewAt"), from: from))
        } else {
            MoonStoryView(story: Self.story(model), hidden: hidden)
        }
    }
}
private struct PosterPreview: View {
    @EnvironmentObject private var model: LedgerModel
    @State private var picture: UIImage?
    var body: some View {
        ZStack {
            Color.black
            if let picture { Image(uiImage: picture).resizable().scaledToFit() }
        }
        .ignoresSafeArea()
        .task {
            let stage = StoryStage(story: StoryPreview.story(model), ledger: model.ledger, hidden: false)
            if let made = try? StoryPoster.picture(stage), let data = try? Data(contentsOf: made.url) { picture = UIImage(data: data) }
        }
    }
}
private struct EmptyWall: View {
    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                IslandEmptyState(title: "No entries this month", message: "Everything you add shows up here.")
                IslandEmptyState(title: "Nothing found", message: "Try another word.", mood: .worried)
                IslandEmptyState(title: "All done", message: "Nothing is waiting.", mood: .excited)
                YueJiLoadingView().frame(height: 260)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity).yuejiPageSurface()
    }
}

/// The moon's widget at its real sizes, at several hours.
private struct MoonWidgetWall: View {
    var second = false
    @Environment(\.colorScheme) private var scheme
    private func entry(_ hour: Int, run: Int, written: Bool, counts: Bool = true) -> BudgetEntry {
        let today: Int = DayNumber.of(Date())
        let date: Date = Calendar.app.date(bySettingHour: hour, minute: 20, second: 0, of: Date()) ?? Date()
        let days: [Int] = run == 0 ? (written ? [today] : [today - 3, today - 4]) : ((written ? 0 : 1)..<(run + (written ? 0 : 1))).map { today - $0 }
        var snapshot = BudgetSnapshot(month: BudgetSnapshot.monthKey(date), day: Calendar.app.startOfDay(for: date), budget: 150_000, spent: 60_000, todaySpent: 2_140,
                                      language: AppLanguage.code, hidden: false, updatedAt: date)
        if counts { snapshot.stars = StarSnapshot(WrittenDays(entries: Set(days)), today: today) }
        return BudgetEntry(date: date, snapshot: snapshot)
    }
    private func home(_ entry: BudgetEntry, _ size: WidgetFamily, _ width: CGFloat, _ height: CGFloat) -> some View {
        MoonWidgetView(entry: entry, size: size).frame(width: width, height: height)
            .background { MoonWidgetView.sky(size, hour: Calendar.app.component(.hour, from: entry.date), dark: scheme == .dark) }
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }
    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                if second {
                    home(entry(13, run: 0, written: false), .systemMedium, 364, 170)
                    home(entry(18, run: 365, written: true), .systemMedium, 321, 148)
                    HStack(spacing: 24) {
                        home(entry(18, run: 1_240, written: true), .systemSmall, 148, 148)
                        home(entry(13, run: 0, written: false), .systemSmall, 148, 148)
                    }
                    home(entry(9, run: 9, written: false, counts: false), .systemMedium, 338, 158)
                    HStack(spacing: 24) {
                        home(entry(9, run: 9, written: false, counts: false), .systemSmall, 158, 158)
                        home(entry(21, run: 12, written: true), .systemSmall, 158, 158).environment(\.widgetRenderingMode, .accented).background(Color.gray, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                    }
                } else {
                    home(entry(13, run: 12, written: false), .systemMedium, 364, 170)
                    home(entry(21, run: 13, written: true), .systemMedium, 364, 170)
                    HStack(spacing: 24) {
                        home(entry(13, run: 13, written: true), .systemSmall, 170, 170)
                        home(entry(21, run: 12, written: false), .systemSmall, 170, 170)
                    }
                    HStack(spacing: 24) {
                        home(entry(6, run: 12, written: false), .systemSmall, 170, 170)
                        home(entry(23, run: 13, written: true), .systemSmall, 170, 170)
                    }
                }
                HStack(spacing: 20) {
                    MoonWidgetView(entry: entry(13, run: 12, written: second), size: .accessoryCircular).frame(width: 76, height: 76).clipShape(Circle())
                    MoonWidgetView(entry: entry(13, run: 12, written: !second), size: .accessoryRectangular).frame(width: 172, height: 76)
                    MoonWidgetView(entry: entry(13, run: 12, written: true), size: .accessoryInline)
                }
            }
            .frame(maxWidth: .infinity).padding(.vertical, 12)
        }
        .background(LinearGradient(colors: [Color.indigo.opacity(0.35), Color.teal.opacity(0.35)], startPoint: .top, endPoint: .bottom).ignoresSafeArea())
    }
}

/// The jar's widget at its real sizes, at several hours.
private struct JarWidgetWall: View {
    var second = false
    var third = false
    @Environment(\.colorScheme) private var scheme
    private var zh: Bool { AppLanguage.code == "zh" }
    private func goal(_ id: Int, _ name: String, _ share: Double, _ target: Int = 600_000) -> JarSnapshot {
        JarSnapshot(id: String(id), name: name, saved: Int(Double(target) * share), target: target)
    }
    private func entry(_ hour: Int, _ goals: [JarSnapshot], hidden: Bool = false) -> JarEntry {
        let date: Date = Calendar.app.date(bySettingHour: hour, minute: 20, second: 0, of: Date()) ?? Date()
        let snapshot = BudgetSnapshot(month: BudgetSnapshot.monthKey(date), day: Calendar.app.startOfDay(for: date), budget: 150_000, spent: 60_000, todaySpent: 2_140,
                                      language: AppLanguage.code, hidden: hidden, updatedAt: date, goals: goals)
        return JarEntry(date: date, snapshot: snapshot)
    }
    private func home(_ entry: JarEntry, _ size: WidgetFamily, _ width: CGFloat, _ height: CGFloat) -> some View {
        JarWidgetView(entry: entry, size: size).frame(width: width, height: height)
            .background { JarWidgetView.sky(size, hour: Calendar.app.component(.hour, from: entry.date), dark: scheme == .dark, several: (entry.snapshot?.goals ?? []).count > 1) }
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }
    private var japan: JarSnapshot { goal(1, tr("日本旅行", "Japan trip", "Percutian Jepun"), 0.62) }
    private var laptop: JarSnapshot { goal(2, tr("新电脑", "Laptop", "Komputer riba"), 0.3, 350_000) }
    private var fund: JarSnapshot { goal(3, tr("应急基金", "Emergency fund", "Dana kecemasan"), 1, 500_000) }
    private var long: JarSnapshot { goal(4, tr("带爸爸妈妈去欧洲旅行的钱", "Taking Mum and Dad to Europe", "Bawa ibu dan ayah ke Eropah"), 0.47, 12_345_600) }
    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                if third {
                    home(entry(13, [long]), .systemMedium, 321, 148)
                    home(entry(21, [long, japan]), .systemMedium, 321, 148)
                    home(entry(18, [japan], hidden: true), .systemMedium, 338, 158)
                    HStack(spacing: 24) {
                        home(entry(13, [long]), .systemSmall, 148, 148)
                        home(entry(9, []), .systemSmall, 148, 148)
                    }
                    home(entry(9, []), .systemMedium, 338, 158)
                } else if second {
                    HStack(spacing: 24) {
                        home(entry(6, [japan]), .systemSmall, 170, 170)
                        home(entry(23, [fund]), .systemSmall, 170, 170)
                    }
                    HStack(spacing: 24) {
                        home(entry(13, [goal(5, japan.name, 0.04)]), .systemSmall, 158, 158)
                        home(entry(13, [laptop], hidden: true), .systemSmall, 158, 158)
                    }
                    Group {
                        HStack(spacing: 24) {
                            JarWidgetView(entry: entry(13, [japan]), size: .systemSmall).frame(width: 170, height: 170)
                            JarWidgetView(entry: entry(23, [fund]), size: .systemSmall).frame(width: 170, height: 170)
                        }
                        JarWidgetView(entry: entry(13, [japan, laptop, fund]), size: .systemMedium).frame(width: 364, height: 170)
                    }
                    .background(Color(white: 0.28)).clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .environment(\.widgetRenderingMode, .accented)
                } else {
                    home(entry(13, [japan, laptop, fund]), .systemMedium, 364, 170)
                    home(entry(21, [japan, laptop, fund]), .systemMedium, 364, 170)
                    HStack(spacing: 24) {
                        home(entry(13, [japan]), .systemSmall, 170, 170)
                        home(entry(18, [laptop]), .systemSmall, 170, 170)
                    }
                    home(entry(16, [japan]), .systemMedium, 364, 170)
                }
                HStack(spacing: 20) {
                    JarWidgetView(entry: entry(13, [second ? fund : japan]), size: .accessoryCircular).frame(width: 76, height: 76).clipShape(Circle())
                    JarWidgetView(entry: entry(13, [third ? long : japan], hidden: second), size: .accessoryRectangular).frame(width: 172, height: 76)
                    JarWidgetView(entry: entry(13, [japan]), size: .accessoryInline)
                }
            }
            .frame(maxWidth: .infinity).padding(.vertical, 12)
        }
        .background(LinearGradient(colors: [Color.indigo.opacity(0.35), Color.teal.opacity(0.35)], startPoint: .top, endPoint: .bottom).ignoresSafeArea())
        .onAppear {
            // What a full jar costs the widget, worked out anew.
            let began = Date()
            for _ in 0..<5 { var physics = JarPhysics(); physics.settle(1) }
            let each: Double = Date().timeIntervalSince(began) / 5 * 1000
            PreviewMarks.note("a full jar settles in " + String(format: "%.1f ms", each))
        }
    }
}

enum PreviewStocks { static let one = ObservedStock.examples.first ?? ObservedStock(symbol: "MYX:MAYBANK", name: "Maybank") }
/// Parking belongs to an account: with -previewScope NAME the app acts as signed in.
/// The tax estimate of someone who has filled in a salary.
private struct TaxStage: View {
    @State private var ready = false
    private let year: Int = Calendar.app.component(.year, from: Date())
    var body: some View {
        Group {
            if ready { NavigationStack { TaxEstimateView(year: year) } } else { Color(uiColor: .systemGroupedBackground) }
        }.task {
            guard !ready else { return }
            var known = TaxEstimateInputs(); known.income = 7_200_000; known.epf = 792_000; known.pcb = 180_000
            TaxEstimateStore.save(known, year: year); ready = true
        }
    }
}

private struct ParkingStage: View {
    var parked = false
    var detail = false
    @State private var ready = false
    private var store: ParkingStore { ParkingStore.shared(scope: CloudAccount.shared.researchHistoryScope ?? "preview") }
    private func seed() {
        try? store.load()
        for session in store.sessions { try? store.delete(session) }
        var car = ParkingVehicle(); car.brand = "Perodua"; car.model = "Myvi"; car.year = "2022"; car.color = "red"
        try? store.saveVehicle(car, plate: "WXY 1234")
        for (back, name, cents) in [(9, "Pavilion Kuala Lumpur", 600), (4, "Jalan Telawi, Bangsar", 180), (2, "Sunway Pyramid", 400)] {
            var old = ParkingSession(); old.startedAt = Date().addingTimeInterval(Double(-back) * 86_400 - 9_000); old.endedAt = old.startedAt.addingTimeInterval(6_600)
            old.plate = "WXY1234"; old.vehicle = car; old.name = name; old.paidCents = cents
            try? store.save(old)
        }
        guard parked else { return }
        var now = ParkingSession(); now.startedAt = Date().addingTimeInterval(-4_320); now.plate = "WXY1234"; now.vehicle = car
        now.name = "Suria KLCC"; now.floor = "P2"; now.zone = "Zone C"; now.bay = "214"
        now.place = ExpensePlace(name: "Suria KLCC", latitude: 3.1579, longitude: 101.7123, accuracyMeters: 12, capturedAt: now.startedAt)
        now.paidUntil = Date().addingTimeInterval(2_900); now.paidCents = 600
        try? store.save(now)
    }
    var body: some View {
        Group {
            if !ready { Color(uiColor: .systemGroupedBackground) }
            else if detail, let session = store.sessions.first { NavigationStack { ParkingDetail(store: store, session: session) } }
            else { NavigationStack { ParkingView() } }
        }.task { if !ready { seed(); ready = true } }
    }
}

/// One page of a PDF the app makes.
struct PreviewPaper: View {
    let screen: String
    @EnvironmentObject private var model: LedgerModel
    @Environment(\.locale) private var locale
    @State private var picture: UIImage?
    @State private var words = "…"
    private func claims(_ ledger: Ledger) -> Ledger {
        var ledger = ledger
        let year: Int = Calendar.app.component(.year, from: Date())
        let rows: [(String, Int, String, Int, Int)] = [
            ("lifestyle", 129_900, "Kindle Paperwhite", 3, 4), ("lifestyle", 8_990, "MPH Bookstores · Mid Valley", 4, 12), ("lifestyle", 6_490, "Popular", 5, 2), ("lifestyle", 99_00, "Unifi, May", 5, 28),
            ("lifestyle", 99_00, "Unifi, June", 6, 28), ("lifestyle", 99_00, "Unifi, July", 7, 28), ("sports", 45_900, "Decathlon · running shoes and a yoga mat", 2, 17), ("sports", 18_000, "Gym membership", 8, 1),
            ("medical", 23_500, "Klinik Mediviron · full check-up", 9, 14), ("medical.dental", 38_000, "Braces, second visit", 10, 3), ("medical.dental", 38_000, "Braces, third visit", 11, 7),
            ("educationSelf", 420_000, "Universiti Malaya · semester fees", 9, 22), ("sspn", 200_000, "SSPN Prime", 12, 1), ("epf", 120_000, "EPF voluntary top-up", 12, 5)]
        for (index, row) in rows.enumerated() where TaxRelief.category(row.0) != nil {
            let date: Date = Calendar.app.date(from: DateComponents(year: year, month: row.3, day: row.4, hour: 12)) ?? Date()
            ledger.taxReliefClaims.append(TaxReliefClaim(id: "paper-\(index)", year: year, category: row.0, cents: row.1, date: date, title: row.2))
        }
        return ledger
    }
    private func file() throws -> URL? {
        if screen.hasPrefix("x_report") {
            let review: MonthlyReview = model.ledger.monthlyReview(Date())
            let extras: MonthlyReportExtras = model.ledger.monthlyReportExtras(Date())
            let text = "You spent a little less than usual this month. Food took the largest share, and the Airbnb in Penang was the largest single purchase. You stayed under your budget and had several days without spending."
            return MonthlyReportPDF.make(review: review, extras: extras, ledger: model.ledger, summary: text, locale: locale)
        }
        let ledger: Ledger = claims(model.ledger)
        try TaxReceiptStore.save(PreviewRest().paper, for: "paper-0")
        let year: Int = Calendar.app.component(.year, from: Date())
        let estimate: TaxEstimate = ledger.taxEstimate(year: year, inputs: TaxEstimateInputs(income: 7_200_000, pcb: 180_000, epf: 792_000))
        return try TaxReliefPDF.make(ledger: ledger, year: year, estimate: estimate, locale: locale)
    }
    var body: some View {
        ZStack {
            Color(white: 0.72).ignoresSafeArea()
            if let picture { Image(uiImage: picture).resizable().interpolation(.high).scaledToFit() } else { Text(words) }
        }
        .task {
            do {
                guard let url = try file(), let document = PDFDocument(url: url) else { words = "no file"; return }
                let number: Int = (Int(String(screen.suffix(1))) ?? 1) - 1
                words = "\(document.pageCount) pages"
                if let page = document.page(at: number) { picture = page.thumbnail(of: CGSize(width: 1190, height: 1684), for: .mediaBox) }
            } catch { words = error.localizedDescription }
        }
    }
}

/// The parking timer's cards as the Lock Screen and the island show them, copied from the widget.
private let parkingGreen = Color(uiColor: .systemGreen)
/// The app's own tile: a car while it's parked, a tick once it has left.
private struct ParkingTile: View {
    let ended: Bool
    let size: CGFloat
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.3, style: .continuous)
        Image(systemName: ended ? "checkmark" : "car.fill")
            .font(.system(size: size * 0.42, weight: .semibold))
            .foregroundStyle(parkingGreen)
            .frame(width: size, height: size)
            .background { shape.fill(LinearGradient(colors: [parkingGreen.opacity(0.3), parkingGreen.opacity(0.19)], startPoint: .top, endPoint: .bottom)) }
            .overlay { shape.strokeBorder(parkingGreen.opacity(0.16), lineWidth: 0.5) }
            .accessibilityHidden(true)
    }
}

/// Time left of a paid period, how long it has been over, or the time parked. Text timers tick on their own without app
/// updates.
private struct ParkingClock: View {
    let state: ParkingActivityAttributes.ContentState
    let isStale: Bool
    /// The colour of time that is paid for; on a card the figure stays in the card's own ink, as figures do in the app.
    var running: Color = .primary
    var body: some View {
        if let endedAt = state.endedAt {
            Text(totalText(endedAt.timeIntervalSince(state.startedAt)))
        } else if let range = state.paidRange, !isStale, range.upperBound > Date() {
            Text(timerInterval: range, countsDown: true).foregroundStyle(running)
        } else if let range = state.paidRange {
            Text("+\(Text(timerInterval: range.upperBound...Date.distantFuture, countsDown: false))").foregroundStyle(.orange)
        } else {
            Text(timerInterval: state.startedAt...Date.distantFuture, countsDown: false)
        }
    }
    private func totalText(_ seconds: TimeInterval) -> String {
        let minutes = max(0, Int(seconds / 60))
        return "\(minutes / 60):" + String(format: "%02d", minutes % 60)
    }
}

/// The clock with what it means under it.
private struct ParkingReading: View {
    let attributes: ParkingActivityAttributes
    let state: ParkingActivityAttributes.ContentState
    let isStale: Bool
    var body: some View {
        VStack(alignment: .trailing, spacing: 0) {
            ParkingClock(state: state, isStale: isStale)
                .font(.title2.weight(.bold).monospacedDigit())
                .multilineTextAlignment(.trailing)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(meaning).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: 92, alignment: .trailing)
    }
    private var meaning: String {
        if state.endedAt != nil { return attributes.labels.ended }
        guard let range = state.paidRange else { return attributes.labels.parked }
        return !isStale && range.upperBound > Date() ? attributes.labels.remaining : attributes.labels.expired
    }
}

/// The paid period as a bar, until when it is paid or since when it stands there, and what was paid.
private struct ParkingDetails: View {
    let attributes: ParkingActivityAttributes
    let state: ParkingActivityAttributes.ContentState
    let isStale: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let range = state.paidRange, state.endedAt == nil {
                ProgressView(timerInterval: range, countsDown: false) {
                    EmptyView()
                } currentValueLabel: {
                    EmptyView()
                }
                .tint(isStale || range.upperBound <= Date() ? .orange : parkingGreen)
            }
            HStack(spacing: 8) {
                Text(caption).lineLimit(1)
                Spacer(minLength: 0)
                if let paid = state.paidText { Text(paid).fontWeight(.semibold).monospacedDigit() }
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
    }
    private var caption: String {
        if let endedAt = state.endedAt { return attributes.labels.parked + " " + time(state.startedAt) + " – " + time(endedAt) }
        if let range = state.paidRange { return attributes.labels.paidUntil + " " + time(range.upperBound) }
        return attributes.labels.parked + " " + time(state.startedAt)
    }
    private func time(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }
}

/// The Lock Screen's card, laid out like a record in the app: a tile, the place with the plate and the bay, the figure
/// with its meaning at the right.
private struct ParkingLockScreenView: View {
    let attributes: ParkingActivityAttributes
    let state: ParkingActivityAttributes.ContentState
    let isStale: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                ParkingTile(ended: state.endedAt != nil, size: 46)
                VStack(alignment: .leading, spacing: 2) {
                    Text(attributes.title).font(.headline).lineLimit(1)
                    if !attributes.detail.isEmpty {
                        Text(attributes.detail).font(.subheadline).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                    }
                }
                Spacer(minLength: 8)
                ParkingReading(attributes: attributes, state: state, isStale: isStale)
            }
            ParkingDetails(attributes: attributes, state: state, isStale: isStale)
        }
        .padding(16)
    }
}

private struct PreviewParkingCards: View {
    private var place: ParkingActivityAttributes {
        ParkingActivityAttributes(sessionID: "p", title: "Suria KLCC", detail: "WXY 1234 · P2 · Zone C · 214",
                                  labels: .init(parked: tr("已停", "Parked", "Diparkir"), remaining: tr("剩余", "Left", "Baki"), expired: tr("已到期", "Expired", "Tamat"),
                                                ended: tr("已结束", "Ended", "Tamat"), paidUntil: tr("已付费至", "Paid until", "Dibayar sehingga")))
    }
    private func state(_ kind: Int) -> ParkingActivityAttributes.ContentState {
        let now = Date()
        switch kind {
        case 0: return .init(startedAt: now.addingTimeInterval(-4_320), paidUntil: now.addingTimeInterval(2_940), endedAt: nil, paidText: "RM 6.00")
        case 1: return .init(startedAt: now.addingTimeInterval(-7_500), paidUntil: now.addingTimeInterval(-300), endedAt: nil, paidText: "RM 6.00")
        case 2: return .init(startedAt: now.addingTimeInterval(-4_320), paidUntil: nil, endedAt: nil, paidText: nil)
        default: return .init(startedAt: now.addingTimeInterval(-9_120), paidUntil: now.addingTimeInterval(-600), endedAt: now, paidText: "RM 8.50")
        }
    }
    private func island(_ kind: Int) -> some View {
        let now = state(kind)
        return VStack(spacing: 8) {
            HStack(alignment: .center) {
                HStack(spacing: 10) {
                    ParkingTile(ended: now.endedAt != nil, size: 38)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(place.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                        Text(place.detail).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                Spacer()
                ParkingReading(attributes: place, state: now, isStale: kind == 1)
            }
            ParkingDetails(attributes: place, state: now, isStale: kind == 1)
        }
        .padding(20).background(Color.black, in: RoundedRectangle(cornerRadius: 40, style: .continuous)).environment(\.colorScheme, .dark)
    }
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.32, green: 0.45, blue: 0.75), Color(red: 0.93, green: 0.62, blue: 0.55)], startPoint: .top, endPoint: .bottom).ignoresSafeArea()
            VStack(spacing: 10) {
                ForEach(0..<4, id: \.self) { kind in
                    ParkingLockScreenView(attributes: place, state: state(kind), isStale: kind == 1)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                }
                island(0)
            }
            .padding(10)
        }
    }
}

/// Starts the real thing, for a look at the Lock Screen itself.
private struct PreviewActivity: View {
    @State private var words = "starting"
    var body: some View {
        Text(words).task {
            // The app ends every timer the moment it wakes up with nobody signed in, so this one starts after that.
            try? await Task.sleep(for: .seconds(2))
            for old in Activity<ParkingActivityAttributes>.activities { await old.end(nil, dismissalPolicy: .immediate) }
            let now = Date()
            // paid (as usual), over, free, ended, long
            let way: String = UserDefaults.standard.string(forKey: "previewParking") ?? "paid"
            let labels = ParkingActivityAttributes.Labels(parked: tr("已停", "Parked", "Diparkir"), remaining: tr("剩余", "Left", "Baki"), expired: tr("已到期", "Expired", "Tamat"),
                                                          ended: tr("已结束", "Ended", "Tamat"), paidUntil: tr("已付费至", "Paid until", "Dibayar sehingga"))
            let place = ParkingActivityAttributes(sessionID: "p", title: way == "long" ? "Mid Valley Megamall Kuala Lumpur" : way == "free" ? "Taman Tasik Titiwangsa" : "Suria KLCC",
                                                  detail: way == "free" ? "WXY 1234" : way == "long" ? "WXY 1234 · Basement 2 · Zone C · 214" : "WXY 1234 · P2 · Zone C · 214", labels: labels)
            let left: TimeInterval = way.hasPrefix("over") ? -760 : way == "soon" ? 62 : way == "long" ? 9_540 : 2_940
            let until: Date? = way == "free" ? nil : now.addingTimeInterval(left)
            let state = ParkingActivityAttributes.ContentState(startedAt: now.addingTimeInterval(-4_320), paidUntil: until, endedAt: way == "ended" ? now : nil, paidText: way == "free" ? nil : "RM 6.00")
            // "ending" and "late" go the app's own way: a paid time that ends while the timer runs, and one that ended before it starts.
            var session = ParkingSession()
            session.startedAt = now.addingTimeInterval(-4_320); session.name = "Suria KLCC"; session.plate = "WXY 1234"; session.floor = "P2"; session.zone = "Zone C"; session.bay = "214"
            session.paidUntil = now.addingTimeInterval(way == "late" ? -760 : 140); session.paidCents = 600
            let own: Bool = way == "ending" || way == "late"
            let shown: ActivityContent<ParkingActivityAttributes.ContentState> = own ? ParkingLiveActivity.content(for: session) : ActivityContent(state: state, staleDate: way == "overplain" ? nil : until)
            do { _ = try Activity.request(attributes: own ? ParkingLiveActivity.attributes(for: session) : place, content: shown, pushType: nil); words = "started" }
            catch { words = String(describing: error) }
        }
    }
}
