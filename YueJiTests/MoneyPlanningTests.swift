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

    func testAIAnswersAreReadByNumberAndLeftOutPaymentsStayOpen() {
        let answers = [TaxReliefAIAnswer(number: 2, relief: " lifestyle "), TaxReliefAIAnswer(number: 3, relief: "none"),
                       TaxReliefAIAnswer(number: 4, relief: "holiday"), TaxReliefAIAnswer(number: 9, relief: "lifestyle"),
                       TaxReliefAIAnswer(number: 0, relief: "lifestyle"), TaxReliefAIAnswer(number: 2, relief: "medical")]
        let read = TaxRelief.readAIAnswers(answers, count: 4, reliefs: ["lifestyle", "medical"])
        XCTAssertNil(read[0], "A payment the model left out is not an answer")
        XCTAssertEqual(read[1], "lifestyle", "The first answer for a number counts")
        XCTAssertEqual(read[2], "")
        XCTAssertEqual(read[3], "", "A relief that was not offered counts as none")
    }

    @MainActor func testTaxReliefScanAsksInBatchesAndKeepsOnlyRealAnswers() async {
        let suite = "test-tax-scan-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let candidates = (1...10).map { TaxReliefAICandidate(fingerprint: "shop " + String($0), prompt: "shop: Shop " + String($0)) }
        var batches: [[String]] = []
        let scan = TaxReliefScan(defaults: defaults) { prompts, reliefs in
            XCTAssertEqual(reliefs, ["lifestyle"])
            batches.append(prompts)
            if batches.count == 2 { throw CloudFailure.invalidResponse }
            var answers: [String?] = Array(repeating: "", count: prompts.count)
            answers[0] = "lifestyle"
            answers[1] = nil
            return answers
        }
        scan.start(candidates, reliefs: ["lifestyle"], quiet: false)
        XCTAssertTrue(scan.running)
        await scan.finished()
        XCTAssertEqual(batches.map(\.count), [TaxReliefScan.batchSize, 2])
        XCTAssertFalse(scan.running)
        XCTAssertEqual(scan.checked, TaxReliefScan.batchSize, "The failed batch is not counted as checked")
        XCTAssertNotNil(scan.message, "A visible check reports the failure")
        XCTAssertEqual(scan.verdicts["shop 1"], "lifestyle")
        XCTAssertNil(scan.verdicts["shop 2"], "The payment the model left out is asked about again")
        XCTAssertEqual(scan.verdicts["shop 3"], "")
        XCTAssertEqual(scan.verdicts.count, TaxReliefScan.batchSize - 1)

        // Answers survive a relaunch, and the next check asks only about what is still open.
        var asked: [String] = []
        let next = TaxReliefScan(defaults: defaults) { prompts, _ in
            asked += prompts
            throw CloudFailure.invalidResponse
        }
        XCTAssertEqual(next.verdicts, scan.verdicts)
        let open = candidates.filter { next.verdicts[$0.fingerprint] == nil }
        XCTAssertEqual(open.map(\.fingerprint), ["shop 2", "shop 9", "shop 10"])
        next.start(open, reliefs: ["lifestyle"], quiet: true)
        await next.finished()
        XCTAssertEqual(asked, ["shop: Shop 2", "shop: Shop 9", "shop: Shop 10"])
        XCTAssertNil(next.message, "A quiet check started by opening the screen stays silent")
    }

    @MainActor func testStoppedTaxReliefScanDoesNotTouchTheNextOne() async {
        let suite = "test-tax-scan-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let scan = TaxReliefScan(defaults: defaults) { prompts, _ in
            // The first check hangs until it is stopped.
            if prompts == ["shop: First"] { try await Task.sleep(for: .seconds(30)) }
            return Array(repeating: "lifestyle", count: prompts.count)
        }
        let first = [TaxReliefAICandidate(fingerprint: "first", prompt: "shop: First")]
        let second = [TaxReliefAICandidate(fingerprint: "second", prompt: "shop: Second")]
        scan.start(first, reliefs: ["lifestyle"], quiet: false)
        await Task.yield()
        scan.cancel()
        XCTAssertFalse(scan.running)
        scan.start(second, reliefs: ["lifestyle"], quiet: false)
        await scan.finished()
        XCTAssertEqual(scan.verdicts, ["second": "lifestyle"], "The stopped check saves nothing")
        XCTAssertNil(scan.message, "Stopping is not reported as a failure")
        XCTAssertFalse(scan.running)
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

    func testARunningMonthIsComparedWithTheSameDaysOfTheMonthBefore() {
        var ledger = Ledger()
        var early = Expense(merchant: "Petronas", cents: 3_000, date: day(2026, 9, 2)); early.category = "交通"
        var late = Expense(merchant: "Ikea", cents: 90_000, date: day(2026, 9, 20)); late.category = "购物"
        var now = Expense(merchant: "Petronas", cents: 5_000, date: day(2026, 10, 1)); now.category = "交通"
        ledger.expenses = [early, late, now]
        let running = ledger.monthlyReview(day(2026, 10, 1), now: day(2026, 10, 3))
        XCTAssertTrue(running.running)
        XCTAssertEqual(running.previous, 3_000, "Only the first three days of September")
        XCTAssertEqual(running.usual, 93_000, "A usual month is a whole one")
        XCTAssertEqual(running.categories.first?.previous, 3_000)
        XCTAssertEqual(running.merchants.first?.category, "交通")
        XCTAssertTrue(MonthComparison.words(spent: running.spent, previous: running.previous, running: true).contains(money(2_000)))
        let over = ledger.monthlyReview(day(2026, 10, 1), now: day(2026, 11, 2))
        XCTAssertFalse(over.running)
        XCTAssertEqual(over.previous, 93_000)
        let september = OverviewSnapshot(ledger: ledger, month: day(2026, 9, 1))
        XCTAssertEqual(september.spending(firstDays: 3, of: day(2026, 9, 1)).personal, 3_000)
        XCTAssertEqual(september.spending(firstDays: 3, of: day(2026, 9, 1)).categories, ["交通": 3_000])
        XCTAssertEqual(september.spending(firstDays: 31, of: day(2026, 9, 1)).personal, september.personal)
        // The 31st has no day of its own in a shorter month before: all of it counts, and nothing of this month.
        var last = Expense(merchant: "Grab", cents: 700, date: day(2026, 12, 1)); last.category = "交通"
        ledger.expenses.append(last)
        XCTAssertEqual(ledger.monthlyReview(day(2026, 12, 1), now: day(2026, 12, 31)).previous, 0)
    }

    // MARK: Money health and fuel subsidy

    func testMoneyHealthScoresBudgetSavingSafetyNetAndDebt() {
        var ledger = Ledger()
        // September to November: RM2,000 spent a month against a RM2,500 budget, RM5,000 salary a month.
        for month in 9...11 {
            ledger.budgets[monthKey(day(2026, month, 1))] = 250_000
            ledger.expenses.append(Expense(merchant: "Groceries", cents: 200_000, date: day(2026, month, 15)))
            ledger.incomes.append(IncomeEntry(source: "Salary", cents: 500_000, date: day(2026, month, 25)))
        }
        ledger.expenses.append(Expense(merchant: "Sofa", cents: 100_000, date: day(2026, 11, 20)))
        ledger.netWorthItems = [NetWorthItem(name: "Savings", group: .cash, cents: 1_200_000), NetWorthItem(name: "Card", group: .creditCard, cents: 100_000)]
        let health = ledger.moneyHealth(now: day(2026, 12, 10))
        let parts = Dictionary(uniqueKeysWithValues: health.parts.map { ($0.kind, $0) })
        XCTAssertEqual(parts[.budget]?.score, 66, "November went over budget")
        XCTAssertEqual(parts[.saving]?.score, 100, "Keeping over a fifth of income scores full")
        XCTAssertEqual(parts[.safetyNet]?.score, 86, "RM12,000 covers about 5.1 months of RM2,333")
        XCTAssertEqual(parts[.debt]?.score, 80, "RM1,000 on a card is a fifth of a month's income")
        XCTAssertEqual(health.score, 83)
        XCTAssertNil(Ledger().moneyHealth(now: day(2026, 12, 10)).score, "Nothing recorded, nothing to score")
    }

    func testFuelQuotaCountsStationPaymentsUntilTheQuotaThenTheMarketPrice() {
        var ledger = Ledger()
        var first = Expense(merchant: "Petronas Jalan Ampang", cents: 9_950, date: day(2026, 10, 2)); first.category = "交通"
        var second = Expense(merchant: "Shell Bangsar", cents: 13_930, date: day(2026, 10, 9)); second.category = "交通"
        var third = Expense(merchant: "Petron Cheras", cents: 9_470, date: day(2026, 10, 20)); third.category = "交通"
        var ev = Expense(merchant: "Shell Recharge", cents: 3_000, date: day(2026, 10, 5)); ev.category = "交通"
        var shop = Expense(merchant: "Petronas Kedai Mesra", cents: 1_200, date: day(2026, 10, 6)); shop.category = "交通"
        var friend = Expense(merchant: "Caltex Kepong", cents: 5_000, date: day(2026, 10, 7)); friend.category = "交通"; friend.paidByFriend = "Ali"
        var premium = Expense(merchant: "Shell", entryDescription: "V-Power Racing", cents: 8_000, date: day(2026, 10, 8)); premium.category = "交通"
        ledger.expenses = [first, second, third, ev, shop, friend, premium]
        let summary = FuelSubsidy.month(ledger, month: day(2026, 10, 15), now: day(2026, 10, 25), quota: 150, subsidisedPrice: 1.99, marketPrice: .some(3.50))
        XCTAssertEqual(summary.fills.map(\.expense.id), [first.id, second.id, third.id], "EV charging, the shop, a friend's payment and RON97 don't count")
        XCTAssertEqual(summary.used, 150, accuracy: 0.001, "50 L + 70 L, then 30 L up to the quota")
        XCTAssertEqual(summary.over, 10, accuracy: 0.001, "The rest of the third fill-up at the market price")
        XCTAssertEqual(summary.left, 0, accuracy: 0.001)
        XCTAssertEqual(summary.saved, 22_650, "150 L at RM1.51 less than the market price")
        XCTAssertEqual(summary.daysPassed, 25)
        XCTAssertEqual(FuelSubsidy.quota(for: day(2026, 6, 1), setting: 300), 200, "The standard quota was 200 L from April to August 2026")
        XCTAssertEqual(FuelSubsidy.quota(for: day(2026, 10, 1), setting: 300), 300)
        XCTAssertEqual(FuelSubsidy.quota(for: day(2026, 6, 1), setting: 800), 800)
    }

    // MARK: e-Invoice, car costs, prices, challenges and debts

    func testEInvoiceQRCodesMustBeMyInvoisLinks() {
        let link = EInvoice.parse("https://myinvois.hasil.gov.my/F9D425P6DS7D8IU9EJE7VG8EK1/share/ABCDEFG1234567890")
        XCTAssertEqual(link?.documentID, "F9D425P6DS7D8IU9EJE7VG8EK1")
        XCTAssertNotNil(EInvoice.parse("https://preprod.myinvois.hasil.gov.my/ABC123/share/XYZ"))
        XCTAssertNil(EInvoice.parse("https://myinvois.hasil.gov.my.evil.com/ABC/share/XYZ"), "Only LHDN's own site")
        XCTAssertNil(EInvoice.parse("http://myinvois.hasil.gov.my/ABC/share/XYZ"))
        XCTAssertNil(EInvoice.parse("https://myinvois.hasil.gov.my/ABC"))
        XCTAssertNil(EInvoice.parse("hello"))
        var claim = TaxReliefClaim(year: 2026, category: "lifestyle", cents: 100, date: day(2026, 1, 2), title: "Book")
        claim.eInvoice = "https://example.com/x"
        XCTAssertThrowsError(try claim.validate())
        claim.eInvoice = link?.url
        XCTAssertNoThrow(try claim.validate())
    }

    func testCarCostsSortPaymentsIntoKinds() {
        func kind(_ merchant: String, _ description: String? = nil) -> CarCostKind? {
            CarCosts.kind(Expense(merchant: merchant, entryDescription: description, cents: 5_000, date: day(2026, 3, 1)))
        }
        XCTAssertEqual(kind("Petronas Jalan Ampang"), .fuel)
        XCTAssertEqual(kind("Shell Recharge"), .fuel, "EV charging is the car's energy too")
        XCTAssertEqual(kind("PLUS Malaysia", "Toll"), .toll)
        XCTAssertEqual(kind("Smart Selangor Parking"), .parking)
        XCTAssertEqual(kind("MyEG", "Road tax renewal"), .insurance)
        XCTAssertEqual(kind("Bengkel Ah Seng", "Car service"), .upkeep)
        XCTAssertNil(kind("Grab", "Ride to KLCC"), "A ride is not running a car")
        XCTAssertNil(kind("Petronas Kedai Mesra"), "The station shop is not fuel")
        XCTAssertNil(kind("Restoran R&R Lebuhraya"), "A highway restaurant is food")
        var ledger = Ledger()
        ledger.expenses = [Expense(merchant: "Petronas", cents: 10_000, date: day(2026, 3, 2)),
                           Expense(merchant: "Touch n Go", entryDescription: "Toll PLUS", cents: 2_000, date: day(2026, 3, 3))]
        let months = CarCosts.months(ledger, count: 2, now: day(2026, 3, 20))
        XCTAssertEqual(months.count, 2)
        XCTAssertEqual(months.last?.total, 12_000)
        XCTAssertEqual(months.last?.totals[.toll], 2_000)
    }

    func testPriceTrackerFollowsItemsBoughtOnDifferentDays() {
        var ledger = Ledger()
        var first = Expense(merchant: "Lotus's", cents: 1_260, date: day(2026, 1, 5))
        first.items = [ExpenseItem(name: "Gardenia Bread 400g", cents: 420, category: "购物"), ExpenseItem(name: "Eggs 10s", cents: 840, category: "购物")]
        var second = Expense(merchant: "AEON", cents: 960, date: day(2026, 3, 9))
        second.items = [ExpenseItem(name: "Gardenia bread 400G", cents: 960, category: "购物", quantity: 2)]
        ledger.expenses = [first, second]
        let items = PriceTracker.items(ledger)
        XCTAssertEqual(items.map(\.key), ["gardenia bread 400g"], "Eggs were bought once")
        XCTAssertEqual(items.first?.first, 420)
        XCTAssertEqual(items.first?.latest, 480, "Two loaves for RM9.60 is RM4.80 each")
        XCTAssertEqual(items.first?.change ?? 0, 60.0 / 420.0, accuracy: 0.0001)
        XCTAssertEqual(items.first?.lowest?.shop, "Lotus's")
    }

    func testNoSpendStreakIgnoresBillsAndWeeklyChallengesCount() {
        var ledger = Ledger()
        var bill = Expense(merchant: "TNB", cents: 9_000, date: day(2026, 5, 9)); bill.category = "账单"
        ledger.expenses = [Expense(merchant: "Lunch", cents: 1_500, date: day(2026, 5, 3)), bill, Expense(merchant: "Movie", cents: 2_000, date: day(2026, 5, 6))]
        let streak = SpendingChallenges.streak(ledger, now: day(2026, 5, 10))
        XCTAssertEqual(streak.current, 4, "May 7 to 10; the bill on the 9th doesn't count")
        XCTAssertEqual(streak.best, 4)
        XCTAssertEqual(SpendingChallenges.noSpendDays(ledger, now: day(2026, 5, 10)).count, 8, "Ten days less the 3rd and the 6th")
        var settings = ChallengeSettings()
        settings.coffeeLimit = 1
        ledger.expenses.append(Expense(merchant: "GrabFood", cents: 2_500, date: day(2026, 5, 11)))
        ledger.expenses.append(Expense(merchant: "ZUS Coffee", cents: 1_200, date: day(2026, 5, 12)))
        let week = SpendingChallenges.week(ledger, settings: settings, now: day(2026, 5, 13))
        XCTAssertEqual(week.deliveries, 1)
        XCTAssertEqual(week.coffees, 1)
        let record = SpendingChallenges.record(ledger, settings: settings, now: day(2026, 5, 13))
        XCTAssertEqual(record.weeks, 2, "Since the week of the first entry, not eight")
        XCTAssertEqual(record.delivery, 2)
        XCTAssertEqual(SpendingChallenges.record(Ledger(), settings: settings, now: day(2026, 5, 13)).weeks, 0, "Nobody has won weeks before they began")
    }

    func testDebtPlannerPaysOffAndComparesStrategies() {
        let simple = [DebtAccount(id: "a", name: "Loan", balance: 120_000, ratePercent: 0, minimum: 10_000)]
        XCTAssertEqual(DebtPlanner.plan(simple, extra: 0, strategy: .avalanche).months, 12)
        XCTAssertEqual(DebtPlanner.plan(simple, extra: 10_000, strategy: .avalanche).months, 6)
        let card = DebtAccount(id: "card", name: "Card", balance: 500_000, ratePercent: 18, minimum: 25_000)
        let ptptn = DebtAccount(id: "ptptn", name: "PTPTN", balance: 200_000, ratePercent: 1, minimum: 20_000)
        let avalanche = DebtPlanner.plan([card, ptptn], extra: 20_000, strategy: .avalanche)
        let snowball = DebtPlanner.plan([card, ptptn], extra: 20_000, strategy: .snowball)
        XCTAssertNotNil(avalanche.months)
        XCTAssertLessThanOrEqual(avalanche.interest, snowball.interest, "Highest interest first pays the least interest")
        XCTAssertEqual(snowball.order.first, "ptptn", "Smallest balance first clears PTPTN first")
        let stuck = [DebtAccount(id: "x", name: "Card", balance: 1_000_000, ratePercent: 24, minimum: 10_000)]
        XCTAssertNil(DebtPlanner.plan(stuck, extra: 0, strategy: .avalanche).months, "RM100 a month never covers RM200 of interest")
    }

    // MARK: Backups

    func testBackupsCarryDeviceSettingsAndTheLiveLedgerDropsThem() throws {
        let suite = "yueji.tests.device." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        var inputs = TaxEstimateInputs()
        inputs.income = 6_000_000
        defaults.set(try JSONEncoder().encode(inputs), forKey: TaxEstimateKeys.key(year: 2026, folder: "A"))
        defaults.set(try JSONEncoder().encode(inputs), forKey: TaxEstimateKeys.key(year: 2025, folder: "B"))
        var challenges = ChallengeSettings()
        challenges.noSpendGoal = 12
        defaults.set(try JSONEncoder().encode(challenges), forKey: SpendingChallenges.settingsKey)
        defaults.set(day(2027, 3, 1), forKey: CarCosts.roadTaxKey)
        defaults.set(800.0, forKey: FuelSubsidy.quotaKey)
        let captured = try XCTUnwrap(DeviceSettingsStore.capture(folder: "A", defaults: defaults))
        XCTAssertEqual(captured.taxEstimates?.keys.sorted(), ["2026"], "Only this account's estimates")
        XCTAssertEqual(captured.challenges?.noSpendGoal, 12)
        XCTAssertEqual(captured.fuelQuota, 800)

        var ledger = Ledger()
        ledger.deviceSettings = captured
        XCTAssertEqual(try LocalStore.decode(LocalStore.encode(ledger)).deviceSettings, captured, "A backup file carries them")

        let freshSuite = suite + ".fresh"
        let fresh = try XCTUnwrap(UserDefaults(suiteName: freshSuite))
        defer { fresh.removePersistentDomain(forName: freshSuite) }
        DeviceSettingsStore.apply(captured, folder: "A", defaults: fresh)
        XCTAssertEqual(fresh.double(forKey: FuelSubsidy.quotaKey), 800, "A restore puts them back")
        XCTAssertNotNil(fresh.data(forKey: TaxEstimateKeys.key(year: 2026, folder: "A")))
        XCTAssertEqual(fresh.object(forKey: CarCosts.roadTaxKey) as? Date, day(2027, 3, 1))

        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = LocalStore(folder: folder)
        try store.change { saved in
            saved.deviceSettings = captured
            saved.budgets["2026-01"] = 100_000
        }
        XCTAssertNil(try store.read().deviceSettings, "The live ledger never keeps them")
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
        ledger.bankAccounts.reverse()
        XCTAssertEqual(ledger.netWorth().accounts.map(\.name), ["Maybank", "Card"], "The largest account is on top, whatever order they were added in")
        XCTAssertThrowsError(try NetWorthItem(name: "", group: .cash, cents: 1).validate())
        // A deposit counts at what was placed, a policy only at its cash value; cover and interest are shown, never counted.
        var deposit = NetWorthItem(name: "12-month FD", group: .fixedDeposit, cents: 1_000_000, updatedAt: day(2026, 1, 1), ratePercent: 3.65)
        deposit.startDate = day(2026, 3, 1)
        deposit.dueDate = day(2027, 3, 1)
        var policy = NetWorthItem(name: "Medical card", group: .insurance, cents: 0)
        policy.coverCents = 100_000_000
        policy.premiumCents = 20_000
        policy.dueDate = day(2027, 2, 1)
        let before: Int = ledger.netWorth().total
        try ledger.saveNetWorthItem(deposit, replacing: nil)
        try ledger.saveNetWorthItem(policy, replacing: nil)
        XCTAssertEqual(ledger.netWorth().total, before + 1_000_000)
        XCTAssertEqual(deposit.interestAtMaturity, 36_500)
        XCTAssertEqual(deposit.daysLeft(now: day(2027, 2, 27)), 2)
        XCTAssertEqual(deposit.termMonths, 12)
        // Three months at a yearly rate earn a quarter of it, and the deposit rolls over every three months.
        var short = NetWorthItem(name: "3-month FD", group: .fixedDeposit, cents: 1_000_000, updatedAt: day(2026, 1, 1), ratePercent: 3.65)
        short.startDate = day(2026, 1, 2)
        short.dueDate = NetWorthItem.matures(day(2026, 1, 2), months: 3)
        XCTAssertEqual(short.dueDate, Calendar.app.startOfDay(for: day(2026, 4, 2)))
        XCTAssertEqual(short.termMonths, 3)
        XCTAssertEqual(short.interestAtMaturity, 9_000)
        XCTAssertNil(short.renewed(addingInterest: true, now: day(2026, 4, 1)), "Not before it matures")
        let again = try XCTUnwrap(short.renewed(addingInterest: true, now: day(2026, 4, 2)))
        XCTAssertEqual(again.cents, 1_009_000)
        XCTAssertEqual(again.startDate, Calendar.app.startOfDay(for: day(2026, 4, 2)))
        XCTAssertEqual(again.dueDate, Calendar.app.startOfDay(for: day(2026, 7, 2)))
        let late = try XCTUnwrap(short.renewed(addingInterest: false, now: day(2026, 8, 20)))
        XCTAssertEqual(late.cents, 1_000_000)
        XCTAssertEqual(late.dueDate, Calendar.app.startOfDay(for: day(2026, 10, 2)), "Two terms went by")
        // One the bank places again by itself goes on without a tap, once per term however often the app opens.
        var rolling = Ledger()
        var own: NetWorthItem = short
        own.autoRenews = true
        XCTAssertNil(own.renewedByItself(now: day(2026, 4, 1)))
        rolling.netWorthItems = [own, short]
        rolling.growSavings(now: day(2026, 8, 20))
        rolling.growSavings(now: day(2026, 8, 21))
        XCTAssertEqual(rolling.netWorthItems[0].cents, 1_000_000, "The interest was paid out")
        XCTAssertEqual(rolling.netWorthItems[0].startDate, Calendar.app.startOfDay(for: day(2026, 7, 2)))
        XCTAssertEqual(rolling.netWorthItems[0].dueDate, Calendar.app.startOfDay(for: day(2026, 10, 2)))
        XCTAssertEqual(rolling.netWorthItems[0].renewedOn, rolling.netWorthItems[0].startDate)
        XCTAssertEqual(rolling.netWorthItems[1], short, "One that doesn't renew by itself waits for the person")
        own.interestJoins = true
        rolling.netWorthItems = [own]
        try rolling.postDue(now: day(2026, 4, 2))
        XCTAssertEqual(rolling.netWorthItems[0].cents, 1_009_000)
        XCTAssertEqual(RenewalReminders.plan(rolling, now: day(2026, 4, 3)).count, 2, "The next renewal is told of in advance")
        XCTAssertEqual(try JSONDecoder().decode(NetWorthItem.self, from: JSONEncoder().encode(rolling.netWorthItems[0])), rolling.netWorthItems[0])
        // EPF: contributions join on the 15th of every month; the dividend is shown and told of, never added.
        var fund = NetWorthItem(name: "EPF", group: .retirement, cents: 5_000_000, updatedAt: day(2026, 1, 2), ratePercent: 6.15, monthlyCents: 110_000)
        fund.nextAddition = NetWorthItem.nextContribution(after: day(2026, 1, 2))
        XCTAssertEqual(fund.nextAddition, Calendar.app.startOfDay(for: day(2026, 1, 15)))
        XCTAssertEqual(fund.yearlyDividend, 307_500)
        rolling.netWorthItems = [fund]
        rolling.growSavings(now: day(2026, 1, 14))
        XCTAssertEqual(rolling.netWorthItems[0], fund, "Nothing before the 15th")
        rolling.growSavings(now: day(2026, 3, 20))
        rolling.growSavings(now: day(2026, 3, 21))
        XCTAssertEqual(rolling.netWorthItems[0].cents, 5_330_000)
        XCTAssertEqual(rolling.netWorthItems[0].addedCents, 330_000)
        XCTAssertEqual(rolling.netWorthItems[0].nextAddition, Calendar.app.startOfDay(for: day(2026, 4, 15)))
        XCTAssertFalse(rolling.netWorthItems[0].isStale(now: day(2026, 6, 20)))
        _ = try rolling.validated()
        let dividend = RenewalReminders.plan(rolling, now: day(2026, 3, 21))
        XCTAssertEqual(dividend.map { Calendar.app.component(.month, from: $0.fire) }, [3])
        XCTAssertEqual(dividend.map { Calendar.app.component(.year, from: $0.fire) }, [2027])
        own.dueDate = day(2026, 4, 10)
        XCTAssertFalse(own.renewsItself, "No whole months, so it can't be placed again the same way")
        short.dueDate = day(2026, 4, 10)
        XCTAssertNil(short.termMonths, "A day of its own is no whole term")
        XCTAssertFalse(deposit.isStale(now: day(2026, 12, 1)), "Its value doesn't change before it matures")
        XCTAssertEqual(try JSONDecoder().decode(NetWorthItem.self, from: JSONEncoder().encode(policy)), policy)
        // A week before and the day before, for each.
        let reminders = RenewalReminders.plan(ledger, now: day(2027, 1, 20))
        XCTAssertEqual(reminders.map(\.ruleID), [policy.id, policy.id, deposit.id, deposit.id])
        XCTAssertTrue(reminders.allSatisfy { $0.kind == "worth" })
        XCTAssertTrue(RenewalReminders.plan(ledger, now: day(2027, 3, 2)).isEmpty)
        deposit.dueDate = day(2026, 2, 1)
        XCTAssertThrowsError(try deposit.validate(), "It can't mature before it was placed")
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

    func testTypicalSpendingLeavesOutMatchedBillsAndUsesTheDaysRecorded() throws {
        var ledger = Ledger()
        ledger.expenses = [Expense(merchant: "Groceries", cents: 10_000, date: day(2026, 6, 10))]
        XCTAssertEqual(ledger.typicalDailySpending(now: day(2026, 6, 20)), 1_000, "RM100 over the 10 days recorded, not 60")
        XCTAssertEqual(ledger.typicalDailySpending(now: day(2026, 6, 11)), 10_000 / 7, "One busy day is spread over at least a week")
        // A subscription paid by card and matched to its schedule is forecast as a bill, so it isn't everyday spending too.
        var paid = Expense(merchant: "Netflix", cents: 5_500, date: day(2026, 6, 12))
        paid.renewalOf = "rule:0"
        ledger.expenses.append(paid)
        XCTAssertEqual(ledger.typicalDailySpending(now: day(2026, 6, 20)), 1_000)
    }

    func testAChargeTwiceTodayIsFoundPastALongHistoryOfSimilarPairs() throws {
        let now: Date = day(2026, 6, 20, hour: 12)
        var entries: [Expense] = []
        // Two rides a day at the same fare for 250 days: more pairs than the review lists, and a smaller key than RM90.
        for back in 1...250 {
            let ride: Date = now.addingTimeInterval(-Double(back) * 86_400)
            entries.append(Expense(merchant: "Rapid", cents: 210, date: ride))
            entries.append(Expense(merchant: "Rapid", cents: 210, date: ride.addingTimeInterval(9 * 3_600)))
        }
        entries.append(Expense(id: "shoes-1", merchant: "Shoe shop", cents: 9_000, date: now.addingTimeInterval(-900)))
        entries.append(Expense(id: "shoes-2", merchant: "Shoe shop", cents: 9_000, date: now.addingTimeInterval(-600)))
        let ledger = Ledger(expenses: entries)
        let pairs: [DuplicatePair] = ledger.duplicatePairs()
        XCTAssertEqual(pairs.count, 200)
        XCTAssertEqual(pairs.first?.id, "shoes-1|shoes-2", "Newest first")
        let doubles: [ChargeFinding] = ChargeWatch.findings(ledger, now: now).filter { $0.kind == .duplicate }
        XCTAssertEqual(doubles.map(\.expenseID), ["shoes-2"])
    }

    func testSavingsPercentIsExactAndReaches100OnlyAtTheGoal() {
        func percent(_ saved: Int, of target: Int) -> Int { SavingsGoal(name: "Trip", target: target, entries: [SavingsEntry(cents: saved)]).percent }
        XCTAssertEqual(percent(2_900, of: 10_000), 29)
        XCTAssertEqual(percent(5_700, of: 10_000), 57)
        XCTAssertEqual(percent(9_999, of: 10_000), 99)
        XCTAssertEqual(percent(10_000, of: 10_000), 100)
        XCTAssertEqual(percent(12_000, of: 10_000), 100)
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
        let content = ParkingLiveActivity.content(for: session, now: day(2026, 6, 1, hour: 11))
        XCTAssertEqual(content.state.paidRange, session.startedAt...day(2026, 6, 1, hour: 12))
        XCTAssertEqual(content.staleDate, session.paidUntil, "The activity turns stale when the paid time ends")
        let late = ParkingLiveActivity.content(for: session, now: day(2026, 6, 1, hour: 13))
        XCTAssertNil(late.staleDate, "iOS shows nothing of a timer that is stale when it starts")
        XCTAssertEqual(late.state, content.state)
        XCTAssertEqual(content.state.paidText, money(300))

        session.paidUntil = day(2026, 6, 1, hour: 9)
        XCTAssertNil(ParkingLiveActivity.state(for: session).paidUntil, "A paid time before the start is never drawn")
        session.endedAt = day(2026, 6, 1, hour: 11)
        XCTAssertNil(ParkingLiveActivity.content(for: session, now: day(2026, 6, 1, hour: 10)).staleDate)
    }

    // MARK: Friends

    private func friendLedger() -> Ledger {
        var ledger = Ledger()
        var dinner = Expense(merchant: "Dinner", cents: 6_000, date: day(2026, 11, 1), category: "餐饮", shares: [Share(name: "Amy", cents: 3_000)])
        dinner.id = "dinner"
        ledger.expenses = [
            dinner,
            Expense(merchant: "Movie", cents: 4_000, date: day(2026, 11, 3), category: "娱乐", shares: [Share(name: "amy ", cents: 2_000)]),
            Expense(merchant: "Taxi", cents: 1_000, date: day(2026, 11, 4), shares: [Share(name: "Amy", cents: 0)], paidByFriend: "Amy"),
            Expense(merchant: "Lunch", cents: 3_000, date: day(2026, 11, 5), category: "餐饮", shares: [Share(name: "Ben", cents: 1_500)]),
            Expense(merchant: "Parking", cents: 5_000, date: day(2026, 11, 6), shares: [Share(name: "Cara", cents: 0)], paidByFriend: "Cara"),
        ]
        return ledger
    }

    func testFriendRemindersListWhatIsOwedAndNetOffWhatIOwe() {
        let ledger = friendLedger()
        let text = FriendTools.reminder(ledger, friend: "amy", name: "Amy", payTo: "  DuitNow 0123  ")
        XCTAssertTrue(text.contains("Dinner") && text.contains("Movie"))
        XCTAssertFalse(text.contains("Lunch"), "Only this friend's amounts are listed")
        XCTAssertFalse(text.contains("Taxi"), "What I owe isn't listed as owed to me")
        XCTAssertTrue(text.contains(money(5_000)), "Total of what Amy owes")
        XCTAssertTrue(text.contains(money(4_000)), "Less the RM10 I owe Amy for the taxi")
        XCTAssertTrue(text.contains("DuitNow 0123"))
        XCTAssertFalse(FriendTools.reminder(ledger, friend: "ben", name: "Ben", payTo: "").contains("DuitNow"), "No transfer line without details")
    }

    func testOverdueUsesTheOldestAmountStillOwed() {
        let oldest = FriendTools.oldestOwed(friendLedger())
        XCTAssertEqual(oldest["amy"], day(2026, 11, 1))
        XCTAssertEqual(oldest["ben"], day(2026, 11, 5))
        XCTAssertNil(oldest["cara"], "Nothing is owed to me by Cara")
        XCTAssertEqual(FriendTools.daysSince(day(2026, 11, 1), now: day(2026, 11, 20, hour: 8)), 19)
        XCTAssertEqual(FriendTools.daysSince(day(2026, 11, 21), now: day(2026, 11, 20)), 0)
    }

    func testSplitSuggestionsNeedASplittingHabitAndPreferShopsSplitBefore() {
        let now = day(2026, 11, 20)
        var ledger = Ledger()
        ledger.expenses = [
            Expense(merchant: "Steamboat House", cents: 12_000, date: day(2026, 11, 18), category: "餐饮"),
            Expense(merchant: "Kopitiam", cents: 2_500, date: day(2026, 11, 19), category: "餐饮"),
            Expense(merchant: "Electricity", cents: 9_000, date: day(2026, 11, 19), category: "账单"),
        ]
        XCTAssertTrue(FriendTools.splitSuggestions(ledger, now: now, dismissed: []).isEmpty, "Only people who split with friends get suggestions")
        ledger.expenses.append(Expense(merchant: "Sushi Bar", cents: 8_000, date: day(2026, 10, 1), category: "餐饮", shares: [Share(name: "Amy", cents: 4_000)]))
        ledger.expenses.append(Expense(merchant: "Sushi Bar", cents: 7_000, date: day(2026, 11, 10), category: "餐饮"))
        ledger.expenses.append(Expense(merchant: "Old dinner", cents: 9_000, date: day(2026, 10, 20), category: "餐饮"))
        let ideas = FriendTools.splitSuggestions(ledger, now: now, dismissed: [])
        XCTAssertEqual(ideas.map(\.merchant), ["Sushi Bar", "Steamboat House"], "Under RM30, bills and anything older than two weeks are left out")
        XCTAssertEqual(FriendTools.splitSuggestions(ledger, now: now, dismissed: [ideas[1].id]).map(\.merchant), ["Sushi Bar"])
    }

    func testSavingOffersToSplitOnlyWhatPeopleUsuallyShare() {
        let shared = Expense(merchant: "Sushi Bar", cents: 8_000, date: day(2026, 10, 1), category: "餐饮", shares: [Share(name: "Amy", cents: 4_000)])
        let dinner = Expense(merchant: "Steamboat House", cents: 12_000, date: day(2026, 11, 18), category: "餐饮")
        XCTAssertFalse(FriendTools.worthSplitting(dinner, in: Ledger(expenses: [dinner])), "Nobody has been split with yet")
        let ledger = Ledger(expenses: [shared, dinner])
        XCTAssertTrue(FriendTools.worthSplitting(dinner, in: ledger))
        XCTAssertFalse(FriendTools.worthSplitting(shared, in: ledger), "Shared already")
        XCTAssertFalse(FriendTools.worthSplitting(Expense(merchant: "Kopitiam", cents: 2_999, date: day(2026, 11, 19), category: "餐饮"), in: ledger), "Under RM30")
        XCTAssertFalse(FriendTools.worthSplitting(Expense(merchant: "Electricity", cents: 9_000, date: day(2026, 11, 19), category: "账单"), in: ledger))
        let theirs = Expense(merchant: "Taxi", cents: 9_000, date: day(2026, 11, 4), category: "餐饮", shares: [Share(name: "Amy", cents: 0)], paidByFriend: "Amy")
        XCTAssertFalse(FriendTools.worthSplitting(theirs, in: ledger), "A friend paid")
    }

    func testFriendActivityListsSplitsRepaymentsAndFriendPaymentsNewestFirst() {
        var ledger = Ledger()
        var dinner = Expense(merchant: "Dinner", cents: 6_000, date: day(2026, 11, 1), category: "餐饮", shares: [Share(name: "Amy", cents: 3_000)])
        dinner.shares[0].repayments = [Repayment(cents: 1_000, date: day(2026, 11, 6))]
        let taxi = Expense(merchant: "Taxi", cents: 1_000, date: day(2026, 11, 4), shares: [Share(name: "Amy", cents: 0)], paidByFriend: "Amy")
        ledger.expenses = [dinner, taxi, Expense(merchant: "Groceries", cents: 5_000, date: day(2026, 11, 5))]
        let events = FriendTools.activity(ledger)
        XCTAssertEqual(events.map(\.kind), [.repaid, .friendPaid, .split], "The payer's own share is not a split")
        XCTAssertEqual(events.map(\.cents), [1_000, 1_000, 3_000])
        XCTAssertEqual(FriendTools.activity(ledger, limit: 1).count, 1)
    }

    func testFriendInsightCountsThisYearAndAverageDaysToRepay() {
        let now = day(2026, 12, 1)
        var ledger = Ledger()
        var dinner = Expense(merchant: "Dinner", cents: 6_000, date: day(2026, 11, 1), shares: [Share(name: "Amy", cents: 3_000)])
        dinner.shares[0].repayments = [Repayment(cents: 3_000, date: day(2026, 11, 5))]
        var trip = Expense(merchant: "Trip", cents: 20_000, date: day(2025, 12, 20), shares: [Share(name: "Amy", cents: 10_000)])
        trip.shares[0].repayments = [Repayment(cents: 10_000, date: day(2025, 12, 30))]
        let taxi = Expense(merchant: "Taxi", cents: 1_000, date: day(2026, 11, 4), shares: [Share(name: "Amy", cents: 0)], paidByFriend: "Amy")
        ledger.expenses = [dinner, trip, taxi]
        let insight = FriendTools.insight(ledger, friend: "amy", now: now)
        XCTAssertEqual(insight.sharedThisYear, 4_000, "Amy's share of dinner plus my part of the taxi; last year's trip is left out")
        XCTAssertEqual(insight.youPaid, 1)
        XCTAssertEqual(insight.theyPaid, 1)
        XCTAssertEqual(insight.repayDays, 7, "Four days and ten days average to seven")
        XCTAssertNil(FriendTools.insight(ledger, friend: "ben", now: now).repayDays)
    }

    func testFollowUpsAreAtNineAndOnlyKeptForFriendsWhoStillOwe() {
        let date = FriendFollowUp.date(after: 3, now: day(2026, 11, 20, hour: 22))
        let parts = Calendar.current.dateComponents([.day, .hour, .minute], from: date)
        XCTAssertEqual(parts.day, 23)
        XCTAssertEqual(parts.hour, 9)
        XCTAssertEqual(parts.minute, 0)
        XCTAssertEqual(FriendFollowUp.owing(friendLedger()), ["amy", "ben"], "Cara is owed money, not owing it")
    }

    func testPaymentDetailsTravelInBackupsWithinLimits() throws {
        let suite = "friends.payTo.test"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(String(repeating: "1", count: 400), forKey: PaymentDetails.payToKey)
        let captured = try XCTUnwrap(DeviceSettingsStore.capture(folder: "A", defaults: defaults))
        XCTAssertEqual(captured.payTo?.count, 300, "Long details are cut rather than failing the backup")
        XCTAssertTrue(captured.isValid)
        var tooBig = DeviceSettings()
        tooBig.payQR = Data(count: 3_000_001)
        XCTAssertFalse(tooBig.isValid)
    }

    // MARK: Price-only receipts and early money health

    func testPriceOnlyReceiptsFollowPricesWithoutBecomingSpending() throws {
        var ledger = Ledger()
        var paid = Expense(merchant: "Grocer", cents: 1_290, date: day(2026, 10, 1), category: "购物")
        paid.items = [ExpenseItem(name: "Gardenia Bread", cents: 590, category: "购物"), ExpenseItem(name: "Milk 1L", cents: 700, category: "购物")]
        ledger.expenses = [paid]
        try ledger.savePriceCheck(PriceCheck(shop: "Mart", date: day(2026, 11, 1), items: [PriceCheck.Item(name: "Gardenia Bread", unitCents: 650), PriceCheck.Item(name: "Eggs", unitCents: 1_200, quantity: 2)]))
        XCTAssertEqual(ledger.expenses.count, 1, "Nothing is added to spending")
        XCTAssertEqual(ledger.priceChecks.first?.total, 3_050)
        let bread = try XCTUnwrap(PriceTracker.items(ledger).first { $0.name == "Gardenia Bread" })
        XCTAssertEqual(bread.points.map(\.unitCents), [590, 650])
        XCTAssertEqual(bread.points.map(\.priceOnly), [false, true])
        XCTAssertThrowsError(try ledger.savePriceCheck(PriceCheck(shop: " ", date: day(2026, 11, 2), items: [PriceCheck.Item(name: "Milk", unitCents: 700)])))
        XCTAssertThrowsError(try ledger.savePriceCheck(PriceCheck(shop: "Mart", date: day(2026, 11, 2), items: [PriceCheck.Item(name: "Milk", unitCents: 0)])))
        XCTAssertThrowsError(try ledger.savePriceCheck(PriceCheck(shop: "Mart", date: day(2026, 11, 2), items: [])))

        let data = try LocalStore.encode(ledger)
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
        let restored = try decoder.decode(Ledger.self, from: data).validated()
        XCTAssertEqual(restored.priceChecks, ledger.priceChecks, "Price receipts travel in backups")
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(Ledger())) as? [String: Any])
        object.removeValue(forKey: "priceChecks")
        XCTAssertTrue(try JSONDecoder().decode(Ledger.self, from: JSONSerialization.data(withJSONObject: object)).validated().priceChecks.isEmpty)

        ledger.deletePriceCheck(id: ledger.priceChecks[0].id)
        XCTAssertTrue(ledger.priceChecks.isEmpty)
    }

    func testPriceDraftsUseThePriceOfOneAndSkipDiscounts() {
        let items = [
            ScannedReceipt.Item(name: "Eggs 10s", amount: "12.00", quantity: "2", unitPrice: "6.00"),
            ScannedReceipt.Item(name: "Rice 5kg", amount: "26.90"),
            ScannedReceipt.Item(name: "Apples", amount: "9.00", quantity: "3"),
            ScannedReceipt.Item(name: "Member discount", amount: "-2.00"),
            ScannedReceipt.Item(name: "  ", amount: "1.00"),
        ]
        let drafts = PriceDraft.from(items)
        XCTAssertEqual(drafts.map(\.name), ["Eggs 10s", "Rice 5kg", "Apples"])
        XCTAssertEqual(drafts.map(\.price), ["6.00", "26.90", "3.00"])
        XCTAssertEqual(drafts.map(\.quantity), [2, 1, 3])
        XCTAssertEqual(drafts[0].item?.quantity, 2)
        XCTAssertNil(drafts[1].item?.quantity, "One is stored as missing")
        XCTAssertNil(PriceDraft(name: "Milk", price: "abc").item)
        XCTAssertNil(PriceDraft(name: " ", price: "3.00").item)
    }

    func testMoneyHealthGivesAnEarlyEstimateAndNeedsTwoParts() {
        let now = day(2026, 12, 10)
        var ledger = Ledger()
        ledger.expenses.append(Expense(merchant: "Groceries", cents: 30_000, date: day(2026, 12, 3)))
        var health = ledger.moneyHealth(now: now)
        XCTAssertTrue(health.early, "Nothing in the last three full months yet")
        XCTAssertEqual(health.ready, 1, "Spending alone can only judge debt")
        XCTAssertNil(health.score, "One part is not enough for an overall score")

        ledger.budgets[monthKey(day(2026, 12, 1))] = 150_000
        health = ledger.moneyHealth(now: now)
        XCTAssertEqual(health.parts.first { $0.kind == .budget }?.score, 100, "RM300 by the 10th is on pace for RM930, inside RM1,500")
        XCTAssertEqual(health.ready, 2)
        XCTAssertEqual(health.score, 100)
        ledger.budgets[monthKey(day(2026, 12, 1))] = 80_000
        XCTAssertEqual(ledger.moneyHealth(now: now).parts.first { $0.kind == .budget }?.score, 40, "On pace to pass RM800")

        ledger.expenses.append(Expense(merchant: "Groceries", cents: 50_000, date: day(2026, 11, 15)))
        let full = ledger.moneyHealth(now: now)
        XCTAssertFalse(full.early, "A recorded full month brings back the usual view")
        XCTAssertEqual(full.months, 1)
    }

    // MARK: Celebrations and live tool figures

    func testCelebrationsMarkEachMomentOnce() throws {
        let suite = "celebrations.test"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }
        XCTAssertEqual(Celebrations.milestone(2), 0)
        XCTAssertEqual(Celebrations.milestone(9), 7)
        XCTAssertEqual(Celebrations.milestone(400), 365)

        let off = ChallengeSettings(noDelivery: false, coffeeLimit: nil)
        let now = day(2026, 11, 10)
        var ledger = Ledger()
        ledger.expenses = [Expense(merchant: "Lunch", cents: 1_500, date: day(2026, 11, 1), category: "餐饮")]
        XCTAssertNotNil(Celebrations.challengeMessage(ledger, settings: off, now: now, defaults: defaults), "Nine days in a row passes seven")
        XCTAssertNil(Celebrations.challengeMessage(ledger, settings: off, now: now, defaults: defaults), "Each milestone only once")
        ledger.expenses.append(Expense(merchant: "Lunch", cents: 1_500, date: day(2026, 11, 10, hour: 9), category: "餐饮"))
        XCTAssertNil(Celebrations.challengeMessage(ledger, settings: off, now: now, defaults: defaults))
        XCTAssertEqual(defaults.integer(forKey: Celebrations.streakKey), 0, "A broken streak lowers the mark")

        let clean = ChallengeWeek(start: day(2026, 11, 2), deliveries: 0, coffees: 2, capped: 0)
        XCTAssertTrue(Celebrations.won(clean, settings: ChallengeSettings()), "No delivery and coffee within three")
        XCTAssertFalse(Celebrations.won(ChallengeWeek(start: day(2026, 11, 2), deliveries: 1, coffees: 0, capped: 0), settings: ChallengeSettings()))
        XCTAssertFalse(Celebrations.won(clean, settings: off), "Nothing switched on, nothing won")

        ledger.savingsGoals = [SavingsGoal(name: "Trip", target: 10_000, entries: [SavingsEntry(cents: 10_000)]),
                               SavingsGoal(name: "Laptop", target: 400_000, entries: [SavingsEntry(cents: 100_000)])]
        XCTAssertEqual(Celebrations.newlyReachedGoals(ledger, defaults: defaults), [], "The first look only remembers goals already reached")
        ledger.savingsGoals[1].entries.append(SavingsEntry(cents: 300_000))
        XCTAssertEqual(Celebrations.newlyReachedGoals(ledger, defaults: defaults), ["Laptop"])
        XCTAssertEqual(Celebrations.newlyReachedGoals(ledger, defaults: defaults), [])
    }

    func testToolBadgesShowLiveFiguresAndHideAmountsWhenAsked() throws {
        let now = day(2026, 12, 10)
        var ledger = Ledger()
        var first = Expense(merchant: "Grocer", cents: 500, date: day(2026, 10, 1), category: "购物")
        first.items = [ExpenseItem(name: "Bread", cents: 500, category: "购物")]
        var second = Expense(merchant: "Grocer", cents: 600, date: day(2026, 11, 1), category: "购物")
        second.items = [ExpenseItem(name: "Bread", cents: 600, category: "购物")]
        ledger.expenses = [first, second]
        ledger.warranties = [WarrantyRecord(item: "Phone", purchasedAt: day(2025, 1, 1), expiresAt: day(2027, 1, 5)),
                             WarrantyRecord(item: "TV", purchasedAt: day(2025, 1, 1), expiresAt: day(2028, 1, 1))]
        ledger.savingsGoals = [SavingsGoal(name: "Trip", target: 10_000, entries: [SavingsEntry(cents: 2_500)])]
        ledger.netWorthItems = [NetWorthItem(name: "Card", group: .creditCard, cents: 120_000)]
        let shown = ToolBadges.compute(ledger, now: now, chargeDismissed: [], hideAmounts: false)
        XCTAssertNotNil(shown[.prices], "Bread went from RM5 to RM6")
        XCTAssertNotNil(shown[.warranties], "The phone's warranty ends within 60 days; the TV's doesn't")
        XCTAssertEqual(shown[.savings], "25% · Trip")
        XCTAssertEqual(shown[.debts], money(120_000))
        XCTAssertNil(shown[.monthlyReview], "Only in the first week of a month")
        let hidden = ToolBadges.compute(ledger, now: now, chargeDismissed: [], hideAmounts: true)
        XCTAssertNil(hidden[.debts], "Amounts stay hidden like the Overview")
        XCTAssertNotNil(ToolBadges.compute(ledger, now: day(2026, 12, 3), chargeDismissed: [], hideAmounts: true)[.monthlyReview])
    }

    // MARK: Price analysis, search and filters

    private func paidItem(_ shop: String, _ item: String, _ cents: Int, _ date: Date) -> Expense {
        var entry = Expense(merchant: shop, cents: cents, date: date, category: "购物")
        entry.items = [ExpenseItem(name: item, cents: cents, category: "购物")]
        return entry
    }

    func testPriceAnalysisSaysWhetherPricesRoseAndFiltersAndSorts() throws {
        var ledger = Ledger()
        ledger.expenses = [
            paidItem("Mart A", "Bread", 500, day(2026, 9, 1)), paidItem("Mart B", "Bread", 600, day(2026, 10, 1)),
            paidItem("Mart A", "Eggs", 1_000, day(2026, 9, 2)), paidItem("Mart A", "Eggs", 900, day(2026, 10, 2)),
            paidItem("Mart A", "Rice", 2_000, day(2026, 9, 3)), paidItem("Mart B", "Rice", 2_040, day(2026, 10, 3)),
            paidItem("Mart C", "Milk", 700, day(2026, 10, 4)),
        ]
        let all = PriceTracker.items(ledger, minimumDays: 1)
        XCTAssertEqual(all.count, 4)
        XCTAssertEqual(PriceTracker.items(ledger).count, 3, "By default only items seen on two days")

        let summary = PriceSummary(all)
        XCTAssertEqual(summary.tracked, 3, "Milk was seen once and isn't judged")
        XCTAssertEqual(summary.dearer, 1)
        XCTAssertEqual(summary.cheaper, 1)
        XCTAssertEqual(summary.steady, 1, "Rice rose 2%, inside the 5% band")
        XCTAssertEqual(summary.biggestRise?.name, "Bread")
        XCTAssertEqual(summary.biggestDrop?.name, "Eggs")
        XCTAssertEqual(summary.averageChange, (0.2 - 0.1 + 0.02) / 3, accuracy: 0.0001)
        XCTAssertEqual(summary.direction, .dearer)

        XCTAssertEqual(PriceTracker.filter(all, query: "", filter: .all, shop: nil, sort: .rise).map(\.name), ["Bread", "Rice", "Eggs"])
        XCTAssertEqual(PriceTracker.filter(all, query: "", filter: .all, shop: nil, sort: .drop).map(\.name), ["Eggs", "Rice", "Bread"])
        XCTAssertEqual(PriceTracker.filter(all, query: "", filter: .once, shop: nil, sort: .rise).map(\.name), ["Milk"])
        XCTAssertEqual(PriceTracker.filter(all, query: "", filter: .cheaper, shop: nil, sort: .rise).map(\.name), ["Eggs"])
        XCTAssertEqual(PriceTracker.filter(all, query: " mart b ", filter: .all, shop: nil, sort: .name).map(\.name), ["Bread", "Rice"], "Search matches shops too")
        XCTAssertEqual(PriceTracker.filter(all, query: "", filter: .all, shop: "Mart A", sort: .name).map(\.name), ["Bread", "Eggs", "Rice"])
        XCTAssertEqual(PriceTracker.filter(all, query: "egg", filter: .dearer, shop: nil, sort: .rise), [])
        XCTAssertEqual(PriceTracker.shops(all), ["Mart A", "Mart B", "Mart C"])

        let bread = try XCTUnwrap(all.first { $0.name == "Bread" })
        XCTAssertEqual(bread.trend, .dearer)
        XCTAssertEqual(bread.previous, 500)
        XCTAssertEqual(try XCTUnwrap(bread.recentChange), 0.2, accuracy: 0.0001)
        XCTAssertEqual(bread.shopPrices.map(\.shop), ["Mart A", "Mart B"], "Cheapest shop first")
        XCTAssertEqual(PriceTracker.percentText(0.123), "+12%")
        XCTAssertEqual(PriceTracker.percentText(-0.05), "-5%")
    }

    // MARK: Official market prices

    func testMarketPricesReadPriceCatcherFiles() throws {
        XCTAssertEqual(MarketPrices.fields(Substring(#"5,"TEPUNG GANDUM NGP (BERBUNGKUS, CAP SAUH)",1kg,BARANGAN KERING,TEPUNG"#)),
                       ["5", "TEPUNG GANDUM NGP (BERBUNGKUS, CAP SAUH)", "1kg", "BARANGAN KERING", "TEPUNG"])
        XCTAssertEqual(MarketPrices.fields(Substring(#"7,"KOPI ""O"" AIS",1 cawan,MINUMAN,MINUMAN"#))[1], #"KOPI "O" AIS"#)

        let items = MarketPrices.parseItems("""
        item_code,item,unit,item_group,item_category
        -1,,,,
        1,AYAM BERSIH - STANDARD,1kg,BARANGAN SEGAR,AYAM
        1556,TELUR AYAM GRED A,10 biji,BARANGAN SEGAR,TELUR
        70,BERAS SUPER TEMPATAN 5% HANCUR,10kg,BARANGAN KERING,BERAS
        """)
        XCTAssertEqual(items.map(\.code), [1, 1556, 70], "The unknown item -1 is skipped")
        XCTAssertEqual(items[1].unit, "10 biji")
        XCTAssertEqual(items[0].displayName, "Ayam Bersih - Standard")

        let states = MarketPrices.parseStates(#"""
        premise_code,premise,address,premise_type,state,district
        2,PASAR BESAR IPOH,"JALAN LAKSAMANA,TAMAN JUBILEE,30300 IPOH, PERAK",Pasar Basah ,Perak,Kinta
        3,JUSCO,"LOT 1, SHAH ALAM",Pasar Raya,Selangor,Petaling
        """#)
        XCTAssertEqual(states, [2: "Perak", 3: "Selangor"])

        // A ranged download starts mid-line; that line is skipped.
        let csv = """
        -12-03,2,1,9.00
        2026-12-03,2,1,8.00
        2026-12-04,2,1,9.00
        2026-12-04,3,1,10.00
        2026-12-04,4,1,8.50
        2026-12-04,3,2,12.00
        2026-12-04,4,2,11.00
        """
        let latest = MarketPrices.medians(csv, days: 1)
        XCTAssertEqual(latest.date, "2026-12-04")
        XCTAssertEqual(latest.quotes[1], MarketQuote(cents: 900, shops: 3))
        XCTAssertEqual(latest.quotes[2], MarketQuote(cents: 1_150, shops: 2), "An even count averages the middle two")
        XCTAssertEqual(MarketPrices.medians(csv, days: 2).quotes[1], MarketQuote(cents: 900, shops: 3), "Each shop counts once, at its latest price")
        XCTAssertEqual(MarketPrices.checkDays(csv), 2, "The cut-off first line isn't a date")
        XCTAssertEqual(MarketPrices.recentDays, 7, "About a week of check dates, since KPDN checks most items weekly")
        let selangor = MarketPrices.medians(csv, days: 1, states: [2: "Perak", 3: "Selangor", 4: "Selangor"], state: "Selangor")
        XCTAssertEqual(selangor.quotes[1], MarketQuote(cents: 925, shops: 2))

        // Grade A eggs (item 3) were last checked on 28 November: their price stays, dated, rather than vanishing.
        let november = """
        2026-11-27,2,1,8.00
        2026-11-28,2,3,15.00
        2026-11-28,3,3,16.00
        2026-11-30,4,1,8.20
        """
        let ended = MarketPrices.medians(november, days: 7)
        XCTAssertEqual(ended.checked[3], "2026-11-28")
        XCTAssertEqual(ended.checked[1], "2026-11-30", "The newest check of any shop")
        let shown = MarketPrices.carryOver(latest.quotes, ended: ended.quotes, checked: ended.checked)
        XCTAssertEqual(shown[1], latest.quotes[1], "This week's price wins")
        XCTAssertNil(shown[1]?.carriedFrom)
        XCTAssertEqual(shown[3], MarketQuote(cents: 1_550, shops: 2, carriedFrom: "2026-11-28"))
        XCTAssertEqual(shown.count, 3)

        XCTAssertEqual(MarketPrices.suggestions(for: "Eggs Grade A 10s", in: items).first?.code, 1556)
        XCTAssertEqual(MarketPrices.suggestions(for: "Chicken whole", in: items).first?.code, 1, "Chicken is ayam, not telur ayam")
        XCTAssertEqual(MarketPrices.suggestions(for: "Beras 10kg", in: items).first?.code, 70)
        XCTAssertTrue(MarketPrices.suggestions(for: "xy", in: items).isEmpty)
        XCTAssertEqual(MarketPrices.monthFile(day(2026, 12, 5)), "pricecatcher_2026-12.csv")
        XCTAssertEqual(MarketPrices.compare(paid: 1_100, market: 1_000), 0.1, accuracy: 0.0001)

        let suite = "market.links.test"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }
        MarketPrices.setLink(1556, for: "eggs", defaults: defaults)
        XCTAssertEqual(MarketPrices.link(for: "eggs", defaults: defaults), 1556)
        MarketPrices.setLink(nil, for: "eggs", defaults: defaults)
        XCTAssertNil(MarketPrices.link(for: "eggs", defaults: defaults))
    }

    // MARK: The usual account

    private var accountStart: Date { Date(timeIntervalSince1970: 1_790_000_000) }
    private func paid(_ id: String, _ days: Double, _ account: String?, _ category: String = "餐饮", source: String = "手动", cents: Int = 1_000) -> Expense {
        Expense(bankAccountID: account, id: id, merchant: "Shop " + id, cents: cents, date: accountStart.addingTimeInterval(days * 86_400), category: category, source: source)
    }
    private func twoAccounts() -> Ledger {
        var ledger = Ledger()
        ledger.bankAccounts = [BankAccount(id: "bank", name: "Maybank", openingCents: 100_000, openingDate: accountStart),
                               BankAccount(id: "wallet", name: "TNG eWallet", openingCents: 10_000, openingDate: accountStart)]
        return ledger
    }
    func testANewPaymentStartsWithTheAccountItIsUsuallyPaidFrom() {
        XCTAssertNil(UsualAccount.paying(Ledger()))
        var ledger = twoAccounts()
        XCTAssertNil(UsualAccount.paying(ledger), "With two accounts and no habit yet, the person chooses")
        ledger.expenses = [paid("1", 1, "bank"), paid("2", 2, "bank"), paid("3", 3, "wallet", "交通"), paid("4", 4, "wallet", "交通"), paid("5", 5, "bank")]
        XCTAssertEqual(UsualAccount.paying(ledger), "bank")
        XCTAssertEqual(UsualAccount.paying(ledger, category: "交通"), "wallet")
        XCTAssertEqual(UsualAccount.paying(ledger, category: "购物"), "bank", "A category without a habit follows the rest")
        ledger.expenses.append(paid("6", 6, "wallet", "购物"))
        XCTAssertEqual(UsualAccount.paying(ledger), "wallet", "Used as often: the one used last")
        XCTAssertEqual(UsualAccount.paying(ledger, category: "购物"), "wallet")
        // What a notification recorded, what a friend paid and what is in no account say nothing.
        ledger.expenses = [paid("7", 7, "wallet", source: "TNG"), paid("8", 8, nil), paid("9", 9, "gone"), paid("a", 1, "bank")]
        XCTAssertEqual(UsualAccount.paying(ledger), "bank")
        ledger.bankAccounts.removeLast()
        ledger.expenses = []
        XCTAssertEqual(UsualAccount.paying(ledger), "bank", "With one account there is nothing to choose")
    }
    func testMoneyComesInWhereItLastDid() {
        var ledger = twoAccounts()
        XCTAssertNil(UsualAccount.receiving(ledger))
        func income(_ id: String, _ days: Double, _ account: String?, _ kind: IncomeKind = .salary) -> IncomeEntry {
            IncomeEntry(bankAccountID: account, id: id, source: "Acme", cents: 1_000, date: accountStart.addingTimeInterval(days * 86_400), kind: kind)
        }
        ledger.incomes = [income("1", 1, "wallet"), income("2", 2, "bank"), income("3", 3, "wallet", .interest), income("4", 4, nil)]
        XCTAssertEqual(UsualAccount.receiving(ledger), "bank")
    }
    func testPaymentsWithoutAnAccountArePutUnderOne() throws {
        var ledger = twoAccounts()
        var friends = paid("friend", 3, nil); friends.paidByFriend = "Amy"
        ledger.expenses = [paid("early", 1, nil, cents: 2_000), paid("late", 2, nil, cents: 3_000), paid("done", 2, "bank", cents: 500),
                           paid("inbox", 3, nil, source: "TNG"), friends, paid("bill", 4, nil, source: "固定消费", cents: 700)]
        XCTAssertEqual(ledger.expensesWithoutAccount.map(\.id), ["bill", "inbox", "late", "early"], "One recorded by itself asks here too, not under To review")
        let bank: BankAccount = ledger.bankAccounts[0]
        XCTAssertEqual(ledger.bankBalance(bank), 99_500)
        try ledger.setAccount("bank", forExpenses: ["late", "bill"])
        XCTAssertEqual(ledger.bankBalance(ledger.bankAccounts[0]), 95_800)
        try ledger.setAccount("bank", forExpenses: ["early"], keepingBalance: true)
        XCTAssertEqual(ledger.bankBalance(ledger.bankAccounts[0]), 95_800, "A balance that was already right stays")
        XCTAssertEqual(ledger.expensesWithoutAccount.map(\.id), ["inbox"])
        try ledger.setAccount("bank", forExpenses: ["inbox"])
        XCTAssertTrue(ledger.expensesWithoutAccount.isEmpty)
        // Nothing half done, and never over an account that is already named.
        let before: Ledger = ledger
        XCTAssertThrowsError(try ledger.setAccount("wallet", forExpenses: ["late"]))
        XCTAssertThrowsError(try ledger.setAccount("wallet", forExpenses: ["inbox"]))
        XCTAssertThrowsError(try ledger.setAccount("gone", forExpenses: ["late"]))
        XCTAssertThrowsError(try ledger.setAccount("wallet", forExpenses: []))
        XCTAssertEqual(ledger.expenses, before.expenses)
    }
    func testABillIsPaidFromItsAccount() throws {
        var ledger = twoAccounts()
        var rule = RecurringExpense(id: "rent", name: "Rent", minor: 80_000, start: accountStart, autoPost: true)
        rule.bankAccountID = "bank"
        ledger.recurring = [rule]
        try ledger.postDue(now: accountStart.addingTimeInterval(3_600))
        XCTAssertEqual(ledger.expenses.first?.bankAccountID, "bank")
        // An account that is gone is never written on an entry, and a bill doesn't keep one from being deleted.
        ledger.expenses = []
        try ledger.deleteBankAccount(id: "bank")
        XCTAssertNil(ledger.recurring.first?.bankAccountID)
        XCTAssertEqual(ledger.bankAccounts.map(\.id), ["wallet"])
        ledger.recurring[0].bankAccountID = "bank"
        XCTAssertNil(ledger.payingAccount(of: ledger.recurring[0]))
        // Bills saved by an earlier version have no account.
        let old = try JSONEncoder().encode(RecurringExpense(id: "old", name: "Old", minor: 100, start: accountStart))
        XCTAssertNil(try JSONDecoder().decode(RecurringExpense.self, from: old).bankAccountID)
    }
    func testTheLedgerShowsOneAccount() throws {
        var ledger = twoAccounts()
        ledger.expenses = [paid("bank", 1, "bank"), paid("wallet", 1.1, "wallet"), paid("none", 1.2, nil)]
        ledger.incomes = [IncomeEntry(bankAccountID: "bank", id: "pay", source: "Acme", cents: 5_000, date: accountStart.addingTimeInterval(86_400))]
        ledger.bankTransfers = [BankTransfer(id: "move", fromAccountID: "bank", toAccountID: "wallet", cents: 500, date: accountStart.addingTimeInterval(90_000))]
        let month: Date = accountStart.addingTimeInterval(86_400)
        func shown(_ account: String) throws -> LedgerTimelineSnapshot {
            var filter = LedgerFilter(); filter.account = account
            return try LedgerTimelineSnapshot(ledger: ledger, month: month, query: LedgerTimelineQuery(revision: 1, month: month, search: "", filter: filter, provider: "all"))
        }
        let bank = try shown("bank")
        XCTAssertEqual(bank.expenses.map(\.id), ["bank"])
        XCTAssertEqual(bank.incomes.map(\.id), ["pay"])
        XCTAssertEqual(bank.accountTransfers.map(\.id), ["move"])
        let wallet = try shown("wallet")
        XCTAssertEqual(wallet.expenses.map(\.id), ["wallet"])
        XCTAssertTrue(wallet.incomes.isEmpty)
        XCTAssertEqual(wallet.accountTransfers.map(\.id), ["move"], "A transfer belongs to both its accounts")
        let none = try shown(LedgerFilter.noAccount)
        XCTAssertEqual(none.expenses.map(\.id), ["none"])
        XCTAssertEqual(none.count, 1)
        XCTAssertEqual(try shown("").count, 5)
        var filter = LedgerFilter(); filter.account = "wallet"
        XCTAssertTrue(filter.active)
        let elsewhere: Date = accountStart.addingTimeInterval(-90 * 86_400)
        XCTAssertEqual(try ledger.searchOtherMonths(excluding: elsewhere, search: "Shop", filter: filter).map(\.id), ["wallet"])
    }

    // MARK: Usual payments

    func testUsualPaymentsOfferTheMorningCoffeeAndTheShopNearby() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Kuala_Lumpur")!
        func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
            calendar.date(from: DateComponents(year: 2026, month: 11, day: day, hour: hour, minute: minute))!
        }
        var ledger = Ledger()
        // 2 to 4 November 2026 are a Monday to a Wednesday.
        ledger.expenses = [
            Expense(merchant: "Kopi Ah Seng", cents: 450, date: at(2, 8, 5)),
            Expense(merchant: "Kopi Ah Seng", cents: 450, date: at(3, 8, 20)),
            Expense(merchant: "kopi ah seng", cents: 520, date: at(4, 7, 50)),
            Expense(merchant: "Dinner Place", cents: 2_000, date: at(3, 20, 0)),
            Expense(merchant: "Dinner Place", cents: 2_200, date: at(4, 20, 30)),
        ]
        var split = Expense(merchant: "Kopi Ah Seng", cents: 9_000, date: at(4, 8, 0))
        split.shares = [Share(name: "Ali", cents: 4_500)]
        ledger.expenses.append(split)
        let morning = UsualPayments.make(ledger, now: at(5, 8, 10), calendar: calendar)
        XCTAssertEqual(morning.map(\.key), ["kopi ah seng"], "Dinner is twelve hours away")
        XCTAssertEqual(morning.first?.cents, 450, "Paid twice, so it's the usual amount")
        XCTAssertEqual(morning.first?.times, 3, "The split bill isn't an everyday payment")
        XCTAssertEqual(morning.first?.nearby, false)

        var lunch = Expense(merchant: "Mamak Corner", cents: 900, date: at(1, 13, 0))
        lunch.place = ExpensePlace(name: "Mamak Corner", latitude: 3.1390, longitude: 101.6869)
        var supper = Expense(merchant: "Mamak Corner", cents: 900, date: at(2, 22, 0))
        supper.place = ExpensePlace(name: "Mamak Corner", latitude: 3.1391, longitude: 101.6870)
        ledger.expenses += [lunch, supper]
        let here = UsualPayments.make(ledger, now: at(5, 16, 0), latitude: 3.1392, longitude: 101.6870, calendar: calendar)
        XCTAssertEqual(here.map(\.key), ["mamak corner"], "Nothing else is near or usual at 4pm")
        XCTAssertEqual(here.first?.nearby, true)
        XCTAssertTrue(UsualPayments.make(ledger, now: at(5, 16, 0), latitude: 3.2000, longitude: 101.7000, calendar: calendar).isEmpty, "Several km away")
        XCTAssertEqual(UsualPayments.gap(1_430, 10), 20, "Round midnight")
        XCTAssertEqual(UsualPayments.distance(3.1390, 101.6869, 3.1390, 101.6869), 0, accuracy: 0.001)
    }

    // MARK: Price alerts and shopping list

    private func pricePoint(_ shop: String, _ cents: Int, _ date: Date) -> PricePoint {
        PricePoint(expenseID: shop + String(Int(date.timeIntervalSince1970)), itemID: "i", name: "Item", date: date, shop: shop, unitCents: cents)
    }

    func testPriceAlertsCallOutRisesCheaperShopsAndTheMarket() {
        let milk = TrackedItem(key: "milk", points: [pricePoint("AEON", 700, day(2026, 11, 1)), pricePoint("Lotus's", 750, day(2026, 11, 10))])
        let eggs = TrackedItem(key: "eggs", points: [pricePoint("AEON", 800, day(2026, 11, 2)), pricePoint("Lotus's", 1_000, day(2026, 11, 5)),
                                                     pricePoint("Lotus's", 1_020, day(2026, 11, 12))])
        let rice = TrackedItem(key: "rice", points: [pricePoint("Mydin", 2_600, day(2026, 11, 3)), pricePoint("Mydin", 2_600, day(2026, 11, 13))])
        let old = TrackedItem(key: "old", points: [pricePoint("AEON", 100, day(2026, 7, 1)), pricePoint("AEON", 200, day(2026, 7, 9))])
        let now = day(2026, 11, 20)
        let alerts = PriceAlerts.make([milk, eggs, rice, old], market: [1: 2_300], links: ["rice": 1], now: now)
        XCTAssertEqual(alerts.map(\.kind), [.elsewhere, .market, .dearer], "Biggest gap first; July is too long ago")
        XCTAssertEqual(alerts.first?.shop, "AEON")
        XCTAssertEqual(alerts.first?.reference, 800)
        XCTAssertEqual(alerts.last?.reference, 700, "Milk went up from RM7.00")
        let stored = PriceAlerts.adding(alerts[0].id, to: "")
        XCTAssertEqual(PriceAlerts.adding(alerts[0].id, to: stored), stored)
        XCTAssertEqual(PriceAlerts.make([milk, eggs, rice], market: [1: 2_300], links: ["rice": 1], seen: PriceAlerts.parse(stored), now: now).count, 2)
    }

    @MainActor func testPriceTrackerFollowsThingsBoughtNotMealsOut() throws {
        XCTAssertTrue(MealsOut.isEatery("Restoran Ali Maju"))
        XCTAssertTrue(MealsOut.isEatery("Sushi King AEON Mid Valley"), "The eatery's name wins over the mall's")
        XCTAssertTrue(MealsOut.isEatery("GrabFood"))
        XCTAssertTrue(MealsOut.isEatery("McDonald's"))
        XCTAssertFalse(MealsOut.isEatery("Fresh Food Mart"))
        XCTAssertFalse(MealsOut.isEatery("Lotus's"))
        XCTAssertTrue(MealsOut.isPackaged("Gardenia Bread 400g"))
        XCTAssertTrue(MealsOut.isPackaged("Eggs 10s"))
        XCTAssertFalse(MealsOut.isPackaged("Nasi Lemak Ayam"))
        func receipt(_ shop: String, _ item: String, _ cents: Int, _ date: Date, category: String = "其他") -> Expense {
            var entry = Expense(merchant: shop, cents: cents, date: date, category: category)
            entry.items = [ExpenseItem(name: item, cents: cents, category: category)]
            return entry
        }
        var ledger = Ledger()
        var served = receipt("The Place", "Chicken Chop", 2_500, day(2026, 9, 2))
        served.charges = ExpenseCharges(subtotal: 2_500, sstBasisPoints: 0, serviceBasisPoints: 1_000)
        ledger.expenses = [
            receipt("Restoran Ali Maju", "Nasi Lemak Ayam", 900, day(2026, 9, 1)), receipt("Restoran Ali Maju", "Nasi Lemak Ayam", 1_000, day(2026, 10, 1)),
            receipt("Ah Seng", "Teh Tarik", 250, day(2026, 9, 3), category: "餐饮"), receipt("Ah Seng", "Teh Tarik", 280, day(2026, 10, 3), category: "餐饮"),
            served, receipt("The Place", "Chicken Chop", 2_700, day(2026, 10, 2)),
            receipt("Pasar Borong Selayang", "Kangkung", 300, day(2026, 9, 4), category: "餐饮"), receipt("Pasar Borong Selayang", "Kangkung", 350, day(2026, 10, 4), category: "餐饮"),
            receipt("Kedai Ah Hock", "Beras Jasmine 5kg", 2_600, day(2026, 9, 5)), receipt("Kedai Ah Hock", "Beras Jasmine 5kg", 2_800, day(2026, 10, 5)),
            receipt("Watsons", "Colgate Toothpaste", 900, day(2026, 9, 6)), receipt("Watsons", "Colgate Toothpaste", 990, day(2026, 10, 6)),
        ]
        try ledger.savePriceCheck(PriceCheck(shop: "Starbucks", date: day(2026, 11, 1), items: [PriceCheck.Item(name: "Caffe Latte", unitCents: 1_500)]))
        try ledger.savePriceCheck(PriceCheck(shop: "Starbucks", date: day(2026, 11, 8), items: [PriceCheck.Item(name: "Caffe Latte", unitCents: 1_600)]))
        let names: [String] = PriceTracker.items(ledger).map(\.name).sorted()
        XCTAssertEqual(names, ["Beras Jasmine 5kg", "Colgate Toothpaste", "Kangkung"],
                       "Market greens, packed rice and toothpaste are followed; the restaurant, the stall's drinks, the served meal and café orders aren't")
        let latte = PriceCheck(shop: "Starbucks", date: day(2026, 11, 15), items: [PriceCheck.Item(name: "Caffe Latte", unitCents: 1_800)])
        XCTAssertEqual(PriceAlerts.dearer(in: latte, comparedWith: ledger), [])
        XCTAssertNotEqual(PriceScanView.savedMessage([], meal: true), PriceScanView.savedMessage([]), "Saving a meal says it isn't tracked")
    }

    func testHiddenShopsAndItemsLeaveTheTrackerButKeepThePayments() throws {
        var ledger = Ledger()
        ledger.expenses = [
            paidItem("Kedai Ah Hock", "Beras 5kg", 2_600, day(2026, 9, 1)), paidItem("Kedai Ah Hock", "Beras 5kg", 2_800, day(2026, 10, 1)),
            paidItem("Village Park", "Fried Chicken", 1_500, day(2026, 9, 2)), paidItem("Village Park", "Fried Chicken", 1_600, day(2026, 10, 2)),
            paidItem("Mart A", "Kangkung", 300, day(2026, 9, 3)), paidItem("Mart A", "Kangkung", 350, day(2026, 10, 3)),
        ]
        XCTAssertEqual(PriceTracker.items(ledger, hidden: PriceHidden.Lists.none).count, 3)
        var shops: String = PriceHidden.adding("Village Park", to: "")
        shops = PriceHidden.adding("Village Park", to: shops)
        XCTAssertEqual(PriceHidden.names(shops), ["Village Park"], "Hidden once")
        let items: String = PriceHidden.adding("kangkung", to: "")
        let names: [String] = PriceTracker.items(ledger, hidden: PriceHidden.lists(shops: shops, items: items)).map(\.name)
        XCTAssertEqual(names, ["Beras 5kg"], "A restaurant the rules missed and a hidden item are gone")
        XCTAssertEqual(ledger.expenses.count, 6, "The payments themselves stay")
        XCTAssertEqual(PriceHidden.removing("Village Park", from: shops), "")
    }

    @MainActor func testShopPricesNearbyFindTheCheapestShopForEachThingAndTheList() throws {
        let premises = """
        premise_code,premise,address,premise_type,state,district
        1,LOTUS'S KEPONG,"Jalan Kepong, 52100",Hypermarket,W.P. Kuala Lumpur,Kepong
        2,PASAR KEPONG,Jalan Pasar,Pasar Basah,W.P. Kuala Lumpur,Kepong
        3,AEON MID VALLEY,Lingkaran Syed Putra,Hypermarket,W.P. Kuala Lumpur,Lembah Pantai
        4,MYDIN SHAH ALAM,Seksyen 13,Hypermarket,Selangor,Petaling
        """
        let shops: [MarketShop] = MarketPrices.parseShops(premises)
        XCTAssertEqual(shops.count, 4)
        XCTAssertEqual(shops.first?.address, "Jalan Kepong, 52100", "A quoted address keeps its comma")
        XCTAssertEqual(MarketPrices.districts(in: "W.P. Kuala Lumpur", shops: shops), ["Kepong", "Lembah Pantai"])
        // The tail of a monthly file starts mid-line; the newest price at each shop counts.
        let csv = """
        3,1,9.90
        2026-12-01,1,100,9.50
        2026-12-01,2,100,8.80
        2026-12-03,1,100,9.20
        2026-12-02,3,100,7.00
        2026-12-03,1,200,5.00
        2026-12-03,2,200,5.40
        2026-12-03,4,100,6.00
        """
        let found = MarketPrices.shopPrices(csv, shops: [1, 2])
        XCTAssertEqual(found.date, "2026-12-03")
        XCTAssertEqual(found.prices[100]?.map(\.shop), [2, 1], "The market is cheaper than Lotus's newest price")
        XCTAssertEqual(found.prices[100]?.last?.cents, 920, "Lotus's newest price, not the older one")
        XCTAssertNil(found.prices[100]?.first(where: { $0.shop == 3 }), "Shops in other districts are left out")
        var local: [Int: MarketShop] = [:]
        for shop in shops where shop.district == "Kepong" { local[shop.code] = shop }
        let snapshot = MarketShopSnapshot(fetchedAt: Date(), state: "W.P. Kuala Lumpur", district: "Kepong", latestDate: found.date, shops: local, prices: found.prices)
        XCTAssertEqual(snapshot.cheapest(100, limit: 1).first?.cents, 880)
        let baskets: [ShopBasket] = snapshot.baskets(for: [100, 200, 300])
        XCTAssertEqual(baskets.map(\.shop.code), [1, 2], "Both have the two things; Lotus's is RM14.20 against RM14.20, so the lower code breaks the tie")
        XCTAssertEqual(baskets.first?.found, 2)
        XCTAssertEqual(baskets.first?.total, 1_420)
        let items = [MarketItem(code: 100, name: "TELUR AYAM GRED A", unit: "10 biji", group: "BARANGAN SEGAR", category: "TELUR"),
                     MarketItem(code: 200, name: "MINYAK MASAK TULEN CAP BURUH", unit: "1kg", group: "BARANGAN KERING", category: "MINYAK"),
                     MarketItem(code: 300, name: "AYAM BERSIH - STANDARD", unit: "1kg", group: "BARANGAN SEGAR", category: "AYAM")]
        XCTAssertEqual(MarketPrices.bestMatch(for: "Eggs", in: items)?.code, 100, "English is looked up in Malay")
        XCTAssertEqual(MarketPrices.bestMatch(for: "chicken", in: items)?.code, 300)
        XCTAssertNil(MarketPrices.bestMatch(for: "Detergent", in: items), "No clear match, no guess")
        XCTAssertEqual(NearbyBasketSection.codes(["Eggs", "Milo"], linked: ["Milo": 200], items: items), [100, 200])
    }

    func testEnglishReceiptWordsFindTheOfficialItemWithoutStretching() {
        let names = [(364, "SERBUK CILI BABAS"), (350, "SERBUK KARI IKAN BABAS"), (2109, "SABUN SERBUK BREEZE (PELBAGAI JENIS)"),
                     (1, "RED BULL (BOTOL)"), (2, "SUSU MARIGOLD HL"), (3, "AYAM BERSIH - SUPER"), (4, "KEPAK AYAM (CHICKEN WING)"),
                     (5, "BAWANG KECIL MERAH IMPORT (CHINA)"), (6, "BAWANG BESAR KUNING/HOLLAND"), (7, "SOS TIRAM MAGGI"), (8, "SOS CILI LIFE")]
        var items: [MarketItem] = []
        for (code, name) in names { items.append(MarketItem(code: code, name: name, unit: "1", group: "", category: "")) }
        func match(_ line: String) -> Int? { MarketPrices.bestMatch(for: line, in: items)?.code }
        XCTAssertEqual(match("CHICKEN WINGS 1KG"), 4, "Wings are kepak, not a whole chicken")
        XCTAssertEqual(match("RED ONION 1KG"), 5)
        XCTAssertEqual(match("BIG ONION"), 6)
        XCTAssertEqual(match("OYSTER SAUCE"), 7)
        XCTAssertEqual(match("CURRY POWDER"), 350)
        XCTAssertEqual(match("WASHING POWDER"), 2109, "Washing powder is soap, never chilli powder")
        XCTAssertNil(match("BABY POWDER"), "Powder alone is not enough")
        XCTAssertNil(match("INFANT FORMULA"), "Milk alone is not enough")
        XCTAssertNil(match("RED APPLE"), "A describing word does not name the item")
        XCTAssertEqual(match("RED BULL 250ML"), 1, "unless the next word matches too")
    }

    func testFestivalThemesFollowEachYearsCalendar() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = Festival.zone
        func date(_ year: Int, _ month: Int, _ day: Int) -> Date { calendar.date(from: DateComponents(year: year, month: month, day: day))! }
        XCTAssertEqual(Festival.chineseNewYear.day(in: 2026), date(2026, 2, 17), "Year of the Horse")
        XCTAssertEqual(Festival.chineseNewYear.day(in: 2027), date(2027, 2, 6))
        XCTAssertEqual(Festival.midAutumn.day(in: 2026), date(2026, 9, 25))
        XCTAssertEqual(Festival.deepavali.day(in: 2026), date(2026, 11, 8))
        XCTAssertEqual(Festival.hariRaya.day(in: 2026), date(2026, 3, 21), "As Malaysia kept it, a day after Mecca")
        XCTAssertEqual(Festival.hariRaya.day(in: 2027), date(2027, 3, 10))
        XCTAssertEqual(Festival.hariRayaHaji.day(in: 2027), date(2027, 5, 17))
        for year in 2031...2034 { XCTAssertNotNil(Festival.hariRaya.day(in: year)); XCTAssertNotNil(Festival.hariRayaHaji.day(in: year)) }
        XCTAssertEqual(Festival.current(on: date(2026, 2, 20)), .chineseNewYear)
        XCTAssertEqual(Festival.current(on: date(2026, 12, 24)), .christmas)
        XCTAssertEqual(Festival.current(on: date(2026, 8, 30)), .merdeka)
        XCTAssertEqual(Festival.current(on: date(2026, 11, 6)), .deepavali)
        XCTAssertNil(Festival.current(on: date(2026, 6, 15)), "No festival in mid-June 2026")
        XCTAssertEqual(Festival.current(on: date(2026, 2, 1)), .thaipusam)
        XCTAssertEqual(Festival.current(on: date(2026, 5, 31)), .wesak, "Wesak on its day, ahead of Kaamatan and Gawai either side")
        XCTAssertEqual(Festival.current(on: date(2026, 6, 1)), .gawai)
        XCTAssertEqual(Festival.current(on: date(2027, 1, 1)), .newYear)
        XCTAssertEqual(Festival.hariRayaHaji.day(in: 2026), date(2026, 5, 27))
        XCTAssertEqual(Festival.chineseNewYear.palette.count, 3)
        XCTAssertEqual(Festival.showing(on: date(2026, 6, 15), preview: "christmas"), .christmas, "A preview shows any festival now")
        XCTAssertNil(Festival.showing(on: date(2026, 6, 15), preview: ""), "No preview follows the date")
        XCTAssertEqual(Festival.allCases.count, 13)
        for festival in Festival.allCases {
            XCTAssertFalse(festival.effect.colors.isEmpty, festival.rawValue)
            XCTAssertEqual(festival.scene.count, 3, festival.rawValue)
        }
    }

    func testChristmasLastsTheSeasonAndCountsDown() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = Festival.zone
        func date(_ year: Int, _ month: Int, _ day: Int) -> Date { calendar.date(from: DateComponents(year: year, month: month, day: day))! }
        XCTAssertEqual(Festival.current(on: date(2026, 12, 1)), .christmas, "The Christmas season starts on 1 December")
        XCTAssertEqual(Festival.current(on: date(2026, 12, 6)), .christmas)
        XCTAssertEqual(Festival.current(on: date(2026, 12, 26)), .christmas)
        XCTAssertNil(Festival.current(on: date(2026, 11, 30)))
        XCTAssertEqual(Festival.current(on: date(2026, 12, 31)), .newYear)
        XCTAssertEqual(Festival.christmas.daysAway(from: date(2026, 12, 6)), 19)
        XCTAssertEqual(Festival.christmas.daysAway(from: date(2026, 12, 25)), 0)
        XCTAssertEqual(Festival.christmas.daysAway(from: date(2026, 12, 26)), -1, "Still celebrating on Boxing Day")
        XCTAssertEqual(Festival.christmas.daysAway(from: date(2026, 12, 28)), 362, "After the season, next year's")
        XCTAssertEqual(Festival.newYear.daysAway(from: date(2026, 12, 31)), 1)
        XCTAssertEqual(Festival.chineseNewYear.daysAway(from: date(2026, 2, 20)), -3)
        XCTAssertTrue(Festival.christmas.countdown(from: date(2026, 12, 6)).contains("19"))
        // Snow is tinted on a light page so it shows against white cards; white at night.
        let snow = Festival.christmas.effect
        XCTAssertFalse(snow.palette(dark: false).contains(.white))
        XCTAssertTrue(snow.palette(dark: true).contains(.white))
        XCTAssertTrue(snow.glyphList.isEmpty, "Snowflakes are drawn, not typed")
    }

    func testProductBarcodesAreCheckedAndLookedUp() throws {
        XCTAssertEqual(ProductBarcode.normalized("4006381333931"), "4006381333931", "A valid EAN-13")
        XCTAssertNil(ProductBarcode.normalized("4006381333932"), "A wrong check digit is a misread")
        XCTAssertEqual(ProductBarcode.normalized("7351 3537"), "73513537", "EAN-8, spaces ignored")
        XCTAssertEqual(ProductBarcode.normalized("036000291452"), "0036000291452", "UPC-A is kept as EAN-13")
        XCTAssertNil(ProductBarcode.normalized("12345"), "Too short for a product")
        XCTAssertNil(ProductBarcode.normalized("https://example.com"), "A QR link isn't a product")

        let found = """
        {"code":"9556001288042","product":{"product_name":"Milo Activ-Go","brands":"Nestlé,Milo","quantity":"1 kg"},"status":1,"status_verbose":"product found"}
        """
        let product = try XCTUnwrap(ProductBarcode.parseProduct(Data(found.utf8), code: "9556001288042"))
        XCTAssertEqual(product.brand, "Nestlé", "The first brand")
        XCTAssertEqual(product.title, "Nestlé Milo Activ-Go 1 kg")
        XCTAssertEqual(ScannedProduct(code: "1", name: "Milo Activ-Go 1kg", brand: "Milo", quantity: "1 kg").title, "Milo Activ-Go 1kg",
                       "No brand or size twice")
        let missing = """
        {"code":"9550000000000","status":0,"status_verbose":"product not found"}
        """
        XCTAssertNil(ProductBarcode.parseProduct(Data(missing.utf8), code: "9550000000000"))

        // Shared prices for one barcode keep its code, and take the product's name when they have none.
        let shared = """
        {"items":[{"id":7,"price":12.9,"product_code":"9556001288042","product":null,"location":{"osm_name":"Lotus's","osm_address_city":"Kuala Lumpur"},"date":"2026-12-01"}],"pages":1}
        """
        XCTAssertTrue(OpenPrices.parse(Data(shared.utf8)).prices.isEmpty, "No name, nothing to show")
        let named = OpenPrices.parse(Data(shared.utf8), fallbackName: product.title).prices
        XCTAssertEqual(named.first?.name, "Nestlé Milo Activ-Go 1 kg")
        XCTAssertEqual(named.first?.code, "9556001288042")
        XCTAssertEqual(named.first?.cents, 1290)

        // The tracked item a product is: most of its own words in the product's name.
        func tracked(_ name: String, _ cents: Int, day: Int) -> TrackedItem {
            let date = Calendar.current.date(from: DateComponents(year: 2026, month: 11, day: day))!
            let point = PricePoint(expenseID: name, itemID: name, name: name, date: date, shop: "Lotus's", unitCents: cents)
            return TrackedItem(key: TaxRelief.words(name).joined(separator: " "), points: [point])
        }
        let items = [tracked("MILO ACTIV-GO 1KG", 2_990, day: 3), tracked("MILO 3IN1 PEKET", 1_590, day: 9), tracked("GARDENIA BREAD", 450, day: 10)]
        XCTAssertEqual(ProductBarcode.match(product.title, in: items)?.name, "MILO ACTIV-GO 1KG")
        XCTAssertNil(ProductBarcode.match("Dutch Lady Milk 1L", in: items))

        let defaults = try XCTUnwrap(UserDefaults(suiteName: "barcodes-" + UUID().uuidString))
        PriceBarcodes.set("9556001288042", for: "milo activ go 1kg", defaults: defaults)
        XCTAssertEqual(PriceBarcodes.code(for: "milo activ go 1kg", defaults: defaults), "9556001288042")
        XCTAssertEqual(PriceBarcodes.itemKey(for: "9556001288042", defaults: defaults), "milo activ go 1kg")
        PriceBarcodes.set(nil, for: "milo activ go 1kg", defaults: defaults)
        XCTAssertNil(PriceBarcodes.itemKey(for: "9556001288042", defaults: defaults))
    }

    func testCheaperNearbyComparesWithWhatWasPaidOrTheDistrictsUsualPrice() throws {
        func shop(_ code: Int, _ name: String) -> MarketShop {
            MarketShop(code: code, name: name, address: "", type: "Hypermarket", state: "W.P. Kuala Lumpur", district: "Kepong")
        }
        let shops: [Int: MarketShop] = [1: shop(1, "LOTUS'S KEPONG"), 2: shop(2, "PASAR KEPONG"), 3: shop(3, "KEDAI AH SENG")]
        let prices: [Int: [ShopQuote]] = [
            100: [ShopQuote(shop: 2, cents: 800, date: "2026-12-03"), ShopQuote(shop: 1, cents: 950, date: "2026-12-03"), ShopQuote(shop: 3, cents: 1_050, date: "2026-12-02")],
            200: [ShopQuote(shop: 1, cents: 500, date: "2026-12-03"), ShopQuote(shop: 2, cents: 540, date: "2026-12-03")],
            300: [ShopQuote(shop: 1, cents: 1_190, date: "2026-12-03"), ShopQuote(shop: 2, cents: 1_200, date: "2026-12-03"), ShopQuote(shop: 3, cents: 1_210, date: "2026-12-03")]]
        let snapshot = MarketShopSnapshot(fetchedAt: Date(), state: "W.P. Kuala Lumpur", district: "Kepong", latestDate: "2026-12-03", shops: shops, prices: prices)
        let market = [MarketItem(code: 100, name: "TELUR AYAM GRED A", unit: "10 biji", group: "BARANGAN SEGAR", category: "TELUR"),
                      MarketItem(code: 200, name: "MINYAK MASAK TULEN CAP BURUH", unit: "1kg", group: "BARANGAN KERING", category: "MINYAK"),
                      MarketItem(code: 300, name: "AYAM BERSIH - STANDARD", unit: "1kg", group: "BARANGAN SEGAR", category: "AYAM")]

        // What's on the list: the oil is linked on its price page and was last bought for RM7.00.
        let date = Calendar.current.date(from: DateComponents(year: 2026, month: 11, day: 20))!
        let oil = TrackedItem(key: "cooking oil", points: [PricePoint(expenseID: "e", itemID: "i", name: "Cooking oil", date: date, shop: "Mydin", unitCents: 700)])
        let list = [ShoppingItem(name: "Cooking oil"), ShoppingItem(name: "Eggs"), ShoppingItem(name: "eggs"), ShoppingItem(name: "chicken"),
                    ShoppingItem(name: "Milo"), ShoppingItem(name: "Bread", done: true)]
        let needs = NearbyDeals.needs(list: list, items: [oil], links: ["cooking oil": 200])
        XCTAssertEqual(needs.names, ["Cooking oil", "Eggs", "chicken", "Milo"], "Once each, and not what's bought")
        XCTAssertEqual(needs.linked, ["Cooking oil": 200])
        XCTAssertEqual(needs.paid, ["Cooking oil": 700])

        let deals = NearbyDeals.find(names: needs.names, linked: needs.linked, paid: needs.paid, market: market, snapshot: snapshot)
        XCTAssertEqual(deals.map(\.name), ["Cooking oil", "Eggs"], "Largest saving first; chicken is only 10 sen under, Milo has no official price")
        XCTAssertEqual(deals.first?.saving, 200, "RM5.00 at Lotus's against the RM7.00 paid")
        XCTAssertEqual(deals.first?.fromPaid, true)
        XCTAssertEqual(deals.last?.usual, 950, "Eggs, never bought, against the district's middle price")
        XCTAssertEqual(deals.last?.shop.code, 2)
        XCTAssertEqual(deals.last?.fromPaid, false)
        XCTAssertTrue(NearbyDeals.message(deals).contains("Cooking oil"))
        XCTAssertTrue(NearbyDeals.message([]).isEmpty)
        // A linked item with no price paid falls back to the district's price, which needs three shops.
        XCTAssertTrue(NearbyDeals.find(names: ["Rice"], linked: ["Rice": 200], paid: [:], market: market, snapshot: snapshot).isEmpty)

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = Festival.zone
        func at(_ day: Int, _ hour: Int) -> Date { calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour))! }
        XCTAssertEqual(NearbyDeals.nextAlert(after: at(9, 10), calendar: calendar), at(12, 9), "From a Wednesday, that Saturday at 9:00")
        XCTAssertEqual(NearbyDeals.nextAlert(after: at(12, 10), calendar: calendar), at(19, 9), "After 9:00 on Saturday, the next one")
    }

    func testPriceTagsAndSharedPricesAreReadCarefully() throws {
        func line(_ text: String, _ height: Double) -> PriceTagLine { PriceTagLine(text: text, height: height) }
        let bread = PriceTag.parse([line("GARDENIA ORIGINAL CLASSIC", 0.05), line("ROTI PUTIH 400G", 0.04), line("RM 4.20", 0.12),
                                    line("RM 1.05 / 100G", 0.02), line("9556570311106", 0.02)])
        XCTAssertEqual(bread?.name, "GARDENIA ORIGINAL CLASSIC ROTI PUTIH 400G")
        XCTAssertEqual(bread?.price, "4.20", "The big price, not the unit price")
        XCTAssertEqual(PriceTag.parse([line("MILO ACTIV-GO 1KG", 0.05), line("WAS RM 25.90", 0.03), line("NOW RM 21.90", 0.06)])?.price, "21.90")
        XCTAssertEqual(PriceTag.parse([line("MILO 1KG", 0.05), line("WAS RM 25.90 NOW RM 21.90", 0.05)])?.price, "21.90", "Each price judged by its own label")
        XCTAssertEqual(PriceTag.parse([line("DUTCH LADY UHT 1L", 0.05), line("RM 6 99", 0.15)])?.price, "6.99", "Small cents beside a big ringgit")
        XCTAssertEqual(PriceTag.parse([line("100PLUS 500ML", 0.05), line("2 FOR RM5.00", 0.10)])?.price, "2.50", "The price of one in a multi-buy")
        XCTAssertNil(PriceTag.parse([line("Thank you", 0.05)]))

        let json = #"""
        {"items": [
          {"id": 1, "price": 9.9, "date": "2026-12-01", "price_is_discounted": false, "product": {"product_name": "MILO ACTIV-GO 1KG"}, "location": {"osm_name": "Giant Hypermarket", "osm_address_city": "Johor Bahru"}},
          {"id": 2, "price": 4.5, "date": "2026-11-20", "product_name": "Gardenia Bread 400g", "location": {"osm_name": "Village Grocer"}},
          {"id": 3, "price": 2, "date": "2026-11-21", "product": {"product_name": ""}}
        ], "pages": 2, "total": 152}
        """#
        let parsed = OpenPrices.parse(Data(json.utf8))
        XCTAssertEqual(parsed.pages, 2)
        XCTAssertEqual(parsed.prices.map(\.id), [1, 2], "A price without a product name is left out")
        XCTAssertEqual(parsed.prices.first?.cents, 990)
        XCTAssertEqual(parsed.prices.first?.city, "Johor Bahru")
        XCTAssertEqual(OpenPrices.matches(for: "Milo Activ-Go 1kg", in: parsed.prices).map(\.id), [1])
        XCTAssertEqual(OpenPrices.matches(for: "Gardenia bread", in: parsed.prices).map(\.id), [2])
        XCTAssertTrue(OpenPrices.matches(for: "Beras 5kg", in: parsed.prices).isEmpty)
    }

    func testForeignPricesAreFollowedInRinggit() {
        let drafts: [PriceDraft] = [PriceDraft(name: "Bread", price: "4.20"), PriceDraft(name: "Onigiri", price: "150.00"), PriceDraft(name: "Blank", price: "")]
        XCTAssertEqual(PriceDraft.inRinggit(Array(drafts.prefix(1)), rate: Decimal(string: "3.30")!).first?.price, "13.86", "S$4.20 at 3.30")
        XCTAssertEqual(PriceDraft.inRinggit([drafts[1]], rate: Decimal(string: "0.03")!).first?.price, "4.50", "¥150 at 0.03")
        XCTAssertEqual(PriceDraft.inRinggit([drafts[2]], rate: 3).first?.price, "")
    }

    func testScannedReceiptSaysWhichItemsAreDearer() throws {
        var ledger = Ledger()
        try ledger.savePriceCheck(PriceCheck(shop: "AEON", date: day(2026, 11, 1), items: [PriceCheck.Item(name: "Milk 1L", unitCents: 700), PriceCheck.Item(name: "Bread", unitCents: 400)]))
        let next = PriceCheck(shop: "AEON", date: day(2026, 11, 8), items: [PriceCheck.Item(name: "milk 1l", unitCents: 760), PriceCheck.Item(name: "Bread", unitCents: 410),
                                                                             PriceCheck.Item(name: "Jam", unitCents: 900)])
        XCTAssertEqual(PriceAlerts.dearer(in: next, comparedWith: ledger), ["milk 1l"], "Bread rose under 5% and jam is new")
    }

    func testShoppingListGroupsEachThingByItsCheapestShop() throws {
        var ledger = Ledger()
        try ledger.addShoppingItem("Milk", now: day(2026, 11, 1))
        try ledger.addShoppingItem(" milk ", now: day(2026, 11, 1))
        try ledger.addShoppingItem("Eggs", now: day(2026, 11, 2))
        try ledger.addShoppingItem("Batteries", now: day(2026, 11, 3))
        XCTAssertEqual(ledger.shoppingList.map(\.name), ["Milk", "Eggs", "Batteries"], "The same thing isn't added twice")
        XCTAssertThrowsError(try ledger.addShoppingItem("   "))
        let milk = TrackedItem(key: "dutch lady milk 1l", points: [pricePoint("AEON", 700, day(2026, 10, 1)), pricePoint("Lotus's", 760, day(2026, 10, 8))])
        let eggs = TrackedItem(key: "eggs", points: [pricePoint("AEON", 1_000, day(2026, 10, 2)), pricePoint("Lotus's", 900, day(2026, 10, 9))])
        let plan = ShoppingPlan(ledger.shoppingList, items: [milk, eggs])
        XCTAssertEqual(plan.stops.map(\.shop), ["AEON", "Lotus's"])
        XCTAssertEqual(plan.stops.first?.lines.first?.match?.key, "dutch lady milk 1l", "Matched on every word")
        XCTAssertEqual(plan.unpriced.map(\.item.name), ["Batteries"])
        XCTAssertEqual(plan.total, 1_600)
        XCTAssertEqual(plan.saving, 160)
        XCTAssertEqual(plan.remaining, 3)
        ledger.setShoppingItem(ledger.shoppingList[0].id, done: true)
        XCTAssertEqual(ShoppingPlan(ledger.shoppingList, items: [milk, eggs]).done.map(\.name), ["Milk"])
        try ledger.addShoppingItem("milk")
        XCTAssertEqual(ledger.shoppingList.count, 4, "Bought milk doesn't stop it going back on the list")
        ledger.clearDoneShopping()
        XCTAssertEqual(ledger.shoppingList.map(\.name), ["Eggs", "Batteries", "milk"])
        XCTAssertNoThrow(try ledger.validateMoneyPlanning())
        let decoded = try JSONDecoder().decode(Ledger.self, from: try JSONEncoder().encode(ledger))
        XCTAssertEqual(decoded.shoppingList, ledger.shoppingList)
    }

    // MARK: Monthly report

    func testMonthlyReportCountsEachDayAndWhatWasSaved() {
        var ledger = Ledger()
        ledger.expenses = [Expense(merchant: "A", cents: 1_000, date: day(2026, 2, 3)), Expense(merchant: "B", cents: 500, date: day(2026, 2, 3)),
                           Expense(merchant: "C", cents: 700, date: day(2026, 2, 28)), Expense(merchant: "D", cents: 900, date: day(2026, 3, 1))]
        var goal = SavingsGoal(name: "Trip", target: 100_000)
        goal.entries = [SavingsEntry(cents: 5_000, date: day(2026, 2, 10)), SavingsEntry(cents: 2_000, date: day(2026, 1, 10))]
        ledger.savingsGoals = [goal]
        let extras = ledger.monthlyReportExtras(day(2026, 2, 15))
        XCTAssertEqual(extras.daily.count, 28)
        XCTAssertEqual(extras.daily[2], 1_500)
        XCTAssertEqual(extras.daily[27], 700)
        XCTAssertEqual(extras.daily.reduce(0, +), ledger.monthlyReview(day(2026, 2, 15)).spent, "The same payments as the review")
        XCTAssertEqual(extras.saved, 5_000, "Only February's savings")
        XCTAssertEqual(extras.goals.first?.balance, 7_000)
        XCTAssertEqual(extras.year, 2026)
    }

    func testHealthSaysThisMonthsBudgetIsSetBeforeAFullMonthHasOne() throws {
        var ledger = Ledger()
        ledger.expenses = [Expense(merchant: "Lunch", cents: 1_000, date: day(2026, 11, 5))]
        let without = try XCTUnwrap(ledger.moneyHealth(now: day(2026, 12, 10)).parts.first { $0.kind == .budget })
        ledger.budgets["2026-12"] = 100_000
        let with = try XCTUnwrap(ledger.moneyHealth(now: day(2026, 12, 10)).parts.first { $0.kind == .budget })
        XCTAssertNil(with.score, "Only full months are scored")
        XCTAssertNotEqual(with.summary, without.summary, "A budget that is set isn't reported as missing")
    }

    // MARK: A budget that goes on, figures that add up, entries changed together

    func testABudgetGoesOnIntoTheNextMonthUntilItIsTakenAway() throws {
        var ledger = Ledger()
        ledger.setBudget(150_000, month: "2026-12")
        try ledger.postDue(now: day(2027, 1, 1))
        XCTAssertEqual(ledger.budgets["2027-01"], 150_000, "Over the end of the year too")
        XCTAssertEqual(ledger.budgetCarried(into: "2027-01"), "2026-12")
        ledger.setBudget(120_000, month: "2027-01")
        XCTAssertNil(ledger.budgetCarried(into: "2027-01"))
        XCTAssertEqual(ledger.budgets["2026-12"], 150_000, "The month before keeps its own")
        ledger.setBudget(nil, month: "2027-01")
        ledger.carryBudget(now: day(2027, 1, 20))
        XCTAssertNil(ledger.budgets["2027-01"], "Taken away stays away")
        ledger.carryBudget(now: day(2027, 2, 1))
        XCTAssertNil(ledger.budgets["2027-02"])
        let restored = try JSONDecoder().decode(Ledger.self, from: try JSONEncoder().encode(ledger))
        XCTAssertEqual(restored.budgetStopped, "2027-01", "Also after a backup")
        ledger.setBudget(90_000, month: "2027-02")
        ledger.carryBudget(now: day(2027, 3, 1))
        XCTAssertEqual(ledger.budgets["2027-03"], 90_000, "Set again, it goes on again")
    }

    func testAnOldBudgetOrAMonthsOwnIsLeftAlone() {
        var ledger = Ledger()
        ledger.budgets = ["2026-08": 100_000]
        ledger.carryBudget(now: day(2026, 12, 3))
        XCTAssertNil(ledger.budgets["2026-12"], "Four months without one")
        ledger.carryBudget(now: day(2026, 11, 3))
        XCTAssertEqual(ledger.budgets["2026-11"], 100_000)
        XCTAssertNil(ledger.budgets["2026-09"], "Months that are over stay as they were")
        ledger.budgets = ["2026-11": 100_000, "2026-12": 80_000, "2027-02": 70_000]
        ledger.carryBudget(now: day(2026, 12, 3))
        XCTAssertEqual(ledger.budgets["2026-12"], 80_000)
        ledger.carryBudget(now: day(2027, 1, 3))
        XCTAssertEqual(ledger.budgets["2027-01"], 80_000, "From the month before, not from a later one")
    }

    func testFiguresAddUpInTheAmountBox() throws {
        XCTAssertEqual(AmountSum.result("12.50 + 8.90"), "21.40")
        XCTAssertEqual(AmountSum.result("3 × 4.50 + 2"), "15.50", "Times goes first")
        XCTAssertEqual(AmountSum.result("20 − 2 × 3"), "14")
        XCTAssertEqual(AmountSum.result("10 − 2 − 3"), "5")
        XCTAssertEqual(AmountSum.result("0.1 + 0.2"), "0.30")
        XCTAssertEqual(AmountSum.result("12.50 + "), "12.50", "A key waiting for its figure changes nothing")
        for wrong in ["5 − 8", "5 − 5", "99999999 × 99999999", "1.234 + 1", "-5"] {
            XCTAssertThrowsError(try toCents(AmountSum.result(wrong)), wrong)
        }
        var sum = AmountSum()
        var amount = ""
        sum.press(.plus, on: &amount)
        XCTAssertEqual(amount, "", "Nothing to add to yet")
        sum.enter("12.50", into: &amount)
        XCTAssertFalse(sum.adds(upTo: amount))
        sum.press(.plus, on: &amount)
        sum.press(.minus, on: &amount)
        XCTAssertEqual(sum.shown(amount), "12.50 − ", "The second key takes the first one's place")
        XCTAssertEqual(amount, "12.50")
        sum.enter("12.50 − 2.5", into: &amount)
        XCTAssertEqual(amount, "10.00")
        XCTAssertEqual(sum.shown(amount), "12.50 − 2.5")
        XCTAssertEqual(sum.shown("7.00"), "7.00", "Filled in from elsewhere, the box shows that")
        sum.settle()
        XCTAssertEqual(sum.shown(amount), "10.00")
    }

    func testSeveralEntriesMoveOrGoTogether() throws {
        let start = day(2026, 11, 1)
        let maybank = BankAccount(name: "Maybank", openingCents: 100_000, openingDate: start)
        let cimb = BankAccount(name: "CIMB", openingCents: 50_000, openingDate: start)
        var ledger = Ledger()
        ledger.bankAccounts = [maybank, cimb]
        let lunch = Expense(bankAccountID: maybank.id, merchant: "Lunch", cents: 1_000, date: day(2026, 11, 5))
        let fuel = Expense(merchant: "Petronas", cents: 6_000, date: day(2026, 11, 6))
        var treat = Expense(merchant: "Cinema", cents: 3_000, date: day(2026, 11, 7))
        treat.paidByFriend = "Amy"; treat.shares = [Share(name: "Amy", cents: 1_500)]
        ledger.expenses = [lunch, fuel, treat]
        XCTAssertFalse(ledger.canChangeAccount(treat), "It left none of my accounts")
        XCTAssertThrowsError(try ledger.moveExpenses([lunch, treat], toAccount: cimb.id))
        XCTAssertEqual(ledger.expenses, [lunch, fuel, treat], "All of them or none")
        try ledger.moveExpenses([lunch, fuel], toAccount: cimb.id)
        XCTAssertEqual(ledger.bankBalance(maybank), 100_000)
        XCTAssertEqual(ledger.bankBalance(cimb), 43_000)
        XCTAssertThrowsError(try ledger.moveExpenses([lunch], toAccount: maybank.id), "It changed since it was chosen")
        let both = Array(ledger.expenses.prefix(2))
        XCTAssertEqual(ledger.deletable(both).count, 2)
        let before = ledger.expenses
        let deleted = try ledger.deleteLedgerExpenses(both)
        XCTAssertEqual(ledger.expenses.map(\.merchant), ["Cinema"])
        XCTAssertThrowsError(try ledger.deleteLedgerExpenses(both), "They are gone")
        try ledger.restoreDeletedRecords(deleted)
        XCTAssertEqual(Set(ledger.expenses.map(\.id)), Set(before.map(\.id)))
        XCTAssertEqual(ledger.bankBalance(cimb), 43_000)
    }
}
