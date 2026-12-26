import SwiftUI

/// The pages of the moon's stories, of a year and of a month: the story itself, played like a film that a finger can hold,
/// the picture to share at its end, and the card that offers the year's on the Overview from mid-December to the end of
/// January.

// MARK: - The story

/// A year or a month told by the app's own moon, scene by scene: its star writes the year, or goes around the days of the
/// month; the months or days rise under it as a town at night, and so on to the fireworks. Tap the right side for the next scene and the left for the one before, hold to
/// stop, pull down to close. Each scene moves on by itself, except with VoiceOver. Amounts follow the Overview's eye.
struct MoonStoryView: View {
    let story: MoonStory
    let hidden: Bool
    /// Set only to look at one moment, which then stands still.
    var still: StoryStill?
    @EnvironmentObject private var model: LedgerModel
    var body: some View {
        StoryPlayer(stage: StoryStage(story: story, ledger: model.ledger, hidden: hidden), standing: still)
    }
}

struct StoryStill: Equatable {
    let card: MoonStory.Card
    let time: Double
    /// The scene the view is just coming from.
    var from: MoonStory.Card?
}

/// The moon as the story has it: its feelings, where it looks, its hops, and whether its star is with it.
struct StoryMoon: Equatable {
    var mood: MoonMood = .sleepy
    var look: CGPoint = .zero
    var hops = 0
    var high: Double = 1
    var star = false
}

private struct StoryFinger: Equatable {
    let start: CGPoint
    let moved: CGSize
    /// How far the page is pulled down.
    var down: CGFloat { moved.height > abs(moved.width) ? max(0, moved.height) : 0 }
}

