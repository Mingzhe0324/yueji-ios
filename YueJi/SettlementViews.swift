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
                Section {
                    LabeledContent(tr("实际到账", "Actual receipt", "Penerimaan sebenar"), value: money(notice.cents ?? 0))
                    Text(notice.party ?? notice.provider)
                    if notice.bankAccountID == nil {
                        Text(tr("请先返回选择到账账户。", "Go back and choose the receiving account first.", "Kembali dan pilih akaun penerimaan dahulu.")).foregroundStyle(.orange)
                    }
                }
                if let parts = notice.receiptParts {
                    ForEach(parts) { part in
                        Section(receiptPurposeLabel(part.purpose)) {
                            LabeledContent(part.person.isEmpty ? receiptPurposeLabel(part.purpose) : part.person, value: money(part.cents))
                            if let expenseID = part.expenseID, let entry = model.expense(id: expenseID) {
                                NavigationLink(entry.displayName) { ExpenseDetailView(id: expenseID, embeddedInNavigation: true) }
                            }
                            if part.purpose == "credit" {
                                LabeledContent(tr("可退或抵扣余额", "Available credit", "Baki tersedia"), value: money(notice.creditRemaining(part)))
                                if notice.creditRemaining(part) > 0 {
                                    NavigationLink(tr("使用 / 退回余额", "Apply / return credit", "Guna / pulangkan baki")) {
                                        ReceiptCreditUseView(receiptID: notice.id, partID: part.id)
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
                        Button(tr("添加用途", "Add purpose", "Tambah tujuan")) { drafts.append(ReceiptPartDraft()) }
                    }
                    Section {
                        LabeledContent(tr("已分配", "Allocated", "Diagihkan"), value: money(total))
                        LabeledContent(tr("尚未分配", "Unallocated", "Belum diagih"), value: money((notice.cents ?? 0) - total))
                        DatePicker(tr("到账日期", "Received date", "Tarikh diterima"), selection: $date, in: ...Date())
                        if notice.possibleDuplicate {
                            Toggle(tr("已核对，确实是另一笔收款", "Checked: this is a separate receipt", "Disemak: penerimaan berasingan"), isOn: $distinct)
                        }
                    } footer: {
                        Text(tr("账户只入账一次。多收款不会计作收入，可稍后退回或抵扣。", "Credited once. Excess is not income; return it or apply it later.", "Dikreditkan sekali. Lebihan bukan pendapatan; pulangkan atau guna kemudian."))
                    }
                }
            }
        }.yuejiListSurface()
            .navigationTitle(tr("收款分配", "Allocate receipt", "Agih penerimaan"))
            .safeAreaInset(edge: .bottom) {
                if let notice, notice.status == "pending" {
                    Button(tr("核对并确认", "Review and confirm", "Semak dan sahkan")) { confirming = true }
                        .buttonStyle(LedgerPrimaryActionStyle()).padding()
                        .disabled(notice.bankAccountID == nil || drafts.isEmpty || total != notice.cents || model.isWorking(workKey) || (notice.possibleDuplicate && !distinct))
                }
            }
            .confirmationDialog(tr("按以上用途分配这笔收款？", "Allocate this receipt as shown?", "Agih penerimaan seperti ditunjukkan?"), isPresented: $confirming, titleVisibility: .visible) {
                Button(tr("确认分配", "Confirm allocations", "Sahkan agihan")) {
                    let drafts = drafts, date = date, distinct = distinct
                    model.perform(key: workKey, action: { ledger in
                        try ledger.allocateReceipt(id: noticeID, parts: drafts.map { try $0.part() }, date: date, distinct: distinct)
                    })
                }
            }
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
            TextField("MYR", text: $draft.amount).keyboardType(.decimalPad)
            if ["repayment", "credit"].contains(draft.purpose) {
                TextField(tr("对象姓名", "Person's name", "Nama individu"), text: $draft.person)
                if !model.friends.isEmpty {
                    Menu(tr("选择已有对象", "Choose a person", "Pilih individu")) {
                        ForEach(model.friends) { person in Button(person.name) { draft.person = person.name; draft.expenseID = "" } }
                    }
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
                        if paymentID.isEmpty { BankAccountPicker(selection: $accountID) }
                    }
                    TextField("MYR", text: $amount).keyboardType(.decimalPad).disabled(mode == "return" && !paymentID.isEmpty)
                    DatePicker(tr("日期", "Date", "Tarikh"), selection: $date, in: notice.date...max(notice.date, Date()))
                        .disabled(mode == "return" && !paymentID.isEmpty)
                }
            }
        }.yuejiListSurface().navigationTitle(tr("使用余额", "Use credit", "Guna baki"))
            .safeAreaInset(edge: .bottom) {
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
                }.buttonStyle(LedgerPrimaryActionStyle()).padding().disabled(model.isWorking(workKey))
            }
            .onChange(of: paymentID) { _, id in
                if let payment = model.notice(id: id) { amount = String(format: "%.2f", Double(payment.cents ?? 0) / 100); date = payment.date }
            }
            .onAppear { if !initialized, let notice, let part { initialized = true; amount = String(format: "%.2f", Double(notice.creditRemaining(part)) / 100) } }
    }
}

