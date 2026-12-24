import SwiftUI
import UIKit
import UniformTypeIdentifiers
import CryptoKit

/// Automatic copies of the ledger in an external folder picked in Files. iCloud Drive
/// is recommended; local folders do not protect against losing the phone. The app's
/// own container is rejected because it is removed on uninstall.
/// Access to the folder is kept with a security-scoped bookmark, so no iCloud entitlement
/// is needed. Each copy is the same complete JSON backup as "Save a complete backup".

/// How often a copy is made.
enum AutoBackupFrequency: String, CaseIterable, Identifiable {
    case everyChange, daily, weekly
    var id: String { rawValue }
    /// A little under the period, so a copy made one evening is renewed the next.
    var interval: TimeInterval {
        switch self { case .everyChange: return 0; case .daily: return 20 * 3600; case .weekly: return 6.5 * 24 * 3600 }
    }
    var label: String {
        switch self {
        case .everyChange: return tr("每次更改后", "After every change", "Selepas setiap perubahan")
        case .daily: return tr("每天", "Daily", "Harian")
        case .weekly: return tr("每周", "Weekly", "Mingguan")
        }
    }
}

/// The settings and status, in UserDefaults so the settings page can observe them.
enum AutoBackupKeys {
    static let bookmark = "autoBackupBookmark"
    static let folderName = "autoBackupFolderName"
    static let frequency = "autoBackupFrequency"
    static let keep = "autoBackupKeep"
    /// When the newest copy was written (seconds since 1970).
    static let lastDate = "autoBackupLastDate"
    /// When the folder was last brought up to date, with or without a new copy.
    static let lastChecked = "autoBackupLastChecked"
    static let lastFile = "autoBackupLastFile"
    /// SHA-256 of the ledger file the newest copy was made from.
    static let lastHash = "autoBackupLastHash"
    static let lastError = "autoBackupLastError"
    /// When the backup began to fail; absent while it works.
    static let failingSince = "autoBackupFailingSince"
    static let defaultKeep = 14
    static let keepChoices = [7, 14, 30]
}

/// Names of the automatic copies, and which ones to remove.
enum AutoBackupFiles {
    static let prefix = "YueJi-auto-"
    /// "YueJi-auto-2026-10-24-183005.json": sorts by time.
    static func name(for date: Date, timeZone: TimeZone = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd-HHmmss"
        return prefix + formatter.string(from: date) + ".json"
    }
    /// The automatic copy a folder entry stands for, or nil for anything else. iCloud Drive
    /// lists a copy that is only in the cloud as ".name.icloud".
    static func backupName(of entry: String) -> String? {
        var name = entry
        if name.hasPrefix("."), name.hasSuffix(".icloud") { name = String(name.dropFirst().dropLast(7)) }
        guard name.hasPrefix(prefix), name.hasSuffix(".json") else { return nil }
        let stem = String(name.dropFirst(prefix.count).dropLast(5))
        // Keep old backups readable; new names also have milliseconds and a UUID to
        // prevent rapid saves or another installation from overwriting a copy.
        let pattern = #"^\d{4}-\d{2}-\d{2}-\d{6}(-\d{3}-[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12})?$"#
        guard stem.range(of: pattern, options: .regularExpression) != nil else { return nil }
        return name
    }
    /// The folder entries holding automatic copies older than the newest `keep`. Nothing
    /// else in the folder is ever included. Copies dated in the future, made while the clock was
    /// wrong, are counted on their own: otherwise every correct copy would look older and go.
    static func expired(_ entries: [String], keep: Int, now: Date = Date()) -> [String] {
        let copies = entries.compactMap { entry in backupName(of: entry).map { (entry: entry, name: $0) } }
            .sorted { $0.name > $1.name }
        let limit: String = name(for: now.addingTimeInterval(LedgerSnapshots.clockTolerance))
        let current = copies.filter { $0.name <= limit }
        let ahead = copies.filter { $0.name > limit }
        let count: Int = max(1, keep)
        return current.dropFirst(count).map { $0.entry } + ahead.dropFirst(count).map { $0.entry }
    }
}

enum AutoBackupPolicy {
    static func isDue(now: Date, last: Date?, frequency: AutoBackupFrequency) -> Bool {
        guard let last else { return true }
        // A clock moved back makes it due rather than never.
        return now < last || now.timeIntervalSince(last) >= frequency.interval
    }
}

enum AutoBackupOutcome: Equatable {
    case notConfigured, notDue, busy
    /// Nothing changed since the newest copy, which is still in the folder.
    case unchanged
    case saved(file: String)
    case failed(String)
}

struct AutoBackupJob {
    let bookmark: Data
    let force: Bool
    let lastHash: String?
    let keep: Int
    let now: Date
}

struct AutoBackupResult {
    var outcome: AutoBackupOutcome
    var hash: String? = nil
    /// iOS asked for a fresh bookmark: the folder moved or was renamed.
    var refreshedBookmark: Data? = nil
}

