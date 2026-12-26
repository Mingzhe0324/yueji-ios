import SwiftUI
import UIKit
import AuthenticationServices
import CryptoKit
import Security
import UserNotifications
import PhotosUI
import ImageIO

@MainActor final class CloudAccount: ObservableObject {
    static let shared = CloudAccount()
    @Published private(set) var loaded = false
    @Published private(set) var signedIn = false
    @Published private(set) var signInPresentationID = UUID()
    @Published private(set) var needsSignInAgain = false
    @Published private(set) var changingAccount = false
    @Published private(set) var email = ""
    @Published private(set) var busy = false
    @Published private(set) var message = ""
    @Published private(set) var link: CloudLink?
    @Published private(set) var conflict: CloudConflict?
    @Published private(set) var codeSent = false
    @Published private(set) var resettingPassword = false
    private var verificationType = "signup"
    private var recoverySession: CloudSession?
    @Published private(set) var dirty = false
    @Published private(set) var lastSyncFailed = false
    @Published private(set) var cloudRestored = UUID()
    @Published var usingLocal = false
    private var session: CloudSession?
    private var service: SupabaseCloudService?
    private let synchronizer = CloudSynchronizer()
    private var pending: Task<Void, Never>?
    private var resyncRequested = false
    private var initializationFailed = false
    private var initializing = false
    private let googleBrowser = GoogleAccountBrowser()
    private let played: String = UserDefaults.standard.string(forKey: "previewCloud") ?? ""
    init() { if !played.isEmpty { pretend() } }
    private func pretend() {
        loaded = true
        if played == "off" || played == "out" { return }
        email = "lina.tan@example.com"
        if played == "code" { codeSent = true; message = "A code is on its way to your email."; return }
        let user: UUID = UUID(uuidString: "11111111-1111-4111-8111-111111111111") ?? UUID()
        UserDefaults.standard.set(UserDefaults.standard.string(forKey: "previewName") ?? "Lina", forKey: "accountProfile.name." + user.uuidString)
        signedIn = true; usingLocal = true
        link = CloudLink(userID: user, server: "https://example.com", revision: 4, fingerprint: played == "waiting" ? nil : "same", lastSync: Date().addingTimeInterval(-2_820))
        dirty = played == "waiting" || played == "conflict"
        busy = played == "busy"
        if played == "failed" { lastSyncFailed = true; message = "The Internet connection appears to be offline." }
        if played == "conflict" {
            conflict = CloudConflict(localFingerprint: "a", remoteFingerprint: "b", remoteRevision: 5, localCount: 214, remoteCount: 198, remoteDate: "2026-12-23T09:14:07.551+00:00")
            message = CloudFailure.conflict.localizedDescription
        }
    }
    var configured: Bool { (!played.isEmpty && played != "off") || CloudConfiguration.bundled != nil }
    var canEnter: Bool {
        guard loaded, !initializationFailed, !changingAccount else { return false }
        if signedIn, link != nil { return true }
        if signedIn, usingLocal { return true }
        return link == nil && (!configured || usingLocal)
    }
    var status: String {
        if !configured { return tr("云端尚未启用", "Cloud is not enabled", "Awan belum diaktifkan") }
        if !signedIn { return tr("登录后保留账本", "Sign in to keep your ledger", "Log masuk untuk menyimpan lejar") }
        if conflict != nil { return tr("需要选择保留的账本", "Choose a ledger to keep", "Pilih lejar untuk dikekalkan") }
        if lastSyncFailed { return tr("同步需要重试", "Sync needs retrying", "Penyegerakan perlu dicuba semula") }
        if dirty { return tr("有更改等待同步", "Changes waiting to sync", "Perubahan menunggu penyegerakan") }
        if link?.fingerprint == nil { return tr("正在准备账号账本", "Preparing account ledger", "Menyediakan lejar akaun") }
        return tr("账本已同步", "Ledger synced", "Lejar disegerakkan")
    }
    func initialize() async {
        guard !loaded, !initializing else { return }
        initializing = true; defer { initializing = false }
        // No network is needed to open a previously synced account's local ledger.
        do {
            link = try await synchronizer.localLink()
            try CloudInstallation.prepare(cloudConfigured: configured, hasExistingLink: link != nil,
                                          clearCredentials: CloudCredentials.clear)
            if let config = CloudConfiguration.bundled, let credential = try CloudCredentials.read(),
               credential.server == config.server,
               link == nil || link!.accepts(userID: credential.session.user.id, server: credential.server) {
                session = credential.session; signedIn = true; email = credential.session.user.email ?? ""
                service = SupabaseCloudService(configuration: config, session: credential.session)
                // A ledger that won't open is not an account problem: the app still opens, on its recovery screen.
                if let link { dirty = (try? await synchronizer.needsUpload(comparedTo: link)) ?? true }
            }
        } catch { initializationFailed = true; message = error.localizedDescription }
        loaded = true
        if signedIn { await sync() }
    }
    private func connectedService() throws -> SupabaseCloudService {
        if let service { return service }
        guard let configuration = CloudConfiguration.bundled else { throw CloudFailure.configuration }
        let value = SupabaseCloudService(configuration: configuration)
        service = value
        return value
    }
    /// A sync holds the session for a second or two after each change. Wait for it, rather than telling a
    /// signed-in person that their session expired.
    private func waitForSync() async throws {
        var waits: Int = 0
        while busy && signedIn && waits < 100 {
            try await Task.sleep(for: .milliseconds(200))
            waits += 1
        }
        if busy && signedIn { throw CloudFailure.connection }
    }
    func assistant(mode: String, text: String, categories: [String], merchant: String = "") async throws -> Data {
        if YueJiAI.usesApple(for: .category) {
            let store = LocalStore.shared
            guard mode == "classify", !changingAccount, store.isActive else { throw CloudFailure.invalidResponse }
            let data = try await YueJiAI.classify(text: text, merchant: merchant, categories: categories)
            try Task.checkCancellation()
            guard YueJiAI.usesApple(for: .category), !changingAccount, store.isActive else { throw CancellationError() }
            return data
        }
        try await waitForSync()
        guard signedIn, !changingAccount, !busy, let current = session else { throw CloudFailure.session }
        let api = try connectedService()
        let data: Data
        do { data = try await api.assistant(mode: mode, text: text, categories: categories, merchant: merchant) }
        catch CloudFailure.session {
            let refreshed = try await api.refresh()
            guard session?.user.id == current.user.id, signedIn, !changingAccount, !YueJiAI.usesApple(for: .category) else { throw CloudFailure.session }
            try CloudCredentials.save(CloudCredential(server: api.configuration.server, session: refreshed))
            session = refreshed
            data = try await api.assistant(mode: mode, text: text, categories: categories, merchant: merchant)
        }
        try Task.checkCancellation()
        guard session?.user.id == current.user.id, signedIn, !changingAccount, !YueJiAI.usesApple(for: .category) else { throw CloudFailure.session }
        return data
    }
    var researchHistoryScope: String? {
        if let scope = UserDefaults.standard.string(forKey: "previewScope") { return scope }
        guard signedIn, !changingAccount, let session, let config = CloudConfiguration.bundled else { return nil }
        return config.server + ":" + String(describing: session.user.id)
    }
    func askStockQuestion(_ question: String, history: [StockChatMessage], language: String) async throws -> Data {
        try await waitForSync()
        guard signedIn, !changingAccount, !busy, let current = session else { throw CloudFailure.session }
        let api = try connectedService()
        let data: Data
        do { data = try await api.askStockQuestion(question, history: history, language: language) }
        catch CloudFailure.session {
            let refreshed = try await api.refresh()
            guard session?.user.id == current.user.id, signedIn, !changingAccount else { throw CancellationError() }
            try CloudCredentials.save(CloudCredential(server: api.configuration.server, session: refreshed))
            session = refreshed
            data = try await api.askStockQuestion(question, history: history, language: language)
        }
        try Task.checkCancellation()
        guard session?.user.id == current.user.id, signedIn, !changingAccount else { throw CancellationError() }
        return data
    }
    func checkInvestmentCoverage() async throws -> Data {
        try await waitForSync()
        guard signedIn, !changingAccount, !busy, let current = session else { throw CloudFailure.session }
        let api = try connectedService()
        let data: Data
        do { data = try await api.checkInvestmentCoverage() }
        catch CloudFailure.session {
            let refreshed = try await api.refresh()
            guard session?.user.id == current.user.id, signedIn, !changingAccount else { throw CancellationError() }
            try CloudCredentials.save(CloudCredential(server: api.configuration.server, session: refreshed))
            session = refreshed
            data = try await api.checkInvestmentCoverage()
        }
        try Task.checkCancellation()
        guard session?.user.id == current.user.id, signedIn, !changingAccount else { throw CancellationError() }
        return data
    }
    func researchStock(symbols: [String], imported: StockResearchImport? = nil) async throws -> Data {
        try await waitForSync()
        guard signedIn, !changingAccount, !busy, let current = session else { throw CloudFailure.session }
        let api = try connectedService()
        let data: Data
        do { data = try await api.researchStock(symbols: symbols, imported: imported) }
        catch CloudFailure.session {
            let refreshed = try await api.refresh()
            guard session?.user.id == current.user.id, signedIn, !changingAccount else { throw CancellationError() }
            try CloudCredentials.save(CloudCredential(server: api.configuration.server, session: refreshed))
            session = refreshed
            data = try await api.researchStock(symbols: symbols, imported: imported)
        }
        try Task.checkCancellation()
        guard session?.user.id == current.user.id, signedIn, !changingAccount else { throw CancellationError() }
        return data
    }
    func recognizeReceipt(image: Data, transaction: Bool = false) async throws -> Data {
        // Transaction mode is explicitly requested by the Gemini screenshot button.
        guard transaction || !YueJiAI.usesApple(for: .receipt) else { throw CancellationError() }
        try await waitForSync()
        guard signedIn, !changingAccount, !busy, let current = session else { throw CloudFailure.session }
        let api = try connectedService()
        do {
            let data = try await api.recognizeReceipt(image: image, transaction: transaction)
            try Task.checkCancellation()
            guard transaction || !YueJiAI.usesApple(for: .receipt), session?.user.id == current.user.id, signedIn, !changingAccount else { throw CancellationError() }
            return data
        }
        catch CloudFailure.session {
            let refreshed = try await api.refresh()
            guard transaction || !YueJiAI.usesApple(for: .receipt) else { throw CancellationError() }
            guard session?.user.id == current.user.id, signedIn, !changingAccount else { throw CloudFailure.session }
            try CloudCredentials.save(CloudCredential(server: api.configuration.server, session: refreshed))
            session = refreshed
            let data = try await api.recognizeReceipt(image: image, transaction: transaction)
            try Task.checkCancellation()
            guard transaction || !YueJiAI.usesApple(for: .receipt), session?.user.id == current.user.id, signedIn, !changingAccount else { throw CancellationError() }
            return data
        }
    }
    func checkConnection() async {
        guard !busy else { return }
        busy = true; defer { finishWork() }
        do {
            try await connectedService().checkConnection()
            message = tr("账号服务和账本数据库连接正常。", "Account service and ledger database are reachable.", "Perkhidmatan akaun dan pangkalan data lejar boleh dicapai.")
        } catch { report(error) }
    }
    func verify(code: String) async {
        guard !busy, codeSent else { return }
        busy = true; defer { finishWork() }
        do {
            let api = try connectedService()
            let value = try await api.verify(email: email, code: code.trimmingCharacters(in: .whitespacesAndNewlines), type: verificationType)
            if verificationType == "recovery" {
                recoverySession = value; resettingPassword = true; codeSent = false; message = ""
            } else { try await accept(value, api: api) }
        } catch { await reloadLink(); report(error) }
    }
    private func accept(_ value: CloudSession, api: SupabaseCloudService) async throws {
        let config = api.configuration
        changingAccount = true
        defer { changingAccount = false }
        let target = try LocalStore.accountStore(userID: value.user.id, server: config.server)
        let switched = target.folder != LocalStore.shared.folder
        try CloudCredentials.save(CloudCredential(server: config.server, session: value))
        if switched {
            AutoBackup.turnOff()
            UNUserNotificationCenter.current().removeAllPendingNotificationRequests()
            UNUserNotificationCenter.current().removeAllDeliveredNotifications()
        }
        LocalStore.activate(target)
        link = try target.cloudLink()
        conflict = nil; dirty = false; lastSyncFailed = false
        await api.use(value)
        session = value; signedIn = true; codeSent = false; email = value.user.email ?? email
        needsSignInAgain = false
        recoverySession = nil; resettingPassword = false
        initializationFailed = false; usingLocal = false
        try await synchronize(api, refresh: false)
        signInPresentationID = UUID()
    }
    func signInWithGoogle() async {
        guard !busy else { return }
        busy = true; defer { finishWork() }
        do {
            let api = try connectedService()
            try await api.checkGoogleProvider()
            let config = api.configuration
            let result = try await googleBrowser.authorize(server: config.server)
            let value = try await api.exchangeGoogleCode(result.code, verifier: result.verifier)
            try await accept(value, api: api)
        } catch is CancellationError { }
        catch { await reloadLink(); report(error) }
    }
    func authenticate(address: String, password: String, confirmation: String, creating: Bool) async {
        guard !busy else { return }
        busy = true; defer { finishWork() }
        do {
            let address = address.trimmingCharacters(in: .whitespacesAndNewlines)
            guard address.contains("@"), !password.isEmpty else { throw CloudFailure.credentials }
            if creating { guard password.count >= 8, password == confirmation else { throw CloudFailure.password } }
            let api = try connectedService()
            try await api.checkConnection()
            if creating {
                if let value = try await api.signUp(email: address, password: password) {
                    try await accept(value, api: api)
                } else {
                    email = address; verificationType = "signup"; codeSent = true
                    message = tr("请查收注册验证码。若邮箱已有账号，请返回登录或重设密码。", "Check for your signup code. If you already have an account, sign in or reset your password.", "Semak kod pendaftaran. Jika sudah ada akaun, log masuk atau tetapkan semula kata laluan.")
                }
            } else {
                let value = try await api.signIn(email: address, password: password)
                try await accept(value, api: api)
            }
        } catch { await reloadLink(); report(error) }
    }
    func requestPasswordReset(address: String) async {
        guard !busy else { return }
        busy = true; defer { finishWork() }
        do {
            let address = address.trimmingCharacters(in: .whitespacesAndNewlines)
            guard address.contains("@") else { throw CloudFailure.email }
            try await connectedService().recover(email: address)
            email = address; verificationType = "recovery"; codeSent = true
            message = tr("如果账号存在，将收到重设密码验证码。", "If the account exists, a password reset code will arrive.", "Jika akaun wujud, kod tetapan semula akan dihantar.")
        } catch { report(error) }
    }
    func savePassword(_ password: String, confirmation: String) async {
        guard !busy, signedIn || recoverySession != nil else { return }
        busy = true; defer { finishWork() }
        do {
            guard password.count >= 8, password == confirmation else { throw CloudFailure.password }
            let api = try connectedService()
            if let recoverySession {
                await api.use(recoverySession)
                try await api.updatePassword(password)
                try await accept(recoverySession, api: api)
            } else {
                let refreshed = try await api.refresh()
                try CloudCredentials.save(CloudCredential(server: api.configuration.server, session: refreshed))
                session = refreshed
                try await api.updatePassword(password)
                message = tr("密码已更新。下次可使用邮箱和密码登录。", "Password updated. Use email and password next time.", "Kata laluan dikemas kini. Gunakan e-mel dan kata laluan lain kali.")
            }
        } catch { report(error) }
    }
    func changeEmail() {
        guard !busy, !signedIn else { return }
        codeSent = false; resettingPassword = false; recoverySession = nil; message = ""
    }
    private func reloadLink() async {
        do { link = try await synchronizer.localLink() }
        catch { initializationFailed = true }
    }
    func sync(resolution: CloudResolution? = nil) async {
        guard signedIn, played.isEmpty else { return }
        if busy { resyncRequested = true; return }
        busy = true; defer { finishWork() }
        do { try await synchronize(connectedService(), refresh: true, resolution: resolution) }
        catch { await reloadLink(); report(error) }
    }
    private func synchronize(_ api: SupabaseCloudService, refresh: Bool, resolution: CloudResolution? = nil) async throws {
        let config = api.configuration
        if refresh {
            let value = try await api.refresh()
            try CloudCredentials.save(CloudCredential(server: config.server, session: value))
            session = value
        }
        guard let session else { throw CloudFailure.session }
        let result = try await synchronizer.sync(userID: session.user.id, server: config.server, remote: api, resolution: resolution)
        switch result {
        case .synced(let value, let downloaded):
            lastSyncFailed = false
            if downloaded { UserDefaults.standard.set(true, forKey: "completedUsageGuide") }
            link = value; conflict = nil; initializationFailed = false
            dirty = try await synchronizer.needsUpload(comparedTo: value)
            if downloaded { cloudRestored = UUID() }
            message = dirty ? tr("还有新的更改，正在继续同步。", "New changes remain; syncing again.", "Masih ada perubahan baharu; menyegerakkan lagi.") :
                tr("已同步。重新安装后，登录同一账号即可继续。", "Synced. After reinstalling, sign in to the same account to continue.", "Disegerakkan. Selepas pasang semula, log masuk ke akaun sama untuk meneruskan.")
            if dirty { resyncRequested = true }
        case .conflict(let value):
            conflict = value; dirty = true; message = CloudFailure.conflict.localizedDescription
        case .busy: resyncRequested = true
        }
    }
    func ledgerDidChange() {
        if !played.isEmpty { return }
        if !loaded {
            resyncRequested = true
            guard !initializing else { return }
            // Shortcuts may write without mounting the app's root view. Load the
            // saved session here too, within the available background time.
            let token = BackgroundTaskToken()
            token.begin()
            Task { await initialize(); token.end() }
            return
        }
        guard signedIn else { return }
        dirty = true
        if busy { resyncRequested = true; return }
        schedule()
    }
    private func schedule() {
        guard signedIn, conflict == nil else { return }
        pending?.cancel()
        pending = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(1)); try Task.checkCancellation() } catch { return }
            // Clear before starting IO: later changes must not cancel an upload that
            // the server may already have committed.
            self?.pending = nil
            await self?.sync()
        }
    }
    private func finishWork() {
        busy = false
        if resyncRequested { resyncRequested = false; schedule() }
    }
    private func report(_ error: Error) {
        lastSyncFailed = true
        message = error.localizedDescription
        if case CloudFailure.session = error {
            needsSignInAgain = true
            // Do not discard local data or ownership when refresh is rejected.
            signedIn = false; session = nil; usingLocal = false; pending?.cancel()
            try? CloudCredentials.clear(); service = nil
        }
    }
    func signOut() {
        guard !busy else { return }
        do {
            try CloudCredentials.clear()
            pending?.cancel(); pending = nil; resyncRequested = false
            session = nil; service = nil; signedIn = false; usingLocal = false; conflict = nil; codeSent = false
            needsSignInAgain = false
            message = tr("已退出登录。账本已单独保留，可登录其他账号；切回原账号即可继续。", "Signed out. Your ledger is kept separately. Sign in to another account, or return to this one later.", "Log keluar. Lejar disimpan berasingan. Log masuk ke akaun lain atau kembali kemudian.")
        } catch { report(error) }
    }
    func syncInBackground() {
        guard signedIn else { return }
        let token = BackgroundTaskToken()
        token.begin()
        Task { await sync(); token.end() }
    }
}

