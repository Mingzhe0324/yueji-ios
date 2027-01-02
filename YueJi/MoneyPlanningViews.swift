import SwiftUI
import UIKit
import Charts
import PhotosUI
import VisionKit
import Vision

// MARK: - Shared pieces

/// Picks one ledger entry, newest first, for linking a claim or warranty to the purchase.
private struct PlanningExpensePicker: View {
    @Environment(\.locale) private var uiLocale
    @EnvironmentObject private var model: LedgerModel
    @Environment(\.dismiss) private var dismiss
    var year: Int? = nil
    let onPick: (Expense) -> Void
    @State private var search = ""
    private var entries: [Expense] {
        let calendar = Calendar.app
        return model.ledger.expenses
            .filter { entry in
                (year == nil || calendar.component(.year, from: entry.date) == year) && !entry.isLoan
                    && (search.isEmpty || (entry.displayName + " " + (entry.note ?? "")).localizedCaseInsensitiveContains(search))
            }
            .sorted { $0.date > $1.date }
            .prefix(300).map { $0 }
    }
    var body: some View {
        let _ = uiLocale.identifier
        List(entries) { entry in
            Button {
                onPick(entry); dismiss()
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.displayName).foregroundStyle(.primary).lineLimit(1)
                        Text(entry.date.appFormatted(date: .abbreviated, time: .omitted)).font(.caption).foregroundStyle(IslandTheme.quiet)
                    }
                    Spacer()
                    Text(money(entry.cents)).monospacedDigit().foregroundStyle(.primary)
                }.rowInk()
            }
        }
        .overlay {
            if entries.isEmpty {
                IslandEmptyState(title: tr("没有账目", "No entries", "Tiada rekod"))
            }
        }
        .searchable(text: $search)
        .yuejiListSurface()
        .navigationTitle(tr("选择账目", "Choose entry", "Pilih rekod"))
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// A label and a money amount on one row, the amount right-aligned.
private struct PlanningAmountRow: View {
    let title: String
    let cents: Int
    var sign: String = ""
    var tint: Color = .primary
    var hidden = false
    /// An account shows its bank's logo.
    var bank: BankIdentity? = nil
    /// Anything else its own symbol, in the colour of its amount.
    var symbol: String? = nil
    /// The tile's colour where the amount is in plain ink.
    var symbolTint: Color? = nil
    /// A second line under the title, such as the day or how it was worked out.
    var note: String? = nil
    @Environment(\.dynamicTypeSize) private var typeSize
    private var words: some View {
        let large: Bool = typeSize.isAccessibilitySize
        let layout: AnyLayout = large ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout())
        return layout {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                if let note { Text(note).font(.footnote).monospacedDigit().foregroundStyle(IslandTheme.quiet) }
            }
            if !large { Spacer() }
            // An amount is never broken over two lines.
            Text(hidden ? "•••" : (cents == 0 ? "" : sign) + money(cents)).monospacedDigit().fixedSize()
                .foregroundStyle(cents == 0 && !sign.isEmpty ? IslandTheme.quiet : tint)
        }
    }
    var body: some View {
        if bank == nil && symbol == nil {
            words
        } else {
            HStack(spacing: 12) {
                if let bank {
                    BankMark(identity: bank, size: 34)
                        .overlay(RoundedRectangle(cornerRadius: 34 * 0.28, style: .continuous).strokeBorder(Color.primary.opacity(0.12), lineWidth: 1))
                } else if let symbol {
                    IslandIconTile(symbol: symbol, color: symbolTint ?? tint, size: 34).accessibilityHidden(true)
                }
                words.frame(maxWidth: .infinity, alignment: .leading).alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
            }
            .padding(.vertical, 1)
        }
    }
}

/// What is owned beside what is owed, on one bar: the longer side is the larger one.
private struct OwnAndOweBar: View {
    let own: Int
    let owe: Int
    var body: some View {
        GeometryReader { proxy in
            let widths: [CGFloat] = CategoryRibbonParts.widths([own, owe], across: proxy.size.width, gap: 2)
            HStack(spacing: 2) {
                Rectangle().fill(IslandPalette.mint).frame(width: widths.first ?? 0)
                Rectangle().fill(IslandPalette.coral).frame(width: widths.last ?? 0)
            }
            .clipShape(Capsule())
        }
        .frame(height: 8)
        .accessibilityHidden(true)
    }
}

/// What I own and what I owe, each with its name over its figure, and the bar that weighs one against the other.
/// The Accounts tab and the Net worth page show the same two figures.
struct AssetsAndLiabilities: View {
    let snapshot: NetWorthSnapshot
    let hidden: Bool
    @Environment(\.dynamicTypeSize) private var typeSize
    private func figure(_ title: String, _ cents: Int, _ color: Color, _ ink: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Circle().fill(color).frame(width: 8, height: 8).accessibilityHidden(true)
                Text(title).font(.subheadline).foregroundStyle(IslandTheme.quiet)
            }
            Text(hidden ? "•••" : money(cents)).font(.title3.weight(.semibold)).monospacedDigit()
                .foregroundStyle(ink).lineLimit(1).minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
    var body: some View {
        let sides: AnyLayout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 16))
        VStack(alignment: .leading, spacing: 10) {
            sides {
                figure(tr("资产", "Assets", "Aset"), snapshot.assets, IslandPalette.mint, .primary)
                figure(tr("负债", "Liabilities", "Liabiliti"), snapshot.liabilities, IslandPalette.coral, snapshot.liabilities > 0 && !hidden ? IslandPalette.coral : .primary)
            }
            if !hidden && snapshot.assets > 0 && snapshot.liabilities > 0 {
                OwnAndOweBar(own: snapshot.assets, owe: snapshot.liabilities)
            }
        }
    }
}

/// On the Accounts tab: assets, liabilities and what is left of one after the other. It opens the Net worth page.
struct WorthCard: View {
    let snapshot: NetWorthSnapshot
    let hidden: Bool
    let open: () -> Void
    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: 12) {
                AssetsAndLiabilities(snapshot: snapshot, hidden: hidden)
                HStack(spacing: 8) {
                    Text(tr("净资产", "Net worth", "Nilai bersih")).font(.subheadline).foregroundStyle(IslandTheme.quiet)
                    Spacer(minLength: 8)
                    Text(hidden ? "•••" : money(snapshot.total)).font(.subheadline.weight(.semibold)).monospacedDigit()
                        .foregroundStyle(Color.primary).lineLimit(1).minimumScaleFactor(0.7)
                    RowChevron()
                }
            }
            .padding(16)
            .background(IslandTheme.card, in: RoundedRectangle(cornerRadius: YueJiShape.card, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: YueJiShape.card, style: .continuous))
        }
        .buttonStyle(CardPressStyle())
        .accessibilityIdentifier("bankAccount.netWorth")
    }
}

/// What the two figures hold besides the accounts themselves, one list each.
struct WorthSections: View {
    let snapshot: NetWorthSnapshot
    let hidden: Bool
    /// Accounts below zero, where they aren't listed on the same page already.
    var overdrawn: [NetWorthSnapshot.Account] = []
    var onTab = false
    let showsAdd: Bool
    let edit: (NetWorthItem) -> Void
    let add: () -> Void
    @EnvironmentObject private var model: LedgerModel
    @ViewBuilder private func heading(_ title: String) -> some View {
        if onTab { DashboardSectionHeader(title: title) } else { Text(title) }
    }
    private func rows(_ items: [NetWorthItem]) -> some View {
        ForEach(items) { item in
            Button { edit(item) } label: { NetWorthItemRow(item: item, hidden: hidden).rowInk() }
        }
    }
    var body: some View {
        let assets: [NetWorthItem] = snapshot.items.filter { !$0.group.isLiability }
        let debts: [NetWorthItem] = snapshot.items.filter(\.group.isLiability)
        let owes: Bool = !debts.isEmpty || !overdrawn.isEmpty || snapshot.iOwe > 0 || snapshot.held > 0
        if !assets.isEmpty || snapshot.owedToMe > 0 {
            Section {
                rows(assets)
                if snapshot.owedToMe > 0 {
                    PlanningAmountRow(title: tr("别人欠我", "Others owe me", "Orang lain berhutang kepada saya"), cents: snapshot.owedToMe, hidden: hidden, symbol: "arrow.down.left", symbolTint: IslandPalette.mint)
                }
            } header: { heading(tr("其他资产", "Other assets", "Aset lain")) }
        }
        if owes || showsAdd {
            Section {
                rows(debts)
                ForEach(overdrawn) { account in
                    PlanningAmountRow(title: account.name, cents: -account.cents, sign: "−", tint: IslandPalette.coral, hidden: hidden,
                                      bank: model.ledger.bankAccounts.first { $0.id == account.id }.map { BankIdentity.of($0) } ?? BankIdentity.of(name: account.name))
                }
                if snapshot.iOwe > 0 {
                    PlanningAmountRow(title: tr("我欠别人", "I owe others", "Saya berhutang kepada orang lain"), cents: snapshot.iOwe, sign: "−", tint: IslandPalette.coral, hidden: hidden, symbol: "arrow.up.right")
                }
                if snapshot.held > 0 {
                    PlanningAmountRow(title: tr("替别人保管", "Held for others", "Dipegang untuk orang lain"), cents: snapshot.held, sign: "−", tint: IslandPalette.coral, hidden: hidden, symbol: "tray.full.fill")
                }
                if showsAdd {
                    Button(action: add) {
                        IslandRowLabel(title: tr("添加资产或负债", "Add asset or liability", "Tambah aset atau liabiliti"), symbol: "plus", color: IslandPalette.mint).rowInk()
                    }
                    .accessibilityIdentifier("netWorth.add")
                }
            } header: { heading(tr("负债", "Liabilities", "Liabiliti")) }
        }
    }
}

private func planningAlert(_ error: Binding<String?>) -> Binding<Bool> {
    Binding(get: { error.wrappedValue != nil }, set: { if !$0 { error.wrappedValue = nil } })
}

// MARK: - Net worth

struct NetWorthView: View {
    @Environment(\.locale) private var uiLocale
    @EnvironmentObject private var model: LedgerModel
    @AppStorage("hideOverviewAmounts") private var hideAmounts = false
    @State private var editing: NetWorthItem?
    @State private var adding = false
    var body: some View {
        let _ = uiLocale.identifier
        let snapshot = model.ledger.netWorth()
        List {
            Section {
                PageHeadline(title: tr("资产减负债", "What you own minus what you owe", "Aset tolak hutang"), cents: hideAmounts ? nil : snapshot.total) {
                    // Room below: a full-width bar at the foot of the row has its ends cut by the row's round corners.
                    AssetsAndLiabilities(snapshot: snapshot, hidden: hideAmounts).padding(.top, 8).padding(.bottom, 6)
                }
                .pageRow(top: 12, bottom: 12)
            }.listSectionSpacing(8)
            Section(tr("月记账户", "YueJi accounts", "Akaun YueJi")) {
                if snapshot.accounts.isEmpty {
                    Text(tr("在「账户」页添加银行或电子钱包后会自动计入。", "Accounts you add on the Accounts tab are counted automatically.", "Akaun yang ditambah di tab Akaun dikira secara automatik."))
                        .font(.caption).foregroundStyle(IslandTheme.quiet)
                }
                ForEach(snapshot.accounts) { account in
                    PlanningAmountRow(title: account.name, cents: account.cents, tint: account.cents < 0 && !hideAmounts ? IslandPalette.coral : .primary, hidden: hideAmounts,
                                      bank: mark(account))
                }
            }
            WorthSections(snapshot: snapshot, hidden: hideAmounts, showsAdd: snapshot.items.isEmpty, edit: { editing = $0 }, add: { adding = true })
            Section {} footer: {
                VStack(alignment: .leading, spacing: 6) {
                    if snapshot.setAside > 0 && !hideAmounts {
                        Text(tr("储蓄目标中的 \(money(snapshot.setAside)) 已在账户余额内，不重复计算。", LocalizedPhrase("\(money(snapshot.setAside)) in savings goals is already in your account balances, so it isn't added again."), "\(money(snapshot.setAside)) dalam matlamat simpanan sudah termasuk dalam baki akaun, jadi tidak ditambah lagi.")).foregroundStyle(IslandTheme.quiet)
                    }
                    Text(tr("其他资产和负债由你手动更新，三个月未更新会提示。", "You update other assets and debts yourself. Values untouched for three months are marked.", "Anda mengemas kini aset dan hutang lain sendiri. Nilai yang tidak dikemas kini selama tiga bulan ditanda.")).foregroundStyle(IslandTheme.quiet)
                }
            }
        }
        .yuejiListSurface()
        .navigationTitle(tr("净资产", "Net worth", "Nilai bersih"))
        .toolbar {
            Button { adding = true } label: { Image(systemName: "plus") }
                .accessibilityLabel(tr("添加资产或负债", "Add asset or liability", "Tambah aset atau liabiliti"))
        }
        .sheet(isPresented: $adding) { NetWorthItemEditor(original: nil).ledgerFeedback(modal: true) }
        .sheet(item: $editing) { item in NetWorthItemEditor(original: item).ledgerFeedback(modal: true) }
    }
    private func mark(_ account: NetWorthSnapshot.Account) -> BankIdentity {
        if let found = model.ledger.bankAccounts.first(where: { $0.id == account.id }) { return BankIdentity.of(found) }
        return BankIdentity.of(name: account.name)
    }
}

