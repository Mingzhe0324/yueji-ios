import SwiftUI

/// The jar on a savings goal's page. What is saved lies in it as stars, forty for the whole goal, and the moon sits on its
/// rim. Money put in falls from the moon as new stars; they pile up, lean with the phone in the hand, tick softly as they
/// land, and jump when the jar is tapped. With Reduce Motion or Animations off they simply lie there.

// MARK: - The stars in it

/// Stars falling and piling up in a jar. It knows neither a screen nor a clock, so a test can run it.
struct JarPhysics {
    struct Star: Identifiable {
        let id: Int
        /// Its middle, in the drawing's points.
        var x: Double
        var y: Double
        /// As close as others come; its points reach a little further.
        var radius: Double
        var vx: Double = 0
        var vy: Double = 0
        /// How far it is turned, in radians, and how fast it turns.
        var turn: Double = 0
        var spin: Double = 0
        /// On its way in through the neck.
        var coming = false
        /// Seconds until it sets out.
        var wait: Double = 0
        /// Seconds since it was taken out; 0 while it belongs to the jar.
        var gone: Double = 0
        // Where and how fast it was before a step, and what it touched in it: 1 another star, 2 the glass.
        fileprivate var fromX: Double = 0
        fileprivate var fromY: Double = 0
        fileprivate var wasX: Double = 0
        fileprivate var wasY: Double = 0
        fileprivate var wallX: Double = 0
        fileprivate var wallY: Double = 0
        fileprivate var touched = 0
        /// It has met the pile or the glass.
        fileprivate var landed = false
        fileprivate var restX: Double = 1e9
        fileprivate var restY: Double = 1e9
        fileprivate var apart: Bool { wait > 0 || gone > 0 }
    }

    /// The whole drawing, with the moon on the rim.
    static let size = CGSize(width: 300, height: 286)
    /// The inside of the glass: a body with round corners and a neck.
    static let middle: Double = 150
    static let top: Double = 116
    static let bottom: Double = 270
    static let half: Double = 88
    static let corner: Double = 40
    static let neck: Double = 53
    static let rim: Double = 92
    /// A whole star. Forty of them fill the body up to the neck.
    static let whole: Double = 12.4
    static let count = 40
    /// Where the pile stands at a quarter, a half and three quarters.
    static let marks: [Double] = [233, 199, 164]
    /// One step, in seconds.
    static let step: Double = 1.0 / 120

    private(set) var stars: [Star] = []
    /// Nothing moves any more.
    private(set) var asleep = true
    /// Which way things fall: 1 downwards is the phone held upright.
    var pull = CGPoint(x: 0, y: 1)
    /// How hard the hardest star has landed since somebody last asked, 0–1.
    private(set) var hardest: Double = 0
    private var next = 0
    private var age: Double = 0
    private var span: Double = 0
    private var still: Double = 0

    /// Whole stars and a smaller one for the rest: together they take exactly the share that is saved.
    static func sizes(_ share: Double) -> [Double] {
        let amount: Double = max(0, min(1, share)) * Double(count)
        let full = Int((amount + 1e-9).rounded(.down))
        let rest: Double = amount - Double(full)
        var sizes = [Double](repeating: whole, count: full)
        if rest > 0.02 { sizes.append(max(5.2, whole * rest.squareRoot())) }
        return sizes
    }
    /// A number from 0 to 1 that is always the same for the same star.
    static func chance(_ index: Int, _ salt: Double) -> Double {
        let value: Double = sin(Double(index) * 12.9898 + salt * 78.233) * 43758.5453
        return value - value.rounded(.down)
    }

    /// Which way things fall in a jar held like this. On a table nothing pulls them along the screen: they stay where
    /// they last fell.
    static func fall(_ pull: CGPoint, before: CGPoint) -> CGPoint {
        let much: CGFloat = (pull.x * pull.x + pull.y * pull.y).squareRoot()
        if much > 0.3 {
            let scale: CGFloat = min(2.4, much * 1.1) / much
            return CGPoint(x: pull.x * scale, y: pull.y * scale)
        }
        let old: CGFloat = (before.x * before.x + before.y * before.y).squareRoot()
        guard old > 0.01 else { return CGPoint(x: 0, y: 0.3) }
        return CGPoint(x: before.x * 0.3 / old, y: before.y * 0.3 / old)
    }

