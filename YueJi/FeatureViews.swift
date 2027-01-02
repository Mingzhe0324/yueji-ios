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
                    DuplicateEntryRow(entry: pair.first, asked: $deleting) { opened = pair.first.id }
                    DuplicateEntryRow(entry: pair.second, asked: $deleting) { opened = pair.second.id }
                    Button(tr("两笔都保留", "Keep both", "Simpan kedua-duanya")) { model.change { [pair] in $0.dismissedDuplicates.insert(pair.id) } }
                }
            }
            Section {
                if !model.ledger.dismissedDuplicates.isEmpty {
                    Button(tr("重新检查已忽略的项目", "Review dismissed pairs again", "Semak semula pasangan diabaikan")) { model.change { $0.dismissedDuplicates = [] } }
                }
            } footer: {
                if !pairs.isEmpty {
                    Text(tr("金额相同，而且商户相同或来自不同来源。不会自动删除任何账目。", "The same amount, from the same shop or from two sources. Nothing is deleted by itself.", "Amaun sama, daripada kedai sama atau dua sumber. Tiada rekod dipadam sendiri.")).foregroundStyle(IslandTheme.quiet)
                }
            }
        }.yuejiListSurface().navigationTitle(tr("重复账目检查", "Duplicate review", "Semakan pendua")).navigationBarTitleDisplayMode(.inline)
            .navigationDestination(item: $opened) { id in ExpenseDetailView(id: id, embeddedInNavigation: true) }
    }
}
/// One of two entries that may be the same payment: where it came from and when tell them apart, and each has its own Delete.
private struct DuplicateEntryRow: View {
    @EnvironmentObject private var model: LedgerModel
    @Environment(\.dynamicTypeSize) private var typeSize
    let entry: Expense
    @Binding var asked: Expense?
    let open: () -> Void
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
                        Text(origin).font(.footnote).foregroundStyle(IslandTheme.quiet)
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
            Button { asked = entry } label: {
                pill.padding(.horizontal, 12).padding(.vertical, 9).contentShape(Rectangle())
                    .padding(.horizontal, -12).padding(.vertical, -9)
            }
            .buttonStyle(TilePressStyle())
            .accessibilityLabel(tr("删除 ", "Delete ", "Padam ") + entry.displayName + " · " + origin)
            .accessibilityIdentifier("duplicate.delete")
            .modifier(ExpenseDeletionConfirmation(entry: entry, asked: $asked))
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
    var body: some View {
        let _ = uiLocale.identifier
        Form {
            if let e = expense {
                Section(titled: e.merchant) {
                    LabeledContent(tr("购买总额", "Purchase total", "Jumlah pembelian")) { TransactionAmount(cents: e.cents, direction: .outgoing) }
                    LabeledContent(tr("已退款", "Refunded", "Dipulangkan"), value: money(e.refunded))
                    ForEach(model.ledger.tngNotices.filter { $0.expectedRefundExpenseID == e.id && $0.status == "pending" }) { refund in
                        NavigationLink { NoticePage(id: refund.id, initialPurpose: "refund") } label: {
                            LabeledContent(tr("退款待到账", "Refund awaiting arrival", "Bayaran balik belum diterima"), value: money(refund.cents ?? 0))
                        }
                    }
                    LabeledContent(tr("净消费（含别人的份额）", "Net cost (all shares)", "Kos bersih (semua bahagian)"), value: money(e.cents - e.refunded))
                }
                Section {
                    if let payer = e.paidByFriend {
                        Picker(tr("谁收到退款", "Who received the refund", "Siapa menerima bayaran balik"), selection: $refundReceivedByMe) {
                            Text(payer).tag(false)
                            Text(tr("我", "Me", "Saya")).tag(true)
                        }
                        Text(tr("退款减少个人消费。若退款进入我账户，仍需向代付的人结清相应款项。", "Refunds reduce personal spending. A refund into my account still needs to be accounted for with the person who paid.", "Bayaran balik mengurangkan belanja peribadi. Pulangan ke akaun saya masih perlu diambil kira dengan pembayar.")).font(.footnote).foregroundStyle(IslandTheme.quiet)
                    }
                    NamedTextField(title: tr("实际收到的退款 · MYR", "Refund received · MYR", "Bayaran balik diterima · MYR"), text: $amount)
                    if e.paidByFriend == nil || refundReceivedByMe {
                        // With none chosen it goes back to the account that paid.
                        BankAccountPicker(selection: Binding(get: { refundAccountID ?? e.bankAccountID }, set: { refundAccountID = $0 ?? e.bankAccountID }), side: .into)
                            .accessibilityIdentifier("refund.receivingAccount")
                    }
                    DatePicker(tr("退款日期", "Refund date", "Tarikh bayaran balik"), selection: $date, displayedComponents: .date)
                    Button(tr("填入剩余全额", "Fill remaining amount", "Isi baki penuh")) { amount = Currency.input(e.cents - e.refunded, "MYR") }.disabled(e.cents == e.refunded)
                    Toggle(tr("指定退款分配", "Custom refund allocation", "Agihan bayaran balik sendiri"), isOn: $custom)
                    if custom {
                        RefundAllocationFields(expense: e, values: $allocations)
                    } else { RefundAllocationPreview(expense: e, amount: amount) }
                    Button(tr("保存退款", "Save refund", "Simpan bayaran balik")) {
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
                    }.disabled(e.cents == e.refunded || (e.paidByFriend != nil && refundReceivedByMe && refundAccountID == nil) || model.isWorking("refund-" + expenseID))
                } header: {
                    DashboardSectionHeader(title: tr("新增退款", "Add refund", "Tambah bayaran balik"))
                } footer: { Text(tr("默认按比例分摊，也可以自己填。对方已经还过的部分，要退给他们。", "Shared in proportion unless you type the amounts. What others already paid you back goes back to them.", "Dikongsi mengikut kadar melainkan anda menaip amaun. Yang sudah dibayar orang lain dipulangkan kepada mereka.")).foregroundStyle(IslandTheme.quiet) }
                Section(titled: tr("退款历史", "Refund history", "Sejarah bayaran balik")) {
                    ForEach(e.refunds ?? []) { r in
                        VStack(alignment: .leading, spacing: 5) {
                            HStack {
                                Text(dateLabel(r.date)); Spacer()
                                TransactionAmount(cents: r.cents, direction: e.paidByFriend == nil || r.receivedByMe == true ? .incoming : .neutral)
                                Button(tr("撤销", "Undo", "Batal")) { undo = r }.buttonStyle(.borderless)
                            }
                            Text(tr("我的退款：", "My refund: ", "Pulangan saya: ") + money(r.personalCents)).font(.caption).foregroundStyle(IslandTheme.quiet)
                            Text(tr("退款收款人：", "Refund received by: ", "Bayaran balik diterima oleh: ") + (r.receivedByMe == true ? tr("我", "Me", "Saya") : e.payerLabel)).font(.caption).foregroundStyle(IslandTheme.quiet)
                            if let accountID = e.refundAccountID(r), let account = model.ledger.bankAccounts.first(where: { $0.id == accountID }) {
                                Label(account.name, systemImage: "creditcard").labelStyle(.tight).font(.caption).foregroundStyle(IslandTheme.quiet)
                            }
                            ForEach(e.shares) { share in
                                if let cents = r.shares[share.id], cents > 0 { Text("\(share.name): \(money(cents))").font(.caption).foregroundStyle(IslandTheme.quiet) }
                            }
                            ForEach(model.ledger.tngNotices.filter { $0.resolution == "refund" && $0.relatedRecordID == e.id && $0.relatedRefundID == r.id }) { notice in
                                NavigationLink(tr("查看退款通知", "View refund notification", "Lihat notifikasi bayaran balik")) {
                                    NoticePage(id: notice.id)
                                }
                            }
                        }
                    }
                }
                if e.paidByFriend == nil && e.refunded > 0 {
                    Section(titled: tr("退回对方", "Return to others", "Pulangkan kepada mereka")) {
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
                                NavigationLink {
                                    SettlementDetailView(id: record.id)
                                } label: {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(record.name + " · " + settlementDirection(record.transfer, name: record.name))
                                        Text(money(abs(record.transfer)) + " · " + dateLabel(record.date) + (record.active ? "" : tr(" · 已撤销", " · Undone", " · Dibatalkan")))
                                            .font(.caption).foregroundStyle(IslandTheme.quiet)
                                    }
                                }
                            }
                            ForEach(e.shares) { share in
                                ForEach(share.repayments) { payment in
                                    LabeledContent(share.name + " · " + dateLabel(payment.date), value: money(payment.cents))
                                }
                            }
                        }
                    }
                }
            } else { Text(tr("记录已删除", "Entry was deleted", "Rekod telah dipadam")) }
        }.yuejiListSurface().numberPadBar().navigationTitle(tr("退款记录", "Refunds", "Bayaran balik")).navigationBarTitleDisplayMode(.inline)
            .onAppear { if refundAccountID == nil { refundAccountID = expense?.bankAccountID } }
            .alert(tr("退款", "Refund", "Bayaran balik"), isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) { Button("OK") {} } message: { Text(error ?? "") }
            .confirmationDialog(tr("撤销退款？若已退钱给对方，请先核对返款记录。", "Undo refund? Check any money already returned to others first.", "Batalkan bayaran balik? Semak wang yang sudah dipulangkan kepada orang lain dahulu."), isPresented: Binding(get: { undo != nil }, set: { if !$0 { undo = nil } }), titleVisibility: .visible) {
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
            DisclosureGroup(tr("如何汇总", "How balances work", "Cara baki dikira")) {
            Text(tr("同名就算同一个人；两个 Amy 请用不同的名字。还款先抵最早的欠款。", "The same name is the same person, so give two Amys different names. Payments clear the oldest debts first.", "Nama yang sama dikira orang yang sama, jadi beri nama berbeza kepada dua Amy. Bayaran menyelesaikan hutang terlama dahulu.")).font(.footnote).foregroundStyle(IslandTheme.quiet)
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
        }.yuejiListSurface().navigationTitle(tr("欠款汇总", "Who owes what", "Baki setiap orang")).navigationBarTitleDisplayMode(.inline)
    }
}
struct FuelCalculatorView: View {
    @Environment(\.locale) private var uiLocale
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
            let label = name.isEmpty ? tr("成员 ", "Person ", "Orang ") + String(index + 1) : name
            lines.append(label + ": " + money(values[index]))
        }
        return lines.joined(separator: "\n")
    }
    private func optionalCost(_ text: String) -> Int? { text == "0" || text == "0.00" || text.isEmpty ? 0 : try? toCents(text) }
    var body: some View {
        let _ = uiLocale.identifier
        Form {
            Section(titled: tr("行程估算", "Trip estimate", "Anggaran perjalanan")) {
                NamedTextField(title: tr("总里程 km（往返请填合计）", "Total km (include return trip)", "Jumlah km (termasuk pergi balik)"), text: $distance, hint: "0")
                NamedTextField(title: tr("油耗 L / 100 km", "Fuel use L / 100 km", "Penggunaan L / 100 km"), text: $consumption, hint: "0")
                Toggle(tr("自动获取官方油价", "Automatic official fuel price", "Harga minyak rasmi automatik"), isOn: $autoPrice)
                if autoPrice {
                    Picker(tr("油品 / 地区", "Fuel / region", "Minyak / wilayah"), selection: $fuelType) { ForEach(FuelPriceService.types, id: \.self) { Text(FuelPriceService.label($0)).tag($0) } }
                    if fetchingFuel { ProgressView() }
                    Text(fuelStatus).font(.caption).foregroundStyle(IslandTheme.quiet)
                    Text(tr("BUDI95 请仅在自己符合资格且本次适用时选择。", "Choose BUDI95 only if eligible and applicable to this purchase.", "Pilih BUDI95 hanya jika layak dan terpakai untuk pembelian ini.")).font(.caption).foregroundStyle(IslandTheme.quiet)
                }
                NamedTextField(title: tr("油价 MYR / L", "Fuel price MYR / L", "Harga minyak MYR / L"), text: $price).disabled(autoPrice)
                LabeledContent(tr("停车费 · MYR", "Parking · MYR", "Parkir · MYR")) {
                    TextField(tr("选填", "Optional", "Pilihan"), text: $parking).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                }
                LabeledContent(tr("过路费 · MYR", "Tolls · MYR", "Tol · MYR")) {
                    TextField(tr("选填", "Optional", "Pilihan"), text: $toll).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                }
                Stepper(tr("其他人数：", "Other people: ", "Bilangan orang lain: ") + String(friends), value: $friends, in: 0...20)
                ForEach(0..<friends, id: \.self) { index in
                    TextField(tr("姓名 ", "Name ", "Nama ") + String(index + 1), text: $names[index])
                }
                Toggle(tr("司机也参与分摊", "Include driver in split", "Pemandu turut berkongsi"), isOn: $includeMe).disabled(friends == 0)
            }
            if let total = estimate {
                let values = equalShares(total: total, count: friends, includeMe: includeMe)
                Section(titled: tr("估算结果", "Estimated cost", "Kos anggaran")) {
                    LabeledContent(tr("合计", "Total", "Jumlah"), value: money(total))
                    ForEach(values.indices, id: \.self) { index in
                        let typed: String = names[index].trimmingCharacters(in: .whitespacesAndNewlines)
                        let title: String = typed.isEmpty ? tr("成员 ", "Person ", "Orang ") + String(index + 1) : typed
                        LabeledContent(title, value: money(values[index]))
                    }
                    LabeledContent(tr("司机份额", "Driver's share", "Bahagian pemandu"), value: money(total - values.reduce(0, +)))
                    Button {
                        let shares: [Share] = values.indices.map { Share(name: names[$0], cents: values[$0]) }
                        draft = Expense(merchant: tr("行程费用", "Trip cost", "Kos perjalanan"), cents: total, category: "交通", fuel: true, shares: shares)
                    } label: {
                        Label(tr("保存到账本", "Save to ledger", "Simpan ke lejar"), systemImage: "plus.circle")
                    }.disabled(total <= 0)
                    ShareLink(item: shareText(total: total, values: values)) { Label(tr("分享估算", "Share estimate", "Kongsi anggaran"), systemImage: "square.and.arrow.up") }
                }
            } else { Text(tr("填入有效里程、油耗和油价后显示结果。", "Enter valid distance, fuel use and price to calculate.", "Isi jarak, penggunaan dan harga sah untuk mengira.")) }
            Section(titled: tr("常用行程资料", "Trip defaults", "Tetapan perjalanan")) {
                Button(tr("保存油耗、油价和同行的人", "Save fuel use, price and companions", "Simpan penggunaan minyak, harga dan penumpang")) {
                    do {
                        let defaults = TripDefaults(consumption: consumption, price: price, companions: Array(names.prefix(friends)), includeDriver: includeMe)
                        try defaults.validate(); model.perform(key: "trip-defaults", action: { $0.tripDefaults = defaults }, completion: { _ in model.showSaved() })
                        feedback = tr("已保存，下次打开自动填入。", "Saved. Applied next time you open the calculator.", "Disimpan. Diisi apabila kalkulator dibuka semula.")
                    } catch { feedback = error.localizedDescription }
                }
                if model.ledger.tripDefaults != nil {
                    Button(tr("清除常用资料", "Clear defaults", "Kosongkan tetapan"), role: .destructive) { model.change { $0.tripDefaults = nil } }
                }
                Text(tr("只保存油耗、油价和同行的人；里程、停车费及过路费每次重新填写。", "Only fuel use, price and companions are saved. Enter distance, parking and tolls for each trip.", "Hanya penggunaan minyak, harga dan penumpang disimpan. Isi jarak, parkir dan tol setiap perjalanan.")).font(.caption).foregroundStyle(IslandTheme.quiet)
            }
            Text(tr("停车和过路费可以留空。油费已经记过？请改在那笔账里分账，才不会算两次。", "Parking and tolls can stay empty. Fuel already recorded? Split that entry instead, so it isn't counted twice.", "Parkir dan tol boleh dikosongkan. Minyak sudah direkod? Bahagikan rekod itu supaya tidak dikira dua kali.")).font(.footnote).foregroundStyle(IslandTheme.quiet)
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
                Section(titled: tr("还没保存的账目", "Entries waiting to save", "Rekod menunggu untuk disimpan")) {
                    if !recoveryInputs.isEmpty {
                        LabeledContent(tr("等待保存", "Waiting to save", "Menunggu untuk disimpan"), value: String(recoveryInputs.count))
                        Text(tr("资料已保留，打开月记时会再次尝试。你也可以现在重试。", "The details are kept for another attempt when you open YueJi. You can also retry now.", "Butiran disimpan untuk dicuba semula apabila YueJi dibuka. Anda juga boleh cuba sekarang."))
                            .font(.footnote).foregroundStyle(IslandTheme.quiet)
                    }
                    if unreadableInputs > 0 {
                        let count: Int = unreadableInputs
                        Text(tr("有 \(count) 笔资料无法读取，请对照银行记录手动补上。其他账目不受影响。", LocalizedPhrase("Couldn't read \(count) saved payments. Check your bank and add anything missing by hand. Other entries aren't affected."), "\(count) bayaran tersimpan tidak dapat dibaca. Semak bank anda dan tambah yang tiada secara manual. Rekod lain tidak terjejas."))
                            .font(.footnote).foregroundStyle(IslandTheme.quiet)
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
                                .font(.footnote).foregroundStyle(IslandTheme.quiet)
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
            Section {
                if model.ledger.automationEvents.isEmpty {
                    Text(tr("还没有收到付款资料", "No payment details received yet", "Belum menerima butiran bayaran")).font(.headline)
                    Text(tr("先完成自动记账设置；收到资料后，处理结果会出现在这里。", "Set up automatic recording first. Results appear here after payment details arrive.", "Sediakan rekod automatik dahulu. Hasil akan muncul selepas butiran bayaran diterima."))
                        .font(.subheadline).foregroundStyle(IslandTheme.quiet)
                }
                ForEach(model.ledger.automationEvents) { event in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(sourceLabel(event.source) + " · " + outcome(event.outcome, source: event.source)).font(.body.weight(.medium))
                        Text(dateLabel(event.date, time: true)).font(.footnote).foregroundStyle(IslandTheme.quiet)
                        if !event.detail.isEmpty {
                            Text(localizedError(event.detail)).font(.footnote).foregroundStyle(IslandTheme.quiet).textSelection(.enabled)
                        }
                    }.padding(.vertical, 4)
                }
            } header: {
                DashboardSectionHeader(title: tr("最近记录", "Recent activity", "Aktiviti terkini"))
            } footer: {
                Text(tr("这里只显示月记收到的资料。若少了一笔，请检查快捷指令设置。", "Only details received by YueJi appear here. Check Shortcuts if a transaction is missing.", "Hanya butiran yang diterima YueJi dipaparkan. Semak Pintasan jika transaksi tiada.")).foregroundStyle(IslandTheme.quiet)
            }
            Section {
                NavigationLink(tr("查看设置步骤", "Setup instructions", "Langkah persediaan")) { AutomationSetupView() }
            }
        }.yuejiListSurface().navigationTitle(tr("最近自动记账", "Recent automatic entries", "Rekod automatik terkini")).navigationBarTitleDisplayMode(.inline)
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
                DetailCard(symbol: "chart.pie.fill", color: IslandPalette.sky, title: tr("净消费份额", "Net spending share", "Bahagian belanja bersih"), figure: .cents(breakdown.net)) { _ in
                    if breakdown.refunds > 0 {
                        Text(tr("已扣退款 ", "After refunds of ", "Selepas bayaran balik ") + money(breakdown.refunds)).monospacedDigit()
                    }
                }
                // Hidden until known, and a view of its own then, so it never rolls up from zero.
                .id(loadedQuery == nil).opacity(loadedQuery == nil ? 0 : 1)
                .cardRow()
            }.listSectionSpacing(8)
            Section(titled: tr("分别花在哪里", "Where the money went", "Ke mana wang dibelanjakan")) {
                if breakdown.net == 0 { Text(tr("暂无净消费", "No net spending", "Tiada belanja bersih")).foregroundStyle(IslandTheme.quiet) }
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
                            Text(e.categorySummary + " · " + recordDay(e.date)).font(.footnote).foregroundStyle(IslandTheme.quiet)
                        }
                    }
                }
            } header: {
                DashboardSectionHeader(title: tr("消费明细", "Spending entries", "Butiran belanja"))
            } footer: {
                Text(tr("只算这个人在你账本里分摊的部分，不是对方全部的消费。", "Only this person's share of what is in your ledger, not everything they spend.", "Hanya bahagian orang ini dalam lejar anda, bukan semua belanja mereka.")).foregroundStyle(IslandTheme.quiet)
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
    /// The ledger keeps a shop in small letters; here it is written as it was on the last payment.
    private var written: [String: String] {
        var names: [String: String] = [:]
        for shop in MerchantSuggestions.known(model.ledger) where names[shop.id] == nil { names[shop.id] = shop.name }
        return names
    }
    private func forget(_ shop: String) { model.change { [shop] in $0.merchantCategories.removeValue(forKey: shop) } }
    private func row(_ shop: String, _ name: String) -> some View {
        let category: String = model.ledger.merchantCategories[shop] ?? "其他"
        return HStack(spacing: 12) {
            IslandIconTile(symbol: model.ledger.categorySymbol(category), color: model.ledger.categoryTint(category), size: 44).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(name).font(.body.weight(.semibold)).lineLimit(2)
                Text(categoryLabel(category)).font(.footnote).foregroundStyle(IslandTheme.quiet)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
            RowPillButton(title: tr("不再记住", "Forget", "Lupakan"), role: .destructive) { forget(shop) }
                .accessibilityLabel(tr("不再记住 ", "Forget ", "Lupakan ") + name)
                .accessibilityIdentifier("shops.forget")
        }
        .padding(.vertical, 5)
        .swipeActions {
            Button(role: .destructive) { forget(shop) } label: { Label(tr("不再记住", "Forget", "Lupakan"), systemImage: "trash") }
        }
    }
    var body: some View {
        let _ = uiLocale.identifier
        let names: [String: String] = written
        let shops: [String] = model.ledger.merchantCategories.keys.sorted()
        List {
            if model.ledger.merchantCategories.isEmpty {
                IslandEmptyState(title: tr("还没有记住的商户", "No remembered shops yet", "Belum ada kedai diingati"),
                                 message: tr("保存账目后，这家店下次会自动用同一个分类。", "Save an entry, and its shop gets the same category next time.", "Simpan rekod, dan kedai itu mendapat kategori yang sama lain kali."),
                                 mood: .sleepy)
                    .listRowBackground(Color.clear)
            }
            if !shops.isEmpty {
                Section {
                    ForEach(shops, id: \.self) { shop in row(shop, names[shop] ?? shop) }
                } footer: {
                    Text(tr("不再记住只影响以后的账目，已有的账目不变。", "Forgetting a shop only affects entries to come. The ones you have stay as they are.", "Melupakan kedai hanya memberi kesan pada rekod akan datang. Rekod sedia ada tidak berubah.")).foregroundStyle(IslandTheme.quiet)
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
            Toggle(tr("全部月份", "All months", "Semua bulan"), isOn: $all)
            if !all { MonthPicker(month: $month, inCard: true) }
            Text(statement).textSelection(.enabled)
            ShareLink(item: statement) { Label(tr("分享账单", "Share statement", "Kongsi penyata"), systemImage: "square.and.arrow.up") }.disabled(loadedQuery != requestedQuery || statement.isEmpty)
        }.yuejiListSurface().navigationTitle(tr("分账账单", "Statement", "Penyata")).navigationBarTitleDisplayMode(.inline)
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
                Section(titled: tr("待恢复的备份", "Backup to restore", "Sandaran untuk dipulihkan")) {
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
                Text(note).font(.footnote).foregroundStyle(IslandTheme.quiet)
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
                    if results { Text(tr("待确认和处理失败仍及时提醒。摘要只在有自动入账时安排。", "Reviews and failures still alert immediately. A summary is scheduled only after an automatic entry.", "Semakan dan kegagalan masih dimaklumkan segera. Ringkasan hanya dijadualkan selepas rekod automatik.")).foregroundStyle(IslandTheme.quiet) }
                    Text(tr("收款的提示音往上扬，扣款的往下落。", "Money in has a rising tone, money out a falling one.", "Wang masuk bernada menaik, wang keluar bernada menurun.")).foregroundStyle(IslandTheme.quiet)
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
                VStack(alignment: .leading, spacing: 6) {
                    if budgetAlerts { Text(tr("例如预算 RM1,000，设为 80% 时，个人消费达到 RM800 就提醒。", "For a RM1,000 budget, 80% alerts at RM800 of personal spending.", "Bagi bajet RM1,000, 80% mengingatkan pada belanja peribadi RM800.")).foregroundStyle(IslandTheme.quiet) }
                }
            }
            Section {
                LabeledContent(tr("通知状态", "Notifications", "Notifikasi"), value: permission)
                if !notificationHint.isEmpty { Text(notificationHint).font(.footnote).foregroundStyle(IslandTheme.quiet) }
                Button(tr("前往 iPhone 设置", "Open iPhone Settings", "Buka Tetapan iPhone")) {
                    if let url = URL(string: UIApplication.openNotificationSettingsURLString) { UIApplication.shared.open(url) }
                }
            } footer: {
                Text(tr("专注模式和通知摘要可能让提醒稍后出现。", "Focus and Scheduled Summary may delay reminders.", "Focus dan Ringkasan Berjadual mungkin melambatkan peringatan.")).foregroundStyle(IslandTheme.quiet)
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
            Text(tr("只在当天还没有记录时提醒。连续两周没打开月记，就先停下来。", "Only on days with nothing written down yet. It pauses if you don't open YueJi for two weeks.", "Hanya pada hari yang belum ada catatan. Ia berhenti seketika jika YueJi tidak dibuka selama dua minggu.")).foregroundStyle(IslandTheme.quiet)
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
    @AppStorage("hideOverviewAmounts") private var hideAmounts = false
    @State private var editing: CustomCategory?
    /// What each category took of this month, read once for the whole page.
    private var spent: [String: Int] {
        let now: String = monthKey(Date())
        var found: [String: Int] = [:]
        for entry in model.ledger.expenses where monthKey(entry.date) == now {
            for (name, cents) in entry.categoryDistribution(total: entry.personalSpending) { found[name, default: 0] += cents }
        }
        return found
    }
    /// The amounts are this month's, which the first list says at its right end.
    private func header(_ title: String, month: Bool) -> some View {
        HStack {
            Text(title)
            Spacer(minLength: 8)
            if month { Text(tr("本月", "This month", "Bulan ini")).font(.footnote.weight(.medium)) }
        }
        .foregroundStyle(IslandTheme.quiet)
    }
    var body: some View {
        let _ = uiLocale.identifier
        let spent: [String: Int] = self.spent
        let any: Bool = spent.values.contains { $0 > 0 }
        let own: Bool = !model.ledger.customCategories.isEmpty
        List {
            if !model.ledger.customCategories.isEmpty {
                Section {
                    ForEach(model.ledger.customCategories) { item in
                        Button { editing = item } label: {
                            HStack(spacing: 8) { row(item.name, spent); RowChevron() }.rowInk()
                        }
                        .swipeActions { Button(role: .destructive) { model.change { [item] in try $0.deleteCategory(item.id) } } label: { Label(tr("删除", "Delete", "Padam"), systemImage: "trash") } }
                    }
                } header: {
                    header(tr("自定义分类", "Custom categories", "Kategori sendiri"), month: any)
                } footer: {
                    Text(tr("改名会同步更新已有账目。还在使用的分类不能删除。", "Renaming one updates the entries that use it. A category in use can't be deleted.", "Menamakan semula akan mengemas kini rekod yang menggunakannya. Kategori yang digunakan tidak boleh dipadam.")).foregroundStyle(IslandTheme.quiet)
                }
            }
            Section {
                ForEach(categories, id: \.self) { row($0, spent) }
            } header: {
                header(tr("内置分类", "Built-in categories", "Kategori terbina"), month: any && !own)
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
    private func row(_ name: String, _ spent: [String: Int]) -> some View {
        let cents: Int = spent[name] ?? 0
        let value: String? = cents > 0 ? (hideAmounts ? "•••" : money(cents)) : nil
        return IslandRowLabel(title: categoryLabel(name), symbol: model.ledger.categorySymbol(name), color: model.ledger.categoryTint(name), value: value)
    }
}
/// The colours of a category, one tap each.
struct CategoryColorRow: View {
    @Binding var selection: String
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    private let columns: [GridItem] = Array(repeating: GridItem(.flexible(), spacing: 4), count: CustomCategory.colors.count)
    private func swatch(_ value: String) -> some View {
        let chosen: Bool = value == selection
        return Circle().fill(categoryColor(value).gradient).frame(width: 32, height: 32)
            .overlay {
                Image(systemName: "checkmark").font(.footnote.weight(.bold)).foregroundStyle(.white)
                    .opacity(chosen ? 1 : 0).scaleEffect(chosen ? 1 : 0.5)
            }
            .overlay { Circle().strokeBorder(categoryColor(value), lineWidth: 2).padding(-5).opacity(chosen ? 1 : 0) }
            .frame(maxWidth: .infinity, minHeight: 46).contentShape(Rectangle())
    }
    var body: some View {
        LazyVGrid(columns: columns, spacing: 4) {
            ForEach(CustomCategory.colors, id: \.self) { value in
                Button { selection = value } label: { swatch(value) }
                    .accessibilityLabel(categoryColorLabel(value))
                    .accessibilityAddTraits(value == selection ? .isSelected : [])
                    .accessibilityIdentifier("category.color." + value)
            }
        }
        .buttonStyle(TilePressStyle())
        .animation(reduceMotion ? nil : YueJiMotion.pop, value: selection)
        .yuejiHaptic(.selection, trigger: selection)
    }
}
/// The symbols of a category, all in view, in the colour chosen for it.
struct CategoryIconGrid: View {
    @Binding var selection: String
    let color: Color
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    private let columns: [GridItem] = Array(repeating: GridItem(.flexible(), spacing: 4), count: 5)
    private static func label(_ symbol: String) -> String {
        switch symbol {
        case "tag.fill": return tr("标签", "Tag", "Tag")
        case "book.fill": return tr("书", "Book", "Buku")
        case "airplane": return tr("飞机", "Plane", "Kapal terbang")
        case "cross.case.fill": return tr("药箱", "First aid", "Ubat")
        case "pawprint.fill": return tr("宠物", "Pet", "Haiwan")
        case "house.fill": return tr("房子", "House", "Rumah")
        case "gift.fill": return tr("礼物", "Gift", "Hadiah")
        case "sportscourt.fill": return tr("球场", "Sports", "Sukan")
        case "car.fill": return tr("汽车", "Car", "Kereta")
        case "heart.fill": return tr("爱心", "Heart", "Hati")
        case "cart.fill": return tr("购物车", "Cart", "Troli")
        case "cup.and.saucer.fill": return tr("杯子", "Cup", "Cawan")
        case "tshirt.fill": return tr("衣服", "Clothes", "Pakaian")
        case "graduationcap.fill": return tr("学业", "Studies", "Pelajaran")
        case "gamecontroller.fill": return tr("游戏", "Games", "Permainan")
        case "fuelpump.fill": return tr("加油", "Fuel", "Minyak")
        case "bolt.fill": return tr("电", "Electricity", "Elektrik")
        case "wifi": return "Wi-Fi"
        case "scissors": return tr("剪刀", "Scissors", "Gunting")
        default: return tr("叶子", "Leaf", "Daun")
        }
    }
    var body: some View {
        LazyVGrid(columns: columns, spacing: 10) {
            ForEach(CustomCategory.icons, id: \.self) { symbol in
                let chosen: Bool = symbol == selection
                Button { selection = symbol } label: {
                    IslandIconTile(symbol: symbol, color: chosen ? color : IslandPalette.pebble, size: 46, filled: chosen)
                        .frame(maxWidth: .infinity).contentShape(Rectangle())
                }
                .accessibilityLabel(Self.label(symbol))
                .accessibilityAddTraits(chosen ? .isSelected : [])
                .accessibilityIdentifier("category.icon." + symbol)
            }
        }
        .padding(.vertical, 6)
        .buttonStyle(TilePressStyle())
        .animation(reduceMotion ? nil : YueJiMotion.pop, value: selection)
        .yuejiHaptic(.selection, trigger: selection)
    }
}
struct CategoryEditor: View {
    @Environment(\.locale) private var uiLocale
    @EnvironmentObject var model: LedgerModel
    @Environment(\.dismiss) private var dismiss
    let initial: CustomCategory
    @State private var name = ""
    @State private var icon = "tag.fill"
    @State private var color = "teal"
    @State private var initialized = false
    @State private var saving = false
    @State private var error: String?
    @State private var deleting: CustomCategory?
    private var exists: Bool { model.ledger.customCategories.contains { $0.id == initial.id } }
    private func delete() {
        guard !saving else { return }
        saving = true
        Task { [id = initial.id] in
            defer { saving = false }
            do { try await model.mutate { try $0.deleteCategory(id) }; dismiss() }
            catch { self.error = error.localizedDescription }
        }
    }
    var body: some View {
        let _ = uiLocale.identifier
        NavigationStack {
            Form {
                // How it will look on the entry page, in the colour and with the symbol chosen below.
                Section {
                    HStack(spacing: 14) {
                        IslandIconTile(symbol: icon, color: categoryColor(color), size: 56, filled: true).accessibilityHidden(true)
                        TextField(tr("分类名称", "Category name", "Nama kategori"), text: $name).font(.title3.weight(.semibold))
                            .accessibilityIdentifier("category.name")
                    }
                    .padding(.vertical, 4)
                }
                Section(titled: tr("颜色", "Color", "Warna")) { CategoryColorRow(selection: $color) }
                Section(titled: tr("图标", "Icon", "Ikon")) { CategoryIconGrid(selection: $icon, color: categoryColor(color)) }
                if exists {
                    Section {
                        Button(role: .destructive) { deleting = initial } label: {
                            Label(tr("删除这个分类", "Delete this category", "Padam kategori ini"), systemImage: "trash").frame(maxWidth: .infinity, alignment: .center)
                        }
                        .accessibilityIdentifier("category.delete")
                        .confirmationDialog(tr("删除这个分类？", "Delete this category?", "Padam kategori ini?"), isPresented: $deleting.asks(about: initial.id), titleVisibility: .visible) {
                            Button(tr("删除", "Delete", "Padam"), role: .destructive) { delete() }
                        }
                    } footer: {
                        Text(tr("还在使用的分类不能删除。", "A category in use can't be deleted.", "Kategori yang digunakan tidak boleh dipadam.")).foregroundStyle(IslandTheme.quiet)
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
                    } label: { SaveActionLabel(saving: saving) }.yuejiPrimaryButton().disabled(saving) }
                }
                .alert(tr("无法保存", "Unable to save", "Tidak dapat menyimpan"), isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) { Button("OK") {} } message: { Text(error ?? "") }
        }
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
    @State private var priorPersonal = 0
    @State private var priorCategories: [String: Int] = [:]
    @State private var loadedQuery: LedgerTimelineQuery?
    private var previous: Date { shiftedMonth(month, by: -1) }
    /// How many days of this month have begun, while it is still running; then the month before counts as many.
    private static func daysSoFar(_ month: Date) -> Int? {
        let now = Date()
        return Calendar.app.isDate(month, equalTo: now, toGranularity: .month) ? Calendar.app.component(.day, from: now) : nil
    }
    /// "December", or "1–5 December" beside a month that has got no further.
    private var beforeName: String {
        guard let days = Self.daysSoFar(month) else { return previousName }
        let last: Int = min(days, Calendar.app.range(of: .day, in: .month, for: previous)?.count ?? days)
        let span: String = last == 1 ? "1" : "1–\(last)"
        // In Chinese the month is a figure beside the day's: 12月1日, not 十二月1日.
        let number: Int = Calendar.app.component(.month, from: previous)
        return tr("\(number)月\(span)日", LocalizedPhrase("\(span) \(previousName)"), "\(span) \(previousName)")
    }
    private var previousName: String { previous.formatted(.dateTime.month(.wide).locale(Locale(identifier: AppLanguage.localeID))) }
    /// Both months as bars on one scale, and below them what the month before was and how far apart they are.
    private func pair(_ current: Int, _ prior: Int, tint: Color) -> some View {
        let largest: Double = Double(max(1, current, prior))
        // Spending less than the month before is good news; more is a gentle caution.
        let ink: Color = current < prior ? IslandPalette.mint : (current > prior && prior > 0 ? IslandPalette.pumpkin : IslandTheme.quiet)
        return VStack(alignment: .leading, spacing: 5) {
            ThinMeter(value: Double(current) / largest, tint: tint)
            ThinMeter(value: Double(prior) / largest, tint: IslandPalette.pebble)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { before(prior); Spacer(minLength: 8); difference(current, prior, ink) }
                VStack(alignment: .leading, spacing: 2) { before(prior); difference(current, prior, ink) }
            }
            .font(.footnote).monospacedDigit()
        }
        .padding(.vertical, 2)
    }
    private func before(_ cents: Int) -> some View {
        Text((beforeName + " " + money(cents)).unbrokenAmounts).foregroundStyle(IslandTheme.quiet)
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
        let changes: [CategoryChange] = CategoryChange.list(currentSummary.categoryTotals, priorCategories)
        List {
            Section {
                MonthPicker(month: $month).pageRow()
                DetailCard(symbol: "chart.bar.fill", color: IslandPalette.lagoon, title: tr("个人净消费", "Personal net spending", "Belanja bersih peribadi"), figure: .cents(currentSummary.personal)) { _ in EmptyView() }
                    .cardRow()
            }.listSectionSpacing(8)
            // Room below: a full-width bar at the foot of a row has its ends cut by the row's round corners.
            Section { pair(currentSummary.personal, priorPersonal, tint: IslandPalette.lagoon).padding(.top, 4).padding(.bottom, 8) }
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
                    DashboardSectionHeader(title: tr("变化最大的在前", "Biggest changes first", "Perubahan terbesar dahulu"))
                } footer: {
                    if Calendar.app.isDate(month, equalTo: Date(), toGranularity: .month) {
                        Text(tr("这个月还没过完，所以和上个月的同一段日子比较。", "This month is still running, so it is compared with the same days of the month before.", "Bulan ini masih berjalan, jadi dibandingkan dengan hari yang sama bulan sebelumnya.")).foregroundStyle(IslandTheme.quiet)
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
                    if let days = Self.daysSoFar(requestedMonth) {
                        let same = prior.spending(firstDays: days, of: previousMonth)
                        priorPersonal = same.personal; priorCategories = same.categories
                    } else {
                        priorPersonal = prior.personal; priorCategories = prior.categoryTotals
                    }
                    currentSummary = current; loadedQuery = query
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
                Picker(tr("分类", "Category", "Kategori"), selection: $value.category) {
                    Text(tr("全部", "All", "Semua")).tag("")
                    ForEach(model.ledger.categoryNames, id: \.self) { model.ledger.categoryChoice($0).tag($0) }
                }
                Picker(tr("来源", "Source", "Sumber"), selection: $value.source) {
                    Text(tr("全部", "All", "Semua")).tag("")
                    ForEach(model.ledger.availableSources, id: \.self) { Text(sourceLabel($0)).tag($0) }
                }
                if !model.ledger.bankAccounts.isEmpty {
                    Picker(tr("账户", "Account", "Akaun"), selection: $value.account) {
                        Text(tr("全部", "All", "Semua")).tag("")
                        ForEach(model.largestAccountsFirst) { account in Text(account.name).tag(account.id) }
                        Text(tr("没选账户", "No account", "Tiada akaun")).tag(LedgerFilter.noAccount)
                    }
                }
                NamedTextField(title: tr("最低金额 · MYR", "Minimum · MYR", "Minimum · MYR"), text: $value.minimum, hint: NamedTextField.optional)
                NamedTextField(title: tr("最高金额 · MYR", "Maximum · MYR", "Maksimum · MYR"), text: $value.maximum, hint: NamedTextField.optional)
                Text(tr("按付款总额筛选这个月的账目：包含别人的部分，退款前的金额。", "The month's entries by what was paid in full: with other people's shares, before refunds.", "Rekod bulan ini mengikut jumlah penuh: termasuk bahagian orang lain, sebelum bayaran balik.")).font(.footnote).foregroundStyle(IslandTheme.quiet)
                Button(tr("清除筛选", "Clear filters", "Kosongkan penapis")) { value = LedgerFilter(); apply(value); dismiss() }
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
            Text(tr("填写每人的退款 · MYR（留空为零）", "Refund per person · MYR (blank is zero)", "Pulangan setiap orang · MYR (kosong ialah sifar)")).font(.caption).foregroundStyle(IslandTheme.quiet)
            LabeledContent(tr("我的退款", "My refund", "Pulangan saya")) {
                TextField(money(expense.personal), text: binding("owner")).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
            }
            Text(tr("我的可退上限：", "My remaining limit: ", "Had baki saya: ") + money(expense.personal)).font(.caption).foregroundStyle(IslandTheme.quiet)
            ForEach(expense.shares) { share in
                LabeledContent(share.name) {
                    TextField(tr("退款金额", "Refund amount", "Amaun pulangan"), text: binding(share.id)).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                }
                Text(tr("可退上限：", "Remaining limit: ", "Had baki: ") + money(share.cents - share.refunded)).font(.caption).foregroundStyle(IslandTheme.quiet)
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
                    Text(tr("分账与往来明细", "Split details", "Butiran pembahagian")).tag(true)
                }
                Text(tr("含原币金额和汇率，以及每个人的份额、还款和尚欠金额（马币，以导出时为准）。", "Includes the original currency and rate, and each person's share, repayments and balance in ringgit as of today.", "Termasuk mata wang asal dan kadar, serta bahagian, bayaran dan baki setiap orang dalam ringgit setakat hari ini.")).font(.footnote).foregroundStyle(IslandTheme.quiet)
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
                } label: { Label(tr("导出 CSV 文件", "Export CSV file", "Eksport fail CSV"), systemImage: "square.and.arrow.up") }
            }
            Text(tr("可用 Excel 打开。CSV 用于查看和整理，不是可恢复的完整备份；完整备份请使用 JSON 导出。", "Opens in Excel. CSV is for review, not full backup restoration; use JSON for backups.", "Boleh dibuka dalam Excel. CSV untuk semakan, bukan pemulihan penuh; gunakan JSON untuk sandaran.")).font(.footnote).foregroundStyle(IslandTheme.quiet)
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
    private var eligible: [Expense] { entries.filter { model.ledger.canQuickCategorise($0) } }
    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker(tr("改为分类", "New category", "Kategori baharu"), selection: $category) {
                        Text(tr("请选择", "Please select", "Sila pilih")).tag("")
                        ForEach(model.ledger.categoryNames, id: \.self) { Text(categoryLabel($0)).tag($0) }
                    }
                    Toggle(tr("以后此商户使用这个分类", "Use this category for this merchant next time", "Guna kategori ini untuk peniaga ini lain kali"), isOn: $remember)
                    Text(tr("有物品分类、退款或已结算的账目，请打开完整编辑页处理。", "Use the full editor for entries with item categories, refunds or settlements.", "Gunakan editor penuh untuk rekod dengan kategori item, pulangan atau penyelesaian.")).font(.caption).foregroundStyle(IslandTheme.quiet)
                }
                Section {
                    Button(selected.count == eligible.count ? tr("取消全选", "Deselect all", "Nyahpilih semua") : tr("选择可修改账目", "Select eligible entries", "Pilih rekod yang boleh diubah")) {
                        selected = selected.count == eligible.count ? [] : Set(eligible.map(\.id))
                    }
                    ForEach(entries) { entry in
                        Toggle(isOn: Binding(get: { selected.contains(entry.id) }, set: { if $0 { selected.insert(entry.id) } else { selected.remove(entry.id) } })) {
                            ExpenseRow(entry: entry)
                        }.disabled(!model.ledger.canQuickCategorise(entry))
                    }
                }
            }.yuejiListSurface().navigationTitle(tr("修改分类", "Change category", "Ubah kategori"))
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
                .onAppear { if !initialized { initialized = true; if eligible.count == 1 { selected = Set(eligible.map(\.id)) } } }
                .interactiveDismissDisabled(model.isWorking("batch-category"))
        }.yuejiSheetSurface()
    }
}

/// An entry with a tick in front of it, wherever several are chosen at once. The whole row ticks.
struct EntryTickRow: View {
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    let entry: Expense
    let on: Bool
    /// Under the name of its day, which it needn't say again.
    var timeOnly = false
    let toggle: () -> Void
    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 12) {
                Image(systemName: on ? "checkmark.circle.fill" : "circle")
                    .font(.title2).foregroundStyle(on ? IslandTheme.accent : Color(uiColor: .tertiaryLabel))
                    .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                    .accessibilityHidden(true)
                ExpenseRow(entry: entry, timeOnly: timeOnly)
            }
            .contentShape(Rectangle())
        }
        .rowInk()
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Several entries of the Ledger changed at once: another category, another account, or deleted. It lists what the Ledger
/// showed, so its search and filters choose the entries first. What can be done stands at the foot, within reach.
struct LedgerSelectionView: View {
    @Environment(\.locale) private var uiLocale
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var model: LedgerModel
    /// As the Ledger listed them; each is looked up again, since it changes while the page is open.
    let ids: [String]
    @State var selected = Set<String>()
    @State private var deleting: [Expense]?
    @State private var problem: String?
    private static let workKey = "ledger-selection"
    private struct Day: Identifiable { let id: Date; let entries: [Expense] }
    private func days(_ entries: [Expense]) -> [Day] {
        let groups: [Date: [Expense]] = Dictionary(grouping: entries) { Calendar.app.startOfDay(for: $0.date) }
        return groups.keys.sorted(by: >).map { Day(id: $0, entries: groups[$0] ?? []) }
    }
    private func toggle(_ id: String) {
        if selected.contains(id) { selected.remove(id) } else { selected.insert(id) }
        FeedbackHaptics.selection()
    }
    /// How many were changed, and how many stayed as they were because something else hangs on them.
    private func done(_ count: Int, of all: Int, _ place: String) {
        let changed: String = tr("\(count) 笔 · \(place)", LocalizedPhrase("\(count) now in \(place)"), "\(count) kini dalam \(place)")
        let rest: Int = all - count
        let left: String = rest > 0 ? " · " + tr("\(rest) 笔没有改", LocalizedPhrase("\(rest) left as they were"), "\(rest) tidak diubah") : ""
        selected = []
        model.showSaved(detail: changed + left)
    }
    private func move(_ chosen: [Expense], toCategory name: String) {
        let able: [Expense] = chosen.filter { model.ledger.canQuickCategorise($0) }
        guard !able.isEmpty else {
            problem = tr("这些账目有物品分类、退款或已结算，请逐笔打开修改。", "These entries have items, a refund or a settlement. Open each one to change its category.", "Rekod ini mempunyai item, bayaran balik atau penyelesaian. Buka setiap satu untuk mengubah kategorinya.")
            return
        }
        model.perform(key: Self.workKey, action: { try $0.categorise(able, as: name, remember: false) },
                      completion: { _ in done(able.count, of: chosen.count, categoryLabel(name)) }, failure: { problem = $0.localizedDescription })
    }
    private func move(_ chosen: [Expense], to account: BankAccount) {
        let able: [Expense] = chosen.filter { model.ledger.canChangeAccount($0) }
        guard !able.isEmpty else {
            problem = tr("这些账目由别人付款或已有退款，不能在这里改账户。", "Someone else paid these, or they have a refund, so their account can't be changed here.", "Orang lain membayar rekod ini, atau ia ada bayaran balik, jadi akaunnya tidak boleh diubah di sini.")
            return
        }
        let id: String = account.id
        model.perform(key: Self.workKey, action: { try $0.moveExpenses(able, toAccount: id) },
                      completion: { _ in done(able.count, of: chosen.count, account.name) }, failure: { problem = $0.localizedDescription })
    }
    private func askToDelete(_ chosen: [Expense]) {
        let able: [Expense] = model.ledger.deletable(chosen)
        if able.isEmpty {
            problem = tr("这些账目已结算、报销或还有借款未清，请先撤销那些记录。", "These entries are settled, claimed back or lent and not yet repaid. Undo that first.", "Rekod ini telah diselesaikan, dituntut atau dipinjamkan dan belum dibayar. Batalkan itu dahulu.")
        } else { deleting = able }
    }
    private func delete(_ entries: [Expense]) {
        guard !model.isPreview else { return }
        Task {
            do { try await model.deleteExpenses(entries); selected = [] } catch { problem = error.localizedDescription }
        }
    }
    private func deletionTitle(_ count: Int) -> String {
        count == 1 ? tr("删除这笔账目？", "Delete this entry?", "Padam rekod ini?")
            : tr("删除 \(count) 笔账目？", LocalizedPhrase("Delete \(count) entries?"), "Padam \(count) rekod?")
    }
    private func actions(_ chosen: [Expense]) -> some View {
        let total: Int = chosen.reduce(0) { $0 + $1.cents }
        let asking = Binding<Bool>(get: { deleting != nil }, set: { if !$0 { deleting = nil } })
        return VStack(spacing: 12) {
            Text(chosen.isEmpty ? tr("点选要修改的账目", "Tap the entries you want to change", "Ketik rekod yang hendak diubah")
                 : tr("已选 \(chosen.count) 笔 · \(money(total))", LocalizedPhrase("\(chosen.count) selected · \(money(total))"), "\(chosen.count) dipilih · \(money(total))"))
                .font(.subheadline.weight(.semibold)).monospacedDigit()
                .foregroundStyle(chosen.isEmpty ? IslandTheme.quiet : Color.primary)
                .accessibilityIdentifier("select.count")
            QuickActionBar(inCard: true) {
                Menu {
                    ForEach(model.ledger.categoryNames, id: \.self) { name in
                        Button { move(chosen, toCategory: name) } label: { model.ledger.categoryChoice(name) }
                    }
                } label: { QuickActionLabel(title: tr("改分类", "Category", "Kategori"), symbol: "tag.fill", tint: IslandPalette.lagoon) }
                .accessibilityIdentifier("select.category")
                if !model.ledger.bankAccounts.isEmpty {
                    Menu {
                        ForEach(model.largestAccountsFirst) { account in
                            Button(account.name) { move(chosen, to: account) }
                        }
                    } label: { QuickActionLabel(title: tr("改账户", "Account", "Akaun"), symbol: "creditcard.fill", tint: IslandPalette.sky) }
                    .accessibilityIdentifier("select.account")
                }
                QuickActionButton(title: tr("删除", "Delete", "Padam"), symbol: "trash.fill", tint: IslandPalette.coral, identifier: "select.delete") { askToDelete(chosen) }
                    .confirmationDialog(deletionTitle(deleting?.count ?? 0), isPresented: asking, titleVisibility: .visible, presenting: deleting) { entries in
                        Button(tr("删除", "Delete", "Padam"), role: .destructive) { delete(entries) }
                        Button(tr("取消", "Cancel", "Batal"), role: .cancel) {}
                    } message: { entries in
                        let rest: Int = chosen.count - entries.count
                        let linked: String = tr("关联的分账、还款和退款也会删除，统计会同步更新。", "Linked splits, repayments and refunds will also be deleted. Totals will update.", "Pembahagian, bayaran orang lain dan bayaran balik berkaitan turut dipadam. Jumlah akan dikemas kini.")
                        Text(rest > 0 ? tr("另有 \(rest) 笔已结算或报销，会保留。", LocalizedPhrase("\(rest) more are settled or claimed back and stay."), "\(rest) lagi telah diselesaikan atau dituntut dan kekal.") + "\n" + linked : linked)
                    }
            }
            .disabled(chosen.isEmpty)
        }
        .padding(.horizontal, 12).padding(.top, 14).padding(.bottom, 12)
        .background(IslandTheme.card, in: RoundedRectangle(cornerRadius: YueJiShape.card, style: .continuous))
        .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 4)
    }
    var body: some View {
        let _ = uiLocale.identifier
        let entries: [Expense] = ids.compactMap { model.expense(id: $0) }
        let chosen: [Expense] = entries.filter { selected.contains($0.id) }
        let full: Bool = !entries.isEmpty && chosen.count == entries.count
        let working: Bool = model.isWorking(Self.workKey) || model.deletionInFlight
        let now = Date()
        NavigationStack {
            List {
                if entries.isEmpty {
                    IslandEmptyState(title: tr("没有账目可选", "No entries to choose", "Tiada rekod untuk dipilih"), mood: .sleepy)
                        .listRowBackground(Color.clear)
                }
                ForEach(days(entries)) { day in
                    Section {
                        ForEach(day.entries) { entry in
                            EntryTickRow(entry: entry, on: selected.contains(entry.id), timeOnly: true) { toggle(entry.id) }
                                .accessibilityIdentifier("select.entry")
                        }
                    } header: {
                        Text(ledgerDayTitle(day.id, today: now)).font(.subheadline.weight(.semibold)).foregroundStyle(IslandTheme.quiet).textCase(nil)
                    }
                }
            }
            .yuejiListSurface()
            .safeAreaInset(edge: .bottom, spacing: 0) { if !entries.isEmpty { actions(chosen) } }
            .disabled(working)
            .navigationTitle(tr("选择账目", "Select entries", "Pilih rekod"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(tr("关闭", "Close", "Tutup"), systemImage: "xmark") { dismiss() }
                }
                if !entries.isEmpty {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(full ? tr("全不选", "Select none", "Nyahpilih semua") : tr("全选", "Select all", "Pilih semua")) {
                            selected = full ? [] : Set(entries.map(\.id))
                            FeedbackHaptics.selection()
                        }
                        .accessibilityIdentifier("select.all")
                    }
                }
            }
            .alert(tr("无法更改", "Can't change these", "Tidak dapat mengubah"), isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
                Button("OK", role: .cancel) {}
            } message: { Text(problem ?? "") }
        }
        .yuejiSheetSurface()
        .ledgerFeedback(modal: true)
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
                Section(titled: tr("本月已记录消费", "Recorded spending this month", "Belanja direkod bulan ini")) {
                    Text(money(summary.personal)).font(.largeTitle.bold())
                    let difference = summary.personal - previous.personal
                    Text((difference >= 0 ? tr("比上月多花了 ", "More than last month: ", "Lebih daripada bulan lalu: ") : tr("比上月少花了 ", "Less than last month: ", "Kurang daripada bulan lalu: ")) + money(abs(difference)))
                    Text(tr("按已记录账目比较；本月未结束时不代表最终结果。", "Compares recorded entries; an unfinished month is not a final result.", "Membandingkan rekod; bulan belum tamat bukan hasil akhir.")).font(.caption).foregroundStyle(IslandTheme.quiet)
                    NavigationLink { LedgerStoryEntries(entries: summary.entries) } label: { Label(tr("查看这些账目", "View these entries", "Lihat rekod ini"), systemImage: "list.bullet") }
                }
                Section(titled: tr("钱花在哪里", "Where the money went", "Ke mana wang dibelanjakan")) {
                    ForEach(categories, id: \.self) { category in
                        NavigationLink {
                            LedgerStoryEntries(entries: summary.entries.filter { $0.personalAmount(category: category) != 0 })
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                LabeledContent(categoryLabel(category), value: money(summary.categoryTotals[category] ?? 0))
                                let delta = (summary.categoryTotals[category] ?? 0) - (previous.categoryTotals[category] ?? 0)
                                Text((delta >= 0 ? tr("比上月增加 ", "Increase from last month: ", "Peningkatan daripada bulan lalu: ") : tr("比上月减少 ", "Decrease from last month: ", "Penurunan daripada bulan lalu: ")) + money(abs(delta))).font(.caption).foregroundStyle(IslandTheme.quiet)
                            }
                        }
                    }
                }
                Section(titled: tr("固定支出", "Recurring spending", "Belanja berulang")) {
                    let fixed = summary.entries.filter { $0.recurringKey != nil || $0.renewalOf != nil }
                    NavigationLink { LedgerStoryEntries(entries: fixed) } label: {
                        LabeledContent(tr("已关联固定项目的消费", "Spending linked to recurring items", "Belanja dipautkan kepada item berulang"), value: money(fixed.reduce(0) { $0 + $1.personalSpending }))
                    }
                }
                Section(titled: tr("剩余预算", "Remaining budget", "Baki bajet")) {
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
            if entries.isEmpty { Text(tr("暂无记录", "No entries", "Tiada rekod")) }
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

