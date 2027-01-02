import SwiftUI
import UniformTypeIdentifiers
import MapKit
import UserNotifications
import UIKit
import Vision
import VisionKit
#if canImport(FoundationModels)
import FoundationModels
#endif
import CoreImage
import PhotosUI
import CryptoKit

func tngStatus(_ notice: TNGNotice) -> String {
    if let parts = notice.receiptParts {
        if parts.count == 1, parts[0].purpose == "credit" {
            let person: String = parts[0].person
            if notice.creditRemaining(parts[0]) == 0 { return tr("\(person) 的钱 · 已转交", LocalizedPhrase("\(person)'s money · passed on"), "Wang \(person) · sudah diserahkan") }
            return tr("替 \(person) 保管 · 不算收入", LocalizedPhrase("Held for \(person) · not income"), "Dipegang untuk \(person) · bukan pendapatan")
        }
        let count: Int = parts.count
        return tr("已分成 \(count) 份", LocalizedPhrase("Split into \(count)"), "Dibahagi kepada \(count)")
    }
    if notice.status == "creditReturn" { return tr("已转给对方 · 不计消费", "Passed on · not spending", "Diserahkan · bukan belanja") }
    if notice.settlementID != nil { return tr("已关联结算 · 不计消费或收入", "Settlement · no spending or income", "Penyelesaian · bukan belanja atau pendapatan") }
    if notice.resolution == "refund" { return tr("已关联退款", "Refund linked", "Bayaran balik dipautkan") }
    if notice.resolution == "ownTransfer" { return tr("账户转账 / 充值 · 不计收支", "Account transfer / top-up · excluded", "Pindahan akaun / tambah nilai · dikecualikan") }
    if notice.resolution == "duplicate" { return tr("已合并重复通知", "Duplicate notices merged", "Notifikasi pendua digabungkan") }
    switch notice.status {
    case "recorded": return tr("已记消费", "Expense recorded", "Belanja direkod")
    case "repayment": return tr("已确认为对方还款", "Confirmed repayment", "Bayaran balik disahkan")
    case "income": return tr("其他收入", "Other income", "Pendapatan lain")
    case "ownTransfer": return tr("自己账户转入", "Own-account transfer", "Pindahan akaun sendiri")
    case "transfer": return tr("转账 · 不计消费", "Transfer · excluded", "Pindahan · dikecualikan")
    case "ignored": return tr("已排除消费", "Excluded", "Dikecualikan")
    default: return notice.possibleDuplicate ? tr("疑似重复 · 待确认", "Possible duplicate · review", "Mungkin pendua · semak") : tr("待确认", "Needs review", "Perlu semakan")
    }
}

struct FilteredNotificationsView: View {
    @EnvironmentObject private var model: LedgerModel
    var body: some View {
        List {
            ForEach(model.ledger.filteredNotifications.reversed()) { item in
                NavigationLink {
                    FilteredNotificationDetail(item: item)
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.title.isEmpty ? sourceLabel(item.provider) : item.title).lineLimit(1)
                        Text(item.body).font(.caption).foregroundStyle(IslandTheme.quiet).lineLimit(2)
                    }
                }
            }
            if model.ledger.filteredNotifications.isEmpty {
                Text(tr("暂无已过滤通知", "No filtered notifications", "Tiada notifikasi ditapis"))
            }
        }.yuejiListSurface().navigationTitle(tr("已过滤", "Filtered", "Ditapis"))
            .navigationBarTitleDisplayMode(.inline)
    }
}

private struct FilteredNotificationDetail: View {
    @EnvironmentObject private var model: LedgerModel
    @Environment(\.dismiss) private var dismiss
    let item: FilteredNotification
    @State private var error: String?
    var body: some View {
        Form {
            Section {
                Text(item.body).textSelection(.enabled)
                Text(sourceLabel(item.provider) + " · " + dateLabel(item.date, time: true)).font(.caption).foregroundStyle(IslandTheme.quiet)
            }
            Button(tr("这是真实交易，恢复待核对", "Real transaction: restore for review", "Transaksi sebenar: pulihkan untuk semakan")) {
                model.perform(key: "filtered-" + item.id, action: { [item] (ledger: inout Ledger) throws -> Void in
                    try ledger.restoreFilteredNotification(id: item.id)
                }, completion: { _ in dismiss() }, failure: { error = $0.localizedDescription })
            }.disabled(model.isWorking("filtered-" + item.id))
        }.yuejiListSurface().navigationTitle(tr("已过滤", "Filtered", "Ditapis"))
            .navigationBarTitleDisplayMode(.inline)
            .alert(tr("无法处理", "Unable to process", "Tidak dapat diproses"), isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("OK") {}
            } message: { Text(error ?? "") }
    }
}

struct TNGInboxView: View {
    @Environment(\.locale) private var uiLocale
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @EnvironmentObject var model: LedgerModel
    @State var pendingOnly = true
    @State var reviewFilter: BookkeepingReviewFilter = .all
    @State private var deletingNotice: TNGNotice?
    @State private var clearing = false
    @State private var reviewing: BookkeepingReviewItem?
    @State private var lastReviewedID: String?
    @State private var continueReview = false
    var body: some View {
        let _ = uiLocale.identifier
        List {
            Section {
                ChipPicker(title: tr("显示", "Show", "Papar"), selection: $pendingOnly,
                           choices: [(true, tr("待处理", "Needs attention", "Perlu tindakan")), (false, tr("全部记录", "All records", "Semua rekod"))])
                    .pageRow(top: 3, bottom: 3)
                if pendingOnly && model.readIndex.reviewItems.count > 1 {
                    Button { reviewOneByOne() } label: {
                        Label(tr("连续核对", "Review one by one", "Semak satu demi satu"), systemImage: "rectangle.stack").labelStyle(.tight)
                            .frame(maxWidth: .infinity)
                    }
                    .yuejiActionButton()
                    .accessibilityIdentifier("review.oneByOne")
                    .pageRow(top: 6, bottom: 3)
                }
            }.listSectionSpacing(12)
            if pendingOnly {
                Section {
                ForEach(model.readIndex.reviewItems.filter { reviewFilter == .all || $0.reason == reviewFilter }) { item in
                    NavigationLink {
                        BookkeepingReviewDestination(item: item)
                    } label: { BookkeepingReviewRow(item: item, ignores: true) }
                    // Grey: answering is what the row is for, and that is a tap on it.
                    .rowAction { RowPillButton(title: BookkeepingReviewRow.ignore, tint: IslandTheme.quiet) { dismiss(item) } }
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button { dismiss(item) } label: {
                            Label(tr("忽略", "Ignore", "Abaikan"), systemImage: "eye.slash")
                        }.tint(.gray)
                    }
                    .accessibilityAction(named: tr("忽略", "Ignore", "Abaikan")) { dismiss(item) }
                    .transition(reduceMotion || !ElegantMotion.enabled ? .identity : .opacity.combined(with: .offset(y: 6)))
                }
                } header: {
                    if !model.readIndex.reviewItems.isEmpty { reviewHeader }
                } footer: {
                    if !model.readIndex.reviewItems.isEmpty {
                        Text(tr("忽略只会收起提醒，不更改账目或余额。", "Ignore only puts the reminder away. Entries and balances stay unchanged.", "Abaikan hanya menyimpan peringatan. Rekod dan baki tidak berubah.")).foregroundStyle(IslandTheme.quiet)
                    }
                }
                .animation(reduceMotion || !ElegantMotion.enabled ? nil : YueJiMotion.rows,
                           value: model.readIndex.reviewItems.filter { reviewFilter == .all || $0.reason == reviewFilter }.map(\.id))
            } else {
            ForEach(model.readIndex.notices) { item in
                NavigationLink { NoticePage(id: item.id) } label: {
                    TNGTimelineRow(notice: item)
                }
                    .modifier(AutomaticRecordDeleteActions(notice: item, asked: $deletingNotice))
            }
            }
            if pendingOnly && model.readIndex.reviewItems.isEmpty {
                IslandEmptyState(title: tr("暂无待处理", "Nothing to review", "Tiada untuk disemak"),
                                 message: tr("需要你确认的银行通知会出现在这里。", "Bank notices that need an answer from you appear here.", "Notifikasi bank yang perlukan jawapan anda muncul di sini."), mood: .excited)
                    .listRowBackground(Color.clear)
            } else if pendingOnly && reviewFilter != .all && !model.readIndex.reviewItems.contains(where: { $0.reason == reviewFilter }) {
                Button(tr("此项已处理，查看其他待办", "Nothing in this group. View other tasks", "Tiada dalam kumpulan ini. Lihat tugas lain")) { reviewFilter = .all }
            } else if model.ledger.tngNotices.isEmpty { Text(tr("等待快捷指令传入银行或 TNG 通知。", "Waiting for bank or TNG notifications from Shortcuts.", "Menunggu notifikasi TNG daripada Pintasan.")) }

        }.yuejiListSurface().navigationTitle(tr("待处理与通知", "Review & notifications", "Semakan & notifikasi")).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    NavigationLink { IgnoredBookkeepingView() } label: { Label(tr("已忽略的待办", "Ignored reminders", "Peringatan diabaikan"), systemImage: "eye.slash") }
                    NavigationLink { DuplicateReviewView() } label: { Label(tr("检查重复账目", "Review possible duplicates", "Semak rekod pendua"), systemImage: "doc.on.doc") }
                    Button(tr("重新检查漏记与重复", "Recheck accounts and duplicates", "Semak semula akaun dan pendua")) {
                        model.perform(key: "bookkeeping-audit", action: { try $0.auditAutomaticBookkeeping() }, completion: { count in
                            model.showSaved(message: tr("检查完成 · 待处理 ", "Checked · items to review: ", "Disemak · item untuk semakan: ") + String(count), moment: .ready)
                        })
                    }.disabled(model.isWorking("bookkeeping-audit"))
                    NavigationLink { TNGSetupView() } label: { Label(tr("设置", "Settings", "Tetapan"), systemImage: "gearshape") }
                    NavigationLink { FilteredNotificationsView() } label: { Label(tr("已过滤", "Filtered", "Ditapis"), systemImage: "line.3.horizontal.decrease.circle") }
                    NavigationLink {
                        Form {
            Section(titled: tr("收款概览 · 全部月份", "Incoming summary · all months", "Ringkasan wang masuk · semua bulan")) {
                LabeledContent(tr("待确认收款", "Incoming to review", "Wang masuk untuk semakan"), value: String(model.readIndex.incomingReviewCount))
                LabeledContent(tr("已确认其他收入", "Confirmed other income", "Pendapatan lain disahkan"), value: money(model.readIndex.confirmedIncome))
            }
            Section {} footer: {
                Text(tr("确认的收入保存在这里，不抵扣消费；只有你选择时才会加入预算。对方还款不算收入。", "Confirmed income is kept here without reducing spending. It goes into a budget only when you choose. Repayments are not income.", "Pendapatan disahkan disimpan di sini tanpa mengurangkan belanja. Ia masuk ke bajet hanya apabila anda pilih. Bayaran balik bukan pendapatan.")).foregroundStyle(IslandTheme.quiet)
            }
                        }.yuejiListSurface().navigationTitle(tr("收款汇总", "Incoming summary", "Ringkasan wang masuk"))
                    } label: { Label(tr("收款汇总", "Incoming summary", "Ringkasan wang masuk"), systemImage: "chart.bar") }
            Button(tr("清理已处理通知", "Clear processed notices", "Kosongkan notifikasi selesai"), role: .destructive) { clearing = true }
                } label: { Image(systemName: "ellipsis") }
                .accessibilityLabel(tr("更多", "More", "Lagi"))
            } }
            .sheet(item: $reviewing, onDismiss: {
                guard continueReview, let id = lastReviewedID,
                      !model.readIndex.reviewItems.contains(where: { $0.id == id }),
                      let next = model.readIndex.reviewItems.first else { continueReview = false; return }
                lastReviewedID = next.id; reviewing = next
            }) { item in
                NavigationStack {
                    BookkeepingReviewDestination(item: item)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button(tr("稍后继续", "Continue later", "Sambung kemudian")) { continueReview = false; reviewing = nil }
                            }
                            ToolbarItem(placement: .primaryAction) {
                                Button(tr("忽略", "Ignore", "Abaikan")) {
                                    model.perform(key: "review-dismiss-" + item.id, postRecurring: false, action: { ledger in
                                        try ledger.setReviewDismissed(id: item.id, dismissed: true)
                                    }, completion: { _ in reviewing = nil })
                                }.disabled(model.isWorking("review-dismiss-" + item.id))
                            }
                        }
                }.ledgerFeedback(modal: true)
            }
            .confirmationDialog(tr("清理已入账或已排除的通知原文？账本消费不删除；转账、待确认及已关联退款／充值保留。清理后无法用旧原文识别重复，请先导出备份。", "Clear recorded/excluded notices? Expenses stay; transfers, pending notices and linked refunds/top-ups remain. Old texts will no longer help detect duplicates. Export a backup first.", "Kosongkan notifikasi direkod/dikecualikan? Belanja kekal; pindahan dan semakan disimpan. Teks lama tidak lagi mengesan pendua. Eksport sandaran dahulu."), isPresented: $clearing, titleVisibility: .visible) {
                Button(tr("确认清理", "Clear", "Kosongkan"), role: .destructive) { model.change { $0.tngNotices.removeAll { $0.resolution == nil && ($0.status == "recorded" || $0.status == "ignored") } } }
            }
    }
    /// How many are waiting, and which kind to show when there is more than one kind.
    private var reviewHeader: some View {
        let items: [BookkeepingReviewItem] = model.readIndex.reviewItems
        let kinds: [BookkeepingReviewFilter] = BookkeepingReviewFilter.allCases.filter { kind in kind == .all || kind == reviewFilter || items.contains { $0.reason == kind } }
        return HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(tr("\(items.count) 笔需要你确认", LocalizedPhrase("\(items.count) entries need your review"), "\(items.count) rekod perlukan semakan anda")).foregroundStyle(IslandTheme.quiet)
            Spacer(minLength: 0)
            if kinds.count > 2 {
                Picker(tr("处理事项", "Review task", "Tugas semakan"), selection: $reviewFilter) {
                    ForEach(kinds, id: \.self) { kind in Text(kind.title).tag(kind) }
                }
                .pickerStyle(.menu).labelsHidden().font(.subheadline).textCase(nil)
                .accessibilityIdentifier("review.filter")
            }
        }
    }
    private func reviewOneByOne() {
        guard let first = model.readIndex.reviewItems.first else { return }
        continueReview = true; lastReviewedID = first.id; reviewing = first
    }
    private func dismiss(_ item: BookkeepingReviewItem) {
        model.perform(key: "review-dismiss-" + item.id, postRecurring: false, action: { ledger in
            try ledger.setReviewDismissed(id: item.id, dismissed: true)
        }, completion: { _ in model.showSaved(message: tr("已忽略，可从更多菜单恢复。", "Ignored. Restore from the More menu.", "Diabaikan. Pulihkan melalui menu Lagi."), moment: .removed) })
    }
}

