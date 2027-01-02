import SwiftUI

/// What the guide's pictures show: the top of a real page, drawn with the app's own pieces at their real size.
/// Nothing in them can be used; the spot a step is about carries `guideSpot`.
enum GuideScene: Hashable {
    case overviewAdd, overviewScan, overviewGear, overviewWaiting
    case starQuestion, starChip, starPath
    case entryForm, entrySaved
    case ledgerSearch, ledgerDays, ledgerCategory
    case receiptChoose, receiptCheck, receiptItems, receiptShares
    case payment, splitPage, friendsOwed
    case friendsSettle, settleForm, friendsSettled
    case friendsOpen, friendPage, reminder
    case tools, toolsBills, billsAdd, billForm
    case homeWidget, controlCentre
    case answer
    case shortcut(ShortcutSetupProvider, Int)
    case settingsAppearance, settingsBackup, appearance, backupFolder
}

// MARK: - The spot a step is about

/// Where the hand taps, measured on the drawn control itself, so it follows the language and the text's length.
struct GuideSpot {
    let bounds: Anchor<CGRect>
    /// The finger slides along it instead of tapping: from and to, as parts of its width.
    let slide: ClosedRange<CGFloat>?
}
struct GuideSpotKey: PreferenceKey {
    static let defaultValue: GuideSpot? = nil
    static func reduce(value: inout GuideSpot?, nextValue: () -> GuideSpot?) {
        if value == nil { value = nextValue() }
    }
}
private extension View {
    @ViewBuilder func guideSpot(_ here: Bool = true, slide: ClosedRange<CGFloat>? = nil) -> some View {
        if here {
            anchorPreference(key: GuideSpotKey.self, value: .bounds) { GuideSpot(bounds: $0, slide: slide) }
        } else { self }
    }
}

// MARK: - The picture

/// One picture, scaled to the room there is. Text sizes stay as drawn; the words of the step beside it follow the reader's.
struct GuidePicture: View {
    @Environment(\.colorScheme) private var scheme
    static let size = CGSize(width: 372, height: 470)
    let scene: GuideScene
    /// Whether this is the step on screen: only then does the hand move.
    let active: Bool
    var body: some View {
        GeometryReader { room in
            let scale: CGFloat = min(room.size.width / Self.size.width, room.size.height / Self.size.height)
            GuideSceneView(scene: scene)
                .frame(width: Self.size.width, height: Self.size.height, alignment: .top)
                .overlayPreferenceValue(GuideSpotKey.self) { spot in
                    GeometryReader { proxy in
                        if active, let spot {
                            let place: CGRect = proxy[spot.bounds]
                            let way: ClosedRange<CGFloat> = spot.slide ?? 0.5...0.5
                            let middle: CGFloat = (way.lowerBound + way.upperBound) / 2
                            GuideTouch(slide: place.width * (way.upperBound - way.lowerBound))
                                .position(x: place.minX + place.width * middle, y: place.midY)
                        }
                    }
                }
                .background(IslandTheme.paper)
                .clipShape(RoundedRectangle(cornerRadius: 34, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 34, style: .continuous).strokeBorder(Color.primary.opacity(scheme == .dark ? 0.18 : 0.1), lineWidth: 1))
                .scaleEffect(scale)
                .frame(width: room.size.width, height: room.size.height)
        }
        .dynamicTypeSize(.large)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The hand: it comes, presses, and leaves a ring behind. With less motion wanted, a still ring marks the spot.
private struct GuideTouch: View {
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    /// How far it slides, for a control that is dragged.
    let slide: CGFloat
    private enum Phase: CaseIterable {
        case away, over, press, moved, lifted
        var animation: Animation {
            switch self {
            case .away: return .linear(duration: 0.05)
            case .over: return .smooth(duration: 0.55).delay(0.7)
            case .press: return .smooth(duration: 0.2)
            case .moved: return .smooth(duration: 1.3)
            case .lifted: return .easeOut(duration: 0.55)
            }
        }
    }
    private func dot(_ phase: Phase) -> some View {
        let seen: Bool = phase == .over || phase == .press || phase == .moved
        let pressed: Bool = phase == .press || phase == .moved
        let across: CGFloat = phase == .moved || phase == .lifted ? slide / 2 : -slide / 2
        return ZStack {
            Circle().strokeBorder(IslandTheme.accent, lineWidth: 2)
                .frame(width: 46, height: 46)
                .scaleEffect(phase == .lifted ? 1.7 : 0.9)
                .opacity(pressed ? 0.8 : 0)
            Circle().fill(IslandTheme.accent.opacity(0.24))
                .overlay(Circle().strokeBorder(IslandTheme.accent.opacity(0.75), lineWidth: 2))
                .frame(width: 46, height: 46)
                .scaleEffect(pressed ? 0.8 : 1)
                .opacity(seen ? 1 : 0)
        }
        .offset(x: across + (phase == .away ? 22 : 0), y: phase == .away ? 30 : 0)
    }
    var body: some View {
        if reduceMotion {
            Circle().strokeBorder(IslandTheme.accent, lineWidth: 3).frame(width: 54, height: 54)
        } else if slide > 0 {
            PhaseAnimator(Phase.allCases) { phase in dot(phase) } animation: { $0.animation }
        } else {
            PhaseAnimator([Phase.away, .over, .press, .lifted]) { phase in dot(phase) } animation: { $0.animation }
        }
    }
}

struct GuideSceneView: View {
    @Environment(\.locale) private var uiLocale
    let scene: GuideScene
    var body: some View {
        let _ = uiLocale.identifier
        switch scene {
        case .overviewAdd, .overviewScan, .overviewGear, .overviewWaiting: GuideOverview(scene: scene)
        case .starQuestion, .starChip, .starPath: GuideStars(scene: scene)
        case .entryForm: GuideEntryForm()
        case .entrySaved, .ledgerSearch, .ledgerDays, .ledgerCategory: GuideLedger(scene: scene)
        case .receiptChoose, .receiptCheck, .receiptItems, .receiptShares: GuideReceipt(scene: scene)
        case .payment, .splitPage: GuidePayment(scene: scene)
        case .friendsOwed, .friendsSettle, .friendsSettled, .friendsOpen: GuideFriends(scene: scene)
        case .settleForm, .friendPage, .reminder: GuideFriendPage(scene: scene)
        case .tools, .toolsBills: GuideTools(scene: scene)
        case .billsAdd, .billForm: GuideBills(scene: scene)
        case .homeWidget, .controlCentre: GuideHomeScreen(scene: scene)
        case .answer: GuideAnswer()
        case .shortcut(let provider, let step): GuideShortcut(provider: provider, step: step)
        case .settingsAppearance, .settingsBackup, .appearance, .backupFolder: GuideSettings(scene: scene)
        }
    }
}

// MARK: - The parts of a page

private enum GuideBarSpot { case leading, chip, trailing }

private struct GuideBarButton: View {
    let symbol: String
    /// The blue Save of a form.
    var saves = false
    var body: some View {
        Image(systemName: symbol).font(.system(size: 18, weight: .medium))
            .foregroundStyle(saves ? Color.white : IslandTheme.accent)
            .frame(width: 42, height: 42)
            .background(Circle().fill(saves ? IslandTheme.accent : IslandTheme.card))
            .overlay(Circle().strokeBorder(Color.primary.opacity(0.06), lineWidth: 1))
    }
}

/// The days in a row at the top of the Overview.
private struct GuideStarChip: View {
    let days: Int
    var body: some View {
        HStack(spacing: 6) {
            GoldStar().frame(width: 17, height: 19)
            Text(verbatim: String(days)).font(.body.weight(.semibold)).monospacedDigit()
        }
        .padding(.horizontal, 13).frame(height: 42)
        .background(Capsule().fill(IslandTheme.card))
        .overlay(Capsule().strokeBorder(Color.primary.opacity(0.06), lineWidth: 1))
    }
}

/// A tab's own page: round buttons, the large title, the tab bar floating over the end.
private struct GuideTabPage<Content: View>: View {
    let title: String
    let tab: Int
    var leading = ""
    /// The days in a row beside the buttons, on the Overview.
    var chip: Int? = nil
    var trailing: [String] = []
    var spot: GuideBarSpot? = nil
    /// False once the page has been scrolled: its title then stands small between the buttons.
    var large = true
    @ViewBuilder let content: () -> Content
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                if !leading.isEmpty { GuideBarButton(symbol: leading).guideSpot(spot == .leading) }
                Spacer(minLength: 0)
                if let chip { GuideStarChip(days: chip).guideSpot(spot == .chip) }
                ForEach(trailing, id: \.self) { symbol in
                    GuideBarButton(symbol: symbol).guideSpot(spot == .trailing && symbol == trailing.last)
                }
            }
            .frame(height: 42)
            .overlay { if !large { Text(title).font(.headline).lineLimit(1) } }
            if large { Text(title).font(.largeTitle.weight(.bold)).lineLimit(1) }
            content()
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 18).padding(.top, 14)
        .frame(width: GuidePicture.size.width, height: GuidePicture.size.height, alignment: .topLeading)
        .overlay(alignment: .bottom) { GuideTabBar(chosen: tab).padding(.bottom, 12) }
    }
}