private struct StoryPlayer: View {
    let standing: StoryStill?
    @State private var stage: StoryStage
    @Environment(\.dismiss) private var dismiss
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.scenePhase) private var phase
    @State private var clock = StoryClock()
    @State private var index = 0
    @State private var before: StoryLeaving?
    /// How many of the scene's beats have happened.
    @State private var told = 0
    @State private var frame = StoryFrame(width: 402, height: 874)
    @State private var moon = StoryMoon()
    /// The buttons at the end are out.
    @State private var ending = false
    @GestureState private var finger: StoryFinger? = nil
    @State private var touched = Date()
    /// Where the finger let go of a page that closes.
    @State private var pulled: CGFloat = 0
    @State private var sharing: StoryPicture?
    @State private var problem: String?
    @State private var keptAwake = false
    @State private var begun = false

    private struct Telling: Equatable { let index: Int; let held: Bool; let still: Bool }

    init(stage: StoryStage, standing: StoryStill?) {
        self.standing = standing
        _stage = State(initialValue: stage)
    }
    private var card: MoonStory.Card { stage.cards[min(index, stage.cards.count - 1)] }
    /// Nothing goes on while a finger rests on the page, the app is away or something lies over it.
    private var waits: Bool { finger != nil || phase != .active || sharing != nil || problem != nil || standing != nil }
    private var pull: CGFloat { max(pulled, finger?.down ?? 0) }

    var body: some View {
        GeometryReader { space in
            let inset: EdgeInsets = space.safeAreaInsets
            let page = CGSize(width: space.size.width + inset.leading + inset.trailing, height: space.size.height + inset.top + inset.bottom)
            ZStack(alignment: .top) {
                film(top: inset.top)
                touches
                controls(inset)
            }
            .frame(width: page.width, height: page.height)
            .clipShape(RoundedRectangle(cornerRadius: pull > 0 ? 38 : 0, style: .continuous))
            .scaleEffect(1 - min(0.16, pull / 2_600))
            .offset(y: pull * 0.55)
            .animation(finger == nil && !reduceMotion ? .spring(duration: 0.36, bounce: 0.12) : nil, value: pull)
            .ignoresSafeArea()
            .onChange(of: page, initial: true) { _, page in frame = StoryFrame(width: page.width, height: page.height, top: inset.top) }
        }
        .background(Color.black.ignoresSafeArea())
        .environment(\.colorScheme, .dark)
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: Text(tr("下一张", "Next", "Seterusnya"))) { next() }
        .accessibilityAction(named: Text(tr("上一张", "Previous", "Sebelumnya"))) { back() }
        .accessibilityAction(.escape) { dismiss() }
        .onAppear(perform: begin)
        .onDisappear {
            guard keptAwake else { return }
            UIApplication.shared.isIdleTimerDisabled = false
            keptAwake = false
        }
        .onChange(of: waits) { _, waits in if waits { clock.hold() } else { clock.go() } }
        .onChange(of: finger) { old, new in
            if old == nil { touched = Date() }
            if let old, new == nil { lifted(old) }
        }
        .task(id: Telling(index: index, held: clock.held, still: reduceMotion)) { await tell() }
        .sheet(item: $sharing) { picture in
            ActivityShareSheet(items: [picture.url]).presentationDetents([.medium, .large])
        }
        .alert(tr("这张图没有做成", "The picture couldn't be made", "Gambar tidak dapat dibuat"), isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button(tr("好", "OK", "OK"), role: .cancel) {}
        } message: { Text(problem ?? "") }
    }

    // MARK: What is seen

    private func moment(_ now: Date) -> StoryMoment {
        StoryMoment(card: card, time: clock.time(now), before: before, whole: clock.whole(now), still: reduceMotion)
    }
    private func film(top: CGFloat) -> some View {
        TimelineView(.animation(minimumInterval: 1 / 60, paused: clock.held)) { line in
            StoryFilm(stage: stage, moment: moment(line.date), index: index, frame: frame, moon: moon, top: top)
        }
    }
    private var touches: some View {
        Color.clear
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).updating($finger) { value, state, _ in
                state = StoryFinger(start: value.startLocation, moved: value.translation)
            })
            .accessibilityHidden(true)
    }
    private func controls(_ inset: EdgeInsets) -> some View {
        VStack(spacing: 0) {
            HStack {
                Text("YueJi · " + stage.title).font(.footnote.weight(.semibold)).foregroundStyle(.white.opacity(0.8))
                    .accessibilityHidden(true)
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.body.weight(.semibold)).foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(tr("关闭", "Close", "Tutup"))
                .accessibilityIdentifier("year.story.close")
            }
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
            Spacer()
            if ending { ends.transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity)) }
        }
        .padding(.horizontal, 16)
        .padding(.top, inset.top + 17)
        .padding(.bottom, max(inset.bottom, 14) + 8)
    }
    private var ends: some View {
        VStack(spacing: 10) {
            Button(action: share) {
                Label(tr("分享", "Share", "Kongsi"), systemImage: "square.and.arrow.up")
                    .font(.headline).foregroundStyle(StarGold.onFill)
                    .frame(maxWidth: 360, minHeight: 52)
                    .modifier(GoldCapsule(lit: 0.8))
                    .contentShape(Capsule())
            }
            .accessibilityIdentifier("year.story.share")
            Button { dismiss() } label: {
                Text(tr("完成", "Done", "Selesai"))
                    .font(.headline).foregroundStyle(.white)
                    .frame(maxWidth: 360, minHeight: 52)
                    .background(Color.white.opacity(0.16), in: Capsule())
                    .contentShape(Capsule())
            }
            .accessibilityIdentifier("year.story.done")
        }
        .buttonStyle(TilePressStyle())
        .padding(.horizontal, 12)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

    // MARK: What happens

    private func begin() {
        PreviewMarks.note("story begins " + String(format: "%.2f", Date().timeIntervalSince1970))
        // Nobody touches a story while it plays, and the screen shouldn't go dark over it.
        if !UIApplication.shared.isIdleTimerDisabled {
            UIApplication.shared.isIdleTimerDisabled = true
            keptAwake = true
        }
        // Shown again, it goes on where it was.
        guard !begun else { return }
        begun = true
        FeedbackHaptics.prepare()
        FeedbackSounds.shared.prepare([.flight, .festive, .landed, .goal, .moon])
        if let standing, let place = stage.cards.firstIndex(of: standing.card) {
            stand(at: place, standing)
        } else if waits {
            clock.stand(at: 0)
        } else {
            clock.restart()
        }
        if reduceMotion { moon.star = true }
    }
    private func tell() async {
        guard !clock.held else { return }
        let scene: Int = index
        let beats: [StoryBeat] = stage.beats(card, still: reduceMotion)
        // Once the view has moved on, by itself or by a finger, nothing of this scene happens any more.
        while scene == index, told < beats.count {
            let beat: StoryBeat = beats[told]
            let wait: Double = beat.at - clock.time(Date())
            if wait > 0 {
                do { try await Task.sleep(for: .seconds(wait)) } catch { return }
            }
            guard !Task.isCancelled, scene == index else { return }
            told += 1
            perform(beat.cue)
        }
    }
    private func perform(_ cue: StoryBeat.Cue, quietly: Bool = false) {
        switch cue {
        case .mood(let mood): moon.mood = mood
        case .look(let place): moon.look = place
        case .hop(let high):
            guard !quietly else { return }
            moon.high = high
            moon.hops += 1
        case .star:
            // The star that wrote has just come to this place: no growing out of nothing.
            var still = Transaction(animation: nil)
            still.disablesAnimations = true
            withTransaction(still) { moon.star = true }
        case .touch(let feel): if !quietly { FeedbackHaptics.play(feel) }
        // With VoiceOver the words come first.
        case .sound(let sound): if !quietly && !voiceOver { FeedbackSounds.shared.play(sound) }
        case .ends: withAnimation(reduceMotion ? nil : .spring(duration: 0.55, bounce: 0.14)) { ending = true }
        case .next: if !quietly && !voiceOver { next() }
        }
    }
    private func next() {
        guard index < stage.cards.count - 1 else {
            // The last scene stays; the moon is glad of the touch.
            guard !reduceMotion else { return }
            moon.high = 0.9
            moon.hops += 1
            Feedback.play(.moon)
            return
        }
        move(to: index + 1)
    }
    private func back() {
        if index > 0 { move(to: index - 1) }
    }
    private func move(to place: Int) {
        let now = Date()
        let left: StoryMoment = moment(now)
        before = StoryLeaving(card: card, time: left.time, seat: stage.seat(left, frame), forward: place > index)
        index = place
        told = 0
        clock.restart(now)
        arrive()
    }
    private func arrive() {
        moon.look = .zero
        moon.star = reduceMotion || card != .opening
        if ending && card != .closing { withAnimation(reduceMotion ? nil : .smooth(duration: 0.2)) { ending = false } }
        if voiceOver, let text = stage.texts[card] { UIAccessibility.post(notification: .announcement, argument: text.spoken) }
    }
    private func lifted(_ finger: StoryFinger) {
        let across: CGFloat = finger.moved.width, short: Bool = Date().timeIntervalSince(touched) < 0.32
        if finger.down > 110 {
            pulled = finger.down
            dismiss()
        } else if abs(across) > 50, abs(across) > abs(finger.moved.height) {
            if across < 0 { next() } else { back() }
        } else if short, abs(across) < 12, abs(finger.moved.height) < 12 {
            if finger.start.x < CGFloat(frame.width) * 0.3 { back() } else { next() }
        }
    }
    /// One moment, as it is when the story plays.
    private func stand(at place: Int, _ moment: StoryStill) {
        if let from = moment.from {
            let last = StoryMoment(card: from, time: stage.length(from))
            before = StoryLeaving(card: from, time: last.time, seat: stage.seat(last, frame), forward: true)
        }
        index = place
        for beat in stage.beats(moment.card, still: reduceMotion) where beat.at <= moment.time { perform(beat.cue, quietly: true) }
        if moment.card != .opening { moon.star = true }
        clock.stand(at: moment.time)
    }
    private func share() {
        do {
            sharing = try StoryPoster.picture(stage)
            FeedbackHaptics.play(.press)
        } catch { problem = error.localizedDescription }
    }
}

