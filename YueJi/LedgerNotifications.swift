import Foundation
import UserNotifications
import UIKit
import PhotosUI

enum AutomaticNoticeMode: String, CaseIterable, Identifiable {
    case every, daily, attention
    var id: String { rawValue }
    var title: String {
        switch self {
        case .every: return tr("每笔通知", "Every entry", "Setiap rekod")
        case .daily: return tr("每日摘要", "Daily summary", "Ringkasan harian")
        case .attention: return tr("只提醒待处理", "Only needs attention", "Hanya perlu tindakan")
        }
    }
    func deliversImmediately(recorded: Bool) -> Bool { !recorded || self == .every }
}

final class LedgerNotifications: NSObject, UNUserNotificationCenterDelegate {
    static let shared = LedgerNotifications()
    static let dailyID = "yueji.daily-reminder"
    static let automationSoundName = "YueJiMoonDrop.wav"
    static let incomingSoundName = "YueJiIncoming.wav"
    static let outgoingSoundName = "YueJiOutgoing.wav"
    static func soundName(for direction: AutomationNotificationSound) -> String {
        switch direction {
        case .incoming: return incomingSoundName
        case .outgoing: return outgoingSoundName
        case .neutral: return automationSoundName
        }
    }
    static func systemSound(for direction: AutomationNotificationSound) -> UNNotificationSound {
        let name = soundName(for: direction)
        // Standalone bundle resources: iOS plays them even when the app is not open.
        guard Bundle.main.url(forResource: String(name.dropLast(4)), withExtension: "wav") != nil else { return .default }
        return UNNotificationSound(named: UNNotificationSoundName(rawValue: name))
    }
    static var automationSound: UNNotificationSound { systemSound(for: .neutral) }
    static func registerActions() {
        let view = UNNotificationAction(identifier: "view", title: tr("查看账目", "View record", "Lihat rekod"), options: [.foreground])
        let edit = UNNotificationAction(identifier: "edit", title: tr("编辑账目", "Edit entry", "Edit rekod"), options: [.foreground])
        let review = UNNotificationAction(identifier: "review", title: tr("确认用途", "Review purpose", "Semak tujuan"), options: [.foreground])
        UNUserNotificationCenter.current().setNotificationCategories([
            UNNotificationCategory(identifier: "yueji.expense", actions: [view, edit], intentIdentifiers: [], options: []),
            UNNotificationCategory(identifier: "yueji.review", actions: [review], intentIdentifiers: [], options: [])
        ])
    }
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler completionHandler: @escaping () -> Void) {
        let info = response.notification.request.content.userInfo
        // Renewal reminders open their schedule ("recurring").
        guard response.actionIdentifier != UNNotificationDismissActionIdentifier,
              let recordID = info["recordID"] as? String, let kind = info["recordKind"] as? String,
              ["expense", "notice", "recurring", "summary", "review", "friend", "shopping"].contains(kind), !recordID.isEmpty else { completionHandler(); return }
        let target = ["recordID": recordID, "kind": kind, "action": response.actionIdentifier]
        UserDefaults.standard.set(target, forKey: "pendingNotificationDestination")
        DispatchQueue.main.async { NotificationCenter.default.post(name: .init("YueJiNotificationDestination"), object: nil) }
        completionHandler()
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification, withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        let content = notification.request.content
        let notice = ForegroundLedgerNotice(title: content.title, message: content.body, userInfo: content.userInfo)
        DispatchQueue.main.async {
            // Native pickers, sharing and alerts can cover the SwiftUI overlay.
            if Self.systemScreenCoversBanners() {
                completionHandler([.banner, .sound, .list]); return
            }
            NotificationCenter.default.post(name: .init("YueJiForegroundNotice"), object: notice)
            completionHandler([.sound, .list])
        }
        // Only foreground presentation is custom. Background/lock-screen alerts stay native.
    }
    @MainActor static func requiresSystemBanner(_ controller: UIViewController) -> Bool {
        if controller is PHPickerViewController || controller is UIDocumentPickerViewController ||
            controller is UIActivityViewController || controller is UIImagePickerController || controller is UIAlertController { return true }
        return controller.children.contains { $0.viewIfLoaded?.window != nil && requiresSystemBanner($0) }
    }
    @MainActor private static func systemScreenCoversBanners() -> Bool {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .filter { $0.activationState == .foregroundActive }
        guard var current = scenes.flatMap(\.windows).first(where: \.isKeyWindow)?.rootViewController else { return true }
        while let presented = current.presentedViewController, !presented.isBeingDismissed { current = presented }
        return requiresSystemBanner(current)
    }
    static func configure(daily: Bool, results: Bool, hour: Int, minute: Int, budgetAlerts: Bool = false) async throws {
        let center = UNUserNotificationCenter.current()
        if daily || results || budgetAlerts {
            guard try await center.requestAuthorization(options: [.alert, .sound]) else {
                throw reviewError("通知未获允许，请到 iPhone 设置开启月记通知。", "Notifications are not allowed. Enable YueJi notifications in iPhone Settings.", "Notifikasi tidak dibenarkan. Aktifkan notifikasi YueJi dalam Tetapan iPhone.")
            }
        }
        if daily {
            try await center.add(dailyReminderRequest(hour: hour, minute: minute))
        } else { center.removePendingNotificationRequests(withIdentifiers: [dailyID]) }
        let defaults = UserDefaults.standard
        defaults.set(daily, forKey: "dailyReminder"); defaults.set(results, forKey: "automationNotifications")
        if !results { center.removePendingNotificationRequests(withIdentifiers: ["yueji.automatic.summary"]) }
        defaults.set(hour * 60 + minute, forKey: "reminderMinutes")
        defaults.set(dailyReminderVersion, forKey: "dailyReminderVersion")

    }
    private static func dailyReminderRequest(hour: Int, minute: Int) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = tr("今天的消费记好了吗？", "Have you recorded today's spending?", "Sudah rekod belanja hari ini?")
        content.body = tr("打开月记，补上今天的消费，也检查自动记账有没有遗漏。", "Open YueJi to record today's spending and check for missing automatic entries.", "Buka YueJi untuk merekod belanja hari ini dan semak rekod automatik yang terlepas.")
        content.sound = LedgerNotifications.automationSound
        var components = DateComponents(); components.hour = hour; components.minute = minute
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: true)
        return UNNotificationRequest(identifier: dailyID, content: content, trigger: trigger)
    }
    /// The build and language the pending daily reminder was scheduled with.
    private static var dailyReminderVersion: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "") + "|" + AppLanguage.code + "|no-attachments-v1"
    }
    /// Replace saved reminder content after a build, language or presentation change.
    /// The presentation version also removes old attachments when the build number is unchanged.
    /// Keep the user's existing time; the same identifier replaces the pending request.
    static func refreshDailyReminder() async {
        let defaults = UserDefaults.standard
        let version = dailyReminderVersion
        guard defaults.string(forKey: "dailyReminderVersion") != version else { return }
        let center = UNUserNotificationCenter.current()
        if let pending = await center.pendingNotificationRequests().first(where: { $0.identifier == dailyID }),
           let trigger = pending.trigger as? UNCalendarNotificationTrigger,
           let hour = trigger.dateComponents.hour, let minute = trigger.dateComponents.minute {
            // Try again on the next activation if iOS refuses it now.
            do { try await center.add(dailyReminderRequest(hour: hour, minute: minute)) } catch { return }
        }
        defaults.set(version, forKey: "dailyReminderVersion")
    }
    static func prepareAutomaticResultsAuthorization() async {
        // Requested migration: enable system result alerts once on this update.
        // Subsequent user changes remain respected.
        if !UserDefaults.standard.bool(forKey: "automaticSystemAlertsBuild65") {
            if UserDefaults.standard.object(forKey: "automationNotifications") == nil {
                UserDefaults.standard.set(true, forKey: "automationNotifications")
            }
            UserDefaults.standard.set(true, forKey: "automaticSystemAlertsBuild65")
        }
        UserDefaults.standard.register(defaults: ["automationNotifications": true])
        guard UserDefaults.standard.bool(forKey: "automationNotifications") else { return }
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        if settings.authorizationStatus == .notDetermined {
            _ = try? await center.requestAuthorization(options: [.alert, .sound])
        }
    }
    static func result(title: String, body: String, expenseID: String? = nil, noticeID: String? = nil, deliveryID: String? = nil, sound: AutomationNotificationSound = .neutral) async {
        UserDefaults.standard.register(defaults: ["automationNotifications": true])
        guard UserDefaults.standard.bool(forKey: "automationNotifications") else {
            saveResultDelivery(tr("自动记账结果通知开关已关闭。", "Automatic recording notifications are turned off.", "Notifikasi hasil rekod automatik dimatikan."))
            return
        }
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else {
            saveResultDelivery(tr("系统通知未获允许，请在 iPhone 设置 → 通知 → 月记开启。", "Notifications are not allowed. Enable them in iPhone Settings → Notifications → YueJi.", "Notifikasi tidak dibenarkan. Aktifkan dalam Tetapan iPhone → Notifikasi → YueJi."))
            return
        }
        let mode = AutomaticNoticeMode(rawValue: UserDefaults.standard.string(forKey: "automaticNoticeMode") ?? "every") ?? .every
        if !mode.deliversImmediately(recorded: expenseID != nil) {
            if mode == .daily {
                let content = UNMutableNotificationContent()
                content.title = tr("月记 · 记账摘要", "YueJi · Recording summary", "YueJi · Ringkasan rekod")
                content.body = tr("已有自动记录的账目，打开查看明细与待核对事项。", "Automatic entries are ready. Open to view entries and anything needing review.", "Rekod automatik tersedia. Buka untuk melihat rekod dan perkara untuk disemak.")
                content.sound = automationSound
                content.userInfo = ["recordID": "daily", "recordKind": "summary"]
                let defaults = UserDefaults.standard
                let minutes = defaults.object(forKey: "reminderMinutes") == nil ? 1260 : defaults.integer(forKey: "reminderMinutes")
                let calendar = Calendar.current
                let next = calendar.nextDate(after: Date(), matching: DateComponents(hour: minutes / 60, minute: minutes % 60), matchingPolicy: .nextTime) ?? Date().addingTimeInterval(86400)
                let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: next)
                // One pending summary, replaced by subsequent successful entries; never rewrite money.
                do { try await center.add(UNNotificationRequest(identifier: "yueji.automatic.summary", content: content, trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false))) }
                catch { saveResultDelivery(error.localizedDescription); return }
            }
            saveResultDelivery(mode.title)
            return
        }
        let content = UNMutableNotificationContent(); content.title = title; content.body = UserDefaults.standard.bool(forKey: "hideNotificationDetails") ? tr("请打开月记查看处理结果。", "Open YueJi to view the result.", "Buka YueJi untuk melihat hasil.") : body; content.sound = systemSound(for: sound)
        registerActions()
        // Recorded results get a check; records needing review a gentle alert.
        if let expenseID {
            content.categoryIdentifier = "yueji.expense"
            content.userInfo = ["recordID": expenseID, "recordKind": "expense"]
        } else if let noticeID {
            content.categoryIdentifier = "yueji.review"
            content.userInfo = ["recordID": noticeID, "recordKind": "notice"]
        }
        // Notification failure must never roll back or retry a successfully recorded payment.
        let request = UNNotificationRequest(identifier: "yueji.result." + (deliveryID ?? UUID().uuidString), content: content, trigger: nil)
        do {
            // Retry a rejected submission once, with the same identifier. Never retry the ledger write here.
            do { try await center.add(request) }
            catch { try await center.add(request) }
            saveResultDelivery(settings.authorizationStatus == .provisional
                ? tr("已交给 iOS（临时授权，可能静默送达）；请开启横幅与声音。", "Sent to iOS with provisional permission; delivery may be silent. Enable banners and sounds.", "Dihantar ke iOS dengan kebenaran sementara; mungkin dihantar tanpa bunyi. Aktifkan sepanduk dan bunyi.")
                : tr("已交给 iOS；实际横幅、声音和锁屏显示受系统通知设置及专注模式控制。", "Sent to iOS. Banners, sounds and lock-screen display depend on notification and Focus settings.", "Dihantar ke iOS. Sepanduk, bunyi dan paparan skrin kunci bergantung pada tetapan notifikasi dan Fokus."))
        } catch { saveResultDelivery(tr("系统通知提交失败：", "Unable to submit notification: ", "Tidak dapat menghantar notifikasi: ") + error.localizedDescription) }
    }
    private static func saveResultDelivery(_ message: String) {
        UserDefaults.standard.set(message, forKey: "lastAutomaticNotificationStatus")
        UserDefaults.standard.set(Date(), forKey: "lastAutomaticNotificationDate")
    }
}

