import SwiftUI

/// What happens over the page: the words of the Overview's moon, the card that greets the day's star, and the night sky for
/// a run of days worth stopping for. Each is told once, ends by itself or with one tap, and stands still with Reduce Motion
/// or Animations off.

// MARK: - What the moon says

/// The moon's words and the stars that fly from it. They are drawn over the page, because a list row cuts off whatever
/// leaves it.
struct MoonWordsLayer: View {
    @ObservedObject private var heart = MoonHeart.shared
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    var body: some View {
        GeometryReader { proxy in
            let origin: CGPoint = proxy.frame(in: .global).origin
            let moon: CGRect = (MoonStage.shared.moonFrame ?? .zero).offsetBy(dx: -origin.x, dy: -origin.y)
            let right: Bool = moon.midX > proxy.size.width / 2
            let side: Alignment = right ? .topTrailing : .topLeading
            ZStack(alignment: side) {
                Color.clear.allowsHitTesting(false)
                SparkBurst(beat: heart.sparks, reach: 66, count: 11, way: .up)
                    .position(x: moon.midX, y: moon.midY)
                    .allowsHitTesting(false)
                ZStack(alignment: side) {
                    if let words = heart.words {
                        bubble(words, tail: right ? proxy.size.width - 14 - moon.midX : moon.midX - 14, right: right)
                            .id(words)
                            .transition(coming(right: right))
                    }
                }
                .padding(.horizontal, 14)
                // Under the line below the moon.
                .offset(y: moon.maxY + 21)
            }
            .animation(reduceMotion ? nil : .spring(duration: 0.42, bounce: 0.3), value: heart.words)
        }
        .ignoresSafeArea()
        // Only an offer can be tapped; other words never stand in the way.
        .allowsHitTesting(heart.offer != nil)
        .accessibilityHidden(heart.offer == nil)
    }
    /// It grows out of its own tip.
    private func coming(right: Bool) -> AnyTransition {
        guard !reduceMotion else { return .opacity }
        let tip = UnitPoint(x: right ? 0.8 : 0.2, y: 0)
        return .asymmetric(insertion: AnyTransition.scale(scale: 0.4, anchor: tip).combined(with: .opacity).animation(.spring(duration: 0.42, bounce: 0.34)),
                           removal: AnyTransition.scale(scale: 0.75, anchor: tip).combined(with: .opacity).animation(.easeIn(duration: 0.16)))
    }
    private func bubble(_ words: String, tail: CGFloat, right: Bool) -> some View {
        let shape = MoonBubble(tail: tail, trailing: right)
        return VStack(spacing: 10) {
            EvenLines { Text(words.unbrokenAmounts) }
                .font(.subheadline.weight(.semibold)).monospacedDigit()
                .foregroundStyle(Color.primary)
            if let offer = heart.offer {
                Button { heart.accept() } label: {
                    Label(offer.button, systemImage: "play.fill")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(StarGold.onFill)
                        .padding(.horizontal, 26).frame(minHeight: 40)
                        .modifier(GoldCapsule(lit: 0.9))
                        .frame(minHeight: 44)
                        .contentShape(Capsule())
                }
                .buttonStyle(TilePressStyle())
                .accessibilityIdentifier("moon.offer")
            }
        }
            .padding(.horizontal, 16).padding(.vertical, 12)
            .padding(.top, MoonBubble.point)
            .background {
                // A line of the moon's own gold instead of a shadow, so it stands out from a white card as well.
                shape.fill(IslandTheme.card).overlay { shape.stroke(StarGold.thread, lineWidth: 1.5) }
            }
            .contentShape(shape)
            .onTapGesture { heart.accept() }
            .frame(maxWidth: 268, alignment: right ? .trailing : .leading)
    }
}

/// Words in as many lines as they need and no wider than that takes, so the last line is not left with a single word.
struct EvenLines: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { fit(proposal, subviews) }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let words = subviews.first else { return }
        words.place(at: CGPoint(x: bounds.minX, y: bounds.minY), proposal: ProposedViewSize(bounds.size))
    }
    private func fit(_ proposal: ProposedViewSize, _ subviews: Subviews) -> CGSize {
        guard let words = subviews.first else { return .zero }
        let whole: CGSize = words.sizeThatFits(.unspecified)
        guard let limit = proposal.width, limit.isFinite, limit > 0, whole.width > limit else { return whole }
        let tall: CGFloat = words.sizeThatFits(ProposedViewSize(width: limit, height: nil)).height
        var low: CGFloat = limit * 0.4
        var high: CGFloat = limit
        while high - low > 4 {
            let middle: CGFloat = (low + high) / 2
            let size: CGSize = words.sizeThatFits(ProposedViewSize(width: middle, height: nil))
            if size.height <= tall + 0.5 && size.width <= middle + 0.5 { high = middle } else { low = middle }
        }
        return CGSize(width: high.rounded(.up), height: tall)
    }
}

