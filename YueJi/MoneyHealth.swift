import SwiftUI
import UserNotifications

// MARK: - Money health

/// A 0–100 picture of the person's money from four parts, judged on the last three full months. A part with too little
/// recorded to judge is left out rather than counted as zero.
struct MoneyHealth: Equatable {
    enum Kind: String, CaseIterable, Identifiable {
        case budget, saving, safetyNet, debt
        var id: String { rawValue }
    }
    struct Part: Identifiable, Equatable {
        let kind: Kind
        /// 0–100; nil when there isn't enough recorded to judge.
        let score: Int?
        let summary: String
        let tip: String
        var id: String { kind.rawValue }
    }
    let parts: [Part]
    /// Full months the score is based on; 0 for an early estimate from the current month so far.
    var months: Int = 3
    var early: Bool { months == 0 }
    /// One part alone (say, having no debt) says too little for an overall score.
    static let minimumParts = 2
    /// Parts with enough recorded to judge.
    var ready: Int {
        var count = 0
        for part in parts where part.score != nil { count += 1 }
        return count
    }
    /// The average of the parts that could be judged; nil until at least two could.
    var score: Int? {
        var total = 0
        var count = 0
        for part in parts {
            if let score = part.score { total += score; count += 1 }
        }
        guard count >= Self.minimumParts else { return nil }
        return Int((Double(total) / Double(count)).rounded())
    }
    static func grade(_ score: Int) -> String {
        if score >= 80 { return tr("很稳健", "Strong", "Kukuh") }
        if score >= 60 { return tr("良好", "Good", "Baik") }
        if score >= 40 { return tr("还可以", "Fair", "Sederhana") }
        return tr("需要留意", "Needs care", "Perlu perhatian")
    }
}

extension MoneyHealth.Kind {
    var title: String {
        switch self {
        case .budget: return tr("守住预算", "Staying in budget", "Kekal dalam bajet")
        case .saving: return tr("储蓄比例", "Saving rate", "Kadar simpanan")
        case .safetyNet: return tr("应急储备", "Safety net", "Dana kecemasan")
        case .debt: return tr("短期债务", "Short-term debt", "Hutang jangka pendek")
        }
    }
    var symbol: String {
        switch self {
        case .budget: return "gauge.with.dots.needle.33percent"
        case .saving: return "banknote.fill"
        case .safetyNet: return "shield.lefthalf.filled"
        case .debt: return "creditcard.fill"
        }
    }
}

extension Ledger {
    private func healthSpending(from start: Date, to end: Date) -> Int {
        var spent = 0
        for entry in expenses where !entry.isLoan && entry.date >= start && entry.date < end { spent += entry.personalSpending }
        return spent
    }
    private func healthIncome(from start: Date, to end: Date) -> Int {
        var total = 0
        for income in incomes where income.date >= start && income.date < end { total += income.cents }
        for notice in tngNotices where notice.isConfirmedIncome && notice.date >= start && notice.date < end { total += notice.confirmedIncomeCents }
        return total
    }

    func moneyHealth(now: Date = Date(), calendar: Calendar = .app) -> MoneyHealth {
        let thisMonth: Date = calendar.dateInterval(of: .month, for: now)?.start ?? now
        var spentTotal = 0
        var activeMonths = 0
        var recordedMonths = 0
        var incomeTotal = 0
        var budgetMonths = 0
        var withinBudget = 0
        for offset in 1...3 {
            guard let start = calendar.date(byAdding: .month, value: -offset, to: thisMonth),
                  let end = calendar.date(byAdding: .month, value: 1, to: start) else { continue }
            let spent: Int = healthSpending(from: start, to: end)
            let income: Int = healthIncome(from: start, to: end)
            spentTotal += spent
            incomeTotal += income
            if spent > 0 { activeMonths += 1 }
            if spent > 0 || income > 0 { recordedMonths += 1 }
            let budget: Int = monthlyBudget(monthKey(start)).total
            if budget > 0 {
                budgetMonths += 1
                if dailyBudgetSpending(in: start) <= budget { withinBudget += 1 }
            }
        }
        let worth = netWorth()
        guard recordedMonths > 0 else { return earlyMoneyHealth(now: now, thisMonth: thisMonth, worth: worth, calendar: calendar) }
        let monthlySpending: Int = activeMonths == 0 ? 0 : spentTotal / activeMonths
        let monthlyIncome: Int = incomeTotal / recordedMonths
        return MoneyHealth(parts: [
            budgetPart(months: budgetMonths, within: withinBudget, budgetNow: monthlyBudget(monthKey(thisMonth)).total > 0),
            savingPart(income: incomeTotal, spent: spentTotal),
            safetyNetPart(worth: worth, monthlySpending: monthlySpending),
            debtPart(worth: worth, monthlyIncome: monthlyIncome, monthlySpending: monthlySpending),
        ], months: recordedMonths)
    }

