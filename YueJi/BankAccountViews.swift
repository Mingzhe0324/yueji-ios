import SwiftUI
import UniformTypeIdentifiers
import UIKit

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

/// The Accounts tab.
struct BankAccountsView: View {
    var body: some View { NavigationStack { BankAccountsPage(root: true) } }
}

/// Every account: what they hold together, then a card for each in its bank's own colours. Settings and a record that
/// waits for an account open this page too, inside their own navigation, so it brings none.
struct BankAccountsPage: View {
    @Environment(\.locale) private var uiLocale
    @EnvironmentObject var model: LedgerModel
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    @AppStorage("hideOverviewAmounts") private var hidden = false
    @Namespace private var cards
    /// The tab itself, which also leads to the account tools.
    var root = false
    private enum Route: Hashable { case account(String), investment, parking }
    private enum Editor: String, Identifiable {
        case account, transfer
        var id: String { rawValue }
    }
    @State private var route: Route?
    @State private var editor: Editor?

    private func moveAccount(_ id: String, by offset: Int) {
        model.perform(key: "account-order", action: { ledger in
            guard let index = ledger.bankAccounts.firstIndex(where: { $0.id == id }),
                  ledger.bankAccounts.indices.contains(index + offset) else { return }
            ledger.bankAccounts.swapAt(index, index + offset)
        })
    }
    private func reorder(_ offsets: IndexSet, _ destination: Int) {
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
    }
    private var summaries: [String: AccountSummary] {
        let ledger: Ledger = model.ledger
        return DerivedCache.shared.value("accounts.summary", revision: model.ledgerRevision) {
            var result: [String: AccountSummary] = [:]
            for account in ledger.bankAccounts { result[account.id] = ledger.accountSummary(account) }
            return result
        }
    }

    private func header(_ accounts: [BankAccount], _ summaries: [String: AccountSummary]) -> some View {
        var totals: [String: Int] = [:]
        var total = 0
        var change = 0
        var colours: [String: Color] = [:]
        for account in accounts {
            guard let summary = summaries[account.id] else { continue }
            totals[account.id] = summary.balance
            total += summary.balance
            change += summary.monthChange
            colours[account.id] = BankIdentity.of(account).look.line(dark: scheme == .dark).color
        }
        let shades: [String: Color] = colours
        let transfer: (() -> Void)? = accounts.count > 1 ? { editor = .transfer } : nil
        return AccountsHeader(total: total, monthChange: change, shares: CategoryRibbonParts(totals: totals, others: ""),
                              color: { shades[$0] ?? IslandPalette.pebble }, transfer: transfer)
            .pageRow(top: 12, bottom: 12)
    }
    private func card(_ account: BankAccount, _ summary: AccountSummary) -> some View {
        let amount: String = hidden ? tr("金额已隐藏", "Amount hidden", "Amaun disembunyikan") : money(summary.balance)
        return Button { route = .account(account.id) } label: {
            AccountCard(account: account, summary: summary, hidden: hidden)
                .yuejiZoomSource(id: "account|" + account.id, namespace: cards, cornerRadius: BankCardSurface.radius)
        }
        .buttonStyle(ElegantPressStyle())
        .listRowInsets(EdgeInsets(top: 5, leading: 0, bottom: 5, trailing: 0))
        .listRowBackground(Color.clear).listRowSeparator(.hidden)
        .accessibilityLabel(account.name + ", " + amount)
        .accessibilityHint(tr("查看账户详情", "View account details", "Lihat butiran akaun"))
        .accessibilityAction(named: Text(tr("上移", "Move up", "Alih ke atas"))) { moveAccount(account.id, by: -1) }
        .accessibilityAction(named: Text(tr("下移", "Move down", "Alih ke bawah"))) { moveAccount(account.id, by: 1) }
    }
    @ViewBuilder private var links: some View {
        let waiting: Int = model.readIndex.reviewItems.filter { $0.reason == .account }.count
        Section {
            NavigationLink { BankTransfersView() } label: {
                IslandRowLabel(title: tr("转账／TNG 充值", "Transfers / TNG top-ups", "Pindahan / tambah nilai TNG"),
                               symbol: "arrow.left.arrow.right", color: IslandPalette.sky)
            }.accessibilityIdentifier("bankAccount.transfers")
            // Only while something waits for an account.
            if waiting > 0 {
                NavigationLink { TNGInboxView(reviewFilter: .account) } label: {
                    LabeledContent {
                        Text(String(waiting)).monospacedDigit()
                    } label: {
                        IslandRowLabel(title: tr("核对自动记录的账户", "Review automatic entry accounts", "Semak akaun rekod automatik"),
                                       symbol: "arrow.triangle.branch", color: IslandPalette.pumpkin)
                    }
                }
            }
        }
    }
    private var tools: some View {
        Menu {
            Button { route = .investment } label: {
                Label(tr("投资", "Investments", "Pelaburan"), systemImage: "chart.line.uptrend.xyaxis")
            }
            Button { route = .parking } label: {
                Label(tr("停车助手", "Parking assistant", "Pembantu parkir"), systemImage: "parkingsign.circle")
            }
        } label: { Image(systemName: "square.grid.2x2") }
        .accessibilityLabel(tr("账户工具", "Account tools", "Alat akaun"))
        .accessibilityIdentifier("bankAccount.tools")
    }

