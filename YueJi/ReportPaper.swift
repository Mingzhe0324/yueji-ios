import SwiftUI

/// What the app puts on paper. The monthly report and the year's tax reliefs look alike, and like the app's own pages:
/// the smiling moon at the top, one large figure, light cards, and every category in its own tile and colour.
enum ReportPaper {
    /// A4, in points.
    static let width: CGFloat = 595.2
    static let height: CGFloat = 841.8
    static let margin: CGFloat = 40
    static let content: CGFloat = width - margin * 2
    static let corner: CGFloat = 14
    static let ink = Color(white: 0.1)
    static let muted = Color(white: 0.44)
    static let card = Color(red: 0.956, green: 0.96, blue: 0.972)
    static let track = Color(white: 0.87)
    static let accent = IslandPalette.sky
}

/// A PDF being written, page after page. Words, charts and symbols stay sharp at any size.
@MainActor
final class ReportBook {
    private let context: CGContext
    private let locale: Locale
    init?(url: URL, title: String, locale: Locale) {
        var box = CGRect(x: 0, y: 0, width: ReportPaper.width, height: ReportPaper.height)
        let info: [CFString: Any] = [kCGPDFContextTitle: title, kCGPDFContextCreator: "YueJi"]
        guard let context = CGContext(url as CFURL, mediaBox: &box, info as CFDictionary) else { return nil }
        self.context = context
        self.locale = locale
    }
    /// One page, with its margins. A photo is laid into the box given from the page's top left corner; it goes in as the
    /// file it is, so a year of receipts stays small.
    func add<Page: View>(_ page: Page, photo: UIImage? = nil, in box: CGRect = .zero) {
        let content = page
            .frame(width: ReportPaper.content, height: ReportPaper.height - ReportPaper.margin * 2, alignment: .topLeading)
            .padding(ReportPaper.margin)
            .background(Color.white)
            .environment(\.colorScheme, .light)
            .environment(\.locale, locale)
            .environment(\.dynamicTypeSize, .large)
        let renderer = ImageRenderer(content: content)
        renderer.proposedSize = ProposedViewSize(width: ReportPaper.width, height: ReportPaper.height)
        renderer.render { _, render in
            self.context.beginPDFPage(nil)
            render(self.context)
            if let picture = photo?.cgImage { self.lay(picture, in: box) }
            self.context.endPDFPage()
        }
    }
    func close() { context.closePDF() }
    private func lay(_ picture: CGImage, in box: CGRect) {
        let wide = CGFloat(max(1, picture.width))
        let tall = CGFloat(max(1, picture.height))
        let scale: CGFloat = min(box.width / wide, box.height / tall, 1)
        let size = CGSize(width: wide * scale, height: tall * scale)
        // The page counts from its bottom left corner.
        let place = CGRect(x: box.midX - size.width / 2, y: ReportPaper.height - box.minY - size.height, width: size.width, height: size.height)
        context.saveGState()
        context.addPath(CGPath(roundedRect: place, cornerWidth: 10, cornerHeight: 10, transform: nil))
        context.clip()
        context.draw(picture, in: place)
        context.restoreGState()
    }
    /// The moon as a picture: its soft light has no other way onto paper.
    static func moon(_ mood: MoonMood = .happy) -> UIImage? {
        let renderer = ImageRenderer(content: MoonFriend(mood: mood, size: 120, lively: false))
        renderer.scale = 2
        return renderer.uiImage
    }
}

// MARK: - Parts

/// A category's sign on a flat tint. On paper a gradient loses its transparency and swallows the sign.
struct ReportTile: View {
    let symbol: String
    let color: Color
    var size: CGFloat = 24
    var body: some View {
        Image(systemName: symbol).font(.system(size: size * 0.46, weight: .semibold)).foregroundStyle(color)
            .frame(width: size, height: size)
            .background(color.opacity(0.16), in: RoundedRectangle(cornerRadius: size * 0.3, style: .continuous))
    }
}
/// One line, in full size wherever it fits. Widths on paper are rounded to whole points, and a line that may shrink does so
/// for the sake of a hair; this one shrinks only when it is really too long for its place.
struct ReportLine: View {
    let text: String
    var smallest: CGFloat = 0.6
    init(_ text: String, smallest: CGFloat = 0.6) {
        self.text = text
        self.smallest = smallest
    }
    var body: some View {
        ViewThatFits(in: .horizontal) {
            Text(text).lineLimit(1).fixedSize()
            Text(text).lineLimit(1).minimumScaleFactor(smallest)
        }
    }
}

