import SwiftUI

/// One of the four tiles that end the Overview's header: something to write down, or a tool to open. Everybody uses other
/// ones most, so each of the four can be changed: hold a tile there, or a tool in the Tools tab.
enum HomeShortcut: Hashable, Identifiable {
    case income, transfer, automation, tool(ToolRoute)
    static let key = "home.shortcuts.v1"
    static let places = 4
    /// What a long press on the app's icon calls the page of one of them.
    static let destination = "shortcut"
    var id: String {
        switch self {
        case .income: return "income"
        case .transfer: return "transfer"
        case .automation: return "automation"
        case .tool(let route): return route.rawValue
        }
    }
    init?(id: String) {
        switch id {
        case "income": self = .income
        case "transfer": self = .transfer
        case "automation": self = .automation
        default:
            guard let route = ToolRoute(rawValue: id) else { return nil }
            self = .tool(route)
        }
    }

    /// The four everybody starts with.
    static let usual: [HomeShortcut] = [.tool(.receipt), .income, .transfer, .tool(.savings)]
    /// What writes something down; the other groups are the Tools tab's.
    static let recording: [HomeShortcut] = [.income, .transfer, .automation, .tool(.receipt), .tool(.screenshot)]
    struct Group: Identifiable { let id: String; let title: String; let shortcuts: [HomeShortcut] }
    static var groups: [Group] {
        let first = Group(id: "record", title: tr("记一笔", "Write down", "Catat"), shortcuts: recording)
        return [first] + ToolRoute.groups.map { group in
            let rest: [HomeShortcut] = group.routes.map { HomeShortcut.tool($0) }.filter { !recording.contains($0) }
            return Group(id: group.id, title: group.title, shortcuts: rest)
        }
    }
    /// The four that were chosen, in their places. What is unknown or there twice is left out, and what is missing comes from
    /// the usual ones.
    static func chosen(_ stored: String) -> [HomeShortcut] {
        var result: [HomeShortcut] = []
        let kept: [HomeShortcut] = stored.split(separator: ",").compactMap { HomeShortcut(id: String($0)) }
        for shortcut in kept + usual + recording where result.count < places && !result.contains(shortcut) { result.append(shortcut) }
        return result
    }
    /// The four as the Overview shows them. Moving money needs two accounts; until then its place goes to setting up automatic
    /// recording.
    static func shown(_ stored: String, accounts: Int) -> [HomeShortcut] {
        let four: [HomeShortcut] = chosen(stored)
        guard accounts < 2, !four.contains(.automation) else { return four }
        return four.map { $0 == .transfer ? .automation : $0 }
    }
    /// How they are kept once `shortcut` stands on a place. Standing on another one already, the two change places.
    static func putting(_ shortcut: HomeShortcut, at place: Int, in stored: String) -> String {
        var result: [HomeShortcut] = chosen(stored)
        guard result.indices.contains(place) else { return stored }
        if let was = result.firstIndex(of: shortcut) { result[was] = result[place] }
        result[place] = shortcut
        return result == usual ? "" : result.map(\.id).joined(separator: ",")
    }

    /// One or two words, as a tile has room for.
    var name: String {
        switch self {
        case .income: return tr("记收入", "Income", "Pendapatan")
        case .transfer: return tr("转账", "Transfer", "Pindah wang")
        case .automation: return tr("自动记账", "Automation", "Automasi")
        case .tool(.receipt): return tr("扫描收据", "Scan receipt", "Imbas resit")
        case .tool(.savings): return tr("储蓄目标", "Savings", "Simpanan")
        case .tool(.screenshot): return tr("导入截图", "Screenshot", "Import skrin")
        case .tool(.recurring): return tr("账单与订阅", "Bills", "Bil")
        case .tool(.reimbursements): return tr("报销", "Claims", "Tuntutan")
        case .tool(.forecast): return tr("月底预测", "Forecast", "Ramalan")
        case .tool(.health): return tr("财务健康", "Money health", "Kesihatan")
        case .tool(.taxRelief): return tr("扣税整理", "Tax relief", "Cukai")
        case .tool(let route): return route.title
        }
    }
    var symbol: String {
        switch self {
        case .income: return "arrow.down.left"
        case .transfer: return "arrow.left.arrow.right"
        case .automation: return "bolt.fill"
        case .tool(let route): return route.symbol
        }
    }
    var tint: Color {
        switch self {
        case .income: return IncomeStyle.tint
        case .transfer, .automation: return IslandPalette.sky
        case .tool(let route): return route.color
        }
    }
    /// On the Overview.
    var identifier: String { self == .income ? "overview.recordIncome" : "overview." + id }
    /// Its page in a sheet of its own. Income and a transfer have a form instead (`IconShortcut`).
    @MainActor @ViewBuilder var page: some View {
        switch self {
        case .automation: AutomationSetupView()
        // Amounts hidden on the Overview stay hidden here.
        case .tool(let route): route.page(month: Date(), hidden: UserDefaults.standard.bool(forKey: "hideOverviewAmounts"))
        case .income, .transfer: EmptyView()
        }
    }
}

