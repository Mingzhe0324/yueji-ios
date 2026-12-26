import XCTest
@testable import YueJi

final class ReceiptCategoryAllocationTests: XCTestCase {
    func testFinalLineAmountsPreserveOwnershipCategoriesAndEveryCent() throws {
        let me = UUID(), friend = ReceiptPerson(name: "Alex")
        let people = [ReceiptPerson(id: me, name: "Me"), friend]
        let items = [ScannedReceipt.Item(name: "Lunch", amount: "10.00", people: [me], category: "餐饮"),
                     ScannedReceipt.Item(name: "Soap", amount: "20.00", people: [friend.id], category: "购物")]
        let saved = try ReceiptSplit.classifiedItems(items, total: 3151, people: people, myID: me, byItem: true)
        XCTAssertEqual(saved.map(\.cents), [1050, 2101])
        var entry = Expense(merchant: "Shop", cents: 3151, shares: [Share(name: "Alex", cents: 2101)])
        entry.items = saved
        try entry.validateItems(allowedCategories: ["餐饮", "购物"])
        XCTAssertEqual(entry.personalAmount(category: "餐饮"), 1050)
        XCTAssertEqual(entry.personalAmount(category: "购物"), 0)
        XCTAssertEqual(saved.reduce(0) { $0 + $1.cents }, entry.cents)
    }
    func testEqualSharingUsesTheSameFinalLineOwnershipForPreviewAndSave() throws {
        let me = UUID(), friend = ReceiptPerson(name: "Alex")
        let people = [ReceiptPerson(id: me, name: "Me"), friend]
        let items = [ScannedReceipt.Item(name: "A", amount: "1.00"), ScannedReceipt.Item(name: "B", amount: "2.00")]
        let saved = try ReceiptSplit.classifiedItems(items, total: 299, people: people, myID: me, byItem: false)
        let theirs = saved.reduce(0) { $0 + $1.friendGross("Alex") }
        var entry = Expense(merchant: "Shop", cents: 299, shares: [Share(name: "Alex", cents: theirs)])
        entry.items = saved
        try entry.validateItems()
        XCTAssertEqual(saved.reduce(0) { $0 + $1.personalGross } + theirs, 299)
    }
    func testOversizedAndUnassignedReceiptsAreNotSilentlyTruncated() throws {
        let item = ScannedReceipt.Item(name: "A", amount: "1.00")
        XCTAssertThrowsError(try ReceiptSplit.classifiedItems(Array(repeating: item, count: 101), total: 10100, people: [], myID: UUID(), byItem: false))
        XCTAssertThrowsError(try ReceiptSplit.classifiedItems([item], total: 100, people: [], myID: UUID(), byItem: true))
    }
}

final class GeminiReceiptDraftTests: XCTestCase {
    private func draft(currency: String = "MYR", total: String = "10.00") throws -> GeminiReceiptDraft {
        let object: [String: Any] = ["merchant": "Cafe", "date": "", "currency": currency,
            "subtotal": "10.00", "tax": "", "service": "", "discount": "", "rounding": "-0.01", "total": total,
            "items": [["name": "Rice", "amount": "10.00"]]]
        return try JSONDecoder().decode(GeminiReceiptDraft.self, from: JSONSerialization.data(withJSONObject: object))
    }
    func testMissingDateAndAmountsRemainMissingForReview() throws {
        let receipt = try draft().reviewedDraft()
        XCTAssertNil(receipt.date)
        XCTAssertEqual(receipt.tax, "")
        XCTAssertEqual(receipt.rounding, "-0.01")
        XCTAssertEqual(receipt.items.first?.amount, "10.00")
        XCTAssertFalse(receipt.scanNotice.isEmpty)
    }
    func testRejectsUnsupportedCurrenciesAndMalformedTotals() throws {
        XCTAssertThrowsError(try draft(currency: "XYZ").reviewedDraft())
        XCTAssertEqual(try draft(currency: "SGD").reviewedDraft().currency, "SGD", "A foreign receipt keeps its currency to be converted")
        XCTAssertThrowsError(try draft(total: "-10.00").reviewedDraft())
        XCTAssertThrowsError(try draft(total: "10.001").reviewedDraft())
    }
    func testReceiptWithNoCurrencyPrintedIsReadAsRinggit() throws {
        let receipt = try draft(currency: "").reviewedDraft()
        XCTAssertEqual(receipt.total, "10.00", "Bare amounts with no RM are ringgit")
        XCTAssertEqual(receipt.currency, "MYR")
        XCTAssertEqual(receipt.items.first?.amount, "10.00")
    }
}

final class ReceiptCurrencyTests: XCTestCase {
    func testTheCurrencyPrintedOnAReceiptIsFound() {
        XCTAssertEqual(ReceiptCurrency.detect("LOTUS'S\nMILO 1KG RM21.90\nTOTAL RM21.90"), "MYR")
        XCTAssertEqual(ReceiptCurrency.detect("FAIRPRICE\nBREAD S$2.50\nTOTAL S$2.50"), "SGD")
        XCTAssertEqual(ReceiptCurrency.detect("Starbucks US$5.20"), "USD", "US$ is not Singapore dollars")
        XCTAssertEqual(ReceiptCurrency.detect("INDOMARET\nAqua Rp 4.000\nTotal Rp4.000"), "IDR")
        XCTAssertEqual(ReceiptCurrency.detect("Lidl \u{20AC}2.99"), "EUR")
        XCTAssertEqual(ReceiptCurrency.detect("\u{30ED}\u{30FC}\u{30BD}\u{30F3} \u{00A5}150"), "JPY", "Yen beside Japanese")
        XCTAssertEqual(ReceiptCurrency.detect("\u{00A5}12.00"), "CNY")
        XCTAssertNil(ReceiptCurrency.detect("FORM NO 12\nTERM 3\nBREAD 4.20"), "RM inside a word is not ringgit")
        XCTAssertEqual(ScannedReceipt.parse("CAFE\nRice S$10.00\nTotal S$10.00").currency, "SGD")
        XCTAssertEqual(ScannedReceipt.parse("CAFE\nRice 10.00\nTotal 10.00").currency, "MYR", "No currency printed is ringgit")
    }
}

final class AppleOnDeviceAITests: XCTestCase {
    func testResearchHistoryExpiryCapacityAndAccountScope() {
        let now = Date(timeIntervalSince1970: 1800000000)
        func entry(_ age: TimeInterval, text: String = "Research") -> ResearchHistoryEntry {
            .init(id: UUID(), symbols: ["NASDAQ:AAPL"], text: text, generatedAt: "2026-11-04T00:00:00Z", savedAt: now.addingTimeInterval(-age))
        }
        let newest = entry(0), oldest = entry(29 * 86400)
        let values = ResearchHistory.retained([entry(30 * 86400), oldest, entry(-1), newest, entry(0, text: String(repeating: "x", count: 100001))], now: now)
        XCTAssertEqual(values.map(\.id), [newest.id, oldest.id])
        XCTAssertEqual(ResearchHistory.retained((0..<25).map { entry(Double($0)) }, now: now).count, 20)
        XCTAssertNotEqual(ResearchHistory.fileName(scope: "project:a"), ResearchHistory.fileName(scope: "project:b"))
        XCTAssertNotEqual(ResearchHistory.fileName(scope: "project:a"), ResearchHistory.fileName(scope: "other:a"))
        XCTAssertFalse(ResearchHistory.fileName(scope: "../../user").contains("/"))
    }
    func testStockSymbolsRequireExchangeAndRejectMarkup() {
        XCTAssertEqual(ObservedStock.normalized(" nasdaq:nvda "), "NASDAQ:NVDA")
        XCTAssertEqual(ObservedStock.normalized("NYSE:BRK.B"), "NYSE:BRK.B")
        for input in ["AAPL", "NASDAQ:", "NASDAQ:AAPL</script>", "NASDAQ:AAPL?x=1", "NASDAQ:AAPL\nNYSE:TSM"] {
            XCTAssertNil(ObservedStock.normalized(input))
        }
        let saved = ObservedStock.saved("nasdaq:nvda\nNASDAQ:NVDA\ninvalid\nHKEX:700")
        XCTAssertEqual(saved.map(\.symbol), ["NASDAQ:NVDA", "HKEX:700"])
        XCTAssertEqual(Set(ObservedStock.examples.map(\.symbol)).count, ObservedStock.examples.count)
        XCTAssertTrue(ObservedStock.examples.allSatisfy { ObservedStock.normalized($0.symbol) == $0.symbol })
    }
    func testStockDirectoryCoverageAndWatchlistMigration() {
        for stock in ObservedStock.examples {
            XCTAssertNotNil(stock.profile, stock.symbol)
            XCTAssertEqual(stock.profile?.symbol, stock.symbol)
            XCTAssertFalse(stock.profile?.industry.isEmpty ?? true)
        }
        let saved = ObservedStock.saved("NYSE:WMT\nNASDAQ:WMT\nSIX:ROG\nSIX:ROP")
        XCTAssertEqual(saved.map(\.symbol), ["NASDAQ:WMT", "SIX:ROP"])
        XCTAssertEqual(ObservedStock.normalized("SIX:ROG"), "SIX:ROG", "Do not discard historical reports after ticker changes")
        XCTAssertNil(ObservedStock(symbol: "MYX:UNKNOWN", name: "Unknown").profile)
    }
    private let transcript = "Cafe\nMYR\nRice 10.00\nSubtotal 10.00\nTax 0.60\nService 1.00\nTotal 11.60\nCash 20.00"
    private func draft(_ changes: [String: Any] = [:]) throws -> GeminiReceiptDraft {
        var object: [String: Any] = ["merchant": "Cafe", "date": "", "currency": "MYR",
            "subtotal": "10.00", "tax": "0.60", "service": "1.00", "discount": "", "rounding": "", "total": "11.60",
            "items": [["name": "Rice", "amount": "10.00"]]]
        object.merge(changes) { _, new in new }
        return try JSONDecoder().decode(GeminiReceiptDraft.self, from: JSONSerialization.data(withJSONObject: object))
    }
    func testCloudRequiresExplicitNewProviderSelection() {
        XCTAssertTrue(YueJiAI.usesApple(nil))
        XCTAssertTrue(YueJiAI.usesApple("apple"))
        XCTAssertTrue(YueJiAI.usesApple("unknown"))
        XCTAssertTrue(YueJiAI.usesApple("true"), "Old boolean cloud flags cannot authorize cloud routing")
        XCTAssertFalse(YueJiAI.usesApple("gemini"))
    }
    func testMixedProvidersPreserveLegacyChoiceAndStayIndependent() throws {
        let suite = "ai-provider-test-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        for feature in YueJiAI.Feature.allCases {
            XCTAssertEqual(YueJiAI.provider(for: feature, defaults: defaults), "apple")
        }
        defaults.set("gemini", forKey: YueJiAI.providerKey)
        for feature in YueJiAI.Feature.allCases {
            XCTAssertEqual(YueJiAI.provider(for: feature, defaults: defaults), "gemini")
        }
        defaults.set("apple", forKey: YueJiAI.Feature.bank.key)
        defaults.set("apple", forKey: YueJiAI.Feature.category.key)
        XCTAssertEqual(YueJiAI.provider(for: .receipt, defaults: defaults), "gemini")
        XCTAssertEqual(YueJiAI.provider(for: .bank, defaults: defaults), "apple")
        XCTAssertEqual(YueJiAI.provider(for: .category, defaults: defaults), "apple")
        defaults.set("unknown", forKey: YueJiAI.Feature.receipt.key)
        XCTAssertEqual(YueJiAI.provider(for: .receipt, defaults: defaults), "apple")
        XCTAssertEqual(defaults.string(forKey: YueJiAI.providerKey), "gemini")
    }
    func testCategoryOutputCannotInventCategories() throws {
        let data = try YueJiAI.validatedCategory("餐饮", categories: ["餐饮", "交通"])
        XCTAssertEqual(try JSONDecoder().decode(AssistantResult.self, from: data).category, "餐饮")
        XCTAssertThrowsError(try YueJiAI.validatedCategory("unknown model category", categories: ["餐饮"]))
        XCTAssertEqual(try JSONDecoder().decode(AssistantResult.self, from: YueJiAI.validatedCategory("", categories: ["餐饮"])).category, "")
    }
    func testLocalReceiptRequiresPrintedAmountsNamesAndBalancedTotals() throws {
        let receipt = try YueJiAI.groundedReceipt(draft(), text: transcript)
        XCTAssertEqual(receipt.total, "11.60")
        XCTAssertEqual(receipt.items.map(\.name), ["Rice"])
        XCTAssertEqual(ReceiptOCR.quality(receipt), 4)
        XCTAssertEqual(try YueJiAI.groundedReceipt(draft(), text: transcript.replacingOccurrences(of: "MYR", with: "RM10.00")).total, "11.60")
        let bare: String = transcript.replacingOccurrences(of: "MYR\n", with: "")
        XCTAssertEqual(try YueJiAI.groundedReceipt(draft(["currency": ""]), text: bare).total, "11.60", "No RM printed is still a ringgit receipt")
        let singapore: String = transcript.replacingOccurrences(of: "MYR", with: "SGD")
        XCTAssertEqual(try YueJiAI.groundedReceipt(draft(["currency": "SGD"]), text: singapore).currency, "SGD")
        XCTAssertThrowsError(try YueJiAI.groundedReceipt(draft(["total": "12.00"]), text: transcript))
        XCTAssertThrowsError(try YueJiAI.groundedReceipt(draft(["total": "20.00"]), text: transcript), "Cash tendered is not the balanced total")
        XCTAssertThrowsError(try YueJiAI.groundedReceipt(draft(["merchant": "Invented Shop"]), text: transcript))
        XCTAssertThrowsError(try YueJiAI.groundedReceipt(draft(["merchantAddress": "Invented Address"]), text: transcript))
        XCTAssertThrowsError(try YueJiAI.groundedReceipt(draft(["merchantPhone": "0123456789"]), text: transcript))
        XCTAssertThrowsError(try YueJiAI.groundedReceipt(draft(["items": [["name": "Noodles", "amount": "10.00"]]]), text: transcript))
        XCTAssertThrowsError(try YueJiAI.groundedReceipt(draft(["items": [["name": "Total", "amount": "10.00"]]]), text: transcript))
        XCTAssertThrowsError(try YueJiAI.groundedReceipt(draft(["date": "2026-10-01"]), text: transcript))
        XCTAssertThrowsError(try YueJiAI.groundedReceipt(draft(), text: transcript.replacingOccurrences(of: "MYR", with: "USD")))
        XCTAssertThrowsError(try YueJiAI.groundedReceipt(draft(), text: transcript + "\nUSD 2.00"))
        XCTAssertThrowsError(try YueJiAI.groundedReceipt(draft(["currency": "USD"]), text: transcript))
    }
    func testInvalidLocalInputsFailBeforeInference() async {
        do { _ = try await YueJiAI.classify(text: "", merchant: "", categories: ["餐饮"]); XCTFail("Empty input accepted") } catch { }
        do { _ = try await YueJiAI.bank(body: String(repeating: "x", count: 3001), title: "", source: ""); XCTFail("Oversized notice accepted") } catch { }
        do { _ = try await YueJiAI.receipt(text: String(repeating: "x", count: 6001)); XCTFail("Oversized receipt accepted") } catch { }
    }
}

