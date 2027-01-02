import SwiftUI
import UserNotifications

/// How long this copy of the app opens. One signed with a free Apple Account lasts seven days; after that iOS refuses to
/// start it until AltStore signs it again. Read from the provisioning profile inside the app; a copy from the App Store
/// or TestFlight, and the simulator, have none.
struct AppSigning: Equatable {
    let signed: Date
    let ends: Date
    /// What signing again gives.
    var life: TimeInterval { max(ends.timeIntervalSince(signed), 86_400) }

    static let refreshedKey = "signing.refreshed"
    static let remindKey = "signing.remind"
    /// Read once per launch: the file doesn't change while the app runs. Previews put their own here.
    static var current: AppSigning? = SharedStore.profile(in: .main).flatMap { AppSigning(profile: $0) }

    init(signed: Date, ends: Date) { self.signed = signed; self.ends = ends }
    init?(profile: [String: Any]) {
        guard let signed = profile["CreationDate"] as? Date, let ends = profile["ExpirationDate"] as? Date, ends > signed else { return nil }
        self.init(signed: signed, ends: ends)
    }
    static func reminding(_ defaults: UserDefaults = .standard) -> Bool { defaults.object(forKey: remindKey) as? Bool ?? true }
    /// The day the user last refreshed, by their own word.
    static func refreshed(_ defaults: UserDefaults = .standard) -> Date? {
        let kept: Double = defaults.double(forKey: refreshedKey)
        return kept > 0 ? Date(timeIntervalSince1970: kept) : nil
    }
}

/// Where the signature stands today. AltStore's Refresh gives iOS a new signature without touching the app's files, so
/// the date inside the app stays the one from when it was installed: the later one is what the user says.
struct SigningTerm: Equatable {
    let ends: Date
    /// Nights until then; 0 is today.
    let days: Int
    /// False once that day has passed and the app still opens: it was refreshed, but not on which day.
    let known: Bool
    let share: Double

    init(_ signing: AppSigning, refreshed: Date?, now: Date = Date(), calendar: Calendar = .app) {
        var last: Date = signing.ends
        // Counted from the start of that day, so the reminder comes early rather than late.
        if let refreshed { last = max(last, calendar.startOfDay(for: refreshed).addingTimeInterval(signing.life)) }
        ends = last
        known = last > now
        let nights: Int = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: last)).day ?? 0
        days = max(0, nights)
        share = min(max(last.timeIntervalSince(now) / signing.life, 0), 1)
    }
    static func current(now: Date = Date()) -> SigningTerm? {
        AppSigning.current.map { SigningTerm($0, refreshed: AppSigning.refreshed(), now: now) }
    }
    static let warning = 2
    var due: Bool { !known || days <= Self.warning }

    var left: String {
        if !known { return tr("刷新了吗？", "Refreshed?", "Sudah disegarkan?") }
        if days == 0 { return tr("今天到期", "Ends today", "Tamat hari ini") }
        if days == 1 { return tr("明天到期", "Ends tomorrow", "Tamat esok") }
        return tr("还有 \(days) 天", LocalizedPhrase("\(days) days left"), "\(days) hari lagi")
    }
    /// What the Overview says when it is time.
    var note: String {
        if !known { return tr("告诉月记你哪天刷新了，下次才能准时提醒", "Say which day you refreshed it, so the next reminder is on time", "Nyatakan hari anda menyegarkannya supaya peringatan seterusnya tepat") }
        if days == 0 { return tr("今天就会打不开，记录不会丢", "It stops opening today. Your records stay", "Ia berhenti dibuka hari ini. Rekod anda kekal") }
        if days == 1 { return tr("明天就会打不开，记录不会丢", "It stops opening tomorrow. Your records stay", "Ia berhenti dibuka esok. Rekod anda kekal") }
        return tr("再过 \(days) 天就打不开了，记录不会丢", LocalizedPhrase("It stops opening in \(days) days. Your records stay"), "Ia berhenti dibuka dalam \(days) hari. Rekod anda kekal")
    }
}