/// Reads the ledger and writes the copy away from the main actor.
actor AutoBackupWriter {
    static var shared: AutoBackupWriter { AutoBackupWriter() }
    private let store: LocalStore
    init(store: LocalStore = .shared) { self.store = store }

    func validateDestination(_ folder: URL) throws {
        let access = folder.startAccessingSecurityScopedResource()
        defer { if access { folder.stopAccessingSecurityScopedResource() } }
        // A fresh install must not rotate its previous installation's history by
        // configuring an empty ledger over the old backup folder.
        if try store.readSnapshot().signature.isEmpty, try Self.hasCopy(in: folder) {
            throw reviewError("此文件夹里已有备份。请先恢复以前的账本，或选择一个新的空文件夹。", "This folder already contains backups. Restore your previous ledger first, or choose a new empty folder.", "Folder ini sudah mengandungi sandaran. Pulihkan lejar terdahulu dahulu, atau pilih folder kosong baharu.")
        }
    }

    func perform(_ job: AutoBackupJob) -> AutoBackupResult {
        var stale = false
        let folder: URL
        do {
            folder = try URL(resolvingBookmarkData: job.bookmark, options: [], relativeTo: nil, bookmarkDataIsStale: &stale)
        } catch {
            return AutoBackupResult(outcome: .failed(tr("找不到备份文件夹，请重新选择。", "The backup folder can't be found. Choose it again.", "Folder sandaran tidak ditemui. Pilih semula.")))
        }
        let access = folder.startAccessingSecurityScopedResource()
        defer { if access { folder.stopAccessingSecurityScopedResource() } }
        var result: AutoBackupResult
        do {
            let snapshot = try store.readSnapshot()
            let hash = Self.digest(snapshot.signature)
            if !job.force, hash == job.lastHash, try Self.hasCopy(in: folder) {
                result = AutoBackupResult(outcome: .unchanged, hash: hash)
            } else {
                let name = try Self.write(LocalStore.exportData(snapshot.ledger), into: folder, now: job.now, keep: job.keep)
                result = AutoBackupResult(outcome: .saved(file: name), hash: hash)
            }
            Self.syncReceipts(in: folder, claimIDs: Set(snapshot.ledger.taxReliefClaims.map(\.id)))
            Self.syncPhotos(in: folder, remoteName: PriceReceiptPhotos.backupFolderName, local: PriceReceiptPhotos.directory,
                            ids: Set(snapshot.ledger.priceChecks.map(\.id)))
        } catch {
            result = AutoBackupResult(outcome: .failed(error.localizedDescription))
        }
        if stale {
            result.refreshedBookmark = try? folder.bookmarkData(options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil)
        }
        return result
    }

    static func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// Writes one copy, then removes the automatic copies past `keep`. File coordination
    /// lets iCloud Drive see only whole files.
    static func write(_ data: Data, into folder: URL, now: Date, keep: Int) throws -> String {
        // Round-trip validation happens before any existing copies can be rotated.
        _ = try LocalStore.decode(data)
        let milliseconds = Int((now.timeIntervalSince1970 - floor(now.timeIntervalSince1970)) * 1000)
        let name = String(AutoBackupFiles.name(for: now).dropLast(5)) + String(format: "-%03d-", milliseconds) + UUID().uuidString + ".json"
        try coordinate(writing: folder.appendingPathComponent(name), options: .forReplacing) { url in
            try data.write(to: url, options: .atomic)
        }
        let entries = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        for entry in AutoBackupFiles.expired(entries, keep: keep, now: now) where entry != name {
            // A copy that can't be removed now is tried again next time.
            try? coordinate(writing: folder.appendingPathComponent(entry), options: .forDeleting) { url in
                try FileManager.default.removeItem(at: url)
            }
        }
        return name
    }

    /// Receipt photos are too big for the backup file, so each is copied once into "YueJi-receipts" beside the copies
    /// and never rotated. Photos missing on this iPhone (after a reinstall) are copied back for claims the ledger has.
    static func syncReceipts(in folder: URL, claimIDs: Set<String>) {
        syncPhotos(in: folder, remoteName: TaxReceiptStore.backupFolderName, local: TaxReceiptStore.directory, ids: claimIDs)
    }
    /// Copies photos named "<id>.jpg" from `local` into `remoteName` beside the backups, and back for the IDs the
    /// ledger still has. Used for tax relief receipts and price-only receipts.
    static func syncPhotos(in folder: URL, remoteName: String, local: URL, ids claimIDs: Set<String>) {
        let fileManager = FileManager.default
        let remote: URL = folder.appendingPathComponent(remoteName, isDirectory: true)
        let localNames: [String] = ((try? fileManager.contentsOfDirectory(atPath: local.path)) ?? []).filter { $0.hasSuffix(".jpg") }
        if !localNames.isEmpty { try? fileManager.createDirectory(at: remote, withIntermediateDirectories: true) }
        let remoteEntries: [String] = (try? fileManager.contentsOfDirectory(atPath: remote.path)) ?? []
        var remoteNames = Set<String>()
        for entry in remoteEntries where entry.hasSuffix(".jpg") { remoteNames.insert(entry) }
        for name in localNames where !remoteNames.contains(name) {
            try? coordinate(writing: remote.appendingPathComponent(name), options: .forReplacing) { url in
                try fileManager.copyItem(at: local.appendingPathComponent(name), to: url)
            }
        }
        let present = Set(localNames)
        for entry in remoteEntries {
            // iCloud Drive lists a photo that is only in the cloud as ".name.icloud": ask for it now, copy it next time.
            let cloudOnly: Bool = entry.hasPrefix(".") && entry.hasSuffix(".icloud")
            let name: String = cloudOnly ? String(entry.dropFirst().dropLast(7)) : entry
            guard name.hasSuffix(".jpg"), !present.contains(name), claimIDs.contains(String(name.dropLast(4))) else { continue }
            let source: URL = remote.appendingPathComponent(name)
            if cloudOnly {
                try? fileManager.startDownloadingUbiquitousItem(at: source)
                continue
            }
            try? fileManager.createDirectory(at: local, withIntermediateDirectories: true)
            try? fileManager.copyItem(at: source, to: local.appendingPathComponent(name))
        }
    }

    static func hasCopy(in folder: URL) throws -> Bool {
        try FileManager.default.contentsOfDirectory(atPath: folder.path).contains { AutoBackupFiles.backupName(of: $0) != nil }
    }

    private static func coordinate(writing url: URL, options: NSFileCoordinator.WritingOptions, _ body: (URL) throws -> Void) throws {
        var coordinationError: NSError?
        var bodyError: Error?
        NSFileCoordinator().coordinate(writingItemAt: url, options: options, error: &coordinationError) { actual in
            do { try body(actual) } catch { bodyError = error }
        }
        if let coordinationError { throw coordinationError }
        if let bodyError { throw bodyError }
    }
}

