import SwiftUI
import UniformTypeIdentifiers
import UIKit

enum ShortcutSetupProvider: Equatable { case applePay, tng }

struct ShortcutSetupGuide: View {
    @Environment(\.locale) private var uiLocale
    let provider: ShortcutSetupProvider
    @EnvironmentObject private var model: LedgerModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @State private var step = 0
    @State private var gesturePhase = 0
    @State private var gestureStep = 0
    private var modern: Bool { ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 27 }
    private var title: String { provider == .applePay ? tr("Apple Pay 设置演示", "Apple Pay walkthrough", "Panduan Apple Pay") : tr("TNG 设置演示", "TNG walkthrough", "Panduan TNG") }
    private var selection: Binding<Int> { Binding(get: { step }, set: { step = $0 }) }
    private var unavailable: Bool { provider == .tng && !modern }
    private var chapter: GuideChapter? { GuideChapter.all.first { $0.id == (provider == .applePay ? "applePay" : "tng") } }
    private func action(for page: Int) -> GuideGesture? {
        guard let chapter else { return nil }
        return GuideGesture.actions(chapter: chapter, stage: page + 1).dropFirst(gestureStep).first
    }
    var body: some View {
        let _ = uiLocale.identifier
        Group {
            if unavailable {
                IslandEmptyState(title: tr("需要通知触发器", "Notification trigger required", "Pencetus notifikasi diperlukan"),
                                 message: tr("此演示使用 iOS 27 的通知自动化。当前系统没有这个入口时，可继续手动记账。", "This walkthrough uses iOS 27 notification automations. If your system does not have this trigger, use manual recording.", "Panduan ini menggunakan automasi notifikasi iOS 27. Jika pencetus tiada, guna rekod manual."),
                                 mood: .worried)
            } else {
                GeometryReader { geometry in
                    TabView(selection: selection) {
                        ForEach(0..<5) { index in
                            VStack(spacing: 18) {
                                    GuideScreenFrame(screen: provider == .applePay ? .applePay(index) : .tngSetup(index), action: index == step ? action(for: index) : nil, gesturePhase: index == step ? gesturePhase : 0)
                                        .frame(height: min(470, max(280, geometry.size.height * 0.65)))
                                    Text(provider == .applePay ? tr("启用 Apple Pay 自动记账", "Set up Apple Pay recording", "Sediakan rekod Apple Pay") : tr("启用 TNG 自动记账", "Set up TNG recording", "Sediakan rekod TNG"))
                                        .font(.title2.bold())
                                    Text(GuideCue.text(provider == .applePay ? .applePay(index) : .tngSetup(index)))
                                        .font(.headline).foregroundStyle(.secondary).lineLimit(3)
                                    Button(tr("打开快捷指令", "Open Shortcuts", "Buka Pintasan")) {
                                        if let url = URL(string: "shortcuts://") { openURL(url) }
                                    }.yuejiSecondaryButton().buttonBorderShape(.capsule)
                                }
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 26).padding(.vertical, 16)
                                .frame(maxWidth: .infinity)
                            .tag(index)
                        }
                    }
                    .tabViewStyle(.page(indexDisplayMode: .always))
                    .indexViewStyle(.page(backgroundDisplayMode: .always))
                }
            }
        }
        .background(IslandBackdrop())
        .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
        .task(id: "\(step)-\(scenePhase)") {
            gesturePhase = 0
            gestureStep = 0
            guard !model.isPreview, !unavailable, scenePhase == .active, step < 4, let chapter else { return }
            let actions = GuideGesture.actions(chapter: chapter, stage: step + 1)
            if actions.isEmpty {
                do { try await Task.sleep(for: .seconds(4.5)) } catch { return }
            } else {
                for index in actions.indices {
                    guard !Task.isCancelled else { return }
                    gestureStep = index
                    gesturePhase = 0
                    do { try await Task.sleep(for: .milliseconds(1200)) } catch { return }
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.65)) { gesturePhase = 1 }
                    do { try await Task.sleep(for: .milliseconds(720)) } catch { return }
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.28)) { gesturePhase = 2 }
                    do { try await Task.sleep(for: .milliseconds(480)) } catch { return }
                }
            }
            guard !Task.isCancelled else { return }
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.42)) { step += 1 }
        }
    }


}

private enum GuideScreen: Hashable {
    case overview, receiptEntry, tools, newExpense, foreignExpense, ledger, filter, expenseDetail, editExpense, refund, receipt(Int), splitEditor
    case friends, friendSummary, friendDetail, repayment, repaymentDone, history, friendSpending, statement, trip
    case recurring, recurringEditor, upcoming, comparison, duplicates
    case automation, applePay(Int), tng, tngPayment, tngIncoming, tngSetup(Int), logs
    case settings, appearance, notifications, categoriesMenu, categories, categoryEditor, rules, rates
    case backups, csv, restore, about
    case savedExpense, filteredLedger
}

