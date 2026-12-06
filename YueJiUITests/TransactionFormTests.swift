import XCTest

final class TransactionFormTests: XCTestCase {
    private var runningApp: XCUIApplication?
    override func setUpWithError() throws {
        continueAfterFailure = false
        addUIInterruptionMonitor(withDescription: "Notification permission") { alert in
            // The simulator can inherit an outstanding request from the unit-test
            // host. These form tests do not exercise notification delivery.
            guard alert.label.contains("Would Like to Send You Notifications") else { return false }
            let decline = alert.buttons["Don’t Allow"].exists
                ? alert.buttons["Don’t Allow"] : alert.buttons["Don't Allow"]
            guard decline.exists else { return false }
            decline.tap()
            return true
        }
        addUIInterruptionMonitor(withDescription: "Location permission") { alert in
            let allow = alert.buttons["Allow While Using App"]
            guard allow.exists else { return false }
            allow.tap()
            return true
        }
    }

    override func tearDownWithError() throws {
        if let app = runningApp {
            if (testRun?.failureCount ?? 0) > 0 {
                let state = app.state
                let hierarchy = "UI failure: app state = \(state)\n" + (state == .runningForeground ? app.debugDescription : "App is not in the foreground; no accessibility snapshot is available.")
                print(hierarchy)
                let attachment = XCTAttachment(string: hierarchy)
                attachment.name = "App accessibility hierarchy at failure"
                attachment.lifetime = .keepAlways
                add(attachment)
                if state == .runningForeground {
                    let screenshot = XCTAttachment(screenshot: app.screenshot())
                    screenshot.name = "App screen at failure"
                    screenshot.lifetime = .keepAlways
                    add(screenshot)
                }
            }
            app.terminate()
        }
        runningApp = nil
        try super.tearDownWithError()
    }

    func testFirstAddItemImmediatelyAfterLaunchWithOpening() {
        verifyFirstAddItem(opening: true)
    }

    func testAccountToolsAfterColdLaunchAndTabSwitches() {
        let app = XCUIApplication()
        runningApp = app
        app.launchArguments = ["-appLanguage", "en", "-completedUsageGuide", "YES",
                               "-openingAnimationEnabled", "YES", "-playfulAnimations", "NO",
                               "-automaticSystemAlertsBuild65", "YES", "-automationNotifications", "NO"]
        app.launch()
        let accounts = app.tabBars.buttons["Accounts"]
        XCTAssertTrue(accounts.waitForExistence(timeout: 20))
        for _ in 0..<3 {
            accounts.tap()
            let tools = app.buttons["bankAccount.tools"].firstMatch
            XCTAssertTrue(tools.waitForExistence(timeout: 5))
            tools.tap()
            let parking = app.buttons["Parking assistant"]
            XCTAssertTrue(parking.waitForExistence(timeout: 5))
            parking.tap()
            let page = app.navigationBars["Parking assistant"]
            XCTAssertTrue(page.waitForExistence(timeout: 5))
            page.buttons.element(boundBy: 0).tap()
            XCTAssertTrue(app.navigationBars["Accounts"].waitForExistence(timeout: 5))
            app.tabBars.buttons["Ledger"].tap()
        }
    }

