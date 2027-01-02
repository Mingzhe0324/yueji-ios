import SwiftUI
import UIKit

/// What the entry forms share: the amount in large type at the top, the category as tiles, and shops offered while
/// their name is typed. An everyday payment is an amount, one tap on a tile, and Save above the keyboard.

// MARK: - Starting an entry

/// The + of a page: opens the entry form. Keep it a plain button. A `Menu` with a primary action ignores the tap on
/// iOS 26 and only answers a long press.
struct NewEntryButton: View {
    let add: () -> Void
    @Environment(\.locale) private var uiLocale
    var body: some View {
        let _ = uiLocale.identifier
        Button(action: add) { ToolbarSymbol(name: "plus") }
            .accessibilityLabel(tr("记一笔", "Add entry", "Tambah rekod"))
    }
}

/// A symbol in the bar at the top, as easy to hit as it can be: iOS 26 gives every button there a full circle of its own.
struct ToolbarSymbol: View {
    let name: String
    /// The same symbol in a ring, for the systems before iOS 26, whose bar gives a button no shape.
    var ringed: String? = nil
    var body: some View {
        if #available(iOS 26.0, *) { Image(systemName: name) } else { Image(systemName: ringed ?? name).frame(minWidth: 44, minHeight: 44) }
    }
}

/// The forms that open over a page without passing the entry form first.
enum QuickForm: String, Identifiable {
    case income, transfer
    var id: String { rawValue }
    @MainActor @ViewBuilder var editor: some View {
        switch self {
        case .income: IncomeEditor()
        case .transfer: BankTransferEditor()
        }
    }
}

// MARK: - What is being recorded

