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

struct RatesView: View {
    @Environment(\.locale) private var uiLocale
    @EnvironmentObject var model: LedgerModel
    @State private var currency = "USD"
    @State private var rate = ""
    @State private var quote: RateQuote?
    @State private var busy = false
    @State private var rateRequest = UUID()
    @State private var initialized = false
    @State private var error: String?
    var body: some View {
        let _ = uiLocale.identifier
        Form {
            Section {
                Picker(tr("币种", "Currency", "Mata wang"), selection: $currency) { ForEach(Currency.codes.filter { $0 != "MYR" }, id: \.self) { Text($0).tag($0) } }.disabled(busy)
                    .onChange(of: currency) { _, _ in load() }
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("1 \(currency) =").foregroundStyle(IslandTheme.quiet)
                    TextField("0.00", text: $rate).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                        .font(.title2.weight(.semibold)).monospacedDigit()
                        .accessibilityLabel(tr("每单位外币折合 MYR", "MYR per foreign unit", "MYR bagi setiap unit asing"))
                        .accessibilityIdentifier("rates.value")
                    Text("RM").foregroundStyle(IslandTheme.quiet)
                }
                if let q = quote { Text(sourceLabel(q.source) + " · " + dateLabel(q.date)).font(.footnote).foregroundStyle(IslandTheme.quiet) }
                Button {
                    busy = true; let code = currency, request = UUID(), submittedRate = rate
                    rateRequest = request
                    Task { @MainActor in
                        defer { if rateRequest == request { busy = false } }
                        do {
                            let q = try await FXService.fetch(code)
                            guard currency == code, rateRequest == request else { return }
                            quote = q; if rate == submittedRate { rate = q.text }
                        } catch { if rateRequest == request { self.error = error.localizedDescription } }
                    }
                } label: {
                    HStack {
                        Text(tr("获取今天的汇率", "Get today's rate", "Dapatkan kadar hari ini"))
                        Spacer(minLength: 8)
                        if busy { ProgressView() }
                    }
                }.disabled(busy)
                // Only once there is something to save.
                if rate != (quote?.text ?? "") || model.ledger.rates[currency] == nil {
                    Button(tr("保存汇率", "Save rate", "Simpan kadar")) { save() }.disabled(busy || rate.isEmpty)
                }
            } footer: {
                Text(tr("每日参考汇率来自 Frankfurter，不是银行成交价，可以改成你实际的汇率。只会查询币种。", "A daily reference rate from Frankfurter. Type the rate your bank gave you if it differs. Only the currency is looked up.", "Kadar rujukan harian daripada Frankfurter. Taip kadar bank anda jika berbeza. Hanya mata wang dicari.")).foregroundStyle(IslandTheme.quiet)
            }
            if !model.ledger.rates.isEmpty {
                Section {
                    ForEach(model.ledger.rates.keys.sorted(), id: \.self) { code in
                        if let q = model.ledger.rates[code] {
                            VStack(alignment: .leading, spacing: 2) {
                                LabeledContent("1 \(code)") { Text("RM\(q.text)").monospacedDigit() }
                                Text(sourceLabel(q.source) + " · " + dateLabel(q.date)).font(.footnote).foregroundStyle(IslandTheme.quiet)
                                if Date().timeIntervalSince(q.date) > 7 * 86400 { Text(tr("超过 7 天，请检查是否需要更新。", "Over 7 days old. Check before using.", "Lebih 7 hari. Semak sebelum digunakan.")).font(.footnote).foregroundStyle(IslandPalette.pumpkin) }
                            }
                        }
                    }
                } header: {
                    DashboardSectionHeader(title: tr("已保存 · 用于未来入账", "Saved · for future entries", "Disimpan · untuk rekod akan datang"))
                } footer: {
                    Text(tr("已有账目保留原来的汇率。补记的固定消费会用现在保存的汇率。", "Entries you already have keep their rates. Bills recorded late use the rate saved now.", "Rekod sedia ada mengekalkan kadarnya. Bil yang direkod lewat menggunakan kadar yang disimpan sekarang.")).foregroundStyle(IslandTheme.quiet)
                }
            }
        }.yuejiListSurface().numberPadBar().navigationTitle(tr("币种与汇率", "Currencies & rates", "Mata wang & kadar")).navigationBarTitleDisplayMode(.inline).onAppear { if !initialized { initialized = true; load() } }
            .task(id: currency) {
                guard !model.isPreview else { return }
                let request = UUID(), code = currency, submittedRate = rate
                rateRequest = request; busy = true
                defer { if rateRequest == request { busy = false } }
                do {
                    if let q = try await AutomaticRates.shared.refresh(code) {
                        try Task.checkCancellation()
                        guard currency == code, rateRequest == request else { return }
                        quote = q; if rate == submittedRate { rate = q.text }; await model.refresh()
                    }
                } catch { if !Task.isCancelled { self.error = error.localizedDescription } }
            }
            .alert(tr("汇率", "Exchange rate", "Kadar pertukaran"), isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) { Button("OK") {} } message: { Text(error ?? "") }
    }
    private func load() { quote = model.ledger.rates[currency]; rate = quote?.text ?? "" }
    private func save() {
        do {
            let value = try parseRate(rate)
            let q = quote?.value == value ? quote! : RateQuote(value: value, date: Date(), source: "Manual")
            try q.validate()
            model.perform(key: "rate-" + currency, action: { [currency] in $0.rates[currency] = q }, completion: { _ in quote = q; model.showSaved() }, failure: { self.error = $0.localizedDescription })
        } catch { self.error = error.localizedDescription }
    }
}

private enum RecurringEditorRoute: Identifiable {
    /// `candidate` adds a possible subscription the user is confirming.
    case new, edit(RecurringExpense), candidate(SubscriptionCandidate)
    var id: String {
        switch self {
        case .new: return "new"
        case .edit(let rule): return "edit-" + rule.id
        case .candidate(let candidate): return "candidate-" + candidate.id
        }
    }
}

/// Where possible subscriptions come from, and what YueJi can't see.
enum SubscriptionCoverage {
    static var footnote: String {
        tr("根据记在月记里的付款推测，可能有遗漏。", "Suggested from the payments recorded in YueJi, so some may be missing.", "Dicadangkan daripada bayaran yang direkod dalam YueJi, jadi sesetengahnya mungkin tiada.")
    }
}

