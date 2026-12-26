import AVFoundation
import CoreHaptics
import SwiftUI

/// What the app says to the ear and to the hand. Each moment sounds and feels the same wherever it happens, so it is
/// understood without looking: something kept is two notes going up, something taken away two going down, money in three
/// small bells. Sound and touch are made of the same beats and start together. Both are off by their own switch in
/// Settings, and nothing is ever told by them alone.

// MARK: - Touch

/// One beat of a touch: a tap, or a swell when it has a length.
struct TouchBeat: Equatable {
    var at: Double
    /// How strong it is and how sharp, each 0–1.
    var force: Double
    var edge: Double
    var length: Double = 0
}

/// How a moment feels. The beats of a signature moment fall on the notes of its sound (`scripts/generate_sounds.py`).
enum Feel: Equatable {
    /// Something on this page answered the finger.
    case press
    /// The finger slid on to another value; the larger it is (0–1), the heavier.
    case tick(Double)
    /// Something was kept; the more money it was (0–1), the deeper it goes.
    case saved(Double)
    case received, reached, removed, returned, ready
    /// The opening, the moon or a star reaching its place, a finger on the moon.
    case opening, landed, moon
    /// The sky stirs: a breath of wind that swells and is gone, with a few light touches in it.
    case breeze
    /// So many bank cards coming to rest one after another.
    case dealt(Int)
    /// So many stars of the week, one after another, and then today's.
    case stars(Int)
    /// Mind this, and not yet: the system's own warning and error, which people know from every other app.
    case caution, refused

    var beats: [TouchBeat] {
        switch self {
        case .press: return [TouchBeat(at: 0, force: 0.42, edge: 0.45)]
        case .tick(let weight): return [TouchBeat(at: 0, force: 0.26 + 0.6 * weight, edge: 0.75 - 0.35 * weight)]
        case .saved(let weight):
            var beats = [TouchBeat(at: 0, force: 0.36 + 0.12 * weight, edge: 0.7 - 0.3 * weight),
                         TouchBeat(at: 0.078, force: 0.7 + 0.3 * weight, edge: 0.55 - 0.35 * weight)]
            // A large amount rings on in the hand.
            if weight > 0.3 { beats.append(TouchBeat(at: 0.09, force: 0.55 * weight, edge: 0.08, length: 0.1 + 0.24 * weight)) }
            return beats
        case .received:
            return [TouchBeat(at: 0, force: 0.42, edge: 0.55), TouchBeat(at: 0.072, force: 0.56, edge: 0.65), TouchBeat(at: 0.144, force: 0.8, edge: 0.75)]
        case .reached:
            let climb: [TouchBeat] = (0..<5).map { TouchBeat(at: 0.082 * Double($0), force: 0.3 + 0.08 * Double($0), edge: 0.45 + 0.07 * Double($0)) }
            return climb + [TouchBeat(at: 0.43, force: 1, edge: 0.4), TouchBeat(at: 0.44, force: 0.5, edge: 0.1, length: 0.36)]
        case .removed: return [TouchBeat(at: 0.02, force: 0.5, edge: 0.5), TouchBeat(at: 0.115, force: 0.85, edge: 0.15)]
        case .returned: return [TouchBeat(at: 0.03, force: 0.6, edge: 0.2), TouchBeat(at: 0.13, force: 0.75, edge: 0.65)]
        case .ready: return [TouchBeat(at: 0, force: 0.5, edge: 0.65), TouchBeat(at: 0.15, force: 0.75, edge: 0.4)]
        case .opening: return [TouchBeat(at: 0.04, force: 0.36, edge: 0.05, length: 0.56), TouchBeat(at: 0.66, force: 0.8, edge: 0.45)]
        case .landed: return [TouchBeat(at: 0, force: 0.62, edge: 0.3)]
        case .moon: return [TouchBeat(at: 0, force: 0.5, edge: 0.05, length: 0.5), TouchBeat(at: 0.56, force: 0.42, edge: 0.7)]
        case .breeze:
            let touches: [TouchBeat] = [(0.24, 0.2), (0.45, 0.24), (0.66, 0.18), (0.92, 0.12)].map { TouchBeat(at: $0.0, force: $0.1, edge: 0.65) }
            return [TouchBeat(at: 0.05, force: 0.3, edge: 0.05, length: 0.92)] + touches
        case .dealt(let count):
            return (0..<max(0, min(count, 9))).map { TouchBeat(at: 0.24 + 0.04 * Double($0), force: 0.46 - 0.025 * Double($0), edge: 0.5) }
        case .stars(let count):
            let row: [TouchBeat] = (0..<max(0, min(count, 6))).map { TouchBeat(at: DayDone.step * Double($0), force: 0.28 + 0.04 * Double($0), edge: 0.62) }
            let last: Double = DayDone.lands(after: row.count)
            return row + [TouchBeat(at: last, force: 0.95, edge: 0.42), TouchBeat(at: last + 0.02, force: 0.45, edge: 0.08, length: 0.26)]
        case .caution: return [TouchBeat(at: 0, force: 0.7, edge: 0.4), TouchBeat(at: 0.13, force: 0.9, edge: 0.25)]
        case .refused: return [TouchBeat(at: 0, force: 0.85, edge: 0.85), TouchBeat(at: 0.095, force: 0.7, edge: 0.85)]
        }
    }
    /// The system's own pattern of the same meaning.
    var system: UINotificationFeedbackGenerator.FeedbackType? {
        switch self {
        case .caution: return .warning
        case .refused: return .error
        default: return nil
        }
    }
    static func pattern(_ beats: [TouchBeat]) throws -> CHHapticPattern {
        let events: [CHHapticEvent] = beats.map { beat in
            var how = [CHHapticEventParameter(parameterID: .hapticIntensity, value: Float(beat.force)),
                       CHHapticEventParameter(parameterID: .hapticSharpness, value: Float(beat.edge))]
            guard beat.length > 0 else { return CHHapticEvent(eventType: .hapticTransient, parameters: how, relativeTime: beat.at) }
            // A swell grows for its first third and leaves softly.
            how += [CHHapticEventParameter(parameterID: .attackTime, value: Float(beat.length * 0.35)),
                    CHHapticEventParameter(parameterID: .releaseTime, value: Float(beat.length * 0.4))]
            return CHHapticEvent(eventType: .hapticContinuous, parameters: how, relativeTime: beat.at, duration: beat.length)
        }
        return try CHHapticPattern(events: events, parameters: [])
    }
}

