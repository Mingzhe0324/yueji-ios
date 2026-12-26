import SwiftUI
import MapKit

// MARK: - What a trip's pages work out

/// Where a trip stands on a day: still ahead, under way on its n-th day, or over.
struct TripClock: Equatable {
    enum Phase: Equatable { case ahead(inDays: Int), underWay(day: Int), over }
    /// First and last day included.
    let days: Int
    let phase: Phase
    init(start: Date, end: Date, today: Date = Date(), calendar: Calendar = .app) {
        let first: Date = calendar.startOfDay(for: start)
        let last: Date = calendar.startOfDay(for: max(start, end))
        let now: Date = calendar.startOfDay(for: today)
        days = (calendar.dateComponents([.day], from: first, to: last).day ?? 0) + 1
        if now < first {
            phase = .ahead(inDays: calendar.dateComponents([.day], from: now, to: first).day ?? 0)
        } else if now > last {
            phase = .over
        } else {
            phase = .underWay(day: (calendar.dateComponents([.day], from: first, to: now).day ?? 0) + 1)
        }
    }
    init(_ trip: TravelBook, today: Date = Date()) { self.init(start: trip.start, end: trip.end, today: today) }
    /// The days its budget still has to last, today included.
    var daysLeft: Int {
        switch phase {
        case .ahead: return days
        case .underWay(let day): return max(1, days - day + 1)
        case .over: return 0
        }
    }
    var length: String {
        days == 1 ? tr("1 天", "1 day", "1 hari") : tr("\(days) 天", LocalizedPhrase("\(days) days"), "\(days) hari")
    }
    var words: String {
        switch phase {
        case .ahead(let wait):
            return wait == 1 ? tr("明天出发", "Starts tomorrow", "Bermula esok") : tr("\(wait) 天后出发", LocalizedPhrase("Starts in \(wait) days"), "Bermula dalam \(wait) hari")
        case .underWay(let day):
            return tr("第 \(day) 天，共 \(days) 天", LocalizedPhrase("Day \(day) of \(days)"), "Hari \(day) daripada \(days)")
        case .over: return length
        }
    }
}

/// The trips in the order they matter: under way, still ahead, been there.
enum TripShelf: Int, CaseIterable, Identifiable {
    case now, ahead, over
    var id: Int { rawValue }
    var title: String {
        switch self {
        case .now: return tr("正在旅行", "On now", "Sedang berlangsung")
        case .ahead: return tr("即将出发", "Coming up", "Akan datang")
        case .over: return tr("去过的", "Been there", "Yang lalu")
        }
    }
    static func of(_ trip: TravelBook, today: Date = Date()) -> TripShelf {
        switch TripClock(trip, today: today).phase {
        case .underWay: return .now
        case .ahead: return .ahead
        case .over: return .over
        }
    }
    /// The next one first; of the past ones, the latest first.
    func trips(in all: [TravelBook], today: Date = Date()) -> [TravelBook] {
        let mine: [TravelBook] = all.filter { Self.of($0, today: today) == self }
        return self == .over ? mine.sorted { $0.start > $1.start } : mine.sorted { $0.start < $1.start }
    }
}

