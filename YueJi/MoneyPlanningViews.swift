import SwiftUI
import Charts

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
        let calendar = Calendar.current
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
                        Text(entry.date.formatted(date: .abbreviated, time: .omitted)).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(money(entry.cents)).monospacedDigit().foregroundStyle(.primary)
                }
            }
        }
        .overlay {
            if entries.isEmpty {
                ContentUnavailableView(tr("没有账目", "No entries", "Tiada rekod"), systemImage: "tray")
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
    var body: some View {
        HStack {
            Text(title)
            Spacer()
            Text(sign + money(cents)).monospacedDigit().foregroundStyle(tint)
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
                VStack(alignment: .leading, spacing: 6) {
                    Text(tr("净资产", "Net worth", "Nilai bersih")).font(.subheadline).foregroundStyle(.secondary)
                    Text(hideAmounts ? "RM •••" : money(snapshot.total))
                        .font(.largeTitle.bold()).monospacedDigit()
                        .foregroundStyle(snapshot.total < 0 ? Color.red : Color.primary)
                        .contentTransition(.numericText())
                    HStack(spacing: 16) {
                        Label(hideAmounts ? "•••" : money(snapshot.assets), systemImage: "arrow.up.circle.fill").foregroundStyle(.green)
                        Label(hideAmounts ? "•••" : money(snapshot.liabilities), systemImage: "arrow.down.circle.fill").foregroundStyle(.red)
                    }
                    .font(.subheadline.monospacedDigit())
                    .accessibilityElement(children: .combine)
                }
                .padding(.vertical, 6)
            }
            Section(tr("月记账户", "YueJi accounts", "Akaun YueJi")) {
                if snapshot.accounts.isEmpty {
                    Text(tr("在「账户」页添加银行或电子钱包后会自动计入。", "Accounts you add on the Accounts tab are counted automatically.", "Akaun yang ditambah di tab Akaun dikira secara automatik."))
                        .font(.caption).foregroundStyle(.secondary)
                }
                ForEach(snapshot.accounts) { account in
                    PlanningAmountRow(title: account.name, cents: account.cents, tint: account.cents < 0 ? .red : .primary)
                }
            }
            if snapshot.owedToMe > 0 || snapshot.iOwe > 0 {
                Section(tr("朋友往来", "Friends", "Rakan")) {
                    if snapshot.owedToMe > 0 { PlanningAmountRow(title: tr("朋友欠我", "Friends owe me", "Rakan berhutang kepada saya"), cents: snapshot.owedToMe, sign: "+", tint: .green) }
                    if snapshot.iOwe > 0 { PlanningAmountRow(title: tr("我欠朋友", "I owe friends", "Saya berhutang kepada rakan"), cents: snapshot.iOwe, sign: "−", tint: .red) }
                }
            }
            itemSection(tr("其他资产", "Other assets", "Aset lain"), items: snapshot.items.filter { !$0.group.isLiability })
            itemSection(tr("负债", "Debts", "Hutang"), items: snapshot.items.filter(\.group.isLiability))
            Section {
                Button { adding = true } label: { Label(tr("添加资产或负债", "Add asset or debt", "Tambah aset atau hutang"), systemImage: "plus.circle.fill") }
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    if snapshot.setAside > 0 {
                        Text(tr("储蓄目标中的 \(money(snapshot.setAside)) 已在账户余额内，不重复计算。", LocalizedPhrase("\(money(snapshot.setAside)) in savings goals is already in your account balances, so it isn't added again."), "\(money(snapshot.setAside)) dalam matlamat simpanan sudah termasuk dalam baki akaun, jadi tidak ditambah lagi."))
                    }
                    Text(tr("其他资产和负债由你手动更新，三个月未更新会提示。", "You update other assets and debts yourself. Values untouched for three months are marked.", "Anda mengemas kini aset dan hutang lain sendiri. Nilai yang tidak dikemas kini selama tiga bulan ditanda."))
                }
            }
        }
        .yuejiListSurface()
        .navigationTitle(tr("净资产", "Net worth", "Nilai bersih"))
        .toolbar {
            Button { adding = true } label: { Image(systemName: "plus") }
                .accessibilityLabel(tr("添加资产或负债", "Add asset or debt", "Tambah aset atau hutang"))
        }
        .sheet(isPresented: $adding) { NetWorthItemEditor(original: nil).ledgerFeedback(modal: true) }
        .sheet(item: $editing) { item in NetWorthItemEditor(original: item).ledgerFeedback(modal: true) }
    }
    @ViewBuilder private func itemSection(_ title: String, items: [NetWorthItem]) -> some View {
        if !items.isEmpty {
            Section(title) {
                ForEach(items) { item in
                    Button { editing = item } label: { NetWorthItemRow(item: item, hidden: hideAmounts) }
                }
            }
        }
    }
}