@MainActor enum FeedbackHaptics {
    static var enabled: Bool { UserDefaults.standard.object(forKey: "feedbackHaptics") as? Bool ?? true }
    private static let hand = HapticHand()
    private static let able: Bool = CHHapticEngine.capabilitiesForHardware().supportsHaptics
    private static let chosen = UISelectionFeedbackGenerator()
    private static let click = UIImpactFeedbackGenerator(style: .rigid)
    private static let notice = UINotificationFeedbackGenerator()

    /// Wakes the engine, so that the next moment is felt at once.
    static func prepare() {
        guard enabled, able else { return }
        Task { await hand.wake() }
    }
    static func play(_ feel: Feel) {
        guard enabled else { return }
        PreviewMarks.card("touch", String(describing: feel))
        if let known = feel.system { notice.notificationOccurred(known); return }
        // Values passing under a finger: the generator made for quick single taps.
        if case .tick = feel, let beat = feel.beats.first {
            click.impactOccurred(intensity: CGFloat(beat.force)); click.prepare(); return
        }
        guard able else { return }
        let beats: [TouchBeat] = feel.beats
        Task { if await !hand.play(beats) { plain(feel) } }
    }
    /// The engine is busy or gone: the closest single tap.
    private static func plain(_ feel: Feel) {
        let most: Double = feel.beats.map(\.force).max() ?? 0.5
        UIImpactFeedbackGenerator(style: .medium).impactOccurred(intensity: CGFloat(most))
    }
    static func selection() { if enabled { chosen.selectionChanged(); chosen.prepare() } }
    /// A light physical click for button presses.
    static func tap() { play(.press) }
}

/// Plays patterns away from the main thread. It runs without audio, which makes it quicker to answer; it stops by itself
/// when idle and is woken again by the next moment.
private actor HapticHand {
    private var engine: CHHapticEngine?
    private var awake = false

    func wake() { _ = try? running() }
    func play(_ beats: [TouchBeat]) -> Bool {
        do {
            let player = try running().makePlayer(with: Feel.pattern(beats))
            try player.start(atTime: CHHapticTimeImmediate)
            return true
        } catch {
            awake = false
            return false
        }
    }
    private func running() throws -> CHHapticEngine {
        if let engine, awake { return engine }
        let engine: CHHapticEngine = try self.engine ?? made()
        try engine.start()
        awake = true
        return engine
    }
    private func made() throws -> CHHapticEngine {
        let made = try CHHapticEngine(audioSession: nil)
        made.playsHapticsOnly = true
        made.isAutoShutdownEnabled = true
        made.stoppedHandler = { @Sendable [weak self] _ in Task { await self?.slept() } }
        made.resetHandler = { @Sendable [weak self] in Task { await self?.lost() } }
        engine = made
        return made
    }
    private func slept() { awake = false }
    private func lost() { awake = false; engine = nil }
}

