import SwiftUI
import Charts
import UniformTypeIdentifiers

import UIKit

/// Incoming amounts share the user's chosen light green in both appearances.
enum IncomeStyle {
    // Fixed light green (#4CD964), shared by incoming amounts in both appearances.
    static let tint = Color(red: 76.0 / 255, green: 217.0 / 255, blue: 100.0 / 255)
}

struct IncomeBudgetPrompt: Identifiable, Equatable {
    let id = UUID()
    let outcome: IncomeBudgetOutcome
    var title: String {
        if let added = outcome.automatic { return incomeAddedMessage(added, month: outcome.month) }
        return tr("已记录收入 " + money(outcome.cents) + "。", "Income of " + money(outcome.cents) + " recorded.", "Pendapatan " + money(outcome.cents) + " direkod.")
    }
    var message: String {
        let month = budgetMonthLabel(outcome.month)
        if outcome.automatic != nil, let percent = outcome.percent {
            return tr("收入 \(money(outcome.cents)) 的 \(percent)% 已自动加入 · ", LocalizedPhrase("\(percent)% of \(money(outcome.cents)) added automatically · "), "\(percent)% daripada \(money(outcome.cents)) ditambah secara automatik · ") + outcome.name
        }
        if let duplicate = outcome.duplicateName {
            return tr("可能与已加入预算的「" + duplicate + "」是同一笔钱，请先核对。", "It may be the same money as " + duplicate + ", already in a budget. Review it first.", "Ia mungkin wang yang sama dengan " + duplicate + " yang sudah dalam bajet. Semak dahulu.")
        }
        if monthKey(outcome.incomeDate) != outcome.month {
            // Older income still goes to the current month, and says so.
            return tr("加入" + month + "预算？（收入日期 " + dateLabel(outcome.incomeDate) + "）", "Add it to the " + month + " budget? It's dated " + dateLabel(outcome.incomeDate) + ".", "Tambah ke bajet " + month + "? Bertarikh " + dateLabel(outcome.incomeDate) + ".")
        }
        return tr("加入本月（" + month + "）预算？", "Add it to this month's budget (" + month + ")?", "Tambah ke bajet bulan ini (" + month + ")?")
    }
}

struct IncomeAllocationRequest: Identifiable, Equatable {
    let id = UUID()
    let source: String
    /// Changes the amount already in this month's budget; nil adds more.
    var month: String? = nil
    /// The modal screen that shows the sheet; nil for the main screens.
    var presenter: UUID? = nil
}

/// The compact, non-blocking prompt: Add all, Choose amount or Not now. Swiping it away or
/// letting it time out is "Not now"; the income's details still offer it later.
struct IncomeBudgetPromptCard: View {
    @EnvironmentObject private var model: LedgerModel
    @Environment(\.dynamicTypeSize) private var typeSize
    let prompt: IncomeBudgetPrompt
    let interaction: BannerInteraction
    private var working: Bool { model.isWorking("allocation-" + prompt.outcome.source) }
    /// Three answers need the whole width of the card; one or two stand under the words.
    private var asksAmount: Bool { prompt.outcome.automatic == nil && prompt.outcome.duplicateName == nil }
    private var title: String { prompt.title.unbrokenAmounts }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                if !typeSize.isAccessibilitySize {
                    AppIconPicture(size: 38)
                        .overlay(alignment: .bottomTrailing) {
                            Image(systemName: "plus").font(.system(size: 9, weight: .bold)).foregroundStyle(.white)
                                .frame(width: 18, height: 18).background(Circle().fill(IncomeStyle.tint))
                                .overlay(Circle().strokeBorder(IslandTheme.card, lineWidth: 2)).offset(x: 5, y: 5)
                        }
                        .padding(.trailing, 4).padding(.bottom, 4).accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.subheadline.weight(.semibold))
                    Text(prompt.message).font(.footnote).foregroundStyle(IslandTheme.quiet)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .combine)
                Button { if interaction.canActivate { interaction.dismiss?() } } label: {
                    Image(systemName: "xmark").font(.caption.weight(.semibold)).foregroundStyle(IslandTheme.quiet)
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }.buttonStyle(.plain).padding(.leading, -10).accessibilityLabel(tr("关闭提示", "Dismiss notice", "Tutup notis"))
            }
            actions.padding(.leading, typeSize.isAccessibilitySize || asksAmount ? 0 : 54).padding(.trailing, 8)
        }
        .padding(.leading, 12).padding(.trailing, 4).padding(.vertical, 8)
        .modifier(NotificationBannerSurface())
        .accessibilityElement(children: .contain)
        .accessibilityHint(tr("向左、向右或向上滑动可关闭提示。", "Swipe left, right, or up to dismiss.", "Leret ke kiri, kanan atau atas untuk menutup."))
        .accessibilityAction(.escape) { interaction.dismiss?() }
    }
    @ViewBuilder private var actions: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6)) : AnyLayout(HStackLayout(spacing: 8))
        layout {
            if prompt.outcome.automatic != nil {
                action(tr("修改", "Change", "Ubah"), prominent: true) { model.chooseIncomeAmount(prompt) }
            } else if prompt.outcome.duplicateName != nil {
                action(tr("核对", "Review", "Semak"), prominent: true) { model.chooseIncomeAmount(prompt) }
                action(tr("暂不", "Not now", "Bukan sekarang")) { interaction.dismiss?() }
            } else {
                action(tr("全部加入", "Add all", "Tambah semua"), prominent: true) { model.addAllIncome(prompt) }
                    .accessibilityIdentifier("income.prompt.addAll")
                action(tr("选择金额", "Choose amount", "Pilih amaun")) { model.chooseIncomeAmount(prompt) }
                    .accessibilityIdentifier("income.prompt.choose")
                action(tr("暂不", "Not now", "Nanti")) { interaction.dismiss?() }
                    .accessibilityIdentifier("income.prompt.notNow")
            }
        }
    }
    private func action(_ title: String, prominent: Bool = false, perform: @escaping () -> Void) -> some View {
        Button { if interaction.canActivate && !working { perform() } } label: {
            Text(title).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.75)
                .padding(.horizontal, 12).frame(minHeight: 34)
                .foregroundStyle(prominent ? Color.white : Color.primary)
                .background(Capsule().fill(prominent ? IncomeStyle.tint : IncomeStyle.tint.opacity(0.2)))
                .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(working)
        .accessibilityAction { if !interaction.exiting && !working { perform() } }
    }
}