final class BankAccountTests: XCTestCase {
    let opening = Date(timeIntervalSince1970: 1_700_000_000)

    func testObservedPublicBankShopeePaymentUpdatesBalanceAndSpendingOnce() throws {
        let body = "FPX Payment: You have paid RM57.14 to Shopee MarketPlace via MyPB."
        for suffix in [nil, "1234"] as [String?] {
            var account = BankAccount(name: "Public Bank", openingCents: 100000, openingDate: opening)
            account.automaticSource = "Public Bank"
            account.automaticSuffix = suffix
            var ledger = Ledger(); ledger.bankAccounts = [account]
            _ = try ledger.receiveTNG(body: body, title: "Money Paid", date: opening, eventID: "pb-shopee-5714")
            let expense = try XCTUnwrap(ledger.expenses.first)
            XCTAssertEqual(expense.merchant, "Shopee MarketPlace")
            XCTAssertEqual(expense.cents, 5714)
            XCTAssertEqual(expense.source, "Public Bank")
            XCTAssertEqual(expense.personalSpending, 5714)
            XCTAssertNil(expense.tripID)
            XCTAssertEqual(monthKey(expense.date), monthKey(opening))
            XCTAssertEqual(expense.bankAccountID, suffix == nil ? account.id : nil)
            XCTAssertEqual(ledger.bankBalance(account), suffix == nil ? 94286 : 100000)
            _ = try ledger.receiveTNG(body: body, title: "Money Paid", date: opening, eventID: "pb-shopee-5714")
            XCTAssertEqual(ledger.expenses.count, 1)
            XCTAssertEqual(ledger.tngNotices.count, 1)
        }
    }

    func testTransferFullNamePhraseMatching() {
        XCTAssertTrue(transferNameMatches("TAN LAY K/CHONG MING ZHE", owner: "chong  ming zhe"))
        XCTAssertFalse(transferNameMatches("CHONG MING ZHENG", owner: "CHONG MING ZHE"))
        XCTAssertFalse(transferNameMatches("CHONG MING", owner: "CHONG MING ZHE"))
        XCTAssertFalse(transferNameMatches("OTHER PERSON", owner: "CHONG MING ZHE"))
    }

    func testTNGReceiptCreditsOnceBeforeIncomeConfirmation() throws {
        var account = BankAccount(name: "TNG", openingCents: 10000, openingDate: opening)
        account.automaticSource = "TNG"
        var ledger = Ledger(); ledger.bankAccounts = [account]
        let body = "OTHER PERSON has transferred RM150.00 to you. Tap here to check the transaction details."
        _ = try ledger.receiveTNG(body: body, title: "You've received money!", date: opening, eventID: "receipt")
        let notice = try XCTUnwrap(ledger.tngNotices.first)
        XCTAssertEqual(ledger.bankBalance(account), 25000)
        XCTAssertFalse(notice.isConfirmedIncome)
        // Re-delivery of the same transaction keeps its identifier.
        _ = try ledger.receiveTNG(body: body, title: "You've received money!", date: opening, eventID: "receipt")
        XCTAssertEqual(ledger.tngNotices.count, 1)
        XCTAssertEqual(ledger.bankBalance(account), 25000)
        // Without a transaction identifier, matching content is kept for review.
        _ = try ledger.receiveTNG(body: body, title: "You've received money!", date: opening, eventID: nil)
        XCTAssertEqual(ledger.tngNotices.count, 2)
        XCTAssertEqual(ledger.tngNotices.last?.possibleDuplicate, true)
        XCTAssertEqual(ledger.bankBalance(account), 25000)
        try ledger.resolveTNGIncoming(id: notice.id, purpose: "income", date: opening)
        XCTAssertEqual(ledger.bankBalance(account), 25000)
        try ledger.reopenTNGIncoming(id: notice.id)
        XCTAssertEqual(ledger.bankBalance(account), 25000)
        try ledger.resolveTNGIncoming(id: notice.id, purpose: "ignored", date: opening)
        XCTAssertEqual(ledger.bankBalance(account), 10000)
    }

    func testDistinctTNGReceiptReferencesCreditBothTransactions() throws {
        var account = BankAccount(name: "TNG", openingCents: 10000, openingDate: opening)
        account.automaticSource = "TNG"
        var ledger = Ledger(); ledger.bankAccounts = [account]
        let body = "OTHER PERSON has transferred RM150.00 to you. Tap here to check the transaction details."
        for reference in ["receipt-one", "receipt-two"] {
            _ = try ledger.receiveTNG(body: body, title: "You've received money!", date: opening, eventID: reference)
        }
        XCTAssertEqual(ledger.bankBalance(account), 40000)
        XCTAssertEqual(ledger.tngNotices.count, 2)
        XCTAssertTrue(ledger.tngNotices.allSatisfy { !$0.possibleDuplicate && !$0.isConfirmedIncome })
        _ = try ledger.receiveTNG(body: body, title: "You've received money!", date: opening, eventID: "receipt-two")
        XCTAssertEqual(ledger.bankBalance(account), 40000)
        XCTAssertEqual(ledger.tngNotices.count, 2)
    }

    func testLegacyTransferRuleDoesNotPairNewNoticesOrResumeAfterRestore() throws {
        var source = BankAccount(name: "TNG", openingCents: 10000, openingDate: opening)
        var target = BankAccount(name: "Ryt", openingCents: 20000, openingDate: opening)
        source.automaticSource = "TNG"; target.automaticSource = "Ryt Bank"
        var ledger = Ledger(); ledger.bankAccounts = [source, target]
        let outgoing = "You have successfully transferred RM 0.10 to CHONG MING ZHE."
        let incoming = "You've received RM0.10 from CHONG MING ZHE on 30/10/2026, 6:51 PM (GMT+8)."
        let stamp = try XCTUnwrap(parseBankNotification(incoming, title: "Your money is in!")?.transactionDate)
        source.transferDestinationID = target.id; source.transferOwnerName = "CHONG MING ZHE"
        source.transferRuleSince = stamp.addingTimeInterval(-60)
        ledger.bankAccounts[0] = source
        _ = try ledger.receiveTNG(body: outgoing, title: "DuitNow Transfer is successful!", date: stamp, eventID: "out", now: stamp, sourceApp: "TNG")
        XCTAssertTrue(ledger.bankTransfers.isEmpty)
        _ = try ledger.receiveTNG(body: incoming, title: "Your money is in!", date: stamp, eventID: "in", now: stamp, sourceApp: "Ryt Bank")
        XCTAssertTrue(ledger.bankTransfers.isEmpty)
        XCTAssertEqual(ledger.bankBalance(source), 10000)
        XCTAssertEqual(ledger.bankBalance(target), 20000)
        XCTAssertTrue(ledger.expenses.isEmpty)
        XCTAssertTrue(ledger.incomes.isEmpty)
        _ = try ledger.receiveTNG(body: incoming, title: "Your money is in!", date: stamp, eventID: "in", now: stamp, sourceApp: "Ryt Bank")
        XCTAssertTrue(ledger.bankTransfers.isEmpty)
        let id = try XCTUnwrap(ledger.tngNotices.first?.id)
        var restored = try JSONDecoder().decode(Ledger.self, from: JSONEncoder().encode(ledger))
        try restored.assignNoticeAccount(id: id, accountID: source.id)
        XCTAssertTrue(restored.bankTransfers.isEmpty)
        XCTAssertTrue(restored.tngNotices.allSatisfy { $0.resolution == nil })
    }

    func testAutomaticTransferRefusesAmbiguousCandidates() throws {
        var source = BankAccount(name: "TNG", openingCents: 10000, openingDate: opening)
        let target = BankAccount(name: "Ryt", openingCents: 0, openingDate: opening)
        source.automaticSource = "TNG"; source.transferDestinationID = target.id
        source.transferOwnerName = "Owner"; source.transferRuleSince = opening
        var out = TNGNotice(body: "out", title: "", date: opening, usesReceivedDate: false, kind: "transfer", status: "transfer", cents: 10, party: "Owner")
        out.bankAccountID = source.id
        var incoming = TNGNotice(body: "in", title: "", date: opening, usesReceivedDate: false, kind: "incoming", status: "pending", cents: 10, party: "Owner")
        incoming.bankAccountID = target.id
        var another = incoming; another.id = UUID().uuidString
        var ledger = Ledger(); ledger.bankAccounts = [source, target]; ledger.tngNotices = [out, incoming, another]
        try ledger.assignNoticeAccount(id: out.id, accountID: source.id)
        XCTAssertTrue(ledger.bankTransfers.isEmpty)
    }

    func testTransferConservesMoneyAndEditDeleteRecalculateBothAccounts() throws {
        let bank = BankAccount(name: "Maybank", openingCents: 50000, openingDate: opening)
        let wallet = BankAccount(name: "TNG", openingCents: 2000, openingDate: opening)
        var ledger = Ledger(); ledger.bankAccounts = [bank, wallet]
        let transfer = BankTransfer(fromAccountID: bank.id, toAccountID: wallet.id, cents: 10000, date: opening)
        try ledger.saveBankTransfer(transfer, replacing: nil)
        XCTAssertEqual(ledger.bankBalance(bank), 40000)
        XCTAssertEqual(ledger.bankBalance(wallet), 12000)
        XCTAssertEqual(ledger.bankBalance(bank) + ledger.bankBalance(wallet), 52000)
        XCTAssertTrue(ledger.expenses.isEmpty)
        XCTAssertTrue(ledger.incomes.isEmpty)
        var edited = transfer; edited.cents = 5000
        try ledger.saveBankTransfer(edited, replacing: transfer)
        XCTAssertEqual(ledger.bankBalance(bank), 45000)
        XCTAssertEqual(ledger.bankBalance(wallet), 7000)
        XCTAssertThrowsError(try ledger.deleteBankTransfer(transfer))
        try ledger.deleteBankTransfer(edited)
        XCTAssertEqual(ledger.bankBalance(bank), 50000)
        XCTAssertEqual(ledger.bankBalance(wallet), 2000)
    }

    func testTransferValidationIsAtomicAndOpeningCutoffIsPerAccount() throws {
        let bank = BankAccount(name: "Bank", openingCents: 50000, openingDate: opening)
        let wallet = BankAccount(name: "TNG", openingCents: 12000, openingDate: opening.addingTimeInterval(60))
        var ledger = Ledger(); ledger.bankAccounts = [bank, wallet]
        let transfer = BankTransfer(fromAccountID: bank.id, toAccountID: wallet.id, cents: 10000, date: opening)
        var invalid = transfer; invalid.toAccountID = bank.id
        XCTAssertThrowsError(try ledger.saveBankTransfer(invalid, replacing: nil))
        invalid = transfer; invalid.toAccountID = "missing"
        XCTAssertThrowsError(try ledger.saveBankTransfer(invalid, replacing: nil))
        invalid = transfer; invalid.cents = -1
        XCTAssertThrowsError(try ledger.saveBankTransfer(invalid, replacing: nil))
        XCTAssertTrue(ledger.bankTransfers.isEmpty)
        try ledger.saveBankTransfer(transfer, replacing: nil)
        XCTAssertThrowsError(try ledger.saveBankTransfer(transfer, replacing: nil))
        XCTAssertEqual(ledger.bankBalance(bank), 40000)
        XCTAssertEqual(ledger.bankBalance(wallet), 12000)
        let data = try JSONEncoder().encode(ledger)
        let restored = try JSONDecoder().decode(Ledger.self, from: data)
        XCTAssertEqual(restored.bankTransfers, [transfer])
        XCTAssertEqual(restored.bankBalance(bank), 40000)
        var legacy = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        legacy.removeValue(forKey: "bankTransfers")
        let old = try JSONDecoder().decode(Ledger.self, from: JSONSerialization.data(withJSONObject: legacy))
        XCTAssertTrue(old.bankTransfers.isEmpty)
    }

    func testTNGWithoutSuffixMatchesOnlyAfterSuffixRuleIsCleared() throws {
        var account = BankAccount(name: "TNG", openingCents: 10000, openingDate: opening)
        account.automaticSource = "TNG"
        account.automaticSuffix = "1234"
        var ledger = Ledger(); ledger.bankAccounts = [account]
        _ = try ledger.receiveTNG(body: "You have paid RM6.00 for Shop.", date: opening, eventID: "suffix-missing")
        XCTAssertNil(ledger.expenses.first?.bankAccountID)
        XCTAssertEqual(ledger.bankBalance(account), 10000)
        ledger.bankAccounts[0].automaticSuffix = nil
        _ = try ledger.receiveTNG(body: "You have paid RM8.00 for Cafe.", date: opening.addingTimeInterval(300), eventID: "suffix-cleared")
        XCTAssertEqual(ledger.expenses.last?.bankAccountID, account.id)
        XCTAssertEqual(ledger.bankBalance(account), 9200)
        XCTAssertNil(ledger.expenses.first?.bankAccountID)
    }

    func testAssignExistingApplePayMovesBalanceWithoutDuplicatingPayment() throws {
        let first = BankAccount(name: "First", openingCents: 10000, openingDate: opening)
        let second = BankAccount(name: "Second", openingCents: 5000, openingDate: opening)
        var ledger = Ledger(); ledger.bankAccounts = [first, second]
        _ = try ledger.addPayment(amount: 20, merchant: "Shop", currency: "MYR", date: opening, eventID: "assign-existing")
        let id = try XCTUnwrap(ledger.expenses.first?.id)
        try ledger.assignApplePayAccount(id: id, accountID: first.id)
        XCTAssertEqual(ledger.bankBalance(first), 8000)
        try ledger.assignApplePayAccount(id: id, accountID: second.id)
        XCTAssertEqual(ledger.bankBalance(first), 10000)
        XCTAssertEqual(ledger.bankBalance(second), 3000)
        XCTAssertEqual(ledger.expenses.count, 1)
        XCTAssertThrowsError(try ledger.assignApplePayAccount(id: id, accountID: "missing"))
        XCTAssertEqual(ledger.expenses.first?.bankAccountID, second.id)
        try ledger.assignApplePayAccount(id: id, accountID: nil)
        XCTAssertEqual(ledger.bankBalance(second), 5000)
    }

    func testApplePayAccountSurvivesQueuedDeliveryAndDoesNotDoubleDebit() throws {
        let account = BankAccount(name: "Card account", openingCents: 10000, openingDate: opening)
        var ledger = Ledger(); ledger.bankAccounts = [account]
        var delivery = AutomationDelivery(kind: "applePay", date: opening, eventID: "wallet-route", amount: 20, merchant: "Shop")
        delivery.bankAccountID = account.id
        let decoded = try JSONDecoder().decode(AutomationDelivery.self, from: JSONEncoder().encode(delivery))
        _ = try ledger.applyDelivery(decoded)
        XCTAssertEqual(ledger.expenses.first?.bankAccountID, account.id)
        XCTAssertEqual(ledger.bankBalance(account), 8000)
        _ = try ledger.applyDelivery(decoded)
        XCTAssertEqual(ledger.bankBalance(account), 8000)
    }

