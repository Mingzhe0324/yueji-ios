import SwiftUI
import UniformTypeIdentifiers
import UIKit

private let ink = IslandTheme.accent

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

/// The app's visual tokens: moonlight. A page with a breath of lilac by day and midnight by night, ink instead of black,
/// and one accent between blue and indigo. (The "Island" names are historical.)
enum IslandTheme {
    /// The app tint: links, chosen things and the symbols in the bars.
    static let accent = MoonTone.color(0x4A5CD8, 0x7F92FF)
    /// Text/icons drawn on top of `accent` fills.
    static let onAccent = Color.white
    static let paperTone = MoonTone.uiColor(0xF4F4FA, 0x07080F)
    static let paper = Color(uiColor: paperTone)
    /// The cards stay the system's, as the rows of a list can't take another colour from outside it.
    static let card = Color(uiColor: .secondarySystemGroupedBackground)
    static let line = Color(uiColor: .separator)
    /// Titles and the amounts that matter: a night blue that reads as black, and moonlit white.
    static let inkTone = MoonTone.uiColor(0x161A33, 0xF5F4FB)
    static let ink = Color(uiColor: inkTone)
}

/// Icon and category colours: one matched set of jewel tones, softer than the system's, each with its own shade at night.
/// The hues keep their meanings. The five of the categories were chosen to stay apart for every kind of colour vision.
/// Income's light green (`IncomeStyle`) stays separate.
enum IslandPalette {
    static let leaf = MoonTone.color(0x5B5FD6, 0x8E92FF)
    static let mint = MoonTone.color(0x2BA871, 0x4FD39A)
    static let lagoon = MoonTone.color(0x1C9FA3, 0x57C5C6)
    static let sky = MoonTone.color(0x3876DD, 0x5298F9)
    static let lavender = MoonTone.color(0x863CA4, 0xA96CC4)
    static let berry = MoonTone.color(0xD3456C, 0xEC6480)
    /// Spending and what can't be undone.
    static let coral = MoonTone.color(0xDB3B45, 0xFF7278)
    static let pumpkin = MoonTone.color(0xD98A35, 0xE79F5C)
    static let pebble = MoonTone.color(0x8D93A8, 0x9AA0B6)
}

/// The colours of the sky right now, for every page that shows it.
enum SkyOfTheMoment {
    static func hour(_ date: Date) -> Double {
        let parts = Calendar.autoupdatingCurrent.dateComponents([.hour, .minute], from: date)
        return Double(parts.hour ?? 0) + Double(parts.minute ?? 0) / 60
    }
    /// How strong the light is behind a tab. A festival's colours are deeper, so they are laid on thinner.
    static func strength(dark: Bool, festive: Bool) -> Double {
        if festive { return dark ? 0.46 : 0.30 }
        return dark ? 0.56 : 0.34
    }
    /// The festival's colours during one, otherwise the time of day's (or a calm fixed trio when that's off).
    static func colors(at date: Date, tab: Int, festive: [Color]?, daylight: Bool, dark: Bool) -> [Color] {
        if let festive, !festive.isEmpty { return festive }
        guard daylight else { return [IslandPalette.sky, IslandPalette.lagoon, IslandPalette.leaf] }
        let now: Double = hour(date)
        return (0..<3).map { layer in
            let rgb = DaylightPalette.rgb(hour: now, tab: tab, layer: layer, dark: dark)
            return Color(red: rgb.0, green: rgb.1, blue: rgb.2)
        }
    }
}

/// Every inner page and sheet: the same sky as the tab it was opened from, fainter and still, so opening a page never
/// feels like leaving the app for a grey one. Plain with Reduce Transparency or Increase Contrast.
struct IslandBackdrop: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.ambientTab) private var tab
    @AppStorage("daylightBackgrounds") private var daylight = true
    @AppStorage(Festival.settingKey) private var festivals = true
    @AppStorage(Festival.previewKey) private var festivalPreview = ""
    var body: some View {
        let now = Date()
        let festive: [Color]? = festivals ? Festival.showing(on: now, preview: festivalPreview)?.palette : nil
        return IslandTheme.paper
            .overlay {
                if !reduceTransparency && contrast != .increased {
                    LivingSky(colors: SkyOfTheMoment.colors(at: now, tab: tab, festive: festive, daylight: daylight, dark: scheme == .dark),
                              strength: SkyOfTheMoment.strength(dark: scheme == .dark, festive: festive != nil) * 0.62,
                              stars: false, moving: false)
                }
            }
            .ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true)
    }
}

private struct AmbientTabKey: EnvironmentKey { static let defaultValue = 0 }
private struct AmbientActiveKey: EnvironmentKey { static let defaultValue = true }
extension EnvironmentValues {
    fileprivate var ambientTab: Int {
        get { self[AmbientTabKey.self] }
        set { self[AmbientTabKey.self] = newValue }
    }
    var ambientActive: Bool {
        get { self[AmbientActiveKey.self] }
        set { self[AmbientActiveKey.self] = newValue }
    }
}