/// A rounded box with a small point on its upper edge, under the moon that speaks.
struct MoonBubble: Shape {
    static let point: CGFloat = 9
    /// How far its point is from the edge it is nearer to.
    var tail: CGFloat
    var trailing: Bool
    func path(in rect: CGRect) -> Path {
        let box = CGRect(x: rect.minX, y: rect.minY + Self.point, width: rect.width, height: max(0, rect.height - Self.point))
        let radius: CGFloat = min(20, box.height / 2, box.width / 2)
        let half: CGFloat = 9
        let wanted: CGFloat = trailing ? box.maxX - tail : box.minX + tail
        // Never on the round of a corner.
        let x: CGFloat = min(max(wanted, box.minX + radius + half), max(box.minX + radius + half, box.maxX - radius - half))
        var path = Path()
        path.move(to: CGPoint(x: box.minX + radius, y: box.minY))
        path.addLine(to: CGPoint(x: x - half, y: box.minY))
        path.addQuadCurve(to: CGPoint(x: x, y: rect.minY), control: CGPoint(x: x - 2.5, y: box.minY - 1))
        path.addQuadCurve(to: CGPoint(x: x + half, y: box.minY), control: CGPoint(x: x + 2.5, y: box.minY - 1))
        path.addLine(to: CGPoint(x: box.maxX - radius, y: box.minY))
        path.addArc(center: CGPoint(x: box.maxX - radius, y: box.minY + radius), radius: radius, startAngle: .degrees(-90), endAngle: .degrees(0), clockwise: false)
        path.addLine(to: CGPoint(x: box.maxX, y: box.maxY - radius))
        path.addArc(center: CGPoint(x: box.maxX - radius, y: box.maxY - radius), radius: radius, startAngle: .degrees(0), endAngle: .degrees(90), clockwise: false)
        path.addLine(to: CGPoint(x: box.minX + radius, y: box.maxY))
        path.addArc(center: CGPoint(x: box.minX + radius, y: box.maxY - radius), radius: radius, startAngle: .degrees(90), endAngle: .degrees(180), clockwise: false)
        path.addLine(to: CGPoint(x: box.minX, y: box.minY + radius))
        path.addArc(center: CGPoint(x: box.minX + radius, y: box.minY + radius), radius: radius, startAngle: .degrees(180), endAngle: .degrees(270), clockwise: false)
        path.closeSubpath()
        return path
    }
}

// MARK: - The day is written down

/// The card that greets the day's star, over everything on the main screen.
struct DayCardLayer: View {
    @ObservedObject private var stars = DailyStars.shared
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    var body: some View {
        ZStack(alignment: .bottom) {
            if let done = stars.card {
                MoonDusk { stars.closeCard() }
                DayCard(done: done) { stars.closeCard() }
                    .id(done.id)
                    .transition(MoonCard<EmptyView>.coming(still: reduceMotion))
            }
        }
        .animation(reduceMotion ? .easeOut(duration: 0.2) : .spring(duration: 0.55, bounce: 0.22), value: stars.card)
        .ignoresSafeArea()
    }
}

/// A card at the foot of the page with a window onto the sky above its words. The moon stands in that window and its stars
/// fly in it, and nothing leaves it: no moon and no star ever lies on a word, neither the page's nor the card's own. The
/// day's star, a goal and a finished week are all told this way.
struct MoonCard<Words: View>: View {
    static var moon: CGFloat { 152 }
    /// How high the window is, how far it keeps from the card's edge, and how round the card is.
    static var window: CGFloat { 192 }
    static var rim: CGFloat { 10 }
    static var corner: CGFloat { 44 }
    let mood: MoonMood
    var look: CGPoint = .zero
    let hops: Int
    /// Goes up when stars fly, and how many of them.
    let beat: Int
    let stars: Int
    @ViewBuilder let words: () -> Words
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        VStack(spacing: 0) {
            sky
            VStack(spacing: 0) { words() }
                .padding(.top, 20).padding(.horizontal, 12).padding(.bottom, 18)
        }
        .padding(Self.rim)
        .frame(maxWidth: 440)
        .background(IslandTheme.card, in: RoundedRectangle(cornerRadius: Self.corner, style: .continuous))
        .padding(.horizontal, 12).padding(.bottom, 14)
        .contentShape(Rectangle())
    }
    /// The same sky as behind the moon on the Home Screen, at this hour.
    private var sky: some View {
        let hour: Int = Calendar.app.component(.hour, from: Date())
        let dark: Bool = scheme == .dark
        return MoonFriend(mood: mood, size: Self.moon, hops: hops, high: 1.1, look: look)
            .offset(y: 6)
            .frame(maxWidth: .infinity).frame(height: Self.window)
            .background { MoonGlow(size: Self.window) }
            .background { StarFountain(beat: beat, count: stars, way: .window) }
            .background { WindowClouds(light: MoonSky.light(hour: hour, dark: dark)) }
            .background { MoonSky(hour: hour, dark: dark) }
            .clipShape(RoundedRectangle(cornerRadius: Self.corner - Self.rim, style: .continuous))
    }
    /// It comes up from below and goes down again.
    static func coming(still: Bool) -> AnyTransition {
        guard !still else { return .opacity }
        return .asymmetric(insertion: AnyTransition.offset(y: 480).animation(.spring(duration: 0.55, bounce: 0.22)),
                           removal: AnyTransition.offset(y: 480).animation(.easeIn(duration: 0.3)))
    }
}

