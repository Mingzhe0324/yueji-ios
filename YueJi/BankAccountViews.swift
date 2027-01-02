import SwiftUI
import Combine
import UniformTypeIdentifiers
import UIKit

/// An account's logo and name on a capsule, ringed once chosen.
struct AccountChip: View {
    let name: String
    let identity: BankIdentity
    let chosen: Bool
    var body: some View {
        HStack(spacing: 7) {
            BankMark(identity: identity, size: 26)
                .overlay(RoundedRectangle(cornerRadius: 26 * 0.28, style: .continuous).strokeBorder(Color.primary.opacity(0.1), lineWidth: 0.5))
            Text(name).font(.subheadline.weight(chosen ? .semibold : .medium)).foregroundStyle(Color.primary).lineLimit(1)
        }
        .padding(.leading, 6).padding(.trailing, 12).padding(.vertical, 6)
        .background(chosen ? IslandTheme.accent.opacity(0.16) : Color(uiColor: .tertiarySystemFill), in: Capsule())
        .overlay(Capsule().strokeBorder(IslandTheme.accent, lineWidth: 1.5).opacity(chosen ? 1 : 0))
        .contentShape(Capsule())
    }
}

/// Which account the money went through: every account with its bank's logo, one tap each. Tapping the chosen one again
/// leaves the entry without an account. While the app has chosen, a tap on that account keeps it: people tap their
/// account out of habit, and that must not take it away.
struct BankAccountPicker: View {
    /// Which way the money goes, so the row asks what the person knows.
    enum Side { case from, into, either }
    @EnvironmentObject var model: LedgerModel
    @Environment(\.locale) private var uiLocale
    @Environment(\.isEnabled) private var enabled
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @Binding var selection: String?
    var side: Side = .either
    /// The app chose the usual account; nobody has picked one yet.
    var suggested = false
    /// Cash is always among the choices, except where the money has to be at a bank.
    var offersCash = true
    /// Cash has no account of its own yet: choosing it makes one.
    private var addsCash: Bool { offersCash && model.ledger.cashAccount == nil }
    private func chooseCash() { model.addCash { selection = $0 } }
    private var title: String {
        switch side {
        case .from: return tr("付款账户", "Paid from", "Dibayar daripada")
        case .into: return tr("收款账户", "Goes into", "Masuk ke")
        case .either: return tr("资金账户", "Money account", "Akaun wang")
        }
    }
    private func chip(_ account: BankAccount) -> some View {
        let on: Bool = account.id == selection
        return Button {
            selection = on && !suggested ? nil : account.id
            FeedbackHaptics.selection()
        } label: {
            AccountChip(name: account.name, identity: BankIdentity.of(account), chosen: on)
        }
        .buttonStyle(TilePressStyle())
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("account.choice")
    }
    private func chips(_ accounts: [BankAccount]) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(title)
                if suggested && selection != nil {
                    Text(tr("常用", "Your usual", "Biasa anda")).font(.footnote).foregroundStyle(IslandTheme.quiet)
                        .accessibilityIdentifier("account.usual")
                }
            }
            ScrollViewReader { row in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(accounts) { account in chip(account) }
                        if addsCash {
                            let cash: String = tr("现金", "Cash", "Tunai")
                            Button { chooseCash(); FeedbackHaptics.selection() } label: {
                                AccountChip(name: cash, identity: BankIdentity.of(name: cash), chosen: false)
                            }
                            .buttonStyle(TilePressStyle())
                            .accessibilityIdentifier("account.cash")
                        }
                    }
                }
                .scrollClipDisabled()
                .onAppear { if let selection { row.scrollTo(selection, anchor: .center) } }
                .onChange(of: selection) { _, next in
                    guard let next else { return }
                    withAnimation(reduceMotion ? nil : YueJiMotion.standard) { row.scrollTo(next, anchor: .center) }
                }
            }
        }
        .padding(.vertical, 3)
        .opacity(enabled ? 1 : 0.5)
        .animation(reduceMotion ? nil : YueJiMotion.pop, value: selection)
        .accessibilityElement(children: .contain)
    }
    var body: some View {
        let _ = uiLocale.identifier
        let accounts: [BankAccount] = offersCash ? model.largestAccountsFirst : model.largestAccountsFirst.filter { !Ledger.isCash($0) }
        Group {
            if accounts.isEmpty {
                if addsCash { chips(accounts) }
                NavigationLink { BankAccountsPage() } label: {
                    LabeledContent(title) { Text(tr("添加账户", "Add account", "Tambah akaun")) }
                }
            } else if typeSize.isAccessibilitySize {
                Picker(title, selection: Binding(get: { selection }, set: { if $0 == Ledger.newCashID { chooseCash() } else { selection = $0 } })) {
                    Text(tr("未分配账户", "Unassigned", "Belum ditetapkan")).tag(String?.none)
                    ForEach(accounts) { account in Text(account.name).tag(Optional(account.id)) }
                    if addsCash { Text(tr("现金", "Cash", "Tunai")).tag(Optional(Ledger.newCashID)) }
                }
            } else {
                chips(accounts)
            }
        }
        .accessibilityIdentifier("transaction.bankAccount")
    }
}

extension LedgerModel {
    /// Every account's balance and what this month did to it, worked out once for each change of the ledger.
    var accountSummaries: [String: AccountSummary] {
        let ledger: Ledger = self.ledger
        return DerivedCache.shared.value("accounts.summary", revision: ledgerRevision) {
            var result: [String: AccountSummary] = [:]
            for account in ledger.bankAccounts { result[account.id] = ledger.accountSummary(account) }
            return result
        }
    }
}

extension LedgerModel {
    /// Makes the Cash account when someone chooses Cash for the first time, and hands over its ID.
    func addCash(_ chosen: @escaping @MainActor (String) -> Void) {
        perform(key: "account-cash", postRecurring: false, action: { $0.addCash() }, completion: { chosen($0) })
    }
    /// The accounts wherever one is chosen, in the order of the cards on the Accounts page.
    var largestAccountsFirst: [BankAccount] { AccountOrder.largestFirst(ledger.bankAccounts, accountSummaries) }
}

extension LedgerModel {
    /// Payments no balance counts, worked out once for each change of the ledger.
    var expensesWithoutAccount: [Expense] {
        let ledger: Ledger = self.ledger
        return DerivedCache.shared.value("accounts.without" + (isPreview ? "|preview" : ""), revision: ledgerRevision) { ledger.expensesWithoutAccount }
    }
}

