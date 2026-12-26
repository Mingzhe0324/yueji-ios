import SwiftUI

// MARK: - Its clock

/// Keeps time for the sky: when today's scene came in, when the moon stirred it, and the flourish around the moon. The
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

    /// What comes out from behind the moon.
    struct Show: Equatable {
        enum Act: Equatable { case scene(SkyScene), festival(Festival) }
        let act: Act
        let began: Date
    }
    @Published private(set) var show: Show?
    /// What the line under the Overview's title says, so that the sky leaves room for it.
    @Published private(set) var greeting = ""
    func greets(_ words: String) { if greeting != words { greeting = words } }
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
    /// Whether stars are out, worked out once a minute.
    func night(at date: Date) -> Bool {
        let minute: Int = Int(date.timeIntervalSinceReferenceDate / 60)
        if let dusk, dusk.minute == minute { return dusk.night }
        let parts = Calendar.autoupdatingCurrent.dateComponents([.hour, .minute], from: date)
        let night: Bool = DaylightPalette.isNight(hour: Double(parts.hour ?? 12) + Double(parts.minute ?? 0) / 60)
        dusk = (minute: minute, night: night)
        return night
    }
    private var dusk: (minute: Int, night: Bool)?
    /// `resting` is the moment to show where nothing may move.
    func moment(at date: Date, resting: Double?, dark: Bool, room: SkyRoom) -> SkyMoment {
        var moment = SkyMoment(time: resting ?? date.timeIntervalSinceReferenceDate, dark: dark, room: room)
        guard resting == nil else { return moment }
        moment.come = arrival.map { Self.part(date.timeIntervalSince($0), of: Self.arriving) } ?? 0
        moment.stir = stirred.map { Self.stir(date.timeIntervalSince($0)) } ?? 0
        return moment
    }
    /// How far down a page's bar begins: under the clock, or under the island.
    static var clock: Double {
        if let measured { return measured }
        let window: UIWindow? = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows).first { $0.safeAreaInsets.top > 0 }
        guard let window else { return 59 }
        let top = Double(window.safeAreaInsets.top)
        measured = top
        return top
    }
    private static var measured: Double?

    /// The moon was touched: the sky sways, and a flourish of the day's things comes out from behind it.
    @discardableResult func play() -> Bool {
        guard show == nil, ElegantMotion.enabled, UserDefaults.standard.isOn("playfulAnimations"), !UIAccessibility.isReduceMotionEnabled, !ProcessInfo.processInfo.isLowPowerModeEnabled else { return false }
        let act: Show.Act
        if let festival = Festival.now { act = .festival(festival) }
        else if let scene = SkyScene.now { act = .scene(scene) }
        else { return false }
        let now = Date()
        stirred = now
        show = Show(act: act, began: now)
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
    /// At a festival the sky says hello by itself, once a day. On an ordinary day nothing comes out unasked.
    var owesGreeting: Bool { Festival.now != nil && UserDefaults.standard.integer(forKey: Self.greetedKey) != DayNumber.of(Date()) }
    func greet() {
        UserDefaults.standard.set(DayNumber.of(Date()), forKey: Self.greetedKey)
        play()
    }
}

extension UserDefaults {
    /// A switch that is on until somebody turns it off. Unlike reading it as a `Bool`, this understands the "NO" of a
    /// launch argument too.
    func isOn(_ key: String) -> Bool { object(forKey: key) == nil || bool(forKey: key) }
}

