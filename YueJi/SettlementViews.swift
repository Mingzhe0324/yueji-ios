import SwiftUI

private func receiptPurposeLabel(_ purpose: String) -> String {
    switch purpose {
    case "repayment": return tr("对方还款", "Repayment", "Bayaran hutang")
    case "reimbursement": return tr("报销到账", "Reimbursement", "Tuntutan")
    case "income": return tr("收入", "Income", "Pendapatan")
    case "cash": return tr("自己的现金", "My own cash", "Tunai sendiri")
    default: return tr("别人的钱 · 待转交", "Someone else's money", "Wang orang lain")
    }
}

/// One part of a receipt while it is being divided.
struct ReceiptPartDraft: Identifiable, Equatable {
    var id = UUID().uuidString
    var purpose: String
    var amount = ""
    var person = ""
    var expenseID = ""
    var cents: Int { (try? toCents(amount)) ?? 0 }
    func part(cents: Int) -> ReceiptPart {
        ReceiptPart(id: id, purpose: purpose, cents: cents, person: ["repayment", "credit"].contains(purpose) ? person.trimmingCharacters(in: .whitespacesAndNewlines) : "",
                    expenseID: ["repayment", "reimbursement"].contains(purpose) ? expenseID : nil)
    }
}

/// What one receipt was for: the parts with an amount of their own, and the rest, which is always what they leave. So the
/// parts can't miss the total, and dividing RM350 into RM50 and the rest takes one amount.
struct IncomingSplit: Equatable {
    var parts: [ReceiptPartDraft] = [ReceiptPartDraft(purpose: "credit")]
    var rest = ReceiptPartDraft(purpose: "income")
    func left(of total: Int) -> Int { total - parts.reduce(0) { $0 + $1.cents } }
    func receiptParts(total: Int) -> [ReceiptPart] {
        let left: Int = left(of: total)
        let named: [ReceiptPart] = parts.map { $0.part(cents: $0.cents) }
        return left > 0 ? named + [rest.part(cents: left)] : named
    }
    /// The first thing still missing or wrong, in words; nil once it can be saved.
    func problem(total: Int, date: Date, ledger: Ledger) -> String? {
        for (index, draft) in parts.enumerated() where draft.cents <= 0 {
            let number: Int = index + 1
            return tr("请填写第 \(number) 份的金额。", LocalizedPhrase("Enter the amount of part \(number)."), "Isi amaun bahagian \(number).")
        }
        let left: Int = left(of: total)
        if left < 0 {
            let over: String = money(-left)
            return tr("各份加起来比收到的多了 \(over)。", LocalizedPhrase("The parts add up to \(over) more than arrived."), "Jumlah bahagian melebihi wang diterima sebanyak \(over).")
        }
        for part in receiptParts(total: total) {
            switch part.purpose {
            case "credit":
                if friendKey(part.person).isEmpty { return tr("请填写是谁的钱。", "Say whose money it is.", "Nyatakan wang siapa.") }
            case "repayment":
                if friendKey(part.person).isEmpty { return tr("请填写谁还的钱。", "Say who paid you back.", "Nyatakan siapa yang membayar balik.") }
                guard let item = ledger.incomingRepaymentItems(friend: part.person, date: date, includeRefunded: true).first(where: { $0.expense.id == part.expenseID }) else {
                    return tr("请选择还的是哪一笔。", "Choose the entry it pays back.", "Pilih rekod yang dibayar balik.")
                }
                let open: Int = ledger.incomingRepaymentCapacity(item)
                if part.cents > open {
                    let most: String = money(open)
                    return tr("选的那笔只欠 \(most)。", LocalizedPhrase("Only \(most) of the chosen entry is open."), "Hanya \(most) bagi rekod dipilih masih terbuka.")
                }
            case "reimbursement":
                guard let claim = ledger.openReimbursements().first(where: { $0.id == part.expenseID }) else {
                    return tr("请选择报销的是哪一笔。", "Choose the claim it pays.", "Pilih tuntutan yang dibayar.")
                }
                let open: Int = claim.reimbursement?.outstanding ?? 0
                if part.cents > open {
                    let most: String = money(open)
                    return tr("选的报销只剩 \(most) 未到账。", LocalizedPhrase("Only \(most) of the chosen claim is open."), "Hanya \(most) bagi tuntutan dipilih masih terbuka.")
                }
            default: break
            }
        }
        return nil
    }
    /// What it all comes to, said before it is saved.
    func summary(total: Int) -> String {
        let saved: [ReceiptPart] = receiptParts(total: total)
        let income: Int = saved.filter { $0.purpose == "income" }.reduce(0) { $0 + $1.cents }
        let whole: String = money(total)
        let arrives: String = tr("账户只增加一次 \(whole)。", LocalizedPhrase("The account goes up once, by \(whole)."), "Akaun bertambah sekali, sebanyak \(whole).")
        if income == 0 { return arrives + " " + tr("都不算收入。", "None of it counts as income.", "Tiada yang dikira sebagai pendapatan.") }
        let earned: String = money(income)
        return arrives + " " + tr("其中 \(earned) 算收入。", LocalizedPhrase("\(earned) of it counts as income."), "\(earned) daripadanya dikira sebagai pendapatan.")
    }
}

/// The parts of a receipt as cards, the rest last. The same on a bank notice and on an entry made by hand.
struct ReceiptSplitSections: View {
    @EnvironmentObject private var model: LedgerModel
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @Binding var split: IncomingSplit
    let total: Int
    let date: Date
    var body: some View {
        let left: Int = split.left(of: total)
        let problem: String? = total > 0 ? split.problem(total: total, date: date, ledger: model.ledger) : nil
        ForEach(split.parts) { draft in
            let number: Int = (split.parts.firstIndex { $0.id == draft.id } ?? 0) + 1
            Section {
                ReceiptPartRows(draft: rowBinding(draft, in: $split.parts), date: date)
                if split.parts.count > 1 {
                    Button(tr("移除这一份", "Remove this part", "Buang bahagian ini"), role: .destructive) {
                        withAnimation(reduceMotion ? nil : YueJiMotion.rows) { split.parts.removeAll { $0.id == draft.id } }
                    }
                }
            } header: { Text(tr("第 \(number) 份", LocalizedPhrase("Part \(number)"), "Bahagian \(number)")).foregroundStyle(IslandTheme.quiet) }
        }
        if split.parts.count < 19 {
            Section {
                Button {
                    withAnimation(reduceMotion ? nil : YueJiMotion.rows) { split.parts.append(ReceiptPartDraft(purpose: "credit")) }
                } label: { Label(tr("再加一份", "Add another part", "Tambah bahagian lagi"), systemImage: "plus").labelStyle(.tight) }
                .accessibilityIdentifier("receipt.part.add")
            }
        }
        Section {
            ReceiptPartRows(draft: $split.rest, date: date, rest: max(0, left))
        } header: {
            Text(tr("剩下的", "The rest", "Selebihnya")).foregroundStyle(IslandTheme.quiet)
        } footer: {
            if let problem { Text(problem).foregroundStyle(IslandPalette.pumpkin).accessibilityIdentifier("receipt.split.problem") }
            else if total > 0 { Text(split.summary(total: total)).foregroundStyle(IslandTheme.quiet) }
        }
    }
}