/// A trip's figures and the words around them.
enum TripMath {
    struct Part: Identifiable, Equatable {
        let id: String
        let cents: Int
    }
    struct Day: Identifiable, Equatable {
        let date: Date
        let cents: Int
        var id: Date { date }
    }
    struct Debt: Identifiable, Equatable {
        /// The friend's key, and which way the money goes.
        let id: String
        let friend: String
        var cents: Int
        var count: Int
    }
    /// My part of every category, the largest first.
    static func parts(_ entries: [Expense]) -> [Part] {
        var totals: [String: Int] = [:]
        for entry in entries {
            for (category, cents) in entry.categoryDistribution(total: entry.personalSpending) { totals[category, default: 0] += cents }
        }
        return totals.filter { $0.value != 0 }.map { Part(id: $0.key, cents: $0.value) }
            .sorted { $0.cents == $1.cents ? $0.id < $1.id : $0.cents > $1.cents }
    }
    /// What each day of the trip cost me. Empty where bars would say nothing: a single day, or more than a month of them.
    static func days(_ entries: [Expense], trip: TravelBook, calendar: Calendar = .app) -> [Day] {
        let first: Date = calendar.startOfDay(for: trip.start)
        let length: Int = TripClock(start: trip.start, end: trip.end, calendar: calendar).days
        guard length > 1, length <= 31 else { return [] }
        var totals: [Date: Int] = [:]
        for entry in entries { totals[calendar.startOfDay(for: entry.date), default: 0] += entry.personalSpending }
        let result: [Day] = (0..<length).compactMap { index in
            guard let date = calendar.date(byAdding: .day, value: index, to: first) else { return nil }
            return Day(date: date, cents: max(0, totals[date] ?? 0))
        }
        return result.filter { $0.cents > 0 }.count > 1 ? result : []
    }
    /// What is still open with each friend from this trip, one line a friend and direction, the largest first.
    static func debts(_ items: [FriendDebtItem]) -> [Debt] {
        var found: [String: Debt] = [:]
        for item in items where item.balance != 0 {
            let key: String = friendKey(item.friend) + (item.balance > 0 ? "|in" : "|out")
            var line: Debt = found[key] ?? Debt(id: key, friend: item.friend, cents: 0, count: 0)
            line.cents += item.balance
            line.count += 1
            found[key] = line
        }
        return found.values.sorted { abs($0.cents) == abs($1.cents) ? $0.id < $1.id : abs($0.cents) > abs($1.cents) }
    }
    /// "RM 800.00 left of RM 1,200.00 · about RM 200.00 a day", or by how much it is over.
    static func budgetLine(spent: Int, budget: Int, clock: TripClock) -> String {
        let left: Int = budget - spent
        if left < 0 {
            return tr("超出 \(money(budget)) 的预算 \(money(-left))", LocalizedPhrase("\(money(-left)) over the budget of \(money(budget))"), "\(money(-left)) melebihi bajet \(money(budget))").unbrokenAmounts
        }
        let first: String = spent == 0 ? tr("预算 ", "Budget ", "Bajet ") + money(budget)
            : tr("预算 \(money(budget))，还剩 \(money(left))", LocalizedPhrase("\(money(left)) left of \(money(budget))"), "Baki \(money(left)) daripada \(money(budget))")
        guard clock.daysLeft > 1, left > 0 else { return first.unbrokenAmounts }
        let daily: String = money(left / clock.daysLeft)
        return (first + " · " + tr("每天约 \(daily)", LocalizedPhrase("about \(daily) a day"), "kira-kira \(daily) sehari")).unbrokenAmounts
    }
    /// Whether a payment was made on one of the trip's days.
    static func covers(_ trip: TravelBook, _ date: Date, calendar: Calendar = .app) -> Bool {
        let day: Date = calendar.startOfDay(for: date)
        return calendar.startOfDay(for: trip.start) <= day && day <= calendar.startOfDay(for: trip.end)
    }
    /// The trip the last payment on its days was put on. The next one most likely belongs there too.
    /// Payments that recorded themselves never asked about a trip, so they don't count as an answer.
    static func continuing(_ ledger: Ledger, on date: Date, calendar: Calendar = .app) -> String? {
        for trip in ledger.trips where covers(trip, date, calendar: calendar) {
            let answered: [Expense] = ledger.expenses.filter { entry in
                (entry.source == "手动" || entry.tripID != nil) && entry.date <= date && covers(trip, entry.date, calendar: calendar)
            }
            let last: Expense? = answered.max { $0.date < $1.date }
            if last?.tripID == trip.id { return trip.id }
        }
        return nil
    }
    /// The day a new payment on the trip most likely was: today, or its last day once it is over.
    static func entryDate(_ trip: TravelBook, today: Date = Date()) -> Date {
        TripClock(trip, today: today).phase == .over ? trip.end : today
    }
    /// What a trip's budget has left once a payment is saved: "Penang · RM 320.00 left".
    static func leftWords(_ trip: TravelBook, spent: Int) -> String {
        guard trip.budget > 0 else { return trip.name }
        let left: Int = trip.budget - spent
        let rest: String = left < 0 ? tr("超出 \(money(-left))", LocalizedPhrase("\(money(-left)) over"), "lebih \(money(-left))")
                                    : tr("还剩 \(money(left))", LocalizedPhrase("\(money(left)) left"), "baki \(money(left))")
        return trip.name + " · " + rest
    }
    /// "George Town · Tue, 22 Dec – Sat, 26 Dec"
    static func placeAndDates(_ trip: TravelBook) -> String {
        let days: String = Calendar.app.isDate(trip.start, inSameDayAs: trip.end) ? dateLabel(trip.start) : dateLabel(trip.start) + " – " + dateLabel(trip.end)
        return trip.destination.isEmpty ? days : trip.destination + " · " + days
    }
}

// MARK: - The trips

/// One trip in a list: where and when, and how its budget is doing.
struct TripRow: View {
    @Environment(\.locale) private var uiLocale
    let trip: TravelBook
    let spent: Int
    var hidden = false
    var body: some View {
        let _ = uiLocale.identifier
        let clock = TripClock(trip)
        let over: Bool = trip.budget > 0 && spent > trip.budget
        RecordRow(symbol: "suitcase.rolling.fill", color: IslandPalette.sky, title: trip.name) {
            Text(hidden ? DashboardView.maskedAmount : money(spent))
        } details: {
            Text(clock.phase == .over ? TripMath.placeAndDates(trip) : clock.words + " · " + TripMath.placeAndDates(trip))
                .font(.footnote).foregroundStyle(.secondary)
            if trip.budget > 0 {
                ThinMeter(value: Double(spent) / Double(trip.budget), tint: over ? IslandPalette.pumpkin : IslandPalette.sky).padding(.vertical, 3)
                if !hidden {
                    Text(TripMath.budgetLine(spent: spent, budget: trip.budget, clock: clock))
                        .font(.footnote).monospacedDigit().foregroundStyle(over ? IslandPalette.pumpkin : Color.secondary)
                }
            }
        }
    }
}

struct TravelBooksView: View {
    @Environment(\.locale) private var uiLocale
    @EnvironmentObject private var model: LedgerModel
    @AppStorage("hideOverviewAmounts") private var hidden = false
    @State private var creating = false
    /// The trip just made. Its page opens once the form has left.
    @State private var made: String?
    @State private var opened: String?
    var body: some View {
        let _ = uiLocale.identifier
        let trips: [TravelBook] = model.ledger.trips
        List {
            if trips.isEmpty {
                IslandEmptyState(title: tr("第一趟旅行", "Your first trip", "Perjalanan pertama"),
                    message: tr("旅行有自己的预算，花费和分账都在一页，不影响每月预算。", "A trip has its own budget, with its spending and splits on one page. Your monthly budget stays out of it.", "Perjalanan ada bajetnya sendiri, dengan belanja dan pembahagian di satu halaman. Bajet bulanan tidak terjejas."),
                    mood: .happy) {
                    Button(tr("新增旅行", "New trip", "Perjalanan baharu")) { creating = true }.yuejiActionButton()
                }.listRowBackground(Color.clear)
            }
            ForEach(TripShelf.allCases) { shelf in
                let mine: [TravelBook] = shelf.trips(in: trips)
                if !mine.isEmpty {
                    Section(shelf.title) {
                        ForEach(mine) { trip in
                            NavigationLink { TravelBookDetail(id: trip.id) } label: {
                                TripRow(trip: trip, spent: model.ledger.tripSpending(trip.id), hidden: hidden)
                            }
                            .accessibilityIdentifier("trip.row")
                        }
                    }
                }
            }
        }
        .yuejiListSurface().navigationTitle(tr("旅行账本", "Travel books", "Buku perjalanan"))
        .navigationDestination(item: $opened) { id in TravelBookDetail(id: id) }
        .toolbar {
            Button { creating = true } label: { Image(systemName: "plus") }
                .accessibilityLabel(tr("新增旅行", "New trip", "Perjalanan baharu")).accessibilityIdentifier("trip.new")
        }
        .sheet(isPresented: $creating, onDismiss: { opened = made; made = nil }) {
            TravelBookEditor(original: nil, onSave: { made = $0 })
        }
    }
}