struct RecurringView: View {
    @AppStorage(SubscriptionChangeNotifier.enabledKey) private var subscriptionAlerts = true
    @Environment(\.locale) private var uiLocale
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject var model: LedgerModel
    @State private var editor: RecurringEditorRoute?
    @State private var deleting: RecurringExpense?
    @State private var showingStopped = false
    /// The suggestion just hidden, offered back for a few seconds.
    @State private var hidden: SubscriptionCandidate?
    /// What this month still brings; nil until it is known, so no wrong figure shows first.
    @State private var ahead: [PlannedCharge]?
    /// The next payment by name and day.
    private func nextLine(_ ahead: [PlannedCharge]) -> String {
        guard let next = ahead.min(by: { $0.date < $1.date }) else { return "" }
        return tr("接下来：", "Next: ", "Seterusnya: ") + next.name + " · " + recordDay(next.date)
    }
    /// The soonest first.
    private func rules(tracking: Bool) -> [RecurringExpense] {
        model.ledger.recurring.filter { $0.isTracking == tracking }
            .sorted { ($0.upcomingDate() ?? $0.nextDate) < ($1.upcomingDate() ?? $1.nextDate) }
    }
    var body: some View {
        let _ = uiLocale.identifier
        let active: [RecurringExpense] = rules(tracking: true)
        let stopped: [RecurringExpense] = rules(tracking: false)
        let suggestions = model.ledger.subscriptionCandidates()
        let hiddenCount = model.ledger.dismissedSubscriptions.count
        NavigationStack {
            List {
                // Only with something ahead: "RM 0.00" above a payment that was missed would read as all paid.
                if let ahead, !ahead.isEmpty {
                    Section {
                        DetailCard(tool: .recurring, title: tr("本月预计还要付", "Still to pay this month, estimated", "Anggaran perlu dibayar bulan ini"),
                                   figure: .cents(ahead.compactMap(\.myr).reduce(0, +))) { _ in
                            Text(nextLine(ahead))
                            if ahead.contains(where: { $0.myr == nil }) {
                                Label(tr("部分外币缺少汇率，未计入上方合计。", "Some foreign entries lack rates and are excluded from the total.", "Sesetengah rekod asing tiada kadar dan tidak termasuk jumlah."),
                                      systemImage: "exclamationmark.triangle.fill").labelStyle(.tight)
                            }
                        }
                        .cardRow()
                    }.listSectionSpacing(8)
                }
                if active.isEmpty {
                    IslandEmptyState(title: tr("把固定开销交给月记", "Keep track of regular bills", "Jejak bil tetap anda"),
                        message: tr("设置金额、周期和下次付款日，到期前提醒你。", "Set the amount, cycle and next payment date, and get a reminder before it's due.", "Tetapkan amaun, kitaran dan tarikh bayaran seterusnya, dan dapatkan peringatan sebelum tiba."),
                        mood: .happy) {
                        Button(tr("添加固定消费", "Add recurring expense", "Tambah belanja berulang")) { if editor == nil { editor = .new } }.yuejiActionButton()
                    }.listRowBackground(Color.clear)
                } else {
                    Section {
                        ForEach(active) { rule in
                            RecurringScheduleRow(rule: rule, edit: { if editor == nil { editor = .edit(rule) } }, deleting: $deleting)
                            // Its question is answered where it is asked, not a page further on.
                            if let payment = model.ledger.possibleRenewal(for: rule) { RenewalQuestionRow(rule: rule, payment: payment) }
                        }
                    }
                }
                let rises: [SubscriptionChangeAlert] = model.ledger.subscriptionChangeAlerts().filter { $0.previous != nil }
                if !rises.isEmpty { Section {
                    ForEach(rises) { alert in
                        VStack(alignment: .leading, spacing: 6) {
                            Label(alert.title, systemImage: "arrow.up.right").foregroundStyle(IslandPalette.pumpkin)
                            Text(alert.detail).font(.subheadline)
                            if let id = alert.ruleID, let rule = model.ledger.recurring.first(where: { $0.id == id }) {
                                Button(tr("查看订阅", "Review subscription", "Semak langganan")) { editor = .edit(rule) }
                            }
                        }
                    }
                } }
                // Possible subscriptions: only when there's something to show.
                if !suggestions.isEmpty || hidden != nil {
                    Section {
                        if let hidden {
                            HStack {
                                Text(tr("已隐藏“\(hidden.name)”", LocalizedPhrase("Hid “\(hidden.name)”"), "“\(hidden.name)” disembunyikan"))
                                    .font(.subheadline).foregroundStyle(IslandTheme.quiet)
                                Spacer()
                                Button(tr("撤销", "Undo", "Buat asal")) { restore(hidden) }
                                    .buttonStyle(.borderless).fontWeight(.semibold)
                            }
                        }
                        ForEach(suggestions) { candidate in
                            SubscriptionSuggestionRow(candidate: candidate) {
                                if editor == nil { editor = .candidate(candidate) }
                            } dismiss: { hide(candidate) }
                        }
                    } header: {
                        DashboardSectionHeader(title: tr("可能的订阅", "Possible subscriptions", "Kemungkinan langganan"))
                    } footer: { Text(SubscriptionCoverage.footnote).foregroundStyle(IslandTheme.quiet) }
                }
                Section {
                    NavigationLink { UpcomingView(initialMonth: Date()) } label: {
                        IslandRowLabel(title: tr("本月安排", "This month's plan", "Rancangan bulan ini"), symbol: "calendar", color: IslandPalette.coral,
                                       value: ahead.flatMap { $0.isEmpty ? nil : String($0.count) })
                    }
                    // Out of the way until asked for, without a switch above the list.
                    if !stopped.isEmpty {
                        DisclosureGroup(isExpanded: $showingStopped) {
                            ForEach(stopped) { rule in
                                RecurringScheduleRow(rule: rule, edit: { if editor == nil { editor = .edit(rule) } }, deleting: $deleting)
                            }
                        } label: {
                            IslandRowLabel(title: tr("暂停或取消", "Paused or cancelled", "Dijeda atau dibatalkan"), symbol: "pause.fill", color: IslandPalette.pebble, value: String(stopped.count))
                        }
                    }
                    if hiddenCount > 0 {
                        NavigationLink { HiddenSubscriptionsView() } label: {
                            IslandRowLabel(title: tr("已隐藏的建议", "Hidden suggestions", "Cadangan tersembunyi"), symbol: "eye.slash.fill", color: IslandPalette.pebble, value: String(hiddenCount))
                        }
                    }
                }
                Section {
                    Toggle(tr("新增订阅与涨价提醒", "New subscriptions & price alerts", "Langganan baharu & amaran harga"), isOn: $subscriptionAlerts)
                } footer: {
                    Text(tr("根据已记录付款探测，疑似订阅需确认。系统提醒需要允许月记通知。", "Detected from recorded payments; suggestions need confirmation. Allow YueJi notifications for system alerts.", "Dikesan daripada bayaran direkod; cadangan perlu disahkan. Benarkan notifikasi YueJi.")).foregroundStyle(IslandTheme.quiet)
                }
            }.yuejiListSurface().navigationTitle(tr("账单与订阅", "Bills & subscriptions", "Bil & langganan"))
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(tr("关闭", "Close", "Tutup"), systemImage: "xmark") { dismiss() }
                    }
                    ToolbarItem(placement: .primaryAction) {
                        Button { if editor == nil { editor = .new } } label: { Image(systemName: "plus") }
                            .accessibilityLabel(tr("添加固定消费", "Add recurring expense", "Tambah belanja berulang"))
                    }
                }
                .task(id: model.ledgerRevision) {
                    if let fresh = try? await model.preparedUpcoming(month: Date()), !Task.isCancelled { ahead = fresh }
                }
                .task(id: hidden?.id) {
                    guard hidden != nil else { return }
                    do { try await Task.sleep(for: .seconds(8)) } catch { return }
                    withAnimation(reduceMotion ? nil : YueJiMotion.standard) { hidden = nil }
                }
                .sheet(item: $editor) { route in
                    switch route {
                    case .new: RecurringEditor(original: nil).ledgerFeedback(modal: true)
                    case .edit(let rule): RecurringEditor(original: rule).ledgerFeedback(modal: true)
                    case .candidate(let candidate): RecurringEditor(original: nil, candidate: candidate).ledgerFeedback(modal: true)
                    }
                }
        }
    }
    private func hide(_ candidate: SubscriptionCandidate) {
        model.change { [id = candidate.id] in $0.dismissedSubscriptions.insert(id) }
        withAnimation(reduceMotion ? nil : YueJiMotion.standard) { hidden = candidate }
    }
    private func restore(_ candidate: SubscriptionCandidate) {
        model.change { [id = candidate.id] in $0.dismissedSubscriptions.remove(id) }
        withAnimation(reduceMotion ? nil : YueJiMotion.standard) { hidden = nil }
    }
}

