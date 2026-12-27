import SwiftUI
import UIKit
import Charts

/// Shared presentation pieces in Apple's own style: flat grouped panels, glass icon buttons,
/// icon tiles, row labels, avatars, dashboard section headers and share chips, empty and
/// loading states, and the spending charts.
/// Presentation only; no ledger behaviour lives here. Motion is the system's, and the few
/// content animations honour Reduce Motion and the "playfulAnimations" setting (shown in
/// Settings as "Animations").
enum ElegantMotion {
    static var enabled: Bool { UserDefaults.standard.object(forKey: "playfulAnimations") as? Bool ?? true }
    /// The animation, or nil when Reduce Motion is on or Animations is off, for changes started by an action.
    @MainActor static func allowed(_ animation: Animation) -> Animation? {
        enabled && !UIAccessibility.isReduceMotionEnabled ? animation : nil
    }
}

private struct AnimationsOnKey: EnvironmentKey { static var defaultValue: Bool { ElegantMotion.enabled } }
extension EnvironmentValues {
    /// The "Animations" setting, set once at the app's root so every screen follows it as soon as it changes.
    var yuejiAnimationsOn: Bool {
        get { self[AnimationsOnKey.self] }
        set { self[AnimationsOnKey.self] = newValue }
    }
    /// True when the person wants less motion, through iOS (Reduce Motion) or the app's own Animations setting.
    /// Screens read this rather than the system value alone, so the setting is never only partly obeyed.
    var yuejiReduceMotion: Bool { accessibilityReduceMotion || !yuejiAnimationsOn }
}

extension View {
    /// A tap of feedback when `trigger` changes, unless Haptics is off in Settings.
    func yuejiHaptic<T: Equatable>(_ feedback: SensoryFeedback, trigger: T) -> some View {
        sensoryFeedback(feedback, trigger: trigger) { _, _ in
            UserDefaults.standard.object(forKey: "feedbackHaptics") as? Bool ?? true
        }
    }
}

/// Animate a changed monetary value in place; never count up from a fake opening balance.
private struct LedgerAmountMotion: ViewModifier {
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @AppStorage("playfulAnimations") private var animations = true
    let cents: Int
    func body(content: Content) -> some View {
        content.monospacedDigit()
            .contentTransition(reduceMotion || !animations ? .identity : .numericText(value: Double(cents)))
            .animation(reduceMotion || !animations ? nil : YueJiMotion.content, value: cents)
    }
}
extension View {
    func ledgerAmountMotion(_ cents: Int) -> some View { modifier(LedgerAmountMotion(cents: cents)) }
}

/// The tone of an empty or status state. It picks the symbol's colour.
enum IslandMood: String { case happy, excited, worried, sad, sleepy }

// MARK: - Panels and buttons

/// A panel exactly like the system's grouped sections in iOS 26/27: the secondary grouped
/// background with continuous corners, flat, with no outline or shadow.
struct ElegantCard: ViewModifier {
    var padding: CGFloat = 16
    var radius: CGFloat = YueJiShape.card
    func body(content: Content) -> some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(IslandTheme.card, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

extension View {
    func elegantCard(padding: CGFloat = 16, radius: CGFloat = YueJiShape.card) -> some View {
        modifier(ElegantCard(padding: padding, radius: radius))
    }
}

/// What can be done on a page, offered as the entry form offers its categories: tinted tiles in one white card, a tap
/// each. At the largest text sizes each gets a line of its own, so no word is broken in half.
struct QuickActionBar<Content: View>: View {
    /// Inside a card of the list already, it brings none of its own.
    var inCard = false
    @Environment(\.dynamicTypeSize) private var typeSize
    @ViewBuilder let content: () -> Content
    var body: some View {
        let large: Bool = typeSize.isAccessibilitySize
        let layout: AnyLayout = large
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 4))
        if inCard {
            layout { content() }
        } else {
            layout { content() }
                .padding(.horizontal, large ? 20 : 10).padding(.top, 18).padding(.bottom, 15)
                .background(IslandTheme.card, in: RoundedRectangle(cornerRadius: YueJiShape.card, style: .continuous))
        }
    }
}

extension Binding {
    /// True while the question is about this one. A question belongs on the row or the button that raises it: iOS 26 lets it
    /// grow out of the view it hangs on, and one that hangs on the page shows up in the middle, pointing at something else.
    func asks<Item: Identifiable>(about id: Item.ID) -> Binding<Bool> where Value == Item? {
        Binding<Bool>(get: { wrappedValue?.id == id }, set: { if !$0, wrappedValue?.id == id { wrappedValue = nil } })
    }
}

/// An action as a tile with its name underneath, exactly as large and as tinted as a category in the entry form.
struct QuickActionButton: View {
    let title: String
    let symbol: String
    var tint: Color = IslandTheme.accent
    var identifier: String? = nil
    let action: () -> Void
    var body: some View {
        if let identifier { button.accessibilityIdentifier(identifier) } else { button }
    }
    private var button: some View {
        Button(action: action) { QuickActionLabel(title: title, symbol: symbol, tint: tint) }
            .buttonStyle(TilePressStyle())
            .accessibilityLabel(title)
    }
}

/// A tile's name has two lines. A single long word has one, a little smaller where it must be, so it is never broken in two.
enum TileCaption {
    static func lines(_ title: String) -> Int { title.contains(" ") ? 2 : 1 }
}

/// The face of such an action, also for what is a button of its own kind, such as the photo picker.
struct QuickActionLabel: View {
    let title: String
    let symbol: String
    var tint: Color = IslandTheme.accent
    @Environment(\.isEnabled) private var enabled
    @Environment(\.dynamicTypeSize) private var typeSize
    private var ink: Color { enabled ? tint : IslandPalette.pebble }
    var body: some View {
        if typeSize.isAccessibilitySize {
            HStack(spacing: 14) {
                IslandIconTile(symbol: symbol, color: ink, size: 46).modifier(TileZoomSource())
                Text(title).font(.body.weight(.medium)).foregroundStyle(enabled ? Color.primary : Color.secondary)
                    .multilineTextAlignment(.leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
        } else {
            ChoiceTile(title: title, symbol: symbol, color: ink, chosen: false)
        }
    }
}

/// Subtle press feedback for tappable panels: a slight dip and dim that springs back.
struct ElegantPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        ElegantPressBody(configuration: configuration)
    }
}