    func testBankInterestFirstPresentationAfterColdLaunch() {
        let app = XCUIApplication()
        runningApp = app
        app.launchArguments = ["-appLanguage", "en", "-completedUsageGuide", "YES",
                               "-openingAnimationEnabled", "NO", "-playfulAnimations", "NO",
                               "-automaticSystemAlertsBuild65", "YES", "-automationNotifications", "NO"]
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["Accounts"].waitForExistence(timeout: 20))
        app.tabBars.buttons["Accounts"].tap()
        let accountsNavigation = app.navigationBars["Accounts"]
        XCTAssertTrue(accountsNavigation.waitForExistence(timeout: 10))
        XCTAssertTrue(app.tabBars.buttons["Accounts"].isSelected)
        // iOS 26 exposes both a toolbar wrapper and its Button with this identifier.
        // Scope to the navigation bar and resolve the first Button. Do not poll
        // several application-wide queries in one predicate: on a busy runner
        // one evaluation can exhaust the entire timeout before checking hitability.
        let addAccount = accountsNavigation.buttons.matching(identifier: "bankAccount.add").firstMatch
        XCTAssertTrue(addAccount.waitForExistence(timeout: 10))
        let addReady = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "enabled == true AND hittable == true"), object: addAccount)
        XCTAssertEqual(XCTWaiter.wait(for: [addReady], timeout: 10), .completed,
                       "Add account button did not become interactive; \(app.debugDescription)")
        // One tap only: do not hide a failed first presentation with a retry.
        addAccount.tap()
        let accountEditor = app.navigationBars["Bank / wallet account"]
        XCTAssertTrue(accountEditor.waitForExistence(timeout: 10),
                      "One Add account tap did not present its editor; \(app.debugDescription)")
        let name = "Interest regression " + UUID().uuidString.prefix(8)
        let field = app.textFields["bankAccount.name"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        enterText(name, into: field, in: app); finishKeyboard(in: app)
        let opening = app.textFields["bankAccount.openingBalance"]
        enterText("0", into: opening, in: app); finishKeyboard(in: app)
        app.navigationBars["Bank / wallet account"].buttons["Save"].tap()
        waitUntilGone(app.navigationBars["Bank / wallet account"])
        app.terminate(); app.launch()
        XCTAssertTrue(app.tabBars.buttons["Accounts"].waitForExistence(timeout: 20))
        app.tabBars.buttons["Accounts"].tap()
        let account = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
        reveal(account, in: app); account.tap()
        for _ in 0..<2 {
            let interest = app.buttons["bankAccount.interest"]
            reveal(interest, in: app); interest.tap()
            let editor = app.navigationBars["Record income"]
            XCTAssertTrue(editor.waitForExistence(timeout: 5))
            XCTAssertEqual(app.state, .runningForeground)
            XCTAssertEqual(app.textFields["income.source"].value as? String, name)
            editor.buttons["Cancel"].tap()
            waitUntilGone(editor)
            XCTAssertTrue(app.navigationBars["Account details"].exists)
        }
    }

    func testFreshLaunchOffersRecoveryBeforeUsageGuide() {
        let app = XCUIApplication()
        runningApp = app
        app.launchArguments = ["-appLanguage", "en", "-completedUsageGuide", "NO",
                               "-openingAnimationEnabled", "NO", "-playfulAnimations", "NO",
                               "-automaticSystemAlertsBuild65", "YES", "-automationNotifications", "NO"]
        app.launch()
        let restore = app.buttons["backup.recover"]
        XCTAssertTrue(restore.waitForExistence(timeout: 20))
        XCTAssertTrue(restore.isHittable)
        app.buttons["backup.welcome.continue"].tap()
        let close = app.buttons["Close guide"]
        XCTAssertTrue(close.waitForExistence(timeout: 10))
        close.tap()
        XCTAssertTrue(app.buttons["overview.manualEntry"].firstMatch.waitForExistence(timeout: 10))
    }

    func testFirstAddItemImmediatelyAfterLaunchWithoutOpening() {
        verifyFirstAddItem(opening: false)
    }

    func testSavedItemFirstTapAfterColdLaunchWithOpening() {
        verifySavedItemEditing(opening: true)
    }

    func testSavedItemFirstTapAfterColdLaunchWithoutOpening() {
        verifySavedItemEditing(opening: false)
    }

    private func verifySavedItemEditing(opening: Bool) {
        let app = XCUIApplication()
        runningApp = app
        app.launchArguments = ["-appLanguage", "en", "-completedUsageGuide", "YES",
                               "-openingAnimationEnabled", opening ? "YES" : "NO",
                               // Functional runs keep decorative motion off. XCTest waits for the app to
                               // idle before every step, so card entrances, chart and gauge sweeps would
                               // only add idle waits to a suite that is close to its CI budget. The
                               // opening layer itself is still shown and must hand over the toolbar
                               // correctly; only its animation is skipped.
                               "-playfulAnimations", "NO",
                               // A case that fails with a dirty New entry leaves its draft in the
                               // simulator's defaults, and every later New entry offers it back with
                               // Save disabled. Shadow the stored draft so each case starts empty.
                               "-expense-draft-v1.new", "none",
                               "-automaticSystemAlertsBuild65", "YES", "-automationNotifications", "NO"]
        app.launch()
        let addEntry = app.buttons["overview.manualEntry"].firstMatch
        XCTAssertTrue(addEntry.waitForExistence(timeout: 20))
        addEntry.tap()
        let merchantName = "Item regression " + UUID().uuidString.prefix(8)
        let amount = app.textFields["transaction.amount"]
        XCTAssertTrue(amount.waitForExistence(timeout: 5))
        amount.tap(); amount.typeText("35.00"); finishKeyboard(in: app)
        let merchant = app.textFields["transaction.merchant"]
        enterText(merchantName, into: merchant, in: app); finishKeyboard(in: app)
        if !opening {
            let description = app.textViews["transaction.description"].exists
                ? app.textViews["transaction.description"] : app.textFields["transaction.description"]
            reveal(description, in: app); description.tap(); description.typeText("Lunch description regression"); finishKeyboard(in: app)
        }
        let addItem = app.buttons["transaction.item.add"]
        let name = app.textFields["transaction.item.name"].firstMatch
        let itemAmount = app.textFields["transaction.item.amount"].firstMatch
        app.navigationBars.buttons["Save"].tap()
        waitUntilGone(app.navigationBars["New entry"])
        XCTAssertTrue(addEntry.waitForExistence(timeout: 10))

        // Saved fixture created through the real UI; startup refreshes stay enabled.
        app.terminate(); app.launch()
        XCTAssertTrue(addEntry.waitForExistence(timeout: 20))
        let purchase = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", merchantName)).firstMatch
        // Long-press creates a separate preview host. It must have the ledger model,
        // stay alive, and still let the user edit and cancel before opening details.
        reveal(purchase, in: app); purchase.press(forDuration: 1.2)
        let contextEdit = app.buttons["Edit"].firstMatch
        XCTAssertTrue(contextEdit.waitForExistence(timeout: 5), "Recent entry context menu must open without terminating the app")
        XCTAssertEqual(app.state, .runningForeground)
        XCTAssertTrue(app.buttons["Delete"].firstMatch.exists)
        contextEdit.tap()
        let expenseEditor = app.navigationBars["Edit expense"]
        XCTAssertTrue(expenseEditor.waitForExistence(timeout: 5))
        expenseEditor.buttons["Cancel"].tap()
        waitUntilGone(expenseEditor)
        // Match the recording: Overview -> saved purchase without items -> Add items.
        reveal(purchase, in: app); purchase.tap()
        XCTAssertTrue(app.navigationBars["Entry details"].waitForExistence(timeout: 5))
        if !opening {
            XCTAssertTrue(app.staticTexts["Lunch description regression"].waitForExistence(timeout: 5),
                          "Saved description must be visible without opening the editor")
        }
        let editItems = app.buttons["transaction.items.edit"]
        for shouldSave in [false, true] {
            reveal(editItems, in: app); editItems.tap()
            let editor = app.navigationBars["Edit items"]
            XCTAssertTrue(editor.waitForExistence(timeout: 5), "Saved empty transaction dismissed its item editor")
            if !shouldSave {
                let charges = app.descendants(matching: .any)["transaction.charges.enabled"].firstMatch
                XCTAssertTrue(charges.waitForExistence(timeout: 5), "Edit items must offer SST / service charge entry even without saved charges")
                dragSheetToDismiss(in: app)
                waitUntilGone(editor)
                XCTAssertTrue(app.navigationBars["Entry details"].exists)
                editItems.tap()
                XCTAssertTrue(editor.waitForExistence(timeout: 5))
            }
            reveal(addItem, in: app); addItem.tap()
            reveal(name, in: app); name.tap(); name.typeText("Original item"); finishKeyboard(in: app)
            reveal(itemAmount, in: app); itemAmount.tap(); itemAmount.typeText("35.00"); finishKeyboard(in: app)
            XCTAssertTrue(editor.exists)
            XCTAssertEqual(name.value as? String, "Original item")
            editor.buttons[shouldSave ? "Save" : "Cancel"].tap()
            if !shouldSave { confirmDiscard(in: app) }
            waitUntilGone(editor)
            XCTAssertTrue(app.navigationBars["Entry details"].exists)
            if !shouldSave {
                XCTAssertEqual(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "transaction.item.open.")).count, 0)
            }
        }
        // The editor's navigation bar can disappear before the sheet's onDismiss.
        // The detail Edit action stays disabled until that callback releases
        // editorPresented. Wait for that real lifecycle signal before Back.
        let detailEdit = app.buttons["transaction.edit"]
        let back = app.navigationBars["Entry details"].buttons["BackButton"]
        let detailReady = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            detailEdit.exists && detailEdit.isEnabled && detailEdit.isHittable &&
                back.exists && back.isEnabled && back.isHittable
        }, object: app)
        XCTAssertEqual(XCTWaiter.wait(for: [detailReady], timeout: 10), .completed,
                       "Detail did not become interactive after closing the item editor; \(app.debugDescription)")
        XCTAssertEqual(app.buttons.matching(identifier: "transaction.edit").count, 1,
                       "The detail must expose a single entry-edit action")
        XCTAssertFalse(app.buttons["transaction.quickEdit"].exists,
                       "Do not duplicate Edit with a second amount/category shortcut")
        let dock = app.tabBars.firstMatch
        XCTAssertLessThanOrEqual(detailEdit.frame.maxY, dock.frame.minY,
                                 "Detail actions must have their own space above navigation")
        back.tap()
        waitUntilGone(app.navigationBars["Entry details"])
        XCTAssertTrue(addEntry.waitForExistence(timeout: 5), "One Back tap must return to Overview")
        let ledger = app.tabBars.buttons["Ledger"]
        ledger.tap()
        reveal(purchase, in: app); purchase.tap()
        XCTAssertTrue(app.navigationBars["Entry details"].waitForExistence(timeout: 5))
        let item = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "transaction.item.open.")).firstMatch

        for attempt in 0..<3 {
            // Exact reported sequence: scroll a saved detail, then ONE item tap.
            reveal(item, in: app); item.tap()
            let editor = app.navigationBars["Edit items"]
            XCTAssertTrue(editor.waitForExistence(timeout: 5), "First tap failed on attempt \(attempt)")
            XCTAssertEqual(app.state, .runningForeground, "App crashed instead of presenting items")
            XCTAssertTrue(name.waitForExistence(timeout: 5))
            XCTAssertEqual(name.value as? String, attempt == 2 ? "Original item saved" : "Original item")
            XCTAssertEqual(itemAmount.value as? String, "35.00")
            reveal(name, in: app); name.tap(); name.typeText(attempt == 1 ? " saved" : " unsaved")
            finishKeyboard(in: app)
            // A dirty sheet drag asks for confirmation and retains the draft.
            dragSheetToDismiss(in: app)
            let discardAlert = app.alerts["Discard changes?"]
            XCTAssertTrue(discardAlert.waitForExistence(timeout: 5))
            let keepEditing = discardAlert.buttons["Keep editing"]
            XCTAssertTrue(keepEditing.waitForExistence(timeout: 5))
            keepEditing.tap()
            XCTAssertTrue(editor.exists)
            XCTAssertTrue((name.value as? String)?.contains(attempt == 1 ? " saved" : " unsaved") == true)
            let category = app.descendants(matching: .any)["transaction.item.category"].firstMatch
            reveal(category, in: app); category.tap()
            XCTAssertTrue(app.navigationBars["Category"].waitForExistence(timeout: 5))
            XCTAssertFalse(app.navigationBars["Belongs to"].exists, "Category tap must not also open ownership")
            let shopping = app.buttons["Shopping"].firstMatch
            XCTAssertTrue(shopping.waitForExistence(timeout: 5))
            let alreadySelected = shopping.isSelected
            shopping.tap()
            // On the final reopen Shopping is already saved. The native Picker
            // can stay on Category when tapping its selected choice; use Back
            // only for that unchanged selection, then verify the retained draft.
            let categoryPage = app.navigationBars["Category"]
            if alreadySelected && categoryPage.exists {
                XCTAssertTrue(shopping.isSelected)
                categoryPage.buttons["BackButton"].tap()
            }
            XCTAssertTrue(editor.waitForExistence(timeout: 5))
            XCTAssertTrue((name.value as? String)?.contains(attempt == 1 ? " saved" : " unsaved") == true)

            if attempt == 1 {
                // Invalid new row must keep all input and must not save a duplicate.
                reveal(addItem, in: app); addItem.tap()
                editor.buttons["Save"].tap()
                XCTAssertTrue(app.alerts["Unable to save"].waitForExistence(timeout: 5))
                app.alerts.buttons["OK"].tap()
                assertItemCount(2, in: app)
                let remove = app.buttons.matching(identifier: "transaction.item.remove")
                    .matching(NSPredicate(format: "value == %@", "2")).firstMatch
                reveal(remove, in: app); remove.tap()
                assertItemCount(1, in: app)
                editor.buttons["Save"].tap()
            } else {
                editor.buttons["Cancel"].tap()
                confirmDiscard(in: app)
            }
            waitUntilGone(editor)
            XCTAssertTrue(app.navigationBars["Entry details"].waitForExistence(timeout: 10), "Save/cancel reset ledger navigation")
            XCTAssertEqual(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "transaction.item.open.")).count, 1)
        }
        app.navigationBars["Entry details"].buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.navigationBars["Ledger"].waitForExistence(timeout: 5))
        XCTAssertTrue(purchase.waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", merchantName)).count, 1)
        // Remove only the unique record this test created and verify the return.
        purchase.tap()
        let delete = app.buttons["transaction.delete"]
        XCTAssertTrue(delete.waitForExistence(timeout: 5)); delete.tap()
        let confirmDelete = app.sheets.buttons["Delete"].firstMatch
        XCTAssertTrue(confirmDelete.waitForExistence(timeout: 5)); confirmDelete.tap()
        waitUntilGone(app.navigationBars["Entry details"])
        XCTAssertTrue(app.navigationBars["Ledger"].waitForExistence(timeout: 10))
        waitUntilGone(purchase)
        // Settings opens from the gear on the Overview; Tools took its tab.
        app.tabBars.buttons["Overview"].tap()
        let settingsButton = app.buttons["overview.settings"]
        XCTAssertTrue(settingsButton.waitForExistence(timeout: 5))
        settingsButton.tap()
        let categories = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Spending categories")).firstMatch
        reveal(categories, in: app)
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Tags & projects")).firstMatch.exists)
        categories.tap()
        XCTAssertTrue(app.navigationBars["Spending categories"].waitForExistence(timeout: 5))
    }

    private func waitUntilGone(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: element)
        let result = XCTWaiter.wait(for: [gone], timeout: 10)
        let alerts = result == .completed ? "" : (runningApp?.alerts.debugDescription ?? "")
        XCTAssertEqual(result, .completed, "Unexpectedly retained \(element). Visible alerts: \(alerts)", file: file, line: line)
    }

    private func verifyFirstAddItem(opening: Bool) {
        let app = XCUIApplication()
        runningApp = app
        // Standard UserDefaults launch overrides, no app-only test code or saved
        // ledger fixtures. Leave the normal startup refresh/rate tasks enabled.
        app.launchArguments = ["-appLanguage", "en", "-completedUsageGuide", "YES",
                               "-openingAnimationEnabled", opening ? "YES" : "NO",
                               // Decorative motion off for functional runs (see verifySavedItemEditing).
                               "-playfulAnimations", "NO",
                               // No draft left by an earlier failed case (see verifySavedItemEditing).
                               "-expense-draft-v1.new", "none",
                               "-automaticSystemAlertsBuild65", "YES", "-automationNotifications", "NO"]
        app.launch()
        // The native toolbar exposes this identifier on both an Other wrapper
        // and its Button. Check and tap the actionable Button, not the wrapper.
        let newEntry = app.buttons["overview.manualEntry"].firstMatch
        XCTAssertTrue(newEntry.waitForExistence(timeout: 20), "Overview Add Entry is absent after launch; app state = \(app.state)")
        XCTAssertTrue(newEntry.isHittable, "Overview Add Entry exists but cannot be tapped after launch")
        let tabBar = app.tabBars.firstMatch
        XCTAssertLessThanOrEqual(newEntry.frame.maxY, tabBar.frame.minY,
                                 "Add Entry's accessible target must not extend behind the tab bar")
        // No warm-up tap or delay after the launch screen becomes interactive.
        newEntry.tap()
        let amount = app.textFields["transaction.amount"]
        XCTAssertTrue(amount.waitForExistence(timeout: 5))
        reveal(amount, in: app); amount.tap(); amount.typeText("35.00")
        finishKeyboard(in: app)
        let merchant = app.textFields["transaction.merchant"]
        enterText("Unsaved purchase", into: merchant, in: app)
        finishKeyboard(in: app)

        // Optional fields are deliberately collapsed in a new, simple entry.
        // Follow the user's disclosure action before exercising location/items.
        let moreOptions = app.buttons["transaction.moreOptions"]
        reveal(moreOptions, in: app)
        XCTAssertEqual(moreOptions.value as? String, "Collapsed")
        moreOptions.tap()
        let expanded = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "Expanded"), object: moreOptions)
        XCTAssertEqual(XCTWaiter.wait(for: [expanded], timeout: 5), .completed,
                       "More entry options must expose the optional editing fields")

        if !opening {
            let location = app.buttons["transaction.place.edit"]
            reveal(location, in: app); location.tap()
            let mapPage = app.navigationBars["Spending location"]
            XCTAssertTrue(mapPage.waitForExistence(timeout: 5), "Location editor must stay presented")
            let placeName = app.textFields["place.name"]
            reveal(placeName, in: app); placeName.tap(); placeName.typeText("Location regression")
            finishKeyboard(in: app)
            let googleImport = app.buttons["place.googleImport"]
            reveal(googleImport, in: app, above: true); googleImport.tap()
            let importPage = app.navigationBars["Import Google place"]
            XCTAssertTrue(importPage.waitForExistence(timeout: 5))
            importPage.buttons["Cancel"].tap()
            waitUntilGone(importPage)
            XCTAssertEqual(placeName.value as? String, "Location regression", "Cancelling import must preserve the location draft")
            googleImport.tap()
            XCTAssertTrue(importPage.waitForExistence(timeout: 5))
            // A vertically expanding TextField can expose either editable AX
            // type. Exclude containers that inherit its identifier.
            let googleInput = app.descendants(matching: .any).matching(NSPredicate(
                format: "identifier == %@ AND (elementType == %d OR elementType == %d)",
                "place.googleImport.input", XCUIElement.ElementType.textField.rawValue,
                XCUIElement.ElementType.textView.rawValue)).firstMatch
            enterText("3.1390, 101.6869", into: googleInput, in: app)
            finishKeyboard(in: app)
            app.buttons["place.googleImport.read"].tap()
            let googleName = app.textFields["place.googleImport.name"]
            XCTAssertTrue(googleName.waitForExistence(timeout: 5))
            enterText("Google location regression", into: googleName, in: app)
            finishKeyboard(in: app)
            let usePlace = app.buttons["place.googleImport.use"]
            reveal(usePlace, in: app); usePlace.tap()
            waitUntilGone(importPage)
            XCTAssertEqual(placeName.value as? String, "Google location regression")
            app.buttons["place.save"].tap()
            waitUntilGone(mapPage)
            XCTAssertTrue(app.navigationBars["New entry"].exists, "Saving a place must not dismiss the transaction")
            XCTAssertTrue(location.exists)
            // Repeated native presentation/return must retain the parent draft.
            for _ in 0..<2 {
                location.tap()
                XCTAssertTrue(mapPage.waitForExistence(timeout: 5))
                mapPage.buttons["Cancel"].tap()
                waitUntilGone(mapPage)
                XCTAssertTrue(app.navigationBars["New entry"].exists)
            }
        }

        let category = app.descendants(matching: .any)["transaction.category"].firstMatch
        // Location is below Category; offscreen Form rows may be unmounted.
        reveal(category, in: app, above: !opening); category.tap()
        // Navigation-style Picker choices are buttons in the native iOS hierarchy.
        let food = app.buttons["Food"].firstMatch
        XCTAssertTrue(food.waitForExistence(timeout: 5), "Food category choice is absent from the native picker"); food.tap()

        let add = app.buttons["transaction.item.add"]
        reveal(add, in: app); add.tap()
        let names = app.textFields.matching(identifier: "transaction.item.name")
        let itemOpened = names.firstMatch.waitForExistence(timeout: 5)
        // These distinguish a terminated app from a dismissed editor.
        XCTAssertEqual(app.state, .runningForeground, "Add Item terminated the app")
        XCTAssertTrue(app.navigationBars["New entry"].exists, "Add Item dismissed the transaction form")
        XCTAssertTrue(itemOpened, "The first Add Item tap did not open an item")
        XCTAssertEqual(names.count, 1)
        names.firstMatch.tap(); names.firstMatch.typeText("Lunch")
        finishKeyboard(in: app)
        XCTAssertEqual(names.firstMatch.value as? String, "Lunch", "Keyboard Done must retain the item draft")

        // Exercise the item's decimal keyboard as well as its name keyboard.
        let itemAmount = app.textFields["transaction.item.amount"].firstMatch
        reveal(itemAmount, in: app); itemAmount.tap(); itemAmount.typeText("35.00")
        finishKeyboard(in: app)
        XCTAssertEqual(itemAmount.value as? String, "35.00", "Keyboard Done must retain the item amount")

        // Item category navigation must return to the same unsaved form.
        let itemCategory = app.descendants(matching: .any)["transaction.item.category"].firstMatch
        reveal(itemCategory, in: app); itemCategory.tap()
        XCTAssertTrue(app.navigationBars["Category"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.navigationBars["Belongs to"].exists, "Category tap must not also open ownership")
        let shopping = app.buttons["Shopping"].firstMatch
        XCTAssertTrue(shopping.waitForExistence(timeout: 5), "Shopping category choice is absent from the native picker"); shopping.tap()
        XCTAssertEqual(names.firstMatch.value as? String, "Lunch")
        let ownership = app.descendants(matching: .any)["transaction.item.ownership"].firstMatch
        reveal(ownership, in: app); ownership.tap()
        let owners = app.navigationBars["Belongs to"]
        XCTAssertTrue(owners.waitForExistence(timeout: 5))
        app.buttons["Me"].firstMatch.tap()
        owners.buttons["Done"].tap()
        XCTAssertTrue(app.navigationBars["New entry"].waitForExistence(timeout: 5))
        XCTAssertEqual(names.firstMatch.value as? String, "Lunch", "Choosing ownership must retain the unsaved item")
        XCTAssertEqual(itemAmount.value as? String, "35.00")
        dragSheetToDismiss(in: app)
        let discardAlert = app.alerts["Discard changes?"]
        XCTAssertTrue(discardAlert.waitForExistence(timeout: 5),
                      "After returning from category and ownership, the root editor must still handle a rejected dismissal and offer Keep editing")
        let keepDraft = discardAlert.buttons["Keep editing"]
        XCTAssertTrue(keepDraft.waitForExistence(timeout: 5))
        keepDraft.tap()
        waitUntilGone(discardAlert)
        XCTAssertEqual(names.firstMatch.value as? String, "Lunch")
        XCTAssertEqual(itemAmount.value as? String, "35.00")
        reveal(add, in: app); add.tap()
        assertItemCount(2, in: app)
        reveal(add, in: app); add.tap()
        assertItemCount(3, in: app)

        // Removing rows must not redirect retained field/picker bindings.
        let originalName = names.matching(NSPredicate(format: "label == %@", "Item name 1")).firstMatch
        reveal(originalName, in: app, above: true)
        XCTAssertEqual(originalName.value as? String, "Lunch", "Adding rows must retain the original offscreen item")
        let remove = app.buttons.matching(identifier: "transaction.item.remove")
            .matching(NSPredicate(format: "value == %@", "1")).firstMatch
        reveal(remove, in: app); remove.tap()
        assertItemCount(2, in: app)
        let remainingName = names.matching(NSPredicate(format: "label == %@", "Item name 1")).firstMatch
        reveal(remainingName, in: app, above: true)
        remainingName.tap(); remainingName.typeText("Supplies")
        finishKeyboard(in: app)
        XCTAssertEqual(remainingName.value as? String, "Supplies")
        reveal(merchant, in: app, above: true)
        XCTAssertEqual(merchant.value as? String, "Unsaved purchase")
        reveal(amount, in: app, above: true)
        XCTAssertEqual(amount.value as? String, "35.00")
        XCTAssertFalse(app.staticTexts["Tags"].exists)
        XCTAssertTrue(app.navigationBars["New entry"].exists)
        app.navigationBars.buttons["Cancel"].tap()
        confirmDiscard(in: app)
        XCTAssertTrue(newEntry.waitForExistence(timeout: 5))
        newEntry.tap()
        let cleanEditor = app.navigationBars["New entry"]
        XCTAssertTrue(cleanEditor.waitForExistence(timeout: 5))
        dragSheetToDismiss(in: app)
        waitUntilGone(cleanEditor)
        XCTAssertTrue(newEntry.waitForExistence(timeout: 5))
    }

    private func dragSheetToDismiss(in app: XCUIApplication) {
        // swipeDown() on a 54-point navigation bar does not reliably cross the
        // sheet's dismissal threshold. Exercise the actual native grabber with
        // a screen-relative drag, for both unchanged and dirty editors.
        let grabber = app.buttons["Sheet Grabber"].firstMatch
        XCTAssertTrue(grabber.waitForExistence(timeout: 5), "Native sheet grabber is missing")
        XCTAssertTrue(grabber.isHittable, "Native sheet grabber is not interactive")
        let start = grabber.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85))
        print("Dismissing sheet from grabber \(grabber.frame) toward lower screen \(app.frame)")
        start.press(forDuration: 0.1, thenDragTo: end)
    }

    private func assertItemCount(_ expected: Int, in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        // Native Forms virtualize offscreen fields. Count the full draft via the
        // user-facing accessibility value, not instantiated TextField elements.
        let add = app.buttons["transaction.item.add"]
        reveal(add, in: app)
        XCTAssertEqual(add.value as? String, "\(expected) items", file: file, line: line)
    }

    private func confirmDiscard(in app: XCUIApplication) {
        let alert = app.alerts["Discard changes?"]
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        XCTAssertTrue(alert.buttons["Keep editing"].exists)
        let discard = alert.buttons["Discard changes"]
        XCTAssertTrue(discard.waitForExistence(timeout: 5))
        discard.tap()
    }

    private func reveal(_ element: XCUIElement, in app: XCUIApplication, above: Bool = false,
                        file: StaticString = #filePath, line: UInt = #line) {
        for _ in 0..<8 {
            guard !app.alerts.firstMatch.exists else {
                XCTFail("Cannot scroll while an alert covers the form: \(app.alerts.firstMatch.label)", file: file, line: line)
                return
            }
            // Large navigation titles collapse while scrolling. Measure again
            // rather than retaining the initial, taller navigation-bar bounds.
            let viewport = unobscuredContent(in: app)
            guard viewport.height > 80 else {
                XCTFail("No usable scroll area: \(viewport)")
                return
            }
            var distance = viewport.height * (above ? 0.35 : -0.35)
            if element.exists {
                let frame = element.frame
                // A partly exposed row can be hittable while its tap point lies
                // beneath Edit/Delete or the tab bar. Reveal the whole target.
                if !frame.isEmpty && viewport.contains(frame) && element.isHittable { return }
                if !frame.isEmpty {
                    let correction = viewport.midY - frame.midY
                    let limit = viewport.height * 0.35
                    distance = min(limit, max(-limit, correction))
                    if abs(distance) < 24 { distance = above ? 24 : -24 }
                }
            }
            // Drag within the scrollable content, away from fixed Add/Edit
            // buttons. Short corrections avoid flinging a row past the top,
            // then past the footer again on the next attempt.
            let origin = app.coordinate(withNormalizedOffset: .zero)
            let start = origin.withOffset(CGVector(dx: viewport.midX, dy: viewport.midY - distance / 2))
            let end = origin.withOffset(CGVector(dx: viewport.midX, dy: viewport.midY + distance / 2))
            start.press(forDuration: 0.05, thenDragTo: end)
        }
        let viewport = unobscuredContent(in: app)
        XCTAssertTrue(element.exists && element.isHittable && viewport.contains(element.frame),
                      "Could not fully reveal \(element) above the screen controls; viewport=\(viewport), target=\(element.exists ? element.frame : .zero)", file: file, line: line)
    }

    private func unobscuredContent(in app: XCUIApplication) -> CGRect {
        let screen = app.frame
        // A target at the bottom edge may be reported hittable even though its
        // tap falls in the home-indicator/scroll-settling area. Keep the whole
        // field inside a padded viewport, including when a sheet covers tabs.
        var usableBottom = screen.maxY - 36
        let keyboard = app.keyboards.firstMatch
        if keyboard.exists { usableBottom = min(usableBottom, keyboard.frame.minY - 12) }
        // An editor sheet covers the underlying tab bar and detail actions.
        // Query its navigation bar directly instead of probing hidden controls.
        let editorBar = app.navigationBars.matching(NSPredicate(
            format: "identifier == 'New entry' OR identifier == 'Edit items'")).firstMatch
        if editorBar.exists && editorBar.isHittable {
            let top = editorBar.frame.maxY
            return CGRect(x: screen.minX, y: top + 8, width: screen.width, height: max(0, usableBottom - top - 8))
        }
        var top = screen.minY
        var bottom = usableBottom
        for bar in app.navigationBars.allElementsBoundByIndex where bar.isHittable {
            top = max(top, bar.frame.maxY)
        }
        let tabBar = app.tabBars.firstMatch
        if tabBar.exists && tabBar.isHittable { bottom = min(bottom, tabBar.frame.minY) }
        // Overview Add Entry belongs to the top toolbar. Its frame must not
        // reduce the content viewport as a bottom floating action would.
        for id in ["transaction.edit", "transaction.delete"] {
            let control = app.buttons[id].firstMatch
            if control.exists && control.isHittable { bottom = min(bottom, control.frame.minY - 12) }
        }
        return CGRect(x: screen.minX, y: top, width: screen.width, height: max(0, bottom - top))
    }

    private func enterText(_ text: String, into field: XCUIElement, in app: XCUIApplication,
                           file: StaticString = #filePath, line: UInt = #line) {
        reveal(field, in: app, file: file, line: line)
        field.tap()
        // One tap only: a genuine focus regression should still fail. Wait for
        // keyboard presentation rather than immediately dispatching key events.
        guard app.keyboards.firstMatch.waitForExistence(timeout: 5) else {
            XCTFail("Field did not open the keyboard after one tap: \(field.identifier), frame=\(field.frame)", file: file, line: line)
            return
        }
        field.typeText(text)
        // Wait for the accessibility value to catch up after key synthesis.
        // Never retype missing characters or accept a partial value.
        let complete = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            guard let snapshot = try? field.snapshot() else { return false }
            return (snapshot.value as? String) == text
        }, object: nil)
        // A simulator accessibility round trip can exceed five seconds while
        // the keyboard is active. Keep exact equality and never retype/retry.
        XCTAssertEqual(XCTWaiter.wait(for: [complete], timeout: 15), .completed,
                       "Typed text must reach the intended field. Expected: \(text); actual: \(String(describing: field.value))", file: file, line: line)
    }

    private func finishKeyboard(in app: XCUIApplication) {
        let done = app.toolbars.buttons["Done"].firstMatch
        if done.exists {
            done.tap()
            // Inspect one coherent snapshot: separate live queries can each
            // consume seconds on CI and exhaust the polling deadline.
            let dismissed = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                guard let snapshot = try? app.snapshot() else { return false }
                return !self.containsKeyboardControl(snapshot)
            }, object: app)
            XCTAssertEqual(XCTWaiter.wait(for: [dismissed], timeout: 15), .completed,
                           "Keyboard dismissal could not be verified: keyboard or toolbar Done remains, or snapshot unavailable")
        }
    }

    private func containsKeyboardControl(_ snapshot: any XCUIElementSnapshot, inToolbar: Bool = false) -> Bool {
        let toolbar = inToolbar || snapshot.elementType == .toolbar
        if snapshot.elementType == .keyboard { return true }
        if toolbar && snapshot.elementType == .button && (snapshot.label == "Done" || snapshot.identifier == "Done") { return true }
        return snapshot.children.contains { containsKeyboardControl($0, inToolbar: toolbar) }
    }

    /// Walks the main screens with sample data and keeps a screenshot of each, so the layout can be checked by eye.
    /// It never fails the build: a screen it can't reach is skipped.
    func testScreenTour() {
        let app = XCUIApplication()
        runningApp = app
        app.launchArguments = ["-appLanguage", "en", "-completedUsageGuide", "YES",
                               "-openingAnimationEnabled", "NO", "-playfulAnimations", "NO",
                               "-automaticSystemAlertsBuild65", "YES", "-automationNotifications", "NO",
                               "-screenshotSample", "YES"]
        app.launch()
        let tabs = app.tabBars
        guard tabs.buttons["Overview"].waitForExistence(timeout: 25) else { return }
        sleep(2)
        tourSnap(app, "01 Overview")
        app.swipeUp()
        tourSnap(app, "02 Overview, lower")
        if tourTap(tabs.buttons["Ledger"]) { tourSnap(app, "03 Ledger") }
        if tourTap(tabs.buttons["Accounts"]) { tourSnap(app, "04 Accounts") }
        if tourTap(tabs.buttons["Friends"]) { tourSnap(app, "05 Friends") }
        guard tourTap(tabs.buttons["Tools"]) else { return }
        tourSnap(app, "06 Tools")
        app.swipeUp()
        tourSnap(app, "07 Tools, lower")
        tourVisit(app, tool: "tools.priceTracker", name: "08 Price tracker") {
            if self.tourTap(app.buttons["prices.shoppingList"]) {
                self.tourSnap(app, "09 Shopping list")
                self.tourBack(app)
            }
        }
        tourVisit(app, tool: "tools.recurring", name: "10 Bills & subscriptions")
        tourVisit(app, tool: "tools.chargeWatch", name: "11 Charge watch")
        tourVisit(app, tool: "tools.savings", name: "12 Savings goals")
        tourVisit(app, tool: "tools.monthlyReview", name: "13 Monthly review")
        tourVisit(app, tool: "tools.yearReview", name: "14 Year in review")
        tourVisit(app, tool: "tools.receipt", name: "15 Receipt split")
        tourVisit(app, tool: "tools.carCosts", name: "16 Car costs")
        tourVisit(app, tool: "tools.moneyHealth", name: "17 Money health")
        tourVisit(app, tool: "tools.netWorth", name: "18 Net worth")
    }

    @discardableResult private func tourTap(_ element: XCUIElement) -> Bool {
        guard element.waitForExistence(timeout: 5), element.isHittable else { return false }
        element.tap()
        sleep(2)
        return true
    }
    private func tourSnap(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
    /// Back one screen, or down from a sheet.
    private func tourBack(_ app: XCUIApplication) {
        let first = app.navigationBars.buttons.element(boundBy: 0)
        if first.exists && first.isHittable { first.tap() } else { app.swipeDown(velocity: .fast) }
        sleep(1)
    }
    /// Scrolls the Tools list until the tile shows.
    private func tourReveal(_ element: XCUIElement, in app: XCUIApplication) -> Bool {
        if element.waitForExistence(timeout: 3) && element.isHittable { return true }
        for _ in 0..<3 {
            app.swipeUp()
            if element.exists && element.isHittable { return true }
        }
        for _ in 0..<6 {
            app.swipeDown()
            if element.exists && element.isHittable { return true }
        }
        return false
    }
    private func tourVisit(_ app: XCUIApplication, tool: String, name: String, then more: (() -> Void)? = nil) {
        let tile = app.buttons[tool].firstMatch
        guard tourReveal(tile, in: app), tourTap(tile) else { return }
        tourSnap(app, name)
        more?()
        tourBack(app)
    }
}
