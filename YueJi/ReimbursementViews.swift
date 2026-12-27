import SwiftUI

/// The confirmation line for a reimbursement, naming any money kept as extra income.
func reimbursementConfirmMessage(extra: Int) -> String {
    guard extra > 0 else { return tr("更新所选账目的报销进度，不计收入。", "Update selected claims without adding income.", "Kemas kini tuntutan dipilih tanpa pendapatan.") }
    let amount = money(extra)
    return tr("更新所选账目的报销进度，多出的 \(amount) 记为额外收入。", "Update selected claims. The extra \(amount) counts as income.", "Kemas kini tuntutan dipilih. Lebihan \(amount) dikira sebagai pendapatan.")
}

/// One selection flow shared by both notification review screens. Money above the chosen
/// claims is kept as extra income; the review screens work it out the same way.
struct ReimbursementMatchFields: View {
    @EnvironmentObject private var model: LedgerModel
    let party: String
    let cents: Int
    @Binding var selected: Set<String>
    private var suggested: Set<String> { model.ledger.suggestedReimbursements(party: party, cents: cents) }
    private var difference: Int { model.ledger.reimbursementRounding(cents: cents, selected: selected) }
    private var preview: [ReimbursementAllocation]? { try? model.ledger.previewReimbursement(cents: cents, date: Date(), selected: selected, roundingCents: difference) }
    var body: some View {
        if selected.isEmpty, !suggested.isEmpty {
            Button {
                selected = suggested
            } label: {
                IslandRowLabel(title: tr("使用推荐账目", "Use suggested claims", "Guna tuntutan dicadangkan"), symbol: "sparkles", color: IslandPalette.lavender)
            }
            Text(model.ledger.openReimbursements().filter { suggested.contains($0.id) }.map(\.displayName).joined(separator: " · "))
                .font(.caption).foregroundStyle(.secondary).lineLimit(2)
        }
        NavigationLink {
            ReimbursementMatchPicker(cents: cents, selected: $selected)
        } label: {
            LabeledContent(tr("选择报销账目", "Choose claim entry", "Pilih rekod tuntutan"), value: selected.isEmpty ? tr("请选择", "Choose", "Pilih") : String(selected.count))
        }.accessibilityIdentifier("notice.reimbursement.entry")
        if let preview {
            ForEach(preview) { line in
                LabeledContent(model.expense(id: line.expenseID)?.displayName ?? "", value: money(line.cents))
                    .font(.subheadline)
            }
            if difference > 0 {
                LabeledContent(tr("多出的金额 · 额外收入", "Extra · counts as income", "Lebihan · dikira pendapatan"), value: money(difference))
                    .font(.subheadline).foregroundStyle(IslandPalette.mint)
                    .accessibilityIdentifier("reimbursement.extraIncome")
            }
        } else if !selected.isEmpty {
            Text(tr("请调整所选账目，使本次到账金额可以分配。", "Adjust your selection to cover this receipt.", "Laraskan pilihan untuk meliputi penerimaan ini."))
                .font(.caption).foregroundStyle(IslandPalette.pumpkin)
        }
    }
}

