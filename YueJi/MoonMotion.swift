import SwiftUI
import Combine
import CoreMotion

/// The moments that move across the whole screen: the opening's moon going home to its place beside the total, and the gold
/// star that carries a saved entry to it. Both say something (the moon lives there; this is what you just saved),
/// take no touches and never hold the app up. With Reduce Motion or Animations off neither is drawn.
@MainActor final class MoonStage: ObservableObject {
    static let shared = MoonStage()
    /// The opening's moon, before it leaves.
    static let openingSize: CGFloat = 150
    static let flight: Double = 0.86 * PreviewMarks.slow
    /// The star waits for the entry form to be on its way out, then flies.
    static let starWait: Double = 0.34
    static let starFlight: Double = 0.66 * PreviewMarks.slow

    /// What the moon and the star fly to: a tab's total, or the balance on an account's card.
    enum Spot: Hashable { case moon, total(Int), card(String) }
    private struct Seen { weak var place: StagePlace? }
    private var seen: [Spot: Seen] = [:]
    var moonFrame: CGRect? { frame(of: .moon) }
    /// Where it was last seen on the screen, for as long as its view lives. A total is made anew once its figures are
    /// read; the newest one counts. Nothing is taken away when a view disappears: a row that comes back with its tab
    /// doesn't say that it is there again.
    func frame(of spot: Spot) -> CGRect? { seen[spot]?.place?.frame }
    func show(_ place: StagePlace, at spot: Spot) { seen[spot] = Seen(place: place) }

    /// The opening's moon is on its way; the Overview's own waits, hidden, for it to land.
    @Published private(set) var moonFlying = false
    @Published private(set) var moonAlong: Double = 0
    @Published private(set) var moonLandings = 0
    /// A saved entry's star is on its way to a tab's total, which keeps its old figure until it lands.
    @Published private(set) var starGoal: CGRect?
    /// It no longer waits where it was let go, but flies.
    @Published private(set) var starFlies = false
    @Published private(set) var starLandings = 0
    let starClock = StarClock()
    /// Where the last one landed.
    private(set) var landed: CGRect?
    private var star: Task<Void, Never>?
    var holding: Bool { starGoal != nil }
    /// Where the star sets out: from the moon beside the amount that was saved. Nil is the edge of the screen.
    private(set) var starFrom: CGPoint?
    private var lent: (place: CGPoint, at: Date)?
    /// The moon beside an amount lets its star go as the entry is saved.
    func lend(_ place: CGPoint) { lent = (place, Date()) }
    /// How long this flight takes.
    private(set) var starSeconds: Double = MoonStage.starFlight
    /// It goes from one bank card to another, along their edge.
    private(set) var starHops = false
    /// The accounts whose balance still waits for the star that moves the money.
    @Published private(set) var waiting: Set<String> = []
    /// How often the star has been to each account's card.
    @Published private(set) var touches: [String: Int] = [:]