/// Payments saved without saying what they were paid from: tick them, tap the account, done. What that does to the
/// balance is said before anything is saved.
struct EntriesWithoutAccountView: View {
    @Environment(\.locale) private var uiLocale
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var model: LedgerModel
    @AppStorage("hideOverviewAmounts") private var hidden = false
    @State var selected = Set<String>()
    @State private var accountID: String?
    @State private var keeping = false
    @State private var initialized = false
    @State private var error: String?
    private static let workKey = "entries-without-account"
    private func toggle(_ id: String) {
        if selected.contains(id) { selected.remove(id) } else { selected.insert(id) }
        FeedbackHaptics.selection()
    }
    private func row(_ entry: Expense) -> some View {
        EntryTickRow(entry: entry, on: selected.contains(entry.id)) { toggle(entry.id) }
            .accessibilityIdentifier("without.entry")
    }
    @ViewBuilder private func section(_ title: String, _ entries: [Expense]) -> some View {
        if !entries.isEmpty {
            let ids: Set<String> = Set(entries.map(\.id))
            let full: Bool = ids.isSubset(of: selected)
            Section {
                ForEach(entries) { entry in row(entry) }
            } header: {
                HStack {
                    Text(title).foregroundStyle(IslandTheme.quiet)
                    Spacer(minLength: 12)
                    Button(full ? tr("全不选", "Select none", "Nyahpilih semua") : tr("全选", "Select all", "Pilih semua")) {
                        selected = full ? selected.subtracting(ids) : selected.union(ids)
                    }
                    .buttonStyle(.borderless).font(.subheadline)
                }
                .textCase(nil)
            }
        }
    }
    /// The account's balance now and once the ticked entries are in it.
    private func balances(_ chosen: Set<String>) -> (now: Int, then: Int)? {
        guard let accountID, let account = model.ledger.bankAccounts.first(where: { $0.id == accountID }), !chosen.isEmpty else { return nil }
        let ledger: Ledger = model.ledger
        let now: Int = ledger.bankBalance(account)
        var copy: Ledger = ledger
        guard (try? copy.setAccount(accountID, forExpenses: chosen)) != nil else { return nil }
        return (now, copy.bankBalance(account))
    }
    private func accountSection(_ chosen: Set<String>) -> some View {
        Section {
            BankAccountPicker(selection: $accountID, side: .from)
            if let change = balances(chosen), change.now != change.then {
                if !hidden {
                    LabeledContent(tr("余额", "Balance", "Baki"), value: keeping ? money(change.now) : money(change.now) + " → " + money(change.then))
                        .monospacedDigit().accessibilityIdentifier("without.balance")
                }
                Toggle(tr("余额已经是对的，不要变", "The balance is already right: keep it", "Baki sudah betul: kekalkan"), isOn: $keeping)
                    .accessibilityIdentifier("without.keep")
            }
        } footer: {
            Text(keeping
                 ? tr("只把这些账目归到这个账户，余额保持不变。", "The entries are sorted into this account and its balance stays as it is.", "Rekod dimasukkan ke akaun ini dan bakinya kekal.")
                 : tr("这些账目还没从任何账户扣掉。勾选账目，再选付款的账户。", "No account's balance counts these yet. Tick the entries, then choose the account they were paid from.", "Tiada baki akaun mengira rekod ini lagi. Tandakan rekod, kemudian pilih akaun yang membayarnya."))
                .foregroundStyle(IslandTheme.quiet)
        }
    }
    private func save(_ chosen: Set<String>) {
        guard let accountID, !chosen.isEmpty else { return }
        let keep: Bool = keeping
        let name: String = model.ledger.bankAccounts.first { $0.id == accountID }?.name ?? ""
        let count: Int = chosen.count
        let last: Bool = count == model.expensesWithoutAccount.count
        model.perform(key: Self.workKey, action: { try $0.setAccount(accountID, forExpenses: chosen, keepingBalance: keep) }, completion: { _ in
            selected = []
            model.showSaved(detail: count == 1 ? tr("1 笔归入 \(name)", LocalizedPhrase("1 entry now in \(name)"), "1 rekod kini dalam \(name)")
                                               : tr("\(count) 笔归入 \(name)", LocalizedPhrase("\(count) entries now in \(name)"), "\(count) rekod kini dalam \(name)"))
            if last { dismiss() }
        }, failure: { error = $0.localizedDescription })
    }
    var body: some View {
        let _ = uiLocale.identifier
        let entries: [Expense] = model.expensesWithoutAccount
        let chosen: Set<String> = selected.intersection(entries.map(\.id))
        let working: Bool = model.isWorking(Self.workKey)
        let month: [Expense] = entries.filter { Calendar.app.isDate($0.date, equalTo: Date(), toGranularity: .month) }
        let known: Set<String> = Set(month.map(\.id))
        List {
            if entries.isEmpty {
                IslandEmptyState(title: tr("每笔都有账户了", "Every entry has an account", "Setiap rekod ada akaun"), mood: .happy)
                    .listRowBackground(Color.clear)
            } else {
                accountSection(chosen)
                section(tr("本月", "This month", "Bulan ini"), month)
                section(tr("更早", "Earlier", "Lebih awal"), entries.filter { !known.contains($0.id) })
            }
        }
        .yuejiListSurface()
        .disabled(working)
        .navigationTitle(tr("没选账户的账目", "Entries without an account", "Rekod tanpa akaun")).navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !entries.isEmpty {
                ToolbarItem(placement: .confirmationAction) {
                    Button(tr("保存", "Save", "Simpan") + (chosen.isEmpty ? "" : " (\(chosen.count))")) { save(chosen) }
                        .disabled(chosen.isEmpty || accountID == nil || working)
                        .accessibilityIdentifier("without.save")
                }
            }
        }
        .onAppear {
            guard !initialized else { return }
            initialized = true
            accountID = UsualAccount.paying(model.ledger)
        }
        .alert(tr("无法保存", "Unable to save", "Tidak dapat menyimpan"), isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK") {}
        } message: { Text(error ?? "") }
    }
}

/// The Accounts tab.
struct BankAccountsView: View {
    var body: some View { NavigationStack { BankAccountsPage(root: true) } }
}

/// Every account: what they hold together and what can be done, then a card for each in its bank's own colours, what came
/// in and went out, and everything else owned or owed. The chips show one of these alone. Settings and a record that
/// waits for an account open this page too, inside their own navigation, so it brings none.
struct BankAccountsPage: View {
    @Environment(\.locale) private var uiLocale
    @EnvironmentObject var model: LedgerModel
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    @AppStorage("hideOverviewAmounts") private var hidden = false
    @Namespace private var cards
    /// The tab itself: on the coloured page with a large title, with the tools that belong to money that is put aside.
    var root = false
    private enum Route: Hashable { case account(String), worth(String), investment, netWorth }
    /// What the page shows under its figure. All leaves nothing out.
    private enum Part: Hashable { case all, accounts, assets, liabilities, activity }
    private enum Editor: Identifiable {
        case account, transfer, entry, record(BankTransfer), worth
        var id: String {
            switch self {
            case .account: return "account"
            case .transfer: return "transfer"
            case .entry: return "entry"
            case .record(let transfer): return "record-" + transfer.id
            case .worth: return "worth"
            }
        }
    }
    @State private var route: Route?
    @State private var editor: Editor?
    @State private var part: Part = [Part.all, .accounts, .assets, .liabilities, .activity][UserDefaults.standard.integer(forKey: "previewPart")]

    /// A star is taking money from one card to another.
    @State private var starMoves = false
    /// The cards stay where they are until it has landed: it flies to where they stand.
    @State private var orderHeld = false
    @State private var lastOrder: [String] = []

    /// The last few on the whole page, more where the page shows nothing else.
    private func latest(_ limit: Int) -> [LatestMovement] {
        let ledger: Ledger = model.ledger
        let key: String = (model.isPreview ? "preview|" : "") + "accounts.latest." + String(limit)
        return DerivedCache.shared.value(key, revision: model.ledgerRevision) { LatestMovement.of(ledger, limit: limit) }
    }

