import SwiftUI

/// The light behind the tabs' pages: the sky of the moment. It is strongest behind the large title and fades out before
/// the cards, so text and cards keep the system's own colours and contrast. While a tab is in view the light drifts,
/// slowly enough to feel alive rather than to be watched; at night in dark mode a few stars come out. Still with
/// Reduce Motion, Low Power Mode or Animations off, and plain with Reduce Transparency or Increase Contrast.

/// The sky's colours through the day: left, middle and right at midnight, six, noon and six in the evening, eased
/// between them and across midnight.
enum DaylightPalette {
    typealias Tone = (red: Double, green: Double, blue: Double)
    private static let night: [Tone] = [(0.27, 0.31, 0.76), (0.46, 0.33, 0.76), (0.22, 0.36, 0.76)]
    private static let dawn: [Tone] = [(0.98, 0.66, 0.46), (0.95, 0.58, 0.66), (0.62, 0.62, 0.94)]
    // Clear blue and lilac, with the sun's warmth at one side.
    private static let noon: [Tone] = [(0.40, 0.58, 0.98), (0.66, 0.62, 0.98), (0.98, 0.78, 0.58)]
    private static let dusk: [Tone] = [(0.98, 0.62, 0.34), (0.94, 0.44, 0.56), (0.56, 0.42, 0.88)]
    // The sun's gold turns brown on a dark page, so there the day goes from blue through violet to a rose evening.
    private static let darkDawn: [Tone] = [(0.66, 0.44, 0.76), (0.54, 0.42, 0.82), (0.34, 0.48, 0.88)]
    private static let darkNoon: [Tone] = [(0.26, 0.50, 0.92), (0.38, 0.46, 0.90), (0.58, 0.46, 0.84)]
    private static let darkDusk: [Tone] = [(0.74, 0.40, 0.62), (0.56, 0.36, 0.76), (0.34, 0.36, 0.84)]

    static func rgb(hour: Double, tab: Int, layer: Int, dark: Bool = false) -> (Double, Double, Double) {
        let byDay: [[Tone]] = [night, dawn, noon, dusk, night]
        let onDark: [[Tone]] = [night, darkDawn, darkNoon, darkDusk, night]
        let anchors: [[Tone]] = dark ? onDark : byDay
        let wrapped: Double = (hour.truncatingRemainder(dividingBy: 24) + 24).truncatingRemainder(dividingBy: 24)
        let segment = Int(wrapped / 6)
        let progress: Double = wrapped / 6 - Double(segment)
        let blend: Double = progress * progress * (3 - 2 * progress)
        // Each tab starts the same sky from a different place, so the pages are related but not the same.
        let place: Int = (min(max(layer, 0), 2) + min(max(tab, 0), 4)) % 3
        let from: Tone = anchors[segment][place], to: Tone = anchors[segment + 1][place]
        return (from.red + (to.red - from.red) * blend, from.green + (to.green - from.green) * blend, from.blue + (to.blue - from.blue) * blend)
    }

    /// Stars are out from seven in the evening to half past six.
    static func isNight(hour: Double) -> Bool { hour >= 19 || hour < 6.5 }
}

/// The drifting light itself: a mesh of the sky's three colours on iOS 18 and later, soft round glows before.
struct LivingSky: View {
    /// Left, middle and right of the sky.
    let colors: [Color]
    /// How strong the light is at the top, 0–1.
    let strength: Double
    let stars: Bool
    let moving: Bool

    private func color(_ index: Int) -> Color { colors.isEmpty ? Color.clear : colors[min(index, colors.count - 1)] }

    var body: some View {
        GeometryReader { proxy in
            let size: CGSize = proxy.size
            TimelineView(.animation(minimumInterval: 1.0 / 12.0, paused: !moving)) { context in
                // Read from the clock, so every page (and the opening) shows the same sky at the same moment, and a sky
                // that stops moving stays as it was.
                let time: Double = context.date.timeIntervalSinceReferenceDate
                ZStack(alignment: .top) {
                    light(size: size, time: time)
                    if stars { StarField(time: time).frame(height: size.height * 0.44).modifier(TiltDepth(points: -9)) }
                }
                .frame(width: size.width, height: size.height, alignment: .top)
            }
        }
    }