/// Lets only the first of several answers through.
private final class GoogleBrowserAnswer: @unchecked Sendable {
    private let lock = NSLock()
    private var given = false
    func first() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if given { return false }
        given = true
        return true
    }
}

@MainActor private final class GoogleAccountBrowser: NSObject, ASWebAuthenticationPresentationContextProviding {
    private var browser: ASWebAuthenticationSession?
    private var anchor: UIWindow?
    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        anchor ?? ASPresentationAnchor()
    }
    func authorize(server: String) async throws -> (code: String, verifier: String) {
        var bytes = [UInt8](repeating: 0, count: 32)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else { throw CloudFailure.keychain }
        func base64URL(_ data: Data) -> String {
            data.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        }
        let verifier = base64URL(Data(bytes))
        let challenge = base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
        guard var url = URLComponents(string: server + "/auth/v1/authorize") else { throw CloudFailure.configuration }
        url.queryItems = [URLQueryItem(name: "provider", value: "google"),
                         URLQueryItem(name: "redirect_to", value: "yueji-auth://auth/callback"),
                         URLQueryItem(name: "code_challenge", value: challenge),
                         URLQueryItem(name: "code_challenge_method", value: "s256")]
        guard let start = url.url else { throw CloudFailure.configuration }
        anchor = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .filter { $0.activationState == .foregroundActive }.flatMap(\.windows).first(where: \.isKeyWindow)
        guard anchor != nil else { throw CloudFailure.connection }
        defer { browser = nil; anchor = nil }
        let callback: URL = try await withCheckedThrowingContinuation { continuation in
            // A session that can't start may also report back; a continuation resumed twice stops the app.
            let answered = GoogleBrowserAnswer()
            let session = ASWebAuthenticationSession(url: start, callbackURLScheme: "yueji-auth") { url, error in
                guard answered.first() else { return }
                if let error = error as? ASWebAuthenticationSessionError, error.code == .canceledLogin {
                    continuation.resume(throwing: CancellationError())
                } else if let url { continuation.resume(returning: url) }
                else { continuation.resume(throwing: CloudFailure.connection) }
            }
            session.presentationContextProvider = self
            session.prefersEphemeralWebBrowserSession = true
            browser = session
            if !session.start(), answered.first() { continuation.resume(throwing: CloudFailure.connection) }
        }
        guard callback.scheme == "yueji-auth", callback.host == "auth", callback.path == "/callback",
              let components = URLComponents(url: callback, resolvingAgainstBaseURL: false),
              components.queryItems?.contains(where: { $0.name == "error" }) != true,
              let code = components.queryItems?.first(where: { $0.name == "code" })?.value, !code.isEmpty else {
            throw CloudFailure.authentication
        }
        return (code, verifier)
    }
}

