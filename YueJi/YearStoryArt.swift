import SwiftUI

/// The pictures of the moon's stories, drawn from a time in seconds: the year written by the moon's own star or the days
/// of a month it lights around the moon, the months or days as a town at night, a planet for each thing it was spent on,
/// the favourite shop, a comet that turns out to be a present, lanterns for the days without spending, a galaxy of the
/// days written down, and fireworks. Nothing here keeps a state, so a story that is held stands still and any moment of it
/// can be looked at.

// MARK: - Numbers that make movements

enum StoryEase {
    /// How much of a stretch of time has passed, 0–1.
    static func part(_ time: Double, _ from: Double, _ length: Double) -> Double { min(1, max(0, (time - from) / length)) }
    /// Quick at first.
    static func out(_ p: Double) -> Double {
        let q: Double = 1 - p
        return 1 - q * q * q
    }
    /// Slow at both ends.
    static func both(_ p: Double) -> Double {
        if p < 0.5 { return 4 * p * p * p }
        let q: Double = 2 - 2 * p
        return 1 - q * q * q / 2
    }
    /// A little too far, and back.
    static func back(_ p: Double) -> Double {
        guard p > 0 else { return 0 }
        guard p < 1 else { return 1 }
        let q: Double = p - 1
        return 1 + 2.9 * q * q * q + 1.9 * q * q
    }
    static func mix(_ a: Double, _ b: Double, _ p: Double) -> Double { a + (b - a) * p }
    /// A fraction that looks like chance but is the same every time.
    static func chance(_ index: Int, _ salt: Double) -> Double {
        let value: Double = (Double(index) + 1) * 0.618_033_988 * salt
        return value - value.rounded(.down)
    }
}

/// A colour in numbers, so that one can turn into another.
struct StoryTone: Equatable {
    var red: Double
    var green: Double
    var blue: Double
    init(_ red: Double, _ green: Double, _ blue: Double) {
        self.red = red / 255
        self.green = green / 255
        self.blue = blue / 255
    }
    init(_ color: Color) {
        let day = UIColor(color).resolvedColor(with: UITraitCollection(userInterfaceStyle: .light))
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        day.getRed(&r, green: &g, blue: &b, alpha: &a)
        red = min(1, max(0, Double(r)))
        green = min(1, max(0, Double(g)))
        blue = min(1, max(0, Double(b)))
    }
    func color(_ opacity: Double = 1) -> Color { Color(red: red, green: green, blue: blue).opacity(opacity) }
    func mixed(_ other: StoryTone, _ part: Double) -> StoryTone {
        var tone: StoryTone = self
        tone.red += (other.red - red) * part
        tone.green += (other.green - green) * part
        tone.blue += (other.blue - blue) * part
        return tone
    }
    static let white = StoryTone(255, 255, 255)
    static let pale = StoryTone(255, 243, 166)
    static let gold = StoryTone(255, 224, 97)
    static let deep = StoryTone(255, 190, 51)
}

/// The page a scene is drawn on, in points, and how large things are on it compared with a screen 402 wide.
struct StoryFrame: Equatable {
    let width: Double
    let height: Double
    /// Where the page begins under the clock.
    var top: Double = 62
    /// Under the bars, the title and the cross.
    var head: Double { top + 58 }
    var k: Double { min(width / 402, height / 720, 1.25) }
    /// Where the town, the shop and the hill stand.
    var ground: Double { height * 0.635 }
    var middle: Double { width / 2 }
    func place(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x, y: y) }
}

/// A distance across and down.
struct StoryWay: Equatable {
    var x: Double = 0
    var y: Double = 0
}

/// Small helpers for drawing.
enum StoryBrush {
    static func glow(_ context: GraphicsContext, _ x: Double, _ y: Double, _ radius: Double, _ tone: StoryTone, _ opacity: Double) {
        guard opacity > 0.004, radius > 0.5 else { return }
        let light = Gradient(stops: [Gradient.Stop(color: tone.color(opacity), location: 0), Gradient.Stop(color: tone.color(opacity * 0.5), location: 0.35),
                                     Gradient.Stop(color: tone.color(0), location: 1)])
        let area = CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)
        context.fill(Path(ellipseIn: area), with: .radialGradient(light, center: CGPoint(x: x, y: y), startRadius: 0, endRadius: CGFloat(radius)))
    }
    static func dot(_ context: GraphicsContext, _ x: Double, _ y: Double, _ radius: Double, _ tone: StoryTone, _ opacity: Double = 1) {
        oval(context, x, y, radius, radius, tone, opacity)
    }
    static func oval(_ context: GraphicsContext, _ x: Double, _ y: Double, _ wide: Double, _ high: Double, _ tone: StoryTone, _ opacity: Double = 1) {
        guard opacity > 0.004, wide > 0, high > 0 else { return }
        context.fill(Path(ellipseIn: CGRect(x: x - wide, y: y - high, width: wide * 2, height: high * 2)), with: .color(tone.color(opacity)))
    }
    static func box(_ x: Double, _ y: Double, _ width: Double, _ height: Double, _ corner: Double) -> Path {
        Path(roundedRect: CGRect(x: x, y: y, width: width, height: height), cornerRadius: CGFloat(corner))
    }
    /// Round at its upper corners only, or at its lower ones.
    static func box(_ x: Double, _ y: Double, _ width: Double, _ height: Double, top: Double, bottom: Double) -> Path {
        let corners = RectangleCornerRadii(topLeading: CGFloat(top), bottomLeading: CGFloat(bottom), bottomTrailing: CGFloat(bottom), topTrailing: CGFloat(top))
        return Path(roundedRect: CGRect(x: x, y: y, width: width, height: height), cornerRadii: corners, style: .continuous)
    }
    /// From one colour above to another below.
    static func fade(_ top: StoryTone, _ bottom: StoryTone, from: Double, to: Double) -> GraphicsContext.Shading {
        .linearGradient(Gradient(colors: [top.color(), bottom.color()]), startPoint: CGPoint(x: 0, y: from), endPoint: CGPoint(x: 0, y: to))
    }
    static func star(_ context: GraphicsContext, _ x: Double, _ y: Double, _ size: Double, turn: Double = 0, opacity: Double = 1) {
        StarGold.draw(in: context, at: CGPoint(x: x, y: y), size: CGFloat(size), turn: turn, opacity: opacity)
    }
    static func round(_ width: Double) -> StrokeStyle { StrokeStyle(lineWidth: CGFloat(width), lineCap: .round, lineJoin: .round) }
}

// MARK: - The sky between the scenes

enum StorySky {
    static func tones(_ card: MoonStory.Card) -> [StoryTone] {
        switch card {
        case .opening: return [StoryTone(36, 67, 168), StoryTone(14, 30, 104), StoryTone(5, 11, 48)]
        case .total: return [StoryTone(24, 46, 128), StoryTone(38, 52, 140), StoryTone(92, 66, 142)]
        case .busiest: return [StoryTone(24, 40, 118), StoryTone(58, 48, 140), StoryTone(148, 84, 128)]
        case .category: return [StoryTone(44, 26, 110), StoryTone(30, 20, 92), StoryTone(10, 8, 46)]
        case .place: return [StoryTone(14, 44, 96), StoryTone(20, 62, 112), StoryTone(48, 92, 120)]
        case .biggest: return [StoryTone(52, 18, 74), StoryTone(98, 30, 92), StoryTone(172, 62, 86)]
        case .calm: return [StoryTone(8, 38, 88), StoryTone(14, 70, 118), StoryTone(58, 122, 150)]
        case .stars: return [StoryTone(20, 20, 74), StoryTone(12, 14, 60), StoryTone(4, 6, 34)]
        case .closing: return [StoryTone(36, 67, 168), StoryTone(22, 34, 118), StoryTone(8, 12, 54)]
        }
    }
    /// How high up a scene is: the town, the shop, the hill and the lake are on the ground.
    static func height(_ card: MoonStory.Card) -> Double {
        switch card {
        case .total, .busiest, .place, .biggest, .calm: return 0
        case .opening, .closing: return 2
        case .category: return 3
        case .stars: return 4
        }
    }
    static func draw(_ tones: [StoryTone], in context: GraphicsContext, frame: StoryFrame) {
        let colors = Gradient(stops: [Gradient.Stop(color: tones[0].color(), location: 0), Gradient.Stop(color: tones[1].color(), location: 0.55),
                                      Gradient.Stop(color: tones[2].color(), location: 1)])
        context.fill(Path(CGRect(x: 0, y: 0, width: frame.width, height: frame.height)),
                     with: .linearGradient(colors, startPoint: .zero, endPoint: CGPoint(x: 0, y: frame.height * 0.72)))
    }
    /// Far stars. They move a little as the view travels, the near ones more, and are drawn out into lines by its speed.
    static func dust(_ time: Double, moved: StoryWay, rush: StoryWay, in context: GraphicsContext, frame: StoryFrame) {
        let wide: Double = frame.width * 1.1, high: Double = frame.height * 1.1
        for index in 0..<78 {
            let near: Double = 0.35 + 0.65 * StoryEase.chance(index, 5.3)
            let x: Double = wrapped(StoryEase.chance(index, 1) * wide + moved.x * near, wide) - frame.width * 0.05
            let y: Double = wrapped(StoryEase.chance(index, 2.7) * high + moved.y * near, high) - frame.height * 0.05
            let radius: Double = (0.5 + near * 1.1) * (index % 7 == 0 ? 1.35 : 1)
            let twinkle: Double = abs(sin(time * (0.5 + StoryEase.chance(index, 3.9)) + Double(index)))
            let light: Double = (0.2 + 0.5 * twinkle) * near * (y > frame.height * 0.6 ? 0.45 : 1)
            let longX: Double = min(90, max(-90, rush.x * near * 0.06)), longY: Double = min(90, max(-90, rush.y * near * 0.06))
            guard abs(longX) + abs(longY) > 1.5 else { StoryBrush.dot(context, x, y, radius, .white, light); continue }
            var line = Path()
            line.move(to: CGPoint(x: x - longX / 2, y: y - longY / 2))
            line.addLine(to: CGPoint(x: x + longX / 2, y: y + longY / 2))
            context.stroke(line, with: .color(Color.white.opacity(light)), style: StoryBrush.round(radius * 1.5))
        }
    }
    private static func wrapped(_ value: Double, _ size: Double) -> Double {
        let left: Double = value.truncatingRemainder(dividingBy: size)
        return left < 0 ? left + size : left
    }
}

