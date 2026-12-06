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
    /// From a receipt kept for prices only, not a payment; `expenseID` is then the price receipt's ID.
    var priceOnly = false
    var id: String { expenseID + "|" + itemID }
}

/// Where an item's price has gone since it was first seen.
enum PriceTrend: String, CaseIterable {
    case dearer, cheaper, steady, once
}

/// One thing seen on receipts (paid or price-only), with every price found for it.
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
    /// Seen on one day only, so there's nothing to compare yet.
    var seenOnce: Bool {
        var days = Set<Date>()
        for point in points { days.insert(Calendar.current.startOfDay(for: point.date)) }
        return days.count < 2
    }
    /// The price before the latest one.
    var previous: Int? { points.count >= 2 ? points[points.count - 2].unitCents : nil }
    /// Latest against the price before it.
    var recentChange: Double? {
        guard let previous, previous > 0 else { return nil }
        return Double(latest - previous) / Double(previous)
    }
    var lastDate: Date { points.last?.date ?? .distantPast }
    var lastShop: String { points.last?.shop ?? "" }
    var trend: PriceTrend {
        if seenOnce { return .once }
        if change >= PriceTracker.riseThreshold { return .dearer }
        if change <= -PriceTracker.riseThreshold { return .cheaper }
        return .steady
    }
    /// The average price of one at each shop, cheapest first.
    var shopPrices: [ShopPrice] {
        var totals: [String: (cents: Int, count: Int)] = [:]
        for point in points {
            let current = totals[point.shop] ?? (cents: 0, count: 0)
            totals[point.shop] = (cents: current.cents + point.unitCents, count: current.count + 1)
        }
        var result: [ShopPrice] = []
        for (shop, value) in totals { result.append(ShopPrice(shop: shop, cents: value.cents / max(1, value.count), count: value.count)) }
        return result.sorted { (a: ShopPrice, b: ShopPrice) -> Bool in
            if a.cents != b.cents { return a.cents < b.cents }
            return a.shop < b.shop
        }
    }
}

struct ShopPrice: Identifiable, Equatable {
    let shop: String
    let cents: Int
    let count: Int
    var id: String { shop }
}

/// The tracker's verdict on prices overall, from items bought on at least two days.
struct PriceSummary: Equatable {
    let tracked: Int
    let dearer: Int
    let cheaper: Int
    let steady: Int
    /// The average change since each item was first bought; 0.08 is 8% dearer.
    let averageChange: Double
    let biggestRise: TrackedItem?
    let biggestDrop: TrackedItem?
    init(_ items: [TrackedItem]) {
        var tracked = 0, dearer = 0, cheaper = 0, steady = 0
        var total = 0.0
        var rise: TrackedItem?
        var drop: TrackedItem?
        for item in items {
            let trend: PriceTrend = item.trend
            if trend == .once { continue }
            tracked += 1
            total += item.change
            if trend == .dearer { dearer += 1 } else if trend == .cheaper { cheaper += 1 } else { steady += 1 }
            if item.change > 0, item.change > (rise?.change ?? 0) { rise = item }
            if item.change < 0, item.change < (drop?.change ?? 0) { drop = item }
        }
        self.tracked = tracked
        self.dearer = dearer
        self.cheaper = cheaper
        self.steady = steady
        averageChange = tracked == 0 ? 0 : total / Double(tracked)
        biggestRise = rise
        biggestDrop = drop
    }
    /// Up, down or steady overall; within 2% either way counts as steady.
    var direction: PriceTrend {
        if averageChange >= 0.02 { return .dearer }
        if averageChange <= -0.02 { return .cheaper }
        return .steady
    }
}

enum PriceFilter: String, CaseIterable, Identifiable {
    case all, dearer, cheaper, steady, once
    var id: String { rawValue }
    func matches(_ item: TrackedItem) -> Bool {
        switch self {
        case .all: return item.trend != .once
        case .dearer: return item.trend == .dearer
        case .cheaper: return item.trend == .cheaper
        case .steady: return item.trend == .steady
        case .once: return item.trend == .once
        }
    }
}

enum PriceSort: String, CaseIterable, Identifiable {
    case rise, drop, recent, name
    var id: String { rawValue }
}

/// Restaurant, café, stall and food-delivery receipts are meals out, not shopping. The price tracker leaves
/// them out and follows everything else bought: groceries, toiletries, household things and the rest.
enum MealsOut {
    /// Names that say a place serves meals. Checked first, so "Sushi King AEON" is a meal.
    static let eateryWords: [String] = [
        "restaurant", "restoran", "resturant", "kedai makan", "kopitiam", "kopi tiam", "mamak", "cafe", "kafe", "cafeteria",
        "coffee", "bistro", "canteen", "kantin", "food court", "foodcourt", "medan selera", "warung", "gerai", "hawker",
        "dim sum", "dimsum", "steamboat", "nasi kandar", "nasi lemak", "bak kut teh", "banana leaf", "chicken rice", "noodle house",
        "grill", "steakhouse", "bbq", "pizza", "burger", "sushi", "ramen", "catering",
        "grabfood", "grab food", "foodpanda", "shopeefood", "shopee food", "airasia food",
        "kfc", "mcdonald", "mcdonalds", "mcd", "burger king", "dominos", "domino s", "texas chicken", "marrybrown", "a w",
        "starbucks", "zus", "tealive", "chatime", "coolblog", "gong cha", "tiger sugar", "xing fu tang", "mixue",
        "secret recipe", "oldtown", "papparich", "pappa rich", "nandos", "nando s", "sukiya", "yoshinoya", "llaollao",
        "baskin robbins", "dunkin", "krispy kreme", "kenny rogers", "tim hortons", "haidilao", "hai di lao", "kyochon",
        "4fingers", "nene chicken", "jollibee", "wingstop", "popeyes", "ayam gepuk",
        "餐厅", "餐馆", "饭店", "饭馆", "茶餐室", "茶餐厅", "咖啡", "面馆", "酒楼", "酒家", "茶室", "美食", "食堂", "小食", "大排档", "肉骨茶", "鸡饭", "点心"
    ]
    /// Names that say a place sells things: supermarkets, markets, pharmacies and household shops.
    static let shopWords: [String] = [
        "supermarket", "hypermarket", "minimarket", "mini market", "mart", "minimart", "grocer", "grocery", "groceries", "groceria",
        "pasaraya", "pasar", "market", "runcit", "borong", "sundry", "lotus", "lotus s", "tesco", "aeon", "mydin", "econsave",
        "giant", "speedmart", "jaya grocer", "village grocer", "cold storage", "mercato", "nsk", "tf value", "hero",
        "7 eleven", "7eleven", "seven eleven", "family mart", "familymart", "watsons", "guardian", "caring", "pharmacy", "farmasi",
        "ikea", "mr diy", "daiso", "eco shop", "ecoshop",
        "超市", "市场", "菜市", "巴刹", "杂货", "百货"
    ]
    /// Dishes and drinks as a menu names them.
    static let dishWords: [String] = [
        "nasi", "mee", "mihun", "bihun", "meehoon", "kuey teow", "kway teow", "koay teow", "laksa", "roti canai", "roti telur",
        "roti tisu", "roti bakar", "capati", "chapati", "thosai", "tosai", "teh", "kopi", "milo", "ais", "iced", "goreng", "bakar",
        "satay", "latte", "americano", "cappuccino", "mocha", "espresso", "frappe", "frappuccino", "macchiato", "set", "combo",
        "meal", "burger", "fries", "pizza", "chicken rice", "fried rice", "noodle", "noodles", "soup", "bubble tea", "boba",
        "dim sum", "dumpling", "dumplings", "wantan", "wonton", "yong tau foo", "tom yam", "tomyam", "sushi", "ramen", "udon",
        "bento", "briyani", "biryani", "porridge", "bubur", "penyet", "smoothie",
        "饭", "面", "粉", "茶", "咖啡", "粥", "汤", "冰", "套餐"
    ]
    /// A pack size such as "400g", "1L", "10s" or "6's": something bought, not a dish.
    static let sizePattern: String = #"\b\d+(?:[.,]\d+)?\s?(?:kg|g|gm|gram|grams|mg|ml|l|ltr|litre|liter|lb|oz|pcs|pc|pkt|pack|biji|btl|'s|s)\b"#

    private static let eateries: [String] = keys(eateryWords)
    private static let shops: [String] = keys(shopWords)
    private static let dishes: [String] = keys(dishWords)

    private static func isCJK(_ word: String) -> Bool {
        for scalar in word.unicodeScalars where scalar.value >= 0x4E00 && scalar.value <= 0x9FFF { return true }
        return false
    }
    /// Lowercased words between spaces, so "shellfish" never matches "shell".
    static func normalized(_ value: String) -> String {
        let folded: String = value.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
        var parts: [String] = []
        for part in folded.components(separatedBy: CharacterSet.alphanumerics.inverted) where !part.isEmpty { parts.append(part) }
        return " " + parts.joined(separator: " ") + " "
    }
    private static func keys(_ words: [String]) -> [String] {
        var result: [String] = []
        for word in words { result.append(isCJK(word) ? word : normalized(word)) }
        return result
    }
    private static func mentions(_ text: String, _ keys: [String]) -> Bool {
        for key in keys where text.contains(key) { return true }
        return false
    }
    /// A restaurant, café, stall or food-delivery name.
    static func isEatery(_ name: String) -> Bool { mentions(normalized(name), eateries) }
    /// A supermarket, market or shop name.
    static func isShop(_ name: String) -> Bool { mentions(normalized(name), shops) }
    static func isPackaged(_ line: String) -> Bool {
        line.range(of: sizePattern, options: [.regularExpression, .caseInsensitive]) != nil
    }
    static func isDish(_ line: String) -> Bool { mentions(normalized(line), dishes) }
    /// Mostly dishes and drinks, with nothing sold by pack size.
    static func looksLikeMeal(_ lines: [String]) -> Bool {
        guard !lines.isEmpty else { return false }
        var dishCount: Int = 0
        for line in lines {
            if isPackaged(line) { return false }
            if isDish(line) { dishCount += 1 }
        }
        return dishCount * 2 >= lines.count
    }
    /// The name decides first; a service charge means a meal; a shop's name means shopping; otherwise the lines decide.
    static func isMeal(shop: String, lines: [String], serviceCharge: Bool = false) -> Bool {
        if isEatery(shop) { return true }
        if serviceCharge { return true }
        if isShop(shop) { return false }
        return looksLikeMeal(lines)
    }
    static func isMeal(_ entry: Expense) -> Bool {
        var lines: [String] = []
        for item in entry.items ?? [] { lines.append(item.name) }
        let service: Bool = (entry.charges?.serviceBasisPoints ?? 0) > 0
        let name: String = entry.merchant + " " + (entry.entryDescription ?? "")
        return isMeal(shop: name, lines: lines, serviceCharge: service)
    }
    static func isMeal(_ check: PriceCheck) -> Bool {
        var lines: [String] = []
        for item in check.items { lines.append(item.name) }
        return isMeal(shop: check.shop, lines: lines)
    }
}

