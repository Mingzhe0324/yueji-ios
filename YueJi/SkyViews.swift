import SwiftUI

// MARK: - Its clock

/// Keeps time for the sky: when today's scene came in, when the moon stirred it, and the flourish in front of the page. The
/// scenes themselves follow the phone's clock, so all five tabs stand under the same sky.
@MainActor final class SkyStage: ObservableObject {
    static let shared = SkyStage()
    /// How long a sky takes to come in.
    nonisolated static let arriving: Double = 2
    /// How long it goes on swaying after the moon was touched.
    nonisolated static let stirring: Double = 2.4
    /// Away for longer than this, the app is met by a sky that comes in again.
    nonisolated static let away: Double = 600
    private static let greetedKey = "sky.greeted.v1"

    /// What crosses the page, and from where.
    struct Show: Equatable {
        enum Act: Equatable { case scene(SkyScene), festival(Festival) }
        let act: Act
        let from: CGPoint
        let began: Date
    }
    @Published private(set) var show: Show?
    private var ending: Task<Void, Never>?
    private var arrival: Date?
    private var stirred: Date?
    private var left: Date?
    private var known: (choice: String, day: Date, scene: SkyScene)?

    /// 0 to 1 over so many seconds.
    nonisolated static func part(_ passed: Double, of seconds: Double) -> Double { min(1, max(0, passed / seconds)) }
    /// Strong at the touch, then fading.
    nonisolated static func stir(_ passed: Double) -> Double {
        guard passed >= 0, passed < stirring else { return 0 }
        let rest: Double = 1 - passed / stirring
        return min(1, passed / 0.18) * rest * rest
    }

    /// The first page is there: the sky comes in, just after the opening has begun to give way.
    func begin() { if arrival == nil { arrival = Date().addingTimeInterval(0.55) } }
    /// Another scene, or the same one once more.
    func arrive() { arrival = Date() }
    func leave() { left = Date() }
    func comeBack() {
        if let left, Date().timeIntervalSince(left) > Self.away { arrive() }
        left = nil
    }
    /// The date's scene, worked out once a day.
    func scene(on date: Date, choice: String) -> SkyScene {
        let day: Date = Calendar.app.startOfDay(for: date)
        if let known, known.choice == choice, known.day == day { return known.scene }
        let scene: SkyScene = SkyScene.showing(on: date, choice: choice)
        if let known, known.scene != scene { arrive() }
        known = (choice: choice, day: day, scene: scene)
        return scene
    }
    /// `resting` is the moment to show where nothing may move.
    func moment(at date: Date, resting: Double?, dark: Bool, size: CGSize) -> SkyMoment {
        var moment = SkyMoment(time: resting ?? date.timeIntervalSinceReferenceDate, dark: dark,
                               width: Double(size.width), height: Double(size.height), top: Self.clock)
        guard resting == nil else { return moment }
        moment.come = arrival.map { Self.part(date.timeIntervalSince($0), of: Self.arriving) } ?? 0
        moment.stir = stirred.map { Self.stir(date.timeIntervalSince($0)) } ?? 0
        return moment
    }
    /// How far down a page's bar begins: under the clock, or under the island.
    private static var clock: Double {
        if let measured { return measured }
        let window: UIWindow? = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows).first { $0.safeAreaInsets.top > 0 }
        guard let window else { return 59 }
        let top = Double(window.safeAreaInsets.top)
        measured = top
        return top
    }
    private static var measured: Double?

    /// The moon was touched: the sky sways, and a flourish of the day's things crosses the page from there.
    @discardableResult func play(from place: CGRect?) -> Bool {
        guard show == nil, ElegantMotion.enabled, UserDefaults.standard.isOn("playfulAnimations"), !UIAccessibility.isReduceMotionEnabled, !ProcessInfo.processInfo.isLowPowerModeEnabled else { return false }
        let act: Show.Act
        if let festival = Festival.now { act = .festival(festival) }
        else if let scene = SkyScene.now { act = .scene(scene) }
        else { return false }
        let now = Date()
        stirred = now
        let from: CGPoint = place.map { CGPoint(x: $0.midX, y: $0.midY) } ?? CGPoint(x: 326, y: 260)
        show = Show(act: act, from: from, began: now)
        FeedbackSounds.shared.play(.breeze)
        FeedbackHaptics.play(.breeze)
        ending?.cancel()
        ending = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(SkyShow.seconds + 0.25))
            guard !Task.isCancelled else { return }
            self?.show = nil
        }
        return true
    }
    /// Once a day the sky says hello by itself.
    var owesGreeting: Bool { UserDefaults.standard.integer(forKey: Self.greetedKey) != DayNumber.of(Date()) }
    func greet(from place: CGRect?) {
        UserDefaults.standard.set(DayNumber.of(Date()), forKey: Self.greetedKey)
        play(from: place)
    }
}