/// The kind of entry, as a quiet capsule on the page: nearly every entry is an expense, so it takes little room.
/// A tap shows all the kinds at once.
struct EntryKindButton: View {
    @Binding var selection: String
    @Environment(\.locale) private var uiLocale
    @Environment(\.layoutDirection) private var direction
    @Environment(\.chooseEntryKind) private var choose
    /// What every form with this capsule is called: the capsule says the rest, so the title stays put while the kind changes.
    static var pageTitle: String { tr("新增账目", "New entry", "Rekod baharu") }
    static func title(_ type: String) -> String {
        switch type {
        case "friendPaid": return tr("他人代付", "Someone paid for me", "Orang lain bayar untuk saya")
        case "receipt": return tr("收款分几份", "Several things in one", "Beberapa dalam satu")
        case "repayment": return tr("朋友还我钱", "A friend paid me back", "Rakan membayar saya balik")
        case "settlement": return tr("和朋友结算", "Settle with a friend", "Selesaikan dengan rakan")
        case "friendRefund": return tr("退钱给朋友", "Return money to a friend", "Pulangkan wang kepada rakan")
        case "ownTransfer": return tr("转账 / 充值", "Transfer or top-up", "Pindahan atau tambah nilai")
        default: return EntryPurpose(rawValue: type)?.label ?? EntryPurpose.expense.label
        }
    }
    /// The symbol and colour a kind has here are the ones it has as the answer to a bank notice.
    static func look(_ type: String) -> (symbol: String, color: Color) {
        switch type {
        case "friendPaid": return ("person.fill.checkmark", IslandPalette.berry)
        case "receipt": return ("arrow.triangle.branch", IslandPalette.leaf)
        case "settlement": return ("equal.circle.fill", IslandPalette.mint)
        default:
            let answer: PurposeAnswer = PurposeAnswer.answer(type, incoming: true)
            return (answer.symbol, answer.color)
        }
    }
    var body: some View {
        let _ = uiLocale.identifier
        let look: (symbol: String, color: Color) = Self.look(selection)
        Button { choose?() } label: {
            HStack(spacing: 7) {
                Image(systemName: look.symbol).imageScale(.small).foregroundStyle(look.color)
                Text(Self.title(selection)).foregroundStyle(Color.primary)
                Image(systemName: "chevron.down").font(.caption2.weight(.bold)).foregroundStyle(IslandTheme.quiet)
            }
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(IslandTheme.card, in: Capsule())
            .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(TilePressStyle())
        .accessibilityLabel(tr("记录类型", "Entry type", "Jenis rekod"))
        .accessibilityValue(Self.title(selection))
        // The row may report its whole width as this button's frame, so VoiceOver would press beside the capsule.
        .accessibilityActivationPoint(UnitPoint(x: direction == .rightToLeft ? 0.9 : 0.1, y: 0.5))
        .accessibilityIdentifier("entry.type")
    }
}

/// Opens the sheet with the kinds. The add screen holds that sheet, because the form around the capsule is replaced
/// as soon as another kind is chosen, and a sheet leaves with the view that showed it.
private struct ChooseEntryKindKey: EnvironmentKey { static let defaultValue: (() -> Void)? = nil }
extension EnvironmentValues {
    var chooseEntryKind: (() -> Void)? {
        get { self[ChooseEntryKindKey.self] }
        set { self[ChooseEntryKindKey.self] = newValue }
    }
}

/// Every kind of entry at a glance, by its symbol, colour and full name.
struct EntryKindSheet: View {
    @Binding var selection: String
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var uiLocale
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    /// The tile just tapped. It fills before the sheet leaves, so it is seen which one it was.
    @State private var tapped: String?
    @ScaledMetric(relativeTo: .caption) private var line: CGFloat = 16
    @ScaledMetric(relativeTo: .subheadline) private var heading: CGFloat = 20
    /// Money out, money in, and what neither spends nor earns.
    static let kinds: [[String]] = [
        ["expense", "paidFor", "loan"],
        ["income", "repayment", "refund", "allowance", "reimbursement", "receipt"],
        ["ownTransfer", "cashOut", "cashIn"],
        ["friendPaid", "held", "passOn", "settlement", "friendRefund"]]
    private func title(ofGroup index: Int) -> String {
        switch index {
        case 0: return tr("钱出去", "Money out", "Wang keluar")
        case 1: return tr("钱进来", "Money in", "Wang masuk")
        case 2: return tr("自己的账户和现金", "My own accounts and cash", "Akaun dan tunai sendiri")
        default: return tr("朋友和别人的钱", "Friends and other people's money", "Rakan dan wang orang lain")
        }
    }
    /// As tall as its tiles: six rows of them, four headings and the bar.
    private var height: CGFloat { 6 * (51 + 2 * line) + 2 * 14 + 4 * (heading + 10) + 148 }
    private func choose(_ kind: String) {
        guard tapped == nil else { return }
        tapped = kind
        Task { @MainActor in
            if !reduceMotion { try? await Task.sleep(for: .milliseconds(180)) }
            // The form changes underneath while the sheet still covers it.
            if selection != kind { selection = kind }
            dismiss()
        }
    }
    @ViewBuilder private func tile(_ kind: String) -> some View {
        let look: (symbol: String, color: Color) = EntryKindButton.look(kind)
        let chosen: Bool = kind == (tapped ?? selection)
        Button { choose(kind) } label: {
            ChoiceTile(title: EntryKindButton.title(kind), symbol: look.symbol, color: look.color, chosen: chosen, lines: 2)
        }
        .accessibilityLabel(EntryKindButton.title(kind))
        .accessibilityAddTraits(chosen ? .isSelected : [])
        .accessibilityIdentifier("entry.kind." + kind)
    }
    var body: some View {
        let _ = uiLocale.identifier
        let columns: [GridItem] = Array(repeating: GridItem(.flexible(), spacing: 8, alignment: .top), count: typeSize.isAccessibilitySize ? 2 : 3)
        let detents: Set<PresentationDetent> = typeSize.isAccessibilitySize ? [.large] : [.height(height), .large]
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    ForEach(Self.kinds.indices, id: \.self) { index in
                        VStack(alignment: .leading, spacing: 10) {
                            Text(title(ofGroup: index)).font(.subheadline.weight(.semibold)).foregroundStyle(IslandTheme.quiet)
                                .accessibilityAddTraits(.isHeader)
                            LazyVGrid(columns: columns, spacing: 14) {
                                ForEach(Self.kinds[index], id: \.self) { kind in tile(kind) }
                            }
                        }
                    }
                }
                .buttonStyle(TilePressStyle())
                .padding(.horizontal, 20).padding(.top, 4).padding(.bottom, 20)
            }
            .animation(reduceMotion ? nil : YueJiMotion.pop, value: tapped)
            .yuejiHaptic(.selection, trigger: tapped)
            .navigationTitle(tr("记什么？", "What are you recording?", "Apa yang anda rekod?"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(tr("取消", "Cancel", "Batal"), systemImage: "xmark") { dismiss() }
                }
            }
        }
        .presentationDetents(detents)
        .yuejiSheetSurface()
        // Solid: through the glass the form's own tiles showed as smudges behind the title.
        .presentationBackground(Color(uiColor: .systemGroupedBackground))
    }
}

// MARK: - Typing

extension View {
    /// The bar above the number pad, which has no key of its own to leave with: Done, and in a form Save with the
    /// amount as soon as nothing is missing. Leave `cents` nil until then.
    /// `sum` brings the keys that add up, as long as the amount is the box being typed in. Save says no amount beside
    /// them: it is in large type right above, and both together are wider than the phone from RM 1,000 on.
    func numberPadBar(saves cents: Int? = nil, sum: SumKeys? = nil, action: @escaping () -> Void = {}) -> some View {
        toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                if let cents, cents > 0 {
                    Button {
                        KeyboardFocus.leave()
                        action()
                    } label: { KeyboardSaveLabel(cents: cents, short: sum != nil) }
                    .accessibilityIdentifier("entry.keyboardSave")
                }
                Spacer()
                if let sum { sum }
                Button(tr("完成", "Done", "Selesai")) { KeyboardFocus.leave() }
            }
        }
    }
    /// A new entry starts with its amount: the number pad comes up by itself, once the sheet has settled and the
    /// answer to `wanted` is still yes. VoiceOver reads the page first.
    func startsTyping(_ focus: FocusState<Bool>.Binding, form: String = "", when wanted: @escaping () -> Bool) -> some View {
        task(id: form) {
            guard wanted(), !UIAccessibility.isVoiceOverRunning else { return }
            do { try await Task.sleep(for: .milliseconds(450)) } catch { return }
            if wanted() { focus.wrappedValue = true }
        }
    }
}
/// Save in the bar above the keys, with the amount where there is room for it. VoiceOver always reads the amount.
struct KeyboardSaveLabel: View {
    let cents: Int
    let short: Bool
    private var full: String { tr("保存 \(money(cents))", LocalizedPhrase("Save \(money(cents))"), "Simpan \(money(cents))") }
    var body: some View {
        Text(short ? tr("保存", "Save", "Simpan") : full).fontWeight(.semibold).accessibilityLabel(full)
    }
}
@MainActor enum KeyboardFocus {
    static func leave() { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) }
}