private struct GuideTabBar: View {
    let chosen: Int
    private static let symbols: [String] = ["chart.pie.fill", "list.bullet.rectangle.fill", "square.grid.2x2.fill", "building.columns.fill", "person.2.fill"]
    private var names: [String] {
        [tr("概览", "Overview", "Ringkasan"), tr("账本", "Ledger", "Lejar"), tr("工具", "Tools", "Alat"), tr("账户", "Accounts", "Akaun"), tr("分账", "People", "Orang")]
    }
    var body: some View {
        let words: [String] = names
        HStack(spacing: 0) {
            ForEach(0..<5, id: \.self) { index in
                VStack(spacing: 3) {
                    Image(systemName: Self.symbols[index]).font(.system(size: 17, weight: .medium)).frame(height: 20)
                    Text(words[index]).font(.system(size: 10, weight: .medium)).lineLimit(1)
                }
                .foregroundStyle(Color.primary)
                .frame(maxWidth: .infinity).frame(height: 48)
                .background { if index == chosen { Capsule().fill(Color.primary.opacity(0.09)) } }
            }
        }
        .padding(4)
        .background(Capsule().fill(IslandTheme.card))
        .overlay(Capsule().strokeBorder(Color.primary.opacity(0.08), lineWidth: 1))
        .padding(.horizontal, 14)
    }
}

/// A page or form with a small title: back or close at the left, its own button at the right.
private struct GuideSmallPage<Content: View>: View {
    let title: String
    var leading = "chevron.left"
    var trailing = ""
    var saves = false
    var spot = false
    @ViewBuilder let content: () -> Content
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ZStack {
                Text(title).font(.headline).lineLimit(1).padding(.horizontal, 54)
                HStack {
                    GuideBarButton(symbol: leading)
                    Spacer(minLength: 0)
                    if !trailing.isEmpty { GuideBarButton(symbol: trailing, saves: saves).guideSpot(spot) }
                }
            }
            content()
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 18).padding(.top, 14)
        .frame(width: GuidePicture.size.width, height: GuidePicture.size.height, alignment: .topLeading)
    }
}

private extension View {
    /// The moon beside an amount, as on the forms.
    func guideMoon() -> some View {
        let size: CGFloat = 76
        return environment(\.amountRoom, size)
            .frame(maxWidth: .infinity, minHeight: size, alignment: .leading)
            .overlay(alignment: .trailing) { MoonFriend(mood: .happy, size: size) }
    }
}

private struct GuideCard<Content: View>: View {
    @ViewBuilder let content: () -> Content
    var body: some View {
        VStack(spacing: 0) { content() }
            .background(IslandTheme.card, in: RoundedRectangle(cornerRadius: YueJiShape.card, style: .continuous))
    }
}

private struct GuideRow: View {
    let title: String
    var detail = ""
    var value = ""
    var ink: Color? = nil
    var symbol = ""
    var color: Color = IslandPalette.pebble
    var arrow = false
    /// The first row of its card, without a line above.
    var first = false
    /// A record's tile is larger than that of a row which only leads somewhere.
    private var tile: CGFloat { detail.isEmpty ? 34 : 44 }
    private var inset: CGFloat { symbol.isEmpty ? 16 : 28 + tile }
    var body: some View {
        HStack(spacing: 12) {
            if !symbol.isEmpty { IslandIconTile(symbol: symbol, color: color, size: tile) }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body.weight(detail.isEmpty ? .regular : .semibold)).lineLimit(1).minimumScaleFactor(0.8)
                if !detail.isEmpty { Text(detail).font(.footnote).foregroundStyle(IslandTheme.quiet).lineLimit(1).minimumScaleFactor(0.8) }
            }
            Spacer(minLength: 8)
            if !value.isEmpty {
                Text(value).font(.body.weight(ink == nil ? .regular : .semibold)).monospacedDigit()
                    .foregroundStyle(ink ?? IslandTheme.quiet).lineLimit(1)
            }
            if arrow { RowChevron() }
        }
        .padding(.horizontal, 16).padding(.vertical, 11)
        .overlay(alignment: .top) { if !first { Divider().padding(.leading, inset) } }
    }
}

/// The wide soft button at the end of a form.
private struct GuideWideButton: View {
    let title: String
    var body: some View {
        Text(title).font(.body.weight(.semibold)).foregroundStyle(IslandTheme.accent)
            .frame(maxWidth: .infinity).padding(.vertical, 14)
            .background(IslandTheme.accent.opacity(0.13), in: Capsule())
    }
}

private struct GuideCaption: View {
    let text: String
    var body: some View { Text(text).font(.subheadline.weight(.medium)).foregroundStyle(IslandTheme.quiet).lineLimit(1) }
}

private struct GuideHeading: View {
    let text: String
    var body: some View { Text(text).font(.title3.weight(.bold)).lineLimit(1) }
}

/// The month a page is about, as its capsule shows it.
private struct GuideMonth: View {
    private static let shown: Date = Calendar.app.date(from: DateComponents(year: 2026, month: 12, day: 1)) ?? Date(timeIntervalSince1970: 1_796_083_200)
    var body: some View { MonthPicker(month: .constant(Self.shown)) }
}

/// The top of the Overview: the month, what was spent in it, and the moon beside both.
private struct GuideHero: View {
    let mood: MoonMood
    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                GuideMonth().padding(.bottom, 2)
                GuideCaption(text: tr("我的消费", "My spending", "Belanja saya"))
                HeroAmount(cents: 64_250, size: 42, rolls: false)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            MoonFriend(mood: mood, size: 96)
        }
    }
}

/// What today came to and what is left of it, as the Overview's first card says it.
private struct GuideToday: View {
    private func figure(_ title: String, _ cents: Int, side: HorizontalAlignment) -> some View {
        VStack(alignment: side, spacing: 2) {
            GuideCaption(text: title)
            Text(money(cents)).font(.headline).monospacedDigit()
        }
    }
    var body: some View {
        HStack {
            figure(tr("今日消费", "Spent today", "Belanja hari ini"), 2_140, side: .leading)
            Spacer(minLength: 8)
            figure(tr("今天还可花", "Left today", "Baki hari ini"), 3_458, side: .trailing)
        }
    }
}

/// The sample payments, the same ones from picture to picture.
private enum GuideEntry {
    static let food = "餐饮"
    static let shopping = "购物"
    static let transport = "交通"
    static let bills = "账单"
    static func symbol(_ category: String) -> String { Ledger().categorySymbol(category) }
    static func tint(_ category: String) -> Color { Ledger().categoryTint(category) }
    static func spent(_ cents: Int) -> String { AccountDirection.outgoing.formattedAmount(cents) }
}