extension UserDefaults {
    /// A switch that is on until somebody turns it off. Unlike reading it as a `Bool`, this understands the "NO" of a
    /// launch argument too.
    func isOn(_ key: String) -> Bool { object(forKey: key) == nil || bool(forKey: key) }
}

extension SkyStage.Show {
    /// `passed` is the seconds since it began.
    func paint(_ passed: Double, dark: Bool, size: CGSize, in context: GraphicsContext) {
        switch act {
        case .scene(let scene):
            SkyShow.paint(scene, passed, from: from, dark: dark, size: size, in: context)
        case .festival(let festival) where FestivalSky.drawn(festival):
            FestivalSky.show(festival, passed, from: from, dark: dark, size: size, in: context)
        case .festival(let festival):
            var c = context
            c.opacity = SkyInk.smooth(passed * 3) * SkyInk.smooth((SkyShow.seconds - passed) * 1.4)
            c.drawLayer { layer in
                for turn in 0..<2 { FestivalParticles.paint(festival.effect, time: 40 + Double(turn) * 37 + passed * 7, dark: dark, in: layer, size: size) }
            }
        }
    }
}

extension SkyScene {
    static var enabled: Bool { UserDefaults.standard.isOn(settingKey) }
    /// The one in the sky at this moment, if any; a festival has its own.
    @MainActor static var now: SkyScene? {
        guard enabled, Festival.now == nil else { return nil }
        return SkyStage.shared.scene(on: Date(), choice: UserDefaults.standard.string(forKey: choiceKey) ?? "")
    }
    /// When it comes by itself.
    var when: String {
        switch self {
        case .kites: return tr("每逢周日", "Sundays", "Setiap Ahad")
        case .planes: return tr("每逢周一", "Mondays", "Setiap Isnin")
        case .seeds: return tr("每逢周二", "Tuesdays", "Setiap Selasa")
        case .bubbles: return tr("每逢周三", "Wednesdays", "Setiap Rabu")
        case .butterflies: return tr("每逢周四", "Thursdays", "Setiap Khamis")
        case .blossoms: return tr("每逢周五", "Fridays", "Setiap Jumaat")
        case .balloons: return tr("每逢周六", "Saturdays", "Setiap Sabtu")
        case .lanterns: return tr("月圆之夜", "Full moon", "Bulan penuh")
        }
    }
}

extension MoonFact {
    /// What is in the sky today, and the festival it is looking forward to.
    @MainActor static func sky(on date: Date, dark: Bool) -> [MoonFact] {
        var facts: [MoonFact] = []
        if let festival = Festival.now {
            facts.append(MoonFact(words: festival.countdown(from: date) + tr("！", "!", "!"), mood: .cheer))
        } else if let scene = SkyScene.now {
            facts.append(MoonFact(words: scene.words(dark: dark), mood: .cheer))
        }
        if Festival.themed, let next = Festival.next(after: date), next != Festival.now {
            facts.append(MoonFact(words: next.countdown(from: date) + tr("！", "!", "!"), mood: .cheer))
        }
        return facts
    }
}

