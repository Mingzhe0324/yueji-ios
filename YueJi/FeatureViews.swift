import SwiftUI
import UniformTypeIdentifiers
import MapKit
import UserNotifications

struct DuplicateReviewView: View {
    @Environment(\.locale) private var uiLocale
    @EnvironmentObject var model: LedgerModel
    @State private var deleting: Expense?
    /// The entry whose page is open.
    @State private var opened: String?
    var body: some View {
        let _ = uiLocale.identifier
        List {
            let pairs = model.ledger.duplicatePairs()
            if pairs.isEmpty {
                IslandEmptyState(title: tr("暂无疑似重复", "No suspected duplicates", "Tiada pendua disyaki"),
                                 message: tr("同一笔钱如果记了两次，会列在这里。", "A payment that was recorded twice shows up here.", "Bayaran yang direkod dua kali muncul di sini."), mood: .excited)
                    .listRowBackground(Color.clear)
            }
            ForEach(pairs) { pair in
                Section {
                    DuplicateEntryRow(entry: pair.first, open: { opened = pair.first.id }) { deleting = pair.first }
                    DuplicateEntryRow(entry: pair.second, open: { opened = pair.second.id }) { deleting = pair.second }
                    Button(tr("两笔都保留", "Keep both", "Simpan kedua-duanya")) { model.change { [pair] in $0.dismissedDuplicates.insert(pair.id) } }
                }
            }
            Section {
                if !model.ledger.dismissedDuplicates.isEmpty {
                    Button(tr("重新检查已忽略的项目", "Review dismissed pairs again", "Semak semula pasangan diabaikan")) { model.change { $0.dismissedDuplicates = [] } }
                }
            } footer: {
                if !pairs.isEmpty {
                    Text(tr("金额相同，而且商户相同或来自不同来源。不会自动删除任何账目。", "The same amount, from the same shop or from two sources. Nothing is deleted by itself.", "Amaun sama, daripada kedai sama atau dua sumber. Tiada rekod dipadam sendiri."))
                }
            }
        }.yuejiListSurface().navigationTitle(tr("重复账目检查", "Duplicate review", "Semakan pendua")).navigationBarTitleDisplayMode(.inline)
            .navigationDestination(item: $opened) { id in ExpenseDetailView(id: id, embeddedInNavigation: true) }
            .confirmationDialog(tr("删除此账目及其分账、还款和退款？无法自动合并这些资料。", "Delete this entry and its splits, repayments and refunds? These cannot be merged automatically.", "Padam rekod serta pembahagian dan bayaran baliknya? Data ini tidak dapat digabungkan automatik."), isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) {
                Button(tr("确认删除", "Delete", "Padam"), role: .destructive) {
                    guard let entry = deleting else { return }
                    deleting = nil
                    // The same delete as everywhere else: it refuses settled entries, takes the linked notice along and offers Undo.
                    Task {
                        do { try await model.deleteExpense(entry) }
                        catch { model.error = error.localizedDescription }
                    }
                }
            }
    }
}
/// One of two entries that may be the same payment: where it came from and when tell them apart, and each has its own Delete.
private struct DuplicateEntryRow: View {
    @EnvironmentObject private var model: LedgerModel
    @Environment(\.dynamicTypeSize) private var typeSize
    let entry: Expense
    let open: () -> Void
    let delete: () -> Void
    private var pill: some View {
        Text(tr("删除", "Delete", "Padam")).font(.footnote.weight(.semibold)).foregroundStyle(IslandPalette.coral)
            .lineLimit(1).padding(.horizontal, 12).padding(.vertical, 5)
            .background(IslandPalette.coral.opacity(0.12), in: Capsule())
    }
    private var origin: String {
        var parts: [String] = [sourceLabel(entry.source), recordDay(entry.date)]
        if let time = recordTime(entry.date) { parts.append(time) }
        return parts.joined(separator: " · ")
    }
    var body: some View {
        Button(action: open) {
            HStack(spacing: 8) {
                RecordRow(symbol: model.ledger.categorySymbol(entry.category), color: model.ledger.categoryTint(entry.category), title: entry.displayName) {
                    TransactionAmount(cents: entry.purchaseDisplayCents, direction: entry.purchaseDirection)
                } details: {
                    let large: Bool = typeSize.isAccessibilitySize
                    let line: AnyLayout = large ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6)) : AnyLayout(HStackLayout(spacing: 8))
                    line {
                        Text(origin).font(.footnote).foregroundStyle(.secondary)
                        if !large { Spacer(minLength: 0) }
                        pill.rowActionSpot()
                    }
                }
                RowChevron()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(ElegantPressStyle())
        .accessibilityIdentifier("duplicate.open")
        .rowAction {
            Button(action: delete) {
                pill.padding(.horizontal, 12).padding(.vertical, 9).contentShape(Rectangle())
                    .padding(.horizontal, -12).padding(.vertical, -9)
            }
            .buttonStyle(TilePressStyle())
            .accessibilityLabel(tr("删除 ", "Delete ", "Padam ") + entry.displayName + " · " + origin)
            .accessibilityIdentifier("duplicate.delete")
        }
    }
}
struct RefundsView: View {
    @Environment(\.locale) private var uiLocale
    @EnvironmentObject var model: LedgerModel
    let expenseID: String
    @State private var amount = ""
    @State private var custom = false
    @State private var refundReceivedByMe = false
    @State private var refundAccountID: String?
    @State private var allocations: [String: String] = [:]
    @State private var date = Date()
    @State private var undo: RefundRecord?
    @State private var error: String?
    private var expense: Expense? { model.expense(id: expenseID) }
    private var saving: Bool { model.isWorking("refund-" + expenseID) }
    /// Written down as an entry is: the amount first, then where it went and when.
    @ViewBuilder private func adding(_ e: Expense) -> some View {
        let left: Int = e.cents - e.refunded
        let whole: Bool = (try? toCents(amount)) == left
        Section {
            VStack(alignment: .leading, spacing: 0) {
                Text(tr("收到的退款", "Refund received", "Bayaran balik diterima") + " · " + e.merchant)
                    .font(.subheadline.weight(.medium)).foregroundStyle(.secondary).lineLimit(2)
                EntryAmountRow(amount: amount, currency: "MYR") {
                    TextField("0.00", text: $amount).keyboardType(.decimalPad)
                        .accessibilityLabel(tr("实际收到的退款 · MYR", "Refund received · MYR", "Bayaran balik diterima · MYR"))
                        .accessibilityIdentifier("refund.amount")
                }
                // Most of the time everything comes back.
                Button {
                    FeedbackHaptics.selection()
                    amount = Currency.input(left, "MYR")
                } label: {
                    Text(tr("全额", "All of it", "Semuanya") + " · " + money(left)).font(.subheadline.weight(.medium)).monospacedDigit()
                        .modifier(ChipShape(chosen: whole))
                }
                .buttonStyle(TilePressStyle())
                .accessibilityIdentifier("refund.all")
            }
            .amountMoon(AmountCompany(saving: saving))
            .pageRow(top: 12, bottom: 12)
        }.listSectionSpacing(8)
        Section {
            if let payer = e.paidByFriend {
                Picker(tr("谁收到退款", "Who received the refund", "Siapa menerima bayaran balik"), selection: $refundReceivedByMe) {
                    Text(payer).tag(false)
                    Text(tr("我", "Me", "Saya")).tag(true)
                }
            }
            if e.paidByFriend == nil || refundReceivedByMe {
                // With none chosen it goes back to the account that paid.
                BankAccountPicker(selection: Binding(get: { refundAccountID ?? e.bankAccountID }, set: { refundAccountID = $0 ?? e.bankAccountID }), side: .into)
                    .accessibilityIdentifier("refund.receivingAccount")
            }
            DatePicker(tr("退款日期", "Refund date", "Tarikh bayaran balik"), selection: $date, displayedComponents: .date)
            Toggle(tr("指定退款分配", "Custom refund allocation", "Agihan bayaran balik sendiri"), isOn: $custom)
            if custom {
                RefundAllocationFields(expense: e, values: $allocations)
            } else { RefundAllocationPreview(expense: e, amount: amount) }
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                Text(tr("默认按比例分摊，也可以自己填。朋友已经还过的部分，要退给对方。", "Shared in proportion unless you type the amounts. What friends already paid you back goes back to them.", "Dikongsi mengikut kadar melainkan anda menaip amaun. Yang sudah dibayar rakan dipulangkan kepada mereka."))
                if e.paidByFriend != nil {
                    Text(tr("退款减少个人消费。若退款进入我账户，仍需向代付朋友结清相应款项。", "Refunds reduce personal spending. A refund into my account still needs to be accounted for with the friend who paid.", "Bayaran balik mengurangkan belanja peribadi. Pulangan ke akaun saya masih perlu diambil kira dengan rakan pembayar."))
                }
            }
        }
        Section {
            Button(tr("保存退款", "Save refund", "Simpan bayaran balik")) { save(e) }
                .buttonStyle(LedgerPrimaryActionStyle())
                .disabled(amount.isEmpty || (e.paidByFriend != nil && refundReceivedByMe && refundAccountID == nil) || saving)
                .accessibilityIdentifier("refund.save")
                .pageRow(top: 3, bottom: 3)
        }
    }
    /// What came back already, as a record like any other. It can be undone.
    private func refundRow(_ r: RefundRecord, of e: Expense) -> some View {
        RecordRow(symbol: "arrow.uturn.backward", color: IslandPalette.mint, title: dateLabel(r.date)) {
            TransactionAmount(cents: r.cents, direction: e.paidByFriend == nil || r.receivedByMe == true ? .incoming : .neutral)
        } details: {
            VStack(alignment: .leading, spacing: 2) {
                Text(tr("我的退款：", "My refund: ", "Pulangan saya: ") + money(r.personalCents))
                Text(tr("退款收款人：", "Refund received by: ", "Bayaran balik diterima oleh: ") + (r.receivedByMe == true ? tr("我", "Me", "Saya") : e.payerLabel))
                if let accountID = e.refundAccountID(r), let account = model.ledger.bankAccounts.first(where: { $0.id == accountID }) {
                    Text(account.name)
                }
                ForEach(e.shares) { share in
                    if let cents = r.shares[share.id], cents > 0 { Text(share.name + ": " + money(cents)) }
                }
            }
            .font(.footnote).foregroundStyle(.secondary)
            ForEach(model.ledger.tngNotices.filter { $0.resolution == "refund" && $0.relatedRecordID == e.id && $0.relatedRefundID == r.id }) { notice in
                NavigationLink { TNGNoticeView(id: notice.id) } label: {
                    Text(tr("查看退款通知", "View refund notification", "Lihat notifikasi bayaran balik")).font(.footnote)
                }
            }
            RowPillButton(title: tr("撤销", "Undo", "Batal"), role: .destructive) { undo = r }
        }
    }
    private func save(_ e: Expense) {
        do {
            let n = try toCents(amount)
            let distribution: [String: Int]?
            if custom { distribution = try allocations.mapValues { try optionalMoney($0) ?? 0 } }
            else { distribution = nil }
            let receivedByMe = e.paidByFriend == nil ? nil : refundReceivedByMe
            let accountID = e.paidByFriend == nil || refundReceivedByMe ? refundAccountID : nil
            model.perform(key: "refund-" + expenseID, action: { [expenseID, date] in
                try $0.addRefund(expenseID: expenseID, cents: n, date: date, custom: distribution, receivedByMe: receivedByMe, bankAccountID: accountID)
            }, completion: { _ in amount = ""; allocations = [:]; model.showSaved(moment: .received) }, failure: { self.error = $0.localizedDescription })
        } catch { self.error = error.localizedDescription }
    }
    var body: some View {
        let _ = uiLocale.identifier
        Form {
            if let e = expense {
                if e.refunded < e.cents { adding(e) }
                Section(e.refunded < e.cents ? tr("这笔购买", "The purchase", "Pembelian ini") : e.merchant) {
                    LabeledContent(tr("购买总额", "Purchase total", "Jumlah pembelian")) { TransactionAmount(cents: e.cents, direction: .outgoing) }
                    if e.refunded > 0 {
                        LabeledContent(tr("已退款", "Refunded", "Dipulangkan"), value: money(e.refunded))
                        LabeledContent(tr("净消费（含朋友）", "Net cost (all shares)", "Kos bersih (semua bahagian)"), value: money(e.cents - e.refunded))
                    }
                    ForEach(model.ledger.tngNotices.filter { $0.expectedRefundExpenseID == e.id && $0.status == "pending" }) { refund in
                        NavigationLink { FinancialNoticeReviewView(id: refund.id, initialPurpose: "refund") } label: {
                            LabeledContent(tr("退款待到账", "Refund awaiting arrival", "Bayaran balik belum diterima"), value: money(refund.cents ?? 0))
                        }
                    }
                }
                if let refunds = e.refunds, !refunds.isEmpty {
                    Section(tr("退款历史", "Refund history", "Sejarah bayaran balik")) {
                        ForEach(refunds) { record in refundRow(record, of: e) }
                    }
                }
                if e.paidByFriend == nil && e.refunded > 0 {
                    Section(tr("退回朋友", "Return to friends", "Pulangkan kepada rakan")) {
                        ForEach(e.shares.filter { $0.refunded > 0 }) { share in
                            let due = max(0, -model.ledger.outstanding(expense: e, share: share))
                            if due > 0 {
                                NavigationLink {
                                    RefundFriendPaymentView(expenseID: e.id, shareID: share.id)
                                } label: {
                                    LabeledContent(share.name, value: money(due))
                                }
                            } else {
                                LabeledContent(share.name, value: tr("无需退回", "Nothing to return", "Tiada pulangan diperlukan"))
                            }
                        }
                    }
                }
                if e.refunded > 0 {
                    Section {
                        DisclosureGroup(tr("关联收付款", "Linked receipts and payments", "Penerimaan dan bayaran dipautkan")) {
                            ForEach(model.ledger.settlements.filter { $0.lines.contains { $0.expense.id == e.id && $0.applied != 0 } }) { record in
                                NavigationLink { SettlementDetailView(id: record.id) } label: { SettlementRecordRow(record: record, named: true) }
                            }
                            ForEach(e.shares) { share in
                                ForEach(share.repayments) { payment in
                                    LabeledContent(share.name + " · " + dateLabel(payment.date), value: money(payment.cents))
                                }
                            }
                        }
                    }
                }
            } else {
                IslandEmptyState(title: tr("记录已删除", "Entry was deleted", "Rekod telah dipadam"), mood: .sad).listRowBackground(Color.clear)
            }
        }.yuejiListSurface().numberPadBar().entryFormSpacing().navigationTitle(tr("退款记录", "Refunds", "Bayaran balik")).navigationBarTitleDisplayMode(.inline)
            .onAppear { if refundAccountID == nil { refundAccountID = expense?.bankAccountID } }
            .alert(tr("退款", "Refund", "Bayaran balik"), isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) { Button("OK") {} } message: { Text(error ?? "") }
            .confirmationDialog(tr("撤销退款？若已退钱给对方，请先核对返款记录。", "Undo refund? Check any money already returned to friends first.", "Batalkan bayaran balik? Semak wang yang sudah dipulangkan kepada rakan dahulu."), isPresented: Binding(get: { undo != nil }, set: { if !$0 { undo = nil } }), titleVisibility: .visible) {
                Button(tr("撤销", "Undo", "Batal"), role: .destructive) { if let r = undo { model.perform(key: "refund-" + expenseID, action: { [expenseID, r] in try $0.removeRefund(expenseID: expenseID, refundID: r.id) }, completion: { _ in model.showSaved(moment: .returned) }) }; undo = nil }
            }
    }
}
private struct RefundAllocationPreview: View {
    @Environment(\.locale) private var uiLocale
    let expense: Expense
    let amount: String

