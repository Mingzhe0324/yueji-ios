import SwiftUI

/// The moments that move across the whole screen: the opening's moon gliding to its place beside the total, and the gold
/// star that carries a saved entry to it. Both say something (the month's moon lives there; this is what you just saved),
/// take no touches and never hold the app up. With Reduce Motion or Animations off neither is drawn.
@MainActor final class MoonStage: ObservableObject {
    static let shared = MoonStage()
    /// The opening's moon, before it leaves.
    static let openingSize: CGFloat = 116
    static let flight: Double = 0.86
    /// The star waits for the entry form to be on its way out, then flies.
    static let starWait: Double = 0.34
    static let starFlight: Double = 0.66

    /// Where the Overview's moon and each tab's total are on the screen, while they are shown.
    var moonFrame: CGRect?
    var totals: [Int: CGRect] = [:]

    /// The opening's moon is on its way; the Overview's own waits, hidden, for it to land.
    @Published private(set) var moonFlying = false
    @Published private(set) var moonAlong: Double = 0
    @Published private(set) var moonLandings = 0
    /// A saved entry's star is on its way to a tab's total, which keeps its old figure until it lands.
    @Published private(set) var starGoal: CGRect?
    @Published private(set) var starAlong: Double = 0
    @Published private(set) var starLandings = 0
    /// The rows of the Overview have come in once.
    private(set) var arrived = false
    private var star: Task<Void, Never>?
    var holding: Bool { starGoal != nil }

    /// The opening ends: its moon glides to the Overview's. When there is no such place (another page came first), it
    /// just gives way.
    func leaveOpening() {
        guard !moonFlying, moonLandings == 0 else { return }
        moonAlong = 0
        moonFlying = true
        Task { @MainActor in
            // The Overview has only just been put on the screen; its place is known a moment later.
            for _ in 0..<30 where moonFrame == nil { try? await Task.sleep(for: .milliseconds(16)) }
            if moonFrame != nil {
                withAnimation(.smooth(duration: Self.flight, extraBounce: 0.06)) { moonAlong = 1 }
                try? await Task.sleep(for: .seconds(Self.flight * 0.98))
            }
            moonFlying = false
            moonLandings += 1
            FeedbackHaptics.pop()
        }
    }

    /// An entry was saved while `tab` is in view. Returns whether a star takes it to that tab's total.
    @discardableResult func carrySaved(to tab: Int) -> Bool {
        let window: UIWindowScene? = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        let screen: CGSize = window?.screen.bounds.size ?? .zero
        guard starGoal == nil, !moonFlying, let goal = totals[tab], Self.inView(goal, screen: screen) else { return false }
        starAlong = 0
        starGoal = goal
        star?.cancel()
        star = Task { @MainActor in
            try? await Task.sleep(for: .seconds(Self.starWait))
            withAnimation(.easeInOut(duration: Self.starFlight)) { starAlong = 1 }
            try? await Task.sleep(for: .seconds(Self.starFlight))
            starGoal = nil
            starLandings += 1
            FeedbackHaptics.tap()
        }
        return true
    }
    /// Only a total that can be seen is worth flying to: below the bars and above the tab bar.
    nonisolated static func inView(_ frame: CGRect, screen: CGSize) -> Bool {
        frame.width > 1 && frame.minY > 60 && frame.maxY < screen.height - 120
    }
    func rowsArrived() { arrived = true }
}

/// A point along a flight: up first, then over, on one smooth curve.
enum MoonPath {
    static func point(from start: CGPoint, to end: CGPoint, bend: CGPoint, at along: Double) -> CGPoint {
        let t = CGFloat(along)
        let u: CGFloat = 1 - t
        let x: CGFloat = u * u * start.x + 2 * u * t * bend.x + t * t * end.x
        let y: CGFloat = u * u * start.y + 2 * u * t * bend.y + t * t * end.y
        return CGPoint(x: x, y: y)
    }
}