// MARK: - One trip

struct TravelBookDetail: View {
    let id: String
    @Environment(\.locale) private var uiLocale
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @EnvironmentObject private var model: LedgerModel
    @Environment(\.dismiss) private var dismiss
    @State private var editing: TravelBook?
    /// Set when the editor's Delete was confirmed; the deletion runs once back at the list.
    @State private var deleting = false
    @State private var choosing = false
    @State private var mapping = false
    @State private var adding = false
    /// The day whose bar was tapped.
    @State private var pointed: Date?
    private var trip: TravelBook? { model.ledger.trips.first(where: { $0.id == id }) }
    private var entries: [Expense] { model.ledger.expenses.filter { $0.tripID == id }.sorted { $0.date > $1.date } }
    private static func payments(_ day: LedgerDayGroup) -> [Expense] {
        day.entries.compactMap { item in
            if case .expense(let entry) = item { return entry }
            return nil
        }
    }
    /// What it cost me against its budget, when and where, who came along, and what there is to do.
    private func headline(_ trip: TravelBook, _ entries: [Expense]) -> some View {
        let spent: Int = model.ledger.tripSpending(id)
        let paid: Int = entries.reduce(0) { $0 + $1.cents - $1.refunded }
        let over: Bool = trip.budget > 0 && spent > trip.budget
        let clock = TripClock(trip)
        let located: Bool = entries.contains { $0.place?.latitude != nil && $0.place?.longitude != nil }
        return Section {
            VStack(alignment: .leading, spacing: 12) {
                PageHeadline(title: tr("我的消费", "My spending", "Belanja saya") + " · " + clock.words, cents: spent) {
                    if trip.budget > 0 {
                        ThinMeter(value: Double(spent) / Double(trip.budget), tint: over ? IslandPalette.pumpkin : IslandPalette.sky, height: 8).padding(.top, 6)
                        Text(TripMath.budgetLine(spent: spent, budget: trip.budget, clock: clock))
                            .font(.footnote).monospacedDigit().foregroundStyle(over ? IslandPalette.pumpkin : Color.secondary)
                            .fixedSize(horizontal: false, vertical: true).padding(.top, 2)
                    }
                    if paid != spent {
                        Text(tr("连同朋友的份，一共 \(money(paid))", LocalizedPhrase("\(money(paid)) altogether, with your friends' shares"), "\(money(paid)) keseluruhan, termasuk bahagian rakan").unbrokenAmounts)
                            .font(.footnote).monospacedDigit().foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
                HStack(spacing: 10) {
                    if !trip.companions.isEmpty { TripFaces(names: trip.companions) }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(TripMath.placeAndDates(trip))
                        if !trip.companions.isEmpty { Text(tr("和 ", "With ", "Bersama ") + trip.companions.joined(separator: tr("、", ", ", ", "))) }
                    }
                    .font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
            }
            .pageRow(top: 12, bottom: 8)
            QuickActionBar {
                QuickActionButton(title: tr("记一笔", "Add expense", "Tambah belanja"), symbol: "plus", tint: IslandPalette.sky, identifier: "trip.add") { adding = true }
                QuickActionButton(title: tr("挑选账目", "Choose entries", "Pilih rekod"), symbol: "checklist", tint: IslandPalette.lavender, identifier: "trip.choose") { choosing = true }
                if located {
                    QuickActionButton(title: tr("消费地图", "Spending map", "Peta belanja"), symbol: "map.fill", tint: IslandPalette.mint, identifier: "trip.map") { mapping = true }
                }
            }
            .pageRow(top: 8, bottom: 12)
        }
        .listSectionSpacing(8)
    }
    /// Payments that were recorded on its days, by hand or by themselves, are one tap away.
    private func nothingYet(_ trip: TravelBook) -> some View {
        let waiting: Int = model.ledger.expenses.filter { $0.tripID == nil && TripMath.covers(trip, $0.date) }.count
        let words: String
        switch waiting {
        case 0: words = tr("旅行时记的每一笔都会在这里。", "Everything you record on this trip will be here.", "Semua yang anda rekod dalam perjalanan ini akan ada di sini.")
        case 1: words = tr("这几天已经记了 1 笔，看看是不是这趟旅行的。", "You recorded 1 payment on these days. Does it belong to the trip?", "Anda merekod 1 bayaran pada hari-hari ini. Adakah ia milik perjalanan ini?")
        default: words = tr("这几天已经记了 \(waiting) 笔，挑出这趟旅行的。", LocalizedPhrase("You recorded \(waiting) payments on these days. Pick the ones that belong to the trip."), "Anda merekod \(waiting) bayaran pada hari-hari ini. Pilih yang milik perjalanan ini.")
        }
        return IslandEmptyState(title: tr("还没有账目", "No entries yet", "Belum ada rekod"), message: words) {
            if waiting > 0 { Button(tr("挑选账目", "Choose entries", "Pilih rekod")) { choosing = true }.yuejiActionButton() }
        }
    }
    /// To a day's payments, in the middle of the page. Its heading is tinted for a moment, so the eye finds it.
    private func go(to date: Date, in groups: [LedgerDayGroup], _ list: ScrollViewProxy) {
        guard let day = groups.first(where: { Calendar.app.isDate($0.date, inSameDayAs: date) }), let first = Self.payments(day).first else { return }
        FeedbackHaptics.selection()
        let motion: Animation? = !reduceMotion && ElegantMotion.enabled ? YueJiMotion.content : nil
        pointed = day.date
        withAnimation(motion) { list.scrollTo(first.id, anchor: .center) }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2.5))
            if pointed == day.date { withAnimation(motion) { pointed = nil } }
        }
    }
    /// The days as bars: which ones were the expensive ones. A tap takes the list to that day, as in the Ledger.
    @ViewBuilder private func dayBars(_ trip: TravelBook, _ entries: [Expense], open: @escaping (Date) -> Void) -> some View {
        let days: [TripMath.Day] = TripMath.days(entries, trip: trip)
        if let largest = days.max(by: { $0.cents < $1.cents }), largest.cents > 0 {
            Section {
                VStack(alignment: .leading, spacing: 12) {
                    TripDayBars(days: days, largest: largest) { open($0.date) }
                    Text(tr("最多的一天：\(recordDay(largest.date))，\(money(largest.cents))", LocalizedPhrase("Most on \(recordDay(largest.date)): \(money(largest.cents))"), "Paling banyak pada \(recordDay(largest.date)): \(money(largest.cents))").unbrokenAmounts)
                        .font(.footnote).monospacedDigit().foregroundStyle(.secondary)
                }
                .padding(.vertical, 8)
                .accessibilityElement(children: .combine)
            } header: { Text(tr("每天花多少", "Each day", "Setiap hari")) }
        }
    }
    private func categories(_ entries: [Expense]) -> some View {
        let parts: [TripMath.Part] = TripMath.parts(entries)
        let largest: Int = max(1, parts.first?.cents ?? 1)
        return Section(tr("钱花在哪里", "Where it went", "Ke mana wang pergi")) {
            ForEach(parts) { part in
                let tint: Color = model.ledger.categoryTint(part.id)
                RecordRow(symbol: model.ledger.categorySymbol(part.id), color: tint, title: categoryLabel(part.id)) {
                    Text(money(part.cents))
                } details: {
                    ThinMeter(value: Double(part.cents) / Double(largest), tint: tint).padding(.vertical, 2)
                }
            }
        }
    }
    @ViewBuilder private var stillOpen: some View {
        let debts: [TripMath.Debt] = TripMath.debts(model.ledger.friendDebtItems.filter { $0.expense.tripID == id })
        if !debts.isEmpty {
            Section(tr("还没结清", "Still to settle", "Belum diselesaikan")) {
                ForEach(debts) { debt in
                    NavigationLink { FriendDetailView(key: friendKey(debt.friend)) } label: {
                        HStack(spacing: 12) {
                            IslandAvatar(name: debt.friend, size: 44).accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(debt.friend).font(.body.weight(.semibold))
                                Text(FriendWords.owes(debt.cents) + " · " + (debt.count == 1 ? tr("1 笔", "1 entry", "1 rekod") : tr("\(debt.count) 笔", LocalizedPhrase("\(debt.count) entries"), "\(debt.count) rekod")))
                                    .font(.footnote).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 8)
                            Text(money(abs(debt.cents))).font(.body.weight(.semibold)).monospacedDigit()
                                .foregroundStyle(debt.cents > 0 ? IslandPalette.mint : IslandPalette.pumpkin)
                        }
                        .padding(.vertical, 5)
                    }
                }
            }
        }
    }
    var body: some View {
        let _ = uiLocale.identifier
        let entries: [Expense] = self.entries
        let groups: [LedgerDayGroup] = LedgerTimelineItem.grouped(expenses: entries, transfers: [])
        ScrollViewReader { list in
        List {
            if let trip {
                headline(trip, entries)
                if entries.isEmpty {
                    Section { nothingYet(trip).listRowBackground(Color.clear) }
                } else {
                    dayBars(trip, entries) { go(to: $0, in: groups, list) }
                    categories(entries)
                    stillOpen
                    ForEach(groups) { day in
                        Section {
                            ForEach(Self.payments(day)) { entry in
                                NavigationLink { ExpenseDetailView(id: entry.id, embeddedInNavigation: true) } label: { ExpenseRow(entry: entry, timeOnly: true) }
                                    .id(entry.id)
                            }
                        } header: { LedgerDayHeader(day: day, today: Date(), pointed: pointed == day.date) }
                    }
                }
                Section {} footer: {
                    Text(tr("旅行的花费不算进每月预算。退款和报销照常计算。", "A trip's spending stays out of your monthly budget. Refunds and claims count as usual.", "Belanja perjalanan tidak dikira dalam bajet bulanan. Pulangan dan tuntutan dikira seperti biasa."))
                }
            }
        }
        .yuejiListSurface().navigationTitle(trip?.name ?? "")
        .navigationDestination(isPresented: $mapping) { TravelSpendingMap(entries: entries) }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { editing = trip } label: { Image(systemName: "pencil") }
                    .accessibilityLabel(tr("编辑旅行", "Edit trip", "Edit perjalanan")).accessibilityIdentifier("trip.edit")
            }
        }
        .sheet(item: $editing, onDismiss: deleteAfterEditorCloses) { trip in
            TravelBookEditor(original: trip, onDelete: { deleting = true })
        }
        .sheet(isPresented: $choosing) { TravelEntrySelection(tripID: id) }
        .sheet(isPresented: $adding) { ExpenseEditor(original: nil, initialDate: trip.map { TripMath.entryDate($0) } ?? Date(), startingTrip: id) }
        }
    }
    /// Once the editor has closed, go back to the list, then delete the book there, so this
    /// page never shows emptied out on the way.
    private func deleteAfterEditorCloses() {
        guard deleting else { return }
        deleting = false
        dismiss()
        let tripID = id
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(450))
            model.perform(key: "delete-trip-" + tripID, action: { try $0.deleteTrip(tripID) },
                          completion: { _ in model.showSaved(message: tr("已删除旅行账本", "Travel book deleted", "Buku perjalanan dipadam"), moment: .removed) })
        }
    }
}

