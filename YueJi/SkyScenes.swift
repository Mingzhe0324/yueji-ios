import SwiftUI

/// What is in the sky on an ordinary day. Every day of the week has a scene of its own, so the app is dressed all year and
/// not only for a festival: paper planes on Monday, dandelion seeds on Tuesday, soap bubbles on Wednesday, butterflies on
/// Thursday (fireflies on a dark page), blossoms on Friday, hot-air balloons on Saturday and the moon's own kites on Sunday.
/// On the night of the full moon the lanterns rise. A festival brings its own sky (`Festival`).
enum SkyScene: String, CaseIterable, Identifiable {
    case planes, seeds, bubbles, butterflies, blossoms, balloons, kites, lanterns
    var id: String { rawValue }
    /// Off, the sky shows its light only.
    static let settingKey = "skyScenes"
    /// A sky kept every day; empty follows the week.
    static let choiceKey = "skyScene"

    /// The one that belongs to a date.
    static func of(_ date: Date, calendar: Calendar = .autoupdatingCurrent) -> SkyScene {
        if isFullMoon(date) { return .lanterns }
        // From Sunday, as the calendar counts.
        let week: [SkyScene] = [.kites, .planes, .seeds, .bubbles, .butterflies, .blossoms, .balloons]
        let day: Int = calendar.component(.weekday, from: date) - 1
        return week[min(max(day, 0), 6)]
    }
    /// The one to show: the one kept in Settings, or else the date's.
    static func showing(on date: Date, choice: String) -> SkyScene { SkyScene(rawValue: choice) ?? of(date) }
    /// The day of the week it belongs to, 1 for Sunday; nil for the full moon's.
    var weekday: Int? {
        switch self {
        case .kites: return 1
        case .planes: return 2
        case .seeds: return 3
        case .bubbles: return 4
        case .butterflies: return 5
        case .blossoms: return 6
        case .balloons: return 7
        case .lanterns: return nil
        }
    }
    /// The fifteenth night of the lunar month.
    static func isFullMoon(_ date: Date) -> Bool {
        var calendar = Calendar(identifier: .chinese)
        calendar.timeZone = Festival.zone
        return calendar.component(.day, from: date) == 15
    }

    /// The moment of it that looks well when nothing may move: the planes are apart, and the butterflies' wings are open.
    var still: Double {
        switch self {
        case .planes: return 34.7
        case .butterflies: return 15.1
        default: return 18
        }
    }

    var title: String {
        switch self {
        case .planes: return tr("纸飞机", "Paper planes", "Kapal terbang kertas")
        case .seeds: return tr("蒲公英", "Dandelion seeds", "Biji dandelion")
        case .bubbles: return tr("泡泡", "Soap bubbles", "Buih sabun")
        case .butterflies: return tr("蝴蝶与萤火虫", "Butterflies & fireflies", "Rama-rama & kelip-kelip")
        case .blossoms: return tr("落花", "Falling blossoms", "Bunga gugur")
        case .balloons: return tr("热气球", "Hot-air balloons", "Belon udara panas")
        case .kites: return tr("月亮风筝", "Moon kites", "Wau bulan")
        case .lanterns: return tr("天灯", "Sky lanterns", "Tanglung langit")
        }
    }
    /// What the moon says about it.
    func words(dark: Bool) -> String {
        switch self {
        case .planes: return tr("今天放纸飞机，看它们转圈！", "Paper planes today. Watch them circle!", "Kapal terbang kertas! Lihat ia berpusing.")
        case .seeds: return tr("许个愿，让蒲公英带走。", "Make a wish. The seeds will carry it.", "Buat hajat. Biji dandelion akan membawanya.")
        case .bubbles: return tr("今天是泡泡天，别戳破哦！", "It's a bubble day. Don't pop them!", "Hari ini hari buih. Jangan pecahkan!")
        case .butterflies:
            return dark ? tr("萤火虫来陪我了。", "The fireflies are keeping me company.", "Kelip-kelip menemani saya.")
                : tr("蝴蝶来看我了。", "The butterflies came to see me.", "Rama-rama datang melawat saya.")
        case .blossoms: return tr("花开了，好香！", "The blossoms are out. Smell that!", "Bunga sudah mekar. Harumnya!")
        case .balloons: return tr("想坐热气球上来找我吗？", "Care to come up in a balloon?", "Mahu naik belon ke sini?")
        case .kites: return tr("我在放风筝，线在我手里！", "I'm flying my kites. Hold on tight!", "Saya sedang bermain wau!")
        case .lanterns: return tr("天灯升起来了，许个愿吧。", "The lanterns are rising. Make a wish.", "Tanglung sudah naik. Buatlah hajat.")
        }
    }
}

// MARK: - Ink

/// Small helpers for the sky's drawings.
enum SkyInk {
    static let round: Double = 2 * Double.pi
    static func smooth(_ p: Double) -> Double {
        let q: Double = min(1, max(0, p))
        return q * q * (3 - 2 * q)
    }
    static func part(_ value: Double) -> Double { value - value.rounded(.down) }
    static func mix(_ a: Double, _ b: Double, _ p: Double) -> Double { a + (b - a) * p }
    static func chance(_ index: Int, _ salt: Double) -> Double { StoryEase.chance(index, salt) }
    static func point(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x, y: y) }
    static func circle(_ x: Double, _ y: Double, _ radius: Double) -> Path {
        Path(ellipseIn: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
    }
    /// The page moved, turned and scaled to where one thing is drawn, with the thing's own middle at zero.
    static func place(_ context: GraphicsContext, _ x: Double, _ y: Double, scale: Double = 1, turn: Double = 0, opacity: Double = 1) -> GraphicsContext {
        var c = context
        c.opacity *= min(1, max(0, opacity))
        c.translateBy(x: CGFloat(x), y: CGFloat(y))
        if turn != 0 { c.rotate(by: .radians(turn)) }
        if scale != 1 { c.scaleBy(x: CGFloat(scale), y: CGFloat(scale)) }
        return c
    }
    static func down(_ from: Double, _ to: Double, _ stops: [(Double, Color)]) -> GraphicsContext.Shading {
        .linearGradient(gradient(stops), startPoint: CGPoint(x: 0, y: from), endPoint: CGPoint(x: 0, y: to))
    }
    static func around(_ x: Double, _ y: Double, _ radius: Double, _ stops: [(Double, Color)]) -> GraphicsContext.Shading {
        .radialGradient(gradient(stops), center: CGPoint(x: x, y: y), startRadius: 0, endRadius: CGFloat(radius))
    }
    static func gradient(_ stops: [(Double, Color)]) -> Gradient {
        Gradient(stops: stops.map { Gradient.Stop(color: $0.1, location: CGFloat($0.0)) })
    }
    static func line(_ width: Double) -> StrokeStyle { StoryBrush.round(width) }

    /// A shape written as SVG writes it, with M, L, Q, C and Z, each part and pair of numbers separated by a space.
    static func shape(_ words: String) -> Path {
        var path = Path()
        var command: Character = " "
        var numbers: [Double] = []
        func at(_ index: Int) -> CGPoint { CGPoint(x: numbers[index], y: numbers[index + 1]) }
        func draw() {
            defer { numbers = [] }
            switch command {
            case "M": if numbers.count >= 2 { path.move(to: at(0)) }
            case "L": for i in stride(from: 0, to: numbers.count - 1, by: 2) { path.addLine(to: at(i)) }
            case "Q": for i in stride(from: 0, to: numbers.count - 3, by: 4) { path.addQuadCurve(to: at(i + 2), control: at(i)) }
            case "C": for i in stride(from: 0, to: numbers.count - 5, by: 6) { path.addCurve(to: at(i + 4), control1: at(i), control2: at(i + 2)) }
            default: break
            }
        }
        for word in words.split(separator: " ") {
            var rest: Substring = word
            if let first = word.first, first.isLetter {
                draw()
                command = first
                rest = word.dropFirst()
                if first == "Z" { path.closeSubpath() }
            }
            for number in rest.split(separator: ",") { if let value = Double(number) { numbers.append(value) } }
        }
        draw()
        return path
    }
}

// MARK: - What is drawn

/// The things in the sky, each drawn around its own middle and about 100 points tall or wide.
enum SkyArt {
    // MARK: Hot-air balloons

    private struct Cloth { let first: StoryTone, second: StoryTone, belt: StoryTone }
    private static let cloths: [Cloth] = [
        Cloth(first: StoryTone(255, 122, 108), second: StoryTone(255, 240, 222), belt: StoryTone(255, 200, 87)),
        Cloth(first: StoryTone(72, 178, 196), second: StoryTone(232, 250, 246), belt: StoryTone(255, 200, 87)),
        Cloth(first: StoryTone(140, 124, 246), second: StoryTone(255, 226, 150), belt: StoryTone(255, 255, 255)),
        Cloth(first: StoryTone(255, 176, 84), second: StoryTone(255, 246, 226), belt: StoryTone(255, 122, 108)),
    ]
    private static let girthSteps = 12
    /// How wide it is from its crown (0) to its mouth (1).
    private static func girth(_ v: Double) -> Double {
        if v <= 0.4 {
            let q: Double = (0.4 - v) / 0.4
            return max(0, 1 - q * q).squareRoot()
        }
        let w: Double = (v - 0.4) / 0.6
        let bend: Double = SkyInk.smooth(w) * 0.62 + (1 - cos(w * Double.pi / 2)) * 0.38
        return SkyInk.mix(1, 0.2, bend)
    }
    private static let girths: [Double] = (0...girthSteps).map { girth(Double($0) / Double(girthSteps)) }
    private static let wide: Double = 33
    /// A point on its skin: how far down, and how far round from the middle of what is seen.
    private static func skin(_ v: Double, _ girth: Double, _ angle: Double) -> CGPoint {
        CGPoint(x: wide * girth * sin(angle), y: -50 + 74 * v - cos(angle) * wide * 0.1 * girth)
    }
    private static let outline: Path = {
        var path = Path()
        for step in 0...girthSteps { path.addPoint(skin(Double(step) / Double(girthSteps), girths[step], -Double.pi / 2), first: step == 0) }
        for step in stride(from: girthSteps, through: 0, by: -1) { path.addLine(to: skin(Double(step) / Double(girthSteps), girths[step], Double.pi / 2)) }
        path.closeSubpath()
        return path
    }()
    private static func belt(from upper: Double, to lower: Double) -> Path {
        var path = Path()
        let steps = 14
        for step in 0...steps { path.addPoint(skin(upper, girth(upper), Double.pi * (Double(step) / Double(steps) - 0.5)), first: step == 0) }
        for step in stride(from: steps, through: 0, by: -1) { path.addLine(to: skin(lower, girth(lower), Double.pi * (Double(step) / Double(steps) - 0.5))) }
        path.closeSubpath()
        return path
    }
    private static let belts: (Path, Path) = (belt(from: 0.43, to: 0.475), belt(from: 0.5, to: 0.515))
    private static let ropes: Path = {
        var path = Path()
        for side in [-1, -0.36, 0.36, 1] {
            path.move(to: SkyInk.point(side * 6.2, 23))
            path.addLine(to: SkyInk.point(side * 5, 38))
        }
        return path
    }()