private struct NetWorthItemRow: View {
    let item: NetWorthItem
    let hidden: Bool
    var body: some View {
        HStack(spacing: 8) {
            RecordRow(symbol: item.group.symbol, color: item.group.isLiability ? IslandPalette.coral : IslandPalette.mint, title: item.name) {
                // A policy without a cash value is there for its cover: no figure, rather than a zero.
                Text(hidden ? "•••" : item.cents == 0 && item.group == .insurance ? "—" : (item.group.isLiability ? "−" : "") + money(item.cents))
                    .foregroundStyle(item.group.isLiability ? IslandPalette.coral : Color.primary)
            } details: {
                Text(item.facts(hidden: hidden)).font(.footnote).foregroundStyle(IslandTheme.quiet)
                if let due = item.dueLine() {
                    Text(due).font(.footnote).foregroundStyle((item.daysLeft() ?? 99) <= 30 ? IslandPalette.pumpkin : IslandTheme.quiet)
                }
                if item.isStale() {
                    Label(tr("超过三个月未更新", "Not updated for 3 months", "Tidak dikemas kini 3 bulan"), systemImage: "clock.badge.exclamationmark").labelStyle(.tight)
                        .font(.footnote).foregroundStyle(IslandPalette.pumpkin)
                }
            }
            RowChevron()
        }
    }
}

struct NetWorthItemEditor: View {
    @Environment(\.locale) private var uiLocale
    @EnvironmentObject private var model: LedgerModel
    @Environment(\.dismiss) private var dismiss
    let original: NetWorthItem?
    @State private var name = ""
    @State private var group = NetWorthGroup.investment
    @State private var amount = ""
    @State private var note = ""
    @State private var rate = ""
    @State private var monthly = ""
    @State private var cover = ""
    @State private var premium = ""
    @State private var yearly = true
    @State private var placed = Date()
    @State private var due = Date()
    /// Off until a day is known, so no made-up date is saved.
    @State private var hasDue = false
    @State private var initialized = false
    @State private var confirmingDelete = false
    @State private var error: String?
    private var example: String {
        switch group {
        case .fixedDeposit: return tr("名称，例如 Maybank 12 个月定存", "Name, for example Maybank 12-month FD", "Nama, contohnya FD Maybank 12 bulan")
        case .insurance: return tr("名称，例如 AIA 医药卡", "Name, for example AIA medical card", "Nama, contohnya kad perubatan AIA")
        default:
            return group.isLiability ? tr("名称，例如 PTPTN 或车贷", "Name, for example PTPTN or car loan", "Nama, contohnya PTPTN atau pinjaman kereta")
                : tr("名称，例如 ASB 或房子", "Name, for example ASB or the house", "Nama, contohnya ASB atau rumah")
        }
    }
    private var amountTitle: String {
        if group.isLiability { return tr("尚欠金额", "Amount owed", "Amaun terhutang") }
        switch group {
        case .fixedDeposit: return tr("存入金额", "Amount placed", "Amaun deposit")
        case .insurance: return tr("现金价值", "Cash value", "Nilai tunai")
        default: return tr("目前价值", "Current value", "Nilai semasa")
        }
    }
    private func amountRow(_ title: String, _ text: Binding<String>) -> some View {
        NamedField(name: title, unit: "RM") { TextField("0.00", text: text).keyboardType(.decimalPad).monospacedDigit() }
    }
    private var rateRow: some View {
        NamedField(name: tr("年利率（%）", "Yearly interest (%)", "Faedah tahunan (%)")) { TextField("0", text: $rate).keyboardType(.decimalPad).monospacedDigit() }
    }
    /// What the form says now, for the line about the interest.
    private var draft: NetWorthItem? { try? filled() }
    @ViewBuilder private var terms: some View {
        if group == .fixedDeposit {
            Section {
                rateRow
                DatePicker(tr("存入日期", "Placed on", "Tarikh deposit"), selection: $placed, displayedComponents: .date)
                Toggle(tr("记下到期日", "Maturity date", "Tarikh matang"), isOn: $hasDue)
                if hasDue { DatePicker(tr("到期日", "Matures on", "Matang pada"), selection: $due, displayedComponents: .date) }
                if let interest = draft?.interestAtMaturity {
                    LabeledContent(tr("到期利息约", "Interest at maturity, about", "Faedah semasa matang, kira-kira"), value: money(interest))
                }
            } footer: {
                Text(tr("到期前 7 天和前 1 天会提醒你。存款按存入金额计入资产，利息到期后再加。", "You are reminded 7 days and 1 day before it matures. It counts as an asset at the amount placed; add the interest once it is paid.", "Anda diingatkan 7 hari dan 1 hari sebelum matang. Ia dikira sebagai aset pada amaun deposit; tambah faedah selepas dibayar.")).foregroundStyle(IslandTheme.quiet)
            }
        } else if group == .insurance {
            Section {
                amountRow(tr("保额", "Sum insured", "Jumlah perlindungan"), $cover)
                amountRow(tr("保费", "Premium", "Premium"), $premium)
                Picker(tr("保费多久一次", "Premium for", "Premium untuk"), selection: $yearly) {
                    Text(tr("每月", "A month", "Sebulan")).tag(false)
                    Text(tr("每年", "A year", "Setahun")).tag(true)
                }
                Toggle(tr("记下下次缴费日", "Next premium date", "Tarikh premium seterusnya"), isOn: $hasDue)
                if hasDue { DatePicker(tr("下次缴费", "Due on", "Perlu dibayar pada"), selection: $due, displayedComponents: .date) }
            } footer: {
                Text(tr("只有现金价值算资产，也就是现在退保能拿回的钱。医药卡和定期寿险通常没有，留空就好。保额只显示，不计入。缴费前 7 天和前 1 天会提醒你。", "Only the cash value is an asset: what you would get back by ending the policy today. Medical cards and term cover usually have none, so leave it empty. The sum insured is shown, not counted. You are reminded 7 days and 1 day before a premium is due.", "Hanya nilai tunai ialah aset: wang yang anda dapat jika polisi ditamatkan hari ini. Kad perubatan dan perlindungan bertempoh biasanya tiada, jadi biarkan kosong. Jumlah perlindungan ditunjukkan, tidak dikira. Anda diingatkan 7 hari dan 1 hari sebelum premium perlu dibayar.")).foregroundStyle(IslandTheme.quiet)
            }
        } else if group.isLiability {
            Section {
                rateRow
                amountRow(tr("每月还款", "Monthly payment", "Bayaran bulanan"), $monthly)
            } footer: {
                Text(tr("可不填。填了就能在还债计划里看到几时还清。", "Optional. With these, Debt payoff can tell when it is paid off.", "Pilihan. Dengan ini, Pelan bayar hutang boleh memberitahu bila ia selesai.")).foregroundStyle(IslandTheme.quiet)
            }
        }
    }
    var body: some View {
        let _ = uiLocale.identifier
        NavigationStack {
            Form {
                Section {
                    Picker(tr("类型", "Type", "Jenis"), selection: $group) {
                        Section(tr("资产", "Assets", "Aset")) {
                            ForEach(NetWorthGroup.allCases.filter { !$0.isLiability }) { Label($0.label, systemImage: $0.symbol).tag($0) }
                        }
                        Section(tr("负债", "Liabilities", "Liabiliti")) {
                            ForEach(NetWorthGroup.allCases.filter(\.isLiability)) { Label($0.label, systemImage: $0.symbol).tag($0) }
                        }
                    }
                    TextField(example, text: $name)
                    amountRow(amountTitle, $amount)
                }
                terms
                Section(tr("备注", "Note", "Nota")) {
                    TextField(tr("可选", "Optional", "Pilihan"), text: $note, axis: .vertical)
                }
                if original != nil {
                    Section {
                        Button(tr("删除", "Delete", "Padam"), role: .destructive) { confirmingDelete = true }
                            .confirmationDialog(tr("删除这一项？", "Delete this item?", "Padam item ini?"), isPresented: $confirmingDelete, titleVisibility: .visible) {
                                Button(tr("删除", "Delete", "Padam"), role: .destructive) { delete() }
                            }
                    }
                }
            }
            .yuejiListSurface().numberPadBar().yuejiSheetSurface()
            .navigationTitle(original == nil ? tr("添加资产或负债", "Add asset or liability", "Tambah aset atau liabiliti") : tr("更新金额", "Update value", "Kemas kini nilai"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("取消", "Cancel", "Batal"), systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(tr("确认保存", "Confirm", "Sahkan"), systemImage: "checkmark") { save() }.yuejiPrimaryButton() }
            }
            .onAppear {
                guard !initialized, let original else { initialized = true; return }
                initialized = true
                name = original.name; group = original.group; note = original.note
                amount = Currency.input(original.cents, "MYR")
                rate = original.ratePercent.map { String(format: "%g", $0) } ?? ""
                monthly = original.monthlyCents.map { Currency.input($0, "MYR") } ?? ""
                cover = original.coverCents.map { Currency.input($0, "MYR") } ?? ""
                premium = original.premiumCents.map { Currency.input($0, "MYR") } ?? ""
                yearly = original.premiumYearly ?? true
                placed = original.startDate ?? original.updatedAt
                hasDue = original.dueDate != nil
                due = original.dueDate ?? due
            }
            .onChange(of: hasDue) { _, on in
                // A year is what most deposits and premiums run for; it is there to be changed.
                guard on, initialized, original?.dueDate == nil else { return }
                due = Calendar.app.date(byAdding: .year, value: 1, to: group == .fixedDeposit ? placed : Date()) ?? due
            }
            .alert(tr("请检查", "Please check", "Sila semak"), isPresented: planningAlert($error)) { Button("OK") {} } message: { Text(error ?? "") }
        }
    }
    private func optionalCents(_ text: String) throws -> Int? {
        let value: String = text.trimmingCharacters(in: .whitespaces)
        return value.isEmpty ? nil : try nonnegativeCents(value)
    }
    /// The item as the form has it. What belongs to another type is left out.
    private func filled() throws -> NetWorthItem {
        var item = original ?? NetWorthItem(name: "", group: group, cents: 0)
        item.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        item.group = group
        item.cents = try optionalCents(amount) ?? 0
        item.note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        let rateText: String = rate.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        if rateText.isEmpty || !(group.isLiability || group == .fixedDeposit) {
            item.ratePercent = nil
        } else if let value = Double(rateText), value >= 0, value <= 100 {
            item.ratePercent = value
        } else {
            throw reviewError("年利率请填 0 到 100。", "Enter a yearly interest from 0 to 100.", "Masukkan faedah tahunan dari 0 hingga 100.")
        }
        item.monthlyCents = group.isLiability ? try optionalCents(monthly) : nil
        item.coverCents = group == .insurance ? try optionalCents(cover) : nil
        item.premiumCents = group == .insurance ? try optionalCents(premium) : nil
        item.premiumYearly = item.premiumCents == nil ? nil : yearly
        item.startDate = group == .fixedDeposit ? Calendar.app.startOfDay(for: placed) : nil
        item.dueDate = group.hasDueDate && hasDue ? Calendar.app.startOfDay(for: due) : nil
        return item
    }
    private func save() {
        do {
            var item: NetWorthItem = try filled()
            item.updatedAt = Date()
            try item.validate()
            let saved = item
            if saved.dueDate != nil { Task { await RenewalReminders.requestPermissionIfNeeded() } }
            model.perform(key: "networth-editor", postRecurring: false, action: { [original] ledger in
                try ledger.saveNetWorthItem(saved, replacing: original)
            }, completion: { _ in model.showSaved(); dismiss() }, failure: { self.error = $0.localizedDescription })
        } catch { self.error = error.localizedDescription }
    }
    private func delete() {
        guard let original else { return }
        model.perform(key: "networth-editor", postRecurring: false, action: { ledger in
            try ledger.deleteNetWorthItem(original)
        }, completion: { _ in dismiss() }, failure: { self.error = $0.localizedDescription })
    }
}

// MARK: - Cash forecast

