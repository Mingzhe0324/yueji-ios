import SwiftUI
import UniformTypeIdentifiers
import UIKit

struct ExpenseDescriptionDetails: View {
    let entry: Expense
    var identifier = "transaction.description.detail"
    private static func trimmed(_ text: String?) -> String { (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
    /// Whether there is a description or a note to show.
    static func hasWords(_ entry: Expense) -> Bool { !trimmed(entry.entryDescription).isEmpty || !trimmed(entry.note).isEmpty }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            let description: String = Self.trimmed(entry.entryDescription)
            if !description.isEmpty {
                Text(tr("账目名称／描述", "Name / description", "Nama / penerangan")).font(.caption).foregroundStyle(IslandTheme.quiet)
                Text(description).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            }
            if let note = entry.note, !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text(tr("备注", "Note", "Nota")).font(.caption).foregroundStyle(IslandTheme.quiet)
                Text(note).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            }
        }.frame(maxWidth: .infinity, alignment: .leading).accessibilityIdentifier(identifier)
    }
}

/// The forms that open from a payment that is already recorded.
enum EntryForm: Identifiable {
    case edit(Expense), split(Expense)
    /// Holds the copy to fill in, made once when it is asked for.
    case again(Expense)
    var id: String {
        switch self {
        case .edit(let entry): return "edit-" + entry.id
        case .split(let entry): return "split-" + entry.id
        case .again(let copy): return "again-" + copy.id
        }
    }
    @MainActor @ViewBuilder var editor: some View {
        switch self {
        case .edit(let entry): ExpenseEditor(original: entry)
        case .split(let entry): ExpenseEditor(original: entry, startWithSplit: true)
        case .again(let copy): ExpenseEditor(original: nil, initialDraft: copy)
        }
    }
}

extension Expense {
    /// Whether it can be shared out after the fact: I paid it, nothing came back yet, and no item says whose it is.
    var canStartSplit: Bool {
        guard paidByFriend == nil, !isLoan, refunded == 0, cents > 0 else { return false }
        return !(items ?? []).contains { $0.ownership != nil }
    }
}

/// The pages a payment's round buttons open.
private enum PaymentPage: String, Identifiable, Hashable {
    case refunds, claim
    var id: String { rawValue }
}

/// What one does with a payment later, one tap each, like the round buttons of a friend's page.
private struct PaymentActions: View {
    let entry: Expense
    let settled: Bool
    let split: () -> Void
    let open: (PaymentPage) -> Void
    let again: () -> Void
    @Environment(\.locale) private var uiLocale
    var body: some View {
        let _ = uiLocale.identifier
        QuickActionBar {
            if entry.canStartSplit && !settled {
                QuickActionButton(title: tr("分账", "Split", "Bahagi"), symbol: "person.2", tint: IslandPalette.sky,
                                  identifier: "transaction.split", action: split)
            }
            if !entry.isLoan {
                QuickActionButton(title: tr("退款", "Refund", "Pulangan"), symbol: "arrow.uturn.backward", tint: IslandPalette.mint,
                                  identifier: "transaction.refund") { open(.refunds) }
                QuickActionButton(title: tr("报销", "Claim back", "Tuntut"), symbol: "doc.text", tint: IslandPalette.pumpkin,
                                  identifier: "transaction.claim") { open(.claim) }
            }
            QuickActionButton(title: tr("再记一笔", "Repeat", "Ulang"), symbol: "plus.square.on.square", tint: IslandPalette.lavender,
                              identifier: "transaction.duplicate", action: again)
        }
    }
}