// MARK: - Adding up

/// Several figures typed in one amount box: "12.50 + 8.90", "3 × 4.50 − 2". The form goes on reading `amount`, which is
/// always the result; this only keeps what was typed to get there, until the box is left.
struct AmountSum: Equatable {
    enum Key: String, CaseIterable {
        case plus = "+", minus = "−", times = "×"
        var symbol: String {
            switch self {
            case .plus: return "plus"
            case .minus: return "minus"
            case .times: return "multiply"
            }
        }
        var label: String {
            switch self {
            case .plus: return tr("加", "Plus", "Tambah")
            case .minus: return tr("减", "Minus", "Tolak")
            case .times: return tr("乘", "Times", "Darab")
            }
        }
    }
    private(set) var typed = ""
    /// What the box shows: the figures as typed while they still make up the amount, or the amount alone.
    func shown(_ amount: String) -> String { adds(upTo: amount) ? typed : amount }
    /// Whether there is anything to add up behind this amount.
    func adds(upTo amount: String) -> Bool { !typed.isEmpty && Self.result(typed) == amount }
    mutating func enter(_ text: String, into amount: inout String) {
        typed = Self.reads(text).count > 1 ? text : ""
        amount = typed.isEmpty ? text : Self.result(text)
    }
    /// A key after a figure; a second one in a row takes the place of the first.
    mutating func press(_ key: Key, on amount: inout String) {
        var words: [String] = Self.reads(shown(amount))
        guard let last = words.last else { return }
        if Key(rawValue: last) != nil { words.removeLast() }
        guard !words.isEmpty else { return }
        enter(words.joined(separator: " ") + " " + key.rawValue + " ", into: &amount)
    }
    /// The box was left: from now on it shows the amount.
    mutating func settle() { typed = "" }