private struct ReceiptPartRows: View {
    @EnvironmentObject private var model: LedgerModel
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @Binding var draft: ReceiptPartDraft
    let date: Date
    /// Set for the last part, whose amount is worked out.
    var rest: Int? = nil
    @State private var choosing = false
    private var purpose: Binding<String> {
        Binding(get: { draft.purpose }, set: { next in
            withAnimation(reduceMotion ? nil : YueJiMotion.rows) {
                draft.purpose = next
                draft.expenseID = ""
                choosing = false
            }
        })
    }
    private var faces: [FriendFaces.Face] {
        if draft.purpose == "repayment" { return model.friends.filter { $0.owed > 0 }.map { FriendFaces.Face(id: $0.id, name: $0.name, note: money($0.owed)) } }
        return model.friends.map { FriendFaces.Face(id: $0.id, name: $0.name) }
    }
    @ViewBuilder private var person: some View {
        let repays: Bool = draft.purpose == "repayment"
        let known: [FriendFaces.Face] = faces
        if !known.isEmpty {
            FriendFaces(title: repays ? tr("谁还的？", "Who paid you back?", "Siapa yang membayar balik?") : tr("谁的钱？", "Whose money is it?", "Wang siapa?"),
                        faces: known, chosen: friendKey(draft.person)) { face in
                draft.person = face.name
                draft.expenseID = ""
            }
        }
        NamedField(name: tr("姓名", "Name", "Nama")) {
            TextField(repays ? tr("还钱的人", "Who paid you back", "Siapa yang membayar") : tr("钱的主人", "Whose money it is", "Pemilik wang"), text: $draft.person)
                .accessibilityIdentifier("receipt.part.person")
        }
    }
    @ViewBuilder private var link: some View {
        if draft.purpose == "repayment", !friendKey(draft.person).isEmpty {
            let items: [FriendDebtItem] = model.ledger.incomingRepaymentItems(friend: draft.person, date: date, includeRefunded: true)
            if items.isEmpty {
                Text(tr("对方没有未还的账目。", "They don't owe you for anything.", "Mereka tiada hutang dengan anda.")).foregroundStyle(IslandTheme.quiet)
            } else {
                Picker(tr("还哪一笔", "Pays back", "Membayar"), selection: $draft.expenseID) {
                    Text(tr("请选择", "Select", "Pilih")).tag("")
                    ForEach(items) { item in
                        Text(item.expense.displayName + " · " + money(model.ledger.incomingRepaymentCapacity(item))).tag(item.expense.id)
                    }
                }
            }
        } else if draft.purpose == "reimbursement" {
            Picker(tr("报销哪一笔", "Claim", "Tuntutan"), selection: $draft.expenseID) {
                Text(tr("请选择", "Select", "Pilih")).tag("")
                ForEach(model.ledger.openReimbursements()) { entry in
                    Text(entry.displayName + " · " + money(entry.reimbursement?.outstanding ?? 0)).tag(entry.id)
                }
            }
        }
    }
    /// The open amount of the entry just linked, for a part that has none yet.
    private func fillAmount() {
        guard rest == nil, draft.amount.isEmpty, !draft.expenseID.isEmpty else { return }
        if draft.purpose == "repayment", let item = model.ledger.incomingRepaymentItems(friend: draft.person, date: date).first(where: { $0.expense.id == draft.expenseID }) {
            draft.amount = Currency.input(item.balance, "MYR")
        } else if draft.purpose == "reimbursement", let claim = model.expense(id: draft.expenseID)?.reimbursement {
            draft.amount = Currency.input(claim.outstanding, "MYR")
        }
    }
    var body: some View {
        if rest != 0 {
            if choosing {
                let ids: [String] = ["income", "credit", "cash", "repayment", "reimbursement"]
                PurposeTiles(answers: ids.map { PurposeAnswer.answer($0, incoming: true) }, selection: purpose).padding(.vertical, 4)
            } else {
                ChosenPurposeRow(answer: PurposeAnswer.answer(draft.purpose, incoming: true)) {
                    withAnimation(reduceMotion ? nil : YueJiMotion.rows) { choosing = true }
                }
            }
        }
        if let rest {
            LabeledContent(tr("金额", "Amount", "Amaun")) { Text(money(rest)).fontWeight(.semibold).monospacedDigit().foregroundStyle(Color.primary) }
                .accessibilityIdentifier("receipt.rest")
        } else {
            NamedField(name: tr("金额", "Amount", "Amaun"), unit: "RM") {
                TextField("0.00", text: $draft.amount).keyboardType(.decimalPad).monospacedDigit()
                    .accessibilityIdentifier("receipt.part.amount")
            }
        }
        if rest != 0 {
            if ["credit", "repayment"].contains(draft.purpose) { person }
            link.onChange(of: draft.expenseID) { _, _ in fillAmount() }
        }
    }
}

struct ReceiptAllocationView: View {
    @EnvironmentObject private var model: LedgerModel
    @Environment(\.dismiss) private var dismiss
    let noticeID: String
    /// Opened as a question over another page: it closes once it is answered.
    var asks = false
    @State private var split = IncomingSplit()
    /// What arrived, where the notice doesn't say.
    @State private var amount = ""
    @State private var date = Date()
    @State private var distinct = false
    @State private var initialized = false
    private var notice: TNGNotice? { model.notice(id: noticeID) }
    private var workKey: String { "notice-" + noticeID }
    private var total: Int { notice?.cents ?? (try? toCents(amount)) ?? 0 }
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
                                NavigationLink(entry.displayName) { ExpenseDetailView(id: expenseID, embeddedInNavigation: true) }
                            }
                            if part.purpose == "credit" {
                                LabeledContent(tr("还在你这里", "Still with you", "Masih dengan anda"), value: money(notice.creditRemaining(part)))
                                if notice.creditRemaining(part) > 0 {
                                    NavigationLink(tr("转给对方 / 抵扣欠款", "Pass on, or take off a debt", "Serahkan, atau tolak hutang")) {
                                        ReceiptCreditUseView(receiptID: notice.id, partID: part.id)
                                    }
                                }
                            }
                        }
                    }
                    if !(notice.creditUses ?? []).isEmpty {
                        Section(tr("去了哪里", "Where it went", "Ke mana ia pergi")) {
                            ForEach(notice.creditUses ?? []) { use in
                                VStack(alignment: .leading, spacing: 6) {
                                    LabeledContent(use.returnNoticeID == nil ? tr("抵扣账款", "Applied to debt", "Ditolak daripada hutang") : tr("已转给对方", "Passed on", "Diserahkan"), value: money(use.cents))
                                    Text(dateLabel(use.date)).font(.caption).foregroundStyle(IslandTheme.quiet)
                                    Button(tr("撤销这次处理", "Undo this action", "Batalkan tindakan ini"), role: .destructive) {
                                        model.perform(key: workKey, action: { try $0.undoReceiptCreditUse(receiptID: noticeID, useID: use.id) })
                                    }
                                }
                            }
                        }
                    }
                } else if notice.status == "pending" {
                    Section {
                        if notice.cents == nil {
                            NamedField(name: tr("收到", "Received", "Diterima"), unit: "RM") {
                                TextField("0.00", text: $amount).keyboardType(.decimalPad).monospacedDigit()
                            }
                        }
                        DatePicker(tr("到账日期", "Received date", "Tarikh diterima"), selection: $date, in: ...Date())
                        if notice.possibleDuplicate {
                            Toggle(tr("已核对，确实是另一笔收款", "Checked: this is a separate receipt", "Disemak: penerimaan berasingan"), isOn: $distinct)
                        }
                    }
                    ReceiptSplitSections(split: $split, total: total, date: date)
                }
            }
        }.yuejiListSurface().numberPadBar()
            .navigationTitle(notice?.receiptParts == nil ? tr("分成几份", "Divide it", "Bahagikan") : tr("收到的钱", "Money received", "Wang diterima")).navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .bottom) {
                if let notice, notice.status == "pending" {
                    Button(tr("保存", "Save", "Simpan")) { save() }
                        .buttonStyle(LedgerPrimaryActionStyle()).padding()
                        .accessibilityIdentifier("receipt.split.save")
                        .disabled(notice.bankAccountID == nil || total <= 0 || split.problem(total: total, date: date, ledger: model.ledger) != nil
                                  || model.isWorking(workKey) || (notice.possibleDuplicate && !distinct))
                }
            }
            .toolbar {
                if asks { ToolbarItem(placement: .cancellationAction) { Button(tr("取消", "Cancel", "Batal"), systemImage: "xmark") { dismiss() } } }
            }
            .onAppear {
                guard !initialized, let notice else { return }
                initialized = true
                date = min(notice.date, Date())
            }
    }
    /// The parts, and the offer to put the income among them into the budget, in one write.
    private func save() {
        let parts: [ReceiptPart] = split.receiptParts(total: total)
        let id: String = noticeID, date: Date = date, distinct: Bool = distinct
        let percent: Int? = IncomeBudgetSettings.autoPercent
        model.perform(key: workKey, action: { (ledger: inout Ledger) throws -> IncomeBudgetOutcome? in
            try ledger.allocateReceipt(id: id, parts: parts, date: date, distinct: distinct)
            guard parts.contains(where: { $0.purpose == "income" }) else { return nil }
            return try ledger.settleNewIncome(source: IncomeSourceKey.notice(id), autoPercent: percent)
        }, completion: { outcome in
            if let outcome { model.presentIncomeOutcome(outcome) } else { model.showSaved(moment: .received) }
            if asks { dismiss() }
        })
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
                        Text(tr("转给对方", "Pass on", "Serahkan")).tag("return")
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
            }
        }.yuejiListSurface().numberPadBar().navigationTitle(tr("保管的钱", "Money you hold", "Wang yang dipegang")).navigationBarTitleDisplayMode(.inline)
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
            .onAppear {
                guard !initialized, let notice, let part else { return }
                initialized = true
                amount = Currency.input(notice.creditRemaining(part), "MYR")
                date = max(notice.date, Date())
                // Nothing of theirs is open, so it can only be passed on.
                if model.ledger.incomingRepaymentItems(friend: part.person, date: Date()).isEmpty { mode = "return" }
            }
    }
}

