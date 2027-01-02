import SwiftUI
import UniformTypeIdentifiers
import UIKit

/// Closes the whole add screen once a record started there is saved, however deep the step
/// that saved it (money received, a friend settlement). Nil anywhere else.
private struct FinishEntryKey: EnvironmentKey { static let defaultValue: (() -> Void)? = nil }
extension EnvironmentValues {
    var finishEntry: (() -> Void)? {
        get { self[FinishEntryKey.self] }
        set { self[FinishEntryKey.self] = newValue }
    }
}

struct ExpenseEditorSnapshot: Codable, Equatable {
    var excludedFromBudget: Bool? = nil
    var text: [String]
    var flags: [Bool]
    var date: Date
    var items: [ExpenseItemDraft]
    var people: [FriendDraft]
    var place: ExpensePlace? = nil
    var tripID: String? = nil
    var bankAccountID: String? = nil
}

struct SavedExpenseDraft: Codable {
    var version = 1
    var base: Expense?
    var seed: Expense?
    var fields: ExpenseEditorSnapshot
    var rateDate: Date
    var rateSource: String
    var updated = Date()
    var supported: Bool { version == 1 && fields.text.count == 16 && fields.flags.count == 8 && fields.items.count <= 100 && fields.people.count <= 100 }
}

enum ExpenseDraftStorage {
    static func key(_ id: String?) -> String { "expense-draft-v1." + (id ?? "new") }
    static func read(_ id: String?, defaults: UserDefaults = .standard) -> SavedExpenseDraft? {
        guard let data = defaults.data(forKey: key(id)), let draft = try? JSONDecoder().decode(SavedExpenseDraft.self, from: data), draft.supported else { return nil }
        return draft
    }
    static func write(_ draft: SavedExpenseDraft, id: String?, defaults: UserDefaults = .standard) {
        guard draft.supported, let data = try? JSONEncoder().encode(draft) else { return }
        defaults.set(data, forKey: key(id))
    }
    static func remove(_ id: String?, defaults: UserDefaults = .standard) { defaults.removeObject(forKey: key(id)) }
}

extension View {
    func editorDismissal(hasChanges: Bool, saving: Bool, confirming: Binding<Bool>, discard: @escaping () -> Void) -> some View {
        self.background {
                EditorDismissObserver(blocked: hasChanges || saving, allowsConfirmation: hasChanges && !saving, confirming: confirming.wrappedValue) {
                    if hasChanges && !saving && !confirming.wrappedValue { confirming.wrappedValue = true }
                }.frame(width: 0, height: 0)
            }
            // A confirmationDialog can become a popover that omits its cancel
            // button. An alert keeps both choices visible in every size class.
            .alert(tr("放弃未保存的修改？", "Discard changes?", "Buang perubahan?"), isPresented: confirming) {
                Button(tr("放弃修改", "Discard changes", "Buang perubahan"), role: .destructive, action: discard)
                Button(tr("继续编辑", "Keep editing", "Terus edit"), role: .cancel) {}
            } message: {
                Text(tr("修改尚未保存。继续编辑可保留当前填写的内容。", "Your changes have not been saved. Keep editing to retain your input.", "Perubahan belum disimpan. Teruskan mengedit untuk mengekalkan input."))
            }
    }
}

/// Observe the system sheet's rejected swipe instead of adding a competing drag
/// gesture to the Form. Forward dismissal callbacks so SwiftUI retains ownership
/// of presentation bindings, and restore its delegate when the observer leaves.
private struct EditorDismissObserver: UIViewControllerRepresentable {
    var blocked: Bool
    var allowsConfirmation: Bool
    var confirming: Bool
    var attempted: () -> Void
    func makeUIViewController(context: Context) -> Controller { Controller() }
    func updateUIViewController(_ controller: Controller, context: Context) {
        controller.blocked = blocked
        controller.allowsConfirmation = allowsConfirmation
        controller.updateConfirmation(confirming)
        controller.attempted = attempted
        controller.install()
        DispatchQueue.main.async { [weak controller] in controller?.install() }
    }
    static func dismantleUIViewController(_ controller: Controller, coordinator: ()) { controller.uninstall() }

    final class Controller: UIViewController, UIAdaptivePresentationControllerDelegate {
        // Navigation destinations live inside the same presented sheet. Their
        // observers must not replace the root editor's dirty-state callback.
        // A separately presented child sheet has its own presentation controller.
        private static let owners = NSMapTable<UIPresentationController, Controller>(
            keyOptions: .weakMemory, valueOptions: .weakMemory)
        var blocked = false
        var allowsConfirmation = false
        var attempted: (() -> Void)?
        private weak var observed: UIPresentationController?
        private weak var previous: (any UIAdaptivePresentationControllerDelegate)?
        private var previousModalInPresentation = false
        private var removed = false
        private var attemptPending = false
        private var confirmationVisible = false
        func updateConfirmation(_ visible: Bool) {
            // Keep one rejected drag latched until its confirmation is closed.
            // UIKit can report multiple attempts during the same long gesture.
            if confirmationVisible && !visible { attemptPending = false }
            confirmationVisible = visible
        }
        override func loadView() { view = UIView(); view.isUserInteractionEnabled = false }
        override func viewDidAppear(_ animated: Bool) { super.viewDidAppear(animated); install() }
        override func didMove(toParent parent: UIViewController?) { super.didMove(toParent: parent); if parent != nil { install() } }
        override func viewDidLayoutSubviews() { super.viewDidLayoutSubviews(); install() }
        func install() {
            guard !removed else { return }
            var ancestor: UIViewController? = self
            while let candidate = ancestor {
                // Contained navigation controllers can report their ancestor's
                // presenter. Install only on the actual presented controller.
                if let presenter = candidate.presentingViewController,
                   presenter.presentedViewController === candidate,
                   let presentation = candidate.presentationController,
                   presentation.presentedViewController === candidate {
                    if let owner = Self.owners.object(forKey: presentation), owner !== self {
                        return
                    }
                    if observed !== presentation {
                        restore()
                        observed = presentation
                        Self.owners.setObject(self, forKey: presentation)
                        previous = presentation.delegate
                        previousModalInPresentation = candidate.isModalInPresentation
                        #if DEBUG
                        print("Editor dismissal observer attached to presented sheet")
                        #endif
                    } else if presentation.delegate !== self {
                        previous = presentation.delegate
                    }
                    // This observer owns both the dismissal restriction and its
                    // attempted-dismiss callback. A simultaneous SwiftUI
                    // interactiveDismissDisabled modifier can replace the delegate.
                    candidate.isModalInPresentation = blocked
                    presentation.delegate = self
                    return
                }
                ancestor = candidate.parent
            }
        }
        func uninstall() {
            removed = true
            restore()
            attempted = nil
        }
        private func restore() {
            if let observed, Self.owners.object(forKey: observed) === self {
                Self.owners.removeObject(forKey: observed)
            }
            if let observed, observed.delegate === self {
                observed.delegate = previous
                observed.presentedViewController.isModalInPresentation = previousModalInPresentation
            }
            observed = nil
            previous = nil
        }
        func presentationControllerShouldDismiss(_ presentationController: UIPresentationController) -> Bool { !blocked }
        func presentationControllerDidAttemptToDismiss(_ presentationController: UIPresentationController) {
            guard !removed, allowsConfirmation, !attemptPending, !confirmationVisible else { return }
            attemptPending = true
            #if DEBUG
            print("Editor dismissal observer received attempted dismissal")
            #endif
            let show: () -> Void = { [weak self] in
                guard let self, !self.removed, self.attemptPending, !self.confirmationVisible else { return }
                guard self.allowsConfirmation else { self.attemptPending = false; return }
                self.attempted?()
            }
            // Present after the cancelled sheet transition settles, so the
            // alert's cancel action is not competing with the sheet rollback.
            if let transition = presentationController.presentedViewController.transitionCoordinator,
               transition.animate(alongsideTransition: nil, completion: { _ in
                   DispatchQueue.main.async(execute: show)
               }) { return }
            DispatchQueue.main.async(execute: show)
        }
        func presentationControllerWillDismiss(_ presentationController: UIPresentationController) {
            previous?.presentationControllerWillDismiss?(presentationController)
        }
        func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
            previous?.presentationControllerDidDismiss?(presentationController)
        }
    }
}

struct FriendDraft: Codable, Identifiable, Equatable {
    var id: String; var name: String; var amount: String; var repayments: [Repayment]
    init(_ s: Share = Share(name: "", cents: 0)) { id = s.id; name = s.name; amount = Currency.input(s.cents, "MYR"); repayments = s.repayments }
}

