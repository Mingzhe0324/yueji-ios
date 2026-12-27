import SwiftUI
import Charts
import PhotosUI
import VisionKit

/// Results worked out from the ledger, kept until the ledger changes or the day turns, so screens that redraw often
/// (Overview, More tools, Tax relief) don't work them out again each time.
@MainActor final class DerivedCache {
    static let shared = DerivedCache()
    private var revision = -1
    private var day = ""
    private var values: [String: Any] = [:]
    func value<T>(_ key: String, revision: Int, compute: () -> T) -> T {
        let now = Date()
        let today: String = BudgetSnapshot.monthKey(now) + "-" + String(Calendar.app.component(.day, from: now))
        if revision != self.revision || today != day {
            values.removeAll(keepingCapacity: true)
            self.revision = revision
            day = today
        }
        // Found first, then cast: a missing value cast straight to an optional type would read as a cached nil.
        if let stored = values[key], let cached = stored as? T { return cached }
        let fresh: T = compute()
        values[key] = fresh
        return fresh
    }
}

private func toolsAlert(_ error: Binding<String?>) -> Binding<Bool> {
    Binding(get: { error.wrappedValue != nil }, set: { if !$0 { error.wrappedValue = nil } })
}

// MARK: - The tools hub

/// Every tool in More tools, each with one home group. One job, one place: upcoming bills live in Bills &
/// subscriptions, duplicates in Charge watch and budget leftovers in Savings goals, so none has a tile of its own.
enum ToolRoute: String, Hashable, Identifiable {
    case receipt, screenshot, reimbursements, recurring, upcoming, prices, travel
    case parking, carCosts, fuel
    case monthlyReview, yearReview, chargeWatch, duplicates
    case savings, challenges, debts, budgetSavings
    case health, netWorth, forecast, market
    case taxRelief, warranties
    var id: String { rawValue }

    static var groups: [ToolGroup] {
        [
            ToolGroup(id: "spending", title: tr("记账", "Spending", "Perbelanjaan"), routes: [.receipt, .screenshot, .reimbursements, .recurring, .prices, .travel]),
            ToolGroup(id: "car", title: tr("用车", "Car", "Kereta"), routes: [.parking, .carCosts, .fuel]),
            ToolGroup(id: "review", title: tr("回顾", "Review", "Semak"), routes: [.monthlyReview, .yearReview, .chargeWatch]),
            ToolGroup(id: "goals", title: tr("目标", "Goals", "Matlamat"), routes: [.savings, .challenges, .debts]),
            ToolGroup(id: "money", title: tr("财务", "Money", "Kewangan"), routes: [.health, .netWorth, .forecast, .market]),
            ToolGroup(id: "tax", title: tr("税务与凭证", "Tax & records", "Cukai & rekod"), routes: [.taxRelief, .warranties]),
        ]
    }
    var title: String {
        switch self {
        case .receipt: return tr("拍收据", "Scan receipt", "Imbas resit")
        case .screenshot: return tr("导入截图", "Import screenshot", "Import skrin")
        case .reimbursements: return tr("报销", "Claims", "Tuntutan")
        case .recurring: return tr("账单与订阅", "Bills & subscriptions", "Bil & langganan")
        case .upcoming: return tr("即将扣款", "Upcoming bills", "Bil akan datang")
        case .prices: return tr("物价追踪", "Price tracker", "Penjejak harga")
        case .travel: return tr("旅行账本", "Travel books", "Buku perjalanan")
        case .parking: return tr("停车助手", "Parking", "Parkir")
        case .carCosts: return tr("用车花费", "Car costs", "Kos kereta")
        case .fuel: return tr("油价补贴", "BUDI95 fuel", "Minyak BUDI95")
        case .monthlyReview: return tr("月度回顾", "Monthly review", "Ulasan bulanan")
        case .yearReview: return tr("年度回顾", "Year in review", "Ulasan tahunan")
        case .chargeWatch: return tr("扣款检查", "Charge watch", "Pemantauan caj")
        case .duplicates: return tr("重复账目", "Duplicates", "Pendua")
        case .savings: return tr("储蓄目标", "Savings goals", "Matlamat simpanan")
        case .challenges: return tr("省钱挑战", "Challenges", "Cabaran")
        case .debts: return tr("还债计划", "Debt payoff", "Bayar hutang")
        case .budgetSavings: return tr("预算结余", "Budget savings", "Baki bajet")
        case .health: return tr("财务健康", "Money health", "Kesihatan kewangan")
        case .netWorth: return tr("净资产", "Net worth", "Nilai bersih")
        case .forecast: return tr("月底预测", "Month-end forecast", "Ramalan bulan")
        case .market: return tr("投资", "Investments", "Pelaburan")
        case .taxRelief: return tr("扣税整理", "Tax relief", "Pelepasan cukai")
        case .warranties: return tr("保修追踪", "Warranties", "Waranti")
        }
    }
    var symbol: String {
        switch self {
        case .receipt: return "doc.viewfinder"
        case .screenshot: return "photo.badge.plus"
        case .reimbursements: return "doc.text.fill"
        case .recurring: return "arrow.triangle.2.circlepath"
        case .upcoming: return "calendar"
        case .prices: return "cart.fill"
        case .travel: return "suitcase.rolling.fill"
        case .parking: return "parkingsign.circle.fill"
        case .carCosts: return "car.fill"
        case .fuel: return "fuelpump.fill"
        case .monthlyReview: return "doc.text.magnifyingglass"
        case .yearReview: return "calendar.badge.clock"
        case .chargeWatch: return "exclamationmark.shield.fill"
        case .duplicates: return "doc.on.doc.fill"
        case .savings: return "target"
        case .challenges: return "flame.fill"
        case .debts: return "creditcard.fill"
        case .budgetSavings: return "chart.bar.xaxis"
        case .health: return "heart.text.square.fill"
        case .netWorth: return "scalemass.fill"
        case .forecast: return "chart.line.downtrend.xyaxis"
        case .market: return "chart.line.uptrend.xyaxis"
        case .taxRelief: return "percent"
        case .warranties: return "checkmark.shield.fill"
        }
    }
    var color: Color {
        switch self {
        case .receipt, .screenshot: return IslandPalette.lagoon
        case .reimbursements: return IslandPalette.lavender
        case .recurring, .monthlyReview, .carCosts, .forecast: return IslandPalette.sky
        case .upcoming, .fuel, .challenges, .travel: return IslandPalette.pumpkin
        case .prices, .netWorth, .budgetSavings: return IslandPalette.leaf
        case .parking, .taxRelief: return IslandPalette.mint
        case .yearReview, .warranties: return IslandPalette.lavender
        case .chargeWatch, .debts, .health: return IslandPalette.coral
        case .duplicates, .savings: return IslandPalette.berry
        case .market: return IslandPalette.lagoon
        }
    }
    /// Identifiers kept from the earlier list so tests and guides still find them.
    var identifier: String {
        switch self {
        case .fuel: return "tools.fuelSubsidy"
        case .prices: return "tools.priceTracker"
        case .debts: return "tools.debtPayoff"
        case .health: return "tools.moneyHealth"
        default: return "tools." + rawValue
        }
    }
}

/// One group of tools in the hub.
struct ToolGroup: Identifiable {
    let id: String
    let title: String
    let routes: [ToolRoute]
}

/// The tile a tool was opened from, so its page grows out of that tile and returns to it. The same tool can be both at
/// a glance and in the grid.
struct ToolOpening: Hashable, Identifiable {
    enum Tile: String { case glance, grid }
    let route: ToolRoute
    var tile: Tile = .grid
    var id: String { tile.rawValue + "." + route.rawValue }
}