/// Shops and items taken out of the price tracker by hand, for anything the meals-out rules miss.
/// Kept on this iPhone; the payments themselves stay as they are.
enum PriceHidden {
    static let shopsKey = "prices.hiddenShops.v1"
    static let itemsKey = "prices.hiddenItems.v1"
    struct Lists: Equatable {
        /// Shop keys (`friendKey`) and item keys.
        var shops: Set<String> = []
        var items: Set<String> = []
        static let none = Lists()
        func hidesShop(_ name: String) -> Bool { !shops.isEmpty && shops.contains(friendKey(name)) }
        func hidesItem(_ key: String) -> Bool { items.contains(key) }
    }
    /// One name per line, as shown in the tracker.
    static func names(_ stored: String) -> [String] {
        var result: [String] = []
        for line in stored.components(separatedBy: "\n") {
            let name: String = line.trimmingCharacters(in: .whitespaces)
            if !name.isEmpty { result.append(name) }
        }
        return result
    }
    static func adding(_ name: String, to stored: String) -> String {
        let clean: String = name.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
        var list: [String] = names(stored)
        guard !clean.isEmpty, !list.contains(clean) else { return stored }
        list.append(clean)
        if list.count > 500 { list.removeFirst(list.count - 500) }
        return list.joined(separator: "\n")
    }
    static func removing(_ name: String, from stored: String) -> String {
        var list: [String] = []
        for item in names(stored) where item != name { list.append(item) }
        return list.joined(separator: "\n")
    }
    static func itemKey(_ name: String) -> String { TaxRelief.words(name).joined(separator: " ") }
    static func lists(shops: String, items: String) -> Lists {
        var result = Lists()
        for name in names(shops) { result.shops.insert(friendKey(name)) }
        for name in names(items) { result.items.insert(itemKey(name)) }
        return result
    }
    static func stored(_ defaults: UserDefaults = .standard) -> Lists {
        lists(shops: defaults.string(forKey: shopsKey) ?? "", items: defaults.string(forKey: itemsKey) ?? "")
    }
}

