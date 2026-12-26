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

struct ScannedReceipt {
    var merchantAddress = ""
    var merchantPhone = ""
    struct Item: Identifiable {
        var id = UUID()
        var name: String
        var amount: String
        var people: Set<UUID> = []
        var quantity = ""
        var unitPrice = ""
        var category = "其他"
    }
    var merchant = ""
    var date: Date?
    var subtotal = ""
    var tax = ""
    var service = ""
    var discount = ""
    var rounding = ""
    var total = ""
    var items: [Item] = []
    var scanNotice = ""
    /// The currency printed on the receipt; amounts above are in it. Ringgit when none shows.
    var currency = "MYR"

    static func receiptDate(_ text: String) -> Date? {
        let formats = [(#"\b\d{4}-\d{1,2}-\d{1,2}\b"#, "yyyy-M-d"),
                       (#"\b\d{1,2}/\d{1,2}/\d{4}\b"#, "d/M/yyyy"),
                       (#"\b\d{1,2}-\d{1,2}-\d{4}\b"#, "d-M-yyyy"),
                       (#"\b\d{1,2}/\d{1,2}/\d{2}\b"#, "d/M/yy"),
                       (#"\b\d{1,2}[ -][A-Za-z]{3}[ -]\d{2,4}\b"#, "d MMM yy")]
        for (pattern, format) in formats {
            guard let range = text.range(of: pattern, options: .regularExpression) else { continue }
            let value = String(text[range]).replacingOccurrences(of: "-", with: format.contains("MMM") ? " " : "-")
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.calendar = Calendar(identifier: .gregorian)
            formatter.isLenient = false
            formatter.dateFormat = format
            formatter.twoDigitStartDate = Calendar(identifier: .gregorian).date(from: DateComponents(year: 2000, month: 1, day: 1))
            if let date = formatter.date(from: value) { return date }
        }
        return nil
    }

    static func parse(_ text: String) -> ScannedReceipt {
        var result = ScannedReceipt()
        result.currency = ReceiptCurrency.detect(text) ?? "MYR"
        let lines = text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        result.merchant = lines.first(where: { $0.rangeOfCharacter(from: .letters) != nil }) ?? ""
        let dated = lines.filter { $0.lowercased().contains("date") && !$0.lowercased().contains("printed") }
        result.date = (dated + lines).compactMap { receiptDate($0) }.first
        let regex = try! NSRegularExpression(pattern: #"(?<![\d.,])([+-]?(?:\d[\d,.]*)?[.,]\d{2})(?!\d)"#)
        // "2 x 4.20", "3 @ RM1.50", "0.856 x 12.90": how many and the price of one.
        let quantityRegex = try! NSRegularExpression(pattern: #"(?i)(?<![\d.,])(\d{1,4}(?:\.\d{1,3})?)\s*(?:pcs?|ea|units?)?\s*[x×@*]\s*(?:rm\s*)?(\d{1,8}[.,]\d{2})(?!\d)"#)
        /// A line of amounts only, once quantities, RM and a trailing tax code ("S", "SR", "Z") are set aside.
        func amountsOnly(_ text: String) -> Bool {
            var stripped: String = quantityRegex.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: " ")
            stripped = stripped.replacingOccurrences(of: "RM", with: "", options: .caseInsensitive)
            stripped = stripped.replacingOccurrences(of: #"\s[A-Za-z]{1,2}\s*$"#, with: "", options: .regularExpression)
            return stripped.rangeOfCharacter(from: .letters) == nil
        }
        var inItems = false
        var finishedItems = false
        var pendingName = ""
        var pendingField = ""
        var totalPriority = 0
        func field(_ line: String) -> String {
            let l = line.lowercased().replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            // "TOTAL SAVINGS 5.00" under the total is what was saved, not what was paid.
            if l.contains("total"), l.range(of: #"\b(?:savings?|saved|jimat|penjimatan)\b"#, options: .regularExpression) != nil { return "savings" }
            if l.contains("rounding") || l.contains("round off") { return "rounding" }
            if l.contains("sub total") || l.contains("subtotal") { return "subtotal" }
            if l.contains("net total") || l.contains("grand total") || l.contains("amt due") || l.contains("amount due") { return "final" }
            if l.contains("service") || l.contains("srv chg") || l.contains("svc chg") { return "service" }
            if l.range(of: #"\b(sst|gst|tax)\b"#, options: .regularExpression) != nil { return "tax" }
            if l.contains("discount") || l.range(of: #"\bdisc\b"#, options: .regularExpression) != nil { return "discount" }
            if l.contains("bill amount") { return "subtotal" }
            if l.contains("total") && !l.contains("qty") && !l.contains("quantity") { return "total" }
            return ""
        }
        /// Whether a subtotal or total is still to come: a discount before it belongs to an item.
        func totalFollows(_ index: Int) -> Bool {
            var next: Int = index + 1
            while next < lines.count {
                let kind: String = field(lines[next])
                if kind == "subtotal" || kind == "total" || kind == "final" { return true }
                next += 1
            }
            return false
        }
        for (lineIndex, line) in lines.enumerated() {
            let lower = line.lowercased()
            if receiptDate(line) != nil || lower.contains("printed") { continue }
            if lower.contains("description") || lower.contains("item name") || lower == "qty" || lower.contains("unit price") {
                inItems = true; pendingName = ""; continue
            }
            if lower == "amount (rm)" || lower == "amount" || lower == "price" { continue }
            // Registration numbers, contact details and table numbers are not purchases. Whole words only,
            // so "VEGETABLE OIL" and "NUTELLA" are kept. "TAX INVOICE" and "SST REG NO" headings are not the tax line.
            if lower.contains("sst#") || lower.contains("gst id") || lower.contains("check:") || lower.contains("cover:") || lower.contains("www.") || lower.contains("@gmail") { continue }
            if lower.range(of: #"\btel\b|\btable\b"#, options: .regularExpression) != nil { continue }
            if lower.range(of: #"\b(?:tax|sst|gst)\s*(?:invoice|inv|reg|registration|no|id|number)\b"#, options: .regularExpression) != nil { continue }
            let kind = field(line)
            let matches = regex.matches(in: line, range: NSRange(line.startIndex..., in: line))
            guard let last = matches.last, let range = Range(last.range(at: 1), in: line) else {
                if !kind.isEmpty {
                    pendingField = kind; pendingName = ""
                    // A promotion printed under an item, before the subtotal, doesn't end the items.
                    let inlineDiscount: Bool = kind == "discount" && !result.items.isEmpty && totalFollows(lineIndex)
                    if !inlineDiscount { finishedItems = true }
                    continue
                }
                if !finishedItems && line.rangeOfCharacter(from: .letters) != nil && !lower.contains("amount") {
                    let next = lineIndex + 1 < lines.count ? lines[lineIndex + 1] : ""
                    let nextHasAmount = regex.firstMatch(in: next, range: NSRange(next.startIndex..., in: next)) != nil
                    let nextIsNumbers = amountsOnly(next)
                    if nextHasAmount && nextIsNumbers {
                        // A name over its "2 x 4.20  8.40" line, even on receipts without column headings.
                        pendingName = pendingName.isEmpty ? line : pendingName + " " + line
                    } else if !inItems {
                        // Shop details above the items.
                    } else if pendingName.isEmpty, let i = result.items.indices.last {
                        result.items[i].name += " " + line
                    } else { pendingName = pendingName.isEmpty ? line : pendingName + " " + line }
                }
                continue
            }
            let token = String(line[range])
            guard let decimal = token.lastIndex(where: { $0 == "." || $0 == "," }) else { continue }
            let integer = token[..<decimal].filter(\.isNumber)
            let value = (token.hasPrefix("-") ? "-" : "") + (integer.isEmpty ? "0" : String(integer)) + "." + token[token.index(after: decimal)...]
            let effective = kind.isEmpty ? pendingField : kind
            pendingField = ""
            if effective == "discount", !finishedItems, let last = result.items.indices.last, totalFollows(lineIndex) {
                // A promotion under an item lowers that item; the items after it still count.
                let unsigned: String = value.hasPrefix("-") ? String(value.dropFirst()) : value
                if let off = try? toCents(unsigned), let before = try? toCents(result.items[last].amount), off > 0, off < before {
                    result.items[last].amount = Currency.input(before - off, "MYR")
                    continue
                }
            }
            if !effective.isEmpty {
                finishedItems = true; pendingName = ""
                switch effective {
                case "subtotal": result.subtotal = value
                case "tax": result.tax = value
                case "service": result.service = value
                case "discount": result.discount = value
                case "rounding": result.rounding = value
                case "final": result.total = value; totalPriority = 2
                case "total": if totalPriority < 2 { result.total = value; totalPriority = 1 }
                default: break
                }
                continue
            }
            guard !finishedItems else { continue }
            let firstRange = Range(matches[0].range(at: 1), in: line)!
            var labelEnd: String.Index = firstRange.lowerBound
            var quantity = ""
            var unitPrice = ""
            if let found = quantityRegex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
               let whole = Range(found.range, in: line), let count = Range(found.range(at: 1), in: line),
               let price = Range(found.range(at: 2), in: line) {
                // The name ends where "2 x 4.20" begins; the line total is the last amount.
                if whole.lowerBound < labelEnd { labelEnd = whole.lowerBound }
                quantity = String(line[count])
                unitPrice = String(line[price]).replacingOccurrences(of: ",", with: ".")
            }
            var label = String(line[..<labelEnd]).replacingOccurrences(of: #"\bRM\s*$"#, with: "", options: [.regularExpression, .caseInsensitive])
            label = label.replacingOccurrences(of: #"^\s*\d+\s+"#, with: "", options: .regularExpression)
            label = label.replacingOccurrences(of: #"\s+\d+(?:[.,]\d+)?\s*@?\s*$|\s*@\s*$"#, with: "", options: .regularExpression).trimmingCharacters(in: .whitespaces)
            let name = [pendingName, label].filter { !$0.isEmpty }.joined(separator: " ")
            guard name.rangeOfCharacter(from: .letters) != nil else { continue }
            inItems = true; pendingName = ""
            var item = Item(name: name, amount: value)
            item.quantity = quantity
            item.unitPrice = unitPrice
            result.items.append(item)
        }
        return result
    }
}

struct ReceiptPerson: Identifiable {
    var id = UUID()
    var name: String
}

// Largest-remainder allocation conserves every cent, including shared items and charges.
enum ReceiptSplit {
    /// Persist final line totals, with charges/discounts allocated once. Printed
    /// amounts remain in receiptSummary. Preview and saving use the same cents.
    static func classifiedItems(_ items: [ScannedReceipt.Item], total: Int, people: [ReceiptPerson], myID: UUID, byItem: Bool) throws -> [ExpenseItem] {
        guard !items.isEmpty, items.count <= 100 else {
            throw reviewError("分类明细支持 1–100 件物品。", "Categorized receipts support 1–100 items.", "Resit berkategori menyokong 1–100 item.")
        }
        let weights = try items.map { try toCents($0.amount) }
        let amounts = try allocate(total, weights: weights)
        return try zip(items, amounts).map { item, amount in
            guard amount > 0, !item.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw reviewError("请合并零金额项目，并填写物品名称。", "Merge zero-value lines and enter item names.", "Gabungkan baris bernilai sifar dan isi nama item.")
            }
            let owners = byItem ? people.filter { item.people.contains($0.id) } : people
            let ownership = ItemOwnership(includesMe: owners.contains { $0.id == myID }, friends: owners.filter { $0.id != myID }.map { $0.name.trimmingCharacters(in: .whitespacesAndNewlines) })
            try ownership.validate()
            return ExpenseItem(id: item.id.uuidString, name: item.name, cents: amount, category: item.category, ownership: ownership)
        }
    }
    static func allocate(_ total: Int, weights: [Int]) throws -> [Int] {
        guard !weights.isEmpty, weights.allSatisfy({ $0 >= 0 && $0 <= 10_000_000_000 }),
              total >= 0, total <= 10_000_000_000, weights.reduce(0, +) > 0 else { throw LedgerError.invalid("Invalid receipt amount") }
        let sum = weights.reduce(0, +)
        let exact = weights.map { Decimal(total) * Decimal($0) / Decimal(sum) }
        var parts = exact.map { value -> Int in
            var v = value; var rounded = Decimal(); NSDecimalRound(&rounded, &v, 0, .down)
            return NSDecimalNumber(decimal: rounded).intValue
        }
        let order = weights.indices.sorted {
            let a = exact[$0] - Decimal(parts[$0]), b = exact[$1] - Decimal(parts[$1])
            return a == b ? $0 < $1 : a > b
        }
        for i in order.prefix(total - parts.reduce(0, +)) { parts[i] += 1 }
        return parts
    }
    static func food(items: [ScannedReceipt.Item], people: [UUID], subtotal: Int) throws -> [Int] {
        guard !items.isEmpty, !people.isEmpty, Set(people).count == people.count else {
            throw reviewError("请添加商品和参与者。", "Add items and people.", "Tambah item dan peserta.")
        }
        var result = Array(repeating: 0, count: people.count)
        var sum = 0
        for item in items {
            let cents = try optionalMoney(item.amount) ?? 0
            guard !item.amount.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !item.name.trimmingCharacters(in: .whitespaces).isEmpty else {
                throw reviewError("请填写商品名称和金额。", "Enter each item name and amount.", "Isi nama dan amaun setiap item.")
            }
            let owners = people.indices.filter { item.people.contains(people[$0]) }
            guard cents == 0 || (!owners.isEmpty && item.people.isSubset(of: Set(people))) else {
                throw reviewError("请为每个项目选择由谁付款。", "Choose who pays for each item.", "Pilih pembayar setiap item.")
            }
            sum += cents
            if cents > 0 {
                let parts = try allocate(cents, weights: Array(repeating: 1, count: owners.count))
                for (offset, index) in owners.enumerated() { result[index] += parts[offset] }
            }
        }
        guard sum == subtotal else {
            throw reviewError("商品合计与小计不一致，请补上漏识别的商品或修正金额。", "Items do not match the subtotal. Add missing items or correct amounts.", "Jumlah item berbeza daripada subjumlah. Tambah item tertinggal atau betulkan amaun.")
        }
        return result
    }
}

/// Which currency a receipt is printed in, from codes and symbols in its text: "S$ 4.20" is SGD,
/// "Rp 15.000" is IDR, "¥" beside Japanese is yen. Only currencies the ledger supports are named.
enum ReceiptCurrency {
    /// Spellings of each code, matched as whole words.
    private static let words: [(String, String)] = [
        ("MYR", "MYR"), ("RM", "MYR"), ("SGD", "SGD"), ("USD", "USD"), ("CNY", "CNY"), ("RMB", "CNY"), ("THB", "THB"),
        ("BAHT", "THB"), ("IDR", "IDR"), ("JPY", "JPY"), ("KRW", "KRW"), ("EUR", "EUR"), ("GBP", "GBP"), ("AUD", "AUD"),
        ("HKD", "HKD"), ("TWD", "TWD"), ("NTD", "TWD"), ("EURO", "EUR")
    ]
    /// Symbols that name one currency, as patterns: "US$" is not "S$".
    private static let symbols: [(String, String)] = [
        (#"(?<![A-Za-z])S\$"#, "SGD"), (#"US\$"#, "USD"), (#"(?<![A-Za-z])A\$|AU\$"#, "AUD"), (#"HK\$"#, "HKD"), (#"NT\$"#, "TWD"),
        ("฿", "THB"), ("บาท", "THB"), ("€", "EUR"), ("£", "GBP"), ("₩", "KRW"), ("원", "KRW"), ("円", "JPY"), ("人民币", "CNY"),
        (#"(?<![A-Za-z])Rp\.?\s?\d"#, "IDR")
    ]
    private static func count(_ pattern: String, in text: String) -> Int {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return 0 }
        return regex.numberOfMatches(in: text, range: NSRange(text.startIndex..., in: text))
    }
    /// Every supported currency the text names, most mentioned first.
    static func mentioned(_ text: String) -> [String] {
        let found: [String: Int] = scores(text)
        var codes: [String] = []
        for code in Currency.codes where (found[code] ?? 0) > 0 { codes.append(code) }
        return codes.sorted { (a: String, b: String) -> Bool in (found[a] ?? 0) > (found[b] ?? 0) }
    }
    static func detect(_ text: String) -> String? {
        let found: [String: Int] = scores(text)
        var best: String?
        var top: Int = 0
        for code in Currency.codes {
            let score: Int = found[code] ?? 0
            // Ringgit is listed first, so a tie keeps ringgit.
            if score > top { best = code; top = score }
        }
        return best
    }
    private static func scores(_ text: String) -> [String: Int] {
        let upper: String = text.uppercased()
        var scores: [String: Int] = [:]
        for (word, code) in words {
            let found: Int = count("(?<![A-Z])" + word + "(?![A-Z])", in: upper)
            if found > 0 { scores[code, default: 0] += found * 3 }
        }
        for (pattern, code) in symbols {
            let found: Int = count(pattern, in: text)
            if found > 0 { scores[code, default: 0] += found * 3 }
        }
        // A plain "$" is most often US dollars; the person can change it.
        let dollars: Int = count(#"(?<![A-Za-z])\$"#, in: text)
        if dollars > 0 { scores["USD", default: 0] += dollars }
        // "¥" is yen beside Japanese kana, otherwise yuan.
        let yen: Int = count("[¥￥]", in: text)
        if yen > 0 {
            let kana: Bool = text.range(of: "[\u{3040}-\u{30FF}]", options: .regularExpression) != nil
            scores[kana ? "JPY" : "CNY", default: 0] += yen * 2
        }
        return scores
    }
}

// Preserve column identity until Description and Amount are mapped.
struct ReceiptGrid {
    struct Cell {
        let text: String
        let columns: ClosedRange<Int>
    }
    struct Result {
        var items: [ScannedReceipt.Item] = []
        var summaries: [String] = []
        var foundColumns = false
    }
    static func normalized(_ text: String) -> String {
        text.lowercased().replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines)
    }
    static func summaryLabel(_ text: String) -> Bool {
        normalized(text).range(of: #"^(?:sub\s*total|bill amount|net total|grand total|total|amount due|amt due|sst|gst|tax|service|srv chg|svc chg|discount|rounding|round off|\d+\s*%\s*(?:srv|svc|service|tax|gst|sst))\b"#, options: .regularExpression) != nil
    }
    // One monetary value per Amount cell. Never substitute Unit Price or Quantity.
    static func amount(_ text: String) -> String? {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: #"^(?:RM|MYR)\s*"#, with: "", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: #"\s+[A-Za-z]$"#, with: "", options: .regularExpression)
        guard clean.range(of: #"^[+-]?(?:\d{1,3}(?:,\d{3})+|\d*)[.,]\d{2}$"#, options: .regularExpression) != nil,
              let separator = clean.lastIndex(where: { $0 == "." || $0 == "," }) else { return nil }
        let integer = clean[..<separator].filter(\.isNumber)
        return (clean.hasPrefix("-") ? "-" : "") + (integer.isEmpty ? "0" : String(integer)) + "." + clean[clean.index(after: separator)...]
    }
    static func parse(_ rows: [[Cell]]) -> Result {
        var result = Result()
        var descriptionColumn: Int?
        var amountColumn: Int?
        var unitPriceColumn: Int?
        var quantityColumn: Int?
        var reachedSummary = false
        var pendingName = ""
        var previousZeroWithUnitPrice = false
        for row in rows {
            let ordered = row.sorted { $0.columns.lowerBound < $1.columns.lowerBound }
            if let first = ordered.first(where: { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }), summaryLabel(first.text) {
                result.summaries.append(ordered.map(\.text).joined(separator: " "))
                reachedSummary = true; pendingName = ""; previousZeroWithUnitPrice = false
                continue
            }
            var header = false
            for cell in ordered {
                let label = normalized(cell.text)
                if ["description", "desc", "desc.", "item description", "item", "item name", "items", "product", "particulars", "butiran", "keterangan", "商品", "品名", "名称"].contains(label) {
                    // A merged description+price cell cannot establish a trustworthy column.
                    if cell.columns.count == 1 { descriptionColumn = cell.columns.lowerBound }
                    header = true
                }
                if ["amount", "amt", "amt.", "amount (rm)", "amount(rm)", "amt (rm)", "line total", "total (rm)", "jumlah", "jumlah (rm)", "金额", "总价"].contains(label) {
                    amountColumn = cell.columns.upperBound
                    header = true
                }
                if ["qty", "quantity", "数量", "kuantiti"].contains(label) { quantityColumn = cell.columns.lowerBound; header = true }
                if ["price", "harga", "unit price", "unit cost", "harga seunit", "单价"].contains(label) {
                    unitPriceColumn = cell.columns.lowerBound
                    header = true
                }
            }
            // On two-column receipts Price is the paid line amount. On receipts
            // with Quantity or Unit Price it cannot be used as the Amount column.
            if header && amountColumn == nil, let d = descriptionColumn, let p = unitPriceColumn,
               d != p && Set(ordered.flatMap { Array($0.columns) }).count == 2 {
                amountColumn = p
                unitPriceColumn = nil
            }
            if header { reachedSummary = false; pendingName = ""; previousZeroWithUnitPrice = false; continue }
            guard !reachedSummary, let d = descriptionColumn, let a = amountColumn, d != a else { continue }
            result.foundColumns = true
            let description = ordered.first { $0.columns.contains(d) && !$0.columns.contains(a) }?.text
                .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let amountText = ordered.first { $0.columns.lowerBound == a && $0.columns.upperBound == a }?.text ?? ""
            if description.isEmpty && amountText.isEmpty { continue }
            let value = amount(amountText) ?? ""
            let hasUnitPrice = unitPriceColumn.map { column in
                ordered.contains { $0.columns.contains(column) && !$0.columns.contains(a) && amount($0.text) != nil }
            } ?? false
            if value.isEmpty && amountText.isEmpty && !description.isEmpty {
                // Wrapped descriptions often occupy their own table row. An already
                // priced item owns the following description-only continuation.
                if !result.items.isEmpty && pendingName.isEmpty && !result.items[result.items.count - 1].amount.isEmpty {
                    result.items[result.items.count - 1].name += " " + description
                } else {
                    pendingName = [pendingName, description].filter { !$0.isEmpty }.joined(separator: " ")
                }
                continue
            }
            if value == "0.00" && previousZeroWithUnitPrice && !hasUnitPrice && !description.isEmpty && pendingName.isEmpty && !result.items.isEmpty {
                result.items[result.items.count - 1].name += " " + description
                previousZeroWithUnitPrice = false
                continue
            }
            if !pendingName.isEmpty && !description.isEmpty {
                result.items.append(ScannedReceipt.Item(name: pendingName, amount: ""))
                pendingName = ""
            }
            let name = [pendingName, description].filter { !$0.isEmpty }.joined(separator: " ")
            pendingName = ""
            // Retain ambiguous incomplete rows for explicit review.
            var item = ScannedReceipt.Item(name: name, amount: value)
            if let q = quantityColumn, let raw = ordered.first(where: { $0.columns == (q...q) })?.text,
               raw.range(of: #"^\d+(?:[.]\d+)?$"#, options: .regularExpression) != nil { item.quantity = raw }
            if let u = unitPriceColumn, u != a, let raw = ordered.first(where: { $0.columns == (u...u) })?.text { item.unitPrice = amount(raw) ?? "" }
            result.items.append(item)
            previousZeroWithUnitPrice = value == "0.00" && hasUnitPrice
        }
        if !pendingName.isEmpty { result.items.append(ScannedReceipt.Item(name: pendingName, amount: "")) }
        return result
    }
}

struct ReceiptOCR {
    // Use the plain-text pass only to restore a missing label when every row
    // already lines up with the table's Amount column in the same order.
    static func recoverNames(_ table: [ScannedReceipt.Item], from text: [ScannedReceipt.Item]) -> [ScannedReceipt.Item] {
        guard table.count == text.count, !table.isEmpty else { return table }
        for index in table.indices {
            guard table[index].amount == text[index].amount,
                  !text[index].name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return table }
            if !table[index].name.isEmpty && ReceiptGrid.normalized(table[index].name) != ReceiptGrid.normalized(text[index].name) {
                return table
            }
        }
        return table.indices.map { index in
            var item = table[index]
            if item.name.isEmpty { item.name = text[index].name }
            return item
        }
    }
    // Compare complete passes; never stitch purchases from different passes together.
    static func quality(_ receipt: ScannedReceipt) -> Int {
        guard !receipt.items.isEmpty else { return 0 }
        let values = receipt.items.compactMap { item -> Int? in
            guard !item.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  !item.amount.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
            return try? optionalMoney(item.amount)
        }
        guard values.count == receipt.items.count else { return 1 }
        guard let base = try? toCents(receipt.subtotal), values.reduce(0, +) == base else { return 2 }
        do {
            let tax = try optionalMoney(receipt.tax) ?? 0, service = try optionalMoney(receipt.service) ?? 0
            let discount = try optionalMoney(receipt.discount) ?? 0
            let raw = receipt.rounding.trimmingCharacters(in: .whitespacesAndNewlines)
            let rounding = (try optionalMoney(raw.hasPrefix("-") ? String(raw.dropFirst()) : raw) ?? 0) * (raw.hasPrefix("-") ? -1 : 1)
            let calculated = try ReceiptCalculation.total(subtotal: base, tax: tax, service: service, discount: discount) + rounding
            return calculated == (try toCents(receipt.total)) ? 4 : 3
        } catch { return 3 }
    }
    private static func enhanced(_ data: Data) -> Data? {
        guard let image = CIImage(data: data, options: [.applyOrientationProperty: true]),
              image.extent.width * image.extent.height <= 60_000_000 else { return nil }
        let adjusted = image.applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 0, kCIInputContrastKey: 1.15])
            .applyingFilter("CISharpenLuminance", parameters: [kCIInputSharpnessKey: 0.3])
        return CIContext().jpegRepresentation(of: adjusted, colorSpace: CGColorSpaceCreateDeviceRGB(), options: [:])
    }
    static func scan(_ data: Data) async throws -> ScannedReceipt {
        var best: ScannedReceipt?
        if #available(iOS 26.0, *) {
            do { best = try await structured(data) }
            catch is CancellationError { throw CancellationError() }
            catch { }
            // Faded printing may respond differently to contrast enhancement.
            if best == nil || quality(best!) < 4 {
                try Task.checkCancellation()
                if let image = await Task.detached(priority: .userInitiated, operation: { enhanced(data) }).value {
                    do {
                        let retry = try await structured(image)
                        if best == nil || quality(retry) > quality(best!) { best = retry }
                    } catch is CancellationError { throw CancellationError() }
                    catch { }
                }
            }
        }
        if best == nil || quality(best!) < 4 {
            do {
                let transcript = try await read(data)
                var text = ScannedReceipt.parse(transcript)
                if quality(text) == 4 {
                    text.scanNotice = tr("商品与总额已核对，请对照照片确认名称和日期。", "Items and totals balance. Check names and date against the photo.", "Item dan jumlah sepadan. Semak nama dan tarikh dengan foto.")
                    best = text
                } else if best == nil || quality(text) > quality(best!) {
                    // Show uncertain items for correction, never treat a partial
                    // text pass as an automatically verified receipt.
                    text.scanNotice = tr("识别不完整，请对照照片修正漏项和金额。", "Reading is incomplete. Check missing items and amounts against the photo.", "Bacaan tidak lengkap. Semak item dan amaun pada foto.")
                    best = text
                }
            } catch is CancellationError { throw CancellationError() }
            catch { if best == nil { throw error } }
        }
        guard var receipt = best else { throw LedgerError.invalid("No receipt found") }
        if quality(receipt) < 4 && receipt.scanNotice.isEmpty {
            receipt.scanNotice = tr("识别金额尚未对齐，请对照照片核对漏项、税费和总额。", "Amounts do not reconcile yet. Check missing items, charges and total against the photo.", "Amaun belum sepadan. Semak item, caj dan jumlah pada foto.")
        }
        return receipt
    }
    @available(iOS 26.0, *)
    private static func structured(_ data: Data) async throws -> ScannedReceipt {
        let observations = try await RecognizeDocumentsRequest().perform(on: data)
        guard let document = observations.first?.document else { throw LedgerError.invalid("No receipt found") }
        let text = document.text.transcript
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw LedgerError.invalid("No receipt found") }
        var receipt = ScannedReceipt.parse(text)
        let textItems = receipt.items
        receipt.items = []
        var candidates: [ReceiptGrid.Result] = []
        var summaries: [String] = []
        for table in document.tables {
            let rows = table.rows.enumerated().map { index, row in
                row.filter { $0.rowRange.lowerBound == index }.map {
                    ReceiptGrid.Cell(text: $0.content.text.transcript, columns: $0.columnRange)
                }
            }
            let candidate = ReceiptGrid.parse(rows)
            summaries += candidate.summaries
            if candidate.foundColumns { candidates.append(candidate) }
        }
        let totals = ScannedReceipt.parse(summaries.joined(separator: "\n"))
        if !totals.subtotal.isEmpty { receipt.subtotal = totals.subtotal }
        if !totals.tax.isEmpty { receipt.tax = totals.tax }
        if !totals.service.isEmpty { receipt.service = totals.service }
        if !totals.discount.isEmpty { receipt.discount = totals.discount }
        if !totals.rounding.isEmpty { receipt.rounding = totals.rounding }
        if !totals.total.isEmpty { receipt.total = totals.total }
        // A second table may contain payment details. Select an item table only
        // when it is the sole candidate or uniquely balances the receipt.
        if candidates.count == 1 {
            receipt.items = recoverNames(candidates[0].items, from: textItems)
        } else if candidates.count > 1 {
            let matches = candidates.map { recoverNames($0.items, from: textItems) }
                .filter { rows in
                    guard let subtotal = try? toCents(receipt.subtotal), !rows.isEmpty else { return false }
                    let cents = rows.compactMap { row -> Int? in
                        guard !row.name.isEmpty, !row.amount.isEmpty else { return nil }
                        return try? toCents(row.amount)
                    }
                    return cents.count == rows.count && cents.reduce(0, +) == subtotal
                }
            if matches.count == 1 { receipt.items = matches[0] }
        } else {
            // Supermarket receipts often have no table: keep the lines read from the same page.
            receipt.items = textItems
        }
        if receipt.items.isEmpty {
            receipt.scanNotice = tr("没有可靠配对 Description 与 Amount，请重拍或补充商品。", "Description and Amount could not be matched reliably. Retake or add items.", "Description dan Amount tidak dapat dipadankan dengan pasti. Ambil semula atau tambah item.")
        } else if receipt.items.contains(where: { $0.name.isEmpty || $0.amount.isEmpty }) {
            receipt.scanNotice = tr("部分商品的名称或金额不清楚，已留空，请对照照片补上。", "Some names or amounts are unclear and left blank. Fill them from the photo.", "Sesetengah nama atau amaun tidak jelas dan dibiarkan kosong. Isi berdasarkan foto.")
        }
        return receipt
    }

    static func read(_ data: Data) async throws -> String {
        try await Task.detached(priority: .userInitiated) {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
            try VNImageRequestHandler(data: data).perform([request])
            let observations = request.results ?? []
            let heights = observations.map { $0.boundingBox.height }.sorted()
            let tolerance: CGFloat = heights.isEmpty ? 0.005 : max(0.002, heights[heights.count / 2] * 0.55)
            // Correct the overall tilt before matching names to their amount column.
            let slopes: [CGFloat] = observations.compactMap { observation in
                guard let candidate = observation.topCandidates(1).first,
                      let box = try? candidate.boundingBox(for: candidate.string.startIndex..<candidate.string.endIndex),
                      box.topRight.x - box.topLeft.x > 0.08 else { return nil }
                return (box.topRight.y - box.topLeft.y) / (box.topRight.x - box.topLeft.x)
            }.sorted()
            let slope: CGFloat = slopes.isEmpty ? 0 : slopes[slopes.count / 2]
            let blocks = observations.compactMap { observation -> (CGFloat, CGFloat, String)? in
                guard let text = observation.topCandidates(1).first?.string else { return nil }
                let box = observation.boundingBox
                return (box.midY - slope * box.midX, box.minX, text)
            }.sorted { $0.0 == $1.0 ? $0.1 < $1.1 : $0.0 > $1.0 }
            var rows: [[(CGFloat, CGFloat, String)]] = []
            for block in blocks {
                if let last = rows.indices.last, abs(rows[last][0].0 - block.0) < tolerance { rows[last].append(block) }
                else { rows.append([block]) }
            }
            return rows.map { $0.sorted { $0.1 < $1.1 }.map { $0.2 }.joined(separator: "  ") }.joined(separator: "\n")
        }.value
    }
}

/// A photo this iPhone couldn't open or find text in.
func unreadablePhoto() -> Error {
    reviewError("看不清这张图片，请换一张清晰、完整的图片。", "Couldn't read this image. Try a clearer, complete one.", "Imej ini tidak dapat dibaca. Cuba imej yang lebih jelas dan lengkap.")
}

/// Reads a receipt photo with the reader the person chose: Gemini, Apple's on-device AI, or on-device text
/// recognition alone. Shared by receipt scanning and price-only scanning.
enum ReceiptRecognizer {
    @MainActor static func scan(_ data: Data, provider: String, useAI: Bool) async throws -> ScannedReceipt {
        guard data.count < 25_000_000 else { throw LedgerError.invalid("Image too large") }
        if provider == "gemini" && useAI {
            do {
                return try await gemini(data)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                // Gemini couldn't read it: read the photo on this iPhone rather than failing the scan.
                var local = try await ReceiptOCR.scan(data)
                var notice: String = tr("Gemini 没能读取这张收据，已改用本机读取。请逐项核对。", "Gemini couldn't read this receipt, so it was read on this iPhone. Check every field.", "Gemini tidak dapat membaca resit ini, jadi ia dibaca pada iPhone ini. Semak setiap medan.")
                notice += "\n" + error.localizedDescription
                if !local.scanNotice.isEmpty { notice += "\n" + local.scanNotice }
                local.scanNotice = notice
                return local
            }
        }
        var local = try await ReceiptOCR.scan(data)
        if useAI {
            do {
                let text = try await ReceiptOCR.read(data)
                local = try await YueJiAI.receipt(text: text)
            } catch is CancellationError { throw CancellationError() }
            catch {
                local.scanNotice = tr("Apple 本机 AI 未完成整理，已保留本机 OCR 结果。没有上传照片，请逐项核对。", "Apple on-device AI could not finish. Local OCR results are kept; no photo was uploaded. Review every field.", "AI Apple tidak selesai. Hasil OCR setempat dikekalkan; foto tidak dimuat naik. Semak semua medan.") + "\n" + local.scanNotice
            }
        }
        return local
    }
    @MainActor private static func gemini(_ data: Data) async throws -> ScannedReceipt {
        guard let image = UIImage(data: data), image.size.width > 0, image.size.height > 0 else { throw unreadablePhoto() }
        let scale = min(1, 2000 / max(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat(); format.scale = 1; format.opaque = true
        let resized = UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.white.setFill(); context.fill(CGRect(origin: .zero, size: size))
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        guard let jpeg = resized.jpegData(compressionQuality: 0.85), jpeg.count <= 4_000_000 else { throw unreadablePhoto() }
        let response = try await CloudAccount.shared.recognizeReceipt(image: jpeg)
        return try JSONDecoder().decode(GeminiReceiptDraft.self, from: response).reviewedDraft()
    }
}

struct ReceiptCamera: UIViewControllerRepresentable {
    let receive: (Result<Data?, Error>) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(receive: receive) }
    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let controller = VNDocumentCameraViewController()
        controller.delegate = context.coordinator
        return controller
    }
    func updateUIViewController(_ uiViewController: VNDocumentCameraViewController, context: Context) {}
    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let receive: (Result<Data?, Error>) -> Void
        init(receive: @escaping (Result<Data?, Error>) -> Void) { self.receive = receive }
        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) { receive(.success(nil)) }
        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: Error) { receive(.failure(error)) }
        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            guard scan.pageCount == 1 else {
                receive(.failure(reviewError("一次请扫描一张收据，避免把不同付款合在一起。", "Scan one receipt at a time so separate payments are not combined.", "Imbas satu resit pada satu masa supaya bayaran tidak bercampur.")))
                return
            }
            let image = scan.imageOfPage(at: 0)
            guard let data = image.jpegData(compressionQuality: 0.96) else {
                receive(.failure(LedgerError.invalid("Unable to read receipt image"))); return
            }
            receive(.success(data))
        }
    }
}

/// Strictly typed cloud draft. Never saves or posts an expense.
struct GeminiReceiptDraft: Decodable {
    var merchantAddress: String? = nil
    var merchantPhone: String? = nil
    struct Line: Decodable { let name: String; let amount: String }
    let merchant: String
    let date: String
    let currency: String
    let subtotal: String
    let tax: String
    let service: String
    let discount: String
    let rounding: String
    let total: String
    let items: [Line]

    func reviewedDraft() throws -> ScannedReceipt {
        guard (merchantAddress?.count ?? 0) <= 1000, (merchantPhone?.count ?? 0) <= 80 else { throw CloudFailure.invalidResponse }
        // Any currency the ledger supports; many receipts print bare amounts, and no currency at all means ringgit.
        guard currency.isEmpty || Currency.codes.contains(currency), merchant.count <= 200, items.count <= 200 else { throw CloudFailure.invalidResponse }
        for amount in [subtotal, tax, service, discount, total] + items.map(\.amount) {
            guard amount.isEmpty || (amount.range(of: #"\A[0-9]{1,8}\.[0-9]{2}\z"#, options: .regularExpression) != nil && (try? toCents(amount)) != nil) else { throw CloudFailure.invalidResponse }
        }
        guard rounding.isEmpty || rounding.range(of: #"\A-?[0-9]{1,8}\.[0-9]{2}\z"#, options: .regularExpression) != nil,
              items.allSatisfy({ !$0.name.isEmpty && $0.name.count <= 200 }),
              date.isEmpty || date.range(of: #"\A[0-9]{4}-[0-9]{2}-[0-9]{2}\z"#, options: .regularExpression) != nil else { throw CloudFailure.invalidResponse }
        var value = ScannedReceipt()
        value.merchantAddress = merchantAddress ?? ""; value.merchantPhone = merchantPhone ?? ""
        value.merchant = merchant; value.date = date.isEmpty ? nil : ScannedReceipt.receiptDate(date)
        value.subtotal = subtotal; value.tax = tax; value.service = service
        value.discount = discount; value.rounding = rounding; value.total = total
        value.currency = currency.isEmpty ? "MYR" : currency
        value.items = items.map { ScannedReceipt.Item(name: $0.name, amount: $0.amount) }
        value.scanNotice = tr("Gemini 识别结果：请对照原图核对商品、日期与总额，确认后才会保存。", "Gemini draft: check items, date and total against the photo before saving.", "Draf Gemini: semak item, tarikh dan jumlah dengan foto sebelum menyimpan.")
        return value
    }
}

/// Who had an item: a face for everyone sharing the receipt, ticked once chosen. One tap each, and one for a dish in
/// the middle of the table.
private struct ItemFaces: View {
    let people: [ReceiptPerson]
    @Binding var chosen: Set<UUID>
    @Environment(\.locale) private var uiLocale
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    var body: some View {
        let _ = uiLocale.identifier
        let everyone: Bool = !people.isEmpty && people.allSatisfy { chosen.contains($0.id) }
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 4) {
                ForEach(people) { person in face(person, on: chosen.contains(person.id)) }
                if people.count > 1 {
                    Button { chosen = everyone ? [] : Set(people.map(\.id)) } label: {
                        Text(tr("大家", "All", "Semua")).font(.subheadline.weight(.medium))
                            .foregroundStyle(everyone ? IslandTheme.accent : Color.secondary)
                            .padding(.horizontal, 14).frame(height: 34)
                            .background(everyone ? IslandTheme.accent.opacity(0.14) : Color(uiColor: .tertiarySystemFill), in: Capsule())
                            .contentShape(Rectangle())
                    }
                    .padding(.leading, 6)
                    .accessibilityLabel(tr("大家共享", "Everyone shares", "Semua berkongsi"))
                    .accessibilityAddTraits(everyone ? .isSelected : [])
                }
            }
            .padding(.vertical, 2)
        }
        .scrollClipDisabled()
        .buttonStyle(TilePressStyle())
        .animation(reduceMotion ? nil : YueJiMotion.pop, value: chosen)
        .yuejiHaptic(.selection, trigger: chosen)
    }
    private func face(_ person: ReceiptPerson, on: Bool) -> some View {
        Button { if on { chosen.remove(person.id) } else { chosen.insert(person.id) } } label: {
            VStack(spacing: 4) {
                IslandAvatar(name: person.name, settled: on, size: 34)
                    .saturation(on ? 1 : 0).opacity(on ? 1 : 0.42)
                Text(person.name).font(.caption2.weight(on ? .semibold : .regular))
                    .foregroundStyle(on ? Color.primary : Color.secondary)
                    .lineLimit(1).frame(maxWidth: 64)
            }
            .frame(minWidth: 48).contentShape(Rectangle())
        }
        .accessibilityLabel(person.name)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("receipt.face")
    }
}

/// Who reads the receipt, folded into one row: it is chosen once and seldom changed.
struct ReceiptReaderRow: View {
    let provider: String
    @Binding var on: Bool
    var busy = false
    private var reader: String {
        guard on else { return tr("只读文字", "Text only", "Teks sahaja") }
        return YueJiAI.usesApple(provider) ? "Apple" : "Gemini"
    }
    var body: some View {
        DisclosureGroup {
            Toggle(tr("使用 AI 整理收据", "Organize receipt with AI", "Susun resit dengan AI"), isOn: $on).disabled(busy)
            if on { AIProviderPicker(feature: .receipt).disabled(busy) }
        } label: {
            IslandRowLabel(title: tr("读取方式", "How it's read", "Cara dibaca"), symbol: "sparkles", color: IslandPalette.lavender, value: reader)
        }
    }
}

struct ReceiptScanView: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Room for an item's amount, growing with the text.
    @ScaledMetric(relativeTo: .body) private var amountWidth: CGFloat = 72
    @State private var merchantAddress = ""
    @State private var merchantPhone = ""
    @Environment(\.locale) private var uiLocale
    @Environment(\.yuejiReduceMotion) private var guideReduceMotion
    var guideSection: Int? = nil
    @EnvironmentObject var model: LedgerModel
    @State private var photo: PhotosPickerItem?
    @State private var processedPhoto: PhotosPickerItem?
    @State private var camera = false
    @State private var busy = false
    @State private var scanRequest = UUID()
    @State private var cameraRecognition: Task<Void, Never>?
    @State private var merchant = ""
    @State private var subtotal = ""
    @State private var tax = ""
    @State private var service = ""
    @State private var discount = ""
    @State private var rounding = ""
    @State private var printedTotal = ""
    @State private var items: [ScannedReceipt.Item] = []
    @State private var friends: [ReceiptPerson] = []
    @State private var myID = UUID()
    @State private var includeMe = true
    @State private var byItem = true
    @State private var date = Date()
    @State private var dateMissing = false
    @State private var existingID = ""
    @State private var separateReceiptPayment = false
    @State private var error: String?
    @State private var reviewed = false
    @State private var scanNotice = ""
    /// The receipt's own currency. Amounts are typed as printed and saved in ringgit at the rate.
    @State private var currency = "MYR"
    @State private var rateText = ""
    @State private var quote: RateQuote?
    @State private var rateBusy = false
    /// The currency the rate was loaded for, so coming back to this screen keeps a rate the person typed.
    @State private var rateCurrency = "MYR"
    @State private var rateNote: String?
    @State private var hasReceipt = false
    @State private var receiptImage: UIImage?
    /// The photo being read, shown with a scan line while the reader works.
    @State private var scanningImage: UIImage?
    @State private var comparingItem: ScannedReceipt.Item?
    /// Items whose quantity and unit price are open.
    @State private var detailed = Set<UUID>()
    @AppStorage(YueJiAI.Feature.receipt.key) private var aiProvider = YueJiAI.provider(for: .receipt)
    @AppStorage("receiptUseAppleAI.v1") private var receiptAI = true
    private var useGemini: Bool { aiProvider == "gemini" && receiptAI }
    @State private var category = "其他"

    @State private var itemizeCategories = false
    @State private var manualItemCategories = Set<UUID>()
    private var savesCategories: Bool { itemizeCategories && existingID.isEmpty }
    private func classifiedItems() throws -> [ExpenseItem] {
        let costs = try costs()
        guard try items.reduce(0, { try $0 + toCents($1.amount) }) == costs.base else {
            throw reviewError("商品合计必须等于收据小计。", "Item totals must match the receipt subtotal.", "Jumlah item mesti sama dengan subjumlah resit.")
        }
        return try ReceiptSplit.classifiedItems(items, total: costs.total, people: people, myID: myID, byItem: byItem)
    }

    private var people: [ReceiptPerson] {
        (includeMe ? [ReceiptPerson(id: myID, name: tr("我", "Me", "Saya"))] : []) + friends
    }
    private func costs() throws -> (base: Int, total: Int) {
        let base = try toCents(subtotal)
        let t = try optionalMoney(tax) ?? 0, fee = try optionalMoney(service) ?? 0
        let off = try optionalMoney(discount) ?? 0
        let text = rounding.trimmingCharacters(in: .whitespaces)
        let adjustment = (try optionalMoney(text.hasPrefix("-") ? String(text.dropFirst()) : text) ?? 0) * (text.hasPrefix("-") ? -1 : 1)
        let total = try ReceiptCalculation.total(subtotal: base, tax: t, service: fee, discount: off) + adjustment
        guard total > 0, total <= 10_000_000_000 else { throw LedgerError.invalid("Invalid receipt total") }
        return (base, total)
    }
    private func breakdown() throws -> (food: [Int], totals: [Int]) {
        let amounts = try costs()
        guard try toCents(printedTotal) == amounts.total else {
            throw reviewError("小计加税费、减折扣及加舍入后，与实付总额不一致，请核对。", "Subtotal, charges, discount and rounding do not match the paid total.", "Subjumlah, caj, diskaun dan pembundaran tidak sepadan dengan jumlah akhir.")
        }
        guard !people.isEmpty, friends.count <= 20,
              friends.allSatisfy({ !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }),
              Set(friends.map { friendKey($0.name) }).count == friends.count else {
            throw reviewError("请填写朋友姓名，姓名不能重复。", "Enter a unique name for each friend.", "Isi nama unik untuk setiap rakan.")
        }
        let food: [Int]
        if byItem { food = try ReceiptSplit.food(items: items, people: people.map(\.id), subtotal: amounts.base) }
        else { food = try ReceiptSplit.allocate(amounts.base, weights: Array(repeating: 1, count: people.count)) }
        let weights = byItem ? food : Array(repeating: 1, count: people.count)
        if savesCategories {
            let classified = try classifiedItems()
            let totals = people.map { person in classified.reduce(0) { $0 + (person.id == myID ? $1.personalGross : $1.friendGross(person.name)) } }
            return (food, totals)
        }
        return (food, try ReceiptSplit.allocate(amounts.total, weights: weights))
    }
    private var matching: [Expense] {
        guard let total = try? toCents(printedTotal) else { return [] }
        // A foreign receipt matches a payment saved in the same currency and amount.
        let minor: Int? = currency == "MYR" ? nil : (try? foreignMinor(total))
        if currency != "MYR" && minor == nil { return [] }
        let found: [Expense] = model.ledger.expenses.filter { (entry: Expense) -> Bool in
            guard entry.shares.isEmpty, entry.refunded == 0, entry.paidByFriend == nil else { return false }
            guard !model.ledger.hasActiveSettlement(expenseID: entry.id), Calendar.app.isDate(entry.date, inSameDayAs: date) else { return false }
            if let minor {
                guard let foreign = entry.foreign else { return false }
                return foreign.currency == currency && foreign.minor == minor
            }
            return entry.cents == total && entry.foreign == nil
        }
        return found.sorted { (a: Expense, b: Expense) -> Bool in a.date > b.date }
    }

    // MARK: Foreign receipts

    /// "RM", or the receipt's currency code, beside each amount.
    private var unitLabel: String { currency == "MYR" ? "RM" : currency }
    /// An amount as typed on the receipt, in its own currency.
    private func receiptMoney(_ cents: Int) -> String {
        if currency == "MYR" { return money(cents) }
        return Currency.shown(Currency.scale(currency) == 1 ? cents / 100 : cents, currency)
    }
    /// Ringgit for one unit of the receipt's currency, fetched or typed.
    private var rate: RateQuote? {
        guard currency != "MYR" else { return nil }
        let text: String = rateText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let value = Decimal(string: text, locale: Locale(identifier: "en_US_POSIX")), value > 0, value <= 100_000 else { return nil }
        if let quote, quote.value == value { return quote }
        return RateQuote(value: value, date: date, source: "Manual")
    }
    /// Amounts are typed in hundredths; yen and won have no smaller unit.
    private func foreignMinor(_ cents: Int) throws -> Int {
        guard Currency.scale(currency) == 1 else { return cents }
        guard cents % 100 == 0 else {
            throw reviewError("这种货币只接受整数金额。", "This currency only takes whole amounts.", "Mata wang ini hanya menerima amaun bulat.")
        }
        return cents / 100
    }
    /// The paid total as a foreign amount, or nil for a ringgit receipt.
    private func foreignTotal() throws -> ForeignAmount? {
        guard currency != "MYR" else { return nil }
        guard let rate else {
            throw reviewError("请填写汇率。", "Enter the exchange rate.", "Isi kadar pertukaran.")
        }
        let minor: Int = try foreignMinor(try toCents(printedTotal))
        return ForeignAmount(currency: currency, minor: minor, quote: rate)
    }
    /// What the receipt comes to in ringgit.
    private func ringgitTotal() throws -> Int {
        guard let fx = try foreignTotal() else { return try toCents(printedTotal) }
        return try fx.myrCents()
    }
    /// Amounts in the receipt's currency as ringgit adding up to `total`, sen balanced.
    private func inRinggit(_ amounts: [Int], total: Int) throws -> [Int] {
        var sum: Int = 0
        for amount in amounts { sum += amount }
        guard sum > 0 else {
            var zeros: [Int] = []
            for _ in amounts { zeros.append(0) }
            return zeros
        }
        return try ReceiptSplit.allocate(total, weights: amounts)
    }
    /// Each person's share in ringgit.
    private func ringgitShares(_ result: (food: [Int], totals: [Int])) throws -> [Int] {
        if currency == "MYR" { return result.totals }
        return try inRinggit(result.totals, total: try ringgitTotal())
    }
    private var amountsNote: String {
        if currency == "MYR" {
            return tr("金额均为 RM；请对照照片核对。", "All amounts are in RM. Check against your photo.", "Semua amaun dalam RM. Semak dengan foto.")
        }
        let code: String = currency
        return tr("金额按收据上的 \(code) 填写，保存时按上面的汇率换算成马币。", LocalizedPhrase("Amounts are in \(code) as printed, and are saved in ringgit at the rate above."), "Amaun dalam \(code) seperti dicetak, dan disimpan dalam ringgit pada kadar di atas.")
    }
    /// Today's rate for the receipt's currency; the person can change it to their card's rate.
    @MainActor private func loadRate() async {
        let code: String = currency
        if code == rateCurrency && (code == "MYR" || !rateText.isEmpty) { return }
        rateCurrency = code
        quote = nil
        rateText = ""
        rateNote = nil
        guard code != "MYR" else { return }
        rateBusy = true
        defer { rateBusy = false }
        do {
            let fetched: RateQuote = try await FXService.fetch(code)
            guard code == currency else { return }
            quote = fetched
            rateText = fetched.text
        } catch is CancellationError {
            return
        } catch {
            guard code == currency else { return }
            rateNote = tr("暂时拿不到汇率，请填写银行或兑换处的汇率。", "Couldn't get today's rate. Enter your bank's or money changer's rate.", "Tidak dapat kadar hari ini. Isi kadar bank atau pengurup wang anda.")
        }
    }
    private func canSave(_ split: (food: [Int], totals: [Int])?, _ matches: [Expense]) -> Bool {
        guard reviewed, !busy, split != nil else { return false }
        if currency != "MYR" && rate == nil { return false }
        if existingID.isEmpty && !matches.isEmpty && !separateReceiptPayment { return false }
        return true
    }
    private func amountRow(_ title: String, _ value: Binding<String>, signed: Bool = false) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(unitLabel).foregroundStyle(.secondary)
            amountField(value, signed: signed)
                .multilineTextAlignment(.trailing).frame(minWidth: 75, maxWidth: 130)
                .accessibilityLabel(title)
        }
    }
    @ViewBuilder private func amountField(_ value: Binding<String>, signed: Bool) -> some View {
        if signed { TextField("0.00", text: value).signedAmount(value) } else { TextField("0.00", text: value).keyboardType(.decimalPad) }
    }
    @ViewBuilder private var captureSection: some View {
        Section {
            QuickActionBar {
                QuickActionButton(title: tr("扫描收据", "Scan receipt", "Imbas resit"), symbol: "doc.viewfinder", tint: IslandPalette.lagoon, identifier: "receipt.camera") { camera = true }
                    .disabled(!VNDocumentCameraViewController.isSupported)
                PhotosPicker(selection: $photo, matching: .images) {
                    QuickActionLabel(title: tr("选择照片", "Choose photo", "Pilih foto"), symbol: "photo.fill", tint: IslandPalette.sky)
                }.buttonStyle(TilePressStyle())
            }
            .disabled(busy)
            .pageRow(top: 3, bottom: 4)
        } footer: {
            Text(tr("拍下整张收据，核对后按项目或人数分给朋友。", "Take the whole receipt in, check what was read, then split it by item or equally.", "Ambil seluruh resit, semak apa yang dibaca, kemudian bahagi mengikut item atau sama rata."))
        }
        if busy {
            Section {
                if let scanningImage {
                    ReceiptScanningCard(image: scanningImage, label: tr("正在识别并核对金额…", "Reading and checking amounts…", "Membaca dan menyemak amaun…"))
                } else {
                    ReadingRow(label: tr("正在识别并核对金额…", "Reading and checking amounts…", "Membaca dan menyemak amaun…"))
                }
            }
        }
        // How it is read comes after the scan itself.
        Section {
            if let receiptImage {
                DisclosureGroup {
                    Image(uiImage: receiptImage).resizable().scaledToFit().accessibilityLabel(tr("原收据照片", "Receipt photo", "Foto resit"))
                } label: {
                    IslandRowLabel(title: tr("查看收据照片", "View receipt photo", "Lihat foto resit"), symbol: "doc.text.image", color: IslandPalette.lagoon)
                }
            }
            ReceiptReaderRow(provider: aiProvider, on: $receiptAI, busy: busy)
        } footer: {
            if useGemini {
                Text(tr("扫描时会把收据照片发送给 Google Gemini。", "Scanning sends the receipt photo to Google Gemini.", "Imbasan menghantar foto resit ke Google Gemini."))
            }
        }
    }
    private var reviewSection: some View {
        Section {
            LabeledContent(tr("商家", "Merchant", "Peniaga")) {
                TextField(tr("商家名称", "Merchant name", "Nama peniaga"), text: $merchant).multilineTextAlignment(.trailing)
            }
            TextField(tr("店铺地址（核对分店）", "Store address (verify branch)", "Alamat kedai (semak cawangan)"), text: $merchantAddress, axis: .vertical)
            TextField(tr("店铺电话", "Store phone", "Telefon kedai"), text: $merchantPhone)
            DatePicker(tr("消费日期", "Receipt date", "Tarikh resit"), selection: Binding(get: { date }, set: { date = $0; dateMissing = false }), displayedComponents: .date)
            if dateMissing { Text(tr("没有识别到日期，请按收据调整日期。", "Date not found. Set the date shown on the receipt.", "Tarikh tidak dikesan. Tetapkan tarikh pada resit.")).font(.caption).foregroundStyle(IslandPalette.pumpkin) }
            Picker(tr("收据货币", "Receipt currency", "Mata wang resit"), selection: $currency) {
                ForEach(Currency.codes, id: \.self) { code in Text(code).tag(code) }
            }
            .accessibilityIdentifier("receipt.currency")
            if currency != "MYR" {
                HStack {
                    Text(tr("汇率", "Exchange rate", "Kadar pertukaran"))
                    Spacer()
                    Text("1 \(currency) = RM").foregroundStyle(.secondary)
                    TextField("0.0000", text: $rateText).keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing).frame(minWidth: 64, maxWidth: 110)
                        .accessibilityLabel(tr("汇率", "Exchange rate", "Kadar pertukaran"))
                    if rateBusy { ProgressView().controlSize(.small) }
                }
                if let rateNote {
                    Text(rateNote).font(.caption).foregroundStyle(IslandPalette.pumpkin)
                } else {
                    Text(tr("今天的参考汇率，可改成银行卡或兑换处的实际汇率。", "Today's reference rate. Change it to your card's or money changer's actual rate.", "Kadar rujukan hari ini. Tukar kepada kadar sebenar kad atau pengurup wang anda.")).font(.caption).foregroundStyle(.secondary)
                }
            }
            amountRow(tr("商品小计", "Items subtotal", "Subjumlah item"), $subtotal)
            amountRow(tr("税费（SST / GST）", "Tax (SST / GST)", "Cukai (SST / GST)"), $tax)
            amountRow(tr("服务费", "Service charge", "Caj perkhidmatan"), $service)
            DisclosureGroup(tr("折扣与舍入", "Discount & rounding", "Diskaun & pembundaran")) {
                amountRow(tr("折扣", "Discount", "Diskaun"), $discount)
                amountRow(tr("舍入调整（可为负数）", "Rounding (+ / −)", "Pembundaran (+ / −)"), $rounding, signed: true)
            }
            amountRow(tr("实付总额", "Paid total", "Jumlah akhir"), $printedTotal)
            if currency != "MYR", let ringgit = try? ringgitTotal() {
                LabeledContent(tr("折合马币", "In ringgit", "Dalam ringgit")) {
                    Text(money(ringgit)).monospacedDigit().fontWeight(.semibold)
                }
            }
        } header: {
            Text(tr("1. 核对收据", "1. Review receipt", "1. Semak resit"))
        } footer: {
            Text(amountsNote)
        }
    }
    private var peopleSection: some View {
        Section(tr("2. 谁参与分账？", "2. Who is sharing?", "2. Siapa berkongsi?")) {
            let offered: [String] = SplitFriends.offered(model.ledger, taken: friends.map(\.name))
            if !offered.isEmpty { SplitFriendChips(names: offered) { addFriend($0) } }
            ForEach(friends) { friend in
                HStack(spacing: 10) {
                    Group {
                        if friend.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Image(systemName: "person.crop.circle.dashed").font(.system(size: 28)).foregroundStyle(.tertiary)
                        } else { IslandAvatar(name: friend.name, size: 32) }
                    }
                    .frame(width: 32, height: 32).accessibilityHidden(true)
                    TextField(tr("朋友姓名", "Friend's name", "Nama rakan"), text: rowBinding(friend, in: $friends).name)
                    Button(role: .destructive) {
                        for i in items.indices { items[i].people.remove(friend.id) }
                        friends.removeAll { $0.id == friend.id }
                    } label: { Image(systemName: "minus.circle").frame(minWidth: 44, minHeight: 44).contentShape(Rectangle()) }.buttonStyle(.borderless)
                        .accessibilityLabel(tr("移除朋友", "Remove friend", "Buang rakan"))
                }
            }
            ActionRow(title: tr("添加朋友", "Add friend", "Tambah rakan"), symbol: "person.badge.plus", color: IslandPalette.sky) { friends.append(ReceiptPerson(name: "")) }.disabled(friends.count >= 20)
            Toggle(tr("包括我", "Include me", "Termasuk saya"), isOn: $includeMe)
                .onChange(of: includeMe) { _, value in if !value { for i in items.indices { items[i].people.remove(myID) } } }
            Picker(tr("怎样分账", "Split method", "Cara bahagi"), selection: $byItem) {
                Text(tr("按项目分账", "By items", "Ikut item")).tag(true)
                Text(tr("全部均分", "Split equally", "Sama rata")).tag(false)
            }.pickerStyle(.segmented)
        }
    }
    /// A friend from the chips takes the first line still without a name, or a new one.
    private func addFriend(_ name: String) {
        if let blank = friends.firstIndex(where: { $0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) { friends[blank].name = name }
        else if friends.count < 20 { friends.append(ReceiptPerson(name: name)) }
    }
    /// Whoever can be given an item: everyone with a name.
    private var named: [ReceiptPerson] { people.filter { !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } }
    private var unassigned: [Int] { items.indices.filter { items[$0].people.isEmpty } }
    /// "2 × 12.50", when the receipt says so.
    private func quantityText(_ item: ScannedReceipt.Item) -> String? {
        let count: String = item.quantity.trimmingCharacters(in: .whitespacesAndNewlines)
        let price: String = item.unitPrice.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !count.isEmpty, count != "1", !price.isEmpty else { return nil }
        return count + " × " + price
    }
    /// What an item needs only now and then.
    private func itemMenu(_ item: Binding<ScannedReceipt.Item>) -> some View {
        let id: UUID = item.wrappedValue.id
        return Menu {
            if receiptImage != nil {
                Button(tr("对照原收据", "Compare with receipt", "Banding dengan resit"), systemImage: "viewfinder") { comparingItem = item.wrappedValue }
            }
            Button(tr("数量与单价", "Quantity & unit price", "Kuantiti & harga seunit"), systemImage: "number") {
                if detailed.contains(id) { detailed.remove(id) } else { detailed.insert(id) }
            }
            Divider()
            Button(tr("删除商品", "Remove item", "Buang item"), systemImage: "trash", role: .destructive) { items.removeAll { $0.id == id } }
        } label: {
            Image(systemName: "ellipsis").foregroundStyle(Color.secondary).frame(width: 34, height: 34).contentShape(Rectangle())
        }
        .accessibilityLabel(tr("商品选项", "Item options", "Pilihan item"))
    }
    private func itemAmount(_ item: Binding<ScannedReceipt.Item>) -> some View {
        let large: Bool = typeSize.isAccessibilitySize
        return HStack(spacing: 8) {
            Text(unitLabel).foregroundStyle(.secondary)
            TextField("0.00", text: item.amount).keyboardType(.decimalPad)
                .multilineTextAlignment(large ? .leading : .trailing).frame(width: large ? nil : amountWidth)
                .accessibilityLabel(tr("这项金额", "Line total", "Jumlah item"))
        }
    }
    private func itemRow(_ item: Binding<ScannedReceipt.Item>) -> some View {
        // At the largest text sizes the amount gets a line of its own.
        let large: Bool = typeSize.isAccessibilitySize
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                TextField(tr("项目名称", "Item name", "Nama item"), text: item.name, axis: .vertical)
                    .fontWeight(.semibold)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityLabel(tr("商品名称", "Item name", "Nama item"))
                if !large { itemAmount(item) }
                itemMenu(item).padding(.top, -6)
            }
            if large { itemAmount(item) }
            if !detailed.contains(item.wrappedValue.id), let quantity = quantityText(item.wrappedValue) {
                Text(quantity).font(.footnote).foregroundStyle(.secondary).monospacedDigit()
            }
            if detailed.contains(item.wrappedValue.id) {
                HStack {
                    TextField(tr("数量", "Quantity", "Kuantiti"), text: item.quantity).keyboardType(.decimalPad)
                    Text("× " + unitLabel).foregroundStyle(.secondary)
                    TextField(tr("单价", "Unit price", "Harga seunit"), text: item.unitPrice).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                }
                Text(tr("分账按这项金额计算；有折扣时请以收据金额为准。", "Splits use the line total, including any item discount.", "Pembahagian menggunakan jumlah item termasuk diskaun.")).font(.caption).foregroundStyle(.secondary)
            }
            if item.wrappedValue.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || item.wrappedValue.amount.isEmpty {
                Text(tr("请对照照片补上名称或金额", "Check the photo for the missing name or amount", "Semak foto untuk nama atau amaun yang tiada"))
                    .font(.caption).foregroundStyle(IslandPalette.pumpkin)
            }
            if let index = items.firstIndex(where: { $0.id == item.wrappedValue.id }), index > 0,
               (item.wrappedValue.amount.isEmpty || ((try? toCents(item.wrappedValue.amount)) == 0 && (try? toCents(items[index - 1].amount)) == 0)) {
                Button(tr("与上一项合并名称", "Join name with previous item", "Gabung nama dengan item sebelumnya")) {
                    let continuation = items[index].name.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !continuation.isEmpty {
                        items[index - 1].name = [items[index - 1].name, continuation].filter { !$0.isEmpty }.joined(separator: " ")
                        items.remove(at: index)
                    }
                }.font(.caption).buttonStyle(.borderless)
            }
            if byItem { ItemFaces(people: named, chosen: item.people) }
        }
        .padding(.vertical, 4)
        // The line under an item starts at its name, not under the amount.
        .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
    }
    private var itemsSection: some View {
        Section {
            if existingID.isEmpty {
                Toggle(tr("按物品保存分类", "Save categories by item", "Simpan kategori mengikut item"), isOn: $itemizeCategories)
                if savesCategories {
                    AICategorySettings()
                    Text(tr("税、服务费和折扣会分摊到每样东西，各人付自己的那份。", "Tax, service charge and discount are spread over the items, so each person pays their part.", "Cukai, caj servis dan diskaun dibahagi kepada setiap item, jadi setiap orang membayar bahagiannya."))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            if !scanNotice.isEmpty { Text(scanNotice).font(.caption).foregroundStyle(IslandPalette.pumpkin) }
            if let receiptImage {
                DisclosureGroup(tr("对照收据照片", "Compare receipt photo", "Banding foto resit")) {
                    Image(uiImage: receiptImage).resizable().scaledToFit()
                }
            }
            ForEach(items) { row in
                let item: Binding<ScannedReceipt.Item> = rowBinding(row, in: $items)
                itemRow(item)
                if savesCategories {
                    VStack(alignment: .leading, spacing: 0) {
                        CategoryField(title: tr("物品分类", "Item category", "Kategori item"), selection: Binding(get: { item.wrappedValue.category }, set: {
                            manualItemCategories.insert(item.wrappedValue.id); item.wrappedValue.category = $0
                        }), identifier: "receipt.item.category")
                        AIClassificationRow(text: item.wrappedValue.name, categories: model.ledger.categoryNames, category: item.category, manuallySelected: manualItemCategories.contains(item.wrappedValue.id) || busy || model.isWorking("receipt-save"), classifyInitial: true, gap: 6)
                    }
                }
            }
            ActionRow(title: tr("补上漏掉的商品", "Add missing item", "Tambah item tertinggal"), symbol: "plus", color: IslandPalette.mint) { items.append(ScannedReceipt.Item(name: "", amount: "")) }
            if !items.isEmpty {
                let sum = items.reduce(0) { $0 + ((try? optionalMoney($1.amount)) ?? 0) }
                LabeledContent(tr("商品合计", "Items total", "Jumlah item"), value: receiptMoney(sum))
                if let base = try? toCents(subtotal), base != sum {
                    Text(tr("与小计相差：", "Difference from subtotal: ", "Beza daripada subjumlah: ") + receiptMoney(base - sum)).foregroundStyle(IslandPalette.pumpkin).font(.caption)
                }
            }
            // The dishes in the middle of the table, once everyone has their own.
            if byItem && named.count > 1 && !unassigned.isEmpty && unassigned.count < items.count {
                ActionRow(title: tr("剩下的大家平分", "Share the rest equally", "Kongsi baki sama rata"), symbol: "person.2.fill", color: IslandPalette.berry) {
                    let everyone: Set<UUID> = Set(named.map(\.id))
                    for index in unassigned { items[index].people = everyone }
                    FeedbackHaptics.selection()
                }
                .accessibilityIdentifier("receipt.shareRest")
            }
        } header: {
            Text(tr("3. 项目明细", "3. Items", "3. Butiran item"))
        } footer: {
            if byItem { Text(tr("共享项目可选择多人；所选的人均分这项费用。", "Select several people for a shared item; they split its cost equally.", "Pilih beberapa orang untuk berkongsi kos item sama rata.")) }
        }
    }
    private var resultSection: some View {
        // Worked out once per redraw: every keystroke on this screen redraws it.
        let matches: [Expense] = matching
        let split: (food: [Int], totals: [Int])? = try? breakdown()
        return Section(tr("4. 每人应付", "4. Each person pays", "4. Bayaran setiap orang")) {
            if let result = split {
                let ringgit: [Int]? = try? ringgitShares(result)
                ForEach(Array(people.enumerated()), id: \.element.id) { index, person in
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 12) {
                            IslandAvatar(name: person.name, size: 44).accessibilityHidden(true)
                            Text(person.name).font(.headline)
                            Spacer()
                            VStack(alignment: .trailing, spacing: 2) {
                                if let ringgit, index < ringgit.count {
                                    AnimatedMoney(cents: ringgit[index]).font(.title3.bold())
                                }
                                if currency != "MYR" {
                                    Text(receiptMoney(result.totals[index])).font(.caption).foregroundStyle(.secondary).monospacedDigit()
                                }
                            }
                        }
                        if byItem {
                            ForEach(items.filter { $0.people.contains(person.id) }) { item in
                                HStack(alignment: .top) {
                                    Text(item.name).fixedSize(horizontal: false, vertical: true)
                                    Spacer()
                                    Text(receiptMoney(itemShare(item, person: person.id))).monospacedDigit()
                                }.font(.subheadline)
                            }
                        } else { Text(tr("全部商品均分", "All items split equally", "Semua item dibahagi sama rata")).font(.subheadline) }
                        Divider()
                        LabeledContent(tr("项目金额", "Items amount", "Amaun item"), value: receiptMoney(result.food[index]))
                        LabeledContent(tr("税费、折扣及舍入", "Charges, discount & rounding", "Caj, diskaun & pembundaran"), value: receiptMoney(result.totals[index] - result.food[index]))
                            .foregroundStyle(.secondary)
                    }.padding(.vertical, 6)
                }
                ShareLink(item: splitSummary(result)) {
                    IslandRowLabel(title: tr("分享分账明细", "Share split details", "Kongsi butiran pembahagian"), symbol: "square.and.arrow.up", color: IslandPalette.sky).faintWhenDisabled()
                }.disabled(!reviewed)

                Text(tr("税费、服务费、折扣和舍入按各自的项目金额比例分摊；全部均分时平均分摊，尾数自动补齐。", "Charges, discounts and rounding follow each person's item amount, or are shared equally when splitting equally; cents are balanced automatically.", "Caj, diskaun dan pembundaran mengikut amaun item setiap orang, atau dibahagi sama rata jika dipilih; baki sen diseimbangkan.")).font(.caption).foregroundStyle(.secondary)
            } else {
                Text(validationMessage).font(.caption).foregroundStyle(IslandPalette.pumpkin)
            }
            if !matches.isEmpty || !existingID.isEmpty {
                if existingID.isEmpty, matches.count == 1, let match = matches.first {
                    ActionRow(title: tr("补充到已有付款", "Attach to existing payment", "Lampir pada bayaran sedia ada"), symbol: "link", color: IslandPalette.sky) { existingID = match.id }
                    Text(match.displayName + " · " + money(match.cents)).font(.caption).foregroundStyle(.secondary)
                }
                Picker(tr("保存到", "Save to", "Simpan ke"), selection: $existingID) {
                    Text(tr("新增账目", "New expense", "Belanja baharu")).tag("")
                    ForEach(matches) { entry in Text(entry.displayName + " · " + dateLabel(entry.date)).tag(entry.id) }
                }
                Text(tr("这笔付款已入账？选原账目，避免重复。", "Already recorded? Choose the original payment to avoid duplicates.", "Sudah direkod? Pilih bayaran asal supaya tidak berganda.")).font(.caption)
                if existingID.isEmpty {
                    Toggle(tr("这是另一笔付款", "This is a separate payment", "Ini bayaran berasingan"), isOn: $separateReceiptPayment)
                }
            }
            if existingID.isEmpty && !savesCategories {
                CategoryField(selection: $category, identifier: "receipt.category")
            }
            Toggle(tr("已核对日期、项目和金额", "Date, items and amounts checked", "Tarikh, item dan amaun disemak"), isOn: $reviewed)
            Button(tr("保存分账", "Save split", "Simpan pembahagian")) { save() }
                .buttonStyle(LedgerPrimaryActionStyle()).disabled(!canSave(split, matches))
        }
    }
    private func itemShare(_ item: ScannedReceipt.Item, person: UUID) -> Int {
        let owners = people.filter { item.people.contains($0.id) }
        guard let index = owners.firstIndex(where: { $0.id == person }),
              let cents = try? optionalMoney(item.amount), cents > 0,
              let parts = try? ReceiptSplit.allocate(cents, weights: Array(repeating: 1, count: owners.count)) else { return 0 }
        return parts[index]
    }
    private func splitSummary(_ result: (food: [Int], totals: [Int])) -> String {
        var lines: [String] = [merchant, dateLabel(date), tr("实付总额：", "Paid total: ", "Jumlah akhir: ") + printedTotal + " " + currency]
        let ringgit: [Int]? = try? ringgitShares(result)
        if currency != "MYR", let rate, let total = try? ringgitTotal() {
            lines.append(tr("折合马币：", "In ringgit: ", "Dalam ringgit: ") + money(total) + " (1 \(currency) = RM \(rate.text))")
        }
        for (index, person) in people.enumerated() {
            var owed: String = receiptMoney(result.totals[index])
            if currency != "MYR", let ringgit, index < ringgit.count { owed = money(ringgit[index]) + " (" + owed + ")" }
            lines.append("\n" + person.name + " · " + owed)
            if byItem {
                for item in items where item.people.contains(person.id) {
                    lines.append(item.name + " · " + receiptMoney(itemShare(item, person: person.id)))
                }
            } else { lines.append(tr("全部商品均分", "All items split equally", "Semua item dibahagi sama rata")) }
            lines.append(tr("项目金额：", "Items amount: ", "Amaun item: ") + receiptMoney(result.food[index]))
            lines.append(tr("税费、折扣及舍入：", "Charges, discount & rounding: ", "Caj, diskaun & pembundaran: ") + receiptMoney(result.totals[index] - result.food[index]))
        }
        return lines.joined(separator: "\n")
    }
    private var validationMessage: String {
        do { _ = try breakdown(); return "" } catch { return error.localizedDescription }
    }
    private var reviewKey: String {
        let fields: [String] = [merchant, category, subtotal, tax, service, discount, rounding, printedTotal, existingID, String(date.timeIntervalSince1970), String(includeMe), String(byItem), String(savesCategories), currency, rateText]
        let rows = items.map { $0.id.uuidString + $0.name + $0.amount + $0.quantity + $0.unitPrice + $0.category + $0.people.map(\.uuidString).sorted().joined(separator: ",") }
        return (fields + rows + friends.map { $0.id.uuidString + $0.name }).joined(separator: "|")
    }
    var body: some View {
        let _ = uiLocale.identifier
        ScrollViewReader { proxy in
        Form {
            captureSection.id(0)
            if hasReceipt {
                reviewSection.id(1)
                peopleSection.id(2)
                itemsSection.id(3)
                resultSection.id(4)
            }
        }.yuejiListSurface().numberPadBar().navigationTitle(tr("收据分账", "Receipt split", "Bahagi resit")).navigationBarTitleDisplayMode(.inline)
            .sheet(item: $comparingItem) { item in
                if let receiptImage { ReceiptComparisonView(image: receiptImage, item: item, unit: unitLabel).ledgerFeedback(modal: true) }
            }
            .onChange(of: reviewKey) { _, _ in reviewed = false; separateReceiptPayment = false }
            // A new currency fetches today's rate; the person can still type their own.
            .task(id: currency) { await loadRate() }
            .disabled(model.isWorking("receipt-save"))
            .moonAtWork(model.isWorking("receipt-save"), tr("正在保存", "Saving", "Menyimpan"))
            .sheet(isPresented: $camera) {
                ReceiptCamera { result in
                    camera = false
                    switch result {
                    case .success(let data): if let data {
                        photo = nil; processedPhoto = nil
                        cameraRecognition?.cancel()
                        cameraRecognition = Task { _ = await recognize(data) }
                    }
                    case .failure(let failure): error = failure.localizedDescription
                    }
                }.ledgerFeedback(modal: true)
            }
            .task(id: photo) {
                guard !model.isPreview, let item = photo, processedPhoto != item else { return }
                do {
                    if let data = try await item.loadTransferable(type: Data.self) {
                        try Task.checkCancellation()
                        if await recognize(data), !Task.isCancelled, photo == item { processedPhoto = item }
                    }
                } catch is CancellationError { return }
                catch { if !Task.isCancelled { self.error = error.localizedDescription } }
            }
            .onDisappear {
                cameraRecognition?.cancel()
                scanRequest = UUID(); busy = false
            }
            .alert(tr("收据", "Receipt", "Resit"), isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) { Button("OK") {} } message: { Text(error ?? "") }
            .task(id: guideSection) {
                guard model.isPreview, let section = guideSection else { return }
                if section > 0 {
                    let amy = ReceiptPerson(name: "Amy")
                    merchant = "Lunch Cafe"; subtotal = "40.00"; tax = "2.64"; service = "4.00"
                    discount = "0.00"; rounding = "0.00"; printedTotal = "46.64"
                    friends = [amy]
                    items = [ScannedReceipt.Item(name: "Chicken rice", amount: "25.00", people: [myID]),
                             ScannedReceipt.Item(name: "Noodles", amount: "15.00", people: [amy.id])]
                    hasReceipt = true
                }
                do { try await Task.sleep(for: .milliseconds(section == 2 ? 400 : 200)) } catch { return }
                withAnimation(guideReduceMotion ? nil : .easeInOut(duration: 0.8)) {
                    proxy.scrollTo(section, anchor: .top)
                }
            }
        }

    }
    @discardableResult @MainActor private func recognize(_ data: Data) async -> Bool {
        let request = UUID(); scanRequest = request
        let selectedProvider = aiProvider, selectedAI = receiptAI
        let store = LocalStore.shared
        busy = true; reviewed = false
        scanningImage = UIImage(data: data)
        defer { if scanRequest == request { busy = false; scanningImage = nil } }
        do {
            let receipt: ScannedReceipt = try await ReceiptRecognizer.scan(data, provider: selectedProvider, useAI: selectedAI)
            guard !Task.isCancelled, scanRequest == request,
                  store.isActive, aiProvider == selectedProvider, receiptAI == selectedAI else { return false }
            scanNotice = receipt.scanNotice
            merchantAddress = receipt.merchantAddress; merchantPhone = receipt.merchantPhone
            merchant = receipt.merchant; category = "其他"; subtotal = receipt.subtotal; tax = receipt.tax
            service = receipt.service; discount = receipt.discount; rounding = receipt.rounding
            printedTotal = receipt.total; items = receipt.items; date = receipt.date ?? Date()
            currency = Currency.codes.contains(receipt.currency) ? receipt.currency : "MYR"
            dateMissing = receipt.date == nil; existingID = ""; separateReceiptPayment = false; hasReceipt = true; receiptImage = UIImage(data: data)
            Feedback.play(.ready)
            return true
        } catch is CancellationError { return false }
        catch { if !Task.isCancelled, scanRequest == request { self.error = error.localizedDescription; Feedback.play(.refused) }; return false }
    }
    private func save() {
        do {
            let result = try breakdown()
            guard !existingID.isEmpty || matching.isEmpty || separateReceiptPayment else { throw LedgerError.invalid("Review the matching payment first") }
            guard !merchant.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw LedgerError.invalid("Enter merchant") }
            let previous: Expense?
            if !existingID.isEmpty {
                guard let original = matching.first(where: { $0.id == existingID }) else { throw LedgerError.invalid("Re-select the original payment") }
                previous = original
            } else { previous = nil }
            // A foreign receipt is saved in ringgit at the rate, keeping the amount as printed. A payment
            // already recorded keeps its own ringgit amount, and the shares follow it.
            let fx: ForeignAmount? = try foreignTotal()
            let total: Int
            if let previous { total = previous.cents } else if let fx { total = try fx.myrCents() } else { total = try toCents(printedTotal) }
            let owed: [Int] = currency == "MYR" ? result.totals : try inRinggit(result.totals, total: total)
            let shares = people.enumerated().compactMap { index, person -> Share? in
                guard person.id != myID, owed[index] > 0 else { return nil }
                return Share(name: person.name.trimmingCharacters(in: .whitespacesAndNewlines), cents: owed[index])
            }
            let unit: String = unitLabel
            var details = items.map { item -> String in
                let owners = byItem ? people.filter { item.people.contains($0.id) } : people
                let names: String = owners.map(\.name).joined(separator: ", ")
                return "\(item.name) · \(unit) \(item.amount) → \(names)"
            }
            details.append("Subtotal \(unit) \(subtotal); tax \(unit) \(tax.isEmpty ? "0.00" : tax); service \(unit) \(service.isEmpty ? "0.00" : service); discount \(unit) \(discount.isEmpty ? "0.00" : discount); rounding \(unit) \(rounding.isEmpty ? "0.00" : rounding)")
            if let fx { details.append("Rate: 1 \(fx.currency) = RM \(fx.quote.text) · \(money(total))") }
            for (i, person) in people.enumerated() { details.append(person.name + ": " + money(owed[i])) }
            let summary = details.joined(separator: "\n") + "\n\n" + splitSummary(result)
            guard summary.count <= 20_000 else { throw reviewError("收据明细过长，请缩短商品或朋友名称。", "Receipt details are too long. Shorten item or friend names.", "Butiran resit terlalu panjang. Pendekkan nama item atau rakan.") }
            let recordedDate = date
            var newExpense = Expense(merchant: merchant, cents: total, date: recordedDate, category: category, source: "Receipt", shares: shares, receiptSummary: summary)
            newExpense.foreign = fx
            newExpense.receiptMerchantAddress = merchantAddress.isEmpty ? nil : merchantAddress
            newExpense.receiptMerchantPhone = merchantPhone.isEmpty ? nil : merchantPhone
            if !merchantAddress.isEmpty { newExpense.place = ExpensePlace(name: merchant, address: merchantAddress) }
            if savesCategories {
                var classified: [ExpenseItem] = try classifiedItems()
                if currency != "MYR" {
                    // Items are kept in ringgit, adding up to the payment.
                    var weights: [Int] = []
                    for item in classified { weights.append(item.cents) }
                    let converted: [Int] = try inRinggit(weights, total: total)
                    for index in classified.indices { classified[index].cents = converted[index] }
                }
                newExpense.items = classified
                newExpense = try newExpense.applyingItemOwnership()
                try newExpense.validateItems(allowedCategories: model.ledger.categoryNames)
            }
            let savedExpense = newExpense
            model.perform(key: "receipt-save", action: { ledger in
                if let previous {
                    guard let i = ledger.expenses.firstIndex(where: { $0.id == previous.id }), ledger.expenses[i] == previous else { throw LedgerError.invalid("Record changed. Reopen it.") }
                    ledger.expenses[i].shares = shares; ledger.expenses[i].receiptSummary = summary; ledger.expenses[i].date = recordedDate
                    ledger.expenses[i].receiptMerchantAddress = savedExpense.receiptMerchantAddress
                    ledger.expenses[i].receiptMerchantPhone = savedExpense.receiptMerchantPhone
                    if ledger.expenses[i].place == nil { ledger.expenses[i].place = savedExpense.place }
                } else { ledger.expenses.append(savedExpense) }
            }, completion: { _ in
                model.showSaved(); hasReceipt = false; photo = nil; receiptImage = nil; items = []; existingID = ""; reviewed = false; currency = "MYR"
            }, failure: { self.error = $0.localizedDescription })
        } catch { self.error = error.localizedDescription }
    }
}

/// Under a `ZoomPhoto`: how to look closer.
struct ZoomPhotoHint: View {
    var body: some View {
        Text(tr("双指放大，点两下看小字。", "Pinch, or tap twice, to read the small print.", "Cubit, atau ketik dua kali, untuk membaca tulisan kecil."))
            .font(.footnote).foregroundStyle(.secondary)
            .multilineTextAlignment(.center).padding(.horizontal, 16)
    }
}

/// A photo to look at closely: as wide as its place, larger with a pinch, and two taps to the small print and back.
struct ZoomPhoto: UIViewRepresentable {
    let image: UIImage
    func makeUIView(context: Context) -> PhotoScroll { PhotoScroll(image) }
    func updateUIView(_ view: PhotoScroll, context: Context) { view.show(image) }

    final class PhotoScroll: UIScrollView, UIScrollViewDelegate {
        private let photo = UIImageView()
        private var fitted: CGSize = .zero
        init(_ image: UIImage) {
            super.init(frame: .zero)
            delegate = self
            maximumZoomScale = 6
            showsVerticalScrollIndicator = false
            showsHorizontalScrollIndicator = false
            photo.contentMode = .scaleAspectFit
            photo.image = image
            // Round like the card it stands in, also when it is shorter than that.
            photo.layer.cornerRadius = YueJiShape.card
            photo.layer.cornerCurve = .continuous
            photo.clipsToBounds = true
            photo.isAccessibilityElement = true
            photo.accessibilityTraits = .image
            photo.accessibilityLabel = tr("收据照片", "Receipt photo", "Foto resit")
            addSubview(photo)
            let twice = UITapGestureRecognizer(target: self, action: #selector(tappedTwice(_:)))
            twice.numberOfTapsRequired = 2
            addGestureRecognizer(twice)
        }
        required init?(coder: NSCoder) { nil }
        func show(_ image: UIImage) {
            guard photo.image !== image else { return }
            photo.image = image
            fitted = .zero
            setNeedsLayout()
        }
        override func layoutSubviews() {
            super.layoutSubviews()
            if bounds.size != fitted, bounds.width > 0, let size = photo.image?.size, size.width > 0 {
                fitted = bounds.size
                zoomScale = 1
                photo.frame = CGRect(x: 0, y: 0, width: bounds.width, height: bounds.width * size.height / size.width)
                contentSize = photo.frame.size
            }
            centre()
        }
        /// A photo shorter than its place stands in the middle of it.
        private func centre() {
            let spare: CGFloat = max(0, bounds.height - contentSize.height) / 2
            photo.center = CGPoint(x: contentSize.width / 2, y: contentSize.height / 2 + spare)
        }
        func viewForZooming(in scrollView: UIScrollView) -> UIView? { photo }
        func scrollViewDidZoom(_ scrollView: UIScrollView) { centre() }
        @objc private func tappedTwice(_ tap: UITapGestureRecognizer) {
            guard zoomScale < 1.05 else { return setZoomScale(1, animated: true) }
            let point: CGPoint = tap.location(in: photo)
            let part = CGSize(width: bounds.width / 2.5, height: bounds.height / 2.5)
            zoom(to: CGRect(x: point.x - part.width / 2, y: point.y - part.height / 2, width: part.width, height: part.height), animated: true)
        }
    }
}

private struct ReceiptComparisonView: View {
    @Environment(\.locale) private var uiLocale
    let image: UIImage
    let item: ScannedReceipt.Item
    let unit: String
    @Environment(\.dismiss) private var dismiss
    @State private var region: UIImage?
    @State private var searching = true
    var body: some View {
        let _ = uiLocale.identifier
        NavigationStack {
            VStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text(item.name.isEmpty ? tr("待核对商品", "Item to review", "Item untuk disemak") : item.name).lineLimit(2)
                        Spacer(minLength: 0)
                        Text(unit + " " + item.amount).monospacedDigit().fixedSize()
                            .accessibilityLabel(tr("这项金额", "Line total", "Jumlah item") + " " + unit + " " + item.amount)
                    }
                    .font(.headline)
                    if let region {
                        Image(uiImage: region).resizable().scaledToFit()
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .frame(maxWidth: .infinity, maxHeight: 140)
                            .accessibilityHidden(true)
                        Text(tr("对应区域（请核对）", "Matching area — please check", "Kawasan sepadan — sila semak")).font(.footnote).foregroundStyle(.secondary)
                    } else if searching {
                        WaxingMoonIndicator(size: 24).frame(maxWidth: .infinity)
                    } else {
                        Text(tr("未能可靠定位，请对照下方完整收据。", "Could not locate a unique match. Check the full receipt below.", "Tiada padanan unik. Semak resit penuh di bawah.")).font(.footnote).foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .elegantCard()
                .padding(.horizontal, 16)
                ZoomPhoto(image: image)
                    .clipShape(RoundedRectangle(cornerRadius: YueJiShape.card, style: .continuous))
                    .padding(.horizontal, 16)
                ZoomPhotoHint()
            }
            .padding(.vertical, 10)
            .yuejiPageSurface().yuejiSheetSurface()
            .navigationTitle(tr("对照收据", "Compare receipt", "Banding resit")).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("关闭", "Close", "Tutup"), systemImage: "xmark") { dismiss() } } }
            .task {
                let renderer = UIGraphicsImageRenderer(size: image.size)
                let normalized = renderer.image { _ in image.draw(in: CGRect(origin: .zero, size: image.size)) }
                guard let cg = normalized.cgImage else { searching = false; return }
                let name = item.name
                let crop = await Task.detached(priority: .userInitiated) { () -> CGImage? in
                    let request = VNRecognizeTextRequest()
                    request.recognitionLevel = .accurate
                    guard !name.isEmpty, (try? VNImageRequestHandler(cgImage: cg).perform([request])) != nil else { return nil }
                    let key = ReceiptGrid.normalized(name)
                    let matches = (request.results ?? []).filter {
                        guard let text = $0.topCandidates(1).first?.string else { return false }
                        let value = ReceiptGrid.normalized(text)
                        return key.count >= 4 && (value.contains(key) || (value.count >= 6 && key.hasPrefix(value)))
                    }
                    guard matches.count == 1, let box = matches.first?.boundingBox else { return nil }
                    let top = max(0, 1 - box.maxY - box.height)
                    let bottom = min(1, 1 - box.minY + box.height * 2)
                    return cg.cropping(to: CGRect(x: 0, y: top * Double(cg.height), width: Double(cg.width), height: (bottom - top) * Double(cg.height)).integral)
                }.value
                guard !Task.isCancelled else { return }
                region = crop.map { UIImage(cgImage: $0) }; searching = false
            }
        }
    }
}

extension PriceTag {
    /// Reads a shelf price tag on the iPhone: each line of text with how tall it's printed, top to bottom.
    static func read(_ data: Data) async throws -> PriceDraft? {
        let lines: [PriceTagLine] = try await Task.detached(priority: .userInitiated) { () -> [PriceTagLine] in
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
            try VNImageRequestHandler(data: data).perform([request])
            let observations: [VNRecognizedTextObservation] = (request.results ?? []).sorted { (a: VNRecognizedTextObservation, b: VNRecognizedTextObservation) -> Bool in
                a.boundingBox.midY > b.boundingBox.midY
            }
            var result: [PriceTagLine] = []
            for observation in observations {
                guard let text = observation.topCandidates(1).first?.string else { continue }
                result.append(PriceTagLine(text: text, height: Double(observation.boundingBox.height)))
            }
            return result
        }.value
        return parse(lines)
    }
}
