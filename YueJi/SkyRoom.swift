import SwiftUI
import UIKit

// MARK: - The free sky beside a page's words

/// The free space in a page's head: beside the title, and on the Overview around the moon as well.
///
/// One rule holds for everything that decorates, on ordinary days and at festivals: it never touches a word, a figure or a
/// button, and it never moves one. Large things stand clear of the words beside them, small drifting ones are gone before
/// they get there, and nothing is drawn below the head. This sky scrolls away with its title, so that stays true wherever
/// the page is.
struct SkyRoom: Equatable {
    /// The page's width, in points like everything here.
    let width: Double
    /// What has to stay as it is: the title, the line under it, the month with its total.
    let words: [CGRect]
    /// The clock, the battery and the bar's buttons. Everything but the stars stays below `ceiling` anyway.
    let bar: [CGRect]
    let ceiling: Double
    let floor: Double
    /// How much height the large things have.
    let high: Double
    /// Where the moon stands, if this page has it.
    let moon: CGPoint?

    /// How large things are: as the page is wide, and smaller where its head is low.
    var scale: Double { min(1.12, max(0.88, width / 402), high / 104) }
    /// Very large lettering needs the head for itself.
    var dressed: Bool { scale > 0.3 && width - side(from: ceiling + 1, to: ceiling + high - 1) > 104 }

    /// How far to the right the words reach between two heights.
    func side(from top: Double, to bottom: Double) -> Double {
        var side: Double = 0
        for one in words where bottom > Double(one.minY) && top < Double(one.maxY) { side = max(side, Double(one.maxX)) }
        return side
    }
    /// 0 where something so wide and high around a point would touch a word or leave the free sky, 1 once it is well clear.
    func clear(_ x: Double, _ y: Double, wide: Double, high: Double, soft: Double = 14) -> Double {
        let inside: Double = SkyInk.smooth(min(y - high - ceiling, floor - y - high) / soft)
        return inside > 0 ? min(inside, beside(x, y, wide: wide, high: high, soft: soft)) : 0
    }
    func clear(_ x: Double, _ y: Double, _ reach: Double, soft: Double = 14) -> Double { clear(x, y, wide: reach, high: reach, soft: soft) }
    /// The same for the words alone.
    func beside(_ x: Double, _ y: Double, wide: Double, high: Double, soft: Double) -> Double {
        SkyInk.smooth(SkyRoom.gap(words, x, y, wide, high) / soft)
    }
    /// For a star, which may stand between the bar's buttons too.
    func starlit(_ x: Double, _ y: Double) -> Double {
        SkyInk.smooth(min(floor - y, SkyRoom.gap(words, x, y, 4, 4), SkyRoom.gap(bar, x, y, 4, 4)) / 8)
    }
    /// How far a box around a point is from the nearest of some others; zero or less where they touch.
    private static func gap(_ boxes: [CGRect], _ x: Double, _ y: Double, _ wide: Double, _ high: Double) -> Double {
        var gap: Double = 1000
        for one in boxes {
            let across: Double = max(x - wide - Double(one.maxX), Double(one.minX) - x - wide)
            let down: Double = max(y - high - Double(one.maxY), Double(one.minY) - y - high)
            gap = min(gap, max(across, down))
        }
        return gap
    }