    /// Figures and keys one by one; a keyboard's own -, * and x are taken as well.
    private static func reads(_ text: String) -> [String] {
        var words: [String] = []
        var figure = ""
        for character in text where character != " " {
            let key: String
            switch character {
            case "+": key = "+"
            case "−", "-": key = "−"
            case "×", "*", "x": key = "×"
            default: figure.append(character); continue
            }
            if !figure.isEmpty { words.append(figure); figure = "" }
            words.append(key)
        }
        if !figure.isEmpty { words.append(figure) }
        return words
    }
    /// The amount as the form reads it. What can't be worked out stays as it was typed, so saving says what is wrong.
    static func result(_ text: String) -> String {
        var words: [String] = reads(text)
        // A key that still waits for its figure changes nothing.
        if let last = words.last, Key(rawValue: last) != nil { words.removeLast() }
        guard !words.isEmpty else { return text }
        if words.count == 1 { return words[0] }
        let posix = Locale(identifier: "en_US_POSIX")
        // Times goes before plus and minus: the finished parts, and the one being multiplied.
        var total: Decimal = 0
        var part: Decimal = 0
        var adding: Decimal = 1
        var key: Key = .plus
        var whole = true
        for (index, word) in words.enumerated() {
            if index % 2 == 1 {
                guard let next = Key(rawValue: word) else { return text }
                key = next
                continue
            }
            guard word.range(of: #"^\d{1,8}(\.\d{0,2})?$"#, options: .regularExpression) != nil,
                  let figure = Decimal(string: word, locale: posix) else { return text }
            if word.contains(".") { whole = false }
            if index > 0, key == .times {
                part *= figure
            } else {
                total += adding * part
                part = figure
                adding = key == .minus ? -1 : 1
            }
        }
        total += adding * part
        var rounded = Decimal()
        NSDecimalRound(&rounded, &total, 2, .plain)
        guard rounded > 0, rounded < 100_000_000 else { return text }
        let hundredths: Int = NSDecimalNumber(decimal: rounded * 100).intValue
        return whole ? String(hundredths / 100) : Currency.input(hundredths, "MYR")
    }
}

/// The keys that add up, in the bar above the number pad, which has none of its own.
struct SumKeys: View {
    @Binding var sum: AmountSum
    @Binding var amount: String
    var body: some View {
        ForEach(AmountSum.Key.allCases, id: \.self) { key in
            Button {
                var next: String = amount
                sum.press(key, on: &next)
                amount = next
                FeedbackHaptics.selection()
            } label: {
                Image(systemName: key.symbol).font(.body.weight(.semibold))
            }
            .disabled(amount.isEmpty)
            .accessibilityLabel(key.label)
            .accessibilityIdentifier("amount.key." + key.symbol)
        }
    }
}

/// The box for the amount itself, in every form that lets figures be added up.
struct AmountField: View {
    @Binding var amount: String
    @Binding var sum: AmountSum
    /// Whether it is being typed in; once it is left only the amount stays.
    let typing: Bool
    var body: some View {
        TextField("0.00", text: Binding(get: { sum.shown(amount) }, set: { text in
            var next: String = amount
            sum.enter(text, into: &next)
            if next != amount { amount = next }
        }))
        .keyboardType(.decimalPad)
        // A long sum stays in view from its first figure on.
        .minimumScaleFactor(0.45)
        .onChange(of: typing) { _, now in if !now { sum.settle() } }
    }
}

// MARK: - The amount

/// The amount on the page itself, as large as a total: the currency in small grey type opens the list of currencies.
struct EntryAmountRow<Field: View>: View {
    let amount: String
    /// What was typed to get to it, where figures can be added up.
    var sum = AmountSum()
    let currency: String
    var tint: Color = .primary
    /// Nil where the currency can't be changed.
    var pickCurrency: ((String) -> Void)? = nil
    /// Nothing above it and buttons right below it: it is as high as the moon then, which would sit on them otherwise.
    var alone = false
    @ViewBuilder let field: () -> Field
    @ScaledMetric(relativeTo: .largeTitle) private var base: CGFloat = 52
    /// What the moon beside it takes of the row.
    @Environment(\.amountRoom) private var moon
    /// Shrinks as digits are added, so the whole amount stays in view. `room` is the width there is for it.
    static func size(_ base: CGFloat, characters: Int, room: CGFloat = 270) -> CGFloat {
        let largest: CGFloat = min(base, 68)
        guard characters > 0 else { return largest }
        return max(24, min(largest, room / (0.6 * CGFloat(characters))))
    }
    /// The row without its currency and the moon.
    private var room: CGFloat { moon > 0 ? UIScreen.main.bounds.width - 84 - moon : 270 }
    private var unit: String { currency == "MYR" ? "RM" : currency }
    @ViewBuilder private var unitLabel: some View {
        if let pickCurrency {
            Menu {
                Picker(tr("币种", "Currency", "Mata wang"), selection: Binding(get: { currency }, set: { pickCurrency($0) })) {
                    ForEach(Currency.codes, id: \.self) { Text($0).tag($0) }
                }
            } label: {
                HStack(spacing: 4) {
                    Text(unit).font(.title2.weight(.semibold))
                    Image(systemName: "chevron.up.chevron.down").font(.caption2.weight(.semibold))
                }
                .foregroundStyle(IslandTheme.quiet)
                .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
            }
            .accessibilityLabel(tr("币种", "Currency", "Mata wang")).accessibilityValue(currency)
        } else {
            Text(unit).font(.title2.weight(.semibold)).foregroundStyle(IslandTheme.quiet)
        }
    }
    var body: some View {
        // The box keeps its place in the view whether or not there is a sum under it: it is being typed in.
        VStack(alignment: .leading, spacing: 2) {
            row
            if sum.adds(upTo: amount), let minor = try? Currency.parse(amount, code: currency) {
                Text("= " + Currency.shown(minor, currency)).font(.title3.weight(.semibold)).monospacedDigit().foregroundStyle(tint)
                    .accessibilityIdentifier("amount.sum")
            }
        }
        .frame(minHeight: alone && moon > 0 ? 82 : 0)
    }
    private var row: some View {
        HStack(alignment: .center, spacing: 8) {
            unitLabel
            field()
                .font(.system(size: Self.size(base, characters: sum.shown(amount).count, room: room), weight: .bold))
                .monospacedDigit().foregroundStyle(tint)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.trailing, moon)
        .anchorPreference(key: AmountHereKey.self, value: .bounds) { AmountHere(amount: amount, incoming: tint == IncomeStyle.tint, bounds: $0) }
    }
}

extension View {
    /// The forms behind + and the ones like them: their cards sit closer together than on other pages, so the amount,
    /// the category and the shop are in view at the same time while the number pad is up.
    /// The words of the moon beside the amount lie over them.
    func entryFormSpacing() -> some View { listSectionSpacing(20).overlay { AmountWordsLayer() } }
}

/// The amount typed so far. Each kind of entry has a form of its own; when the kind changes, the amount goes along
/// instead of being typed a second time.
final class EntryCarry { var amount = "" }
private struct EntryCarryKey: EnvironmentKey { static let defaultValue: EntryCarry? = nil }
extension EnvironmentValues {
    var entryCarry: EntryCarry? {
        get { self[EntryCarryKey.self] }
        set { self[EntryCarryKey.self] = newValue }
    }
}
private struct CarriedAmount: ViewModifier {
    @Environment(\.entryCarry) private var carry
    @Binding var amount: String
    let active: Bool
    func body(content: Content) -> some View {
        content
            .onAppear {
                guard active, amount.isEmpty, let typed = carry?.amount, !typed.isEmpty else { return }
                amount = typed
            }
            .onChange(of: amount) { _, value in if active { carry?.amount = value } }
    }
}
extension View {
    /// Starts with the amount typed before the kind of entry changed, and keeps its own for the next form.
    func carriesAmount(_ amount: Binding<String>, active: Bool = true) -> some View { modifier(CarriedAmount(amount: amount, active: active)) }
}

/// A short sideways shake that says "this is still missing".
struct MissingShake: GeometryEffect {
    var progress: CGFloat
    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }
    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(CGAffineTransform(translationX: sin(progress * .pi * 6) * 7, y: 0))
    }
}

