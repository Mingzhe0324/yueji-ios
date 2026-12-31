import SwiftUI
import UserNotifications
import Vision
import VisionKit

// MARK: - Shared price data

/// Every item seen on a receipt, once or more; worked out once per ledger change and shared by the price screens.
@MainActor enum PriceItemsCache {
    static func all(_ model: LedgerModel) -> [TrackedItem] {
        let shops: String = UserDefaults.standard.string(forKey: PriceHidden.shopsKey) ?? ""
        let items: String = UserDefaults.standard.string(forKey: PriceHidden.itemsKey) ?? ""
        let preview: String = model.isPreview ? "preview" : ""
        // Hiding a shop or item changes the key, so the list is worked out again.
        return DerivedCache.shared.value("prices.all|\(preview)|\(shops)|\(items)", revision: model.ledgerRevision) {
            PriceTracker.items(model.ledger, minimumDays: 1, hidden: PriceHidden.lists(shops: shops, items: items))
        }
    }
}

/// The last official prices saved on this iPhone, by item code. Never goes online.
enum PriceAlertMarket {
    static func prices(state: String) async -> [Int: Int] {
        guard let snapshot = await MarketPriceStore.shared.saved(state: state.isEmpty ? nil : state) else { return [:] }
        var result: [Int: Int] = [:]
        for (code, quote) in snapshot.latest { result[code] = quote.cents }
        return result
    }
}

// MARK: - Price alerts