/// Two clouds under the moon of a card's window and two small ones further off, so the sky beside it isn't empty.
private struct WindowClouds: View {
    let light: MoonSky.Light
    /// Where each stands (a part of the width, points above the lower edge), how wide it is and how clear.
    private static let row: [(x: Double, up: Double, wide: Double, clear: Double)] = [
        (0.09, 26, 152, 1), (0.94, 34, 130, 0.9), (0.2, 134, 58, 0.5), (0.83, 148, 46, 0.45),
    ]
    var body: some View {
        let strong: Double = light == .dusk ? 0.55 : 1
        Canvas { context, size in
            for one in Self.row {
                let place = SkyInk.place(context, Double(size.width) * one.x, Double(size.height) - one.up, scale: one.wide)
                SkyArt.cloud(place, strength: one.clear * strong, dark: light == .night)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Dusk behind a card, so that a white one needs no shadow on a white page.
struct MoonDusk: View {
    let tap: () -> Void
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        LinearGradient(stops: [
            Gradient.Stop(color: Color.black.opacity(0), location: 0.3),
            Gradient.Stop(color: Color.black.opacity(scheme == .dark ? 0.6 : 0.34), location: 1),
        ], startPoint: .top, endPoint: .bottom)
            .ignoresSafeArea()
            .contentShape(Rectangle())
            .onTapGesture(perform: tap)
            .accessibilityHidden(true)
            .transition(.opacity.animation(.easeOut(duration: 0.26)))
    }
}

/// A goal is reached, or a week's challenges are all met: the moon jumps for joy over a few words.
struct CheerCard: View {
    let message: String
    let close: () -> Void
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @State private var mood: MoonMood = .curious
    @State private var hops = 0
    @State private var beat = 0
    var body: some View {
        MoonCard(mood: mood, hops: hops, beat: beat, stars: 30) {
            EvenLines { Text(message) }.font(.title2.weight(.bold))
                .multilineTextAlignment(.center)
                .padding(.bottom, 4)
        }
        .onTapGesture(perform: close)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(message)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { close() }
        .accessibilityIdentifier("celebration.card")
        .task {
            do {
                if !reduceMotion { try await Task.sleep(for: .seconds(0.42)) }
                mood = .cheer
                hops += 1
                beat += 1
                Feedback.play(.reached)
                try await Task.sleep(for: .seconds(0.9))
                hops += 1
                try await Task.sleep(for: .seconds(2.3))
                close()
            } catch { return }
        }
    }
}

/// The week's stars are plucked one after another, today's lands among them, the days in a row go up by one, and the moon
/// jumps for joy.
private struct DayCard: View {
    let done: DayDone
    let close: () -> Void
    @Environment(\.locale) private var uiLocale
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @State private var landed = false
    @State private var counted: Int
    @State private var plucked: Int?
    @State private var beat = 0
    @State private var mood: MoonMood = .happy
    @State private var look = CGPoint(x: 0, y: 11)
    @State private var hops = 0

    init(done: DayDone, close: @escaping () -> Void) {
        self.done = done
        self.close = close
        _counted = State(initialValue: done.before)
    }
    private var week: [DayStar] {
        var week: [DayStar] = done.week
        if landed, week.indices.contains(done.place) { week[done.place] = .written }
        return week
    }
    var body: some View {
        let _ = uiLocale.identifier
        MoonCard(mood: mood, look: look, hops: hops, beat: beat, stars: done.best && done.run > 1 ? 30 : 16) {
            Text(StarWords.run(counted))
                .font(.title.weight(.bold)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.6)
                .contentTransition(reduceMotion ? .identity : .numericText(value: Double(counted)))
                .animation(reduceMotion ? nil : YueJiMotion.roll, value: counted)
            EvenLines { Text(StarWords.cheer(run: done.run, best: done.best, today: done.today)) }
                .font(.subheadline).foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.top, 5)
            WeekStars(week: week, place: done.place, width: 34, plucked: plucked, beat: beat)
                .padding(.top, 18)
        }
        .onTapGesture(perform: close)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(StarWords.run(done.run) + ". " + StarWords.cheer(run: done.run, best: done.best, today: done.today))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { close() }
        .accessibilityIdentifier("stars.dayCard")
        .task { await play() }
    }
    private func play() async {
        if UIAccessibility.isVoiceOverRunning {
            UIAccessibility.post(notification: .screenChanged, argument: StarWords.run(done.run))
        }
        guard !reduceMotion else {
            landed = true; counted = done.run; mood = .proud; look = .zero
            FeedbackSounds.shared.play(.moon); FeedbackHaptics.play(.landed)
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled { close() }
            return
        }
        let clock = ContinuousClock()
        let start = clock.now
        do {
            // The card comes to rest first.
            try await clock.sleep(until: start.advanced(by: .seconds(0.44)))
            let row: [Int] = done.week.indices.filter { $0 < done.place && done.week[$0].earned }
            FeedbackHaptics.play(.stars(row.count))
            for (order, index) in row.enumerated() {
                try await clock.sleep(until: start.advanced(by: .seconds(0.44 + DayDone.step * Double(order))))
                plucked = index
                FeedbackSounds.shared.play(FeedbackSounds.Cue.plucks[min(order, 7)], volume: 0.6)
            }
            try await clock.sleep(until: start.advanced(by: .seconds(0.44 + DayDone.step * Double(row.count))))
            plucked = nil
            try await clock.sleep(until: start.advanced(by: .seconds(0.44 + DayDone.lands(after: row.count))))
            landed = true
            beat += 1
            counted = done.run
            mood = .cheer
            look = .zero
            hops += 1
            FeedbackSounds.shared.play(FeedbackSounds.Cue.plucks[min(row.count, 7)], volume: 0.7)
            try await clock.sleep(until: start.advanced(by: .seconds(0.5 + DayDone.lands(after: row.count))))
            FeedbackSounds.shared.play(.moon, volume: 0.8)
            try await Task.sleep(for: .seconds(2.7))
            close()
        } catch { return }
    }
}

/// Small gold stars thrown up behind the moon that come down again and go out: a few for an ordinary day, more for the
/// longest run there has been.
struct StarFountain: View {
    /// Where they fly. In a card's `window` they keep low and wide, and its edge ends their way. In the `open` night they
    /// go high, and `floor` is how far under the middle one may come: the words begin a little lower.
    enum Way: Equatable {
        case window, open(floor: Double)
        /// How far to the sides they are thrown, how fast at least and how much faster at most, and how hard they fall.
        var spread: Double { self == .window ? 2.6 : 1.9 }
        var slow: Double { self == .window ? 170 : 330 }
        var more: Double { self == .window ? 150 : 250 }
        var fall: Double { self == .window ? 230 : 430 }
        /// How clearly a star is seen so far under the middle, 1 to 0.
        func light(_ under: Double) -> Double {
            guard case .open(let floor) = self else { return 1 }
            return min(1, max(0, (floor - under) / 46))
        }
    }
    /// Goes up each time.
    let beat: Int
    var count = 16
    let way: Way
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @State private var time: Double = 0
    private static let length: Double = 1.7
    var body: some View {
        FountainDrawing(time: time, count: count, way: way)
            .frame(width: way == .window ? nil : 400, height: way == .window ? nil : 560)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .onChange(of: beat) { _, _ in
                guard !reduceMotion else { return }
                var still = Transaction(animation: nil)
                still.disablesAnimations = true
                withTransaction(still) { time = 0 }
                withAnimation(.linear(duration: Self.length)) { time = Self.length }
            }
    }
}
private struct FountainDrawing: View, Animatable {
    var time: Double
    let count: Int
    let way: StarFountain.Way
    var animatableData: Double {
        get { time }
        set { time = newValue }
    }
    /// A fraction that looks like chance but is the same every time.
    private static func chance(_ index: Int, _ salt: Double) -> Double {
        let value: Double = (Double(index) + 1) * 0.618_033_988 * salt
        return value - value.rounded(.down)
    }
    var body: some View {
        Canvas { context, size in
            guard time > 0.001, time < 1.699 else { return }
            for index in 0..<count {
                let born: Double = 0.12 * Self.chance(index, 3.1)
                let age: Double = time - born
                guard age > 0 else { continue }
                let aim: Double = (Self.chance(index, 1) - 0.5) * way.spread
                let speed: Double = way.slow + way.more * Self.chance(index, 2.3)
                let x: Double = Double(size.width) / 2 + sin(aim) * speed * age * 0.82
                let y: Double = Double(size.height) / 2 - cos(aim) * speed * age + way.fall * age * age
                let out: Double = min(1, max(0, (1.56 - time) / 0.5)) * way.light(y - Double(size.height) / 2)
                guard out > 0.01 else { continue }
                let small: Bool = index % 3 == 2
                let place = CGPoint(x: x, y: y)
                if small {
                    let dot: CGFloat = 5
                    context.fill(Path(ellipseIn: CGRect(x: place.x - dot / 2, y: place.y - dot / 2, width: dot, height: dot)),
                                 with: .color(StarGold.deep.opacity(out)))
                } else {
                    let grown: Double = min(1, age / 0.16)
                    StarGold.draw(in: context, at: place, size: CGFloat((13 + 11 * Self.chance(index, 4.7)) * grown),
                                  turn: age * (index % 2 == 0 ? 260 : -220), opacity: out)
                }
            }
        }
    }
}

// MARK: - The figures that stars make

/// What a run of days draws in the sky, one star for each day: seven make the Big Dipper, thirty a crescent, fifty a star,
/// a hundred and more a full moon.
struct StarFigure: Equatable {
    /// Around the middle, in points on a screen 402 wide.
    let places: [CGPoint]
    /// Where each goes when the moon has come: the crescent's run around it like a string of lights, the others open into
    /// a ring.
    let wide: [CGPoint]
    /// Stars tied together by a line, each with the one named by its number here.
    let lines: [Int]
    /// The Dipper stays in the sky; the others move aside for the moon.
    let stays: Bool
    let star: CGFloat

    /// No more than this are drawn, however long the run.
    static let most = 365
    /// The outline of the smiling moon itself as it sits here, leaning a little: close to its edge, and further out. Both
    /// begin at its upper tip and run down its back.
    private static let edge: [(Double, Double)] = [
        (-21, -112), (-48, -103), (-71, -89), (-91, -70), (-106, -47), (-115, -20), (-118, 7), (-113, 34), (-102, 60), (-86, 82),
        (-65, 100), (-40, 112), (-12, 117), (15, 116), (42, 109), (66, 95), (86, 76), (102, 53), (111, 28), (114, 0),
        (98, -16), (78, 4), (54, 16), (26, 17), (1, 7), (-18, -13), (-26, -39), (-20, -66), (-3, -87), (6, -110),
    ]
    private static let around: [(Double, Double)] = [
        (-24, -129), (-54, -119), (-81, -103), (-103, -81), (-120, -55), (-131, -26), (-134, 5), (-130, 36), (-119, 65), (-101, 90),
        (-78, 111), (-50, 126), (-20, 133), (11, 133), (42, 127), (70, 113), (94, 93), (112, 69), (125, 40), (131, 9),
        (125, -21), (99, -33), (74, -15), (48, 0), (17, -3), (-5, -24), (-7, -54), (12, -78), (25, -105), (7, -128),
    ]

    init(days: Int) {
        switch days {
        case ..<10:
            // Alkaid, Mizar, Alioth, Megrez, Phecda, Merak, Dubhe, and back to Megrez.
            let sky: [(Double, Double)] = [(-142, -14), (-92, -45), (-49, -36), (0, -18), (9, 37), (88, 42), (102, -21)]
            places = sky.map { CGPoint(x: $0.0, y: $0.1) }
            wide = places
            lines = [0, 1, 2, 3, 4, 5, 6, 3]
            stays = true
            star = 26
        case 10..<40:
            places = Self.edge.map { CGPoint(x: $0.0, y: $0.1) }
            wide = Self.around.map { CGPoint(x: $0.0, y: $0.1) }
            lines = []
            stays = false
            star = 20
        case 40..<80:
            places = Self.outline(50)
            wide = Self.opened(places)
            lines = []
            stays = false
            star = 16
        default:
            // As seeds stand in a sunflower: evenly, whatever their number.
            let count: Int = min(days, Self.most)
            places = (0..<count).map { index in
                let angle: Double = Double(index) * 2.399_963
                let away: Double = 124 * ((Double(index) + 0.5) / Double(count)).squareRoot()
                return CGPoint(x: away * cos(angle), y: away * sin(angle))
            }
            wide = Self.opened(places)
            lines = []
            stays = false
            star = count > 150 ? 11 : 16
        }
    }
    private static func opened(_ places: [CGPoint]) -> [CGPoint] { places.map { CGPoint(x: $0.x * 1.42, y: $0.y * 1.42) } }
    /// So many places evenly along the edge of the day's own star.
    private static func outline(_ count: Int) -> [CGPoint] {
        let edge: Path = StarShape.drawing
        return (0..<count).compactMap { index -> CGPoint? in
            let part: CGFloat = CGFloat(index) / CGFloat(count)
            guard let point = edge.trimmedPath(from: 0, to: max(0.0005, part)).currentPoint else { return nil }
            return CGPoint(x: (point.x - 50) * 2.5, y: (point.y - 56.5) * 2.5)
        }
    }
}

extension StarWords {
    /// What the stars of a run make together.
    static func figure(_ days: Int) -> String {
        switch days {
        case 7: return tr("七颗星，每天一颗，连成了北斗。", "Seven stars, one for each day. Together they make the Big Dipper.", "Tujuh bintang, satu untuk setiap hari. Bersama-sama ia menjadi Biduk.")
        case 30: return tr("三十颗星，每天一颗，连成了一弯月亮。", "Thirty stars, one for each day you wrote down. Together they make a moon.", "Tiga puluh bintang, satu untuk setiap hari yang dicatat. Bersama-sama ia menjadi bulan.")
        case 50: return tr("五十颗星，每天一颗，连成了一颗大星星。", "Fifty stars, one for each day. Together they make one great star.", "Lima puluh bintang, satu untuk setiap hari. Bersama-sama ia menjadi sebutir bintang besar.")
        case 100: return tr("一百颗星，每天一颗，聚成了一轮满月。", "A hundred stars, one for each day. Together they make a full moon.", "Seratus bintang, satu untuk setiap hari. Bersama-sama ia menjadi bulan penuh.")
        case 365: return tr("整整一年，一天都没漏。你和月亮一起绕了太阳一圈。", "A whole year without a missing day. You and the moon have been all the way around the sun.", "Setahun penuh tanpa hari yang tertinggal. Anda dan bulan sudah mengelilingi matahari.")
        default: return tr("\(days) 颗星，每天一颗。", LocalizedPhrase("\(days) stars, one for each day you wrote down."), "\(days) bintang, satu untuk setiap hari yang dicatat.")
        }
    }
    static var inARow: String { tr("天，一天不漏", "days in a row", "hari berturut-turut") }
}

// MARK: - A night sky for a long run

struct MilestoneLayer: View {
    @ObservedObject private var stars = DailyStars.shared
    var body: some View {
        ZStack {
            if let days = stars.milestone {
                MilestoneView(days: days) { stars.closeMilestone() }
                    .id(days)
                    .transition(.opacity.animation(.easeInOut(duration: 0.36)))
            }
        }
        .animation(.easeInOut(duration: 0.36), value: stars.milestone)
        .ignoresSafeArea()
    }
}

/// Stars fly in from all around, one for each day, and draw their figure. As the last one arrives the moon wakes among
/// them and jumps, and the words come in.
struct MilestoneView: View {
    let days: Int
    let close: () -> Void
    private let figure: StarFigure
    @Environment(\.locale) private var uiLocale
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @State private var began = Date()
    @State private var moonHere = false
    @State private var awake = false
    @State private var mood: MoonMood = .sleepy
    @State private var hops = 0
    @State private var told = false
    @State private var beat = 0

    init(days: Int, close: @escaping () -> Void) {
        self.days = days
        self.close = close
        figure = StarFigure(days: days)
    }

    var body: some View {
        let _ = uiLocale.identifier
        GeometryReader { proxy in
            let size: CGSize = proxy.size
            let small: Bool = size.height < 740
            let scale: CGFloat = min(size.width / 402, size.height / 800, 1.25)
            let middle = CGPoint(x: size.width / 2, y: size.height * (small ? 0.36 : 0.395))
            let text: CGFloat = middle.y + (figure.stays ? 194 : 206) * scale
            ZStack {
                RadialGradient(colors: MilestoneSky.colors, center: UnitPoint(x: 0.5, y: 0.42), startRadius: 0, endRadius: size.height * 0.62)
                TimelineView(.animation(paused: reduceMotion)) { moment in
                    let time: Double = reduceMotion ? 9 : moment.date.timeIntervalSince(began)
                    Canvas { context, area in
                        MilestoneSky.draw(figure, time: time, middle: middle, scale: scale, words: text, in: context, size: area)
                    }
                }
                StarFountain(beat: beat, count: 30, way: .open(floor: Double(text - moonPlace(middle, scale: scale).y) - 14)).position(moonPlace(middle, scale: scale))
                MoonFriend(mood: mood, size: (figure.stays ? 196 : 262) * scale, hops: hops, high: 1.1, star: awake)
                    .background { MoonGlow(size: (figure.stays ? 230 : 310) * scale).opacity(awake ? 0.8 : 0.35) }
                    .scaleEffect(moonHere ? 1 : 0.8)
                    .opacity(moonHere ? 1 : 0)
                    .moonTap { if awake { hops += 1; Feedback.play(.moon) } }
                    .position(moonPlace(middle, scale: scale))
                words(size, from: text, small: small)
            }
            .frame(width: size.width, height: size.height)
        }
        // A night sky is dark whatever the page is.
        .environment(\.colorScheme, .dark)
        .contentShape(Rectangle())
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("stars.milestone")
        .accessibilityAddTraits(.isModal)
        .statusBarHidden()
        .task { await play() }
    }
    /// Under the Dipper, or in the middle of the figure.
    private func moonPlace(_ middle: CGPoint, scale: CGFloat) -> CGPoint {
        CGPoint(x: middle.x, y: middle.y + (figure.stays ? 62 : -4) * scale)
    }
    private func words(_ size: CGSize, from top: CGFloat, small: Bool) -> some View {
        VStack(spacing: 0) {
            Spacer(minLength: top)
            VStack(spacing: small ? 3 : 6) {
                Text(String(days)).font(.system(size: small ? 54 : 66, weight: .heavy)).foregroundStyle(StarGold.middle)
                    .scaleEffect(told ? 1 : 0.5).opacity(told ? 1 : 0)
                    .animation(reduceMotion ? nil : .spring(duration: 0.55, bounce: 0.36), value: told)
                Text(StarWords.inARow).font(.title2.weight(.bold)).foregroundStyle(Color.white)
                    .modifier(MilestoneWords(told: told, order: 1))
                EvenLines { Text(StarWords.figure(days)) }.font(.body).foregroundStyle(MilestoneSky.words)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 34).padding(.top, 2)
                    .modifier(MilestoneWords(told: told, order: 2))
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 12)
            Button(action: close) {
                Text(tr("继续", "Continue", "Teruskan"))
                    .font(.headline).foregroundStyle(StarGold.onFill)
                    .frame(maxWidth: 360, minHeight: 52)
                    .modifier(GoldCapsule(lit: told ? 1 : nil))
                    .contentShape(Capsule())
            }
            .buttonStyle(TilePressStyle())
            .padding(.horizontal, 28).padding(.bottom, small ? 22 : 40)
            .modifier(MilestoneWords(told: told, order: 3))
            .accessibilityIdentifier("stars.milestone.continue")
        }
        .dynamicTypeSize(...(small ? DynamicTypeSize.large : DynamicTypeSize.xxxLarge))
        .frame(width: size.width, height: size.height)
    }
    private func play() async {
        began = Date()
        guard !reduceMotion else {
            moonHere = true; awake = true; mood = .cheer; told = true
            Feedback.play(.reached)
            return
        }
        let clock = ContinuousClock()
        let start = clock.now
        func until(_ seconds: Double) async throws { try await clock.sleep(until: start.advanced(by: .seconds(seconds))) }
        do {
            // One note for each star of the Dipper as it takes its place; a scale for the many of a longer run.
            let notes: Int = figure.stays ? figure.places.count : 8
            let first: Double = figure.stays ? MilestoneSky.arrival(0, of: figure) : 0.75
            for note in 0..<notes {
                try await until(first + 0.19 * Double(note))
                FeedbackSounds.shared.play(FeedbackSounds.Cue.plucks[min(note, 7)], volume: 0.5)
                FeedbackHaptics.play(.tick(0.1 + 0.08 * Double(note)))
            }
            try await until(2.48)
            Feedback.sample(.reached)
            withAnimation(.spring(duration: 0.6, bounce: 0.3)) { moonHere = true }
            try await until(3)
            // It opens its eyes and finds its star.
            mood = .curious
            awake = true
            try await until(3.42)
            mood = .cheer
            hops += 1
            beat += 1
            told = true
            if UIAccessibility.isVoiceOverRunning {
                UIAccessibility.post(notification: .announcement, argument: StarWords.run(days) + ". " + StarWords.figure(days))
            }
            try await until(4.4)
            hops += 1
            try await until(6)
            mood = .proud
        } catch { return }
    }
}
private struct MilestoneWords: ViewModifier {
    let told: Bool
    let order: Int
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    func body(content: Content) -> some View {
        content
            .offset(y: told || reduceMotion ? 0 : 16)
            .opacity(told ? 1 : 0)
            .animation(reduceMotion ? nil : .spring(duration: 0.55, bounce: 0.1).delay(Double(order) * 0.13), value: told)
    }
}

/// The sky of a long run, for a moment in seconds.
enum MilestoneSky {
    /// From where its light is outwards.
    static let colors: [Color] = [Color(red: 36 / 255, green: 67 / 255, blue: 168 / 255), Color(red: 11 / 255, green: 26 / 255, blue: 92 / 255),
                                  Color(red: 5 / 255, green: 11 / 255, blue: 48 / 255)]
    /// Words on it that matter less than the white ones.
    static let words = Color(red: 203 / 255, green: 214 / 255, blue: 1)
    private static let flight: Double = 0.85
    /// When the last star is in place and all of them flash.
    private static let flash: Double = 2.58
    /// Between one star setting out and the next, so that any number of them arrive in the same time.
    private static func apart(_ figure: StarFigure) -> Double {
        figure.stays ? 0.19 : 1.35 / Double(max(1, figure.places.count - 1))
    }
    /// When a star is in its place.
    static func arrival(_ index: Int, of figure: StarFigure) -> Double { 0.25 + apart(figure) * Double(index) + flight }