struct CloudEntryView: View {
    @State private var showSignInSuccess = false
    @ObservedObject private var cloud = CloudAccount.shared
    @EnvironmentObject private var model: LedgerModel
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("playfulAnimations") private var playful = true
    var body: some View {
        Group {
            if !cloud.loaded || cloud.changingAccount {
                // On the launch screen's own colour, so opening the app doesn't flash white.
                PatientMoon().frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
            }
            else if cloud.canEnter {
                AccountLedgerContent().id(cloud.link?.userID.uuidString ?? "guest").transition(.opacity)
            }
            else { NavigationStack {
                if cloud.signedIn { CloudAccountView(isEntry: true) }
                else { CloudWelcomeView() }
            } }
        }
        .animation(reduceMotion || !playful ? nil : .easeInOut(duration: 0.25), value: cloud.canEnter)
        .overlay(alignment: .top) {
            if showSignInSuccess && cloud.canEnter && cloud.signedIn {
                Label(tr("登录成功", "Signed in", "Berjaya log masuk"), systemImage: "checkmark.circle.fill")
                    .font(.headline).padding(16)
                    .background(.regularMaterial, in: Capsule()).padding(.top, 12)
                    .transition(.opacity).allowsHitTesting(false)
            }
        }
        .onChange(of: cloud.signInPresentationID) { _, _ in
            showSignInSuccess = true
        }
        .task(id: showSignInSuccess) {
            guard showSignInSuccess else { return }
            do { try await Task.sleep(for: .seconds(1.2)) } catch { return }
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { showSignInSuccess = false }
        }
        .task { await cloud.initialize() }
        .onChange(of: cloud.cloudRestored) { _, _ in Task { await model.refresh(postRecurring: false) } }
        .onChange(of: phase) { _, value in
            if value == .active { Task { await cloud.sync() } }
            if value == .background { cloud.syncInBackground() }
        }
    }
}

/// Recreate UI state and pending editor tasks when the authenticated owner changes.
private struct AccountLedgerContent: View {
    // Not LedgerModel(): the UI tests' sample ledger has to reach the screens that the walkthrough opens.
    @StateObject private var model = LedgerModel.starting()
    @ObservedObject private var cloud = CloudAccount.shared
    var body: some View {
        MainView().environmentObject(model)
            .onChange(of: cloud.cloudRestored) { _, _ in Task { await model.refresh(postRecurring: false) } }
    }
}

