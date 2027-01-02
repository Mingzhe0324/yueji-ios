import SwiftUI
import UniformTypeIdentifiers
import MapKit
import UserNotifications
import UIKit
import Vision
import VisionKit
#if canImport(FoundationModels)
import FoundationModels
#endif
import CoreImage
import PhotosUI
import CryptoKit

// Presentation belongs to the containing screen, never a lazy List/Form section.
// Capture the transaction once so refreshes cannot replace an unsaved draft.
enum TransactionEditorRoute: Identifiable {
    case expense(Expense)
    case items(Expense, selectedID: String?)
    var id: String {
        switch self {
        case .expense(let entry): return "expense-" + entry.id
        case .items(let entry, _): return "items-" + entry.id
        }
    }
}

struct SavedTransactionItemsSection: View {
    @Environment(\.locale) private var uiLocale
    let entry: Expense
    var presentationAllowed = true
    let onEdit: (String?) -> Void
    var body: some View {
        let _ = uiLocale.identifier
        if !entry.isLoan {
        Section(tr("物品", "Items", "Item")) {
            if !(entry.items ?? []).isEmpty {
                ExpenseItemsBreakdown(entry: entry, onSelect: { onEdit($0) })
                    .disabled(!presentationAllowed)
            }
            Button {
                guard presentationAllowed else { return }
                onEdit(nil)
            } label: {
                IslandRowLabel(title: (entry.items ?? []).isEmpty ? tr("添加物品", "Add items", "Tambah item") : tr("编辑物品", "Edit items", "Edit item"),
                               symbol: "list.bullet.rectangle.fill", color: IslandPalette.sky).rowInk()
            }.buttonStyle(.borderless).disabled(!presentationAllowed)
                .accessibilityIdentifier("transaction.items.edit")
        }
        }
    }
}

