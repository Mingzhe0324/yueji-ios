import SwiftUI
import Charts

/// The Accounts tab's cards and what is behind them. An account wears its bank's own colours, so it is found by colour
/// before its name is read; its page shows what moved the balance, newest first, like a bank statement.

// MARK: - A bank's colours

/// A colour as numbers, so a test can measure how clearly words read on it.
struct CardTone: Equatable {
    let red: Double
    let green: Double
    let blue: Double
    init(red: Double, green: Double, blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }
    init(_ hex: Int) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
    var color: Color { Color(red: red, green: green, blue: blue) }
    /// How light it looks, 0–1, as the contrast rules measure it.
    var luminance: Double {
        func linear(_ value: Double) -> Double { value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4) }
        let r: Double = linear(red) * 0.2126
        let g: Double = linear(green) * 0.7152
        let b: Double = linear(blue) * 0.0722
        return r + g + b
    }
    func contrast(with other: CardTone) -> Double {
        let one: Double = luminance
        let two: Double = other.luminance
        return (max(one, two) + 0.05) / (min(one, two) + 0.05)
    }
    func mixed(with other: CardTone, _ share: Double) -> CardTone {
        CardTone(red: red + (other.red - red) * share, green: green + (other.green - green) * share, blue: blue + (other.blue - blue) * share)
    }
}

/// A bank's card: its colours from one corner to the other, and the ink of the words on it. A test keeps every pair at
/// 4.5:1 or better, so a balance is never hard to read for the sake of a brand colour.
struct BankCardLook: Equatable {
    let top: CardTone
    let bottom: CardTone
    let ink: CardTone
    init(_ top: Int, _ bottom: Int, ink: Int = 0xFFFFFF) {
        self.top = CardTone(top)
        self.bottom = CardTone(bottom)
        self.ink = CardTone(ink)
    }
    var darkInk: Bool { ink.luminance < 0.5 }

    /// The bank's colour for a line on the page's own cards: darkened on white, or lightened on black, until it stands out.
    func line(dark: Bool) -> CardTone {
        let page = CardTone(dark ? 0x1C1C1E : 0xFFFFFF)
        let goal = CardTone(dark ? 0xFFFFFF : 0x000000)
        var tone: CardTone = top
        for _ in 0..<20 where tone.contrast(with: page) < 3 { tone = tone.mixed(with: goal, 0.08) }
        return tone
    }

    static let banks: [String: BankCardLook] = [
        "Maybank": BankCardLook(0xFFCB3A, 0xF7AC10, ink: 0x1F1A10),
        "CIMB": BankCardLook(0xC20E1F, 0x7A0A14),
        "Public Bank": BankCardLook(0xD0202B, 0x8E1519),
        "RHB": BankCardLook(0x0067B1, 0x003F7D),
        "Hong Leong": BankCardLook(0x0B4E96, 0x062B59),
        "AmBank": BankCardLook(0xD3142A, 0x8F0F1E),
        "Affin Bank": BankCardLook(0x0A68B3, 0x06417A),
        "Alliance Bank": BankCardLook(0x0F4480, 0x072747),
        "HSBC": BankCardLook(0xC9101A, 0x560C11),
        "OCBC": BankCardLook(0xD62A1C, 0x9C1C10),
        "UOB": BankCardLook(0x0B3F91, 0x062556),
        "Standard Chartered": BankCardLook(0x0A63C9, 0x0E7A4E),
        "Bank Islam": BankCardLook(0xA80F3F, 0x6B0828),
        "Al Rajhi": BankCardLook(0x2A27E0, 0x1B1A94),
        "GXBank": BankCardLook(0x7A22E6, 0xB3206E),
        "Boost Bank": BankCardLook(0x2B2B31, 0x101013),
        "AEON Bank": BankCardLook(0xCC1399, 0x8A0E73),
        "Ryt Bank": BankCardLook(0x1D17D9, 0x0E0B8C),
        "KAF Digital Bank": BankCardLook(0x8E1F2B, 0x5A1018),
        "BSN": BankCardLook(0x007C8A, 0x00525C),
        "Bank Rakyat": BankCardLook(0x0B5CA8, 0x073A6C),
        "Bank of China": BankCardLook(0xA71E32, 0x6B1320),
        "ICBC": BankCardLook(0xC00713, 0x7A050C),
        "TNG": BankCardLook(0x0B62CC, 0x083F8C),
        "YouTrip": BankCardLook(0x6C35AB, 0x45217D),
        "GrabPay": BankCardLook(0x007F3B, 0x00572A),
        "Grab Card": BankCardLook(0x007F3B, 0x00572A),
        "ShopeePay": BankCardLook(0xD03A1B, 0x9C2A11),
        "Wise": BankCardLook(0x9FE870, 0x7BD24C, ink: 0x143306),
    ]
    static let cash = BankCardLook(0x2F7D4F, 0x1D5334)
    /// For any other account: one of these, always the same one for the same name.
    static let plain: [BankCardLook] = [
        BankCardLook(0x4E6A8A, 0x33485F), BankCardLook(0x1F7A78, 0x125250), BankCardLook(0x7B4B94, 0x533065),
        BankCardLook(0xA0522D, 0x71371C), BankCardLook(0x5A6B2E, 0x3D491E),
    ]
}