/// The page behind every tab: the app's paper, lit by the sky of the moment (`LivingSky`) or by a
/// festival's colours. Only the tab in view moves. Text and cards keep the system's own colours.
struct AmbientGlowBackdrop: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase
    @Environment(\.ambientTab) private var tab
    @Environment(\.ambientActive) private var active
    @AppStorage("daylightBackgrounds") private var daylight = true
    @AppStorage("playfulAnimations") private var animateChanges = true
    @AppStorage(Festival.settingKey) private var festivals = true
    @AppStorage(Festival.previewKey) private var festivalPreview = ""
    /// False for an instant as a tab opens, so its light settles into place.
    @State private var settled = true
    @State private var opened = false
    private var plain: Bool { reduceTransparency || contrast == .increased }
    private var moving: Bool {
        animateChanges && !reduceMotion && active && phase == .active && !ProcessInfo.processInfo.isLowPowerModeEnabled
    }
    var body: some View {
        Group {
            if daylight && active && phase == .active && !plain {
                // The colours follow the clock once a minute.
                TimelineView(.periodic(from: .now, by: 60)) { context in surface(date: context.date) }
            } else { surface(date: Date()) }
        }
        .task(id: active) {
            // The Overview's first light is already there when the opening reveals it.
            let settles: Bool = opened || tab != 0
            if active { opened = true }
            guard active, settles, moving, !plain else { return }
            var start = Transaction(animation: nil)
            start.disablesAnimations = true
            withTransaction(start) { settled = false }
            do { try await Task.sleep(for: .milliseconds(16)) } catch { settled = true; return }
            withAnimation(YueJiMotion.bloom) { settled = true }
        }
    }
    private func surface(date: Date) -> some View {
        let festive: [Color]? = festivals ? Festival.showing(on: date, preview: festivalPreview)?.palette : nil
        let dark: Bool = scheme == .dark
        // Stars belong to a night sky; a festival brings its own.
        let stars: Bool = dark && festive == nil && daylight && DaylightPalette.isNight(hour: SkyOfTheMoment.hour(date))
        return IslandTheme.paper
            .overlay {
                if !plain {
                    LivingSky(colors: SkyOfTheMoment.colors(at: date, tab: tab, festive: festive, daylight: daylight, dark: dark),
                              strength: SkyOfTheMoment.strength(dark: dark, festive: festive != nil), stars: stars, moving: moving)
                        .opacity(settled ? 1 : 0.45)
                        .scaleEffect(x: settled ? 1 : 1.12, y: settled ? 1 : 0.86, anchor: .top)
                    if stars && moving { FallingStar() }
                }
            }
            .ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// During a festival (or one previewed in Settings), its gentle motion over a tab's page: snow falling at Christmas,
/// lanterns rising at Mid-Autumn. It takes no touches and runs only on the tab in view; never with Reduce Motion,
/// Low Power Mode, or Animations or Festival themes off.
struct FestivalMotionLayer: View {
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase
    @Environment(\.ambientActive) private var active
    @AppStorage("playfulAnimations") private var animateChanges = true
    @AppStorage(Festival.settingKey) private var festivals = true
    @AppStorage(Festival.previewKey) private var festivalPreview = ""
    var body: some View {
        if festivals && animateChanges && !reduceMotion && active && phase == .active && !ProcessInfo.processInfo.isLowPowerModeEnabled,
           let festival = Festival.showing(on: Date(), preview: festivalPreview) {
            FestivalParticles(effect: festival.effect)
                .ignoresSafeArea()
        }
    }
}

/// The page of the five tabs: its light, then the festival's motion. Snow and lanterns drift behind the cards and the
/// words, so nothing ever crosses a figure.
private struct FestivePage: View {
    var body: some View {
        AmbientGlowBackdrop().overlay { FestivalMotionLayer() }
    }
}

/// The app's one motion language: calm, short springs with little or no overshoot, so
/// movement feels smooth and connected and never gets in the way. Prefer these over
/// one-off timings.
enum YueJiMotion {
    // Layout: rows, months, detail panels. No overshoot.
    static let standard = Animation.smooth(duration: 0.24)
    static let detail = Animation.smooth(duration: 0.26)
    static let month = Animation.smooth(duration: 0.28)
    static let rows = Animation.smooth(duration: 0.26)
    static let tone = Animation.easeInOut(duration: 0.3)
    /// Text and labels that change in place.
    static let content = Animation.smooth(duration: 0.24)
    /// The digits of a headline amount rolling to a new figure.
    static let roll = Animation.spring(duration: 0.46, bounce: 0.12)
    /// Button and control presses.
    static let press = Animation.spring(duration: 0.22, bounce: 0.15)
    /// Chips, badges and small reveals.
    static let pop = Animation.spring(duration: 0.4, bounce: 0.15)
    /// Cards and empty states appearing.
    static let entrance = Animation.spring(duration: 0.55, bounce: 0.1)
    static let banner = Animation.spring(duration: 0.45, bounce: 0.12)
    /// Gauges, bars and charts filling.
    static let meter = Animation.smooth(duration: 0.55)
    /// Longer fills that are worth following: the month's bar, rings, and the parts of a bar trading places.
    static let flow = Animation.smooth(duration: 0.75)
    /// The moon of the month waxing the first time it is seen, and moving to another month's phase.
    static let wax = Animation.smooth(duration: 1.1)
    static let phase = Animation.smooth(duration: 0.6)
    /// A tab's light settling as the tab opens.
    static let bloom = Animation.smooth(duration: 1.1)
}

/// Move only the completed monthly summary, keeping navigation and row identity stable.
struct MonthSummaryMotion: ViewModifier {
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    let month: String?
    @State private var previousMonth: String?
    @State private var offset: CGFloat = 0
    @State private var opacity = 1.0
    func body(content: Content) -> some View {
        content.offset(x: reduceMotion ? 0 : offset).opacity(reduceMotion ? 1 : opacity)
            .task(id: month) {
                let previous = previousMonth
                previousMonth = month
                guard !reduceMotion, ElegantMotion.enabled, let previous, let month, previous != month else { return }
                var immediate = Transaction(animation: nil)
                immediate.disablesAnimations = true
                withTransaction(immediate) {
                    offset = month > previous ? 12 : -12
                    opacity = 0.75
                }
                do { try await Task.sleep(for: .milliseconds(16)) } catch {
                    withTransaction(immediate) { offset = 0; opacity = 1 }
                    return
                }
                withAnimation(YueJiMotion.standard) { offset = 0; opacity = 1 }
            }
    }
}

struct EditorSaveLabel: View {
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    let saving: Bool
    var body: some View {
        // A checkmark, as sheets confirm in iOS 27 (Apple's UI kit); the accessibility
        // label stays "Save" for VoiceOver and UI tests.
        Image(systemName: "checkmark").fontWeight(.semibold)
            // Preserve the label's layout while the async save is running.
            .opacity(saving ? 0 : 1)
            .scaleEffect(saving && !reduceMotion && ElegantMotion.enabled ? 0.88 : 1)
            .overlay {
                if saving { ProgressView().controlSize(.small).allowsHitTesting(false).transition(.opacity) }
            }
            .animation(reduceMotion || !ElegantMotion.enabled ? nil : .easeInOut(duration: 0.18), value: saving)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(saving ? tr("正在保存", "Saving", "Menyimpan") : tr("保存", "Save", "Simpan"))
    }
}

extension View {
    func ledgerGlass() -> some View { modifier(YueJiGlassSurface()) }

}
/// Navigation and tab bar look shared by every tab and by sheets opened from them.
struct YueJiBarAppearance: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    @ViewBuilder func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            // Liquid Glass: the system draws floating glass bars over the content with
            // its own scroll-edge effect, exactly as in iOS 26/27. MainView also sets the
            // app's light/dark choice on the window, so the bars always follow it. The tab bar gets
            // no scheme of its own: with one, iOS 26 draws the chosen tab in black instead of the app's colour.
            content.toolbarColorScheme(scheme, for: .navigationBar)
        } else {
            content
                // Keep native chrome in the same resolved theme as the page. A
                // visible background keeps the requested bar scheme in effect at
                // scroll edges as well as when content is beneath the bar.
                .toolbarColorScheme(scheme, for: .navigationBar, .tabBar)
                .toolbarBackground(.visible, for: .navigationBar, .tabBar)
        }
    }
}
/// The subtitle under a large title, as in iOS 26/27 and Apple's iOS 27 UI kit.
/// Earlier systems show the title alone.
private struct YueJiNavigationSubtitle: ViewModifier {
    let text: String
    @ViewBuilder func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.navigationSubtitle(Text(text))
        } else { content }
    }
}
extension View {
    func yuejiSubtitle(_ text: String) -> some View { modifier(YueJiNavigationSubtitle(text: text)) }
}
private struct YueJiListSurface: ViewModifier {
    /// The tabs' root pages get the kit's softly lit page; other lists stay plain.
    var glow = false
    func body(content: Content) -> some View {
        content.listStyle(.insetGrouped)
            .disclosureGroupStyle(QuietDisclosureStyle())
            .scrollDismissesKeyboard(.interactively)
            .scrollContentBackground(.hidden)
            .background { if glow { FestivePage() } else { IslandBackdrop() } }
            .tint(IslandTheme.accent)
            .modifier(YueJiBarAppearance())
            .modifier(YueJiScrollEdge())
    }
}
/// Plain, edge-to-edge rows, as in Messages in the iOS 27 Builder kit, over the same softly
/// lit page as the other tabs: for the ledger's running list of payments. Its rows need
/// `.listRowBackground(Color.clear)` so the page shows through them.
private struct YueJiPlainListSurface: ViewModifier {
    func body(content: Content) -> some View {
        content.listStyle(.plain)
            .scrollDismissesKeyboard(.interactively)
            .scrollContentBackground(.hidden)
            .background { FestivePage() }
            .tint(IslandTheme.accent)
            .modifier(YueJiBarAppearance())
            .modifier(YueJiScrollEdge())
    }
}
private struct YueJiScrollEdge: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @ViewBuilder func body(content: Content) -> some View {
        if #available(iOS 26.0, *), !reduceTransparency {
            // The bottom dissolves beneath the floating tab bar. The top ends in a clean edge, so a title or a
            // pinned day is never read through the rows passing behind it.
            content.scrollEdgeEffectStyle(.soft, for: .bottom).scrollEdgeEffectStyle(.hard, for: .top)
        } else { content }
    }
}
extension View {
    func yuejiListSurface() -> some View { modifier(YueJiListSurface()) }
    /// A tab's root list: the grouped list over the kit's softly lit page.
    func yuejiDashboardSurface() -> some View { modifier(YueJiListSurface(glow: true)) }
    func yuejiPlainListSurface() -> some View { modifier(YueJiPlainListSurface()) }
    func yuejiPageSurface() -> some View {
        scrollDismissesKeyboard(.interactively)
            .modifier(YueJiScrollEdge())
            .background(IslandBackdrop())
            .tint(IslandTheme.accent)
            .modifier(YueJiBarAppearance())
            .modifier(YueJiScrollEdge())
    }
    func yuejiUpdating(_ updating: Bool) -> some View {
        overlay(alignment: .top) { if updating { UpdatingMoon() } }
    }
    func yuejiSheetSurface() -> some View {
        modifier(YueJiSheetSurface())
    }
}
/// A page's small moon while its figures load. Most loads end before it shows, so it never flickers past.
private struct UpdatingMoon: View {
    @State private var visible = false
    var body: some View {
        ZStack {
            if visible { WaxingMoonIndicator(size: 18).transition(.opacity) }
        }
        .frame(width: 18, height: 18).padding(12)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("正在更新", "Updating", "Mengemas kini"))
        .allowsHitTesting(false)
        .task {
            do { try await Task.sleep(for: .milliseconds(450)) } catch { return }
            withAnimation(ElegantMotion.allowed(YueJiMotion.tone)) { visible = true }
        }
    }
}
private struct YueJiSheetSurface: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @ViewBuilder func body(content: Content) -> some View {
        if #available(iOS 26.0, *), !reduceTransparency {
            // Let the system choose the sheet's curvature and material.
            content.presentationDragIndicator(.visible)
                .modifier(YueJiBarAppearance())
        } else if #available(iOS 26.0, *) {
            content.presentationDragIndicator(.visible)
                .presentationBackground(IslandTheme.paper)
                .modifier(YueJiBarAppearance())
        } else {
            content.presentationDragIndicator(.visible)
                .presentationCornerRadius(28)
                .presentationBackground(IslandTheme.paper)
                .modifier(YueJiBarAppearance())
        }
    }
}
private struct YueJiTabBarMotion: ViewModifier {
    @ViewBuilder func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            // Keep tab navigation in its own safe area, away from transaction actions.
            content.tabBarMinimizeBehavior(.never)
        } else { content }
    }
}

