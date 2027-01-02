import Foundation
import CryptoKit
import PDFKit

/// Match a complete name phrase, never a substring inside another word.
func transferNameMatches(_ noticeName: String, owner: String) -> Bool {
    let phrase = friendKey(owner)
    guard !phrase.isEmpty else { return false }
    let pattern = "(?<![\\p{L}\\p{N}])" + NSRegularExpression.escapedPattern(for: phrase) + "(?![\\p{L}\\p{N}])"
    return friendKey(noticeName).range(of: pattern, options: .regularExpression) != nil
}

enum MalaysianBanks {
    // Display names checked against PIDM's member-bank directory, October 2026.
    static let conventional = ["Maybank", "CIMB Bank", "Public Bank", "RHB Bank", "Hong Leong Bank", "AmBank", "Affin Bank", "Alliance Bank", "HSBC Malaysia", "OCBC Malaysia", "UOB Malaysia", "Standard Chartered Malaysia", "Bank of China Malaysia", "ICBC Malaysia"]
    static let islamic = ["Maybank Islamic", "CIMB Islamic", "Bank Islam", "Bank Muamalat", "MBSB Bank", "Affin Islamic", "Alliance Islamic", "AmBank Islamic", "Hong Leong Islamic", "HSBC Amanah", "OCBC Al-Amin", "Public Islamic", "RHB Islamic", "Standard Chartered Saadiq", "Al Rajhi Malaysia"]
    static let digital = ["GXBank", "Boost Bank", "AEON Bank", "Ryt Bank", "KAF Digital Bank"]
    static let otherBanks = ["BSN", "Bank Rakyat", "Agrobank", "Bank Pertama"]
    static let walletsAndPayments = ["TNG eWallet", "TNG Card", "GrabPay", "ShopeePay", "Wise", "YouTrip"]
}

/// A manually maintained MYR account. No bank credentials or bank connection.
struct BankAccount: Codable, Identifiable, Equatable {
    var id = UUID().uuidString
    var name: String
    var openingCents: Int
    /// Opening balance is measured immediately before this time.
    var openingDate: Date
    var institution: String? = nil
    /// Explicit opt-in. Stored with the ledger, so mappings stay account-isolated.
    var automaticSource: String? = nil
    var automaticSuffix: String? = nil
    /// The last four digits of the cards that spend from this account; they differ from the account's own.
    var cardSuffixes: [String]? = nil
    // Legacy backup fields only. Saved routes no longer trigger automatic transfers.
    var transferDestinationID: String? = nil
    var transferOwnerName: String? = nil
    var transferRuleSince: Date? = nil
}

/// The record behind a change to an account's balance.
enum BankRecord: Hashable {
    case transfer(String), expense(String), income(String), receipt(String)
    case refund(expense: String, refund: String)
}

struct BankTransfer: Codable, Identifiable, Equatable {
    var id = UUID().uuidString
    var fromAccountID: String
    var toAccountID: String
    var cents: Int
    var date: Date
    var note: String = ""
    var noticeIDs: [String]? = nil
}

/// What a notice can be joined with. `incoming` is the way the money went in the notice itself.
struct TransferMatch: Equatable {
    let incoming: Bool
    let cents: Int
    var transfer: BankTransfer? = nil
    var notice: TNGNotice? = nil
}

extension Ledger {
    /// Legacy transfers paired notices before BankTransfer owned the two movements.
    /// Preserve those links when upgrading, including a surviving reverse-only link.
    func ownTransferPeerID(for noticeID: String) -> String? {
        guard let notice = tngNotices.first(where: { $0.id == noticeID }) else { return nil }
        if notice.resolution == "ownTransfer", let peer = notice.relatedRecordID { return peer }
        return tngNotices.first { $0.id != noticeID && $0.resolution == "ownTransfer" && $0.relatedRecordID == noticeID }?.id
    }

    func ownTransferPairCandidates(noticeID: String, incoming: Bool) -> [TNGNotice] {
        guard let notice = tngNotices.first(where: { $0.id == noticeID }) else { return [] }
        let required = ownTransferPeerID(for: noticeID)
        let amounts: [Int] = possibleCents(notice)
        func sameAmount(_ other: TNGNotice) -> Bool {
            if other.cents == notice.cents { return true }
            if let cents = other.cents { return notice.cents == nil && amounts.contains(cents) }
            return other.status == "pending" && !Set(amounts).isDisjoint(with: possibleCents(other))
        }
        return tngNotices.filter { other in
            // The amount first: it rules out nearly every notice at once.
            sameAmount(other) && other.id != noticeID && (required == nil || required == other.id) &&
            (ownTransferPeerID(for: other.id) == nil || ownTransferPeerID(for: other.id) == noticeID) &&
            other.settlementID == nil &&
            (other.resolution == nil || other.resolution == "ownTransfer") &&
            (other.kind == "unknown" ? (required == other.id || (required == nil && other.status == "pending" && !sameAccount(other, notice)))
                : (other.kind == "incoming") != incoming) &&
            (["pending", "transfer", "recorded", "ownTransfer"].contains(other.status) || (other.status == "ignored" && other.resolution == "ownTransfer")) &&
            !bankTransfers.contains(where: { ($0.noticeIDs ?? []).contains(other.id) })
        }.sorted { $0.date > $1.date }
    }

    private func sameAccount(_ one: TNGNotice, _ other: TNGNotice) -> Bool {
        one.bankAccountID != nil && one.bankAccountID == other.bankAccountID
    }

    /// What a notice can be about: its amount, or any amount in its words when it names several, such as the balance left.
    func possibleCents(_ notice: TNGNotice) -> [Int] {
        if let cents = notice.cents { return [cents] }
        return notificationAmounts(notice.title + " " + notice.body)
    }

    /// Two banks tell of one transfer within this time. A slower one is only ever offered.
    static let transferWindow: TimeInterval = 30 * 60

    /// Whether `transfer` still waits for this notice: same amount, close in time, and that side not yet heard from.
    func transferAwaits(_ transfer: BankTransfer, _ notice: TNGNotice, incoming: Bool, within window: TimeInterval = Ledger.transferWindow) -> Bool {
        let linked: [String] = transfer.noticeIDs ?? []
        guard linked.count < 2, !linked.contains(notice.id), abs(transfer.date.timeIntervalSince(notice.date)) <= window,
              notice.cents == nil || notice.cents == transfer.cents, possibleCents(notice).contains(transfer.cents) else { return false }
        let side: String = incoming ? transfer.toAccountID : transfer.fromAccountID
        if let account = notice.bankAccountID, account != side { return false }
        for id in linked {
            guard let other = tngNotices.first(where: { $0.id == id }), (other.kind == "incoming") != incoming else { return false }
        }
        return true
    }

    /// Spending with nothing else hanging on it, so it can turn out to be a transfer.
    func isPlainPayment(_ entry: Expense, cents: Int) -> Bool {
        guard entry.shares.isEmpty, entry.paidByFriend == nil, entry.refunded == 0, entry.reimbursement == nil,
              (entry.items ?? []).isEmpty, entry.charges == nil, entry.foreign == nil, !entry.isLoan else { return false }
        return entry.recurringKey == nil && entry.cents == cents && !hasActiveSettlement(expenseID: entry.id)
            && tngNotices.filter({ $0.expenseID == entry.id }).count == 1
    }

    /// Still open to being half of a transfer: waiting, or a payment that was recorded by itself.
    private func canJoinTransfer(_ notice: TNGNotice) -> Bool {
        guard !notice.possibleDuplicate, notice.settlementID == nil, notice.resolution == nil, notice.expectedRefundExpenseID == nil else { return false }
        guard let expenseID = notice.expenseID else { return ["pending", "transfer"].contains(notice.status) }
        guard notice.status == "recorded", let cents = notice.cents, let entry = expenses.first(where: { $0.id == expenseID }) else { return false }
        return entry.bankAccountID == notice.bankAccountID && isPlainPayment(entry, cents: cents)
    }

    /// Which way the money went in a notice: as it was read, or as its words say when no rule reads them.
    func transferWay(_ notice: TNGNotice) -> Bool? {
        notice.kind == "unknown" ? transferDirection(notice.title + " " + notice.body) : notice.kind == "incoming"
    }

    /// Whether the names on the two halves are one person's; nil when they don't say.
    private func namesAgree(_ match: TransferMatch, _ notice: TNGNotice) -> Bool? {
        if let other = match.notice { return samePersonName(notice.party, other.party) }
        let linked: [String] = match.transfer?.noticeIDs ?? []
        guard let id = linked.first, let other = tngNotices.first(where: { $0.id == id }) else { return nil }
        return samePersonName(notice.party, other.party)
    }

    /// The account at the other end of a match; empty when it isn't known.
    private func otherSide(_ match: TransferMatch) -> String {
        if let transfer = match.transfer { return match.incoming ? transfer.fromAccountID : transfer.toAccountID }
        return match.notice?.bankAccountID ?? ""
    }
    private func distance(_ match: TransferMatch, _ notice: TNGNotice) -> TimeInterval {
        let other: Date = match.transfer?.date ?? match.notice?.date ?? .distantPast
        return abs(other.timeIntervalSince(notice.date))
    }

    /// Whether the halves are likely enough to ask about. Close together, only recorded spending needs more than the amount.
    /// Further apart, money has to leave before it arrives and the names must not speak against it.
    private func worthAsking(_ match: TransferMatch, _ notice: TNGNotice) -> Bool {
        guard let other: Date = match.transfer?.date ?? match.notice?.date else { return false }
        let recorded: Bool = notice.expenseID != nil || match.notice?.expenseID != nil
        let names: Bool? = namesAgree(match, notice)
        let gap: TimeInterval = match.incoming ? notice.date.timeIntervalSince(other) : other.timeIntervalSince(notice.date)
        if abs(gap) <= Self.transferWindow { return !recorded || names != false }
        if names == true { return gap > 0 }
        // Typed in by hand, often with a rough time: the same day either way.
        if let typed = match.transfer, (typed.noticeIDs ?? []).isEmpty { return !recorded && abs(gap) <= 86_400 }
        return names == nil && !recorded && gap > 0 && gap <= 86_400
    }

    /// The other half of the money in this notice, when there is exactly one it can be: a transfer already recorded, or the
    /// other bank's notice. First within half an hour, then up to three days, which is how long a bank can take.
    func transferMatch(for notice: TNGNotice) -> TransferMatch? {
        guard canJoinTransfer(notice), ownTransferPeerID(for: notice.id) == nil else { return nil }
        let amounts: [Int] = possibleCents(notice)
        guard !amounts.isEmpty else { return nil }
        let ways: [Bool] = transferWay(notice).map { [$0] } ?? [false, true]
        var others: [TransferMatch] = []
        for incoming in ways {
            for other in ownTransferPairCandidates(noticeID: notice.id, incoming: incoming) {
                guard abs(other.date.timeIntervalSince(notice.date)) <= 3 * 86_400, canJoinTransfer(other), !sameAccount(other, notice) else { continue }
                if let way = transferWay(other), way == incoming { continue }
                let shared: Set<Int> = Set(amounts).intersection(possibleCents(other))
                guard shared.count == 1, let cents = shared.first else { continue }
                others.append(TransferMatch(incoming: incoming, cents: cents, transfer: nil, notice: other))
            }
        }
        let windows: [TimeInterval] = [Self.transferWindow, 3 * 86_400]
        for window in windows {
            var found: [TransferMatch] = []
            for incoming in ways {
                for transfer in bankTransfers where transferAwaits(transfer, notice, incoming: incoming, within: window) {
                    found.append(TransferMatch(incoming: incoming, cents: transfer.cents, transfer: transfer, notice: nil))
                }
            }
            found = found.filter { worthAsking($0, notice) }
            if found.isEmpty {
                found = others.filter { match in
                    guard let other = match.notice else { return false }
                    return abs(other.date.timeIntervalSince(notice.date)) <= window && worthAsking(match, notice)
                }
            }
            guard found.count > 1 else {
                if let only = found.first { return only }
                continue
            }
            // Several it could be: the one in the same name. The same amount moved twice between the same accounts comes out
            // the same whichever halves are joined, so the nearest is taken; anything else is for the person to choose.
            let named: [TransferMatch] = found.filter { namesAgree($0, notice) == true }
            if named.count == 1 { return named[0] }
            let places: Set<String> = Set(named.map { otherSide($0) })
            guard named.count > 1, places.count == 1, !places.contains("") else { return nil }
            return named.min { distance($0, notice) < distance($1, notice) }
        }
        return nil
    }

    /// Joins the two halves without asking when nothing is left to ask: both read clearly, both accounts known, the same
    /// amount within half an hour, and the same name on both, one whose money was confirmed as the person's own before.
    mutating func joinOwnTransfer(noticeID: String) -> BankTransfer? {
        guard let notice = tngNotices.first(where: { $0.id == noticeID }), notice.kind != "unknown", notice.cents != nil, notice.bankAccountID != nil,
              let match = transferMatch(for: notice), let other = match.notice, other.kind != "unknown", other.cents != nil, other.bankAccountID != nil,
              abs(other.date.timeIntervalSince(notice.date)) <= Self.transferWindow, samePersonName(notice.party, other.party) == true,
              tngNotices.contains(where: { $0.resolution == "ownTransfer" && samePersonName($0.party, notice.party) == true }) else { return nil }
        do { try linkTransferMatch(match, noticeID: noticeID) } catch { return nil }
        return bankTransfers.first { ($0.noticeIDs ?? []).contains(noticeID) }
    }

    /// A transfer typed in by hand takes the notices that were already waiting for it, one from each bank.
    mutating func joinWaitingNotices(to transferID: String) {
        for incoming in [false, true] {
            guard let transfer = bankTransfers.first(where: { $0.id == transferID }) else { return }
            let side: String = incoming ? transfer.toAccountID : transfer.fromAccountID
            let waiting: [TNGNotice] = tngNotices.filter { notice in
                guard notice.bankAccountID == side, notice.expenseID == nil, ["pending", "transfer"].contains(notice.status),
                      abs(notice.date.timeIntervalSince(transfer.date)) <= Self.transferWindow, transferWay(notice) == incoming else { return false }
                let topUp: Bool = ownWalletTopUp(party: notice.party ?? "", text: notice.title + " " + notice.body, sourceBank: notice.provider) != nil
                return (notice.kind != "payment" || topUp) && waitingTransfer(for: notice)?.id == transferID
            }
            guard waiting.count == 1 else { continue }
            try? resolveOwnAccountTransfer(noticeIDs: [waiting[0].id], fromAccountID: transfer.fromAccountID, toAccountID: transfer.toAccountID,
                                           cents: transfer.cents, date: transfer.date, existingTransferID: transferID, noticeIncoming: incoming)
        }
    }