extension Festival {
    @MainActor private static var coming: (day: Int, festival: Festival?)?
    /// The nearest festival still to come within three weeks. Worked out once a day.
    @MainActor static func next(after date: Date) -> Festival? {
        let day: Int = DayNumber.of(date)
        if let coming, coming.day == day { return coming.festival }
        let near: [(festival: Festival, days: Int)] = allCases.compactMap { festival in
            guard let days = festival.daysAway(from: date), (1...21).contains(days) else { return nil }
            return (festival: festival, days: days)
        }
        let first: Festival? = near.min { $0.days < $1.days }?.festival
        coming = (day: day, festival: first)
        return first
    }
}

// MARK: - Behind the pages

/// The day's scene behind a tab's words and cards. It takes no touches and moves only on the tab in view; after a minute
/// it draws itself less often. A still picture with Reduce Motion, Low Power Mode or Animations off, and nothing at all
/// with Reduce Transparency or Increase Contrast, or while a festival has the sky.
struct SkySceneLayer: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase
    @Environment(\.ambientActive) private var active
    @AppStorage(SkyScene.settingKey) private var skies = true
    @AppStorage(SkyScene.choiceKey) private var choice = ""
    @AppStorage(Festival.settingKey) private var festivals = true
    @AppStorage(Festival.previewKey) private var festivalPreview = ""
    /// Nothing has happened for a while.
    @State private var calm = false
    private var festival: Festival? { festivals ? Festival.showing(on: Date(), preview: festivalPreview) : nil }
    private var shows: Bool {
        guard contrast != .increased, !reduceTransparency else { return false }
        // A festival has the sky to itself, drawn here or as particles.
        if let festival { return FestivalSky.drawn(festival) }
        return skies
    }
    private var still: Bool { reduceMotion || ProcessInfo.processInfo.isLowPowerModeEnabled || UserDefaults.standard.bool(forKey: "previewStill") }

    var body: some View {
        if shows {
            let dark: Bool = scheme == .dark
            let festival: Festival? = self.festival
            GeometryReader { space in
                TimelineView(.animation(minimumInterval: calm && festival == nil ? 1.0 / 15.0 : 1.0 / 30.0, paused: still || !active || phase != .active)) { clock in
                    let scene: SkyScene = SkyStage.shared.scene(on: clock.date, choice: choice)
                    let resting: Double? = still ? (festival == nil ? scene.still : FestivalSky.still) : nil
                    let moment: SkyMoment = SkyStage.shared.moment(at: clock.date, resting: resting, dark: dark, size: space.size)
                    Canvas(rendersAsynchronously: true) { context, _ in
                        if let festival { FestivalSky.paint(festival, moment, in: context) } else { SkyPainter.paint(scene, moment, in: context) }
                    }
                }
            }
            .ignoresSafeArea()
            .modifier(TiltDepth(points: 7))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .onAppear { SkyStage.shared.begin() }
            .onChange(of: phase) { _, now in
                guard active else { return }
                if now == .background { SkyStage.shared.leave() } else if now == .active { SkyStage.shared.comeBack() }
            }
            .task(id: Awake(active: active, front: phase == .active)) {
                calm = false
                guard active, phase == .active else { return }
                do { try await Task.sleep(for: .seconds(60)) } catch { return }
                calm = true
            }
        }
    }
    private struct Awake: Equatable { let active: Bool; let front: Bool }
}