/// Which place is being changed, for the sheet that opens over the Overview.
struct ShortcutPlace: Identifiable { let id: Int }

/// The four shortcuts and everything that can take their place. The ring marks the place that is being filled; a tap on a
/// tile below puts it there and the ring moves on, so all four can be chosen in four taps.
struct HomeShortcutsView: View {
    /// In a sheet of its own it can be closed.
    var closes = false
    @State private var place: Int
    @AppStorage(HomeShortcut.key) private var stored = ""
    @EnvironmentObject private var model: LedgerModel
    @Environment(\.locale) private var uiLocale
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @Namespace private var glide

    init(place: Int = 0, closes: Bool = false) {
        self.closes = closes
        _place = State(initialValue: min(max(place, 0), HomeShortcut.places - 1))
    }
    private var shown: [HomeShortcut] { HomeShortcut.shown(stored, accounts: model.ledger.bankAccounts.count) }
    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 4, alignment: .top), count: typeSize.isAccessibilitySize ? 2 : 4)
    }

    var body: some View {
        let _ = uiLocale.identifier
        let four: [HomeShortcut] = shown
        List {
            Section {
                QuickActionBar {
                    ForEach(Array(four.enumerated()), id: \.element) { index, shortcut in seat(shortcut, index) }
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            } footer: {
                FootNote(tr("点一个位置，再选要放在那里的。长按概览上的按钮，也会来到这里。在主屏幕按住 MoneyTrack 的图标，前三个也在。", "Tap a place, then choose what stands there. Holding a tile on the Overview brings you here too. The first three are also there when you hold the app's icon.", "Ketik satu tempat, kemudian pilih isinya. Menekan lama jubin di Ringkasan juga membawa anda ke sini. Tiga yang pertama juga muncul apabila anda menekan lama ikon app."))
            }
            ForEach(HomeShortcut.groups) { group in
                Section {
                    LazyVGrid(columns: columns, spacing: 14) {
                        ForEach(group.shortcuts) { shortcut in choice(shortcut, on: four.contains(shortcut)) }
                    }
                    .padding(.horizontal, -8).padding(.vertical, 6)
                } header: {
                    DashboardSectionHeader(title: group.title)
                }
            }
            if !stored.isEmpty {
                Section {
                    ActionRow(title: tr("恢复默认", "Back to the usual four", "Kembali kepada empat asal"), symbol: "arrow.counterclockwise", color: IslandPalette.pebble) {
                        FeedbackHaptics.selection()
                        withAnimation(reduceMotion ? nil : YueJiMotion.pop) { stored = ""; place = 0 }
                    }
                    .accessibilityIdentifier("shortcuts.usual")
                }
            }
        }
        .yuejiListSurface()
        .navigationTitle(tr("概览快捷方式", "Overview shortcuts", "Pintasan Ringkasan"))
        .toolbar {
            if closes {
                ToolbarItem(placement: .cancellationAction) { Button(tr("完成", "Done", "Selesai"), systemImage: "xmark") { dismiss() } }
            }
        }
        .animation(reduceMotion ? nil : YueJiMotion.pop, value: stored)
    }
    /// One of the four, with the ring around it while it is being changed.
    private func seat(_ shortcut: HomeShortcut, _ index: Int) -> some View {
        let lit: Bool = index == place
        return Button {
            FeedbackHaptics.selection()
            withAnimation(reduceMotion ? nil : YueJiMotion.pop) { place = index }
        } label: {
            QuickActionLabel(title: shortcut.name, symbol: shortcut.symbol, tint: shortcut.tint)
                .padding(.vertical, 8).padding(.horizontal, typeSize.isAccessibilitySize ? 10 : 2)
                .background {
                    if lit {
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .strokeBorder(IslandTheme.accent, lineWidth: 2.5)
                            .matchedGeometryEffect(id: "ring", in: glide)
                    }
                }
        }
        .buttonStyle(TilePressStyle())
        .transition(reduceMotion ? .opacity : .scale(scale: 0.5).combined(with: .opacity))
        .accessibilityLabel(tr("位置 \(index + 1)", LocalizedPhrase("Place \(index + 1)"), "Tempat \(index + 1)") + ", " + shortcut.name)
        .accessibilityAddTraits(lit ? .isSelected : [])
        .accessibilityIdentifier("shortcuts.place." + String(index + 1))
    }
    private func choice(_ shortcut: HomeShortcut, on: Bool) -> some View {
        Button {
            // Four places, four notes, each higher than the one before.
            Feedback.slide(Double(place) / Double(HomeShortcut.places - 1))
            withAnimation(reduceMotion ? nil : YueJiMotion.pop) {
                stored = HomeShortcut.putting(shortcut, at: place, in: stored)
                place = (place + 1) % HomeShortcut.places
            }
        } label: {
            ChoiceTile(title: shortcut.name, symbol: shortcut.symbol, color: shortcut.tint, chosen: on)
        }
        .buttonStyle(TilePressStyle())
        .accessibilityLabel(shortcut.name)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("shortcuts." + shortcut.id)
    }
}

