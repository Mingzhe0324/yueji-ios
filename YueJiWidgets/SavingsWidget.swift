import AppIntents
import SwiftUI
import WidgetKit

/// The savings goals on the Home Screen, drawn like the budget widget beside them and like the goals in the app: a name, a
/// ring with how far it is, and the amounts. The small size shows one goal, the medium one as many as three beside each
/// other, or one goal with its figures. A tap opens the goal.

// MARK: - Which goal

struct JarGoal: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "储蓄目标"
    static var defaultQuery = JarGoalQuery()
    var id: String
    var name: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}
struct JarGoalQuery: EntityQuery {
    private var all: [JarGoal] { (SharedStore.read()?.goals ?? []).map { JarGoal(id: $0.id, name: $0.name) } }
    func entities(for identifiers: [String]) async throws -> [JarGoal] { all.filter { identifiers.contains($0.id) } }
    func suggestedEntities() async throws -> [JarGoal] { all }
}
struct ChooseJar: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "储蓄目标"
    static var description = IntentDescription("选择要显示的储蓄目标。不选时，显示最近存过钱的。")
    @Parameter(title: "目标") var goal: JarGoal?
}

struct JarEntry: TimelineEntry {
    let date: Date
    let snapshot: BudgetSnapshot?
    var chosen: String? = nil
    /// Whether a shared App Group folder opens at all; without one the app can never pass its goals.
    var linked = true
}

struct JarProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> JarEntry { JarEntry(date: Date(), snapshot: .sample) }
    func snapshot(for configuration: ChooseJar, in context: Context) async -> JarEntry {
        let saved: BudgetSnapshot? = SharedStore.read()
        // In the gallery, somebody without a goal sees what it could be.
        let sample: Bool = context.isPreview && (saved?.goals ?? []).isEmpty
        return JarEntry(date: Date(), snapshot: sample ? .sample : saved, chosen: configuration.goal?.id, linked: sample || SharedStore.folder != nil)
    }
    func timeline(for configuration: ChooseJar, in context: Context) async -> Timeline<JarEntry> {
        let entry = JarEntry(date: Date(), snapshot: SharedStore.read(), chosen: configuration.goal?.id, linked: SharedStore.folder != nil)
        // It changes only when the app writes, and the app then asks for a new one.
        return Timeline(entries: [entry], policy: .never)
    }
}

// MARK: - The widget

struct JarWidgetView: View {
    @Environment(\.widgetFamily) private var placed
    let entry: JarEntry
    /// Set only to look at a size outside the Home Screen.
    var size: WidgetFamily?
    init(entry: JarEntry, size: WidgetFamily? = nil) { self.entry = entry; self.size = size }
    private var family: WidgetFamily { size ?? placed }
    private var language: String { entry.snapshot?.language ?? WidgetWords.deviceLanguage }
    private var hidden: Bool { entry.snapshot?.hidden == true }
    private func shown(_ room: Int) -> [JarSnapshot] { entry.snapshot?.jars(chosen: entry.chosen, room: room) ?? [] }
    private func say(_ zh: String, _ en: String, _ ms: String) -> String { WidgetWords.say(zh, en, ms, language) }
    /// The goal's page, or the list of goals.
    private static func link(_ jar: JarSnapshot?) -> URL {
        var parts = URLComponents()
        parts.scheme = "yueji"
        parts.host = "goal"
        if let jar { parts.queryItems = [URLQueryItem(name: "id", value: jar.id)] }
        return parts.url ?? URL(string: "yueji://goal")!
    }

    var body: some View {
        switch family {
        case .accessoryInline: inline
        case .accessoryCircular: circular
        case .accessoryRectangular: rectangular
        case .systemMedium: medium
        default: small
        }
    }

    // MARK: On the Home Screen

