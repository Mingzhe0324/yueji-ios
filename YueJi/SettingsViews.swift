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
    @AppStorage(DailyStars.settingKey) private var starred = false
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
                        IslandRowLabel(title: tr("关于 MoneyTrack", "About MoneyTrack", "Tentang MoneyTrack"), symbol: "info.circle.fill", color: IslandPalette.pebble, value: installedVersion)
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
                Toggle(tr("动画", "Animations", "Animasi"), isOn: $playful)
                Toggle(tr("背景随时间变化", "Time-of-day backgrounds", "Latar mengikut waktu"), isOn: $daylight)
            } header: {
                Text(tr("动画", "Motion", "Gerakan"))
            } footer: {
                FootNote(tr("开启系统“减弱动态效果”或低电量模式时，动画会自动减少。", "Animations are reduced automatically with Reduce Motion or Low Power Mode.", "Animasi dikurangkan secara automatik dengan Kurangkan Gerakan atau Mod Kuasa Rendah."))
            }
            Section {
                Toggle(tr("音效", "Sound effects", "Kesan bunyi"), isOn: $sounds)
                Toggle(tr("触感反馈", "Haptics", "Haptik"), isOn: $haptics)
                if sounds || haptics { FeedbackSamples().padding(.vertical, 6) }
            } header: {
                Text(tr("声音与触感", "Sound & touch", "Bunyi & sentuhan"))
            } footer: {
                FootNote(tr("金额越大，声音越低沉，触感越厚重。声音会听从 iPhone 的静音开关，也不会打断你的音乐。", "The more money it was, the deeper it sounds and the heavier it feels. Sounds obey your iPhone's silent switch and never stop your music.", "Lebih besar jumlahnya, lebih dalam bunyinya dan lebih berat rasanya. Bunyi mengikut suis senyap iPhone dan tidak menghentikan muzik anda."))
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
                    FootNote(tr("换手机或卸载前，请先把完整备份存到「文件」或 iCloud Drive。", "Save a complete backup to Files or iCloud Drive before changing phones or uninstalling.", "Simpan sandaran lengkap ke Files atau iCloud Drive sebelum menukar telefon atau menyahpasang."))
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
                    Text(tr("MoneyTrack", "MoneyTrack", "MoneyTrack")).font(.title2.weight(.bold))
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
                FootNote(tr("请用 AltStore 按时刷新 MoneyTrack，否则会无法打开或停止自动记账。小组件显示“未连接”时，请重新安装（不是刷新）。", "Refresh MoneyTrack in AltStore on time, or it stops opening and recording. If the widget says Not connected, reinstall it instead of refreshing.", "Segarkan MoneyTrack dalam AltStore tepat pada masanya, atau ia berhenti dibuka dan merekod. Jika widget Tidak bersambung, pasang semula, bukan segarkan."))
            }
        }.yuejiListSurface().navigationTitle(tr("关于 MoneyTrack", "About MoneyTrack", "Tentang MoneyTrack")).navigationBarTitleDisplayMode(.inline)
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
        let detail: String = tr("在主屏幕按住 MoneyTrack 的图标：记一笔，或打开概览上的前三个快捷方式。宽的小组件上也有四个按钮。", "Hold the MoneyTrack icon on the Home Screen: add an entry, or open the first three of your Overview shortcuts. The wide widget has four buttons too.", "Tekan lama ikon MoneyTrack di Skrin Utama: tambah rekod, atau buka tiga pintasan pertama di Ringkasan anda. Widget lebar juga ada empat butang.")
        if IconShortcut.listening { return detail }
        let first: String = tr("第一次用之前，先在多任务界面把 MoneyTrack 划掉一次，再打开。", "Before the first time, swipe MoneyTrack away in the app switcher once and open it again.", "Sebelum kali pertama, tutup MoneyTrack sekali di penukar app, kemudian buka semula.")
        return detail + " " + first
    }
    /// How many of them stand open; the rest is folded away.
    static let fresh = 5
    static var latest: [WhatsNew] {
        [WhatsNew(symbol: "checkmark.seal.fill", color: IslandPalette.sky, title: tr("新名字，新图标", "A new name and icon", "Nama dan ikon baharu"),
                  detail: tr("月记现在叫 MoneyTrack，图标是一个预算环。账目、设置和备份都没有变。另外三款图标在设置的“外观与语言”里。", "YueJi is now MoneyTrack, with a budget ring as its icon. Your entries, settings and backups are unchanged. Three more icons are in Settings, under Appearance & language.", "YueJi kini MoneyTrack, dengan gelang bajet sebagai ikonnya. Rekod, tetapan dan sandaran anda tidak berubah. Tiga lagi ikon ada dalam Tetapan, di Paparan & bahasa.")),
         WhatsNew(symbol: "chart.pie.fill", color: IslandPalette.mint, title: tr("预算，一眼看清", "Your budget at a glance", "Bajet anda sekali pandang"),
                  detail: tr("概览上，本月花费旁边的圆环显示预算用了多少。点它就能调整预算。", "On the Overview, the ring beside your spending shows how much of the budget is used. Tap it to change the budget.", "Di Ringkasan, gelang di sebelah belanja anda menunjukkan bajet yang telah digunakan. Ketik untuk mengubah bajet.")),
         WhatsNew(symbol: "rectangle.grid.1x2.fill", color: IslandPalette.lavender, title: tr("更干净，更简单", "Clean and simple", "Kemas dan ringkas"),
                  detail: tr("月亮、星星和天空的装饰都拿掉了。说明变短了，点一下就能看完整的内容。", "The moon, the stars and the decorations are gone. Notes are shorter: tap one to read all of it.", "Bulan, bintang dan hiasan telah dibuang. Nota lebih pendek: ketik untuk membaca semuanya.")),
         WhatsNew(symbol: "speaker.slash.fill", color: IslandPalette.pumpkin, title: tr("图表安静了", "Quiet graphs", "Graf yang senyap"),
                  detail: tr("手指滑过图表时不再有声音，只有轻轻的触感。打开时也不再有声音。", "Sliding a finger over a graph makes no sound any more, only a light touch. Opening is silent too.", "Meluncurkan jari pada graf tidak lagi berbunyi, hanya sentuhan ringan. Membuka app juga senyap.")),
         WhatsNew(symbol: "hand.point.up.left.fill", color: IslandPalette.lavender, title: tr("每一步都看得见，点得到", "Every step in sight and in reach", "Setiap langkah jelas dan mudah disentuh"),
                  detail: tr("以前要左滑才找得到的操作，现在就在那一行上：略过建议、忘记店铺、加入购物清单。小按钮更容易点中，确认的提问就在你点的地方打开。", "What used to hide behind a swipe now stands in its row: put a suggestion away, forget a shop, add to the shopping list. Small buttons are easier to hit, and a question opens right where you tapped.", "Yang dahulu tersembunyi di sebalik leretan kini ada pada barisnya: ketepikan cadangan, lupakan kedai, tambah ke senarai beli-belah. Butang kecil lebih mudah disentuh, dan soalan muncul tepat di tempat anda mengetik.")),
         WhatsNew(symbol: "building.columns.fill", color: IslandPalette.mint, title: tr("每家银行都清清楚楚", "Every bank, crisp and clear", "Setiap bank, jelas dan kemas"),
                  detail: tr("近三十家银行和电子钱包换上了清晰的标志，大小一致，在卡片和列表上都好认。分账的付款里，每位朋友都有自己的一行，点一下就到他们的页面。", "Nearly thirty banks and wallets have a sharp mark, all the same size, on cards and in lists. And in a shared payment every friend has a row that leads to their page.", "Hampir tiga puluh bank dan e-dompet kini ada logo yang jelas dan sama saiz, pada kad dan dalam senarai. Dalam bayaran yang dikongsi, setiap rakan ada barisnya sendiri yang membawa ke halaman mereka.")),
         WhatsNew(symbol: "parkingsign.circle.fill", color: IslandPalette.sky, title: tr("停车计时，一眼看全", "The parking timer at a glance", "Pemasa parkir, sekali pandang"),
                  detail: tr("锁定屏幕和灵动岛上，现在能看到完整的地点、车牌和车位，旁边就是剩余时间。", "The Lock Screen and the Dynamic Island now show the whole place, your plate and your bay, beside the time that is left.", "Skrin Kunci dan Dynamic Island kini menunjukkan tempat penuh, nombor plat dan petak anda, di sebelah masa yang tinggal.")),
         WhatsNew(symbol: "pin.fill", color: IslandPalette.berry, title: tr("快捷方式由你选", "Shortcuts of your own", "Pintasan pilihan anda"),
                  detail: tr("长按概览上的四个按钮，就能换成你常用的，例如停车、账单或油价补贴。在工具里长按任何一个，也能把它放到概览。前三个也在 MoneyTrack 的图标上：在主屏幕按住它就能看到。", "Hold one of the four tiles on the Overview to change it for what you use most, such as parking, bills or fuel. In Tools, hold any tile to put it on the Overview. The first three are on the MoneyTrack icon too: hold it on the Home Screen.", "Tekan lama salah satu daripada empat jubin di Ringkasan untuk menukarnya kepada yang paling kerap anda guna, seperti parkir, bil atau minyak. Dalam Alat, tekan lama mana-mana jubin untuk meletakkannya di Ringkasan. Tiga yang pertama juga ada pada ikon MoneyTrack: tekan lama ikon itu di Skrin Utama.")),
         WhatsNew(symbol: "doc.richtext.fill", color: IslandPalette.mint, title: tr("月报和扣税 PDF 更好看", "Reports worth sharing", "Laporan yang sedia dikongsi"),
                  detail: tr("月度回顾和扣税整理的 PDF 换了新样子：先看到总额，每个分类有自己的图标和进度条，每张收据一页。", "The PDFs of Monthly review and Tax relief have a new look: the total first, every category with its own tile and bar, and a page for each receipt.", "PDF Ulasan bulanan dan Pelepasan cukai ada rupa baharu: jumlah dahulu, setiap kategori dengan ikon dan barnya sendiri, dan satu halaman untuk setiap resit.")),
         WhatsNew(symbol: "square.grid.2x2.fill", color: IslandPalette.sky, title: tr("每一页都更清楚", "Every page, clearer", "Setiap halaman lebih jelas"),
                  detail: tr("一页能做的事排成一行图标，点一下就开始。点标题里的月份，就能跳到任何一个月。右上角的 + 在每个标签都是记一笔。", "What you can do on a page stands in one row of tiles, a tap each. Tap the month to go to any other month. And the + in the corner adds an entry on every tab.", "Apa yang boleh dibuat pada halaman tersusun dalam satu baris ikon, satu ketikan sahaja. Ketik bulan untuk pergi ke bulan lain. Dan + di penjuru menambah rekod pada setiap tab.")),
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
