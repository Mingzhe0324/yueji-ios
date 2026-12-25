import SwiftUI
import UniformTypeIdentifiers
import UIKit

enum ShortcutSetupProvider: Equatable { case applePay, tng }

/// One picture of the guide and what to do in it.
struct GuideStep: Identifiable {
    let id: Int
    let scene: GuideScene
    /// What to do, in one sentence.
    let title: String
    /// What else is good to know, if anything.
    let note: String
}

/// Something a person wants to do, in a few steps.
struct GuideTopic: Identifiable {
    let id: String
    let title: String
    let line: String
    let symbol: String
    let color: Color
    let steps: [GuideStep]
    init(_ id: String, title: String, line: String, symbol: String, color: Color, steps: [(GuideScene, String, String)]) {
        self.id = id; self.title = title; self.line = line; self.symbol = symbol; self.color = color
        self.steps = steps.enumerated().map { GuideStep(id: $0.offset, scene: $0.element.0, title: $0.element.1, note: $0.element.2) }
    }
}
struct GuideGroup: Identifiable {
    let id: String
    let title: String
    let topics: [GuideTopic]
}

extension GuideTopic {
    static var groups: [GuideGroup] {
        [
            GuideGroup(id: "daily", title: tr("每天用", "Every day", "Setiap hari"), topics: [expense, stars, search, receipt]),
            GuideGroup(id: "friends", title: tr("和朋友", "With friends", "Dengan rakan"), topics: [split, repayment, remind]),
            GuideGroup(id: "auto", title: tr("自动记录", "Recorded for you", "Direkod untuk anda"), topics: [shortcut(.applePay), shortcut(.tng), bills]),
            GuideGroup(id: "more", title: tr("更多", "More", "Lagi"), topics: [tools, widget, look, backup]),
        ]
    }
    static func named(_ id: String) -> GuideTopic? {
        groups.flatMap(\.topics).first { $0.id == id }
    }
    private static var expense: GuideTopic {
        GuideTopic("expense", title: tr("记一笔", "Add an expense", "Tambah belanja"), line: tr("只要几秒", "It takes a few seconds", "Hanya beberapa saat"),
                   symbol: "plus", color: IslandPalette.sky, steps: [
            (.overviewAdd, tr("点右上角的 ＋。", "Tap + at the top right.", "Ketik + di atas kanan."), ""),
            (.entryForm, tr("输入金额，选个分类，再点 ✓。", "Type the amount, pick a category, then tap ✓.", "Taip amaun, pilih kategori, kemudian ketik ✓."),
             tr("商户、日期和账户可以晚点再补。", "The shop, date and account can wait.", "Kedai, tarikh dan akaun boleh ditambah kemudian.")),
            (.entrySaved, tr("它会出现在账本最上面。", "It appears at the top of the Ledger.", "Ia muncul di bahagian atas Lejar."),
             tr("按住一笔账，可以编辑、分账、再记一笔或删除。", "Hold an entry to edit, split, repeat or delete it.", "Tekan lama rekod untuk edit, bahagi, ulang atau padam.")),
        ])
    }
    private static var stars: GuideTopic {
        GuideTopic("stars", title: tr("每天一颗星", "A star for each day", "Satu bintang setiap hari"), line: tr("漏掉的日子也能补上", "A missed day can still be filled in", "Hari yang tertinggal boleh diisi"),
                   symbol: "star.fill", color: IslandPalette.pumpkin, steps: [
            (.starQuestion, tr("记一笔，或点“今天没花”。", "Write something down, or tap Nothing today.", "Catat sesuatu, atau ketik Tiada hari ini."),
             tr("这一天就有了自己的星星。", "The day then gets its star.", "Hari itu kemudian mendapat bintangnya.")),
            (.starChip, tr("上面的数字是连续记账的天数。点它。", "The number at the top is your days in a row. Tap it.", "Nombor di atas ialah hari berturut-turut anda. Ketik."), ""),
            (.starPath, tr("这是你的星星之路。点漏掉的日子，就能补上。", "This is your star path. Tap a missing day to fill it in.", "Ini laluan bintang anda. Ketik hari yang tertinggal untuk mengisinya."),
             tr("连续 7 天，星星会连成北斗。", "Seven days in a row make the Big Dipper.", "Tujuh hari berturut-turut menjadi Biduk.")),
        ])
    }
    private static var search: GuideTopic {
        GuideTopic("ledger", title: tr("找一笔账", "Find an entry", "Cari rekod"), line: tr("搜索，或看某一天、某一类", "Search, or look at one day or category", "Cari, atau lihat satu hari atau kategori"),
                   symbol: "magnifyingglass", color: IslandPalette.leaf, steps: [
            (.ledgerSearch, tr("在账本搜索商户、分类或朋友。", "Search the Ledger for a shop, a category or a friend.", "Cari kedai, kategori atau rakan dalam Lejar."), ""),
            (.ledgerDays, tr("手指滑过柱子，看每天花了多少。", "Slide along the bars to see each day.", "Leret pada bar untuk melihat setiap hari."),
             tr("点一根柱子，列表会跳到那一天。", "Tap a bar and the list jumps to that day.", "Ketik satu bar dan senarai pergi ke hari itu.")),
            (.ledgerCategory, tr("点一个分类，只看那一类。", "Tap a category to see only that.", "Ketik satu kategori untuk melihat itu sahaja."),
             tr("更多筛选在左上角。", "More filters are at the top left.", "Lebih banyak penapis di atas kiri.")),
        ])
    }
    private static var receipt: GuideTopic {
        GuideTopic("receipt", title: tr("扫描收据", "Scan a receipt", "Imbas resit"), line: tr("拍照，再点谁吃了什么", "Take a photo, then tap who had what", "Ambil foto, kemudian ketik siapa ambil apa"),
                   symbol: "doc.viewfinder", color: IslandPalette.lagoon, steps: [
            (.overviewScan, tr("在概览点“扫描收据”。", "On the Overview, tap Scan receipt.", "Di Ringkasan, ketik Imbas resit."), ""),
            (.receiptChoose, tr("拍下整张收据，或选一张照片。", "Scan the whole receipt, or choose a photo.", "Imbas seluruh resit, atau pilih foto."), ""),
            (.receiptCheck, tr("核对日期和总额。", "Check the date and the total.", "Semak tarikh dan jumlah."), ""),
            (.receiptItems, tr("点谁吃了这一项。", "Tap who had each item.", "Ketik siapa yang ambil setiap item."),
             tr("一起吃的，可以选几个人。", "Pick several people for something shared.", "Pilih beberapa orang untuk item yang dikongsi.")),
            (.receiptShares, tr("每个人该付多少，已经算好。", "What each person pays is worked out for you.", "Bayaran setiap orang sudah dikira."), ""),
        ])
    }
    private static var split: GuideTopic {
        GuideTopic("split", title: tr("分账", "Split a payment", "Bahagi bayaran"), line: tr("平分，或各付各的", "Equally, or each their own part", "Sama rata, atau bahagian masing-masing"),
                   symbol: "person.2.fill", color: IslandPalette.mint, steps: [
            (.payment, tr("打开一笔付款，点“分账”。", "Open a payment and tap Split.", "Buka satu bayaran dan ketik Bahagi."), ""),
            (.splitPage, tr("点一起付的朋友，会自动平分。", "Tap the friends who shared it. It splits equally.", "Ketik rakan yang berkongsi. Ia dibahagi sama rata."),
             tr("各付各的，就改成“自定”。", "Choose Custom if the parts differ.", "Pilih Tersuai jika bahagian berbeza.")),
            (.friendsOwed, tr("谁欠你多少，都在“分账”页。", "Friends shows who owes you what.", "Rakan menunjukkan siapa berhutang dan berapa."), ""),
        ])
    }
    private static var repayment: GuideTopic {
        GuideTopic("repayment", title: tr("朋友还钱了", "A friend paid you back", "Rakan sudah membayar"), line: tr("结清欠款，账户余额一起更新", "Clears the debt and updates your balance", "Selesaikan hutang dan kemas kini baki"),
                   symbol: "checkmark", color: IslandPalette.mint, steps: [
            (.friendsSettle, tr("在“分账”页点“结算”。", "On Friends, tap Settle.", "Di Rakan, ketik Selesaikan."), ""),
            (.settleForm, tr("核对金额，再点确认。", "Check the amount, then confirm.", "Semak amaun, kemudian sahkan."),
             tr("只还一部分也可以，剩下的会留着。", "A part is fine too. The rest stays open.", "Sebahagian pun boleh. Bakinya kekal.")),
            (.friendsSettled, tr("好了，朋友会移到“已结清”。", "Done. Your friend moves to Settled.", "Siap. Rakan anda berpindah ke Selesai."), ""),
        ])
    }
    private static var remind: GuideTopic {
        GuideTopic("remind", title: tr("提醒朋友还钱", "Remind a friend", "Ingatkan rakan"), line: tr("消息已经写好", "The message is written for you", "Mesej sudah ditulis untuk anda"),
                   symbol: "bubble.left.and.text.bubble.right.fill", color: IslandPalette.sky, steps: [
            (.friendsOpen, tr("在“分账”页点朋友的名字。", "On Friends, tap your friend.", "Di Rakan, ketik rakan anda."), ""),
            (.friendPage, tr("点“提醒”。", "Tap Remind.", "Ketik Ingatkan."),
             tr("“收款码”让朋友扫一扫就能付给你。", "My QR lets your friend scan and pay you.", "QR saya membolehkan rakan imbas dan bayar anda.")),
            (.reminder, tr("选择发给谁，每一笔都列好了。", "Choose where to send it. Every amount is listed.", "Pilih tempat menghantar. Setiap amaun disenaraikan."), ""),
        ])
    }
    /// Apple Pay and TNG are set up in Apple's Shortcuts app, in the same five steps.
    static func shortcut(_ provider: ShortcutSetupProvider) -> GuideTopic {
        let pay: Bool = provider == .applePay
        var steps: [(GuideScene, String, String)] = [
            (.shortcut(provider, 0), tr("在快捷指令添加月记动作。", "Add YueJi's action in Shortcuts.", "Tambah tindakan YueJi dalam Pintasan."), ""),
            (.shortcut(provider, 1), pay ? tr("选交易触发器和付款卡片。", "Choose a transaction trigger and your card.", "Pilih pencetus transaksi dan kad anda.")
                : tr("选通知触发器，来源设为 TNG。", "Choose a notification trigger from TNG.", "Pilih pencetus notifikasi daripada TNG."), ""),
            (.shortcut(provider, 2), pay ? tr("连接金额和商户。", "Connect the amount and the merchant.", "Sambungkan amaun dan peniaga.") : tr("正文接 Body，标题接 Title。", "Connect Body and Title.", "Sambungkan Body dan Title."),
             pay ? tr("时间默认取自动化接收时刻。", "The time defaults to when the automation runs.", "Masa lalai ialah masa automasi diterima.") : ""),
            (.shortcut(provider, 3), tr("允许自动运行。", "Allow it to run by itself.", "Benarkan ia berjalan sendiri."), ""),
            (.shortcut(provider, 4), tr("付一笔款，再回月记核对。", "Make a payment, then check it in YueJi.", "Buat satu bayaran, kemudian semak dalam YueJi."),
             tr("这里只是演示，不会替你启用。", "This guide only shows the steps. It turns nothing on.", "Panduan ini hanya menunjukkan langkah. Ia tidak mengaktifkan apa-apa.")),
        ]
        if !pay {
            steps.append((.overviewWaiting, tr("收到的钱会在概览等你确认。", "Money you receive waits on the Overview.", "Wang masuk menunggu di Ringkasan."), ""))
            steps.append((.answer, tr("点它是什么，再确认。", "Tap what it was, then confirm.", "Ketik jenisnya, kemudian sahkan."), ""))
        }
        return GuideTopic(pay ? "applePay" : "tng", title: pay ? "Apple Pay" : "TNG eWallet",
                          line: pay ? tr("付款后自动记下", "Recorded after each payment", "Direkod selepas setiap bayaran") : tr("从通知读取付款和收款", "Read from its notifications", "Dibaca daripada notifikasinya"),
                          symbol: pay ? "creditcard.fill" : "bell.badge.fill", color: pay ? IslandPalette.pebble : IslandPalette.sky, steps: steps)
    }
    private static var bills: GuideTopic {
        GuideTopic("recurring", title: tr("账单与订阅", "Bills & subscriptions", "Bil & langganan"), line: tr("到期自动记账，提前提醒", "Recorded when due, with a reminder before", "Direkod apabila tiba, dengan peringatan awal"),
                   symbol: "repeat", color: IslandPalette.lavender, steps: [
            (.toolsBills, tr("在“工具”打开“账单与订阅”。", "In Tools, open Bills & subscriptions.", "Di Alat, buka Bil & langganan."), ""),
            (.billsAdd, tr("点 ＋ 加一个账单。", "Tap + to add a bill.", "Ketik + untuk menambah bil."), ""),
            (.billForm, tr("填名称、金额和付款日。", "Enter its name, amount and payment day.", "Isi nama, amaun dan hari bayaran."),
             tr("打开自动记账，以后就不用再输入。", "Let it add the expense when due, and you never type it again.", "Biarkan ia menambah belanja apabila tiba, dan anda tidak perlu menaipnya lagi.")),
        ])
    }
    private static var tools: GuideTopic {
        GuideTopic("tools", title: tr("看看工具", "Explore Tools", "Terokai alat"), line: tr("汽油、停车、扣税等等", "Fuel, parking, tax relief and more", "Minyak, parkir, cukai dan lagi"),
                   symbol: "square.grid.2x2.fill", color: IslandPalette.pumpkin, steps: [
            (.tools, tr("所有工具都在“工具”，按用途分好。", "Every tool is in Tools, sorted by what it is for.", "Semua alat ada di Alat, disusun mengikut kegunaan."),
             tr("需要你处理的事，会出现在概览。", "Anything that needs you shows on the Overview.", "Perkara yang perlu tindakan muncul di Ringkasan.")),
        ])
    }
    private static var widget: GuideTopic {
        let modern: Bool
        if #available(iOS 18.0, *) { modern = true } else { modern = false }
        let add: String = modern
            ? tr("按住主屏幕，点“编辑”、“添加小组件”，选月记。", "Hold the Home Screen, tap Edit, then Add Widget, and choose YueJi.", "Tekan lama Skrin Utama, ketik Edit, Tambah Widget, kemudian pilih YueJi.")
            : tr("按住主屏幕，点 ＋，选月记。", "Hold the Home Screen, tap +, and choose YueJi.", "Tekan lama Skrin Utama, ketik +, kemudian pilih YueJi.")
        return GuideTopic("widget", title: tr("主屏幕小组件", "Widgets", "Widget"), line: tr("不打开月记也能看、能记", "See and record without opening YueJi", "Lihat dan rekod tanpa membuka YueJi"),
                          symbol: "square.text.square.fill", color: IslandPalette.leaf, steps: [
            (.homeWidget, add, tr("今天还可以花多少、你的月亮和连续记账的天数，或你的储蓄罐。", "What is left for today, your moon and your days in a row, or your savings jars.", "Baki hari ini, bulan dan hari berturut-turut anda, atau balang simpanan anda.")),
            (.controlCentre, tr("把“记一笔”加到控制中心或操作按钮。", "Put Add expense in Control Center or on the Action button.", "Letak Tambah belanja di Pusat Kawalan atau butang Tindakan."),
             tr("一按就能记账。", "One press and you can type the amount.", "Satu tekanan dan anda boleh menaip amaun.")),
        ])
    }
    private static var look: GuideTopic {
        GuideTopic("settings", title: tr("外观与语言", "Appearance & language", "Paparan & bahasa"), line: tr("深色模式、节日主题", "Dark mode and festival themes", "Mod gelap dan tema perayaan"),
                   symbol: "circle.lefthalf.filled", color: IslandPalette.leaf, steps: [
            (.overviewGear, tr("点概览左上角的齿轮。", "Tap the gear at the top left of the Overview.", "Ketik gear di atas kiri Ringkasan."), ""),
            (.settingsAppearance, tr("打开“外观与语言”。", "Open Appearance & language.", "Buka Paparan & bahasa."), ""),
            (.appearance, tr("选语言，和浅色或深色。", "Choose the language, and light or dark.", "Pilih bahasa, dan cerah atau gelap."), ""),
        ])
    }
    private static var backup: GuideTopic {
        GuideTopic("backup", title: tr("备份账本", "Back up your ledger", "Sandarkan lejar"), line: tr("换手机也不会丢", "Safe even when you change phones", "Selamat walaupun bertukar telefon"),
                   symbol: "externaldrive.fill", color: IslandPalette.lavender, steps: [
            (.overviewGear, tr("点概览左上角的齿轮。", "Tap the gear at the top left of the Overview.", "Ketik gear di atas kiri Ringkasan."), ""),
            (.settingsBackup, tr("打开“备份与导出”。", "Open Backups & export.", "Buka Sandaran & eksport."), ""),
            (.backupFolder, tr("选一个 iCloud 云盘文件夹。", "Choose a folder in iCloud Drive.", "Pilih folder dalam iCloud Drive."),
             tr("之后会自动备份。换手机时，从这个文件夹恢复。", "Backups then happen by themselves. On a new phone, restore from that folder.", "Selepas itu sandaran dibuat sendiri. Di telefon baharu, pulihkan daripada folder itu.")),
        ])
    }
}

