import Foundation
import UserNotifications
import UIKit
import PhotosUI

/// Immutable results used by the ledger screen; never filter or sort from a view body.
struct LedgerTimelineQuery: Hashable {
    let revision: Int
    let month: String
    let search: String
    let filter: LedgerFilter
    let provider: String
    let locale: String
    let timeZone: String

    init(revision: Int, month: Date, search: String, filter: LedgerFilter, provider: String) {
        self.revision = revision; self.month = monthKey(month)
        self.search = search; self.filter = filter; self.provider = provider
        locale = AppLanguage.localeID; timeZone = TimeZone.current.identifier
    }
}

struct LedgerTimelineSnapshot {
    var accountTransfers: [BankTransfer] = []
    var expenses: [Expense] = []
    var transfers: [TNGNotice] = []
    var settlements: [FriendSettlement] = []
    var incomes: [IncomeEntry] = []
    var days: [LedgerDayGroup] = []
    var personal = 0
    var reimbursementOutstanding = 0
    var sources: [String] = []
    var repaymentPreviews: [String: RepaymentPurchasePreview] = [:]
    /// A search's matches in other months, so an entry is found whichever month is on screen.
    var otherMonths: [LedgerOtherMonth] = []
    /// More matched in other months than are listed.
    var otherMonthsLimited = false
    static let otherMonthsShown = 50
    var count: Int { days.reduce(0) { $0 + $1.entries.count } }