struct CashForecastView: View {
    @Environment(\.locale) private var uiLocale
    @EnvironmentObject private var model: LedgerModel
    var body: some View {
        let _ = uiLocale.identifier
        forecastList.navigationDestination(isPresented: $openingAccounts) { BankAccountsPage() }
    }
    @State private var openingAccounts = false
    @ViewBuilder private var forecastList: some View {
        let forecast = model.ledger.cashForecast()
        let monthEnd = Calendar.app.dateInterval(of: .month, for: Date()).map { $0.end.addingTimeInterval(-1) } ?? Date()
        List {
            if model.ledger.bankAccounts.isEmpty {
                IslandEmptyState(title: tr("先添加账户", "Add an account first", "Tambah akaun dahulu"),
                                 message: tr("预测从你在「账户」页记录的余额开始。", "The forecast starts from the balances on the Accounts tab.", "Ramalan bermula daripada baki di tab Akaun."),
                                 mood: .sleepy) {
                    Button(tr("打开账户", "Open accounts", "Buka akaun")) { openingAccounts = true }.yuejiActionButton()
                }
                    .listRowBackground(Color.clear)
            } else {
                Section {
                    let end: String = dateLabel(monthEnd)
                    PageHeadline(title: tr("预计 \(end) 余额", LocalizedPhrase("Expected on \(end)"), "Dijangka pada \(end)"), cents: forecast.end) {
                        if let lowest = forecast.lowest, lowest.balance < 0 {
                            let day: String = dateLabel(lowest.date)
                            Label(tr("约 \(day) 可能透支", LocalizedPhrase("May run short around \(day)"), "Mungkin tidak cukup sekitar \(day)"),
                                  systemImage: "exclamationmark.triangle.fill").labelStyle(.tight)
                                .font(.subheadline).foregroundStyle(IslandPalette.pumpkin)
                        }
                    }
                    .pageRow(top: 12, bottom: 12)
                }.listSectionSpacing(8)
                if forecast.timeline.count > 1 {
                    Section { ForecastChart(forecast: forecast).modifier(ChartHeight(height: 190)).padding(.vertical, 6) }
                }
                Section {
                    PlanningAmountRow(title: tr("目前账户余额", "In your accounts now", "Dalam akaun sekarang"), cents: forecast.start, symbol: "building.columns.fill", symbolTint: IslandPalette.sky)
                    PlanningAmountRow(title: tr("固定消费", "Upcoming bills", "Bil akan datang"), cents: forecast.billTotal, sign: "−", tint: IslandPalette.coral,
                                      symbol: "doc.text.fill", symbolTint: IslandPalette.lagoon)
                    PlanningAmountRow(title: tr("日常消费", "Everyday spending", "Belanja harian"),
                                      cents: forecast.spendingTotal, sign: "−", tint: IslandPalette.coral,
                                      symbol: "cart.fill", symbolTint: IslandPalette.pumpkin,
                                      note: tr("每天 \(money(forecast.dailySpending)) × \(forecast.days) 天", LocalizedPhrase("\(money(forecast.dailySpending)) a day × \(forecast.days) days"), "\(money(forecast.dailySpending)) sehari × \(forecast.days) hari"))
                    PlanningAmountRow(title: tr("预计收入", "Expected income", "Pendapatan dijangka"), cents: forecast.incomeTotal, sign: "+", tint: IslandPalette.mint, symbol: "arrow.down.left")
                }
                if !forecast.bills.isEmpty {
                    Section(tr("本月剩余固定消费", "Bills left this month", "Bil berbaki bulan ini")) {
                        ForEach(forecast.bills) { bill in
                            if let myr = bill.myr {
                                PlanningAmountRow(title: bill.name, cents: myr, symbol: "doc.text.fill", symbolTint: IslandPalette.lagoon, note: dateLabel(bill.date))
                            } else {
                                // No saved exchange rate: its own currency, as it isn't in the forecast.
                                LabeledContent(dateLabel(bill.date) + " · " + bill.name) { Text(Currency.shown(bill.minor, bill.currency)).monospacedDigit() }
                            }
                        }
                    }
                }
                if !forecast.income.isEmpty {
                    Section(tr("预计收入", "Expected income", "Pendapatan dijangka")) {
                        ForEach(forecast.income) { income in
                            PlanningAmountRow(title: income.source, cents: income.cents, tint: IslandPalette.mint, symbol: "arrow.down.left", note: dateLabel(income.date))
                        }
                    }
                }
                Section {
                    EmptyView()
                } footer: {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(tr("日常消费取最近 60 天的平均，不含账单和旅行。最近三个月里至少有两个月记过的收入，才会算进来。", "Everyday spending is your average of the last 60 days, without bills and travel. Income counts once you recorded it in two of the last three months.", "Belanja harian ialah purata 60 hari lepas, tanpa bil dan perjalanan. Pendapatan dikira jika direkod dalam dua daripada tiga bulan lepas.")).foregroundStyle(IslandTheme.quiet)
                        if forecast.unconvertedBills > 0 {
                            Text(tr("\(forecast.unconvertedBills) 项外币固定消费没有汇率，未计入。", LocalizedPhrase("\(forecast.unconvertedBills) foreign-currency bills have no saved rate and aren't counted."), "\(forecast.unconvertedBills) bil mata wang asing tiada kadar dan tidak dikira.")).foregroundStyle(IslandTheme.quiet)
                        }
                        Text(tr("这只是估算，不会改变任何记录。", "This is an estimate and changes no records.", "Ini anggaran dan tidak mengubah sebarang rekod.")).foregroundStyle(IslandTheme.quiet)
                    }
                }
            }
        }
        .yuejiListSurface()
        .navigationTitle(tr("月底现金预测", "Month-end forecast", "Ramalan hujung bulan"))
    }
}

