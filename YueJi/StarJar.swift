import SwiftUI

/// The jar on a savings goal's page. What is saved lies in it as stars, forty for the whole goal, and the moon sits on its
/// rim. Money put in falls from the moon as new stars; they pile up, lean with the phone in the hand, tick softly as they
/// land, and jump when the jar is tapped. With Reduce Motion or Animations off they simply lie there.

// MARK: - Its life on the screen

/// The stars of one jar on the screen: their clock, the phone they lie in, and what they feel like as they land.
@MainActor private final class JarLife: ObservableObject {
    /// Something in it moves.
    @Published private(set) var awake = false
    private(set) var physics = JarPhysics()
    private var last: Date?
    private var owed: Double = 0
    private var ticked = Date.distantPast
    /// How strongly the hand feels them: softly while the page opens.
    private var touch: Double = 0
    private var asleepPull = CGPoint(x: 0, y: 1)

    func open(_ share: Double, moves: Bool) {
        guard physics.stars.isEmpty else { return }
        if moves {
            touch = 0.45
            physics.pour(JarPhysics.sizes(share), every: 0.022, after: 0.3)
            stir()
        } else {
            physics.settle(share)
            objectWillChange.send()
        }
    }
    func change(from old: Double, to new: Double, moves: Bool) {
        guard moves else { physics.settle(new); objectWillChange.send(); return }
        touch = 1
        if new > old {
            // Something always falls, however little it was.
            var falling: [Double] = JarPhysics.sizes(min(1, new) - min(1, old))
            if falling.isEmpty && old < 1 { falling = [5.2] }
            physics.pour(falling, every: JarPhysics.gap(falling.count), after: 0.28)
        } else {
            physics.take(downTo: new)
        }
        stir()
    }
    func toss(_ strength: Double = 1) {
        touch = 1
        physics.toss(strength)
        stir()
    }
    /// The phone in the hand leans another way, or is shaken.
    func lean(_ pull: CGPoint) {
        guard !physics.stars.isEmpty else { return }
        let pull: CGPoint = JarPhysics.fall(pull, before: physics.pull)
        physics.pull = pull
        if !awake {
            let dx: CGFloat = pull.x - asleepPull.x, dy: CGFloat = pull.y - asleepPull.y
            guard dx * dx + dy * dy > 0.012 else { return }
            touch = 0.7
            stir()
        }
    }
    private func stir() {
        physics.wake()
        if !awake { last = nil; awake = true }
    }
    /// The stars at this moment.
    func stars(at now: Date) -> [JarPhysics.Star] {
        guard awake else { return physics.stars }
        if let last {
            owed += max(0, min(0.05, now.timeIntervalSince(last)))
            while owed >= JarPhysics.step && !physics.asleep { physics.step(); owed -= JarPhysics.step }
            feel(now)
        }
        last = now
        if physics.asleep {
            asleepPull = physics.pull
            // Not while it is being drawn.
            Task { @MainActor [weak self] in if self?.physics.asleep == true { self?.awake = false } }
        }
        return physics.stars
    }
    private func feel(_ now: Date) {
        guard now.timeIntervalSince(ticked) > 0.05 else { return }
        let hard: Double = physics.takeHardest() * touch
        guard hard > 0.2 else { return }
        ticked = now
        FeedbackHaptics.play(.tick(min(0.8, (hard - 0.2) * 0.9)))
    }
}

// MARK: - On the page

struct StarJar: View {
    /// What is saved, as a share of the goal; more than 1 once it is passed.
    let share: Double
    /// Goes up when the goal is reached.
    var celebrate = 0
    /// The full jar has shone: the moon's card may come.
    var shone: () -> Void = {}
    @Environment(\.colorScheme) private var scheme
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @StateObject private var life = JarLife()
    @State private var hops = 0
    @State private var high: Double = 0.6
    @State private var mood: MoonMood?
    @State private var watching = false
    /// Its own star has just gone into the jar.
    @State private var starless = false
    @State private var glow: Double = 0
    @State private var calming: Task<Void, Never>?
    private var moves: Bool { !reduceMotion && ElegantMotion.enabled }
    /// Nothing in it yet: it wonders when the first star will come.
    private var resting: MoonMood { share >= 1 ? .proud : (share > 0 ? .happy : .curious) }

