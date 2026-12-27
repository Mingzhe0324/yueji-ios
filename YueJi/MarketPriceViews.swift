import SwiftUI
import Charts
import PhotosUI
import VisionKit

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

/// What stands for a PriceCatcher item group in a list.
func marketGroupLook(_ group: String) -> (symbol: String, color: Color) {
    switch group {
    case "BARANGAN SEGAR": return ("leaf.fill", IslandPalette.mint)
    case "BARANGAN KERING": return ("bag.fill", IslandPalette.pumpkin)
    case "BARANGAN BERBUNGKUS": return ("shippingbox.fill", IslandPalette.lagoon)
    case "MINUMAN": return ("cup.and.saucer.fill", IslandPalette.sky)
    case "SUSU DAN BARANGAN BAYI": return ("drop.fill", IslandPalette.lavender)
    case "PRODUK KEBERSIHAN": return ("sparkles", IslandPalette.leaf)
    case "MAKANAN SIAP MASAK": return ("fork.knife", IslandPalette.coral)
    case "BARANGAN KEDAI SERBANEKA": return ("storefront.fill", IslandPalette.berry)
    default: return ("cart.fill", IslandPalette.pebble)
    }
}

/// Loads PriceCatcher data for the chosen area and keeps it for the screens below.
@MainActor final class MarketPriceModel: ObservableObject {
    @Published var items: [MarketItem] = []
    @Published var snapshot: MarketSnapshot?
    @Published var loading = false
    @Published var failed = false
    /// The area the prices on screen belong to, and the latest request: one area's prices never stand in for another's.
    private var loadedArea: String?
    private var request = 0
    func load(state: String?, force: Bool = false) async {
        let area: String = state ?? ""
        request += 1
        let current: Int = request
        if let shown = loadedArea, shown != area {
            snapshot = nil
            loadedArea = nil
        }
        loading = true
        failed = false
        do {
            let list: [MarketItem] = try await MarketPriceStore.shared.items()
            let latest: MarketSnapshot = try await MarketPriceStore.shared.snapshot(state: state, force: force)
            guard current == request else { return }
            items = list
            snapshot = latest
            loadedArea = area
        } catch {
            guard current == request else { return }
            failed = snapshot == nil
        }
        loading = false
    }
}

/// The official price of the linked item next to what the person last paid.
struct MarketComparison: View {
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
                    let day: String = dateLabel(text: quote.carriedFrom ?? snapshot.latestDate)
                    Text(tr("\(quote.shops) 家商店 · \(day)", LocalizedPhrase("\(quote.shops) shops · \(day)"), "\(quote.shops) kedai · \(day)"))
                        .font(.caption).foregroundStyle(.secondary)
                    if quote.carriedFrom != nil {
                        Text(tr("本周还没检查，显示上个月的价格", "Not checked this week yet, so last month's price is shown", "Belum disemak minggu ini, jadi harga bulan lepas ditunjukkan"))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 2)
            } else if market.loading {
                ReadingRow(label: tr("正在读取市场价格…", "Loading market prices…", "Memuatkan harga pasaran…"), size: 56)
            } else if market.failed {
                ActionRow(title: tr("无法读取市场价格，点这里重试", "Couldn't load market prices. Tap to retry.", "Tidak dapat memuatkan harga. Ketik untuk cuba lagi."), symbol: "arrow.clockwise", color: IslandPalette.pumpkin) {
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
        if change > 0.05 { return IslandPalette.pumpkin }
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
struct MarketLinkPicker: View {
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
                        ActionRow(title: tr("无法读取商品列表，点这里重试", "Couldn't load the item list. Tap to retry.", "Tidak dapat memuatkan senarai. Ketik untuk cuba lagi."), symbol: "arrow.clockwise", color: IslandPalette.pumpkin) {
                            Task { await market.load(state: nil, force: true) }
                        }
                    } else {
                        ReadingRow(label: tr("正在读取官方商品…", "Loading official items…", "Memuatkan item rasmi…"), size: 56)
                    }
                }
                if !suggested.isEmpty {
                    Section(tr("可能是", "Likely matches", "Padanan mungkin")) {
                        ForEach(suggested) { item in row(item) }
                    }
                }
                if listed.isEmpty && !market.items.isEmpty { MarketNoMatches() }
                if !listed.isEmpty {
                    Section(tr("全部官方商品", "All official items", "Semua item rasmi")) {
                        ForEach(listed) { item in row(item) }
                    }
                }
            }
            .searchable(text: $search, prompt: tr("搜索（马来文名称，例如 telur、beras）", "Search (Malay names, e.g. telur, beras)", "Cari (nama Melayu, cth. telur, beras)"))
            .yuejiListSurface().yuejiSheetSurface()
            .navigationTitle(tr("选择对比商品", "Choose an item to compare", "Pilih item untuk dibanding"))
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("取消", "Cancel", "Batal"), systemImage: "xmark") { dismiss() } } }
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
            }.rowInk()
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
                    ReadingRow(label: tr("正在读取最新价格…", "Loading the latest prices…", "Memuatkan harga terkini…"), size: 56)
                } else if market.failed {
                    ActionRow(title: tr("无法读取，点这里重试", "Couldn't load. Tap to retry.", "Tidak dapat dimuatkan. Ketik untuk cuba lagi."), symbol: "arrow.clockwise", color: IslandPalette.pumpkin) {
                        Task { await market.load(state: state.isEmpty ? nil : state, force: true) }
                    }
                } else if let snapshot = market.snapshot {
                    let checked: String = snapshot.fetchedAt.formatted(.relative(presentation: .named).locale(Locale(identifier: AppLanguage.localeID)))
                    let day: String = dateLabel(text: snapshot.latestDate)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(tr("价格日期：\(day)", LocalizedPhrase("Prices as of \(day)"), "Harga pada \(day)"))
                        Text(tr("最近检查新价格：\(checked)", LocalizedPhrase("Last checked for new prices \(checked)"), "Kali terakhir disemak untuk harga baharu \(checked)"))
                    }
                    .font(.footnote).foregroundStyle(.secondary)
                }
            } footer: {
                FootNote(tr("来源：KPDN PriceCatcher（data.gov.my）。各商店价格的中位数，和上个月月底比较。", "Source: KPDN PriceCatcher (data.gov.my). The middle price across shops, compared with the end of last month.", "Sumber: KPDN PriceCatcher (data.gov.my). Harga pertengahan merentas kedai, berbanding hujung bulan lepas."))
            }
            if shown.isEmpty && market.snapshot != nil { MarketNoMatches() }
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