private struct NetWorthItemRow: View {
    let item: NetWorthItem
    let hidden: Bool
    var body: some View {
        HStack(spacing: 12) {
            IslandIconTile(symbol: item.group.symbol, color: item.group.isLiability ? IslandPalette.coral : IslandPalette.mint, size: 30, filled: true)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name).foregroundStyle(.primary)
                if item.isStale() {
                    Label(tr("超过三个月未更新", "Not updated for 3 months", "Tidak dikemas kini 3 bulan"), systemImage: "clock.badge.exclamationmark")
                        .font(.caption).foregroundStyle(.orange)
                } else {
                    Text(item.group.label).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Text(hidden ? "•••" : (item.group.isLiability ? "−" : "") + money(item.cents))
                .monospacedDigit().foregroundStyle(item.group.isLiability ? Color.red : Color.primary)
        }
    }
}

private struct NetWorthItemEditor: View {
    @Environment(\.locale) private var uiLocale
    @EnvironmentObject private var model: LedgerModel
    @Environment(\.dismiss) private var dismiss
    let original: NetWorthItem?
    @State private var name = ""
    @State private var group = NetWorthGroup.investment
    @State private var amount = ""
    @State private var note = ""
    @State private var initialized = false
    @State private var confirmingDelete = false
    @State private var error: String?
    var body: some View {
        let _ = uiLocale.identifier
        NavigationStack {
            Form {
                Section {
                    TextField(tr("名称，例如 ASB 或 PTPTN", "Name, for example ASB or PTPTN", "Nama, contohnya ASB atau PTPTN"), text: $name)
                    Picker(tr("类型", "Type", "Jenis"), selection: $group) {
                        Section(tr("资产", "Assets", "Aset")) {
                            ForEach(NetWorthGroup.allCases.filter { !$0.isLiability }) { Label($0.label, systemImage: $0.symbol).tag($0) }
                        }
                        Section(tr("负债", "Debts", "Hutang")) {
                            ForEach(NetWorthGroup.allCases.filter(\.isLiability)) { Label($0.label, systemImage: $0.symbol).tag($0) }
                        }
                    }
                    HStack {
                        Text(group.isLiability ? tr("尚欠金额", "Amount owed", "Amaun terhutang") : tr("目前价值", "Current value", "Nilai semasa"))
                        Spacer()
                        TextField("0.00", text: $amount).keyboardType(.decimalPad).multilineTextAlignment(.trailing).monospacedDigit()
                    }
                }
                Section(tr("备注", "Note", "Nota")) {
                    TextField(tr("可选", "Optional", "Pilihan"), text: $note, axis: .vertical)
                }
                if original != nil {
                    Section {
                        Button(tr("删除", "Delete", "Padam"), role: .destructive) { confirmingDelete = true }
                    }
                }
            }
            .yuejiListSurface().yuejiSheetSurface()
            .navigationTitle(original == nil ? tr("添加资产或负债", "Add asset or debt", "Tambah aset atau hutang") : tr("更新金额", "Update value", "Kemas kini nilai"))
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
            }
            .confirmationDialog(tr("删除这一项？", "Delete this item?", "Padam item ini?"), isPresented: $confirmingDelete, titleVisibility: .visible) {
                Button(tr("删除", "Delete", "Padam"), role: .destructive) { delete() }
            }
            .alert(tr("请检查", "Please check", "Sila semak"), isPresented: planningAlert($error)) { Button("OK") {} } message: { Text(error ?? "") }
        }
    }
    private func save() {
        do {
            let cents = amount.trimmingCharacters(in: .whitespaces).isEmpty ? 0 : try toCents(amount)
            var item = original ?? NetWorthItem(name: "", group: group, cents: 0)
            item.name = name.trimmingCharacters(in: .whitespacesAndNewlines); item.group = group; item.cents = cents
            item.note = note.trimmingCharacters(in: .whitespacesAndNewlines); item.updatedAt = Date()
            try item.validate()
            let saved = item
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
        let forecast = model.ledger.cashForecast()
        let monthEnd = Calendar.current.dateInterval(of: .month, for: Date()).map { $0.end.addingTimeInterval(-1) } ?? Date()
        List {
            if model.ledger.bankAccounts.isEmpty {
                IslandEmptyState(title: tr("先添加账户", "Add an account first", "Tambah akaun dahulu"),
                                 message: tr("预测从你在「账户」页记录的余额开始。", "The forecast starts from the balances on the Accounts tab.", "Ramalan bermula daripada baki di tab Akaun."),
                                 mood: .sleepy) { EmptyView() }
                    .listRowBackground(Color.clear)
            } else {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(tr("预计 \(monthEnd.formatted(date: .abbreviated, time: .omitted)) 余额", LocalizedPhrase("Expected on \(monthEnd.formatted(date: .abbreviated, time: .omitted))"), "Dijangka pada \(monthEnd.formatted(date: .abbreviated, time: .omitted))"))
                            .font(.subheadline).foregroundStyle(.secondary)
                        Text(money(forecast.end)).font(.largeTitle.bold()).monospacedDigit()
                            .foregroundStyle(forecast.end < 0 ? Color.red : Color.primary)
                        if let lowest = forecast.lowest, lowest.balance < 0 {
                            Label(tr("约 \(lowest.date.formatted(date: .abbreviated, time: .omitted)) 可能透支", LocalizedPhrase("May run short around \(lowest.date.formatted(date: .abbreviated, time: .omitted))"), "Mungkin tidak cukup sekitar \(lowest.date.formatted(date: .abbreviated, time: .omitted))"),
                                  systemImage: "exclamationmark.triangle.fill")
                                .font(.subheadline).foregroundStyle(.orange)
                        }
                    }
                    .padding(.vertical, 6)
                    if forecast.timeline.count > 1 { ForecastChart(forecast: forecast).frame(height: 160) }
                }
                Section {
                    PlanningAmountRow(title: tr("目前账户余额", "In your accounts now", "Dalam akaun sekarang"), cents: forecast.start)
                    PlanningAmountRow(title: tr("固定消费", "Upcoming bills", "Bil akan datang"), cents: forecast.billTotal, sign: "−", tint: .red)
                    PlanningAmountRow(title: tr("日常消费（\(money(forecast.dailySpending))／天 × \(forecast.days) 天）", LocalizedPhrase("Everyday spending (\(money(forecast.dailySpending))/day × \(forecast.days) days)"), "Belanja harian (\(money(forecast.dailySpending))/hari × \(forecast.days) hari)"),
                                      cents: forecast.spendingTotal, sign: "−", tint: .red)
                    PlanningAmountRow(title: tr("预计收入", "Expected income", "Pendapatan dijangka"), cents: forecast.incomeTotal, sign: "+", tint: .green)
                }
                if !forecast.bills.isEmpty {
                    Section(tr("本月剩余固定消费", "Bills left this month", "Bil berbaki bulan ini")) {
                        ForEach(forecast.bills) { bill in
                            PlanningAmountRow(title: bill.date.formatted(.dateTime.day().month()) + " · " + bill.name, cents: bill.myr ?? 0)
                        }
                    }
                }
                if !forecast.income.isEmpty {
                    Section(tr("预计收入", "Expected income", "Pendapatan dijangka")) {
                        ForEach(forecast.income) { income in
                            PlanningAmountRow(title: income.date.formatted(.dateTime.day().month()) + " · " + income.source, cents: income.cents, tint: .green)
                        }
                    }
                }
                Section {
                    EmptyView()
                } footer: {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(tr("日常消费按过去 60 天的平均值估算，不含固定消费和旅行账本。预计收入来自过去三个月中至少两个月手动记录的工资、生活费或兼职收入。", "Everyday spending is your average over the last 60 days, without bills and travel books. Expected income is salary, allowance or part-time income you recorded by hand in at least two of the last three months.", "Belanja harian ialah purata 60 hari lalu, tanpa bil dan buku perjalanan. Pendapatan dijangka ialah gaji, elaun atau kerja sambilan yang direkod sendiri dalam sekurang-kurangnya dua daripada tiga bulan lalu."))
                        if forecast.unconvertedBills > 0 {
                            Text(tr("\(forecast.unconvertedBills) 项外币固定消费没有汇率，未计入。", LocalizedPhrase("\(forecast.unconvertedBills) foreign-currency bills have no saved rate and aren't counted."), "\(forecast.unconvertedBills) bil mata wang asing tiada kadar dan tidak dikira."))
                        }
                        Text(tr("这只是估算，不会改变任何记录。", "This is an estimate and changes no records.", "Ini anggaran dan tidak mengubah sebarang rekod."))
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
    var body: some View {
        Chart {
            ForEach(forecast.timeline) { day in
                AreaMark(x: .value("Day", day.date, unit: .day), y: .value("Balance", Double(day.balance) / 100))
                    .foregroundStyle(IslandTheme.accent.opacity(0.15))
                LineMark(x: .value("Day", day.date, unit: .day), y: .value("Balance", Double(day.balance) / 100))
                    .foregroundStyle(IslandTheme.accent)
                    .interpolationMethod(.monotone)
            }
            if (forecast.lowest?.balance ?? 0) < 0 {
                RuleMark(y: .value("Zero", 0.0)).foregroundStyle(.red.opacity(0.6)).lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
            }
        }
        .chartXAxis { AxisMarks(values: .stride(by: .day, count: 7)) { _ in AxisGridLine(); AxisValueLabel(format: .dateTime.day()) } }
        .accessibilityLabel(tr("余额走势", "Balance trend", "Arah baki"))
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
    @State private var year = Calendar.current.component(.year, from: Date())
    @State private var adding: TaxReliefClaimDraft?
    private var years: [Int] { Array((2025...max(2026, Calendar.current.component(.year, from: Date()))).reversed()) }
    private var dismissed: Set<String> { Set(dismissedText.split(separator: ",").map(String.init)) }
    var body: some View {
        let _ = uiLocale.identifier
        let summary = model.ledger.taxReliefSummary(year: year)
        let suggestions = model.ledger.taxReliefSuggestions(year: year, dismissed: dismissed)
        let used = summary.filter { $0.recorded > 0 }.count
        List {
            Section {
                Picker(tr("课税年度", "Year of assessment", "Tahun taksiran"), selection: $year) {
                    ForEach(years, id: \.self) { Text("YA \(String($0))").tag($0) }
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text(tr("可申报合计", "Claimable so far", "Boleh dituntut setakat ini")).font(.subheadline).foregroundStyle(.secondary)
                    Text(money(summary.reduce(0) { $0 + $1.claimable })).font(.largeTitle.bold()).monospacedDigit()
                    Text(tr("\(summary.count) 个项目中 \(used) 个已有记录", LocalizedPhrase("\(used) of \(summary.count) reliefs have records"), "\(used) daripada \(summary.count) pelepasan ada rekod"))
                        .font(.footnote).foregroundStyle(.secondary)
                }
                .padding(.vertical, 6)
            } footer: {
                Text(tr("上限按已公布的 YA2025／YA2026 指南预设，并非 LHDN 官方表格；报税前请到 hasil.gov.my 核对。点进项目可修改上限。", "Limits follow published YA2025 and YA2026 guides, not an official LHDN table. Check hasil.gov.my before filing. Open an item to change its limit.", "Had mengikut panduan TT2025 dan TT2026 yang diterbitkan, bukan jadual rasmi LHDN. Semak hasil.gov.my sebelum memfail. Buka item untuk menukar had."))
            }
            if !suggestions.isEmpty {
                Section {
                    ForEach(suggestions.prefix(8)) { suggestion in
                        TaxReliefSuggestionRow(suggestion: suggestion) {
                            adding = TaxReliefClaimDraft(category: suggestion.category, expense: suggestion.expense)
                        } dismiss: {
                            dismissedText = (dismissed.union([suggestion.expense.id])).sorted().joined(separator: ",")
                        }
                    }
                } header: {
                    Text(tr("可能可以申报", "Might qualify", "Mungkin layak"))
                } footer: {
                    Text(tr("根据商户类型和名称判断，餐饮和地址不算在内。请自行确认是否符合条件；左滑可标记不适用。", "Based on the kind of shop and its name; food and street names are ignored. Check each one qualifies, or swipe left to mark it not eligible.", "Berdasarkan jenis kedai dan namanya; makanan dan nama jalan diabaikan. Semak setiap satu layak, atau leret ke kiri untuk tanda tidak layak."))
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
                EmptyView()
            } footer: {
                Text(tr("个人、配偶、子女及残障等身份类减免在报税表中直接填写，这里不记录。", "Status reliefs for yourself, your spouse, children and disability go straight on the tax form and aren't tracked here.", "Pelepasan status untuk diri, pasangan, anak dan OKU diisi terus dalam borang cukai dan tidak dijejak di sini."))
            }
        }
        .yuejiListSurface()
        .navigationTitle(tr("扣税整理", "Tax relief", "Pelepasan cukai"))
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                ShareLink(item: model.ledger.taxReliefReport(year: year)) { Image(systemName: "square.and.arrow.up") }
                    .accessibilityLabel(tr("分享摘要", "Share summary", "Kongsi ringkasan"))
                Button { adding = TaxReliefClaimDraft(category: "lifestyle", year: year) } label: { Image(systemName: "plus") }
                    .accessibilityLabel(tr("添加项目", "Add item", "Tambah item"))
            }
        }
        .sheet(item: $adding) { draft in TaxReliefClaimEditor(original: nil, draft: draft).ledgerFeedback(modal: true) }
    }
}

private struct TaxReliefLineRow: View {
    let line: TaxReliefLine
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            IslandIconTile(symbol: line.category.symbol, color: taxReliefThemeColor(line.category.theme), size: 30, filled: true)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    Text(line.category.name).foregroundStyle(.primary)
                    Spacer(minLength: 8)
                    if line.limit.map({ line.recorded >= $0 }) == true {
                        Image(systemName: "checkmark.seal.fill").foregroundStyle(IslandPalette.mint)
                            .accessibilityLabel(tr("已达上限", "Limit reached", "Had dicapai"))
                    }
                }
                HStack {
                    Text(money(line.claimable)).foregroundStyle(line.recorded > 0 ? Color.primary : Color.secondary)
                    Spacer()
                    if let limit = line.limit {
                        Text(tr("上限", "Limit", "Had") + " " + money(limit)).foregroundStyle(.secondary)
                    }
                }
                .font(.subheadline.monospacedDigit())
                if let limit = line.limit, limit > 0 {
                    SpendingMeter(value: line.claimable, total: limit, color: taxReliefColor(line))
                }
            }
        }
        .padding(.vertical, 4)
    }
}

