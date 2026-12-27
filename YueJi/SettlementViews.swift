import SwiftUI

private func receiptPurposeLabel(_ purpose: String) -> String {
    switch purpose {
    case "repayment": return tr("对方还款", "Repayment", "Bayaran hutang")
    case "reimbursement": return tr("报销到账", "Reimbursement", "Tuntutan")
    case "income": return tr("其他收入", "Other income", "Pendapatan lain")
    default: return tr("多收款 · 待退或抵扣", "Credit · return or apply later", "Lebihan · pulang atau guna kemudian")
    }
}

private struct ReceiptPartDraft: Identifiable {
    var id = UUID().uuidString
    var purpose = "repayment"
    var amount = ""
    var person = ""
    var expenseID = ""
    func part() throws -> ReceiptPart {
        ReceiptPart(id: id, purpose: purpose, cents: try toCents(amount), person: person.trimmingCharacters(in: .whitespacesAndNewlines),
                    expenseID: ["repayment", "reimbursement"].contains(purpose) ? expenseID : nil)
    }
}

struct ReceiptAllocationView: View {
    @EnvironmentObject private var model: LedgerModel
    let noticeID: String
    @State private var drafts = [ReceiptPartDraft()]
    @State private var date = Date()
    @State private var distinct = false
    @State private var initialized = false
    @State private var confirming = false
    private var notice: TNGNotice? { model.notice(id: noticeID) }
    private var workKey: String { "notice-" + noticeID }
    private var total: Int { drafts.reduce(0) { $0 + ((try? toCents($1.amount)) ?? 0) } }
    var body: some View {
        Form {
            if let notice {
                NoticeHeadline(notice: notice)
                if notice.bankAccountID == nil {
                    Section {
                        Text(tr("请先返回选择到账账户。", "Go back and choose the receiving account first.", "Kembali dan pilih akaun penerimaan dahulu.")).foregroundStyle(IslandPalette.pumpkin)
                    }
                }
                if let parts = notice.receiptParts {
                    ForEach(parts) { part in
                        Section(receiptPurposeLabel(part.purpose)) {
                            LabeledContent(part.person.isEmpty ? receiptPurposeLabel(part.purpose) : part.person, value: money(part.cents))
                            if let expenseID = part.expenseID, let entry = model.expense(id: expenseID) {
                                NavigationLink { ExpenseDetailView(id: expenseID, embeddedInNavigation: true) } label: { ExpenseRow(entry: entry) }
                            }
                            if part.purpose == "credit" {
                                LabeledContent(tr("可退或抵扣余额", "Available credit", "Baki tersedia"), value: money(notice.creditRemaining(part)))
                                if notice.creditRemaining(part) > 0 {
                                    NavigationLink { ReceiptCreditUseView(receiptID: notice.id, partID: part.id) } label: {
                                        IslandRowLabel(title: tr("使用 / 退回余额", "Apply / return credit", "Guna / pulangkan baki"), symbol: "arrow.uturn.backward", color: IslandPalette.lagoon)
                                    }
                                }
                            }
                        }
                    }
                    if !(notice.creditUses ?? []).isEmpty {
                        Section(tr("余额使用记录", "Credit history", "Sejarah baki")) {
                            ForEach(notice.creditUses ?? []) { use in
                                VStack(alignment: .leading, spacing: 6) {
                                    LabeledContent(use.returnNoticeID == nil ? tr("抵扣账款", "Applied to debt", "Ditolak daripada hutang") : tr("已退回", "Returned", "Dipulangkan"), value: money(use.cents))
                                    Text(dateLabel(use.date)).font(.caption).foregroundStyle(.secondary)
                                    Button(tr("撤销这次处理", "Undo this action", "Batalkan tindakan ini"), role: .destructive) {
                                        model.perform(key: workKey, action: { try $0.undoReceiptCreditUse(receiptID: noticeID, useID: use.id) })
                                    }
                                }
                            }
                        }
                    }
                } else if notice.status == "pending" {
                    ForEach(drafts) { draft in
                        ReceiptPartFields(draft: rowBinding(draft, in: $drafts), date: date)
                    }.onDelete { drafts.remove(atOffsets: $0) }
                    if drafts.count < 20 {
                        Section {
                            ActionRow(title: tr("添加用途", "Add purpose", "Tambah tujuan"), symbol: "plus", color: IslandPalette.leaf) { drafts.append(ReceiptPartDraft()) }
                        }
                    }
                    Section {
                        LabeledContent(tr("已分配", "Allocated", "Diagihkan"), value: money(total))
                        LabeledContent(tr("尚未分配", "Unallocated", "Belum diagih"), value: money((notice.cents ?? 0) - total))
                        DatePicker(tr("到账日期", "Received", "Diterima"), selection: $date, in: ...Date())
                        if notice.possibleDuplicate {
                            Toggle(tr("已核对，确实是另一笔收款", "Checked: this is a separate receipt", "Disemak: penerimaan berasingan"), isOn: $distinct)
                        }
                    }
                    Section {
                        Button(tr("核对并确认", "Review and confirm", "Semak dan sahkan")) { confirming = true }
                            .buttonStyle(LedgerPrimaryActionStyle())
                            .disabled(notice.bankAccountID == nil || drafts.isEmpty || total != notice.cents || model.isWorking(workKey) || (notice.possibleDuplicate && !distinct))
                            .pageRow(top: 3, bottom: 3)
                            .confirmationDialog(tr("按以上用途分配这笔收款？", "Allocate this receipt as shown?", "Agih penerimaan seperti ditunjukkan?"), isPresented: $confirming, titleVisibility: .visible) {
                                Button(tr("确认分配", "Confirm allocations", "Sahkan agihan")) {
                                    let drafts = drafts, date = date, distinct = distinct
                                    model.perform(key: workKey, action: { ledger in
                                        try ledger.allocateReceipt(id: noticeID, parts: drafts.map { try $0.part() }, date: date, distinct: distinct)
                                    })
                                }
                            }
                    } footer: {
                        FootNote(tr("账户只入账一次。多收款不会计作收入，可稍后退回或抵扣。", "Credited once. Excess is not income; return it or apply it later.", "Dikreditkan sekali. Lebihan bukan pendapatan; pulangkan atau guna kemudian."))
                    }
                }
            }
        }.yuejiListSurface().numberPadBar()
            .navigationTitle(tr("收款分配", "Allocate receipt", "Agih penerimaan")).navigationBarTitleDisplayMode(.inline)
            .onAppear { if !initialized, let notice { initialized = true; date = notice.date; drafts[0].amount = String(format: "%.2f", Double(notice.cents ?? 0) / 100) } }
    }
}

private struct ReceiptPartFields: View {
    @EnvironmentObject private var model: LedgerModel
    @Binding var draft: ReceiptPartDraft
    let date: Date
    var body: some View {
        Section {
            Picker(tr("用途", "Purpose", "Tujuan"), selection: $draft.purpose) {
                ForEach(["repayment", "reimbursement", "income", "credit"], id: \.self) { Text(receiptPurposeLabel($0)).tag($0) }
            }
            NamedField(name: tr("金额", "Amount", "Amaun"), unit: "RM") {
                TextField("0.00", text: $draft.amount).keyboardType(.decimalPad).monospacedDigit()
            }
            if ["repayment", "credit"].contains(draft.purpose) {
                if !model.friends.isEmpty {
                    FriendFaces(title: tr("谁给的？", "Who is it from?", "Daripada siapa?"), faces: model.friends.map { FriendFaces.Face(id: $0.id, name: $0.name) },
                                chosen: friendKey(draft.person)) { draft.person = $0.name; draft.expenseID = "" }
                }
                NamedField(name: tr("对象", "Person", "Individu")) {
                    TextField(tr("对象姓名", "Person's name", "Nama individu"), text: $draft.person)
                }
            }
            if draft.purpose == "repayment" {
                Picker(tr("关联账目", "Linked entry", "Rekod berkaitan"), selection: $draft.expenseID) {
                    Text(tr("请选择", "Select", "Pilih")).tag("")
                    ForEach(model.ledger.incomingRepaymentItems(friend: draft.person, date: date, includeRefunded: true)) { item in
                        Text(item.expense.displayName + " · " + money(model.ledger.incomingRepaymentCapacity(item))).tag(item.expense.id)
                    }
                }
            } else if draft.purpose == "reimbursement" {
                Picker(tr("报销账目", "Claim", "Tuntutan"), selection: $draft.expenseID) {
                    Text(tr("请选择", "Select", "Pilih")).tag("")
                    ForEach(model.ledger.openReimbursements()) { entry in
                        Text(entry.displayName + " · " + money(entry.reimbursement?.outstanding ?? 0)).tag(entry.id)
                    }
                }
            }
        }.onChange(of: draft.purpose) { _, _ in draft.expenseID = "" }
    }
}

private struct ReceiptCreditUseView: View {
    @EnvironmentObject private var model: LedgerModel
    @Environment(\.dismiss) private var dismiss
    let receiptID: String
    let partID: String
    @State private var mode = "apply"
    @State private var amount = ""
    @State private var date = Date()
    @State private var expenseID = ""
    @State private var paymentID = ""
    @State private var accountID: String?
    @State private var initialized = false
    private var notice: TNGNotice? { model.notice(id: receiptID) }
    private var part: ReceiptPart? { notice?.receiptParts?.first { $0.id == partID } }
    private var workKey: String { "notice-" + receiptID }
    var body: some View {
        Form {
            if let notice, let part {
                Section {
                    LabeledContent(part.person, value: money(notice.creditRemaining(part)))
                    Picker(tr("处理方式", "Action", "Tindakan"), selection: $mode) {
                        Text(tr("抵扣账款", "Apply to debt", "Tolak hutang")).tag("apply")
                        Text(tr("退回余额", "Return credit", "Pulangkan baki")).tag("return")
                    }
                    if mode == "apply" {
                        Picker(tr("关联账目", "Linked entry", "Rekod berkaitan"), selection: $expenseID) {
                            Text(tr("请选择", "Select", "Pilih")).tag("")
                            ForEach(model.ledger.incomingRepaymentItems(friend: part.person, date: date, includeRefunded: false).filter { $0.balance > 0 }) { item in
                                Text(item.expense.displayName + " · " + money(item.balance)).tag(item.expense.id)
                            }
                        }
                    } else {
                        Picker(tr("实际转出", "Outgoing payment", "Bayaran keluar"), selection: $paymentID) {
                            Text(tr("手动记录", "Record manually", "Rekod manual")).tag("")
                            ForEach(model.ledger.tngNotices.filter { ["payment", "transfer"].contains($0.kind) && ["pending", "transfer"].contains($0.status) && $0.expenseID == nil && $0.resolution == nil && $0.settlementID == nil }) { payment in
                                Text((payment.party ?? payment.provider) + " · " + money(payment.cents ?? 0) + " · " + dateLabel(payment.date)).tag(payment.id)
                            }
                        }
                        if paymentID.isEmpty { BankAccountPicker(selection: $accountID, side: .from) }
                    }
                    NamedField(name: tr("金额", "Amount", "Amaun"), unit: "RM") {
                        TextField("0.00", text: $amount).keyboardType(.decimalPad).monospacedDigit().disabled(mode == "return" && !paymentID.isEmpty)
                    }
                    DatePicker(tr("日期", "Date", "Tarikh"), selection: $date, in: notice.date...max(notice.date, Date()))
                        .disabled(mode == "return" && !paymentID.isEmpty)
                }
                Section {
                    Button(tr("确认处理", "Confirm", "Sahkan")) {
                        let mode = mode, amount = amount, date = date, expenseID = expenseID, paymentID = paymentID, accountID = accountID
                        model.perform(key: workKey, action: { ledger in
                            if mode == "apply" {
                                try ledger.useReceiptCredit(receiptID: receiptID, partID: partID, cents: toCents(amount), date: date, expenseID: expenseID)
                            } else if !paymentID.isEmpty {
                                try ledger.useReceiptCredit(receiptID: receiptID, partID: partID, cents: toCents(amount), date: date, returnNoticeID: paymentID)
                            } else {
                                try ledger.returnReceiptCreditManually(receiptID: receiptID, partID: partID, cents: toCents(amount), date: date, accountID: accountID ?? "")
                            }
                        }, completion: { _ in dismiss() })
                    }.buttonStyle(LedgerPrimaryActionStyle()).disabled(model.isWorking(workKey)).pageRow(top: 3, bottom: 3)
                }
            }
        }.yuejiListSurface().numberPadBar().navigationTitle(tr("使用余额", "Use credit", "Guna baki"))
            .onChange(of: paymentID) { _, id in
                if let payment = model.notice(id: id) { amount = String(format: "%.2f", Double(payment.cents ?? 0) / 100); date = payment.date }
            }
            .onAppear { if !initialized, let notice, let part { initialized = true; amount = String(format: "%.2f", Double(notice.creditRemaining(part)) / 100) } }
    }
}

