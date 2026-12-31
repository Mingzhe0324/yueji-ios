import Foundation
import UserNotifications
import UIKit
import PhotosUI

struct RefundRecord: Codable, Identifiable, Equatable {
    var id = UUID().uuidString
    var cents: Int
    var date: Date
    var personalCents: Int
    var shares: [String: Int]
    var receivedByMe: Bool? = nil // Legacy/nil: refund returned to the original payer.
    var bankAccountID: String? = nil // Explicit destination; nil retains the original-payer rule.
}

extension Expense {
    /// I paid it, and nobody said from which account, so no balance counts it. Payments from notifications wait in the inbox instead.
    var lacksAccount: Bool {
        paidByFriend == nil && bankAccountID == nil && (source == "手动" || source == "固定消费")
    }
    func refundAccountID(_ refund: RefundRecord) -> String? {
        guard refund.receivedByMe != false,
              paidByFriend == nil || refund.receivedByMe == true else { return nil }
        return refund.bankAccountID ?? (paidByFriend == nil ? bankAccountID : nil)
    }
}

struct FriendBalance: Identifiable {
    let id: String; var name: String; var owed: Int = 0; var payable: Int = 0; var count: Int = 0
}

struct IncomingRepaymentLine: Identifiable, Equatable {
    var id: String { expense.id + "|" + shareID }
    let expense: Expense
    let shareID: String
    let before: Int
    let applied: Int
}

extension Ledger {
    /// The picker, preview and writer must use the same date and outstanding balance.
    func incomingRepaymentCapacity(_ item: FriendDebtItem) -> Int {
        guard let share = item.expense.shares.first(where: { $0.id == item.shareID }) else { return 0 }
        // Previously settled entries need their original settlement retained, not a new receipt.
        if hasActiveSettlement(expenseID: item.expense.id) { return max(0, item.balance) }
        return max(0, min(share.cents - share.repaid, item.balance + share.refunded))
    }
    func incomingRepaymentItems(friend: String, date: Date, includeRefunded: Bool = false) -> [FriendDebtItem] {
        let key = friendKey(friend)
        return friendDebtItems.filter {
            friendKey($0.friend) == key && $0.expense.paidByFriend == nil
            && (includeRefunded ? incomingRepaymentCapacity($0) > 0 : $0.balance > 0)
            && Calendar.app.startOfDay(for: $0.expense.date) <= date
        }
    }
    /// The debts this money most likely repays: one of exactly this amount, otherwise the oldest until it is used up.
    /// Only a suggestion; the person sees it ticked and confirms.
    func suggestedRepaymentDebts(friend: String, cents: Int, date: Date) -> Set<String> {
        guard cents > 0, !friend.isEmpty else { return [] }
        let open: [FriendDebtItem] = incomingRepaymentItems(friend: friend, date: date).sorted { $0.expense.date < $1.expense.date }
        if let exact = open.first(where: { $0.balance == cents }) { return [exact.expense.id] }
        var chosen = Set<String>()
        var left: Int = cents
        for item in open where left > 0 {
            chosen.insert(item.expense.id)
            left -= item.balance
        }
        return chosen
    }
    /// What a repayment pays back when there is nothing left to ask: the friend is owed nothing, and what they owe takes
    /// all of the money. Empty otherwise; then the page that links the money decides.
    func clearRepayment(friend: String, cents: Int, date: Date) -> [IncomingRepaymentLine] {
        let key: String = friendKey(friend)
        guard cents > 0, !key.isEmpty else { return [] }
        let between: [FriendDebtItem] = friendDebtItems.filter { friendKey($0.friend) == key && $0.balance != 0 }
        guard !between.isEmpty, between.allSatisfy({ $0.balance > 0 }) else { return [] }
        let chosen: Set<String> = suggestedRepaymentDebts(friend: key, cents: cents, date: date)
        guard !chosen.isEmpty, let lines = try? previewIncomingRepayment(friend: key, cents: cents, date: date, selected: chosen) else { return [] }
        let paid: Int = lines.reduce(0) { $0 + $1.applied }
        guard paid == cents, lines.allSatisfy({ $0.applied > 0 && $0.applied <= $0.before }) else { return [] }
        return lines
    }
    func incomingRepaymentRounding(friend: String, cents: Int, date: Date, selected: Set<String>) throws -> Int {
        let balance = incomingRepaymentItems(friend: friend, date: date, includeRefunded: true).filter { selected.contains($0.expense.id) }.reduce(0) { $0 + incomingRepaymentCapacity($1) }
        let excess = cents - balance
        guard balance > 0, (1...100).contains(excess) else { throw LedgerError.invalid("Excess repayment rounding must be between RM0.01 and RM1.00.") }
        var preview = self
        try preview.batchRepay(friend: friend, cents: balance, date: date, selectedExpenseIDs: selected)
        return excess
    }
    func previewIncomingRepayment(friend: String, cents: Int, date: Date, selected: Set<String>) throws -> [IncomingRepaymentLine] {
        var preview = self
        try preview.batchRepay(friend: friend, cents: cents, date: date, selectedExpenseIDs: selected)
        let changed = Dictionary(uniqueKeysWithValues: preview.expenses.map { ($0.id, $0) })
        return expenses.filter { selected.contains($0.id) }.sorted { $0.date == $1.date ? $0.id < $1.id : $0.date < $1.date }.flatMap { entry in
            entry.shares.compactMap { share -> IncomingRepaymentLine? in
                guard friendKey(share.name) == friendKey(friend), let updated = changed[entry.id]?.shares.first(where: { $0.id == share.id }) else { return nil }
                return IncomingRepaymentLine(expense: entry, shareID: share.id, before: outstanding(expense: entry, share: share), applied: updated.repaid - share.repaid)
            }
        }
    }
}