private struct GuidePaymentRow: View {
    let shop: String
    let category: String
    let detail: String
    let cents: Int
    var first = false
    var body: some View {
        GuideRow(title: shop, detail: categoryLabel(category) + " · " + detail, value: GuideEntry.spent(cents), ink: IslandPalette.coral,
                 symbol: GuideEntry.symbol(category), color: GuideEntry.tint(category), first: first)
    }
}

// MARK: - Overview

private struct GuideOverview: View {
    let scene: GuideScene
    private var spot: GuideBarSpot? { scene == .overviewAdd ? .trailing : (scene == .overviewGear ? .leading : nil) }
    private static let ribbon = CategoryRibbonParts(totals: [GuideEntry.food: 24_000, GuideEntry.shopping: 18_250, GuideEntry.transport: 12_000, GuideEntry.bills: 10_000])
    var body: some View {
        // The tiles and what waits stand further down, so the page has moved up a little for them.
        GuideTabPage(title: tr("概览", "Overview", "Ringkasan"), tab: 0, leading: "gearshape", chip: 12, trailing: ["plus"], spot: spot, large: spot != nil) {
            GuideHero(mood: .happy)
            CategoryRibbon(content: Self.ribbon, color: { GuideEntry.tint($0) })
            switch scene {
            case .overviewScan:
                QuickActionBar {
                    QuickActionButton(title: tr("扫描收据", "Scan receipt", "Imbas resit"), symbol: "doc.viewfinder", tint: IslandPalette.lagoon) {}
                        .guideSpot()
                    QuickActionButton(title: tr("记收入", "Income", "Pendapatan"), symbol: "arrow.down.left", tint: IncomeStyle.tint) {}
                    QuickActionButton(title: tr("转账", "Transfer", "Pindah wang"), symbol: "arrow.left.arrow.right", tint: IslandPalette.sky) {}
                    QuickActionButton(title: tr("储蓄目标", "Savings", "Simpanan"), symbol: "target", tint: IslandPalette.berry) {}
                }
                .padding(.top, 2)
            case .overviewWaiting:
                DashboardSectionHeader(title: tr("待处理", "To review", "Untuk disemak")).padding(.horizontal, 16).padding(.top, 6)
                GuideCard {
                    GuideRow(title: "Amy", detail: "TNG · " + tr("需要确认", "Needs review", "Perlu semakan"), value: AccountDirection.incoming.formattedAmount(1_000), ink: IslandPalette.mint,
                             symbol: "arrow.down.left", color: IslandPalette.mint, arrow: true, first: true)
                }
                .guideSpot()
            default:
                GuideCard { GuideToday().padding(.horizontal, 18).padding(.vertical, 16) }
            }
        }
    }
}

// MARK: - A star for each day

/// The day's question on the Overview, the star at the top, and the month as a path of stars.
private struct GuideStars: View {
    let scene: GuideScene
    private static let places: [CGPoint] = [CGPoint(x: 112, y: 32), CGPoint(x: 64, y: 106), CGPoint(x: 118, y: 186), CGPoint(x: 222, y: 262), CGPoint(x: 268, y: 342)]
    /// Monday, 21 December 2026.
    private static let first: Int = DayNumber.of(year: 2026, month: 12, day: 21)
    private var asks: Bool { scene == .starQuestion }

    private var overview: some View {
        let week: [DayStar] = [.written, .written, .quiet, .written, .written, asks ? .open : .written, .ahead]
        return GuideTabPage(title: tr("概览", "Overview", "Ringkasan"), tab: 0, leading: "gearshape", chip: asks ? 11 : 12, trailing: ["plus"], spot: asks ? nil : .chip, large: false) {
            GuideHero(mood: asks ? .curious : .proud)
            VStack(alignment: .leading, spacing: 14) {
                if asks {
                    Text(StarWords.question).font(.title3.weight(.bold)).lineLimit(1).minimumScaleFactor(0.8)
                    HStack(spacing: 10) {
                        AnswerPill(title: StarWords.addIt, gold: false) {}
                        AnswerPill(title: StarWords.nothingToday, gold: true) {}.guideSpot()
                    }
                } else {
                    GuideToday()
                }
                WeekStars(week: week, place: 5).padding(.horizontal, -8)
            }
            .padding(.horizontal, 18).padding(.vertical, 16)
            .background(IslandTheme.card, in: RoundedRectangle(cornerRadius: YueJiShape.card, style: .continuous))
        }
    }

    @ViewBuilder private func day(_ index: Int) -> some View {
        let last: Bool = index == Self.places.count - 1
        // The one in the middle was missed.
        let missing: Bool = index == 2
        let disc: CGFloat = last ? 76 : 60
        let place: CGPoint = Self.places[index]
        let onRight: Bool = place.x < 168
        let away: CGFloat = disc / 2 + (last ? 18 : 12) + 55
        ZStack {
            if missing {
                Circle().strokeBorder(Color.primary.opacity(0.2), style: StrokeStyle(lineWidth: 2.5))
                Image(systemName: "plus").font(.title3.weight(.semibold)).foregroundStyle(Color.primary.opacity(0.36))
            } else {
                Circle().fill(IslandTheme.card)
                GoldStar().frame(width: last ? 44 : 36, height: last ? 50 : 41)
            }
        }
        .frame(width: disc, height: disc)
        .background { if last { Circle().stroke(StarGold.middle, lineWidth: 4).frame(width: 88, height: 88) } }
        .guideSpot(missing)
        .position(place)
        VStack(alignment: onRight ? .leading : .trailing, spacing: 1) {
            Text(last ? tr("今天", "Today", "Hari ini") : StarWords.shortDay(Self.first + index)).font(.subheadline.weight(.bold))
            if missing { Text(tr("漏了", "Missing", "Tertinggal")).font(.footnote).foregroundStyle(IslandTheme.quiet) }
        }
        .lineLimit(1)
        .frame(width: 110, alignment: onRight ? .leading : .trailing)
        .position(x: onRight ? place.x + away : place.x - away, y: place.y)
    }
    private var path: some View {
        let thread = StrokeStyle(lineWidth: 6, lineCap: .round)
        return GuideSmallPage(title: tr("星星之路", "Star path", "Laluan bintang")) {
            ZStack(alignment: .topLeading) {
                StarRoad(points: Self.places).stroke(Color.primary.opacity(0.06), style: StrokeStyle(lineWidth: 14, lineCap: .round, lineJoin: .round))
                StarRoad(points: Self.places, stretch: 0...1).stroke(StarGold.thread, style: thread)
                StarRoad(points: Self.places, stretch: 3...4).stroke(StarGold.thread, style: thread)
                ForEach(0..<Self.places.count, id: \.self) { day($0) }
                MoonFriend(mood: .happy, size: 84).position(x: 60, y: 316)
            }
            .frame(width: 336, height: 396, alignment: .topLeading)
        }
    }
    var body: some View {
        if scene == .starPath { path } else { overview }
    }
}

// MARK: - The entry form