/// A schedule in the list: what it is, how much, and its state in one line. It opens the
/// schedule's details.
extension RecurringExpense {
    /// Kind, cycle and category; the category is left out where it only repeats the kind ("Bill · Monthly · Bill").
    var factsLine: String {
        let kind: String = displayKind.label
        let group: String = categoryLabel(category)
        let same: Bool = group.localizedCaseInsensitiveContains(kind) || kind.localizedCaseInsensitiveContains(group)
        return ([kind, cycle.label] + (same ? [] : [group])).joined(separator: " · ")
    }
}

struct RecurringScheduleRow: View {
    @Environment(\.locale) private var uiLocale
    @Environment(\.dynamicTypeSize) private var typeSize
    @EnvironmentObject var model: LedgerModel
    let rule: RecurringExpense
    let edit: () -> Void
    @Binding var deleting: RecurringExpense?
    /// The same on its row and on its page.
    static func symbol(_ rule: RecurringExpense, _ ledger: Ledger) -> String {
        rule.isTracking ? ledger.categorySymbol(rule.category) : (rule.cancelledAt == nil ? "moon.zzz.fill" : "xmark")
    }
    static func tint(_ rule: RecurringExpense, _ ledger: Ledger) -> Color {
        rule.isTracking ? ledger.categoryTint(rule.category) : IslandPalette.pebble
    }
    private var facts: AnyLayout {
        typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
    }
    var body: some View {
        let _ = uiLocale.identifier
        let state = status
        NavigationLink { RecurringDetailView(ruleID: rule.id) } label: {
            // Paused schedules doze; cancelled ones are crossed out.
            RecordRow(symbol: Self.symbol(rule, model.ledger), color: Self.tint(rule, model.ledger), title: rule.name) {
                Text(Currency.shown(rule.minor, rule.currency))
            } details: {
                // When it comes next, and how often: the rest is on its own page.
                facts {
                    Text(state.text.isEmpty ? rule.displayKind.label : state.text).foregroundStyle(state.attention ? IslandPalette.pumpkin : IslandTheme.quiet)
                    if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                    Text(rule.cycle.label).foregroundStyle(IslandTheme.quiet)
                }
                .font(.footnote)
            }
        }
        .contextMenu {
            Button(tr("编辑", "Edit", "Edit"), systemImage: "pencil", action: edit)
            Button(tr("删除", "Delete", "Padam"), systemImage: "trash", role: .destructive) { deleting = rule }
        }
        .confirmationDialog(tr("删除固定项目？已入账记录会保留。", "Delete schedule? Recorded entries will stay.", "Padam jadual? Rekod sedia ada dikekalkan."), isPresented: $deleting.asks(about: rule.id), titleVisibility: .visible) {
            Button(tr("删除", "Delete", "Padam"), role: .destructive) { model.change { [id = rule.id] in $0.recurring.removeAll { $0.id == id } } }
        }
    }
    /// One line: cancelled or paused, a payment to confirm or not seen, or the next expected one.
    private var status: (text: String, attention: Bool) {
        if rule.cancelledAt != nil { return (tr("已在月记中取消", "Cancelled in YueJi", "Dibatalkan dalam YueJi"), false) }
        if !rule.active { return (tr("已暂停", "Paused", "Dijeda"), false) }
        if rule.autoPost, rule.currency != "MYR", model.ledger.rates[rule.currency] == nil {
            return (tr("先设置汇率才能记账", "Set an exchange rate to record it", "Tetapkan kadar pertukaran untuk merekodnya"), true)
        }
        if model.ledger.possibleRenewal(for: rule) != nil {
            return (tr("这是它的付款吗？", "Is this the payment?", "Adakah ini bayarannya?"), true)
        }
        if let awaited = model.ledger.awaitedPayment(of: rule) {
            let day = dateLabel(awaited.date)
            return awaited.missed
                ? (tr("未检测到 \(day) 的付款", LocalizedPhrase("No payment detected for \(day)"), "Tiada bayaran dikesan untuk \(day)"), true)
                : (tr("等待 \(day) 的付款", LocalizedPhrase("Waiting for the \(day) payment"), "Menunggu bayaran \(day)"), false)
        }
        guard let next = rule.upcomingDate() else { return ("", false) }
        let day = dateLabel(next)
        if rule.autoPost { return (tr("\(day) 自动记一笔", LocalizedPhrase("Adds an entry on \(day)"), "Menambah rekod pada \(day)"), false) }
        let reminder = rule.reminderDays.map { days -> String in
            let lead = ReminderLead.label(days)
            return tr(" · " + lead + "提醒", " · Reminder " + lead.lowercased(), " · Peringatan " + lead.lowercased())
        } ?? ""
        return (tr("下次预计 \(day)", LocalizedPhrase("Next expected \(day)"), "Seterusnya dijangka \(day)") + reminder, false)
    }
}

/// Under a schedule: the recorded payment that may be this time's, with the two answers. A different price is said before it is taken over.
private struct RenewalQuestionRow: View {
    @Environment(\.locale) private var uiLocale
    @Environment(\.dynamicTypeSize) private var typeSize
    @EnvironmentObject private var model: LedgerModel
    let rule: RecurringExpense
    let payment: Expense
    private var differs: Bool { rule.paymentMinor(payment).map { $0 != rule.minor } ?? true }
    var body: some View {
        let _ = uiLocale.identifier
        let answers: AnyLayout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(payment.displayName + " · " + Currency.shown(payment.chargedMinor, payment.chargedCurrency))
                    .font(.subheadline.weight(.semibold)).monospacedDigit()
                Text(dateLabel(payment.date) + " · " + sourceLabel(payment.source)).font(.caption).foregroundStyle(IslandTheme.quiet)
                if differs {
                    let expected: String = Currency.shown(rule.minor, rule.currency)
                    Text(tr("与预计金额 \(expected) 不同；确认后按新金额提醒。", LocalizedPhrase("Differs from the expected \(expected); confirming uses the new amount from now on."), "Berbeza daripada \(expected) yang dijangka; pengesahan menggunakan amaun baharu selepas ini."))
                        .font(.caption).foregroundStyle(IslandTheme.quiet)
                }
            }
            answers {
                Button(tr("是", "Yes", "Ya")) {
                    FeedbackHaptics.selection()
                    model.change { [ruleID = rule.id, expenseID = payment.id] in try $0.useRenewalPayment(ruleID: ruleID, expenseID: expenseID) }
                }
                .yuejiActionButton().accessibilityLabel(tr("是这次的付款", "This is the payment", "Ini bayarannya")).accessibilityIdentifier("bills.payment.yes")
                Button(tr("不是", "No", "Bukan")) {
                    model.change { [ruleID = rule.id, expenseID = payment.id] in $0.ignoreRenewalPayment(ruleID: ruleID, expenseID: expenseID) }
                }
                .yuejiSecondaryButton().accessibilityLabel(tr("不是", "Not this one", "Bukan yang ini")).accessibilityIdentifier("bills.payment.no")
            }
            .font(.subheadline.weight(.semibold))
        }
        .padding(.leading, typeSize.isAccessibilitySize ? 0 : 52).padding(.vertical, 6)
    }
}