struct ExpenseEditor: View {
    @Environment(\.locale) private var uiLocale
    @EnvironmentObject var model: LedgerModel
    @Environment(\.dismiss) private var dismiss
    let original: Expense?
    var initialDate: Date = Date()
    var initialDraft: Expense? = nil
    var startsReimbursement = false
    var pendingNotice: TNGNotice? = nil
    var reviewDuplicates = false
    @State private var screenshotAcknowledged = Set<String>()
    private var screenshotImport: Bool { original == nil && (initialDraft?.source == "交易截图" || reviewDuplicates) }
    private var draftStorageID: String? { pendingNotice.map { "notice-" + $0.id } ?? original?.id ?? (screenshotImport ? initialDraft?.id : nil) }
    private var screenshotMatches: Set<String> { model.ledger.screenshotMatches(cents: (try? total()) ?? 0, date: date) }
    var startWithSplit = false
    /// The trip whose page it was opened from.
    var startingTrip: String? = nil
    var onSaved: (() -> Void)? = nil
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @State private var foreignExpanded = false
    @State private var moreDetails = false
    @FocusState private var focusedField: ExpenseInputField?
    @State private var sum = AmountSum()
    @State private var draftSaveTask: Task<Void, Never>?
    @State private var deleting: Expense?
    @State private var name = ""
    @State private var entryDescription = ""
    @State private var excludedFromBudget = false
    @State private var manualCategory = false
    @State private var place: ExpensePlace?
    @State private var bankAccountID: String?
    /// Somebody chose the account, here or in the draft this starts from; until then it follows the shop and the category.
    @State private var accountByHand = false
    @State private var tripID: String?
    /// The form put the entry on the trip itself and keeps that in step with the date, until somebody chooses.
    @State private var tripFollowsDate = false
    @StateObject private var placeLocator = ExpensePlaceLocator()
    @State private var editingPlace = false
    @State private var startedLocation = false
    @State private var placeNotice: String?
    @State private var reimbursementEnabled = false
    @State private var reimbursementRecipient = ""
    @State private var reimbursementAmount = ""
    @State private var amount = ""
    @State private var chargesEnabled = false
    @State private var chargeSubtotal = ""
    @State private var sstPercent = ""
    @State private var servicePercent = ""
    @State private var chargeRounding = ""
    @State private var currency = "MYR"
    @State private var rate = ""
    @State private var rateDate = Date()
    @State private var rateSource = "Manual"
    @State private var date = Date()
    @State private var category = "其他"
    @State private var rememberCategory = true
    @State private var itemDrafts: [ExpenseItemDraft] = []
    @State private var splitting = false
    @State private var entryType = "expense"
    /// The amount, for the form that comes when the kind of entry changes.
    @State private var carry = EntryCarry()
    @State private var choosingKind = false
    @State private var friendPays = false
    @State private var payerName = ""
    @State private var friendPaidMode = "equal"
    @State private var friendShareText = ""
    @State private var fuel = false
    @State private var equal = true
    @State private var includeMe = true
    @State private var people = [FriendDraft()]
    @State private var error: String?
    @State private var initialized = false
    @State private var saving = false
    @State private var rateLoading = false
    @State private var rateRequest = UUID()
    @State private var rateNote = ""
    @State private var initialSnapshot: ExpenseEditorSnapshot?
    @State private var confirmingDiscard = false
    @Environment(\.scenePhase) private var phase
    @State private var recoverable: SavedExpenseDraft?
    @State private var draftSeed: Expense?
    @State private var resumedDraft = false
    @State private var draftFinished = false
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var choosingCategory = false
    /// Counts the tries to save without an amount: each one shakes the empty amount.
    @State private var missingAmount = 0
    /// Shops where the typed amount was paid before.
    @State private var sameAmount: [KnownMerchant] = []
    private var snapshot: ExpenseEditorSnapshot {
        ExpenseEditorSnapshot(excludedFromBudget: excludedFromBudget ? true : nil, text: [name, entryDescription, amount, currency, rate, category, entryType, payerName, friendPaidMode, friendShareText, reimbursementRecipient, reimbursementAmount, chargeSubtotal, sstPercent, servicePercent, chargeRounding],
                              flags: [rememberCategory, splitting, friendPays, fuel, equal, includeMe, reimbursementEnabled, chargesEnabled],
                              date: date, items: itemDrafts, people: people, place: place, tripID: tripID, bankAccountID: bankAccountID)
    }
    /// Only the expense form keeps its fields here. Money received, transfers, loans and settlements
    /// keep their own, so picking one of them is not an unsaved expense to discard or keep as a draft.
    private var usesExpenseForm: Bool {
        if original?.isLoan == true || initialDraft?.isLoan == true { return false }
        guard original == nil, initialDraft == nil else { return true }
        return !["loan", "paidFor", "passOn", "cashOut", "settlement", "friendRefund", "ownTransfer"].contains(entryType) && !EntryPurpose.receiptTypes.contains(entryType)
    }
    private var hasChanges: Bool { usesExpenseForm && (initialSnapshot.map { $0 != snapshot } ?? false) }
    /// "Split" on a payment that is already recorded: only who shares it, not the whole form again.
    private var splitOnly: Bool { original != nil && startWithSplit && !friendPays && !splitByItem }
    /// Nobody to share with yet, so there is nothing to save.
    private var splitUnfinished: Bool {
        splitOnly && splitting && people.contains { $0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }
    /// The payment being shared, in the words its page uses.
    @ViewBuilder private var splitHeading: some View {
        if let original {
            Section {
                PageHeadline(title: original.displayName + " · " + recordDay(original.date), cents: original.purchaseDisplayCents)
                    .pageRow(top: 12, bottom: 12)
            }
            .listSectionSpacing(10)
        }
    }
    private func requestClose() {
        guard !saving else { return }
        finishKeyboard()
        if hasChanges { confirmingDiscard = true } else { dismiss() }
    }
    private func foreign() throws -> ForeignAmount? {
        if currency == "MYR" { return nil }
        let value = try parseRate(rate)
        return ForeignAmount(currency: currency, minor: try Currency.parse(amount, code: currency), quote: RateQuote(value: value, date: rateDate, source: rateSource))
    }
    private func total() throws -> Int { if let fx = try foreign() { return try fx.myrCents() }; return try toCents(amount) }
    private var chargesDraft: ExpenseCharges? {
        guard chargesEnabled else { return nil }
        return try? ExpenseCharges.draft(currency: currency, subtotal: chargeSubtotal, sst: sstPercent, service: servicePercent, rounding: chargeRounding)
    }
    /// The trips of the entry's day, and the one it is on or was started from, so a switch turned off stays in place.
    private var tripSwitches: [TravelBook] {
        let own: [String?] = [tripID, original?.tripID, initialDraft?.tripID, startingTrip]
        return model.ledger.trips.filter { own.contains($0.id) || TripMath.covers($0, date) }
    }
    /// The trip as a person picks it. From then on the date no longer changes it.
    private var chosenTrip: Binding<String?> {
        Binding(get: { tripID }, set: { tripID = $0; tripFollowsDate = false })
    }
    /// On, the entry counts towards the trip instead of the month.
    @ViewBuilder private var tripRows: some View {
        ForEach(tripSwitches) { trip in
            Toggle(isOn: Binding(get: { tripID == trip.id }, set: { chosenTrip.wrappedValue = $0 ? trip.id : nil })) {
                HStack(spacing: 12) {
                    Image(systemName: "suitcase.rolling.fill").foregroundStyle(IslandPalette.sky).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(trip.name)
                        Text(tr("算进这趟旅行", "Counts towards this trip", "Dikira dalam perjalanan ini")).font(.footnote).foregroundStyle(IslandTheme.quiet)
                    }
                }
            }
            .accessibilityIdentifier("entry.trip")
        }
    }
    private var itemBase: Int { chargesDraft.flatMap { try? $0.myrSubtotal(foreign: try? foreign()) } ?? ((try? total()) ?? 0) }
    var body: some View {
        let _ = uiLocale.identifier
        NavigationStack {
            if original?.isLoan == true || initialDraft?.isLoan == true || (original == nil && initialDraft == nil && ["loan", "paidFor"].contains(entryType)) {
                LendingEntryView(entryType: $entryType, initialDate: initialDate, original: original, seed: initialDraft, showsTypePicker: original == nil && initialDraft == nil,
                                 onSaved: { finishDraft(); onSaved?() })
            } else if original == nil && initialDraft == nil && entryType == "settlement" {
                ManualSettlementEntryView(entryType: $entryType, initialDate: initialDate)
            } else if original == nil && initialDraft == nil && entryType == "cashOut" {
                CashOutForm(entryType: $entryType, initialDate: initialDate, onSaved: { finishDraft(); onSaved?() })
            } else if original == nil && initialDraft == nil && entryType == "passOn" {
                PassOnForm(entryType: $entryType, initialDate: initialDate, onSaved: { finishDraft(); onSaved?() })
            } else if original == nil && initialDraft == nil && entryType == "friendRefund" {
                RefundFriendPaymentView(entryType: $entryType)
            } else if original == nil && initialDraft == nil && entryType == "ownTransfer" {
                BankTransferForm(entryType: $entryType, initialDate: initialDate, onSaved: { finishDraft(); dismiss() })
            } else if original == nil && initialDraft == nil && EntryPurpose.receiptTypes.contains(entryType) {
                ManualReceiptEntryView(entryType: $entryType, initialDate: initialDate)
            } else {
            Form {
                if let saved = recoverable {
                    Section(tr("未保存的草稿", "Unsaved draft", "Draf belum disimpan")) {
                        Text(dateLabel(saved.updated, time: true)).font(.caption).foregroundStyle(IslandTheme.quiet)
                        if saved.base == original {
                            Button(tr("继续填写", "Resume draft", "Sambung draf")) { restoreDraft(saved) }
                                .accessibilityIdentifier("transaction.draft.resume")
                        } else {
                            Text(tr("原账目已更新，旧草稿不能覆盖新记录。", "This entry has changed; the old draft cannot overwrite it.", "Rekod telah berubah; draf lama tidak boleh menimpanya."))
                        }
                        Button(tr("放弃旧草稿", "Discard old draft", "Buang draf lama"), role: .destructive) {
                            ExpenseDraftStorage.remove(draftStorageID); recoverable = nil
                        }
                    }
                }
                if splitOnly {
                splitHeading
                friendSplitSection
                } else {
                amountSection
                categorySection
                merchantSection
                Section {
                    if !friendPays {
                        BankAccountPicker(selection: accountChoice, side: .from, suggested: !accountByHand).disabled((original?.refunded ?? 0) > 0)
                    }
                    DatePicker(tr("日期", "Date", "Tarikh"), selection: $date, displayedComponents: [.date, .hourAndMinute])
                        .disabled((original?.refunded ?? 0) > 0 || screenshotImport)
                    tripRows
                    if tripID == nil {
                        Toggle(tr("不计入预算", "Exclude from budget", "Tidak termasuk bajet"), isOn: $excludedFromBudget)
                            .accessibilityIdentifier("transaction.excludeBudget")
                    }
                } footer: {
                        if tripID == nil && excludedFromBudget { Text(tr("账户照常扣款，支出单独列为预算外。", "Your account is still debited; spending is shown outside the budget.", "Akaun tetap ditolak; belanja dipaparkan di luar bajet.")).foregroundStyle(IslandTheme.quiet) }
                }
                if screenshotImport {
                    Section(tr("核对重复交易", "Review matching transactions", "Semak transaksi sepadan")) {
                        ForEach(model.ledger.expenses.filter { screenshotMatches.contains("expense:" + $0.id) }) { entry in
                            NavigationLink { ExpenseDetailView(id: entry.id, embeddedInNavigation: true) } label: {
                                Text(entry.displayName + " · " + money(entry.cents))
                            }
                        }
                        ForEach(model.ledger.tngNotices.filter { screenshotMatches.contains("notice:" + $0.id) }) { notice in
                            NavigationLink { TNGNoticeView(id: notice.id) } label: {
                                Text((notice.party ?? notice.provider) + " · " + money(notice.cents ?? 0))
                            }
                        }
                        if !screenshotMatches.isEmpty {
                            Toggle(tr("已核对：这是另一笔付款，仍要新增", "Checked: this is a separate payment to add", "Disemak: ini bayaran berasingan untuk ditambah"), isOn: Binding(get: {
                                screenshotMatches.isSubset(of: screenshotAcknowledged)
                            }, set: { screenshotAcknowledged = $0 ? screenshotMatches : [] }))
                        }
                        Text(tr("已有记录请返回查看，不要再次保存；同日同金额只提示可能重复。", "For an existing payment, go back without saving. Same-day amounts indicate possible duplicates only.", "Untuk bayaran sedia ada, kembali tanpa menyimpan. Amaun hari sama hanya menunjukkan kemungkinan pendua.")).font(.caption)
                    }
                }
                // Splitting is what many entries are for, so it doesn't wait among the rarer options.
                if !friendPays && !splitByItem { friendSplitSection }
                Section {
                    Button {
                        finishKeyboard()
                        moreDetails.toggle()
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(tr("更多账目选项", "More entry options", "Pilihan rekod lanjut")).font(.headline)
                                Text(tr("物品、付款人、税费、地点与外币", "Items, who paid, charges, location and currency", "Item, pembayar, caj, lokasi dan mata wang"))
                                    .font(.caption).foregroundStyle(IslandTheme.quiet)
                            }
                            Spacer()
                            Image(systemName: moreDetails ? "chevron.up" : "chevron.down").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                        }.padding(.vertical, 4).rowInk()
                    }.accessibilityIdentifier("transaction.moreOptions")
                        .accessibilityValue(moreDetails ? tr("已展开", "Expanded", "Dikembangkan") : tr("已收起", "Collapsed", "Diringkaskan"))
                }
                if moreDetails {
                chargeSection
                payerSection
                if friendPays && !splitByItem { friendSplitSection }
                if !model.ledger.trips.isEmpty {
                    Section(tr("旅行账本", "Travel book", "Buku perjalanan")) {
                        Picker(tr("预算归属", "Budget", "Bajet"), selection: chosenTrip) {
                            Text(tr("日常月预算", "Daily monthly budget", "Bajet bulanan harian")).tag(String?.none)
                            ForEach(model.ledger.trips) { trip in Text(trip.name).tag(Optional(trip.id)) }
                        }
                        Text(tr("旅行只扣独立预算，个人总支出仍会保留。", "Travel uses its own budget and remains in total spending.", "Perjalanan menggunakan bajet sendiri dan kekal dalam jumlah belanja."))
                            .font(.caption).foregroundStyle(IslandTheme.quiet)
                    }
                }
                ExpensePlaceField(place: $place, locator: placeLocator, notice: placeNotice) {
                    finishKeyboard(); editingPlace = true
                }
                ExpenseItemsFields(aiDisabled: saving || draftFinished || (original?.refunded ?? 0) > 0 || (original.map { model.ledger.hasActiveSettlement(expenseID: $0.id) } ?? false), items: $itemDrafts, totalCents: itemBase, defaultCategory: category, savedTransaction: original != nil, sharedFocus: $focusedField, friendNames: people.map(\.name), payer: friendPays ? payerName : nil, charges: chargesDraft, foreign: try? foreign())
                currencySection.disabled(screenshotImport)
                reimbursementSection
                Section { AICategorySettings() }.disabled((original?.refunded ?? 0) > 0 || screenshotImport)
                if let original {
                    if model.ledger.hasActiveSettlement(expenseID: original.id) {
                        Section {
                            Text(tr("此账目已参与结算。修改原消费前需先撤销相关结算；新增退款可直接在退款记录中处理。", "This expense is settled. Undo its settlements before editing the original purchase; add new refunds directly in Refunds.", "Belanja ini telah diselesaikan. Batalkan penyelesaian sebelum mengedit pembelian asal; tambah bayaran balik baharu terus dalam Bayaran balik."))
                            ForEach(model.ledger.settlements.filter { $0.active && $0.lines.contains { $0.expense.id == original.id && $0.applied != 0 } }) { record in
                                NavigationLink(tr("查看结算", "View settlement", "Lihat penyelesaian")) { SettlementDetailView(id: record.id) }
                            }
                        }
                    }
                    Section { NavigationLink(tr("退款记录", "Refunds", "Bayaran balik")) { RefundsView(expenseID: original.id) } }
                    if original.refunded > 0 { Text(tr("已有退款，金额、日期和分账已锁定。需修改时先撤销相关退款。", "Refunds exist. Amount, date and splits are locked. Undo refunds before changing these.", "Bayaran balik wujud. Amaun, tarikh dan pembahagian dikunci. Batalkan bayaran balik sebelum mengubahnya.")).font(.footnote).foregroundStyle(IslandTheme.quiet) }
                }
                if let summary = (original ?? initialDraft)?.receiptSummary {
                    Section(tr("收据税费", "Receipt charges", "Caj resit")) {
                        ReceiptDetailsDisclosure(summary: summary)
                        ShareLink(item: summary) { Label(tr("分享明细", "Share details", "Kongsi butiran"), systemImage: "square.and.arrow.up") }
                    }
                }
                }
                if let original {
                    Section {
                        Button(role: .destructive) { deleting = original } label: {
                            Label(tr("删除这笔账目", "Delete this entry", "Padam rekod ini"), systemImage: "trash")
                                .frame(maxWidth: .infinity, alignment: .center)
                        }
                        .modifier(ExpenseDeletionConfirmation(entry: original, asked: $deleting, onDeleted: { dismiss() }))
                    }
                }
                }
            }.yuejiListSurface().entryFormSpacing().scrollDismissesKeyboard(.interactively)
                .disabled(saving)
                .navigationTitle(splitOnly ? tr("分账", "Split", "Bahagi") : (original == nil ? EntryKindButton.pageTitle : tr("编辑账目", "Edit expense", "Edit belanja"))).navigationBarTitleDisplayMode(.inline).yuejiSheetSurface()
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("取消", "Cancel", "Batal"), systemImage: "xmark") { requestClose() }.disabled(saving) }; ToolbarItem(placement: .confirmationAction) { Button { beginSave() } label: {
                    EditorSaveLabel(saving: saving)
                }.yuejiPrimaryButton().disabled(rateLoading || saving || recoverable != nil || splitUnfinished) } }
                .toolbar {
                    ToolbarItemGroup(placement: .keyboard) {
                        // Saving without reaching for the top of the sheet.
                        if original == nil, recoverable == nil, let cents = try? total(), cents > 0 {
                            Button { beginSave() } label: { KeyboardSaveLabel(cents: cents, short: focusedField == .amount) }
                                .disabled(rateLoading || saving)
                                .accessibilityIdentifier("transaction.keyboardSave")
                        }
                        Spacer()
                        if focusedField == .amount { SumKeys(sum: $sum, amount: $amount) }
                        Button(tr("完成", "Done", "Selesai")) { finishKeyboard() }
                    }
                }
                .onAppear {
                    let firstLoad = !initialized
                    if firstLoad { Feedback.expectSave() }
                    load()
                    if firstLoad {
                        moreDetails = friendPays || chargesEnabled || !itemDrafts.isEmpty || currency != "MYR" || reimbursementEnabled || (original?.refunded ?? 0) > 0 || (original.map { model.ledger.hasActiveSettlement(expenseID: $0.id) } ?? false)
                    }
                }
                .navigationDestination(isPresented: $choosingCategory) {
                    CategoryListPage(selection: category) { chooseCategory($0) }
                }
                // A shop typed in a blank new entry brings its category at once, until one is picked by hand.
                .onChange(of: name) { _, value in suggestCategory(merchant: value, description: entryDescription) }
                .onChange(of: entryDescription) { _, value in suggestCategory(merchant: name, description: value) }
                .task {
                    // The amount is what a new entry starts with. After the sheet has risen, so both don't move at once.
                    guard blankEntry, amount.isEmpty, !UIAccessibility.isVoiceOverRunning else { return }
                    do { try await Task.sleep(for: .milliseconds(450)) } catch { return }
                    if recoverable == nil, amount.isEmpty, focusedField == nil { focusedField = .amount }
                }
                .onChange(of: snapshot) { _, _ in
                    followUsualAccount()
                    screenshotAcknowledged.removeAll()
                    draftSaveTask?.cancel()
                    draftSaveTask = Task { @MainActor in
                        do { try await Task.sleep(for: .milliseconds(350)) } catch { return }
                        persistDraft()
                    }
                }
                .onChange(of: phase) { _, value in
                    if value != .active { draftSaveTask?.cancel(); persistDraft() }
                }
                .task(id: currency) {
                    guard !model.isPreview else { return }
                    let request = UUID(), code = currency, submittedRate = rate
                    rateRequest = request
                    guard original == nil, !resumedDraft, code != "MYR" else { rateLoading = false; return }
                    rateLoading = true; defer { if rateRequest == request { rateLoading = false } }
                    do {
                        if let q = try await AutomaticRates.shared.refresh(code) {
                            try Task.checkCancellation()
                            guard !resumedDraft, currency == code, rateRequest == request else { return }
                            if rate == submittedRate { rate = q.text; rateDate = q.date; rateSource = q.source }
                            rateNote = q.source + " · " + dateLabel(q.date)
                        }
                    } catch {
                        if !Task.isCancelled { rateNote = tr("更新失败，已保留现有汇率，请核对日期。", "Refresh failed. Review the existing rate and date.", "Kemas kini gagal. Semak kadar dan tarikh sedia ada.") }
                    }
                }
                .alert(tr("无法保存", "Unable to save", "Tidak dapat menyimpan"), isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) { Button(tr("重试", "Retry", "Cuba lagi")) { beginSave() }; Button(tr("继续编辑", "Keep editing", "Terus edit"), role: .cancel) {} } message: { Text(error ?? "") }
            }
        }.ledgerFeedback(modal: true)
            .onChange(of: entryType) { _, type in
                guard original == nil, initialDraft == nil else { return }
                if type == "friendPaid" { friendPays = true; friendPaidMode = "mine"; moreDetails = true }
                else if type == "expense" { friendPays = false }
                if ["expense", "friendPaid"].contains(type), currency == "MYR", amount != carry.amount { amount = carry.amount }
            }
            .onChange(of: currency == "MYR" ? amount : "") { _, ringgit in
                if original == nil, initialDraft == nil { carry.amount = ringgit }
            }
            .task(id: initialized && recoverable == nil) {
                guard initialized, recoverable == nil, !startedLocation, original == nil,
                      !resumedDraft, !model.isPreview else { return }
                guard abs(date.timeIntervalSinceNow) < 300 else {
                    placeNotice = tr("补记账目不会使用当前位置，请按需选择消费地点。", "Past entries do not use your current location. Choose a place if needed.", "Rekod lama tidak menggunakan lokasi semasa. Pilih tempat jika perlu.")
                    return
                }
                // Once the sheet has risen, so the two don't compete for the same moment.
                do { try await Task.sleep(for: .milliseconds(600)) } catch { return }
                guard !startedLocation else { return }
                startedLocation = true
                if place == nil { placeLocator.start(automatic: true) }
            }
            .onDisappear { draftSaveTask?.cancel(); persistDraft(); placeLocator.cancel() }
            .onChange(of: place) { _, value in
                if value != placeLocator.result { placeLocator.cancel() }
            }
            .onChange(of: placeLocator.result) { _, value in
                guard let value, !editingPlace, !saving, !draftFinished else { return }
                guard original != nil || value.belongsToRecordingTime(date) else { return }
                placeNotice = nil
                // Automatic metadata alone must not make an untouched form dirty.
                if value.capturedAt != nil { initialSnapshot?.place = value }
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) { place = value }
            }
            .onChange(of: date) { _, value in
                guard initialized, original == nil else { return }
                if tripFollowsDate { tripID = TripMath.continuing(model.ledger, on: value) }
                if abs(value.timeIntervalSinceNow) > 300 { placeLocator.cancel() }
                if let place, !place.belongsToRecordingTime(value) {
                    self.place = nil; initialSnapshot?.place = nil
                    placeNotice = tr("日期已改变，已移除当前自动定位，避免记错消费地点。可手动选择地点。", "Date changed. The automatic location was removed; you can select the purchase location.", "Tarikh berubah. Lokasi automatik dibuang; anda boleh memilih lokasi belanja.")
                }
            }
            .sheet(isPresented: $editingPlace) {
                ExpensePlaceMapSheet(initial: place, merchantHint: name, transactionDate: date,
                    receiptAddress: original?.receiptMerchantAddress ?? "", receiptPhone: original?.receiptMerchantPhone ?? "") { value in
                    placeNotice = nil
                    var chosen = value
                    chosen.capturedAt = nil // An explicit map choice is not an automatic recording-time guess.
                    chosen.userConfirmed = chosen.userConfirmed == true || chosen.applePlaceID != nil
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) { place = chosen }
                }
            }
            .editorDismissal(hasChanges: hasChanges, saving: saving, confirming: $confirmingDiscard, discard: {
                finishDraft(); dismiss()
            })
            .environment(\.finishEntry, { finishDraft(); dismiss() })
            .environment(\.entryCarry, original == nil && initialDraft == nil ? carry : nil)
            .environment(\.chooseEntryKind, { finishKeyboard(); choosingKind = true })
            .sheet(isPresented: $choosingKind, onDismiss: resumeTyping) { EntryKindSheet(selection: $entryType) }
    }
    /// After a look at the kinds the number pad comes back, as long as the amount is still to be typed.
    private func resumeTyping() {
        guard blankEntry, recoverable == nil, amount.isEmpty, !UIAccessibility.isVoiceOverRunning,
              entryType == "expense" || entryType == "friendPaid" else { return }
        focusedField = .amount
    }
    private func persistDraft() {
        guard initialized, !model.isPreview, !draftFinished, recoverable == nil else { return }
        guard hasChanges else { ExpenseDraftStorage.remove(draftStorageID); return }
        ExpenseDraftStorage.write(SavedExpenseDraft(base: original, seed: draftSeed,
            fields: snapshot, rateDate: rateDate, rateSource: rateSource), id: draftStorageID)
    }
    private func finishDraft() {
        draftSaveTask?.cancel()
        draftFinished = true
        if !model.isPreview { ExpenseDraftStorage.remove(draftStorageID) }
    }
    private func restoreDraft(_ draft: SavedExpenseDraft) {
        place = draft.fields.place
        tripID = draft.fields.tripID; tripFollowsDate = false
        bankAccountID = draft.fields.bankAccountID; accountByHand = bankAccountID != nil
        guard draft.supported, draft.base == original else { return }
        let t = draft.fields.text, f = draft.fields.flags
        excludedFromBudget = draft.fields.excludedFromBudget == true
        name = t[0]; entryDescription = t[1]; amount = t[2]; currency = t[3]; rate = t[4]
        category = t[5]; entryType = t[6]; payerName = t[7]; friendPaidMode = t[8]; friendShareText = t[9]
        reimbursementRecipient = t[10]; reimbursementAmount = t[11]; chargeSubtotal = t[12]
        sstPercent = t[13]; servicePercent = t[14]; chargeRounding = t[15]
        rememberCategory = f[0]; splitting = f[1]; friendPays = f[2]; fuel = f[3]; equal = f[4]
        includeMe = f[5]; reimbursementEnabled = f[6]; chargesEnabled = f[7]
        date = draft.fields.date; itemDrafts = draft.fields.items; people = draft.fields.people
        rateDate = draft.rateDate; rateSource = draft.rateSource; foreignExpanded = currency != "MYR"
        draftSeed = draft.seed; resumedDraft = true; recoverable = nil
    }
    /// A new expense started from nothing: not an edit, a draft, a notice or an import.
    private var blankEntry: Bool {
        original == nil && initialDraft == nil && pendingNotice == nil && !startsReimbursement && !startWithSplit && !model.isPreview
    }
    private var locked: Bool { (original?.refunded ?? 0) > 0 }
    private var amountSection: some View {
        Section {
            // The kind and the amount are one row, so that the moon has the height of both.
            VStack(alignment: .leading, spacing: 0) {
            if original == nil && initialDraft == nil { EntryKindButton(selection: $entryType) }
            VStack(alignment: .leading, spacing: 2) {
                EntryAmountRow(amount: amount, sum: sum, currency: currency, pickCurrency: locked || screenshotImport ? nil : { chooseCurrency($0) }) {
                    AmountField(amount: $amount, sum: $sum, typing: focusedField == .amount)
                        .focused($focusedField, equals: .amount)
                        .accessibilityIdentifier("transaction.amount")
                        .accessibilityLabel(tr("付款金额", "Payment amount", "Amaun bayaran"))
                }
                .modifier(MissingShake(progress: reduceMotion ? 0 : CGFloat(missingAmount)))
                .animation(reduceMotion ? nil : .linear(duration: 0.4), value: missingAmount)
                if currency != "MYR", let converted = try? total() {
                    Text("≈ " + money(converted)).font(.subheadline).monospacedDigit().foregroundStyle(IslandTheme.quiet)
                }
            }
            .modifier(SameAmountSearch(amount: amount, active: namesNoShop, shops: $sameAmount))
            }
            .amountMoon(company)
            .pageRow(top: original == nil && initialDraft == nil ? 3 : 0, bottom: 12)
        }.listSectionSpacing(8).disabled(locked)
    }
    /// What the moon beside the amount knows about it: what it does to today's share and to the month, as far as this
    /// payment counts towards them.
    private var company: AmountCompany {
        let meaning: AmountMeaning? = self.meaning
        return AmountCompany(mood: meaning?.mood, words: meaning?.words(hidden: SavedWords.hidden), picked: category, missing: missingAmount, saving: saving)
    }
    private var meaning: AmountMeaning? {
        let empty: Bool = amount.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if empty { return .empty }
        // Only a plain payment of today changes what is left today; for the rest the moon just keeps company.
        guard original == nil, !friendPays, !splitting, itemDrafts.isEmpty, !reimbursementEnabled, !excludedFromBudget, tripID == nil,
              Calendar.app.isDateInToday(date), let cents = try? total() else { return nil }
        let ledger: Ledger = model.ledger
        let day: Date = Calendar.app.startOfDay(for: date)
        let key: String = "entry.today." + String(DayNumber.of(day)) + (model.isPreview ? "|preview" : "")
        let budget: BudgetSnapshot = DerivedCache.shared.value(key, revision: model.ledgerRevision) { BudgetSnapshot(ledger: ledger, now: day) }
        return AmountMeaning.of(cents, todayLeft: budget.todayLeft(at: day), monthLeft: budget.monthLeft(at: day), spent: budget.spent)
    }
    private func chooseCurrency(_ code: String) {
        currency = code
        if let q = model.ledger.rates[code] { rate = q.text; rateDate = q.date; rateSource = q.source }
        else { rate = ""; rateSource = "Manual"; rateDate = Date() }
        // The rate is among the options below.
        if code != "MYR" { foreignExpanded = true; moreDetails = true }
    }
    private func chooseCategory(_ name: String) {
        manualCategory = true
        category = name
    }
    private func suggestCategory(merchant: String, description: String) {
        guard initialized, blankEntry, recoverable == nil, !resumedDraft, !manualCategory, !fuel, itemDrafts.isEmpty else { return }
        let suggested: String = model.ledger.purchaseCategory(merchant: merchant, description: description)
        if model.ledger.categoryNames.contains(suggested), suggested != category { category = suggested }
    }
    private var accountChoice: Binding<String?> {
        Binding(get: { bankAccountID }, set: { bankAccountID = $0; accountByHand = true })
    }
    /// A new payment starts with the account this shop was last paid from, or else the one this kind of payment usually
    /// comes from. Payments from a notification or a screenshot say it themselves.
    private func followUsualAccount() {
        guard original == nil, pendingNotice == nil, !screenshotImport, !accountByHand, !friendPays, !draftFinished else { return }
        let ledger: Ledger = model.ledger
        guard !ledger.bankAccounts.isEmpty else { return }
        // "Other" that nobody picked says nothing about the payment.
        let kind: String? = category == "其他" ? nil : category
        let cache: String = "entry.account|" + (kind ?? "") + (model.isPreview ? "|preview" : "")
        let habit: String? = DerivedCache.shared.value(cache, revision: model.ledgerRevision) { UsualAccount.paying(ledger, category: kind) }
        let key: String = friendKey(name)
        let last: String? = key.isEmpty ? nil : knownShops.first { $0.id == key }?.account
        let here: String? = last.flatMap { id in ledger.bankAccounts.contains { $0.id == id } ? id : nil }
        if let next = here ?? habit, next != bankAccountID { bankAccountID = next }
    }
    private var knownShops: [KnownMerchant] {
        let ledger: Ledger = model.ledger
        return DerivedCache.shared.value("entry.shops" + (model.isPreview ? "|preview" : ""), revision: model.ledgerRevision) { MerchantSuggestions.known(ledger) }
    }
    private func useShop(_ shop: KnownMerchant) {
        name = shop.name
        if itemDrafts.isEmpty, model.ledger.categoryNames.contains(shop.category) { chooseCategory(shop.category) }
        // The account it was paid from last time, unless one is chosen already.
        if bankAccountID == nil, !friendPays, let account = shop.account, model.ledger.bankAccounts.contains(where: { $0.id == account }) { bankAccountID = account }
        FeedbackHaptics.selection()
        finishKeyboard()
    }
    private var categoryTiles: [String] {
        let ledger: Ledger = model.ledger
        let uses: [String: Int] = DerivedCache.shared.value("entry.categoryUses" + (model.isPreview ? "|preview" : ""), revision: model.ledgerRevision) { CategoryTiles.uses(ledger.expenses) }
        return CategoryTiles.shown(ledger.categoryNames, uses: uses, selected: category)
    }
    private var categorySection: some View {
        Section {
            if typeSize.isAccessibilitySize {
                Picker(tr("分类", "Category", "Kategori"), selection: Binding(get: { category }, set: { chooseCategory($0) })) {
                    ForEach(model.ledger.categoryNames, id: \.self) { item in
                        model.ledger.categoryChoice(item).tag(item)
                    }
                }.pickerStyle(.navigationLink).disabled(!itemDrafts.isEmpty)
                    .accessibilityIdentifier("transaction.category")
            } else {
                CategoryTileGrid(names: categoryTiles, selection: category, pick: { chooseCategory($0) }, showAll: {
                    finishKeyboard(); choosingCategory = true
                })
                .padding(.vertical, 8)
                .disabled(!itemDrafts.isEmpty).opacity(itemDrafts.isEmpty ? 1 : 0.45)
            }
            if showsUsual {
                let usual: [UsualPayment] = usualPayments
                if !usual.isEmpty {
                    UsualPaymentChips(payments: usual) { useUsual($0) }
                        .transition(.opacity)
                }
            } else if namesNoShop && !sameAmount.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Label(tr("以前付过这个金额", "Paid this amount before", "Pernah bayar amaun ini"), systemImage: "clock.arrow.circlepath").labelStyle(.tight)
                        .font(.caption.weight(.medium)).foregroundStyle(IslandTheme.quiet)
                    MerchantSuggestionChips(shops: sameAmount) { useShop($0) }
                }
                .padding(.vertical, 4)
                .transition(.opacity)
            }
        } footer: {
            if !itemDrafts.isEmpty {
                Text(tr("填写物品后，消费按每件物品的分类统计。", "When items are entered, spending uses each item's category.", "Apabila item diisi, belanja menggunakan kategori setiap item.")).foregroundStyle(IslandTheme.quiet)
            }
        }.disabled(locked)
    }
    /// Help with naming the shop is offered only for a blank new expense in ringgit.
    private var namesNoShop: Bool {
        guard original == nil, initialDraft == nil else { return false }
        guard pendingNotice == nil, recoverable == nil else { return false }
        guard !friendPays, currency == "MYR" else { return false }
        return name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
    /// The payments usual at this hour, until something is typed; from then on the amount itself says more.
    private var showsUsual: Bool { namesNoShop && amount.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    /// Around the entry's time (so a back-dated breakfast still finds breakfast) and near its place, if it has one.
    private var usualPayments: [UsualPayment] {
        let when: Date = date
        let latitude: Double? = place?.latitude
        let longitude: Double? = place?.longitude
        let slot: Int = Int(when.timeIntervalSince1970 / 900)
        let spot: String = latitude.map { String(format: "%.3f", $0) } ?? "-"
        let spotLon: String = longitude.map { String(format: "%.3f", $0) } ?? "-"
        let key: String = "usual|\(slot)|\(spot)|\(spotLon)|" + (model.isPreview ? "preview" : "")
        return DerivedCache.shared.value(key, revision: model.ledgerRevision) {
            UsualPayments.make(model.ledger, now: when, latitude: latitude, longitude: longitude)
        }
    }
    private func useUsual(_ payment: UsualPayment) {
        withAnimation(reduceMotion ? nil : YueJiMotion.standard) {
            amount = Currency.input(payment.cents, "MYR")
            name = payment.merchant
        }
        if model.ledger.categoryNames.contains(payment.category) {
            category = payment.category
            manualCategory = true
        }
        FeedbackHaptics.selection()
    }
    private var reimbursementSection: some View {
        ReimbursementDraftFields(enabled: $reimbursementEnabled, recipient: $reimbursementRecipient,
                                 amount: $reimbursementAmount,
                                 canRemove: (original?.reimbursement?.receipts.isEmpty ?? true), friendPaid: friendPays,
                                 sharedFocus: $focusedField)
    }
    private var chargeSection: some View {
        ExpenseChargeFields(enabled: $chargesEnabled, subtotal: $chargeSubtotal, sst: $sstPercent, service: $servicePercent, rounding: $chargeRounding,
                            currency: currency, actualMinor: try? Currency.parse(amount, code: currency), applyTotal: { minor in
                                amount = Currency.input(minor, currency)
                                focusedField = nil
                            }, sharedFocus: $focusedField)
            .disabled((original?.chargeEditsLocked ?? false) || (original.map { model.ledger.hasActiveSettlement(expenseID: $0.id) } ?? false))
            .onChange(of: chargesEnabled) { _, enabled in
                if enabled, original == nil, initialDraft == nil, chargeSubtotal.isEmpty { chargeSubtotal = amount }
            }
    }
    private var payerSection: some View {
        Section {
            Picker(tr("付款人", "Payer", "Pembayar"), selection: $friendPays) {
                Text(tr("我付款", "Paid by me", "Dibayar oleh saya")).tag(false)
                Text(tr("别人付款", "Paid by someone else", "Dibayar oleh orang lain")).tag(true)
            }.disabled(pendingNotice != nil || screenshotImport)
            if friendPays {
                TextField(tr("付款人姓名", "Who paid", "Nama pembayar"), text: $payerName)
                if !model.friends.isEmpty {
                    Menu(tr("选择已有的人", "Choose someone you know", "Pilih orang sedia ada")) {
                        ForEach(model.friends) { friend in Button(friend.name) { payerName = friend.name } }
                    }
                }
            }
        } header: {
            Text(tr("谁付款", "Who paid", "Siapa membayar")).foregroundStyle(IslandTheme.quiet)
        } footer: { Text(tr("消费按个人份额计算；他人代付不会计入我账户的付款。", "Spending uses your personal share. Someone else's payment does not count as money leaving your account.", "Belanja menggunakan bahagian anda. Bayaran orang lain tidak dikira sebagai wang keluar daripada akaun anda.")).foregroundStyle(IslandTheme.quiet) }
            .disabled((original?.refunded ?? 0) > 0 || (original.map { model.ledger.hasActiveSettlement(expenseID: $0.id) } ?? false))
    }
    private var merchantSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 12) {
                if !typeSize.isAccessibilitySize { Image(systemName: "storefront").foregroundStyle(IslandTheme.quiet).frame(width: 24).accessibilityHidden(true) }
                TextField(tr("商户（选填）", "Merchant (optional)", "Peniaga (pilihan)"), text: $name)
                    .autocorrectionDisabled()
                    .accessibilityIdentifier("transaction.merchant")
                    .focused($focusedField, equals: .merchant).submitLabel(.done)
                    .onSubmit { finishKeyboard() }
                }
                if focusedField == .merchant {
                    let shops: [KnownMerchant] = MerchantSuggestions.matching(name, in: knownShops)
                    if !shops.isEmpty { MerchantSuggestionChips(shops: shops) { useShop($0) } }
                }
            }.padding(.vertical, 4)
            VStack(alignment: .leading, spacing: 8) {
                // By their tops: a field that grows line by line reports no usable baseline.
                HStack(alignment: .top, spacing: 12) {
                if !typeSize.isAccessibilitySize { Image(systemName: "text.alignleft").foregroundStyle(IslandTheme.quiet).frame(width: 24).padding(.top, 3).accessibilityHidden(true) }
                TextField(tr("账目名称／描述（选填）", "Name / description (optional)", "Nama / penerangan (pilihan)"), text: $entryDescription, axis: .vertical)
                    .lineLimit(1...4)
                    .focused($focusedField, equals: .entryDescription)
                    .accessibilityIdentifier("transaction.description")
                }
            // Inside the description's row, so it takes no room of its own until it has something to say.
            if itemDrafts.isEmpty && (original == nil || moreDetails) {
                AIClassificationRow(text: entryDescription, merchant: name, rememberedCategory: model.ledger.merchantCategories[friendKey(name)], categories: model.ledger.categoryNames, category: $category, manuallySelected: manualCategory || fuel || saving || draftFinished || resumedDraft || recoverable != nil || (original != nil && name == original?.merchant && entryDescription == (original?.entryDescription ?? "")) || (original.map { model.ledger.hasActiveSettlement(expenseID: $0.id) } ?? false))
            }
            }.padding(.vertical, 4)
            // Not while shops are offered: the name is only half typed then.
            if offersToRemember && (focusedField != .merchant || MerchantSuggestions.matching(name, in: knownShops).isEmpty) {
                let shop: String = name.trimmingCharacters(in: .whitespacesAndNewlines)
                let label: String = categoryLabel(category)
                Toggle(tr("下次「\(shop)」也用「\(label)」", LocalizedPhrase("Use \(label) for \(shop) next time"), "Guna \(label) untuk \(shop) lain kali"), isOn: $rememberCategory)
                    .accessibilityIdentifier("transaction.rememberCategory")
            }
        }.disabled(locked)
    }
    /// "Other" that nobody picked says nothing about the shop, so it is neither offered nor kept.
    private var worthRemembering: Bool { itemDrafts.isEmpty && (manualCategory || category != "其他") }
    /// Only when it would change something: a shop is named, and this isn't already the category kept for it.
    private var offersToRemember: Bool {
        let key: String = friendKey(name)
        return worthRemembering && !key.isEmpty && model.ledger.merchantCategories[key] != category
    }
    private var currencySection: some View {
        Section {
            DisclosureGroup(isExpanded: $foreignExpanded.animation(reduceMotion ? nil : YueJiMotion.standard)) {
                Picker(tr("币种", "Currency", "Mata wang"), selection: Binding(get: { currency }, set: { chooseCurrency($0) })) { ForEach(Currency.codes, id: \.self) { Text($0).tag($0) } }
                if currency != "MYR" {
                    if rateLoading { ProgressView() }
                    if !rateNote.isEmpty { Text(rateNote).font(.footnote).foregroundStyle(IslandTheme.quiet) }
                    Text("1 \(currency) = ? MYR").font(.footnote).foregroundStyle(IslandTheme.quiet)
                    TextField(tr("汇率", "Exchange rate", "Kadar pertukaran"), text: $rate).keyboardType(.decimalPad).focused($focusedField, equals: .rate).disabled(rateLoading)
                    Text(tr("可填写银行实际汇率。保存后不会随参考汇率变化。", "You may enter your bank's actual rate. Saved entries will not change with market rates.", "Anda boleh isi kadar sebenar bank. Rekod disimpan tidak berubah mengikut kadar pasaran.")).font(.footnote).foregroundStyle(IslandTheme.quiet)
                    if let n = try? total() { LabeledContent(tr("换算为", "Converted to", "Ditukar kepada"), value: money(n)) }
                }
            } label: {
                LabeledContent(tr("外币与汇率", "Currency and rate", "Mata wang dan kadar"), value: currency)
            }
        }.disabled((original?.refunded ?? 0) > 0)
    }
    /// A friend from the chips takes the first line still without a name, or a new one.
    private func addFriend(_ name: String) {
        if let blank = people.firstIndex(where: { $0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) { people[blank].name = name }
        else { var draft = FriendDraft(); draft.name = name; people.append(draft) }
    }
    /// One friend of the split: who, and what they pay: worked out when it is equal, typed when it is not.
    private func splitRow(_ person: FriendDraft, shares: [Int]?) -> some View {
        let p: Binding<FriendDraft> = rowBinding(person, in: $people)
        let index: Int = people.firstIndex { $0.id == person.id } ?? 0
        let nameless: Bool = person.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        // At the largest text sizes the amount goes under the name instead of squeezing it.
        let layout: AnyLayout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 10))
        return HStack(spacing: 10) {
            Group {
                if nameless { Image(systemName: "person.crop.circle.dashed").font(.system(size: 28)).foregroundStyle(.tertiary) }
                else { IslandAvatar(name: person.name, size: 32) }
            }
            .frame(width: 32, height: 32).accessibilityHidden(true)
            layout {
            TextField(tr("对方姓名", "Their name", "Nama mereka"), text: p.name)
            if equal {
                if let shares, shares.indices.contains(index) { Text(money(shares[index])).monospacedDigit().foregroundStyle(IslandTheme.quiet).fixedSize() }
            } else {
                HStack(spacing: 4) {
                    Text("RM").foregroundStyle(IslandTheme.quiet).fixedSize()
                    TextField("0.00", text: p.amount).keyboardType(.decimalPad).monospacedDigit().multilineTextAlignment(.trailing)
                        .frame(minWidth: 56).fixedSize(horizontal: true, vertical: false)
                        .accessibilityLabel(tr("金额", "Amount", "Amaun"))
                }
            }
            }
            Button(role: .destructive) { people.removeAll { $0.id == person.id } } label: { Image(systemName: "minus.circle").frame(minWidth: 44, minHeight: 44).contentShape(Rectangle()) }
                // Only the icon removes the friend, not a tap elsewhere in the row.
                .buttonStyle(.borderless)
                .accessibilityLabel(tr("移除这个人", "Remove person", "Buang orang ini"))
                .disabled(!person.repayments.isEmpty || people.count == 1)
        }
        // The line under a friend starts at the face, not under the amount.
        .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
    }
    /// Typing own amounts starts from the equal ones, so only what differs has to be changed.
    private func startCustomAmounts() {
        // A split that is already saved keeps its own amounts, zeros included.
        guard original?.shares.isEmpty ?? true, !equal else { return }
        guard people.allSatisfy({ ((try? toCents($0.amount)) ?? 0) == 0 }), let whole = try? total(), whole > 0 else { return }
        let values: [Int] = equalShares(total: whole, count: people.count, includeMe: includeMe)
        for index in people.indices where values.indices.contains(index) { people[index].amount = Currency.input(values[index], "MYR") }
    }
    /// The items say whose they are, so there is nothing to split here.
    private var splitByItem: Bool { itemDrafts.contains { $0.ownership != nil } }
    private var friendSplitSection: some View {
        Section {
            if !itemDrafts.contains(where: { $0.ownership != nil }) {
            if friendPays {
                Picker(tr("归属与分摊", "Ownership and split", "Pemilikan dan pembahagian"), selection: $friendPaidMode) {
                    Text(tr("各半", "Equal halves", "Separuh sama rata")).tag("equal")
                    Text(tr("自定金额", "Custom amounts", "Amaun tersuai")).tag("custom")
                    Text(tr("全是我的", "Entirely mine", "Sepenuhnya milik saya")).tag("mine")
                    Text(tr("全是别人的", "Entirely someone else's", "Sepenuhnya milik orang lain")).tag("friend")
                }
                if friendPaidMode == "custom" { TextField(tr("对方自己的份额 · MYR", "Their own share · MYR", "Bahagian mereka sendiri · MYR"), text: $friendShareText).keyboardType(.decimalPad) }
                if let total = try? total(), let theirs = try? friendPaidShare(total) {
                    LabeledContent(tr("我的原始份额", "My original share", "Bahagian asal saya"), value: money(total - theirs))
                    LabeledContent(tr("对方自己的份额", "Their own share", "Bahagian mereka sendiri"), value: money(theirs))
                }
            } else {
            // On the split's own page the switch only takes away a split that is already there.
            if !splitOnly || !(original?.shares.isEmpty ?? true) {
                Toggle(tr("分账与往来", "Split with others", "Bahagi dengan orang lain"), isOn: $splitting)
            }
            if !splitting && moreDetails {
                Button(tr("全是别人的", "Entirely someone else's", "Sepenuhnya milik orang lain")) { splitting = true; equal = true; includeMe = false; people = Array(people.prefix(1)) }
            }
            if splitting {
                if original == nil, people.allSatisfy({ $0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }),
                   let last = model.ledger.expenses.filter({ !$0.shares.isEmpty && $0.paidByFriend == nil }).max(by: { $0.date < $1.date }) {
                    Button(tr("沿用上次分账的人", "Use the people from the last split", "Guna orang daripada pembahagian terakhir")) {
                        people = last.shares.map { share in var draft = FriendDraft(); draft.name = share.name; return draft }
                    }
                }
                // Who first, then how.
                let offered: [String] = SplitFriends.offered(model.ledger, taken: people.map(\.name))
                if !offered.isEmpty { SplitFriendChips(names: offered) { addFriend($0) } }
                Picker(tr("分摊方式", "Split method", "Cara pembahagian"), selection: $equal) { Text(tr("平均", "Equal", "Sama rata")).tag(true); Text(tr("自定", "Custom", "Tersuai")).tag(false) }.pickerStyle(.segmented)
                    .onChange(of: equal) { _, _ in startCustomAmounts() }
                let whole: Int? = try? total()
                let shares: [Int] = equal ? equalShares(total: whole ?? 0, count: people.count, includeMe: includeMe) : people.map { (try? toCents($0.amount)) ?? 0 }
                ForEach(people) { person in splitRow(person, shares: whole == nil ? nil : shares) }
                Button(tr("添加一个人", "Add person", "Tambah orang")) { people.append(FriendDraft()) }
                if equal { Toggle(tr("我也参与分摊", "Include my share", "Termasuk bahagian saya"), isOn: $includeMe) }
                if let whole {
                    let mine: Int = whole - shares.reduce(0, +)
                    LabeledContent(tr("我的份额", "My share", "Bahagian saya")) {
                        Text(money(mine)).monospacedDigit().fontWeight(.semibold).foregroundStyle(mine < 0 ? IslandPalette.pumpkin : Color.primary)
                    }
                }
                if !splitOnly {
                    Toggle(tr("行程油费", "Trip fuel cost", "Kos minyak perjalanan"), isOn: $fuel).onChange(of: fuel) { _, value in if value { category = "交通" } }
                }
            }
            }
            }
        } footer: {
            if splitting && currency != "MYR" && !splitByItem {
                Text(tr("分账和还款都按 MYR 计算。", "Shares and repayments are in MYR.", "Bahagian dan bayaran balik dikira dalam MYR.")).foregroundStyle(IslandTheme.quiet)
            }
        }
            .disabled((original?.refunded ?? 0) > 0)
            .animation(reduceMotion ? nil : YueJiMotion.standard, value: splitting)
            .animation(reduceMotion ? nil : YueJiMotion.standard, value: people.count)
    }
    private func load() {
        guard !initialized else { return }; initialized = true
        defer { initialSnapshot = snapshot }
        draftSeed = initialDraft
        if !model.isPreview { recoverable = ExpenseDraftStorage.read(draftStorageID) }
        if original == nil {
            date = initialDate; splitting = startWithSplit
            reimbursementEnabled = startsReimbursement
            if initialDraft == nil {
                tripID = startingTrip ?? TripMath.continuing(model.ledger, on: initialDate)
                tripFollowsDate = startingTrip == nil
            }
        }
        if let e = original ?? initialDraft {
            name = e.merchant; date = e.date; category = e.category; fuel = e.fuel
            entryDescription = e.entryDescription ?? ""
            excludedFromBudget = e.excludedFromBudget == true
            place = e.place
            tripID = e.tripID
            bankAccountID = e.bankAccountID
            if let claim = e.reimbursement {
                reimbursementEnabled = true
                reimbursementRecipient = claim.recipient
                reimbursementAmount = Currency.input(claim.cents, "MYR")
            }
            friendPays = e.paidByFriend != nil; payerName = e.paidByFriend ?? ""
            if friendPays { friendPaidMode = "custom"; friendShareText = Currency.input(e.shares.first?.cents ?? 0, "MYR") }
            itemDrafts = (e.items ?? []).map(ExpenseItemDraft.init)
            splitting = !e.shares.isEmpty; equal = e.shares.isEmpty
            if splitting { people = e.shares.map(FriendDraft.init) }
            currency = e.foreign?.currency ?? "MYR"
            // A draft without an amount starts empty: typing after "0.00" would make it 0.0045.
            let minor: Int = e.foreign?.minor ?? e.cents
            amount = original == nil && minor == 0 ? "" : Currency.input(minor, currency)
            if let charges = e.charges {
                chargesEnabled = true
                chargeSubtotal = Currency.input(charges.subtotal, charges.currency)
                sstPercent = ExpenseCharges.percentText(charges.sstBasisPoints)
                servicePercent = ExpenseCharges.percentText(charges.serviceBasisPoints)
                chargeRounding = Currency.input(charges.roundingMinor ?? 0, charges.currency)
            }
            foreignExpanded = currency != "MYR"
            if let fx = e.foreign { rate = fx.quote.text; rateDate = fx.quote.date; rateSource = fx.quote.source }
            // "Split this?" on the Friends tab opens an existing payment ready to add friends.
            if startWithSplit && !splitting && !friendPays { splitting = true; equal = true }
        }
        accountByHand = original != nil || bankAccountID != nil
        followUsualAccount()
    }
    private func friendPaidShare(_ total: Int) throws -> Int {
        switch friendPaidMode {
        case "mine": return 0
        case "friend": return total
        case "equal": return equalShares(total: total, count: 1, includeMe: true)[0]
        default:
            let amount = try nonnegativeCents(friendShareText)
            guard amount <= total else { throw settlementError("份额不能超过总额。", "Share cannot exceed the total.", "Bahagian tidak boleh melebihi jumlah.") }
            return amount
        }
    }
    private func finishKeyboard() {
        if focusedField != nil {
            // The item fields and transaction fields have one SwiftUI focus owner.
            // Do not also force UIKit resignation while SwiftUI reconciles its focus.
            focusedField = nil
        } else {
            // Friend/payer fields do not participate in the explicit focus chain.
            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        }
    }
    private func beginSave() {
        guard !saving else { return }
        if amount.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            // Shown where it is missing rather than in an alert.
            missingAmount += 1
            Feedback.play(.refused)
            UIAccessibility.post(notification: .announcement, argument: tr("请填写金额", "Enter the amount", "Masukkan amaun"))
            focusedField = .amount
            return
        }
        finishKeyboard()
        saving = true
        Task { @MainActor in
            await Task.yield()
            await commit()
            saving = false
        }
    }
    private func commit() async {
        do {
            let n = try total(); var entry = original ?? draftSeed ?? Expense(merchant: "", cents: n)
            if entry.cents != n || currency != "MYR" { entry.receiptSummary = nil }
            if let original, original.date != date { entry.timeSource = "edited" }
            entry.merchant = name.trimmingCharacters(in: .whitespacesAndNewlines); entry.cents = n; entry.date = date; entry.category = category; entry.fuel = fuel
            let description = entryDescription.trimmingCharacters(in: .whitespacesAndNewlines)
            entry.entryDescription = description.isEmpty ? nil : description
            entry.place = place
            entry.tripID = tripID
            entry.excludedFromBudget = excludedFromBudget ? true : nil
            entry.bankAccountID = friendPays ? nil : bankAccountID
            var fx = try foreign()
            if let old = original?.foreign, old.currency == currency, old.quote.text == rate { fx?.quote = old.quote }
            else if let saved = model.ledger.rates[currency], saved.text == rate { fx?.quote = saved }
            else if fx != nil { fx?.quote.source = "Manual"; fx?.quote.date = Date() }
            entry.foreign = fx
            let previousCharges = entry.charges
            entry.charges = chargesEnabled ? try ExpenseCharges.draft(currency: currency, subtotal: chargeSubtotal, sst: sstPercent, service: servicePercent, rounding: chargeRounding) : nil
            if entry.charges != previousCharges { entry.receiptSummary = nil }
            try entry.validateCharges()
            entry.paidByFriend = friendPays ? payerName.trimmingCharacters(in: .whitespacesAndNewlines) : nil
            let savedItems = try itemDrafts.map { try $0.savedItem() }
            let byItem = savedItems.contains { $0.ownership != nil }
            if let original, original.refunded > 0 {
                guard entry.cents == original.cents, entry.date == original.date, entry.foreign == original.foreign, entry.paidByFriend == original.paidByFriend else { throw reviewError("已有退款，请先撤销退款再修改金额或日期。", "Undo refunds before changing amount or date.", "Batalkan bayaran balik sebelum mengubah amaun atau tarikh.") }
            }
            if !byItem {
            if !splitting && (original?.shares.contains { !$0.repayments.isEmpty } ?? false) { throw LedgerError.invalid(tr("请先撤销已有还款。", "Undo repayments before removing the split.", "Batalkan bayaran balik sebelum membuang pembahagian.")) }
            if friendPays {
                guard !(original?.shares.contains { !$0.repayments.isEmpty || !($0.returns ?? []).isEmpty } ?? false) else { throw settlementError("请先撤销已有还款再更改付款人。", "Undo existing repayments before changing payer.", "Batalkan bayaran sedia ada sebelum menukar pembayar.") }
                entry.shares = [Share(id: people.first?.id ?? UUID().uuidString, name: payerName.trimmingCharacters(in: .whitespacesAndNewlines), cents: try friendPaidShare(n))]
            } else if splitting {
                let values: [Int]
                if equal { values = equalShares(total: n, count: people.count, includeMe: includeMe) }
                else { values = try people.map { p in if p.amount == "0" || p.amount == "0.00" { return 0 }; return try toCents(p.amount) } }
                entry.shares = zip(people, values).map { p, v in Share(id: p.id, name: p.name.trimmingCharacters(in: .whitespacesAndNewlines), cents: v, repayments: p.repayments) }
                guard !entry.shares.contains(where: { $0.repayments.contains { $0.date < Calendar.app.startOfDay(for: date) } }) else { throw LedgerError.invalid(tr("付款日期不能晚于还款。", "Payment date cannot be after repayment.", "Tarikh bayaran tidak boleh selepas bayaran balik.")) }
            } else { entry.shares = [] }
            }
            entry = try entry.replacingItems(savedItems, allowedCategories: model.ledger.categoryNames)
            if let original, original.refunded > 0 {
                guard entry.shares.map(\.id) == original.shares.map(\.id), zip(entry.shares, original.shares).allSatisfy({ pair in pair.0.cents == pair.1.cents && pair.0.name == pair.1.name }) else { throw reviewError("已有退款，请先撤销退款再修改分账。", "Undo refunds before changing splits.", "Batalkan bayaran balik sebelum mengubah pembahagian.") }
                entry.shares = original.shares
            }
            if draftSeed != nil && splitting {
                let names = entry.shares.map { friendKey($0.name) }
                guard !names.contains(""), Set(names).count == names.count else {
                    throw reviewError("请填写每个人的姓名，且姓名不能重复。", "Enter a distinct name for each person.", "Isi nama berbeza bagi setiap orang.")
                }
            }
            if reimbursementEnabled {
                entry.reimbursement = ReimbursementClaim(recipient: reimbursementRecipient.trimmingCharacters(in: .whitespacesAndNewlines),
                    cents: try toCents(reimbursementAmount),
                    receipts: entry.reimbursement?.receipts ?? [])
            } else {
                guard entry.reimbursement?.receipts.isEmpty ?? true else {
                    throw reviewError("请先撤销到账记录，再取消报销。", "Undo receipts before removing reimbursement.", "Batalkan penerimaan sebelum membuang tuntutan.")
                }
                entry.reimbursement = nil
            }
            try entry.validateReimbursement()
            try await LedgerRefreshWorker.shared.saveExpense(entry, replacing: original, rememberCategory: rememberCategory && worthRemembering, notice: pendingNotice, screenshotAcknowledged: screenshotAcknowledged, reviewDuplicates: reviewDuplicates)
            // The durable write succeeded. Dismiss before refreshing projections so
            // a busy startup refresh cannot leave a saved form waiting on screen.
            finishDraft()
            dismiss(); onSaved?()
            await model.refresh(postRecurring: false)
            model.highlightSavedExpense(entry.id)
            if original == nil {
                let hidden: Bool = SavedWords.hidden
                model.showSaved(message: SavedWords.payment(entry, hidden: hidden), detail: SavedWords.afterPayment(entry, ledger: model.ledger, hidden: hidden), moment: .saved(cents: entry.cents), firstEntry: true,
                                split: FriendTools.worthSplitting(entry, in: model.ledger) ? entry : nil, edit: entry)
            } else { model.showSaved(detail: entry.displayName, moment: .saved(cents: entry.cents)) }
        } catch { self.error = error.localizedDescription; Feedback.play(.refused) }
    }
}