    var body: some View {
        let dark: Bool = scheme == .dark
        ZStack(alignment: .topLeading) {
            TimelineView(.animation(minimumInterval: 1.0 / 60, paused: !life.awake)) { line in
                let stars: [JarPhysics.Star] = life.stars(at: line.date)
                Canvas { context, _ in JarDrawing.draw(stars, dark: dark, in: context) }
            }
            .contentShape(Rectangle())
            .onTapGesture(perform: toss)
            JarLight(dark: dark).opacity(glow)
            MoonFriend(mood: mood ?? resting, size: 98, hops: hops, high: high, star: !starless,
                       look: watching ? CGPoint(x: 5, y: 17) : .zero)
                .moonTap {
                    Feedback.play(.moon)
                    hop(0.8)
                }
                .offset(x: 82, y: -7)
        }
        .frame(width: JarPhysics.size.width, height: JarPhysics.size.height)
        .onAppear {
            life.open(share, moves: moves)
            if moves && share > 0 { watch(for: 1.6) }
        }
        .onChange(of: share) { old, new in changed(from: old, to: new) }
        .onChange(of: celebrate) { _, _ in cheer() }
        .modifier(JarLean(life: life, follows: moves))
        .accessibilityHidden(true)
    }
    private func hop(_ height: Double) {
        high = height
        hops += 1
    }
    /// It looks into the jar for a while.
    private func watch(for seconds: Double, feeling: MoonMood? = nil) {
        calming?.cancel()
        watching = feeling == nil
        mood = feeling
        calming = Task { @MainActor in
            do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
            watching = false
            mood = nil
            withAnimation(.spring(duration: 0.4, bounce: 0.4)) { starless = false }
        }
    }
    private func toss() {
        guard moves else { return }
        guard !life.physics.stars.isEmpty else { hop(0.4); return }
        life.toss()
        watch(for: 1.4)
        hop(0.5)
    }
    private func changed(from old: Double, to new: Double) {
        life.change(from: old, to: new, moves: moves)
        guard new > old else { watch(for: 1.4); return }
        // The first star that falls is its own.
        starless = moves && old < 1
        watch(for: 2, feeling: .cheer)
        hop(0.8)
    }
    private func cheer() {
        guard moves else { shone(); return }
        Task { @MainActor in
            // The last star has to land first; a busy phone lets them fall more slowly.
            let began = Date()
            repeat { try? await Task.sleep(for: .milliseconds(80)) } while life.physics.pouring && Date().timeIntervalSince(began) < 5
            try? await Task.sleep(for: .seconds(0.45))
            life.toss(1.1)
            hop(1)
            withAnimation(.easeOut(duration: 0.3)) { glow = 1 }
            withAnimation(.easeInOut(duration: 1.3).delay(0.45)) { glow = 0 }
            try? await Task.sleep(for: .seconds(1.6))
            shone()
        }
    }
}

/// The jar lies in the hand: its stars go where the phone leans.
private struct JarLean: ViewModifier {
    let life: JarLife
    let follows: Bool
    @Environment(\.scenePhase) private var phase
    private var wanted: Bool { follows && phase == .active && !ProcessInfo.processInfo.isLowPowerModeEnabled }
    func body(content: Content) -> some View {
        content
            .task(id: wanted) {
                guard wanted else { PhoneTilt.shared.follow(false, for: "jar"); return }
                // Not while the page is still sliding in.
                do { try await Task.sleep(for: .milliseconds(700)) } catch { return }
                PhoneTilt.shared.follow(true, for: "jar")
            }
            .onReceive(PhoneTilt.shared.falling) { life.lean($0) }
            .onDisappear { PhoneTilt.shared.follow(false, for: "jar") }
    }
}

// MARK: - Its light, and the small one

