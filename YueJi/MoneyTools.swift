import Foundation
import UserNotifications

// MARK: - Car costs

enum CarCostKind: String, CaseIterable, Identifiable {
    case fuel, parking, toll, upkeep, insurance, loan
    var id: String { rawValue }
}

struct CarCost: Identifiable, Equatable {
    let expense: Expense
    let kind: CarCostKind
    let cents: Int
    var id: String { expense.id }
}

struct CarCostMonth: Identifiable, Equatable {
    let month: Date
    let totals: [CarCostKind: Int]
    var id: Date { month }
    var total: Int {
        var sum = 0
        for value in totals.values { sum += value }
        return sum
    }
}

/// What running a car costs, found in the ledger by shop and description words. Nothing is changed; an entry the
/// person files under another category or renames simply moves.
enum CarCosts {
    static let roadTaxKey = "carCosts.roadTaxDue.v1"
    static let insuranceKey = "carCosts.insuranceDue.v1"
    static let reminderPrefix = "yueji.car."
    /// Checked in this order, so "MyEG road tax" is insurance and road tax, and "Setel parking" is parking.
    static let words: [(kind: CarCostKind, list: [String])] = [
        (.insurance, ["road tax", "cukai jalan", "jpj", "myeg", "insurans kereta", "insurans motor", "motor insurance", "car insurance", "takaful motor", "车险", "路税"]),
        (.loan, ["car loan", "hire purchase", "pinjaman kereta", "sewa beli", "车贷"]),
        (.upkeep, ["car service", "servis kereta", "bengkel", "tyre", "tyres", "tayar", "car battery", "bateri kereta", "car wash", "carwash", "cuci kereta",
                   "alignment", "detailing", "保养", "洗车", "轮胎", "修车"]),
        (.toll, ["toll", "tol", "rfid", "smarttag", "smart tag", "plus malaysia", "plus expressways", "lebuhraya", "highway", "过路费"]),
        (.parking, ["parking", "parkir", "letak kereta", "car park", "carpark", "停车"]),
        (.fuel, ["petronas", "shell", "petron", "caltex", "bhp", "setel", "petrol", "fuel", "ron95", "ron97", "diesel", "chargev", "gentari", "jomcharge",
                 "ev charging", "汽油", "油站"]),
    ]
    /// Public transport and rides are travel, not running a car.
    static let notCar = ["grab", "rapidkl", "ktm", "lrt", "mrt", "bus", "bas", "taxi", "teksi", "airasia", "flight", "train", "ets", "mycar", "indrive"]
    /// Station shop purchases are not fuel.
    static let shopWords = ["mesra", "select", "deli", "cafe", "kedai", "shop"]

    static func kind(_ entry: Expense) -> CarCostKind? {
        guard !entry.isLoan, entry.personalSpending > 0 else { return nil }
        guard guessCategory(entry.merchant, description: entry.entryDescription ?? "") != "餐饮" else { return nil }
        let raw = [entry.merchant, entry.entryDescription ?? "", entry.note ?? ""].joined(separator: " ")
        let text = " " + TaxRelief.words(raw).joined(separator: " ") + " "
        if notCar.contains(where: { TaxRelief.mentions($0, in: text) }) { return nil }
        for group in words where group.list.contains(where: { TaxRelief.mentions($0, in: text) }) {
            if group.kind == .fuel && shopWords.contains(where: { TaxRelief.mentions($0, in: text) }) { return nil }
            return group.kind
        }
        return nil
    }
    static func costs(_ ledger: Ledger, from start: Date, to end: Date) -> [CarCost] {
        var result: [CarCost] = []
        for entry in ledger.expenses where entry.date >= start && entry.date < end {
            guard let found = Self.kind(entry) else { continue }
            result.append(CarCost(expense: entry, kind: found, cents: entry.personalSpending))
        }
        return result.sorted { (a: CarCost, b: CarCost) -> Bool in a.expense.date > b.expense.date }
    }
    /// The last `count` months, oldest first, this month included.
    static func months(_ ledger: Ledger, count: Int = 6, now: Date = Date(), calendar: Calendar = .app) -> [CarCostMonth] {
        let thisMonth: Date = calendar.dateInterval(of: .month, for: now)?.start ?? now
        var result: [CarCostMonth] = []
        for offset in stride(from: count - 1, through: 0, by: -1) {
            guard let start = calendar.date(byAdding: .month, value: -offset, to: thisMonth),
                  let end = calendar.date(byAdding: .month, value: 1, to: start) else { continue }
            var totals: [CarCostKind: Int] = [:]
            for cost in costs(ledger, from: start, to: end) { totals[cost.kind, default: 0] += cost.cents }
            result.append(CarCostMonth(month: start, totals: totals))
        }
        return result
    }

    static func due(_ key: String) -> Date? { UserDefaults.standard.object(forKey: key) as? Date }
    static func setDue(_ date: Date?, key: String) {
        if let date { UserDefaults.standard.set(date, forKey: key) } else { UserDefaults.standard.removeObject(forKey: key) }
    }
    /// Reminders 30 and 7 days before road tax and insurance are due, at 9:00.
    static func syncReminders(now: Date = Date(), calendar: Calendar = .app) async {
        let center = UNUserNotificationCenter.current()
        let pending: [String] = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(reminderPrefix) }
        center.removePendingNotificationRequests(withIdentifiers: pending)
        let items: [(id: String, name: String, date: Date?)] = [
            ("roadtax", tr("路税", "Road tax", "Cukai jalan"), due(roadTaxKey)),
            ("insurance", tr("汽车保险", "Car insurance", "Insurans kereta"), due(insuranceKey)),
        ]
        for item in items {
            guard let date = item.date else { continue }
            let shown: String = date.appFormatted(date: .abbreviated, time: .omitted)
            for lead in [30, 7] {
                guard let day = calendar.date(byAdding: .day, value: -lead, to: calendar.startOfDay(for: date)),
                      let fire = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: day), fire > now else { continue }
                let content = UNMutableNotificationContent()
                content.title = tr("月记 · 汽车提醒", "YueJi · Car reminder", "YueJi · Peringatan kereta")
                let name = item.name
                content.body = tr("\(name)将在 \(shown) 到期。", LocalizedPhrase("\(name) is due on \(shown)."), "\(name) tamat pada \(shown).")
                content.sound = .default
                let parts = calendar.triggerComponents(for: fire)
                try? await center.add(UNNotificationRequest(identifier: reminderPrefix + item.id + "." + String(lead), content: content,
                                                            trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)))
            }
        }
    }
}

