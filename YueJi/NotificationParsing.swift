import Foundation
import CryptoKit

struct TNGParsed {
    let kind: String
    let cents: Int
    let party: String
    var recipient: String? = nil
    var sourceBank: String = "TNG"
    var transactionDate: Date? = nil
    var accountSuffix: String? = nil
    var reference: String? = nil
    var transferPeer: String? = nil
}

// A confirmed incoming notification changes the wallet in the positive
// direction even if its purpose (repayment, income, own transfer) is pending.
func tngSignedAmount(_ notice: TNGNotice) -> String {
    notice.accountDirection.formattedAmount(notice.cents ?? 0)
}

func notificationText(_ value: String) -> String {
    value.replacingOccurrences(of: "\u{200B}", with: "")
        .replacingOccurrences(of: "\u{FEFF}", with: "")
        .split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
}

func notificationTitleKey(_ value: String) -> String {
    friendKey(notificationText(value)).replacingOccurrences(of: "’", with: "'")
        .trimmingCharacters(in: .punctuationCharacters)
}

let tngNotificationTitles = ["duitnow payment", "payment", "auto-debit payment", "successful toll payment", "transfer successful", "duitnow transfer is successful", "ka-ching! incoming money", "you've received money"]

let tngAppTitles = ["tng", "tng ewallet", "touch 'n go ewallet", "touch n go ewallet"]

/// Banks write larger amounts with grouping commas ("1,500.00"). The templates only accept them in groups of three.
func notificationCents<S: StringProtocol>(_ amount: S) throws -> Int {
    try toCents(String(amount).replacingOccurrences(of: ",", with: ""))
}

