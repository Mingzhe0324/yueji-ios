import XCTest
import ActivityKit
@testable import YueJi

final class MoneyPlanningTests: XCTestCase {
    private func day(_ year: Int, _ month: Int, _ day: Int, hour: Int = 12) -> Date {
        Calendar.current.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    // MARK: Tax relief

    func testSubLimitsCapInsideTheirParentAndDefaultsFollowTheYear() throws {
        var ledger = Ledger()
        try ledger.saveTaxReliefClaim(TaxReliefClaim(year: 2026, category: "medical.dental", cents: 150_000, date: day(2026, 3, 1), title: "Braces"), replacing: nil)
        try ledger.saveTaxReliefClaim(TaxReliefClaim(year: 2026, category: "medical", cents: 950_000, date: day(2026, 4, 1), title: "Surgery"), replacing: nil)
        let medical = ledger.taxReliefLine(try XCTUnwrap(TaxRelief.category("medical")), year: 2026)
        XCTAssertEqual(medical.children.first(where: { $0.id == "medical.dental" })?.claimable, 100_000, "Dental is limited to RM1,000")
        XCTAssertEqual(medical.recorded, 1_100_000)
        XCTAssertEqual(medical.claimable, 1_000_000, "Medical as a whole is limited to RM10,000")
        XCTAssertEqual(medical.remaining, 0)
        XCTAssertEqual(ledger.taxReliefTotal(year: 2026), 1_000_000)
        XCTAssertEqual(ledger.taxReliefTotal(year: 2025), 0, "Claims count only in their own year")

        XCTAssertEqual(ledger.taxReliefLimit("medical.learning", year: 2025), 600_000)
        XCTAssertEqual(ledger.taxReliefLimit("medical.learning", year: 2026), 1_000_000)
        XCTAssertNil(ledger.taxReliefLimit("tourism", year: 2025), "The tourism relief did not exist for YA2025")
        XCTAssertEqual(ledger.taxReliefLimit("tourism", year: 2027), 100_000, "Later years reuse the latest known limits")
        XCTAssertFalse(ledger.taxReliefSummary(year: 2025).contains { $0.id == "tourism" })
        XCTAssertTrue(ledger.taxReliefSummary(year: 2026).contains { $0.id == "tourism" })
    }

    func testChangedLimitsApplyToOneYearAndCanBeReset() throws {
        var ledger = Ledger()
        try ledger.setTaxReliefLimit("lifestyle", year: 2026, cents: 300_000)
        XCTAssertEqual(ledger.taxReliefLimit("lifestyle", year: 2026), 300_000)
        XCTAssertEqual(ledger.taxReliefLimit("lifestyle", year: 2025), 250_000)
        try ledger.setTaxReliefLimit("lifestyle", year: 2026, cents: nil)
        XCTAssertEqual(ledger.taxReliefLimit("lifestyle", year: 2026), 250_000)
        XCTAssertThrowsError(try ledger.setTaxReliefLimit("unknown", year: 2026, cents: 100))
        XCTAssertThrowsError(try ledger.setTaxReliefLimit("lifestyle", year: 2026, cents: -1))
    }

    func testClaimsCannotExceedTheLinkedEntryOrUseUnknownReliefs() throws {
        var ledger = Ledger()
        let entry = Expense(merchant: "Decathlon", cents: 10_000, date: day(2026, 5, 2))
        ledger.expenses = [entry]
        var claim = TaxReliefClaim(year: 2026, category: "sports", cents: 6_000, date: entry.date, title: "Racket", expenseID: entry.id)
        try ledger.saveTaxReliefClaim(claim, replacing: nil)
        let second = TaxReliefClaim(year: 2026, category: "lifestyle", cents: 5_000, date: entry.date, title: "Book", expenseID: entry.id)
        XCTAssertThrowsError(try ledger.saveTaxReliefClaim(second, replacing: nil), "RM60 + RM50 is more than the RM100 entry")
        XCTAssertEqual(ledger.taxReliefClaims.count, 1, "A rejected save leaves the ledger unchanged")

        let stale = claim
        claim.cents = 4_000
        try ledger.saveTaxReliefClaim(claim, replacing: stale)
        XCTAssertThrowsError(try ledger.saveTaxReliefClaim(claim, replacing: stale), "An edit based on an old copy is refused")
        XCTAssertThrowsError(try TaxReliefClaim(year: 2026, category: "groceries", cents: 100, date: entry.date, title: "X").validate())
        XCTAssertThrowsError(try TaxReliefClaim(year: 2026, category: "sports", cents: 0, date: entry.date, title: "X").validate())
        try ledger.deleteTaxReliefClaim(claim)
        XCTAssertTrue(ledger.taxReliefClaims.isEmpty)
    }

    func testSuggestionsMatchWholeWordsInTheYearAndSkipClaimedEntries() throws {
        var ledger = Ledger()
        let sports = Expense(merchant: "Decathlon Bukit Jalil", cents: 8_900, date: day(2026, 2, 3))
        let books = Expense(merchant: "Popular Bookstore", cents: 4_500, date: day(2026, 2, 4))
        let groceries = Expense(merchant: "Mydin", cents: 3_000, date: day(2026, 2, 5))
        let lastYear = Expense(merchant: "Decathlon", cents: 1_000, date: day(2025, 12, 30))
        let dentist = Expense(merchant: "Klinik Pergigian Smile", cents: 20_000, date: day(2026, 2, 6))
        ledger.expenses = [sports, books, groceries, lastYear, dentist]
        let found = Dictionary(uniqueKeysWithValues: ledger.taxReliefSuggestions(year: 2026).map { ($0.expense.id, $0.category) })
        XCTAssertEqual(found[sports.id], "sports")
        XCTAssertEqual(found[books.id], "lifestyle")
        XCTAssertEqual(found[dentist.id], "medical.dental")
        XCTAssertNil(found[groceries.id])
        XCTAssertNil(found[lastYear.id])

        try ledger.saveTaxReliefClaim(TaxReliefClaim(year: 2026, category: "sports", cents: 8_900, date: sports.date, title: "Shoes", expenseID: sports.id), replacing: nil)
        let after = ledger.taxReliefSuggestions(year: 2026, dismissed: [books.id]).map(\.expense.id)
        XCTAssertFalse(after.contains(sports.id))
        XCTAssertFalse(after.contains(books.id))
    }

    func testSuggestionsJudgeTheShopNotTheStreetName() {
        // Street and area names never decide the relief; the shop does.
        XCTAssertNil(TaxRelief.match(merchant: "KFC-Jalan Universiti DT"), "A KFC drive-thru is a meal, not education")
        XCTAssertNil(TaxRelief.match(merchant: "7-Eleven Jalan Universiti"))
        XCTAssertNil(TaxRelief.match(merchant: "Restoran Nasi Kandar Universiti"), "Food never qualifies")
        XCTAssertNil(TaxRelief.match(merchant: "Starbucks Universiti Malaya"))
        XCTAssertNil(TaxRelief.match(merchant: "Gym Corner", kinds: ["餐饮"]), "The category the person kept counts")
        XCTAssertEqual(TaxRelief.match(merchant: "Decathlon Jalan Universiti")?.category, "sports")
        XCTAssertEqual(TaxRelief.match(merchant: "Taman Negara Kuala Tahan")?.category, "tourism", "An opening place word is the name itself")

        // A university name alone is not a fee; with a fee word it is.
        XCTAssertNil(TaxRelief.match(merchant: "Universiti Malaya Bookshop Cafe"))
        XCTAssertNil(TaxRelief.match(merchant: "UM"))
        XCTAssertEqual(TaxRelief.match(merchant: "Universiti Malaya", description: "Yuran semester 2")?.category, "educationSelf")
        XCTAssertEqual(TaxRelief.match(merchant: "UM", note: "学费")?.category, "educationSelf")

        // Transport only counts as EV charging; car insurance is not personal insurance.
        XCTAssertNil(TaxRelief.match(merchant: "Petronas Jalan Universiti"))
        XCTAssertNil(TaxRelief.match(merchant: "Grab", description: "Ride to Universiti Malaya for semester registration"))
        XCTAssertEqual(TaxRelief.match(merchant: "Shell Recharge")?.category, "greenHome")
        XCTAssertNil(TaxRelief.match(merchant: "Etiqa", description: "Motor insurance renewal"))
        XCTAssertEqual(TaxRelief.match(merchant: "Etiqa", description: "Medical card premium")?.category, "educationMedicalInsurance")
        XCTAssertEqual(TaxRelief.match(merchant: "Smile Clinic", note: "洗牙")?.category, "medical.dental")

        var ledger = Ledger()
        let kfc = Expense(merchant: "KFC-Jalan Universiti DT", cents: 1_890, date: day(2026, 3, 1))
        let fee = Expense(merchant: "Universiti Malaya", entryDescription: "Yuran pengajian sem 2", cents: 150_000, date: day(2026, 3, 2))
        ledger.expenses = [kfc, fee]
        let found = ledger.taxReliefSuggestions(year: 2026)
        XCTAssertEqual(found.map(\.expense.id), [fee.id])
        XCTAssertEqual(found.first?.keyword, "yuran pengajian")
    }

    func testReliefThemesCoverEveryReliefAndPartsFollowTheirParent() {
        for category in TaxRelief.categories {
            if let parent = category.parent { XCTAssertEqual(category.theme, TaxRelief.theme(of: parent)) }
        }
        XCTAssertEqual(TaxRelief.category("medical.dental")?.theme, .health)
        XCTAssertEqual(TaxRelief.category("educationSelf")?.theme, .education)
        XCTAssertEqual(TaxRelief.category("sports")?.theme, .lifestyle)
        XCTAssertEqual(TaxRelief.category("epf")?.theme, .savings)
    }

    func testReportListsClaimableAmountsAndRecords() throws {
        var ledger = Ledger()
        try ledger.saveTaxReliefClaim(TaxReliefClaim(year: 2026, category: "sports", cents: 120_000, date: day(2026, 1, 9), title: "Gym"), replacing: nil)
        let report = ledger.taxReliefReport(year: 2026)
        XCTAssertTrue(report.contains(money(100_000)), "The sports line shows the RM1,000 cap")
        XCTAssertTrue(report.contains("Gym"))
    }

    // MARK: Ledger storage

    func testNewRecordsSurviveBackupsAndOlderBackupsStillOpen() throws {
        var ledger = Ledger()
        try ledger.saveTaxReliefClaim(TaxReliefClaim(year: 2026, category: "epf", cents: 400_000, date: day(2026, 12, 1), title: "Payroll EPF"), replacing: nil)
        try ledger.setTaxReliefLimit("epf", year: 2026, cents: 450_000)
        try ledger.saveWarranty(WarrantyRecord(item: "Laptop", purchasedAt: day(2026, 1, 1), expiresAt: day(2028, 1, 1)), replacing: nil)
        try ledger.saveNetWorthItem(NetWorthItem(name: "ASB", group: .investment, cents: 1_000_000, updatedAt: day(2026, 12, 1)), replacing: nil)
        let data = try LocalStore.encode(ledger)
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
        let restored = try decoder.decode(Ledger.self, from: data).validated()
        XCTAssertEqual(restored.taxReliefClaims, ledger.taxReliefClaims)
        XCTAssertEqual(restored.taxReliefLimits, ["2026|epf": 450_000])
        XCTAssertEqual(restored.warranties, ledger.warranties)
        XCTAssertEqual(restored.netWorthItems, ledger.netWorthItems)

        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(Ledger())) as? [String: Any])
        for key in ["taxReliefClaims", "taxReliefLimits", "warranties", "netWorthItems"] { object.removeValue(forKey: key) }
        let old = try JSONDecoder().decode(Ledger.self, from: JSONSerialization.data(withJSONObject: object)).validated()
        XCTAssertTrue(old.taxReliefClaims.isEmpty && old.taxReliefLimits.isEmpty && old.warranties.isEmpty && old.netWorthItems.isEmpty)
    }

    // MARK: Warranties

    func testWarrantyRemindersFireBeforeTheEndAndOnlyInTheFuture() throws {
        let record = WarrantyRecord(item: "Washer", merchant: "Senheng", purchasedAt: day(2026, 1, 1), expiresAt: day(2027, 1, 1), remindDaysBefore: 30)
        try record.validate()
        let fire = try XCTUnwrap(record.reminderDate())
        XCTAssertEqual(Calendar.current.dateComponents([.year, .month, .day, .hour], from: fire), DateComponents(year: 2026, month: 12, day: 2, hour: 9))
        var ledger = Ledger(); ledger.warranties = [record]
        XCTAssertEqual(WarrantyReminders.plan(ledger, now: day(2026, 11, 1)).map(\.identifier), [WarrantyReminders.prefix + record.id])
        XCTAssertTrue(WarrantyReminders.plan(ledger, now: day(2026, 12, 3)).isEmpty)
        var silent = record; silent.remindDaysBefore = nil
        ledger.warranties = [silent]
        XCTAssertTrue(WarrantyReminders.plan(ledger, now: day(2026, 11, 1)).isEmpty)
        XCTAssertEqual(record.daysLeft(now: day(2026, 12, 25)), 7)

        var backwards = record; backwards.expiresAt = day(2025, 6, 1)
        XCTAssertThrowsError(try backwards.validate())
        var blank = record; blank.item = "  "
        XCTAssertThrowsError(try blank.validate())
    }

    // MARK: Net worth

    func testNetWorthAddsAccountsFriendsAndItemsButNotSavingsTwice() throws {
        var ledger = Ledger()
        ledger.bankAccounts = [BankAccount(name: "Maybank", openingCents: 50_000, openingDate: day(2026, 1, 1)),
                               BankAccount(name: "Card", openingCents: -20_000, openingDate: day(2026, 1, 1))]
        ledger.expenses = [Expense(merchant: "Dinner", cents: 10_000, date: day(2026, 2, 1), shares: [Share(name: "Ali", cents: 4_000)])]
        ledger.netWorthItems = [NetWorthItem(name: "ASB", group: .investment, cents: 100_000),
                                NetWorthItem(name: "PTPTN", group: .studyLoan, cents: 30_000)]
        ledger.savingsGoals = [SavingsGoal(name: "Trip", target: 100_000, entries: [SavingsEntry(cents: 20_000)])]
        let snapshot = ledger.netWorth()
        XCTAssertEqual(snapshot.accountTotal, 30_000)
        XCTAssertEqual(snapshot.setAside, 20_000)
        XCTAssertEqual(snapshot.assets, 50_000 + snapshot.owedToMe + 100_000)
        XCTAssertEqual(snapshot.liabilities, 20_000 + snapshot.iOwe + 30_000)
        XCTAssertEqual(snapshot.total, 30_000 + snapshot.owedToMe - snapshot.iOwe + 70_000, "Savings goals are inside accounts and are not added")
        XCTAssertThrowsError(try NetWorthItem(name: "", group: .cash, cents: 1).validate())
        XCTAssertTrue(NetWorthItem(name: "Old", group: .cash, cents: 1, updatedAt: day(2026, 1, 1)).isStale(now: day(2026, 6, 1)))
    }

    // MARK: Cash forecast

    func testForecastSubtractsTypicalSpendingAndAddsRegularIncome() throws {
        var ledger = Ledger()
        let account = BankAccount(name: "Maybank", openingCents: 100_000, openingDate: day(2026, 1, 1))
        ledger.bankAccounts = [account]
        ledger.expenses = [Expense(bankAccountID: account.id, merchant: "Groceries", cents: 12_000, date: day(2026, 6, 10))]
        ledger.incomes = [IncomeEntry(source: "Acme", cents: 300_000, date: day(2026, 4, 25)),
                          IncomeEntry(source: "Acme", cents: 310_000, date: day(2026, 5, 25))]
        let forecast = ledger.cashForecast(now: day(2026, 6, 20))
        XCTAssertEqual(forecast.start, 88_000)
        XCTAssertEqual(forecast.dailySpending, 200, "RM120 over the last 60 days is RM2 a day")
        XCTAssertEqual(forecast.days, 11, "20 to 30 June")
        XCTAssertEqual(forecast.income.map(\.cents), [300_000], "The smaller recent salary, to stay cautious")
        XCTAssertEqual(Calendar.current.component(.day, from: try XCTUnwrap(forecast.income.first).date), 25)
        XCTAssertEqual(forecast.end, 88_000 - 200 * 11 + 300_000)
        XCTAssertEqual(forecast.timeline.last?.balance, forecast.end)
        XCTAssertEqual(forecast.lowest?.balance, 87_000, "Lowest on the 24th, the day before salary")

        ledger.incomes.append(IncomeEntry(source: "Acme", cents: 300_000, date: day(2026, 6, 5)))
        XCTAssertTrue(ledger.cashForecast(now: day(2026, 6, 20)).income.isEmpty, "Already received this month")
    }

    // MARK: Parking Live Activity

    @MainActor func testParkingActivityShowsPlateAndSpotAndOnlyAValidPaidPeriod() {
        var session = ParkingSession()
        session.startedAt = day(2026, 6, 1, hour: 10)
        session.plate = "WXY 1234"; session.bay = "118"; session.name = "Mid Valley"
        session.paidUntil = day(2026, 6, 1, hour: 12); session.paidCents = 300
        let attributes = ParkingLiveActivity.attributes(for: session)
        XCTAssertEqual(attributes.title, "Mid Valley")
        XCTAssertEqual(attributes.detail, "WXY 1234 · 118")
        XCTAssertEqual(attributes.sessionID, session.id)
        let content = ParkingLiveActivity.content(for: session)
        XCTAssertEqual(content.state.paidRange, session.startedAt...day(2026, 6, 1, hour: 12))
        XCTAssertEqual(content.staleDate, session.paidUntil, "The activity turns stale when the paid time ends")
        XCTAssertEqual(content.state.paidText, money(300))

        session.paidUntil = day(2026, 6, 1, hour: 9)
        XCTAssertNil(ParkingLiveActivity.state(for: session).paidUntil, "A paid time before the start is never drawn")
        session.endedAt = day(2026, 6, 1, hour: 11)
        XCTAssertNil(ParkingLiveActivity.content(for: session).staleDate)
    }
}
