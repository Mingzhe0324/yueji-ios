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
