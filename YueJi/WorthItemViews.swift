import SwiftUI

/// Something owned or owed that isn't an account: its form, laid out like the one for an expense, and its own page.

extension NetWorthGroup {
    /// The same colour on its tile, in the lists and on its page.
    var tint: Color {
        switch self {
        case .cash, .retirement: return IslandPalette.mint
        case .investment, .loan: return IslandPalette.sky
        case .fixedDeposit, .depositPaid: return IslandPalette.lagoon
        case .insurance, .payLater: return IslandPalette.lavender
        case .property, .gold, .tax: return IslandPalette.pumpkin
        case .vehicle, .personalLoan: return IslandPalette.berry
        case .business, .studyLoan: return IslandPalette.leaf
        case .creditCard: return IslandPalette.coral
        case .otherAsset, .otherDebt: return IslandPalette.pebble
        }
    }
    /// A tile has room for two or three words.
    var short: String {
        switch self {
        case .cash: return tr("现金存款", "Cash & savings", "Tunai & simpanan")
        case .fixedDeposit: return tr("定期存款", "Fixed deposit", "Deposit tetap")
        case .investment: return tr("投资", "Investments", "Pelaburan")
        case .retirement: return tr("公积金", "EPF & PRS", "KWSP & PRS")
        case .insurance: return tr("保险", "Insurance", "Insurans")
        case .property: return tr("房产", "Property", "Hartanah")
        case .vehicle: return tr("车辆", "Vehicle", "Kenderaan")
        case .gold: return tr("黄金首饰", "Gold & jewellery", "Emas & perhiasan")
        case .business: return tr("生意", "Business", "Perniagaan")
        case .depositPaid: return tr("付出押金", "Deposit paid", "Deposit dibayar")
        case .otherAsset: return tr("其他资产", "Other asset", "Aset lain")
        case .loan: return tr("房贷车贷", "Home or car loan", "Pinjaman rumah / kereta")
        case .creditCard: return tr("信用卡", "Credit card", "Kad kredit")
        case .personalLoan: return tr("个人贷款", "Personal loan", "Pinjaman peribadi")
        case .payLater: return tr("先买后付", "Pay later", "Bayar kemudian")
        case .studyLoan: return tr("学贷", "Study loan (PTPTN)", "Pinjaman PTPTN")
        case .tax: return tr("待缴税款", "Tax to pay", "Cukai perlu dibayar")
        case .otherDebt: return tr("其他负债", "Other debt", "Hutang lain")
        }
    }
    /// What its amount is.
    var amountTitle: String {
        if isLiability { return tr("尚欠金额", "Amount owed", "Amaun terhutang") }
        switch self {
        case .fixedDeposit: return tr("存入金额", "Amount placed", "Amaun deposit")
        case .insurance: return tr("现金价值", "Cash value", "Nilai tunai")
        default: return tr("目前价值", "Current value", "Nilai semasa")
        }
    }
}

/// What it is, one tap away like an expense's category.
private struct WorthGroupGrid: View {
    let groups: [NetWorthGroup]
    @Binding var selection: NetWorthGroup
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Four beside each other; two at the largest text sizes, where four names would be cut.
    private var columns: [GridItem] { Array(repeating: GridItem(.flexible(), spacing: 4, alignment: .top), count: typeSize.isAccessibilitySize ? 2 : 4) }
    var body: some View {
        LazyVGrid(columns: columns, spacing: 12) {
            ForEach(groups) { group in
                let chosen: Bool = group == selection
                Button { selection = group } label: {
                    ChoiceTile(title: group.short, symbol: group.symbol, color: group.tint, chosen: chosen, lines: 2)
                }
                .accessibilityLabel(group.label)
                .accessibilityAddTraits(chosen ? .isSelected : [])
                .accessibilityIdentifier("netWorth.kind." + group.rawValue)
            }
        }
        .buttonStyle(TilePressStyle())
        .animation(reduceMotion ? nil : YueJiMotion.pop, value: selection)
        .yuejiHaptic(.selection, trigger: selection)
    }
}