/// The evenings two days and one day before the signature ends: refreshing needs the laptop, so not in the morning.
enum SigningReminders {
    static let prefix = "yueji.signing."
    static let hour = 20
    static func plan(_ term: SigningTerm?, on: Bool, now: Date = Date(), calendar: Calendar = .app) -> [HealthReminders.Planned] {
        guard on, let term, term.known else { return [] }
        var result: [HealthReminders.Planned] = []
        for lead in [2, 1] {
            guard let day = calendar.date(byAdding: .day, value: -lead, to: calendar.startOfDay(for: term.ends)),
                  let fire = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day), fire > now else { continue }
            let date: String = dateLabel(term.ends, now: now)
            let body: String = lead == 1
                ? tr("月记明天（\(date)）就打不开了。今晚用 AltStore 刷新一下，记录不会丢。", LocalizedPhrase("YueJi stops opening tomorrow, \(date). Refresh it in AltStore tonight; your records stay."), "YueJi berhenti dibuka esok, \(date). Segarkan dalam AltStore malam ini; rekod anda kekal.")
                : tr("月记可以用到 \(date)。有空时用 AltStore 刷新一下。", LocalizedPhrase("YueJi opens until \(date). Refresh it in AltStore when you have your laptop."), "YueJi boleh dibuka hingga \(date). Segarkan dalam AltStore apabila komputer riba ada.")
            result.append(HealthReminders.Planned(identifier: prefix + String(lead), fire: fire, components: calendar.triggerComponents(for: fire),
                                                  title: tr("月记 · 该刷新了", "YueJi · Time to refresh", "YueJi · Masa untuk segarkan"), body: body))
        }
        return result
    }
    static func sync(now: Date = Date()) async {
        let wanted: [HealthReminders.Planned] = plan(SigningTerm.current(now: now), on: AppSigning.reminding(), now: now)
        await HealthReminders.schedule(wanted, prefix: prefix, kind: "signing")
    }
}

/// On the Overview only when there is something to do.
struct SigningCard: View {
    @Environment(\.locale) private var uiLocale
    @EnvironmentObject private var model: LedgerModel
    @AppStorage(AppSigning.refreshedKey) private var refreshed = 0.0
    /// Changes when the day does.
    let today: Date
    var body: some View {
        let _ = (uiLocale.identifier, refreshed)
        if !model.isPreview, let term = SigningTerm.current(now: max(today, Date())), term.due {
            Section {
                // By value, so the page stays open when the answer takes this row away.
                NavigationLink(value: OverviewRoute.signing) {
                    IslandRowLabel(title: term.known ? tr("用 AltStore 刷新月记", "Refresh YueJi in AltStore", "Segarkan YueJi dalam AltStore")
                                       : tr("月记刷新过了吗？", "Did you refresh YueJi?", "Sudahkah YueJi disegarkan?"),
                                   symbol: "arrow.clockwise", color: IslandPalette.pumpkin, note: term.note)
                }
                .accessibilityIdentifier("overview.signing")
            }
        }
    }
}

/// How long the app opens, the way to AltStore, and the one thing iOS doesn't tell: that it was refreshed.
struct SigningView: View {
    @Environment(\.locale) private var uiLocale
    @EnvironmentObject private var model: LedgerModel
    @AppStorage(AppSigning.refreshedKey) private var refreshed = 0.0
    @AppStorage(AppSigning.remindKey) private var reminds = true
    @State private var missing = false