/// The page that asks what a waiting entry needs.
struct BookkeepingReviewDestination: View {
    let item: BookkeepingReviewItem
    var body: some View {
        switch item.record {
        case .expense(let entry): ExpenseDetailView(id: entry.id, embeddedInNavigation: true)
        case .notice(let notice): NoticePage(id: notice.id)
        }
    }
}

private struct IgnoredBookkeepingView: View {
    @EnvironmentObject private var model: LedgerModel
    var body: some View {
        let items = BookkeepingReviewItem.items(in: model.ledger, includingDismissed: true).filter { $0.isDismissed(in: model.ledger) }
        List {
            if items.isEmpty { Text(tr("没有已忽略的待办", "No ignored reminders", "Tiada peringatan diabaikan")).foregroundStyle(IslandTheme.quiet) }
            ForEach(items) { item in
                HStack {
                    NavigationLink { BookkeepingReviewDestination(item: item) } label: { BookkeepingReviewRow(item: item) }
                    Button(tr("恢复", "Restore", "Pulihkan")) {
                        model.perform(key: "review-restore-" + item.id, postRecurring: false, action: { ledger in
                            try ledger.setReviewDismissed(id: item.id, dismissed: false)
                        })
                    }.buttonStyle(.borderless)
                    .disabled(model.isWorking("review-restore-" + item.id))
                }
            }
        }.yuejiListSurface().navigationTitle(tr("已忽略的待办", "Ignored reminders", "Peringatan diabaikan")).navigationBarTitleDisplayMode(.inline)
    }
}

struct NoticeAccountSection: View {
    @EnvironmentObject private var model: LedgerModel
    let notice: TNGNotice
    var body: some View {
        if (notice.status != "ignored" && notice.resolution == nil) || notice.resolution == "refund" {
            Section {
                BankAccountPicker(selection: Binding(get: {
                    if notice.resolution == "refund", let entryID = notice.relatedRecordID, let entry = model.expense(id: entryID),
                       let refund = entry.refunds?.first(where: { $0.id == notice.relatedRefundID }) { return entry.refundAccountID(refund) }
                    if let id = notice.expenseID, let entry = model.expense(id: id) { return entry.bankAccountID }
                    return model.notice(id: notice.id)?.bankAccountID
                }, set: { accountID in
                    model.perform(key: "notice-account-" + notice.id, action: { [notice] ledger in
                        try ledger.assignNoticeAccount(id: notice.id, accountID: accountID)
                        ledger.rememberCard(of: notice, accountID: accountID)
                    })
                }), side: notice.kind == "incoming" ? .into : (notice.kind == "payment" ? .from : .either))
                .accessibilityIdentifier("notice.account")
                .disabled(model.isWorking("notice-account-" + notice.id))
                if notice.provider == "Grab Card", notice.bankAccountID == nil {
                    Text(tr("请选择 Grab 实际扣款的银行卡。", "Choose the bank card charged by Grab.", "Pilih kad bank yang dicaj oleh Grab.") + (notice.accountSuffix.map { " · " + $0 } ?? ""))
                        .font(.caption).foregroundStyle(IslandTheme.quiet)
                } else if let card = notice.cardSuffix, model.notice(id: notice.id)?.bankAccountID == nil {
                    Text(tr("选一次，以后 •••• \(card) 这张卡都会归到这个账户。", LocalizedPhrase("Choose it once. Card •••• \(card) goes to that account from then on."), "Pilih sekali. Kad •••• \(card) akan masuk ke akaun itu selepas ini."))
                        .font(.caption).foregroundStyle(IslandTheme.quiet)
                }
            }
        }
    }
}

struct NoticeSourceSection: View {
    @Environment(\.locale) private var uiLocale
    let notice: TNGNotice
    var body: some View {
        let _ = uiLocale.identifier
        Section {
            NavigationLink(tr("通知详情", "Notification details", "Butiran notifikasi")) {
                Form {
                    LabeledContent(tr("来源", "Source", "Sumber"), value: sourceLabel(notice.provider))
                    Text(dateLabel(notice.date, time: true))
                    if let recipient = notice.recipient, !recipient.isEmpty { LabeledContent(tr("收款人", "Recipient", "Penerima"), value: recipient) }
                    if let account = notice.accountSuffix { LabeledContent(notice.cardSuffix == nil ? tr("账户尾号", "Account ending", "Akhiran akaun") : tr("银行卡尾号", "Card ending", "Akhiran kad"), value: account) }
                    if let reference = notice.bankReference { LabeledContent(tr("参考编号", "Reference", "Rujukan"), value: reference) }
                    Section(titled: tr("通知原文", "Original notification", "Notifikasi asal")) {
                        if !notice.title.isEmpty { Text(notice.title).textSelection(.enabled) }
                        Text(notice.body).textSelection(.enabled)
                    }
                    if let reason = notice.reviewReason { Text(localizedError(reason)).font(.footnote) }
                    if notice.usesReceivedDate {
                        Section {} footer: {
                            Text(tr("时间来自通知或自动化接收时刻；补录旧通知时请修改账目日期。", "Uses received time; body has no transaction date. Edit the entry date when importing an old notice.", "Menggunakan masa diterima; teks tiada tarikh transaksi. Ubah tarikh rekod bagi notifikasi lama.")).foregroundStyle(IslandTheme.quiet)
                        }
                    }
                }.yuejiListSurface().navigationTitle(tr("通知详情", "Notification details", "Butiran notifikasi"))
                    .navigationBarTitleDisplayMode(.inline)
            }
        }
    }
}

/// The page a notice opens: its answers while it waits for one, what became of it afterwards. Every list comes here,
/// so the same question is never asked in two places.
struct NoticePage: View {
    private enum Page { case incoming, answers, notice }
    @EnvironmentObject private var model: LedgerModel
    let id: String
    var initialPurpose: String = ""
    /// Chosen once: an answer changes the notice, and the page must not change under the person giving it.
    @State private var opened: Page?
    private var page: Page {
        guard let notice = model.notice(id: id) else { return .notice }
        if let expenseID = notice.expenseID, model.expense(id: expenseID) != nil { return .notice }
        if notice.kind == "incoming" { return .incoming }
        return ["pending", "transfer"].contains(notice.status) ? .answers : .notice
    }
    var body: some View {
        Group {
            switch opened ?? page {
            case .incoming: TNGIncomingView(id: id, initialPurpose: initialPurpose)
            case .answers: FinancialNoticeReviewView(id: id, initialPurpose: initialPurpose)
            case .notice: TNGNoticeView(id: id)
            }
        }
        .onAppear { if opened == nil { opened = page } }
    }
}

/// What a recorded payment can be turned into.
enum NoticeOtherUses {
    static func answers(_ notice: TNGNotice, isLoan: Bool) -> [String] {
        guard notice.kind != "incoming", notice.status == "recorded", notice.resolution == nil, notice.settlementID == nil else { return [] }
        var ids: [String] = ["ownTransfer"]
        if notice.expenseID != nil && !isLoan { ids += ["paidFor", "loan"] }
        if ["payment", "transfer"].contains(notice.kind) { ids += ["settlement", "friendRefund"] }
        return ids
    }
}

/// Why a notice needs a person, and what the AI makes of one that wasn't understood.
struct NoticeDetailsSection: View {
    @EnvironmentObject private var model: LedgerModel
    let notice: TNGNotice
    @State private var analyzing = false
    @State private var error: String?
    private var asksAI: Bool { notice.kind == "unknown" && notice.status == "pending" }
    var body: some View {
        if notice.reviewReason != nil || notice.aiSuggestion != nil || asksAI || notice.possibleDuplicate {
            Section {
                if let reason = notice.reviewReason { Text(localizedError(reason)).font(.subheadline).foregroundStyle(IslandPalette.pumpkin) }
                if let suggestion = notice.aiSuggestion {
                    Text(tr("AI 建议（请核对）：", "AI suggestion (please review): ", "Cadangan AI (sila semak): ") + localizedAppText(suggestion)).font(.caption)
                }
                if asksAI {
                    Button(analyzing ? tr("AI 分析中…", "AI is analysing…", "AI sedang menganalisis…") : tr("AI 辅助判断", "Review with AI", "Semak dengan AI")) { analyze() }
                        .disabled(analyzing)
                        .alert(tr("无法保存", "Unable to save", "Tidak dapat menyimpan"), isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) { Button("OK") {} } message: { Text(error ?? "") }
                }
                if notice.possibleDuplicate {
                    Text(tr("请对照已有账目，确认是另一笔真实付款后再入账。", "Check existing entries and record only if this is a separate payment.", "Semak rekod sedia ada; rekod hanya jika bayaran berasingan.")).font(.subheadline).foregroundStyle(IslandPalette.pumpkin)
                }
            }
        }
    }
    private func analyze() {
        let id: String = notice.id, body: String = notice.body, title: String = notice.title
        analyzing = true
        Task { @MainActor in
            let advice = await financialAIAdvice(body: body, title: title)
            do {
                try await model.mutate { ledger in
                    guard let i = ledger.tngNotices.firstIndex(where: { $0.id == id }), ledger.tngNotices[i].status == "pending" else { return }
                    ledger.tngNotices[i].aiSuggestion = advice
                }
                model.reload()
            } catch { self.error = error.localizedDescription }
            analyzing = false
        }
    }
}

/// The entries and notices a refund or a second notice can belong to, the same on every page that asks.
enum NoticeLinks {
    @MainActor static func entries(_ model: LedgerModel, notice: TNGNotice?, purpose: String, party: String, cents: Int, date: Date) -> [Expense] {
        if purpose == "duplicate" {
            guard notice?.kind != "incoming" else { return [] }
            return model.ledger.duplicateExpenseCandidates(cents: cents, date: date, accountID: notice?.bankAccountID)
        }
        guard purpose == "refund" else { return [] }
        let key: String = ["refund-links", party, String(cents), String(Int(date.timeIntervalSince1970))].joined(separator: "|")
        return DerivedCache.shared.value(key, revision: model.ledgerRevision) {
            let possible: [Expense] = model.ledger.expenses.filter { $0.cents - $0.refunded >= cents && $0.date <= date }
            return LinkedEntryRows.ranked(possible, party: party, cents: cents)
        }
    }
    /// Earlier notices of the same money; one whose payment is in the list already isn't shown a second time.
    @MainActor static func notices(_ model: LedgerModel, notice: TNGNotice?, purpose: String, listed: [Expense]) -> [TNGNotice] {
        guard purpose == "duplicate", let notice else { return [] }
        let ids = Set(listed.map(\.id))
        return model.ledger.duplicateNoticeCandidates(notice).filter { other in other.expenseID.map { !ids.contains($0) } ?? true }
    }
    /// The only entry it can reasonably be is ticked already; the person still says yes.
    @MainActor static func likely(_ model: LedgerModel, notice: TNGNotice?, purpose: String, party: String, cents: Int, date: Date) -> String {
        if purpose == "refund", let expected = notice?.expectedRefundExpenseID { return expected }
        let found: [Expense] = entries(model, notice: notice, purpose: purpose, party: party, cents: cents, date: date)
        if purpose == "refund" {
            let sure: [Expense] = found.filter { LinkedEntryRows.likeness($0, party: party, cents: cents) == 3 }
            return sure.count == 1 ? sure[0].id : ""
        }
        guard purpose == "duplicate" else { return "" }
        let all: [String] = notices(model, notice: notice, purpose: purpose, listed: found).map(\.id) + found.map(\.id)
        return all.count == 1 ? all[0] : ""
    }
}

/// Which purchase came back, or which entry this notice repeats.
struct NoticeLinkSection: View {
    @EnvironmentObject private var model: LedgerModel
    let notice: TNGNotice
    let purpose: String
    let party: String
    let cents: Int
    let date: Date
    @Binding var selection: String
    var body: some View {
        let entries: [Expense] = NoticeLinks.entries(model, notice: notice, purpose: purpose, party: party, cents: cents, date: date)
        Section {
            LinkedEntryRows(entries: entries, notices: NoticeLinks.notices(model, notice: notice, purpose: purpose, listed: entries), selection: $selection)
        } header: {
            DashboardSectionHeader(title: purpose == "refund" ? tr("退的是哪一笔？", "Which purchase was refunded?", "Belian mana yang dipulangkan?") : tr("和哪一笔相同？", "Which entry is it the same as?", "Sama dengan rekod mana?"))
        } footer: {
            Text(purpose == "refund" ? tr("退款会减少原消费，不算收入。", "A refund lowers the purchase; it isn’t income.", "Bayaran balik mengurangkan belian; ia bukan pendapatan.")
                 : tr("金额相同不一定是同一笔，请核对商户和日期。", "The same amount isn’t always the same payment. Check the shop and the date.", "Amaun sama tidak semestinya bayaran sama. Semak kedai dan tarikh.")).foregroundStyle(IslandTheme.quiet)
        }
    }
}