struct ReceiptCreditList: View {
    @EnvironmentObject private var model: LedgerModel
    var body: some View {
        let open: [TNGNotice] = model.ledger.tngNotices.filter { notice in (notice.receiptParts ?? []).contains { $0.purpose == "credit" && notice.creditRemaining($0) > 0 } }
        List {
            if open.isEmpty {
                IslandEmptyState(title: tr("没有余额了", "No credit left", "Tiada baki lagi"),
                                 message: tr("多收的钱都已退回或抵扣。", "Whatever you received too much has been returned or applied.", "Semua lebihan yang diterima telah dipulangkan atau digunakan."), mood: .excited)
                    .listRowBackground(Color.clear)
            }
            ForEach(open) { notice in
                NavigationLink { ReceiptAllocationView(noticeID: notice.id) } label: {
                    let parts: [ReceiptPart] = (notice.receiptParts ?? []).filter { $0.purpose == "credit" && notice.creditRemaining($0) > 0 }
                    RecordRow(symbol: "arrow.uturn.backward", color: IslandPalette.lagoon, title: parts.map(\.person).joined(separator: ", ")) {
                        Text(money(parts.reduce(0) { $0 + notice.creditRemaining($1) }))
                    } details: {
                        Text(recordDay(notice.date)).font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
        }.yuejiListSurface().navigationTitle(tr("待退 / 可抵扣余额", "Credit to return or apply", "Baki untuk dipulang atau diguna"))
    }
}

enum EntryPurpose: String, CaseIterable {
    case expense, loan, repayment, income, allowance, ownTransfer, refund, reimbursement, settlement, friendRefund
    var label: String {
        switch self {
        case .expense: return tr("消费支出", "Expense", "Perbelanjaan")
        case .loan: return tr("借钱给人", "Lend money", "Pinjamkan wang")
        case .repayment: return tr("对方还款", "Repayment received", "Bayaran hutang diterima")
        case .income: return tr("收入", "Income", "Pendapatan")
        case .allowance: return IncomeKind.allowance.label
        case .ownTransfer: return tr("自己的账户转账 / 充值", "Own-account transfer / top-up", "Pindahan akaun sendiri / tambah nilai")
        case .refund: return tr("退款到账", "Refund received", "Bayaran balik diterima")
        case .reimbursement: return tr("报销到账", "Reimbursement received", "Tuntutan diterima")
        case .settlement: return tr("还款 / 净结算", "Repayment / net settlement", "Bayaran balik / penyelesaian bersih")
        case .friendRefund: return tr("退钱给对方", "Return money", "Pulangkan wang")
        }
    }
    static let receiptTypes: Set<String> = ["receipt", "repayment", "income", "allowance", "refund", "reimbursement"]
}

/// The kind of entry and, in the forms that have one, its amount: the top of the page, outside the cards.
struct ManualEntryTypeSection<Amount: View>: View {
    @Environment(\.locale) private var uiLocale
    @Binding var selection: String
    var showsType = true
    /// What the moon beside the amount should know.
    var company = AmountCompany()
    @ViewBuilder let amount: () -> Amount
    init(selection: Binding<String>, showsType: Bool = true, company: AmountCompany = AmountCompany(), @ViewBuilder amount: @escaping () -> Amount) {
        _selection = selection
        self.showsType = showsType
        self.company = company
        self.amount = amount
    }
    var body: some View {
        let _ = uiLocale.identifier
        Section {
            if Amount.self == EmptyView.self {
                if showsType { EntryKindButton(selection: $selection).pageRow(top: 3, bottom: 0) }
            } else {
                // One row, so that the moon has the height of both.
                VStack(alignment: .leading, spacing: 0) {
                    if showsType { EntryKindButton(selection: $selection) }
                    amount()
                }
                .amountMoon(company)
                .pageRow(top: showsType ? 3 : 0, bottom: 12)
            }
        }
        .listSectionSpacing(spacing)
    }
    /// The amount belongs to the first card; without one, what follows starts with a heading and needs its room.
    private var spacing: ListSectionSpacing { Amount.self == EmptyView.self ? .default : .custom(8) }
}
extension ManualEntryTypeSection where Amount == EmptyView {
    init(selection: Binding<String>) { self.init(selection: selection, showsType: true) { EmptyView() } }
}

struct ManualReceiptEntryView: View {
    @EnvironmentObject private var model: LedgerModel
    @Environment(\.dismiss) private var dismiss
    @Binding var entryType: String
    let initialDate: Date
    @State private var sender = ""
    @State private var amount = ""
    @State private var date = Date()
    @State private var accountID: String?
    @State private var draftID = UUID().uuidString
    @State private var savedID: String?
    @State private var initialized = false
    /// The amount a chosen friend owes, while nobody has changed it.
    @State private var filledAmount = ""
    @State private var incomeKind: IncomeKind = .salary
    @State private var error: String?
    /// What a friend's repayment pays back, shown before it is saved; empty while something is left to ask.
    @State private var payback: [IncomingRepaymentLine] = []
    @FocusState private var typing: Bool
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    /// Income, a living allowance and a repayment with clear debts have nothing left to ask after this page, so they
    /// are saved from here. The rest goes on to the page that links the money to what it was for.
    private var savesHere: Bool {
        if entryType == "income" || entryType == "allowance" { return true }
        return entryType == "repayment" && (missing != nil || !payback.isEmpty)
    }
    private var receivedCents: Int { (try? toCents(amount)) ?? 0 }
    private struct PaybackQuestion: Equatable { let type: String; let sender: String; let cents: Int; let date: Date; let revision: Int }
    private var paybackQuestion: PaybackQuestion {
        PaybackQuestion(type: entryType, sender: friendKey(sender), cents: receivedCents, date: date, revision: model.ledgerRevision)
    }
    private func findPayback() {
        let lines: [IncomingRepaymentLine] = entryType == "repayment" ? model.ledger.clearRepayment(friend: sender, cents: receivedCents, date: date) : []
        guard lines != payback else { return }
        withAnimation(reduceMotion ? nil : YueJiMotion.rows) { payback = lines }
    }
    /// The friend owes more than this, for other things too, so it may have been for one of those.
    private var otherDebts: Bool {
        guard !payback.isEmpty, let friend = model.friends.first(where: { $0.id == friendKey(sender) }), friend.owed > receivedCents else { return false }
        return model.ledger.incomingRepaymentItems(friend: friend.id, date: date).count > 1
    }
    private var workKey: String { "manual-receipt-" + draftID }
    private var senderPrompt: String {
        switch entryType {
        case "income": return tr("雇主、客户或说明", "Employer, client or description", "Majikan, pelanggan atau penerangan")
        case "allowance": return tr("谁给的？例如妈妈", "Who gave it? e.g. Mum", "Siapa yang memberi? cth. Ibu")
        default: return tr("转账人", "Sender", "Pengirim")
        }
    }
    /// Friends who owe something, for money that may be a repayment.
    private var payers: [FriendFaces.Face] {
        guard entryType == "repayment" || entryType == "receipt" else { return [] }
        return model.friends.filter { $0.owed > 0 }.map { FriendFaces.Face(id: $0.id, name: $0.name, note: money($0.owed)) }
    }
    /// What Next still waits for, said under the form instead of leaving a grey button to guess at.
    private var missing: String? {
        if (try? toCents(amount)) == nil { return tr("先填金额。", "Enter the amount first.", "Isi amaun dahulu.") }
        if sender.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return tr("还差这笔钱是谁给的。", "Now say who it came from.", "Sekarang nyatakan daripada siapa.") }
        if accountID == nil { return tr("还差钱进了哪个账户。", "Now choose the account it went into.", "Sekarang pilih akaun yang menerimanya.") }
        return nil
    }
    private var hint: String {
        if let missing { return missing }
        if savesHere { return tr("都填好了，点 ✓ 保存。", "All set. Tap ✓ to save.", "Semua siap. Ketik ✓ untuk simpan.") }
        return tr("下一步核对用途及关联账目。", "Next, review the purpose and linked entries.", "Seterusnya semak tujuan dan rekod berkaitan.")
    }
    /// The amount, once this page can save it.
    private var readyCents: Int? { savesHere && missing == nil && !model.isWorking(workKey) ? receivedCents : nil }
    private func save() {
        if entryType == "repayment" { saveRepayment() } else { saveIncome() }
    }
    private func fill(from entry: IncomeEntry) {
        sender = entry.source
        incomeKind = entry.kind
        if accountID == nil, let last = entry.bankAccountID, model.ledger.bankAccounts.contains(where: { $0.id == last }) { accountID = last }
    }
    /// Records the money and what it was in one write. Money that looks recorded already goes to the page that shows both.
    private func saveIncome() {
        guard missing == nil, let accountID else { return }
        let id: String = draftID, sender: String = sender, amount: String = amount, date: Date = date
        let kind: IncomeKind = entryType == "allowance" ? .allowance : incomeKind
        let percent: Int? = IncomeBudgetSettings.autoPercent
        model.perform(key: workKey, action: { (ledger: inout Ledger) throws -> (doubtful: Bool, outcome: IncomeBudgetOutcome?) in
            let noticeID: String = try ledger.addManualReceipt(id: id, sender: sender, cents: toCents(amount), date: date, accountID: accountID)
            if ledger.tngNotices.contains(where: { $0.id == noticeID && $0.possibleDuplicate }) { return (true, nil) }
            try ledger.resolveTNGIncoming(id: noticeID, purpose: "income", date: date, incomeKind: kind)
            return (false, try ledger.settleNewIncome(source: IncomeSourceKey.notice(noticeID), autoPercent: percent))
        }, completion: { result in
            if result.doubtful { savedID = id; return }
            if let outcome = result.outcome { model.presentIncomeOutcome(outcome) } else { model.showSaved() }
            dismiss()
        }, failure: { error = $0.localizedDescription })
    }
    /// The money and what it pays back, in one write.
    private func saveRepayment() {
        guard missing == nil, !payback.isEmpty, let accountID else { return }
        let id: String = draftID, sender: String = sender, cents: Int = receivedCents, date: Date = date
        let lines: [IncomingRepaymentLine] = payback
        let friend: String = friendKey(sender)
        model.perform(key: workKey, action: { (ledger: inout Ledger) throws -> Bool in
            let noticeID: String = try ledger.addManualReceipt(id: id, sender: sender, cents: cents, date: date, accountID: accountID)
            if ledger.tngNotices.contains(where: { $0.id == noticeID && $0.possibleDuplicate }) { return true }
            guard ledger.clearRepayment(friend: friend, cents: cents, date: date) == lines else {
                throw reviewError("欠款已改变，请重新核对。", "The debts changed. Check them again.", "Hutang berubah. Semak semula.")
            }
            try ledger.resolveTNGIncoming(id: noticeID, purpose: "repayment", friend: friend, date: date, selectedExpenseIDs: Set(lines.map { $0.expense.id }))
            return false
        }, completion: { doubtful in
            if doubtful { savedID = id; return }
            let balance: FriendBalance? = model.friends.first { $0.id == friend }
            model.showSaved(message: SavedWords.amount(cents, hidden: SavedWords.hidden), detail: SavedWords.friend(balance, name: sender), moment: .received)
            dismiss()
        }, failure: { error = $0.localizedDescription })
    }
    /// Keeps the money and goes on to the page that links it.
    private func goOn() {
        guard let accountID else { return }
        let draftID = draftID, sender = sender, amount = amount, date = date
        model.perform(key: workKey, action: { ledger in
            try ledger.addManualReceipt(id: draftID, sender: sender, cents: toCents(amount), date: date, accountID: accountID)
        }, completion: { savedID = $0 })
    }
    private var paybackSection: some View {
        Section(tr("还的是", "This pays back", "Ini membayar balik")) {
            ForEach(payback) { line in PaybackRow(line: line) }
            if otherDebts {
                ActionRow(title: tr("换成别的账目", "Choose other entries", "Pilih rekod lain"), symbol: "list.bullet.rectangle.fill", color: IslandPalette.lavender) { goOn() }
                    .disabled(missing != nil || model.isWorking(workKey))
                    .accessibilityIdentifier("receipt.others")
            }
        }
    }
    private func choose(_ face: FriendFaces.Face) {
        sender = face.name
        guard amount.isEmpty || amount == filledAmount else { return }
        // Owing each other, a friend may well have paid the difference: then the amount stays to be typed.
        let friend: FriendBalance? = model.friends.first { $0.id == face.id }
        filledAmount = friend.map { $0.payable == 0 ? Currency.input($0.owed, "MYR") : "" } ?? ""
        amount = filledAmount
    }
    var body: some View {
        if let savedID {
            if entryType == "refund" { FinancialNoticeReviewView(id: savedID, initialPurpose: "refund") }
            else { TNGIncomingView(id: savedID, initialPurpose: entryType == "receipt" ? "" : entryType) }
        }
        else {
            Form {
                ManualEntryTypeSection(selection: $entryType, company: AmountCompany(picked: incomeKind.rawValue, saving: model.isWorking(workKey))) {
                    EntryAmountRow(amount: amount, currency: "MYR", tint: IncomeStyle.tint) {
                        TextField("0.00", text: $amount).keyboardType(.decimalPad).focused($typing)
                            .accessibilityLabel(tr("金额", "Amount", "Amaun")).accessibilityIdentifier("receipt.amount")
                    }
                }
                if entryType == "income" { Section { IncomeKindGrid(selection: $incomeKind).padding(.vertical, 4) } }
                Section {
                    let faces: [FriendFaces.Face] = payers
                    if !faces.isEmpty {
                        FriendFaces(title: tr("谁付给你？", "Who paid you?", "Siapa yang membayar anda?"), faces: faces, chosen: friendKey(sender)) { choose($0) }
                    }
                    TextField(senderPrompt, text: $sender).accessibilityIdentifier("receipt.sender")
                    if entryType == "income", sender.isEmpty {
                        let known: [IncomeEntry] = IncomeSuggestions.recent(model.ledger)
                        if !known.isEmpty { IncomeSourceChips(entries: known) { fill(from: $0) } }
                    }
                    BankAccountPicker(selection: $accountID, side: .into)
                    DatePicker(tr("到账日期", "Received", "Diterima"), selection: $date, in: ...Date())
                } footer: {
                    Text(hint)
                }
                if !payback.isEmpty { paybackSection }
                if !savesHere { Section { Button(tr("下一步：确认用途", "Next: confirm purpose", "Seterusnya: sahkan tujuan")) { goOn() }
                    .buttonStyle(LedgerPrimaryActionStyle())
                    .disabled(missing != nil || model.isWorking(workKey))
                    .accessibilityIdentifier("receipt.next")
                    .pageRow(top: 3, bottom: 3)
                } }
            }.yuejiListSurface().entryFormSpacing().navigationTitle(EntryKindButton.pageTitle).navigationBarTitleDisplayMode(.inline)
                .carriesAmount($amount)
                // Who paid back comes before how much: a friend's face brings the amount along.
                .startsTyping($typing, form: entryType) { amount.isEmpty && (entryType != "repayment" || payers.isEmpty) }
                .numberPadBar(saves: readyCents, action: save)
                .onAppear {
                    guard !initialized else { return }
                    initialized = true
                    date = min(initialDate, Date())
                    // With one account there is nothing to choose.
                    if model.ledger.bankAccounts.count == 1 { accountID = model.ledger.bankAccounts.first?.id }
                }
                .onChange(of: paybackQuestion, initial: true) { _, _ in findPayback() }
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button(tr("取消", "Cancel", "Batal"), systemImage: "xmark") { dismiss() } }
                    if savesHere {
                        ToolbarItem(placement: .confirmationAction) {
                            Button { save() } label: { EditorSaveLabel(saving: model.isWorking(workKey)) }
                                .yuejiPrimaryButton().disabled(missing != nil || model.isWorking(workKey))
                                .accessibilityIdentifier("receipt.save")
                        }
                    }
                }
                .alert(tr("无法保存", "Unable to save", "Tidak dapat menyimpan"), isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) { Button("OK") {} } message: { Text(error ?? "") }
        }
    }
}