struct ReceiptCreditList: View {
    @EnvironmentObject private var model: LedgerModel
    var body: some View {
        List {
            ForEach(model.ledger.tngNotices.filter { notice in (notice.receiptParts ?? []).contains { $0.purpose == "credit" && notice.creditRemaining($0) > 0 } }) { notice in
                NavigationLink { ReceiptAllocationView(noticeID: notice.id) } label: {
                    VStack(alignment: .leading) {
                        ForEach((notice.receiptParts ?? []).filter { $0.purpose == "credit" && notice.creditRemaining($0) > 0 }) { part in
                            LabeledContent(part.person, value: money(notice.creditRemaining(part)))
                        }
                        Text(dateLabel(notice.date)).font(.caption).foregroundStyle(.secondary)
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
    @ViewBuilder let amount: () -> Amount
    init(selection: Binding<String>, showsType: Bool = true, @ViewBuilder amount: @escaping () -> Amount) {
        _selection = selection
        self.showsType = showsType
        self.amount = amount
    }
    var body: some View {
        let _ = uiLocale.identifier
        Section {
            if showsType { EntryTypeMenu(selection: $selection).pageRow(top: 3, bottom: 0) }
            amount().pageRow(top: 0, bottom: 12)
        }
    }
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
    var body: some View {
        if let savedID {
            if entryType == "refund" { FinancialNoticeReviewView(id: savedID, initialPurpose: "refund") }
            else { TNGIncomingView(id: savedID, initialPurpose: entryType == "receipt" ? "" : entryType) }
        }
        else {
            Form {
                ManualEntryTypeSection(selection: $entryType) {
                    EntryAmountRow(amount: amount, currency: "MYR", tint: IncomeStyle.tint) {
                        TextField("0.00", text: $amount).keyboardType(.decimalPad)
                            .accessibilityLabel(tr("金额", "Amount", "Amaun"))
                    }
                }
                Section {
                    TextField(tr("转账人", "Sender", "Pengirim"), text: $sender)
                    BankAccountPicker(selection: $accountID)
                    DatePicker(tr("到账日期", "Received date", "Tarikh diterima"), selection: $date, in: ...Date())
                } footer: {
                    Text(tr("下一步核对用途及关联账目。", "Next, review the purpose and linked entries.", "Seterusnya semak tujuan dan rekod berkaitan."))
                }
                Button(tr("下一步：确认用途", "Next: confirm purpose", "Seterusnya: sahkan tujuan")) {
                    guard let accountID else { return }
                    let draftID = draftID, sender = sender, amount = amount, date = date
                    model.perform(key: "manual-receipt-" + draftID, action: { ledger in
                        try ledger.addManualReceipt(id: draftID, sender: sender, cents: toCents(amount), date: date, accountID: accountID)
                    }, completion: { savedID = $0 })
                }.buttonStyle(LedgerPrimaryActionStyle())
                    .disabled(accountID == nil || sender.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || (try? toCents(amount)) == nil || model.isWorking("manual-receipt-" + draftID))
            }.yuejiListSurface().navigationTitle(EntryPurpose(rawValue: entryType)?.label ?? tr("别人转账给我", "Money received", "Wang diterima"))
                .onAppear { if !initialized { date = min(initialDate, Date()); initialized = true } }
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("取消", "Cancel", "Batal"), systemImage: "xmark") { dismiss() } } }
        }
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
    private var workKey: String { notice.map { "notice-" + $0.id } ?? original.map { "loan-" + $0.id } ?? "new-loan" }
    var body: some View {
        Form {
            ManualEntryTypeSection(selection: $entryType, showsType: showsTypePicker) {
                EntryAmountRow(amount: amount, currency: "MYR") {
                    TextField("0.00", text: $amount).keyboardType(.decimalPad).accessibilityIdentifier("loan.amount")
                        .accessibilityLabel(tr("金额", "Amount", "Amaun"))
                }
            }
            Section {
                TextField(tr("借款人", "Borrower", "Peminjam"), text: $borrower)
                    .accessibilityIdentifier("loan.borrower")
                if !model.friends.isEmpty {
                    Menu(tr("选择已有朋友", "Choose existing friend", "Pilih rakan sedia ada")) {
                        ForEach(model.friends) { friend in Button(friend.name) { borrower = friend.name } }
                    }
                }
                DatePicker(tr("日期", "Date", "Tarikh"), selection: $date, in: ...Date())
                BankAccountPicker(selection: $accountID)
            } footer: {
                Text(tr("扣除付款账户余额，记为对方欠款，不计消费。", "Deducts from the payment account and tracks money owed to you, without counting as spending.", "Tolak daripada akaun bayaran dan rekod hutang kepada anda, bukan belanja."))
            }
            if notice?.possibleDuplicate == true {
                Toggle(tr("已核对，这是另一笔真实交易", "Checked: this is a separate real transaction", "Disemak: ini transaksi sebenar yang berasingan"), isOn: $distinct)
            }
        }.yuejiListSurface().navigationTitle(tr("借钱给人", "Lend money", "Pinjamkan wang"))
            .navigationBarTitleDisplayMode(.inline)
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
                    Button(tr("保存", "Save", "Simpan"), systemImage: "checkmark") { save() }
                        .disabled(borrower.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || (try? toCents(amount)) == nil || (notice?.possibleDuplicate == true && !distinct) || model.isWorking(workKey))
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
        }, completion: { id in model.highlightSavedExpense(id); onSaved?(); dismiss() }, failure: { error = $0.localizedDescription })
    }
}

private enum ManualSettlementMode: String, CaseIterable {
    case received, paid, net
    var direction: AccountDirection { self == .received ? .incoming : (self == .paid ? .outgoing : .neutral) }
    var label: String {
        switch self {
        case .received: return tr("对方还给我", "A friend repaid me", "Rakan membayar balik kepada saya")
        case .paid: return tr("我还给对方", "I repaid a friend", "Saya membayar balik kepada rakan")
        case .net: return tr("双方抵扣 / 净额结算", "Offset / net settlement", "Tolakan / penyelesaian bersih")
        }
    }
}

struct ManualSettlementEntryView: View {
    @Environment(\.locale) private var uiLocale
    @EnvironmentObject var model: LedgerModel
    @Environment(\.dismiss) private var dismiss
    @Binding var entryType: String
    let initialDate: Date
    @State private var mode: ManualSettlementMode = .paid
    @State private var friend = ""
    private var friends: [FriendBalance] {
        model.friends.filter {
            mode == .received ? $0.owed > 0 : (mode == .paid ? $0.payable > 0 : $0.owed > 0 || $0.payable > 0)
        }
    }
    var body: some View {
        let _ = uiLocale.identifier
        Form {
            ManualEntryTypeSection(selection: $entryType)
            Section {
                Picker(tr("付款方向", "Payment direction", "Arah bayaran"), selection: $mode) {
                    ForEach(ManualSettlementMode.allCases.filter { $0 != .received }, id: \.self) { Text($0.label).tag($0) }
                }
                Picker(tr("对象", "Person", "Individu"), selection: $friend) {
                    Text(tr("请选择对象", "Choose a friend", "Pilih rakan")).tag("")
                    ForEach(friends) { Text($0.name).tag($0.id) }
                }
                if friends.isEmpty {
                    Text(tr("此方向没有未结欠款。请先记录原消费及分账。", "No outstanding debts in this direction. Record the original purchase and shares first.", "Tiada hutang belum selesai dalam arah ini. Rekod pembelian asal dan bahagian dahulu.")).foregroundStyle(.secondary)
                }
            } footer: {
                Text(tr("还款只减少欠款，不增加收入或消费。下一步选择原账目、金额和日期，再核对并确认。", "Repayments reduce debt without adding income or spending. Next, select original items, amount and date, then review and confirm.", "Bayaran balik mengurangkan hutang tanpa menambah pendapatan atau belanja. Seterusnya pilih rekod asal, amaun dan tarikh, kemudian semak dan sahkan."))
            }
            Section {
                NavigationLink(tr("选择欠款", "Select debts", "Pilih hutang")) {
                    SettlementSelectionView(friend: friend, repaymentDirection: mode.direction, initialDate: initialDate)
                }.disabled(!friends.contains(where: { $0.id == friend }))
            }
        }.yuejiListSurface().navigationTitle(EntryPurpose.settlement.label).navigationBarTitleDisplayMode(.inline)
            .onChange(of: mode) { _, _ in friend = "" }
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
    @State private var followUp: Date?
    @State private var followUpFailed = false
    @State private var celebrate = 0
    @State private var wasSettled: Bool?
    @State private var visible = false
    private enum FriendRoute: Hashable { case settle, repayment, statement }
    private var isSettled: Bool {
        for friend in model.friends where friend.id == key { return friend.owed == 0 && friend.payable == 0 }
        return false
    }
    private var settledMessage: String {
        var name: String = key
        for friend in model.friends where friend.id == key { name = friend.name }
        return tr("和 \(name) 已经结清", LocalizedPhrase("All settled with \(name)"), "Selesai dengan \(name)")
    }
    /// Celebrates once when the balance reaches zero: right away if it happens here, or on coming back from settling.
    private func checkSettled() {
        let now: Bool = isSettled
        if let was = wasSettled, !was, now { celebrate += 1 }
        wasSettled = now
    }
    private var items: [FriendDebtItem] { model.debts(friend: key) }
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
                    VStack(spacing: 8) {
                        IslandAvatar(name: friend.name, settled: settled, size: 84)
                            .accessibilityHidden(true)
                        Text(friend.name).font(.title.bold())
                        Text(settled ? tr("已结清", "Settled", "Selesai") : settlementDirection(net, name: friend.name) + " · " + money(abs(net)))
                            .font(.subheadline).foregroundStyle(.secondary)
                            .ledgerAmountMotion(net)
                        QuickActionBar {
                            QuickActionButton(title: tr("结算", "Settle", "Selesaikan"), symbol: "arrow.left.arrow.right") {
                                route = .settle
                            }.disabled(settled).guideTarget("friend.repay")
                            QuickActionButton(title: tr("记录还款", "Repayment", "Bayaran balik"), symbol: "checklist", tint: IslandPalette.mint) {
                                route = .repayment
                            }.disabled(friend.owed == 0)
                            QuickActionButton(title: tr("分享账单", "Statement", "Penyata"), symbol: "square.and.arrow.up", tint: IslandPalette.lavender) {
                                route = .statement
                            }
                        }.padding(.top, 8)
                    }
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
                    .listRowBackground(Color.clear)
                }
                // The line under the name already says who owes what; only debts both ways need their two sides.
                if friend.owed > 0 && friend.payable > 0 {
                    Section(tr("余额", "Balance", "Baki")) {
                        LabeledContent(tr("对方欠我", "They owe me", "Mereka berhutang kepada saya")) { AnimatedMoney(cents: friend.owed) }
                        LabeledContent(tr("我欠对方", "I owe them", "Saya berhutang kepada mereka")) { AnimatedMoney(cents: friend.payable) }
                        LabeledContent(settlementDirection(net, name: friend.name)) { AnimatedMoney(cents: abs(net)) }
                    }
                }
                if net > 0 {
                    Section {
                        if let days = overdueDays {
                            Label(tr("最早一笔已等 \(days) 天", LocalizedPhrase("The oldest amount has waited \(days) days"), "Amaun paling lama sudah menunggu \(days) hari"), systemImage: "clock.badge.exclamationmark")
                                .foregroundStyle(.orange)
                        }
                        Button {
                            reminder = FriendReminder(text: FriendTools.reminder(model.ledger, friend: key, name: friend.name, payTo: PaymentDetails.payTo))
                        } label: { Label(tr("发送还款提醒", "Send a reminder", "Hantar peringatan"), systemImage: "bubble.left.and.text.bubble.right") }
                            .guideTarget("friend.remind")
                        Button { showingQR = true } label: { Label(tr("显示我的收款码", "Show my DuitNow QR", "Tunjuk QR DuitNow saya"), systemImage: "qrcode") }
                        if let followUp {
                            HStack {
                                Label(tr("跟进：", "Follow-up: ", "Susulan: ") + dateLabel(followUp, time: true), systemImage: "bell.badge")
                                Spacer(minLength: 8)
                                Button(tr("取消", "Cancel", "Batal")) {
                                    FriendFollowUp.cancel(key)
                                    self.followUp = nil
                                }.buttonStyle(.borderless)
                            }
                        } else {
                            Button { scheduleFollowUp(name: friend.name, amount: net) } label: {
                                Label(tr("3 天后提醒我跟进", "Remind me to follow up in 3 days", "Ingatkan saya susul dalam 3 hari"), systemImage: "bell")
                            }
                        }
                    } header: {
                        Text(tr("收回欠款", "Get paid back", "Dapatkan bayaran balik"))
                    } footer: {
                        Text(tr("提醒会列出每一笔欠款，并附上你的转账资料。", "The reminder lists each amount and adds your transfer details.", "Peringatan menyenaraikan setiap amaun dan butiran pindahan anda."))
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
                Section(tr("原始账目", "Original expenses", "Belanja asal")) {
                    ForEach(items) { item in
                        NavigationLink {
                            ExpenseDetailView(id: item.expense.id, embeddedInNavigation: true).yuejiZoom(id: item.id, namespace: expenseTransition)
                        } label: { FriendDebtRow(item: item) }
                            .yuejiZoomSource(id: item.id, namespace: expenseTransition)
                    }
                }
                Section(tr("结算记录", "Settlements", "Penyelesaian")) {
                    ForEach(model.settlements(friend: key)) { record in
                        NavigationLink { SettlementDetailView(id: record.id) } label: {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(settlementDirection(record.transfer, name: record.name))
                                TransactionAmount(cents: abs(record.transfer), direction: record.accountDirection)
                                Text(dateLabel(record.date) + (record.active ? "" : tr(" · 已撤销", " · Undone", " · Dibatalkan"))).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                Section {
                    NavigationLink(tr("消费概览 · 花在哪里", "Spending overview · by category", "Ringkasan belanja · mengikut kategori")) { FriendSpendingView(friend: key) }
                }
            }
        }.yuejiListSurface().navigationTitle(tr("朋友余额", "Friend balance", "Baki rakan")).navigationBarTitleDisplayMode(.inline)
            .navigationDestination(item: $route) { route in
                switch route {
                case .settle: SettlementSelectionView(friend: key)
                case .repayment: SettlementSelectionView(friend: key, repaymentDirection: .incoming)
                case .statement: FriendStatementView(key: key)
                }
            }
            .sheet(item: $reminder) { item in ActivityShareSheet(items: [item.text]).presentationDetents([.medium, .large]) }
            .sheet(isPresented: $showingQR) { PaymentQRView(amount: netOwed) }
            .task(id: key) {
                guard !model.isPreview else { return }
                followUp = await FriendFollowUp.pending(key)
            }
            .celebration(trigger: celebrate, message: settledMessage)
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
                Text(tr("请在 iPhone 设置里允许 YueJi 发送通知。", "Allow notifications for YueJi in iPhone Settings.", "Benarkan pemberitahuan untuk YueJi dalam Tetapan iPhone."))
            }
    }
}

struct FriendDebtRow: View {
    @Environment(\.locale) private var uiLocale
    let item: FriendDebtItem
    var body: some View {
        let _ = uiLocale.identifier
        VStack(alignment: .leading, spacing: 5) {
            Text(item.expense.displayName).font(.headline)
            if let preview = item.expense.itemPreview {
                Text(preview.names + (preview.remaining > 0 ? " · " + preview.moreLabel : ""))
                    .font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
            }
            Text(dateLabel(item.expense.date) + " · " + item.expense.categorySummary).font(.caption).foregroundStyle(.secondary)
            Text(tr("付款人：", "Paid by: ", "Dibayar oleh: ") + item.expense.payerLabel).font(.caption)
            Text(item.balance == 0 ? tr("已结清", "Settled", "Selesai") :
                 (item.balance > 0 ? tr("对方欠我：", "They owe me: ", "Mereka berhutang: ") : tr("我欠对方：", "I owe them: ", "Saya berhutang: ")) + money(abs(item.balance)))
                .font(.subheadline).monospacedDigit()
        }.padding(.vertical, 4)
    }
}

struct SplitHistoryView: View {
    @Environment(\.locale) private var uiLocale
    @EnvironmentObject var model: LedgerModel
    @Namespace private var expenseTransition
    @State private var settled = false
    @State private var target: RepayTarget?
    @State private var undo: (String, String, String, Bool)?
    var body: some View {
        let _ = uiLocale.identifier
        List {
            Picker(tr("显示", "Show", "Papar"), selection: $settled) {
                Text(tr("未结清", "Outstanding", "Belum selesai")).tag(false)
                Text(tr("已结清", "Settled", "Selesai")).tag(true)
            }.pickerStyle(.segmented)
            ForEach(model.debts.filter { ($0.balance == 0) == settled }) { item in
                Section {
                    NavigationLink {
                        ExpenseDetailView(id: item.expense.id, embeddedInNavigation: true).yuejiZoom(id: item.id, namespace: expenseTransition)
                    } label: { FriendDebtRow(item: item) }
                        .yuejiZoomSource(id: item.id, namespace: expenseTransition)
                    NavigationLink(tr("朋友余额 / 净额结算", "Friend balance / net settlement", "Baki rakan / penyelesaian bersih")) { FriendDetailView(key: friendKey(item.friend)) }
                    if let share = item.expense.shares.first(where: { $0.id == item.shareID }), item.expense.paidByFriend == nil {
                        if item.balance != 0 {
                            Button(item.balance > 0 ? tr("单笔还款", "Repay this item", "Bayar rekod ini") : tr("退回朋友", "Return to friend", "Pulangkan kepada rakan")) { target = RepayTarget(expense: item.expense, share: share) }
                        }
                        ForEach(share.repayments) { payment in
                            HStack {
                                Text(dateLabel(payment.date))
                                TransactionAmount(cents: payment.cents, direction: .incoming)
                                Spacer()
                                Button(tr("撤销", "Undo", "Batal")) { undo = (item.expense.id, share.id, payment.id, false) }.buttonStyle(.borderless)
                            }.font(.caption)
                        }
                        ForEach(share.returns ?? []) { payment in
                            HStack {
                                Text(tr("已退回：", "Returned: ", "Dipulangkan: "))
                                TransactionAmount(cents: payment.cents, direction: .outgoing)
                                Spacer()
                                Button(tr("撤销", "Undo", "Batal")) { undo = (item.expense.id, share.id, payment.id, true) }.buttonStyle(.borderless)
                            }.font(.caption)
                        }
                    }
                }
            }
        }.yuejiListSurface().navigationTitle(tr("分账记录", "Split history", "Sejarah pembahagian")).navigationBarTitleDisplayMode(.inline)
            .sheet(item: $target) { target in
                if model.ledger.outstanding(expense: target.expense, share: target.share) < 0 {
                    NavigationStack {
                        RefundFriendPaymentView(expenseID: target.expense.id, shareID: target.share.id)
                            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("关闭", "Close", "Tutup")) { self.target = nil } } }
                    }.ledgerFeedback(modal: true)
                } else { RepaymentView(target: target).ledgerFeedback(modal: true) }
            }
            .confirmationDialog(tr("撤销还款？", "Undo repayment?", "Batalkan bayaran balik?"), isPresented: Binding(get: { undo != nil }, set: { if !$0 { undo = nil } }), titleVisibility: .visible) {
                Button(tr("撤销", "Undo", "Batal"), role: .destructive) {
                    if let (expenseID, shareID, repaymentID, isReturn) = undo {
                        model.change { ledger in
                            if isReturn {
                                if let e = ledger.expenses.firstIndex(where: { $0.id == expenseID }), let s = ledger.expenses[e].shares.firstIndex(where: { $0.id == shareID }) {
                                    ledger.expenses[e].shares[s].returns?.removeAll { $0.id == repaymentID }
                                }
                            } else {
                                try ledger.undoRepayment(expenseID: expenseID, shareID: shareID, repaymentID: repaymentID)
                            }
                        }
                    }
                    undo = nil
                }
            } message: {
                if let id = undo?.2, model.ledger.noticeOfRepayment(id) != nil {
                    Text(tr("这笔还款来自一笔收款。撤销后，整笔收款会回到待确认，由它记下的其他还款也会一并撤销。", "This repayment came from money you received. Undoing it sends that receipt back for review, along with any other repayments it recorded.", "Bayaran balik ini datang daripada wang yang diterima. Pembatalan menghantar penerimaan itu kembali untuk semakan, bersama bayaran balik lain yang direkodkannya."))
                }
            }
    }
}