/// A tool in the hub grid, as tinted and as large as a category in the entry form: its icon over its name.
struct ToolTile: View {
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    let route: ToolRoute
    /// A short live figure under the name, such as "3 dearer".
    var badge: String? = nil
    /// The page opens out of the icon.
    let namespace: Namespace.ID
    /// Its place on the page, for the icons landing one after another the first time Tools opens.
    var order = 0
    var body: some View {
        VStack(spacing: 5) {
            IslandIconTile(symbol: route.symbol, color: route.color, size: 46)
                .yuejiZoomSource(id: ToolOpening(route: route).id, namespace: namespace, cornerRadius: 46 * 0.3)
                .modifier(IconArrival(entrance: .tools, order: order))
                .accessibilityHidden(true)
            Text(route.title)
                .font(.caption.weight(.medium))
                .foregroundStyle(Color.secondary)
                .multilineTextAlignment(.center)
                .lineLimit(TileCaption.lines(route.title))
                .minimumScaleFactor(0.8)
            if let badge {
                Text(badge)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(route.color)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .contentTransition(reduceMotion ? .identity : .numericText())
                    .transition(.opacity)
            }
        }
        .animation(reduceMotion ? nil : YueJiMotion.content, value: badge)
        .frame(maxWidth: .infinity, alignment: .top)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// The first time a tab opens, the pictures on it land one after another: the tools' icons, the friends' faces. The words
/// are there from the first frame, so nothing waits. Later visits, and what is scrolled to, show everything at once.
struct IconArrival: ViewModifier {
    let entrance: Entrance
    /// Seconds after the page's first picture.
    let after: Double
    @State private var landed: Bool
    @MainActor init(entrance: Entrance, order: Int) {
        let after: Double = entrance == .tools ? Double(min(order, 16)) * 0.024 : Double(min(order, 7)) * 0.06
        self.entrance = entrance
        self.after = after
        _landed = State(initialValue: entrance.missed(after) || ElegantMotion.allowed(YueJiMotion.entrance) == nil)
    }
    func body(content: Content) -> some View {
        content
            .scaleEffect(landed ? 1 : 0.62)
            .opacity(landed ? 1 : 0)
            .onAppear {
                guard !landed else { return }
                guard let wait = entrance.wait(after) else { landed = true; return }
                withAnimation(YueJiMotion.entrance.delay(wait)) { landed = true }
            }
    }
}

/// One short live figure under some tools' names in the Tools tab. Tools already shown at a glance (money health,
/// challenges, BUDI95, car costs) are left out, and amounts are left out while the Overview hides them.
enum ToolBadges {
    static func compute(_ ledger: Ledger, now: Date = Date(), chargeDismissed: Set<String>, hideAmounts: Bool, calendar: Calendar = .app) -> [ToolRoute: String] {
        var result: [ToolRoute: String] = [:]
        let tracked: [TrackedItem] = PriceTracker.items(ledger)
        var dearer = 0
        for item in tracked where item.change >= PriceTracker.riseThreshold { dearer += 1 }
        if dearer > 0 {
            result[.prices] = tr("\(dearer) 样变贵", LocalizedPhrase("\(dearer) dearer"), "\(dearer) lebih mahal")
        } else if !tracked.isEmpty {
            let followed: Int = tracked.count
            result[.prices] = tr("追踪 \(followed) 样", LocalizedPhrase("\(followed) followed"), "\(followed) dijejak")
        }
        let soon: Date = now.addingTimeInterval(60 * 86_400)
        var ending = 0
        for record in ledger.warranties where record.expiresAt >= now && record.expiresAt <= soon { ending += 1 }
        if ending > 0 { result[.warranties] = tr("\(ending) 个快到期", LocalizedPhrase("\(ending) ending soon"), "\(ending) hampir tamat") }
        let findings: Int = ChargeWatch.findings(ledger, now: now, dismissed: chargeDismissed).count
        if findings > 0 { result[.chargeWatch] = tr("\(findings) 笔待看", LocalizedPhrase("\(findings) to check"), "\(findings) untuk disemak") }
        var closest: SavingsGoal?
        for goal in ledger.savingsGoals where goal.balance < goal.target {
            if let current = closest, current.progress >= goal.progress { continue }
            closest = goal
        }
        if let closest {
            let percent: Int = closest.percent
            result[.savings] = "\(percent)% · \(closest.name)"
        }
        if calendar.component(.day, from: now) <= 7 {
            result[.monthlyReview] = tr("上个月可查看", "Last month ready", "Bulan lepas sedia")
        }
        // From mid-December to January, the year's story.
        if let year = MoonStory.featuredYear(now, calendar: calendar),
           ledger.expenses.contains(where: { calendar.component(.year, from: $0.date) == year }) {
            let shown: String = String(year)
            result[.yearReview] = tr("\(shown) 年度故事", LocalizedPhrase("\(shown) story ready"), "Kisah \(shown) sedia")
        }
        if !hideAmounts {
            let claimed: Int = ledger.taxReliefTotal(year: calendar.component(.year, from: now))
            if claimed > 0 { result[.taxRelief] = money(claimed) }
            var owed = 0
            for debt in DebtPlanner.debts(ledger) { owed += debt.balance }
            if owed > 0 { result[.debts] = money(owed) }
        }
        return result
    }
}

/// Four live tiles at the top of More tools: money health, the no-spend streak, BUDI95 litres left and this month's
/// car costs. Each has a small picture of its figure (how good, which days, how much is left, against earlier months)
/// and opens its tool.
struct ToolsGlance: View {
    @EnvironmentObject private var model: LedgerModel
    @AppStorage("hideOverviewAmounts") private var hideAmounts = false
    @AppStorage(FuelSubsidy.quotaKey) private var fuelQuota = FuelSubsidy.standardQuota
    @Environment(\.dynamicTypeSize) private var typeSize
    let namespace: Namespace.ID
    let open: (ToolRoute) -> Void
    /// Each tile is where its tool's page opens from.
    private func source(_ route: ToolRoute, _ tile: GlanceTile) -> some View {
        tile.yuejiZoomSource(id: ToolOpening(route: route, tile: .glance).id, namespace: namespace, cornerRadius: YueJiShape.card)
    }
    var body: some View {
        let revision: Int = model.ledgerRevision
        let cache = DerivedCache.shared
        let health: MoneyHealth = cache.value("glance.health|" + AppLanguage.localeID, revision: revision) { model.ledger.moneyHealth() }
        let streak: Int = cache.value("glance.streak", revision: revision) { SpendingChallenges.streak(model.ledger).current }
        let week: [Bool] = cache.value("glance.week", revision: revision) { SpendingChallenges.recentDays(model.ledger) }
        let fuel: FuelQuotaMonth = cache.value("glance.fuel|" + String(fuelQuota), revision: revision) { FuelSubsidy.month(model.ledger, month: Date()) }
        let fuelShare: Double = fuel.quota > 0 ? fuel.left / fuel.quota : 0
        let carMonths: [Int] = cache.value("glance.car", revision: revision) { CarCosts.months(model.ledger).map(\.total) }
        let car: Int = carMonths.last ?? 0
        let healthScore: Int? = health.score
        let healthText: String = healthScore.map { String($0) } ?? "\(health.ready)/\(health.parts.count)"
        let healthCaption: String = Self.healthCaption(healthScore)
        let healthProgress: Double = Self.healthProgress(health)
        let streakText: String = tr("\(streak) 天", LocalizedPhrase("\(streak) days"), "\(streak) hari")
        let columns: [GridItem] = typeSize.isAccessibilitySize
            ? [GridItem(.flexible())]
            : [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]
        LazyVGrid(columns: columns, spacing: 12) {
            Button { open(.health) } label: {
                source(.health, GlanceTile(symbol: "heart.text.square.fill", color: IslandPalette.coral, value: healthText,
                           caption: tr("财务健康", "Money health", "Kesihatan wang") + " · " + healthCaption,
                           picture: .ring(healthProgress, healthScore == nil ? Color.secondary : moneyHealthColor(healthScore))))
            }
            Button { open(.challenges) } label: {
                source(.challenges, GlanceTile(symbol: "flame.fill", color: IslandPalette.pumpkin, value: streakText, caption: tr("无消费连续天数", "No-spend streak", "Rentetan tanpa belanja"),
                                              picture: .week(week)))
            }
            Button { open(.fuel) } label: {
                source(.fuel, GlanceTile(symbol: "fuelpump.fill", color: IslandPalette.pumpkin, value: FuelSubsidy.litres(fuel.left), caption: tr("BUDI95 剩余", "BUDI95 left", "Baki BUDI95"),
                                        picture: .ring(fuelShare, IslandPalette.pumpkin)))
            }
            Button { open(.carCosts) } label: {
                source(.carCosts, GlanceTile(symbol: "car.fill", color: IslandPalette.sky, value: hideAmounts ? DashboardView.maskedAmount : money(car), caption: tr("本月用车", "Car this month", "Kereta bulan ini"),
                                            picture: .months(carMonths)))
            }
        }
        .buttonStyle(TilePressStyle())
    }
    private static func healthCaption(_ score: Int?) -> String {
        if let score { return MoneyHealth.grade(score) }
        return tr("点这里补齐资料", "Tap to finish setting up", "Ketik untuk lengkapkan")
    }
    /// The score, or before there is one, how many parts are ready.
    private static func healthProgress(_ health: MoneyHealth) -> Double {
        if let score = health.score { return Double(score) / 100 }
        return Double(health.ready) / Double(max(health.parts.count, 1))
    }
}

/// The small picture in a glance tile's corner. Decorative: the figure beside it says the same in words.
private enum GlancePicture: Equatable {
    /// 0–1, with its colour.
    case ring(Double, Color)
    /// Days, oldest first and today last: true for one kept.
    case week([Bool])
    /// Months, oldest first and this month last.
    case months([Int])
}

private struct GlancePictureView: View {
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    let picture: GlancePicture
    let color: Color
    /// 0 until the picture is first seen, then 1: rings run round and bars grow once.
    @State private var drawn: Double = 0
    var body: some View {
        content
            .frame(height: 30)
            .animation(reduceMotion ? nil : YueJiMotion.flow, value: picture)
            .onAppear {
                guard drawn < 1 else { return }
                guard !reduceMotion, ElegantMotion.enabled else { drawn = 1; return }
                withAnimation(YueJiMotion.flow.delay(0.12)) { drawn = 1 }
            }
            .accessibilityHidden(true)
    }
    @ViewBuilder private var content: some View {
        switch picture {
        case .ring(let value, let tint):
            let share: Double = min(max(value, 0), 1)
            ZStack {
                Circle().stroke(tint.opacity(0.18), lineWidth: 5)
                Circle().trim(from: 0, to: share * drawn)
                    .stroke(tint, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            .frame(width: 25, height: 25).padding(2.5)
        case .week(let days):
            HStack(spacing: 3) {
                ForEach(Array(days.enumerated()), id: \.offset) { index, kept in
                    Capsule()
                        .fill(color.opacity(kept ? 1 : 0.2))
                        .frame(width: 5, height: kept ? 8 + 12 * drawn : 8)
                        .animation(reduceMotion ? nil : YueJiMotion.pop.delay(0.1 + Double(index) * 0.035), value: drawn)
                }
            }
        case .months(let totals):
            let top: Double = Double(max(totals.max() ?? 0, 1))
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(Array(totals.enumerated()), id: \.offset) { index, cents in
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .fill(color.opacity(index == totals.count - 1 ? 1 : 0.3))
                        .frame(width: 5, height: 3 + 23 * (Double(max(cents, 0)) / top) * drawn)
                }
            }
            .frame(height: 26, alignment: .bottom)
        }
    }
}

private struct GlanceTile: View {
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    let symbol: String
    let color: Color
    let value: String
    let caption: String
    let picture: GlancePicture
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center) {
                IslandIconTile(symbol: symbol, color: color, size: 34)
                Spacer(minLength: 4)
                GlancePictureView(picture: picture, color: color)
            }
            Text(value).font(.title2.bold()).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6).foregroundStyle(.primary)
                .contentTransition(reduceMotion ? .identity : .numericText())
                .animation(reduceMotion ? nil : YueJiMotion.content, value: value)
            Text(caption).font(.caption).foregroundStyle(.secondary).lineLimit(2)
        }
        // As tall as its neighbour, also when that one's caption takes two lines.
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(16)
        .yuejiTile()
        .contentShape(RoundedRectangle(cornerRadius: YueJiShape.card, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Car costs

extension CarCostKind {
    var title: String {
        switch self {
        case .fuel: return tr("油费与充电", "Fuel & charging", "Minyak & pengecasan")
        case .parking: return tr("停车", "Parking", "Parkir")
        case .toll: return tr("过路费", "Tolls", "Tol")
        case .upkeep: return tr("保养与维修", "Service & upkeep", "Servis & penjagaan")
        case .insurance: return tr("保险与路税", "Insurance & road tax", "Insurans & cukai jalan")
        case .loan: return tr("车贷", "Car loan", "Pinjaman kereta")
        }
    }
    var symbol: String {
        switch self {
        case .fuel: return "fuelpump.fill"
        case .parking: return "parkingsign.circle.fill"
        case .toll: return "road.lanes"
        case .upkeep: return "wrench.and.screwdriver.fill"
        case .insurance: return "shield.lefthalf.filled"
        case .loan: return "banknote.fill"
        }
    }
    var color: Color {
        switch self {
        case .fuel: return IslandPalette.pumpkin
        case .parking: return IslandPalette.sky
        case .toll: return IslandPalette.lavender
        case .upkeep: return IslandPalette.leaf
        case .insurance: return IslandPalette.mint
        case .loan: return IslandPalette.coral
        }
    }
}

struct CarCostsView: View {
    @Environment(\.locale) private var uiLocale
    @EnvironmentObject private var model: LedgerModel
    @State private var roadTax: Date? = CarCosts.due(CarCosts.roadTaxKey)
    @State private var insurance: Date? = CarCosts.due(CarCosts.insuranceKey)
    var body: some View {
        let _ = uiLocale.identifier
        let months: [CarCostMonth] = CarCosts.months(model.ledger)
        let current: CarCostMonth? = months.last
        let earlier: [CarCostMonth] = months.dropLast().filter { $0.total > 0 }
        let earlierTotal: Int = earlier.reduce(0) { $0 + $1.total }
        let average: Int = earlier.isEmpty ? 0 : earlierTotal / earlier.count
        let start: Date = current?.month ?? Date()
        let end: Date = Calendar.app.date(byAdding: .month, value: 1, to: start) ?? start
        let recent: [CarCost] = CarCosts.costs(model.ledger, from: start, to: end)
        let total: Int = current?.total ?? 0
        List {
            Section {
                PageHeadline(title: tr("本月用车花费", "Car costs this month", "Kos kereta bulan ini"), cents: total) {
                    if average > 0 {
                        Text(tr("前几个月平均 ", "Earlier months average ", "Purata bulan sebelumnya ") + money(average)).font(.footnote).foregroundStyle(.secondary)
                    }
                }
                .pageRow(top: 12, bottom: 12)
            }.listSectionSpacing(8)
            if earlier.isEmpty && total == 0 {
                Section {
                    IslandEmptyState(title: tr("最近没有用车花费", "No car costs lately", "Tiada kos kereta kebelakangan ini"),
                                     message: tr("加油、停车、过路费和维修，记下后会自动归到这里。", "Petrol, parking, tolls and repairs gather here by themselves once you write them down.", "Petrol, parkir, tol dan pembaikan terkumpul di sini dengan sendirinya selepas anda merekodnya."), symbol: "car")
                        .listRowBackground(Color.clear)
                }
            } else {
                Section { CarCostChart(months: months).modifier(ChartHeight(height: 210)).padding(.vertical, 6) }
                Section(tr("本月明细", "This month", "Bulan ini")) {
                    if total == 0 {
                        Text(tr("这个月还没有用车花费。", "No car costs this month yet.", "Belum ada kos kereta bulan ini.")).foregroundStyle(.secondary)
                    }
                    let largest: Int = current?.totals.values.max() ?? 0
                    ForEach(CarCostKind.allCases) { kind in
                        let cents: Int = current?.totals[kind] ?? 0
                        if cents > 0 {
                            ShareRow(symbol: kind.symbol, color: kind.color, title: kind.title, cents: cents, largest: largest, total: total) { Text(money(cents)) }
                        }
                    }
                }
            }
            Section {
                RenewalRow(title: tr("路税到期日", "Road tax due date", "Tarikh tamat cukai jalan"), date: $roadTax)
                RenewalRow(title: tr("汽车保险到期日", "Insurance due date", "Tarikh tamat insurans"), date: $insurance)
            } header: {
                Text(tr("到期提醒", "Renewals", "Pembaharuan"))
            } footer: {
                FootNote(tr("到期前 30 天和 7 天早上 9 点提醒。", "Reminders 30 and 7 days before, at 9:00.", "Peringatan 30 dan 7 hari sebelum, pada 9:00."))
            }
            if !recent.isEmpty {
                Section(tr("本月记录", "This month's entries", "Rekod bulan ini")) {
                    ForEach(recent) { cost in
                        NavigationLink { ExpenseDetailView(id: cost.expense.id, embeddedInNavigation: true) } label: { CarCostRow(cost: cost) }
                    }
                }
            }
            Section {
                EmptyView()
            } footer: {
                FootNote(tr("按商户和说明归类。放错了？改名或换个分类就好。", "Sorted by shop and description. In the wrong place? Rename the entry or change its category.", "Diisih mengikut kedai dan keterangan. Salah tempat? Tukar nama atau kategorinya."))
            }
        }
        .yuejiListSurface()
        .navigationTitle(tr("用车花费", "Car costs", "Kos kereta"))
        .onChange(of: roadTax) { _, value in update(value, key: CarCosts.roadTaxKey) }
        .onChange(of: insurance) { _, value in update(value, key: CarCosts.insuranceKey) }
    }
    private func update(_ value: Date?, key: String) {
        CarCosts.setDue(value, key: key)
        Task {
            if value != nil { await RenewalReminders.requestPermissionIfNeeded() }
            await CarCosts.syncReminders()
        }
    }
}

private struct RenewalRow: View {
    let title: String
    @Binding var date: Date?
    var body: some View {
        let on = Binding<Bool>(get: { date != nil }, set: { isOn in
            if isOn {
                if date == nil { date = Calendar.app.date(byAdding: .month, value: 1, to: Date()) ?? Date() }
            } else {
                date = nil
            }
        })
        Toggle(title, isOn: on)
        if let value = date {
            DatePicker(tr("日期", "Date", "Tarikh"), selection: Binding(get: { value }, set: { date = $0 }), displayedComponents: .date)
            let days: Int = Calendar.app.dateComponents([.day], from: Calendar.app.startOfDay(for: Date()), to: Calendar.app.startOfDay(for: value)).day ?? 0
            Text(Self.daysText(days)).font(.footnote).foregroundStyle(days < 30 ? IslandPalette.pumpkin : Color.secondary)
        }
    }
    static func daysText(_ days: Int) -> String {
        if days < 0 { return tr("已过期", "Overdue", "Tamat tempoh") }
        if days == 0 { return tr("今天到期", "Due today", "Tamat hari ini") }
        return tr("还有 \(days) 天", LocalizedPhrase("\(days) days left"), "\(days) hari lagi")
    }
}

private struct CarCostRow: View {
    let cost: CarCost
    var body: some View {
        RecordRow(symbol: cost.kind.symbol, color: cost.kind.color, title: cost.expense.displayName) {
            TransactionAmount(cents: cost.cents, direction: .outgoing)
        } details: {
            Text(cost.kind.title + " · " + recordDay(cost.expense.date)).font(.footnote).foregroundStyle(.secondary)
        }
    }
}

private struct CarCostBar: Identifiable {
    let id: String
    let month: Date
    let kind: String
    let ringgit: Double
}

private struct CarCostChart: View {
    let months: [CarCostMonth]
    @State private var picked: Date?
    private var selected: CarCostMonth? {
        guard let picked else { return nil }
        for month in months where Calendar.app.isDate(month.month, equalTo: picked, toGranularity: .month) { return month }
        return nil
    }
    /// All the months on the axis, spent in or not, so one busy month is a bar and not a block.
    private var span: ClosedRange<Date> {
        let first: Date = months.first?.month ?? Date()
        let last: Date = months.last?.month ?? first
        return first...(Calendar.app.date(byAdding: .month, value: 1, to: last) ?? last)
    }
    var body: some View {
        let bars: [CarCostBar] = Self.bars(months)
        // Only the kinds that were paid for, always in the same order and colour.
        let kinds: [CarCostKind] = CarCostKind.allCases.filter { kind in months.contains { ($0.totals[kind] ?? 0) > 0 } }
        let names: [String] = kinds.map(\.title)
        let colors: [Color] = kinds.map(\.color)
        let total: Int = months.reduce(0) { $0 + $1.total }
        VStack(alignment: .leading, spacing: 8) {
            if let month = selected {
                ChartReadout(title: month.month.appFormatted(.dateTime.month(.wide).year()), value: money(month.total))
            } else {
                ChartReadout(title: tr("最近 \(months.count) 个月", LocalizedPhrase("Last \(months.count) months"), "\(months.count) bulan lalu"), value: money(total))
            }
            Chart {
                ForEach(bars) { bar in
                    BarMark(x: .value("Month", bar.month, unit: .month), y: .value("RM", bar.ringgit), width: .ratio(0.5))
                        .cornerRadius(3)
                        .foregroundStyle(by: .value("Kind", bar.kind))
                        .opacity(selected == nil || selected?.month == bar.month ? 1 : 0.35)
                }
            }
            .chartXScale(domain: span)
            .chartLegend(kinds.count > 1 ? .visible : .hidden)
            .chartForegroundStyleScale(domain: names, range: colors)
            .chartXAxis { AxisMarks(values: .stride(by: .month)) { _ in AxisValueLabel(format: .dateTime.month(.abbreviated).locale(Locale(identifier: AppLanguage.localeID))) } }
            .chartXSelection(value: $picked)
            .chartReveal(.vertical)
            .accessibilityLabel(tr("近六个月用车花费", "Car costs over six months", "Kos kereta enam bulan"))
        }
    }
    static func bars(_ months: [CarCostMonth]) -> [CarCostBar] {
        var result: [CarCostBar] = []
        for month in months {
            for kind in CarCostKind.allCases {
                let cents: Int = month.totals[kind] ?? 0
                guard cents > 0 else { continue }
                result.append(CarCostBar(id: kind.rawValue + String(month.month.timeIntervalSince1970), month: month.month, kind: kind.title, ringgit: Double(cents) / 100))
            }
        }
        return result
    }
}

// MARK: - Challenges

struct ChallengesView: View {
    @Environment(\.locale) private var uiLocale
    @EnvironmentObject private var model: LedgerModel
    @State private var settings = SpendingChallenges.settings
    @State private var celebrate = 0
    @State private var celebrationText = ""
    var body: some View {
        let _ = uiLocale.identifier
        let now = Date()
        let streak = SpendingChallenges.streak(model.ledger, now: now)
        // Days before the first record say nothing about spending, so a new ledger doesn't open with its goal reached.
        let firstDay: Date = Calendar.app.startOfDay(for: model.ledger.expenses.map(\.date).min() ?? now)
        let noSpend: [Date] = SpendingChallenges.noSpendDays(model.ledger, now: now).filter { $0 >= firstDay }
        let week: ChallengeWeek = SpendingChallenges.week(model.ledger, settings: settings, now: now)
        let record = SpendingChallenges.record(model.ledger, settings: settings, now: now)
        let goal: Int = max(settings.noSpendGoal, 1)
        List {
            Section {
                NoSpendHeadline(kept: noSpend.count, goal: goal, current: streak.current, best: streak.best)
                    .pageRow(top: 12, bottom: 8)
            }.listSectionSpacing(8)
            Section {
                NoSpendCalendar(month: now, noSpendDays: Set(noSpend)).padding(.vertical, 6)
                    .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
                Stepper(value: $settings.noSpendGoal, in: 1...31) {
                    LabeledContent(tr("本月目标", "Goal this month", "Matlamat bulan ini"), value: tr("\(goal) 天", LocalizedPhrase("\(goal) days"), "\(goal) hari"))
                }
            } footer: {
                FootNote(tr("一整天没有日常消费；账单、固定扣款和订阅不算。", "A day without everyday spending. Bills, scheduled payments and subscriptions don't break it.", "Sehari tanpa belanja harian. Bil, bayaran berjadual dan langganan tidak dikira."))
            }
            Section {
                Toggle(tr("本周不叫外卖", "No food delivery this week", "Tiada penghantaran makanan minggu ini"), isOn: $settings.noDelivery)
                if settings.noDelivery {
                    ChallengeStatus(good: week.deliveries == 0, text: Self.deliveryText(week.deliveries), record: record.delivery, weeks: record.weeks)
                }
                Toggle(tr("限制咖啡店次数", "Limit coffee shop visits", "Hadkan kunjungan kedai kopi"), isOn: coffeeOn)
                if let limit = settings.coffeeLimit {
                    Stepper(value: coffeeLimit(limit), in: 0...14) {
                        Text(tr("每周最多 \(limit) 次", LocalizedPhrase("Up to \(limit) a week"), "Sehingga \(limit) seminggu"))
                    }
                    ChallengeStatus(good: week.coffees <= limit,
                                    text: tr("本周 \(week.coffees) / \(limit) 次", LocalizedPhrase("\(week.coffees) of \(limit) this week"), "\(week.coffees) daripada \(limit) minggu ini"),
                                    record: record.coffee, weeks: record.weeks, used: Self.share(week.coffees, of: limit))
                }
                Toggle(tr("给一个分类设每周上限", "Weekly cap on a category", "Had mingguan untuk kategori"), isOn: capOn)
                if let category = settings.capCategory {
                    Picker(tr("分类", "Category", "Kategori"), selection: capCategory(category)) {
                        ForEach(model.ledger.categoryNames, id: \.self) { name in Text(categoryLabel(name)).tag(name) }
                    }
                    Stepper(value: $settings.capCents, in: 1_000...500_000, step: 1_000) {
                        LabeledContent(tr("每周上限", "Weekly cap", "Had mingguan"), value: money(settings.capCents))
                    }
                    ChallengeStatus(good: week.capped <= settings.capCents, text: Self.capText(week.capped, cap: settings.capCents),
                                    record: record.cap, weeks: record.weeks, used: Self.share(week.capped, of: settings.capCents))
                }
            } header: {
                Text(tr("每周挑战", "Weekly challenges", "Cabaran mingguan"))
            } footer: {
                FootNote(tr("每周从星期一开始。纪录统计最近 8 周。", "Weeks run Monday to Sunday. The record counts the last 8 weeks.", "Minggu bermula Isnin hingga Ahad. Rekod mengira 8 minggu lalu."))
            }
        }
        .yuejiListSurface()
        .navigationTitle(tr("省钱挑战", "Challenges", "Cabaran"))
        .onChange(of: settings) { _, value in SpendingChallenges.save(value) }
        .celebration(trigger: celebrate, message: celebrationText)
        .onAppear {
            guard !model.isPreview, let text = Celebrations.challengeMessage(model.ledger, settings: settings) else { return }
            celebrationText = text
            celebrate += 1
        }
    }
    /// How much of a limit is used, 0–1; with a limit of nothing, anything at all fills it.
    static func share(_ used: Int, of limit: Int) -> Double {
        limit > 0 ? min(1, Double(used) / Double(limit)) : (used > 0 ? 1 : 0)
    }
    /// What can still be spent, which is the question while standing in a shop.
    static func capText(_ spent: Int, cap: Int) -> String {
        spent <= cap ? tr("本周还可花 ", "Left this week: ", "Baki minggu ini: ") + money(cap - spent)
            : tr("本周超出 ", "Over the cap by ", "Melebihi had sebanyak ") + money(spent - cap)
    }
    static func deliveryText(_ count: Int) -> String {
        if count == 0 { return tr("本周还没叫外卖", "No delivery yet this week", "Belum ada penghantaran minggu ini") }
        return tr("本周叫了 \(count) 次", LocalizedPhrase("\(count) deliveries this week"), "\(count) penghantaran minggu ini")
    }
    private var coffeeOn: Binding<Bool> {
        Binding(get: { settings.coffeeLimit != nil }, set: { isOn in settings.coffeeLimit = isOn ? 3 : nil })
    }
    private func coffeeLimit(_ current: Int) -> Binding<Int> {
        Binding(get: { current }, set: { settings.coffeeLimit = $0 })
    }
    private var capOn: Binding<Bool> {
        Binding(get: { settings.capCategory != nil }, set: { isOn in
            if isOn { settings.capCategory = model.ledger.categoryNames.first ?? "餐饮" } else { settings.capCategory = nil }
        })
    }
    private func capCategory(_ current: String) -> Binding<String> {
        Binding(get: { current }, set: { settings.capCategory = $0 })
    }
}

/// The month's no-spend days against the goal, on the page itself, then how the current run stands.
private struct NoSpendHeadline: View {
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    let kept: Int
    let goal: Int
    let current: Int
    let best: Int
    var body: some View {
        let reached: Bool = kept >= goal
        VStack(alignment: .leading, spacing: 8) {
            Text(tr("本月无消费日", "No-spend days this month", "Hari tanpa belanja bulan ini"))
                .font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                HeroCount(figure: String(kept), rest: tr("/ \(goal) 天", LocalizedPhrase("of \(goal)"), "daripada \(goal)"))
                Spacer(minLength: 0)
                if reached {
                    Label(tr("已达标", "Goal reached", "Matlamat dicapai"), systemImage: "checkmark.circle.fill")
                        .labelStyle(.tight).font(.subheadline.weight(.medium)).foregroundStyle(IslandPalette.mint)
                } else {
                    Text(tr("还差 \(goal - kept) 天", LocalizedPhrase("\(goal - kept) more to go"), "\(goal - kept) lagi"))
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            }
            ThinMeter(value: Double(kept) / Double(max(goal, 1)), tint: IslandPalette.mint)
            Label {
                // Today's spending ended the run, so say when the next one can start instead of showing a zero.
                Text((current > 0
                      ? tr("连续 \(current) 天没有日常消费", LocalizedPhrase("\(current) days in a row without everyday spending"), "\(current) hari berturut-turut tanpa belanja harian")
                      : tr("今天花过了，明天重新开始", "You spent today. A new run can start tomorrow.", "Anda berbelanja hari ini. Rentetan baharu boleh bermula esok."))
                     + "\n" + tr("最长纪录 \(best) 天", LocalizedPhrase("Best: \(best) days"), "Terbaik: \(best) hari"))
                    .font(.footnote).foregroundStyle(.secondary)
            } icon: {
                Image(systemName: current > 0 ? "flame.fill" : "flame").font(.footnote)
                    .foregroundStyle(current > 0 ? IslandPalette.pumpkin : Color.secondary)
                    .symbolEffect(.bounce, options: .nonRepeating, value: reduceMotion ? 0 : current)
            }
            .labelStyle(.tight).padding(.top, 4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// How a weekly challenge stands: a sentence, the last weeks, and for one with a limit how much of it is used.
private struct ChallengeStatus: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let good: Bool
    let text: String
    let record: Int
    /// How many weeks could be won since the first entry, eight at most.
    let weeks: Int
    var used: Double? = nil
    var body: some View {
        let layout: AnyLayout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
        VStack(alignment: .leading, spacing: 8) {
            layout {
                Label(text, systemImage: good ? "checkmark.circle.fill" : "exclamationmark.circle.fill").labelStyle(.tight)
                    .font(.subheadline.weight(.medium)).foregroundStyle(Color.primary, good ? IslandPalette.mint : IslandPalette.pumpkin)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if weeks > 0 {
                    Text(tr("近 \(weeks) 周赢 \(record) 周", LocalizedPhrase("Won \(record) of \(weeks) weeks"), "Menang \(record) daripada \(weeks) minggu")).font(.caption).foregroundStyle(.secondary)
                }
            }
            if let used { ThinMeter(value: used, tint: good ? IslandPalette.mint : IslandPalette.pumpkin) }
        }
        .padding(.vertical, 2)
        .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
        .accessibilityElement(children: .combine)
    }
}

/// A circle for a day alone; towards a kept neighbour it runs on to the edge of its column.
private struct KeptDayBand: Shape {
    let size: CGFloat
    let left: Bool
    let right: Bool
    func path(in rect: CGRect) -> Path {
        let start: CGFloat = left ? rect.minX : rect.midX - size / 2
        let end: CGFloat = right ? rect.maxX : rect.midX + size / 2
        let round: CGFloat = size / 2
        let body = CGRect(x: start, y: rect.midY - round, width: max(0, end - start), height: size)
        return UnevenRoundedRectangle(topLeadingRadius: left ? 0 : round, bottomLeadingRadius: left ? 0 : round,
                                      bottomTrailingRadius: right ? 0 : round, topTrailingRadius: right ? 0 : round).path(in: body)
    }
}

private struct NoSpendCalendar: View {
    let month: Date
    let noSpendDays: Set<Date>
    @ScaledMetric(relativeTo: .caption) private var cell: CGFloat = 30
    var body: some View {
        // The weekly challenges run from Monday; a month is shown as everywhere else in the app.
        let calendar: Calendar = .app
        let cells: [Date?] = Self.cells(month: month, calendar: calendar)
        let today: Date = calendar.startOfDay(for: Date())
        let weeks: [[Date?]] = stride(from: 0, to: cells.count, by: 7).map { start in
            let week: [Date?] = Array(cells[start..<min(start + 7, cells.count)])
            return week + Array(repeating: nil, count: 7 - week.count)
        }
        // Plain rows, not a lazy grid: a grid in a list row guesses its height, and the list then never settled.
        // No gaps between the columns: kept days that follow each other join into one band, so a run is seen as a run.
        VStack(spacing: 6) {
            HStack(spacing: 0) {
                ForEach(Array(Self.weekdays(calendar).enumerated()), id: \.offset) { pair in
                    Text(pair.element).font(.caption2.weight(.medium)).foregroundStyle(.secondary).frame(maxWidth: .infinity)
                }
            }
            ForEach(weeks.indices, id: \.self) { row in
                HStack(spacing: 0) {
                    ForEach(0..<7, id: \.self) { column in
                        if let day = weeks[row][column] { dayCell(day, column: column, today: today, calendar: calendar) }
                        else { Color.clear.frame(maxWidth: .infinity).frame(height: size) }
                    }
                }
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("本月无消费日 \(noSpendDays.count) 天", LocalizedPhrase("\(noSpendDays.count) no-spend days this month"), "\(noSpendDays.count) hari tanpa belanja bulan ini"))
    }
    private func isKept(_ day: Date, by offset: Int, _ calendar: Calendar) -> Bool {
        guard let other = calendar.date(byAdding: .day, value: offset, to: day) else { return false }
        return noSpendDays.contains(other)
    }
    /// Seven columns have to fit beside each other, so the days stop growing before the largest text sizes.
    private var size: CGFloat { min(cell, 42) }
    private func dayCell(_ day: Date, column: Int, today: Date, calendar: Calendar) -> some View {
        let kept: Bool = noSpendDays.contains(day)
        let joinsLeft: Bool = kept && column > 0 && isKept(day, by: -1, calendar)
        let joinsRight: Bool = kept && column < 6 && isKept(day, by: 1, calendar)
        let isToday: Bool = calendar.isDate(day, inSameDayAs: today)
        return Text(String(calendar.component(.day, from: day)))
            .font(.caption.weight(kept ? .semibold : .regular).monospacedDigit())
            .lineLimit(1).minimumScaleFactor(0.5)
            .frame(width: size, height: size)
            .overlay(Circle().stroke(isToday ? IslandTheme.accent : Color.clear, lineWidth: 1.5))
            .foregroundStyle(Self.textColor(kept: kept, future: day > today))
            .frame(maxWidth: .infinity)
            .background(KeptDayBand(size: size, left: joinsLeft, right: joinsRight).fill(kept ? IslandPalette.mint.opacity(0.26) : Color.clear))
    }
    /// Ink on the tinted circle of a kept day; days with spending step back.
    static func textColor(kept: Bool, future: Bool) -> Color {
        if kept { return Color.primary }
        return future ? Color.secondary.opacity(0.5) : Color.secondary
    }
    /// One letter for each weekday, beginning with the calendar's first, in the app's language.
    static func weekdays(_ calendar: Calendar) -> [String] {
        var named = calendar
        named.locale = Locale(identifier: AppLanguage.localeID)
        let letters: [String] = named.veryShortStandaloneWeekdaySymbols
        let first: Int = calendar.firstWeekday - 1
        guard letters.indices.contains(first) else { return letters }
        return Array(letters[first...]) + Array(letters[..<first])
    }
    static func cells(month: Date, calendar: Calendar) -> [Date?] {
        guard let start = calendar.dateInterval(of: .month, for: month)?.start,
              let count = calendar.range(of: .day, in: .month, for: month)?.count else { return [] }
        let weekday: Int = calendar.component(.weekday, from: start)
        let leading: Int = (weekday - calendar.firstWeekday + 7) % 7
        var result: [Date?] = Array(repeating: nil, count: leading)
        for offset in 0..<count { result.append(calendar.date(byAdding: .day, value: offset, to: start)) }
        return result
    }
}

// MARK: - Debt payoff

struct DebtPlannerView: View {
    @Environment(\.locale) private var uiLocale
    @EnvironmentObject private var model: LedgerModel
    @AppStorage(DebtPlanner.extraKey) private var extraCents = 0
    @AppStorage(DebtPlanner.strategyKey) private var strategyRaw = DebtStrategy.avalanche.rawValue
    @State private var editing: NetWorthItem?
    @State private var extraText = ""
    @State private var openingNetWorth = false
    var body: some View {
        let _ = uiLocale.identifier
        let debts: [DebtAccount] = DebtPlanner.debts(model.ledger)
        let strategy: DebtStrategy = DebtStrategy(rawValue: strategyRaw) ?? .avalanche
        let plan: DebtPlan = DebtPlanner.plan(debts, extra: extraCents, strategy: strategy)
        let baseline: DebtPlan = DebtPlanner.plan(debts, extra: 0, strategy: strategy)
        let missingTerms: Bool = debts.contains { $0.minimum == 0 }
        List {
            if debts.isEmpty {
                IslandEmptyState(title: tr("还没有记录债务", "No debts recorded", "Tiada hutang direkod"),
                                 message: tr("在净资产里加上信用卡、车贷或 PTPTN 等债务，就能在这里规划还款。", "Add debts such as a credit card, car loan or PTPTN under Net worth to plan paying them off here.", "Tambah hutang seperti kad kredit, pinjaman kereta atau PTPTN di Nilai bersih untuk merancang bayaran di sini."),
                                 mood: .happy, symbol: "creditcard") {
                    Button(tr("打开净资产", "Open Net worth", "Buka Nilai bersih")) { openingNetWorth = true }.yuejiActionButton()
                }
                .listRowBackground(Color.clear)
            } else {
                Section {
                    DebtResult(plan: plan, baseline: baseline, extra: extraCents, missingTerms: missingTerms).pageRow(top: 12, bottom: 12)
                }.listSectionSpacing(8)
                Section {
                    Picker(tr("还款顺序", "Order", "Susunan"), selection: $strategyRaw) {
                        Text(tr("利息高的先还", "Highest interest", "Faedah tertinggi")).tag(DebtStrategy.avalanche.rawValue)
                        Text(tr("余额小的先还", "Smallest balance", "Baki terkecil")).tag(DebtStrategy.snowball.rawValue)
                    }
                    .pickerStyle(.segmented)
                    HStack {
                        Text(tr("每月额外还款", "Extra each month", "Tambahan setiap bulan"))
                        Spacer()
                        TextField("0.00", text: $extraText).keyboardType(.decimalPad).multilineTextAlignment(.trailing).monospacedDigit().frame(maxWidth: 120)
                    }
                } header: {
                    Text(tr("计划", "Plan", "Pelan"))
                } footer: {
                    Text(Self.strategyText(strategy))
                }
                Section {
                    ForEach(debts) { debt in
                        Button { editing = model.ledger.netWorthItems.first(where: { $0.id == debt.id }) } label: {
                            DebtRow(debt: debt, payoff: plan.payoffMonth[debt.id]).rowInk()
                        }
                    }
                } header: {
                    Text(tr("债务", "Debts", "Hutang"))
                } footer: {
                    FootNote(tr("点一下填写年利率和每月还款。余额在净资产里更新。", "Tap a debt to set its yearly interest and monthly payment. Update balances in Net worth.", "Ketik hutang untuk menetapkan faedah tahunan dan bayaran bulanan. Kemas kini baki di Nilai bersih."))
                }
                if plan.balances.count > 1 {
                    Section(tr("余额走势", "Balance over time", "Baki dari masa ke masa")) {
                        DebtChart(plan: plan, baseline: baseline).modifier(ChartHeight(height: 210))
                    }
                }
            }
        }
        .yuejiListSurface().numberPadBar()
        .navigationTitle(tr("还债计划", "Debt payoff", "Pelan bayar hutang"))
        .navigationDestination(isPresented: $openingNetWorth) { NetWorthView() }
        .sheet(item: $editing) { item in DebtTermsEditor(item: item).ledgerFeedback(modal: true) }
        .onAppear { if extraText.isEmpty && extraCents > 0 { extraText = Currency.input(extraCents, "MYR") } }
        .onChange(of: extraText) { _, text in extraCents = (try? toCents(text)) ?? 0 }
    }
    static func strategyText(_ strategy: DebtStrategy) -> String {
        if strategy == .avalanche {
            return tr("先还利息最高的，付的利息最少。", "Paying the highest interest first costs the least interest.", "Membayar faedah tertinggi dahulu paling jimat faedah.")
        }
        return tr("先还余额最小的，债务更快一笔笔消失。", "Paying the smallest balance first clears debts one by one sooner.", "Membayar baki terkecil dahulu menghapuskan hutang satu demi satu lebih cepat.")
    }
}

private struct DebtResult: View {
    let plan: DebtPlan
    let baseline: DebtPlan
    let extra: Int
    let missingTerms: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let months = plan.months {
                Text(tr("还清需要", "Debt-free in", "Bebas hutang dalam")).font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                HeroCount(figure: String(months), rest: tr("个月", "months", "bulan"))
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(tr("\(months) 个月", LocalizedPhrase("\(months) months"), "\(months) bulan"))
                Text(Self.interestLine(months: months, interest: plan.interest)).font(.footnote).foregroundStyle(.secondary)
                if extra > 0 { Text(Self.comparison(plan: plan, baseline: baseline)).font(.footnote).foregroundStyle(IslandPalette.mint) }
            } else {
                Text(tr("按现在的还款，债务还不清", "At these payments the debt never clears", "Pada bayaran ini hutang tidak akan selesai")).font(.headline)
                Text(tr("每月还款低于利息。提高还款或额外还款。", "Payments don't cover the interest. Raise a payment or the extra.", "Bayaran tidak menampung faedah. Naikkan bayaran atau tambahan.")).font(.footnote).foregroundStyle(.secondary)
            }
            if missingTerms {
                Label(tr("有债务还没填每月还款。", "Some debts have no monthly payment yet.", "Sesetengah hutang belum ada bayaran bulanan."), systemImage: "exclamationmark.triangle.fill").labelStyle(.tight)
                    .font(.footnote).foregroundStyle(IslandPalette.pumpkin)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    static func interestLine(months: Int, interest: Int) -> String {
        let date: Date = Calendar.app.date(byAdding: .month, value: months, to: Date()) ?? Date()
        let when: String = date.appFormatted(.dateTime.year().month(.wide))
        let label: String = tr("利息 ", "Interest ", "Faedah ")
        return "\(when) · \(label)\(money(interest))"
    }
    static func comparison(plan: DebtPlan, baseline: DebtPlan) -> String {
        guard let months = plan.months, let slower = baseline.months else {
            return tr("没有额外还款时，债务还不清。", "Without the extra, the debt would never clear.", "Tanpa tambahan, hutang tidak akan selesai.")
        }
        let sooner: Int = slower - months
        let saved: Int = max(0, baseline.interest - plan.interest)
        return tr("比只付月供早 \(sooner) 个月，少付利息 \(money(saved))。", LocalizedPhrase("\(sooner) months sooner and \(money(saved)) less interest than payments alone."), "\(sooner) bulan lebih awal dan faedah \(money(saved)) kurang berbanding bayaran sahaja.")
    }
}

private struct DebtRow: View {
    let debt: DebtAccount
    let payoff: Int?
    var body: some View {
        HStack(spacing: 12) {
            RecordRow(symbol: "creditcard.fill", color: IslandPalette.coral, title: debt.name) {
                Text(money(debt.balance))
            } details: {
                Text(terms).font(.footnote).foregroundStyle(.secondary)
                if let payoff {
                    let when: String = (Calendar.app.date(byAdding: .month, value: payoff, to: Date()) ?? Date()).appFormatted(.dateTime.month(.abbreviated).year())
                    Text(tr("\(when)还清", LocalizedPhrase("Paid off in \(when)"), "Selesai \(when)")).font(.footnote).foregroundStyle(.secondary)
                }
            }
            RowChevron()
        }
    }
    private var terms: String {
        if debt.minimum == 0 && debt.ratePercent == 0 {
            return tr("点一下填写利率和还款", "Tap to add interest and payment", "Ketik untuk tambah faedah dan bayaran")
        }
        let rate: String = String(format: "%.1f%%", debt.ratePercent)
        return "\(rate) · \(money(debt.minimum))" + tr(" / 月", " a month", " sebulan")
    }
}

private struct DebtPoint: Identifiable {
    let id: String
    let month: Int
    let ringgit: Double
    let series: String
}

private struct DebtChart: View {
    let plan: DebtPlan
    let baseline: DebtPlan
    @State private var picked: Int?
    private static var planName: String { tr("你的计划", "Your plan", "Pelan anda") }
    private static var baseName: String { tr("只付月供", "Payments only", "Bayaran sahaja") }
    /// Without anything extra the plan is what the payments alone come to: one line, and no names for it.
    private var alone: Bool { plan.balances == baseline.balances }
    private static func day(_ month: Int) -> Date { Calendar.app.date(byAdding: .month, value: month, to: Date()) ?? Date() }
    private func balance(_ plan: DebtPlan, at month: Int) -> Int {
        guard !plan.balances.isEmpty else { return 0 }
        return month < plan.balances.count ? plan.balances[month] : 0
    }
    private func readoutTitle(_ month: Int) -> String { Self.day(month).appFormatted(.dateTime.month(.wide).year()) }
    var body: some View {
        let points: [DebtPoint] = Self.points(plan: plan, baseline: alone ? nil : baseline)
        let light = LinearGradient(colors: [IslandTheme.accent.opacity(0.22), IslandTheme.accent.opacity(0.02)], startPoint: .top, endPoint: .bottom)
        VStack(alignment: .leading, spacing: 8) {
            if let month = picked {
                ChartReadout(title: readoutTitle(max(0, month)), value: money(balance(plan, at: max(0, month))))
            } else {
                ChartReadout(title: tr("现在", "Now", "Sekarang"), value: money(balance(plan, at: 0)))
            }
            Chart {
                ForEach(points.filter { $0.series == Self.planName }) { point in
                    AreaMark(x: .value("Month", point.month), y: .value("RM", point.ringgit)).foregroundStyle(light)
                }
                ForEach(points) { point in
                    LineMark(x: .value("Month", point.month), y: .value("RM", point.ringgit))
                        .foregroundStyle(by: .value("Plan", point.series))
                }
                if let month = picked {
                    RuleMark(x: .value("Month", month))
                        .foregroundStyle(Color.secondary.opacity(0.35))
                }
            }
            .chartForegroundStyleScale(domain: [Self.planName, Self.baseName], range: [IslandTheme.accent, IslandPalette.pebble])
            .chartLegend(alone ? .hidden : .visible)
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 4)) { value in
                    AxisValueLabel {
                        if let month = value.as(Int.self) { Text(Self.day(month).appFormatted(.dateTime.month(.abbreviated).year())) }
                    }
                }
            }
            .chartXSelection(value: $picked)
            .chartReveal()
            .accessibilityLabel(tr("债务余额走势", "Debt balance over time", "Baki hutang dari masa ke masa"))
        }
    }
    static func points(plan: DebtPlan, baseline: DebtPlan?) -> [DebtPoint] {
        let planName: String = Self.planName, baseName: String = Self.baseName
        var result: [DebtPoint] = []
        for (index, cents) in plan.balances.enumerated() {
            result.append(DebtPoint(id: "plan\(index)", month: index, ringgit: Double(cents) / 100, series: planName))
        }
        guard let baseline else { return result }
        let limit: Int = max(plan.balances.count, min(baseline.balances.count, plan.balances.count * 3))
        for (index, cents) in baseline.balances.prefix(limit).enumerated() {
            result.append(DebtPoint(id: "base\(index)", month: index, ringgit: Double(cents) / 100, series: baseName))
        }
        return result
    }
}

private struct DebtTermsEditor: View {
    @EnvironmentObject private var model: LedgerModel
    @Environment(\.dismiss) private var dismiss
    let item: NetWorthItem
    @State private var rate = ""
    @State private var payment = ""
    @State private var error: String?
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent(tr("欠款", "Owed", "Hutang"), value: money(item.cents))
                    HStack {
                        Text(tr("年利率（%）", "Yearly interest (%)", "Faedah tahunan (%)"))
                        Spacer()
                        TextField("0", text: $rate).keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(maxWidth: 100)
                    }
                    HStack {
                        Text(tr("每月还款", "Monthly payment", "Bayaran bulanan"))
                        Spacer()
                        TextField("0.00", text: $payment).keyboardType(.decimalPad).multilineTextAlignment(.trailing).monospacedDigit().frame(maxWidth: 120)
                    }
                } footer: {
                    FootNote(tr("准确数字在你的账单或贷款文件上。", "Your statement or loan papers have the exact figures.", "Penyata atau dokumen pinjaman anda ada angka tepat."))
                }
            }
            .yuejiListSurface().numberPadBar().yuejiSheetSurface()
            .navigationTitle(item.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("取消", "Cancel", "Batal"), systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(tr("确认保存", "Confirm", "Sahkan"), systemImage: "checkmark") { save() }.yuejiPrimaryButton() }
            }
            .onAppear {
                rate = item.ratePercent.map { String(format: "%g", $0) } ?? ""
                payment = item.monthlyCents.map { Currency.input($0, "MYR") } ?? ""
            }
            .alert(tr("请检查", "Please check", "Sila semak"), isPresented: toolsAlert($error)) { Button("OK") {} } message: { Text(error ?? "") }
        }
    }
    private func save() {
        var next = item
        let rateText: String = rate.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        if rateText.isEmpty {
            next.ratePercent = nil
        } else if let value = Double(rateText), value >= 0, value <= 100 {
            next.ratePercent = value
        } else {
            error = tr("年利率请填 0 到 100。", "Enter a yearly interest from 0 to 100.", "Masukkan faedah tahunan dari 0 hingga 100."); return
        }
        let paymentText: String = payment.trimmingCharacters(in: .whitespaces)
        if paymentText.isEmpty {
            next.monthlyCents = nil
        } else if let cents = try? toCents(paymentText) {
            next.monthlyCents = cents
        } else {
            error = tr("请填写有效的每月还款。", "Enter a valid monthly payment.", "Masukkan bayaran bulanan yang sah."); return
        }
        let original = item, saved = next
        model.perform(key: "debt-terms", postRecurring: false, action: { ledger in
            try ledger.saveNetWorthItem(saved, replacing: original)
        }, completion: { _ in model.showSaved(); dismiss() }, failure: { self.error = $0.localizedDescription })
    }
}