struct YueJiActionBarSurface: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    func body(content: Content) -> some View {
        content.background {
            if reduceTransparency { IslandTheme.paper }
            // The capsule buttons already provide their own native material.
            // Keep this safe-area spacer clear during normal scrolling.
        }
    }
}

/// Opens Ledger on a month, as the Overview's "View all" does for its recent entries.
struct LedgerMonthRequest: Equatable {
    let month: Date
    let id = UUID()
}

struct MainView: View {
    @Environment(\.locale) private var uiLocale
    @EnvironmentObject var model: LedgerModel
    @Environment(\.scenePhase) private var phase
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @AppStorage("completedUsageGuide") private var completedGuide = false
    @AppStorage("openingAnimationEnabled") private var openingEnabled = true
    @AppStorage("playfulAnimations") private var playful = true
    @AppStorage("appAppearance") private var appearance = "system"
    @State private var showingGuide = false
    @State private var showingBackupWelcome = true
    @State private var selectedTab = 0
    @SceneStorage("ledgerShownMonth") private var ledgerMonthTimestamp: Double = ShownMonth.followsCalendar
    @State private var ledgerMonthRequest: LedgerMonthRequest?
    @State private var showingNewTNG = false
    @State private var pendingInbox = false
    @State private var notificationDestination: NotificationDestination?
    @State private var logoFinished = false
    /// A new entry from the quick-add bar above the tab bar (iOS 26).
    /// The app appears through the opening's moon; a plain fade without animations.
    private var openingExit: AnyTransition {
        reduceMotion || !playful ? .opacity : .openingIris
    }
    /// The Overview's sky and the bank cards answer to the phone in the hand while they are in view.
    private var followsPhone: Bool {
        playful && !reduceMotion && phase == .active && model.didFinishLaunch && (selectedTab == 0 || selectedTab == 5)
            && !ProcessInfo.processInfo.isLowPowerModeEnabled
    }
    private func finishLaunchIfReady() {
        let opening: Bool = openingEnabled && !model.didFinishLaunch
        withAnimation(reduceMotion ? nil : YueJiMotion.standard) {
            _ = model.finishLaunchIfReady(openingEnabled: openingEnabled, openingFinished: logoFinished)
        }
        // The opening's moon goes on to its place on the Overview, already waxed.
        guard opening, model.didFinishLaunch, playful, !reduceMotion else { return }
        MonthMoon.waxed = true
        MoonStage.shared.leaveOpening()
    }
    /// Apply the app's light/dark choice to the app window as well, so chrome UIKit draws
    /// (the glass bars, the status bar, alerts) always follows it, not only SwiftUI views.
    private func applyWindowAppearance(_ value: String) {
        let style: UIUserInterfaceStyle = value == "dark" ? .dark : (value == "light" ? .light : .unspecified)
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            for window in scene.windows where window.windowLevel == .normal && window.overrideUserInterfaceStyle != style {
                window.overrideUserInterfaceStyle = style
            }
        }
    }
    private func openPendingNotification() {
        guard model.loaded, model.didFinishLaunch, !showingGuide, !showingNewTNG, notificationDestination == nil, model.allocationRequest == nil,
              model.feedbackOwners.isVisible(nil),
              let value = UserDefaults.standard.dictionary(forKey: "pendingNotificationDestination"),
              let recordID = value["recordID"] as? String, let kind = value["kind"] as? String else { return }
        let target = NotificationDestination(recordID: recordID, kind: kind, action: value["action"] as? String ?? "view")
        if let id = target.expenseID(in: model.ledger), let entry = model.expense(id: id) {
            ledgerMonthRequest = LedgerMonthRequest(month: entry.date)
            selectedTab = 1
        }
        notificationDestination = target
        UserDefaults.standard.removeObject(forKey: "pendingNotificationDestination")
    }
    private func openPendingInbox() {
        guard pendingInbox, model.didFinishLaunch, !showingGuide, !showingNewTNG,
              notificationDestination == nil, model.allocationRequest == nil, model.feedbackOwners.isVisible(nil) else { return }
        pendingInbox = false; showingNewTNG = true
    }
    private var savedExpiration: BannerExpirationKey {
        BannerExpirationKey(id: model.savedNotice, paused: phase != .active || !model.didFinishLaunch ||
            model.error != nil || model.activeBanner != .saved ||
            model.bannerInteraction == model.savedNotice?.uuidString)
    }
    private var undoExpirationPaused: Bool {
        phase != .active || !model.didFinishLaunch || model.error != nil
    }
    private var foregroundExpiration: BannerExpirationKey {
        BannerExpirationKey(id: model.foregroundNotice?.id, paused: phase != .active || !model.didFinishLaunch || model.error != nil ||
            model.activeBanner != .foreground ||
            model.bannerInteraction == model.foregroundNotice?.id.uuidString)
    }
    private var incomePromptExpiration: BannerExpirationKey {
        BannerExpirationKey(id: model.incomePrompt?.id, paused: phase != .active || !model.didFinishLaunch || model.error != nil ||
            model.activeBanner != .income || model.bannerInteraction == model.incomePrompt?.id.uuidString)
    }
    /// The income amount sheet over the main screens; modal screens present their own.
    private var rootAllocation: Binding<IncomeAllocationRequest?> {
        Binding(get: { model.allocationRequest.flatMap { $0.presenter == nil ? $0 : nil } },
                set: { if $0 == nil, model.allocationRequest?.presenter == nil { model.allocationRequest = nil } })
    }
    private var importedExpiration: BannerExpirationKey {
        BannerExpirationKey(id: model.newTNGCount > 0 ? model.newTNGToken : nil,
            paused: phase != .active || !model.didFinishLaunch || model.error != nil || model.activeBanner != .imported ||
                model.bannerInteraction == model.newTNGToken.uuidString)
    }
    private var tabs: some View {
        TabView(selection: $selectedTab) {
            DashboardView(openLedger: { month in
                ledgerMonthRequest = LedgerMonthRequest(month: month)
                selectedTab = 1
            }).ledgerFeedback().modifier(YueJiBarAppearance()).environment(\.ambientTab, 0).environment(\.ambientActive, selectedTab == 0).tag(0).tabItem { Label(tr("概览", "Overview", "Ringkasan"), systemImage: "chart.pie.fill") }
            ExpensesView(isActive: selectedTab == 1, monthRequest: $ledgerMonthRequest).ledgerFeedback().modifier(YueJiBarAppearance()).environment(\.ambientTab, 1).environment(\.ambientActive, selectedTab == 1).tag(1).tabItem { Label(tr("账本", "Ledger", "Lejar"), systemImage: "list.bullet.rectangle.fill") }
            NavigationStack { OverviewToolsView() }.ledgerFeedback().modifier(YueJiBarAppearance()).environment(\.ambientTab, 2).environment(\.ambientActive, selectedTab == 6).tag(6).tabItem { Label(tr("工具", "Tools", "Alat"), systemImage: "square.grid.2x2.fill") }
            BankAccountsView().ledgerFeedback().modifier(YueJiBarAppearance()).environment(\.ambientTab, 3).environment(\.ambientActive, selectedTab == 5).tag(5).tabItem { Label(tr("账户", "Accounts", "Akaun"), systemImage: "building.columns.fill") }
            FriendsView().ledgerFeedback().modifier(YueJiBarAppearance()).environment(\.ambientTab, 4).environment(\.ambientActive, selectedTab == 3).tag(3).tabItem { Label(tr("分账", "Friends", "Rakan"), systemImage: "person.2.fill") }
        }.tint(ink).modifier(YueJiTabBarMotion())
            .task(id: model.ledgerRevision) {
                // Prepare the saved month while Overview is visible, before the
                // first Ledger transition. The worker caches by revision/query.
                let month: Date = ShownMonth.date(ledgerMonthTimestamp)
                let query = LedgerTimelineQuery(revision: model.ledgerRevision, month: month,
                    search: "", filter: LedgerFilter(), provider: "all")
                _ = try? await model.timeline(month: month, query: query)
            }
    }
    var body: some View {
        let _ = uiLocale.identifier
        ZStack {
            Color("LaunchBackground").ignoresSafeArea()
            // Mount native navigation/toolbars in their interactive state. Mounting
            // them under allowsHitTesting(false), then flipping it at logo removal,
            // can leave the first toolbar button non-hittable on a cold launch.
            if model.didFinishLaunch {
                tabs
                    .transition(.identity)
            } else if !openingEnabled {
                YueJiLoadingView()
                    .accessibilityIdentifier("launch.loading")
            }
            if !model.didFinishLaunch && openingEnabled {
                OpeningAnimationView(sound: !model.isPreview, ready: model.loaded, handsOver: playful && !reduceMotion, skipped: logoFinished) {
                    logoFinished = true
                    finishLaunchIfReady()
                }
                // Full screen before the reveal, so its iris centres on the moon.
                .ignoresSafeArea()
                // The departing visual layer must not intercept the ready toolbar, for
                // touches or for accessibility hit-testing.
                .allowsHitTesting(false)
                .accessibilityHidden(logoFinished)
                .transition(openingExit).zIndex(1)
                // Tap anywhere to skip. This catcher is separate from the fading layer and
                // leaves instantly (identity transition) when the app is ready, so it can
                // never cover the toolbar. Before the ledger loads, skipping just ends the
                // opening as soon as loading completes.
                Color.clear.contentShape(Rectangle()).ignoresSafeArea()
                    .onTapGesture {
                        logoFinished = true
                        // Let the opening leave the accessibility tree first, then finish.
                        Task { @MainActor in finishLaunchIfReady() }
                    }
                    .accessibilityHidden(true)
                    .transition(.identity).zIndex(2)
            }
            MoonFlightLayer().zIndex(4)
            // The ledger wouldn't open: offer a way forward rather than waiting on the loading screen for ever.
            if !model.loaded, let failure = model.launchFailure {
                LedgerRecoveryView(failure: failure)
                    .transition(.opacity)
                    .zIndex(3)
            }
        }
            .task(id: phase) {
                if phase != .active { FeedbackSounds.shared.stop() }
                // The first read must run even before scene activation arrives.
                // Later background/inactive transitions do not reload the ledger.
                guard phase == .active || !model.loaded else { return }
                await model.refresh()
                guard !Task.isCancelled else { return }
                finishLaunchIfReady()
                openPendingNotification()
            }
            .onChange(of: model.loaded) { _, loaded in
                if loaded { finishLaunchIfReady() }
            }
            .onChange(of: appearance, initial: true) { _, value in applyWindowAppearance(value) }
            .task(id: model.didFinishLaunch && phase == .active) {
                guard model.didFinishLaunch, phase == .active, !model.isPreview else { return }
                // Defer permission prompts, recovery and network updates until the opening ends.
                await LedgerNotifications.prepareAutomaticResultsAuthorization()
                await LedgerNotifications.refreshDailyReminder()
                // Reminders already fired make way for the next ones, in the current language.
                await RenewalReminders.sync(model.ledger)
                guard !Task.isCancelled else { return }
                if let error = await AutomationRecovery.shared.retryPending() { model.error = error }
                guard !Task.isCancelled else { return }
                await model.refresh(postRecurring: false)
                openPendingNotification()
                // A slow exchange-rate service must not delay the local backup.
                await AutoBackup.run()
                await AutomaticRates.shared.refreshSaved()
                guard !Task.isCancelled else { return }
                await model.refresh(postRecurring: false)
                openPendingNotification()
            }
            .task(id: model.didFinishLaunch && phase == .active) {
                // The price tracker's official prices stay current: a quick check each time the app opens,
                // downloading only when KPDN has published new prices.
                guard model.didFinishLaunch, phase == .active, !model.isPreview else { return }
                await MarketPriceStore.shared.refreshFollowed()
                _ = try? await OpenPricesStore.shared.prices()
                // Saturday's note about what on the shopping list is cheaper nearby, from the prices just checked.
                await NearbyDeals.sync(model.ledger)
            }
            .onChange(of: phase) { _, value in
                // Leaving the app is the other moment worth a copy: the day's entries are in.
                if value == .background, model.didFinishLaunch, !model.isPreview { AutoBackup.runInBackground() }
            }
            .onChange(of: model.didFinishLaunch) { _, finished in
                if finished && !completedGuide && UserDefaults.standard.object(forKey: "pendingNotificationDestination") == nil { showingGuide = true }
                if finished { openPendingNotification() }
            }
            .sheet(isPresented: $showingGuide, onDismiss: { completedGuide = true; openPendingNotification(); openPendingInbox() }) {
                if showingBackupWelcome {
                    BackupWelcomeView { showingBackupWelcome = false }.yuejiSheetSurface().ledgerFeedback(modal: true)
                } else {
                    UsageGuideView().yuejiSheetSurface().ledgerFeedback(modal: true)
                }
            }
            .task(id: followsPhone) {
                // Never while the opening plays or a page is still settling.
                if followsPhone { do { try await Task.sleep(for: .milliseconds(900)) } catch { return } }
                PhoneTilt.shared.follow(followsPhone)
            }
            .onChange(of: selectedTab) { _, _ in
                FeedbackHaptics.selection()
                model.savedNotice = nil
            }
            .onChange(of: model.feedbackOwners.modals.last) { _, _ in openPendingNotification(); openPendingInbox() }
            .onReceive(NotificationCenter.default.publisher(for: .init("YueJiShowInbox"))) { _ in
                guard !showingNewTNG, !pendingInbox else { return }
                pendingInbox = true; openPendingInbox()
            }
            .onReceive(NotificationCenter.default.publisher(for: .init("YueJiForegroundNotice"))) { event in
                guard let notice = event.object as? ForegroundLedgerNotice else { return }
                model.receiveForegroundNotice(notice)
                Task { await model.refresh(postRecurring: false) }
            }
            .onReceive(NotificationCenter.default.publisher(for: .init("YueJiNotificationDestination"))) { _ in
                Task { await model.refresh(postRecurring: false); openPendingNotification() }
            }
            .onOpenURL { url in
                // yueji://add from the budget widget or the Control Center button, and the widget's other tiles
                // (yueji://scan, income, transfer). It waits for launch like a notification.
                guard url.scheme == "yueji", let shortcut = IconShortcut(rawValue: url.host ?? "") else { return }
                UserDefaults.standard.set(["recordID": "new", "kind": shortcut.rawValue, "action": "view"], forKey: "pendingNotificationDestination")
                openPendingNotification()
            }
            .sheet(item: $notificationDestination, onDismiss: { openPendingNotification(); openPendingInbox() }) { target in
                NotificationDestinationView(target: target).environmentObject(model)
            }
            .sheet(isPresented: $showingNewTNG, onDismiss: { openPendingNotification() }) {
                NavigationStack { TNGInboxView().toolbar { ToolbarItem(placement: .cancellationAction) {
                    Button(tr("完成", "Done", "Selesai"), systemImage: "xmark") { showingNewTNG = false }
                } } }.yuejiSheetSurface().ledgerFeedback(modal: true)
            }
            .task(id: undoExpirationPaused) { model.pauseUndoExpiry(undoExpirationPaused) }
            .task(id: savedExpiration) {
                guard !savedExpiration.paused, let token = savedExpiration.id else { return }
                let seconds: TimeInterval = model.feedbackSplit == nil ? BannerTiming.duration : BannerTiming.offerDuration
                do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
                model.dismissSavedNotice(id: token)
            }
            .task(id: foregroundExpiration) {
                guard !foregroundExpiration.paused, let token = foregroundExpiration.id else { return }
                do { try await Task.sleep(for: .seconds(BannerTiming.duration)) } catch { return }
                model.dismissForegroundNotice(id: token)
            }
            .task(id: importedExpiration) {
                guard !importedExpiration.paused, let token = importedExpiration.id else { return }
                do { try await Task.sleep(for: .seconds(BannerTiming.duration)) } catch { return }
                model.dismissNewTNG(id: token)
            }
            // An unanswered income prompt leaves quietly: the same as "Not now".
            .task(id: incomePromptExpiration) {
                guard !incomePromptExpiration.paused, let token = incomePromptExpiration.id else { return }
                do { try await Task.sleep(for: .seconds(BannerTiming.promptDuration)) } catch { return }
                model.dismissIncomePrompt(id: token)
            }
            .sheet(item: rootAllocation, onDismiss: { openPendingNotification(); openPendingInbox() }) { request in
                IncomeAllocationSheet(request: request).environmentObject(model)
            }
            .alert(tr("月记", "YueJi", "YueJi"), isPresented: Binding(get: { model.error != nil }, set: { if !$0 { model.error = nil } })) {
                if !model.loaded {
                    Button(tr("重试", "Retry", "Cuba lagi")) {
                        model.error = nil
                        Task { await model.refresh(); finishLaunchIfReady() }
                    }
                }
                Button(tr("知道了", "OK", "OK"), role: .cancel) { model.error = nil }
            } message: { Text(model.error ?? "") }
    }
}
/// Keeps a screen on today: draws it again when the day turns, at midnight or on coming back to the app, and lets a
/// month picked ahead of time follow the calendar once it arrives.
struct CalendarFollower: ViewModifier {
    @Environment(\.scenePhase) private var phase
    @Binding var today: Date
    @Binding var storedMonth: Double
    func body(content: Content) -> some View {
        content
            .onAppear { check() }
            .onChange(of: phase) { _, value in if value == .active { check() } }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in check() }
    }
    private func check() {
        let now = Date()
        if !Calendar.app.isDate(today, inSameDayAs: now) { today = now }
        if storedMonth != ShownMonth.followsCalendar,
           ShownMonth.stored(ShownMonth.date(storedMonth), now: now) == ShownMonth.followsCalendar {
            storedMonth = ShownMonth.followsCalendar
        }
    }
}

