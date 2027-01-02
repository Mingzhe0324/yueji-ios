import SwiftUI
import UserNotifications

/// The daily reminder in the moon's own words. It comes only on days that have nothing written down yet, knows how many days
/// there are in a row, and can be answered where it stands. Each of the next two weeks has its own request, planned anew
/// whenever the ledger changes. The last of them says goodbye: who has stopped is not reminded for ever.
enum MoonReminder {
    /// Up to 2.1.0 a single repeating request had exactly this name.
    static let prefix = "yueji.daily-reminder"
    static let length = 14
    static let category = "yueji.daily", withoutStars = "yueji.daily.plain"
    /// The day it asks about, as a number.
    static let dayKey = "reminderDay"

    struct Planned: Equatable {
        let day: Int
        /// After midnight.
        let minutes: Int
        let title: String
        let body: String
        let stars: Bool
        var identifier: String { MoonReminder.identifier(day) }
        var date: Date {
            Calendar.app.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: DayNumber.noon(day)) ?? DayNumber.noon(day)
        }
    }

    static func identifier(_ day: Int) -> String { prefix + "." + DayNumber.text(day) }
    static var enabled: Bool { UserDefaults.standard.bool(forKey: "dailyReminder") }
    static var minutes: Int {
        let kept = UserDefaults.standard
        return kept.object(forKey: "reminderMinutes") == nil ? 21 * 60 : min(1_439, max(0, kept.integer(forKey: "reminderMinutes")))
    }

    // MARK: What it says

    /// What comes in the next two weeks if nothing more is written down.
    static func plan(_ days: WrittenDays, now: Date = Date(), minutes: Int = MoonReminder.minutes, stars: Bool = DailyStars.enabled) -> [Planned] {
        let today: Int = DayNumber.of(now)
        // The first day that still needs an entry: only for this one is it known how many stand in a row before it.
        var open: Int = today
        while days.has(open) { open += 1 }
        let run: Int = days.run(on: open)
        return (today..<(today + length)).compactMap { day in
            guard !days.has(day) else { return nil }
            let words: (title: String, body: String)
            if day == today + length - 1 { words = goodbye }
            else if stars && day == open && run > 1 { words = calling(run) }
            else { words = asking(day, stars: stars) }
            let item = Planned(day: day, minutes: minutes, title: words.title, body: words.body, stars: stars)
            return item.date > now ? item : nil
        }
    }
    /// So many days in a row, and this one would be the next.
    private static func calling(_ run: Int) -> (title: String, body: String) {
        let next: Int = run + 1
        if next == 7 {
            return (tr("再记一天，就是北斗七星", "One more day for the Big Dipper", "Sehari lagi untuk Biduk"),
                    tr("记下今天，七颗星会在夜空里连起来。", "Write down today and your seven stars draw it across the sky.", "Catat hari ini, dan tujuh bintang anda melukisnya di langit."))
        }
        if DailyStars.milestones.contains(next) {
            return (tr("再记一天，就满 \(next) 天", LocalizedPhrase("One more day makes \(next)"), "Sehari lagi genap \(next) hari"),
                    tr("记下今天，你的星星会画出新的图案。", "Write down today and your stars draw something new.", "Catat hari ini, dan bintang anda melukis sesuatu yang baharu."))
        }
        return (tr("已经连续 \(run) 天了！", LocalizedPhrase("\(run) days in a row!"), "\(run) hari berturut-turut!"),
                tr("说说今天，我就点亮第 \(next) 颗星。", LocalizedPhrase("Tell me about today and I'll light star number \(next)."), "Ceritakan tentang hari ini dan saya nyalakan bintang ke-\(next)."))
    }
    /// One of four, in turn, so that two evenings never sound the same.
    private static func asking(_ day: Int, stars: Bool) -> (title: String, body: String) {
        switch ((day % 4) + 4) % 4 {
        case 0:
            return (tr("今天花了什么？", "What did you spend today?", "Apa yang anda belanjakan hari ini?"),
                    stars ? tr("告诉我，今天就有它的星星。", "Tell me, and today gets its star.", "Beritahu saya, dan hari ini mendapat bintangnya.")
                        : tr("几秒钟就记好了。", "It takes a few seconds to write down.", "Hanya beberapa saat untuk dicatat."))
        case 1:
            let weekday: String = DayNumber.noon(day).appFormatted(Date.FormatStyle().weekday(.wide))
            return (tr("\(weekday)过得怎么样？", LocalizedPhrase("How was your \(weekday)?"), "Bagaimana hari \(weekday) anda?"),
                    stars ? tr("记一笔，或者告诉我今天没花钱，都有一颗星。", "Add an entry, or tell me you spent nothing. Both earn a star.", "Tambah rekod, atau beritahu saya anda tidak berbelanja. Kedua-duanya mendapat bintang.")
                        : tr("记下今天花的，这个月就一目了然。", "Write down what you spent, and the month stays clear.", "Catat belanja anda supaya bulan ini kekal jelas."))
        case 2:
            return (tr("今天有要记的吗？", "Anything to write down today?", "Ada apa-apa untuk dicatat hari ini?"),
                    tr("趁还记得，记下来吧。", "It's quickest while you still remember it.", "Paling cepat semasa anda masih ingat."))
        default:
            return (stars ? tr("我给今天留了一颗星", "I kept a star for today", "Saya simpan sebutir bintang untuk hari ini")
                        : tr("今天还没有记录", "Nothing is written down today", "Belum ada catatan hari ini"),
                    tr("把今天花的记下来吧。", "Write down what you spent today.", "Catat belanja anda hari ini."))
        }
    }
    private static var goodbye: (title: String, body: String) {
        (tr("我先安静一阵子", "I'll be quiet for a while", "Saya akan senyap seketika"),
         tr("想记账时打开月记，我就继续提醒你。", "Open YueJi whenever you like, and I'll remind you again.", "Buka YueJi bila-bila masa, dan saya akan mengingatkan anda semula."))
    }

    // MARK: The requests

    static func request(_ item: Planned) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = item.title
        content.body = item.body
        content.sound = LedgerNotifications.automationSound
        content.categoryIdentifier = item.stars ? category : withoutStars
        content.userInfo = [dayKey: item.day]
        let trigger = UNCalendarNotificationTrigger(dateMatching: Calendar.app.triggerComponents(for: item.date), repeats: false)
        return UNNotificationRequest(identifier: item.identifier, content: content, trigger: trigger)
    }
    static func isCurrent(_ request: UNNotificationRequest?, _ item: Planned) -> Bool {
        guard let request, let trigger = request.trigger as? UNCalendarNotificationTrigger else { return false }
        let wanted: DateComponents = Calendar.app.triggerComponents(for: item.date), has: DateComponents = trigger.dateComponents
        return request.content.title == item.title && request.content.body == item.body
            && request.content.categoryIdentifier == (item.stars ? category : withoutStars)
            && has.year == wanted.year && has.month == wanted.month && has.day == wanted.day && has.hour == wanted.hour && has.minute == wanted.minute
    }
    /// Its answers: an entry, or that nothing was spent, which earns the day's star without opening the app.
    static var categories: Set<UNNotificationCategory> {
        let add = UNNotificationAction(identifier: "add", title: StarWords.addIt, options: [.foreground], icon: UNNotificationActionIcon(systemImageName: "plus"))
        let nothing = UNNotificationAction(identifier: "nothing", title: tr("没有花钱", "Nothing spent", "Tiada belanja"), options: [], icon: UNNotificationActionIcon(systemImageName: "star"))
        return [UNNotificationCategory(identifier: category, actions: [add, nothing], intentIdentifiers: [], options: []),
                UNNotificationCategory(identifier: withoutStars, actions: [add], intentIdentifiers: [], options: [])]
    }
    /// What was tapped on it. A tap on the reminder itself only opens the app, where the moon asks the same thing.
    static func answer(_ action: String, day: Int) async {
        switch action {
        case "add":
            UserDefaults.standard.set(["recordID": "new", "kind": IconShortcut.add.rawValue, "action": "view"], forKey: "pendingNotificationDestination")
            await MainActor.run { NotificationCenter.default.post(name: .init("YueJiNotificationDestination"), object: nil) }
        case "nothing":
            let store = LocalStore.shared
            let saved: Ledger? = try? store.change { ledger -> Ledger in
                if !WrittenDays(ledger: ledger).has(day) { ledger.setQuiet(day, true) }
                return ledger
            }
            // Saving it brings the widget and the backup up to date as well.
            if let saved { await MoonReminderKeeper.shared.sync(WrittenDays(ledger: saved)) }
        default: break
        }
    }
}