/// A focused editor updates itemization and explicit ownership without discarding history.
struct ExpenseItemsEditor: View {
    @Environment(\.locale) private var uiLocale
    @EnvironmentObject private var model: LedgerModel
    let original: Expense
    var selectedID: String? = nil
    let onClose: () -> Void
    @FocusState private var focusedField: ExpenseInputField?
    @State private var items: [ExpenseItemDraft] = []
    @State private var initialized = false
    @State private var saving = false
    @State private var error: String?
    @State private var initialItems: [ExpenseItemDraft] = []
    @State private var chargesEnabled = false
    @State private var chargeSubtotal = ""
    @State private var sstPercent = ""
    @State private var servicePercent = ""
    @State private var chargeRounding = ""
    @State private var paymentMinor = 0
    @State private var initialChargeInputs: [String] = []
    @State private var confirmingDiscard = false
    private var currency: String { original.foreign?.currency ?? "MYR" }
    private var chargeInputs: [String] { [String(chargesEnabled), chargeSubtotal, sstPercent, servicePercent, chargeRounding, String(paymentMinor)] }
    private var hasChanges: Bool { initialized && (items != initialItems || chargeInputs != initialChargeInputs) }
    private var chargesDraft: ExpenseCharges? {
        guard chargesEnabled else { return nil }
        return try? ExpenseCharges.draft(currency: currency, subtotal: chargeSubtotal, sst: sstPercent, service: servicePercent, rounding: chargeRounding)
    }
    private var draftForeign: ForeignAmount? {
        guard var fx = original.foreign else { return nil }
        fx.minor = paymentMinor
        return fx
    }
    private var paymentCents: Int { (try? draftForeign?.myrCents()) ?? paymentMinor }
    private var itemBase: Int {
        if chargesEnabled { return chargesDraft.flatMap { try? $0.myrSubtotal(foreign: draftForeign) } ?? 0 }
        return paymentCents
    }
    private func requestClose() {
        guard !saving else { return }
        focusedField = nil
        if hasChanges { confirmingDiscard = true } else { onClose() }
    }
    var body: some View {
        let _ = uiLocale.identifier
        NavigationStack {
            ScrollViewReader { proxy in
            Form {
                Section {
                    Text(original.displayName).font(.headline)
                    LabeledContent(tr("交易总额", "Transaction total", "Jumlah transaksi")) {
                        Text(Currency.shown(paymentMinor, currency)).monospacedDigit()
                    }
                }
                ExpenseChargeFields(enabled: $chargesEnabled, subtotal: $chargeSubtotal, sst: $sstPercent, service: $servicePercent, rounding: $chargeRounding,
                    currency: currency, actualMinor: paymentMinor, applyTotal: { paymentMinor = $0; focusedField = nil }, sharedFocus: $focusedField)
                    .disabled(original.chargeEditsLocked || model.ledger.hasActiveSettlement(expenseID: original.id))
                ExpenseItemsFields(items: $items, totalCents: itemBase, defaultCategory: original.category, savedTransaction: true, sharedFocus: $focusedField, friendNames: original.shares.map(\.name), payer: original.paidByFriend, charges: chargesDraft, foreign: draftForeign)
                if model.ledger.hasActiveSettlement(expenseID: original.id) {
                    Section {
                        Text(tr("修改物品前，请先撤销关联结算。原消费和历史记录会保留。", "Undo linked settlements before changing items. The original expense and history are preserved.", "Batalkan penyelesaian dipautkan sebelum mengubah item. Belanja asal dan sejarah dikekalkan."))
                            .font(.footnote).foregroundStyle(IslandTheme.quiet)
                    }
                }
            }.yuejiListSurface()
                .navigationTitle(tr("编辑物品", "Edit items", "Edit item"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(tr("取消", "Cancel", "Batal"), systemImage: "xmark") { requestClose() }.disabled(saving)
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button { save() } label: { EditorSaveLabel(saving: saving) }
                            .yuejiPrimaryButton().disabled(saving || !initialized)
                    }
                }
                .disabled(saving)
                .onAppear {
                    guard !initialized else { return }
                    items = (original.items ?? []).map(ExpenseItemDraft.init)
                    initialItems = items
                    paymentMinor = original.foreign?.minor ?? original.cents
                    if let charges = original.charges {
                        chargesEnabled = true
                        chargeSubtotal = Currency.input(charges.subtotal, currency)
                        sstPercent = ExpenseCharges.percentText(charges.sstBasisPoints)
                        servicePercent = ExpenseCharges.percentText(charges.serviceBasisPoints)
                        chargeRounding = Currency.input(charges.roundingMinor ?? 0, charges.currency)
                    }
                    initialChargeInputs = chargeInputs
                    initialized = true
                }
                .onChange(of: initialized) { _, ready in
                    if ready, let selectedID { proxy.scrollTo(selectedID, anchor: .center) }
                }
                .toolbar {
                    ToolbarItemGroup(placement: .keyboard) {
                        Spacer()
                        Button(tr("完成", "Done", "Selesai")) {
                            focusedField = nil
                        }
                    }
                }
                .alert(tr("无法保存", "Unable to save", "Tidak dapat menyimpan"), isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                    Button("OK") { error = nil }
                } message: { Text(error ?? "") }
            }
        }.yuejiSheetSurface().ledgerFeedback(modal: true)
            .editorDismissal(hasChanges: hasChanges, saving: saving, confirming: $confirmingDiscard, discard: onClose)
    }
    private func save() {
        guard initialized, !saving else { return }
        #if DEBUG
        print("Item editor save requested")
        #endif
        focusedField = nil
        error = nil
        do {
            let charges = chargesEnabled ? try ExpenseCharges.draft(currency: currency, subtotal: chargeSubtotal, sst: sstPercent, service: servicePercent, rounding: chargeRounding) : nil
            let entry = try original.replacingItemCharges(charges, paymentMinor: paymentMinor, items: try items.map { try $0.savedItem() }, allowedCategories: model.ledger.categoryNames)
            saving = true
            Task { @MainActor in
                do {
                    try await LedgerRefreshWorker.shared.saveExpense(entry, replacing: original, rememberCategory: false)
                    #if DEBUG
                    print("Item editor write committed; closing presentation")
                    #endif
                    // End the parent's presentation before publishing a new ledger.
                    // Keep Save disabled after a committed write until the sheet leaves.
                    onClose()
                    await model.refresh(postRecurring: false)
                    model.showSaved(message: tr("物品已保存", "Items saved", "Item disimpan"))
                } catch { saving = false; self.error = error.localizedDescription; Feedback.play(.refused) }
            }
        } catch { self.error = error.localizedDescription; Feedback.play(.refused) }
    }
}

