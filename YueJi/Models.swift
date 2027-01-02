import Foundation
import CryptoKit

enum LedgerError: LocalizedError {
    case invalid(String)
    var errorDescription: String? { switch self { case .invalid(let text): return localizedError(text) } }
}
let categories = ["餐饮", "交通", "购物", "账单", "娱乐", "其他"]
/// Ringgit for reading: "RM 14,700.00", "−RM 0.50", the minus sign in front as in the entry lists. Thousands are
/// grouped with commas, as Malaysian banks write them; text fields use `Currency.input`, which never groups.
func money(_ cents: Int) -> String { signedAmount("RM", decimalAmount(cents)) }
extension String {
    /// For words that may wrap on the page: "RM" never ends a line without its number.
    var unbrokenAmounts: String { replacingOccurrences(of: "RM ", with: "RM\u{00A0}") }
}
/// Puts a figure's minus sign in front of its currency: "−USD 12.00", never "USD -12.00".
func signedAmount(_ unit: String, _ figure: String) -> String {
    guard figure.hasPrefix("-") else { return unit + " " + figure }
    return "\u{2212}" + unit + " " + String(figure.dropFirst())
}
/// Whole digits in groups of three: 1234567 → "1,234,567".
func groupedDigits(_ value: Int) -> String {
    let digits = String(value.magnitude)
    var grouped = ""
    for (index, digit) in digits.enumerated() {
        if index > 0 && (digits.count - index) % 3 == 0 { grouped.append(",") }
        grouped.append(digit)
    }
    let sign = value < 0 ? "-" : ""
    return sign + grouped
}
/// An amount in hundredths with two decimals and grouped thousands: 123456 → "1,234.56".
func decimalAmount(_ minor: Int) -> String {
    let magnitude = minor.magnitude
    let sign = minor < 0 ? "-" : ""
    let hundredths = String(magnitude % 100)
    let fraction = hundredths.count < 2 ? "0" + hundredths : hundredths
    return sign + groupedDigits(Int(magnitude / 100)) + "." + fraction
}
/// Direction of actual money in my account, independent of entry source or debt ownership.
enum AccountDirection: String {
    case incoming, outgoing, neutral
    func formattedAmount(_ cents: Int) -> String {
        let sign = self == .incoming ? "+" : (self == .outgoing ? "−" : "")
        return sign + money(cents)
    }
}
func toCents(_ value: String) throws -> Int {
    let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
    guard text.range(of: #"^\d{1,8}(\.\d{1,2})?$"#, options: .regularExpression) != nil,
          let number = Decimal(string: text, locale: Locale(identifier: "en_US_POSIX")), number > 0 else {
        throw LedgerError.invalid("请输入大于零、最多两位小数的金额。")
    }
    return NSDecimalNumber(decimal: number * 100).intValue
}
func monthKey(_ date: Date, timeZone: TimeZone = .current) -> String {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = timeZone
    let parts = calendar.dateComponents([.year, .month], from: date)
    return String(format: "%04d-%02d", locale: Locale(identifier: "en_US_POSIX"), parts.year ?? 0, parts.month ?? 0)
}
/// Offline description classifier shared by every automatic payment source.
/// User merchant rules are applied by the caller before this fallback.
func guessCategory(_ name: String, description: String = "") -> String {
    func normalized(_ value: String) -> String {
        value.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }.joined(separator: " ")
    }
    let text = " " + normalized(name + " " + description) + " "
    let rules: [(String, [String])] = [
        ("账单", ["electricity", "water bill", "utility bill", "broadband", "internet bill", "phone bill", "postpaid", "tenaga nasional", "tnb", "air selangor", "indah water", "iwk", "unifi", "maxis", "celcom", "digi", "celcomdigi", "u mobile", "yes telco", "rental", "rent", "房租", "电费", "水费", "网费", "电话费", "账单"]),
        ("餐饮", ["pan mee", "restaurant", "restoran", "kedai makan", "kopitiam", "mamak", "cafe", "coffee", "food", "grabfood", "foodpanda", "kfc", "mcdonald", "mcdonalds", "mcd", "zus", "tealive", "starbucks", "pizza", "bakery", "nasi", "ramen", "sushi", "餐", "饭", "咖啡", "面馆"]),
        ("交通", ["rfid", "toll", "parking", "petrol", "petronas", "petron", "shell", "caltex", "bhp", "grab", "rapidkl", "ktm", "lrt", "mrt", "油", "停车", "过路费"]),
        ("购物", ["shopee", "lazada", "supermarket", "groceries", "grocery", "lotus", "aeon", "mydin", "econsave", "jaya grocer", "99 speedmart", "watsons", "guardian", "uniqlo", "mr diy", "mr d i y", "mrdiy", "daiso", "eco shop", "ecoshop", "ikea", "decathlon", "购物", "超市"]),
        ("娱乐", ["netflix", "spotify", "cinema", "gsc", "tgv", "steam", "disney", "youtube premium", "电影", "游戏"])
    ]
    for (category, words) in rules {
        for word in words {
            // Latin words use boundaries: "shellfish" must not match "shell".
            let isCJK = word.unicodeScalars.contains { $0.value >= 0x4E00 && $0.value <= 0x9FFF }
            if text.contains(isCJK ? word : " " + normalized(word) + " ") { return category }
        }
    }
    return "其他"
}

func automaticExpenseDetail(_ entry: Expense) -> String {
    let amount = entry.foreign.map { Currency.display($0.minor, $0.currency) + " (" + money(entry.cents) + ")" } ?? money(entry.cents)
    return sourceLabel(entry.source) + " · " + amount + "\n" + entry.merchant + " · " + entry.categorySummary + "\n" + dateLabel(entry.date, time: true) + entry.timeSourceSuffix
}

extension Ledger {
    /// A specific purchase description takes precedence over a broad merchant rule.
    /// Raw bank notification bodies are not item descriptions.
    func purchaseCategory(merchant: String, description: String = "") -> String {
        let described = guessCategory("", description: description)
        if described != "其他", categoryNames.contains(described) { return described }
        if let saved = merchantCategories[friendKey(merchant)], categoryNames.contains(saved) { return saved }
        return guessCategory(merchant)
    }
}

