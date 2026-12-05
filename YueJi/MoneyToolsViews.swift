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

/// Every tool in More tools, each with one home group.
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
            ToolGroup(id: "spending", title: tr("记账", "Spending", "Perbelanjaan"), routes: [.receipt, .screenshot, .reimbursements, .recurring, .upcoming, .prices]),
            ToolGroup(id: "car", title: tr("用车", "Car", "Kereta"), routes: [.parking, .carCosts, .fuel]),
            ToolGroup(id: "review", title: tr("回顾", "Review", "Semak"), routes: [.monthlyReview, .yearReview, .chargeWatch, .duplicates]),
            ToolGroup(id: "goals", title: tr("目标", "Goals", "Matlamat"), routes: [.savings, .challenges, .debts, .budgetSavings]),
            ToolGroup(id: "money", title: tr("财务", "Money", "Kewangan"), routes: [.health, .netWorth, .forecast, .market]),
            ToolGroup(id: "tax", title: tr("税务与凭证", "Tax & records", "Cukai & rekod"), routes: [.taxRelief, .warranties]),
        ]
    }
    var title: String {
        switch self {
        case .receipt: return tr("拍收据", "Scan receipt", "Imbas resit")
        case .screenshot: return tr("导入截图", "Import screenshot", "Import skrin")
        case .reimbursements: return tr("报销", "Reimbursements", "Tuntutan")
        case .recurring: return tr("固定消费", "Recurring bills", "Bil berulang")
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
        case .market: return tr("投资观察", "Market watch", "Pantau pasaran")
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
    private var recentChecks: [PriceCheck] {
        let sorted: [PriceCheck] = model.ledger.priceChecks.sorted { (a: PriceCheck, b: PriceCheck) -> Bool in a.date > b.date }
        return Array(sorted.prefix(30))
    }
    var body: some View {
        let _ = uiLocale.identifier
        let all: [TrackedItem] = PriceTracker.items(model.ledger)
        let query: String = search.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let shown: [TrackedItem] = query.isEmpty ? all : all.filter { $0.name.lowercased().contains(query) }
        let rising: [TrackedItem] = shown.filter { $0.change >= PriceTracker.riseThreshold }
        let others: [TrackedItem] = shown.filter { $0.change < PriceTracker.riseThreshold }
        List {
            if query.isEmpty {
                Section {
                    Button { scanning = true } label: { PriceScanRow() }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("prices.scan")
                }
            }
            if all.isEmpty {
                Section {
                    PriceStep(symbol: "doc.text.viewfinder",
                              title: tr("扫描收据", "Scan a receipt", "Imbas resit"),
                              detail: tr("任何收据都可以，包括朋友付的。", "Any receipt, including ones a friend paid.", "Mana-mana resit, termasuk yang dibayar rakan."))
                    PriceStep(symbol: "arrow.triangle.2.circlepath",
                              title: tr("再次买到", "Buy it again", "Beli lagi"),
                              detail: tr("同一样东西再出现时，会按名称自动配对。", "When the same item shows up again, it's matched by name.", "Apabila item yang sama muncul lagi, ia dipadankan mengikut nama."))
                    PriceStep(symbol: "chart.line.uptrend.xyaxis",
                              title: tr("看价格变化", "See the change", "Lihat perubahan"),
                              detail: tr("变贵的商品会排在最上面。", "Items getting dearer move to the top.", "Item yang semakin mahal dipaparkan di atas."))
                } header: {
                    Text(tr("怎么用", "How it works", "Cara ia berfungsi"))
                } footer: {
                    Text(tr("按商品记账的付款也会算进来。", "Payments recorded with items count too.", "Bayaran yang direkod dengan item turut dikira."))
                }
            }
            if !rising.isEmpty {
                Section {
                    ForEach(rising) { item in
                        NavigationLink { PriceItemView(item: item) } label: { PriceItemRow(item: item) }
                    }
                } header: {
                    Text(tr("变贵了", "Getting dearer", "Semakin mahal"))
                } footer: {
                    Text(tr("和第一次买的价格比较。", "Compared with the first time you bought it.", "Berbanding kali pertama anda membelinya."))
                }
            }
            if !others.isEmpty {
                Section(tr("价格稳定或更便宜", "Steady or cheaper", "Stabil atau lebih murah")) {
                    ForEach(others) { item in
                        NavigationLink { PriceItemView(item: item) } label: { PriceItemRow(item: item) }
                    }
                }
            }
            let checks: [PriceCheck] = recentChecks
            if !checks.isEmpty && query.isEmpty {
                Section {
                    ForEach(checks) { check in
                        PriceCheckRow(check: check)
                            .swipeActions {
                                Button(role: .destructive) {
                                    let id: String = check.id
                                    model.change { $0.deletePriceCheck(id: id) }
                                } label: { Label(tr("删除", "Delete", "Padam"), systemImage: "trash") }
                            }
                    }
                } header: {
                    Text(tr("只记价格的收据", "Price-only receipts", "Resit harga sahaja"))
                } footer: {
                    Text(tr("这些收据不算消费，也不影响预算。", "These receipts aren't spending and don't affect budgets.", "Resit ini bukan perbelanjaan dan tidak menjejaskan bajet."))
                }
            }
        }
        .searchable(text: $search, prompt: tr("搜索商品", "Search items", "Cari item"))
        .yuejiListSurface()
        .navigationTitle(tr("物价追踪", "Price tracker", "Penjejak harga"))
        .sheet(isPresented: $scanning) { PriceScanView() }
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
                    Button { camera = true } label: { Label(tr("扫描收据", "Scan receipt", "Imbas resit"), systemImage: "doc.viewfinder") }
                        .disabled(!VNDocumentCameraViewController.isSupported || busy)
                    PhotosPicker(selection: $photo, matching: .images) {
                        Label(tr("选择收据照片", "Choose receipt photo", "Pilih foto resit"), systemImage: "photo")
                    }.disabled(busy)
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
                    Text(tr("只保存价格，不会记成你的消费，也不影响预算和账户。适合别人付款的收据，或想比较价格时使用。", "Only the prices are kept. Nothing is added to your spending, budgets or accounts, so it suits receipts someone else paid or prices you want to compare.", "Hanya harga disimpan. Tiada apa ditambah pada perbelanjaan, bajet atau akaun anda, sesuai untuk resit yang dibayar orang lain atau harga untuk dibandingkan."))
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
    private func startManually() {
        drafts = [PriceDraft(name: "", price: "")]
        withAnimation(.snappy) { scanned = true }
    }
    private func read(_ data: Data) {
        reading?.cancel()
        reading = Task { await recognize(data) }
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
            let found: [PriceDraft] = PriceDraft.from(receipt.items)
            notice = found.isEmpty ? tr("没有读到商品，请手动添加。", "No items were found. Add them by hand.", "Tiada item dijumpai. Tambah secara manual.") : receipt.scanNotice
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
        model.perform(key: "price-check", postRecurring: false, action: { ledger in
            try ledger.savePriceCheck(check)
        }, completion: { _ in
            model.showSaved()
            dismiss()
        }, failure: { self.error = $0.localizedDescription })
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

private struct PriceItemRow: View {
    let item: TrackedItem
    var body: some View {
        let percent: Int = Int((item.change * 100).rounded())
        let badge: String = percent > 0 ? "+\(percent)%" : "\(percent)%"
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name).lineLimit(1)
                Text("\(money(item.first)) → \(money(item.latest)) · \(item.points.count)×").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Text(badge).font(.subheadline.weight(.semibold).monospacedDigit()).foregroundStyle(percent > 0 ? Color.orange : IslandPalette.mint)
        }
    }
}

struct PriceItemView: View {
    let item: TrackedItem
    var body: some View {
        let purchases: [PricePoint] = Array(item.points.reversed())
        List {
            Section {
                PriceHistoryChart(points: item.points)
                LabeledContent(tr("最新", "Latest", "Terkini"), value: money(item.latest))
                LabeledContent(tr("平均", "Average", "Purata"), value: money(item.average))
                if let low = item.lowest {
                    LabeledContent(tr("最便宜", "Cheapest", "Termurah"), value: "\(money(low.unitCents)) · \(low.shop)")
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
        }
        .yuejiListSurface()
        .navigationTitle(item.name)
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
