
#if DEBUG
// Design preview helper (design-preview branch only): opens a tab or a single screen, scrolls it, runs an action.
enum PreviewDriver {
    static var screen: String { UserDefaults.standard.string(forKey: "previewScreen") ?? "" }
    static var scroll: Double { UserDefaults.standard.double(forKey: "previewScroll") }
    static var action: String { UserDefaults.standard.string(forKey: "previewAction") ?? "" }
    @MainActor static func scrollViews(in view: UIView) -> [UIScrollView] {
        var found: [UIScrollView] = []
        if let scroll = view as? UIScrollView, scroll.frame.height > 300 { found.append(scroll) }
        for child in view.subviews { found += scrollViews(in: child) }
        return found
    }
    @MainActor static func scrollNow() {
        guard scroll > 0 else { return }
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            for window in scene.windows {
                for view in scrollViews(in: window) {
                    let bottom: CGFloat = max(0, view.contentSize.height + view.adjustedContentInset.bottom - view.bounds.height)
                    let y: CGFloat = min(bottom, CGFloat(scroll) - view.adjustedContentInset.top)
                    view.setContentOffset(CGPoint(x: view.contentOffset.x, y: y), animated: false)
                }
            }
        }
    }
}
/// A fuller made-up month for the pictures: everyday shops at everyday times.
enum PreviewExtras {
    /// Minutes after midnight for a day's sample record; today's stay early so none is in the future.
    static func minutes(_ back: Int) -> Int { back == 0 ? 25 : 60 * (9 + (back * 5) % 12) + (back * 17) % 60 }
    static func expenses(_ day: (Int) -> Date) -> [Expense] {
        let rows: [(String, Int, Int, String)] = [
            ("FamilyMart", 890, 0, "餐饮"), ("99 Speedmart", 2360, 1, "购物"), ("Tealive", 1190, 1, "餐饮"), ("PLUS Toll", 430, 1, "交通"),
            ("Village Park Nasi Lemak", 2480, 3, "餐饮"), ("Watsons", 4590, 4, "购物"), ("Shell", 5500, 9, "交通"), ("Kopitiam Lama", 760, 9, "餐饮"),
            ("Popular Bookstore", 3890, 11, "购物"), ("Klinik Mediviron", 6500, 13, "其他"), ("TGV Cinemas", 2800, 14, "娱乐"),
            ("Nasi Kandar Pelita", 1450, 15, "餐饮"), ("MR D.I.Y.", 1990, 16, "购物"), ("Oriental Kopi", 3320, 17, "餐饮"), ("Unifi", 12900, 19, "账单"),
            ("KFC", 2190, 20, "餐饮"), ("Grab", 1420, 21, "交通"), ("Parking Mid Valley", 500, 21, "交通"), ("Jaya Grocer", 7840, 22, "购物")]
        return rows.enumerated().map { index, row in
            Expense(id: "more-" + String(index), merchant: row.0, cents: row.1, date: day(row.2), category: row.3)
        }
    }
    /// The kinds of account people keep: two banks, a wallet, cash, money abroad, and a place the app has no logo for.
    static func accounts(_ ledger: inout Ledger, _ day: (Int) -> Date) {
        // Only for pictures: the unit tests check the app's own sample.
        guard UserDefaults.standard.object(forKey: "previewTab") != nil || !PreviewDriver.screen.isEmpty else { return }
        ledger.bankAccounts += [
            BankAccount(id: "more-cimb", name: "CIMB Bank", openingCents: 1_250_000, openingDate: day(60), institution: "CIMB Bank", automaticSource: "CIMB", automaticSuffix: "8812"),
            BankAccount(id: "more-cash", name: "Cash", openingCents: 18_000, openingDate: day(60)),
            BankAccount(id: "more-wise", name: "Wise", openingCents: 90_000, openingDate: day(60), institution: "Wise"),
            BankAccount(id: "more-koop", name: "Koperasi Guru", openingCents: 210_000, openingDate: day(60))]
        ledger.bankTransfers += [
            BankTransfer(id: "more-cash1", fromAccountID: "tour-maybank", toAccountID: "more-cash", cents: 20_000, date: day(27)),
            BankTransfer(id: "more-cash2", fromAccountID: "tour-maybank", toAccountID: "more-cash", cents: 15_000, date: day(7)),
            BankTransfer(id: "more-save", fromAccountID: "tour-maybank", toAccountID: "more-cimb", cents: 60_000, date: day(18))]
        ledger.incomes += [
            IncomeEntry(bankAccountID: "tour-maybank", id: "more-pay", source: "Acme Sdn Bhd", cents: 480_000, date: day(51)),
            IncomeEntry(bankAccountID: "more-cimb", id: "more-interest", source: "CIMB Bank", cents: 2_140, date: day(22), kind: .interest)]
        // Friends in every state: one who owes, one both ways, one the person owes.
        ledger.expenses += [
            Expense(id: "more-f1", merchant: "Airbnb Penang", cents: 48_000, date: day(24), category: "娱乐",
                    shares: [Share(id: "more-f1a", name: "Chong Wei", cents: 16_000), Share(id: "more-f1b", name: "Amy", cents: 16_000, repayments: [Repayment(id: "more-f1r", cents: 16_000, date: day(20))])]),
            Expense(id: "more-f2", merchant: "Jaya Grocer", cents: 9_000, date: day(4), category: "购物", shares: [Share(id: "more-f2a", name: "Chong Wei", cents: 4_500)]),
            Expense(id: "more-f3", merchant: "Haidilao", cents: 15_600, date: day(9), category: "餐饮", shares: [Share(id: "more-f3a", name: "Chong Wei", cents: 7_800)], paidByFriend: "Chong Wei"),
            Expense(id: "more-f4", merchant: "Grab", cents: 3_600, date: day(2), category: "交通", shares: [Share(id: "more-f4a", name: "Farah", cents: 1_800)], paidByFriend: "Farah")]
        ledger.expenses.append(Expense(id: "more-f5", merchant: "Concert tickets", cents: 40_000, date: day(12), category: "娱乐",
            shares: [Share(id: "more-f5a", name: "Diana", cents: 20_000, repayments: [Repayment(id: "more-f5r", cents: 20_000, date: day(10))], refundCents: 20_000)],
            refunds: [RefundRecord(id: "more-f5b", cents: 40_000, date: day(5), personalCents: 20_000, shares: ["more-f5a": 20_000])]))
        ledger.tngNotices += [
            TNGNotice(bankAccountID: "tour-tng", id: "more-n1", body: "Payment of RM 18.00 to Lunch Cafe", title: "Payment", date: day(1), usesReceivedDate: false, kind: "payment", status: "pending", cents: 1_800, party: "Lunch Cafe"),
            TNGNotice(bankAccountID: "tour-maybank", id: "more-n3", body: "Payment of RM 28.00 to TGV Cinemas", title: "Payment", date: day(14), usesReceivedDate: false, kind: "payment", status: "recorded", cents: 2_800, party: "TGV Cinemas", expenseID: "more-10"),
            TNGNotice(bankAccountID: "tour-maybank", id: "more-n2", body: "RM 82.00 received from Chong Wei.", title: "Money in", date: day(2), usesReceivedDate: false, kind: "incoming", status: "pending", cents: 8_200, party: "Chong Wei")]
        if PreviewDriver.screen == "duplicatesfull" {
            ledger.expenses.append(Expense(id: "more-d1", merchant: "99 Speedmart", cents: 2_360, date: day(1), category: "购物"))
            ledger.expenses.append(Expense(id: "more-d2", merchant: "Grab", cents: 1_420, date: day(21), category: "交通"))
        }
        // Only for their own pages: they would change the count on the Overview.
        if PreviewDriver.screen.hasPrefix("notice") {
            ledger.tngNotices.append(TNGNotice(bankAccountID: "tour-maybank", id: "more-n4", body: "RM 89.90 received from Shopee.", title: "Money in", date: day(10), usesReceivedDate: false, kind: "incoming", status: "pending", cents: 8_990, party: "Shopee"))
            var twice = TNGNotice(bankAccountID: "tour-maybank", id: "more-n5", body: "Payment of RM 23.60 to 99 Speedmart", title: "Payment", date: day(1), usesReceivedDate: false, kind: "payment", status: "pending", cents: 2_360, party: "99 Speedmart")
            twice.possibleDuplicate = true
            ledger.tngNotices.append(twice)
        }
        let cash: Set<String> = ["more-0", "more-2", "more-7", "more-11", "more-13"]
        for index in ledger.expenses.indices where cash.contains(ledger.expenses[index].id) { ledger.expenses[index].bankAccountID = "more-cash" }
    }
}
struct PreviewDriverRoot<Content: View>: View {
    @StateObject private var model = LedgerModel.starting()
    @ViewBuilder let content: () -> Content
    var body: some View {
        Group {
            if PreviewDriver.screen.isEmpty { content() }
            else { PreviewScreens(name: PreviewDriver.screen).environmentObject(model) }
        }
        .task {
            // A small REAL ledger, so that saving can be tried; the picture sample is read-only.
            if UserDefaults.standard.bool(forKey: "previewSeed"), !model.isPreview {
                let start = Date().addingTimeInterval(-20 * 86_400)
                _ = try? await model.mutate { ledger in
                    ledger.bankAccounts = [BankAccount(id: "seed-a", name: "Seed Bank", openingCents: 100_000, openingDate: start)]
                    ledger.expenses = [Expense(id: "seed-e", merchant: "Seed Dinner", cents: 9_600, date: start.addingTimeInterval(86_400), category: "餐饮",
                        shares: [Share(id: "seed-s", name: "Amy", cents: 3_200)])]
                }
            }
            for _ in 0..<3 {
                try? await Task.sleep(for: .milliseconds(900))
                PreviewDriver.scrollNow()
            }
        }
    }
}
/// The month's moon at every age.
struct PreviewMoons: View {
    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3), spacing: 34) {
            ForEach([0, 0.032, 0.1, 0.2, 0.32, 0.42, 0.5, 0.6, 0.7, 0.8, 0.9, 1], id: \.self) { (lit: Double) in
                VStack(spacing: 22) { MonthMoon(lit: lit); Text(String(lit)).font(.caption) }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
    }
}
/// Which of two buttons in one list row gets the tap: a link or button for the row and a small one in or on it.
struct TapLab: View {
    @State private var said = ""
    @State private var opened: String?
    @Namespace private var zoom
    private func pill(_ name: String) -> some View {
        Button { said += name + "! " } label: {
            Text("Do").padding(.horizontal, 12).padding(.vertical, 5).background(Color.blue.opacity(0.15), in: Capsule()).contentShape(Rectangle())
        }.accessibilityIdentifier("lab." + name)
    }
    private func words(_ name: String) -> some View { Text("Row " + name).frame(maxWidth: .infinity, alignment: .leading) }
    @ViewBuilder private func everything<Row: View>(_ name: String, _ row: Row) -> some View {
        row.yuejiZoomSource(id: name, namespace: zoom)
            .swipeActions(edge: .leading, allowsFullSwipe: true) { Button("Swipe") {} }
            .contextMenu { Button("Menu") {} }
    }
    var body: some View {
        NavigationStack {
            List {
                Text(said.isEmpty ? "nothing" : said).accessibilityIdentifier("lab.said")
                NavigationLink { Text("a").navigationTitle("Opened") } label: { HStack { words("a"); pill("a").buttonStyle(TilePressStyle()) } }
                NavigationLink { Text("b").navigationTitle("Opened") } label: { HStack { words("b"); pill("b").buttonStyle(TilePressStyle()) } }.contextMenu { Button("Menu") {} }
                NavigationLink { Text("c").navigationTitle("Opened") } label: { HStack { words("c"); pill("c").buttonStyle(TilePressStyle()) } }.yuejiZoomSource(id: "c", namespace: zoom)
                everything("d", NavigationLink { Text("d").navigationTitle("Opened") } label: { HStack { words("d"); pill("d").buttonStyle(.borderless) } })
                everything("e", NavigationLink { Text("e").navigationTitle("Opened") } label: { HStack { words("e"); pill("e").hidden().rowActionSpot() } }
                    .rowAction { pill("e").buttonStyle(TilePressStyle()) })
                everything("f", Button { opened = "f" } label: { HStack { words("f"); pill("f").hidden().rowActionSpot() }.contentShape(Rectangle()) }
                    .rowAction { pill("f").buttonStyle(TilePressStyle()) })
                everything("g", Button { opened = "g" } label: { HStack { words("g"); pill("g").hidden().rowActionSpot() }.contentShape(Rectangle()) }
                    .buttonStyle(ElegantPressStyle()).rowAction { pill("g").buttonStyle(TilePressStyle()) })
                everything("h", NavigationLink { Text("h").navigationTitle("Opened") } label: { HStack { words("h"); pill("h").buttonStyle(TilePressStyle()) } })
            }
            .navigationTitle("Lab").navigationBarTitleDisplayMode(.inline)
            .navigationDestination(item: $opened) { name in Text(name).navigationTitle("Opened") }
        }
    }
}
/// Every picture of the guide, six to a screen.
struct GuideWall: View {
    let page: Int
    private static var scenes: [GuideScene] {
        let plain: [GuideScene] = [.overviewAdd, .overviewScan, .overviewGear, .overviewWaiting, .entryForm, .entrySaved,
            .ledgerSearch, .ledgerDays, .ledgerCategory, .receiptChoose, .receiptCheck, .receiptItems,
            .receiptShares, .payment, .splitPage, .friendsOwed, .friendsSettle, .settleForm,
            .friendsSettled, .friendsOpen, .friendPage, .reminder, .tools, .toolsBills,
            .billsAdd, .billForm, .homeWidget, .controlCentre, .answer, .settingsAppearance,
            .settingsBackup, .appearance, .backupFolder]
        let pay: [GuideScene] = (0..<5).map { GuideScene.shortcut(.applePay, $0) }
        let tng: [GuideScene] = (0..<5).map { GuideScene.shortcut(.tng, $0) }
        return plain + pay + tng
    }
    var body: some View {
        let six: [GuideScene] = Array(Self.scenes.dropFirst(page * 6).prefix(6))
        VStack(spacing: 8) {
            ForEach(0..<3, id: \.self) { row in
                HStack(spacing: 8) {
                    ForEach(0..<2, id: \.self) { column in
                        let index: Int = row * 2 + column
                        if index < six.count { GuidePicture(scene: six[index], active: true) } else { Color.clear }
                    }
                }
            }
        }
        .padding(6)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
    }
}
struct PreviewScreens: View {
    let name: String
    @EnvironmentObject private var model: LedgerModel
    var body: some View {
        switch name {
        case "editor": Color(uiColor: .systemGroupedBackground).sheet(isPresented: .constant(true)) { ExpenseEditor(original: nil) }
        case "category": NavigationStack { CategoryPaymentsView(category: "餐饮", month: Date()) }
        case "year": NavigationStack { YearReviewView(month: Date()) }
        case "savings": NavigationStack { SavingsGoalsView() }
        case "health": NavigationStack { MoneyHealthView() }
        case "detail": NavigationStack { ExpenseDetailView(id: "tour-e8", embeddedInNavigation: true) }
        case "settings": SettingsView(onClose: {})
        case "opening": OpeningAnimationView(sound: false, ready: true) {}
        case "moons": PreviewMoons()
        case "review": NavigationStack { MonthlyReviewView(month: Date()) }
        case "fuel": NavigationStack { FuelSubsidyView() }
        case "upcoming": NavigationStack { UpcomingView(initialMonth: Date()) }
        case "compare": NavigationStack { SpendingComparisonView(month: Date()) }
        case "debts": NavigationStack { DebtPlannerView() }
        case "warranties": NavigationStack { WarrantiesView() }
        case "claims": NavigationStack { ReimbursementsView() }
        case "bills": RecurringView()
        case "forecast": NavigationStack { CashForecastView() }
        case "tax": NavigationStack { TaxReliefView() }
        case "friend": NavigationStack { FriendDetailView(key: "amy") }
        case "chong": NavigationStack { FriendDetailView(key: "chong wei") }
        case "ben": NavigationStack { FriendDetailView(key: "ben") }
        case "settle": NavigationStack { SettlementSelectionView(friend: "chong wei") }
        case "settleamy": NavigationStack { SettlementSelectionView(friend: "amy") }
        case "settlereview":
            if let plan = try? model.ledger.settlementPlan(friend: "chong wei", selected: Set(model.ledger.friendDebtItems.filter { friendKey($0.friend) == "chong wei" && $0.balance != 0 }.map(\.id)), payment: 10_000, date: Date()) {
                NavigationStack { SettlementReviewView(plan: plan, suggestedAccountID: "tour-maybank") }
            }
        case "friendspending": NavigationStack { FriendSpendingView(friend: "chong wei") }
        case "refund": NavigationStack { RefundFriendPaymentView(expenseID: "more-f5", shareID: "more-f5a") }
        case "splits": NavigationStack { SplitHistoryView() }
        case "repay":
            if let entry = model.expense(id: "tour-e8"), let share = entry.shares.first { RepaymentView(target: RepayTarget(expense: entry, share: share)) }
        case "detail2": NavigationStack { ExpenseDetailView(id: "tour-e6", embeddedInNavigation: true) }
        case "loan": Color(uiColor: .systemGroupedBackground).sheet(isPresented: .constant(true)) { NavigationStack { LendingEntryView(entryType: .constant("loan")) } }
        case "scan": NavigationStack { ReceiptScanView() }
        case "networth": NavigationStack { NetWorthView() }
        case "car": NavigationStack { CarCostsView() }
        case "ai": NavigationStack { AIFeaturesSettingsView() }
        case "notify": NavigationStack { NotificationSettingsView() }
        case "categories": NavigationStack { CategoriesView() }
        case "income": Color(uiColor: .systemGroupedBackground).sheet(isPresented: .constant(true)) { IncomeEditor() }
        case "account": NavigationStack { BankAccountDetail(accountID: UserDefaults.standard.string(forKey: "previewAccount") ?? "tour-maybank") }
        case "backup": BackupWelcomeView {}
        case "protect": NavigationStack { LedgerProtectionView() }
        case "recovery": LedgerRecoveryView(failure: "The data couldn’t be read because it isn’t in the correct format.")
        case "challenges": NavigationStack { ChallengesView() }
        case "inbox": NavigationStack { TNGInboxView() }
        case "incoming": NavigationStack { TNGIncomingView(id: "more-n2") }
        case "incomingrepay": NavigationStack { TNGIncomingView(id: "tour-n1", initialPurpose: "repayment") }
        case "notice": NavigationStack { FinancialNoticeReviewView(id: "more-n1") }
        case "noticeincome": NavigationStack { FinancialNoticeReviewView(id: "more-n2", initialPurpose: "income") }
        case "noticerefund": NavigationStack { FinancialNoticeReviewView(id: "more-n4", initialPurpose: "refund") }
        case "noticetwice": NavigationStack { FinancialNoticeReviewView(id: "more-n5") }
        case "noticeloan": NavigationStack { FinancialNoticeReviewView(id: "more-n1", initialPurpose: "loan") }
        case "rates": NavigationStack { RatesView() }
        case "backupdetails": BackupDetailsView()
        case "recorded": NavigationStack { TNGNoticeView(id: "more-n3") }
        case "allocate": NavigationStack { ReceiptAllocationView(noticeID: "more-n2") }
        case "netsettle": NavigationStack { NoticeNetSettlementView(noticeID: "more-n2", friend: "chong wei") }
        case "addaccount": Color(uiColor: .systemGroupedBackground).sheet(isPresented: .constant(true)) { BankAccountEditor() }
        case "editaccount": BankAccountEditor(original: model.ledger.bankAccounts.first)
        case "split": Color(uiColor: .systemGroupedBackground).sheet(isPresented: .constant(true)) { ExpenseEditor(original: nil, initialDraft: Expense(merchant: "Haidilao", cents: 15_600, date: Date(), category: "餐饮", shares: [Share(name: "Amy", cents: 5_200), Share(name: "Ben", cents: 4_000)]), startWithSplit: true) }
        case "splitnew": Color(uiColor: .systemGroupedBackground).sheet(isPresented: .constant(true)) { ExpenseEditor(original: nil, startWithSplit: true) }
        case "shopping": NavigationStack { ShoppingListView() }
        case "transfer": Color(uiColor: .systemGroupedBackground).sheet(isPresented: .constant(true)) { BankTransferEditor() }
        case "transferedit": Color(uiColor: .systemGroupedBackground).sheet(isPresented: .constant(true)) { BankTransferEditor(original: model.ledger.bankTransfers.first) }
        case "transferentry": Color(uiColor: .systemGroupedBackground).sheet(isPresented: .constant(true)) { NavigationStack { BankTransferForm(entryType: .constant("ownTransfer")) } }
        case "travel": NavigationStack { TravelBooksView() }
        case "taps": TapLab()
        case "guide": Color(uiColor: .systemGroupedBackground).sheet(isPresented: .constant(true)) { UsageGuideView().yuejiSheetSurface() }
        case "guidetopic": NavigationStack { GuideTopicPage(topic: GuideTopic.named(UserDefaults.standard.string(forKey: "previewTopic") ?? "expense") ?? GuideTopic.shortcut(.applePay), step: UserDefaults.standard.integer(forKey: "previewStep")) }
        case "guidewall": GuideWall(page: UserDefaults.standard.integer(forKey: "previewStep"))
        case "paysplit": Color(uiColor: .systemGroupedBackground).sheet(isPresented: .constant(true)) { ExpenseEditor(original: model.ledger.expenses.first { $0.id == "more-7" }, startWithSplit: true) }
        case "scanned": NavigationStack { ReceiptScanView(guideSection: 3) }
        case "settleentry": Color(uiColor: .systemGroupedBackground).sheet(isPresented: .constant(true)) { NavigationStack { ManualSettlementEntryView(entryType: .constant("settlement"), initialDate: Date()) } }
        case "received": Color(uiColor: .systemGroupedBackground).sheet(isPresented: .constant(true)) { NavigationStack { ManualReceiptEntryView(entryType: .constant("repayment"), initialDate: Date()) } }
        case "receivedincome": Color(uiColor: .systemGroupedBackground).sheet(isPresented: .constant(true)) { NavigationStack { ManualReceiptEntryView(entryType: .constant("income"), initialDate: Date()) } }
        case "receivedallowance": Color(uiColor: .systemGroupedBackground).sheet(isPresented: .constant(true)) { NavigationStack { ManualReceiptEntryView(entryType: .constant("allowance"), initialDate: Date()) } }
        case "returnmoney": NavigationStack { RefundFriendPaymentView() }
        case "billnew": Color(uiColor: .systemGroupedBackground).sheet(isPresented: .constant(true)) { RecurringEditor(original: nil) }
        case "noticefriend": NavigationStack { NoticeSettlementFriendView(noticeID: "more-n2") }
        case "flab": EffLab()
        case "entrynew": Color(uiColor: .systemGroupedBackground).sheet(isPresented: .constant(true)) { ExpenseEditor(original: nil) }
        case "about": SettingsView(guideDestination: "about")
        case "backups": SettingsView(guideDestination: "backup")
        case "duplicates", "duplicatesfull": NavigationStack { DuplicateReviewView() }
        case "screenshots": NavigationStack { TransactionScreenshotBatchView() }
        case "automation": NavigationStack { AutomationSetupView() }
        default: Text(name)
        }
    }
}
#endif

/// Why a line that starts with an f loses part of it: the same words in a page row, in a card's row and outside a list.
private struct EffLab: View {
    private let words: String = "Pick one and follow the pictures. Each takes a few taps. For friends, food and fuel, find a few of the first four."
    private let widths: [CGFloat] = [210, 250, 290, 330, 366]
    var body: some View {
        List {
            ForEach(widths, id: \.self) { width in
                Section {
                    Text(words).font(.subheadline).fixedSize(horizontal: false, vertical: true).frame(width: width, alignment: .leading).pageRow(top: 2, bottom: 2)
                }
            }
            Section {
                Text(words).font(.subheadline).frame(width: 290, alignment: .leading)
                Text(words).font(.subheadline).frame(width: 250, alignment: .leading)
            }
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Text(words).font(.subheadline).frame(width: 290, alignment: .leading)
                    Text(words).font(.subheadline).frame(width: 250, alignment: .leading)
                }
                .padding(.leading, 6).pageRow(top: 2, bottom: 2)
            }
        }
        .listSectionSpacing(4)
    }
}