    /// `burn` is the strength of its fire, 0–1, which lights it from inside on a dark page.
    static func balloon(_ c: GraphicsContext, _ look: Int, spin: Double, burn: Double, dark: Bool) {
        let cloth: Cloth = cloths[look % cloths.count]
        if dark { StoryBrush.glow(c, 0, -14, 58, StoryTone(255, 178, 96), 0.17 + 0.14 * burn) }
        c.stroke(ropes, with: .color((dark ? StoryTone(255, 226, 180) : StoryTone(110, 82, 66)).color(0.75)), lineWidth: 0.8)
        let basket: (StoryTone, StoryTone) = dark ? (StoryTone(206, 140, 86), StoryTone(122, 72, 50)) : (StoryTone(196, 134, 88), StoryTone(146, 92, 60))
        c.fill(StoryBrush.box(-6, 37.5, 12, 10, top: 1.6, bottom: 3.6), with: StoryBrush.fade(basket.0, basket.1, from: 37, to: 48))
        c.fill(StoryBrush.box(-6.8, 36.6, 13.6, 2.4, 1.2), with: .color((dark ? StoryTone(255, 206, 150) : StoryTone(226, 172, 124)).color()))
        // Its cloth in strips from crown to mouth, turning slowly.
        let strips = 14
        let shade: StoryTone = dark ? StoryTone(70, 32, 84) : StoryTone(96, 74, 130)
        for strip in 0..<strips {
            let begin: Double = SkyInk.part(spin + Double(strip) / Double(strips)) * SkyInk.round - Double.pi
            let end: Double = begin + SkyInk.round / Double(strips)
            guard end > -Double.pi / 2, begin < Double.pi / 2 else { continue }
            let from: Double = max(begin, -Double.pi / 2), to: Double = min(end, Double.pi / 2)
            var path = Path()
            for step in 0...girthSteps { path.addPoint(skin(Double(step) / Double(girthSteps), girths[step], from), first: step == 0) }
            for step in stride(from: girthSteps, through: 0, by: -1) { path.addLine(to: skin(Double(step) / Double(girthSteps), girths[step], to)) }
            path.closeSubpath()
            let tone: StoryTone = strip % 2 == 0 ? cloth.first : cloth.second
            let facing: Double = min(1, max(0, cos((from + to) / 2 + 0.55) * 1.15))
            let paint: GraphicsContext.Shading = .color(tone.mixed(shade, (dark ? 0.34 : 0.16) * (1 - facing)).color())
            c.fill(path, with: paint)
            c.stroke(path, with: paint, lineWidth: 0.35)
        }
        c.fill(belts.0, with: .color(cloth.belt.color(dark ? 0.85 : 0.95)))
        c.fill(belts.1, with: .color(cloth.belt.color(dark ? 0.7 : 0.8)))
        if dark {
            // The fire lights it from inside.
            var light = c
            light.blendMode = .plusLighter
            light.fill(outline, with: SkyInk.around(0, 16, 62, [(0, StoryTone(255, 196, 96).color(0.42 + 0.4 * burn)), (0.45, StoryTone(255, 140, 70).color(0.16 + 0.24 * burn)),
                                                                (1, StoryTone(255, 120, 70).color(0))]))
        } else {
            // Light from the upper left, shade at the right.
            c.fill(outline, with: SkyInk.around(-13, -32, 34, [(0, Color.white.opacity(0.62)), (0.5, Color.white.opacity(0.2)), (1, Color.white.opacity(0))]))
            let dim = Gradient(colors: [StoryTone(80, 50, 120).color(0), StoryTone(80, 50, 120).color(0.2)])
            c.fill(outline, with: .linearGradient(dim, startPoint: CGPoint(x: 4, y: -20), endPoint: CGPoint(x: 34, y: 6)))
        }
        StoryBrush.oval(c, 0, 23.4, 6.5, 1.7, dark ? StoryTone(255, 214, 140) : StoryTone(120, 80, 90), dark ? 0.95 : 0.55)
        guard dark, burn > 0.1 else { return }
        var fire = c
        fire.blendMode = .plusLighter
        StoryBrush.glow(fire, 0, 28, 13, StoryTone(255, 200, 110), 0.9 * burn)
        let tip: Double = 33 - 14 * burn
        var flame = Path()
        flame.move(to: SkyInk.point(0, tip))
        flame.addQuadCurve(to: SkyInk.point(0, 33.4), control: SkyInk.point(3.4, 28))
        flame.addQuadCurve(to: SkyInk.point(0, tip), control: SkyInk.point(-3.4, 28))
        fire.fill(flame, with: SkyInk.down(20, 33, [(0, StoryTone(255, 250, 214).color(0)), (0.5, StoryTone(255, 236, 160).color(burn)), (1, StoryTone(255, 160, 70).color(burn))]))
    }

    // MARK: Moon kites

    private struct Paper { let top: StoryTone, middle: StoryTone, bottom: StoryTone, ink: StoryTone, flower: StoryTone, tassel: StoryTone }
    private static let papers: [Paper] = [
        Paper(top: StoryTone(255, 236, 160), middle: StoryTone(255, 200, 70), bottom: StoryTone(246, 156, 48), ink: StoryTone(214, 84, 44), flower: .white, tassel: StoryTone(240, 92, 84)),
        Paper(top: StoryTone(176, 186, 255), middle: StoryTone(110, 118, 240), bottom: StoryTone(78, 80, 206), ink: StoryTone(255, 214, 104), flower: StoryTone(255, 246, 214), tassel: StoryTone(255, 190, 70)),
        Paper(top: StoryTone(150, 232, 224), middle: StoryTone(58, 184, 190), bottom: StoryTone(30, 142, 164), ink: StoryTone(255, 236, 180), flower: .white, tassel: StoryTone(255, 128, 108)),
    ]
    /// A wau bulan: a wing like a leaf, a narrow waist, and a crescent moon whose horns nearly reach the wing.
    private static let wing = SkyInk.shape("M-50,-22 C-37,-37 -19,-46 0,-46 C19,-46 37,-37 50,-22 C39,-10 22,-3 8,-1.5 L0,1 L-8,-1.5 C-22,-3 -39,-10 -50,-22 Z")
    private static let crescent = SkyInk.shape("M-38,1 C-42,32 -22,52 0,52 C22,52 42,32 38,1 C32,20 18,28 0,28 C-18,28 -32,20 -38,1 Z")
    private static let waist = SkyInk.shape("M0,-50 C5,-38 5.6,-14 4,0 C6.6,6 6.6,16 4,24 C5,34 2.6,42 0,48 C-2.6,42 -5,34 -4,24 C-6.6,16 -6.6,6 -4,0 C-5.6,-14 -5,-38 0,-50 Z")
    private static let tuft = SkyInk.shape("M0,1 Q-4.5,-6 -2.4,-12 Q0,-8 2.4,-12 Q4.5,-6 0,1 Z")
    private static let mirrored = CGAffineTransform(scaleX: -1, y: 1)
    private static let vines: Path = {
        let right = SkyInk.shape("M9,-24 C18,-33 30,-31 43,-22 M6,41 C18,41 30,32 35,15")
        var both = right
        both.addPath(right.applying(mirrored))
        return both
    }()
    private static let leaves: Path = {
        let leaf = SkyInk.shape("M0,0 C3,-5 10,-6 15,-1 C10,3 4,4 0,0 Z")
        let places: [(Double, Double, Double, Double)] = [
            (14, -28.5, -0.95, 0.66), (17, -29.5, 0.95, 0.66), (24, -30, -0.75, 0.62), (27, -29.4, 1.15, 0.6), (34, -26.4, -0.3, 0.5),
            (13, 40.2, 0.5, 0.5), (15, 39.6, -1.2, 0.52), (23, 34.6, 0.1, 0.5), (25, 32.6, -1.7, 0.5), (31, 25, -0.5, 0.42),
        ]
        var all = Path()
        for (x, y, turn, size) in places {
            let one: Path = leaf.applying(CGAffineTransform(translationX: x, y: y).rotated(by: turn).scaledBy(x: size, y: size))
            all.addPath(one)
            all.addPath(one.applying(mirrored))
        }
        return all
    }()
    /// A flower's petals around a point, to be filled in one colour.
    static func petals(_ x: Double, _ y: Double, _ radius: Double, _ count: Int) -> Path {
        var all = Path()
        for index in 0..<count {
            let one = Path(ellipseIn: CGRect(x: -radius * 0.34, y: -radius * 1.12, width: radius * 0.68, height: radius))
            all.addPath(one.applying(CGAffineTransform(translationX: x, y: y).rotated(by: Double(index) * SkyInk.round / Double(count))))
        }
        return all
    }
    private static let flowers: Path = {
        var all: Path = petals(0, -25, 10, 8)
        all.addPath(petals(0, 40, 6.6, 6))
        all.addPath(SkyInk.circle(0, 12, 2.6))
        return all
    }()
    private static let hearts: Path = {
        var both: Path = SkyInk.circle(0, -25, 2.6)
        both.addPath(SkyInk.circle(0, 40, 1.7))
        return both
    }()
    /// Where little lamps run along its edges at night.
    private static let lamps: [(Double, Double)] = [
        (-50, -22), (-39, -32.6), (-25, -41), (-9, -45.6), (9, -45.6), (25, -41), (39, -32.6), (50, -22),
        (38, 2), (36.6, 22), (26, 41), (9, 51), (-9, 51), (-26, 41), (-36.6, 22), (-38, 2),
    ]

    /// `small` leaves out what can't be seen at that size.
    static func kite(_ c: GraphicsContext, _ look: Int, time: Double, seed: Double, dark: Bool, small: Bool = false) {
        let paper: Paper = papers[look % papers.count]
        let sway: Double = sin(time * 2.1 + seed) * 0.22 + sin(time * 3.3 + seed * 2) * 0.1
        if dark { StoryBrush.glow(c, 0, 0, 72, paper.middle, 0.2) }
        // The bow over its head, which hums in the wind.
        var bow = Path()
        bow.move(to: SkyInk.point(-27, -47))
        bow.addQuadCurve(to: SkyInk.point(27, -47), control: SkyInk.point(0, -61 - 1.4 * sin(time * 9)))
        c.stroke(bow, with: .color(paper.bottom.color(0.95)), style: SkyInk.line(1.3))
        // Tassels at its tips, a little behind its swaying.
        for side in [-1.0, 1.0] {
            let t: GraphicsContext = SkyInk.place(c, side * 50, -22, turn: sway * 1.3 - side * 0.1)
            var fringe = Path()
            fringe.move(to: SkyInk.point(-0.6, 0))
            fringe.addLine(to: SkyInk.point(0.6, 0))
            fringe.addLine(to: SkyInk.point(1.6, 6))
            fringe.addLine(to: SkyInk.point(3.1 + sway * 3, 19))
            fringe.addLine(to: SkyInk.point(-3.1 + sway * 3, 19))
            fringe.addLine(to: SkyInk.point(-1.6, 6))
            fringe.closeSubpath()
            t.fill(fringe, with: .color(paper.tassel.color()))
            StoryBrush.dot(t, 0, 6, 2.2, paper.ink)
        }
        let tones: [(Double, Color)] = [(0, paper.top.color()), (0.55, paper.middle.color()), (1, paper.bottom.color())]
        c.fill(wing, with: SkyInk.down(-48, -4, tones))
        c.fill(crescent, with: SkyInk.down(4, 52, tones))
        c.fill(waist, with: SkyInk.down(-48, 52, tones))
        c.stroke(wing, with: .color(paper.ink.color(0.75)), lineWidth: 1.1)
        c.stroke(crescent, with: .color(paper.ink.color(0.75)), lineWidth: 1.1)
        c.stroke(waist, with: .color(paper.ink.color(0.6)), lineWidth: 0.9)
        c.stroke(vines, with: .color(paper.ink.color(0.85)), style: SkyInk.line(0.9))
        c.fill(leaves, with: .color(paper.ink.color(0.9)))
        c.fill(flowers, with: .color(paper.flower.color(0.95)))
        c.fill(hearts, with: .color(paper.ink.color()))
        SkyInk.place(c, 0, -50, turn: sway).fill(tuft, with: .color(paper.tassel.color()))
        guard dark else { return }
        for (index, lamp) in lamps.enumerated() {
            let wave: Double = 0.5 + 0.5 * sin(time * 2.4 - Double(index) * 0.78 + seed)
            let light: Double = 0.45 + 0.55 * wave * wave
            if !small { StoryBrush.glow(c, lamp.0, lamp.1, 5.6, StoryTone(255, 240, 190), 0.75 * light) }
            StoryBrush.dot(c, lamp.0, lamp.1, small ? 1.6 : 1.15, StoryTone(255, 252, 236), 0.55 + 0.45 * light)
        }
    }