/// A refund that was promised but may not have arrived: kept waiting, or confirmed.
struct ExpectedRefundSection: View {
    @EnvironmentObject private var model: LedgerModel
    let notice: TNGNotice
    let relatedID: String
    @Binding var arrived: Bool
    static func promised(_ notice: TNGNotice) -> Bool { parseGrabRefundNotice(notice.body, title: notice.title, sourceApp: notice.provider) != nil }
    private func track(_ expenseID: String?) {
        let id: String = notice.id
        model.perform(key: "notice-" + id, action: { try $0.trackExpectedRefund(noticeID: id, expenseID: expenseID) })
    }
    var body: some View {
        let waiting: Bool = notice.expectedRefundExpenseID != nil
        let promised: Bool = Self.promised(notice)
        if waiting || promised {
            Section {
                if waiting {
                    Button(tr("取消待到账关联", "Remove pending link", "Buang pautan menunggu"), role: .destructive) { track(nil) }
                } else if !arrived {
                    Button(tr("保存为待到账退款", "Track refund awaiting arrival", "Jejak bayaran balik belum diterima")) { track(relatedID) }.disabled(relatedID.isEmpty)
                }
                if promised { Toggle(tr("已确认退款实际到账", "Refund receipt confirmed", "Penerimaan bayaran balik disahkan"), isOn: $arrived) }
            } footer: {
                Text(promised ? tr("Grab 发起退款不等于银行卡已到账；到账后再确认。", "A refund issued by Grab may not have reached your card yet. Confirm after it arrives.", "Bayaran balik dimulakan oleh Grab mungkin belum sampai ke kad. Sahkan selepas diterima.")
                     : tr("尚未增加账户余额，实际到账后再确认。", "Not credited yet. Confirm when the money arrives.", "Baki belum ditambah. Sahkan selepas wang diterima.")).foregroundStyle(IslandTheme.quiet)
            }
        }
    }
}

struct TNGNoticeView: View {
    @Environment(\.locale) private var uiLocale
    @EnvironmentObject var model: LedgerModel
    let id: String
    @State private var excluding = false
    /// The settlement or the money given back, chosen under "Was it something else?".
    @State private var otherPage: String?
    @State private var editing: TransactionEditorRoute?
    @State private var itemsEditorPresented = false
    @State private var lendingNotice: TNGNotice?
    @State private var paidForNotice: TNGNotice?
    @State private var ownTransferRoute: OwnTransferRoute?
    @State private var error: String?
    private var notice: TNGNotice? { model.notice(id: id) }
    /// Nothing said yet about what it was: the answers are all behind Confirm purpose, and nowhere else.
    private var unanswered: Bool { notice.map { ["pending", "transfer"].contains($0.status) && $0.expenseID == nil } ?? false }
    private func open(_ answer: String, _ notice: TNGNotice) {
        FeedbackHaptics.selection()
        switch answer {
        case "ownTransfer": ownTransferRoute = .notice(notice)
        case "paidFor": paidForNotice = notice
        case "loan": lendingNotice = notice
        default: otherPage = answer
        }
    }
    var body: some View {
        let _ = uiLocale.identifier
        Form {
            if let notice {
                NoticeHeadline(notice: notice)
                if notice.settlementID != nil { SettlementNoticeSection(notice: notice) }
                if notice.status == "creditReturn",
                   let receipt = model.ledger.tngNotices.first(where: { ($0.creditUses ?? []).contains { $0.returnNoticeID == notice.id } }) {
                    Section {
                        NavigationLink(tr("关联收款与退回记录", "Linked receipt and return", "Penerimaan dan pemulangan berkaitan")) {
                            ReceiptAllocationView(noticeID: receipt.id)
                        }
                    }
                }
                if unanswered {
                    Section {
                        NavigationLink { FinancialNoticeReviewView(id: id) } label: {
                            Label(tr("确认用途", "Confirm purpose", "Sahkan tujuan"), systemImage: "questionmark.circle").fontWeight(.semibold)
                        }
                    }
                }
                if let expenseID = notice.expenseID {
                    // Recorded by itself, and the same money then reached another account.
                    TransferMatchSection(notice: notice, chooseAccounts: { ownTransferRoute = .notice(notice) }, onLinked: {})
                    Section {
                        if let entry = model.expense(id: expenseID) {
                            NavigationLink { ExpenseDetailView(id: entry.id, embeddedInNavigation: true) } label: { ExpenseRow(entry: entry) }
                            if ExpenseDescriptionDetails.hasWords(entry) { ExpenseDescriptionDetails(entry: entry, identifier: "notice.description.detail") }
                        } else { Text(tr("关联消费已删除或排除，不会自动重新入账。", "Linked expense was deleted or excluded; it will not be recreated automatically.", "Belanja berkaitan dipadam atau dikecualikan; tidak dicipta semula secara automatik.")).foregroundStyle(IslandTheme.quiet) }
                    } header: { DashboardSectionHeader(title: tr("记为", "Recorded as", "Direkod sebagai")) }
                }
                NoticeAccountSection(notice: notice)
                if let expenseID = notice.expenseID, let entry = model.expense(id: expenseID), !entry.isLoan {
                    SavedTransactionItemsSection(entry: entry, presentationAllowed: editing == nil && !itemsEditorPresented) { selectedID in
                        guard editing == nil, !itemsEditorPresented else { return }
                        itemsEditorPresented = true
                        editing = .items(entry, selectedID: selectedID)
                    }
                }
                NoticeDetailsSection(notice: notice)
                if notice.resolution != nil { NoticeResolutionSection(notice: notice) }
                if !notice.byHand { NoticeSourceSection(notice: notice) }
                NoticeOwnTransferSection(notice: notice) { ownTransferRoute = $0 }
                if notice.settlementID == nil { SettlementNoticeSection(notice: notice) }
                // What else the money could have been; asked for rarely, so it comes after what is known.
                let others: [String] = NoticeOtherUses.answers(notice, isLoan: notice.expenseID.flatMap { model.expense(id: $0) }?.isLoan == true)
                if !others.isEmpty {
                    Section {
                        PurposeTiles(answers: others.map { PurposeAnswer.answer($0, incoming: false) }, selection: Binding(get: { "" }, set: { open($0, notice) }))
                            .padding(.vertical, 4)
                    } header: {
                        DashboardSectionHeader(title: tr("其实是别的用途？", "Was it something else?", "Sebenarnya tujuan lain?"))
                    }
                }
                if notice.status != "ignored" && notice.settlementID == nil && !unanswered {
                    Button(tr("不计消费 / 排除此通知", "Exclude from spending", "Kecualikan daripada belanja"), role: .destructive) { excluding = true }
                        .confirmationDialog(tr("排除此通知？如已自动入账，将移除关联消费；已有分账或退款时会阻止操作。", "Exclude this notice? Its linked expense will be removed unless splits or refunds exist.", "Kecualikan notifikasi? Belanja berkaitan dibuang kecuali bahagian atau pulangan wujud."), isPresented: $excluding, titleVisibility: .visible) {
                            Button(tr("确认排除", "Exclude", "Kecualikan"), role: .destructive) { model.perform(key: "notice-" + id, action: { [id] in try $0.excludeTNG(id: id) }, failure: { self.error = $0.localizedDescription }) }
                        }
                } else if notice.status == "ignored" && notice.resolution == nil {
                    Section {
                        Button(tr("撤销排除 · 重新确认", "Undo exclusion · review again", "Batalkan pengecualian · semak semula")) {
                            model.perform(key: "notice-" + id, action: { [id] in try $0.reopenExcludedNotice(id: id) }, failure: { self.error = $0.localizedDescription })
                        }
                    } header: {
                        DashboardSectionHeader(title: tr("重新计入消费", "Include in spending again", "Masukkan semula dalam belanja"))
                    } footer: {
                        Text(tr("已排除的不算消费。要算进去，重新打开、核对后点「计入消费」。", "Excluded records don't count as spending. To count one, reopen it, check it and tap Include in spending.", "Rekod dikecualikan tidak dikira sebagai belanja. Untuk mengiranya, buka semula, semak dan ketik Masukkan dalam belanja.")).foregroundStyle(IslandTheme.quiet)
                    }
                }
            }
        }.yuejiListSurface().disabled(model.isWorking("notice-" + id))
            .moonAtWork(model.isWorking("notice-" + id), tr("正在保存", "Saving", "Menyimpan"))
            .navigationTitle(tr("银行通知", "Bank notice", "Notifikasi bank")).navigationBarTitleDisplayMode(.inline)
            .modifier(OwnTransferPresentation(route: $ownTransferRoute))
            .navigationDestination(item: $otherPage) { page in
                if page == "friendRefund" { RefundFriendPaymentView(initialNoticeID: id) } else { NoticeSettlementFriendView(noticeID: id) }
            }
            .modifier(AutomaticRecordDeletion(notice: notice, detail: true))
            .sheet(item: $lendingNotice) { notice in
                NavigationStack { LendingEntryView(entryType: .constant("loan"), notice: notice, showsTypePicker: false) }
            }
            .sheet(item: $paidForNotice) { notice in
                NavigationStack { LendingEntryView(entryType: .constant("paidFor"), notice: notice, showsTypePicker: false) }
            }
            .sheet(item: $editing, onDismiss: { itemsEditorPresented = false }) { route in
                switch route {
                case .expense(let entry): ExpenseEditor(original: entry)
                case .items(let entry, let selectedID):
                    ExpenseItemsEditor(original: entry, selectedID: selectedID, onClose: { editing = nil })
                }
            }
            .alert(tr("无法保存", "Unable to save", "Tidak dapat menyimpan"), isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) { Button("OK") {} } message: { Text(error ?? "") }
    }
}

struct TNGSetupView: View {
    @Environment(\.locale) private var uiLocale
    @AppStorage(BankNotificationAI.key(for: LocalStore.shared)) private var bankAI = false
    @State private var checkingBankAI = false
    @State private var bankAIMessage: String?
    var body: some View {
        let _ = uiLocale.identifier
        List {
            Section(titled: tr("银行通知 AI", "Bank notification AI", "AI notifikasi bank")) {
                Toggle(tr("AI 自动分析与账户记账", "AI analysis and account recording", "Analisis AI dan rekod akaun"), isOn: $bankAI)
                    .accessibilityIdentifier("bank.gemini.enabled")
                if bankAI { AIProviderPicker(feature: .bank) }
                else {
                    Text(tr("关着时，iPhone 上的 Apple AI 仍会帮忙读规则看不懂的通知：填好商户、金额和卡号，等你确认。内容不会上传。", "While this is off, Apple AI on your iPhone still reads notices the app's rules can't. It fills in the shop, amount and card, and waits for you. Nothing is uploaded.", "Semasa ini ditutup, AI Apple pada iPhone anda masih membaca notifikasi yang peraturan aplikasi tidak faham. Ia mengisi kedai, amaun dan kad, lalu menunggu anda. Tiada muat naik."))
                        .font(.caption).foregroundStyle(IslandTheme.quiet)
                }
                Text(tr("AI 只读通知，月记会自己核对，不确定就问你。这里动不了你银行里的钱。", "The AI only reads notifications. YueJi checks them and asks when it isn't sure. Nothing here can move money at your bank.", "AI hanya membaca notifikasi. YueJi menyemaknya dan bertanya jika tidak pasti. Tiada apa di sini boleh memindahkan wang di bank anda.")).font(.caption).foregroundStyle(IslandTheme.quiet)
                if bankAI {
                    Button(tr("检查所选 AI（示例通知）", "Check selected AI (sample notification)", "Semak AI pilihan (notifikasi contoh)")) {
                        checkingBankAI = true
                        let store = LocalStore.shared
                        Task { @MainActor in
                            defer { checkingBankAI = false }
                            do {
                                try await BankNotificationAI.checkConnection(store: store)
                                bankAIMessage = tr("示例通知分析与校验通过，未创建账目。", "Sample notification analysis and validation passed. No entry was created.", "Analisis dan semakan notifikasi contoh lulus. Tiada rekod dicipta.")
                            } catch { bankAIMessage = error.localizedDescription }
                        }
                    }.disabled(checkingBankAI)
                    if checkingBankAI { ProgressView() }
                    Text(tr("付款和收款会马上更新对应的账户，收到的钱再由你说明用途。只处理新的通知。", "Payments and money received change the matching account at once; YueJi then asks what received money was for. New notifications only.", "Bayaran dan wang diterima terus mengubah akaun yang sepadan; kemudian YueJi bertanya tujuan wang itu. Notifikasi baharu sahaja.")).font(.caption).foregroundStyle(IslandTheme.quiet)
                }
            }
            Section(titled: tr("接入你的银行", "Connect your bank", "Sambungkan bank anda")) {
                Text(tr("在通知触发器的 App 旁点 ＋，加入你的银行或 TNG。只要手机收得到通知，哪家银行都可以。", "In the notification trigger, tap + next to App and add your bank or TNG. Any bank works, as long as its notifications reach this iPhone.", "Dalam pencetus notifikasi, ketik + di sebelah App dan tambah bank anda atau TNG. Mana-mana bank boleh, asalkan notifikasinya sampai ke iPhone ini."))
                Text(tr("动作选择「记录银行与 TNG 通知」，正文连接 Body，标题连接 Title，时间连接 Date（若有）。不要填写固定交易编号。", "Choose Record bank and TNG notification. Connect the body to Body, title to Title and time to Date if available. Do not use a fixed transaction ID.", "Pilih Rekod notifikasi bank dan TNG. Sambungkan teks kepada Body, tajuk kepada Title dan masa kepada Date jika ada. Jangan gunakan ID transaksi tetap."))
                Text(tr("把来源 App 的名称接进这个栏位。每家银行各建一个自动化，可以直接填银行名；共用一个就留空，月记会从文字判断。", "Connect the app's name to this field. One automation per bank? Type the bank's name. One for all? Leave it empty and YueJi looks in the text.", "Sambungkan nama aplikasi ke medan ini. Satu automasi bagi setiap bank? Taip nama bank. Satu untuk semua? Biarkan kosong dan YueJi melihat teksnya."))
            }
            Section(titled: tr("收到通知后", "When a notification arrives", "Apabila notifikasi diterima")) {
                Label(tr("明确的马币付款：自动记账与分类", "Clear MYR payments: record and categorise automatically", "Bayaran MYR yang jelas: rekod dan kategorikan secara automatik"), systemImage: "checkmark.circle")
                Label(tr("收款、转账：先确认用途", "Receipts and transfers: confirm the purpose first", "Penerimaan dan pindahan: sahkan tujuan dahulu"), systemImage: "arrow.left.arrow.right")
                Label(tr("退款、返现、外币或信息不完整：待确认", "Refunds, cashback, foreign currency or incomplete details: review needed", "Bayaran balik, pulangan tunai, mata wang asing atau butiran tidak lengkap: perlu semakan"), systemImage: "questionmark.circle")
                Label(tr("广告、验证码、失败通知：忽略", "Ads, verification codes and failed transactions: ignored", "Iklan, kod pengesahan dan transaksi gagal: diabaikan"), systemImage: "bell.slash")
                Text(tr("能读懂常见的中文、英文和马来文通知。银行换了写法时，可能要你核对。不会读取账户记录。", "Reads the usual Chinese, English and Malay wording. When a bank changes its wording, you may have to check. Your account history isn't read.", "Membaca ayat biasa dalam bahasa Cina, Inggeris dan Melayu. Apabila bank menukar ayatnya, anda mungkin perlu menyemak. Sejarah akaun tidak dibaca."))
                    .font(.footnote).foregroundStyle(IslandTheme.quiet)
            }
            NavigationLink(tr("TNG 详细指南", "Detailed TNG guide", "Panduan TNG terperinci")) { ShortcutSetupGuide(provider: .tng) }
        }.yuejiListSurface().navigationTitle(tr("银行通知设置", "Bank notification setup", "Persediaan notifikasi bank"))
            .alert(tr("银行 AI", "Bank AI", "AI bank"), isPresented: Binding(get: { bankAIMessage != nil }, set: { if !$0 { bankAIMessage = nil } })) {
                Button("OK") { bankAIMessage = nil }
            } message: { Text(bankAIMessage ?? "") }
    }
}

