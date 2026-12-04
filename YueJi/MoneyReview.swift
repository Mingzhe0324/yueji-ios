import SwiftUI
import WidgetKit
import UserNotifications

// MARK: - Widget data

/// Keeps the widget's totals in step with the ledger. It runs after every save and refresh, and writes and reloads the
/// widgets only when a number changed.
@MainActor enum WidgetBridge {
    static func publish(_ ledger: Ledger, now: Date = Date()) {
        let calendar = Calendar.current
        let todaySpent = ledger.expenses.filter { $0.countsTowardDailyBudget && calendar.isDate($0.date, inSameDayAs: now) }
            .reduce(0) { $0 + $1.personalSpending }
        let snapshot = BudgetSnapshot(month: BudgetSnapshot.monthKey(now, calendar: calendar), day: calendar.startOfDay(for: now),
                                      budget: ledger.monthlyBudget(monthKey(now)).total, spent: ledger.dailyBudgetSpending(in: now),
                                      todaySpent: todaySpent, language: AppLanguage.code,
                                      hidden: UserDefaults.standard.bool(forKey: "hideOverviewAmounts"), updatedAt: now)
        if var saved = SharedStore.read() {
            saved.updatedAt = snapshot.updatedAt
            if saved == snapshot { return }
        }
        guard SharedStore.write(snapshot) else { return }
        WidgetCenter.shared.reloadAllTimelines()
    }
}

// MARK: - Charge watch

/// A charge worth a second look. Nothing is changed by finding one; the person decides.
struct ChargeFinding: Identifiable, Equatable {
    enum Kind: String, CaseIterable {
        case duplicate, fee, foreignMarkup, priceRise
    }
    let id: String
    let kind: Kind
    let expenseID: String
    let date: Date
    let title: String
    let detail: String
}

enum ChargeWatch {
    /// The list looks back 60 days; notifications cover only the last three.
    static let lookBack: TimeInterval = 60 * 86_400
    /// Findings the person marked fine, as "id,id,…".
    static let dismissedKey = "chargeWatch.dismissed.v1"
    /// A double charge is the same shop and amount within half an hour.
    static let duplicateWindow: TimeInterval = 30 * 60
    /// A foreign card payment this far above the market rate is worth a look.
    static let markupThreshold = 0.015
    /// Words that name a bank or card fee on their own.
    static let feePhrases = ["annual fee", "card fee", "late payment", "late charge", "late fee", "finance charge", "interest charge", "interest charged",
                             "overlimit", "over limit", "cash advance", "atm fee", "withdrawal fee", "foreign transaction", "fx fee", "currency conversion",
                             "conversion fee", "cross border", "overseas transaction", "transaction fee", "processing fee", "service fee", "card replacement",
                             "bank charge", "bank charges", "stamp duty", "duti setem", "caj lewat", "caj tahunan", "caj perkhidmatan", "yuran tahunan",
                             "yuran lewat", "yuran perkhidmatan", "penalty", "penalti", "手续费", "年费", "滞纳金", "罚款", "利息"]
    /// Words that only mean a fee when a bank or card is named too.
    static let feeWords = ["fee", "fees", "charge", "charges", "caj", "interest", "faedah"]
    static let bankWords = ["maybank", "maybank2u", "m2u", "cimb", "public bank", "pbe", "rhb", "hong leong", "hlb", "ambank", "bank islam", "bsn",
                            "uob", "ocbc", "hsbc", "standard chartered", "affin", "alliance bank", "bank rakyat", "agrobank", "muamalat",
                            "aeon credit", "gxbank", "bank", "credit card", "kad kredit", "debit card", "银行", "信用卡"]

    static func parse(_ stored: String) -> Set<String> { Set(stored.split(separator: ",").map(String.init)) }
    static var dismissed: Set<String> { parse(UserDefaults.standard.string(forKey: dismissedKey) ?? "") }