    func testApplePayMissingAccountCannotChargeAnotherAccount() throws {
        var ledger = Ledger()
        XCTAssertThrowsError(try ledger.addPayment(amount: 20, merchant: "Shop", currency: "MYR", date: opening, eventID: "missing-card", bankAccountID: "old-account"))
        XCTAssertTrue(ledger.expenses.isEmpty)
        XCTAssertTrue(try ledger.addPayment(amount: 20, merchant: "Shop", currency: "MYR", date: opening, eventID: "legacy-shortcut"))
        XCTAssertNil(ledger.expenses.first?.bankAccountID)
    }

    func testAutomaticPaymentRoutesOnceAndRuleChangesDoNotMoveHistory() throws {
        let wallet = BankAccount(name: "TNG", openingCents: 10000, openingDate: opening, automaticSource: "TNG")
        var ledger = Ledger(); ledger.bankAccounts = [wallet]
        let body = "You have paid RM35.00 for Shop."
        _ = try ledger.receiveTNG(body: body, date: opening, eventID: "route-once")
        XCTAssertEqual(ledger.expenses.first?.bankAccountID, wallet.id)
        XCTAssertEqual(ledger.bankBalance(wallet), 6500)
        _ = try ledger.receiveTNG(body: body, date: opening, eventID: "route-once")
        XCTAssertEqual(ledger.bankBalance(wallet), 6500)
        ledger.bankAccounts[0].automaticSource = nil
        XCTAssertEqual(ledger.bankBalance(wallet), 6500)
        let restored = try LocalStore.decode(LocalStore.encode(ledger))
        XCTAssertEqual(restored.bankBalance(wallet), 6500)
    }

    func testBankSuffixMatchingDoesNotGuessBetweenAccounts() {
        let first = BankAccount(name: "CIMB savings", openingCents: 0, openingDate: opening, automaticSource: "CIMB", automaticSuffix: "1234")
        let second = BankAccount(name: "CIMB current", openingCents: 0, openingDate: opening, automaticSource: "CIMB", automaticSuffix: "5678")
        var ledger = Ledger(); ledger.bankAccounts = [first, second]
        XCTAssertEqual(ledger.automaticBankAccount(source: "CIMB OCTO", suffix: "1234"), first.id)
        XCTAssertNil(ledger.automaticBankAccount(source: "CIMB", suffix: nil))
        XCTAssertNil(ledger.automaticBankAccount(source: "CIMB", suffix: "9999"))
        XCTAssertNil(ledger.automaticBankAccount(source: "Apple Pay", suffix: "1234"))
        ledger.bankAccounts[1].automaticSuffix = "1234"
        XCTAssertNil(ledger.automaticBankAccount(source: "CIMB", suffix: "1234"))
    }

    func testNotificationIncomeRequiresConfirmationAndReopeningReversesBalance() throws {
        let account = BankAccount(name: "Maybank", openingCents: 10000, openingDate: opening)
        var notice = TNGNotice(body: "Income", title: "", date: opening, usesReceivedDate: false, kind: "incoming", status: "pending", cents: 2500, party: "Salary")
        notice.sourceBank = "Maybank"
        notice.bankAccountID = account.id
        var ledger = Ledger(); ledger.bankAccounts = [account]; ledger.tngNotices = [notice]
        XCTAssertEqual(ledger.bankBalance(account), 10000)
        try ledger.resolveTNGIncoming(id: notice.id, purpose: "income", date: opening)
        XCTAssertEqual(ledger.bankBalance(account), 12500)
        try ledger.reopenTNGIncoming(id: notice.id)
        XCTAssertEqual(ledger.bankBalance(account), 10000)
    }

    func testManualNoticeAssignmentUpdatesLinkedExpenseWithoutDoubleCounting() throws {
        let account = BankAccount(name: "TNG", openingCents: 10000, openingDate: opening)
        var ledger = Ledger(); ledger.bankAccounts = [account]
        _ = try ledger.receiveTNG(body: "You have paid RM35.00 for Shop.", date: opening, eventID: "manual-route")
        let notice = try XCTUnwrap(ledger.tngNotices.first)
        XCTAssertEqual(ledger.bankBalance(account), 10000)
        try ledger.assignNoticeAccount(id: notice.id, accountID: account.id)
        XCTAssertEqual(ledger.bankBalance(account), 6500)
        try ledger.assignNoticeAccount(id: notice.id, accountID: nil)
        XCTAssertEqual(ledger.bankBalance(account), 10000)
    }

    func testBalanceUsesFullPaymentNotPersonalShareAndIgnoresOtherAccounts() {
        let account = BankAccount(name: "Maybank", openingCents: 100_000, openingDate: opening)
        var expense = Expense(merchant: "Dinner", cents: 6000, date: opening, shares: [Share(name: "Alex", cents: 3000)])
        expense.bankAccountID = account.id
        var income = IncomeEntry(source: "Salary", cents: 20_000, date: opening)
        income.bankAccountID = account.id
        var ledger = Ledger(expenses: [expense, Expense(merchant: "Unassigned", cents: 5000, date: opening)])
        ledger.bankAccounts = [account]; ledger.incomes = [income]
        XCTAssertEqual(ledger.bankBalance(account), 114_000)
        ledger.expenses[0].cents = 7000
        XCTAssertEqual(ledger.bankBalance(account), 113_000)
        ledger.expenses.removeFirst()
        XCTAssertEqual(ledger.bankBalance(account), 120_000)
    }

    func testOpeningCutoffAndRefundToOriginalAccount() {
        let account = BankAccount(name: "CIMB", openingCents: 5000, openingDate: opening)
        var expense = Expense(merchant: "Before opening", cents: 2000, date: opening.addingTimeInterval(-60))
        expense.bankAccountID = account.id
        expense.refunds = [RefundRecord(cents: 500, date: opening, personalCents: 500, shares: [:])]
        var ledger = Ledger(expenses: [expense]); ledger.bankAccounts = [account]
        XCTAssertEqual(ledger.bankBalance(account), 5500)
        ledger.expenses[0].refunds?[0].receivedByMe = false
        XCTAssertEqual(ledger.bankBalance(account), 5000)
        ledger.expenses[0].date = opening
        ledger.expenses[0].paidByFriend = "Alex"
        XCTAssertEqual(ledger.bankBalance(account), 5000)
    }

    func testAccountsRoundTripAndLegacyBackupDefaults() throws {
        let account = BankAccount(name: "Savings", openingCents: 0, openingDate: opening, institution: "CIMB Bank")
        var ledger = Ledger(); ledger.bankAccounts = [account]
        let restored = try LocalStore.decode(LocalStore.encode(ledger))
        XCTAssertEqual(restored.bankAccounts, [account])
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: LocalStore.encode(ledger)) as? [String: Any])
        var accounts = try XCTUnwrap(object["bankAccounts"] as? [[String: Any]])
        accounts[0].removeValue(forKey: "institution")
        object["bankAccounts"] = accounts
        let legacyAccount = try LocalStore.decode(JSONSerialization.data(withJSONObject: object)).bankAccounts.first
        XCTAssertEqual(legacyAccount?.name, account.name)
        XCTAssertNil(legacyAccount?.institution)
        object.removeValue(forKey: "bankAccounts")
        XCTAssertTrue(try LocalStore.decode(JSONSerialization.data(withJSONObject: object)).bankAccounts.isEmpty)
    }

    func testInvalidOrMissingAccountRejected() throws {
        var ledger = Ledger()
        ledger.bankAccounts = [BankAccount(name: " ", openingCents: 0, openingDate: opening)]
        XCTAssertThrowsError(try ledger.validated())
        ledger.bankAccounts = []
        var expense = Expense(merchant: "Missing account", cents: 100)
        expense.bankAccountID = "missing"
        ledger.expenses = [expense]
        XCTAssertThrowsError(try ledger.validated())
    }
}

final class BankNotificationAITests: XCTestCase {
    private let stamp = Date(timeIntervalSince1970: 1_790_000_000)
    private let payment = "You made an online payment of RM12.50 to SHOP."
    private func proposal(_ body: String, kind: String = "payment", amount: String = "12.50", party: String = "SHOP", peer: String = "", suffix: String = "", completed: Bool = true) -> BankNotificationAnalysis {
        BankNotificationAnalysis(kind: kind, amount: amount, currency: "MYR", party: party, accountSuffix: suffix, transferPeer: peer, evidence: body, completed: completed)
    }
    private func account(_ name: String) -> BankAccount {
        var value = BankAccount(name: name, openingCents: 10000, openingDate: stamp.addingTimeInterval(-60))
        value.automaticSource = name
        return value
    }
    func testVerifiedPaymentDebitsMatchedAccountOnceAndKeepsOriginalText() throws {
        let bank = account("Public Bank")
        var ledger = Ledger(); ledger.bankAccounts = [bank]
        var delivery = AutomationDelivery(kind: "notification", body: payment, title: "Money Paid")
        delivery.sourceApp = "Public Bank"; delivery.receivedAt = stamp
        let result = try ledger.applyDelivery(delivery, analysis: proposal(payment), automaticBalances: true)
        XCTAssertNotNil(result.expenseID)
        XCTAssertEqual(ledger.bankBalance(bank), 8750)
        XCTAssertEqual(ledger.tngNotices.first?.body, payment)
        _ = try ledger.applyDelivery(delivery, analysis: proposal(payment), automaticBalances: true)
        delivery.id = UUID().uuidString
        _ = try ledger.applyDelivery(delivery, analysis: proposal(payment), automaticBalances: true)
        XCTAssertEqual(ledger.expenses.count, 1)
        XCTAssertEqual(ledger.bankBalance(bank), 8750)
    }
    func testUnmatchedAccountAndDisabledAILeaveUnfamiliarPaymentPending() throws {
        for enabled in [false, true] {
            var ledger = Ledger()
            _ = try ledger.receiveTNG(body: payment, date: stamp, eventID: nil, sourceApp: "Public Bank", analysis: proposal(payment), automaticBalances: enabled)
            XCTAssertTrue(ledger.expenses.isEmpty)
            XCTAssertEqual(ledger.tngNotices.first?.status, "pending")
        }
    }
    func testRejectsInventedAmountWrongDirectionFailedAndAmbiguousNotifications() {
        XCTAssertNil(proposal(payment, amount: "99.00").checked(body: payment, title: "", source: "Public Bank"))
        XCTAssertNil(proposal(payment, kind: "incoming").checked(body: payment, title: "", source: "Public Bank"))
        XCTAssertNil(proposal(payment, party: "INVENTED").checked(body: payment, title: "", source: "Public Bank"))
        XCTAssertNil(proposal(payment, suffix: "1234").checked(body: payment, title: "", source: "Public Bank"))
        XCTAssertNil(proposal(payment, completed: false).checked(body: payment, title: "", source: "Public Bank"))
        for body in [payment + " Payment failed.", payment + " Available balance RM100.00"] {
            XCTAssertNil(proposal(body).checked(body: body, title: "", source: "Public Bank"))
        }
    }
    func testConfirmedIncomingCreditsBalanceWithoutInventingIncomeAndNoDoubleCreditAfterConfirmation() throws {
        let bank = account("Public Bank")
        var ledger = Ledger(); ledger.bankAccounts = [bank]
        let body = "You have received RM12.50 from OWNER."
        _ = try ledger.receiveTNG(body: body, date: stamp, eventID: "credit", sourceApp: "Public Bank", automaticBalances: true)
        XCTAssertEqual(ledger.bankBalance(bank), 11250)
        XCTAssertTrue(ledger.incomes.isEmpty)
        let id = try XCTUnwrap(ledger.tngNotices.first?.id)
        XCTAssertFalse(ledger.tngNotices[0].isConfirmedIncome)
        try ledger.resolveTNGIncoming(id: id, purpose: "income", date: stamp)
        XCTAssertEqual(ledger.bankBalance(bank), 11250)
        let restored = try LocalStore.decode(LocalStore.encode(ledger))
        XCTAssertEqual(restored.bankBalance(bank), 11250)
    }
    func testAITransferNeedsConfirmationEvenWithLegacyRouteInEitherArrivalOrder() throws {
        for reversed in [false, true] {
            var bank = account("Public Bank"); let wallet = account("TNG")
            bank.transferDestinationID = wallet.id; bank.transferOwnerName = "OWNER"; bank.transferRuleSince = stamp.addingTimeInterval(-30)
            var ledger = Ledger(); ledger.bankAccounts = [bank, wallet]
            let out = "You have paid RM10.00 to TNG for a reload."
            let incoming = "You have received RM10.00 from OWNER."
            for isIncoming in (reversed ? [true, false] : [false, true]) {
                _ = try ledger.receiveTNG(body: isIncoming ? incoming : out, date: stamp, eventID: isIncoming ? "in" : "out",
                    sourceApp: isIncoming ? "TNG" : "Public Bank",
                    analysis: isIncoming ? nil : proposal(out, kind: "topup", amount: "10.00", party: "TNG", peer: "TNG"), automaticBalances: true)
            }
            XCTAssertTrue(ledger.bankTransfers.isEmpty)
            XCTAssertEqual(ledger.bankBalance(bank), 10000)
            XCTAssertEqual(ledger.bankBalance(wallet), 11000)
            XCTAssertTrue(ledger.expenses.isEmpty)
            XCTAssertTrue(ledger.incomes.isEmpty)
            XCTAssertTrue(ledger.tngNotices.allSatisfy { $0.resolution == nil })
        }
    }
    func testAITransferCannotGuessMissingSideOrOverrideLocalPayment() throws {
        let bank = account("Public Bank"); let wallet = account("TNG")
        var ledger = Ledger(); ledger.bankAccounts = [bank, wallet]
        let out = "You have paid RM10.00 to TNG for a reload."
        _ = try ledger.receiveTNG(body: out, date: stamp, eventID: "out", sourceApp: "Public Bank",
                                 analysis: proposal(out, kind: "topup", amount: "10.00", party: "TNG", peer: "TNG"), automaticBalances: true)
        XCTAssertTrue(ledger.bankTransfers.isEmpty)
        XCTAssertTrue(ledger.expenses.isEmpty)
        XCTAssertEqual(ledger.bankBalance(bank), 10000)
        let ordinary = "You have paid RM12.50 to SHOP."
        _ = try ledger.receiveTNG(body: ordinary, date: stamp, eventID: "payment", sourceApp: "Public Bank",
                                 analysis: proposal(ordinary, kind: "incoming"), automaticBalances: true)
        XCTAssertEqual(ledger.expenses.count, 1)
        XCTAssertEqual(ledger.bankBalance(bank), 8750)
    }
}

