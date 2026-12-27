import AppIntents
import SwiftUI
import WidgetKit

/// The savings jar on the Home Screen: the same stars as on a goal's page, with the moon on the rim, under the same sky as
/// the moon's own widget. The small size shows one goal, the medium one as many as three beside each other, or one goal with
/// its figures. A tap opens the goal, where the stars pour in.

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
        let now = Date()
        let snapshot: BudgetSnapshot? = SharedStore.read()
        let linked: Bool = SharedStore.folder != nil
        // The jar changes only when the app writes; the sky over it and the moon's face change with the hour, but not at
        // midnight or at eleven, when only the moon's own widget has something new to say.
        let changes: [Date] = MoonProvider.changes(after: now).filter { ![0, 11].contains(Calendar.app.component(.hour, from: $0)) }
        let entries: [JarEntry] = ([now] + changes).map { date in
            JarEntry(date: date, snapshot: snapshot, chosen: configuration.goal?.id, linked: linked)
        }
        return Timeline(entries: entries, policy: .atEnd)
    }
}

// MARK: - The jar, standing still

struct StillJar: View {
    let share: Double
    let mood: MoonMood
    /// Its glass drawn light, for a dark sky.
    let night: Bool
    /// The width of the whole drawing, which leaves a sixth free at each side of the glass.
    let width: CGFloat
    private let stars: [JarPhysics.Star]
    init(share: Double, mood: MoonMood, night: Bool, width: CGFloat) {
        self.share = share
        self.mood = mood
        self.night = night
        self.width = width
        // Its stars have fallen and come to rest before it is drawn.
        stars = JarPhysics.settled(share)
    }
    static func height(_ width: CGFloat) -> CGFloat { width * JarPhysics.size.height / JarPhysics.size.width }
    /// A plain ring since 3.0.0.
    var body: some View {
        let side: CGFloat = min(width * 0.72, Self.height(width) * 0.82), line: CGFloat = max(4, side * 0.1)
        let tint: Color = night ? .white : Color(red: 0, green: 0.42, blue: 0.94)
        ZStack {
            Circle().stroke(tint.opacity(0.2), lineWidth: line)
            Circle().trim(from: 0, to: min(1, max(0, share))).stroke(tint, style: StrokeStyle(lineWidth: line, lineCap: .round)).rotationEffect(.degrees(-90))
                .opacity(share > 0 ? 1 : 0)
            Image(systemName: share >= 1 ? "checkmark" : "target").font(.system(size: side * 0.3, weight: .semibold)).foregroundStyle(tint)
        }
        .frame(width: side - line, height: side - line)
        .frame(width: width, height: Self.height(width))
        .accessibilityHidden(true)
    }
}

// MARK: - The widget

struct JarWidgetView: View {
    @Environment(\.widgetFamily) private var placed
    @Environment(\.widgetRenderingMode) private var rendering
    @Environment(\.colorScheme) private var scheme
    /// Off in StandBy and on a tinted or clear Home Screen, where iOS takes the sky away.
    @Environment(\.showsWidgetContainerBackground) private var onSky
    let entry: JarEntry
    /// Set only to look at a size outside the Home Screen.
    var size: WidgetFamily?
    init(entry: JarEntry, size: WidgetFamily? = nil) { self.entry = entry; self.size = size }
    private var family: WidgetFamily { size ?? placed }
    private var moment: MoonMoment { MoonMoment(snapshot: entry.snapshot, date: entry.date) }
    private var coloured: Bool { rendering == .fullColor }
    private var ink: Color { coloured && onSky ? MoonSky.ink(hour: moment.hour, dark: scheme == .dark) : .white }
    private var night: Bool {
        guard coloured && onSky else { return true }
        switch MoonSky.light(hour: moment.hour, dark: scheme == .dark) {
        case .night, .dusk: return true
        case .day, .dawn: return false
        }
    }
    private func shown(_ room: Int) -> [JarSnapshot] { entry.snapshot?.jars(chosen: entry.chosen, room: room) ?? [] }
    private func say(_ zh: String, _ en: String, _ ms: String) -> String { MoonMoment.say(zh, en, ms, moment.language) }
    private func mood(_ jar: JarSnapshot?) -> MoonMood {
        if moment.asleep { return .sleepy }
        guard let jar, jar.saved > 0 else { return .curious }
        return jar.reached ? .proud : .happy
    }
    /// The goal's page, or the list of goals.
    private static func link(_ jar: JarSnapshot?) -> URL {
        var parts = URLComponents()
        parts.scheme = "yueji"
        parts.host = "goal"
        if let jar { parts.queryItems = [URLQueryItem(name: "id", value: jar.id)] }
        return parts.url ?? URL(string: "yueji://goal")!
    }