    /// Before a full month is recorded: this month so far, with spending projected to the whole month.
    private func earlyMoneyHealth(now: Date, thisMonth: Date, worth: NetWorthSnapshot, calendar: Calendar) -> MoneyHealth {
        let end: Date = now.addingTimeInterval(1)
        let spent: Int = healthSpending(from: thisMonth, to: end)
        let income: Int = healthIncome(from: thisMonth, to: end)
        let days: Int = calendar.range(of: .day, in: .month, for: now)?.count ?? 30
        let elapsed: Int = max(1, calendar.component(.day, from: now))
        let pace: Double = Double(days) / Double(elapsed)
        let projected: Int = Int((Double(spent) * pace).rounded())
        let budget: Int = monthlyBudget(monthKey(thisMonth)).total
        let budgetSpent: Int = Int((Double(dailyBudgetSpending(in: thisMonth)) * pace).rounded())
        let budgetMonths: Int = budget > 0 && spent > 0 ? 1 : 0
        let within: Int = budgetMonths == 1 && budgetSpent <= budget ? 1 : 0
        return MoneyHealth(parts: [
            budgetPart(months: budgetMonths, within: within, early: true, budgetNow: budget > 0),
            savingPart(income: income, spent: spent, early: true),
            safetyNetPart(worth: worth, monthlySpending: projected),
            debtPart(worth: worth, monthlyIncome: income, monthlySpending: projected),
        ], months: 0)
    }

    private func budgetPart(months: Int, within: Int, early: Bool = false, budgetNow: Bool) -> MoneyHealth.Part {
        guard months > 0 else {
            if budgetNow {
                return MoneyHealth.Part(kind: .budget, score: nil, summary: tr("本月预算已设置", "This month's budget is set", "Bajet bulan ini sudah ditetapkan"),
                                        tip: early
                                            ? tr("记下本月的第一笔消费，就能看到会不会超支。", "Record this month's first expense to see whether you're on pace.", "Rekod belanja pertama bulan ini untuk melihat sama ada anda dalam bajet.")
                                            : tr("评分只看完整的月份，这个月结束后就会计入。", "Only full months are scored, so this one counts once it ends.", "Hanya bulan penuh dinilai, jadi bulan ini dikira selepas tamat."))
            }
            return MoneyHealth.Part(kind: .budget, score: nil, summary: tr("还没有设置每月预算", "No monthly budget set yet", "Belum ada bajet bulanan"),
                                    tip: tr("在概览设置预算，就能看到每个月有没有超支。", "Set a budget on the Overview to see whether each month stays within it.", "Tetapkan bajet di Ringkasan untuk melihat sama ada setiap bulan kekal dalam bajet."))
        }
        if early {
            let onPace: Bool = within == 1
            let summary: String = onPace
                ? tr("照目前的速度，本月不会超支", "On pace to stay within this month's budget", "Pada kadar ini, bulan ini kekal dalam bajet")
                : tr("照目前的速度，本月会超支", "On pace to go over this month's budget", "Pada kadar ini, bulan ini akan melebihi bajet")
            let tip: String = onPace
                ? tr("继续保持，月底就能看到完整的评分。", "Keep it up. The full score arrives once the month is complete.", "Teruskan. Skor penuh muncul selepas bulan ini lengkap.")
                : tr("看看本月哪个分类花得最快，先放慢那一项。", "See which category is moving fastest this month and slow that one first.", "Lihat kategori yang paling cepat bulan ini dan perlahankan yang itu dahulu.")
            return MoneyHealth.Part(kind: .budget, score: onPace ? 100 : 40, summary: summary, tip: tip)
        }
        let summary = tr("近 \(months) 个月有 \(within) 个月没超支", LocalizedPhrase("\(within) of the last \(months) months within budget"), "\(within) daripada \(months) bulan lalu dalam bajet")
        let tip: String = within == months
            ? tr("每个月都守住了预算，继续保持。", "Every month stayed within budget. Keep it up.", "Setiap bulan kekal dalam bajet. Teruskan.")
            : tr("从月度回顾里涨得最多的分类开始调整。", "Start with the category that grew most in the monthly review.", "Mulakan dengan kategori yang paling meningkat dalam ulasan bulanan.")
        return MoneyHealth.Part(kind: .budget, score: within * 100 / months, summary: summary, tip: tip)
    }