private struct GuideEntryForm: View {
    private static let categories: [String] = [GuideEntry.food, GuideEntry.transport, GuideEntry.shopping, GuideEntry.bills]
    var body: some View {
        GuideSmallPage(title: tr("新增账目", "New entry", "Rekod baharu"), leading: "xmark", trailing: "checkmark", saves: true, spot: true) {
            EntryAmountRow(amount: "18.00", currency: "MYR") { Text(verbatim: "18.00") }.guideMoon()
            HStack(alignment: .top, spacing: 4) {
                ForEach(Self.categories, id: \.self) { key in
                    ChoiceTile(title: categoryLabel(key), symbol: GuideEntry.symbol(key), color: GuideEntry.tint(key), chosen: key == GuideEntry.food)
                }
            }
            GuideCard {
                GuideRow(title: "Lunch Cafe", first: true)
                VStack(alignment: .leading, spacing: 9) {
                    Text(tr("付款账户", "Paid from", "Dibayar daripada"))
                    HStack(spacing: 8) {
                        AccountChip(name: "TNG eWallet", identity: BankIdentity.of(name: "TNG eWallet"), chosen: true)
                        AccountChip(name: "Maybank", identity: BankIdentity.of(name: "Maybank"), chosen: false)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16).padding(.vertical, 12)
                .overlay(alignment: .top) { Divider().padding(.leading, 16) }
                GuideRow(title: tr("日期", "Date", "Tarikh"), value: tr("今天", "Today", "Hari ini"))
            }
        }
    }
}

// MARK: - Ledger

private struct GuideLedger: View {
    let scene: GuideScene
    private static let days: [CGFloat] = [0.4, 0.1, 0.2, 0.9, 0.6, 0.2, 0.1, 0.1, 0.2, 0.4, 0.5, 1, 0.5, 0.4, 0.5, 0.2, 0, 0.1, 0.1, 0.6, 0.2, 0.3, 0.1, 0.2]
    private var search: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(IslandTheme.quiet)
            if scene == .ledgerSearch { Text(verbatim: "Sushi") }
            else { Text(tr("商户、分类、姓名或金额", "Merchant, category, person or amount", "Peniaga, kategori, nama atau amaun")).foregroundStyle(IslandTheme.quiet).lineLimit(1).minimumScaleFactor(0.8) }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14).frame(height: 42)
        .background(Capsule().fill(Color.primary.opacity(0.07)))
        .guideSpot(scene == .ledgerSearch)
    }
    private func bar(_ index: Int) -> some View {
        let past: Bool = index < Self.days.count
        let height: CGFloat = past ? max(3, 38 * Self.days[index]) : 2
        let strength: Double = past ? (index == 19 ? 1 : 0.35) : 0
        return Capsule().fill(past ? IslandTheme.accent.opacity(strength) : Color.primary.opacity(0.15))
            .frame(height: height).frame(maxWidth: .infinity)
    }
    private var month: some View {
        VStack(alignment: .leading, spacing: 4) {
            GuideMonth()
            GuideCaption(text: tr("12 月 20 日 星期日", "Sunday, 20 December", "Ahad, 20 Disember"))
            HeroAmount(cents: 4_590, size: 34, rolls: false)
            HStack(alignment: .bottom, spacing: 3) { ForEach(0..<31, id: \.self) { bar($0) } }
                .frame(height: 40, alignment: .bottom)
                // It ends on the bar whose day is shown.
                .guideSpot(slide: 0.12...0.63)
        }
    }
    private var chips: some View {
        ChipRow {
            HStack(spacing: 8) {
                ForEach(["", GuideEntry.food, GuideEntry.transport, GuideEntry.shopping], id: \.self) { key in
                    chip(key).guideSpot(key == GuideEntry.food)
                }
            }
        }
    }
    private func chip(_ category: String) -> some View {
        let chosen: Bool = category == GuideEntry.food
        return HStack(spacing: 6) {
            if !category.isEmpty {
                Image(systemName: GuideEntry.symbol(category)).font(.footnote.weight(.semibold)).foregroundStyle(GuideEntry.tint(category))
            }
            Text(category.isEmpty ? tr("全部", "All", "Semua") : categoryLabel(category))
                .font(.subheadline.weight(chosen ? .semibold : .medium)).lineLimit(1)
        }
        .modifier(ChipShape(chosen: chosen))
    }
    @ViewBuilder private var rows: some View {
        switch scene {
        case .entrySaved:
            GuideCaption(text: tr("今天", "Today", "Hari ini"))
            GuideCard {
                GuideRow(title: "Lunch Cafe", detail: categoryLabel(GuideEntry.food) + " · 12:30 PM", value: GuideEntry.spent(1_800), ink: IslandPalette.coral,
                         symbol: GuideEntry.symbol(GuideEntry.food), color: GuideEntry.tint(GuideEntry.food), first: true)
                    .background(IslandPalette.mint.opacity(0.13), in: RoundedRectangle(cornerRadius: YueJiShape.card, style: .continuous))
                    .guideSpot()
                GuidePaymentRow(shop: "Grab", category: GuideEntry.transport, detail: "8:05 AM", cents: 1_200)
                GuidePaymentRow(shop: "99 Speedmart", category: GuideEntry.shopping, detail: "7:40 AM", cents: 2_360)
            }
        case .ledgerSearch:
            GuideCard {
                GuidePaymentRow(shop: "Sushi King", category: GuideEntry.food, detail: tr("12 月 16 日", "16 Dec", "16 Dis"), cents: 9_600, first: true)
                GuidePaymentRow(shop: "Sushi Mentai", category: GuideEntry.food, detail: tr("12 月 2 日", "2 Dec", "2 Dis"), cents: 3_480)
            }
        case .ledgerCategory:
            GuideCard {
                GuidePaymentRow(shop: "Lunch Cafe", category: GuideEntry.food, detail: tr("今天", "Today", "Hari ini"), cents: 1_800, first: true)
                GuidePaymentRow(shop: "Tealive", category: GuideEntry.food, detail: tr("昨天", "Yesterday", "Semalam"), cents: 1_190)
                GuidePaymentRow(shop: "Sushi King", category: GuideEntry.food, detail: tr("12 月 16 日", "16 Dec", "16 Dis"), cents: 9_600)
            }
        default:
            GuideCard { GuidePaymentRow(shop: "Jaya Grocer", category: GuideEntry.shopping, detail: "6:20 PM", cents: 4_590, first: true) }
        }
    }
    var body: some View {
        GuideTabPage(title: tr("账本", "Ledger", "Lejar"), tab: 1, leading: "line.3.horizontal.decrease", trailing: ["ellipsis", "plus"]) {
            if scene == .ledgerSearch || scene == .ledgerCategory { search }
            if scene == .ledgerDays { month }
            if scene == .ledgerCategory { chips }
            rows
        }
    }
}

// MARK: - A receipt