/// The moon, what this is, and the month or year it is about.
struct ReportHeader: View {
    nonisolated static let height: CGFloat = 46
    let kind: String
    let title: String
    let made: Date
    let moon: UIImage?
    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            if let moon { Image(uiImage: moon).resizable().scaledToFit().frame(width: 46, height: 46) }
            VStack(alignment: .leading, spacing: 1) {
                Text(tr("MoneyTrack", "MoneyTrack", "MoneyTrack") + " · " + kind).font(.system(size: 10, weight: .semibold)).foregroundStyle(ReportPaper.accent)
                ReportLine(title).font(.system(size: 21, weight: .bold)).foregroundStyle(ReportPaper.ink)
            }
            Spacer(minLength: 12)
            Text(tr("生成于 ", "Made on ", "Dibuat pada ") + made.appFormatted(date: .abbreviated, time: .omitted))
                .font(.system(size: 9)).foregroundStyle(ReportPaper.muted)
        }
        .frame(height: Self.height)
    }
}

struct ReportFooter: View {
    nonisolated static let height: CGFloat = 12
    let page: Int
    let count: Int
    var body: some View {
        HStack {
            Text(tr("由 MoneyTrack 根据你自己的记录生成", "Made by MoneyTrack from your own records", "Dibuat oleh MoneyTrack daripada rekod anda sendiri"))
            Spacer()
            Text(tr("第 \(page) / \(count) 页", LocalizedPhrase("Page \(page) of \(count)"), "Halaman \(page) daripada \(count)"))
        }
        .font(.system(size: 8.5))
        .foregroundStyle(ReportPaper.muted)
        .frame(height: Self.height)
    }
}

/// The figure the page is about, as large as on the app's own pages.
struct ReportHero: View {
    nonisolated static let height: CGFloat = 76
    let title: String
    let cents: Int
    let note: String
    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(.system(size: 11.5, weight: .medium)).foregroundStyle(ReportPaper.muted)
            Text(HeroAmount.styled(money(cents), size: 36, ink: ReportPaper.muted)).foregroundStyle(ReportPaper.ink)
            ReportLine(note).font(.system(size: 10.5)).foregroundStyle(ReportPaper.muted)
        }
        .frame(maxWidth: .infinity, minHeight: Self.height, maxHeight: Self.height, alignment: .topLeading)
    }
}

/// A card with its heading above it, as on the app's pages.
struct ReportCard<Content: View>: View {
    var title: String? = nil
    var note: String? = nil
    var spacing: CGFloat = 8
    @ViewBuilder let content: () -> Content
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let title {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(title).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(ReportPaper.ink)
                    Spacer(minLength: 0)
                    if let note { Text(note).font(.system(size: 9)).foregroundStyle(ReportPaper.muted) }
                }
                .padding(.horizontal, 12)
            }
            VStack(alignment: .leading, spacing: spacing) { content() }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .background(ReportPaper.card, in: RoundedRectangle(cornerRadius: ReportPaper.corner, style: .continuous))
        }
    }
}

struct ReportBar: View {
    let share: Double
    let color: Color
    var body: some View {
        let part: Double = min(1, max(0, share))
        Capsule().fill(ReportPaper.track).frame(height: 4)
            .overlay(alignment: .leading) {
                GeometryReader { box in Capsule().fill(color).frame(width: max(4, box.size.width * CGFloat(part))) }
            }
    }
}

struct ReportListRow: View {
    let title: String
    let value: String
    var strong = false
    var tint: Color = ReportPaper.ink
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            ReportLine(title).font(.system(size: 10.5, weight: strong ? .semibold : .regular)).foregroundStyle(ReportPaper.ink)
            Spacer(minLength: 6)
            Text(value).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(tint).monospacedDigit()
        }
    }
}

// MARK: - The year's tax reliefs