    /// The opening ends: its moon glides to the Overview's. When there is no such place (another page came first), it
    /// just gives way.
    func leaveOpening() {
        guard !moonFlying, moonLandings == 0 else { return }
        moonAlong = 0
        moonFlying = true
        // The same face all the way: the one it has when it leaves is the one it arrives with.
        MoonHeart.shared.feel(.cheer, for: Self.flight + 1.5)
        Task { @MainActor in
            // The Overview has only just been put on the screen; its place is known a moment later.
            for _ in 0..<30 where moonFrame == nil { try? await Task.sleep(for: .milliseconds(16)) }
            if moonFrame != nil {
                PreviewMarks.mark("appMoon"); withAnimation(.smooth(duration: Self.flight, extraBounce: 0.06)) { moonAlong = 1 }
                try? await Task.sleep(for: .seconds(Self.flight * 0.98))
                PreviewMarks.card("SEEN moon lands", ""); FeedbackSounds.shared.play(.landed); FeedbackHaptics.play(.landed)
                if Festival.now != nil {
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(180))
                        FeedbackSounds.shared.play(.festive)
                    }
                }
            }
            moonFlying = false
            moonLandings += 1
            MoonHeart.shared.sparkle()
            MoonHeart.shared.hop(0.4)
        }
    }

    /// An entry was saved while `tab` is in view. Returns whether a star takes it to that tab's total.
    @discardableResult func carrySaved(to tab: Int) -> Bool {
        PreviewMarks.note("save on tab \(tab), total at \(String(describing: frame(of: .total(tab)))), moon flying \(moonFlying)")
        guard starGoal == nil, !moonFlying, let goal = frame(of: .total(tab)), Self.inView(goal, screen: Self.screen) else { return false }
        takeUp()
        starGoal = Self.beside(goal, screen: Self.screen); PreviewMarks.mark("appStar")
        // The chime waits for the star.
        let told: Bool = ArrivalCue.shared.carry()
        star?.cancel()
        star = Task { @MainActor in
            try? await Task.sleep(for: .seconds(Self.starWait))
            FeedbackSounds.shared.play(.flight)
            await fly(seconds: Self.starFlight)
            // The total may have moved a little since it set out.
            landed = Self.beside(frame(of: .total(tab)) ?? goal, screen: Self.screen); PreviewMarks.card("SEEN star lands", "tab " + String(tab))
            starGoal = nil
            starFlies = false
            starLandings += 1
            if tab == 0 { MoonHeart.shared.cheer() }
            if told { ArrivalCue.shared.land() } else { FeedbackHaptics.play(.landed) }
        }
        return true
    }
    /// The next star sets out where a form's moon let go of its own, if one just did.
    private func takeUp() {
        starFlies = false
        starHops = false
        // Saving takes a moment; a star let go longer ago belonged to something else.
        starFrom = lent.flatMap { Date().timeIntervalSince($0.at) < 5 ? $0.place : nil }
        lent = nil
    }
    /// It has arrived once it has been seen to fly all the way. If it can't be seen, nothing waits for it for ever.
    private func fly(seconds: Double) async {
        starSeconds = seconds
        starClock.begin()
        starFlies = true
        let latest: Date = Date().addingTimeInterval(seconds * 3.3)
        while !starClock.over && Date() < latest {
            do { try await Task.sleep(for: .milliseconds(16)) } catch { break }
        }
    }

    /// Money is about to be moved between two accounts. When both cards can be seen, their balances wait for the star.
    func expectMove(from first: String, to second: String) {
        guard starGoal == nil, !moonFlying, first != second, card(first) != nil, card(second) != nil else { return }
        waiting = [first, second]
    }
    /// It came to nothing.
    func forgetMove() { if !waiting.isEmpty { waiting = [] } }
    /// It has been moved: a star fetches it from the first card, whose balance falls, and takes it to the second, whose
    /// balance rises.
    func carryMove(from first: String, to second: String) {
        guard waiting.contains(first), waiting.contains(second), starGoal == nil, !moonFlying,
              let here = card(first), let there = card(second) else { forgetMove(); return }
        takeUp()
        starGoal = Self.beside(here, screen: Self.screen); PreviewMarks.mark("appMove")
        // Two flights: what follows from it waits for the second to end, also on a busy phone.
        let told: Bool = ArrivalCue.shared.carry(atMost: ArrivalCue.longest * 2)
        star?.cancel()
        star = Task { @MainActor in
            try? await Task.sleep(for: .seconds(Self.starWait))
            FeedbackSounds.shared.play(.flight)
            await fly(seconds: Self.starFlight * 0.85)
            let one: CGRect = frame(of: .card(first)) ?? here
            touch(first, at: one)
            FeedbackSounds.shared.play(.pluck2, volume: 0.5); FeedbackHaptics.play(.tick(0.45))
            // On at once: it only dips into the first card.
            let dip: CGRect = Self.beside(one, screen: Self.screen)
            starFrom = CGPoint(x: dip.midX, y: dip.midY)
            starHops = true
            starGoal = Self.beside(frame(of: .card(second)) ?? there, screen: Self.screen)
            await fly(seconds: Self.starFlight)
            starGoal = nil
            starFlies = false
            starHops = false
            touch(second, at: frame(of: .card(second)) ?? there)
            if told { ArrivalCue.shared.land() } else { FeedbackHaptics.play(.landed) }
        }
    }
    private func touch(_ account: String, at place: CGRect) {
        landed = Self.beside(place, screen: Self.screen)
        starLandings += 1
        waiting.remove(account)
        touches[account, default: 0] += 1
    }
    /// Where an account's card shows its balance, if that can be seen.
    private func card(_ account: String) -> CGRect? {
        frame(of: .card(account)).flatMap { Self.inView($0, screen: Self.screen) ? $0 : nil }
    }
    private static var screen: CGSize {
        let window: UIWindowScene? = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        return window?.screen.bounds.size ?? .zero
    }
    /// Where a star lands for a figure: right behind its last digit, before the first where the screen ends there, or over
    /// the last where the figure fills the line. It never covers one.
    nonisolated static func beside(_ figure: CGRect, screen: CGSize) -> CGRect {
        let away: CGFloat = 18, side: CGFloat = 20
        var place = CGPoint(x: figure.maxX + away, y: figure.midY)
        if place.x + 8 > screen.width {
            place = figure.minX - away >= 14 ? CGPoint(x: figure.minX - away, y: figure.midY) : CGPoint(x: figure.maxX - 14, y: figure.minY - 16)
        }
        return CGRect(x: place.x - side / 2, y: place.y - side / 2, width: side, height: side)
    }
    /// Only a total that can be seen is worth flying to: below the bars and above the tab bar.
    nonisolated static func inView(_ frame: CGRect, screen: CGSize) -> Bool {
        frame.width > 1 && frame.minY > 60 && frame.maxY < screen.height - 120
    }
}

