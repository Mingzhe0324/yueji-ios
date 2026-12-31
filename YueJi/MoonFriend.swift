import SwiftUI

/// The app's own smiling moon, alive: it breathes, blinks and looks about, cheers when something was saved, wonders at an
/// empty page and sleeps at night. Its body is a picture and its face is drawn from a few numbers, so one expression
/// grows out of another. It always says something that is true, never moves in the way, and with Reduce Motion or
/// Animations off it stands still with the same face.

// MARK: - The moon

/// What the moon does in one hop: down, up with a stretch, a soft landing. Its star follows a moment later.
private struct MoonHop {
    var lift: Double = 0
    var squash: Double = 0
    var star: Double = 0
}

struct MoonFriend: View {
    var mood: MoonMood = .happy
    /// The width of its box. The moon itself takes seven eighths of it and its star the rest.
    var size: CGFloat = 112
    /// Goes up each time it is to hop.
    var hops: Int = 0
    /// How high: 1 is a good jump.
    var high: Double = 1
    /// Whether its star is out.
    var star = true
    /// Where it looks while something holds its attention, in the drawing's units.
    var look: CGPoint = .zero
    /// Whether it breathes, blinks and looks about by itself while it is in view.
    var lively = true
    /// The size of its face; worked out from its own size unless given.
    var face: Double? = nil
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase
    @Environment(\.ambientActive) private var active
    @State private var visible = false
    @State private var shut = false
    @State private var winking = false
    @State private var glance: CGPoint = .zero
    /// Nothing has happened for a while: it still blinks and looks about, but its breathing, which keeps the phone drawing
    /// sixty times a second, waits until something does.
    @State private var settled = false
    @State private var stirred = Date()
    private static let patience: Double = 40

    private static let middle = UnitPoint(x: 366 / 732, y: 420 / 730)
    nonisolated private static let feet = UnitPoint(x: 366 / 732, y: 712 / 730)
    /// Height for a width: the drawing's box is 832 by 830 units, with the body 50 from its left and 70 from its top.
    static func height(_ width: CGFloat) -> CGFloat { width * 830 / 832 }
    private var picture: String { size <= 44 ? "MoonFriend/small" : (size <= 136 ? "MoonFriend/medium" : "MoonFriend/large") }

    private struct Life: Equatable { let moving: Bool; let mood: MoonMood }
    private var moving: Bool {
        lively && visible && active && phase == .active && !reduceMotion && !ProcessInfo.processInfo.isLowPowerModeEnabled && !UserDefaults.standard.bool(forKey: "previewStill")
    }
    private var breathing: Bool { moving && !settled }
    private var pose: MoonPose {
        var pose = MoonPose.of(mood)
        if shut { pose.open = 0 }
        if winking { pose.wink = 1 }
        pose.lookX += Double(look.x + glance.x)
        pose.lookY += Double(look.y + glance.y)
        return pose
    }
    /// To and fro for as long as it lives; back to rest when it stops.
    private func loop(_ seconds: Double) -> Animation {
        breathing ? .easeInOut(duration: seconds).repeatForever(autoreverses: true) : .smooth(duration: 0.4)
    }

    var body: some View {
        let k: CGFloat = size / 832
        ZStack(alignment: .topLeading) {
            moon
                .frame(width: 732 * k, height: 730 * k)
                .keyframeAnimator(initialValue: MoonHop(), trigger: reduceMotion ? 0 : hops) { view, hop in
                    view
                        .scaleEffect(x: 1 + 0.5 * hop.squash, y: 1 - 0.5 * hop.squash, anchor: Self.feet)
                        .offset(y: CGFloat(hop.lift) * k)
                } keyframes: { _ in
                    KeyframeTrack(\.squash) {
                        CubicKeyframe(0.17 * high, duration: 0.11)
                        CubicKeyframe(-0.1 * high, duration: 0.1)
                        CubicKeyframe(0, duration: 0.12)
                        CubicKeyframe(0.11 * high, duration: 0.1)
                        SpringKeyframe(0, duration: 0.5, spring: Spring(duration: 0.34, bounce: 0.5))
                    }
                    KeyframeTrack(\.lift) {
                        LinearKeyframe(0, duration: 0.11)
                        CubicKeyframe(-58 * high, duration: 0.15)
                        CubicKeyframe(0, duration: 0.15)
                        LinearKeyframe(0, duration: 0.4)
                    }
                }
                .offset(x: 50 * k, y: 70 * k)
            companion(k)
        }
        .frame(width: size, height: Self.height(size), alignment: .topLeading)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear { visible = true }
        .onDisappear { visible = false }
        .onChange(of: hops) { _, _ in stir() }
        .task(id: Life(moving: moving, mood: mood)) { await live() }
    }

