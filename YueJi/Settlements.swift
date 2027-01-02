import Foundation

/// Portions of one real receipt. The receipt remains the only incoming cash movement.
struct ReceiptPart: Codable, Identifiable, Equatable {
    var id = UUID().uuidString
    var purpose: String
    var cents: Int
    var person: String = ""
    var expenseID: String? = nil
    var repaymentIDs: [String] = []
    /// For my own cash paid in with the rest: the account it came out of.
    var accountID: String? = nil
}

struct ReceiptCreditUse: Codable, Identifiable, Equatable {
    var id = UUID().uuidString
    var partID: String
    var cents: Int
    var date: Date
    var expenseID: String? = nil
    var repaymentIDs: [String] = []
    var returnNoticeID: String? = nil
}

extension TNGNotice {
    var allocatedIncome: Int { (receiptParts ?? []).filter { $0.purpose == "income" }.reduce(0) { $0 + $1.cents } }
    func creditRemaining(_ part: ReceiptPart) -> Int {
        part.cents - (creditUses ?? []).filter { $0.partID == part.id }.reduce(0) { $0 + $1.cents }
    }
}

extension Ledger {
    /// Re-check unresolved imports against current entries and saved account mappings.
    /// Amount-only matches remain review items; they never delete an entry or move money.
    mutating func auditAutomaticBookkeeping() throws -> Int {
        var copy = self
        for i in copy.tngNotices.indices {
            let notice = copy.tngNotices[i]
            guard notice.status == "pending", notice.resolution == nil,
                  notice.settlementID == nil, notice.expenseID == nil, notice.expectedRefundExpenseID == nil,
                  !copy.dismissedReviewItems.contains("notice:" + notice.id) else { continue }
            let receiptMatch = !duplicateNoticeCandidates(notice).isEmpty
            let expenseMatch = notice.kind == "payment" && !duplicateExpenseCandidates(cents: notice.cents ?? 0, date: notice.date, accountID: notice.bankAccountID).isEmpty
            if receiptMatch || expenseMatch { copy.tngNotices[i].possibleDuplicate = true }
        }
        _ = try copy.reconcileAutomaticAccounts()
        self = try copy.validated()
        return BookkeepingReviewItem.items(in: self).filter { !$0.isRecorded }.count
    }

    mutating func trackExpectedRefund(noticeID: String, expenseID: String?) throws {
        guard let i = tngNotices.firstIndex(where: { $0.id == noticeID }), ["incoming", "unknown"].contains(tngNotices[i].kind),
              tngNotices[i].status == "pending", tngNotices[i].resolution == nil else { throw LedgerError.invalid("Notice changed") }
        if let expenseID {
            guard let entry = expenses.first(where: { $0.id == expenseID }), entry.date <= tngNotices[i].date,
                  let cents = tngNotices[i].cents, cents <= entry.cents - entry.refunded else { throw LedgerError.invalid("Check the original purchase and refund amount") }
        }
        tngNotices[i].expectedRefundExpenseID = expenseID
        // Removing a link does not prove that money arrived.
        tngNotices[i].balanceHeldForReview = true
    }

    mutating func returnReceiptCreditManually(receiptID: String, partID: String, cents: Int, date: Date, accountID: String) throws {
        guard bankAccounts.contains(where: { $0.id == accountID }), let receipt = tngNotices.first(where: { $0.id == receiptID }),
              let part = receipt.receiptParts?.first(where: { $0.id == partID }) else { throw LedgerError.invalid("Choose an account and credit") }
        // Only a payment still waiting for an answer can be this one; a purchase of the same amount is something else.
        guard !tngNotices.contains(where: { $0.accountDirection == .outgoing && $0.bankAccountID == accountID && $0.cents == cents && Calendar.app.isDate($0.date, inSameDayAs: date) && ["pending", "transfer"].contains($0.status) && $0.expenseID == nil && $0.resolution == nil }) else {
            throw LedgerError.invalid(tr("当天已有同额转出，请关联原付款，避免重复扣款。", "A same-day outgoing payment has this amount. Link that payment to avoid a second debit.", "Bayaran keluar sama amaun wujud pada hari ini. Pautkan bayaran asal."))
        }
        var copy = self
        var payment = TNGNotice(bankAccountID: accountID, body: "Manual credit return", title: "", date: date, usesReceivedDate: false, kind: "transfer", status: "transfer", cents: cents, party: part.person)
        payment.sourceBank = "手动"
        copy.tngNotices.append(payment)
        try copy.useReceiptCredit(receiptID: receiptID, partID: partID, cents: cents, date: date, returnNoticeID: payment.id)
        self = copy
    }

    mutating func allocateReceipt(id: String, parts: [ReceiptPart], date: Date, distinct: Bool = false) throws {
        guard let i = tngNotices.firstIndex(where: { $0.id == id }), ["incoming", "unknown"].contains(tngNotices[i].kind),
              tngNotices[i].status == "pending", tngNotices[i].resolution == nil, tngNotices[i].settlementID == nil,
              let account = tngNotices[i].bankAccountID, bankAccounts.contains(where: { $0.id == account }),
              !tngNotices[i].possibleDuplicate || distinct,
              date.timeIntervalSince1970.isFinite, date.timeIntervalSince1970 >= 0, date <= Date(),
              (1...20).contains(parts.count), parts.allSatisfy({ (1...10_000_000_000).contains($0.cents) && $0.repaymentIDs.isEmpty }),
              tngNotices[i].cents == nil || parts.reduce(0, { $0 + $1.cents }) == tngNotices[i].cents else {
            throw LedgerError.invalid(tr("分配合计须等于收款，请核对账户、金额和日期。", "Allocations must equal the receipt. Check account, amounts and date.", "Jumlah agihan mesti sama dengan penerimaan. Semak akaun, amaun dan tarikh."))
        }
        try requireUnusedPaymentReference(tngNotices[i])
        var copy = self
        var saved = parts
        // Dividing it says that money came in, and how much, when the notice itself was unclear.
        copy.tngNotices[i].kind = "incoming"
        copy.tngNotices[i].cents = parts.reduce(0) { $0 + $1.cents }
        if copy.tngNotices[i].party == nil { copy.tngNotices[i].party = "" }
        for p in saved.indices {
            let part = saved[p]
            switch part.purpose {
            case "repayment":
                guard let expenseID = part.expenseID else { throw LedgerError.invalid("Select an entry") }
                let before = Set(copy.expenses.flatMap { $0.shares.flatMap { $0.repayments.map(\.id) } })
                try copy.batchRepay(friend: friendKey(part.person), cents: part.cents, date: date, selectedExpenseIDs: [expenseID])
                saved[p].repaymentIDs = copy.expenses.flatMap { $0.shares.flatMap { $0.repayments.map(\.id) } }.filter { !before.contains($0) }
            case "reimbursement":
                guard let entry = copy.expenses.first(where: { $0.id == part.expenseID }) else { throw LedgerError.invalid("Select a claim") }
                try copy.receiveReimbursement(expense: entry, receipt: ReimbursementReceipt(id: part.id, cents: part.cents, date: date, noticeID: id))
            case "income", "credit": break
            case "cash": saved[p].accountID = copy.openCash(at: date)
            default: throw LedgerError.invalid("Invalid receipt purpose")
            }
        }
        copy.tngNotices[i].date = date
        copy.tngNotices[i].status = "repayment"
        copy.tngNotices[i].receiptParts = saved
        copy.tngNotices[i].repaymentIDs = saved.flatMap(\.repaymentIDs)
        for cash in Set(saved.compactMap(\.accountID)) { try copy.keepCashPossible(cash) }
        self = try copy.validated()
    }

