import SwiftUI
import PhotosUI
import UniformTypeIdentifiers
import UIKit

struct RepayTarget: Identifiable { var id: String { share.id }; let expense: Expense; let share: Share }

struct FriendsView: View {
    @Environment(\.locale) private var uiLocale
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @EnvironmentObject var model: LedgerModel
    /// Settled friends stand folded under the ones who are not.
    @State private var showingSettled = false
    @State private var adding = false
    @State private var showingPayment = false
    @State private var splitEntry: Expense?
    @State private var reminder: FriendReminder?
    @State private var settling: FriendBalance?
    /// The friend whose page is open.
    @State private var opened: String?
    @Namespace private var friendTransition
    @ScaledMetric(relativeTo: .largeTitle) private var totalSize: CGFloat = 44
    @AppStorage(FriendTools.dismissedSplitsKey) private var dismissedSplits = ""
    private var balances: [FriendBalance] { model.friends }
    /// Cached per ledger change, language and day; the preview ledger never shares the real one's figures.
    private var cacheTag: String { (model.isPreview ? "preview|" : "") + AppLanguage.localeID }
    private var oldestOwed: [String: Date] {
        DerivedCache.shared.value("friends.oldest|" + cacheTag, revision: model.ledgerRevision) { FriendTools.oldestOwed(model.ledger) }
    }
    private var dismissedIDs: [String] { dismissedSplits.split(separator: ",").map { String($0) } }
    private var suggestions: [Expense] {
        let key: String = "friends.split|" + cacheTag + "|" + dismissedSplits
        return DerivedCache.shared.value(key, revision: model.ledgerRevision) { FriendTools.splitSuggestions(model.ledger, dismissed: Set(dismissedIDs)) }
    }
    private var activity: [FriendActivity] {
        DerivedCache.shared.value("friends.activity|" + cacheTag, revision: model.ledgerRevision) { FriendTools.activity(model.ledger) }
    }
    private func overdueDays(_ friend: FriendBalance, oldest: [String: Date]) -> Int? {
        guard friend.owed > friend.payable, let date = oldest[friend.id] else { return nil }
        let days: Int = FriendTools.daysSince(date)
        return days >= FriendTools.overdueAfterDays ? days : nil
    }
    private func remind(_ friend: FriendBalance) {
        reminder = FriendReminder(text: FriendTools.reminder(model.ledger, friend: friend.id, name: friend.name, payTo: PaymentDetails.payTo))
    }
    private func dismissSuggestion(_ id: String) {
        var ids: [String] = dismissedIDs
        ids.append(id)
        dismissedSplits = ids.suffix(60).joined(separator: ",")
    }
    /// The largest amount first, so the list answers "who first" by itself; settled friends by name.
    private func friends(settled: Bool) -> [FriendBalance] {
        balances.filter { ($0.owed == 0 && $0.payable == 0) == settled }.sorted { (a: FriendBalance, b: FriendBalance) -> Bool in
            let left: Int = abs(a.owed - a.payable)
            let right: Int = abs(b.owed - b.payable)
            return left == right ? a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending : left > right
        }
    }
    /// The row opens the friend and the pill on it settles: two buttons, never one inside the other.
    private func row(_ friend: FriendBalance, settled: Bool, order: Int, oldest: [String: Date]) -> some View {
        Button { opened = friend.id } label: {
            HStack(spacing: 8) {
                FriendBalanceRow(friend: friend, overdueDays: overdueDays(friend, oldest: oldest), settles: !settled, order: order)
                RowChevron()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(ElegantPressStyle())
        .accessibilityIdentifier("friends.open")
        .rowAction { if !settled { SettleButton(name: friend.name) { settling = friend } } }
        .yuejiZoomSource(id: "friend|" + friend.id, namespace: friendTransition)
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            if !settled {
                Button { settling = friend } label: { Label(tr("结算", "Settle", "Selesaikan"), systemImage: "checkmark") }
                    .tint(IslandPalette.mint)
            }
        }
        .swipeActions(edge: .trailing) {
            if friend.owed > friend.payable {
                Button { remind(friend) } label: { Label(tr("提醒", "Remind", "Ingatkan"), systemImage: "bell") }
                    .tint(IslandPalette.lagoon)
            }
        }
        .contextMenu {
            if !settled {
                Button { settling = friend } label: { Label(tr("结算", "Settle", "Selesaikan"), systemImage: "checkmark") }
            }
            if friend.owed > friend.payable {
                Button { remind(friend) } label: { Label(tr("发送提醒", "Send a reminder", "Hantar peringatan"), systemImage: "bell") }
            }
        }
    }
    var body: some View {
        let _ = uiLocale.identifier
        let open: [FriendBalance] = friends(settled: false)
        let done: [FriendBalance] = friends(settled: true)
        NavigationStack {
            List {
                // What is still open, on the page itself like a balance (the kit's Mobile Banking).
                if !balances.isEmpty { Section {
                    let owed: Int = balances.reduce(0) { $0 + $1.owed }
                    let payable: Int = balances.reduce(0) { $0 + $1.payable }
                    // Nobody owes you anything: what you owe is the figure that matters.
                    let onlyPayable: Bool = owed == 0 && payable > 0
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(alignment: .center, spacing: 12) {
                            Text(onlyPayable ? tr("你还欠朋友", "You owe friends", "Anda berhutang kepada rakan")
                                 : tr("对方还欠你", "Friends owe you", "Rakan berhutang kepada anda"))
                                .font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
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
                        HeroAmount(cents: onlyPayable ? payable : owed, size: totalSize)
                            .minimumScaleFactor(0.5).lineLimit(1)
                            .accessibilityLabel(money(onlyPayable ? payable : owed))
                        if owed == 0 && payable == 0 {
                            Label(tr("都结清了", "All settled up", "Semua sudah selesai"), systemImage: "checkmark.circle.fill").labelStyle(.tight)
                                .font(.subheadline.weight(.medium)).foregroundStyle(IslandPalette.mint)
                        } else if payable > 0 && !onlyPayable {
                            Text(tr("你欠朋友：", "You owe friends: ", "Anda berhutang kepada rakan: ") + money(payable))
                                .font(.subheadline.weight(.medium)).foregroundStyle(IslandPalette.pumpkin)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .pageRow(top: 12, bottom: 12)
                }.listSectionSpacing(8) }
                if open.isEmpty {
                    IslandEmptyState(title: tr("目前没有待收款", "Nothing outstanding", "Tiada baki tertunggak"),
                                     message: tr("新增代垫，或到账本为已有付款开启分账。", "Add an advance, or split an existing payment in Ledger.", "Tambah pendahuluan, atau bahagi bayaran sedia ada dalam Lejar."),
                                     mood: .excited) {
                        Button(tr("新增代垫", "Add advance", "Tambah pendahuluan")) { adding = true }.yuejiActionButton()
                    }
                    .listRowBackground(Color.clear)
                }
                if !open.isEmpty || !done.isEmpty {
                    let oldest: [String: Date] = oldestOwed
                    Section {
                        ForEach(open) { friend in
                            row(friend, settled: false, order: open.firstIndex { $0.id == friend.id } ?? 0, oldest: oldest)
                        }
                        if !done.isEmpty {
                            DisclosureGroup(isExpanded: $showingSettled) {
                                ForEach(done) { friend in row(friend, settled: true, order: 0, oldest: oldest) }
                            } label: {
                                IslandRowLabel(title: tr("已结清", "Settled", "Selesai"), symbol: "checkmark", color: IslandPalette.mint, value: String(done.count))
                            }
                        }
                    }
                }
                let ideas: [Expense] = suggestions
                if !ideas.isEmpty {
                    Section {
                        ForEach(ideas) { entry in
                            SplitSuggestionRow(entry: entry, split: { splitEntry = entry }, dismiss: { dismissSuggestion(entry.id) })
                        }
                    } header: {
                        DashboardSectionHeader(title: tr("要分账吗？", "Split this?", "Bahagi ini?"))
                    }
                }
                let events: [FriendActivity] = activity
                if !events.isEmpty {
                    Section {
                        ForEach(events) { event in
                            NavigationLink { ExpenseDetailView(id: event.expenseID, embeddedInNavigation: true) } label: { FriendActivityRow(event: event) }
                        }
                    } header: {
                        DashboardSectionHeader(title: tr("最近动态", "Recent activity", "Aktiviti terkini"))
                    }
                }
                Section {
                    NavigationLink { FuelCalculatorView() } label: { IslandRowLabel(title: tr("行程分摊", "Split a trip", "Bahagi perjalanan"), symbol: "car.fill", color: IslandPalette.lagoon) }
                    NavigationLink { SplitHistoryView() } label: { IslandRowLabel(title: tr("全部分账记录", "All split entries", "Semua rekod pembahagian"), symbol: "list.bullet.rectangle.fill", color: IslandPalette.lavender) }
                    if model.ledger.tngNotices.contains(where: { notice in (notice.receiptParts ?? []).contains { $0.purpose == "credit" && notice.creditRemaining($0) > 0 } }) {
                        NavigationLink { ReceiptCreditList() } label: {
                            IslandRowLabel(title: tr("待退 / 可抵扣余额", "Credit to return or apply", "Baki untuk dipulang atau diguna"), symbol: "arrow.uturn.backward", color: IslandPalette.mint)
                        }
                    }
                }
            }.yuejiDashboardSurface(SkyHead(title: tr("分账", "Friends", "Rakan")))
                .navigationDestination(item: $opened) { id in
                    FriendDetailView(key: id).yuejiZoom(id: "friend|" + id, namespace: friendTransition)
                }
                .animation(reduceMotion ? nil : YueJiMotion.rows, value: open.map(\.id))
                .navigationTitle(tr("分账", "Friends", "Rakan")).navigationBarTitleDisplayMode(.large)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button { showingPayment = true } label: { Label(tr("我的收款码", "My payment QR", "QR bayaran saya"), systemImage: "qrcode") }
                            .accessibilityIdentifier("friends.paymentQR")
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { adding = true } label: { Label(tr("新增代垫", "Add advance", "Tambah pendahuluan"), systemImage: "plus") }
                    }
                }
                .sheet(isPresented: $adding) { ExpenseEditor(original: nil, startWithSplit: true) }
                .sheet(item: $splitEntry) { entry in ExpenseEditor(original: entry, startWithSplit: true) }
                .sheet(isPresented: $showingPayment) { PaymentQRView(amount: nil) }
                .sheet(item: $settling) { friend in
                    NavigationStack {
                        SettlementSelectionView(friend: friend.id)
                            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("取消", "Cancel", "Batal"), systemImage: "xmark") { settling = nil } } }
                    }
                    .environment(\.finishEntry, { settling = nil })
                    .ledgerFeedback(modal: true)
                }
                .sheet(item: $reminder) { item in ActivityShareSheet(items: [item.text]).presentationDetents([.medium, .large]) }
                .task(id: model.ledgerRevision) {
                    guard !model.isPreview else { return }
                    let owing: Set<String> = FriendFollowUp.owing(model.ledger)
                    await FriendFollowUp.prune(keeping: owing)
                }
        }
    }
}