struct PriceAlertRow: View {
    let alert: PriceAlert
    static var seen: String { tr("知道了", "Seen", "Dilihat") }
    private var symbol: String {
        switch alert.kind {
        case .dearer: return "arrow.up.right"
        case .elsewhere: return "storefront"
        case .market: return "building.columns.fill"
        }
    }
    private var color: Color {
        switch alert.kind {
        case .dearer: return IslandPalette.pumpkin
        case .elsewhere: return IslandPalette.mint
        case .market: return IslandPalette.sky
        }
    }
    private var detail: String {
        let then: String = money(alert.reference)
        let now: String = money(alert.item.latest)
        switch alert.kind {
        case .dearer:
            return tr("从 \(then) 涨到 \(now)", LocalizedPhrase("Up from \(then) to \(now)"), "Naik dari \(then) ke \(now)")
        case .elsewhere:
            let shop: String = alert.shop
            return tr("\(shop) 平均 \(then)，你上次付 \(now)", LocalizedPhrase("\(then) on average at \(shop); you last paid \(now)"), "Purata \(then) di \(shop); anda bayar \(now)")
        case .market:
            return tr("市场价 \(then)，你上次付 \(now)", LocalizedPhrase("Market price \(then); you last paid \(now)"), "Harga pasaran \(then); anda bayar \(now)")
        }
    }
    var body: some View {
        RecordRow(symbol: symbol, color: color, title: alert.item.name) {
            Text(PriceTracker.percentText(alert.change)).foregroundStyle(color)
        } details: {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(detail).font(.footnote).foregroundStyle(IslandTheme.quiet).frame(maxWidth: .infinity, alignment: .leading)
                RowPill(title: Self.seen).rowActionSpot()
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Every price alert, with a pill to mark one seen. Holding it or a swipe also puts the item on the shopping list.
struct PriceAlertsView: View {
    @Environment(\.locale) private var uiLocale
    @EnvironmentObject private var model: LedgerModel
    @AppStorage(PriceAlerts.seenKey) private var seenText = ""
    @AppStorage(MarketPrices.stateKey) private var state = ""
    @State private var market: [Int: Int] = [:]
    var body: some View {
        let _ = uiLocale.identifier
        let alerts: [PriceAlert] = PriceAlerts.make(PriceItemsCache.all(model), market: market, links: MarketPrices.allLinks(), seen: PriceAlerts.parse(seenText))
        List {
            if alerts.isEmpty {
                IslandEmptyState(title: tr("没有价格提醒", "No price alerts", "Tiada amaran harga"),
                                 message: tr("常买的东西变贵，或别家更便宜时，会在这里提醒。", "When something you buy gets dearer, or is cheaper elsewhere, it shows up here.", "Apabila barang yang anda beli menjadi lebih mahal, atau lebih murah di tempat lain, ia dipaparkan di sini."),
                                 mood: .happy)
                    .listRowBackground(Color.clear)
            } else {
                Section {
                    ForEach(alerts) { alert in
                        NavigationLink { PriceItemView(item: alert.item) } label: { PriceAlertRow(alert: alert) }
                            .rowAction { RowPillButton(title: PriceAlertRow.seen) { markSeen(alert.id) } }
                            .contextMenu {
                                Button(tr("加入购物清单", "Add to the shopping list", "Tambah ke senarai beli-belah"), systemImage: "cart.badge.plus") { addToList(alert.item.name) }
                                Button(PriceAlertRow.seen, systemImage: "checkmark") { markSeen(alert.id) }
                            }
                            .swipeActions {
                                Button { markSeen(alert.id) } label: { Label(PriceAlertRow.seen, systemImage: "checkmark") }
                                    .tint(.gray)
                            }
                            .swipeActions(edge: .leading) {
                                Button { addToList(alert.item.name) } label: { Label(tr("加入清单", "Add to list", "Tambah ke senarai"), systemImage: "cart.badge.plus") }
                                    .tint(IslandPalette.mint)
                            }
                    }
                } footer: {
                    Text(tr("只看最近两个月买过的东西。", "Only items bought in the last two months.", "Hanya item yang dibeli dalam dua bulan lepas.")).foregroundStyle(IslandTheme.quiet)
                }
            }
        }
        .yuejiListSurface()
        .navigationTitle(tr("价格提醒", "Price alerts", "Amaran harga"))
        .toolbar {
            if !alerts.isEmpty {
                ToolbarItem(placement: .primaryAction) {
                    Button(tr("全部已看", "Mark all seen", "Tanda semua dilihat")) {
                        var stored: String = seenText
                        for alert in alerts { stored = PriceAlerts.adding(alert.id, to: stored) }
                        withAnimation(ElegantMotion.allowed(YueJiMotion.rows)) { seenText = stored }
                    }
                }
            }
        }
        .task(id: state) { market = await PriceAlertMarket.prices(state: state) }
    }
    private func markSeen(_ id: String) {
        withAnimation(ElegantMotion.allowed(YueJiMotion.rows)) { seenText = PriceAlerts.adding(id, to: seenText) }
    }
    private func addToList(_ name: String) {
        model.change { try $0.addShoppingItem(name) }
        model.showSaved(message: tr("已加入购物清单", "Added to the shopping list", "Ditambah ke senarai beli-belah"))
    }
}

// MARK: - Shopping list

/// What to buy, grouped by the shop where each thing was cheapest before.
struct ShoppingListView: View {
    @Environment(\.locale) private var uiLocale
    @EnvironmentObject private var model: LedgerModel
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @State private var draft = ""
    @FocusState private var typing: Bool
    var body: some View {
        let _ = uiLocale.identifier
        let items: [TrackedItem] = PriceItemsCache.all(model)
        let list: [ShoppingItem] = model.ledger.shoppingList
        let plan = ShoppingPlan(list, items: items)
        let offered: [TrackedItem] = suggestions(items, list: list)
        let needs = NearbyDeals.needs(list: list, items: items, links: MarketPrices.allLinks())
        List {
            Section {
                HStack(spacing: 10) {
                    Image(systemName: "plus.circle.fill").font(.title3).foregroundStyle(IslandPalette.mint).accessibilityHidden(true)
                    TextField(tr("加一样东西", "Add an item", "Tambah item"), text: $draft)
                        .focused($typing)
                        .autocorrectionDisabled()
                        .submitLabel(.done)
                        .onSubmit { add(draft) }
                        .accessibilityIdentifier("shopping.add")
                }
                ForEach(offered) { item in
                    Button { add(item.name) } label: {
                        HStack {
                            Image(systemName: "plus").font(.caption.weight(.bold)).foregroundStyle(IslandTheme.quiet).accessibilityHidden(true)
                            Text(item.name).foregroundStyle(.primary).lineLimit(1)
                            Spacer()
                            Text(money(item.shopPrices.first?.cents ?? item.latest)).font(.caption).monospacedDigit().foregroundStyle(IslandTheme.quiet)
                        }.rowInk()
                    }
                }
            } footer: {
                Text(tr("买过的东西会显示在哪家最便宜。", "Things you've bought before show the shop where they were cheapest.", "Barang yang pernah dibeli menunjukkan kedai yang paling murah.")).foregroundStyle(IslandTheme.quiet)
            }
            if list.isEmpty {
                IslandEmptyState(title: tr("清单是空的", "Your list is empty", "Senarai anda kosong"),
                                 message: tr("把要买的东西加进来，买完打勾。", "Add what you need and tick it off as you shop.", "Tambah apa yang perlu dan tandakan semasa membeli."),
                                 mood: .sleepy)
                    .listRowBackground(Color.clear)
            }
            if plan.remaining > 0 {
                Section {
                    ShoppingTotalCard(plan: plan).pageRow(top: 12, bottom: 12)
                }.listSectionSpacing(8)
            }
            if !needs.names.isEmpty {
                NearbyBasketSection(names: needs.names, linked: needs.linked, paid: needs.paid)
            }
            ForEach(plan.stops) { stop in
                Section {
                    ForEach(stop.lines) { line in
                        ShoppingLineRow(item: line.item, line: line) { toggle(line.item) }
                            .swipeActions { deleteButton(line.item.id) }
                            .contextMenu { deleteButton(line.item.id) }
                    }
                } header: {
                    HStack {
                        Label(stop.shop, systemImage: "storefront").labelStyle(.tight).foregroundStyle(IslandTheme.quiet)
                        Spacer()
                        Text(money(stop.total)).foregroundStyle(IslandTheme.quiet).monospacedDigit()
                    }
                }
            }
            if !plan.unpriced.isEmpty {
                Section {
                    ForEach(plan.unpriced) { line in
                        ShoppingLineRow(item: line.item, line: line) { toggle(line.item) }
                            .swipeActions { deleteButton(line.item.id) }
                            .contextMenu { deleteButton(line.item.id) }
                    }
                } header: {
                    Text(tr("还没有价格", "No price yet", "Belum ada harga")).foregroundStyle(IslandTheme.quiet)
                }
            }
            if !plan.done.isEmpty {
                Section {
                    ForEach(plan.done) { item in
                        ShoppingLineRow(item: item) { toggle(item) }
                            .swipeActions { deleteButton(item.id) }
                            .contextMenu { deleteButton(item.id) }
                    }
                } header: {
                    HStack {
                        Text(tr("已买（\(plan.done.count)）", LocalizedPhrase("Bought (\(plan.done.count))"), "Dibeli (\(plan.done.count))")).foregroundStyle(IslandTheme.quiet)
                        Spacer()
                        Button(tr("清除", "Clear", "Kosongkan")) { model.change { $0.clearDoneShopping() } }
                            .font(.subheadline)
                    }
                }
            }
        }
        .yuejiListSurface()
        .navigationTitle(tr("购物清单", "Shopping list", "Senarai beli-belah"))
        .animation(reduceMotion ? nil : YueJiMotion.rows, value: list)
    }
    private func suggestions(_ items: [TrackedItem], list: [ShoppingItem]) -> [TrackedItem] {
        var waiting = Set<String>()
        for entry in list where !entry.done { waiting.insert(entry.key) }
        let words: String = draft.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        var found: [TrackedItem] = []
        if words.isEmpty {
            // While the field is focused, offer what's bought most often.
            guard typing else { return [] }
            for item in items where item.points.count >= 2 && !waiting.contains(item.key) { found.append(item) }
            found.sort { (a: TrackedItem, b: TrackedItem) -> Bool in
                if a.points.count != b.points.count { return a.points.count > b.points.count }
                return a.key < b.key
            }
        } else {
            for item in items where !waiting.contains(item.key) && item.name.lowercased().contains(words) { found.append(item) }
            found.sort { (a: TrackedItem, b: TrackedItem) -> Bool in
                if a.lastDate != b.lastDate { return a.lastDate > b.lastDate }
                return a.key < b.key
            }
        }
        return Array(found.prefix(4))
    }
    private func add(_ name: String) {
        let text: String = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        model.change { try $0.addShoppingItem(text) }
        draft = ""
        typing = true
    }
    private func toggle(_ item: ShoppingItem) {
        let id: String = item.id
        let done: Bool = !item.done
        tell(bought: done)
        model.change { $0.setShoppingItem(id, done: done) }
    }
    /// Each thing in the basket sounds a note higher than the one before, and the last one completes the list.
    private func tell(bought: Bool) {
        let all: Int = model.ledger.shoppingList.count
        let inBasket: Int = model.ledger.shoppingList.filter(\.done).count + (bought ? 1 : -1)
        if bought && inBasket == all && all > 2 { Feedback.play(.reached) } else { Feedback.slide(inBasket, of: all) }
    }
    private func deleteButton(_ id: String) -> some View {
        Button(role: .destructive) {
            let target: String = id
            model.change { $0.deleteShoppingItem(target) }
        } label: { Label(tr("删除", "Delete", "Padam"), systemImage: "trash") }
    }
}

/// The estimated total and the saving from buying each thing where it's cheapest.
private struct ShoppingTotalCard: View {
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    let plan: ShoppingPlan
    private var itemsLine: String {
        let count: Int = plan.remaining
        let shops: Int = plan.stops.count
        let unpriced: Int = plan.unpriced.count
        var line: String = tr("\(count) 样东西，\(shops) 家店", LocalizedPhrase("\(count) items at \(shops) shops"), "\(count) item di \(shops) kedai")
        if unpriced > 0 {
            line += tr("；\(unpriced) 样还没有价格", LocalizedPhrase("; \(unpriced) without a price yet"), "; \(unpriced) belum ada harga")
        }
        return line
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            PageHeadline(title: tr("预计花费", "Estimated cost", "Anggaran kos"), cents: plan.total) {
                Text(itemsLine).font(.footnote).foregroundStyle(IslandTheme.quiet).fixedSize(horizontal: false, vertical: true)
            }
            if plan.saving > 0 {
                let saving: String = money(plan.saving)
                Label(tr("比第二便宜的店省约 \(saving)", LocalizedPhrase("Saves about \(saving) against the next cheapest shops"), "Jimat kira-kira \(saving) berbanding kedai kedua termurah"),
                      systemImage: "leaf.fill").labelStyle(.tight)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(IslandPalette.mint)
            }
        }
        .padding(.vertical, 4)
        .animation(reduceMotion ? nil : YueJiMotion.content, value: plan.total)
    }
}

struct ShoppingLineRow: View {
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    let item: ShoppingItem
    var line: ShoppingLine? = nil
    let toggle: () -> Void
    private var detail: String? {
        guard let line else { return nil }
        var parts: [String] = []
        if let match = line.match, match.key != item.key { parts.append(match.name) }
        if let next = line.next, line.saving > 0 {
            let shop: String = next.shop
            let price: String = money(next.cents)
            parts.append(tr("\(shop) 要 \(price)", LocalizedPhrase("\(price) at \(shop)"), "\(price) di \(shop)"))
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 12) {
                Image(systemName: item.done ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(item.done ? IslandPalette.mint : IslandTheme.quiet)
                    .contentTransition(reduceMotion ? .opacity : .symbolEffect(.replace))
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.name)
                        .foregroundStyle(item.done ? IslandTheme.quiet : Color.primary)
                        .strikethrough(item.done)
                    if let detail { Text(detail).font(.caption).foregroundStyle(IslandTheme.quiet).lineLimit(2) }
                }
                Spacer(minLength: 8)
                if let best = line?.best {
                    Text(money(best.cents)).font(.subheadline).monospacedDigit().foregroundStyle(IslandTheme.quiet)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(item.done ? .isSelected : [])
    }
}

// MARK: - Shop prices nearby (KPDN PriceCatcher)

/// Each checked shop's latest official prices in the chosen district.
@MainActor final class NearbyPricesModel: ObservableObject {
    @Published var snapshot: MarketShopSnapshot?
    @Published var loading = false
    @Published var failed = false
    /// The latest request: a slow answer for a district picked before never replaces the one picked now.
    private var request = 0
    func load(state: String, district: String, force: Bool = false) async {
        request += 1
        let current: Int = request
        guard !state.isEmpty, !district.isEmpty else { snapshot = nil; loading = false; failed = false; return }
        if snapshot?.state != state || snapshot?.district != district {
            let saved: MarketShopSnapshot? = await MarketPriceStore.shared.savedNearby(state: state, district: district)
            guard current == request else { return }
            snapshot = saved
        }
        loading = true
        failed = false
        do {
            let fresh: MarketShopSnapshot = try await MarketPriceStore.shared.nearby(state: state, district: district, force: force)
            guard current == request else { return }
            snapshot = fresh
        } catch {
            guard current == request else { return }
            failed = snapshot == nil
        }
        loading = false
    }
}

/// The state and district whose shops are compared. Changing the state clears the district.
struct MarketAreaPicker: View {
    var showsState = true
    @AppStorage(MarketPrices.stateKey) private var state = ""
    @AppStorage(MarketPrices.districtKey) private var district = ""
    @State private var shops: [MarketShop] = []
    var body: some View {
        if showsState {
            Picker(tr("州属", "State", "Negeri"), selection: $state) {
                Text(tr("选择", "Choose", "Pilih")).tag("")
                ForEach(MarketPrices.states, id: \.self) { name in Text(name).tag(name) }
            }
            .onChange(of: state) { _, _ in district = "" }
        }
        if !state.isEmpty {
            let names: [String] = MarketPrices.districts(in: state, shops: shops)
            Picker(tr("地区", "District", "Daerah"), selection: $district) {
                Text(tr("选择", "Choose", "Pilih")).tag("")
                ForEach(names, id: \.self) { name in Text(name).tag(name) }
            }
            .task { if shops.isEmpty { shops = (try? await MarketPriceStore.shared.shops()) ?? [] } }
        }
    }
}

/// One shop's official price for an item, and how much less it is than what was last paid.
private struct ShopQuoteRow: View {
    let shop: MarketShop
    let quote: ShopQuote
    let paid: Int?
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(shop.name.capitalized(with: Locale(identifier: "ms_MY"))).lineLimit(2)
                Text(Self.detail(shop, quote)).font(.caption).foregroundStyle(IslandTheme.quiet).lineLimit(2)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                Text(money(quote.cents)).font(.subheadline.weight(.semibold)).monospacedDigit()
                if let paid, paid > quote.cents {
                    let saving: String = money(paid - quote.cents)
                    Text(tr("便宜 \(saving)", LocalizedPhrase("\(saving) less"), "\(saving) kurang"))
                        .font(.caption.weight(.semibold)).foregroundStyle(IslandPalette.mint)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
    static func detail(_ shop: MarketShop, _ quote: ShopQuote) -> String {
        var parts: [String] = []
        if !shop.type.isEmpty { parts.append(shop.type.capitalized(with: Locale(identifier: "ms_MY"))) }
        parts.append(quote.date)
        return parts.joined(separator: " · ")
    }
}

/// The cheapest checked shops in the chosen district for one official item.
struct NearbyShopsList: View {
    let code: Int
    let paid: Int?
    @AppStorage(MarketPrices.stateKey) private var state = ""
    @AppStorage(MarketPrices.districtKey) private var district = ""
    @StateObject private var nearby = NearbyPricesModel()
    var body: some View {
        Group {
            if state.isEmpty || district.isEmpty {
                MarketAreaPicker()
                Text(tr("选择你的地区，看看附近哪家最便宜。", "Choose your area to see which shops nearby are cheapest.", "Pilih kawasan anda untuk melihat kedai berdekatan yang paling murah."))
                    .font(.caption).foregroundStyle(IslandTheme.quiet)
            } else if let snapshot = nearby.snapshot, snapshot.district == district {
                let quotes: [ShopQuote] = snapshot.cheapest(code)
                if quotes.isEmpty {
                    Text(tr("这个地区最近没有这项的价格", "No recent price for this item in this district", "Tiada harga terkini untuk item ini di daerah ini")).foregroundStyle(IslandTheme.quiet)
                }
                ForEach(quotes) { quote in
                    if let shop = snapshot.shops[quote.shop] { ShopQuoteRow(shop: shop, quote: quote, paid: paid) }
                }
            } else if nearby.failed {
                Button(tr("无法读取商店价格，点这里重试", "Couldn't load shop prices. Tap to retry.", "Tidak dapat memuatkan harga kedai. Ketik untuk cuba lagi.")) {
                    Task { await nearby.load(state: state, district: district, force: true) }
                }
            } else {
                ReadingRow(label: tr("正在读取附近商店的价格…", "Loading prices at shops nearby…", "Memuatkan harga kedai berdekatan…"), size: 56)
            }
        }
        .task(id: state + "|" + district) { await nearby.load(state: state, district: district) }
    }
}

/// A likely official match for a receipt item, linked with one tap, then the full list to choose from.
struct MarketLinkRows: View {
    let itemName: String
    let choose: (Int) -> Void
    let browse: () -> Void
    @State private var match: MarketItem?
    var body: some View {
        if let match {
            Button { choose(match.code) } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(tr("看起来是：\(match.displayName)", LocalizedPhrase("Looks like: \(match.displayName)"), "Nampaknya: \(match.displayName)"))
                    Text(tr("点一下用它比较", "Tap to compare with it", "Ketik untuk membanding dengannya")).font(.caption).foregroundStyle(IslandTheme.quiet)
                }.rowInk()
            }
            .accessibilityIdentifier("prices.item.suggestedMatch")
        }
        Button(action: browse) {
            Label(tr("和官方市场价格比较", "Compare with the official market price", "Banding dengan harga pasaran rasmi"), systemImage: "building.columns")
        }
        .task(id: itemName) {
            let items: [MarketItem] = (try? await MarketPriceStore.shared.items()) ?? []
            match = MarketPrices.bestMatch(for: itemName, in: items)
        }
    }
}

/// The checked shops nearby that have most of the list for the least, from official prices.
struct NearbyBasketSection: View {
    /// What's still to buy.
    let names: [String]
    /// Official items already linked to a tracked item, by list name.
    let linked: [String: Int]
    /// The last price paid for each linked name, to show what's cheaper nearby.
    var paid: [String: Int] = [:]
    @EnvironmentObject private var model: LedgerModel
    @AppStorage(MarketPrices.stateKey) private var state = ""
    @AppStorage(MarketPrices.districtKey) private var district = ""
    @AppStorage(NearbyDeals.enabledKey) private var weeklyAlert = true
    @StateObject private var nearby = NearbyPricesModel()
    @State private var items: [MarketItem] = []
    var body: some View {
        let codes: [Int] = Self.codes(names, linked: linked, items: items)
        let wanted: Int = Set(codes).count
        let deals: [NearbyDeal] = currentDeals
        if !deals.isEmpty {
            Section {
                ForEach(deals) { deal in NearbyDealRow(deal: deal) }
            } header: {
                Text(tr("附近更便宜", "Cheaper nearby", "Lebih murah berdekatan")).foregroundStyle(IslandTheme.quiet)
            } footer: {
                Text(tr("和你上次付的价格比较，没买过的就和本地区的一般价格比较；至少便宜 RM0.50 和 10%。", "Compared with what you last paid, or with your district's usual price for things you haven't bought. At least RM0.50 and 10% less.", "Dibandingkan dengan harga terakhir yang anda bayar, atau harga biasa daerah anda bagi barang yang belum dibeli. Sekurang-kurangnya RM0.50 dan 10% kurang.")).foregroundStyle(IslandTheme.quiet)
            }
        }
        Section {
            Group {
                if state.isEmpty || district.isEmpty {
                    MarketAreaPicker()
                } else if let snapshot = nearby.snapshot, snapshot.district == district {
                    let baskets: [ShopBasket] = snapshot.baskets(for: codes)
                    if baskets.isEmpty {
                        Text(tr("这些东西暂时没有官方价格可比", "None of these have an official price to compare yet", "Belum ada harga rasmi untuk dibandingkan bagi barang ini")).foregroundStyle(IslandTheme.quiet)
                    }
                    ForEach(baskets) { basket in NearbyBasketRow(basket: basket, wanted: wanted) }
                } else if nearby.failed {
                    Button(tr("无法读取商店价格，点这里重试", "Couldn't load shop prices. Tap to retry.", "Tidak dapat memuatkan harga kedai. Ketik untuk cuba lagi.")) {
                        Task { await nearby.load(state: state, district: district, force: true) }
                    }
                } else {
                    ReadingRow(label: tr("正在读取附近商店的价格…", "Loading prices at shops nearby…", "Memuatkan harga kedai berdekatan…"), size: 56)
                }
            }
            .task(id: state + "|" + district) { await nearby.load(state: state, district: district) }
            .task { if items.isEmpty { items = (try? await MarketPriceStore.shared.items()) ?? [] } }
            if !state.isEmpty && !district.isEmpty {
                Toggle(tr("每周六提醒我哪些东西附近更便宜", "Tell me each Saturday what's cheaper nearby", "Beritahu saya setiap Sabtu apa yang lebih murah berdekatan"), isOn: $weeklyAlert)
                    .onChange(of: weeklyAlert) { _, on in
                        let ledger: Ledger = model.ledger
                        Task {
                            if on { _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) }
                            await NearbyDeals.sync(ledger)
                        }
                    }
                    .accessibilityIdentifier("shopping.weeklyAlert")
            }
        } header: {
            Text(tr("附近最便宜的商店", "Cheapest shop nearby", "Kedai termurah berdekatan")).foregroundStyle(IslandTheme.quiet)
        } footer: {
            Text(tr("清单里有 \(wanted) 样能和 KPDN PriceCatcher 的官方价格对上，按名称自动配对。", LocalizedPhrase("\(wanted) things on your list match KPDN PriceCatcher's official prices, matched by name."), "\(wanted) barang dalam senarai sepadan dengan harga rasmi KPDN PriceCatcher, dipadankan mengikut nama.")).foregroundStyle(IslandTheme.quiet)
        }
    }
    /// This week's clear savings on the list in the chosen district.
    private var currentDeals: [NearbyDeal] {
        guard let snapshot = nearby.snapshot, snapshot.district == district, !items.isEmpty else { return [] }
        return NearbyDeals.find(names: names, linked: linked, paid: paid, market: items, snapshot: snapshot)
    }
    /// The official item for each name: the one linked on its price page, or a clear match by name.
    static func codes(_ names: [String], linked: [String: Int], items: [MarketItem]) -> [Int] {
        var result: [Int] = []
        for name in names {
            if let code = linked[name] {
                result.append(code)
            } else if let match = MarketPrices.bestMatch(for: name, in: items) {
                result.append(match.code)
            }
        }
        return result
    }
}

private struct NearbyBasketRow: View {
    let basket: ShopBasket
    let wanted: Int
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: "storefront").foregroundStyle(IslandPalette.mint).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(basket.shop.name.capitalized(with: Locale(identifier: "ms_MY"))).lineLimit(2)
                Text(tr("有 \(basket.found) / \(wanted) 样", LocalizedPhrase("Has \(basket.found) of \(wanted) things"), "Ada \(basket.found) daripada \(wanted) barang"))
                    .font(.caption).foregroundStyle(IslandTheme.quiet)
            }
            Spacer(minLength: 8)
            Text(money(basket.total)).font(.subheadline.weight(.semibold)).monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Shared prices (Open Prices)

