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

/// A two-page A4 report of a month, drawn from SwiftUI pages so text and charts stay sharp.
enum MonthlyReportPDF {
    static let width: CGFloat = 595.2
    static let height: CGFloat = 841.8
    static let margin: CGFloat = 40
    static var contentWidth: CGFloat { width - margin * 2 }

    @MainActor static func make(review: MonthlyReview, extras: MonthlyReportExtras, ledger: Ledger, summary: String?, locale: Locale) -> URL? {
        let monthName: String = review.month.appFormatted(.dateTime.year().month(.wide))
        let title: String = tr("月记月报 · ", "YueJi monthly report · ", "Laporan bulanan YueJi · ") + monthName
        let url: URL = FileManager.default.temporaryDirectory.appendingPathComponent("YueJi-Monthly-" + monthKey(review.month) + ".pdf")
        var box = CGRect(x: 0, y: 0, width: width, height: height)
        let info: [CFString: Any] = [kCGPDFContextTitle: title, kCGPDFContextCreator: "YueJi"]
        guard let context = CGContext(url as CFURL, mediaBox: &box, info as CFDictionary) else { return nil }
        let made: Date = Date()
        draw(MonthlyReportFirstPage(review: review, extras: extras, ledger: ledger, summary: summary, made: made), in: context, locale: locale)
        draw(MonthlyReportSecondPage(review: review, extras: extras, made: made), in: context, locale: locale)
        context.closePDF()
        return url
    }
    @MainActor private static func draw<Page: View>(_ page: Page, in context: CGContext, locale: Locale) {
        let content = page
            .frame(width: width, height: height, alignment: .topLeading)
            .background(Color.white)
            .environment(\.colorScheme, .light)
            .environment(\.locale, locale)
            .environment(\.dynamicTypeSize, .large)
        let renderer = ImageRenderer(content: content)
        renderer.proposedSize = ProposedViewSize(width: width, height: height)
        renderer.render { _, render in
            context.beginPDFPage(nil)
            render(context)
            context.endPDFPage()
        }
    }
}

// MARK: - Pages

private enum ReportStyle {
    static let ink = Color(white: 0.12)
    static let muted = Color(white: 0.45)
    static let panel = Color(white: 0.955)
    static let track = Color(white: 0.9)
    static let accent = IslandPalette.lagoon
}

private struct ReportHeading: View {
    let text: String
    var body: some View {
        Text(text).font(.system(size: 12, weight: .semibold)).foregroundStyle(ReportStyle.ink)
    }
}

private struct ReportFigure: View {
    let title: String
    let value: String
    let note: String
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.system(size: 9.5, weight: .medium)).foregroundStyle(ReportStyle.muted)
            Text(value).font(.system(size: 19, weight: .bold)).monospacedDigit().foregroundStyle(ReportStyle.ink).lineLimit(1).minimumScaleFactor(0.6)
            Text(note).font(.system(size: 8.5)).foregroundStyle(ReportStyle.muted).lineLimit(2)
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 74, alignment: .topLeading)
        .background(ReportStyle.panel, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

private struct ReportBar: View {
    let share: Double
    let color: Color
    var body: some View {
        let full: CGFloat = MonthlyReportPDF.contentWidth
        let clamped: Double = min(1, max(0, share))
        let filled: CGFloat = max(5, full * CGFloat(clamped))
        ZStack(alignment: .leading) {
            Capsule().fill(ReportStyle.track).frame(width: full, height: 5)
            Capsule().fill(color).frame(width: filled, height: 5)
        }
    }
}

private struct ReportPageHeader: View {
    let month: Date
    let made: Date
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(tr("月记 · 月报", "YueJi · Monthly report", "YueJi · Laporan bulanan")).font(.system(size: 10, weight: .semibold)).foregroundStyle(ReportStyle.accent)
                Text(month.appFormatted(.dateTime.year().month(.wide))).font(.system(size: 24, weight: .bold)).foregroundStyle(ReportStyle.ink)
            }
            Spacer()
            Text(tr("生成于 ", "Made on ", "Dibuat pada ") + made.appFormatted(date: .abbreviated, time: .omitted))
                .font(.system(size: 9)).foregroundStyle(ReportStyle.muted)
        }
    }
}