private struct ForecastChart: View {
    let forecast: CashForecast
    @State private var picked: Date?
    private var selected: CashForecast.Day? {
        guard let picked else { return nil }
        for day in forecast.timeline where Calendar.app.isDate(day.date, inSameDayAs: picked) { return day }
        return nil
    }
    var body: some View {
        let belowZero: Bool = (forecast.lowest?.balance ?? 0) < 0
        VStack(alignment: .leading, spacing: 8) {
            if let day = selected {
                ChartReadout(title: dateLabel(day.date), value: money(day.balance))
            } else if let lowest = forecast.lowest {
                ChartReadout(title: tr("最低 · ", "Lowest · ", "Terendah · ") + dateLabel(lowest.date), value: money(lowest.balance))
            }
            Chart {
                ForEach(forecast.timeline) { day in
                    AreaMark(x: .value("Day", day.date, unit: .day), y: .value("Balance", Double(day.balance) / 100))
                        .foregroundStyle(LinearGradient(colors: [IslandTheme.accent.opacity(0.22), IslandTheme.accent.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                    LineMark(x: .value("Day", day.date, unit: .day), y: .value("Balance", Double(day.balance) / 100))
                        .foregroundStyle(IslandTheme.accent)
                        .interpolationMethod(.monotone)
                }
                if belowZero {
                    RuleMark(y: .value("Zero", 0.0)).foregroundStyle(IslandPalette.coral.opacity(0.6)).lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                }
                if let day = selected {
                    RuleMark(x: .value("Day", day.date, unit: .day))
                        .foregroundStyle(Color.secondary.opacity(0.35))
                }
            }
            .chartXAxis { DayAxisMarks.marks(forecast.timeline.map(\.date)) }
            .chartXSelection(value: $picked)
            .chartReveal()
            .accessibilityLabel(tr("余额走势", "Balance trend", "Arah baki"))
        }
    }
}

// MARK: - Tax relief

/// One colour per group, so the reliefs read as four clear groups on every screen.
private func taxReliefThemeColor(_ theme: TaxRelief.Theme) -> Color {
    switch theme {
    case .health: return IslandPalette.coral
    case .education: return IslandPalette.lavender
    case .lifestyle: return IslandPalette.leaf
    case .savings: return IslandPalette.sky
    }
}

private func taxReliefColor(_ line: TaxReliefLine) -> Color {
    guard let limit = line.limit, limit > 0 else { return IslandPalette.pebble }
    return line.recorded >= limit ? IslandPalette.mint : IslandTheme.accent
}

struct TaxReliefView: View {
    @Environment(\.locale) private var uiLocale
    @EnvironmentObject private var model: LedgerModel
    @AppStorage("taxRelief.dismissedSuggestions") private var dismissedText = ""
    @State private var year = Calendar.app.component(.year, from: Date())
    @State private var adding: TaxReliefClaimDraft?
    @State private var addingAll: TaxReliefAddAllRequest?
    @State private var lastAdded: [String] = []
    @State private var toggledGroups: Set<String> = []
    @State private var error: String?
    @State private var exported: ExportedFile?
    @ObservedObject private var scan = TaxReliefScan.shared
    @AppStorage(TaxFilingReminders.enabledKey) private var filingReminders = false
    private var years: ClosedRange<Int> { 2025...max(2026, Calendar.app.component(.year, from: Date())) }
    private var dismissed: Set<String> { Set(dismissedText.split(separator: ",").map(String.init)) }
    var body: some View {
        let _ = uiLocale.identifier
        let summary = model.ledger.taxReliefSummary(year: year)
        let suggestions = model.ledger.taxReliefSuggestions(year: year, dismissed: dismissed, ai: scan.verdicts)
        let groups = TaxReliefSuggestionGroup.make(suggestions)
        let used = summary.filter { $0.recorded > 0 }.count
        let cacheKey: String = "tax|" + String(year) + "|" + String(scan.verdicts.count) + "|" + dismissedText
        let payments: Int = DerivedCache.shared.value("taxPayments|" + String(year), revision: model.ledgerRevision) {
            model.ledger.taxReliefPaymentCount(year: year)
        }
        let waiting: Int = DerivedCache.shared.value("taxWaiting|" + cacheKey, revision: model.ledgerRevision) {
            model.ledger.taxReliefAICandidates(year: year, dismissed: dismissed, answered: Set(scan.verdicts.keys)).count
        }
        let estimate = TaxEstimateStore.load(year: year).map { model.ledger.taxEstimate(year: year, inputs: $0) }
        List {
            Section {
                YearPicker(year: year, years: years, kind: "YA") { year = $0 }.pageRow(top: 3, bottom: 8)
                let claimedTotal: Int = summary.reduce(0) { $0 + $1.claimable }
                PageHeadline(title: tr("可申报合计", "Claimable so far", "Boleh dituntut setakat ini"), cents: claimedTotal) {
                    Text(tr("\(summary.count) 个项目中 \(used) 个已有记录", LocalizedPhrase("\(used) of \(summary.count) reliefs have records"), "\(used) daripada \(summary.count) pelepasan ada rekod"))
                        .font(.footnote).foregroundStyle(IslandTheme.quiet)
                }
                .pageRow(top: 4, bottom: 12)
            }.listSectionSpacing(8)
            Section {
                NavigationLink { TaxEstimateView(year: year) } label: {
                    let known: TaxEstimate? = estimate.flatMap { $0.income > 0 ? $0 : nil }
                    IslandRowLabel(title: tr("税务估算", "Tax estimate", "Anggaran cukai"), symbol: "percent", color: IslandPalette.leaf,
                                   value: known.map { ($0.balance > 0 ? tr("还需缴 ", "To pay ", "Perlu bayar ") : tr("退税 ", "Refund ", "Bayaran balik ")) + money(abs($0.balance)) },
                                   alert: (known?.balance ?? 0) > 0)
                }
            } footer: {
                Text(tr("上限参考已公布的 YA2025／YA2026 指南，报税前请到 hasil.gov.my 核对。点进项目可修改。", "Limits follow the published YA2025 and YA2026 guides. Check hasil.gov.my before filing; open an item to change its limit.", "Had mengikut panduan TT2025 dan TT2026 yang diterbitkan. Semak hasil.gov.my sebelum memfail; buka item untuk mengubah had.")).foregroundStyle(IslandTheme.quiet)
            }
            if !lastAdded.isEmpty {
                Section {
                    Button { undoAdded() } label: {
                        Label(tr("撤销刚才添加的 \(lastAdded.count) 项", LocalizedPhrase("Undo adding \(lastAdded.count) items"), "Buat asal \(lastAdded.count) item yang ditambah"),
                              systemImage: "arrow.uturn.backward")
                    }
                }
            }
            Section {
                if scan.running {
                    VStack(alignment: .leading, spacing: 8) {
                        ProgressView(value: Double(scan.checked), total: Double(max(scan.total, 1)))
                        HStack {
                            Text(tr("本机 AI 正在检查 \(scan.checked)/\(scan.total)", LocalizedPhrase("On-device AI checking \(scan.checked) of \(scan.total)"), "AI pada peranti menyemak \(scan.checked) daripada \(scan.total)"))
                                .font(.footnote).foregroundStyle(IslandTheme.quiet)
                            Spacer()
                            Button(tr("停止", "Stop", "Henti")) { scan.cancel() }.buttonStyle(.borderless)
                        }
                    }
                } else if waiting == 0 {
                    IslandRowLabel(title: tr("\(payments) 笔账目已全部检查", LocalizedPhrase("All \(payments) payments checked"), "Semua \(payments) bayaran telah disemak"),
                                   symbol: "checkmark.seal.fill", color: IslandPalette.mint)
                } else if YueJiAI.appleModelReady {
                    Button { scan.start(ledger: model.ledger, year: year, dismissed: dismissed) } label: {
                        IslandRowLabel(title: tr("用本机 AI 检查其余 \(waiting) 笔", LocalizedPhrase("Check the other \(waiting) with on-device AI"), "Semak \(waiting) lagi dengan AI pada peranti"),
                                       symbol: "sparkles", color: IslandPalette.leaf).rowInk()
                    }
                } else {
                    Text(tr("有 \(waiting) 笔规则判断不了。", LocalizedPhrase("\(waiting) payments can't be placed by the rules."), "\(waiting) bayaran tidak dapat ditentukan oleh peraturan.") + " " + YueJiAI.availabilityText)
                        .font(.footnote).foregroundStyle(IslandTheme.quiet)
                }
                if let message = scan.message { Text(message).font(.footnote).foregroundStyle(IslandTheme.quiet) }
            } footer: {
                Text(tr("先按规则检查，判断不了的才由 iPhone 上的 AI 阅读。不会上传。", "Rules check each payment first; the AI on your iPhone reads only what they can't place. Nothing is uploaded.", "Peraturan menyemak setiap bayaran dahulu; AI pada iPhone hanya membaca yang tidak dapat ditentukan. Tiada yang dimuat naik.")).foregroundStyle(IslandTheme.quiet)
            }
            if !suggestions.isEmpty {
                Section {
                    Button { addingAll = request(for: nil, suggestions) } label: {
                        IslandRowLabel(title: tr("全部添加", "Add all", "Tambah semua"), symbol: "checkmark", color: IslandPalette.mint,
                                       value: money(suggestions.reduce(0) { $0 + $1.cents })).rowInk()
                    }
                    ForEach(groups) { group in
                        DisclosureGroup(isExpanded: expansion(group)) {
                            ForEach(group.suggestions) { suggestion in
                                TaxReliefSuggestionRow(suggestion: suggestion) {
                                    adding = TaxReliefClaimDraft(suggestion: suggestion)
                                } dismiss: {
                                    dismissedText = dismissed.union([suggestion.id]).sorted().joined(separator: ",")
                                }
                            }
                        } label: {
                            TaxReliefSuggestionGroupRow(group: group, room: model.ledger.taxReliefRoom(group.category, year: year)) {
                                addingAll = request(for: group.category, group.suggestions)
                            }
                        }
                        // Its row holds a button of its own, which only the system's style leaves tappable.
                        .disclosureGroupStyle(.automatic).tint(Color(uiColor: .tertiaryLabel))
                    }
                } header: {
                    Text(tr("可能可以申报 · \(suggestions.count) 笔", LocalizedPhrase("Might qualify · \(suggestions.count)"), "Mungkin layak · \(suggestions.count)")).foregroundStyle(IslandTheme.quiet)
                } footer: {
                    Text(tr("根据商户、物品和你以前的申报找出来。不符合的按叉号；报税前请核对收据。", "Found from the shop, the items and your earlier claims. Tap the cross on one that doesn't count, and check your receipts before filing.", "Dicari melalui kedai, item dan tuntutan anda dahulu. Ketik pangkah jika tidak layak, dan semak resit sebelum memfailkan.")).foregroundStyle(IslandTheme.quiet)
                }
            }
            ForEach(TaxRelief.Theme.allCases) { theme in
                let lines = summary.filter { $0.category.theme == theme }
                if !lines.isEmpty {
                    Section(theme.label) {
                        ForEach(lines) { line in
                            NavigationLink { TaxReliefCategoryView(categoryID: line.category.id, year: year) } label: { TaxReliefLineRow(line: line) }
                        }
                    }
                }
            }
            Section {
                Toggle(tr("提醒我报税", "Remind me to file", "Ingatkan saya memfail"), isOn: $filingReminders)
            } footer: {
                Text(tr("3 月 1 日 e-Filing 开放时，以及 5 月 1 日（BE 表格 e-Filing 5 月 15 日截止前）提醒。有生意收入的 B 表格截止日较晚。", "On 1 March when e-Filing opens, and on 1 May before Form BE e-Filing closes on 15 May. Form B, for business income, is due later.", "Pada 1 Mac apabila e-Filing dibuka, dan 1 Mei sebelum e-Filing Borang BE tutup pada 15 Mei. Borang B untuk pendapatan perniagaan perlu kemudian.")).foregroundStyle(IslandTheme.quiet)
            }
            Section {
                EmptyView()
            } footer: {
                Text(tr("个人、配偶、子女及残障等身份类减免在报税表中直接填写，这里不记录。", "Status reliefs for yourself, your spouse, children and disability go straight on the tax form and aren't tracked here.", "Pelepasan status untuk diri, pasangan, anak dan OKU diisi terus dalam borang cukai dan tidak dijejak di sini.")).foregroundStyle(IslandTheme.quiet)
            }
        }
        .yuejiListSurface()
        .navigationTitle(tr("扣税整理", "Tax relief", "Pelepasan cukai"))
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Menu {
                    ShareLink(item: model.ledger.taxReliefReport(year: year)) {
                        Label(tr("分享文字摘要", "Share text summary", "Kongsi ringkasan teks"), systemImage: "text.alignleft")
                    }
                    Button { exportPDF(estimate: estimate) } label: {
                        Label(tr("导出 PDF（含收据）", "Export PDF with receipts", "Eksport PDF dengan resit"), systemImage: "doc.richtext")
                    }
                } label: { Image(systemName: "square.and.arrow.up") }
                    .accessibilityLabel(tr("分享或导出", "Share or export", "Kongsi atau eksport"))
                Button { adding = TaxReliefClaimDraft(category: "lifestyle", year: year) } label: { Image(systemName: "plus") }
                    .accessibilityLabel(tr("添加项目", "Add item", "Tambah item"))
            }
        }
        .sheet(item: $adding) { draft in TaxReliefClaimEditor(original: nil, draft: draft).ledgerFeedback(modal: true) }
        .confirmationDialog(tr("添加这些扣税项目？", "Add these relief items?", "Tambah item pelepasan ini?"),
                            isPresented: Binding(get: { addingAll != nil }, set: { if !$0 { addingAll = nil } }),
                            titleVisibility: .visible, presenting: addingAll) { request in
            Button(tr("添加 \(request.count) 项", LocalizedPhrase("Add \(request.count) items"), "Tambah \(request.count) item")) { addAll(request.category) }
        } message: { request in
            Text(request.message)
        }
        .alert(tr("请检查", "Please check", "Sila semak"), isPresented: planningAlert($error)) { Button("OK") {} } message: { Text(error ?? "") }
        .onChange(of: year) { _, _ in lastAdded = []; toggledGroups = [] }
        .onChange(of: filingReminders) { _, on in
            Task {
                if on { await RenewalReminders.requestPermissionIfNeeded() }
                await TaxFilingReminders.sync(enabled: on)
            }
        }
        .sheet(item: $exported) { file in ActivityShareSheet(items: [file.url]) }
        .task(id: year) {
            // Checking every payment needs no tap when the on-device model is ready; answers are kept, so this is quick next time.
            if YueJiAI.appleModelReady { scan.start(ledger: model.ledger, year: year, dismissed: dismissed, quiet: true) }
            await TaxFilingReminders.sync(enabled: filingReminders)
        }
    }
    private func exportPDF(estimate: TaxEstimate?) {
        do { exported = ExportedFile(url: try TaxReliefPDF.make(ledger: model.ledger, year: year, estimate: estimate)) }
        catch { self.error = error.localizedDescription }
    }
    /// Small groups start open and large ones closed; a tap flips it.
    private func expansion(_ group: TaxReliefSuggestionGroup) -> Binding<Bool> {
        let opensByDefault = group.suggestions.count <= 5
        return Binding(get: { opensByDefault != toggledGroups.contains(group.id) }, set: { open in
            var next = toggledGroups
            if open == opensByDefault { next.remove(group.id) } else { next.insert(group.id) }
            toggledGroups = next
        })
    }
    private func request(for category: String?, _ list: [TaxReliefSuggestion]) -> TaxReliefAddAllRequest {
        TaxReliefAddAllRequest(category: category, count: list.count, cents: list.reduce(0) { $0 + $1.cents },
                               gain: model.ledger.taxReliefGain(list, year: year))
    }
    private func addAll(_ category: String?) {
        let selectedYear = self.year, hidden = self.dismissed, answers = scan.verdicts
        model.perform(key: "tax-claim-all", postRecurring: false, action: { ledger in
            try ledger.addTaxReliefSuggestions(year: selectedYear, dismissed: hidden, category: category, ai: answers)
        }, completion: { ids in
            lastAdded = ids
            model.showSaved(message: tr("已添加 \(ids.count) 项", LocalizedPhrase("Added \(ids.count) items"), "\(ids.count) item ditambah"))
        }, failure: { error = $0.localizedDescription })
    }
    private func undoAdded() {
        let ids = Set(lastAdded)
        model.perform(key: "tax-claim-all", postRecurring: false, action: { ledger in
            ledger.removeTaxReliefClaims(ids: ids)
        }, completion: { _ in lastAdded = [] }, failure: { error = $0.localizedDescription })
    }
}

/// Reads every payment the rules can't place with Apple's on-device model, a few at a time. Answers are kept per wording
/// on this iPhone, so each payment is only asked about once; nothing is uploaded.
@MainActor final class TaxReliefScan: ObservableObject {
    /// Asks the model about a batch of payments with the relief ids on offer. Each answer is a relief id, "" for none,
    /// or nil for a payment it left out.
    typealias Ask = ([String], [String]) async throws -> [String?]
    static let shared = TaxReliefScan()
    static let batchSize = 8
    private static let key = "taxRelief.aiVerdicts.v1"
    private let defaults: UserDefaults
    private let ask: Ask
    /// `TaxRelief.fingerprint` → relief id, or "" for none.
    @Published private(set) var verdicts: [String: String]
    @Published private(set) var running = false
    @Published private(set) var checked = 0
    @Published private(set) var total = 0
    @Published private(set) var message: String?
    private var task: Task<Void, Never>?
    /// Changes with every start and stop, so a check that was stopped cannot reset the state of the next one.
    private var generation = 0

    init(defaults: UserDefaults = .standard, ask: @escaping Ask = { try await YueJiAI.taxReliefs($0, reliefs: $1) }) {
        self.defaults = defaults
        self.ask = ask
        verdicts = defaults.dictionary(forKey: TaxReliefScan.key) as? [String: String] ?? [:]
    }

    func start(ledger: Ledger, year: Int, dismissed: Set<String>, quiet: Bool = false) {
        guard !running else { return }
        let candidates = ledger.taxReliefAICandidates(year: year, dismissed: dismissed, answered: Set(verdicts.keys))
        let reliefs = TaxRelief.categories.map(\.id).filter { TaxRelief.aiGuide[$0] != nil && ledger.taxReliefLimit($0, year: year) != nil }
        start(candidates, reliefs: reliefs, quiet: quiet)
    }
    func start(_ candidates: [TaxReliefAICandidate], reliefs: [String], quiet: Bool) {
        guard !running, !candidates.isEmpty, !reliefs.isEmpty else { return }
        running = true; checked = 0; total = candidates.count; message = nil
        generation += 1
        let current = generation
        task = Task { [weak self] in await self?.run(candidates, reliefs: reliefs, quiet: quiet, generation: current) }
    }
    /// Waits until the check in progress ends.
    func finished() async { await task?.value }
    func cancel() {
        generation += 1
        task?.cancel(); task = nil
        running = false
    }