/// Nothing in the official list matches the search or the chosen category.
private struct MarketNoMatches: View {
    var body: some View {
        IslandEmptyState(title: tr("没有符合的商品", "No matching items", "Tiada item sepadan"),
                         message: tr("试试马来文名称，例如 telur（鸡蛋）或 beras（米），或换一个类别。", "Try the Malay name, such as telur (eggs) or beras (rice), or another category.", "Cuba nama lain, seperti telur atau beras, atau kategori lain."),
                         mood: .worried)
            .listRowBackground(Color.clear)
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
        let look = marketGroupLook(item.group)
        RecordRow(symbol: look.symbol, color: look.color, title: item.displayName) {
            if let quote { Text(money(quote.cents)) }
        } details: {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(item.unit + " · " + marketGroupTitle(item.group)).font(.footnote).foregroundStyle(.secondary)
                Spacer(minLength: 0)
                if quote?.carriedFrom == nil, let quote, let previous, previous > 0 {
                    let change: Double = MarketPrices.compare(paid: quote.cents, market: previous)
                    Text(PriceTracker.percentText(change)).font(.footnote.weight(.semibold)).monospacedDigit().foregroundStyle(Self.trend(change).color)
                }
            }
            if let checked = quote?.carriedFrom {
                // Last month's price stands in, so there is no change to show.
                let day: String = dateLabel(text: checked)
                Text(tr("检查于 \(day)", LocalizedPhrase("Checked \(day)"), "Disemak \(day)")).font(.footnote).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// An item's price over time; touch and hold to read each purchase.
struct PriceHistoryChart: View {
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
    /// The first day, the last, and the one halfway.
    private var ticks: [Date] {
        let days: [Date] = points.map { $0.date }
        guard let first = days.min(), let last = days.max() else { return [] }
        let long: TimeInterval = last.timeIntervalSince(first)
        return long < 2 * 86_400 ? [first] : [first, first.addingTimeInterval(long / 2), last]
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let point = selected {
                ChartReadout(title: point.shop + " · " + recordDay(point.date), value: money(point.unitCents))
            } else if let latest = points.max(by: { $0.date < $1.date }) {
                ChartReadout(title: latest.shop + " · " + recordDay(latest.date), value: money(latest.unitCents))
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
            .chartXAxis { DayAxisMarks.marks(ticks) }
            .chartXSelection(value: $picked)
            .chartReveal()
            .frame(height: 180)
            .accessibilityLabel(tr("价格走势", "Price history", "Sejarah harga"))
        }
    }
}

struct PricePurchaseRow: View {
    let point: PricePoint
    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(point.shop).lineLimit(1)
                HStack(spacing: 6) {
                    Text(recordDay(point.date))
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