    private struct AllocationRow: Identifiable {
        let id: String
        let label: String
    }

    private var rows: [AllocationRow] {
        guard let cents = try? toCents(amount) else { return [] }
        let friendCapacities: [Int] = expense.shares.map { $0.cents - $0.refunded }
        let capacities: [Int] = [expense.personal] + friendCapacities
        guard let parts = try? allocateRefund(cents, capacities: capacities) else { return [] }
        let ownerTitle: String = tr("减少我的消费：", "Reduces my spending by: ", "Mengurangkan belanja saya: ")
        var result = [AllocationRow(id: "owner", label: ownerTitle + money(parts[0]))]
        for (index, share) in expense.shares.enumerated() {
            let formattedAmount: String = money(parts[index + 1])
            let label: String = "\(share.name): \(formattedAmount)"
            result.append(AllocationRow(id: "friend-" + share.id, label: label))
        }
        return result
    }

    var body: some View {
        let _ = uiLocale.identifier
        ForEach(rows) { row in
            if row.id == "owner" {
                Text(row.label)
            } else {
                Text(row.label).font(.caption)
            }
        }
    }
}

struct FriendSummaryView: View {
    @Environment(\.locale) private var uiLocale
    @EnvironmentObject var model: LedgerModel
    @State private var showingSettled = false
    private func link(_ friend: FriendBalance) -> some View {
        NavigationLink { FriendDetailView(key: friend.id) } label: { FriendBalanceRow(friend: friend) }
    }
    var body: some View {
        let _ = uiLocale.identifier
        List {
            if model.friends.isEmpty {
                IslandEmptyState(title: tr("还没有朋友", "No friends yet", "Belum ada rakan"),
                                 message: tr("分账或代付后，每位朋友的余额会出现在这里。", "Split a payment or lend money, and each friend's balance appears here.", "Bahagi bayaran atau pinjamkan wang, dan baki setiap rakan muncul di sini."))
                    .listRowBackground(Color.clear)
            } else {
                DisclosureGroup {
                Text(tr("同名就算同一个人；两个 Amy 请用不同的名字。还款先抵最早的欠款。", "The same name is the same person, so give two Amys different names. Payments clear the oldest debts first.", "Nama yang sama dikira orang yang sama, jadi beri nama berbeza kepada dua Amy. Bayaran menyelesaikan hutang terlama dahulu.")).font(.footnote)
                } label: {
                    IslandRowLabel(title: tr("如何汇总", "How balances work", "Cara baki dikira"), symbol: "info.circle.fill", color: IslandPalette.sky)
                }
                Section {
                    ForEach(model.friends.filter { $0.owed != 0 || $0.payable != 0 }) { friend in link(friend) }
                    let done: [FriendBalance] = model.friends.filter { $0.owed == 0 && $0.payable == 0 }
                    if !done.isEmpty {
                        DisclosureGroup(isExpanded: $showingSettled) {
                            ForEach(done) { friend in link(friend) }
                        } label: {
                            IslandRowLabel(title: tr("已结清", "Settled", "Selesai"), symbol: "checkmark", color: IslandPalette.mint, value: String(done.count))
                        }
                    }
                }
            }
        }.yuejiListSurface().navigationTitle(tr("朋友欠款汇总", "Friend balances", "Baki rakan")).navigationBarTitleDisplayMode(.inline)
    }
}
struct FuelCalculatorView: View {
    @Environment(\.locale) private var uiLocale
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject var model: LedgerModel
    @State private var names = Array(repeating: "", count: 20)
    @State private var initialized = false
    @AppStorage("autoFuelPrice") private var autoPrice = true
    @AppStorage("fuelType") private var fuelType = "ron95"
    @State private var fuelStatus = ""
    @State private var fetchingFuel = false
    @State private var feedback: String?
    @State private var draft: Expense?
    @State private var distance = ""
    @State private var consumption = ""
    @State private var price = ""
    @State private var parking = ""
    @State private var toll = ""
    @State private var friends = 2
    @State private var includeMe = true
    private var estimate: Int? {
        guard let km = try? parseRate(distance), let litres = try? parseRate(consumption), let unit = try? parseRate(price),
              let p = optionalCost(parking), let t = optionalCost(toll) else { return nil }
        return try? FuelEstimate(distance: km, litresPer100km: litres, pricePerLitre: unit, parking: p, toll: t).total()
    }
    private func shareText(total: Int, values: [Int]) -> String {
        var lines = [tr("行程费用估算", "Trip cost estimate", "Anggaran kos perjalanan"), money(total)]
        for index in values.indices {
            let name = names[index].trimmingCharacters(in: .whitespacesAndNewlines)
            let label = name.isEmpty ? tr("朋友 ", "Friend ", "Rakan ") + String(index + 1) : name
            lines.append(label + ": " + money(values[index]))
        }
        return lines.joined(separator: "\n")
    }
    private func optionalCost(_ text: String) -> Int? { text == "0" || text == "0.00" || text.isEmpty ? 0 : try? toCents(text) }
    /// What everybody pays of an estimate: the friends in their order, then the driver.
    private func shares(of total: Int) -> (friends: [Int], driver: Int) {
        let values: [Int] = equalShares(total: total, count: friends, includeMe: includeMe)
        return (friends: values, driver: total - values.reduce(0, +))
    }
    /// One number of the trip: what it is on the left, its unit on the right.
    private func number(_ title: String, _ unit: String, _ text: Binding<String>, hint: String = "0") -> some View {
        let large: Bool = typeSize.isAccessibilitySize
        let layout: AnyLayout = large ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
        return layout {
            // The whole name, also on a small phone.
            Text(title).foregroundStyle(large ? Color.secondary : Color.primary).fixedSize(horizontal: false, vertical: true).layoutPriority(1)
                .accessibilityHidden(true)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                TextField(hint, text: text).keyboardType(.decimalPad).multilineTextAlignment(large ? .leading : .trailing).frame(minWidth: 48)
                    .accessibilityLabel(title)
                Text(unit).foregroundStyle(.secondary).fixedSize()
            }
        }
    }
    private var tripSection: some View {
        Section {
            number(tr("里程（往返合计）", "Distance, both ways", "Jarak pergi balik"), "km", $distance)
            number(tr("油耗", "Fuel use", "Penggunaan minyak"), "L / 100 km", $consumption)
            Toggle(tr("自动获取官方油价", "Automatic official fuel price", "Harga minyak rasmi automatik"), isOn: $autoPrice)
            if autoPrice {
                Picker(tr("油品 / 地区", "Fuel / region", "Minyak / wilayah"), selection: $fuelType) {
                    ForEach(FuelPriceService.types, id: \.self) { Text(FuelPriceService.label($0)).tag($0) }
                }
            }
            number(tr("油价", "Fuel price", "Harga minyak"), "RM / L", $price, hint: fetchingFuel ? "…" : "0.00").disabled(autoPrice)
        } footer: {
            if autoPrice {
                VStack(alignment: .leading, spacing: 6) {
                    if !fuelStatus.isEmpty { Text(fuelStatus) }
                    Text(tr("BUDI95 请仅在自己符合资格且本次适用时选择。", "Choose BUDI95 only if eligible and applicable to this purchase.", "Pilih BUDI95 hanya jika layak dan terpakai untuk pembelian ini."))
                }
            }
        }
    }
    private var extrasSection: some View {
        Section {
            number(tr("停车费", "Parking", "Parkir"), "RM", $parking, hint: tr("选填", "Optional", "Pilihan"))
            number(tr("过路费", "Tolls", "Tol"), "RM", $toll, hint: tr("选填", "Optional", "Pilihan"))
        } footer: {
            Text(tr("停车和过路费可以留空。油费已经记过？请改在那笔账里分账，才不会算两次。", "Parking and tolls can stay empty. Fuel already recorded? Split that entry instead, so it isn't counted twice.", "Parkir dan tol boleh dikosongkan. Minyak sudah direkod? Bahagikan rekod itu supaya tidak dikira dua kali."))
        }
    }
    /// Who rides along, with what each of them pays.
    private func friendsSection(_ values: [Int]?, driver: Int?) -> some View {
        Section {
            Stepper(tr("朋友人数：", "Friends: ", "Bilangan rakan: ") + String(friends), value: $friends, in: 0...20)
            ForEach(0..<friends, id: \.self) { index in
                HStack(spacing: 12) {
                    TextField(tr("朋友姓名 ", "Friend name ", "Nama rakan ") + String(index + 1), text: $names[index])
                    if let values, index < values.count { Text(money(values[index])).monospacedDigit().foregroundStyle(.secondary) }
                }
            }
            Toggle(tr("司机也参与分摊", "Include driver in split", "Pemandu turut berkongsi"), isOn: $includeMe).disabled(friends == 0)
            if let driver, friends > 0 { LabeledContent(tr("司机份额", "Driver's share", "Bahagian pemandu"), value: money(driver)) }
        }
    }
    var body: some View {
        let _ = uiLocale.identifier
        let total: Int? = estimate
        let split = total.map { shares(of: $0) }
        Form {
            Section {
                PageHeadline(title: tr("估算结果", "Estimated cost", "Kos anggaran"), cents: total ?? 0) {
                    if total == nil {
                        Text(tr("填入有效里程、油耗和油价后显示结果。", "Enter valid distance, fuel use and price to calculate.", "Isi jarak, penggunaan dan harga sah untuk mengira.")).font(.footnote).foregroundStyle(.secondary)
                    }
                }
                .pageRow(top: 12, bottom: 12)
            }.listSectionSpacing(8)
            tripSection
            extrasSection
            friendsSection(split?.friends, driver: split?.driver)
            Section {
                Button(tr("保存到账本", "Save to ledger", "Simpan ke lejar")) {
                    guard let total, let split else { return }
                    let shares: [Share] = split.friends.indices.map { Share(name: names[$0], cents: split.friends[$0]) }
                    draft = Expense(merchant: tr("行程费用", "Trip cost", "Kos perjalanan"), cents: total, category: "交通", fuel: true, shares: shares)
                }
                .buttonStyle(LedgerPrimaryActionStyle()).disabled((total ?? 0) <= 0).pageRow(top: 3, bottom: 3)
            }
            Section {
                if let total, let split {
                    ShareLink(item: shareText(total: total, values: split.friends)) {
                        IslandRowLabel(title: tr("分享估算", "Share estimate", "Kongsi anggaran"), symbol: "square.and.arrow.up", color: IslandPalette.leaf)
                    }
                }
                ActionRow(title: tr("保存油耗、油价和同行朋友", "Save fuel use, price and companions", "Simpan penggunaan minyak, harga dan rakan"), symbol: "bookmark.fill", color: IslandPalette.sky) {
                    do {
                        let defaults = TripDefaults(consumption: consumption, price: price, companions: Array(names.prefix(friends)), includeDriver: includeMe)
                        try defaults.validate(); model.perform(key: "trip-defaults", action: { $0.tripDefaults = defaults }, completion: { _ in model.showSaved() })
                        feedback = tr("已保存，下次打开自动填入。", "Saved. Applied next time you open the calculator.", "Disimpan. Diisi apabila kalkulator dibuka semula.")
                    } catch { feedback = error.localizedDescription }
                }
                if model.ledger.tripDefaults != nil {
                    Button(tr("清除常用资料", "Clear defaults", "Kosongkan tetapan"), role: .destructive) { model.change { $0.tripDefaults = nil } }
                }
            } footer: {
                Text(tr("只保存油耗、油价和同行朋友；里程、停车费及过路费每次重新填写。", "Only fuel use, price and companions are saved. Enter distance, parking and tolls for each trip.", "Hanya penggunaan minyak, harga dan rakan disimpan. Isi jarak, parkir dan tol setiap perjalanan."))
            }
        }.yuejiListSurface().numberPadBar().navigationTitle(tr("油费计算器", "Fuel calculator", "Kalkulator minyak")).navigationBarTitleDisplayMode(.inline)
            .onAppear {
                guard !initialized else { return }; initialized = true
                if let defaults = model.ledger.tripDefaults {
                    consumption = defaults.consumption; price = defaults.price; friends = defaults.companions.count; includeMe = defaults.includeDriver
                    for i in defaults.companions.indices { names[i] = defaults.companions[i] }
                }
            }
            .task(id: fuelType + String(autoPrice)) {
                guard !model.isPreview else { return }
                guard autoPrice else { return }
                let type = fuelType
                fetchingFuel = true; defer { fetchingFuel = false }
                if let q = FuelPriceService.cached(type) {
                    price = NSDecimalNumber(decimal: q.price).stringValue
                    fuelStatus = "data.gov.my · " + q.effective + tr(" · 缓存", " · cached", " · cache")
                } else { price = ""; fuelStatus = "" }
                do {
                    let q = try await FuelPriceService.fetch(type); try Task.checkCancellation()
                    price = NSDecimalNumber(decimal: q.price).stringValue
                    fuelStatus = "MOF / data.gov.my · " + q.effective
                } catch {
                    if !Task.isCancelled, fuelStatus.isEmpty {
                        fuelStatus = tr("暂时查不到油价。请关闭自动获取，自己填写油价。", "Couldn't get the price just now. Turn off the automatic price and type it yourself.", "Harga tidak dapat diperoleh sekarang. Matikan harga automatik dan isi sendiri.")
                    } else if !Task.isCancelled { fuelStatus += tr(" · 更新失败，请检查缓存日期", " · refresh failed; check cache date", " · kemas kini gagal; semak tarikh cache") }
                }
            }
            .alert(tr("行程资料", "Trip defaults", "Tetapan perjalanan"), isPresented: Binding(get: { feedback != nil }, set: { if !$0 { feedback = nil } })) { Button("OK") {} } message: { Text(feedback ?? "") }
            .sheet(item: $draft) { entry in
                ExpenseEditor(original: nil, initialDraft: entry, onSaved: { dismiss() })
            }
    }
}
struct AutomationStatusView: View {
    @Environment(\.locale) private var uiLocale
    @EnvironmentObject var model: LedgerModel
    @State private var recoveryInputs: [AutomationDelivery] = []
    @State private var recoveryError: String?
    @State private var unreadableInputs = 0
    @State private var retrying = false
    @State private var openingSetup = false
    private func outcome(_ key: String, source: String) -> String {
        switch key {
        case "pending": return tr("等你确认", "Needs your review", "Perlu semakan anda")
        case "resolved": return tr("已确认用途", "Purpose confirmed", "Tujuan disahkan")
        case "saved": return tr("已记到账本", "Added to your ledger", "Ditambah ke lejar")
        case "duplicate": return tr("已跳过重复记录", "Duplicate skipped", "Pendua dilangkau")
        case "ignored": return tr("没有记成消费", "Not recorded as spending", "Tidak direkod sebagai belanja")
        case "checked": return source == "Recurring" ? tr("已检查固定消费", "Recurring bills checked", "Bil berulang disemak") : tr("已处理", "Processed", "Diproses")
        default: return tr("未能完成记账", "Could not finish recording", "Rekod tidak dapat diselesaikan")
        }
    }
    var body: some View {
        let _ = uiLocale.identifier
        List {
            PendingBookkeepingCard()
            if !recoveryInputs.isEmpty || recoveryError != nil || unreadableInputs > 0 {
                Section(tr("还没保存的账目", "Entries waiting to save", "Rekod menunggu untuk disimpan")) {
                    if !recoveryInputs.isEmpty {
                        LabeledContent(tr("等待保存", "Waiting to save", "Menunggu untuk disimpan"), value: String(recoveryInputs.count))
                        Text(tr("资料已保留，打开月记时会再次尝试。你也可以现在重试。", "The details are kept for another attempt when you open YueJi. You can also retry now.", "Butiran disimpan untuk dicuba semula apabila YueJi dibuka. Anda juga boleh cuba sekarang."))
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    if unreadableInputs > 0 {
                        let count: Int = unreadableInputs
                        Text(tr("有 \(count) 笔资料无法读取，请对照银行记录手动补上。其他账目不受影响。", LocalizedPhrase("Couldn't read \(count) saved payments. Check your bank and add anything missing by hand. Other entries aren't affected."), "\(count) bayaran tersimpan tidak dapat dibaca. Semak bank anda dan tambah yang tiada secara manual. Rekod lain tidak terjejas."))
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    if let recoveryError {
                        Text(localizedError(recoveryError)).font(.footnote).textSelection(.enabled)
                    }
                    Button(retrying ? tr("正在重试…", "Retrying…", "Sedang mencuba…") : tr("再试一次", "Try again", "Cuba lagi")) {
                        retrying = true
                        Task {
                            recoveryError = await AutomationRecovery.shared.retryPending(manual: true)
                            model.reload(postRecurring: false)
                            loadRecoveryInputs(); retrying = false
                        }
                    }.disabled(retrying)
                    ForEach(Array(recoveryInputs.prefix(20))) { input in
                        DisclosureGroup(sourceLabel(input.source) + " · " + dateLabel(input.receivedAt, time: true)) {
                            Text(input.attempts >= 3
                                 ? tr("多次尝试后仍未保存，请查看原因后再试。", "Still unsaved after several attempts. Review the reason before retrying.", "Masih belum disimpan selepas beberapa cubaan. Semak sebab sebelum mencuba lagi.")
                                 : tr("资料已保留，等待保存。", "Details kept, waiting to save.", "Butiran disimpan, menunggu untuk direkod."))
                                .font(.footnote).foregroundStyle(.secondary)
                            if let error = input.lastError { Text(localizedError(error)).font(.footnote).textSelection(.enabled) }
                            if input.kind == "applePay" {
                                LabeledContent(tr("收到的金额", "Received amount", "Amaun diterima"), value: input.amount.map { String($0) } ?? "—")
                                LabeledContent(tr("收到的币种", "Received currency", "Mata wang diterima"), value: input.currency)
                                LabeledContent(tr("商户", "Merchant", "Peniaga"), value: input.merchant)
                                LabeledContent(tr("采用的日期", "Effective date", "Tarikh digunakan"), value: dateLabel(input.applePayDate, time: true))
                            }
                        }
                    }
                }
            }
            if model.ledger.automationEvents.isEmpty {
                IslandEmptyState(title: tr("还没有收到付款资料", "No payment details received yet", "Belum menerima butiran bayaran"),
                                 message: tr("先完成自动记账设置；收到资料后，处理结果会出现在这里。", "Set up automatic recording first. Results appear here after payment details arrive.", "Sediakan rekod automatik dahulu. Hasil akan muncul selepas butiran bayaran diterima.")) {
                    Button(tr("查看设置步骤", "Setup instructions", "Langkah persediaan")) { openingSetup = true }.yuejiActionButton()
                }
                .listRowBackground(Color.clear)
            } else {
                Section {
                    ForEach(model.ledger.automationEvents) { event in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(sourceLabel(event.source) + " · " + outcome(event.outcome, source: event.source)).font(.body.weight(.medium))
                            Text(dateLabel(event.date, time: true)).font(.footnote).foregroundStyle(.secondary)
                            if !event.detail.isEmpty {
                                Text(localizedError(event.detail)).font(.footnote).foregroundStyle(.secondary).textSelection(.enabled)
                            }
                        }.padding(.vertical, 4)
                    }
                } header: {
                    Text(tr("最近记录", "Recent activity", "Aktiviti terkini"))
                } footer: {
                    Text(tr("这里只显示月记收到的资料。若少了一笔，请检查快捷指令设置。", "Only details received by YueJi appear here. Check Shortcuts if a transaction is missing.", "Hanya butiran yang diterima YueJi dipaparkan. Semak Pintasan jika transaksi tiada."))
                }
                Section {
                    NavigationLink { AutomationSetupView() } label: {
                        IslandRowLabel(title: tr("查看设置步骤", "Setup instructions", "Langkah persediaan"), symbol: "list.number", color: IslandPalette.sky)
                    }
                }
            }
        }.yuejiListSurface().navigationTitle(tr("最近自动记账", "Recent automatic entries", "Rekod automatik terkini")).navigationBarTitleDisplayMode(.inline)
            .navigationDestination(isPresented: $openingSetup) { AutomationSetupView() }
            .task { loadRecoveryInputs() }
            .refreshable { recoveryError = nil; await model.refresh(postRecurring: false); loadRecoveryInputs() }
    }
    private func loadRecoveryInputs() {
        do {
            let inbox = AutomationInbox.shared
            recoveryInputs = try inbox.pending()
            unreadableInputs = try inbox.unreadableCount()
        }
        catch { recoveryError = error.localizedDescription }
    }
}

struct FriendSpendingView: View {
    @Environment(\.locale) private var uiLocale
    @EnvironmentObject var model: LedgerModel
    let friend: String
    @State private var month = Date()
    @State private var allMonths = true
    @State private var breakdown = FriendSpending()
    @State private var entries: [Expense] = []
    @State private var loadedQuery: LedgerTimelineQuery?
    private var query: LedgerTimelineQuery { LedgerTimelineQuery(revision: model.ledgerRevision, month: month, search: String(allMonths), filter: LedgerFilter(), provider: friend) }
    /// Largest first; equal amounts keep the app's order.
    private var rankedCategories: [String] {
        let names: [String] = model.ledger.categoryNames.filter { (breakdown.categories[$0] ?? 0) > 0 }
        let ranked = names.enumerated().sorted { a, b in
            let left: Int = breakdown.categories[a.element] ?? 0
            let right: Int = breakdown.categories[b.element] ?? 0
            return left == right ? a.offset < b.offset : left > right
        }
        return ranked.map(\.element)
    }
    private var name: String { model.friends.first { $0.id == friend }?.name ?? friend }
    var body: some View {
        let _ = uiLocale.identifier
        let requestedQuery = query, selectedMonth = allMonths ? nil : month
        List {
            Section {
                ChipPicker(title: tr("期间", "Period", "Tempoh"), selection: $allMonths,
                           choices: [(true, tr("全部月份", "All months", "Semua bulan")), (false, tr("按月", "By month", "Mengikut bulan"))])
                    .pageRow(top: 3, bottom: 3)
                if !allMonths { MonthPicker(month: $month).pageRow() }
                PageHeadline(title: tr("净消费份额", "Net spending share", "Bahagian belanja bersih"), cents: breakdown.net) {
                    if breakdown.refunds > 0 {
                        Text(tr("已扣退款 ", "After refunds of ", "Selepas bayaran balik ") + money(breakdown.refunds))
                            .font(.footnote).foregroundStyle(.secondary).monospacedDigit()
                    }
                }
                // Hidden until known, and a view of its own then, so it never rolls up from zero.
                .id(loadedQuery == nil).opacity(loadedQuery == nil ? 0 : 1)
                .pageRow(top: 8, bottom: 12)
            }.listSectionSpacing(8)
            Section(tr("分别花在哪里", "Where the money went", "Ke mana wang dibelanjakan")) {
                if breakdown.net == 0 { Text(tr("暂无净消费", "No net spending", "Tiada belanja bersih")).foregroundStyle(.secondary) }
                ForEach(rankedCategories, id: \.self) { category in
                    let n: Int = breakdown.categories[category] ?? 0
                    ShareRow(symbol: model.ledger.categorySymbol(category), color: model.ledger.categoryTint(category), title: categoryLabel(category),
                             cents: n, largest: breakdown.categories[rankedCategories.first ?? category] ?? n, total: breakdown.net) { AnimatedMoney(cents: n) }
                }
            }
            Section {
                ForEach(entries) { e in
                    let share = e.shares.filter { friendKey($0.name) == friend }.reduce(0) { $0 + $1.cents - $1.refunded }
                    NavigationLink { ExpenseDetailView(id: e.id, embeddedInNavigation: true) } label: {
                        RecordRow(symbol: model.ledger.categorySymbol(e.category), color: model.ledger.categoryTint(e.category), title: e.displayName) {
                            Text(money(share))
                        } details: {
                            Text(e.categorySummary + " · " + recordDay(e.date)).font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                }
            } header: {
                Text(tr("消费明细", "Spending entries", "Butiran belanja"))
            } footer: {
                Text(tr("只算这位朋友在你账本里分摊的部分，不是对方全部的消费。", "Only this friend's share of what is in your ledger, not everything they spend.", "Hanya bahagian rakan ini dalam lejar anda, bukan semua belanja mereka."))
            }
        }.yuejiListSurface().navigationTitle(name).navigationBarTitleDisplayMode(.inline)
            .yuejiUpdating(loadedQuery != requestedQuery)
            .task(id: requestedQuery) {
                guard loadedQuery != requestedQuery else { return }
                do {
                    let summary = try await model.preparedFriendSpending(friend: friend, month: selectedMonth)
                    let collection = try await model.preparedEntries(month: selectedMonth, friend: friend)
                    guard !Task.isCancelled, query == requestedQuery else { return }
                    breakdown = summary; entries = collection.entries; loadedQuery = requestedQuery
                } catch is CancellationError { return }
                catch { model.error = error.localizedDescription }
            }
    }
}

struct MerchantRulesView: View {
    @Environment(\.locale) private var uiLocale
    @EnvironmentObject var model: LedgerModel
    private struct Rule: Identifiable {
        let id: String
        let name: String
        let category: String
    }
    /// The ledger keeps a shop in small letters; here it is written as it was on the last payment.
    private var rules: [Rule] {
        var names: [String: String] = [:]
        for shop in MerchantSuggestions.known(model.ledger) where names[shop.id] == nil { names[shop.id] = shop.name }
        let found: [Rule] = model.ledger.merchantCategories.map { (entry: (key: String, value: String)) -> Rule in
            Rule(id: entry.key, name: names[entry.key] ?? entry.key, category: entry.value)
        }
        return found.sorted { (a: Rule, b: Rule) -> Bool in a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending }
    }
    private func forget(_ id: String) {
        model.change { [id] in $0.merchantCategories.removeValue(forKey: id) }
    }
    var body: some View {
        let _ = uiLocale.identifier
        let rules: [Rule] = self.rules
        List {
            if rules.isEmpty {
                IslandEmptyState(title: tr("还没有记住的商户", "No remembered shops yet", "Belum ada kedai diingati"),
                                 message: tr("保存账目后，这家店下次会自动用同一个分类。", "Save an entry, and its shop gets the same category next time.", "Simpan rekod, dan kedai itu mendapat kategori yang sama lain kali."),
                                 mood: .sleepy)
                    .listRowBackground(Color.clear)
            }
            if !rules.isEmpty {
                Section {
                    ForEach(rules) { rule in
                        NavigationLink {
                            CategoryListPage(title: rule.name, selection: rule.category, forget: { forget(rule.id) }) { picked in
                                model.change { [id = rule.id, picked] in $0.merchantCategories[id] = picked }
                            }
                        } label: {
                            IslandRowLabel(title: rule.name, symbol: model.ledger.categorySymbol(rule.category), color: model.ledger.categoryTint(rule.category),
                                           value: categoryLabel(rule.category))
                        }
                        .swipeActions {
                            Button(role: .destructive) { forget(rule.id) } label: { Label(tr("不再记住", "Forget", "Lupakan"), systemImage: "trash") }
                        }
                    }
                } footer: {
                    Text(tr("下次在这家店付款，会自动用这个分类。点一下可以更改。", "The next payment there gets this category by itself. Tap a shop to change it.", "Bayaran seterusnya di situ mendapat kategori ini secara automatik. Ketik kedai untuk mengubahnya."))
                }
            }
        }.yuejiListSurface().navigationTitle(tr("记住的商户", "Remembered shops", "Kedai yang diingati")).navigationBarTitleDisplayMode(.inline)
    }
}
struct FriendStatementView: View {
    @Environment(\.locale) private var uiLocale
    @EnvironmentObject var model: LedgerModel
    let key: String
    @State private var month = Date()
    @State private var all = false
    @State private var statement = ""
    @State private var loadedQuery: LedgerTimelineQuery?
    private var query: LedgerTimelineQuery { LedgerTimelineQuery(revision: model.ledgerRevision, month: month, search: String(all), filter: LedgerFilter(), provider: key) }
    var body: some View {
        let _ = uiLocale.identifier
        let requestedQuery = query, selectedMonth = all ? nil : month
        List {
            Section {
                Toggle(tr("全部月份", "All months", "Semua bulan"), isOn: $all)
                if !all { MonthPicker(month: $month, inCard: true) }
            }
            Section { Text(statement).textSelection(.enabled) } header: { Text(tr("要分享的内容", "What you share", "Yang anda kongsi")) }
            Section {
                ShareLink(item: statement) { Label(tr("分享账单", "Share statement", "Kongsi penyata"), systemImage: "square.and.arrow.up") }
                    .buttonStyle(LedgerPrimaryActionStyle()).disabled(loadedQuery != requestedQuery || statement.isEmpty)
                    .pageRow(top: 3, bottom: 3)
            }
        }.yuejiListSurface().navigationTitle(tr("分账账单", "Friend statement", "Penyata rakan")).navigationBarTitleDisplayMode(.inline)
            .yuejiUpdating(loadedQuery != requestedQuery)
            .task(id: requestedQuery) {
                guard loadedQuery != requestedQuery else { return }
                do {
                    let fresh = try await model.preparedStatement(friend: key, month: selectedMonth)
                    guard !Task.isCancelled, query == requestedQuery else { return }
                    statement = fresh; loadedQuery = requestedQuery
                } catch is CancellationError { return }
                catch { model.error = error.localizedDescription }
            }
    }
}
struct RestorePreviewView: View {
    @Environment(\.locale) private var uiLocale
    @EnvironmentObject var model: LedgerModel
    @Environment(\.dismiss) private var dismiss
    let preview: RestorePreview
    var onRestored: () -> Void
    @State private var confirm = false
    @State private var restoring = false
    @State private var error: String?
    var body: some View {
        let _ = uiLocale.identifier
        NavigationStack {
            Form {
                Section(tr("待恢复的备份", "Backup to restore", "Sandaran untuk dipulihkan")) {
                    LabeledContent(tr("备份时间", "Backup created", "Masa sandaran"), value: preview.ledger.backupCreatedAt.map { dateLabel($0, time: true) } ?? tr("旧备份未记录", "Not recorded in this older backup", "Tidak direkod dalam sandaran lama"))
                    LabeledContent(tr("账目数量", "Entries", "Rekod"), value: String(preview.ledger.expenses.count))
                    LabeledContent(tr("固定消费", "Recurring bills", "Bil berulang"), value: String(preview.ledger.recurring.count))
                    LabeledContent(tr("储蓄目标", "Savings goals", "Matlamat simpanan"), value: String(preview.ledger.savingsGoals.count))
                    LabeledContent(tr("分类规则", "Category rules", "Peraturan kategori"), value: String(preview.ledger.merchantCategories.count))
                    LabeledContent(tr("自定义分类", "Custom categories", "Kategori sendiri"), value: String(preview.ledger.customCategories.count))
                    if !preview.ledger.incomes.isEmpty || !preview.ledger.budgetAllocations.isEmpty {
                        LabeledContent(tr("手动收入", "Manual income", "Pendapatan manual"), value: String(preview.ledger.incomes.count))
                        // Allocations are restored with their income, replacing the current ones: never added twice.
                        LabeledContent(tr("加入预算的收入", "Income added to budgets", "Pendapatan dalam bajet"),
                                       value: money(preview.ledger.budgetAllocations.reduce(0) { $0 + $1.cents }))
                    }
                    if let first = preview.ledger.expenses.map(\.date).min(), let last = preview.ledger.expenses.map(\.date).max() {
                        Text(dateLabel(first) + " — " + dateLabel(last))
                    }
                }
                Section {
                    LabeledContent(tr("当前账目数量", "Current entries", "Rekod semasa"), value: String(model.ledger.expenses.count))
                    Text(tr("这会取代现在的账本。现在的数据会另外留着，直到下一次恢复。", "This replaces your ledger. What you have now is kept aside until the next restore.", "Ini menggantikan lejar anda. Data sekarang disimpan berasingan sehingga pemulihan seterusnya."))
                    Button(tr("恢复这份备份", "Restore this backup", "Pulihkan sandaran ini"), role: .destructive) { confirm = true }
                }
            }.yuejiListSurface().navigationTitle(tr("恢复预览", "Restore preview", "Pratonton pemulihan")).navigationBarTitleDisplayMode(.inline).yuejiSheetSurface().disabled(restoring).interactiveDismissDisabled(restoring)
                .moonAtWork(restoring, tr("正在恢复", "Restoring", "Memulihkan"))
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("取消", "Cancel", "Batal"), systemImage: "xmark") { dismiss() }.disabled(restoring) } }
                .confirmationDialog(tr("确认替换当前账本？", "Replace the current ledger?", "Ganti lejar semasa?"), isPresented: $confirm, titleVisibility: .visible) {
                    Button(tr("确认恢复", "Restore", "Pulihkan"), role: .destructive) {
                        guard !restoring else { return }
                        restoring = true
                        let data = preview.data
                        Task {
                            defer { restoring = false }
                            do {
                                try await LedgerRefreshWorker.shared.restore(data: data)
                                await model.refresh()
                                onRestored(); dismiss()
                            } catch { self.error = error.localizedDescription }
                        }
                    }
                }
                .alert(tr("恢复失败", "Restore failed", "Pemulihan gagal"), isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) { Button("OK") {} } message: { Text(error ?? "") }
        }
    }
}