final class EverydayToolsTests: XCTestCase {
    private var calendar: Calendar {
        var value = Calendar(identifier: .gregorian)
        value.timeZone = TimeZone(identifier: "Asia/Kuala_Lumpur")!
        return value
    }
    private func day(_ year: Int, _ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day))!
    }
    func testCalendarIncludesLeapDayAndExcludesNextMonthMidnight() {
        let ledger = Ledger(expenses: [
            Expense(merchant: "Shared lunch", cents: 3000, date: day(2024, 2, 29), shares: [Share(name: "Alex", cents: 1000)]),
            Expense(merchant: "Next month", cents: 5000, date: day(2024, 3, 1))
        ])
        let days = ledger.spendingCalendar(month: day(2024, 2, 15), calendar: calendar)
        XCTAssertEqual(days.count, 29)
        XCTAssertEqual(days.reduce(0) { $0 + $1.total }, 2000)
        XCTAssertEqual(days.last?.entries.count, 1)
        XCTAssertEqual(days.first?.total, 0)
    }
    func testCalendarHandlesDaylightSavingWithoutDroppingDays() {
        var local = Calendar(identifier: .gregorian)
        local.timeZone = TimeZone(identifier: "America/New_York")!
        let month = local.date(from: DateComponents(year: 2026, month: 3, day: 1))!
        let days = Ledger().spendingCalendar(month: month, calendar: local)
        XCTAssertEqual(days.count, 31)
        XCTAssertEqual(Set(days.map(\.date)).count, 31)
        XCTAssertTrue(days.allSatisfy { local.component(.hour, from: $0.date) == 0 })
    }
    func testCoolingListRoundTripsAndOldBackupsDefaultToEmpty() throws {
        let item = CoolingPurchase(name: "Headphones", cents: 25000, createdAt: day(2026, 10, 1), reviewAt: day(2026, 10, 4))
        var ledger = Ledger(); ledger.coolingPurchases = [item]
        let encoded = try LocalStore.encode(ledger)
        XCTAssertEqual(try LocalStore.decode(encoded).coolingPurchases, [item])
        var old = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        old.removeValue(forKey: "coolingPurchases")
        XCTAssertTrue(try LocalStore.decode(JSONSerialization.data(withJSONObject: old)).coolingPurchases.isEmpty)
    }
    func testCoolingDecisionDoesNotCreateExpenseAndRejectsStaleUpdates() throws {
        let item = CoolingPurchase(name: "Headphones", cents: 25000, createdAt: day(2026, 10, 1), reviewAt: day(2026, 10, 4))
        var ledger = Ledger(); ledger.coolingPurchases = [item]
        try ledger.updateCoolingPurchase(item, decision: .buy)
        XCTAssertTrue(ledger.expenses.isEmpty)
        XCTAssertEqual(ledger.coolingPurchases.first?.decision, .buy)
        XCTAssertThrowsError(try ledger.updateCoolingPurchase(item, decision: .declined))
        var invalid = item; invalid.cents = 0
        XCTAssertThrowsError(try invalid.validate())
        invalid = item; invalid.reviewAt = day(2026, 9, 30)
        XCTAssertThrowsError(try invalid.validate())
        ledger.coolingPurchases = [item, item]
        XCTAssertThrowsError(try ledger.validated())
    }
}

final class YearReviewTests: XCTestCase {
    private let calendar = InsightCalendar.make()
    private func day(_ year: Int, _ month: Int, _ day: Int, hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    func testYearStoryTellsTheYearInCards() throws {
        let ledger = Ledger(expenses: [
            Expense(merchant: "Lotus's", cents: 5000, date: day(2026, 1, 3), category: "购物"),
            Expense(merchant: "Lotus's", cents: 4000, date: day(2026, 1, 10), category: "购物"),
            Expense(merchant: "lotus's", cents: 3000, date: day(2026, 1, 11), category: "购物"),
            Expense(merchant: "IKEA", cents: 90000, date: day(2026, 2, 1), category: "购物"),
            Expense(merchant: "Grab", cents: 1500, date: day(2026, 2, 2), category: "交通"),
        ])
        let now = day(2026, 2, 10)
        let story = MoonStory(ledger: ledger, snapshot: YearSnapshot(ledger: ledger, year: 2026, now: now), now: now)
        XCTAssertTrue(story.ongoing, "February: the year so far")
        XCTAssertEqual(story.total, 103_500)
        XCTAssertEqual(story.favourite?.visits, 3, "Lotus's, however it's written, is the place paid most often")
        XCTAssertEqual(story.favourite?.cents, 12_000)
        XCTAssertEqual(story.biggest?.name, "IKEA")
        XCTAssertEqual(story.biggest?.cents, 90_000)
        XCTAssertEqual(story.busiest, 2)
        XCTAssertEqual(story.topCategory?.category, "购物")
        XCTAssertEqual(story.topShare, 102_000.0 / 103_500.0, accuracy: 0.0001)
        // From 3 January to 10 February: 39 days, 5 with spending; 12 to 31 January is the longest quiet run.
        XCTAssertEqual(story.noSpendDays, 34)
        XCTAssertEqual(story.longestNoSpend, 20)
        XCTAssertEqual(story.cards, [.opening, .total, .busiest, .category, .place, .biggest, .calm, .closing], "Five days written down are no sky of stars yet")
        XCTAssertEqual(story.spent.prefix(3), [12_000, 91_500, 0])
        XCTAssertEqual(story.last, 2)
        XCTAssertEqual(story.categories.map(\.category), ["购物", "交通"])

        let finished = MoonStory(ledger: ledger, snapshot: YearSnapshot(ledger: ledger, year: 2026, now: day(2027, 1, 5)), now: day(2027, 1, 5))
        XCTAssertFalse(finished.ongoing)
        XCTAssertEqual(finished.last, 12)
        let single = Ledger(expenses: [Expense(merchant: "Grab", cents: 1500, date: day(2026, 3, 2), category: "交通")])
        let quiet = MoonStory(ledger: single, snapshot: YearSnapshot(ledger: single, year: 2026, now: day(2026, 3, 2)), now: day(2026, 3, 2))
        XCTAssertFalse(quiet.cards.contains(.place), "One visit isn't a favourite")
        XCTAssertFalse(quiet.cards.contains(.busiest), "The biggest of one month says nothing")

        XCTAssertEqual(MoonStory.featuredYear(day(2026, 12, 20), calendar: calendar), 2026)
        XCTAssertEqual(MoonStory.featuredYear(day(2027, 1, 5), calendar: calendar), 2026)
        XCTAssertNil(MoonStory.featuredYear(day(2026, 12, 10), calendar: calendar))
        XCTAssertEqual(calendar.component(.year, from: MoonStory.reviewDate(day(2027, 1, 5), calendar: calendar)), 2026, "January opens on last year")
        XCTAssertEqual(calendar.component(.year, from: MoonStory.reviewDate(day(2026, 6, 5), calendar: calendar)), 2026)
    }

    func testYearCountsSpendingExactlyAsTheOverviewDoes() throws {
        let ledger = Ledger(expenses: [
            Expense(merchant: "Lunch", cents: 4000, date: day(2026, 1, 5), category: "餐饮"),
            // Ali's share is not my spending.
            Expense(merchant: "Dinner", cents: 9000, date: day(2026, 1, 5, hour: 20), category: "餐饮",
                    shares: [Share(name: "Ali", cents: 3000)]),
            Expense(merchant: "Aeon", cents: 3200, date: day(2026, 3, 9),
                    items: [ExpenseItem(name: "Lunch", cents: 1600, category: "餐饮"),
                            ExpenseItem(name: "Paper", cents: 1600, category: "购物")]),
            Expense(merchant: "Grab", cents: 1500, date: day(2026, 10, 2), category: "交通"),
            Expense(merchant: "Last year", cents: 9900, date: day(2025, 12, 31)),
            // Paid for Ali alone: nothing of it is mine.
            Expense(merchant: "Cinema", cents: 2000, date: day(2026, 4, 1), category: "娱乐", shares: [Share(name: "Ali", cents: 2000)]),
        ])
        let year = YearSnapshot(ledger: ledger, year: 2026, now: day(2026, 10, 24))
        for month in 1...12 {
            XCTAssertEqual(year.months[month - 1], OverviewSnapshot(ledger: ledger, month: day(2026, month, 1)).personal, "Month \(month)")
        }
        XCTAssertEqual((1...12).reduce(0) { $0 + OverviewSnapshot(ledger: ledger, month: day(2026, $1, 1)).counted }, year.entries, "The same number of payments")
        XCTAssertEqual(year.total, 4000 + 6000 + 3200 + 1500)
        XCTAssertEqual(year.entries, 4)
        let fifth = calendar.startOfDay(for: day(2026, 1, 5))
        XCTAssertEqual(year.days[fifth], SpendingDay(cents: 10000, entries: 2))
        XCTAssertEqual(year.biggestDay, fifth)
        XCTAssertEqual(year.busiestMonth, 1)
        // Items spread over their categories, as in the Overview.
        XCTAssertEqual(year.categories.first { $0.category == "餐饮" }?.cents, 4000 + 6000 + 1600)
        XCTAssertEqual(year.categories.first { $0.category == "购物" }?.cents, 1600)
        XCTAssertEqual(year.merchants.map(\.name), ["Dinner", "Lunch", "Aeon", "Grab"])
        XCTAssertEqual(year.earliestYear, 2025)
        // 1 January to 24 October 2026, with spending on three of those days.
        XCTAssertEqual(year.trackedDays, 297)
        XCTAssertEqual(year.noSpendDays, 294)
        XCTAssertEqual(year.trackedMonths, 10)
        XCTAssertEqual(year.monthlyAverage, 1470)
        // Records only began on the last day of 2025: no comparison with a part-year.
        XCTAssertNil(year.previousSamePeriod)
        XCTAssertNil(year.change)
    }

    func testComparesWithTheSameDatesOfTheYearBefore() throws {
        let ledger = Ledger(expenses: [
            Expense(merchant: "A", cents: 1000, date: day(2025, 1, 10)),
            Expense(merchant: "B", cents: 2000, date: day(2025, 10, 24)),
            Expense(merchant: "After the same date", cents: 5000, date: day(2025, 11, 3)),
            Expense(merchant: "C", cents: 4500, date: day(2026, 2, 1)),
        ])
        let year = YearSnapshot(ledger: ledger, year: 2026, now: day(2026, 10, 24))
        XCTAssertEqual(year.previousSamePeriod, 3000)
        XCTAssertEqual(try XCTUnwrap(year.change), 0.5, accuracy: 0.0001)

        let last = YearSnapshot(ledger: ledger, year: 2025, now: day(2026, 10, 24))
        XCTAssertEqual(last.total, 8000)
        XCTAssertNil(last.previousSamePeriod)
        // A past year counts from its first entry to its end.
        XCTAssertEqual(last.trackedFrom, calendar.startOfDay(for: day(2025, 1, 10)))
        XCTAssertEqual(last.trackedDays, 356)

        let future = YearSnapshot(ledger: ledger, year: 2027, now: day(2026, 10, 24))
        XCTAssertEqual(future.total, 0)
        XCTAssertEqual(future.trackedDays, 0)
        XCTAssertNil(future.previousSamePeriod)
    }

    func testHeatStepsUseQuartilesAndTheLargestDayIsDarkest() {
        let few = SpendingHeatScale(amounts: [0, 1000, 4000])
        XCTAssertEqual(few.level(0), 0)
        XCTAssertEqual(few.level(1000), 1)
        XCTAssertEqual(few.level(2500), 3)
        XCTAssertEqual(few.level(4000), 4)
        // One huge day does not wash the others out.
        let many = SpendingHeatScale(amounts: [100, 200, 300, 400, 500, 600, 700, 800, 100_000])
        XCTAssertEqual(many.level(100), 1)
        XCTAssertEqual(many.level(400), 2)
        XCTAssertEqual(many.level(600), 3)
        XCTAssertEqual(many.level(800), 4)
        XCTAssertEqual(many.level(100_000), 4)
    }

    func testProjectionWorkerPreparesTheSameYear() async throws {
        let ledger = Ledger(expenses: [Expense(merchant: "Tea", cents: 800, date: day(2026, 4, 2))])
        let now = day(2026, 10, 24)
        let prepared = try await LedgerProjectionWorker().year(ledger: ledger, year: 2026, now: now)
        XCTAssertEqual(prepared, YearSnapshot(ledger: ledger, year: 2026, now: now))
    }
}

final class SpendingAlertTests: XCTestCase {
    private let calendar = InsightCalendar.make()
    private func day(_ year: Int, _ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
    }
    private var now: Date { day(2026, 10, 24) }

    /// July to September: RM 300 of food by the 24th and a RM 500 dinner on the 28th, which
    /// a like-for-like comparison on the 24th must leave out; RM 20 of transport and a RM 50
    /// shopping purchase each month.
    private func history() -> [Expense] {
        var entries: [Expense] = []
        for month in [7, 8, 9] {
            entries.append(Expense(merchant: "Kopitiam", cents: 10000, date: day(2026, month, 3), category: "餐饮"))
            entries.append(Expense(merchant: "Kopitiam", cents: 10000, date: day(2026, month, 12), category: "餐饮"))
            entries.append(Expense(merchant: "Kopitiam", cents: 10000, date: day(2026, month, 20), category: "餐饮"))
            entries.append(Expense(merchant: "Steakhouse", cents: 50000, date: day(2026, month, 28), category: "餐饮"))
            entries.append(Expense(merchant: "Grab", cents: 2000, date: day(2026, month, 5), category: "交通"))
            entries.append(Expense(merchant: "Shopee", cents: 5000, date: day(2026, month, 8), category: "购物"))
        }
        return entries
    }

    func testCategoryAheadOfItsUsualPaceBySameDay() async throws {
        let ledger = Ledger(expenses: history() + [
            Expense(merchant: "Kopitiam", cents: 20000, date: day(2026, 10, 2), category: "餐饮"),
            Expense(merchant: "Kopitiam", cents: 20000, date: day(2026, 10, 9), category: "餐饮"),
            Expense(merchant: "Kopitiam", cents: 20000, date: day(2026, 10, 18), category: "餐饮"),
        ])
        let alerts = SpendingAlerts.make(ledger: ledger, month: now, now: now)
        let food = try XCTUnwrap(alerts.first { $0.kind == .category })
        XCTAssertEqual(food.category, "餐饮")
        XCTAssertEqual(food.cents, 60000)
        XCTAssertEqual(food.usual, 30000)
        XCTAssertEqual(food.rise, 100)
        XCTAssertEqual(food.throughDay, 24)
        // All spending is ahead as well, and comes first: RM 600 against RM 370 by the 24th.
        XCTAssertEqual(alerts.first?.kind, .overall)
        XCTAssertEqual(alerts.first?.usual, 37000)
        // RM 200 meals are twice a typical one: not a large purchase.
        XCTAssertFalse(alerts.contains { $0.kind == .purchase })
        XCTAssertFalse(alerts.contains { $0.category == "交通" || $0.category == "购物" })
        // The Overview's projection gives the same answer.
        let prepared = try await LedgerProjectionWorker().spendingAlerts(ledger: ledger, month: now, now: now)
        XCTAssertEqual(prepared, alerts)
    }