// MARK: - Sound

/// Ambient audio respects silent mode, mixes with music, and never requests a microphone.
@MainActor final class FeedbackSounds {
    static let shared = FeedbackSounds()
    enum Cue: String, CaseIterable {
        case launch = "LaunchChime", landed = "LandedCue", flight = "FlightCue"
        /// Something kept, by how much money it was.
        case saved = "SavedChime", savedMid = "SavedMid", savedDeep = "SavedDeep"
        case deposit = "DepositCue", goal = "GoalChime", deleted = "DeleteCue", restored = "RestoreCue"
        case moon = "MoonCue", ready = "ReadyCue", caution = "CautionCue", refused = "RefusedCue"
        /// A festival's small bells, once the opening's moon has landed.
        case festive = "FestiveCue"
        /// The day's sky stirs: a breath of wind, and a few bells hung in it.
        case breeze = "BreezeCue"
        /// Values passing under a finger, low to high.
        case pluck1 = "Pluck1", pluck2 = "Pluck2", pluck3 = "Pluck3", pluck4 = "Pluck4"
        case pluck5 = "Pluck5", pluck6 = "Pluck6", pluck7 = "Pluck7", pluck8 = "Pluck8"
        static let plucks: [Cue] = [.pluck1, .pluck2, .pluck3, .pluck4, .pluck5, .pluck6, .pluck7, .pluck8]
        /// Closer together than this, plucks would rattle.
        static let apart: Double = 0.045
        /// Whether it still belongs to what is seen, now that the phone can play it. Waking the audio can take a moment:
        /// what comes too late is left out, and the values that passed under a finger meanwhile don't all ring at once.
        /// The opening is long enough to wait for its chime.
        func fits(asked: Double, now: Double, lastPluck: Double) -> Bool {
            if Self.plucks.contains(self), now - lastPluck < Self.apart / 2 { return false }
            return now - asked <= (self == .launch ? 1.2 : 0.5)
        }
    }
    static func permits(_ cue: Cue, mode: String, enabled: Bool) -> Bool {
        let success: Set<Cue> = [.saved, .savedMid, .savedDeep, .goal]
        return enabled && mode != "off" && (mode != "success" || success.contains(cue))
    }
    private let voice = SoundVoice()
    private var files: [Cue: Data] = [:]
    private var lastPluck: Double = 0

    private var allowed: (Cue) -> Bool {
        let enabled = UserDefaults.standard.object(forKey: "animationSounds") as? Bool ?? true
        let mode = UserDefaults.standard.string(forKey: "soundFeedbackMode") ?? "full"
        return { Self.permits($0, mode: mode, enabled: enabled) }
    }
    private func file(_ cue: Cue) -> Data? {
        if let data = files[cue] { return data }
        let data: Data? = NSDataAsset(name: cue.rawValue)?.data
        files[cue] = data
        return data
    }
    /// `volume` is for a cue that accompanies another.
    func play(_ cue: Cue, volume: Float = 1) {
        guard allowed(cue), UIApplication.shared.applicationState == .active, let data = file(cue) else { return }
        let asked: Double = ProcessInfo.processInfo.systemUptime
        PreviewMarks.card("asked", cue.rawValue)
        Task { await voice.play(cue, data: data, asked: asked, volume: volume) }
    }
    /// Gets the sounds of a moment about to come ready, so that they start with it.
    func prepare(_ cues: [Cue]) {
        let wanted: [(String, Data)] = cues.filter(allowed).compactMap { cue in file(cue).map { (cue.rawValue, $0) } }
        guard !wanted.isEmpty else { return }
        Task { await voice.prepare(wanted) }
    }
    /// A soft pluck for a value (0–1) under the finger; a quick swipe leaves some out, so it never rattles.
    func pluck(_ weight: Double) {
        let now: Double = ProcessInfo.processInfo.systemUptime
        guard now - lastPluck >= Cue.apart else { return }
        lastPluck = now
        let index: Int = Int((min(max(weight, 0), 1) * Double(Cue.plucks.count - 1)).rounded())
        play(Cue.plucks[index])
    }
    func stop() { Task { await voice.stop() } }
}

