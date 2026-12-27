import CoreHaptics
import SwiftUI

/// What the app says to the hand. It makes no sound: a light touch tells that something was kept, taken away or reached,
/// the same way wherever it happens. A switch in Settings turns it off, and nothing is ever told by touch alone.

// MARK: - Touch

/// One beat of a touch: a tap, or a swell when it has a length.
struct TouchBeat: Equatable {
    var at: Double
    /// How strong it is and how sharp, each 0–1.
    var force: Double
    var edge: Double
    var length: Double = 0
}

/// How a moment feels.
enum Feel: Equatable {
    /// Something on this page answered the finger.
    case press
    /// The finger slid on to another value; the larger it is (0–1), the heavier.
    case tick(Double)
    /// Something was kept; the more money it was (0–1), the deeper it goes.
    case saved(Double)
    case received, reached, removed, returned, ready
    /// Something came to rest in its place.
    case landed
    /// So many bank cards coming to rest one after another.
    case dealt(Int)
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
        case .landed: return [TouchBeat(at: 0, force: 0.62, edge: 0.3)]
        case .dealt(let count):
            return (0..<max(0, min(count, 9))).map { TouchBeat(at: 0.24 + 0.04 * Double($0), force: 0.46 - 0.025 * Double($0), edge: 0.5) }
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

// MARK: - Moments

/// A moment worth telling.
enum Moment: Equatable {
    /// Something was kept. With an amount, the more it is, the heavier it feels.
    case saved(cents: Int?)
    case received, reached, removed, returned, ready, caution, refused

    /// RM 5 and below is light, RM 1,000 and above deep, evenly by how many times larger it is.
    static func weight(cents: Int?) -> Double {
        guard let cents, cents != 0 else { return 0.2 }
        let ringgit: Double = Double(abs(cents)) / 100
        return min(max(log10(ringgit / 5) / log10(200), 0), 1)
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
        }
    }
}

@MainActor enum Feedback {
    /// A goal reached on one page is celebrated on the next one too; it is felt once.
    static let once: Double = 3
    private static var reachedAt: Double = -once
    static func play(_ moment: Moment) {
        if moment == .reached {
            let now: Double = ProcessInfo.processInfo.systemUptime
            guard now - reachedAt > once else { return }
            reachedAt = now
        }
        FeedbackHaptics.play(moment.feel)
    }
    /// To try it in Settings, as often as wanted.
    static func sample(_ moment: Moment) {
        FeedbackHaptics.play(moment.feel)
    }
    /// A form that will end in Save has opened: everything its end needs is made ready.
    static func expectSave() {
        FeedbackHaptics.prepare()
    }
    /// The finger passes over a value, `weight` (0–1) of the largest there. It is felt, never heard.
    static func slide(_ weight: Double) { FeedbackHaptics.play(.tick(weight)) }
    /// A day or a month without spending is felt faintly.
    static func slide(_ cents: Int, of largest: Int) {
        guard cents != 0, largest > 0 else { FeedbackHaptics.play(.tick(0)); return }
        slide(min(1, Double(abs(cents)) / Double(largest)))
    }
}

/// What was just saved is told at once. Whatever follows from it, such as a budget now nearly used, comes a breath later,
/// and each a breath after the one before.
@MainActor final class ArrivalCue {
    static let shared = ArrivalCue { Feedback.play($0) }
    static let breath: Double = 0.55
    private let tell: @MainActor (Moment) -> Void
    /// When the next thing may be told.
    private var free: Double = 0
    init(tell: @escaping @MainActor (Moment) -> Void) { self.tell = tell }

    func offer(_ moment: Moment) {
        free = ProcessInfo.processInfo.systemUptime + Self.breath
        tell(moment)
    }
    func follow(_ action: @escaping @MainActor () -> Void) {
        let now: Double = ProcessInfo.processInfo.systemUptime
        let at: Double = max(now, free)
        free = at + Self.breath
        guard at > now else { action(); return }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(at - now))
            action()
        }
    }
}