/// Drawn over everything on the main screen.
struct MoonFlightLayer: View {
    @ObservedObject private var stage = MoonStage.shared
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    var body: some View {
        GeometryReader { proxy in
            let origin: CGPoint = proxy.frame(in: .global).origin
            ZStack {
                if stage.moonFlying && !reduceMotion {
                    FlyingMoon(along: stage.moonAlong, lit: Self.lit(), screen: proxy.size, origin: origin)
                        .transition(.identity)
                }
                if let goal = stage.starGoal, !reduceMotion {
                    FlyingStar(along: stage.starAlong, goal: goal.offsetBy(dx: -origin.x, dy: -origin.y), screen: proxy.size)
                        .transition(.identity)
                }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
    /// This month's moon, as the Overview draws it.
    static func lit(_ now: Date = Date()) -> Double { BudgetPace(spent: 0, budget: 0, month: now, now: now).elapsed }
}

/// The opening's moon between the middle of the screen and its place. The place is read afresh for every frame, so it
/// lands right even when the page moves under it.
private struct FlyingMoon: View, Animatable {
    var along: Double
    var animatableData: Double {
        get { along }
        set { along = newValue }
    }
    let lit: Double
    let screen: CGSize
    let origin: CGPoint
    var body: some View {
        let start = CGPoint(x: screen.width / 2, y: screen.height / 2)
        let goal: CGRect = MoonStage.shared.moonFrame?.offsetBy(dx: -origin.x, dy: -origin.y)
            ?? CGRect(x: start.x - MoonStage.openingSize / 2, y: start.y - MoonStage.openingSize / 2,
                      width: MoonStage.openingSize, height: MoonStage.openingSize)
        let end = CGPoint(x: goal.midX, y: goal.midY)
        let bend = CGPoint(x: start.x + (end.x - start.x) * 0.2, y: min(start.y, end.y) - 60)
        let place: CGPoint = MoonPath.point(from: start, to: end, bend: bend, at: along)
        let size: CGFloat = MoonStage.openingSize + (goal.width - MoonStage.openingSize) * CGFloat(along)
        MoonPhotograph(phase: lit)
            .frame(width: size, height: size)
            .background { MoonHalo(size: size).opacity(0.3 + 0.7 * lit) }
            .position(place)
    }
}

/// A saved entry on its way to the total: a gold spark with a tail of light.
private struct FlyingStar: View, Animatable {
    var along: Double
    var animatableData: Double {
        get { along }
        set { along = newValue }
    }
    let goal: CGRect
    let screen: CGSize
    private static let tail = 22
    var body: some View {
        let start = CGPoint(x: screen.width * 0.5, y: screen.height * 0.84)
        let end = CGPoint(x: goal.midX, y: goal.midY)
        let bend = CGPoint(x: screen.width * 0.94, y: screen.height * 0.42)
        let head: Double = along
        Canvas { context, _ in
            guard head > 0.001, head < 0.999 else { return }
            for step in stride(from: Self.tail, through: 1, by: -1) {
                let back: Double = head - Double(step) * 0.0135
                guard back > 0 else { continue }
                let place: CGPoint = MoonPath.point(from: start, to: end, bend: bend, at: back)
                let fade: Double = 1 - Double(step) / Double(Self.tail + 1)
                let side: CGFloat = 1.5 + 6 * CGFloat(fade)
                let dot = CGRect(x: place.x - side / 2, y: place.y - side / 2, width: side, height: side)
                context.fill(Path(ellipseIn: dot), with: .color(MoonGold.glow.opacity(0.55 * fade)))
            }
            let place: CGPoint = MoonPath.point(from: start, to: end, bend: bend, at: head)
            // It gives its light away as it arrives.
            let size: CGFloat = 26 - 8 * CGFloat(head)
            let halo = CGRect(x: place.x - size, y: place.y - size, width: size * 2, height: size * 2)
            let glow = Gradient(colors: [MoonGold.glow.opacity(0.75), MoonGold.glow.opacity(0)])
            context.fill(Path(ellipseIn: halo), with: .radialGradient(glow, center: place, startRadius: 0, endRadius: size))
            var turned = context
            turned.translateBy(x: place.x, y: place.y)
            turned.rotate(by: .degrees(head * 180))
            let box = CGRect(x: -size / 2, y: -size / 2, width: size, height: size)
            turned.fill(OpeningSparkle().path(in: box), with: .color(MoonGold.light))
            turned.stroke(OpeningSparkle().path(in: box), with: .color(MoonGold.deep), lineWidth: 0.75)
        }
        .frame(width: screen.width, height: screen.height)
    }
}

// MARK: - The total it lands on

/// A total that keeps its old figure until the star from Save lands, so the change is seen where it happens instead of
/// behind a closing form.
struct LandingFigure<Content: View>: View {
    let value: Int
    @ViewBuilder let content: (Int) -> Content
    @ObservedObject private var stage = MoonStage.shared
    @State private var shown: Int?
    var body: some View {
        content(stage.holding ? (shown ?? value) : value)
            .onChange(of: value, initial: true) { _, new in if !stage.holding { shown = new } }
            .onChange(of: stage.holding) { _, holding in if !holding { shown = value } }
    }
}

/// Tells the stage where a tab's total is, and lets gold light run through its figures when a star lands on it.
struct StarLanding: ViewModifier {
    let tab: Int
    @ObservedObject private var stage = MoonStage.shared
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @Environment(\.ambientActive) private var active
    @State private var light: CGFloat = 1.4
    func body(content: Content) -> some View {
        content
            .overlay {
                if light < 1.4 {
                    GeometryReader { proxy in
                        LinearGradient(colors: [MoonGold.deep.opacity(0), MoonGold.deep, MoonGold.glow, MoonGold.deep.opacity(0)],
                                       startPoint: .leading, endPoint: .trailing)
                            .frame(width: proxy.size.width * 0.7)
                            .position(x: proxy.size.width * light, y: proxy.size.height / 2)
                    }
                    .mask { content }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
            }
            .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }) { MoonStage.shared.totals[tab] = $0 }
            .onDisappear { MoonStage.shared.totals[tab] = nil }
            .onChange(of: stage.starLandings) { _, _ in
                guard active, !reduceMotion else { return }
                var still = Transaction(animation: nil)
                still.disablesAnimations = true
                withTransaction(still) { light = -0.4 }
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(16))
                    withAnimation(.easeInOut(duration: 0.95)) { light = 1.39 }
                    try? await Task.sleep(for: .milliseconds(1000))
                    light = 1.4
                }
            }
    }
}