/// One debt a repayment pays back: how much of it, and whether anything stays open.
private struct PaybackRow: View {
    @EnvironmentObject private var model: LedgerModel
    let line: IncomingRepaymentLine
    private var state: String {
        let left: Int = line.before - line.applied
        if left <= 0 { return tr("还清", "Paid in full", "Dibayar penuh") }
        let rest: String = money(left)
        return tr("还剩 \(rest)", LocalizedPhrase("\(rest) still open"), "Baki \(rest)")
    }
    var body: some View {
        let entry: Expense = line.expense
        RecordRow(symbol: model.ledger.categorySymbol(entry.category), color: model.ledger.categoryTint(entry.category), title: entry.displayName) {
            Text(money(line.applied))
        } details: {
            Text(recordDay(entry.date) + " · " + state).font(.footnote).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("repayment.payback")
    }
}

struct LendingEntryView: View {
    @EnvironmentObject private var model: LedgerModel
    @Environment(\.dismiss) private var dismiss
    @Binding var entryType: String
    var initialDate: Date = Date()
    var original: Expense? = nil
    var seed: Expense? = nil
    var notice: TNGNotice? = nil
    var showsTypePicker = true
    var onSaved: (() -> Void)? = nil
    @State private var borrower = ""
    @State private var amount = ""
    @State private var date = Date()
    @State private var accountID: String?
    @State private var distinct = false
    @State private var initialized = false
    @State private var error: String?
    @FocusState private var typing: Bool
    private var workKey: String { notice.map { "notice-" + $0.id } ?? original.map { "loan-" + $0.id } ?? "new-loan" }
    /// The amount, once nothing is missing.
    private var readyCents: Int? {
        guard !borrower.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !model.isWorking(workKey),
              distinct || notice?.possibleDuplicate != true else { return nil }
        return try? toCents(amount)
    }
    var body: some View {
        Form {
            ManualEntryTypeSection(selection: $entryType, showsType: showsTypePicker, company: AmountCompany(saving: model.isWorking(workKey))) {
                EntryAmountRow(amount: amount, currency: "MYR") {
                    TextField("0.00", text: $amount).keyboardType(.decimalPad).focused($typing).accessibilityIdentifier("loan.amount")
                        .accessibilityLabel(tr("金额", "Amount", "Amaun"))
                }
            }
            Section {
                if !model.friends.isEmpty {
                    FriendFaces(title: tr("借给谁？", "Who borrows it?", "Siapa yang meminjam?"), faces: model.friends.map { FriendFaces.Face(id: $0.id, name: $0.name) },
                                chosen: friendKey(borrower)) { borrower = $0.name }
                }
                TextField(tr("借款人", "Borrower", "Peminjam"), text: $borrower)
                    .accessibilityIdentifier("loan.borrower")
                DatePicker(tr("日期", "Date", "Tarikh"), selection: $date, in: ...Date())
                BankAccountPicker(selection: $accountID, side: .from)
            } footer: {
                FootNote(tr("扣除付款账户余额，记为对方欠款，不计消费。", "Deducts from the payment account and tracks money owed to you, without counting as spending.", "Tolak daripada akaun bayaran dan rekod hutang kepada anda, bukan belanja."))
            }
            if notice?.possibleDuplicate == true {
                Toggle(tr("已核对，这是另一笔真实交易", "Checked: this is a separate real transaction", "Disemak: ini transaksi sebenar yang berasingan"), isOn: $distinct)
            }
        }.yuejiListSurface().entryFormSpacing().navigationTitle(showsTypePicker ? EntryKindButton.pageTitle : tr("借钱给人", "Lend money", "Pinjamkan wang"))
            .navigationBarTitleDisplayMode(.inline)
            .carriesAmount($amount, active: showsTypePicker)
            .startsTyping($typing) { showsTypePicker && amount.isEmpty }
            .numberPadBar(saves: readyCents, action: save)
            .disabled(model.isWorking(workKey))
            .onAppear {
                guard !initialized else { return }; initialized = true
                borrower = original?.shares.first?.name ?? seed?.shares.first?.name ?? notice?.party ?? ""
                if let cents = original?.cents ?? seed?.cents ?? notice?.cents { amount = Currency.input(cents, "MYR") }
                date = original?.date ?? seed?.date ?? notice?.date ?? initialDate
                accountID = original?.bankAccountID ?? seed?.bankAccountID ?? notice?.bankAccountID
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("取消", "Cancel", "Batal"), systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button { save() } label: { EditorSaveLabel(saving: model.isWorking(workKey)) }
                        .yuejiPrimaryButton()
                        .disabled(readyCents == nil)
                }
            }
            .alert(tr("无法保存", "Unable to save", "Tidak dapat menyimpan"), isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) { Button("OK") {} } message: { Text(error ?? "") }
    }
    private func save() {
        let borrower = borrower, amount = amount, date = date, accountID = accountID, distinct = distinct
        let original = original, notice = notice
        model.perform(key: workKey, action: { ledger in
            if let notice, ledger.tngNotices.first(where: { $0.id == notice.id }) != notice {
                throw LedgerError.invalid("Record changed. Reopen it.")
            }
            return try ledger.recordLoan(borrower: borrower, cents: toCents(amount), date: date, accountID: accountID,
                                         replacing: original, noticeID: notice?.id, distinctConfirmed: distinct)
        }, completion: { id in
            model.highlightSavedExpense(id); onSaved?(); dismiss()
            model.showSaved(detail: SavedWords.friend(model.friends.first { $0.id == friendKey(borrower) }, name: borrower), moment: .saved(cents: try? toCents(amount)))
        }, failure: { error = $0.localizedDescription })
    }
}

/// Settling from the + button: everyone with something open, one tap from their debts.
struct ManualSettlementEntryView: View {
    @Environment(\.locale) private var uiLocale
    @EnvironmentObject var model: LedgerModel
    @Environment(\.dismiss) private var dismiss
    @Binding var entryType: String
    let initialDate: Date
    @ViewBuilder private func people(_ friends: [FriendBalance], title: String, direction: AccountDirection) -> some View {
        if !friends.isEmpty {
            Section {
                ForEach(friends) { friend in
                    NavigationLink {
                        SettlementSelectionView(friend: friend.id, repaymentDirection: direction, initialDate: initialDate)
                    } label: { FriendBalanceRow(friend: friend) }
                    .accessibilityIdentifier("settle.person")
                }
            } header: { DashboardSectionHeader(title: title) }
        }
    }
    var body: some View {
        let _ = uiLocale.identifier
        let open: [FriendBalance] = model.friends.filter { $0.owed > 0 || $0.payable > 0 }
        Form {
            ManualEntryTypeSection(selection: $entryType)
            if open.isEmpty {
                IslandEmptyState(title: tr("都结清了", "All settled", "Semua selesai"),
                                 message: tr("没有未结的欠款。要分账，先记下那笔消费，再加朋友。", "Nobody has anything open. To share a cost, add the expense first, then your friends.", "Tiada hutang terbuka. Untuk berkongsi kos, tambah belanja dahulu, kemudian rakan anda."),
                                 mood: .excited)
                    .listRowBackground(Color.clear)
            } else {
                people(open.filter { $0.owed == 0 }, title: tr("你欠对方", "You owe", "Anda berhutang"), direction: .outgoing)
                // Both ways: what they owe and what the person owes are taken off each other.
                people(open.filter { $0.owed > 0 && $0.payable > 0 }, title: tr("互相欠款", "You owe each other", "Saling berhutang"), direction: .neutral)
                people(open.filter { $0.payable == 0 }, title: tr("对方欠你", "They owe you", "Mereka berhutang"), direction: .neutral)
                Section {} footer: {
                    FootNote(tr("还款只减少欠款，不算收入或消费。", "Paying back only reduces the debt. It is not income or spending.", "Bayaran balik hanya mengurangkan hutang. Ia bukan pendapatan atau belanja."))
                }
            }
        }.yuejiListSurface().entryFormSpacing().navigationTitle(EntryKindButton.pageTitle).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("取消", "Cancel", "Batal"), systemImage: "xmark") { dismiss() } } }
    }
}

struct SettlementPaymentRow: View {
    @Environment(\.locale) private var uiLocale
    let record: FriendSettlement
    /// In the Ledger the day is already above the row.
    var timeOnly = false
    /// What the settlement was, then when.
    private var facts: String {
        let kind: String = record.transfer == 0
            ? tr("债务抵扣 · 我的账户无收支", "Debt offset · no account movement", "Tolakan hutang · tiada aliran akaun")
            : tr("手动结算 · 不计消费或收入", "Manual settlement · no spending or income", "Penyelesaian manual · bukan belanja atau pendapatan")
        var parts: [String] = [kind]
        if !timeOnly { parts.append(recordDay(record.date)) }
        if let time = recordTime(record.date) { parts.append(time) }
        return parts.joined(separator: " · ")
    }
    var body: some View {
        let _ = uiLocale.identifier
        RecordRow(symbol: "person.2.fill", color: IslandPalette.lavender, title: record.paymentTitle + " · " + record.name) {
            TransactionAmount(cents: abs(record.transfer), direction: record.accountDirection)
        } details: {
            Text(facts).font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if let preview = RepaymentPurchasePreview.make(record.lines.filter { $0.applied != 0 }.map(\.expense)) {
                Text(tr("用于：", "For: ", "Untuk: ") + preview.label)
                    .font(.footnote).foregroundStyle(.secondary).lineLimit(3)
                    .accessibilityIdentifier("ledger.repayment.purchases")
            }
        }
    }
}

/// One settlement among others: what it was, its amount, when, and whether it still counts.
struct SettlementRecordRow: View {
    let record: FriendSettlement
    /// Where the page isn't about this friend already.
    var named = false
    var body: some View {
        RecordRow(symbol: record.active ? "checkmark" : "arrow.uturn.backward", color: record.active ? IslandPalette.mint : IslandPalette.pebble,
                  title: record.paymentTitle + (named ? " · " + record.name : "")) {
            TransactionAmount(cents: abs(record.transfer), direction: record.accountDirection)
        } details: {
            Text(recordDay(record.date) + (record.active ? "" : tr(" · 已撤销", " · Undone", " · Dibatalkan"))).font(.footnote).foregroundStyle(.secondary)
        }
    }
}

private func settledDebtLabel(_ cents: Int) -> String {
    if cents > 0 { return tr("已结清对方欠我的款项", "Settled debt owed to me", "Hutang kepada saya diselesaikan") }
    if cents < 0 { return tr("已结清我欠对方的款项", "Settled debt I owed", "Hutang saya diselesaikan") }
    return tr("本笔暂未结算", "No amount settled for this item", "Tiada amaun diselesaikan untuk rekod ini")
}

func settlementDirection(_ cents: Int, name: String) -> String {
    if cents > 0 { return tr("\(name) 付给我", LocalizedPhrase("\(name) pays me"), "\(name) membayar saya") }
    if cents < 0 { return tr("我付给 \(name)", LocalizedPhrase("I pay \(name)"), "Saya membayar \(name)") }
    return tr("抵扣，无需转账", "Offset · no transfer", "Tolakan · tiada pindahan")
}