// MARK: - 1. What the moon's star draws as the story begins

/// Something the star draws, around its middle. All of them are drawn at the same pace.
protocol StarTrail {
    /// Where the star is once so much is drawn.
    func pen(_ part: Double) -> CGPoint
    /// `scale` is points for a unit.
    func draw(_ time: Double, at middle: CGPoint, scale: Double, in base: GraphicsContext)
}

enum StoryPen {
    static let begins: Double = 0.75
    static let seconds: Double = 2.35
    static var ends: Double { begins + seconds }
    /// All of it flashes once.
    static var flash: Double { ends + 0.25 }
    /// How bright the flash is at a moment, 0–1.
    static func flashing(_ time: Double) -> Double { max(0, 1 - abs(time - flash) / 0.3) }
    /// How much is drawn at a moment.
    static func written(_ time: Double) -> Double {
        let p: Double = StoryEase.part(time, begins, seconds)
        let q: Double = 2 - 2 * p
        let smooth: Double = p < 0.5 ? 2 * p * p : 1 - q * q / 2
        return (smooth + p) / 2
    }
    /// The moment at which so much is drawn.
    static func moment(_ part: Double) -> Double {
        var low: Double = begins, high: Double = ends
        for _ in 0..<14 {
            let middle: Double = (low + high) / 2
            if written(middle) < part { low = middle } else { high = middle }
        }
        return (low + high) / 2
    }
    /// When each spark leaves the star.
    private static let sparks: [Double] = (0..<90).map { moment(Double($0) / 90) }
    /// Sparks fall from the star as it draws.
    static func falling(_ time: Double, from trail: some StarTrail, in context: GraphicsContext) {
        guard time < ends + 0.9 else { return }
        for (index, born) in sparks.enumerated() {
            let age: Double = time - born
            guard age > 0, age < 0.9 else { continue }
            let from: CGPoint = trail.pen(Double(index) / 90)
            let angle: Double = StoryEase.chance(index, 7.1) * 2 * Double.pi
            let speed: Double = 24 + 60 * StoryEase.chance(index, 2.9)
            let x: Double = Double(from.x) + cos(angle) * speed * age
            let y: Double = Double(from.y) + sin(angle) * speed * age * 0.7 + 120 * age * age
            let left: Double = 1 - age / 0.9
            if index % 3 == 0 { StoryBrush.star(context, x, y, 11 * left, turn: age * 300, opacity: left) }
            else { StoryBrush.dot(context, x, y, 2.4 * left, .gold, left) }
        }
    }
}

/// The year's number as lines that a star can write, in units around its middle, 150 high.
struct WrittenYear: StarTrail {
    struct Stroke {
        let points: [CGPoint]
        /// Which part of the whole writing it is.
        let from: Double
        let to: Double
    }
    let strokes: [Stroke]
    let width: Double

    init(_ year: Int) {
        let digits: [Character] = Array(String(year))
        width = Double(digits.count) * 128 - 28
        var drawn: [(points: [CGPoint], length: Double)] = []
        for (index, digit) in digits.enumerated() {
            let left: Double = Double(index) * 128 - width / 2
            for line in Self.lines(digit) {
                let even: (points: [CGPoint], length: Double) = Self.even(line, apart: 5)
                drawn.append((points: even.points.map { CGPoint(x: Double($0.x) + left, y: Double($0.y) - 75) }, length: even.length))
            }
        }
        let whole: Double = max(1, drawn.reduce(0) { $0 + $1.length })
        var made: [Stroke] = []
        var at: Double = 0
        for line in drawn {
            made.append(Stroke(points: line.points, from: at / whole, to: (at + line.length) / whole))
            at += line.length
        }
        strokes = made
    }
    func pen(_ part: Double) -> CGPoint {
        guard let stroke = strokes.first(where: { part <= $0.to }) ?? strokes.last, stroke.points.count > 1 else { return .zero }
        let along: Double = StoryEase.part(part, stroke.from, max(0.000_1, stroke.to - stroke.from)) * Double(stroke.points.count - 1)
        let index: Int = min(Int(along), stroke.points.count - 2)
        let a: CGPoint = stroke.points[index], b: CGPoint = stroke.points[index + 1]
        let rest: Double = along - Double(index)
        return CGPoint(x: StoryEase.mix(Double(a.x), Double(b.x), rest), y: StoryEase.mix(Double(a.y), Double(b.y), rest))
    }

    func draw(_ time: Double, at middle: CGPoint, scale: Double, in base: GraphicsContext) {
        let part: Double = StoryPen.written(time)
        guard part > 0 else { return }
        let flash: Double = StoryPen.flashing(time)
        var context = base
        context.translateBy(x: middle.x, y: middle.y)
        context.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
        if flash > 0 { StoryBrush.glow(context, 0, 0, 330, .pale, 0.5 * flash) }
        var line = Path()
        for stroke in strokes where part > stroke.from {
            let done: Double = StoryEase.part(part, stroke.from, max(0.000_1, stroke.to - stroke.from))
            let last: Int = max(1, Int((Double(stroke.points.count - 1) * done).rounded()))
            line.addLines(Array(stroke.points[0...min(last, stroke.points.count - 1)]))
        }
        context.stroke(line, with: .color(StoryTone.deep.color(0.07 + 0.06 * flash)), style: StoryBrush.round(26))
        context.stroke(line, with: .color(StoryTone.deep.color(0.13 + 0.1 * flash)), style: StoryBrush.round(15))
        context.stroke(line, with: .color(StoryTone.gold.color(0.4)), style: StoryBrush.round(7))
        context.stroke(line, with: .color(StoryTone.pale.color()), style: StoryBrush.round(3.2))
        lights(time, part: part, flash: flash, in: context)
        StoryPen.falling(time, from: self, in: context)
    }
    /// Small stars hang along the line, each lit as the writing star passes.
    private func lights(_ time: Double, part: Double, flash: Double, in context: GraphicsContext) {
        var number = 0
        for stroke in strokes {
            for index in stride(from: 0, to: stroke.points.count, by: 7) {
                let at: Double = StoryEase.mix(stroke.from, stroke.to, Double(index) / Double(max(1, stroke.points.count - 1)))
                let phase = Double(number)
                number += 1
                guard at <= part else { continue }
                let grown: Double = StoryEase.back(min(1, (part - at) * StoryPen.seconds / 0.22))
                let size: Double = (number % 3 == 1 ? 21 : 14) * grown * (1 + 0.16 * sin(time * 3 + phase * 1.7)) * (1 + 0.5 * flash)
                StoryBrush.star(context, Double(stroke.points[index].x), Double(stroke.points[index].y), size, turn: 10 * sin(time * 1.4 + phase))
            }
        }
    }

