import Foundation
import UserNotifications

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
