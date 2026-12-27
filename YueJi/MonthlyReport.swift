import SwiftUI
import Charts

// MARK: - Figures

/// What the PDF shows beyond the monthly review.
struct MonthlyReportExtras: Equatable {
    struct Goal: Identifiable, Equatable {
        let id: String
        let name: String
        let balance: Int
        let target: Int
        var progress: Double { min(1, Double(balance) / Double(max(1, target))) }
    }
    /// Spending on each day of the month; the first is the 1st.
    let daily: [Int]
    /// Put into savings goals during the month.
    let saved: Int
    let goals: [Goal]
    /// Friends' balances as they are now.
    let owedToYou: Int
    let youOwe: Int
    /// Claimable tax relief for the report's year, as recorded now.
    let taxRelief: Int
    let year: Int
    /// Money health now; nil until there's enough to judge.
    let health: Int?
}

extension Ledger {
    func monthlyReportExtras(_ month: Date, calendar: Calendar = .app) -> MonthlyReportExtras {
        let start: Date = calendar.dateInterval(of: .month, for: month)?.start ?? calendar.startOfDay(for: month)
        let end: Date = calendar.date(byAdding: .month, value: 1, to: start) ?? start
        let days: Int = calendar.range(of: .day, in: .month, for: start)?.count ?? 30
        var daily: [Int] = Array(repeating: 0, count: days)
        // The same payments the monthly review counts.
        for entry in expenses where !entry.isLoan && entry.personalSpending > 0 && entry.date >= start && entry.date < end {
            let day: Int = calendar.component(.day, from: entry.date) - 1
            if day >= 0 && day < days { daily[day] += entry.personalSpending }
        }
        var saved = 0
        var goals: [MonthlyReportExtras.Goal] = []
        for goal in savingsGoals {
            for entry in goal.entries where entry.date >= start && entry.date < end { saved += entry.cents }
            goals.append(MonthlyReportExtras.Goal(id: goal.id, name: goal.name, balance: goal.balance, target: goal.target))
        }
        var owed = 0
        var owe = 0
        for balance in friendBalances {
            owed += balance.owed
            owe += balance.payable
        }
        let year: Int = calendar.component(.year, from: start)
        return MonthlyReportExtras(daily: daily, saved: saved, goals: Array(goals.prefix(4)), owedToYou: owed, youOwe: owe,
                                   taxRelief: taxReliefTotal(year: year), year: year, health: moneyHealth(calendar: calendar).score)
    }
}

// MARK: - PDF

/// A PDF made to be shared, kept in the temporary folder.
struct MonthlyReportFile: Identifiable {
    let id = UUID()
    let url: URL
}

/// A two-page A4 report of a month.
enum MonthlyReportPDF {
    @MainActor static func make(review: MonthlyReview, extras: MonthlyReportExtras, ledger: Ledger, summary: String?, locale: Locale) -> URL? {
        let monthName: String = review.month.appFormatted(.dateTime.year().month(.wide))
        let title: String = tr("MoneyTrack 月报 · ", "MoneyTrack monthly report · ", "Laporan bulanan MoneyTrack · ") + monthName
        let url: URL = FileManager.default.temporaryDirectory.appendingPathComponent("YueJi-Monthly-" + monthKey(review.month) + ".pdf")
        guard let book = ReportBook(url: url, title: title, locale: locale) else { return nil }
        let made: Date = Date()
        let moon: UIImage? = ReportBook.moon()
        book.add(MonthlyReportFirstPage(review: review, extras: extras, ledger: ledger, summary: summary, made: made, moon: moon))
        book.add(MonthlyReportSecondPage(review: review, extras: extras, ledger: ledger, made: made, moon: moon))
        book.close()
        return url
    }
}

// MARK: - Pages