    /// Points so far apart along a stroke, and its length.
    private static func even(_ stroke: [[Double]], apart: Double) -> (points: [CGPoint], length: Double) {
        guard let start = stroke.first, start.count == 2 else { return (points: [], length: 0) }
        var fine: [CGPoint] = [CGPoint(x: start[0], y: start[1])]
        for piece in stroke.dropFirst() {
            let from: CGPoint = fine[fine.count - 1]
            for step in 1...24 {
                let t: Double = Double(step) / 24
                fine.append(piece.count == 6 ? curve(from, piece, t) : CGPoint(x: StoryEase.mix(Double(from.x), piece[0], t), y: StoryEase.mix(Double(from.y), piece[1], t)))
            }
        }
        var reached: [Double] = [0]
        for index in 1..<max(2, fine.count) where index < fine.count {
            let dx: Double = Double(fine[index].x - fine[index - 1].x), dy: Double = Double(fine[index].y - fine[index - 1].y)
            reached.append(reached[index - 1] + (dx * dx + dy * dy).squareRoot())
        }
        guard fine.count > 1, let length = reached.last, length > 0 else { return (points: fine, length: 0) }
        let count: Int = max(2, Int((length / apart).rounded()))
        var points: [CGPoint] = []
        var at = 0
        for index in 0...count {
            let wanted: Double = length * Double(index) / Double(count)
            while at < fine.count - 2 && reached[at + 1] < wanted { at += 1 }
            let span: Double = reached[at + 1] - reached[at]
            let part: Double = span > 0 ? min(1, (wanted - reached[at]) / span) : 0
            points.append(CGPoint(x: StoryEase.mix(Double(fine[at].x), Double(fine[at + 1].x), part), y: StoryEase.mix(Double(fine[at].y), Double(fine[at + 1].y), part)))
        }
        return (points: points, length: length)
    }
    private static func curve(_ from: CGPoint, _ c: [Double], _ t: Double) -> CGPoint {
        let u: Double = 1 - t
        let a: Double = u * u * u, b: Double = 3 * u * u * t, d: Double = 3 * u * t * t, e: Double = t * t * t
        let x: Double = a * Double(from.x) + b * c[0] + d * c[2] + e * c[4]
        let y: Double = a * Double(from.y) + b * c[1] + d * c[3] + e * c[5]
        return CGPoint(x: x, y: y)
    }
    /// A digit's strokes in a box 100 by 150: where each starts, then curves (six numbers) and straight lines (two).
    private static func lines(_ digit: Character) -> [[[Double]]] {
        switch digit {
        case "0": return [[[50, 0], [20, 0, 0, 32, 0, 75], [0, 118, 20, 150, 50, 150], [80, 150, 100, 118, 100, 75], [100, 32, 80, 0, 50, 0]]]
        case "1": return [[[20, 30], [36, 24, 48, 14, 56, 0], [56, 150]]]
        case "2": return [[[4, 42], [5, 16, 26, 0, 51, 0], [78, 0, 96, 17, 96, 41], [96, 72, 64, 92, 4, 150], [100, 150]]]
        case "3": return [[[6, 24], [14, 8, 30, 0, 50, 0], [76, 0, 92, 14, 92, 36], [92, 58, 74, 70, 44, 70], [78, 70, 98, 86, 98, 110], [98, 135, 76, 150, 50, 150], [26, 150, 9, 141, 2, 122]]]
        case "4": return [[[68, 0], [50, 40, 26, 74, 0, 104], [102, 104]], [[74, 58], [74, 150]]]
        case "5": return [[[90, 0], [24, 0], [12, 68], [24, 57, 38, 53, 52, 53], [80, 53, 98, 73, 98, 101], [98, 130, 78, 150, 48, 150], [26, 150, 9, 142, 2, 125]]]
        case "6": return [[[80, 2], [38, 14, 2, 52, 2, 100], [2, 131, 22, 150, 50, 150], [78, 150, 98, 131, 98, 102], [98, 74, 78, 56, 50, 56], [28, 56, 8, 70, 2, 94]]]
        case "7": return [[[2, 0], [98, 0], [68, 42, 46, 92, 38, 150]]]
        case "8": return [[[50, 70], [26, 70, 10, 56, 10, 35], [10, 14, 26, 0, 50, 0], [74, 0, 90, 14, 90, 35], [90, 56, 74, 70, 50, 70], [22, 70, 2, 86, 2, 110],
                           [2, 134, 22, 150, 50, 150], [78, 150, 98, 134, 98, 110], [98, 86, 78, 70, 50, 70]]]
        default: return [[[98, 50], [92, 76, 74, 94, 50, 94], [22, 94, 2, 76, 2, 47], [2, 19, 22, 0, 50, 0], [80, 0, 98, 19, 98, 50], [98, 98, 62, 136, 20, 148]]]
        }
    }
}

/// The days of a month around the moon, in points on a page 402 wide: the 1st at the top and on to the right. The moon's
/// star goes around once and lights each day that is written down, and gold joins those that follow each other. When none is
/// missing the ring closes, and light keeps running around it.
struct DayRing: StarTrail {
    let days: [Bool]
    /// The place of the last day that has come.
    let today: Int
    let full: Bool
    /// When the star passes each day.
    private let passes: [Double]
    static let radius: Double = 150

    init(days: [Bool], today: Int, full: Bool) {
        self.days = days
        self.today = today
        self.full = full
        let way: Double = Self.way(count: days.count, today: today, full: full)
        passes = days.indices.map { StoryPen.moment(min(1, Double($0) / way)) }
    }
    /// How many days the star passes: up to today's, or around the whole ring back to the 1st.
    private static func way(count: Int, today: Int, full: Bool) -> Double { full ? Double(count) : max(0.5, Double(today)) }
    private var way: Double { Self.way(count: days.count, today: today, full: full) }
    private func angle(_ day: Double) -> Double { (day / Double(max(1, days.count)) * 2 - 0.5) * Double.pi }
    func place(_ day: Double, _ away: Double = Self.radius) -> CGPoint { CGPoint(x: cos(angle(day)) * away, y: sin(angle(day)) * away) }
    func pen(_ part: Double) -> CGPoint { place(part * way) }

    func draw(_ time: Double, at middle: CGPoint, scale: Double, in base: GraphicsContext) {
        let seen: Double = StoryEase.part(time, 0.1, 0.6)
        guard seen > 0, !days.isEmpty else { return }
        let flash: Double = StoryPen.flashing(time)
        var context = base
        context.translateBy(x: middle.x, y: middle.y)
        context.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
        let around = Path(ellipseIn: CGRect(x: -Self.radius, y: -Self.radius, width: Self.radius * 2, height: Self.radius * 2))
        context.stroke(around, with: .color(Color.white.opacity(0.13 * seen)), lineWidth: 1.2)
        if flash > 0 { StoryBrush.glow(context, 0, 0, 270, .pale, 0.42 * flash) }
        joined(time, flash: flash, in: context)
        for day in days.indices { place(day, time: time, seen: seen, flash: flash, in: context) }
        if full { running(time, in: context) }
        StoryPen.falling(time, from: self, in: context)
    }
    /// Gold from each day written down to the next, as far as the star has come.
    private func joined(_ time: Double, flash: Double, in context: GraphicsContext) {
        let reached: Double = StoryPen.written(time) * way
        var line = Path()
        for day in days.indices where days[day] && Double(day) < reached {
            let next: Int = day + 1
            guard next < days.count ? days[next] : full else { continue }
            line.move(to: place(Double(day)))
            line.addArc(center: .zero, radius: CGFloat(Self.radius), startAngle: .radians(angle(Double(day))), endAngle: .radians(angle(min(Double(next), reached))), clockwise: false)
        }
        context.stroke(line, with: .color(StoryTone.deep.color(0.1 + 0.08 * flash)), style: StoryBrush.round(17))
        context.stroke(line, with: .color(StoryTone.gold.color(0.36)), style: StoryBrush.round(6))
        context.stroke(line, with: .color(StoryTone.pale.color(0.95)), style: StoryBrush.round(2.4))
    }
    private func place(_ day: Int, time: Double, seen: Double, flash: Double, in context: GraphicsContext) {
        let at: CGPoint = place(Double(day))
        let x = Double(at.x), y = Double(at.y)
        if Self.named(day + 1, of: days.count) {
            let word = Text(String(day + 1)).font(.system(size: 11.5, weight: .semibold, design: .rounded)).foregroundStyle(StoryTone(190, 200, 255).color(0.85 * seen))
            context.draw(word, at: place(Double(day), Self.radius + 20))
        }
        let age: Double = time - passes[day]
        guard days[day], age > 0 else {
            // Still to come, not written down, or not reached yet.
            if day > today { StoryBrush.dot(context, x, y, 1.6, StoryTone(200, 208, 255), 0.4 * seen) }
            else { StoryBrush.dot(context, x, y, 2.6, StoryTone(200, 208, 255), 0.6 * seen) }
            return
        }
        let fresh: Double = max(0, 1 - age / 0.5)
        if fresh > 0 { StoryBrush.glow(context, x, y, 30, .pale, 0.85 * fresh) }
        let size: Double = 20 * StoryEase.back(min(1, age / 0.32)) * (1 + 0.35 * fresh + 0.4 * flash) * (1 + 0.07 * sin(time * 2.4 + Double(day) * 1.7))
        StoryBrush.star(context, x, y, size, turn: 9 * sin(time * 1.3 + Double(day)))
    }
    /// The days that carry their number: the 1st and every fifth.
    static func named(_ day: Int, of count: Int) -> Bool { day == 1 || (day % 5 == 0 && day < count) }
    /// Around a full month runs a light.
    private func running(_ time: Double, in context: GraphicsContext) {
        let since: Double = time - StoryPen.flash - 0.5
        guard since > 0 else { return }
        let head: Double = since * 0.2 * Double(days.count)
        for step in 0..<16 {
            let at: CGPoint = place(head - Double(step) * 0.22)
            StoryBrush.glow(context, Double(at.x), Double(at.y), 15 - 0.6 * Double(step), .white, 0.5 * (1 - Double(step) / 16) * min(1, since / 0.6))
        }
    }
}

// MARK: - 2 and 3. The months, or the days, as a town at night