/// First-run moonrise. The signed-in account/conflict screen remains available above.
struct CloudWelcomeView: View {
    @ObservedObject private var cloud = CloudAccount.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase
    @AppStorage("playfulAnimations") private var playful = true
    @State private var appeared = false
    @State private var typing = TypingInto.nothing
    /// It is glad to see somebody new, then calms down.
    @State private var greeted = false
    @State private var hops = 0
    @State private var mode: Bool? = UserDefaults.standard.object(forKey: "previewMode") as? Bool
    @State private var address = ""
    @State private var code = ""
    @FocusState private var field: Field?
    private enum Field: Hashable { case email, code }
    private let gold = Color(red: 0.96, green: 0.79, blue: 0.49)
    private var motion: Bool { !reduceMotion && playful && phase == .active }
    private var creating: Bool { mode == true }
    private var mood: MoonMood {
        if cloud.busy { return .think }
        switch typing {
        case .words: return .curious
        case .secret: return .proud // Eyes closed: it doesn't look at a password.
        case .nothing: return greeted || !motion ? .happy : .cheer
        }
    }
    private var title: String {
        if cloud.needsSignInAgain { return tr("欢迎回来，\n请重新登录。", "Welcome back.\nSign in again.", "Selamat kembali.\nLog masuk semula.") }
        if cloud.codeSent { return tr("一封信，\n开启你的月记。", "A little code.\nA new chapter.", "Satu kod.\nBab baharu.") }
        if mode == nil { return tr("把日子，\n记成自己的光。", "Little moments.\nYour own light.", "Detik kecil.\nCahaya milikmu.") }
        return creating ? tr("你好，\n新的开始。", "Hello,\nnew beginnings.", "Helo,\npermulaan baharu.") : tr("欢迎回来，\n继续你的故事。", "Welcome back.\nYour story continues.", "Selamat kembali.\nKisahmu diteruskan.")
    }
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.06, green: 0.10, blue: 0.20), Color(red: 0.13, green: 0.20, blue: 0.32)], startPoint: .topLeading, endPoint: .bottomTrailing).ignoresSafeArea()
            GeometryReader { proxy in
                ZStack {
                    Circle().fill(IslandPalette.leaf.opacity(0.40)).frame(width: 280, height: 280)
                        .position(x: proxy.size.width * 0.1, y: proxy.size.height * 0.2)
                    Circle().fill(gold.opacity(0.16)).frame(width: 240, height: 240)
                        .position(x: proxy.size.width * 0.95, y: proxy.size.height * 0.55)
                }.blur(radius: 70)
            }.ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true)
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    HStack {
                        Label("YUEJI / 月记", systemImage: "moon.fill")
                            .font(.caption.weight(.semibold)).tracking(3).foregroundStyle(gold)
                        Spacer()
                        if mode != nil {
                            Button {
                                field = nil; cloud.changeEmail(); code = ""
                                withAnimation(motion ? .easeInOut(duration: 0.3) : nil) { mode = nil }
                            } label: { Image(systemName: "arrow.left").frame(width: 44, height: 44) }
                                .accessibilityLabel(tr("返回欢迎页", "Back to welcome", "Kembali ke alu-aluan"))
                                .disabled(cloud.busy)
                        }
                    }
                    MoonWelcomeArtwork(animated: motion && typing == .nothing && !cloud.busy, mood: mood, hops: hops,
                                       // It looks at what is being written.
                                       look: typing == .words ? CGPoint(x: -5, y: 20) : .zero, small: mode != nil)
                        .frame(height: mode == nil ? 240 : 150)
                        .moonTap { hops += 1; Feedback.play(.moon) }
                        .accessibilityHidden(true)
                        .task {
                            guard !greeted else { return }
                            do {
                                try await Task.sleep(for: .milliseconds(700))
                                hops += 1
                                try await Task.sleep(for: .seconds(1.8))
                            } catch { return }
                            greeted = true
                        }
                    VStack(alignment: .leading, spacing: 14) {
                        Text(title).font(.system(.largeTitle, design: .rounded, weight: .bold)).fixedSize(horizontal: false, vertical: true)
                        Text(subtitle).font(.subheadline).foregroundStyle(.white.opacity(0.78))
                            .fixedSize(horizontal: false, vertical: true).lineSpacing(4)
                    }
                    VStack(alignment: .leading, spacing: 18) {
                        if mode == nil { welcomeActions }
                        else {
                            Label(creating ? tr("创建你的账号", "Create your account", "Cipta akaun anda") : tr("登录月记", "Sign in to YueJi", "Log masuk ke YueJi"), systemImage: creating ? "person.crop.circle.badge.plus" : "lock.shield")
                                .font(.headline)
                            emailForm.transition(.opacity.combined(with: .offset(y: motion ? 10 : 0)))
                        }
                    }.padding(22).modifier(AccountGlassSurface())
                    if cloud.busy {
                        ProgressView(tr("正在连接…", "Connecting…", "Menyambung…")).tint(gold)
                    }
                    if !cloud.message.isEmpty && mode == nil {
                        VStack(alignment: .leading, spacing: 12) {
                            Text(cloud.message).font(.footnote).textSelection(.enabled)
                            Button(tr("检查云端连接", "Check cloud connection", "Semak sambungan awan")) {
                                field = nil; Task { await cloud.checkConnection() }
                            }.font(.footnote.weight(.semibold)).buttonStyle(RowWordStyle()).disabled(cloud.busy || !cloud.configured)
                        }.padding(18).frame(maxWidth: .infinity, alignment: .leading)
                            .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 20))
                    }
                    if !cloud.configured { Text(CloudFailure.configuration.localizedDescription).font(.footnote) }
                    if cloud.link == nil {
                        Button { field = nil; cloud.usingLocal = true } label: {
                            Text(tr("先逛逛，使用本机账本", "Explore with a local ledger", "Teroka dengan lejar setempat")).font(.subheadline)
                                .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
                        }.disabled(cloud.busy)
                        Text(tr("本机模式不会上传账本；登录并同步后才能跨设备恢复。", "Local mode stays on this device. Sign in and sync to restore on another device.", "Mod setempat kekal pada peranti ini. Log masuk dan segerakkan untuk pulih pada peranti lain."))
                            .font(.caption).foregroundStyle(.white.opacity(0.65)).multilineTextAlignment(.center)
                    }
                }.padding(24).frame(maxWidth: 520).frame(maxWidth: .infinity)
                    .opacity(appeared || !motion ? 1 : 0)
                    .offset(y: appeared || !motion ? 0 : 16)
            }.scrollDismissesKeyboard(.interactively)
        }
        .foregroundStyle(.white).tint(gold)
        // Its glass and its fields are dark at once, not only when the window has followed.
        .environment(\.colorScheme, .dark).preferredColorScheme(.dark)
        .toolbar(.hidden, for: .navigationBar)
        .onAppear {
            withAnimation(motion ? .spring(response: 0.65, dampingFraction: 0.86) : nil) { appeared = true }
            address = cloud.email
            if cloud.link != nil || cloud.codeSent || cloud.needsSignInAgain { mode = false }
        }
        .onChange(of: cloud.codeSent) { _, sent in if sent { field = .code } }
    }
    private var subtitle: String {
        if cloud.needsSignInAgain { return tr("登录已过期。本机账本和未同步的更改仍保留，请使用原账号登录后继续同步。", "Your session expired. Your local ledger and pending changes are safe. Sign in to the same account to resume syncing.", "Sesi tamat. Lejar setempat dan perubahan belum disegerakkan dikekalkan. Log masuk ke akaun asal untuk meneruskan.") }
        if cloud.codeSent { return tr("验证码已发送至", "We sent a code to", "Kod dihantar ke") + " " + cloud.email }
        if mode == nil { return tr("收好每一笔生活。登录并同步，让账本随你去下一站。", "Keep a little of every day. Sign in and sync to take your ledger with you.", "Simpan setiap detik harian. Log masuk dan segerakkan untuk membawa lejar bersama.") }
        return creating ? tr("使用邮箱和密码创建账号，验证邮箱后开始同步。", "Create an account with email and password, then verify your email to start syncing.", "Cipta akaun dengan e-mel dan kata laluan, kemudian sahkan e-mel untuk menyegerakkan.") : tr("使用原来的邮箱和密码，找回已同步的账本。", "Use your original email and password to recover your synced ledger.", "Gunakan e-mel asal dan kata laluan untuk memulihkan lejar.")
    }
    private var welcomeActions: some View {
        VStack(spacing: 14) {
            Button { Task { await cloud.signInWithGoogle() } } label: {
                actionLabel(tr("通过 Google 继续", "Continue with Google", "Teruskan dengan Google"), symbol: "person.crop.circle")
            }.buttonStyle(MoonWelcomeButton(primary: false)).disabled(!cloud.configured || cloud.busy)
            Group {
                Button { selectMode(true) } label: {
                    actionLabel(tr("创建账户", "Create account", "Cipta akaun"), symbol: "sparkles")
                }.buttonStyle(MoonWelcomeButton(primary: true)).disabled(!cloud.configured || cloud.busy)
            }
            Button { selectMode(false) } label: {
                actionLabel(tr("已有账户 · 登录", "Already a member? Sign in", "Sudah ada akaun? Log masuk"), symbol: "arrow.right")
            }.buttonStyle(MoonWelcomeButton(primary: false)).disabled(!cloud.configured || cloud.busy)
        }
    }
    private var emailForm: some View {
        CloudPasswordForm(creating: creating, focusChanged: { typing = $0 })
    }
    private func selectMode(_ create: Bool) {
        cloud.changeEmail(); code = ""
        withAnimation(motion ? .spring(response: 0.48, dampingFraction: 0.86) : nil) { mode = create }
    }
    private func actionLabel(_ text: String, symbol: String) -> some View {
        HStack { Text(text).multilineTextAlignment(.leading); Spacer(minLength: 12); Image(systemName: symbol) }
            .font(.body.weight(.semibold)).padding(20).frame(maxWidth: .infinity, minHeight: 58)
    }
}