struct ExpenseItemDraft: Codable, Identifiable, Equatable {
    let id: String
    var name = ""
    var amount = ""
    var category: String
    var quantity = 1
    var ownership: ItemOwnership? = nil
    init(id: String = UUID().uuidString, name: String = "", amount: String = "", category: String, quantity: Int = 1, ownership: ItemOwnership? = nil) {
        self.id = id; self.name = name; self.amount = amount; self.category = category
        self.quantity = quantity; self.ownership = ownership
    }
    init(_ item: ExpenseItem) {
        self.init(id: item.id, name: item.name, amount: Currency.input(item.unitCents, "MYR"), category: item.category, quantity: item.count, ownership: item.ownership)
    }
    func savedItem() throws -> ExpenseItem {
        let unit = try toCents(amount)
        guard (1...999).contains(quantity), unit <= 10_000_000_000 / quantity else {
            throw reviewError("数量须为 1–999，物品小计不能超过金额上限。", "Quantity must be 1–999 and the line total must stay within the amount limit.", "Kuantiti mesti 1–999 dan jumlah baris tidak boleh melebihi had amaun.")
        }
        return ExpenseItem(id: id, name: name.trimmingCharacters(in: .whitespacesAndNewlines), cents: unit * quantity, category: category, quantity: quantity == 1 ? nil : quantity, ownership: ownership)
    }
    // Navigation destinations and text fields can retain a binding after a row
    // disappears. Resolve its ID on every access instead of retaining an index.
    func binding(in drafts: Binding<[ExpenseItemDraft]>) -> Binding<ExpenseItemDraft> {
        Binding(get: {
            drafts.wrappedValue.first { $0.id == id } ?? self
        }, set: { updated in
            var current = drafts.wrappedValue
            guard updated.id == id, let index = current.firstIndex(where: { $0.id == id }) else { return }
            current[index] = updated
            drafts.wrappedValue = current
        })
    }
}

/// A binding to a row found by its identity on every access. A text field can finish editing after its row was
/// removed; an index kept from before would then point past the end of the list and stop the app.
func rowBinding<Row: Identifiable>(_ row: Row, in rows: Binding<[Row]>) -> Binding<Row> {
    Binding(get: {
        rows.wrappedValue.first { $0.id == row.id } ?? row
    }, set: { updated in
        var current: [Row] = rows.wrappedValue
        guard let index = current.firstIndex(where: { $0.id == row.id }) else { return }
        current[index] = updated
        rows.wrappedValue = current
    })
}

enum ExpenseInputField: Hashable {
    case amount, merchant, entryDescription, rate, reimbursementRecipient, reimbursementAmount, chargeSubtotal, sstPercent, servicePercent, chargeRounding
    case itemName(String), itemAmount(String)
}