private struct TaxReliefSuggestionRow: View {
    let suggestion: TaxReliefSuggestion
    let add: () -> Void
    let dismiss: () -> Void
    var body: some View {
        HStack(spacing: 12) {
            IslandIconTile(symbol: TaxRelief.category(suggestion.category)?.symbol ?? "doc.text",
                           color: taxReliefThemeColor(TaxRelief.theme(of: TaxRelief.category(suggestion.category)?.parent ?? suggestion.category)),
                           size: 30, filled: true)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(suggestion.expense.displayName).lineLimit(1)
                Text(TaxRelief.name(suggestion.category)).font(.caption.weight(.medium)).foregroundStyle(IslandTheme.accent).lineLimit(1)
                Text(suggestion.expense.date.formatted(date: .abbreviated, time: .omitted) + " · " + tr("依据", "Matched", "Padanan") + " “" + suggestion.keyword + "”")
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            Text(money(suggestion.expense.personalSpending)).monospacedDigit()
            Button(action: add) { Image(systemName: "plus.circle.fill").font(.title3) }
                .buttonStyle(.borderless)
                .accessibilityLabel(tr("添加到扣税", "Add to tax relief", "Tambah ke pelepasan cukai"))
        }
        .swipeActions {
            Button(tr("不适用", "Not eligible", "Tidak layak"), action: dismiss).tint(.gray)
        }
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
                    if !category.detail.isEmpty { Text(category.detail).font(.caption).foregroundStyle(.secondary) }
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
                Text(limit.map(money) ?? "—").monospacedDigit().foregroundStyle(.secondary)
                Image(systemName: "pencil").foregroundStyle(.secondary)
            }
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
                            Text(claim.date.formatted(date: .abbreviated, time: .omitted)).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if claim.expenseID != nil { Image(systemName: "link").font(.caption).foregroundStyle(.secondary) }
                        Text(money(claim.cents)).monospacedDigit().foregroundStyle(.primary)
                    }
                }
            }
            if claims.isEmpty && isMain {
                Text(tr("还没有记录。", "Nothing recorded yet.", "Belum ada rekod.")).font(.caption).foregroundStyle(.secondary)
            }
        } header: {
            Text(isMain ? tr("记录", "Records", "Rekod") : part.name)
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
                IslandIconTile(symbol: item.symbol, color: color, size: isPart ? 24 : 30, filled: !isPart)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.name).foregroundStyle(.primary)
                    if isPart, let parent = item.parent {
                        Text(tr("包含在「\(TaxRelief.name(parent))」上限内", LocalizedPhrase("Part of the \(TaxRelief.name(parent)) limit"), "Sebahagian had \(TaxRelief.name(parent))"))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 8)
                if let limit = model.ledger.taxReliefLimit(item.id, year: year) {
                    Text(money(limit)).font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                }
                Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(IslandTheme.accent)
                    .opacity(selection == item.id ? 1 : 0)
            }
            .padding(.leading, isPart ? 20 : 0)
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
    init(category: String, year: Int) {
        self.category = category
        let calendar = Calendar.current
        // Adding to a past year starts on its last day rather than today.
        if calendar.component(.year, from: Date()) != year, let last = calendar.date(from: DateComponents(year: year, month: 12, day: 31)) { date = last }
    }
    init(category: String, expense: Expense) {
        self.category = category
        title = expense.displayName; cents = expense.personalSpending; date = expense.date; expenseID = expense.id
    }
    init(claim: TaxReliefClaim) {
        category = claim.category; title = claim.title; cents = claim.cents; date = claim.date
        expenseID = claim.expenseID; note = claim.note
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
    private var year: Int { Calendar.current.component(.year, from: date) }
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
                            Text(TaxRelief.name(category)).foregroundStyle(.secondary).lineLimit(1)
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
                    Text(tr("计入 YA \(String(year))。", LocalizedPhrase("Counts toward YA \(String(year))."), "Dikira untuk TT \(String(year))."))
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
                                .foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    if expenseID != nil {
                        Button(tr("取消关联", "Unlink", "Nyahpaut"), role: .destructive) { expenseID = nil }
                    }
                } footer: {
                    Text(tr("请保留收据；LHDN 可在之后七年内要求查看。", "Keep the receipt: LHDN can ask for it for seven years.", "Simpan resit: LHDN boleh memintanya selama tujuh tahun."))
                }
                Section(tr("备注", "Note", "Nota")) {
                    TextField(tr("可选，例如为谁支付", "Optional, for example who it was for", "Pilihan, contohnya untuk siapa"), text: $note, axis: .vertical)
                }
                if original != nil {
                    Section { Button(tr("删除", "Delete", "Padam"), role: .destructive) { confirmingDelete = true } }
                }
            }
            .yuejiListSurface().yuejiSheetSurface()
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
            }
            .confirmationDialog(tr("删除这一项？", "Delete this item?", "Padam item ini?"), isPresented: $confirmingDelete, titleVisibility: .visible) {
                Button(tr("删除", "Delete", "Padam"), role: .destructive) { delete() }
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
            try claim.validate()
            let saved = claim
            model.perform(key: "tax-claim", postRecurring: false, action: { [original] ledger in
                try ledger.saveTaxReliefClaim(saved, replacing: original)
            }, completion: { _ in model.showSaved(); dismiss() }, failure: { self.error = $0.localizedDescription })
        } catch { self.error = error.localizedDescription }
    }
    private func delete() {
        guard let original else { return }
        model.perform(key: "tax-claim", postRecurring: false, action: { ledger in
            try ledger.deleteTaxReliefClaim(original)
        }, completion: { _ in dismiss() }, failure: { self.error = $0.localizedDescription })
    }
}