    @ViewBuilder private func light(size: CGSize, time: Double) -> some View {
        let sway: Double = sin(time * 0.13)
        let lift: Double = cos(time * 0.09)
        ZStack(alignment: .top) {
            if #available(iOS 18.0, *) {
                mesh(sway: Float(sway), lift: Float(lift))
                    .frame(width: size.width, height: size.height * 0.6)
            } else {
                glow(color(0), strength: strength, diameter: size.width * 1.2)
                    .position(x: size.width * CGFloat(0.12 + 0.06 * sway), y: size.height * 0.04)
                glow(color(2), strength: strength, diameter: size.width * 1.2)
                    .position(x: size.width * CGFloat(0.92 + 0.05 * lift), y: size.height * 0.06)
            }
            // A last trace of light low on the page, so the cards don't sit on an empty one.
            glow(color(1), strength: strength * 0.42, diameter: size.width * 1.1)
                .position(x: size.width * CGFloat(0.94 - 0.05 * sway), y: size.height * CGFloat(0.78 + 0.02 * lift))
        }
        .frame(width: size.width, height: size.height, alignment: .top)
    }

    @available(iOS 18.0, *)
    private func mesh(sway: Float, lift: Float) -> some View {
        let points: [SIMD2<Float>] = [
            SIMD2<Float>(0, 0), SIMD2<Float>(0.5 + 0.12 * sway, 0), SIMD2<Float>(1, 0),
            SIMD2<Float>(0, 0.42 + 0.10 * lift), SIMD2<Float>(0.5 - 0.14 * sway, 0.40 - 0.08 * lift), SIMD2<Float>(1, 0.46 - 0.09 * sway),
            SIMD2<Float>(0, 1), SIMD2<Float>(0.5, 1), SIMD2<Float>(1, 1),
        ]
        let left: Color = color(0), middle: Color = color(1), right: Color = color(2)
        return MeshGradient(width: 3, height: 3, points: points, colors: [
            left.opacity(strength), middle.opacity(strength * 0.82), right.opacity(strength),
            left.opacity(strength * 0.5), middle.opacity(strength * 0.34), right.opacity(strength * 0.56),
            left.opacity(0), middle.opacity(0), right.opacity(0),
        ])
    }

    private func glow(_ color: Color, strength: Double, diameter: CGFloat) -> some View {
        Circle()
            .fill(RadialGradient(colors: [color.opacity(strength), color.opacity(0)], center: .center, startRadius: 0, endRadius: diameter / 2))
            .frame(width: diameter, height: diameter)
    }
}

/// Now and then a star falls across the night sky: a thin streak, gone within a second.
struct FallingStar: View {
    @State private var along: Double = 0
    @State private var lane: Double = 0.5
    var body: some View {
        FallingStreak(along: along, lane: lane)
            .allowsHitTesting(false)
            .task {
                var wait: Double = 4
                while !Task.isCancelled {
                    do { try await Task.sleep(for: .seconds(wait)) } catch { return }
                    var still = Transaction(animation: nil)
                    still.disablesAnimations = true
                    withTransaction(still) { along = 0; lane = Double.random(in: 0...1) }
                    do { try await Task.sleep(for: .milliseconds(20)) } catch { return }
                    withAnimation(.easeOut(duration: 0.95)) { along = 1 }
                    wait = Double.random(in: 9...19)
                }
            }
    }
}
private struct FallingStreak: View, Animatable {
    var along: Double
    let lane: Double
    var animatableData: Double {
        get { along }
        set { along = newValue }
    }
    var body: some View {
        Canvas { context, size in
            guard along > 0.001, along < 0.999 else { return }
            // From the upper right towards the lower left, somewhere above the page's words.
            let start = CGPoint(x: size.width * CGFloat(0.55 + 0.5 * lane), y: size.height * CGFloat(0.02 + 0.06 * lane))
            let reach: CGFloat = size.width * 0.62
            let head = CGPoint(x: start.x - reach * CGFloat(along), y: start.y + reach * 0.42 * CGFloat(along))
            let tail: CGFloat = 96 * CGFloat(sin(along * Double.pi))
            let end = CGPoint(x: head.x + tail * 0.92, y: head.y - tail * 0.39)
            var line = Path()
            line.move(to: head)
            line.addLine(to: end)
            let shine: Double = sin(along * Double.pi)
            let light = Color(red: 1, green: 0.95, blue: 0.84)
            context.stroke(line, with: .linearGradient(Gradient(colors: [light.opacity(0.95 * shine), light.opacity(0)]), startPoint: head, endPoint: end),
                           style: StrokeStyle(lineWidth: 1.7, lineCap: .round))
            context.fill(Path(ellipseIn: CGRect(x: head.x - 1.6, y: head.y - 1.6, width: 3.2, height: 3.2)), with: .color(light.opacity(shine)))
        }
    }
}

/// A handful of stars, always in the same places, each twinkling at its own pace.
private struct StarField: View {
    let time: Double
    private static let count = 30
    /// A steady pseudo-random number from 0 to 1 for a star and a purpose.
    private static func unit(_ index: Int, _ salt: Int) -> Double {
        var value = UInt64(truncatingIfNeeded: index &* 73_856_093 ^ salt &* 19_349_663) &+ 0x9E37_79B9_7F4A_7C15
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        value = value ^ (value >> 31)
        return Double(value % 10_000) / 10_000
    }
    var body: some View {
        Canvas { context, size in
            for index in 0..<Self.count {
                let x: Double = Self.unit(index, 1) * Double(size.width)
                // Closer together near the top, thinning out towards the text.
                let depth: Double = Self.unit(index, 2)
                let y: Double = depth * depth * Double(size.height)
                let pulse: Double = 0.5 + 0.5 * sin(time * (0.35 + Self.unit(index, 3) * 0.7) + Self.unit(index, 4) * 6.283)
                let fade: Double = 1 - y / max(Double(size.height), 1)
                let alpha: Double = (0.18 + 0.55 * pulse) * (0.3 + 0.7 * fade)
                let side: Double = index % 7 == 0 ? 6.5 : 1.2 + Self.unit(index, 5) * 1.5
                let rect = CGRect(x: x - side / 2, y: y - side / 2, width: side, height: side)
                let shape: Path = index % 7 == 0 ? OpeningSparkle().path(in: rect) : Path(ellipseIn: rect)
                context.fill(shape, with: .color(Color(red: 1, green: 0.95, blue: 0.84).opacity(alpha)))
            }
        }
    }
}