/// A possible subscription: the service, its amount, the cycle it seems to keep and the next
/// payment it suggests, with Add (to review and save) and Not a subscription.
struct SubscriptionSuggestionRow: View {
    @Environment(\.locale) private var uiLocale
    @Environment(\.dynamicTypeSize) private var typeSize
    let candidate: SubscriptionCandidate
    let add: () -> Void
    let dismiss: () -> Void
    private var answers: AnyLayout {
        typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
    }
    /// What it may be and the cycle: seen in the payments, or still to confirm after one.
    private var detail: String {
        var parts = [candidate.kind.label, candidate.cycle?.label ?? tr("周期待确认", "Cycle to confirm", "Kitaran perlu disahkan")]
        if let previous = candidate.previousMinor {
            parts.append(tr("曾为 ", "was ", "dahulu ") + Currency.shown(previous, candidate.currency))
        }
        return parts.joined(separator: " · ")
    }
    /// The estimated next payment, or why there isn't one.
    private var timing: String {
        if candidate.overdue {
            return tr("未检测到最近付款 · 上次 ", "No recent payment detected · last ", "Tiada bayaran terkini dikesan · terakhir ") + dateLabel(candidate.lastDate)
        }
        if let cycle = candidate.cycle {
            return tr("预计下次约 ", "Next payment around ", "Bayaran seterusnya sekitar ") + dateLabel(candidate.upcoming(cycle))
        }
        return tr("目前一笔付款 · ", "One payment so far · ", "Satu bayaran setakat ini · ") + dateLabel(candidate.lastDate)
    }
    var body: some View {
        let _ = uiLocale.identifier
        VStack(alignment: .leading, spacing: 10) {
            RecordRow(symbol: "repeat", color: IslandPalette.lagoon, title: candidate.name) {
                Text(Currency.shown(candidate.minor, candidate.currency))
            } details: {
                Group {
                    Text(detail).foregroundStyle(IslandTheme.quiet)
                    Text(timing).foregroundStyle(candidate.overdue ? IslandPalette.pumpkin : IslandTheme.quiet)
                }
                .font(.footnote).fixedSize(horizontal: false, vertical: true)
            }
            answers {
                Button(tr("加入", "Add", "Tambah"), action: add).yuejiActionButton()
                Button(tr("不是订阅", "Not a subscription", "Bukan langganan"), action: dismiss).yuejiSecondaryButton()
            }
            .font(.subheadline.weight(.semibold))
            // Under the words, past the tile.
            .padding(.leading, typeSize.isAccessibilitySize ? 0 : 56).padding(.bottom, 6)
        }
    }
}

/// Suggestions marked "Not a subscription", to bring back.
struct HiddenSubscriptionsView: View {
    @Environment(\.locale) private var uiLocale
    @EnvironmentObject var model: LedgerModel
    var body: some View {
        let _ = uiLocale.identifier
        let hidden = model.ledger.subscriptionCandidates(includeHidden: true).filter { model.ledger.dismissedSubscriptions.contains($0.id) }
        List {
            Section {
                if model.ledger.dismissedSubscriptions.isEmpty {
                    Text(tr("没有隐藏的建议。", "No hidden suggestions.", "Tiada cadangan tersembunyi."))
                        .font(.subheadline).foregroundStyle(IslandTheme.quiet)
                } else if hidden.isEmpty {
                    Text(tr("隐藏的付款已不再像订阅，或已经很久没有付款。", "The hidden payments no longer look like a subscription, or haven't recurred for a long time.", "Bayaran tersembunyi tidak lagi kelihatan seperti langganan, atau sudah lama tidak berulang."))
                        .font(.subheadline).foregroundStyle(IslandTheme.quiet)
                }
                ForEach(hidden) { candidate in
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(candidate.name).font(.headline)
                            Text(candidate.kind.label + " · " + Currency.shown(candidate.minor, candidate.currency))
                                .font(.caption).foregroundStyle(IslandTheme.quiet)
                        }
                        Spacer()
                        Button(tr("恢复", "Restore", "Pulihkan")) {
                            model.change { [id = candidate.id] in $0.dismissedSubscriptions.remove(id) }
                        }.buttonStyle(.borderless).fontWeight(.semibold)
                    }
                }
            } footer: {
                Text(tr("恢复后，它会重新出现在“可能的订阅”中。", "A restored suggestion shows in Possible subscriptions again.", "Cadangan yang dipulihkan muncul semula dalam Kemungkinan langganan.")).foregroundStyle(IslandTheme.quiet)
            }
            if !model.ledger.dismissedSubscriptions.isEmpty {
                Section {
                    Button(tr("全部恢复", "Restore all", "Pulihkan semua")) { model.change { $0.dismissedSubscriptions = [] } }
                }
            }
        }
        .yuejiListSurface()
        .navigationTitle(tr("已隐藏的建议", "Hidden suggestions", "Cadangan tersembunyi"))
    }
}

/// Says when reminders can't be delivered because notifications are off for YueJi, with a way
/// to its notification settings; or that permission will be asked for.
struct ReminderPermissionNotice: View {
    let status: UNAuthorizationStatus?
    var body: some View {
        if status == .denied {
            VStack(alignment: .leading, spacing: 8) {
                Label(tr("月记的通知已关闭，提醒无法送达。", "Notifications are off for YueJi, so reminders can't be delivered.", "Notifikasi YueJi dimatikan, jadi peringatan tidak dapat dihantar."), systemImage: "bell.slash").labelStyle(.tight)
                    .font(.subheadline).foregroundStyle(IslandPalette.pumpkin)
                Button(tr("打开通知设置", "Open notification settings", "Buka tetapan notifikasi")) {
                    if let url = URL(string: UIApplication.openNotificationSettingsURLString) { UIApplication.shared.open(url) }
                }
                .buttonStyle(.borderless).font(.subheadline.weight(.semibold))
            }
        } else if status == .notDetermined {
            Text(tr("开启提醒时，月记会请求通知权限。", "YueJi asks for permission to send notifications when a reminder is turned on.", "YueJi meminta kebenaran notifikasi apabila peringatan dihidupkan."))
                .font(.footnote).foregroundStyle(IslandTheme.quiet)
        }
    }
}

/// Names most people would type for a new bill: one tap brings the name, its kind and its category.
private struct CommonBill: Identifiable {
    let name: String
    let symbol: String
    let kind: RecurringKind
    let category: String
    var id: String { name }
    static var all: [CommonBill] {
        [CommonBill(name: "Spotify", symbol: "music.note", kind: .subscription, category: "娱乐"),
         CommonBill(name: "Netflix", symbol: "play.tv", kind: .subscription, category: "娱乐"),
         CommonBill(name: "YouTube Premium", symbol: "play.rectangle", kind: .subscription, category: "娱乐"),
         CommonBill(name: "iCloud+", symbol: "icloud", kind: .subscription, category: "账单"),
         CommonBill(name: tr("房租", "Rent", "Sewa"), symbol: "house", kind: .bill, category: "账单"),
         CommonBill(name: tr("电费", "Electricity", "Elektrik"), symbol: "bolt", kind: .bill, category: "账单"),
         CommonBill(name: tr("宽带", "Internet", "Internet"), symbol: "wifi", kind: .bill, category: "账单"),
         CommonBill(name: tr("手机费", "Phone plan", "Pelan telefon"), symbol: "iphone", kind: .bill, category: "账单")]
    }
}

private struct CommonBillChips: View {
    let bills: [CommonBill]
    let pick: (CommonBill) -> Void
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(bills) { bill in
                    Button { pick(bill) } label: {
                        HStack(spacing: 6) {
                            Image(systemName: bill.symbol).font(.footnote.weight(.semibold)).foregroundStyle(IslandPalette.lavender).accessibilityHidden(true)
                            Text(bill.name).font(.subheadline.weight(.medium)).foregroundStyle(Color.primary).lineLimit(1)
                        }
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .background(Color(uiColor: .tertiarySystemFill), in: Capsule())
                        .contentShape(Capsule())
                    }
                    .buttonStyle(TilePressStyle())
                    .accessibilityIdentifier("recurring.common")
                }
            }
        }
        .scrollClipDisabled()
    }
}