import UserNotifications
import UIKit

/// A switch with a line under its name about when it speaks up.
private struct AlertSwitch: View {
    let title: String
    let note: String
    @Binding var isOn: Bool
    var body: some View {
        Toggle(isOn: $isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(note).font(.footnote).foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityLabel(title).accessibilityHint(note)
    }
}

struct NotificationSettingsView: View {
    @EnvironmentObject private var model: LedgerModel
    @AppStorage("automaticNoticeMode") private var noticeMode = "every"
    @Environment(\.locale) private var uiLocale
    @Environment(\.scenePhase) private var scenePhase
    @State private var daily = UserDefaults.standard.bool(forKey: "dailyReminder")
    @State private var results = UserDefaults.standard.bool(forKey: "automationNotifications")
    @AppStorage("budgetAlerts") private var budgetAlerts = false
    @AppStorage("budgetAlertPercent") private var budgetPercent = 100
    @AppStorage("hideNotificationDetails") private var hideDetails = false
    @AppStorage(UnusualSpendingNotifier.enabledKey) private var unusualAlerts = true
    @AppStorage(MonthlyReviewReminder.enabledKey) private var monthlyReview = true
    @AppStorage(ChargeWatchNotifier.enabledKey) private var chargeWatch = true
    @State private var time = Self.savedReminderTime()
    @State private var busy = false
    @State private var message: String?
    @State private var permission = tr("正在读取…", "Loading…", "Memuatkan…")
    @State private var notificationHint = ""
    var body: some View {
        let _ = uiLocale.identifier
        Form {
            dailySection
            Section {
                Toggle(tr("自动记账后通知我", "Notify me after automatic recording", "Maklum selepas rekod automatik"), isOn: Binding(get: { results }, set: { guard !busy else { return }; results = $0; saveReminders() }))
                if results {
                    Picker(tr("通知频率", "Notification frequency", "Kekerapan notifikasi"), selection: $noticeMode) {
                        ForEach(AutomaticNoticeMode.allCases) { Text($0.title).tag($0.rawValue) }
                    }
                    if noticeMode == "daily" && !daily {
                        DatePicker(tr("摘要时间", "Summary time", "Masa ringkasan"), selection: Binding(get: { time }, set: { time = $0; saveReminders() }), displayedComponents: .hourAndMinute)
                    }
                }
                Toggle(tr("通知里隐藏金额和姓名", "Hide amounts and names in notifications", "Sembunyikan amaun dan nama dalam notifikasi"), isOn: $hideDetails)
                if busy { ProgressView() }
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    if results { Text(tr("待确认和处理失败仍及时提醒。摘要只在有自动入账时安排。", "Reviews and failures still alert immediately. A summary is scheduled only after an automatic entry.", "Semakan dan kegagalan masih dimaklumkan segera. Ringkasan hanya dijadualkan selepas rekod automatik.")) }
                    Text(tr("收款的提示音往上扬，扣款的往下落。", "Money in has a rising tone, money out a falling one.", "Wang masuk bernada menaik, wang keluar bernada menurun."))
                }
            }.disabled(busy)
            Section {
                AlertSwitch(title: tr("达到月度预算时提醒", "Alert when monthly budget is reached", "Maklum apabila bajet bulanan dicapai"),
                            note: tr("按个人消费计算，每月最多提醒一次。", "Counts your personal spending. At most one alert a month.", "Mengira belanja peribadi anda. Paling banyak satu makluman sebulan."),
                            isOn: $budgetAlerts)
                if budgetAlerts {
                    Stepper(value: $budgetPercent, in: 1...200) {
                        LabeledContent(tr("提醒比例", "Alert at", "Ingatkan pada"), value: "\(budgetPercent)%")
                    }
                }
                AlertSwitch(title: tr("消费异常时提醒", "Alert me to unusual spending", "Maklum belanja luar biasa"),
                            note: tr("某类消费明显高于前 3 个月同期时提醒，每天最多一次。", "When a category is well above the same days of the last 3 months. At most one a day.", "Apabila sesuatu kategori jauh melebihi hari yang sama dalam 3 bulan lalu. Paling banyak sekali sehari."),
                            isOn: $unusualAlerts)
                AlertSwitch(title: tr("发现值得检查的扣款时提醒", "Alert me to charges worth checking", "Maklum caj yang perlu disemak"),
                            note: tr("重复扣款、银行手续费与利息，以及比市场汇率高出不少的外币刷卡。", "Double charges, bank fees and interest, and foreign card payments well above the market rate.", "Caj berganda, yuran dan faedah bank, serta bayaran kad asing yang jauh melebihi kadar pasaran."),
                            isOn: $chargeWatch)
                Toggle(tr("每月 1 日送上月回顾", "Monthly review on the 1st", "Ulasan bulanan pada 1hb"), isOn: $monthlyReview)
            } footer: {
                // Nothing to say, no gap.
                if budgetAlerts { Text(tr("例如预算 RM1,000，设为 80% 时，个人消费达到 RM800 就提醒。", "For a RM1,000 budget, 80% alerts at RM800 of personal spending.", "Bagi bajet RM1,000, 80% mengingatkan pada belanja peribadi RM800.")) }
            }
            Section {
                LabeledContent(tr("通知状态", "Notifications", "Notifikasi"), value: permission)
                if !notificationHint.isEmpty { Text(notificationHint).font(.footnote).foregroundStyle(.secondary) }
                ActionRow(title: tr("前往 iPhone 设置", "Open iPhone Settings", "Buka Tetapan iPhone"), symbol: "gearshape.fill", color: IslandPalette.pebble) {
                    if let url = URL(string: UIApplication.openNotificationSettingsURLString) { UIApplication.shared.open(url) }
                }
            } footer: {
                Text(tr("专注模式和通知摘要可能让提醒稍后出现。", "Focus and Scheduled Summary may delay reminders.", "Focus dan Ringkasan Berjadual mungkin melambatkan peringatan."))
            }

        }.yuejiListSurface().navigationTitle(tr("通知与提醒", "Notifications", "Notifikasi")).navigationBarTitleDisplayMode(.inline)
            .task {
                await refreshPermission()
            }
            .onChange(of: budgetAlerts) { _, enabled in
                if enabled { Task { await enableBudgetAlerts() } }
            }
            .onChange(of: budgetPercent) { _, _ in
                Task { await BudgetAlertService.shared.check() }
            }
            .onChange(of: unusualAlerts) { _, enabled in
                if enabled { Task { await UnusualSpendingNotifier.shared.check() } }
            }
            .onChange(of: monthlyReview) { _, _ in Task { await MonthlyReviewReminder.sync() } }
            .onChange(of: chargeWatch) { _, enabled in
                if enabled { Task { await ChargeWatchNotifier.shared.check() } }
            }
            .onChange(of: scenePhase) { _, phase in if phase == .active { Task { await refreshPermission() } } }
            .onChange(of: noticeMode) { _, _ in
                UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["yueji.automatic.summary"])
            }
            .alert(tr("通知设置", "Notification settings", "Tetapan notifikasi"), isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) { Button("OK") {} } message: { Text(message ?? "") }
    }
    /// The moon's reminder, and how the next one will look.
    private var dailySection: some View {
        Section {
            Toggle(tr("每日记账提醒", "Daily spending reminder", "Peringatan belanja harian"), isOn: Binding(get: { daily }, set: { guard !busy else { return }; daily = $0; saveReminders() }))
            if daily {
                DatePicker(tr("每天提醒时间", "Daily reminder time", "Masa peringatan harian"), selection: Binding(get: { time }, set: { guard !busy else { return }; time = $0; saveReminders() }), displayedComponents: .hourAndMinute)
                if let next = nextReminder { ReminderPreview(item: next).listRowSeparator(.hidden, edges: .top) }
            }
        } footer: {
            Text(tr("只在当天还没有记录时提醒。连续两周没打开月记，就先停下来。", "Only on days with nothing written down yet. It pauses if you don't open YueJi for two weeks.", "Hanya pada hari yang belum ada catatan. Ia berhenti seketika jika YueJi tidak dibuka selama dua minggu."))
        }.disabled(busy)
    }
    private var nextReminder: MoonReminder.Planned? {
        let clock = Calendar.app.dateComponents([.hour, .minute], from: time)
        return MoonReminder.plan(model.writtenDays, minutes: (clock.hour ?? 21) * 60 + (clock.minute ?? 0)).first
    }
    private static func savedReminderTime() -> Date {
        let defaults = UserDefaults.standard
        let minutes = defaults.object(forKey: "reminderMinutes") == nil ? 21 * 60 : defaults.integer(forKey: "reminderMinutes")
        return Calendar.app.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: Date()) ?? Date()
    }
    private func saveReminders() {
        guard !busy else { return }
        busy = true
        let requestedDaily = daily, requestedResults = results
        let components = Calendar.app.dateComponents([.hour, .minute], from: time)
        let requestedBudget = budgetAlerts, days = model.writtenDays
        // An unstructured task finishes saving even if the user leaves this screen.
        Task { @MainActor in
            do {
                try await LedgerNotifications.configure(daily: requestedDaily, results: requestedResults,
                    hour: components.hour ?? 21, minute: components.minute ?? 0, budgetAlerts: requestedBudget, days: days)
                await BudgetAlertService.shared.check()
            } catch {
                daily = UserDefaults.standard.bool(forKey: "dailyReminder")
                results = UserDefaults.standard.bool(forKey: "automationNotifications")
                time = Self.savedReminderTime()
                message = error.localizedDescription
            }
            await refreshPermission()
            busy = false
        }
    }
    private func enableBudgetAlerts() async {
        do {
            let allowed = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
            if !allowed {
                message = tr("偏好已保存，但系统通知未获允许。请在 iPhone 设置开启月记通知。", "Preference saved, but system notifications are blocked. Enable YueJi notifications in iPhone Settings.", "Pilihan disimpan tetapi notifikasi sistem disekat. Aktifkan notifikasi YueJi dalam Tetapan iPhone.")
            }
            await refreshPermission()
            await BudgetAlertService.shared.check()
        } catch { message = error.localizedDescription }
    }
    private func refreshPermission() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        let status = settings.authorizationStatus
        switch status {
        case .authorized: permission = tr("已开启", "On", "Dihidupkan")
        case .provisional: permission = tr("静默接收", "Delivered quietly", "Dihantar senyap")
        case .denied: permission = tr("未开启", "Off", "Dimatikan")
        default: permission = tr("等待允许", "Awaiting permission", "Menunggu kebenaran")
        }
        if status == .denied {
            notificationHint = tr("请在 iPhone 设置中允许月记发送通知。", "Allow YueJi notifications in iPhone Settings.", "Benarkan notifikasi YueJi dalam Tetapan iPhone.")
        } else if status == .authorized || status == .provisional {
            if settings.alertSetting != .enabled || status == .provisional {
                notificationHint = tr("想看到弹出的提醒，请在 iPhone 设置中开启通知横幅。", "Turn on banners in iPhone Settings to see pop-up reminders.", "Aktifkan sepanduk dalam Tetapan iPhone untuk melihat peringatan.")
            } else if settings.soundSetting != .enabled {
                notificationHint = tr("通知声音已关闭，可在 iPhone 设置中开启。", "Notification sounds are off. Enable them in iPhone Settings.", "Bunyi notifikasi dimatikan. Aktifkan dalam Tetapan iPhone.")
            } else { notificationHint = "" }
        } else { notificationHint = "" }
    }
}