    /// The body with its face: leaning with its mood, breathing, and swaying a little.
    private var moon: some View {
        let mine: MoonPose = MoonPose.of(mood)
        // Asleep it breathes slower and deeper.
        let deep: Double = mood == .sleepy ? 1.7 : 1
        return ZStack {
            Image(picture).resizable().interpolation(.high)
            MoonFace(pose: pose, scale: face ?? MoonFace.scale(for: size))
                // Its face turns a little further than its body as the phone leans: that makes it round.
                .modifier(TiltDepth(points: lively ? size * 0.022 : 0))
        }
        .animation(reduceMotion ? nil : .spring(duration: 0.42, bounce: 0.2), value: mood)
        .animation(reduceMotion ? nil : .spring(duration: 0.3, bounce: 0.1), value: look)
        .animation(loop(2.6)) { $0.rotationEffect(.degrees(breathing ? 1.2 : -1.2), anchor: Self.middle) }
        .rotationEffect(.degrees(mine.tilt), anchor: Self.middle)
        .scaleEffect(x: 1, y: 1 - 0.02 * mine.sag, anchor: Self.feet)
        .animation(reduceMotion ? nil : .spring(duration: 0.6, bounce: 0.46), value: mood)
        .animation(loop(mood == .sleepy ? 2.6 : 1.9)) {
            $0.scaleEffect(x: breathing ? 1 - 0.012 * deep : 1, y: breathing ? 1 + 0.024 * deep : 1, anchor: Self.feet)
        }
    }

    /// Its star, in the bay of the crescent: it bobs and twinkles, and turns once around when the moon hops.
    private func companion(_ k: CGFloat) -> some View {
        GoldStar()
            .frame(width: 156 * k, height: 176 * k)
            .rotationEffect(.degrees(Double(reduceMotion ? 0 : hops) * 360))
            .animation(.spring(duration: 0.95, bounce: 0.24), value: hops)
            .animation(loop(1.45)) { $0.scaleEffect(breathing ? 1.05 : 0.98) }
            .animation(loop(2.2)) { $0.rotationEffect(.degrees(breathing ? 6 : -4)).offset(y: (breathing ? 10 : -8) * k) }
            .keyframeAnimator(initialValue: MoonHop(), trigger: reduceMotion ? 0 : hops) { view, hop in
                view.offset(y: CGFloat(hop.star) * k)
            } keyframes: { _ in
                KeyframeTrack(\.star) {
                    LinearKeyframe(0, duration: 0.15)
                    CubicKeyframe(18 * high, duration: 0.07)
                    CubicKeyframe(-84 * high, duration: 0.18)
                    SpringKeyframe(0, duration: 0.7, spring: Spring(duration: 0.45, bounce: 0.45))
                }
            }
            .scaleEffect(star ? 1 : 0.02)
            .opacity(star ? 1 : 0)
            .animation(reduceMotion ? nil : .spring(duration: 0.55, bounce: 0.5), value: star)
            // Nearest of all, so it moves the most.
            .modifier(TiltDepth(points: lively ? size * 0.05 : 0))
            .position(x: 565 * k, y: 284 * k)
    }