    var body: some View {
        page
            // A widget can't grow with its words.
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }
    @ViewBuilder private var page: some View {
        switch family {
        case .accessoryInline: inline
        case .accessoryCircular: circular
        case .accessoryRectangular: rectangular
        case .systemMedium: medium
        default: small
        }
    }
    /// The sky behind a size, without stars where its words stand.
    static func sky(_ family: WidgetFamily, hour: Int, dark: Bool, several: Bool = false) -> MoonSky {
        let words: [CGRect]
        if family == .systemMedium {
            words = several ? [CGRect(x: 0, y: 0.7, width: 1, height: 0.24)] : [CGRect(x: 0.42, y: 0.08, width: 0.58, height: 0.84)]
        } else {
            words = [CGRect(x: 0, y: 0.04, width: 1, height: 0.2), CGRect(x: 0, y: 0.62, width: 0.42, height: 0.32)]
        }
        return MoonSky(hour: hour, dark: dark, words: words)
    }

    // MARK: On the Home Screen

    private var small: some View {
        let jar: JarSnapshot? = shown(1).first
        return GeometryReader { space in
            // Under the name, as large as it can stand there; without a goal the words take two lines.
            let width: CGFloat = max(40, (space.size.height - (jar == nil ? 44 : 18)) * JarPhysics.size.width / JarPhysics.size.height)
            // What the glass leaves free at its left.
            let beside: CGFloat = max(36, space.size.width - width * 0.624 - 5)
            ZStack(alignment: .topLeading) {
                picture(jar, width: width)
                    .frame(width: space.size.width, height: space.size.height, alignment: .bottomTrailing)
                    .offset(x: width * 0.17, y: 4)
                VStack(alignment: .leading, spacing: 1) {
                    Text(jar?.name ?? empty).font(.subheadline.weight(.semibold))
                        .lineLimit(jar == nil ? 2 : 1).minimumScaleFactor(0.8)
                    Spacer(minLength: 0)
                    if let jar {
                        Group {
                            percent(jar, size: 25)
                            if entry.snapshot?.hidden != true {
                                Text(Self.whole(jar.saved)).font(.caption2.weight(.semibold)).monospacedDigit().opacity(0.86)
                                    .lineLimit(1).minimumScaleFactor(0.7)
                            }
                        }
                        .frame(maxWidth: beside, alignment: .leading)
                    }
                }
                .frame(width: space.size.width, height: space.size.height, alignment: .topLeading)
            }
        }
        .padding(14)
        .foregroundStyle(ink)
        .widgetURL(Self.link(jar))
        .containerBackground(for: .widget) { Self.sky(.systemSmall, hour: moment.hour, dark: scheme == .dark) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken(jar))
    }

