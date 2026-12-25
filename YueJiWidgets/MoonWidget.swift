import SwiftUI
import WidgetKit

/// The app's own moon on the Home Screen, under a sky that follows the hour: awake by day, wondering in the evening
/// whether there is something to write down, proud once there is, asleep at night. Beside it the days in a row.

/// Brings the Overview forward, where the same moon is.
private let moonURL = URL(string: "yueji://moon")!
/// Answers the day's question: nothing was spent. The app marks the day and lets its star land.
private let quietURL = URL(string: "yueji://quiet")!

struct MoonProvider: TimelineProvider {
    /// When the sky or the moon's face changes.
    private static let hours: [Int] = [0, 5, 8, 11, 17, 20, 23]
    func placeholder(in context: Context) -> BudgetEntry { BudgetEntry(date: Date(), snapshot: .sample) }
    func getSnapshot(in context: Context, completion: @escaping (BudgetEntry) -> Void) {
        let saved = SharedStore.read()
        completion(BudgetEntry(date: Date(), snapshot: context.isPreview ? (saved?.stars == nil ? .sample : saved) : saved))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<BudgetEntry>) -> Void) {
        let now = Date()
        let snapshot = SharedStore.read()
        let calendar = Calendar.app
        var entries: [BudgetEntry] = [BudgetEntry(date: now, snapshot: snapshot)]
        let today: Date = calendar.startOfDay(for: now)
        for day in 0..<3 {
            guard let morning = calendar.date(byAdding: .day, value: day, to: today) else { continue }
            for hour in Self.hours {
                guard let moment = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: morning), moment > now else { continue }
                entries.append(BudgetEntry(date: moment, snapshot: snapshot))
            }
        }
        completion(Timeline(entries: entries, policy: .atEnd))
    }
}

// MARK: - The sky

/// The sky behind the moon. With the phone's dark appearance it is always night.
struct MoonSky: View {
    let hour: Int
    let dark: Bool
    enum Light { case night, dawn, day, dusk }
    static func light(hour: Int, dark: Bool) -> Light {
        if dark || hour >= 20 || hour < 5 { return .night }
        if hour < 8 { return .dawn }
        return hour < 17 ? .day : .dusk
    }
    /// What is written on it.
    static func ink(hour: Int, dark: Bool) -> Color {
        switch light(hour: hour, dark: dark) {
        case .day, .dawn: return Color(red: 13 / 255, green: 22 / 255, blue: 80 / 255)
        case .night, .dusk: return .white
        }
    }
    private var colors: [Color] {
        switch Self.light(hour: hour, dark: dark) {
        case .night: return [Color(red: 34 / 255, green: 62 / 255, blue: 158 / 255), Color(red: 14 / 255, green: 29 / 255, blue: 100 / 255), Color(red: 6 / 255, green: 13 / 255, blue: 54 / 255)]
        case .dawn: return [Color(red: 156 / 255, green: 184 / 255, blue: 238 / 255), Color(red: 236 / 255, green: 203 / 255, blue: 224 / 255), Color(red: 1, green: 227 / 255, blue: 188 / 255)]
        case .day: return [Color(red: 164 / 255, green: 203 / 255, blue: 247 / 255), Color(red: 205 / 255, green: 227 / 255, blue: 251 / 255), Color(red: 238 / 255, green: 245 / 255, blue: 1)]
        case .dusk: return [Color(red: 70 / 255, green: 73 / 255, blue: 158 / 255), Color(red: 150 / 255, green: 98 / 255, blue: 172 / 255), Color(red: 232 / 255, green: 144 / 255, blue: 148 / 255)]
        }
    }
    var body: some View {
        ZStack {
            LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom)
            if Self.light(hour: hour, dark: dark) == .night {
                Canvas { context, size in
                    for index in 0..<26 {
                        let x: Double = (Double(index) * 137.5).truncatingRemainder(dividingBy: Double(max(1, size.width)))
                        let y: Double = (Double(index) * 61.7).truncatingRemainder(dividingBy: Double(max(1, size.height)))
                        let radius: Double = 0.5 + Double(index % 4) * 0.25
                        context.fill(Path(ellipseIn: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)),
                                     with: .color(Color.white.opacity(0.25 + 0.12 * Double(index % 4))))
                    }
                }
            }
        }
    }
}

// MARK: - The moon, standing still