    /// Everything owned and owed: the accounts, other assets, debts, and what people owe each other.
    private var worth: NetWorthSnapshot {
        let ledger: Ledger = model.ledger
        let key: String = (model.isPreview ? "preview|" : "") + "accounts.worth"
        return DerivedCache.shared.value(key, revision: model.ledgerRevision) { ledger.netWorth() }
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
        return AccountsHeader(total: total, monthChange: change, shares: CategoryRibbonParts(totals: totals, others: ""),
                              color: { shades[$0] ?? IslandPalette.pebble })
            .pageRow(top: 12, bottom: 12)
    }
    /// What can be done here, under the page's figure as on the Overview: in reach however many cards there are. Moving
    /// money comes first: it is the everyday one, and the star that carries it from card to card is seen right below.
    private func actions() -> some View {
        QuickActionBar {
            if model.ledger.canTransfer {
                QuickActionButton(title: tr("转账", "Transfer", "Pindah wang"), symbol: "arrow.left.arrow.right", tint: IslandPalette.sky,
                                  identifier: "bankAccount.transfer") {
                    // The star flies from card to card, so they have to be there.
                    if part != .all && part != .accounts { part = .all }
                    editor = .transfer
                }
            }
            QuickActionButton(title: tr("添加账户", "Add account", "Tambah akaun"), symbol: "plus", tint: IslandPalette.mint,
                              identifier: "bankAccount.add") { editor = .account }
            QuickActionButton(title: tr("资产或负债", "Asset or debt", "Aset / hutang"), symbol: "scalemass.fill", tint: IslandPalette.pumpkin,
                              identifier: "netWorth.add") { editor = .worth }
            if root {
                QuickActionButton(title: ToolRoute.market.title, symbol: ToolRoute.market.symbol, tint: ToolRoute.market.color,
                                  identifier: "bankAccount.investments") { route = .investment }
            }
        }
        .pageRow(top: 4, bottom: 11)
    }
    private var side: WorthSections.Side? {
        switch part {
        case .assets: return .assets
        case .liabilities: return .liabilities
        default: return nil
        }
    }
    private var parts: some View {
        ChipPicker(title: tr("显示什么", "What to show", "Apa yang ditunjukkan"), selection: $part,
                   choices: [(.all, tr("全部", "All", "Semua")), (.accounts, tr("账户", "Accounts", "Akaun")), (.assets, tr("资产", "Assets", "Aset")),
                             (.liabilities, tr("负债", "Liabilities", "Liabiliti")), (.activity, tr("进出", "Activity", "Aktiviti"))])
            .pageRow(top: 0, bottom: 11)
            .accessibilityIdentifier("bankAccount.parts")
    }
    private func card(_ account: BankAccount, _ summary: AccountSummary) -> some View {
        let amount: String = hidden ? tr("金额已隐藏", "Amount hidden", "Amaun disembunyikan") : money(summary.balance)
        return Button { route = .account(account.id) } label: {
            AccountCard(account: account, summary: summary, hidden: hidden, inPlay: root)
                .modifier(CardTouched(account: account.id))
                .yuejiZoomSource(id: "account|" + account.id, namespace: cards, cornerRadius: BankCardSurface.radius)
        }
        .buttonStyle(CardPressStyle())
        .listRowInsets(EdgeInsets(top: 5, leading: 0, bottom: 5, trailing: 0))
        .listRowBackground(Color.clear).listRowSeparator(.hidden)
        .accessibilityLabel(account.name + ", " + amount)
        .accessibilityHint(tr("查看账户详情", "View account details", "Lihat butiran akaun"))
    }
    /// Only while something waits for an account.
    @ViewBuilder private var review: some View {
        let waiting: Int = model.readIndex.reviewItems.filter { $0.reason == .account }.count
        let without: Int = model.ledger.bankAccounts.isEmpty ? 0 : model.expensesWithoutAccount.count
        if waiting > 0 || without > 0 {
            Section {
                if without > 0 {
                    NavigationLink { EntriesWithoutAccountView() } label: {
                        IslandRowLabel(title: tr("没选账户的账目", "Entries without an account", "Rekod tanpa akaun"),
                                       symbol: "questionmark.folder", color: IslandPalette.lavender, value: String(without))
                    }.accessibilityIdentifier("bankAccount.without")
                }
                if waiting > 0 {
                NavigationLink { TNGInboxView(reviewFilter: .account) } label: {
                    IslandRowLabel(title: tr("核对自动记录的账户", "Review automatic entry accounts", "Semak akaun rekod automatik"),
                                   symbol: "arrow.triangle.branch", color: IslandPalette.pumpkin, value: String(waiting), alert: true)
                }
                }
            }
        }
    }
    /// What just came in or went out, whichever account it was, and the way to every transfer.
    private var movements: some View {
        let rows: [LatestMovement] = latest(part == .activity ? 40 : 5)
        return Section {
            ForEach(rows) { movement in
                BankMovementLink(entry: movement.entry, hidden: hidden, place: movement.account) { editor = .record($0) }
            }
            NavigationLink { BankTransfersView() } label: {
                IslandRowLabel(title: tr("转账／TNG 充值", "Transfers / TNG top-ups", "Pindahan / tambah nilai TNG"),
                               symbol: "arrow.left.arrow.right", color: IslandPalette.sky)
            }.accessibilityIdentifier("bankAccount.transfers")
        } header: {
            if !rows.isEmpty { DashboardSectionHeader(title: tr("最近进出", "Latest movements", "Pergerakan terkini")) }
        }
    }

    /// Under a chip with nothing behind it: what it is for, and the way to add the first one.
    @ViewBuilder private func nothing(_ snapshot: NetWorthSnapshot) -> some View {
        let owes: Bool = snapshot.liabilities > 0 || snapshot.items.contains(where: \.group.isLiability)
        if part == .liabilities && !owes {
            IslandEmptyState(title: tr("没有欠款", "Nothing owed", "Tiada hutang"),
                             message: tr("房贷、车贷、学贷或信用卡都可以记在这里。", "Home, car and study loans or a credit card can be kept here.", "Pinjaman rumah, kereta, pelajaran atau kad kredit boleh disimpan di sini."), mood: .happy) {
                Button(tr("添加负债", "Add a liability", "Tambah liabiliti")) { editor = .worth }.yuejiActionButton()
            }
            .listRowBackground(Color.clear)
        }
    }

    var body: some View {
        let _ = uiLocale.identifier
        let summaries: [String: AccountSummary] = model.accountSummaries
        let sorted: [BankAccount] = AccountOrder.largestFirst(model.ledger.bankAccounts, summaries)
        let accounts: [BankAccount] = orderHeld ? AccountOrder.keeping(lastOrder, sorted) : sorted
        let snapshot: NetWorthSnapshot = worth
        List {
            if accounts.isEmpty {
                IslandEmptyState(title: tr("还没有账户", "No accounts yet", "Belum ada akaun"),
                                 message: tr("加入银行或电子钱包账户，余额会随每笔收支更新。", "Add a bank or e-wallet account and its balance follows every payment.", "Tambah akaun bank atau e-dompet dan bakinya mengikut setiap bayaran.")) {
                    Button(tr("添加账户", "Add account", "Tambah akaun")) { editor = .account }.yuejiActionButton()
                        .accessibilityIdentifier("bankAccount.add")
                }
                .listRowBackground(Color.clear)
            } else {
                Section {
                    header(accounts, summaries)
                    actions()
                    parts
                    if part != .accounts && part != .activity {
                        WorthCard(snapshot: snapshot, hidden: hidden) { route = .netWorth }.pageRow(top: 0, bottom: 11)
                    }
                }.listSectionSpacing(8)
                if part == .all || part == .accounts {
                    review
                    Section(titled: tr("账户", "Accounts", "Akaun")) {
                        ForEach(accounts) { account in
                            let place: Int = accounts.firstIndex { $0.id == account.id } ?? 0
                            card(account, summaries[account.id] ?? AccountSummary(balance: account.openingCents))
                                .modifier(DealtCard(index: place, of: accounts.count))
                        }
                    }
                }
            }
            if part == .all || part == .activity || accounts.isEmpty { movements }
            if part != .accounts && part != .activity {
                WorthSections(snapshot: snapshot, hidden: hidden, overdrawn: snapshot.accounts.filter { $0.cents < 0 },
                              only: side,
                              inAccounts: part == .assets ? snapshot.accounts.reduce(0) { $0 + max(0, $1.cents) } : nil) { route = .worth($0.id) }
                nothing(snapshot)
            }
        }
        .modifier(AccountsSurface(root: root))
        .animation(reduceMotion ? nil : YueJiMotion.rows, value: accounts.map(\.id))
        .onChange(of: accounts.map(\.id), initial: true) { _, shown in lastOrder = shown }
        .onReceive(MoonStage.shared.$waiting) { waiting in
            if !waiting.isEmpty { orderHeld = true }
            starMoves = !waiting.isEmpty
        }
        .task(id: starMoves) {
            guard !starMoves, orderHeld else { return }
            // Its sparks go out first, then the cards take their new places.
            do { try await Task.sleep(for: .milliseconds(800)) } catch { return }
            orderHeld = false
        }
        .navigationTitle(tr("账户", "Accounts", "Akaun"))
        .toolbar {
            // The + in this corner records an entry on every tab.
            if root {
                ToolbarItem(placement: .topBarTrailing) {
                    NewEntryButton { editor = .entry }.accessibilityIdentifier("accounts.newEntry")
                }
            }
        }
        .sheet(item: $editor) { form in
            switch form {
            case .account: BankAccountEditor()
            case .transfer: BankTransferEditor(overCards: root)
            case .entry: ExpenseEditor(original: nil)
            case .record(let transfer): BankTransferEditor(original: transfer)
            case .worth: NetWorthItemEditor(original: nil, liability: part == .liabilities).ledgerFeedback(modal: true)
            }
        }
        .navigationDestination(item: $route) { destination in
            switch destination {
            case .account(let id): BankAccountDetail(accountID: id).yuejiZoom(id: "account|" + id, namespace: cards)
            case .investment: InvestmentWatchView()
            case .worth(let id): NetWorthItemDetail(id: id)
            case .netWorth: NetWorthView()
            }
        }
    }
}