    /// Money that reached another account at the same time and was confirmed as income: perhaps it was this money.
    func incomeOfTheSameMoney(_ notice: TNGNotice) -> TNGNotice? {
        guard let cents = notice.cents, notice.kind == "transfer" || notice.kind == "unknown", ["pending", "transfer"].contains(notice.status),
              notice.expenseID == nil, notice.resolution == nil, notice.settlementID == nil else { return nil }
        return tngNotices.first { other in
            other.id != notice.id && other.kind == "incoming" && other.status == "income" && other.resolution == nil && other.cents == cents
                && !sameAccount(other, notice) && abs(other.date.timeIntervalSince(notice.date)) <= 30 * 60
        }
    }

    /// Joins the two halves. A recorded transfer moved both balances already, so they stay as they are.
    mutating func linkTransferMatch(_ match: TransferMatch, noticeID: String) throws {
        guard let notice = tngNotices.first(where: { $0.id == noticeID }), transferMatch(for: notice) == match else {
            throw reviewError("记录已改变，请重新打开。", "The record changed. Open it again.", "Rekod berubah. Buka semula.")
        }
        if let transfer = match.transfer {
            try resolveOwnAccountTransfer(noticeIDs: [noticeID], fromAccountID: transfer.fromAccountID, toAccountID: transfer.toAccountID,
                                          cents: transfer.cents, date: transfer.date, existingTransferID: transfer.id, noticeIncoming: match.incoming)
            return
        }
        guard let other = match.notice, let mine = notice.bankAccountID, let theirs = other.bankAccountID else {
            throw reviewError("请先选择两边的账户。", "Choose both accounts first.", "Pilih kedua-dua akaun dahulu.")
        }
        try resolveOwnAccountTransfer(noticeIDs: [noticeID, other.id], fromAccountID: match.incoming ? theirs : mine, toAccountID: match.incoming ? mine : theirs,
                                      cents: match.cents, date: min(notice.date, other.date), noticeIncoming: match.incoming)
    }

    /// A single transfer owns both balance movements. Notifications are evidence,
    /// never a second credit/debit after they have been linked.
    /// `noticeIncoming` is which way the money moved in the notice that opened the editor, as the
    /// person confirmed it. An unknown notice needs it; for any other notice it corrects the wording,
    /// such as a reload into a wallet that reads like a payment out of it.
    mutating func resolveOwnAccountTransfer(noticeIDs: [String], fromAccountID: String, toAccountID: String,
                                            cents: Int, date: Date, existingTransferID: String? = nil,
                                            distinctConfirmed: Bool = false, note: String = "",
                                            noticeIncoming: Bool? = nil) throws {
        guard (1...2).contains(noticeIDs.count), Set(noticeIDs).count == noticeIDs.count,
              fromAccountID != toAccountID, date <= Date() else { throw LedgerError.invalid("Choose different accounts and a valid amount.") }
        var copy = self
        var transfer = BankTransfer(fromAccountID: fromAccountID, toAccountID: toAccountID, cents: cents, date: date, note: note)
        if let existingTransferID {
            guard let existing = bankTransfers.first(where: { $0.id == existingTransferID }),
                  existing.fromAccountID == fromAccountID, existing.toAccountID == toAccountID,
                  existing.cents == cents, existing.date == date else { throw LedgerError.invalid("Transfer changed; reopen it.") }
            transfer = existing
        }
        let merged = Array(Set((transfer.noticeIDs ?? []) + noticeIDs)).sorted()
        guard merged.count <= 2 else { throw LedgerError.invalid("Transfer already has both notifications") }
        // The explicit direction belongs to the notice that opened the editor,
        // never to every unknown notice in a legacy pair (nor to sorted-ID order).
        let primary = tngNotices.first { $0.id == noticeIDs[0] }
        let primaryIncoming: Bool? = primary.flatMap { notice in
            if let noticeIncoming { return noticeIncoming }
            if notice.kind != "unknown" { return notice.kind == "incoming" }
            if notice.bankAccountID == toAccountID { return true }
            if notice.bankAccountID == fromAccountID { return false }
            return nil
        }
        var incoming = 0, outgoing = 0
        for id in merged {
            guard let n = copy.tngNotices.firstIndex(where: { $0.id == id }),
                  !bankTransfers.contains(where: { $0.id != existingTransferID && ($0.noticeIDs ?? []).contains(id) }) else {
                throw LedgerError.invalid("Notification is already linked or missing")
            }
            let notice = copy.tngNotices[n]
            let isIncoming: Bool
            if id == noticeIDs[0], let primaryIncoming {
                isIncoming = primaryIncoming
            } else if notice.kind == "unknown" {
                let direction: Bool?
                if id == noticeIDs[0] { direction = primaryIncoming }
                else if ownTransferPeerID(for: id) == noticeIDs[0], let primaryIncoming {
                    direction = !primaryIncoming
                } else if notice.bankAccountID == toAccountID { direction = true }
                else if notice.bankAccountID == fromAccountID { direction = false }
                // The two halves of one transfer go opposite ways, so the one that is known settles the other.
                else if merged.count == 2, let primaryIncoming { direction = !primaryIncoming }
                else { direction = nil }
                guard let direction else {
                    throw LedgerError.invalid(tr("请选择通知是转入还是转出。", "Choose whether this notice is incoming or outgoing.", "Pilih sama ada notifikasi ini wang masuk atau keluar."))
                }
                isIncoming = direction
            } else { isIncoming = notice.kind == "incoming" }
            if isIncoming { incoming += 1 }
            else { outgoing += 1 }
            // Each check says what to fix: one shared message left people stuck.
            guard incoming <= 1, outgoing <= 1 else {
                throw LedgerError.invalid(tr("两条通知不能同为转入或同为转出。", "One notification must be money out and the other money in.", "Satu notifikasi mesti wang keluar dan satu lagi wang masuk."))
            }
            guard notice.settlementID == nil, notice.resolution == nil || notice.resolution == "ownTransfer",
                  ["pending", "transfer", "recorded", "ownTransfer"].contains(notice.status) || (notice.status == "ignored" && notice.resolution == "ownTransfer") else {
                throw LedgerError.invalid(tr("这条通知已按其他用途处理，请先撤销原来的处理。", "This notification is already used for something else. Undo that first.", "Notifikasi ini sudah digunakan untuk tujuan lain. Batalkan dahulu."))
            }
            if let noticeCents = notice.cents, noticeCents != cents {
                let amount = money(noticeCents)
                throw LedgerError.invalid(tr("通知金额是 \(amount)，转账金额需相同。", LocalizedPhrase("The notification says \(amount). Use the same amount."), "Notifikasi menyatakan \(amount). Gunakan amaun yang sama."))
            }
            guard !notice.possibleDuplicate || distinctConfirmed || (transfer.noticeIDs ?? []).contains(id) else {
                throw LedgerError.invalid(tr("这条通知可能重复，请先勾选已核对。", "This notification may be a duplicate. Tick the check first.", "Notifikasi ini mungkin pendua. Tandakan semakan dahulu."))
            }
            if let account = notice.bankAccountID, account != (isIncoming ? toAccountID : fromAccountID) {
                throw LedgerError.invalid(ownTransferAccountMismatch(account: account, incoming: isIncoming,
                                                                     fromAccountID: fromAccountID, toAccountID: toAccountID))
            }
            if let identity = paymentIdentity(notice), tngNotices.contains(where: { other in
                !merged.contains(other.id) && paymentIdentity(other) == identity &&
                (["recorded", "income", "repayment", "reimbursement", "settlement"].contains(other.status) || bankTransfers.contains { ($0.noticeIDs ?? []).contains(other.id) })
            }) { throw LedgerError.invalid("This bank reference is already recorded") }
            if let peer = ownTransferPeerID(for: id), !merged.contains(peer) {
                throw LedgerError.invalid(tr("请同时关联原来配对的另一侧通知。", "Include the previously paired notification too.", "Sertakan notifikasi pasangan terdahulu juga."))
            }
            if let expenseID = notice.expenseID {
                guard let entry = copy.expenses.first(where: { $0.id == expenseID }), copy.isPlainPayment(entry, cents: cents) else {
                    throw LedgerError.invalid(tr("这笔付款已有其他关联，请先处理原账目。", "This payment has other links. Review the original entry first.", "Bayaran mempunyai pautan lain. Semak rekod asal dahulu."))
                }
                copy.expenses.removeAll { $0.id == expenseID }
            }
            copy.tngNotices[n].expenseID = nil
            copy.tngNotices[n].bankAccountID = isIncoming ? toAccountID : fromAccountID
            // An unknown notice, or one the person corrected, takes the side it was confirmed as.
            if notice.kind == "unknown" || (notice.kind == "incoming") != isIncoming {
                copy.tngNotices[n].kind = isIncoming ? "incoming" : "transfer"
            }
            copy.tngNotices[n].cents = cents
            if copy.tngNotices[n].party == nil { copy.tngNotices[n].party = "" }
            copy.tngNotices[n].status = "ignored"; copy.tngNotices[n].resolution = "ownTransfer"
            copy.tngNotices[n].relatedRecordID = merged.first { $0 != id }
        }
        transfer.noticeIDs = merged
        try copy.saveBankTransfer(transfer, replacing: existingTransferID == nil ? nil : bankTransfers.first { $0.id == existingTransferID })
        self = try copy.validated()
    }

    /// The transfer's accounts that start after it, so it would not move their balance:
    /// their opening balance is taken to include it already.
    func accountsStartingAfter(_ date: Date, fromAccountID: String, toAccountID: String) -> [BankAccount] {
        bankAccounts.filter { ($0.id == fromAccountID || $0.id == toAccountID) && date < $0.openingDate }
    }

    /// Moving the account's start back to `date` changes nothing but the transfer itself, so it is
    /// safe to offer: e.g. a TNG card account added after the reload that filled it.
    func openingMoveIsClean(accountID: String, to date: Date, ignoringTransferID: String?) -> Bool {
        var probe = self
        if let ignoringTransferID { probe.bankTransfers.removeAll { $0.id == ignoringTransferID } }
        guard let index = probe.bankAccounts.firstIndex(where: { $0.id == accountID }),
              date < probe.bankAccounts[index].openingDate else { return false }
        let before = probe.bankBalance(probe.bankAccounts[index])
        probe.bankAccounts[index].openingDate = date
        return probe.bankBalance(probe.bankAccounts[index]) == before
    }

    /// Start these accounts at the transfer's time so it counts for them too.
    mutating func moveOpening(accountIDs: [String], to date: Date, ignoringTransferID: String?) throws {
        var copy = self
        for id in accountIDs {
            guard copy.openingMoveIsClean(accountID: id, to: date, ignoringTransferID: ignoringTransferID),
                  let index = copy.bankAccounts.firstIndex(where: { $0.id == id }) else {
                throw LedgerError.invalid(tr("这个账户在转账与期初时间之间还有其他记录，请到账户里修改期初时间。", "This account has other records between the transfer and its opening date. Change the opening date in Accounts instead.", "Akaun ini ada rekod lain antara pindahan dan tarikh awalnya. Tukar tarikh awal dalam Akaun."))
            }
            copy.bankAccounts[index].openingDate = date
        }
        self = copy
    }

    /// What to change when a notice's account sits on the wrong side of an own-account transfer.
    /// Shared by the editor's live hint and the save check, so both say the same thing.
    func ownTransferAccountMismatch(account: String, incoming: Bool, fromAccountID: String, toAccountID: String) -> String {
        let name = bankAccounts.first { $0.id == account }?.name ?? "—"
        if incoming {
            if fromAccountID == account {
                return tr("这条通知是转入「\(name)」，但「\(name)」现在是转出账户。请对调两个账户；如果钱是从「\(name)」转出的，把通知改为“转出”。",
                          LocalizedPhrase("This notification is money into \(name), but \(name) is the From account. Swap the accounts, or set the notification to Money out if the money left \(name)."),
                          "Notifikasi ini wang masuk ke \(name), tetapi \(name) ialah akaun asal. Tukar kedua-dua akaun, atau tetapkan notifikasi kepada Wang keluar jika wang keluar dari \(name).")
            }
            return tr("这条通知属于「\(name)」，请把「\(name)」选为转入账户。",
                      LocalizedPhrase("This notification belongs to \(name). Choose \(name) as the To account."),
                      "Notifikasi ini milik \(name). Pilih \(name) sebagai akaun penerima.")
        }
        if toAccountID == account {
            return tr("这条通知是从「\(name)」转出，但「\(name)」现在是转入账户。如果这是充值到「\(name)」，把通知改为“转入”；否则请对调两个账户。",
                      LocalizedPhrase("This notification is money out of \(name), but \(name) is the To account. If it was a top-up into \(name), set the notification to Money in. Otherwise swap the accounts."),
                      "Notifikasi ini wang keluar dari \(name), tetapi \(name) ialah akaun penerima. Jika ini tambah nilai ke \(name), tetapkan notifikasi kepada Wang masuk. Jika tidak, tukar kedua-dua akaun.")
        }
        return tr("这条通知属于「\(name)」，请把「\(name)」选为转出账户。",
                  LocalizedPhrase("This notification belongs to \(name). Choose \(name) as the From account."),
                  "Notifikasi ini milik \(name). Pilih \(name) sebagai akaun asal.")
    }