    static func isFee(_ entry: Expense) -> Bool {
        let raw = [entry.merchant, entry.entryDescription ?? "", entry.note ?? ""].joined(separator: " ")
        let text = " " + TaxRelief.words(raw).joined(separator: " ") + " "
        guard guessCategory(entry.merchant, description: entry.entryDescription ?? "") != "餐饮" else { return false }
        if feePhrases.contains(where: { TaxRelief.mentions($0, in: text) }) { return true }
        return feeWords.contains { TaxRelief.mentions($0, in: text) } && bankWords.contains { TaxRelief.mentions($0, in: text) }
    }

    /// How far a foreign payment's ringgit amount is above the market rate: the rate it was saved with when that came from
    /// the market, otherwise the saved market rate for the currency if it is within a week of the payment.
    static func markup(_ entry: Expense, rates: [String: RateQuote]) -> Double? {
        guard let fx = entry.foreign, fx.minor > 0, entry.cents > 0 else { return nil }
        let reference: Decimal
        if fx.quote.source == "Frankfurter" {
            reference = fx.quote.value
        } else if let market = rates[fx.currency], market.source == "Frankfurter", abs(market.date.timeIntervalSince(entry.date)) <= 7 * 86_400 {
            reference = market.value
        } else {
            return nil
        }
        let units = Decimal(fx.minor) / Decimal(Currency.scale(fx.currency))
        guard reference > 0, units > 0 else { return nil }
        let implied = Decimal(entry.cents) / 100 / units
        return NSDecimalNumber(decimal: implied / reference).doubleValue - 1
    }

    static func findings(_ ledger: Ledger, now: Date = Date(), dismissed: Set<String> = [], includePriceRises: Bool = true) -> [ChargeFinding] {
        let since = now.addingTimeInterval(-lookBack)
        func recent(_ date: Date) -> Bool { date >= since && date <= now }
        var result: [ChargeFinding] = []
        // The duplicate review already pairs same-amount entries; a double charge is the same shop within half an hour.
        for pair in ledger.duplicatePairs() where recent(pair.second.date) {
            let first = pair.first, second = pair.second
            guard !friendKey(first.merchant).isEmpty, friendKey(first.merchant) == friendKey(second.merchant),
                  first.source != "固定消费", second.source != "固定消费",
                  abs(second.date.timeIntervalSince(first.date)) <= duplicateWindow else { continue }
            let amount = second.foreign.map { Currency.display($0.minor, $0.currency) } ?? money(second.cents)
            result.append(ChargeFinding(id: "duplicate|" + pair.id, kind: .duplicate, expenseID: second.id, date: second.date,
                                        title: tr("可能重复扣款", "Possible double charge", "Kemungkinan caj berganda"),
                                        detail: second.displayName + " · " + amount + tr("，半小时内扣了两次。", ", charged twice within half an hour.", ", dicaj dua kali dalam setengah jam.")))
        }
        for entry in ledger.expenses where recent(entry.date) && !entry.isLoan && entry.cents > 0 {
            if isFee(entry) {
                result.append(ChargeFinding(id: "fee|" + entry.id, kind: .fee, expenseID: entry.id, date: entry.date,
                                            title: tr("银行手续费或利息", "Bank fee or interest", "Yuran atau faedah bank"),
                                            detail: entry.displayName + " · " + money(entry.cents) + tr("。可以问银行能否豁免。", ". Ask the bank whether it can be waived.", ". Tanya bank sama ada boleh dikecualikan.")))
            }
            if let markup = markup(entry, rates: ledger.rates), markup >= markupThreshold {
                let extra = entry.cents - Int((Double(entry.cents) / (1 + markup)).rounded())
                let percent = String(format: "%.1f", markup * 100)
                result.append(ChargeFinding(id: "fx|" + entry.id, kind: .foreignMarkup, expenseID: entry.id, date: entry.date,
                                            title: tr("外币汇率偏高", "Foreign rate above market", "Kadar asing melebihi pasaran"),
                                            detail: entry.displayName + tr("：比市场汇率高 \(percent)%，约多付 \(money(extra))。", LocalizedPhrase(": \(percent)% above the market rate, about \(money(extra)) extra."), ": \(percent)% melebihi kadar pasaran, kira-kira \(money(extra)) lebih.")))
            }
        }
        if includePriceRises {
            for alert in ledger.subscriptionChangeAlerts(now: now) {
                guard let previous = alert.previous, let entry = ledger.expenses.first(where: { $0.id == alert.expenseID }), recent(entry.date) else { continue }
                result.append(ChargeFinding(id: "rise|" + alert.id, kind: .priceRise, expenseID: alert.expenseID, date: entry.date,
                                            title: tr("订阅涨价", "Subscription price rise", "Kenaikan harga langganan"),
                                            detail: alert.name + ": " + Currency.display(previous, alert.currency) + " → " + Currency.display(alert.amount, alert.currency)))
            }
        }
        return result.filter { !dismissed.contains($0.id) }.sorted { $0.date == $1.date ? $0.id < $1.id : $0.date > $1.date }
    }
}

