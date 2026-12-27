import Foundation
import SwiftUI

// What keeps the ledger safe when something goes wrong around it: a clock that jumps, a full iPhone, or no copy
// anywhere else. The rules are plain functions so the tests can try each circumstance.

// MARK: - Snapshots kept on the iPhone

/// Names and rotation of the automatic snapshots, one saved before every change. The newest 30 are kept, then the last
/// one of each of the 14 days before those, so a busy day never pushes out last week.
enum LedgerSnapshots {
    static let recent = 30
    static let days = 14
    /// A snapshot dated further ahead than this was made while the iPhone's clock was wrong.
    static let clockTolerance: TimeInterval = 86_400

    /// "1790000000000-<UUID>.json": milliseconds since 1970, so names sort by time.
    static func name(at now: Date) -> String {
        let milliseconds: Int = Int(now.timeIntervalSince1970 * 1000)
        return String(milliseconds) + "-" + UUID().uuidString + ".json"
    }
    static func date(of name: String) -> Date {
        let stem: String = name.split(separator: "-").first.map { String($0) } ?? ""
        let milliseconds: Double = Double(stem) ?? 0
        return Date(timeIntervalSince1970: milliseconds / 1000)
    }
    private static func split(_ names: [String], now: Date) -> (current: [String], ahead: [String]) {
        let limit: Date = now.addingTimeInterval(clockTolerance)
        var current: [String] = []
        var ahead: [String] = []
        for name in names.sorted(by: >) {
            if date(of: name) <= limit { current.append(name) } else { ahead.append(name) }
        }
        return (current, ahead)
    }
    /// Newest first. Snapshots dated in the future come last: they are older than their names say.
    static func ordered(_ names: [String], now: Date) -> [String] {
        let groups = split(names, now: now)
        return groups.current + groups.ahead
    }
    /// The snapshots to remove. Those dated in the future are counted on their own, so they never push out the ones
    /// made since the clock was put right.
    static func expired(_ names: [String], now: Date, calendar: Calendar = .app) -> [String] {
        let groups = split(names, now: now)
        var result: [String] = Array(groups.ahead.dropFirst(recent))
        var covered = Set<Date>()
        for name in groups.current.prefix(recent) { covered.insert(calendar.startOfDay(for: date(of: name))) }
        var kept = 0
        for name in groups.current.dropFirst(recent) {
            let day: Date = calendar.startOfDay(for: date(of: name))
            if kept < days && !covered.contains(day) {
                covered.insert(day)
                kept += 1
            } else {
                result.append(name)
            }
        }
        return result
    }
}

// MARK: - A full iPhone