struct ExpenseItemsFields: View {
    @State private var manualCategories = Set<String>()
    var aiDisabled = false
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @Environment(\.locale) private var uiLocale
    @EnvironmentObject private var model: LedgerModel
    @FocusState private var localFocus: ExpenseInputField?
    @Binding var items: [ExpenseItemDraft]
    let totalCents: Int
    let defaultCategory: String
    let savedTransaction: Bool
    var sharedFocus: FocusState<ExpenseInputField?>.Binding? = nil
    var friendNames: [String] = []
    var payer: String? = nil
    var charges: ExpenseCharges? = nil
    var foreign: ForeignAmount? = nil
    private var focus: FocusState<ExpenseInputField?>.Binding { sharedFocus ?? $localFocus }
    private var itemTotal: Int { items.reduce(0) { $0 + ((try? $1.savedItem().cents) ?? 0) } }
    var body: some View {
        let _ = uiLocale.identifier
        ForEach(items) { draft in
            let item = draft.binding(in: $items)
            let ordinal = (items.firstIndex(where: { $0.id == draft.id }) ?? 0) + 1
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    TextField(tr("物品名称", "Item name", "Nama item"), text: item.name)
                        .font(.headline)
                        .accessibilityIdentifier("transaction.item.name")
                        .accessibilityLabel(tr("物品名称", "Item name", "Nama item") + " \(ordinal)")
                        .focused(focus, equals: .itemName(draft.id)).submitLabel(.next)
                        .onSubmit { focus.wrappedValue = .itemAmount(draft.id) }
                    LabeledContent(tr("单价（MYR）", "Unit price (MYR)", "Harga seunit (MYR)")) {
                        TextField("0.00", text: item.amount).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                            .accessibilityIdentifier("transaction.item.amount")
                            .focused(focus, equals: .itemAmount(draft.id))
                    }
                    Stepper(value: item.quantity, in: 1...999) {
                        LabeledContent(tr("数量", "Quantity", "Kuantiti"), value: "\(draft.quantity)")
                            .monospacedDigit()
                            .contentTransition(.numericText())
                            .animation(reduceMotion ? nil : YueJiMotion.standard, value: draft.quantity)
                    }.accessibilityIdentifier("transaction.item.quantity")
                    LabeledContent(tr("小计", "Line total", "Jumlah baris"), value: money((try? draft.savedItem().cents) ?? 0))
                        .font(.subheadline.weight(.semibold)).monospacedDigit()
                        .contentTransition(.numericText())
                        .animation(reduceMotion ? nil : YueJiMotion.standard, value: draft.quantity)
                }.padding(.vertical, 6).id(draft.id)
                // Native navigation controls must each own a Form row.
                // Two links inside one VStack can both activate on one tap.
                AIClassificationRow(text: draft.name, categories: model.ledger.categoryNames, category: item.category, manuallySelected: aiDisabled || manualCategories.contains(draft.id))
                Picker(tr("分类", "Category", "Kategori"), selection: Binding(get: { item.wrappedValue.category }, set: {
                    manualCategories.insert(draft.id); item.wrappedValue.category = $0
                })) {
                    ForEach(model.ledger.categoryNames, id: \.self) { model.ledger.categoryChoice($0).tag($0) }
                }.pickerStyle(.navigationLink)
                    .accessibilityIdentifier("transaction.item.category")
                NavigationLink {
                    ItemOwnershipPicker(ownership: item.ownership, friendNames: friendNames + items.flatMap { $0.ownership?.friends ?? [] }, payer: payer, lineCents: try? draft.savedItem().cents)
                } label: {
                    LabeledContent(tr("属于谁", "Belongs to", "Milik siapa"), value: draft.ownership?.label ?? tr("沿用整笔分账", "Use transaction split", "Ikut pembahagian transaksi"))
                }.accessibilityIdentifier("transaction.item.ownership")
                Button(role: .destructive) {
                    let id = draft.id
                    let animate = focus.wrappedValue == nil
                    if focus.wrappedValue == .itemName(id) || focus.wrappedValue == .itemAmount(id) { focus.wrappedValue = nil }
                    updateRows(animate: animate) { items.removeAll { $0.id == id } }
                    FeedbackHaptics.selection()
                } label: {
                    Label(tr("删除物品", "Remove item", "Buang item"), systemImage: "minus.circle")
                }.buttonStyle(.borderless)
                    .accessibilityIdentifier("transaction.item.remove")
                    .accessibilityValue("\(ordinal)")
                    .accessibilityLabel(tr("删除物品：", "Remove item: ", "Buang item: ") + item.wrappedValue.name)
            } header: {
                Text(tr("物品", "Item", "Item") + " \((items.firstIndex(where: { $0.id == draft.id }) ?? 0) + 1)").foregroundStyle(IslandTheme.quiet)
            }
        }
        Section {
            Button {
                let draft = ExpenseItemDraft(category: defaultCategory)
                updateRows(animate: focus.wrappedValue == nil) { items.append(draft) }
                FeedbackHaptics.selection()
            } label: { Label(tr("添加物品", "Add item", "Tambah item"), systemImage: "plus.circle") }
                .buttonStyle(.borderless)
                .accessibilityIdentifier("transaction.item.add")
                .accessibilityValue(tr("共 \(items.count) 件物品", LocalizedPhrase("\(items.count) items"), "\(items.count) item"))
                .disabled(items.count >= 100)
            if !items.isEmpty {
                LabeledContent(charges == nil ? tr("物品合计 / 交易总额", "Item total / transaction total", "Jumlah item / jumlah transaksi") : tr("物品合计 / 税前小计", "Item total / subtotal", "Jumlah item / subtotal"), value: money(itemTotal) + " / " + money(totalCents))
                    .foregroundStyle(itemTotal == totalCents ? IslandTheme.quiet : IslandPalette.pumpkin)
                if itemTotal != totalCents {
                    LabeledContent(itemTotal < totalCents
                        ? tr("尚需分配", "Left to allocate", "Baki untuk diagihkan")
                        : (charges == nil ? tr("超过交易总额", "Over transaction total", "Melebihi jumlah transaksi") : tr("超过税前小计", "Over subtotal", "Melebihi subtotal")),
                        value: money(abs(totalCents - itemTotal)))
                        .font(.subheadline).foregroundStyle(IslandPalette.pumpkin)
                    Text(charges == nil ? tr("保存前，物品合计须等于交易总额。", "Item amounts must equal the transaction total before saving.", "Jumlah item mesti sama dengan jumlah transaksi sebelum disimpan.") : tr("物品合计须等于税前小计；税费按物品金额比例分摊。", "Items must equal the subtotal; charges are allocated proportionally.", "Jumlah item mesti sama dengan subtotal; caj diagihkan secara berkadar."))
                        .font(.footnote).foregroundStyle(IslandPalette.pumpkin)
                }
                if items.contains(where: { $0.ownership != nil }) {
                    if items.contains(where: { $0.ownership == nil }) {
                        Text(tr("请为每件物品选择归属，才可按物品分账。", "Choose ownership for every item to split by item.", "Pilih pemilik setiap item untuk membahagi mengikut item."))
                            .font(.footnote).foregroundStyle(IslandPalette.pumpkin)
                    } else {
                        ItemSplitSummary(items: items, charges: charges, foreign: foreign)
                    }
                }
            } else if savedTransaction {
                Text(tr("交易已保存，可稍后补充物品。取消编辑不会删除交易。", "This transaction is saved. Add items later; cancelling edits keeps the transaction.", "Transaksi ini telah disimpan. Tambah item kemudian; membatalkan edit mengekalkan transaksi."))
                    .font(.footnote).foregroundStyle(IslandTheme.quiet)
            }
        } header: {
            Text(items.isEmpty ? tr("物品 · 选填", "Items · optional", "Item · pilihan") : tr("物品汇总", "Item summary", "Ringkasan item")).foregroundStyle(IslandTheme.quiet)
        }
    }
    private func updateRows(animate: Bool, _ update: () -> Void) {
        // One native Form layout transition, only when the keyboard is idle.
        // Do not overlap section removal with a focused field's resignation,
        // and leave category/ownership navigation to its own native transition.
        let animated = animate && !reduceMotion
        var transaction = Transaction(animation: animated ? YueJiMotion.rows : nil)
        transaction.disablesAnimations = !animated
        withTransaction(transaction, update)
    }
}