/// Every-change mode also runs after committed writes. Daily/weekly modes are checked
/// on opening/leaving the app. "Back up now" always writes one.
@MainActor enum AutoBackup {
    private static var running = false
    private static var changePending = false

    static var isConfigured: Bool { UserDefaults.standard.data(forKey: AutoBackupKeys.bookmark) != nil }
    static var frequency: AutoBackupFrequency {
        AutoBackupFrequency(rawValue: UserDefaults.standard.string(forKey: AutoBackupKeys.frequency) ?? "") ?? .everyChange
    }
    static var keep: Int {
        let value = UserDefaults.standard.integer(forKey: AutoBackupKeys.keep)
        return value > 0 ? value : AutoBackupKeys.defaultKeep
    }

    @discardableResult
    static func run(force: Bool = false, now: Date = Date()) async -> AutoBackupOutcome {
        let defaults = UserDefaults.standard
        guard let bookmark = defaults.data(forKey: AutoBackupKeys.bookmark) else { return .notConfigured }
        let checked = defaults.object(forKey: AutoBackupKeys.lastChecked) as? Double
        guard force || AutoBackupPolicy.isDue(now: now, last: checked.map { Date(timeIntervalSince1970: $0) }, frequency: frequency) else {
            return .notDue
        }
        guard !running else { return .busy }
        running = true
        defer {
            running = false
            // A commit arriving while IO is suspended must get its own fresh snapshot.
            if changePending {
                changePending = false
                ledgerDidChange()
            }
        }
        let job = AutoBackupJob(bookmark: bookmark, force: force, lastHash: defaults.string(forKey: AutoBackupKeys.lastHash), keep: keep, now: now)
        var result = await AutoBackupWriter.shared.perform(job)
        if case .failed = result.outcome {
            // A transient file-provider failure gets one retry before surfacing an error.
            // Keep the same snapshot policy and never switch folders during the retry.
            do {
                try await Task.sleep(for: .seconds(1))
                if defaults.data(forKey: AutoBackupKeys.bookmark) == bookmark {
                    result = await AutoBackupWriter.shared.perform(job)
                }
            } catch { }
        }
        record(result, now: now, bookmark: bookmark)
        return result.outcome
    }

    private static func record(_ result: AutoBackupResult, now: Date, bookmark: Data) {
        let defaults = UserDefaults.standard
        // The folder may have been changed or turned off while the copy was being made.
        guard defaults.data(forKey: AutoBackupKeys.bookmark) == bookmark else { return }
        if let refreshed = result.refreshedBookmark { defaults.set(refreshed, forKey: AutoBackupKeys.bookmark) }
        switch result.outcome {
        case .saved(let file):
            defaults.set(now.timeIntervalSince1970, forKey: AutoBackupKeys.lastDate)
            defaults.set(now.timeIntervalSince1970, forKey: AutoBackupKeys.lastChecked)
            defaults.set(file, forKey: AutoBackupKeys.lastFile)
            defaults.set(result.hash, forKey: AutoBackupKeys.lastHash)
            defaults.removeObject(forKey: AutoBackupKeys.lastError)
            defaults.removeObject(forKey: AutoBackupKeys.failingSince)
        case .unchanged:
            defaults.set(now.timeIntervalSince1970, forKey: AutoBackupKeys.lastChecked)
            defaults.removeObject(forKey: AutoBackupKeys.lastError)
            defaults.removeObject(forKey: AutoBackupKeys.failingSince)
        case .failed(let message):
            defaults.set(message, forKey: AutoBackupKeys.lastError)
            // Starts again if the clock has since moved back past it.
            let since: Double = defaults.double(forKey: AutoBackupKeys.failingSince)
            if since <= 0 || since > now.timeIntervalSince1970 { defaults.set(now.timeIntervalSince1970, forKey: AutoBackupKeys.failingSince) }
        case .notConfigured, .notDue, .busy:
            break
        }
    }