/// How far the saved entry's star has flown. Its time goes on only while pictures of it are drawn, by a twentieth of a
/// second at most for each: a phone that is busy saving shows the whole flight a moment later, not a part of it or nothing.
@MainActor final class StarClock {
    private(set) var part: Double = 0
    private var last: Date?
    var over: Bool { part >= 1 }
    func begin() { part = 0; last = nil }
    /// 0 where it sets out, 1 at the total.
    func along(at now: Date, seconds: Double) -> Double {
        if let last { part = min(1, part + max(0, min(0.05, now.timeIntervalSince(last))) / seconds) }
        last = now
        return UnitCurve.easeInOut.value(at: part)
    }
}

/// One view the stage may fly something to, and where it was last seen.
@MainActor final class StagePlace {
    var frame: CGRect?
}
/// Tells the stage where a view is, each time it moves.
struct StageMark: ViewModifier {
    let spot: MoonStage.Spot
    @State private var place = StagePlace()
    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }) { frame in
                place.frame = frame
                MoonStage.shared.show(place, at: spot)
            }
    }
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

/// The way a saved entry's star takes, clear of the page's words, figures and buttons: they stand on the left, so it keeps
/// to the outer side and comes in to its place beside the figure from there.
struct StarWay: Equatable {
    let start: CGPoint, out: CGPoint, back: CGPoint, end: CGPoint

    /// To a figure: up from the moon that let it go and down on the outer side, or in from the edge of the screen when no
    /// moon did. A balance at the end of a bank card is reached from above, along the card's edge.
    static func to(_ end: CGPoint, from moon: CGPoint?, screen: CGSize) -> StarWay {
        if end.x > screen.width - 44 {
            let start: CGPoint = moon ?? CGPoint(x: screen.width + 24, y: end.y - 120)
            let out = CGPoint(x: moon == nil ? screen.width - 4 : max(start.x, screen.width - 26), y: max(40, min(start.y, end.y) - 90))
            return StarWay(start: start, out: out, back: CGPoint(x: screen.width - 10, y: end.y - 120), end: end)
        }
        guard let moon else {
            let level: CGFloat = end.y + 4
            return StarWay(start: CGPoint(x: screen.width + 24, y: level), out: CGPoint(x: screen.width - 60, y: level), back: CGPoint(x: end.x + 80, y: end.y), end: end)
        }
        // Down the lane between the month's switcher on the left and the count of entries on the right.
        let lane: CGFloat = max((screen.width + 148) / 2, end.x)
        return StarWay(start: moon, out: CGPoint(x: moon.x - 40, y: max(40, min(moon.y, end.y) - 60)), back: CGPoint(x: lane + 20, y: end.y + 10), end: end)
    }
    /// From one bank card to the next, down (or up) the edge behind their balances.
    static func hop(from start: CGPoint, to end: CGPoint, screen: CGSize) -> StarWay {
        let side: CGFloat = screen.width - 7, rise: CGFloat = end.y - start.y
        return StarWay(start: start, out: CGPoint(x: side, y: start.y + rise * 0.3), back: CGPoint(x: side, y: start.y + rise * 0.7), end: end)
    }
    /// 0 where it sets out, 1 beside the figure.
    func point(at along: Double) -> CGPoint {
        let t = CGFloat(along), u: CGFloat = 1 - CGFloat(along)
        let a: CGFloat = u * u * u, b: CGFloat = 3 * u * u * t, c: CGFloat = 3 * u * t * t, d: CGFloat = t * t * t
        let x: CGFloat = a * start.x + b * out.x + c * back.x + d * end.x
        let y: CGFloat = a * start.y + b * out.y + c * back.y + d * end.y
        return CGPoint(x: x, y: y)
    }
}

