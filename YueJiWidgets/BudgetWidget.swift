import AppIntents
import SwiftUI
import WidgetKit

/// Opens a new expense in the app; handled by the app's root view.
let quickAddURL = URL(string: "yueji://add")!
private let budgetBlue = Color.blue

/// The app's own three languages; any other falls back to English. Before the app has written anything the phone's
/// language decides.
private func label(_ zh: String, _ en: String, _ ms: String, _ language: String) -> String {
    language == "zh" ? zh : language == "ms" ? ms : en
}
private var deviceLanguage: String {
    let code = Locale.preferredLanguages.first.map { String($0.prefix(2)) } ?? "en"
    return ["zh", "ms"].contains(code) ? code : "en"
}
private func ringgit(_ cents: Int) -> String {
    let formatter = NumberFormatter()
    formatter.numberStyle = .decimal
    formatter.minimumFractionDigits = 2
    formatter.maximumFractionDigits = 2
    let units: Double = Double(abs(cents)) / 100
    let value: String = formatter.string(from: NSNumber(value: units)) ?? String(abs(cents) / 100)
    let sign: String = cents < 0 ? "−" : ""
    return "\(sign)RM \(value)"
}

/// What the medium widget's tiles open: the same four things as a long press on the app's icon (`IconShortcut`).
private struct QuickLink: Identifiable {
    /// The link's host: yueji://add
    let id: String
    let symbol: String
    let tint: Color
    let title: String
    var url: URL { URL(string: "yueji://" + id) ?? quickAddURL }
    static func all(_ language: String) -> [QuickLink] {
        [QuickLink(id: "add", symbol: "plus", tint: budgetBlue, title: label("记一笔", "Add", "Tambah", language)),
         QuickLink(id: "scan", symbol: "doc.viewfinder", tint: .teal, title: label("扫收据", "Scan", "Imbas", language)),
         QuickLink(id: "income", symbol: "arrow.down.left", tint: .green, title: label("记收入", "Income", "Pendapatan", language)),
         QuickLink(id: "transfer", symbol: "arrow.left.arrow.right", tint: .indigo, title: label("转账", "Transfer", "Pindah", language))]
    }
}

extension BudgetSnapshot {
    private static var sampleStars: StarSnapshot {
        let today: Int = DayNumber.of(Date())
        return StarSnapshot(today: today, run: 12, days: Array((today - 11)...today))
    }
    static var sample: BudgetSnapshot {
        BudgetSnapshot(month: monthKey(Date()), day: Calendar.app.startOfDay(for: Date()), budget: 150_000, spent: 62_000,
                       todaySpent: 1_850, language: deviceLanguage, hidden: false, updatedAt: Date(), stars: sampleStars, goals: sampleGoals)
    }
    private static var sampleGoals: [JarSnapshot] {
        [JarSnapshot(id: "sample-1", name: label("日本旅行", "Japan trip", "Percutian Jepun", deviceLanguage), saved: 372_000, target: 600_000),
         JarSnapshot(id: "sample-2", name: label("新电脑", "Laptop", "Komputer riba", deviceLanguage), saved: 105_000, target: 350_000),
         JarSnapshot(id: "sample-3", name: label("应急基金", "Emergency fund", "Dana kecemasan", deviceLanguage), saved: 500_000, target: 500_000)]
    }
}

struct BudgetEntry: TimelineEntry {
    let date: Date
    let snapshot: BudgetSnapshot?
    /// Whether a shared App Group folder opens at all; without one the app can never pass its totals.
    var linked = true
}

struct BudgetProvider: TimelineProvider {
    func placeholder(in context: Context) -> BudgetEntry { BudgetEntry(date: Date(), snapshot: .sample) }
    func getSnapshot(in context: Context, completion: @escaping (BudgetEntry) -> Void) {
        let saved = SharedStore.read()
        let linked: Bool = SharedStore.folder != nil
        completion(BudgetEntry(date: Date(), snapshot: context.isPreview ? (saved ?? .sample) : saved, linked: linked || context.isPreview))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<BudgetEntry>) -> Void) {
        let now = Date()
        let snapshot = SharedStore.read()
        let linked: Bool = SharedStore.folder != nil
        let calendar = Calendar.app
        var entries = [BudgetEntry(date: now, snapshot: snapshot, linked: linked)]
        // Today's share changes at midnight even when nothing new is recorded; the app reloads on every change.
        var day = calendar.startOfDay(for: now)
        for _ in 0..<3 {
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            entries.append(BudgetEntry(date: next, snapshot: snapshot, linked: linked))
            day = next
        }
        completion(Timeline(entries: entries, policy: .atEnd))
    }
}