/// Who came along, as faces that overlap a little.
private struct TripFaces: View {
    let names: [String]
    var body: some View {
        HStack(spacing: -9) {
            ForEach(Array(names.prefix(4).enumerated()), id: \.offset) { _, name in
                IslandAvatar(name: name, size: 32)
                    .overlay(Circle().strokeBorder(Color(uiColor: .systemGroupedBackground), lineWidth: 2))
            }
        }
        .accessibilityHidden(true)
    }
}

/// The trip's days beside each other, the most expensive one in full colour. Days still to come are only a mark.
private struct TripDayBars: View {
    let days: [TripMath.Day]
    let largest: TripMath.Day
    let open: (TripMath.Day) -> Void
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var grown = false
    @ScaledMetric(relativeTo: .caption2) private var markHeight: CGFloat = 14
    private let height: CGFloat = 64
    /// Every day has its date below it while there is room; on a long trip only some do.
    private var step: Int {
        let room: Int = typeSize.isAccessibilitySize ? 5 : 10
        return max(1, Int((Double(days.count) / Double(room)).rounded(.up)))
    }
    private func tall(_ cents: Int) -> CGFloat {
        guard cents > 0 else { return 3 }
        let full: CGFloat = max(6, height * CGFloat(cents) / CGFloat(max(1, largest.cents)))
        return grown || reduceMotion ? full : 3
    }
    var body: some View {
        let gap: CGFloat = days.count > 14 ? 3 : 8
        VStack(spacing: 6) {
            HStack(alignment: .bottom, spacing: gap) {
                ForEach(Array(days.enumerated()), id: \.element.id) { index, day in
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(day.cents == 0 ? Color(uiColor: .tertiarySystemFill) : IslandPalette.sky.opacity(day.id == largest.id ? 1 : 0.42))
                        .frame(height: tall(day.cents)).frame(maxWidth: 34)
                        .frame(maxWidth: .infinity)
                        .animation(ElegantMotion.allowed(BarWave.motion(index, of: days.count)), value: grown)
                }
            }
            .frame(height: height, alignment: .bottom)
            HStack(spacing: gap) {
                ForEach(Array(days.enumerated()), id: \.element.id) { index, day in
                    Color.clear.frame(maxWidth: .infinity).frame(height: 1)
                        .overlay(alignment: .top) {
                            if index % step == 0 { Text(String(Calendar.app.component(.day, from: day.date))).fixedSize() }
                        }
                }
            }
            .font(.caption2).monospacedDigit().foregroundStyle(.secondary)
            .frame(height: markHeight, alignment: .top)
        }
        .overlay {
            GeometryReader { space in
                Color.clear.contentShape(Rectangle()).onTapGesture { location in
                    let index: Int = Int(location.x / max(1, space.size.width) * CGFloat(days.count))
                    if days.indices.contains(index), days[index].cents > 0 { open(days[index]) }
                }
            }
        }
        .accessibilityHidden(true)
        .onAppear {
            guard !grown else { return }
            grown = true
        }
    }
}