struct CategoryBadge: View {
    @Environment(\.locale) private var uiLocale
    @EnvironmentObject var model: LedgerModel
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    let name: String
    var body: some View {
        let _ = uiLocale.identifier
        Label { Text(categoryLabel(name)) } icon: {
            IslandIconTile(symbol: model.ledger.categorySymbol(name), color: model.ledger.categoryTint(name), size: 34)
                .accessibilityHidden(true)
        }
    }
}
extension Ledger {
    func categorySymbol(_ name: String) -> String {
        if let custom = customCategories.first(where: { $0.name == name }) { return custom.icon }
        switch name {
        case "餐饮": return "fork.knife"
        case "交通": return "car.fill"
        case "购物": return "bag.fill"
        case "账单": return "doc.text.fill"
        case "娱乐": return "gamecontroller.fill"
        default: return "tag.fill"
        }
    }
    func categoryTint(_ name: String) -> Color {
        if let custom = customCategories.first(where: { $0.name == name }) { return categoryColor(custom.color) }
        // The app's muted palette, so categories sit quietly on white cards.
        switch name {
        case "餐饮": return IslandPalette.pumpkin
        case "交通": return IslandPalette.sky
        case "购物": return IslandPalette.lavender
        case "账单": return IslandPalette.lagoon
        case "娱乐": return IslandPalette.berry
        // Grey for "Others": red means over budget, and it could hardly be told from Entertainment's pink.
        default: return IslandPalette.pebble
        }
    }
}
/// Custom category colours keep their stored names; only the shades follow the app palette.
func categoryColor(_ name: String) -> Color {
    switch name {
    case "blue": return IslandPalette.sky
    case "purple": return IslandPalette.lavender
    case "pink": return IslandPalette.berry
    case "orange": return IslandPalette.pumpkin
    case "green": return IslandPalette.mint
    default: return IslandPalette.lagoon
    }
}
func categoryColorLabel(_ name: String) -> String {
    switch name {
    case "blue": return tr("蓝色", "Blue", "Biru")
    case "purple": return tr("紫色", "Purple", "Ungu")
    case "pink": return tr("粉色", "Pink", "Merah jambu")
    case "orange": return tr("橙色", "Orange", "Jingga")
    case "green": return tr("绿色", "Green", "Hijau")
    default: return tr("青色", "Teal", "Biru kehijauan")
    }
}
struct CategoriesView: View {
    @Environment(\.locale) private var uiLocale
    @EnvironmentObject var model: LedgerModel
    @State private var editing: CustomCategory?
    var body: some View {
        let _ = uiLocale.identifier
        List {
            if !model.ledger.customCategories.isEmpty {
                Section {
                    ForEach(model.ledger.customCategories) { item in
                        Button { editing = item } label: {
                            HStack(spacing: 8) { row(item.name); RowChevron() }.rowInk()
                        }
                        .swipeActions { Button(role: .destructive) { model.change { [item] in try $0.deleteCategory(item.id) } } label: { Label(tr("删除", "Delete", "Padam"), systemImage: "trash") } }
                    }
                } header: {
                    Text(tr("自定义分类", "Custom categories", "Kategori sendiri"))
                } footer: {
                    Text(tr("改名会同步更新已有账目。还在使用的分类不能删除。", "Renaming one updates the entries that use it. A category in use can't be deleted.", "Menamakan semula akan mengemas kini rekod yang menggunakannya. Kategori yang digunakan tidak boleh dipadam."))
                }
            }
            Section(tr("内置分类", "Built-in categories", "Kategori terbina")) {
                ForEach(categories, id: \.self) { row($0) }
            }
            Section {
                NavigationLink { MerchantRulesView() } label: {
                    let known: Int = model.ledger.merchantCategories.count
                    IslandRowLabel(title: tr("记住的商户", "Remembered shops", "Kedai yang diingati"), symbol: "storefront.fill", color: IslandPalette.pumpkin,
                                   value: known == 0 ? nil : String(known))
                }
            }
        }.yuejiListSurface().navigationTitle(tr("消费分类", "Spending categories", "Kategori belanja")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { editing = CustomCategory(name: "") } label: { ToolbarSymbol(name: "plus") }
                        .accessibilityLabel(tr("新增分类", "Add category", "Tambah kategori"))
                        .accessibilityIdentifier("categories.add")
                }
            }
            .sheet(item: $editing) { CategoryEditor(initial: $0).ledgerFeedback(modal: true) }
    }
    private func row(_ name: String) -> some View {
        IslandRowLabel(title: categoryLabel(name), symbol: model.ledger.categorySymbol(name), color: model.ledger.categoryTint(name))
    }
}
struct CategoryEditor: View {
    @Environment(\.locale) private var uiLocale
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @EnvironmentObject var model: LedgerModel
    @Environment(\.dismiss) private var dismiss
    let initial: CustomCategory
    @State private var name = ""
    @State private var icon = "tag.fill"
    @State private var color = "teal"
    @State private var initialized = false
    @State private var saving = false
    @State private var error: String?
    var body: some View {
        let _ = uiLocale.identifier
        NavigationStack {
            Form {
                Section {
                    VStack(spacing: 14) {
                        IslandIconTile(symbol: icon, color: categoryColor(color), size: 64)
                            .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                            .animation(reduceMotion ? nil : YueJiMotion.pop, value: icon + color)
                            .accessibilityHidden(true)
                        TextField(tr("分类名称", "Category name", "Nama kategori"), text: $name)
                            .font(.title3.weight(.semibold)).multilineTextAlignment(.center).submitLabel(.done)
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 10)
                }
                Section {
                    colours
                } header: {
                    Text(tr("颜色", "Color", "Warna"))
                }
                Section {
                    signs
                } header: {
                    Text(tr("图标", "Icon", "Ikon"))
                }
                if model.ledger.customCategories.contains(where: { $0.id == initial.id }) {
                    let used: Bool = model.ledger.isCategoryUsed(initial.name)
                    Section {
                        Button(tr("删除分类", "Delete category", "Padam kategori"), role: .destructive) {
                            model.change { [id = initial.id] in try $0.deleteCategory(id) }
                            dismiss()
                        }
                        .disabled(used)
                        .accessibilityIdentifier("category.delete")
                    } footer: {
                        if used {
                            Text(tr("还有账目、固定消费或记住的商户在用它，所以不能删除。", "Entries, schedules or remembered shops still use it, so it can't be deleted.", "Rekod, jadual atau kedai yang diingati masih menggunakannya, jadi ia tidak boleh dipadam."))
                        }
                    }
                }
            }.yuejiListSurface().navigationTitle(tr("自定义分类", "Custom category", "Kategori sendiri")).navigationBarTitleDisplayMode(.inline).yuejiSheetSurface().disabled(saving).interactiveDismissDisabled(saving)
                .onAppear { if !initialized { initialized = true; name = initial.name; icon = initial.icon; color = initial.color } }
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button(tr("取消", "Cancel", "Batal"), systemImage: "xmark") { dismiss() }.disabled(saving) }
                    ToolbarItem(placement: .confirmationAction) { Button {
                        guard !saving else { return }
                        var item = initial; item.name = name; item.icon = icon; item.color = color
                        let saved = item
                        saving = true
                        Task {
                            defer { saving = false }
                            do { try await model.mutate { try $0.saveCategory(saved) }; model.showSaved(); dismiss() }
                            catch { self.error = error.localizedDescription }
                        }
                    } label: { SaveActionLabel(saving: saving) }.yuejiPrimaryButton().disabled(saving || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) }
                }
                .alert(tr("无法保存", "Unable to save", "Tidak dapat menyimpan"), isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) { Button("OK") {} } message: { Text(error ?? "") }
        }
    }
    private var colours: some View {
        HStack(spacing: 0) {
            ForEach(CustomCategory.colors, id: \.self) { value in
                let chosen: Bool = value == color
                Button { color = value } label: {
                    Circle().fill(categoryColor(value).gradient).frame(width: 30, height: 30)
                        .padding(5)
                        .overlay { Circle().strokeBorder(categoryColor(value), lineWidth: 2.5).opacity(chosen ? 1 : 0) }
                        .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
                }
                .accessibilityLabel(categoryColorLabel(value)).accessibilityAddTraits(chosen ? .isSelected : [])
            }
        }
        .buttonStyle(TilePressStyle())
        .animation(reduceMotion ? nil : YueJiMotion.press, value: color)
        .yuejiHaptic(.selection, trigger: color)
        .padding(.vertical, 4)
    }
    private var signs: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 5), spacing: 14) {
            ForEach(CustomCategory.icons, id: \.self) { symbol in
                let chosen: Bool = symbol == icon
                Button { icon = symbol } label: {
                    IslandIconTile(symbol: symbol, color: categoryColor(color), size: 46)
                        .overlay {
                            IslandIconTile(symbol: symbol, color: categoryColor(color), size: 46, filled: true)
                                .scaleEffect(chosen ? 1 : 0.5).opacity(chosen ? 1 : 0)
                        }
                        .frame(maxWidth: .infinity).contentShape(Rectangle())
                }
                .accessibilityLabel(categoryIconLabel(symbol)).accessibilityAddTraits(chosen ? .isSelected : [])
            }
        }
        .buttonStyle(TilePressStyle())
        .animation(reduceMotion ? nil : YueJiMotion.press, value: icon)
        .yuejiHaptic(.selection, trigger: icon)
        .padding(.vertical, 8)
    }
}
/// What a category's sign shows, for VoiceOver.
private func categoryIconLabel(_ symbol: String) -> String {
    switch symbol {
    case "book.fill": return tr("书本", "Book", "Buku")
    case "airplane": return tr("飞机", "Aeroplane", "Kapal terbang")
    case "cross.case.fill": return tr("药箱", "Medicine", "Ubat")
    case "pawprint.fill": return tr("爪印", "Paw print", "Tapak haiwan")
    case "house.fill": return tr("房子", "House", "Rumah")
    case "gift.fill": return tr("礼物", "Gift", "Hadiah")
    case "sportscourt.fill": return tr("运动场", "Sports", "Sukan")
    case "car.fill": return tr("汽车", "Car", "Kereta")
    case "heart.fill": return tr("爱心", "Heart", "Hati")
    default: return tr("标签", "Tag", "Tag")
    }
}
/// A category in two months next to each other.
struct CategoryChange: Identifiable, Equatable {
    let id: String
    let current: Int
    let previous: Int
    var difference: Int { current - previous }
    /// The ones that changed most come first: they are what the page is opened for.
    static func list(_ current: [String: Int], _ previous: [String: Int]) -> [CategoryChange] {
        Set(current.keys).union(previous.keys)
            .map { CategoryChange(id: $0, current: current[$0] ?? 0, previous: previous[$0] ?? 0) }
            .filter { $0.current > 0 || $0.previous > 0 }
            .sorted { abs($0.difference) == abs($1.difference) ? $0.id < $1.id : abs($0.difference) > abs($1.difference) }
    }
    /// "+RM 330.60 · +356%"
    static func words(_ current: Int, _ previous: Int) -> String {
        let difference: Int = current - previous
        if difference == 0 { return tr("没有变化", "No change", "Tiada perubahan") }
        let sign: String = difference > 0 ? "+" : "−"
        guard previous > 0 else { return (sign + money(abs(difference))).unbrokenAmounts }
        let percent: Int = Int((Double(abs(difference)) / Double(previous) * 100).rounded())
        return (sign + money(abs(difference)) + " · " + sign + "\(percent)%").unbrokenAmounts
    }
}
struct SpendingComparisonView: View {
    @Environment(\.locale) private var uiLocale
    @EnvironmentObject var model: LedgerModel
    @State var month: Date
    @State private var currentSummary = OverviewSnapshot()
    @State private var priorSummary = OverviewSnapshot()
    @State private var loadedQuery: LedgerTimelineQuery?
    private var previous: Date { shiftedMonth(month, by: -1) }
    /// Short, so that the month before and the change stay on one line.
    private var previousName: String { MonthNames.short(previous) }
    /// Both months as bars on one scale, and below them what the month before was and how far apart they are.
    private func pair(_ current: Int, _ prior: Int, tint: Color) -> some View {
        let largest: Double = Double(max(1, current, prior))
        // Spending less than the month before is good news; more is a gentle caution.
        let ink: Color = current < prior ? IslandPalette.mint : (current > prior && prior > 0 ? IslandPalette.pumpkin : Color.secondary)
        return VStack(alignment: .leading, spacing: 5) {
            ThinMeter(value: Double(current) / largest, tint: tint)
            ThinMeter(value: Double(prior) / largest, tint: IslandPalette.pebble)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 0) { before(prior); Spacer(minLength: 10); difference(current, prior, ink) }
                VStack(alignment: .leading, spacing: 2) { before(prior); difference(current, prior, ink) }
            }
            .font(.footnote).monospacedDigit()
        }
        .padding(.vertical, 2)
    }
    private func before(_ cents: Int) -> some View {
        Text((previousName + " " + money(cents)).unbrokenAmounts).foregroundStyle(.secondary)
    }
    private func difference(_ current: Int, _ prior: Int, _ ink: Color) -> some View {
        Text(CategoryChange.words(current, prior)).fontWeight(.medium).foregroundStyle(ink)
    }
    private func row(_ change: CategoryChange) -> some View {
        let tint: Color = model.ledger.categoryTint(change.id)
        return RecordRow(symbol: model.ledger.categorySymbol(change.id), color: tint, title: categoryLabel(change.id)) {
            AnimatedMoney(cents: change.current)
        } details: {
            pair(change.current, change.previous, tint: tint)
        }
        .accessibilityElement(children: .combine)
    }
    var body: some View {
        let _ = uiLocale.identifier
        let requestedMonth = month, query = model.overviewQuery(month: month)
        let changes: [CategoryChange] = CategoryChange.list(currentSummary.categoryTotals, priorSummary.categoryTotals)
        List {
            Section {
                MonthPicker(month: $month).pageRow()
                PageHeadline(title: tr("个人净消费", "Personal net spending", "Belanja bersih peribadi"), cents: currentSummary.personal) {
                    pair(currentSummary.personal, priorSummary.personal, tint: IslandPalette.lagoon).padding(.top, 6)
                }
                .pageRow(top: 8, bottom: 12)
            }.listSectionSpacing(8)
            if changes.isEmpty, loadedQuery != nil {
                IslandEmptyState(title: tr("这两个月没有消费记录", "No spending in either month", "Tiada belanja dalam kedua-dua bulan"), mood: .sleepy)
                    .listRowBackground(Color.clear)
            } else if !changes.isEmpty {
                Section {
                    ForEach(changes) { change in
                        // Only a month with something in it has a page to open.
                        if change.current > 0 {
                            NavigationLink { CategoryPaymentsView(category: change.id, month: month) } label: { row(change) }
                        } else { row(change) }
                    }
                } header: {
                    Text(tr("变化最大的在前", "Biggest changes first", "Perubahan terbesar dahulu"))
                } footer: {
                    if Calendar.app.isDate(month, equalTo: Date(), toGranularity: .month) {
                        Text(tr("这个月还没过完，只算到目前为止。", "This month is still running, so it counts so far only.", "Bulan ini masih berjalan, jadi dikira setakat ini sahaja."))
                    }
                }
            }
        }.yuejiListSurface().navigationTitle(tr("月度对比", "Monthly comparison", "Perbandingan bulanan")).navigationBarTitleDisplayMode(.inline)
            .yuejiUpdating(loadedQuery != query)
            .task(id: query) {
                guard loadedQuery != query else { return }
                do {
                    let previousMonth = shiftedMonth(requestedMonth, by: -1)
                    let current = try await model.preparedOverview(month: requestedMonth, query: query)
                    let prior = try await model.preparedOverview(month: previousMonth, query: model.overviewQuery(month: previousMonth))
                    guard !Task.isCancelled, model.overviewQuery(month: month) == query else { return }
                    currentSummary = current; priorSummary = prior; loadedQuery = query
                } catch is CancellationError { return }
                catch { model.error = error.localizedDescription }
            }
    }
}
struct AnimatedMoney: View {
    @Environment(\.locale) private var uiLocale
    let cents: Int
    var body: some View {
        let _ = uiLocale.identifier
        Text(money(cents)).ledgerAmountMotion(cents)
    }
}
struct LedgerFilterEditor: View {
    @Environment(\.locale) private var uiLocale
    @EnvironmentObject var model: LedgerModel
    @Environment(\.dismiss) private var dismiss
    @State var value: LedgerFilter
    let apply: (LedgerFilter) -> Void
    @State private var error: String?
    var body: some View {
        let _ = uiLocale.identifier
        NavigationStack {
            Form {
                Section {
                    Picker(tr("分类", "Category", "Kategori"), selection: $value.category) {
                        Text(tr("全部", "All", "Semua")).tag("")
                        ForEach(model.ledger.categoryNames, id: \.self) { model.ledger.categoryChoice($0).tag($0) }
                    }
                    Picker(tr("来源", "Source", "Sumber"), selection: $value.source) {
                        Text(tr("全部", "All", "Semua")).tag("")
                        ForEach(model.ledger.availableSources, id: \.self) { Text(sourceLabel($0)).tag($0) }
                    }
                }
                Section {
                    NamedField(name: tr("最低金额", "Minimum", "Minimum"), unit: "RM") {
                        TextField("0.00", text: $value.minimum).keyboardType(.decimalPad).monospacedDigit()
                    }
                    NamedField(name: tr("最高金额", "Maximum", "Maksimum"), unit: "RM") {
                        TextField(tr("不限", "Any", "Mana-mana"), text: $value.maximum).keyboardType(.decimalPad).monospacedDigit()
                    }
                } footer: {
                    Text(tr("按付款总额筛选这个月的账目：包含朋友的部分，退款前的金额。", "The month's entries by what was paid in full: with friends' shares, before refunds.", "Rekod bulan ini mengikut jumlah penuh: termasuk bahagian rakan, sebelum bayaran balik."))
                }
                if value.active {
                    Section {
                        ActionRow(title: tr("清除筛选", "Clear filters", "Kosongkan penapis"), symbol: "arrow.counterclockwise", color: IslandPalette.pebble) { value = LedgerFilter(); apply(value); dismiss() }
                    }
                }
            }.yuejiListSurface().numberPadBar().navigationTitle(tr("筛选账目", "Filter entries", "Tapis rekod")).navigationBarTitleDisplayMode(.inline).yuejiSheetSurface()
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button(tr("取消", "Cancel", "Batal"), systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(tr("应用", "Apply", "Guna"), systemImage: "checkmark") { do { try value.validate(); apply(value); dismiss() } catch { self.error = error.localizedDescription } }.yuejiPrimaryButton() }
                }
                .alert(tr("筛选条件无效", "Invalid filter", "Penapis tidak sah"), isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) { Button("OK") {} } message: { Text(error ?? "") }
        }
    }
}