private struct StillMoon: View {
    let mood: MoonMood
    /// The width of its box, as `MoonFriend` counts it.
    let size: CGFloat
    var glows = true
    var body: some View {
        let k: CGFloat = size / 832
        let gold = Color(red: 1, green: 222 / 255, blue: 130 / 255)
        ZStack(alignment: .topLeading) {
            if glows {
                Circle()
                    .fill(RadialGradient(colors: [gold.opacity(0.5), gold.opacity(0.42), gold.opacity(0)], center: .center, startRadius: 0, endRadius: size * 0.6))
                    .frame(width: size * 1.2, height: size * 1.2)
                    .offset(x: -size * 0.1, y: -size * 0.09)
            }
            ZStack {
                Image("Moon").resizable().interpolation(.high)
                MoonFace(pose: .of(mood), scale: MoonFace.scale(for: size))
            }
            .frame(width: 732 * k, height: 730 * k)
            .rotationEffect(.degrees(MoonPose.of(mood).tilt), anchor: UnitPoint(x: 0.5, y: 420 / 730))
            .offset(x: 50 * k, y: 70 * k)
            GoldStar().frame(width: 156 * k, height: 176 * k).position(x: 565 * k, y: 284 * k)
        }
        .frame(width: size, height: size * 830 / 832, alignment: .topLeading)
        .accessibilityHidden(true)
    }
}

// MARK: - The widget

struct MoonWidgetView: View {
    @Environment(\.widgetFamily) private var placed
    @Environment(\.widgetRenderingMode) private var rendering
    @Environment(\.colorScheme) private var scheme
    let entry: BudgetEntry
    /// Set only to look at a size outside the Home Screen.
    var size: WidgetFamily?
    init(entry: BudgetEntry, size: WidgetFamily? = nil) { self.entry = entry; self.size = size }
    private var family: WidgetFamily { size ?? placed }
    private var moment: MoonMoment { MoonMoment(snapshot: entry.snapshot, date: entry.date) }
    private var coloured: Bool { rendering == .fullColor }
    private var ink: Color { coloured ? MoonSky.ink(hour: moment.hour, dark: scheme == .dark) : .white }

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

    private var small: some View {
        ZStack(alignment: .topLeading) {
            GeometryReader { space in
                moon(space.size.height * 0.84)
                    .frame(width: space.size.width, height: space.size.height, alignment: .bottomTrailing)
                    .offset(x: 6, y: 8)
            }
            count(30, stacked: true)
        }
        .padding(14)
        .foregroundStyle(ink)
        // A small widget has one tap target.
        .widgetURL(moonURL)
        .containerBackground(for: .widget) { MoonSky(hour: moment.hour, dark: scheme == .dark) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(moment.title + ". " + moment.words)
    }

    private var medium: some View {
        HStack(spacing: 12) {
            GeometryReader { space in
                moon(min(space.size.width, space.size.height * 1.02))
                    .frame(width: space.size.width, height: space.size.height)
            }
            .frame(maxWidth: 124)
            VStack(alignment: .leading, spacing: 3) {
                count(28, stacked: false)
                Text(moment.words).font(.footnote.weight(.medium)).opacity(0.86)
                    .lineLimit(2).minimumScaleFactor(0.8)
                Spacer(minLength: 4)
                if moment.asks { answers } else if let week = moment.week { stars(week) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.leading, 12).padding(.trailing, 16).padding(.vertical, 15)
        .foregroundStyle(ink)
        .widgetURL(moonURL)
        .containerBackground(for: .widget) { MoonSky(hour: moment.hour, dark: scheme == .dark) }
    }

    /// The moon in its own colours, also on a tinted or a clear Home Screen, where everything drawn turns white.
    @ViewBuilder private func moon(_ size: CGFloat) -> some View {
        if #available(iOS 18.0, *), !coloured, let picture = Self.picture(mood: moment.mood, size: size) {
            picture.resizable().widgetAccentedRenderingMode(.fullColor)
                .frame(width: size, height: size * 830 / 832)
                .accessibilityHidden(true)
        } else {
            StillMoon(mood: moment.mood, size: size)
        }
    }
    @MainActor private static func picture(mood: MoonMood, size: CGFloat) -> Image? {
        guard size > 4 else { return nil }
        let renderer = ImageRenderer(content: StillMoon(mood: mood, size: size, glows: false))
        renderer.scale = 3
        return renderer.uiImage.map { Image(uiImage: $0) }
    }

    /// The day's star, lit or waiting, with the days in a row.
    @ViewBuilder private func count(_ size: CGFloat, stacked: Bool) -> some View {
        if let run = moment.run, run > 0 {
            let words = Text(moment.inARow).font(stacked ? .caption.weight(.medium) : .subheadline.weight(.semibold))
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .center, spacing: 6) {
                    mark(moment.written ? .written : .open, width: size * 0.66)
                    Text(String(run)).font(.system(size: size, weight: .bold)).monospacedDigit()
                        .contentTransition(.numericText(value: Double(run)))
                        .lineLimit(1).minimumScaleFactor(0.6)
                    if !stacked { words.lineLimit(1).minimumScaleFactor(0.7).padding(.top, 2) }
                }
                if stacked { words.opacity(0.86).lineLimit(2).frame(maxWidth: 74, alignment: .leading) }
            }
        } else {
            Text(moment.title).font(stacked ? .subheadline.weight(.bold) : .headline)
                .lineLimit(stacked ? 3 : 1).minimumScaleFactor(0.7)
                .frame(maxWidth: stacked ? 92 : .infinity, alignment: .leading)
        }
    }