    func testQuietWithoutTwoEarlierMonthsOfRecords() {
        let ledger = Ledger(expenses: [
            Expense(merchant: "Kopitiam", cents: 10000, date: day(2026, 9, 3), category: "餐饮"),
            Expense(merchant: "Banquet", cents: 90000, date: day(2026, 10, 10), category: "餐饮"),
        ])
        XCTAssertTrue(SpendingAlerts.make(ledger: ledger, month: now, now: now).isEmpty)
        // A month still to come has nothing to say either.
        XCTAssertTrue(SpendingAlerts.make(ledger: Ledger(expenses: history()), month: day(2026, 12, 1), now: now).isEmpty)
    }

    func testEarlyInTheMonthOnlyALargePurchaseStandsOut() throws {
        let early = day(2026, 10, 3)
        let ledger = Ledger(expenses: history() + [
            Expense(id: "big", merchant: "Ikea", cents: 45000, date: day(2026, 10, 2), category: "购物"),
        ])
        let alerts = SpendingAlerts.make(ledger: ledger, month: early, now: early)
        XCTAssertEqual(alerts.count, 1)
        let purchase = try XCTUnwrap(alerts.first)
        XCTAssertEqual(purchase.kind, .purchase)
        XCTAssertEqual(purchase.expenseID, "big")
        XCTAssertEqual(purchase.merchant, "Ikea")
        XCTAssertEqual(purchase.usual, 5000)
        XCTAssertEqual(purchase.multipleText, "9")
    }

    func testPurchaseExplainsItsCategoryAndScheduledOrTravelSpendingIsLeftOut() {
        let ledger = Ledger(expenses: history() + [
            Expense(id: "sofa", merchant: "Ikea", cents: 60000, date: day(2026, 10, 15), category: "购物"),
            // A renewal is expected, never a surprising purchase.
            Expense(merchant: "Annual plan", cents: 60000, date: day(2026, 10, 16), category: "娱乐", recurringKey: "plan:3"),
            // Travel books have budgets of their own.
            Expense(merchant: "Hotel", cents: 90000, date: day(2026, 10, 17), category: "其他", tripID: "trip"),
        ])
        let alerts = SpendingAlerts.make(ledger: ledger, month: now, now: now)
        XCTAssertTrue(alerts.contains { $0.kind == .purchase && $0.expenseID == "sofa" })
        XCTAssertFalse(alerts.contains { $0.kind == .category && $0.category == "购物" })
        XCTAssertFalse(alerts.contains { $0.category == "其他" })
        XCTAssertFalse(alerts.contains { $0.kind == .purchase && $0.category == "娱乐" })
        XCTAssertTrue(alerts.contains { $0.kind == .newCategory && $0.category == "娱乐" })
        // Hotel spending is not in the overall pace: RM 1,200 of the RM 2,100 recorded.
        XCTAssertEqual(alerts.first { $0.kind == .overall }?.cents, 120000)
    }

    func testHiddenAlertsAreKeptPerMonth() {
        let month = monthKey(Date())
        var stored = SpendingAlerts.dismissing("category:餐饮", month: month, in: "")
        stored = SpendingAlerts.dismissing("overall", month: month, in: stored)
        stored = SpendingAlerts.dismissing("overall", month: month, in: stored)
        XCTAssertEqual(SpendingAlerts.dismissed(stored, month: month), ["category:餐饮", "overall"])
        XCTAssertTrue(SpendingAlerts.dismissed(stored, month: "1999-01").isEmpty)
        XCTAssertFalse(SpendingAlerts.dismissing("overall", month: month, in: "1999-01|overall").contains("1999-01"))
    }

    func testNotificationsAtMostDailyEachOnceAndNeverForPurchases() {
        let month = "2026-10"
        let purchase = SpendingAlert(kind: .purchase, category: "购物", cents: 45000, usual: 5000, expenseID: "big")
        let food = SpendingAlert(kind: .category, category: "餐饮", cents: 60000, usual: 30000, throughDay: 24)
        let overall = SpendingAlert(kind: .overall, cents: 90000, usual: 50000, throughDay: 24)
        XCTAssertEqual(UnusualSpendingNotifier.next([purchase, food], month: month, sent: [], lastSent: nil, now: now), food)
        XCTAssertEqual(UnusualSpendingNotifier.next([overall, food], month: month, sent: ["2026-10|overall"], lastSent: nil, now: now), food)
        XCTAssertNil(UnusualSpendingNotifier.next([food], month: month, sent: [], lastSent: now.addingTimeInterval(-3600), now: now))
        XCTAssertEqual(UnusualSpendingNotifier.next([food], month: month, sent: [], lastSent: now.addingTimeInterval(-21 * 3600), now: now), food)
        XCTAssertNil(UnusualSpendingNotifier.next([purchase], month: month, sent: [], lastSent: nil, now: now))
    }

    func testAlertTextInEnglish() {
        let defaults = UserDefaults.standard
        let previous = defaults.object(forKey: "appLanguage")
        defer {
            if let previous { defaults.set(previous, forKey: "appLanguage") }
            else { defaults.removeObject(forKey: "appLanguage") }
        }
        defaults.set("en", forKey: "appLanguage")
        let food = SpendingAlert(kind: .category, category: "餐饮", cents: 60000, usual: 30000, throughDay: 24)
        XCTAssertEqual(food.title(), "Food is up 100%")
        XCTAssertEqual(food.detail(), "RM 600.00 by day 24; usually about RM 300.00")
        XCTAssertEqual(food.detail(hidden: true), "Compared with days 1–24 of recent months")
        XCTAssertEqual(food.badge, "+100%")
        let purchase = SpendingAlert(kind: .purchase, category: "购物", cents: 45000, usual: 10000, expenseID: "x", merchant: "Ikea")
        XCTAssertEqual(purchase.title(), "RM 450.00 at Ikea")
        XCTAssertEqual(purchase.title(hidden: true), "A large purchase at Ikea")
        XCTAssertEqual(purchase.detail(), "About 4.5× a typical Shopping purchase")
        XCTAssertEqual(SpendingAlert(kind: .newCategory, category: "娱乐", cents: 12000, usual: 0).badge, "New")
    }

}

final class AutoBackupTests: XCTestCase {
    func testCopiesAreNamedByTimeAndOnlyAutomaticCopiesExpire() {
        let zone = TimeZone(identifier: "Asia/Kuala_Lumpur")!
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let date = calendar.date(from: DateComponents(year: 2026, month: 10, day: 24, hour: 18, minute: 30, second: 5))!
        XCTAssertEqual(AutoBackupFiles.name(for: date, timeZone: zone), "YueJi-auto-2026-10-24-183005.json")
        let entries = ["YueJi-auto-2026-10-20-090000.json", ".YueJi-auto-2026-10-21-090000.json.icloud",
                       "YueJi-auto-2026-10-22-090000.json", "YueJi-2026-10.json", "notes.txt", "YueJi-auto-broken.json"]
        // iCloud Drive lists a copy that is only in the cloud as a placeholder.
        XCTAssertEqual(AutoBackupFiles.backupName(of: ".YueJi-auto-2026-10-21-090000.json.icloud"), "YueJi-auto-2026-10-21-090000.json")
        XCTAssertNil(AutoBackupFiles.backupName(of: "YueJi-auto-broken.json"))
        XCTAssertNil(AutoBackupFiles.backupName(of: "YueJi-2026-10.json"))
        XCTAssertEqual(AutoBackupFiles.expired(entries, keep: 2), ["YueJi-auto-2026-10-20-090000.json"])
        XCTAssertEqual(Set(AutoBackupFiles.expired(entries, keep: 1)),
                       ["YueJi-auto-2026-10-20-090000.json", ".YueJi-auto-2026-10-21-090000.json.icloud"])
        // The newest copy is never removed.
        XCTAssertEqual(AutoBackupFiles.expired(entries, keep: 0).count, 2)
    }

    func testDueOncePerPeriodAndAfterTheClockMovesBack() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertTrue(AutoBackupPolicy.isDue(now: now, last: now, frequency: .everyChange))
        XCTAssertTrue(AutoBackupPolicy.isDue(now: now, last: nil, frequency: .daily))
        XCTAssertFalse(AutoBackupPolicy.isDue(now: now, last: now.addingTimeInterval(-3600), frequency: .daily))
        XCTAssertTrue(AutoBackupPolicy.isDue(now: now, last: now.addingTimeInterval(-21 * 3600), frequency: .daily))
        XCTAssertFalse(AutoBackupPolicy.isDue(now: now, last: now.addingTimeInterval(-3 * 86400), frequency: .weekly))
        XCTAssertTrue(AutoBackupPolicy.isDue(now: now, last: now.addingTimeInterval(-7 * 86400), frequency: .weekly))
        XCTAssertTrue(AutoBackupPolicy.isDue(now: now, last: now.addingTimeInterval(3600), frequency: .weekly))
    }

    func testCopyRestoresTheLedgerAndLeavesOtherFilesAlone() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let notes = folder.appendingPathComponent("notes.txt")
        try Data("keep me".utf8).write(to: notes)
        let ledger = Ledger(expenses: [Expense(merchant: "Lunch", cents: 1250, date: Date(timeIntervalSince1970: 1_790_000_000))])
        let data = try LocalStore.exportData(ledger)
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        var names: [String] = []
        for offset in 0..<4 {
            names.append(try AutoBackupWriter.write(data, into: folder, now: start.addingTimeInterval(Double(offset) * 86400), keep: 2))
        }
        let remaining = try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
        XCTAssertEqual(remaining, (Array(names.suffix(2)) + ["notes.txt"]).sorted())
        XCTAssertEqual(try Data(contentsOf: notes), Data("keep me".utf8))
        // The same file "Restore from a backup file" reads.
        let restored = try RestorePreview(data: Data(contentsOf: folder.appendingPathComponent(names[3])))
        XCTAssertEqual(restored.ledger.expenses, ledger.expenses)
    }

    func testWriterSkipsAnUnchangedLedgerUntilItChanges() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let folder = root.appendingPathComponent("Backups")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = LocalStore(folder: root.appendingPathComponent("Data"))
        try store.change { $0.expenses = [Expense(merchant: "Lunch", cents: 1250, date: Date(timeIntervalSince1970: 1_790_000_000))] }
        let writer = AutoBackupWriter(store: store)
        let bookmark = try folder.bookmarkData(options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil)
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        func job(force: Bool = false, hash: String?, days: Double) -> AutoBackupJob {
            AutoBackupJob(bookmark: bookmark, force: force, lastHash: hash, keep: 14, now: now.addingTimeInterval(days * 86400))
        }

        let first = await writer.perform(job(hash: nil, days: 0))
        guard case .saved(let name) = first.outcome else { return XCTFail("Expected a copy, got \(first.outcome)") }
        let again = await writer.perform(job(hash: first.hash, days: 1))
        XCTAssertEqual(again.outcome, .unchanged)
        // "Back up now" always writes one.
        let forced = await writer.perform(job(force: true, hash: first.hash, days: 2))
        guard case .saved = forced.outcome else { return XCTFail("Expected a forced copy, got \(forced.outcome)") }

        try store.change { $0.expenses.append(Expense(merchant: "Dinner", cents: 3000, date: Date(timeIntervalSince1970: 1_790_100_000))) }
        let changed = await writer.perform(job(hash: first.hash, days: 3))
        guard case .saved(let latest) = changed.outcome else { return XCTFail("Expected a copy of the change, got \(changed.outcome)") }
        XCTAssertNotEqual(changed.hash, first.hash)
        XCTAssertEqual(try LocalStore.decode(Data(contentsOf: folder.appendingPathComponent(latest))).expenses.count, 2)
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.appendingPathComponent(name).path))

        // A folder that has gone is reported, never silently skipped.
        try FileManager.default.removeItem(at: folder)
        let missing = await writer.perform(job(force: true, hash: changed.hash, days: 4))
        guard case .failed = missing.outcome else { return XCTFail("Expected a failure, got \(missing.outcome)") }
    }

    func testRapidBackupsNeverOverwriteAndMalformedDataCannotRotateGoodCopies() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let now = Date(timeIntervalSince1970: 1_800_000_000.125)
        let first = Ledger(expenses: [Expense(merchant: "Lunch", cents: 1250, date: now)])
        var second = first
        second.expenses.append(Expense(merchant: "Dinner", cents: 3000, date: now))
        let a = try AutoBackupWriter.write(LocalStore.exportData(first), into: folder, now: now, keep: 14)
        let b = try AutoBackupWriter.write(LocalStore.exportData(second), into: folder, now: now, keep: 14)
        XCTAssertNotEqual(a, b)
        XCTAssertEqual(AutoBackupFiles.backupName(of: a), a)
        XCTAssertEqual(AutoBackupFiles.backupName(of: "." + b + ".icloud"), b)
        XCTAssertNil(AutoBackupFiles.backupName(of: "YueJi-auto-xxxx-xx-xx-xxxxxx.json"))
        XCTAssertEqual(try LocalStore.decode(Data(contentsOf: folder.appendingPathComponent(a))).expenses.count, 1)
        XCTAssertEqual(try LocalStore.decode(Data(contentsOf: folder.appendingPathComponent(b))).expenses.count, 2)
        XCTAssertThrowsError(try AutoBackupWriter.write(Data("broken".utf8), into: folder, now: now, keep: 1))
        XCTAssertEqual(Set(try FileManager.default.contentsOfDirectory(atPath: folder.path)), [a, b])
    }

    func testExternalBackupRestoresAfterAppStorageIsDeleted() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let external = root.appendingPathComponent("iCloudFolder")
        let sandbox = root.appendingPathComponent("AppData")
        try FileManager.default.createDirectory(at: external, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let original = LocalStore(folder: sandbox)
        try original.change {
            $0.expenses = [Expense(merchant: "Lunch", cents: 1250, date: Date(timeIntervalSince1970: 1_790_000_000))]
            $0.budgets = ["2026-10": 100000]
            $0.merchantCategories = ["lunch": "餐饮"]
            $0.seenEvents = ["delivery:previous"]
        }
        let expected = try original.read()
        let name = try AutoBackupWriter.write(LocalStore.exportData(expected), into: external, now: Date(), keep: 14)
        // Simulate uninstall: no app files or remembered folder bookmarks survive.
        try FileManager.default.removeItem(at: sandbox)
        let reinstalled = LocalStore(folder: sandbox)
        XCTAssertTrue(try reinstalled.read().expenses.isEmpty)
        let writer = AutoBackupWriter(store: reinstalled)
        do {
            try await writer.validateDestination(external)
            XCTFail("A fresh install must restore before reusing an existing backup folder")
        } catch {
            XCTAssertTrue(FileManager.default.fileExists(atPath: external.appendingPathComponent(name).path))
        }
        let worker = LedgerRefreshWorker(store: reinstalled)
        let preview = try await worker.preview(url: external.appendingPathComponent(name))
        // Selecting and previewing a backup must not change the new installation.
        XCTAssertTrue(try reinstalled.read().expenses.isEmpty)
        try await worker.restore(data: preview.data)
        let restored = try reinstalled.read()
        XCTAssertEqual(restored.expenses, expected.expenses)
        XCTAssertEqual(restored.budgets, expected.budgets)
        XCTAssertEqual(restored.merchantCategories, expected.merchantCategories)
        XCTAssertEqual(restored.seenEvents, expected.seenEvents)
        XCTAssertTrue(FileManager.default.fileExists(atPath: external.appendingPathComponent(name).path))
        try await writer.validateDestination(external)
    }
}