/// Whose money it was, one tap each: the same row on a bank notice and on the form.
struct HeldMoneyRows: View {
    let held: [HeldMoney]
    let selection: String
    let pick: (HeldMoney) -> Void
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    var body: some View {
        ForEach(held) { money in row(money) }
    }
    private func row(_ item: HeldMoney) -> some View {
        let chosen: Bool = item.id == selection
        return Button { pick(item) } label: {
            HStack(spacing: 12) {
                Image(systemName: chosen ? "checkmark.circle.fill" : "circle")
                    .font(.title2).foregroundStyle(chosen ? IslandTheme.accent : Color(uiColor: .tertiaryLabel))
                    .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.person).fontWeight(.semibold).lineLimit(2)
                    Text(tr("收到：", "Received ", "Diterima ") + recordDay(item.date)).font(.footnote).foregroundStyle(IslandTheme.quiet)
                }
                Spacer(minLength: 0)
                Text(money(item.cents)).fontWeight(.semibold).monospacedDigit().fixedSize()
            }
            .contentShape(Rectangle())
        }
        .rowInk()
        .accessibilityAddTraits(chosen ? .isSelected : [])
        .accessibilityIdentifier("held.choice")
    }
}

/// Passing on what somebody gave me to keep.
struct PassOnForm: View {
    @EnvironmentObject private var model: LedgerModel
    @Environment(\.dismiss) private var dismiss
    @Binding var entryType: String
    let initialDate: Date
    var onSaved: (() -> Void)? = nil
    @State private var heldID = ""
    @State private var amount = ""
    @State private var filledAmount = ""
    @State private var date = Date()
    @State private var accountID: String?
    @State private var initialized = false
    @State private var error: String?
    @FocusState private var typing: Bool
    @State private var sum = AmountSum()
    private let workKey = "pass-on"
    private var chosen: HeldMoney? { model.ledger.heldMoney.first { $0.id == heldID } }
    private var readyCents: Int? {
        guard let chosen, accountID != nil, !model.isWorking(workKey), let cents = try? toCents(amount), cents > 0, cents <= chosen.cents else { return nil }
        return cents
    }
    private var hint: String {
        guard let chosen else { return tr("选一下转的是谁的钱。", "Choose whose money you passed on.", "Pilih wang siapa yang diserahkan.") }
        let cents: Int = (try? toCents(amount)) ?? 0
        let whole: String = money(chosen.cents)
        if cents > chosen.cents { return tr("你替 \(chosen.person) 保管的只有 \(whole)。", LocalizedPhrase("You hold only \(whole) for \(chosen.person)."), "Anda hanya memegang \(whole) untuk \(chosen.person).") }
        if accountID == nil { return tr("还差从哪个账户转出。", "Now choose the account it left.", "Sekarang pilih akaun asalnya.") }
        return tr("余额会减少，但不算你的消费。", "Your balance goes down, but it isn't your spending.", "Baki anda berkurang, tetapi ia bukan belanja anda.")
    }
    private func pick(_ held: HeldMoney) {
        heldID = held.id
        if amount.isEmpty || amount == filledAmount {
            filledAmount = Currency.input(held.cents, "MYR")
            amount = filledAmount
        }
        if accountID == nil { accountID = model.notice(id: held.receiptID)?.bankAccountID }
        FeedbackHaptics.selection()
    }
    var body: some View {
        let held: [HeldMoney] = model.ledger.heldMoney
        Form {
            if held.isEmpty {
                ManualEntryTypeSection(selection: $entryType)
                IslandEmptyState(title: tr("没有替别人保管的钱", "You aren't holding anyone's money", "Anda tidak memegang wang sesiapa"),
                                 message: tr("别人把钱存进你的账户时，先记“帮人代收”。之后转给对方，就在这里记。", "When someone's money goes into your account, record Hold for someone first. Passing it on is recorded here.", "Apabila wang orang lain masuk ke akaun anda, rekod Pegang untuk orang dahulu. Penyerahannya direkod di sini.")) {
                    Button(tr("记代收的钱", "Record money I hold", "Rekod wang dipegang")) { entryType = "held" }.yuejiActionButton()
                }
                .listRowBackground(Color.clear)
            } else {
                ManualEntryTypeSection(selection: $entryType, company: AmountCompany(picked: heldID, saving: model.isWorking(workKey))) {
                    EntryAmountRow(amount: amount, sum: sum, currency: "MYR") {
                        AmountField(amount: $amount, sum: $sum, typing: typing).focused($typing).accessibilityIdentifier("passOn.amount")
                            .accessibilityLabel(tr("金额", "Amount", "Amaun"))
                    }
                }
                Section {
                    HeldMoneyRows(held: held, selection: heldID) { pick($0) }
                } header: { Text(tr("谁的钱？", "Whose money is it?", "Wang siapa?")).foregroundStyle(IslandTheme.quiet) }
                Section {
                    BankAccountPicker(selection: $accountID, side: .from)
                    DatePicker(tr("日期", "Date", "Tarikh"), selection: $date, in: ...Date())
                } footer: { Text(hint).foregroundStyle(IslandTheme.quiet) }
            }
        }.yuejiListSurface().entryFormSpacing().navigationTitle(EntryKindButton.pageTitle).navigationBarTitleDisplayMode(.inline)
            .carriesAmount($amount)
            .numberPadBar(saves: readyCents, sum: typing ? SumKeys(sum: $sum, amount: $amount) : nil, action: save)
            .disabled(model.isWorking(workKey))
            .onAppear {
                guard !initialized else { return }; initialized = true
                date = min(initialDate, Date())
                if held.count == 1 { pick(held[0]) }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("取消", "Cancel", "Batal"), systemImage: "xmark") { dismiss() } }
                if !held.isEmpty {
                    ToolbarItem(placement: .confirmationAction) {
                        Button { save() } label: { EditorSaveLabel(saving: model.isWorking(workKey)) }
                            .yuejiPrimaryButton().disabled(readyCents == nil)
                    }
                }
            }
            .alert(tr("无法保存", "Unable to save", "Tidak dapat menyimpan"), isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) { Button("OK") {} } message: { Text(error ?? "") }
    }
    private func save() {
        guard let cents = readyCents, let accountID, let chosen else { return }
        let id: String = chosen.id, date: Date = date, name: String = chosen.person
        model.perform(key: workKey, action: { try $0.passOnByHand(id, cents: cents, date: date, accountID: accountID) }, completion: { _ in
            let left: Int = model.ledger.heldMoney(for: name)
            onSaved?(); dismiss()
            model.showSaved(message: SavedWords.amount(cents, hidden: SavedWords.hidden), detail: HeldWords.after(left, name: name), moment: .saved(cents: cents))
        }, failure: { error = $0.localizedDescription })
    }
}

/// What is said once money for somebody came in or went out.
enum HeldWords {
    @MainActor static func after(_ left: Int, name: String) -> String {
        if left == 0 { return tr("\(name) 的钱都转交了", LocalizedPhrase("All of \(name)'s money is passed on"), "Semua wang \(name) sudah diserahkan") }
        if SavedWords.hidden { return tr("替 \(name) 保管中", LocalizedPhrase("Held for \(name)"), "Dipegang untuk \(name)") }
        let rest: String = money(left)
        return tr("你替 \(name) 保管 \(rest)", LocalizedPhrase("You hold \(rest) for \(name)"), "Anda memegang \(rest) untuk \(name)")
    }
}