    /// Apply existing money to later debt, or link an actual outgoing refund. Never creates another receipt.
    mutating func useReceiptCredit(receiptID: String, partID: String, cents: Int, date: Date,
                                   expenseID: String? = nil, returnNoticeID: String? = nil) throws {
        guard let i = tngNotices.firstIndex(where: { $0.id == receiptID }),
              let part = tngNotices[i].receiptParts?.first(where: { $0.id == partID && $0.purpose == "credit" }),
              cents > 0, cents <= tngNotices[i].creditRemaining(part), date >= tngNotices[i].date, date <= Date(),
              (expenseID != nil) != (returnNoticeID != nil) else { throw LedgerError.invalid("Credit changed. Check amount, date and destination.") }
        var copy = self
        var use = ReceiptCreditUse(partID: partID, cents: cents, date: date, expenseID: expenseID, returnNoticeID: returnNoticeID)
        if let expenseID {
            guard let item = copy.incomingRepaymentItems(friend: part.person, date: date, includeRefunded: false).first(where: { $0.expense.id == expenseID }),
                  cents <= item.balance else { throw LedgerError.invalid("Selected outstanding amount changed") }
            let before = Set(copy.expenses.flatMap { $0.shares.flatMap { $0.repayments.map(\.id) } })
            try copy.batchRepay(friend: friendKey(part.person), cents: cents, date: date, selectedExpenseIDs: [expenseID])
            use.repaymentIDs = copy.expenses.flatMap { $0.shares.flatMap { $0.repayments.map(\.id) } }.filter { !before.contains($0) }
        } else if let returnNoticeID {
            guard let n = copy.tngNotices.firstIndex(where: { $0.id == returnNoticeID }),
                  ["transfer", "payment"].contains(copy.tngNotices[n].kind),
                  ["pending", "transfer"].contains(copy.tngNotices[n].status), copy.tngNotices[n].cents == cents,
                  copy.tngNotices[n].bankAccountID != nil, copy.tngNotices[n].expenseID == nil,
                  copy.tngNotices[n].resolution == nil, copy.tngNotices[n].settlementID == nil,
                  !copy.tngNotices[n].possibleDuplicate else { throw LedgerError.invalid("Choose an unprocessed outgoing payment with the same amount and an account") }
            try copy.requireUnusedPaymentReference(copy.tngNotices[n])
            copy.tngNotices[n].status = "creditReturn"
            copy.tngNotices[n].date = date
        }
        copy.tngNotices[i].creditUses = (copy.tngNotices[i].creditUses ?? []) + [use]
        self = try copy.validated()
    }

    mutating func undoReceiptCreditUse(receiptID: String, useID: String) throws {
        guard let i = tngNotices.firstIndex(where: { $0.id == receiptID }),
              let use = tngNotices[i].creditUses?.first(where: { $0.id == useID }) else { throw LedgerError.invalid("Record changed") }
        var copy = self
        for e in copy.expenses.indices {
            for s in copy.expenses[e].shares.indices { copy.expenses[e].shares[s].repayments.removeAll { use.repaymentIDs.contains($0.id) } }
        }
        if let n = copy.tngNotices.firstIndex(where: { $0.id == use.returnNoticeID }) { copy.tngNotices[n].status = "transfer" }
        copy.tngNotices[i].creditUses?.removeAll { $0.id == useID }
        self = try copy.validated()
    }

    func validateReceiptParts() throws {
        let invalid = LedgerError.invalid("Receipt allocation or credit links changed. Undo linked uses before editing.")
        var returned = Set<String>(), linkedRepayments = Set<String>()
        for n in tngNotices {
            guard let parts = n.receiptParts else {
                guard (n.creditUses ?? []).isEmpty else { throw invalid }; continue
            }
            guard n.kind == "incoming", n.status == "repayment", n.resolution == nil, n.settlementID == nil,
                  n.bankAccountID != nil, n.repaymentRoundingCents == nil, n.incomeKind == nil,
                  (1...20).contains(parts.count), Set(parts.map(\.id)).count == parts.count,
                  parts.allSatisfy({ !$0.id.isEmpty && $0.id.count <= 200 && (1...10_000_000_000).contains($0.cents) }),
                  parts.reduce(0, { $0 + $1.cents }) == n.cents,
                  Set(n.repaymentIDs ?? []) == Set(parts.flatMap(\.repaymentIDs)),
                  (n.creditUses ?? []).count <= 1000 else { throw invalid }
            for part in parts {
                guard ["income", "repayment", "reimbursement", "credit", "cash"].contains(part.purpose), part.person.count <= 200,
                      !["repayment", "credit"].contains(part.purpose) || !friendKey(part.person).isEmpty else { throw invalid }
                if part.purpose == "repayment" {
                    try validateReceiptRepayments(part.repaymentIDs, expenseID: part.expenseID, person: part.person, cents: part.cents, date: n.date, seen: &linkedRepayments)
                } else { guard part.repaymentIDs.isEmpty else { throw invalid } }
                if part.purpose == "reimbursement" {
                    guard let entry = expenses.first(where: { $0.id == part.expenseID }),
                          let receipt = entry.reimbursement?.receipts.first(where: { $0.id == part.id }),
                          receipt.noticeID == n.id, receipt.cents == part.cents, receipt.date == n.date else { throw invalid }
                }
                if ["income", "credit", "cash"].contains(part.purpose) && part.expenseID != nil { throw invalid }
                if part.purpose == "cash" {
                    guard let source = part.accountID, source != n.bankAccountID, bankAccounts.contains(where: { $0.id == source }) else { throw invalid }
                } else { guard part.accountID == nil else { throw invalid } }
                if part.purpose == "credit" && n.creditRemaining(part) < 0 { throw invalid }
            }
            let uses = n.creditUses ?? []
            guard Set(uses.map(\.id)).count == uses.count else { throw invalid }
            for use in uses {
                guard !use.id.isEmpty, let part = parts.first(where: { $0.id == use.partID && $0.purpose == "credit" }),
                      (1...10_000_000_000).contains(use.cents), use.date.timeIntervalSince1970.isFinite,
                      use.date >= n.date, use.date <= Date(), (use.expenseID != nil) != (use.returnNoticeID != nil) else { throw invalid }
                if let returnID = use.returnNoticeID {
                    guard use.repaymentIDs.isEmpty, returned.insert(returnID).inserted,
                          let payment = tngNotices.first(where: { $0.id == returnID }), payment.status == "creditReturn",
                          ["transfer", "payment"].contains(payment.kind), payment.expenseID == nil,
                          payment.resolution == nil, payment.settlementID == nil, payment.bankAccountID != nil,
                          payment.cents == use.cents, payment.date == use.date else { throw invalid }
                } else {
                    try validateReceiptRepayments(use.repaymentIDs, expenseID: use.expenseID, person: part.person, cents: use.cents, date: use.date, seen: &linkedRepayments)
                }
            }
        }
        guard tngNotices.filter({ $0.status == "creditReturn" }).allSatisfy({ returned.contains($0.id) }) else { throw invalid }
    }

    private func validateReceiptRepayments(_ ids: [String], expenseID: String?, person: String, cents: Int, date: Date, seen: inout Set<String>) throws {
        guard !ids.isEmpty, ids.count <= 1000, let entry = expenses.first(where: { $0.id == expenseID }),
              ids.allSatisfy({ seen.insert($0).inserted }) else { throw LedgerError.invalid("Repayment links changed") }
        let payments = entry.shares.filter { friendKey($0.name) == friendKey(person) }.flatMap(\.repayments).filter { ids.contains($0.id) }
        guard payments.count == ids.count, payments.reduce(0, { $0 + $1.cents }) == cents,
              payments.allSatisfy({ $0.date == date }) else { throw LedgerError.invalid("Repayment links changed") }
    }
}

// MARK: - Cash, and other people's money

/// Somebody else's money in one of my accounts, until it is passed on.
struct HeldMoney: Identifiable, Equatable {
    let receiptID: String
    let partID: String
    let person: String
    let cents: Int
    let date: Date
    var id: String { receiptID + "|" + partID }
}

