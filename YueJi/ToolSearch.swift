import SwiftUI

/// The pages of Settings, as its list and the search on Tools both name them.
enum SettingsPage: String, CaseIterable, Identifiable {
    case appearance, notifications, automation, categories, rates, ai, backup, signing, about
    var id: String { rawValue }
    /// The AltStore page only where there is a signature that ends.
    static var shown: [SettingsPage] { allCases.filter { $0 != .signing || AppSigning.current != nil } }
    var title: String {
        switch self {
        case .appearance: return tr("外观与语言", "Appearance & language", "Paparan & bahasa")
        case .notifications: return tr("提醒与通知", "Reminders & notifications", "Peringatan & notifikasi")
        case .automation: return tr("自动记账", "Automatic recording", "Rekod automatik")
        case .categories: return tr("消费分类", "Spending categories", "Kategori belanja")
        case .rates: return tr("外币记账", "Foreign currency", "Mata wang asing")
        case .ai: return tr("AI 功能", "AI features", "Ciri AI")
        case .backup: return tr("备份与导出", "Backups & export", "Sandaran & eksport")
        case .signing: return tr("AltStore 刷新", "AltStore refresh", "Segar semula AltStore")
        case .about: return tr("关于月记", "About YueJi", "Tentang YueJi")
        }
    }
    var symbol: String {
        switch self {
        case .appearance: return "circle.lefthalf.filled"
        case .notifications: return "bell.fill"
        case .automation: return "bolt.fill"
        case .categories: return "square.grid.2x2.fill"
        case .rates: return "globe"
        case .ai: return "sparkles"
        case .backup: return "externaldrive.fill"
        case .signing: return "arrow.clockwise"
        case .about: return "info.circle.fill"
        }
    }
    var color: Color {
        switch self {
        case .appearance, .backup: return IslandPalette.lavender
        case .notifications: return IslandPalette.pumpkin
        case .automation: return IslandPalette.lagoon
        case .categories, .signing: return IslandPalette.sky
        case .rates: return IslandPalette.mint
        case .ai: return IslandPalette.leaf
        case .about: return IslandPalette.pebble
        }
    }
    /// Its name in every language, and what else someone may call it.
    var words: String {
        switch self {
        case .appearance: return "外观与语言 appearance language paparan bahasa dark mode light theme icon sound haptic animation festival 深色 浅色 主题 图标 声音 震动 动画 中文 english malay melayu gelap ikon bunyi"
        case .notifications: return "提醒与通知 reminders notifications peringatan notifikasi alert daily budget alert 每天 预算提醒 makluman harian"
        case .automation: return "自动记账 automatic recording rekod automatik shortcut shortcuts sms bank notice tng 快捷指令 银行通知 短信 pintasan notis"
        case .categories: return "消费分类 spending categories kategori belanja category icon colour color 分类 图标 颜色 warna"
        case .rates: return "外币记账 foreign currency mata wang asing exchange rate usd sgd 汇率 kadar tukaran"
        case .ai: return "ai 功能 ai features ciri ai apple intelligence gemini 人工智能 kecerdasan buatan"
        case .backup: return "备份与导出 backups export sandaran eksport restore csv file icloud save copy 恢复 还原 文件 pulih salinan"
        case .signing: return "altstore 刷新 refresh segar semula sign signature expire 7 days altserver sideload 签名 到期 过期 tamat"
        case .about: return "关于月记 about yueji tentang version what's new widget 版本 新功能 小组件 versi baharu"
        }
    }
}