/// Waking the audio session and reading a sound can take a moment, so both happen away from the main thread. The session
/// stays awake for a few seconds after a sound, and sounds may ring over one another.
private actor SoundVoice {
    private var players: [String: [AVAudioPlayer]] = [:]
    private var awake = false
    private var sleep: Task<Void, Never>?
    private var watching = false
    private var lastPluck: Double = 0

    func prepare(_ sounds: [(String, Data)]) {
        wake()
        for (name, data) in sounds where players[name] == nil {
            if let player = try? AVAudioPlayer(data: data) { player.prepareToPlay(); players[name] = [player] }
        }
        restLater(after: 0)
    }
    func play(_ cue: FeedbackSounds.Cue, data: Data, asked: Double, volume: Float) {
        wake()
        guard fits(cue, asked: asked), let player = free(cue.rawValue, data: data) else {
            PreviewMarks.card("left out", cue.rawValue); restLater(after: 0)
            return
        }
        // The very first time, getting it ready can take a moment as well.
        if !player.isPlaying { player.prepareToPlay() }
        guard fits(cue, asked: asked) else { PreviewMarks.card("left out, late", cue.rawValue); restLater(after: 0); return }
        if FeedbackSounds.Cue.plucks.contains(cue) { lastPluck = ProcessInfo.processInfo.systemUptime }
        player.volume = volume
        player.currentTime = 0
        if !player.play() {
            // A call or another app took the audio: once more, awake again.
            awake = false
            wake()
            player.play()
        }
        PreviewMarks.card(player.isPlaying ? "rings" : "SILENT", cue.rawValue)
        restLater(after: player.duration)
    }
    private func fits(_ cue: FeedbackSounds.Cue, asked: Double) -> Bool {
        cue.fits(asked: asked, now: ProcessInfo.processInfo.systemUptime, lastPluck: lastPluck)
    }
    /// The app leaves the screen: what still rings fades out.
    func stop() {
        for player in players.values.joined() where player.isPlaying { player.setVolume(0, fadeDuration: 0.12) }
        sleep?.cancel()
        sleep = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(160)) } catch { return }
            await self?.rest()
        }
    }
    /// One that isn't sounding; up to three of a kind may ring together.
    private func free(_ name: String, data: Data) -> AVAudioPlayer? {
        let known: [AVAudioPlayer] = players[name] ?? []
        if let idle = known.first(where: { !$0.isPlaying }) { return idle }
        guard known.count < 3 else { return known.min { $0.currentTime > $1.currentTime } }
        guard let made = try? AVAudioPlayer(data: data) else { return nil }
        players[name] = known + [made]
        return made
    }
    private func wake() {
        sleep?.cancel()
        watch()
        guard !awake else { return }
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.ambient, mode: .default)
            try session.setActive(true)
            awake = true
        } catch { awake = false }
    }
    private func restLater(after length: TimeInterval) {
        sleep?.cancel()
        sleep = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(length + 6)) } catch { return }
            await self?.rest()
        }
    }
    private func rest() {
        for player in players.values.joined() { player.stop() }
        if awake { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
        awake = false
    }
    /// The phone's audio can restart; everything made before is then useless.
    private func watch() {
        guard !watching else { return }
        watching = true
        Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(named: AVAudioSession.mediaServicesWereResetNotification) { await self?.restarted() }
        }
        Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(named: AVAudioSession.interruptionNotification) { await self?.interrupted() }
        }
    }
    private func restarted() { players = [:]; awake = false }
    private func interrupted() { awake = false }
}

// MARK: - Moments

/// A moment worth telling, for ear and hand together.
enum Moment: Equatable {
    /// Something was kept. With an amount, the more it is, the deeper it sounds and the heavier it feels.
    case saved(cents: Int?)
    case received, reached, removed, returned, ready, caution, refused, opening, moon

    /// RM 5 and below is light, RM 1,000 and above deep, evenly by how many times larger it is.
    static func weight(cents: Int?) -> Double {
        guard let cents, cents != 0 else { return 0.2 }
        let ringgit: Double = Double(abs(cents)) / 100
        return min(max(log10(ringgit / 5) / log10(200), 0), 1)
    }
    var cue: FeedbackSounds.Cue {
        switch self {
        case .saved(let cents):
            let weight: Double = Self.weight(cents: cents)
            return weight < 0.45 ? .saved : (weight < 0.8 ? .savedMid : .savedDeep)
        case .received: return .deposit
        case .reached: return .goal
        case .removed: return .deleted
        case .returned: return .restored
        case .ready: return .ready
        case .caution: return .caution
        case .refused: return .refused
        case .opening: return .launch
        case .moon: return .moon
        }
    }
    var feel: Feel {
        switch self {
        case .saved(let cents): return .saved(Self.weight(cents: cents))
        case .received: return .received
        case .reached: return .reached
        case .removed: return .removed
        case .returned: return .returned
        case .ready: return .ready
        case .caution: return .caution
        case .refused: return .refused
        case .opening: return .opening
        case .moon: return .moon
        }
    }
}