    /// Keeps access to a folder picked in Files. A new folder starts its own history.
    static func choose(_ url: URL) async throws {
        let path = url.resolvingSymlinksInPath().standardizedFileURL.path
        let home = URL(fileURLWithPath: NSHomeDirectory()).resolvingSymlinksInPath().standardizedFileURL.path
        guard path != home, !path.hasPrefix(home + "/") else {
            throw reviewError("请选择 iCloud Drive 中的文件夹，不要选择月记自己的文件夹。", "Choose a folder in iCloud Drive, outside YueJi's own folder.", "Pilih folder dalam iCloud Drive, di luar folder YueJi sendiri.")
        }
        try await AutoBackupWriter.shared.validateDestination(url)
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let bookmark = try url.bookmarkData(options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil)
        let defaults = UserDefaults.standard
        clearStatus()
        defaults.set(bookmark, forKey: AutoBackupKeys.bookmark)
        defaults.set(FileManager.default.displayName(atPath: url.path), forKey: AutoBackupKeys.folderName)
    }

    /// Stops making copies. The copies already in the folder stay there.
    static func turnOff() {
        changePending = false
        let defaults = UserDefaults.standard
        defaults.removeObject(forKey: AutoBackupKeys.bookmark)
        defaults.removeObject(forKey: AutoBackupKeys.folderName)
        clearStatus()
    }

    private static func clearStatus() {
        let defaults = UserDefaults.standard
        for key in [AutoBackupKeys.lastDate, AutoBackupKeys.lastChecked, AutoBackupKeys.lastFile, AutoBackupKeys.lastHash, AutoBackupKeys.lastError, AutoBackupKeys.failingSince] {
            defaults.removeObject(forKey: key)
        }
    }

    /// On leaving the app iOS allows a short while; the copy is written atomically, so one
    /// cut short leaves no partial file and is made again next time.
    static func runInBackground() {
        guard isConfigured else { return }
        let token = BackgroundTaskToken()
        token.begin()
        Task {
            await run()
            token.end()
        }
    }

    /// Called only after a committed write in the production store, including Shortcuts.
    static func ledgerDidChange() {
        guard isConfigured, frequency == .everyChange else { return }
        if running { changePending = true; return }
        runInBackground()
    }
}

/// The background time for one copy, ended once by whichever comes first: the copy or iOS.
final class BackgroundTaskToken: @unchecked Sendable {
    private let lock = NSLock()
    private var id = UIBackgroundTaskIdentifier.invalid
    private var ended = false
    @MainActor func begin() {
        let started = UIApplication.shared.beginBackgroundTask(withName: "YueJi backup") { [weak self] in self?.end() }
        lock.lock()
        if ended {
            lock.unlock()
            UIApplication.shared.endBackgroundTask(started)
            return
        }
        id = started
        lock.unlock()
    }
    func end() {
        lock.lock()
        let current = id
        id = .invalid
        ended = true
        lock.unlock()
        guard current != .invalid else { return }
        DispatchQueue.main.async { UIApplication.shared.endBackgroundTask(current) }
    }
}

// MARK: - Settings

