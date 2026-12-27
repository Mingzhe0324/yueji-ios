import SwiftUI
import UserNotifications

/// The daily reminder. It comes only on days that have nothing written down yet. Each day of the next two weeks has its own
/// request, planned anew whenever the ledger changes. The last of them says that they pause: who has stopped is not
/// reminded for ever.
enum DailyReminder {
    /// Up to 2.1.0 a single repeating request had exactly this name.
    static let prefix = "yueji.daily-reminder"
    static let length = 14
    static let category = "yueji.daily.plain"
    /// The day it asks about, as a number.
    static let dayKey = "reminderDay"

    struct Planned: Equatable {
        let day: Int
        /// After midnight.
        let minutes: Int
        let title: String
        let body: String
        var identifier: String { DailyReminder.identifier(day) }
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
    static func plan(_ days: WrittenDays, now: Date = Date(), minutes: Int = DailyReminder.minutes) -> [Planned] {
        let today: Int = DayNumber.of(now)
        return (today..<(today + length)).compactMap { day in
            guard !days.has(day) else { return nil }
            let words: (title: String, body: String) = day == today + length - 1 ? pause : asking(day)
            let item = Planned(day: day, minutes: minutes, title: words.title, body: words.body)
            return item.date > now ? item : nil
        }
    }
    /// One of four, in turn, so that two evenings never read the same.
    private static func asking(_ day: Int) -> (title: String, body: String) {
        switch ((day % 4) + 4) % 4 {
        case 0:
            return (tr("今天花了什么？", "What did you spend today?", "Apa yang anda belanjakan hari ini?"),
                    tr("几秒钟就记好了。", "It takes a few seconds to write down.", "Hanya beberapa saat untuk dicatat."))
        case 1:
            let weekday: String = DayNumber.noon(day).appFormatted(Date.FormatStyle().weekday(.wide))
            return (tr("记下\(weekday)的消费", LocalizedPhrase("Write down \(weekday)'s spending"), "Catat belanja hari \(weekday)"),
                    tr("记下今天花的，这个月就一目了然。", "Write down what you spent, and the month stays clear.", "Catat belanja anda supaya bulan ini kekal jelas."))
        case 2:
            return (tr("今天有要记的吗？", "Anything to write down today?", "Ada apa-apa untuk dicatat hari ini?"),
                    tr("趁还记得，记下来吧。", "It's quickest while you still remember it.", "Paling cepat semasa anda masih ingat."))
        default:
            return (tr("今天还没有记录", "Nothing is written down today", "Belum ada catatan hari ini"),
                    tr("把今天花的记下来吧。", "Write down what you spent today.", "Catat belanja anda hari ini."))
        }
    }
    private static var pause: (title: String, body: String) {
        (tr("提醒先暂停", "Reminders are paused", "Peringatan dijeda"),
         tr("打开 MoneyTrack，提醒就会继续。", "Open MoneyTrack and they go on.", "Buka MoneyTrack dan ia akan bersambung."))
    }

    // MARK: The requests