/// The tab stands on the coloured page like the other tabs; opened from another page it is as plain as that one.
private struct AccountsSurface: ViewModifier {
    let root: Bool
    func body(content: Content) -> some View {
        if root { content.yuejiDashboardSurface() } else { content.yuejiListSurface() }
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
                    NavigationLink { NoticePage(id: notice.id) } label: {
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
                            Text(recordDay(account.openingDate)).font(.footnote).foregroundStyle(IslandTheme.quiet)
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
                    "Angka kecil ialah baki selepas setiap rekod. Baki awal sudah termasuk semua sebelum tarikhnya, jadi tiada yang dikira dua kali.")).foregroundStyle(IslandTheme.quiet)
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
                        .confirmationDialog(tr("删除此账户？", "Delete this account?", "Padam akaun ini?"), isPresented: $deleting, titleVisibility: .visible) {
                            Button(tr("删除账户", "Delete account", "Padam akaun"), role: .destructive) {
                                model.perform(key: "delete-account-" + accountID, action: { ledger in
                                    try ledger.deleteBankAccount(id: accountID)
                                }, completion: { _ in dismiss() }, failure: { deletionError = $0.localizedDescription })
                            }
                        } message: {
                            Text(tr("删除账户及其期初余额。有关联记录时会阻止删除，保留原账目。", "Deletes the account and its opening balance. Linked records prevent deletion and remain intact.", "Padam akaun dan baki awalnya. Rekod berkaitan menghalang pemadaman dan kekal."))
                        }
                        .accessibilityIdentifier("bankAccount.delete")
                }
            }
        }
        .yuejiListSurface()
        .navigationTitle(tr("账户详情", "Account details", "Butiran akaun")).navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { editor = .account } label: { Image(systemName: "pencil") }
                    .accessibilityLabel(tr("编辑账户", "Edit account", "Edit akaun"))
            }
        }
        .navigationDestination(isPresented: $reconciling) { StatementImportView(accountID: accountID) }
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
                Text(tr("这些记录早于期初时间，期初余额已经包含它们，所以不会再加减余额。", "These are from before the opening date. The opening balance already includes them, so they don't change the balance again.", "Ini sebelum tarikh awal. Baki awal sudah merangkuminya, jadi ia tidak mengubah baki lagi.")).foregroundStyle(IslandTheme.quiet)
            }
        }
        .yuejiListSurface()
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
                            "Masukkan baki yang ditunjukkan oleh aplikasi bank atau dompet sekarang. Perbezaan masuk ke baki awal dan rekod kekal. Jika ada bayaran tertinggal, tambah bayaran itu supaya ia dikira sebagai belanja.")).foregroundStyle(IslandTheme.quiet)
                }
            }
            .yuejiListSurface().disabled(saving)
            .navigationTitle(tr("更正余额", "Correct balance", "Betulkan baki")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(tr("取消", "Cancel", "Batal"), systemImage: "xmark") { dismiss() }.disabled(saving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button { save(target) } label: { EditorSaveLabel(saving: saving) }.yuejiPrimaryButton().disabled(saving || target == nil || target == balance)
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
                            .font(.footnote).foregroundStyle(IslandTheme.quiet)
                        if !transfer.note.isEmpty { Text(transfer.note).font(.footnote).foregroundStyle(IslandTheme.quiet) }
                    }.rowInk()
                }
            }
        }.yuejiListSurface()
        .navigationTitle(tr("转账／充值", "Transfers / top-ups", "Pindahan / tambah nilai"))
        .toolbar {
            Button { adding = true } label: { Image(systemName: "plus") }
                .accessibilityLabel(tr("记录转账", "Record transfer", "Rekod pindahan"))
                .disabled(!model.ledger.canTransfer)
        }
        .safeAreaInset(edge: .bottom) {
            if !model.ledger.canTransfer {
                Text(tr("请先添加一个银行或电子钱包账户。", "Add a bank or e-wallet account first.", "Tambah akaun bank atau e-dompet dahulu."))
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
                    .font(.footnote).foregroundStyle(IslandTheme.quiet)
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
        if transfer != nil || notice.status == "ownTransfer" || notice.resolution == "ownTransfer" {
            Section {
                Button(transfer == nil ? tr("选择两边账户", "Choose both accounts", "Pilih kedua-dua akaun") : tr("查看两边账户", "View both accounts", "Lihat kedua-dua akaun")) {
                    if let transfer { onOpen(.existing(transfer)) }
                    else { onOpen(.notice(notice)) }
                }
            }
        }
    }
}