/// The automatic backup settings at the top of Backups & export.
struct AutoBackupSection: View {
    @Environment(\.locale) private var uiLocale
    @EnvironmentObject private var model: LedgerModel
    @AppStorage(AutoBackupKeys.bookmark) private var bookmark = Data()
    @AppStorage(AutoBackupKeys.folderName) private var folderName = ""
    @AppStorage(AutoBackupKeys.frequency) private var frequency = AutoBackupFrequency.everyChange.rawValue
    @AppStorage(AutoBackupKeys.keep) private var keep = AutoBackupKeys.defaultKeep
    @AppStorage(AutoBackupKeys.lastDate) private var lastDate = 0.0
    @AppStorage(AutoBackupKeys.lastError) private var lastError = ""
    @State private var choosing = false
    @State private var working = false
    @State private var confirmingOff = false
    var body: some View {
        let _ = uiLocale.identifier
        Section {
            if bookmark.isEmpty {
                chooseButton(tr("选择备份文件夹", "Choose a backup folder", "Pilih folder sandaran"), symbol: "folder.badge.plus")
                    .accessibilityIdentifier("backup.auto.choose")
            } else {
                BackupStatusRow(lastDate: lastDate, folder: folderName, failure: lastError)
                Button(action: backUpNow) {
                    HStack {
                        Label(tr("立即备份", "Back up now", "Sandarkan sekarang"), systemImage: "arrow.clockwise.icloud")
                        Spacer(minLength: 8)
                        if working { ProgressView().controlSize(.small) }
                    }
                }
                .disabled(working)
                .accessibilityIdentifier("backup.auto.now")
                Picker(tr("频率", "How often", "Kekerapan"), selection: $frequency) {
                    ForEach(AutoBackupFrequency.allCases) { Text($0.label).tag($0.rawValue) }
                }
                .onChange(of: frequency) { _, _ in backUpNow() }
                Picker(tr("保留", "Keep", "Simpan"), selection: $keep) {
                    ForEach(AutoBackupKeys.keepChoices, id: \.self) { count in Text(copies(count)).tag(count) }
                }
                chooseButton(tr("更换文件夹", "Change folder", "Tukar folder"), symbol: "folder")
                Button(tr("关闭自动备份", "Turn off automatic backup", "Matikan sandaran automatik"), role: .destructive) {
                    confirmingOff = true
                }
                .confirmationDialog(tr("关闭自动备份？", "Turn off automatic backup?", "Matikan sandaran automatik?"), isPresented: $confirmingOff, titleVisibility: .visible) {
                    Button(tr("关闭", "Turn off", "Matikan"), role: .destructive) { AutoBackup.turnOff() }
                } message: {
                    Text(tr("已经存在文件夹里的备份会保留。", "Copies already in the folder stay there.", "Salinan yang sudah ada dalam folder kekal di sana."))
                }
            }
        } header: {
            Text(tr("自动备份", "Automatic backup", "Sandaran automatik"))
        } footer: {
            VStack(alignment: .leading, spacing: 8) {
                if bookmark.isEmpty {
                    Text(tr("在 iCloud Drive 新建一个「YueJi Backups」文件夹并选择它，备份就会留在 App 外。只存在本机的文件夹不能保护手机遗失后的数据。",
                            "Create a YueJi Backups folder in iCloud Drive and choose it, so your copies stay outside the app. A folder kept only on this iPhone is lost together with it.",
                            "Cipta folder YueJi Backups dalam iCloud Drive dan pilihnya supaya salinan kekal di luar aplikasi. Folder yang hanya ada pada iPhone ini tidak melindungi data jika telefon hilang."))
                } else {
                    Text(tr("备份成功表示文件已写入，不代表 iCloud 已完成上传。卸载前请在「文件」里确认已上传。",
                            "Backed up means the file was written; iCloud may still be uploading it. Before uninstalling, check in Files that it has uploaded.",
                            "Disandarkan bermaksud fail telah ditulis; iCloud mungkin masih memuat naik. Sebelum menyahpasang, semak dalam Files bahawa ia telah dimuat naik."))
                }
                BackupDetailsLink()
            }
        }
    }
    private func chooseButton(_ title: String, symbol: String) -> some View {
        Button { choosing = true } label: { Label(title, systemImage: symbol) }
            .disabled(working)
            .sheet(isPresented: $choosing) {
                FolderPicker { url in
                    choosing = false
                    guard let url else { return }
                    working = true
                    Task {
                        do {
                            try await AutoBackup.choose(url)
                            working = false
                            backUpNow()
                        } catch {
                            working = false
                            model.error = error.localizedDescription
                        }
                    }
                }
                .ignoresSafeArea()
            }
    }
    private func copies(_ count: Int) -> String {
        tr("\(count) 份", LocalizedPhrase("\(count) copies"), "\(count) salinan")
    }
    private func backUpNow() {
        guard !working else { return }
        working = true
        Task {
            let outcome = await AutoBackup.run(force: true)
            working = false
            switch outcome {
            case .saved:
                model.showSaved(message: tr("已备份到「\(folderName)」", LocalizedPhrase("Backed up to \(folderName)"), "Disandarkan ke \(folderName)"))
            case .failed(let message):
                model.error = message
            default:
                break
            }
        }
    }
}

/// How the last automatic backup went, before anything else: done and when, or what went wrong.
private struct BackupStatusRow: View {
    let lastDate: Double
    let folder: String
    let failure: String
    private var when: String {
        let date = Date(timeIntervalSince1970: lastDate)
        return [recordDay(date), recordTime(date)].compactMap { $0 }.joined(separator: " · ")
    }
    var body: some View {
        let done: Bool = lastDate > 0
        let failed: Bool = !failure.isEmpty
        HStack(alignment: .top, spacing: 14) {
            IslandIconTile(symbol: failed ? "exclamationmark.icloud.fill" : (done ? "checkmark.icloud.fill" : "icloud"),
                           color: failed ? Color.orange : (done ? IslandPalette.mint : IslandPalette.pebble), size: 38)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(done ? tr("上次备份：", "Backed up: ", "Disandarkan: ") + when : tr("尚未备份", "Not backed up yet", "Belum disandarkan"))
                    .font(.body.weight(.semibold))
                Text(folder).font(.subheadline).foregroundStyle(.secondary)
                if failed { Text(failure).font(.footnote).foregroundStyle(.orange) }
            }
            .fixedSize(horizontal: false, vertical: true)
            .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
        }
        .padding(.vertical, 4).accessibilityElement(children: .combine)
    }
}