struct SettlementSelectionView: View {
    @Environment(\.locale) private var uiLocale
    @EnvironmentObject var model: LedgerModel
    let friend: String
    var repaymentDirection: AccountDirection = .neutral
    var initialDate: Date = Date()
    @State private var selected = Set<String>()
    @State private var date = Date()
    @State private var partial = false
    @State private var amount = ""
    @State private var plan: SettlementPlan?
    @State private var reviewing = false
    @State private var error: String?
    @State private var initialized = false
    private var items: [FriendDebtItem] {
        model.debts.filter {
            friendKey($0.friend) == friend && $0.balance != 0 &&
            (repaymentDirection == .neutral || (repaymentDirection == .incoming ? $0.balance > 0 : $0.balance < 0))
        }
    }
    private var net: Int { items.filter { selected.contains($0.id) }.reduce(0) { $0 + $1.balance } }
    var body: some View {
        let _ = uiLocale.identifier
        let items = self.items
        Form {
            Section {
                ForEach(items) { item in
                    Toggle(isOn: Binding(get: { selected.contains(item.id) }, set: { value in
                        if value { selected.insert(item.id) } else { selected.remove(item.id) }
                    })) { FriendDebtRow(item: item) }
                }
                if items.isEmpty { Text(tr("没有未结清账目", "No outstanding items", "Tiada rekod belum selesai")) }
            } header: {
                Text(tr("选择未结清账目", "Select outstanding items", "Pilih rekod belum selesai"))
            } footer: { Text(tr("只结算选中的账目。未选中的余额保持不变。", "Only selected items are settled. Unselected balances stay outstanding.", "Hanya rekod dipilih diselesaikan. Baki tidak dipilih kekal tertunggak.")) }
            Section(tr("转账", "Transfer", "Pindahan")) {
                LabeledContent(tr("所选净额", "Selected net balance", "Baki bersih dipilih")) {
                    Text(money(abs(net))).ledgerAmountMotion(net)
                }
                if let name = items.first?.friend { Text(settlementDirection(net, name: name)) }
                if net != 0 {
                    if repaymentDirection == .neutral { Toggle(tr("部分付款", "Partial payment", "Bayaran separa"), isOn: $partial) }
                    if partial || repaymentDirection != .neutral { TextField(tr("实际转账 · MYR", "Actual transfer · MYR", "Pindahan sebenar · MYR"), text: $amount).keyboardType(.decimalPad) }
                }
                DatePicker(tr("结算日期", "Settlement date", "Tarikh penyelesaian"), selection: $date, in: ...Date(), displayedComponents: .date)
            }
            Section {
                Button(tr("预览净额", "Review net amount", "Semak amaun bersih")) {
                    do {
                        let payment: Int
                        if net == 0 { payment = 0 }
                        else if partial || repaymentDirection != .neutral { payment = try nonnegativeCents(amount) }
                        else { payment = abs(net) }
                        if repaymentDirection == .neutral {
                            plan = try model.ledger.settlementPlan(friend: friend, selected: selected, payment: payment, date: date)
                        } else {
                            plan = try model.ledger.repaymentPlan(friend: friend, selected: selected, payment: payment, date: date, direction: repaymentDirection)
                        }
                        reviewing = true
                    } catch { self.error = error.localizedDescription }
                }.disabled(selected.isEmpty)
            }
        }.yuejiListSurface().scrollDismissesKeyboard(.interactively).navigationTitle(tr("结算", "Settle", "Selesaikan")).navigationBarTitleDisplayMode(.inline)
            .onAppear {
                selected.formIntersection(Set(items.map(\.id)))
                if !initialized { date = initialDate; initialized = true }
            }
            .onChange(of: net) { _, value in amount = Currency.input(abs(value), "MYR") }
            .navigationDestination(isPresented: $reviewing) { if let plan { SettlementReviewView(plan: plan) } }
            .alert(tr("请核对", "Please review", "Sila semak"), isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) { Button("OK") {} } message: { Text(error ?? "") }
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
            .yuejiListSurface()
            .navigationTitle(tr("退钱给对方", "Return money to a friend", "Pulangkan wang kepada rakan"))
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
            if !selected.isEmpty { paymentSection }
        }
    }

    private var friendSection: some View {
        Section {
            Picker(tr("对象", "Person", "Individu"), selection: $friend) {
                Text(tr("请选择对象", "Choose a friend", "Pilih rakan")).tag("")
                ForEach(friends) { friend in Text(friend.name).tag(friend.id) }
            }
            ForEach(items) { item in refundRow(item) }
            if friends.isEmpty {
                Text(tr("暂无待退给朋友的款项。先关联商家退款与原账单，并保留朋友原来的还款记录。", "No money is due back to friends. Link the merchant refund to the original purchase and retain the friend's earlier payment.", "Tiada wang perlu dipulangkan. Pautkan bayaran balik peniaga kepada pembelian asal dan kekalkan bayaran rakan terdahulu."))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func refundRow(_ item: FriendDebtItem) -> some View {
        Toggle(isOn: selectionBinding(for: item.id)) {
            LabeledContent(item.expense.displayName, value: money(-item.balance))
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
            reviewAction
        } footer: {
            Text(tr("原收款保留。退钱后扣减付款账户和待退余额，不计消费。", "The original receipt stays. Returning money reduces the payment account and amount due back, without counting as spending.", "Penerimaan asal kekal. Pulangan mengurangkan akaun bayaran dan baki pulangan, bukan belanja."))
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
            TextField(tr("已退金额 · MYR", "Amount returned · MYR", "Amaun dipulangkan · MYR"), text: $amount)
                .keyboardType(.decimalPad)
            DatePicker(tr("付款日期", "Payment date", "Tarikh bayaran"), selection: $date, in: ...Date(), displayedComponents: .date)
        }
    }

    @ViewBuilder private var reviewAction: some View {
        Button(tr("核对并确认", "Review and confirm", "Semak dan sahkan")) {
            if let currentPlan = try? makePlan() { beginReview(currentPlan) }
        }
        .buttonStyle(LedgerPrimaryActionStyle())
        .disabled(plan == nil)
        .accessibilityIdentifier("friendRefund.review")
        if !planError.isEmpty {
            Text(planError)
                .font(.caption).foregroundStyle(.orange)
                .accessibilityIdentifier("friendRefund.validation")
        }
    }

    @ViewBuilder private var reviewDestination: some View {
        if let reviewPlan { SettlementReviewView(plan: reviewPlan, paymentNoticeID: reviewNoticeID) }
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
        guard let expenseID, let shareID else { return }
        let key = FriendDebtItem.key(expenseID, shareID)
        guard let item = model.ledger.friendDebtItems.first(where: { $0.id == key }) else { return }
        friend = friendKey(item.friend)
        selected = [item.id]
        amount = Currency.input(max(0, -item.balance), "MYR")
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

struct SettlementReviewView: View {
    @Environment(\.locale) private var uiLocale
    @EnvironmentObject var model: LedgerModel
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @Environment(\.finishEntry) private var finishEntry
    let plan: SettlementPlan
    var paymentNoticeID: String? = nil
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
                    if let paymentNoticeID, let notice = model.notice(id: paymentNoticeID) {
                        NoticeAccountSection(notice: notice)
                        if notice.possibleDuplicate {
                            Toggle(tr("已核对，这是另一笔真实交易", "Checked: this is a separate real transaction", "Disemak: ini transaksi sebenar yang berasingan"), isOn: $distinct)
                        }
                    } else if plan.transfer != 0 { Section { BankAccountPicker(selection: $accountID) } }
                    Section(plan.name) {
                        LabeledContent(tr("对方欠我", "They owe me", "Mereka berhutang kepada saya"), value: money(plan.receivable))
                        LabeledContent(tr("我欠对方", "I owe them", "Saya berhutang kepada mereka"), value: money(plan.payable))
                        LabeledContent(tr("相互抵扣", "Offset", "Tolakan"), value: money(plan.offset))
                        LabeledContent {
                            TransactionAmount(cents: abs(plan.transfer), direction: plan.transfer > 0 ? .incoming : (plan.transfer < 0 ? .outgoing : .neutral))
                        } label: { Text(settlementDirection(plan.transfer, name: plan.name)) }
                        LabeledContent(tr("付款后所选余额", "Selected balance after payment", "Baki dipilih selepas bayaran"), value: money(abs(plan.fullNet - plan.transfer)))
                        Text(dateLabel(plan.date))
                    }
                    Section(tr("结算明细", "Settlement details", "Butiran penyelesaian")) {
                        ForEach(plan.lines) { line in
                            VStack(alignment: .leading, spacing: 5) {
                                Text(line.expense.displayName).font(.headline)
                                Text(dateLabel(line.expense.date) + " · " + line.expense.categorySummary).font(.caption)
                                Text(settledDebtLabel(line.applied) + " · " + money(abs(line.applied)))
                                LabeledContent(tr("保留未结余额", "Left outstanding", "Baki belum selesai"), value: money(abs(line.before - line.applied))).font(.caption)
                            }
                        }
                    }
                    Section {
                        Text(tr("确认后更新欠款和所选账户，不会重复计算消费。", "Confirmation updates the debts and selected account without counting spending again.", "Pengesahan mengemas kini hutang dan akaun dipilih tanpa mengira belanja sekali lagi."))
                        Button { confirm() } label: {
                            HStack {
                                if saving { ProgressView().controlSize(.small) }
                                Text(saving ? tr("正在保存", "Saving", "Menyimpan") : (plan.transfer == 0 ? tr("确认抵扣，无需转账", "Confirm offset · no transfer", "Sahkan tolakan · tiada pindahan") : tr("确认已付款", "Confirm payment completed", "Sahkan bayaran selesai")))
                            }.frame(maxWidth: .infinity, minHeight: 44)
                        }.yuejiActionButton().buttonBorderShape(.capsule).disabled(saving || !paymentReady)
                    }
                }.disabled(saving).interactiveDismissDisabled(saving)
                    .yuejiListSurface().navigationTitle(tr("预览结算", "Review settlement", "Semak penyelesaian")).navigationBarTitleDisplayMode(.inline)
                    .transition(.opacity)
            }
        }.animation(!reduceMotion && ElegantMotion.enabled ? YueJiMotion.content : nil, value: savedID)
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
                model.showSaved(message: plan.transfer == 0 ? tr("抵扣已确认", "Offset confirmed", "Tolakan disahkan") : tr("付款已确认", "Payment confirmed", "Bayaran disahkan"))
                // Started from the add screen: show the settled moment briefly, then close it all.
                if let finishEntry {
                    try? await Task.sleep(for: .milliseconds(reduceMotion ? 300 : 1400))
                    finishEntry()
                }
            } catch { self.error = error.localizedDescription; FeedbackHaptics.error() }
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
    var body: some View {
        let _ = uiLocale.identifier
        Form {
            if let record {
                Section(record.name) {
                    if record.active {
                        Label {
                            Text(tr("已确认", "Confirmed", "Disahkan"))
                        } icon: {
                            SettlementConfirmationMark(animate: celebrateConfirmation)
                        }.labelStyle(.tight).font(.subheadline.weight(.medium))
                    }
                    Text(settlementDirection(record.transfer, name: record.name)).font(.headline)
                    TransactionAmount(cents: abs(record.transfer), direction: record.accountDirection).font(.largeTitle.bold())
                    if let notice = model.ledger.tngNotices.first(where: { $0.settlementID == record.id }), let rounding = notice.settlementRoundingCents {
                        LabeledContent(tr("实际收付", "Actual payment", "Bayaran sebenar"), value: money(notice.cents ?? 0))
                        LabeledContent(tr("已确认尾差", "Confirmed rounding", "Pembundaran disahkan"), value: money(rounding))
                    }
                    if record.transfer == 0 { Text(tr("仅抵扣欠款，我的账户无收支", "Debts offset only · no account movement", "Hanya tolakan hutang · tiada aliran akaun")).font(.caption).foregroundStyle(.secondary) }
                    Text(dateLabel(record.date))
                    if !record.active { Label(tr("已撤销，欠款已恢复", "Undone · debts restored", "Dibatalkan · hutang dipulihkan"), systemImage: "arrow.uturn.backward") }
                    Text(tr("结算不是消费或收入。原始消费保留。", "A settlement is neither spending nor income. Original expenses stay.", "Penyelesaian bukan belanja atau pendapatan. Belanja asal kekal.")).font(.footnote).foregroundStyle(.secondary)
                }
                Section {
                    DisclosureGroup(tr("展开计算明细", "Expand calculation", "Kembangkan pengiraan"),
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
                                if model.ledger.expenses.contains(where: { $0.id == line.expense.id }) {
                                    NavigationLink(tr("查看原账目", "View original expense", "Lihat belanja asal")) {
                                        ExpenseDetailView(id: line.expense.id, embeddedInNavigation: true)
                                            .yuejiZoom(id: line.id, namespace: expenseTransition)
                                    }.yuejiZoomSource(id: line.id, namespace: expenseTransition)
                                }
                            }.font(.subheadline).padding(.vertical, 6)
                        }
                    }
                }
                if record.active {
                    Section(tr("银行 / TNG 付款", "Bank / TNG payment", "Bayaran bank / TNG")) {
                        if let noticeID = record.paymentNoticeID, let notice = model.ledger.tngNotices.first(where: { $0.id == noticeID }) {
                            LabeledContent {
                                TransactionAmount(cents: notice.cents ?? 0, direction: notice.accountDirection)
                            } label: { Text(tr("已关联：", "Linked: ", "Dipautkan: ") + notice.provider) }
                            DisclosureGroup(tr("付款原文", "Payment notification", "Notifikasi bayaran")) { Text(notice.body).textSelection(.enabled) }
                        } else if record.transfer != 0 {
                            NavigationLink(tr("手动关联付款", "Link payment manually", "Pautkan bayaran secara manual")) { SettlementPaymentLinkView(settlementID: id) }
                        } else { Text(tr("无需转账", "No transfer required", "Tiada pindahan diperlukan")) }
                    }
                    Section { Button(tr("撤销此结算", "Undo this settlement", "Batalkan penyelesaian ini"), role: .destructive) { undo = true } }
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
            } else { Text(tr("记录不存在", "Record not found", "Rekod tidak ditemui")) }
        }.yuejiListSurface().navigationTitle(tr("结算详情", "Settlement details", "Butiran penyelesaian")).navigationBarTitleDisplayMode(.inline)
            .confirmationDialog(tr("恢复欠款？原消费不变，银行付款保留并恢复待确认，不会重复记账。", "Restore debts? Spending stays unchanged. The bank payment remains for review and is never duplicated.", "Pulihkan hutang? Belanja kekal. Bayaran bank kekal untuk semakan dan tidak digandakan."), isPresented: $undo, titleVisibility: .visible) {
                Button(tr("确认撤销", "Confirm undo", "Sahkan pembatalan"), role: .destructive) { model.perform(key: "settlement-" + id, action: { [id] in try $0.undoSettlement(id: id) }, completion: { _ in model.showSaved() }) }
            }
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
    var body: some View {
        let _ = uiLocale.identifier
        Form {
            Section {
                Text(tr("相同金额不代表同一笔付款。请核对日期、方向、银行参考编号和交易对象后确认。", "An identical amount does not identify a payment. Check the date, direction, bank reference and counterparty before confirming.", "Amaun sama tidak mengenal pasti bayaran. Semak tarikh, arah, rujukan bank dan pihak transaksi sebelum mengesahkan."))
                ForEach(candidates) { notice in
                    Button { selectedID = notice.id; distinct = false } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 5) {
                                HStack {
                                    Text(notice.provider)
                                    TransactionAmount(cents: notice.cents ?? 0, direction: notice.accountDirection)
                                }
                                Text(dateLabel(notice.date) + " · " + (notice.party ?? "")).font(.caption)
                                if let reference = notice.bankReference { Text(reference).font(.caption) }
                            }
                            Spacer()
                            if selectedID == notice.id { Image(systemName: "checkmark.circle.fill").foregroundStyle(IslandTheme.accent) }
                        }.rowInk()
                    }
                }
                if candidates.isEmpty { Text(tr("没有可关联的付款。可稍后从银行通知详情关联。", "No eligible payment yet. Link it later from the bank notification details.", "Belum ada bayaran layak. Pautkan kemudian daripada butiran notifikasi bank.")) }
            }
            if let notice = candidates.first(where: { $0.id == selectedID }) {
                Section(tr("核对付款", "Review payment", "Semak bayaran")) {
                    Text(notice.body).textSelection(.enabled)
                    if notice.expenseID != nil {
                        Text(tr("此付款曾自动计入消费。确认后会转为结算付款并移除重复消费，原付款资料保留在结算中。", "This payment was automatically recorded as spending. Confirmation converts it to a settlement payment and removes that extra spending. Its original details remain in the settlement audit.", "Bayaran ini direkod automatik sebagai belanja. Pengesahan menukarnya kepada bayaran penyelesaian dan membuang belanja tambahan. Butiran asal kekal dalam audit penyelesaian."))
                    }
                    if notice.possibleDuplicate { Toggle(tr("已核对，确认为独立付款", "Checked: this is a distinct payment", "Disemak: ini bayaran berasingan"), isOn: $distinct) }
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
                    }.disabled(saving || (notice.possibleDuplicate && !distinct))
                    if saving { ProgressView().accessibilityLabel(tr("正在保存", "Saving", "Menyimpan")) }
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
                NavigationLink { NoticeNetSettlementView(noticeID: noticeID, friend: friend.id) } label: {
                    LabeledContent(friend.name, value: money(abs(friend.owed - friend.payable)))
                }
            }
            if friends.isEmpty {
                Text(tr("没有可结算的欠款，请先记录原账目及分账。", "No debts to settle. Record the original entries and shares first.", "Tiada hutang untuk diselesaikan. Rekod transaksi asal dan bahagian dahulu."))
                    .foregroundStyle(.secondary)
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
                    if let notice = model.notice(id: noticeID) { NoticeAccountSection(notice: notice) }
                    if let plan {
                        LabeledContent(tr("对方欠我", "They owe me", "Mereka berhutang kepada saya"), value: money(plan.receivable))
                        LabeledContent(tr("我欠对方", "I owe them", "Saya berhutang kepada mereka"), value: money(plan.payable))
                        LabeledContent(plan.transfer > 0 ? tr("本次收款", "Received now", "Diterima sekarang") : tr("本次付款", "Paid now", "Dibayar sekarang"), value: money(abs(plan.transfer) + rounding))
                        if rounding > 0 {
                            LabeledContent(tr("用于结清欠款", "Applied to debt", "Digunakan untuk hutang"), value: money(abs(plan.transfer)))
                            LabeledContent(tr("尾差", "Rounding", "Pembundaran"), value: money(rounding))
                            Toggle(tr("确认差额作为尾差", "Accept the difference as rounding", "Terima perbezaan sebagai pembundaran"), isOn: $acceptRounding)
                        }
                        LabeledContent(tr("剩余欠款", "Remaining debt", "Baki hutang"), value: money(abs(plan.fullNet - plan.transfer)))
                        DisclosureGroup(tr("关联账目", "Linked entries", "Rekod dipautkan")) {
                            ForEach(plan.lines) { line in
                                LabeledContent(line.expense.displayName, value: money(abs(line.applied)))
                            }
                        }
                        if model.notice(id: noticeID)?.possibleDuplicate == true {
                            Toggle(tr("已核对，这是另一笔真实交易", "Checked: this is a separate real transaction", "Disemak: ini transaksi sebenar yang berasingan"), isOn: $distinct)
                        }
                        Button(tr("确认净结算", "Confirm net settlement", "Sahkan penyelesaian bersih")) {
                            let distinctConfirmed = distinct
                            let confirmedRounding = acceptRounding ? rounding : 0
                            model.perform(key: "notice-" + noticeID, action: { ledger in
                                try ledger.confirmNoticeNetSettlement(noticeID: noticeID, plan: plan, distinctConfirmed: distinctConfirmed, roundingCents: confirmedRounding)
                            }, completion: { savedID = $0 }, failure: { error = $0.localizedDescription })
                        }.buttonStyle(LedgerPrimaryActionStyle())
                            .disabled(model.isWorking("notice-" + noticeID) || (rounding > 0 && !acceptRounding) || model.notice(id: noticeID)?.bankAccountID == nil || (model.notice(id: noticeID)?.possibleDuplicate == true && !distinct))
                    } else {
                        Text(planError)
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
            Section { NavigationLink(tr("查看结算与原账目", "View settlement and expenses", "Lihat penyelesaian dan belanja")) { SettlementDetailView(id: id) } }
        } else if ["pending", "transfer", "recorded"].contains(notice.status), notice.resolution == nil {
            Section {
                if ["incoming", "payment", "transfer"].contains(notice.kind) {
                    NavigationLink(tr("还款 / 净结算", "Repayment / net settlement", "Bayaran balik / penyelesaian bersih")) {
                        NoticeSettlementFriendView(noticeID: notice.id)
                    }
                }
                if ["payment", "transfer"].contains(notice.kind) {
                    NavigationLink(tr("退钱给对方", "Return money to a friend", "Pulangkan wang kepada rakan")) {
                        RefundFriendPaymentView(initialNoticeID: notice.id)
                    }
                }
                NavigationLink(tr("关联已有结算", "Link an existing settlement", "Pautkan penyelesaian sedia ada")) {
                    List {
                        ForEach(model.ledger.settlements.filter { $0.active && $0.paymentNoticeID == nil && $0.transfer != 0 && abs($0.transfer) == notice.cents && ($0.transfer > 0 ? notice.kind == "incoming" : ["payment", "transfer"].contains(notice.kind)) }) { record in
                            NavigationLink(record.name + " · " + dateLabel(record.date)) { SettlementPaymentLinkView(settlementID: record.id, initialNoticeID: notice.id) }
                        }
                        Text(tr("先在朋友页面预览并确认结算，再手动选择付款。", "Review and confirm a settlement on the friend's page first, then select its payment manually.", "Semak dan sahkan penyelesaian di halaman rakan dahulu, kemudian pilih bayaran secara manual.")).font(.footnote).foregroundStyle(.secondary)
                    }.yuejiListSurface().navigationTitle(tr("选择结算", "Choose settlement", "Pilih penyelesaian"))
                }
            }
        }
    }
}