    private func savingPart(income: Int, spent: Int, early: Bool = false) -> MoneyHealth.Part {
        guard income > 0 else {
            return MoneyHealth.Part(kind: .saving, score: nil, summary: early
                                        ? tr("本月还没有记录收入", "No income recorded this month yet", "Belum ada pendapatan direkod bulan ini")
                                        : tr("前三个完整月份没有记录收入", "No income recorded in the last three full months", "Tiada pendapatan direkod dalam tiga bulan penuh lalu"),
                                    tip: tr("记下工资，就能看到每月存下多少。", "Record your salary to see how much of it you keep.", "Rekod gaji untuk melihat berapa banyak yang disimpan."))
        }
        let rate: Double = Double(income - spent) / Double(income)
        let percent: Int = Int((rate * 100).rounded())
        let score: Int = Int((max(0, min(1, rate / 0.2)) * 100).rounded())
        let summary: String
        if rate >= 0 {
            summary = tr("存下了收入的 \(percent)%", LocalizedPhrase("You kept \(percent)% of your income"), "Anda simpan \(percent)% daripada pendapatan")
        } else {
            let over = -percent
            summary = tr("消费比收入多 \(over)%", LocalizedPhrase("Spending was \(over)% more than income"), "Belanja \(over)% lebih daripada pendapatan")
        }
        let tip: String = rate >= 0.2
            ? tr("存下五分之一以上的收入，是很好的习惯。", "Keeping a fifth or more of your income is a healthy habit.", "Menyimpan satu perlima atau lebih pendapatan ialah tabiat yang sihat.")
            : tr("发薪当天先转 10–20% 到储蓄，再用储蓄目标追踪。", "Move 10–20% to savings on payday, then follow it with a savings goal.", "Pindahkan 10–20% ke simpanan pada hari gaji, kemudian jejak dengan matlamat simpanan.")
        return MoneyHealth.Part(kind: .saving, score: score, summary: summary, tip: tip)
    }

    private func safetyNetPart(worth: NetWorthSnapshot, monthlySpending: Int) -> MoneyHealth.Part {
        var cash = 0
        for account in worth.accounts where account.cents > 0 { cash += account.cents }
        for item in worth.items where item.group == .cash { cash += item.cents }
        guard monthlySpending > 0, cash > 0 || !worth.accounts.isEmpty else {
            return MoneyHealth.Part(kind: .safetyNet, score: nil, summary: tr("还不能判断", "Not enough to judge yet", "Belum cukup untuk dinilai"),
                                    tip: tr("在账户或净资产里加上存款，并记录几个月的消费。", "Add your savings under Accounts or Net worth, and record a few months of spending.", "Tambah simpanan di Akaun atau Nilai bersih, dan rekod belanja beberapa bulan."))
        }
        let months: Double = Double(cash) / Double(monthlySpending)
        let score: Int = Int((min(1, months / 6) * 100).rounded())
        let shown: String = String(format: "%.1f", months)
        let summary: String = months > 24
            ? tr("现金够用两年以上的消费", "Cash covers more than two years of spending", "Tunai cukup untuk lebih dua tahun belanja")
            : tr("现金够用 \(shown) 个月的消费", LocalizedPhrase("Cash covers \(shown) months of spending"), "Tunai cukup untuk \(shown) bulan belanja")
        let tip: String = months < 3
            ? tr("目标是在随时可取的账户里留 3 到 6 个月的消费。", "Aim for 3 to 6 months of spending in an account you can reach quickly.", "Sasarkan 3 hingga 6 bulan belanja dalam akaun yang mudah dicapai.")
            : tr("储备很充足；超过 6 个月的部分可以考虑放进收益更高的地方。", "A solid cushion. Money beyond 6 months could earn more in savings or investments.", "Kusyen yang kukuh. Wang melebihi 6 bulan boleh menjana lebih dalam simpanan atau pelaburan.")
        return MoneyHealth.Part(kind: .safetyNet, score: score, summary: summary, tip: tip)
    }