struct Repayment: Codable, Identifiable, Equatable {
    var id = UUID().uuidString
    var cents: Int
    var date: Date = Date()
    var batchID: String? = nil
}
struct Share: Codable, Identifiable, Equatable {
    var id = UUID().uuidString
    var name: String
    var cents: Int
    var repayments: [Repayment] = []
    var refundCents: Int? = nil
    var returns: [Repayment]? = nil
    var refunded: Int { refundCents ?? 0 }
    var returned: Int { (returns ?? []).reduce(0) { $0 + $1.cents } }
    var repaid: Int { repayments.reduce(0) { $0 + $1.cents } }
    var owed: Int { cents - refunded - repaid + returned }
}
struct MerchantMatchCandidate {
    var id: String
    var name: String
    var distance: Double
    var address: String = ""
    var phone: String = ""
}
enum MerchantMatching {
    static func confirmedPlaces(merchant: String, expenses: [Expense]) -> [ExpensePlace] {
        let alias = key(merchant)
        guard alias.count >= 3 else { return [] }
        var seen = Set<String>()
        return expenses.sorted { $0.date > $1.date }.compactMap { entry in
            guard key(entry.merchant) == alias, let place = entry.place,
                  place.userConfirmed == true, place.valid, let id = place.applePlaceID,
                  seen.insert(id).inserted else { return nil }
            return place
        }
    }
    static func receiptAgrees(address: String, phone: String, candidate: MerchantMatchCandidate) -> Bool {
        // Conservative: an unverified or differently formatted address needs review.
        if !address.isEmpty {
            var actual = key(candidate.address)
            let name = key(candidate.name)
            if !name.isEmpty && actual.hasPrefix(name) { actual = String(actual.dropFirst(name.count)) }
            guard !key(address).isEmpty, key(address) == actual else { return false }
        }
        func telephone(_ value: String) -> String {
            var digits = value.filter(\.isNumber)
            if digits.hasPrefix("0060") { digits = "0" + digits.dropFirst(4) }
            else if digits.hasPrefix("60") { digits = "0" + digits.dropFirst(2) }
            return digits
        }
        if !phone.isEmpty {
            let expected = telephone(phone)
            if expected.count < 7 || expected != telephone(candidate.phone) { return false }
        }
        return true
    }
    static func reliableAnchor(accuracy: Double?, capturedAt: Date?, transactionDate: Date?) -> Bool {
        if let accuracy, !accuracy.isFinite || accuracy < 0 || accuracy > 100 { return false }
        if let capturedAt {
            guard let transactionDate, abs(transactionDate.timeIntervalSince(capturedAt)) <= 300 else { return false }
        }
        return true
    }
    static func key(_ name: String) -> String {
        String(String.UnicodeScalarView(name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }))
    }
    static func automaticID(name: String, candidates: [MerchantMatchCandidate]) -> String? {
        let expected = key(name)
        guard expected.count >= 3 else { return nil }
        let matches = candidates.filter { !$0.id.isEmpty && $0.distance.isFinite && $0.distance >= 0 && $0.distance <= 500 && key($0.name) == expected }
        guard Set(matches.map(\.id)).count == 1, let closest = matches.min(by: { $0.distance < $1.distance }), closest.distance <= 100 else { return nil }
        return closest.id
    }
}