struct MonthPicker: View {
    @Environment(\.locale) private var uiLocale
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    @Binding var month: Date
    /// The last month that can be chosen, for pages about what has already happened.
    var latest: Date? = nil
    @State private var direction = 1
    @State private var choosingMonth = false
    @State private var selectedDate = Date()
    private var atLatest: Bool { latest.map { monthKey(month) >= monthKey($0) } ?? false }
    private var monthLabel: String { month.formatted(.dateTime.year().month(.wide).locale(Locale(identifier: AppLanguage.localeID))) }
    var body: some View {
        let _ = uiLocale.identifier
        HStack(spacing: 0) {
            RoundIconButton(symbol: "chevron.left") { shift(-1) }
                .accessibilityLabel(tr("上个月", "Previous month", "Bulan sebelumnya"))
            // One text for every month: only the letters that change roll over, so two names never overlap.
            Text(monthLabel).font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(1).minimumScaleFactor(0.75)
                .contentTransition(reduceMotion ? .identity : .numericText(countsDown: direction < 0))
                .animation(reduceMotion ? nil : YueJiMotion.month, value: monthKey(month))
                .frame(maxWidth: .infinity, minHeight: 44).clipped().contentShape(Rectangle())
                .accessibilityElement(children: .ignore).accessibilityLabel(monthLabel)
                .onTapGesture { selectedDate = month; choosingMonth = true }
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { selectedDate = month; choosingMonth = true }
                .simultaneousGesture(DragGesture(minimumDistance: 25).onEnded { value in
                    let dx = value.translation.width, dy = value.translation.height
                    guard abs(dx) > 45, abs(dx) > abs(dy) * 1.5 else { return }
                    shift(dx < 0 ? 1 : -1)
                })
                .accessibilityHint(tr("左右滑动切换月份", "Swipe left or right to change month", "Leret kiri atau kanan untuk menukar bulan"))
            RoundIconButton(symbol: "chevron.right") { shift(1) }
                .disabled(atLatest)
                .accessibilityLabel(tr("下个月", "Next month", "Bulan seterusnya"))
        }
        // The circles, not their touch areas, line up with the title and the cards.
        .padding(.horizontal, -3)
        .sheet(isPresented: $choosingMonth) {
            NavigationStack {
                Form {
                    DatePicker(tr("选择月份", "Choose month", "Pilih bulan"), selection: $selectedDate, in: Date.distantPast...(latest ?? Date.distantFuture), displayedComponents: .date)
                        .datePickerStyle(.graphical)
                    Button(tr("回到本月", "Back to this month", "Kembali ke bulan ini")) { choose(Date()) }
                }.yuejiListSurface().underInlineTitle()
                    .navigationTitle(tr("月份", "Month", "Bulan")).navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { Button(tr("取消", "Cancel", "Batal"), systemImage: "xmark") { choosingMonth = false } }
                        ToolbarItem(placement: .confirmationAction) { Button(tr("完成", "Done", "Selesai"), systemImage: "checkmark") { choose(selectedDate) } }
                    }
            }.presentationDetents([.large]).yuejiSheetSurface()
        }
    }
    private func choose(_ value: Date) {
        direction = value >= month ? 1 : -1
        month = value; choosingMonth = false
        FeedbackHaptics.selection()
    }
    private func shift(_ n: Int) {
        guard n < 0 || !atLatest else { return }
        direction = n
        FeedbackHaptics.selection()
        // Animate the label, amounts and bars locally; keep page/keyboard layout stable.
        withTransaction(Transaction(animation: nil)) { month = shiftedMonth(month, by: n) }
    }
}

