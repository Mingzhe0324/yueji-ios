import Foundation
import CryptoKit

struct TNGNotice: Codable, Identifiable, Equatable {
    var bankAccountID: String? = nil
    var place: ExpensePlace? = nil
    var id = UUID().uuidString
    var body: String
    var title: String
    var date: Date
    var usesReceivedDate: Bool
    var kind: String // payment, transfer, incoming, unknown
    var status: String // recorded, transfer, pending, ignored, repayment, income, ownTransfer
    var cents: Int?
    var party: String?
    var expenseID: String?
    var possibleDuplicate = false
    var recipient: String? = nil
    var resolvedFriend: String? = nil
    var repaymentIDs: [String]? = nil
    /// Explicitly accepted excess receipt, in cents; never added to debt repayments.
    var repaymentRoundingCents: Int? = nil
    var settlementRoundingCents: Int? = nil
    var reimbursementRoundingCents: Int? = nil
    var resolution: String? = nil
    var relatedRecordID: String? = nil
    var relatedRefundID: String? = nil
    var reviewReason: String? = nil
    var aiSuggestion: String? = nil
    var verifiedIncomingBalance: Bool? = nil
    var balanceHeldForReview: Bool? = nil
    var transferPeer: String? = nil
    var sourceBank: String? = nil
    var accountSuffix: String? = nil
    var bankReference: String? = nil
    /// What was paid in another currency, when the bank gives no ringgit amount.
    var foreignCurrency: String? = nil
    var foreignMinor: Int? = nil
    /// The person took it apart from an entry it had been joined with, so it isn't joined by itself again.
    var keptApart: Bool? = nil
    var note: String? = nil
    var settlementID: String? = nil
    /// The `IncomeKind` chosen when this incoming payment was confirmed as income.
    var incomeKind: String? = nil
    var receiptParts: [ReceiptPart]? = nil
    var creditUses: [ReceiptCreditUse]? = nil
    var expectedRefundExpenseID: String? = nil
    /// Local provenance for atomic statement-import undo, separate from user notes.
    var statementImport: StatementImportStamp? = nil
    var provider: String { sourceBank ?? "TNG" }
    /// Entered by hand: no bank or wallet sent anything, so there is no notification to show.
    var byHand: Bool { sourceBank == "手动" || sourceBank == "Manual" }
    var accountDirection: AccountDirection {
        switch kind { case "incoming": return .incoming; case "payment", "transfer": return .outgoing; default: return .neutral }
    }
}

extension TNGNotice {
    /// Fills in the shop, the amount and the card where they can be seen in words that no rule is sure of. It stays to be
    /// confirmed, and no balance moves before that.
    @discardableResult
    mutating func takeHint(title: String, body: String) -> Bool {
        guard kind == "unknown", party == nil, let hint = PaymentWords.hint(title: title, body: body) else { return false }
        party = hint.party
        take(hint)
        if cents != nil || foreign != nil { kind = "payment" }
        return true
    }
    private mutating func take(_ hint: PaymentWords.Hint) {
        cents = cents ?? hint.cents
        accountSuffix = accountSuffix ?? hint.suffix
        if let printed = hint.date { date = printed; usesReceivedDate = false }
        if cents == nil, let amount = hint.foreign {
            foreignCurrency = amount.code
            foreignMinor = amount.minor
            reviewReason = tr("外币付款。马币按汇率估算，银行实际扣的可能略有不同；核对后确认。", "Paid in another currency. The ringgit amount is worked out from the exchange rate and your bank's may differ a little. Check it, then confirm.", "Dibayar dalam mata wang lain. Amaun ringgit dikira daripada kadar pertukaran dan amaun bank anda mungkin berbeza sedikit. Semak, kemudian sahkan.")
        }
        balanceHeldForReview = true
    }
    /// The same from an AI that read the notice: only what the notice itself says is kept, and it waits for the person too.
    @discardableResult
    mutating func takeAnalysis(_ analysis: BankNotificationAnalysis?) -> Bool {
        guard kind == "unknown", party == nil, let seen = analysis?.seen(body: body, title: title) else { return false }
        party = seen.hint.party
        take(seen.hint)
        kind = seen.kind
        aiSuggestion = tr("AI 读出，并已和原文核对。请看一眼再确认。", "Read by AI and checked against the notice's own words. Have a look before you confirm.", "Dibaca oleh AI dan disemak dengan teks asal. Lihat dahulu sebelum mengesahkan.")
        return true
    }
    var foreign: PaymentWords.Foreign? {
        guard let foreignCurrency, let foreignMinor else { return nil }
        return PaymentWords.Foreign(code: foreignCurrency, minor: foreignMinor)
    }
    /// The amount as the bank gave it, in its own currency.
    var writtenAmount: String? { cents.map(money) ?? foreign.map { Currency.display($0.minor, $0.code) } }
    /// The last digits, when they are a card's.
    var cardSuffix: String? { accountSuffix.flatMap { $0.count == 4 && PaymentWords.namesCard(title + " " + body) ? $0 : nil } }
}

struct FilteredNotification: Codable, Identifiable, Equatable {
    var id = UUID().uuidString
    let body: String
    let title: String
    let provider: String
    let date: Date
}