    var body: some View {
        let _ = uiLocale.identifier
        let accounts: [BankAccount] = model.ledger.bankAccounts
        let summaries: [String: AccountSummary] = self.summaries
        List {
            if accounts.isEmpty {
                IslandEmptyState(title: tr("还没有账户", "No accounts yet", "Belum ada akaun"),
                                 message: tr("加入银行或电子钱包账户，余额会随每笔收支更新。", "Add a bank or e-wallet account and its balance follows every payment.", "Tambah akaun bank atau e-dompet dan bakinya mengikut setiap bayaran.")) {
                    Button(tr("添加账户", "Add account", "Tambah akaun")) { editor = .account }.yuejiActionButton()
                }
                .listRowBackground(Color.clear)
            } else {
                Section {
                    header(accounts, summaries)
                    ForEach(accounts) { account in
                        card(account, summaries[account.id] ?? AccountSummary(balance: account.openingCents))
                    }
                    .onMove(perform: reorder)
                    .moveDisabled(model.isWorking("account-order"))
                }
            }
            links
        }
        .yuejiDashboardSurface()
        .animation(reduceMotion ? nil : YueJiMotion.rows, value: accounts.map(\.id))
        .navigationTitle(tr("账户", "Accounts", "Akaun"))
        .toolbar {
            if root { ToolbarItem(placement: .topBarLeading) { tools } }
            ToolbarItem(placement: .topBarTrailing) {
                Button { editor = .account } label: { Image(systemName: "plus") }
                    .accessibilityLabel(tr("添加账户", "Add account", "Tambah akaun"))
                    .accessibilityIdentifier("bankAccount.add")
            }
        }
        .sheet(item: $editor) { form in
            switch form {
            case .account: BankAccountEditor()
            case .transfer: BankTransferEditor()
            }
        }
        .navigationDestination(item: $route) { destination in
            switch destination {
            case .account(let id): BankAccountDetail(accountID: id).yuejiZoom(id: "account|" + id, namespace: cards)
            case .investment: InvestmentWatchView()
            case .parking: ParkingView()
            }
        }
    }
}

/// One account, like a bank's own page for it: its card, what people come here to do, how the balance went, and every
/// movement behind it.
struct BankAccountDetail: View {
    @Environment(\.locale) private var uiLocale
    @EnvironmentObject var model: LedgerModel
    @Environment(\.dismiss) private var dismiss
    let accountID: String
    @AppStorage("hideOverviewAmounts") private var hidden = false
    private enum Editor: Identifiable {
        case account, interest, transfer, balance, record(BankTransfer)
        var id: String {
            switch self {
            case .account: return "account"
            case .interest: return "interest"
            case .transfer: return "transfer"
            case .balance: return "balance"
            case .record(let transfer): return "record-" + transfer.id
            }
        }
    }
    @State private var editor: Editor?
    @State private var reconciling = false
    @State private var showingAll = false
    @State private var deleting = false
    @State private var deletionError: String?
    /// The newest movements shown at first; the rest are one tap away.
    private static let first = 30

    private var account: BankAccount? { model.ledger.bankAccounts.first { $0.id == accountID } }
    private func history(_ account: BankAccount) -> BankHistory {
        let ledger: Ledger = model.ledger
        return DerivedCache.shared.value("account.history|" + account.id, revision: model.ledgerRevision) { BankHistory(ledger: ledger, account: account) }
    }
    private func summary(_ account: BankAccount) -> AccountSummary {
        let ledger: Ledger = model.ledger
        return DerivedCache.shared.value("account.summary|" + account.id, revision: model.ledgerRevision) { ledger.accountSummary(account) }
    }