/// The year at the top of a page: the same round buttons as the month, for the years that have something to show.
struct YearPicker: View {
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    let year: Int
    let years: ClosedRange<Int>
    let choose: (Int) -> Void
    var body: some View {
        HStack(spacing: 0) {
            RoundIconButton(symbol: "chevron.left") { choose(year - 1) }
                .disabled(year <= years.lowerBound)
                .accessibilityLabel(tr("上一年", "Previous year", "Tahun sebelumnya"))
            Text(String(year))
                .font(.headline).monospacedDigit()
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentTransition(reduceMotion ? .identity : .numericText(value: Double(year)))
                .accessibilityAddTraits(.isHeader)
            RoundIconButton(symbol: "chevron.right") { choose(year + 1) }
                .disabled(year >= years.upperBound)
                .accessibilityLabel(tr("下一年", "Next year", "Tahun seterusnya"))
        }
        .padding(.horizontal, -3)
    }
}

struct SaveActionLabel: View {
    @Environment(\.locale) private var uiLocale
    let saving: Bool
    var body: some View {
        let _ = uiLocale.identifier
        EditorSaveLabel(saving: saving)
    }
}

/// Apple's own Liquid Glass buttons on iOS 26 and later, so presses, highlights and
/// morphing are exactly the system's; standard bordered buttons otherwise.
private struct YueJiPrimaryButton: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @ViewBuilder func body(content: Content) -> some View {
        if #available(iOS 26.0, *), !reduceTransparency {
            content.buttonStyle(.glassProminent)
        } else { content.buttonStyle(.borderedProminent) }
    }
}
/// The quieter choice beside an action ("Not a subscription", "Withdraw"): the same solid capsule, neutral.
private struct YueJiSecondaryButton: ViewModifier {
    func body(content: Content) -> some View {
        content.buttonStyle(YueJiSolidButtonStyle(color: nil))
    }
}
/// The system's own glass button on iOS 26 (bordered before): Delete beside Edit on a payment.
private struct YueJiGlassButton: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @ViewBuilder func body(content: Content) -> some View {
        if #available(iOS 26.0, *), !reduceTransparency {
            content.buttonStyle(.glass)
        } else { content.buttonStyle(.bordered) }
    }
}
extension View {
    /// For Save in a toolbar and Edit on a payment, where the system's own filled button is expected.
    func yuejiPrimaryButton() -> some View { modifier(YueJiPrimaryButton()) }
    func yuejiSecondaryButton() -> some View { modifier(YueJiSecondaryButton()) }
    func yuejiGlassButton() -> some View { modifier(YueJiGlassButton()) }
    /// For an action inside a page ("Create goal", "Add entry", "Edit", "Delete"): a solid capsule softly tinted with
    /// its colour, never a filled blue one, so pages stay calm and every in-page action looks the same.
    func yuejiActionButton(color: Color = IslandTheme.accent) -> some View { buttonStyle(YueJiSolidButtonStyle(color: color)) }
}