struct ItemOwnershipPicker: View {
    @Environment(\.locale) private var uiLocale
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @Namespace private var selectionMotion
    @EnvironmentObject private var model: LedgerModel
    @Environment(\.dismiss) private var dismiss
    @Binding var ownership: ItemOwnership?
    var friendNames: [String]
    var payer: String?
    var lineCents: Int? = nil
    @State private var addingFriend = false
    @State private var newName = ""
    private var selectionCount: Int { ownership.map { ($0.includesMe ? 1 : 0) + $0.friends.count } ?? 1 }
    private var choices: [String] {
        let names = payer.map { [$0] } ?? (friendNames + model.friends.map(\.name) + (ownership?.friends ?? []))
        var seen = Set<String>()
        return names.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !friendKey($0).isEmpty && seen.insert(friendKey($0)).inserted }.sorted()
    }
    var body: some View {
        let _ = uiLocale.identifier
        List {
            Section {
                choice(tr("我", "Me", "Saya"), selected: ownership?.includesMe == true) {
                    var next = ownership ?? ItemOwnership(includesMe: false, friends: [])
                    next.includesMe.toggle(); ownership = next
                }
                ForEach(choices, id: \.self) { name in
                    choice(name, selected: ownership?.friends.contains(where: { friendKey($0) == friendKey(name) }) == true) {
                        var next = ownership ?? ItemOwnership(includesMe: false, friends: [])
                        if next.friends.contains(where: { friendKey($0) == friendKey(name) }) {
                            next.friends.removeAll { friendKey($0) == friendKey(name) }
                        } else { next.friends.append(name) }
                        ownership = next
                    }
                }
                if payer == nil {
                    Button { newName = ""; addingFriend = true } label: {
                        Label(tr("添加一个人", "Add person", "Tambah orang"), systemImage: "person.badge.plus")
                    }
                }
            } footer: {
                Text(payer == nil
                     ? tr("可选一人或多人；多人按这件物品的小计均分。", "Choose one or more people. Multiple owners split this line total equally.", "Pilih seorang atau lebih. Jumlah baris dibahagi sama rata antara pemilik.")
                     : tr("别人付款的账目可分给自己和付款人。", "Split this purchase between you and the person who paid.", "Bahagikan belanja ini antara anda dan pembayar.")).foregroundStyle(IslandTheme.quiet)
            }
            Section {
                choice(tr("沿用整笔分账", "Use transaction split", "Ikut pembahagian transaksi"), selected: ownership == nil) { ownership = nil }
            } footer: {
                Text(tr("旧账目保留原分账。要按物品分账，请为每件物品选择归属。", "Existing entries keep their original split. Assign every item to switch to item-based splitting.", "Rekod lama mengekalkan pembahagian asal. Tetapkan pemilik setiap item untuk membahagi mengikut item.")).foregroundStyle(IslandTheme.quiet)
            }
            if let ownership, let lineCents, (try? ownership.validate()) != nil {
                let amounts = ownership.friendAmounts(cents: lineCents)
                Section(tr("物品小计分配 · 不含税费", "Item subtotal split · before charges", "Bahagian subtotal item · sebelum caj")) {
                    if ownership.includesMe {
                        LabeledContent(tr("我", "Me", "Saya")) { AnimatedMoney(cents: lineCents - amounts.reduce(0, +)) }
                    }
                    ForEach(ownership.friends.indices, id: \.self) { index in
                        LabeledContent(ownership.friends[index]) { AnimatedMoney(cents: amounts[index]) }
                    }
                }
            }
        }.yuejiListSurface()
            .navigationTitle(tr("属于谁", "Belongs to", "Milik siapa")).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(tr("完成", "Done", "Selesai"), systemImage: "checkmark") { dismiss() } } }
            .alert(tr("添加一个人", "Add person", "Tambah orang"), isPresented: $addingFriend) {
                TextField(tr("对方姓名", "Their name", "Nama mereka"), text: $newName)
                Button(tr("取消", "Cancel", "Batal"), role: .cancel) {}
                Button(tr("添加", "Add", "Tambah")) {
                    var next = ownership ?? ItemOwnership(includesMe: false, friends: [])
                    next.friends.append(newName.trimmingCharacters(in: .whitespacesAndNewlines)); ownership = next
                }.disabled(friendKey(newName).isEmpty || newName.count > 200 || choices.contains { friendKey($0) == friendKey(newName) })
            }
    }
    private func choice(_ name: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button {
            withAnimation(reduceMotion ? nil : YueJiMotion.rows, action)
            FeedbackHaptics.selection()
        } label: {
            HStack {
                Text(name).foregroundStyle(Color.primary)
                Spacer()
                Image(systemName: "checkmark").foregroundStyle(IslandTheme.accent).opacity(selected ? 1 : 0)
            }.padding(.horizontal, 10).frame(minHeight: 44).contentShape(Rectangle())
                .background {
                    if selected {
                        if selectionCount == 1 && !reduceMotion {
                            RoundedRectangle(cornerRadius: 12).fill(IslandTheme.accent.opacity(0.12))
                                .matchedGeometryEffect(id: "selected-owner", in: selectionMotion)
                        } else {
                            RoundedRectangle(cornerRadius: 12).fill(IslandTheme.accent.opacity(0.12))
                        }
                    }
                }
        }.buttonStyle(.borderless).accessibilityLabel(name)
            .accessibilityValue(selected ? tr("已选择", "Selected", "Dipilih") : tr("未选择", "Not selected", "Tidak dipilih"))
    }
}