struct TNGIncomingView: View {
    @State private var ownTransferRoute: OwnTransferRoute?
    @Environment(\.locale) private var uiLocale
    @EnvironmentObject var model: LedgerModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.finishEntry) private var finishEntry
    /// The repayment preview sheet closes first; this screen closes after it.
    @State private var finishAfterRepaymentSheet = false
    let id: String
    var initialPurpose: String = ""
    @State private var purpose = ""
    /// Opened for one purpose, the page shows just that until another one is asked for.
    @State private var changesPurpose = false
    /// The purchase that came back, or the notice this one repeats.
    @State private var relatedID = ""
    @State private var refundArrived = false
    @State private var friend = ""
    @State private var selectedDebts = Set<String>()
    @State private var repaymentPreview: [IncomingRepaymentLine] = []
    @State private var acceptRounding = false
    @State private var previewRounding = 0
    private var roundingCandidate: Int {
        (try? model.ledger.incomingRepaymentRounding(friend: friend, cents: notice?.cents ?? 0, date: date, selected: selectedDebts)) ?? 0
    }
    @State private var reviewingRepayment = false
    private var repaymentItems: [FriendDebtItem] {
        model.ledger.incomingRepaymentItems(friend: friend, date: date, includeRefunded: true)
    }
    private var laterRepaymentItems: [FriendDebtItem] {
        model.ledger.friendDebtItems.filter {
            friendKey($0.friend) == friendKey(friend) && $0.balance > 0 && $0.expense.paidByFriend == nil
            && Calendar.app.startOfDay(for: $0.expense.date) > date
        }
    }
    private var selectedBalance: Int {
        repaymentItems.filter { selectedDebts.contains($0.expense.id) }.reduce(0) { $0 + max(0, $1.balance) }
    }
    private var selectedReceiptCapacity: Int {
        repaymentItems.filter { selectedDebts.contains($0.expense.id) }.reduce(0) { $0 + model.ledger.incomingRepaymentCapacity($1) }
    }
    /// The ticked debts take all of the money: nothing to hand back, nothing to round, so there is no second page to check.
    private var plainRepayment: Bool {
        guard purpose == "repayment", let cents = notice?.cents else { return false }
        return !selectedDebts.isEmpty && cents <= selectedBalance
    }
    @State private var date = Date()
    @State private var distinct = false
    @State private var initialized = false
    @State private var confirm = false
    @State private var reopen = false
    @State private var error: String?
    @State private var incomeKind: IncomeKind = .other
    @State private var allocationRequest: IncomeAllocationRequest?
    @State private var removingAllocation: BudgetAllocation?
    /// Whose money this is, when it isn't mine.
    @State private var owner = ""
    @State private var dividing = false
    private var notice: TNGNotice? { model.notice(id: id) }
    private var account: BankAccount? { notice?.bankAccountID.flatMap { id in model.ledger.bankAccounts.first { $0.id == id } } }
    private var friends: [FriendBalance] { model.friends.filter { !model.ledger.incomingRepaymentItems(friend: $0.id, date: date, includeRefunded: true).isEmpty } }
    @State private var reimbursementExpenseIDs = Set<String>()
    @State private var reimbursementPreview: [ReimbursementAllocation] = []
    /// What arrived above the chosen claims; it is kept as extra income.
    private var reimbursementRounding: Int { model.ledger.reimbursementRounding(cents: notice?.cents ?? 0, selected: reimbursementExpenseIDs) }
    /// What undoing the confirmation takes out of budgets, said before the person confirms.
    private var reopenBudgetChange: [BudgetAdjustment] { model.ledger.allocationRemovals(source: IncomeSourceKey.notice(id)) }
    var body: some View {
        let _ = uiLocale.identifier
        Form {
            if let n = notice {
                NoticeHeadline(notice: n)
                // Settled already: what became of it comes first. Still open: the other half of a transfer, then the question.
                if n.status != "pending" {
                    SettlementNoticeSection(notice: n)
                    NoticeOwnTransferSection(notice: n) { ownTransferRoute = $0 }
                }
                if n.resolution != nil { NoticeResolutionSection(notice: n) }
                if n.status == "pending" {
                    TransferMatchSection(notice: n, chooseAccounts: { ownTransferRoute = .notice(n) }, onLinked: finishReview)
                    reviewSection
                    if purpose == "refund" || purpose == "duplicate" {
                        NoticeLinkSection(notice: n, purpose: purpose, party: n.party ?? "", cents: n.cents ?? 0, date: date, selection: $relatedID)
                    }
                    if purpose == "refund" { ExpectedRefundSection(notice: n, relatedID: relatedID, arrived: $refundArrived) }
                }
                if n.isConfirmedIncome && n.status != "reimbursement" {
                    Section { LabeledContent(tr("收入类型", "Income type", "Jenis pendapatan"), value: n.confirmedIncomeKind.label) }
                }
                if n.isConfirmedIncome {
                    IncomeBudgetSection(source: IncomeSourceKey.notice(n.id), request: $allocationRequest, removing: $removingAllocation)
                }
                NoticeAccountSection(notice: n)
                if n.status == "pending" { confirmSection; SettlementNoticeSection(notice: n) }
                if n.receiptParts != nil {
                    Section {
                        NavigationLink { ReceiptAllocationView(noticeID: n.id) } label: {
                            Label(tr("查看每一份和余额", "See the parts and what is left", "Lihat bahagian dan baki"), systemImage: "arrow.triangle.branch")
                        }
                    }
                }
                if n.status == "reimbursement" {
                    Section(titled: tr("报销账目", "Reimbursed entries", "Rekod tuntutan")) {
                        ForEach(model.ledger.expenses.filter { $0.reimbursement?.receipts.contains { $0.noticeID == n.id } == true }) { entry in
                            NavigationLink { ReimbursementDetailView(expenseID: entry.id) } label: {
                                LabeledContent(entry.displayName, value: money(entry.reimbursement?.receipts.filter { $0.noticeID == n.id }.reduce(0) { $0 + $1.cents } ?? 0))
                            }
                        }
                        if let rounding = n.reimbursementRoundingCents {
                            LabeledContent(tr("额外收入", "Extra income", "Pendapatan tambahan"), value: money(rounding))
                        }
                    }
                }
                if n.status != "pending" && n.settlementID == nil && n.resolution == nil {
                    Section {
                        if let rounding = n.repaymentRoundingCents {
                            LabeledContent(tr("多收尾差", "Excess rounding", "Lebihan pembundaran"), value: money(rounding))
                        }
                        if let key = n.resolvedFriend { Text(tr("还款对象：", "Repayment to: ", "Bayaran balik kepada: ") + key) }
                        Button(tr("撤销确认 / 重新分类", "Undo confirmation / reclassify", "Batal pengesahan / klasifikasi semula"), role: .destructive) { reopen = true }
                    }
                }
                if !n.byHand { NoticeSourceSection(notice: n) }
            } else { Text(tr("记录不存在", "Record not found", "Rekod tidak ditemui")) }
        }.yuejiListSurface().disabled(model.isWorking("notice-" + id))
            .moonAtWork(model.isWorking("notice-" + id), tr("正在保存", "Saving", "Menyimpan"))
            .navigationTitle(tr("待确认收款", "Incoming money", "Wang diterima")).navigationBarTitleDisplayMode(.inline)
            .modifier(OwnTransferPresentation(route: $ownTransferRoute, onDismiss: {
                if notice?.resolution == "ownTransfer" { finishReview() }
            }))
            .sheet(isPresented: $dividing, onDismiss: {
                if notice?.status != "pending" { finishReview() }
            }) { NavigationStack { ReceiptAllocationView(noticeID: id, asks: true) } }
            .modifier(AutomaticRecordDeletion(notice: notice, detail: true))
            .modifier(IncomeBudgetPresentation(request: $allocationRequest, removing: $removingAllocation))
            .onAppear {
                guard !initialized, let n = notice else { return }
                initialized = true
                date = min(n.date, Date())
                if !initialPurpose.isEmpty { purpose = initialPurpose }
                else if n.status == "pending" { purpose = n.possibleDuplicate ? "duplicate" : (n.expectedRefundExpenseID == nil ? "" : "refund") }
            }
            .onChange(of: purpose) { _, next in
                relatedID = NoticeLinks.likely(model, notice: notice, purpose: next, party: notice?.party ?? "", cents: notice?.cents ?? 0, date: date)
                // Who sent it is most often whose money it is.
                if next == "held", owner.isEmpty { owner = notice?.party ?? "" }
                // The sender is a friend who owes money: no need to look the name up again.
                guard next == "repayment", friend.isEmpty, let sender = notice?.party, let match = friends.first(where: { $0.id == friendKey(sender) }) else { return }
                friend = match.id
            }
            .onChange(of: friend) { _, next in
                selectedDebts = model.ledger.suggestedRepaymentDebts(friend: next, cents: notice?.cents ?? 0, date: date)
                acceptRounding = false
            }
            .onChange(of: selectedDebts) { _, _ in acceptRounding = false }
            .onChange(of: repaymentItems.map(\.id)) { _, _ in
                selectedDebts.formIntersection(Set(repaymentItems.map { $0.expense.id }))
                acceptRounding = false
            }
            .onChange(of: date) { _, _ in acceptRounding = false }
            .sheet(isPresented: $reviewingRepayment, onDismiss: {
                if finishAfterRepaymentSheet { finishAfterRepaymentSheet = false; finishReview() }
            }) {
                NavigationStack {
                    Form {
                        Section {
                            LabeledContent(tr("实际收款", "Actual receipt", "Penerimaan sebenar"), value: money((notice?.cents ?? 0)))
                            if previewRounding > 0 {
                                LabeledContent(tr("多收尾差", "Excess rounding", "Lebihan pembundaran"), value: money(previewRounding))
                            }
                            LabeledContent(tr("本次还款", "This repayment", "Bayaran balik ini"), value: money(repaymentPreview.reduce(0) { $0 + $1.applied }))
                            Text(dateLabel(date, time: true))
                        }
                        ForEach(repaymentPreview) { line in
                            Section(titled: line.expense.displayName) {
                                Text(dateLabel(line.expense.date)).font(.caption).foregroundStyle(IslandTheme.quiet)
                                LabeledContent(tr("本次抵扣", "Applied now", "Dibayar sekarang"), value: money(line.applied))
                                if line.before < line.applied {
                                    LabeledContent(tr("待退对方", "Due back to them", "Perlu dipulangkan kepada mereka"), value: money(line.applied - line.before))
                                } else {
                                    LabeledContent(tr("还后剩余", "Left outstanding", "Baki selepas bayaran"), value: money(line.before - line.applied))
                                }
                            }
                        }
                        Button(tr("确认还款", "Confirm repayment", "Sahkan bayaran balik")) { save() }
                            .disabled(model.isWorking("notice-" + id))
                    }.navigationTitle(tr("核对还款分配", "Review repayment", "Semak bayaran balik"))
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("返回修改", "Back to edit", "Kembali untuk edit")) { reviewingRepayment = false }.disabled(model.isWorking("notice-" + id)) } }
                        .interactiveDismissDisabled(model.isWorking("notice-" + id))
                }
            }
            .confirmationDialog(tr("确认此收款用途？", "Confirm this purpose?", "Sahkan tujuan ini?"), isPresented: $confirm, titleVisibility: .visible) {
                Button(tr("确认保存", "Confirm and save", "Sahkan dan simpan")) { save() }
            } message: { Text(reimbursementConfirmMessage(extra: reimbursementRounding)) }
            .confirmationDialog(tr("撤销此收款的关联并重新核对？", "Undo this receipt's links and review again?", "Batalkan pautan penerimaan ini dan semak semula?"), isPresented: $reopen, titleVisibility: .visible) {
                Button(tr("撤销确认", "Undo confirmation", "Batal pengesahan"), role: .destructive) {
                    let explained = reopenBudgetChange
                    model.perform(key: "notice-" + id, action: { [id] (ledger: inout Ledger) throws -> Void in
                        // Never remove more from a budget than the person was just told.
                        guard ledger.allocationRemovals(source: IncomeSourceKey.notice(id)) == explained else {
                            throw reviewError("预算已改变，请重新核对。", "Budgets changed. Review again.", "Bajet berubah. Semak semula.")
                        }
                        try ledger.reopenTNGIncoming(id: id)
                    }, completion: { _ in purpose = ""; friend = ""; distinct = false }, failure: { self.error = $0.localizedDescription })
                }
            } message: {
                if !reopenBudgetChange.isEmpty {
                    Text(tr("这笔收入加入预算的金额也会移除：", "What this income added to budgets is removed too:", "Yang ditambah ke bajet daripada pendapatan ini turut dibuang:") + "\n" + budgetAdjustmentSummary(reopenBudgetChange))
                }
            }
            .alert(tr("无法保存", "Unable to save", "Tidak dapat menyimpan"), isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) { Button("OK") {} } message: { Text(error ?? "") }
    }
    /// What the chosen purpose does, under the questions rather than between them.
    private var purposeNote: String? {
        switch purpose {
        case "repayment":
            let rule: String = tr("按整笔收款抵扣欠款，支持未还清；如果此前已手动记过这笔还款，请选忽略。", "Applies the full receipt to debt; partial debt repayment is supported. Ignore if this receipt was already recorded manually.", "Gunakan seluruh penerimaan untuk hutang; bayaran separa hutang disokong. Abaikan jika sudah direkod manual.")
            guard roundingCandidate > 0 else { return rule }
            return tr("实际收款保留，多收部分单独记录，不增加欠款或预算。", "The full receipt is retained. Excess is recorded separately, without increasing debt or budgets.", "Penerimaan penuh dikekalkan. Lebihan direkod berasingan tanpa menambah hutang atau bajet.") + "\n" + rule
        case "allowance":
            return tr("别人给你的生活费记为生活费收入；自己账户转来的钱请选择“自己账户转入”。", "Living allowance from someone else is recorded as allowance income. For money from your own account, choose own-account transfer.", "Wang sara hidup daripada orang lain direkod sebagai pendapatan sara hidup. Untuk wang daripada akaun sendiri, pilih pindahan akaun sendiri.")
        case "held": return tr("余额会增加，但不算收入。转给对方后，再记“转交代收的钱”。", "Your balance goes up, but it isn't income. Once you send it on, record Pass on held money.", "Baki anda bertambah, tetapi ia bukan pendapatan. Selepas menghantarnya, rekod Serahkan wang dipegang.")
        case "several": return tr("例如一部分是别人的，剩下的是你的收入。", "For example, part of it is someone else's and the rest is your income.", "Contohnya, sebahagian wang orang lain dan selebihnya pendapatan anda.")
        case "cash":
            if let account, Ledger.isCash(account) { return tr("请选择存入的银行账户，不是现金账户。", "Choose the bank account it went into, not Cash.", "Pilih akaun bank yang menerimanya, bukan Tunai.") }
            return tr("从“现金”转到银行，不算收入。", "It moves from Cash to the bank, and isn't income.", "Ia berpindah dari Tunai ke bank, dan bukan pendapatan.")
        default: return nil
        }
    }
    /// Whose money it is: a friend's face, or a name.
    @ViewBuilder private var ownerFields: some View {
        if !model.friends.isEmpty {
            FriendFaces(title: tr("谁的钱？", "Whose money is it?", "Wang siapa?"), faces: model.friends.map { FriendFaces.Face(id: $0.id, name: $0.name) },
                        chosen: friendKey(owner)) { owner = $0.name }
        }
        NamedField(name: tr("姓名", "Name", "Nama")) {
            TextField(tr("钱的主人", "Whose money it is", "Pemilik wang"), text: $owner).accessibilityIdentifier("held.person")
        }
    }
    private var canConfirm: Bool {
        switch purpose {
        case "": return false
        case "held": if friendKey(owner).isEmpty || account == nil { return false }
        case "cash": if account.map({ Ledger.isCash($0) }) ?? true { return false }
        case "several", "ownTransfer", "ignored": return true
        case "duplicate": return !relatedID.isEmpty
        case "refund":
            if relatedID.isEmpty { return false }
            if let notice, ExpectedRefundSection.promised(notice), !refundArrived || account == nil { return false }
        case "reimbursement":
            guard (try? model.ledger.previewReimbursement(cents: notice?.cents ?? 0, date: date, selected: reimbursementExpenseIDs, roundingCents: reimbursementRounding)) != nil else { return false }
        case "repayment":
            if friend.isEmpty || selectedDebts.isEmpty { return false }
            if selectedReceiptCapacity < (notice?.cents ?? 0) && !(acceptRounding && roundingCandidate > 0) { return false }
        default: break
        }
        return notice?.possibleDuplicate != true || distinct
    }
    /// Someone who chose the answer on the page before isn't asked again.
    private var asksPurpose: Bool { initialPurpose.isEmpty || changesPurpose || purpose.isEmpty }
    private var reviewSection: some View {
        Section {
            if asksPurpose {
                IncomingPurposeGrid(possibleDuplicate: notice?.possibleDuplicate == true, selection: $purpose).padding(.vertical, 4)
            } else {
                ChosenPurposeRow(answer: PurposeAnswer.answer(purpose, incoming: true)) { changesPurpose = true }
            }
            if purpose == "reimbursement" {
                ReimbursementMatchFields(party: notice?.party ?? "", cents: notice?.cents ?? 0, selected: $reimbursementExpenseIDs)
            }
            if purpose == "repayment" {
                if friends.isEmpty {
                    Text(tr("没有人欠你钱。", "Nobody owes you anything.", "Tiada sesiapa yang berhutang.")).foregroundStyle(IslandTheme.quiet)
                } else {
                    FriendFaces(title: tr("谁还的？", "Who paid you back?", "Siapa yang membayar balik?"),
                                faces: friends.map { FriendFaces.Face(id: $0.id, name: $0.name, note: $0.owed > 0 ? money($0.owed) : "") }, chosen: friend) { friend = $0.id }
                }
                if let selected = friends.first(where: { $0.id == friend }), selected.payable > 0 {
                    NavigationLink { NoticeNetSettlementView(noticeID: id, friend: friend) } label: {
                        LabeledContent(tr("双方抵扣后还款", "Repay after offsetting", "Bayar selepas tolakan"), value: money(max(0, selected.owed - selected.payable)))
                    }
                }
                if let n = notice, let match = friends.first(where: { $0.id == friendKey(n.party ?? "") }), match.id != friend {
                    Button(tr("同名推荐：", "Name match: ", "Nama sepadan: ") + match.name) { friend = match.id }
                }
                ForEach(repaymentItems) { item in
                    Toggle(isOn: Binding(get: { selectedDebts.contains(item.expense.id) }, set: { selected in
                        if selected { selectedDebts.insert(item.expense.id) } else { selectedDebts.remove(item.expense.id) }
                    })) {
                        VStack(alignment: .leading, spacing: 5) {
                            if item.balance == 0 && model.ledger.incomingRepaymentCapacity(item) > 0 {
                                Text(item.expense.displayName).font(.headline)
                                Text(dateLabel(item.expense.date)).font(.caption).foregroundStyle(IslandTheme.quiet)
                                Text(tr("费用已退款，可关联原收款", "Purchase refunded; link the original receipt", "Belanja dipulangkan; pautkan penerimaan asal"))
                            } else { FriendDebtRow(item: item) }
                        }
                    }
                    .accessibilityIdentifier("repayment.debt." + item.expense.id)
                    if model.ledger.incomingRepaymentCapacity(item) > max(0, item.balance) {
                        Text(tr("原收款包含这笔已退款费用时才勾选，多收部分将记为待退对方。", "Includes a refunded share. Select only if the receipt included this purchase; excess becomes money to return.", "Termasuk bahagian dipulangkan. Pilih hanya jika penerimaan merangkumi belanja ini; lebihan perlu dipulangkan."))
                            .font(.caption).foregroundStyle(IslandTheme.quiet)
                    }
                }
                if !laterRepaymentItems.isEmpty {
                    DisclosureGroup(tr("晚于收款日期的账目", "Expenses after receipt date", "Belanja selepas tarikh penerimaan")) {
                        ForEach(laterRepaymentItems) { item in FriendDebtRow(item: item) }
                        Text(tr("这些账目不能用于本次还款；请核对下方的实际收到日期。", "These expenses cannot be repaid by this receipt. Check the actual receipt date below.", "Belanja ini tidak boleh dibayar dengan penerimaan ini. Semak tarikh penerimaan sebenar di bawah."))
                            .font(.caption).foregroundStyle(IslandTheme.quiet)
                    }
                }
                if !friend.isEmpty { LabeledContent(tr("所选未还金额", "Selected outstanding", "Baki dipilih"), value: money(selectedBalance)) }
                if let cents = notice?.cents, cents > selectedBalance, cents <= selectedReceiptCapacity {
                    LabeledContent(tr("本次待退对方", "Due back to them", "Perlu dipulangkan kepada mereka"), value: money(cents - max(0, selectedBalance)))
                }
                if roundingCandidate > 0 {
                    Toggle(tr("确认多收金额作为尾差", "Accept the extra amount as rounding", "Terima amaun tambahan sebagai pembundaran"), isOn: $acceptRounding)
                    LabeledContent(tr("多收尾差", "Excess rounding", "Lebihan pembundaran"), value: money(roundingCandidate))
                } else if let cents = notice?.cents, !selectedDebts.isEmpty, cents > selectedReceiptCapacity {
                    Text(tr("所选欠款不足以抵扣这笔收款，请核对或选择其他账目。", "Select enough debt to cover this receipt, or review its purpose.", "Pilih hutang mencukupi untuk penerimaan ini atau semak tujuannya.")).foregroundStyle(IslandPalette.pumpkin)
                }
                if roundingCandidate == 0, let cents = notice?.cents {
                    if !selectedDebts.isEmpty && cents <= selectedBalance { LabeledContent(tr("所选账目确认后尚欠", "Selected balance after confirmation", "Baki dipilih selepas pengesahan"), value: money(selectedBalance - cents)) }
                }
            }
            if purpose == "income" {
                IncomeKindPicker(selection: $incomeKind)
            }
            if purpose == "held" { ownerFields }
            if !["ownTransfer", "several", "duplicate"].contains(purpose) {
                DatePicker(tr("实际收到日期", "Date received", "Tarikh diterima"), selection: $date, in: ...Date())
            }
            if notice?.possibleDuplicate == true && !["", "ownTransfer", "several", "duplicate", "ignored"].contains(purpose) {
                Toggle(tr("已核对：这是另一笔真实收款", "Checked: this is a separate receipt", "Disemak: ini penerimaan berasingan"), isOn: $distinct)
            }
        } header: {
            if asksPurpose { DashboardSectionHeader(title: tr("这笔钱是什么用途？", "What is this money for?", "Apakah tujuan wang ini?")) }
        } footer: {
            if let purposeNote { Text(purposeNote).foregroundStyle(IslandTheme.quiet) }
        }
    }
    private var confirmSection: some View {
        Section {
            Button(plainRepayment ? tr("记下还款", "Record repayment", "Rekod bayaran balik") : PurposeAnswer.action(purpose)) {
                if purpose == "ownTransfer", let notice { ownTransferRoute = .notice(notice) }
                else if purpose == "several" { dividing = true }
                else if purpose == "repayment" {
                    do {
                        previewRounding = acceptRounding ? roundingCandidate : 0
                        repaymentPreview = try model.ledger.previewIncomingRepayment(friend: friend, cents: (notice?.cents ?? 0) - previewRounding, date: date, selected: selectedDebts)
                        if plainRepayment { save() } else { reviewingRepayment = true }
                    } catch { self.error = error.localizedDescription }
                } else if purpose == "reimbursement" {
                    do {
                        reimbursementPreview = try model.ledger.previewReimbursement(cents: notice?.cents ?? 0, date: date, selected: reimbursementExpenseIDs, roundingCents: reimbursementRounding)
                        // Money above the claims becomes income: that is asked about. Otherwise the button said it all.
                        if reimbursementRounding > 0 { confirm = true } else { save() }
                    } catch { self.error = error.localizedDescription }
                } else { save() }
            }
                .buttonStyle(LedgerPrimaryActionStyle())
                .accessibilityIdentifier("notice.confirm")
                .disabled(!canConfirm)
                .pageRow(top: 3, bottom: 3)
        }
    }
    /// Somebody else's money, or my own cash: neither is income, so there is no budget to ask about.
    private func saveAside() {
        let id: String = id, purpose: String = purpose, owner: String = owner, date: Date = date, distinct: Bool = distinct
        let cents: Int = notice?.cents ?? 0
        model.perform(key: "notice-" + id, action: { ledger in
            try ledger.resolveNotice(id: id, purpose: purpose, party: owner, cents: cents, date: date, distinctConfirmed: distinct)
        }, completion: { _ in
            let words: String = purpose == "held" ? HeldWords.after(model.ledger.heldMoney(for: owner), name: owner) : ""
            model.showSaved(message: SavedWords.amount(cents, hidden: SavedWords.hidden), detail: words, moment: .received)
            finishReview()
        }, failure: { self.error = $0.localizedDescription })
    }
    /// The money belongs to an entry that exists: the purchase it came back from, or the same receipt noticed twice.
    private func saveLink() {
        guard let notice else { return }
        let id: String = id, purpose: String = purpose, relatedID: String = relatedID, date: Date = date, distinct: Bool = distinct
        let sender: String = (notice.party ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let party: String = sender.isEmpty ? sourceLabel(notice.provider) : sender
        let cents: Int = notice.cents ?? 0
        model.perform(key: "notice-" + id, action: { ledger in
            if purpose == "duplicate" { try ledger.dismissDuplicateTransactionNotice(id: id, originalNoticeID: relatedID) }
            else { try ledger.resolveNotice(id: id, purpose: purpose, party: party, cents: cents, date: date, relatedID: relatedID, distinctConfirmed: distinct) }
        }, completion: { _ in
            model.showSaved()
            finishReview()
        }, failure: { self.error = $0.localizedDescription })
    }
    private func save() {
        if purpose == "held" || purpose == "cash" { saveAside(); return }
        if purpose == "refund" || purpose == "duplicate" { saveLink(); return }
        let percent = IncomeBudgetSettings.autoPercent
        let purpose = self.purpose == "allowance" ? "income" : self.purpose
        let incomeKind = self.purpose == "allowance" ? IncomeKind.allowance : self.incomeKind
        model.perform(key: "notice-" + id, action: { [id, purpose, friend, date, distinct, selectedDebts, repaymentPreview, previewRounding, incomeKind, reimbursementExpenseIDs, reimbursementPreview, reimbursementRounding] (ledger: inout Ledger) throws -> IncomeBudgetOutcome? in
            if purpose == "repayment" {
                guard let notice = ledger.tngNotices.first(where: { $0.id == id }),
                      try ledger.previewIncomingRepayment(friend: friend, cents: (notice.cents ?? 0) - previewRounding, date: date, selected: selectedDebts) == repaymentPreview else {
                    throw reviewError("欠款已改变，请返回重新预览。", "Debts changed. Go back and review again.", "Hutang berubah. Kembali dan semak semula.")
                }
            }
            if purpose == "reimbursement" {
                guard let current = ledger.tngNotices.first(where: { $0.id == id }),
                      try ledger.previewReimbursement(cents: current.cents ?? 0, date: date, selected: reimbursementExpenseIDs, roundingCents: reimbursementRounding) == reimbursementPreview else {
                    throw LedgerError.invalid("Claims changed. Review again.")
                }
            }
            try ledger.resolveTNGIncoming(id: id, purpose: purpose, friend: friend, date: date, distinctConfirmed: distinct, selectedExpenseIDs: purpose == "repayment" ? selectedDebts : nil,
                                          incomeKind: purpose == "income" ? incomeKind : nil, roundingCents: purpose == "repayment" ? previewRounding : (purpose == "reimbursement" ? reimbursementRounding : 0), reimbursementExpenseIDs: purpose == "reimbursement" ? reimbursementExpenseIDs : nil)
            // Confirmed income, and money kept above a reimbursement, can go into a budget: same write, same rules, prompt afterwards.
            let earned = purpose == "income" || (purpose == "reimbursement" && reimbursementRounding > 0)
            return earned ? try ledger.settleNewIncome(source: IncomeSourceKey.notice(id), autoPercent: percent) : nil
        }, completion: { outcome in
            if let outcome { model.presentIncomeOutcome(outcome) }
            else {
                let payer: FriendBalance? = purpose == "repayment" ? model.friends.first { $0.id == friend } : nil
                let done: String = purpose == "repayment" ? SavedWords.amount(model.notice(id: id)?.cents ?? 0, hidden: SavedWords.hidden) : tr("用途已确认", "Purpose confirmed", "Tujuan disahkan")
                model.showSaved(message: done, detail: payer.map { SavedWords.friend($0, name: $0.name) } ?? "", moment: purpose == "repayment" ? .received : .saved(cents: nil))
            }
            // Recorded: this screen goes away by itself. Let the repayment sheet close first.
            if reviewingRepayment { finishAfterRepaymentSheet = true; reviewingRepayment = false } else { finishReview() }
        }, failure: { reviewingRepayment = false; self.error = $0.localizedDescription })
    }
    /// Close the add screen this was opened from, or go back to the list.
    private func finishReview() {
        if let finishEntry { finishEntry() } else { dismiss() }
    }
}