    private func refresh(on day: Date) {
        refreshed = Calendar.app.startOfDay(for: day).timeIntervalSince1970
        Task { await RenewalReminders.requestPermissionIfNeeded(); await SigningReminders.sync() }
    }
    private func openStore() {
        guard let url = URL(string: "altstore://") else { return }
        UIApplication.shared.open(url, options: [:]) { opened in if !opened { missing = true } }
    }
    var body: some View {
        let _ = (uiLocale.identifier, refreshed)
        Form {
            if let signing = AppSigning.current {
                let now: Date = Date()
                let term = SigningTerm(signing, refreshed: AppSigning.refreshed(), now: now)
                let day: String = term.ends.appFormatted(Date.FormatStyle().weekday(.abbreviated).day().month(.abbreviated).year())
                let color: Color = term.due ? IslandPalette.pumpkin : IslandPalette.mint
                Section {
                    RecordRow(symbol: term.due ? "exclamationmark.triangle.fill" : "checkmark.seal.fill", color: color, title: term.left) { EmptyView() } details: {
                        if term.known { ThinMeter(value: term.share, tint: color).padding(.vertical, 2) }
                        Text(term.known ? tr("可以打开到 \(day)", LocalizedPhrase("Opens until \(day)"), "Boleh dibuka hingga \(day)") : term.note)
                            .font(.footnote).foregroundStyle(IslandTheme.quiet).fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("signing.left")
                }.listSectionSpacing(12)
                Section {
                    Button { refresh(on: now); model.showSaved(message: tr("好，下次到期前再提醒你", "Done. You'll be reminded before the next one", "Selesai. Anda akan diingatkan sebelum yang seterusnya"), moment: .ready) } label: {
                        Label(tr("我今天刷新了", "I refreshed it today", "Saya segarkan hari ini"), systemImage: "checkmark").labelStyle(.tight).frame(maxWidth: .infinity)
                    }
                    .yuejiActionButton()
                    .accessibilityIdentifier("signing.refreshed")
                    .pageRow(top: 3, bottom: 3)
                }.listSectionSpacing(12)
                Section {
                    DatePicker(tr("上次刷新", "Last refreshed", "Kali terakhir disegarkan"),
                               selection: Binding(get: { min(max(AppSigning.refreshed() ?? signing.signed, signing.signed), now) }, set: { refresh(on: $0) }),
                               in: min(signing.signed, now)...now, displayedComponents: .date)
                    Toggle(tr("到期前提醒我", "Remind me before it ends", "Ingatkan saya sebelum tamat"), isOn: $reminds)
                        .onChange(of: reminds) { _, on in
                            Task { if on { await RenewalReminders.requestPermissionIfNeeded() }; await SigningReminders.sync() }
                        }
                } footer: {
                    Text(tr("到期前两天和前一天的晚上 8 点提醒。iOS 不会告诉月记有没有刷新，所以刷新后回来点一下。", "At 8 pm, two days and one day before. iOS doesn't tell YueJi that it was refreshed, so come back and tap once after you do.", "Pada 8 malam, dua hari dan sehari sebelumnya. iOS tidak memberitahu YueJi bahawa ia telah disegarkan, jadi kembali dan ketik sekali selepas itu.")).foregroundStyle(IslandTheme.quiet)
                }
                Section {
                    step(1, tr("打开 iPhone 的个人热点，让电脑连上；用数据线也可以。", "Turn on this iPhone's Personal Hotspot and join it on the laptop. A cable works too.", "Hidupkan Hotspot Peribadi iPhone ini dan sambungkan komputer riba. Kabel juga boleh."))
                    step(2, tr("在电脑上打开 AltServer。", "Start AltServer on the laptop.", "Buka AltServer pada komputer riba."))
                    step(3, tr("在 AltStore 的 My Apps 里点 Refresh All。", "In AltStore, open My Apps and tap Refresh All.", "Dalam AltStore, buka My Apps dan ketik Refresh All."))
                    Button { openStore() } label: {
                        HStack(spacing: 8) {
                            Text(tr("打开 AltStore", "Open AltStore", "Buka AltStore"))
                            Spacer(minLength: 0)
                            Image(systemName: "arrow.up.forward").font(.footnote.weight(.semibold)).accessibilityHidden(true)
                        }
                    }
                    .accessibilityIdentifier("signing.open")
                } header: {
                    Text(tr("怎么刷新", "How to refresh", "Cara menyegarkan")).foregroundStyle(IslandTheme.quiet)
                } footer: {
                    Text(tr("过了期也不用删除月记：刷新之后照样打开，记录都在。", "If the day passes, don't delete YueJi: once refreshed it opens again with every record.", "Jika terlepas, jangan padam YueJi: selepas disegarkan ia dibuka semula dengan semua rekod.")).foregroundStyle(IslandTheme.quiet)
                }
            } else {
                Text(tr("这个版本不需要刷新。", "This copy of YueJi needs no refreshing.", "Salinan YueJi ini tidak perlu disegarkan.")).foregroundStyle(IslandTheme.quiet)
            }
        }
        .yuejiListSurface().navigationTitle(tr("AltStore 刷新", "AltStore refresh", "Segar semula AltStore")).navigationBarTitleDisplayMode(.inline)
        .alert(tr("打不开 AltStore", "AltStore didn't open", "AltStore tidak dapat dibuka"), isPresented: $missing) {
            Button(tr("好", "OK", "OK"), role: .cancel) {}
        } message: {
            Text(tr("请从主屏幕打开它。", "Open it from the Home Screen.", "Buka dari Skrin Utama."))
        }
    }
    private func step(_ number: Int, _ words: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(String(number)).font(.headline.monospacedDigit()).foregroundStyle(IslandPalette.sky).frame(minWidth: 16)
            Text(words).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}