    /// Whether a line that reaches so far leaves too little beside it for the large things, which then stay above it, half as large.
    static func narrow(width: Double, line: Double) -> Bool { width - line < 128 }
    /// The head of a tab whose page is not scrolled. `top` is where its bar begins, under the clock. `title` and `line` say
    /// how far those words reach from the page's left edge, and how high they are; `moon` is where the Overview's moon stands.
    static func head(width: Double, top: Double, title: CGSize, line: CGSize = .zero, moon: CGRect? = nil) -> SkyRoom {
        let ceiling: Double = top + 46
        // With a line under it the title stands a little lower.
        let lower: Double = line.width > 0 ? 8 : 0
        let under: Double = ceiling + 12 + Double(title.height) + lower
        // Some air around the words: the sky leans a little with the phone.
        var words: [CGRect] = [CGRect(x: 0, y: ceiling - 6, width: Double(title.width) + 8, height: under - ceiling + 6)]
        if line.width > 0 { words.append(CGRect(x: 0, y: under - lower - 3, width: Double(line.width) + 8, height: Double(line.height) + 25)) }
        let bar: [CGRect] = [CGRect(x: 0, y: 0, width: width, height: top), CGRect(x: 0, y: top, width: 72, height: 48),
                             CGRect(x: width - 156, y: top, width: 156, height: 48)]
        guard let moon, Double(moon.minX) > width * 0.5, Double(moon.minY) > under else {
            // A field, a card or a row follows close under the words.
            let deep: Double = under - lower - ceiling + (line.width > 0 ? -2 : 7)
            return SkyRoom(width: width, words: words, bar: bar, ceiling: ceiling, floor: ceiling + deep, high: deep, moon: nil)
        }
        words.append(CGRect(x: 0, y: Double(moon.minY) - 4, width: Double(moon.minX) - 12, height: 900))
        // A long name in the line leaves too little beside it: the large things then stay above it.
        let narrow: Bool = SkyRoom.narrow(width: width, line: Double(line.width))
        let deep: Double = narrow ? under - lower - ceiling - 2 : min(104, Double(moon.minY) + 12 - ceiling)
        return SkyRoom(width: width, words: words, bar: bar, ceiling: ceiling, floor: Double(moon.maxY) - 2, high: deep, moon: CGPoint(x: moon.midX, y: moon.midY))
    }
    /// The card on the sky's own page: its words in the upper left corner, the moon in the lower right one.
    static func card(_ size: CGSize, words: CGSize) -> SkyRoom {
        let corner = CGRect(x: 0, y: 0, width: words.width + 26, height: words.height + 26)
        return SkyRoom(width: Double(size.width), words: [corner], bar: [], ceiling: 10, floor: Double(size.height) - 4, high: 104, moon: CGPoint(x: size.width * 0.812, y: 170))
    }
}

/// One moment of a sky in the room its page leaves.
struct SkyMoment {
    /// Seconds on any steady clock.
    let time: Double
    /// How far the scene has come in, 0–1.
    var come: Double = 1
    /// How much the moon has stirred it: 1 when it is touched, then fading.
    var stir: Double = 0
    let dark: Bool
    let room: SkyRoom
    /// How large the large things are, and the small ones, which shrink less in a low head.
    let k: Double, small: Double