private struct GuideReceipt: View {
    let scene: GuideScene
    private struct Item: Identifiable {
        let id: String
        let cents: Int
        let eaters: Set<String>
    }
    private static let items: [Item] = [
        Item(id: "Nasi Lemak", cents: 1_200, eaters: ["Amy"]), Item(id: "Roti Canai", cents: 450, eaters: ["Me"]), Item(id: "Satay", cents: 1_800, eaters: ["Me", "Amy", "Ben"]),
    ]
    private var me: String { tr("我", "Me", "Saya") }
    private func name(_ person: String) -> String { person == "Me" ? me : person }
    private func face(_ person: String, on: Bool, size: CGFloat = 38) -> some View {
        VStack(spacing: 3) {
            IslandAvatar(name: name(person), size: size).opacity(on ? 1 : 0.35)
                .overlay(alignment: .bottomTrailing) {
                    if on {
                        Image(systemName: "checkmark.circle.fill").font(.system(size: 15, weight: .bold))
                            .foregroundStyle(Color.white, IslandTheme.accent)
                    }
                }
            Text(name(person)).font(.caption2.weight(.medium)).foregroundStyle(on ? Color.primary : IslandTheme.quiet)
        }
        .frame(width: 48)
    }
    private func itemRow(_ item: Item) -> some View {
        let first: Bool = item.id == Self.items.first?.id
        return VStack(alignment: .leading, spacing: 8) {
            HStack { Text(item.id); Spacer(minLength: 8); Text(money(item.cents)).monospacedDigit().foregroundStyle(IslandTheme.quiet) }
            HStack(spacing: 6) {
                ForEach(["Me", "Amy", "Ben"], id: \.self) { person in
                    face(person, on: item.eaters.contains(person)).guideSpot(first && person == "Amy")
                }
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 11)
        .overlay(alignment: .top) { if !first { Divider().padding(.leading, 16) } }
    }
    private var paper: some View {
        VStack(alignment: .leading, spacing: 9) {
            Capsule().fill(Color.primary.opacity(0.28)).frame(width: 92, height: 8).frame(maxWidth: .infinity)
            ForEach(0..<5, id: \.self) { line in
                HStack {
                    Capsule().fill(Color.primary.opacity(0.14)).frame(width: line % 2 == 0 ? 86 : 64, height: 6)
                    Spacer(minLength: 0)
                    Capsule().fill(Color.primary.opacity(0.14)).frame(width: 26, height: 6)
                }
            }
            Divider()
            HStack {
                Capsule().fill(Color.primary.opacity(0.28)).frame(width: 44, height: 8)
                Spacer(minLength: 0)
                Capsule().fill(Color.primary.opacity(0.28)).frame(width: 40, height: 8)
            }
        }
        .padding(18).frame(width: 190)
        .background(IslandTheme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .rotationEffect(.degrees(-3))
        .frame(maxWidth: .infinity).padding(.vertical, 12)
    }
    var body: some View {
        GuideSmallPage(title: tr("收据分账", "Receipt split", "Bahagi resit")) {
            switch scene {
            case .receiptChoose:
                paper
                QuickActionBar {
                    QuickActionButton(title: tr("扫描收据", "Scan receipt", "Imbas resit"), symbol: "doc.viewfinder", tint: IslandPalette.lagoon) {}.guideSpot()
                    QuickActionButton(title: tr("选择照片", "Choose photo", "Pilih foto"), symbol: "photo.fill", tint: IslandPalette.sky) {}
                }
            case .receiptCheck:
                GuideCard {
                    GuideRow(title: tr("商家名称", "Merchant name", "Nama peniaga"), value: "Restoran Ali", first: true)
                    GuideRow(title: tr("消费日期", "Receipt date", "Tarikh resit"), value: tr("12 月 24 日", "24 Dec", "24 Dis"))
                }
                GuideCard {
                    GuideRow(title: tr("商品小计", "Items subtotal", "Subjumlah item"), value: money(3_450), first: true)
                    GuideRow(title: "SST 6%", value: money(207))
                    GuideRow(title: tr("服务费", "Service charge", "Caj perkhidmatan"), value: money(345))
                    GuideRow(title: tr("实付总额", "Paid total", "Jumlah akhir"), value: money(4_002), ink: .primary).guideSpot()
                }
            case .receiptItems:
                GuideCard { ForEach(Self.items) { itemRow($0) } }
            default:
                GuideHeading(text: tr("每人应付", "Each person pays", "Bayaran setiap orang"))
                GuideCard {
                    share("Me", cents: 1_218, first: true)
                    share("Amy", cents: 2_088)
                    share("Ben", cents: 696)
                }
                Text(tr("税费和服务费按各人的份额分好了。", "Tax and service follow each person's part.", "Cukai dan servis mengikut bahagian setiap orang."))
                    .font(.footnote).foregroundStyle(IslandTheme.quiet).padding(.horizontal, 16)
            }
        }
    }
    private func share(_ person: String, cents: Int, first: Bool = false) -> some View {
        HStack(spacing: 12) {
            IslandAvatar(name: name(person), size: 40)
            Text(name(person)).font(.body.weight(.semibold))
            Spacer(minLength: 8)
            Text(money(cents)).font(.body.weight(.semibold)).monospacedDigit()
        }
        .padding(.horizontal, 16).padding(.vertical, 11)
        .overlay(alignment: .top) { if !first { Divider().padding(.leading, 68) } }
    }
}

// MARK: - A payment and splitting it

private struct GuidePayment: View {
    let scene: GuideScene
    private var me: String { tr("我", "Me", "Saya") }
    private var actions: some View {
        QuickActionBar {
            QuickActionButton(title: tr("分账", "Split", "Bahagi"), symbol: "person.2", tint: IslandPalette.sky) {}.guideSpot()
            QuickActionButton(title: tr("退款", "Refund", "Pulangan"), symbol: "arrow.uturn.backward", tint: IslandPalette.mint) {}
            QuickActionButton(title: tr("报销", "Claim back", "Tuntut"), symbol: "doc.text", tint: IslandPalette.pumpkin) {}
            QuickActionButton(title: tr("再记一笔", "Repeat", "Ulang"), symbol: "plus.square.on.square", tint: IslandPalette.lavender) {}
        }
    }
    private func chip(_ person: String) -> some View {
        HStack(spacing: 6) {
            IslandAvatar(name: person, size: 24)
            Text(person).font(.subheadline.weight(.medium)).lineLimit(1)
        }
        .padding(.leading, 6).padding(.trailing, 12).padding(.vertical, 6)
        .background(Color(uiColor: .tertiarySystemFill), in: Capsule())
    }
    private func part(_ person: String, first: Bool = false) -> some View {
        HStack(spacing: 12) {
            IslandAvatar(name: person, size: 36)
            Text(person)
            Spacer(minLength: 8)
            Text(money(4_800)).font(.body.weight(.semibold)).monospacedDigit()
        }
        .padding(.horizontal, 16).padding(.vertical, 11)
        .overlay(alignment: .top) { if !first { Divider().padding(.leading, 64) } }
    }
    var body: some View {
        if scene == .payment {
            GuideSmallPage(title: tr("账目详情", "Entry details", "Butiran rekod"), trailing: "pencil") {
                VStack(spacing: 6) {
                    IslandIconTile(symbol: GuideEntry.symbol(GuideEntry.food), color: GuideEntry.tint(GuideEntry.food), size: 58)
                    Text(verbatim: "Sushi King").font(.title2.weight(.bold))
                    HeroAmount(cents: 9_600, size: 40, rolls: false)
                    GuideCaption(text: tr("12 月 16 日 星期三", "Wednesday, 16 December", "Rabu, 16 Disember"))
                }
                .frame(maxWidth: .infinity)
                actions
                GuideCard {
                    GuideRow(title: tr("消费分类", "Category", "Kategori"), value: categoryLabel(GuideEntry.food), first: true)
                    GuideRow(title: tr("账户", "Money account", "Akaun wang"), value: "Maybank")
                }
            }
        } else {
            GuideSmallPage(title: tr("分账", "Split", "Bahagi"), leading: "xmark", trailing: "checkmark", saves: true) {
                VStack(alignment: .leading, spacing: 2) {
                    GuideCaption(text: "Sushi King")
                    HeroAmount(cents: 9_600, size: 40, rolls: false)
                }
                HStack(spacing: 8) {
                    chip("Amy").guideSpot()
                    chip("Ben")
                    chip("Chong Wei")
                }
                GuideCard {
                    part(me, first: true)
                    part("Amy")
                }
            }
        }
    }
}

// MARK: - Friends

private struct GuideFriends: View {
    let scene: GuideScene
    private var paid: Bool { scene == .friendsSettled }
    private var pill: some View {
        Text(tr("结算", "Settle", "Selesaikan")).font(.footnote.weight(.semibold)).foregroundStyle(IslandTheme.accent)
            .padding(.horizontal, 12).padding(.vertical, 5)
            .background(IslandTheme.accent.opacity(0.13), in: Capsule())
    }
    private func friend(_ name: String, cents: Int, first: Bool = false, settled: Bool = false) -> some View {
        HStack(spacing: 12) {
            IslandAvatar(name: name, settled: settled)
            VStack(alignment: .leading, spacing: 3) {
                Text(name).font(.headline).guideSpot(first && scene == .friendsOpen)
                Text(settled ? tr("已结清", "Settled", "Selesai") : tr("欠你", "Owes you", "Berhutang kepada anda"))
                    .font(.subheadline).foregroundStyle(IslandTheme.quiet).lineLimit(1).minimumScaleFactor(0.8)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 6) {
                Text(money(settled ? 0 : cents)).font(.headline).monospacedDigit().foregroundStyle(settled ? IslandTheme.quiet : IslandPalette.mint)
                if !settled { pill.guideSpot(first && scene == .friendsSettle) }
            }
            RowChevron()
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .overlay(alignment: .top) { if !first { Divider().padding(.leading, 72) } }
    }
    /// Friends with nothing open are folded away under the others; here the fold is open.
    private var fold: some View {
        HStack(spacing: 8) {
            IslandRowLabel(title: tr("已结清", "Settled", "Selesai"), symbol: "checkmark", color: IslandPalette.mint, value: "1")
            RowChevron().rotationEffect(.degrees(90))
        }
        .padding(.horizontal, 16).padding(.vertical, 9)
        .overlay(alignment: .top) { Divider().padding(.leading, 62) }
    }
    var body: some View {
        GuideTabPage(title: tr("分账", "People", "Orang"), tab: 4, leading: "qrcode", trailing: ["plus"]) {
            VStack(alignment: .leading, spacing: 2) {
                GuideCaption(text: tr("对方还欠你", "Others owe you", "Orang lain berhutang kepada anda"))
                HeroAmount(cents: paid ? 1_800 : 6_600, size: 42, rolls: false)
            }
            GuideCard {
                if paid {
                    friend("Ben", cents: 1_800, first: true)
                    fold
                    friend("Amy", cents: 0, settled: true)
                } else {
                    friend("Amy", cents: 4_800, first: true)
                    friend("Ben", cents: 1_800)
                }
            }
        }
    }
}

private struct GuideFriendPage: View {
    let scene: GuideScene
    var body: some View {
        switch scene {
        case .settleForm:
            GuideSmallPage(title: tr("结算", "Settle", "Selesaikan"), leading: "xmark") {
                VStack(alignment: .leading, spacing: 0) {
                    GuideCaption(text: tr("Amy 付给我", "Amy pays me", "Amy bayar saya"))
                    EntryAmountRow(amount: "48.00", currency: "MYR") { Text(verbatim: "48.00") }
                }.guideMoon()
                GuideCard {
                    VStack(alignment: .leading, spacing: 9) {
                        Text(tr("收款账户", "Goes into", "Masuk ke"))
                        HStack(spacing: 8) {
                            AccountChip(name: "TNG eWallet", identity: BankIdentity.of(name: "TNG eWallet"), chosen: true)
                            AccountChip(name: "Maybank", identity: BankIdentity.of(name: "Maybank"), chosen: false)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 16).padding(.vertical, 11)
                    GuideRow(title: tr("日期", "Date", "Tarikh"), value: tr("今天", "Today", "Hari ini"))
                }
                GuideWideButton(title: tr("确认已收到", "Confirm I was paid", "Sahkan saya sudah dibayar")).guideSpot()
                GuideCard { ticked("Sushi King", detail: tr("12 月 16 日", "16 Dec", "16 Dis"), cents: 4_800) }
            }
        case .friendPage:
            GuideSmallPage(title: tr("对方余额", "Their balance", "Baki setiap orang")) {
                VStack(spacing: 6) {
                    IslandAvatar(name: "Amy", size: 66)
                    Text(verbatim: "Amy").font(.title2.weight(.bold))
                    GuideCaption(text: tr("欠你", "Owes you", "Berhutang kepada anda"))
                    HeroAmount(cents: 4_800, size: 40, rolls: false)
                }
                .frame(maxWidth: .infinity)
                QuickActionBar {
                    QuickActionButton(title: tr("结算", "Settle", "Selesaikan"), symbol: "checkmark", tint: IslandPalette.mint) {}
                    QuickActionButton(title: tr("提醒", "Remind", "Ingatkan"), symbol: "bubble.left.and.text.bubble.right", tint: IslandPalette.sky) {}.guideSpot()
                    QuickActionButton(title: tr("收款码", "My QR", "QR saya"), symbol: "qrcode", tint: IslandPalette.pumpkin) {}
                    QuickActionButton(title: tr("分享账单", "Statement", "Penyata"), symbol: "square.and.arrow.up", tint: IslandPalette.lavender) {}
                }
                GuideCard {
                    GuideRow(title: "Sushi King", detail: tr("欠你", "Owes you", "Berhutang kepada anda") + " · " + tr("12 月 16 日", "16 Dec", "16 Dis"), value: money(4_800), ink: .primary,
                             symbol: GuideEntry.symbol(GuideEntry.food), color: GuideEntry.tint(GuideEntry.food), arrow: true, first: true)
                }
            }
        default:
            GuideSmallPage(title: "Amy") {
                Text(message).font(.body).padding(.horizontal, 16).padding(.vertical, 13)
                    .background(IslandPalette.mint.opacity(0.2), in: UnevenRoundedRectangle(topLeadingRadius: 22, bottomLeadingRadius: 22, bottomTrailingRadius: 6, topTrailingRadius: 22, style: .continuous))
                    .frame(maxWidth: .infinity, alignment: .trailing).padding(.leading, 34)
                HStack(spacing: 10) {
                    IslandAvatar(name: "Amy", size: 34)
                    Text(tr("谢谢，刚转过去了！", "Thanks, just sent it!", "Terima kasih, baru hantar!")).padding(.horizontal, 16).padding(.vertical, 11)
                        .background(IslandTheme.card, in: Capsule())
                }
            }
        }
    }
    private var message: String {
        let hello: String = tr("Hi Amy，提醒一下这些分账：", "Hi Amy, a quick reminder about these:", "Hai Amy, peringatan ringkas tentang:")
        let day: String = tr("12 月 16 日", "16 Dec", "16 Dis")
        let total: String = tr("合计 ", "Total ", "Jumlah ")
        return [hello, "• " + day + " Sushi King " + money(4_800), total + money(4_800), tr("谢谢！", "Thanks!", "Terima kasih!")].joined(separator: "\n")
    }
    private func ticked(_ title: String, detail: String, cents: Int) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "checkmark.circle.fill").font(.title2).foregroundStyle(IslandTheme.accent)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body.weight(.semibold))
                Text(detail).font(.footnote).foregroundStyle(IslandTheme.quiet)
            }
            Spacer(minLength: 8)
            Text(money(cents)).font(.body.weight(.semibold)).monospacedDigit()
        }
        .padding(.horizontal, 16).padding(.vertical, 11)
    }
}

