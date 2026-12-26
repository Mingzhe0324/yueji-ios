import SwiftUI

/// What belongs to a festival, drawn by hand like the things of the everyday sky (`SkyArt`): each around its own middle and
/// about 100 points tall. What hangs, hangs from the point 50 above it. `small` leaves out what can't be seen at that size.
enum FestivalArt {
    // MARK: Ink

    private typealias Stops = [(Double, StoryTone)]
    private static let round: Double = SkyInk.round
    private static func slant(_ x0: Double, _ y0: Double, _ x1: Double, _ y1: Double, _ stops: Stops) -> GraphicsContext.Shading {
        .linearGradient(fade(stops), startPoint: CGPoint(x: x0, y: y0), endPoint: CGPoint(x: x1, y: y1))
    }
    private static func down(_ from: Double, _ to: Double, _ stops: Stops) -> GraphicsContext.Shading { slant(0, from, 0, to, stops) }
    private static func across(_ from: Double, _ to: Double, _ stops: Stops) -> GraphicsContext.Shading { slant(from, 0, to, 0, stops) }
    private static func around(_ x: Double, _ y: Double, _ radius: Double, _ stops: Stops) -> GraphicsContext.Shading {
        .radialGradient(fade(stops), center: CGPoint(x: x, y: y), startRadius: 0, endRadius: CGFloat(radius))
    }
    private static func fade(_ stops: Stops) -> Gradient { Gradient(stops: stops.map { Gradient.Stop(color: $0.1.color(), location: CGFloat($0.0)) }) }
    private static func line(_ c: GraphicsContext, _ path: Path, _ width: Double, _ tone: StoryTone, _ opacity: Double = 1) {
        c.stroke(path, with: .color(tone.color(opacity)), style: SkyInk.line(width))
    }
    private static func joined(_ paths: [Path]) -> Path {
        var all = Path()
        for one in paths { all.addPath(one) }
        return all
    }
    /// A soft light on something round.
    private static func shine(_ context: GraphicsContext, _ x: Double, _ y: Double, _ wide: Double, _ high: Double, _ turn: Double, _ light: Double) {
        var c: GraphicsContext = SkyInk.place(context, x, y, turn: turn)
        c.scaleBy(x: 1, y: CGFloat(high / wide))
        c.fill(SkyInk.circle(0, 0, wide), with: SkyInk.around(0, 0, wide, [(0, Color.white.opacity(light)), (1, Color.white.opacity(0))]))
    }
    private static let brass: Stops = [(0, StoryTone(255, 240, 186)), (0.45, StoryTone(248, 202, 96)), (1, StoryTone(206, 140, 44))]
    /// Rounded brass, seen from the side.
    private static let brassRound: Stops = [(0, StoryTone(206, 140, 48)), (0.4, StoryTone(255, 238, 176)), (1, StoryTone(206, 140, 48))]
    /// The thread something hangs on.
    static func thread(_ dark: Bool) -> StoryTone { dark ? StoryTone(255, 226, 156) : StoryTone(206, 150, 60) }
    private static func cord(_ c: GraphicsContext, _ from: Double, _ to: Double, dark: Bool) {
        var path = Path()
        path.move(to: SkyInk.point(0, from))
        path.addLine(to: SkyInk.point(0, to))
        line(c, path, 1.3, thread(dark), dark ? 0.75 : 0.85)
    }

    // MARK: A silk lantern

    private struct Silk { let light: StoryTone, main: StoryTone, deep: StoryTone, mark: StoryTone }
    /// Red for Chinese New Year; amber and jade for the Mid-Autumn night.
    private static let silks: [Silk] = [
        Silk(light: StoryTone(255, 122, 98), main: StoryTone(230, 44, 52), deep: StoryTone(158, 16, 38), mark: StoryTone(255, 214, 120)),
        Silk(light: StoryTone(255, 222, 134), main: StoryTone(255, 170, 66), deep: StoryTone(222, 108, 34), mark: StoryTone(255, 248, 214)),
        Silk(light: StoryTone(150, 232, 208), main: StoryTone(58, 186, 164), deep: StoryTone(18, 122, 120), mark: StoryTone(240, 255, 236)),
    ]
    private static let silk = SkyInk.shape("M-16,-33 C-46,-31 -46,17 -16,19 L16,19 C46,17 46,-31 16,-33 Z")
    private static func rib(_ k: Double) -> Path {
        var path = Path()
        path.move(to: SkyInk.point(16 * k, -33))
        path.addCurve(to: SkyInk.point(16 * k, 19), control1: SkyInk.point(46 * k, -31), control2: SkyInk.point(46 * k, 17))
        return path
    }
    private static let silkRibs: Path = joined([rib(-0.74), rib(-0.4), rib(0.4), rib(0.74)])
    private static let silkEdges: Path = joined([rib(-1), rib(1)])
    private static let silkMark: Path = SkyArt.petals(0, -7, 9.5, 5)
    /// `light` is how brightly it burns; `swing`, -1 to 1, how far its tassel hangs behind.
    static func lantern(_ c: GraphicsContext, _ look: Int, light: Double, swing: Double, dark: Bool, small: Bool = false) {
        let own: Silk = silks[look % silks.count]
        StoryBrush.glow(c, 0, -7, 60, own.light, (dark ? 0.4 : 0.2) * light)
        cord(c, -50, -37, dark: dark)
        for index in -3...3 where !small || index % 2 == 0 {
            let i = Double(index)
            var strand = Path()
            strand.move(to: SkyInk.point(i * 1.2, 25))
            strand.addQuadCurve(to: SkyInk.point(i * 1.9 + swing * 4, 48 - abs(i) * 0.8), control: SkyInk.point(i * 1.7 + swing * 1.5, 37))
            line(c, strand, small ? 2.4 : 1.5, index % 2 == 0 ? own.deep : own.main)
        }
        c.fill(silk, with: across(-38, 38, [(0, own.deep), (0.2, own.main), (0.45, own.light), (0.8, own.main), (1, own.deep)]))
        let warm = StoryTone(255, 236, 170)
        c.fill(silk, with: SkyInk.around(0, 0, 34, [(0, warm.color(0.62 * light)), (0.35, warm.color(0.31 * light)), (1, warm.color(0))]))
        line(c, silkRibs, small ? 1.6 : 1.1, own.deep, 0.42)
        line(c, silkEdges, 0.9, own.deep, 0.5)
        c.fill(silkMark, with: .color(own.mark.color(0.95)))
        StoryBrush.dot(c, 0, -7, 2.5, own.main)
        shine(c, -19, -17, 9, 14, 0.35, 0.38)
        c.fill(StoryBrush.box(-17, -38, 34, 6.5, 2.6), with: down(-38, -31.5, brass))
        c.fill(StoryBrush.box(-15, 18, 30, 5.8, 2.6), with: down(18, 24, brass))
        StoryBrush.dot(c, 0, 26, 3, StoryTone(248, 196, 84))
    }

    // MARK: A red packet and a mandarin