struct StoryTown {
    struct Tower {
        /// Which month of the year, or day of the month.
        let number: Int
        let cents: Int
        /// How tall, compared with the tallest.
        let tall: Double
        let name: String
    }
    /// Where a tower stands, how wide and how high it is.
    struct Site {
        let x: Double
        let width: Double
        let height: Double
    }
    let towers: [Tower]
    /// Which is the biggest.
    let chosen: Int?
    /// Between one tower and the next.
    let step: Double
    /// How high the moon flies over each of them, compared with the tallest. Over the days of a month it follows the skyline
    /// and not every single tower.
    private let ridge: [Double]
    static let begins: Double = 0.55
    static let rise: Double = 0.62

    /// Only from the first month with spending, so the town of someone who began in autumn is not mostly empty ground.
    init(months: [Int], through last: Int, names: [String], letters: [String]) {
        let first: Int = min(months.firstIndex { $0 > 0 } ?? 0, max(0, last - 2))
        let end: Int = max(first, min(months.count, max(1, last)) - 1)
        let most: Int = max(1, months.max() ?? 1)
        let shown: ClosedRange<Int> = first...end
        let words: [String] = shown.count > 7 ? letters : names
        self.init(shown.map { index in
            Tower(number: index + 1, cents: months[index], tall: Double(max(0, months[index])) / Double(most), name: words.indices.contains(index) ? words[index] : "")
        })
    }
    /// The days of a month, up to the last one that has come.
    init(days: [Int], through last: Int) {
        let shown: [Int] = Array(days.prefix(max(1, last)))
        let most: Int = max(1, shown.max() ?? 1)
        self.init(shown.enumerated().map { index, cents in
            let day: Int = index + 1
            // Every fifth has its number where there is no room for all of them.
            return Tower(number: day, cents: cents, tall: Double(max(0, cents)) / Double(most), name: shown.count <= 12 || DayRing.named(day, of: shown.count + 1) ? String(day) : "")
        })
    }
    private init(_ towers: [Tower]) {
        self.towers = towers
        // The first of two that are alike.
        chosen = towers.indices.max { towers[$0].cents < towers[$1].cents || (towers[$0].cents == towers[$1].cents && $0 > $1) }
        step = min(0.42, 2.52 / Double(max(1, towers.count)))
        let reach: Double = towers.count > 12 ? 7 : 1
        ridge = towers.indices.map { here in
            towers.indices.map { there in
                let away: Double = Double(here - there) / reach
                return towers[there].tall * max(0, 1 - away * away)
            }.max() ?? 0
        }
    }
    /// When the last tower stands.
    var done: Double { Self.begins + step * Double(towers.count - 1) + Self.rise }
    /// What was spent by a moment, counted as the towers rise.
    func counted(_ time: Double) -> Int {
        var sum: Double = 0
        for (index, tower) in towers.enumerated() { sum += Double(tower.cents) * StoryEase.out(StoryEase.part(time, Self.begins + step * Double(index), 0.4)) }
        return Int(sum.rounded())
    }
    func site(_ index: Int, _ frame: StoryFrame) -> Site {
        let count = Double(towers.count)
        let apart: Double = min((frame.width - 48 * frame.k) / count, 66 * frame.k)
        let width: Double = min(46 * frame.k, apart * 0.745)
        let x: Double = frame.middle + (Double(index) - (count - 1) / 2) * apart
        let tall: Double = towers[index].tall
        return Site(x: x, width: width, height: tall > 0 ? max(20 * frame.k, frame.height * 0.3 * tall) : 0)
    }
    /// The moon flies over the towers as they rise under it.
    func over(_ time: Double, _ frame: StoryFrame) -> CGPoint {
        let last: Int = towers.count - 1
        let most: Double = frame.height * 0.3
        let along: Double = min(Double(last) + 0.001, max(-1.2, (time - Self.begins - 0.1) / step))
        let index: Int = Int(along.rounded(.down))
        let rest: Double = along - Double(index)
        func near(_ number: Int) -> Int { min(last, max(0, number)) }
        let here: Double = site(near(index), frame).x, next: Double = site(near(index + 1), frame).x
        let fromX: Double = index < 0 ? here - 60 * frame.k : here
        let soft: Double = rest * rest * (3 - 2 * rest)
        let height: Double = most * StoryEase.mix(ridge[near(index)], ridge[near(index + 1)], soft)
        let x: Double = StoryEase.mix(fromX, next, index < 0 ? StoryEase.out(rest) : rest)
        return CGPoint(x: x, y: frame.ground - height - (48 + 7 * sin(time * 5)) * frame.k)
    }

    /// `focus` is how far the biggest one stands out from the others, 0–1, and `snow` how much of it lies on the roofs.
    func draw(_ time: Double, focus: Double, snow: Double = 0, in context: GraphicsContext, frame: StoryFrame) {
        let k: Double = frame.k, ground: Double = frame.ground
        // The glow of the town on the horizon, and houses far behind.
        StoryBrush.glow(context, frame.middle, ground, frame.width * 0.78, StoryTone(255, 176, 120), 0.34 * StoryEase.part(time, 0, 0.9))
        for index in 0..<26 {
            let tall: Double = (26 + 74 * StoryEase.chance(index, 6.7)) * k * StoryEase.out(StoryEase.part(time, 0.1 + Double(index) * 0.012, 0.6))
            let x: Double = Double(index) * frame.width / 25 - 8
            context.fill(StoryBrush.box(x, ground - tall, 20 + 9 * StoryEase.chance(index, 2.2), tall, top: 3, bottom: 0), with: .color(StoryTone(40, 44, 122).color(0.55)))
        }
        for index in towers.indices where index != chosen { tower(index, time: time, focus: focus, snow: snow, in: context, frame: frame) }
        // In front of its neighbours, for it grows wider than there is room.
        if let chosen { tower(chosen, time: time, focus: focus, snow: snow, in: context, frame: frame) }
        Self.earth(StoryTone(22, 26, 84), StoryTone(6, 8, 38), edge: StoryTone(255, 206, 150), in: context, frame: frame, from: ground)
        for index in towers.indices {
            let seen: Double = StoryEase.part(time, Self.begins + step * Double(index), 0.3)
            guard seen > 0 else { continue }
            let mine: Bool = index == chosen && focus > 0.5
            // The biggest day is named even where its number has no place, which its neighbours then leave to it.
            if !mine, focus > 0.5, towers.count > 12, let chosen, abs(index - chosen) < 3 { continue }
            let name: String = mine && towers[index].name.isEmpty ? String(towers[index].number) : towers[index].name
            guard !name.isEmpty else { continue }
            let tone: StoryTone = mine ? .gold : StoryTone(190, 200, 255)
            let word = Text(name).font(.system(size: CGFloat(11.5 * k), weight: .semibold)).foregroundStyle(tone.color(seen * (mine ? 1 : 0.85 - 0.4 * focus)))
            context.draw(word, at: CGPoint(x: site(index, frame).x, y: ground + 15 * k))
        }
    }
    private func tower(_ index: Int, time: Double, focus: Double, snow: Double, in context: GraphicsContext, frame: StoryFrame) {
        let k: Double = frame.k, ground: Double = frame.ground
        let site: Site = self.site(index, frame)
        let begins: Double = Self.begins + step * Double(index)
        guard site.height > 0 else {
            // One without spending is a small light on the ground.
            StoryBrush.dot(context, site.x, ground - 5 * k, 2.4 * k, .white, 0.3 * StoryEase.part(time, begins, 0.4) * (1 - 0.6 * focus))
            return
        }
        let part: Double = StoryEase.part(time, begins, Self.rise)
        guard part > 0 else { return }
        let up: Double = part >= 1 ? 1 : 1 - exp(-6.2 * part) * cos(part * 9)
        let mine: Bool = index == chosen
        let dim: Double = mine ? 0 : focus, lit: Double = mine ? focus : 0
        let width: Double = site.width * (1 + lit * min(1.3, 12.1 * k / site.width))
        let height: Double = site.height * up * (1 + 0.05 * lit)
        let x: Double = site.x - width / 2, y: Double = ground - height
        if lit > 0 { StoryBrush.glow(context, site.x, y + height * 0.4, 130 * k, .deep, 0.5 * lit) }
        let above: StoryTone = Self.warmed(StoryTone(126, 148, 255), .gold, lit).mixed(StoryTone(58, 60, 140), dim * 0.8)
        let below: StoryTone = Self.warmed(StoryTone(48, 60, 172), .deep, lit).mixed(StoryTone(40, 42, 116), dim * 0.8)
        context.fill(StoryBrush.box(x, y, width, height + 1, top: min(9 * k, width * 0.36), bottom: 0), with: StoryBrush.fade(above, below, from: y, to: ground))
        windows(index, at: site.x, width: width, height: height, time: time - begins, dim: dim, lit: lit, in: context, frame: frame)
        guard snow > 0 else { return }
        // It lies a little over the edges.
        let deep: Double = min(6.5 * k, width * 0.42) * snow * StoryEase.part(time - begins, 0.5, 0.8)
        context.fill(StoryBrush.box(x - 1.2 * k, y - deep * 0.55, width + 2.4 * k, deep, top: deep * 0.6, bottom: deep * 0.45), with: .color(StoryTone(236, 243, 255).color(0.96 - 0.35 * dim)))
    }
    /// From blue to gold by way of light: straight across, the two make grey.
    private static func warmed(_ cold: StoryTone, _ warm: StoryTone, _ part: Double) -> StoryTone {
        let light = StoryTone(255, 240, 214)
        return part < 0.4 ? cold.mixed(light, part / 0.4) : light.mixed(warm, (part - 0.4) / 0.6)
    }
    /// Its windows light up from below.
    private func windows(_ index: Int, at middle: Double, width: Double, height: Double, time: Double, dim: Double, lit: Double, in context: GraphicsContext, frame: StoryFrame) {
        // A day's tower is so narrow that it has one small window above the other.
        let k: Double = frame.k, narrow: Bool = width < 13 * k
        let size: Double = narrow ? width * 0.38 : 5 * k, storey: Double = size * 2.4
        let rows: Int = Int((height - 8 * k - size) / storey)
        guard rows > 0 else { return }
        let columns: Int = narrow ? 1 : max(2, Int(width / (11.5 * k)))
        let apart: Double = width / (Double(columns) + 0.38)
        let reached: Double = StoryEase.part(time, 0.3, 0.9) * Double(rows + 2)
        let warm: StoryTone = StoryTone(255, 226, 140).mixed(StoryTone(255, 255, 246), lit)
        for row in 0..<rows {
            let seen: Double = min(1, max(0, reached - Double(row))) * (1 - dim * 0.75)
            guard seen > 0 else { break }
            for column in 0..<columns {
                let number: Int = index * 160 + row * 4 + column
                let on: Bool = lit > 0.5 || StoryEase.chance(number, 4.3) < 0.66
                let flicker: Double = 0.82 + 0.18 * sin(time * (0.6 + StoryEase.chance(number, 1.9)) + Double(number))
                let x: Double = middle + (Double(column) - Double(columns - 1) / 2) * apart - size / 2
                let window: Path = StoryBrush.box(x, frame.ground - 8 * k - size - storey * Double(row), size, size * 1.3, size * 0.28)
                context.fill(window, with: .color(on ? warm.color(seen * flicker) : StoryTone(20, 28, 104).color(seen * 0.5)))
            }
        }
    }
    /// The ground, on which the words stand.
    static func earth(_ top: StoryTone, _ bottom: StoryTone, edge: StoryTone, in context: GraphicsContext, frame: StoryFrame, from ground: Double) {
        let soil = Gradient(stops: [Gradient.Stop(color: top.color(), location: 0), Gradient.Stop(color: top.mixed(bottom, 0.62).color(), location: 0.3),
                                    Gradient.Stop(color: bottom.color(), location: 1)])
        context.fill(Path(CGRect(x: -frame.width, y: ground, width: frame.width * 3, height: frame.height * 1.1 - ground)),
                     with: .linearGradient(soil, startPoint: CGPoint(x: 0, y: ground), endPoint: CGPoint(x: 0, y: frame.height)))
        context.fill(Path(CGRect(x: -frame.width, y: ground, width: frame.width * 3, height: 1)), with: .color(edge.color(0.28)))
    }
}