/// A friend's page laid out like the contact details in the iOS 27 Builder kit's Messages:
/// avatar and name, where things stand, and the actions as round buttons beneath.
struct FriendDetailView: View {
    @Environment(\.locale) private var uiLocale
    @EnvironmentObject var model: LedgerModel
    @Namespace private var expenseTransition
    let key: String
    @State private var route: FriendRoute?
    @State private var reminder: FriendReminder?
    @State private var showingQR = false
    @State private var splitting = false
    @State private var followUp: Date?
    @State private var followUpFailed = false
    @State private var celebrate = 0
    /// False while the message at the top already says that everything is settled.
    @State private var saysSettled = true
    @State private var wasSettled: Bool?
    @State private var visible = false
    @State private var allSettled = false
    @ScaledMetric(relativeTo: .largeTitle) private var amountSize: CGFloat = 40
    private enum FriendRoute: Hashable { case settle, repayment, statement }
    private var isSettled: Bool {
        for friend in model.friends where friend.id == key { return friend.owed == 0 && friend.payable == 0 }
        return false
    }
    private var friendName: String {
        for friend in model.friends where friend.id == key { return friend.name }
        return key
    }
    private var settledMessage: String {
        let name: String = friendName
        return tr("和 \(name) 已经结清", LocalizedPhrase("All settled with \(name)"), "Selesai dengan \(name)")
    }
    /// Celebrates once when the balance reaches zero: right away if it happens here, or on coming back from settling.
    private func checkSettled() {
        let now: Bool = isSettled
        if let was = wasSettled, !was, now {
            saysSettled = model.savedNotice == nil
            celebrate += 1
        }
        wasSettled = now
    }
    private var items: [FriendDebtItem] { model.debts(friend: key).sorted { $0.expense.date > $1.expense.date } }
    /// Settled expenses shown before "Show all": the list is for what is still open.
    private static let settledShown = 3
    private func send(_ friend: FriendBalance) {
        reminder = FriendReminder(text: FriendTools.reminder(model.ledger, friend: key, name: friend.name, payTo: PaymentDetails.payTo))
    }
    private func debtLink(_ item: FriendDebtItem) -> some View {
        NavigationLink {
            ExpenseDetailView(id: item.expense.id, embeddedInNavigation: true).yuejiZoom(id: item.id, namespace: expenseTransition)
        } label: { FriendDebtRow(item: item) }
            .yuejiZoomSource(id: item.id, namespace: expenseTransition)
    }
    private var insight: FriendInsight {
        let tag: String = (model.isPreview ? "preview|" : "") + key
        return DerivedCache.shared.value("friend.insight|" + tag, revision: model.ledgerRevision) { FriendTools.insight(model.ledger, friend: key) }
    }
    private var overdueDays: Int? {
        let tag: String = (model.isPreview ? "preview|" : "") + AppLanguage.localeID
        let oldest: [String: Date] = DerivedCache.shared.value("friends.oldest|" + tag, revision: model.ledgerRevision) { FriendTools.oldestOwed(model.ledger) }
        guard let date = oldest[key] else { return nil }
        let days: Int = FriendTools.daysSince(date)
        return days >= FriendTools.overdueAfterDays ? days : nil
    }
    private func whoPays(_ insight: FriendInsight, name: String) -> String {
        let mine: Int = insight.youPaid
        let theirs: Int = insight.theyPaid
        let total: Int = mine + theirs
        if mine > theirs { return tr("通常是你（\(mine)/\(total) 次）", LocalizedPhrase("Usually you (\(mine) of \(total))"), "Biasanya anda (\(mine) daripada \(total))") }
        if theirs > mine { return tr("通常是 \(name)（\(theirs)/\(total) 次）", LocalizedPhrase("Usually \(name) (\(theirs) of \(total))"), "Biasanya \(name) (\(theirs) daripada \(total))") }
        return tr("差不多一样", "About even", "Lebih kurang sama")
    }
    /// What this friend owes once both sides are offset, for the QR screen.
    private var netOwed: Int? {
        for friend in model.friends where friend.id == key { return friend.owed - friend.payable }
        return nil
    }
    private func repayLabel(_ days: Int) -> String {
        if days == 0 { return tr("当天", "Same day", "Hari yang sama") }
        return tr("\(days) 天", LocalizedPhrase("\(days) days"), "\(days) hari")
    }
    private func scheduleFollowUp(name: String, amount: Int) {
        Task {
            let date: Date = FriendFollowUp.date()
            if await FriendFollowUp.schedule(key, name: name, amount: amount, at: date) { followUp = date } else { followUpFailed = true }
        }
    }
    var body: some View {
        let _ = uiLocale.identifier
        List {
            if let friend = model.friends.first(where: { $0.id == key }) {
                let net = friend.owed - friend.payable
                let settled = friend.owed == 0 && friend.payable == 0
                Section {
                    VStack(spacing: 4) {
                        IslandAvatar(name: friend.name, settled: settled, size: 72)
                            .accessibilityHidden(true)
                        Text(friend.name).font(.title2.bold()).padding(.top, 4)
                        Text(!settled && net == 0 ? tr("双方欠款相同 · 可抵扣结清", "Equal debts · ready to offset", "Hutang sama · sedia ditolak") : FriendWords.owes(net))
                            .font(.subheadline).foregroundStyle(.secondary)
                        if net != 0 {
                            HeroAmount(cents: abs(net), size: amountSize).minimumScaleFactor(0.5).lineLimit(1)
                                .accessibilityLabel(money(abs(net)))
                        }
                        if net > 0, let days = overdueDays { OverdueChip(days: days) }
                    }
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .pageRow(top: 8, bottom: 9)
                    // Only what can be done now: nothing to settle or ask for once a friend is settled.
                    QuickActionBar {
                        if !settled {
                            QuickActionButton(title: tr("结算", "Settle", "Selesaikan"), symbol: "checkmark", tint: IslandPalette.mint) {
                                route = .settle
                            }
                        }
                        if net > 0 {
                            QuickActionButton(title: tr("提醒", "Remind", "Ingatkan"), symbol: "bubble.left.and.text.bubble.right", tint: IslandPalette.sky) {
                                send(friend)
                            }
                            QuickActionButton(title: tr("收款码", "My QR", "QR saya"), symbol: "qrcode", tint: IslandPalette.pumpkin) {
                                showingQR = true
                            }
                        }
                        // Where the row has room for it: the next thing to share with them.
                        if net <= 0 {
                            QuickActionButton(title: tr("分账", "Split", "Bahagi"), symbol: "person.2", tint: IslandPalette.sky, identifier: "friend.split") {
                                splitting = true
                            }
                        }
                        QuickActionButton(title: tr("分享账单", "Statement", "Penyata"), symbol: "square.and.arrow.up", tint: IslandPalette.lavender) {
                            route = .statement
                        }
                    }
                    .pageRow(top: 9, bottom: 4)
                }
                // The figure above is what is left after offsetting; debts both ways also need their two sides.
                if friend.owed > 0 && friend.payable > 0 {
                    Section {
                        LabeledContent(tr("对方欠我", "They owe me", "Mereka berhutang kepada saya")) { AnimatedMoney(cents: friend.owed) }
                        LabeledContent(tr("我欠对方", "I owe them", "Saya berhutang kepada mereka")) { AnimatedMoney(cents: friend.payable) }
                        ActionRow(title: tr("只记录对方还款", "Record only their repayment", "Rekod bayaran balik mereka sahaja"), symbol: "arrow.uturn.backward", color: IslandPalette.lagoon) { route = .repayment }
                    } footer: {
                        FootNote(tr("结算会先抵扣双方欠款，只转差额。", "Settle offsets the two first, so only the difference is paid.", "Selesaikan akan menolak kedua-duanya dahulu, jadi hanya beza dibayar."))
                    }
                }
                let open: [FriendDebtItem] = items.filter { $0.balance != 0 }
                if !open.isEmpty {
                    Section(tr("未结清", "Outstanding", "Belum selesai")) {
                        ForEach(open) { item in debtLink(item) }
                    }
                }
                if net > 0 {
                    Section {
                        if let followUp {
                            HStack(spacing: 8) {
                                IslandRowLabel(title: tr("提醒我跟进", "Follow-up reminder", "Peringatan susulan"), symbol: "bell.badge.fill", color: IslandPalette.pumpkin,
                                               note: dateLabel(followUp, time: true))
                                RowPillButton(title: tr("取消", "Cancel", "Batal")) {
                                    FriendFollowUp.cancel(key)
                                    self.followUp = nil
                                }
                            }
                        } else {
                            Button { scheduleFollowUp(name: friend.name, amount: net) } label: {
                                IslandRowLabel(title: tr("3 天后提醒我跟进", "Remind me to follow up in 3 days", "Ingatkan saya susul dalam 3 hari"), symbol: "bell.fill", color: IslandPalette.pumpkin)
                            }
                        }
                    }
                }
                let together: FriendInsight = insight
                if together.sharedThisYear > 0 || together.repayDays != nil {
                    Section(tr("往来概况", "Together", "Bersama")) {
                        LabeledContent(tr("今年分摊", "Shared this year", "Dikongsi tahun ini")) { Text(money(together.sharedThisYear)).monospacedDigit() }
                        if together.youPaid + together.theyPaid > 0 {
                            LabeledContent(tr("谁先付钱", "Who usually pays", "Siapa biasa bayar")) { Text(whoPays(together, name: friend.name)) }
                        }
                        if let days = together.repayDays {
                            LabeledContent(tr("平均还款时间", "Average time to pay back", "Purata masa bayar balik")) {
                                Text(repayLabel(days))
                            }
                        }
                    }
                }
                let done: [FriendDebtItem] = items.filter { $0.balance == 0 }
                if !done.isEmpty {
                    Section(tr("已结清", "Settled", "Selesai")) {
                        ForEach(allSettled ? done : Array(done.prefix(Self.settledShown))) { item in debtLink(item) }
                        if !allSettled && done.count > Self.settledShown {
                            Button(tr("显示全部", "Show all", "Tunjuk semua")) { allSettled = true }
                        }
                    }
                }
                let records: [FriendSettlement] = model.settlements(friend: key)
                if !records.isEmpty {
                    Section(tr("结算记录", "Settlements", "Penyelesaian")) {
                        ForEach(records) { record in
                            NavigationLink { SettlementDetailView(id: record.id) } label: { SettlementRecordRow(record: record) }
                        }
                    }
                }
                Section {
                    NavigationLink { FriendSpendingView(friend: key) } label: {
                        IslandRowLabel(title: tr("花在哪里", "Spending by category", "Belanja mengikut kategori"), symbol: "chart.pie.fill", color: IslandPalette.sky)
                    }
                }
            }
        }.yuejiListSurface().navigationTitle(tr("朋友余额", "Friend balance", "Baki rakan")).navigationBarTitleDisplayMode(.inline)
            .navigationDestination(item: $route) { route in
                switch route {
                case .settle: SettlementSelectionView(friend: key, done: { self.route = nil })
                case .repayment: SettlementSelectionView(friend: key, repaymentDirection: .incoming, done: { self.route = nil })
                case .statement: FriendStatementView(key: key)
                }
            }
            .sheet(item: $reminder) { item in ActivityShareSheet(items: [item.text]).presentationDetents([.medium, .large]) }
            .sheet(isPresented: $showingQR) { PaymentQRView(amount: netOwed) }
            .sheet(isPresented: $splitting) { ExpenseEditor(original: nil, startWithSplit: true, splitWith: friendName) }
            .task(id: key) {
                guard !model.isPreview else { return }
                followUp = await FriendFollowUp.pending(key)
            }
            .celebration(trigger: celebrate, message: saysSettled ? settledMessage : nil)
            .onAppear {
                visible = true
                checkSettled()
            }
            .onDisappear { visible = false }
            .onChange(of: isSettled) { _, _ in
                if visible { checkSettled() }
            }
            .alert(tr("通知已关闭", "Notifications are off", "Pemberitahuan dimatikan"), isPresented: $followUpFailed) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(tr("请在 iPhone 设置里允许 MoneyTrack 发送通知。", "Allow notifications for MoneyTrack in iPhone Settings.", "Benarkan pemberitahuan untuk MoneyTrack dalam Tetapan iPhone."))
            }
    }
}

/// One shared expense as a record: what it was, what is still open on it, who owes it and who paid.
struct FriendDebtRow: View {
    @Environment(\.locale) private var uiLocale
    @EnvironmentObject private var model: LedgerModel
    let item: FriendDebtItem
    /// What a part payment would leave open on it.
    var left: Int = 0
    /// The friend's part of it, or mine when the friend paid: what a settled row was about.
    private var part: Int {
        guard let id = item.shareID else { return item.expense.personal }
        return item.expense.shares.first(where: { $0.id == id })?.cents ?? 0
    }
    private var payer: String {
        let entry: Expense = item.expense
        if let friend = entry.paidByFriend { return friend + tr(" 付了 ", " paid ", " bayar ") + money(entry.cents) }
        return (entry.isLoan ? tr("你借出 ", "You lent ", "Anda pinjamkan ") : tr("你付了 ", "You paid ", "Anda bayar ")) + money(entry.cents)
    }
    var body: some View {
        let _ = uiLocale.identifier
        let open: Bool = item.balance != 0
        RecordRow(symbol: model.ledger.categorySymbol(item.expense.category), color: model.ledger.categoryTint(item.expense.category), title: item.expense.displayName) {
            Text(money(open ? abs(item.balance) : part)).foregroundStyle(open ? Color.primary : Color.secondary)
        } details: {
            Text(FriendWords.owes(item.balance) + " · " + recordDay(item.expense.date)).font(.footnote)
                .foregroundStyle(item.balance < 0 ? IslandPalette.pumpkin : Color.secondary)
            if left > 0 {
                Text(tr("保留未结余额", "Left outstanding", "Baki belum selesai") + " " + money(left)).font(.footnote).foregroundStyle(IslandPalette.pumpkin).monospacedDigit()
            }
            Text(payer).font(.footnote).foregroundStyle(.secondary).monospacedDigit()
            if let preview = item.expense.itemPreview {
                Text(preview.names + (preview.remaining > 0 ? " · " + preview.moreLabel : ""))
                    .font(.footnote).foregroundStyle(.secondary).lineLimit(2)
            }
        }
    }
}