    /// What it does by itself: it blinks, sometimes twice, looks about, and now and then up at its star.
    private func live() async {
        guard moving else { rest(); return }
        stir()
        while !Task.isCancelled {
            do { try await Task.sleep(for: .seconds(Double.random(in: 1.8...4.4))) } catch { rest(); return }
            if !settled && Date().timeIntervalSince(stirred) > Self.patience { settled = true }
            guard MoonPose.of(mood).open > 0.5 else { continue }
            switch look == .zero ? Int.random(in: 0..<10) : 9 {
            case 0, 1:
                let away = CGPoint(x: Bool.random() ? 9 : -9, y: Double.random(in: -5...3))
                await look(away, for: Double.random(in: 0.8...1.5))
            case 2: await look(CGPoint(x: 11, y: -12), for: 1.2)
            case 3: await blink(); await blink()
            default: await blink()
            }
        }
        rest()
    }
    private func rest() {
        shut = false; winking = false; glance = .zero
    }
    /// Something happened to it: it breathes again.
    private func stir() {
        stirred = Date()
        if settled { settled = false }
    }
    private func blink() async {
        withAnimation(.easeOut(duration: 0.07)) { shut = true }
        try? await Task.sleep(for: .milliseconds(95))
        withAnimation(.easeOut(duration: 0.13)) { shut = false }
        try? await Task.sleep(for: .milliseconds(180))
    }
    /// Eyes go first with a blink, as people's do.
    private func look(_ place: CGPoint, for seconds: Double) async {
        withAnimation(.spring(duration: 0.3, bounce: 0.1)) { glance = place }
        try? await Task.sleep(for: .seconds(seconds))
        withAnimation(.easeOut(duration: 0.07)) { shut = true }
        try? await Task.sleep(for: .milliseconds(95))
        withAnimation(.spring(duration: 0.3, bounce: 0.1)) { glance = .zero; shut = false }
    }
}

extension View {
    /// What a tap on the moon does. The moon takes no touches itself, so that it never covers what it stands on.
    func moonTap(_ action: @escaping () -> Void) -> some View {
        overlay { Color.clear.contentShape(Rectangle()).onTapGesture(perform: action) }
    }
}

/// Moonlight on haze: a soft gold round behind the moon, a little brighter as it breathes in.
struct MoonGlow: View {
    /// From edge to edge. A list row cuts off whatever leaves it, so the space around the moon has to hold all of it.
    let size: CGFloat
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let dark: Bool = scheme == .dark
        let gold: Color = dark ? Color(red: 1, green: 216 / 255, blue: 122 / 255) : Color(red: 1, green: 226 / 255, blue: 138 / 255)
        let strong: Double = dark ? 0.34 : 0.62
        Circle()
            .fill(RadialGradient(stops: [
                Gradient.Stop(color: gold.opacity(strong), location: 0),
                Gradient.Stop(color: gold.opacity(strong * 0.92), location: 0.4),
                Gradient.Stop(color: gold.opacity(strong * 0.34), location: 0.72),
                Gradient.Stop(color: gold.opacity(0), location: 1),
            ], center: .center, startRadius: 0, endRadius: size / 2))
            .frame(width: size, height: size)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

// MARK: - Sparks

/// Where a burst of sparks flies: to where no word stands.
enum SparkWay {
    case around, up, left, right
    /// Along a row, to both sides of it.
    case sides
    /// Up and down, along the edge of a card.
    case edge