// MARK: - Tools and bills

private struct GuideTools: View {
    let scene: GuideScene
    private func tile(_ route: ToolRoute) -> some View {
        VStack(spacing: 5) {
            IslandIconTile(symbol: route.symbol, color: route.color, size: 46)
            Text(route.title).font(.caption.weight(.medium)).foregroundStyle(IslandTheme.quiet).multilineTextAlignment(.center)
                .lineLimit(TileCaption.lines(route.title)).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
        .guideSpot(route == .recurring && scene == .toolsBills)
    }
    @ViewBuilder private func group(_ title: String, _ routes: [ToolRoute]) -> some View {
        DashboardSectionHeader(title: title).padding(.horizontal, 16).padding(.top, 4)
        GuideCard {
            HStack(alignment: .top, spacing: 4) {
                ForEach(routes) { tile($0) }
                // A group of three keeps the places of a row of four.
                if routes.count == 3 { Color.clear.frame(maxWidth: .infinity, maxHeight: 1) }
            }
            .padding(.horizontal, 8).padding(.vertical, 16)
        }
    }
    var body: some View {
        GuideTabPage(title: tr("工具", "Tools", "Alat"), tab: 2, trailing: ["plus"], large: false) {
            group(tr("记账", "Spending", "Perbelanjaan"), [.receipt, .screenshot, .reimbursements, .recurring])
            group(tr("用车", "Car", "Kereta"), [.parking, .carCosts, .fuel])
        }
    }
}

private struct GuideBills: View {
    let scene: GuideScene
    private var toggle: some View {
        HStack(spacing: 12) {
            Text(tr("到期时自动记一笔支出", "Add an expense automatically when due", "Tambah belanja secara automatik apabila tiba")).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Capsule().fill(IslandPalette.mint).frame(width: 62, height: 28)
                .overlay(alignment: .trailing) { Capsule().fill(Color.white).frame(width: 38, height: 24).padding(2) }
        }
        .padding(.horizontal, 16).padding(.vertical, 13)
    }
    var body: some View {
        if scene == .billsAdd {
            GuideSmallPage(title: tr("账单与订阅", "Bills & subscriptions", "Bil & langganan"), leading: "xmark", trailing: "plus", spot: true) {
                VStack(alignment: .leading, spacing: 2) {
                    GuideCaption(text: tr("本月预计还要付", "Still to pay this month, estimated", "Anggaran perlu dibayar bulan ini"))
                    HeroAmount(cents: 18_400, size: 42, rolls: false)
                }
                GuideCard {
                    GuideRow(title: "Unifi", detail: tr("12 月 28 日", "28 Dec", "28 Dis"), value: money(12_900), ink: .primary, symbol: "repeat", color: IslandPalette.lagoon, arrow: true, first: true)
                    GuideRow(title: "Netflix", detail: tr("12 月 30 日", "30 Dec", "30 Dis"), value: money(5_500), ink: .primary, symbol: "repeat", color: IslandPalette.coral, arrow: true)
                }
            }
        } else {
            GuideSmallPage(title: tr("固定消费", "Recurring expense", "Belanja berulang"), leading: "xmark", trailing: "checkmark", saves: true, spot: true) {
                EntryAmountRow(amount: "129.00", currency: "MYR") { Text(verbatim: "129.00") }.guideMoon()
                GuideCard { GuideRow(title: "Unifi", value: tr("账单", "Bill", "Bil"), first: true) }
                GuideCard {
                    GuideRow(title: tr("付款周期", "Billing cycle", "Kitaran bil"), value: tr("每月", "Monthly", "Bulanan"), first: true)
                    GuideRow(title: tr("日期", "Date", "Tarikh"), value: tr("12 月 28 日", "28 Dec", "28 Dis"))
                }
                GuideCard { toggle }
            }
        }
    }
}

// MARK: - Outside the app

private struct GuideHomeScreen: View {
    let scene: GuideScene
    private var widget: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(tr("今天还可花", "Left today", "Baki hari ini")).font(.caption.weight(.medium)).foregroundStyle(IslandTheme.quiet).lineLimit(1)
                Spacer(minLength: 4)
                Image(systemName: "plus").font(.footnote.weight(.bold)).foregroundStyle(IslandTheme.accent)
                    .frame(width: 28, height: 28).background(IslandTheme.accent.opacity(0.14), in: Circle())
            }
            HeroAmount(cents: 3_458, size: 28, rolls: false).minimumScaleFactor(0.5).lineLimit(1)
            Spacer(minLength: 0)
            Capsule().fill(IslandTheme.accent.opacity(0.18)).frame(height: 6)
                .overlay(alignment: .leading) { Capsule().fill(IslandTheme.accent).frame(width: 74, height: 6) }
            Text(tr("本月剩 ", "Month left ", "Baki bulan ") + money(27_660)).font(.caption2).foregroundStyle(IslandTheme.quiet).lineLimit(1)
        }
        .padding(16).frame(width: 164, height: 164)
        .background(IslandTheme.card, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
    }
    /// The other widget: the moon under its evening sky.
    private var moonWidget: some View {
        ZStack(alignment: .topLeading) {
            MoonFriend(mood: .proud, size: 126)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                .offset(x: 8, y: 8)
            HStack(spacing: 6) {
                GoldStar().frame(width: 20, height: 22.6)
                Text(verbatim: "12").font(.system(size: 30, weight: .bold)).monospacedDigit()
                Text(tr("天", "days", "hari")).font(.subheadline.weight(.semibold)).padding(.top, 2)
            }
        }
        .foregroundStyle(Color.white)
        .padding(14).frame(width: 164, height: 164)
        .background { MoonSky(hour: 21, dark: true, words: [CGRect(x: 0, y: 0, width: 0.82, height: 0.34)]) }
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
    }
    private func app(_ index: Int) -> some View {
        RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white.opacity(0.32)).frame(width: 62, height: 62)
    }
    private func control(_ symbol: String, on: Bool = false) -> some View {
        Circle().fill(on ? Color.white : Color.white.opacity(0.24)).frame(width: 72, height: 72)
            .overlay(Image(systemName: symbol).font(.system(size: 26, weight: .medium)).foregroundStyle(on ? IslandTheme.accent : Color.white))
    }
    private var home: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack(alignment: .top, spacing: 22) {
                widget.guideSpot()
                VStack(spacing: 22) {
                    ForEach(0..<2, id: \.self) { line in HStack(spacing: 22) { ForEach(0..<2, id: \.self) { app($0 + line) } } }
                }
            }
            HStack(alignment: .top, spacing: 22) {
                VStack(spacing: 22) {
                    ForEach(0..<2, id: \.self) { line in HStack(spacing: 22) { ForEach(0..<2, id: \.self) { app($0 + line) } } }
                }
                moonWidget
            }
        }
    }
    private var controls: some View {
        VStack(spacing: 22) {
            HStack(spacing: 22) { control("airplane"); control("wifi"); control("antenna.radiowaves.left.and.right") }
            HStack(spacing: 22) { control("flashlight.off.fill"); control("plus", on: true).guideSpot(); control("timer") }
            Text(tr("记一笔", "Add expense", "Tambah belanja")).font(.headline).foregroundStyle(Color.white)
            HStack(spacing: 22) { control("camera.fill"); control("moon.fill"); control("qrcode.viewfinder") }
        }
    }
    var body: some View {
        ZStack {
            LinearGradient(colors: [IslandPalette.leaf.opacity(0.85), IslandPalette.sky.opacity(0.7), IslandPalette.lavender.opacity(0.7)], startPoint: .topLeading, endPoint: .bottomTrailing)
            if scene == .homeWidget { home } else { controls }
        }
        .frame(width: GuidePicture.size.width, height: GuidePicture.size.height)
    }
}

