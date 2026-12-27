import SwiftUI

/// The opening, "the moon wakes up", about 1.3 s to the reveal the first time each day and 0.9 s after that. 月记 is a
/// moon (月) that is also a month, and a record (记) kept day by day:
///
/// 1. Dusk. The page lights up, a few gold stars come out, and this month's days appear
///    around the centre one by one, clockwise from the 1st, with a gold thread running from
///    the 1st to today, which is a small gold star. Days gone are gold, days to come pale.
/// 2. Moonrise. The moon rises into the middle of the days: still asleep the first time each day, awake after that.
/// 3. Awake. It opens its eyes and its star comes out, while the name settles in beneath it letter by letter, then its
///    line.
/// 4. Named. It cheers, and today's star sends out one ripple.
///
/// The name and its line are at rest before the app is built behind them: the screen can stand still for a moment then,
/// and must not be caught with half a name on it.
///
/// Once the ledger has loaded, MainView reveals the app through the moon: it opens like
/// an iris past the screen's corners behind a fading gold rim (`AnyTransition.openingIris`),
/// while the moon itself flies to its place beside the Overview's total (`MoonStage`).
/// With Animations off or Reduce Motion the finished picture shows at once and fades.
struct OpeningAnimationView: View {
    @Environment(\.locale) private var uiLocale
    var sound = true
    /// Whether the ledger has loaded. The reveal waits for it, so it never opens onto a blank screen.
    var ready = true
    /// The moon leaves for the Overview, so this one makes way for it as the reveal starts.
    var handsOver = false
    /// Tapped away before its end.
    var skipped = false
    var onFinished: () -> Void
    @Environment(\.scenePhase) private var phase
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("playfulAnimations") private var playful = true
    @State private var playedSound = false
    @State private var stage = OpeningStage.start
    @State private var twinkling = false
    @State private var finished = false
    /// Mirrors `ready` so the running sequence sees updates while it waits.
    @State private var ledgerReady = false
    /// True from the moment the reveal starts (or the opening ends).
    @State private var revealed = false
    /// This month, read once: the dial must not change under the animation at midnight.
    @State private var month = OpeningMonth()
    /// Whether the moon still sleeps as it rises: the first time each day.
    @State private var asleep = OpeningDay.first
    @State private var hops = 0
    private var animates: Bool { playful && !reduceMotion }
    /// The app is being revealed: the words go out first, so that they never lie across the page's own.
    private var leaving: Bool { revealed || (skipped && ready) }
    /// The step to draw: without animation, the finished picture straight away.
    private var shown: OpeningStage { animates ? stage : .named }

    /// The moon's width, and the radius of the ring of days around it.
    private static let moonSize: CGFloat = MoonStage.openingSize
    private static let ringRadius: CGFloat = 122

    var body: some View {
        let _ = uiLocale.identifier
        ZStack {
            Color("LaunchBackground")
            // The tabs' lit page, so the opening hands over to the Overview seamlessly.
            AmbientGlowBackdrop()
                .opacity(shown >= .dusk ? 1 : 0)
                .animation(.smooth(duration: 0.5), value: shown)
            moonlight
            stars
            worldWelcome.modifier(OpeningWords(leaving: leaving && animates))
            ZStack {
                dial.modifier(OpeningWords(leaving: leaving && animates))
                moon
                VStack(spacing: 6) {
                    wordmark
                    tagline
                }
                .offset(y: Self.ringRadius + 50)
                .modifier(OpeningWords(leaving: leaving && animates))
            }
        }
        .ignoresSafeArea()
        // Skipping is handled by MainView: this layer never takes touches.
        .onChange(of: ready, initial: true) { _, value in ledgerReady = value }
        .task {
            // Finishing the optional opening must not depend on scene callbacks.
            // Give the initial frame time to appear without blocking the UI.
            do {
                try await Task.sleep(for: .milliseconds(30))
                guard animates else {
                    try await Task.sleep(for: .milliseconds(100))
                    finish(); return
                }
                // Each layer animates its own part of every step (see the views below).
                stage = .dusk
                if sound { Feedback.expectOpening() }
                try await Task.sleep(for: .milliseconds(asleep ? 150 : 90))
                stage = .moonrise
                // It swells as the moon rises; its second note falls on the moon opening its eyes.
                greet()
                try await Task.sleep(for: .milliseconds(asleep ? 400 : 200))
                stage = .awake
                OpeningDay.seen()
                try await Task.sleep(for: .milliseconds(200))
                // On its own beat: a step changing at the same moment would replace the
                // repeating twinkle with that step's one-off animation.
                twinkling = true
                try await Task.sleep(for: .milliseconds(asleep ? 160 : 40))
                stage = .named
                hops += 1
                try await Task.sleep(for: .milliseconds(340))
                // Hold while the ledger loads: the reveal only opens onto real content.
                while !ledgerReady { try await Task.sleep(for: .milliseconds(50)) }
                finish()
            } catch { return }
        }
        .task(id: phase) {
            // Sound still waits for foreground activation; screen readiness does not.
            if phase == .active, stage >= .moonrise || !animates { greet() }
        }
        .accessibilityElement(children: .ignore).accessibilityLabel(tr("MoneyTrack", "MoneyTrack", "MoneyTrack"))
        .accessibilityAction { finish() }
        // Once the app is being revealed, leave the accessibility tree immediately. Otherwise
        // the full-screen element lingers during the reveal and makes the newly mounted
        // toolbar (Add Entry) look covered to accessibility hit-testing and UI tests.
        .accessibilityHidden(revealed)
    }