    /// The way one of so many takes, clockwise from the right.
    func angle(_ index: Int, of count: Int) -> Double {
        let part: Double = Double(index) / Double(max(1, count - 1)) - 0.5
        switch self {
        case .around: return Double(index) / Double(max(1, count)) * 2 * Double.pi + 0.3
        case .up: return -0.5 * Double.pi + 1.1 * Double.pi * part
        case .left: return Double.pi + 0.86 * Double.pi * part
        case .right: return 0.86 * Double.pi * part
        case .sides: return (index / 2 % 2 == 0 ? 0 : Double.pi) + 0.7 * part
        case .edge: return (index % 2 == 0 ? -0.5 : 0.5) * Double.pi + 0.4 * part
        }
    }
}

/// Small stars and dots leaving a point, once for each beat: where a star lands or is earned.
struct SparkBurst: View {
    /// Goes up each time.
    let beat: Int
    var reach: CGFloat = 34
    var count = 9
    var way: SparkWay = .around
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @State private var spread: Double = 1
    var body: some View {
        SparkRing(spread: spread, count: count, reach: reach, way: way)
            .frame(width: reach * 2 + 18, height: reach * 2 + 18)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .onChange(of: beat) { _, _ in
                guard !reduceMotion else { return }
                var still = Transaction(animation: nil)
                still.disablesAnimations = true
                withTransaction(still) { spread = 0 }
                withAnimation(.linear(duration: 0.66)) { spread = 1 }
            }
    }
}

private struct SparkRing: View, Animatable {
    var spread: Double
    let count: Int
    let reach: CGFloat
    let way: SparkWay
    var animatableData: Double {
        get { spread }
        set { spread = newValue }
    }
    var body: some View {
        Canvas { context, size in
            guard spread > 0.001, spread < 0.999 else { return }
            let out: Double = 1 - pow(1 - spread, 2.4)
            for index in 0..<count {
                let large: Bool = index % 2 == 0
                let angle: Double = way.angle(index, of: count)
                let far: CGFloat = reach * CGFloat(out) * (large ? 1 : 0.68)
                let place = CGPoint(x: size.width / 2 + CGFloat(cos(angle)) * far, y: size.height / 2 + CGFloat(sin(angle)) * far)
                let left: Double = 1 - spread
                if large {
                    StarGold.draw(in: context, at: place, size: 12 * CGFloat(0.35 + 0.65 * left), turn: spread * 120, opacity: min(1, left * 1.6))
                } else {
                    let dot: CGFloat = 4.5 * CGFloat(0.3 + 0.7 * left)
                    context.fill(Path(ellipseIn: CGRect(x: place.x - dot / 2, y: place.y - dot / 2, width: dot, height: dot)),
                                 with: .color(StarGold.deep.opacity(min(1, left * 1.6))))
                }
            }
        }
    }
}

// MARK: - The Overview's moon

/// Something the moon has to show: its bubble then has a button, and a tap on the moon says yes as well.
struct MoonOffer {
    let words: String
    let button: String
    /// It has been seen, so it isn't said again.
    let seen: @MainActor () -> Void
    let accept: @MainActor () -> Void
}

/// What the moon beside the Overview's total feels and says, for the rest of the app to set. It comes back to its mood of
/// the day by itself.
@MainActor final class MoonHeart: ObservableObject {
    static let shared = MoonHeart()
    /// A passing feeling; nil is the mood of the day.
    @Published private(set) var mood: MoonMood?
    @Published private(set) var hops = 0
    @Published private(set) var high: Double = 1
    /// Goes up when stars fly from it.
    @Published private(set) var sparks = 0
    /// What it says in its bubble.
    @Published private(set) var words: String?
    /// What it offers along with its words. It goes when they go.
    @Published private(set) var offer: MoonOffer?
    private var calming: Task<Void, Never>?
    private var hushing: Task<Void, Never>?

    func feel(_ mood: MoonMood, for seconds: Double = 2.4) {
        calming?.cancel()
        self.mood = mood
        calming = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
            self?.mood = nil
        }
    }
    func hop(_ high: Double = 1) {
        self.high = high
        hops += 1
    }
    func sparkle() { sparks += 1 }
    /// Something was kept: it cheers and jumps.
    func cheer() {
        feel(.cheer, for: 2.2)
        hop()
    }
    func say(_ words: String, for seconds: Double = 2.8, offering offer: MoonOffer? = nil) {
        hushing?.cancel()
        self.offer = offer
        self.words = words
        hushing = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
            self?.words = nil
            self?.offer = nil
        }
    }
    func hush() {
        hushing?.cancel()
        if words != nil { words = nil }
        if offer != nil { offer = nil }
    }
    /// Somebody said yes to what it offers.
    func accept() {
        guard let offer else { return }
        hush()
        offer.seen()
        Feedback.play(.moon)
        cheer()
        offer.accept()
    }
}