extension ChargeFinding.Kind {
    var title: String {
        switch self {
        case .duplicate: return tr("可能重复扣款", "Possible double charges", "Kemungkinan caj berganda")
        case .fee: return tr("银行手续费与利息", "Bank fees and interest", "Yuran dan faedah bank")
        case .foreignMarkup: return tr("外币汇率偏高", "Foreign rates above market", "Kadar asing melebihi pasaran")
        case .priceRise: return tr("订阅涨价", "Subscription price rises", "Kenaikan harga langganan")
        }
    }
    var explanation: String {
        switch self {
        case .duplicate: return tr("同一商家、同样金额在半小时内出现两次。若确实是两笔，可在重复账目检查里标记。", "The same shop and amount twice within half an hour. If they really are two payments, mark them in the duplicate review.", "Kedai dan amaun sama dua kali dalam setengah jam. Jika benar dua bayaran, tandakan dalam semakan pendua.")
        case .fee: return tr("年费、迟缴费、利息、手续费等。很多银行愿意豁免第一次。", "Annual and late fees, interest and service charges. Many banks waive a first one if you ask.", "Yuran tahunan dan lewat, faedah dan caj perkhidmatan. Banyak bank mengecualikan yang pertama jika diminta.")
        case .foreignMarkup: return tr("按保存的市场汇率比较。刷卡时选择当地货币通常更便宜。", "Compared with the saved market rate. Paying in the local currency is usually cheaper.", "Berbanding kadar pasaran yang disimpan. Membayar dalam mata wang tempatan biasanya lebih murah.")
        case .priceRise: return tr("和之前的扣款比较。可以确认是否换了套餐。", "Compared with earlier charges. Check whether the plan changed.", "Berbanding caj terdahulu. Semak sama ada pelan berubah.")
        }
    }
    var symbol: String {
        switch self {
        case .duplicate: return "doc.on.doc.fill"
        case .fee: return "building.columns.fill"
        case .foreignMarkup: return "dollarsign.arrow.circlepath"
        case .priceRise: return "arrow.up.circle.fill"
        }
    }
}

/// Tells the person about new double charges, fees and foreign markups from the last three days, each once. Price rises
/// have their own subscription notification. On by default; the setting is in Notifications.
actor ChargeWatchNotifier {
    static let shared = ChargeWatchNotifier()
    static let enabledKey = "chargeWatchAlerts.v1"
    private var checking = false
    static var enabled: Bool { UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true }

    func check(now: Date = Date()) async {
        guard !checking, Self.enabled else { return }
        checking = true
        defer { checking = false }
        let defaults = UserDefaults.standard
        let store = LocalStore.shared
        guard store.isActive, let ledger = try? store.read() else { return }
        let key = "chargeWatchSent.v1." + store.folder.path
        var sent = Set(defaults.stringArray(forKey: key) ?? [])
        let fresh = ChargeWatch.findings(ledger, now: now, dismissed: ChargeWatch.dismissed, includePriceRises: false)
            .filter { now.timeIntervalSince($0.date) <= 3 * 86_400 && !sent.contains($0.id) }
        guard !fresh.isEmpty else { return }
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else { return }
        for finding in fresh.prefix(3) {
            guard Self.enabled, store.isActive else { break }
            let content = UNMutableNotificationContent()
            content.title = finding.title
            content.body = defaults.bool(forKey: "hideNotificationDetails") ? tr("打开月记查看这笔扣款。", "Open YueJi to check this charge.", "Buka YueJi untuk menyemak caj ini.") : finding.detail
            content.sound = LedgerNotifications.automationSound
            content.userInfo = ["recordID": finding.expenseID, "recordKind": "expense"]
            do {
                try await center.add(UNNotificationRequest(identifier: "yueji.chargewatch." + finding.id, content: content, trigger: nil))
                sent.insert(finding.id)
            } catch { break }
        }
        defaults.set(Array(sent.prefix(1000)), forKey: key)
    }
}