    private static let packetFlap = SkyInk.shape("M-25,-30.5 C-25,-34.5 -22.5,-37 -18.5,-37 L18.5,-37 C22.5,-37 25,-34.5 25,-30.5 L25,-19 C12,-8 -12,-8 -25,-19 Z")
    private static let packetFold = SkyInk.shape("M-25,-19 C-12,-8 12,-8 25,-19")
    private static let packetSeal: Path = SkyArt.petals(0, -11, 7, 5)
    private static let packetFlowers: Path = joined([SkyArt.petals(10, 20, 8, 5), SkyArt.petals(-3, 26, 5.4, 5), SkyArt.petals(15, 8, 4.4, 5)])
    static func packet(_ c: GraphicsContext, dark: Bool) {
        cord(c, -50, -37, dark: dark)
        let red: Stops = [(0, StoryTone(255, 112, 92)), (0.5, StoryTone(228, 42, 50)), (1, StoryTone(176, 18, 40))]
        c.fill(StoryBrush.box(-25, -37, 50, 74, 6.5), with: slant(-25, -37, 25, 37, red))
        c.stroke(StoryBrush.box(-21, -33, 42, 66, 4), with: .color(StoryTone(255, 216, 126).color(0.6)), lineWidth: 1.1)
        c.fill(packetFlap, with: down(-37, -9, [(0, StoryTone(255, 138, 112)), (1, StoryTone(238, 64, 62))]))
        line(c, packetFold, 1.1, StoryTone(150, 12, 34), 0.45)
        c.fill(SkyInk.circle(0, -11, 9.6), with: down(-21, -1, brass))
        c.fill(packetSeal, with: .color(StoryTone(196, 60, 44).color(0.85)))
        StoryBrush.dot(c, 0, -11, 1.8, StoryTone(255, 226, 140))
        c.fill(packetFlowers, with: .color(StoryTone(255, 218, 130).color(0.9)))
        shine(c, -13, -26, 11, 5, -0.1, 0.4)
    }

    private static let freckles: Path = joined((0..<13).map { index -> Path in
        let angle: Double = Double(index) * 2.4, away: Double = 27 * ((Double(index) + 0.6) / 13).squareRoot()
        return SkyInk.circle(cos(angle) * away, 13 + sin(angle) * away * 0.86, 0.9)
    })
    private static let mandarinStalk = SkyInk.shape("M0,-18 C0,-22 1,-26 4,-30")
    private static let mandarinLeaves: (Path, Path) = (SkyInk.shape("M2,-25 C10,-45 32,-48 45,-37 C36,-22 16,-17 2,-25 Z"), SkyInk.shape("M1,-24 C-6,-39 -22,-42 -33,-34 C-26,-22 -12,-18 1,-24 Z"))
    private static let mandarinRibs = SkyInk.shape("M4,-26 C16,-32 28,-36 40,-36.6 M-1,-25 C-10,-30 -20,-33 -29,-33.5")
    static func mandarin(_ c: GraphicsContext, small: Bool = false) {
        let peel: Stops = [(0, StoryTone(255, 214, 120)), (0.42, StoryTone(255, 166, 56)), (1, StoryTone(232, 104, 24))]
        c.fill(Path(ellipseIn: CGRect(x: -34, y: -20, width: 68, height: 62)), with: around(-9, -3, 50, peel))
        if !small { c.fill(freckles, with: .color(StoryTone(196, 84, 14).color(0.28))) }
        StoryBrush.oval(c, 0, -17, 5, 2, StoryTone(176, 82, 20), 0.5)
        line(c, mandarinStalk, 2.6, StoryTone(122, 92, 52))
        c.fill(mandarinLeaves.0, with: slant(4, -24, 40, -42, [(0, StoryTone(40, 132, 78)), (1, StoryTone(112, 196, 104))]))
        c.fill(mandarinLeaves.1, with: slant(0, -24, -32, -38, [(0, StoryTone(34, 120, 72)), (1, StoryTone(94, 180, 96))]))
        line(c, mandarinRibs, 0.9, StoryTone(226, 255, 214), 0.6)
        shine(c, -13, -2, 12, 7, -0.6, 0.6)
    }

    // MARK: Ketupat, a crescent, a lantern of brass and glass

    private static let ketupatLoops: (Path, Path) = (SkyInk.shape("M0,-50 C-5,-46 -4,-42 0,-40"), SkyInk.shape("M0,-50 C5,-46 4,-42 0,-40"))
    private static let weaveEdge: Path = StoryBrush.box(-26.5, -26.5, 53, 53, 6.5)
    private static let weaveSeams: Path = joined((1..<4).map { index -> Path in
        let at: Double = -26.5 + Double(index) * 13.25 - 0.5
        return joined([Path(CGRect(x: at, y: -26.5, width: 1, height: 53)), Path(CGRect(x: -26.5, y: at, width: 53, height: 1))])
    })
    private static let palmOver: Stops = [(0, StoryTone(112, 178, 72)), (0.42, StoryTone(190, 226, 118)), (1, StoryTone(104, 170, 66))]
    private static let palmUnder: Stops = [(0, StoryTone(70, 144, 62)), (0.42, StoryTone(142, 200, 92)), (1, StoryTone(62, 134, 58))]
    /// Rice in a woven parcel of young palm leaf.
    static func ketupat(_ c: GraphicsContext, swing: Double) {
        line(c, ketupatLoops.0, 1.8, StoryTone(96, 164, 70))
        line(c, ketupatLoops.1, 1.8, StoryTone(132, 192, 84))
        var left = Path(), right = Path()
        left.move(to: SkyInk.point(-2, 33))
        left.addCurve(to: SkyInk.point(-15 + swing * 5, 50), control1: SkyInk.point(-5, 40), control2: SkyInk.point(-12 + swing * 3, 43))
        right.move(to: SkyInk.point(2, 33))
        right.addCurve(to: SkyInk.point(11 + swing * 5, 49), control1: SkyInk.point(4, 41), control2: SkyInk.point(10 + swing * 3, 42))
        line(c, left, 4, StoryTone(104, 172, 74))
        line(c, right, 4, StoryTone(158, 206, 92))
        let turned: GraphicsContext = SkyInk.place(c, 0, -3, turn: Double.pi / 4)
        var woven = turned
        woven.clip(to: weaveEdge)
        let side: Double = 13.25
        for row in 0..<4 {
            for column in 0..<4 {
                let x: Double = -26.5 + Double(row) * side, y: Double = -26.5 + Double(column) * side
                let paint: GraphicsContext.Shading = (row + column) % 2 == 0 ? down(y, y + side, palmOver) : across(x, x + side, palmUnder)
                woven.fill(Path(CGRect(x: x, y: y, width: side + 0.3, height: side + 0.3)), with: paint)
            }
        }
        woven.fill(weaveSeams, with: .color(StoryTone(36, 92, 38).color(0.32)))
        turned.stroke(weaveEdge, with: .color(StoryTone(48, 112, 46).color(0.6)), lineWidth: 1)
        shine(c, -9, -20, 17, 9, -0.75, 0.42)
    }

    private static let horns: Path = SkyInk.circle(0, 0, 35).subtracting(SkyInk.circle(13, 0, 27.5))
    /// A golden crescent with a star on a thread of its own.
    static func crescent(_ c: GraphicsContext, swing: Double, dark: Bool) {
        cord(c, -50, -30, dark: dark)
        StoryBrush.glow(c, 0, 4, 52, StoryTone(255, 214, 110), dark ? 0.3 : 0.16)
        let turned: GraphicsContext = SkyInk.place(c, 0, 5, turn: -0.5)
        turned.fill(horns, with: slant(-30, -26, 14, 30, [(0, StoryTone(255, 246, 196)), (0.5, StoryTone(250, 206, 98)), (1, StoryTone(214, 146, 44))]))
        turned.stroke(horns, with: .color(StoryTone(190, 122, 30).color(0.45)), lineWidth: 0.9)
        let star: GraphicsContext = SkyInk.place(c, 12, -13, turn: swing * 0.16)
        cord(star, -8, 6, dark: dark)
        StoryBrush.star(star, 0, 17, 25, opacity: star.opacity)
        shine(c, -24, -4, 5, 14, 0.25, 0.55)
    }