private struct ReimbursementMatchPicker: View {
    @EnvironmentObject private var model: LedgerModel
    @Environment(\.dismiss) private var dismiss
    let cents: Int
    @Binding var selected: Set<String>
    @State private var search = ""
    private var entries: [Expense] { model.ledger.openReimbursements() }
    private var filteredEntries: [Expense] {
        entries.filter { entry in
            search.isEmpty || entry.displayName.localizedCaseInsensitiveContains(search)
                || (entry.reimbursement?.recipient.localizedCaseInsensitiveContains(search) ?? false)
        }
    }
    private var fits: Bool {
        let extra: Int = model.ledger.reimbursementRounding(cents: cents, selected: selected)
        return (try? model.ledger.previewReimbursement(cents: cents, date: Date(), selected: selected, roundingCents: extra)) != nil
    }
    /// What the ticked claims come to beside the money that arrived.
    private var tally: String {
        guard !selected.isEmpty else { return tr("勾选这笔钱报销的账目", "Tick what this money pays back", "Tandakan apa yang dibayar balik oleh wang ini") }
        guard fits else { return tr("请调整所选账目，使本次到账金额可以分配。", "Adjust your selection to cover this receipt.", "Laraskan pilihan untuk meliputi penerimaan ini.") }
        let picked: Int = entries.filter { selected.contains($0.id) }.reduce(0) { $0 + ($1.reimbursement?.outstanding ?? 0) }
        let chosen: String = money(picked)
        let first: String = tr("已选 \(chosen)", LocalizedPhrase("\(chosen) ticked"), "\(chosen) ditandakan")
        if cents > picked {
            let extra: String = money(cents - picked)
            return first + " · " + tr("多出 \(extra)", LocalizedPhrase("\(extra) extra"), "\(extra) lebih")
        }
        if picked > cents {
            let open: String = money(picked - cents)
            return first + " · " + tr("还差 \(open)", LocalizedPhrase("\(open) still to come"), "\(open) belum diterima")
        }
        return first
    }
    private func row(_ entry: Expense) -> some View {
        let on: Bool = selected.contains(entry.id)
        let company: String = entry.reimbursement?.recipient ?? ""
        let facts: String = [company, recordDay(entry.date)].filter { !$0.isEmpty }.joined(separator: " · ")
        return Button { if on { selected.remove(entry.id) } else { selected.insert(entry.id) } } label: {
            HStack(spacing: 12) {
                ChoiceTick(on: on)
                RecordRow(symbol: model.ledger.categorySymbol(entry.category), color: model.ledger.categoryTint(entry.category), title: entry.displayName) {
                    Text(money(entry.reimbursement?.outstanding ?? 0))
                } details: {
                    Text(facts).font(.footnote).foregroundStyle(.secondary)
                }
            }
            .contentShape(Rectangle())
        }
        .rowInk()
        .accessibilityAddTraits(on ? .isSelected : [])
    }
    var body: some View {
        List {
            Section {
                PageHeadline(title: tr("本次到账", "Received now", "Diterima sekarang"), cents: cents) {
                    Text(tally).font(.subheadline).foregroundStyle(selected.isEmpty || fits ? Color.secondary : IslandPalette.pumpkin)
                }
                .pageRow(top: 12, bottom: 12)
            }
            if entries.isEmpty {
                Section {
                    IslandEmptyState(title: tr("没有待报销账目", "No outstanding claims", "Tiada tuntutan tertunggak"), symbol: "doc.text")
                        .listRowBackground(Color.clear)
                }
            } else {
                Section {
                    ForEach(filteredEntries) { entry in row(entry) }
                } footer: {
                    FootNote(tr("可选多笔，先报销较早的账目，账目日期可在到账之后。多出的金额记为额外收入。", "Select one or more; earlier entries are reimbursed first, and an entry may be dated after the money arrived. Anything extra counts as income.", "Pilih satu atau lebih; rekod terdahulu dibayar dahulu, dan rekod boleh bertarikh selepas wang diterima. Lebihan dikira sebagai pendapatan."))
                }
            }
            Section {
                NavigationLink { ReimbursementEntryPicker() } label: {
                    IslandRowLabel(title: tr("找不到？添加报销账目", "Missing a claim? Add it", "Tiada tuntutan? Tambah"), symbol: "plus", color: IslandPalette.sky)
                }
            }
        }.yuejiListSurface().searchable(text: $search)
            .onChange(of: model.ledgerRevision) { _, _ in selected.formIntersection(Set(entries.map(\.id))) }
            .navigationTitle(tr("选择报销账目", "Choose claim entry", "Pilih rekod tuntutan"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) {
                Button(tr("完成", "Done", "Selesai"), systemImage: "checkmark") { dismiss() }
                    .disabled(!fits)
            } }
    }
}

struct ReimbursementStatusBadge: View {
    @Environment(\.locale) private var locale
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    let claim: ReimbursementClaim
    private var complete: Bool { claim.outstanding == 0 }
    var body: some View {
        let _ = locale.identifier
        Label(claim.status, systemImage: complete ? "checkmark.circle.fill" : "clock").labelStyle(.tight)
            .font(.caption.weight(.medium))
            .foregroundStyle(complete ? IslandPalette.mint : IslandPalette.pumpkin)
            .contentTransition(reduceMotion ? .opacity : .symbolEffect(.replace))
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background((complete ? IslandPalette.mint : IslandPalette.pumpkin).opacity(0.12), in: Capsule())
            .animation(reduceMotion || !ElegantMotion.enabled ? nil : YueJiMotion.month, value: complete)
            .accessibilityIdentifier("reimbursement.status")
    }
}