// MARK: - 4. What it was spent on: planets

struct StoryPlanet {
    let tone: StoryTone
    let symbol: String
    let share: Double

    /// When the largest one comes forward.
    static let chosen: Double = 2.3

    /// Where they are at a moment. The first is the largest and comes to the front.
    static func draw(_ planets: [StoryPlanet], time: Double, front: Bool, in context: GraphicsContext, frame: StoryFrame) {
        let k: Double = frame.k
        let middleX: Double = frame.middle, middleY: Double = frame.height * 0.37
        let out: Double = StoryEase.back(StoryEase.part(time, 0.25, 0.9))
        let near: Double = StoryEase.both(StoryEase.part(time, chosen, 0.95))
        if !front {
            // The way they go around. It rises with them as the largest one comes forward.
            var way = context
            way.translateBy(x: CGFloat(middleX), y: CGFloat(middleY - 34 * k * near))
            way.rotate(by: .radians(-0.13))
            let orbit = CGRect(x: -158 * k * out, y: -50 * k * out, width: 316 * k * out, height: 100 * k * out)
            way.stroke(Path(ellipseIn: orbit), with: .color(StoryTone(190, 170, 255).color(0.2 * StoryEase.part(time, 0.3, 0.8))), lineWidth: 1.2)
        }
        let turned: Double = -5.6 * pow(1 - StoryEase.part(time, 0.2, 2.5), 2.2) + max(0, time - 2.7) * 0.16
        var seen: [(depth: Double, draw: (GraphicsContext) -> Void)] = []
        for (index, planet) in planets.enumerated() {
            let angle: Double = Double.pi / 2 + Double(index) * 2 * Double.pi / Double(planets.count) + turned
            let aside: Double = cos(angle) * 158 * k * out, down: Double = sin(angle) * 50 * k * out
            let depth: Double = sin(angle)
            let x: Double = middleX + aside * 0.9916 + down * 0.1296
            let y: Double = middleY - aside * 0.1296 + down * 0.9916
            let radius: Double = (19 + 26 * planet.share.squareRoot()) * k * (0.82 + 0.2 * depth) * min(1.2, max(0, out))
            if index == 0 {
                let large: Double = StoryEase.mix(radius, 58 * k, StoryEase.back(near))
                let ring: Double = StoryEase.part(time, 3.1, 1.1)
                let at = CGPoint(x: StoryEase.mix(x, middleX, near), y: StoryEase.mix(y, frame.height * 0.5, near))
                seen.append((depth: near > 0 ? 2 : depth, draw: { planet.draw(at: at, radius: large, ring: ring, k: k, in: $0) }))
            } else {
                let at = CGPoint(x: x, y: y - 34 * k * near)
                let faint: Double = 1 - 0.25 * near
                seen.append((depth: depth, draw: { base in
                    var pale = base
                    pale.opacity = faint
                    planet.draw(at: at, radius: radius * (1 - 0.1 * near), ring: 0, k: k, in: pale)
                }))
            }
        }
        for item in seen.sorted(by: { $0.depth < $1.depth }) where (item.depth >= 0) == front { item.draw(context) }
    }
    private func draw(at place: CGPoint, radius: Double, ring: Double, k: Double, in context: GraphicsContext) {
        guard radius > 1 else { return }
        let x = Double(place.x), y = Double(place.y)
        StoryBrush.glow(context, x, y, radius * 1.9, tone, 0.28)
        let ball = Path(ellipseIn: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
        let light = Gradient(stops: [Gradient.Stop(color: tone.mixed(.white, 0.62).color(), location: 0), Gradient.Stop(color: tone.mixed(.white, 0.1).color(), location: 0.42),
                                     Gradient.Stop(color: tone.mixed(StoryTone(14, 10, 60), 0.48).color(), location: 1)])
        context.fill(ball, with: .radialGradient(light, center: CGPoint(x: x - radius * 0.38, y: y - radius * 0.42), startRadius: 0, endRadius: CGFloat(radius * 1.7)))
        // Soft bands across it.
        var bands = context
        bands.clip(to: ball)
        bands.translateBy(x: place.x, y: place.y)
        bands.rotate(by: .radians(-0.32))
        StoryBrush.oval(bands, 0, -0.46 * radius, radius * 1.15, radius * 0.16, .white, 0.13)
        StoryBrush.oval(bands, 0, 0.1 * radius, radius * 1.15, radius * 0.11, .white, 0.1)
        StoryBrush.oval(bands, 0, 0.5 * radius, radius * 1.15, radius * 0.2, .white, 0.12)
        var sign = context
        sign.translateBy(x: place.x, y: place.y)
        sign.scaleBy(x: CGFloat(radius / 60), y: CGFloat(radius / 60))
        sign.draw(Text(Image(systemName: symbol)).font(.system(size: 52, weight: .semibold)).foregroundStyle(Color.white), at: .zero)
        guard ring > 0 else { return }
        // Its share of the whole, as a ring with a star at its tip.
        let away: Double = radius + 17 * k
        context.stroke(Path(ellipseIn: CGRect(x: x - away, y: y - away, width: away * 2, height: away * 2)), with: .color(Color.white.opacity(0.18 * ring)), lineWidth: CGFloat(7 * k))
        let end: Double = 2 * Double.pi * min(1, share) * StoryEase.out(ring) - Double.pi / 2
        var arc = Path()
        arc.addArc(center: place, radius: CGFloat(away), startAngle: .radians(-Double.pi / 2), endAngle: .radians(end), clockwise: false)
        context.stroke(arc, with: .color(StoryTone.gold.color()), style: StoryBrush.round(7 * k))
        StoryBrush.star(context, x + cos(end) * away, y + sin(end) * away, 24 * k)
    }
}

// MARK: - 5. The favourite place

enum StoryShop {
    /// When the moon is at its door, and when the first light goes on.
    static let arrives: Double = 1.96
    static let lights: Double = 1.35
    static let most = 22