    private static let roof = SkyInk.shape("M-15,-25 C-15,-35 -5,-35 0,-42 C5,-35 15,-35 15,-25 Z")
    private static let glass = SkyInk.shape("M-17,-21 L17,-21 L24,22 L-24,22 Z")
    private static let glassFire = SkyInk.shape("M0,-6 C5,2 6,7 4,12 C2.4,15.4 -2.4,15.4 -4,12 C-6,7 -5,2 0,-6 Z")
    private static let glassBars = SkyInk.shape("M-17,-21 L-24,22 M17,-21 L24,22 M-6,-21 L-8.5,22 M6,-21 L8.5,22")
    private static let glassArches = SkyInk.shape("M-18.6,-10 C-18.6,-20 -6.6,-20 -6.6,-10 M-6.6,-10 C-6.6,-20 6.6,-20 6.6,-10 M6.6,-10 C6.6,-20 18.6,-20 18.6,-10")
    private static let glassFoot = SkyInk.shape("M-18,26 L18,26 C19,32 24,33 25,38 L-25,38 C-24,33 -19,32 -18,26 Z")
    static func glassLantern(_ c: GraphicsContext, light: Double, dark: Bool) {
        c.stroke(SkyInk.circle(0, -45.5, 4), with: down(-50, -41, brass), lineWidth: 2)
        StoryBrush.glow(c, 0, 2, 54, StoryTone(255, 190, 90), (dark ? 0.42 : 0.2) * light)
        c.fill(roof, with: across(-15, 15, [(0, StoryTone(196, 128, 40)), (0.4, StoryTone(255, 232, 160)), (1, StoryTone(196, 128, 40))]))
        c.fill(glass, with: down(-21, 22, [(0, StoryTone(255, 214, 120)), (0.55, StoryTone(255, 244, 190)), (1, StoryTone(255, 178, 76))]))
        let bright = StoryTone(255, 255, 236)
        c.fill(glass, with: SkyInk.around(0, 6, 26, [(0, bright.color(0.95 * light)), (0.35, bright.color(0.48 * light)), (1, bright.color(0))]))
        c.fill(glassFire, with: down(-6, 15, [(0, StoryTone(255, 190, 70)), (1, StoryTone(255, 120, 40))]))
        line(c, glassBars, 2, StoryTone(206, 140, 48))
        line(c, glassArches, 1.3, StoryTone(206, 140, 48))
        c.fill(StoryBrush.box(-20, -26, 40, 6, 2.4), with: down(-26, -20, brass))
        c.fill(StoryBrush.box(-27, 20, 54, 6.6, 2.6), with: down(20, 26.6, brass))
        c.fill(glassFoot, with: down(26, 38, [(0, StoryTone(236, 184, 84)), (1, StoryTone(186, 118, 36))]))
    }

    // MARK: An oil lamp and a lotus

    private static let fire: (Path, Path) = (SkyInk.shape("M0,-40 C9,-25 12,-15 8,-6 C5,1 -5,1 -8,-6 C-12,-15 -8,-24 0,-40 Z"),
                                             SkyInk.shape("M0,-26 C5,-17 6.4,-11 4.4,-5.4 C2.8,-1.6 -2.8,-1.6 -4.4,-5.4 C-6.4,-11 -4.6,-16 0,-26 Z"))
    private static let bowl = SkyInk.shape("M-43,2 C-46,-3 -44,-7 -39,-6 C-22,-1 22,-1 39,-6 C44,-7 46,-3 43,2 C40,26 20,38 0,38 C-20,38 -40,26 -43,2 Z")
    private static let oil = SkyInk.shape("M-39,-3 C-22,-9 22,-9 39,-3 C24,5 -24,5 -39,-3 Z")
    private static let bowlRim = SkyInk.shape("M-41,-1.6 C-24,6.6 24,6.6 41,-1.6")
    private static let wick = SkyInk.shape("M0,-3 L0,-10")
    private static func bead(_ index: Int) -> CGPoint { SkyInk.point(Double(index) * 10.4, 13.5 - Double(index * index) * 0.62) }
    private static let beads: Path = joined((-3...3).map { SkyInk.circle(Double(bead($0).x), Double(bead($0).y), 2.3) })
    private static func bowlDrop(_ index: Int) -> Path {
        let x = Double(bead(index).x), y = Double(bead(index).y), i: Double = abs(Double(index))
        var path = Path()
        path.move(to: SkyInk.point(x, y + 5))
        path.addCurve(to: SkyInk.point(x, y + 15.5 - i * 1.6), control1: SkyInk.point(x - 4.4, y + 8), control2: SkyInk.point(x - 3, y + 14 - i))
        path.addCurve(to: SkyInk.point(x, y + 5), control1: SkyInk.point(x + 3, y + 14 - i), control2: SkyInk.point(x + 4.4, y + 8))
        path.closeSubpath()
        return path
    }
    private static let bowlDrops: (Path, Path) = (joined([bowlDrop(-2), bowlDrop(0), bowlDrop(2)]), joined([bowlDrop(-1), bowlDrop(1)]))
    /// `light` is how high its flame stands, `lean` how far the air bends it.
    static func lamp(_ c: GraphicsContext, light: Double, lean: Double, dark: Bool) {
        c.fill(bowl, with: down(-6, 38, [(0, StoryTone(246, 146, 88)), (0.45, StoryTone(218, 92, 58)), (1, StoryTone(150, 48, 46))]))
        c.fill(oil, with: down(-8, 3, [(0, StoryTone(112, 38, 40)), (1, StoryTone(182, 84, 48))]))
        line(c, bowlRim, 1.7, StoryTone(255, 214, 140), 0.95)
        c.fill(beads, with: .color(StoryTone(255, 218, 112).color()))
        c.fill(bowlDrops.0, with: .color(StoryTone(250, 120, 150).color(0.95)))
        c.fill(bowlDrops.1, with: .color(StoryTone(255, 206, 104).color(0.85)))
        line(c, wick, 2.4, StoryTone(104, 60, 44))
        StoryBrush.glow(c, 0, -22, 44, StoryTone(255, 190, 90), (dark ? 0.6 : 0.36) * light)
        var flame: GraphicsContext = SkyInk.place(c, 0, -7, turn: lean * 0.12)
        flame.scaleBy(x: CGFloat(SkyInk.mix(1.06, 0.97, light)), y: CGFloat(SkyInk.mix(0.8, 1, light)))
        flame.fill(fire.0, with: down(-40, 2, [(0, StoryTone(255, 176, 62)), (0.5, StoryTone(255, 214, 96)), (1, StoryTone(255, 128, 48))]))
        flame.fill(fire.1, with: down(-26, -2, [(0, StoryTone(255, 240, 176)), (1, StoryTone(255, 255, 236))]))
    }