    private func run(_ candidates: [TaxReliefAICandidate], reliefs: [String], quiet: Bool, generation current: Int) async {
        var index = 0
        while index < candidates.count, !Task.isCancelled {
            let batch = Array(candidates[index..<min(index + Self.batchSize, candidates.count)])
            do {
                let answers = try await ask(batch.map(\.prompt), reliefs)
                guard !Task.isCancelled, generation == current else { return }
                if verdicts.count > 5000 { verdicts.removeAll() }
                // A payment the model left out stays unanswered, so the next check asks about it again.
                for (candidate, answer) in zip(batch, answers) {
                    if let answer { verdicts[candidate.fingerprint] = answer }
                }
                defaults.set(verdicts, forKey: TaxReliefScan.key)
            } catch {
                guard !Task.isCancelled, generation == current else { return }
                if !quiet { message = error.localizedDescription }
                break
            }
            index += batch.count
            checked = index
        }
        guard generation == current else { return }
        running = false
        task = nil
    }
}

/// The estimate's inputs, kept on this iPhone per account (ledger folder) and year, and carried in backups.
@MainActor enum TaxEstimateStore {
    private static func key(_ year: Int) -> String {
        TaxEstimateKeys.key(year: year, folder: LocalStore.shared.folder.lastPathComponent)
    }
    /// Inputs saved by 1.70 to 1.72 were kept per cloud account.
    private static func legacyKey(_ year: Int) -> String {
        "taxEstimate.v1." + (CloudAccount.shared.researchHistoryScope ?? "local") + "." + String(year)
    }
    static func load(year: Int) -> TaxEstimateInputs? {
        let defaults = UserDefaults.standard
        guard let data = defaults.data(forKey: key(year)) ?? defaults.data(forKey: legacyKey(year)) else { return nil }
        return try? JSONDecoder().decode(TaxEstimateInputs.self, from: data)
    }
    static func save(_ inputs: TaxEstimateInputs, year: Int) {
        if let data = try? JSONEncoder().encode(inputs) { UserDefaults.standard.set(data, forKey: key(year)) }
    }
}

private struct TaxEstimateView: View {
    @Environment(\.locale) private var uiLocale
    @EnvironmentObject private var model: LedgerModel
    let year: Int
    @State private var income = ""
    @State private var pcb = ""
    @State private var epf = ""
    @State private var socso = ""
    @State private var spouse = false
    @State private var children = 0
    @State private var studying = 0
    @State private var other = ""
    @State private var loaded = false
    private var inputs: TaxEstimateInputs {
        var value = TaxEstimateInputs()
        value.income = amount(income); value.pcb = amount(pcb); value.epf = amount(epf); value.socso = amount(socso)
        value.spouse = spouse; value.children = children; value.studyingChildren = studying; value.other = amount(other)
        return value
    }
    var body: some View {
        let _ = uiLocale.identifier
        let estimate = model.ledger.taxEstimate(year: year, inputs: inputs)
        let recorded = model.ledger.recordedTaxableIncome(year: year)
        Form {
            Section {
                PageHeadline(title: estimate.balance > 0 ? tr("还需缴税", "Still to pay", "Perlu dibayar") : tr("预计退税", "Expected refund", "Jangkaan bayaran balik"),
                             cents: abs(estimate.balance)) {
                    if amount(income) == 0 {
                        Text(tr("填上全年收入，就会算出来。", "Fill in the year's income to work it out.", "Isi pendapatan setahun untuk mengiranya.")).font(.subheadline).foregroundStyle(IslandTheme.quiet)
                    } else {
                        Text(tr("税额 ", "Tax ", "Cukai ") + money(estimate.tax) + " · " + tr("已扣 PCB ", "PCB paid ", "PCB dibayar ") + money(estimate.pcb))
                            .font(.subheadline).monospacedDigit().foregroundStyle(IslandTheme.quiet)
                    }
                }
                .pageRow(top: 12, bottom: 12)
            }.listSectionSpacing(8)
            Section {
                amountField(tr("全年总收入（扣公积金前）", "Gross income for the year (before EPF)", "Pendapatan kasar setahun (sebelum KWSP)"), text: $income)
                if recorded > 0 {
                    Button(tr("用已记录的收入填写（到手 \(money(recorded))）", LocalizedPhrase("Fill from recorded income (\(money(recorded)) take-home)"), "Isi daripada pendapatan direkod (\(money(recorded)) bersih)")) {
                        // Take-home pay is what is left after EPF, SOCSO and PCB, so they are added back.
                        income = Currency.input(recorded + amount(epf) + amount(socso) + amount(pcb), "MYR")
                    }
                }
                amountField(tr("已扣月税（PCB）", "Tax already deducted (PCB)", "Cukai sudah dipotong (PCB)"), text: $pcb)
                amountField(tr("工资扣的公积金（EPF）", "EPF from salary", "KWSP daripada gaji"), text: $epf)
                if amount(income) > 0 && epf.isEmpty {
                    Button(tr("按 11% 估算公积金", "Estimate EPF at 11%", "Anggar KWSP pada 11%")) { epf = Currency.input(amount(income) * 11 / 100, "MYR") }
                }
                amountField(tr("工资扣的 SOCSO 与 EIS", "SOCSO and EIS from salary", "PERKESO dan SIP daripada gaji"), text: $socso)
            } header: {
                Text(tr("收入（EA 表格）", "Income (EA form)", "Pendapatan (Borang EA)")).foregroundStyle(IslandTheme.quiet)
            } footer: {
                Text(tr("月记里的收入是到账金额；总收入、PCB、EPF 和 SOCSO 可在 EA 表格或工资单上找到。", "Income in YueJi is what reached your bank. Gross income, PCB, EPF and SOCSO are on your EA form or payslips.", "Pendapatan dalam YueJi ialah amaun yang masuk ke bank. Pendapatan kasar, PCB, KWSP dan PERKESO ada pada Borang EA atau slip gaji.")).foregroundStyle(IslandTheme.quiet)
            }
            Section(tr("家庭", "Family", "Keluarga")) {
                Toggle(tr("配偶没有收入（RM4,000）", "Spouse with no income (RM4,000)", "Pasangan tanpa pendapatan (RM4,000)"), isOn: $spouse)
                Stepper(tr("18 岁以下子女：\(children)", LocalizedPhrase("Children under 18: \(children)"), "Anak bawah 18: \(children)"), value: $children, in: 0...20)
                Stepper(tr("18 岁以上读大专或大学的子女：\(studying)", LocalizedPhrase("Children 18+ in a diploma or degree: \(studying)"), "Anak 18+ di diploma atau ijazah: \(studying)"), value: $studying, in: 0...20)
                amountField(tr("其他减免，例如残障", "Other reliefs, for example disability", "Pelepasan lain, contohnya OKU"), text: $other)
            }
            Section {
                row(tr("收入", "Income", "Pendapatan"), estimate.income)
                row(tr("减免合计", "Total reliefs", "Jumlah pelepasan"), -estimate.reliefs)
                row(tr("应课税收入", "Chargeable income", "Pendapatan bercukai"), estimate.chargeable)
                row(tr("税额", "Tax", "Cukai"), estimate.tax)
                if estimate.rebate > 0 { row(tr("回扣", "Rebate", "Rebat"), -estimate.rebate) }
                row(tr("已扣 PCB", "PCB paid", "PCB dibayar"), -estimate.pcb)
            } header: {
                Text(tr("估算", "Estimate", "Anggaran")).foregroundStyle(IslandTheme.quiet)
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    if estimate.savedByTracked > 0 {
                        Text(tr("月记里记录的扣税项目为你少缴 \(money(estimate.savedByTracked))。", LocalizedPhrase("The reliefs recorded in YueJi cut your tax by \(money(estimate.savedByTracked))."), "Pelepasan yang direkod dalam YueJi mengurangkan cukai sebanyak \(money(estimate.savedByTracked)).")).foregroundStyle(IslandTheme.quiet)
                    }
                    if estimate.marginalRate > 0 {
                        Text(tr("现在每多申报 RM100，约少缴 RM\(estimate.marginalRate)。", LocalizedPhrase("Each extra RM100 of relief now saves about RM\(estimate.marginalRate)."), "Setiap RM100 pelepasan tambahan kini menjimatkan kira-kira RM\(estimate.marginalRate).")).foregroundStyle(IslandTheme.quiet)
                    }
                    Text(tr("按 YA2023 起的居民税率估算，已含 RM9,000 个人减免；并非 LHDN 的正式计算，以 e-Filing 为准。", "Estimated with resident rates from YA2023, including the RM9,000 individual relief. Not LHDN's calculation; e-Filing has the final figure.", "Dianggar dengan kadar pemastautin dari TT2023, termasuk pelepasan individu RM9,000. Bukan pengiraan LHDN; e-Filing memberi angka akhir.")).foregroundStyle(IslandTheme.quiet)
                }
            }
        }
        .yuejiListSurface().numberPadBar()
        .navigationTitle(tr("税务估算", "Tax estimate", "Anggaran cukai"))
        .onAppear { load() }
        .onChange(of: inputs) { _, value in if loaded { TaxEstimateStore.save(value, year: year) } }
    }
    private func amount(_ text: String) -> Int { (try? toCents(text)) ?? 0 }
    private func amountField(_ title: String, text: Binding<String>) -> some View {
        HStack {
            Text(title)
            Spacer(minLength: 8)
            TextField("0.00", text: text).keyboardType(.decimalPad).multilineTextAlignment(.trailing).monospacedDigit().frame(maxWidth: 130)
        }
    }
    private func row(_ title: String, _ cents: Int) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(money(cents)).monospacedDigit().foregroundStyle(IslandTheme.quiet)
        }
    }
    private func load() {
        guard !loaded else { return }
        if let saved = TaxEstimateStore.load(year: year) {
            func text(_ cents: Int) -> String { cents > 0 ? Currency.input(cents, "MYR") : "" }
            income = text(saved.income); pcb = text(saved.pcb); epf = text(saved.epf); socso = text(saved.socso)
            spouse = saved.spouse; children = saved.children; studying = saved.studyingChildren; other = text(saved.other)
        }
        loaded = true
    }
}

/// Receipt photos for relief claims, one per claim, kept in the app's own storage on this iPhone.
enum TaxReceiptStore {
    /// The folder beside the automatic backups that keeps a copy of every receipt photo.
    static let backupFolderName = "YueJi-receipts"
    static var directory: URL { folder }
    private static var folder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("TaxReceipts", isDirectory: true)
    }
    private static func url(for claimID: String) -> URL {
        folder.appendingPathComponent(String(claimID.filter { $0.isLetter || $0.isNumber || $0 == "-" }.prefix(100)) + ".jpg")
    }
    static func has(_ claimID: String) -> Bool { FileManager.default.fileExists(atPath: url(for: claimID).path) }
    static func image(for claimID: String) -> UIImage? { UIImage(contentsOfFile: url(for: claimID).path) }
    static func save(_ image: UIImage, for claimID: String) throws {
        // Long side at most 1,800 pixels keeps the text readable and the yearly PDF small.
        let longest = max(image.size.width, image.size.height, 1)
        let scale = min(1, 1800 / longest)
        let size = CGSize(width: (image.size.width * scale).rounded(), height: (image.size.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat(); format.scale = 1; format.opaque = true
        let resized = UIGraphicsImageRenderer(size: size, format: format).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        guard let data = resized.jpegData(compressionQuality: 0.72) else { throw LedgerError.invalid("Unable to save receipt image") }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try data.write(to: url(for: claimID), options: [.atomic, .completeFileProtection])
    }
    static func remove(_ claimID: String) { try? FileManager.default.removeItem(at: url(for: claimID)) }
}

/// The year's reliefs as a PDF to keep or hand to an agent: the summary, every claim, the estimate, then one page per receipt.
enum TaxReliefPDF {
    static func make(ledger: Ledger, year: Int, estimate: TaxEstimate?) throws -> URL {
        let page = CGRect(x: 0, y: 0, width: 595.2, height: 841.8)
        let margin: CGFloat = 48
        let width = page.width - margin * 2
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("YueJi-Tax-Relief-YA" + String(year) + ".pdf")
        let summary = ledger.taxReliefSummary(year: year)
        let claims = ledger.taxReliefClaims(year: year)
        try UIGraphicsPDFRenderer(bounds: page).writePDF(to: url) { context in
            var y = margin
            func write(_ text: String, size: CGFloat = 11, weight: UIFont.Weight = .regular, color: UIColor = .black, indent: CGFloat = 0, after: CGFloat = 4) {
                let string = NSAttributedString(string: text, attributes: [.font: UIFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color])
                let box = CGSize(width: width - indent, height: .greatestFiniteMagnitude)
                let height = ceil(string.boundingRect(with: box, options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil).height)
                if y + height > page.height - margin { context.beginPage(); y = margin }
                string.draw(with: CGRect(x: margin + indent, y: y, width: width - indent, height: height), options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
                y += height + after
            }
            context.beginPage()
            write(tr("月记 · YA \(year) 扣税整理", LocalizedPhrase("YueJi · Tax relief for YA \(year)"), "YueJi · Pelepasan cukai TT \(year)"), size: 20, weight: .bold, after: 6)
            write(tr("生成于 ", "Made on ", "Dibuat pada ") + Date().appFormatted(date: .long, time: .shortened), size: 10, color: .darkGray, after: 14)
            for line in summary where line.recorded > 0 {
                write(line.category.name + "   " + money(line.claimable) + (line.limit.map { " / " + money($0) } ?? ""), size: 13, weight: .semibold, after: 3)
                for claim in claims where claim.category == line.category.id || TaxRelief.category(claim.category)?.parent == line.category.id {
                    let part = claim.category == line.category.id ? "" : TaxRelief.name(claim.category) + ": "
                    let receipt: String = TaxReceiptStore.has(claim.id) ? tr(" · 有收据", " · receipt attached", " · resit dilampirkan") : ""
                    let invoice: String = claim.eInvoice.flatMap(EInvoice.parse).map { " · e-Invoice " + $0.documentID } ?? ""
                    let day: String = claim.date.appFormatted(date: .numeric, time: .omitted)
                    write("\(day)   \(part)\(claim.title)   \(money(claim.cents))\(receipt)\(invoice)", size: 10, color: .darkGray, indent: 12, after: 2)
                }
                y += 8
            }
            write(tr("可申报合计", "Claimable total", "Jumlah boleh dituntut") + ": " + money(ledger.taxReliefTotal(year: year)), size: 14, weight: .bold, after: 12)
            if let estimate, estimate.income > 0 {
                write(tr("税务估算", "Tax estimate", "Anggaran cukai"), size: 13, weight: .semibold, after: 3)
                for (label, cents) in [(tr("收入", "Income", "Pendapatan"), estimate.income), (tr("减免合计", "Total reliefs", "Jumlah pelepasan"), estimate.reliefs),
                                       (tr("应课税收入", "Chargeable income", "Pendapatan bercukai"), estimate.chargeable), (tr("应缴税", "Tax payable", "Cukai perlu dibayar"), estimate.payable),
                                       (tr("已扣 PCB", "PCB paid", "PCB dibayar"), estimate.pcb)] {
                    write(label + ": " + money(cents), size: 10, indent: 12, after: 2)
                }
                write((estimate.balance > 0 ? tr("还需缴税", "Still to pay", "Perlu dibayar") : tr("预计退税", "Expected refund", "Jangkaan bayaran balik")) + ": " + money(abs(estimate.balance)),
                      size: 11, weight: .semibold, indent: 12, after: 12)
            }
            write(tr("仅供整理参考，请以 LHDN 公布为准并保留收据七年。", "For your own records. Check LHDN's rules and keep receipts for seven years.", "Untuk rekod sendiri. Semak peraturan LHDN dan simpan resit selama tujuh tahun."), size: 9, color: .darkGray)
            for claim in claims {
                guard let image = TaxReceiptStore.image(for: claim.id) else { continue }
                context.beginPage(); y = margin
                write(claim.title + " · " + money(claim.cents) + " · " + claim.date.appFormatted(date: .abbreviated, time: .omitted), size: 12, weight: .semibold, after: 8)
                let area = CGSize(width: width, height: page.height - margin - y)
                let scale = min(area.width / max(image.size.width, 1), area.height / max(image.size.height, 1), 1)
                image.draw(in: CGRect(x: margin, y: y, width: image.size.width * scale, height: image.size.height * scale))
            }
        }
        return url
    }
}

/// Reads one QR code with the camera and hands back its text.
private struct QRCodeScanner: UIViewControllerRepresentable {
    let found: (String) -> Void
    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(recognizedDataTypes: [.barcode(symbologies: [.qr])], qualityLevel: .balanced,
                                                recognizesMultipleItems: false, isHighFrameRateTrackingEnabled: false, isHighlightingEnabled: true)
        scanner.delegate = context.coordinator
        return scanner
    }
    func updateUIViewController(_ scanner: DataScannerViewController, context: Context) {
        if !scanner.isScanning { try? scanner.startScanning() }
    }
    func makeCoordinator() -> Coordinator { Coordinator(found: found) }
    @MainActor final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let found: (String) -> Void
        private var done = false
        init(found: @escaping (String) -> Void) { self.found = found }
        func dataScanner(_ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]) {
            guard !done else { return }
            for item in addedItems {
                if case .barcode(let code) = item, let text = code.payloadStringValue {
                    done = true
                    dataScanner.stopScanning()
                    found(text)
                    return
                }
            }
        }
    }
}

