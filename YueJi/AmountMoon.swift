import SwiftUI

/// The moon beside an amount that is being typed, on every page that asks for one, as it sits beside the Overview's total.
/// Its eyes are on the figure, its star turns with each digit, it looks at what is picked below, worries when the month
/// hasn't got that much, says what the amount means when it is tapped, and lends its star to the entry that is saved.
/// With Reduce Motion or Animations off it sits there with the same face.

// MARK: - What it knows

/// What a page tells the moon beside its amount.
struct AmountCompany: Equatable {
    /// How it feels about the amount as it stands; nil leaves that to the moon.
    var mood: MoonMood? = nil
    /// What it says when it is tapped.
    var words: String? = nil
    /// What is picked below the amount. When that changes it looks there.
    var picked = ""
    /// Goes up with each try to save without an amount.
    var missing = 0
    /// Being saved: it cheers and lets its star go.
    var saving = false
}

/// What a payment does to today's share of the budget and to the month's.
enum AmountMeaning: Equatable {
    /// Nothing typed yet.
    case empty
    /// No budget to compare with: what the month comes to.
    case month(Int)
    /// What is left for today after it.
    case fits(Int)
    /// More than today's share by this much; the month still has it.
    case overDay(Int)
    /// More than the month has left by this much.
    case overMonth(Int)

    /// `cents` is the part of the payment that counts, `spent` what the month has come to before it.
    static func of(_ cents: Int?, todayLeft: Int?, monthLeft: Int?, spent: Int) -> AmountMeaning {
        guard let cents, cents > 0 else { return .empty }
        guard let monthLeft else { return .month(spent + cents) }
        if cents > monthLeft { return .overMonth(cents - monthLeft) }
        guard let todayLeft else { return .month(spent + cents) }
        return cents > todayLeft ? .overDay(cents - todayLeft) : .fits(todayLeft - cents)
    }
    /// Nil where nothing is the matter.
    var mood: MoonMood? {
        switch self {
        case .overMonth: return .worried
        default: return nil
        }
    }
    /// No amounts while they are hidden.
    func words(hidden: Bool) -> String {
        if self == .empty { return Self.asking }
        guard !hidden else { return Self.keeping }
        switch self {
        case .empty: return Self.asking
        case .month(let sum):
            return tr("加上这笔，这个月一共 \(money(sum))。", LocalizedPhrase("With this one the month comes to \(money(sum))."), "Dengan ini, jumlah bulan ini \(money(sum)).")
        case .fits(let left):
            return tr("付了这笔，今天还可以花 \(money(left))。", LocalizedPhrase("After this you can still spend \(money(left)) today."), "Selepas ini anda masih boleh belanja \(money(left)) hari ini.")
        case .overDay(let more):
            return tr("比今天的份额多 \(money(more))，这个月还够。", LocalizedPhrase("That is \(money(more)) over today's share. The month can take it."), "Lebih \(money(more)) daripada bahagian hari ini. Bulan ini masih cukup.")
        case .overMonth(let more):
            return tr("比这个月剩下的多 \(money(more))。", LocalizedPhrase("That is \(money(more)) more than the month has left."), "Lebih \(money(more)) daripada baki bulan ini.")
        }
    }
    static var asking: String { tr("多少钱？我来记。", "How much was it? I'll note it down.", "Berapa? Biar saya catat.") }
    static var keeping: String { tr("一笔一笔，我都记着。", "I keep every one of them.", "Setiap satu saya simpan.") }
}

/// The words of the moon beside an amount. They are drawn over the page, because a list row cuts off whatever leaves it.
@MainActor final class AmountTalk: ObservableObject {
    static let shared = AmountTalk()
    @Published private(set) var words: String?
    /// The moon that speaks, on the screen.
    private(set) var moon: CGRect = .zero
    /// When one was last there. The kinds of entry are forms of their own: the next one's moon is simply there, instead of
    /// rising again.
    var seen = Date.distantPast
    private var hushing: Task<Void, Never>?

    func say(_ words: String, by moon: CGRect, for seconds: Double = 3.4) {
        hushing?.cancel()
        self.moon = moon
        self.words = words
        hushing = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
            self?.words = nil
        }
    }
    func hush() {
        hushing?.cancel()
        if words != nil { words = nil }
    }
}