/// One transfer, two notices: the other bank's half was found, so a tap joins them and nothing is counted twice.
struct TransferMatchSection: View {
    @EnvironmentObject private var model: LedgerModel
    @Environment(\.locale) private var uiLocale
    let notice: TNGNotice
    /// Opens the transfer form when an account is still missing.
    let chooseAccounts: () -> Void
    let onLinked: () -> Void
    @State private var error: String?
    private func name(_ id: String?) -> String? { id.flatMap { id in model.ledger.bankAccounts.first { $0.id == id }?.name } }
    private func when(_ date: Date) -> String { [recordDay(date), recordTime(date) ?? ""].filter { !$0.isEmpty }.joined(separator: " · ") }
    private func route(_ match: TransferMatch) -> String {
        if let transfer = match.transfer { return (name(transfer.fromAccountID) ?? "—") + " → " + (name(transfer.toAccountID) ?? "—") }
        let mine: String = name(notice.bankAccountID) ?? sourceLabel(notice.provider)
        let theirs: String = match.notice.map { name($0.bankAccountID) ?? sourceLabel($0.provider) } ?? "—"
        return match.incoming ? theirs + " → " + mine : mine + " → " + theirs
    }
    private func needsAccounts(_ match: TransferMatch) -> Bool {
        match.transfer == nil && (notice.bankAccountID == nil || match.notice?.bankAccountID == nil)
    }
    private func link(_ match: TransferMatch) {
        if needsAccounts(match) { chooseAccounts(); return }
        let id: String = notice.id
        let way: String = route(match)
        let moved: String = SavedWords.amount(match.cents, hidden: SavedWords.hidden)
        model.perform(key: "notice-" + id, action: { try $0.linkTransferMatch(match, noticeID: id) }, completion: { _ in
            model.showSaved(message: moved, detail: way)
            onLinked()
        }, failure: { error = $0.localizedDescription })
    }
    var body: some View {
        let _ = uiLocale.identifier
        if let match = model.ledger.transferMatch(for: notice) {
            let answer: PurposeAnswer = PurposeAnswer.answer("ownTransfer", incoming: match.incoming)
            let recorded: Bool = match.transfer != nil
            let spent: Bool = notice.expenseID != nil || match.notice?.expenseID != nil
            let date: Date = match.transfer?.date ?? match.notice?.date ?? notice.date
            Section {
                // Both account names need the whole line; the amount stands in large figures right above.
                RecordRow(symbol: answer.symbol, color: answer.color, title: route(match)) { EmptyView() } details: {
                    Text((SavedWords.hidden ? "" : money(match.cents) + " · ") + when(date)).font(.footnote).monospacedDigit().foregroundStyle(IslandTheme.quiet)
                }
                .accessibilityElement(children: .combine)
                Button { link(match) } label: {
                    Text(recorded ? tr("是同一笔，关联", "Same transfer, link it", "Pindahan sama, pautkan")
                         : tr("是同一笔，记为转账", "Same money, record as one transfer", "Wang sama, rekod sebagai satu pindahan")).fontWeight(.semibold)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .accessibilityIdentifier("notice.transfer.link")
                .alert(tr("无法关联", "Unable to link", "Tidak dapat memautkan"), isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) { Button("OK") {} } message: { Text(error ?? "") }
            } header: {
                DashboardSectionHeader(title: recorded ? tr("这是转账的另一边？", "The other half of this transfer?", "Separuh lagi pindahan ini?")
                     : tr("同一笔钱，两条通知？", "One transfer, two notices?", "Satu pindahan, dua notifikasi?"))
            } footer: {
                Text(spent ? tr("付款已自动记成消费。关联后那笔消费会移除，只算一次转账。", "The payment was recorded as spending. Joining them removes that entry, so the money counts once, as a transfer.", "Bayaran itu direkod sebagai belanja. Menggabungkannya membuang rekod itu, jadi wang dikira sekali sahaja, sebagai pindahan.")
                     : recorded ? tr("两边余额已经记过，不会重复计算。", "Both balances are recorded already. Nothing is counted twice.", "Kedua-dua baki sudah direkod. Tiada yang dikira dua kali.")
                     : tr("两条通知会一起处理，不算收入或消费。", "Both notices are settled together. It isn't income or spending.", "Kedua-dua notifikasi diselesaikan bersama. Ia bukan pendapatan atau belanja.")).foregroundStyle(IslandTheme.quiet)
            }
        } else if let other = model.ledger.incomeOfTheSameMoney(notice) {
            let place: String = name(other.bankAccountID) ?? sourceLabel(other.provider)
            Section {
                NavigationLink { NoticePage(id: other.id) } label: {
                    RecordRow(symbol: "arrow.down.left", color: IncomeStyle.tint, title: place) {
                        TransactionAmount(cents: other.cents ?? 0, direction: .incoming)
                    } details: {
                        Text(when(other.date)).font(.footnote).foregroundStyle(IslandTheme.quiet)
                    }
                    .accessibilityElement(children: .combine)
                }
            } header: {
                DashboardSectionHeader(title: tr("是同一笔钱吗？", "Is it the same money?", "Adakah wang yang sama?"))
            } footer: {
                Text(tr("\(place) 那边记成了收入。如果是自己转的，打开它并撤销确认，再回来关联。", LocalizedPhrase("It was recorded as income in \(place). If you moved it yourself, open it and undo that, then come back to link the two."), "Ia direkod sebagai pendapatan di \(place). Jika anda memindahkannya sendiri, buka dan batalkan, kemudian kembali untuk memautkannya.")).foregroundStyle(IslandTheme.quiet)
            }
        }
    }
}

/// The transfer form over a page.
struct BankTransferEditor: View {
    var original: BankTransfer? = nil
    var initialAccountID: String? = nil
    var notice: TNGNotice? = nil
    /// The cards lie under this form: once it has closed, a star takes the money from one to the other.
    var overCards = false
    var body: some View {
        NavigationStack { BankTransferForm(original: original, initialAccountID: initialAccountID, notice: notice, overCards: overCards) }
            .ledgerFeedback(modal: true)
    }
}

/// Money moved between the person's own accounts: how much, from where to where. The entry form shows it in its own place.
struct BankTransferForm: View {
    @EnvironmentObject var model: LedgerModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var uiLocale
    @AppStorage("hideOverviewAmounts") private var hidden = false
    var original: BankTransfer? = nil
    var initialAccountID: String? = nil
    var notice: TNGNotice? = nil
    var overCards = false
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    /// Set inside the entry form, whose menu can turn this into another kind of entry.
    var entryType: Binding<String>? = nil
    var initialDate: Date? = nil
    /// Set inside the entry form: saving closes that whole screen.
    var onSaved: (() -> Void)? = nil
    @FocusState private var amountFocused: Bool
    @State private var sum = AmountSum()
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
            model.ledger.possibleCents(notice).contains(transfer.cents) && (transfer.noticeIDs ?? []).count < 2 &&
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
        if let match = model.ledger.transferMatch(for: notice), match.incoming == incoming { return match.notice?.id }
        let near = model.ledger.ownTransferPairCandidates(noticeID: notice.id, incoming: incoming).filter { other in
            abs(other.date.timeIntervalSince(notice.date)) <= 30 * 60 &&
            (other.bankAccountID == nil || other.bankAccountID != notice.bankAccountID)
        }
        return near.count == 1 ? near[0].id : nil
    }
    /// A transfer already recorded from the other side within 30 minutes: this notice belongs to it.
    private func suggestedExistingID(incoming: Bool) -> String? {
        guard let notice, requiredPairedID == nil else { return nil }
        if let match = model.ledger.transferMatch(for: notice), match.incoming == incoming { return match.transfer?.id }
        let near: [BankTransfer] = model.ledger.bankTransfers.filter { model.ledger.transferAwaits($0, notice, incoming: incoming) }
        return near.count == 1 ? near[0].id : nil
    }
    /// Fill the empty side with the paired notice's account.
    private func fillOtherAccountFromPair() {
        if amount.isEmpty, let cents = model.notice(id: pairedID)?.cents { amount = Currency.input(cents, "MYR") }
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
    /// Close this form, or the whole add screen it was opened from, and say what moved where.
    private func finishSave() {
        let route: String = accountName(fromID) + " → " + accountName(toID)
        let moved: String? = hidden ? nil : cents.map { tr("已转 ", "Moved ", "Dipindahkan ") + money($0) }
        if let onSaved { onSaved() } else { dismiss() }
        model.showSaved(message: moved, detail: route, moment: .saved(cents: cents))
        MoonStage.shared.carryMove(from: fromID, to: toID)
    }
    /// A transfer that notifications belong to keeps the amount and time they gave.
    private var fixed: Bool { !(original?.noticeIDs ?? []).isEmpty }
    private var cents: Int? { try? toCents(amount) }
    private var ready: Bool {
        if saving || amount.isEmpty || fromID.isEmpty || toID.isEmpty || fromID == toID { return false }
        if duplicateNeedsReview && !distinct { return false }
        return notice == nil || noticeIsIncoming != nil
    }
    private func side(_ id: String, sending: Bool) -> TransferRoute.Side {
        guard let account = model.ledger.bankAccounts.first(where: { $0.id == id }) else { return TransferRoute.Side(account: nil) }
        guard !hidden, let balance = model.accountSummaries[id]?.balance else { return TransferRoute.Side(account: account) }
        // A saved transfer and a notice may be in the balance already; one from before the opening date doesn't change it.
        guard original == nil, notice == nil, let cents, account.openingDate <= date || countBeforeStart else {
            return TransferRoute.Side(account: account, balance: balance)
        }
        return TransferRoute.Side(account: account, balance: balance, after: sending ? balance - cents : balance + cents)
    }
    private func turnAround() {
        let before: String = fromID
        fromID = toID
        toID = before
        FeedbackHaptics.selection()
    }
    @ViewBuilder private var amountSection: some View {
        ManualEntryTypeSection(selection: entryType ?? .constant("ownTransfer"), showsType: entryType != nil, company: AmountCompany(picked: fromID + ">" + toID, saving: saving)) {
            VStack(alignment: .leading, spacing: 8) {
                EntryAmountRow(amount: amount, sum: sum, currency: "MYR", alone: entryType == nil && original == nil && notice == nil) {
                    AmountField(amount: $amount, sum: $sum, typing: amountFocused).focused($amountFocused).disabled(fixed)
                        .accessibilityLabel(tr("金额", "Amount", "Amaun")).accessibilityIdentifier("transfer.amount")
                }
                if original == nil && notice == nil {
                    TransferAmountChips(amounts: TransferDefaults.amounts(model.ledger, from: fromID, to: toID), chosen: cents) { picked in
                        amount = Currency.input(picked, "MYR")
                        FeedbackHaptics.selection()
                    }
                }
            }
        }
        .listSectionSpacing(8).disabled(!existingID.isEmpty)
    }
    @ViewBuilder private func noticeSections(_ notice: TNGNotice) -> some View {
        Section {
            Picker(tr("这边通知", "This notification", "Notifikasi ini"), selection: $noticeIsIncoming) {
                if notice.kind == "unknown" { Text(tr("请选择", "Choose", "Pilih")).tag(nil as Bool?) }
                Text(tr("转出", "Money out", "Wang keluar")).tag(false as Bool?)
                Text(tr("转入", "Money in", "Wang masuk")).tag(true as Bool?)
            }
        } footer: {
            // The wording is shown so a reload that reads like a payment can be set to Money in.
            Text(noticeSummary(notice)).foregroundStyle(IslandTheme.quiet).lineLimit(4)
        }
        if !existingTransfers.isEmpty {
            Section {
                Picker(tr("这笔转账", "This transfer", "Pindahan ini"), selection: $existingID) {
                    Text(tr("新增转账", "New transfer", "Pindahan baharu")).tag("")
                    ForEach(existingTransfers) { transfer in
                        Text(transferTitle(transfer)).tag(transfer.id)
                    }
                }
            } footer: {
                Text(tr("已记过请选择原转账，避免重复加减余额。", "Select the original transfer if already recorded to avoid duplicate balance changes.", "Pilih pindahan asal jika sudah direkod untuk mengelakkan perubahan baki berganda.")).foregroundStyle(IslandTheme.quiet)
            }
        }
    }
    @ViewBuilder private var routeSections: some View {
        Section {
            TransferRoute(from: side(fromID, sending: true), to: side(toID, sending: false), accounts: model.largestAccountsFirst,
                          addsCash: model.ledger.cashAccount == nil,
                          pickFrom: { picked in
                              if picked == Ledger.newCashID { model.addCash { fromID = $0 } } else if picked == toID { turnAround() } else { fromID = picked }
                          },
                          pickTo: { picked in
                              if picked == Ledger.newCashID { model.addCash { toID = $0 } } else if picked == fromID { turnAround() } else { toID = picked }
                          },
                          swap: notice == nil && !fromID.isEmpty && !toID.isEmpty ? { turnAround() } : nil,
                          add: { addingAccount = true })
                .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
            if let accountMismatch {
                Label(accountMismatch, systemImage: "exclamationmark.triangle.fill").labelStyle(.tight)
                    .font(.footnote).foregroundStyle(IslandPalette.pumpkin)
            }
            // A TNG card is its own account: a reload moves money onto it, spending comes later.
            if notice != nil || model.ledger.bankAccounts.count < 2 {
                Button(model.ledger.bankAccounts.count < 2 ? tr("添加账户", "Add account", "Tambah akaun")
                       : tr("添加账户（如 TNG 实体卡）", "Add an account (e.g. a TNG card)", "Tambah akaun (cth. kad TNG)")) { addingAccount = true }
            }
        }.disabled(!existingID.isEmpty)
        Section {
            DatePicker(tr("日期", "Date", "Tarikh"), selection: $date, in: ...Date()).disabled(fixed)
            TextField(tr("备注（可选）", "Note (optional)", "Nota (pilihan)"), text: $note)
        } footer: {
            Text(tr("两边余额会一起更新，不计入收入或消费。", "Both balances change together. It isn't income or spending.", "Kedua-dua baki berubah bersama. Ia bukan pendapatan atau belanja.")).foregroundStyle(IslandTheme.quiet)
        }.disabled(!existingID.isEmpty)
    }
    var body: some View {
        let _ = uiLocale.identifier
            Form {
                amountSection
                if let notice { noticeSections(notice) }
                routeSections
                if notice != nil, existingID.isEmpty, !pairedNotices.isEmpty {
                    Section {
                        Picker(requiredPairedID == nil
                               ? tr("另一边通知（可选）", "Other notification (optional)", "Notifikasi sebelah lagi (pilihan)")
                               : tr("已配对的另一边通知", "Paired notification", "Notifikasi berpasangan"), selection: $pairedID) {
                            if requiredPairedID == nil { Text(tr("只有这边通知", "Only this notification", "Notifikasi ini sahaja")).tag("") }
                            ForEach(pairedNotices) { other in Text(sourceLabel(other.provider) + " · " + dateLabel(other.date, time: true)).tag(other.id) }
                        }.disabled(requiredPairedID != nil)
                    } footer: {
                        // Its own words, so nobody has to guess which notice it is.
                        if let pair = model.notice(id: pairedID) { Text(noticeSummary(pair)).foregroundStyle(IslandTheme.quiet).lineLimit(4) }
                    }
                }
                if duplicateNeedsReview {
                    Toggle(tr("已核对，这是同一笔账户互转的通知", "Checked: these notices belong to this account transfer", "Disemak: notifikasi ini untuk pindahan akaun ini"), isOn: $distinct)
                }
                if beforeOpening {
                    Section {
                        Text(tr("转账早于部分账户的期初时间：该账户已包含这笔资金，不会再次增减。请核对时间和期初余额。", "This transfer predates an account's opening balance and will not change that account again. Check the date and opening balances.", "Pindahan mendahului baki awal sesetengah akaun dan tidak mengubahnya lagi. Semak tarikh dan baki awal."))
                            .font(.footnote).foregroundStyle(IslandPalette.pumpkin)
                        // A card added after the reload that filled it: its opening balance never had this money.
                        if canCountBeforeStart {
                            let names = lateStarters.map(\.name).joined(separator: "、")
                            Toggle(tr("也计入「\(names)」", LocalizedPhrase("Count it in \(names) too"), "Kira juga dalam \(names)"), isOn: $countBeforeStart)
                        }
                    } footer: {
                        if canCountBeforeStart {
                            Text(tr("如果期初余额没有包含这笔钱，请打开。期初时间会改为转账时间。", "Turn this on if the opening balance didn't include this money. The opening date moves to the transfer's time.", "Hidupkan jika baki awal tidak termasuk wang ini. Tarikh awal dipindah ke masa pindahan.")).foregroundStyle(IslandTheme.quiet)
                        }
                    }
                }
                if original != nil {
                    Button(tr("删除转账", "Delete transfer", "Padam pindahan"), role: .destructive) { deleting = true }
                        .confirmationDialog(tr("删除后将重新计算两边余额。", "Deleting recalculates both balances.", "Memadam mengira semula kedua-dua baki."), isPresented: $deleting) {
                            Button(tr("删除转账", "Delete transfer", "Padam pindahan"), role: .destructive) {
                                guard let original else { return }
                                model.perform(key: key, action: { try $0.deleteBankTransfer(original) }, completion: { _ in dismiss() }, failure: { error = $0.localizedDescription })
                            }
                        }
                }
            }.yuejiListSurface().entryFormSpacing().disabled(saving)
            .carriesAmount($amount, active: entryType != nil && original == nil && notice == nil)
            .navigationTitle(entryType != nil ? EntryKindButton.pageTitle : original == nil ? tr("记录转账", "Record transfer", "Rekod pindahan") : tr("编辑转账", "Edit transfer", "Edit pindahan"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("取消", "Cancel", "Batal"), systemImage: "xmark") { dismiss() }.disabled(saving) }
                ToolbarItem(placement: .confirmationAction) {
                    Button { save() } label: { EditorSaveLabel(saving: saving) }.yuejiPrimaryButton()
                        .disabled(!ready)
                }
            }
            .interactiveDismissDisabled(saving)
            .sheet(isPresented: $addingAccount) { BankAccountEditor() }
            .onAppear { initialize() }
            .startsTyping($amountFocused) { original == nil && notice == nil && amount.isEmpty }
            .numberPadBar(saves: ready ? cents : nil, sum: amountFocused ? SumKeys(sum: $sum, amount: $amount) : nil, action: save)
            // An account added from here is the one that was missing.
            .onChange(of: model.ledger.bankAccounts.map(\.id)) { before, now in
                guard let added = now.first(where: { !before.contains($0) }) else { return }
                if toID.isEmpty, added != fromID { toID = added } else if fromID.isEmpty, added != toID { fromID = added }
            }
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
            .alert(tr("无法保存", "Unable to save", "Tidak dapat menyimpan"), isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("OK") {}
            } message: { Text(error ?? "") }
    }
    private func initialize() {
        guard !initialized else { return }; initialized = true
        if let original {
            fromID = original.fromAccountID; toID = original.toAccountID
            amount = Currency.input(original.cents, "MYR"); date = original.date; note = original.note
        } else if let notice {
            fromID = notice.kind == "incoming" || notice.kind == "unknown" ? "" : (notice.bankAccountID ?? "")
            toID = notice.kind == "incoming" ? (notice.bankAccountID ?? "") : ""
            let match: TransferMatch? = model.ledger.transferMatch(for: notice)
            amount = (notice.cents ?? match?.cents).map { Currency.input($0, "MYR") } ?? ""
            date = min(notice.date, Date()); pairedID = requiredPairedID ?? ""
            // An unclear notice goes the way that fits the other half, when there is one.
            noticeIsIncoming = notice.kind == "unknown" ? match?.incoming : notice.kind == "incoming"
            if notice.kind != "unknown" {
                let incoming = notice.kind == "incoming"
                existingID = suggestedExistingID(incoming: incoming) ?? ""
                if existingID.isEmpty, requiredPairedID == nil { pairedID = suggestedPairID(incoming: incoming) ?? "" }
            }
        } else {
            let usual: (from: String, to: String) = TransferDefaults.route(model.ledger, from: initialAccountID)
            fromID = usual.from
            toID = usual.to
            if let initialDate { date = min(initialDate, Date()) }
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
                    if existingID == nil { try ledger.keepCashPossible(after: transfer) }
                }, completion: { _ in finishSave() }, failure: { error = $0.localizedDescription })
                return
            }
            // Before it is saved: the cards then never show the new balances ahead of the star.
            if overCards, before == nil, !reduceMotion, ElegantMotion.enabled { MoonStage.shared.expectMove(from: fromID, to: toID) }
            model.perform(key: key, action: { ledger in
                if !moving.isEmpty { try ledger.moveOpening(accountIDs: moving, to: transfer.date, ignoringTransferID: ignoring) }
                try ledger.saveBankTransfer(transfer, replacing: before)
                if before == nil {
                    ledger.joinWaitingNotices(to: transfer.id)
                    try ledger.keepCashPossible(after: transfer)
                }
            }, completion: { _ in finishSave() }, failure: { failed in
                MoonStage.shared.forgetMove()
                error = failed.localizedDescription
            })
        } catch { self.error = error.localizedDescription }
    }
}