    @ViewBuilder private func top(_ account: BankAccount) -> some View {
        Section {
            AccountHeroCard(account: account, summary: summary(account), hidden: hidden)
                .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0))
                .listRowBackground(Color.clear).listRowSeparator(.hidden)
            QuickActionBar {
                QuickActionButton(title: tr("转账", "Transfer", "Pindah wang"), symbol: "arrow.left.arrow.right", tint: IslandPalette.sky) { editor = .transfer }
                // Cash earns no interest.
                if BankIdentity.of(account).look != BankCardLook.cash {
                    QuickActionButton(title: tr("利息", "Interest", "Faedah"), symbol: "percent", tint: IslandPalette.mint,
                                      identifier: "bankAccount.interest") { editor = .interest }
                }
                QuickActionButton(title: tr("导入月结单", "Statement", "Penyata"), symbol: "doc.text.magnifyingglass", tint: IslandPalette.lavender,
                                  identifier: "bankAccount.statement") { reconciling = true }
                QuickActionButton(title: tr("更正余额", "Correct balance", "Betulkan baki"), symbol: "slider.horizontal.3", tint: IslandPalette.pumpkin) { editor = .balance }
            }
            .pageRow(top: 10, bottom: 10)
        }
    }
    @ViewBuilder private func trend(_ history: BankHistory, _ account: BankAccount) -> some View {
        if !history.days.isEmpty {
            let count: Int = history.days.count
            Section {
                AccountBalanceChart(days: history.days, look: BankIdentity.of(account).look, hidden: hidden).padding(.vertical, 6)
            } header: {
                DashboardSectionHeader(title: tr("最近 \(count) 天", LocalizedPhrase("Last \(count) days"), "\(count) hari lalu"))
            }
        }
    }
    @ViewBuilder private func waiting(_ history: BankHistory) -> some View {
        let notices: [TNGNotice] = model.ledger.tngNotices.filter {
            $0.bankAccountID == accountID && $0.kind == "incoming" && $0.status == "pending" && $0.resolution == nil
        }.sorted { $0.date > $1.date }
        if !notices.isEmpty {
            Section {
                ForEach(notices) { notice in
                    NavigationLink { TNGIncomingView(id: notice.id) } label: {
                        WaitingReceiptRow(notice: notice, counted: history.counts(.receipt(notice.id)), hidden: hidden)
                    }
                }
            } header: {
                DashboardSectionHeader(title: tr("需要核对", "Needs review", "Perlu semakan"))
            }
        }
    }
    @ViewBuilder private func activity(_ history: BankHistory, _ account: BankAccount) -> some View {
        let all: [BankHistory.Entry] = history.entries
        let rows: [BankHistory.Entry] = showingAll ? all : Array(all.prefix(Self.first))
        Section {
            ForEach(rows) { entry in BankMovementLink(entry: entry, hidden: hidden) { editor = .record($0) } }
            if rows.count < all.count {
                Button(tr("显示全部 \(all.count) 笔", LocalizedPhrase("Show all \(all.count) entries"), "Tunjuk semua \(all.count) rekod")) { showingAll = true }
            } else {
                Button { editor = .account } label: {
                    HStack(spacing: 12) {
                        RecordRow(symbol: "flag.fill", color: IslandPalette.pebble, title: tr("期初余额", "Opening balance", "Baki awal")) {
                            Text(hidden ? DashboardView.maskedAmount : money(account.openingCents))
                        } details: {
                            Text(recordDay(account.openingDate)).font(.footnote).foregroundStyle(.secondary)
                        }
                        RowChevron()
                    }.rowInk()
                }
            }
            if !history.earlier.isEmpty {
                NavigationLink { EarlierMovementsView(entries: history.earlier) } label: {
                    LabeledContent(tr("期初之前的记录", "Entries before that", "Rekod sebelum itu"), value: String(history.earlier.count))
                }
            }
        } header: {
            DashboardSectionHeader(title: tr("明细", "Activity", "Aktiviti"))
        } footer: {
            Text(tr("金额下的小字是该笔之后的余额。期初余额之前的收支已经算在里面，不会重复计算。",
                    "The smaller figure is the balance after each entry. The opening balance already includes everything before its date, so nothing is counted twice.",
                    "Angka kecil ialah baki selepas setiap rekod. Baki awal sudah termasuk semua sebelum tarikhnya, jadi tiada yang dikira dua kali."))
        }
    }

    var body: some View {
        let _ = uiLocale.identifier
        List {
            if let account {
                let history: BankHistory = self.history(account)
                top(account)
                waiting(history)
                trend(history, account)
                activity(history, account)
                Section {
                    Button(tr("删除账户", "Delete account", "Padam akaun"), role: .destructive) { deleting = true }
                        .accessibilityIdentifier("bankAccount.delete")
                }
            }
        }
        .yuejiListSurface().underInlineTitle()
        .navigationTitle(tr("账户详情", "Account details", "Butiran akaun")).navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { editor = .account } label: { Image(systemName: "pencil") }
                    .accessibilityLabel(tr("编辑账户", "Edit account", "Edit akaun"))
            }
        }
        .navigationDestination(isPresented: $reconciling) { StatementImportView(accountID: accountID) }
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
        .sheet(item: $editor) { form in
            if let account = model.ledger.bankAccounts.first(where: { $0.id == accountID }) {
                switch form {
                case .account: BankAccountEditor(original: account).environmentObject(model)
                case .interest: IncomeEditor(initialKind: .interest, initialAccountID: account.id).environmentObject(model)
                case .transfer: BankTransferEditor(initialAccountID: account.id).environmentObject(model)
                case .balance: BalanceCorrectionView(account: account).environmentObject(model)
                case .record(let transfer): BankTransferEditor(original: transfer).environmentObject(model)
                }
            }
        }
    }
}

