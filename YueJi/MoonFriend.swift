import SwiftUI

/// The app's own smiling moon, alive: it breathes, blinks and looks about, cheers when something was saved, wonders at an
/// empty page and sleeps at night. Its body is a picture and its face is drawn from a few numbers, so one expression
/// grows out of another. It always says something that is true, never moves in the way, and with Reduce Motion or
/// Animations off it stands still with the same face.

// MARK: - How it feels

enum MoonMood: String, CaseIterable, Hashable {
    /// A normal day.
    case happy
    /// Something was saved.
    case cheer
    /// Pleased, with its eyes closed.
    case proud
    /// This page is still empty.
    case curious
    /// Reading a receipt, or working something out.
    case think
    /// The budget is nearly gone.
    case worried
    case sad
    /// Late at night, or while the app opens.
    case sleepy
}

/// Numbers a spring can move together.
struct SpringNumbers: VectorArithmetic {
    var values = SIMD16<Double>(repeating: 0)
    static var zero: SpringNumbers { SpringNumbers() }
    static func + (lhs: SpringNumbers, rhs: SpringNumbers) -> SpringNumbers { SpringNumbers(values: lhs.values + rhs.values) }
    static func - (lhs: SpringNumbers, rhs: SpringNumbers) -> SpringNumbers { SpringNumbers(values: lhs.values - rhs.values) }
    mutating func scale(by rhs: Double) { values = values * rhs }
    var magnitudeSquared: Double { (values * values).sum() }
}

/// A face in numbers.
struct MoonPose: Equatable {
    /// How far the eyes are open: 1 is wide, 0 closed.
    var open: Double = 1
    /// Which way closed eyes bend: 1 smiling, -1 asleep.
    var arc: Double = 1
    /// The mouth from -1, turned down, to 1, a smile; how far it is open; how wide it is.
    var smile: Double = 1
    var mouth: Double = 0
    var wide: Double = 1
    /// Worry above the eyes, 0–1.
    var brow: Double = 0
    /// Colour in its cheeks.
    var cheek: Double = 1
    /// Where it looks, in the drawing's units.
    var lookX: Double = 0
    var lookY: Double = 0
    /// One eye closed, 0–1.
    var wink: Double = 0
    /// The whole moon leaning, in degrees, and how far it hangs its head. Its body does both, not its face.
    var tilt: Double = 0
    var sag: Double = 0

    /// What the face is drawn from.
    var numbers: SpringNumbers {
        get { SpringNumbers(values: SIMD16<Double>(open, arc, smile, mouth, wide, brow, cheek, lookX, lookY, wink, 0, 0, 0, 0, 0, 0)) }
        set {
            let v: SIMD16<Double> = newValue.values
            open = v[0]; arc = v[1]; smile = v[2]; mouth = v[3]; wide = v[4]
            brow = v[5]; cheek = v[6]; lookX = v[7]; lookY = v[8]; wink = v[9]
        }
    }

    static func of(_ mood: MoonMood) -> MoonPose {
        var pose = MoonPose()
        switch mood {
        case .happy: break
        case .cheer: pose.open = 0; pose.mouth = 1; pose.wide = 1.12; pose.cheek = 1.25; pose.tilt = -4
        case .proud: pose.open = 0; pose.wide = 1.1; pose.cheek = 1.2; pose.tilt = -7; pose.lookY = -4
        case .curious:
            pose.open = 1.06; pose.smile = 0.55; pose.mouth = 0.32; pose.wide = 0.42; pose.cheek = 0.9
            pose.tilt = 7; pose.lookX = 7; pose.lookY = -5
        case .think:
            pose.open = 0.9; pose.smile = 0.25; pose.wide = 0.62; pose.cheek = 0.8
            pose.tilt = 5; pose.lookX = 5; pose.lookY = -9
        case .worried:
            pose.smile = -0.75; pose.wide = 0.72; pose.brow = 1; pose.cheek = 0.6
            pose.tilt = 3; pose.lookX = -3; pose.lookY = 3; pose.sag = 0.35
        case .sad:
            pose.open = 0.72; pose.arc = -1; pose.smile = -1; pose.wide = 0.85; pose.brow = 1; pose.cheek = 0.5
            pose.tilt = 6; pose.lookY = 7; pose.sag = 1
        case .sleepy:
            pose.open = 0; pose.arc = -1; pose.smile = 0.35; pose.mouth = 0.18; pose.wide = 0.4; pose.cheek = 0.85
            pose.tilt = 8; pose.lookY = 2; pose.sag = 0.5
        }
        return pose
    }
}