/// How an account is drawn: its card's colours, and the bank's logo, or a symbol when there is none.
struct BankIdentity: Equatable {
    let look: BankCardLook
    let logo: String?
    let symbol: String

    private static let logos: [String: String] = [
        "Maybank": "BankMaybank", "CIMB": "BankCIMB", "Public Bank": "BankPublic", "RHB": "BankRHB", "Hong Leong": "BankHongLeong",
        "AmBank": "BankAmBank", "Affin Bank": "BankAffin", "Alliance Bank": "BankAlliance", "HSBC": "BankHSBC", "OCBC": "BankOCBC",
        "UOB": "BankUOB", "Standard Chartered": "BankStandardChartered", "Bank Islam": "BankBankIslam", "Al Rajhi": "BankAlRajhi",
        "GXBank": "BankGX", "Boost Bank": "BankBoost", "AEON Bank": "BankAEON", "Ryt Bank": "BankRyt", "KAF Digital Bank": "BankKAF",
        "Bank Rakyat": "BankRakyat",
        "TNG": "BankTNG", "YouTrip": "BankYouTrip", "Wise": "BankWise", "GrabPay": "BankGrab", "Grab Card": "BankGrab", "ShopeePay": "BankShopeePay",
    ]
    /// Finding the bank in a name tries every known spelling, so each name is looked up once.
    @MainActor private static var known: [String: BankIdentity] = [:]
    @MainActor static func of(_ account: BankAccount) -> BankIdentity {
        of(name: account.institution ?? account.name)
    }
    @MainActor static func of(name: String) -> BankIdentity {
        if let found = known[name] { return found }
        let made: BankIdentity = named(name)
        known[name] = made
        return made
    }
    static func named(_ name: String) -> BankIdentity {
        // "Alliance Islamic" has no spelling of its own in the list of banks.
        let provider: String? = name.hasPrefix("Alliance") ? "Alliance Bank" : financialProvider(name)
        let wallet: Bool = MalaysianBanks.walletsAndPayments.contains(name)
        let symbol: String = wallet ? "wallet.pass.fill" : "building.columns.fill"
        if let provider, let look = BankCardLook.banks[provider] {
            return BankIdentity(look: look, logo: logos[provider], symbol: symbol)
        }
        if name.range(of: #"(?i)\b(cash|tunai)\b|现金"#, options: .regularExpression) != nil {
            return BankIdentity(look: BankCardLook.cash, logo: nil, symbol: "banknote.fill")
        }
        let hash: Int = name.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF }
        return BankIdentity(look: BankCardLook.plain[hash % BankCardLook.plain.count], logo: nil, symbol: symbol)
    }
}