/// Adding or changing an asset or a liability, in the order of the expense form: which side, the amount, what it is, its
/// name, then what only some kinds have.
struct NetWorthItemEditor: View {
    @Environment(\.locale) private var uiLocale
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @EnvironmentObject private var model: LedgerModel
    @Environment(\.dismiss) private var dismiss
    let original: NetWorthItem?
    /// Opened to add something that is owed.
    var liability = false
    @State private var name = ""
    @State private var group = NetWorthGroup.investment
    /// The kind last picked on the side that isn't shown, for when the person comes back to it.
    @State private var other = NetWorthGroup.loan
    @State private var amount = ""
    @State private var sum = AmountSum()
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
    /// A deposit's term in months; `ownDate` for a day of its own, and 0 while nothing is chosen.
    @State private var term = 0
    private static let ownDate = -1
    private static let terms: [Int] = [1, 3, 6, 9, 12]
    @State private var initialized = false
    @State private var confirmingDelete = false
    @State private var error: String?
    /// Counts the tries to save without an amount: each one shakes the empty amount.
    @State private var missing = 0
    @FocusState private var typing: Bool
    private static let workKey = "networth-editor"
    private var saving: Bool { model.isWorking(Self.workKey) }

    private var side: Binding<Bool> {
        Binding(get: { group.isLiability }, set: { owed in
            guard owed != group.isLiability else { return }
            let now: NetWorthGroup = group
            group = other
            other = now
        })
    }
    private var example: String {
        switch group {
        case .fixedDeposit: return tr("名称，例如 Public Bank 定存", "Name, for example Public Bank FD", "Nama, contohnya FD Public Bank")
        case .insurance: return tr("名称，例如 AIA 医药卡", "Name, for example AIA medical card", "Nama, contohnya kad perubatan AIA")
        default:
            return group.isLiability ? tr("名称，例如 PTPTN 或车贷", "Name, for example PTPTN or car loan", "Nama, contohnya PTPTN atau pinjaman kereta")
                : tr("名称，例如 ASB 或房子", "Name, for example ASB or the house", "Nama, contohnya ASB atau rumah")
        }
    }
    private func amountRow(_ title: String, _ text: Binding<String>) -> some View {
        NamedField(name: title, unit: "RM") { TextField("0.00", text: text).keyboardType(.decimalPad).monospacedDigit() }
    }
    private var rateRow: some View {
        NamedField(name: tr("年利率（%）", "Yearly interest (%)", "Faedah tahunan (%)")) { TextField("0", text: $rate).keyboardType(.decimalPad).monospacedDigit() }
    }
    private var termChoices: [(choice: Int, name: String)] {
        var all: [(choice: Int, name: String)] = Self.terms.map { (choice: $0, name: NetWorthItem.termWords($0)) }
        all.append((choice: Self.ownDate, name: tr("其他日期", "Another date", "Tarikh lain")))
        return all
    }
    private var maturity: Date? {
        if term == Self.ownDate { return Calendar.app.startOfDay(for: due) }
        return term > 0 ? NetWorthItem.matures(placed, months: term) : nil
    }
    /// What the form says now, for the line about the interest.
    private var draft: NetWorthItem? { try? filled() }

