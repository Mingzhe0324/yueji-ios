import SwiftUI

/// How the smiling moon looks: its moods, its face and its gold star, drawn from numbers. `MoonFriend` brings it to life
/// in the app; the widget draws it standing still. This file is compiled into both.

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

    /// A face is drawn larger, compared with its moon, the smaller the moon is.
    static func scale(for size: CGFloat) -> Double {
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
    /// Words on the star's own gold, light or dark.
    static let onFill = Color(red: 74 / 255, green: 46 / 255, blue: 0)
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

// MARK: - The sky of its widget

/// The sky behind the moon on the Home Screen. With the phone's dark appearance it is always night.
struct MoonSky: View {
    let hour: Int
    let dark: Bool
    /// Where words stand, in parts of the sky's width and height: a star behind a letter looks like a speck on it.
    var words: [CGRect] = []
    enum Light { case night, dawn, day, dusk }
    static func light(hour: Int, dark: Bool) -> Light {
        if dark || hour >= 20 || hour < 5 { return .night }
        if hour < 8 { return .dawn }
        return hour < 17 ? .day : .dusk
    }
    /// What is written on it.
    static func ink(hour: Int, dark: Bool) -> Color {
        switch light(hour: hour, dark: dark) {
        case .day, .dawn: return Color(red: 13 / 255, green: 22 / 255, blue: 80 / 255)
        case .night, .dusk: return .white
        }
    }
    private var colors: [Color] {
        switch Self.light(hour: hour, dark: dark) {
        case .night: return [Color(red: 34 / 255, green: 62 / 255, blue: 158 / 255), Color(red: 14 / 255, green: 29 / 255, blue: 100 / 255), Color(red: 6 / 255, green: 13 / 255, blue: 54 / 255)]
        case .dawn: return [Color(red: 156 / 255, green: 184 / 255, blue: 238 / 255), Color(red: 236 / 255, green: 203 / 255, blue: 224 / 255), Color(red: 1, green: 227 / 255, blue: 188 / 255)]
        case .day: return [Color(red: 164 / 255, green: 203 / 255, blue: 247 / 255), Color(red: 205 / 255, green: 227 / 255, blue: 251 / 255), Color(red: 238 / 255, green: 245 / 255, blue: 1)]
        case .dusk: return [Color(red: 70 / 255, green: 73 / 255, blue: 158 / 255), Color(red: 150 / 255, green: 98 / 255, blue: 172 / 255), Color(red: 232 / 255, green: 144 / 255, blue: 148 / 255)]
        }
    }
    var body: some View {
        ZStack {
            LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom)
            if Self.light(hour: hour, dark: dark) == .night {
                Canvas { context, size in
                    for index in 0..<34 {
                        let x: Double = (Double(index) * 137.5).truncatingRemainder(dividingBy: Double(max(1, size.width)))
                        let y: Double = (Double(index) * 61.7).truncatingRemainder(dividingBy: Double(max(1, size.height)))
                        let place = CGPoint(x: x / Double(max(1, size.width)), y: y / Double(max(1, size.height)))
                        if words.contains(where: { $0.contains(place) }) { continue }
                        let radius: Double = 0.5 + Double(index % 4) * 0.25
                        context.fill(Path(ellipseIn: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)),
                                     with: .color(Color.white.opacity(0.25 + 0.12 * Double(index % 4))))
                    }
                }
            }
        }
    }
}
