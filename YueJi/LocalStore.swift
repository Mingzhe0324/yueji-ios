import Foundation
import CryptoKit

/// Persist the input before attempting the ledger write. This cannot capture an automation that never ran.
struct AutomationDelivery: Codable, Identifiable {
    var bankAccountID: String? = nil
    var id = UUID().uuidString
    var receivedAt = Date()
    var kind: String // notification / applePay
    var body = ""
    var title = ""
    var date: Date? = nil
    var eventID: String? = nil
    var amount: Double? = nil
    var merchant = ""
    var currency = "MYR"
    var description = ""
    var attempts = 0
    var lastError: String? = nil
    var lastAttempt: Date? = nil
    var sourceApp: String? = nil
    var useTransactionDate: Bool? = nil // nil preserves deliveries queued by older versions
    var place: ExpensePlace? = nil
    var source: String { kind == "applePay" ? "Apple Pay" : notificationProvider(sourceApp: sourceApp, title: title, body: body) }
    var applePayDate: Date { useTransactionDate == false ? receivedAt : (date ?? receivedAt) }
    var applePayTimeSource: String { useTransactionDate == false || date == nil ? "received" : "supplied" }
    var marker: String { "delivery:" + id }
    func validate() throws {
        guard UUID(uuidString: id) != nil, ["notification", "applePay"].contains(kind),
              body.count <= 8000, title.count <= 500, merchant.count <= 200, (place?.valid ?? true),
              description.count <= 2000, currency.count <= 10, (eventID?.count ?? 0) <= 500, (bankAccountID?.count ?? 0) <= 200,
              (sourceApp == nil || sourceApp!.isEmpty || validFinancialSource(sourceApp!)),
              !(kind == "applePay" && useTransactionDate == true && date == nil),
              receivedAt.timeIntervalSince1970 >= 0, receivedAt.timeIntervalSince1970 < 4_102_444_800, amount?.isFinite ?? true,
              date?.timeIntervalSince1970.isFinite ?? true else {
            throw LedgerError.invalid("自动记账输入无效或过长，请检查快捷指令。")
        }
    }
}

enum AutomationNotificationSound: String {
    case incoming, outgoing, neutral
}

struct AutomationResult {
    var title: String
    var message: String
    var expenseID: String? = nil
    var noticeID: String? = nil
    var shouldNotify = true
    var sound: AutomationNotificationSound = .neutral
}