// MARK: - The category

/// Which categories get a tile: the ones used most lately, in the ledger's own order so a tile keeps its place, and
/// always the one that is chosen.
enum CategoryTiles {
    static let room = 7
    static func shown(_ names: [String], uses: [String: Int], selected: String, room: Int = CategoryTiles.room) -> [String] {
        guard names.count > room else { return names }
        let ranked: [String] = names.enumerated().sorted { a, b in
            let left: Int = uses[a.element] ?? 0
            let right: Int = uses[b.element] ?? 0
            return left == right ? a.offset < b.offset : left > right
        }.map(\.element)
        var kept: Set<String> = Set(ranked.prefix(room))
        if names.contains(selected), !kept.contains(selected) {
            if let last = ranked.prefix(room).last { kept.remove(last) }
            kept.insert(selected)
        }
        return names.filter { kept.contains($0) }
    }
    /// Payments in each category over the last months.
    static func uses(_ expenses: [Expense], now: Date = Date()) -> [String: Int] {
        let since: Date = Calendar.app.date(byAdding: .month, value: -4, to: now) ?? .distantPast
        var counts: [String: Int] = [:]
        for expense in expenses where expense.date >= since { counts[expense.category, default: 0] += 1 }
        return counts
    }
}

/// The category, one tap away. The last tile opens the whole list.
struct CategoryTileGrid: View {
    let names: [String]
    let selection: String
    let pick: (String) -> Void
    let showAll: () -> Void
    @EnvironmentObject private var model: LedgerModel
    @Environment(\.locale) private var uiLocale
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Four beside each other; two at the largest text sizes, where four names would be cut.
    private var columns: [GridItem] { Array(repeating: GridItem(.flexible(), spacing: 4, alignment: .top), count: typeSize.isAccessibilitySize ? 2 : 4) }
    var body: some View {
        let _ = uiLocale.identifier
        LazyVGrid(columns: columns, spacing: 12) {
            ForEach(names, id: \.self) { name in
                let chosen: Bool = name == selection
                Button { pick(name) } label: {
                    tile(title: categoryLabel(name), symbol: model.ledger.categorySymbol(name), color: model.ledger.categoryTint(name), chosen: chosen)
                }
                .accessibilityLabel(categoryLabel(name))
                .accessibilityAddTraits(chosen ? .isSelected : [])
                .accessibilityIdentifier("transaction.category.tile")
            }
            Button(action: showAll) {
                tile(title: tr("全部", "All", "Semua"), symbol: "ellipsis", color: IslandPalette.pebble, chosen: false)
            }
            .accessibilityLabel(tr("全部分类", "All categories", "Semua kategori"))
            .accessibilityValue(categoryLabel(selection))
            .accessibilityIdentifier("transaction.category")
        }
        .buttonStyle(TilePressStyle())
        .animation(reduceMotion ? nil : YueJiMotion.pop, value: selection)
        .yuejiHaptic(.selection, trigger: selection)
    }
    private func tile(title: String, symbol: String, color: Color, chosen: Bool) -> some View {
        ChoiceTile(title: title, symbol: symbol, color: color, chosen: chosen)
    }
}

/// One choice of a grid: a tinted tile with its name, solid once chosen.
struct ChoiceTile: View {
    let title: String
    let symbol: String
    let color: Color
    let chosen: Bool
    /// Two where the full name is needed to choose; the room is kept, so tiles beside each other stay level.
    var lines = 1
    /// A function rather than a choice: its name is the main word, in the main ink.
    var named = false
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    var body: some View {
        VStack(spacing: 5) {
            // Choosing lets the colour bloom over the tile from its middle. One tile that changed its fill passed through
            // a moment where symbol and fill had the same colour, and the tile looked empty.
            IslandIconTile(symbol: symbol, color: color, size: 46)
                .overlay {
                    IslandIconTile(symbol: symbol, color: color, size: 46, filled: true)
                        .scaleEffect(chosen ? 1 : 0.5).opacity(chosen ? 1 : 0)
                        .animation(reduceMotion ? nil : YueJiMotion.press, value: chosen)
                        .accessibilityHidden(true)
                }
            Text(title).font(.caption.weight(chosen ? .semibold : .medium))
                .foregroundStyle(chosen || named ? Color.primary : IslandTheme.quiet)
                .multilineTextAlignment(.center)
                .lineLimit(lines, reservesSpace: lines > 1).minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity).contentShape(Rectangle())
    }
}

