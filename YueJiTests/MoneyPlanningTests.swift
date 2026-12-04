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

    func testSuggestionsCoverEveryKindOfReliefButStaySensible() {
        XCTAssertEqual(TaxRelief.match(merchant: "Unifi")?.category, "lifestyle", "Your own internet bill")
        XCTAssertEqual(TaxRelief.match(merchant: "Apple Store", note: "iPhone 17")?.category, "lifestyle")
        XCTAssertNil(TaxRelief.match(merchant: "Apple Store", note: "AirPods"), "Accessories are not the device")
        XCTAssertEqual(TaxRelief.match(merchant: "KPJ Damansara Specialist Hospital")?.category, "medical")
        XCTAssertEqual(TaxRelief.match(merchant: "Watsons", note: "Blood pressure monitor")?.category, "medical.checkup")
        XCTAssertEqual(TaxRelief.match(merchant: "Tadika Ceria")?.category, "childcare")
        XCTAssertEqual(TaxRelief.match(merchant: "Gentari", kinds: ["交通"])?.category, "greenHome")
        XCTAssertEqual(TaxRelief.match(merchant: "ABC Sdn Bhd", kinds: ["Gym"])?.category, "sports", "A category the person made counts")

        // A parent's medical costs go to the parents' relief.
        XCTAssertEqual(TaxRelief.match(merchant: "Pathlab", note: "Blood test for mum")?.category, "parentsMedical.checkup")
        XCTAssertEqual(TaxRelief.match(merchant: "KPJ Ipoh", note: "爸爸手术")?.category, "parentsMedical")
        XCTAssertEqual(TaxRelief.match(merchant: "Klinik Pergigian Smile", note: "Scaling for mum")?.category, "parentsMedical")

        // Insurers sell both covers: medical unless the payment says life.
        XCTAssertEqual(TaxRelief.match(merchant: "Great Eastern")?.category, "educationMedicalInsurance")
        XCTAssertEqual(TaxRelief.match(merchant: "Great Eastern", description: "Life policy premium")?.category, "lifeInsurance")

        // Look-alikes that don't qualify.
        XCTAssertEqual(TaxRelief.match(merchant: "PTPTN", description: "SSPN simpanan")?.category, "sspn")
        XCTAssertNil(TaxRelief.match(merchant: "PTPTN", description: "Bayaran balik pinjaman"), "A study loan repayment is not SSPN savings")
        XCTAssertNil(TaxRelief.match(merchant: "ABC Tuition Centre", description: "Tuition fee March"), "A child's tuition centre is not your own education")
        XCTAssertNil(TaxRelief.match(merchant: "Sports Toto"), "A lottery is not a sport")
        XCTAssertNil(TaxRelief.match(merchant: "Decathlon", note: "running shoes"), "Sports shoes don't qualify")
    }

    func testReceiptsAreJudgedItemByItemAndLearnFromThePerson() throws {
        var ledger = Ledger()
        var receipt = Expense(merchant: "Decathlon Bukit Jalil", cents: 30_000, date: day(2026, 6, 1))
        receipt.items = [ExpenseItem(name: "Badminton racket", cents: 20_000, category: "购物"),
                         ExpenseItem(name: "Running shoes", cents: 10_000, category: "购物")]
        let gym = Expense(merchant: "ABC Wellness Sdn Bhd", cents: 15_000, date: day(2026, 6, 2))
        ledger.expenses = [receipt, gym]
        let first = ledger.taxReliefSuggestions(year: 2026)
        XCTAssertEqual(first.map(\.category), ["sports"], "No word marks the gym yet")
        XCTAssertEqual(first.first?.cents, 20_000, "The shoes are left out")
        XCTAssertEqual(first.first?.items, ["Badminton racket"])
        XCTAssertEqual(first.first?.title, "Decathlon Bukit Jalil · Badminton racket")

        // A shop the person claimed is suggested for that relief again, with no matching word.
        try ledger.saveTaxReliefClaim(TaxReliefClaim(year: 2026, category: "sports", cents: 15_000, date: gym.date, title: "Gym", expenseID: gym.id), replacing: nil)
        let nextMonth = Expense(merchant: "ABC Wellness Sdn Bhd", cents: 15_000, date: day(2026, 7, 2))
        ledger.expenses.append(nextMonth)
        let learned = ledger.taxReliefSuggestions(year: 2026).first { $0.expense.id == nextMonth.id }
        XCTAssertEqual(learned?.category, "sports")
        XCTAssertEqual(learned?.learned, true)

        // Add all records every suggestion in one save; removing the returned ids undoes it.
        let before = ledger.taxReliefTotal(year: 2026)
        let ids = try ledger.addTaxReliefSuggestions(year: 2026, dismissed: [])
        XCTAssertEqual(ids.count, 2)
        XCTAssertTrue(ledger.taxReliefSuggestions(year: 2026).isEmpty, "Claimed parts are not suggested again")
        XCTAssertEqual(ledger.taxReliefTotal(year: 2026), 50_000)
        ledger.removeTaxReliefClaims(ids: Set(ids))
        XCTAssertEqual(ledger.taxReliefTotal(year: 2026), before)
    }

    func testTwoDismissalsAtOneShopStopItsSuggestions() {
        var ledger = Ledger()
        let a = Expense(merchant: "Popular Bookstore", cents: 2_000, date: day(2026, 1, 5))
        let b = Expense(merchant: "Popular Bookstore", cents: 3_000, date: day(2026, 2, 5))
        let c = Expense(merchant: "Popular Bookstore", cents: 4_000, date: day(2026, 3, 5))
        ledger.expenses = [a, b, c]
        XCTAssertEqual(ledger.taxReliefSuggestions(year: 2026, dismissed: [a.id + "|lifestyle"]).map(\.expense.id), [c.id, b.id])
        XCTAssertTrue(ledger.taxReliefSuggestions(year: 2026, dismissed: [a.id, b.id + "|lifestyle"]).isEmpty)
    }

    func testAddAllGainAndRoomRespectLimits() throws {
        var ledger = Ledger()
        let phone = Expense(merchant: "Apple Store", entryDescription: "iPhone", cents: 400_000, date: day(2026, 4, 1))
        let books = Expense(merchant: "Kinokuniya", cents: 10_000, date: day(2026, 4, 2))
        ledger.expenses = [phone, books]
        let suggestions = ledger.taxReliefSuggestions(year: 2026)
        XCTAssertEqual(suggestions.reduce(0) { $0 + $1.cents }, 410_000)
        XCTAssertEqual(ledger.taxReliefGain(suggestions, year: 2026), 250_000, "Lifestyle stops at RM2,500")
        XCTAssertEqual(ledger.taxReliefRoom("lifestyle", year: 2026), 250_000)
        _ = try ledger.addTaxReliefSuggestions(year: 2026, dismissed: [], category: "lifestyle")
        XCTAssertEqual(ledger.taxReliefRoom("lifestyle", year: 2026), 0)
        XCTAssertEqual(ledger.taxReliefRoom("medical.dental", year: 2026), 100_000, "A sub-limit also counts its parent's room")
    }

    func testAIAnswersFillGapsButTheFixedRulesStillApply() {
        var ledger = Ledger()
        let course = Expense(merchant: "Jom Belajar Academy", cents: 30_000, date: day(2026, 8, 1))
        let lunch = Expense(merchant: "Restoran Jom Makan", cents: 2_000, date: day(2026, 8, 2))
        var shoes = Expense(merchant: "Sole Studio", cents: 25_000, date: day(2026, 8, 3))
        shoes.note = "running shoes"
        let books = Expense(merchant: "Kinokuniya", cents: 5_000, date: day(2026, 8, 4))
        ledger.expenses = [course, lunch, shoes, books]
        // Only payments no rule covers are sent, never food, and never an amount.
        let candidates = ledger.taxReliefAICandidates(year: 2026, dismissed: [], answered: [])
        XCTAssertEqual(Set(candidates.map(\.fingerprint)), [TaxRelief.fingerprint(course), TaxRelief.fingerprint(shoes)])
        XCTAssertFalse(candidates.contains { $0.prompt.contains("300") || $0.prompt.contains("250") })
        let answers = [TaxRelief.fingerprint(course): "lifestyle", TaxRelief.fingerprint(shoes): "sports"]
        let found = ledger.taxReliefSuggestions(year: 2026, ai: answers)
        XCTAssertEqual(found.first { $0.expense.id == course.id }?.byAI, true)
        XCTAssertNil(found.first { $0.expense.id == shoes.id }, "Sports shoes stay out whatever the AI says")
        XCTAssertEqual(found.first { $0.expense.id == books.id }?.byAI, false, "Rules come first")
        XCTAssertTrue(ledger.taxReliefAICandidates(year: 2026, dismissed: [], answered: Set(answers.keys)).isEmpty, "Each wording is asked once")
        XCTAssertEqual(ledger.taxReliefPaymentCount(year: 2026), 4)
    }

    func testTaxEstimateUsesResidentRatesRebateAndSharedLimits() throws {
        XCTAssertEqual(MalaysianTax.tax(chargeable: 5_000_000), 150_000, "RM1,500 on RM50,000")
        XCTAssertEqual(MalaysianTax.tax(chargeable: 10_000_000), 940_000, "RM9,400 on RM100,000")
        XCTAssertEqual(MalaysianTax.payable(chargeable: 3_500_000).payable, 20_000, "RM600 less the RM400 rebate")
        XCTAssertEqual(MalaysianTax.payable(chargeable: 3_500_100).rebate, 0)
        var ledger = Ledger()
        try ledger.saveTaxReliefClaim(TaxReliefClaim(year: 2026, category: "lifestyle", cents: 250_000, date: day(2026, 3, 1), title: "Laptop"), replacing: nil)
        try ledger.saveTaxReliefClaim(TaxReliefClaim(year: 2026, category: "epf", cents: 100_000, date: day(2026, 3, 1), title: "i-Saraan"), replacing: nil)
        var inputs = TaxEstimateInputs()
        inputs.income = 7_200_000; inputs.epf = 792_000; inputs.pcb = 200_000
        let estimate = ledger.taxEstimate(year: 2026, inputs: inputs)
        // RM9,000 individual + RM2,500 lifestyle + EPF capped at RM4,000 (RM7,920 from salary + RM1,000 voluntary).
        XCTAssertEqual(estimate.reliefs, 1_550_000)
        XCTAssertEqual(estimate.chargeable, 5_650_000)
        XCTAssertEqual(estimate.payable, 221_500, "RM1,500 + 11% of RM6,500")
        XCTAssertEqual(estimate.balance, 21_500)
        XCTAssertEqual(estimate.marginalRate, 11)
        XCTAssertEqual(estimate.savedByTracked, 27_500, "The RM2,500 lifestyle relief at 11%; voluntary EPF adds nothing over the cap")
    }

    func testRecentDevicePurchasesSuggestAWarrantyOnce() throws {
        var ledger = Ledger()
        let now = day(2026, 12, 1)
        let phone = Expense(merchant: "Machines", entryDescription: "iPhone 17", cents: 459_900, date: day(2026, 11, 20))
        let bill = Expense(merchant: "Maxis", entryDescription: "Postpaid phone bill", cents: 15_000, date: day(2026, 11, 21))
        let cable = Expense(merchant: "Machines", entryDescription: "USB-C cable", cents: 12_900, date: day(2026, 11, 22))
        let old = Expense(merchant: "Senheng", entryDescription: "Fridge", cents: 199_900, date: day(2025, 6, 1))
        var receipt = Expense(merchant: "AEON", cents: 120_000, date: day(2026, 10, 5))
        receipt.items = [ExpenseItem(name: "Air fryer", cents: 39_900, category: "购物"), ExpenseItem(name: "Groceries", cents: 80_100, category: "购物")]
        ledger.expenses = [phone, bill, cable, old, receipt]
        let found = ledger.warrantySuggestions(now: now)
        XCTAssertEqual(found.map(\.expense.id), [phone.id, receipt.id], "Bills, accessories and old purchases are left out")
        XCTAssertEqual(found.map(\.item), ["iPhone 17", "Air fryer"])
        try ledger.saveWarranty(WarrantyRecord(item: "iPhone 17", purchasedAt: phone.date, expiresAt: day(2027, 11, 20), expenseID: phone.id), replacing: nil)
        XCTAssertTrue(ledger.warrantySuggestions(now: now, dismissed: [receipt.id]).isEmpty, "A linked or hidden purchase is not suggested again")
    }

    // MARK: Widget, charge watch and monthly review

    func testWidgetSnapshotSpreadsWhatIsLeftOverTheRemainingDays() {
        let now = day(2026, 6, 21, hour: 10)
        var snapshot = BudgetSnapshot(month: BudgetSnapshot.monthKey(now), day: Calendar.current.startOfDay(for: now), budget: 300_000, spent: 202_000,
                                      todaySpent: 2_000, language: "en", hidden: false, updatedAt: now)
        XCTAssertEqual(BudgetSnapshot.daysLeft(at: now), 10, "June 21 to 30")
        XCTAssertEqual(snapshot.todayLeft(at: now), 8_000, "RM1,000 left this morning over 10 days is RM100, less RM20 spent today")
        XCTAssertEqual(snapshot.monthLeft(at: now), 98_000)
        let tomorrow = day(2026, 6, 22, hour: 8)
        XCTAssertEqual(snapshot.spentToday(at: tomorrow), 0)
        XCTAssertEqual(snapshot.todayLeft(at: tomorrow), 98_000 / 9, "A new day starts from what is left, over the 9 days to come")
        XCTAssertNil(snapshot.todayLeft(at: day(2026, 7, 1)), "A new month needs the app's figures")
        snapshot.budget = 0
        XCTAssertNil(snapshot.todayLeft(at: now))
        XCTAssertEqual(snapshot.spentToday(at: now), 2_000)
    }

    func testChargeWatchFindsDoubleChargesFeesAndForeignMarkups() {
        var ledger = Ledger()
        let now = day(2026, 9, 20, hour: 18)
        var first = Expense(merchant: "Uniqlo KLCC", cents: 12_900, date: day(2026, 9, 20, hour: 15))
        first.source = "TNG"
        var second = Expense(merchant: "Uniqlo KLCC", cents: 12_900, date: day(2026, 9, 20, hour: 15).addingTimeInterval(240))
        second.source = "TNG"
        let fee = Expense(merchant: "Maybank", entryDescription: "Annual fee credit card", cents: 25_000, date: day(2026, 9, 18))
        let tuition = Expense(merchant: "Universiti Malaya", entryDescription: "Yuran pengajian", cents: 150_000, date: day(2026, 9, 17))
        let service = Expense(merchant: "Restoran Nasi Kandar", entryDescription: "service charge", cents: 3_000, date: day(2026, 9, 16))
        var online = Expense(merchant: "Amazon", cents: 47_000, date: day(2026, 9, 15))
        online.foreign = ForeignAmount(currency: "USD", minor: 10_000, quote: RateQuote(value: 4.7, date: day(2026, 9, 15), source: "Manual"))
        ledger.rates["USD"] = RateQuote(value: 4.5, date: day(2026, 9, 14), source: "Frankfurter")
        ledger.expenses = [first, second, fee, tuition, service, online]
        let found = ChargeWatch.findings(ledger, now: now, includePriceRises: false)
        XCTAssertEqual(Set(found.map(\.kind)), [.duplicate, .fee, .foreignMarkup])
        XCTAssertEqual(found.filter { $0.kind == .fee }.map(\.expenseID), [fee.id], "University fees and a restaurant's service charge are not bank fees")
        XCTAssertEqual(ChargeWatch.markup(online, rates: ledger.rates) ?? 0, 4.7 / 4.5 - 1, accuracy: 0.0001)
        XCTAssertTrue(ChargeWatch.findings(ledger, now: now, dismissed: Set(found.map(\.id)), includePriceRises: false).isEmpty, "Marked fine stays hidden")
        XCTAssertTrue(ChargeWatch.findings(ledger, now: day(2026, 12, 20), includePriceRises: false).isEmpty, "The list looks back 60 days")
    }

    func testMonthlyReviewComparesTheMonthAndCountsQuietDays() {
        var ledger = Ledger()
        var breakfast = Expense(merchant: "Nasi Lemak Wanjo", cents: 3_000, date: day(2026, 10, 3)); breakfast.category = "餐饮"
        var dinner = Expense(merchant: "Nasi Lemak Wanjo", cents: 2_000, date: day(2026, 10, 3, hour: 19)); dinner.category = "餐饮"
        var petrol = Expense(merchant: "Petronas", cents: 10_000, date: day(2026, 10, 10)); petrol.category = "交通"
        var before = Expense(merchant: "Petronas", cents: 8_000, date: day(2026, 9, 12)); before.category = "交通"
        ledger.expenses = [breakfast, dinner, petrol, before]
        ledger.incomes = [IncomeEntry(source: "Salary", cents: 400_000, date: day(2026, 10, 25))]
        let review = ledger.monthlyReview(day(2026, 10, 15), now: day(2026, 11, 2))
        XCTAssertEqual(review.spent, 15_000)
        XCTAssertEqual(review.previous, 8_000)
        XCTAssertEqual(review.usual, 8_000, "Only months with spending count toward usual")
        XCTAssertEqual(review.income, 400_000)
        XCTAssertEqual(review.days, 31)
        XCTAssertEqual(review.quietDays, 29, "Spending only on the 3rd and the 10th")
        XCTAssertEqual(review.categories.first?.id, "交通")
        XCTAssertEqual(review.biggestRise?.id, "餐饮", "RM50 of food against none the month before beats RM20 more petrol")
        XCTAssertEqual(review.merchants.first { $0.name == "Nasi Lemak Wanjo" }?.count, 2)
        XCTAssertEqual(review.largest.first?.id, petrol.id)
        XCTAssertTrue(review.facts.contains("Days without spending: 29 of 31"))
        let previous = MonthlyReviewReminder.previousMonth(now: day(2026, 1, 15))
        XCTAssertEqual(Calendar.current.component(.year, from: previous), 2025)
        XCTAssertEqual(Calendar.current.component(.month, from: previous), 12)
    }

    func testFilingRemindersComeWhenEFilingOpensAndBeforeItCloses() {
        let plan = TaxFilingReminders.plan(now: day(2027, 4, 10))
        XCTAssertEqual(plan.map(\.identifier), ["yueji.taxfiling.2026.due", "yueji.taxfiling.2027.open", "yueji.taxfiling.2027.due"])
        XCTAssertEqual(plan.first?.components.month, 5)
        XCTAssertEqual(plan.first?.components.year, 2027)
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