struct ReimbursementDraftFields: View {
    @FocusState private var localFocus: ExpenseInputField?
    @Binding var enabled: Bool
    @Binding var recipient: String
    @Binding var amount: String
    var canRemove = true
    var friendPaid = false
    var sharedFocus: FocusState<ExpenseInputField?>.Binding? = nil
    private var focus: FocusState<ExpenseInputField?>.Binding { sharedFocus ?? $localFocus }
    var body: some View {
        Section {
            Toggle(tr("需要报销", "Reimbursable", "Boleh dituntut"), isOn: $enabled)
                .disabled(!canRemove)
                .accessibilityIdentifier("reimbursement.enabled")
            if enabled {
                TextField(tr("公司／报销对象", "Company / reimbursed by", "Syarikat / pembayar balik"), text: $recipient)
                    .focused(focus, equals: .reimbursementRecipient)
                    .accessibilityIdentifier("reimbursement.recipient")
                LabeledContent(tr("报销金额 · MYR", "Claim amount · MYR", "Amaun tuntutan · MYR")) {
                    TextField("0.00", text: $amount).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                        .focused(focus, equals: .reimbursementAmount)
                        .monospacedDigit().accessibilityIdentifier("reimbursement.amount")
                }
            }
        } header: {
            Text(tr("报销 · 选填", "Reimbursement · optional", "Tuntutan · pilihan"))
        } footer: {
            if friendPaid {
                Text(tr("可报销我的份额；与代付朋友的欠款单独结算。", "Claim your own share; settle the debt to the friend separately.", "Tuntut bahagian anda; selesaikan hutang kepada rakan secara berasingan."))
            } else if !canRemove {
                Text(tr("已有到账记录。取消报销前，请在报销详情中撤销这些记录。", "Undo receipts in reimbursement details before removing this claim.", "Batalkan penerimaan dalam butiran tuntutan sebelum membuang tuntutan."))
            } else {
                Text(tr("报销金额从个人消费和预算中排除；原付款保留，到账单独记录。", "Claimed amounts are excluded from personal spending and budgets. Original payment is kept; receipts are tracked separately.", "Amaun tuntutan dikecualikan daripada belanja peribadi dan bajet. Bayaran asal disimpan; penerimaan dijejak berasingan."))
            }
        }
    }
}

private actor ReimbursementProjection {
    static let shared = ReimbursementProjection()
    func entries(in ledger: Ledger) -> [Expense] {
        ledger.expenses.filter { $0.reimbursement != nil }
            .sorted { $0.date == $1.date ? $0.id < $1.id : $0.date > $1.date }
    }
}

