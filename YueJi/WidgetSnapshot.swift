import Foundation

extension Calendar {
    /// The calendar the app counts days, months and years with. An iPhone set to the Buddhist or Japanese calendar
    /// numbers this year 2569 or 8, which would move tax years, budgets and the widget's month; the app always uses
    /// Gregorian years, with the iPhone's own time zone and first day of the week.
    static var app: Calendar { app(from: .current) }
    static func app(from phone: Calendar) -> Calendar {
        guard phone.identifier != .gregorian else { return phone }
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = phone.locale
        calendar.timeZone = phone.timeZone
        calendar.firstWeekday = phone.firstWeekday
        return calendar
    }
    /// A moment as a notification trigger needs it. iOS reads a trigger's year in the iPhone's own calendar, so a
    /// Gregorian 2026 on a Buddhist-calendar iPhone would be centuries ago and the reminder would never come.
    func triggerComponents(for date: Date, phone: Calendar = .current) -> DateComponents {
        var reader: Calendar = self
        if phone.identifier != identifier {
            reader = phone
            reader.timeZone = timeZone
        }
        return reader.dateComponents([.year, .month, .day, .hour, .minute], from: date)
    }
}

/// What the Home Screen, Lock Screen and Control Center pieces show. The app writes it whenever the ledger changes and
/// the widget extension reads it from the shared App Group. It holds totals and the names of savings goals, never entries or
/// account details.
/// This file is compiled into both the app and the widget extension.
struct BudgetSnapshot: Codable, Equatable {
    /// "yyyy-MM" of the month the totals belong to.
    var month: String
    /// The start of the day `todaySpent` belongs to.
    var day: Date
    /// The month's budget in cents; 0 when none is set.
    var budget: Int
    /// Spending that counts toward the budget this month, today included.
    var spent: Int
    /// Spending that counts toward the budget on `day`.
    var todaySpent: Int
    /// The app's language when written ("zh", "en", "ms", …), so the widget matches it.
    var language: String
    /// Amounts are hidden on the Overview; the widget hides them too.
    var hidden: Bool
    var updatedAt: Date
    /// The days written down, for the moon's widget. Nil while the daily star is turned off, and in a file written by a
    /// version from before it.
    var stars: StarSnapshot? = nil
    /// The savings goals, the one changed last first. Nil in a file written by a version from before the jar's widget.
    var goals: [JarSnapshot]? = nil

    static func monthKey(_ date: Date, calendar: Calendar = .app) -> String {
        let parts = calendar.dateComponents([.year, .month], from: date)
        return String(format: "%04d-%02d", parts.year ?? 0, parts.month ?? 0)
    }
    /// Days left in the month of `now`, today included.
    static func daysLeft(at now: Date, calendar: Calendar = .app) -> Int {
        guard let days = calendar.range(of: .day, in: .month, for: now)?.count else { return 1 }
        return max(1, days - calendar.component(.day, from: now) + 1)
    }
    /// Whether the totals still describe the month of `now`.
    func isCurrent(at now: Date, calendar: Calendar = .app) -> Bool { Self.monthKey(now, calendar: calendar) == month }
    /// Spending today as of `now`: nothing yet once the day the snapshot was written has passed.
    func spentToday(at now: Date, calendar: Calendar = .app) -> Int {
        calendar.isDate(now, inSameDayAs: day) ? todaySpent : 0
    }
    /// What can still be spent today if the budget left this morning were spread evenly over the days left, today
    /// included. Negative once today's spending passes that share. Nil without a budget or in another month.
    func todayLeft(at now: Date, calendar: Calendar = .app) -> Int? {
        guard budget > 0, isCurrent(at: now, calendar: calendar) else { return nil }
        let today = spentToday(at: now, calendar: calendar)
        let morning = budget - (spent - today)
        return morning / Self.daysLeft(at: now, calendar: calendar) - today
    }
    func monthLeft(at now: Date, calendar: Calendar = .app) -> Int? {
        guard budget > 0, isCurrent(at: now, calendar: calendar) else { return nil }
        return budget - spent
    }
    /// The goals a jar's widget shows: the chosen one alone, or as many as there is room for. One that was chosen and has
    /// been deleted since counts as none.
    func jars(chosen: String?, room: Int) -> [JarSnapshot] {
        let all: [JarSnapshot] = goals ?? []
        if let chosen, let one = all.first(where: { $0.id == chosen }) { return [one] }
        return Array(all.prefix(max(1, room)))
    }
    /// The month's budget used, from 0; above 1 when over budget.
    var used: Double { budget > 0 ? Double(max(0, spent)) / Double(budget) : 0 }
}

