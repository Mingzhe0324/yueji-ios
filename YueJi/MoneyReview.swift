import SwiftUI
import WidgetKit
import UserNotifications

// MARK: - Widget data

/// The ledger's key for a month. Inside `BudgetSnapshot`, `monthKey` means the snapshot's own.
private func ledgerMonth(_ date: Date) -> String { monthKey(date) }

extension BudgetSnapshot {
    /// The month's budget and today's part of it, as the widget and the Overview both show them.
    @MainActor init(ledger: Ledger, now: Date = Date()) {
        let calendar = Calendar.app
        var todaySpent = 0
        for entry in ledger.expenses where entry.countsTowardDailyBudget && calendar.isDate(entry.date, inSameDayAs: now) {
            todaySpent += entry.personalSpending
        }
        self.init(month: BudgetSnapshot.monthKey(now, calendar: calendar), day: calendar.startOfDay(for: now),
                  budget: ledger.monthlyBudget(ledgerMonth(now)).total, spent: ledger.dailyBudgetSpending(in: now),
                  todaySpent: todaySpent, language: AppLanguage.code,
                  hidden: UserDefaults.standard.bool(forKey: "hideOverviewAmounts"), updatedAt: now,
                  stars: DailyStars.enabled ? StarSnapshot(WrittenDays(ledger: ledger), today: DayNumber.of(now)) : nil,
                  goals: BudgetSnapshot.goals(of: ledger.savingsGoals))
    }
    /// The goals as jars, the one with the newest entry first; without one they keep the ledger's order.
    static func goals(of goals: [SavingsGoal]) -> [JarSnapshot] {
        let newest: [Date] = goals.map { $0.entries.map(\.date).max() ?? .distantPast }
        let order: [Int] = goals.indices.sorted { newest[$0] == newest[$1] ? $0 < $1 : newest[$0] > newest[$1] }
        // More than anybody would look through in a widget's settings.
        return order.prefix(12).map { index -> JarSnapshot in
            let goal: SavingsGoal = goals[index]
            return JarSnapshot(id: goal.id, name: goal.name, saved: goal.balance, target: goal.target)
        }
    }
}