    private var amountSection: some View {
        Section {
            ChipPicker(title: tr("资产还是负债", "Asset or liability", "Aset atau liabiliti"), selection: side,
                       choices: [(false, tr("资产（我拥有的）", "Asset (I own it)", "Aset (milik saya)")), (true, tr("负债（我欠的）", "Liability (I owe it)", "Liabiliti (hutang saya)"))])
                .pageRow(top: 3, bottom: 3)
            VStack(alignment: .leading, spacing: 2) {
                EntryAmountRow(amount: amount, sum: sum, currency: "MYR") {
                    AmountField(amount: $amount, sum: $sum, typing: typing).focused($typing)
                        .accessibilityLabel(group.amountTitle).accessibilityIdentifier("netWorth.amount")
                }
                .modifier(MissingShake(progress: reduceMotion ? 0 : CGFloat(missing)))
                .animation(reduceMotion ? nil : .linear(duration: 0.4), value: missing)
                // The same box stands for what it is worth, what was placed or what is owed.
                Text(group.amountTitle).font(.subheadline).foregroundStyle(IslandTheme.quiet)
            }
            .amountMoon(AmountCompany(picked: group.rawValue, missing: missing, saving: saving))
            .pageRow(top: 0, bottom: 12)
        }.listSectionSpacing(8)
    }
    @ViewBuilder private var terms: some View {
        if group == .fixedDeposit {
            Section {
                rateRow
                DatePicker(tr("存入日期", "Placed on", "Tarikh deposit"), selection: $placed, displayedComponents: .date)
                VStack(alignment: .leading, spacing: 8) {
                    Text(tr("存多久", "Deposit term", "Tempoh deposit")).font(.subheadline).foregroundStyle(IslandTheme.quiet)
                    ChipPicker(title: tr("存多久", "Deposit term", "Tempoh deposit"), selection: $term, choices: termChoices)
                }
                .padding(.vertical, 4)
                if term == Self.ownDate {
                    DatePicker(tr("到期日", "Matures on", "Matang pada"), selection: $due, displayedComponents: .date)
                } else if let day = maturity {
                    LabeledContent(tr("到期日", "Matures on", "Matang pada"), value: dateLabel(day))
                }
                if let interest = draft?.interestAtMaturity {
                    LabeledContent(tr("到期利息约", "Interest at maturity, about", "Faedah semasa matang, kira-kira"), value: money(interest))
                }
            } footer: {
                Text(tr("银行写的都是年利率，3 个月的定存也一样，这里会按你存的时间算利息。到期前 7 天和前 1 天会提醒你；到期后在详情里点“续存”就好。", "Banks quote the rate for a year, even for 3 months; the interest here is for the time you chose. You are reminded 7 days and 1 day before it matures. After that, tap Renew on its page.", "Bank menyatakan kadar setahun, walaupun untuk 3 bulan; faedah di sini dikira bagi tempoh yang anda pilih. Anda diingatkan 7 hari dan 1 hari sebelum matang. Selepas itu, ketik Perbaharui pada halamannya.")).foregroundStyle(IslandTheme.quiet)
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
                amountSection
                Section {
                    WorthGroupGrid(groups: NetWorthGroup.allCases.filter { $0.isLiability == group.isLiability }, selection: $group).padding(.vertical, 4)
                }
                Section {
                    TextField(example, text: $name).accessibilityIdentifier("netWorth.name")
                    TextField(tr("备注（可选）", "Note (optional)", "Nota (pilihan)"), text: $note, axis: .vertical).lineLimit(1...4)
                } footer: {
                    if name.trimmingCharacters(in: .whitespaces).isEmpty {
                        let kind: String = group.short
                        Text(tr("名称留空就叫“\(kind)”。", LocalizedPhrase("Without a name it is called “\(kind)”."), "Tanpa nama, ia dipanggil “\(kind)”.")).foregroundStyle(IslandTheme.quiet)
                    }
                }
                terms
                if original != nil {
                    Section {
                        Button(tr("删除", "Delete", "Padam"), role: .destructive) { confirmingDelete = true }
                            .confirmationDialog(tr("删除这一项？", "Delete this item?", "Padam item ini?"), isPresented: $confirmingDelete, titleVisibility: .visible) {
                                Button(tr("删除", "Delete", "Padam"), role: .destructive) { delete() }
                            }
                    }
                }
            }
            .yuejiListSurface().entryFormSpacing()
            .navigationTitle(original == nil ? tr("添加资产或负债", "Add asset or liability", "Tambah aset atau liabiliti") : tr("编辑", "Edit", "Edit"))
            .navigationBarTitleDisplayMode(.inline)
            .startsTyping($typing) { original == nil && amount.isEmpty }
            .numberPadBar(saves: saving || original != nil ? nil : draft?.cents, sum: typing ? SumKeys(sum: $sum, amount: $amount) : nil, action: save)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(tr("取消", "Cancel", "Batal"), systemImage: "xmark") { dismiss() }.disabled(saving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button { save() } label: { EditorSaveLabel(saving: saving) }.yuejiPrimaryButton().disabled(saving)
                        .accessibilityIdentifier("netWorth.save")
                }
            }
            .disabled(saving)
            .interactiveDismissDisabled(saving)
            .onAppear(perform: load)
            .onChange(of: hasDue) { _, on in
                // A premium comes again after a year or a month; the day is there to be changed.
                guard on, initialized, original?.dueDate == nil else { return }
                due = Calendar.app.date(byAdding: yearly ? .year : .month, value: 1, to: Date()) ?? due
            }
            .onChange(of: term) { before, now in
                // A day of one's own starts from the term chosen before.
                guard now == Self.ownDate, before != Self.ownDate, initialized, original?.dueDate == nil || before > 0 else { return }
                due = NetWorthItem.matures(placed, months: max(before, 1)) ?? due
            }
            .alert(tr("请检查", "Please check", "Sila semak"), isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) { Button("OK") {} } message: { Text(error ?? "") }
        }
        .yuejiSheetSurface()
    }
    private func load() {
        guard !initialized else { return }
        initialized = true
        guard let original else {
            if liability { group = .loan; other = .investment }
            return
        }
        name = original.name; group = original.group; note = original.note
        other = original.group.isLiability ? .investment : .loan
        amount = original.cents == 0 ? "" : Currency.input(original.cents, "MYR")
        rate = original.ratePercent.map { String(format: "%g", $0) } ?? ""
        monthly = original.monthlyCents.map { Currency.input($0, "MYR") } ?? ""
        cover = original.coverCents.map { Currency.input($0, "MYR") } ?? ""
        premium = original.premiumCents.map { Currency.input($0, "MYR") } ?? ""
        yearly = original.premiumYearly ?? true
        placed = original.startDate ?? original.updatedAt
        hasDue = original.dueDate != nil
        due = original.dueDate ?? due
        if original.group == .fixedDeposit, original.dueDate != nil {
            term = original.termMonths.flatMap { Self.terms.contains($0) ? $0 : nil } ?? Self.ownDate
        }
    }
    private func optionalCents(_ text: String) throws -> Int? {
        let value: String = text.trimmingCharacters(in: .whitespaces)
        return value.isEmpty ? nil : try nonnegativeCents(value)
    }
    /// The item as the form has it. What belongs to another type is left out.
    private func filled() throws -> NetWorthItem {
        var item = original ?? NetWorthItem(name: "", group: group, cents: 0)
        let named: String = name.trimmingCharacters(in: .whitespacesAndNewlines)
        item.name = named.isEmpty ? group.short : named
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
        if group == .fixedDeposit { item.dueDate = maturity }
        else { item.dueDate = group.hasDueDate && hasDue ? Calendar.app.startOfDay(for: due) : nil }
        return item
    }
    private func save() {
        // Only a policy can be without an amount: most have no cash value. Zero can still be typed.
        if amount.trimmingCharacters(in: .whitespaces).isEmpty, group != .insurance {
            missing += 1
            typing = true
            return
        }
        do {
            var item: NetWorthItem = try filled()
            item.updatedAt = Date()
            try item.validate()
            let saved = item
            if saved.dueDate != nil { Task { await RenewalReminders.requestPermissionIfNeeded() } }
            model.perform(key: Self.workKey, postRecurring: false, action: { [original] ledger in
                try ledger.saveNetWorthItem(saved, replacing: original)
            }, completion: { _ in model.showSaved(); dismiss() }, failure: { self.error = $0.localizedDescription })
        } catch { self.error = error.localizedDescription }
    }
    private func delete() {
        guard let original else { return }
        model.perform(key: Self.workKey, postRecurring: false, action: { ledger in
            try ledger.deleteNetWorthItem(original)
        }, completion: { _ in dismiss() }, failure: { self.error = $0.localizedDescription })
    }
}