struct BudgetWidgetView: View {
    @Environment(\.widgetFamily) private var placed
    let entry: BudgetEntry
    /// Set only to look at a size outside the Home Screen.
    var size: WidgetFamily?
    init(entry: BudgetEntry, size: WidgetFamily? = nil) { self.entry = entry; self.size = size }
    private var family: WidgetFamily { size ?? placed }
    private var snapshot: BudgetSnapshot? { entry.snapshot }
    private var language: String { snapshot?.language ?? deviceLanguage }
    private var current: Bool { snapshot?.isCurrent(at: entry.date) ?? false }
    private var today: Int? { snapshot?.todayLeft(at: entry.date) }
    private var month: Int? { snapshot?.monthLeft(at: entry.date) }
    private var spentToday: Int { snapshot?.spentToday(at: entry.date) ?? 0 }
    private func amount(_ cents: Int) -> String { snapshot?.hidden == true ? "RM ••••" : ringgit(cents) }

    var body: some View {
        switch family {
        case .accessoryInline: inline
        case .accessoryCircular: circular
        case .accessoryRectangular: rectangular
        case .systemMedium: medium
        default: small
        }
    }

    private var headline: String {
        today == nil ? label("今天已花", "Spent today", "Belanja hari ini", language) : label("今天还可花", "Left today", "Baki hari ini", language)
    }
    private var headlineAmount: Int { today ?? spentToday }
    private var stale: String {
        guard entry.linked else {
            return label("请用 AltStore 重新安装 MoneyTrack 以连接小组件", "Reinstall MoneyTrack with AltStore to link the widget", "Pasang semula MoneyTrack dengan AltStore untuk menyambung widget", language)
        }
        return label("打开 MoneyTrack 更新", "Open MoneyTrack to update", "Buka MoneyTrack untuk kemas kini", language)
    }
    /// What the month still has, and for how many days.
    private var monthParts: [String] {
        guard let month else { return [] }
        let days: Int = BudgetSnapshot.daysLeft(at: entry.date)
        let prefix: String = label("本月剩 ", "Month left ", "Baki bulan ", language)
        let remaining: String = label("\(days) 天", days == 1 ? "1 day" : "\(days) days", "\(days) hari", language)
        return [prefix + amount(month), remaining]
    }
    private var monthLine: String? { monthParts.isEmpty ? nil : monthParts.joined(separator: " · ") }
    /// One line, or two without a dot left hanging at the end of the first.
    @ViewBuilder private var monthText: some View {
        if let monthLine {
            ViewThatFits(in: .horizontal) {
                Text(monthLine).lineLimit(1)
                Text(monthParts.joined(separator: "\n")).lineLimit(2)
            }
            .font(.caption2).foregroundStyle(.secondary).minimumScaleFactor(0.8).privacySensitive()
            .accessibilityElement(children: .ignore).accessibilityLabel(monthLine)
        }
    }

    /// The amount as the app writes it: a small RM, large ringgit, small sen.
    private func figure(_ cents: Int, size: CGFloat) -> Text {
        let below: Bool = cents < 0 && today != nil
        let words: String = ringgit(cents)
        guard snapshot?.hidden != true, let unitEnd = words.range(of: "RM ")?.upperBound else {
            return Text(amount(cents)).font(.system(size: size * 0.8, weight: .bold))
        }
        let unit: Text = Text(String(words[..<unitEnd])).font(.system(size: size * 0.5, weight: .medium)).foregroundColor(below ? .red : .secondary)
        let whole: Text = Text(String(words[unitEnd...].dropLast(3))).font(.system(size: size, weight: .bold))
        let sen: Text = Text(String(words.suffix(3))).font(.system(size: size * 0.56, weight: .semibold))
        return unit + whole + sen
    }
    private func headlineFigure(size: CGFloat) -> some View {
        figure(headlineAmount, size: size).monospacedDigit().minimumScaleFactor(0.5).lineLimit(1)
            .foregroundStyle(headlineAmount < 0 && today != nil ? Color.red : Color.primary)
            .accessibilityLabel(amount(headlineAmount)).privacySensitive()
    }
    /// How much of the month's budget is used.
    @ViewBuilder private var meter: some View {
        if let snapshot, snapshot.budget > 0 {
            let tint: Color = snapshot.used > 1 ? .red : budgetBlue
            GeometryReader { space in
                Capsule().fill(tint).frame(width: max(6, space.size.width * min(snapshot.used, 1))).widgetAccentable()
            }
            .frame(height: 6).background(tint.opacity(0.18), in: Capsule())
            .accessibilityHidden(true)
        }
    }