// MARK: - Warranties

struct WarrantiesView: View {
    @Environment(\.locale) private var uiLocale
    @EnvironmentObject private var model: LedgerModel
    @State private var adding = false
    @State private var editing: WarrantyRecord?
    var body: some View {
        let _ = uiLocale.identifier
        let today = Calendar.current.startOfDay(for: Date())
        let active = model.ledger.warranties.filter { $0.expiresAt >= today }.sorted { $0.expiresAt < $1.expiresAt }
        let expired = model.ledger.warranties.filter { $0.expiresAt < today }.sorted { $0.expiresAt > $1.expiresAt }
        List {
            if model.ledger.warranties.isEmpty {
                IslandEmptyState(title: tr("记录第一份保修", "Add your first warranty", "Tambah waranti pertama"),
                                 message: tr("手机、电器或电脑的保修到期前会提醒你。", "Get a reminder before the warranty on a phone, appliance or laptop ends.", "Dapatkan peringatan sebelum waranti telefon, perkakas atau komputer riba tamat."),
                                 mood: .happy) {
                    Button(tr("添加保修", "Add warranty", "Tambah waranti")) { adding = true }.yuejiPrimaryButton()
                }
                .listRowBackground(Color.clear)
            }
            if !active.isEmpty {
                Section(tr("保修中", "Covered", "Dilindungi")) {
                    ForEach(active) { record in Button { editing = record } label: { WarrantyRow(record: record) } }
                }
            }
            if !expired.isEmpty {
                Section(tr("已过期", "Ended", "Tamat")) {
                    ForEach(expired) { record in Button { editing = record } label: { WarrantyRow(record: record) } }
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
    }
}

private struct WarrantyRow: View {
    let record: WarrantyRecord
    var body: some View {
        let days = record.daysLeft()
        let tint: Color = days < 0 ? .secondary : days <= 30 ? .orange : IslandPalette.mint
        HStack(spacing: 12) {
            IslandIconTile(symbol: days < 0 ? "shield.slash.fill" : "checkmark.shield.fill", color: tint, size: 30, filled: true)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(record.item).foregroundStyle(.primary).lineLimit(1)
                Text([record.merchant, record.expiresAt.formatted(date: .abbreviated, time: .omitted)].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            Text(days < 0 ? tr("已过期", "Ended", "Tamat") : days == 0 ? tr("今天到期", "Ends today", "Tamat hari ini") : tr("剩 \(days) 天", LocalizedPhrase("\(days) days left"), "\(days) hari lagi"))
                .font(.subheadline.monospacedDigit()).foregroundStyle(tint)
        }
    }
}

private struct WarrantyEditor: View {
    @Environment(\.locale) private var uiLocale
    @EnvironmentObject private var model: LedgerModel
    @Environment(\.dismiss) private var dismiss
    let original: WarrantyRecord?
    @State private var item = ""
    @State private var merchant = ""
    @State private var purchasedAt = Date()
    /// Months of cover; 0 means a specific end date.
    @State private var months = 12
    @State private var expiresAt = Calendar.current.date(byAdding: .year, value: 1, to: Date()) ?? Date()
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
    private var end: Date { months > 0 ? (Calendar.current.date(byAdding: .month, value: months, to: purchasedAt) ?? purchasedAt) : expiresAt }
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
                            Text(end.formatted(date: .abbreviated, time: .omitted)).foregroundStyle(.secondary)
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
                                .foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    if expenseID != nil { Button(tr("取消关联", "Unlink", "Nyahpaut"), role: .destructive) { expenseID = nil } }
                    TextField(tr("序列号（可选）", "Serial number (optional)", "Nombor siri (pilihan)"), text: $serial)
                    TextField(tr("备注，例如保修卡位置", "Note, for example where the card is kept", "Nota, contohnya tempat kad disimpan"), text: $note, axis: .vertical)
                }
                if original != nil {
                    Section { Button(tr("删除", "Delete", "Padam"), role: .destructive) { confirmingDelete = true } }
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
                guard let original else { return }
                item = original.item; merchant = original.merchant; purchasedAt = original.purchasedAt
                expiresAt = original.expiresAt; months = 0
                expenseID = original.expenseID; serial = original.serialNumber; note = original.note
                reminds = original.remindDaysBefore != nil; leadDays = original.remindDaysBefore ?? 30
            }
            .confirmationDialog(tr("删除这份保修？", "Delete this warranty?", "Padam waranti ini?"), isPresented: $confirmingDelete, titleVisibility: .visible) {
                Button(tr("删除", "Delete", "Padam"), role: .destructive) { delete() }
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
