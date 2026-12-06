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
        let today: String = BudgetSnapshot.monthKey(now) + "-" + String(Calendar.current.component(.day, from: now))
        if revision != self.revision || today != day {
            values.removeAll(keepingCapacity: true)
            self.revision = revision
            day = today
        }
        if let cached = values[key] as? T { return cached }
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
    case receipt, screenshot, reimbursements, recurring, upcoming, prices
    case parking, carCosts, fuel
    case monthlyReview, yearReview, chargeWatch, duplicates
    case savings, challenges, debts, budgetSavings
    case health, netWorth, forecast, market
    case taxRelief, warranties
    var id: String { rawValue }

    static var groups: [ToolGroup] {
        [
            ToolGroup(id: "spending", title: tr("记账", "Spending", "Perbelanjaan"), routes: [.receipt, .screenshot, .reimbursements, .recurring, .prices]),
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
        case .reimbursements: return tr("报销", "Reimbursements", "Tuntutan")
        case .recurring: return tr("账单与订阅", "Bills & subscriptions", "Bil & langganan")
        case .upcoming: return tr("即将扣款", "Upcoming bills", "Bil akan datang")
        case .prices: return tr("物价追踪", "Price tracker", "Penjejak harga")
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
        case .upcoming, .fuel, .challenges: return IslandPalette.pumpkin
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

/// A tool in the hub grid: its icon over its name.
struct ToolTile: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let route: ToolRoute
    /// A short live figure under the name, such as "3 dearer".
    var badge: String? = nil
    var body: some View {
        VStack(spacing: 6) {
            IslandIconTile(symbol: route.symbol, color: route.color, size: 46, filled: true)
                .accessibilityHidden(true)
            Text(route.title)
                .font(.caption)
                .foregroundStyle(.primary)
                .multilineTextAlignment(.center)
                .lineLimit(2)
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
        .frame(maxWidth: .infinity, minHeight: 90, alignment: .top)
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// One short live figure under some tools' names in the Tools tab. Tools already shown at a glance (money health,
/// challenges, BUDI95, car costs) are left out, and amounts are left out while the Overview hides them.
enum ToolBadges {
    static func compute(_ ledger: Ledger, now: Date = Date(), chargeDismissed: Set<String>, hideAmounts: Bool, calendar: Calendar = .current) -> [ToolRoute: String] {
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
            let percent: Int = Int((closest.progress * 100).rounded())
            result[.savings] = "\(percent)% · \(closest.name)"
        }
        if calendar.component(.day, from: now) <= 7 {
            result[.monthlyReview] = tr("上个月可查看", "Last month ready", "Bulan lepas sedia")
        }
        // From mid-December to January, the year's story.
        if let year = YearStory.featuredYear(now, calendar: calendar),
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
/// car costs. Each opens its tool.
struct ToolsGlance: View {
    @EnvironmentObject private var model: LedgerModel
    @Environment(\.dynamicTypeSize) private var typeSize
    let open: (ToolRoute) -> Void
    var body: some View {
        let revision: Int = model.ledgerRevision
        let cache = DerivedCache.shared
        let health: MoneyHealth = cache.value("glance.health|" + AppLanguage.localeID, revision: revision) { model.ledger.moneyHealth() }
        let streak: Int = cache.value("glance.streak", revision: revision) { SpendingChallenges.streak(model.ledger).current }
        let fuelLeft: Double = cache.value("glance.fuel", revision: revision) { FuelSubsidy.month(model.ledger, month: Date()).left }
        let car: Int = cache.value("glance.car", revision: revision) { CarCosts.months(model.ledger, count: 1).last?.total ?? 0 }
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
                GlanceTile(symbol: "heart.text.square.fill", color: IslandPalette.coral, value: healthText,
                           caption: tr("财务健康", "Money health", "Kesihatan kewangan") + " · " + healthCaption,
                           progress: healthProgress, progressColor: healthScore == nil ? Color.secondary : moneyHealthColor(healthScore))
            }
            Button { open(.challenges) } label: {
                GlanceTile(symbol: "flame.fill", color: Color.orange, value: streakText, caption: tr("无消费连续天数", "No-spend streak", "Rentetan tanpa belanja"))
            }
            Button { open(.fuel) } label: {
                GlanceTile(symbol: "fuelpump.fill", color: IslandPalette.pumpkin, value: FuelSubsidy.litres(fuelLeft), caption: tr("BUDI95 剩余", "BUDI95 left", "Baki BUDI95"))
            }
            Button { open(.carCosts) } label: {
                GlanceTile(symbol: "car.fill", color: IslandPalette.sky, value: money(car), caption: tr("本月用车", "Car this month", "Kereta bulan ini"))
            }
        }
        .buttonStyle(.plain)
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

private struct GlanceTile: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let symbol: String
    let color: Color
    let value: String
    let caption: String
    /// 0–1 for a small ring in the corner; nil for none.
    var progress: Double? = nil
    var progressColor: Color = .accentColor
    @State private var shown: Double = 0
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top) {
                Image(systemName: symbol).font(.title3).foregroundStyle(color)
                Spacer(minLength: 4)
                if let progress {
                    ZStack {
                        Circle().stroke(Color.secondary.opacity(0.18), lineWidth: 4)
                        Circle().trim(from: 0, to: shown)
                            .stroke(progressColor, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                    }
                    .frame(width: 24, height: 24)
                    .accessibilityHidden(true)
                    .onAppear {
                        if reduceMotion { shown = progress } else { withAnimation(.easeOut(duration: 0.8)) { shown = progress } }
                    }
                    .onChange(of: progress) { _, value in
                        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.4)) { shown = value }
                    }
                }
            }
            Text(value).font(.title3.bold()).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6).foregroundStyle(.primary)
                .contentTransition(reduceMotion ? .identity : .numericText())
                .animation(reduceMotion ? nil : YueJiMotion.content, value: value)
            Text(caption).font(.caption).foregroundStyle(.secondary).lineLimit(2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .yuejiTile()
        .contentShape(RoundedRectangle(cornerRadius: YueJiShape.tile, style: .continuous))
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
        let end: Date = Calendar.current.date(byAdding: .month, value: 1, to: start) ?? start
        let recent: [CarCost] = CarCosts.costs(model.ledger, from: start, to: end)
        let total: Int = current?.total ?? 0
        List {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text(tr("本月用车花费", "Car costs this month", "Kos kereta bulan ini")).font(.subheadline).foregroundStyle(.secondary)
                    Text(money(total)).font(.largeTitle.bold()).monospacedDigit()
                    if average > 0 {
                        Text(tr("前几个月平均 ", "Earlier months average ", "Purata bulan sebelumnya ") + money(average)).font(.footnote).foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 6)
                CarCostChart(months: months).frame(height: 210)
            }
            Section(tr("本月明细", "This month", "Bulan ini")) {
                if total == 0 {
                    Text(tr("这个月还没有用车花费。", "No car costs this month yet.", "Belum ada kos kereta bulan ini.")).foregroundStyle(.secondary)
                }
                ForEach(CarCostKind.allCases) { kind in
                    let cents: Int = current?.totals[kind] ?? 0
                    if cents > 0 {
                        HStack(spacing: 12) {
                            IslandIconTile(symbol: kind.symbol, color: kind.color, size: 28, filled: true).accessibilityHidden(true)
                            Text(kind.title)
                            Spacer()
                            Text(money(cents)).monospacedDigit()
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
                Text(tr("到期前 30 天和 7 天早上 9 点提醒。", "Reminders 30 and 7 days before, at 9:00.", "Peringatan 30 dan 7 hari sebelum, pada 9:00."))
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
                Text(tr("按商家和描述自动归类：加油站、停车、过路费、保养、保险路税和车贷。公共交通和 Grab 不算。分错的账目改个分类或名称即可。", "Sorted by shop and description: petrol stations, parking, tolls, servicing, insurance and road tax, and the car loan. Public transport and Grab don't count. Rename or recategorise an entry that lands in the wrong place.", "Diisih mengikut kedai dan keterangan: stesen minyak, parkir, tol, servis, insurans dan cukai jalan, serta pinjaman kereta. Pengangkutan awam dan Grab tidak dikira. Namakan semula atau tukar kategori rekod yang salah."))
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
                if date == nil { date = Calendar.current.date(byAdding: .month, value: 1, to: Date()) ?? Date() }
            } else {
                date = nil
            }
        })
        Toggle(title, isOn: on)
        if let value = date {
            DatePicker(tr("日期", "Date", "Tarikh"), selection: Binding(get: { value }, set: { date = $0 }), displayedComponents: .date)
            let days: Int = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: Date()), to: Calendar.current.startOfDay(for: value)).day ?? 0
            Text(Self.daysText(days)).font(.footnote).foregroundStyle(days < 30 ? Color.orange : Color.secondary)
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
        HStack(spacing: 12) {
            IslandIconTile(symbol: cost.kind.symbol, color: cost.kind.color, size: 30, filled: true).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(cost.expense.displayName).lineLimit(1)
                Text(cost.kind.title + " · " + cost.expense.date.formatted(date: .abbreviated, time: .omitted)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            Text(money(cost.cents)).monospacedDigit()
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
        for month in months where Calendar.current.isDate(month.month, equalTo: picked, toGranularity: .month) { return month }
        return nil
    }
    var body: some View {
        let bars: [CarCostBar] = Self.bars(months)
        let names: [String] = CarCostKind.allCases.map(\.title)
        let colors: [Color] = CarCostKind.allCases.map(\.color)
        VStack(alignment: .leading, spacing: 8) {
            if let month = selected {
                ChartReadout(title: month.month.formatted(.dateTime.month(.wide).year()), value: money(month.total))
            } else {
                ChartReadout(title: tr("按住图表查看每月花费", "Touch and hold to see each month", "Tekan dan tahan untuk melihat setiap bulan"), value: "")
            }
            Chart {
                ForEach(bars) { bar in
                    BarMark(x: .value("Month", bar.month, unit: .month), y: .value("RM", bar.ringgit))
                        .foregroundStyle(by: .value("Kind", bar.kind))
                }
                if let month = selected {
                    RuleMark(x: .value("Month", month.month, unit: .month))
                        .foregroundStyle(Color.secondary.opacity(0.25))
                }
            }
            .chartForegroundStyleScale(domain: names, range: colors)
            .chartXAxis { AxisMarks(values: .stride(by: .month)) { _ in AxisValueLabel(format: .dateTime.month(.abbreviated)) } }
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

// MARK: - Price tracker

struct PriceTrackerView: View {
    @Environment(\.locale) private var uiLocale
    @EnvironmentObject private var model: LedgerModel
    @State private var search = ""
    @State private var scanning = false
    @State private var filter: PriceFilter = .all
    @State private var sort: PriceSort = .rise
    @State private var shop: String?
    @AppStorage(PriceAlerts.seenKey) private var seenAlerts = ""
    @AppStorage(MarketPrices.stateKey) private var marketState = ""
    @AppStorage(PriceHidden.shopsKey) private var hiddenShops = ""
    @AppStorage(PriceHidden.itemsKey) private var hiddenItems = ""
    @State private var market: [Int: Int] = [:]
    /// Every item seen on a receipt, once or more; worked out once per ledger change.
    private var everything: [TrackedItem] { PriceItemsCache.all(model) }
    private var shoppingSubtitle: String {
        var waiting = 0
        for item in model.ledger.shoppingList where !item.done { waiting += 1 }
        if waiting == 0 { return tr("按最便宜的店安排要买的东西", "Plan what to buy at the cheapest shop", "Rancang barang di kedai termurah") }
        return tr("还有 \(waiting) 样要买", LocalizedPhrase("\(waiting) left to buy"), "\(waiting) lagi untuk dibeli")
    }
    private var checksByDate: [PriceCheck] {
        model.ledger.priceChecks.sorted { (a: PriceCheck, b: PriceCheck) -> Bool in a.date > b.date }
    }
    var body: some View {
        let _ = uiLocale.identifier
        let all: [TrackedItem] = everything
        let summary = PriceSummary(all)
        // Before anything is seen twice, show what was seen once rather than an empty list.
        let active: PriceFilter = summary.tracked == 0 && filter == .all ? .once : filter
        let shown: [TrackedItem] = PriceTracker.filter(all, query: search, filter: active, shop: shop, sort: sort)
        let searching: Bool = !search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let checks: [PriceCheck] = checksByDate
        let alerts: [PriceAlert] = PriceAlerts.make(all, market: market, links: MarketPrices.allLinks(), seen: PriceAlerts.parse(seenAlerts))
        List {
            if !searching {
                Section {
                    Button { scanning = true } label: { PriceScanRow() }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("prices.scan")
                    NavigationLink { BarcodeLookupView() } label: {
                        PriceToolLabel(symbol: "barcode.viewfinder", color: IslandPalette.pumpkin,
                                       title: tr("扫描条码", "Scan a barcode", "Imbas kod bar"),
                                       subtitle: tr("准确查一件商品在各处的价格", "Find one product's prices exactly", "Cari harga satu produk dengan tepat"))
                    }
                    .accessibilityIdentifier("prices.barcode")
                    NavigationLink { MarketPricesView() } label: {
                        PriceToolLabel(symbol: "building.columns.fill", color: IslandPalette.sky,
                                       title: tr("官方市场价格", "Official market prices", "Harga pasaran rasmi"),
                                       subtitle: tr("全国 800 样日用品的一般价格", "Typical prices of 800 everyday items nationwide", "Harga biasa 800 barangan harian seluruh negara"))
                    }
                    NavigationLink { OpenPricesView() } label: {
                        PriceToolLabel(symbol: "person.2.fill", color: IslandPalette.lavender,
                                       title: tr("其他人分享的价格", "Shared prices", "Harga dikongsi"),
                                       subtitle: tr("Open Prices 上的马来西亚价格", "Malaysian prices on Open Prices", "Harga Malaysia di Open Prices"))
                    }
                    .accessibilityIdentifier("prices.openPrices")
                    NavigationLink { ShoppingListView() } label: {
                        PriceToolLabel(symbol: "checklist", color: IslandPalette.mint,
                                       title: tr("购物清单", "Shopping list", "Senarai beli-belah"),
                                       subtitle: shoppingSubtitle)
                    }
                    .accessibilityIdentifier("prices.shoppingList")
                }
                if !alerts.isEmpty {
                    Section {
                        ForEach(alerts.prefix(3)) { alert in
                            NavigationLink { PriceItemView(item: alert.item) } label: { PriceAlertRow(alert: alert) }
                                .swipeActions {
                                    Button {
                                        withAnimation { seenAlerts = PriceAlerts.adding(alert.id, to: seenAlerts) }
                                    } label: { Label(tr("知道了", "Seen", "Dilihat"), systemImage: "checkmark") }
                                        .tint(.gray)
                                }
                        }
                        if alerts.count > 3 {
                            NavigationLink { PriceAlertsView() } label: {
                                Text(tr("全部价格提醒（\(alerts.count)）", LocalizedPhrase("All price alerts (\(alerts.count))"), "Semua amaran harga (\(alerts.count))"))
                            }
                        }
                    } header: {
                        Text(tr("价格提醒", "Price alerts", "Amaran harga"))
                    }
                    .transition(.opacity)
                }
                if summary.tracked > 0 {
                    Section {
                        PriceSummaryCard(summary: summary)
                    } header: {
                        Text(tr("价格分析", "Price analysis", "Analisis harga"))
                    } footer: {
                        Text(tr("每样商品和你第一次买的价格比较；上下 5% 以内算持平。", "Each item is compared with the first time you bought it; within 5% counts as steady.", "Setiap item dibandingkan dengan kali pertama anda membelinya; dalam 5% dikira stabil."))
                    }
                }
                if !checks.isEmpty {
                    Section {
                        ForEach(checks.prefix(3)) { check in
                            NavigationLink { PriceCheckDetailView(id: check.id) } label: { PriceCheckRow(check: check) }
                        }
                        if checks.count > 3 {
                            NavigationLink { PriceChecksListView() } label: {
                                Text(tr("全部扫描的收据（\(checks.count)）", LocalizedPhrase("All scanned receipts (\(checks.count))"), "Semua resit diimbas (\(checks.count))"))
                            }
                        }
                    } header: {
                        Text(tr("扫描过的收据", "Scanned receipts", "Resit diimbas"))
                    }
                }
            }
            if !all.isEmpty {
                Section {
                    PriceFilterBar(filter: $filter, shop: $shop, active: active, shops: PriceTracker.shops(all), counts: Self.counts(all))
                        .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0))
                        .listRowBackground(Color.clear)
                }
                Section {
                    if let shop {
                        Button { stopTracking(shop) } label: {
                            Label(tr("不再追踪 \(shop)", LocalizedPhrase("Stop tracking \(shop)"), "Berhenti menjejak \(shop)"), systemImage: "eye.slash")
                        }
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("prices.hideShop")
                    }
                    if shown.isEmpty {
                        Text(tr("没有符合的商品", "No items match", "Tiada item sepadan")).foregroundStyle(.secondary)
                    }
                    ForEach(shown) { item in
                        NavigationLink { PriceItemView(item: item) } label: { PriceItemRow(item: item) }
                            .swipeActions {
                                Button { hideItem(item.name) } label: {
                                    Label(tr("隐藏", "Hide", "Sembunyi"), systemImage: "eye.slash")
                                }
                                .tint(.gray)
                            }
                    }
                } header: {
                    Text(tr("商品（\(shown.count)）", LocalizedPhrase("Items (\(shown.count))"), "Item (\(shown.count))"))
                } footer: {
                    if active == .once {
                        Text(tr("这些只出现过一次；再买或再扫描一次，就能比较价格。", "These have been seen once. Buy or scan them again to compare prices.", "Item ini dilihat sekali. Beli atau imbas lagi untuk membandingkan harga."))
                    } else {
                        Text(Self.mealsNote)
                    }
                }
            } else {
                Section {
                    PriceStep(symbol: "doc.text.viewfinder",
                              title: tr("扫描收据", "Scan a receipt", "Imbas resit"),
                              detail: tr("超市、市场或任何商店的收据都可以，包括朋友付的。", "Any shop, supermarket or market receipt, including ones a friend paid.", "Mana-mana resit kedai, pasar raya atau pasar, termasuk yang dibayar rakan."))
                    PriceStep(symbol: "arrow.triangle.2.circlepath",
                              title: tr("再次买到", "Buy it again", "Beli lagi"),
                              detail: tr("同一样东西再出现时，会按名称自动配对。", "When the same item shows up again, it's matched by name.", "Apabila item yang sama muncul lagi, ia dipadankan mengikut nama."))
                    PriceStep(symbol: "chart.line.uptrend.xyaxis",
                              title: tr("看价格变化", "See the change", "Lihat perubahan"),
                              detail: tr("这里会分析价格是涨了还是降了。", "See whether each price went up or down.", "Lihat sama ada setiap harga naik atau turun."))
                } header: {
                    Text(tr("怎么用", "How it works", "Cara ia berfungsi"))
                } footer: {
                    Text(tr("按商品记账的付款也会算进来。餐厅、咖啡馆、小贩和外卖的收据不算。", "Payments recorded with items count too. Restaurant, café, stall and food delivery receipts are left out.", "Bayaran yang direkod dengan item turut dikira. Resit restoran, kafe, gerai dan penghantaran makanan tidak dikira."))
                }
            }
            let hiddenCount: Int = PriceHidden.names(hiddenShops).count + PriceHidden.names(hiddenItems).count
            if hiddenCount > 0 && !searching {
                Section {
                    NavigationLink { PriceHiddenView() } label: {
                        Label(tr("已隐藏（\(hiddenCount)）", LocalizedPhrase("Hidden (\(hiddenCount))"), "Disembunyikan (\(hiddenCount))"), systemImage: "eye.slash")
                    }
                    .accessibilityIdentifier("prices.hidden")
                } footer: {
                    Text(tr("你从追踪中拿掉的商店和商品。付款记录都还在。", "Shops and items you took out of the tracker. Their payments are kept.", "Kedai dan item yang anda keluarkan daripada penjejak. Bayarannya disimpan."))
                }
            }
        }
        .searchable(text: $search, prompt: tr("搜索商品或商店", "Search items or shops", "Cari item atau kedai"))
        .yuejiListSurface()
        .navigationTitle(tr("物价追踪", "Price tracker", "Penjejak harga"))
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Picker(tr("排序", "Sort", "Susun"), selection: $sort) {
                        ForEach(PriceSort.allCases) { option in
                            Text(Self.title(option)).tag(option)
                        }
                    }
                } label: {
                    Label(tr("排序", "Sort", "Susun"), systemImage: "arrow.up.arrow.down")
                }
            }
        }
        .sheet(isPresented: $scanning) { PriceScanView() }
        .task(id: marketState) { market = await PriceAlertMarket.prices(state: marketState) }
    }
    /// Takes an item out of the tracker; its payments stay.
    private func hideItem(_ name: String) {
        FeedbackHaptics.selection()
        withAnimation { hiddenItems = PriceHidden.adding(name, to: hiddenItems) }
    }
    /// Takes every receipt from a shop out of the tracker, for a restaurant the rules missed.
    private func stopTracking(_ name: String) {
        FeedbackHaptics.selection()
        withAnimation {
            hiddenShops = PriceHidden.adding(name, to: hiddenShops)
            shop = nil
        }
    }
    /// Meals out are left out, so prices compare the things bought.
    static var mealsNote: String {
        tr("餐厅、咖啡馆、小贩和外卖的收据不算在内，这里只比较买到的东西。", "Restaurant, café, stall and food delivery receipts are left out, so this compares the things you buy.", "Resit restoran, kafe, gerai dan penghantaran makanan tidak dikira, jadi ini membandingkan barang yang anda beli.")
    }
    static func counts(_ items: [TrackedItem]) -> [PriceFilter: Int] {
        var result: [PriceFilter: Int] = [:]
        for option in PriceFilter.allCases {
            var count = 0
            for item in items where option.matches(item) { count += 1 }
            result[option] = count
        }
        return result
    }
    static func title(_ sort: PriceSort) -> String {
        switch sort {
        case .rise: return tr("涨幅最大", "Biggest rise", "Kenaikan terbesar")
        case .drop: return tr("降幅最大", "Biggest drop", "Penurunan terbesar")
        case .recent: return tr("最近买的", "Most recent", "Terkini")
        case .name: return tr("名称", "Name", "Nama")
        }
    }
}

extension PriceTrend {
    var symbol: String {
        switch self {
        case .dearer: return "arrow.up.right"
        case .cheaper: return "arrow.down.right"
        case .steady: return "equal"
        case .once: return "sparkle"
        }
    }
    var color: Color {
        switch self {
        case .dearer: return Color.orange
        case .cheaper: return IslandPalette.mint
        case .steady, .once: return Color.secondary
        }
    }
}

extension PriceFilter {
    var title: String {
        switch self {
        case .all: return tr("全部", "All", "Semua")
        case .dearer: return tr("变贵", "Dearer", "Lebih mahal")
        case .cheaper: return tr("变便宜", "Cheaper", "Lebih murah")
        case .steady: return tr("持平", "Steady", "Stabil")
        case .once: return tr("只见过一次", "Seen once", "Dilihat sekali")
        }
    }
}

/// Up, down or steady overall, with the counts and the biggest moves.
private struct PriceSummaryCard: View {
    let summary: PriceSummary
    private var headline: String {
        switch summary.direction {
        case .dearer: return tr("整体价格在上涨", "Prices are going up", "Harga sedang naik")
        case .cheaper: return tr("整体价格在下降", "Prices are coming down", "Harga sedang turun")
        default: return tr("整体价格持平", "Prices are holding steady", "Harga kekal stabil")
        }
    }
    var body: some View {
        let average: String = PriceTracker.percentText(summary.averageChange)
        let tracked: Int = summary.tracked
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Image(systemName: summary.direction.symbol)
                    .font(.title2.weight(.bold))
                    .foregroundStyle(summary.direction.color)
                    .frame(width: 44, height: 44)
                    .background(summary.direction.color.opacity(0.14), in: Circle())
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(headline).font(.headline)
                    Text(tr("\(tracked) 样商品平均 \(average)", LocalizedPhrase("\(average) on average across \(tracked) items"), "\(average) secara purata bagi \(tracked) item"))
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            }
            HStack(spacing: 8) {
                PriceCountPill(trend: .dearer, count: summary.dearer, label: tr("变贵", "dearer", "lebih mahal"))
                PriceCountPill(trend: .cheaper, count: summary.cheaper, label: tr("变便宜", "cheaper", "lebih murah"))
                PriceCountPill(trend: .steady, count: summary.steady, label: tr("持平", "steady", "stabil"))
            }
            if let rise = summary.biggestRise {
                LabeledContent(tr("涨最多", "Biggest rise", "Naik paling banyak")) {
                    Text(rise.name + " " + PriceTracker.percentText(rise.change)).foregroundStyle(Color.orange).lineLimit(1)
                }
                .font(.subheadline)
            }
            if let drop = summary.biggestDrop {
                LabeledContent(tr("降最多", "Biggest drop", "Turun paling banyak")) {
                    Text(drop.name + " " + PriceTracker.percentText(drop.change)).foregroundStyle(IslandPalette.mint).lineLimit(1)
                }
                .font(.subheadline)
            }
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }
}