/// One picture of the film: the sky and the scene, the moon in it, what passes in front of the moon, and the words.
private struct StoryFilm: View {
    let stage: StoryStage
    let moment: StoryMoment
    let index: Int
    let frame: StoryFrame
    let moon: StoryMoon
    /// The room the camera needs above the bars.
    let top: CGFloat

    var body: some View {
        let seat: StorySeat = stage.seat(moment, frame)
        ZStack(alignment: .top) {
            Canvas(opaque: true) { context, _ in stage.draw(moment, seat: seat, front: false, in: context, frame: frame) }
            StoryMoonFigure(moon: moon, seat: seat)
                .opacity(seen)
            if hasFront {
                Canvas { context, _ in stage.draw(moment, seat: seat, front: true, in: context, frame: frame) }
            }
            // The snow or the lanterns of the month's festival, in front of the scene. They are gone before they reach a word.
            if let effect = stage.festival?.effect, !moment.still {
                let from: Double = frame.head, to: Double = frame.height * stage.wordsTop(moment.card) - 6
                Canvas { context, size in
                    FestivalParticles.paint(effect, time: moment.whole, in: context, size: size) { _, y, side in
                        SkyInk.smooth(min(y - side * 0.7 - from, to - y - side * 0.7) / 26)
                    }
                }
                .opacity(0.75)
            }
            if let before = moment.before, let text = stage.texts[before.card], !moment.still, moment.time < Self.leaving {
                StoryWords(text: text, headline: stage.headline(before.card, before.time), shown: shown(text, before.time),
                           gone: StoryEase.part(moment.time, 0, Self.leaving), top: frame.height * stage.wordsTop(before.card), frame: frame)
                    .accessibilityHidden(true)
            }
            if let text = stage.texts[moment.card] {
                let time: Double = moment.still ? stage.rest(moment.card) : moment.time
                StoryWords(text: text, headline: stage.headline(moment.card, time), shown: shown(text, time),
                           gone: moment.still ? 1 - moment.come : 0, top: frame.height * stage.wordsTop(moment.card), frame: frame)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(text.spoken)
                    .accessibilityIdentifier("year.story.words")
            }
            StoryBars(count: stage.cards.count, index: index, part: part)
                .padding(.horizontal, 16)
                .padding(.top, top + 8)
        }
        .frame(width: CGFloat(frame.width), height: CGFloat(frame.height))
        .allowsHitTesting(false)
    }
    /// The words of the scene before are gone after so long.
    private static let leaving: Double = 0.22
    private func shown(_ text: StoryText, _ time: Double) -> [Double] { text.times.indices.map { StoryStage.shown($0, of: text, time) } }
    /// Some of the scene is nearer than the moon: the planets that go around it, and its own star while it writes.
    private var hasFront: Bool {
        let near: Set<MoonStory.Card> = [.opening, .category]
        if near.contains(moment.card) { return true }
        guard let before = moment.before, moment.come < 1 else { return false }
        return near.contains(before.card)
    }
    /// With Reduce Motion the moon goes out in one place and comes in again in the other.
    private var seen: Double {
        guard moment.still, moment.before != nil else { return 1 }
        return abs(2 * moment.come - 1)
    }
    private var part: Double {
        let whole: Double = moment.still ? StoryStage.stillLength : stage.length(moment.card)
        return min(1, moment.time / whole)
    }
}

/// The living moon at its place. It is one and the same moon through the whole story.
private struct StoryMoonFigure: View {
    let moon: StoryMoon
    let seat: StorySeat
    private static let box: CGFloat = 200
    /// The middle of its face, around which it grows and leans.
    private static let middle = UnitPoint(x: 0.5, y: 0.541)
    var body: some View {
        let high: CGFloat = MoonFriend.height(Self.box)
        let lower: CGFloat = high * (0.541 - 0.5)
        MoonFriend(mood: moon.mood, size: Self.box, hops: moon.hops, high: moon.high, star: moon.star, look: moon.look)
            .geometryGroup()
            .scaleEffect(CGFloat(seat.size) / Self.box, anchor: Self.middle)
            .rotationEffect(.degrees(seat.tilt), anchor: Self.middle)
            .position(x: CGFloat(seat.x), y: CGFloat(seat.y) - lower)
    }
}