private struct ExportedFile: Identifiable {
    let id = UUID()
    let url: URL
}

/// The system share sheet, for sheets that build what to share only when asked.
struct ActivityShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController { UIActivityViewController(activityItems: items, applicationActivities: nil) }
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

private struct TaxReliefAddAllRequest: Identifiable {
    let id = UUID()
    let category: String?
    let count: Int
    let cents: Int
    /// How much the claimable total rises; less than `cents` when a limit is reached.
    let gain: Int
    var message: String {
        if gain >= cents {
            return tr("共 \(money(cents))，可申报金额增加 \(money(gain))。请保留收据。", LocalizedPhrase("\(money(cents)) in total; your claimable relief rises by \(money(gain)). Keep the receipts."), "Jumlah \(money(cents)); pelepasan boleh dituntut naik \(money(gain)). Simpan resit.")
        }
        return tr("共 \(money(cents))，但因上限只增加 \(money(gain))。超出上限的部分也会记下，不会多减税。请保留收据。", LocalizedPhrase("\(money(cents)) in total, but limits mean your claimable relief rises by only \(money(gain)). The rest is still recorded. Keep the receipts."), "Jumlah \(money(cents)), tetapi had menyebabkan pelepasan hanya naik \(money(gain)). Bakinya tetap direkod. Simpan resit.")
    }
}

private struct TaxReliefSuggestionGroupRow: View {
    let group: TaxReliefSuggestionGroup
    let room: Int?
    let addAll: () -> Void
    var body: some View {
        let category = TaxRelief.category(group.category)
        HStack(spacing: 12) {
            RecordRow(symbol: category?.symbol ?? "doc.text", color: taxReliefThemeColor(TaxRelief.theme(of: category?.parent ?? group.category)), title: TaxRelief.name(group.category)) {
                Text(money(group.cents))
            } details: {
                Text(detail).font(.footnote).foregroundStyle(room == 0 ? IslandPalette.mint : IslandTheme.quiet)
            }
            Button(action: addAll) { Image(systemName: "plus.circle.fill").font(.title3).foregroundStyle(IslandTheme.accent) }
                .buttonStyle(.borderless)
                .accessibilityLabel(tr("全部添加到这一项", "Add all to this relief", "Tambah semua ke pelepasan ini"))
        }
    }
    private var detail: String {
        let count = group.suggestions.count
        let payments = count == 1 ? tr("1 笔", "1 payment", "1 bayaran") : tr("\(count) 笔", LocalizedPhrase("\(count) payments"), "\(count) bayaran")
        guard let room else { return payments }
        if room == 0 { return payments + " · " + tr("已达上限", "Limit reached", "Had dicapai") }
        return payments + " · " + tr("还可申报 \(money(room))", LocalizedPhrase("\(money(room)) left"), "Baki \(money(room))")
    }
}

private struct TaxReliefLineRow: View {
    let line: TaxReliefLine
    var body: some View {
        let full: Bool = line.limit.map { line.recorded >= $0 } == true
        RecordRow(symbol: line.category.symbol, color: taxReliefThemeColor(line.category.theme), title: line.category.name) {
            Text(money(line.claimable)).foregroundStyle(line.recorded > 0 ? Color.primary : IslandTheme.quiet)
        } details: {
            if let limit = line.limit {
                if limit > 0 { ThinMeter(value: Double(line.claimable) / Double(limit), tint: taxReliefColor(line)).padding(.top, 1) }
                HStack(spacing: 6) {
                    Text(tr("上限", "Limit", "Had") + " " + money(limit)).monospacedDigit().foregroundStyle(IslandTheme.quiet)
                    if full {
                        Image(systemName: "checkmark.seal.fill").foregroundStyle(IslandPalette.mint)
                            .accessibilityLabel(tr("已达上限", "Limit reached", "Had dicapai"))
                    }
                }
                .font(.footnote)
            }
        }
    }
}

private struct TaxReliefSuggestionRow: View {
    let suggestion: TaxReliefSuggestion
    let add: () -> Void
    let dismiss: () -> Void
    var body: some View {
        SuggestionRow(yes: tr("添加", "Add", "Tambah"), yesLabel: tr("添加到扣税", "Add to tax relief", "Tambah ke pelepasan cukai"),
                      no: tr("不适用", "Not eligible", "Tidak layak"), accept: add, dismiss: dismiss) {
            VStack(alignment: .leading, spacing: 3) {
                Text(suggestion.expense.displayName).font(.body.weight(.medium)).lineLimit(2)
                if !suggestion.items.isEmpty {
                    Text(suggestion.items.joined(separator: ", ")).font(.footnote).foregroundStyle(IslandTheme.accent).lineLimit(2)
                }
                Text(money(suggestion.cents) + " · " + recordDay(suggestion.expense.date)).foregroundStyle(IslandTheme.quiet).monospacedDigit().font(.footnote)
                Text(reason).font(.footnote).foregroundStyle(IslandTheme.quiet).lineLimit(2)
            }
        }
        .padding(.vertical, 2)
        .swipeActions {
            Button(tr("不适用", "Not eligible", "Tidak layak"), action: dismiss).tint(.gray)
        }
    }
    private var reason: String {
        if suggestion.learned { return tr("之前在这家申报过", "Claimed here before", "Pernah dituntut di sini") }
        if suggestion.byAI { return tr("本机 AI 判断", "Judged by on-device AI", "Dinilai AI pada peranti") }
        return tr("依据", "Matched", "Padanan") + " “" + suggestion.keyword + "”"
    }
}

private struct TaxReliefCategoryView: View {
    @Environment(\.locale) private var uiLocale
    @EnvironmentObject private var model: LedgerModel
    let categoryID: String
    let year: Int
    @State private var adding: TaxReliefClaimDraft?
    @State private var editing: TaxReliefClaim?
    @State private var editingLimit: String?
    @State private var limitText = ""
    @State private var error: String?
    var body: some View {
        let _ = uiLocale.identifier
        if let category = TaxRelief.category(categoryID) {
            let line = model.ledger.taxReliefLine(category, year: year)
            List {
                Section {
                    TaxReliefLineRow(line: line)
                    if !category.detail.isEmpty { Text(category.detail).font(.caption).foregroundStyle(IslandTheme.quiet) }
                    limitButton(category.id, limit: line.limit)
                }
                ForEach([category] + TaxRelief.children(of: category.id), id: \.id) { part in
                    claimSection(part, isMain: part.id == category.id, line: part.id == category.id ? nil : line.children.first(where: { $0.id == part.id }))
                }
            }
            .yuejiListSurface()
            .navigationTitle(category.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                Button { adding = TaxReliefClaimDraft(category: category.id, year: year) } label: { Image(systemName: "plus") }
                    .accessibilityLabel(tr("添加项目", "Add item", "Tambah item"))
            }
            .sheet(item: $adding) { draft in TaxReliefClaimEditor(original: nil, draft: draft).ledgerFeedback(modal: true) }
            .sheet(item: $editing) { claim in TaxReliefClaimEditor(original: claim, draft: TaxReliefClaimDraft(claim: claim)).ledgerFeedback(modal: true) }
            .alert(tr("修改上限", "Change limit", "Tukar had"), isPresented: Binding(get: { editingLimit != nil }, set: { if !$0 { editingLimit = nil } })) {
                TextField("0.00", text: $limitText).keyboardType(.decimalPad)
                Button(tr("保存", "Save", "Simpan")) { saveLimit(reset: false) }
                Button(tr("恢复预设", "Use default", "Guna lalai")) { saveLimit(reset: true) }
                Button(tr("取消", "Cancel", "Batal"), role: .cancel) {}
            } message: {
                Text(tr("只改变 YA \(String(year)) 的上限。", LocalizedPhrase("Changes the limit for YA \(String(year)) only."), "Hanya menukar had untuk TT \(String(year))."))
            }
            .alert(tr("请检查", "Please check", "Sila semak"), isPresented: planningAlert($error)) { Button("OK") {} } message: { Text(error ?? "") }
        }
    }
    private func limitButton(_ id: String, limit: Int?) -> some View {
        Button {
            limitText = limit.map { Currency.input($0, "MYR") } ?? ""
            editingLimit = id
        } label: {
            HStack {
                Text(tr("上限", "Limit", "Had"))
                Spacer()
                Text(limit.map(money) ?? "—").monospacedDigit().foregroundStyle(IslandTheme.quiet)
                Image(systemName: "pencil").foregroundStyle(IslandTheme.accent)
            }.rowInk()
        }
    }
    @ViewBuilder private func claimSection(_ part: TaxRelief.Category, isMain: Bool, line: TaxReliefLine?) -> some View {
        let claims = model.ledger.taxReliefClaims(year: year, category: part.id)
        Section {
            if let line { limitButton(part.id, limit: line.limit) }
            ForEach(claims) { claim in
                Button { editing = claim } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(claim.title).foregroundStyle(.primary).lineLimit(1)
                            Text(claim.date.appFormatted(date: .abbreviated, time: .omitted)).font(.caption).foregroundStyle(IslandTheme.quiet)
                        }
                        Spacer()
                        if claim.eInvoice != nil { Image(systemName: "qrcode").font(.caption).foregroundStyle(IslandTheme.quiet) }
                        if TaxReceiptStore.has(claim.id) { Image(systemName: "paperclip").font(.caption).foregroundStyle(IslandTheme.quiet) }
                        if claim.expenseID != nil { Image(systemName: "link").font(.caption).foregroundStyle(IslandTheme.quiet) }
                        Text(money(claim.cents)).monospacedDigit().foregroundStyle(.primary)
                        RowChevron()
                    }.rowInk()
                }
            }
            if claims.isEmpty && isMain {
                Text(tr("还没有记录。", "Nothing recorded yet.", "Belum ada rekod.")).font(.caption).foregroundStyle(IslandTheme.quiet)
            }
        } header: {
            Text(isMain ? tr("记录", "Records", "Rekod") : part.name).foregroundStyle(IslandTheme.quiet)
        }
    }
    private func saveLimit(reset: Bool) {
        guard let id = editingLimit else { return }
        do {
            let cents: Int? = reset ? nil : try toCents(limitText)
            model.perform(key: "tax-limit", postRecurring: false, action: { [year] ledger in
                try ledger.setTaxReliefLimit(id, year: year, cents: cents)
            }, failure: { self.error = $0.localizedDescription })
        } catch { self.error = error.localizedDescription }
        editingLimit = nil
    }
}

/// Every relief of the year in its group, sub-limits indented under their main relief, with the limit on the right.
private struct TaxReliefCategoryPicker: View {
    @Environment(\.locale) private var uiLocale
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var model: LedgerModel
    let year: Int
    @Binding var selection: String
    var body: some View {
        let _ = uiLocale.identifier
        List {
            ForEach(TaxRelief.Theme.allCases) { theme in
                let mains = TaxRelief.topLevel.filter { $0.theme == theme && model.ledger.taxReliefLimit($0.id, year: year) != nil }
                if !mains.isEmpty {
                    Section(theme.label) {
                        ForEach(mains) { main in
                            row(main, color: taxReliefThemeColor(theme), isPart: false)
                            ForEach(TaxRelief.children(of: main.id).filter { model.ledger.taxReliefLimit($0.id, year: year) != nil }) { part in
                                row(part, color: taxReliefThemeColor(theme), isPart: true)
                            }
                        }
                    }
                }
            }
        }
        .yuejiListSurface()
        .navigationTitle(tr("选择扣税项目", "Choose relief", "Pilih pelepasan"))
        .navigationBarTitleDisplayMode(.inline)
    }
    private func row(_ item: TaxRelief.Category, color: Color, isPart: Bool) -> some View {
        Button {
            selection = item.id
            dismiss()
        } label: {
            HStack(spacing: 12) {
                IslandIconTile(symbol: item.symbol, color: color, size: isPart ? 26 : 34)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.name).foregroundStyle(.primary)
                    if isPart, let parent = item.parent {
                        Text(tr("包含在「\(TaxRelief.name(parent))」上限内", LocalizedPhrase("Part of the \(TaxRelief.name(parent)) limit"), "Sebahagian had \(TaxRelief.name(parent))"))
                            .font(.caption).foregroundStyle(IslandTheme.quiet)
                    }
                }
                Spacer(minLength: 8)
                if let limit = model.ledger.taxReliefLimit(item.id, year: year) {
                    Text(money(limit)).font(.subheadline.monospacedDigit()).foregroundStyle(IslandTheme.quiet)
                }
                Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(IslandTheme.accent)
                    .opacity(selection == item.id ? 1 : 0)
            }
            .padding(.leading, isPart ? 20 : 0)
            .rowInk()
        }
        .accessibilityAddTraits(selection == item.id ? .isSelected : [])
    }
}