    init(time: Double, dark: Bool, room: SkyRoom) {
        self.time = time
        self.dark = dark
        self.room = room
        k = room.scale
        small = SkyInk.mix(room.scale, 1, 0.3)
    }
    var width: Double { room.width }
    func across(_ part: Double) -> Double { room.width * part }
    /// So many points under the clock on the Overview; where there is less room, everything is nearer together.
    func under(_ points: Double) -> Double { room.ceiling + (points - 46) * k }
    /// Where one of a scene's large things would like to be, and how far it reaches from there with its swaying.
    struct Spot {
        let x: Double, y: Double, wide: Double, high: Double
        /// For something so wide and high at size 1, and how far it sways at that size.
        static func sized(_ x: Double, _ y: Double, _ size: Double, wide: Double, high: Double, sway: Double, lift: Double) -> Spot {
            Spot(x: x, y: y, wide: wide * size + sway, high: high * size + lift)
        }
    }
    /// Places for a scene's large things: clear of the words, of the page's edge and of each other. Where there isn't room for
    /// all of them the smallest stays away (nil).
    func row(_ spots: [Spot]) -> [CGPoint?] {
        var places = [CGPoint?](repeating: nil, count: spots.count)
        var here: [Int] = spots.indices.sorted { spots[$0].x < spots[$1].x }
        while !here.isEmpty {
            let from: [Double] = here.map { beside(spots[$0]) }
            var xs: [Double] = here.map { across(spots[$0].x) }
            // From the words to the right …
            for n in here.indices {
                xs[n] = max(xs[n], from[n])
                for m in 0..<n { if let gap = apart(spots[here[m]], spots[here[n]]) { xs[n] = max(xs[n], xs[m] + gap) } }
            }
            // … and back from the page's edge.
            for n in here.indices.reversed() {
                xs[n] = min(xs[n], room.width - spots[here[n]].wide * k)
                for m in (n + 1)..<here.count { if let gap = apart(spots[here[n]], spots[here[m]]) { xs[n] = min(xs[n], xs[m] - gap) } }
            }
            if here.count == 1 || here.indices.allSatisfy({ xs[$0] > from[$0] - 0.5 }) {
                for n in here.indices { places[here[n]] = CGPoint(x: max(xs[n], from[n]), y: under(spots[here[n]].y)) }
                return places
            }
            guard let least = here.min(by: { spots[$0].wide < spots[$1].wide }) else { break }
            here.removeAll { $0 == least }
        }
        return places
    }
    /// How far to the left it may be for the words' sake.
    private func beside(_ one: Spot) -> Double {
        let y: Double = under(one.y), high: Double = one.high * k
        return room.side(from: y - high, to: y + high) + one.wide * k
    }
    /// How far apart the middles of two things have to be, or nil where one hangs above the other.
    private func apart(_ one: Spot, _ other: Spot) -> Double? {
        abs(one.y - other.y) < (one.high + other.high) * 0.8 ? (one.wide + other.wide) * 0.9 * k : nil
    }
    /// A place, moved by how it sways at this moment.
    func swayed(_ place: CGPoint, _ dx: Double, _ dy: Double) -> CGPoint { CGPoint(x: Double(place.x) + dx * k, y: Double(place.y) + dy * k) }
    struct Arrival { let x: Double, y: Double, size: Double, light: Double }
    /// A large thing on the way to its place, out from behind the moon or in from the page's right edge. It rises first and comes
    /// across after that, around the words. At its place it is clear of them anyway; on the way it is seen only where it is.
    func enter(_ place: CGPoint, _ come: Double, wide: Double, high: Double) -> Arrival {
        let toX = Double(place.x), toY = Double(place.y)
        guard come < 1 else { return Arrival(x: toX, y: toY, size: 1, light: 1) }
        let from: CGPoint = room.moon ?? CGPoint(x: room.width + 40, y: toY)
        let rise: Double = 1 - pow(1 - come, 2.4), over: Double = pow(come, 1.8), size: Double = SkyInk.mix(0.35, 1, come)
        let x: Double = SkyInk.mix(Double(from.x), toX, over), y: Double = SkyInk.mix(Double(from.y), toY, rise)
        let clear: Double = room.clear(x, y, wide: wide * size, high: high * size, soft: 10)
        return Arrival(x: x, y: y, size: size, light: SkyInk.smooth(come * 3) * SkyInk.mix(clear, 1, SkyInk.smooth((come - 0.8) / 0.2)))
    }
}

/// What a tab's head says, for the sky beside it.
struct SkyHead: Equatable {
    let title: String
    /// The Overview has its greeting in a line under the title.
    var greets = false

    /// `line` is what that line says.
    @MainActor func room(width: Double, top: Double, line: String, moon: CGRect?) -> SkyRoom {
        let name: CGSize = SkyHead.size(of: self.title, .largeTitle, .bold)
        // Before iOS 26 the greeting is a row of the page, not of its head.
        guard #available(iOS 26.0, *), greets, !line.isEmpty else { return .head(width: width, top: top, title: name, moon: moon) }
        return .head(width: width, top: top, title: name, line: SkyHead.size(of: line, .footnote, .regular), moon: moon)
    }
    /// The first of some ways to say the line that leaves the sky its room, or else the last one.
    @MainActor static func fitting(_ lines: [String], width: CGFloat? = nil) -> String {
        let across: Double = Double(width ?? UIScreen.main.bounds.width)
        return lines.first { !SkyRoom.narrow(width: across, line: Double(size(of: $0, .footnote, .regular).width)) } ?? lines.last ?? ""
    }
    /// How far some words reach from the page's left edge, and how high they are, at the text size in use.
    @MainActor private static func size(of words: String, _ style: UIFont.TextStyle, _ weight: UIFont.Weight) -> CGSize {
        let font: UIFont = .systemFont(ofSize: UIFont.preferredFont(forTextStyle: style).pointSize, weight: weight)
        return CGSize(width: 16 + NSAttributedString(string: words, attributes: [.font: font]).size().width.rounded(.up), height: font.lineHeight)
    }
}