/// The flourish over whatever page is open.
struct SkyShowLayer: View {
    @ObservedObject private var stage = SkyStage.shared
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let held: Double = UserDefaults.standard.double(forKey: "previewShow")
        if held > 0 {
            let dark: Bool = scheme == .dark
            Canvas { context, size in
                if let festival = Festival.now { FestivalSky.show(festival, held, from: CGPoint(x: 326, y: 262), dark: dark, size: size, in: context) }
                else if let scene = SkyScene.now { SkyShow.paint(scene, held, from: CGPoint(x: 326, y: 262), dark: dark, size: size, in: context) }
            }
            .ignoresSafeArea().allowsHitTesting(false)
        } else if let show = stage.show {
            let dark: Bool = scheme == .dark
            TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { clock in
                let passed: Double = clock.date.timeIntervalSince(show.began)
                Canvas(rendersAsynchronously: true) { context, size in show.paint(passed, dark: dark, size: size, in: context) }
            }
            .id(show.began)
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}

// MARK: - Choosing one

/// What a sky can be dressed with.
enum SkyLook: Hashable {
    case scene(SkyScene), festival(Festival), plain
}

/// The sky's own page: today's sky to play with, one to keep if a favourite should stay, and the festivals.
struct SkyPageView: View {
    @Environment(\.locale) private var uiLocale
    @Environment(\.dynamicTypeSize) private var typeSize
    @AppStorage(SkyScene.settingKey) private var skies = true
    @AppStorage(SkyScene.choiceKey) private var choice = ""
    @AppStorage(Festival.settingKey) private var festivals = true
    @AppStorage(Festival.previewKey) private var festivalPreview = ""
    /// The one just chosen, seen at once even where a festival has the sky today.
    @State private var tried: SkyLook?
    @State private var plays = 0
    @Namespace private var glide
    @Environment(\.yuejiReduceMotion) private var reduceMotion

    /// What Settings says beside the row that leads here.
    static func summary(skies: Bool, choice: String, festivals: Bool, preview: String) -> String {
        if festivals, let festival = Festival(rawValue: preview) { return festival.title }
        guard skies else { return tr("关闭", "Off", "Mati") }
        return SkyScene(rawValue: choice)?.title ?? tr("每天不同", "Changes every day", "Berubah setiap hari")
    }
    private var look: SkyLook {
        if let tried { return tried }
        if festivals, let festival = Festival.showing(on: Date(), preview: festivalPreview) { return .festival(festival) }
        return skies ? .scene(SkyScene.showing(on: Date(), choice: choice)) : .plain
    }
    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 8, alignment: .top), count: typeSize.isAccessibilitySize ? 2 : 3)
    }

    var body: some View {
        let _ = uiLocale.identifier
        List {
            Section {
                SkyCard(look: look, plays: plays)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
            } footer: {
                Text(tr("点一下月亮，天空就会动起来。在概览也可以。", "Tap the moon to stir the sky, here or on the Overview.", "Ketik bulan untuk menggerakkan langit, di sini atau di Ringkasan."))
            }
            Section {
                Toggle(tr("每天都有风景", "Something in the sky every day", "Ada sesuatu di langit setiap hari"), isOn: $skies)
                    .accessibilityIdentifier("sky.on")
                if skies {
                    LazyVGrid(columns: columns, spacing: 16) {
                        tile(nil)
                        ForEach(SkyScene.allCases) { tile($0) }
                    }
                    .padding(.vertical, 8)
                }
            } footer: {
                Text(tr("一周七天各有一片天空，月圆之夜升起天灯。选中一个，就每天都是它。", "Each day of the week has a sky of its own, and lanterns rise at the full moon. Choose one to keep it every day.", "Setiap hari dalam seminggu ada langitnya sendiri, dan tanglung naik ketika bulan penuh. Pilih satu untuk mengekalkannya setiap hari."))
            }
            Section {
                Toggle(tr("节日主题", "Festival themes", "Tema perayaan"), isOn: $festivals)
                    .accessibilityIdentifier("settings.festivalThemes")
                if festivals {
                    Picker(tr("试试某个节日", "Try a festival", "Cuba satu perayaan"), selection: $festivalPreview) {
                        Text(tr("按日期", "By the date", "Ikut tarikh")).tag("")
                        ForEach(Festival.allCases) { festival in
                            Text(festival.emoji + " " + festival.title).tag(festival.rawValue)
                        }
                    }
                    .accessibilityIdentifier("settings.festivalPreview")
                }
            } footer: {
                Text(tr("农历新年、开斋节、屠妖节等节日来临时，天空和问候会换上节日的样子。选中一个节日，就一直是它，直到改回“按日期”。", "For Chinese New Year, Raya, Deepavali and other festivals, the sky and the greeting dress up. A festival you try stays until you set it back to By the date.", "Untuk Tahun Baru Cina, Raya, Deepavali dan perayaan lain, langit dan ucapan berhias. Perayaan yang anda cuba kekal sehingga anda menetapkannya semula kepada Ikut tarikh."))
            }
        }
        .yuejiListSurface()
        .navigationTitle(tr("天空与节日", "Sky & festivals", "Langit & perayaan"))
        .onChange(of: skies) { _, on in tried = on ? nil : .plain }
        .onChange(of: festivalPreview) { _, name in
            tried = Festival(rawValue: name).map { SkyLook.festival($0) }
            plays += 1
        }
        .onChange(of: festivals) { _, _ in tried = nil }
        .animation(reduceMotion ? nil : YueJiMotion.standard, value: skies)
        .animation(reduceMotion ? nil : YueJiMotion.standard, value: festivals)
    }

    /// One sky to keep; nil is a new one every day.
    private func tile(_ scene: SkyScene?) -> some View {
        let on: Bool = choice == (scene?.rawValue ?? "")
        let title: String = scene?.title ?? tr("每天不同", "Changes every day", "Berubah setiap hari")
        return Button {
            withAnimation(reduceMotion ? nil : YueJiMotion.press) { choice = scene?.rawValue ?? "" }
            tried = .scene(SkyScene.showing(on: Date(), choice: scene?.rawValue ?? ""))
            plays += 1
        } label: {
            VStack(spacing: 6) {
                SkyPicture(scene: scene)
                    .frame(height: 76)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .padding(4)
                    .overlay {
                        if on {
                            RoundedRectangle(cornerRadius: 20, style: .continuous)
                                .strokeBorder(IslandTheme.accent, lineWidth: 2.5)
                                .matchedGeometryEffect(id: "ring", in: glide)
                        }
                    }
                VStack(spacing: 1) {
                    Text(title)
                        .font(.footnote.weight(on ? .semibold : .medium))
                        .foregroundStyle(on ? Color.primary : Color.secondary)
                        .multilineTextAlignment(.center)
                        .lineLimit(2).minimumScaleFactor(0.8)
                    if let scene { Text(scene.when).font(.caption2).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8) }
                }
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title + (scene.map { ", " + $0.when } ?? ""))
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("sky.choice." + (scene?.rawValue ?? "daily"))
    }
}