    init() {}
    init(ledger: Ledger, month: Date, query: LedgerTimelineQuery) throws {
        expenses = try ledger.filteredEntries(in: month, search: query.search, filter: query.filter)
            .filter { query.provider == "all" || $0.source == query.provider }
        let low: Int? = try optionalMoney(query.filter.minimum), high: Int? = try optionalMoney(query.filter.maximum)
        let source: String = query.filter.source
        // A category holds spending only: transfers, repayments, settlements and income have none, so choosing one hides them.
        let everyKind: Bool = query.filter.category.isEmpty
        let words: String = query.search.trimmingCharacters(in: .whitespacesAndNewlines)
        func inRange(_ cents: Int?) -> Bool {
            guard low != nil || high != nil else { return true }
            guard let cents else { return false }
            return cents >= (low ?? cents) && cents <= (high ?? cents)
        }
        if everyKind {
            transfers = ledger.ledgerTNGTransfers(in: month, search: query.search).filter { notice in
                (query.provider == "all" || notice.provider == query.provider) &&
                    (source.isEmpty || notice.provider == source) && inRange(notice.cents) && query.filter.takes(account: notice.bankAccountID)
            }
        }
        let wantedRepayments = Set(transfers.filter { $0.status == "repayment" }.flatMap { $0.repaymentIDs ?? [] })
        var purchasesByRepayment: [String: Expense] = [:]
        if !wantedRepayments.isEmpty {
            for entry in ledger.expenses {
                for share in entry.shares {
                    for repayment in share.repayments where wantedRepayments.contains(repayment.id) {
                        purchasesByRepayment[repayment.id] = entry
                    }
                }
            }
        }
        let linkedSettlements = Dictionary(ledger.settlements.filter(\.active).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for notice in transfers {
            let entries: [Expense]
            if notice.status == "repayment" {
                entries = (notice.repaymentIDs ?? []).compactMap { purchasesByRepayment[$0] }
            } else if notice.status == "settlement", let id = notice.settlementID, let settlement = linkedSettlements[id] {
                entries = settlement.lines.filter { $0.applied != 0 }.map(\.expense)
            } else { continue }
            repaymentPreviews[notice.id] = RepaymentPurchasePreview.make(entries)
        }
        if everyKind && (query.provider == "all" || query.provider == "手动") {
            // One that moved money through an account is among the transfers above.
            if query.filter.account.isEmpty { settlements = try ledger.ledgerSettlements(in: month, search: query.search, filter: query.filter) }
            // Income added by hand belongs to the manual source.
            if source.isEmpty || source == "手动" {
                incomes = ledger.incomeEntries(in: month, search: query.search).filter { inRange($0.cents) && query.filter.takes(account: $0.bankAccountID) }
            }
        }
        if everyKind {
            let account: String = query.filter.account
            accountTransfers = ledger.bankTransfers.filter { transfer in
                guard account.isEmpty || transfer.fromAccountID == account || transfer.toAccountID == account else { return false }
                let linked = ledger.tngNotices.filter { (transfer.noticeIDs ?? []).contains($0.id) }
                let sourceMatches = query.provider == "all" || (linked.isEmpty && query.provider == "手动") || linked.contains { $0.provider == query.provider }
                let filterMatches = source.isEmpty || (linked.isEmpty && source == "手动") || linked.contains { $0.provider == source }
                let names = ledger.bankAccounts.filter { $0.id == transfer.fromAccountID || $0.id == transfer.toAccountID }.map(\.name).joined(separator: " ")
                guard monthKey(transfer.date) == monthKey(month), sourceMatches, filterMatches, inRange(transfer.cents) else { return false }
                let text: String = names + " " + transfer.note
                return words.isEmpty || text.localizedCaseInsensitiveContains(words) || Ledger.amountMatches(words, transfer.cents)
            }
        }
        let linkedTransferNotices = Set(ledger.bankTransfers.flatMap { $0.noticeIDs ?? [] })
        transfers.removeAll { linkedTransferNotices.contains($0.id) }
        days = LedgerTimelineItem.grouped(expenses: expenses, transfers: transfers, settlements: settlements, incomes: incomes, accountTransfers: accountTransfers,
                                          category: query.filter.category)
        personal = expenses.reduce(0) { $0 + $1.personalSpending(in: query.filter.category) }
        reimbursementOutstanding = expenses.reduce(0) { $0 + ($1.reimbursement?.outstanding ?? 0) }
        sources = ledger.availableSources
        if !query.search.isEmpty {
            let shown: Int = Self.otherMonthsShown
            let wider: [Expense] = try ledger.searchOtherMonths(excluding: month, search: query.search, filter: query.filter, provider: query.provider, limit: shown + 1)
            otherMonthsLimited = wider.count > shown
            otherMonths = LedgerOtherMonth.grouped(Array(wider.prefix(shown)))
        }
    }
}

/// Index the original records and settlement applications once, preserving accounting rules.
struct ExpenseDetailSnapshot {
    let entry: Expense
    let sourceNotices: [TNGNotice]
    let settlements: [FriendSettlement]
    let payableToPayer: Int
    let shareBalances: [String: Int]
}

struct ExpenseCollectionSnapshot {
    let entries: [Expense]
    let paid: Int
    let personal: Int
    init(entries: [Expense] = []) {
        self.entries = entries
        paid = entries.reduce(0) { $0 + $1.paidFromMyAccount }
        personal = entries.reduce(0) { $0 + $1.personalSpending }
    }
}

enum BookkeepingReviewFilter: String, CaseIterable {
    case all, account, purpose, duplicate
    var title: String {
        switch self {
        case .all: return tr("全部待办", "All to review", "Semua untuk semakan")
        case .account: return tr("分配账户", "Assign account", "Tetapkan akaun")
        case .purpose: return tr("确认用途", "Choose purpose", "Pilih tujuan")
        case .duplicate: return tr("核对重复", "Check duplicate", "Semak pendua")
        }
    }
    var symbol: String {
        switch self {
        case .all: return "tray"
        case .account: return "creditcard"
        case .purpose: return "arrow.left.arrow.right"
        case .duplicate: return "doc.on.doc"
        }
    }
}

struct BookkeepingReviewItem: Identifiable {
    enum Record { case notice(TNGNotice), expense(Expense) }
    let record: Record
    let reason: BookkeepingReviewFilter
    var id: String { switch record { case .notice(let n): return "notice:" + n.id; case .expense(let e): return "expense:" + e.id } }
    var date: Date { switch record { case .notice(let n): return n.date; case .expense(let e): return e.date } }
    var title: String { switch record { case .notice(let n): return n.party ?? n.provider; case .expense(let e): return e.displayName } }
    var cents: Int? { switch record { case .notice(let n): return n.cents; case .expense(let e): return e.cents } }
    /// It stands in the ledger already and only its account is missing, which the Accounts tab asks about.
    var isRecorded: Bool {
        switch record {
        case .expense: return true
        case .notice(let notice): return notice.status == "recorded" && notice.expenseID != nil
        }
    }
    func isDismissed(in ledger: Ledger) -> Bool {
        if ledger.dismissedReviewItems.contains(id) { return true }
        if case .notice(let notice) = record, let expenseID = notice.expenseID {
            return ledger.dismissedReviewItems.contains("expense:" + expenseID)
        }
        return false
    }
    static func items(in ledger: Ledger, includingDismissed: Bool = false) -> [Self] {
        let expenses = Dictionary(ledger.expenses.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let linked = Set(ledger.tngNotices.compactMap(\.expenseID))
        let transferred = Set(ledger.bankTransfers.flatMap { $0.noticeIDs ?? [] })
        let notices: [Self] = ledger.tngNotices.compactMap { notice in
            if notice.resolution == "refund", let entry = notice.relatedRecordID.flatMap({ expenses[$0] }),
               let refund = entry.refunds?.first(where: { $0.id == notice.relatedRefundID }) {
                return entry.refundAccountID(refund) == nil ? Self(record: .notice(notice), reason: .account) : nil
            }
            guard notice.status != "ignored", notice.resolution == nil, !transferred.contains(notice.id) else { return nil }
            let expense = notice.expenseID.flatMap { expenses[$0] }
            // A friend's payment creates a liability, not a missing debit from my account.
            guard expense?.paidByFriend == nil else { return nil }
            let pending = ["pending", "transfer"].contains(notice.status)
            if pending && notice.possibleDuplicate { return Self(record: .notice(notice), reason: .duplicate) }
            let accountID = expense.map(\.bankAccountID) ?? notice.bankAccountID
            if accountID == nil { return Self(record: .notice(notice), reason: .account) }
            return pending ? Self(record: .notice(notice), reason: .purpose) : nil
        }
        let payments = ledger.expenses.filter {
            !linked.contains($0.id) && $0.paidByFriend == nil && $0.bankAccountID == nil && !["手动", "固定消费"].contains($0.source)
        }.map { Self(record: .expense($0), reason: .account) }
        return (notices + payments).filter { includingDismissed || !$0.isDismissed(in: ledger) }
            .sorted { $0.date == $1.date ? $0.id < $1.id : $0.date < $1.date }
    }
}

extension Ledger {
    mutating func setReviewDismissed(id: String, dismissed: Bool) throws {
        guard let item = BookkeepingReviewItem.items(in: self, includingDismissed: true).first(where: { $0.id == id }) else {
            throw LedgerError.invalid(tr("此事项已处理，请刷新列表。", "This item has been handled. Refresh the list.", "Item ini telah selesai. Muat semula senarai."))
        }
        var keys: Set<String> = [id]
        let expenseID: String?
        switch item.record {
        case .expense(let entry): expenseID = entry.id
        case .notice(let notice): expenseID = notice.expenseID
        }
        if let expenseID {
            keys.insert("expense:" + expenseID)
            keys.formUnion(tngNotices.filter { $0.expenseID == expenseID }.map { "notice:" + $0.id })
        }
        if dismissed { dismissedReviewItems.formUnion(keys) }
        else { dismissedReviewItems.subtract(keys) }
    }
}

struct LedgerNavigationIndex {
    let reviewItems: [BookkeepingReviewItem]
    let friends: [FriendBalance]
    let debts: [FriendDebtItem]
    let notices: [TNGNotice]
    let pendingNotices: [TNGNotice]
    let incomingReviewCount: Int
    let confirmedIncome: Int
    private var debtsByFriend: [String: [FriendDebtItem]] = [:]
    private var noticesByID: [String: TNGNotice] = [:]
    private var noticesByExpense: [String: [TNGNotice]] = [:]
    private var settlementsByID: [String: FriendSettlement] = [:]
    private var settlementsByFriend: [String: [FriendSettlement]] = [:]
    private var expenses: [String: Expense] = [:]
    private var linked: [String: [FriendSettlement]] = [:]
    private var applied: [String: Int] = [:]