// MARK: - Monthly review

struct MonthlyReview: Equatable {
    struct Part: Identifiable, Equatable {
        let id: String
        let name: String
        let cents: Int
        var previous = 0
        var count = 0
    }
    /// The first moment of the month.
    let month: Date
    let spent: Int
    let previous: Int
    /// The average of the up to three months before that had spending.
    let usual: Int
    let budget: Int
    let budgetSpent: Int
    let income: Int
    let categories: [Part]
    let merchants: [Part]
    let largest: [Expense]
    let quietDays: Int
    /// Days looked at: the whole month once it has ended, otherwise up to today.
    let days: Int
    let entries: Int
    let findings: Int
    /// The category that grew most against the month before, from RM10.
    var biggestRise: Part? {
        categories.filter { $0.cents - $0.previous >= 1_000 }.max { $0.cents - $0.previous < $1.cents - $1.previous }
    }
    /// Plain facts for the on-device model; its summary may use only these.
    var facts: String {
        var lines = ["Month: " + month.formatted(.dateTime.year().month(.wide))]
        lines.append("Spent: " + money(spent) + "; month before: " + money(previous) + "; usual month: " + money(usual))
        if budget > 0 { lines.append("Budget: " + money(budget) + "; spending counted toward it: " + money(budgetSpent)) }
        if income > 0 { lines.append("Income recorded: " + money(income)) }
        if !categories.isEmpty {
            lines.append("Top categories: " + categories.map { $0.name + " " + money($0.cents) + " (month before " + money($0.previous) + ")" }.joined(separator: "; "))
        }
        if let rise = biggestRise { lines.append("Biggest rise: " + rise.name + " up " + money(rise.cents - rise.previous)) }
        if !merchants.isEmpty {
            lines.append("Top shops: " + merchants.map { $0.name + " " + money($0.cents) + " in " + String($0.count) + " payments" }.joined(separator: "; "))
        }
        if !largest.isEmpty { lines.append("Largest purchases: " + largest.map { $0.displayName + " " + money($0.personalSpending) }.joined(separator: "; ")) }
        lines.append("Days without spending: " + String(quietDays) + " of " + String(days))
        if findings > 0 { lines.append("Charges worth checking: " + String(findings)) }
        return lines.joined(separator: "\n")
    }
}