/// One price a shopper shared on Open Prices, and how much less it is than what was last paid.
struct OpenPriceRow: View {
    let price: OpenPrice
    var paid: Int? = nil
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(price.name).lineLimit(2)
                Text(Self.detail(price)).font(.caption).foregroundStyle(IslandTheme.quiet).lineLimit(2)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                Text(money(price.cents)).font(.subheadline.weight(.semibold)).monospacedDigit()
                if let paid, paid > price.cents {
                    let saving: String = money(paid - price.cents)
                    Text(tr("便宜 \(saving)", LocalizedPhrase("\(saving) less"), "\(saving) kurang"))
                        .font(.caption.weight(.semibold)).foregroundStyle(IslandPalette.mint)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
    static func detail(_ price: OpenPrice) -> String {
        var parts: [String] = []
        if !price.shop.isEmpty { parts.append(price.shop) }
        if !price.city.isEmpty { parts.append(price.city) }
        if !price.date.isEmpty { parts.append(price.date) }
        if price.discounted { parts.append(tr("促销", "Promo", "Promosi")) }
        return parts.joined(separator: " · ")
    }
}

/// Every price in ringgit that shoppers have shared on Open Prices, newest first.
struct OpenPricesView: View {
    static var attribution: String {
        tr("来自 Open Prices（Open Food Facts 的开放数据库，ODbL）。", "From Open Prices, Open Food Facts' open database (ODbL).", "Daripada Open Prices, pangkalan data terbuka Open Food Facts (ODbL).")
    }
    @State private var prices: [OpenPrice] = []
    @State private var loading = true
    @State private var failed = false
    @State private var search = ""
    var body: some View {
        let query: String = search.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let shown: [OpenPrice] = Self.filter(prices, query: query)
        List {
            Section {
                if prices.isEmpty && loading {
                    ReadingRow(label: tr("正在读取分享的价格…", "Loading shared prices…", "Memuatkan harga dikongsi…"), size: 56)
                } else if prices.isEmpty && failed {
                    Button(tr("无法读取，点这里重试", "Couldn't load. Tap to retry.", "Tidak dapat dimuatkan. Ketik untuk cuba lagi.")) {
                        Task { await load(force: true) }
                    }
                } else if shown.isEmpty {
                    Text(tr("没有符合的价格", "No shared prices match", "Tiada harga dikongsi yang sepadan")).foregroundStyle(IslandTheme.quiet)
                }
                ForEach(shown) { price in OpenPriceRow(price: price) }
            } header: {
                Text(tr("马来西亚（\(shown.count)）", LocalizedPhrase("Malaysia (\(shown.count))"), "Malaysia (\(shown.count))")).foregroundStyle(IslandTheme.quiet)
            } footer: {
                Text(Self.attribution + " " + tr("还不多：价格由购物者自愿分享。你的物价追踪也会配对这里的价格。", "Still few: shoppers share them by choice. Your price tracker matches them with your items too.", "Masih sedikit: pembeli berkongsi secara sukarela. Penjejak harga anda turut memadankannya dengan item anda.")).foregroundStyle(IslandTheme.quiet)
            }
        }
        .searchable(text: $search, prompt: tr("搜索商品或商店", "Search items or shops", "Cari item atau kedai"))
        .yuejiListSurface()
        .navigationTitle(tr("分享的价格", "Shared prices", "Harga dikongsi"))
        .task { await load(force: false) }
        .refreshable { await load(force: true) }
    }
    private func load(force: Bool) async {
        if prices.isEmpty { prices = await OpenPricesStore.shared.saved() }
        loading = true
        failed = false
        do {
            prices = try await OpenPricesStore.shared.prices(force: force)
        } catch {
            failed = true
        }
        loading = false
    }
    static func filter(_ prices: [OpenPrice], query: String) -> [OpenPrice] {
        guard !query.isEmpty else { return prices }
        var result: [OpenPrice] = []
        for price in prices where price.name.lowercased().contains(query) || price.shop.lowercased().contains(query) || price.city.lowercased().contains(query) {
            result.append(price)
        }
        return result
    }
}

// MARK: - Cheaper nearby

/// Something on the list that's clearly cheaper at a checked shop nearby, and by how much.
private struct NearbyDealRow: View {
    let deal: NearbyDeal
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: "tag.fill").foregroundStyle(IslandPalette.mint).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(deal.name).lineLimit(2)
                Text(deal.shop.name.capitalized(with: Locale(identifier: "ms_MY")) + " · " + deal.quote.date)
                    .font(.caption).foregroundStyle(IslandTheme.quiet).lineLimit(2)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                Text(money(deal.quote.cents)).font(.subheadline.weight(.semibold)).monospacedDigit()
                Text(Self.saving(deal)).font(.caption.weight(.semibold)).foregroundStyle(IslandPalette.mint)
                    .multilineTextAlignment(.trailing)
            }
        }
        .accessibilityElement(children: .combine)
    }
    static func saving(_ deal: NearbyDeal) -> String {
        let amount: String = money(deal.saving)
        if deal.fromPaid { return tr("比你上次便宜 \(amount)", LocalizedPhrase("\(amount) less than you paid"), "\(amount) kurang daripada bayaran anda") }
        return tr("比一般价便宜 \(amount)", LocalizedPhrase("\(amount) below the usual price"), "\(amount) bawah harga biasa")
    }
}