    static func draw(_ time: Double, name: String, visits: Int, in context: GraphicsContext, frame: StoryFrame) {
        let k: Double = frame.k, ground: Double = frame.ground, w: Double = frame.width
        var hills = Path()
        hills.move(to: CGPoint(x: 0, y: ground))
        hills.addCurve(to: CGPoint(x: w * 0.46, y: ground - 22 * k), control1: CGPoint(x: w * 0.1, y: ground - 74 * k), control2: CGPoint(x: w * 0.3, y: ground - 84 * k))
        hills.addCurve(to: CGPoint(x: w, y: ground - 34 * k), control1: CGPoint(x: w * 0.6, y: ground - 92 * k), control2: CGPoint(x: w * 0.9, y: ground - 96 * k))
        // On past the edge of the page, for when the view glides sideways.
        hills.addQuadCurve(to: CGPoint(x: w * 1.3, y: ground + 1), control: CGPoint(x: w * 1.1, y: ground - 2 * k))
        hills.addLine(to: CGPoint(x: 0, y: ground + 1))
        context.fill(hills, with: .color(StoryTone(16, 58, 98).color(0.8)))
        StoryTown.earth(StoryTone(18, 48, 86), StoryTone(5, 14, 42), edge: StoryTone(150, 210, 230), in: context, frame: frame, from: ground)

        let on: Double = StoryEase.part(time, 0.75, 0.25), up: Double = StoryEase.back(StoryEase.part(time, 0.15, 0.6))
        guard up > 0 else { return }
        var house = context
        house.translateBy(x: CGFloat(w * 0.6), y: CGFloat(ground))
        house.scaleBy(x: CGFloat(k * (0.9 + 0.1 * up)), y: CGFloat(k * up))
        var pavement = house
        pavement.scaleBy(x: 1, y: 0.16)
        StoryBrush.glow(pavement, -4, 40, 168, StoryTone(255, 214, 130), 0.75 * on)
        front(on, in: house)
        awning(in: house)
        sign(name, on: on, in: house)
        garland(time, visits: visits, in: house)
    }
    /// The wall, the window and the door, warm inside once the light is on.
    private static func front(_ on: Double, in house: GraphicsContext) {
        house.fill(StoryBrush.box(-101, -150, 202, 16, 7), with: .color(StoryTone(42, 56, 144).color()))
        house.fill(StoryBrush.box(-94, -138, 188, 138, top: 6, bottom: 0), with: StoryBrush.fade(StoryTone(92, 116, 216), StoryTone(59, 77, 176), from: -138, to: 0))
        let warm: GraphicsContext.Shading = StoryBrush.fade(StoryTone(44, 58, 140).mixed(StoryTone(255, 236, 168), on), StoryTone(36, 48, 124).mixed(StoryTone(255, 190, 92), on), from: -80, to: 0)
        let frame: Color = StoryTone(238, 241, 255).color()
        house.fill(StoryBrush.box(-82, -80, 100, 62, 9), with: .color(frame))
        house.fill(StoryBrush.box(-77, -75, 90, 52, 6), with: warm)
        house.fill(StoryBrush.box(31, -84, 50, 84, top: 10, bottom: 0), with: .color(frame))
        house.fill(StoryBrush.box(36, -79, 40, 79, top: 7, bottom: 0), with: warm)
        StoryBrush.dot(house, 42, -38, 3, StoryTone(244, 182, 58))
        var shelf = house
        shelf.opacity = 0.35 + 0.65 * on
        shelf.fill(StoryBrush.box(-77, -38, 90, 4, 2), with: .color(StoryTone(181, 101, 46).color()))
        let things: [(x: Double, wide: Double, high: Double, tone: StoryTone)] = [
            (-68, 13, 20, StoryTone(255, 143, 122)), (-50, 11, 14, StoryTone(127, 214, 180)), (-33, 14, 24, StoryTone(143, 169, 255)), (-13, 12, 17, StoryTone(255, 201, 92)),
        ]
        for thing in things { shelf.fill(StoryBrush.box(thing.x, -38 - thing.high, thing.wide, thing.high, 3), with: .color(thing.tone.color())) }
        // Light on the glass.
        var glass = Path()
        glass.addLines([CGPoint(x: -60, y: -75), CGPoint(x: -44, y: -75), CGPoint(x: -70, y: -23), CGPoint(x: -77, y: -23), CGPoint(x: -77, y: -42)])
        glass.closeSubpath()
        house.fill(glass, with: .color(Color.white.opacity(0.3)))
    }
    private static func awning(in house: GraphicsContext) {
        let wide: Double = 25.5
        for index in 0..<8 {
            let left: Double = -102 + Double(index) * wide
            var stripe = Path()
            stripe.move(to: CGPoint(x: left * 0.9, y: -126))
            stripe.addLine(to: CGPoint(x: (left + wide) * 0.9, y: -126))
            stripe.addLine(to: CGPoint(x: left + wide, y: -96))
            stripe.addArc(center: CGPoint(x: left + wide / 2, y: -96), radius: CGFloat(wide / 2), startAngle: .degrees(0), endAngle: .degrees(180), clockwise: false)
            stripe.closeSubpath()
            house.fill(stripe, with: .color((index % 2 == 1 ? StoryTone(255, 244, 214) : StoryTone(255, 200, 61)).color()))
        }
        house.fill(Path(CGRect(x: -102, y: -99, width: 204, height: 3)), with: .color(StoryTone(60, 40, 0).color(0.1)))
    }
    private static func sign(_ name: String, on: Double, in house: GraphicsContext) {
        let board: Path = StoryBrush.box(-74, -186, 148, 38, 12)
        house.fill(board, with: .color(StoryTone(23, 35, 122).color()))
        house.stroke(board, with: .color(StoryTone.gold.color(0.3 + 0.7 * on)), lineWidth: 2.5)
        let tone: StoryTone = StoryTone(140, 150, 220).mixed(StoryTone(255, 246, 214), on)
        let word: GraphicsContext.ResolvedText = house.resolve(Text(name).font(.system(size: 19, weight: .heavy)).foregroundStyle(tone.color()))
        let wide: Double = Double(word.measure(in: CGSize(width: 2_000, height: 60)).width)
        let fit: Double = wide > 128 ? max(0.5, 128 / wide) : 1
        var small = house
        small.clip(to: board)
        small.translateBy(x: 0, y: -167)
        small.scaleBy(x: CGFloat(fit), y: CGFloat(fit))
        small.draw(word, at: .zero)
    }
    /// A light for each visit, on a line from corner to corner.
    private static func garland(_ time: Double, visits: Int, in house: GraphicsContext) {
        func hang(_ part: Double) -> CGPoint { CGPoint(x: StoryEase.mix(-128, 128, part), y: -240 + 104 * part * (1 - part)) }
        var line = Path()
        line.addLines((0...40).map { hang(Double($0) / 40) })
        house.stroke(line, with: .color(StoryTone(255, 236, 180).color(0.55)), lineWidth: 1.4)
        let count: Int = min(max(1, visits), most)
        for index in 0..<count {
            let grown: Double = StoryEase.back(StoryEase.part(time, lights + Double(index) * 1.5 / Double(count), 0.28))
            let at: CGPoint = hang((Double(index) + 0.5) / Double(count))
            StoryBrush.star(house, Double(at.x), Double(at.y) + 8, 19 * grown, turn: 8 * sin(time * 2 + Double(index)), opacity: grown)
        }
    }
}

// MARK: - 6. The biggest buy: a comet that turns out to be a present

enum StoryComet {
    static let falls: Double = 0.35
    static let seconds: Double = 0.95
    static var lands: Double { falls + seconds }
    static var opens: Double { lands + 0.75 }

