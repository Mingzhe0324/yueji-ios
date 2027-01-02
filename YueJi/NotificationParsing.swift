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
        // To a person's or my own account: what it was for is asked. Without an account number it is a shop.
        Rule(bank: "RHB", title: "Payment Successful", kind: "transfer", pattern: #"\AYou've paid (.{1,200}?)/\*{2,6}[0-9]{4} MYR\s*((?:[0-9]{1,3}(?:,[0-9]{3})+|[0-9]+)(?:\.[0-9]{2})?) via DuitNow on ([0-9]{1,2}/[0-9]{1,2}/[0-9]{4} [0-9]{1,2}:[0-9]{2}:[0-9]{2} [AP]M)\.\z"#, amount: 2, party: 1, date: 3, format: "d/M/yyyy h:mm:ss a"),
        Rule(bank: "RHB", title: "Payment Successful", kind: "payment", pattern: #"\AYou've paid ([^/]{1,200}?) MYR\s*((?:[0-9]{1,3}(?:,[0-9]{3})+|[0-9]+)(?:\.[0-9]{2})?) via DuitNow(?: QR)? on ([0-9]{1,2}/[0-9]{1,2}/[0-9]{4} [0-9]{1,2}:[0-9]{2}:[0-9]{2} [AP]M)\.\z"#, amount: 2, party: 1, date: 3, format: "d/M/yyyy h:mm:ss a"),
        Rule(bank: "RHB", title: "Funds Received", kind: "incoming", pattern: #"\AYou've received MYR\s*((?:[0-9]{1,3}(?:,[0-9]{3})+|[0-9]+)(?:\.[0-9]{2})?) to your account ([0-9]{4}) on ([0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}:[0-9]{2})\.\z"#, amount: 1, account: 2, date: 3, format: "yyyy-MM-dd HH:mm:ss")
    ]
    for rule in rules {
        // Some automations pass the app's name as the heading.
        guard heading.isEmpty || heading == rule.title || exactFinancialProvider(heading) == rule.bank,
              let regex = try? NSRegularExpression(pattern: rule.pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { continue }
        func field(_ index: Int) -> String? {
            guard index > 0, let range = Range(match.range(at: index), in: text) else { return nil }
            return String(text[range]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard let amount = field(rule.amount), let cents = try? notificationCents(amount), cents > 0, cents <= 10_000_000_000 else { continue }
        var date: Date?
        if rule.date > 0 {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.calendar = Calendar(identifier: .gregorian)
            formatter.timeZone = TimeZone(identifier: "Asia/Kuala_Lumpur")
            formatter.dateFormat = rule.format
            formatter.isLenient = false
            formatter.twoDigitStartDate = Date(timeIntervalSince1970: 946684800)
            guard let raw = field(rule.date), let parsed = formatter.date(from: raw), plainDate(formatter.string(from: parsed)) == plainDate(raw) else { continue }
            date = parsed
        }
        return TNGParsed(kind: rule.kind, cents: cents, party: field(rule.party) ?? "", sourceBank: rule.bank, transactionDate: date, accountSuffix: field(rule.account), reference: field(rule.reference))
    }
    return nil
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

func singleNotificationAmount(_ body: String) -> Int? {
    let amounts: [Int?] = ringgitAmounts(body)
    return amounts.count == 1 ? amounts[0] : nil
}

/// Every ringgit amount in the words, such as the sum moved and the balance left.
func notificationAmounts(_ body: String) -> [Int] { ringgitAmounts(body).compactMap { $0 } }

private func ringgitAmounts(_ body: String) -> [Int?] {
    let pattern = #"(?i)(?<![A-Za-z0-9])(?:RM|MYR)\s*((?:[0-9]{1,3}(?:,[0-9]{3})+|[0-9]+)(?:\.[0-9]{2})?)(?![0-9.,])"#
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
    let pattern = #"(?i)\b(?:ref(?:erence)?|transaction\s+id)\s*[:#]\s*([A-Z0-9-]{3,100})"#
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
    return "银行 / TNG"
}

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
    let campaignAction = notificationMatches(text, #"\b(?:(?:tap|click) (?:here |now )?to (?:claim|redeem|shop|win|earn|save|collect)|claim (?:your|a)|redeem (?:your|a)|collect (?:your|a)|pay (?:just|only)\s*(?:RM|MYR)|(?:RM|MYR)\s*[\d,.]+\s*(?:off|deal)|(?:free|zero)[- ]?(?:delivery|shipping)|cashback (?:is )?(?:waiting|up for grabs)|cashback (?:will|can) be|(?:buy|get)\s+\d+\s+(?:get|free)|flash sale|payday sale|double[- ]date|bayar hanya|penghantaran percuma|tawaran istimewa)\b|点击(?:领取|抢购|兑换)|立即(?:领取|下单|抢购)|(?:仅需|只需|低至)\s*(?:RM|MYR)|免运费|免费配送|限时|返现资格|领取资格|专属优惠"#)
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
    let financial = notificationMatches(text, #"\b(?:charged|spent|paid|payment|transfer|received|deducted|credited|debited|refund|reversed|reload|top[- ]?up|purchase|transaction|cash\s?back|bayaran|pembayaran|pemindahan|pindahan|diterima|dibayar|dikreditkan|didebitkan|transaksi|pulangan)\b|付款|支付|消费|扣款|转账|转入|收款|入账|退款|充值|交易|返现"#)
    let amountMentioned = notificationMatches(text, #"(?:RM|MYR|USD|SGD|EUR|GBP|CNY|RMB|JPY|AUD|THB|IDR|INR|HKD)\s*[0-9]|[$€£¥]\s*[0-9]"#)
    let completed = notificationMatches(text, #"\b(?:(?:payment|purchase|transfer|transaction) (?:successful|completed)|(?:you have|you've) (?:paid|received|sent)|(?:was|has been) (?:charged|debited|credited))\b|付款成功|支付成功|交易成功|pembayaran berjaya|transaksi berjaya"#)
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
        if ["money paid", "payment", "fpx payment", "card payment", "payment successful"].contains(notificationTitleKey(heading)) {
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
                  !notificationMatches(parsed.party, #"\b(?:please|click|tap|if you|when you|cashback|credited|received|pending|failed|declined)\b|[!?\n]"#) else { return nil }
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
    if let channel = notificationChannel(text) {
        let channelBank = exactFinancialProvider(channel.name)
        guard channelBank != nil || notificationTitleKey(channel.name) == notificationTitleKey(provider) else { return nil }
        guard provider == "银行 / TNG" || channelBank == provider || notificationTitleKey(channel.name) == notificationTitleKey(provider) else { return nil }
        text.removeSubrange(channel.range)
    }
    // Parse only unambiguous numeric date+time suffixes, in Malaysia time.
    var date: Date?
    // Observed online-banking payment wording. The date is inside the sentence,
    // not part of the recipient. No bank name is implied by this shared wording.
    let datedPayment = #"\AYour payment of (?:RM|MYR)\s*(?:[0-9]{1,3}(?:,[0-9]{3})+|[0-9]+)\.[0-9]{2} to .{1,200}? on ([0-9]{1,2}/[0-9]{1,2}/[0-9]{4}) was successful\.\z"#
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
        ("incoming", #"\A"# + amount + #" (?:has been |was )?(?:received|credited) from "# + party + #"\.?\z"#)
    ]
    for (kind, pattern) in rules {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let nameRange = Range(match.range(at: 2), in: text) else { continue }
        let merchant = String(text[nameRange]).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !merchant.isEmpty, merchant.rangeOfCharacter(from: .letters) != nil,
              !notificationMatches(merchant, #"\b(?:on|at|date|ref|balance|available|pending|failed|declined)\s*[:\d]|\b(?:please|click|tap|if you|when you|payment|transaction|credited|received|transfer|account)\b|[!?\n]|\d{1,4}[-/]\d{1,2}[-/]\d{1,4}"#) else { return nil }
        if kind != "incoming", notificationMatches(title, #"\b(?:received|incoming|credited)\b|收款|转入"#) { return nil }
        if kind == "incoming", notificationMatches(title, #"\b(?:sent|outgoing|payment|transfer successful)\b|付款|转出"#) { return nil }
        if kind == "payment", notificationMatches(combined, #"\b(?:transfer|received|credited|sent|savings|deposit|withdrawal)\b|转账|转入|收款|存款|提款|pindahan|pemindahan"#) { return nil }
        return TNGParsed(kind: kind, cents: cents, party: merchant, sourceBank: provider, transactionDate: date, reference: reference)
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