struct ItemSplitSummary: View {
    @Environment(\.locale) private var uiLocale
    let items: [ExpenseItemDraft]
    var charges: ExpenseCharges? = nil
    var foreign: ForeignAmount? = nil
    var body: some View {
        let _ = uiLocale.identifier
        if let entry = try? preview() {
            let saved = entry.items ?? []
            let totals = entry.itemFriendTotals
            let names = saved.flatMap { $0.ownership?.friends ?? [] }.reduce(into: [String: String]()) { $0[friendKey($1)] = $1 }
            VStack(alignment: .leading, spacing: 8) {
                Text(tr("按物品分账", "Split by item", "Bahagi mengikut item")).font(.subheadline.weight(.semibold))
                LabeledContent(tr("我", "Me", "Saya")) { AnimatedMoney(cents: entry.personal) }
                ForEach(totals.keys.sorted(), id: \.self) { key in
                    LabeledContent(names[key] ?? key) { AnimatedMoney(cents: totals[key] ?? 0) }
                }
                Text(charges == nil ? tr("均分精确到分，尾差会自动分配。", "Equal splits keep every cent, with rounding handled automatically.", "Pembahagian mengekalkan setiap sen dengan pembundaran automatik.") : tr("份额包含按物品金额分摊的税费，尾差自动分配。", "Shares include proportional charges, with rounding handled automatically.", "Bahagian termasuk caj berkadar dengan pembundaran automatik."))
                    .font(.caption).foregroundStyle(IslandTheme.quiet)
            }.font(.subheadline).monospacedDigit().padding(.vertical, 4)
        } else {
            Text(tr("请填写有效单价，并为每件物品选择至少一位归属人。", "Enter a valid unit price and choose at least one owner per item.", "Isi harga seunit yang sah dan pilih sekurang-kurangnya seorang pemilik setiap item."))
                .font(.footnote).foregroundStyle(IslandPalette.pumpkin)
        }
    }
    private func preview() throws -> Expense {
        let saved = try items.map { draft -> ExpenseItem in
            let item = try draft.savedItem()
            guard let ownership = item.ownership else { throw LedgerError.invalid(tr("请选择物品归属。", "Choose who each item belongs to.", "Pilih pemilik setiap item.")) }
            try ownership.validate()
            return item
        }
        var entry = Expense(merchant: "", cents: saved.reduce(0) { $0 + $1.cents }, items: saved, charges: charges)
        if let charges {
            let calculation = try charges.breakdown()
            if charges.currency == "MYR" {
                entry.cents = calculation.total
            } else {
                guard var fx = foreign else { throw LedgerError.invalid("汇率必须大于零。") }
                fx.minor = calculation.total
                entry.foreign = fx
                entry.cents = try fx.myrCents()
            }
        }
        try entry.validateCharges()
        entry = try entry.applyingItemOwnership()
        try entry.validateItems()
        return entry
    }
}