    /// The opening's one sound and touch.
    private func greet() {
        guard sound, !playedSound, UIApplication.shared.applicationState == .active else { return }
        playedSound = true
        Feedback.play(.opening)
    }

    private func finish() {
        guard !finished else { return }
        finished = true
        revealed = true
        onFinished()
    }

    // MARK: Sky

    /// Decorative greetings and currency codes only, never quotes or exchange rates.
    /// Kept outside the central moon and name, with no network work or extra launch delay.
    private var worldWelcome: some View {
        GeometryReader { geometry in
            let compact = geometry.size.height < 600
            VStack(spacing: 14) {
                HStack(spacing: 14) {
                    welcomeWord("你好", index: 0)
                    welcomeWord("Hello", index: 1)
                    welcomeWord("Selamat datang", index: 2)
                }
                HStack(spacing: 14) {
                    welcomeWord("こんにちは", index: 3)
                    welcomeWord("Hola", index: 4)
                    welcomeWord("مرحبا", index: 5)
                }
                if !compact {
                    HStack(spacing: 14) {
                        welcomeWord("Bonjour", index: 6)
                        welcomeWord("안녕하세요", index: 7)
                        welcomeWord("नमस्ते", index: 8)
                    }
                }
            }
            .font(.system(size: compact ? 12 : 15, weight: .medium))
            .minimumScaleFactor(0.7)
            .lineLimit(1)
            .frame(maxWidth: 360)
            .padding(.horizontal, 20)
            .position(x: geometry.size.width / 2, y: geometry.size.height / 2 - (compact ? 180 : 226))

            HStack(spacing: 9) {
                ForEach(Array(["MYR", "USD", "EUR", "JPY", "GBP"].enumerated()), id: \.offset) { index, code in
                    Text(verbatim: code)
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .padding(.horizontal, 10).padding(.vertical, 7)
                        .background(IslandTheme.accent.opacity(scheme == .dark ? 0.18 : 0.09), in: Capsule())
                        .foregroundStyle(IslandTheme.accent)
                        .opacity(shown >= .awake ? 1 : 0)
                        .offset(y: shown >= .awake ? 0 : 12)
                        .animation(animates ? .smooth(duration: 0.4).delay(Double(index) * 0.05) : nil, value: shown)
                }
            }
            .frame(maxWidth: geometry.size.width - 32)
            .position(x: geometry.size.width / 2, y: geometry.size.height / 2 + (compact ? 240 : 268))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func welcomeWord(_ text: String, index: Int) -> some View {
        Text(verbatim: text)
            .foregroundStyle(index % 3 == 0 ? IslandTheme.accent : Color.secondary)
            .opacity(shown >= .dusk ? 0.85 : 0)
            .offset(y: shown >= .dusk ? 0 : 10)
            .blur(radius: shown >= .dusk ? 0 : 3)
            .animation(animates ? .smooth(duration: 0.5).delay(Double(index) * 0.045) : nil, value: shown)
    }

    /// A soft blue glow behind the moon, like moonlight on haze, and gold once it is awake.
    private var moonlight: some View {
        ZStack {
            Circle()
                .fill(RadialGradient(colors: [IslandTheme.accent.opacity(scheme == .dark ? 0.32 : 0.18), IslandTheme.accent.opacity(0)],
                                     center: .center, startRadius: 0, endRadius: 190))
                .frame(width: 380, height: 380)
                .scaleEffect(shown >= .moonrise ? 1 : 0.6)
                .opacity(shown >= .moonrise ? 1 : 0)
            MoonGlow(size: 252)
                .scaleEffect(shown >= .awake ? 1 : 0.7)
                .opacity(shown >= .awake ? (leaving && handsOver ? 0 : 1) : 0)
        }
        .animation(.smooth(duration: 0.8), value: shown)
        .accessibilityHidden(true)
    }

    private var stars: some View {
        ZStack {
            ForEach(OpeningStar.all) { star in
                StarShape()
                    .fill(OpeningPalette.star(scheme))
                    .frame(width: star.size * 1.3, height: star.size * 1.47)
                    .scaleEffect(shown >= .dusk ? 1 : 0.2)
                    .opacity(shown >= .dusk ? (twinkling ? star.glow * 0.35 : star.glow) : 0)
                    .offset(x: star.x, y: star.y)
                    .animation(.smooth(duration: 0.5).delay(star.delay), value: shown)
                    // A slow, uneven twinkle once the name is in.
                    .animation(.easeInOut(duration: star.twinkle).repeatForever(autoreverses: true).delay(star.delay), value: twinkling)
            }
        }
        .accessibilityHidden(true)
    }

    // MARK: The days of the month

    /// The month around the moon: one bead per day, clockwise from the 1st at the top, a
    /// gold thread from the 1st to today, and today as a star.
    private var dial: some View {
        let sweep = 0.42 / Double(month.days)
        return ZStack {
            Circle()
                .trim(from: 0, to: shown >= .dusk ? month.thread : 0)
                .stroke(StarGold.thread, style: StrokeStyle(lineWidth: 2.6, lineCap: .round))
                .frame(width: Self.ringRadius * 2, height: Self.ringRadius * 2)
                .rotationEffect(.degrees(-90))
                .animation(.easeInOut(duration: 0.75).delay(0.08), value: shown)
            ForEach(Array(1...month.days), id: \.self) { day in
                let isToday = day == month.today
                Group {
                    if isToday {
                        GoldStar().frame(width: 20, height: 22.6)
                            // Upright wherever on the ring it stands.
                            .rotationEffect(.degrees(-month.angle(of: day)))
                    } else if day < month.today {
                        Circle().fill(StarGold.deep).frame(width: 7, height: 7)
                    } else {
                        Circle().fill(Color.primary.opacity(0.14)).frame(width: 5, height: 5)
                    }
                }
                .scaleEffect(shown >= .dusk ? 1 : 0.1)
                .opacity(shown >= .dusk ? 1 : 0)
                .animation(.spring(duration: 0.38, bounce: 0.35).delay(Double(day - 1) * sweep), value: shown)
                .offset(y: -Self.ringRadius)
                .rotationEffect(.degrees(month.angle(of: day)))
            }
            // Today's ripple once the name is in.
            Circle()
                .stroke(OpeningPalette.gold, lineWidth: 1)
                .frame(width: 10, height: 10)
                .scaleEffect(shown >= .named ? 3.2 : 1)
                .opacity(shown >= .named ? 0 : (shown >= .awake ? 0.9 : 0))
                .animation(shown >= .named ? .easeOut(duration: 0.7) : .smooth(duration: 0.3), value: shown)
                .offset(y: -Self.ringRadius)
                .rotationEffect(.degrees(month.angle(of: month.today)))
        }
        .frame(width: Self.ringRadius * 2 + 16, height: Self.ringRadius * 2 + 16)
        .accessibilityHidden(true)
    }

    // MARK: The moon

    /// Asleep, then awake and looking for its star, then glad to see you.
    private var mood: MoonMood {
        guard animates else { return .happy }
        if stage >= .named { return .cheer }
        if stage >= .awake { return asleep ? .curious : .happy }
        return asleep ? .sleepy : .happy
    }
    /// The moon rises from below, and wakes.
    private var moon: some View {
        let up: Bool = shown >= .moonrise
        return MoonFriend(mood: mood, size: Self.moonSize, hops: hops, high: 0.55, star: shown >= .awake, lively: false,
                          face: MoonFace.scale(for: Self.moonSize))
            .scaleEffect(up ? 1 : 0.6)
            .offset(y: up ? 0 : 74)
            .opacity(up ? 1 : 0)
            .animation(.spring(duration: 0.66, bounce: 0.2), value: up)
            .opacity(leaving && handsOver ? 0 : 1)
            // The moon that flies is already drawn over it.
            .animation(.linear(duration: 0.06), value: leaving)
            .accessibilityHidden(true)
    }

    // MARK: The name

    /// The name, its letters settling in one after another out of a soft blur.
    private var wordmark: some View {
        let letters = Array(tr("MoneyTrack", "MoneyTrack", "MoneyTrack")).map(String.init)
        let named: Bool = shown >= .awake
        return HStack(spacing: AppLanguage.code == "zh" ? 4 : 0) {
            ForEach(Array(letters.enumerated()), id: \.offset) { index, letter in
                Text(letter)
                    .blur(radius: named ? 0 : 8)
                    .offset(y: named ? 0 : 10)
                    .opacity(named ? 1 : 0)
                    .animation(.smooth(duration: 0.38).delay(0.08 + Double(index) * 0.045), value: named)
            }
        }
        .font(.system(size: 34, weight: .bold))
        .foregroundStyle(.primary)
    }

    /// The app's line, as on its Settings card.
    private var tagline: some View {
        Text(tr("让每一笔，都清楚。", "Clarity in every entry.", "Jelas dalam setiap rekod."))
            .font(.subheadline)
            .tracking(0.4)
            .foregroundStyle(.secondary)
            .opacity(shown >= .awake ? 1 : 0)
            .offset(y: shown >= .awake ? 0 : 6)
            .animation(.smooth(duration: 0.4).delay(0.2), value: shown >= .awake)
    }
}

/// The opening's steps, in order.
private enum OpeningStage: Int, Comparable {
    /// The first frame: only the background, as the system launch screen.
    case start
    /// The page lights, stars come out and the month's days appear around the centre.
    case dusk
    /// The moon rises into the middle of the days.
    case moonrise
    /// It opens its eyes, and the name and its line settle beneath it.
    case awake
    /// All of it is there; the moon cheers and today's star ripples.
    case named
    static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// The moon wakes up once a day; after that it is awake already, and the opening is shorter.
private enum OpeningDay {
    private static let key = "opening.wokeDay"
    static var first: Bool { UserDefaults.standard.integer(forKey: key) != DayNumber.of(Date()) }
    static func seen() { UserDefaults.standard.set(DayNumber.of(Date()), forKey: key) }
}

/// This month on the opening's dial.
private struct OpeningMonth {
    let days: Int
    /// Today's day of the month, from 1.
    let today: Int
    init(date: Date = Date(), calendar: Calendar = .app) {
        let count = calendar.range(of: .day, in: .month, for: date)?.count ?? 30
        days = max(count, 1)
        today = min(max(calendar.component(.day, from: date), 1), days)
    }
    /// A day's place on the dial: degrees clockwise from twelve o'clock.
    func angle(of day: Int) -> Double { Double(day - 1) / Double(days) * 360 }
    /// How far round the thread runs: from the 1st to today.
    var thread: CGFloat { CGFloat(today - 1) / CGFloat(days) }
}

/// One star of the opening's sky, placed from the centre.
private struct OpeningStar: Identifiable {
    let id: Int
    let x: CGFloat
    let y: CGFloat
    let size: CGFloat
    /// Resting brightness.
    let glow: Double
    let delay: Double
    /// Seconds for one twinkle.
    let twinkle: Double
    static let all = [
        OpeningStar(id: 0, x: -134, y: -232, size: 10, glow: 0.9, delay: 0.02, twinkle: 1.6),
        OpeningStar(id: 1, x: 122, y: -190, size: 7, glow: 0.7, delay: 0.12, twinkle: 1.2),
        OpeningStar(id: 2, x: -58, y: -300, size: 5, glow: 0.55, delay: 0.2, twinkle: 1.9),
        OpeningStar(id: 3, x: 156, y: -36, size: 6, glow: 0.6, delay: 0.08, twinkle: 1.4),
        OpeningStar(id: 4, x: -160, y: 40, size: 6, glow: 0.6, delay: 0.16, twinkle: 1.7),
        OpeningStar(id: 5, x: 110, y: 250, size: 8, glow: 0.75, delay: 0.24, twinkle: 1.3),
        OpeningStar(id: 6, x: -118, y: 284, size: 5, glow: 0.5, delay: 0.3, twinkle: 2.0),
    ]
}

/// A four-pointed sparkle with softly curved sides.
struct OpeningSparkle: Shape {
    func path(in rect: CGRect) -> Path {
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let r = min(rect.width, rect.height) / 2
        let w = r * 0.26
        var path = Path()
        path.move(to: CGPoint(x: c.x, y: c.y - r))
        path.addQuadCurve(to: CGPoint(x: c.x + r, y: c.y), control: CGPoint(x: c.x + w, y: c.y - w))
        path.addQuadCurve(to: CGPoint(x: c.x, y: c.y + r), control: CGPoint(x: c.x + w, y: c.y + w))
        path.addQuadCurve(to: CGPoint(x: c.x - r, y: c.y), control: CGPoint(x: c.x - w, y: c.y + w))
        path.addQuadCurve(to: CGPoint(x: c.x, y: c.y - r), control: CGPoint(x: c.x - w, y: c.y - w))
        path.closeSubpath()
        return path
    }
}

/// The icon's colours, shared by the opening and its reveal.
private enum OpeningPalette {
    static let gold = MoonGold.gradient
    /// Warm white stars at night, deeper gold ones on the light page.
    static func star(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 1, green: 236 / 255, blue: 190 / 255) : Color(red: 226 / 255, green: 160 / 255, blue: 70 / 255)
    }
}

// MARK: - The moon as a loading indicator

/// The moon in miniature while something loads: it waxes and wanes on a slow loop. Still, a little past half, with
/// Reduce Motion or Animations off.
struct WaxingMoonIndicator: View {
    var size: CGFloat = 28
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var waxed = false
    var body: some View { RingSpinner(size: size) }
}

// MARK: - The reveal

/// The opening's words and days go out quickly as the app is revealed.
private struct OpeningWords: ViewModifier {
    let leaving: Bool
    func body(content: Content) -> some View {
        content.opacity(leaving ? 0 : 1).animation(.easeOut(duration: 0.18), value: leaving)
    }
}

extension AnyTransition {
    /// The opening's exit: the app appears through the moon, which opens like an iris past
    /// the screen's corners behind a fading gold rim, as the opening drifts slightly closer.
    static var openingIris: AnyTransition {
        .modifier(active: OpeningIris(progress: 1), identity: OpeningIris(progress: 0))
            .animation(.easeInOut(duration: 0.62))
    }
}

/// A hole in the opening, centred on the moon, from closed (0) to past the corners (1).
private struct OpeningIris: ViewModifier, Animatable {
    var progress: Double
    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }
    func body(content: Content) -> some View {
        content
            .scaleEffect(1 + 0.08 * progress)
            .mask {
                OpeningIrisMask(progress: progress)
                    .fill(style: FillStyle(eoFill: true))
                    .ignoresSafeArea()
            }
            .overlay {
                GeometryReader { proxy in
                    let radius = OpeningIrisMask.reach(proxy.size) * CGFloat(progress)
                    Circle()
                        .stroke(OpeningPalette.gold, lineWidth: 2.5)
                        .frame(width: radius * 2, height: radius * 2)
                        .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
                }
                .ignoresSafeArea()
                // Nothing at either end; brightest halfway.
                .opacity(sin(progress * .pi) * 0.85)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
    }
}

/// The whole screen and then some, less a circle at the centre: filled even-odd, it keeps
/// everything outside the circle.
private struct OpeningIrisMask: Shape {
    var progress: Double
    /// From the centre to just past the corners.
    static func reach(_ size: CGSize) -> CGFloat {
        (size.width * size.width + size.height * size.height).squareRoot() / 2 + 8
    }
    func path(in rect: CGRect) -> Path {
        var path = Path(rect.insetBy(dx: -80, dy: -80))
        let radius = Self.reach(rect.size) * CGFloat(min(max(progress, 0), 1))
        if radius > 0 {
            path.addEllipse(in: CGRect(x: rect.midX - radius, y: rect.midY - radius, width: radius * 2, height: radius * 2))
        }
        return path
    }
}

// MARK: - Since 3.0.0

/// The app opens: its icon and its name, then the app. Silent, and over in half a second once the ledger is read.
struct BrandOpeningView: View {
    /// Whether the ledger has loaded. It never opens onto a blank page.
    var ready = true
    var onFinished: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("playfulAnimations") private var playful = true
    @State private var shown = false
    @State private var finished = false
    /// Mirrors `ready`, so that the running task sees it change.
    @State private var loaded = false
    private var moves: Bool { playful && !reduceMotion }
    var body: some View {
        ZStack {
            Color("LaunchBackground")
            VStack(spacing: 16) {
                AppIconPicture(size: 92)
                Text("MoneyTrack").font(.title2.weight(.bold))
            }
            .scaleEffect(shown || !moves ? 1 : 0.92)
            .opacity(shown || !moves ? 1 : 0)
        }
        .ignoresSafeArea()
        .onChange(of: ready, initial: true) { _, now in loaded = now }
        .task {
            withAnimation(moves ? .smooth(duration: 0.3) : nil) { shown = true }
            do {
                try await Task.sleep(for: .milliseconds(moves ? 520 : 130))
                while !loaded { try await Task.sleep(for: .milliseconds(50)) }
                finish()
            } catch { return }
        }
        .accessibilityElement(children: .ignore).accessibilityLabel("MoneyTrack")
        .accessibilityAction { finish() }
        .accessibilityHidden(finished)
    }
    private func finish() {
        guard !finished else { return }
        finished = true
        onFinished()
    }
}