extension Ledger {
    /// An account for notes and coins: named so, and no bank's or wallet's.
    static func isCash(_ account: BankAccount) -> Bool {
        let bank: String = account.institution ?? ""
        let known: [String] = MalaysianBanks.conventional + MalaysianBanks.islamic + MalaysianBanks.digital + MalaysianBanks.otherBanks + MalaysianBanks.walletsAndPayments
        guard account.automaticSource == nil, !known.contains(bank), financialProvider(bank) == nil else { return false }
        return account.name.range(of: #"(?i)(?<![\p{L}\p{N}])(?:cash|tunai)(?![\p{L}\p{N}])|现金"#, options: .regularExpression) != nil
    }
    var cashAccount: BankAccount? { bankAccounts.first(where: { Self.isCash($0) }) }

    /// Stands for Cash in a list of accounts while there is no such account yet.
    static let newCashID = "cash.new"
    /// Moving money takes two places. Cash is always one of them, so a single bank account is enough.
    var canTransfer: Bool { bankAccounts.count > 1 || (bankAccounts.first.map { !Self.isCash($0) } ?? false) }

    /// Cash chosen by name before it has an account: one that held nothing. It starts a little earlier, so that a record
    /// of the last weeks still counts in it.
    mutating func addCash(now: Date = Date()) -> String {
        if let cash = cashAccount { return cash.id }
        return openCash(at: now.addingTimeInterval(-60 * 86_400))
    }

    /// The Cash account, added the first time it is needed.
    mutating func openCash(at date: Date) -> String {
        if let cash = cashAccount {
            // One added by itself held nothing before its first record, so an earlier record may start it earlier.
            if cash.openingCents == 0, openingMoveIsClean(accountID: cash.id, to: date, ignoringTransferID: nil),
               let index = bankAccounts.firstIndex(where: { $0.id == cash.id }) { bankAccounts[index].openingDate = date }
            return cash.id
        }
        let made = BankAccount(name: tr("现金", "Cash", "Tunai"), openingCents: 0, openingDate: date)
        bankAccounts.append(made)
        return made.id
    }
    /// Nobody holds less than no cash: what went into the bank beyond the Cash account was cash never noted down.
    mutating func keepCashPossible(_ id: String) throws {
        guard let cash = bankAccounts.first(where: { $0.id == id }), bankBalance(cash) < 0 else { return }
        try correctBankBalance(id: id, to: 0)
    }

    /// The same after a transfer typed in by hand that took cash out of the pocket.
    mutating func keepCashPossible(after transfer: BankTransfer) throws {
        guard let from = bankAccounts.first(where: { $0.id == transfer.fromAccountID }), Self.isCash(from) else { return }
        try keepCashPossible(from.id)
    }

    /// Cash drawn or paid in at a machine: a transfer between the bank account and Cash, never spending or income.
    mutating func recordCashMove(_ move: CashMove, accountID: String, cents: Int, date: Date, note: String = "",
                                 id: String = UUID().uuidString, noticeID: String? = nil, distinctConfirmed: Bool = false) throws {
        guard let bank = bankAccounts.first(where: { $0.id == accountID }), !Self.isCash(bank) else {
            throw reviewError("请选择银行账户，不是现金账户。", "Choose the bank account, not Cash.", "Pilih akaun bank, bukan Tunai.")
        }
        guard (1...10_000_000_000).contains(cents), date.timeIntervalSince1970.isFinite, date.timeIntervalSince1970 >= 0, date <= Date() else {
            throw reviewError("请核对金额和日期。", "Check the amount and the date.", "Semak amaun dan tarikh.")
        }
        var copy = self
        let cash: String = copy.openCash(at: date)
        let from: String = move == .out ? bank.id : cash
        let to: String = move == .out ? cash : bank.id
        if let noticeID {
            guard let n = copy.tngNotices.firstIndex(where: { $0.id == noticeID }) else { throw LedgerError.invalid("Notification changed") }
            // The amount may be one the bank left out, or wrote beside a balance.
            copy.tngNotices[n].cents = cents
            copy.tngNotices[n].bankAccountID = bank.id
            // Typed in at the machine before the bank's notice came: the same cash, so it is linked and not counted twice.
            let typed: [BankTransfer] = copy.bankTransfers.filter { other in
                other.cents == cents && other.fromAccountID == from && other.toAccountID == to
                    && (other.noticeIDs ?? []).isEmpty && abs(other.date.timeIntervalSince(date)) <= 30 * 60
            }
            let same: BankTransfer? = typed.count == 1 ? typed[0] : nil
            try copy.resolveOwnAccountTransfer(noticeIDs: [noticeID], fromAccountID: from, toAccountID: to, cents: cents, date: same?.date ?? date,
                                               existingTransferID: same?.id, distinctConfirmed: distinctConfirmed, note: note, noticeIncoming: move == .into)
        } else {
            try copy.saveBankTransfer(BankTransfer(id: id, fromAccountID: from, toAccountID: to, cents: cents, date: date, note: note), replacing: nil)
        }
        if move == .into { try copy.keepCashPossible(cash) }
        self = try copy.validated()
    }

    /// What I keep for others, the oldest first.
    var heldMoney: [HeldMoney] {
        var held: [HeldMoney] = []
        for notice in tngNotices {
            for part in notice.receiptParts ?? [] where part.purpose == "credit" {
                let left: Int = notice.creditRemaining(part)
                if left > 0 { held.append(HeldMoney(receiptID: notice.id, partID: part.id, person: part.person, cents: left, date: notice.date)) }
            }
        }
        return held.sorted { $0.date == $1.date ? $0.id < $1.id : $0.date < $1.date }
    }
    func heldMoney(for person: String) -> Int {
        let key: String = friendKey(person)
        guard !key.isEmpty else { return 0 }
        return heldMoney.filter { friendKey($0.person) == key }.reduce(0) { $0 + $1.cents }
    }

    /// Money that came in for somebody else: it raises the balance, and is neither income nor a repayment.
    mutating func holdReceipt(id: String, person: String, cents: Int, date: Date, distinct: Bool = false) throws {
        let name: String = person.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !friendKey(name).isEmpty else { throw reviewError("请填写这是谁的钱。", "Say whose money it is.", "Nyatakan wang siapa ini.") }
        guard let notice = tngNotices.first(where: { $0.id == id }), notice.bankAccountID != nil else {
            throw reviewError("请先选择钱进了哪个账户。", "Choose the account it went into first.", "Pilih akaun yang menerimanya dahulu.")
        }
        var copy = self
        // An unclear notice may name no amount, or the wrong one of two.
        if notice.kind == "unknown", let n = copy.tngNotices.firstIndex(where: { $0.id == id }) { copy.tngNotices[n].cents = cents }
        try copy.allocateReceipt(id: id, parts: [ReceiptPart(purpose: "credit", cents: cents, person: name)], date: date, distinct: distinct)
        self = copy
    }

    /// The held money an amount comes out of, and the time it counts from. A transfer made the same day but noted a few
    /// minutes before the money itself is taken to follow it.
    private func passingOn(_ heldID: String, cents: Int, date: Date) throws -> (held: HeldMoney, date: Date) {
        guard let held = heldMoney.first(where: { $0.id == heldID }) else {
            throw reviewError("请选择转的是谁的钱。", "Choose whose money you passed on.", "Pilih wang siapa yang diserahkan.")
        }
        guard cents > 0, cents <= held.cents else {
            let most: String = money(held.cents)
            throw LedgerError.invalid(tr("你替 \(held.person) 保管的只有 \(most)。", LocalizedPhrase("You hold only \(most) for \(held.person)."), "Anda hanya memegang \(most) untuk \(held.person)."))
        }
        if date >= held.date { return (held, date) }
        guard Calendar.app.isDate(date, inSameDayAs: held.date) else {
            throw reviewError("转出日期早于收到这笔钱的日期，请核对。", "This is earlier than the day the money arrived. Check the dates.", "Ini lebih awal daripada hari wang diterima. Semak tarikh.")
        }
        return (held, held.date)
    }
    mutating func passOnByHand(_ heldID: String, cents: Int, date: Date, accountID: String) throws {
        let plan = try passingOn(heldID, cents: cents, date: date)
        try returnReceiptCreditManually(receiptID: plan.held.receiptID, partID: plan.held.partID, cents: cents, date: plan.date, accountID: accountID)
    }
    mutating func passOn(_ heldID: String, noticeID: String, cents: Int, date: Date, distinctConfirmed: Bool = false) throws {
        let plan = try passingOn(heldID, cents: cents, date: date)
        var copy = self
        guard let n = copy.tngNotices.firstIndex(where: { $0.id == noticeID }), copy.tngNotices[n].kind != "incoming",
              !copy.tngNotices[n].possibleDuplicate || distinctConfirmed else { throw LedgerError.invalid("Notification changed") }
        guard copy.tngNotices[n].bankAccountID != nil else {
            throw reviewError("请先选择从哪个账户转出。", "Choose the account it left first.", "Pilih akaun asalnya dahulu.")
        }
        if copy.tngNotices[n].kind == "unknown" { copy.tngNotices[n].kind = "transfer" }
        copy.tngNotices[n].cents = cents
        copy.tngNotices[n].possibleDuplicate = false
        try copy.useReceiptCredit(receiptID: plan.held.receiptID, partID: plan.held.partID, cents: cents, date: plan.date, returnNoticeID: noticeID)
        self = copy
    }

    /// Something I paid for somebody: the shop and category stay, they owe all of it, and none of it is my spending.
    @discardableResult
    mutating func recordPaidFor(friend: String, shop: String, cents: Int, date: Date, category: String, accountID: String?,
                                noticeID: String? = nil, usesHeld: Bool = false, distinctConfirmed: Bool = false) throws -> String {
        let name: String = friend.trimmingCharacters(in: .whitespacesAndNewlines)
        let merchant: String = shop.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !friendKey(name).isEmpty, name.count <= 200, merchant.count <= 200, (1...10_000_000_000).contains(cents),
              date.timeIntervalSince1970.isFinite, date.timeIntervalSince1970 >= 0, date <= Date(), categoryNames.contains(category),
              accountID == nil || bankAccounts.contains(where: { $0.id == accountID }) else {
            throw reviewError("请核对对方、金额、日期和付款账户。", "Check the person, amount, date and account.", "Semak orang, amaun, tarikh dan akaun.")
        }
        var copy = self
        var entry = Expense(bankAccountID: accountID, merchant: merchant, cents: cents, date: date, category: category, shares: [Share(name: name, cents: cents)])
        if merchant.isEmpty { entry.entryDescription = tr("帮 \(name) 付", LocalizedPhrase("Paid for \(name)"), "Bayar untuk \(name)") }
        var id: String = entry.id
        if let noticeID {
            guard let n = copy.tngNotices.firstIndex(where: { $0.id == noticeID }), copy.tngNotices[n].kind != "incoming",
                  copy.tngNotices[n].resolution == nil, copy.tngNotices[n].settlementID == nil,
                  !copy.tngNotices[n].possibleDuplicate || distinctConfirmed else { throw LedgerError.invalid("Notification changed") }
            if let recorded = copy.tngNotices[n].expenseID {
                // Recorded by itself as my own purchase: only whose it was changes.
                guard let e = copy.expenses.firstIndex(where: { $0.id == recorded }), copy.expenses[e].canStartSplit, copy.expenses[e].shares.isEmpty,
                      copy.expenses[e].reimbursement == nil, !hasActiveSettlement(expenseID: recorded) else {
                    throw reviewError("这笔账目已有分账、退款或报销，请先处理。", "This entry already has a split, refund or claim. Sort that out first.", "Rekod ini sudah ada bahagian, pulangan atau tuntutan. Selesaikan dahulu.")
                }
                copy.expenses[e].shares = [Share(name: name, cents: copy.expenses[e].cents)]
                if !merchant.isEmpty { copy.expenses[e].merchant = merchant }
                if (copy.expenses[e].items ?? []).isEmpty { copy.expenses[e].category = category }
                id = recorded
            } else {
                copy.tngNotices[n].cents = cents
                entry.place = copy.tngNotices[n].place
                try copy.saveNoticeExpense(entry, notice: copy.tngNotices[n])
                if copy.tngNotices[n].kind == "unknown" { copy.tngNotices[n].kind = "payment" }
            }
        } else { copy.expenses.append(entry) }
        if usesHeld { try copy.payFromHeld(expenseID: id, friend: name) }
        self = try copy.validated()
        return id
    }
    /// Their own money, which I already hold, pays back what I just paid for them.
    private mutating func payFromHeld(expenseID: String, friend: String) throws {
        let key: String = friendKey(friend)
        for held in heldMoney where friendKey(held.person) == key {
            guard let item = friendDebtItems.first(where: { $0.expense.id == expenseID && friendKey($0.friend) == key }), item.balance > 0 else { return }
            try useReceiptCredit(receiptID: held.receiptID, partID: held.partID, cents: min(held.cents, item.balance),
                                 date: max(held.date, item.expense.date), expenseID: expenseID)
        }
    }

    /// Notices an older version couldn't read, read again once their wording is known. Nothing is recorded and no balance
    /// moves: a notice that was unclear now says who, how much and through which account, and still waits for the person.
    /// Only the missing half of a transfer that is recorded already joins it, as it would have done on arrival.
    @discardableResult
    mutating func readUnclearNotices(now: Date = Date()) -> Int {
        var count = 0
        for i in tngNotices.indices {
            let old: TNGNotice = tngNotices[i]
            guard old.kind == "unknown", old.status == "pending", old.expenseID == nil, old.resolution == nil, old.settlementID == nil,
                  old.statementImport == nil, old.expectedRefundExpenseID == nil, !old.byHand, now.timeIntervalSince(old.date) < 90 * 86_400,
                  !dismissedReviewItems.contains("notice:" + old.id) else { continue }
            let source: String? = old.sourceBank == "银行 / TNG" ? nil : old.sourceBank
            guard let read = parseFinancialNotification(old.body, title: old.title, sourceApp: source), read.kind != "unknown" else {
                // Still not clear, but the shop's name may be there to see.
                var seen: TNGNotice = old
                guard seen.takeHint(title: old.title, body: old.body) else { continue }
                if source == nil { seen.sourceBank = notificationProvider(sourceApp: nil, title: old.title, body: old.body) }
                if seen.bankAccountID == nil { seen.bankAccountID = automaticBankAccount(for: seen) }
                seen.possibleDuplicate = old.possibleDuplicate || alreadyEntered(seen)
                tngNotices[i] = seen
                count += 1
                continue
            }
            let date: Date = read.transactionDate ?? old.date
            var next: TNGNotice = old
            next.kind = read.kind
            next.cents = read.cents
            next.party = read.party
            next.recipient = read.recipient
            next.date = date
            if read.transactionDate != nil { next.usesReceivedDate = false }
            next.sourceBank = read.sourceBank == "TNG" ? nil : read.sourceBank
            next.accountSuffix = read.accountSuffix ?? old.accountSuffix
            next.bankReference = read.reference ?? old.bankReference
            next.bankAccountID = old.bankAccountID ?? automaticBankAccount(source: read.sourceBank, suffix: read.accountSuffix, words: old.title + " " + old.body)
            next.reviewReason = next.bankAccountID == nil ? accountMatchExplanation(source: read.sourceBank, suffix: read.accountSuffix) : nil
            next.balanceHeldForReview = true
            // Entered by hand in the meantime, most likely.
            let entered: Bool = read.kind == "payment" && !duplicateExpenseCandidates(cents: read.cents, date: date, accountID: next.bankAccountID).isEmpty
            next.possibleDuplicate = entered || !duplicateNoticeCandidates(next).isEmpty
            tngNotices[i] = next
            count += 1
            guard next.kind != "payment", let waiting = waitingTransfer(for: next) else { continue }
            // Linking keeps the order of the notices; anything that doesn't fit stays and waits.
            try? resolveOwnAccountTransfer(noticeIDs: [next.id], fromAccountID: waiting.fromAccountID, toAccountID: waiting.toAccountID,
                                           cents: waiting.cents, date: waiting.date, existingTransferID: waiting.id)
        }
        // What already stands in the ledger from another source doesn't wait as well.
        let waiting: [String] = tngNotices.filter { $0.status == "pending" && $0.kind == "payment" && !$0.byHand && !dismissedReviewItems.contains("notice:" + $0.id) }.map(\.id)
        for id in waiting where joinSameEntry(noticeID: id) { count += 1 }
        return count
    }
}

func settlementError(_ zh: String, _ en: String, _ ms: String) -> LedgerError {
    LedgerError.invalid(tr(zh, en, ms))
}
private func invalidSettlementData() -> LedgerError {
    settlementError("结算资料无效。请核对关联的账目和付款，或恢复有效备份。", "Invalid settlement data. Review the linked expenses and payments, or restore a valid backup.", "Data penyelesaian tidak sah. Semak belanja dan bayaran dipautkan, atau pulihkan sandaran sah.")
}
func nonnegativeCents(_ text: String) throws -> Int {
    let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
    if value.range(of: #"^\d{1,8}(\.\d{1,2})?$"#, options: .regularExpression) != nil,
       let number = Decimal(string: value, locale: Locale(identifier: "en_US_POSIX")), number == 0 { return 0 }
    return try toCents(value)
}

/// Positive balances are owed to me; negative balances are owed by me.
struct FriendDebtItem: Identifiable {
    let expense: Expense
    let shareID: String?
    let friend: String
    let balance: Int
    var id: String { Self.key(expense.id, shareID) }
    static func key(_ expenseID: String, _ shareID: String?) -> String {
        "\(expenseID.utf8.count):\(expenseID):" + (shareID.map { "friend:\($0)" } ?? "owner")
    }
}

struct SettlementLine: Codable, Equatable, Identifiable {
    let expense: Expense // Audit snapshot; the original expense stays in the ledger.
    let shareID: String?
    let before: Int
    let applied: Int // Signed amount of debt discharged, including offsets.
    var id: String { FriendDebtItem.key(expense.id, shareID) }
}

struct SettlementPlan: Equatable {
    let friend: String
    let name: String
    let date: Date
    let lines: [SettlementLine]
    let transfer: Int // Positive: received; negative: paid. Zero: offset only.
    var receivable: Int { lines.reduce(0) { $0 + max(0, $1.before) } }
    var payable: Int { lines.reduce(0) { $0 + max(0, -$1.before) } }
    var fullNet: Int { receivable - payable }
    var offset: Int { min(receivable, payable) }
}

struct FriendSettlement: Codable, Equatable, Identifiable {
    var id = UUID().uuidString
    let friend: String
    let name: String
    let date: Date
    let lines: [SettlementLine]
    let transfer: Int
    var voidedAt: Date? = nil
    var paymentNoticeID: String? = nil
    var convertedPayment: Expense? = nil // Retain a misclassified automatic payment for audit, not spending.
    var active: Bool { voidedAt == nil }
    var accountDirection: AccountDirection { transfer > 0 ? .incoming : (transfer < 0 ? .outgoing : .neutral) }
    var paymentTitle: String {
        if transfer > 0 { return tr("对方还款", "Repayment received", "Bayaran balik daripada mereka") }
        if transfer < 0 { return tr("还给对方", "Repayment to them", "Bayaran balik kepada mereka") }
        return tr("债务抵扣", "Debt offset", "Tolakan hutang")
    }
}

extension Expense {
    /// Reconstruct refund terms at a settlement without rewriting its audit snapshot.
    /// Only later, appended refunds may differ; original amounts and shares stay locked.
    func atSettlementRefunds(_ snapshot: Expense, date: Date) -> Expense? {
        let old = snapshot.refunds ?? [], current = refunds ?? []
        guard current.count >= old.count, Array(current.prefix(old.count)) == old,
              current.dropFirst(old.count).allSatisfy({ $0.date >= Calendar.app.startOfDay(for: date) }) else { return nil }
        var copy = self
        copy.refunds = snapshot.refunds
        for i in copy.shares.indices {
            let shareID = copy.shares[i].id
            copy.shares[i].refundCents = old.reduce(0) { $0 + ($1.shares[shareID] ?? 0) }
        }
        return copy.sameSettlementTerms(as: snapshot) ? copy : nil
    }
    var payerLabel: String { paidByFriend ?? tr("我", "Me", "Saya") }
    func sameSettlementTerms(as other: Expense) -> Bool {
        id == other.id && merchant == other.merchant && cents == other.cents && date == other.date
        && category == other.category && categoryAllocations == other.categoryAllocations && (items ?? []) == (other.items ?? [])
        && paidByFriend == other.paidByFriend && foreign == other.foreign
        && charges == other.charges && isLoan == other.isLoan
        && (refunds ?? []) == (other.refunds ?? []) && shares.count == other.shares.count
        && zip(shares, other.shares).allSatisfy { pair in
            pair.0.id == pair.1.id && pair.0.name == pair.1.name && pair.0.cents == pair.1.cents && pair.0.refunded == pair.1.refunded
        }
    }
}

extension Ledger {
    mutating func confirmManualSettlement(_ plan: SettlementPlan, id: String, accountID: String?) throws -> String {
        if plan.transfer == 0 { return try confirmSettlement(plan, id: id) }
        guard let accountID, let account = bankAccounts.first(where: { $0.id == accountID }), plan.date >= account.openingDate,
              !tngNotices.contains(where: { $0.id == id }), !settlements.contains(where: { $0.id == id }) else {
            throw settlementError("请选择实际收付款账户，并核对日期。", "Choose the actual payment account and check the date.", "Pilih akaun bayaran sebenar dan semak tarikh.")
        }
        var copy = self
        var notice = TNGNotice(bankAccountID: accountID, id: id, body: "Manual settlement", title: "", date: plan.date, usesReceivedDate: false, kind: plan.transfer > 0 ? "incoming" : "transfer", status: "pending", cents: abs(plan.transfer), party: plan.name)
        notice.sourceBank = "手动"; notice.balanceHeldForReview = true
        copy.tngNotices.append(notice)
        let result = try copy.confirmNoticeNetSettlement(noticeID: id, plan: plan)
        self = copy
        return result
    }

    /// A manual receipt uses the same purpose/reimbursement/debt confirmation as a notification.
    mutating func addManualReceipt(id: String, sender: String, cents: Int, date: Date, accountID: String) throws -> String {
        let name = sender.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty, id.count <= 200, !name.isEmpty, name.count <= 200,
              (1...10_000_000_000).contains(cents), date.timeIntervalSince1970.isFinite,
              date.timeIntervalSince1970 >= 0, date <= Date(),
              let account = bankAccounts.first(where: { $0.id == accountID }), date >= account.openingDate else {
            throw settlementError("请填写转账人、实际金额、日期和到账账户。", "Enter the sender, actual amount, date and receiving account.", "Isi pengirim, amaun sebenar, tarikh dan akaun penerima.")
        }
        if let existing = tngNotices.first(where: { $0.id == id }) {
            guard existing.provider == "手动", existing.party == name, existing.cents == cents, existing.date == date, existing.bankAccountID == accountID else { throw LedgerError.invalid("Receipt changed") }
            return id
        }
        var notice = TNGNotice(bankAccountID: accountID, id: id, body: "Manual receipt", title: "", date: date, usesReceivedDate: false, kind: "incoming", status: "pending", cents: cents, party: name)
        notice.sourceBank = "手动"; notice.balanceHeldForReview = true
        notice.possibleDuplicate = tngNotices.contains { $0.kind == "incoming" && $0.status != "ignored" && $0.bankAccountID == accountID && $0.cents == cents && abs($0.date.timeIntervalSince(date)) <= 86400 && friendKey($0.party ?? "") == friendKey(name) }
        var copy = self; copy.tngNotices.append(notice)
        self = try copy.validated()
        return id
    }

    func requireUnpaidLoan(_ entry: Expense) throws {
        guard !entry.isLoan || entry.shares.allSatisfy({ $0.repayments.isEmpty && ($0.returns ?? []).isEmpty }) else {
            throw LedgerError.invalid(tr("请先撤销还款，再删除借款。", "Undo repayments before deleting the loan.", "Batalkan bayaran balik sebelum memadam pinjaman."))
        }
    }
    /// Manual lending and all bank/TNG notices share one atomic write and one debt record.
    @discardableResult
    mutating func recordLoan(borrower: String, cents: Int, date: Date, accountID: String?,
                             replacing original: Expense? = nil, noticeID: String? = nil,
                             distinctConfirmed: Bool = false) throws -> String {
        let borrower = borrower.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !borrower.isEmpty, borrower.count <= 200, cents > 0, cents <= 10_000_000_000,
              date.timeIntervalSince1970.isFinite, date.timeIntervalSince1970 >= 0, date <= Date(),
              accountID == nil || bankAccounts.contains(where: { $0.id == accountID }) else {
            throw LedgerError.invalid(tr("请核对借款人、金额、日期和付款账户。", "Review borrower, amount, date and payment account.", "Semak peminjam, amaun, tarikh dan akaun bayaran."))
        }
        var copy = self
        var previous = original
        var noticeIndex: Int?
        if let noticeID {
            guard let n = tngNotices.firstIndex(where: { $0.id == noticeID }),
                  ["payment", "transfer", "unknown"].contains(tngNotices[n].kind),
                  ["pending", "transfer", "recorded"].contains(tngNotices[n].status),
                  tngNotices[n].resolution == nil, tngNotices[n].settlementID == nil,
                  !tngNotices[n].possibleDuplicate || distinctConfirmed else {
                throw LedgerError.invalid(tr("通知已处理或方向不符，请重新核对。", "Notification changed or has the wrong direction. Review it again.", "Notifikasi berubah atau arahnya salah. Semak semula."))
            }
            try requireUnusedPaymentReference(tngNotices[n])
            if let expenseID = tngNotices[n].expenseID {
                guard original == nil, let entry = expenses.first(where: { $0.id == expenseID }), !entry.isLoan else {
                    throw LedgerError.invalid("Record changed. Reopen it.")
                }
                previous = entry
            } else if original != nil { throw LedgerError.invalid("Record changed. Reopen it.") }
            noticeIndex = n
        }
        if let previous {
            guard expenses.first(where: { $0.id == previous.id }) == previous,
                  previous.paidByFriend == nil, previous.refunded == 0, previous.reimbursement == nil,
                  (previous.items ?? []).isEmpty, previous.charges == nil, previous.foreign == nil,
                  previous.recurringKey == nil, !hasActiveSettlement(expenseID: previous.id),
                  previous.isLoan || previous.shares.isEmpty else {
                throw LedgerError.invalid(tr("账目已有分账或其他关联，请先处理原账目。", "This entry has splits or other links. Review the original entry first.", "Rekod mempunyai bahagian atau pautan lain. Semak rekod asal dahulu."))
            }
            if previous.shares.contains(where: { !$0.repayments.isEmpty || !($0.returns ?? []).isEmpty }) {
                guard previous.cents == cents, previous.date == date, previous.shares.first?.name == borrower else {
                    throw LedgerError.invalid(tr("请先撤销还款，再修改借款人、金额或日期。", "Undo repayments before changing borrower, amount or date.", "Batalkan bayaran balik sebelum menukar peminjam, amaun atau tarikh."))
                }
            }
        }
        var entry = previous ?? Expense(merchant: borrower, cents: cents, date: date)
        entry.loan = true; entry.merchant = borrower; entry.cents = cents; entry.date = date
        entry.bankAccountID = accountID
        var share = (previous?.isLoan == true ? previous?.shares.first : nil) ?? Share(name: borrower, cents: cents)
        share.name = borrower; share.cents = cents; entry.shares = [share]
        if let n = noticeIndex {
            entry.source = tngNotices[n].provider
            entry.transactionReference = tngNotices[n].bankReference
            entry.note = previous?.note ?? tngNotices[n].note
            entry.place = previous?.place ?? tngNotices[n].place
            copy.tngNotices[n].kind = "payment"; copy.tngNotices[n].status = "recorded"
            copy.tngNotices[n].expenseID = entry.id; copy.tngNotices[n].bankAccountID = accountID
            copy.tngNotices[n].cents = cents; copy.tngNotices[n].date = date; copy.tngNotices[n].party = borrower
        }
        if let index = copy.expenses.firstIndex(where: { $0.id == entry.id }) { copy.expenses[index] = entry }
        else { copy.expenses.append(entry) }
        // Editing an existing loan keeps its original notification/account in sync.
        for n in copy.tngNotices.indices where copy.tngNotices[n].expenseID == entry.id {
            copy.tngNotices[n].bankAccountID = accountID
            copy.tngNotices[n].cents = cents; copy.tngNotices[n].date = date
        }
        self = try copy.validated()
        return entry.id
    }

    /// Debt entry timestamps may be later than the payment when entered afterwards.
    /// Use the same calendar-day eligibility as settlementPlan, not minute order.
    func noticeSettlementPlan(noticeID: String, friend: String, roundingCents: Int = 0) throws -> SettlementPlan {
        guard let notice = tngNotices.first(where: { $0.id == noticeID }), let cents = notice.cents,
              ["incoming", "payment", "transfer"].contains(notice.kind) else {
            throw settlementError("请先核对转账金额与收付款方向。", "Review the payment amount and direction first.", "Semak amaun dan arah bayaran dahulu.")
        }
        let selected = Set(friendDebtItems.filter {
            friendKey($0.friend) == friendKey(friend) && $0.balance != 0 &&
            Calendar.app.startOfDay(for: $0.expense.date) <= notice.date
        }.map(\.id))
        guard (0...100).contains(roundingCents), cents > roundingCents else { throw LedgerError.invalid("Invalid settlement rounding") }
        let plan = try settlementPlan(friend: friend, selected: selected, payment: cents - roundingCents, date: notice.date)
        guard roundingCents == 0 || abs(plan.fullNet) == cents - roundingCents else { throw LedgerError.invalid("Rounding must settle the remaining net debt exactly.") }
        guard plan.transfer == (notice.kind == "incoming" ? cents - roundingCents : -(cents - roundingCents)) else {
            throw settlementError("转账方向与对方的净欠款相反，请核对所选的人。", "The payment direction is opposite to this person's net debt. Check who is selected.", "Arah bayaran bertentangan dengan hutang bersih orang ini. Semak orang dipilih.")
        }
        return plan
    }

    func noticeSettlementRounding(noticeID: String, friend: String) -> Int {
        guard let notice = tngNotices.first(where: { $0.id == noticeID }), let cents = notice.cents else { return 0 }
        let net = friendDebtItems.filter {
            friendKey($0.friend) == friendKey(friend) && Calendar.app.startOfDay(for: $0.expense.date) <= notice.date
        }.reduce(0) { $0 + $1.balance }
        let difference = cents - abs(net)
        guard (1...100).contains(difference), (try? noticeSettlementPlan(noticeID: noticeID, friend: friend, roundingCents: difference)) != nil else { return 0 }
        return difference
    }

    /// Offset both sides and consume the received bank payment in one write.
    mutating func confirmIncomingNetSettlement(noticeID: String, plan: SettlementPlan, distinctConfirmed: Bool = false) throws -> String {
        guard let notice = tngNotices.first(where: { $0.id == noticeID }), notice.kind == "incoming",
              notice.status == "pending", plan.transfer > 0, plan.transfer == notice.cents else {
            throw LedgerError.invalid("Receipt changed. Review the net settlement again.")
        }
        return try confirmNoticeNetSettlement(noticeID: noticeID, plan: plan, distinctConfirmed: distinctConfirmed)
    }

    /// Apply both debt sides and the actual payment atomically, for either direction.
    mutating func confirmNoticeNetSettlement(noticeID: String, plan: SettlementPlan, distinctConfirmed: Bool = false, roundingCents: Int = 0) throws -> String {
        guard let notice = tngNotices.first(where: { $0.id == noticeID }),
              (0...100).contains(roundingCents),
              roundingCents == 0 || (abs(plan.fullNet) == abs(plan.transfer) && noticeSettlementRounding(noticeID: noticeID, friend: plan.friend) == roundingCents),
              plan.transfer != 0, abs(plan.transfer) + roundingCents == notice.cents,
              plan.transfer > 0 ? notice.kind == "incoming" : ["payment", "transfer"].contains(notice.kind),
              let accountID = notice.bankAccountID, bankAccounts.contains(where: { $0.id == accountID }) else {
            throw settlementError("请核对付款方向、金额并分配账户。", "Check the payment direction, amount and account.", "Semak arah bayaran, amaun dan akaun.")
        }
        var copy = self
        let id = try copy.confirmSettlement(plan)
        if let n = copy.tngNotices.firstIndex(where: { $0.id == noticeID }) { copy.tngNotices[n].settlementRoundingCents = roundingCents > 0 ? roundingCents : nil }
        try copy.linkSettlementPayment(settlementID: id, noticeID: noticeID, distinctConfirmed: distinctConfirmed)
        self = copy
        return id
    }

    /// Normalize live expenses and audit snapshots together. Amounts, dates, debt
    /// applications, bank links and settlement identities are never changed.
    func migratingLegacyCategorySplits() throws -> Ledger {
        guard expenses.contains(where: { $0.hasLegacyCategorySplits }) || settlements.contains(where: {
            $0.lines.contains(where: { $0.expense.hasLegacyCategorySplits }) || $0.convertedPayment?.hasLegacyCategorySplits == true
        }) else { return self }
        var copy = self
        copy.expenses = try expenses.map { try $0.migratingLegacyCategorySplits() }
        copy.settlements = try settlements.map { record in
            let lines = try record.lines.map { line in
                SettlementLine(expense: try line.expense.migratingLegacyCategorySplits(),
                               shareID: line.shareID, before: line.before, applied: line.applied)
            }
            return FriendSettlement(id: record.id, friend: record.friend, name: record.name,
                date: record.date, lines: lines, transfer: record.transfer, voidedAt: record.voidedAt,
                paymentNoticeID: record.paymentNoticeID,
                convertedPayment: try record.convertedPayment?.migratingLegacyCategorySplits())
        }
        try copy.validateBookkeeping()
        try copy.validateSettlements()
        return copy
    }

    private var settledAmounts: [String: Int] {
        var result: [String: Int] = [:]
        for record in settlements where record.active {
            for line in record.lines { result[line.id, default: 0] += line.applied }
        }
        return result
    }
    var friendDebtItems: [FriendDebtItem] {
        let applied = settledAmounts
        return expenses.flatMap { expense -> [FriendDebtItem] in
            if let payer = expense.paidByFriend {
                let key = FriendDebtItem.key(expense.id, nil)
                return [FriendDebtItem(expense: expense, shareID: nil, friend: payer,
                                       balance: -expense.owingToPayer - (applied[key] ?? 0))]
            }
            return expense.shares.map { share in
                FriendDebtItem(expense: expense, shareID: share.id, friend: share.name,
                               balance: share.owed - (applied[FriendDebtItem.key(expense.id, share.id)] ?? 0))
            }
        }.sorted { $0.expense.date == $1.expense.date ? $0.id < $1.id : $0.expense.date < $1.expense.date }
    }
    func outstanding(expense: Expense, share: Share) -> Int {
        guard expense.paidByFriend == nil else { return 0 }
        return share.owed - (settledAmounts[FriendDebtItem.key(expense.id, share.id)] ?? 0)
    }
    func friendRefundItems(friend: String) -> [FriendDebtItem] {
        friendDebtItems.filter {
            friendKey($0.friend) == friendKey(friend) && $0.balance < 0
            && $0.expense.paidByFriend == nil && $0.expense.refunded > 0 && $0.shareID != nil
        }
    }
    func friendRefundPlan(friend: String, selected: Set<String>, cents: Int, date: Date) throws -> SettlementPlan {
        let eligible = Set(friendRefundItems(friend: friend).map(\.id))
        guard !selected.isEmpty, selected.isSubset(of: eligible) else {
            throw settlementError("请选择需要退钱的原账单。", "Choose the original expenses with money to return.", "Pilih belanja asal dengan wang yang perlu dipulangkan.")
        }
        return try repaymentPlan(friend: friend, selected: selected, payment: cents, date: date, direction: .outgoing)
    }
    func payableToPayer(_ expense: Expense) -> Int {
        guard expense.paidByFriend != nil else { return 0 }
        return max(0, expense.owingToPayer + (settledAmounts[FriendDebtItem.key(expense.id, nil)] ?? 0))
    }
    func hasActiveSettlement(expenseID: String) -> Bool {
        settlements.contains { $0.active && $0.lines.contains { $0.expense.id == expenseID && $0.applied != 0 } }
    }
    func requireUnsettledExpense(_ id: String) throws {
        guard !hasActiveSettlement(expenseID: id) else {
            throw settlementError("此账目已参与结算。请先撤销相关结算，再修改或删除；新增退款可直接记录。", "This expense is in a settlement. Undo its settlements before editing or deleting. New refunds can be recorded directly.", "Belanja ini dalam penyelesaian. Batalkan penyelesaian sebelum mengedit atau memadam. Bayaran balik baharu boleh dicatat terus.")
        }
    }
    /// Manual repayments settle only debts in the chosen direction, without offsetting other items.
    func repaymentPlan(friend: String, selected: Set<String>, payment: Int, date: Date, direction: AccountDirection) throws -> SettlementPlan {
        let items = friendDebtItems.filter { selected.contains($0.id) }
        guard direction != .neutral, payment > 0,
              items.allSatisfy({ direction == .incoming ? $0.balance > 0 : $0.balance < 0 }) else {
            throw settlementError("请选择与还款方向一致的未结欠款，并输入大于零的金额。", "Select outstanding debts in the repayment direction and enter a positive amount.", "Pilih hutang belum selesai mengikut arah bayaran balik dan masukkan amaun positif.")
        }
        return try settlementPlan(friend: friend, selected: selected, payment: payment, date: date)
    }
    func ledgerSettlements(in month: Date, search: String = "", filter: LedgerFilter = LedgerFilter()) throws -> [FriendSettlement] {
        try filter.validate()
        let low = try optionalMoney(filter.minimum), high = try optionalMoney(filter.maximum)
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let period = monthKey(month)
        return settlements.filter { record in
            guard record.active, record.paymentNoticeID == nil, monthKey(record.date) == period,
                  filter.source.isEmpty || filter.source == "手动",
                  filter.category.isEmpty || record.lines.contains(where: { $0.expense.hasCategory(filter.category) }) else { return false }
            let amount = abs(record.transfer)
            if let low, amount < low { return false }
            if let high, amount > high { return false }
            let text = record.name + " " + record.paymentTitle + " " + record.lines.map { $0.expense.merchant + " " + $0.expense.categorySummary }.joined(separator: " ")
            return query.isEmpty || text.localizedCaseInsensitiveContains(query) || Self.amountMatches(query, record.transfer)
        }.sorted { $0.date == $1.date ? $0.id < $1.id : $0.date > $1.date }
    }
    func settlementPlan(friend: String, selected: Set<String>, payment: Int, date: Date) throws -> SettlementPlan {
        let key = friendKey(friend)
        let items = friendDebtItems.filter { friendKey($0.friend) == key && selected.contains($0.id) }
        guard !selected.isEmpty, selected.count <= 200, items.count == selected.count,
              items.allSatisfy({ $0.balance != 0 }),
              date.timeIntervalSince1970.isFinite, date.timeIntervalSince1970 >= 0, date <= Date(), payment >= 0 else {
            throw settlementError("选择未结清账目，结算日期不能早于相关消费、退款或还款，不能晚于今天。", "Select outstanding items. Settlement must be on or after their expenses, refunds and repayments, and no later than today.", "Pilih rekod belum selesai. Tarikh penyelesaian mesti selepas belanja, pulangan dan bayaran hutang berkaitan, dan tidak lewat daripada hari ini.")
        }
        if let laterItem = items.first(where: { latestDebtDate($0) > date }) {
            let earliest = dateLabel(latestDebtDate(laterItem))
            throw settlementError(
                "「\(laterItem.expense.displayName)」有 \(earliest) 的消费、退款或还款记录，晚于本次付款日期。请核对原账单的相关日期。",
                "\(laterItem.expense.displayName) has an expense, refund or repayment dated \(earliest), after this payment. Check the dates on the original entry.",
                "\(laterItem.expense.displayName) mempunyai belanja, pulangan atau bayaran bertarikh \(earliest), selepas bayaran ini. Semak tarikh rekod asal.")
        }
        let receivable = items.reduce(0) { $0 + max(0, $1.balance) }
        let payable = items.reduce(0) { $0 + max(0, -$1.balance) }
        let net = receivable - payable
        guard payment <= abs(net) else { throw settlementError("实际转账不能超过抵扣后的净额。", "Payment cannot exceed the net balance after offsetting.", "Bayaran tidak boleh melebihi baki bersih selepas tolakan.") }
        let lines: [SettlementLine] = Self.settlementLines(items, payment: payment)
        guard lines.contains(where: { $0.applied != 0 }) else { throw settlementError("请输入转账金额或选择可抵扣的双方欠款。", "Enter a payment or select debts in both directions to offset.", "Masukkan bayaran atau pilih hutang kedua-dua arah untuk ditolak.") }
        return SettlementPlan(friend: key, name: items[0].friend, date: date, lines: lines, transfer: net >= 0 ? payment : -payment)
    }
    /// How a payment is spread over the chosen debts: what both sides owe cancels out first, then the money goes to them in order.
    static func settlementLines(_ items: [FriendDebtItem], payment: Int) -> [SettlementLine] {
        let receivable: Int = items.reduce(0) { $0 + max(0, $1.balance) }
        let payable: Int = items.reduce(0) { $0 + max(0, -$1.balance) }
        var collect: Int = min(receivable, payable) + (receivable > payable ? payment : 0)
        var pay: Int = min(receivable, payable) + (receivable < payable ? payment : 0)
        var lines: [SettlementLine] = []
        for item in items {
            let amount: Int
            if item.balance > 0 { amount = min(item.balance, collect); collect -= amount }
            else { amount = -min(-item.balance, pay); pay += amount }
            lines.append(SettlementLine(expense: item.expense, shareID: item.shareID, before: item.balance, applied: amount))
        }
        return lines
    }
    private func latestDebtDate(_ item: FriendDebtItem) -> Date {
        var dates = [item.expense.date] + (item.expense.refunds ?? []).map(\.date)
        if let share = item.expense.shares.first(where: { $0.id == item.shareID }) {
            dates += share.repayments.map(\.date) + (share.returns ?? []).map(\.date)
        }
        dates += settlements.filter { $0.active && $0.lines.contains { $0.id == item.id && $0.applied != 0 } }.map(\.date)
        return Calendar.app.startOfDay(for: dates.max() ?? item.expense.date)
    }
    @discardableResult mutating func confirmSettlement(_ plan: SettlementPlan, id: String = UUID().uuidString) throws -> String {
        let fresh = try settlementPlan(friend: plan.friend, selected: Set(plan.lines.map(\.id)), payment: abs(plan.transfer), date: plan.date)
        guard fresh == plan, !settlements.contains(where: { $0.id == id }) else {
            throw settlementError("账目或余额已改变，请重新预览结算。", "Entries or balances changed. Review the settlement again.", "Rekod atau baki berubah. Semak penyelesaian semula.")
        }
        var copy = self
        copy.settlements.append(FriendSettlement(id: id, friend: plan.friend, name: plan.name, date: plan.date, lines: plan.lines, transfer: plan.transfer))
        self = try copy.validated()
        return id
    }
    mutating func undoSettlement(id: String) throws {
        guard let i = settlements.firstIndex(where: { $0.id == id }), settlements[i].active else {
            throw settlementError("结算已撤销或不存在。", "Settlement was already undone or is missing.", "Penyelesaian telah dibatalkan atau tiada.")
        }
        var copy = self
        copy.settlements[i].voidedAt = Date()
        if let noticeID = copy.settlements[i].paymentNoticeID,
           let n = copy.tngNotices.firstIndex(where: { $0.id == noticeID && $0.settlementID == id }) {
            copy.tngNotices[n].settlementID = nil
            copy.tngNotices[n].settlementRoundingCents = nil
            copy.tngNotices[n].status = copy.tngNotices[n].kind == "incoming" ? "pending" : "transfer"
            // Keep the same bank record. Never recreate the misclassified expense or replay automation.
        }
        self = try copy.validated()
    }
    func paymentIdentity(_ notice: TNGNotice) -> String? {
        guard let reference = notice.bankReference, !reference.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return friendKey(notice.provider) + ":" + reference.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    }
    func requireUnusedPaymentReference(_ notice: TNGNotice) throws {
        guard let identity = paymentIdentity(notice) else { return }
        guard !tngNotices.contains(where: {
            $0.id != notice.id && (["recorded", "repayment", "reimbursement", "income", "ownTransfer", "settlement", "creditReturn"].contains($0.status) || $0.resolution == "ownTransfer")
            && paymentIdentity($0) == identity
        }) else { throw settlementError("该银行交易参考编号已入账或用于还款、收入、转账或其他结算。请先撤销原确认。", "This bank reference is already recorded or used for a repayment, income, transfer or settlement. Undo the original confirmation first.", "Rujukan bank ini telah direkod atau digunakan untuk bayaran hutang, pendapatan, pindahan atau penyelesaian. Batalkan pengesahan asal dahulu.") }
    }
    mutating func linkSettlementPayment(settlementID: String, noticeID: String, distinctConfirmed: Bool = false) throws {
        guard let s = settlements.firstIndex(where: { $0.id == settlementID }), settlements[s].active,
              settlements[s].paymentNoticeID == nil, let n = tngNotices.firstIndex(where: { $0.id == noticeID }) else {
            throw settlementError("此结算或付款已关联，请重新查看。", "Settlement or payment is already linked. Reopen it.", "Penyelesaian atau bayaran telah dipautkan. Buka semula.")
        }
        let record = settlements[s], notice = tngNotices[n]
        guard record.transfer != 0, notice.cents == abs(record.transfer) + (notice.settlementRoundingCents ?? 0), notice.settlementID == nil,
              notice.resolution == nil, (notice.repaymentIDs ?? []).isEmpty,
              ["pending", "transfer", "recorded"].contains(notice.status),
              (record.transfer > 0 ? notice.kind == "incoming" : ["payment", "transfer"].contains(notice.kind)),
              !notice.possibleDuplicate || distinctConfirmed,
              notice.date <= Date(),
              notice.date >= Calendar.app.startOfDay(for: record.date) else {
            throw settlementError("请核对付款金额、方向、日期及是否重复。只能关联尚未使用的付款。", "Check amount, direction, date and duplicates. Only an unused payment can be linked.", "Semak amaun, arah, tarikh dan pendua. Hanya bayaran belum digunakan boleh dipautkan.")
        }
        try requireUnusedPaymentReference(notice)
        var copy = self
        if let expenseID = notice.expenseID, let expense = expenses.first(where: { $0.id == expenseID }) {
            guard notice.status == "recorded", expense.paidByFriend == nil, expense.shares.isEmpty,
                  (expense.items ?? []).isEmpty, expense.reimbursement == nil, expense.charges == nil,
                  expense.refunded == 0, expense.recurringKey == nil, expense.cents == notice.cents, expense.source == notice.provider,
                  !hasActiveSettlement(expenseID: expenseID), tngNotices.filter({ $0.expenseID == expenseID }).count == 1 else {
                throw settlementError("此自动付款已有物品、分账、退款、报销、税费或其他关联。请先处理原账目。", "This automatic payment has items, splits, refunds, reimbursement, charges or other links. Resolve the original entry first.", "Bayaran automatik ini mempunyai item, bahagian, pulangan, tuntutan, caj atau pautan lain. Selesaikan rekod asal dahulu.")
            }
            copy.settlements[s].convertedPayment = expense
            copy.expenses.removeAll { $0.id == expenseID }
        }
        copy.settlements[s].paymentNoticeID = noticeID
        copy.tngNotices[n].expenseID = nil
        copy.tngNotices[n].status = "settlement"
        copy.tngNotices[n].settlementID = settlementID
        self = try copy.validated()
    }
    func validateSettlements() throws {
        guard settlements.count <= 10_000, Set(settlements.map(\.id)).count == settlements.count else { throw invalidSettlementData() }
        let byID = Dictionary(expenses.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var applied: [String: Int] = [:]
        var paymentIDs = Set<String>(), identities = Set<String>()
        // Dates have day precision in the editor. Preserve confirmation order
        // within a day, including notices recorded later with an earlier time.
        let ordered = settlements.enumerated().sorted {
            let lhs = Calendar.app.startOfDay(for: $0.element.date)
            let rhs = Calendar.app.startOfDay(for: $1.element.date)
            return lhs == rhs ? $0.offset < $1.offset : lhs < rhs
        }.map(\.element)
        for record in ordered {
            guard !record.id.isEmpty, record.id.count <= 200, !record.friend.isEmpty, record.friend == friendKey(record.friend),
                  record.name.count <= 200, friendKey(record.name) == record.friend, (1...200).contains(record.lines.count),
                  Set(record.lines.map(\.id)).count == record.lines.count, record.date.timeIntervalSince1970 >= 0,
                  record.date.timeIntervalSince1970 < 4_102_444_800,
                  record.transfer.magnitude <= 2_000_000_000_000,
                  record.lines.allSatisfy({ $0.before.magnitude <= 10_000_000_000 && $0.applied.magnitude <= 10_000_000_000 }),
                  record.lines.reduce(0, { $0 + $1.applied }) == record.transfer,
                  record.lines.contains(where: { $0.applied != 0 }) else { throw invalidSettlementData() }
            let receivable = record.lines.reduce(0) { $0 + max(0, $1.before) }
            let payable = record.lines.reduce(0) { $0 + max(0, -$1.before) }
            let net = receivable - payable
            guard abs(record.transfer) <= abs(net), record.transfer == 0 || (record.transfer > 0) == (net > 0),
                  record.lines.reduce(0, { $0 + max(0, $1.applied) }) == min(receivable, payable) + max(0, record.transfer),
                  record.lines.reduce(0, { $0 + max(0, -$1.applied) }) == min(receivable, payable) + max(0, -record.transfer) else { throw invalidSettlementData() }
            for line in record.lines {
                let snapshot = line.expense
                try snapshot.validateCharges()
                try snapshot.validateItems()
                guard snapshot.cents > 0, snapshot.cents <= 10_000_000_000, snapshot.shares.count <= 100,
                      snapshot.shares.allSatisfy({ $0.cents >= 0 && $0.cents <= snapshot.cents }),
                      (snapshot.refunds ?? []).count <= 10_000,
                      (snapshot.refunds ?? []).allSatisfy({ $0.personalCents >= 0 && $0.personalCents <= snapshot.cents }),
                      snapshot.personal >= 0, snapshot.merchant.count <= 200,
                      snapshot.date.timeIntervalSince1970 >= 0, snapshot.date.timeIntervalSince1970 < 4_102_444_800 else { throw invalidSettlementData() }
                guard abs(line.before) <= 10_000_000_000, abs(line.applied) <= abs(line.before),
                      line.applied == 0 || (line.applied > 0) == (line.before > 0), !line.expense.id.isEmpty else { throw invalidSettlementData() }
                guard record.active, line.applied != 0 else { continue }
                guard let current = byID[line.expense.id],
                      let expense = current.atSettlementRefunds(line.expense, date: record.date) else {
                    throw settlementError("已结算账目的金额、日期、分类、物品、付款人、分账或退款发生改变。请先撤销相关结算。", "A settled expense's amount, date, category, items, payer, shares or refunds changed. Undo its settlements first.", "Amaun, tarikh, kategori, item, pembayar, bahagian atau pulangan belanja diselesaikan berubah. Batalkan penyelesaian dahulu.")
                }
                guard record.date >= Calendar.app.startOfDay(for: expense.date) else { throw invalidSettlementData() }
                let base: Int
                if let shareID = line.shareID {
                    guard expense.paidByFriend == nil, let share = expense.shares.first(where: { $0.id == shareID }), friendKey(share.name) == record.friend else { throw invalidSettlementData() }
                    base = share.owed
                } else {
                    guard expense.paidByFriend.map(friendKey) == record.friend else { throw invalidSettlementData() }
                    base = -expense.owingToPayer
                }
                let available = base - (applied[line.id] ?? 0)
                guard line.applied > 0 ? available >= line.applied : available <= line.applied else { throw invalidSettlementData() }
                applied[line.id, default: 0] += line.applied
            }
            if record.active, let payment = record.paymentNoticeID {
                guard paymentIDs.insert(payment).inserted, let notice = tngNotices.first(where: { $0.id == payment }),
                      notice.settlementID == record.id, notice.status == "settlement", notice.expenseID == nil,
                      notice.resolution == nil, (notice.repaymentIDs ?? []).isEmpty,
                      record.transfer != 0, notice.cents == abs(record.transfer) + (notice.settlementRoundingCents ?? 0),
                      notice.settlementRoundingCents == nil || abs(record.transfer) == abs(net),
                      notice.date >= Calendar.app.startOfDay(for: record.date),
                      (record.transfer > 0 ? notice.kind == "incoming" : ["payment", "transfer"].contains(notice.kind)) else { throw invalidSettlementData() }
                if let identity = paymentIdentity(notice) { guard identities.insert(identity).inserted else { throw invalidSettlementData() } }
                try requireUnusedPaymentReference(notice)
            }
        }
        for notice in tngNotices where notice.settlementID != nil || notice.status == "settlement" {
            guard settlements.contains(where: { $0.active && $0.id == notice.settlementID && $0.paymentNoticeID == notice.id }) else { throw invalidSettlementData() }
        }
    }
}
