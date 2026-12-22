import SwiftUI
import UniformTypeIdentifiers
import UIKit

private struct BankWalletCard: View {
    let account: BankAccount
    let balance: Int
    var collapsed = false
    @ScaledMetric(relativeTo: .body) private var cardHeight = 220
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    var appeared = true
    private var bank: String { account.institution ?? account.name }
    private var isWise: Bool { bank.caseInsensitiveCompare("Wise") == .orderedSame }
    private var brandColor: Color {
        if isWise { return Color(red: 0.48, green: 0.72, blue: 0.18) }
        if bank == "GrabPay" { return Color(red: 0.02, green: 0.55, blue: 0.28) }
        if bank == "ShopeePay" { return Color(red: 0.93, green: 0.29, blue: 0.15) }
        switch logo {
        case "BankMaybank": return Color(red: 1, green: 0.76, blue: 0.08)
        case "BankPublic", "BankCIMB", "BankHSBC", "BankOCBC", "BankBoost", "BankBankIslam":
            return Color(red: 0.94, green: 0.10, blue: 0.20)
        case "BankAmBank": return Color(red: 0.98, green: 0.39, blue: 0.09)
        case "BankAEON", "BankGX": return Color(red: 0.68, green: 0.30, blue: 0.95)
        case "BankStandardChartered", "BankKAF": return Color(red: 0.10, green: 0.76, blue: 0.47)
        case "BankRyt": return Color(red: 0.68, green: 0.84, blue: 0.16)
        case "BankTNG": return Color(red: 0.06, green: 0.57, blue: 1)
        case "BankYouTrip": return Color(red: 0.43, green: 0.22, blue: 0.67)
        case "BankRHB", "BankHongLeong", "BankUOB", "BankAffin", "BankAlliance", "BankAlRajhi":
            return Color(red: 0.12, green: 0.43, blue: 0.90)
        default: return Color(red: 0.27, green: 0.49, blue: 0.65)
        }
    }
    private var logo: String? {
        if bank.hasPrefix("Public") { return "BankPublic" }
        if account.institution?.hasPrefix("Alliance") == true { return "BankAlliance" }
        switch financialProvider(account.institution ?? "") {
        case "Maybank": return "BankMaybank"
        case "CIMB": return "BankCIMB"
        case "Hong Leong": return "BankHongLeong"
        case "GXBank": return "BankGX"
        case "RHB": return "BankRHB"
        case "AmBank": return "BankAmBank"
        case "Affin Bank": return "BankAffin"
        case "Alliance Bank": return "BankAlliance"
        case "HSBC": return "BankHSBC"
        case "OCBC": return "BankOCBC"
        case "UOB": return "BankUOB"
        case "Standard Chartered": return "BankStandardChartered"
        case "Bank Islam": return "BankBankIslam"
        case "Al Rajhi": return "BankAlRajhi"
        case "Boost Bank": return "BankBoost"
        case "AEON Bank": return "BankAEON"
        case "Ryt Bank": return "BankRyt"
        case "KAF Digital Bank": return "BankKAF"
        case "TNG": return "BankTNG"
        case "YouTrip": return "BankYouTrip"
        default: return nil
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Text(account.name).font(.headline).lineLimit(1).minimumScaleFactor(0.75)
                Spacer(minLength: 0)
                if let logo {
                    Image(logo).resizable().scaledToFit().frame(width: 44, height: 26)
                        .padding(4).background(.white, in: RoundedRectangle(cornerRadius: 6))
                        .accessibilityHidden(true)
                } else if isWise {
                    Text("Wise").font(.title3.bold()).accessibilityHidden(true)
                } else if MalaysianBanks.walletsAndPayments.contains(bank) {
                    Image(systemName: "wallet.pass.fill").font(.title3).accessibilityHidden(true)
                } else {
                    Image(systemName: "building.columns.fill").font(.title3).accessibilityHidden(true)
                }
            }.frame(minHeight: 34)
            if !collapsed {
                Spacer(minLength: 20)
                Text(bank).font(.caption).foregroundStyle(.white.opacity(0.85))
                Text(money(appeared || reduceMotion ? balance : 0)).font(.system(.largeTitle, design: .rounded, weight: .semibold))
                    .monospacedDigit().contentTransition(.numericText())
                    .animation(reduceMotion || !ElegantMotion.enabled ? nil : YueJiMotion.content, value: balance)
                    .animation(reduceMotion || !ElegantMotion.enabled ? nil : YueJiMotion.entrance, value: appeared)
                    .accessibilityLabel(money(balance))
                    .minimumScaleFactor(0.65).lineLimit(1)
                Spacer(minLength: 20)
                HStack {
                    Text(tr("账面余额 · MYR", "Recorded balance · MYR", "Baki direkod · MYR"))
                    Spacer()
                    if let suffix = account.automaticSuffix, !suffix.isEmpty {
                        Text("•••• " + suffix).monospacedDigit()
                    }
                }.font(.caption).foregroundStyle(.white.opacity(0.85))
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 20).padding(.top, 14).padding(.bottom, collapsed ? 26 : 20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: collapsed ? nil : cardHeight)
        .background(BankBreathingBackground(brand: brandColor))
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(.white.opacity(0.25), lineWidth: 0.75))
        .opacity(appeared || reduceMotion ? 1 : 0)
        .offset(y: appeared || reduceMotion ? 0 : 14)
        .animation(reduceMotion || !ElegantMotion.enabled ? nil : YueJiMotion.entrance, value: appeared)
        .accessibilityElement(children: .combine)
    }
}

private struct BankBreathingBackground: View {
    let brand: Color
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        // Static lighting keeps card lists idle during tab transitions and UI interaction.
        let breath = 0.5
            GeometryReader { geometry in
                ZStack {
                    Color(red: 0.025, green: 0.035, blue: 0.055)
                    LinearGradient(colors: [brand.opacity(0.48), brand.opacity(0.10)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                    if !reduceTransparency && contrast != .increased {
                        RadialGradient(colors: [brand.opacity(0.25 + breath * 0.14), .clear],
                                       center: UnitPoint(x: 0.88, y: 0.12), startRadius: 0,
                                       endRadius: geometry.size.width * (0.65 + breath * 0.20))
                        RadialGradient(colors: [brand.opacity(0.12 + breath * 0.08), .clear],
                                       center: .bottomLeading, startRadius: 0,
                                       endRadius: geometry.size.width * 0.65)
                    }
                }
            }
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}

private struct BankCardPressStyle: ButtonStyle {
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed && !reduceMotion && ElegantMotion.enabled ? 0.985 : 1)
            .opacity(configuration.isPressed ? 0.9 : 1)
            .animation(reduceMotion || !ElegantMotion.enabled ? nil : YueJiMotion.press, value: configuration.isPressed)
    }
}

