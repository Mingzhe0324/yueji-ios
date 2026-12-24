import SwiftUI
import Charts
import PhotosUI
import VisionKit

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
                                        withAnimation(ElegantMotion.allowed(YueJiMotion.rows)) { seenAlerts = PriceAlerts.adding(alert.id, to: seenAlerts) }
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
        withAnimation(ElegantMotion.allowed(YueJiMotion.rows)) { hiddenItems = PriceHidden.adding(name, to: hiddenItems) }
    }
    /// Takes every receipt from a shop out of the tracker, for a restaurant the rules missed.
    private func stopTracking(_ name: String) {
        FeedbackHaptics.selection()
        withAnimation(ElegantMotion.allowed(YueJiMotion.rows)) {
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
        case .dearer: return IslandPalette.pumpkin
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
                    Text(rise.name + " " + PriceTracker.percentText(rise.change)).foregroundStyle(IslandPalette.pumpkin).lineLimit(1)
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
                        withAnimation(ElegantMotion.allowed(YueJiMotion.standard)) { filter = option }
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
        .yuejiListSurface().underInlineTitle()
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
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("完成", "Done", "Selesai"), systemImage: "xmark") { dismiss() } } }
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