/// The longer explanations, one tap away: what a copy holds, when it is made, and how to come back from one.
private struct BackupDetailsLink: View {
    @State private var showing = false
    var body: some View {
        Button { showing = true } label: {
            Text(tr("备份如何运作", "How backups work", "Cara sandaran berfungsi")).font(.footnote.weight(.semibold))
                .frame(minHeight: 32).contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityIdentifier("backup.auto.details")
        .sheet(isPresented: $showing) { BackupDetailsView() }
    }
}

struct BackupDetailsView: View {
    @Environment(\.locale) private var uiLocale
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        let _ = uiLocale.identifier
        NavigationStack {
            List {
                fact("clock.arrow.circlepath", IslandPalette.sky, tr("什么时候备份", "When a copy is made", "Bila salinan dibuat"),
                     tr("「每次更改后」会在账本保存后备份；每天或每周会在打开或离开 App 时检查。仅保留所选数量的自动备份。",
                        "After every change copies each saved change. Daily and weekly are checked when you open or leave the app. Only the number of copies you chose is kept.",
                        "Selepas setiap perubahan menyalin setiap perubahan yang disimpan. Harian dan mingguan disemak apabila aplikasi dibuka atau ditinggalkan. Hanya bilangan salinan yang dipilih disimpan."))
                fact("shippingbox.fill", IslandPalette.pumpkin, tr("备份里有什么", "What a copy holds", "Kandungan salinan"),
                     tr("账目、预算、分账、固定消费和储蓄目标，以及税务估算、挑战、汽车到期日等设置。收据照片另存在同一文件夹的「YueJi-receipts」里。外观、通知权限和未保存的草稿不包含在内。",
                        "Entries, budgets, splits, recurring bills and savings goals, with settings such as the tax estimate, challenges and car renewal dates. Receipt photos go into YueJi-receipts in the same folder. Appearance, notification permissions and unsaved drafts are not included.",
                        "Rekod, bajet, bahagian, bil berulang dan matlamat simpanan, bersama tetapan seperti anggaran cukai, cabaran dan tarikh pembaharuan kereta. Foto resit disimpan dalam YueJi-receipts dalam folder yang sama. Rupa, kebenaran notifikasi dan draf belum disimpan tidak termasuk."))
                fact("arrow.down.doc.fill", IslandPalette.mint, tr("重新安装之后", "After reinstalling", "Selepas pasang semula"),
                     tr("先选「恢复以前的账本」，恢复最新的备份，再选择同一个备份文件夹，照片会自动放回。",
                        "Tap Restore previous ledger and restore your newest backup. Then choose the same backup folder again, and the photos come back.",
                        "Tekan Pulihkan lejar terdahulu dan pulihkan sandaran terkini. Kemudian pilih folder sandaran yang sama semula, dan foto akan kembali."))
                fact("icloud.and.arrow.up.fill", IslandPalette.sky, tr("卸载之前", "Before uninstalling", "Sebelum menyahpasang"),
                     tr("确认备份成功，并在「文件」中等待 iCloud 上传完成。",
                        "Check that the last backup succeeded, and wait in Files until iCloud has uploaded it.",
                        "Pastikan sandaran terakhir berjaya, dan tunggu dalam Files sehingga iCloud selesai memuat naik."))
            }
            .yuejiListSurface().underInlineTitle()
            .navigationTitle(tr("备份如何运作", "How backups work", "Cara sandaran berfungsi")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(tr("关闭", "Close", "Tutup"), systemImage: "xmark") { dismiss() }
                }
            }
        }
    }
    private func fact(_ symbol: String, _ color: Color, _ title: String, _ words: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            IslandIconTile(symbol: symbol, color: color, size: 38).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                Text(words).font(.subheadline).foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
        }
        .padding(.vertical, 6).accessibilityElement(children: .combine)
    }
}

/// Available before the usage guide as well as in Settings. Reading a file only previews
/// it; RestorePreviewView retains the explicit replacement confirmation and recovery copy.
struct BackupRecoverySection: View {
    @Environment(\.locale) private var uiLocale
    var onRestored: () -> Void = {}
    @State private var importing = false
    @State private var preview: RestorePreview?
    @State private var reading = false
    @State private var readTask: Task<Void, Never>?
    @State private var request = UUID()
    @State private var restored = false
    @State private var error: String?