enum PriceTracker {
    /// Rises from 5% are called out.
    static let riseThreshold = 0.05
    /// "+12%" or "-5%".
    static func percentText(_ change: Double) -> String {
        let percent: Int = Int((change * 100).rounded())
        return percent > 0 ? "+\(percent)%" : "\(percent)%"
    }
    /// Every shop seen, by name.
    static func shops(_ items: [TrackedItem]) -> [String] {
        var names = Set<String>()
        for item in items {
            for point in item.points where !point.shop.isEmpty { names.insert(point.shop) }
        }
        return names.sorted { (a: String, b: String) -> Bool in a.localizedCaseInsensitiveCompare(b) == .orderedAscending }
    }
    /// Items matching the search (item or shop name), the filter and the shop, in the chosen order.
    static func filter(_ items: [TrackedItem], query: String, filter: PriceFilter, shop: String?, sort: PriceSort) -> [TrackedItem] {
        let words: String = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        var result: [TrackedItem] = []
        for item in items where filter.matches(item) {
            if let shop, !item.points.contains(where: { $0.shop == shop }) { continue }
            if !words.isEmpty {
                var found: Bool = item.name.lowercased().contains(words)
                if !found {
                    for point in item.points where point.shop.lowercased().contains(words) { found = true; break }
                }
                if !found { continue }
            }
            result.append(item)
        }
        return result.sorted { (a: TrackedItem, b: TrackedItem) -> Bool in
            switch sort {
            case .rise:
                if a.change != b.change { return a.change > b.change }
            case .drop:
                if a.change != b.change { return a.change < b.change }
            case .recent:
                if a.lastDate != b.lastDate { return a.lastDate > b.lastDate }
            case .name:
                let order: ComparisonResult = a.name.localizedCaseInsensitiveCompare(b.name)
                if order != .orderedSame { return order == .orderedAscending }
            }
            return a.key < b.key
        }
    }
    /// Items from receipt lines. By default only those seen on two or more days, which have a price change to show.
    /// Meals out (restaurants, cafés, stalls and food delivery) are left out: only things bought are followed.
    /// Shops and items hidden by hand are left out too; `hidden` defaults to the lists saved on this iPhone.
    static func items(_ ledger: Ledger, minimumDays: Int = 2, calendar: Calendar = .current, hidden: PriceHidden.Lists? = nil) -> [TrackedItem] {
        let skip: PriceHidden.Lists = hidden ?? PriceHidden.stored()
        var groups: [String: [PricePoint]] = [:]
        for entry in ledger.expenses where !entry.isLoan {
            guard let items = entry.items, !items.isEmpty else { continue }
            if MealsOut.isMeal(entry) || skip.hidesShop(entry.displayName) { continue }
            for item in items where item.cents > 0 {
                let key: String = TaxRelief.words(item.name).joined(separator: " ")
                guard !key.isEmpty, !skip.hidesItem(key) else { continue }
                let point = PricePoint(expenseID: entry.id, itemID: item.id, name: item.name, date: entry.date, shop: entry.displayName, unitCents: item.unitCents)
                groups[key, default: []].append(point)
            }
        }
        for check in ledger.priceChecks {
            if MealsOut.isMeal(check) || skip.hidesShop(check.shop) { continue }
            for item in check.items {
                let key: String = TaxRelief.words(item.name).joined(separator: " ")
                guard !key.isEmpty, !skip.hidesItem(key) else { continue }
                let point = PricePoint(expenseID: check.id, itemID: item.id, name: item.name, date: check.date, shop: check.shop, unitCents: item.unitCents, priceOnly: true)
                groups[key, default: []].append(point)
            }
        }
        var result: [TrackedItem] = []
        for (key, list) in groups {
            let points: [PricePoint] = list.sorted { (a: PricePoint, b: PricePoint) -> Bool in a.date < b.date }
            var days = Set<Date>()
            for point in points { days.insert(calendar.startOfDay(for: point.date)) }
            guard days.count >= minimumDays else { continue }
            result.append(TrackedItem(key: key, points: points))
        }
        return result.sorted { (a: TrackedItem, b: TrackedItem) -> Bool in
            if a.change != b.change { return a.change > b.change }
            return a.key < b.key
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

// MARK: - Price-only receipts

/// A receipt kept only for its prices: someone else paid, or the person is comparing shops. It is never spending and
/// never touches budgets, accounts or friends.
struct PriceCheck: Codable, Identifiable, Equatable {
    struct Item: Codable, Identifiable, Equatable {
        var id = UUID().uuidString
        var name: String
        /// The price of one.
        var unitCents: Int
        /// Missing means one.
        var quantity: Int? = nil
    }
    var id = UUID().uuidString
    var shop: String
    var date: Date
    var items: [Item]
    var total: Int {
        var sum = 0
        for item in items { sum += item.unitCents * (item.quantity ?? 1) }
        return sum
    }
    func validate() throws {
        let name: String = shop.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.count <= 200, !items.isEmpty, items.count <= 300,
              Set(items.map(\.id)).count == items.count else {
            throw reviewError("请填写商店并至少保留一个商品。", "Enter the shop and keep at least one item.", "Isi kedai dan simpan sekurang-kurangnya satu item.")
        }
        for item in items {
            let label: String = item.name.trimmingCharacters(in: .whitespacesAndNewlines)
            let count: Int = item.quantity ?? 1
            guard !label.isEmpty, label.count <= 200, item.unitCents > 0, item.unitCents <= 100_000_000, count >= 1, count <= 10_000 else {
                throw reviewError("每个商品都需要名称和大于零的价格。", "Every item needs a name and a price above zero.", "Setiap item perlu nama dan harga melebihi sifar.")
            }
        }
    }
}

/// Photos of price-only receipts, one per receipt ("<id>.jpg"), kept on this iPhone and copied beside the automatic
/// backups like tax relief receipts.
enum PriceReceiptPhotos {
    static let backupFolderName = "YueJi-price-receipts"
    static var directory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("PriceReceipts", isDirectory: true)
    }
    static func url(_ id: String) -> URL { directory.appendingPathComponent(id + ".jpg") }
    static func has(_ id: String) -> Bool { FileManager.default.fileExists(atPath: url(id).path) }
    static func data(_ id: String) -> Data? { try? Data(contentsOf: url(id)) }
    static func save(_ data: Data, for id: String) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? data.write(to: url(id), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
    static func remove(_ id: String) { try? FileManager.default.removeItem(at: url(id)) }
}

/// One editable line while reviewing a price-only scan.
struct PriceDraft: Identifiable, Equatable {
    var id = UUID()
    var name: String
    /// The price of one, as typed.
    var price: String
    var quantity: Int = 1

    /// Lines read from a receipt, as the price of one each. Discounts, refunds and lines without a price are left out.
    static func from(_ items: [ScannedReceipt.Item]) -> [PriceDraft] {
        var result: [PriceDraft] = []
        for item in items {
            let name: String = item.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { continue }
            var count: Int = Int(item.quantity.trimmingCharacters(in: .whitespaces)) ?? 1
            if count < 1 || count > 10_000 { count = 1 }
            var unit: Int = (try? toCents(item.unitPrice)) ?? 0
            if unit <= 0, let total = try? toCents(item.amount), total > 0 { unit = Int((Double(total) / Double(count)).rounded()) }
            guard unit > 0 else { continue }
            result.append(PriceDraft(name: name, price: Currency.input(unit, "MYR"), quantity: count))
        }
        return result
    }
    /// Prices read in another currency, as ringgit at `rate` (ringgit for one unit). Prices are typed in
    /// hundredths, so "4.20" Singapore dollars at 3.30 is RM13.86, and "150.00" yen at 0.03 is RM4.50.
    static func inRinggit(_ drafts: [PriceDraft], rate: Decimal) -> [PriceDraft] {
        var result: [PriceDraft] = []
        for draft in drafts {
            var copy = draft
            if let cents = try? toCents(draft.price) {
                var raw: Decimal = Decimal(cents) * rate
                var rounded = Decimal()
                NSDecimalRound(&rounded, &raw, 0, .plain)
                let sen: Int = NSDecimalNumber(decimal: rounded).intValue
                copy.price = sen > 0 ? Currency.input(sen, "MYR") : ""
            }
            result.append(copy)
        }
        return result
    }
    /// Nil until the name and price are filled in.
    var item: PriceCheck.Item? {
        let label: String = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !label.isEmpty, let cents = try? toCents(price), cents > 0 else { return nil }
        return PriceCheck.Item(name: label, unitCents: cents, quantity: quantity > 1 ? quantity : nil)
    }
}

extension Ledger {
    mutating func savePriceCheck(_ check: PriceCheck) throws {
        try check.validate()
        guard priceChecks.count < 5000 || priceChecks.contains(where: { $0.id == check.id }) else {
            throw reviewError("价格收据太多了，请先删除一些旧的。", "Too many price receipts. Delete some old ones first.", "Terlalu banyak resit harga. Padam yang lama dahulu.")
        }
        if let index = priceChecks.firstIndex(where: { $0.id == check.id }) { priceChecks[index] = check } else { priceChecks.append(check) }
    }
    mutating func deletePriceCheck(id: String) {
        priceChecks.removeAll { $0.id == id }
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
    /// Payment details and DuitNow QR shown to friends.
    var payTo: String? = nil
    var payQR: Data? = nil
    var isValid: Bool {
        let estimates: [String: TaxEstimateInputs] = taxEstimates ?? [:]
        guard estimates.count <= 200, estimates.keys.allSatisfy({ Int($0).map { (2000...2100).contains($0) } ?? false }) else { return false }
        if let fuelQuota, !(fuelQuota.isFinite && fuelQuota > 0 && fuelQuota <= 10_000) { return false }
        if let debtExtraCents, !(0...100_000_000_000).contains(debtExtraCents) { return false }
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
    }
}

// MARK: - Friends: settling up and activity

/// The person's own payment details for friends: a line of text (DuitNow ID, bank account) and their DuitNow QR image,
/// saved from their bank app. Kept on this iPhone and carried in backups.
enum PaymentDetails {
    static let payToKey = "friends.payTo.v1"
    static var qrURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Friends", isDirectory: true).appendingPathComponent("pay-qr.jpg")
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
    /// Whole days since a date, at least 0.
    static func daysSince(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> Int {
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
            let day: String = item.expense.date.formatted(date: .abbreviated, time: .omitted)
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
    static func insight(_ ledger: Ledger, friend key: String, now: Date = Date(), calendar: Calendar = .current) -> FriendInsight {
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
    static func date(after days: Int = 3, now: Date = Date(), calendar: Calendar = .current) -> Date {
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

// MARK: - Official market prices (KPDN PriceCatcher, data.gov.my)

/// One of the everyday items KPDN's PriceCatcher follows across Malaysia.
struct MarketItem: Codable, Identifiable, Equatable {
    let code: Int
    let name: String
    let unit: String
    let group: String
    let category: String
    var id: Int { code }
}

/// The typical (median) price of an item across the shops checked.
struct MarketQuote: Codable, Equatable {
    let cents: Int
    let shops: Int
}

struct MarketSnapshot: Codable, Equatable {
    var fetchedAt: Date
    /// "yyyy-MM-dd" of the latest prices.
    var latestDate: String
    /// Nil for the whole country.
    var state: String?
    var latest: [Int: MarketQuote]
    /// Medians at the end of the month before, for the change.
    var previous: [Int: Int]
    /// The published version (size and date) of the monthly file the prices came from.
    var source: String? = nil
}

/// A shop PriceCatcher checks: a hypermarket, supermarket, wet market or corner shop.
struct MarketShop: Codable, Identifiable, Equatable {
    let code: Int
    let name: String
    let address: String
    let type: String
    let state: String
    let district: String
    var id: Int { code }
}

/// One shop's latest price for an item.
struct ShopQuote: Codable, Equatable, Identifiable {
    let shop: Int
    let cents: Int
    /// "yyyy-MM-dd" the price was checked.
    let date: String
    var id: Int { shop }
}

/// Every checked shop's latest prices in one district, from the last days of PriceCatcher's monthly file.
struct MarketShopSnapshot: Codable, Equatable {
    var fetchedAt: Date
    var state: String
    var district: String
    /// "yyyy-MM-dd" of the newest price.
    var latestDate: String
    /// The district's shops that have prices, by code.
    var shops: [Int: MarketShop]
    /// Each item's shops, cheapest first.
    var prices: [Int: [ShopQuote]]
    /// The published version (size and date) of the monthly file the prices came from.
    var source: String? = nil

    /// The cheapest shops for one item, with the shop's details.
    func cheapest(_ code: Int, limit: Int = 5) -> [ShopQuote] {
        var result: [ShopQuote] = []
        for quote in prices[code] ?? [] where shops[quote.shop] != nil {
            result.append(quote)
            if result.count == limit { break }
        }
        return result
    }
    /// Shops ranked for a list of official items: the most of the list first, then the lowest total for them.
    func baskets(for codes: [Int], limit: Int = 3) -> [ShopBasket] {
        var found: [Int: Int] = [:]
        var totals: [Int: Int] = [:]
        for code in Set(codes) {
            for quote in prices[code] ?? [] {
                found[quote.shop, default: 0] += 1
                totals[quote.shop, default: 0] += quote.cents
            }
        }
        var result: [ShopBasket] = []
        for (code, count) in found {
            guard let shop = shops[code] else { continue }
            result.append(ShopBasket(shop: shop, found: count, total: totals[code] ?? 0))
        }
        result.sort { (a: ShopBasket, b: ShopBasket) -> Bool in
            if a.found != b.found { return a.found > b.found }
            if a.total != b.total { return a.total < b.total }
            return a.shop.code < b.shop.code
        }
        return Array(result.prefix(limit))
    }
}

/// One shop's official prices for a shopping list: how many of the things it has, and what they add up to.
struct ShopBasket: Identifiable, Equatable {
    let shop: MarketShop
    let found: Int
    let total: Int
    var id: Int { shop.code }
}

/// Reads PriceCatcher's public files. The monthly file is sorted by date, so only its last few megabytes are
/// downloaded for the latest prices. Nothing about the person is sent.
enum MarketPrices {
    static let base = "https://storage.data.gov.my/pricecatcher/"
    static let tailBytes = 3_000_000
    /// The end of each monthly file kept on the iPhone: about a week of check dates late in a month.
    static let recentBytes = 12_000_000
    /// Check dates used for prices. KPDN checks most items about weekly, so two days alone missed most of them.
    static let recentDays = 7
    static let stateKey = "prices.marketState.v1"
    /// The district whose shops are compared, within the chosen state.
    static let districtKey = "prices.marketDistrict.v1"
    static let linksKey = "prices.marketLinks.v1"
    static let refreshInterval: TimeInterval = 12 * 3600
    /// How often to ask whether KPDN has published new prices; a question of a few bytes, not a download.
    static let checkInterval: TimeInterval = 3600
    static let states: [String] = ["Johor", "Kedah", "Kelantan", "Melaka", "Negeri Sembilan", "Pahang", "Perak", "Perlis", "Pulau Pinang",
                                   "Sabah", "Sarawak", "Selangor", "Terengganu", "W.P. Kuala Lumpur", "W.P. Labuan", "W.P. Putrajaya"]
    static let groups: [String] = ["BARANGAN SEGAR", "BARANGAN KERING", "BARANGAN BERBUNGKUS", "MINUMAN", "SUSU DAN BARANGAN BAYI",
                                   "PRODUK KEBERSIHAN", "MAKANAN SIAP MASAK", "BARANGAN KEDAI SERBANEKA"]

    /// One CSV line split into fields; a quoted field may hold commas, and "" inside it is a quote.
    static func fields(_ line: Substring) -> [String] {
        var result: [String] = []
        var current = ""
        var quoted = false
        var previousQuote = false
        for character in line {
            if quoted {
                if character == "\"" { quoted = false; previousQuote = true; continue }
                current.append(character)
            } else if character == "\"" {
                if previousQuote { current.append("\"") }
                quoted = true
                previousQuote = false
            } else if character == "," {
                result.append(current)
                current = ""
                previousQuote = false
            } else if character != "\r" {
                current.append(character)
                previousQuote = false
            }
        }
        result.append(current)
        return result
    }
    /// lookup_item.csv: item_code,item,unit,item_group,item_category.
    static func parseItems(_ csv: String) -> [MarketItem] {
        var result: [MarketItem] = []
        for line in csv.split(separator: "\n").dropFirst() {
            let parts: [String] = fields(line)
            guard parts.count >= 5, let code = Int(parts[0]), code > 0 else { continue }
            let name: String = parts[1].trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty else { continue }
            result.append(MarketItem(code: code, name: name, unit: parts[2].trimmingCharacters(in: .whitespaces),
                                     group: parts[3].trimmingCharacters(in: .whitespaces), category: parts[4].trimmingCharacters(in: .whitespaces)))
        }
        return result
    }
    /// lookup_premise.csv: premise_code,premise,address,premise_type,state,district → premise code to state.
    static func parseStates(_ csv: String) -> [Int: String] {
        var result: [Int: String] = [:]
        for line in csv.split(separator: "\n").dropFirst() {
            let parts: [String] = fields(line)
            guard parts.count >= 6, let code = Int(parts[0]) else { continue }
            let state: String = parts[4].trimmingCharacters(in: .whitespaces)
            if !state.isEmpty { result[code] = state }
        }
        return result
    }
    /// lookup_premise.csv: premise_code,premise,address,premise_type,state,district → every shop.
    static func parseShops(_ csv: String) -> [MarketShop] {
        var result: [MarketShop] = []
        for line in csv.split(separator: "\n").dropFirst() {
            let parts: [String] = fields(line)
            guard parts.count >= 6, let code = Int(parts[0]) else { continue }
            let name: String = parts[1].trimmingCharacters(in: .whitespaces)
            let state: String = parts[4].trimmingCharacters(in: .whitespaces)
            let district: String = parts[5].trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty, !state.isEmpty, !district.isEmpty else { continue }
            let address: String = parts[2].trimmingCharacters(in: .whitespaces)
            let type: String = parts[3].trimmingCharacters(in: .whitespaces)
            result.append(MarketShop(code: code, name: name, address: address, type: type, state: state, district: district))
        }
        return result
    }
    /// The districts of a state that have checked shops, A to Z.
    static func districts(in state: String, shops: [MarketShop]) -> [String] {
        var names = Set<String>()
        for shop in shops where shop.state == state { names.insert(shop.district) }
        return names.sorted { (a: String, b: String) -> Bool in a.localizedCaseInsensitiveCompare(b) == .orderedAscending }
    }
    /// Each listed shop's latest price per item, from part of a monthly file (date,premise_code,item_code,price).
    /// The part may start in the middle of a line; that line is skipped.
    static func shopPrices(_ csv: String, shops: Set<Int>) -> (date: String, prices: [Int: [ShopQuote]]) {
        var latest: [Int: [Int: ShopQuote]] = [:]
        var newest: Substring = ""
        for line in csv.split(separator: "\n") {
            let parts = line.split(separator: ",", omittingEmptySubsequences: false)
            guard parts.count == 4, let date = rowDate(parts[0]), let premise = Int(parts[1]), shops.contains(premise) else { continue }
            guard let item = Int(parts[2]), let price = Double(parts[3].trimmingCharacters(in: .whitespacesAndNewlines)), price > 0, price < 100_000 else { continue }
            if date > newest { newest = date }
            let quote = ShopQuote(shop: premise, cents: Int((price * 100).rounded()), date: String(date))
            if let seen = latest[item]?[premise], seen.date > quote.date { continue }
            latest[item, default: [:]][premise] = quote
        }
        var result: [Int: [ShopQuote]] = [:]
        for (item, byShop) in latest {
            let sorted: [ShopQuote] = byShop.values.sorted { (a: ShopQuote, b: ShopQuote) -> Bool in
                if a.cents != b.cents { return a.cents < b.cents }
                return a.shop < b.shop
            }
            result[item] = sorted
        }
        return (date: String(newest), prices: result)
    }
    /// The official item a receipt or list name most likely is, only when the official name starts with one of its
    /// words ("TELUR AYAM" for eggs), so a guess is never a stretch.
    static func bestMatch(for name: String, in items: [MarketItem]) -> MarketItem? {
        guard let top = suggestions(for: name, in: items, limit: 1).first else { return nil }
        var wanted = Set<String>()
        for word in words(name) where word.count >= 3 {
            wanted.insert(word)
            if let malay = translations[word] { for part in words(malay) { wanted.insert(part) } }
        }
        guard let head = words(top.name).first, wanted.contains(head) else { return nil }
        return top
    }
    /// A data row's date, or nil for the header, a cut-off first line, or anything malformed.
    private static func rowDate(_ value: Substring) -> Substring? {
        guard value.count == 10, value.dropFirst(4).first == "-", value.dropFirst(7).first == "-", value.first?.isNumber == true else { return nil }
        return value
    }
    /// The median price of each item over the latest `days` check dates in part of a monthly file (date,premise_code,
    /// item_code,price), each shop counted once at its latest price. KPDN checks most items about weekly, not daily,
    /// so a week of check dates covers nearly every item it follows. The part may start in the middle of a line;
    /// that line is skipped.
    static func medians(_ csv: String, days: Int = 2, states: [Int: String] = [:], state: String? = nil) -> (date: String, quotes: [Int: MarketQuote]) {
        var rows: [(date: Substring, shop: Int, item: Int, cents: Int)] = []
        var dates = Set<Substring>()
        for line in csv.split(separator: "\n") {
            let parts = line.split(separator: ",", omittingEmptySubsequences: false)
            guard parts.count == 4, let date = rowDate(parts[0]), let shop = Int(parts[1]), let item = Int(parts[2]) else { continue }
            guard let price = Double(parts[3].trimmingCharacters(in: .whitespacesAndNewlines)), price > 0, price < 100_000 else { continue }
            if let state, states[shop] != state { continue }
            rows.append((date: date, shop: shop, item: item, cents: Int((price * 100).rounded())))
            dates.insert(date)
        }
        let kept = Set(dates.sorted(by: >).prefix(max(1, days)))
        var latest: [Int: [Int: (date: Substring, cents: Int)]] = [:]
        for row in rows where kept.contains(row.date) {
            if let seen = latest[row.item]?[row.shop], seen.date > row.date { continue }
            latest[row.item, default: [:]][row.shop] = (date: row.date, cents: row.cents)
        }
        var quotes: [Int: MarketQuote] = [:]
        for (item, byShop) in latest {
            var list: [Int] = []
            for entry in byShop.values { list.append(entry.cents) }
            let sorted: [Int] = list.sorted()
            let middle: Int = sorted.count / 2
            let median: Int = sorted.count % 2 == 1 ? sorted[middle] : Int((Double(sorted[middle - 1] + sorted[middle]) / 2).rounded())
            quotes[item] = MarketQuote(cents: median, shops: sorted.count)
        }
        return (date: dates.max().map { String($0) } ?? "", quotes: quotes)
    }
    /// How many check dates part of a monthly file holds.
    static func checkDays(_ csv: String) -> Int {
        var dates = Set<Substring>()
        for line in csv.split(separator: "\n") {
            guard let comma = line.firstIndex(of: ","), let date = rowDate(line[line.startIndex..<comma]) else { continue }
            dates.insert(date)
        }
        return dates.count
    }
    static func monthFile(_ date: Date, calendar: Calendar = .current) -> String {
        "pricecatcher_" + BudgetSnapshot.monthKey(date, calendar: calendar) + ".csv"
    }
    /// English words on receipts and the Malay words PriceCatcher uses.
    static let translations: [String: String] = [
        "egg": "telur", "eggs": "telur", "chicken": "ayam", "rice": "beras", "sugar": "gula", "flour": "tepung", "milk": "susu",
        "bread": "roti", "oil": "minyak", "onion": "bawang", "onions": "bawang", "garlic": "bawang putih", "potato": "kentang",
        "potatoes": "kentang", "cabbage": "kubis", "fish": "ikan", "beef": "daging lembu", "mutton": "kambing", "lamb": "kambing",
        "prawn": "udang", "prawns": "udang", "shrimp": "udang", "salt": "garam", "coffee": "kopi", "tea": "teh", "noodle": "mee",
        "noodles": "mee", "chili": "cili", "chilli": "cili", "banana": "pisang", "apple": "epal", "orange": "oren", "water": "air",
        "soap": "sabun", "detergent": "detergen", "shampoo": "syampu", "toothpaste": "ubat gigi", "diaper": "lampin", "diapers": "lampin",
        "butter": "mentega", "cheese": "keju", "soy": "kicap", "sauce": "sos", "biscuit": "biskut", "biscuits": "biskut",
        "carrot": "lobak merah", "spinach": "bayam", "cucumber": "timun", "lime": "limau", "ginger": "halia", "anchovy": "bilis",
        "anchovies": "bilis", "squid": "sotong", "tofu": "tauhu", "sardine": "sardin", "sardines": "sardin", "condensed": "pekat",
        "evaporated": "sejat", "cooking": "masak", "tomato": "tomato", "papaya": "betik", "watermelon": "tembikai", "coconut": "kelapa",
    ]
    private static func words(_ text: String) -> [String] {
        text.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map { String($0) }
    }
    /// Official items whose names share the most words with a receipt line (English words are looked up in Malay).
    static func suggestions(for name: String, in items: [MarketItem], limit: Int = 8) -> [MarketItem] {
        var wanted = Set<String>()
        for word in words(name) where word.count >= 3 {
            wanted.insert(word)
            if let malay = translations[word] { for part in words(malay) { wanted.insert(part) } }
        }
        guard !wanted.isEmpty else { return [] }
        var scored: [(item: MarketItem, score: Int)] = []
        for item in items {
            let itemWords: [String] = words(item.name)
            let have = Set(itemWords)
            var score = 0
            for word in wanted where have.contains(word) { score += 1 }
            // The first word names the thing itself ("AYAM bersih", "TELUR ayam"), so it counts more.
            if let head = itemWords.first, wanted.contains(head) { score += 2 }
            if score > 0 { scored.append((item: item, score: score)) }
        }
        let sorted = scored.sorted { (a: (item: MarketItem, score: Int), b: (item: MarketItem, score: Int)) -> Bool in
            if a.score != b.score { return a.score > b.score }
            if a.item.name.count != b.item.name.count { return a.item.name.count < b.item.name.count }
            return a.item.code < b.item.code
        }
        var result: [MarketItem] = []
        for entry in sorted.prefix(limit) { result.append(entry.item) }
        return result
    }
    /// What the person paid against the market price; 0.1 is 10% above.
    static func compare(paid: Int, market: Int) -> Double {
        market > 0 ? Double(paid - market) / Double(market) : 0
    }
    /// The official item a tracked item is compared with, by tracked item key.
    static func link(for key: String, defaults: UserDefaults = .standard) -> Int? { links(defaults)[key] }
    static func setLink(_ code: Int?, for key: String, defaults: UserDefaults = .standard) {
        var all: [String: Int] = links(defaults)
        all[key] = code
        if let data = try? JSONEncoder().encode(all) { defaults.set(data, forKey: linksKey) }
    }
    /// Every link, by tracked item key.
    static func allLinks(defaults: UserDefaults = .standard) -> [String: Int] { links(defaults) }
    private static func links(_ defaults: UserDefaults) -> [String: Int] {
        guard let data = defaults.data(forKey: linksKey), let value = try? JSONDecoder().decode([String: Int].self, from: data) else { return [:] }
        return value
    }
}

/// Downloads and caches PriceCatcher data in Application Support/Market: the item list and shop states once a month,
/// the latest prices at most every 12 hours.
actor MarketPriceStore {
    static let shared = MarketPriceStore()
    enum Failure: Error { case unavailable }
    private var folder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Market", isDirectory: true)
    }
    private func cached<T: Decodable>(_ name: String, as type: T.Type, maxAge: TimeInterval) -> T? {
        let url: URL = folder.appendingPathComponent(name)
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
              let modified = attributes[.modificationDate] as? Date, Date().timeIntervalSince(modified) < maxAge,
              let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }
    private func store<T: Encodable>(_ value: T, as name: String) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(value) { try? data.write(to: folder.appendingPathComponent(name), options: .atomic) }
    }
    /// A whole small file, or the last `bytes` of a monthly one. Nil when it isn't published yet.
    private func download(_ file: String, tail: Bool, bytes: Int = MarketPrices.tailBytes) async throws -> String? {
        guard let url = URL(string: MarketPrices.base + file) else { return nil }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 45)
        if tail { request.setValue("bytes=-\(bytes)", forHTTPHeaderField: "Range") }
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw Failure.unavailable }
        if http.statusCode == 403 || http.statusCode == 404 { return nil }
        guard http.statusCode == 200 || http.statusCode == 206 else { throw Failure.unavailable }
        return String(decoding: data, as: UTF8.self)
    }
    func items() async throws -> [MarketItem] {
        if let saved = cached("items.json", as: [MarketItem].self, maxAge: 30 * 86_400), !saved.isEmpty { return saved }
        guard let csv = try await download("lookup_item.csv", tail: false) else { throw Failure.unavailable }
        let parsed: [MarketItem] = MarketPrices.parseItems(csv)
        guard !parsed.isEmpty else { throw Failure.unavailable }
        store(parsed, as: "items.json")
        return parsed
    }
    private func premiseStates() async throws -> [Int: String] {
        if let saved = cached("states.json", as: [Int: String].self, maxAge: 30 * 86_400), !saved.isEmpty { return saved }
        guard let csv = try await download("lookup_premise.csv", tail: false) else { throw Failure.unavailable }
        let parsed: [Int: String] = MarketPrices.parseStates(csv)
        store(parsed, as: "states.json")
        return parsed
    }
    /// The published version of a monthly file (its size and date), to tell whether new prices are out without
    /// downloading them. Nil when it can't be told.
    private func version(_ file: String) async -> String? {
        guard let url = URL(string: MarketPrices.base + file) else { return nil }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.httpMethod = "HEAD"
        let result = try? await URLSession.shared.data(for: request)
        guard let http = result?.1 as? HTTPURLResponse, http.statusCode == 200 else { return nil }
        let size: String = http.value(forHTTPHeaderField: "Content-Length") ?? ""
        let modified: String = http.value(forHTTPHeaderField: "Last-Modified") ?? http.value(forHTTPHeaderField: "ETag") ?? ""
        guard !size.isEmpty || !modified.isEmpty else { return nil }
        return size + "|" + modified
    }
    /// Whether saved prices can stand: KPDN hasn't published anything since, or it can't be told and they're recent.
    private func stillCurrent(source: String?, fetchedAt: Date, published: String?) -> Bool {
        if let published { return source == published }
        return Date().timeIntervalSince(fetchedAt) < MarketPrices.refreshInterval
    }
    /// Keeps the prices the person follows current each time the app opens: their state's typical prices and their
    /// district's shops. Only when they use market prices; a quick check unless KPDN has published new prices.
    func refreshFollowed() async {
        let defaults = UserDefaults.standard
        let state: String = defaults.string(forKey: MarketPrices.stateKey) ?? ""
        let district: String = defaults.string(forKey: MarketPrices.districtKey) ?? ""
        let linked: Bool = defaults.data(forKey: MarketPrices.linksKey) != nil
        guard linked || !state.isEmpty else { return }
        _ = try? await snapshot(state: state.isEmpty ? nil : state)
        guard !state.isEmpty, !district.isEmpty else { return }
        _ = try? await nearby(state: state, district: district)
    }
    /// Every checked shop with its district, once a month.
    func shops() async throws -> [MarketShop] {
        if let saved = cached("shops.json", as: [MarketShop].self, maxAge: 30 * 86_400), !saved.isEmpty { return saved }
        guard let csv = try await download("lookup_premise.csv", tail: false) else { throw Failure.unavailable }
        let parsed: [MarketShop] = MarketPrices.parseShops(csv)
        guard !parsed.isEmpty else { throw Failure.unavailable }
        store(parsed, as: "shops.json")
        return parsed
    }
    private func nearbyName(_ state: String, _ district: String) -> String {
        let key: String = state + "-" + district
        return "nearby-" + key.replacingOccurrences(of: " ", with: "_").replacingOccurrences(of: "/", with: "_") + ".json"
    }
    /// The last shop prices downloaded for a district, up to two weeks old, without going online.
    func savedNearby(state: String, district: String) -> MarketShopSnapshot? {
        cached(nearbyName(state, district), as: MarketShopSnapshot.self, maxAge: 14 * 86_400)
    }
    /// Part of a file, whether it really is a part (206), and the whole file's size. Nil when it isn't published yet.
    private func fetch(_ file: String, range: String) async throws -> (data: Data, partial: Bool, total: Int?)? {
        guard let url = URL(string: MarketPrices.base + file) else { return nil }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 60)
        request.setValue(range, forHTTPHeaderField: "Range")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw Failure.unavailable }
        if http.statusCode == 403 || http.statusCode == 404 || http.statusCode == 416 { return nil }
        guard http.statusCode == 200 || http.statusCode == 206 else { throw Failure.unavailable }
        if http.statusCode == 200 { return (data: data, partial: false, total: data.count) }
        var total: Int?
        if let header = http.value(forHTTPHeaderField: "Content-Range"), let slash = header.lastIndex(of: "/") {
            total = Int(header[header.index(after: slash)...])
        }
        return (data: data, partial: true, total: total)
    }
    private func contentLength(_ file: String) async -> Int? {
        guard let value = await version(file), let bar = value.firstIndex(of: "|") else { return nil }
        return Int(value[..<bar])
    }
    private func keepTail(_ data: Data, total: Int, textURL: URL, sizeURL: URL) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? data.write(to: textURL, options: .atomic)
        try? String(total).write(to: sizeURL, atomically: true, encoding: .utf8)
    }
    /// The end of a monthly file, kept on this iPhone and topped up with only the rows added since: the file grows by
    /// a day or so of prices at a time, so a refresh downloads about that much. Nil when it isn't published yet.
    private func monthTail(_ file: String) async throws -> String? {
        let textURL: URL = folder.appendingPathComponent("tail-" + file)
        let sizeURL: URL = folder.appendingPathComponent("tail-" + file + ".size")
        let published: Int? = await contentLength(file)
        let had: Int = Int((try? String(contentsOf: sizeURL, encoding: .utf8)) ?? "") ?? 0
        let saved: Data? = had > 0 ? (try? Data(contentsOf: textURL)) : nil
        if let saved, let published, published == had {
            return String(decoding: saved, as: UTF8.self)
        }
        if let saved, let published, published > had, published - had < MarketPrices.recentBytes,
           let added = try await fetch(file, range: "bytes=\(had)-") {
            var data: Data = added.partial ? saved + added.data : added.data
            if data.count > MarketPrices.recentBytes { data = Data(data.suffix(MarketPrices.recentBytes)) }
            let total: Int = added.partial ? had + added.data.count : (added.total ?? published)
            keepTail(data, total: total, textURL: textURL, sizeURL: sizeURL)
            return String(decoding: data, as: UTF8.self)
        }
        guard let fresh = try await fetch(file, range: "bytes=-\(MarketPrices.recentBytes)") else { return nil }
        keepTail(fresh.data, total: fresh.total ?? published ?? 0, textURL: textURL, sizeURL: sizeURL)
        return String(decoding: fresh.data, as: UTF8.self)
    }
    /// Keeps only this month's and last month's file ends.
    private func removeOldTails(keeping files: Set<String>) {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { return }
        for name in names where name.hasPrefix("tail-") {
            var file: String = String(name.dropFirst(5))
            if file.hasSuffix(".size") { file = String(file.dropLast(5)) }
            if !files.contains(file) { try? FileManager.default.removeItem(at: folder.appendingPathComponent(name)) }
        }
    }
    private func previousMonthFile() -> String {
        let calendar = Calendar.current
        let before: Date = calendar.date(byAdding: .month, value: -1, to: Date()) ?? Date()
        return MarketPrices.monthFile(before, calendar: calendar)
    }
    /// About the last week of check dates: this month's rows, with the end of last month in front while this month
    /// is still short. Both are kept on the iPhone and topped up, so a refresh downloads only what's new.
    private func recentRows() async throws -> String? {
        let currentFile: String = MarketPrices.monthFile(Date(), calendar: .current)
        let previousFile: String = previousMonthFile()
        removeOldTails(keeping: [currentFile, previousFile])
        let current: String? = try await monthTail(currentFile)
        if let current, MarketPrices.checkDays(current) >= MarketPrices.recentDays { return current }
        let previous: String? = try await monthTail(previousFile)
        if current == nil && previous == nil { return nil }
        return (previous ?? "") + "\n" + (current ?? "")
    }
    /// Each checked shop's latest prices in a district, over about the last week of check dates.
    func nearby(state: String, district: String, force: Bool = false) async throws -> MarketShopSnapshot {
        let name: String = nearbyName(state, district)
        if !force, let saved = cached(name, as: MarketShopSnapshot.self, maxAge: MarketPrices.checkInterval) { return saved }
        let published: String? = await version(MarketPrices.monthFile(Date(), calendar: .current))
        if !force, var saved = cached(name, as: MarketShopSnapshot.self, maxAge: 14 * 86_400),
           stillCurrent(source: saved.source, fetchedAt: saved.fetchedAt, published: published) {
            // Nothing new from KPDN: keep these prices and check again later. Only a real answer resets the clock.
            if published != nil {
                saved.fetchedAt = Date()
                store(saved, as: name)
            }
            return saved
        }
        let all: [MarketShop] = try await shops()
        var local: [Int: MarketShop] = [:]
        for shop in all where shop.state == state && shop.district == district { local[shop.code] = shop }
        guard !local.isEmpty else { throw Failure.unavailable }
        guard let rows = try await recentRows() else { throw Failure.unavailable }
        let found = MarketPrices.shopPrices(rows, shops: Set(local.keys))
        guard !found.prices.isEmpty else { throw Failure.unavailable }
        var seen: [Int: MarketShop] = [:]
        for list in found.prices.values {
            for quote in list { seen[quote.shop] = local[quote.shop] }
        }
        let snapshot = MarketShopSnapshot(fetchedAt: Date(), state: state, district: district, latestDate: found.date, shops: seen, prices: found.prices, source: published)
        store(snapshot, as: name)
        return snapshot
    }
    private func snapshotName(_ state: String?) -> String {
        "snapshot-" + (state ?? "all").replacingOccurrences(of: " ", with: "_").replacingOccurrences(of: "/", with: "_") + ".json"
    }
    /// The last prices downloaded, up to two weeks old, without going online.
    func saved(state: String?) -> MarketSnapshot? {
        cached(snapshotName(state), as: MarketSnapshot.self, maxAge: 14 * 86_400)
    }
    /// Each item's typical price over about the last week of check dates, against the end of last month.
    func snapshot(state: String?, force: Bool = false) async throws -> MarketSnapshot {
        let name: String = snapshotName(state)
        if !force, let saved = cached(name, as: MarketSnapshot.self, maxAge: MarketPrices.checkInterval) { return saved }
        let published: String? = await version(MarketPrices.monthFile(Date(), calendar: .current))
        if !force, var saved = cached(name, as: MarketSnapshot.self, maxAge: 14 * 86_400),
           stillCurrent(source: saved.source, fetchedAt: saved.fetchedAt, published: published) {
            // Nothing new from KPDN: keep these prices and check again later. Only a real answer resets the clock.
            if published != nil {
                saved.fetchedAt = Date()
                store(saved, as: name)
            }
            return saved
        }
        let states: [Int: String] = state == nil ? [:] : try await premiseStates()
        guard let rows = try await recentRows() else { throw Failure.unavailable }
        let latest = MarketPrices.medians(rows, days: MarketPrices.recentDays, states: states, state: state)
        guard latest.quotes.count >= 20 else { throw Failure.unavailable }
        var previous: [Int: Int] = [:]
        if let ended = try? await monthTail(previousMonthFile()) {
            for (item, quote) in MarketPrices.medians(ended, days: MarketPrices.recentDays, states: states, state: state).quotes { previous[item] = quote.cents }
        }
        let snapshot = MarketSnapshot(fetchedAt: Date(), latestDate: latest.date, state: state, latest: latest.quotes, previous: previous, source: published)
        store(snapshot, as: name)
        return snapshot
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
        return entry.recurringKey == nil && entry.tripID == nil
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
                     calendar: Calendar = .current) -> [UsualPayment] {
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

// MARK: - Price alerts

/// Something worth knowing about an item's price: it went up since last time, another shop sells it for less, or
/// the official market price is lower.
struct PriceAlert: Identifiable, Equatable {
    enum Kind: String {
        case dearer, elsewhere, market
    }
    let kind: Kind
    let item: TrackedItem
    /// What the latest price is compared with: the price before it, another shop's average, or the market price.
    let reference: Int
    /// The cheaper shop, for `elsewhere`.
    var shop: String = ""
    /// How much dearer the latest price is than the reference; 0.1 is 10%.
    let change: Double
    /// Includes the latest purchase, so a dismissed alert returns with the next price.
    var id: String { kind.rawValue + "|" + item.key + "|" + String(Int(item.lastDate.timeIntervalSince1970)) }
}

enum PriceAlerts {
    static let seenKey = "prices.alertsSeen.v1"
    /// Another shop or the market must be at least this much cheaper.
    static let gapThreshold = 0.10
    /// Only items bought in the last two months.
    static let recentDays = 60

    static func parse(_ stored: String) -> Set<String> {
        var result = Set<String>()
        for part in stored.split(separator: ",") { result.insert(String(part)) }
        return result
    }
    /// The seen list with one more ID, keeping the last 300.
    static func adding(_ id: String, to stored: String) -> String {
        var parts: [String] = stored.split(separator: ",").map { String($0) }
        guard !parts.contains(id) else { return stored }
        parts.append(id)
        return parts.suffix(300).joined(separator: ",")
    }
    /// One alert per item at most: a rise first, then a cheaper shop, then a lower market price. Biggest gap first.
    /// `market` is the latest official price by item code; `links` the official item each tracked item is compared with.
    static func make(_ items: [TrackedItem], market: [Int: Int] = [:], links: [String: Int] = [:], seen: Set<String> = [],
                     now: Date = Date(), calendar: Calendar = .current) -> [PriceAlert] {
        let since: Date = calendar.date(byAdding: .day, value: -recentDays, to: now) ?? now
        var result: [PriceAlert] = []
        for item in items where item.lastDate >= since && item.latest > 0 {
            var alert: PriceAlert?
            if let previous = item.previous, previous > 0, let change = item.recentChange, change >= PriceTracker.riseThreshold {
                alert = PriceAlert(kind: .dearer, item: item, reference: previous, change: change)
            }
            if alert == nil {
                for price in item.shopPrices where price.shop != item.lastShop && price.cents > 0 {
                    let change: Double = Double(item.latest - price.cents) / Double(price.cents)
                    if change >= gapThreshold { alert = PriceAlert(kind: .elsewhere, item: item, reference: price.cents, shop: price.shop, change: change) }
                    break
                }
            }
            if alert == nil, let code = links[item.key], let official = market[code], official > 0 {
                let change: Double = MarketPrices.compare(paid: item.latest, market: official)
                if change >= gapThreshold { alert = PriceAlert(kind: .market, item: item, reference: official, change: change) }
            }
            if let alert, !seen.contains(alert.id) { result.append(alert) }
        }
        return result.sorted { (a: PriceAlert, b: PriceAlert) -> Bool in
            if a.change != b.change { return a.change > b.change }
            return a.id < b.id
        }
    }
    /// Names of the receipt's items that cost more than the last time they were seen.
    static func dearer(in check: PriceCheck, comparedWith ledger: Ledger) -> [String] {
        if MealsOut.isMeal(check) { return [] }
        var latest: [String: Int] = [:]
        for item in PriceTracker.items(ledger, minimumDays: 1) { latest[item.key] = item.latest }
        var names: [String] = []
        for line in check.items {
            let key: String = TaxRelief.words(line.name).joined(separator: " ")
            guard let before = latest[key], before > 0 else { continue }
            let change: Double = Double(line.unitCents - before) / Double(before)
            if change >= PriceTracker.riseThreshold { names.append(line.name) }
        }
        return names
    }
}

// MARK: - Shopping list

/// Something to buy next time. Kept in the ledger so it's backed up.
struct ShoppingItem: Codable, Identifiable, Equatable {
    var id = UUID().uuidString
    var name: String
    var done: Bool = false
    var added: Date = Date()
    /// Matches price tracker keys.
    var key: String { TaxRelief.words(name).joined(separator: " ") }
    func validate() throws {
        let label: String = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !label.isEmpty, label.count <= 200 else {
            throw reviewError("请填写要买的东西。", "Enter what to buy.", "Isi apa yang hendak dibeli.")
        }
    }
}

/// One thing on the list with where it was cheapest before.
struct ShoppingLine: Identifiable, Equatable {
    let item: ShoppingItem
    /// The tracked item it was matched with, by name.
    let match: TrackedItem?
    /// The cheapest shop by average price, and the next cheapest.
    let best: ShopPrice?
    let next: ShopPrice?
    var id: String { item.id }
    /// Buying at the cheapest shop rather than the next cheapest.
    var saving: Int {
        guard let best, let next else { return 0 }
        return max(0, next.cents - best.cents)
    }
}

/// The shops to visit, each with what's cheapest there.
struct ShoppingStop: Identifiable, Equatable {
    let shop: String
    let lines: [ShoppingLine]
    var id: String { shop }
    var total: Int {
        var sum = 0
        for line in lines { sum += line.best?.cents ?? 0 }
        return sum
    }
}

struct ShoppingPlan: Equatable {
    let stops: [ShoppingStop]
    /// Never seen on a receipt, so there's no price yet.
    let unpriced: [ShoppingLine]
    let done: [ShoppingItem]
    var total: Int {
        var sum = 0
        for stop in stops { sum += stop.total }
        return sum
    }
    var saving: Int {
        var sum = 0
        for stop in stops {
            for line in stop.lines { sum += line.saving }
        }
        return sum
    }
    var remaining: Int {
        var count: Int = unpriced.count
        for stop in stops { count += stop.lines.count }
        return count
    }
    /// The tracked item for a list entry: the same name, or else the most recent one whose name has every word.
    static func match(_ item: ShoppingItem, in items: [TrackedItem]) -> TrackedItem? {
        let key: String = item.key
        guard !key.isEmpty else { return nil }
        if let exact = items.first(where: { $0.key == key }) { return exact }
        let wanted: [String] = key.split(separator: " ").map { String($0) }
        var best: TrackedItem?
        for candidate in items {
            let have = Set(candidate.key.split(separator: " ").map { String($0) })
            var all = true
            for word in wanted where !have.contains(word) { all = false; break }
            if all && candidate.lastDate > (best?.lastDate ?? .distantPast) { best = candidate }
        }
        return best
    }
    init(_ list: [ShoppingItem], items: [TrackedItem]) {
        var byShop: [String: [ShoppingLine]] = [:]
        var unpriced: [ShoppingLine] = []
        var done: [ShoppingItem] = []
        for item in list.sorted(by: { (a: ShoppingItem, b: ShoppingItem) -> Bool in a.added < b.added }) {
            if item.done { done.append(item); continue }
            let match: TrackedItem? = Self.match(item, in: items)
            let prices: [ShopPrice] = match?.shopPrices ?? []
            let line = ShoppingLine(item: item, match: match, best: prices.first, next: prices.count > 1 ? prices[1] : nil)
            if let shop = line.best?.shop { byShop[shop, default: []].append(line) } else { unpriced.append(line) }
        }
        var stops: [ShoppingStop] = []
        for (shop, lines) in byShop { stops.append(ShoppingStop(shop: shop, lines: lines)) }
        self.stops = stops.sorted { (a: ShoppingStop, b: ShoppingStop) -> Bool in
            if a.lines.count != b.lines.count { return a.lines.count > b.lines.count }
            return a.shop.localizedCaseInsensitiveCompare(b.shop) == .orderedAscending
        }
        self.unpriced = unpriced
        self.done = done
    }
}

extension Ledger {
    /// Adds an item unless the same thing is already waiting on the list.
    mutating func addShoppingItem(_ name: String, now: Date = Date()) throws {
        let item = ShoppingItem(name: name.trimmingCharacters(in: .whitespacesAndNewlines), added: now)
        try item.validate()
        guard !shoppingList.contains(where: { !$0.done && $0.key == item.key && !item.key.isEmpty }) else { return }
        guard shoppingList.count < 500 else {
            throw reviewError("购物清单太长了，请先清除已买的。", "The shopping list is full. Clear what you've bought first.", "Senarai beli-belah penuh. Kosongkan yang sudah dibeli dahulu.")
        }
        shoppingList.append(item)
    }
    mutating func setShoppingItem(_ id: String, done: Bool) {
        guard let index = shoppingList.firstIndex(where: { $0.id == id }) else { return }
        shoppingList[index].done = done
    }
    mutating func deleteShoppingItem(_ id: String) {
        shoppingList.removeAll { $0.id == id }
    }
    mutating func clearDoneShopping() {
        shoppingList.removeAll { $0.done }
    }
}

// MARK: - Cheaper nearby

/// Something on the shopping list that's clearly cheaper at a checked shop nearby: against what was last paid when
/// the item is linked to its official one, or else against the district's typical price.
struct NearbyDeal: Identifiable, Equatable {
    let name: String
    let shop: MarketShop
    let quote: ShopQuote
    /// What it's compared with.
    let usual: Int
    /// The comparison is what was last paid, not the district's typical price.
    let fromPaid: Bool
    var saving: Int { usual - quote.cents }
    var id: String { name }
}

/// Finds the shopping list's clear savings nearby from KPDN PriceCatcher's shop prices, and once a week (Saturday at
/// 9:00) sends one notification about them. Worked out on the iPhone each time the app opens.
enum NearbyDeals {
    static let enabledKey = "prices.nearbyAlerts.v1"
    static let identifier = "yueji.prices.nearby"
    /// Worth a nudge: at least RM0.50 and 10% less.
    static let minimumSaving = 50
    static let minimumShare = 0.10

    /// What's still to buy: each name, the official item linked on its price page, and the last price paid for it.
    static func needs(list: [ShoppingItem], items: [TrackedItem], links: [String: Int]) -> (names: [String], linked: [String: Int], paid: [String: Int]) {
        var names: [String] = []
        var linked: [String: Int] = [:]
        var paid: [String: Int] = [:]
        var seen = Set<String>()
        for entry in list where !entry.done {
            let key: String = entry.key
            guard !key.isEmpty, !seen.contains(key) else { continue }
            seen.insert(key)
            names.append(entry.name)
            guard let tracked = ShoppingPlan.match(entry, in: items), let code = links[tracked.key] else { continue }
            linked[entry.name] = code
            if tracked.latest > 0 { paid[entry.name] = tracked.latest }
        }
        return (names: names, linked: linked, paid: paid)
    }

    /// The clear savings, largest first. A linked item is compared with what was last paid; any other name is matched
    /// with an official item by name and compared with the district's typical (middle) price, from three shops or more.
    static func find(names: [String], linked: [String: Int], paid: [String: Int], market: [MarketItem], snapshot: MarketShopSnapshot) -> [NearbyDeal] {
        var result: [NearbyDeal] = []
        for name in names {
            let code: Int?
            if let link = linked[name] { code = link } else { code = MarketPrices.bestMatch(for: name, in: market)?.code }
            guard let code, let best = snapshot.cheapest(code, limit: 1).first, let shop = snapshot.shops[best.shop] else { continue }
            let usual: Int
            let fromPaid: Bool
            if linked[name] != nil, let last = paid[name], last > 0 {
                usual = last
                fromPaid = true
            } else {
                var quotes: [ShopQuote] = []
                for quote in snapshot.prices[code] ?? [] where snapshot.shops[quote.shop] != nil { quotes.append(quote) }
                guard quotes.count >= 3 else { continue }
                usual = quotes[quotes.count / 2].cents
                fromPaid = false
            }
            let saving: Int = usual - best.cents
            guard saving >= minimumSaving, Double(saving) >= Double(usual) * minimumShare else { continue }
            result.append(NearbyDeal(name: name, shop: shop, quote: best, usual: usual, fromPaid: fromPaid))
        }
        return result.sorted { (a: NearbyDeal, b: NearbyDeal) -> Bool in
            if a.saving != b.saving { return a.saving > b.saving }
            return a.name < b.name
        }
    }

    /// "Eggs: RM1.20 less at Lotus's Kepong (RM9.80). 2 more things on your list are cheaper nearby."
    static func message(_ deals: [NearbyDeal]) -> String {
        guard let first = deals.first else { return "" }
        let name: String = first.name
        let shop: String = first.shop.name.capitalized(with: Locale(identifier: "ms_MY"))
        let saving: String = money(first.saving)
        let price: String = money(first.quote.cents)
        var text: String = tr("\(name)：在 \(shop) 便宜 \(saving)（\(price)）。", LocalizedPhrase("\(name): \(saving) less at \(shop) (\(price))."), "\(name): \(saving) kurang di \(shop) (\(price)).")
        let more: Int = deals.count - 1
        if more > 0 {
            text += " " + tr("清单上还有 \(more) 样在附近更便宜。", LocalizedPhrase("\(more) more things on your list are cheaper nearby."), "\(more) lagi barang dalam senarai lebih murah berdekatan.")
        }
        return text
    }

    /// The next Saturday at 9:00 after a moment.
    static func nextAlert(after now: Date, calendar: Calendar = .current) -> Date? {
        calendar.nextDate(after: now, matching: DateComponents(hour: 9, minute: 0, weekday: 7), matchingPolicy: .nextTime)
    }

    /// Replaces the coming Saturday's notification with this week's savings, or removes it when there are none, the
    /// alert is off, no area is chosen, or notifications aren't allowed. Never asks for permission itself.
    static func sync(_ ledger: Ledger, now: Date = Date()) async {
        let center = UNUserNotificationCenter.current()
        let defaults = UserDefaults.standard
        let enabled: Bool = defaults.object(forKey: enabledKey) as? Bool ?? true
        let state: String = defaults.string(forKey: MarketPrices.stateKey) ?? ""
        let district: String = defaults.string(forKey: MarketPrices.districtKey) ?? ""
        let waiting: Bool = ledger.shoppingList.contains { !$0.done }
        guard enabled, waiting, !state.isEmpty, !district.isEmpty else {
            center.removePendingNotificationRequests(withIdentifiers: [identifier])
            return
        }
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else { return }
        guard let snapshot = await MarketPriceStore.shared.savedNearby(state: state, district: district),
              let market = try? await MarketPriceStore.shared.items() else { return }
        let wanted = needs(list: ledger.shoppingList, items: PriceTracker.items(ledger, minimumDays: 1), links: MarketPrices.allLinks())
        let deals: [NearbyDeal] = find(names: wanted.names, linked: wanted.linked, paid: wanted.paid, market: market, snapshot: snapshot)
        center.removePendingNotificationRequests(withIdentifiers: [identifier])
        guard !deals.isEmpty, let fire = nextAlert(after: now) else { return }
        let content = UNMutableNotificationContent()
        content.title = tr("月记 · 附近更便宜", "YueJi · Cheaper nearby", "YueJi · Lebih murah berdekatan")
        content.body = message(deals)
        content.sound = .default
        // Opens the shopping list.
        content.userInfo = ["recordID": "list", "recordKind": "shopping"]
        let parts: DateComponents = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: fire)
        try? await center.add(UNNotificationRequest(identifier: identifier, content: content,
                                                    trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)))
    }
}

// MARK: - Open Prices (Open Food Facts)

/// A price a shopper shared on Open Prices, the open database of shop prices run by Open Food Facts (ODbL).
struct OpenPrice: Codable, Identifiable, Equatable {
    let id: Int
    let name: String
    let cents: Int
    /// "yyyy-MM-dd".
    let date: String
    let shop: String
    let city: String
    let discounted: Bool
    /// The product's barcode, when the price was shared for one.
    var code: String? = nil
}

/// Reads Open Prices' prices in ringgit and matches them with tracked items by name.
enum OpenPrices {
    static let source = "https://prices.openfoodfacts.org/api/v1/prices"
    /// One page of the API's answer: the prices with a product name, and how many pages there are. A price without a
    /// name takes `fallbackName` (the scanned product's, when asking for one barcode).
    static func parse(_ data: Data, fallbackName: String = "") -> (prices: [OpenPrice], pages: Int) {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return (prices: [], pages: 0) }
        let pages: Int = root["pages"] as? Int ?? 1
        var result: [OpenPrice] = []
        for case let entry as [String: Any] in root["items"] as? [Any] ?? [] {
            guard let id = entry["id"] as? Int, let price = entry["price"] as? Double, price > 0, price < 100_000 else { continue }
            let product: [String: Any]? = entry["product"] as? [String: Any]
            let named: String = (product?["product_name"] as? String) ?? (entry["product_name"] as? String) ?? ""
            let trimmed: String = named.trimmingCharacters(in: .whitespacesAndNewlines)
            let name: String = trimmed.isEmpty ? fallbackName : trimmed
            guard !name.isEmpty else { continue }
            let code: String? = (entry["product_code"] as? String) ?? (product?["code"] as? String)
            let location: [String: Any]? = entry["location"] as? [String: Any]
            let shop: String = (location?["osm_name"] as? String) ?? ""
            let city: String = (location?["osm_address_city"] as? String) ?? ""
            let date: String = (entry["date"] as? String) ?? ""
            let discounted: Bool = (entry["price_is_discounted"] as? Bool) ?? false
            result.append(OpenPrice(id: id, name: name, cents: Int((price * 100).rounded()), date: date, shop: shop, city: city, discounted: discounted, code: code))
        }
        return (prices: result, pages: pages)
    }
    /// Shared prices whose names have most of the item's words ("Milo 1kg" needs Milo, not just any 1kg).
    static func matches(for name: String, in prices: [OpenPrice], limit: Int = 5) -> [OpenPrice] {
        var wanted = Set<String>()
        for word in TaxRelief.words(name) where word.count >= 3 { wanted.insert(word) }
        guard !wanted.isEmpty else { return [] }
        let needed: Int = max(1, (wanted.count + 1) / 2)
        var scored: [(price: OpenPrice, score: Int)] = []
        for price in prices {
            let have = Set(TaxRelief.words(price.name))
            var score: Int = 0
            for word in wanted where have.contains(word) { score += 1 }
            if score >= needed { scored.append((price: price, score: score)) }
        }
        scored.sort { (a: (price: OpenPrice, score: Int), b: (price: OpenPrice, score: Int)) -> Bool in
            if a.score != b.score { return a.score > b.score }
            if a.price.date != b.price.date { return a.price.date > b.price.date }
            return a.price.id < b.price.id
        }
        var result: [OpenPrice] = []
        for entry in scored.prefix(limit) { result.append(entry.price) }
        return result
    }
}

/// Keeps Open Prices' prices in ringgit on the iPhone, refreshed at most twice a day. Nothing about the person is sent.
actor OpenPricesStore {
    static let shared = OpenPricesStore()
    enum Failure: Error { case unavailable }
    private var file: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Market", isDirectory: true).appendingPathComponent("open-prices.json")
    }
    private func age() -> TimeInterval? {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: file.path),
              let modified = attributes[.modificationDate] as? Date else { return nil }
        return Date().timeIntervalSince(modified)
    }
    /// The last prices downloaded, without going online.
    func saved() -> [OpenPrice] {
        guard let data = try? Data(contentsOf: file), let prices = try? JSONDecoder().decode([OpenPrice].self, from: data) else { return [] }
        return prices
    }
    func prices(force: Bool = false) async throws -> [OpenPrice] {
        if !force, let age = age(), age < 12 * 3600 { return saved() }
        var all: [OpenPrice] = []
        var page: Int = 1
        while page <= 10 {
            guard let url = URL(string: OpenPrices.source + "?currency=MYR&size=100&order_by=-date&page=" + String(page)) else { break }
            var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
            request.setValue("YueJi-iOS/1.0", forHTTPHeaderField: "User-Agent")
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { throw Failure.unavailable }
            let parsed = OpenPrices.parse(data)
            all += parsed.prices
            if page >= parsed.pages { break }
            page += 1
        }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(all) { try? data.write(to: file, options: .atomic) }
        return all
    }
}