    private struct Bloom { let tip: StoryTone, middle: StoryTone, foot: StoryTone }
    /// Pink, white and gold.
    private static let blooms: [Bloom] = [
        Bloom(tip: StoryTone(255, 238, 244), middle: StoryTone(252, 168, 198), foot: StoryTone(226, 92, 144)),
        Bloom(tip: StoryTone(255, 255, 255), middle: StoryTone(255, 236, 226), foot: StoryTone(246, 190, 172)),
        Bloom(tip: StoryTone(255, 246, 206), middle: StoryTone(255, 214, 120), foot: StoryTone(240, 160, 60)),
    ]
    private static let lotusPetal = SkyInk.shape("M0,0 C-15,-13 -13,-37 0,-52 C13,-37 15,-13 0,0 Z")
    private struct LotusLeaf { let turn: Double, size: Double, shade: Double }
    /// From the back to the front.
    private static let lotusLeaves: [LotusLeaf] = [
        LotusLeaf(turn: -1.36, size: 0.8, shade: 0.34), LotusLeaf(turn: 1.36, size: 0.8, shade: 0.34), LotusLeaf(turn: -0.42, size: 1.24, shade: 0.34),
        LotusLeaf(turn: 0.42, size: 1.24, shade: 0.34), LotusLeaf(turn: 0, size: 1.36, shade: 0.34),
        LotusLeaf(turn: -1.02, size: 1.04, shade: 0.14), LotusLeaf(turn: 1.02, size: 1.04, shade: 0.14), LotusLeaf(turn: -0.2, size: 1.12, shade: 0.14), LotusLeaf(turn: 0.2, size: 1.12, shade: 0.14),
        LotusLeaf(turn: -0.64, size: 0.98, shade: 0), LotusLeaf(turn: 0.64, size: 0.98, shade: 0), LotusLeaf(turn: 0, size: 0.92, shade: 0),
    ]
    /// `open` goes from a bud, 0, to a flower, 1.
    static func lotus(_ c: GraphicsContext, _ look: Int, open: Double, dark: Bool) {
        let own: Bloom = blooms[look % blooms.count]
        StoryBrush.oval(c, 0, 31, 33, 6.4, dark ? StoryTone(52, 128, 104) : StoryTone(96, 184, 140))
        StoryBrush.oval(c, 0, 29.4, 27, 4.4, dark ? StoryTone(80, 158, 124) : StoryTone(140, 212, 164))
        for leaf in lotusLeaves {
            let p: GraphicsContext = SkyInk.place(c, 0, 27, scale: leaf.size, turn: leaf.turn * SkyInk.mix(0.55, 1, open))
            p.fill(lotusPetal, with: down(-52, 0, [(0, own.tip.mixed(own.foot, leaf.shade)), (0.55, own.middle.mixed(own.foot, leaf.shade)), (1, own.foot)]))
            p.stroke(lotusPetal, with: .color(own.foot.color(0.5)), lineWidth: 0.7)
        }
        StoryBrush.glow(c, 0, 8, 26, StoryTone(255, 240, 180), 0.35)
    }

    // MARK: Marigolds and a peacock's feather

    private struct Sun { let heart: StoryTone, middle: StoryTone, rim: StoryTone }
    private static let suns: [Sun] = [Sun(heart: StoryTone(255, 232, 130), middle: StoryTone(255, 176, 44), rim: StoryTone(232, 110, 22)),
                                      Sun(heart: StoryTone(255, 250, 200), middle: StoryTone(255, 222, 90), rim: StoryTone(240, 170, 40))]
    private struct Ring { let away: Double, count: Int, size: Double, deep: Double }
    private static let rings: [Ring] = [Ring(away: 34, count: 15, size: 11.5, deep: 1), Ring(away: 25, count: 13, size: 10.4, deep: 0.72),
                                        Ring(away: 16, count: 10, size: 9, deep: 0.42), Ring(away: 7, count: 6, size: 7, deep: 0.12)]
    private static func ringPoint(_ number: Int, _ index: Int) -> CGPoint {
        let ring: Ring = rings[number]
        let angle: Double = Double(index) / Double(ring.count) * round + Double(number) * 0.33
        return SkyInk.point(cos(angle) * ring.away, sin(angle) * ring.away)
    }
    private static let ringPaths: [Path] = rings.indices.map { number -> Path in
        joined((0..<rings[number].count).map { index -> Path in
            let place: CGPoint = ringPoint(number, index)
            return SkyInk.circle(Double(place.x), Double(place.y), rings[number].size)
        })
    }
    /// A full flower head, orange or yellow.
    static func marigold(_ c: GraphicsContext, _ look: Int, small: Bool = false) {
        let own: Sun = suns[look % suns.count]
        for (number, ring) in rings.enumerated() {
            let tone: StoryTone = ring.deep > 0.5 ? own.middle.mixed(own.rim, (ring.deep - 0.5) * 2) : own.heart.mixed(own.middle, ring.deep * 2)
            guard !small else {
                c.fill(ringPaths[number], with: .color(tone.color()))
                continue
            }
            let light: StoryTone = tone.mixed(.white, 0.28), shade: StoryTone = tone.mixed(own.rim, 0.6)
            for index in 0..<ring.count {
                let x = Double(ringPoint(number, index).x), y = Double(ringPoint(number, index).y)
                c.fill(SkyInk.circle(x, y, ring.size), with: around(x * 0.88, y * 0.88 - 2, ring.size * 1.25, [(0, light), (0.6, tone), (1, shade)]))
            }
        }
        StoryBrush.dot(c, 0, 0, 4, own.heart.mixed(own.middle, 0.4))
    }
    private static let mangoLeaf = SkyInk.shape("M0,0 C-5,5 -5,14 0,21 C5,14 5,5 0,0 Z")
    /// Marigolds on a string with mango leaves at its end, as they hang over a door.
    static func garland(_ c: GraphicsContext, swing: Double, dark: Bool) {
        cord(c, -50, 30, dark: dark)
        for turn in [-0.62, 0.62, 0] {
            let leaf: GraphicsContext = SkyInk.place(c, 0, 31, turn: turn - swing * 0.12)
            leaf.fill(mangoLeaf, with: down(0, 21, [(0, StoryTone(46, 138, 80)), (1, StoryTone(118, 194, 100))]))
        }
        for index in 0..<4 {
            marigold(SkyInk.place(c, swing * Double(index) * 0.5, -35 + Double(index) * 21, scale: 0.265, turn: Double(index)), index, small: true)
        }
    }

