import SwiftUI
import Combine
import CoreMotion

// MARK: - The phone in the hand

/// How the phone leans in the hand, for the light on the bank cards. It is measured against
/// the way the phone has been held for the last seconds, so everything comes to rest in the middle however it is held.
/// Only gravity is read and nothing is kept; it runs only while a page that uses it is in view.
@MainActor final class PhoneTilt: ObservableObject {
    static let shared = PhoneTilt()
    /// Sideways and towards or away from the person, each from -1 to 1.
    @Published private(set) var lean: CGPoint = .zero
    /// Made when a page first asks for it, never while the app starts.
    private var sensor: CMMotionManager?
    private var rest: CGPoint?
    /// Who wants to know. The sensor rests when nobody does.
    private var askers: Set<String> = []

    func follow(_ wanted: Bool, for asker: String = "tabs") {
        if wanted { askers.insert(asker) } else { askers.remove(asker) }
        guard !askers.isEmpty else {
            sensor?.stopDeviceMotionUpdates()
            rest = nil
            if lean != .zero { withAnimation(.smooth(duration: 0.4)) { lean = .zero } }
            return
        }
        let sensor: CMMotionManager = self.sensor ?? CMMotionManager()
        self.sensor = sensor
        guard sensor.isDeviceMotionAvailable, !sensor.isDeviceMotionActive else { return }
        sensor.deviceMotionUpdateInterval = 1.0 / 30
        sensor.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
            guard let motion else { return }
            let gravity: CMAcceleration = motion.gravity
            let reading = CGPoint(x: gravity.x, y: atan2(gravity.z, -gravity.y))
            Task { @MainActor [weak self] in
                self?.read(reading)
            }
        }
    }
    private func read(_ reading: CGPoint) {
        guard sensor?.isDeviceMotionActive == true else { return }
        let step = Self.next(lean: lean, rest: rest ?? reading, reading: reading)
        rest = step.rest
        // A phone lying still draws nothing again.
        guard abs(step.lean.x - lean.x) > 0.003 || abs(step.lean.y - lean.y) > 0.003 else { return }
        lean = step.lean
    }
    /// One reading later: the light goes part of the way to where the phone leans, and the pose it is measured from
    /// follows the hand slowly.
    nonisolated static func next(lean: CGPoint, rest: CGPoint, reading: CGPoint) -> (lean: CGPoint, rest: CGPoint) {
        func turn(_ value: CGFloat) -> CGFloat {
            if value > CGFloat.pi { return value - 2 * CGFloat.pi }
            return value < -CGFloat.pi ? value + 2 * CGFloat.pi : value
        }
        let away = CGPoint(x: reading.x - rest.x, y: turn(reading.y - rest.y))
        let goal = CGPoint(x: min(1, max(-1, away.x / 0.32)), y: min(1, max(-1, away.y / 0.4)))
        return (CGPoint(x: lean.x + (goal.x - lean.x) * 0.24, y: lean.y + (goal.y - lean.y) * 0.24),
                CGPoint(x: rest.x + away.x * 0.02, y: turn(rest.y + away.y * 0.02)))
    }
}

/// Light on a bank's card that follows the phone in the hand: none while it is still, a gleam that slides as it turns.
struct TiltLight: View {
    let pale: Bool
    @ObservedObject private var tilt = PhoneTilt.shared
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    var body: some View {
        let lean: CGPoint = reduceMotion ? .zero : tilt.lean
        let much: CGFloat = min(1, (lean.x * lean.x + lean.y * lean.y).squareRoot() * 1.8)
        CardLight(place: 0.5 + lean.x * 0.8 + lean.y * 0.35, pale: pale).opacity(much)
    }
}