private struct ElegantPressBody: View {
    let configuration: ButtonStyleConfiguration
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    var body: some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion && ElegantMotion.enabled ? 0.985 : 1)
            .opacity(configuration.isPressed ? 0.88 : 1)
            .animation(reduceMotion || !ElegantMotion.enabled ? nil : YueJiMotion.press, value: configuration.isPressed)
    }
}

/// A springier press for small tiles, whose dip has to show around a finger.
struct TilePressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { TilePressBody(configuration: configuration) }
}

private struct TilePressBody: View {
    let configuration: ButtonStyleConfiguration
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    var body: some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.94 : 1)
            .opacity(configuration.isPressed ? 0.86 : 1)
            .animation(reduceMotion ? nil : YueJiMotion.pop, value: configuration.isPressed)
    }
}

extension View {
    /// A finger needs more room than small words or a symbol take: the reach goes past them on every side, while the
    /// layout stays as if it did not.
    func fingerRoom(_ across: CGFloat = 12, _ along: CGFloat = 13) -> some View {
        fingerRoom(EdgeInsets(top: along, leading: across, bottom: along, trailing: across))
    }
    /// The same with its own reach on each side, for something that stands close to another button.
    func fingerRoom(_ room: EdgeInsets) -> some View {
        padding(room)
            .contentShape([.interaction, .accessibility], Rectangle())
            .padding(EdgeInsets(top: -room.top, leading: -room.leading, bottom: -room.bottom, trailing: -room.trailing))
    }
}

/// Words that do something, in a heading or on a line of their own, such as "Select all": in the colour of the app's
/// commands, red where something is taken away, and easier to hit than they look.
struct RowWordStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { RowWordBody(configuration: configuration) }
}

private struct RowWordBody: View {
    let configuration: ButtonStyleConfiguration
    @Environment(\.isEnabled) private var enabled
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    private var ink: AnyShapeStyle {
        if !enabled { return AnyShapeStyle(Color.secondary) }
        return configuration.role == .destructive ? AnyShapeStyle(IslandPalette.coral) : AnyShapeStyle(.tint)
    }
    var body: some View {
        configuration.label
            .foregroundStyle(ink)
            .fingerRoom()
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.96 : 1)
            .opacity(configuration.isPressed ? 0.6 : 1)
            .animation(reduceMotion ? nil : YueJiMotion.pop, value: configuration.isPressed)
    }
}

/// A single clear action for review workflows. Its footprint stays fixed while
/// loading, with no looping decoration or layout animation on an entire Form.
struct LedgerPrimaryActionStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .labelStyle(TightLabelStyle(spacing: 8))
            .font(.body.weight(.semibold)).multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, minHeight: 28)
            .padding(.horizontal, 16).padding(.vertical, 12)
            // The same soft wash as the app's other buttons, as wide as its row.
            .foregroundStyle(enabled ? IslandTheme.accent : Color.secondary)
            .background {
                Capsule().fill(IslandTheme.card)
                    .overlay(Capsule().fill((enabled ? IslandTheme.accent : Color.secondary).opacity(enabled ? 0.13 : 0.06)))
                    .overlay(Capsule().strokeBorder((enabled ? IslandTheme.accent : Color.secondary).opacity(0.3), lineWidth: 1))
            }
            .contentShape(Capsule())
            .opacity(configuration.isPressed ? 0.9 : 1)
            .scaleEffect(configuration.isPressed && !reduceMotion && ElegantMotion.enabled ? 0.985 : 1)
            .animation(reduceMotion || !ElegantMotion.enabled ? nil : YueJiMotion.press, value: configuration.isPressed)
    }
}

struct LedgerWorkflowHeading: View {
    let title: String
    let subtitle: String
    let symbol: String
    var tint: Color = IslandTheme.accent
    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            IslandIconTile(symbol: symbol, color: tint, size: 46).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.headline).foregroundStyle(.primary)
                Text(subtitle).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }.padding(.vertical, 8).accessibilityElement(children: .combine)
    }
}

// MARK: - Icons, rows and avatars

/// A small symbol right before its words. In a list row the system's own style gives every symbol a wide column, which
/// pulls a caption's symbol and words apart.
struct TightLabelStyle: LabelStyle {
    var spacing: CGFloat = 5
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: spacing) {
            configuration.icon
            configuration.title
        }
    }
}
extension LabelStyle where Self == TightLabelStyle {
    static var tight: TightLabelStyle { TightLabelStyle() }
}

extension View {
    /// List buttons tint their label blue, and `.primary` and `.secondary` inside it follow that tint. A row that is
    /// content rather than a command keeps the text inks with this.
    func rowInk() -> some View {
        foregroundStyle(Color.primary, Color.secondary, Color(uiColor: .tertiaryLabel))
    }
    /// A row with ink of its own does not pale by itself when it can't be used yet.
    func faintWhenDisabled() -> some View { modifier(FaintWhenDisabled()) }
    /// A switcher or a headline that sits on the page itself, in line with the title, above the cards. The list rounds
    /// the corners of every section, unseen ones too, and cuts whatever touches them: words that start a section need
    /// 12 points above them, and words that end one need 12 below.
    func pageRow(top: CGFloat = 3, bottom: CGFloat = 4) -> some View {
        listRowInsets(EdgeInsets(top: top, leading: 0, bottom: bottom, trailing: 0))
            .listRowBackground(Color.clear).listRowSeparator(.hidden)
    }
    /// A list under a small title starts close to it, instead of after the gap the system leaves for a heading.
    func underInlineTitle() -> some View { contentMargins(.top, 10, for: .scrollContent) }
}

/// The round tick in front of a row that can be chosen, the same wherever several are picked.
struct ChoiceTick: View {
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    let on: Bool
    /// Green where the tick says "done" and not "chosen".
    var tint: Color = IslandTheme.accent
    var body: some View {
        Image(systemName: on ? "checkmark.circle.fill" : "circle")
            .font(.title2).foregroundStyle(on ? tint : Color(uiColor: .tertiaryLabel))
            .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
            .accessibilityHidden(true)
    }
}

/// Where a row keeps room for a small button of its own.
private struct RowActionSpot: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        if value == nil { value = nextValue() }
    }
}
extension View {
    /// The room for a small button in a row that opens something itself. iOS 26 gives a tap on a button inside a link's
    /// label to the link, so the row only keeps the room and `rowAction` lays the real button on it.
    func rowActionSpot() -> some View {
        hidden().anchorPreference(key: RowActionSpot.self, value: .bounds) { $0 }
    }
    func rowAction<Action: View>(@ViewBuilder _ action: @escaping () -> Action) -> some View {
        overlayPreferenceValue(RowActionSpot.self) { spot in
            GeometryReader { proxy in
                if let spot {
                    let place: CGRect = proxy[spot]
                    action().frame(width: place.width, height: place.height).position(x: place.midX, y: place.midY)
                }
            }
        }
    }
}