struct ExpenseDetailView: View {
    @Environment(\.locale) private var uiLocale
    let id: String
    var embeddedInNavigation = false
    @EnvironmentObject private var model: LedgerModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @Namespace private var detailTransition
    @State private var editing: TransactionEditorRoute?
    @State private var editorPresented = false
    @State private var returnedAfterDeletion = false
    @State private var deleting: Expense?
    @State private var compactTitle = false
    /// Splitting or repeating the payment.
    @State private var form: EntryForm?
    @State private var page: PaymentPage?
    @State private var mapDestination: ExpensePlaceDestination?
    /// A possible subscription being confirmed for Recurring.
    @State private var addingSubscription: SubscriptionCandidate?
    /// The suggestion just hidden here, offered back for a few seconds.
    @State private var hiddenSuggestion: SubscriptionCandidate?
    // Hold the last real content until the native dismissal has finished.
    @State private var lastVisibleDetail: ExpenseDetailSnapshot?

    var body: some View {
        let _ = uiLocale.identifier
        Group {
            if embeddedInNavigation { detailContent }
            else { NavigationStack { detailContent }.yuejiSheetSurface() }
        }
    }
    private func putInto(_ accountID: String, _ entry: Expense) {
        let name: String = model.ledger.bankAccounts.first { $0.id == accountID }?.name ?? ""
        let id: String = entry.id
        model.perform(key: "account-" + id, action: { try $0.setAccount(accountID, forExpenses: [id]) }, completion: { _ in
            model.showSaved(detail: entry.displayName + " · " + name)
        })
    }
    private var detailContent: some View {
        let liveDetail = model.expenseDetail(id: id)
        let detail = liveDetail ?? lastVisibleDetail
        return List {
                if let detail {
                    let entry = detail.entry
                    Section {
                        ExpenseDetailHero(entry: entry, compact: $compactTitle).pageRow(top: 0, bottom: 0)
                        PaymentActions(entry: entry, settled: detail.settlements.contains(where: { $0.active }), split: {
                            guard !editorPresented else { return }
                            form = .split(entry)
                        }, open: { page = $0 }, again: {
                            guard !editorPresented else { return }
                            form = .again(entry.duplicateDraft())
                        })
                        .disabled(liveDetail == nil || model.deletionInFlight)
                        .pageRow(top: 0, bottom: 10)
                    }
                    // Where a payment's notification about a subscription leads: the schedule it
                    // renewed, or the possible subscription it may be part of.
                    if let key = entry.renewalOf, let schedule = model.ledger.recurring.first(where: { $0.owns(key) }) {
                        Section {
                            NavigationLink { RecurringDetailView(ruleID: schedule.id) } label: {
                                Label(tr("\(schedule.name) 的续费", LocalizedPhrase("Renewal of \(schedule.name)"), "Pembaharuan \(schedule.name)"), systemImage: "arrow.triangle.2.circlepath")
                            }
                        }
                    } else if let candidate = model.ledger.subscriptionCandidate(forExpense: entry.id) {
                        Section(candidate.kind.label) {
                            SubscriptionSuggestionRow(candidate: candidate) {
                                addingSubscription = candidate
                            } dismiss: {
                                model.change { [id = candidate.id] in $0.dismissedSubscriptions.insert(id) }
                                hiddenSuggestion = candidate
                            }
                        }
                    } else if let hidden = hiddenSuggestion {
                        Section {
                            HStack {
                                Text(tr("已隐藏“\(hidden.name)”", LocalizedPhrase("Hid “\(hidden.name)”"), "“\(hidden.name)” disembunyikan"))
                                    .font(.subheadline).foregroundStyle(IslandTheme.quiet)
                                Spacer()
                                Button(tr("撤销", "Undo", "Buat asal")) {
                                    model.change { [id = hidden.id] in $0.dismissedSubscriptions.remove(id) }
                                    hiddenSuggestion = nil
                                }.buttonStyle(.borderless).fontWeight(.semibold)
                            }
                        }
                    }
                    let account: BankAccount? = model.ledger.bankAccounts.first { $0.id == entry.bankAccountID }
                    // What was written about it and where it was paid from; nothing for what was left empty.
                    if account != nil || ExpenseDescriptionDetails.hasWords(entry) {
                        Section {
                            if ExpenseDescriptionDetails.hasWords(entry) { ExpenseDescriptionDetails(entry: entry) }
                            if let account {
                                NavigationLink { BankAccountDetail(accountID: account.id) } label: {
                                    HStack(spacing: 12) {
                                        BankMark(identity: BankIdentity.of(account), size: 34)
                                            .overlay(RoundedRectangle(cornerRadius: 34 * 0.28, style: .continuous).strokeBorder(Color.primary.opacity(0.12), lineWidth: 1))
                                        LabeledContent(tr("资金账户", "Money account", "Akaun wang"), value: account.name)
                                    }
                                }
                            }
                        }
                    }
                    if entry.lacksAccount && !model.ledger.bankAccounts.isEmpty {
                        Section {
                            BankAccountPicker(selection: Binding(get: { nil }, set: { if let chosen = $0 { putInto(chosen, entry) } }), side: .from)
                                .disabled(liveDetail == nil || model.isWorking("account-" + entry.id))
                        } footer: {
                            Text(tr("还没有账户扣这笔钱，点一下付款的账户。", "No account's balance counts this yet. Tap the one it was paid from.", "Tiada baki akaun mengira ini lagi. Ketik akaun yang membayarnya."))
                                .foregroundStyle(IslandTheme.quiet)
                        }
                    }
                    SavedTransactionItemsSection(entry: entry, presentationAllowed: !editorPresented && deleting == nil) { selectedID in
                        guard !editorPresented, editing == nil, deleting == nil else { return }
                        editorPresented = true
                        editing = .items(entry, selectedID: selectedID)
                    }
                    ExpenseChargeDetails(entry: entry)
                    if let trip = model.ledger.trips.first(where: { $0.id == entry.tripID }) {
                        Section(tr("旅行账本", "Travel book", "Buku perjalanan")) {
                            NavigationLink(trip.name) { TravelBookDetail(id: trip.id) }
                        }
                    }
                    if let place = entry.place {
                        ExpensePlaceDetails(place: place) {
                            mapDestination = ExpensePlaceDestination(place: place, merchant: entry.merchant, transactionDate: entry.date,
                                receiptAddress: entry.receiptMerchantAddress ?? "", receiptPhone: entry.receiptMerchantPhone ?? "")
                        }
                    }
                    Section(tr("付款详情", "Payment details", "Butiran bayaran")) {
                        if entry.personalSpending != entry.purchaseDisplayCents || !entry.shares.isEmpty {
                            LabeledContent(tr("我的实际消费", "My spending", "Belanja saya")) { TransactionAmount(cents: entry.personalSpending, direction: .outgoing) }
                        }
                        if entry.paidByFriend != nil {
                            LabeledContent(tr("购买总额", "Purchase total", "Jumlah pembelian")) { TransactionAmount(cents: entry.cents, direction: .outgoing) }
                            LabeledContent(tr("我尚欠付款人", "I still owe the payer", "Saya masih berhutang kepada pembayar"), value: money(detail.payableToPayer))
                            if let payer = entry.paidByFriend {
                                NavigationLink(tr("\(payer) 的余额", LocalizedPhrase("\(payer)'s balance"), "Baki \(payer)")) { FriendDetailView(key: friendKey(payer)) }
                            }
                        }
                        if entry.refunded > 0 {
                            LabeledContent(tr("已退款", "Refunded", "Dipulangkan"), value: money(entry.refunded))
                        }
                        // Only once there is something to look up; the button above records the first one.
                        if entry.refunded > 0 { NavigationLink(tr("退款记录", "Refunds", "Bayaran balik")) { RefundsView(expenseID: id) } }
                        DisclosureGroup(tr("更多付款信息", "More payment information", "Maklumat bayaran lanjut")) {
                        LabeledContent(tr("来源", "Source", "Sumber"), value: sourceLabel(entry.source))
                        LabeledContent(tr("付款人", "Paid by", "Dibayar oleh"), value: entry.payerLabel)
                        LabeledContent {
                            TransactionAmount(cents: entry.paidFromMyAccount, direction: entry.accountDirection)
                        } label: { Text(tr("我账户的原付款", "Original payment from my account", "Bayaran asal daripada akaun saya")) }
                        if entry.timeSource == "received" {
                            Text(tr("此时间是月记收到自动化的时刻，可能稍晚于付款。若需精确到银行交易时间，可在编辑中调整。", "This is when YueJi received the automation and may be later than payment. Edit it to match the bank transaction time if needed.", "Masa ini ialah ketika YueJi menerima automasi dan mungkin lewat sedikit. Edit mengikut masa transaksi bank jika perlu.")).font(.footnote).foregroundStyle(IslandTheme.quiet)
                        }
                        if let fx = entry.foreign {
                            LabeledContent(tr("原币金额", "Original amount", "Amaun asal"), value: Currency.shown(fx.minor, fx.currency))
                            LabeledContent(tr("汇率", "Exchange rate", "Kadar pertukaran"), value: "1 \(fx.currency) = \(fx.quote.text) MYR")
                        }
                        ForEach(detail.sourceNotices) { notice in
                            DisclosureGroup(tr("通知原文", "Original notification", "Notifikasi asal")) {
                                if !notice.title.isEmpty { Text(notice.title).textSelection(.enabled) }
                                Text(notice.body).textSelection(.enabled)
                            }
                        }
                        }
                    }
                    if let claim = entry.reimbursement {
                        Section(tr("报销", "Reimbursement", "Tuntutan bayaran balik")) {
                            NavigationLink { ReimbursementDetailView(expenseID: entry.id) } label: {
                                Label(claim.status, systemImage: "doc.text")
                            }.accessibilityIdentifier("transaction.reimbursement.open")
                            LabeledContent(tr("报销对象", "Reimbursed by", "Dibayar balik oleh"), value: claim.recipient)
                            LabeledContent(tr("待到账", "Outstanding", "Belum diterima"), value: money(claim.outstanding))
                        }
                    }
                    if !entry.shares.isEmpty && entry.paidByFriend == nil {
                        Section(tr("分账与往来", "Shared expenses", "Belanja dikongsi")) {
                            ForEach(entry.shares) { share in
                                VStack(alignment: .leading, spacing: 8) {
                                    LabeledContent(share.name, value: money(share.cents)).font(.headline)
                                    LabeledContent(tr("已还", "Repaid", "Telah dibayar"), value: money(share.repaid))
                                    if entry.paidByFriend == nil {
                                        let balance = detail.shareBalances[share.id] ?? 0
                                        LabeledContent(balance < 0 ? tr("需退给对方", "Return to them", "Pulangkan kepada mereka") : tr("待还", "Outstanding", "Belum dibayar"), value: money(abs(balance)))
                                    }
                                }.font(.subheadline).padding(.vertical, 6)
                            }
                        }
                    }
                    if !detail.settlements.isEmpty {
                    Section(tr("关联结算", "Linked settlements", "Penyelesaian dipautkan")) {
                        ForEach(detail.settlements) { record in
                            NavigationLink(dateLabel(record.date) + (record.active ? "" : tr(" · 已撤销", " · Undone", " · Dibatalkan"))) { SettlementDetailView(id: record.id) }
                        }
                    }
                    }
                    if let receipt = entry.receiptSummary {
                        Section(tr("收据明细", "Receipt details", "Butiran resit")) {
                            ReceiptDetailsDisclosure(summary: receipt)
                            ShareLink(item: receipt) { Label(tr("分享明细", "Share details", "Kongsi butiran"), systemImage: "square.and.arrow.up") }
                        }
                    }
                } else {
                    IslandEmptyState(title: tr("账目已删除", "Entry deleted", "Rekod dipadam"), mood: .sad)
                        .listRowBackground(Color.clear)
                }
            }
            .yuejiListSurface().navigationTitle(tr("账目详情", "Entry details", "Butiran rekod"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    ExpenseDetailTitle(entry: detail?.entry, compact: compactTitle)
                }
                if !embeddedInNavigation {
                ToolbarItem(placement: .cancellationAction) {
                    Button(tr("关闭", "Close", "Tutup"), systemImage: "xmark") { dismiss() }
                }
                }
            }
            // Retain tab navigation; reserve a separate row above it for transaction actions.
            .toolbar(.visible, for: .tabBar)
            .toolbar(.hidden, for: .bottomBar)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if let entry = detail?.entry {
                    let layout = typeSize.isAccessibilitySize
                        ? AnyLayout(VStackLayout(spacing: 12))
                        : AnyLayout(HStackLayout(spacing: 16))
                    layout {
                        Button {
                            guard !editorPresented, editing == nil else { return }
                            editorPresented = true
                            editing = .expense(entry)
                        } label: {
                            Label(tr("编辑", "Edit", "Edit"), systemImage: "pencil")
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .fixedSize(horizontal: false, vertical: true)
                        }.yuejiPrimaryButton().buttonBorderShape(.capsule).disabled(liveDetail == nil || model.deletionInFlight || editorPresented)
                            .accessibilityIdentifier("transaction.edit")
                            .yuejiZoomSource(id: "expense-edit-" + id, namespace: detailTransition)
                        Button(role: .destructive) { deleting = entry } label: {
                            Label(tr("删除", "Delete", "Padam"), systemImage: "trash")
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .fixedSize(horizontal: false, vertical: true)
                        }.yuejiGlassButton().buttonBorderShape(.capsule).tint(IslandPalette.coral).disabled(liveDetail == nil || model.deletionInFlight || editorPresented)
                            .accessibilityIdentifier("transaction.delete")
                            .modifier(ExpenseDeletionConfirmation(entry: entry, asked: $deleting))
                    }
                    .padding(.horizontal, 20).padding(.vertical, 12)
                    .frame(maxWidth: .infinity)
                    .modifier(YueJiActionBarSurface())
                }
            }
            .sheet(item: $editing, onDismiss: {
                editorPresented = false
                dismissDeletedDetailIfReady()
            }) { route in
                switch route {
                case .expense(let entry):
                    ExpenseEditor(original: entry)
                        .yuejiZoom(id: "expense-edit-" + id, namespace: detailTransition)
                case .items(let entry, let selectedID):
                    ExpenseItemsEditor(original: entry, selectedID: selectedID, onClose: { editing = nil })
                }
            }
            .onChange(of: editing?.id) { _, value in if value != nil { editorPresented = true } }
            .sheet(item: $form, onDismiss: { dismissDeletedDetailIfReady() }) { form in form.editor }
            .navigationDestination(item: $page) { page in
                switch page {
                case .refunds: RefundsView(expenseID: id)
                case .claim: ReimbursementDetailView(expenseID: id)
                }
            }
            .sheet(item: $addingSubscription) { candidate in RecurringEditor(original: nil, candidate: candidate).ledgerFeedback(modal: true) }
            .task(id: hiddenSuggestion?.id) {
                guard hiddenSuggestion != nil else { return }
                do { try await Task.sleep(for: .seconds(8)) } catch { return }
                hiddenSuggestion = nil
            }
            .sheet(item: $mapDestination) { destination in
                ExpensePlaceMapSheet(initial: destination.place, merchantHint: destination.merchant, transactionDate: destination.transactionDate,
                    receiptAddress: destination.receiptAddress, receiptPhone: destination.receiptPhone, onSave: nil)
            }
            .onAppear { if let liveDetail, lastVisibleDetail?.entry.id != liveDetail.entry.id { lastVisibleDetail = liveDetail } }
            .onChange(of: model.ledgerRevision) { _, _ in
                if let current = model.expenseDetail(id: id) { lastVisibleDetail = current }
                else { dismissDeletedDetailIfReady() }
            }
            .transaction { transaction in
                if liveDetail == nil { transaction.animation = nil }
            }
    }
    private func dismissDeletedDetailIfReady() {
        guard !returnedAfterDeletion, !editorPresented, editing == nil, form == nil, model.expense(id: id) == nil else { return }
        returnedAfterDeletion = true
        dismiss()
    }

}