private struct IncomeSummaryRow: View {
    let income: IncomeSource
    var body: some View {
        RecordRow(symbol: income.kind.symbol, color: IncomeStyle.tint, title: income.name) {
            TransactionAmount(cents: income.cents, direction: .incoming)
        } details: {
            Text(income.kind.label + " · " + sourceLabel(income.provider) + " · " + dateLabel(income.date))
                .font(.footnote).foregroundStyle(IslandTheme.quiet)
            if let fx = income.foreign {
                Text(Currency.shown(fx.minor, fx.currency) + " · 1 \(fx.currency) = \(fx.quote.text) MYR")
                    .font(.footnote).foregroundStyle(IslandTheme.quiet)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Add part of an income to a month's budget, or change the amount already there. Only that
/// month's budget changes: never the income, the spending or the number of records.
struct IncomeAllocationSheet: View {
    @Environment(\.locale) private var uiLocale
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject var model: LedgerModel
    let request: IncomeAllocationRequest
    @State private var month = monthKey(Date())
    @State private var amount = ""
    @State private var distinct = false
    @State private var initialized = false
    /// The month's amount when the sheet opened: a stale or repeated save is refused.
    @State private var seen = 0
    @State private var confirmingRemoval = false
    @State private var error: String?
    private var ledger: Ledger { model.ledger }
    private var income: IncomeSource? { ledger.incomeSource(request.source) }
    private var adjusting: Bool { request.month != nil }
    private var working: Bool { model.isWorking("allocation-" + request.source) }
    private var current: Int { ledger.allocations(for: request.source).first(where: { $0.month == month })?.cents ?? 0 }
    private var left: Int { ledger.unallocated(for: request.source) }
    /// The most the field accepts: more to add, or the month's new total.
    private var maximum: Int { adjusting ? current + left : left }
    private var entered: Int? { try? toCents(amount) }
    private var newTotal: Int? { entered.map { adjusting ? $0 : current + $0 } }
    private var duplicate: IncomeSource? {
        ledger.allocatedTotal(for: request.source) == 0 ? ledger.likelyDuplicateIncome(of: request.source) : nil
    }
    private var canSave: Bool {
        guard let entered, entered > 0, entered <= maximum, newTotal != current else { return false }
        return duplicate == nil || distinct
    }
    /// The current month by default, the income's own month and the next one.
    private var months: [String] {
        let now = Date()
        var keys = [monthKey(now), monthKey(shiftedMonth(now, by: 1))]
        if let income { keys.append(monthKey(income.date)) }
        if let fixed = request.month { keys.append(fixed) }
        return Array(Set(keys)).sorted()
    }
    var body: some View {
        let _ = uiLocale.identifier
        NavigationStack {
            Form {
                if let income {
                    Section {
                        IncomeSummaryRow(income: income)
                        LabeledContent(tr("尚未加入预算", "Not yet in a budget", "Belum dalam bajet"), value: money(left))
                    }
                    Section {
                        if adjusting {
                            LabeledContent(tr("预算月份", "Budget month", "Bulan bajet"), value: budgetMonthLabel(month))
                        } else {
                            Picker(tr("加入", "Add to", "Tambah ke"), selection: $month) {
                                ForEach(months, id: \.self) { key in
                                    Text(budgetMonthLabel(key) + (key == monthKey(Date()) ? tr("（本月）", " (this month)", " (bulan ini)") : "")).tag(key)
                                }
                            }.accessibilityIdentifier("income.allocation.month")
                        }
                        if monthKey(income.date) != month {
                            Label(tr("这笔收入日期为 " + dateLabel(income.date) + "，将计入" + budgetMonthLabel(month) + "的预算。",
                                     "This income is dated " + dateLabel(income.date) + ". It will count towards the " + budgetMonthLabel(month) + " budget.",
                                     "Pendapatan ini bertarikh " + dateLabel(income.date) + ". Ia dikira dalam bajet " + budgetMonthLabel(month) + "."),
                                  systemImage: "calendar.badge.exclamationmark").labelStyle(.tight)
                                .font(.footnote).foregroundStyle(IslandTheme.quiet)
                        }
                    } header: { DashboardSectionHeader(title: tr("目标预算", "Destination", "Destinasi")) }
                    Section {
                        HStack {
                            Text("RM").foregroundStyle(IslandTheme.quiet)
                            TextField("0.00", text: $amount).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                                .font(.title3.weight(.semibold)).monospacedDigit()
                                .accessibilityIdentifier("income.allocation.amount")
                        }
                        if maximum > 0 {
                            Button(tr("全部 ", "Use all ", "Guna semua ") + money(maximum)) { amount = Currency.input(maximum, "MYR") }
                        }
                        if let entered, entered > maximum {
                            Text(tr("最多 ", "No more than ", "Tidak melebihi ") + money(maximum) + tr("：这是这笔收入尚未加入预算的金额。", ": what this income has left to add.", ": baki pendapatan ini."))
                                .font(.footnote).foregroundStyle(IslandPalette.pumpkin)
                        }
                    } header: {
                        DashboardSectionHeader(title: adjusting ? tr("此月份的金额", "Amount for this month", "Amaun untuk bulan ini") : tr("加入金额", "Amount to add", "Amaun untuk ditambah"))
                    } footer: {
                        Text(tr("只改变这个月的预算；收入本身、消费和账目数量都不变。", "Only this month's budget changes. The income, your spending and your records stay the same.", "Hanya bajet bulan ini berubah. Pendapatan, belanja dan rekod anda kekal.")).foregroundStyle(IslandTheme.quiet)
                    }
                    budgetPreview
                    if let duplicate {
                        Section {
                            Label(tr("「" + duplicate.name + "」金额相同、日期相近，已经加入预算。若是同一笔钱，请勿重复加入。",
                                     duplicate.name + " has the same amount, a close date and is already in a budget. If it's the same money, don't add it twice.",
                                     duplicate.name + " mempunyai amaun sama, tarikh hampir dan sudah dalam bajet. Jika wang yang sama, jangan tambah dua kali."),
                                  systemImage: "exclamationmark.triangle.fill").foregroundStyle(IslandPalette.pumpkin)
                            Toggle(tr("已核对：这是另一笔收入", "Checked: this is separate income", "Disemak: ini pendapatan berasingan"), isOn: $distinct)
                        }
                    }
                    if adjusting && current > 0 {
                        Section {
                            Button(tr("从这个月的预算移除", "Remove from this month's budget", "Buang daripada bajet bulan ini"), role: .destructive) { confirmingRemoval = true }
                                .confirmationDialog(tr("从预算移除？", "Remove from the budget?", "Buang daripada bajet?"), isPresented: $confirmingRemoval, titleVisibility: .visible) {
                                    Button(tr("移除 ", "Remove ", "Buang ") + money(current), role: .destructive) { commit(total: 0) }
                                } message: {
                                    Text(budgetAdjustmentSummary([BudgetAdjustment(month: month, before: current, after: 0)]) + "\n"
                                         + tr("收入记录保留，之后可再加入。", "The income stays recorded and can be added again later.", "Pendapatan kekal direkod dan boleh ditambah semula kemudian."))
                                }
                        }
                    }
                } else {
                    Text(tr("这笔记录已删除，或尚未确认为收入。", "This record was deleted or isn't confirmed as income.", "Rekod ini dipadam atau belum disahkan sebagai pendapatan."))
                }
            }
            .yuejiListSurface().numberPadBar()
            .navigationTitle(adjusting ? tr("修改预算金额", "Change budget amount", "Ubah amaun bajet") : tr("加入预算", "Add to budget", "Tambah ke bajet"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(tr("取消", "Cancel", "Batal"), systemImage: "xmark") { dismiss() }.disabled(working)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button { save() } label: { EditorSaveLabel(saving: working) }.yuejiPrimaryButton()
                        .disabled(!canSave || working).accessibilityIdentifier("income.allocation.save")
                }
            }
            .disabled(working)
            .interactiveDismissDisabled(working)
            .onAppear {
                guard !initialized else { return }
                initialized = true
                if let fixed = request.month { month = fixed }
                seen = current
                let suggested = adjusting ? current : left
                if suggested > 0 { amount = Currency.input(suggested, "MYR") }
            }
            .onChange(of: month) { _, _ in
                seen = current
                if !adjusting, let entered, entered > maximum { amount = maximum > 0 ? Currency.input(maximum, "MYR") : "" }
            }
            .alert(tr("无法保存", "Unable to save", "Tidak dapat menyimpan"), isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("OK") {}
            } message: { Text(error ?? "") }
        }.yuejiSheetSurface()
    }
    /// Base budget + income allocations − eligible spending = remaining, before and after.
    @ViewBuilder private var budgetPreview: some View {
        if let total = newTotal, let date = budgetMonthDate(month) {
            let budget = ledger.monthlyBudget(month)
            let spent = ledger.dailyBudgetSpending(in: date)
            let after = MonthlyBudget(base: budget.base, income: budget.income - current + total)
            Section {
                LabeledContent(tr("基本预算", "Base budget", "Bajet asas"), value: money(budget.base))
                LabeledContent(tr("收入加入", "Income added", "Pendapatan ditambah")) {
                    Text(money(budget.income) + " → " + money(after.income)).foregroundStyle(IncomeStyle.tint).monospacedDigit()
                }
                LabeledContent(tr("计入预算的消费", "Eligible spending", "Belanja dikira"), value: money(spent))
                LabeledContent(after.remaining(spent: spent) >= 0 ? tr("剩余", "Remaining", "Baki") : tr("超出", "Over budget", "Melebihi")) {
                    Text(money(abs(after.remaining(spent: spent)))).fontWeight(.semibold).monospacedDigit()
                }
            } header: {
                DashboardSectionHeader(title: tr(budgetMonthLabel(month) + " 预算", budgetMonthLabel(month) + " budget", "Bajet " + budgetMonthLabel(month)))
            } footer: {
                Text(tr("基本预算 + 收入加入 − 计入预算的消费 = 剩余。旅行账本的消费另计。", "Base budget + income added − eligible spending = remaining. Travel book spending is kept apart.", "Bajet asas + pendapatan ditambah − belanja dikira = baki. Belanja buku perjalanan diasingkan.")).foregroundStyle(IslandTheme.quiet)
            }
        }
    }
    private func save() {
        guard canSave, let total = newTotal else { return }
        commit(total: total)
    }
    private func commit(total: Int) {
        let source = request.source, target = month, expected = seen, separate = distinct
        let change = total - expected
        model.perform(key: "allocation-" + source, action: { ledger in
            try ledger.setIncomeAllocation(source: source, month: target, cents: total, expected: expected, confirmedDistinct: separate)
        }, completion: { _ in
            let message = change > 0 ? incomeAddedMessage(change, month: target)
                : tr("已从" + budgetMonthLabel(target) + "预算减少 " + money(-change), money(-change) + " taken out of the " + budgetMonthLabel(target) + " budget", money(-change) + " dikeluarkan daripada bajet " + budgetMonthLabel(target))
            model.showSaved(message: message, moment: change > 0 ? .received : .saved(cents: change))
            dismiss()
        }, failure: { error = $0.localizedDescription })
    }
}

/// The income's budget: where it went, what is left, and changes or removal per month.
struct IncomeBudgetSection: View {
    @Environment(\.locale) private var uiLocale
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @EnvironmentObject var model: LedgerModel
    let source: String
    @Binding var request: IncomeAllocationRequest?
    @Binding var removing: BudgetAllocation?
    var body: some View {
        let _ = uiLocale.identifier
        if model.ledger.incomeSource(source) != nil {
            let allocations = model.ledger.allocations(for: source)
            let left = model.ledger.unallocated(for: source)
            Section {
                ForEach(allocations) { allocation in
                    let month: String = budgetMonthLabel(allocation.month)
                    RecordRow(symbol: "gauge.with.dots.needle.33percent", color: IncomeStyle.tint, title: tr(month + " 预算", month + " budget", "Bajet " + month)) {
                        Text("+" + money(allocation.cents)).foregroundStyle(IncomeStyle.tint)
                    } details: {
                        if allocation.automatic == true {
                            Text(tr("自动加入", "Added automatically", "Ditambah secara automatik")).font(.footnote).foregroundStyle(IslandTheme.quiet)
                        }
                    }
                    .accessibilityElement(children: .combine)
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button { removing = allocation } label: { Label(tr("移除", "Remove", "Buang"), systemImage: "minus.circle") }.tint(IslandPalette.coral)
                        Button { request = IncomeAllocationRequest(source: source, month: allocation.month) } label: {
                            Label(tr("修改", "Change", "Ubah"), systemImage: "slider.horizontal.3")
                        }.tint(IncomeStyle.tint)
                    }
                    .contextMenu {
                        Button(tr("修改金额", "Change amount", "Ubah amaun"), systemImage: "slider.horizontal.3") {
                            request = IncomeAllocationRequest(source: source, month: allocation.month)
                        }
                        Button(tr("从预算移除", "Remove from budget", "Buang daripada bajet"), systemImage: "minus.circle", role: .destructive) { removing = allocation }
                    }
                }
                LabeledContent(left > 0 ? tr("尚未加入预算", "Not yet in a budget", "Belum dalam bajet") : tr("已全部加入预算", "All added to budgets", "Semua dalam bajet"), value: money(left))
                if left > 0 {
                    Button { request = IncomeAllocationRequest(source: source) } label: {
                        Label(tr("加入预算", "Add to budget", "Tambah ke bajet"), systemImage: "plus.circle.fill")
                    }
                    .foregroundStyle(IncomeStyle.tint)
                    .accessibilityIdentifier("income.budget.add")
                }
            } header: {
                DashboardSectionHeader(title: tr("预算", "Budget", "Bajet"))
            } footer: {
                Text(tr("只会提高那个月的预算，不会新增记录，可以随时减少或移除。", "This only raises that month's budget; no record is added. Reduce or remove it any time.", "Ini hanya menaikkan bajet bulan itu; tiada rekod ditambah. Kurangkan atau buang bila-bila masa.")).foregroundStyle(IslandTheme.quiet)
            }
            .animation(reduceMotion ? nil : YueJiMotion.rows, value: allocations)
        }
    }
}

/// Presents the amount sheet and the removal confirmation for an `IncomeBudgetSection`, from
/// the stable screen rather than a row that may scroll away.
struct IncomeBudgetPresentation: ViewModifier {
    @EnvironmentObject private var model: LedgerModel
    @Binding var request: IncomeAllocationRequest?
    @Binding var removing: BudgetAllocation?
    @State private var failure: String?
    func body(content: Content) -> some View {
        content
            .sheet(item: $request) { IncomeAllocationSheet(request: $0).environmentObject(model) }
            .confirmationDialog(tr("从预算移除？", "Remove from the budget?", "Buang daripada bajet?"),
                                isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                                titleVisibility: .visible, presenting: removing) { allocation in
                Button(tr("移除 ", "Remove ", "Buang ") + money(allocation.cents), role: .destructive) { remove(allocation) }
                Button(tr("取消", "Cancel", "Batal"), role: .cancel) {}
            } message: { allocation in
                Text(budgetAdjustmentSummary([BudgetAdjustment(month: allocation.month, before: allocation.cents, after: 0)]) + "\n"
                     + tr("收入记录保留，之后可再加入。", "The income stays recorded and can be added again later.", "Pendapatan kekal direkod dan boleh ditambah semula kemudian."))
            }
            .alert(tr("无法保存", "Unable to save", "Tidak dapat menyimpan"), isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
                Button("OK") {}
            } message: { Text(failure ?? "") }
    }
    private func remove(_ allocation: BudgetAllocation) {
        model.perform(key: "allocation-" + allocation.source, action: { ledger in
            try ledger.setIncomeAllocation(source: allocation.source, month: allocation.month, cents: 0, expected: allocation.cents)
        }, completion: { _ in
            model.showSaved(message: tr("已从" + budgetMonthLabel(allocation.month) + "预算移除 " + money(allocation.cents), money(allocation.cents) + " removed from the " + budgetMonthLabel(allocation.month) + " budget", money(allocation.cents) + " dibuang daripada bajet " + budgetMonthLabel(allocation.month)),
                            moment: .removed)
        }, failure: { failure = $0.localizedDescription })
    }
}

/// Record or edit manual income. Foreign amounts need an explicit rate; budgets only ever
/// receive the converted ringgit amount.
struct IncomeEditor: View {
    @Environment(\.locale) private var uiLocale
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject var model: LedgerModel
    var original: IncomeEntry? = nil
    var initialKind: IncomeKind = .salary
    var initialAccountID: String? = nil
    @State private var draftID = UUID().uuidString
    @State private var bankAccountID: String?
    /// Somebody chose the account, here or on the page this was opened from.
    @State private var accountByHand = false
    @State private var source = ""
    @State private var amount = ""
    @State private var currency = "MYR"
    @State private var rate = ""
    @State private var kind: IncomeKind = .salary
    @State private var date = Date()
    @State private var note = ""
    @State private var initialized = false
    @State private var confirmingBudgetChange = false
    @State private var error: String?
    @FocusState private var typing: Bool
    @State private var sum = AmountSum()
    private var operationKey: String { "income-" + (original?.id ?? draftID) }
    private var saving: Bool { model.isWorking(operationKey) }
    private func draft() throws -> IncomeEntry {
        if kind == .interest, !model.ledger.bankAccounts.contains(where: { $0.id == bankAccountID }) {
            throw reviewError("请选择利息到账的账户。", "Choose the account that received the interest.", "Pilih akaun yang menerima faedah.")
        }
        let name = source.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw reviewError("请填写收入来源。", "Enter where the income came from.", "Masukkan sumber pendapatan.") }
        var entry = original ?? IncomeEntry(id: draftID, source: name, cents: 1)
        entry.source = name
        entry.bankAccountID = bankAccountID
        entry.kind = kind
        entry.date = date
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        entry.note = trimmed.isEmpty ? nil : trimmed
        if currency == "MYR" {
            entry.foreign = nil
            entry.cents = try toCents(amount)
        } else {
            let value = try parseRate(rate)
            let kept = original?.foreign.flatMap { $0.currency == currency && $0.quote.value == value ? $0.quote : nil }
            let saved = model.ledger.rates[currency].flatMap { $0.value == value ? $0 : nil }
            let fx = ForeignAmount(currency: currency, minor: try Currency.parse(amount, code: currency),
                                   quote: kept ?? saved ?? RateQuote(value: value, date: Date(), source: "Manual"))
            entry.foreign = fx
            entry.cents = try fx.myrCents()
        }
        try entry.validate()
        return entry
    }
    private var adjustments: [BudgetAdjustment] {
        guard let original, let entry = try? draft() else { return [] }
        return model.ledger.allocationAdjustments(source: original.sourceKey, newCents: entry.cents)
    }
    var body: some View {
        let _ = uiLocale.identifier
        NavigationStack {
            Form {
                Section {
                    EntryAmountRow(amount: amount, sum: sum, currency: currency, tint: IncomeStyle.tint, pickCurrency: { currency = $0 }) {
                        AmountField(amount: $amount, sum: $sum, typing: typing).focused($typing)
                            .accessibilityLabel(tr("金额", "Amount", "Amaun")).accessibilityIdentifier("income.amount")
                    }
                    .amountMoon(AmountCompany(picked: kind.rawValue, saving: saving))
                    .pageRow(top: 0, bottom: 12)
                }.listSectionSpacing(8)
                if currency != "MYR" {
                    Section {
                        HStack {
                            Text("1 \(currency) =").foregroundStyle(IslandTheme.quiet)
                            TextField(tr("汇率", "Rate", "Kadar"), text: $rate).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                                .accessibilityIdentifier("income.rate")
                            Text("MYR").foregroundStyle(IslandTheme.quiet)
                        }
                        if let entry = try? draft() {
                            LabeledContent(tr("折合", "Counts as", "Bersamaan"), value: money(entry.cents))
                        }
                    } footer: {
                        Text(tr("预算以马币计算。请填写实际到账汇率；只有换算后的马币金额可加入预算。", "Budgets are in ringgit. Enter the rate you actually received; only the converted ringgit amount can go into a budget.", "Bajet dalam ringgit. Masukkan kadar sebenar diterima; hanya amaun ringgit yang ditukar boleh dimasukkan ke bajet.")).foregroundStyle(IslandTheme.quiet)
                    }
                }
                Section { IncomeKindGrid(selection: $kind).padding(.vertical, 4) }
                Section {
                    TextField(kind == .interest ? tr("银行或利息说明", "Bank or interest description", "Bank atau penerangan faedah") : tr("雇主、客户或说明", "Employer, client or description", "Majikan, pelanggan atau penerangan"), text: $source)
                        .accessibilityIdentifier("income.source")
                    if original == nil, kind != .interest, source.isEmpty {
                        let known: [IncomeEntry] = IncomeSuggestions.recent(model.ledger)
                        if !known.isEmpty { IncomeSourceChips(entries: known) { fill(from: $0) } }
                    }
                    BankAccountPicker(selection: Binding(get: { bankAccountID }, set: { bankAccountID = $0; accountByHand = true }), side: .into, suggested: !accountByHand)
                    DatePicker(tr("到账日期", "Received date", "Tarikh diterima"), selection: $date, in: ...Date())
                    TextField(tr("备注（可选）", "Note (optional)", "Nota (pilihan)"), text: $note, axis: .vertical).lineLimit(1...4)
                } footer: {
                    if kind == .interest {
                        Text(tr("填实际收到的利息和日期。已经算在期初余额里的，不用再填。", "Enter the interest you received and the day. Leave out interest already in the opening balance.", "Isi faedah yang diterima dan tarikhnya. Jangan isi faedah yang sudah ada dalam baki permulaan.")).foregroundStyle(IslandTheme.quiet)
                    } else {
                        Text(tr("只记赚到的钱。转账、充值、退款和别人还款不算收入。", "Only money you earned. Transfers, top-ups, refunds and repayments aren't income.", "Hanya wang yang anda peroleh. Pindahan, tambah nilai, bayaran balik dan bayaran hutang bukan pendapatan.")).foregroundStyle(IslandTheme.quiet)
                    }
                }
                if !adjustments.isEmpty {
                    Section {
                        Text(budgetAdjustmentSummary(adjustments)).foregroundStyle(IslandPalette.pumpkin).monospacedDigit()
                    } header: {
                        DashboardSectionHeader(title: tr("预算变化", "Budget change", "Perubahan bajet"))
                    } footer: {
                        Text(tr("新金额低于已加入预算的金额，相关预算会相应减少。", "The new amount is less than this income already added to budgets, so those budgets go down by the difference.", "Amaun baharu kurang daripada yang sudah ditambah ke bajet, jadi bajet itu berkurang mengikut perbezaannya.")).foregroundStyle(IslandTheme.quiet)
                    }
                }
            }
            .yuejiListSurface().entryFormSpacing()
            .navigationTitle(original == nil ? tr("记录收入", "Record income", "Rekod pendapatan") : tr("编辑收入", "Edit income", "Edit pendapatan"))
            .navigationBarTitleDisplayMode(.inline)
            .startsTyping($typing) { original == nil && amount.isEmpty }
            .numberPadBar(saves: saving ? nil : (try? draft())?.cents, sum: typing ? SumKeys(sum: $sum, amount: $amount) : nil, action: save)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(tr("取消", "Cancel", "Batal"), systemImage: "xmark") { dismiss() }.disabled(saving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button { save() } label: { EditorSaveLabel(saving: saving) }.yuejiPrimaryButton()
                        .disabled(saving || amount.isEmpty || source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .accessibilityIdentifier("income.save")
                }
            }
            .disabled(saving)
            .interactiveDismissDisabled(saving)
            .onAppear {
                guard !initialized else { return }
                initialized = true
                guard let original else {
                    kind = initialKind; bankAccountID = initialAccountID
                    accountByHand = initialAccountID != nil
                    // Each account earns its own interest, so that one is always asked.
                    if !accountByHand, initialKind != .interest { bankAccountID = UsualAccount.receiving(model.ledger) }
                    if initialKind == .interest { source = model.ledger.bankAccounts.first { $0.id == initialAccountID }?.name ?? "" }
                    return
                }
                bankAccountID = original.bankAccountID; accountByHand = true
                source = original.source; kind = original.kind; date = original.date; note = original.note ?? ""
                currency = original.foreign?.currency ?? "MYR"
                amount = Currency.input(original.foreign?.minor ?? original.cents, currency)
                rate = original.foreign?.quote.text ?? ""
            }
            .onChange(of: kind) { _, now in
                guard original == nil, !accountByHand else { return }
                if now == .interest { bankAccountID = nil }
                else if bankAccountID == nil { bankAccountID = UsualAccount.receiving(model.ledger) }
            }
            .onChange(of: currency) { _, code in
                if code != "MYR" && rate.isEmpty { rate = model.ledger.rates[code]?.text ?? "" }
            }
            .confirmationDialog(tr("同时调整预算？", "Update budgets too?", "Kemas kini bajet juga?"), isPresented: $confirmingBudgetChange, titleVisibility: .visible) {
                Button(tr("保存并调整预算", "Save and update budgets", "Simpan dan kemas kini bajet")) {
                    do { commit(try draft()) } catch { self.error = error.localizedDescription }
                }
                Button(tr("取消", "Cancel", "Batal"), role: .cancel) {}
            } message: { Text(budgetAdjustmentSummary(adjustments)) }
            .alert(tr("无法保存", "Unable to save", "Tidak dapat menyimpan"), isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("OK") {}
            } message: { Text(error ?? "") }
        }
        .yuejiSheetSurface().ledgerFeedback(modal: true)
    }
    /// The payer as last time. The account stays if one was chosen already; the amount is always typed anew.
    private func fill(from entry: IncomeEntry) {
        source = entry.source
        kind = entry.kind
        if bankAccountID == nil || !accountByHand, let last = entry.bankAccountID, model.ledger.bankAccounts.contains(where: { $0.id == last }) { bankAccountID = last }
    }
    private func save() {
        do {
            let entry = try draft()
            if original != nil, !adjustments.isEmpty { confirmingBudgetChange = true; return }
            commit(entry)
        } catch { self.error = error.localizedDescription }
    }
    private func commit(_ entry: IncomeEntry) {
        if let original {
            let explained = model.ledger.allocationAdjustments(source: original.sourceKey, newCents: entry.cents)
            model.perform(key: operationKey, action: { (ledger: inout Ledger) throws -> [BudgetAdjustment] in
                guard ledger.allocationAdjustments(source: original.sourceKey, newCents: entry.cents) == explained else {
                    throw reviewError("预算已改变，请重新核对后保存。", "Budgets changed. Review the change and save again.", "Bajet berubah. Semak dan simpan semula.")
                }
                return try ledger.updateIncome(entry, replacing: original)
            }, completion: { applied in
                model.showSaved(message: applied.isEmpty ? nil : tr("已保存，预算已调整", "Saved · budgets updated", "Disimpan · bajet dikemas kini"))
                dismiss()
            }, failure: { error = $0.localizedDescription })
        } else {
            let percent = IncomeBudgetSettings.autoPercent
            model.perform(key: operationKey, action: { ledger in
                try ledger.addIncome(entry, autoPercent: percent)
            }, completion: { outcome in
                if let outcome { model.presentIncomeOutcome(outcome) } else {
                    model.showSaved()
                }
                dismiss()
            }, failure: { error = $0.localizedDescription })
        }
    }
}

struct IncomeDetailView: View {
    @Environment(\.locale) private var uiLocale
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject var model: LedgerModel
    let id: String
    @State private var editing: IncomeEntry?
    @State private var deleting: IncomeEntry?
    @State private var allocationRequest: IncomeAllocationRequest?
    @State private var removingAllocation: BudgetAllocation?
    private var entry: IncomeEntry? { model.ledger.incomes.first { $0.id == id } }
    var body: some View {
        let _ = uiLocale.identifier
        Form {
            if let entry {
                Section {
                    DetailCard(symbol: entry.kind.symbol, color: IncomeStyle.tint, title: entry.source, line: entry.kind.label + " · " + dateLabel(entry.date),
                               label: tr("收到", "Received", "Diterima"), figure: .cents(entry.cents)) { _ in EmptyView() }
                        .cardRow()
                }.listSectionSpacing(8)
                Section(titled: tr("详情", "Details", "Butiran")) {
                    if let account = model.ledger.bankAccounts.first(where: { $0.id == entry.bankAccountID }) {
                        NavigationLink { BankAccountDetail(accountID: account.id) } label: {
                            HStack(spacing: 12) {
                                BankMark(identity: BankIdentity.of(account), size: 34)
                                    .overlay(RoundedRectangle(cornerRadius: 34 * 0.28, style: .continuous).strokeBorder(Color.primary.opacity(0.12), lineWidth: 1))
                                LabeledContent(tr("收款账户", "Received in", "Diterima dalam"), value: account.name)
                            }
                        }
                    }
                    if let fx = entry.foreign {
                        LabeledContent(tr("原币金额", "Original amount", "Amaun asal"), value: Currency.shown(fx.minor, fx.currency))
                        LabeledContent(tr("汇率", "Exchange rate", "Kadar pertukaran"), value: "1 \(fx.currency) = \(fx.quote.text) MYR")
                    }
                    LabeledContent(tr("来源", "Source", "Sumber"), value: sourceLabel("手动"))
                    if let note = entry.note, !note.isEmpty { Text(note).textSelection(.enabled) }
                }
                IncomeBudgetSection(source: entry.sourceKey, request: $allocationRequest, removing: $removingAllocation)
                Section {
                    Button(tr("删除收入", "Delete income", "Padam pendapatan"), role: .destructive) { deleting = entry }
                        .modifier(IncomeDeletionConfirmation(entry: entry, asked: $deleting, onDeleted: { dismiss() }))
                        .accessibilityIdentifier("record.delete")
                }
            } else {
                Text(tr("记录不存在", "Record not found", "Rekod tidak ditemui"))
            }
        }
        .yuejiListSurface()
        .navigationTitle(tr("收入详情", "Income details", "Butiran pendapatan")).navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let entry {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { editing = entry } label: { Image(systemName: "pencil") }
                        .accessibilityLabel(tr("编辑收入", "Edit income", "Edit pendapatan")).accessibilityIdentifier("record.edit")
                }
            }
        }
        .modifier(IncomeBudgetPresentation(request: $allocationRequest, removing: $removingAllocation))
        .sheet(item: $editing) { IncomeEditor(original: $0).environmentObject(model) }
    }
}