/// The arrow a button row draws itself when tapping it opens an editor, as a navigation row does.
struct RowChevron: View {
    var body: some View {
        Image(systemName: "chevron.forward").font(.footnote.weight(.semibold))
            .foregroundStyle(Color(uiColor: .tertiaryLabel)).accessibilityHidden(true)
    }
}

/// A row that opens more under it, in place of the system's dark, larger arrow: the quiet one of every other row, turning
/// down once open. The whole row can be tapped, so a label must not hold a button of its own.
struct QuietDisclosureStyle: DisclosureGroupStyle {
    func makeBody(configuration: Configuration) -> some View {
        QuietDisclosureRow(configuration: configuration)
        if configuration.isExpanded { configuration.content }
    }
}
private struct QuietDisclosureRow: View {
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    let configuration: DisclosureGroupStyleConfiguration
    var body: some View {
        let open: Bool = configuration.isExpanded
        Button {
            withAnimation(reduceMotion ? nil : YueJiMotion.standard) { configuration.isExpanded.toggle() }
        } label: {
            HStack(spacing: 10) {
                configuration.label.frame(maxWidth: .infinity, alignment: .leading)
                RowChevron().rotationEffect(.degrees(open ? 90 : 0))
            }
            .contentShape(Rectangle())
        }
        .rowInk()
        .accessibilityValue(open ? tr("已展开", "Expanded", "Dikembangkan") : tr("已收起", "Collapsed", "Diringkaskan"))
    }
}

/// Every icon of the app: the symbol in its colour on a rounded tile tinted with that colour. `filled` gives the solid
/// tile with a white symbol, and only says "chosen": a category, a kind of entry, an answer. A tile that can't be chosen
/// is never solid.
struct IslandIconTile: View {
    let symbol: String
    let color: Color
    var size: CGFloat = 44
    var filled = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    /// Stronger on dark cards, as in the kit, and with Increase Contrast.
    private var tintOpacity: Double {
        (scheme == .dark ? 0.24 : 0.14) + (contrast == .increased ? 0.12 : 0)
    }
    /// Lit from above: a little brighter at the top, with a hairline that catches the light. No shadow.
    private var tintedFill: LinearGradient {
        LinearGradient(colors: [color.opacity(tintOpacity * 1.3), color.opacity(tintOpacity * 0.8)], startPoint: .top, endPoint: .bottom)
    }
    private var litEdge: LinearGradient {
        LinearGradient(colors: [Color.white.opacity(0.42), Color.white.opacity(0.04)], startPoint: .top, endPoint: .bottom)
    }
    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * (filled ? 0.44 : 0.42), weight: .semibold))
            .foregroundStyle(filled ? Color.white : color)
            .frame(width: size, height: size)
            .background {
                if filled {
                    RoundedRectangle(cornerRadius: size * 0.24, style: .continuous).fill(color.gradient)
                        .overlay { RoundedRectangle(cornerRadius: size * 0.24, style: .continuous).strokeBorder(litEdge, lineWidth: 0.75) }
                } else {
                    RoundedRectangle(cornerRadius: size * 0.3, style: .continuous).fill(tintedFill)
                        .overlay { RoundedRectangle(cornerRadius: size * 0.3, style: .continuous).strokeBorder(color.opacity(0.14), lineWidth: 0.5) }
                }
            }
    }
}

/// A row that does something at once: its tile, what it does, and the whole row to tap.
struct ActionRow: View {
    let title: String
    let symbol: String
    var color: Color = IslandPalette.sky
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            IslandRowLabel(title: title, symbol: symbol, color: color).contentShape(Rectangle()).faintWhenDisabled()
        }
    }
}

private struct FaintWhenDisabled: ViewModifier {
    @Environment(\.isEnabled) private var enabled
    func body(content: Content) -> some View { content.opacity(enabled ? 1 : 0.4) }
}

/// A row that leads somewhere: a small tinted tile like a category's, its name and, at the end, what is set or waiting
/// there now, so nothing has to be opened to know it. A `note` is only for a row that can't be understood without one.
struct IslandRowLabel: View {
    let title: String
    let symbol: String
    var color: Color = IslandPalette.leaf
    var value: String? = nil
    /// What the value says needs doing.
    var alert = false
    var note: String? = nil
    private var name: some View { Text(title).foregroundStyle(Color.primary) }
    private var ink: Color { alert ? IslandPalette.pumpkin : Color.secondary }
    var body: some View {
        HStack(spacing: 12) {
            // With a second line it is as tall as a record, and so is its tile.
            IslandIconTile(symbol: symbol, color: color, size: note == nil ? 34 : 44).accessibilityHidden(true)
            words
                // Inside a button a second line would stand in the middle.
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
        }
        .padding(.vertical, 1)
        .accessibilityElement(children: .combine)
    }
    @ViewBuilder private var words: some View {
        if let note {
            VStack(alignment: .leading, spacing: 2) {
                name
                Text(note).font(.footnote).foregroundStyle(Color.secondary)
            }
        } else if let value, !value.isEmpty {
            // Beside each other, or under each other where one of them is long.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    name.lineLimit(1)
                    Spacer(minLength: 0)
                    Text(value).monospacedDigit().foregroundStyle(ink).lineLimit(1)
                }
                VStack(alignment: .leading, spacing: 2) {
                    name
                    Text(value).font(.subheadline).monospacedDigit().foregroundStyle(ink)
                }
            }
        } else {
            name
        }
    }
}

/// A round monogram avatar with a stable palette colour per name and a check once settled.
struct IslandAvatar: View {
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    let name: String
    var settled = false
    var size: CGFloat = 44
    /// Fixed per friend: "Amy" and "amy " share a colour everywhere.
    private var color: Color {
        let colors = [IslandPalette.mint, IslandPalette.sky, IslandPalette.lavender, IslandPalette.berry,
                      IslandPalette.coral, IslandPalette.pumpkin, IslandPalette.lagoon]
        let hash = friendKey(name).unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF }
        return colors[hash % colors.count]
    }
    var body: some View {
        Text(String(name.prefix(1)).uppercased())
            .font(.system(size: size * 0.40, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(Circle().fill(color.gradient))
            .overlay(alignment: .bottomTrailing) {
                if settled {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: size * 0.34, weight: .bold))
                        .foregroundStyle(.white, IslandPalette.mint)
                        .offset(x: 3, y: 3)
                        .transition(.scale(scale: 0.2).combined(with: .opacity))
                }
            }
            .animation(reduceMotion ? nil : YueJiMotion.pop, value: settled)
    }
}