    init(ledger: Ledger) {
        // Nothing both waits here and stands in the ledger.
        reviewItems = BookkeepingReviewItem.items(in: ledger).filter { !$0.isRecorded }
        let debtItems = ledger.friendDebtItems
        var groupedDebts: [String: [FriendDebtItem]] = [:]
        var balances: [String: FriendBalance] = [:]
        for item in debtItems {
            let key = friendKey(item.friend)
            groupedDebts[key, default: []].append(item)
            var balance = balances[key] ?? FriendBalance(id: key, name: item.friend)
            balance.owed += max(0, item.balance); balance.payable += max(0, -item.balance); balance.count += 1
            balances[key] = balance
        }
        let orderedNotices = ledger.tngNotices.sorted { $0.date == $1.date ? $0.id < $1.id : $0.date > $1.date }
        debts = debtItems
        friends = balances.values.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        notices = orderedNotices
        pendingNotices = orderedNotices.filter { ($0.status == "pending" || $0.status == "transfer") &&
            !BookkeepingReviewItem(record: .notice($0), reason: .purpose).isDismissed(in: ledger) }
        incomingReviewCount = pendingNotices.filter { $0.kind == "incoming" && $0.status == "pending" }.count
        confirmedIncome = orderedNotices.reduce(0) { $0 + $1.confirmedIncomeCents }
        debtsByFriend = groupedDebts
        for notice in orderedNotices {
            noticesByID[notice.id] = notice
            if let expenseID = notice.expenseID ?? (notice.resolution == "duplicate" ? notice.relatedRecordID : nil) { noticesByExpense[expenseID, default: []].append(notice) }
        }
        for entry in ledger.expenses { expenses[entry.id] = entry }
        for record in ledger.settlements {
            settlementsByID[record.id] = record
            settlementsByFriend[record.friend, default: []].append(record)
            for expenseID in Set(record.lines.map { $0.expense.id }) {
                linked[expenseID, default: []].append(record)
            }
            if record.active {
                for line in record.lines { applied[line.id, default: 0] += line.applied }
            }
        }
        for key in settlementsByFriend.keys {
            settlementsByFriend[key]?.sort { $0.date == $1.date ? $0.id < $1.id : $0.date > $1.date }
        }
    }
    func expense(id: String) -> Expense? { expenses[id] }
    func settlement(id: String) -> FriendSettlement? { settlementsByID[id] }
    func settlements(friend: String) -> [FriendSettlement] { settlementsByFriend[friendKey(friend)] ?? [] }
    func debts(friend: String) -> [FriendDebtItem] { debtsByFriend[friendKey(friend)] ?? [] }
    func notice(id: String) -> TNGNotice? { noticesByID[id] }
    func detail(id: String) -> ExpenseDetailSnapshot? {
        guard let entry = expenses[id] else { return nil }
        let balances = Dictionary(entry.shares.map { share in
            (share.id, entry.paidByFriend == nil ? share.owed - (applied[FriendDebtItem.key(id, share.id)] ?? 0) : 0)
        }, uniquingKeysWith: { first, _ in first })
        return ExpenseDetailSnapshot(entry: entry, sourceNotices: noticesByExpense[id] ?? [], settlements: linked[id] ?? [],
            payableToPayer: entry.paidByFriend == nil ? 0 : max(0, entry.owingToPayer + (applied[FriendDebtItem.key(id, nil)] ?? 0)),
            shareBalances: balances)
    }
}

/// Pure display work runs independently of the storage actor and the main actor.
actor LedgerProjectionWorker {
    private var timelines: [LedgerTimelineQuery: LedgerTimelineSnapshot] = [:]
    private var overviews: [LedgerTimelineQuery: OverviewSnapshot] = [:]
    private var indexedSignature: Data?
    private var navigationIndex: LedgerNavigationIndex?
    private(set) var timelineBuildCount = 0
    private(set) var overviewBuildCount = 0
    func entries(ledger: Ledger, month: Date?, tag: String?, friend: String?) throws -> ExpenseCollectionSnapshot {
        try Task.checkCancellation()
        let interval = month.flatMap { Calendar(identifier: .gregorian).dateInterval(of: .month, for: $0) }
        let tagKey = tag.map(friendKey), friendID = friend.map(friendKey)
        let result = ledger.expenses.filter { entry in
            if let interval, !(entry.date >= interval.start && entry.date < interval.end) { return false }
            if let tagKey, !(entry.tags ?? []).contains(where: { friendKey($0) == tagKey }) { return false }
            if let friendID, !entry.shares.contains(where: { friendKey($0.name) == friendID }) { return false }
            return true
        }.sorted { $0.date == $1.date ? $0.id < $1.id : $0.date > $1.date }
        try Task.checkCancellation()
        return ExpenseCollectionSnapshot(entries: result)
    }
    func upcoming(ledger: Ledger, month: Date) throws -> [PlannedCharge] {
        try Task.checkCancellation()
        let result = ledger.upcoming(in: month)
        try Task.checkCancellation()
        return result
    }
    func statement(ledger: Ledger, friend: String, month: Date?) throws -> String {
        try Task.checkCancellation()
        let result = ledger.friendStatement(key: friend, month: month)
        try Task.checkCancellation()
        return result
    }
    func friendSpending(ledger: Ledger, friend: String, month: Date?) throws -> FriendSpending {
        try Task.checkCancellation()
        let result = ledger.friendSpending(friend: friend, month: month)
        try Task.checkCancellation()
        return result
    }
    func csv(ledger: Ledger, month: Date?, splits: Bool) throws -> Data {
        try Task.checkCancellation()
        let result = ledger.csv(month: month, splits: splits)
        try Task.checkCancellation()
        return result
    }

    func overview(ledger: Ledger, month: Date, query: LedgerTimelineQuery) throws -> OverviewSnapshot {
        try Task.checkCancellation()
        guard query.month == monthKey(month), query.timeZone == TimeZone.current.identifier,
              query.locale == AppLanguage.localeID else { throw CancellationError() }
        if let cached = overviews[query] { return cached }
        let snapshot = OverviewSnapshot(ledger: ledger, month: month)
        try Task.checkCancellation()
        overviews = overviews.filter { $0.key.revision == query.revision }
        if overviews.count >= 6 { overviews.removeAll(keepingCapacity: true) }
        overviews[query] = snapshot
        overviewBuildCount += 1
        return snapshot
    }

    /// Personal spending for each of `months` (oldest first), in one pass over the ledger.
    /// Same totals as the overview snapshot's `personal`, which the selected month shows.
    func spendingTrend(ledger: Ledger, months: [Date]) throws -> [Int] {
        try Task.checkCancellation()
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let intervals = months.compactMap { calendar.dateInterval(of: .month, for: $0) }
        guard intervals.count == months.count, let first = intervals.first?.start,
              let last = intervals.map(\.end).max() else { return [] }
        var totals = Array(repeating: 0, count: intervals.count)
        for entry in ledger.expenses where entry.date >= first && entry.date < last {
            guard let index = intervals.firstIndex(where: { entry.date >= $0.start && entry.date < $0.end }) else { continue }
            totals[index] += entry.personalSpending
        }
        try Task.checkCancellation()
        return totals
    }

    func index(ledger: Ledger, signature: Data) throws -> LedgerNavigationIndex {
        try Task.checkCancellation()
        if indexedSignature == signature, let navigationIndex { return navigationIndex }
        let index = LedgerNavigationIndex(ledger: ledger)
        try Task.checkCancellation()
        indexedSignature = signature; navigationIndex = index
        return index
    }
    func timeline(ledger: Ledger, month: Date, query: LedgerTimelineQuery) throws -> LedgerTimelineSnapshot {
        try Task.checkCancellation()
        guard query.month == monthKey(month), query.locale == AppLanguage.localeID,
              query.timeZone == TimeZone.current.identifier else { throw CancellationError() }
        if let cached = timelines[query] { return cached }
        let snapshot = try LedgerTimelineSnapshot(ledger: ledger, month: month, query: query)
        try Task.checkCancellation()
        // Old ledger revisions must never supply rows after an edit or restore.
        timelines = timelines.filter { $0.key.revision == query.revision }
        if timelines.count >= 6 { timelines.removeAll(keepingCapacity: true) }
        timelines[query] = snapshot
        timelineBuildCount += 1
        return snapshot
    }
}

/// Compute each expense's split/refund allocation once per overview snapshot.
struct OverviewSnapshot {
    var entries: [Expense] = []
    var personal = 0
    var reimbursementClaimed = 0
    var reimbursementOutstanding = 0
    var paid = 0
    var refunded = 0
    var incoming = 0
    var owed = 0
    var categoryTotals: [String: Int] = [:]
    var recent: [Expense] { Array(entries.prefix(3)) }
    /// The spending of its first days only, to set beside a month that has got no further yet.
    func spending(firstDays days: Int, of month: Date, calendar: Calendar = .app) -> (personal: Int, categories: [String: Int]) {
        guard let interval = calendar.dateInterval(of: .month, for: month),
              let end = calendar.date(byAdding: .day, value: days, to: interval.start) else { return (personal, categoryTotals) }
        var total = 0
        var categories: [String: Int] = [:]
        for entry in entries where entry.date < end {
            total += entry.personalSpending
            for (category, amount) in entry.categoryDistribution(total: entry.personalSpending) { categories[category, default: 0] += amount }
        }
        return (total, categories)
    }

    init() {}

    init(ledger: Ledger, month: Date, timeZone: TimeZone = .current) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        guard let interval = calendar.dateInterval(of: .month, for: month) else { return }
        for entry in ledger.expenses {
            guard entry.date >= interval.start && entry.date < interval.end else { continue }
            entries.append(entry)
            personal += entry.personalSpending
            reimbursementClaimed += entry.reimbursement?.cents ?? 0
            reimbursementOutstanding += entry.reimbursement?.outstanding ?? 0
            paid += entry.paidFromMyAccount
            refunded += entry.refunded
            for (category, amount) in entry.categoryDistribution(total: entry.personalSpending) {
                categoryTotals[category, default: 0] += amount
            }
        }
        entries.sort { $0.date == $1.date ? $0.id < $1.id : $0.date > $1.date }
        owed = ledger.friendBalances.reduce(0) { $0 + $1.owed }
        for notice in ledger.tngNotices where notice.kind == "incoming" && notice.status != "ignored"
            && (!notice.possibleDuplicate || notice.status != "pending")
            && notice.date >= interval.start && notice.date < interval.end {
            incoming += notice.cents ?? 0
        }
    }
}