/// An account's entries from before its opening balance, which already includes them.
private struct EarlierMovementsView: View {
    let entries: [BankHistory.Entry]
    @AppStorage("hideOverviewAmounts") private var hidden = false
    @State private var editing: BankTransfer?
    var body: some View {
        List {
            Section {
                ForEach(entries) { entry in BankMovementLink(entry: entry, hidden: hidden) { editing = $0 } }
            } footer: {
                Text(tr("这些记录早于期初时间，期初余额已经包含它们，所以不会再加减余额。", "These are from before the opening date. The opening balance already includes them, so they don't change the balance again.", "Ini sebelum tarikh awal. Baki awal sudah merangkuminya, jadi ia tidak mengubah baki lagi."))
            }
        }
        .yuejiListSurface().underInlineTitle()
        .navigationTitle(tr("期初之前", "Before the opening balance", "Sebelum baki awal")).navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editing) { BankTransferEditor(original: $0) }
    }
}

/// Brings an account's balance in line with the bank's. The difference goes into the opening balance: no income or
/// expense is made up, and every record stays as it is.
private struct BalanceCorrectionView: View {
    @Environment(\.locale) private var uiLocale
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var model: LedgerModel
    let account: BankAccount
    @State private var text = ""
    @State private var error: String?
    @FocusState private var focused: Bool
    private var key: String { "bank-account-" + account.id }
    private var saving: Bool { model.isWorking(key) }