private struct GuideChapter: Identifiable {
    let id: String
    let title: String
    let path: String
    let detail: String
    let screens: [GuideScreen]
    static var all: [GuideChapter] {
        [
            .init(id: "expense", title: tr("记一笔", "Add an expense", "Tambah belanja"), path: "", detail: tr("点“记一笔”，填写金额、商家和日期。", "Tap Add expense, then enter an amount, merchant and date.", "Ketik Tambah belanja, isi amaun, peniaga dan tarikh."), screens: [.overview, .newExpense, .savedExpense]),
            .init(id: "ledger", title: tr("看账本", "Find an entry", "Cari rekod"), path: "", detail: tr("到账本查找记录，再按需要筛选。", "Find entries in Ledger and narrow them down with filters.", "Cari rekod dalam Lejar dan tapis jika perlu."), screens: [.ledger, .filter, .filteredLedger]),
            .init(id: "receipt", title: tr("扫描收据", "Scan a receipt", "Imbas resit"), path: "", detail: tr("选照片后核对金额和日期，再按项目分给每个人。画面使用示例收据数据。", "Choose a photo, check the amounts and date, then assign each item. This demonstration uses sample data.", "Pilih foto, semak amaun dan tarikh, lalu bahagi item. Demonstrasi menggunakan data contoh."), screens: [.receiptEntry, .receipt(0), .receipt(1), .receipt(2), .receipt(3), .receipt(4)]),
            .init(id: "split", title: tr("分账与往来", "Split with friends", "Bahagi bersama rakan"), path: "", detail: tr("从账本打开一笔消费，再按各自份额分账。", "Open an entry in Ledger and assign each friend's share.", "Buka rekod dalam Lejar dan tetapkan bahagian setiap rakan."), screens: [.ledger, .expenseDetail, .editExpense, .splitEditor, .friends]),
            .init(id: "repayment", title: tr("对方还款", "Record a repayment", "Rekod bayaran rakan"), path: "", detail: tr("打开朋友的欠款，按实际收到的金额记录还款。", "Open a friend's balance and record the amount received.", "Buka baki rakan dan rekod amaun yang diterima."), screens: [.friends, .friendDetail, .repaymentDone]),
            .init(id: "remind", title: tr("提醒朋友还款", "Remind a friend", "Ingatkan rakan"), path: "", detail: tr("在“分账”向左滑动朋友，或打开朋友的欠款，就能发送列出每一笔的提醒、显示你的 DuitNow 收款码，或让 YueJi 3 天后提醒你跟进。先用顶部的二维码按钮保存你的收款码。等了两周以上的欠款会标出来，最近的聚餐也会问你要不要分账。", "On Friends, swipe left on a friend or open their balance to send a reminder that lists each amount, show your DuitNow QR, or have YueJi remind you to follow up in 3 days. Save your QR first with the QR button at the top. Balances waiting over two weeks are marked, and recent meals ask whether to split them.", "Di Rakan, leret ke kiri pada rakan atau buka baki mereka untuk hantar peringatan yang menyenaraikan setiap amaun, tunjuk QR DuitNow anda, atau minta YueJi ingatkan anda untuk susul dalam 3 hari. Simpan QR anda dahulu dengan butang QR di atas. Baki yang menunggu lebih dua minggu ditanda, dan makan bersama terkini akan bertanya sama ada mahu dibahagi."), screens: [.friends, .friendDetail]),
            .init(id: "recurring", title: tr("账单与订阅", "Bills & subscriptions", "Bil & langganan"), path: "", detail: tr("新增计划，设置金额、周期和开始日期。", "Add a schedule with its amount, frequency and start date.", "Tambah jadual bersama amaun, kekerapan dan tarikh mula."), screens: [.recurring, .recurringEditor, .recurring]),
            .init(id: "tools", title: tr("工具", "Explore Tools", "Terokai alat"), path: "", detail: tr("打开“工具”标签，所有工具按记账、用车、回顾、目标、财务、税务与凭证分组；上方方块显示财务健康、无消费天数、BUDI95 剩余和本月用车。需要处理的事会出现在概览的“需要留意”。", "Open the Tools tab. Every tool is grouped as Spending, Car, Review, Goals, Money, and Tax & records, and the tiles show money health, your no-spend streak, BUDI95 litres left and this month's car costs. Anything to act on appears in Needs attention on the Overview.", "Buka tab Alat. Semua alat dikumpul sebagai Perbelanjaan, Kereta, Semak, Matlamat, Kewangan, dan Cukai & rekod; jubin menunjukkan kesihatan kewangan, rentetan tanpa belanja, baki BUDI95 dan kos kereta bulan ini. Perkara yang perlu diuruskan muncul dalam Perlu perhatian di Ringkasan."), screens: [.overview, .tools]),
            .init(id: "widget", title: tr("添加小组件", "Add the widget", "Tambah widget"), path: "", detail: tr("长按主屏幕，点“＋”，选择月记，就能看到今天还可花多少；在控制中心或操作按钮加入“记一笔”，一按就记账。", "Long-press the Home Screen, tap +, then choose YueJi to see what's left to spend today. Add \"Add expense\" to Control Center or the Action button to record in one press.", "Tekan lama Skrin Utama, ketik +, kemudian pilih YueJi untuk melihat baki belanja hari ini. Tambah \"Tambah belanja\" ke Pusat Kawalan atau butang Tindakan untuk merekod dengan satu tekanan."), screens: [.overview]),
            .init(id: "applePay", title: tr("Apple Pay 自动记账", "Apple Pay automation", "Automasi Apple Pay"), path: "", detail: tr("在快捷指令选交易触发器，接入月记动作，并核对运行结果。系统画面为设置示意。", "Choose a transaction trigger in Shortcuts, connect YueJi's action and check the result. The system setup is illustrated.", "Pilih pencetus transaksi dalam Pintasan, sambung tindakan YueJi dan semak hasil. Tetapan sistem ialah ilustrasi."), screens: [.automation, .applePay(0), .applePay(1), .applePay(2), .applePay(3), .applePay(4)]),
            .init(id: "tng", title: tr("TNG 自动记账", "TNG automation", "Automasi TNG"), path: "", detail: tr("在快捷指令选通知触发器，接入月记动作；收到款项记为＋并由你确认。系统画面为设置示意。", "Choose a notification trigger and YueJi's action; incoming money appears as + for your review. The system setup is illustrated.", "Pilih pencetus notifikasi dan tindakan YueJi; wang masuk bertanda + untuk disemak. Tetapan sistem ialah ilustrasi."), screens: [.automation, .tngSetup(0), .tngSetup(1), .tngSetup(2), .tngSetup(3), .tngSetup(4), .tng, .tngIncoming]),
            .init(id: "settings", title: tr("外观与语言", "Appearance and language", "Paparan dan bahasa"), path: "", detail: tr("在设置中选择语言和外观。", "Choose a language and appearance in Settings.", "Pilih bahasa dan paparan dalam Tetapan."), screens: [.settings, .appearance]),
            .init(id: "backup", title: tr("备份账本", "Back up your ledger", "Sandarkan lejar"), path: "", detail: tr("从设置打开备份与导出，先保存一份完整备份。", "Open Backups & export in Settings to save a full backup.", "Buka Sandaran & eksport dalam Tetapan untuk menyimpan sandaran penuh."), screens: [.settings, .backups])
        ]
    }
}

enum GuideSample {
    static func ledger() -> Ledger {
        let date = Calendar.current.startOfDay(for: Date())
        let lunch = Expense(id: "guide-lunch", merchant: "Lunch Cafe", cents: 4664, date: date, category: "餐饮", shares: [Share(id: "guide-amy", name: "Amy", cents: 1749)])
        var ledger = Ledger(expenses: [lunch, Expense(id: "guide-shop", merchant: "Shopee", cents: 5667, date: date, category: "购物")])
        ledger.budgets[monthKey(date)] = 100000
        ledger.recurring = [RecurringExpense(id: "guide-recurring", name: "Internet", minor: 9900, start: date)]
        ledger.merchantCategories = ["lunch cafe": "餐饮"]
        ledger.rates["USD"] = RateQuote(value: 4.2, date: date, source: "Demo")
        ledger.tngNotices = [TNGNotice(id: "guide-incoming", body: "RM 10.00 received from Amy for Me.", title: "Ka-ching! Incoming Money.", date: date, usesReceivedDate: false, kind: "incoming", status: "pending", cents: 1000, party: "Amy", recipient: "Me")]
        ledger.tngNotices.append(TNGNotice(id: "guide-payment", body: "Payment of RM 18.00 to Lunch Cafe", title: "Payment", date: date, usesReceivedDate: false, kind: "payment", status: "pending", cents: 1800, party: "Lunch Cafe"))
        ledger.tripDefaults = TripDefaults(consumption: "6.5", price: "2.00", companions: ["Amy"], includeDriver: true)
        return ledger
    }
}