    private func debtPart(worth: NetWorthSnapshot, monthlyIncome: Int, monthlySpending: Int) -> MoneyHealth.Part {
        var owed = worth.iOwe
        for account in worth.accounts where account.cents < 0 { owed -= account.cents }
        for item in worth.items where item.group == .creditCard || item.group == .otherDebt { owed += item.cents }
        let base: Int = monthlyIncome > 0 ? monthlyIncome : monthlySpending
        guard base > 0 else {
            return MoneyHealth.Part(kind: .debt, score: nil, summary: tr("还不能判断", "Not enough to judge yet", "Belum cukup untuk dinilai"),
                                    tip: tr("记录收入或消费后，才能和债务比较。", "Record income or spending so debt can be compared with it.", "Rekod pendapatan atau belanja supaya hutang boleh dibandingkan."))
        }
        let ratio: Double = Double(owed) / Double(base)
        let score: Int = Int((max(0, 1 - ratio) * 100).rounded())
        let summary: String
        let tip: String
        if owed <= 0 {
            summary = tr("没有信用卡或短期欠款", "No card balance or short-term debt", "Tiada baki kad atau hutang jangka pendek")
            tip = tr("房贷、车贷和 PTPTN 等长期贷款不算在这里。", "Long-term loans such as a home, car or PTPTN loan aren't counted here.", "Pinjaman jangka panjang seperti rumah, kereta atau PTPTN tidak dikira di sini.")
        } else {
            let shown: String = String(format: "%.1f", ratio)
            // Under a tenth of a month the figure would round to "0.0 months".
            summary = ratio < 0.05 ? tr("信用卡与短期欠款 ", "Card and short-term debt ", "Hutang kad dan jangka pendek ") + money(owed)
                + tr("，只占一个月收入的一小部分", ", a small part of a month's income", ", sebahagian kecil pendapatan sebulan")
                : tr("信用卡与短期欠款 \(money(owed))，约 \(shown) 个月收入", LocalizedPhrase("Card and short-term debt \(money(owed)), about \(shown) months of income"), "Hutang kad dan jangka pendek \(money(owed)), kira-kira \(shown) bulan pendapatan")
            tip = tr("每月全额还清信用卡，避免利息；先还利息最高的。", "Pay card balances in full each month to avoid interest, and clear the most expensive debt first.", "Bayar penuh baki kad setiap bulan untuk elak faedah, dan jelaskan hutang paling mahal dahulu.")
        }
        return MoneyHealth.Part(kind: .debt, score: score, summary: summary, tip: tip)
    }
}

// MARK: - Fuel subsidy (BUDI95)

/// One petrol station payment and the RON95 litres it probably bought.
struct FuelFill: Identifiable, Equatable {
    let expense: Expense
    /// The part of the payment that went on fuel.
    let cents: Int
    let subsidisedLitres: Double
    /// Litres over the quota, bought at the market price.
    let marketLitres: Double
    var id: String { expense.id }
}

/// A month of subsidised RON95 against the BUDI95 quota, estimated from what was paid at petrol stations.
struct FuelQuotaMonth: Equatable {
    let month: Date
    let quota: Double
    let fills: [FuelFill]
    let subsidisedPrice: Double
    let marketPrice: Double?
    let days: Int
    /// Days gone, today included; all of them once the month has ended.
    let daysPassed: Int
    var used: Double {
        var total = 0.0
        for fill in fills { total += fill.subsidisedLitres }
        return total
    }
    var over: Double {
        var total = 0.0
        for fill in fills { total += fill.marketLitres }
        return total
    }
    var left: Double { max(0, quota - used) }
    var share: Double { quota > 0 ? used / quota : 0 }
    /// Litres by the month's end at the pace so far; nil once it has ended.
    var projected: Double? {
        guard daysPassed > 0, daysPassed < days else { return nil }
        return used / Double(daysPassed) * Double(days)
    }
    /// Cents the subsidy saved against the market price.
    var saved: Int? {
        guard let marketPrice, marketPrice > subsidisedPrice else { return nil }
        return Int((used * (marketPrice - subsidisedPrice) * 100).rounded())
    }
}

enum FuelSubsidy {
    static let quotaKey = "fuelSubsidy.quota.v1"
    static let alertsKey = "fuelSubsidy.alerts.v1"
    /// Litres a month since 1 September 2026; verified full-time e-hailing drivers get 800.
    static let standardQuota = 300.0
    static let eHailingQuota = 800.0
    static let fallbackSubsidisedPrice = 1.99
    static let stations = ["petronas", "shell", "petron", "caltex", "bhp", "setel"]
    /// Station payments that are not fuel: EV charging, the shop, parking and car care.
    static let notFuel = ["recharge", "mesra", "select", "deli", "cafe", "kedai", "shop", "parking", "park", "car wash", "carwash",
                          "lubricant", "engine oil", "minyak hitam"]
    /// Fuels outside the RON95 subsidy.
    static let otherFuels = ["ron97", "ron 97", "v power", "vpower", "primax 97", "blaze 100", "diesel"]

    /// The person's chosen quota. The standard quota was cut to 200 litres from April to August 2026.
    static func quota(for month: Date, setting: Double, calendar: Calendar = .app) -> Double {
        guard setting == standardQuota else { return setting }
        let parts = calendar.dateComponents([.year, .month], from: month)
        if parts.year == 2026, let value = parts.month, (4...8).contains(value) { return 200 }
        return standardQuota
    }
    static var setting: Double {
        let value = UserDefaults.standard.double(forKey: quotaKey)
        return value > 0 ? value : standardQuota
    }
    static var subsidisedPrice: Double {
        guard let quote = FuelPriceService.cached("ron95_budi95") else { return fallbackSubsidisedPrice }
        return NSDecimalNumber(decimal: quote.price).doubleValue
    }
    static var marketPrice: Double? {
        guard let quote = FuelPriceService.cached("ron95") else { return nil }
        return NSDecimalNumber(decimal: quote.price).doubleValue
    }