/// A solid, quiet button: an opaque capsule with a soft wash of its colour, a thin outline and a coloured label.
/// Readable on glass bars and lists alike, without the weight of a filled button. No colour means a neutral button.
struct YueJiSolidButtonStyle: ButtonStyle {
    var color: Color?
    func makeBody(configuration: Configuration) -> some View {
        YueJiSolidButtonBody(configuration: configuration, color: color)
    }
}

private struct YueJiSolidButtonBody: View {
    @Environment(\.isEnabled) private var enabled
    let configuration: ButtonStyleConfiguration
    let color: Color?
    var body: some View {
        let base: Color = color ?? Color.primary
        let ink: Color = enabled ? base : Color.secondary
        let wash: Double = color == nil ? 0.05 : 0.13
        configuration.label
            .font(.body.weight(.semibold))
            .multilineTextAlignment(.center)
            .foregroundStyle(ink)
            // The vertical part only shows at large text, where a label takes two lines.
            .padding(.horizontal, 16).padding(.vertical, 8)
            .frame(minHeight: 44)
            .background {
                Capsule().fill(Color(uiColor: .secondarySystemGroupedBackground))
                    .overlay(Capsule().fill(base.opacity(enabled ? wash : 0.04)))
                    .overlay(Capsule().strokeBorder(ink.opacity(0.3), lineWidth: 1))
            }
            .opacity(configuration.isPressed ? 0.6 : 1)
            .contentShape(Capsule())
    }
}

private struct YueJiGlassSurface: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @ViewBuilder func body(content: Content) -> some View {
        if reduceTransparency {
            content.background(IslandTheme.card, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        } else if #available(iOS 26.0, *) {
            content.glassEffect(.regular, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        } else {
            content.background(.regularMaterial, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        }
    }
}

// Native matched navigation keeps source identity stable when returning to the list.
private struct YueJiZoomDestination: ViewModifier {
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    let id: String
    let namespace: Namespace.ID
    @ViewBuilder func body(content: Content) -> some View {
        if #available(iOS 18.0, *), !reduceMotion, ElegantMotion.enabled {
            content.navigationTransition(.zoom(sourceID: id, in: namespace))
        } else { content }
    }
}

private struct YueJiZoomSource: ViewModifier {
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    let id: String
    let namespace: Namespace.ID
    /// The source's own corners, for a tile or card, so the page keeps its shape as it grows out of it.
    let cornerRadius: CGFloat?
    @ViewBuilder func body(content: Content) -> some View {
        if #available(iOS 18.0, *), !reduceMotion, ElegantMotion.enabled {
            if let cornerRadius {
                content.matchedTransitionSource(id: id, in: namespace) { source in
                    source.clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                }
            } else {
                content.matchedTransitionSource(id: id, in: namespace)
            }
        } else { content }
    }
}

extension View {
    func yuejiZoom(id: String, namespace: Namespace.ID) -> some View {
        modifier(YueJiZoomDestination(id: id, namespace: namespace))
    }
    func yuejiZoomSource(id: String, namespace: Namespace.ID, cornerRadius: CGFloat? = nil) -> some View {
        modifier(YueJiZoomSource(id: id, namespace: namespace, cornerRadius: cornerRadius))
    }
}

private struct NotificationBannerCard: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let title: String
    var message: String = ""
    var symbol = "checkmark"
    var color = IslandPalette.mint
    let interaction: BannerInteraction
    var actionTitle: String? = nil
    var actionEnabled = true
    var action: (() -> Void)? = nil
    /// The app logo, like a system notification, with the status symbol as a small badge.
    @ViewBuilder private var badge: some View {
        if symbol == "checkmark" {
            status(size: 18, color: color)
                .frame(width: 38, height: 38)
                .background(color.opacity(0.12), in: Circle())
        } else if typeSize.isAccessibilitySize {
            status(size: 20, color: color, font: .title3.weight(.semibold))
                .frame(width: 28, height: 32)
        } else {
            Image("YueJiLogo").resizable().scaledToFit().frame(width: 38, height: 38)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(alignment: .bottomTrailing) {
                    status(size: 9, color: .white)
                        .frame(width: 18, height: 18)
                        .background(Circle().fill(color))
                        .overlay(Circle().strokeBorder(IslandTheme.card, lineWidth: 2))
                        .offset(x: 5, y: 5)
                }
                .padding(.trailing, 4).padding(.bottom, 4)
        }
    }
    /// "Saved" draws its checkmark as the banner appears; other notices show their symbol.
    @ViewBuilder private func status(size: CGFloat, color: Color, font: Font? = nil) -> some View {
        if symbol == "checkmark" {
            DrawnCheckmark(lineWidth: max(1.6, size * 0.2), color: color).frame(width: size, height: size)
        } else {
            Image(systemName: symbol).font(font ?? .system(size: size, weight: .bold)).foregroundStyle(color)
        }
    }
    private var label: some View {
        HStack(alignment: .center, spacing: 12) {
            badge.accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.subheadline.weight(.semibold)).lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                if !message.isEmpty && message != title {
                    Text(message).font(.footnote).foregroundStyle(.secondary).lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
        }.foregroundStyle(.primary).frame(minHeight: 44)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
        HStack(spacing: 4) {
            if let action, actionTitle == nil {
                Button { if interaction.canActivate { action() } } label: { label.contentShape(Rectangle()) }
                    .buttonStyle(.plain).accessibilityLabel(title + (message.isEmpty ? "" : ". " + message))
                    .accessibilityAction { if !interaction.exiting { action() } }
            } else { label.accessibilityElement(children: .ignore).accessibilityLabel(title + (message.isEmpty ? "" : ". " + message)) }
            if !typeSize.isAccessibilitySize { explicitAction }
            Button { if interaction.canActivate { interaction.dismiss?() } } label: {
                Image(systemName: "xmark").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel(tr("关闭提示", "Dismiss notice", "Tutup notis"))
                .accessibilityAction { interaction.dismiss?() }
        }
        if typeSize.isAccessibilitySize { explicitAction.padding(.leading, 40) }
        }.padding(.leading, 12).padding(.trailing, 4).padding(.vertical, 6)
            .modifier(NotificationBannerSurface())
            .accessibilityElement(children: .contain)
            .accessibilityHint(tr("向左、向右或向上滑动可关闭提示。", "Swipe left, right, or up to dismiss.", "Leret ke kiri, kanan atau atas untuk menutup."))
            .accessibilityAction(named: Text(tr("关闭提示", "Dismiss notice", "Tutup notis"))) { interaction.dismiss?() }
            .accessibilityAction(.escape) { interaction.dismiss?() }
    }
    @ViewBuilder private var explicitAction: some View {
        if let actionTitle, let action {
            Button { if interaction.canActivate { action() } } label: {
                Text(actionTitle).font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 8).frame(minWidth: 44, minHeight: 44)
            }.buttonStyle(.plain).foregroundStyle(IslandTheme.accent).disabled(!actionEnabled)
                .accessibilityAction { if actionEnabled && !interaction.exiting { action() } }
        }
    }
}