// MARK: - Celebrations

/// Moments worth a small celebration, each marked only once: a no-spend streak milestone, a week with every
/// challenge met, and a savings goal reached.
enum Celebrations {
    static let streakKey = "celebrated.noSpendStreak.v1"
    static let weekKey = "celebrated.challengeWeek.v1"
    static let goalsKey = "celebrated.savingsGoals.v1"
    static let streakMilestones: [Int] = [3, 7, 14, 21, 30, 50, 100, 200, 365]

    /// The largest milestone a streak has reached, or 0.
    static func milestone(_ streak: Int) -> Int {
        var best = 0
        for value in streakMilestones where streak >= value { best = value }
        return best
    }
    /// Whether every challenge that is switched on was met; false when none is on.
    static func won(_ week: ChallengeWeek, settings: ChallengeSettings) -> Bool {
        var any = false
        if settings.noDelivery {
            any = true
            if week.deliveries > 0 { return false }
        }
        if let limit = settings.coffeeLimit {
            any = true
            if week.coffees > limit { return false }
        }
        if settings.capCategory != nil {
            any = true
            if week.capped > settings.capCents { return false }
        }
        return any
    }
    /// What to celebrate on the Challenges screen: a new streak milestone, or last week's challenges all met.
    /// Remembers what it returns so each is celebrated once. A broken streak lowers the mark, so the next
    /// milestone counts again.
    static func challengeMessage(_ ledger: Ledger, settings: ChallengeSettings, now: Date = Date(), defaults: UserDefaults = .standard) -> String? {
        let streak: Int = SpendingChallenges.streak(ledger, now: now).current
        let reached: Int = milestone(streak)
        let last: Int = defaults.integer(forKey: streakKey)
        defaults.set(reached, forKey: streakKey)
        if reached > last {
            return tr("连续 \(reached) 天没有日常消费！", LocalizedPhrase("\(reached)-day no-spend streak!"), "Rentetan \(reached) hari tanpa belanja!")
        }
        let lastWeek: ChallengeWeek = SpendingChallenges.week(ledger, settings: settings, offset: 1, now: now)
        let stamp: Double = lastWeek.start.timeIntervalSince1970
        // The first look only remembers the week, so switching challenges on doesn't celebrate a week before them.
        guard defaults.object(forKey: weekKey) != nil else {
            defaults.set(stamp, forKey: weekKey)
            return nil
        }
        guard won(lastWeek, settings: settings), defaults.double(forKey: weekKey) != stamp else { return nil }
        defaults.set(stamp, forKey: weekKey)
        return tr("上周的挑战全部完成！", "Last week's challenges all done!", "Semua cabaran minggu lepas selesai!")
    }
    /// Names of savings goals reached since the last look. The first look only remembers what is already reached.
    static func newlyReachedGoals(_ ledger: Ledger, defaults: UserDefaults = .standard) -> [String] {
        let known: [String]? = defaults.stringArray(forKey: goalsKey)
        var reached: [String] = []
        var names: [String] = []
        for goal in ledger.savingsGoals where goal.balance >= goal.target {
            reached.append(goal.id)
            if let known, !known.contains(goal.id) { names.append(goal.name) }
        }
        defaults.set(reached, forKey: goalsKey)
        return names
    }
}

// MARK: - Spending challenges

/// The person's challenges, kept on this iPhone.
struct ChallengeSettings: Codable, Equatable {
    /// No-spend days to reach this month.
    var noSpendGoal = 8
    var noDelivery = true
    /// Coffee shop visits allowed a week; nil when off.
    var coffeeLimit: Int? = 3
    /// A weekly cap on one category; nil when off.
    var capCategory: String? = nil
    var capCents = 5_000
}

struct ChallengeWeek: Equatable {
    let start: Date
    let deliveries: Int
    let coffees: Int
    let capped: Int
}

enum SpendingChallenges {
    static let settingsKey = "challenges.settings.v1"
    static let deliveryWords = ["grabfood", "grab food", "foodpanda", "shopeefood", "shopee food", "food delivery", "deliveroo", "airasia food"]
    static let coffeeWords = ["zus", "starbucks", "tealive", "coffee bean", "gigi coffee", "luckin", "chagee", "mixue", "kenangan", "coffee", "kopi", "咖啡"]

