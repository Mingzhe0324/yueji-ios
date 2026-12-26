import SwiftUI

/// A festival's own sky, drawn like the ones of ordinary days (`SkyScenes`): something large beside the title, small things
/// drifting behind the cards, and a flourish when the moon is touched. A festival that has none yet keeps its particles.
enum FestivalSky {
    static func drawn(_ festival: Festival) -> Bool {
        switch festival {
        case .newYear: return true
        default: return false
        }
    }
    /// The moment of it that looks well when nothing may move: two fireworks are open.
    static let still: Double = 19.5

    /// Behind a page.
    static func paint(_ festival: Festival, _ m: SkyMoment, in c: GraphicsContext) {
        guard m.width > 0, m.height > 0 else { return }
        SkyPainter.clouds(m, in: c)
        switch festival {
        case .newYear: newYear(m, in: c)
        default: break
        }
    }
    /// The flourish in front of a page. `p` is the seconds since it began, `origin` where the moon is.
    static func show(_ festival: Festival, _ p: Double, from origin: CGPoint, dark: Bool, size: CGSize, in context: GraphicsContext) {
        guard size.width > 0, size.height > 0, p > 0, p < SkyShow.seconds else { return }
        var c = context
        c.opacity *= SkyInk.smooth((SkyShow.seconds - p) * 2)
        switch festival {
        case .newYear: newYearShow(p, origin, dark: dark, size: size, in: c)
        default: break
        }
    }

    // MARK: New Year