/// A friend as Messages lists a conversation: avatar, name with the net amount beside it,
/// and one line saying who pays whom.
struct FriendBalanceRow: View {
    @Environment(\.locale) private var uiLocale
    let friend: FriendBalance
    /// Days the oldest amount has been waiting, once it counts as overdue.
    var overdueDays: Int? = nil
    /// Keeps the room under the amount for the button that settles.
    var settles = false
    /// Its place in the list, for the faces landing one after another.
    var order = 0
    @Environment(\.dynamicTypeSize) private var typeSize
    private var large: Bool { typeSize.isAccessibilitySize }
    private var columns: AnyLayout {
        large ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6)) : AnyLayout(HStackLayout(alignment: .center, spacing: 8))
    }
    private var net: Int { friend.owed - friend.payable }
    private var settled: Bool { friend.owed == 0 && friend.payable == 0 }
    private var netColor: Color { settled || net == 0 ? .secondary : (net > 0 ? IslandPalette.mint : IslandPalette.pumpkin) }
    private var status: String {
        if settled { return tr("已结清", "Settled", "Selesai") }
        if friend.owed > 0 && friend.payable > 0 {
            if net == 0 { return tr("双方欠款相同 · 可抵扣结清", "Equal debts · ready to offset", "Hutang sama · sedia ditolak") }
            return FriendWords.owes(net) + tr(" · 净额", " · net", " · bersih")
        }
        return FriendWords.owes(net)
    }
    var body: some View {
        let _ = uiLocale.identifier
        HStack(spacing: 12) {
            IslandAvatar(name: friend.name, settled: settled)
                .modifier(IconArrival(entrance: .friends, order: order))
                .accessibilityHidden(true)
            columns {
                VStack(alignment: .leading, spacing: 3) {
                    Text(friend.name).font(.headline).lineLimit(1)
                    Text(status).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                    if let overdueDays { OverdueChip(days: overdueDays) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                // The amount and what to do about it, one above the other.
                VStack(alignment: large ? .leading : .trailing, spacing: 6) {
                    AnimatedMoney(cents: abs(net)).font(.headline).foregroundStyle(netColor)
                    if settles { SettlePill().rowActionSpot() }
                }
            }
            .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
        }.padding(.vertical, 4)
    }
}

/// A friend within something else, such as one payment or one trip: who, how it stands between you, and how much.
struct FriendLineRow: View {
    let name: String
    let status: String
    let cents: Int
    let color: Color
    var settled = false
    @Environment(\.dynamicTypeSize) private var typeSize
    private var large: Bool { typeSize.isAccessibilitySize }
    private var columns: AnyLayout {
        large ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6)) : AnyLayout(HStackLayout(alignment: .center, spacing: 8))
    }
    var body: some View {
        HStack(spacing: 12) {
            IslandAvatar(name: name, settled: settled).accessibilityHidden(true)
            columns {
                VStack(alignment: .leading, spacing: 3) {
                    Text(name).font(.body.weight(.semibold)).lineLimit(large ? nil : 2)
                    Text(status).font(.footnote).foregroundStyle(.secondary).monospacedDigit()
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                AnimatedMoney(cents: cents).font(.body.weight(.semibold)).foregroundStyle(color)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
        }
        .padding(.vertical, 5)
        .accessibilityElement(children: .combine)
    }
}

/// The one thing a row is for, said on a small pill at its end.
struct RowPill: View {
    let title: String
    var tint: Color = IslandTheme.accent
    @Environment(\.isEnabled) private var enabled
    @Environment(\.dynamicTypeSize) private var typeSize
    var body: some View {
        let ink: Color = enabled ? tint : Color.secondary
        Text(title).font(.footnote.weight(.semibold)).foregroundStyle(ink)
            .lineLimit(typeSize.isAccessibilitySize ? 2 : 1).multilineTextAlignment(.center)
            .padding(.horizontal, 12).padding(.vertical, 5)
            .background(ink.opacity(enabled ? 0.13 : 0.08), in: Capsule())
    }
    /// Easier to hit than it looks.
    var target: some View { fingerRoom(12, 9) }
}
/// Such a pill to press: Settle, Restore, Look up. Every small action at a row's end is one, so they all look, press
/// and reach alike; red where something is taken back.
struct RowPillButton: View {
    let title: String
    var role: ButtonRole? = nil
    let action: () -> Void
    var body: some View {
        Button(role: role) {
            FeedbackHaptics.selection()
            // What it takes away leaves the list softly, the same everywhere.
            withAnimation(ElegantMotion.allowed(YueJiMotion.rows)) { action() }
        } label: {
            RowPill(title: title, tint: role == .destructive ? IslandPalette.coral : IslandTheme.accent).target
        }
        .buttonStyle(TilePressStyle())
    }
}
/// "Not this one", beside what can be done with something the app suggests.
struct RowCross: View {
    let label: String
    let action: () -> Void
    var body: some View {
        Button {
            FeedbackHaptics.selection()
            withAnimation(ElegantMotion.allowed(YueJiMotion.rows)) { action() }
        } label: {
            // In line with the arrows of other rows. The gap to the pill belongs to both by halves, so a tap that just
            // misses the pill never puts the suggestion away.
            Image(systemName: "xmark").font(.footnote.weight(.semibold)).foregroundStyle(Color.secondary)
                .frame(width: 24, height: 22, alignment: .trailing)
                .fingerRoom(EdgeInsets(top: 11, leading: 5, bottom: 11, trailing: 15))
        }
        .buttonStyle(TilePressStyle())
        .accessibilityLabel(label)
    }
}
/// Something the app suggests: what it is, a pill that takes it and a cross that puts it away. At the largest text the
/// two stand under the words instead of squeezing them.
struct SuggestionRow<Words: View>: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let yes: String
    /// The pill for VoiceOver, with what it is about.
    let yesLabel: String
    let no: String
    let accept: () -> Void
    let dismiss: () -> Void
    @ViewBuilder let words: () -> Words
    var body: some View {
        let layout: AnyLayout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
        layout {
            words().frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 12) {
                RowPillButton(title: yes, action: accept).accessibilityLabel(yesLabel)
                RowCross(label: no, action: dismiss)
            }
            .fixedSize()
        }
        .accessibilityElement(children: .contain)
    }
}
/// Settling is what most people open this page for, so it stands in the row instead of behind a swipe.
private struct SettlePill: View {
    var body: some View { RowPill(title: tr("结算", "Settle", "Selesaikan")) }
}
private struct SettleButton: View {
    let name: String
    let action: () -> Void
    var body: some View {
        RowPillButton(title: tr("结算", "Settle", "Selesaikan"), action: action)
        .accessibilityLabel(tr("和 \(name) 结算", LocalizedPhrase("Settle with \(name)"), "Selesaikan dengan \(name)"))
        .accessibilityIdentifier("friends.settle")
    }
}