struct RecurringEditor: View {
    @Environment(\.locale) private var uiLocale
    @Environment(\.scenePhase) private var phase
    @EnvironmentObject var model: LedgerModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    let original: RecurringExpense?
    /// A possible subscription the user is confirming; it fills in the form.
    var candidate: SubscriptionCandidate? = nil
    @State private var name = ""
    @State private var kind: RecurringKind = .subscription
    @State private var amount = ""
    @State private var currency = "MYR"
    @State private var category = "账单"
    @State private var categoryChosen = false
    @FocusState private var typingAmount: Bool
    @State private var sum = AmountSum()
    /// A new schedule's next payment date: the first payment it expects.
    @State private var start = Date()
    @State private var startEdited = false
    /// Nil until chosen, when only one payment was seen.
    @State private var cycle: RepeatCycle? = .monthly
    @State private var lastDayOfMonth = false
    @State private var reminderDays: Int? = ReminderLead.standard
    @State private var autoPost = false
    @State private var accountID: String?
    @State private var notificationStatus: UNAuthorizationStatus?
    @State private var rateBusy = false
    @State private var rateRequest = UUID()
    @State private var rateStatus = ""
    @State private var error: String?
    @State private var initialized = false
    @State private var saving = false
    private var isNew: Bool { original == nil }
    /// The last day of a month shorter than 31 days: it may bill at month ends.
    private var onShortMonthEnd: Bool {
        let c = Calendar.app, day = c.component(.day, from: start)
        return day < 31 && c.range(of: .day, in: .month, for: start)?.count == day
    }
    private var billingFootnote: String {
        guard isNew else {
            return tr("新的金额从下一次付款开始算。要改付款日，请到这个项目的页面。", "A new amount counts from the next payment. To move the date, go to this bill's own page.", "Amaun baharu dikira mulai bayaran seterusnya. Untuk menukar tarikh, buka halaman bil ini.")
        }
        guard let candidate else {
            let follows: String = tr("之后的付款日按周期从这一天推算。", "Later payments follow the cycle from this date.", "Bayaran seterusnya mengikut kitaran dari tarikh ini.")
            guard cycle != .weekly, Calendar.app.component(.day, from: start) > 28 else { return follows }
            return follows + " " + tr("较短的月份会落在月底。", "In a shorter month it falls on the last day.", "Dalam bulan yang pendek, ia jatuh pada hari terakhir.")
        }
        let last = dateLabel(candidate.lastDate)
        return candidate.cycle == nil
            ? tr("目前只有一笔付款（\(last)），请选择付款周期并确认下次付款日。", LocalizedPhrase("There's one payment so far (\(last)): choose the billing cycle and confirm the next payment date."), "Setakat ini ada satu bayaran (\(last)): pilih kitaran bil dan sahkan tarikh bayaran seterusnya.")
            : tr("根据你的付款推测，请确认。上次（\(last)）已经记了，从下一次开始。", LocalizedPhrase("Estimated from your payments; please confirm. The last one (\(last)) is already recorded, so this starts with the next."), "Dianggarkan daripada bayaran anda; sila sahkan. Yang terakhir (\(last)) sudah direkod, jadi ini bermula dengan yang seterusnya.")
    }
    /// Common names not tracked yet, until something is typed.
    private var commonBills: [CommonBill] {
        guard isNew, candidate == nil, name.isEmpty else { return [] }
        let known: Set<String> = Set(model.ledger.recurring.map { friendKey($0.name) })
        return CommonBill.all.filter { !known.contains(friendKey($0.name)) }
    }
    private func use(_ bill: CommonBill) {
        withAnimation(reduceMotion ? nil : YueJiMotion.rows) { name = bill.name }
        kind = bill.kind
        if model.ledger.categoryNames.contains(bill.category) { category = bill.category; categoryChosen = true }
        FeedbackHaptics.selection()
        if amount.isEmpty { typingAmount = true }
    }
    private var amountSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 2) {
                EntryAmountRow(amount: amount, sum: sum, currency: currency, pickCurrency: { currency = $0 }) {
                    AmountField(amount: $amount, sum: $sum, typing: typingAmount).focused($typingAmount)
                        .accessibilityLabel(tr("金额", "Amount", "Amaun"))
                        .accessibilityIdentifier("recurring.amount")
                }
                if rateBusy { ProgressView().controlSize(.small) }
                else if !rateStatus.isEmpty { Text(rateStatus).font(.footnote).foregroundStyle(IslandTheme.quiet) }
            }
            .amountMoon(AmountCompany(picked: category, saving: saving))
            .pageRow(top: 12, bottom: 12)
        }.listSectionSpacing(8)
    }
    private var nameSection: some View {
        Section {
            TextField(tr("名称，例如 Spotify 或房租", "Name, e.g. Spotify or rent", "Nama, contoh Spotify atau sewa"), text: $name)
                .accessibilityIdentifier("recurring.name")
                // A name the app knows brings its category, until one is picked by hand.
                .onChange(of: name) { _, typed in
                    guard isNew, candidate == nil, !categoryChosen else { return }
                    let suggested: String = model.ledger.purchaseCategory(merchant: typed, description: "")
                    category = suggested != "其他" && model.ledger.categoryNames.contains(suggested) ? suggested : "账单"
                }
            let bills: [CommonBill] = commonBills
            if !bills.isEmpty { CommonBillChips(bills: bills) { use($0) }.transition(.opacity) }
            Picker(tr("类型", "Type", "Jenis"), selection: $kind) {
                ForEach(RecurringKind.allCases, id: \.self) { Text($0.label).tag($0) }
            }.pickerStyle(.segmented)
            CategoryField(selection: Binding(get: { category }, set: { category = $0; categoryChosen = true }), identifier: "recurring.category")
        }
    }
    var body: some View {
        let _ = uiLocale.identifier
        NavigationStack {
            Form {
                amountSection
                nameSection
                Section {
                    Picker(tr("付款周期", "Billing cycle", "Kitaran bil"), selection: $cycle) {
                        if cycle == nil { Text(tr("请选择", "Choose", "Pilih")).tag(RepeatCycle?.none) }
                        ForEach(RepeatCycle.allCases, id: \.self) { Text($0.label).tag(Optional($0)) }
                    }.disabled(!isNew)
                    if isNew {
                        DatePicker(tr("下次付款日（预计）", "Next payment (expected)", "Bayaran seterusnya (dijangka)"),
                                   selection: Binding(get: { start }, set: { start = $0; startEdited = true }),
                                   in: Calendar.app.startOfDay(for: Date())..., displayedComponents: .date)
                        if cycle != .weekly, onShortMonthEnd {
                            Toggle(tr("每月最后一天付款", "Bills on the last day of each month", "Dibilkan pada hari terakhir setiap bulan"), isOn: $lastDayOfMonth)
                        }
                    } else if let next = original?.upcomingDate() {
                        LabeledContent(tr("下次预计付款", "Next payment expected", "Bayaran seterusnya dijangka"), value: dateLabel(next))
                    }
                } header: { DashboardSectionHeader(title: tr("付款时间", "Billing", "Pengebilan")) } footer: { Text(billingFootnote).foregroundStyle(IslandTheme.quiet) }
                Section {
                    Picker(tr("提醒时间", "Remind me", "Ingatkan saya"), selection: $reminderDays) {
                        Text(ReminderLead.label(nil)).tag(Int?.none)
                        ForEach(ReminderLead.options, id: \.self) { Text(ReminderLead.label($0)).tag(Optional($0)) }
                    }
                    if reminderDays != nil { ReminderPermissionNotice(status: notificationStatus) }
                } header: { DashboardSectionHeader(title: tr("续费提醒", "Renewal reminder", "Peringatan pembaharuan")) } footer: {
                    Text(tr("付款前早上 9 点提醒你，不需要网络，也不会记账。", "A notification at 9:00 before the payment. It needs no internet and records nothing.", "Pemberitahuan pada 9:00 sebelum bayaran. Ia tidak perlu internet dan tidak merekod apa-apa.")).foregroundStyle(IslandTheme.quiet)
                }
                Section {
                    Toggle(tr("到期时自动记一笔支出", "Add an expense automatically when due", "Tambah belanja secara automatik apabila tiba"), isOn: $autoPost)
                    if autoPost { BankAccountPicker(selection: $accountID, side: .from) }
                } header: { DashboardSectionHeader(title: tr("记账", "Ledger entries", "Rekod lejar")) } footer: {
                    Text(autoPost
                         ? tr("到期那天自动记一笔；真实付款进来时会取代它。", "Adds the expense on each due date. The real payment takes its place when it comes in.", "Menambah belanja pada setiap tarikh. Bayaran sebenar menggantikannya apabila ia masuk.")
                         : tr("关闭时只追踪和提醒，不会记账。", "Off: YueJi only tracks it and reminds you; nothing is added to your ledger.", "Mati: YueJi hanya menjejak dan mengingatkan; tiada apa ditambah ke lejar.")).foregroundStyle(IslandTheme.quiet)
                }
            }.yuejiListSurface().numberPadBar(sum: typingAmount ? SumKeys(sum: $sum, amount: $amount) : nil).entryFormSpacing().scrollDismissesKeyboard(.interactively).navigationTitle(tr("固定消费", "Recurring expense", "Belanja berulang")).navigationBarTitleDisplayMode(.inline).yuejiSheetSurface().disabled(saving).interactiveDismissDisabled(saving)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("取消", "Cancel", "Batal"), systemImage: "xmark") { dismiss() }.disabled(saving) }; ToolbarItem(placement: .confirmationAction) { Button(action: save) { SaveActionLabel(saving: saving) }.yuejiPrimaryButton().disabled(rateBusy || saving || cycle == nil) } }
                .onAppear {
                    guard !initialized else { return }
                    initialized = true
                    if let r = original {
                        name = r.name; currency = r.currency; amount = Currency.input(r.minor, r.currency); category = r.category
                        start = r.start; cycle = r.cycle; autoPost = r.autoPost; kind = r.displayKind; reminderDays = r.reminderDays
                        lastDayOfMonth = r.billingDay == 31
                        accountID = model.ledger.payingAccount(of: r)
                        return
                    }
                    accountID = UsualAccount.paying(model.ledger, category: "账单")
                    if let candidate {
                        name = candidate.name; currency = candidate.currency; amount = Currency.input(candidate.minor, candidate.currency)
                        category = candidate.category; kind = candidate.kind.recurringKind; cycle = candidate.cycle
                        lastDayOfMonth = candidate.billingDay == 31
                        if let seen = candidate.cycle { start = candidate.upcoming(seen) }
                    }
                }
                // A suggestion's next payment follows the cycle chosen, until the date is set by hand.
                .onChange(of: cycle) { _, value in
                    if isNew, let candidate, let value, !startEdited { start = candidate.upcoming(value) }
                }
                .task(id: phase) { notificationStatus = await RenewalReminders.authorizationStatus() }
                .task(id: currency) {
                guard !model.isPreview else { return }
                    let request = UUID(), code = currency
                    rateRequest = request
                    guard code != "MYR" else { rateBusy = false; rateStatus = ""; return }
                    rateBusy = true; defer { if rateRequest == request { rateBusy = false } }
                    do {
                        if let q = try await AutomaticRates.shared.refresh(code) {
                            try Task.checkCancellation()
                            guard rateRequest == request, currency == code else { return }
                            rateStatus = q.source + " · " + dateLabel(q.date)
                            model.reload(postRecurring: false)
                        }
                    } catch {
                        if !Task.isCancelled { rateStatus = tr("汇率更新失败，请在币种与汇率中核对缓存。", "Rate refresh failed. Review cached rates in settings.", "Kemas kini kadar gagal. Semak kadar cache dalam tetapan.") }
                    }
                }
                .alert(tr("无法保存", "Unable to save", "Tidak dapat menyimpan"), isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) { Button("OK") {} } message: { Text(error ?? "") }
        }
    }
    private func save() {
        guard !saving else { return }
        guard let cycle else { error = tr("请选择付款周期。", "Choose the billing cycle.", "Pilih kitaran bil."); return }
        do {
            let minor = try Currency.parse(amount, code: currency)
            var r = original ?? RecurringExpense(name: "", minor: minor, start: start)
            r.name = name.trimmingCharacters(in: .whitespacesAndNewlines); r.minor = minor; r.currency = currency; r.category = category
            r.autoPost = autoPost; r.kind = kind; r.reminderDays = reminderDays
            // Only what was on screen is saved.
            if autoPost { r.bankAccountID = accountID }
            if original == nil {
                r.cycle = cycle; r.start = start
                let day = Calendar.app.component(.day, from: start)
                r.billingDay = cycle == .weekly ? nil : (lastDayOfMonth && onShortMonthEnd ? 31 : day)
                r.merchantKey = candidate?.merchantKey
            }
            try r.validate(allowedCategories: model.ledger.categoryNames)
            let saved = r, previous = original, remind = reminderDays != nil
            saving = true
            Task {
                defer { saving = false }
                // Ask before saving, so the reminders scheduled after it can be delivered.
                if remind { await RenewalReminders.requestPermissionIfNeeded() }
                do {
                    try await model.mutate { ledger in
                        if let previous {
                            guard let i = ledger.recurring.firstIndex(where: { $0.id == previous.id }), ledger.recurring[i] == previous else {
                                throw reviewError("项目已改变，请重新打开。", "Schedule changed. Reopen it.", "Jadual berubah. Buka semula.")
                            }
                            ledger.recurring[i] = saved
                        } else {
                            guard !ledger.recurring.contains(where: { $0.id == saved.id }) else {
                                throw reviewError("项目已保存。", "Schedule already saved.", "Jadual sudah disimpan.")
                            }
                            ledger.recurring.append(saved)
                        }
                    }
                    model.showSaved(); dismiss()
                } catch { self.error = error.localizedDescription }
            }
        } catch { self.error = error.localizedDescription }
    }
}