/// Keeps the widget's totals in step with the ledger. It runs after every save and refresh, and writes and reloads the
/// widgets only when a number changed.
@MainActor enum WidgetBridge {
    static func publish(_ ledger: Ledger, now: Date = Date()) {
        let snapshot = BudgetSnapshot(ledger: ledger, now: now)
        if var saved = SharedStore.read() {
            saved.updatedAt = snapshot.updatedAt
            if saved == snapshot { return }
        }
        guard SharedStore.write(snapshot) else { return }
        WidgetCenter.shared.reloadAllTimelines()
    }
}
/// The widgets also say what these settings decide, so they are written again as soon as one of them changes.
struct WidgetsFollowSettings: ViewModifier {
    @EnvironmentObject private var model: LedgerModel
    @AppStorage("hideOverviewAmounts") private var hidden = false
    @AppStorage("appLanguage") private var language = "system"
    @AppStorage(DailyStars.settingKey) private var starred = true
    private struct Choice: Equatable { let hidden: Bool; let language: String; let starred: Bool }
    func body(content: Content) -> some View {
        content.onChange(of: Choice(hidden: hidden, language: language, starred: starred)) { _, _ in
            guard model.loaded, !model.isPreview else { return }
            WidgetBridge.publish(model.ledger)
        }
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
        for pair in ledger.duplicatePairs(since: since) where recent(pair.second.date) {
            let first = pair.first, second = pair.second
            guard !friendKey(first.merchant).isEmpty, friendKey(first.merchant) == friendKey(second.merchant),
                  first.source != "固定消费", second.source != "固定消费",
                  abs(second.date.timeIntervalSince(first.date)) <= duplicateWindow else { continue }
            let amount = second.foreign.map { Currency.display($0.minor, $0.currency) } ?? money(second.cents)
            result.append(ChargeFinding(id: "duplicate|" + pair.id, kind: .duplicate, expenseID: second.id, date: second.date,
                                        title: tr("可能重复扣款", "Possible double charge", "Kemungkinan caj berganda"),
                                        detail: "\(second.displayName) · \(amount)" + tr("，半小时内扣了两次。", ", charged twice within half an hour.", ", dicaj dua kali dalam setengah jam.")))
        }
        for entry in ledger.expenses where recent(entry.date) && !entry.isLoan && entry.cents > 0 {
            if isFee(entry) {
                result.append(ChargeFinding(id: "fee|" + entry.id, kind: .fee, expenseID: entry.id, date: entry.date,
                                            title: tr("银行手续费或利息", "Bank fee or interest", "Yuran atau faedah bank"),
                                            detail: "\(entry.displayName) · \(money(entry.cents))" + tr("。可以问银行能否豁免。", ". Ask the bank whether it can be waived.", ". Tanya bank sama ada boleh dikecualikan.")))
            }
            if let markup = markup(entry, rates: ledger.rates), markup >= markupThreshold {
                let fair: Double = Double(entry.cents) / (1 + markup)
                let extra: Int = entry.cents - Int(fair.rounded())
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
                                            detail: "\(alert.name): \(Currency.display(previous, alert.currency)) → \(Currency.display(alert.amount, alert.currency))"))
            }
        }
        let kept: [ChargeFinding] = result.filter { !dismissed.contains($0.id) }
        return kept.sorted { (a: ChargeFinding, b: ChargeFinding) -> Bool in
            if a.date != b.date { return a.date > b.date }
            return a.id < b.id
        }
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
        /// A shop's: what was last bought there.
        var category = ""
        var growth: Int { cents - previous }
        /// Larger amounts first; equal amounts in a stable order.
        static func larger(_ a: Part, _ b: Part) -> Bool { a.cents != b.cents ? a.cents > b.cents : a.id < b.id }
    }
    /// The first moment of the month.
    let month: Date
    let spent: Int
    /// The month before: all of it, or its first days while this month is still running.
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
    /// Not over yet: it is compared with the same days of the month before.
    var running = false
    /// The category that grew most against the month before, from RM10.
    var biggestRise: Part? {
        var best: Part?
        for part in categories where part.growth >= 1_000 && part.growth > (best?.growth ?? 0) { best = part }
        return best
    }
    /// Plain facts for the on-device model; its summary may use only these.
    var facts: String {
        let monthName: String = month.appFormatted(.dateTime.year().month(.wide))
        var lines: [String] = ["Month: \(monthName)"]
        let before: String = running ? "same days of the month before" : "month before"
        lines.append("Spent\(running ? " so far" : ""): \(money(spent)); \(before): \(money(previous)); usual month: \(money(usual))")
        if budget > 0 { lines.append("Budget: \(money(budget)); spending counted toward it: \(money(budgetSpent))") }
        if income > 0 { lines.append("Income recorded: \(money(income))") }
        if !categories.isEmpty {
            let parts: [String] = categories.map { (part: Part) -> String in "\(part.name) \(money(part.cents)) (\(before) \(money(part.previous)))" }
            lines.append("Top categories: \(parts.joined(separator: "; "))")
        }
        if let rise = biggestRise { lines.append("Biggest rise: \(rise.name) up \(money(rise.growth))") }
        if !merchants.isEmpty {
            let parts: [String] = merchants.map { (part: Part) -> String in "\(part.name) \(money(part.cents)) in \(part.count) payments" }
            lines.append("Top shops: \(parts.joined(separator: "; "))")
        }
        if !largest.isEmpty {
            let parts: [String] = largest.map { (entry: Expense) -> String in "\(entry.displayName) \(money(entry.personalSpending))" }
            lines.append("Largest purchases: \(parts.joined(separator: "; "))")
        }
        lines.append("Days without spending: \(quietDays) of \(days)")
        if findings > 0 { lines.append("Charges worth checking: \(findings)") }
        return lines.joined(separator: "\n")
    }
}