struct SplitHistoryView: View {
    @Environment(\.locale) private var uiLocale
    @EnvironmentObject var model: LedgerModel
    @Namespace private var expenseTransition
    @State private var settled = false
    @State private var target: RepayTarget?
    @State private var undo: Moved?
    @State private var openedFriend: String?
    /// Money that went back or forth for a friend's part of an entry.
    private struct Moved: Identifiable {
        let expenseID: String
        let shareID: String
        let paymentID: String
        let isReturn: Bool
        var id: String { paymentID + (isReturn ? "|return" : "") }
    }
    /// The friend, leading to their page, and beside the name what is still to be done about this entry.
    private func friendRow(_ item: FriendDebtItem, share: Share?) -> some View {
        HStack(spacing: 12) {
            Button { openedFriend = friendKey(item.friend) } label: {
                HStack(spacing: 12) {
                    IslandAvatar(name: item.friend, size: 34)
                    Text(item.friend).lineLimit(1)
                    RowChevron()
                    Spacer(minLength: 0)
                }
                .rowInk().fingerRoom(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 0))
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(item.friend + tr("：", ": ", ": ") + tr("余额与结算", "Balance & settling", "Baki & penyelesaian"))
            if let share, item.balance != 0 {
                RowPillButton(title: item.balance > 0 ? tr("还款", "Repay", "Bayar") : tr("退回", "Return", "Pulangkan")) {
                    target = RepayTarget(expense: item.expense, share: share)
                }
                .accessibilityLabel(item.balance > 0 ? tr("单笔还款", "Repay this item", "Bayar rekod ini") : tr("退回朋友", "Return to friend", "Pulangkan kepada rakan"))
            }
        }
    }
    /// Money that has already gone back or forth for it.
    private func moved(_ title: String, _ amount: TransactionAmount, _ payment: Moved) -> some View {
        HStack(spacing: 8) {
            Text(title).foregroundStyle(.secondary)
            amount
            Spacer(minLength: 8)
            RowPillButton(title: tr("撤销", "Undo", "Batal")) { undo = payment }
                .confirmationDialog(payment.isReturn ? tr("撤销退回？", "Undo this return?", "Batalkan pemulangan ini?") : tr("撤销还款？", "Undo this repayment?", "Batalkan bayaran balik ini?"),
                                    isPresented: $undo.asks(about: payment.id), titleVisibility: .visible) {
                    Button(tr("撤销", "Undo", "Batal"), role: .destructive) { takeBack(payment) }
                } message: {
                    if model.ledger.noticeOfRepayment(payment.paymentID) != nil {
                        Text(tr("这笔还款来自一笔收款。撤销后，整笔收款会回到待确认，由它记下的其他还款也会一并撤销。", "This repayment came from money you received. Undoing it sends that receipt back for review, along with any other repayments it recorded.", "Bayaran balik ini datang daripada wang yang diterima. Pembatalan menghantar penerimaan itu kembali untuk semakan, bersama bayaran balik lain yang direkodkannya."))
                    }
                }
        }
        .font(.subheadline)
    }
    private func takeBack(_ payment: Moved) {
        let expenseID = payment.expenseID, shareID = payment.shareID, paymentID = payment.paymentID, isReturn = payment.isReturn
        model.change { ledger in
            if isReturn {
                if let e = ledger.expenses.firstIndex(where: { $0.id == expenseID }), let s = ledger.expenses[e].shares.firstIndex(where: { $0.id == shareID }) {
                    ledger.expenses[e].shares[s].returns?.removeAll { $0.id == paymentID }
                }
            } else {
                try ledger.undoRepayment(expenseID: expenseID, shareID: shareID, repaymentID: paymentID)
            }
        }
    }
    var body: some View {
        let _ = uiLocale.identifier
        List {
            Section {
                ChipPicker(title: tr("显示", "Show", "Papar"), selection: $settled,
                           choices: [(false, tr("未结清", "Outstanding", "Belum selesai")), (true, tr("已结清", "Settled", "Selesai"))])
                    .pageRow(top: 3, bottom: 3)
            }.listSectionSpacing(8)
            let shown: [FriendDebtItem] = model.debts.filter { ($0.balance == 0) == settled }
            if shown.isEmpty {
                IslandEmptyState(title: settled ? tr("还没有结清记录", "No settled balances", "Tiada baki selesai") : tr("没有未结清账目", "No outstanding items", "Tiada rekod belum selesai"),
                                 mood: settled ? .sleepy : .excited)
                    .listRowBackground(Color.clear)
            }
            ForEach(shown) { item in
                Section {
                    NavigationLink {
                        ExpenseDetailView(id: item.expense.id, embeddedInNavigation: true).yuejiZoom(id: item.id, namespace: expenseTransition)
                    } label: { FriendDebtRow(item: item) }
                        .yuejiZoomSource(id: item.id, namespace: expenseTransition)
                    let share: Share? = item.expense.paidByFriend == nil ? item.expense.shares.first { $0.id == item.shareID } : nil
                    friendRow(item, share: share)
                    if let share {
                        ForEach(share.repayments) { payment in
                            moved(dateLabel(payment.date), TransactionAmount(cents: payment.cents, direction: .incoming),
                                  Moved(expenseID: item.expense.id, shareID: share.id, paymentID: payment.id, isReturn: false))
                        }
                        ForEach(share.returns ?? []) { payment in
                            moved(tr("已退回", "Returned", "Dipulangkan"), TransactionAmount(cents: payment.cents, direction: .outgoing),
                                  Moved(expenseID: item.expense.id, shareID: share.id, paymentID: payment.id, isReturn: true))
                        }
                    }
                }
            }
        }.yuejiListSurface().navigationTitle(tr("分账记录", "Split history", "Sejarah pembahagian")).navigationBarTitleDisplayMode(.inline)
            .navigationDestination(item: $openedFriend) { FriendDetailView(key: $0) }
            .sheet(item: $target) { target in
                if model.ledger.outstanding(expense: target.expense, share: target.share) < 0 {
                    NavigationStack {
                        RefundFriendPaymentView(expenseID: target.expense.id, shareID: target.share.id)
                            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("关闭", "Close", "Tutup")) { self.target = nil } } }
                    }.ledgerFeedback(modal: true)
                } else { RepaymentView(target: target).ledgerFeedback(modal: true) }
            }
    }
}

/// Settling with a friend on one page: how much, through which account and what it covers. One button confirms it.
struct SettlementSelectionView: View {
    @Environment(\.locale) private var uiLocale
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @Environment(\.finishEntry) private var finishEntry
    @EnvironmentObject var model: LedgerModel
    let friend: String
    var repaymentDirection: AccountDirection = .neutral
    var initialDate: Date = Date()
    /// Leaves the page once it is confirmed, where it was pushed rather than opened as a sheet.
    var done: (() -> Void)? = nil
    @State private var selected = Set<String>()
    @State private var date = Date()
    @State private var amount = ""
    @State private var accountID: String?
    @State private var error: String?
    @State private var initialized = false
    @State private var commitID = UUID().uuidString
    @State private var saving = false
    /// Saved: the button shows its tick for a moment before the page leaves.
    @State private var finished = false
    @State private var savedID: String?
    /// The debts as they were when confirmed, so the page doesn't empty itself before it leaves.
    @State private var confirmed: [FriendDebtItem]?
    /// In the order a payment is spread over them.
    private var debts: [FriendDebtItem] {
        if let confirmed { return confirmed }
        return model.debts.filter {
            friendKey($0.friend) == friend && $0.balance != 0 &&
            (repaymentDirection == .neutral || (repaymentDirection == .incoming ? $0.balance > 0 : $0.balance < 0))
        }
    }
    private func total(_ items: [FriendDebtItem]) -> Int { items.reduce(0) { $0 + $1.balance } }
    /// What can be settled on this date; a settlement holds at most 200 entries.
    private func everything(_ items: [FriendDebtItem], on day: Date) -> Set<String> {
        let last: Date = Calendar.app.startOfDay(for: day)
        let open: [FriendDebtItem] = items.filter { Calendar.app.startOfDay(for: $0.expense.date) <= last }
        return Set(open.sorted { $0.expense.date > $1.expense.date }.prefix(200).map(\.id))
    }
    private func toggle(_ id: String) {
        if selected.contains(id) { selected.remove(id) } else { selected.insert(id) }
    }

    var body: some View {
        let _ = uiLocale.identifier
        let debts: [FriendDebtItem] = self.debts
        let chosen: [FriendDebtItem] = debts.filter { selected.contains($0.id) }
        let net: Int = total(chosen)
        Group {
            if let savedID { SettlementDetailView(id: savedID, celebrateConfirmation: true).transition(.opacity) }
            else { form(debts, chosen: chosen, net: net).transition(.opacity) }
        }
        .animation(!reduceMotion && ElegantMotion.enabled ? YueJiMotion.content : nil, value: savedID)
        .onAppear {
            guard !initialized else { selected.formIntersection(Set(debts.map(\.id))); return }
            initialized = true
            date = initialDate
            accountID = FriendTools.settlementAccount(model.ledger, friend: friend)
            selected = everything(debts, on: initialDate)
        }
        .onChange(of: net) { _, value in amount = value == 0 ? "" : Currency.input(abs(value), "MYR") }
        .alert(tr("无法保存", "Unable to save", "Tidak dapat menyimpan"), isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) { Button("OK") {} } message: { Text(error ?? "") }
    }

    private func form(_ debts: [FriendDebtItem], chosen: [FriendDebtItem], net: Int) -> some View {
        let typed: Int? = try? nonnegativeCents(amount)
        return Form {
            if let name = debts.first?.friend {
                amountSection(name, chosen: chosen, net: net, typed: typed)
                moneySection(net, side: net == 0 ? total(debts) : net, empty: chosen.isEmpty, typed: typed)
                confirmSection(net, empty: chosen.isEmpty, typed: typed)
            }
            if debts.isEmpty {
                IslandEmptyState(title: tr("没有未结清账目", "No outstanding items", "Tiada rekod belum selesai"),
                                 message: tr("你们之间没有欠款。", "Neither of you owes the other anything.", "Tiada hutang antara anda berdua."), mood: .excited)
                    .listRowBackground(Color.clear)
            } else {
                coverSection(debts, left: stillOpen(chosen, net: net, typed: typed))
            }
        }
        // Nothing turns grey for the half second it takes: the button alone says what is going on.
        .allowsHitTesting(!saving).interactiveDismissDisabled(saving)
        .yuejiListSurface().numberPadBar().entryFormSpacing().scrollDismissesKeyboard(.interactively)
        .navigationTitle(tr("结算", "Settle", "Selesaikan")).navigationBarTitleDisplayMode(.inline)
        .yuejiHaptic(.selection, trigger: selected)
    }