extension SkyStage.Show {
    /// `passed` is the seconds since it began.
    func paint(_ passed: Double, _ moment: SkyMoment, in context: GraphicsContext) {
        switch act {
        case .scene(let scene): SkyShow.paint(scene, passed, moment, in: context)
        case .festival(let festival): FestivalSky.show(festival, passed, moment, in: context)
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
        case .calm: return tr("平时的样子", "The usual one", "Yang biasa")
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
    /// All of them, the one that is on or the next one first.
    static func byDate(from date: Date) -> [Festival] {
        let days: [(festival: Festival, away: Int)] = allCases.map { (festival: $0, away: $0.daysAway(from: date) ?? 999) }
        return days.sorted { $0.away < $1.away }.map { $0.festival }
    }
    /// The day it falls on next, with its weekday: "Fri, 1 Jan".
    func dateLabel(from date: Date) -> String? {
        guard let days = daysAway(from: date), let there = Calendar.app.date(byAdding: .day, value: days, to: date) else { return nil }
        return there.appFormatted(Date.FormatStyle().weekday(.abbreviated).day().month(.abbreviated))
    }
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

/// The day's scene in the free space of a tab's head (`SkyRoom`), behind everything the page says: the festival's when there
/// is one, stars by night, and the flourish when the moon is touched. It moves with the page and is gone once the head is.
/// It takes no touches and moves only on the tab in view; after a minute it draws itself less often. A still picture with
/// Reduce Motion, Low Power Mode or Animations off, and nothing at all with Reduce Transparency or Increase Contrast.
struct SkySceneLayer: View {
    let head: SkyHead
    let anchor: SkyAnchor
    @ObservedObject private var place: SkyAnchor.Place
    @ObservedObject private var stage = SkyStage.shared
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.scenePhase) private var phase
    @Environment(\.ambientActive) private var active
    @AppStorage(SkyScene.settingKey) private var skies = true
    @AppStorage(SkyScene.choiceKey) private var choice = ""
    @AppStorage(Festival.settingKey) private var festivals = true
    @AppStorage(Festival.previewKey) private var festivalPreview = ""
    @AppStorage("daylightBackgrounds") private var daylight = true
    /// Nothing has happened for a while.
    @State private var calm = false

    init(head: SkyHead, anchor: SkyAnchor) {
        self.head = head
        self.anchor = anchor
        _place = ObservedObject(wrappedValue: anchor.place)
    }
    private var festival: Festival? { festivals ? Festival.showing(on: Date(), preview: festivalPreview) : nil }
    private var still: Bool { reduceMotion || ProcessInfo.processInfo.isLowPowerModeEnabled || UserDefaults.standard.bool(forKey: "previewStill") }
    /// Earlier systems can't say how far a page is scrolled, and a sky that stays while the words move would lie under them.
    private var follows: Bool {
        if #available(iOS 18.0, *) { return true }
        return false
    }
    private var pace: Double {
        if active && stage.show != nil { return 1.0 / 60.0 }
        return calm && festival == nil ? 1.0 / 15.0 : 1.0 / 30.0
    }

    var body: some View {
        if follows, contrast != .increased, !reduceTransparency {
            GeometryReader { space in
                // The room is measured again whenever the words, their size or the moon's place change.
                let _ = typeSize
                let room: SkyRoom = head.room(width: Double(space.size.width), top: SkyStage.clock, line: stage.greeting, moon: place.moon)
                sky(room).frame(height: room.floor + 8, alignment: .top)
            }
            .ignoresSafeArea()
            .modifier(TiltDepth(points: 4))
            .modifier(SkyLifted(scroll: anchor.scroll))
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
    private func sky(_ room: SkyRoom) -> some View {
        let dark: Bool = scheme == .dark
        let festival: Festival? = self.festival
        let show: SkyStage.Show? = active ? stage.show : nil
        return TimelineView(.animation(minimumInterval: pace, paused: still || !active || phase != .active || place.gone)) { clock in
            let scene: SkyScene = SkyStage.shared.scene(on: clock.date, choice: choice)
            let resting: Double? = still ? (festival == nil ? scene.still : FestivalSky.still) : nil
            let moment: SkyMoment = SkyStage.shared.moment(at: clock.date, resting: resting, dark: dark, room: room)
            let stars: Bool = dark && daylight && festival == nil && SkyStage.shared.night(at: clock.date)
            let passed: Double = show.map { clock.date.timeIntervalSince($0.began) } ?? 0
            Canvas(rendersAsynchronously: true) { context, _ in
                if stars { SkyPainter.stars(moment, in: context) }
                if let festival { FestivalSky.paint(festival, moment, in: context) } else if skies { SkyPainter.paint(scene, moment, in: context) }
                show?.paint(passed, moment, in: context)
                let held: Double = UserDefaults.standard.double(forKey: "previewShow")
                if held > 0 { SkyStage.Show(act: festival.map { .festival($0) } ?? .scene(scene), began: clock.date).paint(held, moment, in: context) }
            }
        }
    }
    private struct Awake: Equatable { let active: Bool; let front: Bool }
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

    private static var weekTitle: String { tr("每天不同", "Changes every day", "Berubah setiap hari") }
    /// What Settings says beside the row that leads here.
    static func summary(skies: Bool, choice: String, festivals: Bool, preview: String) -> String {
        if festivals, let festival = Festival(rawValue: preview) { return festival.title }
        guard skies else { return tr("关闭", "Off", "Mati") }
        return choice == SkyScene.weekly ? weekTitle : (SkyScene(rawValue: choice) ?? .calm).title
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
                        tile(.calm)
                        tile(nil)
                        ForEach(SkyScene.allCases.filter { $0 != .calm }) { tile($0) }
                    }
                    .padding(.vertical, 8)
                }
            } footer: {
                Text(tr("平时只有柔和的云和几颗小星星。喜欢热闹一点，就选一个，每天都是它。", "Ordinarily there are just soft clouds and a few small stars. Choose another to have it every day.", "Biasanya hanya ada awan lembut dan beberapa bintang kecil. Pilih yang lain untuk melihatnya setiap hari."))
            }
            Section {
                Toggle(tr("节日主题", "Festival themes", "Tema perayaan"), isOn: $festivals)
                    .accessibilityIdentifier("settings.festivalThemes")
                if festivals {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(tr("试试某个节日", "Try a festival", "Cuba satu perayaan")).padding(.horizontal, 16)
                        festivalRow
                    }
                    .padding(.vertical, 12)
                    .listRowInsets(EdgeInsets())
                }
            } footer: {
                Text(tr("农历新年、开斋节、屠妖节等节日来临时，天空和问候会换上节日的样子。选中一个节日，就一直是它，直到改回“按日期”。", "For Chinese New Year, Raya, Deepavali and other festivals, the sky and the greeting dress up. A festival you try stays until you set it back to By the date.", "Untuk Tahun Baru Cina, Raya, Deepavali dan perayaan lain, langit dan ucapan berhias. Perayaan yang anda cuba kekal sehingga anda menetapkannya semula kepada Ikut tarikh."))
            }
        }
        .yuejiListSurface()
        .navigationTitle(tr("天空与节日", "Sky & festivals", "Langit & perayaan"))
        .onChange(of: skies) { _, on in tried = on ? nil : .plain }
        .onChange(of: festivals) { _, _ in tried = nil }
        .animation(reduceMotion ? nil : YueJiMotion.standard, value: skies)
        .animation(reduceMotion ? nil : YueJiMotion.standard, value: festivals)
    }

    /// One sky for every day; nil is a different one each day of the week. A festival that was being tried makes way for it.
    private func tile(_ scene: SkyScene?) -> some View {
        let mine: String = scene?.rawValue ?? SkyScene.weekly
        let chosen: String = choice == SkyScene.weekly ? choice : (SkyScene(rawValue: choice) ?? .calm).rawValue
        return pictureTile(title: scene?.title ?? Self.weekTitle, note: scene?.when, on: chosen == mine, ring: "sky",
               identifier: "sky.choice." + (scene?.rawValue ?? "daily")) {
            choice = mine
            festivalPreview = ""
        } then: {
            tried = .scene(SkyScene.showing(on: Date(), choice: mine))
        } picture: { SkyPicture(scene: scene) }
    }
    /// The festivals in the order they come, from the one that is on or the next one, each with its date.
    private var festivalRow: some View {
        ScrollViewReader { reader in
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 8) {
                    tile(festival: nil)
                    ForEach(Festival.byDate(from: Date())) { tile(festival: $0) }
                }
                .padding(.horizontal, 12)
            }
            .scrollIndicators(.hidden)
            .onAppear { if !festivalPreview.isEmpty { reader.scrollTo(festivalPreview, anchor: .center) } }
        }
        .accessibilityIdentifier("settings.festivalPreview")
    }
    /// One festival to try; nil follows the date.
    private func tile(festival: Festival?) -> some View {
        pictureTile(title: festival?.title ?? tr("按日期", "By the date", "Ikut tarikh"), note: festival?.dateLabel(from: Date()), on: festivalPreview == (festival?.rawValue ?? ""), ring: "festival",
               identifier: "sky.festival." + (festival?.rawValue ?? "date")) {
            festivalPreview = festival?.rawValue ?? ""
        } then: {
            tried = festival.map { SkyLook.festival($0) }
        } picture: { FestivalPicture(festival: festival) }
        .frame(width: typeSize.isAccessibilitySize ? 168 : 108)
        .id(festival?.rawValue ?? "")
    }
    /// A picture with its name to choose, among others whose ring glides from one to the next.
    private func pictureTile<Picture: View>(title: String, note: String?, on: Bool, ring: String, identifier: String, choose: @escaping () -> Void, then: @escaping () -> Void,
                                            @ViewBuilder picture: () -> Picture) -> some View {
        let face: Picture = picture()
        return Button {
            withAnimation(reduceMotion ? nil : YueJiMotion.press) { choose() }
            then()
            plays += 1
        } label: {
            VStack(spacing: 6) {
                face
                    .frame(height: 76)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .padding(4)
                    .overlay {
                        if on {
                            RoundedRectangle(cornerRadius: 20, style: .continuous)
                                .strokeBorder(IslandTheme.accent, lineWidth: 2.5)
                                .matchedGeometryEffect(id: ring, in: glide)
                        }
                    }
                VStack(spacing: 1) {
                    Text(title)
                        .font(.footnote.weight(on ? .semibold : .medium))
                        .foregroundStyle(on ? Color.primary : Color.secondary)
                        .multilineTextAlignment(.center)
                        .lineLimit(2).minimumScaleFactor(0.8)
                    if let note { Text(note).font(.caption2).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8) }
                }
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(TilePressStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title + (note.map { ", " + $0 } ?? ""))
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier(identifier)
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
    /// How much room its words take.
    @State private var said: CGSize = .zero
    private static let height: CGFloat = 232
    private var still: Bool { reduceMotion || ProcessInfo.processInfo.isLowPowerModeEnabled || UserDefaults.standard.bool(forKey: "previewStill") }

    var body: some View {
        let dark: Bool = scheme == .dark
        GeometryReader { space in
            let size: CGSize = space.size
            let room: SkyRoom = .card(size, words: said)
            let moon: CGPoint = room.moon ?? .zero
            ZStack(alignment: .topLeading) {
                LivingSky(colors: colors, strength: dark ? 0.62 : 0.42, moving: !still && phase == .active)
                TimelineView(.animation(minimumInterval: began == nil ? 1.0 / 30.0 : 1.0 / 60.0, paused: still || phase != .active)) { clock in
                    canvas(clock.date, dark: dark, room: room)
                }
                words
                    .onGeometryChange(for: CGSize.self, of: { $0.size }) { said = $0 }
                    .padding(18)
                    .frame(maxWidth: size.width * 0.62, alignment: .leading)
                MoonFriend(mood: .cheer, size: 92, hops: hops, high: 0.7)
                    .frame(width: 100, height: 100)
                    .position(moon)
                    .accessibilityHidden(true)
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
    private func canvas(_ date: Date, dark: Bool, room: SkyRoom) -> some View {
        var moment = SkyMoment(time: still ? resting : date.timeIntervalSinceReferenceDate, dark: dark, room: room)
        if !still {
            moment.come = SkyStage.part(date.timeIntervalSince(arrival), of: SkyStage.arriving)
            moment.stir = began.map { SkyStage.stir(date.timeIntervalSince($0)) } ?? 0
        }
        let now: SkyMoment = moment
        let passed: Double = still ? 0 : began.map { date.timeIntervalSince($0) } ?? 0
        return Canvas(rendersAsynchronously: true) { context, _ in
            if dark { SkyPainter.stars(now, in: context) }
            switch look {
            case .scene(let scene):
                SkyPainter.paint(scene, now, in: context)
                SkyShow.paint(scene, passed, now, in: context)
            case .festival(let festival):
                FestivalSky.paint(festival, now, in: context)
                FestivalSky.show(festival, passed, now, in: context)
            case .plain: break
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
    private var resting: Double {
        if case .scene(let scene) = look { return scene.still }
        return FestivalSky.still
    }
    private var colors: [Color] {
        if case .festival(let festival) = look { return festival.light(dark: scheme == .dark) }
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

/// A small still picture of a festival's sky; nil is the calendar that decides.
struct FestivalPicture: View {
    let festival: Festival?
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let dark: Bool = scheme == .dark
        let light: [Color] = festival?.light(dark: dark) ?? [IslandTheme.accent.opacity(dark ? 0.5 : 0.3), IslandTheme.accent.opacity(dark ? 0.2 : 0.12)]
        ZStack {
            LinearGradient(colors: [light[0], light[min(1, light.count - 1)]], startPoint: .topLeading, endPoint: .bottomTrailing)
            if let festival {
                Canvas { context, size in FestivalSky.picture(festival, dark: dark, size: size, in: context) }
            } else {
                Image(systemName: "calendar").font(.system(size: 30, weight: .medium)).foregroundStyle(IslandTheme.accent)
            }
        }
        .accessibilityHidden(true)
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
        case .calm:
            let gold: Color = dark ? StarGold.middle : StarGold.deep
            for one in [(4.0, -6.0, 44.0), (-34.0, -20.0, 20.0), (38.0, 10.0, 17.0)] {
                let half: Double = one.2 / 2
                let box = CGRect(x: one.0 - half, y: one.1 - half, width: one.2, height: one.2)
                c.fill(OpeningSparkle().path(in: box), with: .color(gold))
            }
        case .lanterns:
            SkyArt.lantern(put(6, 2, 1.7), flame: 1, dark: dark)
            SkyArt.lantern(put(-36, -14, 0.9), flame: 1, dark: dark)
            SkyArt.lantern(put(42, -20, 0.7), flame: 1, dark: dark)
        case nil:
            SkyArt.balloon(put(-44, -14, 0.4), 0, spin: 0.02, burn: 0.7, dark: dark)
            SkyArt.lantern(put(44, -18, 0.75), flame: 1, dark: dark)
            SkyArt.blossom(put(42, 28, 0.55, 0.4), dark: dark)
            SkyArt.bubble(put(-40, 30, 9), radius: 9, turn: 1, dark: dark)
        }
    }
}