    mutating func wake() {
        asleep = false
        still = 0
        age = 0
    }
    /// How hard it was since the last time, and starts over.
    mutating func takeHardest() -> Double {
        defer { hardest = 0 }
        return hardest
    }
    /// Some are still on their way in. In a full jar the last one lies in the neck: it has arrived too.
    var pouring: Bool { stars.contains { $0.coming && !$0.landed } }
    /// The time between two of so many stars: a few can be counted, many are a shower of a second and a half.
    static func gap(_ count: Int) -> Double { min(0.09, 1.5 / Double(max(1, count))) }
    /// Stars of these sizes let go above the neck, one after another.
    mutating func pour(_ sizes: [Double], every gap: Double, after delay: Double = 0) {
        for (place, radius) in sizes.enumerated() {
            let side: Double = Double(place % 3 - 1) * 13 + 5 * sin(Double(next) * 7.3)
            var star = Star(id: next, x: Self.middle + side, y: 30, radius: radius)
            star.vy = 60
            star.turn = Double(next) * 1.3
            star.spin = sin(Double(next) * 2.1) * 9
            star.coming = true
            star.wait = delay + gap * Double(place) + 0.0001
            stars.append(star)
            next += 1
        }
        if !sizes.isEmpty { wake() }
    }
    /// The highest stars leave through the neck until no more than this share is left, and a last one becomes as small
    /// as it has to.
    mutating func take(downTo share: Double) {
        let left: [Double] = Self.sizes(share)
        var kept: [Int] = stars.indices.filter { stars[$0].gone == 0 }.sorted { stars[$0].y > stars[$1].y }
        while kept.count > left.count {
            let index: Int = kept.removeLast()
            stars[index].gone = 0.0001
            stars[index].wait = 0
            stars[index].vx = (Self.middle - stars[index].x) * 1.6
            stars[index].vy = -120
        }
        for (place, index) in kept.enumerated() where place < left.count { stars[index].radius = left[place] }
        wake()
    }
    /// The jar was tapped, or the goal is reached: everything in it jumps.
    mutating func toss(_ strength: Double = 1) {
        for index in stars.indices where !stars[index].apart && !stars[index].coming {
            let id: Int = stars[index].id
            stars[index].vy -= (430 + 170 * Self.chance(id, 3.1)) * strength
            stars[index].vx += 130 * (Self.chance(id, 5.7) - 0.5) * strength
            stars[index].spin += 7 * (Self.chance(id, 9.2) - 0.5) * strength
        }
        wake()
    }
    /// Lets everything fall and come to rest at once, for a page that doesn't move.
    mutating func settle(_ share: Double) {
        stars = []
        pour(Self.sizes(share), every: 0.022)
        var steps = 0
        while !asleep && steps < 720 { step(); steps += 1 }
        for index in stars.indices { stars[index].vx = 0; stars[index].vy = 0; stars[index].spin = 0 }
        asleep = true
        hardest = 0
    }

    // MARK: One step

    /// How far a place is inside the glass, and which way leads further in.
    private struct Wall { var depth: Double; var x: Double; var y: Double }
    static func depth(_ x: Double, _ y: Double) -> Double { wall(x, y).depth }
    private static func wall(_ x: Double, _ y: Double) -> Wall {
        let dx: Double = x - middle, dy: Double = y - (top + bottom) / 2
        let qx: Double = abs(dx) - (half - corner), qy: Double = abs(dy) - ((bottom - top) / 2 - corner)
        let body: Wall
        if qx > 0 && qy > 0 {
            let far: Double = max(1e-6, (qx * qx + qy * qy).squareRoot())
            body = Wall(depth: corner - far, x: (dx > 0 ? -1 : 1) * qx / far, y: (dy > 0 ? -1 : 1) * qy / far)
        } else if qx > qy {
            body = Wall(depth: corner - qx, x: dx > 0 ? -1 : 1, y: 0)
        } else {
            body = Wall(depth: corner - qy, x: 0, y: dy > 0 ? -1 : 1)
        }
        // The neck opens into the body.
        guard y < top + 26 else { return body }
        let side: Double = neck - abs(dx), up: Double = y - rim
        let throat: Wall = side < up ? Wall(depth: side, x: dx > 0 ? -1 : 1, y: 0) : Wall(depth: up, x: 0, y: 1)
        return body.depth > throat.depth ? body : throat
    }