/// What a bank notice says, before any question about it: with whom, how much, through which account's app and when.
struct NoticeHeadline: View {
    @Environment(\.locale) private var uiLocale
    @EnvironmentObject private var model: LedgerModel
    let notice: TNGNotice
    private var party: String { (notice.party ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
    private var title: String {
        switch notice.accountDirection {
        case .incoming: return party.isEmpty ? tr("收到", "Money received", "Wang diterima") : tr("来自 \(party)", LocalizedPhrase("From \(party)"), "Daripada \(party)")
        case .outgoing: return party.isEmpty ? tr("付出", "Money sent", "Wang dihantar") : tr("付给 \(party)", LocalizedPhrase("To \(party)"), "Kepada \(party)")
        case .neutral: return party.isEmpty ? tr("方向待确认", "Direction unconfirmed", "Arah belum disahkan") : party
        }
    }
    private var facts: String {
        var parts: [String] = [sourceLabel(notice.provider) + (notice.accountSuffix.map { " ••••" + $0 } ?? ""), recordDay(notice.date)]
        if let time = recordTime(notice.date) { parts.append(time) }
        if let cents = try? model.ledger.foreignAmount(of: notice)?.myrCents() { parts.append(tr("约\u{00A0}\(money(cents))", LocalizedPhrase("about \(money(cents))"), "kira-kira \(money(cents))")) }
        return parts.joined(separator: " · ")
    }
    var body: some View {
        let _ = uiLocale.identifier
        let pending: Bool = ["pending", "transfer"].contains(notice.status)
        Section {
            // In the colours of the app that told of it, like that account's own card.
            let bank: BankIdentity = BankIdentity.of(name: notice.provider)
            let figure: DetailFigure = notice.cents.map { .cents($0) } ?? notice.writtenAmount.map { .written($0) } ?? .words(tr("金额看不清", "Amount not read", "Amaun tidak dibaca"))
            DetailCard(look: bank.look, title: title, line: facts, figure: figure) {
                BankMark(identity: bank)
            } note: { _ in
                Label(tngStatus(notice), systemImage: pending ? "clock.fill" : "checkmark.circle.fill").labelStyle(.tight)
            }
            .cardRow()
        }.listSectionSpacing(8)
    }
}

/// One answer to what money was for.
struct PurposeAnswer: Identifiable {
    let id: String
    let title: String
    /// The full name, as elsewhere in the app.
    let label: String
    let symbol: String
    let color: Color
    /// The same answer looks the same on every page; only money between friends reads differently in and out.
    static func answer(_ id: String, incoming: Bool) -> PurposeAnswer {
        switch id {
        case "duplicate":
            return PurposeAnswer(id: id, title: tr("同一笔", "Same entry", "Rekod sama"), label: tr("同一笔交易，不重复入账", "Same transaction, do not record again", "Transaksi sama, jangan rekod semula"), symbol: "doc.on.doc.fill", color: IslandPalette.berry)
        case "expense":
            return PurposeAnswer(id: id, title: tr("消费", "Expense", "Belanja"), label: EntryPurpose.expense.label, symbol: "cart.fill", color: IslandPalette.coral)
        case "loan":
            return PurposeAnswer(id: id, title: tr("借给别人", "Lent out", "Pinjamkan"), label: EntryPurpose.loan.label, symbol: "arrow.up.right", color: IslandPalette.lagoon)
        case "repayment":
            return PurposeAnswer(id: id, title: tr("对方还款", "Repayment", "Bayar balik"), label: EntryPurpose.repayment.label, symbol: "person.2.fill", color: IslandPalette.mint)
        case "settlement":
            return PurposeAnswer(id: id, title: incoming ? tr("对方还款", "Repayment", "Bayar balik") : tr("还给对方", "Paid back", "Bayar semula"), label: EntryPurpose.settlement.label, symbol: "person.2.fill", color: IslandPalette.mint)
        case "friendRefund":
            return PurposeAnswer(id: id, title: tr("退给对方", "Gave back", "Pulangkan"), label: EntryPurpose.friendRefund.label, symbol: "arrow.uturn.right", color: IslandPalette.lavender)
        case "income":
            return PurposeAnswer(id: id, title: tr("收入", "Income", "Pendapatan"), label: EntryPurpose.income.label, symbol: "briefcase.fill", color: IslandPalette.sky)
        case "allowance":
            return PurposeAnswer(id: id, title: tr("生活费", "Allowance", "Sara hidup"), label: IncomeKind.allowance.label, symbol: "house.fill", color: IslandPalette.pumpkin)
        case "reimbursement":
            return PurposeAnswer(id: id, title: tr("报销", "Claim paid", "Tuntutan"), label: EntryPurpose.reimbursement.label, symbol: "doc.text.fill", color: IslandPalette.lavender)
        case "refund":
            return PurposeAnswer(id: id, title: tr("退款", "Refund", "Dipulangkan"), label: EntryPurpose.refund.label, symbol: "arrow.uturn.left", color: IslandPalette.lagoon)
        case "ownTransfer":
            return PurposeAnswer(id: id, title: incoming ? tr("自己转入", "Own transfer", "Akaun sendiri") : tr("自己转账", "Own transfer", "Akaun sendiri"), label: EntryPurpose.ownTransfer.label, symbol: "arrow.left.arrow.right", color: IslandPalette.leaf)
        case "paidFor":
            return PurposeAnswer(id: id, title: tr("帮别人付", "For someone", "Untuk orang"), label: EntryPurpose.paidFor.label, symbol: "bag.fill", color: IslandPalette.lavender)
        case "split":
            return PurposeAnswer(id: id, title: tr("和人分账", "Split it", "Bahagi bil"), label: tr("和别人分账", "Split with others", "Bahagi dengan orang lain"), symbol: "chart.pie.fill", color: IslandPalette.berry)
        case "held", "credit":
            return PurposeAnswer(id: id, title: tr("帮人代收", "Someone else's", "Wang orang"), label: tr("别人的钱，代收待转交", "Someone else's money, to pass on", "Wang orang lain, untuk diserahkan"), symbol: "tray.full.fill", color: IslandPalette.pumpkin)
        case "passOn":
            return PurposeAnswer(id: id, title: tr("转交代收", "Passed on", "Serahkan"), label: EntryPurpose.passOn.label, symbol: "paperplane.fill", color: IslandPalette.sky)
        case "cash", "cashIn":
            return PurposeAnswer(id: id, title: tr("自己的现金", "My own cash", "Tunai sendiri"), label: tr("自己的现金存入银行", "My own cash, paid in", "Tunai sendiri, didepositkan"), symbol: "building.columns.fill", color: IslandPalette.lagoon)
        case "cashOut":
            return PurposeAnswer(id: id, title: tr("取现金", "Cash out", "Keluar tunai"), label: EntryPurpose.cashOut.label, symbol: "banknote.fill", color: IslandPalette.mint)
        case "several", "receipt":
            return PurposeAnswer(id: id, title: tr("分几份", "Several things", "Beberapa"), label: tr("一笔钱，几个用途", "Several things in one", "Beberapa tujuan dalam satu"), symbol: "arrow.triangle.branch", color: IslandPalette.leaf)
        default:
            return PurposeAnswer(id: id, title: tr("忽略", "Ignore", "Abaikan"), label: tr("忽略", "Ignore", "Abaikan"), symbol: "eye.slash.fill", color: IslandPalette.pebble)
        }
    }
    /// The button under the answers says what it is about to do, so nothing has to be confirmed twice.
    static func action(_ purpose: String) -> String {
        switch purpose {
        case "": return tr("请先选择用途", "Choose an answer above", "Pilih jawapan di atas")
        case "expense": return tr("编辑完整账目", "Edit full entry", "Edit rekod penuh")
        case "ownTransfer": return tr("选择账户", "Choose accounts", "Pilih akaun")
        case "loan": return tr("记为借出", "Record as lent", "Rekod sebagai pinjaman")
        case "income": return tr("记为收入", "Record as income", "Rekod sebagai pendapatan")
        case "allowance": return tr("记为生活费", "Record as allowance", "Rekod sebagai sara hidup")
        case "refund": return tr("记录退款", "Record refund", "Rekod bayaran balik")
        case "reimbursement": return tr("记录报销到账", "Record claim payment", "Rekod bayaran tuntutan")
        case "repayment": return tr("核对还款分配", "Review repayment", "Semak bayaran balik")
        case "paidFor": return tr("选择帮谁付", "Say who it was for", "Nyatakan untuk siapa")
        case "split": return tr("选择和谁分", "Choose who shares it", "Pilih siapa yang berkongsi")
        case "held": return tr("记为代收", "Record as held for them", "Rekod sebagai dipegang")
        case "passOn": return tr("记为已转交", "Record as passed on", "Rekod sebagai diserahkan")
        case "cash": return tr("记为存现金", "Record as cash paid in", "Rekod sebagai deposit tunai")
        case "cashOut": return tr("记为取现金", "Record as cash drawn", "Rekod sebagai tunai dikeluarkan")
        case "several": return tr("分成几份", "Divide it", "Bahagikan")
        case "duplicate": return tr("不重复入账", "Don’t record it twice", "Jangan rekod dua kali")
        case "ignore", "ignored": return tr("忽略这条通知", "Ignore this notice", "Abaikan notifikasi ini")
        default: return tr("确认处理", "Confirm transaction", "Sahkan transaksi")
        }
    }
}

/// The answer that brought someone here, with a way to choose another.
struct ChosenPurposeRow: View {
    let answer: PurposeAnswer
    let change: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    var body: some View {
        let words: AnyLayout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 12))
        Button(action: change) {
            HStack(spacing: 12) {
                IslandIconTile(symbol: answer.symbol, color: answer.color, size: 34)
                words {
                    Text(answer.label).fontWeight(.semibold).frame(maxWidth: .infinity, alignment: .leading)
                    Text(tr("更改", "Change", "Tukar")).foregroundStyle(IslandTheme.quiet).fixedSize()
                }
            }
            .contentShape(Rectangle())
        }
        .rowInk()
        .accessibilityIdentifier("notice.purpose.change")
    }
}