/// What a shortcut opens over the Overview: the page to change them, and the bills.
struct ShortcutSheets: ViewModifier {
    @Binding var changing: ShortcutPlace?
    @Binding var recurring: Bool
    func body(content: Content) -> some View {
        content
            .sheet(item: $changing) { place in
                NavigationStack { HomeShortcutsView(place: place.id, closes: true) }.yuejiSheetSurface().ledgerFeedback(modal: true)
            }
            .sheet(isPresented: $recurring) {
                RecurringView().ledgerFeedback(modal: true).presentationDragIndicator(.visible)
            }
    }
}

/// In a tool's menu in the Tools tab: puts it on the Overview in place of one of the four.
struct PutOnOverview: View {
    let shortcut: HomeShortcut
    let accounts: Int
    @AppStorage(HomeShortcut.key) private var stored = ""
    var body: some View {
        let four: [HomeShortcut] = HomeShortcut.shown(stored, accounts: accounts)
        if four.contains(shortcut) {
            Button {} label: { Label(tr("已在概览上", "On the Overview", "Ada di Ringkasan"), systemImage: "checkmark") }.disabled(true)
        } else {
            Section(tr("放到概览，代替", "Put on the Overview, instead of", "Letak di Ringkasan, menggantikan")) {
                ForEach(Array(four.enumerated()), id: \.element) { index, other in
                    Button {
                        stored = HomeShortcut.putting(shortcut, at: index, in: stored)
                        FeedbackHaptics.play(.landed)
                    } label: { Label(other.name, systemImage: other.symbol) }
                }
            }
        }
    }
}

extension ToolRoute {
    /// The page behind a tool, whether it is opened from Tools or from the Overview. Bills & subscriptions have a sheet instead.
    @MainActor func page(month: Date, hidden: Bool) -> AnyView {
        switch self {
        case .receipt: return AnyView(ReceiptScanView())
        case .screenshot: return AnyView(TransactionScreenshotBatchView())
        case .reimbursements: return AnyView(ReimbursementsView())
        case .recurring: return AnyView(EmptyView())
        case .upcoming: return AnyView(UpcomingView(initialMonth: month))
        case .prices: return AnyView(PriceTrackerView())
        case .parking: return AnyView(ParkingView())
        case .carCosts: return AnyView(CarCostsView())
        case .fuel: return AnyView(FuelSubsidyView())
        case .monthlyReview: return AnyView(MonthlyReviewView(month: MonthlyReviewReminder.previousMonth()))
        case .yearReview: return AnyView(YearReviewView(month: YearReviewDates.opening(month)))
        case .chargeWatch: return AnyView(ChargeWatchView())
        case .duplicates: return AnyView(DuplicateReviewView())
        case .savings: return AnyView(SavingsGoalsView())
        case .challenges: return AnyView(ChallengesView())
        case .debts: return AnyView(DebtPlannerView())
        case .budgetSavings: return AnyView(BudgetSavingsView(initialMonth: month, hidden: hidden))
        case .health: return AnyView(MoneyHealthView())
        case .netWorth: return AnyView(NetWorthView())
        case .forecast: return AnyView(CashForecastView())
        case .market: return AnyView(InvestmentWatchView())
        case .taxRelief: return AnyView(TaxReliefView())
        case .warranties: return AnyView(WarrantiesView())
        case .travel: return AnyView(TravelBooksView())
        }
    }
}

/// Where a tile's page grows from: the tile's icon, not its name.
struct TileZoom { let id: String; let namespace: Namespace.ID }
private struct TileZoomKey: EnvironmentKey { static let defaultValue: TileZoom? = nil }
extension EnvironmentValues {
    var tileZoom: TileZoom? { get { self[TileZoomKey.self] } set { self[TileZoomKey.self] = newValue } }
}
struct TileZoomSource: ViewModifier {
    @Environment(\.tileZoom) private var zoom
    @ViewBuilder func body(content: Content) -> some View {
        if let zoom { content.yuejiZoomSource(id: zoom.id, namespace: zoom.namespace, cornerRadius: 46 * 0.3) } else { content }
    }
}