/// How far the story is: a bar for each scene.
private struct StoryBars: View {
    let count: Int
    let index: Int
    let part: Double
    var body: some View {
        Canvas { context, size in
            let apart: CGFloat = 4
            let wide: CGFloat = (size.width - apart * CGFloat(count - 1)) / CGFloat(max(1, count))
            for number in 0..<count {
                let bar = CGRect(x: CGFloat(number) * (wide + apart), y: 0, width: wide, height: size.height)
                let shape = Path(roundedRect: bar, cornerRadius: size.height / 2)
                context.fill(shape, with: .color(.white.opacity(0.3)))
                let done: CGFloat = number < index ? 1 : (number == index ? CGFloat(part) : 0)
                guard done > 0 else { continue }
                var lit = context
                lit.clip(to: shape)
                lit.fill(Path(CGRect(x: bar.minX, y: 0, width: wide * done, height: size.height)), with: .color(.white))
            }
        }
        .frame(height: 3)
        .accessibilityHidden(true)
    }
}

/// What a scene says, line by line.
private struct StoryWords: View {
    let text: StoryText
    let headline: String?
    /// How far each line has come in, 0–1.
    let shown: [Double]
    /// How far all of it has gone, 0–1.
    let gone: Double
    let top: Double
    let frame: StoryFrame
    static let pale = Color(red: 203 / 255, green: 214 / 255, blue: 1)

    var body: some View {
        let width: CGFloat = min(CGFloat(frame.width) - 44, 560)
        let after: Int = headline == nil ? 1 : 2
        VStack(spacing: 5) {
            Text(text.caption)
                .font(.title3.weight(.semibold)).foregroundStyle(Self.pale)
                .modifier(StoryLineMotion(part: part(0)))
            if let headline {
                Text(headline)
                    .font(.system(size: size(width), weight: .bold, design: .rounded)).monospacedDigit()
                    .foregroundStyle(.white)
                    .lineLimit(text.counts == nil ? 2 : 1).minimumScaleFactor(0.5)
                    .modifier(StoryLineMotion(part: part(1)))
            }
            ForEach(Array(text.details.enumerated()), id: \.offset) { offset, line in
                Text(line.unbrokenAmounts)
                    .font(.body.weight(.medium)).foregroundStyle(Self.pale)
                    .modifier(StoryLineMotion(part: part(after + offset)))
            }
        }
        .multilineTextAlignment(.center)
        .minimumScaleFactor(0.6)
        .dynamicTypeSize(...(frame.height < 740 ? DynamicTypeSize.xLarge : DynamicTypeSize.accessibility1))
        .frame(width: width)
        .frame(maxHeight: CGFloat(frame.height * 0.95 - top), alignment: .top)
        .opacity(1 - gone)
        .offset(y: CGFloat(-10 * gone))
        .padding(.top, CGFloat(top))
        .frame(width: CGFloat(frame.width), height: CGFloat(frame.height), alignment: .top)
    }
    private func part(_ line: Int) -> Double { shown.indices.contains(line) ? shown[line] : 1 }
    /// A figure that counts up keeps the size of its last one, instead of shrinking on its way.
    private func size(_ width: CGFloat) -> CGFloat {
        guard text.wide > Double(width) else { return 46 }
        return max(24, 46 * width / CGFloat(text.wide))
    }
}

/// A line rises into its place, a little too far and back.
private struct StoryLineMotion: ViewModifier {
    let part: Double
    func body(content: Content) -> some View {
        content
            .opacity(min(1, part * 1.6))
            .offset(y: CGFloat(16 * (1 - StoryEase.back(part))))
    }
}

// MARK: - The picture to share

struct StoryPicture: Identifiable {
    let id = UUID()
    let url: URL
}

/// The year on one picture, without any amounts: the year in stars, the moon among the days written down (or over the
/// town of its months), and what there is to tell about it. A month has its days around the moon.
struct StoryPoster: View {
    static let size = CGSize(width: 360, height: 640)
    let stage: StoryStage

    @MainActor static func picture(_ stage: StoryStage) throws -> StoryPicture {
        let renderer = ImageRenderer(content: StoryPoster(stage: stage).environment(\.colorScheme, .dark).dynamicTypeSize(.large))
        renderer.scale = 3
        renderer.isOpaque = true
        guard let data = renderer.uiImage?.jpegData(compressionQuality: 0.92) else { throw CocoaError(.fileWriteUnknown) }
        let number: String = String(stage.story.year) + (stage.story.month.map { String(format: "-%02d", $0) } ?? "")
        let url: URL = FileManager.default.temporaryDirectory.appendingPathComponent("YueJi-" + number + ".jpg")
        try data.write(to: url, options: .atomic)
        return StoryPicture(url: url)
    }