/// One asset or liability on its own page, like an account's.
struct NetWorthItemDetail: View {
    let id: String
    @Environment(\.locale) private var uiLocale
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var model: LedgerModel
    @AppStorage("hideOverviewAmounts") private var hidden = false
    @State private var editing: NetWorthItem?
    @State private var updating = false
    @State private var value = ""
    @State private var planning = false
    @State private var deleting = false
    @State private var renewing = false
    @State private var error: String?
    private var item: NetWorthItem? { model.ledger.netWorthItems.first { $0.id == id } }
    private func shown(_ cents: Int) -> String { hidden ? DashboardView.maskedAmount : money(cents) }

    private func card(_ item: NetWorthItem) -> some View {
        // A policy without a cash value is there for its cover.
        let covers: Bool = item.group == .insurance && item.cents == 0 && (item.coverCents ?? 0) > 0
        let label: String = covers ? tr("保额", "Sum insured", "Jumlah perlindungan") : item.group.amountTitle
        let cents: Int = covers ? item.coverCents ?? 0 : item.cents
        let day: String = dateLabel(item.updatedAt)
        return DetailCard(symbol: item.group.symbol, color: item.group.tint, title: item.name, line: item.group.label,
                          label: label, figure: .cents(hidden ? nil : cents)) { _ in
            if covers { Text(tr("保额不计入资产", "Shown, not counted as an asset", "Ditunjukkan, tidak dikira sebagai aset")) }
            if let due = item.dueLine() { Label(due, systemImage: "calendar").labelStyle(.tight) }
            if item.isStale() {
                Label(tr("超过三个月未更新", "Not updated for 3 months", "Tidak dikemas kini 3 bulan"), systemImage: "clock.badge.exclamationmark").labelStyle(.tight)
            } else {
                Text(tr("\(day)更新", LocalizedPhrase("Updated \(day)"), "Dikemas kini \(day)"))
            }
        }
    }
    @ViewBuilder private func facts(_ item: NetWorthItem) -> some View {
        let worthSaying: Bool = (item.ratePercent ?? 0) > 0 || (item.monthlyCents ?? 0) > 0 || (item.coverCents ?? 0) > 0 || (item.premiumCents ?? 0) > 0
            || item.startDate != nil || item.dueDate != nil || !item.note.isEmpty
        if worthSaying {
            Section(titled: tr("详情", "Details", "Butiran")) {
                if let rate = item.ratePercent, rate > 0 {
                    LabeledContent(tr("年利率", "Yearly interest", "Faedah tahunan"), value: String(format: "%g", rate) + "%")
                }
                if let monthly = item.monthlyCents, monthly > 0 {
                    LabeledContent(tr("每月还款", "Monthly payment", "Bayaran bulanan"), value: shown(monthly))
                }
                if let months = item.termMonths { LabeledContent(tr("存多久", "Deposit term", "Tempoh deposit"), value: NetWorthItem.termWords(months)) }
                if let start = item.startDate { LabeledContent(tr("存入日期", "Placed on", "Tarikh deposit"), value: dateLabel(start)) }
                if let due = item.dueDate {
                    LabeledContent(item.group == .insurance ? tr("下次缴费", "Due on", "Perlu dibayar pada") : tr("到期日", "Matures on", "Matang pada"), value: dateLabel(due))
                }
                if let interest = item.interestAtMaturity {
                    LabeledContent(tr("到期利息约", "Interest at maturity, about", "Faedah semasa matang, kira-kira"), value: shown(interest))
                }
                if let cover = item.coverCents, cover > 0, item.cents > 0 { LabeledContent(tr("保额", "Sum insured", "Jumlah perlindungan"), value: shown(cover)) }
                if let premium = item.premiumCents, premium > 0 {
                    LabeledContent(item.premiumYearly == true ? tr("每年保费", "Premium a year", "Premium setahun") : tr("每月保费", "Premium a month", "Premium sebulan"), value: shown(premium))
                }
                if !item.note.isEmpty { Text(item.note).textSelection(.enabled) }
            }
        }
    }
    var body: some View {
        let _ = uiLocale.identifier
        List {
            if let item {
                Section {
                    card(item).cardRow()
                    QuickActionBar {
                        QuickActionButton(title: tr("更新金额", "Update value", "Kemas kini nilai"), symbol: "slider.horizontal.3", tint: IslandPalette.pumpkin, identifier: "netWorth.update") {
                            value = ""
                            updating = true
                        }
                        if let months = item.termMonths, (item.daysLeft() ?? 1) <= 0 {
                            let again: String = NetWorthItem.termWords(months)
                            QuickActionButton(title: tr("续存", "Renew", "Perbaharui"), symbol: "arrow.clockwise", tint: IslandPalette.leaf, identifier: "netWorth.renew") { renewing = true }
                                .confirmationDialog(tr("再存 \(again)？", LocalizedPhrase("Renew for another \(again)?"), "Perbaharui untuk \(again) lagi?"), isPresented: $renewing, titleVisibility: .visible) {
                                    if (item.interestAtMaturity ?? 0) > 0 {
                                        Button(tr("利息加进存款", "Interest joins the deposit", "Faedah ditambah ke deposit")) { renew(item, addingInterest: true) }
                                        Button(tr("利息已付到银行账户", "Interest was paid to my account", "Faedah dibayar ke akaun saya")) { renew(item, addingInterest: false) }
                                    } else {
                                        Button(tr("续存", "Renew", "Perbaharui")) { renew(item, addingInterest: false) }
                                    }
                                }
                        }
                        if item.group.isLiability {
                            QuickActionButton(title: ToolRoute.debts.title, symbol: ToolRoute.debts.symbol, tint: ToolRoute.debts.color, identifier: "netWorth.payoff") { planning = true }
                        }
                    }
                    .pageRow(top: 10, bottom: 10)
                }
                facts(item)
                Section {
                    Button(tr("删除", "Delete", "Padam"), role: .destructive) { deleting = true }
                        .confirmationDialog(tr("删除这一项？", "Delete this item?", "Padam item ini?"), isPresented: $deleting, titleVisibility: .visible) {
                            Button(tr("删除", "Delete", "Padam"), role: .destructive) { delete(item) }
                        }
                        .accessibilityIdentifier("netWorth.delete")
                }
            } else {
                IslandEmptyState(title: tr("记录不存在", "Record not found", "Rekod tidak ditemui"), mood: .sad).listRowBackground(Color.clear)
            }
        }
        .yuejiListSurface()
        .navigationTitle(item?.group.isLiability == true ? tr("负债详情", "Liability details", "Butiran liabiliti") : tr("资产详情", "Asset details", "Butiran aset"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let item {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { editing = item } label: { Image(systemName: "pencil") }
                        .accessibilityLabel(tr("编辑", "Edit", "Edit")).accessibilityIdentifier("netWorth.edit")
                }
            }
        }
        .navigationDestination(isPresented: $planning) { DebtPlannerView() }
        .sheet(item: $editing) { NetWorthItemEditor(original: $0).ledgerFeedback(modal: true) }
        .alert((item?.group.amountTitle ?? "") + " · RM", isPresented: $updating) {
            TextField("0.00", text: $value).keyboardType(.decimalPad)
            Button(tr("保存", "Save", "Simpan")) { update() }
            Button(tr("取消", "Cancel", "Batal"), role: .cancel) {}
        }
        .alert(tr("无法保存", "Unable to save", "Tidak dapat menyimpan"), isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) { Button("OK") {} } message: { Text(error ?? "") }
    }
    private func update() {
        guard let item else { return }
        do {
            var next: NetWorthItem = item
            next.cents = try nonnegativeCents(value.trimmingCharacters(in: .whitespaces))
            next.updatedAt = Date()
            try next.validate()
            let saved = next
            model.perform(key: "networth-" + id, postRecurring: false, action: { ledger in
                try ledger.saveNetWorthItem(saved, replacing: item)
            }, completion: { _ in model.showSaved() }, failure: { self.error = $0.localizedDescription })
        } catch { self.error = error.localizedDescription }
    }
    private func renew(_ item: NetWorthItem, addingInterest: Bool) {
        guard let next = item.renewed(addingInterest: addingInterest) else { return }
        model.perform(key: "networth-" + id, postRecurring: false, action: { ledger in
            try ledger.saveNetWorthItem(next, replacing: item)
        }, completion: { _ in model.showSaved() }, failure: { self.error = $0.localizedDescription })
    }
    private func delete(_ item: NetWorthItem) {
        model.perform(key: "networth-" + id, postRecurring: false, action: { ledger in
            try ledger.deleteNetWorthItem(item)
        }, completion: { _ in dismiss() }, failure: { self.error = $0.localizedDescription })
    }
}