    static var settings: ChallengeSettings {
        guard let data = UserDefaults.standard.data(forKey: settingsKey), let value = try? JSONDecoder().decode(ChallengeSettings.self, from: data) else { return ChallengeSettings() }
        return value
    }
    static func save(_ value: ChallengeSettings) {
        if let data = try? JSONEncoder().encode(value) { UserDefaults.standard.set(data, forKey: settingsKey) }
    }
    /// Weeks start on Monday.
    static func weekCalendar(_ base: Calendar = .app) -> Calendar {
        var calendar = base
        calendar.firstWeekday = 2
        return calendar
    }
    /// Everyday spending: not bills, scheduled payments, subscription renewals or loans. A day with only those is still
    /// a no-spend day.
    static func isDiscretionary(_ entry: Expense) -> Bool {
        !entry.isLoan && entry.personalSpending > 0 && entry.recurringKey == nil && entry.renewalOf == nil && entry.category != "账单"
    }
    static func matches(_ entry: Expense, _ list: [String]) -> Bool {
        let raw = [entry.merchant, entry.entryDescription ?? ""].joined(separator: " ")
        let text = " " + TaxRelief.words(raw).joined(separator: " ") + " "
        return list.contains { TaxRelief.mentions($0, in: text) }
    }
    static func spendingDays(_ ledger: Ledger, calendar: Calendar) -> Set<Date> {
        var days = Set<Date>()
        for entry in ledger.expenses where isDiscretionary(entry) { days.insert(calendar.startOfDay(for: entry.date)) }
        return days
    }
    /// No-spend days in the month of `now`, up to today.
    static func noSpendDays(_ ledger: Ledger, now: Date = Date(), calendar: Calendar = .app) -> [Date] {
        let spent = spendingDays(ledger, calendar: calendar)
        guard let start = calendar.dateInterval(of: .month, for: now)?.start else { return [] }
        let today = calendar.startOfDay(for: now)
        var result: [Date] = []
        var day = start
        while day <= today {
            if !spent.contains(day) { result.append(day) }
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }
        return result
    }
    /// The last `count` days, oldest first and today last: true where nothing everyday was spent. Days before the first
    /// entry don't count as kept.
    static func recentDays(_ ledger: Ledger, count: Int = 7, now: Date = Date(), calendar: Calendar = .app) -> [Bool] {
        let spent: Set<Date> = spendingDays(ledger, calendar: calendar)
        let today: Date = calendar.startOfDay(for: now)
        var first: Date = today
        for entry in ledger.expenses where entry.date < first { first = calendar.startOfDay(for: entry.date) }
        return (0..<count).reversed().map { back in
            guard let day = calendar.date(byAdding: .day, value: -back, to: today), day >= first else { return false }
            return !spent.contains(day)
        }
    }
    /// Days in a row without everyday spending, ending today, and the longest run since the first entry (at most a year).
    static func streak(_ ledger: Ledger, now: Date = Date(), calendar: Calendar = .app) -> (current: Int, best: Int) {
        let spent = spendingDays(ledger, calendar: calendar)
        let today = calendar.startOfDay(for: now)
        var firstDay = today
        for entry in ledger.expenses where entry.date < firstDay { firstDay = calendar.startOfDay(for: entry.date) }
        if let yearAgo = calendar.date(byAdding: .day, value: -365, to: today), firstDay < yearAgo { firstDay = yearAgo }
        var current = 0
        var day = today
        while day >= firstDay && !spent.contains(day) {
            current += 1
            guard let previous = calendar.date(byAdding: .day, value: -1, to: day) else { break }
            day = previous
        }
        var best = 0
        var run = 0
        day = firstDay
        while day <= today {
            if spent.contains(day) { run = 0 } else { run += 1; best = max(best, run) }
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }
        return (current, best)
    }
    /// The week (Monday to Sunday) that `offset` weeks before the one with `now`.
    static func week(_ ledger: Ledger, settings: ChallengeSettings, offset: Int = 0, now: Date = Date(), calendar base: Calendar = .app) -> ChallengeWeek {
        let calendar = weekCalendar(base)
        let thisWeek: Date = calendar.dateInterval(of: .weekOfYear, for: now)?.start ?? calendar.startOfDay(for: now)
        let start: Date = calendar.date(byAdding: .weekOfYear, value: -offset, to: thisWeek) ?? thisWeek
        let end: Date = calendar.date(byAdding: .day, value: 7, to: start) ?? start
        var deliveries = 0
        var coffees = 0
        var capped = 0
        for entry in ledger.expenses where entry.date >= start && entry.date < end && isDiscretionary(entry) {
            if matches(entry, deliveryWords) { deliveries += 1 }
            if matches(entry, coffeeWords) { coffees += 1 }
            if let category = settings.capCategory { capped += entry.categoryDistribution(total: entry.personalSpending)[category] ?? 0 }
        }
        return ChallengeWeek(start: start, deliveries: deliveries, coffees: coffees, capped: capped)
    }
    /// Of the `weeks` before this one, eight at most and none before the first entry: those with no delivery, within the
    /// coffee limit and within the cap.
    static func record(_ ledger: Ledger, settings: ChallengeSettings, now: Date = Date(), calendar: Calendar = .app) -> (delivery: Int, coffee: Int, cap: Int, weeks: Int) {
        var delivery = 0
        var coffee = 0
        var cap = 0
        var weeks = 0
        guard let first: Date = ledger.expenses.map(\.date).min() else { return (0, 0, 0, 0) }
        for offset in 1...8 {
            let past: ChallengeWeek = Self.week(ledger, settings: settings, offset: offset, now: now, calendar: calendar)
            guard let end = calendar.date(byAdding: .day, value: 7, to: past.start), end > first else { break }
            weeks += 1
            if past.deliveries == 0 { delivery += 1 }
            if let limit = settings.coffeeLimit, past.coffees <= limit { coffee += 1 }
            if settings.capCategory != nil, past.capped <= settings.capCents { cap += 1 }
        }
        return (delivery, coffee, cap, weeks)
    }
}

// MARK: - Debt payoff

struct DebtAccount: Identifiable, Equatable {
    let id: String
    let name: String
    let balance: Int
    /// Yearly interest in percent.
    let ratePercent: Double
    /// The monthly payment made on it.
    let minimum: Int
}

enum DebtStrategy: String, CaseIterable, Identifiable {
    /// Highest interest first: the least interest paid.
    case avalanche
    /// Smallest balance first: debts disappear sooner.
    case snowball
    var id: String { rawValue }
}

struct DebtPlan: Equatable {
    /// Months until everything is paid; nil when payments never catch up with interest.
    let months: Int?
    let interest: Int
    /// Debt id → the month it is paid off, from 1.
    let payoffMonth: [String: Int]
    /// Debt ids in the order they are paid off.
    let order: [String]
    /// Total owed now and at the end of each month.
    let balances: [Int]
}

enum DebtPlanner {
    /// Fifty years.
    static let maxMonths = 600
    static let extraKey = "debtPlanner.extra.v1"
    static let strategyKey = "debtPlanner.strategy.v1"