/// Keeps the requests in line with the ledger. Only the latest call finishes, so an older state never wins over a newer one.
actor MoonReminderKeeper {
    static let shared = MoonReminderKeeper()
    private var turn = 0

    func sync(_ days: WrittenDays, now: Date = Date()) async { try? await bringUpToDate(days, now: now) }
    func bringUpToDate(_ days: WrittenDays, now: Date = Date()) async throws {
        turn += 1
        let mine: Int = turn
        let center = UNUserNotificationCenter.current()
        let pending: [UNNotificationRequest] = await center.pendingNotificationRequests().filter { $0.identifier.hasPrefix(MoonReminder.prefix) }
        guard mine == turn else { return }
        guard MoonReminder.enabled else {
            if !pending.isEmpty { center.removePendingNotificationRequests(withIdentifiers: pending.map(\.identifier)) }
            return
        }
        // Before 2.2.0 the time of a repeating reminder could be known to iOS alone.
        let kept = UserDefaults.standard
        if kept.object(forKey: "reminderMinutes") == nil, let old = pending.first(where: { $0.identifier == MoonReminder.prefix })?.trigger as? UNCalendarNotificationTrigger,
           let hour = old.dateComponents.hour, let minute = old.dateComponents.minute { kept.set(hour * 60 + minute, forKey: "reminderMinutes") }
        let wanted: [MoonReminder.Planned] = MoonReminder.plan(days, now: now)
        let names: Set<String> = Set(wanted.map(\.identifier))
        let stale: [String] = pending.map(\.identifier).filter { !names.contains($0) }
        if !stale.isEmpty { center.removePendingNotificationRequests(withIdentifiers: stale) }
        let current: [String: UNNotificationRequest] = Dictionary(pending.map { ($0.identifier, $0) }, uniquingKeysWith: { first, _ in first })
        for item in wanted where !MoonReminder.isCurrent(current[item.identifier], item) {
            guard mine == turn else { return }
            // The same name replaces one that has changed.
            try await center.add(MoonReminder.request(item))
        }
        // One that already came is answered once its day is written down.
        let answered: [String] = await center.deliveredNotifications().map(\.request).filter {
            guard $0.identifier.hasPrefix(MoonReminder.prefix), let day = $0.content.userInfo[MoonReminder.dayKey] as? Int else { return false }
            return days.has(day)
        }.map(\.identifier)
        if !answered.isEmpty { center.removeDeliveredNotifications(withIdentifiers: answered) }
    }
}