private struct ReportFigure: View {
    let symbol: String
    let color: Color
    let title: String
    let value: String
    let note: String
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Image(systemName: symbol).font(.system(size: 9, weight: .semibold)).foregroundStyle(color)
                ReportLine(title).font(.system(size: 9.5, weight: .medium)).foregroundStyle(ReportPaper.muted)
            }
            ReportLine(value).font(.system(size: 16, weight: .bold)).monospacedDigit().foregroundStyle(ReportPaper.ink)
            Text(note).font(.system(size: 8.5)).foregroundStyle(ReportPaper.muted).lineLimit(2)
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 74, maxHeight: .infinity, alignment: .topLeading)
        .background(ReportPaper.card, in: RoundedRectangle(cornerRadius: ReportPaper.corner, style: .continuous))
    }
}

@MainActor private func reportHeader(_ month: Date, made: Date, moon: UIImage?) -> ReportHeader {
    ReportHeader(kind: tr("月报", "Monthly report", "Laporan bulanan"), title: month.appFormatted(.dateTime.year().month(.wide)), made: made, moon: moon)
}

private struct MonthlyReportFirstPage: View {
    let review: MonthlyReview
    let extras: MonthlyReportExtras
    let ledger: Ledger
    let summary: String?
    let made: Date
    let moon: UIImage?
    private var comparison: String {
        guard review.previous > 0 else { return tr("上月没有消费", "Nothing spent the month before", "Tiada belanja bulan sebelumnya") }
        let change: Int = Int((Double(review.spent - review.previous) / Double(review.previous) * 100).rounded())
        let less: Int = -change
        // After a month with hardly anything in it a percentage says nothing.
        if change > 300 {
            let before: String = money(review.previous)
            return tr("上月 \(before)", LocalizedPhrase("\(before) the month before"), "\(before) bulan sebelumnya")
        }
        if change >= 0 { return tr("比上月多 \(change)%", LocalizedPhrase("\(change)% more than the month before"), "\(change)% lebih daripada bulan sebelumnya") }
        return tr("比上月少 \(less)%", LocalizedPhrase("\(less)% less than the month before"), "\(less)% kurang daripada bulan sebelumnya")
    }
    private var incomeNote: String {
        guard review.income > 0 else { return tr("这个月没有记录收入", "No income recorded this month", "Tiada pendapatan direkod bulan ini") }
        let net: Int = review.income - review.spent
        let sign: String = net >= 0 ? "+" : "−"
        return tr("收入减消费 ", "Income minus spending ", "Pendapatan tolak belanja ") + sign + money(abs(net))
    }
    private var budgetTitle: String {
        let name: String = tr("预算", "Budget", "Bajet")
        return review.budget > 0 ? name + " " + money(review.budget) : name
    }
    private var budgetNote: String {
        guard review.budget > 0 else { return tr("没有设预算", "No budget set", "Tiada bajet ditetapkan") }
        if review.budgetSpent <= review.budget { return tr("比预算少花 ", "Under budget by ", "Bawah bajet sebanyak ") + money(review.budget - review.budgetSpent) }
        return tr("超出预算 ", "Over budget by ", "Melebihi bajet sebanyak ") + money(review.budgetSpent - review.budget)
    }
    private var figures: some View {
        HStack(spacing: 10) {
            ReportFigure(symbol: "arrow.down.left", color: IslandPalette.mint, title: tr("收入", "Income", "Pendapatan"),
                         value: review.income > 0 ? money(review.income) : "—", note: incomeNote)
            ReportFigure(symbol: "chart.pie.fill", color: review.budget > 0 && review.budgetSpent > review.budget ? IslandPalette.coral : IslandPalette.sky, title: budgetTitle,
                         value: review.budget > 0 ? money(review.budgetSpent) : "—", note: budgetNote)
            ReportFigure(symbol: "moon.stars.fill", color: IslandPalette.leaf, title: tr("没有消费的日子", "Days without spending", "Hari tanpa belanja"),
                         value: "\(review.quietDays) / \(review.days)",
                         note: tr("共 \(review.entries) 笔消费", LocalizedPhrase("\(review.entries) payments in all"), "\(review.entries) bayaran semuanya"))
        }
        .fixedSize(horizontal: false, vertical: true)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            reportHeader(review.month, made: made, moon: moon).padding(.bottom, 4)
            ReportHero(title: tr("消费", "Spent", "Belanja"), cents: review.spent, note: comparison)
            figures
            if let summary, !summary.isEmpty {
                ReportCard {
                    Text(summary).font(.system(size: 10.5)).lineSpacing(1.5).foregroundStyle(ReportPaper.ink).lineLimit(6).fixedSize(horizontal: false, vertical: true)
                }
            }
            MonthlyReportDailyChart(month: review.month, daily: extras.daily)
            MonthlyReportCategories(review: review, ledger: ledger)
            Spacer(minLength: 0)
            ReportFooter(page: 1, count: 2)
        }
    }
}