// MARK: - Making and changing a trip

struct TravelBookEditor: View {
    let original: TravelBook?
    /// The trip's id once it is saved.
    var onSave: ((String) -> Void)? = nil
    /// Called when deleting the book is confirmed; the page that opened the editor does it.
    var onDelete: (() -> Void)? = nil
    @Environment(\.locale) private var uiLocale
    @EnvironmentObject private var model: LedgerModel
    @Environment(\.dismiss) private var dismiss
    @State private var confirmingDelete = false
    @State private var name = ""
    @State private var destination = ""
    @State private var start = Date()
    @State private var end = Date()
    @State private var budget = ""
    /// Everybody who can be tapped, in an order that stays, and the ones who come along.
    @State private var people: [String] = []
    @State private var coming: Set<String> = []
    @State private var newName = ""
    @State private var error: String?
    @State private var loaded = false
    @State private var saving = false
    @State private var confirming = false
    @State private var initialFields: [String] = []
    @FocusState private var naming: Bool
    init(original: TravelBook?, onSave: ((String) -> Void)? = nil, onDelete: (() -> Void)? = nil) {
        self.original = original; self.onSave = onSave; self.onDelete = onDelete
    }
    private var companions: [String] { people.filter { coming.contains(friendKey($0)) } }
    private var fields: [String] {
        [name, destination, String(start.timeIntervalSince1970), String(end.timeIntervalSince1970), budget, companions.joined(separator: ","), newName]
    }
    private var hasChanges: Bool { loaded && fields != initialFields }
    /// What the budget comes to for each day, as soon as there is one.
    private var budgetNote: String {
        let apart: String = tr("与每月预算分开。", "Kept apart from your monthly budget.", "Diasingkan daripada bajet bulanan.")
        let days: Int = TripClock(start: start, end: end).days
        guard let cents = try? nonnegativeCents(budget), cents > 0, days > 1 else { return apart }
        let daily: String = money(cents / days)
        return apart + " " + tr("每天约 \(daily)。", LocalizedPhrase("About \(daily) a day."), "Kira-kira \(daily) sehari.").unbrokenAmounts
    }
    private func toggle(_ person: String) {
        let key: String = friendKey(person)
        if coming.contains(key) { coming.remove(key) } else { coming.insert(key) }
    }
    private func addName() {
        let typed: [String] = newName.replacingOccurrences(of: "，", with: ",").components(separatedBy: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        for person in typed {
            if !people.contains(where: { friendKey($0) == friendKey(person) }) { people.insert(person, at: 0) }
            coming.insert(friendKey(person))
        }
        newName = ""
    }
    var body: some View {
        let _ = uiLocale.identifier
        NavigationStack {
            Form {
                Section {
                    TextField(tr("旅行名称", "Trip name", "Nama perjalanan"), text: $name).font(.title3.weight(.semibold))
                        .focused($naming).submitLabel(.done).accessibilityIdentifier("trip.name")
                    TextField(tr("去哪里（选填）", "Where to (optional)", "Ke mana (pilihan)"), text: $destination).submitLabel(.done)
                }
                Section {
                    DatePicker(tr("开始", "Start", "Mula"), selection: $start, displayedComponents: .date)
                    DatePicker(tr("结束", "End", "Tamat"), selection: $end, in: start..., displayedComponents: .date)
                } footer: { Text(TripClock(start: start, end: end).length) }
                Section {
                    LabeledContent(tr("预算", "Budget", "Bajet") + " · RM") {
                        TextField("0.00", text: $budget).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                            .accessibilityIdentifier("trip.budget")
                    }
                } footer: { Text(budgetNote) }
                Section {
                    if !people.isEmpty { TripPeopleChips(people: people, coming: coming, toggle: toggle) }
                    HStack(spacing: 12) {
                        TextField(tr("加一个名字", "Add a name", "Tambah nama"), text: $newName).submitLabel(.done).onSubmit(addName)
                            .accessibilityIdentifier("trip.person")
                        if !newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Button(tr("加入", "Add", "Tambah"), action: addName).buttonStyle(.borderless)
                        }
                    }
                } header: { Text(tr("和谁一起去？", "Who's coming?", "Siapa ikut?")) }
                if let error { Section { Text(error).foregroundStyle(IslandPalette.coral) } }
                if original != nil, onDelete != nil {
                    Section {
                        Button(tr("删除旅行账本", "Delete Travel Book", "Padam Buku Perjalanan"), role: .destructive) { confirmingDelete = true }
                            .frame(maxWidth: .infinity)
                    } footer: {
                        Text(tr("账目会保留，回到日常消费。", "Its entries stay and return to everyday spending.", "Rekodnya kekal dan kembali ke belanja harian."))
                    }
                }
            }
            .yuejiListSurface().numberPadBar()
            .navigationTitle(original == nil ? tr("新增旅行", "New trip", "Perjalanan baharu") : tr("旅行资料", "Trip details", "Butiran perjalanan"))
            .navigationBarTitleDisplayMode(.inline)
            .confirmationDialog(tr("删除“\(original?.name ?? "")”？", LocalizedPhrase("Delete “\(original?.name ?? "")”?"), "Padam “\(original?.name ?? "")”?"),
                                isPresented: $confirmingDelete, titleVisibility: .visible) {
                Button(tr("删除旅行账本", "Delete Travel Book", "Padam Buku Perjalanan"), role: .destructive) {
                    onDelete?()
                    dismiss()
                }
            } message: { Text(original.map { deletionMessage($0) } ?? "") }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("取消", "Cancel", "Batal"), systemImage: "xmark") { if hasChanges { confirming = true } else { dismiss() } } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(tr("保存", "Save", "Simpan"), systemImage: "checkmark") { save() }
                        .disabled(saving || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty).accessibilityIdentifier("trip.save")
                }
            }
            .onAppear(perform: load)
            .onChange(of: start) { _, value in if end < value { end = value } }
            .editorDismissal(hasChanges: hasChanges, saving: saving, confirming: $confirming) { dismiss() }
        }
        .yuejiSheetSurface()
    }
    private func load() {
        guard !loaded else { return }; loaded = true
        if let trip = original {
            name = trip.name; destination = trip.destination; start = trip.start; end = trip.end
            budget = trip.budget > 0 ? Currency.input(trip.budget, "MYR") : ""
            people = trip.companions; coming = Set(trip.companions.map { friendKey($0) })
        } else { naming = true }
        // The friends the ledger knows, after the ones who come along already.
        people += SplitFriends.offered(model.ledger, taken: people)
        initialFields = fields
    }
    /// Exactly what deleting does: the book goes for good; its entries stay, back in everyday
    /// spending and the monthly budget.
    private func deletionMessage(_ trip: TravelBook) -> String {
        let count = model.ledger.expenses.filter { $0.tripID == trip.id }.count
        let spent = money(model.ledger.tripSpending(trip.id))
        if count == 0 {
            return tr("这个旅行账本会被删除，无法撤销。它没有账目。", "This travel book will be deleted, and this can't be undone. It has no entries.", "Buku perjalanan ini akan dipadam dan tidak boleh dibuat asal. Ia tiada rekod.")
        }
        return tr("这个旅行账本会被删除，无法撤销。它的 \(count) 笔账目（我的消费 \(spent)）会保留在账本中，回到日常消费，并计入月度预算。",
                  LocalizedPhrase("This travel book will be deleted, and this can't be undone. Its \(count) entries (your spending \(spent)) stay in your ledger, return to everyday spending and count towards your monthly budget."),
                  "Buku perjalanan ini akan dipadam dan tidak boleh dibuat asal. \(count) rekodnya (belanja anda \(spent)) kekal dalam lejar, kembali ke belanja harian dan dikira dalam bajet bulanan anda.")
    }
    private func save() {
        // A name typed but not added is meant as well.
        addName()
        do {
            var trip = original ?? TravelBook(name: "")
            trip.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
            trip.destination = destination.trimmingCharacters(in: .whitespacesAndNewlines)
            trip.start = start; trip.end = end; trip.budget = try (budget.isEmpty ? 0 : nonnegativeCents(budget))
            trip.companions = companions
            try trip.validate()
            let saved = trip
            let isNew: Bool = original == nil
            saving = true; error = nil
            model.perform(key: "save-trip-" + saved.id, action: { try $0.saveTrip(saved) }, completion: { _ in
                onSave?(saved.id)
                model.showSaved(message: isNew ? tr("旅行准备好了", "Trip ready", "Perjalanan sedia") : tr("已保存", "Saved", "Disimpan"))
                dismiss()
            }, failure: { saving = false; self.error = $0.localizedDescription })
        } catch { self.error = error.localizedDescription }
    }
}

