import SwiftUI
import UniformTypeIdentifiers
import UIKit

struct LedgerDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

struct SettingsView: View {
    @Environment(\.locale) private var uiLocale
    @State private var showingUsageGuide = false
    /// Set when one page opens by itself, from the search on Tools.
    var page: SettingsPage? = nil
    /// Set when Settings opens as a sheet from the Overview's gear button.
    var onClose: (() -> Void)? = nil
    @EnvironmentObject var model: LedgerModel
    @AppStorage("appLanguage") private var language = "system"
    @AppStorage("appAppearance") private var appearance = "system"
    @AppStorage("playfulAnimations") private var playful = true
    @AppStorage("daylightBackgrounds") private var daylight = true
    @AppStorage(Festival.settingKey) private var festivals = true
    @AppStorage(DailyStars.settingKey) private var starred = true
    @AppStorage(Festival.previewKey) private var festivalPreview = ""
    @AppStorage("animationSounds") private var sounds = true
    @AppStorage("feedbackHaptics") private var haptics = true
    @AppStorage(AutoBackupKeys.folderName) private var autoBackupFolder = ""
    @AppStorage(AutoBackupKeys.lastError) private var autoBackupError = ""
    @AppStorage("dailyReminder") private var reminding = false
    @AppStorage("reminderMinutes") private var reminderMinutes = 21 * 60
    @AppStorage("aiAutomaticCategories") private var aiCategories = false
    @State private var exporting = false
    @State private var document: LedgerDocument?
    @State private var restorePreview: RestorePreview?
    @State private var backups: [URL] = []
    @State private var backupBusy = false
    @State private var backupTask: Task<Void, Never>?
    @State private var backupRequest = UUID()
    var body: some View {
        let _ = uiLocale.identifier
        NavigationStack {
            Group {
            if let page {
                destination(page).toolbar { closing }
            } else {
            List {
                Section {
                    AccountSettingsCard()
                    AccountSecurityRow()
                }
                Section {
                    row(.appearance, value: languageName)
                    row(.notifications, value: reminderState)
                }
                Section {
                    row(.automation, value: waitingReview)
                    row(.categories, value: String(categories.count + model.ledger.customCategories.count))
                    row(.rates, value: savedCurrencies)
                    row(.ai, value: Self.onOff(aiCategories))
                }
                Section {
                    row(.backup, value: backupState, alert: backupFailing)
                    if let term = SigningTerm.current() { row(.signing, value: term.left, alert: term.due) }
                    row(.about, value: installedVersion)
                    Button { showingUsageGuide = true } label: {
                        HStack(spacing: 8) {
                            IslandRowLabel(title: tr("使用指南", "Getting started", "Panduan penggunaan"), symbol: "book.fill", color: IslandPalette.mint)
                            RowChevron()
                        }
                        .rowInk()
                    }
                }
            }.yuejiListSurface().navigationTitle(tr("设置", "Settings", "Tetapan"))
                .toolbar { closing }
            }
            }
                .fileExporter(isPresented: $exporting, document: document, contentType: .json, defaultFilename: "YueJi-\(monthKey(Date()))") { if case .failure(let e) = $0 { model.error = e.localizedDescription } }
                .sheet(isPresented: $showingUsageGuide) { UsageGuideView().yuejiSheetSurface().ledgerFeedback(modal: true) }
                .sheet(item: $restorePreview) { preview in
                    RestorePreviewView(preview: preview) { loadBackups() }.ledgerFeedback(modal: true)
                }
        }
    }
    @ToolbarContentBuilder private var closing: some ToolbarContent {
        if let onClose {
            ToolbarItem(placement: .cancellationAction) {
                Button(tr("完成", "Done", "Selesai"), systemImage: "xmark") { onClose() }
            }
        }
    }
    private func row(_ page: SettingsPage, value: String?, alert: Bool = false) -> some View {
        NavigationLink { destination(page) } label: {
            IslandRowLabel(title: page.title, symbol: page.symbol, color: page.color, value: value, alert: alert)
        }
        .accessibilityIdentifier("settings." + page.rawValue)
    }
    @ViewBuilder private func destination(_ page: SettingsPage) -> some View {
        switch page {
        case .appearance: appearancePage
        case .notifications: NotificationSettingsView()
        case .automation: AutomationSetupView()
        case .categories: CategoriesView()
        case .rates: RatesView()
        case .ai: AIFeaturesSettingsView()
        case .backup: backupPage
        case .signing: SigningView()
        case .about: aboutPage
        }
    }
    // What each row is set to, at its end: nothing has to be opened to know it.
    private var languageName: String { AppLanguage.options.first(where: { $0.id == AppLanguage.code })?.name ?? "English" }
    private static func onOff(_ on: Bool) -> String { on ? tr("已开启", "On", "Hidup") : tr("未开启", "Off", "Mati") }
    private var reminderState: String {
        guard reminding, let time = Calendar.app.date(bySettingHour: reminderMinutes / 60, minute: reminderMinutes % 60, second: 0, of: Date()) else { return Self.onOff(reminding) }
        return time.appFormatted(date: .omitted, time: .shortened)
    }
    private var waitingReview: String? {
        let count: Int = model.readIndex.reviewItems.count
        return count == 0 ? nil : tr("\(count) 笔待核对", LocalizedPhrase("\(count) to review"), "\(count) untuk disemak")
    }
    /// Up to two by name; more than that as a number.
    private var savedCurrencies: String? {
        let codes: [String] = model.ledger.rates.keys.sorted()
        return codes.isEmpty ? nil : codes.count <= 2 ? codes.joined(separator: " · ") : String(codes.count)
    }
    /// Whether a copy of the ledger is kept outside the app.
    private var backupFailing: Bool { !autoBackupFolder.isEmpty && !autoBackupError.isEmpty }
    private var backupState: String {
        if autoBackupFolder.isEmpty { return Self.onOff(false) }
        return backupFailing ? tr("需要处理", "Needs attention", "Perlu perhatian") : autoBackupFolder
    }
    private var appearancePage: some View {
        Form {
            Section {
                    NavigationLink { AppLanguageSettings() } label: {
                        LabeledContent(tr("语言", "Language", "Bahasa"), value: languageName)
                    }
                    Picker(tr("外观", "Appearance", "Paparan"), selection: $appearance) {
                        Text(tr("跟随系统", "System default", "Ikut sistem")).tag("system")
                        Text(tr("浅色模式", "Light mode", "Mod cerah")).tag("light")
                        Text(tr("深色模式", "Dark mode", "Mod gelap")).tag("dark")
                    }

            }
            AppIconSection()
            Section {
                Toggle(tr("每天一颗星", "A star for each day", "Satu bintang setiap hari"), isOn: $starred)
                    .accessibilityIdentifier("settings.dailyStar")
            } footer: {
                Text(tr("每天记一笔，或点“今天没花”，就得到一颗星。关闭后，概览不再显示这个问题、星星和当天的卡片。", "Write something down each day, or say that nothing was spent, and the day gets its star. Off, the Overview shows no question, no stars and no card for the day.", "Catat sesuatu setiap hari, atau nyatakan tiada belanja, dan hari itu mendapat bintangnya. Jika dimatikan, Ringkasan tidak menunjukkan soalan, bintang atau kad hari itu.")).foregroundStyle(IslandTheme.quiet)
            }
            Section {
                Toggle(tr("动画", "Animations", "Animasi"), isOn: $playful)
                Toggle(tr("背景随时间变化", "Time-of-day backgrounds", "Latar mengikut waktu"), isOn: $daylight)
                Toggle(tr("节日主题（农历新年、开斋节、屠妖节等）", "Festival themes (Chinese New Year, Raya, Deepavali…)", "Tema perayaan (Tahun Baru Cina, Raya, Deepavali…)"), isOn: $festivals)
                    .accessibilityIdentifier("settings.festivalThemes")
                Picker(tr("预览节日", "Preview a festival", "Pratonton perayaan"), selection: $festivalPreview) {
                    Text(tr("不预览（按日期）", "None (follow the date)", "Tiada (ikut tarikh)")).tag("")
                    ForEach(Festival.allCases) { festival in
                        Text(festival.emoji + " " + festival.title).tag(festival.rawValue)
                    }
                }
                .disabled(!festivals)
                .accessibilityIdentifier("settings.festivalPreview")
                if !festivalPreview.isEmpty && festivals {
                    Text(tr("正在预览：回到概览就能看到。看完记得改回“不预览”。", "Previewing now: go back to the Overview to see it. Set it back to None when you're done.", "Sedang pratonton: kembali ke Ringkasan untuk melihatnya. Tetapkan semula kepada Tiada apabila selesai."))
                        .font(.caption).foregroundStyle(IslandTheme.quiet)
                }
            } header: {
                DashboardSectionHeader(title: tr("动画", "Motion", "Gerakan"))
            } footer: {
                Text(tr("开启系统“减弱动态效果”或低电量模式时，动画会自动减少。", "Animations are reduced automatically with Reduce Motion or Low Power Mode.", "Animasi dikurangkan secara automatik dengan Kurangkan Gerakan atau Mod Kuasa Rendah.")).foregroundStyle(IslandTheme.quiet)
            }
            Section {
                Toggle(tr("音效", "Sound effects", "Kesan bunyi"), isOn: $sounds)
                Toggle(tr("触感反馈", "Haptics", "Haptik"), isOn: $haptics)
                if sounds || haptics { FeedbackSamples().padding(.vertical, 6) }
            } header: {
                DashboardSectionHeader(title: tr("声音与触感", "Sound & touch", "Bunyi & sentuhan"))
            } footer: {
                Text(tr("金额越大，声音越低沉，触感越厚重。声音会听从 iPhone 的静音开关，也不会打断你的音乐。", "The more money it was, the deeper it sounds and the heavier it feels. Sounds obey your iPhone's silent switch and never stop your music.", "Lebih besar jumlahnya, lebih dalam bunyinya dan lebih berat rasanya. Bunyi mengikut suis senyap iPhone dan tidak menghentikan muzik anda.")).foregroundStyle(IslandTheme.quiet)
            }
        }.yuejiListSurface().navigationTitle(tr("外观与语言", "Appearance & language", "Paparan & bahasa"))
            // Switched on, each says hello.
            .onChange(of: sounds) { _, on in if on { FeedbackSounds.shared.play(.saved) } }
            .onChange(of: haptics) { _, on in if on { FeedbackHaptics.play(.saved(0.5)) } }
    }
    private var backupPage: some View {
        Form {
            // An empty ledger was most likely just installed again, so getting the old one back comes first.
            RecoveryPlace(first: model.ledger.expenses.isEmpty) { BackupRecoverySection { loadBackups() } } others: {
                AutoBackupSection()
                Section {
                    NavigationLink { CSVExportView() } label: {
                        IslandRowLabel(title: tr("导出账单表格", "Export a spreadsheet", "Eksport hamparan"), symbol: "tablecells.fill", color: IslandPalette.leaf)
                    }
                    Button { exportBackup() } label: {
                        HStack(spacing: 8) {
                            IslandRowLabel(title: tr("保存一份完整备份", "Save a complete backup", "Simpan sandaran lengkap"), symbol: "externaldrive.fill", color: IslandPalette.lavender)
                            RowChevron()
                        }.rowInk()
                    }
                    if FileManager.default.fileExists(atPath: LocalStore.shared.recoveryFile.path) {
                        Button(tr("恢复上次导入前的数据", "Recover data before last restore", "Pulihkan data sebelum pemulihan terakhir")) {
                            previewBackup(LocalStore.shared.recoveryFile)
                        }
                    }
                    DisclosureGroup {
                        ForEach(backups, id: \.self) { url in Button { previewBackup(url) } label: {
                            Text(tr("恢复：", "Restore: ", "Pulihkan: ") + backupTitle(url))
                        } }
                    } label: {
                        IslandRowLabel(title: tr("找回较早的账本", "Recover an earlier ledger", "Pulihkan lejar terdahulu"), symbol: "clock.arrow.circlepath", color: IslandPalette.pumpkin,
                                       value: backups.isEmpty ? nil : String(backups.count))
                    }
                } footer: {
                    Text(tr("换手机或卸载前，请先把完整备份存到「文件」或 iCloud Drive。", "Save a complete backup to Files or iCloud Drive before changing phones or uninstalling.", "Simpan sandaran lengkap ke Files atau iCloud Drive sebelum menukar telefon atau menyahpasang.")).foregroundStyle(IslandTheme.quiet)
                }
            }
        }.yuejiListSurface().disabled(backupBusy)
            .moonAtWork(backupBusy, tr("正在处理备份", "Processing backup", "Memproses sandaran"))
            .navigationTitle(tr("备份与导出", "Backups & export", "Sandaran & eksport")).onAppear { loadBackups() }
            .onDisappear { backupTask?.cancel(); backupRequest = UUID(); backupBusy = false }
    }
    private var aboutPage: some View {
        List {
            Section {
                VStack(spacing: 10) {
                    AppIconPicture(size: 92).accessibilityHidden(true)
                    Text(tr("月记", "YueJi", "YueJi")).font(.title2.weight(.bold))
                    Text(installedVersion + " (" + installedBuild + ")").font(.footnote).monospacedDigit().foregroundStyle(IslandTheme.quiet)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .combine)
                .pageRow(top: 12, bottom: 12)
            }
            Section {
                let news: [WhatsNew] = WhatsNew.latest
                ForEach(news.prefix(WhatsNew.fresh)) { item in WhatsNewRow(item: item) }
                DisclosureGroup {
                    ForEach(news.dropFirst(WhatsNew.fresh)) { item in WhatsNewRow(item: item) }
                } label: {
                    IslandRowLabel(title: tr("更早的新功能", "Earlier", "Lebih awal"), symbol: "clock.arrow.circlepath", color: IslandPalette.pebble,
                                   value: String(max(0, news.count - WhatsNew.fresh)))
                }
            } header: {
                DashboardSectionHeader(title: tr("新功能", "What's new", "Yang baharu"))
            }
            Section {
                let group: String? = SharedStore.connectedGroup
                LabeledContent(tr("小组件", "Widget", "Widget"), value: group == nil ? tr("未连接", "Not connected", "Tidak bersambung") : tr("已连接", "Connected", "Bersambung"))
                if let group { Text(group).font(.caption.monospaced()).foregroundStyle(IslandTheme.quiet).textSelection(.enabled) }
            } footer: {
                Text(tr("请用 AltStore 按时刷新月记，否则会无法打开或停止自动记账。小组件显示“未连接”时，请重新安装（不是刷新）。", "Refresh YueJi in AltStore on time, or it stops opening and recording. If the widget says Not connected, reinstall it instead of refreshing.", "Segarkan YueJi dalam AltStore tepat pada masanya, atau ia berhenti dibuka dan merekod. Jika widget Tidak bersambung, pasang semula, bukan segarkan.")).foregroundStyle(IslandTheme.quiet)
            }
            Section {} footer: {
                Text(tr("月亮的照片来自 NASA 科学可视化工作室。", "The photographs of the moon are by NASA's Scientific Visualization Studio.", "Gambar bulan daripada Scientific Visualization Studio, NASA.")).foregroundStyle(IslandTheme.quiet)
            }
        }.yuejiListSurface().navigationTitle(tr("关于月记", "About YueJi", "Tentang YueJi")).navigationBarTitleDisplayMode(.inline)
    }
    private func loadBackups() {
        guard !model.isPreview else { return }
        Task {
            do { backups = try await LedgerRefreshWorker.shared.backups() }
            catch { model.error = error.localizedDescription }
        }
    }
    private func previewBackup(_ url: URL) {
        guard !backupBusy, restorePreview == nil else { return }
        let request = UUID(); backupRequest = request; backupBusy = true
        backupTask = Task {
            defer { if backupRequest == request { backupBusy = false } }
            do {
                let preview = try await LedgerRefreshWorker.shared.preview(url: url)
                guard !Task.isCancelled, backupRequest == request else { return }
                restorePreview = preview
            } catch is CancellationError { return }
            catch { if !Task.isCancelled, backupRequest == request { model.error = error.localizedDescription } }
        }
    }
    private func exportBackup() {
        guard !backupBusy else { return }
        let request = UUID(); backupRequest = request; backupBusy = true
        backupTask = Task {
            defer { if backupRequest == request { backupBusy = false } }
            do {
                let data = try await LedgerRefreshWorker.shared.exportBackup()
                guard !Task.isCancelled, backupRequest == request else { return }
                document = LedgerDocument(data: data); exporting = true
            } catch is CancellationError { return }
            catch { if !Task.isCancelled, backupRequest == request { model.error = error.localizedDescription } }
        }
    }
    private func backupTitle(_ url: URL) -> String { guard let s = url.lastPathComponent.split(separator: "-").first, let ms = Double(s) else { return url.lastPathComponent }; return dateLabel(Date(timeIntervalSince1970: ms / 1000), time: true) }
}