extension Ledger {
    // Direction comes from the saved transaction, never from notification prose.
    // Ambiguous and duplicate outcomes must not sound like a fresh money movement.
    func notificationSound(expenseID: String?, noticeID: String?) -> AutomationNotificationSound {
        if let expenseID, expenses.contains(where: { $0.id == expenseID }) { return .outgoing }
        guard let noticeID, let notice = tngNotices.first(where: { $0.id == noticeID }),
              !notice.possibleDuplicate, notice.status != "ignored" else { return .neutral }
        switch notice.kind {
        case "incoming": return .incoming
        case "transfer", "payment": return .outgoing
        default: return .neutral
        }
    }
    mutating func applyDelivery(_ delivery: AutomationDelivery, analysis: BankNotificationAnalysis? = nil, automaticBalances: Bool = false) throws -> AutomationResult {
        try delivery.validate()
        if seenEvents.contains(delivery.marker) {
            return AutomationResult(title: tr("月记 · 恢复检查完成", "YueJi · Recovery check complete", "YueJi · Semakan pemulihan selesai"), message: tr("此前已处理这次调用，没有重复入账。请查看账本或待确认记录。", "This request was already processed. No duplicate was added. Check the ledger or pending records.", "Permintaan ini telah diproses. Tiada pendua ditambah. Semak lejar atau rekod untuk semakan."),
                                    shouldNotify: delivery.kind == "applePay" || shouldReviewFinancialNotification(delivery.body, title: delivery.title))
        }
        var copy = self
        var result: AutomationResult
        if delivery.kind == "notification" {
            let processed = try copy.processTNGNotification(body: delivery.body, title: delivery.title,
                                                          date: delivery.date ?? delivery.receivedAt, eventID: delivery.eventID, sourceApp: delivery.sourceApp,
                                                          analysis: analysis, automaticBalances: automaticBalances)
            if delivery.date == nil, parseFinancialNotification(delivery.body, title: delivery.title, sourceApp: delivery.sourceApp)?.transactionDate == nil,
               let id = processed.noticeID, let i = copy.tngNotices.firstIndex(where: { $0.id == id }) {
                copy.tngNotices[i].usesReceivedDate = true
            }
            result = AutomationResult(title: processed.expenseID == nil ? tr("月记 · 交易处理结果", "YueJi · Transaction result", "YueJi · Hasil transaksi") : tr("月记 · 已自动记账", "YueJi · Automatically recorded", "YueJi · Direkod secara automatik"),
                                      message: processed.message, expenseID: processed.expenseID, noticeID: processed.noticeID,
                                      shouldNotify: processed.accepted || shouldReviewFinancialNotification(delivery.body, title: delivery.title),
                                      sound: copy.notificationSound(expenseID: processed.expenseID, noticeID: processed.noticeID))
        } else {
            guard let amount = delivery.amount else { throw LedgerError.invalid("Apple Pay 缺少金额，请检查快捷指令。") }
            let date = delivery.applePayDate
            let before = copy.tngNotices.count
            let saved = try copy.addPayment(amount: amount, merchant: delivery.merchant, currency: delivery.currency,
                                            date: date, eventID: delivery.eventID, description: delivery.description, bankAccountID: delivery.bankAccountID)
            if saved, let index = copy.expenses.indices.last { copy.expenses[index].timeSource = delivery.applePayTimeSource }
            if copy.tngNotices.count > before, let index = copy.tngNotices.indices.last {
                copy.tngNotices[index].usesReceivedDate = delivery.applePayTimeSource == "received"
            }
            let entry = saved ? copy.expenses.last : nil
            let pending = copy.tngNotices.count > before ? copy.tngNotices.last : nil
            let detail = entry.map { automaticExpenseDetail($0) } ?? (pending == nil ? tr("这笔付款已记录，没有重复入账。", "This payment is already recorded. No duplicate was added.", "Bayaran ini telah direkod. Tiada pendua ditambah.") : tr("疑似重复，已保留待确认，尚未再次计入消费。", "Possible duplicate kept for review; not added to spending again.", "Kemungkinan pendua disimpan untuk semakan; tidak ditambah semula pada belanja."))
            copy.logAutomation(source: "Apple Pay", outcome: saved ? "saved" : (pending == nil ? "duplicate" : "pending"), detail: detail)
            result = AutomationResult(title: saved ? tr("月记 · 已自动记账", "YueJi · Automatically recorded", "YueJi · Direkod secara automatik") : (pending == nil ? tr("月记 · 未重复记账", "YueJi · Duplicate skipped", "YueJi · Pendua dilangkau") : tr("月记 · Apple Pay 待确认", "YueJi · Apple Pay needs review", "YueJi · Apple Pay perlu semakan")),
                                      message: detail, expenseID: entry?.id, noticeID: pending?.id, sound: saved ? .outgoing : .neutral)
        }
        if let id = result.expenseID {
            // A payment that renews a confirmed schedule is matched to it, or takes the place of
            // the entry the schedule added for that date; otherwise it may look like part of a
            // subscription. Either way the notification says so.
            let renewal = copy.reconcileRenewal(expenseID: id)
            if let note = renewal.message ?? copy.subscriptionCandidate(forExpense: id)?.notificationHint {
                result.message += "\n" + note
            }
        }
        // The marker and money are committed in the same atomic ledger file replacement.
        if let place = delivery.place {
            if let id = result.expenseID, !expenses.contains(where: { $0.id == id }),
               let index = copy.expenses.firstIndex(where: { $0.id == id }),
               place.belongsToRecordingTime(copy.expenses[index].date) { copy.expenses[index].place = place }
            if let id = result.noticeID, !tngNotices.contains(where: { $0.id == id }),
               let index = copy.tngNotices.firstIndex(where: { $0.id == id }),
               place.belongsToRecordingTime(copy.tngNotices[index].date) { copy.tngNotices[index].place = place }
        }
        copy.seenEvents.insert(delivery.marker)
        self = try copy.validated()
        return result
    }
}