/// Drawn over everything on the main screen.
struct MoonFlightLayer: View {
    @ObservedObject private var stage = MoonStage.shared
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @State private var spread: Double = 1
    var body: some View {
        GeometryReader { proxy in
            let origin: CGPoint = proxy.frame(in: .global).origin
            ZStack {
                if stage.moonFlying && !reduceMotion {
                    FlyingMoon(along: stage.moonAlong, screen: proxy.size, origin: origin)
                        .transition(.identity)
                }
                if let goal = stage.starGoal, !reduceMotion {
                    let from: CGPoint? = stage.starFrom.map { CGPoint(x: $0.x - origin.x, y: $0.y - origin.y) }
                    let there: CGRect = goal.offsetBy(dx: -origin.x, dy: -origin.y)
                    if stage.starFlies {
                        TimelineView(.animation) { line in
                            FlyingStar(along: stage.starClock.along(at: line.date, seconds: stage.starSeconds), goal: there, screen: proxy.size, from: from, hops: stage.starHops)
                        }
                        .transition(.identity)
                    } else if let from {
                        // The form's moon has let it go: it hangs there as the form leaves, then flies.
                        WaitingStar()
                            .position(from)
                            .transition(.asymmetric(insertion: .scale(scale: 0.2).combined(with: .opacity).animation(.spring(duration: 0.3, bounce: 0.4)), removal: .identity))
                    }
                }
                if spread < 1, let place = stage.landed, !reduceMotion {
                    StarBurst(spread: spread, goal: place.offsetBy(dx: -origin.x, dy: -origin.y), atEdge: place.midX > proxy.size.width - 44)
                        .transition(.identity)
                }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onChange(of: stage.starLandings) { _, landing in
            guard !reduceMotion else { return }
            var still = Transaction(animation: nil)
            still.disablesAnimations = true
            withTransaction(still) { spread = 0 }
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(16))
                // Not quite 1 while it plays: at 1 the sparks are taken off the screen.
                withAnimation(.linear(duration: 0.75 * PreviewMarks.slow)) { spread = 0.9995 }
                try? await Task.sleep(for: .milliseconds(Int(800 * PreviewMarks.slow)))
                // Unless it has landed somewhere else meanwhile.
                if stage.starLandings == landing { spread = 1 }
            }
        }
    }
}

/// The opening's moon between the middle of the screen and its place. The place is read afresh for every frame, so it
/// lands right even when the page moves under it.
private struct FlyingMoon: View, Animatable {
    var along: Double
    var animatableData: Double {
        get { along }
        set { along = newValue }
    }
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
        let near: CGFloat = goal.width / MoonStage.openingSize
        // Its face grows a little as the moon gets smaller, as every small moon's does.
        let first: Double = MoonFace.scale(for: MoonStage.openingSize), last: Double = MoonFace.scale(for: goal.width)
        MoonFriend(mood: .cheer, size: MoonStage.openingSize, lively: false, face: first + (last - first) * along)
            .background { MoonGlow(size: MoonStage.openingSize * 1.12) }
            .scaleEffect(1 + (near - 1) * CGFloat(along))
            // It leans into its flight and is upright again as it lands.
            .rotationEffect(.degrees(sin(min(1, max(0, along)) * Double.pi) * 9))
            .position(place)
    }
}