/// The entry's summary, Apple Card style: category icon, amount, name, category, date.
private struct ExpenseDetailHero: View {
    @Environment(\.locale) private var uiLocale
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @EnvironmentObject private var model: LedgerModel
    let entry: Expense
    @Binding var compact: Bool
    @ScaledMetric(relativeTo: .largeTitle) private var amountSize: CGFloat = 44
    private var symbol: String {
        if entry.fuel { return "fuelpump.fill" }
        if entry.recurringKey != nil { return "repeat" }
        return model.ledger.categorySymbol(entry.category)
    }
    var body: some View {
        let _ = uiLocale.identifier
        let motion = !reduceMotion
        VStack(spacing: 6) {
            // Large, in the contact photo's place in the kit's Messages details.
            IslandIconTile(symbol: symbol, color: model.ledger.categoryTint(entry.category), size: 72)
                .accessibilityHidden(true).padding(.bottom, 6)
            Text(entry.displayName).font(.title3.weight(.semibold)).multilineTextAlignment(.center)
            // In ink: the page is about one payment, so its colour would say nothing new.
            HeroAmount(cents: entry.purchaseDisplayCents, size: amountSize).minimumScaleFactor(0.5).lineLimit(1)
                .accessibilityLabel(entry.purchaseDirection.formattedAmount(entry.purchaseDisplayCents))
            // A plain payment needs no caption; a share does.
            if entry.paidByFriend != nil {
                Text(tr("我的份额", "My share", "Bahagian saya")).font(.caption).foregroundStyle(IslandTheme.quiet)
            }
            if entry.paidByFriend != nil {
                Text(tr("他人代付 · 我的账户未付款", "Someone else paid · no payment from my account", "Orang lain membayar · tiada bayaran daripada akaun saya"))
                    .font(.caption).foregroundStyle(IslandTheme.quiet)
            }
            if entry.isNamed || entry.categorySummary != entry.displayName {
                Text(entry.categorySummary).font(.subheadline).foregroundStyle(IslandTheme.quiet)
            }
            if entry.tripID == nil && entry.excludedFromBudget == true {
                Label(tr("预算外", "Outside budget", "Luar bajet"), systemImage: "tray").labelStyle(.tight)
                    .font(.caption).foregroundStyle(IslandTheme.quiet)
            }
            Text(dateLabel(entry.date, time: true) + entry.timeSourceSuffix).font(.subheadline).foregroundStyle(IslandTheme.quiet)
        }.frame(maxWidth: .infinity).padding(.vertical, 20)
            // Visual-only interpolation cannot change the List row's height or
            // trigger financial projections on every scroll frame.
            .visualEffect { content, geometry in
                let travel = max(0, -geometry.frame(in: .scrollView(axis: .vertical)).minY)
                let progress = motion ? min(1, travel / max(1, geometry.size.height)) : 0
                return content.scaleEffect(1 - progress * 0.08, anchor: .top)
                    .opacity(Double(1 - progress * 0.65))
            }
            .onGeometryChange(for: Bool.self) { geometry in
                geometry.frame(in: .scrollView(axis: .vertical)).maxY < 52
            } action: { compact = $0 }
            .accessibilityIdentifier("transaction.detail.header")
    }
}