final class AutomationInbox {
    static var shared: AutomationInbox { AutomationInbox(folder: LocalStore.shared.folder.appendingPathComponent("AutomationInbox", isDirectory: true)) }
    let folder: URL
    init(folder: URL) { self.folder = folder }
    func save(_ delivery: AutomationDelivery) throws {
        try delivery.validate()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let path = folder.appendingPathComponent(delivery.id + ".json")
        if !FileManager.default.fileExists(atPath: path.path) {
            guard try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).count < 500 else {
                throw LedgerError.invalid("待重试交易已满，请先在自动记账状态页处理。此输入尚未暂存。")
            }
        }
        let bytes = try JSONEncoder().encode(delivery)
        guard bytes.count <= 100_000 else { throw LedgerError.invalid("自动记账输入过长。") }
        try StorageSpace.writing(freeing: [{ StorageSpace.clearCaches() }]) {
            try bytes.write(to: path, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        }
    }
    /// Transactions waiting to be retried, oldest first. A file that can't be read is left where it is and skipped, so
    /// one damaged input never holds up the others; `unreadableCount` says how many there are.
    func pending() throws -> [AutomationDelivery] { try contents().deliveries }
    func unreadableCount() throws -> Int { try contents().unreadable }
    private func contents() throws -> (deliveries: [AutomationDelivery], unreadable: Int) {
        guard FileManager.default.fileExists(atPath: folder.path) else { return ([], 0) }
        let paths: [URL] = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        var deliveries: [AutomationDelivery] = []
        var unreadable = 0
        for path in paths where path.pathExtension == "json" {
            if let delivery = try? read(path) { deliveries.append(delivery) } else { unreadable += 1 }
        }
        deliveries.sort { (a: AutomationDelivery, b: AutomationDelivery) -> Bool in a.receivedAt < b.receivedAt }
        return (deliveries, unreadable)
    }
    private func read(_ path: URL) throws -> AutomationDelivery {
        let bytes = try Data(contentsOf: path)
        guard bytes.count <= 100_000 else { throw LedgerError.invalid("待重试文件异常，请保留文件并检查。") }
        let delivery = try JSONDecoder().decode(AutomationDelivery.self, from: bytes)
        try delivery.validate()
        guard path.deletingPathExtension().lastPathComponent == delivery.id else { throw LedgerError.invalid("待重试文件标识不一致。") }
        return delivery
    }
    func remove(_ delivery: AutomationDelivery) throws {
        try delivery.validate()
        let path = folder.appendingPathComponent(delivery.id + ".json")
        if FileManager.default.fileExists(atPath: path.path) { try FileManager.default.removeItem(at: path) }
    }
}

actor AutomationRecovery {
    private static let cacheLock = NSLock()
    private static var accounts: [String: AutomationRecovery] = [:]
    static var shared: AutomationRecovery {
        let store = LocalStore.shared
        cacheLock.lock(); defer { cacheLock.unlock() }
        if let existing = accounts[store.folder.path] { return existing }
        let worker = AutomationRecovery(store: store)
        accounts[store.folder.path] = worker
        return worker
    }
    private let store: LocalStore
    private let inbox: AutomationInbox
    private let sendsNotifications: Bool
    private var recovering = false
    init(store: LocalStore = .shared, inbox: AutomationInbox? = nil, sendsNotifications: Bool = true) {
        self.store = store
        self.inbox = inbox ?? AutomationInbox(folder: store.folder.appendingPathComponent("AutomationInbox", isDirectory: true))
        self.sendsNotifications = sendsNotifications
    }
    func submit(_ delivery: AutomationDelivery) async throws -> AutomationResult {
        // Failure here is reported as not retained; it must not pretend a recovery copy exists.
        do { try inbox.save(delivery) }
        catch { throw LedgerError.invalid("输入未能暂存，尚未自动入账：" + error.localizedDescription) }
        if delivery.kind == "applePay", delivery.currency.uppercased() != "MYR" {
            _ = try? await AutomaticRates.shared.refresh(delivery.currency.uppercased())
        }
        return try await process(delivery)
    }
    private func process(_ original: AutomationDelivery) async throws -> AutomationResult {
        var delivery = original
        let alreadyProcessed = (try? store.read().seenEvents.contains(delivery.marker)) == true
        let analysis: BankNotificationAnalysis?
        if alreadyProcessed { analysis = nil }
        else { analysis = await BankNotificationAI.analyse(delivery, store: store) }
        let automaticBalances = store.isActive && BankNotificationAI.enabled(for: store)
        var result: AutomationResult
        do { result = try store.change { try $0.applyDelivery(delivery, analysis: analysis, automaticBalances: automaticBalances) } }
        catch {
            delivery.attempts += 1; delivery.lastAttempt = Date()
            delivery.lastError = String(error.localizedDescription.prefix(1000))
            try? inbox.save(delivery) // Original input is already durable.
            throw LedgerError.invalid("交易输入已暂存，等待重试，尚未确认入账：" + error.localizedDescription)
        }
        // A cleanup failure never changes a successful commit; its marker makes recovery safe.
        try? inbox.remove(delivery)
        // Money is already durable. Optional categorization failure must never
        // put the payment back into the inbox or create a second transaction.
        if !alreadyProcessed, let id = result.expenseID,
           let category = await AutomationCategoryAI.refine(expenseID: id, store: store) {
            result.message += "\n" + tr("智能分类：", "AI category: ", "Kategori AI: ") + categoryLabel(category)
        }
        if result.shouldNotify && sendsNotifications && store.isActive {
            await LedgerNotifications.result(title: result.title, body: result.message,
                                             expenseID: result.expenseID, noticeID: result.noticeID, deliveryID: delivery.id, sound: result.sound)
        }
        // A matched renewal moves its schedule on, and its reminders with it.
        if sendsNotifications && store.isActive, let ledger = try? store.read() { await RenewalReminders.sync(ledger) }
        return result
    }
    func retryPending(manual: Bool = false) async -> String? {
        guard !recovering else { return nil }
        recovering = true
        defer { recovering = false }
        do {
            let all = try inbox.pending()
            let eligible = all.filter { delivery in
                manual || (delivery.attempts < 3 && !(delivery.lastAttempt.map { Date().timeIntervalSince($0) < 30 } ?? false))
            }
            var failure: String?
            for delivery in eligible.prefix(30) {
                if delivery.kind == "applePay", delivery.currency.uppercased() != "MYR" {
                    _ = try? await AutomaticRates.shared.refresh(delivery.currency.uppercased())
                }
                do { _ = try await process(delivery) }
                catch { failure = error.localizedDescription }
            }
            return manual ? failure : nil
        } catch { return tr("无法读取待重试交易：", "Unable to read transactions awaiting retry: ", "Tidak dapat membaca transaksi untuk cuba semula: ") + error.localizedDescription }
    }
}