extension Ledger {
    func monthlyReview(_ month: Date, now: Date = Date(), calendar: Calendar = .app, dismissed: Set<String> = []) -> MonthlyReview {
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
        let counted: Int
        if now >= end { counted = calendar.range(of: .day, in: .month, for: start)?.count ?? 30 }
        else if now < start { counted = 0 }
        else { counted = (calendar.dateComponents([.day], from: start, to: calendar.startOfDay(for: now)).day ?? 0) + 1 }
        // One day of January against the whole of December would always look like saving.
        let running: Bool = now >= start && now < end
        let sameDays: Date = calendar.date(byAdding: .day, value: counted, to: monthStart(-1)) ?? start
        let before = payments(from: monthStart(-1), to: running ? min(sameDays, start) : start)
        var earlier: [Int] = []
        for offset in 1...3 {
            let spent = total(payments(from: monthStart(-offset), to: monthStart(1 - offset)))
            if spent > 0 { earlier.append(spent) }
        }
        let last: [String: Int] = byCategory(before)
        var categories: [MonthlyReview.Part] = []
        for (key, cents) in byCategory(current) {
            let previous: Int = last[key] ?? 0
            categories.append(MonthlyReview.Part(id: key, name: categoryLabel(key), cents: cents, previous: previous))
        }
        categories.sort(by: MonthlyReview.Part.larger)
        var shops: [String: MonthlyReview.Part] = [:]
        for entry in current.sorted(by: { $0.date < $1.date }) {
            let key = friendKey(entry.merchant)
            guard !key.isEmpty else { continue }
            let oldCents: Int = shops[key]?.cents ?? 0
            let oldCount: Int = shops[key]?.count ?? 0
            shops[key] = MonthlyReview.Part(id: key, name: entry.displayName, cents: oldCents + entry.personalSpending, count: oldCount + 1,
                                                 category: entry.category)
        }
        let merchants: [MonthlyReview.Part] = shops.values.sorted(by: MonthlyReview.Part.larger)
        let largest: [Expense] = current.sorted { (a: Expense, b: Expense) -> Bool in
            if a.personalSpending != b.personalSpending { return a.personalSpending > b.personalSpending }
            return a.id < b.id
        }
        var spendingDays = Set<Date>()
        for entry in current where entry.date <= now { spendingDays.insert(calendar.startOfDay(for: entry.date)) }
        var income = 0
        for entry in incomes where entry.date >= start && entry.date < end { income += entry.cents }
        for notice in tngNotices where notice.isConfirmedIncome && notice.date >= start && notice.date < end { income += notice.confirmedIncomeCents }
        var findings = 0
        for finding in ChargeWatch.findings(self, now: min(now, end), dismissed: dismissed) where finding.date >= start && finding.date < end { findings += 1 }
        let usual: Int = earlier.isEmpty ? 0 : earlier.reduce(0, +) / earlier.count
        return MonthlyReview(month: start, spent: total(current), previous: total(before),
                             usual: usual,
                             budget: monthlyBudget(monthKey(start)).total, budgetSpent: dailyBudgetSpending(in: start), income: income,
                             categories: Array(categories.prefix(5)), merchants: Array(merchants.prefix(3)), largest: Array(largest.prefix(3)),
                             quietDays: max(0, counted - spendingDays.count), days: counted, entries: current.count, findings: findings, running: running)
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
    static func previousMonth(now: Date = Date(), calendar: Calendar = .app) -> Date {
        let start = calendar.dateInterval(of: .month, for: now)?.start ?? now
        return calendar.date(byAdding: .month, value: -1, to: start) ?? start
    }
}

// MARK: - Screens

/// What the Overview's "Needs attention" card adds to unusual spending: last month's review during the first week,
/// BUDI95 once 80% of the quota is used, and charges worth a look.
struct MoneyWatchItems: Equatable {
    let reviewMonth: Date?
    let fuelPercent: Int?
    let findings: Int
    var isEmpty: Bool { reviewMonth == nil && fuelPercent == nil && findings == 0 }
    init(ledger: Ledger, dismissed: Set<String>, now: Date = Date()) {
        let lastMonth: Date = MonthlyReviewReminder.previousMonth(now: now)
        let lastKey: String = monthKey(lastMonth)
        let firstWeek: Bool = Calendar.app.component(.day, from: now) <= 7
        reviewMonth = firstWeek && ledger.expenses.contains(where: { monthKey($0.date) == lastKey }) ? lastMonth : nil
        let fuel: FuelQuotaMonth = FuelSubsidy.month(ledger, month: now, now: now)
        fuelPercent = fuel.share >= 0.8 ? Int((min(fuel.share, 9.99) * 100).rounded()) : nil
        findings = ChargeWatch.findings(ledger, now: now, dismissed: dismissed, includePriceRises: false).count
    }
}

/// The rows for `MoneyWatchItems`, shown inside the Overview's "Needs attention" card.
struct MoneyWatchRows: View {
    let items: MoneyWatchItems
    var body: some View {
        if let month = items.reviewMonth {
            let name: String = month.appFormatted(.dateTime.month(.wide))
            NavigationLink { MonthlyReviewView(month: month) } label: {
                IslandRowLabel(title: tr("\(name)回顾", LocalizedPhrase("\(name) review"), "Ulasan \(name)"), symbol: "doc.text.magnifyingglass", color: IslandPalette.sky)
            }
        }
        if let percent = items.fuelPercent {
            NavigationLink { FuelSubsidyView() } label: {
                IslandRowLabel(title: tr("BUDI95 配额已用 \(percent)%", LocalizedPhrase("BUDI95 quota \(percent)% used"), "Kuota BUDI95 \(percent)% digunakan"),
                               symbol: "fuelpump.fill", color: IslandPalette.pumpkin)
            }
        }
        if items.findings > 0 {
            let count: Int = items.findings
            NavigationLink { ChargeWatchView() } label: {
                IslandRowLabel(title: tr("有 \(count) 笔扣款值得检查", LocalizedPhrase("\(count) charges worth checking"), "\(count) caj perlu disemak"),
                               symbol: "exclamationmark.shield.fill", color: IslandPalette.coral)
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
                                 mood: .excited)
                    .listRowBackground(Color.clear)
            }
            ForEach(ChargeFinding.Kind.allCases, id: \.self) { kind in
                let items = findings.filter { $0.kind == kind }
                if !items.isEmpty {
                    Section {
                        ForEach(items) { finding in
                            NavigationLink { destination(finding) } label: { ChargeFindingRow(finding: finding) }
                                .rowAction { RowPillButton(title: ChargeFindingRow.fine) { dismiss(finding) } }
                                .swipeActions {
                                    Button(ChargeFindingRow.fine) { dismiss(finding) }.tint(.gray)
                                }
                        }
                    } header: {
                        Text(kind.title).foregroundStyle(IslandTheme.quiet)
                    } footer: {
                        Text(kind.explanation).foregroundStyle(IslandTheme.quiet)
                    }
                }
            }
            // Every possible duplicate, not only the ones flagged above, in the one place for checking charges.
            Section {
                NavigationLink { DuplicateReviewView() } label: {
                    IslandRowLabel(title: tr("可能重复的账目", "Possible duplicates", "Kemungkinan pendua"), symbol: "doc.on.doc.fill", color: IslandPalette.berry)
                }
                .accessibilityIdentifier("chargeWatch.duplicates")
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
    static var fine: String { tr("没问题", "It's fine", "Tiada masalah") }
    var body: some View {
        HStack(spacing: 12) {
            IslandIconTile(symbol: finding.kind.symbol, color: finding.kind == .priceRise ? IslandPalette.pumpkin : IslandPalette.coral, size: 44)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(finding.detail).foregroundStyle(.primary).lineLimit(3)
                HStack(spacing: 8) {
                    Text(finding.date.appFormatted(date: .abbreviated, time: .shortened)).font(.footnote).foregroundStyle(IslandTheme.quiet)
                    Spacer(minLength: 0)
                    RowPill(title: Self.fine).rowActionSpot()
                }
            }
            .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
        }
        .padding(.vertical, 5)
    }
}

struct MonthlyReviewView: View {
    @Environment(\.locale) private var uiLocale
    @EnvironmentObject private var model: LedgerModel
    @AppStorage(ChargeWatch.dismissedKey) private var dismissedText = ""
    @State var month: Date
    @State private var summary: String?
    @State private var writing = false
    @State private var report: MonthlyReportFile?
    @ScaledMetric(relativeTo: .largeTitle) private var totalSize: CGFloat = 40
    var body: some View {
        let _ = uiLocale.identifier
        let review = model.ledger.monthlyReview(month, dismissed: ChargeWatch.parse(dismissedText))
        List {
            Section {
                MonthPicker(month: $month, latest: Date()).pageRow()
                if review.entries > 0 {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(tr("本月消费", "Spent this month", "Belanja bulan ini")).font(.subheadline.weight(.medium)).foregroundStyle(IslandTheme.quiet)
                        HeroAmount(cents: review.spent, size: totalSize)
                            .minimumScaleFactor(0.5).lineLimit(1)
                        let line = comparison(review)
                        if !line.isEmpty { Text(line).font(.footnote).foregroundStyle(IslandTheme.quiet).fixedSize(horizontal: false, vertical: true) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .combine)
                    .pageRow(top: 8, bottom: 12)
                }
            }.listSectionSpacing(8)
            if review.entries == 0 {
                IslandEmptyState(title: tr("这个月没有消费记录", "No spending recorded this month", "Tiada belanja direkod bulan ini"), mood: .sleepy)
                    .listRowBackground(Color.clear)
            } else {
                if summary != nil || writing {
                    Section {
                        if let summary {
                            Text(summary)
                        } else {
                            ReadingRow(label: tr("本机 AI 正在写小结…", "On-device AI is writing a summary…", "AI pada peranti sedang menulis ringkasan…"), size: 56)
                        }
                    } header: {
                        Text(tr("小结", "Summary", "Ringkasan")).foregroundStyle(IslandTheme.quiet)
                    } footer: {
                        Text(tr("由 iPhone 上的 Apple AI 根据下面的数字写成，不会上传。", "Written by Apple's on-device AI from the figures below; nothing is uploaded.", "Ditulis oleh AI Apple pada peranti daripada angka di bawah; tiada yang dimuat naik.")).foregroundStyle(IslandTheme.quiet)
                    }
                }
                Section {
                    if review.budget > 0 {
                        let within: Bool = review.budgetSpent <= review.budget
                        let ink: Color = within ? IslandPalette.mint : IslandPalette.pumpkin
                        VStack(alignment: .leading, spacing: 8) {
                            LabeledContent(tr("预算", "Budget", "Bajet"), value: "\(money(review.budgetSpent)) / \(money(review.budget))")
                            ThinMeter(value: Double(review.budgetSpent) / Double(review.budget), tint: ink, height: 8)
                            Text(budgetResult(review)).font(.footnote.weight(.medium)).foregroundStyle(ink)
                        }
                        .padding(.vertical, 4)
                        .accessibilityElement(children: .combine)
                    }
                    if review.income > 0 {
                        LabeledContent(tr("收入", "Income", "Pendapatan"), value: money(review.income))
                        LabeledContent(tr("收入减消费", "Income minus spending", "Pendapatan tolak belanja"), value: signed(review.income - review.spent))
                    }
                    LabeledContent(tr("没有消费的日子", "Days without spending", "Hari tanpa belanja"), value: "\(review.quietDays) / \(review.days)")
                } header: {
                    if review.budget > 0 || review.income > 0 { Text(tr("预算与收入", "Budget & income", "Bajet & pendapatan")).foregroundStyle(IslandTheme.quiet) }
                }
                Section(tr("分类", "Categories", "Kategori")) {
                    let largest: Int = review.categories.map(\.cents).max() ?? 1
                    ForEach(review.categories) { part in
                        ShareRow(symbol: model.ledger.categorySymbol(part.id), color: model.ledger.categoryTint(part.id), title: part.name,
                                 cents: part.cents, largest: largest, total: review.spent, note: change(part, running: review.running),
                                 noteColor: part.previous > 0 && part.cents > part.previous ? IslandPalette.pumpkin : IslandTheme.quiet) {
                            Text(money(part.cents))
                        }
                    }
                }
                if !review.merchants.isEmpty {
                    Section(tr("花得最多的商家", "Top shops", "Kedai utama")) {
                        ForEach(review.merchants) { part in
                            RecordRow(symbol: model.ledger.categorySymbol(part.category), color: model.ledger.categoryTint(part.category), title: part.name) {
                                Text(money(part.cents))
                            } details: {
                                Text(part.count == 1 ? tr("1 笔付款", "1 payment", "1 bayaran") : String(part.count) + tr(" 笔付款", " payments", " bayaran"))
                                    .font(.footnote).foregroundStyle(IslandTheme.quiet)
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
                Section(tr("最大的几笔", "Largest purchases", "Pembelian terbesar")) {
                    ForEach(review.largest) { entry in
                        NavigationLink { ExpenseDetailView(id: entry.id, embeddedInNavigation: true) } label: {
                            RecordRow(symbol: model.ledger.categorySymbol(entry.category), color: model.ledger.categoryTint(entry.category), title: entry.displayName) {
                                Text(money(entry.personalSpending))
                            } details: {
                                Text(dateLabel(entry.date)).font(.footnote).foregroundStyle(IslandTheme.quiet)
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
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { share(review) } label: {
                    Label(tr("分享 PDF 月报", "Share PDF report", "Kongsi laporan PDF"), systemImage: "square.and.arrow.up")
                }
                .disabled(review.entries == 0)
                .accessibilityIdentifier("review.sharePDF")
            }
        }
        .sheet(item: $report) { file in ActivityShareSheet(items: [file.url]) }
        .task(id: review.facts) { await write(review) }
    }
    private func share(_ review: MonthlyReview) {
        let extras: MonthlyReportExtras = model.ledger.monthlyReportExtras(review.month)
        guard let url = MonthlyReportPDF.make(review: review, extras: extras, ledger: model.ledger, summary: summary, locale: uiLocale) else {
            Feedback.play(.refused)
            return
        }
        report = MonthlyReportFile(url: url)
    }
    private func comparison(_ review: MonthlyReview) -> String {
        var parts: [String] = []
        if review.previous > 0 {
            parts.append(MonthComparison.words(spent: review.spent, previous: review.previous, running: review.running))
        }
        if review.usual > 0 {
            parts.append((review.running ? tr("平常一个月约 ", "A usual month is about ", "Sebulan biasanya kira-kira ") : tr("平常约 ", "Usually about ", "Biasanya kira-kira ")) + money(review.usual))
        }
        return parts.joined(separator: "\n")
    }
    private func change(_ part: MonthlyReview.Part, running: Bool) -> String {
        if part.previous == 0 { return running ? "" : tr("上月没有", "None the month before", "Tiada bulan sebelumnya") }
        return signed(part.growth)
    }
    private func signed(_ cents: Int) -> String {
        let sign: String = cents >= 0 ? "+" : "−"
        return sign + money(abs(cents))
    }
    private func budgetResult(_ review: MonthlyReview) -> String {
        if review.budgetSpent <= review.budget {
            // While the month goes on it is money still to spend, not money saved.
            if review.running { return tr("还剩 ", "Left: ", "Baki: ") + money(review.budget - review.budgetSpent) }
            return tr("比预算少花 ", "Under budget by ", "Bawah bajet sebanyak ") + money(review.budget - review.budgetSpent)
        }
        return tr("超出预算 ", "Over budget by ", "Melebihi bajet sebanyak ") + money(review.budgetSpent - review.budget)
    }
    private func write(_ review: MonthlyReview) async {
        summary = nil
        writing = false
        guard review.entries > 0 else { return }
        let facts = review.facts
        let key = "monthlyReview.summary.v1." + monthKey(review.month) + "." + AppLanguage.code
        if let saved = UserDefaults.standard.dictionary(forKey: key) as? [String: String], saved["facts"] == facts, let text = saved["text"] {
            summary = text
            return
        }
        guard YueJiAI.appleModelReady else { return }
        writing = true
        let written: String? = try? await YueJiAI.monthSummary(facts: facts)
        // Another month is being written about now; its progress is not this one's to end.
        guard !Task.isCancelled else { return }
        writing = false
        guard let text = written else { return }
        summary = text
        UserDefaults.standard.set(["facts": facts, "text": text], forKey: key)
    }
}

/// A month's spending beside the month before. Once it has doubled, a percentage says little ("1275% more"), so the
/// amount is named instead.
enum MonthComparison {
    /// `running`: the month isn't over, and `previous` is only its same days.
    static func words(spent: Int, previous: Int, running: Bool = false) -> String {
        if running {
            let apart: String = money(abs(spent - previous))
            if spent == previous { return tr("和上月同期一样", "The same as by this day last month", "Sama seperti pada hari ini bulan lepas") }
            if spent > previous { return tr("比上月同期多 \(apart)", LocalizedPhrase("\(apart) more than by this day last month"), "\(apart) lebih daripada hari ini bulan lepas") }
            return tr("比上月同期少 \(apart)", LocalizedPhrase("\(apart) less than by this day last month"), "\(apart) kurang daripada hari ini bulan lepas")
        }
        let change: Int = Int((Double(spent - previous) / Double(max(1, previous)) * 100).rounded())
        if change > 100 {
            let more: String = money(spent - previous)
            return tr("比上月多 \(more)", LocalizedPhrase("\(more) more than the month before"), "\(more) lebih daripada bulan sebelumnya")
        }
        if change >= 0 { return tr("比上月多 \(change)%", LocalizedPhrase("\(change)% more than the month before"), "\(change)% lebih daripada bulan sebelumnya") }
        let less: Int = -change
        return tr("比上月少 \(less)%", LocalizedPhrase("\(less)% less than the month before"), "\(less)% kurang daripada bulan sebelumnya")
    }
}