// MARK: - Its face

/// The moon's face, laid over the picture of its body: 732 by 730 units, as large as the picture.
struct MoonFace: View, Animatable {
    var pose: MoonPose
    /// A little larger on a small moon, so that it can be read.
    var scale: Double = 1
    var animatableData: AnimatablePair<SpringNumbers, Double> {
        get { AnimatablePair(pose.numbers, scale) }
        set { pose.numbers = newValue.first; scale = newValue.second }
    }
    private static let ink = Color(red: 13 / 255, green: 22 / 255, blue: 80 / 255)
    private static let brown = Color(red: 201 / 255, green: 138 / 255, blue: 52 / 255)
    private static let tongue = Color(red: 1, green: 127 / 255, blue: 107 / 255)
    private static let blush = Gradient(stops: [
        Gradient.Stop(color: Color(red: 253 / 255, green: 154 / 255, blue: 114 / 255), location: 0),
        Gradient.Stop(color: Color(red: 253 / 255, green: 162 / 255, blue: 120 / 255), location: 0.72),
        Gradient.Stop(color: Color(red: 253 / 255, green: 162 / 255, blue: 120 / 255).opacity(0), location: 1),
    ])

    var body: some View {
        Canvas { context, size in Self.draw(pose, scale: scale, in: context, size: size) }
    }

    static func draw(_ pose: MoonPose, scale: Double, in base: GraphicsContext, size: CGSize) {
        var face = base
        let k: CGFloat = size.width / 732
        face.scaleBy(x: k, y: k)
        face.translateBy(x: 339 + pose.lookX * 0.7, y: 483 + pose.lookY * 0.7)
        face.rotate(by: .degrees(17))
        face.scaleBy(x: scale, y: scale)
        cheeks(pose, in: face)
        eye(pose, side: -1, in: face)
        eye(pose, side: 1, in: face)
        brow(pose, side: -1, in: face)
        brow(pose, side: 1, in: face)
        mouth(pose, in: face)
    }

    private static func cheeks(_ pose: MoonPose, in face: GraphicsContext) {
        let big: Double = 1 + 0.12 * max(0, pose.cheek - 1)
        for side in [-1.0, 1.0] {
            var cheek = face
            cheek.opacity = min(1, max(0, pose.cheek * 0.82))
            cheek.translateBy(x: 135 * side, y: side < 0 ? 28 : 24)
            cheek.scaleBy(x: 37 * big, y: 31)
            cheek.fill(Path(ellipseIn: CGRect(x: -1, y: -1, width: 2, height: 2)),
                       with: .radialGradient(blush, center: .zero, startRadius: 0, endRadius: 1))
        }
    }

    private static func eye(_ pose: MoonPose, side: Double, in face: GraphicsContext) {
        let open: Double = max(0, pose.open * (side > 0 ? 1 - pose.wink : 1))
        var eye = face
        eye.translateBy(x: 81 * side + pose.lookX, y: -16 + pose.lookY)
        let shape: Path = eyePath(open: open, arc: pose.arc)
        eye.fill(shape, with: .color(ink))
        eye.stroke(shape, with: .color(ink), style: StrokeStyle(lineWidth: 8, lineCap: .round, lineJoin: .round))
        // The light in it, gone as it closes.
        let light: Double = min(1, max(0, (open - 0.4) / 0.3))
        guard light > 0 else { return }
        let y: Double = -16 * min(1, open)
        eye.fill(Path(ellipseIn: CGRect(x: 1.5 - 6.6, y: y - 6.6, width: 13.2, height: 13.2)), with: .color(Color.white.opacity(light)))
    }