    private static func quill(_ u: Double, _ sway: Double) -> CGPoint {
        let q: Double = 1 - u
        let bend: Double = 10 + sway * 2
        let a: Double = q * q * 13, b: Double = 2 * q * u * bend, d: Double = u * u * sway * 5
        return SkyInk.point(a + b + d, SkyInk.mix(50, -26, u))
    }
    private static func eye(_ k: Double) -> Path {
        var path = Path()
        path.move(to: SkyInk.point(0, -25 * k))
        path.addCurve(to: SkyInk.point(18 * k, 9 * k), control1: SkyInk.point(17 * k, -24 * k), control2: SkyInk.point(24 * k, -6 * k))
        path.addCurve(to: SkyInk.point(0, 25 * k), control1: SkyInk.point(13 * k, 20 * k), control2: SkyInk.point(5 * k, 24 * k))
        path.addCurve(to: SkyInk.point(-18 * k, 9 * k), control1: SkyInk.point(-5 * k, 24 * k), control2: SkyInk.point(-13 * k, 20 * k))
        path.addCurve(to: SkyInk.point(0, -25 * k), control1: SkyInk.point(-24 * k, -6 * k), control2: SkyInk.point(-17 * k, -24 * k))
        path.closeSubpath()
        return path
    }
    private static let eyes: (Path, Path, Path) = (eye(1), eye(0.74), eye(0.54))
    private static let pupil = SkyInk.shape("M0,-6 C6,-11 12,-5 10,1 C8,8 4,10 0,11 C-4,10 -8,8 -10,1 C-12,-5 -6,-11 0,-6 Z")
    /// `sway` bends it, about -2 to 2.
    static func feather(_ c: GraphicsContext, sway: Double, small: Bool = false) {
        let steps: Int = small ? 14 : 34
        for index in 0..<steps {
            let part: Double = Double(index) / Double(steps - 1)
            let u: Double = 0.1 + 0.72 * part
            let from: CGPoint = quill(u, sway)
            let long: Double = SkyInk.mix(8, 27, pow(u, 0.8)), rise: Double = SkyInk.mix(9, 17, u)
            var barbs = Path()
            for side in [-1.0, 1.0] {
                barbs.move(to: from)
                let out: Double = side * long
                barbs.addQuadCurve(to: SkyInk.point(Double(from.x) + out, Double(from.y) - rise), control: SkyInk.point(Double(from.x) + out * 0.62, Double(from.y) - rise * 0.35))
            }
            let green: StoryTone = StoryTone(70, 168, 92).mixed(StoryTone(30, 158, 148), u)
            line(c, barbs, small ? 3.4 : 1.5, green.mixed(StoryTone(180, 206, 96), 0.35 * SkyInk.chance(index, 3.1)), 0.85)
        }
        let top: CGPoint = quill(0.93, sway)
        let e: GraphicsContext = SkyInk.place(c, Double(top.x), Double(top.y) + 1, turn: sway * 0.05 - 0.04)
        e.fill(eyes.0, with: down(-25, 25, [(0, StoryTone(150, 206, 104)), (0.5, StoryTone(56, 176, 122)), (1, StoryTone(30, 140, 120))]))
        let gold: GraphicsContext = SkyInk.place(e, 0, 2)
        gold.fill(eyes.1, with: down(-18, 18, [(0, StoryTone(250, 206, 110)), (1, StoryTone(200, 126, 46))]))
        let blue: GraphicsContext = SkyInk.place(e, 0, 3)
        blue.fill(eyes.2, with: down(-14, 14, [(0, StoryTone(110, 236, 228)), (1, StoryTone(20, 160, 196))]))
        blue.fill(pupil, with: down(-8, 10, [(0, StoryTone(72, 84, 214)), (1, StoryTone(28, 24, 112))]))
        shine(blue, -6, -10, 6, 4, -0.4, 0.5)
        var stem = Path()
        stem.move(to: quill(0, sway))
        stem.addQuadCurve(to: quill(0.7, sway), control: quill(0.45, sway))
        line(c, stem, 1.7, StoryTone(226, 196, 120))
    }

    // MARK: A mooncake