    // MARK: Blossoms

    private static let petalShape = SkyInk.shape("M0,0 C-7,-4 -9,-14 -4,-20 C-2.6,-21.4 -1.2,-20.6 0,-18.6 C1.2,-20.6 2.6,-21.4 4,-20 C9,-14 7,-4 0,0 Z")
    private static let bloom: Path = {
        var all = Path()
        for index in 0..<5 { all.addPath(petalShape.applying(CGAffineTransform(rotationAngle: Double(index) * SkyInk.round / 5))) }
        return all
    }()
    private static let threads: (Path, Path) = {
        var lines = Path(), ends = Path()
        for index in 0..<7 {
            let angle: Double = Double(index) * SkyInk.round / 7 + 0.3
            let x: Double = sin(angle), y: Double = -cos(angle)
            lines.move(to: SkyInk.point(x * 2, y * 2))
            lines.addLine(to: SkyInk.point(x * 7, y * 7))
            ends.addPath(SkyInk.circle(x * 7.4, y * 7.4, 1.15))
        }
        return (lines, ends)
    }()
    private static let budShape = SkyInk.shape("M0,0 C-5.5,-3 -4,-10 0,-12 C4,-10 5.5,-3 0,0 Z")
    private static func pinks(_ dark: Bool) -> (StoryTone, StoryTone, StoryTone) {
        dark ? (StoryTone(206, 112, 164), StoryTone(246, 176, 208), StoryTone(255, 232, 242)) : (StoryTone(244, 122, 164), StoryTone(255, 178, 204), StoryTone(255, 226, 236))
    }
    static func blossom(_ c: GraphicsContext, dark: Bool) {
        let pink: (StoryTone, StoryTone, StoryTone) = pinks(dark)
        c.fill(bloom, with: SkyInk.around(0, 0, 21, [(0, pink.0.color()), (0.45, pink.1.color()), (1, pink.2.color())]))
        c.stroke(bloom, with: .color((dark ? StoryTone(150, 70, 130) : StoryTone(222, 92, 142)).color(0.35)), lineWidth: 0.5)
        StoryBrush.dot(c, 0, 0, 3, dark ? StoryTone(190, 70, 130) : StoryTone(232, 92, 140))
        c.stroke(threads.0, with: .color(StoryTone(255, 244, 214).color(dark ? 0.8 : 0.95)), style: SkyInk.line(0.6))
        c.fill(threads.1, with: .color(StoryTone(255, 206, 92).color()))
    }
    private static func bud(_ c: GraphicsContext, dark: Bool) {
        let pink: (StoryTone, StoryTone, StoryTone) = pinks(dark)
        c.fill(budShape, with: SkyInk.down(-11, 0, [(0, pink.2.color()), (0.5, pink.1.color()), (1, pink.0.color())]))
        StoryBrush.oval(c, 0, 0.4, 2.3, 1.7, dark ? StoryTone(120, 64, 92) : StoryTone(146, 84, 92))
    }
    /// A petal on the wind; `flip` is how much of its face is seen, -1 to 1.
    static func petal(_ context: GraphicsContext, flip: Double, dark: Bool) {
        var c = context
        c.scaleBy(x: CGFloat(SkyInk.mix(0.18, 1, abs(flip))), y: 1)
        c.translateBy(x: 0, y: 10)
        let pink: (StoryTone, StoryTone, StoryTone) = pinks(dark)
        c.fill(petalShape, with: SkyInk.down(-20, 0, [(0, pink.2.color()), (0.5, pink.1.color()), (1, pink.0.color())]))
        if flip < 0 { c.fill(petalShape, with: .color((dark ? StoryTone(120, 50, 110) : StoryTone(226, 96, 146)).color(0.23))) }
    }

    /// A limb of the bough: four points of a curve, its thickness at both ends, and when it grows.
    private struct Limb {
        let points: [Double]
        let thick: Double, thin: Double, from: Double, to: Double
        func at(_ u: Double) -> CGPoint {
            let q: Double = 1 - u
            let a: Double = q * q * q, b: Double = 3 * q * q * u, c: Double = 3 * q * u * u, d: Double = u * u * u
            let x: Double = a * points[0] + b * points[2] + c * points[4] + d * points[6]
            let y: Double = a * points[1] + b * points[3] + c * points[5] + d * points[7]
            return CGPoint(x: x, y: y)
        }
        /// Its bark and the light along it, as far as it has grown.
        func drawn(_ grown: Double) -> (Path, Path) {
            let part: Double = min(1, max(0, (grown - from) / (to - from)))
            var bark = Path(), light = Path()
            guard part > 0.02 else { return (bark, light) }
            let steps = 12
            var left: [CGPoint] = [], right: [CGPoint] = []
            for step in 0...steps {
                let u: Double = Double(step) / Double(steps) * part
                let here: CGPoint = at(u), next: CGPoint = at(min(1, u + 0.02)), before: CGPoint = at(max(0, u - 0.02))
                let dx: Double = Double(next.x - before.x), dy: Double = Double(next.y - before.y)
                let long: Double = max(0.001, (dx * dx + dy * dy).squareRoot())
                let half: Double = SkyInk.mix(thick, thin, u) / 2
                let nx: Double = -dy / long * half, ny: Double = dx / long * half
                left.append(CGPoint(x: Double(here.x) + nx, y: Double(here.y) + ny))
                right.append(CGPoint(x: Double(here.x) - nx, y: Double(here.y) - ny))
                light.addPoint(CGPoint(x: Double(here.x), y: Double(here.y) - half * 0.5), first: step == 0)
            }
            bark.addLines(left + right.reversed())
            bark.closeSubpath()
            let end: CGPoint = at(part)
            bark.addPath(SkyInk.circle(Double(end.x), Double(end.y), SkyInk.mix(thick, thin, part) / 2))
            return (bark, light)
        }
    }
    private static let limbs: [Limb] = [
        Limb(points: [14, -30, -26, -10, -62, 2, -104, -6], thick: 5, thin: 2, from: 0, to: 0.62),
        Limb(points: [-104, -6, -124, -10, -140, -2, -160, 8], thick: 2, thin: 0.9, from: 0.55, to: 0.9),
        Limb(points: [-46, -3, -62, 14, -80, 22, -98, 38], thick: 2.6, thin: 0.9, from: 0.35, to: 0.8),
        Limb(points: [-84, -5, -98, -22, -112, -28, -126, -30], thick: 2, thin: 0.8, from: 0.45, to: 0.85),
        Limb(points: [-20, -14, -34, -30, -46, -36, -58, -38], thick: 2.4, thin: 0.9, from: 0.2, to: 0.6),
    ]
    private static func wood(_ grown: Double) -> (Path, Path) {
        var bark = Path(), light = Path()
        for limb in limbs {
            let one: (Path, Path) = limb.drawn(grown)
            bark.addPath(one.0)
            light.addPath(one.1)
        }
        return (bark, light)
    }
    private static let grownWood: (Path, Path) = wood(1)
    /// Where its blossoms sit: place, size, turn, and when each opens.
    private static let blooms: [(Double, Double, Double, Double, Double)] = [
        (-36, -7, 0.95, 0.4, 0.32), (-60, -39, 0.82, -0.3, 0.55), (-74, 3, 1.12, 0.9, 0.5), (-100, 38, 0.92, 0.2, 0.72), (-112, -9, 1, -0.6, 0.62),
        (-128, -31, 0.74, 0.5, 0.78), (-146, 2, 0.8, 0.1, 0.8), (-12, -22, 0.9, 1.4, 0.2), (-66, 18, 0.66, 2.1, 0.6),
    ]
    private static let buds: [(Double, Double, Double, Double)] = [
        (-161, 8, -1.2, 0.86), (-88, 30, -2.4, 0.76), (-120, -22, 0.6, 0.76), (-46, -34, 0.3, 0.6), (-134, -4, 0.4, 0.8), (-98, -22, -0.2, 0.7),
    ]
    /// A bough reaching in from the page's right edge, where its foot is. It grows, and its blossoms open one by one.
    static func bough(_ context: GraphicsContext, time: Double, grown: Double, stir: Double, dark: Bool) {
        var c = context
        let breeze: Double = sin(time * 0.8) * 0.018 + sin(time * 0.37 + 1) * 0.014
        c.rotate(by: .radians(breeze + stir * 0.05 * sin(time * 8)))
        let timber: (Path, Path) = grown >= 1 ? grownWood : wood(grown)
        c.fill(timber.0, with: .color((dark ? StoryTone(112, 76, 104) : StoryTone(140, 94, 96)).color()))
        c.stroke(timber.1, with: .color((dark ? StoryTone(214, 170, 200) : StoryTone(222, 180, 168)).color(dark ? 0.45 : 0.8)), style: SkyInk.line(0.7))
        for (index, place) in blooms.enumerated() {
            let open: Double = StoryEase.back((grown - place.4) / 0.22)
            guard open > 0 else { continue }
            let turn: Double = place.3 + sin(time * 1.1 + Double(index) * 1.7) * 0.07 + stir * 0.2 * sin(time * 9 + Double(index))
            blossom(SkyInk.place(c, place.0, place.1, scale: place.2 * open * 0.62, turn: turn), dark: dark)
        }
        for place in buds {
            let open: Double = StoryEase.back((grown - place.3) / 0.2)
            if open > 0 { bud(SkyInk.place(c, place.0, place.1, scale: 0.72 * open, turn: place.2), dark: dark) }
        }
    }

    // MARK: Butterflies