struct ReimbursementsView: View {
    @EnvironmentObject private var model: LedgerModel
    @Environment(\.locale) private var locale
    @State private var entries: [Expense] = []
    @State private var loaded = false
    /// What has come back in full stands folded under what has not.
    @State private var showingReceived = false
    @State private var addingManual = false
    @State private var choosingEntry = false
    @ViewBuilder private func row(_ entry: Expense) -> some View {
        if let claim = entry.reimbursement {
            NavigationLink { ReimbursementDetailView(expenseID: entry.id) } label: {
                RecordRow(symbol: model.ledger.categorySymbol(entry.category), color: model.ledger.categoryTint(entry.category), title: entry.displayName) {
                    Text(money(claim.cents))
                } details: {
                    Text(claim.recipient + " · " + recordDay(entry.date)).font(.footnote).foregroundStyle(.secondary)
                    // Only a claim paid in part has more to say than its amount and its state.
                    if claim.outstanding > 0 && claim.received > 0 {
                        Text(tr("待到账：", "Outstanding: ", "Belum diterima: ") + money(claim.outstanding))
                            .font(.footnote).foregroundStyle(.secondary).monospacedDigit()
                    }
                    ReimbursementStatusBadge(claim: claim)
                }
            }
        }
    }
    var body: some View {
        let _ = locale.identifier
        let pending: [Expense] = entries.filter { ($0.reimbursement?.outstanding ?? 0) > 0 }
        let received: [Expense] = entries.filter { $0.reimbursement?.outstanding == 0 }
        List {
            // Nothing claimed yet: no zero, no empty bar and nothing to filter.
            if !entries.isEmpty { Section {
                let claimed: Int = entries.reduce(0) { $0 + ($1.reimbursement?.cents ?? 0) }
                let received: Int = entries.reduce(0) { $0 + ($1.reimbursement?.received ?? 0) }
                PageHeadline(title: tr("待到账垫付款", "Outstanding advances", "Pendahuluan belum diterima"),
                             cents: entries.reduce(0) { $0 + ($1.reimbursement?.outstanding ?? 0) }) {
                    if claimed > 0 {
                        ThinMeter(value: Double(received) / Double(claimed), tint: IslandPalette.mint, height: 8).padding(.vertical, 4)
                        Text(tr("已到账 ", "Received ", "Diterima ") + money(received) + " / " + money(claimed))
                            .font(.footnote).foregroundStyle(.secondary).monospacedDigit()
                    }
                }
                .pageRow(top: 12, bottom: 12)
            }.listSectionSpacing(8) }
            if !loaded {
                ReadingRow(label: tr("正在加载报销", "Loading reimbursements", "Memuatkan tuntutan"), size: 56, patient: true)
                    .frame(minHeight: 80).listRowBackground(Color.clear)
            } else if pending.isEmpty, !entries.isEmpty {
                IslandEmptyState(title: tr("全部收齐了", "All received", "Semua diterima"),
                    message: tr("没有待到账的报销。", "No claims are waiting for money.", "Tiada tuntutan yang menunggu wang."),
                    mood: .excited).listRowBackground(Color.clear)
            } else if entries.isEmpty {
                IslandEmptyState(title: tr("暂无报销记录", "No reimbursements", "Tiada tuntutan"),
                    message: tr("替别人先付的钱，记在这里跟进到账。", "Money you paid for someone else, followed until it is back.", "Wang yang anda dahulukan untuk orang lain, dijejak sehingga diterima."),
                    mood: .sleepy, symbol: "doc.text") {
                    VStack(spacing: 10) {
                        Button { choosingEntry = true } label: { Text(tr("从已有账目选择", "Choose an existing entry", "Pilih rekod sedia ada")).frame(maxWidth: .infinity) }.yuejiActionButton()
                        Button { addingManual = true } label: { Text(tr("手动新增", "Add one manually", "Tambah secara manual")).frame(maxWidth: .infinity) }.yuejiActionButton()
                    }
                    .fixedSize(horizontal: true, vertical: false)
                }.listRowBackground(Color.clear)
            }
            if !entries.isEmpty {
                Section {
                    ForEach(pending) { entry in row(entry) }
                    if !received.isEmpty {
                        DisclosureGroup(isExpanded: $showingReceived) {
                            ForEach(received) { entry in row(entry) }
                        } label: {
                            IslandRowLabel(title: tr("已收齐", "Received", "Diterima"), symbol: "checkmark", color: IslandPalette.mint, value: String(received.count))
                        }
                        .accessibilityIdentifier("reimbursement.received")
                    }
                }
            }
        }.yuejiListSurface()
            .navigationTitle(tr("报销管理", "Reimbursements", "Tuntutan bayaran balik"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button { choosingEntry = true } label: {
                            Label(tr("从已有账目申请报销", "Claim an existing entry", "Tuntut rekod sedia ada"), systemImage: "doc.text.magnifyingglass")
                        }
                        Button { addingManual = true } label: {
                            Label(tr("手动新增报销账目", "Add a manual claim entry", "Tambah rekod tuntutan manual"), systemImage: "square.and.pencil")
                        }
                    } label: {
                        Label(tr("新增报销", "Add claim", "Tambah tuntutan"), systemImage: "plus")
                    }
                    .accessibilityIdentifier("reimbursement.add")
                }
            }
            .navigationDestination(isPresented: $choosingEntry) { ReimbursementEntryPicker() }
            .sheet(isPresented: $addingManual) {
                ExpenseEditor(original: nil, startsReimbursement: true)
            }
            .task(id: model.ledgerRevision) {
                let ledger = model.ledger
                let prepared = await ReimbursementProjection.shared.entries(in: ledger)
                guard !Task.isCancelled else { return }
                entries = prepared
                loaded = true
            }
    }
}