// MARK: - Dashboard sections

/// A section's heading, as quiet as the headings in the sheet with the kinds of entry, so that the cards and their
/// amounts lead. When there is more to see, an action such as "View all" stands at the end.
struct DashboardSectionHeader: View {
    let title: String
    var actionTitle: String? = nil
    var action: () -> Void = {}
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(title)
                .font(.headline)
                .foregroundStyle(Color.secondary)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 12)
            if let actionTitle {
                Button(action: action) {
                    Text(actionTitle).font(.subheadline.weight(.semibold)).foregroundStyle(IslandTheme.accent)
                        .frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(actionTitle + tr("：", ": ", ": ") + title)
            }
        }
        .textCase(nil)
    }
}

// MARK: - Empty and loading states

/// The picture of a page with nothing in it: one symbol in a soft tile, like the one at the top of an entry's details.
struct EmptyPicture: View {
    let mood: IslandMood
    /// What the page is about; nil for the sign of the mood.
    var symbol: String?
    private var look: (symbol: String, color: Color) {
        if let symbol { return (symbol, IslandPalette.sky) }
        switch mood {
        case .excited: return ("checkmark", IslandPalette.mint)
        case .worried: return ("magnifyingglass", IslandPalette.sky)
        case .sad: return ("exclamationmark", IslandPalette.pumpkin)
        case .sleepy, .happy: return ("tray", IslandPalette.sky)
        }
    }
    var body: some View {
        Image(systemName: look.symbol)
            .font(.system(size: 30, weight: .semibold)).foregroundStyle(look.color)
            .frame(width: 76, height: 76)
            .background(look.color.opacity(0.14), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .padding(.bottom, 8)
            .accessibilityHidden(true)
    }
}

/// The small print under a card. A short note is shown whole; of a long one the first sentence, and a tap opens the rest,
/// so a page is no longer than what one does on it.
struct FootNote: View {
    let words: String
    @State private var open = false
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    init(_ words: String) { self.words = words }
    /// The first sentence of a long note, or nil when the note is shown whole.
    nonisolated static func lead(_ words: String) -> String? {
        let wide: Bool = words.unicodeScalars.contains { (0x4E00...0x9FFF).contains(Int($0.value)) }
        guard words.count > (wide ? 34 : 84) else { return nil }
        let end: Range<String.Index>? = wide ? words.range(of: "。") : words.range(of: ". ")
        guard let end, words[end.upperBound...].contains(where: { !$0.isWhitespace }) else { return nil }
        return String(words[..<end.upperBound]).trimmingCharacters(in: .whitespaces)
    }
    var body: some View {
        if !open, let lead = Self.lead(words) {
            Button { withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { open = true } } label: {
                (Text(lead) + Text(verbatim: "  ") + Text(Image(systemName: "info.circle")).foregroundColor(IslandTheme.accent))
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(words)
        } else {
            Text(words)
        }
    }
}

/// An empty state with the measures of Apple's `ContentUnavailableView`: a symbol, a title, a
/// message and optional actions. `.excited` is for "all done". The system's own view, in a list, now and then left the
/// picture out or cut the title off at large text sizes; this one always shows all of it.
struct IslandEmptyState<Actions: View>: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let title: String
    let message: String?
    let mood: IslandMood
    let symbol: String?
    let actions: Actions
    init(title: String, message: String? = nil, mood: IslandMood = .sleepy, symbol: String? = nil, @ViewBuilder actions: () -> Actions) {
        self.title = title; self.message = message; self.mood = mood; self.symbol = symbol; self.actions = actions()
    }
    var body: some View {
        VStack(spacing: 8) {
            EmptyPicture(mood: mood, symbol: symbol)
            words
            actions.padding(.top, 12)
        }
        .padding(.vertical, 20)
        // In the middle of a page; in a list as tall as it is.
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    private var words: some View {
        VStack(spacing: 5) {
            Text(title).font(.title2.bold()).accessibilityAddTraits(.isHeader)
            if let message { Text(message).font(.subheadline).foregroundStyle(.secondary) }
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, typeSize.isAccessibilitySize ? 0 : 16)
    }
}
extension IslandEmptyState where Actions == EmptyView {
    init(title: String, message: String? = nil, mood: IslandMood = .sleepy, symbol: String? = nil) {
        self.init(title: title, message: message, mood: mood, symbol: symbol) { EmptyView() }
    }
}

/// Shown while the ledger loads when the opening is turned off.
struct YueJiLoadingView: View {
    var body: some View {
        VStack(spacing: 16) {
            AppIconPicture(size: 84)
            Text(tr("正在读取账本", "Loading ledger", "Memuatkan lejar"))
                .font(.subheadline).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("正在读取账本", "Loading ledger", "Memuatkan lejar"))
    }
}

/// Before the account is known: nothing for a moment, because opening the app rarely takes longer, then a ring.
struct OpeningSpinner: View {
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @State private var waited = false
    var body: some View {
        ZStack {
            if waited { RingSpinner(size: 34).transition(.opacity) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("正在打开", "Opening", "Sedang dibuka"))
        .task {
            do { try await Task.sleep(for: .milliseconds(700)) } catch { return }
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.3)) { waited = true }
        }
    }
}

// MARK: - Spending trend chart

struct SpendingTrendPoint: Identifiable, Equatable {
    let month: Date
    let cents: Int
    var id: String { monthKey(month) }
}

/// Six months of personal spending as Swift Charts bars in the app tint, as in Apple's
/// Health and Screen Time and the bar chart of the iOS 27 Builder kit: the selected month
/// is solid with its value above, the others lighter, and a dashed line marks the average
/// of the months with spending. Sliding a finger across the bars shows each month's value
/// with a light tick; letting go (or tapping) selects that month.
struct SpendingTrendChart: View {
    let points: [SpendingTrendPoint]
    let selected: Date
    var hidden = false
    var onSelect: (Date) -> Void = { _ in }
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @State private var grown = false
    /// The bar under the finger while scrubbing; it stands in for the selected month.
    @GestureState private var scrubbed: String?
    private func label(_ month: Date) -> String {
        month.formatted(.dateTime.month(.abbreviated).locale(Locale(identifier: AppLanguage.localeID)))
    }
    private func slide(over id: String) {
        Feedback.slide(points.first { $0.id == id }?.cents ?? 0, of: points.map(\.cents).max() ?? 0)
    }
    /// In ringgit, like the bars; none until two months have spending.
    private var average: Double? {
        let spent = points.map(\.cents).filter { $0 > 0 }
        guard spent.count >= 2 else { return nil }
        return Double(spent.reduce(0, +)) / Double(spent.count) / 100
    }
    var body: some View {
        let selectedKey = monthKey(selected)
        let emphasized = scrubbed ?? selectedKey
        Chart {
            ForEach(points) { point in
                let isSelected = point.id == emphasized
                BarMark(x: .value("Month", label(point.month)),
                        y: .value("Spent", grown || reduceMotion ? Double(point.cents) / 100 : 0),
                        width: .ratio(0.6))
                    .cornerRadius(6)
                    .foregroundStyle(isSelected ? IslandTheme.accent : IslandTheme.accent.opacity(0.28))
                    .annotation(position: .top, spacing: 4) {
                        if isSelected && !hidden && point.cents > 0 {
                            Text(money(point.cents))
                                .font(.caption2.weight(.semibold)).monospacedDigit()
                                .foregroundStyle(.secondary).lineLimit(1).fixedSize()
                        }
                    }
            }
            if let average = average {
                RuleMark(y: .value("Average", average))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                    .foregroundStyle(Color.secondary)
                    .annotation(position: .top, alignment: .leading, spacing: 2) {
                        // Hidden amounts keep the line but not its value.
                        Text(hidden ? tr("平均", "Avg", "Purata") : tr("平均 ", "Avg ", "Purata ") + money(Int((average * 100).rounded())))
                            .font(.caption2.weight(.medium)).monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
            }
        }
        // Hidden amounts hide the value axis; the bars keep their shape.
        .chartYAxis(hidden ? .hidden : .automatic)
        .chartOverlay { proxy in
            GeometryReader { geometry in
                // A tap picks a bar; a drag scrubs only once it is under way. One that begins at the first touch would take
                // the finger from the list, and a page dragged by its chart would not scroll.
                Rectangle().fill(Color.clear).contentShape(Rectangle())
                    .onTapGesture { location in
                        guard let id = pointID(at: location, proxy: proxy, geometry: geometry),
                              let point = points.first(where: { $0.id == id }) else { return }
                        slide(over: id)
                        onSelect(point.month)
                    }
                    .simultaneousGesture(DragGesture(minimumDistance: 15)
                        .updating($scrubbed) { value, state, _ in
                            state = isChartScrub(value.translation) ? pointID(at: value.location, proxy: proxy, geometry: geometry) : nil
                        }
                        .onEnded { value in
                            guard isChartScrub(value.translation),
                                  let id = pointID(at: value.location, proxy: proxy, geometry: geometry),
                                  let point = points.first(where: { $0.id == id }) else { return }
                            onSelect(point.month)
                        })
                    .accessibilityHidden(true)
            }
        }
        .frame(height: 180)
        .onChange(of: scrubbed) { _, value in if let value { slide(over: value) } }
        .animation(reduceMotion ? nil : YueJiMotion.content, value: selectedKey)
        .animation(reduceMotion ? nil : .smooth(duration: 0.16), value: scrubbed)
        .animation(reduceMotion ? nil : YueJiMotion.content, value: points)
        .onAppear {
            guard !grown else { return }
            if reduceMotion || !ElegantMotion.enabled { grown = true } else { withAnimation(YueJiMotion.meter) { grown = true } }
        }
    }
    /// The month (its key) of the bar under a point of the chart.
    private func pointID(at location: CGPoint, proxy: ChartProxy, geometry: GeometryProxy) -> String? {
        guard let plot = proxy.plotFrame else { return nil }
        let x = location.x - geometry[plot].origin.x
        guard let name: String = proxy.value(atX: x) else { return nil }
        return points.first { label($0.month) == name }?.id
    }
}

/// A drag that is mostly sideways, or a tap: a chart scrub. A mostly vertical drag is the
/// page scrolling and leaves the chart alone.
func isChartScrub(_ translation: CGSize) -> Bool {
    abs(translation.height) <= max(10, abs(translation.width))
}

/// Which sector of a donut a tap landed on. Sectors run clockwise from twelve o'clock in
/// the order given; the middle and the corners hit nothing.
enum DonutHitTest {
    static func sector(at location: CGPoint, in plot: CGRect, sectors: [(id: String, cents: Int)], innerRatio: CGFloat = 0.5) -> String? {
        let total = sectors.reduce(0) { $0 + $1.cents }
        let dx = location.x - plot.midX, dy = location.y - plot.midY
        let radius = min(plot.width, plot.height) / 2
        let distance = (dx * dx + dy * dy).squareRoot()
        guard total > 0, distance <= radius, distance >= radius * innerRatio else { return nil }
        var angle = atan2(Double(dx), Double(-dy))
        if angle < 0 { angle += 2 * .pi }
        var remaining = angle / (2 * .pi) * Double(total)
        for sector in sectors {
            remaining -= Double(sector.cents)
            if remaining < 0 { return sector.id }
        }
        return nil
    }
}

// MARK: - Spending by category

struct CategorySlice: Identifiable, Equatable {
    let category: String
    let cents: Int
    let color: Color
    var id: String { category }
}

/// Where the month's spending went, as the donut beside the expenses card's amount in the
/// kit's Mobile Banking app: a thick ring with one rounded sector per category in the
/// category's colour. Tapping a sector picks its category (tap it again, or the middle, to
/// clear): the others fade and the middle shows its share. Decorative for VoiceOver; the
/// card's amount and the category rows carry the same figures.
struct SpendingDonutChart: View {
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    let slices: [CategorySlice]
    var size: CGFloat = 116
    /// The picked category, if any.
    var selection: String? = nil
    /// Called with the tapped category, or nil to clear. Without it the ring only shows.
    var onSelect: ((String?) -> Void)? = nil
    private var total: Int { slices.reduce(0) { $0 + $1.cents } }
    var body: some View {
        Chart(slices) { slice in
            SectorMark(angle: .value("Spent", Double(slice.cents) / 100),
                       innerRadius: .ratio(0.6),
                       outerRadius: .ratio(selection == slice.category ? 1 : 0.92), angularInset: 1.5)
                .cornerRadius(4)
                .foregroundStyle(slice.color)
                .opacity(selection == nil || selection == slice.category ? 1 : 0.3)
        }
        .chartLegend(.hidden)
        .ringReveal()
        .chartOverlay { proxy in
            GeometryReader { geometry in
                if let onSelect {
                    Rectangle().fill(Color.clear).contentShape(Rectangle())
                        .onTapGesture { location in
                            guard let plot = proxy.plotFrame else { return }
                            let picked = DonutHitTest.sector(at: location, in: geometry[plot],
                                                             sectors: slices.map { (id: $0.category, cents: $0.cents) })
                            let next = picked == selection ? nil : picked
                            guard next != selection else { return }
                            FeedbackHaptics.selection()
                            withAnimation(reduceMotion ? nil : .spring(response: 0.38, dampingFraction: 0.76)) {
                                onSelect(next)
                            }
                        }
                }
            }
        }
        .overlay {
            if let picked = slices.first(where: { $0.category == selection }) {
                VStack(spacing: 0) {
                    Text(String(format: "%.0f%%", Double(picked.cents) / Double(max(total, 1)) * 100))
                        .font(.subheadline.weight(.bold)).monospacedDigit()
                    Text(categoryLabel(picked.category))
                        .font(.caption2).foregroundStyle(.secondary)
                        .lineLimit(1).minimumScaleFactor(0.7)
                }
                .frame(width: size * 0.5)
                .allowsHitTesting(false)
                .transition(.opacity)
            }
        }
        .frame(width: size, height: size)
        .animation(reduceMotion ? nil : YueJiMotion.content, value: slices)
        .animation(reduceMotion ? nil : .spring(response: 0.38, dampingFraction: 0.76), value: selection)
        .accessibilityHidden(true)
    }
}

// MARK: - Spending by merchant

/// The colours of a category's merchant split, in a fixed order, largest merchant first:
/// Apple's system teal, orange, indigo, pink and purple. Red and green keep their spending
/// and income meaning. In dark mode teal and orange step down (hue held) to sit with the
/// others on the dark card. The order passes the dataviz palette checks in both modes for
/// every pair of sectors that can touch, the wrap-around to the first included, so they
/// stay apart with colour blindness too. "Other" is a recessive grey.
enum MerchantPalette {
    static let slots: [Color] = [
        dynamic(light: 0x00C3D0, dark: 0x03A6B1),
        dynamic(light: 0xFF8D28, dark: 0xD87403),
        dynamic(light: 0x6155F5, dark: 0x6D7CFF),
        dynamic(light: 0xFF2D55, dark: 0xFF375F),
        dynamic(light: 0xCB30E0, dark: 0xDB34F2),
    ]
    static let other = dynamic(light: 0x8E8E93, dark: 0x48484A)
    private static func dynamic(light: Int, dark: Int) -> Color {
        Color(uiColor: UIColor { traits in rgb(traits.userInterfaceStyle == .dark ? dark : light) })
    }
    private static func rgb(_ value: Int) -> UIColor {
        UIColor(red: CGFloat((value >> 16) & 0xFF) / 255, green: CGFloat((value >> 8) & 0xFF) / 255,
                blue: CGFloat(value & 0xFF) / 255, alpha: 1)
    }
}

/// One merchant's part of a category's month: what it cost me in that category, over how
/// many payments, and its colour. The last slice may be "Other", the merchants past the
/// fifth folded together.
struct MerchantSlice: Identifiable, Equatable {
    /// The merchant's key, or "" for "Other" (no merchant's key is empty).
    let id: String
    /// The merchants it covers: its own key, or every key folded into "Other".
    let merchants: Set<String>
    let name: String
    let cents: Int
    let payments: Int
    let color: Color