    var body: some View {
        let _ = uiLocale.identifier
        let balance: Int = model.ledger.bankBalance(account)
        let target: Int? = try? BankAccountEditor.signedCents(text)
        NavigationStack {
            Form {
                Section {
                    LabeledContent(tr("账面余额", "Recorded balance", "Baki direkod"), value: money(balance))
                    LabeledContent(tr("现在的余额 MYR", "Balance now MYR", "Baki sekarang MYR")) {
                        TextField("0.00", text: $text).keyboardType(.numbersAndPunctuation).multilineTextAlignment(.trailing)
                            .focused($focused).submitLabel(.done)
                            .accessibilityLabel(tr("现在的余额", "Balance now", "Baki sekarang"))
                    }
                    if let target, target != balance {
                        LabeledContent(tr("相差", "Difference", "Perbezaan")) {
                            Text((target > balance ? "+" : "\u{2212}") + money(abs(target - balance))).monospacedDigit()
                        }
                    }
                } footer: {
                    Text(tr("填写银行或钱包 App 现在显示的余额。差额会加进期初余额，记录不变。如果是漏记了一笔，请直接补记，这样消费才会算进去。",
                            "Enter the balance your bank or wallet app shows now. The difference goes into the opening balance and your entries stay as they are. If a payment is missing, add it instead, so it counts as spending.",
                            "Masukkan baki yang ditunjukkan oleh aplikasi bank atau dompet sekarang. Perbezaan masuk ke baki awal dan rekod kekal. Jika ada bayaran tertinggal, tambah bayaran itu supaya ia dikira sebagai belanja."))
                }
            }
            .yuejiListSurface().disabled(saving)
            .navigationTitle(tr("更正余额", "Correct balance", "Betulkan baki")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(tr("取消", "Cancel", "Batal"), systemImage: "xmark") { dismiss() }.disabled(saving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button { save(target) } label: { EditorSaveLabel(saving: saving) }.disabled(saving || target == nil || target == balance)
                }
            }
            .interactiveDismissDisabled(saving)
            .onAppear { focused = true }
            .alert(tr("无法保存", "Unable to save", "Tidak dapat menyimpan"), isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("OK") {}
            } message: { Text(error ?? "") }
        }
        .ledgerFeedback(modal: true)
    }
    private func save(_ target: Int?) {
        guard let target else { return }
        let before: BankAccount = account
        model.perform(key: key, action: { ledger in
            guard let index = ledger.bankAccounts.firstIndex(where: { $0.id == before.id }), ledger.bankAccounts[index] == before else {
                throw LedgerError.invalid("Account changed; reopen and try again")
            }
            try ledger.correctBankBalance(id: before.id, to: target)
        }, completion: { _ in dismiss() }, failure: { error = $0.localizedDescription })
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
                    RecordRow(symbol: "arrow.left.arrow.right", color: IslandPalette.pebble,
                              title: name(transfer.fromAccountID) + " → " + name(transfer.toAccountID)) {
                        if let accountID {
                            TransactionAmount(cents: transfer.cents, direction: transfer.toAccountID == accountID ? .incoming : .outgoing)
                        } else {
                            // Both sides of an own-account transfer; no net income.
                            TransactionAmount(cents: transfer.cents, direction: .neutral)
                        }
                    } details: {
                        Text([dateLabel(transfer.date), recordTime(transfer.date) ?? ""].filter { !$0.isEmpty }.joined(separator: " · "))
                            .font(.footnote).foregroundStyle(.secondary)
                        if !transfer.note.isEmpty { Text(transfer.note).font(.footnote).foregroundStyle(.secondary) }
                    }.rowInk()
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
            RecordRow(symbol: "arrow.left.arrow.right", color: IslandPalette.pebble,
                      title: name(transfer.fromAccountID) + " → " + name(transfer.toAccountID)) {
                // My own money moving house: no sign and no colour.
                Text(money(transfer.cents))
            } details: {
                Text(tr("账户转账", "Account transfer", "Pindahan akaun") + " · "
                     + tr("不计收入或消费", "Excluded from income and spending", "Tidak dikira sebagai pendapatan atau belanja"))
                    .font(.footnote).foregroundStyle(Color.secondary)
            }.foregroundStyle(Color.primary)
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
    @State private var addingAccount = false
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
                        Label(accountMismatch, systemImage: "exclamationmark.triangle.fill").labelStyle(.tight)
                            .font(.footnote).foregroundStyle(.orange)
                    }
                } footer: {
                    Text(tr("同步记下两边余额变化，不计收入或消费。", "Records both balance changes, not income or spending.", "Merekod perubahan kedua-dua baki, bukan pendapatan atau belanja."))
                }.disabled(!existingID.isEmpty)
                // A TNG card is its own account: a reload moves money onto it, spending comes later.
                Button(model.ledger.bankAccounts.count < 2 ? tr("添加账户", "Add account", "Tambah akaun")
                       : tr("添加账户（如 TNG 实体卡）", "Add an account (e.g. a TNG card)", "Tambah akaun (cth. kad TNG)")) { addingAccount = true }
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
                ToolbarItem(placement: .cancellationAction) { Button(tr("取消", "Cancel", "Batal"), systemImage: "xmark") { dismiss() }.disabled(saving) }
                ToolbarItem(placement: .confirmationAction) {
                    Button { save() } label: { EditorSaveLabel(saving: saving) }
                        .disabled(saving || fromID.isEmpty || toID.isEmpty || fromID == toID || amount.isEmpty || (duplicateNeedsReview && !distinct) || (notice != nil && noticeIsIncoming == nil))
                }
            }
            .interactiveDismissDisabled(saving)
            .sheet(isPresented: $addingAccount) { BankAccountEditor() }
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