private struct MonthlyReportDailyChart: View {
    let month: Date
    let daily: [Int]
    private struct Day: Identifiable {
        let day: Int
        let cents: Int
        var id: Int { day }
        var ringgit: Double { Double(cents) / 100 }
    }
    private var days: [Day] {
        var result: [Day] = []
        for (index, cents) in daily.enumerated() { result.append(Day(day: index + 1, cents: cents)) }
        return result
    }
    /// The day most was spent on: the only bar in the full colour, named beside the heading.
    private var largest: Day? {
        var best: Day?
        for day in days where day.cents > (best?.cents ?? 0) { best = day }
        return best
    }
    private var note: String? {
        guard let largest, let date = Calendar.app.date(byAdding: .day, value: largest.day - 1, to: month) else { return nil }
        let day: String = date.appFormatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
        return tr("最多的一天：\(day)，\(money(largest.cents))", LocalizedPhrase("Most on \(day): \(money(largest.cents))"), "Paling banyak pada \(day): \(money(largest.cents))")
    }
    var body: some View {
        let top: Int = largest?.day ?? 0
        ReportCard(title: tr("每日消费", "Spending by day", "Belanja mengikut hari"), note: note) {
            Chart(days) { day in
                BarMark(x: .value("Day", day.day), y: .value("RM", day.ringgit), width: .fixed(9))
                    .foregroundStyle(ReportPaper.accent.opacity(day.day == top ? 1 : 0.42))
                    .cornerRadius(3)
            }
            .chartXScale(domain: 0...(daily.count + 1))
            .chartXAxis {
                AxisMarks(values: [1, 8, 15, 22, 29]) { _ in
                    AxisValueLabel().font(.system(size: 8)).foregroundStyle(ReportPaper.muted)
                }
            }
            .chartYAxis {
                AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { _ in
                    AxisGridLine().foregroundStyle(ReportPaper.track)
                    AxisValueLabel().font(.system(size: 8)).foregroundStyle(ReportPaper.muted)
                }
            }
            .frame(height: 94)
        }
    }
}

private struct MonthlyReportCategories: View {
    let review: MonthlyReview
    let ledger: Ledger
    private func change(_ part: MonthlyReview.Part) -> String {
        if part.previous == 0 { return tr("上月没有", "new", "baharu") }
        let sign: String = part.growth >= 0 ? "+" : "−"
        return sign + money(abs(part.growth))
    }
    private func row(_ part: MonthlyReview.Part) -> some View {
        let color: Color = ledger.categoryTint(part.id)
        let share: Double = review.spent > 0 ? Double(part.cents) / Double(review.spent) : 0
        return HStack(spacing: 10) {
            ReportTile(symbol: ledger.categorySymbol(part.id), color: color)
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(part.name).font(.system(size: 10.5, weight: .medium)).foregroundStyle(ReportPaper.ink).lineLimit(1)
                    Spacer(minLength: 6)
                    Text(change(part)).font(.system(size: 9)).foregroundStyle(ReportPaper.muted).monospacedDigit()
                    Text(money(part.cents)).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(ReportPaper.ink).monospacedDigit().frame(minWidth: 72, alignment: .trailing)
                }
                ReportBar(share: share, color: color)
            }
        }
    }
    var body: some View {
        if !review.categories.isEmpty {
            ReportCard(title: tr("分类", "Categories", "Kategori"), note: tr("和上个月比较", "Against the month before", "Berbanding bulan sebelumnya"), spacing: 9) {
                ForEach(review.categories) { part in row(part) }
            }
        }
    }
}