struct CloudRegistrationView: View {
    @ObservedObject private var cloud = CloudAccount.shared
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        Form {
            CloudPasswordForm(creating: true)
        }
        .yuejiListSurface()
        .navigationTitle(tr("创建账户", "Create account", "Cipta akaun"))
        .onChange(of: cloud.signedIn) { _, value in if value { dismiss() } }
    }
}

/// What is being typed just now. The moon looks on, but closes its eyes for a password.
private enum TypingInto { case nothing, words, secret }

private struct CloudPasswordForm: View {
    let creating: Bool
    var changingPassword = false
    var focusChanged: (TypingInto) -> Void = { _ in }
    @ObservedObject private var cloud = CloudAccount.shared
    @State private var address = ""
    @State private var password = ""
    @State private var confirmation = ""
    @State private var code = ""
    @State private var recovering = false
    @FocusState private var focused: Field?
    private enum Field: Hashable { case email, password, confirmation, code }
    private var newPassword: Bool { creating || cloud.resettingPassword || changingPassword }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if cloud.codeSent && !changingPassword {
                Text(cloud.email).font(.footnote)
                TextField(tr("邮件验证码", "Email code", "Kod e-mel"), text: $code)
                    .textContentType(.oneTimeCode).keyboardType(.numberPad).focused($focused, equals: .code)
                    .padding(14).background(.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 14))
                Button {
                    focused = nil
                    Task {
                        await cloud.verify(code: code)
                        if cloud.signedIn || cloud.resettingPassword { code = "" }
                    }
                } label: {
                    HStack {
                        Text(tr("验证邮箱", "Verify email", "Sahkan e-mel"))
                        Spacer()
                        if cloud.busy { ProgressView() } else { Image(systemName: "checkmark.shield") }
                    }.padding(.vertical, 12).frame(minHeight: 44)
                }.yuejiActionButton().disabled(code.isEmpty)
                if !cloud.message.isEmpty { Text(cloud.message).font(.footnote) }
                Button(tr("返回 / 重新发送", "Back / resend", "Kembali / hantar semula")) { cloud.changeEmail(); code = "" }
            } else {
                if !cloud.resettingPassword && !changingPassword {
                    TextField(tr("邮箱", "Email", "E-mel"), text: $address)
                        .textContentType(.username).keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never).autocorrectionDisabled().focused($focused, equals: .email)
                        .padding(14).background(.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 14))
                }
                if !recovering || cloud.resettingPassword || changingPassword {
                    SecureField(newPassword ? tr("新密码（至少 8 个字符）", "New password (at least 8 characters)", "Kata laluan baharu (sekurang-kurangnya 8 aksara)") : tr("密码", "Password", "Kata laluan"), text: $password)
                        .textContentType(newPassword ? .newPassword : .password)
                        .textInputAutocapitalization(.never).autocorrectionDisabled().focused($focused, equals: .password)
                        .padding(14).background(.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 14))
                    if newPassword {
                        SecureField(tr("再次输入密码", "Confirm password", "Sahkan kata laluan"), text: $confirmation)
                            .textContentType(.newPassword).textInputAutocapitalization(.never).autocorrectionDisabled()
                            .focused($focused, equals: .confirmation)
                            .padding(14).background(.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 14))
                        if !confirmation.isEmpty && password != confirmation {
                            Text(tr("两次密码不一致", "Passwords do not match", "Kata laluan tidak sepadan")).font(.footnote)
                        }
                    }
                }
                Button(action: submit) {
                    HStack {
                        Text(cloud.busy ? tr("正在处理…", "Please wait…", "Sila tunggu…") : buttonTitle).fontWeight(.semibold)
                        Spacer()
                        if cloud.busy { ProgressView() } else { Image(systemName: "arrow.right") }
                    }.padding(.vertical, 12).frame(minHeight: 44)
                }.yuejiActionButton().disabled(!valid)
                if !cloud.message.isEmpty {
                    Text(cloud.message).font(.footnote).fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("account.form.feedback")
                }
                if !creating && !changingPassword && !cloud.resettingPassword {
                    Button(recovering ? tr("返回密码登录", "Back to password sign-in", "Kembali ke log masuk") : tr("忘记密码 / 首次设置密码", "Forgot password / Set first password", "Lupa kata laluan / Tetapkan kali pertama")) {
                        password = ""; confirmation = ""; recovering.toggle(); focused = .email
                    }.frame(minHeight: 44)
                    if !recovering {
                        Button(tr("通过 Google 继续", "Continue with Google", "Teruskan dengan Google")) {
                            focused = nil; clearSecrets(); Task { await cloud.signInWithGoogle() }
                        }.frame(minHeight: 44)
                    }
                }
                if cloud.resettingPassword {
                    Button(tr("取消", "Cancel", "Batal")) { cloud.changeEmail(); clearSecrets(); recovering = false }
                }
            }
        }
        // In a list a tap on the row would press every plain button in it.
        .buttonStyle(RowWordStyle())
        .disabled(cloud.busy || !cloud.configured)
        .onAppear { address = cloud.email }
        .onChange(of: creating) { _, _ in clearSecrets(); recovering = false; cloud.changeEmail() }
        .onChange(of: cloud.codeSent) { _, value in if value { clearSecrets(); focused = .code } }
        .onChange(of: cloud.resettingPassword) { _, value in if value { clearSecrets(); focused = .password } }
        .onChange(of: focused) { _, value in
            switch value {
            case nil: focusChanged(.nothing)
            case .password, .confirmation: focusChanged(.secret)
            case .email, .code: focusChanged(.words)
            }
        }
        .onDisappear { clearSecrets(); focusChanged(.nothing) }
    }
    private var valid: Bool {
        if changingPassword || cloud.resettingPassword { return password.count >= 8 && password == confirmation }
        if !address.contains("@") { return false }
        if recovering { return true }
        return creating ? password.count >= 8 && password == confirmation : !password.isEmpty
    }
    private var buttonTitle: String {
        if changingPassword || cloud.resettingPassword { return tr("保存密码", "Save password", "Simpan kata laluan") }
        if recovering { return tr("发送重设验证码", "Send reset code", "Hantar kod tetapan semula") }
        return creating ? tr("创建账户", "Create account", "Cipta akaun") : tr("登录", "Sign in", "Log masuk")
    }
    private func submit() {
        guard valid, !cloud.busy else { return }
        focused = nil
        Task {
            if changingPassword || cloud.resettingPassword { await cloud.savePassword(password, confirmation: confirmation) }
            else if recovering { await cloud.requestPasswordReset(address: address) }
            else { await cloud.authenticate(address: address, password: password, confirmation: confirmation, creating: creating) }
            if cloud.signedIn || cloud.codeSent { clearSecrets() }
        }
    }
    private func clearSecrets() { password = ""; confirmation = ""; code = "" }
}

