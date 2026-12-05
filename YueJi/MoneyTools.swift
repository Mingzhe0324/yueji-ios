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
    static func months(_ ledger: Ledger, count: Int = 6, now: Date = Date(), calendar: Calendar = .current) -> [CarCostMonth] {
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
    static func syncReminders(now: Date = Date(), calendar: Calendar = .current) async {
        let center = UNUserNotificationCenter.current()
        let pending: [String] = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(reminderPrefix) }
        center.removePendingNotificationRequests(withIdentifiers: pending)
        let items: [(id: String, name: String, date: Date?)] = [
            ("roadtax", tr("路税", "Road tax", "Cukai jalan"), due(roadTaxKey)),
            ("insurance", tr("汽车保险", "Car insurance", "Insurans kereta"), due(insuranceKey)),
        ]
        for item in items {
            guard let date = item.date else { continue }
            let shown: String = date.formatted(date: .abbreviated, time: .omitted)
            for lead in [30, 7] {
                guard let day = calendar.date(byAdding: .day, value: -lead, to: calendar.startOfDay(for: date)),
                      let fire = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: day), fire > now else { continue }
                let content = UNMutableNotificationContent()
                content.title = tr("月记 · 汽车提醒", "YueJi · Car reminder", "YueJi · Peringatan kereta")
                let name = item.name
                content.body = tr("\(name)将在 \(shown) 到期。", LocalizedPhrase("\(name) is due on \(shown)."), "\(name) tamat pada \(shown).")
                content.sound = .default
                let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: fire)
                try? await center.add(UNNotificationRequest(identifier: reminderPrefix + item.id + "." + String(lead), content: content,
                                                            trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)))
            }
        }
    }
}

// MARK: - Price tracker

struct PricePoint: Identifiable, Equatable {
    let expenseID: String
    let itemID: String
    let name: String
    let date: Date
    let shop: String
    /// The price of one, after the receipt's own quantity.
    let unitCents: Int
    var id: String { expenseID + "|" + itemID }
}

/// One thing bought on at least two different days, from receipt items.
struct TrackedItem: Identifiable, Equatable {
    let key: String
    /// Oldest first.
    let points: [PricePoint]
    var id: String { key }
    var name: String { points.last?.name ?? key }
    var latest: Int { points.last?.unitCents ?? 0 }
    var first: Int { points.first?.unitCents ?? 0 }
    /// Latest against the first price; 0.1 is 10% dearer.
    var change: Double { first > 0 ? Double(latest - first) / Double(first) : 0 }
    var lowest: PricePoint? {
        var best: PricePoint?
        for point in points where point.unitCents < (best?.unitCents ?? Int.max) { best = point }
        return best
    }
    var average: Int {
        guard !points.isEmpty else { return 0 }
        var total = 0
        for point in points { total += point.unitCents }
        return total / points.count
    }
}

enum PriceTracker {
    /// Rises from 5% are called out.
    static let riseThreshold = 0.05
    static func items(_ ledger: Ledger, calendar: Calendar = .current) -> [TrackedItem] {
        var groups: [String: [PricePoint]] = [:]
        for entry in ledger.expenses where !entry.isLoan {
            guard let items = entry.items else { continue }
            for item in items where item.cents > 0 {
                let key: String = TaxRelief.words(item.name).joined(separator: " ")
                guard !key.isEmpty else { continue }
                let point = PricePoint(expenseID: entry.id, itemID: item.id, name: item.name, date: entry.date, shop: entry.displayName, unitCents: item.unitCents)
                groups[key, default: []].append(point)
            }
        }
        var result: [TrackedItem] = []
        for (key, list) in groups {
            let points: [PricePoint] = list.sorted { (a: PricePoint, b: PricePoint) -> Bool in a.date < b.date }
            var days = Set<Date>()
            for point in points { days.insert(calendar.startOfDay(for: point.date)) }
            guard days.count >= 2 else { continue }
            result.append(TrackedItem(key: key, points: points))
        }
        return result.sorted { (a: TrackedItem, b: TrackedItem) -> Bool in
            if a.change != b.change { return a.change > b.change }
            return a.key < b.key
        }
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
    static func weekCalendar(_ base: Calendar = .current) -> Calendar {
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
    static func noSpendDays(_ ledger: Ledger, now: Date = Date(), calendar: Calendar = .current) -> [Date] {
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
    /// Days in a row without everyday spending, ending today, and the longest run since the first entry (at most a year).
    static func streak(_ ledger: Ledger, now: Date = Date(), calendar: Calendar = .current) -> (current: Int, best: Int) {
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
    static func week(_ ledger: Ledger, settings: ChallengeSettings, offset: Int = 0, now: Date = Date(), calendar base: Calendar = .current) -> ChallengeWeek {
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
    /// Of the eight weeks before this one: weeks with no delivery, within the coffee limit and within the cap.
    static func record(_ ledger: Ledger, settings: ChallengeSettings, now: Date = Date(), calendar: Calendar = .current) -> (delivery: Int, coffee: Int, cap: Int) {
        var delivery = 0
        var coffee = 0
        var cap = 0
        for offset in 1...8 {
            let past: ChallengeWeek = Self.week(ledger, settings: settings, offset: offset, now: now, calendar: calendar)
            if past.deliveries == 0 { delivery += 1 }
            if let limit = settings.coffeeLimit, past.coffees <= limit { coffee += 1 }
            if settings.capCategory != nil, past.capped <= settings.capCents { cap += 1 }
        }
        return (delivery, coffee, cap)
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
    var isValid: Bool {
        let estimates: [String: TaxEstimateInputs] = taxEstimates ?? [:]
        guard estimates.count <= 200, estimates.keys.allSatisfy({ Int($0).map { (2000...2100).contains($0) } ?? false }) else { return false }
        if let fuelQuota, !(fuelQuota.isFinite && fuelQuota > 0 && fuelQuota <= 10_000) { return false }
        if let debtExtraCents, !(0...100_000_000_000).contains(debtExtraCents) { return false }
        return (debtStrategy?.count ?? 0) <= 40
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
        return settings == DeviceSettings() ? nil : settings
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
    }
}