/// Edit and Delete at the foot of a record's page, within reach of the thumb: the same pair a payment has.
struct RecordActionBar<Question: ViewModifier>: View {
    let edit: () -> Void
    let delete: () -> Void
    /// Asked at the Delete button itself.
    let question: Question
    @Environment(\.dynamicTypeSize) private var typeSize
    var body: some View {
        let layout: AnyLayout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 16))
        layout {
            Button(action: edit) {
                Label(tr("编辑", "Edit", "Edit"), systemImage: "pencil").frame(maxWidth: .infinity, minHeight: 44).fixedSize(horizontal: false, vertical: true)
            }.yuejiPrimaryButton().buttonBorderShape(.capsule).accessibilityIdentifier("record.edit")
            Button(role: .destructive, action: delete) {
                Label(tr("删除", "Delete", "Padam"), systemImage: "trash").frame(maxWidth: .infinity, minHeight: 44).fixedSize(horizontal: false, vertical: true)
            }.yuejiGlassButton().buttonBorderShape(.capsule).tint(IslandPalette.coral).accessibilityIdentifier("record.delete")
                .modifier(question)
        }
        .padding(.horizontal, 20).padding(.vertical, 12).frame(maxWidth: .infinity)
        .modifier(YueJiActionBarSurface())
    }
}

