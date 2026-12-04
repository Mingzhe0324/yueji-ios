import Foundation

/// What the Home Screen, Lock Screen and Control Center pieces show. The app writes it whenever the ledger changes and
/// the widget extension reads it from the shared App Group. It holds totals only, never entries or account details.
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

    static func monthKey(_ date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month], from: date)
        return String(format: "%04d-%02d", parts.year ?? 0, parts.month ?? 0)
    }
    /// Days left in the month of `now`, today included.
    static func daysLeft(at now: Date, calendar: Calendar = .current) -> Int {
        guard let days = calendar.range(of: .day, in: .month, for: now)?.count else { return 1 }
        return max(1, days - calendar.component(.day, from: now) + 1)
    }
    /// Whether the totals still describe the month of `now`.
    func isCurrent(at now: Date, calendar: Calendar = .current) -> Bool { Self.monthKey(now, calendar: calendar) == month }
    /// Spending today as of `now`: nothing yet once the day the snapshot was written has passed.
    func spentToday(at now: Date, calendar: Calendar = .current) -> Int {
        calendar.isDate(now, inSameDayAs: day) ? todaySpent : 0
    }
    /// What can still be spent today if the budget left this morning were spread evenly over the days left, today
    /// included. Negative once today's spending passes that share. Nil without a budget or in another month.
    func todayLeft(at now: Date, calendar: Calendar = .current) -> Int? {
        guard budget > 0, isCurrent(at: now, calendar: calendar) else { return nil }
        let today = spentToday(at: now, calendar: calendar)
        let morning = budget - (spent - today)
        return morning / Self.daysLeft(at: now, calendar: calendar) - today
    }
    func monthLeft(at now: Date, calendar: Calendar = .current) -> Int? {
        guard budget > 0, isCurrent(at: now, calendar: calendar) else { return nil }
        return budget - spent
    }
    /// The month's budget used, from 0; above 1 when over budget.
    var used: Double { budget > 0 ? Double(max(0, spent)) / Double(budget) : 0 }
}

/// The App Group folder the app and the widget share. AltStore and SideStore register app groups under the signing
/// team with a changed name and list the real names under `ALTAppGroups` in each bundle's Info.plist, so those come
/// first; the name in the entitlements is the fallback.
enum SharedStore {
    static let defaultGroup = "group.com.yueji.personal.ledger"
    static let fileName = "budget-widget.json"
    static var groups: [String] {
        var bundles = [Bundle.main]
        // In the widget extension the app's own bundle is two folders up: YueJi.app/PlugIns/YueJiWidgets.appex.
        if Bundle.main.bundleURL.pathExtension == "appex",
           let app = Bundle(url: Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent()) {
            bundles.append(app)
        }
        var names: [String] = []
        for bundle in bundles {
            for name in bundle.object(forInfoDictionaryKey: "ALTAppGroups") as? [String] ?? [] where !names.contains(name) { names.append(name) }
        }
        return names + (names.contains(defaultGroup) ? [] : [defaultGroup])
    }
    /// Nil when the app was installed without the App Group; the widget then offers only quick add.
    static var folder: URL? {
        for group in groups {
            if let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) { return url }
        }
        return nil
    }
    static func read() -> BudgetSnapshot? {
        guard let url = folder?.appendingPathComponent(fileName), let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(BudgetSnapshot.self, from: data)
    }
    @discardableResult static func write(_ snapshot: BudgetSnapshot) -> Bool {
        guard let folder else { return false }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(snapshot) else { return false }
        // Readable after the first unlock, so Lock Screen widgets keep working while the phone is locked.
        do {
            try data.write(to: folder.appendingPathComponent(fileName), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            return true
        } catch { return false }
    }
}
