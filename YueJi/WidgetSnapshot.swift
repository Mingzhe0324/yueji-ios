import SwiftUI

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
    /// The month's budget used, from 0; above 1 when over budget.
    var used: Double { budget > 0 ? Double(max(0, spent)) / Double(budget) : 0 }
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
    /// The App Groups a bundle's embedded provisioning profile grants. The profile is a signed file with the
    /// property list in plain text inside it.
    static func profileGroups(in bundle: Bundle) -> [String] {
        guard let url = bundle.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url),
              let start = data.range(of: Data("<?xml".utf8)),
              let end = data.range(of: Data("</plist>".utf8), options: [], in: start.lowerBound..<data.endIndex) else { return [] }
        let xml: Data = data.subdata(in: start.lowerBound..<end.upperBound)
        guard let plist = (try? PropertyListSerialization.propertyList(from: xml, options: [], format: nil)) as? [String: Any],
              let entitlements = plist["Entitlements"] as? [String: Any],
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

/// A colour for each appearance, a step stronger with Increase Contrast.
enum MoonTone {
    static func uiColor(_ light: Int, _ dark: Int) -> UIColor {
        UIColor { trait in
            let night: Bool = trait.userInterfaceStyle == .dark
            let hex: Int = night ? dark : light
            let push: CGFloat = trait.accessibilityContrast == .high ? 0.22 : 0
            let goal: CGFloat = night ? 1 : 0
            func part(_ shift: Int) -> CGFloat {
                let value: CGFloat = CGFloat((hex >> shift) & 0xFF) / 255
                return value + (goal - value) * push
            }
            return UIColor(red: part(16), green: part(8), blue: part(0), alpha: 1)
        }
    }
    static func color(_ light: Int, _ dark: Int) -> Color { Color(uiColor: uiColor(light, dark)) }
}

/// The Home Screen widgets' colours: the app's own (`IslandTheme`, `IslandPalette`, `IncomeStyle`), which the extension
/// can't reach. A test keeps the two the same.
enum WidgetLook {
    static let accent = MoonTone.color(0x4A5CD8, 0x7F92FF)
    static let ink = MoonTone.color(0x161A33, 0xF5F4FB)
    /// The small words: quieter than the figure, and still easy to read on every part of the sky. The system's grey is not.
    static let quiet = Color(uiColor: MoonTone.uiColor(0x161A33, 0xF5F4FB).withAlphaComponent(0.7))
    static let overspent = MoonTone.color(0xDB3B45, 0xFF7278)
    static let scan = MoonTone.color(0x1C9FA3, 0x57C5C6)
    static let income = Color(red: 76.0 / 255, green: 217.0 / 255, blue: 100.0 / 255)
    static let transfer = MoonTone.color(0x3876DD, 0x5298F9)
    /// A veil between the sky and a tile's own colour, which would turn muddy on the sky's warm side.
    static let veil = Color(uiColor: UIColor { UIColor(white: 1, alpha: $0.userInterfaceStyle == .dark ? 0.05 : 0.5) })
}

/// The app's sky, still, behind a widget's figures: blue, lilac and a little sun by day, midnight with a few stars by
/// night. The guide's picture of a widget lies on it too. The Home Screen's tinted and clear looks take it away by themselves.
struct WidgetSky: View {
    @Environment(\.colorScheme) private var scheme
    /// Where the stars stand, as parts of the widget, and how large they are. None stands behind the words.
    private static let stars: [(x: CGFloat, y: CGFloat, size: CGFloat)] = [
        (0.07, 0.05, 1.5), (0.24, 0.035, 1.1), (0.41, 0.06, 1.4), (0.57, 0.03, 1.1), (0.70, 0.06, 1.5),
        (0.84, 0.04, 1.2), (0.965, 0.09, 1.4), (0.975, 0.46, 1.1), (0.03, 0.40, 1.2), (0.035, 0.72, 1.0)]
    /// The page, then the light in three of its corners: top left, top right and bottom right.
    static let tones: [Color] = [MoonTone.color(0xF4F4FA, 0x07080F), MoonTone.color(0xB4C6FB, 0x37358A),
                                 MoonTone.color(0xFADBC4, 0x56336E), MoonTone.color(0xDCD3FB, 0x211E5C)]
    var body: some View {
        GeometryReader { space in
            let reach: CGFloat = max(space.size.width, space.size.height)
            ZStack {
                Self.tones[0]
                glow(Self.tones[1], at: .topLeading, reach: reach * 0.7)
                glow(Self.tones[2], at: .topTrailing, reach: reach * 0.66)
                glow(Self.tones[3], at: .bottomTrailing, reach: reach * 0.62)
                if scheme == .dark {
                    ForEach(Self.stars.indices, id: \.self) { index in
                        let star = Self.stars[index]
                        Circle().fill(Color.white.opacity(0.6)).frame(width: star.size, height: star.size)
                            .position(x: space.size.width * star.x, y: space.size.height * star.y)
                    }
                }
            }
        }
        .accessibilityHidden(true)
    }
    private func glow(_ color: Color, at place: UnitPoint, reach: CGFloat) -> some View {
        RadialGradient(colors: [color, color.opacity(0)], center: place, startRadius: 0, endRadius: reach)
    }
}