/// What kind of income it is, one tap away like an expense's category.
struct IncomeKindGrid: View {
    @Binding var selection: IncomeKind
    @Environment(\.locale) private var uiLocale
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Four beside each other; two at the largest text sizes, where four names would be cut.
    private var columns: [GridItem] { Array(repeating: GridItem(.flexible(), spacing: 4, alignment: .top), count: typeSize.isAccessibilitySize ? 2 : 4) }
    /// A tile has room for one or two words.
    private static func title(_ kind: IncomeKind) -> String {
        switch kind {
        case .freelance: return tr("自由职业", "Freelance", "Bebas")
        case .partTime: return tr("兼职", "Part-time", "Sambilan")
        case .allowance: return tr("生活费", "Allowance", "Sara hidup")
        case .interest: return tr("利息", "Interest", "Faedah")
        case .other: return tr("其他", "Other", "Lain-lain")
        default: return kind.label
        }
    }
    var body: some View {
        let _ = uiLocale.identifier
        LazyVGrid(columns: columns, spacing: 12) {
            ForEach(IncomeKind.allCases) { kind in
                let chosen: Bool = kind == selection
                Button { selection = kind } label: {
                    ChoiceTile(title: Self.title(kind), symbol: kind.symbol, color: chosen ? IncomeStyle.tint : IslandPalette.pebble, chosen: chosen)
                }
                .accessibilityLabel(kind.label)
                .accessibilityAddTraits(chosen ? .isSelected : [])
                .accessibilityIdentifier("income.kind." + kind.rawValue)
            }
        }
        .buttonStyle(TilePressStyle())
        .animation(reduceMotion ? nil : YueJiMotion.pop, value: selection)
        .yuejiHaptic(.selection, trigger: selection)
    }
}

/// The friends to offer for a split: those split with most often, without the ones already in it.
enum SplitFriends {
    static func offered(_ ledger: Ledger, taken: [String], limit: Int = 8) -> [String] {
        var counts: [String: Int] = [:]
        var names: [String: String] = [:]
        for expense in ledger.expenses {
            for name in expense.shares.map(\.name) + [expense.paidByFriend ?? ""] {
                let key: String = friendKey(name)
                if key.isEmpty { continue }
                counts[key, default: 0] += 1
                names[key] = name.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        let used: Set<String> = Set(taken.map { friendKey($0) })
        let ranked: [String] = counts.keys.filter { !used.contains($0) }.sorted { a, b in
            let left: Int = counts[a] ?? 0
            let right: Int = counts[b] ?? 0
            return left == right ? a < b : left > right
        }
        return ranked.prefix(limit).compactMap { names[$0] }
    }
}

struct SplitFriendChips: View {
    let names: [String]
    let pick: (String) -> Void
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(names, id: \.self) { name in
                    Button { pick(name) } label: {
                        HStack(spacing: 6) {
                            IslandAvatar(name: name, size: 24).accessibilityHidden(true)
                            Text(name).font(.subheadline.weight(.medium)).foregroundStyle(Color.primary).lineLimit(1)
                        }
                        .padding(.leading, 6).padding(.trailing, 12).padding(.vertical, 6)
                        .background(Color(.tertiarySystemFill), in: Capsule())
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint(tr("加入分账", "Adds this friend to the split", "Tambah rakan ini"))
                    .accessibilityIdentifier("transaction.split.friend")
                }
            }
        }
        .scrollClipDisabled()
    }
}

/// Friends to tap, in place of a menu of names: the face, the name and, where it tells who it is, the open amount.
struct FriendFaces: View {
    struct Face: Identifiable, Equatable {
        let id: String
        let name: String
        var note = ""
    }
    @Environment(\.locale) private var uiLocale
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    /// The question the faces answer.
    let title: String
    let faces: [Face]
    /// The chosen friend's id; empty while nobody is chosen.
    let chosen: String
    let pick: (Face) -> Void
    private func face(_ face: Face) -> some View {
        let on: Bool = face.id == chosen
        return Button { pick(face) } label: {
            VStack(spacing: 4) {
                IslandAvatar(name: face.name, settled: on, size: 46)
                    .padding(4)
                    .overlay(Circle().strokeBorder(IslandTheme.accent, lineWidth: 2).opacity(on ? 1 : 0))
                Text(face.name).font(.footnote.weight(on ? .semibold : .medium)).foregroundStyle(Color.primary).lineLimit(1)
                if !face.note.isEmpty {
                    Text(face.note).font(.caption2).monospacedDigit().foregroundStyle(IslandTheme.quiet).lineLimit(1)
                }
            }
            .opacity(chosen.isEmpty || on ? 1 : 0.6)
            .frame(minWidth: 66, maxWidth: typeSize.isAccessibilitySize ? 220 : 110)
            .contentShape(Rectangle())
        }
        .buttonStyle(TilePressStyle())
        .accessibilityLabel(face.note.isEmpty ? face.name : face.name + ", " + face.note)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("friend.face")
    }
    var body: some View {
        let _ = uiLocale.identifier
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.subheadline.weight(.medium)).foregroundStyle(IslandTheme.quiet)
            ScrollViewReader { row in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 6) { ForEach(faces) { item in face(item) } }
                }
                .scrollClipDisabled()
                // Somebody chosen for the person may stand further along the row.
                .onAppear { if !chosen.isEmpty { row.scrollTo(chosen, anchor: .center) } }
                .onChange(of: chosen) { _, next in
                    guard !next.isEmpty else { return }
                    withAnimation(reduceMotion ? nil : YueJiMotion.standard) { row.scrollTo(next, anchor: .center) }
                }
            }
        }
        .padding(.vertical, 4)
        .animation(reduceMotion ? nil : YueJiMotion.pop, value: chosen)
        .yuejiHaptic(.selection, trigger: chosen)
    }
}

