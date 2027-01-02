import SwiftUI
import UIKit

/// The card every details page opens with, in the shape of an account's: a white tile with the thing's own symbol, its
/// name and a line about it, then its one figure in large type and what belongs to that figure. Under it come the
/// buttons, then the titled sections, and Delete last; editing is the pencil in the corner.

// MARK: - A card's colours from any colour

extension CardTone {
    /// The colour as it is on a light page, so a card looks the same by day and by night.
    init(_ color: Color) {
        let light: UIColor = UIColor(color).resolvedColor(with: UITraitCollection(userInterfaceStyle: .light))
        var r: CGFloat = 0
        var g: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 1
        light.getRed(&r, green: &g, blue: &b, alpha: &a)
        func clean(_ value: CGFloat) -> Double { min(1, max(0, Double(value))) }
        self.init(red: clean(r), green: clean(g), blue: clean(b))
    }
}

extension BankCardLook {
    init(top: CardTone, bottom: CardTone, ink: CardTone) {
        self.top = top
        self.bottom = bottom
        self.ink = ink
    }
    /// A card in the colour of a tile: deep enough for white words, or kept bright under dark ones where the colour is a
    /// warm, light one that would turn brown.
    static func tinted(_ tone: CardTone) -> BankCardLook {
        let white = CardTone(0xFFFFFF)
        let black = CardTone(0x000000)
        let warm: Bool = tone.red > 0.85 && tone.green > 0.5 && tone.blue < 0.6
        if warm { return BankCardLook(top: tone.mixed(with: white, 0.12), bottom: tone, ink: CardTone(0x1F1A10)) }
        var top: CardTone = tone
        for _ in 0..<40 where top.contrast(with: white) < 4.7 { top = top.mixed(with: black, 0.05) }
        return BankCardLook(top: top, bottom: top.mixed(with: black, 0.3), ink: white)
    }
    static func tinted(_ color: Color) -> BankCardLook { tinted(CardTone(color)) }
}

// MARK: - The card

/// What a card says largest.
enum DetailFigure: Equatable {
    /// An amount in ringgit; nil while amounts are hidden.
    case cents(Int?)
    /// An amount in another currency, already written out.
    case written(String)
    /// Something that is counted: "5" and "of 8 days".
    case count(String, String)
    /// Words, where there is no figure.
    case words(String)
}

struct DetailCard<Mark: View, Note: View>: View {
    private let look: BankCardLook
    private let title: String
    private let line: String
    private let label: String
    private let figure: DetailFigure
    private let mark: Mark
    private let note: Note
    @ScaledMetric(relativeTo: .largeTitle) private var size: CGFloat = 40

    /// `note` is given the card's ink: grey and the signal colours can't be read on it.
    init(look: BankCardLook, title: String, line: String = "", label: String = "", figure: DetailFigure,
         @ViewBuilder mark: () -> Mark, @ViewBuilder note: (Color) -> Note) {
        self.look = look
        self.title = title
        self.line = line
        self.label = label
        self.figure = figure
        self.mark = mark()
        self.note = note(look.ink.color)
    }
    @ViewBuilder private func large(_ ink: Color) -> some View {
        switch figure {
        case .cents(let cents):
            HeroAmount(cents: cents, size: size, tint: ink, unit: ink)
                .lineLimit(1).minimumScaleFactor(0.5)
                .accessibilityLabel(cents.map { money($0) } ?? tr("金额已隐藏", "Amount hidden", "Amaun disembunyikan"))
        case .written(let text):
            Text(HeroAmount.styled(text, size: size, ink: ink)).lineLimit(1).minimumScaleFactor(0.5).accessibilityLabel(text)
        case .count(let count, let rest):
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(count).font(.system(size: size, weight: .bold)).monospacedDigit()
                Text(rest).font(.title3.weight(.semibold)).monospacedDigit()
            }
            .lineLimit(1).minimumScaleFactor(0.6)
        case .words(let text):
            Text(text).font(.title2.weight(.bold)).fixedSize(horizontal: false, vertical: true)
        }
    }
    var body: some View {
        let ink: Color = look.ink.color
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                mark
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline).fixedSize(horizontal: false, vertical: true)
                    if !line.isEmpty { Text(line).font(.footnote.weight(.medium)).fixedSize(horizontal: false, vertical: true) }
                }
            }
            if !label.isEmpty { Text(label).font(.footnote.weight(.semibold)).fixedSize(horizontal: false, vertical: true).padding(.top, 24) }
            large(ink).padding(.top, label.isEmpty ? 16 : 0)
            VStack(alignment: .leading, spacing: 6) { note }
                .font(.footnote.weight(.medium)).fixedSize(horizontal: false, vertical: true).padding(.top, 4)
        }
        .foregroundStyle(ink)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .background { BankCardSurface(look: look) }
        .modifier(TiltCard())
        .accessibilityElement(children: .combine)
    }
}

extension DetailCard where Mark == BankMark {
    /// A card in the colour of the row or the tool it was opened from, with the same symbol on white.
    init(symbol: String, color: Color, title: String, line: String = "", label: String = "", figure: DetailFigure,
         @ViewBuilder note: (Color) -> Note) {
        let look: BankCardLook = .tinted(color)
        self.init(look: look, title: title, line: line, label: label, figure: figure,
                  mark: { BankMark(identity: BankIdentity(look: look, logo: nil, symbol: symbol)) }, note: note)
    }
    /// A tool's own colour and symbol.
    init(tool: ToolRoute, title: String, label: String = "", figure: DetailFigure, @ViewBuilder note: (Color) -> Note) {
        self.init(symbol: tool.symbol, color: tool.color, title: title, label: label, figure: figure, note: note)
    }
}

extension DetailCard where Mark == PersonMark {
    init(person name: String, settled: Bool, label: String, figure: DetailFigure, @ViewBuilder note: (Color) -> Note) {
        let look: BankCardLook = .tinted(IslandAvatar.color(name))
        self.init(look: look, title: name, label: label, figure: figure,
                  mark: { PersonMark(name: name, look: look, settled: settled) }, note: note)
    }
}

/// A person on their own card: their letter in the card's colour, on white.
struct PersonMark: View {
    let name: String
    let look: BankCardLook
    var settled = false
    var body: some View {
        Text(String(name.prefix(1)).uppercased())
            .font(.system(size: 18, weight: .bold))
            .foregroundStyle(look.line(dark: false).color)
            .frame(width: 44, height: 44)
            .background(Circle().fill(Color.white))
            .overlay(alignment: .bottomTrailing) {
                if settled {
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 16, weight: .bold))
                        .foregroundStyle(Color.white, IslandPalette.mint).offset(x: 3, y: 3)
                }
            }
            .accessibilityHidden(true)
    }
}

extension View {
    /// Where a details page's card stands in its list.
    func cardRow() -> some View { pageRow(top: 6, bottom: 6) }
}

extension Section where Parent == DashboardSectionHeader, Content: View, Footer == EmptyView {
    /// A section under the same title as on the account's page and the tabs.
    init(titled title: String, @ViewBuilder content: () -> Content) {
        self.init(content: content, header: { DashboardSectionHeader(title: title) })
    }
}