    private var starred: Bool { stage.cards.contains(.stars) }
    var body: some View {
        let seat: StorySeat = place
        ZStack(alignment: .top) {
            Canvas(opaque: true) { context, size in draw(seat, in: context, size: size) }
            MoonFriend(mood: .cheer, size: CGFloat(seat.size), lively: false)
                .position(x: CGFloat(seat.x), y: CGFloat(seat.y - seat.size * 0.041))
            VStack(spacing: 0) {
                Text(monthly ? tr("我的一个月", "My month", "Bulan saya") : tr("我的一年", "My year", "Tahun saya"))
                    .font(.system(size: 17, weight: .semibold)).foregroundStyle(StoryWords.pale)
                    .padding(.top, 34)
                if monthly {
                    Text(stage.title).font(.system(size: 34, weight: .bold, design: .rounded)).foregroundStyle(.white)
                        .lineLimit(1).minimumScaleFactor(0.6).padding(.horizontal, 20).padding(.top, 4)
                }
                Spacer()
                HStack(alignment: .top, spacing: 8) {
                    ForEach(facts) { fact in
                        VStack(spacing: 3) {
                            Text(fact.value).font(.system(size: 22, weight: .bold, design: .rounded)).foregroundStyle(StarGold.middle)
                                .lineLimit(1).minimumScaleFactor(0.5)
                            Text(fact.title).font(.system(size: 12, weight: .medium)).foregroundStyle(StoryWords.pale)
                                .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.8)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .padding(.horizontal, 18)
                Text("YueJi · 月记").font(.system(size: 12, weight: .semibold)).foregroundStyle(.white.opacity(0.55))
                    .padding(.top, 22).padding(.bottom, 22)
            }
        }
        .frame(width: Self.size.width, height: Self.size.height)
    }
    private struct Fact: Identifiable {
        let title: String
        let value: String
        var id: String { title }
    }
    private var monthly: Bool { stage.story.month != nil }
    private var facts: [Fact] {
        var list: [Fact] = []
        if monthly {
            if stage.story.counts, stage.story.daysWritten > 0 {
                let days: String = String(stage.story.daysWritten) + "/" + String(stage.story.written.count)
                list.append(Fact(title: stage.story.full ? tr("满月", "a full moon", "bulan penuh") : tr("记下的日子", "days written down", "hari dicatat"), value: days))
            }
            if let busiest = stage.story.busiest, let day = Calendar.app.date(from: DateComponents(year: stage.story.year, month: stage.story.month, day: busiest)) {
                list.append(Fact(title: tr("花得最多的一天", "biggest day", "hari terbesar"), value: day.appFormatted(Date.FormatStyle().day().month(.abbreviated))))
            }
            if let text = stage.texts[.category], let name = text.headline { list.append(Fact(title: tr("花得最多的是", "most of it", "paling banyak"), value: name)) }
            return list
        }
        if starred { list.append(Fact(title: tr("记下的日子", "days written down", "hari dicatat"), value: String(stage.story.daysWritten))) }
        if let text = stage.texts[.busiest], let name = text.headline { list.append(Fact(title: tr("花得最多的月份", "biggest month", "bulan terbesar"), value: name)) }
        if let text = stage.texts[.category], let name = text.headline { list.append(Fact(title: tr("花得最多的是", "most of it", "paling banyak"), value: name)) }
        return list
    }
    /// The page its scene is drawn on: as wide as the picture, and high enough to put the scene where it belongs.
    private var frame: StoryFrame { StoryFrame(width: 360, height: starred ? 868 : 780) }
    private var place: StorySeat {
        if monthly { return StorySeat(x: 180, y: 306, size: 136) }
        if starred { return StorySeat(x: 180, y: frame.height * 0.385, size: 122) }
        return stage.seat(StoryMoment(card: .busiest, time: 4), frame)
    }
    private func draw(_ seat: StorySeat, in context: GraphicsContext, size: CGSize) {
        let page = StoryFrame(width: Double(size.width), height: Double(size.height))
        StorySky.draw(StorySky.tones(.opening), in: context, frame: page)
        StorySky.dust(3, moved: StoryWay(), rush: StoryWay(), in: context, frame: page)
        if monthly {
            stage.trail.draw(20, at: CGPoint(x: seat.x, y: seat.y), scale: 0.88, in: context)
            StoryBrush.glow(context, seat.x, seat.y, seat.size * 0.66, StoryTone(255, 216, 122), 0.4)
            return
        }
        if starred {
            StoryGalaxy.draw(6, days: stage.story.written, today: stage.story.today, in: context, frame: frame)
        } else {
            stage.town.draw(20, focus: 1, in: context, frame: frame)
        }
        stage.trail.draw(6, at: CGPoint(x: 180, y: 118), scale: 0.56, in: context)
        StoryBrush.glow(context, seat.x, seat.y, seat.size * 0.66, StoryTone(255, 216, 122), 0.4)
    }
}

// MARK: - On the Overview

/// When the year's story is offered on the Overview, and whether its card was closed.
enum StorySeason {
    static let closedKey = "yearStory.closed.v1"
    /// Fewer payments than this don't make a story yet.
    static let fewest = 10
    /// Closed in December, the card comes back once the year is over and the story is whole.
    static func key(_ year: Int, now: Date, calendar: Calendar = InsightCalendar.make()) -> String {
        String(year) + (calendar.component(.year, from: now) > year ? "" : "+")
    }
    static func year(_ ledger: Ledger, now: Date, closed: String, calendar: Calendar = InsightCalendar.make()) -> Int? {
        guard let year = MoonStory.featuredYear(now, calendar: calendar), closed != key(year, now: now, calendar: calendar),
              let start = calendar.date(from: DateComponents(year: year, month: 1, day: 1)), let end = calendar.date(byAdding: .year, value: 1, to: start) else { return nil }
        var count = 0
        for entry in ledger.expenses where entry.date >= start && entry.date < end {
            count += 1
            if count >= fewest { return year }
        }
        return nil
    }
}

extension StorySeason {
    /// The last time the moon offered it by itself: once in December, and once when the year is whole.
    static let offeredKey = "yearStory.offered.v1"
    /// The year it still has to offer.
    static func offering(_ ledger: Ledger, now: Date, closed: String, offered: String, calendar: Calendar = InsightCalendar.make()) -> Int? {
        guard let year = year(ledger, now: now, closed: closed, calendar: calendar), offered != key(year, now: now, calendar: calendar) else { return nil }
        return year
    }
    @MainActor static func offer(_ model: LedgerModel, now: Date = Date(), open: @escaping @MainActor (MoonStory) -> Void) -> MoonOffer? {
        let kept = UserDefaults.standard
        guard let year = offering(model.ledger, now: now, closed: kept.string(forKey: closedKey) ?? "", offered: kept.string(forKey: offeredKey) ?? "") else {
            return monthOffer(model, now: now, open: open)
        }
        let key: String = self.key(year, now: now)
        return MoonOffer(words: tr("我把你的一年编成了故事！", "I made a story of your year!", "Saya dah siapkan kisah tahun anda!"), button: tr("播放", "Play", "Main"),
                         seen: { UserDefaults.standard.set(key, forKey: offeredKey) },
                         accept: { Task { if let story = await story(model, year: year) { open(story) } } })
    }
    /// The last month the moon offered, as "2027-01".
    static let monthOfferedKey = "monthStory.offered.v1"
    /// In the first week of a month, the one before it, if there is enough to tell. While the year has its story on offer the
    /// month waits in its review.
    static func offeringMonth(_ ledger: Ledger, now: Date, offered: String, calendar: Calendar = InsightCalendar.make()) -> Date? {
        guard calendar.component(.day, from: now) <= 7, MoonStory.featuredYear(now, calendar: calendar) == nil else { return nil }
        let month: Date = MonthlyReviewReminder.previousMonth(now: now, calendar: calendar)
        guard offered != monthKey(month), let end = calendar.date(byAdding: .month, value: 1, to: month) else { return nil }
        var count = 0
        for entry in ledger.expenses where entry.date >= month && entry.date < end {
            count += 1
            if count >= fewest { return month }
        }
        return nil
    }
    @MainActor private static func monthOffer(_ model: LedgerModel, now: Date, open: @escaping @MainActor (MoonStory) -> Void) -> MoonOffer? {
        guard let month = offeringMonth(model.ledger, now: now, offered: UserDefaults.standard.string(forKey: monthOfferedKey) ?? "") else { return nil }
        let key: String = monthKey(month), name: String = month.appFormatted(Date.FormatStyle().month(.wide))
        return MoonOffer(words: tr("我把你的\(name)编成了故事！", LocalizedPhrase("I made a story of your \(name)!"), "Saya dah siapkan kisah \(name) anda!"), button: tr("播放", "Play", "Main"),
                         seen: { UserDefaults.standard.set(key, forKey: monthOfferedKey) },
                         accept: { open(MoonStory(ledger: model.ledger, review: model.ledger.monthlyReview(month))) })
    }
    @MainActor static func story(_ model: LedgerModel, year: Int) async -> MoonStory? {
        guard let snapshot = try? await model.preparedYear(year) else { return nil }
        return MoonStory(ledger: model.ledger, snapshot: snapshot)
    }
}

/// The story about to play, and what it grows out of: its card on the Overview, the moon itself, or the button on a review.
struct StoryOpening: Identifiable {
    static let card = "story.card"
    static let moon = "story.moon"
    static let button = "story.button"
    let story: MoonStory
    let from: String
    var id: String { from + String(describing: story.span) }
    /// "Play your November", or "so far" while the month is under way.
    static func play(_ month: Date, now: Date = Date()) -> String {
        let name: String = month.appFormatted(Date.FormatStyle().month(.wide))
        if monthKey(month) == monthKey(now) { return tr("播放\(name)至今的故事", LocalizedPhrase("Play your \(name) so far"), "Main kisah \(name) setakat ini") }
        return tr("播放\(name)的故事", LocalizedPhrase("Play your \(name)"), "Main kisah \(name) anda")
    }
}

/// The button on a review, or under a month's moon on the star path, that plays its story, which grows out of it.
struct StoryPlayButton: View {
    let title: String
    let growth: Namespace.ID
    let play: () -> Void
    var body: some View {
        Button {
            FeedbackHaptics.tap()
            play()
        } label: {
            Label(title, systemImage: "play.fill").frame(maxWidth: .infinity)
        }
        .yuejiActionButton()
        // The page grows out of a frame a little larger than the button: corners cut at the button itself would take the ends
        // off its outline.
        .padding(3)
        .yuejiZoomSource(id: StoryOpening.button, namespace: growth, cornerRadius: 26)
        .padding(-3)
    }
}

/// Plays a story over the page it was opened from.
struct StoryDoor: ViewModifier {
    @Binding var opening: StoryOpening?
    let growth: Namespace.ID
    @EnvironmentObject private var model: LedgerModel
    @AppStorage("hideOverviewAmounts") private var hidden = false
    func body(content: Content) -> some View {
        content.fullScreenCover(item: $opening) { opening in
            MoonStoryView(story: opening.story, hidden: hidden)
                .environmentObject(model)
                .yuejiZoom(id: opening.from, namespace: growth)
        }
    }
}

/// The Overview's moon as what the story grows out of.
struct StoryGrowth: ViewModifier {
    let growth: Namespace.ID?
    @ViewBuilder func body(content: Content) -> some View {
        if let growth { content.yuejiZoomSource(id: StoryOpening.moon, namespace: growth, cornerRadius: MonthMoonColumn.width / 2) } else { content }
    }
}

/// The year's story waiting on the Overview: a star writes the year over the town of its months. It can be sent away.
struct StorySeasonCard: View {
    /// Changes when the day does.
    let today: Date
    let growth: Namespace.ID
    @Binding var opening: StoryOpening?
    @EnvironmentObject private var model: LedgerModel
    @Environment(\.locale) private var uiLocale
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @AppStorage(StorySeason.closedKey) private var closed = ""
    @State private var ready: MoonStory?

    private struct Query: Hashable { let year: Int; let revision: Int }
    private var offered: Int? {
        // It comes and goes with the date, so the day belongs to the key.
        let now = Date()
        let key: String = "story.season." + String(DayNumber.of(now)) + "." + closed
        return DerivedCache.shared.value(key, revision: model.ledgerRevision) { StorySeason.year(model.ledger, now: now, closed: closed) }
    }
    var body: some View {
        let _ = uiLocale.identifier
        let _ = today
        if let year = offered {
            Section {
                card(year)
                    .modifier(Arrives(order: 8))
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
        }
    }
    private func card(_ year: Int) -> some View {
        Button { play(year) } label: {
            StoryPostcard(year: year, story: ready?.year == year ? ready : nil)
                .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
                .contentShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        }
        .buttonStyle(TilePressStyle())
        .accessibilityIdentifier("overview.story")
        .overlay(alignment: .topTrailing) {
            Button {
                withAnimation(reduceMotion ? nil : YueJiMotion.rows) { closed = StorySeason.key(year, now: Date()) }
            } label: {
                Image(systemName: "xmark").font(.footnote.weight(.bold)).foregroundStyle(.white.opacity(0.7))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(TilePressStyle())
            .accessibilityLabel(tr("关闭", "Close", "Tutup"))
            .accessibilityIdentifier("overview.story.close")
        }
        .yuejiZoomSource(id: StoryOpening.card, namespace: growth, cornerRadius: 26)
        .task(id: Query(year: year, revision: model.ledgerRevision)) {
            let story: MoonStory? = await StorySeason.story(model, year: year)
            if let story, !Task.isCancelled { ready = story }
        }
    }
    private func play(_ year: Int) {
        FeedbackHaptics.tap()
        if let ready, ready.year == year {
            opening = StoryOpening(story: ready, from: StoryOpening.card)
            return
        }
        Task {
            guard let story = await StorySeason.story(model, year: year) else { return }
            opening = StoryOpening(story: story, from: StoryOpening.card)
        }
    }
}

/// The card's picture and words.
private struct StoryPostcard: View {
    let year: Int
    /// Nil for the moment its figures take.
    let story: MoonStory?
    private let word: WrittenYear
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @State private var began: Date?
    /// Its writing is well in view, above the tab bar.
    @State private var inView = false
    /// The star has just written it.
    @State private var finished = false
    /// The star writes once; after that the year stands written.
    @MainActor private static var written = false

    init(year: Int, story: MoonStory?) {
        self.year = year
        self.story = story
        word = WrittenYear(year)
    }
    var body: some View {
        let ongoing: Bool = Calendar.app.component(.year, from: Date()) <= year
        // Where the tab bar begins; what is behind it isn't seen yet.
        let bars: CGFloat = UIScreen.main.bounds.height - 92
        VStack(alignment: .leading, spacing: 0) {
            Color.clear.frame(width: 150, height: 50).accessibilityHidden(true)
            Text(ongoing ? tr("今年到目前为止", "Your year so far", "Tahun anda setakat ini") : tr("你在月记的一年", "Your year in YueJi", "Tahun anda dalam YueJi"))
                .font(.headline).foregroundStyle(.white)
            Text(tr("让月亮讲给你听", "Told by your moon", "Diceritakan oleh bulan anda"))
                .font(.subheadline).foregroundStyle(StoryWords.pale)
                .padding(.top, 2)
            Label(tr("播放", "Play", "Main"), systemImage: "play.fill")
                .font(.subheadline.weight(.semibold)).foregroundStyle(StarGold.onFill)
                .padding(.horizontal, 16).frame(minHeight: 34)
                .modifier(GoldCapsule(lit: finished ? 0.05 : nil))
                .padding(.top, 12)
        }
        .multilineTextAlignment(.leading)
        .padding(.leading, 18).padding(.trailing, 44).padding(.top, 14).padding(.bottom, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            TimelineView(.animation(minimumInterval: 1 / 60, paused: began == nil)) { line in
                Canvas(opaque: true) { context, size in StoryPostcardArt.draw(word, story: story, time: time(line.date), in: context, size: size) }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(year) + ". " + (ongoing ? tr("今年到目前为止", "Your year so far", "Tahun anda setakat ini") : tr("你在月记的一年", "Your year in YueJi", "Tahun anda dalam YueJi")) + ". " + tr("播放", "Play", "Main"))
        .onGeometryChange(for: Bool.self) { geometry in
            let card: CGRect = geometry.frame(in: .global)
            return card.minY > 60 && card.minY + 170 < bars
        } action: { inView = $0 }
        .task(id: inView) {
            guard inView, !Self.written, !reduceMotion else { return }
            do { try await Task.sleep(for: .seconds(0.25)) } catch { return }
            Self.written = true
            began = Date()
            do { try await Task.sleep(for: .seconds(StoryPostcardArt.seconds)); finished = true } catch {}
            began = nil
        }
    }
    private func time(_ now: Date) -> Double {
        if let began { return max(0, now.timeIntervalSince(began)) }
        return Self.written || reduceMotion ? StoryPostcardArt.seconds : 0
    }
}

private enum StoryPostcardArt {
    static let seconds: Double = 4.4
    static func draw(_ word: WrittenYear, story: MoonStory?, time: Double, in context: GraphicsContext, size: CGSize) {
        let wide = Double(size.width), high = Double(size.height)
        // The colours of the story's first page, from corner to corner.
        let tones: [StoryTone] = StorySky.tones(.opening)
        let night = Gradient(stops: [Gradient.Stop(color: tones[0].color(), location: 0), Gradient.Stop(color: tones[1].color(), location: 0.6), Gradient.Stop(color: tones[2].color(), location: 1)])
        context.fill(Path(CGRect(origin: .zero, size: size)), with: .linearGradient(night, startPoint: .zero, endPoint: CGPoint(x: wide * 0.5, y: high * 1.15)))
        for index in 0..<30 {
            let x: Double = StoryEase.chance(index, 1) * wide, y: Double = StoryEase.chance(index, 2.7) * high * 0.8
            // None behind the words, where it would look like a mark on a letter.
            if x < wide * 0.62 && y > 56 && y < high - 46 { continue }
            StoryBrush.dot(context, x, y, 0.5 + 0.7 * StoryEase.chance(index, 5.3), .white, 0.25 + 0.45 * StoryEase.chance(index, 3.9))
        }
        if let story { town(story, right: wide - 16, ground: high, most: high * 0.6, in: context) }
        let scale: Double = 0.29
        let middle = CGPoint(x: 20 + word.width * scale / 2, y: 38)
        word.draw(time, at: middle, scale: scale, in: context)
        // The star itself while it writes.
        guard time > 0.1, time < StoryPen.ends + 0.5 else { return }
        let at: CGPoint = word.pen(StoryPen.written(time))
        let x: Double = Double(middle.x) + Double(at.x) * scale, y: Double = Double(middle.y) + Double(at.y) * scale
        let left: Double = min(1, (time - 0.1) / 0.3) * min(1, (StoryPen.ends + 0.5 - time) / 0.4)
        StoryBrush.glow(context, x, y, 24, .pale, 0.8 * left)
        StoryBrush.star(context, x, y, 17 * left, turn: time * 420)
    }
    /// The months as small towers in the corner, January to December, among the dark houses of the town: a year with only
    /// a few of them has a skyline too.
    private static func town(_ story: MoonStory, right: Double, ground: Double, most: Double, in context: GraphicsContext) {
        let top: Int = max(1, story.spent.max() ?? 1)
        let width: Double = 11, apart: Double = 13.4
        StoryBrush.glow(context, right - 74, ground, 130, StoryTone(255, 176, 120), 0.34)
        for house in 0..<15 {
            let tall: Double = most * (0.12 + 0.34 * StoryEase.chance(house, 6.7))
            let x: Double = right - Double(14 - house) * 11.6 - 11
            let wide: Double = min(11, 9 + 5 * StoryEase.chance(house, 2.2))
            context.fill(StoryBrush.box(x, ground - tall, wide, tall + 4, top: 2, bottom: 0), with: .color(StoryTone(44, 50, 134).color(0.72)))
        }
        for month in story.spent.indices {
            let share: Double = Double(max(0, story.spent[month])) / Double(top)
            guard share > 0 else { continue }
            let height: Double = max(9, most * share)
            let x: Double = right - Double(story.spent.count - 1 - month) * apart - width
            context.fill(StoryBrush.box(x, ground - height, width, height + 4, top: 3, bottom: 0), with: StoryBrush.fade(StoryTone(126, 148, 255), StoryTone(48, 60, 172), from: ground - height, to: ground))
            for row in 0..<max(0, Int((height - 6) / 6.4)) {
                for column in 0..<2 where StoryEase.chance(month * 80 + row * 2 + column, 4.3) < 0.66 {
                    let window: Path = StoryBrush.box(x + 2.2 + Double(column) * 4, ground - 8 - Double(row) * 6.4, 2.6, 3.2, 0.7)
                    context.fill(window, with: .color(StoryTone(255, 226, 140).color(0.9)))
                }
            }
        }
    }
}