struct BankAccountEditor: View {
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
                Section {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(tr("期初余额", "Opening balance", "Baki awal")).font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                        EntryAmountRow(amount: amount, currency: "MYR") {
                            TextField("0.00", text: $amount).keyboardType(.numbersAndPunctuation)
                                .accessibilityLabel(tr("期初余额", "Opening balance", "Baki awal"))
                                .accessibilityIdentifier("bankAccount.openingBalance")
                        }
                    }
                    .pageRow(top: 12, bottom: 12)
                }.listSectionSpacing(8)
                if original == nil { Section { BankTileGrid(selection: $institution).padding(.vertical, 4) } }
                Section {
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
                NamedField(name: tr("名称", "Name", "Nama")) {
                    TextField(tr("例如 Maybank 储蓄账户", "e.g. Maybank savings", "cth. Simpanan Maybank"), text: $name)
                        .accessibilityIdentifier("bankAccount.name")
                        .autocorrectionDisabled()
                }
                DatePicker(tr("期初时间", "Opening date", "Tarikh awal"), selection: $openingDate, in: ...Date())
                } footer: {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(tr("填写这个时间点之前的余额，可填 0 或负数。不需要银行卡号或密码。", "Enter the balance just before this time; zero or a negative amount is fine. No bank number or password needed.", "Masukkan baki sejurus sebelum masa ini; sifar atau negatif dibenarkan. Tidak perlu nombor atau kata laluan bank."))
                        if institution == "TNG Card" {
                            Text(tr("TNG 实体卡与 eWallet 分开记录。填写卡内余额；充值请用账户转账，消费选择这张卡。不会读取 NFC 或自动同步卡内余额。", "Track your TNG physical card separately from eWallet. Enter its stored balance; record reloads as account transfers and select this card for spending. NFC and live card balance sync are not supported.", "Rekod kad fizikal TNG berasingan daripada eWallet. Isi baki kad; rekod tambah nilai sebagai pindahan akaun dan pilih kad ini untuk belanja. NFC dan penyegerakan baki kad tidak disokong."))
                        }
                    }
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
                        TextField(automaticSource == "Grab Card" ? tr("银行卡尾号（必填，4 位）", "Card's last four digits (required)", "Empat digit akhir kad (wajib)") : tr("账号尾号（可选，4 位）", "Last four digits (optional)", "Empat digit akhir (pilihan)"), text: $automaticSuffix)
                            .keyboardType(.numberPad)
                    }
                } footer: {
                    Text(automaticSource == "Grab Card"
                         ? tr("选择实际扣款的银行卡，填入 Grab 通知中的卡尾号。", "Use the charged bank card and the last four digits shown by Grab.", "Gunakan kad bank yang dicaj dan empat digit akhir dalam notifikasi Grab.")
                         : tr("通知有尾号才填写。保存后，会补齐期初时间之后能唯一匹配的未分配记录。", "Enter digits only when notices include them. Saving also links unassigned records after the opening date when the match is unique.", "Isi digit hanya jika ada dalam notifikasi. Menyimpan turut memautkan rekod selepas tarikh awal jika padanan unik."))
                }
            }.yuejiListSurface().navigationBarTitleDisplayMode(.inline)
            .navigationTitle(tr("银行／钱包账户", "Bank / wallet account", "Akaun bank / dompet"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("取消", "Cancel", "Batal"), systemImage: "xmark") { dismiss() } }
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
    /// Ringgit as typed, with an optional minus sign; zero is a balance too, and a bank app's commas may stay.
    static func signedCents(_ text: String) throws -> Int {
        let raw = text.replacingOccurrences(of: ",", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
        let negative = raw.hasPrefix("-") || raw.hasPrefix("\u{2212}")
        let magnitude = negative ? String(raw.dropFirst()) : raw
        let cents = ["0", "0.0", "0.00"].contains(magnitude) ? 0 : try Currency.parse(magnitude, code: "MYR")
        return negative ? -cents : cents
    }
    private func save() {
        do {
            let account = BankAccount(id: original?.id ?? draftID, name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                                      openingCents: try Self.signedCents(amount), openingDate: openingDate,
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
