import SwiftUI
import UniformTypeIdentifiers
import UIKit

struct RepayTarget: Identifiable { var id: String { share.id }; let expense: Expense; let share: Share }

struct FriendsView: View {
    @Environment(\.locale) private var uiLocale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @EnvironmentObject var model: LedgerModel
    @State private var settled = false
    @State private var adding = false
    private var balances: [FriendBalance] { model.friends }
    private var visible: [FriendBalance] { balances.filter { ($0.owed == 0 && $0.payable == 0) == settled } }
    private var unsettled: Int { balances.filter { $0.owed > 0 || $0.payable > 0 }.count }
    var body: some View {
        let _ = uiLocale.identifier
        NavigationStack {
            List {
                // What friends owe, on the page itself like a balance (the kit's Mobile Banking).
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(alignment: .center, spacing: 12) {
                            Text(tr("对方还欠你", "Friends owe you", "Rakan berhutang kepada anda"))
                                .font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                                .textCase(.uppercase)
                            Spacer(minLength: 8)
                            let waiting = Array(balances.filter { $0.owed > 0 || $0.payable > 0 }.prefix(4))
                            if !waiting.isEmpty {
                                HStack(spacing: -8) {
                                    ForEach(waiting) { friend in
                                        IslandAvatar(name: friend.name, size: 28)
                                            .overlay(Circle().strokeBorder(IslandTheme.paper, lineWidth: 2))
                                    }
                                }.accessibilityHidden(true)
                            }
                        }
                        AnimatedMoney(cents: balances.reduce(0) { $0 + $1.owed })
                            .font(.largeTitle.bold()).foregroundStyle(.primary)
                            .minimumScaleFactor(0.6).lineLimit(1)
                        let payable = balances.reduce(0) { $0 + $1.payable }
                        if payable > 0 {
                            Text(tr("我欠对方：", "I owe friends: ", "Saya berhutang kepada rakan: ") + money(payable))
                                .font(.subheadline).foregroundStyle(.orange)
                        }
                        Text(tr("全部月份 · 点朋友查看明细和记录还款", "All months · tap a friend to settle up", "Semua bulan · ketik rakan untuk bayar balik"))
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 4, leading: 20, bottom: 4, trailing: 20))
                }
                Section {
                    Picker(tr("显示", "Show", "Papar"), selection: $settled) {
                        Text(tr("未结清", "Outstanding", "Belum selesai")).tag(false)
                        Text(tr("已结清", "Settled", "Selesai")).tag(true)
                    }.pickerStyle(.segmented).listRowBackground(Color.clear).listRowInsets(EdgeInsets())
                }
                Section {
                    if visible.isEmpty {
                        IslandEmptyState(title: settled ? tr("还没有结清记录", "No settled balances", "Tiada baki selesai") : tr("目前没有待收款", "Nothing outstanding", "Tiada baki tertunggak"),
                            message: tr("新增代垫，或到账本为已有付款开启分账。", "Add an advance, or split an existing payment in Ledger.", "Tambah pendahuluan, atau bahagi bayaran sedia ada dalam Lejar."),
                            mood: settled ? .sleepy : .excited)
                            .listRowBackground(Color.clear)
                    }
                    ForEach(visible) { friend in
                        NavigationLink { FriendDetailView(key: friend.id) } label: { FriendBalanceRow(friend: friend) }
                            .guideTarget(friend.id == "amy" ? "friends.person" : "friends.other")
                    }
                } header: {
                    DashboardSectionHeader(title: settled ? tr("已结清", "Settled", "Selesai") : tr("朋友", "Friends", "Rakan"))
                }
                Section {
                    NavigationLink { FuelCalculatorView() } label: { SimpleSettingsRow(title: tr("行程分摊", "Split a trip", "Bahagi perjalanan"), subtitle: tr("油费、停车费、过路费", "Fuel, parking and tolls", "Minyak, parkir dan tol"), symbol: "car.fill", color: IslandPalette.lagoon) }
                    NavigationLink { SplitHistoryView() } label: { IslandRowLabel(title: tr("全部分账记录", "All split entries", "Semua rekod pembahagian"), symbol: "list.bullet.rectangle.fill", color: IslandPalette.lavender) }
                    if model.ledger.tngNotices.contains(where: { notice in (notice.receiptParts ?? []).contains { $0.purpose == "credit" && notice.creditRemaining($0) > 0 } }) {
                        NavigationLink { ReceiptCreditList() } label: {
                            Label(tr("待退 / 可抵扣余额", "Credit to return or apply", "Baki untuk dipulang atau diguna"), systemImage: "arrow.uturn.backward.circle")
                        }
                    }
                } header: {
                    DashboardSectionHeader(title: tr("分账工具", "Split tools", "Alat pembahagian"))
                }
            }.yuejiDashboardSurface().navigationTitle(tr("分账与往来", "Shared expenses", "Belanja dikongsi")).navigationBarTitleDisplayMode(.large)
                .yuejiSubtitle(tr("\(unsettled) 位待结清", LocalizedPhrase("\(unsettled) to settle up"), "\(unsettled) belum selesai"))
                .toolbar { Button { adding = true } label: { Label(tr("新增代垫", "Add advance", "Tambah pendahuluan"), systemImage: "plus") } }
                .sheet(isPresented: $adding) { ExpenseEditor(original: nil, startWithSplit: true) }
        }
    }
}