/// One schedule: what it is, when its next payment is expected, whether a payment was seen,
/// and its reminder. Renewal reminders open here.
struct RecurringDetailView: View {
    @Environment(\.locale) private var uiLocale
    @Environment(\.scenePhase) private var phase
    @EnvironmentObject var model: LedgerModel
    let ruleID: String
    @State private var editing: RecurringExpense?
    @State private var changingDate: RecurringExpense?
    @State private var confirmingCancel = false
    @State private var notificationStatus: UNAuthorizationStatus?
    var body: some View {
        let _ = uiLocale.identifier
        let rule = model.ledger.recurring.first { $0.id == ruleID }
        Group {
            if let rule { details(rule) }
            else { IslandEmptyState(title: tr("这个固定项目已删除", "This schedule was deleted", "Jadual ini telah dipadam")) }
        }
        .navigationTitle(tr("账单详情", "Bill details", "Butiran bil"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let rule {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { editing = rule } label: { Image(systemName: "pencil") }
                        .accessibilityLabel(tr("编辑", "Edit", "Edit")).accessibilityIdentifier("bill.edit")
                }
            }
        }
        .task(id: phase) { notificationStatus = await RenewalReminders.authorizationStatus() }
        .sheet(item: $editing) { RecurringEditor(original: $0).ledgerFeedback(modal: true) }
        .sheet(item: $changingDate) { NextPaymentSheet(rule: $0).ledgerFeedback(modal: true) }
        .confirmationDialog(tr("在月记中标记为已取消？", "Mark as cancelled in YueJi?", "Tandakan sebagai dibatalkan dalam YueJi?"), isPresented: $confirmingCancel, titleVisibility: .visible) {
            Button(tr("标记为已取消", "Mark as cancelled", "Tandakan sebagai dibatalkan"), role: .destructive) {
                model.change { [id = ruleID] in $0.cancelRule(id) }
            }
        } message: {
            let name = rule?.name ?? ""
            Text(tr("只会停止月记的提醒，\(name) 的订阅要到服务商处取消。App Store 订阅在“设置”里你的名字下。", LocalizedPhrase("Only stops YueJi's reminders. Cancel \(name) with the provider too; App Store subscriptions are in Settings, under your name."), "Hanya menghentikan peringatan YueJi. Batalkan juga \(name) dengan pembekal; langganan App Store berada dalam Tetapan, di bawah nama anda."))
        }
    }
    private func details(_ rule: RecurringExpense) -> some View {
        let possible = model.ledger.possibleRenewal(for: rule)
        let awaited = possible == nil ? model.ledger.awaitedPayment(of: rule) : nil
        let last = model.ledger.lastRenewal(of: rule)
        return List {
            Section {
                DetailCard(symbol: RecurringScheduleRow.symbol(rule, model.ledger), color: RecurringScheduleRow.tint(rule, model.ledger), title: rule.name, line: rule.factsLine,
                           label: tr("每次付款", "Each payment", "Setiap bayaran"), figure: .written(Currency.shown(rule.minor, rule.currency))) { _ in
                    if rule.isTracking, let next = rule.upcomingDate() {
                        Label(tr("下次预计付款：", "Next payment expected: ", "Bayaran seterusnya dijangka: ") + dateLabel(next), systemImage: "calendar").labelStyle(.tight)
                    }
                    if let last {
                        Label(tr("上次付款：", "Last payment: ", "Bayaran terakhir: ") + dateLabel(last.date) + " · " + sourceLabel(last.source), systemImage: "checkmark.circle").labelStyle(.tight)
                    }
                }
                .cardRow()
                QuickActionBar {
                    if rule.isTracking {
                        QuickActionButton(title: tr("改付款日", "Change date", "Tukar tarikh"), symbol: "calendar", tint: IslandPalette.lavender, identifier: "bill.date") { changingDate = rule }
                    }
                    if rule.cancelledAt == nil {
                        QuickActionButton(title: rule.active ? tr("暂停", "Pause", "Jeda") : tr("恢复", "Resume", "Sambung"), symbol: rule.active ? "pause.fill" : "play.fill",
                                          tint: IslandPalette.pumpkin, identifier: "bill.pause") { pause(rule) }
                        QuickActionButton(title: tr("标记取消", "Mark cancelled", "Tanda batal"), symbol: "xmark", tint: IslandPalette.coral, identifier: "bill.cancel") { confirmingCancel = true }
                    }
                }
                .pageRow(top: 10, bottom: 10)
            }
            if let possible { possibleSection(rule, possible) }
            else if let awaited { awaitedSection(rule, awaited) }
            if rule.cancelledAt != nil {
                Section {
                    Text(tr("已在月记中标记为取消：不再追踪或提醒。这不会向服务商取消订阅。", "Marked as cancelled in YueJi: no more tracking or reminders. The provider wasn't told.", "Ditandakan sebagai dibatalkan dalam YueJi: tiada penjejakan atau peringatan lagi. Pembekal tidak dimaklumkan."))
                        .font(.subheadline)
                    Button(tr("重新追踪", "Track it again", "Jejak semula")) { model.change { [id = rule.id] in $0.reactivateRule(id) } }
                }
            }
            Section {
                Picker(tr("提醒时间", "Remind me", "Ingatkan saya"), selection: Binding(get: { rule.reminderDays }, set: { setReminder(rule.id, $0) })) {
                    Text(ReminderLead.label(nil)).tag(Int?.none)
                    ForEach(ReminderLead.options, id: \.self) { Text(ReminderLead.label($0)).tag(Optional($0)) }
                }
                .disabled(!rule.isTracking)
                if rule.isTracking, rule.reminderDays != nil { ReminderPermissionNotice(status: notificationStatus) }
            } header: { DashboardSectionHeader(title: tr("续费提醒", "Renewal reminder", "Peringatan pembaharuan")) } footer: {
                Text(rule.isTracking
                     ? tr("付款前早上 9 点提醒你，不需要网络，也不会记账。", "A notification at 9:00 before the payment. It needs no internet and records nothing.", "Pemberitahuan pada 9:00 sebelum bayaran. Ia tidak perlu internet dan tidak merekod apa-apa.")
                     : tr("暂停或取消期间不会提醒。", "No reminders while paused or cancelled.", "Tiada peringatan semasa dijeda atau dibatalkan.")).foregroundStyle(IslandTheme.quiet)
            }
            Section {
                LabeledContent(tr("记账", "Ledger entries", "Rekod lejar"),
                               value: rule.autoPost ? tr("到期自动记一笔", "Added when due", "Ditambah apabila tiba") : tr("只追踪和提醒", "Track and remind only", "Jejak dan ingatkan sahaja"))
                if rule.autoPost && !model.ledger.bankAccounts.isEmpty {
                    let account: BankAccount? = model.ledger.bankAccounts.first { $0.id == rule.bankAccountID }
                    LabeledContent(tr("付款账户", "Paid from", "Dibayar daripada"), value: account?.name ?? tr("没选账户", "No account", "Tiada akaun"))
                }
            } footer: {
                if !rule.active, rule.cancelledAt == nil {
                    Text(tr("恢复时会跳过暂停期间。", "Resuming skips the paused periods.", "Menyambung melangkau tempoh dijeda.")).foregroundStyle(IslandTheme.quiet)
                } else if rule.autoPost {
                    Text(tr("自动记的是预计支出，不能证明已经付款。", "Entries added when due are scheduled, not proof of a payment.", "Rekod yang ditambah apabila tiba adalah berjadual, bukan bukti bayaran.")).foregroundStyle(IslandTheme.quiet)
                }
            }
        }
        .yuejiListSurface()
    }
    /// Pauses a bill, or takes it up again without the periods in between.
    private func pause(_ rule: RecurringExpense) {
        model.change { [id = rule.id, active = rule.active] ledger in
            if active {
                if let i = ledger.recurring.firstIndex(where: { $0.id == id }) { ledger.recurring[i].active = false }
            } else { ledger.resumeRule(id) }
        }
    }
    /// A recorded payment that may be this one's, for the user to confirm.
    private func possibleSection(_ rule: RecurringExpense, _ payment: Expense) -> some View {
        let expected = Currency.shown(rule.minor, rule.currency)
        let differs = rule.paymentMinor(payment).map { $0 != rule.minor } ?? true
        return Section {
            VStack(alignment: .leading, spacing: 4) {
                Text(payment.displayName + " · " + Currency.shown(payment.chargedMinor, payment.chargedCurrency))
                    .font(.headline).monospacedDigit()
                Text(dateLabel(payment.date) + " · " + sourceLabel(payment.source)).font(.subheadline).foregroundStyle(IslandTheme.quiet)
                if differs {
                    Text(tr("与预计金额 \(expected) 不同；确认后按新金额提醒。", LocalizedPhrase("Differs from the expected \(expected); confirming uses the new amount from now on."), "Berbeza daripada \(expected) yang dijangka; pengesahan menggunakan amaun baharu selepas ini."))
                        .font(.footnote).foregroundStyle(IslandTheme.quiet)
                }
            }
            Button(tr("是这次的付款", "This is the payment", "Ini bayarannya")) {
                model.change { [ruleID = rule.id, expenseID = payment.id] in try $0.useRenewalPayment(ruleID: ruleID, expenseID: expenseID) }
            }
            Button(tr("不是", "Not this one", "Bukan yang ini")) {
                model.change { [ruleID = rule.id, expenseID = payment.id] in $0.ignoreRenewalPayment(ruleID: ruleID, expenseID: expenseID) }
            }
        } header: { DashboardSectionHeader(title: tr("找到可能的付款", "Possible payment found", "Kemungkinan bayaran ditemui")) }
    }
    /// The expected payment hasn't been recorded: maybe later, maybe missed, maybe cancelled.
    private func awaitedSection(_ rule: RecurringExpense, _ awaited: (date: Date, missed: Bool)) -> some View {
        let day = dateLabel(awaited.date)
        return Section {
            Text(awaited.missed
                 ? tr("没有记录到预计 \(day) 的付款。可能是记录渠道没收到，也可能已经取消。", LocalizedPhrase("No payment was recorded for the expected \(day). The recording channel may have missed it, or it may have been cancelled."), "Tiada bayaran direkod untuk \(day) yang dijangka. Saluran rakaman mungkin terlepas, atau ia mungkin telah dibatalkan.")
                 : tr("预计 \(day) 付款，还没有记录，可能稍后才到。", LocalizedPhrase("A payment was expected on \(day) and hasn't been recorded yet; it may still come."), "Bayaran dijangka pada \(day) dan belum direkod; ia mungkin masih tiba."))
                .font(.subheadline)
            Button(tr("仍在使用", "Still active", "Masih aktif")) { model.change { [id = rule.id] in $0.confirmStillActive(ruleID: id) } }
            Button(tr("记为一笔支出", "Record it as an expense", "Rekod sebagai belanja")) { model.change { [id = rule.id] in try $0.recordAwaitedPayment(ruleID: id) } }
            if awaited.missed {
                Button(tr("标记为已取消", "Mark as cancelled", "Tandakan sebagai dibatalkan"), role: .destructive) { confirmingCancel = true }
            }
        } header: {
            DashboardSectionHeader(title: awaited.missed ? tr("未检测到最近付款", "No recent payment detected", "Tiada bayaran terkini dikesan") : tr("等待付款", "Waiting for payment", "Menunggu bayaran"))
        } footer: {
            Text(tr("“记为一笔支出”按预计金额记账，不能证明已经付款。", "Record it as an expense uses the expected amount; it doesn't prove a payment was made.", "Rekod sebagai belanja menggunakan amaun dijangka; ia tidak membuktikan bayaran telah dibuat.")).foregroundStyle(IslandTheme.quiet)
        }
    }
    private func setReminder(_ id: String, _ days: Int?) {
        Task {
            if days != nil {
                await RenewalReminders.requestPermissionIfNeeded()
                notificationStatus = await RenewalReminders.authorizationStatus()
            }
            model.change { ledger in
                if let i = ledger.recurring.firstIndex(where: { $0.id == id }) { ledger.recurring[i].reminderDays = days }
            }
        }
    }
}