final class AutomaticCategoryTests: XCTestCase {
    func testOnlyUncertainAutomaticPurchasesNeedAI() throws {
        var ledger = Ledger()
        let unknown = Expense(merchant: "Unfamiliar merchant", cents: 1234, category: "其他", source: "Apple Pay")
        ledger.expenses = [unknown]
        XCTAssertEqual(ledger.automaticCategoryCandidate(id: unknown.id), unknown)
        ledger.expenses[0].category = "购物"
        XCTAssertNil(ledger.automaticCategoryCandidate(id: unknown.id))
        ledger.expenses[0] = unknown
        ledger.merchantCategories[friendKey(unknown.merchant)] = "其他"
        XCTAssertNil(ledger.automaticCategoryCandidate(id: unknown.id))
        ledger.merchantCategories = [:]
        ledger.expenses[0].items = [ExpenseItem(name: "Item", cents: 1234, category: "其他")]
        XCTAssertNil(ledger.automaticCategoryCandidate(id: unknown.id))
    }
    func testCategoryUpdateChangesOnlyCategoryAndRejectsStaleAnswers() throws {
        let account = BankAccount(name: "Bank", openingCents: 10000, openingDate: Date(timeIntervalSince1970: 1))
        let entry = Expense(bankAccountID: account.id, merchant: "Unknown", cents: 1234, category: "其他", source: "Apple Pay")
        var ledger = Ledger(); ledger.bankAccounts = [account]; ledger.expenses = [entry]
        let before = ledger.bankBalance(account)
        XCTAssertFalse(ledger.applyAutomaticCategory("invented", expected: entry))
        XCTAssertFalse(ledger.applyAutomaticCategory("", expected: entry))
        XCTAssertFalse(ledger.applyAutomaticCategory("其他", expected: entry))
        XCTAssertTrue(ledger.applyAutomaticCategory("购物", expected: entry))
        var expected = entry; expected.category = "购物"
        XCTAssertEqual(ledger.expenses, [expected])
        XCTAssertEqual(ledger.bankBalance(account), before)
        XCTAssertFalse(ledger.applyAutomaticCategory("餐饮", expected: entry))
        ledger.expenses = [entry]; ledger.expenses[0].note = "Edited while AI was running"
        XCTAssertFalse(ledger.applyAutomaticCategory("购物", expected: entry))
        ledger.expenses = [entry]; ledger.merchantCategories[friendKey(entry.merchant)] = "账单"
        XCTAssertFalse(ledger.applyAutomaticCategory("购物", expected: entry))
        ledger.expenses = []
        XCTAssertFalse(ledger.applyAutomaticCategory("购物", expected: entry))
    }
    func testAutomaticDeliveryAndReplayDoNotCreateAnotherClassifiableExpense() throws {
        var ledger = Ledger()
        let delivery = AutomationDelivery(kind: "applePay", amount: 12.34, merchant: "Unknown shop")
        let result = try ledger.applyDelivery(delivery)
        let id = try XCTUnwrap(result.expenseID)
        let original = try XCTUnwrap(ledger.automaticCategoryCandidate(id: id))
        XCTAssertTrue(ledger.applyAutomaticCategory("购物", expected: original))
        let replay = try ledger.applyDelivery(delivery)
        XCTAssertNil(replay.expenseID)
        XCTAssertEqual(ledger.expenses.count, 1)
        XCTAssertEqual(ledger.expenses[0].category, "购物")
    }
}

/// What happens to the ledger when something around it goes wrong: a wrong clock, a full iPhone, a file that has gone,
/// an iPhone on another calendar, or a backup that quietly stopped.
final class LedgerSafetyTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_790_000_000)
    private func snapshot(_ date: Date, _ tag: String) -> String {
        String(Int(date.timeIntervalSince1970 * 1000)) + "-" + tag + ".json"
    }
    private func temporaryFolder() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    }
    private var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        return calendar
    }

    func testABusyDayNeverPushesOutEarlierDays() {
        var names: [String] = []
        for index in 0..<50 { names.append(snapshot(now.addingTimeInterval(Double(-index) * 60), "today" + String(index))) }
        for day in 1...20 {
            let noon: Date = utc.startOfDay(for: now).addingTimeInterval(Double(-day) * 86_400 + 43_200)
            names.append(snapshot(noon, "late" + String(day)))
            names.append(snapshot(noon.addingTimeInterval(-3600), "early" + String(day)))
        }
        let expired = Set(LedgerSnapshots.expired(names, now: now, calendar: utc))
        let kept: [String] = names.filter { !expired.contains($0) }
        XCTAssertEqual(kept.filter { $0.contains("today") }.count, LedgerSnapshots.recent)
        // The last snapshot of each of the 14 days before, and nothing else.
        XCTAssertEqual(kept.filter { $0.contains("late") }.count, LedgerSnapshots.days)
        XCTAssertTrue(kept.contains { $0.contains("late14.") })
        XCTAssertFalse(kept.contains { $0.contains("late15.") })
        XCTAssertFalse(kept.contains { $0.contains("early") })
    }

    func testSnapshotsFromAClockSetAheadNeverReplaceCurrentOnes() throws {
        let folder = temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = LocalStore(folder: folder)
        try store.change { $0.budgets["2026-01"] = 1 }
        let backups = folder.appendingPathComponent("Backups", isDirectory: true)
        let ahead = Date().addingTimeInterval(4 * 365 * 86_400)
        let old = try LocalStore.exportData(Ledger(expenses: [Expense(merchant: "Wrong clock", cents: 100)]))
        for index in 0..<35 {
            try old.write(to: backups.appendingPathComponent(snapshot(ahead.addingTimeInterval(Double(index)), "ahead")))
        }
        try store.change { $0.budgets["2026-01"] = 2 }
        try store.change { $0.budgets["2026-01"] = 3 }
        let names: [String] = try store.backups().map(\.lastPathComponent)
        XCTAssertEqual(names.filter { !$0.contains("ahead") }.count, 3, "Every snapshot made with the right clock is kept")
        XCTAssertEqual(names.filter { $0.contains("ahead") }.count, LedgerSnapshots.recent)
        // The newest one offered for recovery is the one just made, not the one with the latest date in its name.
        XCTAssertEqual(try store.newestOpeningSnapshot()?.ledger.budgets["2026-01"], 2)
    }

    func testExternalCopiesFromAClockSetAheadNeverReplaceCurrentOnes() {
        let ahead: [String] = ["YueJi-auto-2031-01-01-090000.json", "YueJi-auto-2031-01-02-090000.json", "YueJi-auto-2031-01-03-090000.json"]
        let current: [String] = ["YueJi-auto-2026-09-01-090000.json", "YueJi-auto-2026-09-02-090000.json", "YueJi-auto-2026-09-03-090000.json"]
        let expired: [String] = AutoBackupFiles.expired(ahead + current, keep: 2, now: now)
        XCTAssertEqual(Set(expired), [ahead[0], current[0]])
    }

    func testAMissingLedgerFileIsRecoveredInsteadOfOpeningEmpty() throws {
        let folder = temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = LocalStore(folder: folder)
        let file = folder.appendingPathComponent("ledger.json")
        // Only an empty ledger was ever replaced: this is still a new installation.
        try store.change { $0.expenses.append(Expense(merchant: "Lunch", cents: 1200)) }
        try FileManager.default.removeItem(at: file)
        XCTAssertTrue(store.storedLedgerOpens())
        XCTAssertTrue(try store.read().expenses.isEmpty)

        try store.change { $0.expenses.append(Expense(merchant: "Lunch", cents: 1200)) }
        try store.change { $0.expenses.append(Expense(merchant: "Dinner", cents: 2400)) }
        try FileManager.default.removeItem(at: file)
        XCTAssertFalse(store.storedLedgerOpens())
        XCTAssertThrowsError(try store.read())
        XCTAssertThrowsError(try store.change { $0.budgets["2026-01"] = 1 })
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path), "Nothing is written over the loss")
        let copy = try XCTUnwrap(try store.newestOpeningSnapshot())
        try store.replaceUnreadable(with: copy.data)
        XCTAssertEqual(try store.read().expenses.map(\.merchant), ["Lunch"])
    }

    func testARecoveredLedgerIsNeverUploadedOverTheCloudWithoutAsking() throws {
        let folder = temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = LocalStore(folder: folder)
        try store.change { $0.expenses.append(Expense(merchant: "Earlier", cents: 100)) }
        let earlier = try LocalStore.exportData(store.read())
        try store.change { $0.expenses.append(Expense(merchant: "Synced", cents: 200)) }
        let synced = try CloudFingerprint.make(store.read())
        try store.writeCloudLink(CloudLink(userID: UUID(), server: "https://example.test", revision: 4, fingerprint: synced))
        try Data("damaged".utf8).write(to: folder.appendingPathComponent("ledger.json"))
        try store.replaceUnreadable(with: earlier)
        let link = try XCTUnwrap(try store.cloudLink())
        XCTAssertNil(link.fingerprint)
        let local = try CloudFingerprint.make(store.read())
        XCTAssertEqual(CloudSyncDecision.decide(local: local, hasLocalFile: true, remote: synced, revision: 4, link: link), .conflict)
    }

    func testAFullIPhoneMakesRoomBeforeGivingUp() throws {
        let full = NSError(domain: NSCocoaErrorDomain, code: NSFileWriteOutOfSpaceError)
        let wrapped = NSError(domain: NSCocoaErrorDomain, code: NSFileWriteUnknownError,
                              userInfo: [NSUnderlyingErrorKey: NSError(domain: NSPOSIXErrorDomain, code: Int(ENOSPC))])
        XCTAssertTrue(StorageSpace.isFull(full))
        XCTAssertTrue(StorageSpace.isFull(wrapped))
        XCTAssertFalse(StorageSpace.isFull(NSError(domain: NSCocoaErrorDomain, code: NSFileWriteNoPermissionError)))

        var freed: [String] = []
        var attempts = 0
        try StorageSpace.writing(freeing: [{ freed.append("caches") }, { freed.append("snapshots") }]) {
            attempts += 1
            if attempts < 3 { throw full }
        }
        XCTAssertEqual(freed, ["caches", "snapshots"])
        XCTAssertEqual(attempts, 3)

        // Still full after everything: a message that says what to do. Any other error is passed on, freeing nothing.
        freed = []
        XCTAssertThrowsError(try StorageSpace.writing(freeing: [{ freed.append("caches") }]) { throw full }) { error in
            XCTAssertTrue(error is LedgerError)
        }
        XCTAssertEqual(freed, ["caches"])
        freed = []
        XCTAssertThrowsError(try StorageSpace.writing(freeing: [{ freed.append("caches") }]) { throw CocoaError(.fileWriteNoPermission) }) { error in
            XCTAssertFalse(error is LedgerError)
        }
        XCTAssertTrue(freed.isEmpty)
    }

    func testAPhoneOnTheBuddhistCalendarCountsTheSameYears() {
        var phone = Calendar(identifier: .buddhist)
        phone.timeZone = TimeZone(identifier: "Asia/Kuala_Lumpur") ?? .current
        phone.firstWeekday = 2
        XCTAssertEqual(phone.component(.year, from: now), 2569)
        let app = Calendar.app(from: phone)
        XCTAssertEqual(app.component(.year, from: now), 2026)
        XCTAssertEqual(app.timeZone, phone.timeZone)
        XCTAssertEqual(app.firstWeekday, 2)
        XCTAssertEqual(BudgetSnapshot.monthKey(now, calendar: app), monthKey(now, timeZone: phone.timeZone))
        // A reminder's year is written the way the iPhone reads it, and comes out as the same moment.
        let parts = app.triggerComponents(for: now, phone: phone)
        XCTAssertEqual(parts.year, 2569)
        let fires = phone.date(from: parts)
        XCTAssertEqual(fires.map { app.component(.year, from: $0) }, 2026)
        XCTAssertEqual(app.triggerComponents(for: now, phone: app).year, 2026)
    }

    func testProtectionSpeaksUpOnlyWhenTheLedgerHasNoOtherCopy() {
        func issue(entries: Int = 100, on: Bool = false, failing: Double? = nil, cloud: Bool = false, snoozed: Double? = nil) -> LedgerProtection.Issue? {
            LedgerProtection.issue(entries: entries, backupOn: on, failingSince: failing.map { now.addingTimeInterval($0 * 86_400) }, cloudSynced: cloud,
                                   snoozedUntil: snoozed.map { now.addingTimeInterval($0 * 86_400) }, now: now)
        }
        XCTAssertEqual(issue(), .noCopyElsewhere)
        XCTAssertNil(issue(entries: 5))
        XCTAssertNil(issue(cloud: true))
        XCTAssertNil(issue(on: true))
        XCTAssertNil(issue(on: true, failing: -1))
        XCTAssertEqual(issue(on: true, failing: -3), .backupFailing(since: now.addingTimeInterval(-3 * 86_400)))
        XCTAssertNil(issue(snoozed: 10))
        XCTAssertEqual(issue(snoozed: -1), .noCopyElsewhere)
        // Set while the clock was years ahead: it doesn't count.
        XCTAssertEqual(issue(snoozed: 900), .noCopyElsewhere)
    }

    func testLedgersSavedWithIndentationStillOpenAndSaveSmaller() throws {
        let ledger = Ledger(expenses: (0..<50).map { Expense(id: "entry-" + String($0), merchant: "Shop", cents: 100, date: now) })
        let compact = try LocalStore.encode(ledger)
        let object = try JSONSerialization.jsonObject(with: compact)
        let indented = try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys])
        XCTAssertLessThan(compact.count, indented.count)
        XCTAssertEqual(try LocalStore.decode(indented).expenses, ledger.expenses)
        XCTAssertEqual(try LocalStore.decode(compact).expenses, ledger.expenses)
    }
}

