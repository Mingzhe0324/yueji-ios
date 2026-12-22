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

extension BudgetSnapshot {
    static var sample: BudgetSnapshot {
        BudgetSnapshot(month: monthKey(Date()), day: Calendar.current.startOfDay(for: Date()), budget: 150_000, spent: 62_000,
                       todaySpent: 1_850, language: deviceLanguage, hidden: false, updatedAt: Date())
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
        let calendar = Calendar.current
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
    @Environment(\.widgetFamily) private var family
    let entry: BudgetEntry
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
            return label("请用 AltStore 重新安装月记以连接小组件", "Reinstall YueJi with AltStore to link the widget", "Pasang semula YueJi dengan AltStore untuk menyambung widget", language)
        }
        return label("打开月记更新", "Open YueJi to update", "Buka YueJi untuk kemas kini", language)
    }
    private var monthLine: String? {
        guard let month else { return nil }
        let days: Int = BudgetSnapshot.daysLeft(at: entry.date)
        let prefix: String = label("本月剩 ", "Month left ", "Baki bulan ", language)
        let remaining: String = label("\(days) 天", days == 1 ? "1 day" : "\(days) days", "\(days) hari", language)
        return "\(prefix)\(amount(month)) · \(remaining)"
    }

    private var small: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(headline).font(.caption.weight(.medium)).foregroundStyle(.secondary).lineLimit(1)
                Spacer(minLength: 4)
                Image(systemName: "plus.circle.fill").font(.title3).foregroundStyle(budgetBlue)
            }
            if current {
                Text(amount(headlineAmount)).font(.title2.bold()).monospacedDigit().minimumScaleFactor(0.5).lineLimit(1)
                    .foregroundStyle(headlineAmount < 0 && today != nil ? Color.red : Color.primary).privacySensitive()
                Spacer(minLength: 0)
                if let snapshot, snapshot.budget > 0 {
                    ProgressView(value: min(snapshot.used, 1)).tint(snapshot.used > 1 ? .red : budgetBlue)
                }
                if let monthLine { Text(monthLine).font(.caption2).foregroundStyle(.secondary).lineLimit(2).privacySensitive() }
            } else {
                Spacer(minLength: 0)
                Text(stale).font(.footnote).foregroundStyle(.secondary)
            }
        }
        // A small widget has one tap target: it opens a new expense, as the plus says.
        .widgetURL(quickAddURL)
        .containerBackground(.background, for: .widget)
    }

    private var medium: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(headline).font(.caption.weight(.medium)).foregroundStyle(.secondary)
                if current {
                    Text(amount(headlineAmount)).font(.title.bold()).monospacedDigit().minimumScaleFactor(0.5).lineLimit(1)
                        .foregroundStyle(headlineAmount < 0 && today != nil ? Color.red : Color.primary).privacySensitive()
                    if today != nil {
                        Text(label("今天已花 ", "Spent today ", "Belanja hari ini ", language) + amount(spentToday))
                            .font(.caption).foregroundStyle(.secondary).privacySensitive()
                    }
                    Spacer(minLength: 0)
                    if let snapshot, snapshot.budget > 0 {
                        ProgressView(value: min(snapshot.used, 1)).tint(snapshot.used > 1 ? .red : budgetBlue)
                    }
                    if let monthLine { Text(monthLine).font(.caption2).foregroundStyle(.secondary).lineLimit(1).privacySensitive() }
                } else {
                    Spacer(minLength: 0)
                    Text(stale).font(.footnote).foregroundStyle(.secondary)
                }
            }
            Link(destination: quickAddURL) {
                VStack(spacing: 6) {
                    Image(systemName: "plus").font(.title2.weight(.semibold))
                    Text(label("记一笔", "Add", "Tambah", language)).font(.caption.weight(.semibold))
                }
                .foregroundStyle(.white)
                .frame(width: 76)
                .frame(maxHeight: .infinity)
                .background(budgetBlue, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
        }
        .containerBackground(.background, for: .widget)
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
        .description(label("今天还可花多少、本月预算剩多少，并可一键记账。", "What's left to spend today and this month, with one tap to add an expense.",
                           "Baki untuk dibelanjakan hari ini dan bulan ini, dengan satu ketikan untuk menambah belanja.", SharedStore.read()?.language ?? deviceLanguage))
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
        .displayName(LocalizedStringResource(stringLiteral: label("月记 · 记一笔", "YueJi · Add expense", "YueJi · Tambah belanja", deviceLanguage)))
    }
}