/// Only explicit destination coordinates are imported. The /@ map camera is not a place pin.
enum GoogleMapsLocationLink {
    static func allowedURL(_ text: String) -> URL? {
        guard text.count <= 8192, let url = URL(string: text), url.scheme?.lowercased() == "https",
              url.user == nil, url.password == nil, url.port == nil, let host = url.host?.lowercased() else { return nil }
        let path = url.path
        if host == "maps.app.goo.gl", path.count > 1 { return url }
        if host == "goo.gl", path.hasPrefix("/maps/") { return url }
        let hosts = ["google.com", "www.google.com", "maps.google.com", "google.com.my", "www.google.com.my", "maps.google.com.my"]
        guard hosts.contains(host), (path == "/maps" || path.hasPrefix("/maps/") || (host.hasPrefix("maps.") && path == "/")),
              !path.hasPrefix("/maps/dir"), !path.hasPrefix("/maps/d/") else { return nil }
        return url
    }
    static func isShort(_ url: URL) -> Bool { ["maps.app.goo.gl", "goo.gl"].contains(url.host?.lowercased() ?? "") }
    static func coordinates(_ text: String) -> (Double, Double)? {
        let parts = text.split(separator: ",", omittingEmptySubsequences: false)
        guard parts.count == 2, let lat = Double(parts[0].trimmingCharacters(in: .whitespacesAndNewlines)),
              let lon = Double(parts[1].trimmingCharacters(in: .whitespacesAndNewlines)),
              lat.isFinite, lon.isFinite, (-90...90).contains(lat), (-180...180).contains(lon) else { return nil }
        return (lat, lon)
    }
    static func place(_ text: String) -> ExpensePlace? {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let (lat, lon) = coordinates(value) {
            var link = URLComponents(string: "https://www.google.com/maps/search/")
            link?.queryItems = [URLQueryItem(name: "api", value: "1"), URLQueryItem(name: "query", value: "\(lat),\(lon)")]
            return ExpensePlace(name: "", latitude: lat, longitude: lon, userConfirmed: true, googleMapsURL: link?.url?.absoluteString)
        }
        guard let url = allowedURL(value) else { return nil }
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        var title = ""
        let path = url.path.components(separatedBy: "/")
        if let index = path.firstIndex(of: "place"), path.indices.contains(index + 1) {
            title = path[index + 1].replacingOccurrences(of: "+", with: " ")
        }
        var pin: (Double, Double)?
        let decoded = url.absoluteString.removingPercentEncoding ?? url.absoluteString
        let regex = try? NSRegularExpression(pattern: #"!3d(-?\d+(?:\.\d+)?)!4d(-?\d+(?:\.\d+)?)"#)
        let matches = regex?.matches(in: decoded, range: NSRange(decoded.startIndex..., in: decoded)) ?? []
        if matches.count == 1, let latRange = Range(matches[0].range(at: 1), in: decoded),
           let lonRange = Range(matches[0].range(at: 2), in: decoded) {
            pin = coordinates(String(decoded[latRange]) + "," + String(decoded[lonRange]))
        } else if matches.isEmpty {
            let queries = items.filter { ["query", "q"].contains($0.name) }.compactMap(\.value)
            if queries.count == 1 {
                pin = coordinates(queries[0])
                if title.isEmpty && pin == nil && !queries[0].hasPrefix("place_id:") { title = queries[0] }
            }
        }
        return ExpensePlace(name: String(title.prefix(500)), latitude: pin?.0, longitude: pin?.1,
            userConfirmed: true, googleMapsURL: url.absoluteString)
    }
}

struct ExpensePlace: Codable, Equatable {
    // An automatic fix is evidence of the phone's position, not a verified shop.
    static func usableAutomaticFix(accuracy: Double, capturedAt: Date, now: Date) -> Bool {
        let age = now.timeIntervalSince(capturedAt)
        return accuracy.isFinite && accuracy >= 0 && accuracy <= 50 &&
            age.isFinite && age >= -2 && age <= 30
    }
    var parkingLocationName: String? {
        guard valid else { return nil }
        if capturedAt != nil && (accuracyMeters == nil || accuracyMeters! > 50) { return nil }
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, !Self.placeholderNames.contains(where: { $0.caseInsensitiveCompare(title) == .orderedSame }) else { return nil }
        return String(title.prefix(180))
    }
    static let placeholderNames = ["地图选点", "Selected on map", "Dipilih pada peta", "当前位置", "Current location", "Lokasi semasa", "记录时的位置", "Location at recording", "Lokasi ketika direkod"]
    func searchQuery(merchantHint: String = "") -> String {
        let hint = merchantHint.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let placeholder = Self.placeholderNames.contains { $0.caseInsensitiveCompare(title) == .orderedSame }
        let term = placeholder || (capturedAt != nil && !hint.isEmpty) ? hint : title
        return [term, address].filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.joined(separator: " ")
    }
    var name: String
    var address: String = ""
    var latitude: Double? = nil
    var longitude: Double? = nil
    var accuracyMeters: Double? = nil
    var capturedAt: Date? = nil
    var applePlaceID: String? = nil
    var userConfirmed: Bool? = nil
    var googleMapsURL: String? = nil
    func belongsToRecordingTime(_ date: Date) -> Bool {
        guard let capturedAt else { return true }
        return abs(date.timeIntervalSince(capturedAt)) <= 300
    }
    var valid: Bool {
        guard name.count <= 500, address.count <= 2000 else { return false }
        guard applePlaceID.map({ !$0.isEmpty && $0.count <= 500 }) ?? true else { return false }
        guard googleMapsURL.map({ GoogleMapsLocationLink.allowedURL($0) != nil }) ?? true else { return false }
        guard accuracyMeters.map({ $0.isFinite && $0 >= 0 }) ?? true,
              capturedAt.map({ $0.timeIntervalSince1970.isFinite }) ?? true else { return false }
        if latitude == nil && longitude == nil { return true }
        guard let latitude, let longitude else { return false }
        return latitude.isFinite && longitude.isFinite && (-90...90).contains(latitude) && (-180...180).contains(longitude)
    }
}

struct Expense: Codable, Identifiable, Equatable {
    var bankAccountID: String? = nil
    var id = UUID().uuidString
    var merchant: String
    var entryDescription: String? = nil
    var cents: Int
    var date: Date = Date()
    var category: String = "其他"
    var source: String = "手动"
    var fuel = false
    var shares: [Share] = []
    var foreign: ForeignAmount? = nil
    var recurringKey: String? = nil
    var refunds: [RefundRecord]? = nil
    var receiptSummary: String? = nil
    var receiptMerchantAddress: String? = nil
    var receiptMerchantPhone: String? = nil
    var transactionReference: String? = nil
    var categoryAllocations: [CategoryAllocation]? = nil // Legacy backup input only; validated ledgers migrate it to items.
    var note: String? = nil
    var tags: [String]? = nil
    var timeSource: String? = nil // received, supplied, notification, edited; nil in older backups
    var paidByFriend: String? = nil // Missing in legacy records: paid by me.
    var items: [ExpenseItem]? = nil // Optional: automatic entries are saved before itemization.
    var reimbursement: ReimbursementClaim? = nil
    var charges: ExpenseCharges? = nil
    var place: ExpensePlace? = nil
    var tripID: String? = nil
    var excludedFromBudget: Bool? = nil // Missing in older backups: included as before.
    var countsTowardDailyBudget: Bool { tripID == nil && excludedFromBudget != true }
    /// The schedule occurrence ("rule:index") a real payment renewed; nil when not matched.
    var renewalOf: String? = nil
    var loan: Bool? = nil // Principal lent to one person; tracked by the existing debt/repayment system.
    var isLoan: Bool { loan == true }
    var accountDirection: AccountDirection { paidByFriend == nil ? .outgoing : .neutral }
    /// Whether it says where or what. A quick entry holds only an amount and a category, and that is a complete record.
    var isNamed: Bool {
        if isLoan || !merchant.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return true }
        return !(entryDescription ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
    /// The shop, else the description, else the category: "Food".
    var displayName: String {
        let merchantName = merchant.trimmingCharacters(in: .whitespacesAndNewlines)
        if isLoan { return tr("借给 ", "Lent to ", "Dipinjamkan kepada ") + (shares.first?.name ?? merchantName) }
        if !merchantName.isEmpty { return merchantName }
        let description = entryDescription?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !description.isEmpty { return description }
        return category == "其他" || category.isEmpty ? tr("消费", "Expense", "Belanja") : categoryLabel(category)
    }
    /// Its line in a list of shops, where entries without one stand together.
    var shopName: String { isNamed ? displayName : tr("没写商家", "No shop noted", "Tiada nama kedai") }
    // Purchase presentation is distinct from account movement when a friend pays.
    var purchaseDisplayCents: Int { paidByFriend == nil ? cents : personal }
    var purchaseDirection: AccountDirection { .outgoing }
    var paidFromMyAccount: Int { paidByFriend == nil ? cents : 0 }
    var refunded: Int { (refunds ?? []).reduce(0) { $0 + $1.cents } }
    var personalRefund: Int { (refunds ?? []).reduce(0) { $0 + $1.personalCents } }
    var personal: Int { cents - shares.reduce(0) { $0 + $1.cents } - personalRefund }
    // A refund paid into my account must still be forwarded to the friend who funded it.
    var owingToPayer: Int { personal + (paidByFriend == nil ? 0 : (refunds ?? []).filter { $0.receivedByMe == true }.reduce(0) { $0 + $1.cents }) }
}
extension Expense {
    /// New purchase template, never a replay of the original payment or settlements.
    func duplicateDraft(date: Date = Date()) -> Expense {
        let copiedItems = items?.map { item in
            ExpenseItem(name: item.name, cents: item.cents, category: item.category,
                        quantity: item.quantity, ownership: item.ownership)
        }
        return Expense(merchant: merchant, entryDescription: entryDescription, cents: cents, date: date,
            category: category, fuel: fuel,
            shares: shares.map { Share(name: $0.name, cents: $0.cents) }, foreign: foreign,
            note: note, paidByFriend: paidByFriend, items: copiedItems, charges: charges, excludedFromBudget: excludedFromBudget, loan: loan)
    }
}

// Legacy backup compatibility only; the cooling-off feature has been retired.
struct CoolingPurchase: Codable, Identifiable, Equatable {
    enum Decision: String, Codable { case waiting, buy, declined }
    var id = UUID().uuidString
    var name: String
    var cents: Int
    var note = ""
    var createdAt = Date()
    var reviewAt: Date
    var decision: Decision = .waiting
    func validate() throws {
        guard !id.isEmpty, id.count <= 100, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              name.count <= 100, note.count <= 1000, cents > 0, cents <= 10_000_000_000,
              createdAt.timeIntervalSince1970.isFinite, reviewAt.timeIntervalSince1970.isFinite,
              createdAt.timeIntervalSince1970 >= 0, reviewAt >= createdAt,
              reviewAt.timeIntervalSince1970 < 4_102_444_800 else {
            throw LedgerError.invalid(tr("请检查清单名称、金额和日期。", "Check the item name, amount and dates.", "Semak nama, amaun dan tarikh."))
        }
    }
}

struct SpendingCalendarDay: Identifiable {
    let date: Date
    let entries: [Expense]
    var id: Date { date }
    var total: Int { entries.reduce(0) { $0 + $1.personalSpending } }
}

extension Ledger {
    func spendingCalendar(month: Date, calendar: Calendar = .app) -> [SpendingCalendarDay] {
        guard let interval = calendar.dateInterval(of: .month, for: month),
              let days = calendar.range(of: .day, in: .month, for: month) else { return [] }
        let grouped = Dictionary(grouping: expenses.filter { $0.date >= interval.start && $0.date < interval.end }, by: { calendar.startOfDay(for: $0.date) })
        return days.compactMap { day in
            guard let date = calendar.date(byAdding: .day, value: day - 1, to: interval.start) else { return nil }
            return SpendingCalendarDay(date: date, entries: (grouped[date] ?? []).sorted { $0.date > $1.date })
        }
    }
    mutating func updateCoolingPurchase(_ expected: CoolingPurchase, decision: CoolingPurchase.Decision, reviewAt: Date? = nil) throws {
        guard let index = coolingPurchases.firstIndex(where: { $0.id == expected.id }), coolingPurchases[index] == expected else {
            throw LedgerError.invalid(tr("清单已改变，请重新打开。", "The list changed. Reopen the item.", "Senarai berubah. Buka semula item."))
        }
        var updated = expected
        updated.decision = decision
        if let reviewAt { updated.reviewAt = reviewAt }
        try updated.validate()
        coolingPurchases[index] = updated
    }
}

struct Ledger: Codable {
    var bankAccounts: [BankAccount] = []
    var bankTransfers: [BankTransfer] = []
    var coolingPurchases: [CoolingPurchase] = []
    var trips: [TravelBook] = []
    var version = 6
    var expenses: [Expense] = []
    var budgets: [String: Int] = [:]
    var seenEvents: Set<String> = []
    var rates: [String: RateQuote] = [:]
    var recurring: [RecurringExpense] = []
    var postedRecurring: Set<String> = []
    var dismissedDuplicates: Set<String> = []
    /// Merchants marked "not a subscription", by merchant key.
    var dismissedSubscriptions: Set<String> = []
    /// Review reminders only; never changes financial records or balances.
    var dismissedReviewItems: Set<String> = []
    var automationEvents: [AutomationEvent] = []
    var merchantCategories: [String: String] = [:]
    var backupCreatedAt: Date? = nil
    var customCategories: [CustomCategory] = []
    var tripDefaults: TripDefaults? = nil
    var savingsGoals: [SavingsGoal] = []
    var tngNotices: [TNGNotice] = []
    /// Small recovery archive, separate from transactions and review badges.
    var filteredNotifications: [FilteredNotification] = []
    var settlements: [FriendSettlement] = []
    /// Income recorded by hand. Bank/TNG income stays an incoming notice confirmed as income.
    var incomes: [IncomeEntry] = []
    /// Income the person chose to add to a month's budget, each tied to its income and month.
    var budgetAllocations: [BudgetAllocation] = []
    /// Spending tracked toward Malaysian personal tax reliefs (MoneyPlanning.swift). Missing in older backups.
    var taxReliefClaims: [TaxReliefClaim] = []
    /// Limits the person changed, keyed "year|category"; others use the published defaults.
    var taxReliefLimits: [String: Int] = [:]
    var warranties: [WarrantyRecord] = []
    /// Hand-maintained balances outside YueJi accounts, for net worth.
    var netWorthItems: [NetWorthItem] = []
    /// Receipts kept only to follow prices (MoneyTools.swift); never spending. Missing in older backups.
    var priceChecks: [PriceCheck] = []
    /// Things to buy next time (MoneyTools.swift). Missing in older backups.
    var shoppingList: [ShoppingItem] = []
    /// Days marked "nothing spent", as "2026-12-25" (DailyStars.swift). Nil until the first one, so an older ledger reads and
    /// writes as it did.
    var quietDays: Set<String>? = nil
    /// Only in backup files: settings kept on the iPhone, put back by a restore. Never kept in the live ledger.
    var deviceSettings: DeviceSettings? = nil
    /// The month from which the budget was taken away, so that it doesn't come back by itself. See `carryBudget`.
    var budgetStopped: String? = nil
    init(version: Int = 6, expenses: [Expense] = [], budgets: [String: Int] = [:], seenEvents: Set<String> = [], rates: [String: RateQuote] = [:], recurring: [RecurringExpense] = [], postedRecurring: Set<String> = []) {
        self.version = version; self.expenses = expenses; self.budgets = budgets; self.seenEvents = seenEvents
        self.rates = rates; self.recurring = recurring; self.postedRecurring = postedRecurring
    }
    enum CodingKeys: String, CodingKey { case version, expenses, budgets, seenEvents, rates, recurring, postedRecurring, dismissedDuplicates, dismissedSubscriptions, dismissedReviewItems, automationEvents, merchantCategories, backupCreatedAt, customCategories, tripDefaults, tngNotices, filteredNotifications, savingsGoals, settlements, trips, incomes, budgetAllocations, coolingPurchases, bankAccounts, bankTransfers, taxReliefClaims, taxReliefLimits, warranties, netWorthItems, priceChecks, shoppingList, quietDays, deviceSettings, budgetStopped }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        bankAccounts = try c.decodeIfPresent([BankAccount].self, forKey: .bankAccounts) ?? []
        bankTransfers = try c.decodeIfPresent([BankTransfer].self, forKey: .bankTransfers) ?? []
        coolingPurchases = try c.decodeIfPresent([CoolingPurchase].self, forKey: .coolingPurchases) ?? []
        let v = try c.decode(Int.self, forKey: .version)
        guard (1...6).contains(v) else { throw LedgerError.invalid("账本格式或版本无效。") }
        version = 6
        expenses = try c.decode([Expense].self, forKey: .expenses)
        budgets = try c.decode([String: Int].self, forKey: .budgets)
        seenEvents = try c.decode(Set<String>.self, forKey: .seenEvents)
        rates = try c.decodeIfPresent([String: RateQuote].self, forKey: .rates) ?? [:]
        recurring = try c.decodeIfPresent([RecurringExpense].self, forKey: .recurring) ?? []
        postedRecurring = try c.decodeIfPresent(Set<String>.self, forKey: .postedRecurring) ?? []
        dismissedDuplicates = try c.decodeIfPresent(Set<String>.self, forKey: .dismissedDuplicates) ?? []
        dismissedSubscriptions = try c.decodeIfPresent(Set<String>.self, forKey: .dismissedSubscriptions) ?? []
        dismissedReviewItems = try c.decodeIfPresent(Set<String>.self, forKey: .dismissedReviewItems) ?? []
        automationEvents = try c.decodeIfPresent([AutomationEvent].self, forKey: .automationEvents) ?? []
        merchantCategories = try c.decodeIfPresent([String: String].self, forKey: .merchantCategories) ?? [:]
        backupCreatedAt = try c.decodeIfPresent(Date.self, forKey: .backupCreatedAt)
        customCategories = try c.decodeIfPresent([CustomCategory].self, forKey: .customCategories) ?? []
        tripDefaults = try c.decodeIfPresent(TripDefaults.self, forKey: .tripDefaults)
        trips = try c.decodeIfPresent([TravelBook].self, forKey: .trips) ?? []
        savingsGoals = try c.decodeIfPresent([SavingsGoal].self, forKey: .savingsGoals) ?? []
        tngNotices = try c.decodeIfPresent([TNGNotice].self, forKey: .tngNotices) ?? []
        filteredNotifications = try c.decodeIfPresent([FilteredNotification].self, forKey: .filteredNotifications) ?? []
        settlements = try c.decodeIfPresent([FriendSettlement].self, forKey: .settlements) ?? []
        incomes = try c.decodeIfPresent([IncomeEntry].self, forKey: .incomes) ?? []
        budgetAllocations = try c.decodeIfPresent([BudgetAllocation].self, forKey: .budgetAllocations) ?? []
        taxReliefClaims = try c.decodeIfPresent([TaxReliefClaim].self, forKey: .taxReliefClaims) ?? []
        taxReliefLimits = try c.decodeIfPresent([String: Int].self, forKey: .taxReliefLimits) ?? [:]
        warranties = try c.decodeIfPresent([WarrantyRecord].self, forKey: .warranties) ?? []
        netWorthItems = try c.decodeIfPresent([NetWorthItem].self, forKey: .netWorthItems) ?? []
        priceChecks = try c.decodeIfPresent([PriceCheck].self, forKey: .priceChecks) ?? []
        shoppingList = try c.decodeIfPresent([ShoppingItem].self, forKey: .shoppingList) ?? []
        quietDays = try c.decodeIfPresent(Set<String>.self, forKey: .quietDays)
        deviceSettings = try c.decodeIfPresent(DeviceSettings.self, forKey: .deviceSettings)
        budgetStopped = try c.decodeIfPresent(String.self, forKey: .budgetStopped)
        // A restored or merged backup can never make the same income count twice.
        self = reconcilingBudgetAllocations()
    }
    func validated() throws -> Ledger {
        guard deviceSettings?.isValid ?? true else { throw LedgerError.invalid("Invalid device settings in backup") }
        guard dismissedReviewItems.count <= 20000, dismissedReviewItems.allSatisfy({
            $0.count <= 250 && (($0.hasPrefix("notice:") && $0.count > 7) || ($0.hasPrefix("expense:") && $0.count > 8))
        }) else { throw LedgerError.invalid("Invalid dismissed review items") }
        guard filteredNotifications.count <= 50, Set(filteredNotifications.map(\.id)).count == filteredNotifications.count,
              filteredNotifications.allSatisfy({ !$0.id.isEmpty && $0.id.count <= 200 && !$0.body.isEmpty && $0.body.count <= 8000 && $0.title.count <= 500 && validFinancialSource($0.provider) && $0.date.timeIntervalSince1970 >= 0 && $0.date.timeIntervalSince1970 < 4_102_444_800 }) else { throw LedgerError.invalid("Invalid filtered notification archive") }
        try validateBankAccounts()
        guard coolingPurchases.count <= 500, Set(coolingPurchases.map(\.id)).count == coolingPurchases.count else { throw LedgerError.invalid("Invalid cooling list") }
        for purchase in coolingPurchases { try purchase.validate() }
        try validateTrips()
        try validateBookkeeping()
        try validateQuietDays()
        guard savingsGoals.count <= 100, Set(savingsGoals.map(\.id)).count == savingsGoals.count else { throw LedgerError.invalid("储蓄目标无效 / Invalid savings goals") }
        for goal in savingsGoals { try goal.validate() }
        guard tngNotices.count <= 5000, tngNotices.reduce(0, { $0 + $1.body.utf8.count + $1.title.utf8.count }) <= 8_000_000, Set(tngNotices.map(\.id)).count == tngNotices.count else { throw LedgerError.invalid("账本格式或版本无效。") }
        for n in tngNotices {
            if let rounding = n.reimbursementRoundingCents {
                guard rounding > 0, n.kind == "incoming", n.status == "reimbursement", rounding < (n.cents ?? 0) else { throw LedgerError.invalid("Invalid reimbursement rounding") }
            }
            if let rounding = n.repaymentRoundingCents {
                guard (1...100).contains(rounding), n.kind == "incoming", n.status == "repayment", (n.cents ?? 0) > rounding else { throw LedgerError.invalid("Invalid repayment rounding") }
            }
            if let rounding = n.settlementRoundingCents {
                guard (1...100).contains(rounding), n.status == "settlement", n.settlementID != nil, (n.cents ?? 0) > rounding else { throw LedgerError.invalid("Invalid settlement rounding") }
            }
            guard n.place?.valid ?? true else { throw LedgerError.invalid("Invalid notification location") }
            guard n.verifiedIncomingBalance != true || n.kind == "incoming",
                  n.transferPeer == nil || exactFinancialProvider(n.transferPeer ?? "") != nil else { throw LedgerError.invalid("Invalid notification analysis") }
            guard (n.resolution == nil || ["ownTransfer", "refund", "duplicate"].contains(n.resolution!)), (n.relatedRecordID?.count ?? 0) <= 200, (n.relatedRefundID?.count ?? 0) <= 200, (n.reviewReason?.count ?? 0) <= 1000, (n.aiSuggestion?.count ?? 0) <= 1000, validFinancialSource(n.provider),
                  (n.accountSuffix?.count ?? 0) <= 4, (n.bankReference?.count ?? 0) <= 500 else { throw LedgerError.invalid("Invalid notification source") }
            guard (n.recipient?.count ?? 0) <= 200, (n.resolvedFriend?.count ?? 0) <= 200,
                  (n.repaymentIDs?.count ?? 0) <= 50_000,
                  n.kind != "incoming" || (n.cents != nil && n.party != nil && n.expenseID == nil && ["pending", "ignored", "repayment", "reimbursement", "income", "ownTransfer", "settlement"].contains(n.status)),
                  !["repayment", "reimbursement", "income", "ownTransfer"].contains(n.status) || n.kind == "incoming" else { throw LedgerError.invalid("Invalid incoming record") }

            guard !n.id.isEmpty, !n.body.isEmpty, n.body.count <= 8000, n.title.count <= 500, (n.note?.count ?? 0) <= 2000,
                  n.date.timeIntervalSince1970 >= 0, n.date.timeIntervalSince1970 < 4_102_444_800,
                  ["payment", "transfer", "incoming", "unknown"].contains(n.kind), ["recorded", "transfer", "pending", "ignored", "repayment", "reimbursement", "income", "ownTransfer", "settlement", "creditReturn"].contains(n.status),
                  n.cents == nil || (n.cents! > 0 && n.cents! <= 10_000_000_000), (n.party?.count ?? 0) <= 200 else { throw LedgerError.invalid("账本格式或版本无效。") }
        }
        guard customCategories.count <= 100,
              Set(customCategories.map(\.id)).count == customCategories.count,
              Set(categoryNames.map(friendKey)).count == categoryNames.count else { throw LedgerError.invalid("付款或分账数据无效。") }
        for category in customCategories { try category.validate() }
        try tripDefaults?.validate()
        guard merchantCategories.count <= 50_000,
              merchantCategories.allSatisfy({ !$0.key.isEmpty && $0.key.count <= 200 && categoryNames.contains($0.value) }) else {
            throw LedgerError.invalid("付款或分账数据无效。")
        }
        guard version == 6, expenses.count <= 50_000, Set(expenses.map(\.id)).count == expenses.count,
              budgets.values.allSatisfy({ $0 >= 0 && $0 <= 10_000_000_000 }) else { throw LedgerError.invalid("账本格式或版本无效。") }
        guard rates.count <= 100, recurring.count <= 500, Set(recurring.map(\.id)).count == recurring.count,
              dismissedSubscriptions.count <= 5000, dismissedSubscriptions.allSatisfy({ $0.count <= 1000 }) else { throw LedgerError.invalid("账本格式或版本无效。") }
        for (code, quote) in rates { guard Currency.codes.contains(code), code != "MYR" else { throw LedgerError.invalid("币种无效。") }; try quote.validate() }
        for rule in recurring { try rule.validate(allowedCategories: categoryNames) }
        guard automationEvents.count <= 100, automationEvents.allSatisfy({ $0.date.timeIntervalSince1970.isFinite && $0.detail.count <= 2000 }) else { throw LedgerError.invalid("账本格式或版本无效。") }
        for e in expenses {
            if e.isLoan {
                guard e.paidByFriend == nil, e.shares.count == 1, e.shares[0].cents == e.cents,
                      e.refunded == 0, e.reimbursement == nil, (e.items ?? []).isEmpty,
                      e.charges == nil, e.foreign == nil, e.recurringKey == nil else {
                    throw LedgerError.invalid(tr("借款须全额关联一位借款人；还款请通过还款功能记录。", "Link the full loan to one borrower. Record repayments through the repayment flow.", "Pautkan seluruh pinjaman kepada seorang peminjam. Rekod bayaran balik melalui aliran bayaran balik."))
                }
            }
            if let payer = e.paidByFriend {
                guard !friendKey(payer).isEmpty, payer.count <= 200, e.shares.count == 1,
                      friendKey(e.shares[0].name) == friendKey(payer), e.shares[0].repayments.isEmpty,
                      (e.shares[0].returns ?? []).isEmpty else { throw settlementError("别人付款请在你和付款人之间分摊，已有还款须先撤销。", "Split purchases someone else paid between you and the payer. Undo existing repayments before changing payer.", "Bahagikan belanja dibayar orang lain antara anda dan pembayar. Batalkan bayaran sedia ada sebelum menukar pembayar.") }
            }
            if let fx = e.foreign { guard try fx.myrCents() == e.cents else { throw LedgerError.invalid("外币金额与换算金额不符。") } }
            guard !e.id.isEmpty, (e.place?.valid ?? true), (e.entryDescription?.count ?? 0) <= 2000,
                  (e.receiptMerchantAddress?.count ?? 0) <= 1000, (e.receiptMerchantPhone?.count ?? 0) <= 80,
                  e.merchant.count <= 200, (e.transactionReference?.count ?? 0) <= 500, (e.receiptSummary?.count ?? 0) <= 20_000, e.cents > 0, e.cents <= 10_000_000_000,
                  (e.timeSource == nil || ["received", "supplied", "notification", "edited"].contains(e.timeSource!)),
                  e.date.timeIntervalSince1970.isFinite, categoryNames.contains(e.category), e.shares.count <= 100,
                  Set(e.shares.map(\.id)).count == e.shares.count,
                  Set(e.shares.map { friendKey($0.name) }).count == e.shares.count else { throw LedgerError.invalid("付款或分账数据无效。") }
            for s in e.shares {
                guard !s.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                      s.cents >= 0, s.cents <= e.cents, s.refunded >= 0, s.refunded <= s.cents, s.repayments.count <= 10_000,
                      s.repayments.allSatisfy({ $0.cents > 0 && $0.cents <= s.cents && $0.date.timeIntervalSince1970.isFinite }) else { throw LedgerError.invalid("还款不能超过对方应付金额。") }
                guard (s.returns ?? []).count <= 10_000, (s.returns ?? []).allSatisfy({ $0.cents > 0 && $0.cents <= e.cents && $0.date.timeIntervalSince1970.isFinite }), s.returned <= max(0, s.repaid + s.refunded - s.cents), s.repaid <= s.cents else { throw LedgerError.invalid("还款超出对方份额。") }
            }
            try validateRefunds(e)
            guard e.personal >= 0 else { throw LedgerError.invalid("别人的份额超过实际付款。") }
        }
        try validateSettlements()
        try validateIncomeBudget()
        try validateMoneyPlanning()
        return try migratingLegacyCategorySplits()
    }
    mutating func restoreDeletedExpenses(_ entries: [Expense]) throws {
        guard Set(entries.map(\.id)).count == entries.count,
              !entries.contains(where: { item in expenses.contains { $0.id == item.id } }) else {
            throw LedgerError.invalid(tr("账目已存在，无法重复恢复。", "Entry already exists. Cannot restore a duplicate.", "Rekod sudah wujud. Tidak dapat memulihkan pendua."))
        }
        var restored = self
        restored.expenses.append(contentsOf: entries)
        self = try restored.validated()
    }