    static func debts(_ ledger: Ledger) -> [DebtAccount] {
        var result: [DebtAccount] = []
        for item in ledger.netWorthItems where item.group.isLiability && item.cents > 0 {
            result.append(DebtAccount(id: item.id, name: item.name, balance: item.cents, ratePercent: item.ratePercent ?? 0, minimum: item.monthlyCents ?? 0))
        }
        return result
    }

    /// Each month: interest is added, every debt gets its own payment, and the extra plus the payments of debts already
    /// paid go to the next debt in the chosen order.
    static func plan(_ debts: [DebtAccount], extra: Int, strategy: DebtStrategy) -> DebtPlan {
        var balance: [String: Int] = [:]
        var start = 0
        for debt in debts { balance[debt.id] = debt.balance; start += debt.balance }
        var interest = 0
        var payoff: [String: Int] = [:]
        var order: [String] = []
        var totals: [Int] = [start]
        var monthlyPool = max(0, extra)
        for debt in debts { monthlyPool += max(0, debt.minimum) }
        var month = 0
        while month < maxMonths && (totals.last ?? 0) > 0 {
            month += 1
            for debt in debts {
                let current = balance[debt.id] ?? 0
                guard current > 0 else { continue }
                let charge = Int((Double(current) * debt.ratePercent / 1200).rounded())
                balance[debt.id] = current + charge
                interest += charge
            }
            var pool = monthlyPool
            for debt in debts {
                let current = balance[debt.id] ?? 0
                guard current > 0, pool > 0 else { continue }
                let pay = min(max(0, debt.minimum), current, pool)
                balance[debt.id] = current - pay
                pool -= pay
            }
            for debt in ordered(debts, balances: balance, strategy: strategy) {
                guard pool > 0 else { break }
                let current = balance[debt.id] ?? 0
                guard current > 0 else { continue }
                let pay = min(current, pool)
                balance[debt.id] = current - pay
                pool -= pay
            }
            for debt in debts where payoff[debt.id] == nil && (balance[debt.id] ?? 0) <= 0 {
                payoff[debt.id] = month
                order.append(debt.id)
            }
            var owed = 0
            for value in balance.values { owed += max(0, value) }
            totals.append(owed)
            // Payments that don't outpace interest never finish.
            if totals.count > 13 && owed >= totals[totals.count - 13] {
                return DebtPlan(months: nil, interest: interest, payoffMonth: payoff, order: order, balances: totals)
            }
        }
        let done: Bool = (totals.last ?? 0) <= 0
        return DebtPlan(months: done ? month : nil, interest: interest, payoffMonth: payoff, order: order, balances: totals)
    }

    static func ordered(_ debts: [DebtAccount], balances: [String: Int], strategy: DebtStrategy) -> [DebtAccount] {
        debts.sorted { (a: DebtAccount, b: DebtAccount) -> Bool in
            let left: Int = balances[a.id] ?? 0
            let right: Int = balances[b.id] ?? 0
            if strategy == .avalanche && a.ratePercent != b.ratePercent { return a.ratePercent > b.ratePercent }
            if left != right { return left < right }
            return a.ratePercent > b.ratePercent
        }
    }
}

// MARK: - Settings carried in backups

/// Where the tax estimate keeps each year's inputs on this iPhone: one set per ledger folder (account) and year.
enum TaxEstimateKeys {
    static let prefix = "taxEstimate.v2."
    static func key(year: Int, folder: String) -> String { prefix + folder + "." + String(year) }
}

/// Settings the money tools keep on this iPhone rather than in the ledger. They travel inside backup files, so
/// restoring a backup after a reinstall brings them back. The live ledger never keeps them.
struct DeviceSettings: Codable, Equatable {
    /// Year → the tax estimate's inputs.
    var taxEstimates: [String: TaxEstimateInputs]? = nil
    var challenges: ChallengeSettings? = nil
    var roadTaxDue: Date? = nil
    var insuranceDue: Date? = nil
    var fuelQuota: Double? = nil
    var debtExtraCents: Int? = nil
    var debtStrategy: String? = nil
    var filingReminders: Bool? = nil
    /// Payment details and DuitNow QR shown to friends.
    var payTo: String? = nil
    var payQR: Data? = nil
    /// Body checks: kept beside the ledger and out of cloud sync.
    var bodyHealth: HealthData? = nil
    var isValid: Bool {
        let estimates: [String: TaxEstimateInputs] = taxEstimates ?? [:]
        guard estimates.count <= 200, estimates.keys.allSatisfy({ Int($0).map { (2000...2100).contains($0) } ?? false }) else { return false }
        if let fuelQuota, !(fuelQuota.isFinite && fuelQuota > 0 && fuelQuota <= 10_000) { return false }
        if let debtExtraCents, !(0...100_000_000_000).contains(debtExtraCents) { return false }
        guard bodyHealth?.isValid ?? true else { return false }
        return (debtStrategy?.count ?? 0) <= 40 && (payTo?.count ?? 0) <= 300 && (payQR?.count ?? 0) <= 3_000_000
    }
}

