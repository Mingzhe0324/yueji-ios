import SwiftUI

/// A festival's sky, in the same free room beside the words as the skies of ordinary days (`SkyRoom`). New Year's is drawn
/// like those: fireworks open and gold foil falls. A festival without drawings of its own yet hangs its three pictures
/// there, with its snow, petals or lights around them.
enum FestivalSky {
    static func drawn(_ festival: Festival) -> Bool {
        switch festival {
        case .newYear: return true
        default: return false
        }
    }
    /// The moment of it that looks well when nothing may move: two fireworks are open.
    static let still: Double = 19.5

    static func paint(_ festival: Festival, _ m: SkyMoment, in c: GraphicsContext) {
        guard m.room.dressed, m.come > 0 else { return }
        SkyPainter.clouds(m, in: c)
        switch festival {
        case .newYear: newYear(m, in: c)
        default: pictures(festival, m, in: c)
        }
    }
    /// The flourish, out from behind the moon. `p` is the seconds since it began.
    static func show(_ festival: Festival, _ p: Double, _ m: SkyMoment, in c: GraphicsContext) {
        guard m.room.dressed, p > 0, p < SkyShow.seconds else { return }
        let g = SkyShow.Flight(p: p, m: m)
        switch festival {
        case .newYear: newYearShow(g, in: c)
        default: picturesShow(festival, g, in: c)
        }
    }

    // MARK: New Year