/// The answers as tiles, three beside each other; two at the largest text sizes.
struct PurposeTiles: View {
    let answers: [PurposeAnswer]
    @Binding var selection: String
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    var body: some View {
        let columns: [GridItem] = Array(repeating: GridItem(.flexible(), spacing: 4, alignment: .top), count: typeSize.isAccessibilitySize ? 2 : 3)
        LazyVGrid(columns: columns, spacing: 14) {
            ForEach(answers) { answer in
                let chosen: Bool = answer.id == selection
                Button { selection = answer.id } label: {
                    ChoiceTile(title: answer.title, symbol: answer.symbol, color: answer.color, chosen: chosen)
                }
                .accessibilityLabel(answer.label)
                .accessibilityAddTraits(chosen ? .isSelected : [])
                .accessibilityIdentifier("notice.purpose." + answer.id)
            }
        }
        .buttonStyle(TilePressStyle())
        .animation(reduceMotion ? nil : YueJiMotion.pop, value: selection)
        .yuejiHaptic(.selection, trigger: selection)
    }
}

/// What kind of income it was. An allowance has a tile of its own, so it isn't listed here again.
struct IncomeKindPicker: View {
    @Binding var selection: IncomeKind
    var body: some View {
        Picker(tr("收入类型", "Income type", "Jenis pendapatan"), selection: $selection) {
            ForEach(IncomeKind.allCases.filter { $0 != .allowance }) { Text($0.label).tag($0) }
        }
    }
}