@MainActor enum Feedback {
    /// A goal reached on one page is celebrated on the next one too; it rings once.
    static let once: Double = 3
    private static var reachedAt: Double = -once
    static func play(_ moment: Moment) {
        if moment == .reached {
            let now: Double = ProcessInfo.processInfo.systemUptime
            guard now - reachedAt > once else { return }
            reachedAt = now
        }
        FeedbackSounds.shared.play(moment.cue)
        FeedbackHaptics.play(moment.feel)
    }
    /// To try it in Settings, as often as wanted.
    static func sample(_ moment: Moment) {
        FeedbackSounds.shared.play(moment.cue)
        FeedbackHaptics.play(moment.feel)
    }
    /// The app is opening: its first sound and touch must be ready a fifth of a second from now.
    static func expectOpening() {
        FeedbackHaptics.prepare()
        FeedbackSounds.shared.prepare([.launch, .landed])
    }
    /// A form that will end in Save has opened: everything its end needs is made ready.
    static func expectSave() {
        FeedbackHaptics.prepare()
        FeedbackSounds.shared.prepare([.saved, .savedMid, .savedDeep, .flight])
    }
    /// The finger passes over a value, `weight` (0–1) of the largest there.
    static func slide(_ weight: Double) {
        FeedbackHaptics.play(.tick(weight))
        FeedbackSounds.shared.pluck(weight)
    }
    /// A day or a month without spending is felt, faintly, and not heard.
    static func slide(_ cents: Int, of largest: Int) {
        guard cents != 0, largest > 0 else { FeedbackHaptics.play(.tick(0)); return }
        slide(min(1, Double(abs(cents)) / Double(largest)))
    }
}

/// What was just saved is told when it arrives. If a star carries it to the total, the chime waits and sounds as the star
/// lands; if none does, it sounds at once. Either way exactly once, and whatever follows from it is told after it.
@MainActor final class ArrivalCue {
    static let shared = ArrivalCue { Feedback.play($0) }
    /// Long enough to learn whether a star sets out, too short to notice.
    static let patience: Double = 0.09
    /// A star that never lands doesn't swallow the chime. It takes a second; a busy phone may need longer.
    nonisolated static let longest: Double = 2.6 * PreviewMarks.slow
    /// Between a chime and what follows from it.
    static let breath: Double = 0.55
    private let tell: @MainActor (Moment) -> Void
    private var waiting: Moment?
    private var timer: Task<Void, Never>?
    private var queue: [@MainActor () -> Void] = []
    /// When the next thing may be told.
    private var free: Double = 0
    init(tell: @escaping @MainActor (Moment) -> Void) { self.tell = tell }

    func offer(_ moment: Moment) {
        land()
        waiting = moment
        land(after: Self.patience)
    }
    /// A star has taken it along. False when there is nothing to take. One that calls at two bank cards may take longer.
    @discardableResult func carry(atMost seconds: Double = ArrivalCue.longest) -> Bool {
        guard waiting != nil else { return false }
        land(after: seconds)
        return true
    }
    func land() {
        timer?.cancel(); timer = nil
        guard let moment = waiting else { return }
        waiting = nil
        free = ProcessInfo.processInfo.systemUptime + Self.breath
        tell(moment)
        let queued: [@MainActor () -> Void] = queue
        queue = []
        for action in queued { follow(action) }
    }
    /// Something that comes of it, such as a budget now nearly used: never over the chime, but a breath after it, and
    /// each a breath after the one before.
    func follow(_ action: @escaping @MainActor () -> Void) {
        guard waiting == nil else { queue.append(action); return }
        let now: Double = ProcessInfo.processInfo.systemUptime
        let at: Double = max(now, free)
        free = at + Self.breath
        guard at > now else { action(); return }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(at - now))
            action()
        }
    }
    private func land(after seconds: Double) {
        timer?.cancel()
        timer = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
            // Taken along at the last moment: the sleep was over, the wait is not.
            guard !Task.isCancelled else { return }
            self?.land()
        }
    }
}