    mutating func step() {
        let h: Double = Self.step
        let gravity: Double = 1500
        let pullX: Double = Double(pull.x), pullY: Double = Double(pull.y)
        var hardest: Double = self.hardest
        age += h
        // The longer since something happened, the more of every movement is lost, so that a full jar comes to rest too.
        let calm: Double = age < 2 ? 0.992 : max(0.9, 0.992 - (age - 2) * 0.04)
        stars.withUnsafeMutableBufferPointer { s in
            let n: Int = s.count
            for i in 0..<n {
                if s[i].wait > 0 {
                    s[i].wait -= h
                    if s[i].wait > 0 { continue }
                }
                if s[i].gone > 0 {
                    s[i].vy -= 2600 * h
                    s[i].x += s[i].vx * h
                    s[i].y += s[i].vy * h
                    s[i].turn += s[i].spin * h
                    s[i].gone += h
                    continue
                }
                s[i].fromX = s[i].x
                s[i].fromY = s[i].y
                s[i].vx += (s[i].coming ? 0 : pullX) * gravity * h
                s[i].vy += (s[i].coming ? 1 : pullY) * gravity * h
                let speed: Double = (s[i].vx * s[i].vx + s[i].vy * s[i].vy).squareRoot()
                if speed > 900 { s[i].vx *= 900 / speed; s[i].vy *= 900 / speed }
                s[i].wasX = s[i].vx
                s[i].wasY = s[i].vy
                s[i].x += s[i].vx * h
                s[i].y += s[i].vy * h
                s[i].touched = 0
            }
            for turn in 0..<7 {
                for i in 0..<n where !s[i].apart {
                    for j in (i + 1)..<max(i + 1, n) where !s[j].apart {
                        // Those still falling in don't push each other aside.
                        if s[i].coming && s[j].coming { continue }
                        let dx: Double = s[j].x - s[i].x, dy: Double = s[j].y - s[i].y
                        let far: Double = s[i].radius + s[j].radius
                        let square: Double = dx * dx + dy * dy
                        if square >= far * far || square < 1e-6 { continue }
                        let distance: Double = square.squareRoot()
                        let over: Double = far - distance
                        var nx: Double = dx / distance, ny: Double = dy / distance
                        if turn == 0 {
                            // One that stands right on top of another leans to a side, as a star would.
                            let side: Double = nx * pullY - ny * pullX
                            if abs(side) < 0.34 {
                                let sign: Double = side == 0 ? ((i + j) % 2 == 0 ? -1 : 1) : (side > 0 ? 1 : -1)
                                let below: Double = ny * pullY + nx * pullX > 0 ? -1 : 1
                                let c: Double = 0.99875, q: Double = 0.04998 * sign * below
                                let turned: Double = nx * c - ny * q
                                ny = nx * q + ny * c
                                nx = turned
                            }
                        }
                        let ri: Double = s[i].radius * s[i].radius, rj: Double = s[j].radius * s[j].radius
                        let mine: Double = rj / (ri + rj), yours: Double = 1 - mine
                        // They slide off each other and lose a little of it.
                        let alongX: Double = (s[j].x - s[j].fromX) - (s[i].x - s[i].fromX)
                        let alongY: Double = (s[j].y - s[j].fromY) - (s[i].y - s[i].fromY)
                        let slide: Double = alongY * nx - alongX * ny
                        let rub: Double = max(-over * 0.12, min(over * 0.12, slide * 0.5))
                        let awayX: Double = nx * over + ny * rub, awayY: Double = ny * over - nx * rub
                        s[i].x -= awayX * mine
                        s[i].y -= awayY * mine
                        s[j].x += awayX * yours
                        s[j].y += awayY * yours
                        s[i].touched = max(s[i].touched, 1)
                        s[j].touched = max(s[j].touched, 1)
                    }
                }
                for i in 0..<n where !s[i].apart {
                    if s[i].coming {
                        let room: Double = Self.neck - s[i].radius
                        s[i].x = max(Self.middle - room, min(Self.middle + room, s[i].x))
                        if s[i].y > Self.rim + s[i].radius { s[i].coming = false }
                        continue
                    }
                    let wall: Wall = Self.wall(s[i].x, s[i].y)
                    let over: Double = s[i].radius - wall.depth
                    if over <= 0 { continue }
                    s[i].x += wall.x * over
                    s[i].y += wall.y * over
                    s[i].touched = 2
                    s[i].wallX = wall.x
                    s[i].wallY = wall.y
                    let alongX: Double = s[i].x - s[i].fromX, alongY: Double = s[i].y - s[i].fromY
                    let slide: Double = alongY * wall.x - alongX * wall.y
                    let rub: Double = max(-over * 0.1, min(over * 0.1, slide))
                    s[i].x += wall.y * rub
                    s[i].y -= wall.x * rub
                }
            }
            for i in 0..<n where !s[i].apart {
                s[i].vx = (s[i].x - s[i].fromX) / h
                s[i].vy = (s[i].y - s[i].fromY) / h
                // Two that meet in the neck push each other away: it hops there, and never flies past the moon.
                if s[i].coming && s[i].vy < -180 { s[i].vy = -180 }
                if s[i].touched > 0 {
                    s[i].landed = true
                    // What it lost in this moment is how hard it hit.
                    let lostX: Double = s[i].wasX - s[i].vx, lostY: Double = s[i].wasY - s[i].vy
                    let hit: Double = (lostX * lostX + lostY * lostY).squareRoot()
                    if hit > 110 { hardest = max(hardest, min(1, hit / 620)) }
                    if s[i].touched == 2 {
                        let into: Double = -(s[i].wasX * s[i].wallX + s[i].wasY * s[i].wallY)
                        if into > 90 {
                            s[i].vx += s[i].wallX * into * 0.24
                            s[i].vy += s[i].wallY * into * 0.24
                        }
                        let roll: Double = (s[i].vy * s[i].wallX - s[i].vx * s[i].wallY) / s[i].radius
                        s[i].spin += (roll - s[i].spin) * 0.25
                    } else {
                        s[i].spin *= 0.94
                    }
                    s[i].vx *= calm
                    s[i].vy *= calm
                }
                s[i].turn += s[i].spin * h
            }
        }
        self.hardest = hardest
        if stars.contains(where: { $0.gone >= 0.6 }) { stars.removeAll { $0.gone >= 0.6 } }
        rest(h)
    }
    /// At rest once nothing has gone anywhere for a while; the last trembling doesn't count.
    private mutating func rest(_ h: Double) {
        span += h
        guard span >= 0.2 else { return }
        var far: Double = 0
        for i in stars.indices {
            let dx: Double = stars[i].x - stars[i].restX, dy: Double = stars[i].y - stars[i].restY
            far = max(far, stars[i].apart ? 9 : (dx * dx + dy * dy).squareRoot())
            stars[i].restX = stars[i].x
            stars[i].restY = stars[i].y
        }
        still = far < 0.5 + max(0, age - 2.4) * 1.1 ? still + span : 0
        span = 0
        if still > 0.5 { asleep = true }
    }
}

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