/// What the recovery screen found when the ledger wouldn't open at launch.
struct LedgerRecoveryState {
    /// The ledger opens now, so the failure was passing (a busy file, an iPhone not yet unlocked).
    let opens: Bool
    let snapshot: RestorePreview?
    let unreadableCopy: URL?
}

/// Keep coordinated reads and entry/settlement writes off the UI actor.
actor LedgerRefreshWorker {
    static var shared: LedgerRefreshWorker { LedgerRefreshWorker() }
    private let store: LocalStore
    init(store: LocalStore = .shared) { self.store = store }
    func backups() throws -> [URL] { try Task.checkCancellation(); return try store.backups() }
    func exportBackup() throws -> Data { try Task.checkCancellation(); return try LocalStore.exportData(store.read()) }
    func preview(url: URL) throws -> RestorePreview {
        try Task.checkCancellation()
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        // Coordinate cloud-backed reads so Files can make the selected document available.
        var result: Result<RestorePreview, Error>?
        var error: NSError?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &error) { actual in
            result = Result {
                let size = try actual.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                guard size <= LocalStore.maximumBackupBytes else { throw LocalStore.backupTooLarge() }
                return try RestorePreview(data: Data(contentsOf: actual))
            }
        }
        if let error { throw error }
        guard let result else { throw reviewError("无法读取备份。", "Unable to read the backup.", "Tidak dapat membaca sandaran.") }
        return try result.get()
    }
    func restore(data: Data) throws { try Task.checkCancellation(); try store.restore(data) }
    /// What the recovery screen offers: whether the ledger opens after all, the newest snapshot that does, and a copy
    /// of the unreadable file to share.
    func recoveryState() throws -> LedgerRecoveryState {
        try Task.checkCancellation()
        guard !store.storedLedgerOpens() else { return LedgerRecoveryState(opens: true, snapshot: nil, unreadableCopy: nil) }
        let snapshot: RestorePreview? = try? store.newestOpeningSnapshot()
        let shared: URL = FileManager.default.temporaryDirectory.appendingPathComponent("Recovery", isDirectory: true)
        let copy: URL? = try? store.copyStoredLedger(to: shared)
        return LedgerRecoveryState(opens: false, snapshot: snapshot, unreadableCopy: copy)
    }
    func replaceUnreadable(data: Data) throws { try Task.checkCancellation(); try store.replaceUnreadable(with: data) }
    func mutate<T>(postRecurring: Bool = true, _ action: @Sendable (inout Ledger) throws -> T) throws -> T {
        try Task.checkCancellation()
        return try store.change { ledger in
            let result = try action(&ledger)
            if postRecurring { try ledger.postDue() }
            return result
        }
    }
    func snapshot(postRecurring: Bool) throws -> (ledger: Ledger, signature: Data) {
        try Task.checkCancellation()
        if postRecurring { try store.change { try $0.postDue() } }
        try Task.checkCancellation()
        return try store.readSnapshot()
    }
    func saveExpense(_ entry: Expense, replacing original: Expense?, rememberCategory: Bool, notice: TNGNotice? = nil, screenshotAcknowledged: Set<String> = [], reviewDuplicates: Bool = false) throws {
        try Task.checkCancellation()
        try store.change { ledger in
            if original == nil { try ledger.validateScreenshotImport(entry, acknowledged: screenshotAcknowledged, forceReview: reviewDuplicates) }
            if let notice {
                try ledger.saveNoticeExpense(entry, notice: notice)
            } else if let original {
                guard entry.id == original.id,
                      let i = ledger.expenses.firstIndex(where: { $0.id == original.id }), ledger.expenses[i] == original else {
                    throw reviewError("记录已改变，请重新打开。", "Record changed. Reopen it.", "Rekod berubah. Buka semula.")
                }
                try entry.validateChargeEdit(replacing: original)
                ledger.expenses[i] = entry
            } else {
                guard !ledger.expenses.contains(where: { $0.id == entry.id }) else {
                    throw reviewError("账目已存在，不能重复保存。", "Entry already exists. Cannot save it twice.", "Rekod sudah wujud. Tidak boleh disimpan dua kali.")
                }
                ledger.expenses.append(entry)
            }
            if rememberCategory && (entry.items ?? []).isEmpty && !friendKey(entry.merchant).isEmpty,
               original == nil || original?.category != entry.category {
                ledger.merchantCategories[friendKey(entry.merchant)] = entry.category
            }
        }
    }
    func confirmSettlement(_ plan: SettlementPlan, id: String) throws -> String {
        try Task.checkCancellation()
        return try store.change { try $0.confirmSettlement(plan, id: id) }
    }
}