private struct AccountGlassSurface: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    func body(content: Content) -> some View {
        content
            .background {
                let shape = RoundedRectangle(cornerRadius: 30, style: .continuous)
                if reduceTransparency { shape.fill(Color(red: 0.16, green: 0.21, blue: 0.31)) }
                else { shape.fill(.ultraThinMaterial) }
            }
            .overlay {
                RoundedRectangle(cornerRadius: 30, style: .continuous)
                    .strokeBorder(LinearGradient(colors: [.white.opacity(0.38), .white.opacity(0.06), .white.opacity(0.15)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
                    .allowsHitTesting(false)
            }
    }
}

private struct MoonWelcomeButton: ButtonStyle {
    let primary: Bool
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(primary ? Color(red: 0.12, green: 0.16, blue: 0.24) : .white)
            .background(primary ? Color(red: 0.96, green: 0.79, blue: 0.49) : .white.opacity(0.08), in: RoundedRectangle(cornerRadius: 20))
            .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(.white.opacity(primary ? 0 : 0.22)))
            .opacity(enabled ? (configuration.isPressed ? 0.8 : 1) : 0.45)
            .scaleEffect(configuration.isPressed && !reduceMotion && ElegantMotion.enabled ? 0.98 : 1)
            .animation(reduceMotion || !ElegantMotion.enabled ? nil : .spring(response: 0.3, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

/// The app's own moon among its stars. It greets a new person, looks on as an address is written, and thinks while the
/// cloud answers.
private struct MoonWelcomeArtwork: View {
    let animated: Bool
    let mood: MoonMood
    let hops: Int
    let look: CGPoint
    /// Beside a form there is less room.
    let small: Bool
    var body: some View {
        ZStack {
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !animated)) { context in
                sky(animated ? context.date.timeIntervalSinceReferenceDate : 0)
            }
            MoonFriend(mood: mood, size: 188, hops: hops, high: 0.8, look: look)
                .background { MoonGlow(size: 252) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .scaleEffect(small ? 0.68 : 1)
    }
    private func sky(_ time: Double) -> some View {
        let drift: Double = sin(time * 0.65)
        return ZStack {
            Circle().strokeBorder(.white.opacity(0.13), lineWidth: 1).frame(width: 268, height: 268)
                .scaleEffect(y: 0.54).rotationEffect(.degrees(-24))
            ForEach(0..<9, id: \.self) { index in
                let angle: Double = Double(index) * 2.399
                let large: Bool = index.isMultiple(of: 3)
                Group {
                    if large { GoldStar().frame(width: 13, height: 14.7) } else { Circle().fill(StarGold.pale).frame(width: 3.4, height: 3.4) }
                }
                .opacity(0.55 + 0.35 * sin(time * 0.8 + Double(index)))
                .offset(x: CGFloat(cos(angle)) * 136, y: CGFloat(sin(angle)) * 84 + CGFloat(drift) * 3)
            }
        }
    }
}

/// "Good evening", by the hour.
private func dayGreeting(at date: Date) -> String {
    switch Calendar.app.component(.hour, from: date) {
    case 5..<12: return tr("早上好", "Good morning", "Selamat pagi")
    case 12..<18: return tr("下午好", "Good afternoon", "Selamat petang")
    default: return tr("晚上好", "Good evening", "Selamat malam")
    }
}

/// The greeting with the person's name; a festival's takes the place of the hour's.
private func greeting(at date: Date, festival: Festival?, name: String) -> String {
    (festival?.greeting ?? dayGreeting(at: date)) + (name.isEmpty ? "" : tr("，", ", ", ", ") + name)
}

/// The line under the Overview's title on iOS 26 and later: a greeting by name, then the day.
struct OverviewSubtitle: ViewModifier {
    let festival: Festival?
    /// The name can change in Settings, so it is read again once Settings closes.
    let settingsOpen: Bool
    @ObservedObject private var cloud = CloudAccount.shared
    @Environment(\.scenePhase) private var scenePhase
    private var text: String {
        let now = Date()
        let date: Date.FormatStyle = .dateTime.weekday(.abbreviated).day().locale(Locale(identifier: AppLanguage.localeID))
        let day: String = now.formatted(date.month(.wide)), near: String = now.formatted(date.month(.abbreviated)), bare: String = now.formatted(date)
        let accountID: String = cloud.link?.userID.uuidString ?? cloud.email
        let stored: String = cloud.signedIn ? (UserDefaults.standard.string(forKey: "accountProfile.name." + accountID) ?? "") : ""
        let name: String = stored.trimmingCharacters(in: .whitespacesAndNewlines)
        let named: String = greeting(at: now, festival: festival, name: name), unnamed: String = greeting(at: now, festival: festival, name: "")
        // With a sky beside it a long line takes a shorter date: the month stands right below it anyway. At very large text, where
        // no sky has room, it says everything.
        let whole: String = named + " · " + day
        guard festival != nil || SkyScene.now != nil else { return whole }
        return SkyHead.fitting([whole, named + " · " + near, named + " · " + bare, unnamed + " · " + near, unnamed + " · " + bare, unnamed, whole])
    }
    func body(content: Content) -> some View {
        let _ = scenePhase
        let text: String = self.text
        // The sky keeps clear of these words.
        content.yuejiSubtitle(text)
            .onChange(of: text, initial: true) { _, now in SkyStage.shared.greets(now) }
    }
}

/// Uses the same account-scoped nickname as Settings; refreshes on returning to the app.
struct OverviewGreeting: View {
    @ObservedObject private var cloud = CloudAccount.shared
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        let accountID = cloud.link?.userID.uuidString ?? cloud.email
        OverviewProfileGreeting(accountID: accountID, signedIn: cloud.signedIn)
            .id(accountID + (scenePhase == .active ? ".active" : ".inactive"))
    }
}

private struct OverviewProfileGreeting: View {
    let signedIn: Bool
    @AppStorage private var nickname: String

    init(accountID: String, signedIn: Bool) {
        self.signedIn = signedIn
        _nickname = AppStorage(wrappedValue: "", "accountProfile.name." + accountID)
    }

    @AppStorage(Festival.settingKey) private var festivals = true
    @AppStorage(Festival.previewKey) private var festivalPreview = ""

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            let name = signedIn ? nickname.trimmingCharacters(in: .whitespacesAndNewlines) : ""
            let festival: Festival? = festivals ? Festival.showing(on: context.date, preview: festivalPreview) : nil
            Text(greeting(at: context.date, festival: festival, name: name))
                .font(.subheadline).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("overview.greeting")
        }
    }
}

/// Packed avatar choices retain compatibility with earlier profile values.
/// Shared profile keys keep the Settings summary and profile editor in sync.
struct AccountSettingsCard: View {
    @ObservedObject private var cloud = CloudAccount.shared
    var body: some View {
        NavigationLink { CloudAccountView() } label: {
            AccountSettingsSummary(accountID: cloud.link?.userID.uuidString ?? cloud.email,
                                   email: cloud.email, signedIn: cloud.signedIn,
                                   status: cloud.status, attention: cloud.lastSyncFailed || cloud.conflict != nil)
                .id(cloud.link?.userID.uuidString ?? cloud.email)
        }.accessibilityIdentifier("settings.account")
    }
}

private struct AccountSettingsSummary: View {
    let email: String
    let signedIn: Bool
    let status: String
    let attention: Bool
    @AppStorage private var nickname: String
    @AppStorage private var avatar: Data
    @Environment(\.dynamicTypeSize) private var typeSize
    init(accountID: String, email: String, signedIn: Bool, status: String, attention: Bool) {
        self.email = email; self.signedIn = signedIn; self.status = status; self.attention = attention
        _nickname = AppStorage(wrappedValue: "", "accountProfile.name." + accountID)
        _avatar = AppStorage(wrappedValue: Data(), "accountProfile.avatar." + accountID)
    }
    var body: some View {
        // Who it is and whether their ledger is safe; the address is on the page behind it.
        HStack(spacing: 12) {
            ProfileAvatar(name: signedIn ? nickname : "", data: signedIn ? avatar : Data())
                .frame(width: 46, height: 46)
            VStack(alignment: .leading, spacing: 2) {
                Text(!signedIn ? tr("登录月记", "Sign in to YueJi", "Log masuk ke YueJi") : nickname.isEmpty ? email : nickname)
                    .font(.body.weight(.semibold)).foregroundStyle(Color.primary)
                    .lineLimit(typeSize.isAccessibilitySize ? 3 : 1).truncationMode(.middle)
                Text(status).font(.footnote).foregroundStyle(attention ? IslandPalette.pumpkin : Color.secondary)
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
        }
        .padding(.vertical, 3)
        .accessibilityElement(children: .combine)
    }
}

private struct ProfileAvatar: View {
    let name: String
    let data: Data
    var body: some View {
        GeometryReader { size in
            if let image = UIImage(data: data) {
                Image(uiImage: image).resizable().scaledToFill()
                    .frame(width: size.size.width, height: size.size.height).clipShape(Circle())
            } else { ProfileMonogram(name: name) }
        }.accessibilityHidden(true)
    }
}

private struct ProfileMonogram: View {
    let name: String
    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Circle().fill(IslandTheme.accent.opacity(0.10))
                if let first = name.trimmingCharacters(in: .whitespacesAndNewlines).first {
                    Text(String(first).uppercased())
                        .font(.system(size: geometry.size.width * 0.38, weight: .semibold, design: .rounded))
                } else {
                    Image(systemName: "person.fill")
                        .font(.system(size: geometry.size.width * 0.38, weight: .medium))
                }
            }.foregroundStyle(IslandTheme.accent)
        }.accessibilityHidden(true)
    }
}