/// One savings goal, for its jar on the Home Screen: its name and two amounts, nothing of what was put in when.
struct JarSnapshot: Codable, Equatable, Identifiable {
    let id: String
    let name: String
    let saved: Int
    let target: Int
    var share: Double { target > 0 ? min(1, max(0, Double(saved) / Double(target))) : 0 }
    /// As on its page: 100 only once the goal is reached.
    var percent: Int { target > 0 ? min(100, max(0, saved) * 100 / target) : 0 }
    var reached: Bool { target > 0 && saved >= target }
}

/// What the moon on the Home Screen feels and says at one moment. Each is true at that hour, also when the app has not
/// been opened since.
struct MoonMoment: Equatable {
    let date: Date
    let stars: StarSnapshot?
    let language: String
    init(snapshot: BudgetSnapshot?, date: Date) {
        self.date = date
        stars = snapshot?.stars
        language = snapshot?.language ?? Self.deviceLanguage
    }
    /// The app's own three languages; any other falls back to English.
    static func say(_ zh: String, _ en: String, _ ms: String, _ language: String) -> String {
        language == "zh" ? zh : language == "ms" ? ms : en
    }
    /// Before the app has written anything the phone's language decides.
    static var deviceLanguage: String {
        let code: String = Locale.preferredLanguages.first.map { String($0.prefix(2)) } ?? "en"
        return ["zh", "ms"].contains(code) ? code : "en"
    }
    private func say(_ zh: String, _ en: String, _ ms: String) -> String { Self.say(zh, en, ms, language) }

    var hour: Int { Calendar.app.component(.hour, from: date) }
    var today: Int { DayNumber.of(date) }
    /// Whether the day is written down.
    var written: Bool { stars?.has(today) ?? false }
    /// Days in a row; nil while they are not counted.
    var run: Int? { stars?.run(on: today) }
    var asleep: Bool { hour >= 23 || hour < 5 }
    /// Late enough in the day to ask about it.
    var asks: Bool { stars != nil && !written && hour >= 11 && !asleep }
    var mood: MoonMood {
        if asleep { return .sleepy }
        if written { return .proud }
        return stars != nil && hour >= 20 ? .curious : .happy
    }
    var week: [DayStar]? { stars?.week(of: today) }
    /// Which of the week's seven days it is.
    var place: Int { today - DayNumber.weekStart(today) }

    var title: String {
        guard let run else { return locale.map { date.formatted(Date.FormatStyle(locale: $0, calendar: Calendar(identifier: .gregorian)).weekday(.wide).day().month(.wide)) } ?? "" }
        guard run > 0 else { return say("今天就开始", "Start today", "Mula hari ini") }
        return say("连续 \(run) 天", run == 1 ? "1 day in a row" : "\(run) days in a row", "\(run) hari berturut-turut")
    }
    /// The one word there is room for beside the figure in the small size.
    var unit: String { say("天", run == 1 ? "day" : "days", "hari") }
    /// The words beside the figure.
    var inARow: String { say("天，一天不漏", run == 1 ? "day in a row" : "days in a row", "hari berturut-turut") }
    var words: String {
        if stars == nil { return greeting }
        if asleep { return written || hour < 5 ? say("晚安，明天见。", "Good night. See you tomorrow.", "Selamat malam. Jumpa esok.") : say("今天的星星还空着。", "Today's star is still open.", "Bintang hari ini masih kosong.") }
        if written { return say("今天的星星亮了。", "Today's star is lit.", "Bintang hari ini sudah menyala.") }
        if hour < 11 { return greeting }
        return say("今天花钱了吗？", "Did you spend anything today?", "Ada belanja hari ini?")
    }
    private var greeting: String {
        switch hour {
        case 5..<11: return say("早上好！", "Good morning!", "Selamat pagi!")
        case 11..<18: return say("下午好！", "Good afternoon!", "Selamat petang!")
        case 18..<23: return say("晚上好！", "Good evening!", "Selamat malam!")
        default: return say("晚安，明天见。", "Good night. See you tomorrow.", "Selamat malam. Jumpa esok.")
        }
    }
    var addIt: String { say("记一笔", "Add it", "Tambah") }
    var nothingToday: String { say("今天没花", "Nothing today", "Tiada hari ini") }
    private var locale: Locale? { Locale(identifier: language == "zh" ? "zh-Hans" : language == "ms" ? "ms" : "en_MY") }
    /// One letter for each day of the week, from the phone's first.
    var letters: [String] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = locale
        let symbols: [String] = calendar.veryShortStandaloneWeekdaySymbols
        guard symbols.count == 7 else { return Array(repeating: "", count: 7) }
        let first: Int = Calendar.app.firstWeekday - 1
        return (0..<7).map { symbols[(first + $0) % 7] }
    }
}