// MARK: - Barcode lookup

/// Reads one product barcode (EAN-13 or EAN-8, as on shop shelves) with the camera and hands back its digits.
struct BarcodeCamera: UIViewControllerRepresentable {
    let found: (String) -> Void
    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(recognizedDataTypes: [.barcode(symbologies: [.ean13, .ean8])], qualityLevel: .balanced,
                                                recognizesMultipleItems: false, isHighFrameRateTrackingEnabled: false, isHighlightingEnabled: true)
        scanner.delegate = context.coordinator
        return scanner
    }
    func updateUIViewController(_ scanner: DataScannerViewController, context: Context) {
        if !scanner.isScanning { try? scanner.startScanning() }
    }
    func makeCoordinator() -> Coordinator { Coordinator(found: found) }
    @MainActor final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let found: (String) -> Void
        private var done = false
        init(found: @escaping (String) -> Void) { self.found = found }
        func dataScanner(_ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]) {
            guard !done else { return }
            for item in addedItems {
                // Only a real product code: a misread with a wrong check digit waits for a clean read.
                if case .barcode(let code) = item, let text = code.payloadStringValue, ProductBarcode.normalized(text) != nil {
                    done = true
                    dataScanner.stopScanning()
                    found(text)
                    return
                }
            }
        }
    }
}