/// Exactly one presentation layer renders feedback: the top modal, or the main page.
private struct LedgerFeedbackHost: ViewModifier {
    @EnvironmentObject private var model: LedgerModel
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @State private var owner = UUID()
    @State private var splitting: Expense?
    @AppStorage("hideOverviewAmounts") private var hideAmounts = false
    var modal = false
    private var visible: Bool { model.feedbackOwners.isVisible(modal ? owner : nil) }
    private var bannerTransition: AnyTransition {
        reduceMotion ? .opacity : .asymmetric(
            // Drops in from the top, like a system notification.
            insertion: .move(edge: .top).combined(with: .opacity),
            // UIKit has already moved a swiped banner offscreen. Do not run
            // a second directional exit or make the outgoing card reappear.
            removal: .opacity.animation(.easeOut(duration: 0.14)))
    }
    private var topIdentity: String? {
        guard visible, model.didFinishLaunch else { return nil }
        if model.activeBanner == .undo { return model.undoToken.uuidString }
        if let notice = model.foregroundNotice { return notice.id.uuidString }
        if let prompt = model.incomePrompt { return prompt.id.uuidString }
        if model.newTNGCount > 0 { return model.newTNGToken.uuidString }
        if model.undoEntries.isEmpty { return model.savedNotice?.uuidString }
        return nil
    }
    func body(content: Content) -> some View {
        content
            .overlay(alignment: .top) {
                // Keep the navigation bar's Back/Close and trailing buttons fully reachable.
                topBanner.frame(maxWidth: 520).padding(.horizontal, 20).padding(.top, 52)
                    .animation(reduceMotion ? .easeOut(duration: 0.14) : YueJiMotion.banner, value: topIdentity)
            }
            .onAppear { if modal { model.feedbackOwners.present(owner) } }
            .onDisappear {
                guard modal else { return }
                model.feedbackOwners.dismiss(owner)
                // A screen that closed before showing the income amount sheet hands it to the
                // screen now on top, so the request is never left without a presenter.
                if model.allocationRequest?.presenter == owner { model.allocationRequest?.presenter = model.feedbackOwners.modals.last }
            }
            // The income amount sheet opens over the modal screen whose prompt asked for it.
            .sheet(item: modalAllocation) { request in IncomeAllocationSheet(request: request).environmentObject(model) }
            .sheet(item: $splitting) { entry in ExpenseEditor(original: entry, startWithSplit: true).environmentObject(model) }
    }
    private func split(_ entry: Expense?, token: UUID) {
        guard let entry, let current = model.expense(id: entry.id) else { return }
        model.dismissSavedNotice(id: token)
        splitting = current
    }
    private var modalAllocation: Binding<IncomeAllocationRequest?> {
        Binding(get: { modal ? model.allocationRequest.flatMap { $0.presenter == owner ? $0 : nil } : nil },
                set: { if $0 == nil, modal, model.allocationRequest?.presenter == owner { model.allocationRequest = nil } })
    }
    @ViewBuilder private var topBanner: some View {
        if visible, model.didFinishLaunch {
            if model.activeBanner == .undo {
                let token = model.undoToken
                SwipeDismissBanner(onDismiss: { model.dismissDeletionFeedback(id: token) },
                    onInteraction: { model.setBannerInteraction(id: token.uuidString, active: $0) }) { interaction in
                    NotificationBannerCard(title: String(model.undoEntries.count) + tr(" 笔已删除", " deleted", " dipadam"),
                        symbol: "trash", color: IslandPalette.pebble, interaction: interaction,
                        actionTitle: tr("撤销", "Undo", "Batal padam"), actionEnabled: !model.deletionInFlight,
                        action: { Task { await model.undoDeletion() } })
                }.id(token).transition(bannerTransition)
            } else if let notice = model.foregroundNotice {
                SwipeDismissBanner(onDismiss: { model.dismissForegroundNotice(id: notice.id) },
                    onInteraction: { model.setBannerInteraction(id: notice.id.uuidString, active: $0) }) { interaction in
                    VStack(spacing: 4) {
                      NotificationBannerCard(title: notice.title, message: notice.message, symbol: "bell.badge.fill", color: IslandPalette.sky,
                        interaction: interaction, action: notice.destination == nil ? nil : {
                            guard model.foregroundNotice?.id == notice.id, let destination = notice.destination else { return }
                            model.dismissForegroundNotice(id: notice.id)
                            UserDefaults.standard.set(destination, forKey: "pendingNotificationDestination")
                            NotificationCenter.default.post(name: .init("YueJiNotificationDestination"), object: nil)
                        })
                      if let recordID = notice.recordID,
                         let entry = model.ledger.expenses.first(where: { candidate in
                             (notice.kind == "expense" && candidate.id == recordID) ||
                             (notice.kind == "notice" && model.ledger.tngNotices.contains { $0.id == recordID && $0.expenseID == candidate.id })
                         }) {
                          Button(tr("撤销这笔记账", "Undo this entry", "Batalkan rekod ini")) {
                              guard interaction.canActivate, model.foregroundNotice?.id == notice.id else { return }
                              Task {
                                  do {
                                      try await model.deleteExpense(entry)
                                      model.dismissForegroundNotice(id: notice.id)
                                  } catch { model.error = error.localizedDescription }
                              }
                          }.disabled(model.deletionInFlight)
                            .buttonStyle(.bordered).accessibilityIdentifier("automation.undoEntry")
                      }
                    }
                }.id(notice.id).transition(bannerTransition)
            } else if let prompt = model.incomePrompt {
                SwipeDismissBanner(onDismiss: { model.dismissIncomePrompt(id: prompt.id) },
                    onInteraction: { model.setBannerInteraction(id: prompt.id.uuidString, active: $0) }) { interaction in
                    IncomeBudgetPromptCard(prompt: prompt, interaction: interaction)
                }.id(prompt.id).transition(bannerTransition)
            } else if model.newTNGCount > 0 {
                let token = model.newTNGToken
                SwipeDismissBanner(onDismiss: { model.dismissNewTNG(id: token) },
                    onInteraction: { model.setBannerInteraction(id: token.uuidString, active: $0) }) { interaction in
                    NotificationBannerCard(title: model.newTNGCount == 1
                        ? tr("新增 1 笔记录", "1 new record", "1 rekod baharu")
                        : tr("新增 \(model.newTNGCount) 笔记录", LocalizedPhrase("\(model.newTNGCount) new records"), "\(model.newTNGCount) rekod baharu"),
                        message: tr("银行 · TNG", "Bank · TNG", "Bank · TNG"),
                        symbol: "tray.and.arrow.down.fill", color: IslandPalette.lagoon, interaction: interaction, action: {
                            guard model.newTNGToken == token, model.newTNGCount > 0 else { return }
                            model.dismissNewTNG(id: token)
                            NotificationCenter.default.post(name: .init("YueJiShowInbox"), object: nil)
                        })
                }.id(token).transition(bannerTransition)
            } else if model.undoEntries.isEmpty, let token = model.savedNotice {
                SwipeDismissBanner(onDismiss: { model.dismissSavedNotice(id: token) },
                    onInteraction: { model.setBannerInteraction(id: token.uuidString, active: $0) }) { interaction in
                    let shared: Expense? = model.feedbackSplit
                    NotificationBannerCard(title: model.feedbackMessage, message: model.feedbackDetail, interaction: interaction,
                                           actionTitle: shared == nil ? nil : tr("分账", "Split", "Bahagi"),
                                           action: shared == nil ? nil : { split(shared, token: token) })
                }.id(token).transition(bannerTransition)
            }
        }
    }
}

extension View {
    func ledgerFeedback(modal: Bool = false) -> some View { modifier(LedgerFeedbackHost(modal: modal)) }
}

