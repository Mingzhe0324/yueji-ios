import SwiftUI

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
    private var symbol: String {
        switch alert.kind {
        case .dearer: return "arrow.up.right"
        case .elsewhere: return "storefront"
        case .market: return "building.columns.fill"
        }
    }
    private var color: Color {
        switch alert.kind {
        case .dearer: return Color.orange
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
        HStack(spacing: 12) {
            IslandIconTile(symbol: symbol, color: color, size: 32).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(alert.item.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer(minLength: 8)
            Text(PriceTracker.percentText(alert.change))
                .font(.caption.weight(.semibold)).monospacedDigit()
                .foregroundStyle(color)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}

/// Every price alert, with a swipe to mark one seen or put the item on the shopping list.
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
                            .swipeActions {
                                Button { markSeen(alert.id) } label: { Label(tr("知道了", "Seen", "Dilihat"), systemImage: "checkmark") }
                                    .tint(.gray)
                            }
                            .swipeActions(edge: .leading) {
                                Button { addToList(alert.item.name) } label: { Label(tr("加入清单", "Add to list", "Tambah ke senarai"), systemImage: "cart.badge.plus") }
                                    .tint(IslandPalette.mint)
                            }
                    }
                } footer: {
                    Text(tr("只看最近两个月买过的东西。向左滑标记已看，向右滑加入购物清单。", "Only items bought in the last two months. Swipe left to mark seen, right to add to the shopping list.", "Hanya item yang dibeli dalam dua bulan lepas. Leret ke kiri untuk tanda dilihat, ke kanan untuk tambah ke senarai beli-belah."))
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
                        seenText = stored
                    }
                }
            }
        }
        .task(id: state) { market = await PriceAlertMarket.prices(state: state) }
    }
    private func markSeen(_ id: String) {
        withAnimation { seenText = PriceAlerts.adding(id, to: seenText) }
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
    @State private var draft = ""
    @FocusState private var typing: Bool
    var body: some View {
        let _ = uiLocale.identifier
        let items: [TrackedItem] = PriceItemsCache.all(model)
        let list: [ShoppingItem] = model.ledger.shoppingList
        let plan = ShoppingPlan(list, items: items)
        let offered: [TrackedItem] = suggestions(items, list: list)
        let needs: (names: [String], linked: [String: Int]) = Self.nearbyNeeds(list, items: items)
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
                            Image(systemName: "plus").font(.caption.weight(.bold)).foregroundStyle(.secondary).accessibilityHidden(true)
                            Text(item.name).foregroundStyle(.primary).lineLimit(1)
                            Spacer()
                            Text(money(item.shopPrices.first?.cents ?? item.latest)).font(.caption).monospacedDigit().foregroundStyle(.secondary)
                        }
                    }
                }
            } footer: {
                Text(tr("买过的东西会显示在哪家最便宜。", "Things you've bought before show the shop where they were cheapest.", "Barang yang pernah dibeli menunjukkan kedai yang paling murah."))
            }
            if list.isEmpty {
                IslandEmptyState(title: tr("清单是空的", "Your list is empty", "Senarai anda kosong"),
                                 message: tr("把要买的东西加进来，买完打勾。", "Add what you need and tick it off as you shop.", "Tambah apa yang perlu dan tandakan semasa membeli."),
                                 mood: .sleepy)
                    .listRowBackground(Color.clear)
            }
            if plan.remaining > 0 {
                Section {
                    ShoppingTotalCard(plan: plan)
                }
            }
            if !needs.names.isEmpty {
                NearbyBasketSection(names: needs.names, linked: needs.linked)
            }
            ForEach(plan.stops) { stop in
                Section {
                    ForEach(stop.lines) { line in
                        ShoppingLineRow(item: line.item, line: line) { toggle(line.item) }
                            .swipeActions { deleteButton(line.item.id) }
                    }
                } header: {
                    HStack {
                        Label(stop.shop, systemImage: "storefront")
                        Spacer()
                        Text(money(stop.total)).monospacedDigit()
                    }
                }
            }
            if !plan.unpriced.isEmpty {
                Section {
                    ForEach(plan.unpriced) { line in
                        ShoppingLineRow(item: line.item, line: line) { toggle(line.item) }
                            .swipeActions { deleteButton(line.item.id) }
                    }
                } header: {
                    Text(tr("还没有价格", "No price yet", "Belum ada harga"))
                }
            }
            if !plan.done.isEmpty {
                Section {
                    ForEach(plan.done) { item in
                        ShoppingLineRow(item: item) { toggle(item) }
                            .swipeActions { deleteButton(item.id) }
                    }
                } header: {
                    HStack {
                        Text(tr("已买（\(plan.done.count)）", LocalizedPhrase("Bought (\(plan.done.count))"), "Dibeli (\(plan.done.count))"))
                        Spacer()
                        Button(tr("清除", "Clear", "Kosongkan")) { model.change { $0.clearDoneShopping() } }
                            .font(.subheadline)
                    }
                }
            }
        }
        .yuejiListSurface()
        .navigationTitle(tr("购物清单", "Shopping list", "Senarai beli-belah"))
        .animation(.snappy, value: list)
    }
    /// What's still to buy, with the official item linked on each one's price page.
    private static func nearbyNeeds(_ list: [ShoppingItem], items: [TrackedItem]) -> (names: [String], linked: [String: Int]) {
        let links: [String: Int] = MarketPrices.allLinks()
        var names: [String] = []
        var linked: [String: Int] = [:]
        for entry in list where !entry.done {
            names.append(entry.name)
            if let tracked = ShoppingPlan.match(entry, in: items), let code = links[tracked.key] { linked[entry.name] = code }
        }
        return (names: names, linked: linked)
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
        model.change { $0.setShoppingItem(id, done: done) }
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
            Text(tr("预计花费", "Estimated cost", "Anggaran kos")).font(.subheadline).foregroundStyle(.secondary)
            Text(money(plan.total)).font(.title.bold()).monospacedDigit()
                .contentTransition(.numericText(value: Double(plan.total)))
            Text(itemsLine).font(.footnote).foregroundStyle(.secondary)
            if plan.saving > 0 {
                let saving: String = money(plan.saving)
                Label(tr("比第二便宜的店省约 \(saving)", LocalizedPhrase("Saves about \(saving) against the next cheapest shops"), "Jimat kira-kira \(saving) berbanding kedai kedua termurah"),
                      systemImage: "leaf.fill")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(IslandPalette.mint)
            }
        }
        .padding(.vertical, 4)
        .animation(.snappy, value: plan.total)
    }
}