private struct ReportPageFooter: View {
    let page: Int
    var body: some View {
        HStack {
            Text(tr("由月记根据你自己的记录生成", "Made by YueJi from your own records", "Dibuat oleh YueJi daripada rekod anda sendiri"))
            Spacer()
            Text(tr("第 \(page) / 2 页", LocalizedPhrase("Page \(page) of 2"), "Halaman \(page) daripada 2"))
        }
        .font(.system(size: 8.5))
        .foregroundStyle(ReportStyle.muted)
    }
}

private struct MonthlyReportFirstPage: View {
    let review: MonthlyReview
    let extras: MonthlyReportExtras
    let ledger: Ledger
    let summary: String?
    let made: Date
    private var comparison: String {
        guard review.previous > 0 else { return tr("上月没有消费", "Nothing spent the month before", "Tiada belanja bulan sebelumnya") }
        let change: Int = Int((Double(review.spent - review.previous) / Double(review.previous) * 100).rounded())
        let less: Int = -change
        if change >= 0 { return tr("比上月多 \(change)%", LocalizedPhrase("\(change)% more than the month before"), "\(change)% lebih daripada bulan sebelumnya") }
        return tr("比上月少 \(less)%", LocalizedPhrase("\(less)% less than the month before"), "\(less)% kurang daripada bulan sebelumnya")
    }
    private var incomeNote: String {
        guard review.income > 0 else { return tr("这个月没有记录收入", "No income recorded this month", "Tiada pendapatan direkod bulan ini") }
        let net: Int = review.income - review.spent
        let sign: String = net >= 0 ? "+" : "−"
        return tr("收入减消费 ", "Income minus spending ", "Pendapatan tolak belanja ") + sign + money(abs(net))
    }
    private var budgetValue: String {
        guard review.budget > 0 else { return "—" }
        let spent: String = money(review.budgetSpent)
        return spent + " / " + money(review.budget)
    }
    private var budgetNote: String {
        guard review.budget > 0 else { return tr("没有设预算", "No budget set", "Tiada bajet ditetapkan") }
        if review.budgetSpent <= review.budget { return tr("比预算少花 ", "Under budget by ", "Bawah bajet sebanyak ") + money(review.budget - review.budgetSpent) }
        return tr("超出预算 ", "Over budget by ", "Melebihi bajet sebanyak ") + money(review.budgetSpent - review.budget)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            ReportPageHeader(month: review.month, made: made)
            HStack(spacing: 10) {
                ReportFigure(title: tr("消费", "Spent", "Belanja"), value: money(review.spent), note: comparison)
                ReportFigure(title: tr("收入", "Income", "Pendapatan"), value: review.income > 0 ? money(review.income) : "—", note: incomeNote)
            }
            HStack(spacing: 10) {
                ReportFigure(title: tr("预算", "Budget", "Bajet"), value: budgetValue, note: budgetNote)
                ReportFigure(title: tr("没有消费的日子", "Days without spending", "Hari tanpa belanja"), value: "\(review.quietDays) / \(review.days)",
                             note: tr("共 \(review.entries) 笔消费", LocalizedPhrase("\(review.entries) payments in all"), "\(review.entries) bayaran semuanya"))
            }
            if let summary, !summary.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ReportHeading(text: tr("小结", "Summary", "Ringkasan"))
                    Text(summary).font(.system(size: 10.5)).foregroundStyle(ReportStyle.ink).lineLimit(7).fixedSize(horizontal: false, vertical: true)
                }
            }
            MonthlyReportDailyChart(daily: extras.daily)
            MonthlyReportCategories(review: review, ledger: ledger)
            Spacer(minLength: 0)
            ReportPageFooter(page: 1)
        }
        .padding(MonthlyReportPDF.margin)
    }
}