/// What the tax report says, worked out before anything is drawn.
struct TaxReport {
    struct Row: Identifiable, Equatable {
        let id: String
        let day: String
        let title: String
        /// Which part of the relief, whether its receipt is in this file, and the e-invoice's number.
        let details: String
        let cents: Int
        var height: CGFloat { details.isEmpty ? 18 : 29 }
    }
    struct Relief: Identifiable {
        let id: String
        let name: String
        let symbol: String
        let color: Color
        let claimable: Int
        let limit: Int?
        let rows: [Row]
    }
    let year: Int
    let total: Int
    let reliefs: [Relief]
    /// The claims whose receipt was photographed, one page each.
    let receipts: [TaxReliefClaim]
    let estimate: TaxEstimate?

    init(ledger: Ledger, year: Int, estimate: TaxEstimate?, hasReceipt: (String) -> Bool) {
        self.year = year
        total = ledger.taxReliefTotal(year: year)
        let claims: [TaxReliefClaim] = ledger.taxReliefClaims(year: year)
        var reliefs: [Relief] = []
        for line in ledger.taxReliefSummary(year: year) where line.recorded > 0 {
            var rows: [Row] = []
            for claim in claims where claim.category == line.category.id || TaxRelief.category(claim.category)?.parent == line.category.id {
                var details: [String] = []
                if claim.category != line.category.id { details.append(TaxRelief.name(claim.category)) }
                if hasReceipt(claim.id) { details.append(tr("附收据", "Receipt attached", "Resit dilampirkan")) }
                if let invoice = claim.eInvoice.flatMap(EInvoice.parse) { details.append("e-Invoice " + invoice.documentID) }
                rows.append(Row(id: claim.id, day: claim.date.appFormatted(date: .numeric, time: .omitted), title: claim.title,
                                details: details.joined(separator: " · "), cents: claim.cents))
            }
            reliefs.append(Relief(id: line.category.id, name: line.category.name, symbol: line.category.symbol, color: taxReliefThemeColor(line.category.theme),
                                  claimable: line.claimable, limit: line.limit, rows: rows))
        }
        self.reliefs = reliefs
        receipts = claims.filter { hasReceipt($0.id) }
        self.estimate = estimate.flatMap { $0.income > 0 ? $0 : nil }
    }
}

/// How the claims spread over the pages. A card is never left with only its name at the foot of a page; one that is too
/// long for its page goes on at the top of the next.
enum TaxReportLayout {
    struct Piece: Equatable {
        let relief: Int
        let rows: Range<Int>
    }
    /// A card's own margins, its name and its bar.
    static let head: CGFloat = 64
    static let gap: CGFloat = 10
    /// The estimate and the closing note, kept together.
    static let estimate: CGFloat = 170
    static let note: CGFloat = 30
    /// What a page has left between its header and its footer.
    static let next: CGFloat = ReportPaper.height - ReportPaper.margin * 2 - ReportHeader.height - 18 - 12 - ReportFooter.height
    static let first: CGFloat = next - ReportHero.height - 14

    /// The cards of every page; the last page keeps `tail` free under its cards.
    static func pages(_ reliefs: [[CGFloat]], first: CGFloat = first, next: CGFloat = next, tail: CGFloat) -> [[Piece]] {
        var pages: [[Piece]] = [[]]
        var room: CGFloat = first
        for (index, heights) in reliefs.enumerated() {
            var start = 0
            while start < heights.count {
                if room < head + heights[start] && !(pages.last ?? []).isEmpty {
                    pages.append([])
                    room = next
                }
                var used: CGFloat = head + heights[start]
                var end = start + 1
                while end < heights.count && used + heights[end] <= room {
                    used += heights[end]
                    end += 1
                }
                pages[pages.count - 1].append(Piece(relief: index, rows: start..<end))
                room -= used + gap
                start = end
                if start < heights.count {
                    pages.append([])
                    room = next
                }
            }
        }
        if room < tail { pages.append([]) }
        return pages
    }
}