/// The starting values of the claim editor.
struct TaxReliefClaimDraft: Identifiable {
    let id = UUID()
    var category: String
    var title = ""
    var cents: Int? = nil
    var date = Date()
    var expenseID: String? = nil
    var note = ""
    var eInvoice: String? = nil
    init(category: String, year: Int) {
        self.category = category
        let calendar = Calendar.app
        // Adding to a past year starts on its last day rather than today.
        if calendar.component(.year, from: Date()) != year, let last = calendar.date(from: DateComponents(year: year, month: 12, day: 31)) { date = last }
    }
    init(suggestion: TaxReliefSuggestion) {
        category = suggestion.category
        title = suggestion.title; cents = suggestion.cents; date = suggestion.expense.date; expenseID = suggestion.expense.id
    }
    init(claim: TaxReliefClaim) {
        category = claim.category; title = claim.title; cents = claim.cents; date = claim.date
        expenseID = claim.expenseID; note = claim.note; eInvoice = claim.eInvoice
    }
}

private struct TaxReliefClaimEditor: View {
    @Environment(\.locale) private var uiLocale
    @EnvironmentObject private var model: LedgerModel
    @Environment(\.dismiss) private var dismiss
    let original: TaxReliefClaim?
    let draft: TaxReliefClaimDraft
    @State private var category = "lifestyle"
    @State private var title = ""
    @State private var amount = ""
    @State private var date = Date()
    @State private var expenseID: String?
    @State private var note = ""
    @State private var initialized = false
    @State private var confirmingDelete = false
    @State private var error: String?
    @State private var receipt: UIImage?
    @State private var receiptChanged = false
    @State private var photoItem: PhotosPickerItem?
    @State private var scanning = false
    @State private var eInvoice: String?
    @State private var scanningInvoice = false
    private var year: Int { Calendar.app.component(.year, from: date) }
    private var linked: Expense? { expenseID.flatMap { id in model.ledger.expenses.first { $0.id == id } } }
    var body: some View {
        let _ = uiLocale.identifier
        NavigationStack {
            Form {
                Section {
                    NavigationLink {
                        TaxReliefCategoryPicker(year: year, selection: $category)
                    } label: {
                        HStack(spacing: 12) {
                            Text(tr("扣税项目", "Relief", "Pelepasan"))
                            Spacer(minLength: 8)
                            Text(TaxRelief.name(category)).foregroundStyle(IslandTheme.quiet).lineLimit(1)
                        }
                    }
                    TextField(tr("项目，例如健身房会员", "What it was, for example gym membership", "Apa itu, contohnya keahlian gim"), text: $title)
                    HStack {
                        Text(tr("金额", "Amount", "Amaun"))
                        Spacer()
                        TextField("0.00", text: $amount).keyboardType(.decimalPad).multilineTextAlignment(.trailing).monospacedDigit()
                    }
                    DatePicker(tr("付款日期", "Payment date", "Tarikh bayaran"), selection: $date, displayedComponents: .date)
                } footer: {
                    Text(tr("计入 YA \(String(year))。", LocalizedPhrase("Counts toward YA \(String(year))."), "Dikira untuk TT \(String(year)).")).foregroundStyle(IslandTheme.quiet)
                }
                Section {
                    NavigationLink {
                        PlanningExpensePicker(year: year) { entry in
                            expenseID = entry.id
                            if title.trimmingCharacters(in: .whitespaces).isEmpty { title = entry.displayName }
                            if amount.isEmpty { amount = Currency.input(entry.personalSpending, "MYR") }
                            date = entry.date
                        }
                    } label: {
                        HStack {
                            Text(tr("关联账目", "Linked entry", "Rekod dipautkan"))
                            Spacer()
                            Text(linked?.displayName ?? (expenseID == nil ? tr("无", "None", "Tiada") : tr("账目已删除", "Entry deleted", "Rekod dipadam")))
                                .foregroundStyle(IslandTheme.quiet).lineLimit(1)
                        }
                    }
                    if expenseID != nil {
                        Button(tr("取消关联", "Unlink", "Nyahpaut"), role: .destructive) { expenseID = nil }
                    }
                } footer: {
                    Text(tr("请保留收据；LHDN 可在之后七年内要求查看。", "Keep the receipt: LHDN can ask for it for seven years.", "Simpan resit: LHDN boleh memintanya selama tujuh tahun.")).foregroundStyle(IslandTheme.quiet)
                }
                Section {
                    if let receipt {
                        Image(uiImage: receipt).resizable().scaledToFit().frame(maxHeight: 220)
                            .clipShape(RoundedRectangle(cornerRadius: 12)).frame(maxWidth: .infinity)
                        Button(tr("移除收据", "Remove receipt", "Buang resit"), role: .destructive) { self.receipt = nil; receiptChanged = true }
                    }
                    PhotosPicker(selection: $photoItem, matching: .images) {
                        Label(receipt == nil ? tr("添加收据照片", "Add receipt photo", "Tambah foto resit") : tr("更换照片", "Replace photo", "Tukar foto"), systemImage: "photo")
                    }
                    if VNDocumentCameraViewController.isSupported {
                        Button { scanning = true } label: { Label(tr("扫描收据", "Scan receipt", "Imbas resit"), systemImage: "doc.viewfinder") }
                    }
                } header: {
                    Text(tr("收据", "Receipt", "Resit")).foregroundStyle(IslandTheme.quiet)
                } footer: {
                    Text(tr("保存在这部 iPhone 上，并会放进年度 PDF。", "Kept on this iPhone and included in the yearly PDF.", "Disimpan pada iPhone ini dan dimasukkan dalam PDF tahunan.")).foregroundStyle(IslandTheme.quiet)
                }
                Section {
                    if let link = eInvoice.flatMap(EInvoice.parse) {
                        LabeledContent(tr("文件编号", "Document ID", "ID dokumen"), value: link.documentID)
                        if let url = URL(string: link.url) {
                            Link(destination: url) { Label(tr("在 MyInvois 打开", "Open in MyInvois", "Buka dalam MyInvois"), systemImage: "safari") }
                        }
                        Button(tr("移除电子发票", "Remove e-invoice", "Buang e-invois"), role: .destructive) { eInvoice = nil }
                    } else if DataScannerViewController.isSupported {
                        Button { scanningInvoice = true } label: {
                            Label(tr("扫描电子发票二维码", "Scan e-Invoice QR code", "Imbas kod QR e-Invois"), systemImage: "qrcode.viewfinder")
                        }
                    } else {
                        Text(tr("这部 iPhone 无法在这里扫描二维码。", "This iPhone can't scan QR codes here.", "iPhone ini tidak dapat mengimbas kod QR di sini.")).foregroundStyle(IslandTheme.quiet)
                    }
                } header: {
                    Text(tr("电子发票（MyInvois）", "e-Invoice (MyInvois)", "e-Invois (MyInvois)")).foregroundStyle(IslandTheme.quiet)
                } footer: {
                    Text(tr("扫描已验证电子发票上的二维码，把 LHDN 的链接留作这笔申报的凭证。", "Scan the QR code on a validated e-invoice to keep LHDN's link as proof for this claim.", "Imbas kod QR pada e-invois yang disahkan untuk menyimpan pautan LHDN sebagai bukti tuntutan ini.")).foregroundStyle(IslandTheme.quiet)
                }
                Section(tr("备注", "Note", "Nota")) {
                    TextField(tr("可选，例如为谁支付", "Optional, for example who it was for", "Pilihan, contohnya untuk siapa"), text: $note, axis: .vertical)
                }
                if original != nil {
                    Section {
                        Button(tr("删除", "Delete", "Padam"), role: .destructive) { confirmingDelete = true }
                            .confirmationDialog(tr("删除这一项？", "Delete this item?", "Padam item ini?"), isPresented: $confirmingDelete, titleVisibility: .visible) {
                                Button(tr("删除", "Delete", "Padam"), role: .destructive) { delete() }
                            }
                    }
                }
            }
            .yuejiListSurface().numberPadBar().yuejiSheetSurface()
            .navigationTitle(original == nil ? tr("添加扣税项目", "Add relief item", "Tambah item pelepasan") : tr("扣税项目", "Relief item", "Item pelepasan"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("取消", "Cancel", "Batal"), systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(tr("确认保存", "Confirm", "Sahkan"), systemImage: "checkmark") { save() }.yuejiPrimaryButton() }
            }
            .onAppear {
                guard !initialized else { return }
                initialized = true
                category = draft.category; title = draft.title; date = draft.date
                amount = draft.cents.map { Currency.input($0, "MYR") } ?? ""
                expenseID = draft.expenseID; note = draft.note
                if let original { receipt = TaxReceiptStore.image(for: original.id) }
                eInvoice = draft.eInvoice
            }
            .onChange(of: photoItem) { _, item in
                guard let item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) { receipt = image; receiptChanged = true }
                    photoItem = nil
                }
            }
            .sheet(isPresented: $scanningInvoice) {
                NavigationStack {
                    Group {
                        if DataScannerViewController.isAvailable {
                            QRCodeScanner { text in
                                scanningInvoice = false
                                if let link = EInvoice.parse(text) {
                                    eInvoice = link.url
                                } else {
                                    error = tr("这不是 MyInvois 电子发票的二维码。", "That isn't a MyInvois e-invoice QR code.", "Itu bukan kod QR e-Invois MyInvois.")
                                }
                            }
                            .ignoresSafeArea()
                        } else {
                            Text(tr("请在设置中允许月记使用相机。", "Allow YueJi to use the camera in Settings.", "Benarkan YueJi menggunakan kamera dalam Tetapan.")).padding()
                        }
                    }
                    .navigationTitle(tr("扫描电子发票", "Scan e-Invoice", "Imbas e-Invois"))
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("取消", "Cancel", "Batal"), systemImage: "xmark") { scanningInvoice = false } } }
                }
            }
            .fullScreenCover(isPresented: $scanning) {
                ReceiptCamera { result in
                    scanning = false
                    if case .success(let data?) = result, let image = UIImage(data: data) { receipt = image; receiptChanged = true }
                }
                .ignoresSafeArea()
            }
            .alert(tr("请检查", "Please check", "Sila semak"), isPresented: planningAlert($error)) { Button("OK") {} } message: { Text(error ?? "") }
        }
    }
    private func save() {
        do {
            var claim = original ?? TaxReliefClaim(year: year, category: category, cents: 0, date: date, title: "")
            claim.year = year; claim.category = category; claim.cents = try toCents(amount); claim.date = date
            claim.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
            claim.expenseID = expenseID; claim.note = note.trimmingCharacters(in: .whitespacesAndNewlines)
            claim.eInvoice = eInvoice
            try claim.validate()
            let saved = claim
            // The photo is written first, so a failed write never leaves a claim saying it has a receipt.
            if receiptChanged, let receipt { try TaxReceiptStore.save(receipt, for: saved.id) }
            let removesReceipt = receiptChanged && receipt == nil
            model.perform(key: "tax-claim", postRecurring: false, action: { [original] ledger in
                try ledger.saveTaxReliefClaim(saved, replacing: original)
            }, completion: { _ in
                if removesReceipt { TaxReceiptStore.remove(saved.id) }
                model.showSaved(); dismiss()
            }, failure: { self.error = $0.localizedDescription })
        } catch { self.error = error.localizedDescription }
    }
    private func delete() {
        guard let original else { return }
        model.perform(key: "tax-claim", postRecurring: false, action: { ledger in
            try ledger.deleteTaxReliefClaim(original)
        }, completion: { _ in
            TaxReceiptStore.remove(original.id)
            dismiss()
        }, failure: { self.error = $0.localizedDescription })
    }
}

// MARK: - Warranties