/// The bank's logo on white, or a symbol in the card's colour, all one size so the names beside them line up.
struct BankMark: View {
    let identity: BankIdentity
    var size: CGFloat = 44
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.28, style: .continuous).fill(Color.white)
            if let logo = identity.logo {
                Image(logo).resizable().scaledToFit().frame(width: size * 0.78, height: size * 0.62)
            } else {
                Image(systemName: identity.symbol).font(.system(size: size * 0.4, weight: .semibold))
                    .foregroundStyle(identity.look.line(dark: false).color)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// The banks and wallets most people here use, one tap each; every other one is in the list below them.
struct BankTileGrid: View {
    static let common = ["Maybank", "CIMB Bank", "Public Bank", "RHB Bank", "Hong Leong Bank", "GXBank", "TNG eWallet", "GrabPay"]
    @Binding var selection: String
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    var body: some View {
        let columns: [GridItem] = Array(repeating: GridItem(.flexible(), spacing: 4, alignment: .top), count: typeSize.isAccessibilitySize ? 2 : 4)
        LazyVGrid(columns: columns, spacing: 12) {
            ForEach(Self.common, id: \.self) { bank in
                let chosen: Bool = bank == selection
                Button { selection = bank } label: {
                    VStack(spacing: 5) {
                        BankMark(identity: BankIdentity.of(name: bank), size: 46)
                            .overlay(RoundedRectangle(cornerRadius: 46 * 0.28, style: .continuous)
                                .strokeBorder(chosen ? IslandTheme.accent : Color.primary.opacity(0.12), lineWidth: chosen ? 2.5 : 1))
                        Text(bank.replacingOccurrences(of: " Bank", with: "")).font(.caption.weight(chosen ? .semibold : .medium))
                            .foregroundStyle(chosen ? Color.primary : IslandTheme.quiet)
                            .lineLimit(1).minimumScaleFactor(0.75)
                    }
                    .frame(maxWidth: .infinity).contentShape(Rectangle())
                }
                .accessibilityLabel(bank)
                .accessibilityAddTraits(chosen ? .isSelected : [])
                .accessibilityIdentifier("bankAccount.bank.tile")
            }
        }
        .buttonStyle(TilePressStyle())
        .animation(reduceMotion ? nil : YueJiMotion.pop, value: selection)
        .yuejiHaptic(.selection, trigger: selection)
    }
}

/// The card itself: the bank's colours lit from one corner, a crescent at the far end like the one on the app's icon, and
/// a fine edge. Flat, like every other card. The crescent only ever moves the colour away from the ink.
struct BankCardSurface: View {
    static let radius: CGFloat = 22
    let look: BankCardLook
    @Environment(\.colorScheme) private var scheme
    @Environment(\.cardGleam) private var gleam
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Self.radius, style: .continuous) }
    private var colours: LinearGradient {
        LinearGradient(colors: [look.top.color, look.bottom.color], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
    var body: some View {
        shape.fill(colours)
            .overlay {
                GeometryReader { proxy in
                    let size: CGFloat = max(proxy.size.height * 2.1, 170)
                    MoonLitSide(fraction: 0.3)
                        .fill(look.darkInk ? Color.white.opacity(0.24) : Color.black.opacity(0.12))
                        .rotationEffect(.degrees(142))
                        .frame(width: size, height: size)
                        .position(x: proxy.size.width - size * 0.14, y: proxy.size.height * 0.28)
                }
                .clipShape(shape)
            }
            .overlay { PassingLight(gleam: gleam, pale: look.darkInk) }
            .overlay { TiltLight(pale: look.darkInk) }
            // A little quieter on a dark page.
            .overlay { if scheme == .dark { shape.fill(Color.black.opacity(0.12)) } }
            .overlay {
                shape.strokeBorder(LinearGradient(colors: [Color.white.opacity(0.46), Color.white.opacity(0.08)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 0.75)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

// MARK: - Balances and their history

/// What the Accounts page says about one account.
struct AccountSummary: Equatable {
    var balance: Int
    /// Money in less money out since the month began.
    var monthChange = 0
    /// When the balance last moved.
    var last: Date?
}

extension Ledger {
    func accountSummary(_ account: BankAccount, now: Date = Date()) -> AccountSummary {
        let month: Date = Calendar.app.dateInterval(of: .month, for: now)?.start ?? now
        var summary = AccountSummary(balance: account.openingCents)
        eachBankMovement(account) { date, cents, _ in
            summary.balance += cents
            if date >= month { summary.monthChange += cents }
            if summary.last.map({ date > $0 }) ?? true { summary.last = date }
        }
        return summary
    }
}

/// The order of the cards on the Accounts page. Only what is shown is sorted: the accounts are saved as they were.
enum AccountOrder {
    /// The largest balance on top, what is owed at the bottom. Equal balances keep the order they were saved in.
    static func largestFirst(_ accounts: [BankAccount], _ summaries: [String: AccountSummary]) -> [BankAccount] {
        let rows: [(place: Int, balance: Int, account: BankAccount)] = accounts.enumerated().map { place, account in
            (place: place, balance: summaries[account.id]?.balance ?? account.openingCents, account: account)
        }
        return rows.sorted { $0.balance == $1.balance ? $0.place < $1.place : $0.balance > $1.balance }.map(\.account)
    }
    /// The same accounts in the order they were last shown in; one that is new comes after them.
    static func keeping(_ order: [String], _ accounts: [BankAccount]) -> [BankAccount] {
        let known: [BankAccount] = order.compactMap { id in accounts.first { $0.id == id } }
        return known + accounts.filter { !order.contains($0.id) }
    }
}

/// An account's past, worked out from its records.
struct BankHistory {
    /// One movement, with the balance it left, as on a bank statement.
    struct Entry: Identifiable {
        let record: BankRecord
        let date: Date
        /// Money in is positive, money out negative.
        let cents: Int
        /// Nil for a record from before the opening balance, which already includes it.
        let after: Int?
        var id: BankRecord { record }
    }
    /// The balance at the end of a day.
    struct DayBalance: Identifiable, Equatable {
        let date: Date
        let balance: Int
        var id: Date { date }
    }
    let balance: Int
    /// Newest first.
    let entries: [Entry]
    /// This account's records from before its opening balance.
    let earlier: [Entry]
    /// The last days, or since the account was opened; empty when nothing moved in them.
    let days: [DayBalance]

    init(ledger: Ledger, account: BankAccount, now: Date = Date(), span: Int = 90) {
        let calendar = Calendar.app
        var all: [(date: Date, cents: Int, record: BankRecord)] = []
        ledger.eachBankMovement(account, since: .distantPast) { date, cents, record in all.append((date, cents, record)) }
        // Records of the same moment keep the order they were saved in, the latest on top.
        let newest = all.enumerated().sorted {
            $0.element.date == $1.element.date ? $0.offset > $1.offset : $0.element.date > $1.element.date
        }.map(\.element)
        let counted = newest.filter { $0.date >= account.openingDate }
        balance = counted.reduce(account.openingCents) { $0 + $1.cents }

        var running: Int = balance
        var rows: [Entry] = []
        rows.reserveCapacity(counted.count)
        for item in counted {
            rows.append(Entry(record: item.record, date: item.date, cents: item.cents, after: running))
            running -= item.cents
        }
        entries = rows
        earlier = newest.filter { $0.date < account.openingDate }
            .map { Entry(record: $0.record, date: $0.date, cents: $0.cents, after: nil) }

        let today: Date = calendar.startOfDay(for: now)
        let window: Date = calendar.date(byAdding: .day, value: 1 - span, to: today) ?? today
        let first: Date = max(window, calendar.startOfDay(for: account.openingDate))
        var moved: [Date: Int] = [:]
        for item in counted where item.date >= first { moved[calendar.startOfDay(for: item.date), default: 0] += item.cents }
        var level: Int = moved.values.reduce(balance) { $0 - $1 }
        var shown: [DayBalance] = []
        var day: Date = first
        while day <= today {
            level += moved[day] ?? 0
            shown.append(DayBalance(date: day, balance: level))
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = calendar.startOfDay(for: next)
        }
        let flat: Bool = shown.allSatisfy { $0.balance == shown.first?.balance }
        days = flat ? [] : shown
    }
    /// Whether the balance includes this record.
    func counts(_ record: BankRecord) -> Bool { entries.contains { $0.record == record } }
}

// MARK: - The page's header

/// The eye that hides amounts, in one place for every page that has it: they all follow the same switch.
struct HideAmountsButton: View {
    @Environment(\.locale) private var uiLocale
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @AppStorage("hideOverviewAmounts") private var hidden = false
    var body: some View {
        let _ = uiLocale.identifier
        Button {
            withAnimation(reduceMotion ? nil : YueJiMotion.content) { hidden.toggle() }
            FeedbackHaptics.selection()
        } label: {
            // `IslandTheme.quiet`: in a borderless button `.secondary` would be a pale blue.
            Image(systemName: hidden ? "eye.slash" : "eye")
                .font(.footnote.weight(.semibold)).foregroundStyle(IslandTheme.quiet)
                .contentTransition(reduceMotion ? .opacity : .symbolEffect(.replace))
                .padding(.horizontal, 8)
                .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .modifier(AttentionBounce(trigger: hidden))
        .padding(.vertical, -13)
        .accessibilityLabel(hidden ? tr("显示金额", "Show amounts", "Tunjuk amaun") : tr("隐藏金额", "Hide amounts", "Sembunyi amaun"))
    }
}

/// How the money changed this month, in and out together.
struct BalanceChange: View {
    let cents: Int
    let hidden: Bool
    /// On a bank's card the arrow keeps the card's ink.
    var plain = false
    @Environment(\.locale) private var uiLocale
    private var symbol: String { cents > 0 ? "arrow.up.right" : (cents < 0 ? "arrow.down.right" : "equal") }
    static func text(_ cents: Int) -> String {
        guard cents != 0 else { return tr("本月没有变动", "No change this month", "Tiada perubahan bulan ini") }
        let amount: String = (cents > 0 ? "+" : "\u{2212}") + money(abs(cents))
        return tr("本月 \(amount)", LocalizedPhrase("\(amount) this month"), "\(amount) bulan ini")
    }
    var body: some View {
        let _ = uiLocale.identifier
        Label {
            Text(Self.text(cents)).monospacedDigit().contentTransition(.numericText())
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: symbol).imageScale(.small)
                .foregroundStyle(plain ? AnyShapeStyle(.primary) : AnyShapeStyle(cents > 0 ? IslandPalette.mint : IslandTheme.quiet))
        }
        .labelStyle(.tight).font(.footnote.weight(.medium))
        // Its line stays, so nothing below moves when amounts are hidden.
        .opacity(hidden ? 0 : 1)
        .accessibilityHidden(hidden)
    }
}

/// Everything the accounts hold together, how it moved this month, and which account holds how much.
struct AccountsHeader: View {
    let total: Int
    let monthChange: Int
    let shares: CategoryRibbonParts
    let color: (String) -> Color
    @Environment(\.locale) private var uiLocale
    @AppStorage("hideOverviewAmounts") private var hidden = false
    @ScaledMetric(relativeTo: .largeTitle) private var size: CGFloat = 44
    var body: some View {
        let _ = uiLocale.identifier
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 0) {
                    Text(tr("账面总余额", "Recorded balance", "Baki direkod"))
                        .font(.subheadline.weight(.medium)).foregroundStyle(IslandTheme.quiet)
                        .fixedSize(horizontal: false, vertical: true)
                    HideAmountsButton()
                }
                HeroAmount(cents: hidden ? nil : total, size: size)
                    .lineLimit(1).minimumScaleFactor(0.5)
                    .accessibilityLabel(hidden ? tr("金额已隐藏", "Amount hidden", "Amaun disembunyikan") : money(total))
                BalanceChange(cents: monthChange, hidden: hidden)
                    .foregroundStyle(IslandTheme.quiet).padding(.top, 2)
            }
            if shares.parts.count > 1 { CategoryRibbon(content: shares, color: color) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - The cards

/// An account in the list: its mark and name on the left, its balance on the right, in line with the cards above and
/// below, so balances compare at a glance.
struct AccountCard: View {
    let account: BankAccount
    let summary: AccountSummary
    let hidden: Bool
    /// On the Accounts tab, where money moves from one card to another.
    var inPlay = false
    @Environment(\.locale) private var uiLocale
    @Environment(\.dynamicTypeSize) private var typeSize
    private var layout: AnyLayout {
        typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 12))
    }
    /// How fresh the balance is: "Updated today", "Updated yesterday", then the date.
    static func updated(_ date: Date?, now: Date = Date()) -> String {
        guard let date else { return tr("还没有记录", "No entries yet", "Belum ada rekod") }
        let calendar = Calendar.app
        if calendar.isDate(date, inSameDayAs: now) { return tr("今天更新", "Updated today", "Dikemas kini hari ini") }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: yesterday) {
            return tr("昨天更新", "Updated yesterday", "Dikemas kini semalam")
        }
        let day: String = dateLabel(date, now: now)
        return tr("\(day)更新", LocalizedPhrase("Updated \(day)"), "Dikemas kini \(day)")
    }
    @ViewBuilder private var note: some View {
        let fresh: String = Self.updated(summary.last)
        if let suffix = account.automaticSuffix, !suffix.isEmpty {
            let digits: String = "•••• " + suffix
            ViewThatFits(in: .horizontal) {
                Text(digits + " · " + fresh)
                Text(digits)
            }
        } else {
            Text(fresh)
        }
    }
    private func named(_ font: Font, lines: Int = 1) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(account.name).font(font).lineLimit(lines).multilineTextAlignment(.leading)
            // Only the name decides which of the three fits; the note takes the room there is.
            note.font(.footnote.weight(.medium)).lineLimit(1).minimumScaleFactor(0.8)
                .frame(minWidth: 0, idealWidth: 0, maxWidth: .infinity, alignment: .leading)
        }
    }
    /// The name and the note under it. All cards are equally high: a longer name is a little smaller, and a very long one
    /// takes the note's line too.
    @ViewBuilder private var words: some View {
        if typeSize.isAccessibilitySize {
            named(.headline, lines: 2)
        } else {
            ViewThatFits(in: .horizontal) {
                named(.headline)
                named(.subheadline.weight(.semibold))
                Text(account.name).font(.subheadline.weight(.semibold)).lineLimit(2).multilineTextAlignment(.leading)
            }
        }
    }
    var body: some View {
        let _ = uiLocale.identifier
        let identity: BankIdentity = BankIdentity.of(account)
        layout {
            HStack(spacing: 12) {
                BankMark(identity: identity)
                words.frame(maxWidth: .infinity, alignment: .leading)
            }
            if inPlay {
                CardFigure(account: account.id, value: summary.balance) { shown in figure(shown) }
                    .modifier(StageMark(spot: .card(account.id)))
                    .layoutPriority(1)
            } else {
                figure(summary.balance).layoutPriority(1)
            }
        }
        .foregroundStyle(identity.look.ink.color)
        .padding(.horizontal, 16).padding(.vertical, 18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { BankCardSurface(look: identity.look) }
        .contentShape(RoundedRectangle(cornerRadius: BankCardSurface.radius, style: .continuous))
    }
    private func figure(_ cents: Int) -> some View {
        Text(hidden ? DashboardView.maskedAmount : money(cents))
            .font(.title3.weight(.bold)).lineLimit(1).minimumScaleFactor(0.6)
            .ledgerAmountMotion(cents)
    }
}

/// The same card grown to the top of the account's own page.
struct AccountHeroCard: View {
    let account: BankAccount
    let summary: AccountSummary
    let hidden: Bool
    @Environment(\.locale) private var uiLocale
    @ScaledMetric(relativeTo: .largeTitle) private var size: CGFloat = 40
    /// The bank and the last digits, without repeating the account's own name.
    private var place: String {
        var parts: [String] = []
        if let bank = account.institution, !account.name.localizedCaseInsensitiveContains(bank) { parts.append(bank) }
        if let suffix = account.automaticSuffix, !suffix.isEmpty { parts.append("•••• " + suffix) }
        if parts.isEmpty { parts.append(AccountCard.updated(summary.last)) }
        return parts.joined(separator: " · ")
    }
    var body: some View {
        let _ = uiLocale.identifier
        let identity: BankIdentity = BankIdentity.of(account)
        let ink: Color = identity.look.ink.color
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                BankMark(identity: identity)
                VStack(alignment: .leading, spacing: 2) {
                    Text(account.name).font(.headline).lineLimit(2)
                    Text(place).font(.footnote.weight(.medium))
                }
            }
            Text(tr("账面余额", "Recorded balance", "Baki direkod")).font(.footnote.weight(.semibold)).padding(.top, 24)
            HeroAmount(cents: hidden ? nil : summary.balance, size: size, tint: ink, unit: ink)
                .lineLimit(1).minimumScaleFactor(0.5)
            BalanceChange(cents: summary.monthChange, hidden: hidden, plain: true).padding(.top, 4)
        }
        .foregroundStyle(ink)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .background { BankCardSurface(look: identity.look) }
        .modifier(TiltCard())
        .accessibilityElement(children: .combine)
    }
}

// MARK: - What moved the balance

/// The newest movements across all accounts, for the Accounts page. Money moved between two of them is one line, from the
/// side it left.
struct LatestMovement: Identifiable {
    let entry: BankHistory.Entry
    let account: String
    var id: BankRecord { entry.record }
    static func of(_ ledger: Ledger, limit: Int = 5) -> [LatestMovement] {
        var found: [LatestMovement] = []
        for account in ledger.bankAccounts {
            var mine: [LatestMovement] = []
            ledger.eachBankMovement(account, since: account.openingDate) { date, cents, record in
                mine.append(LatestMovement(entry: BankHistory.Entry(record: record, date: date, cents: cents, after: nil), account: account.name))
            }
            found += mine
        }
        found.sort { (a: LatestMovement, b: LatestMovement) -> Bool in
            // The side the money left comes first, and is the one that is kept.
            a.entry.date == b.entry.date ? a.entry.cents < b.entry.cents : a.entry.date > b.entry.date
        }
        var seen: Set<BankRecord> = []
        var result: [LatestMovement] = []
        for movement in found where seen.insert(movement.id).inserted {
            result.append(movement)
            if result.count == limit { break }
        }
        return result
    }
}

/// One movement, as on a bank statement: what it was and its day, the amount, and the balance it left.
struct BankMovementRow: View {
    private struct Look {
        var symbol: String
        var color: Color
        var title: String
        /// Between my own accounts: neither spent nor earned, so it stays in ink.
        var own = false
    }
    let entry: BankHistory.Entry
    let hidden: Bool
    /// The account's name, on a page that shows several.
    var place: String? = nil
    @EnvironmentObject private var model: LedgerModel
    @Environment(\.locale) private var uiLocale
    @Environment(\.dynamicTypeSize) private var typeSize

    private var look: Look {
        switch entry.record {
        case .transfer(let id):
            let transfer: BankTransfer? = model.ledger.bankTransfers.first { $0.id == id }
            let other: String? = entry.cents < 0 ? transfer?.toAccountID : transfer?.fromAccountID
            let name: String = model.ledger.bankAccounts.first { $0.id == other }?.name ?? "—"
            let title: String = entry.cents < 0 ? tr("转到 \(name)", LocalizedPhrase("To \(name)"), "Ke \(name)")
                : tr("来自 \(name)", LocalizedPhrase("From \(name)"), "Dari \(name)")
            return Look(symbol: "arrow.left.arrow.right", color: IslandPalette.pebble, title: title, own: true)
        case .expense(let id):
            guard let expense = model.expense(id: id) else { break }
            var symbol: String = model.ledger.categorySymbol(expense.category)
            if expense.fuel { symbol = "fuelpump.fill" } else if expense.recurringKey != nil { symbol = "repeat" }
            return Look(symbol: symbol, color: model.ledger.categoryTint(expense.category), title: expense.displayName)
        case .refund(expense: let id, refund: _):
            let name: String = model.expense(id: id)?.displayName ?? ""
            return Look(symbol: "arrow.uturn.backward", color: IncomeStyle.tint, title: tr("退款", "Refund", "Bayaran balik") + (name.isEmpty ? "" : " · " + name))
        case .income(let id):
            guard let income = model.ledger.incomes.first(where: { $0.id == id }) else { break }
            return Look(symbol: income.kind.symbol, color: IncomeStyle.tint, title: income.source)
        case .receipt(let id):
            let party: String = (model.notice(id: id)?.party ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if entry.cents < 0 { return Look(symbol: "arrow.up.right", color: IslandPalette.sky, title: party.isEmpty ? tr("转出", "Money out", "Wang keluar") : party) }
            return Look(symbol: "arrow.down.left", color: IncomeStyle.tint, title: party.isEmpty ? tr("到账", "Money in", "Wang masuk") : party)
        }
        return Look(symbol: "doc.text", color: IslandPalette.pebble, title: "—")
    }
    @ViewBuilder private func amount(_ look: Look) -> some View {
        let direction: AccountDirection = entry.cents < 0 ? .outgoing : .incoming
        if hidden {
            Text(DashboardView.maskedAmount).foregroundStyle(IslandTheme.quiet)
        } else if look.own {
            Text(direction.formattedAmount(abs(entry.cents))).foregroundStyle(Color.primary)
        } else {
            TransactionAmount(cents: abs(entry.cents), direction: direction)
        }
    }
    @ViewBuilder private var facts: some View {
        let day: String = recordDay(entry.date)
        if let place {
            Text(day + " · " + place)
        } else if let after = entry.after, !hidden {
            let spoken: String = tr("之后余额 ", "Balance after ", "Baki selepas ") + money(after)
            if typeSize.isAccessibilitySize {
                Text(day)
                Text(spoken)
            } else {
                HStack(spacing: 8) {
                    Text(day)
                    Spacer(minLength: 8)
                    Text(money(after)).monospacedDigit().accessibilityLabel(spoken)
                }
            }
        } else {
            Text(day)
        }
    }
    var body: some View {
        let _ = uiLocale.identifier
        let look: Look = self.look
        RecordRow(symbol: look.symbol, color: look.color, title: look.title) {
            amount(look)
        } details: {
            facts.font(.footnote).foregroundStyle(IslandTheme.quiet)
        }
        .accessibilityElement(children: .combine)
    }
}

/// The same row, opening the record behind it.
struct BankMovementLink: View {
    let entry: BankHistory.Entry
    let hidden: Bool
    var place: String? = nil
    /// A transfer opens in its form, over the page.
    let openTransfer: (BankTransfer) -> Void
    @EnvironmentObject private var model: LedgerModel
    private var row: BankMovementRow { BankMovementRow(entry: entry, hidden: hidden, place: place) }
    var body: some View {
        switch entry.record {
        case .transfer(let id):
            Button {
                if let transfer = model.ledger.bankTransfers.first(where: { $0.id == id }) { openTransfer(transfer) }
            } label: {
                HStack(spacing: 12) {
                    row
                    RowChevron()
                }.rowInk()
            }
        case .expense(let id):
            NavigationLink { ExpenseDetailView(id: id, embeddedInNavigation: true) } label: { row }
        case .refund(expense: let id, refund: _):
            NavigationLink { RefundsView(expenseID: id) } label: { row }
        case .income(let id):
            NavigationLink { IncomeDetailView(id: id) } label: { row }
        case .receipt(let id):
            NavigationLink {
                if model.notice(id: id)?.kind == "incoming" { TNGIncomingView(id: id) } else { TNGNoticeView(id: id) }
            } label: { row }
        }
    }
}

/// Money that arrived and still needs a word from the person, and whether the balance already has it.
struct WaitingReceiptRow: View {
    let notice: TNGNotice
    let counted: Bool
    let hidden: Bool
    @Environment(\.locale) private var uiLocale
    private var state: String {
        if notice.possibleDuplicate || notice.balanceHeldForReview == true {
            return tr("可能重复，未计入余额", "Possible duplicate · not in the balance", "Mungkin pendua · belum dalam baki")
        }
        return counted ? tr("已计入余额 · 请选择用途", "In the balance · choose what it's for", "Dalam baki · pilih tujuannya")
            : tr("尚未计入余额", "Not in the balance yet", "Belum dalam baki")
    }
    var body: some View {
        let _ = uiLocale.identifier
        let party: String = (notice.party ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let when: String = [recordDay(notice.date), recordTime(notice.date) ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
        RecordRow(symbol: "arrow.down.left", color: IncomeStyle.tint, title: party.isEmpty ? sourceLabel(notice.provider) : party) {
            if hidden {
                Text(DashboardView.maskedAmount).foregroundStyle(IslandTheme.quiet)
            } else {
                TransactionAmount(cents: notice.cents ?? 0, direction: .incoming)
            }
        } details: {
            Text(when).font(.footnote).foregroundStyle(IslandTheme.quiet)
            Label(state, systemImage: "clock.fill").labelStyle(.tight).font(.footnote).foregroundStyle(IslandPalette.pumpkin)
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - The balance over time

/// An account's balance day by day. The lowest point is named until a finger picks another day.
struct AccountBalanceChart: View {
    let days: [BankHistory.DayBalance]
    let look: BankCardLook
    let hidden: Bool
    @State private var picked: Date?
    @Environment(\.locale) private var uiLocale
    @Environment(\.colorScheme) private var scheme
    private var selected: BankHistory.DayBalance? {
        guard let picked else { return nil }
        let day: Date = Calendar.app.startOfDay(for: picked)
        return days.last { $0.date <= day } ?? days.first
    }
    /// The amounts shown, with room above and below; never past zero unless the balance was.
    static func range(_ days: [BankHistory.DayBalance]) -> ClosedRange<Double> {
        let low: Double = Double(days.map(\.balance).min() ?? 0) / 100
        let high: Double = Double(days.map(\.balance).max() ?? 0) / 100
        let room: Double = max((high - low) * 0.15, 1)
        return (low >= 0 ? max(0, low - room) : low - room)...(high + room)
    }
    /// "13K" only where the lines are thousands apart; closer together they would all read the same.
    static func axisLabel(_ amount: Double, span: Double) -> String {
        let locale = Locale(identifier: AppLanguage.localeID)
        if span >= 5000 { return amount.formatted(.number.notation(.compactName).locale(locale)) }
        return amount.formatted(.number.precision(.fractionLength(span < 5 ? 2 : 0)).locale(locale))
    }
    var body: some View {
        let _ = uiLocale.identifier
        let lowest: BankHistory.DayBalance? = days.min { $0.balance < $1.balance }
        let shown: BankHistory.DayBalance? = selected ?? lowest
        let tint: Color = look.line(dark: scheme == .dark).color
        let range: ClosedRange<Double> = Self.range(days)
        VStack(alignment: .leading, spacing: 10) {
            if let shown {
                let day: String = dateLabel(shown.date)
                ChartReadout(title: selected == nil ? tr("最低 · ", "Lowest · ", "Terendah · ") + day : day,
                             value: hidden ? DashboardView.maskedAmount : money(shown.balance))
            }
            Chart {
                ForEach(days) { day in
                    AreaMark(x: .value("Day", day.date), yStart: .value("Floor", range.lowerBound), yEnd: .value("Balance", Double(day.balance) / 100))
                        .foregroundStyle(LinearGradient(colors: [tint.opacity(0.24), tint.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                        .interpolationMethod(.stepEnd)
                    LineMark(x: .value("Day", day.date), y: .value("Balance", Double(day.balance) / 100))
                        .foregroundStyle(tint)
                        .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                        .interpolationMethod(.stepEnd)
                }
                if let selected {
                    RuleMark(x: .value("Day", selected.date)).foregroundStyle(Color.secondary.opacity(0.35))
                }
                if let shown {
                    PointMark(x: .value("Day", shown.date), y: .value("Balance", Double(shown.balance) / 100))
                        .foregroundStyle(tint).symbolSize(54)
                }
            }
            .chartYScale(domain: range)
            .chartYAxis {
                AxisMarks(values: .automatic(desiredCount: 3)) { value in
                    AxisGridLine()
                    if !hidden, let amount = value.as(Double.self) {
                        AxisValueLabel { Text(Self.axisLabel(amount, span: range.upperBound - range.lowerBound)) }
                    }
                }
            }
            .chartXAxis { DayAxisMarks.marks(days.map(\.date)) }
            .chartXSelection(value: $picked)
            .chartReveal()
            .frame(height: 150)
            .accessibilityLabel(tr("余额走势", "Balance trend", "Arah baki"))
        }
        .onChange(of: selected?.date) { _, _ in
            if let selected { Feedback.slide((Double(selected.balance) / 100 - range.lowerBound) / max(range.upperBound - range.lowerBound, 0.01)) }
        }
    }
}