    /// The two answers to the day's question; both open the app.
    private var answers: some View {
        HStack(spacing: 7) {
            Link(destination: quickAddURL) {
                pill { Image(systemName: "plus").font(.caption.weight(.bold)); Text(moment.addIt) }
                    .background(ink.opacity(0.14), in: Capsule())
            }
            Link(destination: quietURL) {
                pill { Text(moment.nothingToday) }
                    .foregroundStyle(coloured ? Color(red: 74 / 255, green: 46 / 255, blue: 0) : ink)
                    .background { if coloured { Capsule().fill(StarGold.fill) } else { Capsule().fill(ink.opacity(0.24)) } }
            }
        }
    }
    private func pill<Words: View>(@ViewBuilder _ words: () -> Words) -> some View {
        HStack(spacing: 4) { words() }
            .font(.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: 34)
    }

    private func stars(_ week: [DayStar]) -> some View {
        let letters: [String] = moment.letters
        let place: Int = moment.place
        return HStack(spacing: 0) {
            ForEach(0..<7, id: \.self) { index in
                VStack(spacing: 3) {
                    Text(letters[index]).font(.system(size: 10, weight: .semibold)).opacity(index == place ? 1 : 0.62)
                    mark(week[index], width: 19)
                        .background(alignment: .center) {
                            // The thread to the next day, when both are written down.
                            if index < 6, week[index].earned, week[index + 1].earned {
                                GeometryReader { space in
                                    Capsule().fill(StarGold.deep.opacity(0.75)).frame(width: 26, height: 2.4)
                                        .offset(x: space.size.width / 2, y: space.size.height / 2 - 1.2)
                                }
                            }
                        }
                }
                .frame(maxWidth: .infinity)
            }
        }
        .accessibilityHidden(true)
    }
    @ViewBuilder private func mark(_ state: DayStar, width: CGFloat) -> some View {
        Group {
            if state.earned {
                GoldStar()
            } else if state == .open {
                StarShape().fill(StarGold.pale.opacity(0.35)).overlay { StarShape().stroke(StarGold.edge, lineWidth: max(1.2, width * 0.07)) }
            } else {
                StarShape().fill(ink.opacity(0.18))
            }
        }
        .frame(width: width, height: width * 1.13)
        .widgetAccentable()
        .accessibilityHidden(true)
    }

    // MARK: On the Lock Screen

    private var circular: some View {
        ZStack {
            AccessoryWidgetBackground()
            VStack(spacing: 0) {
                lockStar(moment.written, width: 17)
                Text(String(moment.run ?? 0)).font(.system(.headline, weight: .bold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
            }
            .padding(6)
        }
        .widgetURL(moonURL)
        .containerBackground(Color.clear, for: .widget)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(moment.title)
    }
    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(moment.title).font(.headline).lineLimit(1).minimumScaleFactor(0.7)
            if let week = moment.week {
                HStack(spacing: 4) {
                    ForEach(0..<7, id: \.self) { index in lockStar(week[index].earned, width: 15, faint: index != moment.place) }
                }
            }
            Text(moment.words).font(.caption2).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .widgetURL(moonURL)
        .containerBackground(Color.clear, for: .widget)
    }
    /// One colour is all there is on the Lock Screen: a lit star is filled.
    @ViewBuilder private func lockStar(_ lit: Bool, width: CGFloat, faint: Bool = false) -> some View {
        Group {
            if lit { StarShape().fill(Color.primary) }
            else { StarShape().stroke(Color.primary, lineWidth: 1.3).opacity(faint ? 0.4 : 1) }
        }
        .frame(width: width, height: width * 1.13)
        .widgetAccentable()
        .accessibilityHidden(true)
    }
    private var inline: some View {
        Label(moment.title, systemImage: moment.written ? "star.fill" : "star")
            .containerBackground(Color.clear, for: .widget)
    }
}

struct MoonWidget: Widget {
    var body: some WidgetConfiguration {
        let language: String = SharedStore.read()?.language ?? MoonMoment.deviceLanguage
        return StaticConfiguration(kind: "YueJiMoon", provider: MoonProvider()) { entry in
            MoonWidgetView(entry: entry)
        }
        .configurationDisplayName(MoonMoment.say("月亮和星星", "Moon and stars", "Bulan dan bintang", language))
        .description(MoonMoment.say("月亮陪你过一天，旁边是连续记账的天数。中号可以直接回答今天有没有花钱。",
                                    "Your moon through the day, with your days in a row. The medium size can answer the day's question.",
                                    "Bulan anda sepanjang hari, bersama hari berturut-turut. Saiz sederhana boleh menjawab soalan hari ini.", language))
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline])
        // The sky reaches the edges and the page inside keeps its own.
        .contentMarginsDisabled()
    }
}