    mutating func saveBankTransfer(_ transfer: BankTransfer, replacing original: BankTransfer?) throws {
        var copy = self
        if let original {
            guard transfer.id == original.id,
                  let index = copy.bankTransfers.firstIndex(where: { $0.id == original.id }),
                  copy.bankTransfers[index] == original else {
                throw LedgerError.invalid(tr("转账已变化，请重新打开。", "Transfer changed; reopen it.", "Pindahan berubah; buka semula."))
            }
            guard original.noticeIDs == transfer.noticeIDs || Set(original.noticeIDs ?? []).isSubset(of: Set(transfer.noticeIDs ?? [])),
                  (original.noticeIDs ?? []).isEmpty || (original.cents == transfer.cents && original.date == transfer.date) else {
                throw LedgerError.invalid(tr("请先撤销通知关联，再修改金额或日期。", "Undo notification links before changing amount or date.", "Batalkan pautan notifikasi sebelum menukar amaun atau tarikh."))
            }
            copy.bankTransfers[index] = transfer
        } else {
            guard !copy.bankTransfers.contains(where: { $0.id == transfer.id }) else {
                throw LedgerError.invalid("Transfer already exists")
            }
            copy.bankTransfers.append(transfer)
        }
        try copy.validateBankAccounts()
        for n in copy.tngNotices.indices where (transfer.noticeIDs ?? []).contains(copy.tngNotices[n].id) {
            copy.tngNotices[n].bankAccountID = copy.tngNotices[n].kind == "incoming" ? transfer.toAccountID : transfer.fromAccountID
        }
        self = copy
    }

    mutating func deleteBankTransfer(_ original: BankTransfer) throws {
        guard let index = bankTransfers.firstIndex(where: { $0.id == original.id }), bankTransfers[index] == original else {
            throw LedgerError.invalid(tr("转账已变化，请重新打开。", "Transfer changed; reopen it.", "Pindahan berubah; buka semula."))
        }
        var copy = self
        copy.bankTransfers.remove(at: index)
        for n in copy.tngNotices.indices where (original.noticeIDs ?? []).contains(copy.tngNotices[n].id) {
            copy.tngNotices[n].status = "pending"; copy.tngNotices[n].resolution = nil
            copy.tngNotices[n].relatedRecordID = nil; copy.tngNotices[n].balanceHeldForReview = true
        }
        self = try copy.validated()
    }
    mutating func assignApplePayAccount(id: String, accountID: String?) throws {
        guard let index = expenses.firstIndex(where: { $0.id == id && $0.source == "Apple Pay" }),
              expenses[index].paidByFriend == nil,
              accountID == nil || bankAccounts.contains(where: { $0.id == accountID }) else {
            throw LedgerError.invalid("Payment or account no longer available")
        }
        expenses[index].bankAccountID = accountID
        for noticeIndex in tngNotices.indices where tngNotices[noticeIndex].expenseID == id {
            tngNotices[noticeIndex].bankAccountID = accountID
        }
    }

    /// Puts payments that name no account under one, so its balance counts them. `keepingBalance` is for a balance that was
    /// already put right by hand: the payments are sorted in and the balance stays what it is.
    mutating func setAccount(_ accountID: String, forExpenses ids: Set<String>, keepingBalance: Bool = false) throws {
        guard !ids.isEmpty, let account = bankAccounts.first(where: { $0.id == accountID }) else {
            throw LedgerError.invalid("Payment or account no longer available")
        }
        var copy = self
        var found = 0
        for index in copy.expenses.indices where ids.contains(copy.expenses[index].id) {
            guard copy.expenses[index].lacksAccount else { continue }
            copy.expenses[index].bankAccountID = accountID
            found += 1
            for n in copy.tngNotices.indices where copy.tngNotices[n].expenseID == copy.expenses[index].id {
                copy.tngNotices[n].bankAccountID = accountID
                copy.rememberCard(of: copy.tngNotices[n], accountID: accountID)
            }
        }
        guard found == ids.count else {
            throw reviewError("账目已改变，请重新选择。", "These entries changed. Choose them again.", "Rekod ini telah berubah. Pilih semula.")
        }
        if keepingBalance { try copy.correctBankBalance(id: accountID, to: bankBalance(account)) }
        self = copy
    }
    /// Whether its account can be changed from outside its own form: I paid it, and no refund went back to that account.
    func canChangeAccount(_ entry: Expense) -> Bool { entry.paidByFriend == nil && entry.refunded == 0 }
    /// Puts several payments under one account, whichever they were under before.
    mutating func moveExpenses(_ expected: [Expense], toAccount accountID: String) throws {
        let ids: Set<String> = Set(expected.map(\.id))
        guard !expected.isEmpty, ids.count == expected.count, bankAccounts.contains(where: { $0.id == accountID }),
              expected.allSatisfy({ canChangeAccount($0) }) else {
            throw LedgerError.invalid("Payment or account no longer available")
        }
        let current: [Expense] = expenses.filter { ids.contains($0.id) }
        guard current.count == expected.count, current.allSatisfy({ expected.contains($0) }) else {
            throw reviewError("账目已改变，请重新选择。", "These entries changed. Choose them again.", "Rekod ini telah berubah. Pilih semula.")
        }
        for index in expenses.indices where ids.contains(expenses[index].id) { expenses[index].bankAccountID = accountID }
    }
    /// The newest first.
    var expensesWithoutAccount: [Expense] {
        expenses.filter { $0.lacksAccount && !dismissedReviewItems.contains("expense:" + $0.id) }.sorted { (a: Expense, b: Expense) -> Bool in a.date == b.date ? a.id < b.id : a.date > b.date }
    }