struct ExpenseItemsBreakdown: View {
    @Environment(\.locale) private var uiLocale
    let entry: Expense
    var onSelect: ((String) -> Void)? = nil
    var body: some View {
        let _ = uiLocale.identifier
        let personalAmounts = entry.personalItemAmounts
        let chargedAmounts = Dictionary(entry.chargedItems.map { ($0.id, $0.cents) }, uniquingKeysWith: { first, _ in first })
        ForEach(entry.items ?? []) { item in
            if let onSelect {
                Button { onSelect(item.id) } label: {
                    itemRow(item, personalAmounts: personalAmounts, chargedAmounts: chargedAmounts)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }.buttonStyle(.borderless).foregroundStyle(.primary)
                    .accessibilityIdentifier("transaction.item.open." + item.id)
            } else {
                itemRow(item, personalAmounts: personalAmounts, chargedAmounts: chargedAmounts)
            }
        }
    }
    private func itemRow(_ item: ExpenseItem, personalAmounts: [String: Int], chargedAmounts: [String: Int]) -> some View {
            VStack(alignment: .leading, spacing: 6) {
                LabeledContent {
                    TransactionAmount(cents: item.cents, direction: .outgoing).monospacedDigit()
                } label: {
                    Text(item.name).fontWeight(.medium).foregroundStyle(Color.primary).fixedSize(horizontal: false, vertical: true)
                }
                HStack(alignment: .firstTextBaseline) {
                    Text("\(item.count) × \(money(item.unitCents))").monospacedDigit()
                    Spacer(minLength: 8)
                    Text(categoryLabel(item.category))
                }.font(.caption).foregroundStyle(IslandTheme.quiet)
                if entry.charges != nil, let charged = chargedAmounts[item.id] {
                    LabeledContent(tr("税费分摊", "Allocated charges", "Caj diagihkan"), value: money(charged - item.cents))
                        .font(.caption).foregroundStyle(IslandTheme.quiet)
                }
                Label(item.ownership?.label ?? (entry.shares.isEmpty ? tr("我", "Me", "Saya") : tr("沿用整笔分账", "Uses transaction split", "Ikut pembahagian transaksi")), systemImage: "person")
                    .labelStyle(.tight).font(.caption).foregroundStyle(IslandTheme.quiet)
                if !entry.shares.isEmpty || entry.refunded > 0 {
                    LabeledContent(entry.reimbursement != nil ? tr("报销前我的净份额", "My net share before reimbursement", "Bahagian bersih sebelum tuntutan") : (entry.usesItemOwnership ? tr("我的净份额", "My net share", "Bahagian bersih saya") : tr("我的净份额（按比例）", "My net share (proportional)", "Bahagian bersih saya (berkadar)"))) {
                        TransactionAmount(cents: personalAmounts[item.id] ?? 0, direction: .outgoing)
                    }.font(.caption)
                }
            }.padding(.vertical, 6).accessibilityElement(children: .combine)
                .accessibilityIdentifier("transaction.item.detail")
    }
}