    static func request(_ item: Planned) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = item.title
        content.body = item.body
        content.sound = .default
        content.categoryIdentifier = category
        content.userInfo = [dayKey: item.day]
        let trigger = UNCalendarNotificationTrigger(dateMatching: Calendar.app.triggerComponents(for: item.date), repeats: false)
        return UNNotificationRequest(identifier: item.identifier, content: content, trigger: trigger)
    }
    static func isCurrent(_ request: UNNotificationRequest?, _ item: Planned) -> Bool {
        guard let request, let trigger = request.trigger as? UNCalendarNotificationTrigger else { return false }
        let wanted: DateComponents = Calendar.app.triggerComponents(for: item.date), has: DateComponents = trigger.dateComponents
        return request.content.title == item.title && request.content.body == item.body
            && request.content.categoryIdentifier == category
            && has.year == wanted.year && has.month == wanted.month && has.day == wanted.day && has.hour == wanted.hour && has.minute == wanted.minute
    }
    /// Its one answer: a new entry.
    static var categories: Set<UNNotificationCategory> {
        let add = UNNotificationAction(identifier: "add", title: tr("记一笔", "Add entry", "Tambah rekod"), options: [.foreground], icon: UNNotificationActionIcon(systemImageName: "plus"))
        return [UNNotificationCategory(identifier: category, actions: [add], intentIdentifiers: [], options: [])]
    }
    /// What was tapped on it. A tap on the reminder itself only opens the app.
    static func answer(_ action: String) async {
        guard action == "add" else { return }
        UserDefaults.standard.set(["recordID": "new", "kind": IconShortcut.add.rawValue, "action": "view"], forKey: "pendingNotificationDestination")
        await MainActor.run { NotificationCenter.default.post(name: .init("YueJiNotificationDestination"), object: nil) }
    }
}

/// Keeps the requests in line with the ledger. Only the latest call finishes, so an older state never wins over a newer one.
actor ReminderKeeper {
    static let shared = ReminderKeeper()
    private var turn = 0

    func sync(_ days: WrittenDays, now: Date = Date()) async { try? await bringUpToDate(days, now: now) }
    func bringUpToDate(_ days: WrittenDays, now: Date = Date()) async throws {
        turn += 1
        let mine: Int = turn
        let center = UNUserNotificationCenter.current()
        let pending: [UNNotificationRequest] = await center.pendingNotificationRequests().filter { $0.identifier.hasPrefix(DailyReminder.prefix) }
        guard mine == turn else { return }
        guard DailyReminder.enabled else {
            if !pending.isEmpty { center.removePendingNotificationRequests(withIdentifiers: pending.map(\.identifier)) }
            return
        }
        // Before 2.2.0 the time of a repeating reminder could be known to iOS alone.
        let kept = UserDefaults.standard
        if kept.object(forKey: "reminderMinutes") == nil, let old = pending.first(where: { $0.identifier == DailyReminder.prefix })?.trigger as? UNCalendarNotificationTrigger,
           let hour = old.dateComponents.hour, let minute = old.dateComponents.minute { kept.set(hour * 60 + minute, forKey: "reminderMinutes") }
        let wanted: [DailyReminder.Planned] = DailyReminder.plan(days, now: now)
        let names: Set<String> = Set(wanted.map(\.identifier))
        let stale: [String] = pending.map(\.identifier).filter { !names.contains($0) }
        if !stale.isEmpty { center.removePendingNotificationRequests(withIdentifiers: stale) }
        let current: [String: UNNotificationRequest] = Dictionary(pending.map { ($0.identifier, $0) }, uniquingKeysWith: { first, _ in first })
        for item in wanted where !DailyReminder.isCurrent(current[item.identifier], item) {
            guard mine == turn else { return }
            // The same name replaces one that has changed.
            try await center.add(DailyReminder.request(item))
        }
        // One that already came is answered once its day is written down.
        let answered: [String] = await center.deliveredNotifications().map(\.request).filter {
            guard $0.identifier.hasPrefix(DailyReminder.prefix), let day = $0.content.userInfo[DailyReminder.dayKey] as? Int else { return false }
            return days.has(day)
        }.map(\.identifier)
        if !answered.isEmpty { center.removeDeliveredNotifications(withIdentifiers: answered) }
    }
}

/// The next reminder as it will look: the icon the app wears, its words, the day and the time.
struct ReminderPreview: View {
    let item: DailyReminder.Planned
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
                    Text(when).font(.footnote).foregroundStyle(.secondary)
                    Text(item.title).font(.subheadline.weight(.semibold))
                } else {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(item.title).font(.subheadline.weight(.semibold))
                        Spacer(minLength: 0)
                        Text(when).font(.footnote).foregroundStyle(.secondary).monospacedDigit().fixedSize()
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