    /// Payments group by merchant name, ignoring case and spacing.
    /// Those without a shop have a key no shop can have, apart from "Other".
    static func key(for entry: Expense) -> String { entry.isNamed ? entry.merchantKey : "-" }

    /// A category's month by merchant, largest first: the top five in the palette's order,
    /// then the rest folded into one grey "Other", so the donut never needs a sixth hue.
    /// The amounts are my share in the category, so they add up to its total.
    static func split(_ entries: [Expense], category: String) -> [MerchantSlice] {
        var groups: [String: (name: String, cents: Int, payments: Int)] = [:]
        for entry in entries {
            let cents = entry.personalAmount(category: category)
            guard cents > 0 else { continue }
            let id = Self.key(for: entry)
            var group = groups[id] ?? (name: entry.shopName, cents: 0, payments: 0)
            group.cents += cents
            group.payments += 1
            groups[id] = group
        }
        let ranked = groups.sorted {
            $0.value.cents == $1.value.cents ? $0.value.name < $1.value.name : $0.value.cents > $1.value.cents
        }
        let palette = MerchantPalette.slots
        var slices = ranked.prefix(palette.count).enumerated().map { index, merchant in
            MerchantSlice(id: merchant.key, merchants: [merchant.key], name: merchant.value.name,
                          cents: merchant.value.cents, payments: merchant.value.payments, color: palette[index])
        }
        let rest = ranked.dropFirst(palette.count)
        if !rest.isEmpty {
            let count = rest.count
            slices.append(MerchantSlice(
                id: "", merchants: Set(rest.map { $0.key }),
                name: tr("其他 \(count) 家商户", count == 1 ? "1 other merchant" : "\(count) other merchants", "\(count) peniaga lain"),
                cents: rest.reduce(0) { $0 + $1.value.cents }, payments: rest.reduce(0) { $0 + $1.value.payments },
                color: MerchantPalette.other))
        }
        return slices
    }
}

/// A category's month split by merchant, drawn like the Overview's donut: one rounded sector
/// per merchant in the merchant palette. Tapping a sector selects it (tap it again, or the
/// middle, to clear): the others fade and the middle shows its share. Decorative for
/// VoiceOver; the merchant rows carry the same figures and the same selection.
struct MerchantDonutChart: View {
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    let slices: [MerchantSlice]
    @Binding var selection: String?
    var size: CGFloat = 132
    private var total: Int { slices.reduce(0) { $0 + $1.cents } }
    var body: some View {
        Chart(slices) { slice in
            SectorMark(angle: .value("Spent", Double(slice.cents) / 100),
                       innerRadius: .ratio(0.6), angularInset: 1.5)
                .cornerRadius(4)
                .foregroundStyle(slice.color)
                .opacity(selection == nil || selection == slice.id ? 1 : 0.3)
        }
        .chartLegend(.hidden)
        .ringReveal()
        .chartOverlay { proxy in
            GeometryReader { geometry in
                Rectangle().fill(Color.clear).contentShape(Rectangle())
                    .onTapGesture { location in
                        guard let plot = proxy.plotFrame else { return }
                        select(at: location, in: geometry[plot])
                    }
            }
        }
        .overlay {
            if let selected = slices.first(where: { $0.id == selection }) {
                Text(share(selected.cents))
                    .font(.headline).monospacedDigit()
                    .foregroundStyle(.primary)
                    .allowsHitTesting(false)
            }
        }
        .frame(width: size, height: size)
        .animation(reduceMotion ? nil : YueJiMotion.content, value: slices)
        .animation(reduceMotion ? nil : YueJiMotion.standard, value: selection)
        .accessibilityHidden(true)
    }
    private func share(_ cents: Int) -> String {
        String(format: "%.0f%%", Double(cents) / Double(max(total, 1)) * 100)
    }
    /// The sector under a tap on the ring; the middle and the corners clear the selection.
    private func select(at location: CGPoint, in plot: CGRect) {
        let picked = DonutHitTest.sector(at: location, in: plot, sectors: slices.map { (id: $0.id, cents: $0.cents) })
        let next = picked == selection ? nil : picked
        guard next != selection else { return }
        FeedbackHaptics.selection()
        withAnimation(reduceMotion ? nil : YueJiMotion.standard) { selection = next }
    }
}

// MARK: - Shared motion: tiles, celebrations, chart reveals, receipt scanning

/// The one corner of every card, the same as the system gives a list's section. A small icon tile rounds 0.3 of its
/// size, and what can be picked in a row of words is a capsule.
enum YueJiShape {
    static let card: CGFloat = 26
}

/// The one tile look used by Tools: a flat grouped panel like the system's sections, with no glass, outline or
/// shadow, so tiles sit flush with the rest of the app.
private struct YueJiTileBackground: ViewModifier {
    let radius: CGFloat
    func body(content: Content) -> some View {
        content.background(IslandTheme.card, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

extension View {
    func yuejiTile(radius: CGFloat = YueJiShape.card) -> some View { modifier(YueJiTileBackground(radius: radius)) }
    /// One card says so each time `trigger` changes.
    func celebration(trigger: Int, message: String? = nil) -> some View { modifier(CelebrationModifier(trigger: trigger, message: message)) }
    /// A chart's marks draw in the first time it appears: from the left, or from the bottom for bars.
    func chartReveal(_ axis: Axis = .horizontal) -> some View { modifier(ChartReveal(axis: axis)) }
    /// A ring turns into place the first time it appears.
    func ringReveal() -> some View { modifier(RingReveal()) }
}

/// A goal is reached, or a week's challenges are all met: one card says so and leaves by itself.
struct CheerCard: View {
    let message: String
    let close: () -> Void
    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "checkmark").font(.system(size: 28, weight: .bold)).foregroundStyle(IslandPalette.mint)
                .frame(width: 68, height: 68)
                .background(IslandPalette.mint.opacity(0.14), in: Circle())
            Text(message).font(.title3.weight(.bold)).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 28).padding(.vertical, 28)
        .frame(maxWidth: 300)
        .background(IslandTheme.card, in: RoundedRectangle(cornerRadius: YueJiShape.card, style: .continuous))
        .onTapGesture(perform: close)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(message)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { close() }
        .accessibilityIdentifier("celebration.card")
        .task {
            Feedback.play(.reached)
            do { try await Task.sleep(for: .seconds(2.4)) } catch { return }
            close()
        }
    }
}

private struct CelebrationModifier: ViewModifier {
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    let trigger: Int
    let message: String?
    @State private var showing = false
    func body(content: Content) -> some View {
        content
            .overlay {
                ZStack {
                    if showing {
                        Color.black.opacity(0.24).ignoresSafeArea().onTapGesture { showing = false }.transition(.opacity)
                        CheerCard(message: message ?? "") { showing = false }
                            .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.94)))
                    }
                }
                .animation(reduceMotion ? .easeOut(duration: 0.2) : .spring(duration: 0.55, bounce: 0.22), value: showing)
            }
            .onChange(of: trigger) { _, _ in
                if let message, UIAccessibility.isVoiceOverRunning {
                    UIAccessibility.post(notification: .announcement, argument: message)
                }
                // A star may still be on its way with the money that did it.
                ArrivalCue.shared.follow { showing = true }
            }
    }
}

