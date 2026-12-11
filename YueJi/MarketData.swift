import Foundation
import UserNotifications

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
    /// "yyyy-MM-dd" of the item's last check when KPDN didn't check it in the latest week, so its price from the end of
    /// last month is shown instead.
    var carriedFrom: String? = nil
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
        let wanted: Set<String> = wantedWords(name)
        let official: [String] = words(top.name)
        guard let head = official.first, namesItem(official, wanted: wanted) else { return nil }
        if formHeads.contains(head) {
            var shared = 0
            for word in Set(official) where wanted.contains(word) { shared += 1 }
            guard shared >= 2 else { return nil }
        }
        return top
    }
    /// Official names that start with the form a product takes (powder, sauce, milk, oil, soap, cleaner, flour, soy
    /// sauce) need a second word in common, so washing powder is never matched with chilli powder.
    static let formHeads: Set<String> = ["serbuk", "sos", "susu", "minyak", "sabun", "pencuci", "tepung", "kicap"]
    /// Whether the receipt names the item itself: the official name's first word is one of its words. A describing word
    /// counts only with the word after it ("RED BULL"), so "red apple" is not Red Bull.
    private static func namesItem(_ official: [String], wanted: Set<String>) -> Bool {
        guard let head = official.first, wanted.contains(head) else { return false }
        guard describing.contains(head) else { return true }
        return official.count > 1 && wanted.contains(official[1])
    }
    /// Describing words help choose between items but don't name the item on their own.
    static let describing: Set<String> = ["red", "white", "green", "big", "small", "long", "fresh", "sweet", "sweetened", "dried",
                                          "dry", "grade", "local", "imported", "instant", "canned", "baby", "infant"]
    /// A receipt or list name's words of three letters or more, with the Malay words PriceCatcher uses for English ones.
    private static func wantedWords(_ name: String) -> Set<String> {
        var wanted = Set<String>()
        for word in words(name) where word.count >= 3 {
            wanted.insert(word)
            if let malay = translations[word] { for part in words(malay) { wanted.insert(part) } }
        }
        return wanted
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
    static func medians(_ csv: String, days: Int = 2, states: [Int: String] = [:], state: String? = nil) -> (date: String, quotes: [Int: MarketQuote], checked: [Int: String]) {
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
        var checked: [Int: String] = [:]
        for (item, byShop) in latest {
            var list: [Int] = []
            var newest: Substring = ""
            for entry in byShop.values {
                list.append(entry.cents)
                if entry.date > newest { newest = entry.date }
            }
            checked[item] = String(newest)
            let sorted: [Int] = list.sorted()
            let middle: Int = sorted.count / 2
            let median: Int = sorted.count % 2 == 1 ? sorted[middle] : Int((Double(sorted[middle - 1] + sorted[middle]) / 2).rounded())
            quotes[item] = MarketQuote(cents: median, shops: sorted.count)
        }
        return (date: dates.max().map { String($0) } ?? "", quotes: quotes, checked: checked)
    }
    /// Items not checked in the latest week keep their price from the end of last month, marked with the day they were
    /// last checked, instead of vanishing. KPDN checks most items weekly but some only every two or three weeks.
    static func carryOver(_ latest: [Int: MarketQuote], ended: [Int: MarketQuote], checked: [Int: String]) -> [Int: MarketQuote] {
        var result: [Int: MarketQuote] = latest
        for (item, quote) in ended where result[item] == nil {
            result[item] = MarketQuote(cents: quote.cents, shops: quote.shops, carriedFrom: checked[item] ?? "")
        }
        return result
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
        "soap": "sabun", "detergent": "sabun detergen", "shampoo": "syampu", "toothpaste": "ubat gigi", "diaper": "lampin", "diapers": "lampin",
        "butter": "mentega", "cheese": "keju", "soy": "kicap", "sauce": "sos", "biscuit": "biskut", "biscuits": "biskut",
        "carrot": "lobak merah", "spinach": "bayam", "cucumber": "timun", "lime": "limau", "ginger": "halia", "anchovy": "bilis",
        "anchovies": "bilis", "squid": "sotong", "tofu": "tauhu", "sardine": "sardin", "sardines": "sardin", "condensed": "pekat",
        "evaporated": "sejat", "cooking": "masak", "tomato": "tomato", "papaya": "betik", "watermelon": "tembikai", "coconut": "kelapa",
        "powder": "serbuk", "peanut": "kacang tanah", "peanuts": "kacang tanah", "bean": "kacang", "beans": "kacang",
        "dhal": "dal", "lentil": "dal", "lentils": "dal", "deodorant": "deodoran", "vermicelli": "bihun", "beehoon": "bihun",
        "meehoon": "bihun", "creamer": "krimer", "dishwashing": "sabun pencuci", "dishwash": "sabun pencuci",
        "cleaner": "pencuci", "tapioca": "ubi kayu", "cassava": "ubi kayu", "cordial": "kordial", "toothbrush": "berus gigi",
        "brush": "berus", "guava": "jambu", "tamarind": "asam jawa", "mustard": "sawi", "choysum": "sawi", "grape": "anggur",
        "grapes": "anggur", "seasoning": "perencah", "margarine": "marjerin", "head": "kepala", "yoghurt": "yogurt",
        "pepper": "lada", "juice": "jus", "kale": "kailan", "mayonnaise": "mayonis", "mayo": "mayonis", "essence": "esen",
        "bleach": "peluntur", "cube": "kiub", "cubes": "kiub", "stock": "kiub", "eggplant": "terung", "brinjal": "terung",
        "aubergine": "terung", "pineapple": "nenas", "wing": "kepak", "wings": "kepak", "thigh": "paha", "drumstick": "paha",
        "broccoli": "brokoli", "galangal": "lengkuas", "turmeric": "kunyit", "softener": "pelembut", "crab": "ketam",
        "jam": "jem", "breast": "dada", "fresh": "segar", "sweet": "manis", "dried": "kering", "dry": "kering", "red": "merah",
        "white": "putih", "green": "hijau", "long": "panjang", "big": "besar", "small": "kecil", "sweetened": "manis",
        "instant": "segera", "canned": "tin", "mackerel": "kembung", "pomfret": "bawal", "catfish": "keli", "tuna": "tongkol",
        "seabass": "siakap", "barramundi": "siakap", "corn": "jagung", "shallot": "bawang merah", "shallots": "bawang merah",
        "leek": "bawang perai", "spring": "daun bawang", "okra": "bendi", "ladyfinger": "bendi", "dragonfruit": "dragon",
        "ketchup": "sos tomato", "oyster": "tiram", "sunflower": "bunga matahari", "infant": "bayi", "baby": "bayi",
        "formula": "rumusan", "curry": "kari", "washing": "sabun serbuk", "multipurpose": "pelbagai guna", "honey": "madu", "grade": "gred", "local": "tempatan", "imported": "import",
        "wheat": "gandum", "glutinous": "pulut",
    ]
    private static func words(_ text: String) -> [String] {
        text.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map { String($0) }
    }
    /// Official items whose names share the most words with a receipt line (English words are looked up in Malay).
    static func suggestions(for name: String, in items: [MarketItem], limit: Int = 8) -> [MarketItem] {
        let wanted: Set<String> = wantedWords(name)
        guard !wanted.isEmpty else { return [] }
        var scored: [(item: MarketItem, score: Int)] = []
        for item in items {
            let itemWords: [String] = words(item.name)
            let have = Set(itemWords)
            var score = 0
            for word in wanted where have.contains(word) { score += 1 }
            // The first word names the thing itself ("AYAM bersih", "TELUR ayam"), so it counts more.
            if namesItem(itemWords, wanted: wanted) { score += 2 }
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
        var quotes: [Int: MarketQuote] = latest.quotes
        if let ended = try? await monthTail(previousMonthFile()) {
            let before = MarketPrices.medians(ended, days: MarketPrices.recentDays, states: states, state: state)
            for (item, quote) in before.quotes { previous[item] = quote.cents }
            quotes = MarketPrices.carryOver(latest.quotes, ended: before.quotes, checked: before.checked)
        }
        let snapshot = MarketSnapshot(fetchedAt: Date(), latestDate: latest.date, state: state, latest: quotes, previous: previous, source: published)
        store(snapshot, as: name)
        return snapshot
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