    @ViewBuilder private var medium: some View {
        let jars: [JarSnapshot] = shown(3)
        Group {
            if jars.count > 1 { shelf(jars) } else { single(jars.first) }
        }
        .foregroundStyle(ink)
        .containerBackground(for: .widget) { Self.sky(.systemMedium, hour: moment.hour, dark: scheme == .dark, several: jars.count > 1) }
    }
    /// Jars beside each other, each with its goal's name.
    private func shelf(_ jars: [JarSnapshot]) -> some View {
        HStack(alignment: .bottom, spacing: 6) {
            ForEach(jars) { jar in
                Link(destination: Self.link(jar)) {
                    VStack(spacing: 2) {
                        GeometryReader { space in
                            let width: CGFloat = max(40, space.size.height * JarPhysics.size.width / JarPhysics.size.height)
                            picture(jar, width: width).frame(width: space.size.width, height: space.size.height, alignment: .bottom)
                        }
                        Text(jar.name).font(.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
                        Text(String(jar.percent) + "%").font(.caption2.weight(.semibold)).monospacedDigit().opacity(0.86)
                            .contentTransition(.numericText(value: Double(jar.percent)))
                    }
                    .frame(maxWidth: .infinity)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(spoken(jar))
            }
        }
        .padding(.horizontal, 12).padding(.top, 12).padding(.bottom, 13)
    }
    private func single(_ jar: JarSnapshot?) -> some View {
        HStack(spacing: 4) {
            GeometryReader { space in
                let width: CGFloat = max(40, space.size.height * JarPhysics.size.width / JarPhysics.size.height)
                picture(jar, width: width).frame(width: space.size.width, height: space.size.height, alignment: .center)
            }
            .frame(maxWidth: 122)
            VStack(alignment: .leading, spacing: 3) {
                Text(jar?.name ?? empty).font(.headline).lineLimit(2).minimumScaleFactor(0.8)
                if let jar {
                    percent(jar, size: 30)
                    meter(jar).padding(.vertical, 3)
                    if entry.snapshot?.hidden != true {
                        Text(say("目标 ", "Target ", "Sasaran ") + Self.whole(jar.target)).font(.footnote.weight(.medium)).monospacedDigit().opacity(0.86)
                            .lineLimit(1).minimumScaleFactor(0.7)
                        Text(jar.reached ? say("已达成", "Reached", "Tercapai") : say("还差 ", "Remaining ", "Baki ") + Self.whole(jar.target - jar.saved))
                            .font(.footnote.weight(.medium)).monospacedDigit().opacity(0.86).lineLimit(1).minimumScaleFactor(0.7)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.leading, 10).padding(.trailing, 18).padding(.vertical, 14)
        .widgetURL(Self.link(jar))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken(jar))
    }

    private func percent(_ jar: JarSnapshot, size: CGFloat) -> some View {
        Text(String(jar.percent) + "%").font(.system(size: size, weight: .bold)).monospacedDigit()
            .contentTransition(.numericText(value: Double(jar.percent)))
            .lineLimit(1).minimumScaleFactor(0.6)
    }
    private func meter(_ jar: JarSnapshot) -> some View {
        GeometryReader { space in
            ZStack(alignment: .leading) {
                Capsule().fill(ink.opacity(0.16))
                Capsule().fill(coloured ? StarGold.middle : ink).frame(width: max(6, space.size.width * jar.share)).widgetAccentable()
            }
        }
        .frame(height: 6)
    }
    /// The jar in its own colours, also on a tinted or a clear Home Screen, where everything drawn turns white.
    @ViewBuilder private func picture(_ jar: JarSnapshot?, width: CGFloat) -> some View {
        let share: Double = jar?.share ?? 0
        if #available(iOS 18.0, *), !coloured, let image = Self.image(share: share, mood: mood(jar), width: width) {
            image.resizable().widgetAccentedRenderingMode(.fullColor)
                .frame(width: width, height: StillJar.height(width))
                .accessibilityHidden(true)
        } else {
            StillJar(share: share, mood: mood(jar), night: night, width: width)
        }
    }
    @MainActor private static func image(share: Double, mood: MoonMood, width: CGFloat) -> Image? {
        let renderer = ImageRenderer(content: StillJar(share: share, mood: mood, night: true, width: width))
        renderer.scale = 3
        return renderer.uiImage.map { Image(uiImage: $0) }
    }

    /// Whole ringgit: there is no room for sen, and nobody saves in them.
    static func whole(_ cents: Int) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = 0
        let units: Int = max(0, cents) / 100
        return "RM " + (formatter.string(from: NSNumber(value: units)) ?? String(units))
    }
    private var empty: String {
        if !entry.linked { return say("打开 MoneyTrack 更新", "Open MoneyTrack to update", "Buka MoneyTrack untuk kemas kini") }
        return say("第一个储蓄目标", "Your first savings goal", "Matlamat simpanan pertama")
    }
    private func spoken(_ jar: JarSnapshot?) -> String {
        guard let jar else { return empty }
        var words: [String] = [jar.name, String(jar.percent) + "%"]
        if entry.snapshot?.hidden != true { words.append(Self.whole(jar.saved)) }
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
            Label(jar?.name ?? empty, systemImage: "star.fill").font(.headline).lineLimit(1).minimumScaleFactor(0.7).widgetAccentable()
            if let jar {
                Gauge(value: jar.share) { EmptyView() }.gaugeStyle(.accessoryLinearCapacity).labelsHidden()
                Text(entry.snapshot?.hidden == true ? String(jar.percent) + "%" : Self.whole(jar.saved) + " · " + String(jar.percent) + "%")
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
        return Label(jar.map { $0.name + " " + String($0.percent) + "%" } ?? empty, systemImage: "star.fill")
            .widgetURL(Self.link(jar))
            .containerBackground(Color.clear, for: .widget)
    }
}

struct JarWidget: Widget {
    var body: some WidgetConfiguration {
        let language: String = SharedStore.read()?.language ?? MoonMoment.deviceLanguage
        return AppIntentConfiguration(kind: "YueJiJar", intent: ChooseJar.self, provider: JarProvider()) { entry in
            JarWidgetView(entry: entry)
        }
        .configurationDisplayName(MoonMoment.say("储蓄目标", "Savings goals", "Matlamat simpanan", language))
        .description(MoonMoment.say("看看你的储蓄目标存了多少。小号显示一个，中号并排显示三个。",
                                    "How far your savings goals are. The small size shows one, the medium size three.",
                                    "Kemajuan matlamat simpanan anda. Saiz kecil menunjukkan satu, saiz sederhana tiga.", language))
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline])
        // The sky reaches the edges and the page inside keeps its own.
        .contentMarginsDisabled()
    }
}
