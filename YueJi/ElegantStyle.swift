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

/// The tone of an empty or status state. It picks the moon's face.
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
                IslandIconTile(symbol: symbol, color: ink, size: 46)
                Text(title).font(.body.weight(.medium)).foregroundStyle(enabled ? Color.primary : IslandTheme.quiet)
                    .multilineTextAlignment(.leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
        } else {
            ChoiceTile(title: title, symbol: symbol, color: ink, chosen: false, named: enabled)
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

/// A single clear action for review workflows. Its footprint stays fixed while
/// loading, with no looping decoration or layout animation on an entire Form.
struct LedgerPrimaryActionStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold)).multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, minHeight: 28)
            .padding(.horizontal, 16).padding(.vertical, 12)
            // The same soft wash as the app's other buttons, as wide as its row.
            .foregroundStyle(enabled ? IslandTheme.accent : IslandTheme.quiet)
            .background {
                Capsule().fill(IslandTheme.card)
                    .overlay(Capsule().fill((enabled ? IslandTheme.accent : IslandTheme.quiet).opacity(enabled ? 0.13 : 0.06)))
                    .overlay(Capsule().strokeBorder((enabled ? IslandTheme.accent : IslandTheme.quiet).opacity(0.3), lineWidth: 1))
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
                Text(subtitle).font(.subheadline).foregroundStyle(IslandTheme.quiet).fixedSize(horizontal: false, vertical: true)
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

extension Binding {
    /// True while the question is about this one. A question belongs on the row or the button that raises it: iOS 26 lets it
    /// grow out of the view it hangs on, and one that hangs on the page shows up in the middle, pointing at something else.
    func asks<Item: Identifiable>(about id: Item.ID) -> Binding<Bool> where Value == Item? {
        Binding<Bool>(get: { wrappedValue?.id == id }, set: { if !$0, wrappedValue?.id == id { wrappedValue = nil } })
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
    /// List buttons tint their label blue, and `.primary` and `.secondary` inside it follow that tint. A row that is
    /// content rather than a command keeps the text inks with this.
    func rowInk() -> some View {
        foregroundStyle(Color.primary, IslandTheme.quiet, Color(uiColor: .tertiaryLabel))
    }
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

/// Something to type with its name beside it. A name that is only the box's own grey hint is gone once the box is filled,
/// and a number alone doesn't say what it is.
struct NamedField: View {
    let title: String
    @Binding var text: String
    var hint = "0.00"
    var keyboard: UIKeyboardType = .decimalPad
    static var optional: String { tr("选填", "Optional", "Pilihan") }
    var body: some View {
        LabeledContent {
            TextField(hint, text: $text).keyboardType(keyboard).multilineTextAlignment(.trailing).accessibilityLabel(title)
        } label: {
            Text(title)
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
    private var ink: Color { alert ? IslandPalette.pumpkin : IslandTheme.quiet }
    var body: some View {
        HStack(spacing: 12) {
            // With a second line it is as tall as a record, and so is its tile.
            IslandIconTile(symbol: symbol, color: color, size: note == nil ? 34 : 44).accessibilityHidden(true)
            words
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
                Text(note).font(.footnote).foregroundStyle(IslandTheme.quiet)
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
                .foregroundStyle(IslandTheme.quiet)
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

/// The app's moon on a page with nothing in it. It feels what the page says: curious about what will come here, thinking
/// when something has to be found, sad when a record is gone. Everything done makes it jump, and a tick lands beside it.
struct EmptyMoon: View {
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    var size: CGFloat = 124
    var mood: MoonMood = .curious
    /// Everything is done.
    var full = false
    @State private var risen = false
    @State private var calm = false
    @State private var hops = 0
    private var shown: MoonMood {
        guard full else { return mood }
        return risen ? (calm ? .proud : .cheer) : .happy
    }
    var body: some View {
        MoonFriend(mood: shown, size: size, hops: hops, high: 0.8, star: !(full && risen))
            .background { MoonGlow(size: size * 1.2) }
            // A tick takes the place of its star, where it never covers the face.
            .overlay(alignment: .topLeading) { if full { tick.position(x: size * 565 / 832, y: size * 284 / 832) } }
            .padding(.bottom, 6)
            .moonTap { hops += 1; Feedback.play(.moon) }
            .accessibilityHidden(true)
            .task {
                guard full, !risen else { return }
                guard !reduceMotion, ElegantMotion.enabled else { risen = true; calm = true; return }
                do { try await Task.sleep(for: .milliseconds(420)) } catch { risen = true; calm = true; return }
                risen = true
                hops += 1
                try? await Task.sleep(for: .seconds(2.2))
                calm = true
            }
    }
    private var tick: some View {
        Image(systemName: "checkmark.circle.fill")
            .symbolRenderingMode(.palette).foregroundStyle(Color.white, IslandPalette.mint)
            .font(.system(size: size * 0.25, weight: .semibold))
            .scaleEffect(risen ? 1 : 0.2).opacity(risen ? 1 : 0)
            .animation(reduceMotion || !ElegantMotion.enabled ? nil : .spring(duration: 0.4, bounce: 0.4).delay(0.24), value: risen)
    }
}

/// An empty state with the measures of Apple's `ContentUnavailableView` and the app's moon in place of a symbol: a title, a
/// message and optional actions. `.excited` is for "all done". The system's own view, in a list, now and then left the
/// picture out or cut the title off at large text sizes; this one always shows all of it.
struct IslandEmptyState<Actions: View>: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let title: String
    let message: String?
    let mood: IslandMood
    /// The savings goals' page: the moon sits on a jar that waits for its first star.
    let jar: Bool
    let actions: Actions
    init(title: String, message: String? = nil, mood: IslandMood = .sleepy, jar: Bool = false, @ViewBuilder actions: () -> Actions) {
        self.title = title; self.message = message; self.mood = mood; self.jar = jar; self.actions = actions()
    }
    private var face: MoonMood {
        switch mood {
        case .sleepy, .happy, .excited: return .curious
        case .worried: return .think
        case .sad: return .sad
        }
    }
    var body: some View {
        VStack(spacing: 8) {
            if jar { StarJar(share: 0).padding(.bottom, 6) } else { EmptyMoon(mood: face, full: mood == .excited) }
            words
            actions.padding(.top, 12)
        }
        .padding(.vertical, 20)
        // In the middle of a page; in a list as tall as it is.
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    private var words: some View {
        VStack(spacing: 2) {
            Text(title).font(.title2.bold()).accessibilityAddTraits(.isHeader)
            if let message { Text(message).font(.subheadline).foregroundStyle(IslandTheme.quiet) }
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, typeSize.isAccessibilitySize ? 0 : 16)
    }
}
extension IslandEmptyState where Actions == EmptyView {
    init(title: String, message: String? = nil, mood: IslandMood = .sleepy) {
        self.init(title: title, message: message, mood: mood) { EmptyView() }
    }
}

/// Shown while the ledger loads when the opening is turned off: the moon thinks until it is ready.
struct YueJiLoadingView: View {
    var body: some View {
        VStack(spacing: 16) {
            MoonFriend(mood: .think, size: 116).background { MoonGlow(size: 140) }
            Text(tr("正在读取账本", "Loading ledger", "Memuatkan lejar"))
                .font(.subheadline).foregroundStyle(IslandTheme.quiet)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("正在读取账本", "Loading ledger", "Memuatkan lejar"))
    }
}

/// Before the account is known: nothing for a moment, because opening the app rarely takes longer, then the moon thinking.
struct PatientMoon: View {
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @State private var waited = false
    var body: some View {
        ZStack {
            if waited { MoonFriend(mood: .think, size: 96).background { MoonGlow(size: 118) }.transition(.opacity) }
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
                                .foregroundStyle(IslandTheme.quiet).lineLimit(1).fixedSize()
                        }
                    }
            }
            if let average = average {
                RuleMark(y: .value("Average", average))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                    .foregroundStyle(IslandTheme.quiet)
                    .annotation(position: .top, alignment: .leading, spacing: 2) {
                        // Hidden amounts keep the line but not its value.
                        Text(hidden ? tr("平均", "Avg", "Purata") : tr("平均 ", "Avg ", "Purata ") + money(Int((average * 100).rounded())))
                            .font(.caption2.weight(.medium)).monospacedDigit()
                            .foregroundStyle(IslandTheme.quiet)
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
                        .font(.caption2).foregroundStyle(IslandTheme.quiet)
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
    /// The moon celebrates each time `trigger` changes, over a line of text.
    func celebration(trigger: Int, message: String? = nil) -> some View { modifier(CelebrationModifier(trigger: trigger, message: message)) }
    /// A chart's marks draw in the first time it appears: from the left, or from the bottom for bars.
    func chartReveal(_ axis: Axis = .horizontal) -> some View { modifier(ChartReveal(axis: axis)) }
    /// A ring turns into place the first time it appears.
    func ringReveal() -> some View { modifier(RingReveal()) }
}

private struct CelebrationModifier: ViewModifier {
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    let trigger: Int
    let message: String?
    @State private var showing = false
    func body(content: Content) -> some View {
        content
            .overlay {
                ZStack(alignment: .bottom) {
                    if showing {
                        MoonDusk { showing = false }
                        CheerCard(message: message ?? "") { showing = false }
                            .transition(MoonCard<EmptyView>.coming(still: reduceMotion))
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
                PreviewMarks.mark("appRing"); withAnimation(.smooth(duration: 0.95 * PreviewMarks.slow).delay(0.1)) { turn = 1 }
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
        .spring(duration: 0.5 * PreviewMarks.slow, bounce: 0.22).delay(0.08 + 0.42 * PreviewMarks.slow * Double(index) / Double(max(count, 1)))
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
                        // The moon reads by its own light.
                        LinearGradient(colors: [StarGold.middle.opacity(0), StarGold.middle.opacity(0.62), StarGold.middle.opacity(0)],
                                       startPoint: .top, endPoint: .bottom)
                            .frame(height: 40)
                            .offset(y: sweep ? travel : 0)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .opacity(reduceMotion ? 0 : 1)
                }
            HStack(spacing: 10) {
                ReadingMoon()
                Text(label).font(.subheadline).foregroundStyle(IslandTheme.quiet).fixedSize(horizontal: false, vertical: true)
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

/// The moon reads: its eyes go along a line, jump back and take the next one.
struct ReadingMoon: View {
    var size: CGFloat = 78
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @State private var place = 0
    private static let line: [CGFloat] = [-15, -8, -1, 5]
    var body: some View {
        MoonFriend(mood: .think, size: size, look: reduceMotion ? .zero : CGPoint(x: Self.line[place], y: 0))
            .task {
                guard !reduceMotion, ElegantMotion.enabled else { return }
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(place == Self.line.count - 1 ? 460 : 300))
                    place = (place + 1) % Self.line.count
                }
            }
    }
}

/// Something is being read: the moon at work, and what it is doing.
struct ReadingRow: View {
    let label: String
    var size: CGFloat = 78
    /// Stays empty for the first moment: for what is usually there at once.
    var patient = false
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @State private var waited = false
    var body: some View {
        HStack(spacing: 10) {
            ReadingMoon(size: size)
            Text(label).font(.subheadline).foregroundStyle(IslandTheme.quiet).fixedSize(horizontal: false, vertical: true)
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
            ReadingMoon(size: size)
            Text(label).font(.subheadline).foregroundStyle(IslandTheme.quiet).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
    }
}

/// A whole page at work: nothing for the first moment, because most saves take no longer and a flash only disturbs,
/// then the page steps back behind a veil and the moon is busy in front of it.
struct MoonAtWork: View {
    let label: String
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @State private var waited = false
    var body: some View {
        ZStack {
            if waited {
                Rectangle().fill(.regularMaterial).ignoresSafeArea().transition(.opacity)
                ReadingStack(label: label, size: 116)
                    .background(alignment: .top) { MoonGlow(size: 176).offset(y: -30) }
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
    /// The moon works in front of this page while something is saved or made ready, and leaves as softly as it came.
    func moonAtWork(_ working: Bool, _ label: String) -> some View {
        overlay {
            ZStack { if working { MoonAtWork(label: label).transition(.opacity) } }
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
            Text(title).foregroundStyle(IslandTheme.quiet)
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

// MARK: - Festival themes

/// Malaysia's main festivals. During each one the app's soft background glows take on its colours and the Overview
/// greets with it; Settings can turn this off. Dates come from the Chinese and Islamic calendars on the iPhone and a
/// table for Deepavali, so every year matches by itself.
enum Festival: String, CaseIterable, Identifiable {
    case newYear, thaipusam, chineseNewYear, hariRaya, wesak, kaamatan, gawai, hariRayaHaji, merdeka, malaysiaDay, midAutumn, deepavali, christmas
    var id: String { rawValue }
    static let settingKey = "festivalThemes"
    /// A festival chosen in Settings to see its look now; empty follows the date.
    static let previewKey = "festivalPreview"
    /// The festival to show: the one being previewed, or else the date's.
    static func showing(on date: Date, preview: String) -> Festival? {
        if let chosen = Festival(rawValue: preview) { return chosen }
        return current(on: date)
    }
    /// The one the app is dressed for at this moment, if any.
    static var now: Festival? {
        guard UserDefaults.standard.object(forKey: settingKey) as? Bool ?? true else { return nil }
        return showing(on: Date(), preview: UserDefaults.standard.string(forKey: previewKey) ?? "")
    }
    var title: String {
        switch self {
        case .newYear: return tr("元旦", "New Year", "Tahun Baru")
        case .thaipusam: return tr("大宝森节", "Thaipusam", "Thaipusam")
        case .chineseNewYear: return tr("农历新年", "Chinese New Year", "Tahun Baru Cina")
        case .hariRaya: return tr("开斋节", "Hari Raya Aidilfitri", "Hari Raya Aidilfitri")
        case .wesak: return tr("卫塞节", "Wesak Day", "Hari Wesak")
        case .kaamatan: return tr("丰收节（沙巴）", "Kaamatan", "Pesta Kaamatan")
        case .gawai: return tr("丰收节（砂拉越）", "Gawai", "Hari Gawai")
        case .hariRayaHaji: return tr("哈芝节", "Hari Raya Haji", "Hari Raya Haji")
        case .merdeka: return tr("国庆日", "Merdeka", "Hari Merdeka")
        case .malaysiaDay: return tr("马来西亚日", "Malaysia Day", "Hari Malaysia")
        case .midAutumn: return tr("中秋节", "Mid-Autumn", "Pesta Kuih Bulan")
        case .deepavali: return tr("屠妖节", "Deepavali", "Deepavali")
        case .christmas: return tr("圣诞节", "Christmas", "Krismas")
        }
    }
    static let zone: TimeZone = TimeZone(identifier: "Asia/Kuala_Lumpur") ?? .current
    private static var gregorian: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return calendar
    }
    /// Deepavali follows the Hindu calendar, which iOS doesn't have: the gazetted and announced dates.
    private static let deepavaliDates: [Int: (month: Int, day: Int)] = [
        2025: (month: 10, day: 20), 2026: (month: 11, day: 8), 2027: (month: 10, day: 28),
        2028: (month: 10, day: 17), 2029: (month: 11, day: 5), 2030: (month: 10, day: 26)
    ]
    /// Thaipusam and Wesak follow lunar calendars iOS doesn't have: the announced dates, and the full moon otherwise.
    private static let thaipusamDates: [Int: (month: Int, day: Int)] = [2026: (month: 2, day: 1), 2027: (month: 1, day: 22)]
    private static let wesakDates: [Int: (month: Int, day: Int)] = [2025: (month: 5, day: 12), 2026: (month: 5, day: 31), 2027: (month: 5, day: 20)]
    /// Both Hari Raya as Malaysia keeps them, which can be a day after the calendar of Mecca that iOS has: announced dates,
    /// and the expected ones for the years to come. Later years fall back to that calendar.
    private static let rayaDates: [Int: (month: Int, day: Int)] = [
        2023: (month: 4, day: 22), 2024: (month: 4, day: 10), 2025: (month: 3, day: 31), 2026: (month: 3, day: 21), 2027: (month: 3, day: 10),
        2028: (month: 2, day: 27), 2029: (month: 2, day: 15), 2030: (month: 2, day: 5)
    ]
    private static let hajiDates: [Int: (month: Int, day: Int)] = [
        2023: (month: 6, day: 29), 2024: (month: 6, day: 17), 2025: (month: 6, day: 7), 2026: (month: 5, day: 27), 2027: (month: 5, day: 17),
        2028: (month: 5, day: 5), 2029: (month: 4, day: 24), 2030: (month: 4, day: 14)
    ]
    /// Days before and after the festival's day that it shows.
    var window: (before: Int, after: Int) {
        switch self {
        case .newYear: return (before: 1, after: 0)
        case .thaipusam: return (before: 2, after: 1)
        case .wesak: return (before: 2, after: 1)
        case .kaamatan: return (before: 1, after: 1)
        case .gawai: return (before: 1, after: 1)
        case .hariRayaHaji: return (before: 2, after: 3)
        case .chineseNewYear: return (before: 10, after: 15)
        case .hariRaya: return (before: 5, after: 14)
        case .deepavali: return (before: 7, after: 3)
        // The whole Christmas season, as the malls do it: 1 to 26 December.
        case .christmas: return (before: 24, after: 1)
        case .merdeka: return (before: 6, after: 1)
        case .malaysiaDay: return (before: 3, after: 0)
        case .midAutumn: return (before: 7, after: 1)
        }
    }
    /// Whole days from a date to the festival's day: the coming one, or the one still being celebrated (then zero or
    /// less). Nil when its date isn't known.
    func daysAway(from date: Date) -> Int? {
        let calendar: Calendar = Festival.gregorian
        let today: Date = calendar.startOfDay(for: date)
        let year: Int = calendar.component(.year, from: today)
        for candidate in [year - 1, year, year + 1] {
            guard let festivalDay = self.day(in: candidate),
                  let days = calendar.dateComponents([.day], from: today, to: festivalDay).day else { continue }
            if days >= -window.after { return days }
        }
        return nil
    }
    /// How near the day is, for the Overview's festival card: "19 days to Christmas", "Today is Deepavali".
    func countdown(from date: Date) -> String {
        guard let days = daysAway(from: date) else { return title }
        let name: String = title
        if days > 1 { return tr("距离\(name)还有 \(days) 天", LocalizedPhrase("\(days) days to \(name)"), "\(days) hari lagi ke \(name)") }
        if days == 1 { return tr("明天就是\(name)", LocalizedPhrase("\(name) is tomorrow"), "\(name) esok") }
        if days == 0 { return tr("今天是\(name)", LocalizedPhrase("Today is \(name)"), "Hari ini \(name)") }
        let dayNumber: Int = 1 - days
        return tr("\(name)第 \(dayNumber) 天", LocalizedPhrase("Day \(dayNumber) of \(name)"), "Hari ke-\(dayNumber) \(name)")
    }
    /// The little scene on the Overview's festival card: the main picture first, then two beside it.
    var scene: [String] {
        switch self {
        case .christmas: return ["🎄", "🎁", "⛄"]
        case .chineseNewYear: return ["🏮", "🧧", "🍊"]
        case .hariRaya: return ["🌙", "🕌", "✨"]
        case .hariRayaHaji: return ["🕌", "🌙", "✨"]
        case .deepavali: return ["🪔", "🪷", "✨"]
        case .midAutumn: return ["🥮", "🏮", "🌕"]
        case .newYear: return ["🎆", "🥂", "🎇"]
        case .thaipusam: return ["🦚", "🌼", "✨"]
        case .wesak: return ["🪷", "🕯", "✨"]
        case .kaamatan, .gawai: return ["🌾", "🍚", "🎶"]
        case .merdeka: return ["🇲🇾", "🎆", "🎉"]
        case .malaysiaDay: return ["🇲🇾", "🤝", "🎉"]
        }
    }
    /// The festival's day in a Gregorian year, in Malaysian time.
    func day(in year: Int) -> Date? {
        let calendar: Calendar = Festival.gregorian
        switch self {
        case .newYear: return calendar.date(from: DateComponents(year: year, month: 1, day: 1))
        case .kaamatan: return calendar.date(from: DateComponents(year: year, month: 5, day: 30))
        case .gawai: return calendar.date(from: DateComponents(year: year, month: 6, day: 1))
        case .thaipusam:
            if let date = Festival.thaipusamDates[year] { return calendar.date(from: DateComponents(year: year, month: date.month, day: date.day)) }
            // The full moon of the Tamil month Thai, between mid-January and mid-February.
            return Festival.search(year: year, startMonth: 1, startDay: 14, days: 31, in: .chinese, month: nil, day: 15)
        case .wesak:
            if let date = Festival.wesakDates[year] { return calendar.date(from: DateComponents(year: year, month: date.month, day: date.day)) }
            return Festival.search(year: year, startMonth: 4, startDay: 20, days: 60, in: .chinese, month: 4, day: 15)
        case .hariRayaHaji:
            if let date = Festival.hajiDates[year] { return calendar.date(from: DateComponents(year: year, month: date.month, day: date.day)) }
            return Festival.search(year: year, startMonth: 1, startDay: 1, days: 366, in: .islamicUmmAlQura, month: 12, day: 10)
        case .christmas: return calendar.date(from: DateComponents(year: year, month: 12, day: 25))
        case .merdeka: return calendar.date(from: DateComponents(year: year, month: 8, day: 31))
        case .malaysiaDay: return calendar.date(from: DateComponents(year: year, month: 9, day: 16))
        case .deepavali:
            guard let date = Festival.deepavaliDates[year] else { return nil }
            return calendar.date(from: DateComponents(year: year, month: date.month, day: date.day))
        case .chineseNewYear:
            return Festival.search(year: year, startMonth: 1, startDay: 15, days: 45, in: .chinese, month: 1, day: 1)
        case .midAutumn:
            return Festival.search(year: year, startMonth: 8, startDay: 25, days: 50, in: .chinese, month: 8, day: 15)
        case .hariRaya:
            if let date = Festival.rayaDates[year] { return calendar.date(from: DateComponents(year: year, month: date.month, day: date.day)) }
            return Festival.search(year: year, startMonth: 1, startDay: 1, days: 366, in: .islamicUmmAlQura, month: 10, day: 1)
        }
    }
    /// The first day from a start date that falls on a month and day of another calendar.
    private static func search(year: Int, startMonth: Int, startDay: Int, days: Int, in identifier: Calendar.Identifier, month: Int?, day: Int) -> Date? {
        let calendar: Calendar = gregorian
        var other = Calendar(identifier: identifier)
        other.timeZone = zone
        guard var date = calendar.date(from: DateComponents(year: year, month: startMonth, day: startDay)) else { return nil }
        for _ in 0..<days {
            let parts: DateComponents = other.dateComponents([.month, .day], from: date)
            let monthMatches: Bool = month == nil || parts.month == month
            if monthMatches && parts.day == day { return date }
            guard let next = calendar.date(byAdding: .day, value: 1, to: date) else { return nil }
            date = next
        }
        return nil
    }
    private static var cached: (day: Date, festival: Festival?)?
    /// The festival showing on a date, if any: the one whose day is nearest. Worked out once a day.
    static func current(on date: Date = Date()) -> Festival? {
        let calendar: Calendar = gregorian
        let today: Date = calendar.startOfDay(for: date)
        if let cached, cached.day == today { return cached.festival }
        let year: Int = calendar.component(.year, from: today)
        var best: Festival?
        var nearest: Int = Int.max
        for festival in allCases {
            for candidate in [year - 1, year, year + 1] {
                guard let day = festival.day(in: candidate) else { continue }
                let offset: Int = calendar.dateComponents([.day], from: day, to: today).day ?? Int.max
                let window = festival.window
                guard offset >= -window.before && offset <= window.after else { continue }
                if abs(offset) < nearest {
                    nearest = abs(offset)
                    best = festival
                }
            }
        }
        cached = (day: today, festival: best)
        return best
    }
    var emoji: String {
        switch self {
        case .newYear: return "🎆"
        case .thaipusam: return "🦚"
        case .wesak: return "🪷"
        case .kaamatan, .gawai: return "🌾"
        case .hariRayaHaji: return "🕌"
        case .chineseNewYear: return "🏮"
        case .hariRaya: return "🌙"
        case .deepavali: return "🪔"
        case .christmas: return "🎄"
        case .merdeka, .malaysiaDay: return "🇲🇾"
        case .midAutumn: return "🥮"
        }
    }
    var greeting: String {
        switch self {
        case .newYear: return tr("元旦快乐", "Happy New Year", "Selamat Tahun Baru")
        case .thaipusam: return tr("大宝森节快乐", "Happy Thaipusam", "Selamat Hari Thaipusam")
        case .wesak: return tr("卫塞节快乐", "Happy Wesak Day", "Selamat Hari Wesak")
        case .kaamatan: return tr("丰收节快乐", "Kotobian Tadau Tagazo do Kaamatan", "Kotobian Tadau Tagazo do Kaamatan")
        case .gawai: return tr("丰收节快乐", "Selamat Hari Gawai", "Selamat Hari Gawai Dayak")
        case .hariRayaHaji: return tr("哈芝节快乐", "Selamat Hari Raya Aidiladha", "Selamat Hari Raya Aidiladha")
        case .chineseNewYear: return tr("新年快乐，恭喜发财", "Gong Xi Fa Cai", "Gong Xi Fa Cai")
        case .hariRaya: return tr("开斋节快乐", "Selamat Hari Raya", "Selamat Hari Raya Aidilfitri")
        case .deepavali: return tr("屠妖节快乐", "Happy Deepavali", "Selamat Hari Deepavali")
        case .christmas: return tr("圣诞快乐", "Merry Christmas", "Selamat Hari Krismas")
        case .merdeka: return tr("国庆日快乐", "Selamat Hari Merdeka", "Selamat Hari Merdeka")
        case .malaysiaDay: return tr("马来西亚日快乐", "Happy Malaysia Day", "Selamat Hari Malaysia")
        case .midAutumn: return tr("中秋节快乐", "Happy Mid-Autumn", "Selamat Hari Kuih Bulan")
        }
    }
    /// The three soft colours the background glows take on.
    var palette: [Color] {
        switch self {
        case .newYear:
            return [Color(red: 0.15, green: 0.20, blue: 0.55), Color(red: 0.95, green: 0.80, blue: 0.35), Color(red: 0.70, green: 0.72, blue: 0.80)]
        case .thaipusam:
            return [Color(red: 0.98, green: 0.78, blue: 0.10), Color(red: 0.95, green: 0.50, blue: 0.10), Color(red: 0.75, green: 0.15, blue: 0.20)]
        case .wesak:
            return [Color(red: 0.95, green: 0.55, blue: 0.70), Color(red: 0.98, green: 0.80, blue: 0.30), Color(red: 0.55, green: 0.70, blue: 0.95)]
        case .kaamatan:
            return [Color(red: 0.15, green: 0.55, blue: 0.25), Color(red: 0.95, green: 0.80, blue: 0.25), Color(red: 0.45, green: 0.30, blue: 0.15)]
        case .gawai:
            return [Color(red: 0.95, green: 0.75, blue: 0.15), Color(red: 0.80, green: 0.15, blue: 0.15), Color(red: 0.20, green: 0.55, blue: 0.30)]
        case .hariRayaHaji:
            return [Color(red: 0.10, green: 0.45, blue: 0.30), Color(red: 0.85, green: 0.70, blue: 0.30), Color(red: 0.55, green: 0.40, blue: 0.25)]
        case .chineseNewYear:
            return [Color(red: 0.86, green: 0.13, blue: 0.15), Color(red: 0.96, green: 0.73, blue: 0.20), Color(red: 0.93, green: 0.38, blue: 0.18)]
        case .hariRaya:
            return [Color(red: 0.13, green: 0.55, blue: 0.33), Color(red: 0.92, green: 0.74, blue: 0.25), Color(red: 0.20, green: 0.62, blue: 0.55)]
        case .deepavali:
            return [Color(red: 0.98, green: 0.55, blue: 0.13), Color(red: 0.85, green: 0.20, blue: 0.55), Color(red: 0.47, green: 0.25, blue: 0.75)]
        case .christmas:
            return [Color(red: 0.80, green: 0.15, blue: 0.18), Color(red: 0.12, green: 0.50, blue: 0.30), Color(red: 0.93, green: 0.75, blue: 0.30)]
        case .merdeka, .malaysiaDay:
            return [Color(red: 0.85, green: 0.12, blue: 0.15), Color(red: 0.05, green: 0.20, blue: 0.60), Color(red: 0.98, green: 0.82, blue: 0.10)]
        case .midAutumn:
            return [Color(red: 0.95, green: 0.62, blue: 0.20), Color(red: 0.25, green: 0.25, blue: 0.60), Color(red: 0.98, green: 0.85, blue: 0.55)]
        }
    }
}

/// How a festival's page moves: what falls, rises or twinkles, in which colours, and how much of it.
struct FestivalEffect {
    enum Motion { case fall, rise, twinkle }
    enum Look { case glyphs([String]), confetti, sparks, snow }
    let motion: Motion
    let look: Look
    /// Colours on a dark page.
    let colors: [Color]
    /// Colours on a light page, where pale ones would vanish; nil keeps the dark page's.
    var lightColors: [Color]? = nil
    let count: Int
    /// Points across, from the farthest particle to the nearest.
    let size: ClosedRange<Double>
    /// Points a second, from the farthest particle to the nearest.
    let speed: ClosedRange<Double>
    /// The colours for a page, never empty.
    func palette(dark: Bool) -> [Color] {
        let chosen: [Color] = dark ? colors : (lightColors ?? colors)
        return chosen.isEmpty ? [Color.white] : chosen
    }
    /// The glyphs drawn, if the look is glyphs.
    var glyphList: [String] {
        switch look {
        case .glyphs(let glyphs): return glyphs
        case .confetti, .sparks, .snow: return []
        }
    }
}

extension Festival {
    var effect: FestivalEffect {
        let gold = Color(red: 0.98, green: 0.80, blue: 0.30)
        let deepGold = Color(red: 0.86, green: 0.60, blue: 0.10)
        switch self {
        case .christmas:
            // Snow: soft distant flakes and nearer six-armed crystals, white at night and icy blue by day.
            return FestivalEffect(motion: .fall, look: .snow,
                                  colors: [.white, Color(red: 0.84, green: 0.92, blue: 1.0)],
                                  lightColors: [Color(red: 0.48, green: 0.65, blue: 0.88), Color(red: 0.62, green: 0.77, blue: 0.94)],
                                  count: 36, size: 4...15, speed: 16...44)
        case .chineseNewYear:
            return FestivalEffect(motion: .fall, look: .glyphs(["🧧", "🍊", "🌸"]), colors: [.white], count: 12, size: 12...19, speed: 16...32)
        case .midAutumn:
            return FestivalEffect(motion: .rise, look: .glyphs(["🏮"]), colors: [.white], count: 8, size: 14...22, speed: 8...16)
        case .deepavali:
            return FestivalEffect(motion: .rise, look: .sparks,
                                  colors: [gold, Color(red: 1.0, green: 0.55, blue: 0.15), Color(red: 0.95, green: 0.35, blue: 0.55)],
                                  lightColors: [deepGold, Color(red: 0.95, green: 0.45, blue: 0.08), Color(red: 0.88, green: 0.28, blue: 0.50)],
                                  count: 28, size: 3...6, speed: 14...34)
        case .hariRaya, .hariRayaHaji, .newYear:
            return FestivalEffect(motion: .twinkle, look: .glyphs(["✦"]),
                                  colors: [gold, Color(red: 0.95, green: 0.95, blue: 0.85)],
                                  lightColors: [deepGold, Color(red: 0.80, green: 0.55, blue: 0.20)],
                                  count: 16, size: 8...15, speed: 1...2)
        case .merdeka, .malaysiaDay:
            return FestivalEffect(motion: .fall, look: .confetti, colors: palette, count: 30, size: 5...9, speed: 26...52)
        case .thaipusam:
            return FestivalEffect(motion: .fall, look: .confetti, colors: [gold, Color(red: 0.98, green: 0.60, blue: 0.10)],
                                  lightColors: [deepGold, Color(red: 0.95, green: 0.52, blue: 0.08)], count: 24, size: 5...9, speed: 20...40)
        case .wesak:
            return FestivalEffect(motion: .fall, look: .confetti, colors: [Color(red: 0.97, green: 0.62, blue: 0.75), Color(red: 1.0, green: 0.85, blue: 0.90)],
                                  lightColors: [Color(red: 0.93, green: 0.50, blue: 0.66), Color(red: 0.96, green: 0.68, blue: 0.78)], count: 20, size: 6...10, speed: 14...30)
        case .gawai, .kaamatan:
            return FestivalEffect(motion: .fall, look: .confetti, colors: [gold, Color(red: 0.35, green: 0.62, blue: 0.30)],
                                  lightColors: [deepGold, Color(red: 0.30, green: 0.55, blue: 0.26)], count: 22, size: 5...9, speed: 18...36)
        }
    }
}

/// The festival's gentle motion over the page: snow falling at Christmas, lanterns rising at Mid-Autumn. Nearer
/// particles are bigger, quicker and clearer, which gives depth. Each particle's path follows from its number and the
/// time, so nothing is stored; it never takes touches.
struct FestivalParticles: View {
    let effect: FestivalEffect
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let colors: [Color] = effect.palette(dark: scheme == .dark)
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
            Canvas { context, size in
                let time: Double = timeline.date.timeIntervalSinceReferenceDate
                for index in 0..<effect.count {
                    FestivalParticles.draw(index, time: time, size: size, effect: effect, colors: colors, in: &context)
                }
            } symbols: {
                FestivalParticles.symbols(effect.glyphList, colors: colors)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
    /// The glyphs to draw in each colour, each drawn at 20 points and scaled.
    private static func symbols(_ glyphs: [String], colors: [Color]) -> some View {
        let count: Int = glyphs.count * colors.count
        return ForEach(0..<count, id: \.self) { tag in
            Text(glyphs[tag % glyphs.count])
                .font(.system(size: 20))
                .foregroundStyle(colors[(tag / glyphs.count) % colors.count])
                .tag(tag)
        }
    }
    /// A steady pseudo-random number from 0 to 1 for a particle and a purpose.
    private static func unit(_ index: Int, _ salt: Int) -> Double {
        var value = UInt64(truncatingIfNeeded: index &* 73_856_093 ^ salt &* 19_349_663) &+ 0x9E37_79B9_7F4A_7C15
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        value = value ^ (value >> 31)
        return Double(value % 10_000) / 10_000
    }
    private static func mix(_ range: ClosedRange<Double>, _ amount: Double) -> Double {
        range.lowerBound + (range.upperBound - range.lowerBound) * amount
    }
    /// A snowflake's six arms, each with a pair of small branches, around its middle.
    private static func snowflake(radius: Double) -> Path {
        var path = Path()
        for arm in 0..<6 {
            let angle: Double = Double(arm) * Double.pi / 3
            path.move(to: .zero)
            path.addLine(to: CGPoint(x: cos(angle) * radius, y: sin(angle) * radius))
            let forkX: Double = cos(angle) * radius * 0.55
            let forkY: Double = sin(angle) * radius * 0.55
            for turn in [-0.8, 0.8] {
                let branch: Double = angle + turn
                path.move(to: CGPoint(x: forkX, y: forkY))
                path.addLine(to: CGPoint(x: forkX + cos(branch) * radius * 0.32, y: forkY + sin(branch) * radius * 0.32))
            }
        }
        return path
    }
    /// A round light that fades out to nothing, with no edge. `core` is how much of it stays bright.
    private static func softDot(radius: Double, color: Color, core: Double, in layer: inout GraphicsContext) {
        let fade = Gradient(stops: [Gradient.Stop(color: color, location: 0), Gradient.Stop(color: color.opacity(0.8), location: core),
                                    Gradient.Stop(color: color.opacity(0), location: 1)])
        let rect = CGRect(x: -radius, y: -radius, width: radius * 2, height: radius * 2)
        layer.fill(Path(ellipseIn: rect), with: .radialGradient(fade, center: .zero, startRadius: 0, endRadius: CGFloat(radius)))
    }
    private static func draw(_ index: Int, time: Double, size: CGSize, effect: FestivalEffect, colors: [Color], in context: inout GraphicsContext) {
        let width: Double = Double(size.width)
        let height: Double = Double(size.height)
        guard width > 0, height > 0, !colors.isEmpty else { return }
        let depth: Double = unit(index, 7)
        let side: Double = mix(effect.size, depth)
        let phase: Double = unit(index, 5) * 6.283
        var x: Double = unit(index, 1) * width
        let y: Double
        var alpha: Double = 0.35 + 0.45 * depth
        switch effect.motion {
        case .fall, .rise:
            let speed: Double = mix(effect.speed, depth * 0.7 + unit(index, 2) * 0.3)
            let span: Double = height + 60
            let travelled: Double = (time * speed + unit(index, 3) * span).truncatingRemainder(dividingBy: span)
            y = effect.motion == .fall ? travelled - 30 : height + 30 - travelled
            x += sin(time * (0.4 + unit(index, 4) * 0.6) + phase) * (8 + unit(index, 6) * 18)
        case .twinkle:
            y = unit(index, 3) * height * 0.55
            let pulse: Double = 0.5 + 0.5 * sin(time * mix(effect.speed, unit(index, 2)) * 2 + phase)
            alpha = 0.1 + 0.6 * pulse
        }
        let colorIndex: Int = Int(unit(index, 9) * Double(colors.count)) % colors.count
        let color: Color = colors[colorIndex]
        var layer = context
        layer.opacity = alpha
        layer.translateBy(x: x, y: y)
        switch effect.look {
        case .glyphs(let glyphs):
            let glyph: Int = Int(unit(index, 10) * Double(glyphs.count)) % max(1, glyphs.count)
            guard let symbol = layer.resolveSymbol(id: glyph + colorIndex * glyphs.count) else { return }
            layer.rotate(by: .radians(sin(time * 0.6 + phase) * 0.5))
            layer.scaleBy(x: side / 20, y: side / 20)
            layer.draw(symbol, at: .zero)
        case .confetti:
            layer.rotate(by: .radians(time * (0.8 + unit(index, 11) * 1.6) + phase))
            let rect = CGRect(x: -side / 2, y: -side / 4, width: side, height: side / 2)
            layer.fill(Path(roundedRect: rect, cornerRadius: side / 6), with: .color(color))
        case .sparks:
            softDot(radius: side * 1.3, color: color, core: 0.32, in: &layer)
        case .snow:
            if side >= 10 {
                // A nearer flake: a crystal turning slowly as it falls.
                layer.rotate(by: .radians(time * (0.2 + unit(index, 11) * 0.4) + phase))
                layer.stroke(snowflake(radius: side / 2), with: .color(color),
                             style: StrokeStyle(lineWidth: max(1, side / 11), lineCap: .round))
            } else {
                // A farther one: a soft round flake, out of focus.
                softDot(radius: side * 0.95, color: color, core: 0.2, in: &layer)
            }
        }
    }
}

/// The Overview's festival card: the greeting with the person's name, how near the day is, and a small scene that
/// bobs gently. A flat panel like the other cards, washed with the festival's colours; no shadow.
struct FestivalBanner: View {
    let festival: Festival
    let name: String
    let date: Date
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @AppStorage("playfulAnimations") private var animations = true
    var body: some View {
        let colors: [Color] = festival.palette
        let tone: (Int) -> Color = { colors.isEmpty ? Color.clear : colors[min($0, colors.count - 1)] }
        // The list rounds its first row by the cards' radius, so the banner shares it.
        let shape = RoundedRectangle(cornerRadius: YueJiShape.card, style: .continuous)
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(festival.greeting + (name.isEmpty ? "" : tr("，", ", ", ", ") + name))
                    .font(.headline)
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(festival.countdown(from: date))
                    .font(.subheadline)
                    .foregroundStyle(IslandTheme.quiet)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            FestivalScene(pictures: festival.scene, moving: animations && !reduceMotion)
                .frame(width: 92, height: 58)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background {
            shape.fill(Color(uiColor: .secondarySystemGroupedBackground))
                .overlay(shape.fill(LinearGradient(colors: [tone(0).opacity(0.22), tone(1).opacity(0.10), tone(2).opacity(0.18)],
                                                   startPoint: .topLeading, endPoint: .bottomTrailing)))
                .overlay(shape.strokeBorder(tone(0).opacity(0.22), lineWidth: 1))
        }
        .accessibilityElement(children: .combine)
    }
}

/// The festival card's pictures: the main one in the middle, the other two tucked either side, bobbing gently.
private struct FestivalScene: View {
    let pictures: [String]
    let moving: Bool
    var body: some View {
        if moving {
            PhaseAnimator([false, true]) { up in
                layout(up: up)
            } animation: { _ in .easeInOut(duration: 1.8) }
        } else {
            layout(up: false)
        }
    }
    private func layout(up: Bool) -> some View {
        ZStack {
            if pictures.count > 1 {
                Text(pictures[1]).font(.system(size: 22))
                    .rotationEffect(.degrees(up ? -8 : 4))
                    .offset(x: -30, y: up ? 12 : 16)
            }
            if pictures.count > 2 {
                Text(pictures[2]).font(.system(size: 20))
                    .rotationEffect(.degrees(up ? 6 : -6))
                    .offset(x: 32, y: up ? -16 : -11)
            }
            if let main = pictures.first {
                Text(main).font(.system(size: 40))
                    .offset(y: up ? -3 : 3)
            }
        }
    }
}