// MARK: - The drawing

private enum JarDrawing {
    /// Three golds, so that stars lying on each other keep apart.
    private static let golds: [Gradient] = [
        gold((255, 246, 180), (255, 228, 104), (255, 194, 58)),
        gold((255, 241, 160), (255, 219, 85), (255, 183, 46)),
        gold((255, 250, 201), (255, 234, 130), (255, 203, 76)),
    ]
    private static let edges: [Color] = [rgb(239, 170, 36), rgb(231, 158, 28), rgb(240, 174, 44)]
    private static func rgb(_ red: Double, _ green: Double, _ blue: Double, _ opacity: Double = 1) -> Color {
        Color(red: red / 255, green: green / 255, blue: blue / 255, opacity: opacity)
    }
    private static func gold(_ a: (Double, Double, Double), _ b: (Double, Double, Double), _ c: (Double, Double, Double)) -> Gradient {
        Gradient(stops: [Gradient.Stop(color: rgb(a.0, a.1, a.2), location: 0), Gradient.Stop(color: rgb(b.0, b.1, b.2), location: 0.45), Gradient.Stop(color: rgb(c.0, c.1, c.2), location: 1)])
    }
    static func line(_ opacity: Double, dark: Bool) -> Color { dark ? rgb(196, 212, 255, opacity) : rgb(104, 132, 214, opacity) }
    static func haze(_ opacity: Double, dark: Bool) -> Color { dark ? rgb(150, 176, 255, opacity) : rgb(128, 160, 246, opacity) }