/// Which topics were followed to the end; they carry a tick in the list.
enum GuideProgress {
    static let key = "guide.finished"
    static func finished(_ text: String) -> Set<String> { Set(text.split(separator: ",").map { String($0) }) }
    static func adding(_ id: String, to text: String) -> String {
        finished(text).union([id]).sorted().joined(separator: ",")
    }
}

enum GuideSample {
    static func ledger() -> Ledger {
        let date = Calendar.app.startOfDay(for: Date())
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
        let calendar = Calendar.app
        let today: Date = calendar.startOfDay(for: Date())
        func day(_ back: Int) -> Date { calendar.date(byAdding: .minute, value: PreviewExtras.minutes(back), to: calendar.date(byAdding: .day, value: -back, to: today) ?? today) ?? today }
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
        expenses += PreviewExtras.expenses(day)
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
        PreviewExtras.accounts(&ledger, day)
        return ledger
    }
}
#endif

// MARK: - The guide

/// "What would you like to do?" Each answer opens a few steps, each with a picture of the page it is about.
struct UsageGuideView: View {
    @Environment(\.locale) private var uiLocale
    @Environment(\.dismiss) private var dismiss
    @AppStorage("completedUsageGuide") private var seen = false
    @AppStorage(GuideProgress.key) private var finished = ""
    private var heading: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(seen ? tr("想做什么？", "What would you like to do?", "Apa yang anda mahu buat?") : tr("欢迎使用月记", "Welcome to YueJi", "Selamat datang ke YueJi"))
                .font(.title.weight(.bold)).foregroundStyle(Color.primary)
            Text(tr("选一个，图片会告诉你点哪里。", "Pick one. The pictures show each tap.", "Pilih satu. Gambar menunjukkan setiap ketikan."))
                .font(.subheadline).foregroundStyle(.secondary)
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
    }
    var body: some View {
        let _ = uiLocale.identifier
        let done: Set<String> = GuideProgress.finished(finished)
        NavigationStack {
            List {
                Section { heading.pageRow(top: 12, bottom: 12) }.listSectionSpacing(0)
                ForEach(GuideTopic.groups) { group in
                    Section {
                        ForEach(group.topics) { topic in
                            NavigationLink(value: topic.id) { GuideTopicRow(topic: topic, done: done.contains(topic.id)) }
                                .accessibilityIdentifier("guide." + topic.id)
                        }
                    } header: { DashboardSectionHeader(title: group.title) }
                }
            }
            .yuejiListSurface().underInlineTitle()
            .navigationTitle(tr("使用指南", "Getting started", "Panduan penggunaan")).navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: String.self) { id in
                if let topic = GuideTopic.named(id) { GuideTopicPage(topic: topic) }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }
                        .accessibilityLabel(tr("关闭指南", "Close guide", "Tutup panduan"))
                }
            }
        }
    }
}