// MARK: - Automatic recording

/// What a notice was: the tiles of the page that asks.
private struct GuideAnswer: View {
    private static let choices: [String] = ["repayment", "income", "allowance", "reimbursement", "ownTransfer", "ignored"]
    var body: some View {
        GuideSmallPage(title: tr("待确认收款", "Incoming money", "Wang diterima")) {
            VStack(alignment: .leading, spacing: 2) {
                GuideCaption(text: tr("来自 Amy", "From Amy", "Daripada Amy"))
                HeroAmount(cents: 1_000, size: 42, rolls: false)
            }
            GuideCard {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 3), spacing: 14) {
                    ForEach(Self.choices, id: \.self) { id in
                        let answer: PurposeAnswer = PurposeAnswer.answer(id, incoming: true)
                        ChoiceTile(title: answer.title, symbol: answer.symbol, color: answer.color, chosen: id == "repayment").guideSpot(id == "repayment")
                    }
                }
                .padding(.horizontal, 8).padding(.vertical, 16)
            }
            GuideWideButton(title: PurposeAnswer.action("repayment"))
        }
    }
}

/// The five steps in Apple's Shortcuts app. Drawn from its own words, not a picture of it.
private struct GuideShortcut: View {
    let provider: ShortcutSetupProvider
    let step: Int
    private var pay: Bool { provider == .applePay }
    private var action: String {
        pay ? tr("记录 Apple Pay 支出", "Record Apple Pay expense", "Rekod belanja Apple Pay") : tr("记录 TNG 通知", "Record TNG notification", "Rekod notifikasi TNG")
    }
    private var variable: String { tr("输入变量", "Input variable", "Pemboleh ubah") }
    private func line(_ title: String, _ value: String = "", _ symbol: String = "", _ color: Color = IslandPalette.pebble, first: Bool = false) -> some View {
        GuideRow(title: title, value: value, symbol: symbol, color: color, first: first)
    }
    @ViewBuilder private var rows: some View {
        switch step {
        case 0:
            line(tr("快捷指令", "Shortcuts", "Pintasan"), "＋", "square.stack.3d.up.fill", IslandPalette.leaf, first: true)
            line(tr("搜索操作", "Search actions", "Cari tindakan"), "月记 / YueJi", "magnifyingglass")
            line(action, "", "bolt.fill", IslandPalette.lagoon).guideSpot()
        case 1:
            line(tr("编辑", "Edit", "Edit"), tr("自动化", "Automation", "Automasi"), "slider.horizontal.3", first: true)
            line(tr("触发方式", "Trigger", "Pencetus"), pay ? tr("交易", "Transaction", "Transaksi") : tr("通知", "Notification", "Notifikasi"), pay ? "creditcard.fill" : "bell.fill", IslandPalette.coral).guideSpot()
            line(pay ? tr("选择卡片", "Choose card", "Pilih kad") : "App", pay ? "Apple Pay" : "TNG eWallet", pay ? "wallet.pass.fill" : "app.fill", IslandPalette.sky)
        case 2:
            line(action, "", "bolt.fill", IslandPalette.lagoon, first: true)
            line(pay ? tr("金额", "Amount", "Amaun") : tr("通知正文", "Notification body", "Teks notifikasi"), variable).guideSpot()
            line(pay ? tr("商户", "Merchant", "Peniaga") : tr("通知标题", "Notification title", "Tajuk notifikasi"), variable)
            if pay { line(tr("时间", "Time", "Masa"), tr("自动取接收时刻", "Use received time", "Masa diterima")) }
        case 3:
            line(tr("编辑", "Edit", "Edit"), "ⓘ", "slider.horizontal.3", first: true)
            line(tr("锁定时允许运行", "Allow Running When Locked", "Benarkan semasa dikunci"), "", "lock.open.fill", IslandPalette.mint).guideSpot()
            line(tr("系统请求访问月记时", "When access is requested", "Apabila akses diminta"), tr("允许", "Allow", "Benarkan"))
        default:
            line(tr("最近自动记账", "Recent automatic entries", "Rekod automatik terkini"), "", "list.bullet.rectangle.fill", IslandPalette.lagoon, first: true).guideSpot()
            line(pay ? "Apple Pay" : "TNG eWallet", GuideEntry.spent(1_800))
            line(tr("核对金额与商户", "Check amount and merchant", "Semak amaun dan peniaga"), "", "checkmark", IslandPalette.mint)
        }
    }
    var body: some View {
        let last: Bool = step > 3
        GuideSmallPage(title: last ? tr("自动记账", "Automatic recording", "Rekod automatik") : tr("快捷指令", "Shortcuts", "Pintasan")) {
            HStack(spacing: 12) {
                IslandIconTile(symbol: pay ? "creditcard.fill" : "bell.badge.fill", color: pay ? IslandPalette.sky : IslandPalette.lagoon, size: 46)
                VStack(alignment: .leading, spacing: 2) {
                    Text(pay ? "Apple Pay" : "TNG eWallet").font(.title3.weight(.bold))
                    Text(tr("设置示意", "Setup, simplified", "Tetapan ringkas")).font(.footnote).foregroundStyle(IslandTheme.quiet)
                }
            }
            .padding(.top, 6)
            GuideCard { rows }
        }
    }
}