// Integer proportional allocation with deterministic remainder assignment and exact sum.
func allocateRefund(_ cents: Int, capacities: [Int]) throws -> [Int] {
    guard cents > 0, !capacities.isEmpty, capacities.count <= 101,
          capacities.allSatisfy({ $0 >= 0 && $0 <= 10_000_000_000 }) else { throw LedgerError.invalid("交易金额或日期无效。") }
    let total = capacities.reduce(0, +)
    guard cents <= total else { throw reviewError("退款超过可退金额。", "Refund exceeds remaining amount.", "Bayaran balik melebihi baki amaun.") }
    // Decimal avoids Int64 multiplication overflow on imported large values.
    var parts = capacities.map { cap -> Int in
        var raw = Decimal(cents) * Decimal(cap) / Decimal(total); var rounded = Decimal()
        NSDecimalRound(&rounded, &raw, 0, .down); return NSDecimalNumber(decimal: rounded).intValue
    }
    var remainder = cents - parts.reduce(0, +)
    for i in parts.indices where remainder > 0 && parts[i] < capacities[i] { parts[i] += 1; remainder -= 1 }
    return parts
}

func validateRefunds(_ e: Expense) throws {
    let refunds = e.refunds ?? []
    guard refunds.count <= 10_000, Set(refunds.map(\.id)).count == refunds.count else { throw LedgerError.invalid("账本格式或版本无效。") }
    for r in refunds {
        guard r.receivedByMe != false || e.paidByFriend != nil else { throw settlementError("请核对退款收款人。", "Check who received the refund.", "Semak penerima bayaran balik.") }
        guard r.bankAccountID == nil || (e.paidByFriend == nil || r.receivedByMe == true) else { throw LedgerError.invalid("Refund account must belong to the recipient") }
        guard r.cents > 0, r.cents <= e.cents, r.personalCents >= 0, r.personalCents <= r.cents,
              r.shares.count <= e.shares.count, r.shares.allSatisfy({ key, value in value >= 0 && value <= r.cents && e.shares.contains(where: { $0.id == key }) }),
              r.personalCents + r.shares.values.reduce(0, +) == r.cents,
              r.date >= Calendar.app.startOfDay(for: e.date), r.date.timeIntervalSince1970.isFinite else { throw reviewError("退款资料无效。", "Invalid refund details.", "Butiran bayaran balik tidak sah.") }
    }
    guard e.refunded <= e.cents else { throw LedgerError.invalid("付款或分账数据无效。") }
    for s in e.shares {
        guard s.refunded >= 0, s.refunded <= s.cents, s.refunded == refunds.reduce(0, { $0 + ($1.shares[s.id] ?? 0) }) else { throw LedgerError.invalid("付款或分账数据无效。") }
    }
}