#if DEBUG
/// Realistic data for the screen tour in UI tests (launch argument -screenshotSample YES), so each screen can be
/// checked by eye. Never saved: the model treats it as a preview. Not part of release builds.
enum ScreenshotSample {
    static var enabled: Bool { UserDefaults.standard.bool(forKey: "screenshotSample") }
    private static func grocery(_ id: String, _ shop: String, _ date: Date, _ lines: [(String, Int)]) -> Expense {
        var items: [ExpenseItem] = []
        var total: Int = 0
        for (index, line) in lines.enumerated() {
            items.append(ExpenseItem(id: id + "-" + String(index), name: line.0, cents: line.1, category: "购物"))
            total += line.1
        }
        var entry = Expense(id: id, merchant: shop, cents: total, date: date, category: "购物")
        entry.items = items
        return entry
    }
    static func ledger() -> Ledger {
        let calendar = Calendar.current
        let today: Date = calendar.startOfDay(for: Date())
        func day(_ back: Int) -> Date { calendar.date(byAdding: .day, value: -back, to: today) ?? today }
        var expenses: [Expense] = []
        expenses.append(grocery("tour-s1", "Lotus's Kepong", day(40), [("Gardenia Bread 400g", 420), ("Eggs 10s", 1290), ("Milo 1kg", 2190), ("Beras Jasmine 5kg", 2690)]))
        expenses.append(grocery("tour-s2", "AEON Big Mid Valley", day(25), [("Gardenia Bread 400g", 450), ("Eggs 10s", 1250), ("Dettol Soap 3s", 990)]))
        expenses.append(grocery("tour-s3", "Mydin Subang", day(10), [("Gardenia Bread 400g", 440), ("Milo 1kg", 2290), ("Beras Jasmine 5kg", 2590), ("Eggs 10s", 1350)]))
        expenses.append(grocery("tour-s4", "Lotus's Kepong", day(2), [("Gardenia Bread 400g", 460), ("Dettol Soap 3s", 1050)]))
        expenses.append(Expense(id: "tour-e1", merchant: "Restoran Ali Maju", cents: 1250, date: day(0), category: "餐饮"))
        expenses.append(Expense(id: "tour-e2", merchant: "Petronas", cents: 6000, date: day(3), category: "交通"))
        expenses.append(Expense(id: "tour-e3", merchant: "Grab", cents: 1800, date: day(5), category: "交通"))
        expenses.append(Expense(id: "tour-e4", merchant: "Starbucks Mid Valley", cents: 1690, date: day(6), category: "餐饮"))
        expenses.append(Expense(id: "tour-e5", merchant: "Tenaga Nasional", cents: 13240, date: day(12), category: "账单"))
        expenses.append(Expense(id: "tour-e6", merchant: "Shopee", cents: 8990, date: day(18), category: "购物"))
        expenses.append(Expense(id: "tour-e7", merchant: "GSC Mid Valley", cents: 3600, date: day(33), category: "娱乐"))
        // Ben has paid his share back; Amy still owes hers.
        expenses.append(Expense(id: "tour-e8", merchant: "Sushi King", cents: 9600, date: day(8), category: "餐饮",
                                shares: [Share(id: "tour-amy", name: "Amy", cents: 3200),
                                         Share(id: "tour-ben", name: "Ben", cents: 3200, repayments: [Repayment(id: "tour-ben-paid", cents: 3200, date: day(6))])]))
        var ledger = Ledger(expenses: expenses)
        ledger.budgets[monthKey(today)] = 150_000
        ledger.recurring = [RecurringExpense(id: "tour-r1", name: "Unifi", minor: 12_900, start: day(50)),
                            RecurringExpense(id: "tour-r2", name: "Netflix", minor: 5_500, start: day(70))]
        ledger.savingsGoals = [SavingsGoal(name: "Japan trip", target: 600_000, entries: [SavingsEntry(cents: 180_000)])]
        try? ledger.addShoppingItem("Eggs")
        try? ledger.addShoppingItem("Milo")
        try? ledger.addShoppingItem("Sabun")
        // Accounts, income, a top-up and a payment waiting for review, so Accounts and the review inbox have
        // something to show; card and wallet spending is split between the two accounts.
        ledger.bankAccounts = [BankAccount(id: "tour-maybank", name: "Maybank Savings", openingCents: 325_000, openingDate: day(60), institution: "Maybank"),
                               BankAccount(id: "tour-tng", name: "TNG eWallet", openingCents: 12_000, openingDate: day(60), institution: "TNG")]
        let wallet: Set<String> = ["tour-e1", "tour-e3", "tour-e4"]
        for index in ledger.expenses.indices {
            ledger.expenses[index].bankAccountID = wallet.contains(ledger.expenses[index].id) ? "tour-tng" : "tour-maybank"
        }
        ledger.incomes = [IncomeEntry(bankAccountID: "tour-maybank", id: "tour-salary", source: "Acme Sdn Bhd", cents: 480_000, date: day(20))]
        ledger.bankTransfers = [BankTransfer(id: "tour-topup", fromAccountID: "tour-maybank", toAccountID: "tour-tng", cents: 10_000, date: day(15))]
        ledger.tngNotices = [TNGNotice(bankAccountID: "tour-tng", id: "tour-n1", body: "RM 32.00 received from Amy for Sushi King.",
                                       title: "Ka-ching! Incoming Money.", date: day(1), usesReceivedDate: false,
                                       kind: "incoming", status: "pending", cents: 3200, party: "Amy")]
        // Money tools: one warranty ending soon, an investment and a car loan, and a tax relief claim.
        let soon: Date = calendar.date(byAdding: .day, value: 35, to: today) ?? today
        let later: Date = calendar.date(byAdding: .year, value: 2, to: day(120)) ?? today
        ledger.warranties = [WarrantyRecord(id: "tour-w1", item: "Dyson V8 vacuum", merchant: "Harvey Norman", purchasedAt: day(330), expiresAt: soon),
                             WarrantyRecord(id: "tour-w2", item: "Samsung 55-inch TV", merchant: "Senheng", purchasedAt: day(120), expiresAt: later)]
        ledger.netWorthItems = [NetWorthItem(id: "tour-asb", name: "ASB", group: .investment, cents: 1_200_000),
                                NetWorthItem(id: "tour-car", name: "Car loan", group: .loan, cents: 3_800_000, ratePercent: 3.2, monthlyCents: 75_000)]
        let year: Int = calendar.component(.year, from: today)
        ledger.taxReliefClaims = [TaxReliefClaim(id: "tour-t1", year: year, category: "lifestyle", cents: 8990, date: day(18), title: "Shopee", expenseID: "tour-e6")]
        return ledger
    }
}
#endif

struct UsageGuideView: View {
    @Environment(\.locale) private var uiLocale
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var page = 0
    @State private var stage = 0
    @State private var gesturePhase = 0
    @State private var gestureStep = 0
    private var chapters: [GuideChapter] { GuideChapter.all }
    private var selection: Binding<Int> {
        Binding(get: { page }, set: { next in page = next; stage = 0 })
    }
    private func stepLabel(index: Int, count: Int) -> String {
        let current = index == page ? stage : 0
        let label = current == 0 ? tr("从这里开始", "Start here", "Mula di sini") : (current == count - 1 ? tr("查看结果", "See the result", "Lihat hasil") : tr("跟着操作", "Follow the action", "Ikut langkah"))
        return "\(current + 1) / \(count) · " + label
    }
    var body: some View {
        let _ = uiLocale.identifier
        NavigationStack {
            GeometryReader { geometry in
                TabView(selection: selection) {
                    ForEach(Array(chapters.enumerated()), id: \.element.id) { index, chapter in
                        VStack(spacing: 22) {
                                if abs(index - page) <= 1 {
                                    GuideScreenFrame(screen: chapter.screens[min(index == page ? stage : 0, chapter.screens.count - 1)], action: index == page ? GuideGesture.actions(chapter: chapter, stage: stage).dropFirst(gestureStep).first : nil, gesturePhase: index == page ? gesturePhase : 0)
                                        .frame(height: min(480, max(280, geometry.size.height * 0.65)))
                                } else {
                                    Color.clear.frame(height: min(480, max(280, geometry.size.height * 0.65)))
                                }
                                VStack(spacing: 10) {
                                    Text(chapter.title).font(.title2.bold())
                                    Text(stepLabel(index: index, count: chapter.screens.count))
                                        .font(.caption).foregroundStyle(.secondary)
                                    Text(GuideCue.text(chapter.screens[min(index == page ? stage : 0, chapter.screens.count - 1)])).font(.headline).foregroundStyle(.secondary)
                                }
                                .multilineTextAlignment(.center)
                                .fixedSize(horizontal: false, vertical: true)
                                .accessibilityElement(children: .combine)
                            }
                            .padding(.horizontal, 28).padding(.top, 12).padding(.bottom, 52)
                            .frame(maxWidth: 560).frame(maxWidth: .infinity)
                            .tag(index)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .always))
                .indexViewStyle(.page(backgroundDisplayMode: .always))
            }
            .background(IslandBackdrop())
            .navigationTitle(tr("认识月记", "Meet YueJi", "Kenali YueJi")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }
                        .accessibilityLabel(tr("关闭指南", "Close guide", "Tutup panduan"))
                }

            }
            .task(id: "\(page)-\(stage)-\(scenePhase)") {
                gesturePhase = 0
                gestureStep = 0
                guard scenePhase == .active, stage + 1 < chapters[page].screens.count else { return }
                let actions = GuideGesture.actions(chapter: chapters[page], stage: stage)
                if actions.isEmpty {
                    do { try await Task.sleep(for: .seconds(4.5)) } catch { return }
                } else {
                    for index in actions.indices {
                        guard !Task.isCancelled else { return }
                        gestureStep = index
                        gesturePhase = 0
                        do { try await Task.sleep(for: .milliseconds(1200)) } catch { return }
                        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.65)) { gesturePhase = 1 }
                        do { try await Task.sleep(for: .milliseconds(720)) } catch { return }
                        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.28)) { gesturePhase = 2 }
                        do { try await Task.sleep(for: .milliseconds(480)) } catch { return }
                    }
                }
                guard !Task.isCancelled else { return }
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.42)) {
                    stage += 1
                }
            }
        }
    }
}