// MARK: - Its seat

/// An amount in a row, for the moon beside it.
struct AmountHere {
    let amount: String
    let incoming: Bool
    let bounds: Anchor<CGRect>
}
struct AmountHereKey: PreferenceKey {
    static let defaultValue: AmountHere? = nil
    static func reduce(value: inout AmountHere?, nextValue: () -> AmountHere?) { value = value ?? nextValue() }
}
private struct AmountRoomKey: EnvironmentKey { static let defaultValue: CGFloat = 0 }
extension EnvironmentValues {
    /// What the moon beside an amount takes of its row.
    var amountRoom: CGFloat {
        get { self[AmountRoomKey.self] }
        set { self[AmountRoomKey.self] = newValue }
    }
}
extension View {
    /// The moon sits at the right of this row, beside the `EntryAmountRow` in it.
    func amountMoon(_ company: AmountCompany = AmountCompany()) -> some View { modifier(AmountMoonSeat(company: company)) }
}

private struct AmountMoonSeat: ViewModifier {
    let company: AmountCompany
    @Environment(\.dynamicTypeSize) private var typeSize
    func body(content: Content) -> some View {
        // With the largest text the amount needs the whole row.
        let here: Bool = !typeSize.isAccessibilitySize
        content
            .environment(\.amountRoom, here ? AmountMoon.width : 0)
            .frame(maxWidth: .infinity, minHeight: here ? AmountMoon.size : 0, alignment: .leading)
            .overlayPreferenceValue(AmountHereKey.self) { value in
                GeometryReader { proxy in
                    if here, let value {
                        let row: CGRect = proxy[value.bounds]
                        AmountMoon(amount: value.amount, incoming: value.incoming, company: company)
                            .position(x: proxy.size.width - AmountMoon.width / 2, y: max(AmountMoon.size / 2, row.maxY + 4 - AmountMoon.size / 2))
                    }
                }
            }
    }
}

// MARK: - The moon

private struct AmountMoon: View {
    static let size: CGFloat = 92
    /// With the light around it, which a list row would cut off.
    static let width: CGFloat = 104
    let amount: String
    let incoming: Bool
    let company: AmountCompany
    /// Where its attention is.
    private enum Watched { case page, amount, below }
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @State private var watched: Watched = .page
    /// A passing feeling.
    @State private var passing: MoonMood?
    @State private var hops = 0
    @State private var high: Double = 0.3
    @State private var risen = false
    @State private var place: CGRect = .zero
    @State private var calming: Task<Void, Never>?

    private var mood: MoonMood {
        if company.saving { return .cheer }
        if let passing { return passing }
        if amount.isEmpty { return .curious }
        // Money coming in pleases it, once it has seen the last digit.
        return company.mood ?? (incoming && watched == .page ? .proud : .happy)
    }
    private var words: String {
        if amount.isEmpty { return AmountMeaning.asking }
        if let words = company.words { return words }
        return incoming ? tr("进账啦！我来记好。", "Money in! I'll note it down.", "Wang masuk! Biar saya catat.") : AmountMeaning.keeping
    }
    /// In the drawing's units. A curious moon looks away from the amount by itself, so its eyes have further to go.
    private var look: CGPoint {
        switch watched {
        case .below: return CGPoint(x: -9, y: 15)
        case .amount: return CGPoint(x: -18 + min(9, 1.3 * Double(amount.count)), y: 5)
        case .page: return amount.isEmpty && !company.saving ? CGPoint(x: -21, y: 10) : .zero
        }
    }

