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
    var guideDestination: String? = nil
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
    @AppStorage(SkyScene.settingKey) private var skies = true
    @AppStorage(SkyScene.choiceKey) private var skyChoice = ""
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
            if guideDestination == "appearance" { appearancePage }
            else if guideDestination == "categories" { CategoriesView() }
            else if guideDestination == "backup" { backupPage }
            else if guideDestination == "about" { aboutPage }
            else {
            List {
                Section {
                    AccountSettingsCard()
                }
                Section {
                    NavigationLink { appearancePage } label: {
                        IslandRowLabel(title: tr("外观与语言", "Appearance & language", "Paparan & bahasa"), symbol: "circle.lefthalf.filled", color: IslandPalette.lavender, value: languageName)
                    }
                    NavigationLink { NotificationSettingsView() } label: {
                        IslandRowLabel(title: tr("提醒与通知", "Reminders & notifications", "Peringatan & notifikasi"), symbol: "bell.fill", color: IslandPalette.pumpkin, value: reminderState)
                    }
                }
                Section {
                    NavigationLink { AutomationSetupView() } label: {
                        IslandRowLabel(title: tr("自动记账", "Automatic recording", "Rekod automatik"), symbol: "bolt.fill", color: IslandPalette.lagoon, value: waitingReview)
                    }
                    NavigationLink { CategoriesView() } label: {
                        IslandRowLabel(title: tr("消费分类", "Spending categories", "Kategori belanja"), symbol: "square.grid.2x2.fill", color: IslandPalette.sky, value: String(categories.count + model.ledger.customCategories.count))
                    }
                    NavigationLink { RatesView() } label: {
                        IslandRowLabel(title: tr("外币记账", "Foreign currency", "Mata wang asing"), symbol: "globe", color: IslandPalette.mint, value: savedCurrencies)
                    }
                    NavigationLink { AIFeaturesSettingsView() } label: {
                        IslandRowLabel(title: tr("AI 功能", "AI features", "Ciri AI"), symbol: "sparkles", color: IslandPalette.leaf, value: Self.onOff(aiCategories))
                    }
                }
                Section {
                    NavigationLink { backupPage } label: {
                        IslandRowLabel(title: tr("备份与导出", "Backups & export", "Sandaran & eksport"), symbol: "externaldrive.fill", color: IslandPalette.lavender, value: backupState, alert: backupFailing)
                    }
                    NavigationLink { aboutPage } label: {
                        IslandRowLabel(title: tr("关于月记", "About YueJi", "Tentang YueJi"), symbol: "info.circle.fill", color: IslandPalette.pebble, value: installedVersion)
                    }
                    Button { showingUsageGuide = true } label: {
                        HStack(spacing: 8) {
                            IslandRowLabel(title: tr("使用指南", "Getting started", "Panduan penggunaan"), symbol: "book.fill", color: IslandPalette.mint)
                            RowChevron()
                        }
                        .rowInk()
                    }
                }
            }.yuejiListSurface().navigationTitle(tr("设置", "Settings", "Tetapan"))
                .toolbar {
                    if let onClose {
                        ToolbarItem(placement: .cancellationAction) {
                            Button(tr("完成", "Done", "Selesai"), systemImage: "xmark") { onClose() }
                        }
                    }
                }
                .fileExporter(isPresented: $exporting, document: document, contentType: .json, defaultFilename: "YueJi-\(monthKey(Date()))") { if case .failure(let e) = $0 { model.error = e.localizedDescription } }
                .sheet(isPresented: $showingUsageGuide) { UsageGuideView().yuejiSheetSurface().ledgerFeedback(modal: true) }
                .sheet(item: $restorePreview) { preview in
                    RestorePreviewView(preview: preview) { loadBackups() }.ledgerFeedback(modal: true)
                }
            }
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
                    NavigationLink { HomeShortcutsView() } label: {
                        Text(tr("概览快捷方式", "Overview shortcuts", "Pintasan Ringkasan"))
                    }
                    .accessibilityIdentifier("settings.shortcuts")
            }
            AppIconSection()
            Section {
                Toggle(tr("每天一颗星", "A star for each day", "Satu bintang setiap hari"), isOn: $starred)
                    .accessibilityIdentifier("settings.dailyStar")
            } footer: {
                Text(tr("每天记一笔，或点“今天没花”，就得到一颗星。关闭后，概览不再显示这个问题、星星和当天的卡片。", "Write something down each day, or say that nothing was spent, and the day gets its star. Off, the Overview shows no question, no stars and no card for the day.", "Catat sesuatu setiap hari, atau nyatakan tiada belanja, dan hari itu mendapat bintangnya. Jika dimatikan, Ringkasan tidak menunjukkan soalan, bintang atau kad hari itu."))
            }
            Section {
                Toggle(tr("动画", "Animations", "Animasi"), isOn: $playful)
                Toggle(tr("背景随时间变化", "Time-of-day backgrounds", "Latar mengikut waktu"), isOn: $daylight)
                NavigationLink { SkyPageView() } label: {
                    LabeledContent(tr("天空与节日", "Sky & festivals", "Langit & perayaan"),
                                   value: SkyPageView.summary(skies: skies, choice: skyChoice, festivals: festivals, preview: festivalPreview))
                }
                .accessibilityIdentifier("settings.sky")
            } header: {
                Text(tr("动画", "Motion", "Gerakan"))
            } footer: {
                Text(tr("开启系统“减弱动态效果”或低电量模式时，动画会自动减少。", "Animations are reduced automatically with Reduce Motion or Low Power Mode.", "Animasi dikurangkan secara automatik dengan Kurangkan Gerakan atau Mod Kuasa Rendah."))
            }
            Section {
                Toggle(tr("音效", "Sound effects", "Kesan bunyi"), isOn: $sounds)
                Toggle(tr("触感反馈", "Haptics", "Haptik"), isOn: $haptics)
                if sounds || haptics { FeedbackSamples().padding(.vertical, 6) }
            } header: {
                Text(tr("声音与触感", "Sound & touch", "Bunyi & sentuhan"))
            } footer: {
                Text(tr("金额越大，声音越低沉，触感越厚重。声音会听从 iPhone 的静音开关，也不会打断你的音乐。", "The more money it was, the deeper it sounds and the heavier it feels. Sounds obey your iPhone's silent switch and never stop your music.", "Lebih besar jumlahnya, lebih dalam bunyinya dan lebih berat rasanya. Bunyi mengikut suis senyap iPhone dan tidak menghentikan muzik anda."))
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
                        ActionRow(title: tr("恢复上次导入前的数据", "Recover data before last restore", "Pulihkan data sebelum pemulihan terakhir"), symbol: "clock.arrow.circlepath", color: IslandPalette.pumpkin) {
                            previewBackup(LocalStore.shared.recoveryFile)
                        }
                    }
                    DisclosureGroup {
                        ForEach(backups, id: \.self) { url in Button { previewBackup(url) } label: {
                            Text(tr("恢复：", "Restore: ", "Pulihkan: ") + backupTitle(url))
                        } }
                    } label: {
                        IslandRowLabel(title: tr("找回较早的账本", "Recover an earlier ledger", "Dapatkan semula lejar lama"), symbol: "clock.arrow.circlepath", color: IslandPalette.pumpkin,
                                       value: backups.isEmpty ? nil : String(backups.count))
                    }
                } footer: {
                    Text(tr("换手机或卸载前，请先把完整备份存到「文件」或 iCloud Drive。", "Save a complete backup to Files or iCloud Drive before changing phones or uninstalling.", "Simpan sandaran lengkap ke Files atau iCloud Drive sebelum menukar telefon atau menyahpasang."))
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
                    Text(installedVersion + " (" + installedBuild + ")").font(.footnote).monospacedDigit().foregroundStyle(.secondary)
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
                Text(tr("新功能", "What's new", "Yang baharu"))
            }
            Section {
                let group: String? = SharedStore.connectedGroup
                LabeledContent(tr("小组件", "Widget", "Widget"), value: group == nil ? tr("未连接", "Not connected", "Tidak bersambung") : tr("已连接", "Connected", "Bersambung"))
                if let group { Text(group).font(.caption.monospaced()).foregroundStyle(.secondary).textSelection(.enabled) }
            } footer: {
                Text(tr("请用 AltStore 按时刷新月记，否则会无法打开或停止自动记账。小组件显示“未连接”时，请重新安装（不是刷新）。", "Refresh YueJi in AltStore on time, or it stops opening and recording. If the widget says Not connected, reinstall it instead of refreshing.", "Segarkan YueJi dalam AltStore tepat pada masanya, atau ia berhenti dibuka dan merekod. Jika widget Tidak bersambung, pasang semula, bukan segarkan."))
            }
            Section {} footer: {
                Text(tr("月亮的照片来自 NASA 科学可视化工作室。", "The photographs of the moon are by NASA's Scientific Visualization Studio.", "Gambar bulan daripada Scientific Visualization Studio, NASA."))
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
    var id: String { symbol }
    private static var iconDetail: String {
        let detail: String = tr("在主屏幕按住月记的图标：记一笔，或打开概览上的前三个快捷方式。宽的小组件上也有四个按钮。", "Hold the YueJi icon on the Home Screen: add an entry, or open the first three of your Overview shortcuts. The wide widget has four buttons too.", "Tekan lama ikon YueJi di Skrin Utama: tambah rekod, atau buka tiga pintasan pertama di Ringkasan anda. Widget lebar juga ada empat butang.")
        if IconShortcut.listening { return detail }
        let first: String = tr("第一次用之前，先在多任务界面把月记划掉一次，再打开。", "Before the first time, swipe YueJi away in the app switcher once and open it again.", "Sebelum kali pertama, tutup YueJi sekali di penukar app, kemudian buka semula.")
        return detail + " " + first
    }
    /// How many of them stand open; the rest is folded away.
    static let fresh = 5
    static var latest: [WhatsNew] {
        [WhatsNew(symbol: "hand.point.up.left.fill", color: IslandPalette.lavender, title: tr("每一步都看得见，点得到", "Every step in sight and in reach", "Setiap langkah jelas dan mudah disentuh"),
                  detail: tr("以前要左滑才找得到的操作，现在就在那一行上：略过建议、忘记店铺、加入购物清单。小按钮更容易点中，确认的提问就在你点的地方打开。", "What used to hide behind a swipe now stands in its row: put a suggestion away, forget a shop, add to the shopping list. Small buttons are easier to hit, and a question opens right where you tapped.", "Yang dahulu tersembunyi di sebalik leretan kini ada pada barisnya: ketepikan cadangan, lupakan kedai, tambah ke senarai beli-belah. Butang kecil lebih mudah disentuh, dan soalan muncul tepat di tempat anda mengetik.")),
         WhatsNew(symbol: "building.columns.fill", color: IslandPalette.mint, title: tr("每家银行都清清楚楚", "Every bank, crisp and clear", "Setiap bank, jelas dan kemas"),
                  detail: tr("近三十家银行和电子钱包换上了清晰的标志，大小一致，在卡片和列表上都好认。分账的付款里，每位朋友都有自己的一行，点一下就到他们的页面。", "Nearly thirty banks and wallets have a sharp mark, all the same size, on cards and in lists. And in a shared payment every friend has a row that leads to their page.", "Hampir tiga puluh bank dan e-dompet kini ada logo yang jelas dan sama saiz, pada kad dan dalam senarai. Dalam bayaran yang dikongsi, setiap rakan ada barisnya sendiri yang membawa ke halaman mereka.")),
         WhatsNew(symbol: "party.popper.fill", color: IslandPalette.pumpkin, title: tr("每个节日，专为月记而画", "Every festival, drawn for YueJi", "Setiap perayaan, dilukis untuk YueJi"),
                  detail: tr("灯笼和红包、弯月和马来粽、油灯、莲花、稻穗，还有圣诞树：节日来临时，它们在标题旁边轻轻摆动。还没到的节日，在星星之路上等你。想先看看，就到设置的外观与语言，打开“天空与节日”。", "Lanterns and red packets, the crescent and ketupat, oil lamps, lotus flowers, rice and a fir tree sway beside your title when their day comes. Those still ahead wait on the star path. To see them all now, open Sky & festivals in Settings, under Appearance & language.", "Tanglung dan angpau, bulan sabit dan ketupat, pelita, teratai, padi dan pokok Krismas berayun di sebelah tajuk apabila harinya tiba. Yang akan datang menunggu di laluan bintang. Untuk melihat semuanya sekarang, buka Langit & perayaan dalam Tetapan, di Paparan & bahasa.")),
         WhatsNew(symbol: "parkingsign.circle.fill", color: IslandPalette.sky, title: tr("停车计时，一眼看全", "The parking timer at a glance", "Pemasa parkir, sekali pandang"),
                  detail: tr("锁定屏幕和灵动岛上，现在能看到完整的地点、车牌和车位，旁边就是剩余时间。", "The Lock Screen and the Dynamic Island now show the whole place, your plate and your bay, beside the time that is left.", "Skrin Kunci dan Dynamic Island kini menunjukkan tempat penuh, nombor plat dan petak anda, di sebelah masa yang tinggal.")),
         WhatsNew(symbol: "balloon.2.fill", color: IslandPalette.lagoon, title: tr("每天都有自己的天空", "A sky for every day", "Langit untuk setiap hari"),
                  detail: tr("星期天放风筝，星期六热气球升空，星期五花瓣飘落，月圆之夜有天灯，元旦有烟花，而且从不挡住文字和金额。点一下月亮，天空就会动起来。在设置的外观与语言里，可以留住最喜欢的一片。", "Kites on Sunday, hot-air balloons on Saturday, falling blossoms on Friday, lanterns at the full moon and fireworks at New Year, never in front of your words and figures. Tap your moon to stir the sky. In Settings, under Appearance & language, you can keep the one you like best.", "Wau pada hari Ahad, belon udara panas pada hari Sabtu, bunga gugur pada hari Jumaat, tanglung ketika bulan penuh dan bunga api pada Tahun Baru, tanpa menutup tulisan dan amaun anda. Ketik bulan untuk menggerakkan langit. Dalam Tetapan, di Paparan & bahasa, anda boleh mengekalkan yang paling anda suka.")),
         WhatsNew(symbol: "pin.fill", color: IslandPalette.berry, title: tr("快捷方式由你选", "Shortcuts of your own", "Pintasan pilihan anda"),
                  detail: tr("长按概览上的四个按钮，就能换成你常用的，例如停车、账单或油价补贴。在工具里长按任何一个，也能把它放到概览。前三个也在月记的图标上：在主屏幕按住它就能看到。", "Hold one of the four tiles on the Overview to change it for what you use most, such as parking, bills or fuel. In Tools, hold any tile to put it on the Overview. The first three are on the YueJi icon too: hold it on the Home Screen.", "Tekan lama salah satu daripada empat jubin di Ringkasan untuk menukarnya kepada yang paling kerap anda guna, seperti parkir, bil atau minyak. Dalam Alat, tekan lama mana-mana jubin untuk meletakkannya di Ringkasan. Tiga yang pertama juga ada pada ikon YueJi: tekan lama ikon itu di Skrin Utama.")),
         WhatsNew(symbol: "doc.richtext.fill", color: IslandPalette.mint, title: tr("月报和扣税 PDF 更好看", "Reports worth sharing", "Laporan yang sedia dikongsi"),
                  detail: tr("月度回顾和扣税整理的 PDF 换了新样子：先看到总额，每个分类有自己的图标和进度条，每张收据一页。", "The PDFs of Monthly review and Tax relief have a new look: the total first, every category with its own tile and bar, and a page for each receipt.", "PDF Ulasan bulanan dan Pelepasan cukai ada rupa baharu: jumlah dahulu, setiap kategori dengan ikon dan barnya sendiri, dan satu halaman untuk setiap resit.")),
         WhatsNew(symbol: "play.circle.fill", color: IslandPalette.leaf, title: tr("每个月都有故事", "A story for every month", "Setiap bulan ada kisahnya"),
                  detail: tr("在月度回顾或星星之路的尽头点“播放”，月亮就把这个月讲给你听：每天一座亮灯的塔、最常去的店、没花钱的日子，还有你点亮的星星。每月第一周，它会主动问你要不要看上个月的。", "Tap Play in Monthly review, or at the end of the star path, and your moon tells the month: a lit tower for every day, the shop you saw most, the calm days and the stars you earned. In the first week of a month it offers you the last one.", "Ketik Main dalam Ulasan bulanan, atau di hujung Laluan bintang, dan bulan menceritakan bulan itu: satu menara berlampu bagi setiap hari, kedai yang paling kerap, hari tanpa belanja dan bintang yang anda kumpul. Pada minggu pertama setiap bulan, ia menawarkan kisah bulan lepas.")),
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
                  detail: tr("每次保存都有轻轻的一声和一下触感，金额越大，越低沉、越厚重。手指滑过图表，柱子越高，音也越高。在设置的外观与语言里可以试听，也可以关掉。", "Every save has its own soft chime and touch, and the more money it was, the deeper they go. Slide a finger over a chart and taller bars sound higher. Try them or switch them off in Settings, under Appearance & language.", "Setiap simpanan ada bunyi dan sentuhan lembutnya sendiri; lebih besar jumlahnya, lebih dalam. Luncurkan jari pada carta dan bar yang lebih tinggi berbunyi lebih tinggi. Cuba atau matikannya dalam Tetapan, di Paparan & bahasa.")),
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
                Text(item.detail).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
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
            } footer: { Text(tr("在「快捷指令」设置一次，之后的付款会自己记进来。", "Set each up once in Shortcuts. After that, payments arrive here by themselves.", "Sediakan sekali dalam Pintasan. Selepas itu, bayaran masuk ke sini sendiri.")) }
            Section(tr("已收到的付款", "Payments received", "Bayaran diterima")) {
                NavigationLink { LedgerReviewQueue() } label: {
                    let unread: Int = model.readIndex.reviewItems.count
                    IslandRowLabel(title: tr("需要核对", "Needs review", "Perlu semakan"), symbol: "checklist", color: IslandPalette.pumpkin, value: unread > 0 ? String(unread) : nil)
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
