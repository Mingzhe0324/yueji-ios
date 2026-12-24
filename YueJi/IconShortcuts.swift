import SwiftUI
import UIKit

/// What a long press on the app's icon offers: the things the app is opened for most, one tap instead of three.
enum IconShortcut: String, CaseIterable {
    case add, income, transfer, scan
    private static let prefix = "yueji."
    /// False while iOS still shows a window that a version from before the shortcuts had opened: it keeps that window
    /// through an update, with nobody listening, until the app is closed in the app switcher once.
    static var listening = false
    private var title: String {
        switch self {
        case .add: return tr("记一笔", "New entry", "Rekod baharu")
        case .income: return tr("记收入", "Income", "Pendapatan")
        case .transfer: return tr("转账", "Transfer", "Pindah wang")
        case .scan: return tr("扫描收据", "Scan receipt", "Imbas resit")
        }
    }
    /// The same symbols as the round buttons on the Overview.
    private var symbol: String {
        switch self {
        case .add: return "plus"
        case .income: return "arrow.down.left"
        case .transfer: return "arrow.left.arrow.right"
        case .scan: return "doc.viewfinder"
        }
    }
    static var items: [UIApplicationShortcutItem] {
        allCases.map { shortcut in
            UIApplicationShortcutItem(type: prefix + shortcut.rawValue, localizedTitle: shortcut.title, localizedSubtitle: nil,
                                      icon: UIApplicationShortcutIcon(systemImageName: shortcut.symbol), userInfo: nil)
        }
    }
    /// Waits until the app is ready, like a tapped notification does.
    @discardableResult static func open(_ item: UIApplicationShortcutItem) -> Bool {
        guard item.type.hasPrefix(prefix), let shortcut = IconShortcut(rawValue: String(item.type.dropFirst(prefix.count))) else { return false }
        UserDefaults.standard.set(["recordID": "new", "kind": shortcut.rawValue, "action": "view"], forKey: "pendingNotificationDestination")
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
    /// Renewed each time the app is left, so the names are in the language chosen in the app.
    func sceneWillResignActive(_ scene: UIScene) { UIApplication.shared.shortcutItems = IconShortcut.items }
}