private struct ChartReveal: ViewModifier {
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @AppStorage("playfulAnimations") private var animations = true
    let axis: Axis
    @State private var progress: CGFloat = 0
    func body(content: Content) -> some View {
        let area = RevealArea(shown: progress, axis: axis)
        return content
            .chartPlotStyle { plot in plot.mask { area } }
            .onAppear {
                guard progress < 1 else { return }
                if reduceMotion || !animations { progress = 1 } else { withAnimation(.smooth(duration: 1.0)) { progress = 1 } }
            }
    }
}

/// What a chart's entrance has uncovered so far. It reaches a little past the plot, so a label or a dot standing out of
/// it isn't cut off.
private struct RevealArea: Shape {
    var shown: CGFloat
    let axis: Axis
    var animatableData: CGFloat {
        get { shown }
        set { shown = newValue }
    }
    func path(in rect: CGRect) -> Path {
        let full: CGRect = rect.insetBy(dx: -40, dy: -40)
        guard axis == .horizontal else {
            let height: CGFloat = full.height * shown
            return Path(CGRect(x: full.minX, y: full.maxY - height, width: full.width, height: height))
        }
        return Path(CGRect(x: full.minX, y: full.minY, width: full.width * shown, height: full.height))
    }
}

/// A ring drawn from twelve o'clock round the first time it is seen, turning into place as it goes.
private struct RingReveal: ViewModifier {
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @State private var turn: Double
    @MainActor init() { _turn = State(initialValue: ElegantMotion.allowed(YueJiMotion.tone) == nil ? 1 : 0) }
    func body(content: Content) -> some View {
        content
            .mask { RingWedge(turn: turn) }
            .rotationEffect(.degrees(-50 * (1 - turn)))
            .onAppear {
                guard turn < 1 else { return }
                withAnimation(.smooth(duration: 0.95).delay(0.1)) { turn = 1 }
            }
            .onChange(of: reduceMotion) { _, reduced in if reduced { turn = 1 } }
    }
}
private struct RingWedge: Shape {
    var turn: Double
    var animatableData: Double {
        get { turn }
        set { turn = newValue }
    }
    func path(in rect: CGRect) -> Path {
        // The picked part stands a little proud of the ring, so the whole ring shows once it is drawn.
        guard turn < 1 else { return Path(rect.insetBy(dx: -8, dy: -8)) }
        let middle = CGPoint(x: rect.midX, y: rect.midY)
        var path = Path()
        guard turn > 0 else { return path }
        path.move(to: middle)
        path.addArc(center: middle, radius: max(rect.width, rect.height), startAngle: .degrees(-90),
                    endAngle: .degrees(-90 + 360 * turn), clockwise: false)
        path.closeSubpath()
        return path
    }
}