/// An account's own card turns a little with the phone, as if it lay in the hand.
struct TiltCard: ViewModifier {
    @ObservedObject private var tilt = PhoneTilt.shared
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    func body(content: Content) -> some View {
        let lean: CGPoint = reduceMotion ? .zero : tilt.lean
        let most: CGFloat = max(abs(lean.x), abs(lean.y))
        content
            // A little smaller as it turns: the edge that comes nearer must stay inside its row, which cuts off the rest.
            .scaleEffect(1 - 0.035 * most)
            .rotation3DEffect(.degrees(Double(lean.x) * 9), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
            .rotation3DEffect(.degrees(Double(-lean.y) * 7), axis: (x: 1, y: 0, z: 0), perspective: 0.5)
    }
}

// MARK: - Coming in

/// The clock of things that come in together. Their rows are made at different moments, and some only when the page is
/// scrolled, so each asks how long it still has to wait instead of counting for itself: none falls out of step, and what
/// is first seen later is simply there.
enum Entrance: Hashable {
    case rows, cards, tools, friends
    /// How long after its moment something may still join the others, in seconds.
    static let grace: Double = 0.3
    @MainActor private static var began: [Entrance: Double] = [:]
    /// Seconds left for something that comes in `after` seconds into it; nil once that is well past.
    static func left(after: Double, passed: Double) -> Double? {
        let left: Double = after - passed
        return left < -grace ? nil : max(0, left)
    }
    /// The first to ask starts the clock.
    @MainActor func wait(_ after: Double) -> Double? {
        let now: Double = ProcessInfo.processInfo.systemUptime
        let start: Double = Self.began[self] ?? now
        Self.began[self] = start
        return Self.left(after: after, passed: now - start)
    }
    /// It came in without this one, which is then shown from its first frame.
    @MainActor func missed(_ after: Double) -> Bool {
        guard let start = Self.began[self] else { return false }
        return Self.left(after: after, passed: ProcessInfo.processInfo.systemUptime - start) == nil
    }
}

/// The Overview's rows rise into place one after another as the opening gives way, once each time the app starts.
struct Arrives: ViewModifier {
    /// Seconds after the first row.
    let after: Double
    /// A round button pops up instead of rising.
    let pops: Bool
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @State private var here: Bool
    @MainActor init(order: Int, pops: Bool = false) {
        let after: Double = 0.1 + Double(order) * 0.06
        self.after = after
        self.pops = pops
        _here = State(initialValue: Entrance.rows.missed(after) || ElegantMotion.allowed(YueJiMotion.tone) == nil)
    }
    func body(content: Content) -> some View {
        content
            .scaleEffect(here || !pops ? 1 : 0.6)
            .offset(y: here || pops ? 0 : 20)
            .opacity(here ? 1 : 0)
            .onAppear { if !here && Entrance.rows.missed(after) { here = true } }
            .task {
                guard !here else { return }
                guard let wait = Entrance.rows.wait(after) else { here = true; return }
                let motion: Animation = pops ? .spring(duration: 0.5, bounce: 0.32) : .smooth(duration: 0.6)
                withAnimation(motion.delay(wait)) { here = true }
            }
            .onChange(of: reduceMotion) { _, reduced in if reduced { here = true } }
    }
}

/// The bank cards the first time their page is opened: they stand up together like the pages of a pop-up book, each a
/// breath after the one above it, and light crosses them all once. Every card does the same, whichever bank it is.
struct DealtCard: ViewModifier {
    /// Seconds after the first card.
    let after: Double
    /// How many come up together.
    let count: Int
    @Environment(\.ambientActive) private var active
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @State private var drawn: Bool
    @State private var gleam = CardGleam()
    @MainActor init(index: Int, of count: Int) {
        let after: Double = Self.after(index)
        self.after = after
        self.count = count
        _drawn = State(initialValue: Entrance.cards.missed(after) || ElegantMotion.allowed(YueJiMotion.tone) == nil)
    }
    /// However many cards there are, the last one follows the first within a third of a second.
    static func after(_ index: Int) -> Double { 0.05 + 0.04 * Double(min(max(index, 0), 8)) }
    func body(content: Content) -> some View {
        content
            .environment(\.cardGleam, gleam)
            // Around its lower edge and leaning back, so it stays inside its own row all the way: a list cuts off what
            // leaves a row, and a card that came from below would rise with its lower edge cut straight.
            .rotation3DEffect(.degrees(drawn ? 0 : 66), axis: (x: 1, y: 0, z: 0), anchor: .bottom, perspective: 0.5)
            .scaleEffect(drawn ? 1 : 0.94, anchor: .bottom)
            .opacity(drawn ? 1 : 0)
            .onAppear { if !drawn && Entrance.cards.missed(after) { drawn = true } }
            .task(id: active) {
                guard active, !drawn else { return }
                guard let wait = Entrance.cards.wait(after) else { drawn = true; return }
                // The first card speaks for all of them: one soft tick for each as it comes to rest.
                if after == Self.after(0) { FeedbackHaptics.play(.dealt(count)) }
                withAnimation(.spring(duration: 0.62, bounce: 0.2).delay(wait)) { drawn = true }
                gleam = CardGleam(beat: 1, wait: wait + 0.32)
            }
            .onChange(of: reduceMotion) { _, reduced in if reduced { drawn = true } }
    }
}

/// When light is to cross a bank's card.
struct CardGleam: Equatable {
    /// Goes up each time it sets out.
    var beat = 0
    /// Seconds until then: the card has only just come to rest.
    var wait: Double = 0
}
private struct CardGleamKey: EnvironmentKey { static let defaultValue = CardGleam() }
extension EnvironmentValues {
    var cardGleam: CardGleam {
        get { self[CardGleamKey.self] }
        set { self[CardGleamKey.self] = newValue }
    }
}

/// Light crossing a bank's card once. It keeps its own time: set out in the same step as the card's rise, an ordinary
/// animation would take the card's quick spring and be over before the card stands.
struct PassingLight: View {
    nonisolated static let length: Double = 1.05
    let gleam: CardGleam
    let pale: Bool
    var body: some View {
        Color.clear
            .keyframeAnimator(initialValue: CardLight.away, trigger: gleam.beat) { (view, place: CGFloat) in
                view.overlay { CardLight(place: place, pale: pale) }
            } keyframes: { _ in
                KeyframeTrack {
                    LinearKeyframe(CardLight.away, duration: gleam.wait)
                    LinearKeyframe(CardLight.gone, duration: Self.length, timingCurve: .easeInOut)
                }
            }
    }
}

/// A slanted band of light on a card's surface, under its words, from before its leading edge to past its trailing one.
struct CardLight: View {
    nonisolated static let away: CGFloat = -0.5
    nonisolated static let gone: CGFloat = 1.5
    /// White light hardly shows on a pale card (Wise's green, Maybank's yellow), so there it is stronger: the gleam looks
    /// the same on every bank's.
    nonisolated static func strength(pale: Bool) -> Double { pale ? 0.85 : 0.34 }
    var place: CGFloat
    let pale: Bool
    var body: some View {
        GeometryReader { proxy in
            LinearGradient(colors: [Color.white.opacity(0), Color.white.opacity(Self.strength(pale: pale)), Color.white.opacity(0)],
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