    /// `words` is where the words begin; no star stands behind them.
    static func draw(_ figure: StarFigure, time: Double, middle: CGPoint, scale: CGFloat, words: CGFloat, in context: GraphicsContext, size: CGSize) {
        dust(time: time, words: words, in: context, size: size)
        let lift: CGFloat = figure.stays ? -128 * scale : 0
        let opened: Double = figure.stays ? 0 : min(1, max(0, (time - 2.55) / 0.7))
        let away: Double = 1 - (1 - opened) * (1 - opened)
        // All of them swell for a moment as the last one arrives.
        let swell: Double = 1 + 0.5 * max(0, 1 - abs(time - 2.5) / 0.22)
        func home(_ index: Int) -> CGPoint {
            let near: CGPoint = figure.places[index], far: CGPoint = figure.wide[index]
            let x: CGFloat = near.x + (far.x - near.x) * CGFloat(away)
            let y: CGFloat = near.y + (far.y - near.y) * CGFloat(away)
            return CGPoint(x: middle.x + x * scale, y: middle.y + lift + y * scale)
        }
        lines(figure, time: time, home: home, in: context)
        for index in figure.places.indices {
            let part: Double = min(1, max(0, (time - 0.25 - apart(figure) * Double(index)) / flight))
            guard part > 0 else { continue }
            let eased: Double = 1 - pow(1 - part, 3)
            let angle: Double = Double(index) * 2.399_963
            let from = CGPoint(x: middle.x + 420 * CGFloat(cos(angle)) * scale, y: middle.y + 560 * CGFloat(sin(angle)) * scale)
            let to: CGPoint = home(index)
            let place = CGPoint(x: from.x + (to.x - from.x) * CGFloat(eased), y: from.y + (to.y - from.y) * CGFloat(eased))
            let varied: CGFloat = figure.star * scale * (0.9 + 0.16 * CGFloat(index % 3))
            let twinkle: Double = 0.4 * opened * abs(sin(time * 1.4 + Double(index)))
            StarGold.draw(in: context, at: place, size: varied * CGFloat(swell) * CGFloat(1 - 0.25 * opened),
                          turn: (1 - eased) * 290 + 6 * sin(time * 2 + Double(index)), opacity: min(1, part * 2) * (1 - twinkle))
        }
        light(time: time, middle: CGPoint(x: middle.x, y: middle.y + lift), scale: scale, in: context, size: size)
    }
    /// Far stars that were always there, down to where the words begin.
    static func dust(time: Double, words: CGFloat, in context: GraphicsContext, size: CGSize) {
        for index in 0..<54 {
            let x: Double = (Double(index) * 137.5).truncatingRemainder(dividingBy: Double(max(1, size.width)))
            let y: Double = (Double(index) * 89.3).truncatingRemainder(dividingBy: Double(max(1, size.height)))
            guard y < Double(words) - 8 else { continue }
            let radius: Double = 0.6 + Double(index % 5) * 0.3
            let light: Double = 0.25 + 0.3 * abs(sin(time * 0.9 + Double(index)))
            context.fill(Path(ellipseIn: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)), with: .color(Color.white.opacity(light)))
        }
    }
    /// The Dipper's lines are drawn from star to star as each arrives.
    private static func lines(_ figure: StarFigure, time: Double, home: (Int) -> CGPoint, in context: GraphicsContext) {
        guard figure.lines.count > 1 else { return }
        for step in 1..<figure.lines.count {
            let from: Int = figure.lines[step - 1], to: Int = figure.lines[step]
            let begins: Double = arrival(max(from, to), of: figure) - 0.12
            let part: Double = min(1, max(0, (time - begins) / 0.3))
            guard part > 0 else { continue }
            let a: CGPoint = home(from), b: CGPoint = home(to)
            var line = Path()
            line.move(to: a)
            line.addLine(to: CGPoint(x: a.x + (b.x - a.x) * CGFloat(part), y: a.y + (b.y - a.y) * CGFloat(part)))
            context.stroke(line, with: .color(StarGold.middle.opacity(0.55)), style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
        }
    }
    /// The moment they are one.
    private static func light(time: Double, middle: CGPoint, scale: CGFloat, in context: GraphicsContext, size: CGSize) {
        let much: Double = max(0, 1 - abs(time - flash) / 0.35)
        guard much > 0 else { return }
        let reach: CGFloat = 240 * scale
        let glow = Gradient(colors: [StarGold.pale.opacity(0.75 * much), StarGold.pale.opacity(0)])
        context.fill(Path(CGRect(origin: .zero, size: size)), with: .radialGradient(glow, center: middle, startRadius: 0, endRadius: reach))
    }
}