/// Who paid before: the newest income of each payer, newest first.
enum IncomeSuggestions {
    static func recent(_ ledger: Ledger, limit: Int = 3) -> [IncomeEntry] {
        var seen: Set<String> = []
        var result: [IncomeEntry] = []
        for entry in ledger.incomes.sorted(by: { $0.date > $1.date }) where entry.kind != .interest {
            if result.count == limit { break }
            if seen.insert(friendKey(entry.source)).inserted { result.append(entry) }
        }
        return result
    }
}

/// Payers from before as chips: one tap fills in the name, the kind and the account.
struct IncomeSourceChips: View {
    let entries: [IncomeEntry]
    let pick: (IncomeEntry) -> Void
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(entries) { entry in
                    Button { pick(entry) } label: {
                        HStack(spacing: 6) {
                            Image(systemName: entry.kind.symbol).font(.caption.weight(.semibold))
                                .foregroundStyle(IncomeStyle.tint).accessibilityHidden(true)
                            Text(entry.source).font(.subheadline.weight(.medium)).foregroundStyle(Color.primary).lineLimit(1)
                        }
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .background(Color(.tertiarySystemFill), in: Capsule())
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint(tr("填入来源、类型和账户", "Fills in the source, type and account", "Isi sumber, jenis dan akaun"))
                    .accessibilityIdentifier("income.source.suggestion")
                }
            }
        }
        .scrollClipDisabled()
    }
}

/// A category as one row of a form: its name beside its symbol in its own colour, and all the others in a menu.
struct CategoryField: View {
    var title: String? = nil
    @Binding var selection: String
    var identifier = "category.field"
    @EnvironmentObject private var model: LedgerModel
    @Environment(\.locale) private var uiLocale
    @Environment(\.dynamicTypeSize) private var typeSize
    private var name: String { title ?? tr("分类", "Category", "Kategori") }
    private var choices: some View {
        Picker(name, selection: $selection) {
            ForEach(model.ledger.categoryNames, id: \.self) { model.ledger.categoryChoice($0).tag($0) }
        }
    }
    var body: some View {
        let _ = uiLocale.identifier
        if typeSize.isAccessibilitySize {
            choices.pickerStyle(.navigationLink).accessibilityIdentifier(identifier)
        } else {
            LabeledContent(name) {
                Menu { choices.pickerStyle(.inline).labelsHidden() } label: {
                    HStack(spacing: 6) {
                        Image(systemName: model.ledger.categorySymbol(selection)).imageScale(.small).foregroundStyle(model.ledger.categoryTint(selection))
                        Text(categoryLabel(selection)).lineLimit(1).contentTransition(.opacity)
                        Image(systemName: "chevron.up.chevron.down").imageScale(.small)
                    }
                    .foregroundStyle(IslandTheme.accent)
                    .frame(minHeight: 32).contentShape(Rectangle())
                }
                .accessibilityLabel(name).accessibilityValue(categoryLabel(selection)).accessibilityIdentifier(identifier)
            }
        }
    }
}