/// Friends to tap for a trip: a tick on the face says who comes along. The order stays while tapping.
private struct TripPeopleChips: View {
    let people: [String]
    let coming: Set<String>
    let toggle: (String) -> Void
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(people, id: \.self) { person in
                    let on: Bool = coming.contains(friendKey(person))
                    Button { toggle(person) } label: {
                        HStack(spacing: 6) {
                            IslandAvatar(name: person, settled: on, size: 28).accessibilityHidden(true)
                            Text(person).font(.subheadline.weight(on ? .semibold : .medium)).foregroundStyle(Color.primary).lineLimit(1)
                        }
                        .padding(.leading, 6).padding(.trailing, 12).padding(.vertical, 6)
                        .background(on ? IslandTheme.accent.opacity(0.16) : Color(.tertiarySystemFill), in: Capsule())
                        .overlay(Capsule().strokeBorder(IslandTheme.accent, lineWidth: 1.5).opacity(on ? 1 : 0))
                        .contentShape(Capsule())
                    }
                    .buttonStyle(TilePressStyle())
                    .accessibilityAddTraits(on ? .isSelected : [])
                    .accessibilityIdentifier("trip.person.chip")
                }
            }
            .animation(reduceMotion ? nil : YueJiMotion.pop, value: coming)
        }
        .scrollClipDisabled()
        .yuejiHaptic(.selection, trigger: coming)
    }
}