enum DeviceSettingsStore {
    static func capture(folder: String, defaults: UserDefaults = .standard) -> DeviceSettings? {
        var settings = DeviceSettings()
        let prefix: String = TaxEstimateKeys.prefix + folder + "."
        var estimates: [String: TaxEstimateInputs] = [:]
        for (key, value) in defaults.dictionaryRepresentation() where key.hasPrefix(prefix) {
            guard let data = value as? Data, let inputs = try? JSONDecoder().decode(TaxEstimateInputs.self, from: data) else { continue }
            estimates[String(key.dropFirst(prefix.count))] = inputs
        }
        if !estimates.isEmpty { settings.taxEstimates = estimates }
        if let data = defaults.data(forKey: SpendingChallenges.settingsKey), let value = try? JSONDecoder().decode(ChallengeSettings.self, from: data) {
            settings.challenges = value
        }
        settings.roadTaxDue = defaults.object(forKey: CarCosts.roadTaxKey) as? Date
        settings.insuranceDue = defaults.object(forKey: CarCosts.insuranceKey) as? Date
        let quota: Double = defaults.double(forKey: FuelSubsidy.quotaKey)
        if quota > 0 { settings.fuelQuota = quota }
        let extra: Int = defaults.integer(forKey: DebtPlanner.extraKey)
        if extra > 0 { settings.debtExtraCents = extra }
        settings.debtStrategy = defaults.string(forKey: DebtPlanner.strategyKey)
        if defaults.object(forKey: TaxFilingReminders.enabledKey) != nil { settings.filingReminders = defaults.bool(forKey: TaxFilingReminders.enabledKey) }
        if let payTo = defaults.string(forKey: PaymentDetails.payToKey), !payTo.isEmpty { settings.payTo = String(payTo.prefix(300)) }
        if let qr = PaymentDetails.qrData(), qr.count <= 3_000_000 { settings.payQR = qr }
        if let health = try? BodyHealthStore.read(folder), health.isValid { settings.bodyHealth = health }
        // A backup must never fail over a setting, so anything out of range is left out.
        guard settings.isValid, settings != DeviceSettings() else { return nil }
        return settings
    }
    /// Puts restored settings back. Anything the backup doesn't mention is left as it is.
    static func apply(_ settings: DeviceSettings, folder: String, defaults: UserDefaults = .standard) {
        guard settings.isValid else { return }
        for (year, inputs) in settings.taxEstimates ?? [:] {
            guard let value = Int(year), let data = try? JSONEncoder().encode(inputs) else { continue }
            defaults.set(data, forKey: TaxEstimateKeys.key(year: value, folder: folder))
        }
        if let challenges = settings.challenges, let data = try? JSONEncoder().encode(challenges) { defaults.set(data, forKey: SpendingChallenges.settingsKey) }
        if let date = settings.roadTaxDue { defaults.set(date, forKey: CarCosts.roadTaxKey) }
        if let date = settings.insuranceDue { defaults.set(date, forKey: CarCosts.insuranceKey) }
        if let quota = settings.fuelQuota { defaults.set(quota, forKey: FuelSubsidy.quotaKey) }
        if let extra = settings.debtExtraCents { defaults.set(extra, forKey: DebtPlanner.extraKey) }
        if let strategy = settings.debtStrategy, DebtStrategy(rawValue: strategy) != nil { defaults.set(strategy, forKey: DebtPlanner.strategyKey) }
        if let on = settings.filingReminders { defaults.set(on, forKey: TaxFilingReminders.enabledKey) }
        if let payTo = settings.payTo { defaults.set(payTo, forKey: PaymentDetails.payToKey) }
        if let qr = settings.payQR, PaymentDetails.qrData() == nil { PaymentDetails.saveQR(qr) }
        if let health = settings.bodyHealth {
            // A file that can't be read is left alone.
            do {
                var kept: HealthData = try BodyHealthStore.read(folder) ?? HealthData()
                kept.merge(health)
                try BodyHealthStore.write(kept, folder)
            } catch {}
            Task { @MainActor in BodyHealthStore.shared.load() }
            Task { await HealthReminders.sync() }
        }
    }
}

// MARK: - Friends: settling up and activity