    private func amountSection(_ name: String, chosen: [FriendDebtItem], net: Int, typed: Int?) -> some View {
        let empty: Bool = chosen.isEmpty
        return Section {
            VStack(alignment: .leading, spacing: 0) {
                let heading = Text(empty ? tr("选择要结算的账目", "Choose what to settle", "Pilih rekod untuk diselesaikan") : settlementDirection(net, name: name))
                    .font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                if net != 0 || empty {
                    VStack(alignment: .leading, spacing: 0) {
                        heading
                        EntryAmountRow(amount: amount, currency: "MYR") {
                            TextField("0.00", text: $amount).keyboardType(.decimalPad).disabled(empty)
                                .accessibilityLabel(tr("实际转账", "Actual transfer", "Pindahan sebenar"))
                                .accessibilityIdentifier("settle.amount")
                        }
                    }
                    .amountMoon(AmountCompany(saving: saving))
                } else { heading }
                bothSides(chosen)
                amountNote(net, typed: typed)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .pageRow(top: 12, bottom: 12)
        }.listSectionSpacing(8)
    }
    /// Where the amount comes from when both owe each other: it is the difference of the two.
    @ViewBuilder private func bothSides(_ chosen: [FriendDebtItem]) -> some View {
        let owed: Int = chosen.reduce(0) { $0 + max(0, $1.balance) }
        let owing: Int = chosen.reduce(0) { $0 + max(0, -$1.balance) }
        if owed > 0, owing > 0 {
            let theirs: String = tr("对方欠我", "They owe me", "Mereka berhutang kepada saya") + " " + money(owed)
            let mine: String = tr("我欠对方", "I owe them", "Saya berhutang kepada mereka") + " " + money(owing)
            // On one line where it fits, otherwise a line each, never broken in the middle of an amount.
            ViewThatFits(in: .horizontal) {
                Text(theirs + " · " + mine).lineLimit(1)
                VStack(alignment: .leading, spacing: 2) {
                    Text(theirs.unbrokenAmounts)
                    Text(mine.unbrokenAmounts)
                }
            }
            .font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
            .fixedSize(horizontal: false, vertical: true)
        }
    }
    /// What the typed amount leaves open, or that it is too much.
    @ViewBuilder private func amountNote(_ net: Int, typed: Int?) -> some View {
        if let typed, net != 0, typed != abs(net) {
            let gap: String = money(abs(abs(net) - typed)).unbrokenAmounts
            Text(typed > abs(net) ? tr("比所选账目多 ", "More than the selected items by ", "Melebihi rekod dipilih sebanyak ") + gap
                 : tr("还会剩下 ", "Still open afterwards: ", "Masih berbaki selepas ini: ") + gap)
                .font(.subheadline).foregroundStyle(typed > abs(net) ? IslandPalette.pumpkin : Color.secondary)
        }
    }

    private func moneySection(_ net: Int, side: Int, empty: Bool, typed: Int?) -> some View {
        Section {
            // Stays while nothing is ticked, so the list below doesn't jump under the finger.
            if net != 0 || empty { BankAccountPicker(selection: $accountID, side: side < 0 ? .from : .into) }
            DatePicker(tr("日期", "Date", "Tarikh"), selection: $date, in: ...Date(), displayedComponents: .date)
        } footer: {
            if net != 0, typed != 0, accountID == nil {
                Text(net > 0 ? tr("选择钱进了哪个账户。", "Choose the account the money went into.", "Pilih akaun yang menerima wang.")
                     : tr("选择从哪个账户付款。", "Choose the account you paid from.", "Pilih akaun yang digunakan untuk membayar."))
                    .foregroundStyle(IslandPalette.pumpkin)
            }
        }
    }

    private func ready(_ net: Int, empty: Bool, typed: Int?) -> Bool {
        if empty { return false }
        if net == 0 { return true }
        guard let typed, typed <= abs(net) else { return false }
        return typed == 0 || accountID != nil
    }
    private func confirmTitle(_ net: Int) -> String {
        if finished { return tr("完成", "Done", "Selesai") }
        if saving { return tr("正在保存", "Saving", "Menyimpan") }
        if net == 0 { return tr("确认抵扣，无需转账", "Confirm offset · no transfer", "Sahkan tolakan · tiada pindahan") }
        return net > 0 ? tr("确认已收到", "Confirm I was paid", "Sahkan saya sudah dibayar") : tr("确认已付款", "Confirm I paid", "Sahkan saya sudah bayar")
    }
    private func confirmSection(_ net: Int, empty: Bool, typed: Int?) -> some View {
        Section {
            Button(action: confirm) {
                Text(empty ? tr("确认", "Confirm", "Sahkan") : confirmTitle(net)).multilineTextAlignment(.center)
                    .transaction { $0.animation = nil }
                    .frame(maxWidth: .infinity)
                    // Over the label's edge: beside it, the spinner and its tick would push the words aside.
                    .overlay(alignment: .leading) {
                        if finished { Image(systemName: "checkmark.circle.fill").imageScale(.large).transition(.scale(scale: 0.4).combined(with: .opacity)) }
                        else if saving { ProgressView().controlSize(.small) }
                    }
            }
            .yuejiActionButton(color: finished ? IslandPalette.mint : IslandTheme.accent)
            .disabled(!saving && !ready(net, empty: empty, typed: typed))
            .animation(reduceMotion || !ElegantMotion.enabled ? nil : YueJiMotion.pop, value: finished)
            .accessibilityIdentifier("settle.confirm")
            .pageRow(top: 3, bottom: 3)
        } footer: {
            Text(net == 0 && !empty ? tr("只更新欠款，没有转账。", "Only the debts change. No money moves.", "Hanya hutang berubah. Tiada wang berpindah.")
                 : tr("欠款和账户余额一起更新，不算消费。", "Updates the debts and the account. It isn't counted as spending.", "Hutang dan akaun dikemas kini. Tidak dikira sebagai belanja."))
        }
    }

    /// What stays open of each debt when the amount doesn't cover them all.
    private func stillOpen(_ chosen: [FriendDebtItem], net: Int, typed: Int?) -> [String: Int] {
        guard net != 0, let typed, typed < abs(net) else { return [:] }
        var left: [String: Int] = [:]
        for line in Ledger.settlementLines(chosen, payment: typed) where line.before != line.applied {
            left[line.id] = abs(line.before - line.applied)
        }
        return left
    }
    private func itemRow(_ item: FriendDebtItem, left: Int) -> some View {
        let chosen: Bool = selected.contains(item.id)
        return Button { toggle(item.id) } label: {
            HStack(spacing: 12) {
                ChoiceTick(on: chosen)
                FriendDebtRow(item: item, left: left)
            }
            .contentShape(Rectangle())
        }
        .rowInk()
        .accessibilityAddTraits(chosen ? .isSelected : [])
        .accessibilityIdentifier("settle.item")
    }
    private func coverSection(_ debts: [FriendDebtItem], left: [String: Int]) -> some View {
        let items: [FriendDebtItem] = debts.sorted { $0.expense.date > $1.expense.date }
        return Section {
            ForEach(items) { item in itemRow(item, left: left[item.id] ?? 0) }
        } header: {
            if items.count > 1 {
                let all: Set<String> = everything(items, on: date)
                let full: Bool = !all.isEmpty && all.isSubset(of: selected)
                HStack {
                    Text(tr("包括这些账目", "What it covers", "Rekod yang diliputi"))
                    Spacer(minLength: 12)
                    Button(full ? tr("全不选", "Select none", "Nyahpilih semua") : tr("全选", "Select all", "Pilih semua")) { selected = full ? [] : all }
                        .buttonStyle(RowWordStyle()).font(.subheadline)
                }.textCase(nil)
            }
        } footer: {
            if items.count > 1 { Text(tr("没有勾选的账目保持不变。", "Items without a tick stay as they are.", "Rekod tanpa tanda kekal seperti sedia ada.")) }
        }
    }

    private func makePlan(_ net: Int) throws -> SettlementPlan {
        let payment: Int = net == 0 ? 0 : try nonnegativeCents(amount)
        if repaymentDirection == .neutral {
            return try model.ledger.settlementPlan(friend: friend, selected: selected, payment: payment, date: date)
        }
        return try model.ledger.repaymentPlan(friend: friend, selected: selected, payment: payment, date: date, direction: repaymentDirection)
    }
    private func confirm() {
        guard !saving, savedID == nil else { return }
        let debts: [FriendDebtItem] = self.debts
        let plan: SettlementPlan
        do { plan = try makePlan(total(debts.filter { selected.contains($0.id) })) }
        catch { self.error = error.localizedDescription; Feedback.play(.refused); return }
        let commitID: String = self.commitID
        let account: String? = plan.transfer == 0 ? nil : accountID
        saving = true
        confirmed = debts
        Task { @MainActor in
            defer { saving = false }
            do {
                let id: String = try await model.mutate { ledger in
                    try ledger.confirmManualSettlement(plan, id: commitID, accountID: account)
                }
                let leave: (() -> Void)? = finishEntry ?? done
                if leave == nil { savedID = id } else { finished = true }
                model.showSaved(message: plan.transfer == 0 ? tr("抵扣已确认", "Offset confirmed", "Tolakan disahkan") : tr("付款已确认", "Payment confirmed", "Bayaran disahkan"),
                                detail: SavedWords.friend(model.friends.first { $0.id == plan.friend }, name: plan.name),
                                moment: plan.transfer > 0 ? .received : .saved(cents: plan.transfer))
                // The button's tick is seen, then the page leaves: nobody should have to find the way back.
                if let leave {
                    try? await Task.sleep(for: .milliseconds(reduceMotion ? 300 : 750))
                    leave()
                }
            } catch {
                confirmed = nil
                self.error = error.localizedDescription
                Feedback.play(.refused)
            }
        }
    }
}

/// A refund return settles this original share only, without offsetting other purchases.
struct RefundFriendPaymentView: View {
    @EnvironmentObject private var model: LedgerModel
    @Environment(\.dismiss) private var dismiss
    var expenseID: String? = nil
    var shareID: String? = nil
    var initialNoticeID: String? = nil
    var entryType: Binding<String>? = nil
    @State private var friend = ""
    @State private var selected = Set<String>()
    @State private var amount = ""
    @State private var date = Date()
    @State private var noticeID = ""
    @State private var initialized = false
    @State private var reviewing = false
    @State private var reviewPlan: SettlementPlan?
    @State private var reviewNoticeID: String?
    private var friends: [FriendBalance] {
        model.friends.filter { !model.ledger.friendRefundItems(friend: $0.id).isEmpty }
    }
    private var dueFaces: [FriendFaces.Face] {
        friends.map { friend in
            let cents: Int = model.ledger.friendRefundItems(friend: friend.id).reduce(0) { $0 - $1.balance }
            return FriendFaces.Face(id: friend.id, name: friend.name, note: money(cents))
        }
    }
    private var items: [FriendDebtItem] { model.ledger.friendRefundItems(friend: friend) }
    private var due: Int { items.filter { selected.contains($0.id) }.reduce(0) { $0 - $1.balance } }
    private var candidates: [TNGNotice] {
        model.ledger.tngNotices.filter {
            ["payment", "transfer"].contains($0.kind) && ["pending", "transfer", "recorded"].contains($0.status)
            && $0.settlementID == nil && $0.resolution == nil && ($0.repaymentIDs ?? []).isEmpty
            && ($0.cents ?? 0) > 0 && ($0.cents ?? 0) <= due
        }.sorted { $0.date > $1.date }
    }
    private var paymentID: String? { initialNoticeID ?? (noticeID.isEmpty ? nil : noticeID) }
    private var payment: TNGNotice? { paymentID.flatMap { model.notice(id: $0) } }
    private var plan: SettlementPlan? { try? makePlan() }
    private var planError: String {
        do { _ = try makePlan(); return "" }
        catch { return error.localizedDescription }
    }
    private func makePlan() throws -> SettlementPlan {
        if let paymentID {
            guard let payment = model.notice(id: paymentID) else {
                throw settlementError("付款记录已不存在，请重新打开通知。", "Payment is missing. Reopen the notification.", "Bayaran tiada. Buka semula notifikasi.")
            }
            guard ["payment", "transfer"].contains(payment.kind),
                  ["pending", "transfer", "recorded"].contains(payment.status),
                  payment.settlementID == nil, payment.resolution == nil, (payment.repaymentIDs ?? []).isEmpty else {
                throw settlementError("这笔通知不是可关联的转出，或已有其他关联。请返回通知查看。", "This notice is not an available outgoing payment, or is already linked. Return to the notice to review its existing link.", "Notifikasi bukan bayaran keluar tersedia atau sudah dipautkan. Kembali untuk semak pautan asal.")
            }
            guard let cents = payment.cents, cents > 0, cents <= due else {
                throw settlementError("实际转出金额超过所选待退金额，或缺少有效金额。请核对通知和原账单。", "The outgoing amount exceeds the selected refund balance, or is missing. Review the notice and original purchase.", "Amaun keluar melebihi baki pulangan dipilih atau tiada. Semak notifikasi dan pembelian asal.")
            }
            return try model.ledger.friendRefundPlan(friend: friend, selected: selected, cents: cents, date: payment.date)
        }
        return try model.ledger.friendRefundPlan(friend: friend, selected: selected, cents: toCents(amount), date: date)
    }
    var body: some View {
        refundForm
            .yuejiListSurface().numberPadBar().entryFormSpacing()
            .navigationTitle(entryType != nil ? EntryKindButton.pageTitle : tr("退钱给朋友", "Return money to a friend", "Pulangkan wang kepada rakan"))
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(isPresented: $reviewing) { reviewDestination }
            .onAppear(perform: initializeSelection)
            .onChange(of: friend) { _, _ in retainEligibleSelection() }
            .onChange(of: selected) { _, _ in updateManualAmount() }
            .toolbar { cancelToolbar }
    }

    private var refundForm: some View {
        Form {
            if let entryType { ManualEntryTypeSection(selection: entryType) }
            friendSection
            if !selected.isEmpty { paymentSection; reviewAction }
        }
    }

    private var friendSection: some View {
        Section {
            if !friends.isEmpty {
                FriendFaces(title: tr("退给谁？", "Who gets it back?", "Dipulangkan kepada siapa?"), faces: dueFaces, chosen: friend) { choose($0.id) }
            }
            ForEach(items) { item in refundRow(item) }
            if friends.isEmpty {
                IslandEmptyState(title: tr("暂无待退给朋友的款项", "No money is due back to friends", "Tiada wang perlu dipulangkan"),
                                 message: tr("先关联商家退款与原账单，并保留朋友原来的还款记录。", "Link the merchant refund to the original purchase and retain the friend's earlier payment.", "Pautkan bayaran balik peniaga kepada pembelian asal dan kekalkan bayaran rakan terdahulu."))
                    .listRowBackground(Color.clear)
            }
        }
    }

    private func refundRow(_ item: FriendDebtItem) -> some View {
        Toggle(isOn: selectionBinding(for: item.id)) {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.expense.displayName).fontWeight(.semibold)
                Text(money(-item.balance) + " · " + recordDay(item.expense.date)).font(.footnote).foregroundStyle(.secondary).monospacedDigit()
            }
        }
    }

    private func selectionBinding(for id: String) -> Binding<Bool> {
        Binding<Bool>(get: { selected.contains(id) }, set: { isSelected in
            if isSelected { selected.insert(id) }
            else { selected.remove(id) }
        })
    }

    private var paymentSection: some View {
        Section {
            LabeledContent(tr("本次所选待退金额", "Selected amount to return", "Amaun dipilih untuk dipulangkan"), value: money(due))
            if initialNoticeID == nil { paymentPicker }
            paymentFields
        } footer: {
            if !planError.isEmpty {
                Text(planError).foregroundStyle(IslandPalette.pumpkin)
                    .accessibilityIdentifier("friendRefund.validation")
            }
        }
    }

    private var paymentPicker: some View {
        Picker(tr("付款记录", "Payment record", "Rekod bayaran"), selection: $noticeID) {
            Text(tr("手动补记", "Record manually", "Catat secara manual")).tag("")
            ForEach(candidates) { notice in Text(paymentLabel(notice)).tag(notice.id) }
        }
    }

    private func paymentLabel(_ notice: TNGNotice) -> String {
        let parts: [String] = [notice.provider, notice.party ?? "", money(notice.cents ?? 0), dateLabel(notice.date)]
        return parts.joined(separator: " · ")
    }

    @ViewBuilder private var paymentFields: some View {
        if let payment {
            LabeledContent(payment.provider, value: money(payment.cents ?? 0))
            Text(dateLabel(payment.date)).foregroundStyle(.secondary)
        } else if paymentID == nil {
            VStack(alignment: .leading, spacing: 0) {
                Text(tr("已退金额", "Amount returned", "Amaun dipulangkan")).font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                EntryAmountRow(amount: amount, currency: "MYR") {
                    TextField("0.00", text: $amount).keyboardType(.decimalPad)
                        .accessibilityLabel(tr("金额", "Amount", "Amaun"))
                }
            }
            DatePicker(tr("付款日期", "Payment date", "Tarikh bayaran"), selection: $date, in: ...Date(), displayedComponents: .date)
        }
    }

    private var reviewAction: some View {
        Section {
        Button(tr("核对并确认", "Review and confirm", "Semak dan sahkan")) {
            if let currentPlan = try? makePlan() { beginReview(currentPlan) }
        }
        .buttonStyle(LedgerPrimaryActionStyle())
        .disabled(plan == nil)
        .accessibilityIdentifier("friendRefund.review")
        .pageRow(top: 3, bottom: 3)
        } footer: {
            FootNote(tr("原收款保留。退钱后扣减付款账户和待退余额，不计消费。", "The original receipt stays. Returning money reduces the payment account and amount due back, without counting as spending.", "Penerimaan asal kekal. Pulangan mengurangkan akaun bayaran dan baki pulangan, bukan belanja."))
        }
    }

    @ViewBuilder private var reviewDestination: some View {
        if let reviewPlan {
            SettlementReviewView(plan: reviewPlan, paymentNoticeID: reviewNoticeID, suggestedAccountID: FriendTools.settlementAccount(model.ledger, friend: reviewPlan.friend))
        }
    }

    @ToolbarContentBuilder private var cancelToolbar: some ToolbarContent {
        if entryType != nil {
            ToolbarItem(placement: .cancellationAction) {
                Button(tr("取消", "Cancel", "Batal"), systemImage: "xmark") { dismiss() }
            }
        }
    }

    private func initializeSelection() {
        guard !initialized else { return }
        initialized = true
        guard let expenseID, let shareID else {
            // Only one friend is due money: no need to ask who.
            if friends.count == 1, let only = friends.first { choose(only.id) }
            return
        }
        let key = FriendDebtItem.key(expenseID, shareID)
        guard let item = model.ledger.friendDebtItems.first(where: { $0.id == key }) else { return }
        friend = friendKey(item.friend)
        selected = [item.id]
        amount = Currency.input(max(0, -item.balance), "MYR")
    }

    /// A friend is usually due all of it, so everything is ticked and the amount is filled in.
    private func choose(_ id: String) {
        guard friend != id else { return }
        friend = id
        selected = Set(model.ledger.friendRefundItems(friend: id).map(\.id))
    }
    private func retainEligibleSelection() {
        selected.formIntersection(Set(items.map(\.id)))
    }

    private func updateManualAmount() {
        if paymentID == nil { amount = Currency.input(due, "MYR") }
    }

    private func beginReview(_ plan: SettlementPlan) {
        reviewPlan = plan
        reviewNoticeID = paymentID
        reviewing = true
    }
}