struct AutomaticRecordDeletion: ViewModifier {
    @EnvironmentObject private var model: LedgerModel
    @Environment(\.dismiss) private var dismiss
    let notice: TNGNotice?
    var detail = false
    @State private var confirming = false
    @State private var failure: String?
    private var deleteButton: some View {
        Button(role: .destructive) { confirming = true } label: {
            Label(tr("删除", "Delete", "Padam"), systemImage: "trash")
        }.disabled(notice == nil)
    }
    func body(content: Content) -> some View {
        content
            .toolbar { if detail { ToolbarItem(placement: .topBarTrailing) { deleteButton } } }
            .confirmationDialog(tr("删除这笔自动记录？", "Delete this automatic record?", "Padam rekod automatik ini?"), isPresented: $confirming, titleVisibility: .visible) {
                Button(tr("删除", "Delete", "Padam"), role: .destructive) {
                    guard let notice else { return }
                    Task {
                        do { try await model.deleteAutomaticRecord(notice); if detail { dismiss() } }
                        catch { failure = error.localizedDescription }
                    }
                }
                Button(tr("取消", "Cancel", "Batal"), role: .cancel) {}
            } message: {
                Text(tr("关联消费及其分账、退款会一并删除；此收款生成的还款也会撤销。其他银行的记录不受影响。删除后可撤销。", "Linked expenses, splits and refunds are deleted; repayments created by this receipt are reversed. Other bank records stay. You can undo this deletion.", "Belanja, bahagian dan pulangan berkaitan dipadam; bayaran rakan daripada penerimaan ini dibatalkan. Rekod bank lain kekal. Pemadaman boleh dibatalkan."))
            }
            .alert(tr("无法删除", "Unable to delete", "Tidak dapat memadam"), isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
                Button("OK", role: .cancel) { failure = nil }
            } message: { Text(failure ?? "") }
    }
}

/// Swipe only requests confirmation; the stable list owns the dialog.
struct AutomaticRecordDeleteActions: ViewModifier {
    let request: () -> Void
    func body(content: Content) -> some View {
        content
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                Button(action: request) {
                    Label(tr("删除", "Delete", "Padam"), systemImage: "trash")
                }.tint(IslandPalette.coral)
            }
            .contextMenu {
                Button(tr("删除", "Delete", "Padam"), systemImage: "trash", role: .destructive, action: request)
            }
    }
}
struct AutomaticRecordDeletionConfirmation: ViewModifier {
    @EnvironmentObject private var model: LedgerModel
    @Binding var notice: TNGNotice?
    @State private var failure: String?
    func body(content: Content) -> some View {
        content.confirmationDialog(
            tr("删除这笔自动记录？", "Delete this automatic record?", "Padam rekod automatik ini?"),
            isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } }),
            titleVisibility: .visible, presenting: notice
        ) { selected in
            Button(tr("删除", "Delete", "Padam"), role: .destructive) {
                Task {
                    do { try await model.deleteAutomaticRecord(selected) }
                    catch { failure = error.localizedDescription }
                }
            }
            Button(tr("取消", "Cancel", "Batal"), role: .cancel) {}
        } message: { selected in
            Text(sourceLabel(selected.provider) + " · " + money(selected.cents ?? 0) + "\n" + tr(
                "关联消费及分账、退款会一并删除；此收款生成的还款也会撤销。其他银行记录保留，删除后可撤销。",
                "Linked expenses, splits and refunds are deleted; repayments from this receipt are reversed. Other bank records stay. Deletion can be undone.",
                "Belanja, bahagian dan pulangan berkaitan dipadam; bayaran daripada penerimaan ini dibatalkan. Rekod bank lain kekal. Pemadaman boleh dibatalkan."))
        }
        .alert(tr("无法删除", "Unable to delete", "Tidak dapat memadam"), isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("OK", role: .cancel) { failure = nil }
        } message: { Text(failure ?? "") }
    }
}

struct NotificationDestination: Identifiable {
    let id = UUID()
    let recordID: String
    let kind: String
    let action: String
    /// An old review notification may now refer to a confirmed ledger entry.
    func expenseID(in ledger: Ledger) -> String? {
        let candidate: String?
        if kind == "expense" { candidate = recordID }
        else if kind == "notice" { candidate = ledger.tngNotices.first { $0.id == recordID }?.expenseID }
        else { candidate = nil }
        guard let candidate, ledger.expenses.contains(where: { $0.id == candidate }) else { return nil }
        return candidate
    }
}
struct NotificationDestinationView: View {
    @Environment(\.locale) private var uiLocale
    @EnvironmentObject var model: LedgerModel
    @Environment(\.dismiss) private var dismiss
    let target: NotificationDestination
    var body: some View {
        let _ = uiLocale.identifier
        Group {
            if target.kind == "summary" {
                NavigationStack {
                    List {
                        NavigationLink { LedgerReviewQueue() } label: { Label(tr("待核对", "To review", "Untuk disemak"), systemImage: "checklist") }
                        ForEach(model.ledger.expenses.sorted { $0.date > $1.date }.prefix(30)) { entry in
                            NavigationLink { ExpenseEditor(original: entry) } label: {
                                Text(entry.displayName + " · " + money(entry.cents))
                            }
                        }
                    }.navigationTitle(tr("最近账目", "Recent entries", "Rekod terkini"))
                        .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("完成", "Done", "Selesai"), systemImage: "xmark") { dismiss() } } }
                }
            } else if target.kind == "add" {
                // The budget widget and the Control Center button open a new expense.
                ExpenseEditor(original: nil)
            } else if target.kind == IconShortcut.income.rawValue {
                IncomeEditor()
            } else if target.kind == IconShortcut.transfer.rawValue {
                BankTransferEditor()
            } else if target.kind == IconShortcut.scan.rawValue {
                NavigationStack {
                    ReceiptScanView()
                        .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("取消", "Cancel", "Batal"), systemImage: "xmark") { dismiss() } } }
                }
            } else if target.kind == "review" {
                NavigationStack {
                    MonthlyReviewView(month: MonthlyReviewReminder.previousMonth())
                        .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("完成", "Done", "Selesai"), systemImage: "xmark") { dismiss() } } }
                }
            } else if target.kind == "friend" {
                // A follow-up reminder opens that friend's balance.
                NavigationStack {
                    FriendDetailView(key: target.recordID)
                        .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("完成", "Done", "Selesai"), systemImage: "xmark") { dismiss() } } }
                }
            } else if target.kind == "shopping" {
                // The weekly cheaper-nearby note opens the shopping list.
                NavigationStack {
                    ShoppingListView()
                        .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("完成", "Done", "Selesai"), systemImage: "xmark") { dismiss() } } }
                }
            } else if target.kind == "recurring" {
                // A renewal reminder opens its schedule.
                NavigationStack {
                    RecurringDetailView(ruleID: target.recordID)
                        .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("完成", "Done", "Selesai"), systemImage: "xmark") { dismiss() } } }
                }
            } else if let id = target.expenseID(in: model.ledger), let entry = model.expense(id: id) {
                ExpenseEditor(original: entry)
            } else {
                NavigationStack {
                    Group {
                        if let notice = model.notice(id: target.recordID) {
                            if notice.kind == "incoming" { TNGIncomingView(id: notice.id) }
                            else if ["pending", "transfer"].contains(notice.status) { FinancialNoticeReviewView(id: notice.id) }
                            else { TNGNoticeView(id: notice.id) }
                        } else { Text(tr("这笔记录已删除或清理。", "This record has been deleted or cleared.", "Rekod ini telah dipadam atau dikosongkan.")) }
                    }.toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("完成", "Done", "Selesai"), systemImage: "xmark") { dismiss() } } }
                }
            }
        }.yuejiSheetSurface().ledgerFeedback(modal: true)
    }
}

#if DEBUG
/// Renders the actual screens with isolated sample data; never reads or writes the user's ledger.
private struct YueJiDesignPreviews: PreviewProvider {
    @MainActor static var previews: some View {
        Group {
            DashboardView().preferredColorScheme(.light).previewDisplayName("Overview · Light")
            DashboardView().preferredColorScheme(.dark).previewDisplayName("Overview · Dark")
            ExpensesView().preferredColorScheme(.light).previewDisplayName("Ledger · Light")
            SettingsView().preferredColorScheme(.dark).previewDisplayName("Settings · Dark")
            ExpenseEditor(original: nil).preferredColorScheme(.light).previewDisplayName("New expense · Light")
            ExpenseEditor(original: GuideSample.ledger().expenses.first).preferredColorScheme(.dark).previewDisplayName("Edit expense · Dark")
            ExpenseDetailView(id: "guide-lunch").preferredColorScheme(.dark).previewDisplayName("Entry details · Dark")
            ExpenseEditor(original: nil).environment(\.dynamicTypeSize, .accessibility3).previewDisplayName("New expense · Large text")
            DashboardView().environment(\.dynamicTypeSize, .accessibility3).previewDisplayName("Overview · Large text")
        }.environmentObject(LedgerModel(previewLedger: GuideSample.ledger()))
    }
}
#endif