/// The person's own payment details for friends: a line of text (DuitNow ID, bank account) and their DuitNow QR image,
/// saved from their bank app. Kept on this iPhone and carried in backups.
enum PaymentDetails {
    static let payToKey = "friends.payTo.v1"
    static var qrURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("People", isDirectory: true).appendingPathComponent("pay-qr.jpg")
    }
    static var payTo: String { UserDefaults.standard.string(forKey: payToKey) ?? "" }
    static func qrData() -> Data? { try? Data(contentsOf: qrURL) }
    static func saveQR(_ data: Data?) {
        guard let data else { try? FileManager.default.removeItem(at: qrURL); return }
        try? FileManager.default.createDirectory(at: qrURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: qrURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}

/// Something that happened with friends, newest first on the Friends tab.
struct FriendActivity: Identifiable, Equatable {
    enum Kind: String { case split, repaid, friendPaid }
    let id: String
    let kind: Kind
    let date: Date
    let title: String
    let detail: String
    let cents: Int
    let expenseID: String
}

/// How the person and one friend share money.
struct FriendInsight: Equatable {
    /// This year's amounts on both sides: the friend's shares of what the person paid, and what the friend paid for them.
    let sharedThisYear: Int
    /// Payments this year the person made for both of them.
    let youPaid: Int
    /// Payments this year the friend made for the person.
    let theyPaid: Int
    /// Average days from a shared payment to the friend paying back; nil before any repayment.
    let repayDays: Int?
}

enum FriendTools {
    /// A balance older than this is shown as overdue.
    static let overdueAfterDays = 14
    static let dismissedSplitsKey = "friends.dismissedSplitSuggestions.v1"
    /// Categories that are often shared: meals, outings and shopping.
    static let sharedCategories: Set<String> = ["餐饮", "娱乐", "购物"]

    /// Friend key → the date of the oldest amount they still owe.
    static func oldestOwed(_ ledger: Ledger) -> [String: Date] {
        var result: [String: Date] = [:]
        for item in ledger.friendDebtItems where item.balance > 0 {
            let key: String = friendKey(item.friend)
            if let current = result[key], current <= item.expense.date { continue }
            result[key] = item.expense.date
        }
        return result
    }
    /// The account a settlement with a friend most likely goes through: the only one there is, or the one the latest
    /// settlement with them used. Only a suggestion on the review page; nil when there is nothing to go by.
    static func settlementAccount(_ ledger: Ledger, friend key: String) -> String? {
        if ledger.bankAccounts.count == 1 { return ledger.bankAccounts[0].id }
        let known: Set<String> = Set(ledger.bankAccounts.map(\.id))
        let past: [FriendSettlement] = ledger.settlements
            .filter { $0.active && $0.transfer != 0 && friendKey($0.friend) == friendKey(key) }
            .sorted { $0.date > $1.date }
        for record in past {
            if let id = ledger.tngNotices.first(where: { $0.settlementID == record.id })?.bankAccountID, known.contains(id) { return id }
        }
        return nil
    }
    /// Whole days since a date, at least 0.
    static func daysSince(_ date: Date, now: Date = Date(), calendar: Calendar = .app) -> Int {
        max(0, calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 0)
    }
    /// A friendly message listing what a friend owes, to send through WhatsApp or any other app.
    static func reminder(_ ledger: Ledger, friend key: String, name: String, payTo: String) -> String {
        var items: [FriendDebtItem] = []
        var owe = 0
        for item in ledger.friendDebtItems where friendKey(item.friend) == key {
            if item.balance > 0 { items.append(item) } else if item.balance < 0 { owe -= item.balance }
        }
        var total = 0
        for item in items { total += item.balance }
        var lines: [String] = [tr("Hi \(name)，提醒一下这些分账：", LocalizedPhrase("Hi \(name), a quick reminder about these:"), "Hai \(name), peringatan ringkas tentang:")]
        for item in items.suffix(10) {
            let day: String = item.expense.date.appFormatted(date: .abbreviated, time: .omitted)
            lines.append("• \(day) \(item.expense.displayName) \(money(item.balance))")
        }
        if items.count > 10 { lines.append("…") }
        lines.append(tr("合计 \(money(total))。", LocalizedPhrase("Total \(money(total))."), "Jumlah \(money(total))."))
        if owe > 0 && owe < total {
            let net: Int = total - owe
            lines.append(tr("扣除我欠你的 \(money(owe))，就是 \(money(net))。", LocalizedPhrase("Less the \(money(owe)) I owe you, that's \(money(net))."), "Tolak \(money(owe)) yang saya hutang, jadi \(money(net))."))
        }
        let details: String = payTo.trimmingCharacters(in: .whitespacesAndNewlines)
        if !details.isEmpty { lines.append(tr("可以转到：\(details)", LocalizedPhrase("You can transfer to: \(details)"), "Boleh pindahkan ke: \(details)")) }
        lines.append(tr("谢谢！", "Thanks!", "Terima kasih!"))
        return lines.joined(separator: "\n")
    }
    /// Whether the message after saving a payment offers to split it: what the list below would suggest.
    static func worthSplitting(_ entry: Expense, in ledger: Ledger) -> Bool {
        guard entry.shares.isEmpty, entry.paidByFriend == nil, !entry.isLoan, entry.reimbursement == nil,
              entry.cents >= 3_000, sharedCategories.contains(entry.category) else { return false }
        return ledger.expenses.contains { !$0.shares.isEmpty && $0.paidByFriend == nil }
    }
    /// Recent meals, outings and shopping from RM30 that nobody shares yet, for people who split with friends. Shops
    /// split before come first.
    static func splitSuggestions(_ ledger: Ledger, now: Date = Date(), dismissed: Set<String>, limit: Int = 3) -> [Expense] {
        var splitShops = Set<String>()
        for entry in ledger.expenses where !entry.shares.isEmpty && entry.paidByFriend == nil { splitShops.insert(friendKey(entry.merchant)) }
        guard !splitShops.isEmpty else { return [] }
        let since: Date = now.addingTimeInterval(-14 * 86_400)
        var result: [Expense] = []
        for entry in ledger.expenses where entry.date >= since && entry.date <= now && entry.shares.isEmpty && entry.paidByFriend == nil
            && !entry.isLoan && entry.reimbursement == nil && entry.cents >= 3_000 && sharedCategories.contains(entry.category)
            && !dismissed.contains(entry.id) {
            result.append(entry)
        }
        let sorted: [Expense] = result.sorted { (a: Expense, b: Expense) -> Bool in
            let left: Bool = splitShops.contains(friendKey(a.merchant))
            let right: Bool = splitShops.contains(friendKey(b.merchant))
            if left != right { return left }
            return a.date > b.date
        }
        return Array(sorted.prefix(limit))
    }
    /// Splits, repayments and payments friends made, newest first.
    static func activity(_ ledger: Ledger, limit: Int = 6) -> [FriendActivity] {
        var events: [FriendActivity] = []
        for entry in ledger.expenses {
            if let payer = entry.paidByFriend {
                events.append(FriendActivity(id: "paid|" + entry.id, kind: .friendPaid, date: entry.date, title: entry.displayName,
                                             detail: tr("\(payer) 帮你付了", LocalizedPhrase("\(payer) paid for you"), "\(payer) bayar untuk anda"),
                                             cents: entry.personal, expenseID: entry.id))
                // The payer's own part is kept as a share; it isn't a split the person made.
                continue
            }
            guard !entry.shares.isEmpty else { continue }
            var shared = 0
            var names: [String] = []
            for share in entry.shares {
                shared += share.cents
                names.append(share.name)
                for repayment in share.repayments {
                    events.append(FriendActivity(id: "repaid|" + repayment.id, kind: .repaid, date: repayment.date, title: share.name,
                                                 detail: tr("还了 \(entry.displayName)", LocalizedPhrase("Paid back for \(entry.displayName)"), "Bayar balik untuk \(entry.displayName)"),
                                                 cents: repayment.cents, expenseID: entry.id))
                }
            }
            let who: String = names.joined(separator: ", ")
            events.append(FriendActivity(id: "split|" + entry.id, kind: .split, date: entry.date, title: entry.displayName,
                                         detail: tr("与 \(who) 分账", LocalizedPhrase("Split with \(who)"), "Dibahagi dengan \(who)"),
                                         cents: shared, expenseID: entry.id))
        }
        let sorted: [FriendActivity] = events.sorted { (a: FriendActivity, b: FriendActivity) -> Bool in
            if a.date != b.date { return a.date > b.date }
            return a.id < b.id
        }
        return Array(sorted.prefix(limit))
    }
    static func insight(_ ledger: Ledger, friend key: String, now: Date = Date(), calendar: Calendar = .app) -> FriendInsight {
        let year: Int = calendar.component(.year, from: now)
        var shared = 0
        var youPaid = 0
        var theyPaid = 0
        var repayDays = 0
        var repayCount = 0
        for entry in ledger.expenses {
            let thisYear: Bool = calendar.component(.year, from: entry.date) == year
            if let payer = entry.paidByFriend, friendKey(payer) == key {
                if thisYear { shared += entry.personal; theyPaid += 1 }
                continue
            }
            for share in entry.shares where friendKey(share.name) == key {
                if thisYear { shared += share.cents; youPaid += 1 }
                for repayment in share.repayments {
                    repayDays += daysSince(entry.date, now: repayment.date, calendar: calendar)
                    repayCount += 1
                }
            }
        }
        return FriendInsight(sharedThisYear: shared, youPaid: youPaid, theyPaid: theyPaid,
                             repayDays: repayCount == 0 ? nil : Int((Double(repayDays) / Double(repayCount)).rounded()))
    }
}

/// One-off nudges to follow up with a friend who still owes money. The notification opens that friend's balance.
enum FriendFollowUp {
    static let prefix = "yueji.friend.followup."
    static func identifier(_ key: String) -> String { prefix + key }
    /// 9:00 in the morning, a few days from now.
    static func date(after days: Int = 3, now: Date = Date(), calendar: Calendar = .app) -> Date {
        let day: Date = calendar.date(byAdding: .day, value: days, to: calendar.startOfDay(for: now)) ?? now
        return calendar.date(bySettingHour: 9, minute: 0, second: 0, of: day) ?? day
    }
    /// When the follow-up for a friend is due, if one is set.
    static func pending(_ key: String) async -> Date? {
        let requests: [UNNotificationRequest] = await UNUserNotificationCenter.current().pendingNotificationRequests()
        for request in requests where request.identifier == identifier(key) {
            return (request.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate()
        }
        return nil
    }
    /// Asks for permission if needed. False when notifications are off for YueJi.
    static func schedule(_ key: String, name: String, amount: Int, at date: Date) async -> Bool {
        let center = UNUserNotificationCenter.current()
        let allowed: Bool = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
        guard allowed else { return false }
        let content = UNMutableNotificationContent()
        content.title = tr("跟进 \(name) 的分账", LocalizedPhrase("Follow up with \(name)"), "Susulan dengan \(name)")
        content.body = tr("\(name) 还欠你 \(money(amount))。要发个提醒吗？", LocalizedPhrase("\(name) still owes you \(money(amount)). Send a reminder?"), "\(name) masih berhutang \(money(amount)). Hantar peringatan?")
        content.sound = .default
        content.userInfo = ["recordID": key, "recordKind": "friend"]
        let parts: DateComponents = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        let request = UNNotificationRequest(identifier: identifier(key), content: content, trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false))
        do { try await center.add(request) } catch { return false }
        return true
    }
    static func cancel(_ key: String) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [identifier(key)])
    }
    /// Friends who still owe money once both sides are offset.
    static func owing(_ ledger: Ledger) -> Set<String> {
        var keys = Set<String>()
        for balance in ledger.friendBalances where balance.owed > balance.payable { keys.insert(balance.id) }
        return keys
    }
    /// Drops follow-ups for friends who have paid back since, so nobody is chased twice.
    static func prune(keeping owing: Set<String>) async {
        let center = UNUserNotificationCenter.current()
        let requests: [UNNotificationRequest] = await center.pendingNotificationRequests()
        var stale: [String] = []
        for request in requests where request.identifier.hasPrefix(prefix) {
            let key = String(request.identifier.dropFirst(prefix.count))
            if !owing.contains(key) { stale.append(request.identifier) }
        }
        if !stale.isEmpty { center.removePendingNotificationRequests(withIdentifiers: stale) }
    }
}