/// One entry of a settlement: which way it was owed, how much of it this payment covers and what stays open.
struct SettlementLineRow: View {
    @EnvironmentObject private var model: LedgerModel
    let line: SettlementLine
    /// On the page of a settlement that is done, what was owed is over.
    var past = false
    private var owed: String {
        guard past else { return FriendWords.owes(line.before) }
        return line.before < 0 ? tr("你欠对方", "You owed", "Anda berhutang") : tr("对方欠你", "Owed you", "Berhutang kepada anda")
    }
    var body: some View {
        let left: Int = abs(line.before - line.applied)
        RecordRow(symbol: model.ledger.categorySymbol(line.expense.category), color: model.ledger.categoryTint(line.expense.category), title: line.expense.displayName) {
            Text(money(abs(line.applied))).foregroundStyle(line.applied == 0 ? Color.secondary : Color.primary)
        } details: {
            Text(owed + " · " + recordDay(line.expense.date)).font(.footnote).foregroundStyle(.secondary)
            if left > 0 {
                Text(tr("保留未结余额", "Left outstanding", "Baki belum selesai") + " " + money(left)).font(.footnote).foregroundStyle(IslandPalette.pumpkin).monospacedDigit()
            }
        }
    }
}

struct SettlementReviewView: View {
    @Environment(\.locale) private var uiLocale
    @EnvironmentObject var model: LedgerModel
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @Environment(\.finishEntry) private var finishEntry
    let plan: SettlementPlan
    var paymentNoticeID: String? = nil
    /// The account the last settlement with this friend went through; shown, and changed with one tap.
    var suggestedAccountID: String? = nil
    @State private var suggested = false
    @State private var distinct = false
    @State private var commitID = UUID().uuidString
    @State private var savedID: String?
    @State private var error: String?
    @State private var saving = false
    @State private var accountID: String?
    var body: some View {
        let _ = uiLocale.identifier
        Group {
            if let savedID { SettlementDetailView(id: savedID, celebrateConfirmation: true).transition(.opacity) }
            else {
                Form {
                    Section {
                        PageHeadline(title: settlementDirection(plan.transfer, name: plan.name), cents: plan.transfer == 0 ? plan.offset : abs(plan.transfer)) {
                            Text(dateLabel(plan.date)).font(.subheadline).foregroundStyle(.secondary)
                        }
                        .pageRow(top: 12, bottom: 12)
                    }.listSectionSpacing(8)
                    if let paymentNoticeID, let notice = model.notice(id: paymentNoticeID) {
                        NoticeAccountSection(notice: notice)
                        if notice.possibleDuplicate {
                            Toggle(tr("已核对，这是另一笔真实交易", "Checked: this is a separate real transaction", "Disemak: ini transaksi sebenar yang berasingan"), isOn: $distinct)
                        }
                    } else if plan.transfer != 0 {
                        Section { BankAccountPicker(selection: $accountID, side: plan.transfer > 0 ? .into : .from) } footer: {
                            if accountID == nil {
                                Text(plan.transfer > 0 ? tr("选择钱进了哪个账户。", "Choose the account the money went into.", "Pilih akaun yang menerima wang.")
                                     : tr("选择从哪个账户付款。", "Choose the account you paid from.", "Pilih akaun yang digunakan untuk membayar."))
                                    .foregroundStyle(IslandPalette.pumpkin)
                            }
                        }
                    }
                    Section {
                        Button { confirm() } label: {
                            // The spinner lies over the label's edge: beside it, it would push the words aside for a moment.
                            Group {
                                Text(saving ? tr("正在保存", "Saving", "Menyimpan") : (plan.transfer == 0 ? tr("确认抵扣，无需转账", "Confirm offset · no transfer", "Sahkan tolakan · tiada pindahan") : tr("确认已付款", "Confirm payment completed", "Sahkan bayaran selesai"))).multilineTextAlignment(.center)
                            }
                            .frame(maxWidth: .infinity)
                            .overlay(alignment: .leading) { if saving { ProgressView().controlSize(.small) } }
                            .transaction { $0.animation = nil }
                        }
                        .yuejiActionButton().disabled(saving || !paymentReady)
                        .accessibilityIdentifier("settle.confirm")
                        .pageRow(top: 3, bottom: 3)
                    } footer: {
                        FootNote(tr("确认后更新欠款和所选账户，不会重复计算消费。", "Confirmation updates the debts and selected account without counting spending again.", "Pengesahan mengemas kini hutang dan akaun dipilih tanpa mengira belanja sekali lagi."))
                    }
                    let left: Int = abs(plan.fullNet - plan.transfer)
                    if plan.offset > 0 || left > 0 {
                        Section(tr("怎么算出来的", "How it adds up", "Cara pengiraan")) {
                            LabeledContent(tr("对方欠我", "They owe me", "Mereka berhutang kepada saya"), value: money(plan.receivable))
                            LabeledContent(tr("我欠对方", "I owe them", "Saya berhutang kepada mereka"), value: money(plan.payable))
                            if plan.offset > 0 { LabeledContent(tr("相互抵扣", "Offset", "Tolakan"), value: money(plan.offset)) }
                            LabeledContent(tr("付款后所选余额", "Selected balance after payment", "Baki dipilih selepas bayaran"), value: money(left))
                        }
                    }
                    Section(tr("结算明细", "Settlement details", "Butiran penyelesaian")) {
                        ForEach(plan.lines) { line in SettlementLineRow(line: line) }
                    }
                }.disabled(saving).interactiveDismissDisabled(saving)
                    .yuejiListSurface().navigationTitle(tr("预览结算", "Review settlement", "Semak penyelesaian")).navigationBarTitleDisplayMode(.inline)
                    .transition(.opacity)
            }
        }.animation(!reduceMotion && ElegantMotion.enabled ? YueJiMotion.content : nil, value: savedID)
            .onAppear {
                guard !suggested else { return }
                suggested = true
                if accountID == nil { accountID = suggestedAccountID }
            }
            .alert(tr("无法保存", "Unable to save", "Tidak dapat menyimpan"), isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) { Button("OK") {} } message: { Text(error ?? "") }
    }
    private var paymentReady: Bool {
        if let paymentNoticeID {
            guard let notice = model.notice(id: paymentNoticeID) else { return false }
            return notice.bankAccountID != nil && (!notice.possibleDuplicate || distinct)
        }
        return plan.transfer == 0 || accountID != nil
    }
    private func confirm() {
        guard !saving, savedID == nil else { return }
        let plan = plan, commitID = commitID, accountID = accountID
        let paymentNoticeID = paymentNoticeID, distinct = distinct
        saving = true
        Task { @MainActor in
            defer { saving = false }
            do {
                let id = try await model.mutate { ledger in
                    if let paymentNoticeID {
                        return try ledger.confirmNoticeNetSettlement(noticeID: paymentNoticeID, plan: plan, distinctConfirmed: distinct)
                    }
                    return try ledger.confirmManualSettlement(plan, id: commitID, accountID: accountID)
                }
                savedID = id
                model.showSaved(message: plan.transfer == 0 ? tr("抵扣已确认", "Offset confirmed", "Tolakan disahkan") : tr("付款已确认", "Payment confirmed", "Bayaran disahkan"),
                                detail: SavedWords.friend(model.friends.first { $0.id == plan.friend }, name: plan.name),
                                moment: plan.transfer > 0 ? .received : .saved(cents: plan.transfer))
                // Show the settled moment briefly, then leave: nobody should have to find the way back.
                if let leave = finishEntry {
                    try? await Task.sleep(for: .milliseconds(reduceMotion ? 300 : 1400))
                    leave()
                }
            } catch { self.error = error.localizedDescription; Feedback.play(.refused) }
        }
    }
}

struct SettlementDetailView: View {
    @Environment(\.locale) private var uiLocale
    @EnvironmentObject var model: LedgerModel
    let id: String
    var celebrateConfirmation = false
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @AppStorage("playfulAnimations") private var animations = true
    @State private var calculationExpanded = false
    @Namespace private var expenseTransition
    @State private var undo = false
    private var record: FriendSettlement? { model.settlement(id: id) }
    /// Where the money went or came from. One entered by hand has no notification to show.
    @ViewBuilder private func payment(_ record: FriendSettlement) -> some View {
        if let notice = record.paymentNoticeID.flatMap({ model.notice(id: $0) }) {
            LabeledContent {
                TransactionAmount(cents: notice.cents ?? 0, direction: notice.accountDirection)
            } label: {
                if let account = model.ledger.bankAccounts.first(where: { $0.id == notice.bankAccountID }) {
                    HStack(spacing: 10) {
                        BankMark(identity: BankIdentity.of(account), size: 30)
                        Text(account.name)
                    }
                } else { Text(sourceLabel(notice.provider)) }
            }
            if !notice.byHand {
                DisclosureGroup(tr("付款原文", "Payment notification", "Notifikasi bayaran")) { Text(notice.body).textSelection(.enabled) }
            }
        } else {
            NavigationLink { SettlementPaymentLinkView(settlementID: id) } label: {
                IslandRowLabel(title: tr("手动关联付款", "Link payment manually", "Pautkan bayaran secara manual"), symbol: "link", color: IslandPalette.sky)
            }
        }
    }
    @ViewBuilder private func covered(_ line: SettlementLine) -> some View {
        if model.expense(id: line.expense.id) != nil {
            NavigationLink {
                ExpenseDetailView(id: line.expense.id, embeddedInNavigation: true).yuejiZoom(id: line.id, namespace: expenseTransition)
            } label: { SettlementLineRow(line: line, past: true) }
                .yuejiZoomSource(id: line.id, namespace: expenseTransition)
        } else { SettlementLineRow(line: line, past: true) }
    }
    var body: some View {
        let _ = uiLocale.identifier
        Form {
            if let record {
                Section {
                    let offset: Int = record.lines.reduce(0) { $0 + max(0, $1.applied) }
                    PageHeadline(title: settlementDirection(record.transfer, name: record.name), cents: record.transfer == 0 ? offset : abs(record.transfer)) {
                        Text(dateLabel(record.date)).font(.subheadline).foregroundStyle(.secondary)
                        if record.active {
                            Label {
                                Text(tr("已确认", "Confirmed", "Disahkan"))
                            } icon: {
                                SettlementConfirmationMark(animate: celebrateConfirmation)
                            }.labelStyle(.tight).font(.subheadline.weight(.medium)).padding(.top, 4)
                        } else {
                            Label(tr("已撤销，欠款已恢复", "Undone · debts restored", "Dibatalkan · hutang dipulihkan"), systemImage: "arrow.uturn.backward")
                                .labelStyle(.tight).font(.subheadline.weight(.medium)).foregroundStyle(IslandPalette.pumpkin).padding(.top, 4)
                        }
                    }
                    .pageRow(top: 12, bottom: 12)
                }.listSectionSpacing(8)
                if let notice = model.ledger.tngNotices.first(where: { $0.settlementID == record.id }), let rounding = notice.settlementRoundingCents {
                    Section {
                        LabeledContent(tr("实际收付", "Actual payment", "Bayaran sebenar"), value: money(notice.cents ?? 0))
                        LabeledContent(tr("已确认尾差", "Confirmed rounding", "Pembundaran disahkan"), value: money(rounding))
                    }
                }
                if record.active, record.transfer != 0 {
                    Section { payment(record) } header: {
                        Text(record.transfer > 0 ? tr("钱进了", "Went into", "Masuk ke") : tr("从哪付的", "Paid from", "Dibayar dari"))
                    }
                }
                Section {
                    ForEach(record.lines.filter { $0.applied != 0 }) { line in covered(line) }
                } header: { Text(tr("包括这些账目", "What it covered", "Rekod yang diliputi")) }
                Section {
                    DisclosureGroup(tr("完整计算", "Full calculation", "Pengiraan penuh"),
                                    isExpanded: $calculationExpanded.animation(reduceMotion || !animations ? nil : YueJiMotion.detail)) {
                        ForEach(record.lines) { line in
                            VStack(alignment: .leading, spacing: 6) {
                                Text(line.expense.displayName).font(.headline)
                                Text(dateLabel(line.expense.date) + " · " + line.expense.categorySummary).font(.caption)
                                LabeledContent(tr("付款人", "Paid by", "Dibayar oleh"), value: line.expense.payerLabel)
                                LabeledContent(tr("我的消费", "My spending", "Belanja saya")) { TransactionAmount(cents: line.expense.personal, direction: .outgoing) }
                                if !(line.expense.items ?? []).isEmpty {
                                    DisclosureGroup(tr("物品", "Items", "Item")) { ExpenseItemsBreakdown(entry: line.expense) }
                                }
                                ForEach(line.expense.shares) { share in LabeledContent(share.name, value: money(share.cents)) }
                                LabeledContent(tr("结算前", "Before settlement", "Sebelum penyelesaian"), value: money(abs(line.before)))
                                LabeledContent(settledDebtLabel(line.applied), value: money(abs(line.applied)))
                                LabeledContent(tr("本次结算后尚欠", "Outstanding after this settlement", "Baki selepas penyelesaian ini"), value: money(abs(line.before - line.applied)))
                            }.font(.subheadline).padding(.vertical, 6)
                        }
                    }
                } footer: {
                    Text(record.transfer == 0 ? tr("仅抵扣欠款，我的账户无收支", "Debts offset only · no account movement", "Hanya tolakan hutang · tiada aliran akaun")
                         : tr("结算不是消费或收入。原始消费保留。", "A settlement is neither spending nor income. Original expenses stay.", "Penyelesaian bukan belanja atau pendapatan. Belanja asal kekal."))
                }
                if record.active {
                    Section {
                        Button(tr("撤销此结算", "Undo this settlement", "Batalkan penyelesaian ini"), role: .destructive) { undo = true }
                            .confirmationDialog(tr("撤销此结算？", "Undo this settlement?", "Batalkan penyelesaian ini?"), isPresented: $undo, titleVisibility: .visible) {
                                Button(tr("确认撤销", "Confirm undo", "Sahkan pembatalan"), role: .destructive) { model.perform(key: "settlement-" + id, action: { [id] in try $0.undoSettlement(id: id) }, completion: { _ in model.showSaved(moment: .returned) }) }
                            } message: {
                                Text(tr("欠款会恢复，原消费不变。银行付款会回到待确认，不会重复记账。", "The debts come back; spending stays as it is. The bank payment returns to review and is never recorded twice.", "Hutang dipulihkan; belanja kekal. Bayaran bank kembali untuk semakan dan tidak direkod dua kali."))
                            }
                    }
                }
                if let payment = record.convertedPayment {
                    Section {
                        DisclosureGroup(tr("已转为结算的自动付款", "Automatic payment converted to settlement", "Bayaran automatik ditukar kepada penyelesaian")) {
                            Text(payment.merchant + " · " + money(payment.cents))
                            Text(dateLabel(payment.date) + " · " + sourceLabel(payment.source))
                            if let note = payment.note { Text(note) }
                            Text(tr("此资料仅为审计保留，不计入消费。", "Kept for audit only; excluded from spending.", "Disimpan untuk audit sahaja; dikecualikan daripada belanja."))
                        }
                    }
                }
            } else { IslandEmptyState(title: tr("记录不存在", "Record not found", "Rekod tidak ditemui"), mood: .sad).listRowBackground(Color.clear) }
        }.yuejiListSurface().navigationTitle(tr("结算详情", "Settlement details", "Butiran penyelesaian")).navigationBarTitleDisplayMode(.inline)
    }
}