private struct MonthlyReportDailyChart: View {
    let daily: [Int]
    private struct Day: Identifiable {
        let day: Int
        let ringgit: Double
        var id: Int { day }
    }
    private var days: [Day] {
        var result: [Day] = []
        for (index, cents) in daily.enumerated() { result.append(Day(day: index + 1, ringgit: Double(cents) / 100)) }
        return result
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ReportHeading(text: tr("每日消费", "Spending by day", "Belanja mengikut hari"))
            Chart(days) { day in
                BarMark(x: .value("Day", day.day), y: .value("RM", day.ringgit))
                    .foregroundStyle(ReportStyle.accent)
                    .cornerRadius(2)
            }
            .chartXScale(domain: 0...(daily.count + 1))
            .chartXAxis {
                AxisMarks(values: [1, 8, 15, 22, 29]) { _ in
                    AxisValueLabel().font(.system(size: 8))
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading) { _ in
                    AxisGridLine().foregroundStyle(ReportStyle.track)
                    AxisValueLabel().font(.system(size: 8))
                }
            }
            .frame(height: 130)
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
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            ReportHeading(text: tr("分类", "Categories", "Kategori"))
            ForEach(review.categories) { part in
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text(part.name).font(.system(size: 10.5, weight: .medium)).foregroundStyle(ReportStyle.ink)
                        Spacer()
                        Text(change(part)).font(.system(size: 9)).foregroundStyle(part.cents > part.previous ? IslandPalette.pumpkin : ReportStyle.muted).monospacedDigit()
                        Text(money(part.cents)).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(ReportStyle.ink).monospacedDigit()
                    }
                    ReportBar(share: review.spent > 0 ? Double(part.cents) / Double(review.spent) : 0, color: ledger.categoryTint(part.id))
                }
            }
            Text(tr("右边的变化和上个月比较。", "Changes are against the month before.", "Perubahan berbanding bulan sebelumnya."))
                .font(.system(size: 8.5)).foregroundStyle(ReportStyle.muted)
        }
    }
}

private struct ReportListRow: View {
    let title: String
    let value: String
    var body: some View {
        HStack(spacing: 8) {
            Text(title).font(.system(size: 10.5)).foregroundStyle(ReportStyle.ink).lineLimit(1)
            Spacer(minLength: 6)
            Text(value).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(ReportStyle.ink).monospacedDigit()
        }
    }
}

private struct MonthlyReportSecondPage: View {
    let review: MonthlyReview
    let extras: MonthlyReportExtras
    let made: Date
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
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            ReportPageHeader(month: review.month, made: made)
            HStack(alignment: .top, spacing: 24) {
                VStack(alignment: .leading, spacing: 7) {
                    ReportHeading(text: tr("花得最多的商家", "Top shops", "Kedai utama"))
                    if review.merchants.isEmpty { Text("—").font(.system(size: 10.5)).foregroundStyle(ReportStyle.muted) }
                    ForEach(review.merchants) { part in
                        ReportListRow(title: part.name + " · \(part.count)×", value: money(part.cents))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
                VStack(alignment: .leading, spacing: 7) {
                    ReportHeading(text: tr("最大的几笔", "Largest purchases", "Pembelian terbesar"))
                    ForEach(review.largest) { entry in
                        ReportListRow(title: entry.displayName, value: money(entry.personalSpending))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            VStack(alignment: .leading, spacing: 8) {
                ReportHeading(text: tr("储蓄", "Savings", "Simpanan"))
                ReportListRow(title: tr("这个月存入", "Saved this month", "Disimpan bulan ini"), value: money(extras.saved))
                ForEach(extras.goals) { goal in
                    VStack(alignment: .leading, spacing: 4) {
                        ReportListRow(title: goal.name, value: money(goal.balance) + " / " + money(goal.target))
                        ReportBar(share: goal.progress, color: IslandPalette.mint)
                    }
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                ReportHeading(text: tr("现在的情况", "Where things stand now", "Keadaan sekarang"))
                ReportListRow(title: tr("朋友", "Friends", "Rakan"), value: friendsLine)
                ReportListRow(title: taxTitle, value: money(extras.taxRelief))
                ReportListRow(title: tr("财务健康", "Money health", "Kesihatan kewangan"), value: extras.health.map { "\($0) / 100" } ?? "—")
                if review.findings > 0 {
                    ReportListRow(title: tr("值得检查的扣款", "Charges worth checking", "Caj perlu disemak"), value: "\(review.findings)")
                }
                Text(tr("这一栏是生成报告当天的数字，不只是这个月。", "These figures are as of the day the report was made, not only this month.", "Angka ini setakat hari laporan dibuat, bukan bulan ini sahaja."))
                    .font(.system(size: 8.5)).foregroundStyle(ReportStyle.muted)
            }
            Spacer(minLength: 0)
            ReportPageFooter(page: 2)
        }
        .padding(MonthlyReportPDF.margin)
    }
}