    /// An eye from closed, a thin bow, to open, an upright oval.
    static func eyePath(open: Double, arc: Double) -> Path {
        let part: Double = min(1, open), more: Double = max(1, open)
        func mix(_ closed: Double, _ opened: Double) -> Double { closed + (opened - closed) * part }
        let rx: Double = 19, h: Double = 0.5523
        let corner: Double = mix(arc * 8, 0)
        let top: Double = mix(-arc * 13 - 1.6, -26.5 * more)
        let low: Double = mix(-arc * 13 + 1.6, 26.5 * more)
        let k: Double = mix(0.3, 0.5523)
        var path = Path()
        path.move(to: CGPoint(x: -rx, y: corner))
        path.addCurve(to: CGPoint(x: 0, y: top), control1: CGPoint(x: -rx, y: corner + (top - corner) * k), control2: CGPoint(x: -rx * h, y: top))
        path.addCurve(to: CGPoint(x: rx, y: corner), control1: CGPoint(x: rx * h, y: top), control2: CGPoint(x: rx, y: corner + (top - corner) * k))
        path.addCurve(to: CGPoint(x: 0, y: low), control1: CGPoint(x: rx, y: corner + (low - corner) * k), control2: CGPoint(x: rx * h, y: low))
        path.addCurve(to: CGPoint(x: -rx, y: corner), control1: CGPoint(x: -rx * h, y: low), control2: CGPoint(x: -rx, y: corner + (low - corner) * k))
        path.closeSubpath()
        return path
    }

    private static func brow(_ pose: MoonPose, side: Double, in face: GraphicsContext) {
        guard pose.brow > 0.01 else { return }
        var brow = face
        brow.opacity = min(1, pose.brow)
        brow.translateBy(x: 83 * side + pose.lookX, y: -55 + pose.lookY + 8 * (1 - pose.brow))
        brow.rotate(by: .degrees(6 * side))
        brow.scaleBy(x: -side, y: 1)
        var path = Path()
        path.move(to: CGPoint(x: -19, y: 6))
        path.addQuadCurve(to: CGPoint(x: 17, y: -7), control: CGPoint(x: -6, y: -7))
        brow.stroke(path, with: .color(brown), style: StrokeStyle(lineWidth: 10, lineCap: .round))
    }

    private static func mouth(_ pose: MoonPose, in face: GraphicsContext) {
        var mouth = face
        mouth.translateBy(x: pose.lookX * 0.8, y: 27 + pose.lookY * 0.6)
        let shape: Path = mouthPath(smile: pose.smile, open: pose.mouth, wide: pose.wide)
        mouth.fill(shape, with: .color(ink))
        let edge: Double = 14 - 3 * min(1, max(0, pose.mouth))
        mouth.stroke(shape, with: .color(ink), style: StrokeStyle(lineWidth: edge, lineCap: .round, lineJoin: .round))
        let seen: Double = min(1, max(0, (pose.mouth - 0.3) / 0.12))
        guard seen > 0 else { return }
        var inside = mouth
        inside.clip(to: shape)
        inside.opacity = seen
        inside.fill(Path(ellipseIn: CGRect(x: -19, y: 14 * pose.mouth, width: 38, height: 26)), with: .color(tongue))
    }

    /// A mouth from a line that smiles or turns down to an open laugh.
    static func mouthPath(smile: Double, open: Double, wide: Double) -> Path {
        let o: Double = max(0, open), w: Double = 28 * wide
        let ends: Double = -9.5 * smile * (1 - 0.15 * open)
        let low: Double = 9.5 * smile * (1 - o) + (smile > 0 ? 26 : 12) * o
        let up: Double = 9.5 * smile * (1 - o) - 5 * o
        var path = Path()
        path.move(to: CGPoint(x: -w, y: ends))
        path.addCurve(to: CGPoint(x: 0, y: up), control1: CGPoint(x: -w * 0.86, y: ends + (up - ends) * 0.9), control2: CGPoint(x: -w * 0.42, y: up))
        path.addCurve(to: CGPoint(x: w, y: ends), control1: CGPoint(x: w * 0.42, y: up), control2: CGPoint(x: w * 0.86, y: ends + (up - ends) * 0.9))
        path.addCurve(to: CGPoint(x: 0, y: low), control1: CGPoint(x: w * 0.92, y: ends + (low - ends) * 0.8), control2: CGPoint(x: w * 0.5, y: low))
        path.addCurve(to: CGPoint(x: -w, y: ends), control1: CGPoint(x: -w * 0.5, y: low), control2: CGPoint(x: -w * 0.92, y: ends + (low - ends) * 0.8))
        path.closeSubpath()
        return path
    }
}

// MARK: - The gold star