// Current-month, net personal spending only. No alert for historical backfills.
struct BudgetAlertCandidate {
    let month: String
    let spent: Int
    let budget: Int
    static func make(ledger: Ledger, now: Date = Date(), percent: Int = 100) -> BudgetAlertCandidate? {
        let key = monthKey(now)
        // Base budget plus the income the person added to this month.
        let budget = ledger.monthlyBudget(key).total
        guard budget > 0 else { return nil }
        let spent = ledger.dailyBudgetSpending(in: now)
        guard (1...200).contains(percent), spent * 100 >= budget * percent else { return nil }
        return BudgetAlertCandidate(month: key, spent: spent, budget: budget)
    }
}

actor BudgetAlertService {
    static let shared = BudgetAlertService()
    private var checking = false
    private static func percent(_ defaults: UserDefaults) -> Int {
        defaults.object(forKey: "budgetAlertPercent") == nil ? 100 : min(200, max(1, defaults.integer(forKey: "budgetAlertPercent")))
    }
    func check() async {
        guard !checking else { return }
        checking = true
        defer { checking = false }
        let defaults = UserDefaults.standard
        guard defaults.bool(forKey: "budgetAlerts"),
              let ledger = try? LocalStore.shared.read(),
              let candidate = BudgetAlertCandidate.make(ledger: ledger, percent: Self.percent(defaults)) else { return }
        let key = "budgetAlertSent." + candidate.month
        guard !defaults.bool(forKey: key) else { return }
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        guard defaults.bool(forKey: "budgetAlerts"),
              settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else { return }
        let content = UNMutableNotificationContent()
        content.title = tr("已达到预算提醒比例", "Budget alert threshold reached", "Ambang peringatan bajet dicapai")
        content.body = defaults.bool(forKey: "hideNotificationDetails")
            ? tr("打开月记查看本月预算。", "Open YueJi to review your budget.", "Buka YueJi untuk menyemak bajet.")
            : tr("个人消费：", "Personal spending: ", "Belanja peribadi: ") + money(candidate.spent)
                + tr("；预算：", "; budget: ", "; bajet: ") + money(candidate.budget)
        content.sound = LedgerNotifications.automationSound
        do {
            try await center.add(UNNotificationRequest(identifier: "yueji.budget." + candidate.month, content: content, trigger: nil))
            defaults.set(true, forKey: key)
        } catch { /* Retry at a later check; a notification error never changes a payment. */ }
    }
}