/// What money that came in was for, one tap away. Every answer is here once, and nowhere else on the page.
struct IncomingPurposeGrid: View {
    let possibleDuplicate: Bool
    @Binding var selection: String
    static func choices(possibleDuplicate: Bool) -> [String] {
        (possibleDuplicate ? ["duplicate"] : []) + ["repayment", "income", "allowance", "reimbursement", "refund", "held", "several", "cash", "ownTransfer", "ignored"]
    }
    @Environment(\.locale) private var uiLocale
    var body: some View {
        let _ = uiLocale.identifier
        let ids: [String] = Self.choices(possibleDuplicate: possibleDuplicate)
        PurposeTiles(answers: ids.map { PurposeAnswer.answer($0, incoming: true) }, selection: $selection)
    }
}

/// What a payment or an unclear notice was: the usual answers as tiles, money that came in after all behind one more tap.
struct NoticePurposeGrid: View {
    let kind: String
    let possibleDuplicate: Bool
    @Binding var selection: String
    @Environment(\.locale) private var uiLocale
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @State private var showsOthers = false
    /// Everything that can be chosen for a notice; `others` waits until it is asked for.
    static func choices(kind: String, possibleDuplicate: Bool) -> (usual: [String], others: [String]) {
        let duplicate: [String] = possibleDuplicate ? ["duplicate"] : []
        switch kind {
        case "payment", "transfer":
            return (duplicate + ["expense", "split", "paidFor", "settlement", "loan", "passOn", "ownTransfer", "cashOut", "ignore"], ["friendRefund", "refund", "income", "allowance", "reimbursement"])
        default:
            return (duplicate + ["expense", "paidFor", "loan", "income", "held", "several", "cash", "cashOut", "ownTransfer", "split", "passOn", "ignore"], ["refund", "reimbursement", "allowance"])
        }
    }
    var body: some View {
        let _ = uiLocale.identifier
        let choices: (usual: [String], others: [String]) = Self.choices(kind: kind, possibleDuplicate: possibleDuplicate)
        let open: Bool = showsOthers || choices.others.contains(selection)
        let ids: [String] = open ? choices.usual + choices.others : choices.usual
        VStack(spacing: 14) {
            PurposeTiles(answers: ids.map { PurposeAnswer.answer($0, incoming: kind == "incoming") }, selection: $selection)
            if !choices.others.isEmpty && !open {
                Button { withAnimation(reduceMotion ? nil : YueJiMotion.content) { showsOthers = true } } label: {
                    HStack(spacing: 5) {
                        Text(tr("其他用途", "Other answers", "Jawapan lain"))
                        Image(systemName: "chevron.down").font(.caption2.weight(.semibold))
                    }
                    .font(.subheadline.weight(.medium)).foregroundStyle(IslandTheme.quiet)
                    .frame(maxWidth: .infinity, minHeight: 32).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("notice.purpose.others")
            }
        }
        .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
    }
}

/// The entries a refund or a second notice can belong to, the likeliest first: one tap chooses, the rest wait below.
struct LinkedEntryRows: View {
    @EnvironmentObject private var model: LedgerModel
    @Environment(\.locale) private var uiLocale
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    let entries: [Expense]
    var notices: [TNGNotice] = []
    @Binding var selection: String
    @State private var search = ""
    @State private var shown = 4
    /// The same shop says more than the same amount; both together is as sure as it gets.
    static func likeness(_ entry: Expense, party: String, cents: Int) -> Int {
        let name: String = merchantIdentity(party)
        let sameShop: Bool = !name.isEmpty && merchantIdentity(entry.merchant) == name
        return (sameShop ? 2 : 0) + (entry.cents - entry.refunded == cents ? 1 : 0)
    }
    static func ranked(_ entries: [Expense], party: String, cents: Int) -> [Expense] {
        let scored: [(entry: Expense, score: Int)] = entries.map { ($0, likeness($0, party: party, cents: cents)) }
        return scored.sorted { $0.score == $1.score ? $0.entry.date > $1.entry.date : $0.score > $1.score }.map(\.entry)
    }
    private var found: [Expense] {
        let words: String = search.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty else { return entries }
        return entries.filter { entry in
            entry.displayName.localizedCaseInsensitiveContains(words) || entry.merchant.localizedCaseInsensitiveContains(words)
                || Currency.input(entry.cents, "MYR").hasPrefix(words)
        }
    }
    private func row(id: String, title: String, facts: String, cents: Int) -> some View {
        let chosen: Bool = id == selection
        return Button { selection = chosen ? "" : id } label: {
            HStack(spacing: 12) {
                Image(systemName: chosen ? "checkmark.circle.fill" : "circle")
                    .font(.title2).foregroundStyle(chosen ? IslandTheme.accent : Color(uiColor: .tertiaryLabel))
                    .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).fontWeight(.semibold).lineLimit(2)
                    Text(facts).font(.footnote).foregroundStyle(IslandTheme.quiet)
                }
                Spacer(minLength: 0)
                Text(money(cents)).fontWeight(.semibold).monospacedDigit().fixedSize()
            }
            .contentShape(Rectangle())
        }
        .rowInk()
        .accessibilityAddTraits(chosen ? .isSelected : [])
        .accessibilityIdentifier("notice.linked")
    }
    var body: some View {
        let _ = uiLocale.identifier
        let found: [Expense] = self.found
        let visible: [Expense] = found.enumerated().filter { $0.offset < shown || $0.element.id == selection }.map(\.element)
        if entries.count > 8 {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(IslandTheme.quiet).accessibilityHidden(true)
                TextField(tr("搜索商户或金额", "Search by shop or amount", "Cari kedai atau amaun"), text: $search)
                    .autocorrectionDisabled().submitLabel(.search)
                    .accessibilityIdentifier("notice.linked.search")
            }
        }
        ForEach(notices) { notice in
            row(id: notice.id, title: (notice.party ?? "").isEmpty ? sourceLabel(notice.provider) : notice.party ?? "",
                facts: sourceLabel(notice.provider) + " · " + recordDay(notice.date), cents: notice.cents ?? 0)
        }
        ForEach(visible) { entry in
            row(id: entry.id, title: entry.displayName, facts: entry.categorySummary + " · " + recordDay(entry.date), cents: entry.cents)
        }
        if notices.isEmpty && found.isEmpty {
            Text(tr("没有相符的账目，请核对金额和日期。", "No matching entry. Check the amount and the date.", "Tiada rekod sepadan. Semak amaun dan tarikh.")).foregroundStyle(IslandTheme.quiet)
        }
        if found.count > visible.count {
            Button(tr("显示更多", "Show more", "Tunjuk lagi")) { withAnimation(reduceMotion ? nil : YueJiMotion.rows) { shown += 10 } }
                .accessibilityIdentifier("notice.linked.more")
        }
    }
}

/// A field with its name beside it, so a filled-in form still says what each value is.
struct NamedField<Field: View>: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let name: String
    var unit: String? = nil
    @ViewBuilder let field: () -> Field
    var body: some View {
        let large: Bool = typeSize.isAccessibilitySize
        let layout: AnyLayout = large ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
        layout {
            Text(name).foregroundStyle(large ? IslandTheme.quiet : Color.primary).fixedSize(horizontal: !large, vertical: true).accessibilityHidden(true)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                if let unit { Text(unit).foregroundStyle(IslandTheme.quiet).frame(maxWidth: large ? nil : .infinity, alignment: .trailing) }
                field()
                    .multilineTextAlignment(large ? .leading : .trailing)
                    .fixedSize(horizontal: unit != nil, vertical: false)
                    .accessibilityLabel(name)
            }
        }
    }
}

/// The usual one, holding words or a number. A name that is only the box's own grey hint is gone once the box is filled.
struct NamedTextField: View {
    let title: String
    @Binding var text: String
    var hint = "0.00"
    var keyboard: UIKeyboardType = .decimalPad
    static var optional: String { tr("选填", "Optional", "Pilihan") }
    var body: some View {
        NamedField(name: title) { TextField(hint, text: $text).keyboardType(keyboard) }
    }
}

struct TNGStatusFeedback: View {
    @Environment(\.locale) private var uiLocale
    let notice: TNGNotice
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    var body: some View {
        let _ = uiLocale.identifier
        Label(tngStatus(notice), systemImage: notice.status == "pending" ? "clock" : "checkmark.circle.fill")
            .font(.headline).foregroundStyle(notice.status == "pending" ? IslandPalette.pumpkin : IslandPalette.mint)
            .contentTransition(.opacity)
            .animation(reduceMotion || !ElegantMotion.enabled ? nil : YueJiMotion.content, value: notice.status)
    }
}

struct NoticeResolutionSection: View {
    @Environment(\.locale) private var uiLocale
    @EnvironmentObject var model: LedgerModel
    let notice: TNGNotice
    @State private var confirm = false
    var body: some View {
        let _ = uiLocale.identifier
        Section(titled: tr("已确认关联", "Confirmed link", "Pautan disahkan")) {
            Text(tngStatus(notice))
            if let relatedID = notice.relatedRecordID {
                if let entry = model.expense(id: relatedID) {
                    Text(entry.displayName + " · " + money(entry.cents))
                    NavigationLink(tr("查看关联消费", "View linked expense", "Lihat belanja dipautkan")) { ExpenseDetailView(id: relatedID, embeddedInNavigation: true) }
                } else if let other = model.ledger.tngNotices.first(where: { $0.id == relatedID }) {
                    Text(sourceLabel(other.provider) + " · " + money(other.cents ?? 0))
                } else { Text(tr("关联记录已删除或清理。", "The linked record has been deleted or cleared.", "Rekod dipautkan telah dipadam atau dikosongkan.")) }
            }
            Button(tr("撤销关联并重新确认", "Remove link and review again", "Batalkan pautan dan semak semula")) { confirm = true }
                .confirmationDialog(tr("撤销关联？关联退款会一并撤销；充值配对会重新待确认。", "Remove this link? Linked refunds will be undone and paired top-ups will need review again.", "Batalkan pautan ini? Bayaran balik dipautkan akan dibatalkan dan pasangan tambah nilai perlu disemak semula."), isPresented: $confirm, titleVisibility: .visible) {
                    Button(tr("确认撤销", "Confirm undo", "Sahkan pembatalan"), role: .destructive) { model.perform(key: "notice-" + notice.id, action: { [notice] in try $0.reopenResolvedNotice(id: notice.id) }, completion: { _ in model.showSaved(moment: .returned) }) }
                }
        }
    }
}

struct NoticeExpenseEditor: View {
    @EnvironmentObject var model: LedgerModel
    let notice: TNGNotice
    /// Opens with the friends to share it with.
    var split = false
    var onSaved: (() -> Void)? = nil
    private var draft: Expense {
        var entry = Expense(bankAccountID: notice.bankAccountID, merchant: notice.party ?? "",
                            cents: notice.cents ?? 0, date: min(notice.date, Date()),
                            category: model.ledger.merchantCategories[friendKey(notice.party ?? "")] ?? guessCategory(notice.party ?? "", description: notice.body),
                            source: notice.provider, transactionReference: notice.bankReference)
        if let paid = model.ledger.foreignAmount(of: notice) { entry.foreign = paid; entry.cents = (try? paid.myrCents()) ?? 0 }
        entry.place = notice.place
        entry.note = notice.note
        entry.timeSource = notice.usesReceivedDate ? "notification" : "supplied"
        return entry
    }
    var body: some View {
        ExpenseEditor(original: nil, initialDraft: draft, pendingNotice: notice, startWithSplit: split, onSaved: onSaved)
    }
}