/// Where a new transfer starts: the way money last went, which is nearly always the way it goes next.
enum TransferDefaults {
    static func route(_ ledger: Ledger, from initial: String? = nil) -> (from: String, to: String) {
        let accounts: [BankAccount] = ledger.bankAccounts
        let ids: Set<String> = Set(accounts.map(\.id))
        let newest: [BankTransfer] = ledger.bankTransfers
            .filter { ids.contains($0.fromAccountID) && ids.contains($0.toAccountID) }
            .sorted { $0.date > $1.date }
        if let last = newest.first(where: { initial == nil || $0.fromAccountID == initial || $0.toAccountID == initial }) {
            return (last.fromAccountID, last.toAccountID)
        }
        let first: BankAccount? = initial.flatMap { id in accounts.first { $0.id == id } } ?? accounts.first
        guard let first else { return ("", "") }
        let other: BankAccount? = accounts.first { $0.id != first.id && isWallet($0) != isWallet(first) } ?? accounts.first { $0.id != first.id }
        // A wallet is filled from a bank far more often than the other way round.
        if isWallet(first), let other, !isWallet(other) { return (other.id, first.id) }
        return (first.id, other?.id ?? "")
    }
    private static func isWallet(_ account: BankAccount) -> Bool {
        MalaysianBanks.walletsAndPayments.contains(account.institution ?? "")
    }
    /// Amounts moved this way lately, filled up with round ones, smallest first.
    static func amounts(_ ledger: Ledger, from: String, to: String, limit: Int = 4) -> [Int] {
        var result: [Int] = []
        let same: [BankTransfer] = ledger.bankTransfers.filter { $0.fromAccountID == from && $0.toAccountID == to }.sorted { $0.date > $1.date }
        for transfer in same where result.count < limit && !result.contains(transfer.cents) { result.append(transfer.cents) }
        for usual in [5_000, 10_000, 20_000, 50_000] where result.count < limit && !result.contains(usual) { result.append(usual) }
        return result.sorted()
    }
}