/// A saved entry on its way to the total: the day's gold star with a comet's tail, shedding a few small ones.
private struct FlyingStar: View {
    let along: Double
    let goal: CGRect
    let screen: CGSize
    /// Where it sets out, when a moon let it go.
    var from: CGPoint? = nil
    /// From one bank card to another.
    var hops = false
    @Environment(\.colorScheme) private var scheme
    private var way: StarWay {
        let end = CGPoint(x: goal.midX, y: goal.midY)
        if hops, let from { return StarWay.hop(from: from, to: end, screen: screen) }
        return StarWay.to(end, from: from, screen: screen)
    }
    var body: some View {
        let way: StarWay = way
        let atEdge: Bool = goal.midX > screen.width - 44
        let head: Double = along
        let dark: Bool = scheme == .dark
        // One that nobody let go grows out of nothing first.
        let grown: Double = from == nil ? min(1, 0.2 + head * 12) : 1
        Canvas { context, _ in
            guard head < 0.999 else { return }
            let place: (Double) -> CGPoint = { way.point(at: $0) }
            Self.drawTail(in: context, place: place, head: head, dark: dark)
            Self.drawSparks(in: context, place: place, head: head, aside: atEdge ? 0.4 : 1, dark: dark)
            Self.drawStar(in: context, at: place(head), head: hops ? 1 : head, turn: head * 180, grown: grown, dark: dark)
        }
        .frame(width: screen.width, height: screen.height)
    }
    /// One ribbon of light that narrows to nothing, longest in the middle of the flight.
    private static func drawTail(in context: GraphicsContext, place: (Double) -> CGPoint, head: Double, dark: Bool) {
        let reach: Double = min(head, 0.36 * sin(head * Double.pi))
        guard reach > 0.01 else { return }
        let steps = 24
        var left: [CGPoint] = [], right: [CGPoint] = []
        for step in 0...steps {
            let part: Double = Double(step) / Double(steps)
            let at: Double = head - reach * (1 - part)
            let here: CGPoint = place(at), next: CGPoint = place(at + 0.004)
            let dx: CGFloat = next.x - here.x, dy: CGFloat = next.y - here.y
            let length: CGFloat = max(0.001, (dx * dx + dy * dy).squareRoot())
            let half: CGFloat = 6 * CGFloat(part)
            left.append(CGPoint(x: here.x - dy / length * half, y: here.y + dx / length * half))
            right.append(CGPoint(x: here.x + dy / length * half, y: here.y - dx / length * half))
        }
        var ribbon = Path()
        ribbon.move(to: left[0])
        for point in left.dropFirst() { ribbon.addLine(to: point) }
        for point in right.reversed() { ribbon.addLine(to: point) }
        ribbon.closeSubpath()
        let gold: Color = dark ? MoonGold.glow : MoonGold.deep
        let fade = Gradient(colors: [gold.opacity(0), gold.opacity(0.35), gold.opacity(dark ? 0.85 : 0.75)])
        context.fill(ribbon, with: .linearGradient(fade, startPoint: place(head - reach), endPoint: place(head)))
    }
    /// Sparks left behind on the way: each drifts down a little and goes out. Along the edge of the cards they stay close.
    private static func drawSparks(in context: GraphicsContext, place: (Double) -> CGPoint, head: Double, aside: CGFloat, dark: Bool) {
        for index in 0..<11 {
            let born: Double = 0.06 + 0.08 * Double(index)
            let age: Double = (head - born) / 0.3
            guard age > 0, age < 1 else { continue }
            let from: CGPoint = place(born)
            let side: CGFloat = index % 2 == 0 ? -1 : 1
            let x: CGFloat = from.x + side * (5 + 16 * CGFloat(age)) * aside
            let y: CGFloat = from.y + 26 * CGFloat(age * age)
            let size: CGFloat = (index % 3 == 0 ? 8 : 5) * CGFloat(1 - 0.6 * age)
            let box = CGRect(x: x - size / 2, y: y - size / 2, width: size, height: size)
            if index % 3 == 0 {
                StarGold.draw(in: context, at: CGPoint(x: x, y: y), size: size * 1.6, turn: age * 90, opacity: 0.95 * (1 - age))
            } else {
                context.fill(Path(ellipseIn: box), with: .color((dark ? StarGold.middle : StarGold.deep).opacity(0.9 * (1 - age))))
            }
        }
    }
    private static func drawStar(in context: GraphicsContext, at place: CGPoint, head: Double, turn: Double, grown: Double, dark: Bool) {
        // It gives its light away as it arrives, and stays small from one card to another.
        let size: CGFloat = (40 - 12 * CGFloat(head)) * CGFloat(grown)
        // Its glow ends where the figure beside it begins.
        let around: CGFloat = size * (1 - 0.38 * CGFloat(head))
        let halo = CGRect(x: place.x - around, y: place.y - around, width: around * 2, height: around * 2)
        let glow = Gradient(colors: [StarGold.middle.opacity(dark ? 0.7 : 0.85), StarGold.middle.opacity(0)])
        context.fill(Path(ellipseIn: halo), with: .radialGradient(glow, center: place, startRadius: 0, endRadius: around))
        StarGold.draw(in: context, at: place, size: size, turn: turn)
    }
}