    /// The glass, a little outside of what the stars touch.
    static let glass: Path = {
        let out: Double = 3.5
        let left: Double = JarPhysics.middle - JarPhysics.half - out, right: Double = JarPhysics.middle + JarPhysics.half + out
        let top: Double = JarPhysics.top - out, bottom: Double = JarPhysics.bottom + out, round: Double = JarPhysics.corner + out
        let near: Double = JarPhysics.middle - JarPhysics.neck - out, far: Double = JarPhysics.middle + JarPhysics.neck + out
        func p(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x, y: y) }
        var path = Path()
        path.move(to: p(near, JarPhysics.rim))
        path.addLine(to: p(near, top - 2))
        path.addCurve(to: p(left, top + round), control1: p(near, top + 7), control2: p(left, top + 4))
        path.addLine(to: p(left, bottom - round))
        path.addQuadCurve(to: p(left + round, bottom), control: p(left, bottom))
        path.addLine(to: p(right - round, bottom))
        path.addQuadCurve(to: p(right, bottom - round), control: p(right, bottom))
        path.addLine(to: p(right, top + round))
        path.addCurve(to: p(far, top - 2), control1: p(right, top + 4), control2: p(far, top + 7))
        path.addLine(to: p(far, JarPhysics.rim))
        return path
    }()

    /// A star of a pile: `radius` is as close as others come, its points reach further.
    static func star(_ x: Double, _ y: Double, radius: Double, turn: Double, tint: Int, opacity: Double = 1, in context: GraphicsContext) {
        var star = context
        star.opacity = opacity
        star.translateBy(x: x, y: y)
        star.rotate(by: .radians(turn))
        let k: Double = radius * 2.86 / 113
        star.scaleBy(x: k, y: k)
        star.translateBy(x: -50, y: -56.5)
        let place: Int = abs(tint) % golds.count
        star.fill(StarShape.drawing, with: .linearGradient(golds[place], startPoint: CGPoint(x: 45, y: 0), endPoint: CGPoint(x: 55, y: 113)))
        star.stroke(StarShape.drawing, with: .color(edges[place]), lineWidth: 2.2)
    }

    static func draw(_ stars: [JarPhysics.Star], dark: Bool, in context: GraphicsContext) {
        let middle: Double = JarPhysics.middle, half: Double = JarPhysics.half
        // Its foot on the page.
        var foot = context
        foot.translateBy(x: middle, y: JarPhysics.bottom + 8)
        foot.scaleBy(x: 1, y: 0.09)
        let shade: Color = dark ? Color.black.opacity(0.55) : rgb(70, 90, 160, 0.26)
        foot.fill(Path(ellipseIn: CGRect(x: -104, y: -104, width: 208, height: 208)),
                  with: .radialGradient(Gradient(colors: [shade, shade.opacity(0)]), center: .zero, startRadius: 0, endRadius: 104))
        // The back of the glass, thicker towards its sides.
        let back = Gradient(stops: [Gradient.Stop(color: haze(0.26, dark: dark), location: 0), Gradient.Stop(color: haze(0.09, dark: dark), location: 0.16),
                                    Gradient.Stop(color: haze(0.06, dark: dark), location: 0.7), Gradient.Stop(color: haze(0.24, dark: dark), location: 1)])
        context.fill(glass, with: .linearGradient(back, startPoint: CGPoint(x: middle - half, y: 0), endPoint: CGPoint(x: middle + half, y: 0)))
        light(of: stars, dark: dark, in: context)
        for (place, y) in JarPhysics.marks.enumerated() {
            var mark = Path()
            mark.move(to: CGPoint(x: middle + half - 1 - (place == 1 ? 13 : 8), y: y))
            mark.addLine(to: CGPoint(x: middle + half - 1, y: y))
            context.stroke(mark, with: .color(line(0.4, dark: dark)), style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
        }
        for one in stars where one.wait <= 0 {
            // One that has just been let go is still growing.
            let grown: Double = one.coming ? min(1, 0.35 + max(0, one.y - 30) / 26) : 1
            star(one.x, one.y, radius: one.radius * grown, turn: one.turn, tint: one.id, opacity: one.gone > 0 ? max(0, 1 - one.gone / 0.5) : 1, in: context)
        }
        front(dark: dark, in: context)
    }
    /// The light of what is in it.
    private static func light(of stars: [JarPhysics.Star], dark: Bool, in context: GraphicsContext) {
        var total: Double = 0, height: Double = 0
        for one in stars where one.wait <= 0 && !one.coming && one.gone == 0 {
            total += one.radius * one.radius
            height += one.y * one.radius * one.radius
        }
        guard total > 0 else { return }
        let share: Double = min(1, total / (Double(JarPhysics.count) * JarPhysics.whole * JarPhysics.whole))
        let center = CGPoint(x: JarPhysics.middle, y: height / total)
        var inside = context
        inside.clip(to: glass)
        inside.fill(Path(CGRect(x: 40, y: 60, width: 220, height: 226)),
                    with: .radialGradient(Gradient(colors: [rgb(255, 205, 80, dark ? 0.26 : 0.3), rgb(255, 205, 80, 0)]), center: center, startRadius: 0, endRadius: 96 + 90 * share))
    }
    /// Its edge and its rim, and light running down its left side.
    private static func front(dark: Bool, in context: GraphicsContext) {
        let middle: Double = JarPhysics.middle, half: Double = JarPhysics.half, neck: Double = JarPhysics.neck
        context.stroke(glass, with: .color(line(dark ? 0.55 : 0.5, dark: dark)), style: StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round))
        let high: Double = JarPhysics.rim - 9
        let ring = Path(roundedRect: CGRect(x: middle - neck - 10, y: high, width: neck * 2 + 20, height: 13), cornerRadius: 6.5, style: .continuous)
        let tone = Gradient(colors: dark ? [rgb(206, 220, 255, 0.5), rgb(130, 156, 240, 0.42)] : [rgb(178, 198, 255, 0.75), rgb(136, 164, 244, 0.62)])
        context.fill(ring, with: .linearGradient(tone, startPoint: CGPoint(x: 0, y: high), endPoint: CGPoint(x: 0, y: high + 13)))
        context.stroke(ring, with: .color(line(0.5, dark: dark)), lineWidth: 1.4)
        func gleam(_ from: CGPoint, _ to: CGPoint, _ width: Double, _ opacity: Double) {
            var path = Path()
            path.move(to: from)
            path.addLine(to: to)
            context.stroke(path, with: .color(.white.opacity(opacity)), style: StrokeStyle(lineWidth: width, lineCap: .round))
        }
        let left: Double = middle - half + 11
        gleam(CGPoint(x: left, y: JarPhysics.top + 38), CGPoint(x: left, y: JarPhysics.top + 92), 6, dark ? 0.4 : 0.95)
        gleam(CGPoint(x: left, y: JarPhysics.top + 108), CGPoint(x: left, y: JarPhysics.top + 110), 5, dark ? 0.4 : 0.95)
        gleam(CGPoint(x: middle - neck - 3, y: high + 4), CGPoint(x: middle - neck + 26, y: high + 4), 3, dark ? 0.24 : 0.7)
    }
}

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