/// Who it is, and the four things to do with an account, laid out like a friend's page. All one row: a list would give
/// each of several rows the same id.
private struct AccountProfileHeader: View {
    let email: String
    let changePassword: () -> Void
    @ObservedObject private var cloud = CloudAccount.shared
    @AppStorage private var nickname: String
    @AppStorage private var avatar: Data
    @State private var photo: PhotosPickerItem?
    @State private var photoError = false
    @State private var loadingPhoto = false
    @State private var picking = false
    @State private var changingPhoto = false
    @State private var naming = false
    @State private var draft = ""
    init(accountID: String, email: String, changePassword: @escaping () -> Void) {
        self.email = email; self.changePassword = changePassword
        _nickname = AppStorage(wrappedValue: "", "accountProfile.name." + accountID)
        _avatar = AppStorage(wrappedValue: Data(), "accountProfile.avatar." + accountID)
    }
    /// The first photo is chosen at once; one that is there can also be taken away.
    private func choosePhoto() {
        if avatar.isEmpty { picking = true } else { changingPhoto = true }
    }
    private func sync() {
        Task {
            await cloud.sync()
            Feedback.play(cloud.lastSyncFailed || cloud.conflict != nil ? .refused : .ready)
        }
    }
    var body: some View {
        VStack(spacing: 18) { who; actions }
            .frame(maxWidth: .infinity)
            .photosPicker(isPresented: $picking, selection: $photo, matching: .images)
            .task(id: photo) { await loadPhoto() }
            .alert(tr("无法读取照片", "Unable to read photo", "Tidak dapat membaca foto"), isPresented: $photoError) {
                Button(tr("好", "OK", "OK"), role: .cancel) { photo = nil }
            } message: {
                Text(tr("请重试或选择另一张照片。原头像已保留。", "Try again or choose another photo. Your previous photo is unchanged.", "Cuba lagi atau pilih foto lain. Foto lama dikekalkan."))
            }
            .pageRow(top: 8, bottom: 4)
    }
    private var who: some View {
        VStack(spacing: 4) {
            Button(action: choosePhoto) {
                ProfileAvatar(name: nickname, data: avatar).frame(width: 80, height: 80)
                    .opacity(loadingPhoto ? 0.35 : 1)
                    .overlay { if loadingPhoto { WaxingMoonIndicator(size: 32) } }
            }
            .buttonStyle(ElegantPressStyle()).disabled(loadingPhoto)
            .accessibilityLabel(tr("选择个人头像", "Choose profile photo", "Pilih foto profil"))
            .accessibilityIdentifier("account.avatar.choose")
            .confirmationDialog(tr("个人头像", "Profile photo", "Foto profil"), isPresented: $changingPhoto) {
                Button(tr("选择另一张", "Choose another photo", "Pilih foto lain")) { picking = true }
                Button(tr("移除头像", "Remove photo", "Buang foto"), role: .destructive) { photo = nil; avatar = Data() }
            } message: {
                Text(tr("头像仅保存在本机，按账号分别保存。", "Photos stay on this device, separately for each account.", "Foto disimpan pada peranti ini, berasingan bagi setiap akaun."))
            }
            Text(nickname.isEmpty ? tr("月记用户", "YueJi member", "Pengguna YueJi") : nickname)
                .font(.title2.bold()).padding(.top, 4)
            Text(email).font(.subheadline).foregroundStyle(.secondary).textSelection(.enabled)
        }
        .multilineTextAlignment(.center)
    }
    private var actions: some View {
        QuickActionBar {
            QuickActionButton(title: tr("同步", "Sync", "Segerak"), symbol: "arrow.triangle.2.circlepath", tint: IslandPalette.sky, action: sync)
                .disabled(cloud.busy)
            QuickActionButton(title: tr("昵称", "Name", "Nama"), symbol: "pencil", tint: IslandPalette.pumpkin) {
                draft = nickname; naming = true
            }
            QuickActionButton(title: tr("头像", "Photo", "Foto"), symbol: "camera.fill", tint: IslandPalette.mint, action: choosePhoto)
                .disabled(loadingPhoto)
            QuickActionButton(title: tr("密码", "Password", "Kata laluan"), symbol: "lock.fill", tint: IslandPalette.lavender,
                              identifier: "settings.accountSecurity", action: changePassword)
        }
        .alert(tr("昵称", "Display name", "Nama paparan"), isPresented: $naming) {
            TextField(tr("昵称", "Display name", "Nama paparan"), text: $draft).textContentType(.nickname)
            Button(tr("取消", "Cancel", "Batal"), role: .cancel) {}
            Button(tr("保存", "Save", "Simpan")) {
                nickname = String(draft.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40))
            }
        } message: {
            Text(tr("昵称保存在这台设备，不会更改登录邮箱。", "Your name is saved on this device. Your sign-in email stays the same.", "Nama disimpan pada peranti ini. E-mel log masuk tidak berubah."))
        }
    }
    private func loadPhoto() async {
        guard let photo else { return }
        loadingPhoto = true
        defer { loadingPhoto = false }
        do {
            guard let bytes = try await photo.loadTransferable(type: Data.self), bytes.count <= 30_000_000 else { throw CocoaError(.fileReadTooLarge) }
            try Task.checkCancellation()
            guard let source = CGImageSourceCreateWithData(bytes as CFData, nil),
                  let thumb = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: 256
                  ] as CFDictionary),
                  let jpeg = UIImage(cgImage: thumb).jpegData(compressionQuality: 0.85), jpeg.count <= 200_000 else { throw CocoaError(.fileReadCorruptFile) }
            try Task.checkCancellation()
            avatar = jpeg
        } catch { if !Task.isCancelled { photoError = true } }
    }
}

/// Whether the ledger is safe in the cloud, and since when. The moon waxes while it is on its way.
private struct CloudStatusRow: View {
    /// Only asking whether the cloud can be reached.
    let checking: Bool
    @ObservedObject private var cloud = CloudAccount.shared
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    private var worried: Bool { cloud.lastSyncFailed || cloud.conflict != nil }
    private var waiting: Bool { cloud.dirty || cloud.link?.fingerprint == nil }
    private var symbol: String {
        if worried { return "exclamationmark.icloud.fill" }
        return waiting ? "icloud.and.arrow.up.fill" : "checkmark.icloud.fill"
    }
    private var tint: Color {
        if worried { return IslandPalette.pumpkin }
        return waiting ? IslandPalette.sky : IslandPalette.mint
    }
    private var title: String {
        guard cloud.busy else { return cloud.status }
        return checking ? tr("正在连接…", "Connecting…", "Menyambung…") : tr("正在同步…", "Syncing…", "Menyegerakkan…")
    }
    private func since(_ date: Date) -> String {
        var moment: String = recordDay(date)
        if let clock = recordTime(date) { moment += tr(" ", ", ", ", ") + clock }
        return tr("上次同步：\(moment)", LocalizedPhrase("Last sync: \(moment)"), "Segerak terakhir: \(moment)")
    }
    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                if cloud.busy { WaxingMoonIndicator(size: 34).transition(.opacity) }
                else { IslandIconTile(symbol: symbol, color: tint, size: 44).transition(.scale(scale: 0.7).combined(with: .opacity)) }
            }
            .frame(width: 44, height: 44)
            .animation(reduceMotion ? nil : YueJiMotion.content, value: cloud.busy)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).foregroundStyle(Color.primary)
                if let date = cloud.link?.lastSync {
                    Text(since(date)).font(.footnote).monospacedDigit().foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 1)
        .accessibilityElement(children: .combine)
    }
}