extension Ledger {
    /// A payment in another currency, at the saved rate; nil when the ringgit amount is known or the rate isn't yet.
    func foreignAmount(of notice: TNGNotice) -> ForeignAmount? {
        guard notice.cents == nil, let paid = notice.foreign else { return nil }
        return try? foreignAmount(minor: paid.minor, code: paid.code)
    }
    /// The answers of the iPhone's own AI about notices that were waiting unread.
    @discardableResult
    mutating func takeAnalyses(_ answers: [String: BankNotificationAnalysis]) -> Int {
        var count = 0
        for i in tngNotices.indices {
            guard let answer = answers[tngNotices[i].id], tngNotices[i].status == "pending", tngNotices[i].takeAnalysis(answer) else { continue }
            if tngNotices[i].bankAccountID == nil { tngNotices[i].bankAccountID = automaticBankAccount(for: tngNotices[i]) }
            count += 1
        }
        return count
    }
    /// The entry another source already made of this very payment: the same shop and amount within two minutes. Each entry
    /// takes one notice from a source, so two coffees in a row stay two. A statement gives only the day, so it never counts.
    func sameEntry(as notice: TNGNotice) -> Expense? {
        guard notice.kind == "payment", notice.keptApart != true, notice.statementImport == nil, let party = notice.party, !party.isEmpty else { return nil }
        var taken: Set<String> = []
        for other in tngNotices where other.id != notice.id && (other.provider == notice.provider || other.statementImport != nil) {
            if let id = other.expenseID { taken.insert(id) }
            if other.resolution == "duplicate", let id = other.relatedRecordID { taken.insert(id) }
        }
        let same: [Expense] = expenses.filter { entry in
            guard entry.paidByFriend == nil, entry.source != notice.provider, entry.source != "固定消费", !taken.contains(entry.id),
                  abs(entry.date.timeIntervalSince(notice.date)) <= 120, sameShop(entry.merchant, party),
                  entry.bankAccountID == nil || notice.bankAccountID == nil || entry.bankAccountID == notice.bankAccountID else { return false }
            if let cents = notice.cents { return entry.cents == cents }
            return notice.foreign.map { entry.foreign?.currency == $0.code && entry.foreign?.minor == $0.minor } ?? false
        }
        return same.min { abs($0.date.timeIntervalSince(notice.date)) < abs($1.date.timeIntervalSince(notice.date)) }
    }
    /// One payment told of twice is one entry. The notice stays with it, and can be taken apart again.
    mutating func joinSameEntry(noticeID: String) -> Bool {
        guard let i = tngNotices.firstIndex(where: { $0.id == noticeID }), tngNotices[i].status == "pending", tngNotices[i].expenseID == nil,
              tngNotices[i].resolution == nil, tngNotices[i].settlementID == nil,
              let entry = sameEntry(as: tngNotices[i]), let e = expenses.firstIndex(where: { $0.id == entry.id }) else { return false }
        tngNotices[i].status = "ignored"
        tngNotices[i].resolution = "duplicate"
        tngNotices[i].relatedRecordID = entry.id
        if let accountID = tngNotices[i].bankAccountID, expenses[e].bankAccountID == nil { expenses[e].bankAccountID = accountID }
        rememberCard(of: tngNotices[i], accountID: expenses[e].bankAccountID)
        return true
    }
    static var joinedWords: String {
        tr("和账本里的是同一笔，已合在一起，只算一次。", "It is the same payment as one in your ledger. They are joined and counted once.", "Ia bayaran yang sama dengan satu dalam lejar anda. Ia digabungkan dan dikira sekali.")
    }
    /// Apple Pay or the person already told of this payment.
    func alreadyEntered(_ notice: TNGNotice) -> Bool {
        guard notice.kind == "payment", let party = notice.party else { return false }
        return expenses.contains { entry in
            guard entry.paidByFriend == nil, abs(entry.date.timeIntervalSince(notice.date)) <= 300, sameShop(entry.merchant, party) else { return false }
            if let cents = notice.cents { return entry.cents == cents }
            return notice.foreign.map { entry.foreign?.currency == $0.code && entry.foreign?.minor == $0.minor } ?? false
        }
    }
    /// From this many notices, old processed ones make room (the inbox holds 5,000).
    static let noticeRoomThreshold = 4500
    /// Keeps automatic recording from stopping at the 5,000-notice limit. Once 4,500 notices are kept, those older
    /// than 180 days that only record an entry or were set aside (what Clear processed notices removes) are let go.
    /// Entries, transfers, income, refunds, statement imports and anything still to review stay, and so do account
    /// balances and duplicate checks, which `seenEvents` keeps for every processed event. When nothing can go, or
    /// letting them go would change anything else, the ledger is left as it was.
    mutating func makeRoomForNotices(now: Date = Date()) {
        guard tngNotices.count >= Self.noticeRoomThreshold else { return }
        let cutoff: Date = now.addingTimeInterval(-180 * 86_400)
        var copy = self
        copy.tngNotices.removeAll { notice in
            notice.resolution == nil && (notice.status == "recorded" || notice.status == "ignored") && notice.date < cutoff
                && (notice.creditUses ?? []).isEmpty && (notice.receiptParts ?? []).isEmpty && notice.statementImport == nil
        }
        guard copy.tngNotices.count < tngNotices.count else { return }
        for account in bankAccounts where copy.bankBalance(account) != bankBalance(account) { return }
        guard let checked = try? copy.validated() else { return }
        self = checked
    }

    mutating func restoreFilteredNotification(id: String) throws {
        makeRoomForNotices()
        guard let item = filteredNotifications.first(where: { $0.id == id }), tngNotices.count < 5000 else { throw LedgerError.invalid("Notification changed") }
        var copy = self
        // An explicit recovery goes to review; it never posts spending automatically.
        if !copy.tngNotices.contains(where: { $0.id == id }) {
            var notice = TNGNotice(body: item.body, title: item.title, date: item.date, usesReceivedDate: true, kind: "unknown", status: "pending", cents: singleNotificationAmount(item.body), party: nil)
            notice.id = id
            notice.sourceBank = item.provider
            notice.possibleDuplicate = copy.tngNotices.contains { $0.provider == item.provider && $0.body == item.body }
            copy.tngNotices.append(notice)
        }
        copy.filteredNotifications.removeAll { $0.id == id }
        self = try copy.validated()
    }
}