struct WarrantiesView: View {
    @Environment(\.locale) private var uiLocale
    @EnvironmentObject private var model: LedgerModel
    @AppStorage("warranty.dismissedSuggestions") private var dismissedText = ""
    @State private var adding = false
    @State private var editing: WarrantyRecord?
    @State private var suggesting: WarrantySuggestion?
    var body: some View {
        let _ = uiLocale.identifier
        let suggestions = model.ledger.warrantySuggestions(dismissed: Set(dismissedText.split(separator: ",").map(String.init)))
        let today = Calendar.app.startOfDay(for: Date())
        let active = model.ledger.warranties.filter { $0.expiresAt >= today }.sorted { $0.expiresAt < $1.expiresAt }
        let expired = model.ledger.warranties.filter { $0.expiresAt < today }.sorted { $0.expiresAt > $1.expiresAt }
        List {
            if model.ledger.warranties.isEmpty {
                IslandEmptyState(title: tr("记录第一份保修", "Add your first warranty", "Tambah waranti pertama"),
                                 message: tr("手机、电器或电脑的保修到期前会提醒你。", "Get a reminder before the warranty on a phone, appliance or laptop ends.", "Dapatkan peringatan sebelum waranti telefon, perkakas atau komputer riba tamat."),
                                 mood: .happy) {
                    Button(tr("添加保修", "Add warranty", "Tambah waranti")) { adding = true }.yuejiActionButton()
                }
                .listRowBackground(Color.clear)
            }
            if !suggestions.isEmpty {
                Section {
                    ForEach(suggestions.prefix(10)) { suggestion in
                        WarrantySuggestionRow(suggestion: suggestion) { suggesting = suggestion } dismiss: { hide(suggestion) }
                            .swipeActions {
                                Button(tr("不需要", "Not needed", "Tidak perlu")) { hide(suggestion) }.tint(.gray)
                            }
                    }
                } header: {
                    Text(tr("最近买的电子产品和电器", "Recent electronics and appliances", "Elektronik dan perkakas terkini")).foregroundStyle(IslandTheme.quiet)
                } footer: {
                    Text(tr("日期、商店和价格会按这笔账目填好。", "The date, the shop and the price are filled in from the purchase.", "Tarikh, kedai dan harga diisi daripada pembelian.")).foregroundStyle(IslandTheme.quiet)
                }
            }
            if !active.isEmpty {
                Section(tr("保修中", "Covered", "Dilindungi")) {
                    ForEach(active) { record in Button { editing = record } label: { WarrantyRow(record: record).rowInk() } }
                }
            }
            if !expired.isEmpty {
                Section(tr("已过期", "Ended", "Tamat")) {
                    ForEach(expired) { record in Button { editing = record } label: { WarrantyRow(record: record).rowInk() } }
                }
            }
        }
        .yuejiListSurface()
        .navigationTitle(tr("保修追踪", "Warranties", "Waranti"))
        .toolbar {
            Button { adding = true } label: { Image(systemName: "plus") }.accessibilityLabel(tr("添加保修", "Add warranty", "Tambah waranti"))
        }
        .sheet(isPresented: $adding) { WarrantyEditor(original: nil).ledgerFeedback(modal: true) }
        .sheet(item: $editing) { record in WarrantyEditor(original: record).ledgerFeedback(modal: true) }
        .sheet(item: $suggesting) { suggestion in WarrantyEditor(original: nil, prefill: suggestion).ledgerFeedback(modal: true) }
    }
    private func hide(_ suggestion: WarrantySuggestion) {
        let hidden = Set(dismissedText.split(separator: ",").map(String.init)).union([suggestion.id])
        dismissedText = hidden.sorted().joined(separator: ",")
    }
}

private struct WarrantySuggestionRow: View {
    let suggestion: WarrantySuggestion
    let add: () -> Void
    let dismiss: () -> Void
    var body: some View {
        SuggestionRow(yes: tr("添加", "Add", "Tambah"), yesLabel: tr("添加保修：", "Add a warranty: ", "Tambah waranti: ") + suggestion.item,
                      no: tr("不需要", "Not needed", "Tidak perlu"), accept: add, dismiss: dismiss) {
            HStack(spacing: 12) {
                IslandIconTile(symbol: "shield.lefthalf.filled", color: IslandPalette.lavender, size: 44).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(suggestion.item).font(.body.weight(.semibold)).lineLimit(2)
                    Text([suggestion.expense.displayName, recordDay(suggestion.expense.date)].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.footnote).foregroundStyle(IslandTheme.quiet).lineLimit(2)
                }
                .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
            }
        }
        .padding(.vertical, 5)
    }
}

private struct WarrantyRow: View {
    let record: WarrantyRecord
    /// Days while they are few; a far-off end is easier to picture in years and months.
    private static func left(days: Int, until end: Date) -> String {
        if days < 0 { return tr("已过期", "Ended", "Tamat") }
        if days == 0 { return tr("今天到期", "Ends today", "Tamat hari ini") }
        if days < 60 { return tr("剩 \(days) 天", LocalizedPhrase("\(days) days left"), "\(days) hari lagi") }
        let today: Date = Calendar.app.startOfDay(for: Date())
        let parts: DateComponents = Calendar.app.dateComponents([.year, .month], from: today, to: end)
        let years: Int = parts.year ?? 0
        let months: Int = parts.month ?? 0
        if years == 0 { return tr("剩 \(months) 个月", LocalizedPhrase("\(months) months left"), "\(months) bulan lagi") }
        if months == 0 { return tr("剩 \(years) 年", LocalizedPhrase("\(years) years left"), "\(years) tahun lagi") }
        return tr("剩 \(years) 年 \(months) 个月", LocalizedPhrase("\(years) yr \(months) mo left"), "\(years) thn \(months) bln lagi")
    }
    var body: some View {
        let days = record.daysLeft()
        let tint: Color = days < 0 ? IslandTheme.quiet : days <= 30 ? IslandPalette.pumpkin : IslandPalette.mint
        let end: String = dateLabel(record.expiresAt)
        HStack(spacing: 12) {
            RecordRow(symbol: days < 0 ? "shield.slash.fill" : "checkmark.shield.fill", color: days < 0 ? IslandPalette.pebble : tint, title: record.item) {
                Text(Self.left(days: days, until: record.expiresAt))
                    .font(.subheadline.weight(.medium)).foregroundStyle(days >= 0 && days <= 30 ? IslandPalette.pumpkin : IslandTheme.quiet)
            } details: {
                if !record.merchant.isEmpty { Text(record.merchant).font(.footnote).foregroundStyle(IslandTheme.quiet) }
                Text(tr("\(end)到期", LocalizedPhrase("Until \(end)"), "Hingga \(end)")).font(.footnote).foregroundStyle(IslandTheme.quiet)
            }
            RowChevron()
        }
    }
}

private struct WarrantyEditor: View {
    @Environment(\.locale) private var uiLocale
    @EnvironmentObject private var model: LedgerModel
    @Environment(\.dismiss) private var dismiss
    let original: WarrantyRecord?
    /// A recent purchase to start from.
    var prefill: WarrantySuggestion? = nil
    @State private var item = ""
    @State private var merchant = ""
    @State private var purchasedAt = Date()
    /// Months of cover; 0 means a specific end date.
    @State private var months = 12
    @State private var expiresAt = Calendar.app.date(byAdding: .year, value: 1, to: Date()) ?? Date()
    @State private var expenseID: String?
    @State private var serial = ""
    @State private var note = ""
    @State private var reminds = true
    @State private var leadDays = 30
    @State private var initialized = false
    @State private var confirmingDelete = false
    @State private var error: String?
    private static let lengths = [3, 6, 12, 18, 24, 36, 60]
    private static func lengthLabel(_ months: Int) -> String {
        guard months % 12 == 0 else { return tr("\(months) 个月", LocalizedPhrase("\(months) months"), "\(months) bulan") }
        let years = months / 12
        return years == 1 ? tr("1 年", "1 year", "1 tahun") : tr("\(years) 年", LocalizedPhrase("\(years) years"), "\(years) tahun")
    }
    private var linked: Expense? { expenseID.flatMap { id in model.ledger.expenses.first { $0.id == id } } }
    private var end: Date { months > 0 ? (Calendar.app.date(byAdding: .month, value: months, to: purchasedAt) ?? purchasedAt) : expiresAt }
    var body: some View {
        let _ = uiLocale.identifier
        NavigationStack {
            Form {
                Section {
                    TextField(tr("物品，例如 iPhone 17", "Item, for example iPhone 17", "Barang, contohnya iPhone 17"), text: $item)
                    TextField(tr("商家（可选）", "Seller (optional)", "Penjual (pilihan)"), text: $merchant)
                    DatePicker(tr("购买日期", "Purchase date", "Tarikh beli"), selection: $purchasedAt, displayedComponents: .date)
                    Picker(tr("保修期", "Warranty length", "Tempoh waranti"), selection: $months) {
                        Section {
                            ForEach(Self.lengths, id: \.self) { value in Text(Self.lengthLabel(value)).tag(value) }
                        }
                        Section {
                            Text(tr("自己选择到期日", "Choose an end date", "Pilih tarikh tamat")).tag(0)
                        }
                    }
                    if months == 0 {
                        DatePicker(tr("到期日", "Ends on", "Tamat pada"), selection: $expiresAt, in: purchasedAt..., displayedComponents: .date)
                    } else {
                        HStack {
                            Text(tr("到期日", "Ends on", "Tamat pada"))
                            Spacer()
                            Text(end.appFormatted(date: .abbreviated, time: .omitted)).foregroundStyle(IslandTheme.quiet)
                        }
                    }
                }
                Section {
                    Toggle(tr("到期前提醒", "Remind me before it ends", "Ingatkan sebelum tamat"), isOn: $reminds)
                    if reminds {
                        Picker(tr("提醒时间", "When", "Bila"), selection: $leadDays) {
                            ForEach([7, 14, 30, 60, 90], id: \.self) { Text(tr("到期前 \($0) 天", LocalizedPhrase("\($0) days before"), "\($0) hari sebelum")).tag($0) }
                        }
                    }
                }
                Section {
                    NavigationLink {
                        PlanningExpensePicker { entry in
                            expenseID = entry.id; purchasedAt = entry.date
                            if merchant.trimmingCharacters(in: .whitespaces).isEmpty { merchant = entry.merchant }
                            if item.trimmingCharacters(in: .whitespaces).isEmpty { item = entry.items?.first?.name ?? entry.displayName }
                        }
                    } label: {
                        HStack {
                            Text(tr("购买账目", "Purchase entry", "Rekod pembelian"))
                            Spacer()
                            Text(linked?.displayName ?? (expenseID == nil ? tr("无", "None", "Tiada") : tr("账目已删除", "Entry deleted", "Rekod dipadam")))
                                .foregroundStyle(IslandTheme.quiet).lineLimit(1)
                        }
                    }
                    if expenseID != nil { Button(tr("取消关联", "Unlink", "Nyahpaut"), role: .destructive) { expenseID = nil } }
                    TextField(tr("序列号（可选）", "Serial number (optional)", "Nombor siri (pilihan)"), text: $serial)
                    TextField(tr("备注，例如保修卡位置", "Note, for example where the card is kept", "Nota, contohnya tempat kad disimpan"), text: $note, axis: .vertical)
                }
                if original != nil {
                    Section {
                        Button(tr("删除", "Delete", "Padam"), role: .destructive) { confirmingDelete = true }
                            .confirmationDialog(tr("删除这份保修？", "Delete this warranty?", "Padam waranti ini?"), isPresented: $confirmingDelete, titleVisibility: .visible) {
                                Button(tr("删除", "Delete", "Padam"), role: .destructive) { delete() }
                            }
                    }
                }
            }
            .yuejiListSurface().yuejiSheetSurface()
            .navigationTitle(original == nil ? tr("添加保修", "Add warranty", "Tambah waranti") : tr("保修", "Warranty", "Waranti"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("取消", "Cancel", "Batal"), systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(tr("确认保存", "Confirm", "Sahkan"), systemImage: "checkmark") { save() }.yuejiPrimaryButton() }
            }
            .onAppear {
                guard !initialized else { return }
                initialized = true
                guard let original else {
                    if let prefill {
                        item = prefill.item; merchant = prefill.expense.merchant
                        purchasedAt = prefill.expense.date; expenseID = prefill.expense.id
                    }
                    return
                }
                item = original.item; merchant = original.merchant; purchasedAt = original.purchasedAt
                expiresAt = original.expiresAt; months = 0
                expenseID = original.expenseID; serial = original.serialNumber; note = original.note
                reminds = original.remindDaysBefore != nil; leadDays = original.remindDaysBefore ?? 30
            }
            .alert(tr("请检查", "Please check", "Sila semak"), isPresented: planningAlert($error)) { Button("OK") {} } message: { Text(error ?? "") }
        }
    }
    private func save() {
        var record = original ?? WarrantyRecord(item: "", purchasedAt: purchasedAt, expiresAt: end)
        record.item = item.trimmingCharacters(in: .whitespacesAndNewlines)
        record.merchant = merchant.trimmingCharacters(in: .whitespacesAndNewlines)
        record.purchasedAt = purchasedAt; record.expiresAt = end; record.expenseID = expenseID
        record.serialNumber = serial.trimmingCharacters(in: .whitespacesAndNewlines)
        record.note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        record.remindDaysBefore = reminds ? leadDays : nil
        do { try record.validate() } catch { self.error = error.localizedDescription; return }
        let saved = record
        if reminds { Task { await RenewalReminders.requestPermissionIfNeeded() } }
        model.perform(key: "warranty-editor", postRecurring: false, action: { [original] ledger in
            try ledger.saveWarranty(saved, replacing: original)
        }, completion: { _ in model.showSaved(); dismiss() }, failure: { self.error = $0.localizedDescription })
    }
    private func delete() {
        guard let original else { return }
        model.perform(key: "warranty-editor", postRecurring: false, action: { ledger in
            try ledger.deleteWarranty(original)
        }, completion: { _ in dismiss() }, failure: { self.error = $0.localizedDescription })
    }
}