/// A sky with the moon in it, as it looks over the Overview. Tapping it stirs it.
private struct SkyCard: View {
    let look: SkyLook
    /// Goes up when something was chosen, which plays its flourish.
    let plays: Int
    @Environment(\.colorScheme) private var scheme
    @Environment(\.scenePhase) private var phase
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var arrival = Date()
    @State private var began: Date?
    @State private var hops = 0
    private static let height: CGFloat = 232
    private var still: Bool { reduceMotion || ProcessInfo.processInfo.isLowPowerModeEnabled || UserDefaults.standard.bool(forKey: "previewStill") }

    var body: some View {
        let dark: Bool = scheme == .dark
        GeometryReader { space in
            let size: CGSize = space.size
            let moon = CGPoint(x: size.width * 0.812, y: 170)
            ZStack(alignment: .topLeading) {
                LivingSky(colors: colors, strength: dark ? 0.62 : 0.42, stars: dark, moving: !still && phase == .active)
                TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: still || phase != .active)) { clock in
                    canvas(clock.date, dark: dark, size: size) { moment, context in
                        switch look {
                        case .scene(let scene): SkyPainter.paint(scene, moment, in: context)
                        case .festival(let festival): FestivalSky.paint(festival, moment, in: context)
                        case .plain: break
                        }
                    }
                }
                words
                    .padding(18)
                    .frame(maxWidth: size.width * 0.62, alignment: .leading)
                MoonFriend(mood: .cheer, size: 92, hops: hops, high: 0.7)
                    .frame(width: 100, height: 100)
                    .position(moon)
                    .accessibilityHidden(true)
                if case .festival(let festival) = look, !still, !FestivalSky.drawn(festival) { FestivalParticles(effect: festival.effect) }
                if let began, !still {
                    TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { clock in
                        let passed: Double = clock.date.timeIntervalSince(began)
                        Canvas(rendersAsynchronously: true) { context, size in
                            switch look {
                            case .scene(let scene): SkyShow.paint(scene, passed, from: moon, dark: dark, size: size, in: context)
                            case .festival(let festival): FestivalSky.show(festival, passed, from: moon, dark: dark, size: size, in: context)
                            case .plain: break
                            }
                        }
                    }
                    .id(began)
                    .allowsHitTesting(false)
                }
            }
        }
        .frame(height: typeSize.isAccessibilitySize ? Self.height + 90 : Self.height)
        .background(IslandTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: YueJiShape.card, style: .continuous))
        .contentShape(Rectangle())
        .onTapGesture {
            Feedback.play(.moon)
            stir()
        }
        .onChange(of: look) { _, _ in arrival = Date() }
        .onChange(of: plays) { _, _ in
            FeedbackHaptics.selection()
            arrival = Date()
            stir()
        }
        .task(id: began) {
            guard began != nil else { return }
            do { try await Task.sleep(for: .seconds(SkyShow.seconds + 0.25)) } catch { return }
            began = nil
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("sky.card")
    }
    private func stir() {
        hops += 1
        if began == nil { began = Date() }
    }
    private func canvas(_ date: Date, dark: Bool, size: CGSize, draw: @escaping (SkyMoment, GraphicsContext) -> Void) -> some View {
        var moment = SkyMoment(time: still ? resting : date.timeIntervalSinceReferenceDate, dark: dark, width: Double(size.width), height: Double(size.height), top: 2)
        if !still {
            moment.come = SkyStage.part(date.timeIntervalSince(arrival), of: SkyStage.arriving)
            moment.stir = began.map { SkyStage.stir(date.timeIntervalSince($0)) } ?? 0
        }
        let now: SkyMoment = moment
        return Canvas(rendersAsynchronously: true) { context, _ in draw(now, context) }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
    private var resting: Double {
        if case .scene(let scene) = look { return scene.still }
        return FestivalSky.still
    }
    private var colors: [Color] {
        if case .festival(let festival) = look { return festival.palette }
        let parts = Calendar.app.dateComponents([.hour, .minute], from: Date())
        let hour: Double = Double(parts.hour ?? 12) + Double(parts.minute ?? 0) / 60
        return (0..<3).map { layer in
            let tone: (Double, Double, Double) = DaylightPalette.rgb(hour: hour, tab: 0, layer: layer)
            return Color(red: tone.0, green: tone.1, blue: tone.2)
        }
    }
    @ViewBuilder private var words: some View {
        VStack(alignment: .leading, spacing: 3) {
            switch look {
            case .scene(let scene):
                Text(scene.title).font(.title2.weight(.bold))
                Text(scene.when).font(.subheadline).foregroundStyle(.secondary)
            case .festival(let festival):
                Text(festival.title).font(.title2.weight(.bold))
                Text(festival.greeting).font(.subheadline).foregroundStyle(.secondary)
            case .plain:
                Text(tr("只有天光", "Only its light", "Cahaya langit sahaja")).font(.title2.weight(.bold))
                Text(tr("随时间变化", "It follows the time of day", "Mengikut waktu")).font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .contentTransition(.opacity)
        .animation(reduceMotion ? nil : YueJiMotion.standard, value: look)
    }
}

/// A small still picture of a sky; nil has a little of all of them around the moon.
struct SkyPicture: View {
    let scene: SkyScene?
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let dark: Bool = scheme == .dark
        let top: StoryTone = dark ? StoryTone(38, 40, 104) : StoryTone(176, 208, 250), foot: StoryTone = dark ? StoryTone(74, 48, 120) : StoryTone(232, 226, 252)
        ZStack {
            LinearGradient(colors: [top.color(), foot.color()], startPoint: .top, endPoint: .bottom)
            Canvas { context, size in SkyPicture.paint(scene, dark: dark, size: size, in: context) }
            if scene == nil {
                Image("MoonFriend/medium").resizable().scaledToFit().frame(width: 38, height: 38).accessibilityHidden(true)
            }
        }
    }
    /// One or two of its things, large, in a box measured as 100 points high.
    static func paint(_ scene: SkyScene?, dark: Bool, size: CGSize, in context: GraphicsContext) {
        let unit: Double = Double(size.height) / 100
        let c: GraphicsContext = SkyInk.place(context, Double(size.width) / 2, Double(size.height) / 2, scale: unit)
        func put(_ x: Double, _ y: Double, _ scale: Double, _ turn: Double = 0) -> GraphicsContext { SkyInk.place(c, x, y, scale: scale, turn: turn) }
        SkyArt.cloud(put(-34, 34, 90), strength: 0.8, dark: dark)
        SkyArt.cloud(put(44, 44, 80), strength: 0.8, dark: dark)
        switch scene {
        case .planes:
            for step in 1..<9 {
                let q: Double = Double(step) / 9
                StoryBrush.dot(c, -18 - 44 * q, 14 + 22 * q * q, 1.5, dark ? .pale : StoryTone(104, 140, 226), 0.8 * (1 - q))
            }
            SkyArt.plane(put(6, 0, 0.62), along: SIMD3(1, 0.42, 0.5), bank: -0.5, gold: false, dark: dark)
        case .seeds:
            SkyArt.seed(put(8, 4, 0.72, 0.34), time: 0, seed: 1, dark: dark)
            SkyArt.seed(put(-34, -8, 0.38, 0.1), time: 0, seed: 2, dark: dark)
        case .bubbles:
            SkyArt.bubble(put(6, 2, 27), radius: 27, turn: 0.6, dark: dark)
            SkyArt.bubble(put(-32, -20, 11), radius: 11, turn: 2, dark: dark)
            SkyArt.bubble(put(-28, 24, 7), radius: 7, turn: 4, dark: dark)
        case .butterflies:
            if dark {
                let lights: [(Double, Double, Double)] = [(0, 0, 20), (-34, -16, 14), (30, -22, 13), (-22, 24, 12), (36, 20, 15)]
                for one in lights { SkyArt.firefly(c, one.0, one.1, one.2, 1) }
            } else {
                SkyArt.butterfly(put(8, 4, 0.66, 0.24), 0, open: 0.95)
                SkyArt.butterfly(put(-38, -20, 0.28, -0.3), 1, open: 0.7)
            }
        case .blossoms:
            SkyArt.blossom(put(4, 0, 1.35, 0.2), dark: dark)
            SkyArt.petal(put(-40, -18, 0.8, 0.9), flip: 0.8, dark: dark)
            SkyArt.petal(put(44, 26, 0.8, 2.4), flip: 0.6, dark: dark)
        case .balloons:
            SkyArt.balloon(put(6, 2, 0.8), 0, spin: 0.02, burn: 0.7, dark: dark)
            SkyArt.balloon(put(-40, -8, 0.36), 1, spin: 0.1, burn: 0.7, dark: dark)
        case .kites:
            SkyArt.kite(put(0, 1, 0.7, 0.12), 0, time: 1, seed: 0, dark: dark)
        case .lanterns:
            SkyArt.lantern(put(6, 2, 1.7), flame: 1, dark: dark)
            SkyArt.lantern(put(-36, -14, 0.9), flame: 1, dark: dark)
            SkyArt.lantern(put(42, -20, 0.7), flame: 1, dark: dark)
        case nil:
            SkyArt.balloon(put(-44, -14, 0.4), 0, spin: 0.02, burn: 0.7, dark: dark)
            SkyArt.kite(put(44, -16, 0.36, 0.15), 1, time: 1, seed: 0, dark: dark, small: true)
            SkyArt.blossom(put(42, 28, 0.55, 0.4), dark: dark)
            SkyArt.bubble(put(-40, 30, 9), radius: 9, turn: 1, dark: dark)
        }
    }
}