private struct PriceCountPill: View {
    let trend: PriceTrend
    let count: Int
    let label: String
    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: trend.symbol).font(.caption.weight(.bold))
            Text("\(count) " + label).font(.caption.weight(.semibold)).monospacedDigit()
        }
        .foregroundStyle(trend.color)
        .padding(.horizontal, 10).padding(.vertical, 5)
        .background(trend.color.opacity(0.12), in: Capsule())
    }
}

/// Quiet filter chips (green when chosen) and a shop menu.
private struct PriceFilterBar: View {
    @Binding var filter: PriceFilter
    @Binding var shop: String?
    let active: PriceFilter
    let shops: [String]
    let counts: [PriceFilter: Int]
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(PriceFilter.allCases) { option in
                    let count: Int = counts[option] ?? 0
                    PriceChip(title: option.title + " \(count)", selected: active == option) {
                        withAnimation(YueJiMotion.standard) { filter = option }
                    }
                }
                if shops.count > 1 {
                    Menu {
                        Button(tr("所有商店", "All shops", "Semua kedai")) { shop = nil }
                        ForEach(shops, id: \.self) { name in
                            Button(name) { shop = name }
                        }
                    } label: {
                        PriceChipLabel(title: (shop ?? tr("所有商店", "All shops", "Semua kedai")) + " ▾", selected: shop != nil)
                    }
                }
            }
            .padding(.horizontal, 20)
        }
    }
}

