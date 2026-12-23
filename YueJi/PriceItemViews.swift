import SwiftUI
import Charts
import PhotosUI
import VisionKit

/// Scans a receipt only to follow its prices. Nothing is added to spending, budgets, accounts or friends.
struct PriceScanView: View {
    @Environment(\.locale) private var uiLocale
    @Environment(\.dismiss) private var dismiss
    @Environment(\.yuejiReduceMotion) private var reduceMotion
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
                        ForEach(drafts) { draft in
                            PriceDraftRow(draft: rowBinding(draft, in: $drafts))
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
                    Button(tr("取消", "Cancel", "Batal"), systemImage: "xmark") { reading?.cancel(); dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(tr("保存", "Save", "Simpan"), systemImage: "checkmark") { save() }.disabled(!canSave)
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
        withAnimation(ElegantMotion.allowed(YueJiMotion.rows)) { scanned = true }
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
            withAnimation(ElegantMotion.allowed(YueJiMotion.rows)) {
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
            withAnimation(ElegantMotion.allowed(YueJiMotion.rows)) { scanned = true }
            if found.isEmpty {
                drafts = [PriceDraft(name: "", price: "")]
            } else if reduceMotion || !ElegantMotion.enabled || found.count > 20 {
                drafts = found
            } else {
                // The items appear one by one, as if read off the receipt.
                for draft in found {
                    try? await Task.sleep(for: .milliseconds(70))
                    guard !Task.isCancelled else { return }
                    withAnimation(ElegantMotion.allowed(YueJiMotion.rows)) { drafts.append(draft) }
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
                            withAnimation(ElegantMotion.allowed(YueJiMotion.rows)) { hiddenShops = PriceHidden.removing(name, from: hiddenShops) }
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
                            withAnimation(ElegantMotion.allowed(YueJiMotion.rows)) { hiddenItems = PriceHidden.removing(name, from: hiddenItems) }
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
struct PriceToolLabel: View {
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