    private static let cakeEdge: Path = {
        var path = Path()
        for step in 0..<96 {
            let angle: Double = Double(step) / 96 * round
            let away: Double = 37 + 4.4 * abs(cos(angle * 7))
            let point: CGPoint = SkyInk.point(cos(angle) * away, sin(angle) * away * 0.8)
            if step == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        path.closeSubpath()
        return path
    }()
    private static let cakeFlower: Path = {
        let petal = SkyInk.shape("M0,-7 C-6.6,-13 -5.4,-21 0,-24.5 C5.4,-21 6.6,-13 0,-7 Z")
        var all: Path = SkyInk.circle(0, 0, 5)
        for index in 0..<8 { all.addPath(petal.applying(CGAffineTransform(rotationAngle: Double(index) * round / 8))) }
        return all
    }()
    static func mooncake(_ c: GraphicsContext) {
        let crust: Stops = [(0, StoryTone(146, 72, 24)), (0.35, StoryTone(214, 130, 54)), (0.7, StoryTone(190, 104, 40)), (1, StoryTone(136, 64, 22))]
        for y in stride(from: 19.0, to: -5.0, by: -2.4) { SkyInk.place(c, 0, y).fill(cakeEdge, with: across(-41, 41, crust)) }
        var top: GraphicsContext = SkyInk.place(c, 0, -6)
        top.fill(cakeEdge, with: around(-8, -10, 50, [(0, StoryTone(255, 226, 150)), (0.55, StoryTone(240, 170, 84)), (1, StoryTone(208, 122, 48))]))
        top.scaleBy(x: 1, y: 0.8)
        line(top, SkyInk.circle(0, 0, 30), 1.8, StoryTone(156, 80, 26), 0.55)
        line(top, SkyInk.circle(0, 1.7, 30), 1.1, StoryTone(255, 240, 190), 0.6)
        line(SkyInk.place(top, 0, 1.5), cakeFlower, 1.6, StoryTone(255, 244, 200), 0.65)
        line(top, cakeFlower, 1.6, StoryTone(164, 86, 30), 0.7)
        shine(c, -15, -22, 13, 6, -0.3, 0.45)
    }

    // MARK: Ripe rice and a gong

    private struct Stalk { let x: Double, first: Double, second: Double, high: Double, endX: Double, endY: Double, grains: Int }
    private static let stalks: [Stalk] = [
        Stalk(x: -3, first: -22, second: -26, high: -52, endX: -42, endY: -14, grains: 11), Stalk(x: 0, first: -10, second: 4, high: -60, endX: 24, endY: -36, grains: 13),
        Stalk(x: 2, first: 2, second: 28, high: -30, endX: 46, endY: -2, grains: 10),
    ]
    private static func along(_ s: Stalk, _ u: Double, _ sway: Double) -> CGPoint {
        let q: Double = 1 - u
        let a: Double = q * q * q, b: Double = 3 * q * q * u, d: Double = 3 * q * u * u, e: Double = u * u * u
        let end: Double = s.endX + sway * 3
        let near: Double = a * s.x + b * s.first * 0.35, far: Double = d * s.second + e * end
        let low: Double = a * 50 + b * 8, high: Double = d * s.high + e * s.endY
        return SkyInk.point(near + far, low + high)
    }
    private static let grain = Path(ellipseIn: CGRect(x: -5.4, y: -2.7, width: 10.8, height: 5.4))
    private static let ripe: Stops = [(0, StoryTone(255, 240, 160)), (0.5, StoryTone(250, 204, 84)), (1, StoryTone(218, 146, 42))]
    /// Three ears of rice that bend with `sway`.
    static func rice(_ c: GraphicsContext, sway: Double, small: Bool = false) {
        var leaves = Path(), ribs = Path()
        leaves.move(to: SkyInk.point(2, 50))
        leaves.addCurve(to: SkyInk.point(-42 + sway, 2), control1: SkyInk.point(-6, 26), control2: SkyInk.point(-24, 6))
        leaves.addCurve(to: SkyInk.point(2, 50), control1: SkyInk.point(-24, 14), control2: SkyInk.point(-10, 28))
        leaves.closeSubpath()
        leaves.move(to: SkyInk.point(-1, 50))
        leaves.addCurve(to: SkyInk.point(41 + sway, 16), control1: SkyInk.point(8, 30), control2: SkyInk.point(24, 16))
        leaves.addCurve(to: SkyInk.point(-1, 50), control1: SkyInk.point(24, 24), control2: SkyInk.point(12, 34))
        leaves.closeSubpath()
        c.fill(leaves, with: down(50, 2, [(0, StoryTone(58, 140, 74)), (1, StoryTone(152, 202, 92))]))
        ribs.move(to: SkyInk.point(1, 46))
        ribs.addCurve(to: SkyInk.point(-36 + sway, 5), control1: SkyInk.point(-8, 28), control2: SkyInk.point(-22, 12))
        ribs.move(to: SkyInk.point(1, 47))
        ribs.addCurve(to: SkyInk.point(35 + sway, 18.5), control1: SkyInk.point(10, 34), control2: SkyInk.point(22, 23))
        if !small { line(c, ribs, 0.9, StoryTone(240, 255, 214), 0.48) }
        for stalk in stalks {
            var stem = Path()
            stem.move(to: along(stalk, 0, sway))
            for step in 1...20 { stem.addLine(to: along(stalk, Double(step) / 20, sway)) }
            line(c, stem, small ? 2.6 : 1.7, StoryTone(186, 176, 74))
            for index in 0..<stalk.grains {
                let u: Double = 0.48 + 0.52 * Double(index) / Double(stalk.grains - 1)
                let here: CGPoint = along(stalk, u, sway), before: CGPoint = along(stalk, max(0, u - 0.03), sway)
                let way: Double = atan2(Double(here.y - before.y), Double(here.x - before.x))
                for side in [-1.0, 1.0] {
                    let g: GraphicsContext = SkyInk.place(SkyInk.place(c, Double(here.x), Double(here.y), turn: way + side * 0.5), 4.6, side * 1.5)
                    if small { g.fill(grain, with: .color((side < 0 ? ripe[1].1 : ripe[1].1.mixed(ripe[2].1, 0.5)).color())) } else {
                        g.fill(grain, with: down(-3, 3, ripe))
                        g.stroke(grain, with: .color(StoryTone(190, 120, 34).color(0.4)), lineWidth: 0.5)
                    }
                }
            }
        }
    }

    private static let gongCords: (Path, Path) = (SkyInk.shape("M-15,-22 C-10,-34 -4,-42 0,-49"), SkyInk.shape("M15,-22 C10,-34 4,-42 0,-49"))
    static func gong(_ context: GraphicsContext) {
        line(context, gongCords.0, 2.4, StoryTone(214, 60, 60))
        line(context, gongCords.1, 2.4, StoryTone(236, 92, 78))
        let c: GraphicsContext = SkyInk.place(context, 0, 9)
        c.fill(SkyInk.circle(0, 0, 37), with: slant(-26, -30, 26, 32, [(0, StoryTone(255, 236, 166)), (0.5, StoryTone(222, 160, 66)), (1, StoryTone(150, 90, 34))]))
        c.fill(SkyInk.circle(0, 0, 32), with: around(-9, -11, 44, [(0, StoryTone(255, 224, 142)), (0.6, StoryTone(224, 160, 68)), (1, StoryTone(172, 106, 40))]))
        line(c, joined([SkyInk.circle(0, 0, 32), SkyInk.circle(0, 0, 23)]), 1.3, StoryTone(138, 78, 26), 0.45)
        line(c, SkyInk.circle(0, 1.3, 23), 1.3, StoryTone(255, 244, 200), 0.6)
        c.fill(SkyInk.circle(0, 0, 11.5), with: around(-4, -5, 16, [(0, StoryTone(255, 250, 214)), (0.5, StoryTone(246, 196, 96)), (1, StoryTone(176, 110, 42))]))
        shine(c, -14, -20, 13, 6, -0.7, 0.5)
    }

    // MARK: The hibiscus and the flag

    private static let hibiscusPetal = SkyInk.shape("M0,2 C-15,-5 -30,-23 -23,-37 C-19,-46 -9,-46 -5,-49 C-1,-51 3,-49 7,-48 C19,-46 27,-35 23,-25 C19,-13 10,-5 0,2 Z")
    private static let hibiscusVeins = SkyInk.shape("M0,-6 C-5,-18 -12,-28 -14,-37 M0,-6 C0,-20 1,-32 1,-42 M0,-6 C5,-16 12,-24 16,-32")
    private static let hibiscusStem = SkyInk.shape("M0,0 Q6,-16 25,-25")
    private static let pollen: (Path, Path) = {
        var many = Path(), few = Path()
        for index in 0..<12 {
            let u: Double = 0.5 + 0.42 * Double(index) / 11, q: Double = 1 - u, side: Double = index % 2 == 1 ? 1 : -1
            let a: Double = 2 * q * u, b: Double = u * u
            let x: Double = a * 6 + b * 25 + side * 3, y: Double = side * 3.3 - a * 16 - b * 25
            if index % 3 == 0 { few.addPath(SkyInk.circle(x, y, 1.8)) } else { many.addPath(SkyInk.circle(x, y, 1.8)) }
        }
        return (many, few)
    }()
    private static let stigmas: (Path, Path) = (SkyInk.shape("M25,-25 L27.5,-29 M25,-25 L30,-25.5 M25,-25 L28.6,-21.6"),
                                                joined([SkyInk.circle(27.5, -29, 1.9), SkyInk.circle(30, -25.5, 1.9), SkyInk.circle(28.6, -21.6, 1.9)]))
    /// The bunga raya, open or half open.
    static func hibiscus(_ c: GraphicsContext, open: Double, small: Bool = false) {
        let red: Stops = [(0, StoryTone(255, 132, 118)), (0.45, StoryTone(240, 62, 72)), (0.82, StoryTone(202, 24, 54)), (1, StoryTone(120, 6, 42))]
        for index in 0..<5 {
            var p: GraphicsContext = SkyInk.place(c, 0, 0, turn: Double(index) * round / 5 + 0.12)
            p.scaleBy(x: CGFloat(SkyInk.mix(0.6, 1, open)), y: CGFloat(SkyInk.mix(0.75, 1, open)))
            p.fill(hibiscusPetal, with: down(-50, 2, red))
            p.stroke(hibiscusPetal, with: .color(StoryTone(160, 12, 44).color(0.42)), lineWidth: 0.9)
            if !small { line(p, hibiscusVeins, 0.9, StoryTone(255, 190, 180), 0.35) }
        }
        StoryBrush.glow(c, 0, 0, 17, StoryTone(110, 0, 40), 0.75)
        line(c, hibiscusStem, 3, StoryTone(255, 196, 190))
        c.fill(pollen.0, with: .color(StoryTone(255, 220, 96).color()))
        c.fill(pollen.1, with: .color(StoryTone(255, 240, 160).color()))
        guard !small else { return }
        line(c, stigmas.0, 1, StoryTone(255, 190, 186))
        c.fill(stigmas.1, with: .color(StoryTone(214, 30, 56).color()))
    }

    private static let flagWide: Double = 82, flagHigh: Double = 41, flagLeft: Double = -39, flagTop: Double = -44
    private static func wave(_ u: Double, _ time: Double) -> Double { 3.4 * u * sin(u * 5.2 - time * 2.4) }
    /// A strip of the cloth between two heights, 0–1, as far from the pole as `far`.
    private static func strip(_ from: Double, _ to: Double, _ far: Double, _ time: Double) -> Path {
        var path = Path()
        let steps = 14
        for step in 0...steps {
            let u: Double = far * Double(step) / Double(steps)
            let point: CGPoint = SkyInk.point(flagLeft + u * flagWide, flagTop + from * flagHigh + wave(u, time))
            if step == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        for step in stride(from: steps, through: 0, by: -1) {
            let u: Double = far * Double(step) / Double(steps)
            path.addLine(to: SkyInk.point(flagLeft + u * flagWide, flagTop + to * flagHigh + wave(u, time)))
        }
        path.closeSubpath()
        return path
    }
    /// The whole flag without its pole, as it waves at this moment.
    static func cloth(_ time: Double) -> Path { strip(0, 1, 1, time) }
    private static let flagMoon: Path = SkyInk.circle(0, 0, 9).subtracting(SkyInk.circle(3.4, 0, 7.6))
    private static let flagStar: Path = {
        var path = Path()
        for step in 0..<28 {
            let angle: Double = Double(step) * Double.pi / 14 - Double.pi / 2, away: Double = step % 2 == 0 ? 7 : 3.5
            let point: CGPoint = SkyInk.point(7.4 + cos(angle) * away, sin(angle) * away)
            if step == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        path.closeSubpath()
        return path
    }()
    /// The Jalur Gemilang: fourteen stripes, the blue field over eight of them, the crescent and the star with fourteen points.
    /// Its pole fades out below, to where somebody holds it.
    static func flag(_ c: GraphicsContext, time: Double, pole: Double = 49) {
        c.fill(strip(0, 1, 1, time), with: .color(Color.white))
        var stripes = Path()
        for index in stride(from: 0, to: 14, by: 2) { stripes.addPath(strip(Double(index) / 14, Double(index + 1) / 14, 1, time)) }
        c.fill(stripes, with: .color(StoryTone(214, 30, 44).color()))
        c.fill(strip(0, 8.0 / 14, 16.0 / 28, time), with: .color(StoryTone(24, 48, 136).color()))
        let field: GraphicsContext = SkyInk.place(c, flagLeft + flagWide * 0.235, flagTop + flagHigh * 4 / 14 + wave(0.235, time))
        field.fill(flagMoon, with: .color(StoryTone(255, 208, 40).color()))
        field.fill(flagStar, with: .color(StoryTone(255, 208, 40).color()))
        // Light and shade where the wind folds it.
        var folds: [(Double, Color)] = []
        for step in 0...10 {
            let u: Double = Double(step) / 10
            let tilt: Double = cos(u * 5.2 - time * 2.4) * u
            folds.append((u, tilt > 0 ? StoryTone(20, 20, 60).color(0.2 * tilt) : Color.white.opacity(-0.3 * tilt)))
        }
        c.fill(strip(0, 1, 1, time), with: .linearGradient(SkyInk.gradient(folds), startPoint: CGPoint(x: flagLeft, y: 0), endPoint: CGPoint(x: flagLeft + flagWide, y: 0)))
        var staff = Path()
        staff.move(to: SkyInk.point(-40.4, -47))
        staff.addLine(to: SkyInk.point(-40.4, pole))
        let brassy = StoryTone(232, 176, 78)
        c.stroke(staff, with: SkyInk.down(-47, pole, [(0, StoryTone(255, 226, 130).color()), (0.6, brassy.color()), (1, brassy.color(0))]), style: SkyInk.line(3))
        StoryBrush.dot(c, -40.4, -47.5, 3, StoryTone(255, 226, 130))
    }

    // MARK: A fir tree, a glass ball, a present

    private struct Tier { let body: Path, snow: Path, top: Double, foot: Double, wide: Double, light: StoryTone }
    private static func tier(_ top: Double, _ foot: Double, _ w: Double, _ light: StoryTone) -> Tier {
        let upper: Double = SkyInk.mix(top, foot, 0.42), lower: Double = SkyInk.mix(top, foot, 0.8)
        func edge(_ path: inout Path) {
            path.addCurve(to: SkyInk.point(w * 0.36, foot + 1.6), control1: SkyInk.point(w * 0.76, foot + 6), control2: SkyInk.point(w * 0.5, foot + 5))
            path.addCurve(to: SkyInk.point(-w * 0.36, foot + 1.6), control1: SkyInk.point(w * 0.2, foot + 7), control2: SkyInk.point(-w * 0.2, foot + 7))
            path.addCurve(to: SkyInk.point(-w, foot), control1: SkyInk.point(-w * 0.5, foot + 5), control2: SkyInk.point(-w * 0.76, foot + 6))
        }
        var body = Path(), snow = Path()
        body.move(to: SkyInk.point(0, top))
        body.addCurve(to: SkyInk.point(w, foot), control1: SkyInk.point(w * 0.22, upper), control2: SkyInk.point(w * 0.62, lower))
        edge(&body)
        body.addCurve(to: SkyInk.point(0, top), control1: SkyInk.point(-w * 0.62, lower), control2: SkyInk.point(-w * 0.22, upper))
        body.closeSubpath()
        snow.move(to: SkyInk.point(w, foot))
        edge(&snow)
        return Tier(body: body, snow: snow, top: top, foot: foot, wide: w, light: light)
    }
    private static let tiers: [Tier] = [tier(-10, 32, 38, StoryTone(92, 190, 128)), tier(-26, 12, 30, StoryTone(92, 190, 128)), tier(-42, -8, 21, StoryTone(112, 206, 142))]
    private static let lights: [(Double, Double, Int)] = [(-16, 25, 0), (6, 27, 1), (21, 24, 2), (-9, 6, 1), (11, 5, 0), (-3, 16, 2), (3, -14, 2), (-6, -20, 0)]
    private static let lightTones: [StoryTone] = [StoryTone(255, 112, 104), StoryTone(255, 214, 96), StoryTone(132, 190, 255)]
    static func tree(_ c: GraphicsContext, time: Double, dark: Bool) {
        c.fill(StoryBrush.box(-5, 34, 10, 14, 2.5), with: across(-5, 5, [(0, StoryTone(150, 98, 62)), (1, StoryTone(108, 66, 42))]))
        for one in tiers {
            c.fill(one.body, with: slant(-one.wide, one.top, one.wide, one.foot, [(0, one.light), (0.5, StoryTone(46, 152, 100)), (1, StoryTone(20, 104, 76))]))
            line(c, one.snow, 2.3, .white, 0.92)
        }
        for (index, place) in lights.enumerated() {
            let tone: StoryTone = lightTones[place.2], on: Double = 0.62 + 0.38 * sin(time * 2.1 + Double(index) * 1.9)
            StoryBrush.glow(c, place.0, place.1, 8.5, tone, (dark ? 0.6 : 0.4) * on)
            StoryBrush.dot(c, place.0, place.1, 3, tone)
            StoryBrush.dot(c, place.0 - 0.9, place.1 - 1, 1, .white, 0.85)
        }
        StoryBrush.glow(c, 0, -43, 17, StoryTone(255, 224, 120), dark ? 0.5 : 0.35)
        StoryBrush.star(c, 0, -42, 22, opacity: c.opacity)
    }

    private struct Glass { let light: StoryTone, main: StoryTone, deep: StoryTone }
    /// Red, gold and blue.
    private static let glasses: [Glass] = [
        Glass(light: StoryTone(255, 150, 136), main: StoryTone(224, 44, 58), deep: StoryTone(134, 8, 38)), Glass(light: StoryTone(255, 240, 180), main: StoryTone(246, 190, 76), deep: StoryTone(186, 116, 30)),
        Glass(light: StoryTone(170, 210, 255), main: StoryTone(74, 130, 240), deep: StoryTone(30, 58, 156)),
    ]
    private static let ballBands = SkyInk.shape("M-44,1 Q0,11 44,1 M-44,17 Q0,28 44,17")
    private static let ballSparks: Path = joined((-3...3).map { index -> Path in
        let x: Double = Double(index) * 12, y: Double = 14.6 - x * x * 0.0052
        return OpeningSparkle().path(in: CGRect(x: x - 5.4, y: y - 5.4, width: 10.8, height: 10.8))
    })
    static func ball(_ c: GraphicsContext, _ look: Int, swing: Double, dark: Bool) {
        let own: Glass = glasses[look % glasses.count]
        cord(c, -50, -38, dark: dark)
        c.stroke(SkyInk.circle(0, -35, 3.6), with: .color(StoryTone(232, 178, 78).color()), lineWidth: 1.8)
        c.fill(StoryBrush.box(-7, -33, 14, 8, 2.2), with: across(-7, 7, brassRound))
        let globe: Path = SkyInk.circle(0, 8, 34)
        c.fill(globe, with: around(-11, -5, 52, [(0, own.light), (0.45, own.main), (1, own.deep)]))
        var inside = c
        inside.clip(to: globe)
        let turned: GraphicsContext = SkyInk.place(inside, swing * 4, 0)
        line(turned, ballBands, 1.7, StoryTone(255, 226, 150), 0.95)
        turned.fill(ballSparks, with: .color(StoryTone(255, 240, 196).color(0.95)))
        shine(c, -14, -8, 13, 8, -0.7, 0.85)
        shine(c, 13, 28, 14, 6, -0.5, 0.22)
    }

    private static let wraps: [(StoryTone, StoryTone)] = [(StoryTone(255, 134, 122), StoryTone(220, 46, 60)), (StoryTone(150, 214, 170), StoryTone(40, 142, 98)), (StoryTone(176, 168, 255), StoryTone(102, 90, 226))]
    private static let bow: (Path, Path) = {
        let loop = SkyInk.shape("M1,-21 C10,-42 30,-45 32,-33 C33,-24 16,-20 1,-21 Z"), fold = SkyInk.shape("M6,-23 C13,-34 24,-37 26,-32 C26,-27 16,-24 6,-23 Z")
        let mirrored = CGAffineTransform(scaleX: -1, y: 1)
        return (joined([loop, loop.applying(mirrored)]), joined([fold, fold.applying(mirrored)]))
    }()
    static func present(_ c: GraphicsContext, _ look: Int) {
        let own: (StoryTone, StoryTone) = wraps[look % wraps.count]
        let ribbon: Stops = [(0, StoryTone(246, 193, 87)), (0.4, StoryTone(255, 240, 178)), (1, StoryTone(234, 173, 68))]
        c.fill(StoryBrush.box(-31, -8, 62, 48, 5), with: slant(-31, -8, 31, 40, [(0, own.0.mixed(own.1, 0.35)), (1, own.1.mixed(StoryTone(40, 10, 40), 0.16))]))
        c.fill(Path(CGRect(x: -6.5, y: -8, width: 13, height: 48)), with: across(-6.5, 6.5, ribbon))
        c.fill(StoryBrush.box(-35, -20, 70, 15, 4.5), with: slant(-35, -20, 35, -5, [(0, own.0), (1, own.1)]))
        c.fill(Path(CGRect(x: -31, y: -5, width: 62, height: 2.6)), with: .color(StoryTone(80, 0, 30).color(0.16)))
        c.fill(Path(CGRect(x: -7.5, y: -20, width: 15, height: 15)), with: across(-7.5, 7.5, ribbon))
        c.fill(bow.0, with: down(-45, -20, [(0, StoryTone(255, 226, 140)), (1, StoryTone(226, 160, 58))]))
        c.fill(bow.1, with: .color(StoryTone(190, 120, 34).color(0.55)))
        c.fill(Path(ellipseIn: CGRect(x: -6, y: -27, width: 12, height: 10)), with: down(-27, -17, brass))
        shine(c, -22, -14, 11, 3.4, 0, 0.45)
    }
}

// MARK: - What drifts

/// Small things a festival lets fall, rise or twinkle, each about ten points long around its own middle.
enum FestivalMote: Equatable {
    case blossom, lantern, grain, leaf, sparkle
    /// Pink, orange, yellow or white.
    case petal(Int)
    case foil(Int)

    private static let petal = SkyInk.shape("M0,5.6 C-4.4,2.4 -4.4,-3.4 -1.2,-5.4 C-0.6,-5.7 -0.2,-5.3 0,-4.7 C0.2,-5.3 0.6,-5.7 1.2,-5.4 C4.4,-3.4 4.4,2.4 0,5.6 Z")
    private static let petals: [(StoryTone, StoryTone)] = [
        (StoryTone(255, 214, 228), StoryTone(246, 124, 168)), (StoryTone(255, 200, 96), StoryTone(236, 112, 24)), (StoryTone(255, 240, 160), StoryTone(246, 178, 44)), (StoryTone(255, 255, 255), StoryTone(250, 200, 206)),
    ]
    private static let blade = SkyInk.shape("M-6,0 C-3,-2.6 3,-2.6 6,0 C3,2 -3,2 -6,0 Z")
    private static let seed = Path(ellipseIn: CGRect(x: -4.6, y: -2.3, width: 9.2, height: 4.6))

    /// `flip`, -1 to 1, is how much of its face is seen; `color` is for a sparkle, which takes the page's.
    func draw(_ context: GraphicsContext, flip: Double, color: Color, dark: Bool) {
        var c = context
        switch self {
        case .blossom: SkyArt.blossom(SkyInk.place(c, 0, 0, scale: 0.27), dark: dark)
        case .lantern: SkyArt.lantern(SkyInk.place(c, 0, 0, scale: 0.34), flame: 0.9, dark: dark)
        case .foil(let look): SkyArt.foil(c, look, flip: flip, curled: false)
        case .sparkle: c.fill(OpeningSparkle().path(in: CGRect(x: -5, y: -5, width: 10, height: 10)), with: .color(color))
        case .petal(let look):
            let tones: (StoryTone, StoryTone) = FestivalMote.petals[look % FestivalMote.petals.count]
            c.scaleBy(x: CGFloat(SkyInk.mix(0.25, 1, abs(flip))), y: 1)
            c.fill(FestivalMote.petal, with: StoryBrush.fade(tones.0, tones.1, from: -5, to: 5))
        case .grain:
            c.fill(FestivalMote.seed, with: StoryBrush.fade(StoryTone(255, 236, 150), StoryTone(224, 156, 46), from: -2, to: 2))
        case .leaf:
            c.scaleBy(x: 1, y: CGFloat(SkyInk.mix(0.3, 1, abs(flip))))
            c.fill(FestivalMote.blade, with: StoryBrush.fade(StoryTone(150, 206, 110), StoryTone(62, 144, 76), from: -2, to: 2))
        }
    }
}