private struct PriceChip: View {
    let title: String
    let selected: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) { PriceChipLabel(title: title, selected: selected) }
            .buttonStyle(.plain)
            .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct PriceChipLabel: View {
    let title: String
    let selected: Bool
    var body: some View {
        Text(title)
            .font(.subheadline.weight(selected ? .semibold : .regular))
            .lineLimit(1)
            .foregroundStyle(selected ? IslandPalette.leaf : Color.primary)
            .padding(.horizontal, 14).padding(.vertical, 7)
            .background(selected ? IslandPalette.leaf.opacity(0.16) : IslandTheme.card, in: Capsule())
    }
}

/// Every price-only receipt, newest first.
struct PriceChecksListView: View {
    @EnvironmentObject private var model: LedgerModel
    var body: some View {
        let checks: [PriceCheck] = model.ledger.priceChecks.sorted { (a: PriceCheck, b: PriceCheck) -> Bool in a.date > b.date }
        List {
            ForEach(checks) { check in
                NavigationLink { PriceCheckDetailView(id: check.id) } label: { PriceCheckRow(check: check) }
                    .swipeActions {
                        Button(role: .destructive) {
                            let id: String = check.id
                            model.change { $0.deletePriceCheck(id: id) }
                            PriceReceiptPhotos.remove(id)
                        } label: { Label(tr("删除", "Delete", "Padam"), systemImage: "trash") }
                    }
            }
        }
        .yuejiListSurface()
        .navigationTitle(tr("扫描过的收据", "Scanned receipts", "Resit diimbas"))
    }
}