// MARK: - The moon in its place

/// One ring of light leaving the moon: when it lands, and when it is tapped.
struct MoonRipple: View {
    let size: CGFloat
    let beat: Int
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @State private var spread: Double = 1
    var body: some View {
        Circle()
            .stroke(MoonGold.glow, lineWidth: 1.5)
            .frame(width: size, height: size)
            // As far as the glow's own room: a list row cuts off what goes further.
            .scaleEffect(1 + (MonthMoon.glowReach * 2 - 1) * spread)
            .opacity(0.9 * (1 - spread))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .onChange(of: beat) { _, _ in
                guard !reduceMotion else { return }
                var still = Transaction(animation: nil)
                still.disablesAnimations = true
                withTransaction(still) { spread = 0 }
                withAnimation(.easeOut(duration: 0.9)) { spread = 1 }
            }
    }
}

/// How far the Overview is being pulled down past its top. Only the moon listens, so the page isn't drawn again.
@MainActor final class MoonPull: ObservableObject {
    static let shared = MoonPull()
    static let reach: CGFloat = 130
    @Published var amount: CGFloat = 0
}
struct MoonPullReader: ViewModifier {
    @ViewBuilder func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.onScrollGeometryChange(for: CGFloat.self, of: { geometry in
                let past: CGFloat = -(geometry.contentOffset.y + geometry.contentInsets.top)
                // In steps of two points: fine enough to follow the finger.
                return past > 1 ? (min(past, MoonPull.reach) / 2).rounded() * 2 : 0
            }, action: { _, amount in
                if MoonPull.shared.amount != amount { MoonPull.shared.amount = amount }
            })
        } else { content }
    }
}
/// The page pulled down brings the moon nearer.
struct MoonNearer: ViewModifier {
    @ObservedObject private var pull = MoonPull.shared
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    func body(content: Content) -> some View {
        let near: CGFloat = reduceMotion ? 0 : pull.amount / MoonPull.reach
        content
            .scaleEffect(1 + 0.2 * near)
            .brightness(Double(near) * 0.05)
            .animation(.interactiveSpring(duration: 0.22), value: near)
    }
}