    static func draw(_ time: Double, in context: GraphicsContext, frame: StoryFrame) {
        let k: Double = frame.k, ground: Double = frame.ground, w: Double = frame.width
        let x: Double = w * 0.56, y: Double = ground - 44 * k
        var hill = Path()
        hill.move(to: CGPoint(x: 0, y: ground + 1))
        hill.addCurve(to: CGPoint(x: w * 0.5, y: ground - 8 * k), control1: CGPoint(x: w * 0.2, y: ground - 40 * k), control2: CGPoint(x: w * 0.34, y: ground - 34 * k))
        hill.addCurve(to: CGPoint(x: w, y: ground - 22 * k), control1: CGPoint(x: w * 0.7, y: ground - 60 * k), control2: CGPoint(x: w * 0.9, y: ground - 52 * k))
        hill.addQuadCurve(to: CGPoint(x: w * 1.3, y: ground + 1), control: CGPoint(x: w * 1.1, y: ground))
        context.fill(hill, with: .color(StoryTone(96, 32, 88).color(0.7)))
        StoryTown.earth(StoryTone(74, 24, 78), StoryTone(18, 8, 40), edge: StoryTone(255, 190, 170), in: context, frame: frame, from: ground)

        fall((time - falls) / seconds, to: CGPoint(x: x, y: y), turn: time * 700, in: context, frame: frame)
        let age: Double = time - lands
        guard age > 0 else { return }
        let flash: Double = max(0, 1 - age / 0.4)
        StoryBrush.glow(context, x, y, 330 * k * (1.1 - 0.4 * flash), StoryTone(255, 244, 200), 0.95 * flash)
        for delay in [0.0, 0.12] {
            let part: Double = StoryEase.part(age, delay, 0.7)
            guard part > 0, part < 1 else { continue }
            let wide: Double = 230 * k * StoryEase.out(part), high: Double = 40 * k * StoryEase.out(part)
            context.stroke(Path(ellipseIn: CGRect(x: x - wide, y: ground - 2 - high, width: wide * 2, height: high * 2)), with: .color(StoryTone.pale.color(0.7 * (1 - part))), lineWidth: CGFloat(5 * (1 - part) + 1))
        }
        if age < 1.7 { burst(age, from: CGPoint(x: x, y: y), in: context, frame: frame) }
        present(age, at: CGPoint(x: x, y: ground), sway: sin(time * 1.7) * 1.2, k: k, in: context)
    }
    /// It falls faster and faster, and its tail follows the way it came.
    private static func fall(_ part: Double, to end: CGPoint, turn: Double, in context: GraphicsContext, frame: StoryFrame) {
        guard part > 0, part < 1.25 else { return }
        let k: Double = frame.k
        func at(_ q: Double) -> CGPoint {
            let quick: Double = q * q * (0.4 + 0.6 * q)
            return CGPoint(x: StoryEase.mix(frame.width * 1.12, Double(end.x), q * 0.35 + quick * 0.65), y: StoryEase.mix(-frame.height * 0.06, Double(end.y), quick))
        }
        let gone: Double = part > 1 ? 1 - (part - 1) * 4 : 1
        for index in stride(from: 46, to: 0, by: -1) {
            let q: Double = part - Double(index) * 0.012
            guard q >= 0, q <= 1 else { continue }
            let place: CGPoint = at(q)
            let strong: Double = 1 - Double(index) / 46
            StoryBrush.glow(context, Double(place.x), Double(place.y), (10 + 30 * strong) * k, index % 2 == 0 ? StoryTone(255, 160, 120) : .gold, 0.34 * strong * gone)
        }
        guard part < 1 else { return }
        let head: CGPoint = at(part)
        StoryBrush.glow(context, Double(head.x), Double(head.y), 64 * k, .pale, 0.9)
        StoryBrush.star(context, Double(head.x), Double(head.y), 42 * k, turn: turn)
    }
    private static func burst(_ age: Double, from: CGPoint, in context: GraphicsContext, frame: StoryFrame) {
        let k: Double = frame.k
        let left: Double = min(1, (1.7 - age) / 0.6)
        for index in 0..<30 {
            let aim: Double = (StoryEase.chance(index, 1) - 0.5) * 2.4
            let speed: Double = (190 + 240 * StoryEase.chance(index, 2.3)) * k
            let x: Double = Double(from.x) + sin(aim) * speed * age
            let y: Double = Double(from.y) - cos(aim) * speed * age + 330 * k * age * age
            guard y <= frame.ground else { continue }
            if index % 3 == 0 { StoryBrush.dot(context, x, y, 2.6 * k, .deep, left) }
            else { StoryBrush.star(context, x, y, (9 + 11 * StoryEase.chance(index, 4.7)) * k, turn: age * (index % 2 == 0 ? 260 : -220), opacity: left) }
        }
    }
    private static func present(_ age: Double, at place: CGPoint, sway: Double, k: Double, in base: GraphicsContext) {
        guard age > 0.06 else { return }
        let size: Double = min(1.3, max(0, 1 - exp(-7 * (age - 0.06)) * cos((age - 0.06) * 15)))
        let lid: Double = StoryEase.out(StoryEase.part(age, 0.75, 0.5))
        var box = base
        box.translateBy(x: place.x, y: place.y)
        box.scaleBy(x: CGFloat(k * size), y: CGFloat(k * size))
        box.rotate(by: .degrees(sway))
        StoryBrush.glow(box, 0, -56, 128, .gold, 0.55)
        if lid > 0 {
            // Light out of the open box.
            var beam = Path()
            beam.addLines([CGPoint(x: -46, y: -76), CGPoint(x: 46, y: -76), CGPoint(x: 96, y: -250), CGPoint(x: -96, y: -250)])
            beam.closeSubpath()
            let light = Gradient(colors: [StoryTone.pale.color(0.85 * lid), StoryTone.pale.color(0)])
            box.fill(beam, with: .linearGradient(light, startPoint: CGPoint(x: 0, y: -78), endPoint: CGPoint(x: 0, y: -250)))
        }
        box.fill(StoryBrush.box(-52, -78, 104, 78, top: 4, bottom: 13), with: StoryBrush.fade(StoryTone(255, 143, 133), StoryTone(232, 80, 106), from: -78, to: 0))
        box.fill(Path(CGRect(x: -10, y: -78, width: 20, height: 78)), with: .color(StoryTone(255, 212, 94).color()))
        box.fill(Path(CGRect(x: -52, y: -78, width: 104, height: 7)), with: .color(Color.black.opacity(0.1)))
        var top = box
        top.translateBy(x: -60, y: -80)
        top.rotate(by: .radians(-0.62 * lid))
        top.translateBy(x: 60, y: CGFloat(-6 * lid))
        top.fill(StoryBrush.box(-60, -24, 120, 26, 8), with: StoryBrush.fade(StoryTone(255, 167, 156), StoryTone(244, 105, 122), from: -26, to: 0))
        top.fill(Path(CGRect(x: -11, y: -24, width: 22, height: 26)), with: .color(StoryTone(255, 224, 138).color()))
        for side in [-1.0, 1.0] {
            var bow = Path()
            bow.move(to: CGPoint(x: 0, y: -24))
            bow.addCurve(to: CGPoint(x: side * 40, y: -34), control1: CGPoint(x: side * 14, y: -58), control2: CGPoint(x: side * 50, y: -56))
            bow.addCurve(to: CGPoint(x: 0, y: -24), control1: CGPoint(x: side * 34, y: -22), control2: CGPoint(x: side * 12, y: -22))
            top.fill(bow, with: .color((side < 0 ? StoryTone(255, 212, 94) : StoryTone(255, 223, 133)).color()))
        }
        top.fill(StoryBrush.box(-8, -34, 16, 14, 6), with: .color(StoryTone(244, 182, 58).color()))
    }
}

// MARK: - 7. Days without spending: lanterns over still water

enum StoryLake {
    static let begins: Double = 0.5
    static let seconds: Double = 2.6
    /// No more than there is room for.
    static let most = 34

    static func draw(_ time: Double, days: Int, moon: Double, in context: GraphicsContext, frame: StoryFrame) {
        let k: Double = frame.k, w: Double = frame.width, line: Double = frame.height * 0.52
        var hills = Path()
        hills.move(to: CGPoint(x: 0, y: line))
        hills.addCurve(to: CGPoint(x: w * 0.4, y: line - 8 * k), control1: CGPoint(x: w * 0.12, y: line - 46 * k), control2: CGPoint(x: w * 0.24, y: line - 40 * k))
        hills.addLine(to: CGPoint(x: w * 0.62, y: line - 5 * k))
        hills.addCurve(to: CGPoint(x: w, y: line - 34 * k), control1: CGPoint(x: w * 0.76, y: line - 44 * k), control2: CGPoint(x: w * 0.9, y: line - 58 * k))
        hills.addQuadCurve(to: CGPoint(x: w * 1.3, y: line + 1), control: CGPoint(x: w * 1.1, y: line - 8 * k))
        hills.addLine(to: CGPoint(x: 0, y: line + 1))
        context.fill(hills, with: .color(StoryTone(12, 52, 96).color(0.9)))
        let water = Gradient(stops: [Gradient.Stop(color: StoryTone(44, 104, 140).color(), location: 0), Gradient.Stop(color: StoryTone(18, 66, 112).color(), location: 0.18),
                                     Gradient.Stop(color: StoryTone(8, 34, 78).color(), location: 0.5), Gradient.Stop(color: StoryTone(4, 14, 46).color(), location: 1)])
        context.fill(Path(CGRect(x: -w, y: line, width: w * 3, height: frame.height * 1.1 - line)),
                     with: .linearGradient(water, startPoint: CGPoint(x: 0, y: line), endPoint: CGPoint(x: 0, y: frame.height)))
        shine(time, at: moon, from: line, in: context, frame: frame)
        let count: Int = min(days, most)
        for index in 0..<max(0, count) {
            let age: Double = time - begins - Double(index) * seconds / Double(count)
            if age > 0 { lantern(index, age: age, time: time, line: line, in: context, frame: frame) }
        }
    }
    /// The moon's light on the water, in strips that wander.
    private static func shine(_ time: Double, at moon: Double, from line: Double, in context: GraphicsContext, frame: StoryFrame) {
        let k: Double = frame.k
        for index in 0..<26 {
            let row = Double(index)
            let y: Double = line + (5 + row * row * 0.24 + row * 3.1) * k
            guard y < frame.height * 0.7 else { break }
            let wide: Double = (62 - row * 0.9 + 16 * sin(time * 1.5 + row * 1.9)) * k * (1 - row / 40)
            let x: Double = moon + sin(time * 0.9 + row * 1.3) * (3 + row * 0.55) * k
            let light: Double = 0.5 * (1 - (y - line) / (frame.height * 0.19)) * StoryEase.part(time, 0.2, 0.9)
            StoryBrush.oval(context, x, y, max(1, wide), (1.5 + row * 0.09) * k, StoryTone(255, 226, 140), light)
        }
    }
    private static func lantern(_ index: Int, age: Double, time: Double, line: Double, in context: GraphicsContext, frame: StoryFrame) {
        let k: Double = frame.k
        let near: Double = 0.4 + 0.6 * StoryEase.chance(index, 3.7)
        let from: Double = line + StoryEase.mix(6, 92, (near - 0.4) / 0.6) * k
        let risen: Double = ((13 + 17 * near) * age + 3.4 * age * age * near) * k
        let x: Double = (StoryEase.chance(index, 1) * 0.94 + 0.03) * frame.width + sin(time * 0.7 + Double(index) * 2.1) * 9 * near * k
        let y: Double = from - risen
        let size: Double = 21 * near * k * StoryEase.back(min(1, age / 0.5))
        let light: Double = min(1, age / 0.4) * min(1, max(0, (y + 30) / (frame.height * 0.16)))
        guard light > 0 else { return }
        let below: Double = from + risen * 0.55
        if y < line, below < frame.height * 0.69 {
            // Seen again in the water, as a few short strokes of light.
            for stroke in 0..<4 {
                let row = Double(stroke)
                StoryBrush.oval(context, x + sin(time * 2 + Double(index) + row * 1.7) * 2.2 * k, below + row * 4.4 * k, size * (0.34 - 0.05 * row), 1.1 * k, StoryTone(255, 184, 104), (0.3 - 0.06 * row) * light)
            }
        }
        StoryBrush.glow(context, x, y, size * 2.1, StoryTone(255, 170, 80), 0.42 * light)
        var paper = context
        paper.opacity = light
        paper.translateBy(x: CGFloat(x), y: CGFloat(y))
        paper.rotate(by: .radians(sin(time + Double(index)) * 0.07))
        paper.scaleBy(x: CGFloat(size / 24), y: CGFloat(size / 24))
        paper.fill(shape, with: .linearGradient(Gradient(colors: [StoryTone(255, 154, 77).color(), StoryTone(255, 196, 107).color(), StoryTone(255, 241, 176).color()]),
                                                startPoint: CGPoint(x: 0, y: -14), endPoint: CGPoint(x: 0, y: 14)))
        StoryBrush.oval(paper, 0, 13, 8.5, 1.8, StoryTone(201, 106, 43))
    }
    private static let shape: Path = {
        var path = Path()
        path.move(to: CGPoint(x: -8, y: -13))
        path.addQuadCurve(to: CGPoint(x: 8, y: -13), control: CGPoint(x: 0, y: -17))
        path.addCurve(to: CGPoint(x: 8.5, y: 13), control1: CGPoint(x: 12, y: -6), control2: CGPoint(x: 11, y: 6))
        path.addLine(to: CGPoint(x: -8.5, y: 13))
        path.addCurve(to: CGPoint(x: -8, y: -13), control1: CGPoint(x: -11, y: 6), control2: CGPoint(x: -12, y: -6))
        path.closeSubpath()
        return path
    }()
}

// MARK: - 8. The days written down: a galaxy

enum StoryGalaxy {
    static let begins: Double = 0.45
    static let seconds: Double = 2.5