    private static let scales: [(StoryTone, StoryTone, StoryTone)] = [
        (StoryTone(214, 236, 255), StoryTone(118, 178, 255), StoryTone(92, 104, 236)),
        (StoryTone(255, 240, 200), StoryTone(255, 190, 92), StoryTone(246, 128, 84)),
        (StoryTone(255, 226, 240), StoryTone(248, 150, 200), StoryTone(184, 98, 226)),
    ]
    private static let upperWing = SkyInk.shape("M1,-3 C7,-36 36,-54 46,-40 C54,-26 34,-2 3,3 Z")
    private static let lowerWing = SkyInk.shape("M2,2 C22,-2 40,8 36,24 C32,40 12,34 2,9 Z")
    private static let bothWings: Path = {
        var both = upperWing
        both.addPath(lowerWing)
        return both
    }()
    private static let veins = SkyInk.shape("M4,-3 Q18,-27 36,-38 M4,-3 Q20,-17 40,-24 M4,-3 Q13,-11 26,-16")
    private static let feelers = SkyInk.shape("M0,-9 Q-3,-20 -9,-24 M0,-9 Q3,-20 9,-24")
    /// `open` is how far its wings are spread, 0–1.
    static func butterfly(_ c: GraphicsContext, _ look: Int, open: Double) {
        let tone: (StoryTone, StoryTone, StoryTone) = scales[look % scales.count]
        let edge: StoryTone = tone.2.mixed(StoryTone(60, 40, 110), 0.4)
        for side in [-1.0, 1.0] {
            var wing = c
            wing.scaleBy(x: CGFloat(side > 0 ? SkyInk.mix(0.2, 1, open) : -SkyInk.mix(0.14, 0.9, open)), y: 1)
            wing.fill(lowerWing, with: SkyInk.around(2, 4, 42, [(0, tone.0.color()), (0.45, tone.1.color()), (1, tone.2.color())]))
            wing.fill(upperWing, with: SkyInk.around(2, -2, 58, [(0, tone.0.color()), (0.4, tone.1.color()), (1, tone.2.color())]))
            wing.stroke(bothWings, with: .color(edge.color(0.55)), lineWidth: 1.2)
            wing.stroke(veins, with: .color(Color.white.opacity(0.4)), lineWidth: 0.8)
            StoryBrush.dot(wing, 40, -36, 2.4, .white, 0.9)
            StoryBrush.dot(wing, 43, -28, 1.7, .white, 0.8)
            StoryBrush.dot(wing, 29, 22, 2, .white, 0.75)
        }
        let body = StoryTone(74, 58, 110)
        c.stroke(feelers, with: .color(body.color()), style: SkyInk.line(1))
        StoryBrush.oval(c, 0, 2, 2.1, 12, body)
        StoryBrush.oval(c, 0, -9, 2.5, 2.8, body)
    }
    static func firefly(_ c: GraphicsContext, _ x: Double, _ y: Double, _ radius: Double, _ light: Double) {
        guard light > 0.01 else { return }
        StoryBrush.glow(c, x, y, radius, StoryTone(206, 255, 110), 0.62 * light)
        StoryBrush.glow(c, x, y, radius * 0.42, StoryTone(250, 255, 190), 0.9 * light)
        StoryBrush.dot(c, x, y, 0.7 + radius * 0.075, StoryTone(255, 255, 232), light)
    }

    // MARK: Soap bubbles

    private static let film: [StoryTone] = [StoryTone(255, 150, 190), StoryTone(255, 214, 130), StoryTone(150, 236, 196), StoryTone(126, 196, 255), StoryTone(186, 156, 255)]
    private static let filmRing = Gradient(colors: (film + [film[0]]).map { $0.color() })
    /// How wide each band of the film is, and how strong.
    private static let filmBands: [(Double, Double)] = [(0.34, 0.12), (0.2, 0.22), (0.1, 0.4), (0.035, 0.95)]
    private static let window: Path = {
        var path = Path()
        path.addArc(center: .zero, radius: 0.68, startAngle: .radians(Double.pi * 1.1), endAngle: .radians(Double.pi * 1.36), clockwise: false)
        return path
    }()
    private static let echo: Path = {
        var path = Path()
        path.addArc(center: .zero, radius: 0.75, startAngle: .radians(Double.pi * 0.16), endAngle: .radians(Double.pi * 0.36), clockwise: false)
        return path
    }()
    /// Drawn one point in radius, on a page scaled to its size.
    static func bubble(_ c: GraphicsContext, radius: Double, turn: Double, dark: Bool) {
        let inside: [(Double, Color)] = dark
            ? [(0, StoryTone(180, 200, 255).color(0.02)), (0.72, StoryTone(180, 200, 255).color(0.08)), (1, StoryTone(210, 220, 255).color(0.24))]
            : [(0, Color.white.opacity(0.12)), (0.7, Color.white.opacity(0.3)), (1, StoryTone(176, 206, 255).color(0.46))]
        c.fill(SkyInk.circle(0, 0, 1), with: SkyInk.around(0, 0, 1, inside))
        // The film's colours are strongest at its rim.
        let ring: GraphicsContext.Shading = .conicGradient(filmRing, center: .zero, angle: .radians(turn))
        for band in filmBands {
            var rim = c
            rim.opacity *= band.1 * (dark ? 0.9 : 1)
            rim.stroke(SkyInk.circle(0, 0, 1 - band.0 / 2), with: ring, lineWidth: CGFloat(max(0.6 / radius, band.0)))
        }
        // A window's light at the upper left, and its echo below.
        let shine: Double = dark ? 0.85 : 0.98
        c.stroke(window, with: .color(Color.white.opacity(shine)), style: SkyInk.line(0.12))
        StoryBrush.dot(c, 0.0852, -0.6746, 0.06, .white, shine)
        c.stroke(echo, with: .color(Color.white.opacity(dark ? 0.35 : 0.75)), style: SkyInk.line(0.07))
    }
    /// What is left of one: a ring of drops, `gone` from 0 to 1.
    static func burst(_ c: GraphicsContext, _ x: Double, _ y: Double, _ radius: Double, seed: Int, gone: Double) {
        for drop in 0..<10 {
            let angle: Double = Double(drop) * SkyInk.round / 10 + Double(seed)
            let away: Double = radius * (1 + gone * 0.8)
            StoryBrush.dot(c, x + cos(angle) * away, y + sin(angle) * away, 0.7 + radius * 0.03, film[drop % film.count], (1 - gone) * 0.9)
        }
    }

    // MARK: Dandelion seeds

    private static let fluff: (Path, Path) = {
        var threads = Path(), hairs = Path()
        for index in 0..<17 {
            let angle: Double = SkyInk.mix(-1.42, 1.42, Double(index) / 16)
            let long: Double = 34 + 5 * SkyInk.chance(index, 2.3)
            let x: Double = sin(angle) * long, y: Double = -14 - cos(angle) * long * 0.92
            threads.move(to: SkyInk.point(0, -14))
            threads.addQuadCurve(to: SkyInk.point(x, y), control: SkyInk.point(x * 0.36, y * 0.62 - 8))
            for hair in 0..<5 {
                let lean: Double = angle + Double(hair - 2) * 0.5
                hairs.move(to: SkyInk.point(x, y))
                hairs.addLine(to: SkyInk.point(x + sin(lean) * 5.4, y - cos(lean) * 5.4))
            }
        }
        return (threads, hairs)
    }()
    private static let stalk = SkyInk.shape("M0,36 Q2,14 0,-14")
    private static let grain = SkyInk.shape("M0,32 Q4.2,40 0,51 Q-4.2,40 0,32 Z")
    static func seed(_ context: GraphicsContext, time: Double, seed: Double, dark: Bool) {
        let thread: StoryTone = dark ? StoryTone(255, 250, 236) : StoryTone(104, 122, 190)
        StoryBrush.glow(context, 0, -32, 38, dark ? StoryTone(255, 236, 190) : .white, dark ? 0.42 : 0.85)
        context.stroke(stalk, with: .color(thread.color(dark ? 0.85 : 0.8)), style: SkyInk.line(1.2))
        // Its umbrella opens and closes a little as it drifts.
        var c = context
        c.scaleBy(x: CGFloat(1 + 0.05 * sin(time * 1.6 + seed)), y: 1)
        c.stroke(fluff.0, with: .color(thread.color(dark ? 0.72 : 0.6)), style: SkyInk.line(0.75))
        c.stroke(fluff.1, with: .color(thread.color(dark ? 0.55 : 0.5)), style: SkyInk.line(0.55))
        context.fill(grain, with: .color((dark ? StoryTone(236, 190, 120) : StoryTone(172, 120, 84)).color()))
    }

    // MARK: Paper planes

    private typealias Way = SIMD3<Double>
    private static func cross(_ a: Way, _ b: Way) -> Way { Way(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x) }
    private static func unit(_ a: Way) -> Way {
        let long: Double = (a.x * a.x + a.y * a.y + a.z * a.z).squareRoot()
        return long > 0.000_1 ? a / long : Way(1, 0, 0)
    }
    /// How far from above it is seen.
    private static let above: (Double, Double) = (cos(0.68), sin(0.68))
    /// A folded plane flying along a way across, up and towards the eye, leaning into its turn by `bank`.
    static func plane(_ c: GraphicsContext, along way: SIMD3<Double>, bank: Double, gold: Bool, dark: Bool) {
        let forward: Way = unit(way)
        let level: Way = unit(Way(forward.z, 0, -forward.x))
        let up: Way = cross(forward, level)
        let lean: Double = sin(bank), flat: Double = cos(bank)
        var right: Way = level * flat
        right += up * lean
        var roof: Way = up * flat
        roof -= level * lean
        func seen(_ a: Double, _ b: Double, _ h: Double) -> Way {
            var p: Way = forward * a
            p += right * b
            p += roof * h
            return Way(p.x, -p.y * above.0 + p.z * above.1, p.z * above.0 + p.y * above.1)
        }
        let nose: Way = seen(52, 0, 0), keel: Way = seen(-34, 0, -17)
        let faces: [(Way, Way)] = [(seen(-40, -34, 6), seen(-38, -5, 1)), (seen(-40, 34, 6), seen(-38, 5, 1)), (seen(-38, -5, 1), keel), (seen(-38, 5, 1), keel)]
        let tones: (StoryTone, StoryTone, StoryTone) = gold ? (StoryTone(255, 240, 176), StoryTone(255, 206, 92), StoryTone(240, 164, 50))
            : dark ? (StoryTone(250, 250, 255), StoryTone(196, 206, 246), StoryTone(132, 142, 214)) : (.white, StoryTone(214, 228, 255), StoryTone(142, 172, 238))
        let edge: Color = dark ? Color.white.opacity(0.5) : (gold ? StoryTone(214, 136, 36).color(0.45) : StoryTone(96, 130, 214).color(0.55))
        // What is farther away first.
        for face in faces.sorted(by: { (a: (Way, Way), b: (Way, Way)) -> Bool in a.0.z + a.1.z < b.0.z + b.1.z }) {
            let one: Way = face.0 - nose, two: Way = face.1 - nose
            var normal: Way = unit(cross(one, two))
            if normal.z < 0 { normal *= -1 }
            let slope: Double = -0.45 * normal.x - 0.75 * normal.y + 0.35 * normal.z
            let light: Double = min(1, max(0, 0.5 + slope * 0.62))
            let tone: StoryTone = light > 0.5 ? tones.1.mixed(tones.0, (light - 0.5) * 2) : tones.2.mixed(tones.1, light * 2)
            var path = Path()
            path.move(to: SkyInk.point(nose.x, nose.y))
            path.addLine(to: SkyInk.point(face.0.x, face.0.y))
            path.addLine(to: SkyInk.point(face.1.x, face.1.y))
            path.closeSubpath()
            c.fill(path, with: .color(tone.color()))
            c.stroke(path, with: .color(edge), style: SkyInk.line(1))
        }
    }

    // MARK: Lanterns and clouds