    private var small: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(headline).font(.caption.weight(.medium)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 4)
                Image(systemName: "plus").font(.footnote.weight(.bold)).foregroundStyle(budgetBlue)
                    .frame(width: 28, height: 28).background(budgetBlue.opacity(0.14), in: Circle())
                    .widgetAccentable().accessibilityLabel(label("记一笔", "Add expense", "Tambah belanja", language))
            }
            if current {
                headlineFigure(size: 28)
                Spacer(minLength: 0)
                meter
                monthText
            } else {
                Spacer(minLength: 0)
                Text(stale).font(.footnote).foregroundStyle(.secondary)
            }
        }
        // A small widget has one tap target: it opens a new expense, as the plus says.
        .widgetURL(quickAddURL)
        .containerBackground(.background, for: .widget)
    }

    /// What is left on one side, the four things the app is opened for most on the other.
    private var medium: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text(headline).font(.caption.weight(.medium)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                if current {
                    headlineFigure(size: 30)
                    if today != nil {
                        Text(label("今天已花 ", "Spent today ", "Belanja hari ini ", language) + amount(spentToday))
                            .font(.caption2).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8).privacySensitive()
                    }
                    Spacer(minLength: 0)
                    meter
                    monthText.padding(.top, 2)
                } else {
                    Spacer(minLength: 0)
                    Text(stale).font(.footnote).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            quickLinks
        }
        .containerBackground(.background, for: .widget)
    }
    private var quickLinks: some View {
        let links: [QuickLink] = QuickLink.all(language)
        return VStack(spacing: 8) {
            HStack(spacing: 8) { ForEach(links.prefix(2)) { tile($0) } }
            HStack(spacing: 8) { ForEach(links.suffix(2)) { tile($0) } }
        }
        .frame(width: 144)
    }
    private func tile(_ link: QuickLink) -> some View {
        Link(destination: link.url) {
            VStack(spacing: 4) {
                Image(systemName: link.symbol).font(.system(size: 17, weight: .semibold)).foregroundStyle(link.tint)
                    .frame(height: 20).widgetAccentable()
                Text(link.title).font(.caption2.weight(.medium)).foregroundStyle(Color.primary).lineLimit(1).minimumScaleFactor(0.7)
            }
            .padding(.horizontal, 4)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(link.tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }

    private var circular: some View {
        Group {
            if current, let snapshot, snapshot.budget > 0 {
                Gauge(value: min(snapshot.used, 1)) {
                    Image(systemName: "creditcard")
                } currentValueLabel: {
                    Text("\(Int((snapshot.used * 100).rounded()))%").monospacedDigit()
                }
                .gaugeStyle(.accessoryCircularCapacity)
            } else {
                ZStack {
                    AccessoryWidgetBackground()
                    Image(systemName: "plus").font(.title2.weight(.semibold))
                }
            }
        }
        .widgetURL(quickAddURL)
        .containerBackground(Color.clear, for: .widget)
    }

    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(headline).font(.caption2).foregroundStyle(.secondary)
            if current {
                Text(amount(headlineAmount)).font(.headline).monospacedDigit().lineLimit(1).privacySensitive()
                if let monthLine { Text(monthLine).font(.caption2).lineLimit(1).privacySensitive() }
            } else {
                Text(stale).font(.caption)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .widgetURL(quickAddURL)
        .containerBackground(Color.clear, for: .widget)
    }

    private var inline: some View {
        Group {
            if current {
                Text(headline + " " + amount(headlineAmount)).privacySensitive()
            } else {
                Text(stale)
            }
        }
        .containerBackground(Color.clear, for: .widget)
    }
}

struct BudgetWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "YueJiBudget", provider: BudgetProvider()) { entry in
            BudgetWidgetView(entry: entry)
        }
        .configurationDisplayName(label("今日预算", "Today's budget", "Bajet hari ini", SharedStore.read()?.language ?? deviceLanguage))
        .description(label("今天还可花多少、本月预算剩多少。中号可一键记账、扫收据、记收入和转账。", "What's left to spend today and this month. The medium size adds, scans, records income and transfers in one tap.",
                           "Baki untuk dibelanjakan hari ini dan bulan ini. Saiz sederhana menambah, mengimbas, merekod pendapatan dan pindahan dengan satu ketikan.", SharedStore.read()?.language ?? deviceLanguage))
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

/// Control Center, Lock Screen and Action button: one tap opens a new expense.
@available(iOS 18.0, *)
struct QuickAddControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "YueJiQuickAdd") {
            ControlWidgetButton(action: OpenURLIntent(quickAddURL)) {
                Label(label("记一笔", "Add expense", "Tambah belanja", SharedStore.read()?.language ?? deviceLanguage), systemImage: "plus.circle.fill")
            }
        }
        .displayName(LocalizedStringResource(stringLiteral: label("MoneyTrack · 记一笔", "MoneyTrack · Add expense", "MoneyTrack · Tambah belanja", deviceLanguage)))
    }
}