private struct GuideTopicRow: View {
    let topic: GuideTopic
    let done: Bool
    var body: some View {
        HStack(spacing: 14) {
            IslandIconTile(symbol: topic.symbol, color: topic.color, size: 40).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(topic.title).font(.body.weight(.semibold)).foregroundStyle(.primary)
                Text(topic.line).font(.subheadline).foregroundStyle(.secondary)
            }
            .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
            Spacer(minLength: 8)
            if done {
                Image(systemName: "checkmark.circle.fill").font(.title3).foregroundStyle(IslandPalette.mint)
                    .transition(.scale(scale: 0.4).combined(with: .opacity))
                    .accessibilityLabel(tr("已看完", "Finished", "Selesai"))
            }
        }
        .padding(.vertical, 3)
        .animation(YueJiMotion.pop, value: done)
    }
}

/// The steps of one topic. Tapping the picture goes on, as tapping the real page would.
struct GuideTopicPage: View {
    @Environment(\.locale) private var uiLocale
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @AppStorage(GuideProgress.key) private var finished = ""
    @ScaledMetric(relativeTo: .title3) private var words: CGFloat = 132
    let topic: GuideTopic
    @State var step = 0
    private var last: Bool { step >= topic.steps.count - 1 }
    private var usesShortcuts: Bool { topic.id == "applePay" || topic.id == "tng" }
    private func advance() {
        guard !last else { dismiss(); return }
        withAnimation(reduceMotion ? nil : YueJiMotion.content) { step += 1 }
    }
    private var dots: some View {
        HStack(spacing: 6) {
            ForEach(topic.steps) { item in
                Capsule().fill(item.id == step ? IslandTheme.accent : Color.primary.opacity(0.16))
                    .frame(width: item.id == step ? 20 : 7, height: 7)
            }
        }
        .animation(reduceMotion ? nil : YueJiMotion.pop, value: step)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("第 \(step + 1) 步，共 \(topic.steps.count) 步", LocalizedPhrase("Step \(step + 1) of \(topic.steps.count)"), "Langkah \(step + 1) daripada \(topic.steps.count)"))
    }
    private var controls: some View {
        VStack(spacing: 14) {
            if topic.steps.count > 1 { dots }
            if usesShortcuts {
                Button(tr("打开快捷指令", "Open Shortcuts", "Buka Pintasan")) {
                    if let url = URL(string: "shortcuts://") { openURL(url) }
                }
                .font(.subheadline.weight(.semibold)).foregroundStyle(IslandTheme.accent)
            }
            HStack(spacing: 12) {
                if step > 0 {
                    Button { withAnimation(reduceMotion ? nil : YueJiMotion.content) { step -= 1 } } label: {
                        Image(systemName: "chevron.left").font(.body.weight(.semibold)).foregroundStyle(IslandTheme.accent)
                            .frame(width: 52, height: 52)
                            .background(Circle().fill(IslandTheme.card))
                            .overlay(Circle().strokeBorder(IslandTheme.accent.opacity(0.3), lineWidth: 1))
                            .contentShape(Circle())
                    }
                    .buttonStyle(TilePressStyle())
                    .accessibilityLabel(tr("上一步", "Previous step", "Langkah sebelumnya"))
                    .transition(.scale(scale: 0.6).combined(with: .opacity))
                }
                Button(action: advance) {
                    Text(last ? tr("明白了", "Got it", "Faham") : tr("下一步", "Next", "Seterusnya"))
                }
                .buttonStyle(LedgerPrimaryActionStyle())
                .accessibilityIdentifier("guide.next")
            }
        }
        .padding(.horizontal, 24).padding(.top, 10).padding(.bottom, 12)
        .frame(maxWidth: 520).frame(maxWidth: .infinity)
    }
    private func page(_ item: GuideStep, in room: CGSize) -> some View {
        let widest: CGFloat = min(room.width - 48, 420)
        let height: CGFloat = min(max(260, room.height - words), widest * GuidePicture.size.height / GuidePicture.size.width)
        return ScrollView {
            VStack(spacing: 18) {
                Button(action: advance) {
                    GuidePicture(scene: item.scene, active: item.id == step).frame(height: height).contentShape(Rectangle())
                }
                .buttonStyle(ElegantPressStyle()).accessibilityHidden(true)
                VStack(spacing: 6) {
                    Text(item.title).font(.title3.weight(.semibold)).foregroundStyle(Color.primary)
                    if !item.note.isEmpty { Text(item.note).font(.subheadline).foregroundStyle(.secondary) }
                }
                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .combine)
            }
            .padding(.horizontal, 24).padding(.top, 8).padding(.bottom, 12)
            .frame(maxWidth: 520).frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
    }
    var body: some View {
        let _ = uiLocale.identifier
        VStack(spacing: 0) {
            GeometryReader { room in
                TabView(selection: $step) {
                    ForEach(topic.steps) { item in page(item, in: room.size).tag(item.id) }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
            }
            controls
        }
        .background(IslandBackdrop())
        .navigationTitle(topic.title).navigationBarTitleDisplayMode(.inline)
        .yuejiHaptic(.selection, trigger: step)
        .onChange(of: step, initial: true) { _, _ in
            if last { finished = GuideProgress.adding(topic.id, to: finished) }
        }
    }
}

/// The steps for Apple Pay or TNG alone, opened from the page that needs them.
struct ShortcutSetupGuide: View {
    @Environment(\.locale) private var uiLocale
    let provider: ShortcutSetupProvider
    /// iOS 27 brought the notification trigger that TNG needs.
    private var unavailable: Bool { provider == .tng && ProcessInfo.processInfo.operatingSystemVersion.majorVersion < 27 }
    var body: some View {
        let _ = uiLocale.identifier
        if unavailable {
            IslandEmptyState(title: tr("需要通知触发器", "Notification trigger required", "Pencetus notifikasi diperlukan"),
                             message: tr("此演示使用 iOS 27 的通知自动化。当前系统没有这个入口时，可继续手动记账。", "This walkthrough uses iOS 27 notification automations. If your system does not have this trigger, use manual recording.", "Panduan ini menggunakan automasi notifikasi iOS 27. Jika pencetus tiada, guna rekod manual."),
                             mood: .worried)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(IslandBackdrop())
                .navigationTitle("TNG eWallet").navigationBarTitleDisplayMode(.inline)
        } else {
            GuideTopicPage(topic: GuideTopic.shortcut(provider))
        }
    }
}