    private static let paperLantern = SkyInk.shape("M-8,-13 Q0,-17 8,-13 C12,-6 11,6 8.5,13 L-8.5,13 C-11,6 -12,-6 -8,-13 Z")
    private static let ribs = SkyInk.shape("M-3.6,-14.6 Q-6.8,0 -4.4,13 M0,-15 Q0,0 0,13 M3.6,-14.6 Q6.8,0 4.4,13")
    /// 34 points tall.
    static func lantern(_ c: GraphicsContext, flame: Double, dark: Bool) {
        StoryBrush.glow(c, 0, 2, 34, StoryTone(255, 170, 80), (dark ? 0.4 : 0.26) * flame)
        c.fill(paperLantern, with: SkyInk.down(-15, 14, [(0, StoryTone(255, 146, 78).color()), (0.5, StoryTone(255, 190, 102).color()), (1, StoryTone(255, 242, 178).color())]))
        c.stroke(ribs, with: .color(StoryTone(214, 104, 44).color(0.35)), lineWidth: 0.6)
        StoryBrush.glow(c, 0, 9, 13, StoryTone(255, 255, 226), 0.95 * flame)
        StoryBrush.oval(c, 0, 13, 8.5, 1.7, StoryTone(214, 122, 56), 0.9)
        StoryBrush.oval(c, 0, 12.7, 5.4, 0.9, StoryTone(255, 250, 214), 0.95)
    }
    private static let puffs: Path = {
        var path = Path()
        let rounds: [(Double, Double, Double)] = [(-0.3, 0, 0.17), (-0.12, -0.09, 0.2), (0.1, -0.05, 0.18), (0.29, 0.02, 0.14), (0, 0.03, 0.18), (-0.42, 0.06, 0.09), (0.41, 0.07, 0.08)]
        for one in rounds { path.addPath(SkyInk.circle(one.0, one.1, one.2)) }
        return path
    }()
    /// One point wide, on a page scaled to its size.
    static func cloud(_ c: GraphicsContext, strength: Double, dark: Bool) {
        let tones: [(Double, Color)] = dark
            ? [(0, StoryTone(196, 190, 255).color(0.2 * strength)), (1, StoryTone(150, 150, 230).color(0))]
            : [(0, Color.white.opacity(0.95 * strength)), (0.55, Color.white.opacity(0.6 * strength)), (1, Color.white.opacity(0))]
        c.fill(puffs, with: SkyInk.down(-0.3, 0.16, tones))
    }
}

private extension Path {
    /// The first point starts it; the others follow in a line.
    mutating func addPoint(_ point: CGPoint, first: Bool) {
        if first { move(to: point) } else { addLine(to: point) }
    }
}

// MARK: - The scenes

/// Puts a day's things in their places. Everything follows from the clock, so every tab shows the same sky at the same
/// moment, nothing is stored, and a scene that is held stands still. All of it stays in the room the page leaves
/// (`SkyRoom`): two or three large things beside the title, and small ones that are gone before they reach a word.
enum SkyPainter {
    static func paint(_ scene: SkyScene, _ m: SkyMoment, in c: GraphicsContext) {
        guard m.room.dressed, m.come > 0 else { return }
        clouds(m, in: c)
        switch scene {
        case .planes: planes(m, in: c)
        case .seeds: seeds(m, in: c)
        case .bubbles: bubbles(m, in: c)
        case .butterflies: if m.dark { fireflies(m, in: c) } else { butterflies(m, in: c) }
        case .blossoms: blossoms(m, in: c)
        case .balloons: balloons(m, in: c)
        case .kites: kites(m, in: c)
        case .lanterns: lanterns(m, in: c)
        }
    }
    /// How far one of a scene's things has come in; each sets out a little after the one before.
    static func arrived(_ m: SkyMoment, _ index: Int, _ wait: Double, _ long: Double) -> Double {
        StoryEase.out(min(1, max(0, (m.come - Double(index) * wait) / long)))
    }
    static func clouds(_ m: SkyMoment, in c: GraphicsContext) {
        let row: [(Double, Double, Double, Double, Double)] = [(0.2, 84, 110, 5.2, 0.7), (0.75, 124, 150, 3.4, 0.9), (0.45, 74, 84, 2.6, 0.55)]
        for (index, one) in row.enumerated() {
            let wide: Double = one.2 * m.k
            let x: Double = SkyInk.mix(0.4, 1.25, SkyInk.part(one.0 + m.time * one.3 / 1000)) * m.width
            let y: Double = m.under(one.1) + 3 * m.k * sin(m.time * 0.2 + Double(index))
            // They form where the free sky begins.
            let light: Double = one.4 * SkyInk.smooth(m.come * 2) * m.room.beside(x, y, wide: wide * 0.52, high: wide * 0.32, soft: 44)
            guard light > 0.01 else { continue }
            SkyArt.cloud(SkyInk.place(c, x, y, scale: wide), strength: light, dark: m.dark)
        }
    }
    /// By night: stars between the buttons, beside the title and around the moon, and now and then one that falls.
    static func stars(_ m: SkyMoment, in c: GraphicsContext) {
        let light = Color(red: 1, green: 0.95, blue: 0.84)
        for index in 0..<30 {
            let i = Double(index)
            let x: Double = SkyInk.mix(0.17, 0.99, SkyInk.chance(index, 1.7)) * m.width
            let y: Double = SkyInk.mix(m.room.ceiling - 44, m.room.floor, pow(SkyInk.chance(index, 4.1), 1.3))
            let pulse: Double = 0.5 + 0.5 * sin(m.time * (0.35 + 0.7 * SkyInk.chance(index, 3.1)) + i * 2.4)
            let alpha: Double = (0.22 + 0.6 * pulse) * m.room.starlit(x, y)
            guard alpha > 0.02 else { continue }
            let bright: Bool = index % 6 == 0
            let side: Double = bright ? 6.5 : 1.2 + 1.5 * SkyInk.chance(index, 5.3)
            let box = CGRect(x: x - side / 2, y: y - side / 2, width: side, height: side)
            c.fill(bright ? OpeningSparkle().path(in: box) : Path(ellipseIn: box), with: .color(light.opacity(alpha)))
        }
        falling(m, light, in: c)
    }
    /// A thin streak from the upper right towards the lower left, gone within a second.
    private static func falling(_ m: SkyMoment, _ light: Color, in c: GraphicsContext) {
        guard m.room.moon != nil else { return }
        let every: Double = 13
        let turn: Double = (m.time / every).rounded(.down)
        let id = Int(turn.truncatingRemainder(dividingBy: 1000))
        let along: Double = (m.time - turn * every - 6 * SkyInk.chance(id, 2.3)) / 0.95
        guard along > 0, along < 1 else { return }
        let shine: Double = sin(along * Double.pi), way: Double = 150 * StoryEase.out(along), tail: Double = 74 * shine
        let x: Double = m.width * SkyInk.mix(0.86, 1.02, SkyInk.chance(id, 4.7)) - way * 0.92
        let y: Double = m.room.ceiling + 8 + 26 * SkyInk.chance(id, 5.9) + way * 0.39
        let head = CGPoint(x: x, y: y), end = CGPoint(x: x + tail * 0.92, y: y - tail * 0.39)
        let seen: Double = shine * (Double(end.y) > m.room.ceiling ? m.room.clear(x, y, 3) : 0)
        guard seen > 0.01 else { return }
        var line = Path()
        line.move(to: head)
        line.addLine(to: end)
        c.stroke(line, with: .linearGradient(Gradient(colors: [light.opacity(0.95 * seen), light.opacity(0)]), startPoint: head, endPoint: end), style: SkyInk.line(1.7))
        c.fill(SkyInk.circle(x, y, 1.6), with: .color(light.opacity(seen)))
    }

    // MARK: Monday

    private struct Flight { let x: Double, y: Double, wide: Double, deep: Double, rise: Double, speed: Double, from: Double, size: Double, gold: Bool }
    private static let flights: [Flight] = [
        Flight(x: 0.765, y: 95, wide: 62, deep: 44, rise: 8, speed: 0.42, from: 0.4, size: 0.66, gold: false),
        Flight(x: 0.8, y: 78, wide: 86, deep: 30, rise: 9, speed: -0.27, from: 2.6, size: 0.42, gold: true),
    ]
    private static func planes(_ m: SkyMoment, in c: GraphicsContext) {
        for (index, f) in flights.enumerated() {
            let way: Double = f.speed < 0 ? -1 : 1
            let come: Double = arrived(m, index, 0.12, 0.7)
            guard come > 0 else { continue }
            // A wide ring, seen a little from above: across, down, and towards the eye. It is as wide as the room allows.
            let cy: Double = m.under(f.y), high: Double = (f.deep * 0.5 + f.rise + 18 * f.size) * m.k
            let side: Double = m.room.side(from: cy - high, to: cy + high)
            let reach: Double = min((f.wide + 34 * f.size) * m.k, (m.width - side) / 1.86)
            let cx: Double = min(max(m.across(f.x), side + reach), m.width - reach * 0.86)
            let wide: Double = max(6, reach - 34 * f.size * m.k)
            func ring(_ u: Double) -> SIMD3<Double> {
                let x: Double = cx + wide * cos(u)
                let down: Double = f.deep * 0.5 * sin(u) - f.rise * sin(u * 2 + 0.6)
                return SIMD3<Double>(x, cy + down * m.k, sin(u))
            }
            let u: Double = m.time * f.speed + f.from
            let here: SIMD3<Double> = ring(u), next: SIMD3<Double> = ring(u + way * 0.01)
            for step in 1..<26 {
                let old: SIMD3<Double> = ring(u - way * Double(step) * 0.052)
                let light: Double = (1 - Double(step) / 26) * come
                trail(c, old.x, old.y, step, size: f.size * m.small, light: light, gold: f.gold, time: m.time, dark: m.dark)
            }
            let ahead = SIMD3<Double>(next.x - here.x, -(next.y - here.y) * 0.6, (next.z - here.z) * f.deep * 0.9)
            let comes: SkyMoment.Arrival = m.enter(SkyInk.point(here.x, here.y), come, wide: 34 * f.size * m.k, high: 18 * f.size * m.k)
            let scale: Double = f.size * (1 + here.z * 0.22) * m.k * comes.size
            SkyArt.plane(SkyInk.place(c, comes.x, comes.y, scale: scale, opacity: comes.light), along: ahead, bank: -0.28 * way * (1 + 2 * m.stir), gold: f.gold, dark: m.dark)
        }
    }
    /// What a plane leaves behind it: a dotted line by day, small gold stars at night.
    static func trail(_ c: GraphicsContext, _ x: Double, _ y: Double, _ step: Int, size: Double, light: Double, gold: Bool, time: Double, dark: Bool) {
        guard light > 0.02 else { return }
        if dark {
            if step % 3 == 1 { StoryBrush.star(c, x, y, (5.6 + 3 * sin(time * 5 + Double(step))) * size * 2, opacity: 0.95 * light) }
            else { StoryBrush.dot(c, x, y, 0.8, .pale, 0.55 * light) }
        } else {
            StoryBrush.dot(c, x, y, 2.5 * size, gold ? StoryTone(240, 170, 60) : StoryTone(104, 140, 226), 0.6 * light)
        }
    }

    // MARK: Tuesday