private struct TaxReportPage: View {
    let report: TaxReport
    let pieces: [TaxReportLayout.Piece]
    let number: Int
    let count: Int
    let last: Bool
    let made: Date
    let moon: UIImage?
    private var note: String {
        var claims = 0
        for relief in report.reliefs { claims += relief.rows.count }
        let photos: Int = report.receipts.count
        let all: String = claims == 1 ? tr("1 项", "1 item", "1 item") : tr("\(claims) 项", LocalizedPhrase("\(claims) items"), "\(claims) item")
        guard photos > 0 else { return all }
        let attached: String = photos == 1 ? tr("1 张收据附在后面", "1 receipt attached at the end", "1 resit dilampirkan di akhir")
            : tr("\(photos) 张收据附在后面", LocalizedPhrase("\(photos) receipts attached at the end"), "\(photos) resit dilampirkan di akhir")
        return all + " · " + attached
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ReportHeader(kind: tr("扣税整理", "Tax relief", "Pelepasan cukai"), title: TaxReportPage.title(report.year), made: made, moon: moon)
                .padding(.bottom, 18)
            if number == 1 {
                ReportHero(title: tr("可申报合计", "Claimable total", "Jumlah boleh dituntut"), cents: report.total, note: note)
                    .padding(.bottom, 14)
            }
            VStack(spacing: TaxReportLayout.gap) {
                ForEach(pieces, id: \.relief) { piece in
                    TaxReportCard(relief: report.reliefs[piece.relief], rows: piece.rows)
                }
                if last {
                    if let estimate = report.estimate { TaxReportEstimate(estimate: estimate) }
                    Text(tr("仅供整理参考，请以 LHDN 公布为准并保留收据七年。", "For your own records. Check LHDN's rules and keep receipts for seven years.", "Untuk rekod sendiri. Semak peraturan LHDN dan simpan resit selama tujuh tahun."))
                        .font(.system(size: 9)).foregroundStyle(ReportPaper.muted)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 12)
                }
            }
            Spacer(minLength: 0)
            ReportFooter(page: number, count: count)
        }
    }
    static func title(_ year: Int) -> String {
        let text = String(year)
        return tr("\(text) 课税年", LocalizedPhrase("Year of assessment \(text)"), "Tahun taksiran \(text)")
    }
}

private struct TaxReportCard: View {
    let relief: TaxReport.Relief
    let rows: Range<Int>
    private var name: String { rows.lowerBound == 0 ? relief.name : relief.name + " " + tr("（续）", "(continued)", "(sambungan)") }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                ReportTile(symbol: relief.symbol, color: relief.color, size: 28)
                VStack(alignment: .leading, spacing: 5) {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        ReportLine(name).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(ReportPaper.ink)
                        Spacer(minLength: 8)
                        Text(money(relief.claimable)).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(ReportPaper.ink).monospacedDigit()
                        if let limit = relief.limit { Text("/ " + money(limit)).font(.system(size: 9.5)).foregroundStyle(ReportPaper.muted).monospacedDigit() }
                    }
                    ReportBar(share: Double(relief.claimable) / Double(max(1, relief.limit ?? relief.claimable)), color: relief.color)
                }
            }
            .frame(height: 30)
            .padding(.bottom, 10)
            ForEach(relief.rows[rows]) { row in line(row).frame(height: row.height, alignment: .top) }
        }
        .padding(12)
        .background(ReportPaper.card, in: RoundedRectangle(cornerRadius: ReportPaper.corner, style: .continuous))
    }
    private func line(_ row: TaxReport.Row) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(row.day).font(.system(size: 9)).foregroundStyle(ReportPaper.muted).monospacedDigit().lineLimit(1).frame(width: 58, alignment: .leading)
            VStack(alignment: .leading, spacing: 1) {
                ReportLine(row.title).font(.system(size: 10)).foregroundStyle(ReportPaper.ink)
                if !row.details.isEmpty { ReportLine(row.details).font(.system(size: 8.5)).foregroundStyle(ReportPaper.muted) }
            }
            Spacer(minLength: 8)
            Text(money(row.cents)).font(.system(size: 10)).foregroundStyle(ReportPaper.ink).monospacedDigit()
        }
    }
}