struct SettlementPaymentLinkView: View {
    @Environment(\.locale) private var uiLocale
    @EnvironmentObject var model: LedgerModel
    @Environment(\.dismiss) private var dismiss
    let settlementID: String
    var initialNoticeID: String? = nil
    @State private var selectedID: String?
    @State private var distinct = false
    @State private var saving = false
    @State private var error: String?
    private var record: FriendSettlement? { model.settlement(id: settlementID) }
    private var candidates: [TNGNotice] {
        guard let record else { return [] }
        return model.ledger.tngNotices.filter {
            $0.settlementID == nil && $0.resolution == nil && $0.cents == abs(record.transfer)
            && ["pending", "transfer", "recorded"].contains($0.status)
            && (record.transfer > 0 ? $0.kind == "incoming" : ["payment", "transfer"].contains($0.kind))
        }.sorted { $0.date > $1.date }
    }
    private func row(_ notice: TNGNotice) -> some View {
        let on: Bool = selectedID == notice.id
        let incoming: Bool = notice.accountDirection == .incoming
        let party: String = (notice.party ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let source: String = sourceLabel(notice.provider)
        var parts: [String] = party.isEmpty ? [] : [source]
        parts.append(recordDay(notice.date))
        if let time = recordTime(notice.date) { parts.append(time) }
        let facts: String = parts.joined(separator: " · ")
        return Button { selectedID = notice.id; distinct = false } label: {
            HStack(spacing: 12) {
                ChoiceTick(on: on)
                RecordRow(symbol: incoming ? "arrow.down.left" : "arrow.up.right", color: incoming ? IncomeStyle.tint : IslandPalette.coral, title: party.isEmpty ? source : party) {
                    TransactionAmount(cents: notice.cents ?? 0, direction: notice.accountDirection)
                } details: {
                    Text(facts).font(.footnote).foregroundStyle(.secondary)
                    if let reference = notice.bankReference { Text(reference).font(.footnote).foregroundStyle(.secondary) }
                }
            }
            .contentShape(Rectangle())
        }
        .rowInk()
        .accessibilityAddTraits(on ? .isSelected : [])
    }
    var body: some View {
        let _ = uiLocale.identifier
        Form {
            if candidates.isEmpty {
                IslandEmptyState(title: tr("没有可关联的付款", "No eligible payment yet", "Belum ada bayaran layak"),
                                 message: tr("可稍后从银行通知详情关联。", "Link it later from the bank notification details.", "Pautkan kemudian daripada butiran notifikasi bank."))
                    .listRowBackground(Color.clear)
            } else {
                Section {
                    ForEach(candidates) { notice in row(notice) }
                } footer: {
                    FootNote(tr("相同金额不代表同一笔付款。请核对日期、方向、银行参考编号和交易对象后确认。", "An identical amount does not identify a payment. Check the date, direction, bank reference and counterparty before confirming.", "Amaun sama tidak mengenal pasti bayaran. Semak tarikh, arah, rujukan bank dan pihak transaksi sebelum mengesahkan."))
                }
            }
            if let notice = candidates.first(where: { $0.id == selectedID }) {
                Section {
                    Text(notice.body).textSelection(.enabled)
                    if notice.possibleDuplicate { Toggle(tr("已核对，确认为独立付款", "Checked: this is a distinct payment", "Disemak: ini bayaran berasingan"), isOn: $distinct) }
                } header: {
                    Text(tr("核对付款", "Review payment", "Semak bayaran"))
                } footer: {
                    if notice.expenseID != nil {
                        Text(tr("这笔付款之前自动记成了消费。确认后会改成结算，那笔消费会移除。", "This payment was recorded as spending. Confirming turns it into a settlement and removes that spending.", "Bayaran ini direkod sebagai belanja. Pengesahan menukarnya kepada penyelesaian dan membuang belanja itu."))
                    }
                }
                Section {
                    Button(tr("确认关联", "Confirm link", "Sahkan pautan")) {
                        guard !saving else { return }
                        let recordID = settlementID, noticeID = notice.id, checked = distinct
                        saving = true
                        Task {
                            defer { saving = false }
                            do {
                                try await model.mutate { try $0.linkSettlementPayment(settlementID: recordID, noticeID: noticeID, distinctConfirmed: checked) }
                                model.showSaved(); dismiss()
                            } catch { self.error = error.localizedDescription }
                        }
                    }
                        .buttonStyle(LedgerPrimaryActionStyle()).disabled(saving || (notice.possibleDuplicate && !distinct))
                        .pageRow(top: 3, bottom: 3)
                }
            }
        }.yuejiListSurface().disabled(saving).interactiveDismissDisabled(saving).navigationTitle(tr("关联结算付款", "Link settlement payment", "Pautkan bayaran penyelesaian")).navigationBarTitleDisplayMode(.inline)
            .onAppear { if selectedID == nil { selectedID = initialNoticeID } }
            .alert(tr("无法关联", "Unable to link", "Tidak dapat memautkan"), isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) { Button("OK") {} } message: { Text(error ?? "") }
    }
}

struct NoticeSettlementFriendView: View {
    @EnvironmentObject private var model: LedgerModel
    let noticeID: String
    private var friends: [FriendBalance] {
        let incoming = model.notice(id: noticeID)?.kind == "incoming"
        return model.friends.filter { incoming ? $0.owed > $0.payable : $0.payable > $0.owed }
    }
    var body: some View {
        List {
            ForEach(friends) { friend in
                NavigationLink { NoticeNetSettlementView(noticeID: noticeID, friend: friend.id) } label: { FriendBalanceRow(friend: friend) }
            }
            if friends.isEmpty {
                IslandEmptyState(title: tr("没有可结算的欠款", "No debts to settle", "Tiada hutang untuk diselesaikan"),
                                 message: tr("请先记录原账目及分账。", "Record the original entries and shares first.", "Rekod transaksi asal dan bahagian dahulu."))
                    .listRowBackground(Color.clear)
            }
        }.yuejiListSurface().navigationTitle(tr("选择对象", "Choose a friend", "Pilih rakan"))
    }
}

struct NoticeNetSettlementView: View {
    @EnvironmentObject private var model: LedgerModel
    let noticeID: String
    let friend: String
    @State private var distinct = false
    @State private var error: String?
    @State private var savedID: String?
    @State private var acceptRounding = false
    private var rounding: Int { model.ledger.noticeSettlementRounding(noticeID: noticeID, friend: friend) }
    private var plan: SettlementPlan? {
        try? model.ledger.noticeSettlementPlan(noticeID: noticeID, friend: friend, roundingCents: rounding)
    }
    private var planError: String {
        do { _ = try model.ledger.noticeSettlementPlan(noticeID: noticeID, friend: friend); return "" }
        catch { return error.localizedDescription }
    }
    var body: some View {
        Group {
            if let savedID { SettlementDetailView(id: savedID, celebrateConfirmation: true) }
            else {
                Form {
                    if let plan {
                        Section {
                            PageHeadline(title: settlementDirection(plan.transfer, name: plan.name), cents: abs(plan.transfer) + rounding) {
                                Text(dateLabel(plan.date)).font(.subheadline).foregroundStyle(.secondary)
                            }
                            .pageRow(top: 18, bottom: 12)
                        }.listSectionSpacing(8)
                        if let notice = model.notice(id: noticeID) { NoticeAccountSection(notice: notice) }
                        let duplicate: Bool = model.notice(id: noticeID)?.possibleDuplicate == true
                        if rounding > 0 || duplicate {
                            Section {
                                if rounding > 0 {
                                    LabeledContent(tr("用于结清欠款", "Applied to debt", "Digunakan untuk hutang"), value: money(abs(plan.transfer)))
                                    LabeledContent(tr("尾差", "Rounding", "Pembundaran"), value: money(rounding))
                                    Toggle(tr("确认差额作为尾差", "Accept the difference as rounding", "Terima perbezaan sebagai pembundaran"), isOn: $acceptRounding)
                                }
                                if duplicate {
                                    Toggle(tr("已核对，这是另一笔真实交易", "Checked: this is a separate real transaction", "Disemak: ini transaksi sebenar yang berasingan"), isOn: $distinct)
                                }
                            }
                        }
                        Section { Button(tr("确认净结算", "Confirm net settlement", "Sahkan penyelesaian bersih")) {
                            let distinctConfirmed = distinct
                            let confirmedRounding = acceptRounding ? rounding : 0
                            model.perform(key: "notice-" + noticeID, action: { ledger in
                                try ledger.confirmNoticeNetSettlement(noticeID: noticeID, plan: plan, distinctConfirmed: distinctConfirmed, roundingCents: confirmedRounding)
                            }, completion: { savedID = $0 }, failure: { error = $0.localizedDescription })
                        }.buttonStyle(LedgerPrimaryActionStyle())
                            .disabled(model.isWorking("notice-" + noticeID) || (rounding > 0 && !acceptRounding) || model.notice(id: noticeID)?.bankAccountID == nil || (duplicate && !distinct))
                            .pageRow(top: 3, bottom: 3)
                        }
                        Section(tr("怎么算出来的", "How it adds up", "Cara pengiraan")) {
                            LabeledContent(tr("对方欠我", "They owe me", "Mereka berhutang kepada saya"), value: money(plan.receivable))
                            LabeledContent(tr("我欠对方", "I owe them", "Saya berhutang kepada mereka"), value: money(plan.payable))
                            LabeledContent(tr("剩余欠款", "Remaining debt", "Baki hutang"), value: money(abs(plan.fullNet - plan.transfer)))
                        }
                        Section(tr("结算明细", "Settlement details", "Butiran penyelesaian")) {
                            ForEach(plan.lines) { line in SettlementLineRow(line: line) }
                        }
                    } else {
                        if let notice = model.notice(id: noticeID) { NoticeHeadline(notice: notice); NoticeAccountSection(notice: notice) }
                        Section { Text(planError).foregroundStyle(.secondary) }
                    }
                }.yuejiListSurface()
            }
        }.navigationTitle(tr("净额结算", "Net settlement", "Penyelesaian bersih"))
            .onChange(of: plan) { _, _ in acceptRounding = false }
            .navigationBarTitleDisplayMode(.inline)
            .alert(tr("无法保存", "Unable to save", "Tidak dapat menyimpan"), isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) { Button("OK") {} } message: { Text(error ?? "") }
    }
}

struct SettlementNoticeSection: View {
    @Environment(\.locale) private var uiLocale
    @EnvironmentObject var model: LedgerModel
    let notice: TNGNotice
    var body: some View {
        let _ = uiLocale.identifier
        if let id = notice.settlementID {
            Section {
                NavigationLink { SettlementDetailView(id: id) } label: {
                    IslandRowLabel(title: tr("查看结算与原账目", "View settlement and expenses", "Lihat penyelesaian dan belanja"), symbol: "checkmark", color: IslandPalette.mint)
                }
            }
        } else if ["pending", "transfer", "recorded"].contains(notice.status), notice.resolution == nil {
            Section {
                if ["incoming", "payment", "transfer"].contains(notice.kind) {
                    NavigationLink { NoticeSettlementFriendView(noticeID: notice.id) } label: {
                        IslandRowLabel(title: tr("还款 / 净结算", "Repayment / net settlement", "Bayaran balik / penyelesaian bersih"), symbol: "checkmark", color: IslandPalette.mint)
                    }
                }
                if ["payment", "transfer"].contains(notice.kind) {
                    NavigationLink { RefundFriendPaymentView(initialNoticeID: notice.id) } label: {
                        IslandRowLabel(title: tr("退钱给对方", "Return money to a friend", "Pulangkan wang kepada rakan"), symbol: "arrow.uturn.backward", color: IslandPalette.lagoon)
                    }
                }
                NavigationLink {
                    List {
                        ForEach(model.ledger.settlements.filter { $0.active && $0.paymentNoticeID == nil && $0.transfer != 0 && abs($0.transfer) == notice.cents && ($0.transfer > 0 ? notice.kind == "incoming" : ["payment", "transfer"].contains(notice.kind)) }) { record in
                            NavigationLink { SettlementPaymentLinkView(settlementID: record.id, initialNoticeID: notice.id) } label: { SettlementRecordRow(record: record, named: true) }
                        }
                        Text(tr("先在朋友页面预览并确认结算，再手动选择付款。", "Review and confirm a settlement on the friend's page first, then select its payment manually.", "Semak dan sahkan penyelesaian di halaman rakan dahulu, kemudian pilih bayaran secara manual.")).font(.footnote).foregroundStyle(.secondary)
                    }.yuejiListSurface().navigationTitle(tr("选择结算", "Choose settlement", "Pilih penyelesaian"))
                } label: {
                    IslandRowLabel(title: tr("关联已有结算", "Link an existing settlement", "Pautkan penyelesaian sedia ada"), symbol: "link", color: IslandPalette.sky)
                }
            }
        }
    }
}