// MARK: - Settings

private struct GuideSettings: View {
    let scene: GuideScene
    private var list: some View {
        GuideSmallPage(title: tr("设置", "Settings", "Tetapan"), leading: "xmark") {
            GuideCard {
                GuideRow(title: tr("外观与语言", "Appearance & language", "Paparan & bahasa"), value: AppLanguage.options.first(where: { $0.id == AppLanguage.code })?.name ?? "English", symbol: "circle.lefthalf.filled", color: IslandPalette.lavender, arrow: true, first: true)
                    .guideSpot(scene == .settingsAppearance)
                GuideRow(title: tr("提醒与通知", "Reminders & notifications", "Peringatan & notifikasi"), symbol: "bell.fill", color: IslandPalette.pumpkin, arrow: true)
            }
            GuideCard {
                GuideRow(title: tr("自动记账", "Automatic recording", "Rekod automatik"), symbol: "bolt.fill", color: IslandPalette.lagoon, arrow: true, first: true)
                GuideRow(title: tr("消费分类", "Spending categories", "Kategori belanja"), symbol: "square.grid.2x2.fill", color: IslandPalette.sky, arrow: true)
            }
            GuideCard {
                GuideRow(title: tr("备份与导出", "Backups & export", "Sandaran & eksport"), symbol: "externaldrive.fill", color: IslandPalette.lavender, arrow: true, first: true)
                    .guideSpot(scene == .settingsBackup)
            }
        }
    }
    private var look: some View {
        GuideSmallPage(title: tr("外观与语言", "Appearance & language", "Paparan & bahasa")) {
            GuideCard {
                GuideRow(title: tr("语言", "Language", "Bahasa"), value: "English", arrow: true, first: true).guideSpot()
                GuideRow(title: tr("外观", "Appearance", "Paparan"), value: tr("跟随系统", "System default", "Ikut sistem"))
            }
            HStack(spacing: 12) {
                swatch(tr("浅色模式", "Light mode", "Mod cerah"), page: Color(white: 0.95), ink: .black)
                swatch(tr("深色模式", "Dark mode", "Mod gelap"), page: Color(white: 0.09), ink: .white)
            }
        }
    }
    private func swatch(_ title: String, page: Color, ink: Color) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Circle().fill(Color(red: 0.98, green: 0.8, blue: 0.42)).frame(width: 34, height: 34).frame(maxWidth: .infinity, alignment: .trailing)
            Capsule().fill(ink.opacity(0.85)).frame(width: 78, height: 12)
            Capsule().fill(ink.opacity(0.25)).frame(width: 104, height: 8)
            Spacer(minLength: 0)
            Text(title).font(.footnote.weight(.semibold)).foregroundStyle(ink)
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading).frame(height: 168)
        .background(page, in: RoundedRectangle(cornerRadius: YueJiShape.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: YueJiShape.card, style: .continuous).strokeBorder(Color.primary.opacity(0.1), lineWidth: 1))
    }
    private var backup: some View {
        GuideSmallPage(title: tr("备份与导出", "Backups & export", "Sandaran & eksport")) {
            VStack(spacing: 10) {
                Image(systemName: "externaldrive.badge.icloud").font(.system(size: 52, weight: .regular)).foregroundStyle(IslandPalette.sky)
                    .symbolRenderingMode(.hierarchical)
                Text(tr("自动备份", "Automatic backup", "Sandaran automatik")).font(.title3.weight(.bold))
            }
            .frame(maxWidth: .infinity).padding(.vertical, 10)
            GuideWideButton(title: tr("选择备份文件夹", "Choose a backup folder", "Pilih folder sandaran")).guideSpot()
            GuideCard {
                GuideRow(title: "iCloud Drive", detail: tr("推荐", "Recommended", "Disyorkan"), symbol: "icloud.fill", color: IslandPalette.sky, arrow: true, first: true)
            }
        }
    }
    var body: some View {
        switch scene {
        case .appearance: look
        case .backupFolder: backup
        default: list
        }
    }
}