/// The year's story as a film: what it is told from, and that the moon's journey through it has no jump and no gap.
final class YearStoryTests: XCTestCase {
    private let calendar = InsightCalendar.make()
    private func day(_ year: Int, _ month: Int, _ day: Int, hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }
    /// A payment on most days of a year from a month on.
    private func ledger(from month: Int = 1, through end: Date) -> Ledger {
        let shops: [(String, String)] = [("Tealive", "餐饮"), ("Grab", "交通"), ("Lotus's", "购物"), ("Unifi", "账单"), ("TGV", "娱乐"), ("Klinik", "其他")]
        var list: [Expense] = []
        var now: Date = day(2026, month, 2)
        while now <= end {
            let index: Int = list.count
            if index % 6 != 5 || list.isEmpty { list.append(Expense(id: "e" + String(index), merchant: shops[index % shops.count].0, cents: 1_000 + index * 37 % 9_000, date: now, category: shops[index % shops.count].1)) }
            else { list.append(Expense(id: "e" + String(index), merchant: "Tealive", cents: 900, date: now, category: "餐饮")); now = now.addingTimeInterval(86_400) }
            now = now.addingTimeInterval(86_400)
        }
        return Ledger(expenses: list)
    }
    private func stage(_ ledger: Ledger, now: Date, hidden: Bool = false) -> StoryStage {
        StoryStage(story: MoonStory(ledger: ledger, snapshot: YearSnapshot(ledger: ledger, year: 2026, now: now), now: now, stars: true), ledger: ledger, hidden: hidden)
    }
    private let pages: [StoryFrame] = [StoryFrame(width: 320, height: 568), StoryFrame(width: 375, height: 667), StoryFrame(width: 402, height: 874), StoryFrame(width: 440, height: 956), StoryFrame(width: 1_024, height: 1_366)]

    func testTheDaysWrittenDownBecomeASky() {
        let now: Date = day(2026, 3, 10)
        var ledger = Ledger(expenses: (1...10).map { Expense(id: "d" + String($0), merchant: "Shop", cents: 500, date: day(2026, 3, $0), category: "餐饮") })
        ledger.expenses.append(Expense(id: "ahead", merchant: "Shop", cents: 500, date: day(2026, 5, 1), category: "餐饮"))
        ledger.expenses.append(Expense(id: "before", merchant: "Shop", cents: 500, date: day(2025, 12, 31), category: "餐饮"))
        ledger.setQuiet(DayNumber.of(year: 2026, month: 1, day: 1), true)
        let snapshot = YearSnapshot(ledger: ledger, year: 2026, now: now)
        let story = MoonStory(ledger: ledger, snapshot: snapshot, now: now, stars: true)
        XCTAssertEqual(story.written.count, 365)
        XCTAssertEqual(story.today, 68, "10 March is the 69th day")
        XCTAssertEqual(story.daysWritten, 11, "Ten in March and a day without spending; neither the day ahead nor last year's")
        XCTAssertEqual(story.longestWritten, 10)
        XCTAssertTrue(story.written[0])
        XCTAssertFalse(story.written[120], "A day ahead isn't written down yet")
        XCTAssertTrue(story.cards.contains(.stars))
        XCTAssertFalse(MoonStory(ledger: ledger, snapshot: snapshot, now: now, stars: false).cards.contains(.stars), "Without daily stars there is no sky of them")
        let whole = MoonStory(ledger: ledger, snapshot: YearSnapshot(ledger: ledger, year: 2026, now: day(2027, 1, 3)), now: day(2027, 1, 3), stars: true)
        XCTAssertEqual(whole.today, 364)
        XCTAssertEqual(MoonStory.days(of: 2028, in: WrittenDays()).count, 366)
        XCTAssertEqual(StoryGalaxy.lit(story.written, 0), 0)
        XCTAssertEqual(StoryGalaxy.lit(story.written, StoryGalaxy.begins + StoryGalaxy.seconds), 11)
    }

    func testEveryYearCanBeWrittenByAStar() {
        for year in [1987, 2026, 2027, 2034, 2056] {
            let word = WrittenYear(year)
            XCTAssertGreaterThanOrEqual(word.strokes.count, 4)
            XCTAssertEqual(word.strokes.first?.from ?? 1, 0, accuracy: 0.0001)
            XCTAssertEqual(word.strokes.last?.to ?? 0, 1, accuracy: 0.0001)
            for (one, next) in zip(word.strokes, word.strokes.dropFirst()) { XCTAssertEqual(one.to, next.from, accuracy: 0.0001) }
            for stroke in word.strokes {
                for point in stroke.points { XCTAssertTrue(abs(Double(point.x)) <= word.width / 2 + 6 && abs(Double(point.y)) <= 76, "\(year): \(point)") }
            }
            let first: CGPoint = word.pen(0), last: CGPoint = word.pen(1)
            XCTAssertEqual(first.x, word.strokes[0].points[0].x, accuracy: 0.001)
            XCTAssertEqual(first.y, word.strokes[0].points[0].y, accuracy: 0.001)
            XCTAssertEqual(last.x, word.strokes.last?.points.last?.x ?? 999, accuracy: 0.001)
            XCTAssertEqual(last.y, word.strokes.last?.points.last?.y ?? 999, accuracy: 0.001)
        }
        XCTAssertEqual(StoryPen.written(0), 0)
        XCTAssertEqual(StoryPen.written(StoryPen.ends), 1, accuracy: 0.0001)
        var last: Double = 0
        for step in 0...60 {
            let part: Double = StoryPen.written(Double(step) * 0.06)
            XCTAssertGreaterThanOrEqual(part, last)
            last = part
        }
    }

    func testTheTownBeginsWhereSpendingBegan() {
        let names: [String] = (1...12).map { "M" + String($0) }, letters: [String] = (1...12).map(String.init)
        var months: [Int] = Array(repeating: 0, count: 12)
        months[9] = 4_000; months[10] = 9_000; months[11] = 2_000
        let autumn = StoryTown(months: months, through: 12, names: names, letters: letters)
        XCTAssertEqual(autumn.towers.map(\.number), [10, 11, 12])
        XCTAssertEqual(autumn.towers.map(\.name), ["M10", "M11", "M12"], "There is room for whole names")
        XCTAssertEqual(autumn.chosen, 1)
        XCTAssertEqual(autumn.counted(0), 0)
        XCTAssertEqual(autumn.counted(autumn.done), 15_000)
        XCTAssertLessThan(autumn.counted(1), 15_000)
        let whole = StoryTown(months: (1...12).map { $0 * 1_000 }, through: 12, names: names, letters: letters)
        XCTAssertEqual(whole.towers.count, 12)
        XCTAssertEqual(whole.towers[0].name, "1")
        XCTAssertLessThan(whole.done, 3.8, "The whole year rises in less than four seconds")
        // January alone still stands in a small town, and an empty year draws nothing wrong.
        var january: [Int] = Array(repeating: 0, count: 12)
        january[0] = 700
        XCTAssertEqual(StoryTown(months: january, through: 1, names: names, letters: letters).towers.count, 1)
        XCTAssertEqual(StoryTown(months: Array(repeating: 0, count: 12), through: 6, names: names, letters: letters).towers.count, 6)
        for frame in pages {
            for index in whole.towers.indices {
                let site: StoryTown.Site = whole.site(index, frame)
                XCTAssertGreaterThan(site.x - site.width / 2, 0)
                XCTAssertLessThan(site.x + site.width / 2, frame.width)
                XCTAssertLessThan(site.height, frame.ground)
            }
        }
    }

    // MARK: A month

    private func month(_ ledger: Ledger, _ month: Int, now: Date, stars: Bool = true) -> MoonStory {
        MoonStory(ledger: ledger, review: ledger.monthlyReview(day(2026, month, 10), now: now, calendar: calendar), now: now, calendar: calendar, stars: stars)
    }
    private func stage(_ ledger: Ledger, month number: Int, now: Date, hidden: Bool = false) -> StoryStage {
        StoryStage(story: month(ledger, number, now: now), ledger: ledger, hidden: hidden, festive: true)
    }

    func testAMonthIsToldFromTheFiguresOfItsReview() {
        var ledger = Ledger(expenses: [
            Expense(id: "old", merchant: "Shop", cents: 30_000, date: day(2026, 10, 2), category: "购物"),
            Expense(id: "a", merchant: "Tealive", cents: 900, date: day(2026, 11, 1), category: "餐饮"),
            Expense(id: "b", merchant: "tealive", cents: 900, date: day(2026, 11, 2), category: "餐饮"),
            Expense(id: "c", merchant: "Tealive", cents: 900, date: day(2026, 11, 3), category: "餐饮"),
            Expense(id: "d", merchant: "IKEA", cents: 45_000, date: day(2026, 11, 14), category: "购物"),
            Expense(id: "e", merchant: "Grab", cents: 2_000, date: day(2026, 11, 14), category: "交通"),
            Expense(id: "f", merchant: "Unifi", cents: 12_900, date: day(2026, 11, 20), category: "账单"),
            Expense(id: "next", merchant: "Tealive", cents: 900, date: day(2026, 12, 1), category: "餐饮")
        ])
        ledger.setQuiet(DayNumber.of(year: 2026, month: 11, day: 5), true)
        let story: MoonStory = month(ledger, 11, now: day(2026, 12, 3))
        XCTAssertEqual(story.span, .month(year: 2026, month: 11))
        XCTAssertFalse(story.ongoing)
        XCTAssertEqual(story.total, 62_600, "October and December stay out")
        XCTAssertEqual(story.entries, 6)
        XCTAssertEqual(story.average, 2_087, "A day of the thirty")
        XCTAssertEqual(story.change ?? 0, 32_600.0 / 30_000.0, accuracy: 0.0001)
        XCTAssertEqual(story.spent.count, 30)
        XCTAssertEqual(story.spent[13], 47_000)
        XCTAssertEqual(story.last, 30)
        XCTAssertEqual(story.busiest, 14)
        XCTAssertEqual(story.favourite, MoonStory.Place(name: "Tealive", visits: 3, cents: 2_700))
        XCTAssertEqual(story.biggest?.name, "IKEA")
        XCTAssertEqual(story.topCategory?.category, "购物")
        XCTAssertEqual(story.noSpendDays, 25)
        XCTAssertEqual(story.longestNoSpend, 10)
        XCTAssertEqual(story.written.count, 30)
        XCTAssertEqual(story.daysWritten, 6, "Five days with a payment and one without spending")
        XCTAssertFalse(story.full)
        XCTAssertEqual(story.cards, [.opening, .total, .category, .place, .biggest, .calm, .closing], "The biggest day was one large buy, and that is told")
        XCTAssertEqual(month(ledger, 11, now: day(2026, 12, 3), stars: false).daysWritten, 5, "Without stars it shows the days with a payment")
        // While it goes on it is compared with nothing, and the days ahead are open.
        let sofar: MoonStory = month(ledger, 11, now: day(2026, 11, 20))
        XCTAssertTrue(sofar.ongoing)
        XCTAssertNil(sofar.change)
        XCTAssertEqual(sofar.last, 20)
        XCTAssertEqual(sofar.today, 19)
        XCTAssertEqual(sofar.average, 3_130)
        XCTAssertNil(month(ledger, 10, now: day(2026, 12, 3)).change, "Nothing is known of September")
        // Without the large buy the biggest day has something to say.
        ledger.expenses.removeAll { $0.id == "d" }
        ledger.expenses.append(Expense(id: "g", merchant: "Klinik", cents: 12_000, date: day(2026, 11, 20), category: "其他"))
        XCTAssertTrue(month(ledger, 11, now: day(2026, 12, 3)).cards.contains(.busiest))
    }

    func testAMonthWithoutAGapIsAFullMoon() {
        var ledger = Ledger(expenses: (1...29).map { Expense(id: "d" + String($0), merchant: "Shop", cents: 500, date: day(2026, 11, $0), category: "餐饮") })
        let almost: MoonStory = month(ledger, 11, now: day(2026, 12, 3))
        XCTAssertEqual(almost.daysWritten, 29)
        XCTAssertFalse(almost.full)
        ledger.setQuiet(DayNumber.of(year: 2026, month: 11, day: 30), true)
        XCTAssertTrue(month(ledger, 11, now: day(2026, 12, 3)).full)
        XCTAssertFalse(month(ledger, 11, now: day(2026, 12, 3), stars: false).full, "Without stars nothing is counted")
        XCTAssertFalse(month(ledger, 11, now: day(2026, 11, 29)).full, "Its last day is still to come")
        let full: StoryStage = stage(ledger, month: 11, now: day(2026, 12, 3))
        XCTAssertEqual(full.texts[.closing]?.headline, tr("满月！", "A full moon!", "Bulan penuh!"))
        XCTAssertNotEqual(stage(Ledger(expenses: Array(ledger.expenses.prefix(9))), month: 11, now: day(2026, 12, 3)).texts[.closing]?.headline, full.texts[.closing]?.headline)
    }

    func testTheStarGoesAroundTheDays() {
        for count in 28...31 {
            let all: [Bool] = Array(repeating: true, count: count)
            let full = DayRing(days: all, today: count - 1, full: true)
            for part in [0.0, 1.0] {
                XCTAssertEqual(full.pen(part).x, 0, accuracy: 0.001, "From the 1st, at the top, back to it")
                XCTAssertEqual(full.pen(part).y, -DayRing.radius, accuracy: 0.001)
            }
            let partly = DayRing(days: all, today: 9, full: false)
            XCTAssertEqual(partly.pen(1).x, partly.place(9).x, accuracy: 0.001, "It stops at today")
            XCTAssertEqual(partly.pen(1).y, partly.place(9).y, accuracy: 0.001)
            for step in 0...40 {
                let at: CGPoint = full.pen(Double(step) / 40)
                XCTAssertEqual((at.x * at.x + at.y * at.y).squareRoot(), DayRing.radius, accuracy: 0.001)
            }
            XCTAssertTrue(DayRing.named(1, of: count) && DayRing.named(25, of: count))
            XCTAssertFalse(DayRing.named(2, of: count) || DayRing.named(count, of: count), "The last day would stand beside the 1st")
        }
        // The first day of a month has a star that goes nowhere, not an endless one.
        let first = DayRing(days: [true] + Array(repeating: false, count: 30), today: 0, full: false)
        XCTAssertTrue(first.pen(1).x.isFinite && first.pen(1).y.isFinite)
    }

    func testTheDaysOfAMonthRiseAsASkyline() {
        let days: [Int] = (1...31).map { $0 % 7 == 0 ? 0 : ($0 == 17 ? 32_000 : 900 + $0 * 431 % 6_000) }
        let town = StoryTown(days: days, through: 31)
        XCTAssertEqual(town.towers.count, 31)
        XCTAssertEqual(town.chosen, 16)
        XCTAssertEqual(town.towers.filter { !$0.name.isEmpty }.map(\.name), ["1", "5", "10", "15", "20", "25", "30"])
        XCTAssertEqual(town.counted(town.done), days.reduce(0, +))
        XCTAssertLessThan(town.done, 3.8)
        XCTAssertEqual(StoryTown(days: days, through: 9).towers.map(\.name), (1...9).map(String.init), "There is room for every number")
        XCTAssertEqual(StoryTown(days: days, through: 0).towers.count, 1)
        for frame in pages {
            for index in town.towers.indices {
                let site: StoryTown.Site = town.site(index, frame)
                XCTAssertGreaterThan(site.x - site.width / 2, 0)
                XCTAssertLessThan(site.x + site.width / 2, frame.width)
            }
            // The moon glides over the skyline: always above it, and never up and down with every single day.
            var last: CGPoint = town.over(0, frame)
            for step in 1...Int(town.done * 60) {
                let time: Double = Double(step) / 60
                let at: CGPoint = town.over(time, frame)
                XCTAssertLessThan(abs(at.y - last.y), 24 * frame.height / 874, "At \(time) on \(frame.width)")
                for index in town.towers.indices where abs(town.site(index, frame).x - Double(at.x)) < town.site(index, frame).width / 2 {
                    XCTAssertLessThan(Double(at.y), frame.ground - town.site(index, frame).height - 30 * frame.k)
                }
                last = at
            }
        }
    }