/// The star that stands for a day: four soft points, the lower one a little longer.
struct StarShape: Shape {
    /// Its box in the drawing.
    static let box = CGSize(width: 100, height: 113)
    func path(in rect: CGRect) -> Path {
        let k: CGFloat = min(rect.width / Self.box.width, rect.height / Self.box.height)
        let x: CGFloat = rect.midX - 50 * k, y: CGFloat = rect.midY - 56.5 * k
        return Self.drawing.applying(CGAffineTransform(a: k, b: 0, c: 0, d: k, tx: x, ty: y))
    }
    static let drawing: Path = {
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
        var path = Path()
        path.move(to: p(50, 3))
        path.addCurve(to: p(55.6, 9), control1: p(53, 3), control2: p(54.6, 5.4))
        path.addCurve(to: p(94, 51.6), control1: p(60, 30), control2: p(66, 42.5))
        path.addCurve(to: p(100, 56.4), control1: p(98, 53), control2: p(100, 54.4))
        path.addCurve(to: p(94, 61.2), control1: p(100, 58.6), control2: p(98, 60))
        path.addCurve(to: p(55.4, 103), control1: p(68, 68.6), control2: p(60, 82))
        path.addCurve(to: p(50, 110), control1: p(54.4, 107.4), control2: p(53, 110))
        path.addCurve(to: p(44.6, 103), control1: p(47, 110), control2: p(45.6, 107.4))
        path.addCurve(to: p(6, 61.2), control1: p(40, 82), control2: p(32, 68.6))
        path.addCurve(to: p(0, 56.4), control1: p(2, 60), control2: p(0, 58.6))
        path.addCurve(to: p(6, 51.6), control1: p(0, 54.4), control2: p(2, 53))
        path.addCurve(to: p(44.4, 9), control1: p(34, 42.5), control2: p(40, 30))
        path.addCurve(to: p(50, 3), control1: p(45.4, 5.4), control2: p(47, 3))
        path.closeSubpath()
        return path
    }()
}

enum StarGold {
    static let pale = Color(red: 1, green: 243 / 255, blue: 166 / 255)
    static let middle = Color(red: 1, green: 224 / 255, blue: 97 / 255)
    static let deep = Color(red: 1, green: 190 / 255, blue: 51 / 255)
    static let edge = Color(red: 240 / 255, green: 172 / 255, blue: 37 / 255)
    /// The thread that ties days together.
    static let thread = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(red: 192 / 255, green: 143 / 255, blue: 37 / 255, alpha: 1) : UIColor(red: 1, green: 215 / 255, blue: 102 / 255, alpha: 1) })
    /// Words on a gold wash, and the wash.
    static let ink = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(red: 1, green: 216 / 255, blue: 115 / 255, alpha: 1) : UIColor(red: 143 / 255, green: 90 / 255, blue: 0, alpha: 1) })
    static let wash = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(red: 74 / 255, green: 58 / 255, blue: 16 / 255, alpha: 1) : UIColor(red: 1, green: 233 / 255, blue: 168 / 255, alpha: 1) })
    static let stops = Gradient(stops: [
        Gradient.Stop(color: pale, location: 0), Gradient.Stop(color: middle, location: 0.45), Gradient.Stop(color: deep, location: 1),
    ])
    static let fill = LinearGradient(gradient: stops, startPoint: UnitPoint(x: 0.45, y: 0), endPoint: UnitPoint(x: 0.55, y: 1))

    /// The star in a drawing of many: where, how large, how far turned.
    static func draw(in context: GraphicsContext, at place: CGPoint, size: CGFloat, turn: Double = 0, opacity: Double = 1) {
        guard size > 0.2, opacity > 0.005 else { return }
        var star = context
        star.opacity = min(1, opacity)
        star.translateBy(x: place.x, y: place.y)
        star.rotate(by: .degrees(turn))
        star.scaleBy(x: size / 113, y: size / 113)
        star.translateBy(x: -50, y: -56.5)
        star.fill(StarShape.drawing, with: .linearGradient(stops, startPoint: CGPoint(x: 45, y: 0), endPoint: CGPoint(x: 55, y: 113)))
        star.stroke(StarShape.drawing, with: .color(edge), lineWidth: 2.4)
    }
}