/// The whole jar alight, for the moment its goal is reached.
private struct JarLight: View {
    let dark: Bool
    var body: some View {
        Canvas { context, _ in
            let gold = Color(red: 1, green: 214 / 255, blue: 102 / 255)
            let center = CGPoint(x: JarPhysics.middle, y: 196)
            context.fill(Path(CGRect(x: 0, y: 60, width: 300, height: 226)),
                         with: .radialGradient(Gradient(colors: [gold.opacity(dark ? 0.5 : 0.62), gold.opacity(0)]), center: center, startRadius: 20, endRadius: 136))
            context.stroke(JarDrawing.glass, with: .color(gold), style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
        }
        .allowsHitTesting(false)
    }
}

/// A goal's jar in a list: the same jar, small, with as many stars as its share.
struct MiniJar: View {
    let share: Double
    @Environment(\.colorScheme) private var scheme
    static let size = CGSize(width: 54, height: 64)
    /// As many as fit.
    private static let most = 23
    /// At least one as soon as something is saved, and all of them only when it is reached.
    static func count(_ share: Double) -> Int {
        guard share > 0 else { return 0 }
        return share >= 1 ? most : min(most - 1, max(1, Int((share * Double(most)).rounded())))
    }
    private static let glass: Path = {
        func p(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x, y: y) }
        var path = Path()
        path.move(to: p(13, 8))
        path.addLine(to: p(13, 12))
        path.addCurve(to: p(4, 25), control1: p(13, 16), control2: p(4, 15))
        path.addLine(to: p(4, 49))
        path.addQuadCurve(to: p(15, 60), control: p(4, 60))
        path.addLine(to: p(39, 60))
        path.addQuadCurve(to: p(50, 49), control: p(50, 60))
        path.addLine(to: p(50, 25))
        path.addCurve(to: p(41, 12), control1: p(50, 15), control2: p(41, 16))
        path.addLine(to: p(41, 8))
        return path
    }()

    var body: some View {
        let dark: Bool = scheme == .dark
        Canvas { context, _ in
            let back = Gradient(stops: [Gradient.Stop(color: JarDrawing.haze(0.3, dark: dark), location: 0), Gradient.Stop(color: JarDrawing.haze(0.1, dark: dark), location: 0.25),
                                        Gradient.Stop(color: JarDrawing.haze(0.08, dark: dark), location: 0.7), Gradient.Stop(color: JarDrawing.haze(0.28, dark: dark), location: 1)])
            context.fill(Self.glass, with: .linearGradient(back, startPoint: CGPoint(x: 4, y: 0), endPoint: CGPoint(x: 50, y: 0)))
            Self.pile(Self.count(share), share: min(1, share), dark: dark, in: context)
            context.stroke(Self.glass, with: .color(JarDrawing.line(0.6, dark: dark)), style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
            let ring = Path(roundedRect: CGRect(x: 9.5, y: 4, width: 35, height: 5.6), cornerRadius: 2.8)
            context.fill(ring, with: .color(dark ? Color(red: 168 / 255, green: 188 / 255, blue: 248 / 255, opacity: 0.6) : Color(red: 158 / 255, green: 182 / 255, blue: 250 / 255, opacity: 0.85)))
            context.stroke(ring, with: .color(JarDrawing.line(0.5, dark: dark)), lineWidth: 0.8)
            var gleam = Path()
            gleam.move(to: CGPoint(x: 8.5, y: 27))
            gleam.addLine(to: CGPoint(x: 8.5, y: 38))
            context.stroke(gleam, with: .color(.white.opacity(dark ? 0.4 : 0.95)), style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .accessibilityHidden(true)
    }
    private static func pile(_ count: Int, share: Double, dark: Bool, in context: GraphicsContext) {
        guard count > 0 else { return }
        let gold = Color(red: 1, green: 205 / 255, blue: 80 / 255)
        var inside = context
        inside.clip(to: glass)
        inside.fill(Path(CGRect(x: 0, y: 0, width: 54, height: 64)),
                    with: .radialGradient(Gradient(colors: [gold.opacity(dark ? 0.4 : 0.45), gold.opacity(0)]), center: CGPoint(x: 27, y: 57 - 20 * share), startRadius: 0, endRadius: 30))
        var number = 0
        for row in 0..<5 {
            let columns: Int = row % 2 == 0 ? 5 : 4
            // From the middle outwards, so that a row that isn't full is a small heap.
            for column in [2, 1, 3, 0, 4] where column < columns && number < count {
                let odd: Double = JarPhysics.chance(number, 0)
                let x: Double = 27 + (Double(column) - Double(columns - 1) / 2) * 8.6 + (odd - 0.5) * 1.4
                let y: Double = 54.6 - Double(row) * 7.6 + (odd - 0.5) * 1.2
                JarDrawing.star(x, y, radius: 4.5, turn: odd * 2 * Double.pi, tint: number, in: context)
                number += 1
            }
        }
    }
}