    /// The app's ring: blue while the goal is being saved for, green once it is there.
    private func ring(_ jar: JarSnapshot, size: CGFloat) -> some View {
        let tint: Color = jar.reached ? .green : .blue
        let line: CGFloat = size * 0.1
        return ZStack {
            Circle().stroke(tint.opacity(0.18), lineWidth: line)
            Circle().trim(from: 0, to: jar.share).stroke(tint, style: StrokeStyle(lineWidth: line, lineCap: .round))
                .rotationEffect(.degrees(-90)).opacity(jar.share > 0 ? 1 : 0).widgetAccentable()
            Text(String(jar.percent) + "%").font(.system(size: size * 0.24, weight: .bold)).monospacedDigit()
                .contentTransition(.numericText(value: Double(jar.percent)))
        }
        .padding(line / 2).frame(width: size, height: size)
    }
    private var small: some View {
        let jar: JarSnapshot? = shown(1).first
        return VStack(alignment: .leading, spacing: 4) {
            Text(jar?.name ?? heading).font(.caption.weight(.medium)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
            if let jar {
                ring(jar, size: hidden ? 92 : 80).frame(maxWidth: .infinity, maxHeight: .infinity)
                if !hidden {
                    Text(Self.whole(jar.saved)).font(.footnote.weight(.semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity).privacySensitive()
                }
            } else {
                Spacer(minLength: 0)
                Text(empty).font(.footnote).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .widgetURL(Self.link(jar))
        .containerBackground(.background, for: .widget)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken(jar))
    }

    @ViewBuilder private var medium: some View {
        let jars: [JarSnapshot] = shown(3)
        Group {
            if jars.count > 1 { several(jars) } else { single(jars.first) }
        }
        .containerBackground(.background, for: .widget)
    }
    /// Goals beside each other, each opening its own page.
    private func several(_ jars: [JarSnapshot]) -> some View {
        HStack(alignment: .top, spacing: 10) {
            ForEach(jars) { jar in
                Link(destination: Self.link(jar)) {
                    VStack(spacing: 3) {
                        ring(jar, size: 74).padding(.bottom, 4)
                        Text(jar.name).font(.caption.weight(.semibold)).foregroundStyle(Color.primary).lineLimit(1).minimumScaleFactor(0.8)
                        if !hidden {
                            Text(Self.whole(jar.saved)).font(.caption2).foregroundStyle(.secondary).monospacedDigit()
                                .lineLimit(1).minimumScaleFactor(0.7).privacySensitive()
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(spoken(jar))
            }
        }
        .frame(maxHeight: .infinity)
    }
    private func single(_ jar: JarSnapshot?) -> some View {
        HStack(spacing: 18) {
            if let jar { ring(jar, size: 104) }
            VStack(alignment: .leading, spacing: 3) {
                Text(jar?.name ?? heading).font(.caption.weight(.medium)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                if let jar {
                    if !hidden {
                        Text(Self.whole(jar.saved)).font(.title.weight(.bold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6).privacySensitive()
                        Text(say("目标 ", "Target ", "Sasaran ") + Self.whole(jar.target)).font(.footnote).foregroundStyle(.secondary)
                            .monospacedDigit().lineLimit(1).minimumScaleFactor(0.7).privacySensitive()
                    }
                    Text(jar.reached ? say("已达成", "Reached", "Tercapai") : hidden ? say("进行中", "In progress", "Sedang berjalan")
                         : say("还差 ", "Remaining ", "Baki ") + Self.whole(jar.target - jar.saved))
                        .font(.footnote).foregroundStyle(.secondary).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7).privacySensitive()
                } else {
                    Text(empty).font(.footnote).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxHeight: .infinity)
        .widgetURL(Self.link(jar))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken(jar))
    }

    /// Whole ringgit: there is no room for sen, and nobody saves in them.
    static func whole(_ cents: Int) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = 0
        let units: Int = max(0, cents) / 100
        return "RM " + (formatter.string(from: NSNumber(value: units)) ?? String(units))
    }
    private var heading: String { say("储蓄目标", "Savings goals", "Matlamat simpanan") }
    private var empty: String {
        if !entry.linked { return say("打开 MoneyTrack 更新", "Open MoneyTrack to update", "Buka MoneyTrack untuk kemas kini") }
        return say("在 MoneyTrack 新建一个目标", "Create a goal in MoneyTrack", "Cipta matlamat dalam MoneyTrack")
    }
    private func spoken(_ jar: JarSnapshot?) -> String {
        guard let jar else { return empty }
        var words: [String] = [jar.name, String(jar.percent) + "%"]
        if !hidden { words.append(Self.whole(jar.saved)) }
        return words.joined(separator: ", ")
    }

    // MARK: On the Lock Screen

    private var circular: some View {
        let jar: JarSnapshot? = shown(1).first
        return Gauge(value: jar?.share ?? 0) {
            Image(systemName: "target")
        } currentValueLabel: {
            VStack(spacing: -1) {
                Image(systemName: "target").font(.system(size: 10))
                Text(String(jar?.percent ?? 0)).font(.system(.body, weight: .bold)).monospacedDigit().minimumScaleFactor(0.7)
            }
        }
        .gaugeStyle(.accessoryCircularCapacity)
        .widgetAccentable()
        .widgetURL(Self.link(jar))
        .containerBackground(Color.clear, for: .widget)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken(jar))
    }
    private var rectangular: some View {
        let jar: JarSnapshot? = shown(1).first
        return VStack(alignment: .leading, spacing: 3) {
            Label(jar?.name ?? empty, systemImage: "target").font(.headline).lineLimit(1).minimumScaleFactor(0.7).widgetAccentable()
            if let jar {
                Gauge(value: jar.share) { EmptyView() }.gaugeStyle(.accessoryLinearCapacity).labelsHidden()
                Text(hidden ? String(jar.percent) + "%" : Self.whole(jar.saved) + " · " + String(jar.percent) + "%")
                    .font(.caption).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .widgetURL(Self.link(jar))
        .containerBackground(Color.clear, for: .widget)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken(jar))
    }
    private var inline: some View {
        let jar: JarSnapshot? = shown(1).first
        return Label(jar.map { $0.name + " " + String($0.percent) + "%" } ?? empty, systemImage: "target")
            .widgetURL(Self.link(jar))
            .containerBackground(Color.clear, for: .widget)
    }
}

struct JarWidget: Widget {
    var body: some WidgetConfiguration {
        let language: String = SharedStore.read()?.language ?? WidgetWords.deviceLanguage
        return AppIntentConfiguration(kind: "YueJiJar", intent: ChooseJar.self, provider: JarProvider()) { entry in
            JarWidgetView(entry: entry)
        }
        .configurationDisplayName(WidgetWords.say("储蓄目标", "Savings goals", "Matlamat simpanan", language))
        .description(WidgetWords.say("看看你的储蓄目标存了多少。小号显示一个，中号并排显示三个。",
                                    "How far your savings goals are. The small size shows one, the medium size three.",
                                    "Kemajuan matlamat simpanan anda. Saiz kecil menunjukkan satu, saiz sederhana tiga.", language))
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}