/// The ledger read last, beside the exact bytes it came from. After a change the app, its reminders, widgets, backup and
/// cloud sync all read the same file within a moment, just while a form closes; only the first of them has to decode it.
/// Any other bytes, from another account or another writer, are always decoded afresh.
enum LedgerReading {
    private static let lock = NSLock()
    private static var last: (ledger: Ledger, data: Data)?
    static func open(_ data: Data) throws -> (ledger: Ledger, data: Data) {
        lock.lock()
        defer { lock.unlock() }
        if let last, last.data == data { return last }
        let ledger: Ledger = try LocalStore.decode(data)
        last = (ledger, data)
        return (ledger, data)
    }
}

/// App UI and App Intent use the same sandbox file. File coordination serializes read-modify-write.
/// No App Group or paid iCloud entitlement is required. Explicit exports use the Files document picker.
final class LocalStore {
    static var shared: LocalStore {
        let root = defaultFolder
        let selected = UserDefaults.standard.string(forKey: "activeLedgerFolder.v1")
        let folder = selected.map { root.appendingPathComponent("Accounts", isDirectory: true).appendingPathComponent($0, isDirectory: true) } ?? root
        return LocalStore(folder: folder, managed: true)
    }
    private static var defaultFolder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("YueJi", isDirectory: true)
    }
    private let managed: Bool
    let folder: URL
    var isActive: Bool { !managed || folder == Self.shared.folder }
    init(folder: URL? = nil, managed: Bool = false) {
        self.folder = folder ?? Self.defaultFolder
        self.managed = managed
    }
    /// Existing installations keep their original folder. Other accounts get a
    /// separate directory containing ledger, backups, recovery file and inbox.
    static func accountStore(userID: UUID, server: String, root: URL? = nil) throws -> LocalStore {
        let root = root ?? defaultFolder
        let legacy = LocalStore(folder: root)
        if let link = try legacy.cloudLink() {
            if link.accepts(userID: userID, server: server) { _ = try legacy.read(); return legacy }
        } else {
            // Claim the guest ledger once, before any network upload can occur.
            _ = try legacy.read()
            try legacy.writeCloudLink(CloudLink(userID: userID, server: server))
            return legacy
        }
        let key = SHA256.hash(data: Data((server + "|" + userID.uuidString).utf8)).map { String(format: "%02x", $0) }.joined()
        let target = LocalStore(folder: root.appendingPathComponent("Accounts", isDirectory: true).appendingPathComponent(key, isDirectory: true))
        try target.writeCloudLink(try target.cloudLink() ?? CloudLink(userID: userID, server: server))
        guard try target.cloudLink()?.accepts(userID: userID, server: server) == true else { throw CloudFailure.accountMismatch }
        _ = try target.read() // Corrupt account data must not become an empty ledger.
        return target
    }
    static func activate(_ store: LocalStore) {
        if store.folder == defaultFolder { UserDefaults.standard.removeObject(forKey: "activeLedgerFolder.v1") }
        else { UserDefaults.standard.set(store.folder.lastPathComponent, forKey: "activeLedgerFolder.v1") }
    }
    private var file: URL { folder.appendingPathComponent("ledger.json") }
    private var backupFolder: URL { folder.appendingPathComponent("Backups", isDirectory: true) }
    /// The largest ledger that is saved. Without indentation it holds about a third more entries than it used to.
    static let maximumLedgerBytes = 20_000_000
    /// A backup also carries settings and a payment QR, so a ledger that can be saved always has backups that open.
    static let maximumBackupBytes = 26_000_000
    static func encode(_ ledger: Ledger) throws -> Data { let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]; encoder.dateEncodingStrategy = .iso8601; return try encoder.encode(ledger) }
    static func exportData(_ ledger: Ledger) throws -> Data {
        var copy = try ledger.validated(); copy.backupCreatedAt = Date()
        // Settings kept on the iPhone (tax estimate, challenges, car renewals…) travel inside every backup.
        copy.deviceSettings = DeviceSettingsStore.capture(folder: LocalStore.shared.folder.lastPathComponent)
        return try encode(copy)
    }
    static func backupTooLarge() -> LedgerError {
        reviewError("备份不能超过 26 MB。", "Backup must not exceed 26 MB.", "Sandaran tidak boleh melebihi 26 MB.")
    }
    var recoveryFile: URL { folder.appendingPathComponent("before-last-restore.json") }
    static func decode(_ data: Data) throws -> Ledger { guard data.count <= maximumBackupBytes else { throw backupTooLarge() }; let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601; return try decoder.decode(Ledger.self, from: data).validated() }
    private func prepare() throws { try FileManager.default.createDirectory(at: backupFolder, withIntermediateDirectories: true) }
    /// No ledger file means a new installation, unless a snapshot with records says there was one: a snapshot is only
    /// made from a ledger that existed. Then the recovery screen offers it, rather than an empty app hiding the loss.
    private func emptyWhenNew() throws -> Ledger {
        guard let snapshot = try newestOpeningSnapshot() else { return Ledger() }
        let ledger: Ledger = snapshot.ledger
        guard ledger.expenses.isEmpty, ledger.incomes.isEmpty, ledger.bankAccounts.isEmpty, ledger.savingsGoals.isEmpty,
              ledger.recurring.isEmpty, ledger.budgets.isEmpty else {
            throw reviewError("账本文件不见了，但本机还有自动保存的副本。", "The ledger file is missing, but this iPhone still has automatic copies of it.", "Fail lejar tiada, tetapi iPhone ini masih mempunyai salinan automatiknya.")
        }
        return Ledger()
    }
    private func readUnlocked() throws -> Ledger {
        guard FileManager.default.fileExists(atPath: file.path) else { return try emptyWhenNew() }
        return try LedgerReading.open(Data(contentsOf: file)).ledger // Corrupt data is never silently replaced with an empty ledger.
    }
    func read() throws -> Ledger {
        try readSnapshot().ledger
    }
    // Compare the actual stored bytes; re-encoding Set values need not preserve their order.
    func readSnapshot() throws -> (ledger: Ledger, signature: Data) {
        try prepare()
        if !FileManager.default.fileExists(atPath: file.path) { return (try emptyWhenNew(), Data()) }
        var output: Result<(ledger: Ledger, signature: Data), Error> = .failure(LedgerError.invalid("无法读取账本。"))
        var error: NSError?
        NSFileCoordinator().coordinate(readingItemAt: file, options: [], error: &error) { _ in
            output = Result {
                let read = try LedgerReading.open(Data(contentsOf: self.file))
                return (read.ledger, read.data)
            }
        }
        if let error { throw error }
        return try output.get()
    }
    @discardableResult func change<T>(_ action: (inout Ledger) throws -> T) throws -> T {
        try prepare()
        if managed, let link = try cloudLink() {
            guard let credential = try CloudCredentials.read(), link.accepts(userID: credential.session.user.id, server: credential.server) else {
                throw CloudFailure.session
            }
        }
        var committed = false
        var saved: Ledger?
        defer {
            // After file coordination releases its lock; isolated test/preview stores do
            // not trigger external writes. A cloud failure never rolls back local money.
            if committed, managed {
                let current = isActive ? saved : nil
                Task { @MainActor in
                    AutoBackup.ledgerDidChange()
                    CloudAccount.shared.ledgerDidChange()
                    // Background recording (Shortcuts, notifications) updates the widgets too.
                    if let current { WidgetBridge.publish(current) }
                }
                if let current {
                    Task { await ChargeWatchNotifier.shared.check() }
                    Task { await FuelSubsidyNotifier.shared.check() }
                    let owing: Set<String> = FriendFollowUp.owing(current)
                    Task { await FriendFollowUp.prune(keeping: owing) }
                }
            }
        }
        var output: Result<T, Error> = .failure(LedgerError.invalid("账本正忙，请重试。"))
        var error: NSError?
        NSFileCoordinator().coordinate(writingItemAt: file, options: .forMerging, error: &error) { _ in
            output = Result {
                var ledger = try self.readUnlocked()
                // As it is stored now: the snapshot that goes beside the change is made from this.
                let before: Ledger = ledger
                let previous = try Self.encode(before)
                let result = try action(&ledger)
                // Settings from a restored backup are put back on the iPhone, never kept in the live ledger.
                ledger.deviceSettings = nil
                let next = try Self.encode(ledger.validated())
                guard next.count <= Self.maximumLedgerBytes else {
                    throw reviewError("账本已达 20 MB 上限，这次更改没有保存。请先删除不再需要的旧记录。", "Your ledger has reached its 20 MB limit, so this change wasn't saved. Delete old records you no longer need first.", "Lejar anda telah mencapai had 20 MB, jadi perubahan ini tidak disimpan. Padam rekod lama yang tidak diperlukan dahulu.")
                }
                if previous != next {
                    let copy: Data = try Self.exportData(before)
                    let copyURL: URL = self.backupFolder.appendingPathComponent(LedgerSnapshots.name(at: Date()))
                    // On a full iPhone, downloaded price files make way first, then the oldest snapshots.
                    try StorageSpace.writing(freeing: [{ StorageSpace.clearCaches() }, { self.trimSnapshots(to: 10) }]) {
                        try copy.write(to: copyURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
                        try next.write(to: self.file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
                    }
                    committed = true
                    saved = ledger
                    // The money is saved: tidying up must never report it as a failure, or it would be entered twice.
                    self.rotateSnapshots()
                }
                return result
            }
        }
        if let error { throw error }
        return try output.get()
    }
    /// The snapshots on this iPhone, newest first.
    func backups() throws -> [URL] {
        LedgerSnapshots.ordered(try snapshotNames(), now: Date()).map { backupFolder.appendingPathComponent($0) }
    }
    private func snapshotNames() throws -> [String] {
        try prepare()
        return try FileManager.default.contentsOfDirectory(atPath: backupFolder.path).filter { $0.hasSuffix(".json") }
    }
    private func rotateSnapshots() {
        let names: [String] = (try? snapshotNames()) ?? []
        for name in LedgerSnapshots.expired(names, now: Date()) {
            try? FileManager.default.removeItem(at: backupFolder.appendingPathComponent(name))
        }
    }
    private func trimSnapshots(to count: Int) {
        for url in ((try? backups()) ?? []).dropFirst(count) { try? FileManager.default.removeItem(at: url) }
    }
    func restore(_ data: Data) throws {
        let imported = try Self.decode(data)
        try change { ledger in
            // Independent recovery copy is not removed by the 30-snapshot rotation.
            try Self.exportData(ledger).write(to: recoveryFile, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            var next = imported; next.seenEvents.formUnion(ledger.seenEvents)
            next.postedRecurring.formUnion(ledger.postedRecurring); ledger = next
        }
        if let settings = imported.deviceSettings {
            DeviceSettingsStore.apply(settings, folder: folder.lastPathComponent)
            Task { await CarCosts.syncReminders() }
        }
    }

    // MARK: Recovery when the ledger can't be read

    /// Where a ledger that couldn't be read is kept once something else has taken its place. Never rotated.
    var unreadableFolder: URL { folder.appendingPathComponent("Unreadable", isDirectory: true) }

    /// Whether the stored ledger opens: true when there is none yet, false when its bytes fail to decode or validate,
    /// or when the file has gone but its snapshots have not.
    func storedLedgerOpens() -> Bool { (try? readSnapshot()) != nil }

    /// A copy of the stored ledger exactly as it is, in `directory`, for sending when it can't be read.
    func copyStoredLedger(to directory: URL) throws -> URL? {
        guard FileManager.default.fileExists(atPath: file.path) else { return nil }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let stamp: String = String(Int(Date().timeIntervalSince1970))
        let copy: URL = directory.appendingPathComponent("YueJi-unreadable-ledger-" + stamp + ".json")
        if FileManager.default.fileExists(atPath: copy.path) { try FileManager.default.removeItem(at: copy) }
        try FileManager.default.copyItem(at: file, to: copy)
        return copy
    }

    /// The newest automatic snapshot (one is kept before every change) that still opens, newest first.
    func newestOpeningSnapshot() throws -> RestorePreview? {
        for url in try backups() {
            guard let data = try? Data(contentsOf: url), let preview = try? RestorePreview(data: data) else { continue }
            return preview
        }
        return nil
    }

    /// Puts `data` in place of a ledger that can't be read. The unreadable file is moved to `unreadableFolder`, never
    /// deleted, and a ledger that opens is never replaced here: that goes through `restore`, which keeps its own copy.
    func replaceUnreadable(with data: Data) throws {
        let imported = try Self.decode(data)
        try prepare()
        if managed, let link = try cloudLink() {
            guard let credential = try CloudCredentials.read(), link.accepts(userID: credential.session.user.id, server: credential.server) else {
                throw CloudFailure.session
            }
        }
        // The cloud may hold changes this copy doesn't. Without a synced fingerprint, the next sync asks which ledger to
        // keep instead of uploading the older one over it.
        if !storedLedgerOpens(), var link = try cloudLink(), link.fingerprint != nil {
            link.fingerprint = nil
            try writeCloudLink(link)
        }
        var failure: Error?
        var coordinationError: NSError?
        NSFileCoordinator().coordinate(writingItemAt: file, options: .forReplacing, error: &coordinationError) { _ in
            do {
                let manager = FileManager.default
                if manager.fileExists(atPath: self.file.path) {
                    if (try? Self.decode(Data(contentsOf: self.file))) != nil {
                        throw reviewError("账本已经可以打开，请到设置的“备份与导出”恢复。", "Your ledger opens again. To go back to a backup, use Backups & export in Settings.", "Lejar anda boleh dibuka semula. Untuk kembali ke sandaran, guna Sandaran & eksport dalam Tetapan.")
                    }
                    try manager.createDirectory(at: self.unreadableFolder, withIntermediateDirectories: true)
                    let kept: URL = self.unreadableFolder.appendingPathComponent("ledger-" + String(Int(Date().timeIntervalSince1970 * 1000)) + ".json")
                    try manager.copyItem(at: self.file, to: kept)
                }
                var next = imported
                next.deviceSettings = nil
                try Self.encode(next.validated()).write(to: self.file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            } catch { failure = error }
        }
        if let coordinationError { throw coordinationError }
        if let failure { throw failure }
        if let settings = imported.deviceSettings {
            DeviceSettingsStore.apply(settings, folder: folder.lastPathComponent)
            Task { await CarCosts.syncReminders() }
        }
        if managed {
            // The same follow-up as any change: a fresh automatic backup, and cloud sync weighs the recovered ledger.
            Task { @MainActor in
                AutoBackup.ledgerDidChange()
                CloudAccount.shared.ledgerDidChange()
            }
        }
    }

    func cloudLink() throws -> CloudLink? {
        let url = folder.appendingPathComponent("cloud-link.json")
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try JSONDecoder().decode(CloudLink.self, from: Data(contentsOf: url))
    }
    func writeCloudLink(_ link: CloudLink) throws {
        try prepare()
        let url = folder.appendingPathComponent("cloud-link.json")
        var failure: Error?
        var coordinationError: NSError?
        NSFileCoordinator().coordinate(writingItemAt: url, options: .forReplacing, error: &coordinationError) { actual in
            do {
                if let previous = try self.cloudLink(), !previous.accepts(userID: link.userID, server: link.server) { throw CloudFailure.accountMismatch }
                try JSONEncoder().encode(link).write(to: actual, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            } catch { failure = error }
        }
        if let coordinationError { throw coordinationError }
        if let failure { throw failure }
    }
    func replaceFromCloud(_ imported: Ledger, expectedFingerprint: String) throws {
        let imported = try imported.validated()
        try change { ledger in
            // Recheck under the write lock so a payment arriving during the download
            // cannot be silently replaced. Cloud restores never merge unrelated IDs.
            guard try CloudFingerprint.make(ledger) == expectedFingerprint else { throw CloudFailure.changed }
            try Self.exportData(ledger).write(to: recoveryFile, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            ledger = imported
        }
    }
}