    var body: some View {
        MoonFriend(mood: mood, size: Self.size, hops: hops, high: high, star: !company.saving, look: look)
            .background { MoonGlow(size: 108) }
            .scaleEffect(risen ? 1 : 0.2, anchor: UnitPoint(x: 0.5, y: 0.9))
            .opacity(risen ? 1 : 0)
            .moonTap(speak)
            .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }) { place = $0 }
            .onChange(of: place.minY.rounded()) { _, _ in AmountTalk.shared.hush() }
            .onAppear(perform: rise)
            .onDisappear {
                AmountTalk.shared.seen = Date()
                AmountTalk.shared.hush()
            }
            .onChange(of: amount) { old, new in typed(from: old, to: new) }
            .onChange(of: company.picked) { _, _ in
                AmountTalk.shared.hush()
                hop(0.5)
                attend(.below, feeling: .cheer, for: 1)
            }
            .onChange(of: company.missing) { _, _ in
                hop(0.6)
                AmountTalk.shared.say(AmountMeaning.asking, by: place)
            }
            .onChange(of: company.saving) { _, saving in if saving { letGo() } }
            .accessibilityElement(children: .ignore)
            .accessibilityHidden(true)
    }

    // MARK: What it does

    /// It comes up once the page has risen, unless the form before this one had it already.
    private func rise() {
        guard !risen else { return }
        guard !reduceMotion, Date().timeIntervalSince(AmountTalk.shared.seen) > 1 else { risen = true; return }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(320))
            withAnimation(.spring(duration: 0.5, bounce: 0.42)) { risen = true }
            try? await Task.sleep(for: .milliseconds(180))
            hop(0.5)
        }
    }
    private func hop(_ height: Double) {
        high = height
        hops += 1
    }
    /// It looks somewhere, and back at the page after a while.
    private func attend(_ what: Watched, feeling: MoonMood? = nil, for seconds: Double) {
        calming?.cancel()
        watched = what
        passing = feeling
        calming = Task { @MainActor in
            do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
            watched = .page
            passing = nil
        }
    }
    private func typed(from old: String, to new: String) {
        AmountTalk.shared.hush()
        // The digits already there when a page opens weren't typed.
        if new.count == old.count + 1 { hop(0.24) }
        attend(.amount, for: 1.6)
    }
    /// The entry takes its star along.
    private func letGo() {
        AmountTalk.shared.hush()
        hop(0.8)
        let k: CGFloat = place.width / 832
        guard k > 0 else { return }
        MoonStage.shared.lend(CGPoint(x: place.minX + 565 * k, y: place.minY + 284 * k))
    }
    private func speak() {
        Feedback.play(.moon)
        hop(0.7)
        attend(.page, feeling: company.mood == nil ? .proud : company.mood, for: 2.8)
        AmountTalk.shared.say(words, by: place)
    }
}

// MARK: - Its words

/// Over a form: the bubble under the moon.
struct AmountWordsLayer: View {
    @ObservedObject private var talk = AmountTalk.shared
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    var body: some View {
        GeometryReader { proxy in
            let origin: CGPoint = proxy.frame(in: .global).origin
            let moon: CGRect = talk.moon.offsetBy(dx: -origin.x, dy: -origin.y)
            ZStack(alignment: .topTrailing) {
                Color.clear
                if let words = talk.words {
                    MoonSpeech(words: words, tail: proxy.size.width - 14 - moon.midX)
                        .id(words)
                        .transition(coming)
                        .padding(.trailing, 14)
                        .offset(y: moon.maxY - 4)
                }
            }
            .animation(reduceMotion ? nil : .spring(duration: 0.42, bounce: 0.3), value: talk.words)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
    /// It grows out of its own tip.
    private var coming: AnyTransition {
        guard !reduceMotion else { return .opacity }
        let tip = UnitPoint(x: 0.8, y: 0)
        return .asymmetric(insertion: AnyTransition.scale(scale: 0.4, anchor: tip).combined(with: .opacity).animation(.spring(duration: 0.42, bounce: 0.34)),
                           removal: AnyTransition.scale(scale: 0.75, anchor: tip).combined(with: .opacity).animation(.easeIn(duration: 0.16)))
    }
}

/// The moon's words in their bubble, its point towards the moon above.
struct MoonSpeech: View {
    let words: String
    let tail: CGFloat
    var body: some View {
        let shape = MoonBubble(tail: tail, trailing: true)
        EvenLines { Text(words.unbrokenAmounts) }
            .font(.subheadline.weight(.semibold)).monospacedDigit()
            .foregroundStyle(Color.primary)
            .padding(.horizontal, 16).padding(.vertical, 12)
            .padding(.top, MoonBubble.point)
            .background { shape.fill(IslandTheme.card).overlay { shape.stroke(StarGold.thread, lineWidth: 1.5) } }
            .frame(maxWidth: 268, alignment: .trailing)
    }
}