/// The App Group folder the app and the widget share. Sideloading renames App Groups: AltStore and SideStore append
/// the signing team's ID, so "group.com.yueji.personal.ledger" becomes "group.com.yueji.personal.ledger.ABCDE12345".
/// The real names are read from the provisioning profile embedded in each bundle, then from `ALTAppGroups` in the
/// Info.plists; the original name is the last resort. The snapshot is written to every group folder that opens, and
/// read from whichever has the newest copy, so the app and the widget meet even if they rank the names differently.
enum SharedStore {
    static let defaultGroup = "group.com.yueji.personal.ledger"
    static let fileName = "budget-widget.json"

    /// This bundle and, inside the widget extension, the app's own bundle two folders up
    /// (YueJi.app/PlugIns/YueJiWidgets.appex).
    static var bundles: [Bundle] {
        var result = [Bundle.main]
        if Bundle.main.bundleURL.pathExtension == "appex",
           let app = Bundle(url: Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent()) {
            result.append(app)
        }
        return result
    }
    /// A bundle's embedded provisioning profile: a signed file with the property list in plain text inside it.
    static func profile(in bundle: Bundle) -> [String: Any]? {
        guard let url = bundle.url(forResource: "embedded", withExtension: "mobileprovision"), let data = try? Data(contentsOf: url) else { return nil }
        return profile(data)
    }
    static func profile(_ data: Data) -> [String: Any]? {
        guard let start = data.range(of: Data("<?xml".utf8)),
              let end = data.range(of: Data("</plist>".utf8), options: [], in: start.lowerBound..<data.endIndex) else { return nil }
        let xml: Data = data.subdata(in: start.lowerBound..<end.upperBound)
        return (try? PropertyListSerialization.propertyList(from: xml, options: [], format: nil)) as? [String: Any]
    }
    /// The App Groups that profile grants.
    static func profileGroups(in bundle: Bundle) -> [String] {
        guard let entitlements = profile(in: bundle)?["Entitlements"] as? [String: Any],
              let groups = entitlements["com.apple.security.application-groups"] as? [String] else { return [] }
        return groups
    }
    /// Read once per launch: the bundles and their profiles don't change while the app runs.
    static let groups: [String] = {
        var names: [String] = []
        func add(_ name: String) { if !name.isEmpty && !names.contains(name) { names.append(name) } }
        for bundle in bundles {
            // YueJi's own group first, in case a profile grants others.
            let granted: [String] = profileGroups(in: bundle)
            for name in granted where name.contains("yueji") { add(name) }
            for name in granted { add(name) }
            for name in bundle.object(forInfoDictionaryKey: "ALTAppGroups") as? [String] ?? [] { add(name) }
        }
        add(defaultGroup)
        return names
    }()
    /// Every shared folder this installation can open, best first.
    static var folders: [URL] {
        var result: [URL] = []
        for group in groups {
            if let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group), !result.contains(url) { result.append(url) }
        }
        return result
    }
    /// Nil when the app was installed without a working App Group; the widget then offers only quick add.
    static var folder: URL? { folders.first }
    /// The group the widget and the app share, for the settings screen.
    static var connectedGroup: String? {
        for group in groups where FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) != nil { return group }
        return nil
    }
    static func read() -> BudgetSnapshot? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        var newest: BudgetSnapshot?
        for folder in folders {
            guard let data = try? Data(contentsOf: folder.appendingPathComponent(fileName)),
                  let snapshot = try? decoder.decode(BudgetSnapshot.self, from: data) else { continue }
            if newest == nil || snapshot.updatedAt > (newest?.updatedAt ?? .distantPast) { newest = snapshot }
        }
        return newest
    }
    @discardableResult static func write(_ snapshot: BudgetSnapshot) -> Bool {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(snapshot) else { return false }
        var wrote = false
        // Readable after the first unlock, so Lock Screen widgets keep working while the phone is locked.
        for folder in folders {
            do {
                try data.write(to: folder.appendingPathComponent(fileName), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
                wrote = true
            } catch { continue }
        }
        return wrote
    }
}