    /// Mostly gold, now and then another colour.
    private static let foils: [Int] = [0, 0, 4, 1, 0, 2, 0, 3]
    private struct Burst { let x: Double, y: Double, radius: Double, wait: Double, lean: Double }
    private static let bursts: [Burst] = [
        Burst(x: 0.76, y: 98, radius: 46, wait: 0, lean: -8), Burst(x: 0.925, y: 82, radius: 31, wait: 2, lean: 6), Burst(x: 0.585, y: 84, radius: 33, wait: 4.1, lean: -8),
    ]
    /// Where a firework opens, and how wide, so that its sparks stay in the free sky: they fly out to all sides and sink a little
    /// as they go out.
    private static func opening(_ x: Double, _ y: Double, _ wished: Double, in room: SkyRoom) -> (x: Double, y: Double, radius: Double) {
        let most: Double = min(wished, (room.floor - room.ceiling) / 2.95)
        let high: Double = min(max(y, room.ceiling + most * 1.2), room.floor - most * 1.72)
        let side: Double = room.side(from: high - most * 1.2, to: high + most * 1.6)
        let radius: Double = min(most, (room.width - side) / 1.98)
        return (x: max(min(x, room.width - radius * 0.72), side + radius * 1.24), y: high, radius: radius)
    }
    private static func newYear(_ m: SkyMoment, in c: GraphicsContext) {
        for index in 0..<10 {
            let i = Double(index)
            let life: Double = SkyInk.part(m.time * 0.06 * (0.75 + 0.5 * SkyInk.chance(index, 3.1)) + SkyInk.chance(index, 1))
            let size: Double = SkyInk.mix(0.5, 0.9, SkyInk.chance(index, 2.3)) * m.small
            let x: Double = SkyInk.mix(0.5, 1, SkyInk.chance(index, 1.7)) * m.width + (12 + 10 * m.stir) * sin(m.time * 0.7 + i * 2)
            let y: Double = SkyInk.mix(m.room.ceiling, m.room.floor, life)
            let light: Double = 0.9 * SkyInk.smooth(m.come * 1.6 - 0.3) * m.room.clear(x, y, 9 * size, soft: 18)
            guard light > 0.01 else { continue }
            let turn: Double = m.time * (0.3 + 0.3 * SkyInk.chance(index, 5.1)) + i
            SkyArt.foil(SkyInk.place(c, x, y, scale: size, turn: turn, opacity: light), foils[index % foils.count], flip: sin(m.time * (1.4 + SkyInk.chance(index, 4.3)) + i), curled: index % 5 == 2)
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
                let near: Double = m.across(one.x + 0.03 * (SkyInk.chance(id, 1.3) - 0.5)), about: Double = m.under(one.y) + 8 * m.k * (SkyInk.chance(id, 2.9) - 0.5)
                let spot = opening(near, about, one.radius * (0.94 + 0.12 * SkyInk.chance(id, 4.7)) * m.k, in: m.room)
                let low: Double = min(spot.y + 120 * m.k, m.room.floor - 9)
                let from: Double = max(spot.x + one.lean, m.room.side(from: spot.y, to: low) + 14)
                SkyArt.rocket(sky, from: SkyInk.point(from, low), to: SkyInk.point(spot.x, spot.y), age / 0.95, size: (0.6 + one.radius / 165) * m.small, dark: m.dark)
                SkyArt.firework(sky, spot.x, spot.y, spot.radius, age: age - 0.9, tone: SkyArt.fire(id * 2 + index, dark: m.dark), seed: Double(id) * 0.7, dark: m.dark, halo: 1.12)
            }
        }
    }
    private struct Launch { let x: Double, y: Double, wait: Double, radius: Double, look: Int }
    /// Measured from the moon.
    private static let launches: [Launch] = [
        Launch(x: -84, y: -118, wait: 0.05, radius: 30, look: 0), Launch(x: 44, y: -96, wait: 0.35, radius: 46, look: 1), Launch(x: -30, y: -108, wait: 0.62, radius: 40, look: 2),
        Launch(x: 60, y: -118, wait: 0.95, radius: 28, look: 3), Launch(x: -66, y: -116, wait: 1.1, radius: 30, look: 0),
    ]
    /// Foil flies up from the moon and rains down, and five rockets open around it.
    private static func newYearShow(_ g: SkyShow.Flight, in c: GraphicsContext) {
        for index in 0..<30 {
            let i = Double(index)
            let s: Double = g.life(index, wait: 0.35, long: 2.3)
            guard s > 0, s < 1 else { continue }
            let angle: Double = SkyInk.mix(-3.1, 0, SkyInk.chance(index, 1)), away: Double = SkyInk.mix(60, 190, SkyInk.chance(index, 2.3)) * StoryEase.out(min(1, s * 1.5))
            let x: Double = g.x + cos(angle) * away + 6 * sin(g.p * 3 + i), y: Double = g.y - 10 + sin(angle) * 0.9 * away + 150 * s * s
            let size: Double = SkyInk.mix(0.5, 0.95, SkyInk.chance(index, 4.1))
            let light: Double = g.seen(x, y, 9 * size, s)
            guard light > 0.01 else { continue }
            let turn: Double = g.p * SkyInk.mix(2, 6, SkyInk.chance(index, 5.1)) + i
            SkyArt.foil(SkyInk.place(c, x, y, scale: size, turn: turn, opacity: light), foils[index % foils.count], flip: sin(g.p * SkyInk.mix(6, 11, SkyInk.chance(index, 4.3)) + i), curled: index % 5 == 2)
        }
        var sky = c
        sky.opacity *= g.end
        for (index, one) in launches.enumerated() {
            let spot = opening(g.x + one.x, g.y + one.y, one.radius, in: g.room)
            SkyArt.rocket(sky, from: SkyInk.point(g.x, g.y), to: SkyInk.point(spot.x, spot.y), (g.p - one.wait) / 0.34, size: 0.8, dark: g.dark)
            SkyArt.firework(sky, spot.x, spot.y, spot.radius, age: (g.p - one.wait - 0.32) * 1.75, tone: SkyArt.fire(one.look, dark: g.dark), seed: Double(index) * 0.9, dark: g.dark, halo: 1.12)
        }
    }

    // MARK: Festivals with pictures

    private struct Hung { let x: Double, y: Double, size: Double }
    private static let places: [Hung] = [Hung(x: 0.735, y: 96, size: 50), Hung(x: 0.915, y: 80, size: 27), Hung(x: 0.55, y: 70, size: 25)]
    /// Its three pictures hang in the sky like balloons, the main one in the middle.
    private static func pictures(_ festival: Festival, _ m: SkyMoment, in c: GraphicsContext) {
        let light: Double = SkyInk.smooth(m.come * 1.6 - 0.2)
        FestivalParticles.paint(festival.effect, time: m.time, dark: m.dark, in: c, size: CGSize(width: m.width, height: m.room.floor)) { x, y, side in
            light * m.room.clear(x, y, side * 0.7, soft: 18)
        }
        let spots: [CGPoint?] = m.row(places.map { SkyMoment.Spot.sized($0.x, $0.y, $0.size, wide: 0.62, high: 0.62, sway: 7, lift: 5) })
        for (index, picture) in festival.scene.prefix(places.count).enumerated() {
            let one: Hung = places[index]
            let i = Double(index)
            let come: Double = SkyPainter.arrived(m, index, 0.12, 0.8)
            guard come > 0, let spot = spots[index] else { continue }
            let half: Double = one.size * 0.62
            let place: CGPoint = m.swayed(spot, 6 * sin(m.time * 0.32 + i * 2.1), 4 * sin(m.time * 0.5 + i * 1.4))
            let comes: SkyMoment.Arrival = m.enter(place, come, wide: half * m.k, high: half * m.k)
            let turn: Double = 0.08 * sin(m.time * 0.7 + i * 1.6) + 0.16 * m.stir * sin(m.time * 6 + i)
            draw(picture, in: SkyInk.place(c, comes.x, comes.y, scale: one.size / 40 * m.k * comes.size, turn: turn, opacity: comes.light))
        }
    }
    /// They fly up out of the moon.
    private static func picturesShow(_ festival: Festival, _ g: SkyShow.Flight, in c: GraphicsContext) {
        let pictures: [String] = festival.scene
        guard !pictures.isEmpty else { return }
        for index in 0..<15 {
            let i = Double(index)
            let s: Double = g.life(index, wait: 0.55, long: 2.1)
            guard s > 0, s < 1 else { continue }
            let angle: Double = SkyInk.mix(-3.0, -0.3, (i + 0.5) / 15) + 0.5 * (1 - s) * (index % 2 == 0 ? -1 : 1)
            let away: Double = SkyInk.mix(70, 180, SkyInk.chance(index, 2.3)) * StoryEase.out(s)
            let size: Double = SkyInk.mix(8, SkyInk.mix(14, 26, SkyInk.chance(index, 4.1)), SkyInk.smooth(s * 3))
            let x: Double = g.x + cos(angle) * away * 0.92, y: Double = g.y + sin(angle) * away * 0.86 + 26 * s * s
            let light: Double = g.seen(x, y, size * 0.64, s)
            guard light > 0.01 else { continue }
            draw(pictures[index % pictures.count], in: SkyInk.place(c, x, y, scale: size / 40, turn: 0.3 * sin(g.p * 3 + i), opacity: light))
        }
    }
    private static func draw(_ picture: String, in c: GraphicsContext) { c.draw(Text(picture).font(.system(size: 40)), at: .zero) }

    /// A small still picture of it, in a box measured as 100 points high.
    static func picture(_ festival: Festival, dark: Bool, size: CGSize, in context: GraphicsContext) {
        let c: GraphicsContext = SkyInk.place(context, Double(size.width) / 2, Double(size.height) / 2, scale: Double(size.height) / 100)
        guard !drawn(festival) else {
            SkyArt.firework(c, -36, 20, 21, age: 0.95, tone: SkyArt.fire(2, dark: dark), seed: 0.7, dark: dark, halo: 1.1)
            SkyArt.firework(c, 14, -4, 38, age: 0.9, tone: SkyArt.fire(0, dark: dark), seed: 0.2, dark: dark, halo: 1.1)
            SkyArt.foil(SkyInk.place(c, -48, -26, turn: 0.6), 1, flip: 0.9, curled: false)
            SkyArt.foil(SkyInk.place(c, 54, 34, turn: -0.4), 3, flip: 0.8, curled: true)
            return
        }
        let places: [(Double, Double, Double, Double)] = [(4, 2, 58, 0), (46, -24, 24, 0.14), (-44, 24, 26, -0.12)]
        for (picture, one) in zip(festival.scene.prefix(places.count), places) { draw(picture, in: SkyInk.place(c, one.0, one.1, scale: one.2 / 40, turn: one.3)) }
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
    /// Three rings of sparks open, slow down and sink; the outer ones end in the app's gold stars. `halo` is how far its light
    /// reaches, in its own radius: beside a page's words no farther than the sparks.
    static func firework(_ c: GraphicsContext, _ x: Double, _ y: Double, _ radius: Double, age: Double, tone: StoryTone, seed: Double, dark: Bool, halo: Double = 1.5) {
        guard age > 0, age < fireLife, radius > 1 else { return }
        let left: Double = SkyInk.smooth((fireLife - age) / 1.9)
        StoryBrush.glow(c, x, y, radius * halo, tone, (dark ? 0.3 : 0.14) * left * SkyInk.smooth(age * 5))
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