struct BankAccountPicker: View {
    @EnvironmentObject var model: LedgerModel
    @Binding var selection: String?
    var unassignedTitle: String? = nil
    var body: some View {
        Picker(tr("资金账户", "Money account", "Akaun wang"), selection: $selection) {
            Text(unassignedTitle ?? tr("未分配账户", "Unassigned", "Belum ditetapkan")).tag(String?.none)
            ForEach(model.ledger.bankAccounts) { account in
                Text(account.name).tag(Optional(account.id))
            }
        }.accessibilityIdentifier("transaction.bankAccount")
    }
}

struct BankAccountsView: View {
    @EnvironmentObject var model: LedgerModel
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @Namespace private var walletTransition
    @State private var adding = false
    private enum Tool: Hashable { case investment, parking }
    @State private var tool: Tool?

    private func moveAccount(_ id: String, by offset: Int) {
        model.perform(key: "account-order", action: { ledger in
            guard let index = ledger.bankAccounts.firstIndex(where: { $0.id == id }),
                  ledger.bankAccounts.indices.contains(index + offset) else { return }
            ledger.bankAccounts.swapAt(index, index + offset)
        })
    }

    private func cardLink(_ account: BankAccount, balance: Int, collapsed: Bool = false) -> some View {
        NavigationLink {
            if #available(iOS 18.0, *), !reduceMotion {
                BankAccountDetail(accountID: account.id)
                    .navigationTransition(.zoom(sourceID: account.id, in: walletTransition))
            } else {
                BankAccountDetail(accountID: account.id)
            }
        } label: {
            if #available(iOS 18.0, *), !reduceMotion {
                BankWalletCard(account: account, balance: balance, collapsed: collapsed)
                    .matchedTransitionSource(id: account.id, in: walletTransition)
            } else {
                BankWalletCard(account: account, balance: balance, collapsed: collapsed)
            }
        }
        .buttonStyle(BankCardPressStyle())
        .accessibilityLabel(account.name + ", " + money(balance))
        .accessibilityHint(tr("查看账户详情", "View account details", "Lihat butiran akaun"))
        .accessibilityAction(named: Text(tr("上移", "Move up", "Alih ke atas"))) {
            moveAccount(account.id, by: -1)
        }
        .accessibilityAction(named: Text(tr("下移", "Move down", "Alih ke bawah"))) {
            moveAccount(account.id, by: 1)
        }
    }
    var body: some View {
        let balances = Dictionary(uniqueKeysWithValues: model.ledger.bankAccounts.map { ($0.id, model.ledger.bankBalance($0)) })
        NavigationStack {
            List {
                Section {
                    LabeledContent(tr("账面总余额", "Recorded balance", "Baki direkod"),
                                   value: money(balances.values.reduce(0, +)))
                        .font(.headline).monospacedDigit()
                }
                if model.ledger.bankAccounts.isEmpty {
                    IslandEmptyState(title: tr("还没有账户", "No accounts yet", "Belum ada akaun"),
                                     message: tr("加入银行或电子钱包账户，余额会随每笔收支更新。", "Add a bank or e-wallet account and its balance follows every payment.", "Tambah akaun bank atau e-dompet dan bakinya mengikut setiap bayaran.")) {
                        Button(tr("添加账户", "Add account", "Tambah akaun")) { adding = true }.yuejiActionButton()
                    }
                    .listRowBackground(Color.clear)
                } else {
                Section(tr("我的账户", "My accounts", "Akaun saya")) {
                    ForEach(model.ledger.bankAccounts) { account in
                        cardLink(account, balance: balances[account.id] ?? account.openingCents)
                        .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
                        .listRowBackground(Color.clear).listRowSeparator(.hidden)
                    }.onMove { offsets, destination in
                        let originalIDs = model.ledger.bankAccounts.map(\.id)
                        var orderedIDs = originalIDs
                        orderedIDs.move(fromOffsets: offsets, toOffset: destination)
                        let savedIDs = orderedIDs
                        model.perform(key: "account-order", action: { ledger in
                            guard ledger.bankAccounts.map(\.id) == originalIDs else {
                                throw LedgerError.invalid(tr("账户已变化，请重试排序。", "Accounts changed; reorder again.", "Akaun berubah; susun semula."))
                            }
                            let byID = Dictionary(uniqueKeysWithValues: ledger.bankAccounts.map { ($0.id, $0) })
                            ledger.bankAccounts = savedIDs.compactMap { byID[$0] }
                        })
                    }.moveDisabled(model.isWorking("account-order"))
                }
                }
                Section {
                    NavigationLink { BankTransfersView() } label: {
                        Label(tr("转账／TNG 充值", "Transfers / TNG top-ups", "Pindahan / tambah nilai TNG"), systemImage: "arrow.left.arrow.right")
                    }.accessibilityIdentifier("bankAccount.transfers")
                    NavigationLink { TNGInboxView(reviewFilter: .account) } label: {
                        Label(tr("核对自动记录的账户", "Review automatic entry accounts", "Semak akaun rekod automatik"), systemImage: "arrow.triangle.branch")
                    }
                }.font(.footnote).foregroundStyle(.secondary)
            }
            .yuejiDashboardSurface()
            .animation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.85), value: model.ledger.bankAccounts.map(\.id))
            .navigationTitle(tr("账户", "Accounts", "Akaun"))
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                    Button { tool = .investment } label: {
                        Label(tr("投资", "Investments", "Pelaburan"), systemImage: "chart.line.uptrend.xyaxis")
                    }
                    Button { tool = .parking } label: {
                        Label(tr("停车助手", "Parking assistant", "Pembantu parkir"), systemImage: "parkingsign.circle")
                    }
                    } label: { Image(systemName: "square.grid.2x2") }
                    .accessibilityLabel(tr("账户工具", "Account tools", "Alat akaun"))
                    .accessibilityIdentifier("bankAccount.tools")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { adding = true } label: { Image(systemName: "plus.circle.fill") }
                        .accessibilityLabel(tr("添加账户", "Add account", "Tambah akaun"))
                        .accessibilityIdentifier("bankAccount.add")
                }
            }
            .sheet(isPresented: $adding) { BankAccountEditor() }
            .navigationDestination(item: $tool) { destination in
                switch destination {
                case .investment: InvestmentWatchView()
                case .parking: ParkingView()
                }
            }
        }
    }
}