/// Moves a schedule's next payment; later ones follow the cycle from the new date.
struct NextPaymentSheet: View {
    @Environment(\.locale) private var uiLocale
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject var model: LedgerModel
    let rule: RecurringExpense
    @State private var date = Date()
    @State private var initialized = false
    var body: some View {
        let _ = uiLocale.identifier
        NavigationStack {
            Form {
                DatePicker(tr("下次付款日", "Next payment date", "Tarikh bayaran seterusnya"), selection: $date,
                           in: Calendar.app.startOfDay(for: Date())..., displayedComponents: .date)
                    .datePickerStyle(.graphical)
                Text(tr("之后的付款日按周期从这一天推算，提醒会随之更新。", "Later payments follow the cycle from this date, and reminders update to match.", "Bayaran seterusnya mengikut kitaran dari tarikh ini, dan peringatan dikemas kini."))
                    .font(.footnote).foregroundStyle(IslandTheme.quiet)
            }
            .yuejiListSurface().navigationTitle(rule.name).navigationBarTitleDisplayMode(.inline).yuejiSheetSurface()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("取消", "Cancel", "Batal"), systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        model.change { [id = rule.id, newDate = date] in $0.changeNextPayment(ruleID: id, to: newDate) }
                        dismiss()
                    } label: { SaveActionLabel(saving: false) }
                        .yuejiPrimaryButton()
                }
            }
            .onAppear { if !initialized { initialized = true; date = rule.upcomingDate() ?? Date() } }
        }
    }
}