    private static func seeds(_ m: SkyMoment, in c: GraphicsContext) {
        for index in 0..<6 {
            let i = Double(index)
            let life: Double = SkyInk.part(m.time * 0.05 * (0.8 + 0.4 * SkyInk.chance(index, 3.1)) + SkyInk.chance(index, 1))
            let size: Double = SkyInk.mix(0.18, 0.3, SkyInk.chance(index, 2.3)) * m.k
            let x: Double = SkyInk.mix(0.5, 1.04, SkyInk.part(SkyInk.chance(index, 1.7) + life * 0.3)) * m.width + 10 * sin(m.time * 0.5 + i)
            let y: Double = SkyInk.mix(m.room.floor, m.room.ceiling, life)
            let light: Double = (m.dark ? 0.75 : 0.7) * SkyInk.smooth(m.come * 1.4) * m.room.clear(x, y, 62 * size, soft: 18)
            guard light > 0.01 else { continue }
            SkyArt.seed(SkyInk.place(c, x, y, scale: size, turn: 0.24 + 0.2 * sin(m.time * 0.7 + i * 2), opacity: light), time: m.time, seed: i, dark: m.dark)
        }
        // Three near ones hang about the moon.
        let near: [(Double, Double, Double, Double)] = [(0.7, 98.5, 0.71, 0.36), (0.9, 86.6, 0.52, 0.5), (0.55, 74, 0.32, 0.2)]
        let spots: [CGPoint?] = m.row(near.map { SkyMoment.Spot.sized($0.0, $0.1, $0.2, wide: 44, high: 60, sway: 12, lift: 7) })
        for (index, one) in near.enumerated() {
            let i = Double(index)
            let come: Double = arrived(m, index, 0.13, 0.75)
            guard come > 0, let spot = spots[index] else { continue }
            let place: CGPoint = m.swayed(spot, 12 * sin(m.time * 0.33 + i * 2.1), 7 * sin(m.time * 0.47 + i))
            let comes: SkyMoment.Arrival = m.enter(place, come, wide: 44 * one.2 * m.k, high: 60 * one.2 * m.k)
            let turn: Double = one.3 + 0.16 * sin(m.time * 0.6 + i * 1.4) - (1 - come) * 1.2 + m.stir * 0.3 * sin(m.time * 5 + i)
            SkyArt.seed(SkyInk.place(c, comes.x, comes.y, scale: one.2 * m.k * comes.size, turn: turn, opacity: comes.light), time: m.time, seed: i + 20, dark: m.dark)
        }
    }

    // MARK: Wednesday

    private static func bubbles(_ m: SkyMoment, in c: GraphicsContext) {
        func one(_ x: Double, _ y: Double, _ radius: Double, _ i: Double, _ light: Double) {
            guard radius > 0.5, light > 0.01 else { return }
            let wobble: Double = (0.045 + 0.05 * m.stir) * sin(m.time * (2.1 + 4 * m.stir) + i * 1.3)
            var b: GraphicsContext = SkyInk.place(c, x, y, opacity: light)
            b.scaleBy(x: CGFloat(radius * (1 + wobble)), y: CGFloat(radius * (1 - wobble)))
            SkyArt.bubble(b, radius: radius, turn: m.time * 0.35 + i, dark: m.dark)
        }
        for index in 0..<9 {
            let i = Double(index)
            let life: Double = SkyInk.part(m.time * 0.055 * (0.75 + 0.5 * SkyInk.chance(index, 3.1)) + SkyInk.chance(index, 1))
            let radius: Double = SkyInk.mix(4, 9, SkyInk.chance(index, 2.3)) * m.k
            let x: Double = SkyInk.mix(0.5, 1, SkyInk.chance(index, 1.7)) * m.width + 12 * sin(m.time * 0.6 + i * 2.2)
            let y: Double = SkyInk.mix(m.room.floor + 6, m.room.ceiling + 6, life)
            one(x, y, radius, i, 0.85 * SkyInk.smooth(m.come * 1.4) * m.room.clear(x, y, radius * 1.1, soft: 16))
        }
        let near: [(Double, Double, Double)] = [(0.72, 95.3, 31), (0.905, 79.6, 16), (0.56, 72, 11), (0.6, 122, 8), (0.835, 63, 7)]
        let spots: [CGPoint?] = m.row(near.map { SkyMoment.Spot.sized($0.0, $0.1, $0.2, wide: 1.06, high: 1.06, sway: 9, lift: 6) })
        for (index, bubble) in near.enumerated() {
            let i = Double(index)
            let open: Double = StoryEase.back(min(1, max(0, (m.come - i * 0.1) / 0.6)))
            guard open > 0, let spot = spots[index] else { continue }
            let place: CGPoint = m.swayed(spot, 8 * sin(m.time * 0.42 + i * 1.9), 6 * sin(m.time * 0.55 + i * 1.2))
            one(Double(place.x), Double(place.y), bubble.2 * m.k * min(1.06, open), i + 30, 1)
        }
    }

    // MARK: Thursday

    private static func fireflies(_ m: SkyMoment, in c: GraphicsContext) {
        for index in 0..<22 {
            let i = Double(index)
            let near: Double = SkyInk.chance(index, 2.3)
            let x: Double = SkyInk.mix(0.44, 1, SkyInk.chance(index, 1.7)) * m.width + 18 * sin(m.time * (0.23 + 0.2 * near) + i * 1.7) + 7 * sin(m.time * 0.9 + i)
            let y: Double = SkyInk.mix(m.room.ceiling + 6, m.room.floor - 6, SkyInk.chance(index, 4.1)) + 12 * cos(m.time * (0.19 + 0.17 * near) + i * 2.3)
            let wave: Double = 0.5 + 0.5 * sin(m.time * (0.9 + 0.5 * SkyInk.chance(index, 5.3)) + i * 2.4)
            let beat: Double = max(pow(wave, 2.2), m.stir)
            let radius: Double = SkyInk.mix(8, 19, near) * m.k
            let light: Double = (0.12 + 0.88 * beat) * SkyInk.smooth(m.come * 2 - i * 0.04) * m.room.clear(x, y, radius * 0.8)
            guard light > 0.01 else { continue }
            SkyArt.firefly(c, x, y, radius, light)
        }
    }
    private struct Wander { let x: Double, y: Double, wide: Double, high: Double, speed: Double, size: Double }
    private static let wanders: [Wander] = [
        Wander(x: 0.72, y: 92, wide: 20, high: 12, speed: 0.42, size: 0.6), Wander(x: 0.925, y: 76, wide: 8, high: 10, speed: 0.52, size: 0.39),
        Wander(x: 0.56, y: 73, wide: 8, high: 5, speed: 0.36, size: 0.32),
    ]
    private static func butterflies(_ m: SkyMoment, in c: GraphicsContext) {
        let spots: [CGPoint?] = m.row(wanders.map { SkyMoment.Spot.sized($0.x, $0.y, $0.size, wide: 50, high: 52, sway: $0.wide * 1.3, lift: $0.high + 4) })
        for (index, w) in wanders.enumerated() {
            let i = Double(index)
            let come: Double = arrived(m, index, 0.09, 0.7)
            guard come > 0, let middle = spots[index] else { continue }
            func wandered(_ time: Double) -> CGPoint {
                let u: Double = time * w.speed
                let dx: Double = w.wide * sin(u + i * 2.2) + w.wide * 0.3 * sin(u * 2.3 + i), dy: Double = w.high * cos(u * 1.35 + i) + 4 * sin(time * 3.1 + i)
                return CGPoint(x: Double(middle.x) + dx * m.k, y: Double(middle.y) + dy * m.k)
            }
            let here: CGPoint = wandered(m.time), next: CGPoint = wandered(m.time + 0.05)
            let comes: SkyMoment.Arrival = m.enter(here, come, wide: 50 * w.size * m.k, high: 52 * w.size * m.k)
            let beat: Double = 0.5 + 0.5 * sin(m.time * (8.5 + i * 0.7) + sin(m.time * 0.8 + i) * 2.4)
            let turn: Double = min(0.3, max(-0.3, Double(next.x - here.x) * 0.34)) + 0.1 * sin(m.time + i)
            SkyArt.butterfly(SkyInk.place(c, comes.x, comes.y, scale: w.size * m.k * comes.size, turn: turn, opacity: comes.light), index, open: beat)
        }
    }

    // MARK: Friday

    private static func blossoms(_ m: SkyMoment, in c: GraphicsContext) {
        for index in 0..<12 {
            let i = Double(index)
            let life: Double = SkyInk.part(m.time * 0.07 * (0.75 + 0.5 * SkyInk.chance(index, 3.1)) + SkyInk.chance(index, 1))
            let size: Double = SkyInk.mix(0.34, 0.62, SkyInk.chance(index, 2.3)) * m.small
            let x: Double = (SkyInk.mix(0.66, 1.12, SkyInk.chance(index, 1.7)) - life * 0.26) * m.width + (12 + 10 * m.stir) * sin(m.time * 0.8 + i * 2)
            let y: Double = SkyInk.mix(m.under(74), m.room.floor + 4, life)
            let light: Double = SkyInk.smooth(life * 7) * SkyInk.smooth(m.come * 1.6 - 0.3) * m.room.clear(x, y, 11 * size, soft: 20) * (m.dark ? 0.85 : 0.95)
            guard light > 0.01 else { continue }
            let turn: Double = m.time * (0.35 + 0.3 * SkyInk.chance(index, 5.1)) + i
            SkyArt.petal(SkyInk.place(c, x, y, scale: size, turn: turn, opacity: light), flip: sin(m.time * (1.3 + SkyInk.chance(index, 4.3)) + i), dark: m.dark)
        }
        // The bough reaches in from the page's edge, as far as there is room.
        let size: Double = 0.93 * m.k, y: Double = m.under(95.5)
        let side: Double = m.room.side(from: y - 42 * size, to: y + 42 * size)
        SkyArt.bough(SkyInk.place(c, max(m.width * 1.015, side + 172 * size), y, scale: size), time: m.time, grown: m.come * 1.05, stir: m.stir, dark: m.dark)
    }

    // MARK: Saturday

    private struct Lift { let x: Double, y: Double, size: Double, look: Int, light: Double }
    private static let lifts: [Lift] = [
        Lift(x: 0.915, y: 78, size: 0.36, look: 3, light: 0.9), Lift(x: 0.545, y: 71, size: 0.36, look: 1, light: 0.95), Lift(x: 0.735, y: 96, size: 0.8, look: 0, light: 1),
    ]
    private static func balloons(_ m: SkyMoment, in c: GraphicsContext) {
        let spots: [CGPoint?] = m.row(lifts.map { SkyMoment.Spot.sized($0.x, $0.y, $0.size, wide: 37, high: 50, sway: 9, lift: 6) })
        for (index, one) in lifts.enumerated() {
            let i = Double(index)
            let come: Double = arrived(m, index, 0.1, 0.8)
            guard come > 0, let spot = spots[index] else { continue }
            let place: CGPoint = m.swayed(spot, (5 + 4 * one.size) * sin(m.time * 0.21 + i * 1.8), (3 + 3 * one.size) * sin(m.time * 0.43 + i * 2.4))
            let comes: SkyMoment.Arrival = m.enter(place, come, wide: 33 * one.size * m.k, high: 50 * one.size * m.k)
            let burst: Double = pow(min(1, max(0, sin(m.time * 0.9 + i * 2.1) * 1.4)), 1.5)
            let turn: Double = 0.035 * sin(m.time * 0.5 + i) + 0.08 * m.stir * sin(m.time * 5 + i)
            SkyArt.balloon(SkyInk.place(c, comes.x, comes.y, scale: one.size * m.k * comes.size, turn: turn, opacity: one.light * comes.light), one.look,
                           spin: m.time * 0.012 + i * 0.13, burn: max(m.stir, 0.35 + 0.65 * burst), dark: m.dark)
        }
    }

    // MARK: Sunday