struct ShortcutHelpView: View {
    @Environment(\.locale) private var uiLocale
    var body: some View {
        let _ = uiLocale.identifier
        ShortcutSetupGuide(provider: .applePay)
    }
}

/// Getting an old ledger back, first or last on the backup page. The place is decided when the page opens: restoring fills
/// the ledger, and the section that shows the result must not move then.
private struct RecoveryPlace<Recovery: View, Others: View>: View {
    @State private var first: Bool
    let recovery: Recovery
    let others: Others
    init(first: Bool, @ViewBuilder recovery: () -> Recovery, @ViewBuilder others: () -> Others) {
        _first = State(initialValue: first)
        self.recovery = recovery(); self.others = others()
    }
    var body: some View {
        if first { recovery }
        others
        if !first { recovery }
    }
}

/// The password, for an account that is signed in. Before that the card above it already asks to sign in.
private struct AccountSecurityRow: View {
    @ObservedObject private var cloud = CloudAccount.shared
    var body: some View {
        if cloud.signedIn {
            NavigationLink { AccountSecurityView() } label: {
                IslandRowLabel(title: tr("账号安全", "Account security", "Keselamatan akaun"), symbol: "lock.fill", color: IslandPalette.pebble)
            }.accessibilityIdentifier("settings.accountSecurity")
        }
    }
}