    /// Each month is dressed for the festival it is known for, and some for none.
    func testAMonthKnowsItsFestival() {
        XCTAssertEqual(Festival.of(month: 12, year: 2026), .christmas)
        XCTAssertEqual(Festival.of(month: 2, year: 2026), .chineseNewYear)
        XCTAssertEqual(Festival.of(month: 3, year: 2026), .hariRaya)
        XCTAssertEqual(Festival.of(month: 11, year: 2026), .deepavali)
        XCTAssertNil(Festival.of(month: 7, year: 2026))
        let ledger: Ledger = ledger(through: day(2026, 12, 24))
        XCTAssertEqual(stage(ledger, month: 12, now: day(2026, 12, 25)).festival, .christmas)
        XCTAssertNil(StoryStage(story: month(ledger, 12, now: day(2026, 12, 25)), ledger: ledger, hidden: false, festive: false).festival, "Settings can turn it off")
        XCTAssertNil(stage(ledger, now: day(2026, 12, 25)).festival, "A year has them all")
    }

    func testTheMoonOffersAMonthInTheFirstWeekOfTheNext() {
        let enough: Ledger = ledger(through: day(2026, 12, 14))
        XCTAssertEqual(StorySeason.offeringMonth(enough, now: day(2026, 6, 1), offered: "", calendar: calendar).map { monthKey($0) }, "2026-05")
        XCTAssertNil(StorySeason.offeringMonth(enough, now: day(2026, 6, 8), offered: "", calendar: calendar), "Only in the first week")
        XCTAssertNil(StorySeason.offeringMonth(enough, now: day(2026, 6, 2), offered: "2026-05", calendar: calendar), "Once")
        XCTAssertNotNil(StorySeason.offeringMonth(enough, now: day(2026, 7, 2), offered: "2026-05", calendar: calendar))
        XCTAssertNil(StorySeason.offeringMonth(enough, now: day(2027, 1, 2), offered: "", calendar: calendar), "In January the whole year is told")
        XCTAssertNil(StorySeason.offeringMonth(Ledger(expenses: Array(enough.expenses.prefix(9))), now: day(2026, 2, 2), offered: "", calendar: calendar))
    }

    /// The fireworks at the end open between the title and the words, and in a month's story beside the numbers of its days.
    func testFireworksStayClearOfTheWords() {
        for frame in pages {
            let ends: [(words: Double, ring: Double?)] = [(words: frame.height * 0.555, ring: nil), (words: frame.height * 0.645, ring: frame.height * 0.37)]
            for end in ends {
                var seen = 0
                for number in 0..<24 {
                    guard let one = StoryFireworks.place(number, frame: frame, words: end.words, ring: end.ring) else { continue }
                    seen += 1
                    let name: String = "\(number) on \(frame.width)"
                    XCTAssertGreaterThanOrEqual(one.y - one.radius * StoryFireworks.wide, frame.head - 0.5, name)
                    XCTAssertLessThanOrEqual(one.y + one.radius * StoryFireworks.deep, end.words + 0.5, name)
                    if let ring = end.ring {
                        let dx: Double = one.x - frame.middle, dy: Double = one.y - ring
                        XCTAssertGreaterThanOrEqual((dx * dx + dy * dy).squareRoot() - one.radius * StoryFireworks.wide, 184 * frame.k - 0.5, name)
                    }
                }
                if end.ring == nil || frame.height > 800 { XCTAssertGreaterThan(seen, 11, "There is room on \(frame.width)") }
            }
        }
    }

    /// The moon never jumps, neither within a scene nor on its way to the next, and it stays on the page.
    func testTheMoonTravelsWithoutAJump() {
        let year: [MoonStory.Card] = [.opening, .total, .busiest, .category, .place, .biggest, .calm, .stars, .closing]
        let stages: [StoryStage] = [stage(ledger(through: day(2026, 12, 24)), now: day(2026, 12, 25)), stage(ledger(from: 11, through: day(2026, 12, 24)), now: day(2027, 1, 4)),
                                    stage(ledger(through: day(2026, 12, 24)), month: 12, now: day(2026, 12, 25)), stage(ledger(through: day(2026, 12, 24)), month: 11, now: day(2026, 12, 25))]
        for stage in stages {
            // A month has no sky of days, and a biggest day that was one large buy is told with that buy.
            let oneBuy: Bool = (stage.story.biggest?.cents ?? 0) * 5 >= stage.story.busiestCents * 4
            XCTAssertEqual(stage.cards, stage.story.month == nil ? year : year.filter { $0 != .stars && !($0 == .busiest && oneBuy) })
            for frame in pages {
                var before: StoryLeaving?
                for card in stage.cards {
                    let length: Double = stage.length(card)
                    var last: StorySeat = before?.seat ?? stage.seat(StoryMoment(card: card, time: 0), frame)
                    for step in 0...Int(length * 60) {
                        let time: Double = Double(step) / 60
                        let seat: StorySeat = stage.seat(StoryMoment(card: card, time: time, before: before), frame)
                        let moved: Double = ((seat.x - last.x) * (seat.x - last.x) + (seat.y - last.y) * (seat.y - last.y)).squareRoot()
                        XCTAssertLessThan(moved, 0.06 * (frame.width + frame.height), "\(card) at \(time) on \(frame.width)")
                        XCTAssertLessThan(abs(seat.size - last.size), 14 * frame.k, "\(card) at \(time) on \(frame.width)")
                        XCTAssertGreaterThan(seat.y, 40 * frame.k, "\(card) at \(time)")
                        XCTAssertLessThan(seat.y, frame.height * 0.7, "\(card) at \(time)")
                        if card != .place { XCTAssertTrue(seat.x > 0 && seat.x < frame.width, "\(card) at \(time): \(seat.x)") }
                        last = seat
                    }
                    before = StoryLeaving(card: card, time: length, seat: last, forward: true)
                }
            }
        }
    }

    func testEachSceneIsToldInOrder() {
        told(stage(ledger(through: day(2026, 12, 24)), now: day(2026, 12, 25)))
        told(stage(ledger(through: day(2026, 12, 24)), month: 12, now: day(2026, 12, 25)))
        told(stage(ledger(through: day(2026, 12, 24)), month: 11, now: day(2026, 12, 25)))
    }
    private func told(_ stage: StoryStage) {
        for card in stage.cards {
            let beats: [StoryBeat] = stage.beats(card, still: false)
            XCTAssertEqual(beats.map(\.at), beats.map(\.at).sorted())
            XCTAssertEqual(beats.filter { $0.cue == .next }.count, card == .closing ? 0 : 1)
            XCTAssertEqual(beats.contains { $0.cue == .ends }, card == .closing)
            if card != .closing { XCTAssertEqual(beats.last?.cue, .next, "Nothing of a scene is left when it goes") }
            // Its words are there well before it goes.
            let text = stage.texts[card]
            XCTAssertNotNil(text)
            XCTAssertLessThan((text?.times.max() ?? 99) + 1.5, max(stage.length(card), 3.1), "\(card)")
            XCTAssertGreaterThanOrEqual(text?.times.count ?? 0, 1 + (text?.headline == nil ? 0 : 1) + (text?.details.count ?? 0), "\(card)")
            XCTAssertFalse(text?.caption.isEmpty ?? true)
            XCTAssertFalse(text?.spoken.contains("..") ?? true)
            let still: [StoryBeat] = stage.beats(card, still: true)
            XCTAssertEqual(still.count, 2)
            XCTAssertEqual(still.last?.cue, card == .closing ? .ends : .next)
        }
        // What counts up arrives at what is true.
        XCTAssertEqual(stage.headline(.total, 60), money(stage.story.total))
        XCTAssertEqual(stage.headline(.total, 0), money(0))
        XCTAssertEqual(stage.headline(.calm, 60), stage.texts[.calm]?.headline)
        XCTAssertEqual(stage.headline(.stars, 60), stage.texts[.stars]?.headline)
        // Taps in the hand come one by one, not as a buzz.
        let taps: [Double] = stage.beats(.total, still: false).filter { if case .touch(.tick(_)) = $0.cue { return true } else { return false } }.map(\.at)
        XCTAssertFalse(taps.isEmpty)
        for (one, next) in zip(taps, taps.dropFirst()) { XCTAssertGreaterThan(next - one, 0.07) }
        XCTAssertLessThanOrEqual(taps.count, 17)
    }

    func testHiddenAmountsStayHiddenInTheStory() {
        let ledger: Ledger = ledger(through: day(2026, 12, 24)), now: Date = day(2026, 12, 25)
        for stage in [stage(ledger, now: now, hidden: true), stage(ledger, month: 11, now: now, hidden: true)] {
            for card in stage.cards {
                let words: String = stage.texts[card]?.spoken ?? ""
                XCTAssertNil(words.range(of: "RM [0-9]", options: .regularExpression), words)
            }
            XCTAssertEqual(stage.headline(.total, 1), DashboardView.maskedAmount, "Nor do they count up")
        }
    }

    func testAStoryCanBeHeld() {
        var clock = StoryClock()
        let now = Date()
        clock.restart(now)
        XCTAssertEqual(clock.time(now.addingTimeInterval(2)), 2, accuracy: 0.001)
        clock.hold(now.addingTimeInterval(2))
        XCTAssertTrue(clock.held)
        XCTAssertEqual(clock.time(now.addingTimeInterval(50)), 2, accuracy: 0.001)
        clock.go(now.addingTimeInterval(50))
        XCTAssertEqual(clock.time(now.addingTimeInterval(51)), 3, accuracy: 0.001, "It goes on where it stopped")
        let whole: Double = clock.whole(now.addingTimeInterval(51))
        clock.restart(now.addingTimeInterval(51))
        XCTAssertEqual(clock.time(now.addingTimeInterval(51)), 0, accuracy: 0.001)
        XCTAssertEqual(clock.whole(now.addingTimeInterval(51)), whole, accuracy: 0.001, "The stars don't start again")
        // From the ground up into the sky, down again, and along the ground.
        XCTAssertEqual(StoryStage.way(from: .calm, to: .stars, forward: true), StoryWay(y: 1))
        XCTAssertEqual(StoryStage.way(from: .category, to: .place, forward: true), StoryWay(y: -1))
        XCTAssertEqual(StoryStage.way(from: .place, to: .biggest, forward: true), StoryWay(x: -1))
        XCTAssertEqual(StoryStage.way(from: .biggest, to: .place, forward: false), StoryWay(x: 1))
        XCTAssertNil(StoryStage.way(from: .total, to: .busiest, forward: true), "The same town")
    }

    func testTheStoryIsOfferedAroundNewYear() {
        let enough: Ledger = ledger(through: day(2026, 12, 14))
        XCTAssertNil(StorySeason.year(enough, now: day(2026, 12, 14), closed: ""))
        XCTAssertEqual(StorySeason.year(enough, now: day(2026, 12, 15), closed: ""), 2026)
        XCTAssertEqual(StorySeason.year(enough, now: day(2027, 1, 31), closed: ""), 2026)
        XCTAssertNil(StorySeason.year(enough, now: day(2027, 2, 1), closed: ""))
        XCTAssertNil(StorySeason.year(Ledger(expenses: Array(enough.expenses.prefix(9))), now: day(2026, 12, 20), closed: ""), "Nine payments are no story yet")
        // Closed in December, it comes back once when the year is whole.
        let closed: String = StorySeason.key(2026, now: day(2026, 12, 20))
        XCTAssertNil(StorySeason.year(enough, now: day(2026, 12, 28), closed: closed))
        XCTAssertEqual(StorySeason.year(enough, now: day(2027, 1, 1), closed: closed), 2026)
        XCTAssertNil(StorySeason.year(enough, now: day(2027, 1, 9), closed: StorySeason.key(2026, now: day(2027, 1, 2))))
    }

    /// The moon offers it by itself once in December and once when the year is whole, never where its card isn't.
    func testTheMoonOffersTheStoryOnceAndOnceAgainWhenTheYearIsWhole() {
        let enough: Ledger = ledger(through: day(2026, 12, 14))
        XCTAssertNil(StorySeason.offering(enough, now: day(2026, 12, 14), closed: "", offered: ""))
        XCTAssertEqual(StorySeason.offering(enough, now: day(2026, 12, 16), closed: "", offered: ""), 2026)
        let december: String = StorySeason.key(2026, now: day(2026, 12, 16))
        XCTAssertNil(StorySeason.offering(enough, now: day(2026, 12, 31), closed: "", offered: december))
        XCTAssertEqual(StorySeason.offering(enough, now: day(2027, 1, 1), closed: "", offered: december), 2026)
        XCTAssertNil(StorySeason.offering(enough, now: day(2027, 1, 20), closed: "", offered: StorySeason.key(2026, now: day(2027, 1, 1))))
        XCTAssertNil(StorySeason.offering(enough, now: day(2026, 12, 20), closed: december, offered: ""), "Its card was sent away")
        XCTAssertNil(StorySeason.offering(Ledger(expenses: Array(enough.expenses.prefix(9))), now: day(2026, 12, 20), closed: "", offered: ""))
    }

    /// The moon's bubble: an offer goes with its words, and saying yes opens it once.
    @MainActor func testTheMoonsOfferGoesWithItsWords() {
        let heart = MoonHeart()
        var seen = 0, opened = 0
        let offer = MoonOffer(words: "A story", button: "Play", seen: { seen += 1 }, accept: { opened += 1 })
        heart.say(offer.words, for: 30, offering: offer)
        XCTAssertEqual(heart.words, "A story")
        XCTAssertNotNil(heart.offer)
        heart.say("Something else", for: 30)
        XCTAssertNil(heart.offer, "Other words offer nothing")
        heart.accept()
        XCTAssertEqual(opened, 0)
        heart.say(offer.words, for: 30, offering: offer)
        heart.accept()
        heart.accept()
        XCTAssertEqual(opened, 1)
        XCTAssertEqual(seen, 1)
        XCTAssertNil(heart.words)
        XCTAssertNil(heart.offer)
    }

    /// The picture to share is made, in its full size.
    @MainActor func testTheYearsPictureCanBeShared() throws {
        for stage in [stage(ledger(through: day(2026, 12, 24)), now: day(2026, 12, 25)), stage(ledger(from: 12, through: day(2026, 12, 6)), now: day(2026, 12, 7))] {
            let picture: StoryPicture = try StoryPoster.picture(stage)
            let image = try XCTUnwrap(UIImage(contentsOfFile: picture.url.path))
            XCTAssertEqual(image.size.width * image.scale, 1_080)
            XCTAssertEqual(image.size.height * image.scale, 1_920)
            try FileManager.default.removeItem(at: picture.url)
        }
    }
}