/// Saving when the iPhone has no space left: files the app can download again make way first, and only then does the
/// person hear about it.
enum StorageSpace {
    static func isFull(_ error: Error) -> Bool {
        let value = error as NSError
        if value.domain == NSCocoaErrorDomain && value.code == NSFileWriteOutOfSpaceError { return true }
        if value.domain == NSPOSIXErrorDomain && (value.code == Int(ENOSPC) || value.code == Int(EDQUOT)) { return true }
        if let underlying = value.userInfo[NSUnderlyingErrorKey] as? NSError { return isFull(underlying) }
        return false
    }
    static func fullError() -> LedgerError {
        reviewError("iPhone 储存空间已满，这次没有保存。请到「设置 → 通用 → iPhone 储存空间」腾出空间，然后再试。",
                    "Your iPhone is out of storage, so this wasn't saved. Free some space in Settings → General → iPhone Storage, then try again.",
                    "Storan iPhone penuh, jadi ini tidak disimpan. Kosongkan ruang di Tetapan → Umum → Storan iPhone, kemudian cuba lagi.")
    }
    /// Runs `write`. Each time it fails for lack of space, the next step frees some and it is tried again.
    static func writing(freeing steps: [() -> Void], _ write: () throws -> Void) throws {
        var next = 0
        while true {
            do {
                try write()
                return
            } catch {
                guard isFull(error) else { throw error }
                guard next < steps.count else { throw fullError() }
                steps[next]()
                next += 1
            }
        }
    }
    /// Removes only what can be fetched or made again: the downloaded price files and exports older than a day.
    static func clearCaches(now: Date = Date()) {
        let manager = FileManager.default
        URLCache.shared.removeAllCachedResponses()
        let market: URL = manager.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Market", isDirectory: true)
        let downloads: [URL] = (try? manager.contentsOfDirectory(at: market, includingPropertiesForKeys: nil)) ?? []
        for url in downloads where url.lastPathComponent.hasPrefix("tail-") { try? manager.removeItem(at: url) }
        let temporary: [URL] = (try? manager.contentsOfDirectory(at: manager.temporaryDirectory, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        for url in temporary {
            let modified: Date? = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
            guard let modified, now.timeIntervalSince(modified) > 86_400 else { continue }
            try? manager.removeItem(at: url)
        }
    }
}

// MARK: - A copy outside the iPhone

/// Whether losing this iPhone, or the app being removed, would lose the ledger.
enum LedgerProtection {
    enum Issue: Equatable {
        /// There is no automatic backup and no synced account.
        case noCopyElsewhere
        /// The automatic backup has failed since this date.
        case backupFailing(since: Date)
    }
    static let snoozeKey = "ledgerProtection.snoozedUntil.v1"
    /// A ledger this small isn't worth interrupting anyone about.
    static let minimumEntries = 30
    /// A folder that is briefly unavailable sorts itself out.
    static let failingAfter: TimeInterval = 2 * 86_400
    static let snooze: TimeInterval = 30 * 86_400

    static func issue(entries: Int, backupOn: Bool, failingSince: Date?, cloudSynced: Bool, snoozedUntil: Date?, now: Date) -> Issue? {
        guard !cloudSynced, entries >= minimumEntries else { return nil }
        // A "later" from while the clock was wrong must not silence this for years.
        if let snoozedUntil, now < snoozedUntil, snoozedUntil.timeIntervalSince(now) <= snooze + 86_400 { return nil }
        guard backupOn else { return .noCopyElsewhere }
        guard let failingSince, now.timeIntervalSince(failingSince) >= failingAfter else { return nil }
        return .backupFailing(since: failingSince)
    }
}

/// One row on the Overview, only while the ledger has no working copy outside this iPhone.
struct LedgerProtectionCard: View {
    @Environment(\.locale) private var uiLocale
    @EnvironmentObject private var model: LedgerModel
    @ObservedObject private var cloud = CloudAccount.shared
    @AppStorage(AutoBackupKeys.bookmark) private var bookmark = Data()
    @AppStorage(AutoBackupKeys.failingSince) private var failingSince = 0.0
    @AppStorage(LedgerProtection.snoozeKey) private var snoozedUntil = 0.0

    private var issue: LedgerProtection.Issue? {
        guard !model.isPreview else { return nil }
        let failing: Date? = failingSince > 0 ? Date(timeIntervalSince1970: failingSince) : nil
        let snoozed: Date? = snoozedUntil > 0 ? Date(timeIntervalSince1970: snoozedUntil) : nil
        let synced: Bool = cloud.signedIn && cloud.link?.fingerprint != nil
        return LedgerProtection.issue(entries: model.ledger.expenses.count, backupOn: !bookmark.isEmpty, failingSince: failing,
                                      cloudSynced: synced, snoozedUntil: snoozed, now: Date())
    }
    private func subtitle(_ issue: LedgerProtection.Issue) -> String {
        switch issue {
        case .noCopyElsewhere:
            return tr("账本只存在这部 iPhone 上", "Your ledger is only on this iPhone", "Lejar anda hanya ada pada iPhone ini")
        case .backupFailing(let since):
            let day: String = since.appFormatted(date: .abbreviated, time: .omitted)
            return tr("自动备份从 \(day) 起没有成功", LocalizedPhrase("Automatic backup hasn't worked since \(day)"), "Sandaran automatik gagal sejak \(day)")
        }
    }
    var body: some View {
        let _ = uiLocale.identifier
        if let issue {
            Section {
                // By value, so the page stays open when a backup starts working and this row goes.
                NavigationLink(value: OverviewRoute.protection) {
                    IslandRowLabel(title: tr("保护你的账本", "Protect your ledger", "Lindungi lejar anda"), symbol: "externaldrive.badge.exclamationmark",
                                   color: IslandPalette.pumpkin, note: subtitle(issue))
                }
                .accessibilityIdentifier("overview.protectLedger")
            }
        }
    }
}

/// The two ways to keep a copy outside the iPhone, and "later".
struct LedgerProtectionView: View {
    @Environment(\.locale) private var uiLocale
    @Environment(\.dismiss) private var dismiss
    @AppStorage(LedgerProtection.snoozeKey) private var snoozedUntil = 0.0

    var body: some View {
        let _ = uiLocale.identifier
        Form {
            Section {
                Text(tr("如果 iPhone 遗失、损坏，或 MoneyTrack 被删除，只存在本机的账本就找不回来。选一个方法，在别处保留一份。",
                        "If this iPhone is lost or breaks, or MoneyTrack is removed, a ledger kept only here can't be recovered. Pick one way to keep a copy elsewhere.",
                        "Jika iPhone ini hilang atau rosak, atau MoneyTrack dipadam, lejar yang hanya disimpan di sini tidak dapat dipulihkan. Pilih satu cara untuk menyimpan salinan di tempat lain."))
                    .font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    .pageRow(top: 16, bottom: 14)
            }.listSectionSpacing(12)
            AutoBackupSection()
            Section {
                NavigationLink { CloudAccountView() } label: {
                    IslandRowLabel(title: tr("登录账号，同步账本", "Sign in and sync your ledger", "Log masuk dan segerakkan lejar"), symbol: "icloud.fill", color: IslandPalette.sky)
                }
            }
            Section {
                ActionRow(title: tr("30 天后再提醒我", "Remind me in 30 days", "Ingatkan saya dalam 30 hari"), symbol: "bell.fill", color: IslandPalette.pumpkin) {
                    snoozedUntil = Date().addingTimeInterval(LedgerProtection.snooze).timeIntervalSince1970
                    dismiss()
                }
                .accessibilityIdentifier("protection.later")
            }
        }
        .yuejiListSurface()
        .navigationTitle(tr("保护你的账本", "Protect your ledger", "Lindungi lejar anda"))
        .navigationBarTitleDisplayMode(.inline)
    }
}