private struct TaxReportEstimate: View {
    let estimate: TaxEstimate
    var body: some View {
        ReportCard(title: tr("税务估算", "Tax estimate", "Anggaran cukai"), spacing: 6) {
            ReportListRow(title: tr("收入", "Income", "Pendapatan"), value: money(estimate.income))
            ReportListRow(title: tr("减免合计", "Total reliefs", "Jumlah pelepasan"), value: money(estimate.reliefs))
            ReportListRow(title: tr("应课税收入", "Chargeable income", "Pendapatan bercukai"), value: money(estimate.chargeable))
            ReportListRow(title: tr("应缴税", "Tax payable", "Cukai perlu dibayar"), value: money(estimate.payable))
            ReportListRow(title: tr("已扣 PCB", "PCB paid", "PCB dibayar"), value: money(estimate.pcb))
            Rectangle().fill(ReportPaper.track).frame(height: 0.5)
            ReportListRow(title: estimate.balance > 0 ? tr("还需缴税", "Still to pay", "Perlu dibayar") : tr("预计退税", "Expected refund", "Jangkaan bayaran balik"),
                          value: money(abs(estimate.balance)), strong: true)
        }
    }
}

/// A receipt's page: whose it is, how much and when, with the photo under it.
private struct TaxReceiptPage: View {
    static let photo = CGRect(x: ReportPaper.margin, y: ReportPaper.margin + 58, width: ReportPaper.content,
                              height: ReportPaper.height - ReportPaper.margin * 2 - 58 - 14 - ReportFooter.height)
    let claim: TaxReliefClaim
    let number: Int
    let count: Int
    let readable: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                ReportTile(symbol: TaxRelief.category(claim.category)?.symbol ?? "doc.text", color: taxReliefThemeColor(TaxRelief.theme(of: TaxRelief.category(claim.category)?.parent ?? claim.category)), size: 34)
                VStack(alignment: .leading, spacing: 2) {
                    ReportLine(claim.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(ReportPaper.ink)
                    Text(TaxRelief.name(claim.category) + " · " + claim.date.appFormatted(date: .abbreviated, time: .omitted))
                        .font(.system(size: 9.5)).foregroundStyle(ReportPaper.muted).lineLimit(1).minimumScaleFactor(0.7)
                }
                Spacer(minLength: 12)
                Text(money(claim.cents)).font(.system(size: 13, weight: .semibold)).foregroundStyle(ReportPaper.ink).monospacedDigit()
            }
            .frame(height: 40)
            if !readable {
                Text(tr("这张收据照片读不出来。", "This receipt's photo couldn't be read.", "Foto resit ini tidak dapat dibaca."))
                    .font(.system(size: 10.5)).foregroundStyle(ReportPaper.muted).padding(.top, 18)
            }
            Spacer(minLength: 0)
            ReportFooter(page: number, count: count)
        }
    }
}

/// The year's reliefs as a PDF to keep or hand to an agent: the total, every claim under its relief, the estimate, then
/// one page per receipt.
enum TaxReliefPDF {
    @MainActor static func make(ledger: Ledger, year: Int, estimate: TaxEstimate?, locale: Locale) throws -> URL {
        let url: URL = FileManager.default.temporaryDirectory.appendingPathComponent("YueJi-Tax-Relief-YA" + String(year) + ".pdf")
        let report = TaxReport(ledger: ledger, year: year, estimate: estimate, hasReceipt: TaxReceiptStore.has)
        let title: String = tr("MoneyTrack", "MoneyTrack", "MoneyTrack") + " · " + TaxReportPage.title(year)
        guard let book = ReportBook(url: url, title: title, locale: locale) else {
            throw reviewError("PDF 做不出来，请检查手机空间后再试。", "The PDF couldn't be made. Check the space on your iPhone and try again.", "PDF tidak dapat dibuat. Semak ruang iPhone dan cuba lagi.")
        }
        let tail: CGFloat = TaxReportLayout.note + (report.estimate == nil ? 0 : TaxReportLayout.estimate)
        let pages: [[TaxReportLayout.Piece]] = TaxReportLayout.pages(report.reliefs.map { $0.rows.map(\.height) }, tail: tail)
        let count: Int = pages.count + report.receipts.count
        let made = Date()
        let moon: UIImage? = ReportBook.moon()
        for (index, pieces) in pages.enumerated() {
            book.add(TaxReportPage(report: report, pieces: pieces, number: index + 1, count: count, last: index == pages.count - 1, made: made, moon: moon))
        }
        for (index, claim) in report.receipts.enumerated() {
            let photo: UIImage? = TaxReceiptStore.image(for: claim.id)
            book.add(TaxReceiptPage(claim: claim, number: pages.count + index + 1, count: count, readable: photo != nil), photo: photo, in: TaxReceiptPage.photo)
        }
        book.close()
        return url
    }
}
