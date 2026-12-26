import SwiftUI
import UIKit

/// What a long press on the app's icon offers: a new entry and the first three shortcuts chosen for the Overview, one tap
/// instead of three. The four named here are also what the wide widget's buttons open.
enum IconShortcut: String, CaseIterable {
    case add, income, transfer, scan
    private static let prefix = "yueji."
    /// False while iOS still shows a window that a version from before the shortcuts had opened: it keeps that window
    /// through an update, with nobody listening, until the app is closed in the app switcher once.
    static var listening = false
    /// iOS shows four: a new entry, then what stands first on the Overview, with the same names and signs.
    static func items(stored: String) -> [UIApplicationShortcutItem] {
        let own: [UIApplicationShortcutItem] = HomeShortcut.chosen(stored).prefix(3).map { shortcut in
            // A receipt has its own link, which the widget uses as well.
            let name: String = shortcut == .tool(.receipt) ? scan.rawValue : shortcut.id
            return item(name, title: shortcut.name, symbol: shortcut.symbol)
        }
        return [item(add.rawValue, title: tr("记一笔", "New entry", "Rekod baharu"), symbol: "plus")] + own
    }
    static var items: [UIApplicationShortcutItem] { items(stored: UserDefaults.standard.string(forKey: HomeShortcut.key) ?? "") }
    private static func item(_ name: String, title: String, symbol: String) -> UIApplicationShortcutItem {
        UIApplicationShortcutItem(type: prefix + name, localizedTitle: title, localizedSubtitle: nil,
                                  icon: UIApplicationShortcutIcon(systemImageName: symbol), userInfo: nil)
    }
    /// The page one of them leads to, as a notification would name it.
    static func destination(_ type: String) -> [String: String]? {
        guard type.hasPrefix(prefix) else { return nil }
        let name = String(type.dropFirst(prefix.count))
        if let shortcut = IconShortcut(rawValue: name) { return ["recordID": "new", "kind": shortcut.rawValue, "action": "view"] }
        return HomeShortcut(id: name) == nil ? nil : ["recordID": name, "kind": HomeShortcut.destination, "action": "view"]
    }
    /// Waits until the app is ready, like a tapped notification does.
    @discardableResult static func open(_ item: UIApplicationShortcutItem) -> Bool {
        guard let target = destination(item.type) else { return false }
        UserDefaults.standard.set(target, forKey: "pendingNotificationDestination")
        DispatchQueue.main.async { NotificationCenter.default.post(name: .init("YueJiNotificationDestination"), object: nil) }
        return true
    }
}

/// SwiftUI runs the app; this only hears which shortcut started it.
final class YueJiAppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, configurationForConnecting connectingSceneSession: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        if let item = options.shortcutItem { IconShortcut.open(item) }
        let scene = UISceneConfiguration(name: connectingSceneSession.configuration.name, sessionRole: connectingSceneSession.role)
        if connectingSceneSession.role == .windowApplication { scene.delegateClass = IconShortcutScene.self }
        return scene
    }
}

/// And this which one was tapped while the app was already open, or after iOS had closed it in the background: a window
/// it remembers connects again without asking for a configuration. Hearing the same shortcut twice opens one form.
final class IconShortcutScene: NSObject, UIWindowSceneDelegate {
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        IconShortcut.listening = true
        if let item = connectionOptions.shortcutItem { IconShortcut.open(item) }
    }
    func windowScene(_ windowScene: UIWindowScene, performActionFor shortcutItem: UIApplicationShortcutItem, completionHandler: @escaping (Bool) -> Void) {
        completionHandler(IconShortcut.open(shortcutItem))
    }
    /// Renewed each time the app is left, so they are the shortcuts and the language chosen in the app.
    func sceneWillResignActive(_ scene: UIScene) { UIApplication.shared.shortcutItems = IconShortcut.items }
}