    /// The part of a payment that went on RON95 at a petrol station; 0 for anything else. Shop items at the station sit
    /// in other categories, so only the transport part counts.
    static func fuelCents(_ entry: Expense) -> Int {
        guard !entry.isLoan, entry.paidByFriend == nil, entry.cents > 0 else { return 0 }
        let raw = [entry.merchant, entry.entryDescription ?? "", entry.note ?? ""].joined(separator: " ")
        let text = " " + TaxRelief.words(raw).joined(separator: " ") + " "
        guard stations.contains(where: { TaxRelief.mentions($0, in: text) }),
              !notFuel.contains(where: { TaxRelief.mentions($0, in: text) }),
              !otherFuels.contains(where: { TaxRelief.mentions($0, in: text) }) else { return 0 }
        return entry.categoryDistribution(total: entry.cents)["交通"] ?? 0
    }

    /// Payments in date order: litres at the subsidised price until the quota is reached, then at the market price.
    static func month(_ ledger: Ledger, month: Date, now: Date = Date(), quota setting: Double? = nil, subsidisedPrice: Double? = nil,
                      marketPrice: Double?? = nil, calendar: Calendar = .app) -> FuelQuotaMonth {
        let start: Date = calendar.dateInterval(of: .month, for: month)?.start ?? month
        let end: Date = calendar.date(byAdding: .month, value: 1, to: start) ?? start
        let quota: Double = Self.quota(for: start, setting: setting ?? Self.setting, calendar: calendar)
        let subsidy: Double = subsidisedPrice ?? Self.subsidisedPrice
        let market: Double? = marketPrice ?? Self.marketPrice
        let entries: [Expense] = ledger.expenses.filter { $0.date >= start && $0.date < end }.sorted { $0.date < $1.date }
        var used = 0.0
        var fills: [FuelFill] = []
        for entry in entries {
            let cents = fuelCents(entry)
            guard cents > 0, subsidy > 0 else { continue }
            let ringgit: Double = Double(cents) / 100
            let room: Double = max(0, quota - used)
            var subsidised: Double = ringgit / subsidy
            var extra = 0.0
            if subsidised > room {
                subsidised = room
                let rest: Double = ringgit - room * subsidy
                extra = rest / (market ?? subsidy)
            }
            used += subsidised
            fills.append(FuelFill(expense: entry, cents: cents, subsidisedLitres: subsidised, marketLitres: extra))
        }
        let days: Int = calendar.range(of: .day, in: .month, for: start)?.count ?? 30
        let daysPassed: Int
        if now >= end { daysPassed = days }
        else if now < start { daysPassed = 0 }
        else { daysPassed = (calendar.dateComponents([.day], from: start, to: calendar.startOfDay(for: now)).day ?? 0) + 1 }
        return FuelQuotaMonth(month: start, quota: quota, fills: fills, subsidisedPrice: subsidy, marketPrice: market, days: days, daysPassed: daysPassed)
    }
    static func litres(_ value: Double) -> String { String(format: "%.0f L", value) }
}

/// Tells the person once a month when about 80% and when all of the BUDI95 quota is used. On by default; the switch is
/// on the fuel subsidy screen.
actor FuelSubsidyNotifier {
    static let shared = FuelSubsidyNotifier()
    private var checking = false
    static var enabled: Bool { UserDefaults.standard.object(forKey: FuelSubsidy.alertsKey) as? Bool ?? true }

    func check(now: Date = Date()) async {
        guard !checking, Self.enabled else { return }
        checking = true
        defer { checking = false }
        let defaults = UserDefaults.standard
        let store = LocalStore.shared
        guard store.isActive, let ledger = try? store.read() else { return }
        let summary = FuelSubsidy.month(ledger, month: now, now: now)
        var level = 0
        if summary.share >= 1 { level = 100 } else if summary.share >= 0.8 { level = 80 }
        guard level > 0 else { return }
        let key = "fuelSubsidySent.v1." + store.folder.path
        let month = monthKey(now)
        var sent = Set(defaults.stringArray(forKey: key) ?? [])
        guard !sent.contains(month + "|" + String(level)) else { return }
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else { return }
        let used = FuelSubsidy.litres(summary.used), quota = FuelSubsidy.litres(summary.quota)
        let content = UNMutableNotificationContent()
        if level == 100 {
            content.title = tr("BUDI95 配额已用完", "BUDI95 quota used up", "Kuota BUDI95 telah habis")
            content.body = tr("本月约用了 \(used)，之后加油按市场价计算。", LocalizedPhrase("About \(used) used this month; fuel from now on is at the market price."), "Kira-kira \(used) digunakan bulan ini; minyak selepas ini pada harga pasaran.")
        } else {
            content.title = tr("BUDI95 配额已用约 80%", "About 80% of your BUDI95 quota used", "Kira-kira 80% kuota BUDI95 telah digunakan")
            content.body = tr("本月约用了 \(used) / \(quota)。", LocalizedPhrase("About \(used) of \(quota) used this month."), "Kira-kira \(used) daripada \(quota) digunakan bulan ini.")
        }
        if defaults.bool(forKey: "hideNotificationDetails") {
            content.body = tr("打开 MoneyTrack 查看本月油量。", "Open MoneyTrack to see this month's fuel.", "Buka MoneyTrack untuk melihat minyak bulan ini.")
        }
        content.sound = .default
        do {
            try await center.add(UNNotificationRequest(identifier: "yueji.fuelsubsidy." + month + "." + String(level), content: content, trigger: nil))
            sent.insert(month + "|80")
            if level == 100 { sent.insert(month + "|100") }
            let kept = sent.filter { $0.hasPrefix(month + "|") }
            defaults.set(Array(kept), forKey: key)
        } catch { /* Tried again at a later check. */ }
    }
}