/// The gold star as a view of its own.
struct GoldStar: View {
    var body: some View {
        StarShape().fill(StarGold.fill)
            .overlay { StarShape().stroke(StarGold.edge.opacity(0.85), lineWidth: 0.6) }
            .accessibilityHidden(true)
    }
}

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

    private static let middle = UnitPoint(x: 366 / 732, y: 420 / 730)
    nonisolated private static let feet = UnitPoint(x: 366 / 732, y: 712 / 730)
    /// Height for a width: the drawing's box is 832 by 830 units, with the body 50 from its left and 70 from its top.
    static func height(_ width: CGFloat) -> CGFloat { width * 830 / 832 }
    /// A face is drawn larger, compared with its moon, the smaller the moon is.
    static func faceScale(_ size: CGFloat) -> Double {
        let points: [(size: Double, scale: Double)] = [(36, 1.42), (74, 1.26), (116, 1.16), (180, 1)]
        let width = Double(size)
        guard let first = points.first, let last = points.last else { return 1 }
        if width <= first.size { return first.scale }
        for index in 1..<points.count where width <= points[index].size {
            let low = points[index - 1], high = points[index]
            return low.scale + (high.scale - low.scale) * (width - low.size) / (high.size - low.size)
        }
        return last.scale
    }
    private var picture: String { size <= 44 ? "MoonFriend/small" : (size <= 136 ? "MoonFriend/medium" : "MoonFriend/large") }

    private struct Life: Equatable { let moving: Bool; let mood: MoonMood }
    private var moving: Bool {
        lively && visible && active && phase == .active && !reduceMotion && !ProcessInfo.processInfo.isLowPowerModeEnabled && !UserDefaults.standard.bool(forKey: "previewStill")
    }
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
        moving ? .easeInOut(duration: seconds).repeatForever(autoreverses: true) : .smooth(duration: 0.4)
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
        .task(id: Life(moving: moving, mood: mood)) { await live() }
    }

    /// The body with its face: leaning with its mood, breathing, and swaying a little.
    private var moon: some View {
        let mine: MoonPose = MoonPose.of(mood)
        // Asleep it breathes slower and deeper.
        let deep: Double = mood == .sleepy ? 1.7 : 1
        return ZStack {
            Image(picture).resizable().interpolation(.high)
            MoonFace(pose: pose, scale: face ?? Self.faceScale(size))
                // Its face turns a little further than its body as the phone leans: that makes it round.
                .modifier(TiltDepth(points: lively ? size * 0.022 : 0))
        }
        .animation(reduceMotion ? nil : .spring(duration: 0.42, bounce: 0.2), value: mood)
        .animation(reduceMotion ? nil : .spring(duration: 0.3, bounce: 0.1), value: look)
        .animation(loop(2.6)) { $0.rotationEffect(.degrees(moving ? 1.2 : -1.2), anchor: Self.middle) }
        .rotationEffect(.degrees(mine.tilt), anchor: Self.middle)
        .scaleEffect(x: 1, y: 1 - 0.02 * mine.sag, anchor: Self.feet)
        .animation(reduceMotion ? nil : .spring(duration: 0.6, bounce: 0.46), value: mood)
        .animation(loop(mood == .sleepy ? 2.6 : 1.9)) {
            $0.scaleEffect(x: moving ? 1 - 0.012 * deep : 1, y: moving ? 1 + 0.024 * deep : 1, anchor: Self.feet)
        }
    }

    /// Its star, in the bay of the crescent: it bobs and twinkles, and turns once around when the moon hops.
    private func companion(_ k: CGFloat) -> some View {
        GoldStar()
            .frame(width: 156 * k, height: 176 * k)
            .rotationEffect(.degrees(Double(reduceMotion ? 0 : hops) * 360))
            .animation(.spring(duration: 0.95, bounce: 0.24), value: hops)
            .animation(loop(1.45)) { $0.scaleEffect(moving ? 1.05 : 0.98) }
            .animation(loop(2.2)) { $0.rotationEffect(.degrees(moving ? 6 : -4)).offset(y: (moving ? 10 : -8) * k) }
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
        while !Task.isCancelled {
            do { try await Task.sleep(for: .seconds(Double.random(in: 1.8...4.4))) } catch { rest(); return }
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

/// Small stars and dots leaving a point, once for each beat: where a star lands or is earned.
struct SparkBurst: View {
    /// Goes up each time.
    let beat: Int
    var reach: CGFloat = 34
    var count = 9
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @State private var spread: Double = 1
    var body: some View {
        SparkRing(spread: spread, count: count, reach: reach)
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
                let angle: Double = Double(index) / Double(count) * 2 * Double.pi + 0.3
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
    func say(_ words: String, for seconds: Double = 2.8) {
        hushing?.cancel()
        self.words = words
        hushing = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
            self?.words = nil
        }
    }
    func hush() {
        hushing?.cancel()
        if words != nil { words = nil }
    }
}