private struct BankAccountDetail: View {
    @EnvironmentObject var model: LedgerModel
    @Environment(\.dismiss) private var dismiss
    let accountID: String
    private enum Editor: String, Identifiable {
        case account, interest
        var id: String { rawValue }
    }
    @State private var editor: Editor?
    @State private var deleting = false
    @State private var deletionError: String?
    var body: some View {
        List {
            if let account = model.ledger.bankAccounts.first(where: { $0.id == accountID }) {
                BankWalletCard(account: account, balance: model.ledger.bankBalance(account))
                    .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
                    .listRowBackground(Color.clear).listRowSeparator(.hidden)
                Section {
                    LabeledContent(tr("账面余额", "Recorded balance", "Baki direkod"), value: money(model.ledger.bankBalance(account)))
                        .font(.title3).monospacedDigit()
                    LabeledContent(tr("期初余额", "Opening balance", "Baki awal"), value: money(account.openingCents))
                    LabeledContent(tr("期初时间", "Opening date", "Tarikh awal")) { Text(account.openingDate, format: .dateTime.year().month().day().hour().minute()) }
                    Button(tr("编辑账户", "Edit account", "Edit akaun")) { editor = .account }
                    Button(tr("删除账户", "Delete account", "Padam akaun"), role: .destructive) { deleting = true }
                        .accessibilityIdentifier("bankAccount.delete")
                } footer: {
                    Text(tr("期初余额指此时间之前的余额；更早的收支不会重复计入。", "Opening balance is the balance just before this time; earlier entries are not counted again.", "Baki awal ialah baki sebelum masa ini; rekod lebih awal tidak dikira semula."))
                }
                Section(tr("已分配的支出", "Assigned spending", "Belanja ditetapkan")) {
                    let spending: [Expense] = model.ledger.expenses.filter { $0.bankAccountID == accountID }.sorted { $0.date > $1.date }
                    if spending.isEmpty {
                        Text(tr("还没有支出", "No spending yet", "Belum ada belanja")).foregroundStyle(.secondary)
                    }
                    ForEach(spending) { entry in
                        NavigationLink {
                            ExpenseDetailView(id: entry.id, embeddedInNavigation: true)
                        } label: {
                            LabeledContent {
                                TransactionAmount(cents: entry.cents, direction: .outgoing)
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(entry.displayName).foregroundStyle(.primary)
                                    Text(dateLabel(entry.date)).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
                Section(tr("已分配的收入", "Assigned income", "Pendapatan ditetapkan")) {
                    Button { editor = .interest } label: {
                        Label(tr("记录银行利息", "Record bank interest", "Rekod faedah bank"), systemImage: "percent")
                    }.accessibilityIdentifier("bankAccount.interest")
                    ForEach(model.ledger.incomes.filter { $0.bankAccountID == accountID }.sorted { $0.date > $1.date }) { entry in
                        NavigationLink {
                            IncomeDetailView(id: entry.id)
                        } label: {
                            LabeledContent {
                                TransactionAmount(cents: entry.cents, direction: .incoming)
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(entry.source).foregroundStyle(.primary)
                                    Text(dateLabel(entry.date)).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
                if model.ledger.tngNotices.contains(where: { $0.bankAccountID == accountID && $0.status == "creditReturn" }) {
                    Section(tr("退回多收款", "Excess receipts returned", "Lebihan penerimaan dipulangkan")) {
                        ForEach(model.ledger.tngNotices.filter { $0.bankAccountID == accountID && $0.status == "creditReturn" }.sorted { $0.date > $1.date }) { payment in
                            NavigationLink { TNGNoticeView(id: payment.id) } label: {
                                LabeledContent {
                                    TransactionAmount(cents: payment.cents ?? 0, direction: .outgoing)
                                } label: {
                                    VStack(alignment: .leading) {
                                        Text(payment.party ?? payment.provider)
                                        Text(dateLabel(payment.date)).font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                    }
                }
                let refunds = model.ledger.expenses.flatMap { entry in
                    (entry.refunds ?? []).filter { entry.refundAccountID($0) == accountID }.map { (entry: entry, refund: $0) }
                }.sorted { $0.refund.date > $1.refund.date }
                if !refunds.isEmpty {
                    Section(tr("退款到账", "Refunds received", "Bayaran balik diterima")) {
                        ForEach(refunds, id: \.refund.id) { item in
                            NavigationLink { RefundsView(expenseID: item.entry.id) } label: {
                                LabeledContent(item.entry.displayName, value: "+" + money(item.refund.cents))
                            }
                        }
                    }
                }
                Section {
                    ForEach(model.ledger.tngNotices.filter {
                        $0.bankAccountID == accountID && $0.kind == "incoming" && $0.status != "ignored" && $0.resolution == nil
                    }.sorted { $0.date > $1.date }) { notice in
                        NavigationLink { TNGIncomingView(id: notice.id) } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                LabeledContent(notice.party ?? notice.provider, value: money(notice.cents ?? 0))
                                Text(dateLabel(notice.date, time: true)).font(.caption).foregroundStyle(.secondary)
                                Text(notice.status == "pending" && (notice.possibleDuplicate || notice.balanceHeldForReview == true)
                                     ? tr("需复核，未自动加余额", "Review required; not automatically credited", "Perlu semakan; baki belum ditambah automatik")
                                     : (notice.verifiedIncomingBalance == true || notice.provider == "TNG" || notice.isConfirmedIncome || ["reimbursement", "repayment", "settlement"].contains(notice.status)
                                        ? tr("已计入余额，用途见详情", "Included in balance; see details for purpose", "Termasuk dalam baki; lihat tujuan dalam butiran")
                                        : tr("待确认，尚未计入余额", "Awaiting review; not included in balance", "Menunggu semakan; belum termasuk dalam baki")))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                } header: {
                    Text(tr("到账通知", "Received money", "Wang diterima"))
                } footer: {
                    Text(tr("到账与收入不同：本人互转不计收入。早于期初时间的款项不重复计入余额。", "Receipts are not necessarily income: own transfers are excluded from income. Amounts before the opening date are not counted again.", "Penerimaan tidak semestinya pendapatan: pindahan sendiri dikecualikan. Amaun sebelum tarikh awal tidak dikira semula.")).font(.caption)
                }
                Section {
                    NavigationLink { StatementImportView(accountID: accountID) } label: {
                        Label(tr("导入月结单核对", "Reconcile statement", "Semak penyata"), systemImage: "doc.text.magnifyingglass")
                    }.accessibilityIdentifier("bankAccount.statement")
                    NavigationLink { BankTransfersView(accountID: accountID) } label: {
                        Label(tr("转账／充值记录", "Transfer history", "Sejarah pindahan"), systemImage: "arrow.left.arrow.right")
                    }
                }
            }
        }.yuejiListSurface().navigationTitle(tr("账户详情", "Account details", "Butiran akaun"))
        .confirmationDialog(tr("删除此账户？", "Delete this account?", "Padam akaun ini?"), isPresented: $deleting, titleVisibility: .visible) {
            Button(tr("删除账户", "Delete account", "Padam akaun"), role: .destructive) {
                model.perform(key: "delete-account-" + accountID, action: { ledger in
                    try ledger.deleteBankAccount(id: accountID)
                }, completion: { _ in dismiss() }, failure: { deletionError = $0.localizedDescription })
            }
        } message: {
            Text(tr("删除账户及其期初余额。有关联记录时会阻止删除，保留原账目。", "Deletes the account and its opening balance. Linked records prevent deletion and remain intact.", "Padam akaun dan baki awalnya. Rekod berkaitan menghalang pemadaman dan kekal."))
        }
        .alert(tr("无法删除", "Unable to delete", "Tidak dapat memadam"), isPresented: Binding(get: { deletionError != nil }, set: { if !$0 { deletionError = nil } })) {
            Button("OK") {}
        } message: { Text(deletionError ?? "") }
        // Present from the stable screen, not a lazily hosted List section.
        .sheet(item: $editor) { destination in
            if let account = model.ledger.bankAccounts.first(where: { $0.id == accountID }) {
                switch destination {
                case .account:
                    BankAccountEditor(original: account).environmentObject(model)
                case .interest:
                    IncomeEditor(initialKind: .interest, initialAccountID: account.id).environmentObject(model)
                }
            }
        }
    }
}

private struct BankTransfersView: View {
    @EnvironmentObject var model: LedgerModel
    var accountID: String? = nil
    @State private var adding = false
    @State private var editing: BankTransfer?
    private var transfers: [BankTransfer] {
        model.ledger.bankTransfers.filter { accountID == nil || $0.fromAccountID == accountID || $0.toAccountID == accountID }
            .sorted { $0.date == $1.date ? $0.id < $1.id : $0.date > $1.date }
    }
    private func name(_ id: String) -> String {
        model.ledger.bankAccounts.first(where: { $0.id == id })?.name ?? "—"
    }
    var body: some View {
        List {
            if transfers.isEmpty {
                IslandEmptyState(title: tr("还没有转账记录", "No transfers yet", "Belum ada pindahan"),
                                 message: tr("自己账户之间的转账和充值会列在这里，不算消费或收入。", "Transfers and top-ups between your own accounts are listed here. They aren't spending or income.", "Pindahan dan tambah nilai antara akaun sendiri disenaraikan di sini. Ia bukan belanja atau pendapatan."))
                    .listRowBackground(Color.clear)
            }
            ForEach(transfers) { transfer in
                Button { editing = transfer } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(name(transfer.fromAccountID) + " → " + name(transfer.toAccountID)).font(.headline)
                        HStack {
                            Text(dateLabel(transfer.date, time: true)).font(.caption).foregroundStyle(.secondary)
                            Spacer()
                            if let accountID {
                                TransactionAmount(cents: transfer.cents, direction: transfer.toAccountID == accountID ? .incoming : .outgoing)
                            } else {
                                // Both sides of an own-account transfer; no net income.
                                TransactionAmount(cents: transfer.cents, direction: .neutral)
                            }
                        }
                        if !transfer.note.isEmpty { Text(transfer.note).font(.caption).foregroundStyle(.secondary) }
                    }.foregroundStyle(.primary)
                }
            }
        }.yuejiListSurface()
        .navigationTitle(tr("转账／充值", "Transfers / top-ups", "Pindahan / tambah nilai"))
        .toolbar {
            Button { adding = true } label: { Image(systemName: "plus") }
                .accessibilityLabel(tr("记录转账", "Record transfer", "Rekod pindahan"))
                .disabled(model.ledger.bankAccounts.count < 2)
        }
        .safeAreaInset(edge: .bottom) {
            if model.ledger.bankAccounts.count < 2 {
                Text(tr("请先添加至少两个资金账户。", "Add at least two accounts first.", "Tambah sekurang-kurangnya dua akaun dahulu."))
                    .font(.footnote).padding().frame(maxWidth: .infinity).background(.regularMaterial)
            }
        }
        .sheet(isPresented: $adding) { BankTransferEditor(initialAccountID: accountID) }
        .sheet(item: $editing) { BankTransferEditor(original: $0) }
    }
}

enum OwnTransferRoute: Identifiable {
    case notice(TNGNotice), existing(BankTransfer)
    var id: String {
        switch self { case .notice(let notice): return "notice-" + notice.id; case .existing(let transfer): return "transfer-" + transfer.id }
    }
}

struct LedgerAccountTransferRow: View {
    @EnvironmentObject private var model: LedgerModel
    let transfer: BankTransfer
    @State private var editing = false
    private func name(_ id: String) -> String { model.ledger.bankAccounts.first { $0.id == id }?.name ?? "—" }
    var body: some View {
        Button { editing = true } label: {
            VStack(alignment: .leading, spacing: 8) {
                Label(tr("账户转账", "Account transfer", "Pindahan akaun"), systemImage: "arrow.left.arrow.right").font(.headline)
                HStack { Text(name(transfer.fromAccountID)); Spacer(); TransactionAmount(cents: transfer.cents, direction: .outgoing) }
                HStack { Text(name(transfer.toAccountID)); Spacer(); TransactionAmount(cents: transfer.cents, direction: .incoming) }
                Text(tr("不计收入或消费", "Excluded from income and spending", "Tidak dikira sebagai pendapatan atau belanja")).font(.caption).foregroundStyle(.secondary)
            }.foregroundStyle(.primary).padding(.vertical, 6)
        }.sheet(isPresented: $editing) { BankTransferEditor(original: transfer) }
    }
}

struct OwnTransferPresentation: ViewModifier {
    @Binding var route: OwnTransferRoute?
    /// Runs once the transfer form has closed, e.g. to close the review it was opened from.
    var onDismiss: (() -> Void)? = nil
    func body(content: Content) -> some View {
        content.sheet(item: $route, onDismiss: onDismiss) { route in
            switch route {
            case .notice(let notice): BankTransferEditor(notice: notice)
            case .existing(let transfer): BankTransferEditor(original: transfer)
            }
        }
    }
}

struct NoticeOwnTransferSection: View {
    @EnvironmentObject private var model: LedgerModel
    let notice: TNGNotice
    var onOpen: (OwnTransferRoute) -> Void
    private var transfer: BankTransfer? { model.ledger.bankTransfers.first { ($0.noticeIDs ?? []).contains(notice.id) } }
    var body: some View {
        if transfer != nil || notice.status == "ownTransfer" || notice.resolution == "ownTransfer" ||
            (notice.status == "recorded" && notice.kind != "incoming" && notice.settlementID == nil && notice.resolution == nil) {
            Section {
                Button(transfer == nil ? tr("自己的账户转账 / 充值", "Own-account transfer / top-up", "Pindahan akaun sendiri / tambah nilai") : tr("查看两边账户", "View both accounts", "Lihat kedua-dua akaun")) {
                    if let transfer { onOpen(.existing(transfer)) }
                    else { onOpen(.notice(notice)) }
                }
            }
        }
    }
}

struct BankTransferEditor: View {
    @EnvironmentObject var model: LedgerModel
    @Environment(\.dismiss) private var dismiss
    var original: BankTransfer? = nil
    var initialAccountID: String? = nil
    var notice: TNGNotice? = nil
    /// Set when opened from the add screen: saving closes that whole screen, not just this form.
    var onSaved: (() -> Void)? = nil
    @State private var countBeforeStart = false
    @State private var fromID = ""
    @State private var toID = ""
    @State private var amount = ""
    @State private var date = Date()
    @State private var note = ""
    @State private var draftID = UUID().uuidString
    @State private var initialized = false
    @State private var deleting = false
    @State private var error: String?
    @State private var pairedID = ""
    @State private var existingID = ""
    @State private var distinct = false
    /// Which way the linked notice moved money, as the person confirms it. It starts from the
    /// notice's wording (blank when unknown) and can be corrected, e.g. a reload worded as a payment.
    @State private var noticeIsIncoming: Bool? = nil
    private var noticeIncoming: Bool { noticeIsIncoming == true }
    /// Said while editing, before Save, when the notice's account is on the wrong side.
    private var accountMismatch: String? {
        guard let notice, let account = notice.bankAccountID, let incoming = noticeIsIncoming, existingID.isEmpty,
              !fromID.isEmpty, !toID.isEmpty, fromID != toID, account != (incoming ? toID : fromID) else { return nil }
        return model.ledger.ownTransferAccountMismatch(account: account, incoming: incoming, fromAccountID: fromID, toAccountID: toID)
    }
    private var requiredPairedID: String? { notice.flatMap { model.ledger.ownTransferPeerID(for: $0.id) } }
    private var duplicateNeedsReview: Bool { notice?.possibleDuplicate == true || model.notice(id: pairedID)?.possibleDuplicate == true }
    private var pairedNotices: [TNGNotice] {
        guard let notice else { return [] }
        return model.ledger.ownTransferPairCandidates(noticeID: notice.id, incoming: noticeIncoming)
    }
    private var existingTransfers: [BankTransfer] {
        guard let notice else { return [] }
        return model.ledger.bankTransfers.filter { transfer in
            transfer.cents == notice.cents && (transfer.noticeIDs ?? []).count < 2 &&
            (requiredPairedID.map { (transfer.noticeIDs ?? []).contains($0) } ?? true) &&
            !(transfer.noticeIDs ?? []).contains(notice.id) &&
            !(transfer.noticeIDs ?? []).contains(where: { id in model.notice(id: id).map { ($0.kind == "incoming") == noticeIncoming } ?? false }) &&
            (notice.bankAccountID == nil || notice.bankAccountID == (noticeIncoming ? transfer.toAccountID : transfer.fromAccountID))
        }.sorted { $0.date > $1.date }
    }
    private func accountName(_ id: String) -> String { model.ledger.bankAccounts.first { $0.id == id }?.name ?? "—" }
    /// The other side's notification when exactly one arrived within 30 minutes (bank out, wallet in),
    /// so one transfer takes both and neither is left to handle again.
    private func suggestedPairID(incoming: Bool) -> String? {
        guard let notice else { return nil }
        let near = model.ledger.ownTransferPairCandidates(noticeID: notice.id, incoming: incoming).filter { other in
            abs(other.date.timeIntervalSince(notice.date)) <= 30 * 60 &&
            (other.bankAccountID == nil || other.bankAccountID != notice.bankAccountID)
        }
        return near.count == 1 ? near[0].id : nil
    }
    /// A transfer already recorded from the other side within 30 minutes: this notice belongs to it.
    private func suggestedExistingID(incoming: Bool) -> String? {
        guard let notice, requiredPairedID == nil, let cents = notice.cents else { return nil }
        var near: [String] = []
        for transfer in model.ledger.bankTransfers {
            let linked: [String] = transfer.noticeIDs ?? []
            let side: String = incoming ? transfer.toAccountID : transfer.fromAccountID
            guard transfer.cents == cents, linked.count < 2, !linked.contains(notice.id),
                  abs(transfer.date.timeIntervalSince(notice.date)) <= 30 * 60 else { continue }
            if let account = notice.bankAccountID, account != side { continue }
            var otherSide = true
            for id in linked {
                guard let other = model.notice(id: id), (other.kind == "incoming") != incoming else { otherSide = false; break }
            }
            if otherSide { near.append(transfer.id) }
        }
        return near.count == 1 ? near[0] : nil
    }
    /// Fill the empty side with the paired notice's account.
    private func fillOtherAccountFromPair() {
        guard let pair = model.notice(id: pairedID), let other = pair.bankAccountID,
              other != notice?.bankAccountID, let incoming = noticeIsIncoming else { return }
        if incoming { if fromID.isEmpty { fromID = other } }
        else if toID.isEmpty { toID = other }
    }
    /// Where the notice came from, its account and amount, then its own words.
    private func noticeSummary(_ notice: TNGNotice) -> String {
        var parts: [String] = [sourceLabel(notice.provider)]
        if let account = notice.bankAccountID { parts.append(accountName(account)) }
        if let cents = notice.cents { parts.append(money(cents)) }
        let heading = parts.joined(separator: " · ")
        let wording = notice.body.trimmingCharacters(in: .whitespacesAndNewlines)
        return wording.isEmpty ? heading : heading + "\n“" + wording + "”"
    }
    private func transferTitle(_ transfer: BankTransfer) -> String {
        accountName(transfer.fromAccountID) + " → " + accountName(transfer.toAccountID) + " · " + dateLabel(transfer.date)
    }
    private var key: String { "bank-transfer-" + (original?.id ?? draftID) }
    private var saving: Bool { model.isWorking(key) }
    private var beforeOpening: Bool { !lateStarters.isEmpty }
    /// Accounts opened after this transfer: it would not change them.
    private var lateStarters: [BankAccount] {
        model.ledger.accountsStartingAfter(date, fromAccountID: fromID, toAccountID: toID)
    }
    /// The transfer already saved under this form, if any, which moving a start date must not count twice.
    private var savedTransferID: String? { original?.id ?? (existingID.isEmpty ? nil : existingID) }
    /// Offered only when moving the start back counts this transfer and nothing else.
    private var canCountBeforeStart: Bool {
        let late = lateStarters
        guard !late.isEmpty else { return false }
        for account in late where !model.ledger.openingMoveIsClean(accountID: account.id, to: date, ignoringTransferID: savedTransferID) {
            return false
        }
        return true
    }
    /// Close this form, or the whole add screen it was opened from.
    private func finishSave() {
        if let onSaved { onSaved() } else { dismiss() }
    }
    var body: some View {
        NavigationStack {
            Form {
                if let notice {
                    Section {
                        Picker(tr("这边通知", "This notification", "Notifikasi ini"), selection: $noticeIsIncoming) {
                            if notice.kind == "unknown" { Text(tr("请选择", "Choose", "Pilih")).tag(nil as Bool?) }
                            Text(tr("转出", "Money out", "Wang keluar")).tag(false as Bool?)
                            Text(tr("转入", "Money in", "Wang masuk")).tag(true as Bool?)
                        }
                    } footer: {
                        // The wording is shown so a reload that reads like a payment can be set to Money in.
                        Text(noticeSummary(notice)).lineLimit(4)
                    }
                }
                if notice != nil, !existingTransfers.isEmpty {
                    Section {
                        Picker(tr("这笔转账", "This transfer", "Pindahan ini"), selection: $existingID) {
                            Text(tr("新增转账", "New transfer", "Pindahan baharu")).tag("")
                            ForEach(existingTransfers) { transfer in
                                Text(transferTitle(transfer)).tag(transfer.id)
                            }
                        }
                    } footer: {
                        Text(tr("已记过请选择原转账，避免重复加减余额。", "Select the original transfer if already recorded to avoid duplicate balance changes.", "Pilih pindahan asal jika sudah direkod untuk mengelakkan perubahan baki berganda."))
                    }
                }
                Section {
                    Picker(tr("转出账户", "From account", "Akaun asal"), selection: $fromID) {
                        Text(tr("请选择", "Choose", "Pilih")).tag("")
                        ForEach(model.ledger.bankAccounts) { Text($0.name).tag($0.id) }
                    }
                    Picker(tr("转入账户", "To account", "Akaun penerima"), selection: $toID) {
                        Text(tr("请选择", "Choose", "Pilih")).tag("")
                        ForEach(model.ledger.bankAccounts) { Text($0.name).tag($0.id) }
                    }
                    TextField(tr("转账金额 MYR", "Transfer amount MYR", "Amaun pindahan MYR"), text: $amount).keyboardType(.decimalPad)
                        .disabled(!(original?.noticeIDs ?? []).isEmpty)
                    DatePicker(tr("转账时间", "Transfer date", "Tarikh pindahan"), selection: $date, in: ...Date())
                        .disabled(!(original?.noticeIDs ?? []).isEmpty)
                    TextField(tr("备注（可选）", "Note (optional)", "Nota (pilihan)"), text: $note)
                    if !fromID.isEmpty, !toID.isEmpty, let cents = try? toCents(amount) {
                        TransferBalancePreview(from: accountName(fromID), to: accountName(toID), cents: cents)
                    }
                    if let accountMismatch {
                        Label(accountMismatch, systemImage: "exclamationmark.triangle.fill")
                            .font(.footnote).foregroundStyle(.orange)
                    }
                } footer: {
                    Text(tr("同步记下两边余额变化，不计收入或消费。", "Records both balance changes, not income or spending.", "Merekod perubahan kedua-dua baki, bukan pendapatan atau belanja."))
                }.disabled(!existingID.isEmpty)
                // A TNG card is its own account: a reload moves money onto it, spending comes later.
                NavigationLink { BankAccountsView() } label: {
                    Text(model.ledger.bankAccounts.count < 2 ? tr("添加账户", "Add account", "Tambah akaun")
                         : tr("添加账户（如 TNG 实体卡）", "Add an account (e.g. a TNG card)", "Tambah akaun (cth. kad TNG)"))
                }
                if notice != nil, existingID.isEmpty, !pairedNotices.isEmpty {
                    Section {
                        Picker(requiredPairedID == nil
                               ? tr("另一边通知（可选）", "Other notification (optional)", "Notifikasi sebelah lagi (pilihan)")
                               : tr("已配对的另一边通知", "Paired notification", "Notifikasi berpasangan"), selection: $pairedID) {
                            if requiredPairedID == nil { Text(tr("只有这边通知", "Only this notification", "Notifikasi ini sahaja")).tag("") }
                            ForEach(pairedNotices) { other in Text(sourceLabel(other.provider) + " · " + dateLabel(other.date, time: true)).tag(other.id) }
                        }.disabled(requiredPairedID != nil)
                    }
                }
                if duplicateNeedsReview {
                    Toggle(tr("已核对，这是同一笔账户互转的通知", "Checked: these notices belong to this account transfer", "Disemak: notifikasi ini untuk pindahan akaun ini"), isOn: $distinct)
                }
                if beforeOpening {
                    Section {
                        Text(tr("转账早于部分账户的期初时间：该账户已包含这笔资金，不会再次增减。请核对时间和期初余额。", "This transfer predates an account's opening balance and will not change that account again. Check the date and opening balances.", "Pindahan mendahului baki awal sesetengah akaun dan tidak mengubahnya lagi. Semak tarikh dan baki awal."))
                            .font(.footnote).foregroundStyle(.orange)
                        // A card added after the reload that filled it: its opening balance never had this money.
                        if canCountBeforeStart {
                            let names = lateStarters.map(\.name).joined(separator: "、")
                            Toggle(tr("也计入「\(names)」", LocalizedPhrase("Count it in \(names) too"), "Kira juga dalam \(names)"), isOn: $countBeforeStart)
                        }
                    } footer: {
                        if canCountBeforeStart {
                            Text(tr("如果期初余额没有包含这笔钱，请打开。期初时间会改为转账时间。", "Turn this on if the opening balance didn't include this money. The opening date moves to the transfer's time.", "Hidupkan jika baki awal tidak termasuk wang ini. Tarikh awal dipindah ke masa pindahan."))
                        }
                    }
                }
                if original != nil {
                    Button(tr("删除转账", "Delete transfer", "Padam pindahan"), role: .destructive) { deleting = true }
                }
            }.yuejiListSurface().disabled(saving)
            .navigationTitle(tr("记录转账", "Record transfer", "Rekod pindahan"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("取消", "Cancel", "Batal")) { dismiss() }.disabled(saving) }
                ToolbarItem(placement: .confirmationAction) {
                    Button { save() } label: { EditorSaveLabel(saving: saving) }
                        .disabled(saving || fromID.isEmpty || toID.isEmpty || fromID == toID || amount.isEmpty || (duplicateNeedsReview && !distinct) || (notice != nil && noticeIsIncoming == nil))
                }
            }
            .interactiveDismissDisabled(saving)
            .onAppear { initialize() }
            .onChange(of: noticeIsIncoming) { _, incoming in
                var existing = ""
                var paired = ""
                if let required = requiredPairedID {
                    paired = required
                } else if let incoming {
                    existing = suggestedExistingID(incoming: incoming) ?? ""
                    if existing.isEmpty { paired = suggestedPairID(incoming: incoming) ?? "" }
                }
                existingID = existing
                pairedID = paired
                // Put the notice's account on its side and keep the other account the person chose.
                if let incoming, let account = notice?.bankAccountID {
                    if incoming {
                        if fromID == account { fromID = toID == account ? "" : toID }
                        toID = account
                    } else {
                        if toID == account { toID = fromID == account ? "" : fromID }
                        fromID = account
                    }
                }
                fillOtherAccountFromPair()
            }
            .onChange(of: pairedID) { _, _ in fillOtherAccountFromPair() }
            .onChange(of: existingID) { _, value in
                guard let transfer = existingTransfers.first(where: { $0.id == value }) else { return }
                fromID = transfer.fromAccountID; toID = transfer.toAccountID
                amount = Currency.input(transfer.cents, "MYR"); date = transfer.date; pairedID = ""
            }
            .confirmationDialog(tr("删除后将重新计算两边余额。", "Deleting recalculates both balances.", "Memadam mengira semula kedua-dua baki."), isPresented: $deleting) {
                Button(tr("删除转账", "Delete transfer", "Padam pindahan"), role: .destructive) {
                    guard let original else { return }
                    model.perform(key: key, action: { try $0.deleteBankTransfer(original) }, completion: { _ in dismiss() }, failure: { error = $0.localizedDescription })
                }
            }
            .alert(tr("无法保存", "Unable to save", "Tidak dapat menyimpan"), isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("OK") {}
            } message: { Text(error ?? "") }
        }.ledgerFeedback(modal: true)
    }
    private func initialize() {
        guard !initialized else { return }; initialized = true
        if let original {
            fromID = original.fromAccountID; toID = original.toAccountID
            amount = Currency.input(original.cents, "MYR"); date = original.date; note = original.note
        } else if let notice {
            fromID = notice.kind == "incoming" || notice.kind == "unknown" ? "" : (notice.bankAccountID ?? "")
            toID = notice.kind == "incoming" ? (notice.bankAccountID ?? "") : ""
            amount = notice.cents.map { Currency.input($0, "MYR") } ?? ""
            date = min(notice.date, Date()); pairedID = requiredPairedID ?? ""
            noticeIsIncoming = notice.kind == "unknown" ? nil : notice.kind == "incoming"
            if notice.kind != "unknown" {
                let incoming = notice.kind == "incoming"
                existingID = suggestedExistingID(incoming: incoming) ?? ""
                if existingID.isEmpty, requiredPairedID == nil { pairedID = suggestedPairID(incoming: incoming) ?? "" }
            }
        } else {
            fromID = initialAccountID ?? model.ledger.bankAccounts.first?.id ?? ""
            toID = model.ledger.bankAccounts.first { $0.id != fromID }?.id ?? ""
        }
    }
    private func save() {
        do {
            let transfer = BankTransfer(id: original?.id ?? draftID, fromAccountID: fromID, toAccountID: toID,
                                        cents: try Currency.parse(amount, code: "MYR"), date: date,
                                        note: note.trimmingCharacters(in: .whitespacesAndNewlines), noticeIDs: original?.noticeIDs)
            let before = original
            let moving: [String] = countBeforeStart && canCountBeforeStart ? lateStarters.map(\.id) : []
            let ignoring = savedTransferID
            if let notice {
                let selectedPairID = requiredPairedID ?? pairedID
                let pair = selectedPairID.isEmpty ? nil : model.notice(id: selectedPairID)
                let existingID = existingID.isEmpty ? nil : existingID
                let distinct = distinct
                let direction = noticeIsIncoming
                model.perform(key: key, action: { ledger in
                    guard ledger.tngNotices.first(where: { $0.id == notice.id }) == notice,
                          pair == nil || ledger.tngNotices.first(where: { $0.id == pair?.id }) == pair else {
                        throw LedgerError.invalid("Record changed. Reopen it.")
                    }
                    if !moving.isEmpty { try ledger.moveOpening(accountIDs: moving, to: transfer.date, ignoringTransferID: ignoring) }
                    try ledger.resolveOwnAccountTransfer(noticeIDs: [notice.id] + (pair.map { [$0.id] } ?? []),
                        fromAccountID: transfer.fromAccountID, toAccountID: transfer.toAccountID,
                        cents: transfer.cents, date: transfer.date, existingTransferID: existingID, distinctConfirmed: distinct,
                        note: transfer.note, noticeIncoming: direction)
                }, completion: { _ in finishSave() }, failure: { error = $0.localizedDescription })
                return
            }
            model.perform(key: key, action: { ledger in
                if !moving.isEmpty { try ledger.moveOpening(accountIDs: moving, to: transfer.date, ignoringTransferID: ignoring) }
                try ledger.saveBankTransfer(transfer, replacing: before)
            }, completion: { _ in finishSave() }, failure: { error = $0.localizedDescription })
        } catch { self.error = error.localizedDescription }
    }
}

private struct TransferBalancePreview: View {
    let from: String
    let to: String
    let cents: Int
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    var body: some View {
        VStack(spacing: 14) {
            movement(from, symbol: "arrow.up.right", direction: .outgoing)
            Rectangle().fill(Color.secondary.opacity(0.12)).frame(height: 1).padding(.leading, 42)
            movement(to, symbol: "arrow.down.left", direction: .incoming)
        }.padding(.vertical, 10)
            .animation(reduceMotion || !ElegantMotion.enabled ? nil : YueJiMotion.content, value: cents)
            .accessibilityElement(children: .combine)
    }
    private func movement(_ account: String, symbol: String, direction: AccountDirection) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).font(.subheadline.weight(.semibold))
                .foregroundStyle(direction == .incoming ? Color.green : Color.secondary)
                .frame(width: 30, height: 30)
                .background(Color.secondary.opacity(0.08), in: Circle())
                .accessibilityHidden(true)
            Text(account).font(.subheadline.weight(.medium)).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 12)
            TransactionAmount(cents: cents, direction: direction).font(.headline).monospacedDigit()
                .contentTransition(.numericText())
        }
    }
}

private struct BankAccountEditor: View {
    @EnvironmentObject var model: LedgerModel
    @Environment(\.dismiss) private var dismiss
    var original: BankAccount? = nil
    @State private var name = ""
    @State private var institution = ""
    @State private var automaticSource = ""
    @State private var automaticSuffix = ""
    @State private var amount = ""
    @State private var openingDate = Date()
    @State private var initialized = false
    @State private var error: String?
    @State private var draftID = UUID().uuidString
    private var operationKey: String { "bank-account-" + (original?.id ?? draftID) }
    private var saving: Bool { model.isWorking(operationKey) }
    var body: some View {
        NavigationStack {
            Form {
                Picker(tr("选择银行／钱包", "Choose bank / wallet", "Pilih bank / dompet"), selection: $institution) {
                    Text(tr("其他银行／钱包（自定义）", "Other bank / wallet (custom)", "Bank / dompet lain (tersuai)")).tag("")
                    Section(tr("商业银行", "Conventional banks", "Bank konvensional")) {
                        ForEach(MalaysianBanks.conventional, id: \.self) { Text($0).tag($0) }
                    }
                    Section(tr("伊斯兰银行", "Islamic banks", "Bank Islam")) {
                        ForEach(MalaysianBanks.islamic, id: \.self) { Text($0).tag($0) }
                    }
                    Section(tr("数字银行", "Digital banks", "Bank digital")) {
                        ForEach(MalaysianBanks.digital, id: \.self) { Text($0).tag($0) }
                    }
                    Section(tr("其他银行与金融机构", "Other banks and financial institutions", "Bank dan institusi kewangan lain")) {
                        ForEach(MalaysianBanks.otherBanks, id: \.self) { Text($0).tag($0) }
                    }
                    Section(tr("钱包与支付账户", "Wallets and payment accounts", "Dompet dan akaun pembayaran")) {
                        ForEach(MalaysianBanks.walletsAndPayments, id: \.self) { Text($0).tag($0) }
                    }
                    if !institution.isEmpty && !(MalaysianBanks.conventional + MalaysianBanks.islamic + MalaysianBanks.digital + MalaysianBanks.otherBanks + MalaysianBanks.walletsAndPayments).contains(institution) {
                        Text(institution).tag(institution)
                    }
                }.pickerStyle(.navigationLink)
                    .onChange(of: institution) { old, new in
                        if name.isEmpty || name == old { name = new }
                        if new == "TNG Card" { automaticSource = ""; automaticSuffix = "" }
                        else if original == nil { automaticSource = financialProvider(new) ?? ""; automaticSuffix = "" }
                    }
                TextField(tr("例如 Maybank 储蓄账户", "e.g. Maybank savings", "cth. Simpanan Maybank"), text: $name)
                    .accessibilityIdentifier("bankAccount.name")
                    .autocorrectionDisabled()
                TextField(tr("期初余额 MYR", "Opening balance MYR", "Baki awal MYR"), text: $amount).keyboardType(.numbersAndPunctuation)
                    .accessibilityIdentifier("bankAccount.openingBalance")
                DatePicker(tr("期初时间", "Opening date", "Tarikh awal"), selection: $openingDate, in: ...Date())
                if institution == "TNG Card" {
                    Text(tr("TNG 实体卡与 eWallet 分开记录。填写卡内余额；充值请用账户转账，消费选择这张卡。不会读取 NFC 或自动同步卡内余额。", "Track your TNG physical card separately from eWallet. Enter its stored balance; record reloads as account transfers and select this card for spending. NFC and live card balance sync are not supported.", "Rekod kad fizikal TNG berasingan daripada eWallet. Isi baki kad; rekod tambah nilai sebagai pindahan akaun dan pilih kad ini untuk belanja. NFC dan penyegerakan baki kad tidak disokong."))
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Section {
                    Picker(tr("自动记账来源", "Automatic entry source", "Sumber rekod automatik"), selection: $automaticSource) {
                        Text(tr("关闭", "Off", "Tutup")).tag("")
                        ForEach(financialProviderAliases.map { $0.0 }, id: \.self) { Text($0).tag($0) }
                        if !automaticSource.isEmpty && !financialProviderAliases.contains(where: { $0.0 == automaticSource }) {
                            Text(automaticSource).tag(automaticSource)
                        }
                    }.pickerStyle(.navigationLink).disabled(institution == "TNG Card")
                    if !automaticSource.isEmpty {
                        if automaticSource == "Grab Card" {
                            Text(tr("选择实际扣款的银行卡，填入 Grab 通知中的卡尾号。", "Use the charged bank card and the last four digits shown by Grab.", "Gunakan kad bank yang dicaj dan empat digit akhir dalam notifikasi Grab.")).font(.footnote).foregroundStyle(.secondary)
                        }
                        TextField(automaticSource == "Grab Card" ? tr("银行卡尾号（必填，4 位）", "Card's last four digits (required)", "Empat digit akhir kad (wajib)") : tr("账号尾号（可选，4 位）", "Last four digits (optional)", "Empat digit akhir (pilihan)"), text: $automaticSuffix)
                            .keyboardType(.numberPad)
                    }
                } footer: {
                    Text(tr("通知有尾号才填写。保存后，会补齐期初时间之后能唯一匹配的未分配记录。", "Enter digits only when notices include them. Saving also links unassigned records after the opening date when the match is unique.", "Isi digit hanya jika ada dalam notifikasi. Menyimpan turut memautkan rekod selepas tarikh awal jika padanan unik."))
                }
                Text(tr("填写这个时间点之前的余额，可填 0 或负数。修改期初余额或时间会重新计算账面余额。无需银行卡号或银行密码。", "Enter the balance just before this time, including zero or a negative amount. Changing the opening balance or date recalculates your recorded balance. No bank number or password needed.", "Masukkan baki sebelum masa ini, termasuk sifar atau negatif. Perubahan baki atau tarikh awal mengira semula baki. Tidak perlu nombor atau kata laluan bank."))
                    .font(.footnote).foregroundStyle(.secondary)
            }.yuejiListSurface()
            .navigationTitle(tr("银行／钱包账户", "Bank / wallet account", "Akaun bank / dompet"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("取消", "Cancel", "Batal")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button { save() } label: { EditorSaveLabel(saving: saving) }
                        .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || amount.isEmpty)
                }
            }.disabled(saving).interactiveDismissDisabled(saving)
            .onAppear {
                guard !initialized else { return }; initialized = true
                if let original {
                    institution = original.institution ?? ""
                    automaticSource = original.automaticSource ?? ""
                    automaticSuffix = original.automaticSuffix ?? ""
                    name = original.name; amount = Currency.input(original.openingCents, "MYR"); openingDate = original.openingDate
                }
            }
            .alert(tr("无法保存", "Unable to save", "Tidak dapat menyimpan"), isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("OK") {}
            } message: { Text(error ?? "") }
        }.ledgerFeedback(modal: true)
    }
    private func save() {
        do {
            let raw = amount.trimmingCharacters(in: .whitespacesAndNewlines)
            let negative = raw.hasPrefix("-")
            let magnitude = negative ? String(raw.dropFirst()) : raw
            let cents = ["0", "0.0", "0.00"].contains(magnitude) ? 0 : try Currency.parse(magnitude, code: "MYR")
            let account = BankAccount(id: original?.id ?? draftID, name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                                      openingCents: negative ? -cents : cents, openingDate: openingDate,
                                      institution: institution.isEmpty ? nil : institution,
                                      automaticSource: institution == "TNG Card" || automaticSource.isEmpty ? nil : automaticSource,
                                      automaticSuffix: institution == "TNG Card" || automaticSource.isEmpty || automaticSuffix.isEmpty ? nil : automaticSuffix)
            let savedAccount = account
            let before = original
            model.perform(key: operationKey, action: { ledger in
                if let before {
                    guard let index = ledger.bankAccounts.firstIndex(where: { $0.id == before.id }), ledger.bankAccounts[index] == before else {
                        throw LedgerError.invalid("Account changed; reopen and try again")
                    }
                    ledger.bankAccounts[index] = savedAccount
                } else { ledger.bankAccounts.append(savedAccount) }
                try ledger.validateBankAccounts()
                try ledger.reconcileAutomaticAccounts()
            }, completion: { _ in dismiss() }, failure: { error = $0.localizedDescription })
        } catch { self.error = error.localizedDescription }
    }
}