extension Ledger {
    func monthlyReview(_ month: Date, now: Date = Date(), calendar: Calendar = .current, dismissed: Set<String> = []) -> MonthlyReview {
        let start = calendar.dateInterval(of: .month, for: month)?.start ?? calendar.startOfDay(for: month)
        let end = calendar.date(byAdding: .month, value: 1, to: start) ?? start
        func monthStart(_ offset: Int) -> Date { calendar.date(byAdding: .month, value: offset, to: start) ?? start }
        func payments(from: Date, to: Date) -> [Expense] {
            expenses.filter { !$0.isLoan && $0.personalSpending > 0 && $0.date >= from && $0.date < to }
        }
        func total(_ list: [Expense]) -> Int { list.reduce(0) { $0 + $1.personalSpending } }
        func byCategory(_ list: [Expense]) -> [String: Int] {
            var result: [String: Int] = [:]
            for entry in list {
                for (key, cents) in entry.categoryDistribution(total: entry.personalSpending) { result[key, default: 0] += cents }
            }
            return result
        }
        let current = payments(from: start, to: end)
        let before = payments(from: monthStart(-1), to: start)
        let earlier = (1...3).map { total(payments(from: monthStart(-$0), to: monthStart(1 - $0))) }.filter { $0 > 0 }
        let last = byCategory(before)
        let categories = byCategory(current).map { MonthlyReview.Part(id: $0.key, name: categoryLabel($0.key), cents: $0.value, previous: last[$0.key] ?? 0) }
            .sorted { $0.cents == $1.cents ? $0.id < $1.id : $0.cents > $1.cents }
        var shops: [String: MonthlyReview.Part] = [:]
        for entry in current.sorted(by: { $0.date < $1.date }) {
            let key = friendKey(entry.merchant)
            guard !key.isEmpty else { continue }
            let old = shops[key]
            shops[key] = MonthlyReview.Part(id: key, name: entry.displayName, cents: (old?.cents ?? 0) + entry.personalSpending, count: (old?.count ?? 0) + 1)
        }
        let merchants = shops.values.sorted { $0.cents == $1.cents ? $0.id < $1.id : $0.cents > $1.cents }
        let largest = current.sorted { $0.personalSpending == $1.personalSpending ? $0.id < $1.id : $0.personalSpending > $1.personalSpending }
        let counted: Int
        if now >= end { counted = calendar.range(of: .day, in: .month, for: start)?.count ?? 30 }
        else if now < start { counted = 0 }
        else { counted = (calendar.dateComponents([.day], from: start, to: calendar.startOfDay(for: now)).day ?? 0) + 1 }
        let spendingDays = Set(current.filter { $0.date <= now }.map { calendar.startOfDay(for: $0.date) }).count
        let income = incomes.filter { $0.date >= start && $0.date < end }.reduce(0) { $0 + $1.cents }
            + tngNotices.filter { $0.isConfirmedIncome && $0.date >= start && $0.date < end }.reduce(0) { $0 + $1.confirmedIncomeCents }
        let findings = ChargeWatch.findings(self, now: min(now, end), dismissed: dismissed).filter { $0.date >= start && $0.date < end }.count
        return MonthlyReview(month: start, spent: total(current), previous: total(before),
                             usual: earlier.isEmpty ? 0 : earlier.reduce(0, +) / earlier.count,
                             budget: monthlyBudget(monthKey(start)).total, budgetSpent: dailyBudgetSpending(in: start), income: income,
                             categories: Array(categories.prefix(5)), merchants: Array(merchants.prefix(3)), largest: Array(largest.prefix(3)),
                             quietDays: max(0, counted - spendingDays), days: counted, entries: current.count, findings: findings)
    }
}