/// Every category, with the chosen one marked, and the way to add another.
struct CategoryListPage: View {
    let selection: String
    let pick: (String) -> Void
    @EnvironmentObject private var model: LedgerModel
    @Environment(\.locale) private var uiLocale
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        let _ = uiLocale.identifier
        List {
            Section {
                ForEach(model.ledger.categoryNames, id: \.self) { name in
                    Button { pick(name); dismiss() } label: {
                        HStack(spacing: 12) {
                            IslandIconTile(symbol: model.ledger.categorySymbol(name), color: model.ledger.categoryTint(name), size: 32)
                                .accessibilityHidden(true)
                            Text(categoryLabel(name)).foregroundStyle(Color.primary)
                            Spacer(minLength: 8)
                            if name == selection { Image(systemName: "checkmark").fontWeight(.semibold).accessibilityHidden(true) }
                        }
                        .contentShape(Rectangle())
                    }
                    .accessibilityLabel(categoryLabel(name))
                    .accessibilityAddTraits(name == selection ? .isSelected : [])
                }
            }
            Section {
                NavigationLink(tr("管理分类", "Manage categories", "Urus kategori")) { CategoriesView() }
            }
        }
        .yuejiListSurface()
        .navigationTitle(tr("分类", "Category", "Kategori")).navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Shops offered while typing

/// A shop paid before, with the category it had.
struct KnownMerchant: Equatable, Identifiable {
    let name: String
    let category: String
    let payments: Int
    /// The account it was last paid from.
    var account: String? = nil
    var id: String { friendKey(name) }
}

enum MerchantSuggestions {
    /// Every shop in the ledger once, the most often paid first, as it was last written.
    static func known(_ ledger: Ledger) -> [KnownMerchant] {
        var latest: [String: Expense] = [:]
        var counts: [String: Int] = [:]
        for expense in ledger.expenses {
            let key: String = friendKey(expense.merchant)
            if key.isEmpty { continue }
            counts[key, default: 0] += 1
            if let other = latest[key], other.date >= expense.date { continue }
            latest[key] = expense
        }
        let shops: [KnownMerchant] = latest.map { key, expense in
            let saved: String? = ledger.merchantCategories[key]
            return KnownMerchant(name: expense.merchant.trimmingCharacters(in: .whitespacesAndNewlines),
                                 category: saved ?? expense.category, payments: counts[key] ?? 1, account: expense.bankAccountID)
        }
        return shops.sorted { $0.payments == $1.payments ? $0.name < $1.name : $0.payments > $1.payments }
    }
    /// Up to three shops for what is typed so far: names that begin with it first, then names with a word that does.
    static func matching(_ typed: String, in shops: [KnownMerchant], limit: Int = 3) -> [KnownMerchant] {
        let wanted: String = friendKey(typed)
        guard !wanted.isEmpty, !shops.contains(where: { $0.id == wanted }) else { return [] }
        let first: [KnownMerchant] = shops.filter { $0.id.hasPrefix(wanted) }
        let inside: [KnownMerchant] = shops.filter { !$0.id.hasPrefix(wanted) && $0.id.contains(" " + wanted) }
        return Array((first + inside).prefix(limit))
    }
    /// Shops that were paid exactly this amount: the one paid it most often first, then the latest.
    static func paying(_ cents: Int, in ledger: Ledger, limit: Int = 3) -> [KnownMerchant] {
        guard cents > 0 else { return [] }
        var latest: [String: Expense] = [:]
        var counts: [String: Int] = [:]
        for expense in ledger.expenses where expense.cents == cents && expense.foreign == nil {
            let key: String = friendKey(expense.merchant)
            if key.isEmpty { continue }
            counts[key, default: 0] += 1
            if let other = latest[key], other.date >= expense.date { continue }
            latest[key] = expense
        }
        let ranked: [(key: String, value: Expense)] = latest.sorted { a, b in
            let first: Int = counts[a.key] ?? 0
            let second: Int = counts[b.key] ?? 0
            return first == second ? a.value.date > b.value.date : first > second
        }
        return ranked.prefix(limit).map { key, expense in
            KnownMerchant(name: expense.merchant.trimmingCharacters(in: .whitespacesAndNewlines),
                          category: ledger.merchantCategories[key] ?? expense.category, payments: counts[key] ?? 1, account: expense.bankAccountID)
        }
    }
}

/// Looks up where the typed amount was paid before, a moment after the typing stops.
struct SameAmountSearch: ViewModifier {
    @EnvironmentObject private var model: LedgerModel
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    let amount: String
    let active: Bool
    @Binding var shops: [KnownMerchant]
    func body(content: Content) -> some View {
        content.task(id: active ? amount : "") {
            var found: [KnownMerchant] = []
            if active, let cents = try? toCents(amount), cents > 0 {
                do { try await Task.sleep(for: .milliseconds(350)) } catch { return }
                found = MerchantSuggestions.paying(cents, in: model.ledger)
            }
            guard found != shops else { return }
            withAnimation(reduceMotion || !ElegantMotion.enabled ? nil : YueJiMotion.standard) { shops = found }
        }
    }
}

struct MerchantSuggestionChips: View {
    let shops: [KnownMerchant]
    let pick: (KnownMerchant) -> Void
    @EnvironmentObject private var model: LedgerModel
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(shops) { shop in
                    Button { pick(shop) } label: {
                        HStack(spacing: 6) {
                            Image(systemName: model.ledger.categorySymbol(shop.category)).font(.caption.weight(.semibold))
                                .foregroundStyle(model.ledger.categoryTint(shop.category)).accessibilityHidden(true)
                            Text(shop.name).font(.subheadline.weight(.medium)).foregroundStyle(Color.primary).lineLimit(1)
                        }
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .background(Color(.tertiarySystemFill), in: Capsule())
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint(tr("填入商户、分类和账户", "Fills in the shop, category and account", "Isi kedai, kategori dan akaun"))
                    .accessibilityIdentifier("transaction.merchant.suggestion")
                }
            }
        }
        .scrollClipDisabled()
    }
}