/// One price-only receipt: shop, date, photo and every item, each linked to its price history.
struct PriceCheckDetailView: View {
    @EnvironmentObject private var model: LedgerModel
    @Environment(\.dismiss) private var dismiss
    let id: String
    @State private var photo: UIImage?
    @State private var showingPhoto = false
    @State private var confirmingDelete = false
    private var check: PriceCheck? { model.ledger.priceChecks.first { $0.id == id } }
    var body: some View {
        let tracked: [TrackedItem] = PriceTracker.items(model.ledger, minimumDays: 1)
        List {
            if let check {
                Section {
                    LabeledContent(tr("商店", "Shop", "Kedai"), value: check.shop)
                    LabeledContent(tr("日期", "Date", "Tarikh"), value: dateLabel(check.date))
                    LabeledContent(tr("合计", "Total", "Jumlah")) { Text(money(check.total)).monospacedDigit() }
                } footer: {
                    Text(tr("只记价格，不算消费。", "Kept for prices only; not counted as spending.", "Untuk harga sahaja; tidak dikira sebagai perbelanjaan."))
                }
                if let photo {
                    Section(tr("收据照片", "Receipt photo", "Foto resit")) {
                        Button { showingPhoto = true } label: {
                            Image(uiImage: photo).resizable().scaledToFit()
                                .frame(maxWidth: .infinity, maxHeight: 280)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .accessibilityLabel(tr("收据照片，点一下放大", "Receipt photo. Tap to enlarge.", "Foto resit. Ketik untuk besarkan."))
                        }
                        .buttonStyle(.plain)
                    }
                }
                Section(tr("商品", "Items", "Item")) {
                    ForEach(check.items) { line in
                        if let item = Self.match(line, in: tracked) {
                            NavigationLink { PriceItemView(item: item) } label: { PriceCheckLineRow(line: line, trend: item.trend) }
                        } else {
                            PriceCheckLineRow(line: line, trend: nil)
                        }
                    }
                }
                Section {
                    Button(role: .destructive) { confirmingDelete = true } label: {
                        Label(tr("删除这张收据", "Delete this receipt", "Padam resit ini"), systemImage: "trash")
                    }
                }
            } else {
                IslandEmptyState(title: tr("这张收据已删除", "This receipt was deleted", "Resit ini telah dipadam"), mood: .sad)
                    .listRowBackground(Color.clear)
            }
        }
        .yuejiListSurface()
        .navigationTitle(check?.shop ?? tr("收据", "Receipt", "Resit"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { if photo == nil { photo = PriceReceiptPhotos.image(id) } }
        .sheet(isPresented: $showingPhoto) {
            if let photo { ReceiptPhotoViewer(image: photo) }
        }
        .confirmationDialog(tr("删除这张收据？", "Delete this receipt?", "Padam resit ini?"), isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button(tr("删除", "Delete", "Padam"), role: .destructive) { delete() }
        } message: {
            Text(tr("它的价格会从追踪里移除。", "Its prices leave the tracker.", "Harganya akan dikeluarkan daripada penjejak."))
        }
    }
    private static func match(_ line: PriceCheck.Item, in items: [TrackedItem]) -> TrackedItem? {
        let key: String = TaxRelief.words(line.name).joined(separator: " ")
        for item in items where item.key == key { return item }
        return nil
    }
    private func delete() {
        let target: String = id
        model.change { $0.deletePriceCheck(id: target) }
        PriceReceiptPhotos.remove(target)
        dismiss()
    }
}

private struct PriceCheckLineRow: View {
    let line: PriceCheck.Item
    let trend: PriceTrend?
    var body: some View {
        HStack(spacing: 8) {
            Text(line.name).lineLimit(2)
            if let count = line.quantity, count > 1 {
                Text("×\(count)").font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            if let trend, trend != .once {
                Image(systemName: trend.symbol).font(.caption.weight(.bold)).foregroundStyle(trend.color).accessibilityHidden(true)
            }
            Text(money(line.unitCents)).monospacedDigit()
        }
    }
}

/// A receipt photo filling the screen, to read the small print.
private struct ReceiptPhotoViewer: View {
    @Environment(\.dismiss) private var dismiss
    let image: UIImage
    var body: some View {
        NavigationStack {
            ScrollView {
                Image(uiImage: image).resizable().scaledToFit().frame(maxWidth: .infinity)
                    .accessibilityLabel(tr("收据照片", "Receipt photo", "Foto resit"))
            }
            .navigationTitle(tr("收据照片", "Receipt photo", "Foto resit")).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(tr("完成", "Done", "Selesai")) { dismiss() } } }
        }
    }
}

extension PriceReceiptPhotos {
    static func image(_ id: String) -> UIImage? { data(id).flatMap { UIImage(data: $0) } }
    /// Scaled down to keep the text readable without filling the phone.
    static func saveImage(_ image: UIImage, for id: String) {
        let longest: CGFloat = max(image.size.width, image.size.height)
        guard longest > 0 else { return }
        let scale: CGFloat = min(1, 2000 / longest)
        let size = CGSize(width: (image.size.width * scale).rounded(), height: (image.size.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let resized: UIImage = UIGraphicsImageRenderer(size: size, format: format).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        guard let data = resized.jpegData(compressionQuality: 0.75) else { return }
        save(data, for: id)
    }
}

/// The way into price-only scanning, in the same row style as the app's other tool rows.
private struct PriceScanRow: View {
    var body: some View {
        HStack(spacing: 14) {
            IslandIconTile(symbol: "doc.text.viewfinder", color: IslandPalette.leaf, size: 36, filled: true)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(tr("扫描收据记价格", "Scan a receipt for prices", "Imbas resit untuk harga"))
                    .font(.body.weight(.semibold)).foregroundStyle(.primary)
                Text(tr("别人付的也可以，不会算成你的消费", "Even if someone else paid. Never counted as your spending.", "Walaupun orang lain bayar. Tidak dikira sebagai perbelanjaan anda."))
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

/// One step of how the price tracker works, shown until there are prices to follow.
private struct PriceStep: View {
    let symbol: String
    let title: String
    let detail: String
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .foregroundStyle(IslandPalette.leaf)
                .frame(width: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(detail).font(.footnote).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}

private struct PriceCheckRow: View {
    let check: PriceCheck
    var body: some View {
        let count: Int = check.items.count
        HStack(spacing: 12) {
            Image(systemName: "doc.text.viewfinder").font(.title3).foregroundStyle(IslandPalette.leaf).frame(width: 28).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(check.shop).lineLimit(1)
                Text(dateLabel(check.date) + " · " + tr("\(count) 件商品", LocalizedPhrase("\(count) items"), "\(count) item")).font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Text(money(check.total)).font(.subheadline).monospacedDigit().foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Scans a receipt only to follow its prices. Nothing is added to spending, budgets, accounts or friends.
struct PriceScanView: View {
    @Environment(\.locale) private var uiLocale
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var scanningImage: UIImage?
    @EnvironmentObject private var model: LedgerModel
    @AppStorage(YueJiAI.Feature.receipt.key) private var aiProvider = YueJiAI.provider(for: .receipt)
    @AppStorage("receiptUseAppleAI.v1") private var receiptAI = true
    @State private var photo: PhotosPickerItem?
    /// Shelf price tags instead of a receipt: each tag adds one line.
    @State private var tags = false
    @State private var tagPhotos: [PhotosPickerItem] = []
    @State private var camera = false
    @State private var busy = false
    @State private var scanned = false
    @State private var shop = ""
    @State private var date = Date()
    @State private var drafts: [PriceDraft] = []
    @State private var notice = ""
    @State private var receiptImage: UIImage?
    @State private var error: String?
    @State private var reading: Task<Void, Never>?
    private var ready: [PriceCheck.Item] { drafts.compactMap { $0.item } }
    private var canSave: Bool {
        scanned && !busy && !ready.isEmpty && !shop.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
    var body: some View {
        let _ = uiLocale.identifier
        NavigationStack {
            Form {
                Section {
                    Picker(tr("扫描什么", "What to scan", "Apa yang diimbas"), selection: $tags) {
                        Text(tr("收据", "Receipt", "Resit")).tag(false)
                        Text(tr("价格标签", "Price tags", "Tanda harga")).tag(true)
                    }
                    .pickerStyle(.segmented)
                    .disabled(busy)
                    .accessibilityIdentifier("prices.scan.mode")
                    Button { camera = true } label: { Label(scanTitle, systemImage: tags ? "tag" : "doc.viewfinder") }
                        .disabled(!VNDocumentCameraViewController.isSupported || busy)
                    if tags {
                        PhotosPicker(selection: $tagPhotos, maxSelectionCount: 20, matching: .images) {
                            Label(tr("选择标签照片（可多张）", "Choose tag photos (several at once)", "Pilih foto tanda (beberapa sekali gus)"), systemImage: "photo.on.rectangle")
                        }.disabled(busy)
                    } else {
                        PhotosPicker(selection: $photo, matching: .images) {
                            Label(tr("选择收据照片", "Choose receipt photo", "Pilih foto resit"), systemImage: "photo")
                        }.disabled(busy)
                    }
                    if !scanned {
                        Button { startManually() } label: { Label(tr("手动输入价格", "Enter prices by hand", "Masukkan harga secara manual"), systemImage: "square.and.pencil") }
                            .disabled(busy)
                    }
                    if busy {
                        if let scanningImage {
                            ReceiptScanningCard(image: scanningImage, label: tr("正在读取商品和价格…", "Reading items and prices…", "Membaca item dan harga…"))
                        } else {
                            ProgressView(tr("正在读取商品和价格…", "Reading items and prices…", "Membaca item dan harga…"))
                        }
                    }
                } footer: {
                    Text(scanFooter)
                }
                // The same reader as receipt scanning: Apple on-device (free, offline) or Gemini.
                Section {
                    AIProviderPicker(feature: .receipt).disabled(busy)
                    Toggle(tr("使用 AI 整理收据", "Organize receipt with AI", "Susun resit dengan AI"), isOn: $receiptAI).disabled(busy)
                } header: {
                    Text(tr("读取方式", "How it's read", "Cara dibaca"))
                } footer: {
                    Text(tr("Apple 本机免费、离线，照片不离开 iPhone；需要支持 Apple 智能的 iPhone。关掉 AI 也能用本机文字识别。", "Apple on-device is free and offline, and the photo stays on your iPhone; it needs an iPhone with Apple Intelligence. With AI off, on-device text reading still works.", "Apple setempat percuma dan luar talian, dan foto kekal pada iPhone; ia memerlukan iPhone dengan Apple Intelligence. Dengan AI dimatikan, bacaan teks setempat masih berfungsi."))
                }
                if scanned {
                    Section(tr("收据", "Receipt", "Resit")) {
                        TextField(tr("商店名称", "Shop name", "Nama kedai"), text: $shop)
                        DatePicker(tr("日期", "Date", "Tarikh"), selection: $date, in: ...Date(), displayedComponents: .date)
                        if !notice.isEmpty { Text(notice).font(.caption).foregroundStyle(.orange) }
                        if let receiptImage {
                            DisclosureGroup(tr("查看收据照片", "View receipt photo", "Lihat foto resit")) {
                                Image(uiImage: receiptImage).resizable().scaledToFit()
                                    .accessibilityLabel(tr("收据照片", "Receipt photo", "Foto resit"))
                            }
                        }
                    }
                    Section {
                        ForEach($drafts) { $draft in
                            PriceDraftRow(draft: $draft)
                        }
                        .onDelete { offsets in drafts.remove(atOffsets: offsets) }
                        Button { drafts.append(PriceDraft(name: "", price: "")) } label: {
                            Label(tr("添加商品", "Add item", "Tambah item"), systemImage: "plus.circle")
                        }
                    } header: {
                        Text(tr("商品单价", "Price of each item", "Harga setiap item"))
                    } footer: {
                        Text(tr("向左滑动可以删掉不想追踪的商品。", "Swipe left to remove items you don't want to follow.", "Leret ke kiri untuk buang item yang tidak mahu dijejak."))
                    }
                }
            }
            .navigationTitle(tr("只记价格", "Scan for prices", "Imbas untuk harga")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(tr("取消", "Cancel", "Batal")) { reading?.cancel(); dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(tr("保存", "Save", "Simpan")) { save() }.disabled(!canSave)
                }
            }
            .sheet(isPresented: $camera) {
                ReceiptCamera { result in
                    camera = false
                    switch result {
                    case .success(let data):
                        if let data { read(data) }
                    case .failure(let failure):
                        error = failure.localizedDescription
                    }
                }
            }
            .onChange(of: tagPhotos) { _, items in
                guard !items.isEmpty else { return }
                reading?.cancel()
                reading = Task {
                    for item in items {
                        if Task.isCancelled { break }
                        if let data = try? await item.loadTransferable(type: Data.self) { await addTag(data) }
                    }
                    tagPhotos = []
                }
            }
            .onChange(of: photo) { _, item in
                guard let item else { return }
                reading?.cancel()
                reading = Task {
                    if let data = try? await item.loadTransferable(type: Data.self) {
                        await recognize(data)
                    } else {
                        error = tr("无法打开这张照片。", "Unable to open this photo.", "Tidak dapat membuka foto ini.")
                    }
                    photo = nil
                }
            }
            .alert(tr("无法完成", "Unable to finish", "Tidak dapat diselesaikan"), isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("OK", role: .cancel) { error = nil }
            } message: {
                Text(error ?? "")
            }
        }
    }
    private var scanTitle: String {
        tags ? tr("拍一张价格标签", "Scan a price tag", "Imbas tanda harga") : tr("扫描收据", "Scan receipt", "Imbas resit")
    }
    private var scanFooter: String {
        if tags {
            return tr("买之前比价用：在店里拍货架上的价格标签，一张一行，商店名称填一次就好。不用买也能记下这家店的价格，价格追踪会告诉你哪家店最便宜。", "For comparing before you buy: photograph a shop's shelf price tags, one line each, and type the shop once. You keep that shop's prices without buying anything, and Price tracker shows which shop is cheapest.", "Untuk membanding sebelum membeli: ambil foto tanda harga di rak kedai, satu baris setiap satu, dan taip nama kedai sekali. Harga kedai itu disimpan tanpa membeli apa-apa, dan Penjejak harga menunjukkan kedai paling murah.")
        }
        return tr("只保存价格，不会记成你的消费，也不影响预算和账户。适合别人付款的收据，或想比较价格时使用。", "Only the prices are kept. Nothing is added to your spending, budgets or accounts, so it suits receipts someone else paid or prices you want to compare.", "Hanya harga disimpan. Tiada apa ditambah pada perbelanjaan, bajet atau akaun anda, sesuai untuk resit yang dibayar orang lain atau harga untuk dibandingkan.")
    }
    private func startManually() {
        drafts = [PriceDraft(name: "", price: "")]
        withAnimation(.snappy) { scanned = true }
    }
    private func read(_ data: Data) {
        reading?.cancel()
        let tag: Bool = tags
        reading = Task { if tag { await addTag(data) } else { await recognize(data) } }
    }
    /// Reads one price tag on the iPhone and adds it as a line, keeping the lines already there.
    @MainActor private func addTag(_ data: Data) async {
        busy = true
        scanningImage = UIImage(data: data)
        defer { busy = false; scanningImage = nil }
        do {
            let found: PriceDraft? = try await PriceTag.read(data)
            guard !Task.isCancelled else { return }
            guard let found else {
                notice = tr("没在这张标签上找到价格，靠近一点，让价格在画面里。", "No price found on that tag. Move closer with the price in view.", "Tiada harga dijumpai pada tanda itu. Dekatkan dengan harga dalam bingkai.")
                if !scanned { startManually() }
                return
            }
            var list: [PriceDraft] = []
            for draft in drafts where !(draft.name.trimmingCharacters(in: .whitespaces).isEmpty && draft.price.isEmpty) { list.append(draft) }
            list.append(found)
            withAnimation(.snappy) {
                drafts = list
                scanned = true
            }
            let name: String = found.name
            let price: String = found.price
            notice = tr("已加入 \(name) · RM \(price)。可以拍下一张。", LocalizedPhrase("Added \(name) · RM \(price). Scan the next tag."), "Ditambah \(name) · RM \(price). Imbas tanda seterusnya.")
        } catch is CancellationError {
            return
        } catch {
            self.error = error.localizedDescription
        }
    }
    @MainActor private func recognize(_ data: Data) async {
        busy = true
        scanningImage = UIImage(data: data)
        defer { busy = false; scanningImage = nil }
        do {
            let receipt: ScannedReceipt = try await ReceiptRecognizer.scan(data, provider: aiProvider, useAI: receiptAI)
            guard !Task.isCancelled else { return }
            shop = receipt.merchant
            date = min(receipt.date ?? Date(), Date())
            var found: [PriceDraft] = PriceDraft.from(receipt.items)
            notice = found.isEmpty ? tr("没有读到商品，请手动添加。", "No items were found. Add them by hand.", "Tiada item dijumpai. Tambah secara manual.") : receipt.scanNotice
            let code: String = receipt.currency
            if code != "MYR" && Currency.codes.contains(code) && !found.isEmpty {
                // Prices are followed in ringgit: a foreign receipt is converted at today's rate.
                do {
                    let quote: RateQuote = try await FXService.fetch(code)
                    guard !Task.isCancelled else { return }
                    found = PriceDraft.inRinggit(found, rate: quote.value)
                    let rateText: String = quote.text
                    notice = tr("已按 1 \(code) = RM \(rateText) 换算成马币。", LocalizedPhrase("Converted to ringgit at 1 \(code) = RM \(rateText)."), "Ditukar kepada ringgit pada 1 \(code) = RM \(rateText).")
                } catch {
                    guard !Task.isCancelled else { return }
                    // Never keep foreign prices as if they were ringgit.
                    var blank: [PriceDraft] = []
                    for draft in found { blank.append(PriceDraft(name: draft.name, price: "", quantity: draft.quantity)) }
                    found = blank
                    notice = tr("拿不到 \(code) 汇率，请用马币填写价格。", LocalizedPhrase("Couldn't get the \(code) rate. Enter the prices in ringgit."), "Tidak dapat kadar \(code). Isi harga dalam ringgit.")
                }
            }
            receiptImage = UIImage(data: data)
            drafts = []
            withAnimation(.snappy) { scanned = true }
            if found.isEmpty {
                drafts = [PriceDraft(name: "", price: "")]
            } else if reduceMotion || !ElegantMotion.enabled || found.count > 20 {
                drafts = found
            } else {
                // The items appear one by one, as if read off the receipt.
                for draft in found {
                    try? await Task.sleep(for: .milliseconds(70))
                    guard !Task.isCancelled else { return }
                    withAnimation(.snappy) { drafts.append(draft) }
                }
            }
        } catch is CancellationError {
            return
        } catch {
            self.error = error.localizedDescription
        }
    }
    private func save() {
        let check = PriceCheck(shop: shop.trimmingCharacters(in: .whitespacesAndNewlines), date: date, items: ready)
        do { try check.validate() } catch { self.error = error.localizedDescription; return }
        let dearer: [String] = PriceAlerts.dearer(in: check, comparedWith: model.ledger)
        let meal: Bool = MealsOut.isMeal(check)
        model.perform(key: "price-check", postRecurring: false, action: { ledger in
            try ledger.savePriceCheck(check)
        }, completion: { _ in
            if let receiptImage { PriceReceiptPhotos.saveImage(receiptImage, for: check.id) }
            model.showSaved(message: Self.savedMessage(dearer, meal: meal))
            dismiss()
        }, failure: { self.error = $0.localizedDescription })
    }
    /// "Saved", or which items cost more than last time.
    static func savedMessage(_ dearer: [String], meal: Bool = false) -> String {
        if meal { return tr("已保存 · 餐厅收据不追踪价格", "Saved · meals out aren't price-tracked", "Disimpan · makan di luar tidak dijejak harga") }
        let count: Int = dearer.count
        if count == 0 { return tr("已保存", "Saved", "Disimpan") }
        if count == 1, let name = dearer.first {
            return tr("已保存 · \(name) 比上次贵", LocalizedPhrase("Saved · \(name) is dearer than last time"), "Disimpan · \(name) lebih mahal daripada sebelum ini")
        }
        return tr("已保存 · \(count) 样比上次贵", LocalizedPhrase("Saved · \(count) items dearer than last time"), "Disimpan · \(count) item lebih mahal daripada sebelum ini")
    }
}

private struct PriceDraftRow: View {
    @Binding var draft: PriceDraft
    var body: some View {
        HStack(spacing: 8) {
            TextField(tr("商品名称", "Item name", "Nama item"), text: $draft.name)
            if draft.quantity > 1 {
                Text("×\(draft.quantity)").font(.caption).foregroundStyle(.secondary)
            }
            Text("RM").foregroundStyle(.secondary)
            TextField("0.00", text: $draft.price)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .frame(maxWidth: 90)
                .accessibilityLabel(tr("单价", "Price of one", "Harga seunit"))
        }
    }
}

struct PriceItemRow: View {
    let item: TrackedItem
    private var detail: String {
        if item.seenOnce { return money(item.latest) + " · " + item.lastShop + " · " + dateLabel(item.lastDate) }
        return money(item.first) + " → " + money(item.latest) + " · " + item.lastShop
    }
    var body: some View {
        let trend: PriceTrend = item.trend
        HStack(spacing: 12) {
            Image(systemName: trend.symbol)
                .font(.footnote.weight(.bold))
                .foregroundStyle(trend.color)
                .frame(width: 28, height: 28)
                .background(trend.color.opacity(0.12), in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name).lineLimit(1)
                Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            if trend == .once {
                Text(tr("新", "New", "Baru")).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            } else {
                Text(PriceTracker.percentText(item.change)).font(.subheadline.weight(.semibold).monospacedDigit()).foregroundStyle(trend.color)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// The shops and items taken out of the price tracker, to bring back.
struct PriceHiddenView: View {
    @AppStorage(PriceHidden.shopsKey) private var hiddenShops = ""
    @AppStorage(PriceHidden.itemsKey) private var hiddenItems = ""
    var body: some View {
        let shops: [String] = PriceHidden.names(hiddenShops)
        let items: [String] = PriceHidden.names(hiddenItems)
        List {
            if shops.isEmpty && items.isEmpty {
                Text(tr("没有隐藏的商店或商品", "Nothing is hidden", "Tiada yang disembunyikan")).foregroundStyle(.secondary)
            }
            if !shops.isEmpty {
                Section {
                    ForEach(shops, id: \.self) { name in
                        PriceHiddenRow(name: name, symbol: "storefront") {
                            withAnimation { hiddenShops = PriceHidden.removing(name, from: hiddenShops) }
                        }
                    }
                } header: {
                    Text(tr("商店", "Shops", "Kedai"))
                }
            }
            if !items.isEmpty {
                Section {
                    ForEach(items, id: \.self) { name in
                        PriceHiddenRow(name: name, symbol: "tag") {
                            withAnimation { hiddenItems = PriceHidden.removing(name, from: hiddenItems) }
                        }
                    }
                } header: {
                    Text(tr("商品", "Items", "Item"))
                }
            }
        }
        .yuejiListSurface()
        .navigationTitle(tr("已隐藏", "Hidden", "Disembunyikan"))
    }
}

private struct PriceHiddenRow: View {
    let name: String
    let symbol: String
    let restore: () -> Void
    var body: some View {
        HStack(spacing: 12) {
            Label(name, systemImage: symbol).lineLimit(2)
            Spacer(minLength: 8)
            Button(tr("恢复", "Show again", "Tunjuk semula"), action: restore)
                .buttonStyle(.borderless)
                .font(.subheadline)
        }
        .swipeActions {
            Button(action: restore) { Label(tr("恢复", "Show again", "Tunjuk semula"), systemImage: "eye") }
                .tint(IslandPalette.mint)
        }
    }
}

struct PriceItemView: View {
    let item: TrackedItem
    @Environment(\.dismiss) private var dismiss
    @State private var shared: [OpenPrice] = []
    @AppStorage(PriceHidden.shopsKey) private var hiddenShops = ""
    @AppStorage(PriceHidden.itemsKey) private var hiddenItems = ""
    @State private var marketCode: Int?
    @State private var linking = false
    /// The barcode scanned for this item, if any.
    private var barcode: String? { PriceBarcodes.code(for: item.key) }
    /// The shops this item was bought at, latest first, up to three.
    private var shopNames: [String] {
        var seen = Set<String>()
        var result: [String] = []
        for point in item.points.reversed() where !point.shop.isEmpty {
            let key: String = friendKey(point.shop)
            if seen.contains(key) { continue }
            seen.insert(key)
            result.append(point.shop)
            if result.count == 3 { break }
        }
        return result
    }
    /// Whether the price went up or down since the first purchase, in words.
    private var verdict: String {
        let percent: Int = abs(Int((item.change * 100).rounded()))
        switch item.trend {
        case .dearer: return tr("比第一次买贵了 \(percent)%", LocalizedPhrase("\(percent)% dearer than the first time"), "\(percent)% lebih mahal daripada kali pertama")
        case .cheaper: return tr("比第一次买便宜了 \(percent)%", LocalizedPhrase("\(percent)% cheaper than the first time"), "\(percent)% lebih murah daripada kali pertama")
        case .steady: return tr("和第一次买的价格差不多", "About the same as the first time", "Lebih kurang sama seperti kali pertama")
        case .once: return tr("只见过一次，再买一次就能比较", "Seen once. Buy it again to compare.", "Dilihat sekali. Beli lagi untuk membandingkan.")
        }
    }
    private var sinceLast: String? {
        guard let previous = item.previous, let change = item.recentChange, !item.seenOnce else { return nil }
        let before: String = money(previous)
        let now: String = money(item.latest)
        let shown: String = PriceTracker.percentText(change)
        return tr("上次 \(before)，这次 \(now)（\(shown)）", LocalizedPhrase("Last time \(before), now \(now) (\(shown))"), "Kali lepas \(before), kini \(now) (\(shown))")
    }
    var body: some View {
        let purchases: [PricePoint] = Array(item.points.reversed())
        let shops: [ShopPrice] = item.shopPrices
        List {
            Section {
                Label(verdict, systemImage: item.trend.symbol)
                    .font(.headline)
                    .foregroundStyle(item.trend.color)
                if let sinceLast {
                    Text(sinceLast).font(.subheadline)
                }
                LabeledContent(tr("最新", "Latest", "Terkini"), value: money(item.latest))
                if !item.seenOnce {
                    LabeledContent(tr("平均", "Average", "Purata"), value: money(item.average))
                    if let low = item.lowest {
                        LabeledContent(tr("最便宜", "Cheapest", "Termurah"), value: "\(money(low.unitCents)) · \(low.shop)")
                    }
                }
            } header: {
                Text(tr("价格分析", "Price analysis", "Analisis harga"))
            }
            Section {
                if let code = marketCode {
                    MarketComparison(code: code, paid: item.latest)
                    Button(tr("换一个对比商品", "Compare with another item", "Banding dengan item lain")) { linking = true }
                    Button(tr("取消对比", "Stop comparing", "Berhenti membanding"), role: .destructive) {
                        MarketPrices.setLink(nil, for: item.key)
                        marketCode = nil
                    }
                } else {
                    MarketLinkRows(itemName: item.name, choose: { code in
                        MarketPrices.setLink(code, for: item.key)
                        marketCode = code
                    }, browse: { linking = true })
                }
            } header: {
                Text(tr("市场价格", "Market price", "Harga pasaran"))
            } footer: {
                Text(tr("来源：KPDN PriceCatcher（data.gov.my），各商店价格的中位数。", "Source: KPDN PriceCatcher (data.gov.my), the median across shops.", "Sumber: KPDN PriceCatcher (data.gov.my), median merentas kedai."))
            }
            if let code = marketCode {
                Section {
                    NearbyShopsList(code: code, paid: item.latest)
                } header: {
                    Text(tr("附近商店", "Shops near you", "Kedai berdekatan"))
                } footer: {
                    Text(tr("KPDN 人员最近在你的地区查到的价格，最便宜的在前。地区可在“官方市场价格”里更改。", "Prices KPDN's officers checked recently in your district, cheapest first. Change the area under Official market prices.", "Harga yang disemak pegawai KPDN baru-baru ini di daerah anda, termurah dahulu. Tukar kawasan di Harga pasaran rasmi."))
                }
            }
            if !item.seenOnce {
                Section {
                    PriceHistoryChart(points: item.points)
                }
            }
            if shops.count > 1 {
                Section {
                    ForEach(shops) { price in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(price.shop).lineLimit(1)
                                Text(tr("\(price.count) 次", LocalizedPhrase("\(price.count)×"), "\(price.count)×")).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 8)
                            if price.id == shops.first?.id {
                                Text(tr("最便宜", "Cheapest", "Termurah"))
                                    .font(.caption.weight(.semibold)).foregroundStyle(IslandPalette.mint)
                                    .padding(.horizontal, 8).padding(.vertical, 2)
                                    .background(IslandPalette.mint.opacity(0.14), in: Capsule())
                            }
                            Text(money(price.cents)).monospacedDigit()
                        }
                        .accessibilityElement(children: .combine)
                    }
                } header: {
                    Text(tr("各商店平均价", "Average by shop", "Purata mengikut kedai"))
                }
            }
            // Prices for this item's own barcode when one was scanned for it, otherwise matched by name.
            let exact: [OpenPrice] = barcode.map { code in shared.filter { $0.code == code } } ?? []
            let others: [OpenPrice] = exact.isEmpty ? OpenPrices.matches(for: item.name, in: shared) : Array(exact.prefix(5))
            if !others.isEmpty {
                Section {
                    ForEach(others) { price in OpenPriceRow(price: price, paid: item.latest) }
                } header: {
                    Text(tr("其他人分享的价格", "Shared by other shoppers", "Dikongsi pembeli lain"))
                } footer: {
                    Text(OpenPricesView.attribution)
                }
            }
            Section(tr("购买记录", "Purchases", "Pembelian")) {
                ForEach(purchases) { point in
                    if point.priceOnly {
                        PricePurchaseRow(point: point)
                    } else {
                        NavigationLink { ExpenseDetailView(id: point.expenseID, embeddedInNavigation: true) } label: { PricePurchaseRow(point: point) }
                    }
                }
            }
            Section {
                Button {
                    hiddenItems = PriceHidden.adding(item.name, to: hiddenItems)
                    dismiss()
                } label: {
                    Label(tr("从追踪中隐藏这样东西", "Hide this item from the tracker", "Sembunyikan item ini daripada penjejak"), systemImage: "eye.slash")
                }
                .accessibilityIdentifier("prices.item.hide")
                ForEach(shopNames, id: \.self) { name in
                    Button {
                        hiddenShops = PriceHidden.adding(name, to: hiddenShops)
                        dismiss()
                    } label: {
                        Label(tr("不再追踪 \(name)", LocalizedPhrase("Stop tracking \(name)"), "Berhenti menjejak \(name)"), systemImage: "storefront")
                    }
                }
            } header: {
                Text(tr("不是你买的东西？", "Not something you buy?", "Bukan barang yang anda beli?"))
            } footer: {
                Text(tr("例如餐厅的菜。付款记录会保留，随时可以在“已隐藏”里恢复。", "For things like restaurant dishes. The payments are kept, and you can bring it back under Hidden.", "Untuk perkara seperti hidangan restoran. Bayaran disimpan, dan anda boleh memulihkannya di Disembunyikan."))
            }
        }
        .yuejiListSurface()
        .navigationTitle(item.name)
        .onAppear { marketCode = MarketPrices.link(for: item.key) }
        .task {
            shared = await OpenPricesStore.shared.saved()
            if let fresh = try? await OpenPricesStore.shared.prices() { shared = fresh }
        }
        .sheet(isPresented: $linking) {
            MarketLinkPicker(itemName: item.name) { code in
                MarketPrices.setLink(code, for: item.key)
                marketCode = code
            }
        }
    }
}

/// A tool row label for NavigationLinks (the list adds the chevron).
private struct PriceToolLabel: View {
    let symbol: String
    let color: Color
    let title: String
    let subtitle: String
    var body: some View {
        HStack(spacing: 14) {
            IslandIconTile(symbol: symbol, color: color, size: 36, filled: true).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.body.weight(.semibold)).foregroundStyle(.primary)
                Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}

extension MarketItem {
    /// "AYAM BERSIH - STANDARD" as "Ayam Bersih - Standard".
    var displayName: String { name.capitalized(with: Locale(identifier: "ms_MY")) }
}

/// A readable name for a PriceCatcher item group.
func marketGroupTitle(_ group: String) -> String {
    switch group {
    case "BARANGAN SEGAR": return tr("生鲜", "Fresh food", "Barangan segar")
    case "BARANGAN KERING": return tr("干货", "Dry goods", "Barangan kering")
    case "BARANGAN BERBUNGKUS": return tr("包装食品", "Packaged food", "Barangan berbungkus")
    case "MINUMAN": return tr("饮料", "Drinks", "Minuman")
    case "SUSU DAN BARANGAN BAYI": return tr("奶类与婴儿用品", "Milk & baby", "Susu & bayi")
    case "PRODUK KEBERSIHAN": return tr("清洁用品", "Cleaning & hygiene", "Kebersihan")
    case "MAKANAN SIAP MASAK": return tr("熟食", "Ready-to-eat food", "Makanan siap masak")
    case "BARANGAN KEDAI SERBANEKA": return tr("便利店商品", "Convenience store", "Kedai serbaneka")
    default: return group.capitalized
    }
}

/// Loads PriceCatcher data for the chosen area and keeps it for the screens below.
@MainActor final class MarketPriceModel: ObservableObject {
    @Published var items: [MarketItem] = []
    @Published var snapshot: MarketSnapshot?
    @Published var loading = false
    @Published var failed = false
    func load(state: String?, force: Bool = false) async {
        loading = true
        failed = false
        do {
            let list: [MarketItem] = try await MarketPriceStore.shared.items()
            let latest: MarketSnapshot = try await MarketPriceStore.shared.snapshot(state: state, force: force)
            items = list
            snapshot = latest
        } catch {
            failed = snapshot == nil
        }
        loading = false
    }
}

/// The official price of the linked item next to what the person last paid.
private struct MarketComparison: View {
    let code: Int
    let paid: Int
    @AppStorage(MarketPrices.stateKey) private var state = ""
    @StateObject private var market = MarketPriceModel()
    var body: some View {
        Group {
            if let snapshot = market.snapshot, let quote = snapshot.latest[code] {
                let official: MarketItem? = Self.item(code, in: market.items)
                let change: Double = MarketPrices.compare(paid: paid, market: quote.cents)
                let percent: Int = abs(Int((change * 100).rounded()))
                let title: String = official?.displayName ?? "#\(code)"
                let unit: String = official?.unit ?? ""
                VStack(alignment: .leading, spacing: 6) {
                    Text(title).font(.subheadline.weight(.semibold))
                    HStack {
                        Text(tr("市场价", "Market price", "Harga pasaran"))
                        Spacer()
                        Text(money(quote.cents) + " / " + unit).monospacedDigit()
                    }
                    Text(Self.verdict(change: change, percent: percent))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Self.tint(change))
                    Text(tr("\(quote.shops) 家商店 · \(snapshot.latestDate)", LocalizedPhrase("\(quote.shops) shops · \(snapshot.latestDate)"), "\(quote.shops) kedai · \(snapshot.latestDate)"))
                        .font(.caption).foregroundStyle(.secondary)
                }
                .padding(.vertical, 2)
            } else if market.loading {
                ProgressView(tr("正在读取市场价格…", "Loading market prices…", "Memuatkan harga pasaran…"))
            } else if market.failed {
                Button(tr("无法读取市场价格，点这里重试", "Couldn't load market prices. Tap to retry.", "Tidak dapat memuatkan harga. Ketik untuk cuba lagi.")) {
                    Task { await market.load(state: state.isEmpty ? nil : state, force: true) }
                }
            } else {
                Text(tr("这个地区暂时没有这项的价格", "No price for this item in this area yet", "Tiada harga untuk item ini di kawasan ini lagi")).foregroundStyle(.secondary)
            }
        }
        .task(id: state) { await market.load(state: state.isEmpty ? nil : state) }
    }
    private static func item(_ code: Int, in items: [MarketItem]) -> MarketItem? {
        for item in items where item.code == code { return item }
        return nil
    }
    private static func tint(_ change: Double) -> Color {
        if change > 0.05 { return Color.orange }
        if change < -0.05 { return IslandPalette.mint }
        return Color.secondary
    }
    private static func verdict(change: Double, percent: Int) -> String {
        if change > 0.05 { return tr("你付的比市场价贵 \(percent)%", LocalizedPhrase("You paid \(percent)% above the market price"), "Anda bayar \(percent)% lebih tinggi daripada harga pasaran") }
        if change < -0.05 { return tr("你付的比市场价便宜 \(percent)%", LocalizedPhrase("You paid \(percent)% below the market price"), "Anda bayar \(percent)% lebih rendah daripada harga pasaran") }
        return tr("和市场价差不多", "About the market price", "Lebih kurang harga pasaran")
    }
}

/// Picks the official item to compare a receipt item with; likely matches come first.
private struct MarketLinkPicker: View {
    @Environment(\.dismiss) private var dismiss
    let itemName: String
    let choose: (Int) -> Void
    @StateObject private var market = MarketPriceModel()
    @State private var search = ""
    var body: some View {
        let query: String = search.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let suggested: [MarketItem] = query.isEmpty ? MarketPrices.suggestions(for: itemName, in: market.items) : []
        let listed: [MarketItem] = query.isEmpty ? market.items : market.items.filter { $0.name.lowercased().contains(query) }
        NavigationStack {
            List {
                if market.items.isEmpty {
                    if market.failed {
                        Button(tr("无法读取商品列表，点这里重试", "Couldn't load the item list. Tap to retry.", "Tidak dapat memuatkan senarai. Ketik untuk cuba lagi.")) {
                            Task { await market.load(state: nil, force: true) }
                        }
                    } else {
                        ProgressView(tr("正在读取官方商品…", "Loading official items…", "Memuatkan item rasmi…"))
                    }
                }
                if !suggested.isEmpty {
                    Section(tr("可能是", "Likely matches", "Padanan mungkin")) {
                        ForEach(suggested) { item in row(item) }
                    }
                }
                if !listed.isEmpty {
                    Section(tr("全部官方商品", "All official items", "Semua item rasmi")) {
                        ForEach(listed) { item in row(item) }
                    }
                }
            }
            .searchable(text: $search, prompt: tr("搜索（马来文名称，例如 telur、beras）", "Search (Malay names, e.g. telur, beras)", "Cari (nama Melayu, cth. telur, beras)"))
            .navigationTitle(tr("选择对比商品", "Choose an item to compare", "Pilih item untuk dibanding")).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("取消", "Cancel", "Batal")) { dismiss() } } }
            .task { await market.load(state: nil) }
        }
    }
    private func row(_ item: MarketItem) -> some View {
        Button {
            choose(item.code)
            dismiss()
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.displayName).foregroundStyle(.primary)
                Text(item.unit + " · " + marketGroupTitle(item.group)).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

/// Every PriceCatcher item with its typical price, for the whole country or one state.
struct MarketPricesView: View {
    @AppStorage(MarketPrices.stateKey) private var state = ""
    @AppStorage(MarketPrices.districtKey) private var district = ""
    @StateObject private var market = MarketPriceModel()
    @State private var search = ""
    @State private var group = ""
    var body: some View {
        let query: String = search.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let latest: [Int: MarketQuote] = market.snapshot?.latest ?? [:]
        let shown: [MarketItem] = Self.matching(market.items, latest: latest, group: group, query: query)
        List {
            Section {
                Picker(tr("地区", "Area", "Kawasan"), selection: $state) {
                    Text(tr("全国", "Nationwide", "Seluruh negara")).tag("")
                    ForEach(MarketPrices.states, id: \.self) { name in Text(name).tag(name) }
                }
                .onChange(of: state) { _, _ in district = "" }
                // The district picks the shops compared on each item's page and the shopping list.
                MarketAreaPicker(showsState: false)
                Picker(tr("类别", "Category", "Kategori"), selection: $group) {
                    Text(tr("全部", "All", "Semua")).tag("")
                    ForEach(MarketPrices.groups, id: \.self) { name in Text(marketGroupTitle(name)).tag(name) }
                }
                if market.loading && market.snapshot == nil {
                    ProgressView(tr("正在读取最新价格…", "Loading the latest prices…", "Memuatkan harga terkini…"))
                } else if market.failed {
                    Button(tr("无法读取，点这里重试", "Couldn't load. Tap to retry.", "Tidak dapat dimuatkan. Ketik untuk cuba lagi.")) {
                        Task { await market.load(state: state.isEmpty ? nil : state, force: true) }
                    }
                } else if let snapshot = market.snapshot {
                    let checked: String = snapshot.fetchedAt.formatted(.relative(presentation: .named).locale(Locale(identifier: AppLanguage.localeID)))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(tr("价格日期：\(snapshot.latestDate)", LocalizedPhrase("Prices as of \(snapshot.latestDate)"), "Harga pada \(snapshot.latestDate)"))
                        Text(tr("最近检查新价格：\(checked)", LocalizedPhrase("Last checked for new prices \(checked)"), "Kali terakhir disemak untuk harga baharu \(checked)"))
                    }
                    .font(.footnote).foregroundStyle(.secondary)
                }
            } footer: {
                Text(tr("来源：KPDN PriceCatcher（data.gov.my）。显示各商店价格的中位数，并和上个月月底比较。", "Source: KPDN PriceCatcher (data.gov.my). Each price is the median across shops, compared with the end of last month.", "Sumber: KPDN PriceCatcher (data.gov.my). Setiap harga ialah median merentas kedai, berbanding hujung bulan lepas."))
            }
            if !shown.isEmpty {
                Section {
                    ForEach(shown) { item in
                        MarketItemRow(item: item, quote: latest[item.code], previous: market.snapshot?.previous[item.code])
                    }
                } header: {
                    Text(tr("商品（\(shown.count)）", LocalizedPhrase("Items (\(shown.count))"), "Item (\(shown.count))"))
                }
            }
        }
        .searchable(text: $search, prompt: tr("搜索（例如 telur、ayam、beras）", "Search (e.g. telur, ayam, beras)", "Cari (cth. telur, ayam, beras)"))
        .yuejiListSurface()
        .navigationTitle(tr("官方市场价格", "Official market prices", "Harga pasaran rasmi"))
        .task(id: state) { await market.load(state: state.isEmpty ? nil : state) }
        .refreshable { await market.load(state: state.isEmpty ? nil : state, force: true) }
    }
    private static func matching(_ items: [MarketItem], latest: [Int: MarketQuote], group: String, query: String) -> [MarketItem] {
        var result: [MarketItem] = []
        for item in items {
            if latest[item.code] == nil { continue }
            if !group.isEmpty && item.group != group { continue }
            if !query.isEmpty && !item.name.lowercased().contains(query) { continue }
            result.append(item)
        }
        return result
    }
}

private struct MarketItemRow: View {
    let item: MarketItem
    let quote: MarketQuote?
    let previous: Int?
    private static func trend(_ change: Double) -> PriceTrend {
        if change >= 0.05 { return .dearer }
        if change <= -0.05 { return .cheaper }
        return .steady
    }
    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.displayName).lineLimit(2)
                Text(item.unit + " · " + marketGroupTitle(item.group)).font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                if let quote { Text(money(quote.cents)).font(.subheadline.weight(.semibold)).monospacedDigit() }
                if let quote, let previous, previous > 0 {
                    let change: Double = MarketPrices.compare(paid: quote.cents, market: previous)
                    Text(PriceTracker.percentText(change)).font(.caption.weight(.semibold)).monospacedDigit().foregroundStyle(Self.trend(change).color)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// An item's price over time; touch and hold to read each purchase.
private struct PriceHistoryChart: View {
    let points: [PricePoint]
    @State private var picked: Date?
    private var selected: PricePoint? {
        guard let picked else { return nil }
        var best: PricePoint?
        var gap: TimeInterval = .infinity
        for point in points {
            let distance: TimeInterval = abs(point.date.timeIntervalSince(picked))
            if distance < gap { gap = distance; best = point }
        }
        return best
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let point = selected {
                ChartReadout(title: point.shop + " · " + point.date.formatted(date: .abbreviated, time: .omitted), value: money(point.unitCents))
            } else {
                ChartReadout(title: tr("按住图表查看每次价格", "Touch and hold to see each price", "Tekan dan tahan untuk melihat setiap harga"), value: "")
            }
            Chart {
                ForEach(points) { point in
                    LineMark(x: .value("Date", point.date), y: .value("RM", Double(point.unitCents) / 100))
                        .interpolationMethod(.monotone)
                        .foregroundStyle(IslandTheme.accent)
                    PointMark(x: .value("Date", point.date), y: .value("RM", Double(point.unitCents) / 100))
                        .foregroundStyle(point.priceOnly ? IslandPalette.leaf : IslandTheme.accent)
                }
                if let point = selected {
                    RuleMark(x: .value("Date", point.date))
                        .foregroundStyle(Color.secondary.opacity(0.35))
                    PointMark(x: .value("Date", point.date), y: .value("RM", Double(point.unitCents) / 100))
                        .symbolSize(150)
                        .foregroundStyle(IslandTheme.accent)
                }
            }
            .chartXSelection(value: $picked)
            .chartReveal()
            .frame(height: 180)
            .accessibilityLabel(tr("价格走势", "Price history", "Sejarah harga"))
        }
    }
}

private struct PricePurchaseRow: View {
    let point: PricePoint
    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(point.shop).lineLimit(1)
                HStack(spacing: 6) {
                    Text(point.date.formatted(date: .abbreviated, time: .omitted))
                    if point.priceOnly {
                        Text(tr("只记价格", "Price only", "Harga sahaja"))
                            .padding(.horizontal, 6).padding(.vertical, 1)
                            .background(Capsule().fill(IslandPalette.leaf.opacity(0.15)))
                    }
                }
                .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Text(money(point.unitCents)).monospacedDigit()
        }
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
        let noSpend: [Date] = SpendingChallenges.noSpendDays(model.ledger, now: now)
        let week: ChallengeWeek = SpendingChallenges.week(model.ledger, settings: settings, now: now)
        let record = SpendingChallenges.record(model.ledger, settings: settings, now: now)
        let goal: Int = max(settings.noSpendGoal, 1)
        List {
            Section { StreakCard(current: streak.current, best: streak.best) }
            Section {
                NoSpendCalendar(month: now, noSpendDays: Set(noSpend))
                ProgressView(value: Double(min(noSpend.count, goal)), total: Double(goal)).tint(IslandPalette.mint)
                Stepper(value: $settings.noSpendGoal, in: 1...31) {
                    LabeledContent(tr("本月目标", "Goal this month", "Matlamat bulan ini"), value: tr("\(noSpend.count) / \(goal) 天", LocalizedPhrase("\(noSpend.count) of \(goal) days"), "\(noSpend.count) / \(goal) hari"))
                }
            } header: {
                Text(tr("无消费日", "No-spend days", "Hari tanpa belanja"))
            } footer: {
                Text(tr("一整天没有日常消费；账单、固定扣款和订阅不算。", "A day without everyday spending. Bills, scheduled payments and subscriptions don't break it.", "Sehari tanpa belanja harian. Bil, bayaran berjadual dan langganan tidak dikira."))
            }
            Section {
                Toggle(tr("本周不叫外卖", "No food delivery this week", "Tiada penghantaran makanan minggu ini"), isOn: $settings.noDelivery)
                if settings.noDelivery {
                    ChallengeStatus(good: week.deliveries == 0, text: Self.deliveryText(week.deliveries), record: record.delivery)
                }
                Toggle(tr("限制咖啡店次数", "Limit coffee shop visits", "Hadkan kunjungan kedai kopi"), isOn: coffeeOn)
                if let limit = settings.coffeeLimit {
                    Stepper(value: coffeeLimit(limit), in: 0...14) {
                        Text(tr("每周最多 \(limit) 次", LocalizedPhrase("Up to \(limit) a week"), "Sehingga \(limit) seminggu"))
                    }
                    ChallengeStatus(good: week.coffees <= limit,
                                    text: tr("本周 \(week.coffees) 次", LocalizedPhrase("\(week.coffees) this week"), "\(week.coffees) minggu ini"),
                                    record: record.coffee)
                }
                Toggle(tr("给一个分类设每周上限", "Weekly cap on a category", "Had mingguan untuk kategori"), isOn: capOn)
                if let category = settings.capCategory {
                    Picker(tr("分类", "Category", "Kategori"), selection: capCategory(category)) {
                        ForEach(model.ledger.categoryNames, id: \.self) { name in Text(categoryLabel(name)).tag(name) }
                    }
                    Stepper(value: $settings.capCents, in: 1_000...500_000, step: 1_000) {
                        LabeledContent(tr("每周上限", "Weekly cap", "Had mingguan"), value: money(settings.capCents))
                    }
                    ChallengeStatus(good: week.capped <= settings.capCents,
                                    text: tr("本周已花 ", "Spent this week ", "Dibelanja minggu ini ") + money(week.capped),
                                    record: record.cap)
                }
            } header: {
                Text(tr("每周挑战", "Weekly challenges", "Cabaran mingguan"))
            } footer: {
                Text(tr("每周从星期一开始。纪录统计最近 8 周。", "Weeks run Monday to Sunday. The record counts the last 8 weeks.", "Minggu bermula Isnin hingga Ahad. Rekod mengira 8 minggu lalu."))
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

private struct StreakCard: View {
    let current: Int
    let best: Int
    var body: some View {
        HStack(spacing: 16) {
            Image(systemName: current > 0 ? "flame.fill" : "flame")
                .font(.system(size: 40))
                .foregroundStyle(current > 0 ? Color.orange : Color.secondary)
                .symbolEffect(.bounce, value: current)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(tr("连续 \(current) 天没有日常消费", LocalizedPhrase("\(current) days in a row without everyday spending"), "\(current) hari berturut-turut tanpa belanja harian")).font(.headline)
                Text(tr("最长纪录 \(best) 天", LocalizedPhrase("Best: \(best) days"), "Terbaik: \(best) hari")).font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 6)
    }
}

private struct ChallengeStatus: View {
    let good: Bool
    let text: String
    let record: Int
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: good ? "checkmark.seal.fill" : "exclamationmark.circle.fill").foregroundStyle(good ? IslandPalette.mint : Color.orange)
                .accessibilityHidden(true)
            Text(text).font(.subheadline)
            Spacer()
            Text(tr("近 8 周赢 \(record) 周", LocalizedPhrase("Won \(record) of 8 weeks"), "Menang \(record) daripada 8 minggu")).font(.caption).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct NoSpendCalendar: View {
    let month: Date
    let noSpendDays: Set<Date>
    @ScaledMetric(relativeTo: .caption) private var cell: CGFloat = 30
    var body: some View {
        let calendar: Calendar = SpendingChallenges.weekCalendar()
        let cells: [Date?] = Self.cells(month: month, calendar: calendar)
        let today: Date = calendar.startOfDay(for: Date())
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 6) {
            ForEach(Array(cells.enumerated()), id: \.offset) { pair in
                if let day = pair.element {
                    let kept: Bool = noSpendDays.contains(day)
                    Text(String(calendar.component(.day, from: day)))
                        .font(.caption.monospacedDigit())
                        .minimumScaleFactor(0.6)
                        .frame(width: cell, height: cell)
                        .background(Circle().fill(kept ? IslandPalette.mint.opacity(0.85) : Color.clear))
                        .overlay(Circle().stroke(calendar.isDate(day, inSameDayAs: today) ? IslandTheme.accent : Color.clear, lineWidth: 1.5))
                        .foregroundStyle(Self.textColor(kept: kept, future: day > today))
                } else {
                    Color.clear.frame(height: cell)
                }
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("本月无消费日 \(noSpendDays.count) 天", LocalizedPhrase("\(noSpendDays.count) no-spend days this month"), "\(noSpendDays.count) hari tanpa belanja bulan ini"))
    }
    static func textColor(kept: Bool, future: Bool) -> Color {
        if kept { return Color.white }
        if future { return Color.secondary.opacity(0.5) }
        return Color.primary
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
                                 mood: .happy) {
                    NavigationLink { NetWorthView() } label: { Text(tr("打开净资产", "Open Net worth", "Buka Nilai bersih")) }
                }
                .listRowBackground(Color.clear)
            } else {
                Section {
                    DebtResult(plan: plan, baseline: baseline, extra: extraCents, missingTerms: missingTerms)
                }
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
                            DebtRow(debt: debt, payoff: plan.payoffMonth[debt.id])
                        }
                    }
                } header: {
                    Text(tr("债务", "Debts", "Hutang"))
                } footer: {
                    Text(tr("点一下填写年利率和每月还款。余额在净资产里更新。", "Tap a debt to set its yearly interest and monthly payment. Update balances in Net worth.", "Ketik hutang untuk menetapkan faedah tahunan dan bayaran bulanan. Kemas kini baki di Nilai bersih."))
                }
                if plan.balances.count > 1 {
                    Section(tr("余额走势", "Balance over time", "Baki dari masa ke masa")) {
                        DebtChart(plan: plan, baseline: baseline).frame(height: 210)
                    }
                }
            }
        }
        .yuejiListSurface()
        .navigationTitle(tr("还债计划", "Debt payoff", "Pelan bayar hutang"))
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
                Text(tr("还清需要", "Debt-free in", "Bebas hutang dalam")).font(.subheadline).foregroundStyle(.secondary)
                Text(tr("\(months) 个月", LocalizedPhrase("\(months) months"), "\(months) bulan")).font(.largeTitle.bold()).monospacedDigit()
                Text(Self.interestLine(months: months, interest: plan.interest)).font(.footnote).foregroundStyle(.secondary)
                if extra > 0 { Text(Self.comparison(plan: plan, baseline: baseline)).font(.footnote).foregroundStyle(IslandPalette.mint) }
            } else {
                Text(tr("按现在的还款，债务还不清", "At these payments the debt never clears", "Pada bayaran ini hutang tidak akan selesai")).font(.headline)
                Text(tr("每月还款低于利息。提高还款或额外还款。", "Payments don't cover the interest. Raise a payment or the extra.", "Bayaran tidak menampung faedah. Naikkan bayaran atau tambahan.")).font(.footnote).foregroundStyle(.secondary)
            }
            if missingTerms {
                Label(tr("有债务还没填每月还款。", "Some debts have no monthly payment yet.", "Sesetengah hutang belum ada bayaran bulanan."), systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote).foregroundStyle(Color.orange)
            }
        }
        .padding(.vertical, 6)
    }
    static func interestLine(months: Int, interest: Int) -> String {
        let date: Date = Calendar.current.date(byAdding: .month, value: months, to: Date()) ?? Date()
        let when: String = date.formatted(.dateTime.year().month(.wide))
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
            IslandIconTile(symbol: "creditcard.fill", color: IslandPalette.coral, size: 30, filled: true).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(debt.name).foregroundStyle(.primary).lineLimit(1)
                Text(terms).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(money(debt.balance)).monospacedDigit().foregroundStyle(.primary)
                if let payoff {
                    Text(tr("第 \(payoff) 个月还清", LocalizedPhrase("Paid in month \(payoff)"), "Selesai bulan \(payoff)")).font(.caption).foregroundStyle(.secondary)
                }
            }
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
    private func balance(_ plan: DebtPlan, at month: Int) -> Int {
        guard !plan.balances.isEmpty else { return 0 }
        return month < plan.balances.count ? plan.balances[month] : 0
    }
    private func readoutTitle(_ month: Int) -> String {
        tr("第 \(month) 个月", LocalizedPhrase("Month \(month)"), "Bulan \(month)")
    }
    var body: some View {
        let points: [DebtPoint] = Self.points(plan: plan, baseline: baseline)
        VStack(alignment: .leading, spacing: 8) {
            if let month = picked {
                ChartReadout(title: readoutTitle(max(0, month)), value: money(balance(plan, at: max(0, month))))
            } else {
                ChartReadout(title: tr("按住图表查看每月余额", "Touch and hold to see each month's balance", "Tekan dan tahan untuk melihat baki setiap bulan"), value: "")
            }
            Chart {
                ForEach(points) { point in
                    LineMark(x: .value("Month", point.month), y: .value("RM", point.ringgit))
                        .foregroundStyle(by: .value("Plan", point.series))
                }
                if let month = picked {
                    RuleMark(x: .value("Month", month))
                        .foregroundStyle(Color.secondary.opacity(0.35))
                }
            }
            .chartXSelection(value: $picked)
            .chartReveal()
            .accessibilityLabel(tr("债务余额走势", "Debt balance over time", "Baki hutang dari masa ke masa"))
        }
    }
    static func points(plan: DebtPlan, baseline: DebtPlan) -> [DebtPoint] {
        let planName: String = tr("你的计划", "Your plan", "Pelan anda")
        let baseName: String = tr("只付月供", "Payments only", "Bayaran sahaja")
        let limit: Int = max(plan.balances.count, min(baseline.balances.count, plan.balances.count * 3))
        var result: [DebtPoint] = []
        for (index, cents) in plan.balances.enumerated() {
            result.append(DebtPoint(id: "plan\(index)", month: index, ringgit: Double(cents) / 100, series: planName))
        }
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
                    Text(tr("准确数字在你的账单或贷款文件上。", "Your statement or loan papers have the exact figures.", "Penyata atau dokumen pinjaman anda ada angka tepat."))
                }
            }
            .yuejiListSurface().yuejiSheetSurface()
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