    /// One place for each day of the year, from New Year's Day in the middle outwards. `days` says which are written down.
    static func draw(_ time: Double, days: [Bool], today: Int, in base: GraphicsContext, frame: StoryFrame) {
        let k: Double = frame.k
        let x: Double = frame.middle, y: Double = frame.height * 0.385
        StoryBrush.glow(base, x, y, 230 * k, StoryTone(96, 110, 255), 0.3 * StoryEase.part(time, 0, 1))
        var sky = base
        sky.translateBy(x: CGFloat(x), y: CGFloat(y))
        sky.rotate(by: .radians(-0.24))
        sky.scaleBy(x: 1, y: 0.86)
        let count: Double = Double(max(1, days.count)), seen: Double = StoryEase.part(time, 0, 0.7)
        let gold: GraphicsContext.ResolvedImage = base.resolve(StarPicture.small)
        for (day, written) in days.enumerated() {
            let away: Double = (60.0 * 60 + (178.0 * 178 - 60 * 60) * (Double(day) + 0.5) / count).squareRoot() * k
            let angle: Double = Double(day) * 2.399_963 + time * 0.05
            let px: Double = cos(angle) * away, py: Double = sin(angle) * away
            let age: Double = time - begins - seconds * Double(day) / count
            guard written, age > 0 else {
                StoryBrush.dot(sky, px, py, 1.15 * k, StoryTone(200, 208, 255), (day > today ? 0.13 : 0.3) * seen)
                continue
            }
            let fresh: Double = max(0, 1 - age / 0.5)
            if fresh > 0 { StoryBrush.glow(sky, px, py, 15 * k, .pale, 0.8 * fresh) }
            let size: Double = (10.5 + 3 * StoryEase.chance(day, 2.1)) * k * StoryEase.back(min(1, age / 0.32)) * (1 + 0.7 * fresh)
            var one = sky
            one.opacity = 0.82 + 0.18 * sin(time * 2 + Double(day))
            // As tall as it is wide, although the sky it lies in is seen from the side.
            let tall: Double = size / 0.86
            one.draw(gold, in: CGRect(x: px - size / 2, y: py - tall / 2, width: size, height: tall))
        }
    }
    /// How many of the days written down are out by a moment.
    static func lit(_ days: [Bool], _ time: Double) -> Int {
        let passed: Double = StoryEase.part(time, begins, seconds) * Double(days.count)
        return days.prefix(Int(passed.rounded(.up))).filter { $0 }.count
    }
}

/// The gold star as a picture, for where hundreds of them twinkle at once: painting each one anew sixty times a second
/// would keep the phone busy.
private enum StarPicture {
    static let small: Image = {
        let side: CGFloat = 17
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3
        format.opaque = false
        let picture = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { page in
            let context: CGContext = page.cgContext
            context.translateBy(x: side / 2, y: side / 2)
            context.scaleBy(x: side / 113, y: side / 113)
            context.translateBy(x: -50, y: -56.5)
            let star: CGPath = StarShape.drawing.cgPath
            context.saveGState()
            context.addPath(star)
            context.clip()
            let tones: [CGColor] = [StarGold.pale, StarGold.middle, StarGold.deep].map { UIColor($0).cgColor }
            if let light = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: tones as CFArray, locations: [0, 0.45, 1]) {
                context.drawLinearGradient(light, start: CGPoint(x: 45, y: 0), end: CGPoint(x: 55, y: 113), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            }
            context.restoreGState()
            context.addPath(star)
            context.setStrokeColor(UIColor(StarGold.edge).cgColor)
            context.setLineWidth(2.4)
            context.strokePath()
        }
        return Image(uiImage: picture)
    }()
}

// MARK: - 9. The end

/// Fireworks at the end. They open in the free sky only: under the title and the cross, above the words, and in a month's
/// story in the corners that the numbers of its days leave free.
enum StoryFireworks {
    /// When a firework goes off: close together at first, then now and then.
    static func moment(_ number: Int) -> Double { 0.5 + 0.34 * Double(number) + 0.7 * Double(max(0, number - 6)) }
    struct Place: Equatable { let x: Double, y: Double, radius: Double }
    /// How far a firework's stars fly, and how far its sparks sink, in its own radius.
    static let wide: Double = 1.17, deep: Double = 1.5

    /// Where one opens; nil where there is no room for it. `words` is where the words begin, `ring` the middle of the days.
    static func place(_ number: Int, frame: StoryFrame, words: Double, ring: Double?) -> Place? {
        let k: Double = frame.k
        guard let ring else {
            var radius: Double = 100 * k
            radius = min(radius, (words - frame.head) / (wide + deep))
            guard radius > 14 * k else { return nil }
            let side: Double = number % 2 == 0 ? 0.2 : 0.8
            let x: Double = frame.width * (side + 0.13 * (StoryEase.chance(number, 3.1) * 2 - 1))
            let y: Double = StoryEase.mix(frame.head + radius * wide, words - radius * deep, StoryEase.chance(number, 1.7))
            return Place(x: x, y: y, radius: radius)
        }
        let left: Bool = number % 4 == 0 || number % 4 == 3, high: Bool = number % 2 == 0
        for size in stride(from: 46.0, through: 18, by: -4) {
            let radius: Double = size * k
            let away: Double = 184 * k + radius * wide, across: Double = frame.middle - radius * 0.95
            let down: Double = max(0, away * away - across * across).squareRoot()
            let from: Double = high ? frame.head + radius * wide : ring + down
            let to: Double = high ? ring - down : words - radius * deep
            if from <= to { return Place(x: left ? radius * 0.95 : frame.width - radius * 0.95, y: (from + to) / 2, radius: radius) }
        }
        return nil
    }
    static func draw(_ time: Double, in context: GraphicsContext, frame: StoryFrame, words: Double, ring: Double?) {
        // Those of the last two seconds.
        let newest: Int = time < moment(6) ? 6 : 6 + Int((time - moment(6)) / 1.04)
        for number in max(0, newest - 6)...max(0, newest) {
            let age: Double = time - moment(number)
            guard age > 0, age < 1.8, let one = place(number, frame: frame, words: words, ring: ring) else { continue }
            SkyArt.firework(context, one.x, one.y, one.radius, age: age * 1.8, tone: SkyArt.fire(number, dark: true), seed: Double(number), dark: true, halo: 1.2)
        }
    }
}