/// The star before it flies, as large as it sets out.
private struct WaitingStar: View {
    var body: some View {
        Canvas { context, size in
            let middle = CGPoint(x: size.width / 2, y: size.height / 2)
            let glow = Gradient(colors: [StarGold.middle.opacity(0.8), StarGold.middle.opacity(0)])
            context.fill(Path(ellipseIn: CGRect(origin: .zero, size: size)), with: .radialGradient(glow, center: middle, startRadius: 0, endRadius: size.width / 2))
            StarGold.draw(in: context, at: middle, size: 40)
        }
        .frame(width: 80, height: 80)
    }
}

/// Sparks where the star lands, away from the figure beside it.
private struct StarBurst: View, Animatable {
    var spread: Double
    var animatableData: Double {
        get { spread }
        set { spread = newValue }
    }
    let goal: CGRect
    /// At the end of a bank card they go up and down its edge.
    var atEdge = false
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let gold: Color = scheme == .dark ? StarGold.middle : StarGold.deep
        let way: SparkWay = atEdge ? .edge : .right
        Canvas { context, _ in
            guard spread > 0.001, spread < 0.999 else { return }
            let out: Double = 1 - (1 - spread) * (1 - spread)
            for index in 0..<11 {
                let angle: Double = way.angle(index, of: 11)
                let reach: Double = (index % 2 == 0 ? 1 : 0.62) * (4 + 28 * out)
                let x: CGFloat = goal.midX + CGFloat(cos(angle) * reach)
                let y: CGFloat = goal.midY + CGFloat(sin(angle) * reach)
                if index % 2 == 0 {
                    StarGold.draw(in: context, at: CGPoint(x: x, y: y), size: 15 * CGFloat(1 - 0.65 * spread), turn: spread * 120,
                                  opacity: min(1, (1 - spread) * 1.6))
                } else {
                    let size: CGFloat = 5 * CGFloat(1 - 0.7 * spread)
                    context.fill(Path(ellipseIn: CGRect(x: x - size / 2, y: y - size / 2, width: size, height: size)), with: .color(gold.opacity(1 - spread)))
                }
            }
        }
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

/// The balance on an account's card, which keeps its old figure until the star that moves the money has been there.
struct CardFigure<Content: View>: View {
    let account: String
    let value: Int
    @ViewBuilder let content: (Int) -> Content
    @ObservedObject private var stage = MoonStage.shared
    @State private var shown: Int?
    private var waits: Bool { stage.waiting.contains(account) }
    var body: some View {
        content(waits ? (shown ?? value) : value)
            .onChange(of: value, initial: true) { _, new in if !waits { shown = new } }
            .onChange(of: waits) { _, waits in if !waits { shown = value } }
    }
}
/// A bank card the star has just been to gives a little under it, and light crosses it once more.
struct CardTouched: ViewModifier {
    let account: String
    @ObservedObject private var stage = MoonStage.shared
    @Environment(\.cardGleam) private var dealt
    func body(content: Content) -> some View {
        let touches: Int = stage.touches[account] ?? 0
        content
            .environment(\.cardGleam, touches == 0 ? dealt : CardGleam(beat: dealt.beat + touches, wait: 0.05))
            .keyframeAnimator(initialValue: CGFloat(1), trigger: touches) { view, size in
                view.scaleEffect(size)
            } keyframes: { _ in
                CubicKeyframe(0.972, duration: 0.09)
                SpringKeyframe(1, duration: 0.42, spring: .smooth(duration: 0.34))
            }
    }
}

/// Light that runs once along the bar under a total as a star lands: through its colours, never through the figures, which
/// keep their own colour.
struct RibbonLight: View {
    @ObservedObject private var stage = MoonStage.shared
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @Environment(\.ambientActive) private var active
    @State private var place: CGFloat = 1.3
    var body: some View {
        GeometryReader { proxy in
            if place < 1.3 {
                LinearGradient(colors: [Color.white.opacity(0), Color.white.opacity(0.9), Color.white.opacity(0)], startPoint: .leading, endPoint: .trailing)
                    .frame(width: proxy.size.width * 0.36)
                    .position(x: proxy.size.width * place, y: proxy.size.height / 2)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onChange(of: stage.starLandings) { _, _ in
            guard active, !reduceMotion else { return }
            var still = Transaction(animation: nil)
            still.disablesAnimations = true
            withTransaction(still) { place = -0.3 }
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(16))
                withAnimation(.easeInOut(duration: 0.95 * PreviewMarks.slow)) { place = 1.29 }
                try? await Task.sleep(for: .milliseconds(Int(1000 * PreviewMarks.slow)))
                place = 1.3
            }
        }
    }
}

// MARK: - The moon in its place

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
            }, action: { before, amount in
                if MoonPull.shared.amount != amount { MoonPull.shared.amount = amount }
                // As near as it comes.
                if amount >= MoonPull.reach && before < MoonPull.reach { FeedbackHaptics.play(.landed) }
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

// MARK: - The phone in the hand

/// How the phone leans in the hand, for the light on the bank cards and some depth in the sky. It is measured against
/// the way the phone has been held for the last seconds, so everything comes to rest in the middle however it is held.
/// Only gravity is read and nothing is kept; it runs only while a page that uses it is in view.
@MainActor final class PhoneTilt: ObservableObject {
    static let shared = PhoneTilt()
    /// Sideways and towards or away from the person, each from -1 to 1.
    @Published private(set) var lean = CGPoint(x: UserDefaults.standard.double(forKey: "previewTiltX"), y: UserDefaults.standard.double(forKey: "previewTiltY"))
    /// Which way things fall on the screen: to the right and down, 1 for all of the earth's pull, more when it is shaken.
    let falling = PassthroughSubject<CGPoint, Never>()
    /// Made when a page first asks for it, never while the app starts.
    private var sensor: CMMotionManager?
    private var rest: CGPoint?
    /// Who wants to know. The sensor rests when nobody does.
    private var askers: Set<String> = []

    func follow(_ wanted: Bool, for asker: String = "tabs") {
        if UserDefaults.standard.object(forKey: "previewTiltX") != nil { return }
        if UserDefaults.standard.bool(forKey: "previewLean") && asker == "jar" { PreviewLean.run(wanted, falling); return }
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
            let gravity: CMAcceleration = motion.gravity, push: CMAcceleration = motion.userAcceleration
            let reading = CGPoint(x: gravity.x, y: atan2(gravity.z, -gravity.y))
            // What lies in the phone is left behind when it is pushed.
            let fall = CGPoint(x: gravity.x - 1.2 * push.x, y: 1.2 * push.y - gravity.y)
            Task { @MainActor [weak self] in
                self?.read(reading)
                self?.falling.send(fall)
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

/// Moves with the phone by a few points: near things one way, far things the other, which gives the sky its depth.
struct TiltDepth: ViewModifier {
    /// Points at the most. Below zero for what lies far behind the page.
    let points: CGFloat
    @ObservedObject private var tilt = PhoneTilt.shared
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    func body(content: Content) -> some View {
        let lean: CGPoint = reduceMotion ? .zero : tilt.lean
        content.offset(x: lean.x * points, y: -lean.y * points)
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
            .onAppear { if !drawn && Entrance.cards.missed(after) { drawn = true; PreviewMarks.card("simply there", String(Int(((after - 0.05) / 0.04).rounded()))) } }
            .task(id: active) {
                guard active, !drawn else { return }
                guard let wait = Entrance.cards.wait(after) else { drawn = true; return }
                PreviewMarks.card("in view, comes up in " + String(Int(wait * 1000)) + " ms", String(Int(((after - 0.05) / 0.04).rounded())))
                // The first card speaks for all of them: one soft tick for each as it comes to rest.
                if after == Self.after(0) { FeedbackHaptics.play(.dealt(count)) }
                if after < 0.06 { PreviewMarks.mark("appCards") }; withAnimation(.spring(duration: 0.62 * PreviewMarks.slow, bounce: 0.2).delay(wait * PreviewMarks.slow)) { drawn = true }
                gleam = CardGleam(beat: 1, wait: (wait + 0.32) * PreviewMarks.slow)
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
    nonisolated static let length: Double = 1.05 * PreviewMarks.slow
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

/// The gold of a button to press: a capsule of the stars' own gold. Light crosses it once, under its words, as soon as it
/// can be pressed.
struct GoldCapsule: ViewModifier {
    /// Seconds until then; nil while the button isn't there yet.
    let lit: Double?
    @State private var gleam = CardGleam()
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    func body(content: Content) -> some View {
        content
            .background {
                PassingLight(gleam: gleam, pale: true)
                    .background(StarGold.fill)
                    .clipShape(Capsule())
            }
            .onChange(of: lit, initial: true) { _, lit in
                guard let lit, !reduceMotion else { return }
                gleam = CardGleam(beat: gleam.beat + 1, wait: max(0.05, lit))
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

/// The preview's stopwatch; never part of the app. It tells the recorder on the Mac when a motion begins.
enum PreviewMarks {
    static let slow: Double = { let value = UserDefaults.standard.double(forKey: "previewSlow"); return value > 0 ? value : 1 }()
    private static var counts: [String: Int] = [:]
    static func mark(_ name: String) {
        counts[name, default: 0] += 1
        write("MOTION|" + name + String(counts[name] ?? 1) + "|" + String(format: "%.3f", Date().timeIntervalSince1970) + "\n")
    }
    /// What a bank card does, and when.
    static func card(_ event: String, _ id: String) { write("MOTIONCARD|" + event + "|" + id + "|" + String(format: "%.3f", Date().timeIntervalSince1970) + "\n") }
    /// A remark for the log, without a sheet of frames.
    static func note(_ words: String) { write("MOTIONNOTE|" + words + "\n") }
    private static func write(_ line: String) {
        let path = "/tmp/motionapp.txt"
        if let handle = FileHandle(forWritingAtPath: path) {
            handle.seekToEndOfFile(); handle.write(Data(line.utf8)); try? handle.close()
        } else { try? line.write(toFile: path, atomically: false, encoding: .utf8) }
    }
}

/// The preview's hand; never part of the app. It leans the phone to the right, to the left, lays it down, and shakes it.
@MainActor enum PreviewLean {
    private static var running: Task<Void, Never>?
    static func run(_ wanted: Bool, _ falling: PassthroughSubject<CGPoint, Never>) {
        running?.cancel(); running = nil
        guard wanted else { return }
        let start = Date()
        running = Task { @MainActor in
            PreviewMarks.mark("appLean")
            while !Task.isCancelled {
                falling.send(pull(Date().timeIntervalSince(start)))
                do { try await Task.sleep(for: .milliseconds(33)) } catch { return }
            }
        }
    }
    private static func pull(_ t: Double) -> CGPoint {
        func hold(_ angle: Double) -> CGPoint { CGPoint(x: sin(angle), y: cos(angle)) }
        func ease(_ from: Double, _ to: Double, _ begin: Double, _ length: Double) -> Double {
            let part: Double = max(0, min(1, (t - begin) / length))
            return from + (to - from) * part * part * (3 - 2 * part)
        }
        if t < 1.5 { return hold(0) }
        if t < 3.5 { return hold(ease(0, 0.85, 1.5, 0.6)) }
        if t < 5.5 { return hold(ease(0.85, -0.85, 3.5, 0.8)) }
        if t < 7 { return hold(ease(-0.85, 0, 5.5, 0.5)) }
        if t < 8 { return CGPoint(x: 2.6 * sin((t - 7) * 2 * Double.pi * 3), y: 1 - 1.6 * sin((t - 7) * 2 * Double.pi * 2)) }
        return hold(0)
    }
}