struct FinancialNoticeReviewView: View {
    @State private var transferNotice: TNGNotice?
    @Environment(\.locale) private var uiLocale
    @EnvironmentObject var model: LedgerModel
    @Environment(\.dismiss) private var dismiss
    let id: String
    var initialPurpose: String = ""
    @State private var purpose = ""
    @State private var party = ""
    @State private var amount = ""
    @State private var date = Date()
    @State private var category = "其他"
    @State private var remember = true
    @State private var relatedID = ""
    @State private var reimbursementExpenseIDs = Set<String>()
    /// What arrived above the chosen claims; it is kept as extra income.
    private var reimbursementRounding: Int { model.ledger.reimbursementRounding(cents: (try? toCents(amount)) ?? 0, selected: reimbursementExpenseIDs) }
    @State private var distinct = false
    @State private var initialized = false
    @State private var editingNotice: TNGNotice?
    @State private var error: String?
    @State private var itemDrafts: [ExpenseItemDraft] = []
    @State private var incomeKind: IncomeKind = .other
    @State private var refundArrived = false
    @State private var paidForNotice: TNGNotice?
    @State private var dividing = false
    private var account: BankAccount? { notice?.bankAccountID.flatMap { id in model.ledger.bankAccounts.first { $0.id == id } } }
    private var typedCents: Int { (try? toCents(amount)) ?? 0 }
    private var held: HeldMoney? { model.ledger.heldMoney.first { $0.id == relatedID } }
    /// These go on to a page of their own, which asks for the rest.
    private static let goesOn: Set<String> = ["expense", "split", "paidFor", "several", "ownTransfer"]
    /// Opened for one purpose, the page shows just that until another one is asked for.
    @State private var changesPurpose = false
    private var notice: TNGNotice? { model.notice(id: id) }
    private var purposeNote: String? {
        switch purpose {
        case "expense": return tr("下一步核对商户、分类和分账，再保存。", "Next, check the merchant, category and any split, then save.", "Seterusnya semak peniaga, kategori dan bahagian, kemudian simpan.")
        case "income": return tr("工资、兼职、奖金等真正赚到的钱。", "Money you earned, such as salary, part-time work or a bonus.", "Wang yang anda peroleh, seperti gaji, kerja sambilan atau bonus.")
        case "split": return tr("下一步选一起分的人，各付多少会自动算好。", "Next, choose who shares it. Each share is worked out for you.", "Seterusnya pilih siapa yang berkongsi. Setiap bahagian dikira untuk anda.")
        case "paidFor": return tr("商户照记，但不算你的消费，对方欠你全额。", "The shop is kept, but it isn't your spending: they owe you all of it.", "Kedai direkod, tetapi ia bukan belanja anda: mereka berhutang semuanya.")
        case "several": return tr("例如一部分是别人的，剩下的是你的收入。", "For example, part of it is someone else's and the rest is your income.", "Contohnya, sebahagian wang orang lain dan selebihnya pendapatan anda.")
        case "held":
            if account == nil { return accountNote }
            return tr("余额会增加，但不算收入。转给对方后，再记“转交代收的钱”。", "Your balance goes up, but it isn't income. Once you send it on, record Pass on held money.", "Baki anda bertambah, tetapi ia bukan pendapatan. Selepas menghantarnya, rekod Serahkan wang dipegang.")
        case "passOn":
            if model.ledger.heldMoney.isEmpty { return tr("还没有替别人保管的钱。先把收到的那笔记为“帮人代收”。", "You aren't holding anyone's money yet. First mark the money that came in as someone else's.", "Anda belum memegang wang sesiapa. Tandakan dahulu wang yang masuk sebagai wang orang lain.") }
            if account == nil { return accountNote }
            if let held, typedCents > held.cents {
                let most: String = money(held.cents)
                return tr("你替 \(held.person) 保管的只有 \(most)。", LocalizedPhrase("You hold only \(most) for \(held.person)."), "Anda hanya memegang \(most) untuk \(held.person).")
            }
            return tr("余额会减少，但不算你的消费。", "Your balance goes down, but it isn't your spending.", "Baki anda berkurang, tetapi ia bukan belanja anda.")
        case "cash", "cashOut":
            guard let account else { return accountNote }
            if Ledger.isCash(account) { return tr("请选择银行账户，不是现金账户。", "Choose the bank account, not Cash.", "Pilih akaun bank, bukan Tunai.") }
            if purpose == "cash" { return tr("从“现金”转到银行，不算收入。", "It moves from Cash to the bank, and isn't income.", "Ia berpindah dari Tunai ke bank, dan bukan pendapatan.") }
            return tr("从银行转到“现金”，不算消费。用现金付款时，付款账户选“现金”。", "It moves from the bank to Cash, and isn't spending. When you pay with it, choose Cash as the account.", "Ia berpindah dari bank ke Tunai, dan bukan belanja. Apabila membayar dengannya, pilih Tunai sebagai akaun.")
        case "ownTransfer": return tr("下一步选择转出和转入账户，只有一边通知也可以。", "Next, choose both accounts. One notification is enough.", "Seterusnya pilih kedua-dua akaun. Satu notifikasi memadai.")
        default: return nil
        }
    }
    private var accountNote: String { tr("请在下面选择银行账户。", "Choose the bank account below.", "Pilih akaun bank di bawah.") }
    /// The only entry it can reasonably be is ticked already; the person still says yes.
    private var likelyLink: String {
        switch purpose {
        case "refund", "duplicate":
            return NoticeLinks.likely(model, notice: notice, purpose: purpose, party: party, cents: typedCents, date: date)
        case "passOn":
            let all: [HeldMoney] = model.ledger.heldMoney
            // Sent to the very person, or else the same amount.
            let named: [HeldMoney] = all.filter { friendKey($0.person) == friendKey(party) }
            if named.count == 1 { return named[0].id }
            let same: [HeldMoney] = all.filter { $0.cents == typedCents }
            if same.count == 1 { return same[0].id }
            return all.count == 1 ? all[0].id : ""
        default: return ""
        }
    }
    private var canContinue: Bool {
        guard let notice, !purpose.isEmpty else { return false }
        if notice.possibleDuplicate && !distinct && !["ignore", "duplicate", "ownTransfer", "paidFor", "several"].contains(purpose) { return false }
        switch purpose {
        case "cash", "cashOut": return typedCents > 0 && !(account.map { Ledger.isCash($0) } ?? true)
        case "held": return typedCents > 0 && account != nil && !friendKey(party).isEmpty
        case "passOn": return typedCents > 0 && account != nil && typedCents <= (held?.cents ?? 0)
        case "several": return account != nil
        case "refund": return !relatedID.isEmpty && (!ExpectedRefundSection.promised(notice) || (refundArrived && notice.bankAccountID != nil))
        case "duplicate": return !relatedID.isEmpty
        case "reimbursement":
            return (try? model.ledger.previewReimbursement(cents: (try? toCents(amount)) ?? 0, date: date, selected: reimbursementExpenseIDs, roundingCents: reimbursementRounding)) != nil
        default: return true
        }
    }
    /// A purchase and a transfer go on to their own form; everything else is saved right here.
    private func proceed() {
        guard let notice else { return }
        switch purpose {
        case "ownTransfer": transferNotice = notice
        case "expense", "split": editingNotice = notice
        case "paidFor": paidForNotice = notice
        case "several": dividing = true
        case "reimbursement":
            do { save(claims: try model.ledger.previewReimbursement(cents: toCents(amount), date: date, selected: reimbursementExpenseIDs, roundingCents: reimbursementRounding)) }
            catch { self.error = error.localizedDescription }
        default: save()
        }
    }
    private func save(claims: [ReimbursementAllocation] = []) {
        let drafts = itemDrafts
        let percent = IncomeBudgetSettings.autoPercent
        let purpose = self.purpose == "allowance" ? "income" : self.purpose
        let incomeKind = self.purpose == "allowance" ? IncomeKind.allowance : self.incomeKind
        let person: String = purpose == "passOn" ? held?.person ?? "" : party
        model.perform(key: "notice-" + id, action: { [id, purpose, party, amount, date, category, remember, relatedID, incomeKind, distinct, reimbursementExpenseIDs, claims, reimbursementRounding] (ledger: inout Ledger) throws -> IncomeBudgetOutcome? in
            if purpose == "ignore" { try ledger.excludeTNG(id: id) }
            else if purpose == "duplicate" {
                if ledger.tngNotices.contains(where: { $0.id == relatedID }) {
                    try ledger.dismissDuplicateTransactionNotice(id: id, originalNoticeID: relatedID)
                } else { try ledger.dismissDuplicateNotice(id: id, expenseID: relatedID) }
            }
            else if purpose == "reimbursement" {
                guard try ledger.previewReimbursement(cents: toCents(amount), date: date, selected: reimbursementExpenseIDs, roundingCents: reimbursementRounding) == claims else { throw LedgerError.invalid("Claims changed. Review again.") }
                try ledger.resolveNotice(id: id, purpose: purpose, party: party, cents: toCents(amount), date: date, distinctConfirmed: distinct, reimbursementExpenseIDs: reimbursementExpenseIDs, reimbursementRoundingCents: reimbursementRounding)
            }
            else { try ledger.resolveNotice(id: id, purpose: purpose, party: party, cents: toCents(amount), date: date, category: category, remember: remember, relatedID: relatedID.isEmpty ? nil : relatedID, items: purpose == "expense" ? try drafts.map { try $0.savedItem() } : [], incomeKind: purpose == "income" ? incomeKind : nil, distinctConfirmed: distinct) }
            let earned = purpose == "income" || (purpose == "reimbursement" && reimbursementRounding > 0)
            return earned ? try ledger.settleNewIncome(source: IncomeSourceKey.notice(id), autoPercent: percent) : nil
        }, completion: { outcome in
            if let outcome { model.presentIncomeOutcome(outcome) }
            else if purpose == "held" || purpose == "passOn" { model.showSaved(detail: HeldWords.after(model.ledger.heldMoney(for: person), name: person)) }
            else { model.showSaved() }
            dismiss()
        }, failure: { self.error = $0.localizedDescription })
    }
    /// The amount and name are in the headline until there is an answer they can be changed for.
    @ViewBuilder private var typedFields: some View {
        if purpose == "passOn" {
            HeldMoneyRows(held: model.ledger.heldMoney, selection: relatedID) { relatedID = $0.id }
        } else if !["cash", "cashOut"].contains(purpose) {
            let name: String = purpose == "loan" ? tr("借款人", "Borrower", "Peminjam") : (purpose == "held" ? tr("谁的钱", "Whose money", "Wang siapa") : tr("名称", "Name", "Nama"))
            NamedField(name: name) {
                TextField(purpose == "held" ? tr("姓名", "Name", "Nama") : tr("商户 / 对方 / 用途", "Merchant / recipient / purpose", "Peniaga / pihak lain / tujuan"), text: $party)
            }
        }
        NamedField(name: tr("金额", "Amount", "Amaun"), unit: "RM") {
            TextField("0.00", text: $amount).keyboardType(.decimalPad).monospacedDigit()
        }
        DatePicker(tr("日期", "Date", "Tarikh"), selection: $date, in: ...Date())
    }
    var body: some View {
        let _ = uiLocale.identifier
        Form {
            if let notice {
                NoticeHeadline(notice: notice)
                TransferMatchSection(notice: notice, chooseAccounts: { transferNotice = notice }, onLinked: { dismiss() })
                Section {
                    if initialPurpose.isEmpty || changesPurpose {
                        NoticePurposeGrid(kind: notice.kind, possibleDuplicate: notice.possibleDuplicate, selection: $purpose).padding(.vertical, 4)
                    } else {
                        ChosenPurposeRow(answer: PurposeAnswer.answer(purpose, incoming: notice.kind == "incoming")) { changesPurpose = true }
                    }
                    if !Self.goesOn.contains(purpose) && !["", "settlement", "friendRefund", "ignore"].contains(purpose) { typedFields }
                    if purpose == "income" {
                        IncomeKindPicker(selection: $incomeKind)
                    }
                    if notice.possibleDuplicate && !["ignore", "duplicate", "ownTransfer", "settlement", "friendRefund", "paidFor", "several"].contains(purpose) {
                        Toggle(tr("已核对，这是另一笔真实交易", "Checked: this is a separate real transaction", "Disemak: ini transaksi sebenar yang berasingan"), isOn: $distinct)
                    }
                    if purpose == "settlement" {
                        NavigationLink(tr("选择对象", "Choose a person", "Pilih orang")) { NoticeSettlementFriendView(noticeID: id) }
                    } else if purpose == "friendRefund" {
                        NavigationLink(tr("选择退款账单", "Choose refunded expenses", "Pilih belanja dipulangkan")) {
                            RefundFriendPaymentView(initialNoticeID: id)
                        }
                    }
                } header: {
                    if initialPurpose.isEmpty || changesPurpose { DashboardSectionHeader(title: tr("这是什么交易？", "What is this transaction?", "Apakah transaksi ini?")) }
                } footer: {
                    if let purposeNote { Text(purposeNote).foregroundStyle(IslandTheme.quiet) }
                }
                if purpose == "reimbursement" {
                    Section {
                        ReimbursementMatchFields(party: party, cents: (try? toCents(amount)) ?? 0, selected: $reimbursementExpenseIDs)
                    }
                }
                if purpose == "refund" || purpose == "duplicate" {
                    NoticeLinkSection(notice: notice, purpose: purpose, party: party, cents: typedCents, date: date, selection: $relatedID)
                }
                NoticeAccountSection(notice: notice)
                if !["settlement", "friendRefund"].contains(purpose) {
                if purpose == "refund" { ExpectedRefundSection(notice: notice, relatedID: relatedID, arrived: $refundArrived) }
                Section {
                    Button(PurposeAnswer.action(purpose), action: proceed)
                        .buttonStyle(LedgerPrimaryActionStyle())
                        .disabled(!canContinue)
                        .accessibilityIdentifier("notice.confirm")
                        .pageRow(top: 3, bottom: 3)
                }
                }
                SettlementNoticeSection(notice: notice)
                NoticeDetailsSection(notice: notice)
                if !notice.byHand { NoticeSourceSection(notice: notice) }
            } else { Text(tr("通知已删除或清理。", "The notification has been deleted or cleared.", "Notifikasi telah dipadam atau dikosongkan.")) }
        }.yuejiListSurface().numberPadBar().disabled(model.isWorking("notice-" + id))
            .moonAtWork(model.isWorking("notice-" + id), tr("正在保存", "Saving", "Menyimpan"))
            .navigationTitle(tr("确认通知", "Review notification", "Semak notifikasi")).navigationBarTitleDisplayMode(.inline)
            .modifier(AutomaticRecordDeletion(notice: notice, detail: true))
            .sheet(item: $transferNotice, onDismiss: {
                if notice?.resolution == "ownTransfer" { dismiss() }
            }) { BankTransferEditor(notice: $0) }
            .sheet(item: $editingNotice) { notice in
                NoticeExpenseEditor(notice: notice, split: purpose == "split") { dismiss() }
                    .environmentObject(model)
            }
            .sheet(item: $paidForNotice) { notice in
                NavigationStack { LendingEntryView(entryType: .constant("paidFor"), notice: notice, showsTypePicker: false, onSaved: { dismiss() }) }
            }
            .sheet(isPresented: $dividing, onDismiss: {
                if notice?.status != "pending" { dismiss() }
            }) { NavigationStack { ReceiptAllocationView(noticeID: id, asks: true) } }
            .onAppear {
                guard !initialized, let n = notice else { return }; initialized = true
                party = n.party ?? ""; amount = n.cents.map { Currency.input($0, "MYR") } ?? ""; date = min(n.date, Date())
                category = model.ledger.merchantCategories[friendKey(party)] ?? guessCategory(party, description: n.body)
                if let expected = n.expectedRefundExpenseID { relatedID = expected }
                let text = (n.title + " " + n.body).lowercased()
                if text.contains("refund") || text.contains("reversed") { purpose = "refund" }
                else if text.contains("reload") || text.contains("top-up") || text.contains("top up") { purpose = "ownTransfer" }
                // Incoming money is never assumed to be income: the person chooses its purpose.
                else if n.kind == "payment" { purpose = "expense" }
                else if n.kind == "unknown", cashMachineMove(text) == .out { purpose = "cashOut" }
                if n.possibleDuplicate { purpose = "duplicate" }
                if !initialPurpose.isEmpty { purpose = initialPurpose }
            }
            .onChange(of: purpose) { _, _ in relatedID = likelyLink }
            .task {
                guard let notice, notice.cents == nil, let paid = notice.foreign else { return }
                if model.ledger.rates[paid.code] == nil, !model.isPreview, (try? await AutomaticRates.shared.refresh(paid.code)) != nil { await model.refresh(postRecurring: false) }
                if amount.isEmpty, let cents = try? model.ledger.foreignAmount(of: notice)?.myrCents() { amount = Currency.input(cents, "MYR") }
            }
            .alert(tr("无法处理", "Unable to process", "Tidak dapat diproses"), isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) { Button("OK") {} } message: { Text(error ?? "") }
    }
}