/// The camera full screen with a hint and a way out.
private struct BarcodeCameraSheet: View {
    let found: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            BarcodeCamera(found: found)
                .ignoresSafeArea()
                .overlay(alignment: .bottom) {
                    Text(tr("把商品条码放在画面中间", "Hold the product's barcode in the middle", "Letakkan kod bar produk di tengah"))
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 16).padding(.vertical, 10)
                        .background(.regularMaterial, in: Capsule())
                        .padding(.bottom, 32)
                }
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(tr("取消", "Cancel", "Batal"), systemImage: "xmark") { dismiss() }
                    }
                }
        }
    }
}

/// One product by its barcode: what you paid for it, what other shoppers paid for exactly this barcode, the official
/// price nearby, and a quick way to keep the price on the shelf or put it on the shopping list.
struct BarcodeLookupView: View {
    @Environment(\.locale) private var uiLocale
    @EnvironmentObject private var model: LedgerModel
    @AppStorage("prices.barcodeShop.v1") private var shop = ""
    @State private var code: String?
    @State private var typed = ""
    @State private var scanning = false
    @State private var product: ScannedProduct?
    @State private var fromOpenFoodFacts = false
    @State private var looking = false
    @State private var unknown = false
    @State private var failed = false
    @State private var naming = ""
    @State private var shared: [OpenPrice] = []
    @State private var sharedLoaded = false
    @State private var market: MarketItem?
    @State private var priceText = ""
    @State private var error: String?
    @FocusState private var typing: Bool
    var body: some View {
        let _ = uiLocale.identifier
        let items: [TrackedItem] = PriceItemsCache.all(model)
        List {
            if let code {
                productSection(code)
                if let product {
                    let tracked: TrackedItem? = Self.tracked(for: product, in: items)
                    if let tracked {
                        Section {
                            NavigationLink { PriceItemView(item: tracked) } label: { PriceItemRow(item: tracked) }
                        } header: {
                            Text(tr("你买过的价格", "What you paid", "Harga yang anda bayar")).foregroundStyle(IslandTheme.quiet)
                        }
                    }
                    sharedSection(paid: tracked?.latest)
                    if let market {
                        Section {
                            NearbyShopsList(code: market.code, paid: nil)
                        } header: {
                            Text(tr("附近的官方价格", "Official prices nearby", "Harga rasmi berdekatan")).foregroundStyle(IslandTheme.quiet)
                        } footer: {
                            let name: String = market.displayName
                            Text(tr("按名称最接近的官方项目：\(name)。大小或牌子可能不同。", LocalizedPhrase("The closest official item by name: \(name). Its size or brand may differ."), "Item rasmi paling hampir mengikut nama: \(name). Saiz atau jenamanya mungkin berbeza.")).foregroundStyle(IslandTheme.quiet)
                        }
                    }
                    recordSection(product, tracked: tracked)
                }
            } else {
                Section {
                    Button { scanning = true } label: {
                        Label(tr("用相机扫描条码", "Scan with the camera", "Imbas dengan kamera"), systemImage: "barcode.viewfinder")
                    }
                    .disabled(!DataScannerViewController.isSupported)
                    .accessibilityIdentifier("prices.barcode.camera")
                    HStack(spacing: 12) {
                        TextField(tr("或输入条码下面的数字", "Or type the numbers under it", "Atau taip nombor di bawahnya"), text: $typed)
                            .keyboardType(.numberPad)
                            .focused($typing)
                            .accessibilityIdentifier("prices.barcode.number")
                        Button(tr("查找", "Look up", "Cari")) { look(typed) }
                            .buttonStyle(.borderless)
                            .disabled(typed.filter(\.isNumber).count < 8)
                    }
                } footer: {
                    Text(tr("准确找到同一件商品：你买过的、别人付的和附近的官方价格。只会传送条码号码。", "Finds exactly the same product: what you paid, what others paid and official prices nearby. Only the barcode number is sent.", "Mencari produk yang sama dengan tepat: harga anda, harga orang lain dan harga rasmi berdekatan. Hanya nombor kod bar dihantar.")).foregroundStyle(IslandTheme.quiet)
                }
                if let error {
                    Section { Text(error).foregroundStyle(IslandPalette.coral) }
                }
            }
        }
        .yuejiListSurface().numberPadBar()
        .navigationTitle(tr("扫描条码", "Scan a barcode", "Imbas kod bar"))
        .toolbar {
            if code != nil {
                ToolbarItem(placement: .primaryAction) {
                    Button(tr("再扫一个", "Scan another", "Imbas lagi"), systemImage: "barcode.viewfinder") {
                        reset()
                        if DataScannerViewController.isSupported { scanning = true }
                    }
                }
            }
        }
        .fullScreenCover(isPresented: $scanning) {
            BarcodeCameraSheet { text in
                scanning = false
                look(text)
            }
        }
        .task(id: code) { await load() }
    }