    /// Mostly gold, now and then another colour.
    private static let foils: [Int] = [0, 0, 4, 1, 0, 2, 0, 3]
    private struct Burst { let x: Double, y: Double, radius: Double, wait: Double, lean: Double }
    private static let bursts: [Burst] = [
        Burst(x: 0.735, y: 91, radius: 74, wait: 0, lean: -18), Burst(x: 0.93, y: 63, radius: 42, wait: 2, lean: 14), Burst(x: 0.565, y: 69, radius: 48, wait: 4.1, lean: -18),
    ]
    private static func newYear(_ m: SkyMoment, in c: GraphicsContext) {
        for index in 0..<20 {
            let i = Double(index)
            let life: Double = SkyInk.part(m.time * 0.03 * (0.75 + 0.5 * SkyInk.chance(index, 3.1)) + SkyInk.chance(index, 1))
            let x: Double = SkyInk.chance(index, 1.7) * m.width + (18 + 14 * m.stir) * sin(m.time * 0.7 + i * 2), y: Double = SkyInk.mix(-0.03, 1.03, life) * m.height
            let light: Double = 0.9 * SkyInk.smooth(life * 9) * SkyInk.smooth((1 - life) * 8) * SkyInk.smooth(m.come * 1.6 - 0.3) * m.quiet(x, y)
            guard light > 0.01 else { continue }
            let turn: Double = m.time * (0.3 + 0.3 * SkyInk.chance(index, 5.1)) + i
            SkyArt.foil(SkyInk.place(c, x, y, scale: SkyInk.mix(0.55, 1.05, SkyInk.chance(index, 2.3)) * m.k, turn: turn, opacity: light),
                        foils[index % foils.count], flip: sin(m.time * (1.4 + SkyInk.chance(index, 4.3)) + i), curled: index % 5 == 2)
        }
        // One after another, so that the sky is never empty: the one before still falls while the next one climbs.
        let every: Double = 6.3
        var sky = c
        sky.opacity *= SkyInk.smooth(m.come * 1.5)
        for (index, one) in bursts.enumerated() {
            let clock: Double = m.time + one.wait + 0.9
            let turn: Double = (clock / every).rounded(.down)
            for older in [1.0, 0.0] {
                let number: Double = turn - older
                let age: Double = clock - number * every
                guard age < SkyArt.fireLife + 0.9 else { continue }
                // A steady number for this one, small enough to count with.
                let id: Int = Int(number.truncatingRemainder(dividingBy: 1000)) * 3 + index
                let x: Double = m.across(one.x + 0.03 * (SkyInk.chance(id, 1.3) - 0.5)), y: Double = m.under(one.y) + 12 * (SkyInk.chance(id, 2.9) - 0.5)
                let radius: Double = one.radius * (0.94 + 0.12 * SkyInk.chance(id, 4.7)) * m.k
                SkyArt.rocket(sky, from: SkyInk.point(x + one.lean, y + 150), to: SkyInk.point(x, y), age / 0.95, size: 0.6 + radius / 165, dark: m.dark)
                SkyArt.firework(sky, x, y, radius, age: age - 0.9, tone: SkyArt.fire(id * 2 + index, dark: m.dark), seed: Double(id) * 0.7, dark: m.dark)
            }
        }
    }
    private struct Launch { let x: Double, y: Double, wait: Double, radius: Double, look: Int }
    private static let launches: [Launch] = [
        Launch(x: 0.2, y: 0.2, wait: 0, radius: 120, look: 0), Launch(x: 0.8, y: 0.5, wait: 0.2, radius: 104, look: 1), Launch(x: 0.24, y: 0.6, wait: 0.42, radius: 138, look: 2),
        Launch(x: 0.62, y: 0.15, wait: 0.62, radius: 115, look: 3), Launch(x: 0.7, y: 0.78, wait: 0.82, radius: 126, look: 0),
    ]
    /// Foil flies up from the moon and rains down, and five rockets open over the page.
    private static func newYearShow(_ p: Double, _ origin: CGPoint, dark: Bool, size: CGSize, in c: GraphicsContext) {
        let wide = Double(size.width), high = Double(size.height)
        let k: Double = min(1.15, max(0.6, wide / 402))
        for index in 0..<54 {
            let i = Double(index)
            let s: Double = (p - 0.35 * SkyInk.chance(index, 7.7)) / 2.4
            guard s > 0, s < 1 else { continue }
            let angle: Double = SkyInk.mix(-3.5, 0.35, SkyInk.chance(index, 1)), away: Double = SkyInk.mix(170, 560, SkyInk.chance(index, 2.3)) * StoryEase.out(min(1, s * 1.5)) * k
            let x: Double = Double(origin.x) + cos(angle) * away + 14 * sin(p * 3 + i)
            let y: Double = Double(origin.y) + sin(angle) * 0.72 * away + 620 * s * s * k
            let turn: Double = p * SkyInk.mix(2, 6, SkyInk.chance(index, 5.1)) + i
            SkyArt.foil(SkyInk.place(c, x, y, scale: SkyInk.mix(0.8, 1.7, SkyInk.chance(index, 4.1)) * k, turn: turn, opacity: SkyInk.smooth(s * 12) * SkyInk.smooth((1 - s) * 5)),
                        foils[index % foils.count], flip: sin(p * SkyInk.mix(6, 11, SkyInk.chance(index, 4.3)) + i), curled: index % 5 == 2)
        }
        for (index, one) in launches.enumerated() {
            let aim = SkyInk.point(one.x * wide, one.y * high)
            SkyArt.rocket(c, from: origin, to: aim, (p - one.wait) / 0.42, size: 1.5 * k, dark: dark)
            SkyArt.firework(c, Double(aim.x), Double(aim.y), one.radius * k, age: (p - one.wait - 0.4) * 1.75, tone: SkyArt.fire(one.look, dark: dark), seed: Double(index) * 0.9, dark: dark)
        }
    }

    // MARK: On its card

    /// A small picture for the Overview's festival card, measured as 92 by 58; without a time it stands still.
    static func picture(_ festival: Festival, _ time: Double?, dark: Bool, size: CGSize, in context: GraphicsContext) {
        let c: GraphicsContext = SkyInk.place(context, 0, 0, scale: Double(size.width) / 92)
        switch festival {
        case .newYear:
            let row: [(Double, Double, Double, Double)] = [(50, 30, 30, 0), (80, 17, 17, 1.5), (15, 24, 19, 3)]
            let resting: [Double] = [1.7, 1.3, 2.1]
            for (index, one) in row.enumerated() {
                let clock: Double = (time ?? resting[index] - one.3) + one.3
                let turn: Double = (clock / 4.4).rounded(.down)
                let age: Double = clock - turn * 4.4
                let look: Int = Int(turn.truncatingRemainder(dividingBy: 1000)) * 2 + index * 2
                SkyArt.rocket(c, from: SkyInk.point(one.0 - 4, 64), to: SkyInk.point(one.0, one.1), age / 0.65, size: 0.55, dark: dark)
                SkyArt.firework(c, one.0, one.1, one.2, age: age - 0.6, tone: SkyArt.fire(look, dark: dark), seed: Double(look), dark: dark)
            }
        default: break
        }
    }
}