/// A notification at 9:00 on the 1st of every month that last month's review is ready. On by default; the setting is in
/// Notifications. It never asks for permission itself.
enum MonthlyReviewReminder {
    static let enabledKey = "monthlyReviewReminder.v1"
    static let identifier = "yueji.monthlyreview"
    static var enabled: Bool { UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true }
    static func sync() async {
        let center = UNUserNotificationCenter.current()
        guard enabled else { center.removePendingNotificationRequests(withIdentifiers: [identifier]); return }
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else { return }
        let title = tr("上个月的回顾好了", "Last month's review is ready", "Ulasan bulan lepas sudah sedia")
        let body = tr("看看钱花到哪里、哪些变多了，以及值得检查的扣款。", "See where the money went, what grew and which charges are worth a check.", "Lihat ke mana wang pergi, apa yang meningkat dan caj yang perlu disemak.")
        let pending = await center.pendingNotificationRequests()
        if pending.contains(where: { $0.identifier == identifier && $0.content.title == title && $0.content.body == body }) { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        content.userInfo = ["recordID": "previous", "recordKind": "review"]
        let trigger = UNCalendarNotificationTrigger(dateMatching: DateComponents(day: 1, hour: 9, minute: 0), repeats: true)
        try? await center.add(UNNotificationRequest(identifier: identifier, content: content, trigger: trigger))
    }
    /// The month a review opens on: the one before today's.
    static func previousMonth(now: Date = Date(), calendar: Calendar = .current) -> Date {
        let start = calendar.dateInterval(of: .month, for: now)?.start ?? now
        return calendar.date(byAdding: .month, value: -1, to: start) ?? start
    }
}

// MARK: - Screens

/// The Overview's review and charge-check card: last month's review during the first week, and charges worth a look.
/// Absent when there is neither.
struct MoneyWatchSection: View {
    @Environment(\.locale) private var uiLocale
    @EnvironmentObject private var model: LedgerModel
    @AppStorage(ChargeWatch.dismissedKey) private var dismissedText = ""
    var body: some View {
        let _ = uiLocale.identifier
        let now = Date()
        let lastMonth = MonthlyReviewReminder.previousMonth(now: now)
        let showsReview = Calendar.current.component(.day, from: now) <= 7
            && model.ledger.expenses.contains { monthKey($0.date) == monthKey(lastMonth) }
        let findings = ChargeWatch.findings(model.ledger, now: now, dismissed: ChargeWatch.parse(dismissedText), includePriceRises: false)
        if showsReview || !findings.isEmpty {
            Section {
                if showsReview {
                    let name = lastMonth.formatted(.dateTime.month(.wide))
                    NavigationLink { MonthlyReviewView(month: lastMonth) } label: {
                        IslandRowLabel(title: tr("\(name)回顾", LocalizedPhrase("\(name) review"), "Ulasan \(name)"), symbol: "doc.text.magnifyingglass", color: IslandPalette.sky)
                    }
                }
                if !findings.isEmpty {
                    NavigationLink { ChargeWatchView() } label: {
                        IslandRowLabel(title: tr("有 \(findings.count) 笔扣款值得检查", LocalizedPhrase("\(findings.count) charges worth checking"), "\(findings.count) caj perlu disemak"),
                                       symbol: "exclamationmark.shield.fill", color: IslandPalette.coral)
                    }
                }
            } header: {
                DashboardSectionHeader(title: tr("回顾与检查", "Review & check", "Ulasan & semakan"))
            }
        }
    }
}

struct ChargeWatchView: View {
    @Environment(\.locale) private var uiLocale
    @EnvironmentObject private var model: LedgerModel
    @AppStorage(ChargeWatch.dismissedKey) private var dismissedText = ""
    var body: some View {
        let _ = uiLocale.identifier
        let findings = ChargeWatch.findings(model.ledger, dismissed: ChargeWatch.parse(dismissedText))
        List {
            if findings.isEmpty {
                IslandEmptyState(title: tr("没有需要检查的扣款", "Nothing to check", "Tiada yang perlu disemak"),
                                 message: tr("近 60 天没有重复扣款、银行手续费、偏高的外币汇率或订阅涨价。", "No double charges, bank fees, high foreign rates or subscription rises in the last 60 days.", "Tiada caj berganda, yuran bank, kadar asing tinggi atau kenaikan langganan dalam 60 hari lalu."),
                                 mood: .happy)
                    .listRowBackground(Color.clear)
            }
            ForEach(ChargeFinding.Kind.allCases, id: \.self) { kind in
                let items = findings.filter { $0.kind == kind }
                if !items.isEmpty {
                    Section {
                        ForEach(items) { finding in
                            NavigationLink { destination(finding) } label: { ChargeFindingRow(finding: finding) }
                                .swipeActions {
                                    Button(tr("没问题", "It's fine", "Tiada masalah")) { dismiss(finding) }.tint(.gray)
                                }
                        }
                    } header: {
                        Text(kind.title)
                    } footer: {
                        Text(kind.explanation)
                    }
                }
            }
            if !dismissedText.isEmpty {
                Section {
                    Button(tr("重新显示标记为没问题的项目", "Show the ones marked fine again", "Tunjukkan semula yang ditanda tiada masalah")) { dismissedText = "" }
                }
            }
        }
        .yuejiListSurface()
        .navigationTitle(tr("扣款检查", "Charge watch", "Pemantauan caj"))
    }
    @ViewBuilder private func destination(_ finding: ChargeFinding) -> some View {
        if finding.kind == .duplicate {
            DuplicateReviewView()
        } else {
            ExpenseDetailView(id: finding.expenseID, embeddedInNavigation: true)
        }
    }
    private func dismiss(_ finding: ChargeFinding) {
        dismissedText = ChargeWatch.parse(dismissedText).union([finding.id]).sorted().joined(separator: ",")
    }
}

private struct ChargeFindingRow: View {
    let finding: ChargeFinding
    var body: some View {
        HStack(spacing: 12) {
            IslandIconTile(symbol: finding.kind.symbol, color: finding.kind == .priceRise ? IslandPalette.pumpkin : IslandPalette.coral, size: 30, filled: true)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(finding.detail).foregroundStyle(.primary).lineLimit(3)
                Text(finding.date.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

struct MonthlyReviewView: View {
    @Environment(\.locale) private var uiLocale
    @EnvironmentObject private var model: LedgerModel
    @AppStorage(ChargeWatch.dismissedKey) private var dismissedText = ""
    @State var month: Date
    @State private var summary: String?
    @State private var writing = false
    private var canGoForward: Bool {
        let next = Calendar.current.date(byAdding: .month, value: 1, to: month) ?? month
        return (Calendar.current.dateInterval(of: .month, for: next)?.start ?? next) <= Date()
    }
    var body: some View {
        let _ = uiLocale.identifier
        let review = model.ledger.monthlyReview(month, dismissed: ChargeWatch.parse(dismissedText))
        List {
            Section {
                HStack {
                    Button { shift(-1) } label: { Image(systemName: "chevron.left") }
                        .buttonStyle(.borderless).accessibilityLabel(tr("上个月", "Previous month", "Bulan sebelumnya"))
                    Spacer()
                    Text(review.month.formatted(.dateTime.year().month(.wide))).font(.headline)
                    Spacer()
                    Button { shift(1) } label: { Image(systemName: "chevron.right") }
                        .buttonStyle(.borderless).disabled(!canGoForward).accessibilityLabel(tr("下个月", "Next month", "Bulan berikutnya"))
                }
            }
            if review.entries == 0 {
                IslandEmptyState(title: tr("这个月没有消费记录", "No spending recorded this month", "Tiada belanja direkod bulan ini"), mood: .sleepy)
                    .listRowBackground(Color.clear)
            } else {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(tr("本月消费", "Spent this month", "Belanja bulan ini")).font(.subheadline).foregroundStyle(.secondary)
                        Text(money(review.spent)).font(.largeTitle.bold()).monospacedDigit()
                        let line = comparison(review)
                        if !line.isEmpty { Text(line).font(.footnote).foregroundStyle(.secondary) }
                    }
                    .padding(.vertical, 6)
                }
                if summary != nil || writing {
                    Section {
                        if let summary {
                            Text(summary)
                        } else {
                            HStack(spacing: 10) {
                                ProgressView()
                                Text(tr("本机 AI 正在写小结…", "On-device AI is writing a summary…", "AI pada peranti sedang menulis ringkasan…")).foregroundStyle(.secondary)
                            }
                        }
                    } header: {
                        Text(tr("小结", "Summary", "Ringkasan"))
                    } footer: {
                        Text(tr("由 iPhone 上的 Apple AI 根据下面的数字写成，不会上传。", "Written by Apple's on-device AI from the figures below; nothing is uploaded.", "Ditulis oleh AI Apple pada peranti daripada angka di bawah; tiada yang dimuat naik."))
                    }
                }
                Section(tr("预算与收入", "Budget & income", "Bajet & pendapatan")) {
                    if review.budget > 0 {
                        LabeledContent(tr("预算", "Budget", "Bajet"), value: money(review.budgetSpent) + " / " + money(review.budget))
                        Text(review.budgetSpent <= review.budget
                             ? tr("比预算少花 ", "Under budget by ", "Bawah bajet sebanyak ") + money(review.budget - review.budgetSpent)
                             : tr("超出预算 ", "Over budget by ", "Melebihi bajet sebanyak ") + money(review.budgetSpent - review.budget))
                            .foregroundStyle(review.budgetSpent <= review.budget ? IslandPalette.mint : Color.orange)
                    }
                    if review.income > 0 {
                        LabeledContent(tr("收入", "Income", "Pendapatan"), value: money(review.income))
                        LabeledContent(tr("收入减消费", "Income minus spending", "Pendapatan tolak belanja"),
                                       value: (review.income >= review.spent ? "+" : "−") + money(abs(review.income - review.spent)))
                    }
                    LabeledContent(tr("没有消费的日子", "Days without spending", "Hari tanpa belanja"), value: String(review.quietDays) + " / " + String(review.days))
                }
                Section(tr("分类", "Categories", "Kategori")) {
                    ForEach(review.categories) { part in
                        HStack {
                            Text(part.name)
                            Spacer()
                            VStack(alignment: .trailing, spacing: 2) {
                                Text(money(part.cents)).monospacedDigit()
                                Text(change(part)).font(.caption).foregroundStyle(part.cents > part.previous ? Color.orange : Color.secondary)
                            }
                        }
                    }
                }
                if !review.merchants.isEmpty {
                    Section(tr("花得最多的商家", "Top shops", "Kedai utama")) {
                        ForEach(review.merchants) { part in
                            HStack {
                                Text(part.name).lineLimit(1)
                                Spacer()
                                Text(money(part.cents) + " · " + String(part.count) + "×").monospacedDigit().foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                Section(tr("最大的几笔", "Largest purchases", "Pembelian terbesar")) {
                    ForEach(review.largest) { entry in
                        NavigationLink { ExpenseDetailView(id: entry.id, embeddedInNavigation: true) } label: {
                            HStack {
                                Text(entry.displayName).lineLimit(1)
                                Spacer()
                                Text(money(entry.personalSpending)).monospacedDigit().foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                if review.findings > 0 {
                    Section {
                        NavigationLink { ChargeWatchView() } label: {
                            Label(tr("有 \(review.findings) 笔扣款值得检查", LocalizedPhrase("\(review.findings) charges worth checking"), "\(review.findings) caj perlu disemak"),
                                  systemImage: "exclamationmark.shield.fill")
                        }
                    }
                }
            }
        }
        .yuejiListSurface()
        .navigationTitle(tr("月度回顾", "Monthly review", "Ulasan bulanan"))
        .task(id: review.facts) { await write(review) }
    }
    private func shift(_ months: Int) {
        month = Calendar.current.date(byAdding: .month, value: months, to: month) ?? month
    }
    private func comparison(_ review: MonthlyReview) -> String {
        var parts: [String] = []
        if review.previous > 0 {
            let change = Int((Double(review.spent - review.previous) / Double(review.previous) * 100).rounded())
            let less = -change
            parts.append(change >= 0
                         ? tr("比上月多 \(change)%", LocalizedPhrase("\(change)% more than the month before"), "\(change)% lebih daripada bulan sebelumnya")
                         : tr("比上月少 \(less)%", LocalizedPhrase("\(less)% less than the month before"), "\(less)% kurang daripada bulan sebelumnya"))
        }
        if review.usual > 0 { parts.append(tr("平常约 ", "Usually about ", "Biasanya kira-kira ") + money(review.usual)) }
        return parts.joined(separator: " · ")
    }
    private func change(_ part: MonthlyReview.Part) -> String {
        if part.previous == 0 { return tr("上月没有", "None the month before", "Tiada bulan sebelumnya") }
        let difference = part.cents - part.previous
        return (difference >= 0 ? "+" : "−") + money(abs(difference))
    }
    private func write(_ review: MonthlyReview) async {
        summary = nil
        guard review.entries > 0 else { return }
        let facts = review.facts
        let key = "monthlyReview.summary.v1." + monthKey(review.month) + "." + AppLanguage.code
        if let saved = UserDefaults.standard.dictionary(forKey: key) as? [String: String], saved["facts"] == facts, let text = saved["text"] {
            summary = text
            return
        }
        guard YueJiAI.appleModelReady else { return }
        writing = true
        defer { writing = false }
        guard let text = try? await YueJiAI.monthSummary(facts: facts), !Task.isCancelled else { return }
        summary = text
        UserDefaults.standard.set(["facts": facts, "text": text], forKey: key)
    }
}