func parseTNG(_ body: String, title: String = "") -> TNGParsed? {
    let suppliedTitle = notificationTitleKey(title)
    // A trigger may provide the app name instead of the notification heading.
    // The body must still match an entire verified transaction template.
    let titleKey = tngAppTitles.contains(suppliedTitle) ? "" : suppliedTitle
    guard titleKey.isEmpty || tngNotificationTitles.contains(titleKey) else { return nil }
    let text = notificationText(body)
    if titleKey.isEmpty || titleKey == "ka-ching! incoming money" {
        let pattern = #"\ARM\s*((?:[0-9]{1,3}(?:,[0-9]{3})+|[0-9]+)(?:\.[0-9]{2})?) received from (.{1,200}?) for (.{1,200})\.\z"#
        if let regex = try? NSRegularExpression(pattern: pattern),
           let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
           let a = Range(match.range(at: 1), in: text), let f = Range(match.range(at: 2), in: text),
           let t = Range(match.range(at: 3), in: text), let cents = try? notificationCents(text[a]) {
            let sender = String(text[f]).trimmingCharacters(in: .whitespacesAndNewlines)
            let recipient = String(text[t]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !sender.isEmpty && !recipient.isEmpty { return TNGParsed(kind: "incoming", cents: cents, party: sender, recipient: recipient) }
        }
    }
    // Verified received-money template. A slash remains part of the sender name.
    if titleKey.isEmpty || titleKey == "you've received money" {
        let pattern = #"\A(.{1,200}?) has transferred RM\s*((?:[0-9]{1,3}(?:,[0-9]{3})+|[0-9]+)(?:\.[0-9]{2})?) to you\.(?: Tap here to check the transaction details\.)?\z"#
        if let regex = try? NSRegularExpression(pattern: pattern),
           let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
           let senderRange = Range(match.range(at: 1), in: text),
           let amountRange = Range(match.range(at: 2), in: text),
           let cents = try? notificationCents(text[amountRange]) {
            let sender = String(text[senderRange]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !sender.isEmpty { return TNGParsed(kind: "incoming", cents: cents, party: sender) }
        }
    }
    if titleKey.isEmpty || titleKey == "successful toll payment" {
        let pattern = #"\ARM\s*((?:[0-9]{1,3}(?:,[0-9]{3})+|[0-9]+)(?:\.[0-9]{2})?) was deducted via RFID for toll payment on ([0-9]{2}-[A-Za-z]{3}-[0-9]{4} [0-9]{2}:[0-9]{2})\z"#
        if let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
           let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
           let a = Range(match.range(at: 1), in: text), let d = Range(match.range(at: 2), in: text),
           let cents = try? notificationCents(text[a]), cents > 0 {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.calendar = Calendar(identifier: .gregorian)
            formatter.timeZone = TimeZone(identifier: "Asia/Kuala_Lumpur")
            formatter.dateFormat = "dd-MMM-yyyy HH:mm"
            formatter.isLenient = false
            let raw = String(text[d])
            if let date = formatter.date(from: raw), formatter.string(from: date).lowercased() == raw.lowercased() {
                return TNGParsed(kind: "payment", cents: cents, party: "RFID Toll", transactionDate: date)
            }
        }
    }
    let patterns = [
        ("payment", "duitnow payment", #"\AYou have paid RM\s*((?:[0-9]{1,3}(?:,[0-9]{3})+|[0-9]+)(?:\.[0-9]{2})?) to (.{1,200}?)\.?\z"#),
        ("payment", "payment", #"\AYou have paid RM\s*((?:[0-9]{1,3}(?:,[0-9]{3})+|[0-9]+)(?:\.[0-9]{2})?) for (.{1,200}?)\.?\z"#),
        ("transfer", "transfer successful", #"\ARM\s*((?:[0-9]{1,3}(?:,[0-9]{3})+|[0-9]+)(?:\.[0-9]{2})?) has been successfully transferred to (.{1,200}?)\.?\z"#),
        ("transfer", "duitnow transfer is successful", #"\AYou have successfully transferred RM\s*((?:[0-9]{1,3}(?:,[0-9]{3})+|[0-9]+)(?:\.[0-9]{2})?) to (.{1,200}?)\.?\z"#)
    ]
    for (kind, expectedTitle, pattern) in patterns {
        guard titleKey.isEmpty || titleKey == expectedTitle || (kind == "payment" && ["payment", "duitnow payment", "auto-debit payment"].contains(titleKey)) else { continue }
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let amountRange = Range(match.range(at: 1), in: text), let nameRange = Range(match.range(at: 2), in: text),
              let cents = try? notificationCents(text[amountRange]) else { continue }
        let party = String(text[nameRange]).trimmingCharacters(in: .whitespacesAndNewlines)
        if !party.isEmpty { return TNGParsed(kind: kind, cents: cents, party: party) }
    }
    return nil
}

/// Only the nine observed bank templates; unrelated notifications are never posted.
private func parseKnownFinancialNotification(_ body: String, title: String = "") -> TNGParsed? {
    if let bank = parseBankNotification(body, title: title) { return bank }
    if let tng = parseTNG(body, title: title) { return tng }
    // Some automations pass Title + newline + Body as one value.
    // Only unwrap an exact known title and still require a complete verified body.
    let lines = body.split(separator: "\n", maxSplits: 1).map(String.init)
    if lines.count == 2 {
        let heading = lines[0].trimmingCharacters(in: .whitespacesAndNewlines)
        if title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || friendKey(title) == friendKey(heading) {
            if let parsed = parseBankNotification(lines[1], title: heading) ?? parseTNG(lines[1], title: heading) { return parsed }
        }
    }
    // TNG title and body may also arrive joined by spaces or with an app-name
    // heading. Strip only a known title at the start; never scan arbitrary prose.
    let text = notificationText(body)
    let suppliedTitle = notificationTitleKey(title)
    for heading in tngNotificationTitles {
        guard suppliedTitle.isEmpty || suppliedTitle == heading || tngAppTitles.contains(suppliedTitle),
              text.lowercased().hasPrefix(heading + " ") else { continue }
        let remainder = String(text.dropFirst(heading.count)).trimmingCharacters(in: .whitespacesAndNewlines)
        if let parsed = parseTNG(remainder, title: heading) { return parsed }
    }
    return nil
}

func parseBankNotification(_ body: String, title: String = "") -> TNGParsed? {
    let text = body.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ").replacingOccurrences(of: "’", with: "'")
    let heading = title.trimmingCharacters(in: .whitespacesAndNewlines)
    struct Rule {
        let bank: String, title: String, kind: String, pattern: String
        let amount: Int
        var party = 0
        var account = 0
        var reference = 0
        var date = 0
        var format = ""
    }
    let rules: [Rule] = [
        Rule(bank: "Maybank", title: "Maybank2u: Card Transaction", kind: "payment", pattern: #"\AYou've just spent (?:RM|MYR)\s*((?:[0-9]{1,3}(?:,[0-9]{3})+|[0-9]+)(?:\.[0-9]{2})?) at (.{1,200}?) with your Maybank Debit Card MasterCard ending ([0-9]{4})\. View your receipt now\.\z"#, amount: 1, party: 2, account: 3),
        Rule(bank: "Maybank", title: "Maybank2u: Funds Received", kind: "incoming", pattern: #"\AYou've just received RM\s*((?:[0-9]{1,3}(?:,[0-9]{3})+|[0-9]+)(?:\.[0-9]{2})?) in your account ending \*{3}([0-9]{4})\. REF: ([A-Za-z0-9]+)\z"#, amount: 1, account: 2, reference: 3),
        Rule(bank: "Maybank", title: "Maybank2u: Transfer", kind: "transfer", pattern: #"\ADuitNow of RM\s*((?:[0-9]{1,3}(?:,[0-9]{3})+|[0-9]+)(?:\.[0-9]{2})?) to (.{1,200}?)\. Mobile Number : \*{4}[0-9]{4}\. REF: ([A-Za-z0-9]+)\z"#, amount: 1, party: 2, reference: 3),
        Rule(bank: "Hong Leong", title: "Transaction Notice", kind: "incoming", pattern: #"\AHLB: You have received a transfer of RM\s*((?:[0-9]{1,3}(?:,[0-9]{3})+|[0-9]+)(?:\.[0-9]{2})?) into your bank account ending ([0-9]{4}) @([0-9]{2}/[0-9]{2}/[0-9]{4} [0-9]{2}:[0-9]{2}:[0-9]{2})\z"#, amount: 1, account: 2, date: 3, format: "dd/MM/yyyy HH:mm:ss"),
        Rule(bank: "Hong Leong", title: "Transaction Notice", kind: "transfer", pattern: #"\AYour transfer of RM\s*((?:[0-9]{1,3}(?:,[0-9]{3})+|[0-9]+)(?:\.[0-9]{2})?) to (.{1,200}?) is SUCCESSFUL\.\z"#, amount: 1, party: 2),
        Rule(bank: "AmBank", title: "AmOnline", kind: "incoming", pattern: #"\AAmBank/AmBank Islamic: (.{1,200}?) transferred MYR\s*((?:[0-9]{1,3}(?:,[0-9]{3})+|[0-9]+)(?:\.[0-9]{2})?) to your current/savings account \*{3}([0-9]{4}) on ([0-9]{2}/[0-9]{2}/[0-9]{2} [0-9]{2}:[0-9]{2})\z"#, amount: 2, party: 1, account: 3, date: 4, format: "dd/MM/yy HH:mm"),
        Rule(bank: "AmBank", title: "AmOnline", kind: "transfer", pattern: #"\AAmBank: RM\s*((?:[0-9]{1,3}(?:,[0-9]{3})+|[0-9]+)(?:\.[0-9]{2})?) DuitNow Transfer to \*{3}[0-9]{4}/(.{1,200}?) on ([0-9]{2}/[0-9]{2}/[0-9]{4} [0-9]{2}:[0-9]{2})\. For queries call AmBank\.\z"#, amount: 1, party: 2, date: 3, format: "dd/MM/yyyy HH:mm"),
        Rule(bank: "Ryt Bank", title: "Your money is in!", kind: "incoming", pattern: #"\AYou've received RM\s*((?:[0-9]{1,3}(?:,[0-9]{3})+|[0-9]+)(?:\.[0-9]{2})?) from (.{1,200}?) on ([0-9]{1,2}/[0-9]{1,2}/[0-9]{4}, [0-9]{1,2}:[0-9]{2} [AP]M) \(GMT\+8\)\.\z"#, amount: 1, party: 2, date: 3, format: "d/M/yyyy, h:mm a"),
        Rule(bank: "Ryt Bank", title: "Nice! Transfer settled!", kind: "transfer", pattern: #"\AYou've sent RM\s*((?:[0-9]{1,3}(?:,[0-9]{3})+|[0-9]+)(?:\.[0-9]{2})?) to (.{1,200}?) on ([0-9]{1,2}/[0-9]{1,2}/[0-9]{4}, [0-9]{1,2}:[0-9]{2} [AP]M) \(GMT\+8\) using your Main Account\.\z"#, amount: 1, party: 2, date: 3, format: "d/M/yyyy, h:mm a"),
        Rule(bank: "Ryt Bank", title: "Nice! Payment successful!", kind: "payment", pattern: #"\AYou've (?:paid|spent) RM\s*((?:[0-9]{1,3}(?:,[0-9]{3})+|[0-9]+)(?:\.[0-9]{2})?) (?:to|at) (.{1,200}?) on ([0-9]{1,2}/[0-9]{1,2}/[0-9]{4}, [0-9]{1,2}:[0-9]{2} [AP]M) \(GMT\+8\) using your (?:Main Account|(?:Ryt )?(?:debit )?card(?: ending (?:in )?[0-9]{4})?)\.\z"#, amount: 1, party: 2, date: 3, format: "d/M/yyyy, h:mm a"),
        // Its other words for a card: no day is printed, so the notice's own time counts.
        Rule(bank: "Ryt Bank", title: "Card payment completed", kind: "payment", pattern: #"\A(?:Card payment completed[^A-Za-z0-9]{1,8})?RM\s*((?:[0-9]{1,3}(?:,[0-9]{3})+|[0-9]+)(?:\.[0-9]{2})?) (?:paid|spent) (?:at|to) (.{1,200}?)(?: on ([0-9]{1,2}/[0-9]{1,2}/[0-9]{4}, [0-9]{1,2}:[0-9]{2} [AP]M) \(GMT\+8\))? using your (?:Main Account|(?:Ryt )?(?:debit )?card(?: ending (?:in )?[0-9]{4})?)\.?\z"#, amount: 1, party: 2, date: 3, format: "d/M/yyyy, h:mm a"),
        // To a person's or my own account: what it was for is asked. Without an account number it is a shop.
        Rule(bank: "RHB", title: "Payment Successful", kind: "transfer", pattern: #"\AYou've paid (.{1,200}?)/\*{2,6}[0-9]{4} MYR\s*((?:[0-9]{1,3}(?:,[0-9]{3})+|[0-9]+)(?:\.[0-9]{2})?) via DuitNow on ([0-9]{1,2}/[0-9]{1,2}/[0-9]{4} [0-9]{1,2}:[0-9]{2}:[0-9]{2} [AP]M)\.\z"#, amount: 2, party: 1, date: 3, format: "d/M/yyyy h:mm:ss a"),
        Rule(bank: "RHB", title: "Payment Successful", kind: "payment", pattern: #"\AYou've paid ([^/]{1,200}?) MYR\s*((?:[0-9]{1,3}(?:,[0-9]{3})+|[0-9]+)(?:\.[0-9]{2})?) via DuitNow(?: QR)? on ([0-9]{1,2}/[0-9]{1,2}/[0-9]{4} [0-9]{1,2}:[0-9]{2}:[0-9]{2} [AP]M)\.\z"#, amount: 2, party: 1, date: 3, format: "d/M/yyyy h:mm:ss a"),
        Rule(bank: "RHB", title: "Funds Received", kind: "incoming", pattern: #"\AYou've received MYR\s*((?:[0-9]{1,3}(?:,[0-9]{3})+|[0-9]+)(?:\.[0-9]{2})?) to your account ([0-9]{4}) on ([0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}:[0-9]{2})\.\z"#, amount: 1, account: 2, date: 3, format: "yyyy-MM-dd HH:mm:ss")
    ]
    for rule in rules {
        // Some automations pass the app's name as the heading.
        guard heading.isEmpty || headingWords(heading) == headingWords(rule.title) || exactFinancialProvider(heading) == rule.bank,
              let regex = try? NSRegularExpression(pattern: rule.pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { continue }
        func field(_ index: Int) -> String? {
            guard index > 0, let range = Range(match.range(at: index), in: text) else { return nil }
            return String(text[range]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard let amount = field(rule.amount), let cents = try? notificationCents(amount), cents > 0, cents <= 10_000_000_000 else { continue }
        var date: Date?
        if rule.date > 0, let raw = field(rule.date) {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.calendar = Calendar(identifier: .gregorian)
            formatter.timeZone = TimeZone(identifier: "Asia/Kuala_Lumpur")
            formatter.dateFormat = rule.format
            formatter.isLenient = false
            formatter.twoDigitStartDate = Date(timeIntervalSince1970: 946684800)
            guard let parsed = formatter.date(from: raw), plainDate(formatter.string(from: parsed)) == plainDate(raw) else { continue }
            date = parsed
        }
        return TNGParsed(kind: rule.kind, cents: cents, party: field(rule.party) ?? "", sourceBank: rule.bank, transactionDate: date, accountSuffix: field(rule.account), reference: field(rule.reference))
    }
    return nil
}

/// A heading without its emoji and marks: "Card payment completed 👍" is the same as without the thumb.
private func headingWords(_ title: String) -> String {
    title.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }.joined(separator: " ")
}

/// The same date whether or not a bank writes 2/1 as 02/01.
private func plainDate(_ text: String) -> String {
    text.replacingOccurrences(of: #"(?<![0-9:])0(?=[0-9])"#, with: "", options: .regularExpression)
}

// Shared fallback for banks and TNG. Never guesses a financial posting.
/// Removes formatting and common legal suffixes only; no fuzzy name matching.
func merchantIdentity(_ name: String) -> String {
    let words = name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
        .components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
    return words.filter { !["sdn", "bhd", "berhad", "ltd", "limited"].contains($0) }.joined(separator: " ")
}

/// Whether two names are one shop. Apple Pay says "MR DIY" where the bank says "MR DIY (KK)-ITP".
func sameShop(_ one: String, _ other: String) -> Bool {
    let a: String = merchantIdentity(one)
    let b: String = merchantIdentity(other)
    guard !a.isEmpty, !b.isEmpty else { return false }
    if a == b { return true }
    let short: String = a.count < b.count ? a : b
    let long: String = a.count < b.count ? b : a
    return short.count >= 4 && long.hasPrefix(short + " ")
}

func singleNotificationAmount(_ body: String) -> Int? {
    let amounts: [Int?] = ringgitAmounts(body)
    return amounts.count == 1 ? amounts[0] : nil
}

/// Every ringgit amount in the words, such as the sum moved and the balance left.
func notificationAmounts(_ body: String) -> [Int] { ringgitAmounts(body).compactMap { $0 } }

private func ringgitAmounts(_ body: String) -> [Int?] {
    let pattern = #"(?i)(?<![A-Za-z0-9])(?:RM|MYR)\s*((?:[0-9]{1,3}(?:,[0-9]{3})+|[0-9]+)(?:\.[0-9]{2})?)(?![0-9]|[.,][0-9])"#
    guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
    let matches = regex.matches(in: body, range: NSRange(body.startIndex..., in: body))
    return matches.map { match -> Int? in
        guard let range = Range(match.range(at: 1), in: body) else { return nil }
        return try? toCents(String(body[range]).replacingOccurrences(of: ",", with: ""))
    }
}

/// Which way money went in words no rule reads: true for in, false for out, nil when they say neither or both.
/// It only helps to find the other half of a transfer. Nothing is ever recorded as spending or income from it.
func transferDirection(_ words: String) -> Bool? {
    let text = words.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ").replacingOccurrences(of: "’", with: "'")
    let into: Bool = notificationMatches(text, #"\bto you\b|\b(?:to|into|in) your (?:[\w/-]+ ){0,3}(?:account|a/c|wallet|card)\b|\breceived\b(?! by)|\bcredited\b(?! (?:in)?to (?!your))|\b(?:incoming|masuk|diterima|menerima|dikreditkan)\b|\b(?:kepada|ke akaun) anda\b|到账|入账|收到|转入|收款"#)
    let out: Bool = notificationMatches(text, #"\bfrom your\b|\b(?:debited|deducted|outgoing|keluar|didebitkan|ditolak|dibayar|membayar)\b|\byou(?:'ve| have)?(?: successfully)? (?:transferred|sent|paid|spent)\b|\b(?:transfer(?:red)?|sent|dihantar|dipindahkan|pindahan)\s+(?:(?:of\s+|sebanyak\s+)?(?:RM|MYR)\s*[0-9][0-9.,]*\s+)?(?:to|kepada|ke)\s+(?!you|anda|akaun anda)|\bpayment (?:of|to|made)\b|\bdari(?:pada)? akaun anda\b|转出|付款|支付|扣款|汇出"#)
    return into == out ? nil : into
}

/// Whether two names are one person: nil when either says nothing, is masked, or is only a bank or wallet.
/// Banks cut long names short and change their order.
func samePersonName(_ one: String?, _ other: String?) -> Bool? {
    guard let one, let other, !one.contains("*"), !other.contains("*"), financialProvider(one) == nil, financialProvider(other) == nil else { return nil }
    let a: String = merchantIdentity(one)
    let b: String = merchantIdentity(other)
    guard a.rangeOfCharacter(from: .letters) != nil, b.rangeOfCharacter(from: .letters) != nil else { return nil }
    if a == b { return true }
    let short: String = a.count < b.count ? a : b
    let long: String = a.count < b.count ? b : a
    if short.count >= 8, long.hasPrefix(short) { return true }
    return Set(a.split(separator: " ")) == Set(b.split(separator: " "))
}

func notificationReference(_ body: String) -> String? {
    let pattern = #"(?i)\b(?:ref(?:erence)?(?:\s+(?:no|number|id))?\.?|transaction\s+(?:id|no)\.?)\s*[:#]\s*([A-Z0-9-]{3,100})"#
    guard let regex = try? NSRegularExpression(pattern: pattern),
          let match = regex.firstMatch(in: body, range: NSRange(body.startIndex..., in: body)),
          let range = Range(match.range(at: 1), in: body) else { return nil }
    return String(body[range])
}

// Bank names improve labels only. Acceptance is not restricted to this directory.
let financialProviderAliases: [(String, [String])] = [
    ("Wise", ["wise", "transferwise"]),
    ("YouTrip", ["youtrip"]),
    // Payment wallets only: Grab/Shopee shopping notifications are not wallet identities.
    ("GrabPay", ["grabpay", "grab pay"]),
    ("Grab Card", ["grab card"]),
    ("ShopeePay", ["shopeepay", "shopee pay"]),
    ("TNG", ["tng ewallet", "touch 'n go", "touch n go", "tng"]),
    ("Maybank", ["maybank", "maybank2u", "mae"]),
    ("Hong Leong", ["hong leong", "hlb connect", "hlb"]),
    ("AmBank", ["ambank", "amonline"]), ("Ryt Bank", ["ryt bank", "ryt"]), ("RHB", ["rhb"]),
    ("CIMB", ["cimb", "cimb octo", "cimb clicks"]),
    ("Public Bank", ["public bank", "public islamic", "mypb", "pbe", "pb engage"]),
    ("HSBC", ["hsbc"]), ("OCBC", ["ocbc"]), ("UOB", ["uob", "uob tmrw"]),
    ("Standard Chartered", ["standard chartered", "sc mobile", "sc saadiq"]),
    ("Affin Bank", ["affin", "affinalways"]), ("Alliance Bank", ["alliance bank", "allianceonline"]),
    ("BSN", ["bsn", "mybsn", "bank simpanan nasional"]),
    ("Bank Islam", ["bank islam", "bimb", "bimb mobile"]),
    ("Bank Rakyat", ["bank rakyat", "irakyat"]), ("Bank Muamalat", ["bank muamalat", "imuamalat"]),
    ("MBSB Bank", ["mbsb", "m journey"]), ("Agrobank", ["agrobank", "agronet"]),
    ("Al Rajhi", ["al rajhi", "alrajhi", "rize"]),
    ("GXBank", ["gxbank", "gx bank"]), ("Boost Bank", ["boost bank"]),
    ("AEON Bank", ["aeon bank"]), ("KAF Digital Bank", ["kaf digital bank", "kaf digital"]),
    ("Bank of China", ["bank of china", "boc malaysia"]),
    ("ICBC", ["icbc", "industrial and commercial bank of china"]),
    ("China Construction Bank", ["china construction bank", "ccb malaysia"]),
    ("Citibank", ["citibank", "citi mobile"]), ("Bank Pertama", ["co-opbank pertama", "coopbank pertama", "cbp"]),
    ("Bangkok Bank", ["bangkok bank"]), ("BNP Paribas", ["bnp paribas"]),
    ("Deutsche Bank", ["deutsche bank"]), ("Bank of America", ["bank of america"]),
    ("J.P. Morgan", ["j.p. morgan", "jpmorgan"]), ("MUFG", ["mufg"]),
    ("Mizuho", ["mizuho"]), ("Sumitomo Mitsui", ["sumitomo mitsui", "smbc"]),
    ("India International Bank", ["india international bank", "iibm"]),
    ("Kuwait Finance House", ["kuwait finance house", "kfh"])
]

func validFinancialSource(_ name: String) -> Bool {
    !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && name.count <= 120 &&
    name.rangeOfCharacter(from: .controlCharacters) == nil
}

func financialProvider(_ text: String) -> String? {
    for (name, aliases) in financialProviderAliases {
        for alias in aliases {
            let pattern = #"(?i)(?<![\p{L}\p{N}])"# + NSRegularExpression.escapedPattern(for: alias) + #"(?![\p{L}\p{N}])"#
            if text.range(of: pattern, options: .regularExpression) != nil { return name }
        }
    }
    return nil
}

func notificationProvider(sourceApp: String?, title: String, body: String) -> String {
    // "银行 / TNG" is this app's own label for a bank it couldn't tell, so it names none, TNG included.
    if let raw = sourceApp?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty, raw != "银行 / TNG", validFinancialSource(raw) {
        return financialProvider(raw) ?? raw
    }
    if let provider = financialProvider(title) { return provider }
    if let channel = notificationChannel(body), let provider = exactFinancialProvider(channel.name) { return provider }
    // Do not infer the sender bank from a merchant or recipient mentioned later.
    let prefix = String(notificationText(body).prefix(120))
    if let colon = prefix.firstIndex(of: ":"), let provider = financialProvider(String(prefix[..<colon])) { return provider }
    for (name, aliases) in financialProviderAliases {
        if aliases.contains(where: { prefix.lowercased().hasPrefix($0 + ":") || prefix.lowercased().hasPrefix($0 + " ") }) { return name }
    }
    // Some banks never say who they are, but head every notice with the same words.
    let first: String = body.components(separatedBy: .newlines).first ?? ""
    let heading: String = headingWords(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? first : title)
    return bankHeadings.first { $0.headings.contains(heading) }?.bank ?? "银行 / TNG"
}

/// Headings seen on a bank's own notices. Words any bank could use, such as "Payment successful", stay out.
private let bankHeadings: [(bank: String, headings: [String])] = [
    ("Hong Leong", ["transaction notice"]),
    ("Ryt Bank", ["your money is in", "nice transfer settled", "nice payment successful", "card payment completed"])
]

// A trailing delivery channel is metadata, never part of the merchant name.
func exactFinancialProvider(_ name: String) -> String? {
    let key = notificationTitleKey(name)
    return financialProviderAliases.first { provider, aliases in
        notificationTitleKey(provider) == key || aliases.contains { notificationTitleKey($0) == key }
    }?.0
}

func notificationChannel(_ body: String) -> (name: String, range: Range<String.Index>)? {
    let pattern = #"\s+(?:via|through|melalui)\s+([^!?\n]{1,120}?)\.?\z"#
    guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
          let match = regex.firstMatch(in: body, range: NSRange(body.startIndex..., in: body)),
          let name = Range(match.range(at: 1), in: body), let range = Range(match.range, in: body) else { return nil }
    let channel = String(body[name]).trimmingCharacters(in: .whitespaces)
    // RFID describes the toll payment method, not a trailing bank sender.
    // Leave the complete sentence to the strict RFID amount/date parser.
    if notificationMatches(channel, #"\ARFID for toll payment on\s"#) { return nil }
    // DuitNow is how the money travelled, and a date follows it: that names no bank either.
    if notificationMatches(channel, #"\ADuitNow(?: QR)? on\s[0-9]"#) { return nil }
    return (channel, range)
}

extension Ledger {
    var availableSources: [String] {
        Array(Set(["手动", "Apple Pay", "TNG", "固定消费", "账单补录"] + expenses.map(\.source) + tngNotices.map(\.provider))).sorted()
    }
}

func notificationMatches(_ text: String, _ pattern: String) -> Bool {
    text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
}

func isSensitiveNotification(_ body: String, title: String) -> Bool {
    let text = notificationText(title + " " + body)
    if notificationMatches(text, #"\b(?:otp|tac|verification code|one[- ]time (?:password|code)|securetac|approve (?:this |the )?(?:payment|transaction)|payment request|request to pay)\b|验证码|动态密码|请求付款|批准交易|kod pengesahan"#) { return true }
    return false
}

func isPromotionalNotification(_ body: String, title: String) -> Bool {
    // Normalize campaign typography, without altering the original archived notice.
    func normalized(_ value: String) -> String {
        notificationText(value.precomposedStringWithCompatibilityMapping)
            .replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: "\u{2060}", with: "")
            .replacingOccurrences(of: "\u{200D}", with: "")
            .replacingOccurrences(of: "\u{200B}", with: "")
            .replacingOccurrences(of: "\u{FEFF}", with: "")
    }
    let heading = normalized(title), content = normalized(body)
    let text = heading + " " + content
    // A completed receipt may contain a marketing footer. Only a standalone,
    // unconditional money-movement sentence protects it from campaign filtering.
    let sentences = body.components(separatedBy: .newlines).flatMap {
        normalized($0).replacingOccurrences(of: #"(?<=[.!?])\s+|(?<=[。！])\s*"#, with: "\n", options: .regularExpression)
            .split(separator: "\n").map(String.init)
    }
    let amount = #"(?:RM|MYR|USD|SGD|EUR|GBP|CNY|RMB|JPY|AUD|THB|IDR|INR|HKD)\s*[\d,.]+"#
    let receiptPatterns = [
        #"you(?:'ve| have)? (?:paid|received|spent|sent)\s+\#(amount)"#,
        #"\#(amount)\s+(?:has been\s+)?received from\s+"#,
        #"\#(amount)(?:\s+cashback)?\s+(?:(?:has been|was|is)\s+)?(?:successfully\s+)?(?:credited|debited|deducted|refunded|transferred)"#,
        #"(?:your )?(?:cashback|refund|payment|transfer|purchase) (?:of )?\#(amount)\s+(?:(?:has been|was|is)\s+)?(?:credited|received|successful|completed)"#,
        #"(?:your )?payment of \#(amount) to .+ was successful"#,
        #"your (?:visa|mastercard|card|account).{0,70}(?:has been|was) (?:charged|debited|credited)\s+\#(amount)"#,
        #"we(?:'ve| have) reviewed your GrabFood report and issued you a refund of\s+\#(amount)"#,
        #"(?:您|你)?(?:已支付|已付款|已收到|已到账|已扣款|付款成功|转账成功)\s*\#(amount)"#,
        #"anda (?:telah )?(?:membayar|menerima)\s+\#(amount)"#,
        #"\#(amount)\s+(?:telah )?(?:dikreditkan|didebitkan|dibayar)"#
    ]
    let completedMoney = sentences.contains { sentence in
        guard !notificationMatches(sentence, #"\b(?:if you|when you|when using|will be|could be|eligible for|qualify for|for example|after you|once you|provided you|subject to|jika anda|apabila anda|layak mendapat|selepas anda)\b|即可|可获|有机会|满足条件|完成任务|消费后可"#) else { return false }
        guard !notificationMatches(sentence, amount + #"\s*(?:(?:worth of|worth|in|as|dalam bentuk)\s+)?(?:cashback\s+|reward\s+)?(?:vouchers?|coupons?|points|credits? to redeem|baucar|kupon|优惠券|现金券|积分|礼券)"#) else { return false }
        return notificationMatches(sentence, #"^\s*(?:"# + receiptPatterns.joined(separator: "|") + ")")
    }
    // Explicit campaign titles are never payment evidence. Mixed payment receipts
    // may contain a marketing footer, so require completed money movement first.
    if notificationMatches(heading, #"\b(?:promotion|promo|offer|sale)\b"#) { return true }
    if notificationMatches(content, #"^\s*(?:offer|promo(?:tion)?)\s*:"#) { return true }
    if completedMoney { return false }
    if notificationMatches(text, #"\b(?:promotion|promo|cashback offer|reward points)\b|\boffer\s*:|限时优惠|促销|验证码|优惠活动|promosi"#) { return true }
    let reward = notificationMatches(text, #"\b(?:cash\s?back|rewards?|discounts?|vouchers?|coupons?|points)\b|返现|回扣|优惠券|现金券|折扣|pulangan tunai|ganjaran|diskaun|baucar|kupon"#)
    let campaign = notificationMatches(text, #"\b(?:limited[- ]time|limited offer|offer ends|sale ends|shop now|claim now|tap to (?:claim|redeem|shop)|promo code|use code|minimum spend|spend (?:RM|MYR)\s*\d+.*(?:get|save|earn)|pay (?:with|using) .+ (?:and|to) (?:win|earn|save))\b|立即抢购|点击领取|限时抢购|满\s*\d+\s*减|立即兑换|限时折扣|belanja sekarang|tebus sekarang"#)
    let invitation = notificationMatches(text, #"\b(?:earn|get|enjoy|win|unlock|up to|stand a chance|when you (?:spend|pay)|make\s+\d+\s+(?:qr\s+)?payments?|dapatkan|sehingga|nikmati)\b|最高|可获|有机会|消费满"#)
    let solicitation = notificationMatches(text, #"\b(?:apply now|sign up|subscribe now|activate now|download now|exclusive deal|special offer|hurry|ends tonight|pay only|from (?:RM|MYR)\s*\d+|save (?:RM|MYR)\s*\d+)\b"#)
    let rewardReceipt = notificationMatches(text, #"\b(?:vouchers?|coupons?|baucar|kupon|reward points)\b|优惠券|现金券|积分|折扣码"#)
        && notificationMatches(text, #"\b(?:received|credited|added|awarded|ready|waiting|available|expires?|redeem|claim|diterima|menerima|terima|tebus|tuntut)\b|到账|获得|领取|发放|兑换|到期|已入账"#)
    // "RM12.50 off your card ending 1234" took money, "RM12.50 off your next order" offers it.
    let campaignAction = notificationMatches(text, #"\b(?:(?:tap|click) (?:here |now )?to (?:claim|redeem|shop|win|earn|save|collect)|claim (?:your|a)|redeem (?:your|a)|collect (?:your|a)|pay (?:just|only)\s*(?:RM|MYR)|(?:RM|MYR)\s*[\d,.]+\s*(?:off(?! your (?:[\w&'-]+ ){0,4}?(?:card|account)(?: (?:number|no\.?|ending|ended|ends)(?: in| with)?)? ?[*xX•.]{0,16}[0-9]{4})|deal)|(?:free|zero)[- ]?(?:delivery|shipping)|cashback (?:is )?(?:waiting|up for grabs)|cashback (?:will|can) be|(?:buy|get)\s+\d+\s+(?:get|free)|flash sale|payday sale|double[- ]date|bayar hanya|penghantaran percuma|tawaran istimewa)\b|点击(?:领取|抢购|兑换)|立即(?:领取|下单|抢购)|(?:仅需|只需|低至)\s*(?:RM|MYR)|免运费|免费配送|限时|返现资格|领取资格|专属优惠"#)
    let eligibleReward = reward && notificationMatches(text, #"\b(?:eligible|qualify|claim|redeem|collect|available|waiting|expires?|limited|exclusive|unlock|will receive|can receive|layak|tebus|tuntut|eksklusif)\b|可享|可得|领取|最高|资格|专属|到期|限量"#)
    // These are invitations to move money, not evidence that money moved.
    // Evaluate only after protecting a separate, completed receipt sentence.
    let paymentCampaign = notificationMatches(text, #"\b(?:reload|top[- ]?up|transfer|pay|spend)\b.{0,80}\b(?:to (?:earn|win|unlock|get)|and (?:earn|win|unlock|get)|for a chance|to enter)\b|(?:充值|转账|付款|支付).{0,40}(?:赢取|抽奖|赢大奖|送礼|享优惠)|(?:tambah nilai|bayar|pindah).{0,60}(?:untuk menang|dan menang|untuk mendapat)"#)
    let conditionalReward = reward && notificationMatches(text, #"\b(?:after you|once you|provided you|subject to|complete .{0,30}(?:payments?|transactions?)|selepas anda)\b|完成任务|消费后可|满足条件"#)
    let productCampaign = notificationMatches(text, #"\b(?:apply|activate|sign up)\b.{0,60}\b(?:loan|credit|financing|investment|insurance)\b|\b(?:loan|financing|credit limit)\b.{0,60}\b(?:pre[- ]approved|apply now|up to|available for you)\b|申请贷款|开通额度|预批额度|mohon pinjaman"#)
    return campaign || solicitation || rewardReceipt || campaignAction || eligibleReward || paymentCampaign || conditionalReward || productCampaign || (reward && invitation)
}

func isNonTransactionNotification(_ body: String, title: String) -> Bool {
    let text = notificationText(title + " " + body)
    if notificationMatches(text, #"\b(?:currently on hold|pre[- ]authori[sz](?:ation|ed)|only be charged the final amount once)\b"#) { return true }
    // Points receipts also say "received" and "transaction", but are not money.
    // Keep notices with currency amounts eligible for payment/cashback review.
    let pointsReceipt = notificationMatches(text, #"\b[0-9][0-9,]*(?:\.[0-9]+)?\s+(?:reward\s+)?points\b"#)
    let monetaryAmount = notificationMatches(text, #"(?:RM|MYR|USD|SGD|EUR|GBP|CNY|RMB|JPY|AUD|THB|IDR|INR|HKD)\s*[0-9]|[$€£¥]\s*[0-9]"#)
    if pointsReceipt && !monetaryAmount { return true }
    if notificationMatches(text, #"\b(?:(?:payment|transaction|purchase|transfer) (?:has |was |is )?(?:failed|declined|pending|rejected|cancelled)|unsuccessful|pending payment|not (?:paid|successful)|failed to (?:pay|transfer)|scheduled payment|payment (?:due|reminder))\b|付款失败|交易失败|交易取消|待付款|付款请求|交易待处理|pembayaran gagal|transaksi gagal|bayaran tertunggak"#) { return true }
    if isSensitiveNotification(body, title: title) { return true }
    return isPromotionalNotification(body, title: title)
}

/// Notes and coins moving between a bank account and the pocket.
enum CashMove: String { case out = "cashOut", into = "cash" }

/// Whether a bank says that cash was drawn or paid in at a machine. Only its words are read, and only to offer the
/// likely answer first: banks word these in their own ways, so the person always confirms.
func cashMachineMove(_ text: String) -> CashMove? {
    guard !notificationMatches(text, #"\b(?:limits?|fixed deposit|deposit insurance|fees? (?:waived|waiver)|maintenance|had (?:pengeluaran|deposit)|deposit tetap)\b|限额|定期存款|手续费"#) else { return nil }
    let out: Bool = notificationMatches(text, #"\b(?:cash|atm)\s+withdrawals?\b|\bwithdr(?:awal|awn|ew)\b|\bpengeluaran\b|取款|提款|取现"#)
    let into: Bool = notificationMatches(text, #"\bcash\s+deposit(?:s|ed)?\b|\bcash\b.{0,40}\bdeposited\b|\bdeposited\b.{0,40}\b(?:cash|cdm|atm)\b|\bdeposit\b.{0,40}\b(?:cdm|atm|cash deposit machine)\b|\bdeposit tunai\b|现金存款|存入现金|存现"#)
    if out == into { return nil }
    return out ? .out : .into
}

func shouldReviewFinancialNotification(_ body: String, title: String) -> Bool {
    guard !isNonTransactionNotification(body, title: title) else { return false }
    let text = notificationText(title + " " + body)
    // Retain unfamiliar transaction formats even if the amount is absent or foreign.
    let financial = notificationMatches(text, #"\b(?:charged|spent|paid|payment|transfer|received|deducted|credited|debited|refund|reversed|reload|top[- ]?up|purchase|transaction|cash\s?back|bayaran|pembayaran|pemindahan|pindahan|diterima|dibayar|dikreditkan|didebitkan|transaksi|pulangan|billed|sent|withdrawn|deposited|berbelanja|ditolak|dihantar)\b|刷卡|扣除|到账|收到|付款|支付|消费|扣款|转账|转入|收款|入账|退款|充值|交易|返现"#)
    let amountMentioned = notificationMatches(text, #"(?:RM|MYR|USD|SGD|EUR|GBP|CNY|RMB|JPY|AUD|THB|IDR|INR|HKD)\s*[0-9]|[$€£¥]\s*[0-9]"#)
    let completed = notificationMatches(text, #"\b(?:(?:payment|purchase|transfer|transaction) (?:successful|completed)|(?:you have|you've) (?:paid|received|sent)|(?:was|has been) (?:charged|debited|credited))\b|付款成功|支付成功|交易成功|pembayaran berjaya|transaksi berjaya"#)
    // An amount beside the person's own card or account number is theirs, whatever the other words are.
    if amountMentioned, PaymentWords.ownDigits(text) != nil { return true }
    return (financial && (amountMentioned || completed)) || (amountMentioned && cashMachineMove(text) != nil)
}

func financialReviewReason(_ body: String) -> String {
    switch cashMachineMove(body) {
    case .out: return tr("看起来是取现金，请确认；未计入消费。", "Looks like a cash withdrawal. Confirm it; it isn't counted as spending.", "Nampaknya pengeluaran tunai. Sahkan; tidak dikira sebagai belanja.")
    case .into: return tr("看起来是存现金，请说明这笔钱是什么。", "Looks like a cash deposit. Say what the money was.", "Nampaknya deposit tunai. Nyatakan wang apa itu.")
    case nil: break
    }
    if notificationMatches(body, #"\b(?:refund|cash\s?back|reversal|reload|top[- ]?up)\b|退款|返现|充值|pulangan tunai"#) {
        return "可能是退款、返现或充值，请确认用途；未计入消费。"
    }
    if singleNotificationAmount(body) == nil {
        return "金额缺失、含多个金额或不是单一马币金额，请核对原文与币种；未计入消费。"
    }
    return "已收到交易通知，但成功状态、交易类型或商户尚未完全确认；请核对原文，未计入消费。"
}

/// Existing observed templates first; source-independent grammar second.
func parseFinancialNotification(_ body: String, title: String = "", sourceApp: String? = nil) -> TNGParsed? {
    guard body.count <= 8000, title.count <= 500, !isNonTransactionNotification(body, title: title) else { return nil }
    // Some automation bridges supply the visible heading and body together.
    if title.isEmpty, let newline = body.firstIndex(of: "\n") {
        let heading = String(body[..<newline]).trimmingCharacters(in: .whitespacesAndNewlines)
        if ["money paid", "payment", "fpx payment", "card payment", "payment successful"].contains(notificationTitleKey(heading)) || PaymentWords.saysPaid(heading) {
            return parseFinancialNotification(String(body[body.index(after: newline)...]), title: heading, sourceApp: sourceApp)
        }
    }
    if let sourceApp, !sourceApp.isEmpty, !validFinancialSource(sourceApp) { return nil }
    if let grab = parseGrabCardCharge(body, title: title, sourceApp: sourceApp) { return grab }
    if let refund = parseGrabRefundNotice(body, title: title, sourceApp: sourceApp) { return refund }
    let provider = notificationProvider(sourceApp: sourceApp, title: title, body: body)
    if notificationChannel(notificationText(body)) != nil {
        return parseGenericBankNotification(body, title: title, provider: provider)
    }
    if let parsed = parseKnownFinancialNotification(body, title: title) {
        if parsed.kind == "payment" {
            guard singleNotificationAmount(body) == parsed.cents,
                  !notificationMatches(body, #"\b(?:USD|SGD|EUR|GBP|CNY|RMB|JPY|AUD|THB|IDR|INR|HKD)\s*[0-9]"#),
                  !notificationMatches(parsed.party, #"\b(?:please|click|tap|if you|when you|cashback|credited|received|pending|failed|declined)\b|[!?\n]"#) else {
                // A closing line stood where the shop's name ends; the other rules take it off first.
                return parseGenericBankNotification(body, title: title, provider: provider)
            }
        }
        if parsed.sourceBank == "TNG", provider != "银行 / TNG", provider != "TNG" {
            return parseGenericBankNotification(body, title: title, provider: provider)
        }
        // Different banks can share wording. Re-evaluate with the generic rules,
        // which still reject explicit bank-name or direction contradictions.
        if parsed.sourceBank != "TNG", provider != "银行 / TNG", parsed.sourceBank != provider {
            return parseGenericBankNotification(body, title: title, provider: provider)
        }
        return parsed
    }
    return parseGenericBankNotification(body, title: title, provider: provider)
}

// Observed Grab Visa charge template; never a GrabPay wallet debit.
func parseGrabCardCharge(_ body: String, title: String, sourceApp: String?) -> TNGParsed? {
    let source = notificationTitleKey(sourceApp ?? "")
    let heading = notificationTitleKey(title)
    guard ["", "grab", "grab card"].contains(source),
          ["", "grab", "grab card"].contains(heading),
          !source.isEmpty || heading == "grab" else { return nil }
    let text = notificationText(body)
    let pattern = #"\AYour Visa ([0-9]{4}) has been charged (?:MYR|RM) ((?:[0-9]{1,3}(?:,[0-9]{3})+|[0-9]+)\.[0-9]{2}) for booking ([A-Za-z0-9]{1,40}(?:-\s*[A-Za-z0-9]{1,40}){1,3})\.\z"#
    guard let regex = try? NSRegularExpression(pattern: pattern),
          let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
          let suffixRange = Range(match.range(at: 1), in: text),
          let amountRange = Range(match.range(at: 2), in: text),
          let referenceRange = Range(match.range(at: 3), in: text),
          let cents = try? notificationCents(text[amountRange]), cents > 0, cents <= 10_000_000_000 else { return nil }
    let reference = text[referenceRange].filter { !$0.isWhitespace }
    return TNGParsed(kind: "payment", cents: cents, party: "Grab", sourceBank: "Grab Card", accountSuffix: String(text[suffixRange]), reference: reference)
}

// Observed merchant-issued refund: no card suffix or booking ID, so never post
// account credit automatically or assume it is the only similarly priced order.
func parseGrabRefundNotice(_ body: String, title: String, sourceApp: String?) -> TNGParsed? {
    let source = notificationTitleKey(sourceApp ?? "")
    let heading = notificationTitleKey(title)
    guard ["", "grab", "grab card"].contains(source),
          ["", "grab", "successful refund", "successful refund!"].contains(heading),
          !source.isEmpty || heading.hasPrefix("successful refund") else { return nil }
    let text = notificationText(body).replacingOccurrences(of: "’", with: "'")
    let pattern = #"\AWe've reviewed your GrabFood report and issued you a refund of (?:MYR|RM) ((?:[0-9]{1,3}(?:,[0-9]{3})+|[0-9]+)\.[0-9]{2})\. Tap for more\.?\z"#
    guard let regex = try? NSRegularExpression(pattern: pattern),
          let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
          let range = Range(match.range(at: 1), in: text), let cents = try? notificationCents(text[range]), cents > 0, cents <= 10_000_000_000 else { return nil }
    return TNGParsed(kind: "unknown", cents: cents, party: "Grab", sourceBank: "Grab Card")
}

/// Money that only changed places, or came in: never a purchase.
private let movedNotSpent = #"\b(?:transfer|received|credited|sent|savings|deposit|withdrawal)\b|转账|转入|收款|存款|提款|pindahan|pemindahan"#

// MARK: - What every bank's words have in common

/// Reads a payment in the words of any bank. First what isn't about the shop is taken off the end: how it was paid, when,
/// and the bank's closing lines. What is left has to be one whole sentence that says money was spent, or nothing is
/// recorded; then the shop and the amount are still filled in where they can be seen, for the person to confirm.
enum PaymentWords {
    /// Kept as plain text with names in braces, so a pattern can be read, and tried outside the app.
    static let pieces: [(String, String)] = [
        ("KIND", #"(?:(?:credit|debit|prepaid|visa|mastercard|contactless|online|duitnow qr|qr ?pay|qr|fpx|e-?commerce|retail|local|overseas|card|bill|pos|auto-?debit|in-?store|pay ?wave)[- ]){0,3}(?:payment|purchase|transaction|spend(?:ing)?)"#),
        ("PAID", #"(?:(?:credit|debit|prepaid|visa|mastercard|contactless|online|duitnow qr|qr ?pay|qr|fpx|e-?commerce|retail|local|overseas|card|bill|pos|auto-?debit|in-?store|pay ?wave)[- ]){0,3}(?:payment|purchase|spend(?:ing)?|card transaction|qr transaction)"#),
        ("DONE", #"(?:(?: was| is| has been)? (?:successful(?:ly)?(?: made| completed| processed| paid| charged)?|completed|approved|made|processed|charged))"#),
        ("YOU", #"(?:You have |You've |You )?(?:just |successfully |recently )*"#),
        ("CARD", #"(?:card|visa|master ?card|mydebit|account|a/c)(?:-i)?"#),
        ("DIGITS", #"(?: ?(?:number|no\.?|ending|ended|ends)(?: in| with)?)? ?\(?[*xX•.]{0,16}[- ]?(?<s>[0-9]{4})\)?"#),
        ("A", #"(?:RM|MYR)\s*(?:(?:[0-9]{1,3}(?:,[0-9]{3})+|[0-9]+)(?:\.[0-9]{2})?)"#),
        ("P", #"(?<p>.{1,200}?)"#)
    ]
    static func filled(_ pattern: String) -> String {
        var text: String = pattern
        for (name, piece) in pieces { text = text.replacingOccurrences(of: "{" + name + "}", with: piece) }
        return text
    }

    /// Whole sentences that say money was spent.
    static let sentences: [String] = [
        #"\A{YOU}(?:paid|spent) {A} (?:to|at|for|on) {P}\z"#,
        #"\A{YOU}made (?:an? |the )?{KIND} (?:of |for |worth )?{A} (?:to|at|for|with) {P}\z"#,
        #"\A(?:Your |An? |The )?{KIND} (?:of |for |worth |amounting to )?{A} (?:to|at|for|with) {P}{DONE}\z"#,
        #"\A{A} (?:was |has been |is )?(?:successfully )?(?:(?:paid|spent) (?:at|to|for)|charged (?:at|by)) {P}\z"#,
        #"\A{A} {KIND} (?:to|at|for|with) {P}{DONE}\z"#,
        #"\A{KIND} (?:to|at) {P} (?:of|for) {A}{DONE}\z"#,
        #"\AYour (?:[\w&'-]+ ){0,5}?{CARD}(?:{DIGITS})? (?:was |has been |is )?(?:just |successfully )*(?:charged|used|debited)(?: for| with)?(?: an?)?(?: {KIND} of)? {A} (?:for an? {KIND} at|at|by) {P}\z"#,
        #"\A{A} (?:was |has been |is )?(?:just |successfully )*(?:charged|debited|spent) (?:to|on|from|using|with) your (?:[\w&'-]+ ){0,5}?{CARD}(?:{DIGITS})? at {P}\z"#,
        #"\A(?:Anda |Awak )?(?:telah |baru |berjaya |sahaja )*(?:membayar|bayar|berbelanja|membelanjakan|belanja)(?: sebanyak)? {A} (?:kepada|di|untuk|pada) {P}\z"#,
        #"\A(?:Pembayaran|Bayaran|Pembelian|Transaksi|Perbelanjaan)(?: kad| debit| kredit| qr| dalam talian)*(?: anda)?(?: sebanyak| berjumlah| bernilai)? {A} (?:kepada|di|untuk) {P} (?:telah )?(?:berjaya|selesai|diluluskan|dibuat)\z"#,
        #"\A{A} (?:telah |berjaya )*(?:dibayar|dibelanjakan|dicaj) (?:kepada|di|untuk|oleh) {P}\z"#,
        #"\A(?:您|你)?(?:已成功|已|刚刚|刚)?在\s*{P}\s*(?:成功)?(?:消费|支付|付款|刷卡)(?:了|成功)?\s*[:：]?\s*{A}(?:成功)?\z"#,
        #"\A(?:您|你)?(?:已成功|已|刚刚|刚)?(?:支付|付款|消费)了?\s*{A}\s*(?:给|至|到|于|在)\s*{P}\z"#,
        #"\A{A}\s*已?(?:成功)?(?:支付|付款|付)(?:给|至|到)\s*{P}\z"#
    ]
    /// Short ones that count once the title has said that a payment went through.
    static let afterTitle: [String] = [
        #"\A(?:Your )?(?:{KIND} )?(?:of |for |[:-] ?)?{A} (?:{KIND} )?(?:to|at|for|with|kepada|di) {P}{DONE}?\z"#,
        #"\A(?:(?:{KIND}|paid) )?(?:to|at) {P}(?: for| of| [:-]|:|,) ?{A}{DONE}?\z"#
    ]
    /// Short ones that count because the bank names the card that was used. Only "at": money sent to someone isn't a purchase.
    static let withCard: [String] = [
        #"\A(?:Your )?(?:{KIND} )?(?:of |for |[:-] ?)?{A} (?:{KIND} )?(?:at|di) {P}{DONE}?\z"#,
        #"\A(?:{KIND} )?at {P}(?: for| of| [:-]|:|,) ?{A}{DONE}?\z"#
    ]
    static let paidTitle = #"\A(?:your |successful |completed )?(?:{PAID}{DONE}|pa(?:id|yment) success(?:fully)?|money paid|(?:pembayaran|bayaran|pembelian)(?: kad| qr)?(?: anda)?(?: telah)? (?:berjaya|selesai)|(?:付款|支付|消费|刷卡)成功)"#
    static let notPaid = #"\b(?:pending|failed|declined|unsuccessful|cancell?ed|reversed|rejected|will|not|scheduled|upcoming|due|request(?:ed)?|gagal|ditolak|akan)\b|失败|取消|待|未"#

    /// "Card payment completed 👍" and the like.
    static func saysPaid(_ title: String) -> Bool {
        let words: String = notificationText(title).replacingOccurrences(of: #"\A[^\p{L}\p{N}]+"#, with: "", options: .regularExpression)
        return notificationMatches(words, filled(paidTitle)) && !notificationMatches(words, notPaid)
    }

    // MARK: Taking off the end

    struct Trimmed {
        var text: String
        var date: Date? = nil
        var suffix: String? = nil
        /// A day was printed that doesn't exist.
        var broken = false
    }
    static let closing = #"(?<=[.!?。！？])\s*(?:view (?:your |the )?(?:e-?)?(?:receipt|details?|transaction)|(?:tap|click)(?: here)?(?: now)? (?:to (?:view|see|check|know|find|open)|for (?:more|details?))|not you\b|wasn't you|if (?:this|it) (?:was|is)(?:n't| not) |if you (?:did not|didn't|don't|do not) |didn't make this|(?:for|any) (?:any )?(?:quer(?:y|ies)|enquir(?:y|ies)|assistance|help|more info)|(?:please |kindly |sila )?(?:call|contact|hubungi) |thank you|thanks|terima kasih|jika (?:bukan|anda tidak)|have a (?:nice|great|good) day|如非|若非|如有疑问|谢谢).{0,240}\z"#
    static let reference = #"[\s,;(]+(?:ref(?:erence)?(?:\s+(?:no|number|id))?\.?|transaction\s+(?:id|no)\.?)\s*[:#]\s*[A-Z0-9-]{3,100}\)?\z"#
    static let means: [String] = [
        #"\s(?:using|with|from|by|on|via|through|to|into|in)\s+your\s[^.!?@]{0,60}?(?:{CARD}|wallet|savings|pocket|ewallet|e-wallet)(?:{DIGITS})?\z"#,
        #"\s(?:using|with|from|by|on|via|through)\s+(?:(?!(?:using|with|from|by|on|via|through|at|to)\b)[\w&'-]+ ){0,4}{CARD}{DIGITS}\z"#,
        #"\s(?:menggunakan|dengan|daripada|dari|guna)\s+(?:kad|akaun|dompet|visa|mastercard)\b[^.!?@]{0,50}?(?:{DIGITS})?\z"#,
        #"\s(?:using|with|by|via|through)\s+(?:apple pay|google pay|samsung pay|duitnow qr|qr ?pay|qr|contactless|pay ?wave|fpx|(?:debit |credit )?card|online banking)\z"#
    ]
    static let day = #"(?:[0-9]{4}-[0-9]{1,2}-[0-9]{1,2}|[0-9]{1,2}[/.-][0-9]{1,2}[/.-](?:[0-9]{4}|[0-9]{2})|[0-9]{1,2}(?:st|nd|rd|th)?[ -]?(?:jan|feb|mac|mar|apr|mei|may|jun|jul|ogo|aug|sep|okt|oct|nov|dis|dec)[a-z]*\.?(?:[ ,-]+(?:[0-9]{4}|[0-9]{2}(?![0-9:])))?)"#
    static let clock = #"[0-9]{1,2}[:.][0-9]{2}(?::[0-9]{2})?\s?(?:[ap]\.?m\.?)?"#
    static let moment = #"(?:\s*@\s*|[\s,(]+(?:on |at |pada |dated |date: ?)?)(?<when>{DAY}(?:(?:,? (?:at |pada |@ ?)?|T|, ?){CLOCK})?|{CLOCK},? (?:on |pada )?{DAY}|(?<=at |pada |@ ?){CLOCK})(?:\s*(?:\(?(?:GMT|UTC)\s?\+0?8(?::?00)?\)?|MYT|hrs?|H))?\)?\z"#

    static func trimmed(_ words: String) -> Trimmed {
        var result = Trimmed(text: words)
        func cut(_ pattern: String) -> NSTextCheckingResult? {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
                  let match = regex.firstMatch(in: result.text, range: NSRange(result.text.startIndex..., in: result.text)), match.range.location > 0 else { return nil }
            return match
        }
        func named(_ name: String, _ match: NSTextCheckingResult, in text: String) -> String? {
            let range: NSRange = match.range(withName: name)
            return range.location == NSNotFound ? nil : Range(range, in: text).map { String(text[$0]) }
        }
        let moments: String = moment.replacingOccurrences(of: "{DAY}", with: day).replacingOccurrences(of: "{CLOCK}", with: clock)
        for _ in 0..<10 {
            let before: String = result.text
            if let match = cut(closing), let range = Range(match.range, in: result.text) { result.text.removeSubrange(range) }
            while let last = result.text.unicodeScalars.last, !CharacterSet.alphanumerics.contains(last), !")*'\"&+".unicodeScalars.contains(last) { result.text.unicodeScalars.removeLast() }
            if let match = cut(reference), let range = Range(match.range, in: result.text) { result.text.removeSubrange(range) }
            if let match = cut(moments), let range = Range(match.range, in: result.text) {
                let text: String = result.text
                switch stamp(named("when", match, in: text) ?? "") {
                case .impossible: result.broken = true
                case .moment(let date): result.date = result.date ?? date
                case .vague: break
                }
                result.text.removeSubrange(range)
            }
            for pattern in means {
                guard let match = cut(filled(pattern)), let range = Range(match.range, in: result.text) else { continue }
                if pattern.contains("{DIGITS}") { result.suffix = result.suffix ?? named("s", match, in: result.text) }
                result.text.removeSubrange(range)
                break
            }
            if result.text == before { break }
        }
        return result
    }

    enum Stamp: Equatable { case moment(Date), vague, impossible }
    /// A day with its time, in Malaysia. A day alone, or a time alone, says less than the moment the notice came.
    static func stamp(_ words: String) -> Stamp {
        let text: String = words.lowercased()
        func groups(_ pattern: String) -> [String]? {
            guard let regex = try? NSRegularExpression(pattern: pattern), let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
            return (1..<match.numberOfRanges).map { Range(match.range(at: $0), in: text).map { String(text[$0]) } ?? "" }
        }
        let months: [String: Int] = ["jan": 1, "feb": 2, "mar": 3, "mac": 3, "apr": 4, "may": 5, "mei": 5, "jun": 6, "jul": 7, "aug": 8, "ogo": 8, "sep": 9, "oct": 10, "okt": 10, "nov": 11, "dec": 12, "dis": 12]
        var year = 0, month = 0, day = 0
        var rest: String = text
        if let found = groups(#"([0-9]{4})-([0-9]{1,2})-([0-9]{1,2})"#) {
            year = Int(found[0]) ?? 0; month = Int(found[1]) ?? 0; day = Int(found[2]) ?? 0
            rest = text.replacingOccurrences(of: found.joined(separator: "-"), with: " ")
        } else if let found = groups(#"([0-9]{1,2})[/.-]([0-9]{1,2})[/.-]([0-9]{4}|[0-9]{2})"#) {
            day = Int(found[0]) ?? 0; month = Int(found[1]) ?? 0; year = Int(found[2]) ?? 0
            rest = text.replacingOccurrences(of: #"[0-9]{1,2}[/.-][0-9]{1,2}[/.-](?:[0-9]{4}|[0-9]{2})"#, with: " ", options: .regularExpression)
        } else if let found = groups(#"([0-9]{1,2})(?:st|nd|rd|th)?[ -]?([a-z]{3})[a-z]*\.?(?:[ ,-]+([0-9]{4}|[0-9]{2}(?![0-9:])))?"#), let named = months[found[1]] {
            day = Int(found[0]) ?? 0; month = named; year = Int(found[2]) ?? 0
            rest = text.replacingOccurrences(of: #"[0-9]{1,2}(?:st|nd|rd|th)?[ -]?[a-z]{3}[a-z]*\.?(?:[ ,-]+(?:[0-9]{4}|[0-9]{2}(?![0-9:])))?"#, with: " ", options: .regularExpression)
            if year == 0 { return (1...31).contains(day) ? .vague : .impossible }
        } else { return .vague }
        if year < 100 { year += 2000 }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Kuala_Lumpur") ?? .current
        var parts = DateComponents(year: year, month: month, day: day)
        guard (1...12).contains(month), (1...31).contains(day), let midnight = calendar.date(from: parts), calendar.component(.day, from: midnight) == day else { return .impossible }
        guard let time = groups2(rest) else { return .vague }
        var hour: Int = time.hour
        if let evening = time.evening {
            guard (1...12).contains(hour) else { return .impossible }
            hour = hour % 12 + (evening ? 12 : 0)
        }
        guard (0...23).contains(hour), (0...59).contains(time.minute), (0...59).contains(time.second) else { return .impossible }
        parts.hour = hour; parts.minute = time.minute; parts.second = time.second
        return calendar.date(from: parts).map { .moment($0) } ?? .impossible
    }
    private static func groups2(_ text: String) -> (hour: Int, minute: Int, second: Int, evening: Bool?)? {
        guard let regex = try? NSRegularExpression(pattern: #"([0-9]{1,2})[:.]([0-9]{2})(?::([0-9]{2}))?\s?(?:([ap])\.?m)?"#),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        func part(_ index: Int) -> String? { Range(match.range(at: index), in: text).map { String(text[$0]) } }
        return (Int(part(1) ?? "") ?? 99, Int(part(2) ?? "") ?? 99, Int(part(3) ?? "0") ?? 0, part(4).map { $0 == "p" })
    }

    // MARK: A payment

    /// The shop in a sentence that says money was spent; nil when it isn't one.
    static func payment(_ trimmed: Trimmed, title: String) -> Trimmed? {
        var text: String = trimmed.text
        var paid: Bool = saysPaid(title)
        // Some automations join the title and the words.
        let joined: String = filled(#"\A"# + String(paidTitle.dropFirst(2)) + #"[^\p{L}\p{N}]{1,8}(?=(?:RM|MYR|You|Your|Anda)\b|(?:RM|MYR)[0-9])"#)
        if !paid, let range = text.range(of: joined, options: [.regularExpression, .caseInsensitive]) { text.removeSubrange(range); paid = true }
        let rules: [String] = sentences + (paid ? afterTitle : []) + (trimmed.suffix != nil ? withCard : [])
        for rule in rules {
            guard let regex = try? NSRegularExpression(pattern: filled(rule), options: .caseInsensitive),
                  let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
                  let range = Range(match.range(withName: "p"), in: text) else { continue }
            // "at SHOP on 2 Jan 2027 was approved": the day stands inside the sentence.
            let inner: Trimmed = self.trimmed(String(text[range]))
            var found = trimmed
            found.text = inner.text.trimmingCharacters(in: .whitespacesAndNewlines)
            found.date = trimmed.date ?? inner.date
            found.suffix = trimmed.suffix ?? inner.suffix
            if rule.contains("{DIGITS}"), found.suffix == nil {
                let digits: NSRange = match.range(withName: "s")
                if digits.location != NSNotFound, let place = Range(digits, in: text) { found.suffix = String(text[place]) }
            }
            if inner.broken || !isShop(found.text) { return nil }
            return found
        }
        return nil
    }
    /// A name someone could have been paid under, and not a piece of the sentence or an account number.
    static func isShop(_ name: String) -> Bool {
        !name.isEmpty && name.count <= 200 && name.rangeOfCharacter(from: .letters) != nil && !notificationMatches(name, notPaid)
            && !notificationMatches(name, #"\A(?:you|your|yours|the|this|an?|anda|akaun|it)\b|\b(?:is|was|were|balance|available|credited|received|transfer(?:red)?|your|you|please|click|tap)\b|[*xX•]{2,}-?[0-9]{3,}|[!?\n]|(?:RM|MYR)\s*[0-9]"#)
    }

    // MARK: Cards and other currencies

    /// The bank's closing lines taken off: "if you did not make this transaction" says nothing about whether it went through.
    static func withoutClosing(_ words: String) -> String {
        words.replacingOccurrences(of: closing, with: "", options: [.regularExpression, .caseInsensitive])
    }
    static func namesCard(_ words: String) -> Bool {
        notificationMatches(words, #"\b(?:card|visa|master ?card|mydebit|kad)\b|卡"#)
    }
    /// The last digits of the person's own card or account, wherever they stand in the sentence. Someone else's are never taken.
    static func ownDigits(_ words: String) -> String? {
        let text: String = notificationText(words).replacingOccurrences(of: "’", with: "'")
        for rule in [#"\byour (?:[\w&'-]+ ){0,5}?{CARD}{DIGITS}(?![0-9])"#, #"\b(?:kad|akaun) (?:[\w&'-]+ ){0,4}?(?:anda )?(?:berakhir |bernombor |no\.? )?(?:dengan )?[*xX•.]{0,16}(?<s>[0-9]{4})(?![0-9])"#,
                     #"(?:尾号|末四位)(?:为|是)?\s*[*xX•.]{0,16}(?<s>[0-9]{4})(?![0-9])"#] {
            guard let regex = try? NSRegularExpression(pattern: filled(rule), options: .caseInsensitive),
                  let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
                  let range = Range(match.range(withName: "s"), in: text) else { continue }
            return String(text[range])
        }
        return nil
    }

    struct Foreign: Equatable { var code: String; var minor: Int }
    /// How other currencies are written. A bare "$" could be any of several, so it is none.
    static let symbols: [(mark: String, code: String)] = [("US$", "USD"), ("AU$", "AUD"), ("HK$", "HKD"), ("NT$", "TWD"), ("S$", "SGD"), ("A$", "AUD"), ("£", "GBP"), ("€", "EUR"), ("฿", "THB"), ("RMB", "CNY"), ("Rp", "IDR")]
    static let marks: String = {
        var all: [String] = Currency.codes.filter { $0 != "MYR" }
        for symbol in symbols { all.append(symbol.mark) }
        return all.map { NSRegularExpression.escapedPattern(for: $0) }.joined(separator: "|")
    }()
    static let figure = #"(?:[0-9]{1,3}(?:,[0-9]{3})+|[0-9]+)(?:\.[0-9]{1,2})?(?![0-9]|[.,][0-9])"#
    /// An amount in any currency, for finding where the shop's name begins and ends.
    static let anyAmount: String = #"(?:(?<![A-Za-z0-9$])(?:RM|MYR|{MARKS})\s*{FIGURE}|(?<![0-9.,]){FIGURE}\s*(?:MYR|{MARKS})(?![A-Za-z]))"#
        .replacingOccurrences(of: "{MARKS}", with: marks).replacingOccurrences(of: "{FIGURE}", with: figure)
    /// The one amount in another currency; nil when a ringgit amount stands beside it, or there are several.
    static func foreign(_ words: String) -> Foreign? {
        guard notificationAmounts(words).isEmpty else { return nil }
        var found: [Foreign] = []
        let before = #"(?<![A-Za-z0-9$])({MARKS})\s*({FIGURE})"#
        let after = #"(?<![0-9.,])({FIGURE})\s*({MARKS})(?![A-Za-z])"#
        let forms: [(pattern: String, mark: Int, number: Int)] = [(before, 1, 2), (after, 2, 1)]
        for (pattern, mark, number) in forms {
            let whole: String = pattern.replacingOccurrences(of: "{MARKS}", with: marks).replacingOccurrences(of: "{FIGURE}", with: figure)
            guard let regex = try? NSRegularExpression(pattern: whole, options: .caseInsensitive) else { continue }
            for match in regex.matches(in: words, range: NSRange(words.startIndex..., in: words)) {
                guard let a = Range(match.range(at: mark), in: words), let b = Range(match.range(at: number), in: words) else { continue }
                let name: String = String(words[a]).uppercased()
                let code: String = symbols.first { $0.mark.uppercased() == name }?.code ?? name
                guard let minor = try? Currency.parse(String(words[b]).replacingOccurrences(of: ",", with: ""), code: code), minor > 0 else { return nil }
                let amount = Foreign(code: code, minor: minor)
                if !found.contains(amount) { found.append(amount) }
            }
        }
        return found.count == 1 ? found[0] : nil
    }

    // MARK: What can be seen without being sure

    struct Hint: Equatable {
        var party: String
        var cents: Int?
        var suffix: String?
        var date: Date?
        var foreign: Foreign? = nil
    }
    static let balance = #"[.;,]?\s*(?:(?:your|the|available|avail\.?|aval|current|new|remaining|account|a/c)\s+)*(?:balance|bal\b\.?|baki(?: (?:semasa|tersedia|terkini))?|余额)[^0-9]{0,24}[0-9][0-9,]*(?:\.[0-9]{2})?"#
    static let shops: [String] = [
        #"(?:\bmerchant|\bpaid to|\bpeniaga|商户|商家)(?: name)?\s*[:：]\s*{P}(?={STOP})"#,
        #"(?:\bat|\bdi)\s+{P}(?={STOP})"#,
        #"{A}\s+(?:to|for|kepada|untuk)\s+{P}(?={STOP})"#
    ]
    static let stop = #"\s+(?:on|at|using|with|from|via|for|was|is|has|pada|menggunakan|dengan|telah|ending|card|amount|date|ref(?:erence)?)\b|\s*[.,;!?|¦](?:\s|\z)|\s+[0-9]{1,2}[/:-][0-9]|\s+(?:RM|MYR|USD|SGD|CNY|RMB|THB|IDR|JPY|KRW|EUR|GBP|AUD|HKD|TWD|US\$|S\$|A\$|HK\$|NT\$|£|€|฿)\s*[0-9]|\z"#
    /// The shop and the amount of a purchase in words that don't say for certain that it went through.
    static func hint(title: String, body: String) -> Hint? {
        let lines: String = body.components(separatedBy: .newlines).map(notificationText).filter { !$0.isEmpty }.joined(separator: " ¦ ")
        let plain: String = withoutClosing(lines.replacingOccurrences(of: balance, with: "", options: [.regularExpression, .caseInsensitive]))
        let all: String = notificationText(title) + " " + plain
        guard !isNonTransactionNotification(body, title: title), cashMachineMove(all) == nil, !notificationMatches(all, notPaid),
              !notificationMatches(all, #"\b(?:transfer(?:red)?|received|credited|refund(?:ed)?|reversal|cash\s?back|reload|top[- ]?up|withdrawal|deposit|loan|repayment|sent|salary|pindahan|pemindahan|diterima|dikreditkan|pulangan|pinjaman)\b|credit card (?:bill|payment)|转账|转入|收款|到账|退款|返现|充值|还款"#),
              notificationMatches(all, #"\b(?:spent|spend|purchase|paid|payment|charged|card|transaction|merchant|pembelian|pembayaran|bayaran|dibayar|belanja|kad)\b|消费|付款|支付|刷卡|商户"#) else { return nil }
        let found: Trimmed = trimmed(plain)
        guard !found.broken else { return nil }
        for rule in shops {
            let pattern: String = filled(rule.replacingOccurrences(of: "{STOP}", with: stop).replacingOccurrences(of: "{A}", with: anyAmount))
            guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { continue }
            for match in regex.matches(in: found.text, range: NSRange(found.text.startIndex..., in: found.text)) {
                guard let range = Range(match.range(withName: "p"), in: found.text) else { continue }
                let name: String = trimmed(String(found.text[range])).text.trimmingCharacters(in: .whitespacesAndNewlines)
                if name.count >= 2, isShop(name) { return Hint(party: name, cents: singleNotificationAmount(plain), suffix: found.suffix ?? ownDigits(plain), date: found.date, foreign: foreign(plain)) }
            }
        }
        return nil
    }
}

/// These are generic grammars, not claimed samples from individual banks.
/// Only complete, single-MYR, completed payments are eligible for auto posting.
func parseGenericBankNotification(_ body: String, title: String, provider: String) -> TNGParsed? {
    guard !isNonTransactionNotification(body, title: title), let cents = singleNotificationAmount(body) else { return nil }
    let combined = title + " " + body
    if let headingBank = financialProvider(title), provider != "银行 / TNG", headingBank != provider { return nil }
    // Other currency, credit-card repayment, cashback, refunds, reloads and
    // ambiguous account debits must not become ordinary purchases.
    guard !notificationMatches(combined, #"\b(?:USD|SGD|EUR|GBP|CNY|RMB|JPY|AUD|THB|IDR|INR|HKD|refund|reversal|reversed|cash\s?back|reload|top[- ]?up|credit card (?:bill|payment)|loan (?:payment|repayment)|repayment)\b|退款|返现|充值|信用卡还款|pinjaman|pulangan tunai"#) else { return nil }
    var text = notificationText(body)
    if let colon = text.firstIndex(of: ":"), text.distance(from: text.startIndex, to: colon) <= 80 {
        let prefix = String(text[..<colon])
        if let prefixBank = financialProvider(prefix), provider != "银行 / TNG", prefixBank != provider { return nil }
        let paymentHeading = notificationMatches(prefix, #"\A(?:(?:FPX|DuitNow QR|QR|Card|Debit Card|Online) )?Payment\z"#)
        if financialProvider(prefix) != nil || notificationTitleKey(prefix) == notificationTitleKey(provider) || paymentHeading {
            text = String(text[text.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
        }
    }
    let reference = notificationReference(text)
    if reference != nil {
        text = text.replacingOccurrences(of: #"\s+(?:ref(?:erence)?|transaction\s+id)\s*[:#]\s*[A-Z0-9-]{3,100}\.?\z"#, with: "", options: [.regularExpression, .caseInsensitive])
    }
    // How it was paid, when, and the bank's closing lines stand after the name and are no part of it.
    var trimmed: PaymentWords.Trimmed = PaymentWords.trimmed(text.replacingOccurrences(of: "’", with: "'"))
    guard !trimmed.broken else { return nil }
    text = trimmed.text
    if let channel = notificationChannel(text) {
        let channelBank = exactFinancialProvider(channel.name)
        guard channelBank != nil || notificationTitleKey(channel.name) == notificationTitleKey(provider) else { return nil }
        guard provider == "银行 / TNG" || channelBank == provider || notificationTitleKey(channel.name) == notificationTitleKey(provider) else { return nil }
        text.removeSubrange(channel.range)
        let before: PaymentWords.Trimmed = PaymentWords.trimmed(text)
        guard !before.broken else { return nil }
        text = before.text
        trimmed.text = text
        trimmed.date = trimmed.date ?? before.date
        trimmed.suffix = trimmed.suffix ?? before.suffix
    }
    // Parse only unambiguous numeric date+time suffixes, in Malaysia time.
    var date: Date? = trimmed.date
    // Observed online-banking payment wording. The date is inside the sentence,
    // not part of the recipient. No bank name is implied by this shared wording.
    let datedPayment = #"\AYour payment of (?:RM|MYR)\s*(?:[0-9]{1,3}(?:,[0-9]{3})+|[0-9]+)\.[0-9]{2} to .{1,200}? on ([0-9]{1,2}/[0-9]{1,2}/[0-9]{4}) was successful\.?\z"#
    if let regex = try? NSRegularExpression(pattern: datedPayment, options: .caseInsensitive),
       let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
       let range = Range(match.range(at: 1), in: text) {
        let raw = String(text[range])
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone(identifier: "Asia/Kuala_Lumpur")
        formatter.isLenient = false
        for format in ["d/M/yyyy", "dd/MM/yyyy", "d/MM/yyyy", "dd/M/yyyy"] {
            formatter.dateFormat = format
            if let parsed = formatter.date(from: raw), formatter.string(from: parsed) == raw {
                date = parsed; break
            }
        }
        guard date != nil else { return nil }
        // Date-only input uses the start of that Malaysian calendar day.
        text.removeSubrange(text.index(range.lowerBound, offsetBy: -4)..<range.upperBound)
    }
    let datePattern = #"\s+(?:on|at|date\s*:|pada)\s+(\d{4}-\d{2}-\d{2}[ T]\d{2}:\d{2}(?::\d{2})?|\d{2}/\d{2}/\d{4} \d{2}:\d{2}(?::\d{2})?)\.?\z"#
    if let regex = try? NSRegularExpression(pattern: datePattern, options: .caseInsensitive),
       let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
       let dateRange = Range(match.range(at: 1), in: text), let suffix = Range(match.range, in: text) {
        let raw = String(text[dateRange])
        for format in ["yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd HH:mm", "yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd'T'HH:mm", "dd/MM/yyyy HH:mm:ss", "dd/MM/yyyy HH:mm"] {
            let formatter = DateFormatter(); formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.calendar = Calendar(identifier: .gregorian); formatter.timeZone = TimeZone(identifier: "Asia/Kuala_Lumpur")
            formatter.dateFormat = format; formatter.isLenient = false
            if let value = formatter.date(from: raw), formatter.string(from: value) == raw { date = value; break }
        }
        guard date != nil else { return nil }
        text.removeSubrange(suffix)
    }
    let amount = #"(?:RM|MYR)\s*((?:[0-9]{1,3}(?:,[0-9]{3})+|[0-9]+)(?:\.[0-9]{2})?)"#
    let party = #"(.{1,200}?)"#
    let rules: [(String, String)] = [
        ("payment", #"\A(?:You have |You've |You )?(?:successfully )?paid "# + amount + #" (?:to|at|for) "# + party + #"\.?\z"#),
        ("payment", #"\A(?:Your )?(?:card |debit card )?(?:payment|purchase)(?: of)? "# + amount + #" (?:at|to|for) "# + party + #" (?:was |is |has been )?(?:successful|completed|approved)\.?\z"#),
        ("payment", #"\A(?:Successful|Completed) (?:card )?(?:payment|purchase)(?: of)? "# + amount + #" (?:at|to|for) "# + party + #"\.?\z"#),
        ("payment", #"\A(?:You have |You've |You )?spent "# + amount + #" (?:at|on) "# + party + #"\.?\z"#),
        ("payment", #"\AYour (?:(?:credit|debit) )?card (?:ending (?:in )?|\*+)[0-9]{4} (?:was |has been )?charged "# + amount + #" at "# + party + #"\.?\z"#),
        ("payment", #"\A"# + amount + #" (?:was |has been )charged to your (?:(?:credit|debit) )?card (?:ending (?:in )?|\*+)[0-9]{4} at "# + party + #"\.?\z"#),
        ("payment", #"\A(?:Anda telah |Anda )?(?:berjaya )?(?:membayar|bayar) "# + amount + #" (?:kepada|di|untuk) "# + party + #"\.?\z"#),
        ("payment", #"\A(?:Pembayaran|Bayaran|Pembelian)(?: sebanyak)? "# + amount + #" (?:kepada|di|untuk) "# + party + #" (?:telah )?berjaya\.?\z"#),
        ("payment", #"\A(?:您|你)?(?:已成功支付|已支付|已付款)\s*"# + amount + #"\s*(?:给|至|到)\s*"# + party + #"[。.]?\z"#),
        ("transfer", #"\A(?:You have |You've |You )?(?:successfully )?(?:sent|transferred) "# + amount + #" to "# + party + #"\.?\z"#),
        ("transfer", #"\A(?:Your )?(?:DuitNow )?transfer(?: of)? "# + amount + #" to "# + party + #" (?:was |is |has been )?(?:successful|completed)\.?\z"#),
        ("incoming", #"\A(?:You have |You've |You )?(?:successfully )?received "# + amount + #" from "# + party + #"\.?\z"#),
        ("incoming", #"\A"# + amount + #" (?:has been |was )?(?:received|credited) from "# + party + #"\.?\z"#),
        ("incoming", #"\A(?:You have |You've |You )?(?:just |successfully )*received (?:an? )?(?:(?:duitnow|ibg|instant|funds?|money) )*(?:transfer )?(?:of )?"# + amount + #" from "# + party + #"\.?\z"#)
    ]
    for (kind, pattern) in rules {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let nameRange = Range(match.range(at: 2), in: text) else { continue }
        let words = String(text[nameRange]).trimmingCharacters(in: .whitespacesAndNewlines)
        // "at SHOP on 2 Jan 2027 using card ending 1234 was successful": the day and the card stand inside the sentence.
        let inner: PaymentWords.Trimmed = PaymentWords.trimmed(words)
        guard !inner.broken else { return nil }
        let merchant: String = inner.text.count + 3 < words.count ? inner.text.trimmingCharacters(in: .whitespacesAndNewlines) : words
        guard !merchant.isEmpty, merchant.rangeOfCharacter(from: .letters) != nil,
              !notificationMatches(merchant, #"\b(?:on|at|date|ref|balance|available|pending|failed|declined)\s*[:\d]|\b(?:please|click|tap|if you|when you|payment|transaction|credited|received|transfer|account)\b|[!?\n]|\d{1,4}[-/]\d{1,2}[-/]\d{1,4}"#) else { return nil }
        if kind != "incoming", notificationMatches(title, #"\b(?:received|incoming|credited)\b|收款|转入"#) { return nil }
        if kind == "incoming", notificationMatches(title, #"\b(?:sent|outgoing|payment|transfer successful)\b|付款|转出"#) { return nil }
        if kind == "payment", notificationMatches(title + " " + text, movedNotSpent) { return nil }
        return TNGParsed(kind: kind, cents: cents, party: merchant, sourceBank: provider, transactionDate: date ?? inner.date, accountSuffix: trimmed.suffix ?? inner.suffix, reference: reference)
    }
    // The same in the many other words banks use, as long as they say that it went through.
    trimmed.text = text
    if !notificationMatches(title + " " + text, movedNotSpent), !notificationMatches(title, #"\b(?:received|incoming|credited)\b|收款|转入"#),
       let paid = PaymentWords.payment(trimmed, title: title) {
        return TNGParsed(kind: "payment", cents: cents, party: paid.text, sourceBank: provider, transactionDate: paid.date ?? date, accountSuffix: paid.suffix, reference: reference)
    }
    // Structured receipts must explicitly state success and a payment/purchase.
    // Never infer spending from a bare "Transaction successful" or account debit.
    let lines = (title + "\n" + body).components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    guard lines.contains(where: { notificationMatches($0, #"\A(?:(?:card )?(?:payment|purchase) (?:successful|completed)|pembayaran berjaya|付款成功|支付成功)\.?\z"#) }),
          !notificationMatches(combined, #"\b(?:transfer|received|credited|sent|deposit|withdrawal)\b|转账|收款|充值"#) else { return nil }
    var merchants: [String] = []; var amounts: [Int] = []
    for line in lines {
        if notificationMatches(line, #"\A(?:merchant|paid to|商户|商家|peniaga)\s*[:：]"#), let colon = line.firstIndex(where: { $0 == ":" || $0 == "：" }) {
            merchants.append(String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces))
        }
        if notificationMatches(line, #"\A(?:amount|paid amount|金额|付款金额|amaun|jumlah)\s*[:：]\s*(?:RM|MYR)\s*[0-9,.]+\z"#), let value = singleNotificationAmount(line) { amounts.append(value) }
        // Any unhandled substantive field stays pending instead of guessing.
        let allowed = line == title || notificationMatches(line, #"\A(?:(?:card )?(?:payment|purchase) (?:successful|completed)|pembayaran berjaya|付款成功|支付成功)\.?\z|\A(?:merchant|paid to|商户|商家|peniaga|amount|paid amount|金额|付款金额|amaun|jumlah|ref(?:erence)?|transaction id)\s*[:：]"#)
        if !allowed { return nil }
    }
    guard merchants.count == 1, amounts == [cents], let merchant = merchants.first,
          !merchant.isEmpty, merchant.count <= 200 else { return nil }
    return TNGParsed(kind: "payment", cents: cents, party: merchant, sourceBank: provider, reference: reference)
}