    /// Keep automation and recurring deduplication markers so deletion stays deleted.
    mutating func deleteExpense(_ expected: Expense) throws {
        try requireUnpaidLoan(expected)
        try requireUnsettledExpense(expected.id)
        try requireUnlinkedReimbursement(expected)
        guard let index = expenses.firstIndex(where: { $0.id == expected.id }),
              expenses[index] == expected else {
            throw LedgerError.invalid(tr("账目已改变或已删除，请重新打开后再试。", "Entry changed or was deleted. Reopen it and try again.", "Rekod berubah atau dipadam. Buka semula dan cuba lagi."))
        }
        expenses.remove(at: index)
    }

    mutating func addPayment(amount: Double, merchant: String, currency: String, date: Date, eventID: String?, description: String = "", bankAccountID: String? = nil) throws -> Bool {
        if let bankAccountID, !bankAccounts.contains(where: { $0.id == bankAccountID }) {
            throw LedgerError.invalid(tr("快捷指令的扣款账户不存在，请重新选择。", "Select the payment account again in Shortcuts.", "Pilih semula akaun bayaran dalam Pintasan."))
        }
        guard description.count <= 2000 else { throw LedgerError.invalid("交易描述过长。") }
        let suppliedCode = currency.uppercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let code = suppliedCode == "RM" ? "MYR" : suppliedCode
        guard Currency.codes.contains(code) else { throw LedgerError.invalid(tr("快捷指令传入的币种不支持，请使用 MYR 等币种代码。", "Unsupported currency from Shortcuts. Use a currency code such as MYR.", "Mata wang Pintasan tidak disokong. Gunakan kod seperti MYR.")) }
        guard amount.isFinite, amount > 0, amount <= 100_000_000 else { throw LedgerError.invalid(tr("快捷指令金额必须大于零且不超过一亿，请检查金额变量。", "Shortcuts amount must be positive and at most 100 million. Check the amount variable.", "Amaun Pintasan mesti positif dan tidak melebihi 100 juta. Semak pemboleh ubah amaun.")) }
        guard date.timeIntervalSince1970 >= 0, date.timeIntervalSince1970 < 4_102_444_800 else { throw LedgerError.invalid(tr("快捷指令交易日期无效，请检查指定交易时间。", "Invalid Shortcuts transaction date. Check the supplied transaction time.", "Tarikh transaksi Pintasan tidak sah. Semak masa transaksi.")) }
        let scale = Currency.scale(code)
        guard abs(amount * Double(scale) - (amount * Double(scale)).rounded()) < 0.00001 else { throw LedgerError.invalid(tr("金额小数位超过币种精度，请检查快捷指令是否传入实际付款金额。", "Amount has too many decimal places for this currency. Check that Shortcuts supplies the actual payment amount.", "Amaun mempunyai terlalu banyak tempat perpuluhan. Semak amaun bayaran sebenar daripada Pintasan.")) }
        let minor = Int((amount * Double(scale)).rounded())
        let name = merchant.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.count <= 200 else { throw LedgerError.invalid("未取得商户名称，请检查快捷指令的输入。") }
        let explicit = eventID?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard explicit.count <= 500 else { throw LedgerError.invalid("交易标识过长。") }
        // Preserve the v1 MYR fingerprint for migration-safe deduplication.
        let fingerprint = explicit.isEmpty ? "\(Int(date.timeIntervalSince1970))|\(name.lowercased())|\(minor)|\(code)" : explicit
        let key = SHA256.hash(data: Data(fingerprint.utf8)).map { String(format: "%02x", $0) }.joined()
        guard !seenEvents.contains(key) else { return false }
        let fx = try foreignAmount(minor: minor, code: code)
        let value = try fx?.myrCents() ?? minor
        if expenses.contains(where: { old in
            (old.source != "Apple Pay" || (explicit.isEmpty && old.transactionReference == nil)) && old.source != "手动" && old.source != "固定消费" &&
            old.cents == value && abs(old.date.timeIntervalSince(date)) <= 120 &&
            sameShop(old.merchant, name)
        }) {
            makeRoomForNotices()
            guard tngNotices.count < 5000 else { throw LedgerError.invalid("通知记录已达上限。") }
            var notice = TNGNotice(body: "Apple Pay: " + name + " " + money(value) + " " + description,
                                   title: "Apple Pay", date: date, usesReceivedDate: false, kind: "payment", status: "pending", cents: value, party: name, possibleDuplicate: true)
            notice.sourceBank = "Apple Pay"
            notice.bankAccountID = bankAccountID
            notice.bankReference = explicit.isEmpty ? nil : explicit
            notice.reviewReason = "与已有账目的金额、商户和时间相近，请核对是否同一笔。"
            tngNotices.append(notice)
            seenEvents.insert(key)
            _ = joinSameEntry(noticeID: notice.id)
            return false
        }
        expenses.append(Expense(bankAccountID: bankAccountID, merchant: name, entryDescription: description.isEmpty ? nil : description, cents: value, date: date, category: purchaseCategory(merchant: name, description: description), source: "Apple Pay", foreign: fx, receiptSummary: description.isEmpty ? nil : description, transactionReference: explicit.isEmpty ? nil : explicit))
        seenEvents.insert(key)
        return true
    }
    mutating func repay(expenseID: String, shareID: String, cents: Int, date: Date) throws {
        guard let ei = expenses.firstIndex(where: { $0.id == expenseID }), let si = expenses[ei].shares.firstIndex(where: { $0.id == shareID }) else { throw LedgerError.invalid("找不到这笔分账，请重新打开。") }
        guard expenses[ei].paidByFriend == nil, cents > 0, cents <= outstanding(expense: expenses[ei], share: expenses[ei].shares[si]) else { throw reviewError("还款须大于零且不能超过尚欠金额。", "Repayment must be positive and no more than the balance.", "Bayaran balik mesti positif dan tidak melebihi baki.") }
        guard Calendar.app.startOfDay(for: date) <= Calendar.app.startOfDay(for: Date()) else { throw reviewError("收款日期不能在未来。", "Receipt date cannot be in the future.", "Tarikh penerimaan tidak boleh pada masa depan.") }
        guard date >= Calendar.app.startOfDay(for: expenses[ei].date) else { throw reviewError("还款日期早于消费日期，请检查并编辑原账目的日期。", "Repayment precedes the expense. Check and edit the original expense date.", "Bayaran balik mendahului belanja. Semak dan edit tarikh belanja asal.") }
        expenses[ei].shares[si].repayments.append(Repayment(cents: cents, date: date))
    }
}
func equalShares(total: Int, count: Int, includeMe: Bool) -> [Int] {
    let n = count + (includeMe ? 1 : 0)
    guard count > 0, n > 0 else { return [] }
    return (0..<count).map { total / n + ($0 < total % n ? 1 : 0) }
}

struct SavingsEntry: Codable, Identifiable, Equatable {
    var id = UUID().uuidString
    var cents: Int
    var date = Date()
}
struct SavingsGoal: Codable, Identifiable, Equatable {
    var id = UUID().uuidString
    var name: String
    var target: Int
    var entries: [SavingsEntry] = []
    var deadline: Date? = nil
    var monthlyContribution: Int? = nil
    var balance: Int { entries.reduce(0) { $0 + $1.cents } }
    var progress: Double { min(1, Double(balance) / Double(max(1, target))) }
    /// Whole percent saved, rounded down so 100% shows only once the goal is reached.
    var percent: Int { min(100, max(0, balance) * 100 / max(1, target)) }
    func validate() throws {
        guard !id.isEmpty, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              name.count <= 80, target > 0, target <= 10_000_000_000, entries.count <= 10000,
              Set(entries.map(\.id)).count == entries.count else { throw LedgerError.invalid("储蓄目标无效 / Invalid savings goal") }
        if let deadline {
            guard deadline.timeIntervalSince1970.isFinite, deadline.timeIntervalSince1970 >= 0,
                  deadline.timeIntervalSince1970 <= 32_503_680_000 else { throw LedgerError.invalid("目标日期无效 / Invalid deadline") }
        }
        if let monthlyContribution {
            guard monthlyContribution > 0, monthlyContribution <= 10_000_000_000 else { throw LedgerError.invalid("每月金额无效 / Invalid monthly amount") }
        }
        var running = 0
        for entry in entries {
            guard !entry.id.isEmpty, entry.cents != 0, entry.cents >= -10_000_000_000, entry.cents <= 10_000_000_000,
                  entry.date.timeIntervalSince1970.isFinite, entry.date.timeIntervalSince1970 >= 0 else { throw LedgerError.invalid("储蓄记录无效 / Invalid savings entry") }
            running += entry.cents
            guard running >= 0, running <= 10_000_000_000 else { throw LedgerError.invalid("取出金额不能超过已存金额 / Withdrawal exceeds savings") }
        }
    }
    mutating func record(cents: Int) throws {
        var next = self
        next.entries.append(SavingsEntry(cents: cents))
        try next.validate()
        self = next
    }
}

// Integer cents; first contribution is one month after the preview date.
enum SavingsPlanMath {
    static func installments(until deadline: Date, from now: Date, calendar: Calendar = .app) -> Int {
        let start = calendar.startOfDay(for: now)
        let end = calendar.startOfDay(for: deadline)
        guard end > start else { return 0 }
        return max(1, calendar.dateComponents([.month], from: start, to: end).month ?? 0)
    }
    static func monthly(remaining: Int, installments: Int) -> Int {
        guard remaining > 0, installments > 0 else { return 0 }
        return remaining / installments + (remaining % installments == 0 ? 0 : 1)
    }
    static func months(remaining: Int, contribution: Int) -> Int {
        monthly(remaining: remaining, installments: contribution)
    }
}

enum LedgerTimelineItem: Identifiable {
    case expense(Expense), transfer(TNGNotice), settlement(FriendSettlement), income(IncomeEntry), accountTransfer(BankTransfer)
    var id: String { switch self { case .expense(let e): return "expense:" + e.id; case .transfer(let n): return "tng:" + n.id; case .settlement(let s): return "settlement:" + s.id; case .income(let i): return "income:" + i.id; case .accountTransfer(let t): return "account-transfer:" + t.id } }
    var date: Date { switch self { case .expense(let e): return e.date; case .transfer(let n): return n.date; case .settlement(let s): return s.date; case .income(let i): return i.date; case .accountTransfer(let t): return t.date } }
}
struct LedgerDayGroup: Identifiable {
    let date: Date
    let entries: [LedgerTimelineItem]
    /// The category the Ledger is narrowed to, or empty: then only that part of a mixed receipt counts.
    var category: String = ""
    var id: Date { date }
    /// The day's personal spending: its expenses counted as the month's total counts them,
    /// so the days of a month add up to it. Transfers, settlements and income don't count.
    var spending: Int {
        entries.reduce(0) { sum, item in
            if case .expense(let entry) = item { return sum + entry.personalSpending(in: category) }
            return sum
        }
    }
}

extension LedgerTimelineItem {
    static func grouped(expenses: [Expense], transfers: [TNGNotice], settlements: [FriendSettlement] = [], incomes: [IncomeEntry] = [], accountTransfers: [BankTransfer] = [], category: String = "") -> [LedgerDayGroup] {
        // A linked bank receipt already represents the payment. Never show a second cash record.
        let manual = settlements.filter { $0.active && $0.paymentNoticeID == nil }
        let linked = Set(accountTransfers.flatMap { $0.noticeIDs ?? [] })
        let items = expenses.map(Self.expense) + transfers.filter { !linked.contains($0.id) }.map(Self.transfer) + manual.map(Self.settlement) + incomes.map(Self.income) + accountTransfers.map(Self.accountTransfer)
        return Dictionary(grouping: items, by: { Calendar.app.startOfDay(for: $0.date) })
            .map { LedgerDayGroup(date: $0.key, entries: $0.value.sorted { $0.date == $1.date ? $0.id < $1.id : $0.date > $1.date }, category: category) }
            .sorted { $0.date > $1.date }
    }
}

struct FeedbackPresentationOwners {
    private(set) var modals: [UUID] = []
    mutating func present(_ id: UUID) {
        guard !modals.contains(id) else { return }
        modals.append(id)
    }
    mutating func dismiss(_ id: UUID) { modals.removeAll { $0 == id } }
    func isVisible(_ id: UUID?) -> Bool { modals.last == id }
}

/// A narrow undo delta: never replace the full ledger or automation history.
struct DeletedLedgerRecord {
    var notices: [TNGNotice]
    var before: [Expense]
    var after: [Expense]
    var incomes: [IncomeEntry] = []
    /// Budget allocations of deleted income; undo restores them with it.
    var allocations: [BudgetAllocation] = []
}
extension Ledger {
    mutating func deleteAutomaticRecord(_ expected: TNGNotice) throws -> DeletedLedgerRecord {
        guard tngNotices.contains(expected) else { throw LedgerError.invalid("Record changed; reopen and try again.") }
        guard expected.settlementID == nil else { throw settlementError("请先撤销此付款关联的结算，再删除银行记录。", "Undo the linked settlement before deleting this bank payment.", "Batalkan penyelesaian dipautkan sebelum memadam bayaran bank ini.") }
        guard expected.resolution != "refund", expected.resolution != "ownTransfer" else { throw LedgerError.invalid("请先在通知详情撤销关联，再删除通知。") }
        return try deleteLedgerRecord(noticeIDs: [expected.id], expenseID: expected.expenseID)
    }
    mutating func deleteLedgerExpense(_ expected: Expense) throws -> DeletedLedgerRecord {
        try requireUnsettledExpense(expected.id)
        try requireUnlinkedReimbursement(expected)
        guard expenses.contains(expected) else { throw LedgerError.invalid("Record changed; reopen and try again.") }
        return try deleteLedgerRecord(noticeIDs: Set(tngNotices.filter { $0.expenseID == expected.id }.map(\.id)), expenseID: expected.id)
    }
    /// Those of the payments that can be deleted: one that is settled, lent and partly paid back, or claimed back holds on to others.
    func deletable(_ entries: [Expense]) -> [Expense] {
        var copy = self
        return entries.filter { entry in
            guard let current = copy.expenses.first(where: { $0.id == entry.id }) else { return false }
            return (try? copy.deleteLedgerExpense(current)) != nil
        }
    }
    /// All of them or none.
    mutating func deleteLedgerExpenses(_ expected: [Expense]) throws -> [DeletedLedgerRecord] {
        let known: Set<Expense.ID> = Set(expenses.filter { entry in expected.contains(entry) }.map(\.id))
        guard !expected.isEmpty, known.count == expected.count else { throw LedgerError.invalid("Record changed; reopen and try again.") }
        var copy = self
        var deleted: [DeletedLedgerRecord] = []
        for entry in expected {
            // Deleting one may have changed another: a payment back for both goes with the first.
            guard let current = copy.expenses.first(where: { $0.id == entry.id }) else { continue }
            deleted.append(try copy.deleteLedgerExpense(current))
        }
        self = copy
        return deleted
    }
    private mutating func deleteLedgerRecord(noticeIDs: Set<String>, expenseID: String?) throws -> DeletedLedgerRecord {
        if let expenseID, let entry = expenses.first(where: { $0.id == expenseID }) {
            try requireUnpaidLoan(entry)
            try requireUnlinkedReimbursement(entry)
        }
        var copy = self
        let notices = tngNotices.filter { noticeIDs.contains($0.id) || (expenseID != nil && $0.expenseID == expenseID) }
        guard notices.allSatisfy({ ($0.creditUses ?? []).isEmpty && $0.status != "creditReturn" }) else {
            throw LedgerError.invalid(tr("请先在收款分配中撤销余额使用记录。", "Undo credit uses from receipt allocations first.", "Batalkan penggunaan baki dalam agihan penerimaan dahulu."))
        }
        let repayments = Set(notices.flatMap { $0.repaymentIDs ?? [] })
        let affected = expenses.filter { $0.id == expenseID || ($0.reimbursement?.receipts.contains { noticeIDs.contains($0.noticeID ?? "") } ?? false) || $0.shares.contains { $0.repayments.contains { repayments.contains($0.id) } } }
        copy.expenses.removeAll { $0.id == expenseID }
        for e in copy.expenses.indices {
            copy.expenses[e].reimbursement?.receipts.removeAll { noticeIDs.contains($0.noticeID ?? "") }
        }
        for e in copy.expenses.indices {
            for s in copy.expenses[e].shares.indices {
                copy.expenses[e].shares[s].repayments.removeAll { repayments.contains($0.id) }
            }
        }
        let ids = Set(notices.map(\.id))
        copy.tngNotices.removeAll { ids.contains($0.id) }
        // Deleted income leaves every budget it was added to.
        let incomeKeys = Set(ids.map(IncomeSourceKey.notice))
        let allocations = copy.budgetAllocations.filter { incomeKeys.contains($0.source) }
        copy.budgetAllocations.removeAll { incomeKeys.contains($0.source) }
        let affectedIDs = Set(affected.map(\.id))
        let delta = DeletedLedgerRecord(notices: notices, before: affected, after: copy.expenses.filter { affectedIDs.contains($0.id) }, allocations: allocations)
        self = try copy.validated()
        return delta
    }
    mutating func restoreDeletedRecords(_ records: [DeletedLedgerRecord]) throws {
        var copy = self
        for record in records.reversed() {
            let ids = Set(record.before.map(\.id))
            let current = copy.expenses.filter { ids.contains($0.id) }
            guard current.count == record.after.count, current.allSatisfy({ record.after.contains($0) }),
                  !copy.tngNotices.contains(where: { n in record.notices.contains { $0.id == n.id } }),
                  !copy.incomes.contains(where: { entry in record.incomes.contains { $0.id == entry.id } }),
                  !copy.budgetAllocations.contains(where: { existing in record.allocations.contains { $0.id == existing.id || ($0.source == existing.source && $0.month == existing.month) } }) else {
                throw LedgerError.invalid(tr("关联账目已改变，无法安全撤销删除。", "Related entries changed; deletion cannot be safely undone.", "Rekod berkaitan berubah; pemadaman tidak dapat dibatalkan dengan selamat."))
            }
            copy.expenses.removeAll { ids.contains($0.id) }
            copy.expenses.append(contentsOf: record.before)
            copy.tngNotices.append(contentsOf: record.notices)
            copy.incomes.append(contentsOf: record.incomes)
            copy.budgetAllocations.append(contentsOf: record.allocations)
        }
        self = try copy.validated()
    }
}

extension Expense {
    var timeSourceSuffix: String {
        switch timeSource {
        case "received": return tr(" · 自动化接收时间", " · automation received time", " · masa automasi diterima")
        case "notification": return tr(" · 通知时间", " · notification time", " · masa notifikasi")
        case "supplied": return tr(" · 提供的交易时间", " · supplied transaction time", " · masa transaksi diberikan")
        case "edited": return tr(" · 已手动调整", " · edited", " · diubah")
        default: return ""
        }
    }
}