/// Four of the app's sounds and touches, to try where they are switched on.
private struct FeedbackSamples: View {
    var body: some View {
        QuickActionBar(inCard: true) {
            QuickActionButton(title: tr("小额", "Small", "Kecil"), symbol: "checkmark", tint: IslandPalette.sky) { Feedback.sample(.saved(cents: 500)) }
            QuickActionButton(title: tr("大额", "Large", "Besar"), symbol: "banknote.fill", tint: IslandPalette.lavender) { Feedback.sample(.saved(cents: 100_000)) }
            QuickActionButton(title: tr("进账", "Money in", "Wang masuk"), symbol: "arrow.down.left", tint: IslandPalette.mint) { Feedback.sample(.received) }
            QuickActionButton(title: tr("达成目标", "Goal reached", "Matlamat"), symbol: "star.fill", tint: IslandPalette.pumpkin) { Feedback.sample(.reached) }
        }
    }
}

/// What the newest versions brought, a line each, for the About page. Shortcuts that can't be seen are named here.
struct WhatsNew: Identifiable {
    let symbol: String
    let color: Color
    let title: String
    let detail: String
    var id: String { title }
    private static var iconDetail: String {
        let detail: String = tr("在主屏幕按住月记的图标：记一笔、记收入、转账或扫描小票。宽的小组件上也有这四个按钮。", "Hold the YueJi icon on the Home Screen: add an entry, income or a transfer, or scan a receipt. The wide widget has the same four buttons.", "Tekan lama ikon YueJi di Skrin Utama: tambah rekod, pendapatan atau pindahan, atau imbas resit. Widget lebar juga ada empat butang itu.")
        if IconShortcut.listening { return detail }
        let first: String = tr("第一次用之前，先在多任务界面把月记划掉一次，再打开。", "Before the first time, swipe YueJi away in the app switcher once and open it again.", "Sebelum kali pertama, tutup YueJi sekali di penukar app, kemudian buka semula.")
        return detail + " " + first
    }
    /// How many of them stand open; the rest is folded away.
    static let fresh = 5
    static var latest: [WhatsNew] {
        [WhatsNew(symbol: "arrow.triangle.2.circlepath", color: IslandPalette.lagoon, title: tr("定存自动续存", "Deposits that renew by themselves", "Deposit yang diperbaharui sendiri"),
                  detail: tr("打开“到期自动续存”，定存每期到期都会按同样时间续下去，直到你结束它。利息可选加进存款或付到账户。", "Switch on Renews by itself, and a deposit carries on for the same time each time it matures, until you end it. Its interest joins it or is paid to your account.", "Hidupkan Diperbaharui sendiri, dan deposit diteruskan untuk tempoh yang sama setiap kali matang sehingga anda menamatkannya. Faedahnya masuk ke deposit atau dibayar ke akaun anda.")),
         WhatsNew(symbol: "lock.shield.fill", color: IslandPalette.mint, title: tr("EPF 每月自己增加", "EPF that grows every month", "KWSP yang bertambah setiap bulan"),
                  detail: tr("填上每月存入的数目，余额会在每月 15 日自动加上。派息一年一次，月记会算出大约多少，并在 3 月初提醒你更新。", "Enter what goes in each month, and the balance grows by it on the 15th. The dividend comes once a year: YueJi shows about how much it is and reminds you to update it in early March.", "Masukkan amaun yang masuk setiap bulan, dan baki bertambah pada 15 hari bulan. Dividen dibayar setahun sekali: YueJi menunjukkan anggarannya dan mengingatkan anda mengemas kininya pada awal Mac.")),
         WhatsNew(symbol: "creditcard.fill", color: IslandPalette.leaf, title: tr("银行付款自动认出商户", "Shops read from every bank", "Kedai dibaca daripada setiap bank"),
                  detail: tr("Ryt Bank 的刷卡通知会自动记账。其他银行的付款通知也会读出商户、金额和时间；写法没见过的，由 iPhone 上的 Apple AI 来读，填好等你确认。", "Ryt Bank card payments are recorded by themselves. Other banks' notices give their shop, amount and time too, and Apple AI on your iPhone reads the ones worded in a new way, filled in and waiting for you.", "Bayaran kad Ryt Bank direkod sendiri. Notifikasi bank lain turut memberi kedai, amaun dan masa, dan AI Apple pada iPhone anda membaca ayat yang baharu, diisi dan menunggu anda.")),
         WhatsNew(symbol: "creditcard.and.123", color: IslandPalette.sky, title: tr("每张银行卡找到自己的账户", "Every card finds its account", "Setiap kad menemui akaunnya"),
                  detail: tr("在账户里填银行卡最后 4 位，或确认付款时选一次账户，以后这张卡都会归到那里。外币刷卡会显示原币金额和马币估算。", "Enter a card's last four digits on its account, or choose the account once when you confirm a payment, and that card goes there from then on. Card payments in another currency show that amount and about how much it is in ringgit.", "Isi empat digit akhir kad pada akaunnya, atau pilih akaun sekali semasa mengesahkan bayaran, dan kad itu akan masuk ke situ selepas ini. Bayaran kad dalam mata wang lain menunjukkan amaun itu dan anggaran ringgitnya.")),
         WhatsNew(symbol: "checkmark.circle.fill", color: IslandPalette.leaf, title: tr("一笔付款只出现一次", "One payment shows once", "Satu bayaran muncul sekali"),
                  detail: tr("Apple Pay 和银行说的是同一笔时，会自动合成一笔。“待处理”只留下资料不完整的；已记好、只差账户的，在账户页处理。", "When Apple Pay and your bank tell of the same payment, they become one entry. To review keeps only what isn't complete; entries that only need an account are on the Accounts tab.", "Apabila Apple Pay dan bank anda memberitahu bayaran yang sama, ia menjadi satu rekod. Untuk disemak hanya menyimpan yang tidak lengkap; rekod yang hanya perlukan akaun ada di tab Akaun.")),
         WhatsNew(symbol: "calendar.badge.clock", color: IslandPalette.lagoon, title: tr("定存可选 3 个月", "Fixed deposits for 3 months", "Deposit tetap untuk 3 bulan"),
                  detail: tr("定期存款可选 1、3、6、9、12 个月或自选日期，利息按存的时间算。到期后点“续存”，就按同样的时间再存一次。", "Choose 1, 3, 6, 9 or 12 months or any other date, and the interest follows it. Once a deposit has matured, Renew places it again for the same time.", "Pilih 1, 3, 6, 9 atau 12 bulan atau tarikh lain, dan faedah dikira mengikutnya. Selepas matang, Perbaharui menyimpannya semula untuk tempoh yang sama.")),
         WhatsNew(symbol: "cross.case.fill", color: IslandPalette.berry, title: tr("体检报告读得更准", "Health reports read more carefully", "Laporan kesihatan dibaca dengan lebih teliti"),
                  detail: tr("看起来在范围外的结果，月记会先给你看报告上的那一行，你核对后才计分。旧报告请删除后再读一次。", "When a result looks outside its range, YueJi first shows you the line on your report, and counts it only once you have checked it. Delete an older report and read it again.", "Apabila satu keputusan nampak di luar julat, YueJi menunjukkan baris pada laporan dahulu dan hanya mengiranya selepas anda semak. Padam laporan lama dan baca semula.")),
         WhatsNew(symbol: "rectangle.stack.fill", color: IslandPalette.sky, title: tr("每一页同一个样子", "Every page works the same way", "Setiap halaman sama caranya"),
                  detail: tr("报销、账单、旅行、人、收入、资产和账目详情都和账户详情一样：上面一张卡片，下面是按钮；右上角的铅笔是编辑，删除在最下面。", "Reimbursements, bills, trips, people, income, assets and entries now look like an account's page: a card on top, the buttons under it, the pencil in the corner to edit, and Delete at the end.", "Tuntutan, bil, perjalanan, orang, pendapatan, aset dan rekod kini seperti halaman akaun: kad di atas, butang di bawahnya, pensel di penjuru untuk edit, dan Padam di hujung.")),
         WhatsNew(symbol: "building.columns.fill", color: IslandPalette.leaf, title: tr("账户页整理好了", "A tidier Accounts tab", "Tab Akaun yang lebih kemas"),
                  detail: tr("用上面的按钮只看账户、资产、负债或进出。添加资产或负债就像记一笔账：先填金额，再点种类。停车助手在工具页。", "The chips at the top show only accounts, assets, liabilities or activity. Adding an asset or a debt works like adding an expense: the amount first, then tap what it is. Parking is on Tools.", "Cip di atas menunjukkan akaun, aset, liabiliti atau aktiviti sahaja. Menambah aset atau hutang seperti menambah belanja: amaun dahulu, kemudian ketik jenisnya. Parkir ada di Alat.")),
         WhatsNew(symbol: "arrow.clockwise", color: IslandPalette.sky, title: tr("该刷新时提醒你", "Reminded before it stops opening", "Diingatkan sebelum ia berhenti dibuka"),
                  detail: tr("设置里可以看到月记还能打开几天。到期前两天和前一天会提醒你用 AltStore 刷新；刷新后回来点一下“我今天刷新了”。", "Settings shows how many more days YueJi opens. Two days and one day before, it reminds you to refresh it in AltStore; afterwards tap I refreshed it today.", "Tetapan menunjukkan berapa hari lagi YueJi boleh dibuka. Dua hari dan sehari sebelumnya, ia mengingatkan anda untuk menyegarkannya dalam AltStore; selepas itu ketik Saya segarkan hari ini.")),
         WhatsNew(symbol: "magnifyingglass", color: IslandPalette.mint, title: tr("搜索工具和设置", "Search tools and settings", "Cari alat dan tetapan"),
                  detail: tr("在工具页输入一个词，例如“验血”“备份”“停车”，就能直接打开。三种语言都可以。", "On Tools, type a word such as blood, backup or parking and open it straight away. All three languages work.", "Di Alat, taip perkataan seperti darah, sandaran atau parkir dan buka terus. Ketiga-tiga bahasa boleh digunakan.")),
         WhatsNew(symbol: "stethoscope", color: IslandPalette.berry, title: tr("身体健康", "Body health", "Kesihatan badan"),
                  detail: tr("在工具里选验血或体检的 PDF，月记会列出每项结果、给总分和建议，并提醒你下次体检。报告只在 iPhone 上读取，不会同步到云端。", "In Tools, choose the PDF of a blood test or body check. YueJi lists every result, gives a score and suggestions, and reminds you of the next check. Reports are read on your iPhone and never go to cloud sync.", "Di Alat, pilih PDF ujian darah atau pemeriksaan badan. YueJi menyenaraikan setiap keputusan, memberi skor dan cadangan, serta mengingatkan pemeriksaan seterusnya. Laporan dibaca pada iPhone anda dan tidak disegerakkan ke awan.")),
         WhatsNew(symbol: "arrow.left.arrow.right", color: IslandPalette.leaf, title: tr("一笔转账，两条通知", "One transfer, two notices", "Satu pindahan, dua notifikasi"),
                  detail: tr("自己的账户之间转账，两家银行都会通知。不管是哪家银行、先后顺序，月记都会找出另一边，合成一笔，只算一次。同一个名字确认过一次，以后自动合并。", "Moving money between your own accounts makes two notices. Whichever banks they are and whichever comes first, YueJi finds the other half and counts the money once. Confirm a name as yours once, and the next ones join by themselves.", "Memindahkan wang antara akaun sendiri menghasilkan dua notifikasi. Tidak kira bank mana atau yang mana dahulu, YueJi mencari separuh lagi dan mengira wang sekali sahaja. Sahkan satu nama sekali, dan yang berikutnya bergabung sendiri.")),
         WhatsNew(symbol: "scalemass.fill", color: IslandPalette.mint, title: tr("资产与负债", "Assets and liabilities", "Aset dan liabiliti"),
                  detail: tr("账户页现在直接显示资产、负债和净资产，并列出每一项。可以记定期存款、保险、黄金、押金、个人贷款和先买后付；定存和保费到期前会提醒。", "The Accounts tab now shows your assets, liabilities and net worth, and lists each one. Fixed deposits, insurance, gold, deposits paid, personal loans and pay later have their own types, with a reminder before a deposit matures or a premium is due.", "Tab Akaun kini menunjukkan aset, liabiliti dan nilai bersih anda, serta menyenaraikan setiap satu. Deposit tetap, insurans, emas, deposit dibayar, pinjaman peribadi dan bayar kemudian ada jenisnya sendiri, dengan peringatan sebelum deposit matang atau premium perlu dibayar.")),
         WhatsNew(symbol: "banknote.fill", color: IslandPalette.mint, title: tr("收款和转账都能选现金", "Cash wherever money goes", "Tunai di mana-mana"),
                  detail: tr("别人给你现金，收款账户直接选“现金”。转账的两边也能选现金；还没有现金账户时会自动建立。", "When someone hands you cash, choose Cash as the account it goes into. A transfer can go from or to Cash too, and the Cash account is made for you the first time.", "Apabila orang memberi anda tunai, pilih Tunai sebagai akaun penerima. Pindahan juga boleh dari atau ke Tunai, dan akaun Tunai dibuat untuk anda pada kali pertama.")),
         WhatsNew(symbol: "square.grid.3x3.fill", color: IslandPalette.sky, title: tr("每个用途只出现一次", "Every answer once", "Setiap jawapan sekali sahaja"),
                  detail: tr("确认一笔钱的用途时，所有选择都在同一处，不再有重复的按钮。", "When you confirm what money was for, all the choices are in one place and no button appears twice.", "Apabila mengesahkan tujuan wang, semua pilihan ada di satu tempat dan tiada butang berulang.")),
         WhatsNew(symbol: "banknote.fill", color: IslandPalette.mint, title: tr("ATM 存取现金", "Cash in and out at the ATM", "Tunai masuk dan keluar di ATM"),
                  detail: tr("点 + 选“ATM 取现金”或“ATM 存现金”。钱在银行和“现金”账户之间移动，不算消费或收入。", "Tap + and choose Cash withdrawal or Cash deposit. The money moves between your bank and a Cash account, so it is neither spending nor income.", "Ketik + dan pilih Pengeluaran tunai atau Deposit tunai. Wang bergerak antara bank dan akaun Tunai, jadi ia bukan belanja atau pendapatan.")),
         WhatsNew(symbol: "arrow.triangle.branch", color: IslandPalette.leaf, title: tr("一笔钱，几个用途", "One payment, several purposes", "Satu bayaran, beberapa tujuan"),
                  detail: tr("收到 RM350，其中 RM50 是别人的：选“分几份”，填 RM50，剩下的自动算好。", "RM350 came in and RM50 of it is someone else's: choose Several things, enter RM50, and the rest is worked out.", "RM350 masuk dan RM50 daripadanya wang orang lain: pilih Beberapa, isi RM50, dan selebihnya dikira.")),
         WhatsNew(symbol: "tray.full.fill", color: IslandPalette.pumpkin, title: tr("别人的钱，分开记", "Other people's money kept apart", "Wang orang lain diasingkan"),
                  detail: tr("帮人代收、转交、帮别人付款，都有自己的选项，不会混进你的收入和消费。Ryt Bank 的付款通知也能看懂了。", "Holding money for someone, passing it on and paying for someone each have their own choice, apart from your income and spending. Ryt Bank payments are read too.", "Memegang wang untuk orang, menyerahkannya dan membayar untuk orang ada pilihan sendiri, berasingan daripada pendapatan dan belanja anda. Bayaran Ryt Bank juga boleh dibaca.")),
         WhatsNew(symbol: "paintbrush.fill", color: IslandPalette.lavender, title: tr("自己的分类更好做", "Make a category your own", "Buat kategori anda sendiri"),
                  detail: tr("点一下就选颜色和图标，图标有二十个，马上看到样子。", "Tap a colour and one of twenty icons, and see it as you choose.", "Ketik warna dan satu daripada dua puluh ikon, dan lihat hasilnya serta-merta.")),
         WhatsNew(symbol: "chart.bar.xaxis", color: IslandPalette.sky, title: tr("比较更公平", "A fairer comparison", "Perbandingan lebih adil"),
                  detail: tr("还没过完的月份，和上个月的同一段日子比较。", "A month that isn't over is compared with the same days of the month before.", "Bulan yang belum tamat dibandingkan dengan hari yang sama bulan sebelumnya.")),
         WhatsNew(symbol: "building.columns.fill", color: IslandPalette.mint, title: tr("页面更清楚", "Clearer pages", "Halaman lebih jelas"),
                  detail: tr("净资产、月底预测和月度回顾有了标志、图标和进度条；分类显示本月花了多少。", "Net worth, the forecast and the monthly review have logos, icons and bars, and categories show this month's spending.", "Nilai bersih, ramalan dan ulasan bulanan kini ada logo, ikon dan bar, dan kategori menunjukkan belanja bulan ini.")),
         WhatsNew(symbol: "plus.forwardslash.minus", color: IslandPalette.lagoon, title: tr("边输入边加", "Add up as you type", "Campur sambil menaip"),
                  detail: tr("数字键盘上方有加、减、乘。输入 12.50 + 8.90，下面就显示总数，保存的也是总数。", "Plus, minus and times stand above the number pad. Type 12.50 + 8.90 and the total shows below; the total is what gets saved.", "Tambah, tolak dan darab ada di atas pad nombor. Taip 12.50 + 8.90 dan jumlahnya dipaparkan di bawah; jumlah itulah yang disimpan.")),
         WhatsNew(symbol: "gauge.with.dots.needle.33percent", color: IslandPalette.mint, title: tr("预算自动延续", "Your budget carries on", "Bajet anda diteruskan"),
                  detail: tr("新的一个月会沿用上个月的预算，不用再输入。随时可以在概览调整或移除。", "A new month starts with last month's budget, so there is nothing to type again. Change or remove it on the Overview at any time.", "Bulan baharu bermula dengan bajet bulan lepas, jadi tiada apa perlu ditaip lagi. Ubah atau buang di Ringkasan pada bila-bila masa.")),
         WhatsNew(symbol: "checklist", color: IslandPalette.sky, title: tr("一次改多笔", "Change several at once", "Ubah beberapa sekali gus"),
                  detail: tr("在账本点 ···，再点“选择多笔账目”。勾选后一次改分类、改账户或删除。先搜索或筛选，就只列出那些。", "In the Ledger tap ··· and Select entries. Tick them, then change the category or account, or delete them, in one go. Search or filter first and only those are listed.", "Dalam Lejar ketik ··· dan Pilih rekod. Tandakan, kemudian ubah kategori atau akaun, atau padam, sekali gus. Cari atau tapis dahulu dan hanya itu disenaraikan.")),
         WhatsNew(symbol: "creditcard.fill", color: IslandPalette.mint, title: tr("账户自己选好了", "Your account is already chosen", "Akaun anda sudah dipilih"),
                  detail: tr("记账时会先选好你常用的账户，按商店和分类来选，点一下就能换。账户页会列出没选账户的账目，可以一次归好。固定消费也能选从哪个账户付。", "A new entry starts with the account you usually use for that shop or category, and a tap changes it. Accounts lists the entries that have none, to put right in one go. Bills can say where they are paid from too.", "Rekod baharu bermula dengan akaun yang biasa anda guna untuk kedai atau kategori itu, dan satu ketikan menukarnya. Akaun menyenaraikan rekod tanpa akaun untuk dibetulkan sekali gus. Bil juga boleh menyatakan akaun yang membayarnya.")),
         WhatsNew(symbol: "pencil.circle.fill", color: IslandPalette.sky, title: tr("记错了，马上改", "Fix a slip at once", "Betulkan silap serta-merta"),
                  detail: tr("保存后的提示上有“编辑”。账本的筛选也多了账户，只看从一个账户付的钱。", "The Saved message has an Edit button. The Ledger's filter now has accounts as well, to see only what one of them paid.", "Mesej Disimpan ada butang Edit. Penapis Lejar kini ada akaun juga, untuk melihat hanya yang dibayar oleh satu akaun.")),
         WhatsNew(symbol: "eye.fill", color: IslandPalette.lagoon, title: tr("看得更清楚，用得更顺手", "Clearer and easier", "Lebih jelas dan mudah"),
                  detail: tr("小字颜色更深，内容不再透过底部的标签栏，当前标签有颜色。以前要滑动才看到的操作，现在直接有按钮。选付款账户时，余额最多的排最前。", "Small words are darker, nothing shows through the bar at the bottom, and the tab you are on is in colour. What used to hide behind a swipe now has a button. When you choose an account, the largest comes first.", "Tulisan kecil lebih gelap, tiada apa kelihatan melalui bar di bawah, dan tab semasa berwarna. Tindakan yang dahulunya perlu dileret kini ada butang. Apabila memilih akaun, yang terbesar didahulukan.")),
         WhatsNew(symbol: "magnifyingglass", color: IslandPalette.mint, title: tr("账本更容易找", "Find it in the Ledger", "Lebih mudah dicari dalam Lejar"),
                  detail: tr("选了分类，就只显示那个分类的消费，混合账单也只算那一部分。搜索现在能找金额和姓名。", "Choose a category and only its spending shows, counting just that part of a mixed receipt. Search now finds amounts and people's names too.", "Pilih kategori dan hanya belanjanya dipaparkan, termasuk hanya bahagian itu daripada resit bercampur. Carian kini mencari amaun dan nama orang juga.")),
         WhatsNew(symbol: "checkmark.seal.fill", color: IslandPalette.sky, title: tr("更干净的画面", "A cleaner look", "Paparan lebih kemas"),
                  detail: tr("星星和月亮不再遮住文字和金额，提示卡不再透明，账户卡片一样高，图表也不再出声。", "The moon and stars no longer cover words or amounts, notices are solid, account cards are all the same height, and charts are silent.", "Bulan dan bintang tidak lagi menutup perkataan atau jumlah, notis tidak lagi lut sinar, semua kad akaun sama tinggi, dan carta tidak berbunyi.")),
         WhatsNew(symbol: "arrow.down.circle.fill", color: IslandPalette.mint, title: tr("余额最多的账户排最前", "Largest account first", "Akaun terbesar dahulu"),
                  detail: tr("账户页的卡片按余额从多到少排列，余额变了，顺序也会跟着变。", "The cards on Accounts run from the largest balance to the smallest, and move when a balance changes.", "Kad di Akaun disusun daripada baki terbesar kepada terkecil, dan berubah apabila baki berubah.")),
         WhatsNew(symbol: "square.grid.2x2.fill", color: IslandPalette.sky, title: tr("每一页都更清楚", "Every page, clearer", "Setiap halaman lebih jelas"),
                  detail: tr("一页能做的事排成一行图标，点一下就开始。点标题里的月份，就能跳到任何一个月。右上角的 + 在每个标签都是记一笔。", "What you can do on a page stands in one row of tiles, a tap each. Tap the month to go to any other month. And the + in the corner adds an entry on every tab.", "Apa yang boleh dibuat pada halaman tersusun dalam satu baris ikon, satu ketikan sahaja. Ketik bulan untuk pergi ke bulan lain. Dan + di penjuru menambah rekod pada setiap tab.")),
         WhatsNew(symbol: "bell.fill", color: IslandPalette.pumpkin, title: tr("月亮会提醒你", "Your moon reminds you", "Bulan mengingatkan anda"),
                  detail: tr("它只在当天还没有记录时才问你，也记得你已经连续几天。在通知上就能回答“没有花钱”，今天就有它的星星。在设置的提醒与通知里开启。", "It asks only on days with nothing written down, and it knows how many you have in a row. Say Nothing spent right on the notification and the day gets its star. Turn it on in Settings, under Reminders & notifications.", "Ia bertanya hanya pada hari yang belum ada catatan, dan tahu berapa hari anda berturut-turut. Jawab Tiada belanja terus pada notifikasi dan hari itu mendapat bintangnya. Hidupkan dalam Tetapan, di Peringatan & notifikasi.")),
         WhatsNew(symbol: "moonphase.waxing.gibbous", color: IslandPalette.lavender, title: tr("收集你的满月", "Collect your full moons", "Kumpul bulan purnama anda"),
                  detail: tr("每个月都是一轮月亮，一天都没漏就是满月。在星星之路点最上面的星星，再往上拉，就能看到全部。点一轮月亮，回到那个月。", "Every month is a moon, and one without a missing day is full. On the star path, tap the star at the top and pull the sheet up to see them all. Tap a moon to go to its month.", "Setiap bulan ada bulannya, dan ia penuh apabila tiada hari yang tertinggal. Di laluan bintang, ketik bintang di atas dan tarik helaian ke atas untuk melihat semuanya. Ketik satu untuk pergi ke bulan itu.")),
         WhatsNew(symbol: "arrow.left.arrow.right.circle.fill", color: IslandPalette.sky, title: tr("星星帮你转账", "A star carries your transfers", "Bintang membawa pindahan anda"),
                  detail: tr("在账户页转账，一颗星星会把钱从一张卡带到另一张：这边减少，那边增加。", "Make a transfer on Accounts and a star takes the money from one card to the other: one balance falls, then the other rises.", "Buat pindahan di Akaun dan sebutir bintang membawa wang dari satu kad ke kad yang lain: satu baki turun, kemudian satu lagi naik.")),
         WhatsNew(symbol: "star.square.fill", color: IslandPalette.berry, title: tr("储蓄罐住进主屏幕", "Your savings jar on the Home Screen", "Balang simpanan di Skrin Utama"),
                  detail: tr("新的小组件：小号放一个目标，中号并排放三罐，天空随着早晚变化。点一罐，就到它的目标，再往里加星星。锁定屏幕上也有。", "A new widget: the small size holds one goal, the medium size up to three jars side by side, under a sky that follows the hour. Tap a jar to open its goal and drop more stars in. The Lock Screen has it too.", "Widget baharu: saiz kecil memuatkan satu matlamat, saiz sederhana hingga tiga balang bersebelahan, di bawah langit yang mengikut waktu. Ketik balang untuk membuka matlamatnya dan menambah bintang. Skrin Kunci juga ada.")),
         WhatsNew(symbol: "moon.stars.circle.fill", color: IslandPalette.lagoon, title: tr("月亮成了图标", "Your moon is the app icon", "Bulan anda kini ikon app"),
                  detail: tr("主屏幕和每条通知上，都是它的笑脸。在设置的外观与语言里还可以换：靠近的笑脸、夜晚，或原来的图标。", "Its smile is on your Home Screen and on every notification. In Settings, under Appearance & language, you can switch to a close-up, to night or back to the old icon.", "Senyumannya ada di Skrin Utama dan pada setiap notifikasi. Dalam Tetapan, di Paparan & bahasa, anda boleh menukarnya kepada wajah dekat, malam atau ikon lama.")),
         WhatsNew(symbol: "character.bubble.fill", color: IslandPalette.pumpkin, title: tr("记账时，月亮就在旁边", "The moon keeps you company", "Bulan menemani anda"),
                  detail: tr("它看着你输入金额，快超支时会替你担心。点一下，它就告诉你这笔之后今天还能花多少。保存时，它的星星会飞到总额。", "It sits beside the amount in every form, follows what you type and worries when it gets too much. Tap it to hear what this leaves for today. When you save, its star flies to your total.", "Ia duduk di sebelah jumlah dalam setiap borang, mengikut apa yang anda taip dan risau apabila terlalu banyak. Ketik untuk tahu baki hari ini selepasnya. Apabila disimpan, bintangnya terbang ke jumlah anda.")),
         WhatsNew(symbol: "star.circle.fill", color: IslandPalette.sky, title: tr("每个目标一罐星星", "A jar of stars for every goal", "Sebalang bintang untuk setiap matlamat"),
                  detail: tr("存进去的钱变成星星，一颗颗落进罐子，存满时整个罐子都会发光。点一下罐子，或倾斜手机，星星也会跟着动。", "What you save falls in as stars, and a full jar lights up. Tap the jar or tilt your iPhone and the stars move.", "Simpanan anda jatuh ke dalamnya sebagai bintang, dan balang yang penuh bersinar. Ketik balang atau sengetkan iPhone, dan bintang-bintangnya bergerak.")),
         WhatsNew(symbol: "play.rectangle.fill", color: IslandPalette.leaf, title: tr("你的一年，月亮讲给你听", "Your year, told by your moon", "Tahun anda, diceritakan oleh bulan"),
                  detail: tr("它的星星在夜空里写下年份，每个月变成一座亮灯的塔，最后还有烟花。从 12 月 15 日到 1 月底，在概览上点“播放”；其他时候在工具里的年度回顾。结尾可以分享一张没有金额的图片。", "Its star writes the year in the sky, every month becomes a lit tower, and it ends with fireworks. Tap Play on the Overview from 15 December to the end of January, or open Year in review in Tools at any time. At the end you can share a picture of it, without any amounts.", "Bintangnya menulis tahun di langit, setiap bulan menjadi menara bercahaya, dan berakhir dengan bunga api. Ketik Main di Ringkasan dari 15 Disember hingga akhir Januari, atau buka Ulasan tahunan dalam Alat pada bila-bila masa. Di penghujungnya anda boleh berkongsi gambar tanpa sebarang jumlah.")),
         WhatsNew(symbol: "moon.stars.fill", color: IslandPalette.lavender, title: tr("你的月亮活了", "Your moon is alive", "Bulan anda kini hidup"),
                  detail: tr("它会眨眼，为每一笔账欢呼，预算快用完时也会替你担心。点一下，它就告诉你今天还能花多少。", "It blinks, cheers for every entry, and worries with you when the budget is nearly gone. Tap it and it tells you what is left for today.", "Ia berkelip, bersorak untuk setiap rekod, dan turut risau apabila bajet hampir habis. Ketik dan ia memberitahu baki untuk hari ini.")),
         WhatsNew(symbol: "star.fill", color: IslandPalette.pumpkin, title: tr("每天一颗星", "A star for each day", "Satu bintang setiap hari"),
                  detail: tr("每天记一笔，或点“今天没花”，就得到一颗星。点概览上方的星星，走走你的星星之路，漏掉的日子也能补上。连续 7 天，星星会连成北斗。", "Write something down, or say that nothing was spent, and the day gets its star. Tap the star at the top of the Overview to walk your star path, where a missing day can still be filled in. Seven in a row make the Big Dipper.", "Catat sesuatu, atau nyatakan tiada belanja, dan hari itu mendapat bintangnya. Ketik bintang di atas Ringkasan untuk menyusuri laluan bintang anda; hari yang tertinggal masih boleh diisi. Tujuh hari berturut-turut menjadi Biduk.")),
         WhatsNew(symbol: "apps.iphone", color: IslandPalette.lavender, title: tr("月亮住进主屏幕", "Your moon on the Home Screen", "Bulan anda di Skrin Utama"),
                  detail: tr("新的小组件：月亮在早晚变化的天空下，醒着、想着、睡着，旁边是连续记账的天数。中号的还能直接回答今天有没有花钱。", "A new widget: your moon wakes, wonders and sleeps under a sky that follows the hour, beside your days in a row. The medium size lets you answer the day's question right there.", "Widget baharu: bulan anda bangun, tertanya-tanya dan tidur di bawah langit yang mengikut waktu, di sebelah hari berturut-turut anda. Saiz sederhana membolehkan anda menjawab soalan hari itu terus di situ.")),
         WhatsNew(symbol: "waveform", color: IslandPalette.sky, title: tr("听得见，摸得到", "Hear it, feel it", "Dengar dan rasa"),
                  detail: tr("每次保存都有轻轻的一声和一下触感，金额越大，越低沉、越厚重。手指滑过图表时只有轻轻的触感，没有声音。在设置的外观与语言里可以试听，也可以关掉。", "Every save has its own soft chime and touch, and the more money it was, the deeper they go. A chart under your finger ticks lightly and stays silent. Try them or switch them off in Settings, under Appearance & language.", "Setiap simpanan ada bunyi dan sentuhan lembutnya sendiri; lebih besar jumlahnya, lebih dalam. Carta di bawah jari hanya berdetik lembut, tanpa bunyi. Cuba atau matikannya dalam Tetapan, di Paparan & bahasa.")),
         WhatsNew(symbol: "sparkles", color: IslandPalette.berry, title: tr("星星带走每一笔", "A star takes each entry home", "Bintang membawa setiap rekod"),
                  detail: tr("保存一笔账，金色的星会把它带到总额。转动手机，银行卡上的光也会跟着动。", "Save an entry and a gold star takes it to your total. Tilt your iPhone and light slides over your bank cards.", "Simpan rekod dan bintang emas membawanya ke jumlah anda. Sengetkan iPhone dan cahaya bergerak di atas kad bank anda.")),
         WhatsNew(symbol: "suitcase.rolling.fill", color: IslandPalette.sky, title: tr("一趟旅行，一页看完", "A whole trip on one page", "Satu perjalanan, satu halaman"),
                  detail: tr("打开旅行账本：今天是第几天、预算每天还剩多少、哪天花得最多、谁还没结清。", "Open a trip in Travel books: which day it is, what's left a day, the most expensive day, and who still has to settle.", "Buka perjalanan dalam Buku perjalanan: hari ke berapa, baki sehari, hari paling mahal, dan siapa belum selesai.")),
         WhatsNew(symbol: "hand.tap.fill", color: IslandPalette.lagoon, title: tr("按住图标就开始", "Start from the app icon", "Mula dari ikon app"),
                  detail: iconDetail)]
    }
}