// MARK: - Screens

struct MoneyHealthView: View {
    @Environment(\.locale) private var uiLocale
    @EnvironmentObject private var model: LedgerModel
    var body: some View {
        let _ = uiLocale.identifier
        let health = model.ledger.moneyHealth()
        List {
            let scored: [MoneyHealth.Part] = health.parts.filter { $0.score != nil }.sorted { ($0.score ?? 0) < ($1.score ?? 0) }
            let waiting: [MoneyHealth.Part] = health.parts.filter { $0.score == nil }
            Section {
                HStack(spacing: 18) {
                    MoneyHealthRing(score: health.score, ready: health.ready, total: health.parts.count)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(health.score.map(MoneyHealth.grade) ?? tr("还不能评分", "Not enough to score", "Belum cukup untuk dinilai")).font(.title2.bold())
                        if health.score == nil {
                            Text(tr("已有 \(health.ready)/\(health.parts.count) 项；补上下面还没有评分的，就有分数了。", LocalizedPhrase("\(health.ready) of \(health.parts.count) parts ready. Fill in the ones below that are not scored yet."), "\(health.ready) daripada \(health.parts.count) bahagian sedia. Lengkapkan yang belum dinilai di bawah."))
                                .font(.footnote).foregroundStyle(.secondary)
                        } else {
                            Text(healthBasis(health)).font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                }
                .pageRow(top: 12, bottom: 12)
            }.listSectionSpacing(8)
            // The weakest first: that is where a change helps most.
            if !scored.isEmpty {
                Section(tr("分数怎么来的", "What makes the score", "Asas skor")) {
                    ForEach(scored) { part in MoneyHealthPartRow(part: part) }
                }
            }
            if !waiting.isEmpty {
                Section(tr("还没有评分", "Not scored yet", "Belum dinilai")) {
                    ForEach(waiting) { part in MoneyHealthPartRow(part: part) }
                }
            }
            Section {
                NavigationLink { MonthlyReviewView(month: MonthlyReviewReminder.previousMonth()) } label: {
                    IslandRowLabel(title: tr("月度回顾", "Monthly review", "Ulasan bulanan"), symbol: "doc.text.magnifyingglass", color: IslandPalette.sky)
                }
                NavigationLink { NetWorthView() } label: {
                    IslandRowLabel(title: tr("净资产", "Net worth", "Nilai bersih"), symbol: "scalemass.fill", color: IslandPalette.leaf)
                }
            } footer: {
                FootNote(tr("记录得越完整（收入、预算、账户、债务），分数越准。只供参考。", "The more you record (income, budgets, accounts, debts), the fairer the score. A guide only.", "Lebih lengkap rekod anda (pendapatan, bajet, akaun, hutang), lebih adil skornya. Panduan sahaja."))
            }
        }
        .yuejiListSurface()
        .navigationTitle(tr("财务健康", "Money health", "Kesihatan kewangan"))
    }
}

/// One part of the score: how it is doing, then what would help.
private struct MoneyHealthPartRow: View {
    let part: MoneyHealth.Part
    var body: some View {
        RecordRow(symbol: part.kind.symbol, color: part.score == nil ? IslandPalette.pebble : moneyHealthColor(part.score), title: part.kind.title) {
            if let score = part.score { Text(String(score)).foregroundStyle(moneyHealthColor(score)) }
        } details: {
            if let score = part.score { ThinMeter(value: Double(score) / 100, tint: moneyHealthColor(score)).padding(.vertical, 2) }
            Text(part.summary).font(.subheadline).fixedSize(horizontal: false, vertical: true)
            Text(part.tip).font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

/// What the score is based on, under the ring.
func healthBasis(_ health: MoneyHealth) -> String {
    if health.early { return tr("初步估算：根据本月到目前为止", "Early estimate from this month so far", "Anggaran awal daripada bulan ini setakat ini") }
    let months: Int = health.months
    if months == 1 { return tr("根据最近一个完整月份", "Based on the last full month", "Berdasarkan bulan penuh terakhir") }
    return tr("根据最近 \(months) 个完整月份", LocalizedPhrase("Based on the last \(months) full months"), "Berdasarkan \(months) bulan penuh terakhir")
}

func moneyHealthColor(_ score: Int?) -> Color {
    guard let score else { return Color.secondary }
    if score >= 80 { return IslandPalette.mint }
    if score >= 60 { return IslandTheme.accent }
    if score >= 40 { return IslandPalette.pumpkin }
    return IslandPalette.coral
}

private struct MoneyHealthRing: View {
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    let score: Int?
    var ready: Int = 0
    var total: Int = 4
    @State private var shown: Double = 0
    /// The score, or before there is one, how many parts are ready.
    private var target: Double { score.map { Double($0) / 100 } ?? Double(ready) / Double(max(total, 1)) }
    var body: some View {
        ZStack {
            Circle().stroke(Color.secondary.opacity(0.18), lineWidth: 10)
            Circle().trim(from: 0, to: shown)
                .stroke(score == nil ? Color.secondary.opacity(0.55) : moneyHealthColor(score), style: StrokeStyle(lineWidth: 10, lineCap: .round))
                .rotationEffect(.degrees(-90))
            if let score {
                Text(String(score)).font(.title.bold().monospacedDigit()).contentTransition(.numericText())
            } else {
                Text("\(ready)/\(total)").font(.title3.bold().monospacedDigit()).foregroundStyle(.secondary)
            }
        }
        .onAppear {
            if reduceMotion { shown = target } else { withAnimation(.easeOut(duration: 0.9)) { shown = target } }
        }
        .onChange(of: target) { _, value in
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.5)) { shown = value }
        }
        .frame(width: 92, height: 92)
        // The stroke is drawn on the circle's edge, half of it outside; the list would cut that half off.
        .padding(5)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("财务健康分数", "Money health score", "Skor kesihatan kewangan"))
        .accessibilityValue(score.map { String($0) } ?? "\(ready)/\(total)")
    }
}

struct FuelSubsidyView: View {
    @Environment(\.locale) private var uiLocale
    @EnvironmentObject private var model: LedgerModel
    @AppStorage(FuelSubsidy.quotaKey) private var quota = FuelSubsidy.standardQuota
    @AppStorage(FuelSubsidy.alertsKey) private var alerts = true
    @State private var month = Date()
    @State private var subsidisedPrice = FuelSubsidy.subsidisedPrice
    @State private var marketPrice = FuelSubsidy.marketPrice
    @State private var checking = true
    var body: some View {
        let _ = uiLocale.identifier
        let summary = FuelSubsidy.month(model.ledger, month: month, quota: quota, subsidisedPrice: subsidisedPrice, marketPrice: .some(marketPrice))
        List {
            Section {
                MonthPicker(month: $month, latest: Date(), spending: false).pageRow()
                VStack(alignment: .leading, spacing: 8) {
                    Text(tr("已用补贴油量", "Subsidised fuel used", "Minyak bersubsidi digunakan")).font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                    HeroCount(figure: FuelSubsidy.litres(summary.used), rest: "/ " + FuelSubsidy.litres(summary.quota))
                    ThinMeter(value: summary.share, tint: quotaColor(summary.share), height: 8)
                    Text(statusLine(summary)).font(.footnote).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
                .pageRow(top: 8, bottom: 12)
            }.listSectionSpacing(8)
            Section(tr("价格", "Prices", "Harga")) {
                LabeledContent(tr("BUDI95 补贴价", "BUDI95 price", "Harga BUDI95"), value: String(format: "RM %.2f / L", subsidisedPrice))
                LabeledContent(tr("RON95 市场价", "RON95 market price", "Harga pasaran RON95")) {
                    if let marketPrice { Text(String(format: "RM %.2f / L", marketPrice)) }
                    else if checking { ProgressView().controlSize(.small) }
                    else { RowPillButton(title: tr("重试", "Try again", "Cuba lagi")) { Task { await refreshPrices() } } }
                }
                if let saved = summary.saved {
                    LabeledContent(tr("补贴为你省下", "Saved by the subsidy", "Jimat dengan subsidi"), value: money(saved))
                }
            }
            Section {
                if summary.fills.isEmpty {
                    Text(tr("这个月没有加油站付款。", "No petrol station payments this month.", "Tiada bayaran stesen minyak bulan ini.")).foregroundStyle(.secondary)
                }
                ForEach(summary.fills) { fill in
                    NavigationLink { ExpenseDetailView(id: fill.expense.id, embeddedInNavigation: true) } label: { FuelFillRow(fill: fill) }
                }
            } header: {
                Text(tr("加油记录", "Fill-ups", "Isian minyak"))
            } footer: {
                FootNote(tr("按在加油站付的金额估算，实际余额以官方记录为准。在站内商店买的，请改到其他分类。", "Estimated from what you paid at petrol stations; the official balance may differ. Move station shop purchases to another category.", "Dianggar daripada bayaran di stesen minyak; baki rasmi mungkin berbeza. Pindahkan pembelian kedai stesen ke kategori lain."))
            }
            Section {
                Picker(tr("每月配额", "Monthly quota", "Kuota bulanan"), selection: $quota) {
                    Text(tr("300 升 · 一般", "300 L · standard", "300 L · biasa")).tag(FuelSubsidy.standardQuota)
                    Text(tr("800 升 · 全职 e-hailing", "800 L · full-time e-hailing", "800 L · e-hailing sepenuh masa")).tag(FuelSubsidy.eHailingQuota)
                }
                Toggle(tr("用到 80% 和用完时提醒", "Alert at 80% and when used up", "Maklum pada 80% dan apabila habis"), isOn: $alerts)
            } footer: {
                FootNote(tr("BUDI95：符合资格的公民 RON95 每升 RM1.99，每月 300 升（2026 年 4 至 8 月曾为 200 升）。超出部分按市场价。", "BUDI95: RON95 at RM1.99 a litre for eligible citizens, up to 300 L a month (200 L from April to August 2026). Fuel beyond that is at the market price.", "BUDI95: RON95 pada RM1.99 seliter untuk warganegara layak, sehingga 300 L sebulan (200 L dari April hingga Ogos 2026). Selebihnya pada harga pasaran."))
            }
        }
        .yuejiListSurface()
        .navigationTitle(tr("油价补贴 BUDI95", "Fuel subsidy (BUDI95)", "Subsidi minyak (BUDI95)"))
        .task { await refreshPrices() }
        .onChange(of: alerts) { _, on in if on { Task { await FuelSubsidyNotifier.shared.check() } } }
    }
    private func statusLine(_ summary: FuelQuotaMonth) -> String {
        if summary.share >= 1 {
            let over = FuelSubsidy.litres(summary.over)
            return tr("配额已用完；另外约 \(over) 按市场价。", LocalizedPhrase("Quota used up; about \(over) more at the market price."), "Kuota habis; kira-kira \(over) lagi pada harga pasaran.")
        }
        let left = FuelSubsidy.litres(summary.left)
        var line = tr("还剩约 \(left)", LocalizedPhrase("About \(left) left"), "Kira-kira \(left) lagi")
        if let projected = summary.projected, summary.used > 0 {
            let shown = FuelSubsidy.litres(projected)
            if projected > summary.quota {
                line += tr("；按目前速度整个月会用约 \(shown)，超出配额。", LocalizedPhrase("; at this pace you'll use about \(shown) this month, over the quota."), "; pada kadar ini anda akan guna kira-kira \(shown) bulan ini, melebihi kuota.")
            } else {
                line += tr("；按目前速度整个月会用约 \(shown)。", LocalizedPhrase("; at this pace you'll use about \(shown) this month."), "; pada kadar ini anda akan guna kira-kira \(shown) bulan ini.")
            }
        }
        return line
    }
    private func quotaColor(_ share: Double) -> Color {
        if share >= 1 { return IslandPalette.coral }
        if share >= 0.8 { return IslandPalette.pumpkin }
        return IslandPalette.mint
    }
    private func refreshPrices() async {
        checking = true
        defer { checking = false }
        if let quote = try? await FuelPriceService.fetch("ron95_budi95") { subsidisedPrice = NSDecimalNumber(decimal: quote.price).doubleValue }
        if let quote = try? await FuelPriceService.fetch("ron95") { marketPrice = NSDecimalNumber(decimal: quote.price).doubleValue }
    }
}

private struct FuelFillRow: View {
    let fill: FuelFill
    var body: some View {
        let litres: String = FuelSubsidy.litres(fill.subsidisedLitres + fill.marketLitres)
        let when: String = [recordDay(fill.expense.date), recordTime(fill.expense.date) ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
        RecordRow(symbol: "fuelpump.fill", color: IslandPalette.pumpkin, title: fill.expense.displayName) {
            Text(money(fill.cents))
        } details: {
            Text(when + " · ≈ " + litres).font(.footnote).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}