extension Ledger {
    /// Presents existing notices without creating expenses or changing balances.
    func ledgerTNGTransfers(in month: Date, search: String = "") -> [TNGNotice] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        func found(_ notice: TNGNotice) -> Bool {
            if query.isEmpty { return true }
            let text: String = [notice.party ?? "", notice.recipient ?? "", notice.provider, tngSignedAmount(notice)].joined(separator: " ")
            if text.localizedCaseInsensitiveContains(query) { return true }
            guard let cents = notice.cents else { return false }
            return Self.amountMatches(query, cents)
        }
        return tngNotices.filter { notice in
            (notice.kind == "incoming" || notice.kind == "transfer" || notice.settlementID != nil || notice.status == "transfer" || notice.status == "creditReturn") &&
            ["income", "repayment", "reimbursement", "settlement", "ownTransfer", "creditReturn"].contains(notice.status) && notice.expenseID == nil &&
            Calendar.app.isDate(notice.date, equalTo: month, toGranularity: .month) &&
            found(notice)
        }.sorted { $0.date == $1.date ? $0.id < $1.id : $0.date > $1.date }
    }
    /// Logs delivery independently from whether a supported transaction was recognized.
    /// Unknown transaction-like bodies are retained for review without posting expenses.
    mutating func processTNGNotification(body: String, title: String = "", date: Date?, eventID: String?, sourceApp: String? = nil, analysis: BankNotificationAnalysis? = nil, automaticBalances: Bool = false) throws -> (accepted: Bool, message: String, expenseID: String?, noticeID: String?) {
        makeRoomForNotices()
        let previousCount = tngNotices.count
        var message = try receiveTNG(body: body, title: title, date: date, eventID: eventID, sourceApp: sourceApp, analysis: analysis, automaticBalances: automaticBalances)
        if tngNotices.count > previousCount, let notice = tngNotices.last, notice.status != "recorded" {
            let amount = notice.writtenAmount ?? tr("金额待确认", "Amount to review", "Amaun untuk semakan")
            let party = notice.party ?? String(notice.body.prefix(100))
            message += "\n" + sourceLabel(notice.provider) + " · " + amount + "\n" + party + "\n" + dateLabel(notice.date, time: true)
            if notice.kind == "transfer" {
                let suggested = merchantCategories[friendKey(party)] ?? guessCategory(party, description: notice.body)
                message += "\n" + tr("建议分类（用途待确认）：", "Suggested category (purpose unconfirmed): ", "Cadangan kategori (tujuan belum disahkan): ") + categoryLabel(suggested)
            }
        }
        if tngNotices.count > previousCount, let notice = tngNotices.last, transferMatch(for: notice) != nil {
            message += "\n" + tr("看起来是一笔转账的另一边。打开它，点一下就能合并。", "It looks like the other half of a transfer. Open it and join them with one tap.", "Nampaknya separuh lagi satu pindahan. Buka dan gabungkan dengan satu ketikan.")
        }
        let parsed = parseFinancialNotification(body, title: title, sourceApp: sourceApp)
        let accepted = parsed != nil || (automaticBalances && analysis?.checked(body: body, title: title, source: sourceApp) != nil)
        let savedNotice = tngNotices.count > previousCount ? tngNotices.last : nil
        let outcome: String
        if let notice = savedNotice {
            outcome = notice.status == "recorded" || notice.resolution == "ownTransfer" ? "saved" : (notice.possibleDuplicate ? "duplicate" : "pending")
        } else { outcome = accepted ? "duplicate" : "ignored" }
        logAutomation(source: savedNotice?.provider ?? parsed?.sourceBank ?? "银行 / TNG", outcome: outcome, detail: message)
        return (accepted, message, savedNotice?.expenseID, savedNotice?.id)
    }
    /// Wallets a bank or card can only top up, never buy from, so the payee alone says it is a top-up.
    static let topUpOnlyWallets: [(name: String, institutions: [String], payee: String)] = [
        ("TNG", ["TNG eWallet", "TNG Card"], #"\btng\b|\btouch\s*['’]?\s*n\s*['’]?\s*go\b"#),
        ("YouTrip", ["YouTrip"], #"\byou\s?trip\b"#)
    ]

    /// A payment that puts money onto the person's own wallet or card is a top-up, not spending:
    /// the TNG eWallet paying for a TNG card reload, or a bank or card paying Touch 'n Go or YouTrip.
    /// Only while that wallet is tracked; otherwise the money really leaves what YueJi follows.
    /// Phone credit ("Hotlink reload") stays spending, because it names no card.
    /// Returns the wallet's name for the review note.
    func ownWalletTopUp(party: String, text: String, sourceBank: String) -> String? {
        let tracked = Set(bankAccounts.compactMap(\.institution))
        if sourceBank == "TNG" {
            let words = party + " " + text
            let cardReload = notificationMatches(words, #"\b(?:reload|top[- ]?up|tambah nilai)\b|充值|增值"#) &&
                notificationMatches(words, #"\b(?:card|kad|nfc)\b|卡"#)
            return cardReload && tracked.contains("TNG Card") ? "TNG" : nil
        }
        for wallet in Ledger.topUpOnlyWallets where wallet.name != sourceBank && !tracked.isDisjoint(with: wallet.institutions) {
            if notificationMatches(party, wallet.payee) { return wallet.name }
        }
        return nil
    }

    /// A transfer recorded from one side's notification waits for the other side's. The other side
    /// arrives within minutes with the same amount on the transfer's other account; it is linked,
    /// never counted again, because the transfer already moved both balances.
    func waitingTransfer(for notice: TNGNotice) -> BankTransfer? {
        guard notice.bankAccountID != nil, !notice.possibleDuplicate, notice.settlementID == nil, notice.resolution == nil,
              let incoming = transferWay(notice) else { return nil }
        // Words no rule reads are enough here, unless they tell of a purchase, a refund or cash.
        if notice.kind == "unknown" {
            let words: String = notice.title + " " + notice.body
            guard cashMachineMove(words) == nil,
                  !notificationMatches(words, #"\b(?:refund|reversal|reversed|cash\s?back|purchase|spent|charged|merchant|loan|salary|dividend|interest|pulangan|pembelian|gaji)\b|退款|返现|消费|工资|利息"#),
                  incoming || !notificationMatches(words, #"\b(?:paid|payment|bayaran|pembayaran|dibayar|membayar)\b|付款|支付"#) else { return nil }
        }
        let matches: [BankTransfer] = bankTransfers.filter { transferAwaits($0, notice, incoming: incoming) }
        return matches.count == 1 ? matches[0] : nil
    }

    /// Links a notice that just arrived to the transfer waiting for it, and says so. Nil when none does, or when anything
    /// is unclear: the notice then stays in the inbox.
    mutating func linkWaitingTransfer(_ notice: TNGNotice) -> String? {
        guard let waiting = waitingTransfer(for: notice) else { return nil }
        do {
            try resolveOwnAccountTransfer(noticeIDs: [notice.id], fromAccountID: waiting.fromAccountID, toAccountID: waiting.toAccountID,
                                          cents: waiting.cents, date: waiting.date, existingTransferID: waiting.id)
        } catch { return nil }
        let from = bankAccounts.first { $0.id == waiting.fromAccountID }?.name ?? "—"
        let to = bankAccounts.first { $0.id == waiting.toAccountID }?.name ?? "—"
        return tr("已关联到转账 \(from) → \(to)，两边余额已记过，不会重复计算。",
                  LocalizedPhrase("Linked to your transfer \(from) → \(to). Both balances were already updated, so nothing is counted twice."),
                  "Dipautkan ke pindahan \(from) → \(to). Kedua-dua baki sudah dikemas kini, jadi tiada yang dikira dua kali.")
    }

    mutating func receiveTNG(body: String, title: String = "", date: Date?, eventID: String?, now: Date = Date(), sourceApp: String? = nil, analysis: BankNotificationAnalysis? = nil, automaticBalances: Bool = false) throws -> String {
        if let sourceApp, !sourceApp.isEmpty, !validFinancialSource(sourceApp) { throw LedgerError.invalid("通知来源名称无效。") }
        let text = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.count <= 8000, title.count <= 500 else {
            throw reviewError("通知正文为空或过长，请把 TNG 通知的 Body 传入。", "Notification body is empty or too long. Pass the TNG notification Body.", "Teks notifikasi kosong atau terlalu panjang. Hantar Body notifikasi TNG.")
        }
        // Supported templates can post transactions; unknown financial text stays pending.
        guard !isNonTransactionNotification(text, title: title) else {
            if isPromotionalNotification(text, title: title), !isSensitiveNotification(text, title: title),
               !filteredNotifications.contains(where: { $0.body == text && $0.title == title && $0.provider == notificationProvider(sourceApp: sourceApp, title: title, body: text) }) {
                let timestamp = date ?? now
                if timestamp.timeIntervalSince1970 >= 0 && timestamp.timeIntervalSince1970 < 4_102_444_800 {
                    filteredNotifications.append(FilteredNotification(body: text, title: title, provider: notificationProvider(sourceApp: sourceApp, title: title, body: text), date: timestamp))
                    filteredNotifications = Array(filteredNotifications.suffix(50))
                }
            }
            return tr("已忽略：推广、验证码、失败或非交易通知。", "Ignored: promotion, OTP, failure or non-transaction notice.", "Diabaikan: promosi, OTP, kegagalan atau bukan transaksi.")
        }
        let local = parseFinancialNotification(text, title: title, sourceApp: sourceApp)
        let proposed = automaticBalances ? analysis?.checked(body: text, title: title, source: sourceApp) : nil
        // Known grammars win. AI may add corroborated peer metadata, never reverse
        // a locally parsed direction, change the amount, or replace its timestamp.
        var selected = local ?? proposed
        if let proposed, let local, proposed.kind == local.kind, proposed.cents == local.cents {
            selected?.transferPeer = proposed.transferPeer
            if local.accountSuffix == nil { selected?.accountSuffix = proposed.accountSuffix }
        }
        guard let verified = selected else {
            guard shouldReviewFinancialNotification(text, title: title) else {
                return tr("已忽略：推广、验证码、失败或非交易通知。", "Ignored: promotion, OTP, failure or non-transaction notice.", "Diabaikan: promosi, OTP, kegagalan atau bukan transaksi.")
            }
            let timestamp = date ?? now
            let explicitReference = eventID?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard explicitReference.count <= 500 else { throw LedgerError.invalid("交易标识过长。") }
            let reference = notificationReference(text) ?? (explicitReference.isEmpty ? nil : explicitReference)
            let provider = notificationProvider(sourceApp: sourceApp, title: title, body: text)
            if let reference, tngNotices.contains(where: { $0.provider == provider && $0.bankReference == reference }) {
                return tr("此交易编号的通知已保留，未重复添加。", "A notice with this transaction ID is already kept. No duplicate was added.", "Notifikasi dengan ID transaksi ini telah disimpan. Tiada pendua ditambah.")
            }
            guard timestamp.timeIntervalSince1970 >= 0, timestamp.timeIntervalSince1970 < 4_102_444_800 else { throw LedgerError.invalid("交易日期无效。") }
            guard tngNotices.count < 5000 else { throw LedgerError.invalid("通知记录已达上限。") }
            if tngNotices.contains(where: { ($0.kind == "unknown" || $0.status == "pending") && $0.body == text && $0.title == title && abs($0.date.timeIntervalSince(timestamp)) < 300 }) {
                return tr("相同未识别通知已保留，未重复添加。", "The same unrecognised notification is already kept. No duplicate was added.", "Notifikasi tidak dikenal pasti yang sama telah disimpan. Tiada pendua ditambah.")
            }
            var notice = TNGNotice(body: text, title: title, date: timestamp, usesReceivedDate: true, kind: "unknown", status: "pending", cents: nil, party: nil)
            notice.reviewReason = financialReviewReason(text)
            notice.sourceBank = provider
            notice.bankAccountID = automaticBankAccount(source: provider, suffix: nil)
            notice.cents = singleNotificationAmount(text)
            notice.bankReference = reference
            if !notice.takeHint(title: title, body: text) { notice.takeAnalysis(analysis) }
            if notice.accountSuffix == nil { notice.accountSuffix = PaymentWords.ownDigits(text) }
            // A card named in the notice says more than the bank alone.
            notice.bankAccountID = automaticBankAccount(for: notice) ?? (notice.cardSuffix == nil ? notice.bankAccountID : nil)
            notice.possibleDuplicate = alreadyEntered(notice)
            // Typed in at the machine before the bank's own notice came: very likely the same cash, so that is asked first.
            if cashMachineMove(title + " " + text) == .into, let cents = notice.cents {
                let linked: Set<String> = Set(tngNotices.compactMap { $0.resolution == "duplicate" ? $0.relatedRecordID : nil })
                notice.possibleDuplicate = duplicateNoticeCandidates(notice).contains { other in
                    other.byHand && other.kind == "incoming" && other.cents == cents && !linked.contains(other.id)
                        && abs(other.date.timeIntervalSince(timestamp)) <= 86_400
                }
            }
            tngNotices.append(notice)
            if joinSameEntry(noticeID: notice.id) { return Self.joinedWords }
            if let linked = linkWaitingTransfer(notice) { return linked }
            return tr("交易通知已保留待确认，未计入消费。", "Transaction notification kept for review; excluded from spending.", "Notifikasi transaksi disimpan untuk semakan; tidak dikira sebagai belanja.")
        }
        let timestamp = verified.transactionDate ?? date ?? now
        guard timestamp.timeIntervalSince1970 >= 0, timestamp.timeIntervalSince1970 < 4_102_444_800 else { throw LedgerError.invalid("交易金额或日期无效。") }
        let explicit = eventID?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard explicit.count <= 500 else { throw LedgerError.invalid("交易金额或日期无效。") }
        let referenceKey = verified.reference.map { "bank:" + verified.sourceBank + ":" + verified.kind + ":" + (verified.accountSuffix ?? "") + ":" + $0 }
        let identity = referenceKey ?? (explicit.isEmpty ? nil : (verified.sourceBank == "TNG" ? explicit : verified.sourceBank + ":" + verified.kind + ":" + explicit))
        let eventKey = identity.map { "tng:" + SHA256.hash(data: Data($0.utf8)).map { String(format: "%02x", $0) }.joined() }
        // A constant Shortcut input must not suppress unrelated payments forever.
        // Verified bank references remain authoritative; external IDs also require matching content.
        if let eventKey, seenEvents.contains(eventKey), verified.reference != nil || !tngNotices.contains(where: {
            $0.provider == verified.sourceBank && $0.bankReference == explicit
        }) || tngNotices.contains(where: {
            $0.provider == verified.sourceBank && $0.bankReference == explicit &&
            $0.kind == verified.kind && $0.cents == verified.cents &&
            merchantIdentity($0.party ?? "") == merchantIdentity(verified.party)
        }) { return tr("相同交易标识及交易内容已处理，未重复记录。", "This transaction was already processed.", "Transaksi ini sudah diproses.") }
        guard tngNotices.count < 5000 else { throw reviewError("TNG 通知记录已达上限，请先导出备份并清理已处理通知。", "TNG inbox is full. Export a backup and clear processed notices.", "Peti TNG penuh. Eksport sandaran dan kosongkan notifikasi selesai.") }
        let parsed: TNGParsed? = verified
        let partyKey = merchantIdentity(verified.party)
        let suppliedReference = verified.reference ?? (explicit.isEmpty ? nil : explicit)
        var duplicateProbe = verified
        duplicateProbe.reference = suppliedReference
        let incomingAccount = automaticBankAccount(source: verified.sourceBank, suffix: verified.accountSuffix, words: title + " " + text)
        let incomingDuplicate = verified.kind == "incoming" && tngNotices.contains { old in
            old.kind == "incoming" && old.status != "ignored" && old.provider != verified.sourceBank &&
            old.cents == verified.cents && incomingAccount != nil && old.bankAccountID == incomingAccount &&
            !partyKey.isEmpty && merchantIdentity(old.party ?? "") == partyKey && abs(old.date.timeIntervalSince(timestamp)) <= 3 * 86400
        }
        let crossSourceDuplicate = hasCrossSourcePaymentCandidate(duplicateProbe, date: timestamp) || hasCrossSourceSettlementCandidate(duplicateProbe, date: timestamp) || incomingDuplicate
        let duplicate = tngNotices.contains { old in
            guard old.provider == verified.sourceBank, old.accountSuffix == verified.accountSuffix else { return false }
            if let previous = old.bankReference, let current = suppliedReference, previous != current { return false }
            let window: TimeInterval = verified.transactionDate != nil || date != nil ? 120 : 300
            guard abs(old.date.timeIntervalSince(timestamp)) <= window else { return false }
            if friendKey(old.body) == friendKey(text) { return true }
            return old.kind == verified.kind && old.cents == verified.cents && merchantIdentity(old.party ?? "") == partyKey
        }
        var notice = TNGNotice(body: text, title: title, date: timestamp, usesReceivedDate: verified.transactionDate == nil && (verified.sourceBank != "TNG" || date == nil), kind: parsed?.kind ?? "unknown", status: "pending", cents: parsed?.cents, party: parsed?.party, possibleDuplicate: duplicate || crossSourceDuplicate, recipient: parsed?.recipient, sourceBank: verified.sourceBank == "TNG" ? nil : verified.sourceBank, accountSuffix: verified.accountSuffix, bankReference: suppliedReference)
        notice.bankAccountID = automaticBankAccount(source: verified.sourceBank, suffix: verified.accountSuffix, words: title + " " + text)
        if notice.bankAccountID == nil {
            notice.reviewReason = accountMatchExplanation(source: verified.sourceBank, suffix: verified.accountSuffix)
        }
        notice.transferPeer = verified.transferPeer
        if parseGrabRefundNotice(text, title: title, sourceApp: sourceApp) != nil {
            notice.bankAccountID = nil
            notice.balanceHeldForReview = true
            notice.reviewReason = tr("Grab 已发起退款，请确认原账单及实际到账账户。", "Grab issued a refund. Confirm the original purchase and the account actually credited.", "Grab telah memulakan bayaran balik. Sahkan pembelian asal dan akaun yang benar-benar dikreditkan.")
        }
        if automaticBalances {
            notice.verifiedIncomingBalance = verified.kind == "incoming" && notice.bankAccountID != nil && !duplicate && !crossSourceDuplicate
            notice.aiSuggestion = proposed != nil
                ? tr("Gemini：提取结果已通过原文与金额校验。", "Gemini extraction passed original-text and amount checks.", "Pengekstrakan Gemini lulus semakan teks asal dan amaun.")
                : tr("本机规则已识别；Gemini 未提供可用结果。", "Recognised by local rules; Gemini did not provide a usable result.", "Dikenal pasti oleh peraturan setempat; Gemini tidak memberikan hasil yang boleh digunakan.")
        }
        var toppedUp: String? = nil
        if let parsed, parsed.kind == "payment" {
            toppedUp = ownWalletTopUp(party: parsed.party, text: title + " " + text, sourceBank: verified.sourceBank)
        }
        let ownTopUp = toppedUp != nil
        if let wallet = toppedUp {
            notice.reviewReason = tr("看起来是充值到自己的 \(wallet)，钱还在你手上，所以未计入消费。请确认为账户转账。",
                                     LocalizedPhrase("Looks like a top-up of your own \(wallet). The money is still yours, so it isn't counted as spending. Confirm it as an account transfer."),
                                     "Nampaknya tambah nilai \(wallet) anda sendiri. Wang masih milik anda, jadi tidak dikira sebagai belanja. Sahkan sebagai pindahan akaun.")
        }
        if !duplicate, !ownTopUp, sameEntry(as: notice) != nil {
            tngNotices.append(notice)
            if let eventKey { seenEvents.insert(eventKey) }
            if joinSameEntry(noticeID: notice.id) { return Self.joinedWords }
            tngNotices.removeLast()
        }
        if let parsed, !duplicate, !crossSourceDuplicate, !ownTopUp {
            if parsed.kind == "payment", (!automaticBalances && parsed.sourceBank != "Grab Card") || notice.bankAccountID != nil {
                let entry = Expense(bankAccountID: notice.bankAccountID, merchant: parsed.party, cents: parsed.cents, date: timestamp, category: merchantCategories[friendKey(parsed.party)] ?? guessCategory(parsed.party, description: title + " " + text), source: parsed.sourceBank, transactionReference: suppliedReference, timeSource: verified.transactionDate == nil ? "notification" : "supplied")
                expenses.append(entry); notice.expenseID = entry.id; notice.status = "recorded"
            } else if parsed.kind == "transfer" { notice.status = "transfer" }
        }
        tngNotices.append(notice)
        if let eventKey { seenEvents.insert(eventKey) }
        // The other side of a transfer already recorded: link it so it isn't handled twice.
        // A card payment is never taken for a transfer's evidence unless it is a top-up.
        if notice.kind != "payment" || ownTopUp, let linked = linkWaitingTransfer(notice) { return linked }
        // Both halves are here and the money is the person's own, as it was before.
        if let joined = joinOwnTransfer(noticeID: notice.id) {
            let from = bankAccounts.first { $0.id == joined.fromAccountID }?.name ?? "—"
            let to = bankAccounts.first { $0.id == joined.toAccountID }?.name ?? "—"
            return tr("已记为转账 \(from) → \(to)，两条通知合为一笔，只算一次。",
                      LocalizedPhrase("Recorded as a transfer \(from) → \(to). Both notices are joined and counted once."),
                      "Direkod sebagai pindahan \(from) → \(to). Kedua-dua notifikasi digabungkan dan dikira sekali.")
        }
        if notice.verifiedIncomingBalance == true {
            return tr("收款已更新匹配账户余额，用途待确认；尚未计入收入。", "Receipt updated the matched account balance. Purpose is awaiting review; not counted as income.", "Penerimaan mengemas kini baki akaun sepadan. Tujuan menunggu semakan; belum dikira sebagai pendapatan.")
        }
        if notice.kind == "incoming" { return tr("收款已显示在账本，待确认用途；尚未抵扣欠款或计入收入。若是收入，确认后可加入本月预算。", "Incoming money is in your ledger for review; no debt or income changed. If it's income, confirm it to add it to this month's budget.", "Wang diterima menunggu semakan; hutang dan pendapatan belum berubah. Jika ia pendapatan, sahkan untuk menambahnya ke bajet bulan ini.") }
        if duplicate || crossSourceDuplicate { return tr("疑似重复，已保留待确认，未再次计入消费。", "Possible duplicate retained for review, not added to spending.", "Kemungkinan pendua disimpan untuk semakan, tidak ditambah kepada belanja.") }
        if ownTopUp { return notice.reviewReason ?? "" }
        if notice.status == "recorded", let expenseID = notice.expenseID,
           let entry = expenses.first(where: { $0.id == expenseID }) {
            let accountStatus = entry.bankAccountID == nil
                ? "\n" + tr("账户未分配，尚未扣账户余额。", "Account unassigned; account balance has not been reduced.", "Akaun belum ditetapkan; baki akaun belum ditolak.") + "\n" + (notice.reviewReason ?? "")
                : ""
            return tr("已记消费\n", "Expense recorded\n", "Belanja direkod\n") + automaticExpenseDetail(entry) + accountStatus
        }
        if notice.status == "transfer" { return tr("转出已显示在账本，尚未计入消费。", "Outgoing transfer is in your ledger, excluded from spending.", "Pindahan disimpan, tidak dikira sebagai belanja.") }
        return tr("通知已保存到待确认，未计入消费。", "Notification saved for review, excluded from spending.", "Notifikasi disimpan untuk semakan, tidak dikira sebagai belanja.")
    }
    mutating func confirmTNGExpense(id: String, merchant: String, cents: Int, date: Date, category: String, remember: Bool = false, items: [ExpenseItem] = [], entryDescription: String = "") throws {
        let description = entryDescription.trimmingCharacters(in: .whitespacesAndNewlines)
        guard description.count <= 2000 else { throw LedgerError.invalid("交易描述过长。") }
        guard let i = tngNotices.firstIndex(where: { $0.id == id }), tngNotices[i].expenseID == nil, tngNotices[i].kind != "incoming", ["pending", "transfer"].contains(tngNotices[i].status),
              cents > 0, cents <= 10_000_000_000, !merchant.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              merchant.count <= 200, categoryNames.contains(category), date.timeIntervalSince1970 >= 0, date.timeIntervalSince1970 < 4_102_444_800 else { throw LedgerError.invalid("付款或分账数据无效。") }
        var expense = Expense(merchant: merchant.trimmingCharacters(in: .whitespacesAndNewlines), cents: cents, date: date, category: category, source: tngNotices[i].provider, transactionReference: tngNotices[i].bankReference)
        expense.bankAccountID = tngNotices[i].bankAccountID
        expense.timeSource = date == tngNotices[i].date ? (tngNotices[i].usesReceivedDate ? (tngNotices[i].provider == "Apple Pay" ? "received" : "notification") : "supplied") : "edited"
        expense.note = tngNotices[i].note
        expense.entryDescription = description.isEmpty ? nil : description
        expense.place = tngNotices.first(where: { $0.id == id })?.place
        expense = try expense.replacingItems(items, allowedCategories: categoryNames)
        expenses.append(expense); tngNotices[i].expenseID = expense.id; tngNotices[i].status = "recorded"
        if remember && items.isEmpty { merchantCategories[friendKey(expense.merchant)] = category }
    }
    mutating func excludeTNG(id: String) throws {
        guard let i = tngNotices.firstIndex(where: { $0.id == id }) else { return }
        guard tngNotices[i].settlementID == nil else { throw settlementError("请先在结算详情撤销结算。", "Undo the settlement from its details first.", "Batalkan penyelesaian daripada butirannya dahulu.") }
        guard tngNotices[i].resolution == nil else { throw LedgerError.invalid("请先撤销已有退款或转账关联。") }
        if tngNotices[i].kind == "incoming" {
            guard tngNotices[i].status == "pending" else { throw LedgerError.invalid("Reopen incoming review before excluding") }
        }
        if let expenseID = tngNotices[i].expenseID, let entry = expenses.first(where: { $0.id == expenseID }) {
            guard entry.shares.isEmpty, (entry.refunds ?? []).isEmpty, entry.reimbursement == nil, entry.charges == nil else {
                throw reviewError("此账目已有分账、退款、报销或税费，请先在账本处理，避免丢失记录。", "Resolve existing splits, refunds, reimbursement or charges in the ledger first.", "Selesaikan bahagian, pulangan, tuntutan atau caj dalam lejar dahulu.")
            }
            expenses.removeAll { $0.id == expenseID }
            tngNotices[i].note = entry.note
        }
        tngNotices[i].status = "ignored" // Keep linkage as a tombstone: no accidental replay.
    }
    mutating func reopenExcludedNotice(id: String) throws {
        guard let i = tngNotices.firstIndex(where: { $0.id == id }),
              tngNotices[i].status == "ignored", tngNotices[i].resolution == nil else {
            throw LedgerError.invalid("通知已改变；有关联的记录请先撤销关联。")
        }
        if let linked = tngNotices[i].expenseID, expenses.contains(where: { $0.id == linked }) {
            throw LedgerError.invalid("关联消费仍存在，请先核对，避免重复入账。")
        }
        // Explicit user action reopens review, never silently recreates spending.
        tngNotices[i].expenseID = nil
        tngNotices[i].status = tngNotices[i].kind == "transfer" ? "transfer" : "pending"
    }
    mutating func setNoticeNote(id: String, note: String) throws {
        guard note.count <= 2000, let i = tngNotices.firstIndex(where: { $0.id == id }) else {
            throw LedgerError.invalid("备注最多 2000 字，或通知已删除。")
        }
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        tngNotices[i].note = trimmed.isEmpty ? nil : trimmed
        if let linked = tngNotices[i].expenseID, let e = expenses.firstIndex(where: { $0.id == linked }) {
            expenses[e].note = tngNotices[i].note
        }
    }
}

extension Ledger {
    /// Atomically connect the full editor's entry to the notice that seeded it.
    mutating func saveNoticeExpense(_ entry: Expense, notice: TNGNotice) throws {
        guard let i = tngNotices.firstIndex(where: { $0.id == notice.id }), tngNotices[i] == notice,
              notice.expenseID == nil, notice.kind != "incoming", ["pending", "transfer"].contains(notice.status),
              !expenses.contains(where: { $0.id == entry.id }), entry.paidByFriend == nil else {
            throw reviewError("通知已改变，请重新打开核对。", "Notification changed. Reopen and review it.", "Notifikasi berubah. Buka dan semak semula.")
        }
        try requireUnusedPaymentReference(notice)
        var copy = self
        var saved = entry
        saved.source = notice.provider
        saved.transactionReference = notice.bankReference
        saved.note = notice.note
        saved.timeSource = saved.date == notice.date ? (notice.usesReceivedDate ? "notification" : "supplied") : "edited"
        copy.expenses.append(saved)
        copy.tngNotices[i].expenseID = saved.id
        copy.tngNotices[i].status = "recorded"
        copy.tngNotices[i].bankAccountID = saved.bankAccountID
        copy.rememberCard(of: copy.tngNotices[i], accountID: saved.bankAccountID)
        self = try copy.validated()
    }
    mutating func resolveTNGIncoming(id: String, purpose: String, friend: String = "", date: Date, distinctConfirmed: Bool = false, selectedExpenseIDs: Set<String>? = nil, incomeKind: IncomeKind? = nil, roundingCents: Int = 0, reimbursementExpenseID: String? = nil, reimbursementExpenseIDs: Set<String>? = nil) throws {
        guard roundingCents >= 0, roundingCents == 0 || purpose == "reimbursement" || (purpose == "repayment" && roundingCents <= 100) else { throw LedgerError.invalid("Invalid receipt rounding") }
        guard let i = tngNotices.firstIndex(where: { $0.id == id }), tngNotices[i].kind == "incoming",
              tngNotices[i].status == "pending", let cents = tngNotices[i].cents,
              ["repayment", "reimbursement", "income", "ownTransfer", "ignored"].contains(purpose),
              date.timeIntervalSince1970 >= 0, date <= Date(),
              !tngNotices[i].possibleDuplicate || distinctConfirmed || purpose == "ignored" else {
            throw reviewError("请核对收款日期、用途及是否重复。", "Check receipt date, purpose and duplicate status.", "Semak tarikh, tujuan dan status pendua.")
        }
        if purpose != "ignored" { try requireUnusedPaymentReference(tngNotices[i]) }
        var copy = self
        if purpose == "repayment" {
            let key = friendKey(friend)
            guard !key.isEmpty else { throw LedgerError.invalid("Select a person") }
            let before = Set(copy.expenses.flatMap { $0.shares.flatMap { $0.repayments.map(\.id) } })
            if roundingCents > 0 {
                guard let selectedExpenseIDs,
                      try copy.incomingRepaymentRounding(friend: key, cents: cents, date: date, selected: selectedExpenseIDs) == roundingCents else { throw LedgerError.invalid("Repayment rounding changed. Review again.") }
            }
            try copy.batchRepay(friend: key, cents: cents - roundingCents, date: date, selectedExpenseIDs: selectedExpenseIDs)
            copy.tngNotices[i].repaymentRoundingCents = roundingCents > 0 ? roundingCents : nil
            copy.tngNotices[i].repaymentIDs = copy.expenses.flatMap { $0.shares.flatMap { $0.repayments.map(\.id) } }.filter { !before.contains($0) }
            copy.tngNotices[i].resolvedFriend = key
        }
        if purpose == "reimbursement" {
            let selected = reimbursementExpenseIDs ?? Set([reimbursementExpenseID].compactMap { $0 })
            let lines = try copy.previewReimbursement(cents: cents, date: date, selected: selected, roundingCents: roundingCents)
            for line in lines {
                guard let entry = copy.expenses.first(where: { $0.id == line.expenseID }) else { throw LedgerError.invalid("Entry changed") }
                try copy.receiveReimbursement(expense: entry, receipt: ReimbursementReceipt(cents: line.cents, date: date, noticeID: id))
            }
            copy.tngNotices[i].reimbursementRoundingCents = roundingCents > 0 ? roundingCents : nil
        }
        copy.tngNotices[i].date = date
        copy.tngNotices[i].status = purpose
        copy.tngNotices[i].incomeKind = purpose == "income" ? (incomeKind ?? .other).rawValue : nil
        self = try copy.validated()
    }
    /// The received payment that recorded a repayment, if it wasn't entered by hand.
    func noticeOfRepayment(_ repaymentID: String) -> TNGNotice? {
        for notice in tngNotices {
            if (notice.repaymentIDs ?? []).contains(repaymentID) { return notice }
            for use in notice.creditUses ?? [] where use.repaymentIDs.contains(repaymentID) { return notice }
        }
        return nil
    }
    /// Undoes one repayment. One recorded from a received payment takes that payment back to review too, so the
    /// money is never left marked as a repayment of a debt that is open again.
    mutating func undoRepayment(expenseID: String, shareID: String, repaymentID: String) throws {
        if let notice = noticeOfRepayment(repaymentID) {
            for use in notice.creditUses ?? [] where use.repaymentIDs.contains(repaymentID) {
                try undoReceiptCreditUse(receiptID: notice.id, useID: use.id)
                return
            }
            try reopenTNGIncoming(id: notice.id)
            return
        }
        guard let e = expenses.firstIndex(where: { $0.id == expenseID }),
              let s = expenses[e].shares.firstIndex(where: { $0.id == shareID }) else { throw LedgerError.invalid("Entry changed. Reopen it.") }
        expenses[e].shares[s].repayments.removeAll { $0.id == repaymentID }
    }
    /// Reopening for review also takes the income out of any budget; the detail screen explains
    /// the budget change before the person confirms.
    mutating func reopenTNGIncoming(id: String) throws {
        guard (tngNotices.first(where: { $0.id == id })?.creditUses ?? []).isEmpty else {
            throw LedgerError.invalid(tr("请先撤销这笔收款的余额抵扣或退回记录。", "Undo credit applications or returns first.", "Batalkan penggunaan atau pemulangan baki dahulu."))
        }
        guard tngNotices.first(where: { $0.id == id })?.settlementID == nil else { throw settlementError("请先在结算详情撤销结算。", "Undo the settlement from its details first.", "Batalkan penyelesaian daripada butirannya dahulu.") }
        if tngNotices.first(where: { $0.id == id })?.resolution != nil {
            try reopenResolvedNotice(id: id); return
        }
        guard let i = tngNotices.firstIndex(where: { $0.id == id }), tngNotices[i].kind == "incoming", tngNotices[i].status != "pending" else { throw LedgerError.invalid("Record changed") }
        var copy = self
        for e in copy.expenses.indices {
            copy.expenses[e].reimbursement?.receipts.removeAll { $0.noticeID == id }
        }
        let ids = Set(copy.tngNotices[i].repaymentIDs ?? [])
        for e in copy.expenses.indices {
            for s in copy.expenses[e].shares.indices {
                copy.expenses[e].shares[s].repayments.removeAll { ids.contains($0.id) }
            }
        }
        copy.tngNotices[i].repaymentIDs = nil; copy.tngNotices[i].resolvedFriend = nil; copy.tngNotices[i].status = "pending"
        copy.tngNotices[i].receiptParts = nil; copy.tngNotices[i].creditUses = nil
        copy.tngNotices[i].incomeKind = nil
        copy.tngNotices[i].repaymentRoundingCents = nil
        copy.tngNotices[i].reimbursementRoundingCents = nil
        copy.budgetAllocations.removeAll { $0.source == IncomeSourceKey.notice(id) }
        self = try copy.validated()
    }
}

/// Tracks arrivals across launches; an initial install establishes a baseline.
struct TNGReviewTracker {
    var observed: Set<String>?
    var pending: Set<String> = []
    /// What counts as news: records that arrived by themselves. A settlement, or money entered by hand, is kept as a
    /// notice too, but its own message already says what happened.
    static func arrivals(_ notices: [TNGNotice]) -> Set<String> {
        Set(notices.filter { $0.provider != "手动" }.map(\.id))
    }
    mutating func observe(_ current: Set<String>) {
        pending.formIntersection(current)
        if let observed { pending.formUnion(current.subtracting(observed)) }
        observed = current
    }
}

extension Ledger {
    /// Atomic user-confirmed resolution. Original notification text is retained.
    mutating func resolveNotice(id: String, purpose: String, party: String, cents: Int, date: Date,
                                category: String = "其他", remember: Bool = false, relatedID: String? = nil, items: [ExpenseItem] = [], incomeKind: IncomeKind? = nil, distinctConfirmed: Bool = false, reimbursementExpenseIDs: Set<String>? = nil, reimbursementRoundingCents: Int = 0) throws {
        if purpose == "loan" {
            _ = try recordLoan(borrower: party, cents: cents, date: date, accountID: tngNotices.first(where: { $0.id == id })?.bankAccountID,
                               noticeID: id, distinctConfirmed: distinctConfirmed)
            return
        }
        switch purpose {
        case "cash", "cashOut":
            try recordCashMove(purpose == "cash" ? .into : .out, accountID: tngNotices.first(where: { $0.id == id })?.bankAccountID ?? "",
                               cents: cents, date: date, noticeID: id, distinctConfirmed: distinctConfirmed)
            return
        case "held": try holdReceipt(id: id, person: party, cents: cents, date: date, distinct: distinctConfirmed); return
        case "passOn": try passOn(relatedID ?? "", noticeID: id, cents: cents, date: date, distinctConfirmed: distinctConfirmed); return
        default: break
        }
        guard let i = tngNotices.firstIndex(where: { $0.id == id }),
              ["pending", "transfer"].contains(tngNotices[i].status), tngNotices[i].expenseID == nil,
              cents > 0, cents <= 10_000_000_000, date.timeIntervalSince1970 >= 0, date <= Date(),
              !party.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, party.count <= 200 else {
            throw LedgerError.invalid("通知已处理，或金额、名称、日期无效。")
        }
        var copy = self
        copy.tngNotices[i].cents = cents
        copy.tngNotices[i].party = party
        copy.tngNotices[i].date = date
        switch purpose {
        case "reimbursement":
            // The review screen explicitly confirms the direction of unknown notices.
            copy.tngNotices[i].kind = "incoming"
            copy.tngNotices[i].status = "pending"
            try copy.resolveTNGIncoming(id: id, purpose: "reimbursement", date: date,
                                       distinctConfirmed: distinctConfirmed, roundingCents: reimbursementRoundingCents, reimbursementExpenseID: relatedID, reimbursementExpenseIDs: reimbursementExpenseIDs)
        case "expense":
            guard copy.tngNotices[i].kind != "incoming" else { throw LedgerError.invalid("收款不能记为支出。") }
            try copy.confirmTNGExpense(id: id, merchant: party, cents: cents, date: date, category: category, remember: remember, items: items)
        case "income":
            copy.tngNotices[i].kind = "incoming"
            copy.tngNotices[i].status = "pending"
            try copy.resolveTNGIncoming(id: id, purpose: "income", date: date, distinctConfirmed: true, incomeKind: incomeKind)
        case "ownTransfer":
            copy.tngNotices[i].status = "ignored"
            copy.tngNotices[i].resolution = "ownTransfer"
            if let relatedID, !relatedID.isEmpty {
                guard let j = copy.tngNotices.firstIndex(where: { $0.id == relatedID }), j != i,
                      ["pending", "transfer"].contains(copy.tngNotices[j].status), copy.tngNotices[j].expenseID == nil,
                      copy.tngNotices[j].cents == cents else { throw LedgerError.invalid("关联通知已变化或金额不同，请重新选择。") }
                copy.tngNotices[j].status = "ignored"
                copy.tngNotices[j].resolution = "ownTransfer"
                copy.tngNotices[j].relatedRecordID = id
                copy.tngNotices[i].relatedRecordID = relatedID
            }
        case "refund":
            guard let relatedID else { throw LedgerError.invalid("请选择原消费。") }
            if parseGrabRefundNotice(copy.tngNotices[i].body, title: copy.tngNotices[i].title, sourceApp: copy.tngNotices[i].provider) != nil,
               copy.tngNotices[i].bankAccountID == nil {
                throw reviewError("请选择实际收到退款的账户。", "Choose the account that actually received the refund.", "Pilih akaun yang benar-benar menerima bayaran balik.")
            }
            try copy.addRefund(expenseID: relatedID, cents: cents, date: date, receivedByMe: true, bankAccountID: copy.tngNotices[i].bankAccountID)
            guard let entry = copy.expenses.first(where: { $0.id == relatedID }), let refund = entry.refunds?.last else { throw LedgerError.invalid("退款保存失败。") }
            copy.tngNotices[i].status = "ignored"
            copy.tngNotices[i].resolution = "refund"
            copy.tngNotices[i].relatedRecordID = relatedID
            copy.tngNotices[i].relatedRefundID = refund.id
        default: throw LedgerError.invalid("请选择有效用途。")
        }
        copy.logAutomation(source: copy.tngNotices[i].provider, outcome: "resolved", detail: purpose + " · " + money(cents) + " · " + party)
        self = try copy.validated()
    }
    mutating func dismissDuplicateNotice(id: String, expenseID: String) throws {
        guard let i = tngNotices.firstIndex(where: { $0.id == id }), tngNotices[i].status == "pending",
              tngNotices[i].expenseID == nil, let entry = expenses.first(where: { $0.id == expenseID }),
              tngNotices[i].kind != "incoming",
              duplicateExpenseCandidates(cents: tngNotices[i].cents ?? 0, date: tngNotices[i].date, accountID: tngNotices[i].bankAccountID).contains(where: { $0.id == entry.id }) else { throw LedgerError.invalid("通知或账目已改变。") }
        tngNotices[i].status = "ignored"
        tngNotices[i].resolution = "duplicate"
        tngNotices[i].relatedRecordID = expenseID
    }
    mutating func reopenResolvedNotice(id: String) throws {
        if let transfer = bankTransfers.first(where: { ($0.noticeIDs ?? []).contains(id) }) {
            try deleteBankTransfer(transfer)
            return
        }
        guard let i = tngNotices.firstIndex(where: { $0.id == id }), let resolution = tngNotices[i].resolution else { throw LedgerError.invalid("通知已改变。") }
        var copy = self
        if resolution == "refund", let entryID = copy.tngNotices[i].relatedRecordID, let refundID = copy.tngNotices[i].relatedRefundID {
            try copy.removeRefund(expenseID: entryID, refundID: refundID)
        }
        copy.bankTransfers.removeAll { $0.noticeIDs?.contains(id) == true }
        if resolution == "ownTransfer", let otherID = copy.tngNotices[i].relatedRecordID,
           let j = copy.tngNotices.firstIndex(where: { $0.id == otherID && $0.relatedRecordID == id }) {
            copy.tngNotices[j].status = "pending"; copy.tngNotices[j].resolution = nil; copy.tngNotices[j].relatedRecordID = nil
            copy.tngNotices[j].balanceHeldForReview = true
        }
        if resolution == "ownTransfer" { copy.tngNotices[i].balanceHeldForReview = true }
        if resolution == "duplicate" { copy.tngNotices[i].keptApart = true }
        copy.tngNotices[i].status = "pending"; copy.tngNotices[i].resolution = nil
        copy.tngNotices[i].relatedRecordID = nil; copy.tngNotices[i].relatedRefundID = nil
        self = try copy.validated()
    }
}