struct RefundAllocationFields: View {
    @Environment(\.locale) private var uiLocale
    let expense: Expense
    @Binding var values: [String: String]
    private func binding(_ key: String) -> Binding<String> {
        Binding(get: { values[key] ?? "" }, set: { values[key] = $0 })
    }
    var body: some View {
        let _ = uiLocale.identifier
        VStack(alignment: .leading, spacing: 12) {
            Text(tr("填写每人的退款 · MYR（留空为零）", "Refund per person · MYR (blank is zero)", "Pulangan setiap orang · MYR (kosong ialah sifar)")).font(.caption)
            LabeledContent(tr("我的退款", "My refund", "Pulangan saya")) {
                TextField(money(expense.personal), text: binding("owner")).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
            }
            Text(tr("我的可退上限：", "My remaining limit: ", "Had baki saya: ") + money(expense.personal)).font(.caption).foregroundStyle(.secondary)
            ForEach(expense.shares) { share in
                LabeledContent(share.name) {
                    TextField(tr("退款金额", "Refund amount", "Amaun pulangan"), text: binding(share.id)).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                }
                Text(tr("可退上限：", "Remaining limit: ", "Had baki: ") + money(share.cents - share.refunded)).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

struct CSVExportView: View {
    @Environment(\.locale) private var uiLocale
    @EnvironmentObject var model: LedgerModel
    @State private var month = Date()
    @State private var all = false
    @State private var splits = false
    @State private var exporting = false
    @State private var preparing = false
    @State private var document: CSVDocument?
    var body: some View {
        let _ = uiLocale.identifier
        Form {
            Section {
                Toggle(tr("全部月份", "All months", "Semua bulan"), isOn: $all)
                if !all { MonthPicker(month: $month, inCard: true) }
                Picker(tr("导出内容", "Export content", "Kandungan eksport"), selection: $splits) {
                    Text(tr("消费明细", "Expense details", "Butiran belanja")).tag(false)
                    Text(tr("分账与往来明细", "Friend split details", "Butiran bahagian rakan")).tag(true)
                }
            } footer: {
                Text(tr("含原币金额和汇率，以及每位朋友的份额、还款和尚欠金额（马币，以导出时为准）。", "Includes the original currency and rate, and each friend's share, repayments and balance in ringgit as of today.", "Termasuk mata wang asal dan kadar, serta bahagian, bayaran dan baki setiap rakan dalam ringgit setakat hari ini."))
            }
            Section {
                Button {
                    guard !preparing else { return }
                    let selectedMonth = all ? nil : month, selectedSplits = splits
                    preparing = true
                    Task {
                        defer { preparing = false }
                        do { document = CSVDocument(data: try await model.preparedCSV(month: selectedMonth, splits: selectedSplits)); exporting = true }
                        catch is CancellationError { return }
                        catch { model.error = error.localizedDescription }
                    }
                } label: { IslandRowLabel(title: tr("导出 CSV 文件", "Export CSV file", "Eksport fail CSV"), symbol: "square.and.arrow.up", color: IslandPalette.sky) }
            } footer: {
                Text(tr("可用 Excel 打开。CSV 用于查看和整理，不是可恢复的完整备份；完整备份请使用 JSON 导出。", "Opens in Excel. CSV is for review, not full backup restoration; use JSON for backups.", "Boleh dibuka dalam Excel. CSV untuk semakan, bukan pemulihan penuh; gunakan JSON untuk sandaran."))
            }
        }.yuejiListSurface().disabled(preparing).moonAtWork(preparing, tr("正在准备导出", "Preparing export", "Menyediakan eksport")).navigationTitle(tr("导出 Excel / CSV", "Export Excel / CSV", "Eksport Excel / CSV")).navigationBarTitleDisplayMode(.inline)
            .fileExporter(isPresented: $exporting, document: document, contentType: .commaSeparatedText, defaultFilename: "YueJi-\(splits ? "splits" : "expenses")-\(all ? "all" : monthKey(month))") { result in
                if case .failure(let error) = result { model.error = error.localizedDescription }
            }
    }
}

struct LedgerReviewQueue: View {
    // All entry points share the same queue and actions.
    var body: some View { TNGInboxView() }
}

struct LedgerCategoryBatch: View {
    @EnvironmentObject var model: LedgerModel
    @Environment(\.dismiss) private var dismiss
    let entries: [Expense]
    @State private var selected = Set<String>()
    @State private var category = ""
    @State private var remember = true
    @State private var initialized = false
    @State private var uses: [String: Int] = [:]
    @State private var choosingCategory = false
    private var eligible: [Expense] { entries.filter { model.ledger.canQuickCategorise($0) } }
    private func row(_ entry: Expense) -> some View {
        let on: Bool = selected.contains(entry.id)
        return Button { if on { selected.remove(entry.id) } else { selected.insert(entry.id) } } label: {
            HStack(spacing: 12) {
                ChoiceTick(on: on)
                ExpenseRow(entry: entry)
            }
            .contentShape(Rectangle())
        }
        .rowInk()
        .faintWhenDisabled()
        .disabled(!model.ledger.canQuickCategorise(entry))
        .accessibilityAddTraits(on ? .isSelected : [])
    }
    var body: some View {
        NavigationStack {
            List {
                Section {
                    CategoryTileGrid(names: CategoryTiles.shown(model.ledger.categoryNames, uses: uses, selected: category), selection: category,
                                     pick: { category = $0 }, showAll: { choosingCategory = true })
                        .padding(.vertical, 8)
                    Toggle(tr("以后此商户使用这个分类", "Use this category for this merchant next time", "Guna kategori ini untuk peniaga ini lain kali"), isOn: $remember)
                } header: {
                    Text(tr("改为分类", "New category", "Kategori baharu"))
                }
                Section {
                    ForEach(entries) { entry in row(entry) }
                } header: {
                    let all: Set<String> = Set(eligible.map(\.id))
                    let full: Bool = !all.isEmpty && all.isSubset(of: selected)
                    HStack {
                        Text(tr("\(entries.count) 笔账目", LocalizedPhrase("\(entries.count) entries"), "\(entries.count) rekod"))
                        Spacer(minLength: 12)
                        if !all.isEmpty {
                            Button(full ? tr("全不选", "Select none", "Nyahpilih semua") : tr("全选", "Select all", "Pilih semua")) { selected = full ? [] : all }
                                .buttonStyle(RowWordStyle()).font(.subheadline)
                        }
                    }.textCase(nil)
                } footer: {
                    Text(tr("有物品分类、退款或已结算的账目，请打开完整编辑页处理。", "Use the full editor for entries with item categories, refunds or settlements.", "Gunakan editor penuh untuk rekod dengan kategori item, pulangan atau penyelesaian."))
                }
            }
            .navigationDestination(isPresented: $choosingCategory) { CategoryListPage(selection: category) { category = $0 } }
            .yuejiListSurface().navigationTitle(tr("修改分类", "Change category", "Ubah kategori"))
                .disabled(model.isWorking("batch-category"))
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button(tr("取消", "Cancel", "Batal"), systemImage: "xmark") { dismiss() }.disabled(model.isWorking("batch-category")) }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(tr("保存", "Save", "Simpan") + " (\(selected.count))") {
                            let expected = entries.filter { selected.contains($0.id) }, value = category, learn = remember
                            model.perform(key: "batch-category", action: { try $0.categorise(expected, as: value, remember: learn) }, completion: { _ in model.showSaved(); dismiss() })
                        }.disabled(selected.isEmpty || category.isEmpty || model.isWorking("batch-category"))
                    }
                }
                .onAppear {
                    guard !initialized else { return }
                    initialized = true
                    uses = CategoryTiles.uses(model.ledger.expenses)
                    if eligible.count == 1 { selected = Set(eligible.map(\.id)) }
                }
                .interactiveDismissDisabled(model.isWorking("batch-category"))
        }.yuejiSheetSurface()
    }
}

struct LedgerMonthStory: View {
    @EnvironmentObject var model: LedgerModel
    let month: Date
    @State private var summary = OverviewSnapshot()
    @State private var previous = OverviewSnapshot()
    @State private var ready = false
    private var categories: [String] { summary.categoryTotals.keys.sorted { (summary.categoryTotals[$0] ?? 0) > (summary.categoryTotals[$1] ?? 0) } }
    var body: some View {
        List {
            if !ready { ReadingRow(label: tr("正在读取", "Loading", "Memuatkan"), size: 56, patient: true).listRowBackground(Color.clear) }
            else {
                Section(tr("本月已记录消费", "Recorded spending this month", "Belanja direkod bulan ini")) {
                    Text(money(summary.personal)).font(.largeTitle.bold())
                    let difference = summary.personal - previous.personal
                    Text((difference >= 0 ? tr("比上月多花了 ", "More than last month: ", "Lebih daripada bulan lalu: ") : tr("比上月少花了 ", "Less than last month: ", "Kurang daripada bulan lalu: ")) + money(abs(difference)))
                    Text(tr("按已记录账目比较；本月未结束时不代表最终结果。", "Compares recorded entries; an unfinished month is not a final result.", "Membandingkan rekod; bulan belum tamat bukan hasil akhir.")).font(.caption).foregroundStyle(.secondary)
                    NavigationLink { LedgerStoryEntries(entries: summary.entries) } label: { Label(tr("查看这些账目", "View these entries", "Lihat rekod ini"), systemImage: "list.bullet") }
                }
                Section(tr("钱花在哪里", "Where the money went", "Ke mana wang dibelanjakan")) {
                    ForEach(categories, id: \.self) { category in
                        NavigationLink {
                            LedgerStoryEntries(entries: summary.entries.filter { $0.personalAmount(category: category) != 0 })
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                LabeledContent(categoryLabel(category), value: money(summary.categoryTotals[category] ?? 0))
                                let delta = (summary.categoryTotals[category] ?? 0) - (previous.categoryTotals[category] ?? 0)
                                Text((delta >= 0 ? tr("比上月增加 ", "Increase from last month: ", "Peningkatan daripada bulan lalu: ") : tr("比上月减少 ", "Decrease from last month: ", "Penurunan daripada bulan lalu: ")) + money(abs(delta))).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                Section(tr("固定支出", "Recurring spending", "Belanja berulang")) {
                    let fixed = summary.entries.filter { $0.recurringKey != nil || $0.renewalOf != nil }
                    NavigationLink { LedgerStoryEntries(entries: fixed) } label: {
                        LabeledContent(tr("已关联固定项目的消费", "Spending linked to recurring items", "Belanja dipautkan kepada item berulang"), value: money(fixed.reduce(0) { $0 + $1.personalSpending }))
                    }
                }
                Section(tr("剩余预算", "Remaining budget", "Baki bajet")) {
                    let budget = model.ledger.monthlyBudget(monthKey(month))
                    let remaining = budget.total - summary.entries.filter { $0.countsTowardDailyBudget }.reduce(0) { $0 + $1.personalSpending }
                    if model.ledger.budgets[monthKey(month)] != nil || budget.income > 0 {
                        LabeledContent(tr("日常预算余额", "Daily budget balance", "Baki bajet harian"), value: money(remaining))
                        if monthKey(month) == monthKey(Date()), let range = Calendar.app.range(of: .day, in: .month, for: Date()) {
                            let days = max(1, range.count - Calendar.app.component(.day, from: Date()) + 1)
                            Text(remaining >= 0 ? tr("从今天起平均每天约 ", "Average per day from today: ", "Purata sehari mulai hari ini: ") + money(remaining / days) : tr("已超出预算，先核对本月消费。", "Over budget. Review this month's spending first.", "Melebihi bajet. Semak belanja bulan ini dahulu."))
                        }
                        NavigationLink { LedgerStoryEntries(entries: summary.entries.filter { $0.countsTowardDailyBudget }) } label: { Text(tr("查看预算内支出", "View budget spending", "Lihat belanja dalam bajet")) }
                    } else { Text(tr("尚未设置这个月的预算", "No budget set for this month", "Tiada bajet ditetapkan bulan ini")) }
                }
            }
        }.yuejiListSurface().navigationTitle(tr("月度总结", "Monthly summary", "Ringkasan bulanan"))
            .task(id: model.overviewQuery(month: month)) {
                ready = false
                do {
                    let current = try await model.preparedOverview(month: month, query: model.overviewQuery(month: month))
                    let priorMonth = shiftedMonth(month, by: -1)
                    let prior = try await model.preparedOverview(month: priorMonth, query: model.overviewQuery(month: priorMonth))
                    guard !Task.isCancelled else { return }
                    summary = current; previous = prior; ready = true
                } catch is CancellationError { } catch { model.error = error.localizedDescription }
            }
    }
}
struct LedgerStoryEntries: View {
    let entries: [Expense]
    var body: some View {
        List {
            if entries.isEmpty { IslandEmptyState(title: tr("暂无记录", "No entries", "Tiada rekod")).listRowBackground(Color.clear) }
            ForEach(entries) { entry in
                NavigationLink { ExpenseDetailView(id: entry.id, embeddedInNavigation: true) } label: { ExpenseRow(entry: entry) }
            }
        }.yuejiListSurface().navigationTitle(tr("相关账目", "Related entries", "Rekod berkaitan"))
    }
}

import Vision
import VisionKit
#if canImport(FoundationModels)
import FoundationModels
#endif
import CoreImage
import PhotosUI
import UIKit

import CryptoKit