/// How long the oldest amount has been waiting, once that is long enough to ask about.
struct OverdueChip: View {
    let days: Int
    var body: some View {
        Label(tr("已等 \(days) 天", LocalizedPhrase("Waiting \(days) days"), "Menunggu \(days) hari"), systemImage: "clock.badge.exclamationmark").labelStyle(.tight)
            .font(.caption.weight(.semibold)).foregroundStyle(IslandPalette.pumpkin)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(Capsule().fill(IslandPalette.pumpkin.opacity(0.14)))
    }
}

enum FriendWords {
    /// Who owes whom, beside a name or an amount that already says the rest.
    static func owes(_ cents: Int) -> String {
        if cents > 0 { return tr("欠你", "Owes you", "Berhutang kepada anda") }
        if cents < 0 { return tr("你欠对方", "You owe", "Anda berhutang") }
        return tr("已结清", "Settled", "Selesai")
    }
}

/// A message to hand to the share sheet, built only when the person asks for it.
struct FriendReminder: Identifiable {
    let id = UUID()
    let text: String
}

/// A recent payment that looks shared: split it, or say it wasn't.
struct SplitSuggestionRow: View {
    @Environment(\.locale) private var uiLocale
    @EnvironmentObject private var model: LedgerModel
    let entry: Expense
    let split: () -> Void
    let dismiss: () -> Void
    var body: some View {
        let _ = uiLocale.identifier
        SuggestionRow(yes: tr("分账", "Split", "Bahagi"),
                      yesLabel: tr("分账：\(entry.displayName)", LocalizedPhrase("Split \(entry.displayName)"), "Bahagi \(entry.displayName)"),
                      no: tr("不是分账", "Not shared", "Tidak dikongsi"), accept: split, dismiss: dismiss) {
            HStack(spacing: 12) {
                IslandIconTile(symbol: model.ledger.categorySymbol(entry.category), color: model.ledger.categoryTint(entry.category)).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(entry.displayName).font(.headline).lineLimit(1).minimumScaleFactor(0.8)
                    Text(money(entry.cents) + " · " + recordDay(entry.date)).font(.footnote).foregroundStyle(.secondary).monospacedDigit()
                }
                .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
            }
        }
        .padding(.vertical, 2)
    }
}