    func automaticBankAccount(for notice: TNGNotice) -> String? {
        automaticBankAccount(source: notice.provider, suffix: notice.accountSuffix, words: notice.title + " " + notice.body)
    }
    /// Which account a notice belongs to, or nil when it isn't certain. `words` are the notice's own, to tell a card's number
    /// from an account's.
    func automaticBankAccount(source: String, suffix: String?, words: String? = nil) -> String? {
        guard validFinancialSource(source), source != "Apple Pay" else { return nil }
        // A card entered on an account, or chosen once for a payment.
        if let suffix, suffix.count == 4 {
            let holders: [BankAccount] = bankAccounts.filter { $0.institution != "TNG Card" && ($0.cardSuffixes ?? []).contains(suffix) }
            let bank: String? = ["银行 / TNG", "Grab Card"].contains(source) ? nil : financialProvider(source) ?? source
            func isOf(_ account: BankAccount) -> Bool { (account.automaticSource ?? account.institution).map { financialProvider($0) ?? $0 } == bank }
            let own: [BankAccount] = bank == nil ? holders : holders.filter(isOf)
            if own.count == 1 { return own[0].id }
            // Another bank's card with the same digits doesn't count while this bank has an account here.
            if own.isEmpty, holders.count == 1, !bankAccounts.contains(where: isOf) { return holders[0].id }
        }
        // The bank's name didn't come with the notice; the number of its card or account may still say which one it is.
        if source == "银行 / TNG" {
            guard let suffix, suffix.count == 4 else { return nil }
            let numbered: [BankAccount] = bankAccounts.filter { $0.automaticSuffix == suffix && $0.institution != "TNG Card" }
            return numbered.count == 1 ? numbered[0].id : nil
        }
        let key = (financialProvider(source) ?? source).lowercased()
        if key == "grab card" {
            guard let suffix, suffix.count == 4 else { return nil }
            let cards = bankAccounts.filter {
                $0.automaticSource == "Grab Card" && $0.automaticSuffix == suffix &&
                !MalaysianBanks.walletsAndPayments.contains($0.institution ?? "")
            }
            return cards.count == 1 ? cards[0].id : nil
        }
        let candidates = bankAccounts.filter {
            guard $0.institution != "TNG Card" else { return false }
            guard let configured = $0.automaticSource else { return false }
            return (financialProvider(configured) ?? configured).lowercased() == key
        }
        if let suffix, !suffix.isEmpty {
            let exact = candidates.filter { $0.automaticSuffix == suffix }
            if exact.count == 1 { return exact[0].id }
            if !exact.isEmpty { return nil }
        }
        // A source-only rule is safe only when it is the sole configured account.
        guard candidates.count == 1 else { return nil }
        if let words, let suffix, !suffix.isEmpty, PaymentWords.namesCard(words) {
            // The digits are a card's, so they don't have to be the account's. A credit card, or one this account doesn't
            // list, is asked about once.
            if !(candidates[0].cardSuffixes ?? []).isEmpty { return nil }
            if candidates[0].automaticSuffix != nil { return notificationMatches(words, #"\bcredit card\b|\bkad kredit\b|信用卡"#) ? nil : candidates[0].id }
        }
        guard candidates[0].automaticSuffix == nil else { return nil }
        return candidates[0].id
    }

    /// A card chosen once for a payment is known from then on, and what waited with the same card finds its account.
    mutating func rememberCard(of notice: TNGNotice, accountID: String?) {
        guard let card = notice.cardSuffix, let accountID, let index = bankAccounts.firstIndex(where: { $0.id == accountID }),
              !Self.isCash(bankAccounts[index]), bankAccounts[index].institution != "TNG Card", bankAccounts[index].automaticSuffix != card,
              !(bankAccounts[index].cardSuffixes ?? []).contains(card), (bankAccounts[index].cardSuffixes ?? []).count < 10 else { return }
        for i in bankAccounts.indices where (bankAccounts[i].cardSuffixes ?? []).contains(card) {
            let rest: [String] = (bankAccounts[i].cardSuffixes ?? []).filter { $0 != card }
            bankAccounts[i].cardSuffixes = rest.isEmpty ? nil : rest
        }
        bankAccounts[index].cardSuffixes = (bankAccounts[index].cardSuffixes ?? []) + [card]
        _ = try? reconcileAutomaticAccounts()
    }

    func accountMatchExplanation(source: String, suffix: String?) -> String {
        guard validFinancialSource(source), source != "银行 / TNG", source != "Apple Pay" else {
            return tr("通知未提供明确的付款来源，请核对快捷指令传入的来源 App。", "The notice has no explicit payment source. Check the source app passed by the shortcut.", "Notifikasi tiada sumber bayaran jelas. Semak aplikasi sumber dalam pintasan.")
        }
        let key = (financialProvider(source) ?? source).lowercased()
        let candidates = bankAccounts.filter {
            $0.institution != "TNG Card" && $0.automaticSource.map { (financialProvider($0) ?? $0).lowercased() == key } == true
        }
        if candidates.isEmpty {
            return source + " · " + tr("当前账本没有绑定此自动记账来源的账户。", "No account in this ledger is linked to this automatic source.", "Tiada akaun dalam lejar ini dipautkan kepada sumber automatik ini.")
        }
        if candidates.count > 1 {
            return source + " · " + tr("多个账户绑定相同来源，通知资料无法唯一匹配。", "Multiple accounts use this source; the notice cannot identify one uniquely.", "Beberapa akaun menggunakan sumber ini; notifikasi tidak dapat menentukan satu akaun.")
        }
        return source + " · " + tr("账户尾号条件与通知不匹配。", "The account suffix rule does not match the notice.", "Peraturan digit akhir akaun tidak sepadan dengan notifikasi.")
    }

    /// Repair missing links using explicit, unique rules only. Never reassign an
    /// existing account or deduct a second transaction for the same notice.
    @discardableResult
    mutating func reconcileAutomaticAccounts() throws -> Int {
        var copy = self
        var count = 0
        for notice in tngNotices where notice.bankAccountID == nil && notice.status != "ignored" && !notice.possibleDuplicate && notice.resolution == nil && notice.settlementID == nil {
            guard let accountID = automaticBankAccount(for: notice),
                  let account = bankAccounts.first(where: { $0.id == accountID }), notice.date >= account.openingDate else { continue }
            if let expenseID = notice.expenseID {
                guard let entry = expenses.first(where: { $0.id == expenseID }), entry.bankAccountID == nil,
                      entry.paidByFriend == nil, entry.date >= account.openingDate else { continue }
            }
            try copy.assignNoticeAccount(id: notice.id, accountID: accountID)
            count += 1
        }
        let linked = Set(tngNotices.compactMap(\.expenseID))
        for index in copy.expenses.indices {
            let entry = copy.expenses[index]
            guard entry.bankAccountID == nil, entry.paidByFriend == nil, !linked.contains(entry.id),
                  !["手动", "固定消费", "Apple Pay"].contains(entry.source),
                  let accountID = automaticBankAccount(source: entry.source, suffix: nil),
                  let account = bankAccounts.first(where: { $0.id == accountID }), entry.date >= account.openingDate else { continue }
            copy.expenses[index].bankAccountID = accountID
            count += 1
        }
        self = try copy.validated()
        return count
    }

    mutating func assignNoticeAccount(id: String, accountID: String?) throws {
        guard !bankTransfers.contains(where: { ($0.noticeIDs ?? []).contains(id) }) else {
            throw LedgerError.invalid(tr("请在转账详情修改两边账户。", "Change both accounts in the transfer details.", "Ubah kedua-dua akaun dalam butiran pindahan."))
        }
        guard let index = tngNotices.firstIndex(where: { $0.id == id }),
              accountID == nil || bankAccounts.contains(where: { $0.id == accountID }) else {
            throw LedgerError.invalid("Account or notification no longer exists")
        }
        if let parts = tngNotices[index].receiptParts {
            guard let accountID, !parts.contains(where: { $0.accountID == accountID }) else {
                throw LedgerError.invalid(tr("请选择另一个到账账户。", "Choose a different receiving account.", "Pilih akaun penerima yang lain."))
            }
        }
        if tngNotices[index].resolution == "refund" {
            guard let e = expenses.firstIndex(where: { $0.id == tngNotices[index].relatedRecordID }),
                  let r = expenses[e].refunds?.firstIndex(where: { $0.id == tngNotices[index].relatedRefundID }) else {
                throw LedgerError.invalid("Refund changed. Reopen it.")
            }
            try requireUnsettledExpense(expenses[e].id)
            expenses[e].refunds?[r].bankAccountID = accountID
        }
        tngNotices[index].bankAccountID = accountID
        if let expenseID = tngNotices[index].expenseID,
           let expenseIndex = expenses.firstIndex(where: { $0.id == expenseID }) {
            expenses[expenseIndex].bankAccountID = expenses[expenseIndex].paidByFriend == nil ? accountID : nil
        }
    }

    /// Every change to an account's balance since its opening date, or since `since`, with the record behind it. The one
    /// place that decides what counts, so a balance, its history and its chart can never disagree.
    func eachBankMovement(_ account: BankAccount, since: Date? = nil, _ visit: (Date, Int, BankRecord) -> Void) {
        let start: Date = since ?? account.openingDate
        for transfer in bankTransfers where transfer.date >= start {
            if transfer.fromAccountID == account.id { visit(transfer.date, -transfer.cents, .transfer(transfer.id)) }
            if transfer.toAccountID == account.id { visit(transfer.date, transfer.cents, .transfer(transfer.id)) }
        }
        for entry in expenses {
            if entry.bankAccountID == account.id && entry.paidByFriend == nil && entry.date >= start { visit(entry.date, -entry.cents, .expense(entry.id)) }
            // The actual refund destination may differ from the purchase account/payer.
            for refund in entry.refunds ?? [] where refund.date >= start && entry.refundAccountID(refund) == account.id {
                visit(refund.date, refund.cents, .refund(expense: entry.id, refund: refund.id))
            }
        }
        for entry in incomes where entry.bankAccountID == account.id && entry.date >= start {
            visit(entry.date, entry.cents, .income(entry.id))
        }
        for notice in tngNotices where notice.bankAccountID == account.id && notice.date >= start && notice.expenseID == nil {
            guard let cents = notice.cents, cents != 0 else { continue }
            if notice.status == "creditReturn" { visit(notice.date, -cents, .receipt(notice.id)); continue }
            if notice.status == "settlement", notice.settlementID != nil, notice.resolution == nil {
                visit(notice.date, notice.kind == "incoming" ? cents : -cents, .receipt(notice.id))
                continue
            }
            let tngReceipt = (notice.provider == "TNG" || notice.verifiedIncomingBalance == true || ["reimbursement", "repayment"].contains(notice.status)) && notice.kind == "incoming" &&
                ((notice.status == "pending" && !notice.possibleDuplicate && notice.balanceHeldForReview != true) || ["income", "repayment", "reimbursement", "settlement", "ownTransfer"].contains(notice.status)) && notice.resolution == nil
            if notice.isConfirmedIncome || tngReceipt { visit(notice.date, cents, .receipt(notice.id)) }
        }
        // My own cash, paid in together with other money, left the Cash account.
        for notice in tngNotices where notice.date >= start && notice.resolution == nil && notice.settlementID == nil {
            for part in notice.receiptParts ?? [] where part.purpose == "cash" && part.accountID == account.id {
                visit(notice.date, -part.cents, .receipt(notice.id))
            }
        }
    }

    func bankBalance(_ account: BankAccount) -> Int {
        var total = account.openingCents
        eachBankMovement(account) { _, cents, _ in total += cents }
        return total
    }

    /// Brings a balance in line with the bank's through the opening balance; every record stays as it is.
    mutating func correctBankBalance(id: String, to target: Int) throws {
        guard let index = bankAccounts.firstIndex(where: { $0.id == id }) else { throw LedgerError.invalid("Payment account no longer exists") }
        var copy = self
        copy.bankAccounts[index].openingCents += target - bankBalance(bankAccounts[index])
        try copy.validateBankAccounts()
        self = copy
    }

    func validateBankAccounts() throws {
        let ids = Set(bankAccounts.map(\.id))
        guard bankTransfers.count <= 10000, Set(bankTransfers.map(\.id)).count == bankTransfers.count else {
            throw LedgerError.invalid("Invalid bank transfers")
        }
        var linkedNotices = Set<String>()
        for transfer in bankTransfers {
            if let noticeIDs = transfer.noticeIDs {
                guard (1...2).contains(noticeIDs.count), Set(noticeIDs).count == noticeIDs.count,
                      noticeIDs.allSatisfy({ linkedNotices.insert($0).inserted }),
                      noticeIDs.allSatisfy({ id in tngNotices.contains(where: { $0.id == id }) }) else {
                    throw LedgerError.invalid("Invalid transfer notification links")
                }
            }
            guard !transfer.id.isEmpty, transfer.id.count <= 200,
                  transfer.fromAccountID != transfer.toAccountID,
                  ids.contains(transfer.fromAccountID), ids.contains(transfer.toAccountID),
                  (1...10_000_000_000).contains(transfer.cents), transfer.note.count <= 500,
                  transfer.date.timeIntervalSince1970 >= 0, transfer.date.timeIntervalSince1970 < 4_102_444_800 else {
                throw LedgerError.invalid(tr("请选择不同的转出、转入账户并填写有效金额。", "Choose different accounts and a valid amount.", "Pilih akaun berbeza dan amaun yang sah."))
            }
        }
        guard bankAccounts.count <= 100, ids.count == bankAccounts.count else {
            throw LedgerError.invalid("Invalid bank accounts")
        }
        for account in bankAccounts {
            if let destination = account.transferDestinationID {
                guard destination != account.id, ids.contains(destination), account.automaticSource != nil,
                      let owner = account.transferOwnerName, !friendKey(owner).isEmpty, owner.count <= 200,
                      let since = account.transferRuleSince, since.timeIntervalSince1970.isFinite else {
                    throw LedgerError.invalid("Invalid automatic transfer rule")
                }
            }
            if let source = account.automaticSource {
                guard validFinancialSource(source), source != "银行 / TNG", source != "Apple Pay" else { throw LedgerError.invalid("Invalid automatic source") }
            }
            if let suffix = account.automaticSuffix {
                guard account.automaticSource != nil, suffix.range(of: #"^[0-9]{4}$"#, options: .regularExpression) != nil else {
                    throw LedgerError.invalid(tr("账号尾号请输入 4 位数字。", "Enter the last four account digits.", "Masukkan empat digit akhir akaun."))
                }
            }
            if let cards = account.cardSuffixes {
                guard cards.count <= 10, Set(cards).count == cards.count, cards.allSatisfy({ $0.range(of: #"^[0-9]{4}$"#, options: .regularExpression) != nil }) else {
                    throw LedgerError.invalid(tr("每张卡只填最后 4 位数字，最多 10 张。", "Enter only the last four digits of each card, up to ten cards.", "Masukkan empat digit akhir setiap kad sahaja, sehingga sepuluh kad."))
                }
            }
            guard !account.id.isEmpty, account.id.count <= 200,
                  !account.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  account.name.count <= 80, (account.institution?.count ?? 0) <= 80, (-10_000_000_000...10_000_000_000).contains(account.openingCents),
                  account.openingDate.timeIntervalSince1970 >= 0,
                  account.openingDate.timeIntervalSince1970 < 4_102_444_800 else {
                throw LedgerError.invalid("Invalid bank account")
            }
        }
        let refundAccounts = expenses.flatMap { ($0.refunds ?? []).compactMap(\.bankAccountID) }
        for id in expenses.compactMap(\.bankAccountID) + incomes.compactMap(\.bankAccountID) + tngNotices.compactMap(\.bankAccountID) + refundAccounts {
            guard ids.contains(id) else { throw LedgerError.invalid("Payment account no longer exists") }
        }
    }

    mutating func deleteBankAccount(id: String) throws {
        guard bankAccounts.contains(where: { $0.id == id }) else { return }
        var copy = self
        copy.bankAccounts.removeAll { $0.id == id }
        // A bill only names where it is paid from; it doesn't hold the account back.
        for index in copy.recurring.indices where copy.recurring[index].bankAccountID == id { copy.recurring[index].bankAccountID = nil }
        do { self = try copy.validated() }
        catch {
            throw LedgerError.invalid(tr("此账户仍有关联账目、转账或规则。请先调整这些关联，再删除账户。", "This account still has linked entries, transfers or rules. Reassign them before deleting it.", "Akaun masih mempunyai rekod, pindahan atau peraturan berkaitan. Tetapkan semula sebelum memadam."))
        }
    }
}

/// Genuine income: what a person records by hand or confirms from a bank/TNG notice. Transfers
/// between their own accounts, top-ups, refunds and friend repayments are never income here, so
/// they can never reach a budget.
enum IncomeKind: String, Codable, CaseIterable, Identifiable {
    case salary, freelance, partTime, bonus, allowance, interest, other
    var id: String { rawValue }
    var label: String {
        switch self {
        case .salary: return tr("工资", "Salary", "Gaji")
        case .freelance: return tr("自由职业收入", "Freelance", "Kerja bebas")
        case .partTime: return tr("兼职收入", "Part-time work", "Kerja sambilan")
        case .bonus: return tr("奖金", "Bonus", "Bonus")
        case .allowance: return tr("生活费", "Living allowance", "Wang sara hidup")
        case .interest: return tr("银行利息", "Bank interest", "Faedah bank")
        case .other: return tr("其他收入", "Other income", "Pendapatan lain")
        }
    }
    var symbol: String {
        switch self {
        case .salary: return "briefcase.fill"
        case .freelance: return "laptopcomputer"
        case .partTime: return "clock.fill"
        case .bonus: return "gift.fill"
        case .allowance: return "house.fill"
        case .interest: return "percent"
        case .other: return "plus.circle.fill"
        }
    }
}

/// Income recorded by hand. Bank/TNG income stays an incoming notice confirmed as income.
struct IncomeEntry: Codable, Identifiable, Equatable {
    var bankAccountID: String? = nil
    var id = UUID().uuidString
    /// Employer, client or a short description.
    var source: String
    /// Ringgit; a foreign amount is converted at its own explicit rate.
    var cents: Int
    var date = Date()
    var kind: IncomeKind = .salary
    var foreign: ForeignAmount? = nil
    var note: String? = nil
    var sourceKey: String { IncomeSourceKey.manual(id) }
    func validate() throws {
        guard !id.isEmpty, id.count <= 200, !source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, source.count <= 200,
              cents > 0, cents <= 10_000_000_000, date.timeIntervalSince1970 >= 0, date.timeIntervalSince1970 < 4_102_444_800,
              (note?.count ?? 0) <= 2000 else {
            throw reviewError("请填写收入来源和大于零的金额。", "Enter where the income came from and an amount above zero.", "Masukkan sumber pendapatan dan amaun melebihi sifar.")
        }
        if let foreign {
            guard try foreign.myrCents() == cents else {
                throw reviewError("外币金额与换算后的马币金额不符。", "The foreign amount doesn't match its ringgit conversion.", "Amaun asing tidak sepadan dengan penukaran ringgit.")
            }
        }
    }
}

/// Part of one income a person added to one month's budget. It never creates another
/// transaction or changes the income: it only raises that month's budget.
struct BudgetAllocation: Codable, Identifiable, Equatable {
    var id = UUID().uuidString
    /// The income it comes from: `IncomeSourceKey.manual` or `IncomeSourceKey.notice`.
    var source: String
    /// The budget month, "yyyy-MM" as `monthKey`.
    var month: String
    /// Ringgit.
    var cents: Int
    /// When it was last set.
    var date = Date()
    /// Set by the automatic allocation setting and not changed since.
    var automatic: Bool? = nil
    var isWellFormed: Bool {
        !id.isEmpty && id.count <= 200 && !source.isEmpty && source.count <= 300 && budgetMonthIsValid(month)
            && cents > 0 && cents <= 10_000_000_000 && date.timeIntervalSince1970.isFinite && date.timeIntervalSince1970 >= 0
    }
}

enum IncomeSourceKey {
    static func manual(_ id: String) -> String { "income:" + id }
    static func notice(_ id: String) -> String { "notice:" + id }
}

/// One income that can fund a budget, whichever way it was recorded.
struct IncomeSource: Identifiable, Equatable {
    let id: String
    let name: String
    let cents: Int
    let date: Date
    let kind: IncomeKind
    let foreign: ForeignAmount?
    let provider: String
}

/// A month's budget: the base the person set plus the income they chose to add.
struct MonthlyBudget: Equatable {
    var base: Int
    var income: Int
    var total: Int { base + income }
    func remaining(spent: Int) -> Int { total - spent }
}

struct BudgetSavingsMonth: Identifiable {
    let id: String
    let date: Date
    let budget: MonthlyBudget
    let spent: Int
    let hasBudget: Bool
    let isCurrent: Bool
    let isFuture: Bool
    var remaining: Int { budget.remaining(spent: spent) }
    var included: Bool { hasBudget && !isFuture }
}

extension Ledger {
    /// Mirrors Overview's personal, non-travel spending. No balance writes or carryover.
    func budgetSavings(year: Int, now: Date = Date()) -> [BudgetSavingsMonth] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let current = monthKey(now)
        let spending = expenses.filter { $0.countsTowardDailyBudget }.reduce(into: [String: Int]()) {
            $0[monthKey($1.date), default: 0] += $1.personalSpending
        }
        return (1...12).compactMap { month in
            guard let date = calendar.date(from: DateComponents(year: year, month: month, day: 1, hour: 12)) else { return nil }
            let key = monthKey(date)
            let budget = monthlyBudget(key)
            return BudgetSavingsMonth(id: key, date: date, budget: budget, spent: spending[key] ?? 0,
                                      hasBudget: budgets[key] != nil || budget.income > 0,
                                      isCurrent: key == current, isFuture: key > current)
        }
    }
}

/// How one month's budget changes when an income is edited, deleted or reclassified.
struct BudgetAdjustment: Identifiable, Equatable {
    var id: String { month }
    let month: String
    let before: Int
    let after: Int
    var change: Int { after - before }
}

/// What to tell the person after income is saved or confirmed.
struct IncomeBudgetOutcome: Equatable {
    let source: String
    let name: String
    let cents: Int
    let incomeDate: Date
    /// The month new allocations go to: the current one.
    let month: String
    /// Added by the automatic setting, if it was on.
    let automatic: Int?
    let percent: Int?
    /// Another income already in a budget that may be the same money.
    let duplicateName: String?
}

/// The optional setting: off unless the person turns it on.
enum IncomeBudgetSettings {
    static let enabledKey = "incomeAutoAllocate"
    static let percentKey = "incomeAutoAllocatePercent"
    static let defaultPercent = 50
    static var autoPercent: Int? {
        let defaults = UserDefaults.standard
        guard defaults.bool(forKey: enabledKey) else { return nil }
        let percent = defaults.object(forKey: percentKey) == nil ? defaultPercent : defaults.integer(forKey: percentKey)
        return (1...100).contains(percent) ? percent : nil
    }
}

func budgetMonthIsValid(_ key: String) -> Bool {
    key.range(of: #"^[0-9]{4}-(0[1-9]|1[0-2])$"#, options: .regularExpression) != nil
}
/// The first day of a "yyyy-MM" budget month in the current calendar.
func budgetMonthDate(_ key: String) -> Date? {
    let parts = key.split(separator: "-")
    guard budgetMonthIsValid(key), parts.count == 2, let year = Int(parts[0]), let month = Int(parts[1]) else { return nil }
    return Calendar(identifier: .gregorian).date(from: DateComponents(year: year, month: month, day: 1, hour: 12))
}
func budgetMonthLabel(_ key: String) -> String {
    guard let date = budgetMonthDate(key) else { return key }
    return date.formatted(.dateTime.year().month(.wide).locale(Locale(identifier: AppLanguage.localeID)))
}
func incomeAddedMessage(_ cents: Int, month: String) -> String {
    tr("已将 " + money(cents) + " 加入" + budgetMonthLabel(month) + "预算", money(cents) + " added to the " + budgetMonthLabel(month) + " budget",
       money(cents) + " ditambah ke bajet " + budgetMonthLabel(month))
}
/// One line per month, for confirmations that explain a budget change before it is made.
func budgetAdjustmentSummary(_ adjustments: [BudgetAdjustment]) -> String {
    adjustments.map { change in
        tr(budgetMonthLabel(change.month) + " 预算：", budgetMonthLabel(change.month) + " budget: ", "Bajet " + budgetMonthLabel(change.month) + ": ")
            + "−" + money(change.before - change.after) + " (" + money(change.before) + " → " + money(change.after) + ")"
    }.joined(separator: "\n")
}

extension TNGNotice {
    /// An incoming payment the person confirmed as income. Anything still under review, and
    /// repayments, own transfers, top-ups, refunds and settlements, never are. A reimbursement
    /// is income only for what arrived above its claims.
    var isConfirmedIncome: Bool {
        kind == "incoming" && (status == "income" || status == "reimbursement" || receiptParts != nil) && settlementID == nil && resolution == nil && confirmedIncomeCents > 0
    }
    var confirmedIncomeCents: Int {
        if receiptParts != nil { return allocatedIncome }
        if status == "income" { return cents ?? 0 }
        if status == "reimbursement" { return reimbursementRoundingCents ?? 0 }
        return 0
    }
    /// Income confirmed before kinds existed was "other income".
    var confirmedIncomeKind: IncomeKind { incomeKind.flatMap(IncomeKind.init(rawValue:)) ?? .other }
}

extension Ledger {
    /// The income a key names, only while it is genuine income that can fund a budget.
    func incomeSource(_ key: String) -> IncomeSource? {
        if key.hasPrefix("income:") {
            let id = String(key.dropFirst("income:".count))
            guard let entry = incomes.first(where: { $0.id == id }) else { return nil }
            return IncomeSource(id: key, name: entry.source, cents: entry.cents, date: entry.date, kind: entry.kind, foreign: entry.foreign, provider: "手动")
        }
        if key.hasPrefix("notice:") {
            let id = String(key.dropFirst("notice:".count))
            guard let notice = tngNotices.first(where: { $0.id == id }), notice.isConfirmedIncome else { return nil }
            let cents = notice.confirmedIncomeCents
            let party = notice.party?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return IncomeSource(id: key, name: party.isEmpty ? sourceLabel(notice.provider) : party, cents: cents, date: notice.date,
                                kind: notice.confirmedIncomeKind, foreign: nil, provider: notice.provider)
        }
        return nil
    }
    /// Every income that can fund a budget, with its ringgit amount, by key.
    var incomeSourceAmounts: [String: Int] {
        var amounts: [String: Int] = [:]
        for entry in incomes where entry.cents > 0 { amounts[entry.sourceKey] = entry.cents }
        for notice in tngNotices where notice.isConfirmedIncome { amounts[IncomeSourceKey.notice(notice.id)] = notice.confirmedIncomeCents }
        return amounts
    }
    /// One income's allocations, oldest month first.
    func allocations(for source: String) -> [BudgetAllocation] {
        budgetAllocations.filter { $0.source == source }.sorted { $0.month < $1.month }
    }
    func allocatedTotal(for source: String) -> Int {
        budgetAllocations.reduce(0) { $0 + ($1.source == source ? $1.cents : 0) }
    }
    /// What is left of an income to add to a budget; nothing for anything that isn't income.
    func unallocated(for source: String) -> Int {
        guard let income = incomeSource(source) else { return 0 }
        return max(0, income.cents - allocatedTotal(for: source))
    }
    func incomeAllocated(toMonth key: String) -> Int {
        budgetAllocations.reduce(0) { $0 + ($1.month == key ? $1.cents : 0) }
    }
    /// Base monthly budget + income allocations. Spending rules are unchanged: remaining is this
    /// total less the month's eligible spending (`dailyBudgetSpending`).
    func monthlyBudget(_ key: String) -> MonthlyBudget {
        MonthlyBudget(base: budgets[key] ?? 0, income: incomeAllocated(toMonth: key))
    }
    /// Sets a month's base budget, or takes it away with nil. The months after it start with the same one.
    mutating func setBudget(_ cents: Int?, month key: String) {
        if let cents {
            budgets[key] = cents
            if let stopped = budgetStopped, stopped <= key { budgetStopped = nil }
        } else {
            budgets.removeValue(forKey: key)
            budgetStopped = max(budgetStopped ?? key, key)
        }
    }
    /// A new month starts with the budget of the last one that had any, so it is typed once and not twelve times a year.
    /// Written down rather than worked out: changing it later leaves the months before as they were. A budget that was
    /// taken away stays away, and one that nobody has used for more than three months is not brought back.
    mutating func carryBudget(now: Date = Date()) {
        let key: String = monthKey(now)
        guard budgets[key] == nil, let last = budgets.keys.filter({ $0 < key }).max(), let cents = budgets[last], cents > 0 else { return }
        if let stopped = budgetStopped, stopped >= last { return }
        guard let from = Self.monthNumber(last), let to = Self.monthNumber(key), to - from <= 3 else { return }
        budgets[key] = cents
    }
    /// The month whose budget this one still has, for saying so at the start of a month.
    func budgetCarried(into key: String) -> String? {
        guard let cents = budgets[key], cents > 0, let last = budgets.keys.filter({ $0 < key }).max(), budgets[last] == cents,
              let from = Self.monthNumber(last), let to = Self.monthNumber(key), to - from <= 3 else { return nil }
        return last
    }
    private static func monthNumber(_ key: String) -> Int? {
        let parts: [Int] = key.split(separator: "-").compactMap { Int($0) }
        return parts.count == 2 ? parts[0] * 12 + parts[1] : nil
    }
    /// Another income already in a budget with the same ringgit amount within three days: the
    /// same salary seen as a manual entry and a bank notice, say. It needs a person's check.
    func likelyDuplicateIncome(of source: String) -> IncomeSource? {
        guard let income = incomeSource(source) else { return nil }
        let funded = Set(budgetAllocations.map(\.source)).subtracting([source])
        return funded.compactMap { incomeSource($0) }
            .filter { $0.cents == income.cents && abs($0.date.timeIntervalSince(income.date)) <= 3 * 86_400 }
            .sorted { $0.date == $1.date ? $0.id < $1.id : $0.date < $1.date }.first
    }

    func validateIncomeBudget() throws {
        let invalid = reviewError("收入或预算分配数据无效。", "Invalid income or budget allocation.", "Data pendapatan atau peruntukan bajet tidak sah.")
        guard incomes.count <= 50_000, Set(incomes.map(\.id)).count == incomes.count else { throw invalid }
        for entry in incomes { try entry.validate() }
        for notice in tngNotices {
            if let kind = notice.incomeKind { guard notice.status == "income", IncomeKind(rawValue: kind) != nil else { throw invalid } }
        }
        guard budgetAllocations.count <= 100_000, Set(budgetAllocations.map(\.id)).count == budgetAllocations.count,
              Set(budgetAllocations.map { $0.source + "|" + $0.month }).count == budgetAllocations.count else { throw invalid }
        let amounts = incomeSourceAmounts
        var totals: [String: Int] = [:]
        for allocation in budgetAllocations {
            // An allocation always belongs to income that still exists and is still income.
            guard allocation.isWellFormed, let amount = amounts[allocation.source] else { throw invalid }
            totals[allocation.source, default: 0] += allocation.cents
            guard (totals[allocation.source] ?? 0) <= amount else {
                throw reviewError("加入预算的金额不能超过收入本身。", "Budget allocations can't exceed the income itself.", "Peruntukan bajet tidak boleh melebihi pendapatan itu sendiri.")
            }
        }
    }

    /// Repairs allocations read from an older or merged backup so the same money can never
    /// count twice: drops ones whose income is gone or no longer income, keeps a single one per
    /// income and month (the larger, never the sum), and trims any total beyond the income,
    /// latest month first. Ledgers written by this app are already consistent.
    func reconcilingBudgetAllocations() -> Ledger {
        guard !budgetAllocations.isEmpty else { return self }
        let amounts = incomeSourceAmounts
        var best: [String: BudgetAllocation] = [:]
        var order: [String] = []
        for allocation in budgetAllocations where allocation.isWellFormed && amounts[allocation.source] != nil {
            let key = allocation.source + "|" + allocation.month
            if let existing = best[key] {
                if allocation.cents > existing.cents { best[key] = allocation }
            } else { best[key] = allocation; order.append(key) }
        }
        var ids = Set<String>()
        var kept = order.compactMap { best[$0] }.filter { ids.insert($0.id).inserted }
        var totals: [String: Int] = [:]
        for allocation in kept { totals[allocation.source, default: 0] += allocation.cents }
        for (source, total) in totals {
            var excess = total - (amounts[source] ?? 0)
            guard excess > 0 else { continue }
            for index in kept.indices.sorted(by: { kept[$0].month > kept[$1].month }) where kept[index].source == source && excess > 0 {
                let cut = min(kept[index].cents, excess)
                kept[index].cents -= cut; excess -= cut
            }
        }
        kept.removeAll { $0.cents <= 0 }
        guard kept != budgetAllocations else { return self }
        var copy = self
        copy.budgetAllocations = kept
        return copy
    }

    /// Sets how much of one income goes to one month's budget; zero removes it. `expected` is the
    /// amount the person saw for that month, so a repeated tap, a second device or a stale screen
    /// can't apply the same change twice.
    @discardableResult
    mutating func setIncomeAllocation(source: String, month: String, cents: Int, expected: Int,
                                      confirmedDistinct: Bool = false, now: Date = Date()) throws -> BudgetAllocation? {
        guard let income = incomeSource(source) else {
            throw reviewError("请先确认这笔钱是收入，再加入预算。", "Confirm this money as income before adding it to a budget.", "Sahkan wang ini sebagai pendapatan sebelum menambahnya ke bajet.")
        }
        guard budgetMonthIsValid(month), cents >= 0, cents <= 10_000_000_000 else {
            throw reviewError("预算月份或金额无效。", "Invalid budget month or amount.", "Bulan atau amaun bajet tidak sah.")
        }
        let index = budgetAllocations.firstIndex { $0.source == source && $0.month == month }
        let current = index.map { budgetAllocations[$0].cents } ?? 0
        guard current == expected else {
            throw reviewError("这笔收入的预算金额已改变，请重新打开后再试。", "This income's budget amount has changed. Reopen it and try again.", "Jumlah bajet daripada pendapatan ini telah berubah. Buka semula dan cuba lagi.")
        }
        guard cents != current else { return index.map { budgetAllocations[$0] } }
        guard allocatedTotal(for: source) - current + cents <= income.cents else {
            throw reviewError("超过了这笔收入尚未加入预算的金额。", "That's more than this income has left to add.", "Amaun melebihi baki pendapatan ini.")
        }
        if allocatedTotal(for: source) == 0, !confirmedDistinct, let other = likelyDuplicateIncome(of: source) {
            throw reviewError("这笔收入可能与已加入预算的「" + other.name + "」是同一笔钱。请核对后确认这是另一笔收入。",
                              "This may be the same money as " + other.name + ", which is already in a budget. Check it, then confirm it's separate income.",
                              "Ini mungkin wang yang sama dengan " + other.name + " yang sudah dalam bajet. Semak, kemudian sahkan ia pendapatan berasingan.")
        }
        var copy = self
        var result: BudgetAllocation?
        if cents == 0 {
            if let index { copy.budgetAllocations.remove(at: index) }
        } else if let index {
            copy.budgetAllocations[index].cents = cents
            copy.budgetAllocations[index].date = now
            copy.budgetAllocations[index].automatic = nil
            result = copy.budgetAllocations[index]
        } else {
            let allocation = BudgetAllocation(source: source, month: month, cents: cents, date: now)
            copy.budgetAllocations.append(allocation)
            result = allocation
        }
        self = try copy.validated()
        return result
    }

    /// Adds the chosen share of newly confirmed income to `now`'s month: once per income, under
    /// the same rules as a person's own allocation. A possible duplicate is left for review.
    @discardableResult
    mutating func autoAllocateIncome(source: String, percent: Int, now: Date = Date()) throws -> BudgetAllocation? {
        guard (1...100).contains(percent), let income = incomeSource(source),
              allocatedTotal(for: source) == 0, likelyDuplicateIncome(of: source) == nil else { return nil }
        let cents = income.cents * percent / 100
        guard cents > 0 else { return nil }
        var copy = self
        guard let allocation = try copy.setIncomeAllocation(source: source, month: monthKey(now), cents: cents, expected: 0, now: now),
              let index = copy.budgetAllocations.firstIndex(where: { $0.id == allocation.id }) else { return nil }
        copy.budgetAllocations[index].automatic = true
        self = try copy.validated()
        return copy.budgetAllocations[index]
    }

    /// Call in the same write that saves or confirms income: applies the automatic setting when
    /// it is on and says what to show. Nil for anything that isn't income.
    mutating func settleNewIncome(source: String, autoPercent: Int?, now: Date = Date()) throws -> IncomeBudgetOutcome? {
        guard let income = incomeSource(source) else { return nil }
        // Interest stays in the account even when automatic budget allocation is on.
        // Explicit allocations remain available from income details.
        guard income.kind != .interest else { return nil }
        let duplicate = allocatedTotal(for: source) == 0 ? likelyDuplicateIncome(of: source) : nil
        var automatic: Int?
        if let autoPercent, duplicate == nil, let allocation = try autoAllocateIncome(source: source, percent: autoPercent, now: now) {
            automatic = allocation.cents
        }
        return IncomeBudgetOutcome(source: source, name: income.name, cents: income.cents, incomeDate: income.date, month: monthKey(now),
                                   automatic: automatic, percent: automatic == nil ? nil : autoPercent, duplicateName: duplicate?.name)
    }

    /// The months an income's allocations shrink by when it becomes `newCents`, latest first,
    /// so an edit can explain the budget change before it is saved.
    func allocationAdjustments(source: String, newCents: Int) -> [BudgetAdjustment] {
        var excess = allocatedTotal(for: source) - max(0, newCents)
        guard excess > 0 else { return [] }
        var result: [BudgetAdjustment] = []
        for allocation in allocations(for: source).reversed() where excess > 0 {
            let cut = min(allocation.cents, excess)
            result.append(BudgetAdjustment(month: allocation.month, before: allocation.cents, after: allocation.cents - cut))
            excess -= cut
        }
        return result
    }
    /// Every allocation an income has, for a deletion or reclassification to explain.
    func allocationRemovals(source: String) -> [BudgetAdjustment] {
        allocations(for: source).reversed().map { BudgetAdjustment(month: $0.month, before: $0.cents, after: 0) }
    }
    private mutating func applyAdjustments(_ adjustments: [BudgetAdjustment], source: String, now: Date) {
        for change in adjustments {
            guard let index = budgetAllocations.firstIndex(where: { $0.source == source && $0.month == change.month }) else { continue }
            if change.after <= 0 { budgetAllocations.remove(at: index) }
            else { budgetAllocations[index].cents = change.after; budgetAllocations[index].date = now }
        }
    }

    /// Saves new manual income. A second save of the same draft is refused, never doubled.
    mutating func addIncome(_ entry: IncomeEntry, autoPercent: Int? = nil, now: Date = Date()) throws -> IncomeBudgetOutcome? {
        try entry.validate()
        guard !incomes.contains(where: { $0.id == entry.id }) else {
            throw reviewError("这笔收入已保存，不能重复保存。", "This income is already saved.", "Pendapatan ini sudah disimpan.")
        }
        var copy = self
        copy.incomes.append(entry)
        let outcome = try copy.settleNewIncome(source: entry.sourceKey, autoPercent: autoPercent, now: now)
        self = try copy.validated()
        return outcome
    }
    /// Saves an edit. A lower amount trims the income's allocations (latest month first) so a
    /// budget never holds more than the income; the result is what the editor explained.
    @discardableResult
    mutating func updateIncome(_ entry: IncomeEntry, replacing original: IncomeEntry, now: Date = Date()) throws -> [BudgetAdjustment] {
        try entry.validate()
        guard entry.id == original.id, let index = incomes.firstIndex(where: { $0.id == original.id }), incomes[index] == original else {
            throw reviewError("记录已改变，请重新打开。", "Record changed. Reopen it.", "Rekod berubah. Buka semula.")
        }
        let adjustments = allocationAdjustments(source: entry.sourceKey, newCents: entry.cents)
        var copy = self
        copy.incomes[index] = entry
        copy.applyAdjustments(adjustments, source: entry.sourceKey, now: now)
        self = try copy.validated()
        return adjustments
    }
    /// Deletes manual income and its allocations together; undo restores both.
    mutating func deleteIncome(_ expected: IncomeEntry) throws -> DeletedLedgerRecord {
        guard let index = incomes.firstIndex(where: { $0.id == expected.id }), incomes[index] == expected else {
            throw reviewError("记录已改变或已删除，请重新打开后再试。", "Record changed or was deleted. Reopen it and try again.", "Rekod berubah atau dipadam. Buka semula dan cuba lagi.")
        }
        var copy = self
        let removed = copy.budgetAllocations.filter { $0.source == expected.sourceKey }
        copy.budgetAllocations.removeAll { $0.source == expected.sourceKey }
        copy.incomes.remove(at: index)
        self = try copy.validated()
        return DeletedLedgerRecord(notices: [], before: [], after: [], incomes: [expected], allocations: removed)
    }
    func incomeEntries(in month: Date, search: String = "") -> [IncomeEntry] {
        let key = monthKey(month)
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return incomes.filter { entry in
            guard monthKey(entry.date) == key else { return false }
            let texts: [String] = [entry.source, entry.note ?? "", entry.kind.label]
            return query.isEmpty || texts.contains { $0.localizedCaseInsensitiveContains(query) } || Self.amountMatches(query, entry.cents)
        }.sorted { $0.date == $1.date ? $0.id < $1.id : $0.date > $1.date }
    }
}

// MARK: - RHB statement reconciliation
struct StatementRow: Identifiable, Equatable, Sendable {
    let id: String
    let date: Date
    let description: String
    let serial: String
    let debit: Int
    let credit: Int
    let balance: Int
    var detail = ""
    var analysisText: String {
        // Long numeric identifiers are unnecessary for purchase categorization.
        String((description + " " + detail).replacingOccurrences(of: #"\b\d[\d -]{6,}\d\b"#, with: "[redacted]", options: .regularExpression).prefix(1000))
    }
    var cents: Int { debit + credit }
    var isExpense: Bool { debit > 0 && ["DEBITCARD TXN D", "SERVICE CHARGE", "SERVICE FEE", "BANK CHARGES", "SALE DEBIT", "POS PURCHASE", "DEBIT CARD ISSUANCE FEE"].contains(description.uppercased()) }
    var isInterest: Bool { credit > 0 && ["PROFIT CREDIT", "INTEREST CREDIT", "CREDIT INTEREST", "DAILY INTEREST PAYOUT", "HIBAH/PROFIT, , ,"].contains(description.uppercased()) }
}
struct RHBStatement: Sendable {
    var provider: String = "RHB"
    var verificationNote: String = ""
    var reviewOnly: Bool = false
    let accountHash: String
    let suffix: String
    let start: Date
    let end: Date
    let opening: Int
    let closing: Int
    let debitCount: Int
    let creditCount: Int
    let debitTotal: Int
    let creditTotal: Int
    let rows: [StatementRow]
    static var calendar: Calendar {
        var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Asia/Kuala_Lumpur")!; return c
    }
    static func hash(_ text: String) -> String { SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined() }
    static func failure() -> Error {
        reviewError("月结单格式或余额校验未通过。请使用已支持版式的完整原始文字版 PDF，不能缺页；本次未写入账目。", "Statement format or balance checks failed. Use a complete original text PDF in a supported layout. No entries were written.", "Format atau semakan baki gagal. Gunakan PDF teks asal lengkap dalam format disokong. Tiada rekod ditulis.")
    }
    func validate() throws {
        guard start <= end, !rows.isEmpty, rows.count <= 500, Set(rows.map(\.id)).count == rows.count,
              debitCount == rows.filter({ $0.debit > 0 }).count, creditCount == rows.filter({ $0.credit > 0 }).count,
              debitTotal == rows.reduce(0, { $0 + $1.debit }), creditTotal == rows.reduce(0, { $0 + $1.credit }),
              opening - debitTotal + creditTotal == closing else { throw Self.failure() }
        var previous = opening, previousDate = start
        for row in rows {
            guard row.date >= previousDate, row.date <= end, row.date >= start,
                  row.debit >= 0, row.credit >= 0, row.debit <= 10_000_000_000, row.credit <= 10_000_000_000,
                  (row.debit > 0) != (row.credit > 0), row.description.count <= 200,
                  !row.description.isEmpty, previous - row.debit + row.credit == row.balance else { throw Self.failure() }
            previous = row.balance; previousDate = row.date
        }
        guard previous == closing else { throw Self.failure() }
    }
    /// Reads only the sampled RHB six-column layout. Amounts and directions are
    /// obtained from column positions, never inferred by an LLM.
    static func read(_ data: Data, expectedProvider: String? = nil) throws -> RHBStatement {
        guard data.count <= 10_000_000, let document = PDFDocument(data: data), !document.isLocked,
              (1...20).contains(document.pageCount) else { throw failure() }
        let pages = (0..<document.pageCount).compactMap { document.page(at: $0) }
        if expectedProvider == "TNG" { return try TNGStatementReader.read(pages) }
        guard pages.allSatisfy({ $0.numberOfCharacters <= 60_000 && $0.rotation == 0 }) else { throw failure() }
        let full = pages.compactMap(\.string).joined(separator: "\n")
        if !(full.contains("RHB") && full.contains("B/F BALANCE")) {
            return try AdditionalStatementReader.read(pages)
        }
        func matches(_ pattern: String, _ text: String) -> [NSTextCheckingResult] {
            (try? NSRegularExpression(pattern: pattern).matches(in: text, range: NSRange(location: 0, length: (text as NSString).length))) ?? []
        }
        let flat = full.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        guard full.contains("RHB"), full.contains("Debit"), full.contains("Credit"),
              let period = matches(#"Statement Period\s*/\s*Tempoh Penyata\s*:\s*(\d{2} [A-Za-z]{3} \d{2})\s*[–-]\s*(\d{2} [A-Za-z]{3} \d{2})"#, flat).first else { throw failure() }
        let formatter = DateFormatter(); formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = calendar; formatter.timeZone = calendar.timeZone; formatter.dateFormat = "dd MMM yy"; formatter.isLenient = false
        formatter.twoDigitStartDate = calendar.date(from: DateComponents(year: 2000, month: 1, day: 1))
        guard let start = formatter.date(from: (flat as NSString).substring(with: period.range(at: 1))),
              let end = formatter.date(from: (flat as NSString).substring(with: period.range(at: 2))), end >= start,
              end <= Date(), (calendar.dateComponents([.day], from: start, to: end).day ?? 999) <= 366 else { throw failure() }
        // Only one savings account is supported. Hash the number; do not retain
        // the full number, statement holder, address, or YTD profit summary.
        let numbers = matches(#"SAVINGS ACCOUNT-i\s+(\d{8,20})\b"#, flat).map { (flat as NSString).substring(with: $0.range(at: 1)) }
        guard Set(numbers).count == 1, let account = numbers.first else { throw failure() }
        let accountHash = hash("RHB:" + account)
        func moneyValue(_ text: String) throws -> Int {
            let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard clean.range(of: #"^-?(?:\d{1,3}(?:,\d{3})+|\d+)\.\d{2}$"#, options: .regularExpression) != nil,
                  let value = Decimal(string: clean.replacingOccurrences(of: ",", with: ""), locale: Locale(identifier: "en_US_POSIX")), abs(value) <= 100_000_000 else { throw failure() }
            return NSDecimalNumber(decimal: value * 100).intValue
        }
        var rows: [StatementRow] = [], opening: Int?, closing: Int?, counts: (Int, Int)?, totals: (Int, Int)?
        for page in pages {
            try Task.checkCancellation()
            let text = page.string ?? "", ns = text as NSString, bounds = page.bounds(for: .mediaBox)
            guard bounds.width > 0, bounds.height > 0 else { throw failure() }
            func box(_ range: NSRange) -> CGRect { page.selection(for: range)?.bounds(for: page) ?? .zero }
            func cell(_ x1: Double, _ x2: Double, _ band: CGRect) -> String {
                let rect = CGRect(x: bounds.minX + bounds.width * x1, y: band.minY - 0.8,
                                  width: bounds.width * (x2 - x1), height: band.height + 1.6)
                return (page.selection(for: rect)?.string ?? "").split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
            }
            let dateMatches = matches(#"\b\d{2} [A-Za-z]{3}\b"#, text).filter {
                let b = box($0.range); return b.width > 0 && b.minX / bounds.width < 0.13 && b.minX / bounds.width > 0.05
            }.sorted { box($0.range).midY > box($1.range).midY }
            for (index, match) in dateMatches.enumerated() {
                let band = box(match.range), day = ns.substring(with: match.range)
                let description = cell(0.13, 0.45, band), serial = cell(0.45, 0.60, band)
                let debitText = cell(0.60, 0.72, band), creditText = cell(0.72, 0.85, band), balanceText = cell(0.85, 0.95, band)
                let balance = try moneyValue(balanceText)
                if description == "B/F BALANCE" { guard opening == nil else { throw failure() }; opening = balance; continue }
                if description == "C/F BALANCE" { guard closing == nil else { throw failure() }; closing = balance; continue }
                guard closing == nil else { throw failure() }
                let dates = (calendar.component(.year, from: start)...calendar.component(.year, from: end)).compactMap { year in
                    formatter.dateFormat = "dd MMM yyyy"
                    return formatter.date(from: day + " " + String(year))
                }.filter { $0 >= start && $0 <= end }
                guard dates.count == 1, let date = dates.first else { throw failure() }
                let debit = debitText.isEmpty ? 0 : try moneyValue(debitText), credit = creditText.isEmpty ? 0 : try moneyValue(creditText)
                let rowID = "statement:" + hash([accountHash, String(date.timeIntervalSince1970), description, serial, String(debit), String(credit), String(balance)].joined(separator: "|"))
                let nextY = index + 1 < dateMatches.count ? box(dateMatches[index + 1].range).maxY + 1 : band.minY - 40
                let lower = max(nextY, band.minY - 40)
                let detailRect = CGRect(x: bounds.width * 0.13, y: lower, width: bounds.width * 0.32, height: max(0, band.minY - 1 - lower))
                let detail = (page.selection(for: detailRect)?.string ?? "").split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
                rows.append(StatementRow(id: rowID, date: date, description: description, serial: serial, debit: debit, credit: credit, balance: balance, detail: String(detail.prefix(1000))))
            }
            for match in matches("Total Count", text) {
                let band = box(match.range)
                guard counts == nil, let d = Int(cell(0.60, 0.72, band)), let c = Int(cell(0.72, 0.85, band)) else { throw failure() }
                counts = (d,c)
                for m in matches(#"\(RM\)"#, text) {
                    let b = box(m.range)
                    if b.midY < band.midY && band.midY - b.midY < 40 && b.minX / bounds.width > 0.40 {
                        guard totals == nil else { throw failure() }
                        totals = (try moneyValue(cell(0.60, 0.72, b)), try moneyValue(cell(0.72, 0.85, b)))
                    }
                }
            }
        }
        guard let opening, let closing, let counts, let totals else { throw failure() }
        let result = RHBStatement(accountHash: accountHash, suffix: String(account.suffix(4)), start: start, end: end,
                                  opening: opening, closing: closing, debitCount: counts.0, creditCount: counts.1, debitTotal: totals.0, creditTotal: totals.1, rows: rows)
        try result.validate(); return result
    }
}

/// Strict adapters for the supplied layouts. Only transaction columns enter the
/// ledger; document headers, addresses and full account numbers are discarded.
private enum AdditionalStatementReader {
    static func matches(_ pattern: String, _ text: String) -> [NSTextCheckingResult] {
        (try? NSRegularExpression(pattern: pattern).matches(in: text, range: NSRange(location: 0, length: (text as NSString).length))) ?? []
    }
    static func capture(_ pattern: String, _ text: String, _ group: Int = 1) throws -> String {
        guard let m = matches(pattern, text).first else { throw RHBStatement.failure() }
        return (text as NSString).substring(with: m.range(at: group))
    }
    static func amount(_ text: String) throws -> Int {
        var s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix(".") { s = "0" + s }
        guard s.range(of: #"^-?(?:\d{1,3}(?:,\d{3})+|\d+)\.\d{2}$"#, options: .regularExpression) != nil,
              let d = Decimal(string: s.replacingOccurrences(of: ",", with: ""), locale: Locale(identifier: "en_US_POSIX")),
              abs(d) <= 100_000_000 else { throw RHBStatement.failure() }
        return NSDecimalNumber(decimal: d * 100).intValue
    }
    static func date(_ text: String, _ format: String) throws -> Date {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = RHBStatement.calendar; f.timeZone = f.calendar.timeZone
        f.dateFormat = format; f.isLenient = false
        f.twoDigitStartDate = f.calendar.date(from: DateComponents(year: 2000, month: 1, day: 1))
        guard let result = f.date(from: text) else { throw RHBStatement.failure() }; return result
    }
    struct Page {
        let pdf: PDFPage
        var text: String { pdf.string ?? "" }
        var bounds: CGRect { pdf.bounds(for: .mediaBox) }
        func box(_ range: NSRange) -> CGRect { pdf.selection(for: range)?.bounds(for: pdf) ?? .zero }
        func cell(_ left: Double, _ right: Double, _ band: CGRect) -> String {
            let r = CGRect(x: bounds.minX + bounds.width * left, y: band.minY - 2.5,
                           width: bounds.width * (right - left), height: band.height + 5)
            return (pdf.selection(for: r)?.string ?? "").split(whereSeparator: \.isWhitespace).joined(separator: " ")
        }
        func label(_ name: String) throws -> CGRect {
            guard let m = matches(NSRegularExpression.escapedPattern(for: name), text).first else { throw RHBStatement.failure() }
            return box(m.range)
        }
        func value(_ name: String, _ left: Double, _ right: Double = 0.96) throws -> Int {
            try amount(cell(left, right, label(name)))
        }
        func entries(_ pattern: String, left: Double, right: Double) -> [NSTextCheckingResult] {
            matches(pattern, text).filter {
                let b = box($0.range), x = (b.minX - bounds.minX) / bounds.width
                return b.width > 0 && x >= left && x < right
            }.sorted { box($0.range).midY > box($1.range).midY }
        }
    }
    static func read(_ pages: [PDFPage]) throws -> RHBStatement {
        let p = pages.map { Page(pdf: $0) }
        let full = p.map(\.text).joined(separator: "\n")
        let flat = full.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard let first = p.first else { throw RHBStatement.failure() }
        let provider: String, number: String, start: Date, end: Date, opening: Int, closing: Int
        var debitTotal: Int?, creditTotal: Int?, debitCount: Int?, creditCount: Int?
        var note = "", reviewOnly = false
        var rows: [StatementRow] = []
        // Single-page layouts are intentionally restricted until multipage
        // samples can verify page continuations and repeated headers.
        if full.contains("AmBank") && full.contains("ACCOUNT SUMMARY") {
            guard p.count == 1, flat.contains("MYR"), flat.contains("1 of 1") else { throw RHBStatement.failure() }
            provider = "AmBank"
            number = try capture(#"^(\d{8,20})$"#, first.cell(0.78, 0.96, first.label("ACCOUNT NO.")))
            let period = #"(\d{2}/\d{2}/\d{4})\s*-\s*(\d{2}/\d{2}/\d{4})"#
            start = try date(capture(period, flat), "dd/MM/yyyy"); end = try date(capture(period, flat, 2), "dd/MM/yyyy")
            opening = try first.value("OPENING BALANCE", 0.75)
            closing = try first.value("CLOSING BALANCE", 0.75)
            debitTotal = try first.value("TOTAL DEBITS", 0.75); creditTotal = try first.value("TOTAL CREDITS", 0.75)
            debitCount = Int(try first.cell(0.55, 0.75, first.label("TOTAL DEBITS")))
            creditCount = Int(try first.cell(0.55, 0.75, first.label("TOTAL CREDITS")))
            guard debitCount != nil, creditCount != nil else { throw RHBStatement.failure() }
            let year = RHBStatement.calendar.component(.year, from: start)
            for m in first.entries(#"\b\d{2}[A-Za-z]{3}\b"#, left: 0.06, right: 0.13) {
                let b = first.box(m.range)
                let d = try date((first.text as NSString).substring(with: m.range) + String(year), "ddMMMyyyy")
                let desc = first.cell(0.133, 0.468, b)
                let dr = first.cell(0.58, 0.70, b), cr = first.cell(0.70, 0.82, b)
                rows.append(StatementRow(id: "", date: d, description: desc, serial: first.cell(0.468, 0.58, b),
                                         debit: dr.isEmpty ? 0 : try amount(dr), credit: cr.isEmpty ? 0 : try amount(cr), balance: try amount(first.cell(0.82, 0.96, b))))
            }
        } else if full.contains("Hong Leong Bank") && full.contains("SAVINGS ACCOUNT STATEMENT") {
            guard p.count == 1, flat.contains("MYR"), matches(#"1\s+of\s+1"#, flat).count == 1 else { throw RHBStatement.failure() }
            provider = "Hong Leong"
            number = try capture(#"A/C No\s*/\s*No Akaun\s*:\s*(\d+)"#, flat)
            let period = #"(\d{2}/\d{2}/\d{2})\s*-\s*(\d{2}/\d{2}/\d{2})"#
            start = try date(capture(period, flat), "dd/MM/yy"); end = try date(capture(period, flat, 2), "dd/MM/yy")
            opening = try first.value("Balance from previous statement", 0.81)
            closing = try first.value("Closing Balance", 0.81)
            debitTotal = try first.value("Total Withdrawals", 0.44, 0.58); creditTotal = try first.value("Total Deposits", 0.44, 0.58)
            debitCount = Int(try first.cell(0.36, 0.42, first.label("Total Withdrawals")))
            creditCount = Int(try first.cell(0.36, 0.42, first.label("Total Deposits")))
            guard debitCount != nil, creditCount != nil else { throw RHBStatement.failure() }
            var running = opening
            // PDFKit can concatenate the date and the adjacent description.
            // Guard against extra digits rather than requiring a word boundary;
            // entries still restricts matches to the physical date column.
            for m in first.entries(#"(?<!\d)\d{2}-\d{2}-\d{4}(?!\d)"#, left: 0.08, right: 0.16) {
                let b = first.box(m.range), dr = first.cell(0.677, 0.81, b), cr = first.cell(0.543, 0.677, b)
                let debit = dr.isEmpty ? 0 : try amount(dr), credit = cr.isEmpty ? 0 : try amount(cr)
                let printed = first.cell(0.81, 0.945, b)
                running = running - debit + credit
                if !printed.isEmpty { guard try amount(printed) == running else { throw RHBStatement.failure() } }
                else { note = tr("部分逐笔余额未印出，已按借贷计算，并与下一笔印出余额和月结总计核对。", "Some running balances aren't printed. They were worked out from the amounts and checked against the next printed balance and the statement totals.", "Sebahagian baki tidak dicetak. Ia dikira daripada amaun dan disemak dengan baki bercetak seterusnya serta jumlah penyata.") }
                rows.append(StatementRow(id: "", date: try date((first.text as NSString).substring(with: m.range), "dd-MM-yyyy"),
                                         description: first.cell(0.165, 0.543, b), serial: "", debit: debit, credit: credit, balance: running))
            }
        } else if full.contains("Maybank") && full.contains("BEGINNING BALANCE") {
            guard p.count == 1, full.contains("SAVINGS ACCOUNT-I"), !full.contains("USD"), !full.contains("SGD") else { throw RHBStatement.failure() }
            provider = "Maybank"
            number = try capture(#"\b(\d{6}-\d{6})\b"#, flat).replacingOccurrences(of: "-", with: "")
            // The statement date is the rightmost date in the header.
            guard let m = first.entries(#"\b\d{2}/\d{2}/\d{2}\b"#, left: 0.80, right: 0.98).first else { throw RHBStatement.failure() }
            end = try date((first.text as NSString).substring(with: m.range), "dd/MM/yy")
            guard let month = RHBStatement.calendar.dateInterval(of: .month, for: end),
                  RHBStatement.calendar.date(byAdding: .day, value: -1, to: month.end) == end else { throw RHBStatement.failure() }
            start = month.start
            opening = try first.value("BEGINNING BALANCE", 0.80)
            closing = try first.value("ENDING BALANCE", 0.61, 0.78)
            debitTotal = try first.value("TOTAL DEBIT", 0.61, 0.78); creditTotal = try first.value("TOTAL CREDIT", 0.61, 0.78)
            for m in first.entries(#"\b\d{2}/\d{2}/\d{2}\b"#, left: 0.06, right: 0.16) {
                let b = first.box(m.range), signed = first.cell(0.61, 0.78, b)
                guard signed.hasSuffix("+") || signed.hasSuffix("-") else { throw RHBStatement.failure() }
                let value = try amount(String(signed.dropLast()))
                rows.append(StatementRow(id: "", date: try date((first.text as NSString).substring(with: m.range), "dd/MM/yy"),
                                         description: first.cell(0.165, 0.60, b), serial: "", debit: signed.hasSuffix("-") ? value : 0,
                                         credit: signed.hasSuffix("+") ? value : 0, balance: try amount(first.cell(0.79, 0.96, b))))
            }
        } else if flat.contains("YTL Digital Bank") && flat.contains("Main Account / Akaun Utama") {
            guard p.count == 3, full.contains("END OF STATEMENT"), full.contains("MYR") else { throw RHBStatement.failure() }
            provider = "Ryt Bank"
            number = try capture(#"Nombor Akaun Simpanan\s*:\s*(\d{2} \d{4} \d{4})"#, flat).replacingOccurrences(of: " ", with: "")
            let period = #"From (\d{1,2} [A-Za-z]{3} \d{4}) to (\d{1,2} [A-Za-z]{3} \d{4})"#
            start = try date(capture(period, flat), "d MMM yyyy"); end = try date(capture(period, flat, 2), "d MMM yyyy")
            // Summary numbers sit below the Main Savings label baseline.
            let summaryBand = try first.label("Main Savings").offsetBy(dx: 0, dy: -6)
            opening = try amount(first.cell(0.28, 0.38, summaryBand))
            closing = try amount(first.cell(0.82, 0.94, summaryBand))
            let interest = try amount(first.cell(0.40, 0.52, summaryBand).replacingOccurrences(of: "+", with: ""))
            debitTotal = try amount(first.cell(0.54, 0.66, summaryBand))
            creditTotal = try amount(first.cell(0.68, 0.80, summaryBand)) + interest
            let transactions = p[1]
            guard try transactions.value("Opening balance", 0.82) == opening,
                  try transactions.value("Closing balance (MYR)", 0.82) == closing else { throw RHBStatement.failure() }
            for m in transactions.entries(#"\b\d{1,2} [A-Za-z]{3} \d{4}\b"#, left: 0.06, right: 0.18) {
                let b = transactions.box(m.range), desc = transactions.cell(0.20, 0.70, b)
                if desc == "Opening balance" { continue }
                let signed = transactions.cell(0.70, 0.81, b)
                guard signed.hasPrefix("+") || signed.hasPrefix("-") else { throw RHBStatement.failure() }
                let value = try amount(String(signed.dropFirst()))
                rows.append(StatementRow(id: "", date: try date((transactions.text as NSString).substring(with: m.range), "d MMM yyyy"), description: desc, serial: "",
                                         debit: signed.hasPrefix("-") ? value : 0, credit: signed.hasPrefix("+") ? value : 0,
                                         balance: try amount(transactions.cell(0.82, 0.94, b))))
            }
            note = tr("仅核对 Main Savings 主账户，不包括 Pocket，也不使用汇总 Total 作为主账户余额。", "Only the Main Savings account is checked. Pockets are left out, and the combined Total isn't used as its balance.", "Hanya akaun Main Savings disemak. Pocket tidak termasuk, dan jumlah gabungan tidak digunakan sebagai bakinya.")
        } else if full.contains("Wise Payments Malaysia") && full.contains("MYR statement") {
            guard p.count == 1, matches(#"\b1\s*/\s*1\b"#, flat).count == 1 else { throw RHBStatement.failure() }
            provider = "Wise"
            let period = #"(\d{1,2} [A-Za-z]+ \d{4}) \[GMT\+08:00\] - (\d{1,2} [A-Za-z]+ \d{4}) \[GMT\+08:00\]"#
            start = try date(capture(period, flat), "d MMMM yyyy"); end = try date(capture(period, flat, 2), "d MMMM yyyy")
            // Only the sampled one-row incoming layout is accepted. Other Wise
            // layouts require dedicated direction/order tests before import.
            let ids = matches(#"Transaction: ([A-Z]+-[0-9]+)"#, full)
            guard ids.count == 1 else { throw RHBStatement.failure() }
            number = try capture(#"\b(\d{15})\b"#, full)
            let closingText = try capture(#"\]\s*([\d,]+\.\d{2}) MYR"#, flat)
            closing = try amount(closingText)
            let band = try first.label("Received money from")
            guard first.cell(0.73, 0.83, band).isEmpty else { throw RHBStatement.failure() }
            let credit = try amount(first.cell(0.63, 0.73, band))
            guard try amount(first.cell(0.84, 0.95, band)) == closing else { throw RHBStatement.failure() }
            let rowDate = try date(capture(#"(\d{1,2} [A-Za-z]+ \d{4})\s*\| Transaction:"#, flat), "d MMMM yyyy")
            opening = closing - credit
            rows = [StatementRow(id: "", date: rowDate, description: first.cell(0.07, 0.63, band),
                                 serial: (full as NSString).substring(with: ids[0].range(at: 1)), debit: 0, credit: credit, balance: closing)]
            note = tr("此格式未印期初余额，期初为根据期末与交易推算的值。所有交易留待确认，不能据此认定整月核对通过。", "This layout has no opening balance, so it was worked out from the closing balance. Every transaction waits for your review, and the month isn't fully checked.", "Format ini tiada baki awal, jadi ia dikira daripada baki akhir. Semua transaksi menunggu semakan anda, dan bulan ini belum disemak sepenuhnya.")
            reviewOnly = true
        } else { throw RHBStatement.failure() }
        guard start <= end, end <= Date(), (RHBStatement.calendar.dateComponents([.day], from: start, to: end).day ?? 999) <= 366 else { throw RHBStatement.failure() }
        let accountHash = RHBStatement.hash(provider + ":" + number)
        rows = rows.map { row in
            let id = "statement:" + RHBStatement.hash([accountHash, String(row.date.timeIntervalSince1970), row.description, row.serial,
                                                       String(row.debit), String(row.credit), String(row.balance)].joined(separator: "|"))
            return StatementRow(id: id, date: row.date, description: row.description, serial: row.serial, debit: row.debit, credit: row.credit, balance: row.balance, detail: row.detail)
        }
        let result = RHBStatement(provider: provider, verificationNote: note, reviewOnly: reviewOnly,
                                  accountHash: accountHash, suffix: String(number.suffix(4)), start: start, end: end, opening: opening, closing: closing,
                                  debitCount: debitCount ?? rows.filter { $0.debit > 0 }.count,
                                  creditCount: creditCount ?? rows.filter { $0.credit > 0 }.count,
                                  debitTotal: debitTotal ?? rows.reduce(0) { $0 + $1.debit }, creditTotal: creditTotal ?? rows.reduce(0) { $0 + $1.credit }, rows: rows)
        try result.validate(); return result
    }
}

struct StatementImportStamp: Codable, Equatable {
    let batch: String
    let count: Int
    let created: Date
    let noticeHash: String
    let expenseHash: String?
    static func digest<T: Encodable>(_ value: T) throws -> String {
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        return RHBStatement.hash(String(decoding: try encoder.encode(value), as: UTF8.self))
    }
    static func read(_ notice: TNGNotice) -> StatementImportStamp? {
        notice.statementImport
    }
}
struct StatementImportResult: Sendable {
    let batch: String
    var added = 0
    var pending = 0
    var skipped = 0
    var matched = 0
    var existingPending = 0
    var possibleDuplicates = 0
}
struct StatementReconciliation {
    let openingDifference: Int?
    let closingDifference: Int?
    let pending: [TNGNotice]
    let unassigned: [TNGNotice]
    let missing: [StatementRow]
    let possibleMatches: [StatementRow]
}
extension Ledger {
    /// Read-only explanations, never an automatic balance correction.
    func statementReconciliation(_ statement: RHBStatement, account: BankAccount) -> StatementReconciliation {
        let cutoff = RHBStatement.calendar.date(byAdding: .day, value: 1, to: statement.end)!
        let period = tngNotices.filter { $0.date >= statement.start && $0.date < cutoff && $0.status != "ignored" }
        let missingRows = statement.rows.filter { row in
            row.date >= account.openingDate && !seenEvents.contains(row.id) && !tngNotices.contains { $0.id == row.id }
        }
        return StatementReconciliation(
            openingDifference: statementBalance(account, before: statement.start).map { statement.opening - $0 },
            closingDifference: statementBalance(account, before: cutoff).map { statement.closing - $0 },
            pending: period.filter { $0.bankAccountID == account.id && ["pending", "transfer"].contains($0.status) }.sorted { $0.date > $1.date },
            unassigned: period.filter { $0.bankAccountID == nil && financialProvider($0.provider) == statement.provider }.sorted { $0.date > $1.date },
            missing: missingRows.filter { !statementMayExist($0, accountID: account.id) },
            possibleMatches: missingRows.filter { statementMayExist($0, accountID: account.id) })
    }

    /// Candidates only: equal amounts are never proof of a duplicate.
    func duplicateExpenseCandidates(cents: Int, date: Date, accountID: String?) -> [Expense] {
        expenses.filter {
            $0.cents == cents && $0.paidByFriend == nil &&
            (accountID == nil || $0.bankAccountID == nil || $0.bankAccountID == accountID) &&
            abs(RHBStatement.calendar.startOfDay(for: $0.date).timeIntervalSince(RHBStatement.calendar.startOfDay(for: date))) <= 3 * 86400
        }.sorted { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) }
    }

    func hasCrossSourcePaymentCandidate(_ payment: TNGParsed, date: Date) -> Bool {
        guard payment.kind == "payment" else { return false }
        let accountID = automaticBankAccount(source: payment.sourceBank, suffix: payment.accountSuffix)
        let name = merchantIdentity(payment.party)
        return duplicateExpenseCandidates(cents: payment.cents, date: date, accountID: accountID).contains { entry in
            let statementEntry = tngNotices.contains { $0.expenseID == entry.id && $0.statementImport != nil }
            guard entry.source != payment.sourceBank || statementEntry else { return false }
            let sameReference = payment.reference.map { $0.count >= 6 && $0 == entry.transactionReference } ?? false
            let sameName = !name.isEmpty && merchantIdentity(entry.merchant) == name
            // A statement has only a posting day and often a generic merchant.
            // On the same account, keep a later notification pending for review.
            if statementEntry, let accountID, entry.bankAccountID == accountID { return true }
            if sameReference { return true }
            if !sameName, sameShop(entry.merchant, payment.party), abs(entry.date.timeIntervalSince(date)) <= 120 { return true }
            return sameName && (accountID != nil && entry.bankAccountID == accountID || abs(entry.date.timeIntervalSince(date)) <= 120)
        }
    }

    func hasCrossSourceSettlementCandidate(_ payment: TNGParsed, date: Date) -> Bool {
        guard let accountID = automaticBankAccount(source: payment.sourceBank, suffix: payment.accountSuffix) else { return false }
        return tngNotices.contains {
            $0.status == "settlement" && $0.provider != payment.sourceBank &&
            $0.bankAccountID == accountID && $0.cents == payment.cents &&
            ($0.kind == "incoming") == (payment.kind == "incoming") &&
            abs($0.date.timeIntervalSince(date)) <= 3 * 86400
        }
    }

    func duplicateNoticeCandidates(_ notice: TNGNotice) -> [TNGNotice] {
        tngNotices.filter {
            $0.id != notice.id && $0.cents == notice.cents &&
            // An unclear notice may be money either way.
            (notice.kind == "unknown" || ($0.kind == "incoming") == (notice.kind == "incoming")) &&
            ["recorded", "income", "repayment", "reimbursement", "settlement", "creditReturn"].contains($0.status) &&
            (notice.bankAccountID == nil || $0.bankAccountID == nil || $0.bankAccountID == notice.bankAccountID) &&
            abs($0.date.timeIntervalSince(notice.date)) <= 3 * 86400
        }.sorted { $0.date > $1.date }
    }

    mutating func dismissDuplicateTransactionNotice(id: String, originalNoticeID: String) throws {
        guard let i = tngNotices.firstIndex(where: { $0.id == id }), tngNotices[i].status == "pending",
              tngNotices[i].expenseID == nil,
              duplicateNoticeCandidates(tngNotices[i]).contains(where: { $0.id == originalNoticeID }) else { throw LedgerError.invalid("Transaction changed; review again") }
        var copy = self
        copy.tngNotices[i].status = "ignored"; copy.tngNotices[i].resolution = "duplicate"
        copy.tngNotices[i].relatedRecordID = originalNoticeID
        self = try copy.validated()
    }

    /// A same-amount posting within three days may be an existing notification,
    /// manual entry, refund or transfer. Ambiguity must never auto-create money.
    func statementMayExist(_ row: StatementRow, accountID: String) -> Bool {
        func near(_ date: Date) -> Bool { abs(RHBStatement.calendar.startOfDay(for: date).timeIntervalSince(row.date)) <= 3 * 86400 }
        func account(_ id: String?) -> Bool { id == nil || id == accountID }
        if tngNotices.contains(where: {
            account($0.bankAccountID) && $0.cents == row.cents && near($0.date) &&
            ($0.status != "ignored" || ["duplicate", "ownTransfer"].contains($0.resolution ?? "")) &&
            ($0.kind == "unknown" || ($0.kind == "incoming") == (row.credit > 0))
        }) { return true }
        if row.debit > 0 {
            return expenses.contains { $0.paidByFriend == nil && account($0.bankAccountID) && $0.cents == row.cents && near($0.date) } ||
                bankTransfers.contains { $0.fromAccountID == accountID && $0.cents == row.cents && near($0.date) }
        }
        return incomes.contains { account($0.bankAccountID) && $0.cents == row.cents && near($0.date) } ||
            bankTransfers.contains { $0.toAccountID == accountID && $0.cents == row.cents && near($0.date) } ||
            expenses.contains { entry in (entry.refunds ?? []).contains { refund in
                refund.receivedByMe != false && (entry.paidByFriend == nil || refund.receivedByMe == true) && account(entry.refundAccountID(refund)) && refund.cents == row.cents && near(refund.date)
            } }
    }
    func statementBalance(_ account: BankAccount, before cutoff: Date) -> Int? {
        guard account.openingDate <= cutoff else { return nil }
        var copy = self
        copy.bankTransfers.removeAll { $0.date >= cutoff }; copy.incomes.removeAll { $0.date >= cutoff }
        copy.tngNotices.removeAll { $0.date >= cutoff }
        copy.expenses = expenses.map { entry in
            var e = entry; e.refunds = (e.refunds ?? []).filter { $0.date < cutoff }
            if e.date >= cutoff { e.date = account.openingDate.addingTimeInterval(-1) }
            return e
        }
        return copy.bankBalance(account)
    }
    mutating func importStatement(_ statement: RHBStatement, account: BankAccount, categories: [String: String], now: Date = Date()) throws -> StatementImportResult {
        try statement.validate()
        guard bankAccounts.contains(account), account.institution != "TNG Card",
              financialProvider(account.institution ?? account.automaticSource ?? "") == statement.provider,
              account.automaticSuffix == nil || account.automaticSuffix == statement.suffix else { throw RHBStatement.failure() }
        var copy = self, result = StatementImportResult(batch: UUID().uuidString)
        let count = statement.rows.filter { row in row.date >= account.openingDate && !seenEvents.contains(row.id) && !tngNotices.contains(where: { $0.id == row.id }) }.count
        for row in statement.rows {
            // Day-only statement dates cannot safely be placed after a midday
            // opening balance. Earlier rows are already covered by that balance.
            if row.date < account.openingDate || seenEvents.contains(row.id) || tngNotices.contains(where: { $0.id == row.id }) {
                if row.date >= account.openingDate {
                    if tngNotices.contains(where: { $0.id == row.id && $0.status == "pending" }) { result.existingPending += 1 }
                    else { result.matched += 1 }
                }
                result.skipped += 1; continue
            }
            let possible = statementMayExist(row, accountID: account.id) || statement.rows.contains {
                $0.id != row.id && $0.date == row.date && $0.cents == row.cents && ($0.debit > 0) == (row.debit > 0)
            }
            var notice = TNGNotice(bankAccountID: account.id, id: row.id, body: row.description + "\n" + row.detail + (row.debit > 0 ? "\nDebit: " : "\nCredit: ") + money(row.cents) + "\nStatement balance: " + money(row.balance), title: "RHB statement", date: row.date, usesReceivedDate: false,
                                   kind: row.credit > 0 ? "incoming" : "unknown", status: "pending", cents: row.cents, party: row.description)
            notice.title = statement.provider + " statement"
            notice.sourceBank = statement.provider; notice.accountSuffix = statement.suffix; notice.bankReference = row.id
            notice.balanceHeldForReview = true; notice.possibleDuplicate = possible
            if possible { result.possibleDuplicates += 1 }
            notice.reviewReason = possible ? tr("可能已有相同交易，请核对后处理。", "A matching transaction may already exist. Review first.", "Transaksi sepadan mungkin sudah wujud. Semak dahulu.") : tr("月结单用途待确认。", "Statement purpose needs review.", "Tujuan penyata perlu disemak.")
            var expense: Expense?
            if !possible && !statement.reviewOnly && row.isExpense {
                let suggested = categories[row.analysisText] ?? "其他"
                let category = categoryNames.contains(suggested) ? suggested : "其他"
                expense = Expense(bankAccountID: account.id, id: row.id + ":expense", merchant: statement.provider + " · " + row.description, cents: row.cents, date: row.date, category: category, source: statement.provider, transactionReference: row.id, timeSource: "supplied")
                notice.kind = "payment"; notice.status = "recorded"; notice.expenseID = expense?.id
                result.added += 1
            } else if !possible && !statement.reviewOnly && row.isInterest {
                notice.status = "income"; notice.incomeKind = IncomeKind.interest.rawValue
                result.added += 1
            } else { result.pending += 1 }
            let stamp = StatementImportStamp(batch: result.batch, count: count, created: now, noticeHash: try StatementImportStamp.digest(notice), expenseHash: try expense.map { try StatementImportStamp.digest($0) })
            notice.statementImport = stamp
            if let expense { copy.expenses.append(expense) }
            copy.tngNotices.append(notice); copy.seenEvents.insert(row.id)
        }
        self = try copy.validated(); return result
    }
    mutating func undoStatementImport(batch: String) throws {
        let notices = tngNotices.filter { StatementImportStamp.read($0)?.batch == batch }
        guard !notices.isEmpty else { throw RHBStatement.failure() }
        // Deleting or editing an imported record is a change to undo first, not a problem with the statement file.
        let changed = reviewError("本次导入的记录已被修改或用于预算／转账，请先撤销相关处理。", "Imported records were edited or used in budgets/transfers. Undo those changes first.", "Rekod import telah diubah atau digunakan dalam bajet/pindahan. Batalkan perubahan itu dahulu.")
        var copy = self
        for notice in notices {
            guard let stamp = StatementImportStamp.read(notice), stamp.count == notices.count else { throw changed }
            var original = notice; original.statementImport = nil
            guard try StatementImportStamp.digest(original) == stamp.noticeHash,
                  !budgetAllocations.contains(where: { $0.source == IncomeSourceKey.notice(notice.id) }),
                  !tngNotices.contains(where: { $0.id != notice.id && ($0.relatedRecordID == notice.id || (notice.expenseID != nil && $0.relatedRecordID == notice.expenseID)) }),
                  !bankTransfers.contains(where: { $0.noticeIDs?.contains(notice.id) == true }) else {
                throw changed
            }
            if let id = notice.expenseID {
                guard let entry = copy.expenses.first(where: { $0.id == id }), try StatementImportStamp.digest(entry) == stamp.expenseHash else { throw changed }
                try copy.deleteExpense(entry)
            }
            copy.tngNotices.removeAll { $0.id == notice.id }; copy.seenEvents.remove(notice.id)
        }
        self = try copy.validated()
    }
}