private struct MonthlyReportSecondPage: View {
    let review: MonthlyReview
    let extras: MonthlyReportExtras
    let ledger: Ledger
    let made: Date
    let moon: UIImage?
    private var friendsLine: String {
        if extras.owedToYou == 0 && extras.youOwe == 0 { return tr("朋友之间都结清了", "All settled with friends", "Semua selesai dengan rakan") }
        let owed: String = tr("朋友欠你 ", "Friends owe you ", "Rakan berhutang ") + money(extras.owedToYou)
        let owe: String = tr("你欠朋友 ", "You owe ", "Anda berhutang ") + money(extras.youOwe)
        return owed + " · " + owe
    }
    private var taxTitle: String {
        let year: String = String(extras.year)
        return tr("\(year) 年可申报扣税", LocalizedPhrase("Claimable tax relief, \(year)"), "Pelepasan cukai boleh dituntut, \(year)")
    }
    private var shops: some View {
        ReportCard(title: tr("花得最多的商家", "Top shops", "Kedai utama")) {
            if review.merchants.isEmpty { Text("—").font(.system(size: 10.5)).foregroundStyle(ReportPaper.muted) }
            ForEach(review.merchants) { part in ReportListRow(title: part.name + " · \(part.count)×", value: money(part.cents)) }
        }
    }
    private var purchases: some View {
        ReportCard(title: tr("最大的几笔", "Largest purchases", "Pembelian terbesar")) {
            if review.largest.isEmpty { Text("—").font(.system(size: 10.5)).foregroundStyle(ReportPaper.muted) }
            ForEach(review.largest) { entry in ReportListRow(title: entry.displayName, value: money(entry.personalSpending)) }
        }
    }
    private var savings: some View {
        ReportCard(title: tr("储蓄", "Savings", "Simpanan"), spacing: 10) {
            ReportListRow(title: tr("这个月存入", "Saved this month", "Disimpan bulan ini"), value: money(extras.saved), strong: true)
            ForEach(extras.goals) { goal in
                HStack(spacing: 10) {
                    ReportTile(symbol: "star.fill", color: IslandPalette.pumpkin)
                    VStack(alignment: .leading, spacing: 4) {
                        ReportListRow(title: goal.name, value: money(goal.balance) + " / " + money(goal.target))
                        ReportBar(share: goal.progress, color: IslandPalette.mint)
                    }
                }
            }
        }
    }
    private var now: some View {
        ReportCard(title: tr("现在的情况", "Where things stand now", "Keadaan sekarang"),
                   note: tr("生成报告当天的数字", "On the day this report was made", "Pada hari laporan ini dibuat")) {
            ReportListRow(title: tr("朋友", "Friends", "Rakan"), value: friendsLine)
            ReportListRow(title: taxTitle, value: money(extras.taxRelief))
            ReportListRow(title: tr("财务健康", "Money health", "Kesihatan kewangan"), value: extras.health.map { "\($0) / 100" } ?? "—")
            if review.findings > 0 {
                ReportListRow(title: tr("值得检查的扣款", "Charges worth checking", "Caj perlu disemak"), value: "\(review.findings)", tint: IslandPalette.pumpkin)
            }
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            reportHeader(review.month, made: made, moon: moon)
            HStack(alignment: .top, spacing: 14) { shops; purchases }
            savings
            now
            Spacer(minLength: 0)
            ReportFooter(page: 2, count: 2)
        }
    }
}