/// The picture on the Overview's festival card, for a festival with a sky of its own.
struct FestivalPicture: View {
    let festival: Festival
    let moving: Bool
    @Environment(\.colorScheme) private var scheme
    @Environment(\.scenePhase) private var phase
    @Environment(\.ambientActive) private var active
    var body: some View {
        let dark: Bool = scheme == .dark
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !moving || !active || phase != .active)) { clock in
            let time: Double? = moving ? clock.date.timeIntervalSinceReferenceDate : nil
            Canvas { context, size in FestivalSky.picture(festival, time, dark: dark, size: size, in: context) }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// MARK: - Fireworks and foil

extension SkyArt {
    /// How long a firework can be seen once it has opened, in seconds.
    static let fireLife: Double = 3.4
    private static let fireNight: [StoryTone] = [StoryTone(255, 206, 92), StoryTone(255, 128, 116), StoryTone(132, 166, 255), StoryTone(198, 150, 255), StoryTone(96, 222, 204)]
    private static let fireDay: [StoryTone] = [StoryTone(238, 156, 22), StoryTone(240, 92, 96), StoryTone(96, 108, 238), StoryTone(160, 98, 236), StoryTone(22, 164, 176)]
    static func fire(_ look: Int, dark: Bool) -> StoryTone {
        let tones: [StoryTone] = dark ? fireNight : fireDay
        return tones[abs(look) % tones.count]
    }
    /// Three rings of sparks open, slow down and sink; the outer ones end in the app's gold stars.
    static func firework(_ c: GraphicsContext, _ x: Double, _ y: Double, _ radius: Double, age: Double, tone: StoryTone, seed: Double, dark: Bool) {
        guard age > 0, age < fireLife, radius > 1 else { return }
        let left: Double = SkyInk.smooth((fireLife - age) / 1.9)
        StoryBrush.glow(c, x, y, radius * 1.5, tone, (dark ? 0.3 : 0.14) * left * SkyInk.smooth(age * 5))
        if age < 0.34 { StoryBrush.glow(c, x, y, radius * 0.95, dark ? StoryTone(255, 246, 220) : StoryTone(255, 232, 176), 0.95 * (1 - age / 0.34)) }
        let inks: [StoryTone] = [tone, dark ? StoryTone(255, 236, 186) : StoryTone(250, 178, 44), tone.mixed(.white, dark ? 0.4 : 0.25)]
        let rings: [Double] = [1, 0.56, 0.8]
        // How far the sparks have flown, and sunk, at three moments of their trail.
        let moments: [Double] = [age, max(0, age - 0.32), max(0, age - 0.72 - 0.25 * SkyInk.smooth(age))]
        let out: [Double] = moments.map { 1 - exp(-2.6 * $0) }
        let sunk: [Double] = moments.map { radius * 0.075 * $0 * $0 }
        let thick: Double = max(1.1, radius * 0.036), tip: Double = max(1, radius * 0.03)
        for ray in 0..<30 {
            let ring: Int = ray % 3
            let angle: Double = Double(ray) / 30 * SkyInk.round + seed
            let far: Double = radius * rings[ring] * (0.95 + 0.1 * SkyInk.chance(ray, 3.3))
            let dx: Double = cos(angle) * far, dy: Double = sin(angle) * far
            let head = CGPoint(x: x + dx * out[0], y: y + dy * out[0] + sunk[0])
            let middle = CGPoint(x: x + dx * out[1], y: y + dy * out[1] + sunk[1])
            let tail = CGPoint(x: x + dx * out[2], y: y + dy * out[2] + sunk[2])
            let light: Double = age > 1.2 ? left * (0.6 + 0.4 * sin(age * 17 + Double(ray) * 2.4)) : left
            let own: StoryTone = inks[ring]
            var trail = Path()
            trail.move(to: tail)
            trail.addQuadCurve(to: head, control: middle)
            let fade: Gradient = SkyInk.gradient([(0, own.color(0)), (0.55, own.color(0.42 * light)), (1, own.color(0.98 * light))])
            c.stroke(trail, with: .linearGradient(fade, startPoint: tail, endPoint: head), style: SkyInk.line(thick))
            if ring == 0 && age > 0.3 {
                let size: Double = radius * 0.23 * SkyInk.smooth((age - 0.3) * 3) * (0.55 + 0.45 * left)
                StoryBrush.star(c, Double(head.x), Double(head.y), size, opacity: min(1, light * 1.2))
            } else {
                StoryBrush.dot(c, Double(head.x), Double(head.y), tip, dark ? own.mixed(.white, 0.5) : own, light)
            }
        }
    }
    /// A firework on its way up, with the sparks it leaves behind: `u` goes from 0 to 1.
    static func rocket(_ c: GraphicsContext, from: CGPoint, to: CGPoint, _ u: Double, size: Double, dark: Bool) {
        guard u > 0, u < 1 else { return }
        func at(_ value: Double) -> CGPoint {
            let v: Double = min(1, max(0, value))
            let up: Double = StoryEase.out(v)
            return CGPoint(x: SkyInk.mix(Double(from.x), Double(to.x), up) + 5 * sin(v * 9) * size, y: SkyInk.mix(Double(from.y), Double(to.y), up))
        }
        let light: Double = SkyInk.smooth(u * 5) * SkyInk.smooth((1 - u) * 4)
        let spark: StoryTone = dark ? StoryTone(255, 226, 150) : StoryTone(240, 160, 50)
        for step in 0..<16 {
            let d = Double(step)
            let old: CGPoint = at(u - d * 0.022)
            let q: Double = 1 - d / 16
            StoryBrush.dot(c, Double(old.x) + (SkyInk.chance(step, 5.1) - 0.5) * d * 0.28 * size, Double(old.y), 1.7 * q * size, spark, 0.8 * q * light)
        }
        let here: CGPoint = at(u)
        StoryBrush.glow(c, Double(here.x), Double(here.y), 9 * size, dark ? spark : StoryTone(255, 186, 80), 0.8 * light)
        StoryBrush.dot(c, Double(here.x), Double(here.y), 1.8 * size, dark ? .white : StoryTone(255, 176, 50), light)
    }

    /// Its front, its back, and its shine.
    private static let foilTones: [(StoryTone, StoryTone, StoryTone)] = [
        (StoryTone(255, 214, 96), StoryTone(226, 150, 34), StoryTone(255, 246, 200)), (StoryTone(255, 140, 130), StoryTone(216, 74, 84), StoryTone(255, 222, 214)),
        (StoryTone(150, 162, 255), StoryTone(92, 98, 220), StoryTone(226, 230, 255)), (StoryTone(126, 226, 212), StoryTone(40, 164, 166), StoryTone(226, 255, 248)),
        (StoryTone(232, 236, 246), StoryTone(168, 178, 206), .white),
    ]
    /// A piece of foil 10 long, turned over by `flip` (-1 to 1), or a curled ribbon of it.
    static func foil(_ context: GraphicsContext, _ look: Int, flip: Double, curled: Bool) {
        let tones: (StoryTone, StoryTone, StoryTone) = foilTones[abs(look) % foilTones.count]
        if curled {
            func at(_ u: Double) -> CGPoint { CGPoint(x: SkyInk.mix(-9, 9, u), y: 3.4 * sin(u * 9 + flip * 3)) }
            for part in 0..<10 {
                let u: Double = Double(part) / 10
                let up: Double = cos((u + 0.05) * 9 + flip * 3)
                let tone: StoryTone = up > 0 ? tones.0.mixed(tones.2, up * 0.5) : tones.0.mixed(tones.1, -up)
                var piece = Path()
                piece.move(to: at(u))
                piece.addLine(to: at(u + 0.115))
                context.stroke(piece, with: .color(tone.color()), style: SkyInk.line(2.6))
            }
            return
        }
        let open: Double = min(1, abs(flip))
        var c = context
        c.scaleBy(x: 1, y: CGFloat(SkyInk.mix(0.14, 1, open)))
        let tone: StoryTone = flip > 0 ? tones.0.mixed(tones.2, pow(open, 6) * 0.75) : tones.1
        c.fill(StoryBrush.box(-5, -3.1, 10, 6.2, 1.5), with: .color(tone.color()))
    }
}