struct UpcomingView: View {
    @Environment(\.locale) private var uiLocale
    @EnvironmentObject var model: LedgerModel
    var initialMonth: Date
    @State private var month = Date()
    @State private var initialized = false
    @State private var upcoming: [PlannedCharge] = []
    @State private var loadedQuery: LedgerTimelineQuery?
    var body: some View {
        let _ = uiLocale.identifier
        let requestedMonth = month, query = model.overviewQuery(month: month)
        List {
            Section {
                MonthPicker(month: $month, spending: false).pageRow()
                DetailCard(tool: .upcoming, title: tr("尚未入账的预计金额", "Estimated unrecorded total", "Anggaran belum direkod"),
                           figure: .cents(upcoming.compactMap(\.myr).reduce(0, +))) { _ in EmptyView() }
                    .cardRow()
            }.listSectionSpacing(8)
            Section {
            if upcoming.contains(where: { $0.myr == nil }) { Text(tr("部分外币缺少汇率，未计入上方合计。", "Some foreign entries lack rates and are excluded from the total.", "Sesetengah rekod asing tiada kadar dan tidak termasuk jumlah.")).foregroundStyle(IslandPalette.pumpkin) }
            if upcoming.isEmpty { Text(tr("所选月份没有未来待记项目。", "No upcoming entries in this month.", "Tiada rekod akan datang dalam bulan ini.")) }
            ForEach(upcoming) { charge in
                RecordRow(symbol: "repeat", color: IslandPalette.pebble, title: charge.name) {
                    Text(Currency.shown(charge.minor, charge.currency))
                } details: {
                    // A forecast, never a confirmed charge.
                    Text(tr("预计 ", "Expected ", "Dijangka ") + dateLabel(charge.date)
                         + (charge.currency == "MYR" ? "" : charge.myr.map { " · ≈ " + money($0) } ?? ""))
                        .font(.footnote).foregroundStyle(IslandTheme.quiet)
                }
                .accessibilityElement(children: .combine)
            }
            } footer: {
            Text(tr("仅预览今天及以后、未入账且未暂停的固定项目；不会计入实际花费。逾期未记的项目请在「账单与订阅」查看。", "Preview of active, unrecorded schedules from today onward; excluded from actual spending. Overdue ones are in Bills & subscriptions.", "Pratonton jadual aktif belum direkod mulai hari ini; tidak termasuk belanja sebenar. Yang tertunggak ada dalam Bil & langganan.")).foregroundStyle(IslandTheme.quiet)
            }
        }.yuejiListSurface().navigationTitle(tr("固定消费预览", "Upcoming bills", "Bil akan datang")).navigationBarTitleDisplayMode(.inline).onAppear { if !initialized { month = initialMonth; initialized = true } }
            .yuejiUpdating(loadedQuery != query)
            .task(id: query) {
                guard loadedQuery != query else { return }
                do {
                    let fresh = try await model.preparedUpcoming(month: requestedMonth)
                    guard !Task.isCancelled, model.overviewQuery(month: month) == query else { return }
                    upcoming = fresh; loadedQuery = query
                } catch is CancellationError { return }
                catch { model.error = error.localizedDescription }
            }
    }
}