    private static let tethers: [(Double, Double, Double, Int, Double)] = [(0.935, 72, 0.31, 2, 0.95), (0.545, 71, 0.34, 1, 1), (0.73, 99, 0.74, 0, 1)]
    /// A kite's string on its way to the hand that holds it. It hangs through, around the words.
    private struct Tether {
        let from: CGPoint, middle: CGPoint, hand: CGPoint
        init(_ from: CGPoint, to hand: CGPoint, in room: SkyRoom) {
            let low: Double = SkyInk.mix(Double(from.y), Double(hand.y), 0.62)
            let side: Double = room.side(from: low - 20, to: low + 20) + 16
            self.from = from
            self.hand = hand
            middle = SkyInk.point(max(SkyInk.mix(Double(from.x), Double(hand.x), 0.5) - 12, side), low)
        }
        /// How much of it there is before it would come near a word, or to the end of the free sky.
        func reach(in room: SkyRoom) -> Double {
            var before: Double = 1
            for step in 1...16 {
                let u: Double = Double(step) / 16, q: Double = 1 - u
                let x: Double = q * q * Double(from.x) + 2 * u * q * Double(middle.x) + u * u * Double(hand.x)
                let y: Double = q * q * Double(from.y) + 2 * u * q * Double(middle.y) + u * u * Double(hand.y)
                let now: Double = room.clear(x, y, 5, soft: 4)
                if now < 0.5 { return (Double(step) - (0.5 - now) / max(0.01, before - now)) / 16 }
                before = now
            }
            return 1
        }
        /// So much of it, and where that ends.
        func part(_ reach: Double) -> (path: Path, end: CGPoint) {
            func between(_ a: CGPoint, _ b: CGPoint) -> CGPoint { SkyInk.point(SkyInk.mix(Double(a.x), Double(b.x), reach), SkyInk.mix(Double(a.y), Double(b.y), reach)) }
            let bend: CGPoint = between(from, middle), end: CGPoint = between(bend, between(middle, hand))
            var path = Path()
            path.move(to: from)
            path.addQuadCurve(to: end, control: bend)
            return (path: path, end: end)
        }
    }
    private static func kites(_ m: SkyMoment, in c: GraphicsContext) {
        // The Overview's moon holds their strings; on the other tabs, and over a long name, they fade out before they end.
        let hand: CGPoint = m.room.moon ?? SkyInk.point(m.across(0.8), m.room.floor + 14)
        let spots: [CGPoint?] = m.row(tethers.map { SkyMoment.Spot.sized($0.0, $0.1, $0.2, wide: 61, high: 61, sway: 5.4, lift: 3) })
        for (index, one) in tethers.enumerated() {
            let i = Double(index)
            let come: Double = arrived(m, index, 0.12, 0.76)
            guard come > 0, let spot = spots[index] else { continue }
            let play: Double = 0.6 + one.2
            let place: CGPoint = m.swayed(spot, 9 * play * sin(m.time * 0.52 + i * 2.2), 5 * play * sin(m.time * 1.04 + i * 2.2 + 0.5))
            let comes: SkyMoment.Arrival = m.enter(place, come, wide: 52 * one.2 * m.k, high: 56 * one.2 * m.k)
            let turn: Double = -0.12 + (index == 0 ? 0.2 : 0) + 0.12 * sin(m.time * 0.9 + i * 1.9) + 0.06 * sin(m.time * 1.7 + i) + 0.22 * m.stir * sin(m.time * 6 + i)
            let from: CGPoint = SkyInk.point(comes.x - 2 * one.2 * sin(turn), comes.y)
            // How far the string may go is asked where the kite rests, so that it doesn't grow and shrink as the kite sways.
            let reach: Double = Tether(come < 1 ? from : spot, to: hand, in: m.room).reach(in: m.room)
            let string = Tether(from, to: hand, in: m.room).part(reach)
            let tone: StoryTone = m.dark ? StoryTone(255, 240, 206) : StoryTone(150, 112, 72)
            let fade: Gradient = SkyInk.gradient([(0, tone.color(0.5 * comes.light)), (reach < 1 ? 0.45 : 0.7, tone.color(0.35 * comes.light)), (1, tone.color(0))])
            c.stroke(string.path, with: .linearGradient(fade, startPoint: from, endPoint: string.end), style: SkyInk.line(0.8))
            SkyArt.kite(SkyInk.place(c, comes.x, comes.y, scale: one.2 * m.k * comes.size, turn: turn, opacity: one.4 * comes.light), one.3,
                        time: m.time, seed: i * 2, dark: m.dark, small: one.2 < 0.6)
        }
    }

    // MARK: The full moon

    private static func lanterns(_ m: SkyMoment, in c: GraphicsContext) {
        for index in 0..<8 {
            let i = Double(index)
            let life: Double = SkyInk.part(m.time * 0.04 * (0.75 + 0.5 * SkyInk.chance(index, 3.1)) + SkyInk.chance(index, 1))
            let size: Double = SkyInk.mix(0.36, 0.62, SkyInk.chance(index, 2.3)) * m.small
            let x: Double = SkyInk.mix(0.5, 1, SkyInk.chance(index, 1.7)) * m.width + 8 * sin(m.time * 0.4 + i * 2), y: Double = SkyInk.mix(m.room.floor + 4, m.room.ceiling + 4, life)
            let light: Double = 0.85 * SkyInk.smooth(m.come * 1.6) * m.room.clear(x, y, 28 * size, soft: 18)
            guard light > 0.01 else { continue }
            SkyArt.lantern(SkyInk.place(c, x, y, scale: size, turn: 0.06 * sin(m.time * 0.8 + i), opacity: light), flame: 0.85 + 0.15 * sin(m.time * 5 + i * 3), dark: m.dark)
        }
        let near: [(Double, Double, Double)] = [(0.73, 95, 1.5), (0.915, 78, 0.9), (0.55, 73, 0.85)]
        let spots: [CGPoint?] = m.row(near.map { SkyMoment.Spot.sized($0.0, $0.1, $0.2, wide: 26, high: 27, sway: 9, lift: 6) })
        for (index, one) in near.enumerated() {
            let i = Double(index)
            let come: Double = arrived(m, index, 0.12, 0.76)
            guard come > 0, let spot = spots[index] else { continue }
            let place: CGPoint = m.swayed(spot, 7 * sin(m.time * 0.36 + i * 2), 6 * sin(m.time * 0.5 + i * 1.3))
            let comes: SkyMoment.Arrival = m.enter(place, come, wide: 26 * one.2 * m.k, high: 27 * one.2 * m.k)
            SkyArt.lantern(SkyInk.place(c, comes.x, comes.y, scale: one.2 * m.k * comes.size, turn: 0.07 * sin(m.time * 0.8 + i) + 0.1 * m.stir * sin(m.time * 5 + i), opacity: comes.light),
                           flame: 0.86 + 0.14 * sin(m.time * 5.3 + i * 2), dark: m.dark)
        }
    }
}

// MARK: - The flourish

/// A flourish of the day's things when the moon is touched, and once by itself when the app is opened for the first time
/// each day: they come out from behind the moon, up through the free sky beside the words. Two and a half seconds.
enum SkyShow {
    static let seconds: Double = 2.75

    /// `p` is the seconds since it began.
    static func paint(_ scene: SkyScene, _ p: Double, _ m: SkyMoment, in c: GraphicsContext) {
        guard m.room.dressed, p > 0, p < seconds else { return }
        let g = Flight(p: p, m: m)
        switch scene {
        case .planes: planes(g, in: c)
        case .seeds: seeds(g, in: c)
        case .bubbles: bubbles(g, in: c)
        case .butterflies: if m.dark { fireflies(g, in: c) } else { butterflies(g, in: c) }
        case .blossoms: petals(g, in: c)
        case .balloons: balloons(g, in: c)
        case .kites: kites(g, in: c)
        case .lanterns: lanterns(g, in: c)
        }
    }
    /// One moment of it.
    struct Flight {
        let p: Double
        let room: SkyRoom
        let dark: Bool
        /// Where everything comes from.
        let x: Double, y: Double
        /// 1, and 0 at its very end.
        let end: Double
        init(p: Double, m: SkyMoment) {
            self.p = p
            room = m.room
            dark = m.dark
            x = m.room.moon.map { Double($0.x) } ?? m.width * 0.8
            y = m.room.moon.map { Double($0.y) } ?? (m.room.ceiling + m.room.floor) / 2 + 10
            end = SkyInk.smooth((SkyShow.seconds - p) * 2.2)
        }
        /// How far one of many is through its own part, 0–1: each waits its turn.
        func life(_ index: Int, wait: Double, long: Double) -> Double { (p - wait * SkyInk.chance(index, 7.7)) / long }
        /// How clearly it is seen: it appears, it goes, and it never reaches a word.
        func seen(_ x: Double, _ y: Double, _ reach: Double, _ s: Double) -> Double {
            room.clear(x, y, reach, soft: 20) * SkyInk.smooth(s * 7) * SkyInk.smooth((1 - s) * 3.2) * end
        }
        /// A point on a curve that starts at the moon; the four points are measured from there.
        func curve(_ way: [Double], _ value: Double) -> CGPoint {
            let u: Double = min(1, max(0, value)), q: Double = 1 - u
            let a: Double = q * q * q, b: Double = 3 * q * q * u, d: Double = 3 * q * u * u, e: Double = u * u * u
            let dx: Double = a * way[0] + b * way[2] + d * way[4] + e * way[6]
            let dy: Double = a * way[1] + b * way[3] + d * way[5] + e * way[7]
            return CGPoint(x: x + dx, y: y + dy)
        }
    }

