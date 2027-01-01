import Foundation

func parseRate(_ input: String) throws -> Decimal {
    let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
    guard text.range(of: #"^\d{1,6}(\.\d{1,12})?$"#, options: .regularExpression) != nil,
          let value = Decimal(string: text, locale: Locale(identifier: "en_US_POSIX")), value > 0, value <= 100_000 else { throw LedgerError.invalid("汇率必须大于零。") }
    return value
}

// Accounting base is MYR. Existing integer cents and friend balances remain MYR.
enum Currency {
    static let codes = ["MYR", "SGD", "USD", "CNY", "THB", "IDR", "JPY", "KRW", "EUR", "GBP", "AUD", "HKD", "TWD"]
    static func scale(_ code: String) -> Int { ["JPY", "KRW"].contains(code) ? 1 : 100 }
    static func parse(_ text: String, code: String) throws -> Int {
        guard codes.contains(code) else { throw LedgerError.invalid("币种无效。") }
        let cents = try toCents(text)
        if scale(code) == 1 { guard cents % 100 == 0 else { throw LedgerError.invalid("此币种只接受整数金额。") }; return cents / 100 }
        return cents
    }
    static func input(_ minor: Int, _ code: String) -> String { scale(code) == 1 ? String(minor) : String(format: "%.2f", Double(minor) / 100) }
    /// For reading, with grouped thousands: "JPY 12,000", "USD 1,234.56".
    static func display(_ minor: Int, _ code: String) -> String {
        let amount = scale(code) == 1 ? groupedDigits(minor) : decimalAmount(minor)
        return signedAmount(code, amount)
    }
    /// The same on a page, where ringgit is written "RM" like every other amount in the app.
    static func shown(_ minor: Int, _ code: String) -> String { code == "MYR" ? money(minor) : display(minor, code) }
}
struct RateQuote: Codable, Equatable {
    var value: Decimal // MYR per 1 unit of foreign currency, never the inverse.
    var date: Date
    var source: String
    func validate() throws {
        guard !value.isNaN, value > 0, value <= 100_000, date.timeIntervalSince1970.isFinite else { throw LedgerError.invalid("汇率必须大于零。") }
    }
    var text: String { NSDecimalNumber(decimal: value).stringValue }
}
struct ForeignAmount: Codable, Equatable {
    var currency: String
    var minor: Int
    var quote: RateQuote
    func myrCents() throws -> Int {
        guard Currency.codes.contains(currency), currency != "MYR", minor > 0, minor <= 10_000_000_000 else { throw LedgerError.invalid("交易金额或日期无效。") }
        try quote.validate()
        var raw = Decimal(minor) / Decimal(Currency.scale(currency)) * quote.value * 100
        var rounded = Decimal()
        NSDecimalRound(&rounded, &raw, 0, .plain)
        guard !rounded.isNaN, rounded >= 1, rounded <= 10_000_000_000 else { throw LedgerError.invalid("换算金额超出范围或不足一仙。") }
        return NSDecimalNumber(decimal: rounded).intValue
    }
}

struct FXService {
    struct Response: Decodable { let base: String; let quote: String; let rate: Decimal; let date: String }
    static func fetch(_ currency: String) async throws -> RateQuote {
        guard Currency.codes.contains(currency), currency != "MYR",
              let url = URL(string: "https://api.frankfurter.dev/v2/rate/\(currency.lowercased())/myr") else { throw LedgerError.invalid("币种无效。") }
        var request = URLRequest(url: url); request.timeoutInterval = 15
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200, data.count < 100_000 else { throw LedgerError.invalid("无法获取汇率，请手动填写或稍后重试。") }
        let r = try JSONDecoder().decode(Response.self, from: data)
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = TimeZone(secondsFromGMT: 0); f.dateFormat = "yyyy-MM-dd"
        guard r.base.uppercased() == currency, r.quote.uppercased() == "MYR", let date = f.date(from: r.date) else { throw LedgerError.invalid("汇率服务返回的数据无效。") }
        let quote = RateQuote(value: r.rate, date: date, source: "Frankfurter"); try quote.validate(); return quote
    }
}

// Calendar month navigation must not drift from Jan 31 to Feb 28 to Mar 28.
func shiftedMonth(_ month: Date, by offset: Int, calendar: Calendar = .app) -> Date {
    guard let anchor = calendar.dateInterval(of: .month, for: month)?.start else { return month }
    return calendar.date(byAdding: .month, value: offset, to: anchor) ?? month
}
// New entries inherit the viewed month; existing entries always retain their own date.
func dateForNewExpense(in month: Date, now: Date = Date(), calendar: Calendar = .app) -> Date {
    if calendar.isDate(month, equalTo: now, toGranularity: .month) { return now }
    guard let interval = calendar.dateInterval(of: .month, for: month),
          let days = calendar.range(of: .day, in: .month, for: month) else { return month }
    let today = calendar.dateComponents([.day, .hour, .minute, .second], from: now)
    let day = min(today.day ?? 1, days.count)
    guard let target = calendar.date(byAdding: .day, value: day - 1, to: interval.start) else { return month }
    return calendar.date(bySettingHour: today.hour ?? 12, minute: today.minute ?? 0, second: today.second ?? 0, of: target) ?? target
}
/// The month the Overview and the Ledger show, as they remember it. This month is kept as "follow the calendar" rather
/// than as a date, so a new month shows by itself, and new entries get its date; another month stays until changed.
enum ShownMonth {
    static let followsCalendar: Double = 0
    static func date(_ stored: Double, now: Date = Date()) -> Date {
        stored == followsCalendar ? now : Date(timeIntervalSince1970: stored)
    }
    static func stored(_ month: Date, now: Date = Date(), calendar: Calendar = .app) -> Double {
        calendar.isDate(month, equalTo: now, toGranularity: .month) ? followsCalendar : month.timeIntervalSince1970
    }
}

struct AutomationEvent: Codable, Identifiable {
    var id = UUID().uuidString
    var date = Date() // Actual receipt/execution time, not transaction date.
    var source: String
    var outcome: String // saved / duplicate / checked / failed
    var detail: String
}
struct DuplicatePair: Identifiable {
    let first: Expense; let second: Expense
    var id: String { [first.id, second.id].sorted().joined(separator: "|") }
}
extension Ledger {
    func screenshotMatches(cents: Int, date: Date) -> Set<String> {
        guard cents > 0 else { return [] }
        let entries = expenses.filter { $0.cents == cents && Calendar.app.isDate($0.date, inSameDayAs: date) }.map { "expense:" + $0.id }
        let notices = tngNotices.filter {
            $0.cents == cents && Calendar.app.isDate($0.date, inSameDayAs: date) && $0.status != "ignored"
        }.map { "notice:" + $0.id }
        return Set(entries + notices)
    }
    func validateScreenshotImport(_ entry: Expense, acknowledged: Set<String>, forceReview: Bool = false) throws {
        guard entry.source == "交易截图" || forceReview else { return }
        guard !expenses.contains(where: { $0.id == entry.id }) else {
            throw reviewError("这张截图已导入，请查看已有账目。", "This screenshot was already imported. View the existing entry.", "Tangkapan skrin ini sudah diimport. Lihat rekod sedia ada.")
        }
        guard entry.bankAccountID != nil, entry.paidByFriend == nil, entry.foreign == nil,
              entry.date <= Date(), screenshotMatches(cents: entry.cents, date: entry.date).isSubset(of: acknowledged) else {
            throw reviewError("请核对重复记录、付款账户、日期及马币金额后再保存。", "Review matching records, payment account, date and MYR amount before saving.", "Semak rekod sepadan, akaun bayaran, tarikh dan amaun MYR sebelum menyimpan.")
        }
    }
}

func friendKey(_ name: String) -> String { name.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ").lowercased() }
func reviewError(_ zh: String, _ en: String, _ ms: String) -> LedgerError { .invalid(tr(zh, en, ms)) }

struct FuelEstimate {
    let distance: Decimal; let litresPer100km: Decimal; let pricePerLitre: Decimal; let parking: Int; let toll: Int
    func total() throws -> Int {
        guard distance > 0, distance <= 100_000, litresPer100km > 0, litresPer100km <= 100, pricePerLitre > 0, pricePerLitre <= 1000,
              parking >= 0, parking <= 100_000_000, toll >= 0, toll <= 100_000_000 else { throw LedgerError.invalid("交易金额或日期无效。") }
        var raw = distance * litresPer100km * pricePerLitre + Decimal(parking + toll)
        var rounded = Decimal(); NSDecimalRound(&rounded, &raw, 0, .plain)
        return NSDecimalNumber(decimal: rounded).intValue // km * L/100km * RM/L * 100 sen
    }
}

struct RestorePreview: Identifiable {
    let id = UUID()
    let data: Data
    let ledger: Ledger
    init(data: Data) throws { self.ledger = try LocalStore.decode(data); self.data = data }
}

import UserNotifications
import UIKit
import PhotosUI

struct CustomCategory: Codable, Identifiable, Equatable {
    var id = UUID().uuidString
    var name: String
    var icon: String = "tag.fill"
    var color: String = "teal"
    static let icons = ["tag.fill", "book.fill", "airplane", "cross.case.fill", "pawprint.fill", "house.fill", "gift.fill", "sportscourt.fill", "car.fill", "heart.fill",
                        "cart.fill", "cup.and.saucer.fill", "tshirt.fill", "graduationcap.fill", "gamecontroller.fill", "fuelpump.fill", "bolt.fill", "wifi", "scissors", "leaf.fill"]
    static let colors = ["teal", "blue", "purple", "pink", "orange", "green"]
    func validate() throws {
        guard !id.isEmpty, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, name.count <= 30,
              Self.icons.contains(icon), Self.colors.contains(color) else { throw LedgerError.invalid("付款或分账数据无效。") }
    }
}
struct TripDefaults: Codable, Equatable {
    var consumption: String
    var price: String
    var companions: [String]
    var includeDriver: Bool
    func validate() throws {
        let c = try parseRate(consumption), p = try parseRate(price)
        guard c <= 100, p <= 1000, companions.count <= 20,
              companions.allSatisfy({ !friendKey($0).isEmpty && $0.count <= 80 }),
              Set(companions.map(friendKey)).count == companions.count else {
            throw reviewError("请检查油耗、油价和朋友姓名，姓名不能重复。", "Check fuel use, price and unique friend names.", "Semak penggunaan minyak, harga dan nama rakan yang unik.")
        }
    }
}
struct TravelBook: Codable, Identifiable, Equatable {
    var id = UUID().uuidString
    var name: String
    var destination: String = ""
    var start: Date = Date()
    var end: Date = Date()
    var budget: Int = 0
    var companions: [String] = []
    func validate() throws {
        guard !id.isEmpty, id.count <= 200, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              name.count <= 100, destination.count <= 500, start.timeIntervalSince1970.isFinite,
              end.timeIntervalSince1970.isFinite, start <= end, (0...10_000_000_000).contains(budget),
              companions.count <= 50, companions.allSatisfy({ !$0.isEmpty && $0.count <= 80 }),
              Set(companions.map(friendKey)).count == companions.count else {
            throw LedgerError.invalid(tr("请检查旅行名称、日期、预算与同行人。", "Check trip name, dates, budget and companions.", "Semak nama, tarikh, bajet dan teman perjalanan."))
        }
    }
}
extension Ledger {
    func validateTrips() throws {
        guard trips.count <= 500, Set(trips.map(\.id)).count == trips.count else { throw LedgerError.invalid("Invalid trips") }
        for trip in trips { try trip.validate() }
        let ids = Set(trips.map(\.id))
        guard expenses.allSatisfy({ $0.tripID == nil || ids.contains($0.tripID!) }) else { throw LedgerError.invalid("Unknown trip") }
    }
    func dailyBudgetSpending(in month: Date) -> Int {
        expenses.filter { $0.countsTowardDailyBudget && monthKey($0.date) == monthKey(month) }.reduce(0) { $0 + $1.personalSpending }
    }
    func tripSpending(_ id: String) -> Int {
        expenses.filter { $0.tripID == id }.reduce(0) { $0 + $1.personalSpending }
    }
    mutating func saveTrip(_ trip: TravelBook) throws {
        try trip.validate()
        if let index = trips.firstIndex(where: { $0.id == trip.id }) { trips[index] = trip }
        else { trips.append(trip) }
    }
    mutating func assignTrip(_ tripID: String?, expenseIDs: Set<String>) throws {
        guard tripID == nil || trips.contains(where: { $0.id == tripID }) else { throw LedgerError.invalid("Unknown trip") }
        guard expenseIDs.isSubset(of: Set(expenses.map(\.id))) else { throw LedgerError.invalid("Entry changed. Reopen it.") }
        for index in expenses.indices where expenseIDs.contains(expenses[index].id) { expenses[index].tripID = tripID }
    }
    /// Deletes a travel book. Its entries stay in the ledger and return to everyday spending
    /// and the monthly budget; nothing else changes.
    mutating func deleteTrip(_ id: String) throws {
        guard let index = trips.firstIndex(where: { $0.id == id }) else {
            throw reviewError("这个旅行账本已删除。", "This travel book was already deleted.", "Buku perjalanan ini telah dipadam.")
        }
        trips.remove(at: index)
        for e in expenses.indices where expenses[e].tripID == id { expenses[e].tripID = nil }
    }
}
extension Ledger {
    var categoryNames: [String] { categories + customCategories.map(\.name) }
    mutating func saveCategory(_ category: CustomCategory) throws {
        var value = category; value.name = value.name.trimmingCharacters(in: .whitespacesAndNewlines)
        try value.validate()
        guard !(categories + customCategories.filter { $0.id != value.id }.map(\.name)).map(friendKey).contains(friendKey(value.name)) else {
            throw reviewError("分类名称已存在。", "Category name already exists.", "Nama kategori sudah wujud.")
        }
        if let i = customCategories.firstIndex(where: { $0.id == value.id }) {
            let old = customCategories[i].name
            for j in expenses.indices {
                if expenses[j].category == old { expenses[j].category = value.name }
                if var parts = expenses[j].categoryAllocations {
                    for k in parts.indices where parts[k].category == old { parts[k].category = value.name }
                    expenses[j].categoryAllocations = parts
                }
                if var items = expenses[j].items {
                    for k in items.indices where items[k].category == old { items[k].category = value.name }
                    expenses[j].items = items
                }
            }
            for j in recurring.indices where recurring[j].category == old { recurring[j].category = value.name }
            for key in Array(merchantCategories.keys) where merchantCategories[key] == old { merchantCategories[key] = value.name }
            customCategories[i] = value
        } else { customCategories.append(value) }
    }
    mutating func deleteCategory(_ id: String) throws {
        guard let value = customCategories.first(where: { $0.id == id }) else { return }
        guard !expenses.contains(where: { $0.hasCategory(value.name) }), !recurring.contains(where: { $0.category == value.name }), !merchantCategories.values.contains(value.name) else {
            throw reviewError("此分类仍被账目、固定消费或商户规则使用，请先修改这些记录的分类。", "This category is used by entries, schedules or merchant rules. Reassign them before deleting it.", "Kategori digunakan oleh rekod, jadual atau peraturan peniaga. Tukar kategori dahulu.")
        }
        customCategories.removeAll { $0.id == id }
    }
    func spending(in month: Date, category: String? = nil) -> Int {
        expenses.filter { monthKey($0.date) == monthKey(month) }.reduce(0) { total, entry in
            total + (category.map { entry.personalAmount(category: $0) } ?? entry.personalSpending)
        }
    }
}
func optionalMoney(_ value: String) throws -> Int? {
    let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
    if text.isEmpty { return nil }
    if text == "0" || text == "0.00" { return 0 }
    return try toCents(text)
}
extension Ledger {
    func canQuickCategorise(_ entry: Expense) -> Bool {
        (entry.items ?? []).isEmpty && entry.refunded == 0 && !hasActiveSettlement(expenseID: entry.id)
    }
    mutating func categorise(_ expected: [Expense], as category: String, remember: Bool) throws {
        guard !expected.isEmpty, Set(expected.map(\.id)).count == expected.count,
              categoryNames.contains(category), expected.allSatisfy({ old in
                  expenses.contains(old) && canQuickCategorise(old)
              }) else {
            throw reviewError("账目已改变或不能快捷改分类，请重新选择。", "Entries changed or cannot be quickly categorised. Select them again.", "Rekod berubah atau tidak boleh dikategorikan dengan cepat. Pilih semula.")
        }
        let ids = Set(expected.map(\.id))
        for i in expenses.indices where ids.contains(expenses[i].id) { expenses[i].category = category }
        if remember {
            for entry in expected where !friendKey(entry.merchant).isEmpty { merchantCategories[friendKey(entry.merchant)] = category }
        }
    }
}

struct LedgerFilter: Hashable {
    var category = ""
    var source = ""
    var minimum = ""
    var maximum = ""
    /// An account's id, or `noAccount` for what no account counts.
    var account = ""
    static let noAccount = "none"
    func takes(account id: String?) -> Bool {
        if account.isEmpty { return true }
        return account == Self.noAccount ? id == nil : id == account
    }
    /// A friend's payment left none of my accounts.
    func takes(_ entry: Expense) -> Bool {
        account.isEmpty || (entry.paidByFriend == nil && takes(account: entry.bankAccountID))
    }
    func validate() throws {
        let low = try optionalMoney(minimum), high = try optionalMoney(maximum)
        if let low, let high, low > high { throw reviewError("最低金额不能高于最高金额。", "Minimum cannot exceed maximum.", "Minimum tidak boleh melebihi maksimum.") }
    }
    var active: Bool { self != LedgerFilter() }
}

// Quote every cell and neutralize formula-like user strings for spreadsheet applications.
func csvCell(_ value: String) -> String {
    let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
    let formula = trimmed.first.map { "=+-@".contains($0) } ?? false
    let safe = formula || value.hasPrefix("\t") || value.hasPrefix("\r") ? "'" + value : value
    return "\"" + safe.replacingOccurrences(of: "\"", with: "\"\"") + "\""
}
func csvData(_ rows: [[String]]) -> Data {
    let text = "\u{FEFF}" + rows.map { $0.map(csvCell).joined(separator: ",") }.joined(separator: "\r\n") + "\r\n"
    return Data(text.utf8)
}
extension Ledger {
    func csv(month: Date?, splits: Bool) -> Data {
        let entries = expenses.filter { month == nil || monthKey($0.date) == monthKey(month!) }.sorted { $0.date < $1.date }
        let formatter = ISO8601DateFormatter()
        var rows: [[String]]
        if splits {
            rows = [["expense_id", "date", "merchant", "category", "friend", "share_MYR", "refund_MYR", "repaid_MYR", "returned_MYR", "owed_MYR", "payable_back_MYR", "payer", "share_owner", "settled_MYR"]]
            let balances = Dictionary(friendDebtItems.map { ($0.id, $0.balance) }, uniquingKeysWith: { first, _ in first })
            for e in entries {
                for s in e.shares {
                    let balance = balances[FriendDebtItem.key(e.id, s.id)] ?? 0
                    let settled = e.paidByFriend == nil ? abs(s.owed - balance) : 0
                    rows.append([e.id, formatter.string(from: e.date), e.merchant, e.categorySummary, s.name, Currency.input(s.cents, "MYR"), Currency.input(s.refunded, "MYR"), Currency.input(s.repaid, "MYR"), Currency.input(s.returned, "MYR"), Currency.input(max(0, balance), "MYR"), Currency.input(max(0, -balance), "MYR"), e.payerLabel, s.name, Currency.input(settled, "MYR")])
                }
                if let payer = e.paidByFriend {
                    let balance = balances[FriendDebtItem.key(e.id, nil)] ?? 0
                    rows.append([e.id, formatter.string(from: e.date), e.merchant, e.categorySummary, payer, Currency.input(e.personal + e.personalRefund, "MYR"), Currency.input(e.personalRefund, "MYR"), "0.00", "0.00", Currency.input(max(0, balance), "MYR"), Currency.input(max(0, -balance), "MYR"), payer, "me", Currency.input(abs(-e.owingToPayer - balance), "MYR")])
                }
            }
        } else {
            rows = [["expense_id", "date", "merchant", "category", "source", "paid_MYR", "refund_MYR", "personal_net_MYR", "original_currency", "original_amount", "rate_to_MYR", "category_allocations_MYR", "note", "tags", "payer", "paid_from_my_account_MYR", "items_MYR", "entry_description", "reimbursement_recipient", "reimbursement_claimed_MYR", "reimbursement_received_MYR", "reimbursement_outstanding_MYR", "personal_spending_MYR", "reimbursement_receipts", "charges_currency", "subtotal_before_charges", "sst_percent", "service_charge_percent", "sst_amount", "service_charge_amount", "rounding_adjustment"]]
            for e in entries {
                let currency = e.foreign?.currency ?? "MYR"
                let amount = Currency.input(e.foreign?.minor ?? e.cents, currency)
                let allocationText = e.allocatedCategories.map { $0.category + ":" + Currency.input($0.cents, "MYR") }.joined(separator: "; ")
                let itemText = (e.items ?? []).map { item in
                    var text = item.name + ":" + Currency.input(item.cents, "MYR") + ":" + item.category
                    if item.quantity != nil { text += ":\(item.count)x" + Currency.input(item.unitCents, "MYR") }
                    if let owner = item.ownership { text += ":" + owner.label }
                    return text
                }.joined(separator: "; ")
                var row = [e.id, formatter.string(from: e.date), e.merchant, e.categorySummary, sourceLabel(e.source), Currency.input(e.cents, "MYR"), Currency.input(e.refunded, "MYR"), Currency.input(e.personal, "MYR"), currency, amount, e.foreign?.quote.text ?? "1", allocationText, e.note ?? "", (e.tags ?? []).joined(separator: "; "), e.payerLabel, Currency.input(e.paidFromMyAccount, "MYR"), itemText, e.entryDescription ?? ""]
                let claim = e.reimbursement
                row += [claim?.recipient ?? "", Currency.input(claim?.cents ?? 0, "MYR"), Currency.input(claim?.received ?? 0, "MYR"),
                        Currency.input(claim?.outstanding ?? 0, "MYR"), Currency.input(e.personalSpending, "MYR"),
                        (claim?.receipts ?? []).map { $0.id + ":" + formatter.string(from: $0.date) + ":" + Currency.input($0.cents, "MYR") }.joined(separator: "; ")]
                if let charges = e.charges, let calculation = try? charges.breakdown() {
                    row += [charges.currency, Currency.input(charges.subtotal, charges.currency),
                            ExpenseCharges.percentText(charges.sstBasisPoints), ExpenseCharges.percentText(charges.serviceBasisPoints),
                            Currency.input(calculation.sst, charges.currency), Currency.input(calculation.service, charges.currency), Currency.input(charges.roundingMinor ?? 0, charges.currency)]
                } else {
                    row += Array(repeating: "", count: 7)
                }
                rows.append(row)
            }
        }
        return csvData(rows)
    }
}

extension Ledger {
    func filteredEntries(in month: Date, search: String, filter: LedgerFilter) throws -> [Expense] {
        try filter.validate()
        let low = try optionalMoney(filter.minimum), high = try optionalMoney(filter.maximum)
        let period = monthKey(month)
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return expenses.filter { e in
            guard monthKey(e.date) == period,
                  filter.category.isEmpty || e.hasCategory(filter.category),
                  filter.source.isEmpty || filter.source == e.source, filter.takes(e) else { return false }
            if let low, e.cents < low { return false }
            if let high, e.cents > high { return false }
            return query.isEmpty || Self.searchMatches(e, query: query)
        }.sorted { $0.date > $1.date }
    }

    /// Whether a search names this amount: "12" finds RM12.00 to RM12.99, and "12.5" or "RM 12.50" finds RM12.50.
    static func amountMatches(_ query: String, _ cents: Int) -> Bool {
        var text: String = query.uppercased()
        for mark in ["RM", "MYR", ",", " "] { text = text.replacingOccurrences(of: mark, with: "") }
        guard !text.isEmpty, text.count <= 14, text.allSatisfy({ $0.isASCII && ($0.isNumber || $0 == ".") }) else { return false }
        let amount: Int = abs(cents)
        let whole: String = String(amount / 100)
        return text.contains(".") ? String(format: "%@.%02d", whole, amount % 100).hasPrefix(text) : whole == text
    }
    /// What a Ledger search looks at: merchant, description, category, item names, note, tags, friends and the amount.
    static func searchMatches(_ e: Expense, query: String) -> Bool {
        var texts: [String] = [e.merchant, e.entryDescription ?? "", e.categorySummary, e.note ?? "", e.paidByFriend ?? ""]
        texts += (e.items ?? []).map(\.name)
        texts += e.tags ?? []
        texts += e.shares.map(\.name)
        if texts.contains(where: { $0.localizedCaseInsensitiveContains(query) }) { return true }
        return amountMatches(query, e.cents) || amountMatches(query, e.purchaseDisplayCents)
    }

    /// A search's matches outside the month on screen, newest first, so a payment is found whichever month it was
    /// in. The category, source and amount filters still apply. A single Latin letter or digit would match almost
    /// everything, so other months are searched from two characters, or one Chinese character.
    func searchOtherMonths(excluding month: Date, search: String, filter: LedgerFilter, provider: String = "all", limit: Int = 50) throws -> [Expense] {
        let query: String = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let wide: Bool = query.unicodeScalars.contains { !$0.isASCII }
        guard query.count >= 2 || (wide && !query.isEmpty) else { return [] }
        try filter.validate()
        let low = try optionalMoney(filter.minimum), high = try optionalMoney(filter.maximum)
        let period: String = monthKey(month)
        var found: [Expense] = []
        for e in expenses where monthKey(e.date) != period {
            guard filter.category.isEmpty || e.hasCategory(filter.category),
                  filter.source.isEmpty || filter.source == e.source, filter.takes(e),
                  provider == "all" || e.source == provider else { continue }
            if let low, e.cents < low { continue }
            if let high, e.cents > high { continue }
            if Self.searchMatches(e, query: query) { found.append(e) }
        }
        found.sort { $0.date > $1.date }
        return Array(found.prefix(limit))
    }
}

/// One month of a search's matches outside the month on screen.
struct LedgerOtherMonth: Identifiable {
    let id: String
    let month: Date
    let entries: [Expense]
    /// Newest month first, entries newest first within each.
    static func grouped(_ entries: [Expense]) -> [LedgerOtherMonth] {
        var order: [String] = []
        var byMonth: [String: [Expense]] = [:]
        for entry in entries {
            let key: String = monthKey(entry.date)
            if byMonth[key] == nil { order.append(key) }
            byMonth[key, default: []].append(entry)
        }
        var groups: [LedgerOtherMonth] = []
        for key in order {
            let list: [Expense] = byMonth[key] ?? []
            guard let first = list.first else { continue }
            groups.append(LedgerOtherMonth(id: key, month: first.date, entries: list))
        }
        return groups
    }
}

// Reference data is refreshed on use; stored transactions keep their original quotes.
actor AutomaticRates {
    static let shared = AutomaticRates()
    private var last: [String: Date] = [:]
    func refresh(_ code: String, force: Bool = false) async throws -> RateQuote? {
        guard code != "MYR" else { return nil }
        let cached = try LocalStore.shared.read().rates[code]
        if !force, let cached, Date().timeIntervalSince(last[code] ?? .distantPast) < 3600 { return cached }
        do {
            let quote = try await FXService.fetch(code)
            try LocalStore.shared.change { $0.rates[code] = quote }
            last[code] = Date()
            return quote
        } catch {
            // Keep the dated cache available, but surface refresh failures to interactive screens.
            throw error
        }
    }
    func refreshSaved() async {
        guard let ledger = try? LocalStore.shared.read() else { return }
        let codes = Set(Array(ledger.rates.keys) + ledger.recurring.filter { $0.active }.map(\.currency)).filter { $0 != "MYR" }
        for code in codes {
            guard !Task.isCancelled else { return }
            _ = try? await refresh(code)
        }
    }
}
struct FuelQuote: Codable {
    let price: Decimal
    let effective: String
    let fetched: Date
}
struct FuelPriceService {
    static let types = ["ron95", "ron95_budi95", "ron97", "diesel", "diesel_eastmsia"]
    static func label(_ type: String) -> String {
        switch type {
        case "ron95_budi95": return "RON95 · BUDI95"
        case "ron97": return "RON97"
        case "diesel": return tr("柴油 · 西马", "Diesel · Peninsular", "Diesel · Semenanjung")
        case "diesel_eastmsia": return tr("柴油 · 东马", "Diesel · East Malaysia", "Diesel · Malaysia Timur")
        default: return tr("RON95 · 普通价格", "RON95 · market price", "RON95 · harga pasaran")
        }
    }
    static func cached(_ type: String) -> FuelQuote? {
        guard let data = UserDefaults.standard.data(forKey: "fuelQuote." + type) else { return nil }
        return try? JSONDecoder().decode(FuelQuote.self, from: data)
    }
    static func fetch(_ type: String) async throws -> FuelQuote {
        guard types.contains(type) else { throw LedgerError.invalid("Invalid fuel type") }
        if let q = cached(type), Date().timeIntervalSince(q.fetched) < 3600 { return q }
        var parts = URLComponents(string: "https://api.data.gov.my/data-catalogue")!
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = TimeZone(identifier: "Asia/Kuala_Lumpur"); f.dateFormat = "yyyy-MM-dd"
        parts.queryItems = [URLQueryItem(name: "id", value: "fuelprice"), URLQueryItem(name: "filter", value: "level@series_type"), URLQueryItem(name: "sort", value: "-date"), URLQueryItem(name: "limit", value: "1"), URLQueryItem(name: "date_end", value: f.string(from: Date()) + "@date")]
        var request = URLRequest(url: parts.url!); request.timeoutInterval = 15
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200, data.count < 100_000,
              let rows = try JSONSerialization.jsonObject(with: data) as? [[String: Any]],
              let row = rows.first, row["series_type"] as? String == "level",
              let number = row[type] as? NSNumber, let date = row["date"] as? String,
              f.date(from: String(date.prefix(10))) != nil else { throw reviewError("官方油价暂不可用，请稍后再试。", "Official fuel prices are unavailable. Try again later.", "Harga minyak rasmi tidak tersedia. Cuba lagi.") }
        let value = number.decimalValue
        guard value > 0, value < 100 else { throw LedgerError.invalid("Invalid fuel price") }
        let quote = FuelQuote(price: value, effective: String(date.prefix(10)), fetched: Date())
        UserDefaults.standard.set(try JSONEncoder().encode(quote), forKey: "fuelQuote." + type)
        return quote
    }
}
struct ReceiptCalculation {
    static func percentCharge(base: Int, percent: Decimal) throws -> Int {
        guard base >= 0, base <= 10_000_000_000, percent >= 0, percent <= 100 else { throw LedgerError.invalid("Invalid receipt percentage") }
        var value = Decimal(base) * percent / 100
        var rounded = Decimal(); NSDecimalRound(&rounded, &value, 0, .plain)
        return NSDecimalNumber(decimal: rounded).intValue
    }
    static func total(subtotal: Int, tax: Int, service: Int, discount: Int) throws -> Int {
        guard [subtotal, tax, service, discount].allSatisfy({ $0 >= 0 && $0 <= 10_000_000_000 }), subtotal > 0 else { throw LedgerError.invalid("Invalid receipt amount") }
        let total = subtotal + tax + service - discount
        guard total > 0, total <= 10_000_000_000 else { throw LedgerError.invalid("Invalid receipt total") }
        return total
    }
}

/// Offline extraction of explicit MYR amounts and relative durations; not generative AI.
struct LocalSavingsDraft {
    var name: String
    var amount: String = ""
    var monthly: String = ""
    var months: Int = 0
    static func parse(_ input: String) -> LocalSavingsDraft {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        var draft = LocalSavingsDraft(name: String(text.prefix(80)))
        let ns = text as NSString
        let foreign = text.range(of: #"(?i)\b(USD|SGD|CNY|EUR|GBP)\b|美元|新币|人民币|欧元|£|\$"#, options: .regularExpression) != nil
        if !foreign, let regex = try? NSRegularExpression(pattern: #"(?i)(?:RM|MYR)\s*([0-9]{1,3}(?:,[0-9]{3})+(?:\.[0-9]{1,2})?|[0-9]{1,8}(?:\.[0-9]{1,2})?)(?![\d.]|,[0-9])"#) {
            var targets: [String] = []; var monthlyValues: [String] = []
            for match in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                let value = ns.substring(with: match.range(at: 1)).replacingOccurrences(of: ",", with: "")
                guard (try? toCents(value)) != nil else { continue }
                let start = max(0, match.range.location - 24)
                let prefix = ns.substring(with: NSRange(location: start, length: match.range.location - start))
                let end = NSMaxRange(match.range)
                let suffix = ns.substring(with: NSRange(location: end, length: min(18, ns.length-end)))
                let monthlyBefore = prefix.range(of: #"(?i)(?:每月|monthly|sebulan)[^\d,，;；。]{0,12}$"#, options: .regularExpression) != nil
                let monthlyAfter = suffix.range(of: #"(?i)^\s*(?:per month|a month|monthly|sebulan|/month|/月)"#, options: .regularExpression) != nil
                if monthlyBefore || monthlyAfter { monthlyValues.append(value) } else { targets.append(value) }
            }
            if targets.count == 1 { draft.amount = targets[0] }
            if monthlyValues.count == 1 { draft.monthly = monthlyValues[0] }
        }
        let words = ["一":1,"二":2,"两":2,"三":3,"四":4,"五":5,"六":6,"七":7,"八":8,"九":9,"十":10,"十二":12,"one":1,"two":2,"three":3,"six":6,"twelve":12,"satu":1,"dua":2,"tiga":3,"enam":6]
        if let regex = try? NSRegularExpression(pattern: #"(?i)(?<![\d/.-])(\d{1,3}|十二|[一二两三四五六七八九十]|one|two|three|six|twelve|satu|dua|tiga|enam)\s*(个月|月|months?\b|bulan\b|年|years?\b|tahun\b)"#) {
            let matches = regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
            if matches.count == 1, let match = matches.first {
                let number = ns.substring(with: match.range(at: 1)).lowercased()
                let unit = ns.substring(with: match.range(at: 2)).lowercased()
                let years = unit == "年" || unit.hasPrefix("year") || unit == "tahun"
                let n = (Int(number) ?? words[number] ?? 0) * (years ? 12 : 1)
                if (1...1200).contains(n) { draft.months = n }
            }
        }
        // Absolute calendar dates must be chosen explicitly in the date picker.
        if text.range(of: #"\d{4}[-/年]"#, options: .regularExpression) != nil { draft.months = 0 }
        return draft
    }
}