    var body: some View {
        let _ = uiLocale.identifier
        Section {
            Button { importing = true } label: {
                Label(tr("恢复以前的账本", "Restore previous ledger", "Pulihkan lejar terdahulu"), systemImage: "arrow.down.doc")
            }
            .disabled(reading)
            .accessibilityIdentifier("backup.recover")
            if reading { ProgressView(tr("正在读取备份…", "Reading backup…", "Membaca sandaran…")) }
            if restored {
                Label(tr("账本已恢复。请选择备份文件夹，继续保护之后的更改。", "Ledger restored. Choose a backup folder to protect future changes.", "Lejar dipulihkan. Pilih folder sandaran untuk melindungi perubahan seterusnya."), systemImage: "checkmark.circle")
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text(tr("重新安装后恢复", "Recovery after reinstalling", "Pemulihan selepas pasang semula"))
        } footer: {
            Text(tr("从 iCloud Drive 选择最新的 YueJi-auto 备份，预览后再恢复。请先恢复，再开启自动备份。没有保存在 App 外的备份，卸载后无法找回本机账本。",
                    "Choose your newest YueJi-auto backup in iCloud Drive and look at it before restoring. Restore first, then turn on automatic backup. Without a backup outside the app, an uninstalled local ledger cannot be recovered.",
                    "Pilih sandaran YueJi-auto terkini dalam iCloud Drive dan semak sebelum memulihkan. Pulihkan dahulu, kemudian hidupkan sandaran automatik. Tanpa sandaran di luar aplikasi, lejar setempat yang dipadam tidak boleh dipulihkan."))
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            do { read(try result.get()) } catch { self.error = error.localizedDescription }
        }
        .sheet(item: $preview) { value in
            RestorePreviewView(preview: value) { restored = true; onRestored() }.ledgerFeedback(modal: true)
        }
        .alert(tr("无法读取备份", "Cannot read backup", "Tidak dapat membaca sandaran"), isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK") { error = nil }
        } message: { Text(error ?? "") }
        .onDisappear { readTask?.cancel(); request = UUID(); reading = false }
    }

    private func read(_ url: URL) {
        let current = UUID()
        request = current; reading = true
        readTask = Task {
            defer { if request == current { reading = false } }
            do {
                let value = try await LedgerRefreshWorker.shared.preview(url: url)
                guard !Task.isCancelled, request == current else { return }
                preview = value
            } catch {
                guard !Task.isCancelled, request == current else { return }
                self.error = error.localizedDescription
            }
        }
    }
}

/// Stands in for the app when the ledger can't be opened at launch, so the app is never stuck on its loading screen.
/// Nothing is deleted: the person can try again, go back to the newest automatic snapshot that opens or to a backup
/// file (the unreadable ledger is kept aside), or share the file as it is so it can be repaired.
struct LedgerRecoveryView: View {
    @Environment(\.locale) private var uiLocale
    @EnvironmentObject private var model: LedgerModel
    let failure: String
    @State private var checking = true
    @State private var opens = false
    @State private var snapshot: RestorePreview?
    @State private var unreadableCopy: URL?
    @State private var working = false
    @State private var importing = false
    /// The copy waiting for the person to confirm, with a line saying which one it is.
    @State private var pending: (data: Data, label: String)?
    @State private var error: String?

