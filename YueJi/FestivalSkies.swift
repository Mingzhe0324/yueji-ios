import SwiftUI

/// A festival's sky, in the same free room beside the words as the skies of ordinary days (`SkyRoom`), and drawn like them.
/// New Year has fireworks and gold foil. Every other festival brings three things of its own: lanterns and red packets hang on
/// their threads, lamps and lotus flowers float, the fir tree and the rice stand on a little cloud, and petals, snow or sparks
/// drift around them.
enum FestivalSky {
    /// The moment of it that looks well when nothing may move: two fireworks are open.
    static let still: Double = 19.5

    static func paint(_ festival: Festival, _ m: SkyMoment, in c: GraphicsContext) {
        guard m.room.dressed, m.come > 0 else { return }
        SkyPainter.clouds(m, in: c)
        guard festival != .newYear else { return newYear(m, in: c) }
        let light: Double = SkyInk.smooth(m.come * 1.6 - 0.2)
        FestivalParticles.paint(festival.effect, time: m.time, dark: m.dark, in: c, size: CGSize(width: m.width, height: m.room.floor)) { x, y, side in
            light * m.room.clear(x, y, side * 0.7, soft: 18)
        }
        things(places(festival), m, in: c)
    }
    /// The flourish, out from behind the moon. `p` is the seconds since it began. All of it passes behind the national flag.
    static func show(_ festival: Festival, _ p: Double, _ m: SkyMoment, in context: GraphicsContext) {
        guard m.room.dressed, p > 0, p < SkyShow.seconds else { return }
        let g = SkyShow.Flight(p: p, m: m)
        var c = context
        if let flag: Path = cloth(festival, m) { c.clip(to: flag, options: .inverse) }
        switch festival {
        case .newYear: fireworks(g, foils: foils, looks: [0, 1, 2, 3, 0], in: c)
        // Red, white, blue and gold.
        case .merdeka: fireworks(g, foils: [1, 4, 2, 0, 1, 4, 2, 4], looks: [1, 0, 2, 1, 0], in: c)
        default: gifts(festival, g, in: c)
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
    private struct Launch { let x: Double, y: Double, wait: Double, radius: Double }
    /// Measured from the moon.
    private static let launches: [Launch] = [
        Launch(x: -84, y: -118, wait: 0.05, radius: 30), Launch(x: 44, y: -96, wait: 0.35, radius: 46), Launch(x: -30, y: -108, wait: 0.62, radius: 40),
        Launch(x: 60, y: -118, wait: 0.95, radius: 28), Launch(x: -66, y: -116, wait: 1.1, radius: 30),
    ]
    /// Foil flies up from the moon and rains down, and five rockets open around it.
    private static func fireworks(_ g: SkyShow.Flight, foils: [Int], looks: [Int], in c: GraphicsContext) {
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
            SkyArt.firework(sky, spot.x, spot.y, spot.radius, age: (g.p - one.wait - 0.32) * 1.75, tone: SkyArt.fire(looks[index % looks.count], dark: g.dark), seed: Double(index) * 0.9, dark: g.dark, halo: 1.12)
        }
    }

    // MARK: What each festival brings

    enum Thing: Hashable {
        case lantern(Int), packet, mandarin, ketupat, crescent, glassLantern, lamp, lotus(Int), marigold(Int), garland, feather
        case rice, gong, hibiscus, flag, kite(Int), mooncake, tree, ball(Int), present(Int), star
        enum Way { case hangs, floats, stands }
        var way: Way {
            switch self {
            case .lantern, .packet, .ketupat, .crescent, .glassLantern, .garland, .gong, .ball: return .hangs
            case .rice, .tree: return .stands
            default: return .floats
            }
        }
        var isFlag: Bool {
            if case .flag = self { return true }
            return false
        }
        /// How far it reaches from its middle at size 1, to the side and up or down.
        var reach: (wide: Double, high: Double) {
            switch self {
            case .lantern, .ketupat, .gong: return (wide: 38, high: 50)
            case .packet: return (wide: 26, high: 50)
            case .crescent, .ball: return (wide: 36, high: 50)
            case .glassLantern: return (wide: 28, high: 50)
            case .garland: return (wide: 16, high: 52)
            case .feather: return (wide: 34, high: 54)
            case .lamp, .marigold, .mandarin: return (wide: 46, high: 50)
            case .lotus: return (wide: 44, high: 48)
            case .rice: return (wide: 50, high: 55)
            case .hibiscus: return (wide: 50, high: 50)
            case .flag: return (wide: 48, high: 52)
            case .kite: return (wide: 58, high: 58)
            case .mooncake: return (wide: 42, high: 40)
            // With the cloud it stands on.
            case .tree: return (wide: 46, high: 55)
            case .present: return (wide: 36, high: 46)
            case .star: return (wide: 44, high: 50)
            }
        }
        /// `seed` keeps two of a kind from moving as one; `swing`, about -1 to 1, is how far its loose parts lag behind.
        func draw(_ c: GraphicsContext, time: Double, seed: Double, swing: Double, dark: Bool, small: Bool) {
            let breeze: Double = sin(time * 0.9 + seed)
            switch self {
            case .lantern(let look): FestivalArt.lantern(c, look, light: 0.86 + 0.14 * sin(time * 2.2 + seed), swing: swing, dark: dark, small: small)
            case .packet: FestivalArt.packet(c, dark: dark)
            case .mandarin: FestivalArt.mandarin(c, small: small)
            case .ketupat: FestivalArt.ketupat(c, swing: swing)
            case .crescent: FestivalArt.crescent(c, swing: swing, dark: dark)
            case .glassLantern: FestivalArt.glassLantern(c, light: 0.84 + 0.16 * sin(time * 3.1 + seed), dark: dark)
            case .lamp: FestivalArt.lamp(c, light: 0.8 + 0.2 * sin(time * 5.3 + seed * 2), lean: sin(time * 1.7 + seed) + swing, dark: dark)
            case .lotus(let look): FestivalArt.lotus(c, look, open: 0.9 + 0.1 * sin(time * 0.7 + seed), dark: dark)
            case .marigold(let look): FestivalArt.marigold(c, look, small: small)
            case .garland: FestivalArt.garland(c, swing: swing, dark: dark)
            case .feather: FestivalArt.feather(c, sway: 1.2 * breeze + swing, small: small)
            case .rice: FestivalArt.rice(c, sway: 1.4 * breeze + 2 * swing, small: small)
            case .gong: FestivalArt.gong(c)
            case .hibiscus: FestivalArt.hibiscus(c, open: 0.95 + 0.05 * breeze, small: small)
            case .flag: FestivalArt.flag(c, time: time, pole: small ? 49 : 60)
            case .kite(let look): SkyArt.kite(c, look, time: time, seed: seed, dark: dark, small: small)
            case .mooncake: FestivalArt.mooncake(c)
            case .tree: FestivalArt.tree(c, time: time, dark: dark)
            case .ball(let look): FestivalArt.ball(c, look, swing: swing, dark: dark)
            case .present(let look): FestivalArt.present(c, look)
            case .star: StoryBrush.star(c, 0, 0, 96, opacity: c.opacity)
            }
        }
    }
    /// Where one of them would like to be, measured as the everyday sky's large things are.
    struct Place { let thing: Thing, x: Double, y: Double, size: Double }
    /// The main one, the one at the right, and the one beside the title, which ends above the greeting: a long one may run
    /// on below it. Where there isn't room for all three, the least wide of them stays away.
    static func places(_ festival: Festival) -> [Place] {
        func three(_ main: Thing, _ size: Double, _ right: Thing, _ second: Double, _ left: Thing, _ third: Double) -> [Place] {
            // What hangs has its thread above it.
            func height(_ thing: Thing, _ size: Double, _ free: Double) -> Double { thing.way == .hangs ? 55 + thing.reach.high * size : free }
            let above: Double = min(72, 89.5 - left.reach.high * third)
            return [Place(thing: main, x: 0.735, y: height(main, size, 97), size: size), Place(thing: right, x: 0.915, y: height(right, second, 78), size: second),
                    Place(thing: left, x: 0.55, y: height(left, third, above), size: third)]
        }
        switch festival {
        case .newYear: return []
        case .thaipusam: return three(.feather, 0.84, .garland, 0.56, .garland, 0.5)
        case .chineseNewYear: return three(.lantern(0), 0.82, .packet, 0.44, .lantern(1), 0.38)
        case .hariRaya: return three(.crescent, 0.82, .ketupat, 0.42, .glassLantern, 0.4)
        case .hariRayaHaji: return three(.glassLantern, 0.84, .crescent, 0.42, .glassLantern, 0.38)
        case .wesak: return three(.lotus(0), 0.84, .lotus(1), 0.4, .lotus(2), 0.38)
        case .kaamatan: return three(.rice, 0.78, .gong, 0.42, .rice, 0.34)
        case .gawai: return three(.gong, 0.82, .rice, 0.38, .rice, 0.34)
        case .merdeka: return three(.flag, 0.84, .hibiscus, 0.34, .kite(0), 0.3)
        // The flag beside the title is never the one that gives way.
        case .malaysiaDay: return three(.hibiscus, 0.7, .kite(2), 0.29, .flag, 0.36)
        case .midAutumn: return three(.lantern(1), 0.82, .lantern(0), 0.4, .lantern(2), 0.38)
        case .deepavali: return three(.lamp, 0.74, .lamp, 0.36, .garland, 0.5)
        case .christmas: return three(.tree, 0.8, .ball(0), 0.4, .ball(1), 0.36)
        }
    }
    private static func stand(_ places: [Place], _ m: SkyMoment) -> [CGPoint?] {
        m.row(places.map { one -> SkyMoment.Spot in
            let reach: (wide: Double, high: Double) = one.thing.reach
            return SkyMoment.Spot.sized(one.x, one.y, one.size, wide: reach.wide, high: reach.high, sway: 7, lift: one.thing.way == .hangs ? 0 : 5)
        })
    }
    private static func things(_ places: [Place], _ m: SkyMoment, in c: GraphicsContext) {
        let spots: [CGPoint?] = stand(places, m)
        for (index, one) in places.enumerated() {
            let come: Double = SkyPainter.arrived(m, index, 0.12, 0.76)
            guard come > 0, let spot = spots[index] else { continue }
            if one.thing.way == .hangs { hang(one, at: spot, index, come, m, in: c) } else { float(one, at: spot, index, come, m, in: c) }
        }
    }
    /// It hangs from where the free sky begins and swings there. As it comes in it is let down on its thread and grows.
    private static func hang(_ one: Place, at spot: CGPoint, _ index: Int, _ come: Double, _ m: SkyMoment, in context: GraphicsContext) {
        let i = Double(index), full: Double = one.size * m.k
        let size: Double = full * SkyInk.mix(0.4, 1, StoryEase.back(come))
        let beat: Double = m.time * 0.95 + i * 1.9
        let turn: Double = 0.045 * sin(beat) + 0.14 * m.stir * sin(m.time * 6 + i) + 0.3 * (1 - come) * sin(come * 9)
        let behind: Double = 0.7 * cos(beat) + 1.4 * m.stir * cos(m.time * 6 + i)
        let c: GraphicsContext = SkyInk.place(context, Double(spot.x), m.room.ceiling, turn: turn, opacity: SkyInk.smooth(come * 3))
        // Its upper end stays where it is while it grows.
        let upper: Double = Double(spot.y) - m.room.ceiling - one.thing.reach.high * full
        thread(c, 0, 0, upper + 1, dark: m.dark)
        one.thing.draw(SkyInk.place(c, 0, upper + one.thing.reach.high * size, scale: size), time: m.time, seed: i * 2, swing: behind, dark: m.dark, small: one.size < 0.6)
    }
    /// A thread that comes out of the light above.
    private static func thread(_ c: GraphicsContext, _ x: Double, _ from: Double, _ to: Double, dark: Bool) {
        guard to > from else { return }
        var path = Path()
        path.move(to: SkyInk.point(x, from))
        path.addLine(to: SkyInk.point(x, to))
        let tone: StoryTone = FestivalArt.thread(dark)
        c.stroke(path, with: SkyInk.down(from, to, [(0, tone.color(0)), (1, tone.color(0.8))]), style: SkyInk.line(1))
    }
    /// Where something that floats is at this moment, how large, and how far it leans.
    private static func floating(_ one: Place, at spot: CGPoint, _ index: Int, _ come: Double, _ m: SkyMoment) -> (comes: SkyMoment.Arrival, size: Double, turn: Double) {
        let i = Double(index)
        let reach: (wide: Double, high: Double) = one.thing.reach
        let place: CGPoint = m.swayed(spot, 6 * sin(m.time * 0.32 + i * 2.1), 4 * sin(m.time * 0.5 + i * 1.4))
        let comes: SkyMoment.Arrival = m.enter(place, come, wide: reach.wide * one.size * m.k, high: reach.high * one.size * m.k)
        let calm: Double = one.thing.way == .stands ? 0.25 : 1
        let turn: Double = calm * (0.07 * sin(m.time * 0.7 + i * 1.6) + 0.16 * m.stir * sin(m.time * 6 + i))
        return (comes: comes, size: one.size * m.k * comes.size, turn: turn)
    }
    /// It floats, or stands on a cloud that does.
    private static func float(_ one: Place, at spot: CGPoint, _ index: Int, _ come: Double, _ m: SkyMoment, in c: GraphicsContext) {
        let i = Double(index)
        let now: (comes: SkyMoment.Arrival, size: Double, turn: Double) = floating(one, at: spot, index, come, m)
        let at: SkyMoment.Arrival = now.comes
        one.thing.draw(SkyInk.place(c, at.x, at.y, scale: now.size, turn: now.turn, opacity: at.light), time: m.time, seed: i * 2,
                       swing: 0.4 * sin(m.time * 0.7 + i * 1.6 - 0.8) + m.stir * sin(m.time * 6 + i), dark: m.dark, small: one.size < 0.6)
        if one.thing.way == .stands { cloud(c, at.x, at.y, now.size, light: at.light, dark: m.dark) }
    }
    /// The cloth of the national flag at this moment, where a festival shows it.
    static func cloth(_ festival: Festival, _ m: SkyMoment) -> Path? {
        let all: [Place] = places(festival)
        guard let index: Int = all.firstIndex(where: { $0.thing.isFlag }), let spot: CGPoint = stand(all, m)[index] else { return nil }
        let come: Double = SkyPainter.arrived(m, index, 0.12, 0.76)
        guard come > 0 else { return nil }
        let now: (comes: SkyMoment.Arrival, size: Double, turn: Double) = floating(all[index], at: spot, index, come, m)
        let there = CGAffineTransform(translationX: CGFloat(now.comes.x), y: CGFloat(now.comes.y)).rotated(by: CGFloat(now.turn)).scaledBy(x: CGFloat(now.size), y: CGFloat(now.size))
        return FestivalArt.cloth(m.time).applying(there)
    }
    /// The little cloud something stands on.
    private static func cloud(_ c: GraphicsContext, _ x: Double, _ y: Double, _ size: Double, light: Double, dark: Bool) {
        SkyArt.cloud(SkyInk.place(c, x, y + 49 * size, scale: 88 * size), strength: (dark ? 2.2 : 1) * light, dark: dark)
    }

    /// What flies up out of the moon when it is touched, and what rains down with it.
    private static func brought(_ festival: Festival) -> (things: [Thing], motes: [FestivalMote]) {
        switch festival {
        case .newYear, .merdeka: return (things: [.star], motes: [.foil(0)])
        case .thaipusam: return (things: [.marigold(0), .marigold(1), .feather], motes: [.petal(1), .petal(2)])
        case .chineseNewYear: return (things: [.packet, .mandarin, .lantern(0)], motes: [.foil(0), .blossom, .foil(1)])
        case .hariRaya: return (things: [.ketupat, .star, .crescent], motes: [.sparkle, .foil(0)])
        case .hariRayaHaji: return (things: [.glassLantern, .star, .crescent], motes: [.sparkle, .foil(0)])
        case .wesak: return (things: [.lotus(0), .lotus(1), .lotus(2)], motes: [.petal(0), .petal(3)])
        case .kaamatan, .gawai: return (things: [.rice, .gong], motes: [.grain, .grain, .leaf])
        case .malaysiaDay: return (things: [.hibiscus, .kite(0), .kite(2)], motes: [.foil(1), .foil(4), .foil(2), .foil(0)])
        case .midAutumn: return (things: [.mooncake, .lantern(1), .lantern(2)], motes: [.sparkle, .foil(0)])
        case .deepavali: return (things: [.lamp, .marigold(0), .lotus(0)], motes: [.sparkle, .petal(1)])
        case .christmas: return (things: [.present(0), .ball(0), .present(1), .ball(1), .star], motes: [.sparkle, .foil(4)])
        }
    }
    private static func gifts(_ festival: Festival, _ g: SkyShow.Flight, in c: GraphicsContext) {
        let own: (things: [Thing], motes: [FestivalMote]) = brought(festival)
        let gold: Color = StoryTone(250, 196, 70).color()
        for index in 0..<22 {
            let i = Double(index)
            let s: Double = g.life(index, wait: 0.4, long: 2.2)
            guard s > 0, s < 1 else { continue }
            let angle: Double = SkyInk.mix(-3.1, 0, SkyInk.chance(index, 1)), away: Double = SkyInk.mix(60, 190, SkyInk.chance(index, 2.3)) * StoryEase.out(min(1, s * 1.5))
            let x: Double = g.x + cos(angle) * away + 6 * sin(g.p * 3 + i), y: Double = g.y - 10 + sin(angle) * 0.9 * away + 140 * s * s
            let size: Double = SkyInk.mix(0.6, 1.15, SkyInk.chance(index, 4.1))
            let light: Double = g.seen(x, y, 8 * size, s)
            guard light > 0.01 else { continue }
            let turn: Double = g.p * SkyInk.mix(1, 4, SkyInk.chance(index, 5.1)) + i
            own.motes[index % own.motes.count].draw(SkyInk.place(c, x, y, scale: size, turn: turn, opacity: light), flip: sin(g.p * SkyInk.mix(4, 9, SkyInk.chance(index, 4.3)) + i), color: gold, dark: g.dark)
        }
        for index in 0..<13 {
            let i = Double(index)
            let s: Double = g.life(index, wait: 0.55, long: 2.1)
            guard s > 0, s < 1 else { continue }
            let angle: Double = SkyInk.mix(-3.0, -0.3, (i + 0.5) / 13) + 0.5 * (1 - s) * (index % 2 == 0 ? -1 : 1)
            let away: Double = SkyInk.mix(70, 180, SkyInk.chance(index, 2.3)) * StoryEase.out(s)
            let size: Double = SkyInk.mix(0.08, SkyInk.mix(0.18, 0.34, SkyInk.chance(index, 4.1)), SkyInk.smooth(s * 3))
            let x: Double = g.x + cos(angle) * away * 0.92, y: Double = g.y + sin(angle) * away * 0.86 + 26 * s * s
            let light: Double = g.seen(x, y, size * 52, s)
            guard light > 0.01 else { continue }
            own.things[index % own.things.count].draw(SkyInk.place(c, x, y, scale: size, turn: 0.3 * sin(g.p * 3 + i), opacity: light), time: g.p, seed: i, swing: cos(g.p * 3 + i), dark: g.dark, small: true)
        }
    }

    /// Its main thing alone, in the middle of the box and `high` points tall; New Year is one firework.
    static func mark(_ festival: Festival, high: Double, dark: Bool, size: CGSize, in context: GraphicsContext) {
        let x: Double = Double(size.width) / 2, y: Double = Double(size.height) / 2
        guard let one = places(festival).first else {
            SkyArt.firework(SkyInk.place(context, x, y, scale: high / 100), 0, 0, 44, age: 0.9, tone: SkyArt.fire(0, dark: dark), seed: 0.2, dark: dark, halo: 1.1)
            return
        }
        let c: GraphicsContext = SkyInk.place(context, x, y, scale: high / (2 * one.thing.reach.high))
        one.thing.draw(c, time: 1.2, seed: 0, swing: 0.3, dark: dark, small: true)
    }
    /// A small still picture of it, in a box measured as 100 points high.
    static func picture(_ festival: Festival, dark: Bool, size: CGSize, in context: GraphicsContext) {
        let c: GraphicsContext = SkyInk.place(context, Double(size.width) / 2, Double(size.height) / 2, scale: Double(size.height) / 100)
        guard festival != .newYear else {
            SkyArt.firework(c, -36, 20, 21, age: 0.95, tone: SkyArt.fire(2, dark: dark), seed: 0.7, dark: dark, halo: 1.1)
            SkyArt.firework(c, 14, -4, 38, age: 0.9, tone: SkyArt.fire(0, dark: dark), seed: 0.2, dark: dark, halo: 1.1)
            SkyArt.foil(SkyInk.place(c, -48, -26, turn: 0.6), 1, flip: 0.9, curled: false)
            SkyArt.foil(SkyInk.place(c, 54, 34, turn: -0.4), 3, flip: 0.8, curled: true)
            return
        }
        let spots: [(x: Double, y: Double, turn: Double)] = [(x: 2, y: 5, turn: 0.03), (x: 50, y: -10, turn: -0.06), (x: -47, y: 0, turn: 0.07)]
        for (index, one) in places(festival).enumerated() {
            let spot: (x: Double, y: Double, turn: Double) = spots[index]
            let large: Double = one.size * 0.94, high: Double = one.thing.reach.high * large
            if one.thing.way == .hangs { thread(c, spot.x, -50, spot.y - high + 1, dark: dark) }
            one.thing.draw(SkyInk.place(c, spot.x, spot.y, scale: large, turn: one.thing.way == .hangs ? 0 : spot.turn), time: 1.2, seed: Double(index), swing: 0.4, dark: dark, small: one.size < 0.6)
            if one.thing.way == .stands { cloud(c, spot.x, spot.y, large, light: 1, dark: dark) }
        }
    }
}

/// A festival's main thing by itself, on the day it falls. What shines around it may reach past its place.
struct FestivalMark: View {
    let festival: Festival
    let height: CGFloat
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let dark: Bool = scheme == .dark
        Canvas { context, size in FestivalSky.mark(festival, high: Double(height), dark: dark, size: size, in: context) }
            .frame(width: height * 1.8, height: height * 1.8)
            .frame(width: height, height: height)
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