// MARK: - Coming in

/// The Overview's rows rise into place one after another as the opening gives way, once each time the app starts.
struct Arrives: ViewModifier {
    let order: Int
    /// A round button pops up instead of rising.
    var pops = false
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @State private var here: Bool
    @MainActor init(order: Int, pops: Bool = false) {
        self.order = order
        self.pops = pops
        _here = State(initialValue: MoonStage.shared.arrived || ElegantMotion.allowed(YueJiMotion.tone) == nil)
    }
    func body(content: Content) -> some View {
        content
            .scaleEffect(here || !pops ? 1 : 0.6)
            .offset(y: here || pops ? 0 : 20)
            .opacity(here ? 1 : 0)
            .task {
                guard !here else { return }
                let motion: Animation = pops ? .spring(duration: 0.5, bounce: 0.32) : .smooth(duration: 0.6)
                withAnimation(motion.delay(0.1 + Double(order) * 0.06)) { here = true }
                try? await Task.sleep(for: .milliseconds(1400))
                MoonStage.shared.rowsArrived()
            }
            .onChange(of: reduceMotion) { _, reduced in if reduced { here = true } }
    }
}

/// A bank's card the first time its page is opened: it comes up as if drawn from a wallet, one after another, and light
/// crosses it once.
struct DealtCard: ViewModifier {
    let id: String
    let index: Int
    @Environment(\.ambientActive) private var active
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @State private var drawn: Bool
    @State private var light: CGFloat = -0.5
    @MainActor private static var seen: Set<String> = []
    @MainActor init(id: String, index: Int) {
        self.id = id
        self.index = index
        _drawn = State(initialValue: Self.seen.contains(id) || ElegantMotion.allowed(YueJiMotion.tone) == nil)
    }
    func body(content: Content) -> some View {
        content
            .overlay { CardLight(place: light) }
            .rotation3DEffect(.degrees(drawn ? 0 : -38), axis: (x: 1, y: 0, z: 0), anchor: .bottom, perspective: 0.6)
            .offset(y: drawn ? 0 : 54)
            .opacity(drawn ? 1 : 0)
            .task(id: active) {
                guard active, !drawn else { return }
                Self.seen.insert(id)
                try? await Task.sleep(for: .milliseconds(70 + min(index, 7) * 75))
                withAnimation(.spring(duration: 0.62, bounce: 0.2)) { drawn = true }
                try? await Task.sleep(for: .milliseconds(320))
                withAnimation(.easeInOut(duration: 1.05)) { light = 1.5 }
            }
            .onChange(of: reduceMotion) { _, reduced in if reduced { drawn = true } }
    }
}

/// A slanted band of light on a card, from before its leading edge (-0.5) to past its trailing one (1.5).
struct CardLight: View {
    var place: CGFloat
    var body: some View {
        GeometryReader { proxy in
            LinearGradient(colors: [Color.white.opacity(0), Color.white.opacity(0.34), Color.white.opacity(0)],
                           startPoint: .leading, endPoint: .trailing)
                .frame(width: proxy.size.width * 0.34, height: proxy.size.height * 3)
                .rotationEffect(.degrees(22))
                .position(x: proxy.size.width * place, y: proxy.size.height / 2)
        }
        .clipShape(RoundedRectangle(cornerRadius: BankCardSurface.radius, style: .continuous))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// A card gives a little under the finger, tilting away like a real one.
struct CardPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { CardPressBody(configuration: configuration) }
}
private struct CardPressBody: View {
    let configuration: ButtonStyleConfiguration
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    var body: some View {
        let down: Bool = configuration.isPressed && !reduceMotion
        configuration.label
            .rotation3DEffect(.degrees(down ? 7 : 0), axis: (x: 1, y: 0, z: 0), perspective: 0.7)
            .scaleEffect(down ? 0.97 : 1)
            .opacity(configuration.isPressed && reduceMotion ? 0.88 : 1)
            .animation(reduceMotion ? nil : .spring(duration: 0.32, bounce: 0.3), value: configuration.isPressed)
    }
}