/// Bars that stand up one after another, like a wave running along them, the first time they are seen.
struct BarWave {
    /// The motion of one bar among `count`.
    static func motion(_ index: Int, of count: Int) -> Animation {
        .spring(duration: 0.5, bounce: 0.22).delay(0.08 + 0.42 * Double(index) / Double(max(count, 1)))
    }
}

/// The receipt being read, with a scan line passing over it, instead of a bare spinner.
struct ReceiptScanningCard: View {
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    let image: UIImage
    let label: String
    @State private var sweep = false
    var body: some View {
        VStack(spacing: 10) {
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
                .frame(maxHeight: 260)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay {
                    GeometryReader { proxy in
                        let travel: CGFloat = max(0, proxy.size.height - 40)
                        LinearGradient(colors: [IslandPalette.sky.opacity(0), IslandPalette.sky.opacity(0.62), IslandPalette.sky.opacity(0)],
                                       startPoint: .top, endPoint: .bottom)
                            .frame(height: 40)
                            .offset(y: sweep ? travel : 0)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .opacity(reduceMotion ? 0 : 1)
                }
            HStack(spacing: 10) {
                ReadingRing()
                Text(label).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 4)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 1.3).repeatForever(autoreverses: true)) { sweep = true }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
    }
}

/// Something is being read.
struct ReadingRing: View {
    var size: CGFloat = 78
    var body: some View { RingSpinner(size: size * 0.5).frame(width: size * 0.6, height: size * 0.6) }
}