func normalizedExpenseTags(_ text: String) -> [String] {
    var seen = Set<String>()
    return text.components(separatedBy: CharacterSet(charactersIn: ",，\n")).compactMap { raw in
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, seen.insert(friendKey(value)).inserted else { return nil }
        return value
    }
}

struct ExpenseBookkeepingDetails: View {
    @Environment(\.locale) private var uiLocale
    let entry: Expense
    var body: some View {
        let _ = uiLocale.identifier
        Section(tr("分类", "Categories", "Kategori")) {
            LabeledContent(tr("分类", "Category", "Kategori"), value: entry.categorySummary)
        }
    }
}

/// What waits for an answer: the newest entry itself, so one tap opens its question, and the others behind one line.
struct PendingBookkeepingCard: View {
    @Environment(\.locale) private var uiLocale
    @EnvironmentObject var model: LedgerModel
    var body: some View {
        let _ = uiLocale.identifier
        let items: [BookkeepingReviewItem] = model.readIndex.reviewItems
        if let newest = items.last {
            Section {
                NavigationLink { BookkeepingReviewDestination(item: newest) } label: { BookkeepingReviewRow(item: newest) }
                    .accessibilityIdentifier("bookkeeping.next")
                    .id(newest.id)
                if items.count > 1 {
                    NavigationLink { TNGInboxView(pendingOnly: true) } label: {
                        Text(tr("查看全部 \(items.count) 笔", LocalizedPhrase("See all \(items.count)"), "Lihat semua \(items.count)"))
                    }.accessibilityIdentifier("bookkeeping.review")
                }
            } header: {
                DashboardSectionHeader(title: tr("待处理", "To review", "Untuk disemak"))
            }
        }
    }
}

struct BookkeepingReviewRow: View {
    let item: BookkeepingReviewItem
    /// Keeps room for the pill that puts the reminder away.
    var ignores = false
    static var ignore: String { tr("忽略", "Ignore", "Abaikan") }
    /// With its sign, as in the Ledger, so money in and money out are told apart before opening one.
    @ViewBuilder private var amount: some View {
        if let cents = item.cents {
            switch item.record {
            case .notice(let notice): TransactionAmount(cents: cents, direction: notice.accountDirection)
            case .expense(let entry): TransactionAmount(cents: entry.purchaseDisplayCents, direction: entry.purchaseDirection)
            }
        } else if case .notice(let notice) = item.record, let written = notice.writtenAmount {
            // Paid in another currency: the bank's own figure, never one that looks like ringgit.
            Text((notice.accountDirection == .outgoing ? "−" : notice.accountDirection == .incoming ? "+" : "") + written)
                .foregroundStyle(notice.accountDirection.amountColor).monospacedDigit()
        } else { Text("—").foregroundStyle(IslandTheme.quiet) }
    }
    var body: some View {
        RecordRow(symbol: item.reason.symbol, color: IslandPalette.pumpkin, title: item.title) {
            amount
        } details: {
            // The tile already shows the reason's symbol.
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(item.reason.title + " · " + recordDay(item.date)).font(.footnote).foregroundStyle(IslandTheme.quiet)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if ignores { RowPill(title: Self.ignore).rowActionSpot() }
            }
        }
        .accessibilityElement(children: .combine)
    }
}