struct AccountSecurityView: View {
    @ObservedObject private var cloud = CloudAccount.shared
    var body: some View {
        Form {
            if cloud.signedIn {
                Section {
                    CloudPasswordForm(creating: false, changingPassword: true)
                        .id(cloud.link?.userID.uuidString ?? cloud.email)
                }
            } else {
                Section {
                    NavigationLink { CloudAccountView() } label: {
                        IslandRowLabel(title: tr("先登录账号", "Sign in first", "Log masuk dahulu"), symbol: "person.crop.circle", color: IslandPalette.sky)
                    }
                }
            }
        }.yuejiListSurface()
            .navigationTitle(tr("密码", "Password", "Kata laluan"))
            .navigationBarTitleDisplayMode(.inline)
    }
}

struct CloudAccountView: View {
    var isEntry = false
    @ObservedObject private var cloud = CloudAccount.shared
    @Environment(\.locale) private var uiLocale
    @State private var choice: CloudChoice?
    @State private var confirmation: CloudConflict?
    @State private var confirming = false
    @State private var signingOut = false
    @State private var changingPassword = false
    @State private var checking = false
    private var accountID: String { cloud.link?.userID.uuidString ?? cloud.email }
    var body: some View {
        let _ = uiLocale.identifier
        Form {
            if !cloud.configured {
                Section {
                    IslandEmptyState(title: cloud.status, message: CloudFailure.configuration.localizedDescription, mood: .worried)
                        .listRowBackground(Color.clear)
                }
            } else if cloud.signedIn {
                account
            } else {
                signIn
            }
            if isEntry, cloud.link == nil {
                Section {
                    Button { cloud.usingLocal = true } label: {
                        IslandRowLabel(title: tr("暂时使用本机账本", "Use local ledger for now", "Gunakan lejar setempat dahulu"), symbol: "iphone", color: IslandPalette.pebble)
                    }.disabled(cloud.busy)
                }
            }
        }
        .yuejiListSurface()
        .navigationTitle(tr("账号与同步", "Account & sync", "Akaun & penyegerakan"))
        .navigationDestination(isPresented: $changingPassword) { AccountSecurityView() }
    }
    // MARK: Signed in
    @ViewBuilder private var account: some View {
        Section {
            AccountProfileHeader(accountID: accountID, email: cloud.email) { changingPassword = true }
                .id(accountID)
        }
        if let conflict = cloud.conflict { ledgers(conflict) }
        Section {
            CloudStatusRow(checking: checking)
            if cloud.lastSyncFailed {
                Button(action: checkConnection) {
                    IslandRowLabel(title: tr("检查云端连接", "Check cloud connection", "Semak sambungan awan"), symbol: "network", color: IslandPalette.pebble)
                }.disabled(cloud.busy)
            }
        } footer: {
            Text(cloud.message.isEmpty ? offline : cloud.message)
        }
        Section {
            Button(tr("退出登录", "Sign out", "Log keluar"), role: .destructive) { signingOut = true }.disabled(cloud.busy)
                .confirmationDialog(tr("退出登录？", "Sign out?", "Log keluar?"), isPresented: $signingOut, titleVisibility: .visible) {
                    Button(tr("退出登录", "Sign out", "Log keluar"), role: .destructive) { cloud.signOut() }
                } message: {
                    Text(tr("账本会留在这台设备，包括还没同步的记录。换账号后，请重新选择备份文件夹。", "The ledger stays on this device, unsynced entries too. After switching accounts, choose the backup folder again.", "Lejar kekal pada peranti ini, termasuk rekod belum disegerak. Selepas bertukar akaun, pilih semula folder sandaran."))
                }
        }
    }
    /// Two ledgers that differ, each with what is in it. Nothing is replaced before the question that follows.
    private func ledgers(_ conflict: CloudConflict) -> some View {
        Section {
            Button { choose(.local, conflict) } label: {
                IslandRowLabel(title: keepLocal, symbol: "iphone", color: IslandPalette.sky, note: entries(conflict.localCount))
            }
            .modifier(keeping(.local, keepLocal))
            if let count = conflict.remoteCount {
                Button { choose(.remote, conflict) } label: {
                    IslandRowLabel(title: useCloud, symbol: "icloud.fill", color: IslandPalette.lagoon, note: entries(count) + saved(conflict.remoteDate))
                }
                .modifier(keeping(.remote, useCloud))
            }
        } header: {
            Text(tr("选择保留的账本", "Choose the ledger to keep", "Pilih lejar untuk dikekalkan"))
        }.disabled(cloud.busy)
    }
    private var useCloud: String { tr("使用云端账本", "Use cloud ledger", "Gunakan lejar awan") }
    private var keepLocal: String { tr("保留本机并更新云端", "Keep local and update cloud", "Kekalkan setempat dan kemas kini awan") }
    private var offline: String {
        tr("离线时可继续使用已同步到本机的账本。卸载前请确认没有等待同步的更改。", "You can use a previously synced local ledger offline. Before uninstalling, check that no changes are waiting to sync.", "Lejar setempat yang telah disegerakkan boleh digunakan di luar talian. Sebelum menyahpasang, pastikan tiada perubahan menunggu penyegerakan.")
    }
    private func entries(_ number: Int) -> String {
        tr("\(number) 笔记录", LocalizedPhrase("\(number) entries"), "\(number) rekod")
    }
    /// The server's time has more decimals than the system reads.
    private func saved(_ stamp: String?) -> String {
        guard let stamp else { return "" }
        let whole: String = stamp.replacingOccurrences(of: "\\.[0-9]+", with: "", options: .regularExpression)
        guard let date = ISO8601DateFormatter().date(from: whole) else { return "" }
        return " · " + recordDay(date)
    }
    private func checkConnection() {
        checking = true
        Task { await cloud.checkConnection(); checking = false }
    }
    private func choose(_ choice: CloudChoice, _ conflict: CloudConflict) {
        self.choice = choice; confirmation = conflict; confirming = true
    }
    /// The question that follows, at the ledger that was chosen.
    private func keeping(_ side: CloudChoice, _ words: String) -> KeepLedgerQuestion {
        KeepLedgerQuestion(words: words, asking: Binding(get: { confirming && choice == side }, set: { if !$0, choice == side { confirming = false } })) {
            guard let confirmation else { return }
            Task { await cloud.sync(resolution: CloudResolution(choice: side, conflict: confirmation)) }
        }
    }
    // MARK: Signed out
    @ViewBuilder private var signIn: some View {
        Section {
            IslandEmptyState(title: tr("登录月记", "Sign in to YueJi", "Log masuk ke YueJi"),
                             message: tr("重新安装或换手机后，登录同一账号就能找回账本。", "Your ledger comes back after reinstalling or on a new iPhone.", "Lejar anda kembali selepas pasang semula atau pada iPhone baharu."),
                             mood: .happy)
                .listRowBackground(Color.clear)
        }
        Section {
            CloudPasswordForm(creating: false)
        } footer: {
            Text(tr("登录后会将本机账本关联到此账号。", "Signing in links this device's ledger to that account.", "Log masuk memautkan lejar peranti kepada akaun itu."))
        }
        Section {
            NavigationLink { CloudRegistrationView() } label: {
                IslandRowLabel(title: tr("创建账户", "Create account", "Cipta akaun"), symbol: "person.badge.plus", color: IslandPalette.sky)
            }.disabled(cloud.busy || cloud.codeSent || cloud.resettingPassword)
        }
    }
}

/// Asks before one ledger takes the place of the other.
private struct KeepLedgerQuestion: ViewModifier {
    let words: String
    @Binding var asking: Bool
    let keep: () -> Void
    func body(content: Content) -> some View {
        content.confirmationDialog(tr("确认使用这份账本？", "Use this ledger?", "Gunakan lejar ini?"), isPresented: $asking, titleVisibility: .visible) {
            Button(words, role: .destructive, action: keep)
        } message: {
            Text(tr("这是整份账本的选择，不会自动合并金额。更改后的另一份记录可能被替换。", "This selects a whole ledger; amounts are not automatically merged. Changes in the other copy may be replaced.", "Ini memilih seluruh lejar; amaun tidak digabungkan secara automatik. Perubahan dalam salinan lain mungkin diganti."))
        }
    }
}