/// Explains a deletion's budget change before it is confirmed.
func incomeDeletionMessage(_ ledger: Ledger, source: String) -> String {
    let removals = ledger.allocationRemovals(source: source)
    let undo = tr("删除后可撤销。", "You can undo this deletion.", "Pemadaman boleh dibatalkan.")
    guard !removals.isEmpty else { return undo }
    return tr("加入预算的金额会一并移除：", "What it added to budgets is removed too:", "Yang ditambah ke bajet turut dibuang:") + "\n"
        + budgetAdjustmentSummary(removals) + "\n" + undo
}

struct IncomeRow: View {
    @Environment(\.locale) private var uiLocale
    @EnvironmentObject private var model: LedgerModel
    let entry: IncomeEntry
    /// In the Ledger the day is already above the row.
    var timeOnly = false
    private var facts: String {
        var parts: [String] = [entry.kind.label, sourceLabel("手动")]
        if !timeOnly { parts.append(recordDay(entry.date)) } else if let time = recordTime(entry.date) { parts.append(time) }
        return parts.joined(separator: " · ")
    }
    var body: some View {
        let _ = uiLocale.identifier
        let allocated = model.ledger.allocatedTotal(for: entry.sourceKey)
        RecordRow(symbol: entry.kind.symbol, color: IncomeStyle.tint, title: entry.source) {
            TransactionAmount(cents: entry.cents, direction: .incoming)
        } details: {
            Text(facts).font(.footnote).foregroundStyle(IslandTheme.quiet)
            if allocated > 0 {
                Label(tr("已加入预算 ", "In budget ", "Dalam bajet ") + money(allocated), systemImage: "gauge.with.dots.needle.33percent")
                    .labelStyle(.tight).font(.footnote).foregroundStyle(IslandTheme.quiet)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

struct IncomeDeletionConfirmation: ViewModifier {
    @EnvironmentObject private var model: LedgerModel
    let entry: IncomeEntry
    @Binding var asked: IncomeEntry?
    var onDeleted: () -> Void = {}
    @State private var failure: String?
    func body(content: Content) -> some View {
        content.confirmationDialog(tr("删除这笔收入？", "Delete this income?", "Padam pendapatan ini?"),
                                   isPresented: $asked.asks(about: entry.id), titleVisibility: .visible) {
            Button(tr("删除", "Delete", "Padam"), role: .destructive) {
                Task {
                    do { try await model.deleteIncome(entry); onDeleted() }
                    catch { failure = error.localizedDescription }
                }
            }
            Button(tr("取消", "Cancel", "Batal"), role: .cancel) {}
        } message: {
            Text(entry.source + " · " + money(entry.cents) + "\n" + incomeDeletionMessage(model.ledger, source: entry.sourceKey))
        }
        .alert(tr("无法删除", "Unable to delete", "Tidak dapat memadam"), isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(failure ?? "") }
    }
}

/// Base budget + income added − eligible spending = remaining, as the Overview shows it.
struct MonthlyBudgetBreakdown: View {
    let budget: MonthlyBudget
    let spent: Int
    let amount: (Int) -> String
    var body: some View {
        let remaining = budget.remaining(spent: spent)
        VStack(spacing: 6) {
            row(tr("基本预算", "Base budget", "Bajet asas"), amount(budget.base))
            row(tr("收入加入", "Income added", "Pendapatan ditambah"), "+" + amount(budget.income), tint: IncomeStyle.tint)
            row(tr("计入预算的消费", "Eligible spending", "Belanja dikira"), "−" + amount(spent), tint: IslandPalette.coral)
            Divider()
            row(remaining >= 0 ? tr("剩余", "Remaining", "Baki") : tr("超出", "Over budget", "Melebihi"), amount(abs(remaining)), bold: true)
        }
        .font(.footnote)
        .accessibilityElement(children: .combine)
    }
    private func row(_ title: String, _ value: String, tint: Color? = nil, bold: Bool = false) -> some View {
        HStack {
            Text(title).foregroundStyle(IslandTheme.quiet)
            Spacer(minLength: 12)
            Text(value).monospacedDigit().fontWeight(bold ? .semibold : .regular).foregroundStyle(tint ?? Color.primary)
                .contentTransition(.numericText())
        }
    }
}

/// What each month left over from its budget. The year's result comes first in words, then every month as a bar above
/// or below the line, then the months that count, newest first. Months without a budget aren't listed.
struct BudgetSavingsView: View {
    @EnvironmentObject private var model: LedgerModel
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .largeTitle) private var totalSize: CGFloat = 40
    @State private var year: Int
    let hidden: Bool

    init(initialMonth: Date, hidden: Bool) {
        _year = State(initialValue: Calendar(identifier: .gregorian).component(.year, from: initialMonth))
        self.hidden = hidden
    }
    /// From the first year with a budget up to this one.
    private var years: ClosedRange<Int> {
        let now: Int = Calendar(identifier: .gregorian).component(.year, from: Date())
        let months: [String] = Array(model.ledger.budgets.keys) + model.ledger.budgetAllocations.map(\.month)
        let first: Int = months.compactMap { Int($0.prefix(4)) }.min() ?? now
        return min(first, now, year)...max(now, year)
    }
    @ViewBuilder private func headline(_ counted: [BudgetSavingsMonth]) -> some View {
        let total: Int = counted.reduce(0) { $0 + $1.remaining }
        let name = String(year)
        VStack(alignment: .leading, spacing: 4) {
            Text(total < 0
                 ? tr("\(name) 年比预算多花了", LocalizedPhrase("Over your \(name) budgets by"), "Melebihi bajet \(name) sebanyak")
                 : tr("\(name) 年预算省下", LocalizedPhrase("Left over from your \(name) budgets"), "Baki daripada bajet \(name)"))
                .font(.subheadline.weight(.medium)).foregroundStyle(IslandTheme.quiet)
            HeroAmount(cents: hidden ? nil : abs(total), size: totalSize)
                .minimumScaleFactor(0.5).lineLimit(1)
            Text(counted.contains(where: \.isCurrent)
                 ? tr("共 \(counted.count) 个月，本月还会变动", LocalizedPhrase("\(counted.count) months, this one still changing"), "\(counted.count) bulan, bulan ini masih berubah")
                 : tr("共 \(counted.count) 个月", LocalizedPhrase("\(counted.count) months"), "\(counted.count) bulan"))
                .font(.footnote).foregroundStyle(IslandTheme.quiet)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
    var body: some View {
        let rows: [BudgetSavingsMonth] = model.ledger.budgetSavings(year: year)
        let counted: [BudgetSavingsMonth] = rows.filter(\.included)
        List {
            Section {
                YearPicker(year: year, years: years) { next in
                    FeedbackHaptics.selection()
                    withAnimation(reduceMotion ? nil : YueJiMotion.content) { year = next }
                }.pageRow()
                if !counted.isEmpty { headline(counted).pageRow(top: 4, bottom: 12) }
            }.listSectionSpacing(8)
            if counted.isEmpty {
                IslandEmptyState(title: tr("\(String(year)) 年没有预算", LocalizedPhrase("No budgets in \(String(year))"), "Tiada bajet pada \(String(year))"),
                                 message: tr("在总览设定每月预算，剩下的钱会一个月一个月累计在这里。", "Set a monthly budget on the Overview and what each month leaves over adds up here.", "Tetapkan bajet bulanan di Ringkasan dan baki setiap bulan dikumpulkan di sini."))
                    .listRowBackground(Color.clear)
            } else {
                Section { BudgetSavingsChart(rows: rows, hidden: hidden).padding(.vertical, 6) }
                Section(titled: tr("每月结余", "Monthly savings", "Baki bulanan")) {
                    ForEach(counted.reversed()) { row in BudgetSavingsRow(row: row, hidden: hidden) }
                }
            }
            Section {
                EmptyView()
            } footer: {
                Text(tr("每个月预算剩下的部分，旅行不算。这不是银行存款。", "What was left of each month's budget, without travel. This isn't money in the bank.", "Baki bajet setiap bulan, tanpa perjalanan. Ini bukan wang di bank.")).foregroundStyle(IslandTheme.quiet)
            }
        }
        .yuejiListSurface()
        .navigationTitle(tr("预算结余", "Budget savings", "Baki bajet"))
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// The year's twelve months against their budgets: what was left stands above the line, what went over hangs below it.
private struct BudgetSavingsChart: View {
    let rows: [BudgetSavingsMonth]
    let hidden: Bool
    @State private var picked: String?
    private var selected: BudgetSavingsMonth? { rows.first { $0.id == picked && $0.included } }
    private func signed(_ cents: Int) -> String { hidden ? "••••" : (cents < 0 ? "−" : "+") + money(abs(cents)) }
    /// One letter for each month, in the app's language.
    private var letters: [String] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: AppLanguage.localeID)
        return calendar.veryShortStandaloneMonthSymbols
    }
    var body: some View {
        let counted: [BudgetSavingsMonth] = rows.filter(\.included)
        let average: Int = counted.reduce(0) { $0 + $1.remaining } / max(counted.count, 1)
        let letters: [String] = self.letters
        VStack(alignment: .leading, spacing: 10) {
            if let month = selected {
                ChartReadout(title: month.date.appFormatted(.dateTime.month(.wide)), value: signed(month.remaining))
            } else {
                ChartReadout(title: tr("平均每月", "Average a month", "Purata sebulan"), value: signed(average))
            }
            Chart {
                ForEach(rows) { row in
                    BarMark(x: .value("Month", row.id), y: .value("RM", row.included ? Double(row.remaining) / 100 : 0), width: .ratio(0.56))
                        .cornerRadius(4)
                        .foregroundStyle(row.remaining < 0 ? IslandPalette.coral : IslandPalette.mint)
                        .opacity(selected == nil || selected?.id == row.id ? 1 : 0.35)
                }
                RuleMark(y: .value("RM", 0.0))
                    .lineStyle(StrokeStyle(lineWidth: 1)).foregroundStyle(Color.secondary.opacity(0.4))
            }
            .chartXAxis {
                AxisMarks(values: rows.map(\.id)) { value in
                    AxisValueLabel {
                        if let id = value.as(String.self), let month = Int(id.suffix(2)), letters.indices.contains(month - 1) {
                            Text(letters[month - 1])
                        }
                    }
                }
            }
            .chartYAxis(hidden ? .hidden : .automatic)
            .chartXSelection(value: $picked)
            .chartReveal(.vertical)
            .frame(height: 150)
            .accessibilityLabel(tr("每月预算结余", "Budget savings by month", "Baki bajet mengikut bulan"))
        }
    }
}

/// One month: what it left over, and how much of its budget was spent.
private struct BudgetSavingsRow: View {
    let row: BudgetSavingsMonth
    let hidden: Bool
    var body: some View {
        let over: Bool = row.remaining < 0
        let budget: Int = row.budget.total
        let share: Double = budget > 0 ? Double(row.spent) / Double(budget) : (row.spent > 0 ? 1 : 0)
        let spentText: String = hidden ? "••••" : money(row.spent)
        let budgetText: String = hidden ? "••••" : money(budget)
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(row.date.appFormatted(.dateTime.month(.wide))).fontWeight(.semibold)
                if row.isCurrent {
                    Text(tr("至今", "so far", "setakat ini")).font(.footnote).foregroundStyle(IslandTheme.quiet)
                }
                Spacer(minLength: 8)
                Text(hidden ? "••••" : (over ? "−" : "+") + money(abs(row.remaining))).monospacedDigit().fontWeight(.semibold)
            }
            ThinMeter(value: share, tint: over ? IslandPalette.coral : IslandPalette.mint)
            Text(tr("花了 \(spentText)，预算 \(budgetText)", LocalizedPhrase("Spent \(spentText) of \(budgetText)"), "Belanja \(spentText) daripada \(budgetText)"))
                .font(.footnote).monospacedDigit().foregroundStyle(IslandTheme.quiet)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}

/// The optional automatic allocation; off by default.
struct IncomeAutoAllocationSection: View {
    @Environment(\.locale) private var uiLocale
    @AppStorage(IncomeBudgetSettings.enabledKey) private var enabled = false
    @AppStorage(IncomeBudgetSettings.percentKey) private var percent = IncomeBudgetSettings.defaultPercent
    var body: some View {
        let _ = uiLocale.identifier
        Section {
            Toggle(tr("自动把收入加入本月预算", "Add income to this month's budget automatically", "Tambah pendapatan ke bajet bulan ini secara automatik"), isOn: $enabled)
                .tint(IncomeStyle.tint)
            if enabled {
                Stepper(value: $percent, in: 5...100, step: 5) {
                    LabeledContent(tr("每笔收入加入", "Share of each income", "Bahagian setiap pendapatan"), value: "\(percent)%")
                }
            }
        } header: {
            DashboardSectionHeader(title: tr("收入与预算", "Income and budget", "Pendapatan dan bajet"))
        } footer: {
            Text(tr("每记一笔收入，就把这个比例加进本月预算。可在收入详情里更改或移除。", "Each income you record adds this share to this month's budget. Change or remove it in the income's details.", "Setiap pendapatan yang direkod menambah bahagian ini ke bajet bulan ini. Ubah atau buang dalam butiran pendapatan.")).foregroundStyle(IslandTheme.quiet)
        }
    }
}