private struct ExpenseDetailTitle: View {
    @Environment(\.locale) private var uiLocale
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    let entry: Expense?
    let compact: Bool
    var body: some View {
        let _ = uiLocale.identifier
        ZStack {
            Text(tr("账目详情", "Entry details", "Butiran rekod")).font(.headline)
                .opacity(compact && entry != nil ? 0 : 1)
                .accessibilityHidden(compact && entry != nil)
            if let entry {
                VStack(spacing: 2) {
                    Text(entry.displayName).font(.subheadline.weight(.semibold)).lineLimit(1)
                    if !typeSize.isAccessibilitySize {
                        TransactionAmount(cents: entry.purchaseDisplayCents, direction: entry.purchaseDirection)
                            .font(.caption.weight(.medium)).lineLimit(1)
                    }
                }.opacity(compact ? 1 : 0)
                    .offset(y: reduceMotion || compact ? 0 : 6)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(entry.displayName + ", " + entry.purchaseDirection.formattedAmount(entry.purchaseDisplayCents))
                    .accessibilityHidden(!compact)
            }
        }.frame(maxWidth: 240).frame(height: 44)
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .animation(reduceMotion ? nil : YueJiMotion.standard, value: compact)
            .allowsHitTesting(false)
            .accessibilityIdentifier("transaction.detail.compactTitle")
    }
}