// MARK: - Which entries belong to it

/// The entries of the trip's days first, all of them in one tap; everything else below.
struct TravelEntrySelection: View {
    let tripID: String
    @Environment(\.locale) private var uiLocale
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @EnvironmentObject private var model: LedgerModel
    @Environment(\.dismiss) private var dismiss
    @State private var selected = Set<String>()
    @State private var initial = Set<String>()
    @State private var offered: [Expense] = []
    @State private var loaded = false
    @State private var search = ""
    @State private var confirming = false
    init(tripID: String) { self.tripID = tripID }
    private func toggle(_ id: String) {
        if selected.contains(id) { selected.remove(id) } else { selected.insert(id) }
    }
    private func row(_ entry: Expense) -> some View {
        let on: Bool = selected.contains(entry.id)
        return Button { toggle(entry.id) } label: {
            HStack(spacing: 12) {
                Image(systemName: on ? "checkmark.circle.fill" : "circle")
                    .font(.title2).foregroundStyle(on ? IslandTheme.accent : Color(uiColor: .tertiaryLabel))
                    .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                    .accessibilityHidden(true)
                ExpenseRow(entry: entry)
            }
            .contentShape(Rectangle())
        }
        .rowInk()
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("trip.entry")
    }
    @ViewBuilder private func section(_ title: String, _ entries: [Expense]) -> some View {
        if !entries.isEmpty {
            let ids: Set<String> = Set(entries.map(\.id))
            let full: Bool = ids.isSubset(of: selected)
            Section {
                ForEach(entries) { entry in row(entry) }
            } header: {
                HStack {
                    Text(title)
                    Spacer(minLength: 12)
                    Button(full ? tr("全不选", "Select none", "Nyahpilih semua") : tr("全选", "Select all", "Pilih semua")) {
                        selected = full ? selected.subtracting(ids) : selected.union(ids)
                    }
                    .buttonStyle(.borderless).font(.subheadline)
                }
                .textCase(nil)
            }
        }
    }
    var body: some View {
        let _ = uiLocale.identifier
        let words: String = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let shown: [Expense] = words.isEmpty ? offered : offered.filter { $0.displayName.localizedCaseInsensitiveContains(words) }
        let trip: TravelBook? = model.ledger.trips.first(where: { $0.id == tripID })
        let inside: [Expense] = shown.filter { entry in trip.map { TripMath.covers($0, entry.date) } ?? false }
        let known: Set<String> = Set(inside.map(\.id))
        let chosen: [Expense] = offered.filter { selected.contains($0.id) }
        NavigationStack {
            List {
                Section {
                    PageHeadline(title: chosen.count == 1 ? tr("已选 1 笔", "1 entry chosen", "1 rekod dipilih") : tr("已选 \(chosen.count) 笔", LocalizedPhrase("\(chosen.count) entries chosen"), "\(chosen.count) rekod dipilih"),
                                 cents: chosen.reduce(0) { $0 + $1.personalSpending }) {
                        Text(tr("打勾的账目算进这趟旅行，不算进每月预算。", "Ticked entries belong to this trip and stay out of your monthly budget.", "Rekod bertanda milik perjalanan ini dan tidak dikira dalam bajet bulanan."))
                            .font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    .pageRow(top: 12, bottom: 16)
                }
                .listSectionSpacing(8)
                section(tr("旅行期间", "During the trip", "Semasa perjalanan"), inside)
                section(tr("其他日子", "Other days", "Hari lain"), shown.filter { !known.contains($0.id) })
            }
            .yuejiListSurface().searchable(text: $search)
            .navigationTitle(tr("挑选账目", "Choose entries", "Pilih rekod")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("取消", "Cancel", "Batal"), systemImage: "xmark") { if selected != initial { confirming = true } else { dismiss() } } }
                ToolbarItem(placement: .confirmationAction) { Button(tr("完成", "Done", "Selesai"), systemImage: "checkmark") { save() } }
            }
            .onAppear {
                guard !loaded else { return }; loaded = true
                offered = model.ledger.expenses.filter { $0.tripID == nil || $0.tripID == tripID }.sorted { $0.date > $1.date }
                initial = Set(offered.filter { $0.tripID == tripID }.map(\.id)); selected = initial
            }
            .yuejiHaptic(.selection, trigger: selected)
            .editorDismissal(hasChanges: selected != initial, saving: false, confirming: $confirming) { dismiss() }
        }
        .yuejiSheetSurface()
    }
    private func save() {
        let added = selected.subtracting(initial), removed = initial.subtracting(selected), id = tripID
        guard !added.isEmpty || !removed.isEmpty else { dismiss(); return }
        model.change { ledger in
            guard ledger.expenses.filter({ added.contains($0.id) }).allSatisfy({ $0.tripID == nil }),
                  ledger.expenses.filter({ removed.contains($0.id) }).allSatisfy({ $0.tripID == id }) else { throw LedgerError.invalid("Entry changed. Reopen it.") }
            try ledger.assignTrip(id, expenseIDs: added)
            try ledger.assignTrip(nil, expenseIDs: removed)
        }
        dismiss()
    }
}