/// One line of the Friends tab's recent activity.
struct FriendActivityRow: View {
    @Environment(\.locale) private var uiLocale
    let event: FriendActivity
    private var symbol: String {
        switch event.kind {
        case .split: return "person.2.fill"
        case .repaid: return "arrow.down.left"
        case .friendPaid: return "arrow.up.right"
        }
    }
    private var color: Color {
        switch event.kind {
        case .split: return IslandPalette.lavender
        case .repaid: return IslandPalette.mint
        case .friendPaid: return IslandPalette.pumpkin
        }
    }
    var body: some View {
        let _ = uiLocale.identifier
        RecordRow(symbol: symbol, color: color, title: event.title) {
            Text(money(event.cents)).foregroundStyle(event.kind == .repaid ? IslandPalette.mint : Color.primary)
        } details: {
            Text(event.detail + " · " + recordDay(event.date)).font(.footnote).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

extension PaymentDetails {
    /// A picked QR image, scaled down and compressed enough for backups while staying easy to scan.
    static func prepared(_ image: UIImage) -> Data? {
        let longest: CGFloat = max(image.size.width, image.size.height)
        guard longest > 0 else { return nil }
        let scale: CGFloat = min(1, 1600 / longest)
        let size = CGSize(width: (image.size.width * scale).rounded(), height: (image.size.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let resized: UIImage = UIGraphicsImageRenderer(size: size, format: format).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        guard let data = resized.jpegData(compressionQuality: 0.85), data.count <= 3_000_000 else { return nil }
        return data
    }
    static func qrImage() -> UIImage? { qrData().flatMap { UIImage(data: $0) } }
}

/// The person's DuitNow QR, big enough for a friend to scan from across the table.
struct PaymentQRView: View {
    @Environment(\.locale) private var uiLocale
    @Environment(\.dismiss) private var dismiss
    /// What the friend owes, shown under the code.
    let amount: Int?
    @ScaledMetric(relativeTo: .largeTitle) private var amountSize: CGFloat = 44
    @AppStorage(PaymentDetails.payToKey) private var payTo = ""
    @State private var qr: UIImage? = PaymentDetails.qrImage()
    @State private var editing = false
    var body: some View {
        let _ = uiLocale.identifier
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if let qr {
                        Image(uiImage: qr).resizable().scaledToFit()
                            .frame(maxWidth: 420)
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .accessibilityLabel(tr("我的 DuitNow 二维码", "My DuitNow QR", "QR DuitNow saya"))
                    } else {
                        IslandEmptyState(title: tr("还没有收款二维码", "No payment QR yet", "Belum ada QR bayaran"),
                                         message: tr("在银行 app 里保存收款二维码，再加到这里，朋友就能直接扫码还钱。", "Save your receive-money QR from your bank app, then add it here so friends can scan to pay you back.", "Simpan QR terima wang daripada aplikasi bank, kemudian tambah di sini supaya rakan boleh imbas untuk bayar balik."), symbol: "qrcode") {
                            Button(tr("添加二维码", "Add QR", "Tambah QR")) { editing = true }.yuejiActionButton()
                        }
                    }
                    if let amount, amount > 0 {
                        HeroAmount(cents: amount, size: amountSize).minimumScaleFactor(0.5).lineLimit(1)
                            .accessibilityLabel(money(amount))
                    }
                    if !payTo.isEmpty {
                        Text(payTo).font(.body).multilineTextAlignment(.center).textSelection(.enabled)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding()
            }
            .yuejiPageSurface()
            .navigationTitle(tr("扫码还款", "Scan to pay me", "Imbas untuk bayar")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(tr("完成", "Done", "Selesai"), systemImage: "xmark") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(tr("编辑", "Edit", "Sunting"), systemImage: "pencil") { editing = true }
                }
            }
            .sheet(isPresented: $editing, onDismiss: { qr = PaymentDetails.qrImage() }) { PaymentDetailsView() }
        }
    }
}

/// Where the person keeps their DuitNow QR and transfer details for friends.
struct PaymentDetailsView: View {
    @Environment(\.locale) private var uiLocale
    @Environment(\.dismiss) private var dismiss
    @AppStorage(PaymentDetails.payToKey) private var payTo = ""
    @State private var qr: UIImage? = PaymentDetails.qrImage()
    @State private var photo: PhotosPickerItem?
    @State private var failed = false
    var body: some View {
        let _ = uiLocale.identifier
        NavigationStack {
            Form {
                Section {
                    if let qr {
                        Image(uiImage: qr).resizable().scaledToFit()
                            .frame(maxWidth: .infinity, maxHeight: 320)
                            .accessibilityLabel(tr("我的 DuitNow 二维码", "My DuitNow QR", "QR DuitNow saya"))
                    }
                    PhotosPicker(selection: $photo, matching: .images) {
                        IslandRowLabel(title: qr == nil ? tr("选择二维码图片", "Choose QR image", "Pilih imej QR") : tr("更换图片", "Replace image", "Tukar imej"), symbol: "photo.fill", color: IslandPalette.sky)
                    }
                    if qr != nil {
                        Button(role: .destructive) {
                            PaymentDetails.saveQR(nil)
                            qr = nil
                        } label: { Text(tr("移除二维码", "Remove QR", "Buang QR")) }
                    }
                } header: {
                    Text(tr("DuitNow 二维码", "DuitNow QR", "QR DuitNow"))
                } footer: {
                    FootNote(tr("在银行 app 里打开收款二维码并截图，再在这里选择。", "Open your receive-money QR in your bank app, take a screenshot, then choose it here.", "Buka QR terima wang dalam aplikasi bank, ambil tangkapan skrin, kemudian pilih di sini."))
                }
                Section {
                    TextField(tr("例如 DuitNow 手机号码或银行户口", "e.g. DuitNow phone number or bank account", "cth. nombor telefon DuitNow atau akaun bank"), text: $payTo, axis: .vertical)
                        .lineLimit(1...3)
                } header: {
                    Text(tr("转账资料", "Transfer details", "Butiran pindahan"))
                } footer: {
                    FootNote(tr("会加在还款提醒的末尾。只保存在这部 iPhone 和你的备份里。", "Added to the end of reminders. Kept on this iPhone and in your backups only.", "Ditambah di hujung peringatan. Disimpan pada iPhone ini dan sandaran anda sahaja."))
                }
            }
            .yuejiListSurface().yuejiSheetSurface()
            .navigationTitle(tr("我的收款资料", "My payment details", "Butiran bayaran saya"))
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("完成", "Done", "Selesai"), systemImage: "xmark") { dismiss() } } }
            .onChange(of: payTo) { _, value in
                if value.count > 300 { payTo = String(value.prefix(300)) }
            }
            .onChange(of: photo) { _, item in
                guard let item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data), let saved = PaymentDetails.prepared(image) {
                        PaymentDetails.saveQR(saved)
                        qr = UIImage(data: saved)
                    } else {
                        failed = true
                    }
                    photo = nil
                }
            }
            .alert(tr("无法使用这张图片", "Unable to use this image", "Tidak dapat menggunakan imej ini"), isPresented: $failed) {
                Button("OK", role: .cancel) {}
            }
        }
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
                Section {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(balance < 0 ? tr("退回金额", "Amount returned", "Amaun dipulangkan") : tr("收到金额", "Amount received", "Amaun diterima"))
                            .font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                        EntryAmountRow(amount: amount, currency: "MYR") {
                            TextField("0.00", text: $amount).keyboardType(.decimalPad)
                                .accessibilityLabel(tr("金额", "Amount", "Amaun"))
                        }
                    }
                    .amountMoon(AmountCompany(saving: saving))
                    .pageRow(top: 12, bottom: 12)
                }.listSectionSpacing(8)
                Section {
                    LabeledContent(target.share.name, value: FriendWords.owes(balance) + " " + money(abs(balance)))
                    LabeledContent(tr("账目", "Expense", "Belanja"), value: target.expense.displayName)
                    DatePicker(tr("还款日期", "Repayment date", "Tarikh bayaran balik"), selection: $date, displayedComponents: .date)
                } footer: {
                    FootNote(tr("还款只减少欠款，不重复计作收入。", "Repayments reduce debt and are not counted as new income.", "Bayaran balik mengurangkan hutang dan bukan pendapatan baharu."))
                }
            }.yuejiListSurface().numberPadBar().entryFormSpacing().navigationTitle(tr("记录还款", "Repayment", "Bayaran balik")).navigationBarTitleDisplayMode(.inline).yuejiSheetSurface()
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
                    let name: String = capturedTarget.share.name
                    model.showSaved(detail: SavedWords.friend(model.friends.first { $0.id == friendKey(name) }, name: name)); dismiss()
                } catch { self.error = error.localizedDescription }
            }
        } catch { self.error = error.localizedDescription }
    }
}