// MARK: - Usual payments

/// A payment the person often makes around this time of day, or near where the phone is now, offered as a one-tap
/// start when adding an entry. Worked out on the iPhone from their own entries.
struct UsualPayment: Identifiable, Equatable {
    let key: String
    let merchant: String
    let cents: Int
    let category: String
    /// Earlier payments it's based on.
    let times: Int
    /// Paid near where the phone is now.
    let nearby: Bool
    /// The usual time of day, in minutes after midnight.
    let minute: Int
    var id: String { key }
}

private struct UsualTally {
    var visits: [Expense] = []
    var timely: [Expense] = []
    var near: [Expense] = []
}

/// The account a new record starts with: nearly always the one used for the same thing before. It shows as chosen and
/// one tap changes it, so nobody has to pick it again for every coffee.
enum UsualAccount {
    /// Payments looked at: enough to see a habit, few enough that a new one shows soon.
    static let sample = 12
    /// What payments of this category, or payments at all, were mostly paid from. Only those typed in by hand count: the
    /// others bring their own account along. With a single account there is nothing to choose.
    static func paying(_ ledger: Ledger, category: String? = nil) -> String? {
        let ids: Set<String> = Set(ledger.bankAccounts.map(\.id))
        guard !ids.isEmpty else { return nil }
        var typed: [Expense] = []
        for entry in ledger.expenses where entry.source == "手动" && entry.paidByFriend == nil && !entry.isLoan {
            guard let account = entry.bankAccountID, ids.contains(account) else { continue }
            typed.append(entry)
        }
        typed.sort { (a: Expense, b: Expense) -> Bool in a.date > b.date }
        if let category {
            let alike: [Expense] = typed.filter { $0.category == category }
            if let account = most(alike, least: 2) { return account }
        }
        return most(typed, least: 1) ?? (ids.count == 1 ? ids.first : nil)
    }
    /// The account used most among the newest, and of two used as often the one used last.
    private static func most(_ newest: [Expense], least: Int) -> String? {
        let recent: [String] = newest.prefix(sample).compactMap(\.bankAccountID)
        var counts: [String: Int] = [:]
        for account in recent { counts[account, default: 0] += 1 }
        var best: String? = nil
        var times: Int = least - 1
        for account in recent {
            let count: Int = counts[account] ?? 0
            if count > times { best = account; times = count }
        }
        return best
    }
    /// Where money last came in. Bank interest says nothing: every account earns its own.
    static func receiving(_ ledger: Ledger) -> String? {
        let ids: Set<String> = Set(ledger.bankAccounts.map(\.id))
        guard !ids.isEmpty else { return nil }
        var last: (date: Date, account: String)? = nil
        for entry in ledger.incomes where entry.kind != .interest {
            guard let account = entry.bankAccountID, ids.contains(account), entry.date > (last?.date ?? .distantPast) else { continue }
            last = (entry.date, account)
        }
        for notice in ledger.tngNotices where notice.kind == "incoming" && notice.status != "ignored" && notice.status != "ownTransfer" {
            guard let account = notice.bankAccountID, ids.contains(account), notice.date > (last?.date ?? .distantPast) else { continue }
            last = (notice.date, account)
        }
        return last?.account ?? (ids.count == 1 ? ids.first : nil)
    }
}