// Preview markers measure the very same controls rendered by the app. The hand
// follows their layout, including localized text and Dynamic Type sizes.
struct GuideTargetKey: PreferenceKey {
    static var defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

extension View {
    func guideTarget(_ key: String) -> some View {
        background(GeometryReader { proxy in
            Color.clear.preference(key: GuideTargetKey.self, value: [key: proxy.frame(in: .named("guidePreview"))])
        })
    }
}

private struct GuideGesture {
    let targetID: String
    let position: CGFloat
    let swipe: Bool
    static func actions(chapter: GuideChapter, stage: Int) -> [GuideGesture] {
        let target: String
        switch (chapter.id, stage) {
        case ("expense", 0): target = "dashboard.add"
        case ("ledger", 0): target = "ledger.filter"
        case ("receipt", 0): target = "dashboard.receipt"
        case ("receipt", 1): target = "receipt.photo"
        case ("split", 0): target = "ledger.expense"
        case ("split", 1): target = "detail.edit"
        case ("split", 2): target = "expense.split"
        case ("repayment", 0): target = "friends.person"
        case ("repayment", 1): target = "friend.repay"
        case ("remind", 0): target = "friends.person"
        case ("remind", 1): target = "friend.remind"
        case ("recurring", 0): target = "recurring.add"
        case ("applePay", 0): target = "automation.apple"
        case ("tng", 0): target = "automation.tng"
        case ("tng", 6): target = "tng.incoming"
        case ("settings", 0): target = "settings.appearance"
        case ("backup", 0): target = "settings.backup"
        default: return [] // Reading and reviewing are not tap actions.
        }
        return [GuideGesture(targetID: target, position: 0.5, swipe: false)]
    }
}

private enum GuideCue {
    static func text(_ screen: GuideScreen) -> String {
        switch screen {
        case .overview: return tr("点“记一笔”，开始记录消费。", "Tap Add expense to start an entry.", "Ketik Tambah belanja untuk bermula.")
        case .newExpense: return tr("填写商家、金额和日期，这就是一笔消费。", "Enter the merchant, amount and date for this expense.", "Isi peniaga, amaun dan tarikh belanja.")
        case .ledger: return tr("在账本找到记录，可打开查看或筛选。", "Find an entry in Ledger to review or filter.", "Cari rekod dalam Lejar untuk semak atau tapis.")
        case .filter: return tr("用金额范围和分账状态缩小查找范围。", "Narrow the results by amount and split status.", "Tapis hasil mengikut amaun dan status pembahagian.")
        case .receiptEntry: return tr("在概览的“更多工具”打开“收据分账”。", "Open Receipt split in Overview’s More tools.", "Buka Bahagi resit dalam Alat lain di Ringkasan.")
        case .receipt(0): return tr("选择一张完整的收据照片。", "Choose a photo of the full receipt.", "Pilih foto resit yang lengkap.")
        case .receipt(1): return tr("先核对日期、税费和实付总额。", "Check the date, charges and paid total first.", "Semak tarikh, caj dan jumlah akhir dahulu.")
        case .receipt(2): return tr("添加参与分账的人，选择按项目分账。", "Add the people sharing the cost and split by items.", "Tambah peserta dan bahagi kos mengikut item.")
        case .receipt(3): return tr("为每个项目选择承担费用的人，共享项目可选多人。", "Choose who pays for each item; shared items can have several people.", "Pilih pembayar setiap item; item bersama boleh dikongsi beberapa orang.")
        case .receipt(4): return tr("这里显示每人应付，税费已计入。", "Each person's total includes their share of charges.", "Jumlah setiap orang termasuk bahagian cajnya.")
        case .expenseDetail: return tr("先查看账目详情，再点“编辑”。", "Review the entry, then tap Edit.", "Semak rekod, kemudian ketik Edit.")
        case .editExpense: return tr("开启这笔消费的“分账与往来”。", "Enable splitting for this expense.", "Aktifkan pembahagian untuk belanja ini.")
        case .splitEditor: return tr("填好朋友份额，剩下的就是你的消费。", "Set each friend's share; the remainder is yours.", "Tetapkan bahagian rakan; bakinya milik anda.")
        case .friends: return tr("点朋友，查看他还欠多少。", "Tap a friend to see their outstanding balance.", "Ketik rakan untuk melihat baki hutangnya.")
        case .friendDetail: return tr("收到 RM 10 后，记录这次收款。", "After receiving RM 10, record the repayment.", "Selepas menerima RM 10, rekod bayaran itu.")
        case .repaymentDone: return tr("已收 RM 10，Amy 剩余欠款为 RM 7.49。", "RM 10 received. Amy now owes RM 7.49.", "RM 10 diterima. Amy masih berhutang RM 7.49.")
        case .recurring: return tr("新增一项固定消费。", "Add a recurring expense.", "Tambah belanja berulang.")
        case .recurringEditor: return tr("设置金额、周期和开始日期。", "Set its amount, frequency and start date.", "Tetapkan amaun, kekerapan dan tarikh mula.")
        case .applePay(let step): return shortcut(step, tng: false)
        case .tngSetup(let step): return shortcut(step, tng: true)
        case .automation: return tr("选择你要设置的自动记账方式。", "Choose the recording method to set up.", "Pilih cara rekod yang ingin disediakan.")
        case .tng: return tr("点开待确认的收款通知。", "Open the incoming payment for review.", "Buka wang masuk untuk semakan.")
        case .tngIncoming: return tr("收到的钱显示＋，再确认这笔钱的用途。", "Incoming money shows +. Confirm what it is for.", "Wang masuk bertanda +. Sahkan tujuannya.")
        case .settings: return tr("从设置打开你需要的选项。", "Open the option you need in Settings.", "Buka pilihan yang diperlukan dalam Tetapan.")
        case .appearance: return tr("在这里选择语言与浅色、深色外观。", "Choose your language and light or dark appearance.", "Pilih bahasa serta paparan cerah atau gelap.")
        case .savedExpense: return tr("保存后，新消费会出现在账本。", "After saving, the new expense appears in your ledger.", "Selepas disimpan, belanja baharu muncul dalam lejar.")
        case .filteredLedger: return tr("应用筛选后，只显示符合条件的记录。", "After applying filters, only matching entries appear.", "Selepas menapis, hanya rekod sepadan dipaparkan.")
        case .backups: return tr("完整备份用于恢复，CSV 用于查看账单。", "Use a full backup to restore; CSV to view statements.", "Sandaran penuh untuk pemulihan; CSV untuk penyata.")
        default: return tr("查看结果，再左右滑动浏览其他主题。", "Review the result, then swipe to another topic.", "Semak hasil, kemudian leret ke topik lain.")
        }
    }
    private static func shortcut(_ step: Int, tng: Bool) -> String {
        switch step {
        case 0: return tr("第一步：在快捷指令添加月记动作。", "1. Add YueJi's action in Shortcuts.", "1. Tambah tindakan YueJi dalam Pintasan.")
        case 1: return tng ? tr("第二步：选通知触发器，来源设为 TNG。", "2. Choose a notification trigger from TNG.", "2. Pilih pencetus notifikasi daripada TNG.") : tr("第二步：选交易触发器和付款卡片。", "2. Choose a transaction trigger and your card.", "2. Pilih pencetus transaksi dan kad anda.")
        case 2: return tng ? tr("第三步：正文接 Body，标题接 Title。", "3. Connect Body and Title.", "3. Sambungkan Body dan Title.") : tr("第三步：连接金额和商户；时间默认取自动化接收时刻。", "3. Connect amount and merchant; time defaults to automation receipt.", "3. Sambung amaun dan peniaga; masa lalai ialah masa automasi diterima.")
        case 3: return tr("第四步：按系统选项允许自动运行。", "4. Enable automatic runs using the system options.", "4. Benarkan jalan automatik mengikut pilihan sistem.")
        default: return tr("最后：回月记核对运行结果。演示不会替你启用。", "Finally, check YueJi's activity log. This demo does not enable it.", "Akhir sekali, semak log YueJi. Demo ini tidak mengaktifkannya.")
        }
    }
}

private struct GuideTouchIndicator: View {
    @Environment(\.locale) private var uiLocale
    let phase: Int
    let action: GuideGesture
    let measured: CGRect
    private var destination: CGPoint {
        CGPoint(x: measured.midX, y: measured.minY + measured.height * action.position)
    }
    var body: some View {
        let _ = uiLocale.identifier
        ZStack {
            if phase == 2 && !action.swipe {
                Circle().stroke(.blue.opacity(0.55), lineWidth: 2)
                    .frame(width: 62, height: 62)
                    .transition(.scale.combined(with: .opacity))
            }
            Circle().fill(.white.opacity(0.70))
                .frame(width: 44, height: 44)
                .overlay(Circle().strokeBorder(.gray.opacity(0.32), lineWidth: 1))
                .shadow(color: .black.opacity(0.14), radius: 9, y: 3)
                .scaleEffect(phase == 2 && !action.swipe ? 0.78 : 1)
        }
        .position(phase == 1 ? (action.swipe ? CGPoint(x: destination.x, y: destination.y + 120) : CGPoint(x: destination.x + 70, y: destination.y + 95)) : destination)
        .accessibilityHidden(true)
    }
}

private struct GuideScreenFrame: View {
    @Environment(\.locale) private var uiLocale
    let screen: GuideScreen
    let action: GuideGesture?
    let gesturePhase: Int
    @State private var measuredTargets: [String: CGRect] = [:]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        let _ = uiLocale.identifier
        GeometryReader { geometry in
            let scale = min(geometry.size.width / 410, geometry.size.height / 820)
            VStack(spacing: 0) {
                HStack {
                    Text("9:41").font(.system(size: 14, weight: .semibold))
                    Spacer()
                    Capsule().fill(.primary).frame(width: 88, height: 24)
                    Spacer()
                    Image(systemName: "wifi")
                    Image(systemName: "battery.100percent")
                }.padding(.horizontal, 25).frame(height: 38)
                ZStack {
                    GuideDemoScene(screen: screen)
                        .id(screen)
                        .transition(reduceMotion ? .identity : .asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .move(edge: .leading).combined(with: .opacity)))
                    if let action, gesturePhase > 0, let measured = measuredTargets[action.targetID], measured.height > 0 {
                        GuideTouchIndicator(phase: gesturePhase, action: action, measured: measured)
                            .transition(reduceMotion ? .identity : .opacity.combined(with: .scale(scale: 0.7)))
                    }
                }.frame(width: 390, height: 740).clipped()
                    .coordinateSpace(name: "guidePreview")
                    .onPreferenceChange(GuideTargetKey.self) { measuredTargets = $0 }
                Capsule().fill(.primary).frame(width: 125, height: 5)
                    .frame(height: 22)
            }
            .frame(width: 390, height: 800)
            .background(IslandTheme.paper)
            .clipShape(RoundedRectangle(cornerRadius: 42))
            .overlay(RoundedRectangle(cornerRadius: 42).strokeBorder(Color.primary.opacity(0.85), lineWidth: 5))
            .padding(10)
            .scaleEffect(scale)
            .frame(width: geometry.size.width, height: geometry.size.height)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}

// A read-only Tips scene. It borrows the app's labels and workflow, while keeping
// editor toolbars, sheets, keyboards and system menus out of the demonstration.
private struct GuideDemoScene: View {
    @Environment(\.locale) private var uiLocale
    let screen: GuideScreen
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var title: String {
        switch screen {
        case .overview: return tr("概览", "Overview", "Ringkasan")
        case .receiptEntry: return tr("更多工具", "More tools", "Alat lain")
        case .expenseDetail: return tr("账目详情", "Entry details", "Butiran rekod")
        case .newExpense, .editExpense, .splitEditor: return tr("记账 / 分账", "Expense / split", "Belanja / pembahagian")
        case .ledger, .savedExpense, .filteredLedger: return tr("账本", "Ledger", "Lejar")
        case .filter: return tr("筛选", "Filters", "Penapis")
        case .receipt(_): return tr("收据分账", "Receipt split", "Bahagi resit")
        case .friends: return tr("分账与往来", "Shared expenses", "Belanja dikongsi")
        case .friendDetail, .repayment, .repaymentDone: return tr("欠款明细", "Balance details", "Butiran baki")
        case .recurring, .recurringEditor: return tr("账单与订阅", "Bills & subscriptions", "Bil & langganan")
        case .automation: return tr("自动记账", "Automatic recording", "Rekod automatik")
        case .applePay(_), .tngSetup(_): return tr("快捷指令 · 设置示意", "Shortcuts · illustration", "Pintasan · ilustrasi")
        case .tng, .tngIncoming: return tr("TNG 通知记录", "TNG inbox", "Peti TNG")
        case .settings: return tr("设置", "Settings", "Tetapan")
        case .appearance: return tr("外观与语言", "Appearance & language", "Paparan & bahasa")
        case .backups: return tr("备份与导出", "Backups & export", "Sandaran & eksport")
        default: return tr("月记", "YueJi", "YueJi")
        }
    }
    private var tab: Int? {
        switch screen {
        case .overview: return 0
        case .ledger, .savedExpense, .filteredLedger: return 1
        case .recurring: return 2
        case .friends: return 3
        case .settings: return 4
        default: return nil
        }
    }
    var body: some View {
        let _ = uiLocale.identifier
        VStack(spacing: 0) {
            HStack {
                if tab == nil { Image(systemName: "chevron.left").frame(width: 42, alignment: .leading) }
                Spacer(minLength: 0)
                Text(title).font(.system(size: 17, weight: .semibold)).lineLimit(1)
                Spacer(minLength: 0)
                if tab == nil { Color.clear.frame(width: 42) }
            }
            .padding(.horizontal, 18).frame(height: 52)
            .background(IslandTheme.paper)
            ScrollViewReader { reader in
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) { content }
                        .padding(.horizontal, 20).padding(.vertical, 18)
                }
                .scrollIndicators(.hidden)
                .task(id: screen) {
                    if screen == .receiptEntry {
                        do { try await Task.sleep(for: .milliseconds(360)) } catch { return }
                        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.8)) {
                            reader.scrollTo("demo.receipt", anchor: .center)
                        }
                    } else if screen == .receipt(3) {
                        do { try await Task.sleep(for: .seconds(3)) } catch { return }
                        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.7)) {
                            reader.scrollTo("demo.items", anchor: .center)
                        }
                    }
                }
            }
            if let tab { tabs(selected: tab) }
        }
        .frame(width: 390, height: 740)
        .background(IslandTheme.paper)
    }

    private func heading(_ text: String) -> some View {
        Text(text).font(.system(size: 28, weight: .bold)).frame(maxWidth: .infinity, alignment: .leading)
    }
    private func section<Content: View>(_ title: String? = nil, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if let title { Text(title).font(.footnote.weight(.semibold)).foregroundStyle(.secondary).padding(.leading, 4) }
            VStack(spacing: 0) { content() }
                .yuejiTile()
        }
    }
    private func row(_ name: String, _ value: String = "", icon: String = "", target: String? = nil, tint: Color = IslandTheme.accent) -> some View {
        HStack(spacing: 12) {
            if !icon.isEmpty {
                Image(systemName: icon).font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(tint).frame(width: 26)
            }
            Text(name).lineLimit(2)
            Spacer(minLength: 10)
            if !value.isEmpty { Text(value).foregroundStyle(.secondary).lineLimit(2).multilineTextAlignment(.trailing) }
        }
        .font(.system(size: 20))
        .padding(.horizontal, 15).frame(minHeight: 53)
        .guideTarget(target ?? "demo.decorative")
    }
    private func divider() -> some View { Divider().padding(.leading, 16) }
    private func tabs(selected: Int) -> some View {
        HStack {
            ForEach(0..<5) { index in
                let icons = ["chart.pie.fill", "list.bullet.rectangle.fill", "square.grid.2x2.fill", "building.columns.fill", "person.2.fill"]
                let labels = [tr("概览", "Overview", "Ringkasan"), tr("账本", "Ledger", "Lejar"), tr("工具", "Tools", "Alat"), tr("账户", "Accounts", "Akaun"), tr("分账", "Friends", "Rakan")]
                VStack(spacing: 4) {
                    Image(systemName: icons[index]).font(.system(size: 19))
                    Text(labels[index]).font(.system(size: 10))
                }
                .foregroundStyle(selected == index ? IslandTheme.accent : Color.secondary)
                .frame(maxWidth: .infinity)
            }
        }.padding(.top, 10).frame(height: 62).background(IslandTheme.paper)
    }
    @ViewBuilder private var content: some View {
        switch screen {
        case .overview:
            heading(tr("每一笔，心里有数", "A clearer everyday", "Belanja lebih jelas"))
            section {
                row(tr("本月 · 我的实际消费", "This month · my spending", "Bulan ini · belanja saya"), "RM 85.82", icon: "chart.pie.fill")
                divider(); row(tr("预算剩余", "Budget remaining", "Baki bajet"), "RM 914.18")
            }
            section(tr("需要留意", "Needs attention", "Perlu perhatian")) {
                row(tr("2 笔扣款值得检查", "2 charges worth checking", "2 caj perlu disemak"), icon: "exclamationmark.shield.fill")
            }
            section(tr("最近账目", "Recent entries", "Rekod terkini")) { row("Lunch Cafe", "RM 29.15"); divider(); row("Coffee", "RM 12.50") }
            section { row(tr("设置", "Settings", "Tetapan"), icon: "gearshape") }
            section { row(tr("记一笔", "Add expense", "Tambah belanja"), icon: "plus", target: "dashboard.add") }
        case .tools:
            heading(tr("工具", "Tools", "Alat"))
            section(tr("一眼看懂", "At a glance", "Sekilas pandang")) {
                row(tr("财务健康", "Money health", "Kesihatan kewangan"), "82", icon: "heart.text.square.fill")
                divider(); row(tr("无消费连续天数", "No-spend streak", "Rentetan tanpa belanja"), tr("3 天", "3 days", "3 hari"), icon: "flame.fill")
            }
            section(tr("用车", "Car", "Kereta")) {
                row(tr("用车花费", "Car costs", "Kos kereta"), "RM 412.00", icon: "car.fill")
                divider(); row(tr("油价补贴", "BUDI95 fuel", "Minyak BUDI95"), "188 L", icon: "fuelpump.fill")
            }
            section(tr("目标", "Goals", "Matlamat")) {
                row(tr("省钱挑战", "Challenges", "Cabaran"), icon: "flame.fill")
                divider(); row(tr("还债计划", "Debt payoff", "Bayar hutang"), icon: "creditcard.fill")
            }
        case .receiptEntry:
            heading(tr("更多工具", "More tools", "Alat lain"))
            section(tr("记账", "Spending", "Perbelanjaan")) {
                row(tr("拍收据", "Scan receipt", "Imbas resit"), icon: "doc.viewfinder", target: "dashboard.receipt").id("demo.receipt")
                divider(); row(tr("导入截图", "Import screenshot", "Import skrin"), icon: "photo.badge.plus")
            }
        case .expenseDetail:
            heading(tr("账目详情", "Entry details", "Butiran rekod"))
            section { row("Lunch Cafe", "RM 29.15"); divider(); row(tr("日期", "Date", "Tarikh"), dateLabel(Date())) }
            section { row(tr("编辑", "Edit", "Edit"), icon: "pencil", target: "detail.edit"); divider(); row(tr("删除", "Delete", "Padam"), icon: "trash", tint: .red) }
        case .newExpense:
            heading(tr("记一笔", "Add expense", "Tambah belanja"))
            section(tr("实际付款", "Payment", "Bayaran")) {
                row(tr("商户 / 行程", "Merchant / trip", "Peniaga / perjalanan"), "Lunch Cafe")
                divider(); row(tr("原币金额", "Amount", "Amaun"), "RM 18.00")
                divider(); row(tr("日期", "Date", "Tarikh"), dateLabel(Date()))
                divider(); row(tr("分类", "Category", "Kategori"), tr("餐饮", "Dining", "Makanan"))
            }
            section { row(tr("分账与往来", "Split with friends", "Bahagi dengan rakan"), "○") }
        case .savedExpense:
            heading(tr("账本", "Your ledger", "Lejar anda"))
            section { row("Lunch Cafe", "RM 18.00", icon: "checkmark.circle.fill", tint: .green) }
        case .filteredLedger:
            heading(tr("账本", "Your ledger", "Lejar anda"))
            section { row(tr("餐饮", "Dining", "Makanan"), icon: "line.3.horizontal.decrease.circle"); divider(); row("Lunch Cafe", "RM 29.15") }
        case .ledger:
            heading(tr("账本", "Your ledger", "Lejar anda"))
            section {
                row(tr("本月 · 我的消费", "This month · my spending", "Bulan ini · belanja saya"), "RM 85.82")
                divider()
                row(tr("筛选", "Filter", "Tapis"), icon: "line.3.horizontal.decrease.circle", target: "ledger.filter")
            }
            section(tr("今天", "Today", "Hari ini")) {
                row("Lunch Cafe", "RM 46.64", icon: "fork.knife", target: "ledger.expense")
                divider(); row("Shopee", "RM 56.67", icon: "bag")
            }
        case .filter:
            heading(tr("查找账目", "Find entries", "Cari rekod"))
            section {
                row(tr("商户、分类", "Merchant, category", "Peniaga, kategori"), tr("餐饮", "Dining", "Makanan"), icon: "magnifyingglass")
                divider(); row(tr("金额范围", "Amount range", "Julat amaun"), "RM 0 – 100")
                divider(); row(tr("分账状态", "Split status", "Status pembahagian"), tr("全部", "All", "Semua"))
            }
        case .receipt(let step): receiptContent(step)
        case .editExpense, .splitEditor:
            heading(tr("分账与往来", "Split with friends", "Bahagi bersama rakan"))
            section(tr("实际付款", "Payment", "Bayaran")) {
                row("Lunch Cafe", "RM 46.64")
                divider(); row(tr("分账与往来", "Split with friends", "Bahagi dengan rakan"), screen == .splitEditor ? "●" : "○", target: "expense.split")
            }
            if screen == .splitEditor {
                section {
                    row(tr("分摊方式", "Split method", "Cara pembahagian"), tr("自定", "Custom", "Tersuai"))
                    divider(); row("Amy", "RM 17.49")
                    divider(); row(tr("我的份额", "My share", "Bahagian saya"), "RM 29.15")
                }
            }
        case .friends:
            heading(tr("共同消费，清楚分账", "Shared, fairly", "Kongsi dengan adil"))
            section {
                row(tr("对方还欠你", "Friends owe you", "Rakan berhutang"), "RM 17.49")
            }
            section(tr("未结清", "Outstanding", "Belum selesai")) {
                row("Amy", "RM 17.49", icon: "person.crop.circle", target: "friends.person")
            }
            section(tr("要分账吗？", "Split this?", "Bahagi ini?")) {
                row(tr("晚餐", "Dinner", "Makan malam"), "RM 46.00", icon: "person.2")
            }
        case .friendDetail:
            heading("Amy")
            section {
                row(tr("待收", "Receivable", "Belum diterima"), "RM 17.49")
                divider(); row(tr("本次收到", "Received now", "Diterima kini"), "RM 10.00")
                divider(); row(tr("记录收款", "Record money received", "Rekod wang diterima"), icon: "arrow.down.circle", target: "friend.repay")
            }
            section(tr("收回欠款", "Get paid back", "Dapatkan bayaran balik")) {
                row(tr("发送还款提醒", "Send a reminder", "Hantar peringatan"), icon: "bubble.left.and.text.bubble.right", target: "friend.remind")
                divider(); row(tr("显示我的收款码", "Show my DuitNow QR", "Tunjuk QR DuitNow saya"), icon: "qrcode")
            }
        case .repayment:
            heading(tr("记录还款", "Record repayment", "Rekod bayaran"))
            section {
                row("Amy", "RM 17.49")
                divider(); row(tr("本次收到", "Received now", "Diterima kini"), "RM 10.00")
                divider(); row(tr("收到日期", "Date received", "Tarikh diterima"), dateLabel(Date()))
                divider(); row(tr("收款后尚欠", "Balance after receipt", "Baki selepas penerimaan"), "RM 7.49")
            }
        case .repaymentDone:
            heading("Amy")
            section {
                row(tr("待收", "Receivable", "Belum diterima"), "RM 7.49")
                divider(); row(tr("本次已收", "Received", "Diterima"), "RM 10.00", icon: "checkmark.circle", tint: .green)
            }
        case .recurring:
            heading(tr("账单与订阅", "Bills & subscriptions", "Bil & langganan"))
            section {
                row(tr("本月安排", "This month's plan", "Rancangan bulan ini"), icon: "calendar")
                divider(); row("Internet", "RM 99.00", icon: "repeat")
                divider(); row(tr("添加固定消费", "Add recurring expense", "Tambah belanja berulang"), icon: "plus", target: "recurring.add")
            }
        case .recurringEditor:
            heading(tr("新增固定消费", "Add recurring expense", "Tambah belanja berulang"))
            section {
                row(tr("名称", "Name", "Nama"), "Internet")
                divider(); row(tr("金额", "Amount", "Amaun"), "RM 99.00")
                divider(); row(tr("周期", "Frequency", "Kekerapan"), tr("每月", "Monthly", "Bulanan"))
                divider(); row(tr("首次日期", "Start date", "Tarikh mula"), dateLabel(Date()))
            }
        case .automation:
            heading(tr("自动记账", "Automatic recording", "Rekod automatik"))
            section {
                row("Apple Pay", tr("付款后记录", "Record after payment", "Rekod selepas bayaran"), icon: "creditcard", target: "automation.apple")
                divider(); row("TNG eWallet", tr("通知接入", "Notifications", "Notifikasi"), icon: "bell.badge", target: "automation.tng")
            }
        case .applePay(let step): shortcut(provider: .applePay, step: step)
        case .tngSetup(let step): shortcut(provider: .tng, step: step)
        case .tng:
            heading(tr("TNG 待确认", "TNG to review", "TNG perlu disemak"))
            section {
                row("Amy", "+ RM 10.00", icon: "arrow.down.circle", target: "tng.incoming", tint: .green)
                divider(); row("Lunch Cafe", "− RM 18.00", icon: "arrow.up.circle")
            }
        case .tngIncoming:
            heading(tr("收到款项", "Incoming money", "Wang masuk"))
            section {
                row("Amy", "+ RM 10.00", icon: "arrow.down.circle", tint: .green)
                divider(); row(tr("对方还款", "Friend repayment", "Bayaran rakan"), icon: "person.2")
                divider(); row(tr("其他收入", "Other income", "Pendapatan lain"), icon: "plus.circle")
            }
        case .settings:
            heading(tr("让月记更适合你", "Make it yours", "Sesuaikan YueJi"))
            section {
                row(tr("外观与语言", "Appearance & language", "Paparan dan bahasa"), icon: "circle.lefthalf.filled", target: "settings.appearance")
                divider(); row(tr("提醒与通知", "Reminders & notifications", "Peringatan"), icon: "bell")
            }
            section {
                row(tr("自动记账", "Automatic recording", "Rekod automatik"), icon: "bolt")
                divider(); row(tr("备份与导出", "Backups & export", "Sandaran & eksport"), icon: "externaldrive", target: "settings.backup")
            }
        case .appearance:
            heading(tr("外观与语言", "Appearance & language", "Paparan dan bahasa"))
            section {
                row(tr("语言", "Language", "Bahasa"), tr("简体中文", "Chinese", "Cina"))
                divider(); row(tr("外观", "Appearance", "Paparan"), tr("跟随系统", "System", "Sistem"))
            }
        case .backups:
            heading(tr("备份与导出", "Backups & export", "Sandaran & eksport"))
            section {
                row(tr("完整备份", "Full backup", "Sandaran penuh"), "JSON", icon: "externaldrive")
                divider(); row(tr("导出账单", "Export statements", "Eksport penyata"), "CSV", icon: "square.and.arrow.up")
            }
        default: heading(tr("月记", "YueJi", "YueJi"))
        }
    }
    @ViewBuilder private func receiptContent(_ step: Int) -> some View {
        switch step {
        case 0:
            heading(tr("一张收据，分得清楚", "One receipt. Clear shares.", "Satu resit, bahagian jelas."))
            section {
                row(tr("扫描收据", "Scan receipt", "Imbas resit"), icon: "doc.viewfinder")
                divider()
                row(tr("选择收据照片", "Choose receipt photo", "Pilih foto resit"), icon: "photo", target: "receipt.photo")
            }
        case 1:
            heading(tr("核对收据", "Review receipt", "Semak resit"))
            section {
                row(tr("商家", "Merchant", "Peniaga"), "RESTAURANT KHAN JEE", target: "receipt.merchant")
                divider(); row(tr("消费日期", "Receipt date", "Tarikh resit"), "03/11/2025", target: "receipt.date")
                divider(); row(tr("商品小计", "Items subtotal", "Subjumlah item"), "RM 208.00")
                divider(); row(tr("税费（SST）", "Tax (SST)", "Cukai SST"), "RM 13.73")
                divider(); row(tr("服务费", "Service charge", "Caj perkhidmatan"), "RM 20.80")
                divider(); row(tr("舍入调整", "Rounding", "Pembundaran"), "RM 0.02")
                divider(); row(tr("实付总额", "Paid total", "Jumlah akhir"), "RM 242.55", target: "receipt.total")
            }
        case 2:
            heading(tr("谁参与分账？", "Who is sharing?", "Siapa berkongsi?"))
            section {
                row(tr("包括我", "Include me", "Termasuk saya"), "✓")
                divider(); row(tr("朋友姓名", "Friend's name", "Nama rakan"), "Amy")
                divider(); row(tr("添加朋友", "Add friend", "Tambah rakan"), icon: "person.badge.plus", target: "receipt.people")
                divider(); row(tr("怎样分账", "Split method", "Cara bahagi"), tr("按项目分账", "By items", "Ikut item"))
            }
        case 3:
            heading(tr("项目明细", "Items", "Butiran item"))
            section {
                row("DAAL CHANA FRY", "RM 25.00", target: "receipt.item0")
                divider(); row("PLAIN NAAN", "RM 33.00", target: "receipt.item1")
                divider(); row("PALAK PANEER", "RM 50.00")
                divider(); row("CHICKEN CHEESY KOFTA", "RM 30.00")
                divider(); row("DAAL MASH FRY", "RM 25.00")
                divider(); row("CH TANDOORI LEG", "RM 30.00")
                divider(); row("PLAIN PARATHA", "RM 5.00")
                divider(); row("FRESH LIME JUICE", "RM 10.00")
                divider(); row(tr("这项费用由谁承担？", "Who pays for this?", "Siapa membayar item ini?"), "Amy", icon: "person.2")
                divider(); row(tr("补上漏掉的商品", "Add missing item", "Tambah item tertinggal"), icon: "plus", target: "receipt.items")
                    .id("demo.items")
            }
        case 4:
            heading(tr("每人应付", "Each person pays", "Bayaran setiap orang"))
            section {
                row(tr("商品合计", "Items total", "Jumlah item"), "RM 208.00")
                divider(); row(tr("税费和服务费", "Tax and service", "Cukai dan caj"), "RM 34.53")
                divider(); row(tr("舍入调整", "Rounding", "Pembundaran"), "RM 0.02")
            }
            section {
                row(tr("我", "Me", "Saya"), "RM 125.94", icon: "person.fill")
                divider(); row("Amy", "RM 116.61", icon: "person.fill")
                divider(); row(tr("实付总额", "Paid total", "Jumlah akhir"), "RM 242.55")
            }
        default: EmptyView()
        }
    }
    @ViewBuilder private func shortcut(provider: ShortcutSetupProvider, step: Int) -> some View {
        let action = provider == .applePay ? tr("记录 Apple Pay 支出", "Record Apple Pay expense", "Rekod belanja Apple Pay") : tr("记录 TNG 通知", "Record TNG notification", "Rekod notifikasi TNG")
        heading(provider == .applePay ? "Apple Pay" : "TNG eWallet")
        section(tr("快捷指令设置示意", "Shortcuts setup illustration", "Ilustrasi tetapan Pintasan")) {
            VStack(spacing: 0) {
                switch step {
                case 0:
                    row(tr("快捷指令", "Shortcuts", "Pintasan"), "+", icon: "square.stack.3d.up")
                    divider(); row(tr("搜索操作", "Search actions", "Cari tindakan"), "月记 / YueJi", icon: "magnifyingglass")
                    divider(); row(action, icon: "bolt")
                case 1:
                    row(tr("编辑", "Edit", "Edit"), tr("自动化", "Automation", "Automasi"), icon: "slider.horizontal.3")
                    divider(); row(tr("触发方式", "Trigger", "Pencetus"), provider == .applePay ? tr("交易", "Transaction", "Transaksi") : tr("通知", "Notification", "Notifikasi"), icon: provider == .applePay ? "creditcard" : "bell")
                    divider(); row(provider == .applePay ? tr("选择卡片", "Choose card", "Pilih kad") : "App", provider == .applePay ? "Apple Pay" : "TNG eWallet")
                case 2:
                    row(action, icon: "square.stack.3d.up")
                    divider(); row(provider == .applePay ? tr("金额", "Amount", "Amaun") : tr("通知正文", "Notification body", "Teks notifikasi"), tr("输入变量", "Input variable", "Pemboleh ubah"))
                    divider(); row(provider == .applePay ? tr("商户", "Merchant", "Peniaga") : tr("通知时间", "Notification date", "Tarikh notifikasi"), tr("输入变量", "Input variable", "Pemboleh ubah"))
                    if provider == .applePay {
                        divider(); row(tr("时间", "Time", "Masa"), tr("自动取接收时刻", "Use received time", "Masa diterima"))
                        divider(); row(tr("使用指定交易时间", "Use supplied time", "Guna masa diberikan"), tr("关闭 · 仅补录时开启", "Off · enable for imports", "Tutup · buka untuk import"))
                    }
                case 3:
                    row(tr("编辑", "Edit", "Edit"), "ⓘ", icon: "slider.horizontal.3")
                    divider(); row(tr("隐私", "Privacy", "Privasi"), tr("锁定时允许运行", "Allow Running When Locked", "Benarkan semasa dikunci"), icon: "lock.shield")
                    divider(); row(tr("系统请求访问月记时", "When access is requested", "Apabila akses diminta"), tr("允许", "Allow", "Benarkan"))
                default:
                    row(provider == .applePay ? "Apple Pay" : "TNG eWallet", tr("传入资料", "Pass event data", "Hantar data"), icon: "arrow.down")
                    divider(); row(tr("月记运行记录", "YueJi activity log", "Log aktiviti YueJi"), icon: "list.bullet.rectangle")
                    divider(); row(tr("核对金额与商户", "Check amount and merchant", "Semak amaun dan peniaga"), icon: "checkmark.circle")
                }
            }.guideTarget("shortcut.steps")
        }
    }
}