/// Something is being read, and what it is.
struct ReadingRow: View {
    let label: String
    var size: CGFloat = 78
    /// Stays empty for the first moment: for what is usually there at once.
    var patient = false
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @State private var waited = false
    var body: some View {
        HStack(spacing: 10) {
            ReadingRing(size: size)
            Text(label).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .opacity(patient && !waited ? 0 : 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .task {
            guard patient else { return }
            do { try await Task.sleep(for: .milliseconds(350)) } catch { return }
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.25)) { waited = true }
        }
    }
}

/// The same with the words below, for the middle of an empty space.
struct ReadingStack: View {
    let label: String
    var size: CGFloat = 78
    var body: some View {
        VStack(spacing: 8) {
            ReadingRing(size: size)
            Text(label).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
    }
}

/// A whole page at work: nothing for the first moment, because most saves take no longer and a flash only disturbs,
/// then the page steps back behind a veil with a ring in front of it.
struct PageAtWork: View {
    let label: String
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @State private var waited = false
    var body: some View {
        ZStack {
            if waited {
                Rectangle().fill(.regularMaterial).ignoresSafeArea().transition(.opacity)
                ReadingStack(label: label, size: 116)
                    .padding(.horizontal, 32)
                    .transition(reduceMotion ? AnyTransition.opacity : AnyTransition.opacity.combined(with: .scale(scale: 0.84)))
            }
        }
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .task {
            do { try await Task.sleep(for: .milliseconds(350)) } catch { return }
            withAnimation(reduceMotion ? nil : .spring(duration: 0.42, bounce: 0.22)) { waited = true }
        }
    }
}
extension View {
    /// A ring in front of this page while something is saved or made ready.
    func pageAtWork(_ working: Bool, _ label: String) -> some View {
        overlay {
            ZStack { if working { PageAtWork(label: label).transition(.opacity) } }
                .animation(.easeOut(duration: 0.24), value: working)
        }
    }
}

/// The dates under a chart of consecutive days: evenly spread, the first and the last standing inside the ends so that
/// neither is cut off. Three are enough: a fourth ran into its neighbour on a short stretch of days.
enum DayAxisMarks {
    static func spread(_ days: [Date], count: Int) -> [Date] {
        guard count > 1, days.count > count else { return days }
        var result: [Date] = []
        for step in 0..<count { result.append(days[(days.count - 1) * step / (count - 1)]) }
        return result
    }
    private static func anchor(_ index: Int, of count: Int) -> UnitPoint {
        if index == 0 { return .topLeading }
        return index == count - 1 ? .topTrailing : .top
    }
    @MainActor @AxisContentBuilder static func marks(_ days: [Date], count: Int = 3) -> some AxisContent {
        let ticks: [Date] = spread(days, count: count)
        let style: Date.FormatStyle = .dateTime.day().month(.abbreviated).locale(Locale(identifier: AppLanguage.localeID))
        AxisMarks(values: ticks) { value in
            AxisValueLabel(format: style, anchor: anchor(value.index, of: ticks.count))
        }
    }
}

/// The value under the finger while scrubbing a chart, shown above it.
struct ChartReadout: View {
    let title: String
    let value: String
    @Environment(\.dynamicTypeSize) private var typeSize
    var body: some View {
        let large: Bool = typeSize.isAccessibilitySize
        let layout: AnyLayout = large ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout(spacing: 6))
        layout {
            Text(title).foregroundStyle(.secondary)
            if !large { Spacer(minLength: 8) }
            Text(value).fontWeight(.semibold).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
        }
        .font(.subheadline)
        .accessibilityElement(children: .combine)
    }
}

/// A chart together with its readout: taller at the largest text sizes, where the words above and beside the bars grow.
struct ChartHeight: ViewModifier {
    let height: CGFloat
    @Environment(\.dynamicTypeSize) private var typeSize
    func body(content: Content) -> some View {
        content.frame(height: typeSize.isAccessibilitySize ? height * 1.6 : height)
    }
}