extension Ledger {
    mutating func addRefund(expenseID: String, cents: Int, date: Date, custom: [String: Int]? = nil, receivedByMe: Bool? = nil, bankAccountID: String? = nil) throws {
        guard settlements.filter({ $0.active && $0.lines.contains { $0.expense.id == expenseID && $0.applied != 0 } })
            .allSatisfy({ Calendar.app.startOfDay(for: $0.date) <= date }) else {
            throw reviewError("退款日期不能早于已有结算。", "Refund date cannot precede existing settlements.", "Tarikh pulangan tidak boleh mendahului penyelesaian sedia ada.")
        }
        guard let i = expenses.firstIndex(where: { $0.id == expenseID }), date <= Date(), date >= Calendar.app.startOfDay(for: expenses[i].date) else { throw LedgerError.invalid("交易金额或日期无效。") }
        let e = expenses[i]
        guard bankAccountID == nil || (bankAccounts.contains { $0.id == bankAccountID } && (e.paidByFriend == nil || receivedByMe == true)) else {
            throw reviewError("请核对退款收款人和收款账户。", "Check the refund recipient and receiving account.", "Semak penerima dan akaun penerima bayaran balik.")
        }
        let allocation: [Int]
        if let custom {
            let keys = ["owner"] + e.shares.map(\.id)
            let capacities = [e.personal] + e.shares.map { $0.cents - $0.refunded }
            guard custom.keys.allSatisfy({ keys.contains($0) }), cents > 0 else { throw LedgerError.invalid("付款或分账数据无效。") }
            let values = keys.map { custom[$0] ?? 0 }
            guard zip(values, capacities).allSatisfy({ $0.0 >= 0 && $0.0 <= $0.1 }), values.reduce(0, +) == cents else {
                throw reviewError("分配合计必须等于退款金额，且不能超过各人的可退份额。", "Allocation must equal the refund and stay within each person's remaining share.", "Jumlah agihan mesti sama dengan bayaran balik dan tidak melebihi baki bahagian setiap orang.")
            }
            allocation = values
        } else {
            allocation = try allocateRefund(cents, capacities: [e.personal] + e.shares.map { $0.cents - $0.refunded })
        }
        var amounts: [String: Int] = [:]
        for j in e.shares.indices { amounts[e.shares[j].id] = allocation[j + 1] }
        let record = RefundRecord(cents: cents, date: date, personalCents: allocation[0], shares: amounts, receivedByMe: receivedByMe, bankAccountID: bankAccountID)
        var next = e
        next.refunds = (e.refunds ?? []) + [record]
        for j in e.shares.indices { next.shares[j].refundCents = e.shares[j].refunded + allocation[j + 1] }
        try next.validateReimbursement()
        var copy = self
        copy.expenses[i] = next
        self = try copy.validated()
    }
    mutating func removeRefund(expenseID: String, refundID: String) throws {
        guard let i = expenses.firstIndex(where: { $0.id == expenseID }), let r = expenses[i].refunds?.first(where: { $0.id == refundID }) else { return }
        var next = self
        next.expenses[i].refunds?.removeAll { $0.id == refundID }
        for j in next.expenses[i].shares.indices { next.expenses[i].shares[j].refundCents = next.expenses[i].shares[j].refunded - (r.shares[next.expenses[i].shares[j].id] ?? 0) }
        _ = try next.validated(); self = next
    }
    mutating func returnToFriend(expenseID: String, shareID: String, cents: Int, date: Date) throws {
        guard let i = expenses.firstIndex(where: { $0.id == expenseID }), let j = expenses[i].shares.firstIndex(where: { $0.id == shareID }),
              expenses[i].paidByFriend == nil, cents > 0, cents <= -outstanding(expense: expenses[i], share: expenses[i].shares[j]), date <= Date(),
              date >= ((expenses[i].refunds ?? []).map(\.date).max() ?? expenses[i].date) else { throw LedgerError.invalid("请检查还款金额和日期。") }
        expenses[i].shares[j].returns = (expenses[i].shares[j].returns ?? []) + [Repayment(cents: cents, date: date)]
    }
    var friendBalances: [FriendBalance] {
        var result: [String: FriendBalance] = [:]
        for item in friendDebtItems {
            let key = friendKey(item.friend)
            var b = result[key] ?? FriendBalance(id: key, name: item.friend)
            b.owed += max(0, item.balance); b.payable += max(0, -item.balance); b.count += 1; result[key] = b
        }
        return result.values.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
    mutating func batchRepay(friend: String, cents: Int, date: Date, selectedExpenseIDs: Set<String>? = nil) throws {
        let key = friendKey(friend)
        guard cents > 0 else { throw reviewError("请输入大于零的还款金额。", "Enter a positive repayment amount.", "Masukkan amaun bayaran balik positif.") }
        guard Calendar.app.startOfDay(for: date) <= Calendar.app.startOfDay(for: Date()) else { throw reviewError("收款日期不能在未来。", "Receipt date cannot be in the future.", "Tarikh penerimaan tidak boleh pada masa depan.") }
        let indices = expenses.indices.sorted { expenses[$0].date == expenses[$1].date ? expenses[$0].id < expenses[$1].id : expenses[$0].date < expenses[$1].date }
        let eligibleItems = incomingRepaymentItems(friend: key, date: date, includeRefunded: selectedExpenseIDs != nil)
        let eligibleIDs = Set(eligibleItems.map(\.id))
        let capacities = Dictionary(uniqueKeysWithValues: eligibleItems.map { ($0.id, selectedExpenseIDs == nil ? max(0, $0.balance) : incomingRepaymentCapacity($0)) })
        let eligible = indices.flatMap { i in expenses[i].shares.indices.compactMap { j -> (Int, Int)? in
            (selectedExpenseIDs == nil || selectedExpenseIDs!.contains(expenses[i].id)) && eligibleIDs.contains(FriendDebtItem.key(expenses[i].id, expenses[i].shares[j].id)) ? (i, j) : nil
        } }
        if let selectedExpenseIDs {
            if expenses.contains(where: { selectedExpenseIDs.contains($0.id) && Calendar.app.startOfDay(for: $0.date) > date }) {
                throw reviewError("所选账目晚于收款日期，请核对实际收款日期或取消选择该账目。", "A selected expense is after the receipt date. Check the actual receipt date or deselect that expense.", "Belanja dipilih selepas tarikh penerimaan. Semak tarikh sebenar atau nyahpilih belanja itu.")
            }
            guard !selectedExpenseIDs.isEmpty, selectedExpenseIDs == Set(eligible.map { expenses[$0.0].id }) else {
                throw reviewError("所选欠款已改变，请重新选择。", "Selected debts changed. Select them again.", "Hutang dipilih telah berubah. Pilih semula.")
            }
        }
        let available = eligible.reduce(0) { $0 + (capacities[FriendDebtItem.key(expenses[$1.0].id, expenses[$1.0].shares[$1.1].id)] ?? 0) }
        guard cents <= available else {
            throw reviewError("此收款日期可偿还的欠款只有 " + money(available) + "。请检查消费日期；还款不能早于消费。可在下方编辑原账目。", "Only " + money(available) + " is repayable on this date. Check expense dates; repayment cannot precede spending. Edit the original entry below.", "Hanya " + money(available) + " boleh dibayar pada tarikh ini. Semak tarikh belanja; bayaran balik tidak boleh mendahului belanja. Edit rekod asal di bawah.")
        }
        var remaining = cents; let batch = UUID().uuidString
        // Apply to selected outstanding debts first. Only explicitly selected refunded
        // purchases may receive the remainder, creating a linked amount due back.
        for refundPass in [false, true] {
            for (i, j) in eligible where remaining > 0 {
                let balance = outstanding(expense: expenses[i], share: expenses[i].shares[j])
                let id = FriendDebtItem.key(expenses[i].id, expenses[i].shares[j].id)
                let applied = expenses[i].shares[j].repayments.filter { $0.batchID == batch }.reduce(0) { $0 + $1.cents }
                let capacity = refundPass ? max(0, (capacities[id] ?? 0) - applied) : max(0, balance)
                let part = min(remaining, capacity)
                if part > 0 {
                    expenses[i].shares[j].repayments.append(Repayment(cents: part, date: date, batchID: batch))
                    remaining -= part
                }
            }
        }
    }
    /// Possible duplicates, the newest `limit` first, so a long history never hides a recent one. With `since`, only
    /// pairs whose later entry is from then on.
    func duplicatePairs(limit: Int = 200, since: Date? = nil) -> [DuplicatePair] {
        // A pair is at most a day apart, so earlier entries can't be part of one that matters.
        let earliest: Date = since.map { $0.addingTimeInterval(-86_400) } ?? .distantPast
        // Compare within same original-currency amount bucket; no O(n²) full-ledger scan.
        let groups = Dictionary(grouping: expenses.filter { $0.date >= earliest }) { e in "\(e.foreign?.currency ?? "MYR")|\(e.foreign?.minor ?? e.cents)" }
        var pairs: [DuplicatePair] = []
        for key in groups.keys.sorted() {
            let items = groups[key]!.sorted { $0.date < $1.date }
            for i in items.indices {
                for j in (i + 1)..<items.count {
                    let a = items[i], b = items[j]
                    if b.date.timeIntervalSince(a.date) > 86400 { break }
                    let sameName = friendKey(a.merchant) == friendKey(b.merchant)
                    let crossSource = a.source != b.source && Calendar.app.isDate(a.date, inSameDayAs: b.date)
                    guard sameName || crossSource else { continue }
                    let pair = DuplicatePair(first: a, second: b)
                    if !dismissedDuplicates.contains(pair.id) { pairs.append(pair) }
                }
            }
        }
        // An entry a schedule added and a real payment from its merchant in the same billing
        // period that weren't matched for sure: the user decides if they're one payment.
        for scheduled in expenses where scheduled.source == "固定消费" {
            guard let key = scheduled.recurringKey, let rule = recurring.first(where: { $0.owns(key) }) else { continue }
            for payment in expenses where payment.canRenew && rule.merchantMatch(payment) != .none {
                guard let amount = rule.paymentMinor(payment), rule.amountNear(amount) else { continue }
                let c = rule.calendar
                let days = c.dateComponents([.day], from: c.startOfDay(for: scheduled.date), to: c.startOfDay(for: payment.date)).day ?? .max
                let pair = DuplicatePair(first: scheduled, second: payment)
                if rule.cycle.paymentWindow.contains(days), !dismissedDuplicates.contains(pair.id), !pairs.contains(where: { $0.id == pair.id }) {
                    pairs.append(pair)
                }
            }
        }
        func latest(_ pair: DuplicatePair) -> Date { max(pair.first.date, pair.second.date) }
        if let since { pairs.removeAll { latest($0) < since } }
        pairs.sort { (a: DuplicatePair, b: DuplicatePair) -> Bool in
            let left: Date = latest(a)
            let right: Date = latest(b)
            return left != right ? left > right : a.id < b.id
        }
        return Array(pairs.prefix(limit))
    }
    mutating func logAutomation(source: String, outcome: String, detail: String = "") {
        automationEvents.insert(AutomationEvent(source: source, outcome: outcome, detail: String(detail.prefix(2000))), at: 0)
        automationEvents = Array(automationEvents.prefix(100))
    }
}

struct FriendSpending {
    var net = 0
    var refunds = 0
    var owed = 0
    var payable = 0
    var categories: [String: Int] = [:]
}

extension Ledger {
    func friendSpending(friend: String, month: Date? = nil) -> FriendSpending {
        let key = friendKey(friend)
        var result = FriendSpending()
        for e in expenses where month == nil || monthKey(e.date) == monthKey(month!) {
            for s in e.shares where friendKey(s.name) == key {
                let net = s.cents - s.refunded
                if !e.isLoan { result.net += net; result.refunds += s.refunded }
                if e.paidByFriend == nil {
                    let balance = outstanding(expense: e, share: s)
                    result.owed += max(0, balance); result.payable += max(0, -balance)
                }
                if !e.isLoan {
                    for (category, amount) in e.categoryDistribution(total: net, friend: s.name) { result.categories[category, default: 0] += amount }
                }
            }
        }
        for item in friendDebtItems where item.shareID == nil && friendKey(item.friend) == key && (month == nil || monthKey(item.expense.date) == monthKey(month!)) {
            result.owed += max(0, item.balance); result.payable += max(0, -item.balance)
        }
        return result
    }
}

extension Ledger {
    func friendStatement(key: String, month: Date?) -> String {
        let key = friendKey(key)
        let items = friendDebtItems.filter {
            friendKey($0.friend) == key && (month == nil || monthKey($0.expense.date) == monthKey(month!))
        }
        let name = items.first?.friend ?? key
        let net = items.reduce(0) { $0 + $1.balance }
        let summary: String
        if net > 0 { summary = tr("相抵后，你还需付我：", "After offsetting, you owe me: ", "Selepas tolakan, anda perlu bayar saya: ") + money(net) }
        else if net < 0 { summary = tr("相抵后，我还需付你：", "After offsetting, I owe you: ", "Selepas tolakan, saya perlu bayar anda: ") + money(-net) }
        else if items.contains(where: { $0.balance != 0 }) { summary = tr("双方欠款相抵后，无需转账", "No transfer needed after offsetting mutual debts", "Tiada pindahan diperlukan selepas tolakan hutang bersama") }
        else { summary = tr("双方已结清", "Nothing left to pay", "Tiada baki perlu dibayar") }
        var lines = [tr("月记 · 分账账单", "YueJi · Shared bill", "YueJi · Bil bersama"), name,
                     month.map { $0.appFormatted(.dateTime.year().month(.wide)) } ?? tr("全部月份", "All months", "Semua bulan"), "", summary]
        for item in items {
            let entry = item.expense
            lines.append("\n" + dateLabel(entry.date) + " · " + entry.displayName)
            if let share = entry.shares.first(where: { $0.id == item.shareID }) {
                lines.append(tr("你的份额：", "Your share: ", "Bahagian anda: ") + money(share.cents - share.refunded))
                if share.refunded > 0 {
                    lines.append(tr("已扣除退款：", "Refund deducted: ", "Pulangan ditolak: ") + money(share.refunded))
                }
            } else {
                lines.append(tr("你代付，我的份额：", "You paid; my share: ", "Anda bayar; bahagian saya: ") + money(entry.personal))
            }
            if item.balance > 0 { lines.append(tr("你还需付我：", "You still owe me: ", "Anda masih perlu bayar saya: ") + money(item.balance)) }
            else if item.balance < 0 { lines.append(tr("我还需付你：", "I still owe you: ", "Saya masih perlu bayar anda: ") + money(-item.balance)) }
            else { lines.append(tr("已结清", "Settled", "Selesai")) }
        }
        if month != nil {
            lines.append("\n" + tr("仅含本月消费，余额已计入后续还款和退款。", "This month's purchases only; balances include subsequent repayments and refunds.", "Pembelian bulan ini sahaja; baki termasuk bayaran dan pulangan berikutnya."))
        }
        return lines.joined(separator: "\n")
    }
}