// MARK: - Where the money went on the map

/// A place on the map with everything that was paid there.
private struct MapSpot: Identifiable {
    let id: String
    let name: String
    let coordinate: CLLocationCoordinate2D
    let entries: [Expense]
    var total: Int { entries.reduce(0) { $0 + $1.personalSpending } }
    /// The payment that stands for the place: the largest.
    var main: Expense? { entries.max { $0.personalSpending < $1.personalSpending } }

    /// One tag a place: tags exactly on top of each other could be neither read nor tapped.
    static func all(_ entries: [Expense]) -> [MapSpot] {
        var order: [String] = []
        var here: [String: [Expense]] = [:]
        for entry in entries {
            guard let latitude = entry.place?.latitude, let longitude = entry.place?.longitude else { continue }
            let key: String = String(format: "%.4f %.4f", latitude, longitude)
            if here[key] == nil { order.append(key) }
            here[key, default: []].append(entry)
        }
        var spots: [MapSpot] = []
        for key in order {
            guard let found = here[key], let first = found.first, let latitude = first.place?.latitude, let longitude = first.place?.longitude else { continue }
            let place: String = first.place?.name ?? ""
            let name: String = found.count == 1 || place.isEmpty ? first.displayName : place
            spots.append(MapSpot(id: key, name: name, coordinate: CLLocationCoordinate2D(latitude: latitude, longitude: longitude), entries: found))
        }
        return spots
    }
}

/// What was paid at one place of the map, when it was more than once.
private struct MapSpotEntries: View {
    @EnvironmentObject private var model: LedgerModel
    let name: String
    let ids: [String]
    var body: some View {
        let entries: [Expense] = ids.compactMap { model.expense(id: $0) }
        List {
            if entries.isEmpty {
                IslandEmptyState(title: tr("记录不存在", "Record not found", "Rekod tidak ditemui"), mood: .sad).listRowBackground(Color.clear)
            }
            ForEach(entries) { entry in
                NavigationLink { ExpenseDetailView(id: entry.id, embeddedInNavigation: true) } label: { ExpenseRow(entry: entry) }
            }
        }
        .yuejiListSurface().navigationTitle(name)
    }
}

struct TravelSpendingMap: View {
    let entries: [Expense]
    @EnvironmentObject private var model: LedgerModel
    @ViewBuilder private func page(_ spot: MapSpot) -> some View {
        if let only = spot.entries.first, spot.entries.count == 1 {
            ExpenseDetailView(id: only.id, embeddedInNavigation: true)
        } else {
            MapSpotEntries(name: spot.name, ids: spot.entries.map(\.id))
        }
    }
    /// The category's sign and what was spent, on a card of its own so the streets never run through the figure.
    private func tag(_ spot: MapSpot) -> some View {
        let category: String = spot.main?.category ?? ""
        let color: Color = model.ledger.categoryTint(category)
        return HStack(spacing: 6) {
            Image(systemName: model.ledger.categorySymbol(category)).font(.caption.weight(.semibold)).foregroundStyle(color)
                .frame(width: 26, height: 26).background(color.opacity(0.16), in: Circle())
            Text(money(spot.total)).font(.footnote.weight(.semibold)).monospacedDigit().foregroundStyle(Color.primary)
            if spot.entries.count > 1 {
                Text(verbatim: "×\(spot.entries.count)").font(.caption.weight(.medium)).monospacedDigit().foregroundStyle(Color.secondary)
            }
        }
        .padding(.leading, 4).padding(.trailing, 10).padding(.vertical, 4)
        .background(IslandTheme.card, in: Capsule())
        .overlay { Capsule().strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5) }
        .shadow(color: Color.black.opacity(0.16), radius: 6, y: 2)
        .padding(5).contentShape(Rectangle())
    }
    var body: some View {
        let located: [MapSpot] = MapSpot.all(entries)
        Map {
            ForEach(located) { spot in
                Annotation(spot.name, coordinate: spot.coordinate) {
                    NavigationLink { page(spot) } label: { tag(spot) }
                }
            }
        }.navigationTitle(tr("消费地图", "Spending map", "Peta belanja")).navigationBarTitleDisplayMode(.inline)
            .overlay {
                if located.isEmpty {
                    IslandEmptyState(title: tr("暂无地点", "No locations", "Tiada lokasi"),
                                     message: tr("记账时加上地点，就会出现在这里。", "Add a place to an entry and it will appear here.", "Tambah lokasi pada rekod dan ia akan muncul di sini."),
                                     mood: .sleepy)
                        .elegantCard(radius: 24)
                        .padding(24)
                }
            }
    }
}