struct ShoppingLineRow: View {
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
                    .foregroundStyle(item.done ? IslandPalette.mint : Color.secondary)
                    .contentTransition(.symbolEffect(.replace))
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.name)
                        .foregroundStyle(item.done ? Color.secondary : Color.primary)
                        .strikethrough(item.done)
                    if let detail { Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
                }
                Spacer(minLength: 8)
                if let best = line?.best {
                    Text(money(best.cents)).font(.subheadline).monospacedDigit().foregroundStyle(.secondary)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: item.done)
        .accessibilityAddTraits(item.done ? .isSelected : [])
    }
}

// MARK: - Shop prices nearby (KPDN PriceCatcher)

/// Each checked shop's latest official prices in the chosen district.
@MainActor final class NearbyPricesModel: ObservableObject {
    @Published var snapshot: MarketShopSnapshot?
    @Published var loading = false
    @Published var failed = false
    func load(state: String, district: String, force: Bool = false) async {
        guard !state.isEmpty, !district.isEmpty else { snapshot = nil; return }
        if snapshot?.state != state || snapshot?.district != district {
            snapshot = await MarketPriceStore.shared.savedNearby(state: state, district: district)
        }
        loading = true
        failed = false
        do {
            let fresh: MarketShopSnapshot = try await MarketPriceStore.shared.nearby(state: state, district: district, force: force)
            snapshot = fresh
        } catch {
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
                Text(Self.detail(shop, quote)).font(.caption).foregroundStyle(.secondary).lineLimit(2)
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
                    .font(.caption).foregroundStyle(.secondary)
            } else if let snapshot = nearby.snapshot, snapshot.district == district {
                let quotes: [ShopQuote] = snapshot.cheapest(code)
                if quotes.isEmpty {
                    Text(tr("这个地区最近没有这项的价格", "No recent price for this item in this district", "Tiada harga terkini untuk item ini di daerah ini")).foregroundStyle(.secondary)
                }
                ForEach(quotes) { quote in
                    if let shop = snapshot.shops[quote.shop] { ShopQuoteRow(shop: shop, quote: quote, paid: paid) }
                }
            } else if nearby.failed {
                Button(tr("无法读取商店价格，点这里重试", "Couldn't load shop prices. Tap to retry.", "Tidak dapat memuatkan harga kedai. Ketik untuk cuba lagi.")) {
                    Task { await nearby.load(state: state, district: district, force: true) }
                }
            } else {
                ProgressView(tr("正在读取附近商店的价格…", "Loading prices at shops nearby…", "Memuatkan harga kedai berdekatan…"))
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
                    Text(tr("点一下用它比较", "Tap to compare with it", "Ketik untuk membanding dengannya")).font(.caption).foregroundStyle(.secondary)
                }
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
    @AppStorage(MarketPrices.stateKey) private var state = ""
    @AppStorage(MarketPrices.districtKey) private var district = ""
    @StateObject private var nearby = NearbyPricesModel()
    @State private var items: [MarketItem] = []
    var body: some View {
        let codes: [Int] = Self.codes(names, linked: linked, items: items)
        let wanted: Int = Set(codes).count
        Section {
            Group {
                if state.isEmpty || district.isEmpty {
                    MarketAreaPicker()
                } else if let snapshot = nearby.snapshot, snapshot.district == district {
                    let baskets: [ShopBasket] = snapshot.baskets(for: codes)
                    if baskets.isEmpty {
                        Text(tr("这些东西暂时没有官方价格可比", "None of these have an official price to compare yet", "Belum ada harga rasmi untuk dibandingkan bagi barang ini")).foregroundStyle(.secondary)
                    }
                    ForEach(baskets) { basket in NearbyBasketRow(basket: basket, wanted: wanted) }
                } else if nearby.failed {
                    Button(tr("无法读取商店价格，点这里重试", "Couldn't load shop prices. Tap to retry.", "Tidak dapat memuatkan harga kedai. Ketik untuk cuba lagi.")) {
                        Task { await nearby.load(state: state, district: district, force: true) }
                    }
                } else {
                    ProgressView(tr("正在读取附近商店的价格…", "Loading prices at shops nearby…", "Memuatkan harga kedai berdekatan…"))
                }
            }
            .task(id: state + "|" + district) { await nearby.load(state: state, district: district) }
            .task { if items.isEmpty { items = (try? await MarketPriceStore.shared.items()) ?? [] } }
        } header: {
            Text(tr("附近最便宜的商店", "Cheapest shop nearby", "Kedai termurah berdekatan"))
        } footer: {
            Text(tr("清单里有 \(wanted) 样能和 KPDN PriceCatcher 的官方价格对上，按名称自动配对。", LocalizedPhrase("\(wanted) things on your list match KPDN PriceCatcher's official prices, matched by name."), "\(wanted) barang dalam senarai sepadan dengan harga rasmi KPDN PriceCatcher, dipadankan mengikut nama."))
        }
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
                    .font(.caption).foregroundStyle(.secondary)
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
                Text(Self.detail(price)).font(.caption).foregroundStyle(.secondary).lineLimit(2)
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
                    ProgressView(tr("正在读取分享的价格…", "Loading shared prices…", "Memuatkan harga dikongsi…"))
                } else if prices.isEmpty && failed {
                    Button(tr("无法读取，点这里重试", "Couldn't load. Tap to retry.", "Tidak dapat dimuatkan. Ketik untuk cuba lagi.")) {
                        Task { await load(force: true) }
                    }
                } else if shown.isEmpty {
                    Text(tr("没有符合的价格", "No shared prices match", "Tiada harga dikongsi yang sepadan")).foregroundStyle(.secondary)
                }
                ForEach(shown) { price in OpenPriceRow(price: price) }
            } header: {
                Text(tr("马来西亚（\(shown.count)）", LocalizedPhrase("Malaysia (\(shown.count))"), "Malaysia (\(shown.count))"))
            } footer: {
                Text(Self.attribution + " " + tr("还不多：价格由购物者自愿分享。你的物价追踪也会配对这里的价格。", "Still few: shoppers share them by choice. Your price tracker matches them with your items too.", "Masih sedikit: pembeli berkongsi secara sukarela. Penjejak harga anda turut memadankannya dengan item anda."))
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