/// Cash from a machine: it leaves the bank and is in the pocket, so nothing is spent yet.
struct CashOutForm: View {
    @EnvironmentObject private var model: LedgerModel
    @Environment(\.dismiss) private var dismiss
    @Binding var entryType: String
    let initialDate: Date
    var onSaved: (() -> Void)? = nil
    @State private var amount = ""
    @State private var date = Date()
    @State private var accountID: String?
    @State private var accountByHand = false
    @State private var initialized = false
    @State private var draftID = UUID().uuidString
    @State private var error: String?
    @FocusState private var typing: Bool
    @State private var sum = AmountSum()
    private let workKey = "cash-out"
    private var bank: BankAccount? { model.ledger.bankAccounts.first { $0.id == accountID } }
    private var cashName: String { model.ledger.cashAccount?.name ?? tr("现金", "Cash", "Tunai") }
    private var readyCents: Int? {
        guard let bank, !Ledger.isCash(bank), !model.isWorking(workKey) else { return nil }
        return try? toCents(amount)
    }
    private var hint: String {
        guard let bank else { return tr("从哪个银行账户取的？", "Which bank account was it drawn from?", "Dikeluarkan dari akaun bank mana?") }
        if Ledger.isCash(bank) { return tr("请选择银行账户，不是现金账户。", "Choose the bank account, not Cash.", "Pilih akaun bank, bukan Tunai.") }
        let way: String = bank.name + " → " + cashName + "\n"
        let rule: String = tr("取现金不算消费。用现金付款时，付款账户选“\(cashName)”。", LocalizedPhrase("Drawing cash isn't spending. When you pay with it, choose \(cashName) as the account."), "Mengeluarkan tunai bukan belanja. Apabila membayar dengannya, pilih \(cashName) sebagai akaun.")
        guard model.ledger.cashAccount == nil else { return way + rule }
        return way + rule + " " + tr("现金账户会自动加上。", "The Cash account is added for you.", "Akaun Tunai ditambah untuk anda.")
    }
    /// The account cash was last drawn from, or else the usual one.
    private func usualBank() -> String? {
        let ledger: Ledger = model.ledger
        if let cash = ledger.cashAccount,
           let last = ledger.bankTransfers.filter({ $0.toAccountID == cash.id }).max(by: { $0.date < $1.date }) { return last.fromAccountID }
        guard let usual = UsualAccount.paying(ledger), let account = ledger.bankAccounts.first(where: { $0.id == usual }), !Ledger.isCash(account) else { return nil }
        return usual
    }
    var body: some View {
        Form {
            ManualEntryTypeSection(selection: $entryType, company: AmountCompany(picked: accountID ?? "", saving: model.isWorking(workKey))) {
                VStack(alignment: .leading, spacing: 8) {
                    EntryAmountRow(amount: amount, sum: sum, currency: "MYR") {
                        AmountField(amount: $amount, sum: $sum, typing: typing).focused($typing).accessibilityIdentifier("cashOut.amount")
                            .accessibilityLabel(tr("金额", "Amount", "Amaun"))
                    }
                    TransferAmountChips(amounts: [5_000, 10_000, 20_000, 50_000], chosen: try? toCents(amount)) { picked in
                        amount = Currency.input(picked, "MYR")
                        FeedbackHaptics.selection()
                    }
                }
            }
            Section {
                BankAccountPicker(selection: Binding(get: { accountID }, set: { accountID = $0; accountByHand = true }), side: .from, suggested: !accountByHand)
                DatePicker(tr("日期", "Date", "Tarikh"), selection: $date, in: ...Date())
            } footer: { Text(hint).foregroundStyle(IslandTheme.quiet) }
        }.yuejiListSurface().entryFormSpacing().navigationTitle(EntryKindButton.pageTitle).navigationBarTitleDisplayMode(.inline)
            .carriesAmount($amount)
            .startsTyping($typing) { amount.isEmpty }
            .numberPadBar(saves: readyCents, sum: typing ? SumKeys(sum: $sum, amount: $amount) : nil, action: save)
            .disabled(model.isWorking(workKey))
            .onAppear {
                guard !initialized else { return }; initialized = true
                date = min(initialDate, Date())
                accountID = usualBank()
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("取消", "Cancel", "Batal"), systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button { save() } label: { EditorSaveLabel(saving: model.isWorking(workKey)) }
                        .yuejiPrimaryButton().disabled(readyCents == nil)
                }
            }
            .alert(tr("无法保存", "Unable to save", "Tidak dapat menyimpan"), isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) { Button("OK") {} } message: { Text(error ?? "") }
    }
    private func save() {
        guard let cents = readyCents, let bank else { return }
        let id: String = draftID, date: Date = date
        let bankID: String = bank.id
        model.perform(key: workKey, action: { try $0.recordCashMove(.out, accountID: bankID, cents: cents, date: date, id: id) }, completion: { _ in
            let way: String = bank.name + " → " + cashName
            onSaved?(); dismiss()
            model.showSaved(message: SavedWords.amount(cents, hidden: SavedWords.hidden), detail: way, moment: .saved(cents: cents))
        }, failure: { error = $0.localizedDescription })
    }
}