/// A captured presenting value survives the dialog resetting its binding.
struct ExpenseDeletionConfirmation: ViewModifier {
    @EnvironmentObject private var model: LedgerModel
    let entry: Expense
    @Binding var asked: Expense?
    var onDeleted: () -> Void = {}
    @State private var failure: String?

    func body(content: Content) -> some View {
        content.confirmationDialog(
            tr("删除这笔账目？", "Delete this entry?", "Padam rekod ini?"),
            isPresented: $asked.asks(about: entry.id), titleVisibility: .visible
        ) {
            Button(tr("删除", "Delete", "Padam"), role: .destructive) {
                guard !model.isPreview else { return }
                Task {
                    do { try await model.deleteExpense(entry); onDeleted() }
                    catch { failure = error.localizedDescription }
                }
            }
            Button(tr("取消", "Cancel", "Batal"), role: .cancel) {}
        } message: {
            Text(entry.displayName + " · " + money(entry.cents) + "\n" + tr(
                "关联的分账、还款和退款也会删除，统计会同步更新。",
                "Linked splits, repayments and refunds will also be deleted. Totals will update.",
                "Pembahagian, bayaran orang lain dan bayaran balik berkaitan turut dipadam. Jumlah akan dikemas kini."))
        }
        .alert(tr("无法删除", "Unable to delete", "Tidak dapat memadam"),
               isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("OK", role: .cancel) { failure = nil }
        } message: { Text(failure ?? "") }
    }
}