// MARK: - Product barcodes

/// A product found by its barcode: its name, brand and size from Open Food Facts, or a name typed for it.
struct ScannedProduct: Codable, Equatable {
    let code: String
    let name: String
    let brand: String
    let quantity: String
    /// The name with its brand and size when they aren't already in it: "Nestlé Milo Activ-Go 1 kg".
    var title: String {
        let lower: String = name.lowercased()
        let compact: String = lower.replacingOccurrences(of: " ", with: "")
        var parts: [String] = []
        if !brand.isEmpty && !lower.contains(brand.lowercased()) { parts.append(brand) }
        if !name.isEmpty { parts.append(name) }
        let size: String = quantity.lowercased()
        if !size.isEmpty && !lower.contains(size) && !compact.contains(size.replacingOccurrences(of: " ", with: "")) { parts.append(quantity) }
        return parts.joined(separator: " ")
    }
}

/// Product barcodes (EAN-13, EAN-8, UPC-A and GTIN-14) and Open Food Facts' answer about one.
enum ProductBarcode {
    /// The barcode's digits when they make a real product code (the check digit agrees), with UPC-A written as
    /// EAN-13 the way Open Food Facts keeps it. Nil for anything else.
    static func normalized(_ text: String) -> String? {
        let digits = String(text.filter { $0.isASCII && $0.isNumber })
        guard [8, 12, 13, 14].contains(digits.count) else { return nil }
        let values: [Int] = digits.compactMap { $0.wholeNumberValue }
        guard let check = values.last else { return nil }
        var sum = 0
        for (offset, value) in values.dropLast().reversed().enumerated() { sum += value * (offset % 2 == 0 ? 3 : 1) }
        guard (10 - sum % 10) % 10 == check else { return nil }
        return digits.count == 12 ? "0" + digits : digits
    }
    static func productURL(_ code: String) -> URL? {
        URL(string: "https://world.openfoodfacts.org/api/v2/product/" + code + "?fields=product_name,product_name_en,product_name_ms,brands,quantity")
    }
    static func pricesURL(_ code: String) -> URL? {
        URL(string: OpenPrices.source + "?product_code=" + code + "&currency=MYR&size=50&order_by=-date")
    }
    /// Open Food Facts' product, or nil when it doesn't know the barcode.
    static func parseProduct(_ data: Data, code: String) -> ScannedProduct? {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let product = root["product"] as? [String: Any] else { return nil }
        if let status = root["status"] as? Int, status != 1 { return nil }
        func text(_ key: String) -> String { ((product[key] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
        let names: [String] = [text("product_name_en"), text("product_name"), text("product_name_ms")]
        let name: String = names.first { !$0.isEmpty } ?? ""
        let brand: String = text("brands").split(separator: ",").first.map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
        guard !name.isEmpty || !brand.isEmpty else { return nil }
        return ScannedProduct(code: code, name: name, brand: brand, quantity: text("quantity"))
    }
    /// The tracked item a product most likely is: the one whose name shares the most words with it, at least two
    /// and most of the item's own words; the latest bought on a tie.
    static func match(_ title: String, in items: [TrackedItem]) -> TrackedItem? {
        let have = Set(TaxRelief.words(title))
        var best: (item: TrackedItem, score: Int)?
        for item in items {
            var wanted = Set<String>()
            for word in TaxRelief.words(item.name) where word.count >= 3 { wanted.insert(word) }
            guard !wanted.isEmpty else { continue }
            var score = 0
            for word in wanted where have.contains(word) { score += 1 }
            guard score >= 2, Double(score) >= Double(wanted.count) * 0.6 else { continue }
            if let current = best {
                if score < current.score || (score == current.score && item.lastDate <= current.item.lastDate) { continue }
            }
            best = (item: item, score: score)
        }
        return best?.item
    }
}

/// Barcodes scanned for tracked items, by item key, so their shared prices match exactly.
enum PriceBarcodes {
    static let key = "prices.barcodes.v1"
    static func all(_ defaults: UserDefaults = .standard) -> [String: String] {
        guard let data = defaults.data(forKey: key), let value = try? JSONDecoder().decode([String: String].self, from: data) else { return [:] }
        return value
    }
    static func code(for itemKey: String, defaults: UserDefaults = .standard) -> String? { all(defaults)[itemKey] }
    static func set(_ code: String?, for itemKey: String, defaults: UserDefaults = .standard) {
        guard !itemKey.isEmpty else { return }
        var stored: [String: String] = all(defaults)
        stored[itemKey] = code
        if let data = try? JSONEncoder().encode(stored) { defaults.set(data, forKey: key) }
    }
    /// The tracked item a barcode was scanned for.
    static func itemKey(for code: String, defaults: UserDefaults = .standard) -> String? {
        var found: String?
        for (item, stored) in all(defaults) where stored == code {
            if found == nil || item < (found ?? "") { found = item }
        }
        return found
    }
}

/// Looks up scanned barcodes: the product on Open Food Facts and its shared prices on Open Prices. Only the barcode is
/// sent. Products are kept on the iPhone, so a second scan of the same thing needs no connection.
actor ProductLookup {
    static let shared = ProductLookup()
    enum Failure: Error { case unavailable }
    private var known: [String: ScannedProduct]?
    private var file: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Market", isDirectory: true).appendingPathComponent("products.json")
    }
    private func products() -> [String: ScannedProduct] {
        if let known { return known }
        let loaded: [String: ScannedProduct] = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode([String: ScannedProduct].self, from: $0) } ?? [:]
        known = loaded
        return loaded
    }
    private func keep(_ product: ScannedProduct) {
        var all: [String: ScannedProduct] = products()
        all[product.code] = product
        known = all
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(all) { try? data.write(to: file, options: .atomic) }
    }
    /// A product already looked up or named on this iPhone.
    func saved(_ code: String) -> ScannedProduct? { products()[code] }
    /// Names a barcode Open Food Facts doesn't know, for next time.
    func name(_ code: String, as name: String) {
        let label: String = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !label.isEmpty else { return }
        keep(ScannedProduct(code: code, name: label, brand: "", quantity: ""))
    }
    /// The product for a barcode; nil when Open Food Facts doesn't know it.
    func product(_ code: String) async throws -> ScannedProduct? {
        if let saved = products()[code] { return saved }
        guard let url = ProductBarcode.productURL(code) else { return nil }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.setValue("YueJi-iOS/1.0", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw Failure.unavailable }
        if http.statusCode == 404 { return nil }
        guard http.statusCode == 200 else { throw Failure.unavailable }
        guard let found = ProductBarcode.parseProduct(data, code: code) else { return nil }
        keep(found)
        return found
    }
    /// Prices shoppers shared in ringgit for exactly this barcode, newest first.
    func prices(_ code: String, name: String) async throws -> [OpenPrice] {
        guard let url = ProductBarcode.pricesURL(code) else { return [] }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.setValue("YueJi-iOS/1.0", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { throw Failure.unavailable }
        return OpenPrices.parse(data, fallbackName: name).prices
    }
}

// MARK: - Price tags

/// One line read off a shelf price tag, with how tall it was printed (a fraction of the photo's height).
struct PriceTagLine: Equatable {
    let text: String
    let height: Double
}

/// A shelf price tag read into a product and its price. The price is the one marked "Now" or "Promo", or else the one
/// printed largest; unit prices ("RM1.29/100g") and old prices ("Was RM15.90") are passed over. The product name comes
/// from the wordy lines near the top.
enum PriceTag {
    private static let amount = try! NSRegularExpression(pattern: #"(?<![\d.,])(\d{1,5}[.,]\d{2})(?!\d)"#)
    /// "2 FOR RM5.00", "3 untuk RM10": a multi-buy, read as the price of one.
    private static let multiBuy = try! NSRegularExpression(pattern: #"(?<!\d)(\d{1,2})\s*(?:for|untuk|@)\s*(?:rm\s*)?(\d{1,5}(?:[.,]\d{2})?)(?![\d.,])"#, options: [.caseInsensitive])
    /// Big print with small cents, read as "RM 12 90".
    private static let splitCents = try! NSRegularExpression(pattern: #"^(?:RM\s*)?(\d{1,4})\s+(\d{2})$"#, options: [.caseInsensitive])
    private static func has(_ text: String, _ pattern: String) -> Bool {
        text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }
    private static func isUnitPrice(_ text: String) -> Bool {
        has(text, #"/\s*\d*\s*(?:g|kg|ml|l|pcs|pc|unit|biji)\b|\bper\b|\bseunit\b|\bsekilo\b|\bunit price\b|\b100\s?(?:g|ml)\b"#)
    }
    private static func isOldPrice(_ text: String) -> Bool {
        has(text, #"\b(?:was|asal|sebelum|normal|usual|rrp|u\.p\.?|harga biasa)\b"#)
    }
    private static func isPromo(_ text: String) -> Bool {
        has(text, #"\b(?:now|promo|promosi|special|istimewa|offer|tawaran|member|ahli|only|hanya)\b"#)
    }
    private static func cents(_ token: String) -> Int? {
        let normal: String = token.replacingOccurrences(of: ",", with: ".")
        guard let value = Double(normal), value > 0, value < 100_000 else { return nil }
        return Int((value * 100).rounded())
    }
    static func parse(_ lines: [PriceTagLine]) -> PriceDraft? {
        var prices: [(cents: Int, height: Double, promo: Bool, old: Bool, line: Int)] = []
        for (index, line) in lines.enumerated() {
            let text: String = line.text
            if isUnitPrice(text) { continue }
            let range = NSRange(text.startIndex..., in: text)
            let promo: Bool = isPromo(text)
            let old: Bool = isOldPrice(text)
            var found: Bool = false
            if let deal = multiBuy.firstMatch(in: text, range: range), let count = Range(deal.range(at: 1), in: text),
               let total = Range(deal.range(at: 2), in: text), let units = Int(text[count]), units > 1,
               let value = cents(String(text[total])) {
                prices.append((cents: (value + units / 2) / units, height: line.height, promo: true, old: false, line: index))
                found = true
            }
            let deal: Bool = found
            for match in amount.matches(in: text, range: range) where !deal {
                guard let token = Range(match.range(at: 1), in: text), let value = cents(String(text[token])) else { continue }
                // "WAS RM25.90 NOW RM21.90" on one line: each price is judged by the words just before it.
                let before: String = String(text[text.startIndex..<token.lowerBound].suffix(14))
                let wasPrice: Bool = isOldPrice(before) || (old && !isPromo(before) && !promo)
                let nowPrice: Bool = isPromo(before) || (promo && !isOldPrice(before) && !old)
                prices.append((cents: value, height: line.height, promo: nowPrice, old: wasPrice, line: index))
                found = true
            }
            let trimmed: String = text.trimmingCharacters(in: .whitespaces)
            if !found, let match = splitCents.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..., in: trimmed)),
               let whole = Range(match.range(at: 1), in: trimmed), let part = Range(match.range(at: 2), in: trimmed),
               let value = cents(String(trimmed[whole]) + "." + String(trimmed[part])) {
                prices.append((cents: value, height: line.height, promo: promo, old: old, line: index))
            }
        }
        guard !prices.isEmpty else { return nil }
        var pool = prices.filter { $0.promo && !$0.old }
        if pool.isEmpty { pool = prices.filter { !$0.old } }
        if pool.isEmpty { pool = prices }
        var chosen = pool[0]
        for candidate in pool where candidate.height > chosen.height { chosen = candidate }
        var used = Set<Int>()
        for price in prices { used.insert(price.line) }
        var words: [String] = []
        for (index, line) in lines.enumerated() where !used.contains(index) {
            let text: String = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if isUnitPrice(text) || has(text, #"\d{8,}"#) { continue }
            if has(text, #"^(?:rm|harga|price|promo|promosi|save|jimat|offer|tawaran|valid|sah|until|hingga|sku|was|now|member|ahli)\b"#) { continue }
            var letters: Int = 0
            for character in text where character.isLetter { letters += 1 }
            guard letters >= 3 else { continue }
            words.append(text)
            if words.count == 2 { break }
        }
        let name: String = String(words.joined(separator: " ").prefix(80))
        guard !name.isEmpty else { return nil }
        return PriceDraft(name: name, price: Currency.input(chosen.cents, "MYR"))
    }
}