enum EntryPurpose: String, CaseIterable {
    case expense, loan, repayment, income, allowance, ownTransfer, refund, reimbursement, settlement, friendRefund
    case paidFor, held, passOn, cashOut, cashIn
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
        case .paidFor: return tr("帮别人付款", "Paid for someone", "Bayar untuk orang lain")
        case .held: return tr("帮人代收", "Hold for someone", "Pegang untuk orang")
        case .passOn: return tr("转交代收的钱", "Pass on held money", "Serahkan wang dipegang")
        case .cashOut: return tr("ATM 取现金", "Cash withdrawal", "Pengeluaran tunai")
        case .cashIn: return tr("ATM 存现金", "Cash deposit", "Deposit tunai")
        }
    }
    static let receiptTypes: Set<String> = ["receipt", "repayment", "income", "allowance", "refund", "reimbursement", "held", "cashIn"]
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
    @State private var accountByHand = false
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
    @State private var sum = AmountSum()
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    /// Income, a living allowance and a repayment with clear debts have nothing left to ask after this page, so they
    /// are saved from here. The rest goes on to the page that links the money to what it was for.
    private var savesHere: Bool {
        if ["refund", "reimbursement"].contains(answer) { return false }
        return answer != "repayment" || missing != nil || !payback.isEmpty
    }
    /// What cash paid in at a machine was; nobody but the person knows, so nothing is chosen beforehand.
    @State private var cashWas = ""
    @State private var split = IncomingSplit()
    private var cashIn: Bool { entryType == "cashIn" }
    /// What the money was, whichever way it came in.
    private var answer: String {
        if cashIn { return cashWas }
        return entryType == "receipt" ? "several" : entryType
    }
    /// A machine names nobody, so cash only needs a name where a person matters.
    private var asksSender: Bool { !cashIn || ["held", "repayment", "allowance"].contains(cashWas) }
    private var senderName: String {
        let typed: String = sender.trimmingCharacters(in: .whitespacesAndNewlines)
        return asksSender || !typed.isEmpty ? typed : tr("现金存款", "Cash deposit", "Deposit tunai")
    }
    private var receivedCents: Int { (try? toCents(amount)) ?? 0 }
    private struct PaybackQuestion: Equatable { let type: String; let sender: String; let cents: Int; let date: Date; let revision: Int }
    private var paybackQuestion: PaybackQuestion {
        PaybackQuestion(type: answer, sender: friendKey(sender), cents: receivedCents, date: date, revision: model.ledgerRevision)
    }
    private func findPayback() {
        let lines: [IncomingRepaymentLine] = answer == "repayment" ? model.ledger.clearRepayment(friend: sender, cents: receivedCents, date: date) : []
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
        switch answer {
        case "held": return tr("这是谁的钱？", "Whose money is it?", "Wang siapa ini?")
        case "income": return tr("雇主、客户或说明", "Employer, client or description", "Majikan, pelanggan atau penerangan")
        case "allowance": return tr("谁给的？例如妈妈", "Who gave it? e.g. Mum", "Siapa yang memberi? cth. Ibu")
        default: return tr("转账人", "Sender", "Pengirim")
        }
    }
    /// Friends who owe something, for money that may be a repayment.
    private var payers: [FriendFaces.Face] {
        if answer == "held" { return model.friends.map { FriendFaces.Face(id: $0.id, name: $0.name) } }
        guard answer == "repayment" || entryType == "receipt" else { return [] }
        return model.friends.filter { $0.owed > 0 }.map { FriendFaces.Face(id: $0.id, name: $0.name, note: money($0.owed)) }
    }
    /// What Next still waits for, said under the form instead of leaving a grey button to guess at.
    private var missing: String? {
        if (try? toCents(amount)) == nil { return tr("先填金额。", "Enter the amount first.", "Isi amaun dahulu.") }
        if cashIn && cashWas.isEmpty { return tr("选一下这笔现金是什么。", "Choose what this cash was.", "Pilih tunai ini wang apa.") }
        if answer == "held" && senderName.isEmpty { return tr("还差这是谁的钱。", "Now say whose money it is.", "Sekarang nyatakan wang siapa.") }
        if senderName.isEmpty { return tr("还差这笔钱是谁给的。", "Now say who it came from.", "Sekarang nyatakan daripada siapa.") }
        if accountID == nil { return tr("还差钱进了哪个账户。", "Now choose the account it went into.", "Sekarang pilih akaun yang menerimanya.") }
        if cashIn, let account = model.ledger.bankAccounts.first(where: { $0.id == accountID }), Ledger.isCash(account) {
            return tr("请选择存入的银行账户，不是现金账户。", "Choose the bank account it went into, not Cash.", "Pilih akaun bank yang menerimanya, bukan Tunai.")
        }
        if answer == "several" { return split.problem(total: receivedCents, date: date, ledger: model.ledger) }
        return nil
    }
    private var hint: String {
        if let missing { return missing }
        if answer == "cash" { return ownCashWords }
        if answer == "held" { return tr("余额会增加，但不算收入。转给对方后，再记“转交代收的钱”。", "Your balance goes up, but it isn't income. Once you send it on, record Pass on held money.", "Baki anda bertambah, tetapi ia bukan pendapatan. Selepas menghantarnya, rekod Serahkan wang dipegang.") }
        if savesHere { return tr("都填好了，点 ✓ 保存。", "All set. Tap ✓ to save.", "Semua siap. Ketik ✓ untuk simpan.") }
        return tr("下一步核对用途及关联账目。", "Next, review the purpose and linked entries.", "Seterusnya semak tujuan dan rekod berkaitan.")
    }
    /// The amount, once this page can save it.
    private var readyCents: Int? { savesHere && missing == nil && !model.isWorking(workKey) ? receivedCents : nil }
    /// My own cash moves from the pocket to the bank; what Cash never had on record is cash that wasn't noted down.
    private var ownCashWords: String {
        let rule: String = tr("从“现金”转到银行，不算收入。", "It moves from Cash to the bank, and isn't income.", "Ia berpindah dari Tunai ke bank, dan bukan pendapatan.")
        let kept: Int = model.ledger.cashAccount.map { model.ledger.bankBalance($0) } ?? 0
        guard receivedCents > kept, model.ledger.cashAccount != nil else { return rule }
        let had: String = money(max(0, kept))
        return rule + " " + tr("现金账户只有 \(had)，存入后会是 RM0.00。", LocalizedPhrase("Cash has \(had) on record, so it will stand at RM0.00."), "Tunai mempunyai \(had) dalam rekod, jadi ia akan menjadi RM0.00.")
    }
    private func save() {
        switch answer {
        case "repayment": saveRepayment()
        case "cash": saveOwnCash()
        case "held": saveParts([ReceiptPart(purpose: "credit", cents: receivedCents, person: senderName)])
        case "several": saveParts(split.receiptParts(total: receivedCents))
        default: saveIncome()
        }
    }
    private func saveOwnCash() {
        guard missing == nil, let accountID else { return }
        let id: String = draftID, cents: Int = receivedCents, date: Date = date
        let name: String = model.ledger.bankAccounts.first { $0.id == accountID }?.name ?? ""
        model.perform(key: workKey, action: { try $0.recordCashMove(.into, accountID: accountID, cents: cents, date: date, id: id) }, completion: { _ in
            let cash: String = model.ledger.cashAccount?.name ?? tr("现金", "Cash", "Tunai")
            model.showSaved(message: SavedWords.amount(cents, hidden: SavedWords.hidden), detail: cash + " → " + name, moment: .saved(cents: cents))
            dismiss()
        }, failure: { error = $0.localizedDescription })
    }
    /// The money and everything it was, in one write.
    private func saveParts(_ parts: [ReceiptPart]) {
        guard missing == nil, let accountID else { return }
        let id: String = draftID, sender: String = senderName, cents: Int = receivedCents, date: Date = date
        let percent: Int? = IncomeBudgetSettings.autoPercent
        model.perform(key: workKey, action: { (ledger: inout Ledger) throws -> (doubtful: Bool, outcome: IncomeBudgetOutcome?) in
            let noticeID: String = try ledger.addManualReceipt(id: id, sender: sender, cents: cents, date: date, accountID: accountID)
            if ledger.tngNotices.contains(where: { $0.id == noticeID && $0.possibleDuplicate }) { return (true, nil) }
            try ledger.allocateReceipt(id: noticeID, parts: parts, date: date)
            guard parts.contains(where: { $0.purpose == "income" }) else { return (false, nil) }
            return (false, try ledger.settleNewIncome(source: IncomeSourceKey.notice(noticeID), autoPercent: percent))
        }, completion: { result in
            if result.doubtful { savedID = id; return }
            if let outcome = result.outcome { model.presentIncomeOutcome(outcome) }
            else {
                let owner: String? = parts.first { $0.purpose == "credit" }?.person
                let words: String = owner.map { HeldWords.after(model.ledger.heldMoney(for: $0), name: $0) } ?? ""
                model.showSaved(message: SavedWords.amount(cents, hidden: SavedWords.hidden), detail: words, moment: .received)
            }
            dismiss()
        }, failure: { error = $0.localizedDescription })
    }
    private func fill(from entry: IncomeEntry) {
        sender = entry.source
        incomeKind = entry.kind
        if accountID == nil || !accountByHand, let last = entry.bankAccountID, model.ledger.bankAccounts.contains(where: { $0.id == last }) { accountID = last }
    }
    /// Records the money and what it was in one write. Money that looks recorded already goes to the page that shows both.
    private func saveIncome() {
        guard missing == nil, let accountID else { return }
        let id: String = draftID, sender: String = senderName, amount: String = amount, date: Date = date
        let kind: IncomeKind = answer == "allowance" ? .allowance : incomeKind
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
        let draftID = draftID, sender = senderName, amount = amount, date = date
        model.perform(key: workKey, action: { ledger in
            try ledger.addManualReceipt(id: draftID, sender: sender, cents: toCents(amount), date: date, accountID: accountID)
        }, completion: { savedID = $0 })
    }
    private var paybackSection: some View {
        Section(tr("还的是", "This pays back", "Ini membayar balik")) {
            ForEach(payback) { line in PaybackRow(line: line) }
            if otherDebts {
                Button(tr("换成别的账目", "Choose other entries", "Pilih rekod lain")) { goOn() }
                    .disabled(missing != nil || model.isWorking(workKey))
                    .accessibilityIdentifier("receipt.others")
            }
        }
    }
    private func choose(_ face: FriendFaces.Face) {
        sender = face.name
        guard answer != "held", entryType != "receipt", amount.isEmpty || amount == filledAmount else { return }
        // Owing each other, a friend may well have paid the difference: then the amount stays to be typed.
        let friend: FriendBalance? = model.friends.first { $0.id == face.id }
        filledAmount = friend.map { $0.payable == 0 ? Currency.input($0.owed, "MYR") : "" } ?? ""
        amount = filledAmount
    }
    var body: some View {
        if let savedID {
            if entryType == "refund" { FinancialNoticeReviewView(id: savedID, initialPurpose: "refund") }
            else { TNGIncomingView(id: savedID, initialPurpose: answer) }
        }
        else {
            Form {
                ManualEntryTypeSection(selection: $entryType, company: AmountCompany(picked: incomeKind.rawValue + cashWas, saving: model.isWorking(workKey))) {
                    EntryAmountRow(amount: amount, sum: sum, currency: "MYR", tint: IncomeStyle.tint) {
                        AmountField(amount: $amount, sum: $sum, typing: typing).focused($typing)
                            .accessibilityLabel(tr("金额", "Amount", "Amaun")).accessibilityIdentifier("receipt.amount")
                    }
                }
                if cashIn {
                    Section {
                        let ids: [String] = ["cash", "income", "held", "repayment", "allowance", "several"]
                        PurposeTiles(answers: ids.map { PurposeAnswer.answer($0, incoming: true) }, selection: $cashWas).padding(.vertical, 4)
                    } header: { Text(tr("这笔现金是什么？", "What was this cash?", "Tunai ini wang apa?")).foregroundStyle(IslandTheme.quiet) }
                }
                if answer == "income" { Section { IncomeKindGrid(selection: $incomeKind).padding(.vertical, 4) } }
                Section {
                    let faces: [FriendFaces.Face] = payers
                    if !faces.isEmpty {
                        FriendFaces(title: answer == "held" ? tr("谁的钱？", "Whose money is it?", "Wang siapa?") : tr("谁付给你？", "Who paid you?", "Siapa yang membayar anda?"),
                                    faces: faces, chosen: friendKey(sender)) { choose($0) }
                    }
                    if asksSender { TextField(senderPrompt, text: $sender).accessibilityIdentifier("receipt.sender") }
                    if answer == "income", !cashIn, sender.isEmpty {
                        let known: [IncomeEntry] = IncomeSuggestions.recent(model.ledger)
                        if !known.isEmpty { IncomeSourceChips(entries: known) { fill(from: $0) } }
                    }
                    BankAccountPicker(selection: Binding(get: { accountID }, set: { accountID = $0; accountByHand = true }), side: .into, suggested: !accountByHand)
                    DatePicker(tr("到账日期", "Received date", "Tarikh diterima"), selection: $date, in: ...Date())
                } footer: {
                    Text(hint).foregroundStyle(IslandTheme.quiet)
                }
                if answer == "several" { ReceiptSplitSections(split: $split, total: receivedCents, date: date) }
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
                .startsTyping($typing, form: entryType) { amount.isEmpty && (answer != "repayment" || payers.isEmpty) }
                .numberPadBar(saves: readyCents, sum: typing ? SumKeys(sum: $sum, amount: $amount) : nil, action: save)
                .onAppear {
                    guard !initialized else { return }
                    initialized = true
                    date = min(initialDate, Date())
                    accountID = UsualAccount.receiving(model.ledger)
                }
                // Each account earns its own interest, so that one is always asked.
                .onChange(of: incomeKind) { _, now in
                    guard !accountByHand else { return }
                    if now == .interest { accountID = nil }
                    else if accountID == nil { accountID = UsualAccount.receiving(model.ledger) }
                }
                .onChange(of: cashWas) { _, now in
                    typing = false
                    // Cash is rarely a salary; the kinds are right there to say otherwise.
                    if now == "income" { incomeKind = .other }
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
            Text(recordDay(entry.date) + " · " + state).font(.footnote).foregroundStyle(IslandTheme.quiet)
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
    @State private var accountByHand = false
    @State private var distinct = false
    @State private var initialized = false
    @State private var error: String?
    @FocusState private var typing: Bool
    @State private var sum = AmountSum()
    /// Something bought for somebody, rather than money handed to them: the shop and category are kept.
    private var paidFor: Bool { entryType == "paidFor" }
    @State private var shop = ""
    @State private var category = "其他"
    @State private var categoryByHand = false
    /// Their own money, which I hold already, can pay it back at once.
    @State private var usesHeld = true
    private var held: Int { paidFor ? model.ledger.heldMoney(for: borrower) : 0 }
    /// Recorded by itself already: the payment stays as it is, only whose it was changes.
    private var recorded: Expense? { paidFor ? notice?.expenseID.flatMap { model.expense(id: $0) } : nil }
    private var formTitle: String {
        if showsTypePicker { return EntryKindButton.pageTitle }
        return paidFor ? EntryPurpose.paidFor.label : tr("借钱给人", "Lend money", "Pinjamkan wang")
    }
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
                EntryAmountRow(amount: amount, sum: sum, currency: "MYR") {
                    AmountField(amount: $amount, sum: $sum, typing: typing).focused($typing).disabled(recorded != nil).accessibilityIdentifier("loan.amount")
                        .accessibilityLabel(tr("金额", "Amount", "Amaun"))
                }
            }
            Section {
                if !model.friends.isEmpty {
                    FriendFaces(title: paidFor ? tr("帮谁付？", "Who was it for?", "Untuk siapa?") : tr("借给谁？", "Who borrows it?", "Siapa yang meminjam?"), faces: model.friends.map { FriendFaces.Face(id: $0.id, name: $0.name) },
                                chosen: friendKey(borrower)) { borrower = $0.name }
                }
                TextField(paidFor ? tr("帮谁付？姓名", "Their name", "Nama mereka") : tr("借款人", "Borrower", "Peminjam"), text: $borrower)
                    .accessibilityIdentifier("loan.borrower")
                if paidFor {
                    TextField(tr("付给哪家店？（可选）", "Shop or what it was (optional)", "Kedai atau perkara (pilihan)"), text: $shop)
                        .accessibilityIdentifier("paidFor.shop")
                    Picker(tr("分类", "Category", "Kategori"), selection: Binding(get: { category }, set: { category = $0; categoryByHand = true })) {
                        ForEach(model.ledger.categoryNames, id: \.self) { item in model.ledger.categoryChoice(item).tag(item) }
                    }.pickerStyle(.navigationLink)
                }
                DatePicker(tr("日期", "Date", "Tarikh"), selection: $date, in: ...Date()).disabled(recorded != nil)
                BankAccountPicker(selection: Binding(get: { accountID }, set: { accountID = $0; accountByHand = true }), side: .from, suggested: !accountByHand).disabled(recorded != nil)
                if held > 0 {
                    let kept: String = money(held)
                    Toggle(tr("用我替对方保管的 \(kept) 抵扣", LocalizedPhrase("Pay it from the \(kept) I hold for them"), "Bayar daripada \(kept) yang saya pegang"), isOn: $usesHeld)
                        .accessibilityIdentifier("paidFor.held")
                }
            } footer: {
                Text(paidFor ? tr("钱从你的账户付出，对方欠你全额，不算你的消费。", "It leaves your account, they owe you all of it, and it isn't your spending.", "Ia keluar dari akaun anda, mereka berhutang semuanya, dan ia bukan belanja anda.") : tr("扣除付款账户余额，记为对方欠款，不计消费。", "Deducts from the payment account and tracks money owed to you, without counting as spending.", "Tolak daripada akaun bayaran dan rekod hutang kepada anda, bukan belanja.")).foregroundStyle(IslandTheme.quiet)
            }
            if notice?.possibleDuplicate == true {
                Toggle(tr("已核对，这是另一笔真实交易", "Checked: this is a separate real transaction", "Disemak: ini transaksi sebenar yang berasingan"), isOn: $distinct)
            }
        }.yuejiListSurface().entryFormSpacing().navigationTitle(formTitle)
            .navigationBarTitleDisplayMode(.inline)
            .carriesAmount($amount, active: showsTypePicker)
            .startsTyping($typing) { showsTypePicker && amount.isEmpty }
            .numberPadBar(saves: readyCents, sum: typing ? SumKeys(sum: $sum, amount: $amount) : nil, action: save)
            .disabled(model.isWorking(workKey))
            .onAppear {
                guard !initialized else { return }; initialized = true
                borrower = original?.shares.first?.name ?? seed?.shares.first?.name ?? (paidFor ? "" : notice?.party ?? "")
                shop = recorded?.merchant ?? notice?.party ?? ""
                if let recorded { category = recorded.category; categoryByHand = true } else { guessShopCategory() }
                if let cents = original?.cents ?? seed?.cents ?? notice?.cents { amount = Currency.input(cents, "MYR") }
                date = original?.date ?? seed?.date ?? notice?.date ?? initialDate
                accountID = original?.bankAccountID ?? seed?.bankAccountID ?? notice?.bankAccountID
                accountByHand = original != nil || notice != nil || accountID != nil
                if !accountByHand { accountID = UsualAccount.paying(model.ledger) }
            }
            .onChange(of: shop) { _, _ in guessShopCategory() }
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
    private func guessShopCategory() {
        guard !categoryByHand else { return }
        category = model.ledger.merchantCategories[friendKey(shop)] ?? guessCategory(shop)
    }
    private func savePaidFor() {
        guard let cents = readyCents else { return }
        let borrower = borrower, shop = shop, category = category, date = date, accountID = accountID, distinct = distinct
        let notice = notice
        let usesHeld: Bool = usesHeld && held > 0
        model.perform(key: workKey, action: { ledger in
            if let notice, ledger.tngNotices.first(where: { $0.id == notice.id }) != notice {
                throw LedgerError.invalid("Record changed. Reopen it.")
            }
            return try ledger.recordPaidFor(friend: borrower, shop: shop, cents: cents, date: date, category: category, accountID: accountID,
                                            noticeID: notice?.id, usesHeld: usesHeld, distinctConfirmed: distinct)
        }, completion: { id in
            model.highlightSavedExpense(id); onSaved?(); dismiss()
            model.showSaved(detail: SavedWords.friend(model.friends.first { $0.id == friendKey(borrower) }, name: borrower), moment: .saved(cents: cents))
        }, failure: { error = $0.localizedDescription })
    }
    private func save() {
        if paidFor { savePaidFor(); return }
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
                                 message: tr("没有未结的欠款。要分账，先记下那笔消费，再加上一起分的人。", "Nobody has anything open. To share a cost, add the expense first, then the people who share it.", "Tiada hutang terbuka. Untuk berkongsi kos, tambah belanja dahulu, kemudian orang yang berkongsi."),
                                 mood: .excited)
                    .listRowBackground(Color.clear)
            } else {
                people(open.filter { $0.owed == 0 }, title: tr("你欠对方", "You owe", "Anda berhutang"), direction: .outgoing)
                // Both ways: what they owe and what the person owes are taken off each other.
                people(open.filter { $0.owed > 0 && $0.payable > 0 }, title: tr("互相欠款", "You owe each other", "Saling berhutang"), direction: .neutral)
                people(open.filter { $0.payable == 0 }, title: tr("对方欠你", "They owe you", "Mereka berhutang"), direction: .neutral)
                Section {} footer: {
                    Text(tr("还款只减少欠款，不算收入或消费。", "Paying back only reduces the debt. It is not income or spending.", "Bayaran balik hanya mengurangkan hutang. Ia bukan pendapatan atau belanja.")).foregroundStyle(IslandTheme.quiet)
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
            Text(facts).font(.footnote).foregroundStyle(IslandTheme.quiet).fixedSize(horizontal: false, vertical: true)
            if let preview = RepaymentPurchasePreview.make(record.lines.filter { $0.applied != 0 }.map(\.expense)) {
                Text(tr("用于：", "For: ", "Untuk: ") + preview.label)
                    .font(.footnote).foregroundStyle(IslandTheme.quiet).lineLimit(3)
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
    private var settledMessage: String {
        var name: String = key
        for friend in model.friends where friend.id == key { name = friend.name }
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
                            .font(.subheadline).foregroundStyle(IslandTheme.quiet)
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
                        Button(tr("只记录对方还款", "Record only their repayment", "Rekod bayaran balik mereka sahaja")) { route = .repayment }
                    } footer: {
                        Text(tr("结算会先抵扣双方欠款，只转差额。", "Settle offsets the two first, so only the difference is paid.", "Selesaikan akan menolak kedua-duanya dahulu, jadi hanya beza dibayar.")).foregroundStyle(IslandTheme.quiet)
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
                                Button(tr("取消", "Cancel", "Batal")) {
                                    FriendFollowUp.cancel(key)
                                    self.followUp = nil
                                }.buttonStyle(.borderless)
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
                            NavigationLink { SettlementDetailView(id: record.id) } label: {
                                RecordRow(symbol: record.active ? "checkmark" : "arrow.uturn.backward", color: record.active ? IslandPalette.mint : IslandPalette.pebble, title: record.paymentTitle) {
                                    TransactionAmount(cents: abs(record.transfer), direction: record.accountDirection)
                                } details: {
                                    Text(recordDay(record.date) + (record.active ? "" : tr(" · 已撤销", " · Undone", " · Dibatalkan"))).font(.footnote).foregroundStyle(IslandTheme.quiet)
                                }
                            }
                        }
                    }
                }
                Section {
                    NavigationLink { FriendSpendingView(friend: key) } label: {
                        IslandRowLabel(title: tr("花在哪里", "Spending by category", "Belanja mengikut kategori"), symbol: "chart.pie.fill", color: IslandPalette.sky)
                    }
                }
            }
        }.yuejiListSurface().navigationTitle(tr("对方余额", "Their balance", "Baki setiap orang")).navigationBarTitleDisplayMode(.inline)
            .navigationDestination(item: $route) { route in
                switch route {
                case .settle: SettlementSelectionView(friend: key, done: { self.route = nil })
                case .repayment: SettlementSelectionView(friend: key, repaymentDirection: .incoming, done: { self.route = nil })
                case .statement: FriendStatementView(key: key)
                }
            }
            .sheet(item: $reminder) { item in ActivityShareSheet(items: [item.text]).presentationDetents([.medium, .large]) }
            .sheet(isPresented: $showingQR) { PaymentQRView(amount: netOwed) }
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
                Text(tr("请在 iPhone 设置里允许 YueJi 发送通知。", "Allow notifications for YueJi in iPhone Settings.", "Benarkan pemberitahuan untuk YueJi dalam Tetapan iPhone."))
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
            Text(money(open ? abs(item.balance) : part)).foregroundStyle(open ? Color.primary : IslandTheme.quiet)
        } details: {
            Text(FriendWords.owes(item.balance) + " · " + recordDay(item.expense.date)).font(.footnote)
                .foregroundStyle(item.balance < 0 ? IslandPalette.pumpkin : IslandTheme.quiet)
            if left > 0 {
                Text(tr("保留未结余额", "Left outstanding", "Baki belum selesai") + " " + money(left)).font(.footnote).foregroundStyle(IslandPalette.pumpkin).monospacedDigit()
            }
            Text(payer).font(.footnote).foregroundStyle(IslandTheme.quiet).monospacedDigit()
            if let preview = item.expense.itemPreview {
                Text(preview.names + (preview.remaining > 0 ? " · " + preview.moreLabel : ""))
                    .font(.footnote).foregroundStyle(IslandTheme.quiet).lineLimit(2)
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
    @State private var undo: (String, String, String, Bool)?
    @State private var openedFriend: String?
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
                .rowInk().contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(item.friend + tr("：", ": ", ": ") + tr("余额与结算", "Balance & settling", "Baki & penyelesaian"))
            if let share, item.balance != 0 {
                Button { target = RepayTarget(expense: item.expense, share: share) } label: {
                    RowPill(title: item.balance > 0 ? tr("还款", "Repay", "Bayar") : tr("退回", "Return", "Pulangkan")).target
                }
                .buttonStyle(TilePressStyle())
                .accessibilityLabel(item.balance > 0 ? tr("单笔还款", "Repay this item", "Bayar rekod ini") : tr("退回对方", "Return to them", "Pulangkan kepada mereka"))
            }
        }
    }
    /// Money that has already gone back or forth for it.
    private func moved(_ title: String, _ amount: TransactionAmount, undo action: @escaping () -> Void) -> some View {
        HStack(spacing: 8) {
            Text(title).foregroundStyle(IslandTheme.quiet)
            amount
            Spacer(minLength: 8)
            Button(tr("撤销", "Undo", "Batal"), action: action).buttonStyle(.borderless)
        }
        .font(.subheadline)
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
                            moved(dateLabel(payment.date), TransactionAmount(cents: payment.cents, direction: .incoming)) { undo = (item.expense.id, share.id, payment.id, false) }
                        }
                        ForEach(share.returns ?? []) { payment in
                            moved(tr("已退回", "Returned", "Dipulangkan"), TransactionAmount(cents: payment.cents, direction: .outgoing)) { undo = (item.expense.id, share.id, payment.id, true) }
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

/// Settling with a friend: the amount first, everything open already ticked, then one look before it is confirmed.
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
            coverSection(debts, left: stillOpen(chosen, net: net, typed: typed))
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
                    .font(.subheadline.weight(.medium)).foregroundStyle(IslandTheme.quiet)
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
            .font(.subheadline).foregroundStyle(IslandTheme.quiet).monospacedDigit()
            .fixedSize(horizontal: false, vertical: true)
        }
    }
    /// What the typed amount leaves open, or that it is too much.
    @ViewBuilder private func amountNote(_ net: Int, typed: Int?) -> some View {
        if let typed, net != 0, typed != abs(net) {
            let gap: String = money(abs(abs(net) - typed)).unbrokenAmounts
            Text(typed > abs(net) ? tr("比所选账目多 ", "More than the selected items by ", "Melebihi rekod dipilih sebanyak ") + gap
                 : tr("还会剩下 ", "Still open afterwards: ", "Masih berbaki selepas ini: ") + gap)
                .font(.subheadline).foregroundStyle(typed > abs(net) ? IslandPalette.pumpkin : IslandTheme.quiet)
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
                 : tr("欠款和账户余额一起更新，不算消费。", "Updates the debts and the account. It isn't counted as spending.", "Hutang dan akaun dikemas kini. Tidak dikira sebagai belanja.")).foregroundStyle(IslandTheme.quiet)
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
                Image(systemName: chosen ? "checkmark.circle.fill" : "circle")
                    .font(.title2).foregroundStyle(chosen ? IslandTheme.accent : Color(uiColor: .tertiaryLabel))
                    .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                    .accessibilityHidden(true)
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
            if items.isEmpty { Text(tr("没有未结清账目", "No outstanding items", "Tiada rekod belum selesai")).foregroundStyle(IslandTheme.quiet) }
        } header: {
            if items.count > 1 {
                let all: Set<String> = everything(items, on: date)
                let full: Bool = !all.isEmpty && all.isSubset(of: selected)
                HStack {
                    Text(tr("包括这些账目", "What it covers", "Rekod yang diliputi")).foregroundStyle(IslandTheme.quiet)
                    Spacer(minLength: 12)
                    Button(full ? tr("全不选", "Select none", "Nyahpilih semua") : tr("全选", "Select all", "Pilih semua")) { selected = full ? [] : all }
                        .buttonStyle(.borderless).font(.subheadline)
                }.textCase(nil)
            }
        } footer: {
            if items.count > 1 { Text(tr("没有勾选的账目保持不变。", "Items without a tick stay as they are.", "Rekod tanpa tanda kekal seperti sedia ada.")).foregroundStyle(IslandTheme.quiet) }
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
            .navigationTitle(entryType != nil ? EntryKindButton.pageTitle : tr("退钱给别人", "Return money to someone", "Pulangkan wang kepada seseorang"))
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
                Text(tr("暂无待退给别人的款项。先关联商家退款与原账单，并保留对方原来的还款记录。", "No money is due back to anyone. Link the merchant refund to the original purchase and keep their earlier payment.", "Tiada wang perlu dipulangkan. Pautkan bayaran balik peniaga kepada pembelian asal dan kekalkan bayaran mereka terdahulu."))
                    .foregroundStyle(IslandTheme.quiet)
            }
        }
    }

    private func refundRow(_ item: FriendDebtItem) -> some View {
        Toggle(isOn: selectionBinding(for: item.id)) {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.expense.displayName).fontWeight(.semibold)
                Text(money(-item.balance) + " · " + recordDay(item.expense.date)).font(.footnote).foregroundStyle(IslandTheme.quiet).monospacedDigit()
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
            Text(dateLabel(payment.date)).foregroundStyle(IslandTheme.quiet)
        } else if paymentID == nil {
            VStack(alignment: .leading, spacing: 0) {
                Text(tr("已退金额", "Amount returned", "Amaun dipulangkan")).font(.subheadline.weight(.medium)).foregroundStyle(IslandTheme.quiet)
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
            Text(tr("原收款保留。退钱后扣减付款账户和待退余额，不计消费。", "The original receipt stays. Returning money reduces the payment account and amount due back, without counting as spending.", "Penerimaan asal kekal. Pulangan mengurangkan akaun bayaran dan baki pulangan, bukan belanja.")).foregroundStyle(IslandTheme.quiet)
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
            Text(money(abs(line.applied))).foregroundStyle(line.applied == 0 ? IslandTheme.quiet : Color.primary)
        } details: {
            Text(owed + " · " + recordDay(line.expense.date)).font(.footnote).foregroundStyle(IslandTheme.quiet)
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
                            Text(dateLabel(plan.date)).font(.subheadline).foregroundStyle(IslandTheme.quiet)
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
                        Text(tr("确认后更新欠款和所选账户，不会重复计算消费。", "Confirmation updates the debts and selected account without counting spending again.", "Pengesahan mengemas kini hutang dan akaun dipilih tanpa mengira belanja sekali lagi.")).foregroundStyle(IslandTheme.quiet)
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
            NavigationLink(tr("手动关联付款", "Link payment manually", "Pautkan bayaran secara manual")) { SettlementPaymentLinkView(settlementID: id) }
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
                        Text(dateLabel(record.date)).font(.subheadline).foregroundStyle(IslandTheme.quiet)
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
                        Text(record.transfer > 0 ? tr("钱进了", "Went into", "Masuk ke") : tr("从哪付的", "Paid from", "Dibayar dari")).foregroundStyle(IslandTheme.quiet)
                    }
                }
                Section {
                    ForEach(record.lines.filter { $0.applied != 0 }) { line in covered(line) }
                } header: { Text(tr("包括这些账目", "What it covered", "Rekod yang diliputi")).foregroundStyle(IslandTheme.quiet) }
                Section {
                    DisclosureGroup(tr("完整计算", "Full calculation", "Pengiraan penuh"),
                                    isExpanded: $calculationExpanded.animation(reduceMotion || !animations ? nil : YueJiMotion.detail)) {
                        ForEach(record.lines) { line in
                            VStack(alignment: .leading, spacing: 6) {
                                Text(line.expense.displayName).font(.headline)
                                Text(dateLabel(line.expense.date) + " · " + line.expense.categorySummary).font(.caption).foregroundStyle(IslandTheme.quiet)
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
                         : tr("结算不是消费或收入。原始消费保留。", "A settlement is neither spending nor income. Original expenses stay.", "Penyelesaian bukan belanja atau pendapatan. Belanja asal kekal.")).foregroundStyle(IslandTheme.quiet)
                }
                if record.active {
                    Section {
                        Button(tr("撤销此结算", "Undo this settlement", "Batalkan penyelesaian ini"), role: .destructive) { undo = true }
                            .confirmationDialog(tr("恢复欠款？原消费不变，银行付款保留并恢复待确认，不会重复记账。", "Restore debts? Spending stays unchanged. The bank payment remains for review and is never duplicated.", "Pulihkan hutang? Belanja kekal. Bayaran bank kekal untuk semakan dan tidak digandakan."), isPresented: $undo, titleVisibility: .visible) {
                                Button(tr("确认撤销", "Confirm undo", "Sahkan pembatalan"), role: .destructive) { model.perform(key: "settlement-" + id, action: { [id] in try $0.undoSettlement(id: id) }, completion: { _ in model.showSaved(moment: .returned) }) }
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
            } else { Text(tr("记录不存在", "Record not found", "Rekod tidak ditemui")) }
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
                                Text(dateLabel(notice.date) + " · " + (notice.party ?? "")).font(.caption).foregroundStyle(IslandTheme.quiet)
                                if let reference = notice.bankReference { Text(reference).font(.caption).foregroundStyle(IslandTheme.quiet) }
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
                        Text(tr("这笔付款之前自动记成了消费。确认后会改成结算，那笔消费会移除。", "This payment was recorded as spending. Confirming turns it into a settlement and removes that spending.", "Bayaran ini direkod sebagai belanja. Pengesahan menukarnya kepada penyelesaian dan membuang belanja itu."))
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
                NavigationLink { NoticeNetSettlementView(noticeID: noticeID, friend: friend.id) } label: { FriendBalanceRow(friend: friend) }
            }
            if friends.isEmpty {
                Text(tr("没有可结算的欠款，请先记录原账目及分账。", "No debts to settle. Record the original entries and shares first.", "Tiada hutang untuk diselesaikan. Rekod transaksi asal dan bahagian dahulu."))
                    .foregroundStyle(IslandTheme.quiet)
            }
        }.yuejiListSurface().navigationTitle(tr("选择对象", "Choose a person", "Pilih orang"))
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
                                Text(dateLabel(plan.date)).font(.subheadline).foregroundStyle(IslandTheme.quiet)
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
                        Section { Text(planError).foregroundStyle(IslandTheme.quiet) }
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
                    NavigationLink(tr("退钱给对方", "Return money to someone", "Pulangkan wang kepada seseorang")) {
                        RefundFriendPaymentView(initialNoticeID: notice.id)
                    }
                }
                NavigationLink(tr("关联已有结算", "Link an existing settlement", "Pautkan penyelesaian sedia ada")) {
                    List {
                        ForEach(model.ledger.settlements.filter { $0.active && $0.paymentNoticeID == nil && $0.transfer != 0 && abs($0.transfer) == notice.cents && ($0.transfer > 0 ? notice.kind == "incoming" : ["payment", "transfer"].contains(notice.kind)) }) { record in
                            NavigationLink(record.name + " · " + dateLabel(record.date)) { SettlementPaymentLinkView(settlementID: record.id, initialNoticeID: notice.id) }
                        }
                        Text(tr("先在对方的页面预览并确认结算，再手动选择付款。", "Review and confirm a settlement on their page first, then select its payment manually.", "Semak dan sahkan penyelesaian di halaman mereka dahulu, kemudian pilih bayaran secara manual.")).font(.footnote).foregroundStyle(IslandTheme.quiet)
                    }.yuejiListSurface().navigationTitle(tr("选择结算", "Choose settlement", "Pilih penyelesaian"))
                }
            }
        }
    }
}