    @ViewBuilder private func productSection(_ code: String) -> some View {
        Section {
            if looking {
                ReadingRow(label: tr("正在查找商品…", "Looking up the product…", "Mencari produk…"), size: 56)
            } else if let product {
                VStack(alignment: .leading, spacing: 4) {
                    Text(product.title).font(.headline).fixedSize(horizontal: false, vertical: true)
                    Text(code).font(.caption.monospacedDigit()).foregroundStyle(IslandTheme.quiet)
                }
                .padding(.vertical, 2)
                .accessibilityElement(children: .combine)
            } else if unknown || failed {
                Text(failed
                     ? tr("暂时连不上 Open Food Facts。你可以先自己命名。", "Couldn't reach Open Food Facts just now. You can name it yourself.", "Tidak dapat menghubungi Open Food Facts sekarang. Anda boleh menamakannya sendiri.")
                     : tr("Open Food Facts 还没有这个条码。它是什么？", "This barcode isn't on Open Food Facts yet. What is it?", "Kod bar ini belum ada di Open Food Facts. Apakah ia?"))
                    .foregroundStyle(IslandTheme.quiet)
                HStack(spacing: 12) {
                    TextField(tr("商品名称，例如 Milo 1kg", "Product name, e.g. Milo 1kg", "Nama produk, cth. Milo 1kg"), text: $naming)
                        .accessibilityIdentifier("prices.barcode.name")
                    Button(tr("保存", "Save", "Simpan")) { nameIt(code) }
                        .buttonStyle(.borderless)
                        .disabled(naming.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                Text(code).font(.caption.monospacedDigit()).foregroundStyle(IslandTheme.quiet)
            }
        } header: {
            Text(tr("商品", "Product", "Produk")).foregroundStyle(IslandTheme.quiet)
        } footer: {
            if product != nil && fromOpenFoodFacts {
                Text(tr("商品资料来自 Open Food Facts（ODbL）。", "Product details from Open Food Facts (ODbL).", "Butiran produk daripada Open Food Facts (ODbL).")).foregroundStyle(IslandTheme.quiet)
            }
        }
    }

    @ViewBuilder private func sharedSection(paid: Int?) -> some View {
        Section {
            if !sharedLoaded {
                ReadingRow(label: tr("正在读取分享的价格…", "Loading shared prices…", "Memuatkan harga dikongsi…"), size: 56)
            } else if shared.isEmpty {
                Text(tr("在马来西亚还没有人分享这个条码的价格。", "No one in Malaysia has shared a price for this barcode yet.", "Belum ada sesiapa di Malaysia berkongsi harga untuk kod bar ini."))
                    .foregroundStyle(IslandTheme.quiet)
            } else {
                ForEach(shared) { price in OpenPriceRow(price: price, paid: paid) }
            }
        } header: {
            Text(tr("其他人分享的这件商品", "Shared for this barcode", "Dikongsi untuk kod bar ini")).foregroundStyle(IslandTheme.quiet)
        } footer: {
            if !shared.isEmpty { Text(OpenPricesView.attribution).foregroundStyle(IslandTheme.quiet) }
        }
    }

    @ViewBuilder private func recordSection(_ product: ScannedProduct, tracked: TrackedItem?) -> some View {
        let name: String = tracked?.name ?? product.title
        Section {
            TextField(tr("商店", "Shop", "Kedai"), text: $shop)
                .textInputAutocapitalization(.words)
                .accessibilityIdentifier("prices.barcode.shop")
            TextField(tr("货架上的价格（RM）", "Price on the shelf (RM)", "Harga di rak (RM)"), text: $priceText)
                .keyboardType(.decimalPad)
                .accessibilityIdentifier("prices.barcode.price")
            if let error {
                Text(error).font(.footnote).foregroundStyle(IslandPalette.coral)
            }
            Button { savePrice(name: name, code: product.code) } label: {
                Label(tr("记下这个价格", "Keep this price", "Simpan harga ini"), systemImage: "tag")
                    .frame(maxWidth: .infinity)
            }
            .yuejiActionButton()
            .disabled(shop.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || priceText.isEmpty)
            .accessibilityIdentifier("prices.barcode.save")
            Button { addToList(name) } label: {
                Label(tr("加入购物清单", "Add to the shopping list", "Tambah ke senarai beli-belah"), systemImage: "cart.badge.plus")
            }
        } header: {
            Text(tr("在店里看到的价格", "The price in the shop", "Harga di kedai")).foregroundStyle(IslandTheme.quiet)
        } footer: {
            Text(tr("记作“\(name)”，只保存价格，不算消费。", LocalizedPhrase("Kept as \u{201C}\(name)\u{201D}: only the price, not spending."), "Disimpan sebagai \u{201C}\(name)\u{201D}: hanya harga, bukan perbelanjaan.")).foregroundStyle(IslandTheme.quiet)
        }
    }

    /// The tracked item a product is: the one its barcode was saved for, the same name, or a clear match by name.
    static func tracked(for product: ScannedProduct, in items: [TrackedItem]) -> TrackedItem? {
        if let key = PriceBarcodes.itemKey(for: product.code), let linked = items.first(where: { $0.key == key }) { return linked }
        let key: String = TaxRelief.words(product.title).joined(separator: " ")
        if let same = items.first(where: { $0.key == key }) { return same }
        return ProductBarcode.match(product.title, in: items)
    }

    private func look(_ text: String) {
        guard let found = ProductBarcode.normalized(text) else {
            error = tr("这不是商品条码，请再试一次。", "That isn't a product barcode. Try again.", "Itu bukan kod bar produk. Cuba lagi.")
            return
        }
        typing = false
        reset()
        code = found
    }
    private func reset() {
        code = nil
        product = nil
        fromOpenFoodFacts = false
        unknown = false
        failed = false
        naming = ""
        shared = []
        sharedLoaded = false
        market = nil
        priceText = ""
        error = nil
        typed = ""
    }
    private func load() async {
        guard let code else { return }
        if let saved = await ProductLookup.shared.saved(code) {
            product = saved
            fromOpenFoodFacts = !saved.brand.isEmpty || !saved.quantity.isEmpty
        } else {
            looking = true
            do {
                let found: ScannedProduct? = try await ProductLookup.shared.product(code)
                product = found
                fromOpenFoodFacts = found != nil
                unknown = found == nil
            } catch {
                failed = true
            }
            looking = false
        }
        guard let product, product.code == self.code else { return }
        await details(product)
    }
    private func details(_ product: ScannedProduct) async {
        let title: String = product.title
        let found: [OpenPrice] = (try? await ProductLookup.shared.prices(product.code, name: title)) ?? []
        let official: [MarketItem] = (try? await MarketPriceStore.shared.items()) ?? []
        guard product.code == code else { return }
        shared = found
        sharedLoaded = true
        market = MarketPrices.bestMatch(for: title, in: official)
    }
    private func nameIt(_ code: String) {
        let label: String = naming
        Task {
            await ProductLookup.shared.name(code, as: label)
            guard let named = await ProductLookup.shared.saved(code), self.code == code else { return }
            product = named
            fromOpenFoodFacts = false
            unknown = false
            failed = false
            await details(named)
        }
    }
    private func savePrice(name: String, code: String) {
        guard let cents = try? toCents(priceText), cents > 0 else {
            error = tr("请填写货架上的价格。", "Enter the price on the shelf.", "Isi harga di rak.")
            return
        }
        let check = PriceCheck(shop: shop.trimmingCharacters(in: .whitespacesAndNewlines), date: Date(), items: [PriceCheck.Item(name: name, unitCents: cents)])
        do { try check.validate() } catch { self.error = error.localizedDescription; return }
        let dearer: [String] = PriceAlerts.dearer(in: check, comparedWith: model.ledger)
        error = nil
        model.perform(key: "price-check", postRecurring: false, action: { ledger in
            try ledger.savePriceCheck(check)
        }, completion: { _ in
            // The tracker then knows this item's barcode, for exact shared prices on its page.
            PriceBarcodes.set(code, for: TaxRelief.words(name).joined(separator: " "))
            priceText = ""
            model.showSaved(message: PriceScanView.savedMessage(dearer))
        }, failure: { self.error = $0.localizedDescription })
    }
    private func addToList(_ name: String) {
        model.change { try $0.addShoppingItem(name) }
        model.showSaved(message: tr("已加入购物清单", "Added to the shopping list", "Ditambah ke senarai beli-belah"))
    }
}