extension ToolRoute {
    /// Its name in every language, and what else someone may call it.
    var words: String {
        switch self {
        case .receipt: return "拍收据 scan receipt imbas resit camera bill photo 小票 收据 扫描 kamera"
        case .screenshot: return "导入截图 import screenshot skrin photo picture transaction 截图 图片 gambar"
        case .reimbursements: return "报销 reimbursements claims tuntutan company work money back 公司 出差 syarikat"
        case .recurring: return "账单与订阅 bills subscriptions bil langganan monthly netflix spotify rent loan instalment 固定消费 订阅 房租 供款 分期 sewa ansuran"
        case .upcoming: return "即将扣款 upcoming bills bil akan datang calendar due 日历 到期 kalendar"
        case .prices: return "物价追踪 price tracker penjejak harga shopping list grocery cheaper supermarket 购物清单 超市 便宜 senarai beli murah"
        case .travel: return "旅行账本 travel books buku perjalanan trip holiday split 旅游 行程 percutian"
        case .parking: return "停车助手 parking parkir kereta timer car ticket 停车 计时 masa"
        case .carCosts: return "用车花费 car costs kos kereta petrol toll service 汽油 过路费 保养 tol servis"
        case .fuel: return "油价补贴 budi95 fuel minyak petrol ron95 subsidy subsidi litre 汽油 补贴"
        case .monthlyReview: return "月度回顾 monthly review ulasan bulanan report summary 报告 总结 laporan"
        case .yearReview: return "年度回顾 year in review ulasan tahunan annual story 今年 故事 tahun"
        case .chargeWatch: return "扣款检查 charge watch pemantauan caj fee interest double wrong 手续费 利息 多扣 yuran faedah"
        case .duplicates: return "重复账目 duplicates pendua twice same 两次 重复 sama"
        case .savings: return "储蓄目标 savings goals matlamat simpanan jar save target 存钱 储蓄罐 tabung"
        case .challenges: return "省钱挑战 challenges cabaran no spend save 挑战 jimat"
        case .debts: return "还债计划 debt payoff bayar hutang loan credit card 贷款 信用卡 pinjaman kad kredit"
        case .budgetSavings: return "预算结余 budget savings baki bajet leftover 剩余"
        case .health: return "财务健康 money health kesihatan kewangan score 分数 skor"
        case .netWorth: return "净资产 net worth nilai bersih asset liability fixed deposit insurance gold epf kwsp asb 资产 负债 定存 保险 黄金 公积金 aset liabiliti deposit tetap insurans emas"
        case .forecast: return "月底预测 month-end forecast ramalan bulan predict left cash 预测 剩多少"
        case .market: return "投资 investments pelaburan stock share dividend 股票 股息 saham dividen"
        case .taxRelief: return "扣税整理 tax relief pelepasan cukai lhdn income tax e-filing 报税 所得税"
        case .warranties: return "保修追踪 warranties waranti guarantee repair receipt 保修 保养 维修 jaminan baiki"
        case .bodyHealth: return "身体健康 body health kesihatan badan blood test doctor clinic check-up report pdf cholesterol sugar 验血 体检 医生 诊所 胆固醇 血糖 ujian darah doktor klinik pemeriksaan"
        }
    }
}

/// Finds a tool or a page of Settings by any of its names, in any of the three languages.
enum ToolSearch {
    /// Small letters without accents, so "Café" and "cafe" are one.
    static func plain(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
    }
    /// Every word typed has to begin a word of the entry; Chinese has no spaces, so there it may stand anywhere.
    static func matches(_ query: String, _ words: String) -> Bool {
        let wanted: [Substring] = plain(query).split(whereSeparator: { $0.isWhitespace || $0 == "&" })
        guard !wanted.isEmpty else { return false }
        let text: String = plain(words)
        let parts: [Substring] = text.split(whereSeparator: { $0.isWhitespace || $0 == "-" })
        return wanted.allSatisfy { word in
            let latin: Bool = word.unicodeScalars.allSatisfy { $0.value < 0x2E80 }
            return latin ? parts.contains { $0.hasPrefix(word) } || text.contains(" " + word) : text.contains(word)
        }
    }
    static func tools(_ query: String) -> [ToolRoute] { ToolRoute.allCases.filter { matches(query, $0.words) } }
    static func pages(_ query: String) -> [SettingsPage] { SettingsPage.shown.filter { matches(query, $0.words) } }
}

/// What the search on Tools found.
struct ToolSearchResults: View {
    let query: String
    let badges: [ToolRoute: String]
    let openTool: (ToolRoute) -> Void
    let openPage: (SettingsPage) -> Void
    var body: some View {
        let tools: [ToolRoute] = ToolSearch.tools(query)
        let pages: [SettingsPage] = ToolSearch.pages(query)
        if !tools.isEmpty {
            Section {
                ForEach(tools) { route in
                    row(title: route.title, symbol: route.symbol, color: route.color, value: badges[route]) { openTool(route) }
                        .accessibilityIdentifier("found." + route.rawValue)
                }
            } header: { DashboardSectionHeader(title: tr("工具", "Tools", "Alat")) }
        }
        if !pages.isEmpty {
            Section {
                ForEach(pages) { page in
                    row(title: page.title, symbol: page.symbol, color: page.color, value: nil) { openPage(page) }
                        .accessibilityIdentifier("found.settings." + page.rawValue)
                }
            } header: { DashboardSectionHeader(title: tr("设置", "Settings", "Tetapan")) }
        }
        if tools.isEmpty && pages.isEmpty {
            IslandEmptyState(title: tr("没有找到", "Nothing found", "Tiada ditemui"),
                             message: tr("换个词试试。账目请在账本里搜索。", "Try another word. Entries are searched in the Ledger.", "Cuba perkataan lain. Rekod dicari dalam Lejar."), mood: .worried)
                .listRowBackground(Color.clear)
        }
    }
    private func row(title: String, symbol: String, color: Color, value: String?, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                IslandRowLabel(title: title, symbol: symbol, color: color, value: value)
                RowChevron()
            }
            .rowInk()
        }
    }
}