    /// Five planes circle up through the free sky.
    private static let ways: [[Double]] = [
        [0, -10, -30, -60, -150, -110, -20, -146], [10, 0, 90, -40, 70, -150, -70, -128], [0, -10, -90, -20, -60, -150, 90, -120],
        [0, 0, 60, -20, 84, -80, 20, -140], [-10, -10, -70, -70, -30, -150, -130, -100],
    ]
    private static func planes(_ g: Flight, in c: GraphicsContext) {
        for (index, way) in ways.enumerated() {
            let s: Double = (g.p - Double(index) * 0.17) / 1.75
            guard s > 0, s < 1 else { continue }
            func at(_ u: Double) -> CGPoint { g.curve(way, u * (1.25 - 0.25 * u)) }
            let here: CGPoint = at(s), next: CGPoint = at(s + 0.02)
            let size: Double = SkyInk.mix(0.14, 0.5, SkyInk.smooth(s * 1.6)) * (index % 2 == 0 ? 1 : 0.8)
            let gold: Bool = index % 3 == 1
            let light: Double = g.seen(Double(here.x), Double(here.y), 34 * size, s)
            for step in 1..<20 {
                let old: CGPoint = at(s - Double(step) * 0.016)
                let left: Double = (1 - Double(step) / 20) * light * g.room.clear(Double(old.x), Double(old.y), 4)
                guard left > 0.02 else { continue }
                if g.dark {
                    if step % 3 == 1 { StoryBrush.star(c, Double(old.x), Double(old.y), 13 * size, opacity: left) } else { StoryBrush.dot(c, Double(old.x), Double(old.y), 0.9, .pale, 0.7 * left) }
                } else {
                    StoryBrush.dot(c, Double(old.x), Double(old.y), 2 * size + 0.4, gold ? StoryTone(240, 170, 60) : StoryTone(104, 140, 226), 0.7 * left)
                }
            }
            guard light > 0.01 else { continue }
            let dx: Double = Double(next.x - here.x), dy: Double = Double(next.y - here.y)
            let ahead = SIMD3<Double>(dx, -dy, 0.35 * (dx * dx + dy * dy).squareRoot())
            SkyArt.plane(SkyInk.place(c, Double(here.x), Double(here.y), scale: size, opacity: light), along: ahead, bank: (index % 2 == 0 ? 0.6 : -0.6) * (1 - s), gold: gold, dark: g.dark)
        }
    }
    /// A breath over a dandelion.
    private static func seeds(_ g: Flight, in c: GraphicsContext) {
        for index in 0..<20 {
            let i = Double(index)
            let s: Double = g.life(index, wait: 0.5, long: 2.1)
            guard s > 0, s < 1 else { continue }
            let angle: Double = SkyInk.mix(-2.9, -0.35, SkyInk.chance(index, 1)), away: Double = SkyInk.mix(60, 190, SkyInk.chance(index, 2.3)) * StoryEase.out(s)
            let size: Double = SkyInk.mix(0.1, SkyInk.mix(0.22, 0.5, SkyInk.chance(index, 4.1)), SkyInk.smooth(s * 2.4))
            let x: Double = g.x + cos(angle) * away * 0.95 + 8 * sin(g.p * 2 + i), y: Double = g.y - 8 + sin(angle) * away * 0.86
            let light: Double = g.seen(x, y, 62 * size, s)
            guard light > 0.01 else { continue }
            SkyArt.seed(SkyInk.place(c, x, y, scale: size, turn: cos(angle) * 0.6 + 0.4 * sin(g.p * 1.6 + i), opacity: light), time: g.p, seed: i, dark: g.dark)
        }
    }
    private static func bubbles(_ g: Flight, in c: GraphicsContext) {
        for index in 0..<18 {
            let i = Double(index)
            let s: Double = g.life(index, wait: 0.8, long: 1.75)
            guard s > 0, s < 1.12 else { continue }
            let radius: Double = SkyInk.mix(4, 19, pow(SkyInk.chance(index, 2.3), 1.5))
            let x: Double = g.x + SkyInk.mix(-150, 70, SkyInk.chance(index, 1)) * StoryEase.out(s) + 7 * sin(g.p * 3 + i)
            let y: Double = g.y - SkyInk.mix(20, 150, SkyInk.chance(index, 4.1)) * StoryEase.out(s) - 10 * s
            let light: Double = g.room.clear(x, y, radius * 1.15, soft: 18) * g.end
            guard light > 0.01 else { continue }
            if s > 1 {
                SkyArt.burst(SkyInk.place(c, 0, 0, opacity: light), x, y, radius, seed: index, gone: (s - 1) / 0.12)
                continue
            }
            let wobble: Double = 0.09 * sin(g.p * 7 + i) * (1 - s), open: Double = max(0.02, StoryEase.back(min(1, s * 3)))
            var b: GraphicsContext = SkyInk.place(c, x, y, opacity: light)
            b.scaleBy(x: CGFloat(radius * open * (1 + wobble)), y: CGFloat(radius * open * (1 - wobble)))
            SkyArt.bubble(b, radius: radius, turn: g.p * 0.7 + i, dark: g.dark)
        }
    }
    /// How butterflies and fireflies leave: in a wide fan, each on its own bend.
    private static func fan(_ g: Flight, _ index: Int, of count: Int, _ s: Double) -> (x: Double, y: Double, angle: Double) {
        let bend: Double = 1.2 * (1 - s) * (index % 2 == 0 ? -1 : 1)
        let angle: Double = SkyInk.mix(-3.0, -0.3, (Double(index) + 0.5) / Double(count)) + bend
        let away: Double = SkyInk.mix(70, 185, SkyInk.chance(index, 2.3)) * StoryEase.out(s)
        return (g.x + cos(angle) * away * 0.9, g.y + sin(angle) * away * 0.85, angle)
    }
    private static func fireflies(_ g: Flight, in c: GraphicsContext) {
        for index in 0..<30 {
            let s: Double = g.life(index, wait: 0.55, long: 2.1)
            guard s > 0, s < 1 else { continue }
            let spot = fan(g, index, of: 30, s)
            let radius: Double = 14 + 6 * sin(g.p * 7 + Double(index) * 2)
            let light: Double = g.seen(spot.x, spot.y, radius * 0.8, s)
            if light > 0.01 { SkyArt.firefly(c, spot.x, spot.y, radius, light) }
        }
    }
    private static func butterflies(_ g: Flight, in c: GraphicsContext) {
        for index in 0..<9 {
            let i = Double(index)
            let s: Double = g.life(index, wait: 0.55, long: 2.1)
            guard s > 0, s < 1 else { continue }
            let spot = fan(g, index, of: 9, s)
            let size: Double = SkyInk.mix(0.12, SkyInk.mix(0.24, 0.42, SkyInk.chance(index, 4.1)), SkyInk.smooth(s * 3))
            let light: Double = g.seen(spot.x, spot.y, 56 * size, s)
            guard light > 0.01 else { continue }
            SkyArt.butterfly(SkyInk.place(c, spot.x, spot.y, scale: size, turn: cos(spot.angle) * 0.6 + 0.3 * sin(g.p * 3 + i), opacity: light), index, open: 0.5 + 0.5 * sin(g.p * 17 + i))
        }
    }
    /// A gust: petals whirl around the moon and up along the bough.
    private static func petals(_ g: Flight, in c: GraphicsContext) {
        for index in 0..<34 {
            let i = Double(index)
            let s: Double = g.life(index, wait: 0.7, long: 2)
            guard s > 0, s < 1 else { continue }
            let angle: Double = 0.9 - s * SkyInk.mix(3.4, 5.2, SkyInk.chance(index, 1)) + SkyInk.chance(index, 6.1) * 0.9
            let away: Double = SkyInk.mix(40, 150, s) * SkyInk.mix(0.75, 1.15, SkyInk.chance(index, 2.3))
            let x: Double = g.x + 10 + cos(angle) * away * 0.86, y: Double = g.y - 50 * s + sin(angle) * away * 0.8
            let size: Double = SkyInk.mix(0.3, 0.72, SkyInk.chance(index, 4.1))
            let light: Double = g.seen(x, y, 11 * size, s)
            guard light > 0.01 else { continue }
            let turn: Double = g.p * SkyInk.mix(1.4, 3.4, SkyInk.chance(index, 3.1)) + i
            SkyArt.petal(SkyInk.place(c, x, y, scale: size, turn: turn, opacity: light), flip: sin(g.p * 4.6 + i), dark: g.dark)
        }
    }
    private static func balloons(_ g: Flight, in c: GraphicsContext) {
        let row: [(Double, Double, Double, Int)] = [(-92, 0, 0.42, 1), (44, 0.16, 0.5, 3), (-36, 0.3, 0.74, 2), (-4, 0.62, 0.36, 1), (62, 0.7, 0.3, 3)]
        for (index, one) in row.enumerated() {
            let i = Double(index)
            let s: Double = (g.p - one.1) / 2.05
            guard s > 0, s < 1 else { continue }
            let size: Double = one.2 * SkyInk.mix(0.35, 1, SkyInk.smooth(s * 2.2))
            let x: Double = g.x + one.0 * SkyInk.smooth(s * 1.8) + 6 * sin(g.p * 1.3 + i)
            let y: Double = SkyInk.mix(g.y + 14, g.room.ceiling - 6, SkyInk.mix(s, SkyInk.smooth(s), 0.4))
            let light: Double = g.room.clear(x, y, wide: 34 * size, high: 48 * size, soft: 16) * SkyInk.smooth(s * 6) * g.end
            guard light > 0.01 else { continue }
            SkyArt.balloon(SkyInk.place(c, x, y, scale: size, turn: 0.06 * sin(g.p * 1.4 + i), opacity: light), one.3, spin: g.p * 0.05 + i * 0.2, burn: 0.6 + 0.4 * sin(g.p * 5 + i), dark: g.dark)
        }
    }
    private struct Soar { let way: [Double], wait: Double, size: Double, look: Int }
    private static let soars: [Soar] = [
        Soar(way: [0, -6, -70, -30, -150, -120, -30, -140], wait: 0, size: 0.46, look: 1), Soar(way: [6, -6, 80, -30, 90, -130, -60, -118], wait: 0.3, size: 0.4, look: 2),
        Soar(way: [0, -10, -50, -90, 40, -160, 74, -80], wait: 0.55, size: 0.34, look: 0),
    ]
    private static let ribbonTones: [StoryTone] = [StoryTone(255, 200, 70), StoryTone(110, 118, 240), StoryTone(58, 184, 190)]
    /// Kites loop out from behind the moon, each with two ribbons after it.
    private static func kites(_ g: Flight, in c: GraphicsContext) {
        for (index, one) in soars.enumerated() {
            let i = Double(index)
            let s: Double = (g.p - one.wait) / 1.9
            guard s > 0, s < 1 else { continue }
            let along: Double = SkyInk.mix(s, SkyInk.smooth(s), 0.35)
            let here: CGPoint = g.curve(one.way, along), next: CGPoint = g.curve(one.way, along + 0.02)
            let light: Double = g.seen(Double(here.x), Double(here.y), 50 * one.size, s)
            guard light > 0.01 else { continue }
            let ribbons: [(Double, StoryTone)] = [(-1, StoryTone(240, 108, 96)), (1, ribbonTones[one.look % ribbonTones.count])]
            for (side, tone) in ribbons {
                var last: CGPoint?
                for step in 0...24 {
                    let q: Double = Double(step) / 24
                    let near: CGPoint = g.curve(one.way, along - q * 0.34), far: CGPoint = g.curve(one.way, along - 0.02 - q * 0.34)
                    let dx: Double = Double(near.x - far.x), dy: Double = Double(near.y - far.y)
                    let long: Double = max(0.001, (dx * dx + dy * dy).squareRoot())
                    let wave: Double = side * (6 * one.size * (1 - q) + 6 * q * sin(q * 11 - g.p * 8 + side))
                    let spot = CGPoint(x: Double(far.x) - dy / long * wave, y: Double(far.y) + dx / long * wave)
                    let shown: Double = 0.9 * (1 - q) * light * g.room.clear(Double(spot.x), Double(spot.y), 4)
                    if let last, shown > 0.01 {
                        var piece = Path()
                        piece.move(to: last)
                        piece.addLine(to: spot)
                        c.stroke(piece, with: .color(tone.color(shown)), style: SkyInk.line(4.4 * one.size * (1 - q * 0.75)))
                    }
                    last = spot
                }
            }
            let turn: Double = atan2(Double(next.x - here.x), Double(here.y - next.y)) * 0.6 + 0.1 * sin(g.p * 5 + i)
            SkyArt.kite(SkyInk.place(c, Double(here.x), Double(here.y), scale: one.size * SkyInk.mix(0.5, 1, SkyInk.smooth(s * 3)), turn: turn, opacity: light), one.look, time: g.p * 2, seed: i, dark: g.dark)
        }
    }
    private static func lanterns(_ g: Flight, in c: GraphicsContext) {
        for index in 0..<13 {
            let i = Double(index)
            let s: Double = g.life(index, wait: 0.7, long: 2.05)
            guard s > 0, s < 1 else { continue }
            let size: Double = SkyInk.mix(0.5, 1.35, pow(SkyInk.chance(index, 2.3), 1.4)) * SkyInk.mix(0.5, 1, SkyInk.smooth(s * 2))
            let x: Double = g.x + SkyInk.mix(-140, 66, SkyInk.chance(index, 1)) * SkyInk.smooth(s * 1.6 + 0.2) + 6 * sin(g.p * 1.4 + i)
            let to: Double = g.room.ceiling + SkyInk.mix(-4, 50, SkyInk.chance(index, 4.1)), rise: Double = StoryEase.out(s) * 0.7 + s * 0.3
            let y: Double = SkyInk.mix(g.y + 30, to, rise)
            let light: Double = g.seen(x, y, 28 * size, s)
            guard light > 0.01 else { continue }
            SkyArt.lantern(SkyInk.place(c, x, y, scale: size, turn: 0.09 * sin(g.p * 2 + i), opacity: light), flame: 0.86 + 0.14 * sin(g.p * 11 + i), dark: g.dark)
        }
    }
}