private struct ReimbursementEntryPicker: View {
    @EnvironmentObject private var model: LedgerModel
    @State private var search = ""
    @State private var source = "all"
    private var entries: [Expense] {
        model.ledger.expenses.filter {
            $0.reimbursement == nil && $0.personal > 0 && !$0.isLoan &&
            (source == "all" || (source == "manual" ? $0.source == "手动" : $0.source != "手动")) &&
            (search.isEmpty || $0.displayName.localizedCaseInsensitiveContains(search))
        }.sorted { $0.date > $1.date }
    }
    var body: some View {
        List {
            Section {
                ChipPicker(title: tr("账目来源", "Entry source", "Sumber rekod"), selection: $source,
                           choices: [("all", tr("全部", "All", "Semua")), ("auto", tr("自动／导入", "Auto / imported", "Auto / import")), ("manual", tr("手动", "Manual", "Manual"))])
                    .pageRow(top: 3, bottom: 3)
            }.listSectionSpacing(8)
            ForEach(entries) { entry in
                NavigationLink { ReimbursementDetailView(expenseID: entry.id) } label: {
                    RecordRow(symbol: model.ledger.categorySymbol(entry.category), color: model.ledger.categoryTint(entry.category), title: entry.displayName) {
                        Text(money(entry.cents))
                    } details: {
                        Text(recordDay(entry.date) + " · " + sourceLabel(entry.source)).font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
            if entries.isEmpty {
                IslandEmptyState(title: tr("没有符合条件的账目", "No matching entries", "Tiada rekod sepadan"))
                    .listRowBackground(Color.clear)
            }
        }.yuejiListSurface()
            .searchable(text: $search)
            .navigationTitle(tr("选择报销账目", "Choose claim entry", "Pilih rekod tuntutan"))
            .navigationBarTitleDisplayMode(.inline)
    }
}

private struct ReimbursementEditorRoute: Identifiable {
    let expense: Expense
    let receiptMode: Bool
    var id: String { expense.id + (receiptMode ? "-receipt" : "-claim") }
}

struct ReimbursementDetailView: View {
    @EnvironmentObject private var model: LedgerModel
    @Environment(\.locale) private var locale
    let expenseID: String
    @State private var editing: ReimbursementEditorRoute?
    @State private var undo: ReimbursementReceipt?
    @State private var busy = false
    @State private var error: String?
    private var expense: Expense? { model.expense(id: expenseID) }
    var body: some View {
        let _ = locale.identifier
        List {
            if let entry = expense {
                if let claim = entry.reimbursement {
                    Section {
                        PageHeadline(title: tr("待到账", "Outstanding", "Belum diterima") + " · " + entry.displayName, cents: claim.outstanding) {
                            ThinMeter(value: Double(claim.received) / Double(max(claim.cents, 1)), tint: IslandPalette.mint, height: 8).padding(.vertical, 4)
                            Text(tr("已到账", "Received", "Diterima") + " " + money(claim.received) + " / " + money(claim.cents))
                                .font(.subheadline).monospacedDigit().foregroundStyle(.secondary)
                        }
                        .accessibilityElement(children: .combine)
                        .pageRow(top: 12, bottom: 12)
                    }.listSectionSpacing(8)
                    Section {
                        QuickActionBar {
                            QuickActionButton(title: tr("记录到账", "Record receipt", "Rekod penerimaan"), symbol: "tray.and.arrow.down.fill", tint: IslandPalette.mint, identifier: "reimbursement.receive") {
                                editing = ReimbursementEditorRoute(expense: entry, receiptMode: true)
                            }.disabled(claim.outstanding == 0)
                            QuickActionButton(title: tr("编辑报销", "Edit reimbursement", "Edit tuntutan"), symbol: "square.and.pencil", tint: IslandPalette.sky, identifier: "reimbursement.edit") {
                                editing = ReimbursementEditorRoute(expense: entry, receiptMode: false)
                            }
                        }
                        .pageRow(top: 3, bottom: 4)
                    }
                }
                Section {
                    if entry.reimbursement == nil { Text(entry.displayName).font(.headline) }
                    LabeledContent(tr("我的净份额", "My net share", "Bahagian bersih saya"), value: money(entry.personal))
                    if let payer = entry.paidByFriend {
                        LabeledContent(tr("代付朋友", "Paid by friend", "Dibayar oleh rakan"), value: payer)
                        LabeledContent(tr("仍欠朋友", "Still owed to friend", "Masih berhutang kepada rakan"), value: money(model.ledger.payableToPayer(entry)))
                    }
                    LabeledContent(tr("个人消费", "Personal spending", "Belanja peribadi"), value: money(entry.personalSpending))
                }
                if let claim = entry.reimbursement {
                    Section {
                        LabeledContent(tr("状态", "Status", "Status")) { ReimbursementStatusBadge(claim: claim) }
                        LabeledContent(tr("报销对象", "Reimbursed by", "Dibayar balik oleh"), value: claim.recipient)
                    } footer: {
                        FootNote(tr("到账计入收款账户，不算收入，也不会再次扣减消费；超出报销金额的部分记为额外收入。", "Receipts credit the receiving account without counting as income or reducing spending again. Anything above the claim counts as extra income.", "Penerimaan menambah akaun penerima tanpa dikira sebagai pendapatan atau mengurangkan belanja sekali lagi. Lebihan melebihi tuntutan dikira sebagai pendapatan tambahan."))
                    }
                    Section(tr("到账记录", "Receipts", "Penerimaan")) {
                        ForEach(claim.receipts.sorted { $0.date > $1.date }) { receipt in
                            HStack {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(money(receipt.cents + (receipt.roundingCents ?? 0))).fontWeight(.medium).monospacedDigit()
                                    if let rounding = receipt.roundingCents {
                                        Text(tr("尾差", "Rounding", "Pembundaran") + " · " + money(rounding)).font(.caption).foregroundStyle(.secondary)
                                    }
                                    if let noticeID = receipt.noticeID, let notice = model.notice(id: noticeID),
                                       let rounding = notice.reimbursementRoundingCents, rounding > 0 {
                                        Text(tr("额外收入", "Extra income", "Pendapatan tambahan") + " · " + money(rounding)).font(.caption).foregroundStyle(.secondary)
                                    }
                                    Text(dateLabel(receipt.date, time: true)).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                RowPillButton(title: tr("撤销", "Undo", "Batal"), role: .destructive) { undo = receipt }
                            }.padding(.vertical, 4)
                        }
                        if claim.receipts.isEmpty {
                            Text(tr("尚未记录到账", "No receipts yet", "Belum ada penerimaan")).foregroundStyle(.secondary)
                        }
                    }
                } else {
                    Section {
                        Button { editing = ReimbursementEditorRoute(expense: entry, receiptMode: false) } label: {
                            IslandRowLabel(title: tr("设置报销", "Set up reimbursement", "Tetapkan tuntutan"), symbol: "doc.text.fill", color: IslandPalette.leaf).faintWhenDisabled()
                        }.disabled(entry.personal <= 0 || entry.isLoan)
                    } footer: {
                        FootNote(tr("报销我的费用；不改变原付款或朋友结算。", "Claim your own costs without changing the original payment or friend settlements.", "Tuntut kos anda tanpa mengubah bayaran asal atau penyelesaian rakan."))
                    }
                }
            } else {
                IslandEmptyState(title: tr("账目已删除", "Entry deleted", "Rekod dipadam"), mood: .sad)
                    .listRowBackground(Color.clear)
            }
        }.yuejiListSurface().disabled(busy)
            .navigationTitle(tr("报销详情", "Reimbursement details", "Butiran tuntutan"))
            .navigationBarTitleDisplayMode(.inline)
            .sheet(item: $editing) { route in
                ReimbursementEditor(expense: route.expense, receiptMode: route.receiptMode)
            }
            .alert(tr("撤销到账记录？", "Undo this receipt?", "Batalkan penerimaan ini?"), isPresented: Binding(get: { undo != nil }, set: { if !$0 { undo = nil } })) {
                Button(tr("撤销", "Undo", "Batal"), role: .destructive) { undoReceipt() }
                Button(tr("取消", "Cancel", "Batal"), role: .cancel) { undo = nil }
            } message: {
                Text(undoMessage(undo))
            }
            .alert(tr("无法保存", "Unable to save", "Tidak dapat menyimpan"), isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("OK") {}
            } message: { Text(error ?? "") }
    }
    /// What undoing a receipt takes out of budgets: the extra income it kept, if that funded one.
    private func undoBudgetChange(_ receipt: ReimbursementReceipt?) -> [BudgetAdjustment] {
        guard let noticeID = receipt?.noticeID else { return [] }
        return model.ledger.allocationRemovals(source: IncomeSourceKey.notice(noticeID))
    }
    private func undoMessage(_ receipt: ReimbursementReceipt?) -> String {
        guard receipt?.noticeID != nil else { return tr("只修正记录，不会转移资金。", "Corrects records only; no money is moved.", "Membetulkan rekod sahaja; tiada wang dipindahkan.") }
        let text = tr("同一笔收款关联的报销会一起撤销，恢复待核对。", "All claims linked to this receipt return to review together.", "Semua tuntutan dipautkan kepada penerimaan ini kembali untuk semakan bersama.")
        let removals = undoBudgetChange(receipt)
        guard !removals.isEmpty else { return text }
        let budgets = tr("额外收入加入预算的金额也会移除：", "What its extra income added to budgets is removed too:", "Yang ditambah ke bajet daripada pendapatan tambahannya turut dibuang:")
        return text + "\n" + budgets + "\n" + budgetAdjustmentSummary(removals)
    }
    private func undoReceipt() {
        guard !busy, let receipt = undo, let expected = expense else { return }
        let explained = undoBudgetChange(receipt)
        undo = nil; busy = true
        Task { @MainActor in
            defer { busy = false }
            do {
                try await model.mutate({ (ledger: inout Ledger) throws -> Void in
                    // Never remove more from a budget than the person was just told.
                    if let noticeID = receipt.noticeID, ledger.allocationRemovals(source: IncomeSourceKey.notice(noticeID)) != explained {
                        throw reviewError("预算已改变，请重新核对。", "Budgets changed. Review again.", "Bajet berubah. Semak semula.")
                    }
                    try ledger.undoReimbursementReceipt(expense: expected, receiptID: receipt.id)
                }, postRecurring: false)
                model.showSaved(message: tr("到账记录已撤销", "Receipt undone", "Penerimaan dibatalkan"), moment: .returned)
            } catch let failure { self.error = failure.localizedDescription }
        }
    }
}

private struct ReimbursementEditor: View {
    @EnvironmentObject private var model: LedgerModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    let expense: Expense
    let receiptMode: Bool
    @State private var enabled = true
    @State private var recipient = ""
    @State private var amount = ""
    @State private var accountID: String?
    /// Money above what the claim still needs; it is kept as extra income.
    private var rounding: Int { max(0, ((try? toCents(amount)) ?? 0) - (expense.reimbursement?.outstanding ?? 0)) }
    @State private var date = Date()
    @State private var initial: [String]?
    @State private var saving = false
    @State private var confirmingDiscard = false
    @State private var error: String?
    @FocusState private var focused: ExpenseInputField?
    private var snapshot: [String] { [String(enabled), recipient, amount, String(date.timeIntervalSince1970), accountID ?? ""] }
    private var hasChanges: Bool { initial.map { $0 != snapshot } ?? false }
    var body: some View {
        let _ = locale.identifier
        NavigationStack {
            Form {
                if !receiptMode {
                    Section {
                        Text(expense.displayName).font(.headline)
                        LabeledContent(tr("我的净份额", "My net share", "Bahagian bersih saya"), value: money(expense.personal))
                    }
                }
                if receiptMode {
                    let waiting: Int = expense.reimbursement?.outstanding ?? 0
                    let whole: Bool = (try? toCents(amount)) == waiting
                    Section {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(tr("到账金额", "Received amount", "Amaun diterima") + " · " + expense.displayName)
                                .font(.subheadline.weight(.medium)).foregroundStyle(.secondary).lineLimit(2)
                            EntryAmountRow(amount: amount, currency: "MYR", tint: IncomeStyle.tint) {
                                TextField("0.00", text: $amount).keyboardType(.decimalPad)
                                    .focused($focused, equals: .reimbursementAmount)
                                    .accessibilityLabel(tr("到账金额 · MYR", "Received amount · MYR", "Amaun diterima · MYR"))
                                    .accessibilityIdentifier("reimbursement.received.amount")
                            }
                            Button {
                                FeedbackHaptics.selection()
                                amount = Currency.input(waiting, "MYR")
                            } label: {
                                Text(tr("全额", "All of it", "Semuanya") + " · " + money(waiting)).font(.subheadline.weight(.medium)).monospacedDigit()
                                    .modifier(ChipShape(chosen: whole))
                            }
                            .buttonStyle(TilePressStyle())
                        }
                        .amountMoon(AmountCompany(saving: saving))
                        .pageRow(top: 12, bottom: 12)
                    }.listSectionSpacing(8)
                    Section {
                        if rounding > 0 {
                            LabeledContent(tr("多出的金额 · 额外收入", "Extra · counts as income", "Lebihan · dikira pendapatan"), value: money(rounding))
                                .foregroundStyle(IslandPalette.mint)
                                .accessibilityIdentifier("reimbursement.extraIncome")
                        }
                        DatePicker(tr("到账日期", "Received", "Diterima"), selection: $date, in: ...Date(), displayedComponents: [.date, .hourAndMinute])
                        BankAccountPicker(selection: $accountID, side: .into)
                            .accessibilityIdentifier("reimbursement.received.account")
                    } footer: {
                        if accountID == nil {
                            Text(tr("选择收到这笔钱的账户后才能保存。", "Choose the account that received the money to save.", "Pilih akaun yang menerima wang ini untuk menyimpan."))
                        }
                    }
                } else {
                    ReimbursementDraftFields(enabled: $enabled, recipient: $recipient, amount: $amount,
                        canRemove: expense.reimbursement?.receipts.isEmpty ?? true, friendPaid: expense.paidByFriend != nil, sharedFocus: $focused)
                    if enabled, (try? toCents(amount)) != expense.personal {
                        Section {
                            ActionRow(title: tr("填入我的净份额", "Fill my net share", "Isi bahagian bersih saya"), symbol: "arrow.uturn.backward", color: IslandPalette.lagoon) {
                                amount = Currency.input(expense.personal, "MYR")
                            }
                        }
                    }
                }
            }.entryFormSpacing().yuejiListSurface().disabled(saving)
                .navigationTitle(receiptMode ? tr("记录到账", "Record receipt", "Rekod penerimaan") : tr("编辑报销", "Edit reimbursement", "Edit tuntutan"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(tr("取消", "Cancel", "Batal"), systemImage: "xmark") {
                            focused = nil
                            if hasChanges { confirmingDiscard = true } else { dismiss() }
                        }.disabled(saving)
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button { save() } label: { EditorSaveLabel(saving: saving) }
                            .yuejiPrimaryButton().disabled(saving || initial == nil || (receiptMode && accountID == nil))
                    }
                    ToolbarItemGroup(placement: .keyboard) {
                        Spacer()
                        Button(tr("完成", "Done", "Selesai")) { focused = nil }
                    }
                }
                .onAppear {
                    guard initial == nil else { return }
                    recipient = expense.reimbursement?.recipient ?? ""
                    amount = Currency.input(receiptMode ? (expense.reimbursement?.outstanding ?? 0) : (expense.reimbursement?.cents ?? expense.personal), "MYR")
                    initial = snapshot
                }
                .alert(tr("无法保存", "Unable to save", "Tidak dapat menyimpan"), isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                    Button("OK") {}
                } message: { Text(error ?? "") }
        }.yuejiSheetSurface().ledgerFeedback(modal: true)
            .editorDismissal(hasChanges: hasChanges, saving: saving, confirming: $confirmingDiscard, discard: { dismiss() })
    }
    private func save() {
        guard !saving, initial != nil else { return }
        do {
            let receipt = receiptMode ? ReimbursementReceipt(cents: try toCents(amount) - rounding, date: date, roundingCents: rounding > 0 ? rounding : nil) : nil
            let accountID = accountID
            let claim = !receiptMode && enabled ? ReimbursementClaim(recipient: recipient.trimmingCharacters(in: .whitespacesAndNewlines),
                cents: try toCents(amount), receipts: expense.reimbursement?.receipts ?? []) : nil
            let percent = IncomeBudgetSettings.autoPercent
            focused = nil; saving = true
            Task { @MainActor in
                defer { saving = false }
                do {
                    let expected = expense
                    let outcome: IncomeBudgetOutcome? = try await model.mutate({ (ledger: inout Ledger) throws -> IncomeBudgetOutcome? in
                        guard let receipt else {
                            try ledger.setReimbursement(expense: expected, claim: claim)
                            return nil
                        }
                        guard let accountID else { throw LedgerError.invalid("Choose the receiving account") }
                        let extra = receipt.roundingCents ?? 0
                        let noticeID = try ledger.recordManualReimbursement(expense: expected, cents: receipt.cents + extra, date: receipt.date, accountID: accountID, roundingCents: extra)
                        // Money kept above the claim is income, so it can go into a budget like any other.
                        return extra > 0 ? try ledger.settleNewIncome(source: IncomeSourceKey.notice(noticeID), autoPercent: percent) : nil
                    }, postRecurring: false)
                    if let outcome { model.presentIncomeOutcome(outcome) }
                    else { model.showSaved(message: receiptMode ? tr("到账已记录", "Receipt recorded", "Penerimaan direkod") : tr("报销已保存", "Reimbursement saved", "Tuntutan disimpan"), moment: receiptMode ? .received : .saved(cents: nil)) }
                    dismiss()
                } catch let failure { self.error = failure.localizedDescription; Feedback.play(.refused) }
            }
        } catch let failure { self.error = failure.localizedDescription; Feedback.play(.refused) }
    }
}