enum UsualPayments {
    /// Payments within this many minutes of the time now (on a weekday or weekend alike) count as "around now".
    static let window = 90
    /// Metres from an earlier payment's place that count as "here".
    static let radius = 250.0
    /// Days of entries looked at.
    static let lookback = 120

    static func minuteOfDay(_ date: Date, calendar: Calendar) -> Int {
        let parts: DateComponents = calendar.dateComponents([.hour, .minute], from: date)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }
    /// Minutes between two times of day, going round midnight.
    static func gap(_ a: Int, _ b: Int) -> Int {
        let difference: Int = abs(a - b) % 1440
        return min(difference, 1440 - difference)
    }
    /// Metres between two points.
    static func distance(_ latitudeA: Double, _ longitudeA: Double, _ latitudeB: Double, _ longitudeB: Double) -> Double {
        let radians: Double = Double.pi / 180
        let lat1: Double = latitudeA * radians
        let lat2: Double = latitudeB * radians
        let dLat: Double = lat2 - lat1
        let dLon: Double = (longitudeB - longitudeA) * radians
        let h: Double = sin(dLat / 2) * sin(dLat / 2) + cos(lat1) * cos(lat2) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * 6_371_000 * asin(min(1, sqrt(h)))
    }
    /// Plain one-person payments in ringgit: no splits, friends, loans, travel, foreign money or subscriptions.
    static func counts(_ entry: Expense) -> Bool {
        guard !entry.isLoan, entry.cents > 0, entry.shares.isEmpty else { return false }
        guard entry.paidByFriend == nil, entry.foreign == nil else { return false }
        return entry.recurringKey == nil && entry.renewalOf == nil && entry.tripID == nil
    }
    /// The amount paid most often; the latest one when none repeats.
    static func usualAmount(_ list: [Expense]) -> Int {
        var tally: [Int: Int] = [:]
        for entry in list { tally[entry.cents, default: 0] += 1 }
        var best: Int = list.last?.cents ?? 0
        var bestCount: Int = 1
        for entry in list.reversed() {
            let count: Int = tally[entry.cents] ?? 0
            if count > bestCount { best = entry.cents; bestCount = count }
        }
        return best
    }
    /// Up to `limit` payments made at least twice that fit now: near here first, then around this time of day.
    static func make(_ ledger: Ledger, now: Date = Date(), latitude: Double? = nil, longitude: Double? = nil, limit: Int = 3,
                     calendar: Calendar = .app) -> [UsualPayment] {
        let since: Date = calendar.date(byAdding: .day, value: -lookback, to: now) ?? now
        let recent: Date = calendar.date(byAdding: .day, value: -14, to: now) ?? now
        let current: Int = minuteOfDay(now, calendar: calendar)
        let weekend: Bool = calendar.isDateInWeekend(now)
        var tallies: [String: UsualTally] = [:]
        let ordered: [Expense] = ledger.expenses.sorted { (a: Expense, b: Expense) -> Bool in a.date < b.date }
        for entry in ordered where counts(entry) && entry.date >= since && entry.date <= now {
            let key: String = friendKey(entry.merchant)
            guard !key.isEmpty else { continue }
            var tally: UsualTally = tallies[key] ?? UsualTally()
            tally.visits.append(entry)
            if gap(minuteOfDay(entry.date, calendar: calendar), current) <= window && calendar.isDateInWeekend(entry.date) == weekend {
                tally.timely.append(entry)
            }
            if let latitude, let longitude, let place = entry.place, let lat = place.latitude, let lon = place.longitude,
               distance(latitude, longitude, lat, lon) <= radius {
                tally.near.append(entry)
            }
            tallies[key] = tally
        }
        var scored: [(payment: UsualPayment, score: Int)] = []
        for (key, tally) in tallies where tally.visits.count >= 2 {
            let nearby: Bool = !tally.near.isEmpty
            guard nearby || tally.timely.count >= 2 else { continue }
            let basis: [Expense]
            if tally.near.count >= 2 { basis = tally.near }
            else if tally.timely.count >= 2 { basis = tally.timely }
            else { basis = tally.visits }
            guard let latest = basis.last else { continue }
            var minutes: [Int] = []
            for entry in basis { minutes.append(minuteOfDay(entry.date, calendar: calendar)) }
            minutes.sort()
            var fresh = 0
            for entry in tally.visits where entry.date >= recent { fresh += 1 }
            let score: Int = (nearby ? 1_000 : 0) + tally.timely.count * 10 + tally.visits.count + fresh * 3
            let name: String = latest.merchant.trimmingCharacters(in: .whitespacesAndNewlines)
            let payment = UsualPayment(key: key, merchant: name, cents: usualAmount(basis), category: latest.category,
                                       times: basis.count, nearby: nearby, minute: minutes[minutes.count / 2])
            scored.append((payment: payment, score: score))
        }
        let sorted = scored.sorted { (a: (payment: UsualPayment, score: Int), b: (payment: UsualPayment, score: Int)) -> Bool in
            if a.score != b.score { return a.score > b.score }
            return a.payment.key < b.payment.key
        }
        var result: [UsualPayment] = []
        for entry in sorted.prefix(limit) { result.append(entry.payment) }
        return result
    }
}