/// The usual amounts of a transfer, one tap each.
struct TransferAmountChips: View {
    let amounts: [Int]
    let chosen: Int?
    let pick: (Int) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    private func title(_ cents: Int) -> String { cents % 100 == 0 ? String(money(cents).dropLast(3)) : money(cents) }
    var body: some View {
        let columns: [GridItem] = Array(repeating: GridItem(.flexible(), spacing: 8), count: typeSize.isAccessibilitySize ? 2 : 4)
        LazyVGrid(columns: columns, spacing: 8) {
            ForEach(amounts, id: \.self) { cents in
                let picked: Bool = cents == chosen
                Button { pick(cents) } label: {
                    Text(title(cents)).font(.subheadline.weight(.semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                        .padding(.horizontal, 6).frame(maxWidth: .infinity, minHeight: 40)
                        .background(picked ? IslandTheme.accent.opacity(0.16) : IslandTheme.card, in: Capsule())
                        .overlay(Capsule().strokeBorder(IslandTheme.accent, lineWidth: 1.5).opacity(picked ? 1 : 0))
                        .contentShape(Capsule())
                }
                .accessibilityAddTraits(picked ? .isSelected : [])
                .accessibilityIdentifier("transfer.amount.usual")
            }
        }
        .buttonStyle(TilePressStyle())
    }
}

/// Starts at the other one's place and travels home each time `turn` counts up; fainter halfway, where the two pass.
private struct ChangePlaces: ViewModifier {
    let turn: Int
    let distance: CGFloat
    func body(content: Content) -> some View {
        content.keyframeAnimator(initialValue: CGFloat(0), trigger: turn) { [distance] view, place in
            view.offset(y: place * distance)
                .opacity(1 - 0.55 * Double(sin(CGFloat.pi * min(1, max(0, place)))))
        } keyframes: { _ in
            MoveKeyframe(1)
            SpringKeyframe(0, duration: 0.55, spring: .smooth(duration: 0.45))
        }
    }
}

/// Which way the money goes: two accounts, one above the other. A tap on either picks another one, the round button turns
/// the transfer around, and each balance shows what the amount makes of it.
private struct TransferRoute: View {
    struct Side {
        var account: BankAccount?
        /// Nil while amounts are hidden.
        var balance: Int? = nil
        /// The balance afterwards; nil without an amount, and where the transfer changes nothing.
        var after: Int? = nil
    }
    let from: Side
    let to: Side
    let accounts: [BankAccount]
    /// Cash is a choice before it has an account of its own.
    let addsCash: Bool
    let pickFrom: (String) -> Void
    let pickTo: (String) -> Void
    /// Nil where something else says which way the money went.
    let swap: (() -> Void)?
    let add: () -> Void
    @Environment(\.locale) private var uiLocale
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var turns: Double = 0
    /// Counts how often the two have changed places, and how far apart they are.
    @State private var crossings = 0
    @State private var apart: CGFloat = 74
    private static let mark: CGFloat = 40

    var body: some View {
        let _ = uiLocale.identifier
        HStack(spacing: 12) {
            VStack(spacing: 0) {
                row(from, title: tr("从", "From", "Dari"), other: to, comesFrom: 1, identifier: "transfer.from", pick: pickFrom)
                Rectangle().fill(Color(uiColor: .separator)).frame(height: 0.5).padding(.leading, Self.mark + 12)
                row(to, title: tr("到", "To", "Ke"), other: from, comesFrom: -1, identifier: "transfer.to", pick: pickTo)
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.height / 2 } action: { apart = $0 }
            if let swap { turnButton(swap) }
        }
        .onChange(of: [from.account?.id ?? "", to.account?.id ?? ""]) { before, now in
            guard !reduceMotion, before == [now[1], now[0]] else { return }
            crossings += 1
            withAnimation(YueJiMotion.pop) { turns += 180 }
        }
    }
    private func turnButton(_ swap: @escaping () -> Void) -> some View {
        Button(action: swap) {
            // One size, like the circle around it.
            Image(systemName: "arrow.up.arrow.down").font(.system(size: 17, weight: .semibold)).foregroundStyle(IslandPalette.sky)
                .rotationEffect(.degrees(turns))
                .frame(width: 44, height: 44)
                .background(IslandPalette.sky.opacity(0.14), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(TilePressStyle())
        .accessibilityLabel(tr("对调两个账户", "Swap the accounts", "Tukar kedudukan akaun"))
        .accessibilityIdentifier("transfer.swap")
    }
    /// One account and its place. `comesFrom` is where the other account is: 1 below, -1 above.
    private func row(_ side: Side, title: String, other: Side, comesFrom: CGFloat, identifier: String, pick: @escaping (String) -> Void) -> some View {
        let chosen: String = side.account?.id ?? ""
        return content(side, title: title, comesFrom: comesFrom)
        .frame(maxWidth: .infinity, minHeight: 74, alignment: .leading)
        .accessibilityHidden(true)
        // The menu lies over the row, so opening it never disturbs the balance rolling underneath.
        .overlay {
            Menu {
                Picker(title, selection: Binding(get: { chosen }, set: { picked in
                    // Picking the other side's account turns the transfer around, which has a motion of its own.
                    if picked == other.account?.id || reduceMotion { pick(picked) } else { withAnimation(YueJiMotion.content) { pick(picked) } }
                })) {
                    ForEach(accounts) { Text($0.name).tag($0.id) }
                    if addsCash { Text(tr("现金", "Cash", "Tunai")).tag(Ledger.newCashID) }
                }
                .pickerStyle(.inline)
                Button(tr("添加账户", "Add account", "Tambah akaun"), systemImage: "plus") { add() }
            } label: {
                Color.clear.contentShape(Rectangle())
            }
            .accessibilityLabel(title)
            .accessibilityValue(spoken(side))
            .accessibilityIdentifier(identifier)
        }
    }
    private func name(_ side: Side) -> String { side.account?.name ?? tr("选择账户", "Choose an account", "Pilih akaun") }
    private func spoken(_ side: Side) -> String {
        var parts: [String] = [name(side)]
        if let balance = side.balance { parts.append(money(balance)) }
        if let after = side.after { parts.append(tr("之后 ", "afterwards ", "selepas ini ") + money(after)) }
        return parts.joined(separator: ", ")
    }
    /// "From" and "To" stay where they are; what belongs to the account travels.
    private func content(_ side: Side, title: String, comesFrom: CGFloat) -> some View {
        let chosen: String = side.account?.id ?? ""
        return HStack(spacing: 12) {
            travelling(chosen, comesFrom) { mark(side.account) }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.footnote).foregroundStyle(IslandTheme.quiet)
                travelling(chosen, comesFrom) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 5) {
                            Text(name(side)).font(.headline).lineLimit(2)
                                .foregroundStyle(side.account == nil ? IslandTheme.quiet : Color.primary)
                            Image(systemName: "chevron.up.chevron.down").font(.caption2.weight(.semibold))
                                .foregroundStyle(Color(uiColor: .tertiaryLabel))
                        }
                        if let balance = side.balance { figures(balance, after: side.after) }
                    }
                }
            }
        }
        .padding(.vertical, 8)
    }
    /// Crosses over when the two accounts change places, and fades when another account is picked.
    private func travelling<Part: View>(_ id: String, _ comesFrom: CGFloat, @ViewBuilder part: () -> Part) -> some View {
        ZStack(alignment: .leading) { part().id(id).transition(.opacity) }
            .modifier(ChangePlaces(turn: crossings, distance: comesFrom * apart))
    }
    private func figures(_ balance: Int, after: Int?) -> some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 5))
        return layout {
            Text(money(balance))
            if let after {
                if !typeSize.isAccessibilitySize { Image(systemName: "arrow.forward").font(.caption2.weight(.semibold)) }
                // More than the account holds is worth a second look, not a refusal: an overdraft exists.
                Text(money(after)).fontWeight(.semibold)
                    .foregroundStyle(after < 0 && balance >= 0 ? IslandPalette.pumpkin : Color.primary)
                    .contentTransition(reduceMotion ? .identity : .numericText(value: Double(after)))
            }
        }
        .font(.footnote).monospacedDigit().foregroundStyle(IslandTheme.quiet)
        .lineLimit(1).minimumScaleFactor(0.7)
        .animation(reduceMotion ? nil : YueJiMotion.content, value: after)
    }
    @ViewBuilder private func mark(_ account: BankAccount?) -> some View {
        let shape = RoundedRectangle(cornerRadius: Self.mark * 0.28, style: .continuous)
        if let account {
            BankMark(identity: BankIdentity.of(account), size: Self.mark)
                .overlay(shape.strokeBorder(Color.primary.opacity(0.12), lineWidth: 1))
        } else {
            shape.fill(Color(.tertiarySystemFill)).frame(width: Self.mark, height: Self.mark)
                .overlay(Image(systemName: "questionmark").font(.subheadline.weight(.semibold)).foregroundStyle(IslandTheme.quiet))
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
    @State private var cards = ""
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
                        Text(tr("期初余额", "Opening balance", "Baki awal")).font(.subheadline.weight(.medium)).foregroundStyle(IslandTheme.quiet)
                        EntryAmountRow(amount: amount, currency: "MYR") {
                            TextField("0.00", text: $amount).keyboardType(.numbersAndPunctuation)
                                .accessibilityLabel(tr("期初余额", "Opening balance", "Baki awal"))
                                .accessibilityIdentifier("bankAccount.openingBalance")
                        }
                    }
                    .amountMoon(AmountCompany(picked: institution, saving: saving))
                    .pageRow(top: 12, bottom: 12)
                }.listSectionSpacing(8)
                if original == nil { Section { BankTileGrid(selection: $institution).padding(.vertical, 4) } }
                Section {
                Picker(tr("银行／钱包", "Bank / wallet", "Bank / dompet"), selection: $institution) {
                    Text(tr("其他", "Other", "Lain-lain")).tag("")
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
                        Text(tr("填写这个时间点之前的余额，可填 0 或负数。不需要银行卡号或密码。", "Enter the balance just before this time; zero or a negative amount is fine. No bank number or password needed.", "Masukkan baki sejurus sebelum masa ini; sifar atau negatif dibenarkan. Tidak perlu nombor atau kata laluan bank.")).foregroundStyle(IslandTheme.quiet)
                        if institution == "TNG Card" {
                            Text(tr("实体卡和 eWallet 分开记。填入卡里的余额，充值记为转账，付款时选这张卡。", "Separate from the eWallet. Enter what is on the card, record reloads as transfers and pick it when you pay.", "Berasingan daripada eWallet. Isi baki kad, rekod tambah nilai sebagai pindahan dan pilih kad ini apabila membayar.")).foregroundStyle(IslandTheme.quiet)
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
                        let grab: Bool = automaticSource == "Grab Card"
                        NamedTextField(title: grab ? tr("Grab 卡尾号", "Grab card last 4 digits", "4 digit akhir kad Grab") : tr("账号尾号", "Account last 4 digits", "4 digit akhir akaun"), text: $automaticSuffix,
                                       hint: grab ? tr("必填", "Required", "Wajib") : NamedTextField.optional, keyboard: .numberPad)
                    }
                    if institution != "TNG Card" {
                        NamedField(name: tr("银行卡尾号", "Card last 4 digits", "4 digit akhir kad")) {
                            TextField(tr("例如 1234，几张用空格隔开", "e.g. 1234, spaces between cards", "cth. 1234, jarakkan antara kad"), text: $cards)
                                .keyboardType(.numbersAndPunctuation)
                                .accessibilityIdentifier("bankAccount.cards")
                        }
                    }
                } footer: {
                    Text(automaticSource == "Grab Card"
                         ? tr("选择实际扣款的银行卡，填入 Grab 通知中的卡尾号。", "Use the charged bank card and the last four digits shown by Grab.", "Gunakan kad bank yang dicaj dan empat digit akhir dalam notifikasi Grab.")
                         : tr("通知里有尾号才填。符合的记录会归到这个账户，以前未分配的也会。", "Only if your bank's notices show them. Matching entries go to this account, earlier unassigned ones too.", "Hanya jika notis bank menunjukkannya. Rekod yang sepadan masuk ke akaun ini, termasuk yang belum ditetapkan sebelum ini.")).foregroundStyle(IslandTheme.quiet)
                }
            }.yuejiListSurface().numberPadBar().entryFormSpacing().navigationBarTitleDisplayMode(.inline)
            .navigationTitle(tr("银行／钱包账户", "Bank / wallet account", "Akaun bank / dompet"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("取消", "Cancel", "Batal"), systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button { save() } label: { EditorSaveLabel(saving: saving) }.yuejiPrimaryButton()
                        .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || amount.isEmpty)
                }
            }.disabled(saving).interactiveDismissDisabled(saving)
            .onAppear {
                guard !initialized else { return }; initialized = true
                if let original {
                    institution = original.institution ?? ""
                    automaticSource = original.automaticSource ?? ""
                    automaticSuffix = original.automaticSuffix ?? ""
                    cards = (original.cardSuffixes ?? []).joined(separator: " ")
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
            var savedAccount = account
            let digits: [String] = cards.components(separatedBy: CharacterSet.decimalDigits.inverted).filter { !$0.isEmpty }
            if institution != "TNG Card", !digits.isEmpty { savedAccount.cardSuffixes = digits.reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } } }
            let finished: BankAccount = savedAccount
            let before = original
            model.perform(key: operationKey, action: { ledger in
                if let before {
                    guard let index = ledger.bankAccounts.firstIndex(where: { $0.id == before.id }), ledger.bankAccounts[index] == before else {
                        throw LedgerError.invalid("Account changed; reopen and try again")
                    }
                    ledger.bankAccounts[index] = finished
                } else { ledger.bankAccounts.append(finished) }
                try ledger.validateBankAccounts()
                try ledger.reconcileAutomaticAccounts()
            }, completion: { _ in dismiss() }, failure: { error = $0.localizedDescription })
        } catch { self.error = error.localizedDescription }
    }
}