private struct WhatsNewRow: View {
    let item: WhatsNew
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            IslandIconTile(symbol: item.symbol, color: item.color, size: 44).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title).font(.headline)
                Text(item.detail).font(.subheadline).foregroundStyle(IslandTheme.quiet).fixedSize(horizontal: false, vertical: true)
            }
            .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}

private var installedVersion: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "-" }
private var installedBuild: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "-" }

struct CSVDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.commaSeparatedText] }
    var data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

struct AutomationSetupView: View {
    @Environment(\.locale) private var uiLocale
    @EnvironmentObject private var model: LedgerModel
    var body: some View {
        let _ = uiLocale.identifier
        List {
            Section {
                NavigationLink { ShortcutHelpView() } label: {
                    IslandRowLabel(title: "Apple Pay", symbol: "creditcard.fill", color: IslandPalette.sky)
                }
                NavigationLink { TNGInboxView() } label: {
                    IslandRowLabel(title: tr("银行与 TNG", "Banks and TNG", "Bank dan TNG"), symbol: "bell.badge.fill", color: IslandPalette.lagoon)
                }
            } footer: { Text(tr("在「快捷指令」设置一次，之后的付款会自己记进来。", "Set each up once in Shortcuts. After that, payments arrive here by themselves.", "Sediakan sekali dalam Pintasan. Selepas itu, bayaran masuk ke sini sendiri.")).foregroundStyle(IslandTheme.quiet) }
            Section(titled: tr("已收到的付款", "Payments received", "Bayaran diterima")) {
                NavigationLink { LedgerReviewQueue() } label: {
                    IslandRowLabel(title: tr("需要核对", "Needs review", "Perlu semakan"), symbol: "checklist", color: IslandPalette.pumpkin, value: "\(model.readIndex.reviewItems.count)")
                }
                NavigationLink { AutomationStatusView() } label: {
                    IslandRowLabel(title: tr("最近自动记账", "Recent automatic entries", "Rekod automatik terkini"), symbol: "clock.arrow.circlepath", color: IslandPalette.lavender)
                }
                NavigationLink { BankAccountsPage() } label: {
                    IslandRowLabel(title: tr("账户与付款对应", "Accounts and payment links", "Akaun dan pautan bayaran"), symbol: "link", color: IslandPalette.mint)
                }
            }
            IncomeAutoAllocationSection()
        }.yuejiListSurface().navigationTitle(tr("自动记账", "Automatic recording", "Rekod automatik")).navigationBarTitleDisplayMode(.inline)
    }
}