/// The next reminder as it will look: the icon the app wears, the moon's words, the day and the time.
struct ReminderPreview: View {
    let item: MoonReminder.Planned
    @Environment(\.locale) private var uiLocale
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @State private var here = false
    var body: some View {
        let _ = uiLocale.identifier
        let when: String = item.date.appFormatted(Date.FormatStyle().weekday(.abbreviated).hour().minute())
        HStack(alignment: .top, spacing: 12) {
            AppIconPicture(size: 38)
            VStack(alignment: .leading, spacing: 2) {
                if typeSize.isAccessibilitySize {
                    Text(when).font(.footnote).foregroundStyle(IslandTheme.quiet)
                    Text(item.title).font(.subheadline.weight(.semibold))
                } else {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(item.title).font(.subheadline.weight(.semibold))
                        Spacer(minLength: 0)
                        Text(when).font(.footnote).foregroundStyle(IslandTheme.quiet).monospacedDigit().fixedSize()
                    }
                }
                Text(item.body).font(.subheadline)
            }
            .fixedSize(horizontal: false, vertical: true)
            .contentTransition(.opacity)
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        // It drops in from above, as a notification does.
        .scaleEffect(here ? 1 : 0.94, anchor: .top)
        .offset(y: here ? 0 : -18)
        .opacity(here ? 1 : 0)
        .animation(reduceMotion ? nil : .smooth(duration: 0.3), value: item)
        .onAppear {
            guard !reduceMotion, ElegantMotion.enabled else { here = true; return }
            withAnimation(.spring(duration: 0.5, bounce: 0.28).delay(0.18)) { here = true }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("notifications.preview")
    }
}