    var body: some View {
        let _ = uiLocale.identifier
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 10) {
                        Image(systemName: "lock.doc")
                            .font(.largeTitle)
                            .foregroundStyle(IslandPalette.pumpkin)
                            .accessibilityHidden(true)
                        Text(tr("月记暂时打不开账本", "YueJi can't open your ledger", "YueJi tidak dapat membuka lejar anda"))
                            .font(.title3.bold())
                        Text(tr("没有删除或更改任何记录。可以再试一次，或回到较早的一份账本；打不开的那份会另外保留。",
                                "Nothing has been deleted or changed. Try again, or go back to an earlier copy; the one that won't open is kept aside.",
                                "Tiada rekod dipadam atau diubah. Cuba lagi, atau kembali ke salinan terdahulu; salinan yang tidak dapat dibuka disimpan berasingan."))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 6)
                    Text(failure)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                    Button { retry() } label: {
                        Label(tr("再试一次", "Try again", "Cuba lagi"), systemImage: "arrow.clockwise")
                    }
                    .accessibilityIdentifier("recovery.retry")
                }
                if checking {
                    Section {
                        ProgressView(tr("正在检查本机的副本…", "Checking the copies on this iPhone…", "Menyemak salinan pada iPhone ini…"))
                    }
                } else if !opens {
                    earlierCopies
                    if let unreadableCopy {
                        Section {
                            ShareLink(item: unreadableCopy) {
                                Label(tr("分享打不开的账本", "Share the ledger that won't open", "Kongsi lejar yang tidak dapat dibuka"), systemImage: "square.and.arrow.up")
                            }
                        } footer: {
                            Text(tr("把这个文件交给开发者，就能在不丢失记录的情况下修好。", "Sending this file lets the problem be fixed without losing any records.", "Menghantar fail ini membolehkan masalah dibaiki tanpa kehilangan rekod."))
                        }
                    }
                }
            }
            .yuejiListSurface().underInlineTitle()
            .navigationTitle(tr("恢复账本", "Recover ledger", "Pulihkan lejar"))
            .navigationBarTitleDisplayMode(.inline)
            .disabled(working)
            .overlay {
                if working { ProgressView().accessibilityLabel(tr("正在处理", "Working", "Sedang diproses")) }
            }
            .task { await check() }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
                do { read(try result.get()) } catch { self.error = error.localizedDescription }
            }
            .confirmationDialog(tr("用这一份替换打不开的账本？", "Use this copy in place of the ledger that won't open?", "Guna salinan ini menggantikan lejar yang tidak dapat dibuka?"),
                                isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }), titleVisibility: .visible) {
                Button(tr("使用这一份", "Use this copy", "Guna salinan ini"), role: .destructive) {
                    if let data = pending?.data { replace(with: data) }
                }
            } message: {
                let which: String = pending?.label ?? ""
                let kept: String = tr("打不开的账本会另外保留，不会删除。", "The ledger that won't open is kept aside, not deleted.", "Lejar yang tidak dapat dibuka disimpan berasingan, tidak dipadam.")
                Text("\(which)\n\(kept)")
            }
            .alert(tr("无法恢复", "Couldn't recover", "Tidak dapat dipulihkan"), isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("OK") { error = nil }
            } message: { Text(error ?? "") }
        }
    }

    @ViewBuilder private var earlierCopies: some View {
        Section {
            if let snapshot {
                let saved: String = snapshot.ledger.backupCreatedAt.map { dateLabel($0, time: true) } ?? "—"
                LabeledContent(tr("最近能打开的一份", "Newest copy that opens", "Salinan terbaru yang boleh dibuka"), value: saved)
                LabeledContent(tr("账目数量", "Entries", "Rekod"), value: String(snapshot.ledger.expenses.count))
                Button {
                    pending = (snapshot.data, tr("自动副本：", "Automatic copy: ", "Salinan automatik: ") + saved)
                } label: {
                    Label(tr("使用这一份", "Use this copy", "Guna salinan ini"), systemImage: "clock.arrow.circlepath")
                }
                .accessibilityIdentifier("recovery.snapshot")
            } else {
                Text(tr("本机自动保存的副本都打不开。", "None of the copies saved on this iPhone opens.", "Tiada salinan yang disimpan pada iPhone ini boleh dibuka."))
                    .foregroundStyle(.secondary)
            }
            Button { importing = true } label: {
                Label(tr("选择备份文件…", "Choose a backup file…", "Pilih fail sandaran…"), systemImage: "arrow.down.doc")
            }
        } header: {
            Text(tr("回到较早的账本", "Go back to an earlier copy", "Kembali ke salinan terdahulu"))
        } footer: {
            Text(tr("每次更改前都会自动保存一份副本，所以最近的一份通常只少了最后一次更改。",
                    "A copy is saved before every change, so the newest one usually misses only the last change.",
                    "Salinan disimpan sebelum setiap perubahan, jadi yang terbaru biasanya hanya tertinggal perubahan terakhir."))
        }
    }

    private func check() async {
        checking = true
        defer { checking = false }
        do {
            let state: LedgerRecoveryState = try await LedgerRefreshWorker.shared.recoveryState()
            opens = state.opens
            snapshot = state.snapshot
            unreadableCopy = state.unreadableCopy
            // It opens now (the file was busy, or the iPhone wasn't unlocked yet): carry on into the app.
            if state.opens { await model.refresh() }
        } catch is CancellationError {
            return
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func retry() {
        guard !working else { return }
        working = true
        Task {
            defer { working = false }
            await model.refresh()
            if model.launchFailure != nil { await check() }
        }
    }

    private func read(_ url: URL) {
        working = true
        Task {
            defer { working = false }
            do {
                let preview: RestorePreview = try await LedgerRefreshWorker.shared.preview(url: url)
                let saved: String = preview.ledger.backupCreatedAt.map { dateLabel($0, time: true) } ?? url.lastPathComponent
                let prefix: String = tr("备份：", "Backup: ", "Sandaran: ")
                let entries: String = tr("\(preview.ledger.expenses.count) 笔账目", LocalizedPhrase("\(preview.ledger.expenses.count) entries"), "\(preview.ledger.expenses.count) rekod")
                pending = (preview.data, "\(prefix)\(saved) · \(entries)")
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    private func replace(with data: Data) {
        guard !working else { return }
        working = true
        Task {
            defer { working = false }
            do {
                try await LedgerRefreshWorker.shared.replaceUnreadable(data: data)
                await model.refresh()
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}

struct BackupWelcomeView: View {
    let onContinue: () -> Void
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    NavigationLink(tr("登录账号，恢复云端账本", "Sign in to recover your cloud ledger", "Log masuk untuk pulihkan lejar awan")) { CloudAccountView() }
                }
                BackupRecoverySection()
                AutoBackupSection()
            }
            .yuejiListSurface().underInlineTitle()
            .navigationTitle(tr("保留你的账本", "Keep your ledger", "Simpan lejar anda"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(tr("继续", "Continue", "Teruskan"), action: onContinue)
                        .accessibilityIdentifier("backup.welcome.continue")
                }
            }
        }
    }
}

/// The Files folder picker. It hands back the folder, or nil when cancelled.
private struct FolderPicker: UIViewControllerRepresentable {
    let onFinish: (URL?) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(onFinish: onFinish) }
    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.folder])
        picker.allowsMultipleSelection = false
        picker.delegate = context.coordinator
        return picker
    }
    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {}
    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onFinish: (URL?) -> Void
        init(onFinish: @escaping (URL?) -> Void) { self.onFinish = onFinish }
        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) { onFinish(urls.first) }
        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { onFinish(nil) }
    }
}