/// One-tap starts from payments the person often makes around this time or near here.
private struct UsualPaymentChips: View {
    @EnvironmentObject private var model: LedgerModel
    let payments: [UsualPayment]
    let pick: (UsualPayment) -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(tr("这个时候常付的", "Usual around now", "Biasa sekitar masa ini"), systemImage: "sparkles").labelStyle(.tight)
                .font(.caption.weight(.medium))
                .foregroundStyle(IslandTheme.quiet)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(payments) { payment in
                        Button { pick(payment) } label: { chip(payment) }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("transaction.usual")
                    }
                }
            }
            .scrollClipDisabled()
        }
        .padding(.vertical, 4)
    }
    private func chip(_ payment: UsualPayment) -> some View {
        HStack(spacing: 8) {
            Image(systemName: model.ledger.categorySymbol(payment.category))
                .font(.footnote.weight(.semibold))
                .foregroundStyle(model.ledger.categoryTint(payment.category))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(payment.merchant).font(.subheadline.weight(.semibold)).foregroundStyle(.primary).lineLimit(1)
                Text(money(payment.cents) + " · " + reason(payment)).font(.caption).foregroundStyle(IslandTheme.quiet).lineLimit(1)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityHint(tr("填入金额和商户", "Fills in the amount and merchant", "Isi amaun dan peniaga"))
    }
    private func reason(_ payment: UsualPayment) -> String {
        if payment.nearby { return tr("在附近", "Nearby", "Berdekatan") }
        let time: String = timeText(payment.minute)
        return tr("通常 \(time)", LocalizedPhrase("Usually \(time)"), "Biasanya \(time)")
    }
    private func timeText(_ minute: Int) -> String {
        let date: Date = Calendar.app.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: Date()) ?? Date()
        return date.appFormatted(date: .omitted, time: .shortened)
    }
}