/// A friend as Messages lists a conversation: avatar, name with the net amount beside it,
/// and one line saying who pays whom.
struct FriendBalanceRow: View {
    @Environment(\.locale) private var uiLocale
    let friend: FriendBalance
    private var net: Int { friend.owed - friend.payable }
    private var settled: Bool { friend.owed == 0 && friend.payable == 0 }
    private var netColor: Color { settled || net == 0 ? .secondary : (net > 0 ? .green : .orange) }
    private var status: String {
        if settled { return tr("已结清", "Settled", "Selesai") }
        if friend.owed > 0 && friend.payable > 0 {
            if net == 0 { return tr("双方欠款相同 · 可抵扣结清", "Equal debts · ready to offset", "Hutang sama · sedia ditolak") }
            return net > 0 ? tr("抵扣后，朋友付给我", "After offset, they pay me", "Selepas tolakan, rakan bayar saya") : tr("抵扣后，我付给朋友", "After offset, I pay them", "Selepas tolakan, saya bayar rakan")
        }
        return settlementDirection(net, name: friend.name)
    }
    var body: some View {
        let _ = uiLocale.identifier
        HStack(spacing: 12) {
            IslandAvatar(name: friend.name, settled: settled)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(friend.name).font(.headline).lineLimit(1)
                    Spacer(minLength: 8)
                    AnimatedMoney(cents: abs(net)).font(.subheadline.weight(.semibold)).foregroundStyle(netColor)
                }
                Text(status).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
            }
        }.padding(.vertical, 4)
    }
}

struct RepaymentView: View {
    @Environment(\.locale) private var uiLocale
    @EnvironmentObject var model: LedgerModel
    @Environment(\.dismiss) private var dismiss
    let target: RepayTarget
    @State private var amount = ""
    @State private var date = Date()
    @State private var error: String?
    @State private var initialized = false
    @State private var saving = false
    private var balance: Int {
        model.expenseDetail(id: target.expense.id)?.shareBalances[target.share.id] ?? 0
    }

    var body: some View {
        let _ = uiLocale.identifier
        NavigationStack {
            Form {
                LabeledContent(target.share.name, value: money(abs(balance)))
                TextField(balance < 0 ? tr("退回金额 · MYR", "Amount returned · MYR", "Amaun dipulangkan · MYR") : tr("收到金额 · MYR", "Amount received · MYR", "Amaun diterima · MYR"), text: $amount).keyboardType(.decimalPad)
                DatePicker(tr("还款日期", "Repayment date", "Tarikh bayaran balik"), selection: $date, displayedComponents: .date)
                Text(tr("还款只减少欠款，不重复计作收入。", "Repayments reduce debt and are not counted as new income.", "Bayaran balik mengurangkan hutang dan bukan pendapatan baharu."))
            }.yuejiListSurface().navigationTitle(tr("记录还款", "Repayment", "Bayaran balik")).navigationBarTitleDisplayMode(.inline).yuejiSheetSurface()
                .disabled(saving).interactiveDismissDisabled(saving)
                .onAppear { if !initialized { initialized = true; amount = Currency.input(abs(balance), "MYR") } }
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button(tr("取消", "Cancel", "Batal"), systemImage: "xmark") { dismiss() }.disabled(saving) }
                    ToolbarItem(placement: .confirmationAction) { Button(action: save) { SaveActionLabel(saving: saving) }.yuejiPrimaryButton().disabled(saving) }
                }
                .alert(tr("无法保存", "Unable to save", "Tidak dapat menyimpan"), isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) { Button("OK") {} } message: { Text(error ?? "") }
        }
    }
    private func save() {
        guard !saving else { return }
        do {
            let n = try toCents(amount), recordedDate = date, capturedTarget = target, returning = balance < 0
            saving = true
            Task {
                defer { saving = false }
                do {
                    try await model.mutate { ledger in
                        if returning { try ledger.returnToFriend(expenseID: capturedTarget.expense.id, shareID: capturedTarget.share.id, cents: n, date: recordedDate) }
                        else { try ledger.repay(expenseID: capturedTarget.expense.id, shareID: capturedTarget.share.id, cents: n, date: recordedDate) }
                    }
                    model.showSaved(); dismiss()
                } catch { self.error = error.localizedDescription }
            }
        } catch { self.error = error.localizedDescription }
    }
}