// MARK: - Where the head stands

/// Where a page's head stands: how far it has been scrolled, and where its moon is while it hasn't.
@MainActor final class SkyAnchor {
    /// Changes with every step of a scroll, so only the view that moves the sky listens to it.
    @MainActor final class Scroll: ObservableObject {
        /// Points up; below zero while the page is pulled down.
        @Published fileprivate(set) var up: CGFloat = 0
    }
    @MainActor final class Place: ObservableObject {
        @Published fileprivate(set) var moon: CGRect?
        /// Scrolled so far that nothing of the head is left.
        @Published fileprivate(set) var gone = false
    }
    let scroll = Scroll()
    let place = Place()
    /// The head has left the page by then.
    static let reach: CGFloat = 130
    /// How far down the page begins while it isn't scrolled. The bar grows shorter as its title leaves, so the most counts.
    private var rest: CGFloat = 0
    private var settling: Task<Void, Never>?

    /// Another text size: the bar is measured afresh.
    func forget() { rest = 0 }
    func scrolled(to offset: CGFloat, inset: CGFloat) {
        rest = max(rest, inset)
        let up: CGFloat = min(Self.reach, max(-260, offset + rest))
        if abs(up - scroll.up) > 0.2 { scroll.up = up }
        let gone: Bool = up >= Self.reach
        if gone != place.gone { place.gone = gone }
    }
    /// The moon is here now. Only its place on the resting page counts, as the sky moves with the page as a whole; whether
    /// the page rests is known a moment later.
    func moonStands(_ frame: CGRect) {
        guard abs(scroll.up) < 1, frame.width > 0 else { return }
        let steady = CGRect(x: frame.minX.rounded(), y: frame.minY.rounded(), width: frame.width.rounded(), height: frame.height.rounded())
        guard steady != place.moon else { return }
        if place.moon == nil { place.moon = steady }
        settling?.cancel()
        settling = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(90))
            guard !Task.isCancelled, let self, abs(self.scroll.up) < 1, self.place.moon != steady else { return }
            self.place.moon = steady
        }
    }
}

private struct SkyAnchorKey: EnvironmentKey { static let defaultValue: SkyAnchor? = nil }
extension EnvironmentValues {
    /// The anchor of the page a view is on, if that page has a sky.
    var skyAnchor: SkyAnchor? {
        get { self[SkyAnchorKey.self] }
        set { self[SkyAnchorKey.self] = newValue }
    }
}

/// Tells a page's sky how far the page is scrolled.
struct SkyScrollReader: ViewModifier {
    let anchor: SkyAnchor
    private struct Spot: Equatable { let offset: CGFloat; let inset: CGFloat }
    @ViewBuilder func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.onScrollGeometryChange(for: Spot.self, of: { Spot(offset: $0.contentOffset.y, inset: $0.contentInsets.top) }) { _, now in
                anchor.scrolled(to: now.offset, inset: now.inset)
            }
        } else { content }
    }
}

/// Tells it where the moon stands.
struct SkyMoonMark: ViewModifier {
    @Environment(\.skyAnchor) private var anchor
    func body(content: Content) -> some View {
        content.onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }) { frame in anchor?.moonStands(frame) }
    }
}

/// Moves the sky with its page, and lets it fade as the head leaves.
struct SkyLifted: ViewModifier {
    @ObservedObject var scroll: SkyAnchor.Scroll
    func body(content: Content) -> some View {
        content
            .opacity(1 - SkyInk.smooth(Double(scroll.up) / 96))
            .offset(y: -scroll.up)
    }
}
