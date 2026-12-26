import XCTest

/// Uses the app the way a person does, on the sample ledger (debug launch argument -screenshotSample): every tab,
/// every tool, Settings and its pages, an entry, an account and a friend.
///
/// For each screen it keeps a screenshot and writes one "WALK|" line to the log with the screen's title and what it
/// shows. CI posts those lines as annotations, which can be read without signing in, so the whole app can be checked
/// screen by screen from the run page. The walk fails only when the app stops running. A screen that didn't open,
/// or that showed an alert, is listed in the final "WALK|summary" line for a person to judge, without failing the
/// build: on a busy simulator a slow screen is not a broken one.
final class UserWalkthroughTests: XCTestCase {
    private var app: XCUIApplication!
    private var step = 0
    private var currentTab = "Overview"
    private var problems: [String] = []
    private var crashes: [String] = []

    override func setUpWithError() throws {
        continueAfterFailure = true
        addUIInterruptionMonitor(withDescription: "System permission") { alert in
            // Location is allowed so Parking shows its real page; anything else is declined.
            for title in ["Allow While Using App", "Don’t Allow", "Don't Allow", "Not Now", "OK"] where alert.buttons[title].exists {
                alert.buttons[title].tap()
                return true
            }
            return false
        }
    }

    override func tearDownWithError() throws {
        app?.terminate()
        app = nil
        try super.tearDownWithError()
    }

    func testUserWalkthrough() {
        walkLaunch()
        guard app.tabBars.buttons["Overview"].waitForExistence(timeout: 25) else {
            XCTFail("The app never reached the Overview; state \(app.state.rawValue)")
            return
        }
        walkOverview()
        walkLedger()
        walkTools()
        walkAccounts()
        walkFriends()
        walkSettings()
        let found: String = problems.isEmpty ? "none" : problems.joined(separator: "; ")
        print("WALK|summary|" + String(step) + " screens|stopped: " + (crashes.isEmpty ? "never" : crashes.joined(separator: ", ")) + "|to check: " + found)
        XCTAssertTrue(crashes.isEmpty, "The app stopped running at: " + crashes.joined(separator: ", "))
    }

    // MARK: - The walk

    private func walkOverview() {
        walkTab("Overview")
        walkLook("Overview")
        app.swipeUp()
        walkLook("Overview, lower")
        app.swipeDown(); app.swipeDown()
        walkOpen("New entry", app.buttons["overview.manualEntry"].firstMatch)
        walkOpen("Record income", app.buttons["overview.recordIncome"].firstMatch)
        walkOpen("Star path", app.buttons["overview.stars"].firstMatch)
        walkOpen("Insights & plans", app.buttons["overview.insights"].firstMatch) {
            self.walkOpen("Budget savings", self.app.buttons["overview.budgetSavings"].firstMatch)
            self.walkOpen("Year review", self.app.buttons["overview.yearReview"].firstMatch) {
                self.walkOpen("Year story", self.app.buttons["year.story"].firstMatch)
            }
        }
    }

    private func walkLedger() {
        walkTab("Ledger")
        walkLook("Ledger")
        walkOpen("Entry with friends (Sushi King)", walkButton(containing: "Sushi King"))
        walkOpen("Entry with items (Lotus's)", walkButton(containing: "Lotus"))
        let filters = app.buttons["ledger.filters.toggle"].firstMatch
        if walkReveal(filters) {
            let ledgerBars: String = walkBars()
            filters.tap()
            walkLook("Ledger filters")
            // The filters are a menu, which covers the tab bar until a tap outside closes it.
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6)).tap()
            sleep(1)
            // That tap can reach an entry on some versions; start clean rather than guess.
            if walkBars() != ledgerBars { walkRestart() }
        }
        let tools = app.buttons["More tools"].firstMatch
        if walkReveal(tools) {
            let ledgerBars: String = walkBars()
            tools.tap()
            let choice = app.buttons["Review possible duplicates"].firstMatch
            if choice.waitForExistence(timeout: 3) {
                walkOpen("Ledger › Possible duplicates", choice, back: ledgerBars)
            } else {
                walkNote("Ledger › Possible duplicates", "not in the ledger's tools menu")
                walkRestart()
            }
        }
    }

    private let toolTiles: [(id: String, name: String)] = [
        ("tools.receipt", "Scan receipt"), ("tools.screenshot", "Import screenshot"), ("tools.reimbursements", "Reimbursements"),
        ("tools.recurring", "Bills & subscriptions"), ("tools.priceTracker", "Price tracker"), ("tools.travel", "Travel books"),
        ("tools.parking", "Parking"), ("tools.carCosts", "Car costs"), ("tools.fuelSubsidy", "BUDI95 fuel"),
        ("tools.monthlyReview", "Monthly review"), ("tools.yearReview", "Year in review"), ("tools.chargeWatch", "Charge watch"),
        ("tools.savings", "Savings goals"), ("tools.challenges", "Challenges"), ("tools.debtPayoff", "Debt payoff"),
        ("tools.moneyHealth", "Money health"), ("tools.netWorth", "Net worth"), ("tools.forecast", "Month-end forecast"),
        ("tools.market", "Investments"), ("tools.taxRelief", "Tax relief"), ("tools.warranties", "Warranties"),
    ]

    private func walkTools() {
        walkTab("Tools")
        walkLook("Tools")
        for tile in toolTiles {
            walkOpen("Tools › " + tile.name, app.buttons[tile.id].firstMatch) {
                if tile.id == "tools.priceTracker" {
                    self.walkOpen("Shopping list", self.app.buttons["prices.shoppingList"].firstMatch)
                }
            }
        }
    }

    private func walkAccounts() {
        walkTab("Accounts")
        walkLook("Accounts")
        walkOpen("Account (Maybank Savings)", walkButton(containing: "Maybank Savings"))
        walkOpen("Transfers / TNG top-ups", app.buttons["bankAccount.transfers"].firstMatch)
        walkOpen("Transfer", app.buttons["bankAccount.transfer"].firstMatch)
        walkOpen("Add account", app.buttons["bankAccount.add"].firstMatch)
        walkOpen("Accounts › Investments", app.buttons["bankAccount.investments"].firstMatch)
        walkOpen("Accounts › Parking assistant", app.buttons["bankAccount.parking"].firstMatch)
    }

    private func walkFriends() {
        walkTab("Friends")
        walkLook("Friends")
        let amy = NSPredicate(format: "identifier == %@ AND label CONTAINS %@", "friends.open", "Amy")
        walkOpen("Friend (Amy)", app.buttons.matching(amy).firstMatch)
        // The pill in the same row settles instead of opening the friend.
        walkOpen("Settle with Amy", walkButton(containing: "Settle with Amy")) {
            if !self.app.buttons["settle.item"].firstMatch.waitForExistence(timeout: 3) { self.walkNote("Settle with Amy", "opened something else") }
        }
        walkOpen("My payment QR", app.buttons["friends.paymentQR"].firstMatch)
    }

    private func walkSettings() {
        walkTab("Overview")
        walkOpen("Settings", app.buttons["overview.settings"].firstMatch) {
            self.walkOpen("Settings › Account & sync", self.app.buttons["settings.account"].firstMatch) {
                // Only an account that is signed in has a password to change.
                let password = self.app.buttons["settings.accountSecurity"].firstMatch
                if password.exists { self.walkOpen("Account & sync › Password", password) }
            }
            let pages: [String] = ["AI features", "Appearance & language", "Reminders & notifications", "Automatic recording",
                                   "Spending categories", "Foreign currency", "Backups & export", "About YueJi"]
            for page in pages {
                self.walkOpen("Settings › " + page, self.walkButton(beginning: page)) {
                    if page == "Appearance & language" {
                        self.walkOpen("Overview shortcuts", self.app.buttons["settings.shortcuts"].firstMatch)
                        self.walkOpen("Sky & festivals", self.app.buttons["settings.sky"].firstMatch)
                    }
                    if page == "Spending categories" {
                        self.walkOpen("Remembered shops", self.walkButton(beginning: "Remembered shops"))
                    }
                    if page == "Automatic recording" {
                        self.walkOpen("Recent automatic entries", self.walkButton(beginning: "Recent automatic entries"))
                    }
                }
            }
            self.walkOpen("Getting started", self.walkButton(beginning: "Getting started"))
        }
    }

    // MARK: - Moving around

    private func walkLaunch() {
        app = XCUIApplication()
        app.launchArguments = ["-appLanguage", "en", "-completedUsageGuide", "YES",
                               "-openingAnimationEnabled", "NO", "-playfulAnimations", "NO",
                               "-expense-draft-v1.new", "none",
                               "-automaticSystemAlertsBuild65", "YES", "-automationNotifications", "NO",
                               "-screenshotSample", "YES"]
        app.launch()
    }

    /// Starts the app again on the current tab, after it stopped or the walk lost its way.
    private func walkRestart() {
        app.terminate()
        walkLaunch()
        _ = app.tabBars.buttons["Overview"].waitForExistence(timeout: 25)
        let tab = app.tabBars.buttons[currentTab]
        if tab.exists && tab.isHittable { tab.tap(); sleep(1) }
    }

    private func walkTab(_ name: String) {
        currentTab = name
        if app.state != .runningForeground { walkRestart() }
        var tab = app.tabBars.buttons[name]
        if !(tab.waitForExistence(timeout: 10) && tab.isHittable) {
            // Something left open covers the tab bar: say so, and carry on from a fresh start.
            walkNote(name, "tab was covered, so the app was started again")
            walkRestart()
            tab = app.tabBars.buttons[name]
        }
        guard tab.waitForExistence(timeout: 10), tab.isHittable else {
            walkNote(name, "tab not reachable")
            return
        }
        tab.tap()
        sleep(1)
    }

    /// Opens a screen, looks at it, runs `more` on it, then goes back to where it started.
    private func walkOpen(_ name: String, _ element: XCUIElement, back: String? = nil, then more: (() -> Void)? = nil) {
        if app.state != .runningForeground { walkRestart() }
        guard walkReveal(element) else {
            walkNote(name, "not found")
            return
        }
        let before: String = walkBars()
        element.tap()
        var opened: Bool = walkWait { self.app.state != .runningForeground || self.walkBars() != before }
        if !opened && element.exists && element.isHittable {
            // A tap can land while a list is still coasting. A second one tells that apart from a dead button.
            let frame: CGRect = element.frame
            element.tap()
            opened = walkWait { self.app.state != .runningForeground || self.walkBars() != before }
            if opened { walkNote(name, "opened on the second tap, at y " + String(Int(frame.midY))) }
        }
        walkLook(name)
        guard app.state == .runningForeground else { return }
        guard opened else {
            walkNote(name, "did not open")
            return
        }
        more?()
        walkClose(back: back ?? before)
    }

    /// Back, Cancel/Done/Close, or a drag on the sheet, until the screen it started from is showing again.
    private func walkClose(back target: String) {
        for _ in 0..<4 {
            if app.state != .runningForeground { return }
            if walkBars() == target { return }
            if walkDismissAlert() { continue }
            if walkTapLast(app.navigationBars.buttons.matching(identifier: "BackButton")) { continue }
            let closers = NSPredicate(format: "label IN %@", ["Cancel", "Done", "Close", "Close guide"])
            if walkTapLast(app.navigationBars.buttons.matching(closers)) {
                let discard = app.alerts.buttons["Discard changes"]
                if discard.waitForExistence(timeout: 1) { discard.tap() }
                continue
            }
            let grabber = app.buttons["Sheet Grabber"].firstMatch
            if grabber.exists && grabber.isHittable {
                let start = grabber.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                start.press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9)))
            } else {
                app.swipeDown(velocity: .fast)
            }
            sleep(1)
        }
        if app.state == .runningForeground && walkBars() != target {
            walkNote("return", "could not go back to the previous screen, so the app was started again")
            walkRestart()
        }
    }

    @discardableResult private func walkTapLast(_ query: XCUIElementQuery) -> Bool {
        let hittable: [XCUIElement] = query.allElementsBoundByIndex.filter { $0.exists && $0.isHittable }
        guard let last = hittable.last else { return false }
        last.tap()
        sleep(1)
        return true
    }

    @discardableResult private func walkDismissAlert() -> Bool {
        let alert = app.alerts.firstMatch
        guard alert.exists else { return false }
        let buttons: [XCUIElement] = alert.buttons.allElementsBoundByIndex
        let preferred: XCUIElement? = buttons.first { ["OK", "Cancel", "Not now", "Discard changes"].contains($0.label) } ?? buttons.last
        preferred?.tap()
        sleep(1)
        return true
    }

    /// Scrolls the current screen until the element can be tapped.
    private func walkReveal(_ element: XCUIElement) -> Bool {
        if element.waitForExistence(timeout: 3) && element.isHittable { return true }
        for _ in 0..<4 {
            app.swipeUp()
            if element.exists && element.isHittable { return true }
        }
        for _ in 0..<8 {
            app.swipeDown()
            if element.exists && element.isHittable { return true }
        }
        return false
    }

    private func walkWait(timeout: TimeInterval = 6, _ condition: () -> Bool) -> Bool {
        let end = Date().addingTimeInterval(timeout)
        while Date() < end {
            if condition() { return true }
            usleep(400_000)
        }
        return condition()
    }

    private func walkButton(containing text: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    private func walkButton(beginning text: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", text)).firstMatch
    }

    // MARK: - Looking

    /// The navigation bars on screen, which change when a page is pushed or a sheet is presented.
    private func walkBars() -> String {
        guard let root = try? app.snapshot() else { return "?" }
        var bars: [String] = []
        func visit(_ node: XCUIElementSnapshot) {
            if node.elementType == .navigationBar { bars.append(node.identifier) }
            for child in node.children { visit(child) }
        }
        visit(root)
        return bars.joined(separator: " > ")
    }

    private func walkNote(_ name: String, _ problem: String) {
        problems.append(name + ": " + problem)
        print("WALK|-- " + name + "|" + problem.uppercased())
    }

    /// Keeps a screenshot and one line saying what the screen shows.
    private func walkLook(_ name: String) {
        step += 1
        let label: String = (step < 10 ? "0" : "") + String(step) + " " + name
        // Lists work out their figures in the background; give them a moment.
        sleep(2)
        guard app.state == .runningForeground else {
            crashes.append(name)
            print("WALK|" + label + "|STOPPED: the app is no longer running (state " + String(app.state.rawValue) + ")")
            walkRestart()
            return
        }
        let seen = walkRead()
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = label
        shot.lifetime = .keepAlways
        add(shot)
        var line: String = "WALK|" + label + "|" + seen.title
        if let alert = seen.alert {
            problems.append(name + ": alert “" + alert + "”")
            line += "|ALERT: " + alert
        }
        print(line + "|" + seen.texts.joined(separator: " · "))
        if seen.alert != nil { walkDismissAlert() }
    }

    /// The screen's title, any alert, and its text and buttons, in reading order.
    private func walkRead() -> (title: String, alert: String?, texts: [String]) {
        guard let root = try? app.snapshot() else { return ("(no snapshot)", nil, []) }
        let screen: CGRect = root.frame
        var bars: [String] = []
        var alert: String?
        var texts: [String] = []
        var seen = Set<String>()
        func clean(_ value: String) -> String {
            let flat: String = value.split(whereSeparator: { $0.isNewline }).joined(separator: " / ").replacingOccurrences(of: "|", with: "/")
            return flat.count > 90 ? String(flat.prefix(90)) + "…" : flat
        }
        func alertText(_ node: XCUIElementSnapshot) -> [String] {
            var parts: [String] = []
            if node.elementType == .staticText && !node.label.isEmpty { parts.append(node.label) }
            for child in node.children { parts += alertText(child) }
            return parts
        }
        func visit(_ node: XCUIElementSnapshot, inTabBar: Bool) {
            let type = node.elementType
            if type == .navigationBar { bars.append(node.identifier) }
            if type == .alert {
                let parts: [String] = [node.label] + alertText(node)
                alert = clean(parts.filter { !$0.isEmpty }.joined(separator: " — "))
                return
            }
            let tabBar: Bool = inTabBar || type == .tabBar
            let wanted: Bool = type == .staticText || type == .button || type == .textField || type == .switch
            if !tabBar && wanted && texts.count < 45 && !node.frame.isEmpty && screen.intersects(node.frame) {
                var text: String = node.label
                if type == .textField || type == .switch, let value = node.value as? String, !value.isEmpty {
                    text += (text.isEmpty ? "" : ": ") + value
                }
                let shown: String = clean(text.trimmingCharacters(in: .whitespacesAndNewlines))
                if !shown.isEmpty && shown != "BackButton" && seen.insert(shown).inserted {
                    texts.append(type == .button ? "[" + shown + "]" : shown)
                }
            }
            for child in node.children { visit(child, inTabBar: tabBar) }
        }
        visit(root, inTabBar: false)
        let title: String = bars.filter { !$0.isEmpty }.joined(separator: " > ")
        return (title.isEmpty ? "(no title)" : title, alert, texts)
    }
}

// Design preview helper (design-preview branch only): taps through the app with animations on while the screen is
// recorded; each MOTION line gives the moment just before a tap, so the frames after it can be cut out.
final class MotionWalk: XCTestCase {
    private let app = XCUIApplication()
    private func mark(_ name: String) { print(String(format: "MOTION|%@|%.3f", name, Date().timeIntervalSince1970)) }
    private func shot(_ name: String) {
        let picture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        picture.name = "motion_" + name
        picture.lifetime = .keepAlways
        add(picture)
    }
    /// Scrolls down until the element can be tapped.
    private func find(_ element: XCUIElement) {
        for _ in 0..<5 where !(element.exists && element.isHittable) { app.swipeUp(velocity: .slow); sleep(1) }
    }
    @discardableResult private func tap(_ element: XCUIElement, _ name: String, wait: UInt32 = 2, scroll: Bool = false) -> Bool {
        if scroll { find(element) }
        guard element.waitForExistence(timeout: 6), element.isHittable else { print("MOTIONMISS|" + name); shot("miss_" + name); return false }
        mark(name)
        element.tap()
        sleep(wait)
        shot(name)
        return true
    }
    private func back(_ name: String) {
        let button = app.navigationBars.buttons.element(boundBy: 0)
        guard button.exists, button.isHittable else { print("MOTIONMISS|" + name); shot("miss_" + name); return }
        mark(name)
        button.tap(); sleep(2)
        shot(name)
    }
    func testMotion() {
        continueAfterFailure = true
        app.launchArguments = ["-appLanguage", "en", "-completedUsageGuide", "YES", "-openingAnimationEnabled", "YES",
                               "-automaticSystemAlertsBuild65", "YES", "-automationNotifications", "NO", "-screenshotSample", "YES",
                               "-expense-draft-v1.new", "none", "-feedbackSounds", "NO", "-festivalThemes", "NO", "-previewStill", "YES"]
        app.terminate(); sleep(2)
        mark("launch")
        app.launch()
        _ = app.tabBars.buttons["Overview"].waitForExistence(timeout: 25)
        sleep(2)
        // The system's "Would Like to Send You Notifications" covers the page and swallows the first tap.
        let question = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if question.waitForExistence(timeout: 3) { question.buttons.element(boundBy: 0).tap(); sleep(1) }
        tap(app.buttons["Previous month"].firstMatch, "previousMonth")
        tap(app.buttons["overview.moon"].firstMatch, "backToThisMonth")
        tap(app.buttons["Hide amounts"].firstMatch, "hide")
        tap(app.buttons["Show amounts"].firstMatch, "show")
        tap(app.buttons["overview.whereItWent"].firstMatch, "openInsights")
        // Does the page follow a month chosen on its own chart?
        app.swipeUp(); sleep(1)
        shot("insights_lower")
        let chart = app.otherElements["Spending trend"].firstMatch
        if chart.waitForExistence(timeout: 3) {
            mark("chartMonth")
            chart.coordinate(withNormalizedOffset: CGVector(dx: 0.62, dy: 0.7)).tap(); sleep(2)
            shot("insights_other_month")
        } else { print("MOTIONMISS|chart") }
        if tap(app.buttons["overview.yearReview"].firstMatch, "openYear", scroll: true) { back("closeYear") }
        // Can the last row be reached? Counts the walkthrough's own kind of swipe.
        let last = app.buttons["overview.budgetSavings"].firstMatch
        for _ in 0..<8 { app.swipeDown() }
        sleep(1)
        for swipe in 0...9 {
            print("MOTION-END|\(swipe) swipes: exists \(last.exists), hittable \(last.exists && last.isHittable), frame \(last.exists ? last.frame : .zero)")
            if last.exists && last.isHittable { break }
            app.swipeUp()
        }
        shot("insights_end")
        back("closeInsights")
        tap(app.tabBars.buttons["Tools"].firstMatch, "openTools")
        if tap(app.buttons["tools.warranties"].firstMatch, "openTile", scroll: true) { back("closeTile") }
        if tap(app.buttons["tools.challenges"].firstMatch, "openChallenges", scroll: true) { back("closeChallenges") }
        tap(app.tabBars.buttons["Ledger"].firstMatch, "openLedger")
        let strip = app.descendants(matching: .any)["ledger.days"].firstMatch
        if strip.waitForExistence(timeout: 4) {
            mark("ledgerDay")
            strip.coordinate(withNormalizedOffset: CGVector(dx: 0.42, dy: 0.4)).tap(); sleep(2)
            shot("ledger_day")
        } else { print("MOTIONMISS|ledgerDay") }
        app.swipeUp(velocity: .slow); sleep(1); shot("ledger_scrolled")
        tap(app.tabBars.buttons["Accounts"].firstMatch, "openAccounts")
        tap(app.tabBars.buttons["Friends"].firstMatch, "openFriends")
        // Settling with Amy, start to finish.
        if tap(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Amy")).firstMatch, "openFriend"),
           tap(app.buttons["Settle"].firstMatch, "openSettle") {
            tap(app.buttons["settle.item"].firstMatch, "settleUntick")
            tap(app.buttons["settle.item"].firstMatch, "settleTick")
            shot("settle_page")
            tap(app.buttons["settle.confirm"].firstMatch, "settleConfirm", wait: 3)
        }
    }
    /// 1.95.0's motion: the opening's moon flies to its place, a tap and a pull on the moon, the star from Save to the
    /// total, the bank cards coming in.
    func testNewLook() {
        continueAfterFailure = true
        // Three times slower than for a person: a runner draws few frames a second. The app marks each motion itself.
        app.launchArguments = ["-appLanguage", "en", "-completedUsageGuide", "YES", "-openingAnimationEnabled", "YES", "-automaticSystemAlertsBuild65", "YES", "-previewSlow", "3",
                               "-automationNotifications", "NO", "-feedbackSounds", "NO", "-festivalThemes", "NO", "-previewSeed", "YES", "-expense-draft-v1.new", "none"]
        app.terminate(); app.launch(); sleep(7)
        // The question about notifications first, so it doesn't cover the opening.
        let question = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if question.waitForExistence(timeout: 3) { question.buttons.element(boundBy: 0).tap(); sleep(1) }
        app.terminate(); sleep(3)
        app.launch()
        _ = app.tabBars.buttons["Overview"].waitForExistence(timeout: 25)
        sleep(6); shot("new_opening")
        let moon = app.descendants(matching: .any)["overview.moon"].firstMatch
        if moon.waitForExistence(timeout: 4) { moon.tap(); sleep(1); shot("new_moon_tapped"); sleep(5) } else { print("MOTIONMISS|moon") }
        func enter(_ amount: String, _ name: String) {
            let field = app.textFields["transaction.amount"].firstMatch
            guard field.waitForExistence(timeout: 6) else { print("MOTIONMISS|form " + name); return }
            if !app.keyboards.firstMatch.exists { field.tap() }
            field.typeText(amount)
            let save = app.buttons["transaction.keyboardSave"].firstMatch
            guard save.waitForExistence(timeout: 6) else { print("MOTIONMISS|save " + name); return }
            save.tap(); sleep(8); shot(name)
        }
        app.buttons["overview.manualEntry"].firstMatch.tap(); sleep(2)
        enter("88", "savingStar")
        app.tabBars.buttons["Accounts"].firstMatch.tap(); sleep(6); shot("new_cards")
        app.tabBars.buttons["Ledger"].firstMatch.tap(); sleep(4); shot("new_ledger")
        let plus = app.navigationBars.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", "Add")).firstMatch
        if plus.exists { plus.tap(); sleep(2); enter("7.30", "savingLedger") } else { print("MOTIONMISS|ledger plus") }
        // Back on the Overview after a save on the Ledger: the page is at its total, and the star finds it.
        app.tabBars.buttons["Overview"].firstMatch.tap(); sleep(3); shot("backOnOverview")
        app.buttons["overview.manualEntry"].firstMatch.tap(); sleep(2)
        enter("5", "savingAgain")
        // With the total scrolled away there is nothing to fly to: the page shows the new entry's row instead.
        app.swipeUp(); sleep(2)
        app.buttons["overview.manualEntry"].firstMatch.tap(); sleep(2)
        enter("3", "savingScrolled")
        app.swipeDown(); sleep(2)
        let door = app.buttons["overview.whereItWent"].firstMatch
        if door.waitForExistence(timeout: 4) { door.tap(); sleep(6); shot("new_ring") } else { print("MOTIONMISS|insights") }
        // A full month: its days stand up like a wave, six cards come in one after another, the faces and tools land.
        app.terminate()
        app.launchArguments = ["-appLanguage", "en", "-completedUsageGuide", "YES", "-openingAnimationEnabled", "NO", "-automaticSystemAlertsBuild65", "YES", "-previewSlow", "3",
                               "-automationNotifications", "NO", "-feedbackSounds", "NO", "-festivalThemes", "NO", "-expense-draft-v1.new", "none", "-screenshotSample", "YES"]
        app.launch()
        _ = app.tabBars.buttons["Overview"].waitForExistence(timeout: 25); sleep(5)
        app.tabBars.buttons["Ledger"].firstMatch.tap(); sleep(7); shot("full_ledger")
        app.tabBars.buttons["Accounts"].firstMatch.tap(); sleep(8); shot("full_accounts")
        mark("newFaces"); app.tabBars.buttons["Friends"].firstMatch.tap(); sleep(4); shot("full_friends")
        mark("newTools"); app.tabBars.buttons["Tools"].firstMatch.tap(); sleep(4); shot("full_tools")
    }
    /// Nine accounts: does every card come in alike, Wise's too, on the first screen and further down?
    func testCards() {
        continueAfterFailure = true
        for place in ["low", "high"] {
            app.terminate()
            app.launchArguments = ["-appLanguage", "en", "-completedUsageGuide", "YES", "-openingAnimationEnabled", "NO", "-automaticSystemAlertsBuild65", "YES", "-previewStill", "YES",
                                   "-automationNotifications", "NO", "-feedbackSounds", "NO", "-festivalThemes", "NO", "-expense-draft-v1.new", "none", "-screenshotSample", "YES",
                                   "-previewTab", "0", "-previewWise", place]
            app.launch()
            _ = app.tabBars.buttons["Overview"].waitForExistence(timeout: 25); sleep(4)
            let question = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
            if question.exists { question.buttons.element(boundBy: 0).tap(); sleep(1) }
            mark("cards_" + place + "_open"); app.tabBars.buttons["Accounts"].firstMatch.tap(); sleep(4); shot("cards_" + place)
            mark("cards_" + place + "_scroll"); app.swipeUp(velocity: .slow); sleep(3); shot("cards_" + place + "_scrolled")
            mark("cards_" + place + "_up"); app.swipeDown(velocity: .slow); sleep(2)
            // Away and back: nothing plays a second time.
            app.tabBars.buttons["Ledger"].firstMatch.tap(); sleep(1)
            mark("cards_" + place + "_again"); app.tabBars.buttons["Accounts"].firstMatch.tap(); sleep(2); shot("cards_" + place + "_again")
        }
    }
    /// The bank cards coming in, three times slower, Wise third: for the page that shows it.
    func testCardsSlow() {
        continueAfterFailure = true
        app.launchArguments = ["-appLanguage", "en", "-completedUsageGuide", "YES", "-openingAnimationEnabled", "NO", "-automaticSystemAlertsBuild65", "YES", "-previewStill", "YES", "-previewSlow", "3",
                               "-automationNotifications", "NO", "-festivalThemes", "NO", "-expense-draft-v1.new", "none", "-screenshotSample", "YES", "-previewTab", "0", "-previewWise", "high"]
        app.terminate(); app.launch()
        _ = app.tabBars.buttons["Overview"].waitForExistence(timeout: 25); sleep(4)
        let question = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if question.exists { question.buttons.element(boundBy: 0).tap(); sleep(1) }
        app.tabBars.buttons["Accounts"].firstMatch.tap(); sleep(8); shot("slow_cards")
    }
    /// 1.98.0: what is heard and felt, and when. The app writes each down itself (MOTIONCARD), at its own speed.
    func testHear() {
        continueAfterFailure = true
        let common = ["-appLanguage", "en", "-completedUsageGuide", "YES", "-automaticSystemAlertsBuild65", "YES", "-automationNotifications", "NO", "-festivalThemes", "NO",
                      "-expense-draft-v1.new", "none", "-openingAnimationEnabled", "YES"]
        app.launchArguments = common + ["-previewSeed", "YES"]
        app.terminate(); app.launch(); sleep(7)
        let question = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if question.waitForExistence(timeout: 3) { question.buttons.element(boundBy: 0).tap(); sleep(1) }
        app.terminate(); app.launchArguments = common; sleep(2)
        func step(_ name: String) { print(String(format: "MOTIONCARD|STEP %@||%.3f", name, Date().timeIntervalSince1970)) }
        step("opening"); app.launch()
        _ = app.tabBars.buttons["Overview"].waitForExistence(timeout: 25); sleep(4)
        for (amount, name) in [("8.90", "hearSmall"), ("88", "hearMiddle"), ("1200", "hearLarge")] {
            app.buttons["overview.manualEntry"].firstMatch.tap(); sleep(2)
            let field = app.textFields["transaction.amount"].firstMatch
            guard field.waitForExistence(timeout: 6) else { print("MOTIONMISS|form " + name); continue }
            if !app.keyboards.firstMatch.exists { field.tap() }
            field.typeText(amount)
            let save = app.buttons["transaction.keyboardSave"].firstMatch
            guard save.waitForExistence(timeout: 6) else { print("MOTIONMISS|save " + name); continue }
            step("save " + amount); save.tap(); sleep(4); shot(name)
        }
        let moon = app.descendants(matching: .any)["overview.moon"].firstMatch
        if moon.waitForExistence(timeout: 4) { step("moon"); moon.tap(); sleep(3) } else { print("MOTIONMISS|moon") }
        step("cards"); app.tabBars.buttons["Accounts"].firstMatch.tap(); sleep(3)
        app.tabBars.buttons["Ledger"].firstMatch.tap(); sleep(3)
        let strip = app.descendants(matching: .any)["ledger.days"].firstMatch
        if strip.waitForExistence(timeout: 4) {
            step("slide")
            strip.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.5)).press(forDuration: 0.2, thenDragTo: strip.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)))
            sleep(2); shot("hear_slide")
            strip.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap(); sleep(1); strip.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap(); sleep(1)
        } else { print("MOTIONMISS|strip") }
        app.tabBars.buttons["Overview"].firstMatch.tap(); sleep(2)
        if tap(app.buttons["overview.settings"].firstMatch, "hearSettings") {
            let looks = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Appearance")).firstMatch
            if tap(looks, "hearLooks", scroll: true) {
                find(app.buttons["Goal reached"].firstMatch); shot("hear_page")
                for name in ["Small", "Large", "Money in", "Goal reached"] {
                    let button = app.buttons[name].firstMatch
                    guard button.exists, button.isHittable else { print("MOTIONMISS|" + name); continue }
                    step("sample " + name); button.tap(); sleep(2)
                }
                shot("hear_tapped")
            }
        }
    }
    /// 1.99.0: the moon wakes up, the day's question, the day's star and its card, the path, a day filled in, seven days in a row.
    func testStars() {
        continueAfterFailure = true
        let common = ["-appLanguage", "en", "-completedUsageGuide", "YES", "-automaticSystemAlertsBuild65", "YES", "-automationNotifications", "NO", "-festivalThemes", "NO",
                      "-expense-draft-v1.new", "none", "-feedbackSounds", "NO", "-moon.greeted.v1", "YES"]
        func start(_ more: [String], wait: UInt32) { app.terminate(); app.launchArguments = common + more; app.launch(); _ = app.tabBars.buttons["Overview"].waitForExistence(timeout: 25); sleep(wait) }
        func pay(_ amount: String, _ name: String) {
            app.buttons["overview.manualEntry"].firstMatch.tap(); sleep(2)
            let field = app.textFields["transaction.amount"].firstMatch
            guard field.waitForExistence(timeout: 6) else { print("MOTIONMISS|form " + name); return }
            if !app.keyboards.firstMatch.exists { field.tap() }
            field.typeText(amount)
            let save = app.buttons["transaction.keyboardSave"].firstMatch
            guard save.waitForExistence(timeout: 6) else { print("MOTIONMISS|save " + name); return }
            save.tap()
        }
        start(["-openingAnimationEnabled", "NO", "-previewSeed", "YES", "-previewRun", "12"], wait: 6)
        let question = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if question.waitForExistence(timeout: 3) { question.buttons.element(boundBy: 0).tap(); sleep(1) }
        // The opening, asleep first.
        start(["-openingAnimationEnabled", "YES", "-previewStill", "YES"], wait: 5); shot("stars_question")
        let moon = app.descendants(matching: .any)["overview.moon"].firstMatch
        if moon.waitForExistence(timeout: 4) { moon.tap(); usleep(900_000); shot("stars_bubble"); sleep(4) } else { print("MOTIONMISS|moon") }
        if tap(app.buttons["overview.today.nothing"].firstMatch, "nothingToday", wait: 1) { usleep(800_000); shot("stars_card"); sleep(6); shot("stars_landed") }
        if tap(app.buttons["overview.stars"].firstMatch, "openPath", wait: 5) {
            app.swipeDown(velocity: .slow); sleep(1); app.swipeDown(velocity: .slow); sleep(1); shot("path_up")
            let calendar = Calendar(identifier: .gregorian)
            let gap: Int = calendar.component(.day, from: Date().addingTimeInterval(-13 * 86_400))
            if tap(app.buttons["stars.day." + String(gap)].firstMatch, "pathMissing", wait: 1) {
                tap(app.buttons["stars.card.nothing"].firstMatch, "pathNothing", wait: 5)
            }
            if tap(app.navigationBars.buttons["overview.stars"].firstMatch, "openMoments", wait: 3) { app.swipeDown(velocity: .fast); sleep(2) }
            back("closePath")
        }
        // Seven days in a row, with an entry.
        start(["-openingAnimationEnabled", "NO", "-previewSeed", "YES", "-previewRun", "6", "-previewStill", "YES"], wait: 7)
        pay("18", "seven"); sleep(7); shot("stars_seven")
        if app.buttons["stars.milestone.continue"].firstMatch.waitForExistence(timeout: 5) { app.buttons["stars.milestone.continue"].firstMatch.tap(); sleep(3); shot("stars_seven_after") } else { print("MOTIONMISS|milestone") }
        // An ordinary day with an entry: the star to the total, then its card.
        start(["-openingAnimationEnabled", "NO", "-previewSeed", "YES", "-previewRun", "3", "-previewStill", "YES"], wait: 7)
        pay("24.80", "ordinary"); sleep(9); shot("stars_ordinary_after")
    }
    // BEGIN story
    /// The year's story in someone's hand: opened from its card, tapped on and back, held, swiped, pulled down a little and
    /// all the way, its picture shared, its card sent away.
    private func openStory(_ extra: [String] = []) -> Bool {
        continueAfterFailure = true
        app.terminate()
        app.launchArguments = ["-appLanguage", "en", "-completedUsageGuide", "YES", "-openingAnimationEnabled", "NO", "-automaticSystemAlertsBuild65", "YES",
                               "-automationNotifications", "NO", "-feedbackSounds", "NO", "-festivalThemes", "NO", "-screenshotSample", "YES", "-previewYear", "1",
                               "-moon.greeted.v1", "YES", "-previewStill", "YES", "-expense-draft-v1.new", "none", "-yearStory.closed.v1", ""] + extra
        app.launch()
        _ = app.tabBars.buttons["Overview"].waitForExistence(timeout: 25)
        sleep(4)
        let question = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if question.waitForExistence(timeout: 2) { question.buttons.element(boundBy: 0).tap(); sleep(1) }
        shot("story_card")
        return tap(app.buttons["overview.story"].firstMatch, "storyOpen", wait: 3)
    }
    private func words() -> String {
        let said = app.descendants(matching: .any)["year.story.words"].firstMatch
        return said.exists ? said.label : "none"
    }
    private func at(_ x: Double, _ y: Double) -> XCUICoordinate { app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y)) }
    func testStory() {
        guard openStory() else { return }
        print("MOTION-STORY|opened: " + words())
        mark("storyNext"); at(0.8, 0.5).tap(); sleep(2); shot("story_next"); print("MOTION-STORY|tapped right: " + words())
        mark("storyBack"); at(0.1, 0.5).tap(); sleep(2); shot("story_back"); print("MOTION-STORY|tapped left: " + words())
        // Held longer than the opening lasts: it is still the opening afterwards.
        at(0.5, 0.4).press(forDuration: 8); print("MOTION-STORY|held 8 s: " + words()); shot("story_held")
        sleep(7); print("MOTION-STORY|let go, 7 s later: " + words())
        mark("storySwipe"); at(0.8, 0.4).press(forDuration: 0.02, thenDragTo: at(0.2, 0.4)); sleep(1); print("MOTION-STORY|swiped on: " + words())
        mark("storySwipeBack"); at(0.2, 0.4).press(forDuration: 0.02, thenDragTo: at(0.8, 0.4)); sleep(1); print("MOTION-STORY|swiped back: " + words())
        mark("storyPull"); at(0.5, 0.3).press(forDuration: 0.05, thenDragTo: at(0.5, 0.38), withVelocity: .slow, thenHoldForDuration: 0.6); sleep(1)
        print("MOTION-STORY|pulled a little, still open: \(app.buttons["year.story.close"].firstMatch.exists)"); shot("story_pulled")
        mark("storyClose"); at(0.5, 0.25).press(forDuration: 0.05, thenDragTo: at(0.5, 0.6), withVelocity: .default, thenHoldForDuration: 0.05); sleep(3)
        print("MOTION-STORY|pulled down, closed: \(!app.buttons["year.story.close"].firstMatch.exists)"); shot("story_closed")
        // Again, on to the end by hand, and its picture.
        guard tap(app.buttons["overview.story"].firstMatch, "storyAgain", wait: 1) else { return }
        for number in 1...8 { at(0.8, 0.5).tap(); usleep(700_000); print("MOTION-STORY|scene \(number + 1): " + words()) }
        sleep(3); shot("story_end")
        if tap(app.buttons["year.story.share"].firstMatch, "storyShare", wait: 5) {
            let save = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] 'Save Image'")).firstMatch
            print("MOTION-STORY|save image offered: \(save.exists)")
            if save.exists, save.isHittable { save.tap(); sleep(4); shot("story_saved"); print("MOTION-STORY|after saving, still running: \(app.state == .runningForeground)") }
            let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
            if ask.exists { print("MOTION-STORY|asked: " + ask.label); shot("story_asked"); ask.buttons.element(boundBy: ask.buttons.count - 1).tap(); sleep(2) }
            if app.buttons["header.closeButton"].firstMatch.exists { app.buttons["header.closeButton"].firstMatch.tap(); sleep(2) }
            else if !app.buttons["year.story.done"].firstMatch.isHittable { at(0.5, 0.12).tap(); sleep(2) }
        }
        tap(app.buttons["year.story.done"].firstMatch, "storyDone", wait: 3)
        // The card's cross.
        tap(app.buttons["overview.story.close"].firstMatch, "storyCardClose", wait: 2)
        print("MOTION-STORY|card gone: \(!app.buttons["overview.story"].firstMatch.exists)")
    }
    /// The moon beside the amount that is typed: it comes up with the form, follows the digits, says what the amount means
    /// when it is tapped, looks at what is picked, worries when the month hasn't got that much, and lends its star to the
    /// entry that is saved. Then the other kinds of entry, where it should simply be there.
    func testCompany() {
        continueAfterFailure = true
        app.terminate(); sleep(1)
        app.launchArguments = ["-appLanguage", "en", "-completedUsageGuide", "YES", "-openingAnimationEnabled", "NO", "-automaticSystemAlertsBuild65", "YES",
                               "-automationNotifications", "NO", "-feedbackSounds", "NO", "-festivalThemes", "NO", "-moon.greeted.v1", "YES", "-yearStory.offered.v1", "2026+",
                               "-expense-draft-v1.new", "none", "-screenshotSample", "NO", "-previewSeed", "YES", "-previewRun", "14"]
        app.launch()
        _ = app.tabBars.buttons["Overview"].waitForExistence(timeout: 25); sleep(5)
        let question = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if question.waitForExistence(timeout: 3) { question.buttons.element(boundBy: 0).tap(); sleep(1) }
        let amount = app.textFields["transaction.amount"].firstMatch
        func ask(_ name: String) {
            guard amount.exists else { return }
            mark(name)
            app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: app.frame.width - 68, dy: amount.frame.midY - 22)).tap()
            usleep(900_000); shot(name); sleep(4)
        }
        func type(_ figure: String) {
            if !app.keyboards.firstMatch.exists { amount.tap(); sleep(1) }
            amount.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 7) + figure); sleep(1)
        }
        guard tap(app.buttons["overview.manualEntry"].firstMatch, "companyOpen", wait: 3) else { return }
        if question.exists { question.buttons.element(boundBy: 0).tap(); sleep(1) }
        if !app.keyboards.firstMatch.exists { amount.tap(); sleep(1) }
        ask("companyEmpty")
        mark("companyType"); for digit in ["1", "2", ".", "5"] { amount.typeText(digit); usleep(250_000) }
        sleep(1); shot("company_typed"); sleep(1)
        ask("companyFits")
        tap(app.buttons.matching(identifier: "transaction.category.tile").matching(NSPredicate(format: "label == %@", "Shopping")).firstMatch, "companyPick", wait: 2)
        type("300"); ask("companyDay")
        type("900"); shot("company_worried"); ask("companyMonth")
        type(""); tap(app.navigationBars["New entry"].buttons["Save"].firstMatch, "companyMissing", wait: 3)
        type("12.50"); tap(app.buttons["transaction.keyboardSave"].firstMatch, "companySave", wait: 5)
        guard tap(app.buttons["overview.manualEntry"].firstMatch, "companyAgain", wait: 3) else { return }
        if !app.keyboards.firstMatch.exists { amount.tap(); sleep(1) }
        amount.typeText("45")
        for (names, name) in [(["Income"], "companyIncome"), (["Transfer or top-up"], "companyTransfer"), (["Lend money"], "companyLoan")] {
            chooseType(names, name); sleep(1); shot("company_" + name)
        }
    }
    /// An entry saved with the moon beside its amount: the star it lets go flies to the total. Once slowly, once as it is.
    func testSaveStar() {
        continueAfterFailure = true
        for (round, slow) in ["4", "1"].enumerated() {
            app.terminate(); sleep(1)
            app.launchArguments = ["-appLanguage", "en", "-completedUsageGuide", "YES", "-openingAnimationEnabled", "NO", "-automaticSystemAlertsBuild65", "YES",
                                   "-automationNotifications", "NO", "-feedbackSounds", "NO", "-festivalThemes", "NO", "-moon.greeted.v1", "YES", "-yearStory.offered.v1", "2026+", "-previewStill", "YES",
                                   "-expense-draft-v1.new", "none", "-screenshotSample", "NO", "-previewSeed", "YES", "-previewRun", "14", "-previewSlow", slow]
            app.launch()
            _ = app.tabBars.buttons["Overview"].waitForExistence(timeout: 25); sleep(5)
            let question = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
            if question.waitForExistence(timeout: 3) { question.buttons.element(boundBy: 0).tap(); sleep(1) }
            guard tap(app.buttons["overview.manualEntry"].firstMatch, "starOpen\(round)", wait: 3) else { return }
            let amount = app.textFields["transaction.amount"].firstMatch
            if !app.keyboards.firstMatch.exists { amount.tap(); sleep(1) }
            amount.typeText("12.50"); sleep(1)
            tap(app.buttons["transaction.keyboardSave"].firstMatch, "starSave\(round)", wait: 8)
        }
    }
    /// A goal's jar: its page opens, a finger taps it, money goes in and comes out, the goal is reached, and the phone leans.
    func testJar() {
        continueAfterFailure = true
        func start(_ more: [String]) {
            app.terminate(); sleep(1)
            app.launchArguments = ["-appLanguage", "en", "-completedUsageGuide", "YES", "-openingAnimationEnabled", "NO", "-automaticSystemAlertsBuild65", "YES", "-automationNotifications", "NO",
                                   "-feedbackSounds", "NO", "-festivalThemes", "NO", "-moon.greeted.v1", "YES", "-yearStory.offered.v1", "2026+"] + more
            app.launch(); sleep(6)
            let question = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
            if question.waitForExistence(timeout: 2) { question.buttons.element(boundBy: 0).tap(); sleep(1) }
        }
        start(["-screenshotSample", "NO", "-previewSeed", "YES", "-previewPlans", "YES", "-previewScreen", "savings"])
        shot("jars")
        guard tap(app.buttons["savings.open"].firstMatch, "jarOpen", wait: 4) else { return }
        mark("jarTap"); app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.34)).tap(); sleep(4)
        func money(_ button: String, _ figure: String, _ name: String, wait: UInt32 = 5) {
            guard tap(app.buttons[button].firstMatch, name + "Ask", wait: 1) else { return }
            app.alerts.textFields.firstMatch.typeText(figure); sleep(1)
            tap(app.alerts.buttons["Confirm"].firstMatch, name, wait: wait)
        }
        money("Add savings", "150", "jarAdd")
        money("Withdraw", "100", "jarTake")
        money("Add savings", "370", "jarFull", wait: 9)
        start(["-screenshotSample", "YES", "-previewScreen", "goal", "-previewGoals", "62", "-previewLean", "YES"]); sleep(8)
        shot("jar_after_shaking")
    }
    /// The icon on the real Home Screen by day and by night, on a notification, on the Lock Screen, and changed in Settings.
    func testIcon() {
        continueAfterFailure = true
        let board = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        func start(_ more: [String]) {
            app.terminate(); sleep(1)
            app.launchArguments = ["-appLanguage", "en", "-completedUsageGuide", "YES", "-openingAnimationEnabled", "NO", "-automaticSystemAlertsBuild65", "YES", "-automationNotifications", "NO",
                                   "-screenshotSample", "YES", "-feedbackSounds", "NO", "-festivalThemes", "NO", "-moon.greeted.v1", "YES", "-yearStory.offered.v1", "2026+", "-previewStill", "YES"] + more
            app.launch()
        }
        func home(_ name: String) {
            XCUIDevice.shared.press(.home); sleep(2)
            let icon = board.icons.matching(NSPredicate(format: "label CONTAINS '月记' OR label CONTAINS 'YueJi'")).firstMatch
            for _ in 0..<4 where !(icon.exists && icon.isHittable) { board.swipeLeft(); sleep(1) }
            print("MOTION-ICON|\(name): on the Home Screen \(icon.exists && icon.isHittable) at \(icon.frame)"); shot(name)
        }
        func notice(_ name: String) {
            start(["-previewBanner", "14"]); let began = Date()
            let ask = board.alerts.firstMatch
            if ask.waitForExistence(timeout: 5) { let allow = ask.buttons["Allow"]; (allow.exists ? allow : ask.buttons.element(boundBy: 1)).tap(); sleep(1) }
            home(name + "_home")
            let banner = board.otherElements["NotificationShortLookView"].firstMatch
            print("MOTION-ICON|\(name): banner \(banner.waitForExistence(timeout: 20)) after \(Date().timeIntervalSince(began))"); usleep(700_000); shot(name + "_banner")
            // The second one arrives while the phone is locked.
            let lock = NSSelectorFromString("pressLockButton")
            if XCUIDevice.shared.responds(to: lock) {
                sleep(5); XCUIDevice.shared.perform(lock)
                sleep(UInt32(max(2, 33 - Date().timeIntervalSince(began)))); shot(name + "_lock")
                XCUIDevice.shared.press(.home); sleep(2); board.swipeUp(); sleep(1)
            } else { print("MOTION-ICON|no lock button") }
        }
        XCUIDevice.shared.appearance = .light
        notice("icon_light")
        XCUIDevice.shared.appearance = .dark; sleep(2)
        notice("icon_dark")
        XCUIDevice.shared.appearance = .light; sleep(1)
        start(["-previewScreen", "looks"]); sleep(6); shot("icon_page")
        for name in ["hello", "night", "classic", "moon"] {
            let choice = app.buttons["settings.appIcon." + name].firstMatch
            guard choice.waitForExistence(timeout: 5) else { print("MOTIONMISS|icon " + name); shot("miss_icon"); return }
            mark("iconPick_" + name); choice.tap(); sleep(3); shot("icon_said_" + name)
            let said = board.alerts.firstMatch
            print("MOTION-ICON|\(name): the system says so \(said.exists) \(said.exists ? said.label : "")")
            if said.exists { said.buttons.firstMatch.tap(); sleep(1) } else if app.alerts.firstMatch.exists { print("MOTION-ICON|app alert " + app.alerts.firstMatch.label); app.alerts.buttons.firstMatch.tap() }
            home("icon_home_" + name)
            app.activate(); sleep(2)
            print("MOTION-ICON|\(name): chosen \(choice.isSelected)")
        }
    }
    /// What holding the app's icon offers: a new entry and the first three shortcuts of one's own, each opening its page.
    func testIconHold() {
        continueAfterFailure = true
        let board = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        func start(_ own: String, _ language: String) {
            app.terminate()
            app.launchArguments = ["-appLanguage", language, "-completedUsageGuide", "YES", "-openingAnimationEnabled", "NO", "-automaticSystemAlertsBuild65", "YES", "-automationNotifications", "NO",
                                   "-feedbackSounds", "NO", "-festivalThemes", "NO", "-moon.greeted.v1", "YES", "-yearStory.offered.v1", "2026+", "-previewStill", "YES",
                                   "-screenshotSample", "NO", "-previewSeed", "YES", "-previewRun", "6", "-home.shortcuts.v1", own]
            app.launch(); sleep(8)
            let question = board.alerts.firstMatch
            if question.waitForExistence(timeout: 2) { question.buttons.element(boundBy: 0).tap(); sleep(1) }
        }
        func hold(_ name: String, _ words: String) {
            XCUIDevice.shared.press(.home); sleep(2)
            let icon = board.icons.matching(NSPredicate(format: "label CONTAINS '月记' OR label CONTAINS 'YueJi'")).firstMatch
            for _ in 0..<4 where !(icon.exists && icon.isHittable) { board.swipeLeft(); sleep(1) }
            guard icon.exists && icon.isHittable else { print("MOTIONMISS|icon for " + name); shot("hold_" + name + "_none"); return }
            icon.press(forDuration: 1.6); sleep(2); shot("hold_" + name + "_menu")
            let offered = board.buttons.allElementsBoundByIndex.suffix(14).map(\.label).filter { !$0.isEmpty }
            print("MOTION-HOLD|\(name): " + offered.joined(separator: "; "))
            let choice = board.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", words)).firstMatch
            guard choice.waitForExistence(timeout: 4) else { print("MOTIONMISS|" + words); XCUIDevice.shared.press(.home); return }
            choice.tap(); sleep(5); shot("hold_" + name + "_opened")
            print("MOTION-HOLD|\(name) opened: " + app.navigationBars.allElementsBoundByIndex.map(\.identifier).joined(separator: "; "))
            let close = app.buttons["Done"].firstMatch
            if close.exists { close.tap(); sleep(1) }
        }
        start("", "en"); hold("usual", "Income")
        start("parking,fuel,recurring", "en"); hold("parking", "Parking"); hold("fuel", "BUDI95"); hold("bills", "Bills")
        start("health,prices,automation", "zh"); hold("zh", "自动记账")
    }
    /// The icon in every way the Home Screen can show it: as it is, dark, see-through and in one colour.
    func testIconLooks() {
        continueAfterFailure = true
        let board = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        func labels(_ query: XCUIElementQuery) -> String { query.allElementsBoundByIndex.prefix(40).map(\.label).joined(separator: " / ") }
        XCUIDevice.shared.appearance = .light
        XCUIDevice.shared.press(.home); sleep(2)
        let icon = board.icons.matching(NSPredicate(format: "label CONTAINS '月记' OR label CONTAINS 'YueJi'")).firstMatch
        for _ in 0..<4 where !(icon.exists && icon.isHittable) { board.swipeLeft(); sleep(1) }
        print("MOTION-LOOKS|icon \(icon.exists) at \(icon.frame)"); shot("look_first")
        board.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.62)).press(forDuration: 2.4); sleep(2)
        let edit = board.buttons["Edit"].firstMatch
        guard edit.waitForExistence(timeout: 5) else { print("MOTIONMISS|edit among " + labels(board.buttons)); return }
        edit.tap(); sleep(2); shot("look_menu")
        let customize = board.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Customi'")).firstMatch
        guard customize.waitForExistence(timeout: 5) else { print("MOTIONMISS|customize among " + labels(board.buttons)); return }
        customize.tap(); sleep(3); shot("look_custom")
        print("MOTION-LOOKS|buttons " + labels(board.buttons) + " || " + labels(board.staticTexts))
        for name in ["Default", "Dark", "Clear", "Tinted"] {
            let choice = board.descendants(matching: .any).matching(NSPredicate(format: "label == %@", name)).allElementsBoundByIndex.last
            guard let choice, choice.isHittable else { print("MOTIONMISS|look " + name); continue }
            choice.tap(); sleep(3); shot("look_" + name.lowercased())
            for part in ["Light", "Dark"] where name == "Clear" || name == "Tinted" {
                let shade = board.buttons.matching(NSPredicate(format: "label == %@", part)).allElementsBoundByIndex.first
                if let shade, shade.isHittable, name == "Clear" { shade.tap(); sleep(2); shot("look_" + name.lowercased() + "_" + part.lowercased()) }
            }
            print("MOTION-LOOKS|\(name): " + labels(board.buttons))
        }
        XCUIDevice.shared.press(.home); sleep(3); shot("look_after")
    }
    /// Several changes of the icon one after another, then again after a new start. The app writes down each answer.
    func testIconAgain() {
        continueAfterFailure = true
        let board = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        func start() {
            app.terminate(); sleep(1)
            app.launchArguments = ["-appLanguage", "en", "-completedUsageGuide", "YES", "-openingAnimationEnabled", "NO", "-automaticSystemAlertsBuild65", "YES", "-automationNotifications", "NO",
                                   "-screenshotSample", "YES", "-feedbackSounds", "NO", "-festivalThemes", "NO", "-moon.greeted.v1", "YES", "-yearStory.offered.v1", "2026+", "-previewStill", "YES", "-previewScreen", "looks"]
            app.launch(); sleep(6)
        }
        func pick(_ name: String, _ step: String) {
            let choice = app.buttons["settings.appIcon." + name].firstMatch
            guard choice.waitForExistence(timeout: 6) else { print("MOTIONMISS|icon " + name); shot("again_miss"); return }
            choice.tap(); sleep(2); shot("again_" + step + "_a"); sleep(6); shot("again_" + step + "_b")
            for (place, called) in [(app, "app"), (board, "system")] {
                let said = place.alerts.firstMatch
                guard said.exists else { continue }
                print("MOTION-ICON|\(step): the \(called) says \(said.label) | " + said.staticTexts.allElementsBoundByIndex.map(\.label).joined(separator: " / "))
                said.buttons.firstMatch.tap(); sleep(1)
            }
            print("MOTION-ICON|\(step): chosen \(choice.isSelected)")
        }
        start(); pick("hello", "1_hello"); pick("night", "2_night")
        start(); pick("night", "3_night"); pick("moon", "4_moon")
        XCUIDevice.shared.press(.home); sleep(2); shot("again_home")
        start(); pick("classic", "5_classic")
    }
    /// Money moved from one card to another on the Accounts tab: the star that carries it, to a near card and to a far one.
    func testCardStar() {
        continueAfterFailure = true
        let question = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        app.launchArguments = ["-appLanguage", "en", "-completedUsageGuide", "YES", "-openingAnimationEnabled", "NO", "-automaticSystemAlertsBuild65", "YES", "-automationNotifications", "NO",
                               "-feedbackSounds", "NO", "-festivalThemes", "NO", "-moon.greeted.v1", "YES", "-yearStory.offered.v1", "2026+", "-previewStill", "YES", "-expense-draft-v1.new", "none",
                               "-screenshotSample", "NO", "-previewSeed", "YES", "-previewCards", "YES", "-previewTab", "5"]
        app.terminate(); app.launch(); sleep(7)
        if question.waitForExistence(timeout: 3) { question.buttons.element(boundBy: 0).tap(); sleep(1) }
        shot("cards_before")
        func move(_ amount: String, to: String, _ name: String) {
            guard tap(app.buttons["bankAccount.transfer"].firstMatch, name + "Form", wait: 3) else { return }
            let field = app.textFields["transfer.amount"].firstMatch
            guard field.waitForExistence(timeout: 6) else { print("MOTIONMISS|amount " + name); return }
            if !app.keyboards.firstMatch.exists { field.tap(); sleep(1) }
            field.typeText(amount); sleep(1)
            let there = app.buttons["transfer.to"].firstMatch
            if there.exists, !(there.value as? String ?? "").hasPrefix(to) {
                there.tap(); sleep(1)
                let choice = app.buttons[to].firstMatch
                if choice.waitForExistence(timeout: 4) { choice.tap(); sleep(1) } else { print("MOTIONMISS|\(to)") }
            }
            shot(name + "_filled")
            print("MOTION-CARDS|\(name): from \(app.buttons["transfer.from"].firstMatch.value ?? "") to \(there.value ?? "")")
            let save = app.buttons["entry.keyboardSave"].firstMatch.exists ? app.buttons["entry.keyboardSave"].firstMatch : app.navigationBars.buttons["Save"].firstMatch
            guard save.exists else { print("MOTIONMISS|save " + name); shot("miss_save_" + name); return }
            mark(name); save.tap(); sleep(6); shot(name + "_after")
        }
        move("200", to: "TNG eWallet", "cardNear")
        move("55.50", to: "Wise", "cardFar")
    }
    /// The months' moons: the sheet from the star path is pulled up, they wax, and one of them leads to its month.
    func testMoonShelf() {
        continueAfterFailure = true
        app.launchArguments = ["-appLanguage", "en", "-completedUsageGuide", "YES", "-openingAnimationEnabled", "NO", "-automaticSystemAlertsBuild65", "YES", "-automationNotifications", "NO",
                               "-feedbackSounds", "NO", "-festivalThemes", "NO", "-moon.greeted.v1", "YES", "-yearStory.offered.v1", "2026+", "-previewStill", "YES",
                               "-screenshotSample", "NO", "-previewSeed", "YES", "-previewRun", "88", "-previewScreen", "path"]
        app.terminate(); app.launch(); sleep(8)
        let question = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if question.waitForExistence(timeout: 3) { question.buttons.element(boundBy: 0).tap(); sleep(1) }
        guard tap(app.navigationBars.buttons["overview.stars"].firstMatch, "shelfSheet", wait: 3) else { return }
        mark("shelfUp"); app.swipeUp(velocity: .slow); sleep(4); shot("shelf_up")
        app.swipeUp(velocity: .slow); sleep(2); shot("shelf_end")
        let moons = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'stars.shelf.'"))
        print("MOTION-SHELF|\(moons.count) moons: " + moons.allElementsBoundByIndex.map { $0.label + " " + ($0.value as? String ?? "") }.joined(separator: "; "))
        let november = app.buttons["stars.shelf.2026-11-01"].firstMatch
        tap(november.exists ? november : moons.firstMatch, "shelfMonth", wait: 4)
    }
    /// The Overview's shortcuts: a tile held, the page to change them, a page opened from its tile, and a tool put there from Tools.
    func testShortcuts() {
        continueAfterFailure = true
        app.terminate()
        app.launchArguments = ["-appLanguage", "en", "-completedUsageGuide", "YES", "-openingAnimationEnabled", "NO", "-automaticSystemAlertsBuild65", "YES", "-automationNotifications", "NO",
                               "-feedbackSounds", "NO", "-festivalThemes", "NO", "-moon.greeted.v1", "YES", "-yearStory.offered.v1", "2026+", "-previewStill", "YES",
                               "-screenshotSample", "NO", "-previewSeed", "YES", "-previewRun", "6"]
        app.launch(); sleep(9)
        let question = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if question.waitForExistence(timeout: 3) { question.buttons.element(boundBy: 0).tap(); sleep(1) }
        let income = app.buttons["overview.recordIncome"].firstMatch
        guard income.waitForExistence(timeout: 8) else { print("MOTIONMISS|shortcut tile"); shot("cuts_none"); return }
        income.press(forDuration: 1.2); sleep(1); shot("cuts_menu")
        let change = app.buttons["Change shortcuts"].firstMatch
        guard change.waitForExistence(timeout: 4) else { print("MOTIONMISS|change shortcuts"); return }
        change.tap(); sleep(2); shot("cuts_page")
        tap(app.buttons["shortcuts.parking"].firstMatch, "cutsParking", wait: 1); shot("cuts_parking")
        tap(app.buttons["shortcuts.fuel"].firstMatch, "cutsFuel", wait: 1); shot("cuts_fuel")
        tap(app.buttons["shortcuts.place.1"].firstMatch, "cutsRing", wait: 1)
        tap(app.buttons["shortcuts.fuel"].firstMatch, "cutsSwap", wait: 1); shot("cuts_swapped")
        tap(app.buttons["Done"].firstMatch, "cutsDone", wait: 2); shot("cuts_home")
        tap(app.buttons["overview.parking"].firstMatch, "cutsOpen", wait: 2); shot("cuts_opened")
        app.navigationBars.buttons.element(boundBy: 0).tap(); sleep(2); shot("cuts_back")
        app.tabBars.buttons["Tools"].firstMatch.tap(); sleep(3)
        let tool = app.buttons["tools.travel"].firstMatch
        guard tool.waitForExistence(timeout: 5) else { print("MOTIONMISS|travel tile"); return }
        tool.press(forDuration: 1.2); sleep(1); shot("cuts_tools")
        let four = app.buttons.allElementsBoundByIndex.map(\.label)
        print("MOTION-CUTS|menu: " + four.suffix(8).joined(separator: "; "))
        let place = app.buttons["Savings"].firstMatch
        if place.waitForExistence(timeout: 3) { place.tap(); sleep(1) } else { print("MOTIONMISS|place in menu"); app.tap() }
        app.tabBars.buttons["Overview"].firstMatch.tap(); sleep(2); shot("cuts_travel")
    }
    /// The reminder in Settings, then as a real notification, held to see its answers, and answered.
    func testReminder() {
        continueAfterFailure = true
        let board = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let common = ["-appLanguage", "en", "-completedUsageGuide", "YES", "-openingAnimationEnabled", "NO", "-automaticSystemAlertsBuild65", "YES", "-automationNotifications", "NO",
                      "-feedbackSounds", "NO", "-festivalThemes", "NO", "-moon.greeted.v1", "YES", "-yearStory.offered.v1", "2026+", "-previewStill", "YES",
                      "-screenshotSample", "NO", "-previewSeed", "YES", "-previewRun", "6"]
        app.terminate(); app.launchArguments = common + ["-previewScreen", "notify"]; app.launch(); sleep(6)
        shot("reminder_off")
        let toggle = app.switches["Daily spending reminder"].firstMatch
        if toggle.waitForExistence(timeout: 5) {
            mark("reminderOn"); toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
            let ask = board.alerts.firstMatch
            if ask.waitForExistence(timeout: 5) { let allow = ask.buttons["Allow"]; (allow.exists ? allow : ask.buttons.element(boundBy: 1)).tap() }
            sleep(4); shot("reminder_on")
            let words = app.descendants(matching: .any)["notifications.preview"].firstMatch
            print("MOTION-REMINDER|preview: " + (words.exists ? words.label : "none"))
        } else { print("MOTIONMISS|reminder switch") }
        func notice(_ name: String, _ answer: String) {
            app.terminate(); app.launchArguments = common + ["-previewReminder", "16"]; app.launch(); sleep(4)
            let ask = board.alerts.firstMatch
            if ask.waitForExistence(timeout: 2) { let allow = ask.buttons["Allow"]; (allow.exists ? allow : ask.buttons.element(boundBy: 1)).tap(); sleep(1) }
            XCUIDevice.shared.press(.home)
            let banner = board.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'NotificationShortLookView' OR label CONTAINS 'seven stars' OR label CONTAINS 'Big Dipper'")).firstMatch
            print("MOTION-REMINDER|\(name): banner \(banner.waitForExistence(timeout: 34))"); shot("reminder_" + name + "_banner")
            guard banner.exists else { print("MOTIONMISS|banner among " + board.debugDescription.prefix(1500)); return }
            banner.press(forDuration: 1.4); sleep(2); shot("reminder_" + name + "_held")
            let choice = board.buttons[answer].firstMatch
            print("MOTION-REMINDER|\(name): \(answer) offered \(choice.waitForExistence(timeout: 4))")
            guard choice.exists else { return }
            choice.tap(); sleep(4); shot("reminder_" + name + "_answered")
        }
        notice("nothing", "Nothing spent")
        // The same ledger again, without seeding it anew: the day has its star now.
        app.terminate(); app.launchArguments = Array(common.dropLast(4)); app.launch(); sleep(6); shot("reminder_star")
        notice("add", "Add it")
        sleep(3); shot("reminder_form")
        print("MOTION-REMINDER|form open \(app.textFields["transaction.amount"].firstMatch.exists)")
    }
    /// The moon offers it by itself, once: its bubble, Play, the story growing out of the moon, and no second time.
    func testOffer() {
        continueAfterFailure = true
        let common = ["-appLanguage", "en", "-completedUsageGuide", "YES", "-openingAnimationEnabled", "NO", "-automaticSystemAlertsBuild65", "YES", "-automationNotifications", "NO",
                      "-feedbackSounds", "NO", "-festivalThemes", "NO", "-expense-draft-v1.new", "none", "-moon.greeted.v1", "YES", "-previewStill", "YES"]
        func start(_ more: [String]) {
            app.terminate(); app.launchArguments = common + more; app.launch()
            _ = app.tabBars.buttons["Overview"].waitForExistence(timeout: 25)
            let question = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
            if question.waitForExistence(timeout: 2) { question.buttons.element(boundBy: 0).tap(); sleep(1) }
        }
        start(["-previewSeed", "YES", "-previewRun", "14"]); sleep(1)
        let play = app.buttons["moon.offer"].firstMatch
        print("MOTION-STORY|the moon offers it: \(play.waitForExistence(timeout: 9))"); shot("offer_bubble")
        if tap(play, "offerOpen", wait: 3) {
            print("MOTION-STORY|opened from the moon: " + words())
            mark("offerClose"); app.buttons["year.story.close"].firstMatch.tap(); sleep(3); shot("offer_closed")
            print("MOTION-STORY|closed: \(!app.buttons["year.story.close"].firstMatch.exists)")
        }
        start([])
        print("MOTION-STORY|offered again: \(app.buttons["moon.offer"].firstMatch.waitForExistence(timeout: 9))"); shot("offer_after")
        app.swipeUp(velocity: .slow); sleep(1); mark("cardWrites"); sleep(4); shot("offer_card")
    }
    /// The whole of it plays by itself, with the moon alive; and what that costs.
    func testStoryPlays() {
        guard openStory(["-previewStill", "NO"]) else { return }
        print("PROFILE-READY story"); fflush(stdout)
        sleep(56)
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); shot.name = "motion_story_played"; shot.lifetime = .keepAlways; add(shot)
    }
    // END story
    /// The moon's widget as iOS shows it: in its list of widgets, then on the Home Screen.
    func testWidget() {
        continueAfterFailure = true
        let home = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        func labels(_ query: XCUIElementQuery) -> String { query.allElementsBoundByIndex.prefix(24).map(\.label).joined(separator: " / ") }
        app.launchArguments = ["-appLanguage", "en", "-completedUsageGuide", "YES", "-automaticSystemAlertsBuild65", "YES", "-automationNotifications", "NO", "-festivalThemes", "NO",
                               "-expense-draft-v1.new", "none", "-openingAnimationEnabled", "NO", "-previewSeed", "YES", "-previewRun", "12"]
        app.terminate(); app.launch()
        _ = app.tabBars.buttons["Overview"].waitForExistence(timeout: 25); sleep(5)
        let question = home.alerts.firstMatch
        if question.waitForExistence(timeout: 3) { question.buttons.element(boundBy: 0).tap(); sleep(1) }
        XCUIDevice.shared.press(.home); sleep(3)
        home.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.62)).press(forDuration: 2.4); sleep(2); shot("widget_edit")
        let edit = home.buttons["Edit"].firstMatch
        if edit.waitForExistence(timeout: 5) { edit.tap(); sleep(2); shot("widget_menu") } else { print("MOTIONMISS|edit among " + labels(home.buttons)) }
        let add = home.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Add Widget'")).firstMatch
        guard add.waitForExistence(timeout: 6) else { print("MOTIONMISS|add among " + labels(home.buttons)); return }
        add.tap(); sleep(5); shot("widget_list")
        let name = NSPredicate(format: "label CONTAINS '月记' OR label CONTAINS 'YueJi'")
        // Not the app's icon behind the list: the last one found is the list's row.
        var row: XCUIElement? = home.cells.matching(name).allElementsBoundByIndex.last ?? home.staticTexts.matching(name).allElementsBoundByIndex.last
        if row == nil || row?.isHittable == false {
            let search = home.searchFields.firstMatch
            if search.waitForExistence(timeout: 4) { search.tap(); sleep(1); search.typeText("月记"); sleep(3); shot("widget_search") }
            row = home.cells.matching(name).allElementsBoundByIndex.last ?? home.staticTexts.matching(name).allElementsBoundByIndex.last
        }
        print("MOTIONWIDGET|cells " + labels(home.cells) + " || texts " + labels(home.staticTexts))
        guard let row, row.exists else { print("MOTIONMISS|row"); return }
        row.tap(); sleep(5); shot("widget_small")
        for page in 2...5 { home.swipeLeft(velocity: .slow); sleep(3); shot("widget_page" + String(page)); if page == 2 { break } }
        let place = home.buttons.matching(NSPredicate(format: "label CONTAINS 'Add Widget'")).allElementsBoundByIndex.last
        guard let place else { print("MOTIONMISS|place among " + labels(home.buttons)); return }
        place.tap(); sleep(4); shot("widget_placed")
        XCUIDevice.shared.press(.home); sleep(4); shot("widget_home")
        // Its answers open the app.
        let answer = home.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Nothing today'")).firstMatch
        if answer.waitForExistence(timeout: 3) { answer.tap(); sleep(6); shot("widget_answer") } else { print("MOTIONWIDGET|no answer pill, texts " + labels(home.staticTexts)) }
    }
    /// The savings jar as iOS shows it: in its list of widgets, on the Home Screen, tapped, and turned to another goal.
    /// The parking timer where people see it: in the island, opened by a long press, and on the Lock Screen.
    func testParkingCard() {
        continueAfterFailure = true
        let home = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        app.launchArguments = ["-appLanguage", "en", "-completedUsageGuide", "YES", "-automaticSystemAlertsBuild65", "YES", "-automationNotifications", "NO", "-festivalThemes", "NO",
                               "-openingAnimationEnabled", "NO", "-screenshotSample", "YES", "-previewScreen", "x_activity"]
        app.terminate(); app.launch(); sleep(40)
        shot("park_app")
        XCUIDevice.shared.press(.home); sleep(5); shot("park_island"); sleep(20); shot("park_island2")
        home.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.03)).press(forDuration: 1.3); sleep(1); shot("park_opened"); sleep(3); shot("park_opened2")
        home.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7)).tap(); sleep(2)
        let lock = NSSelectorFromString("pressLockButton")
        guard XCUIDevice.shared.responds(to: lock) else { print("MOTIONMISS|lock button"); return }
        _ = XCUIDevice.shared.perform(lock); sleep(2)
        _ = XCUIDevice.shared.perform(lock); sleep(3); shot("park_locked"); sleep(15); shot("park_locked3")
        let question = home.buttons["Allow"].firstMatch
        if question.exists { question.tap(); sleep(2); shot("park_locked2") }
    }
    /// Every page measured, from its top to its end: where each word and button stands (/tmp/layout.jsonl), a picture of it
    /// (/tmp/pages), and what Apple's own audit says about taps, cut words, contrast and names (/tmp/audit.txt). The pages come
    /// from /tmp/pages.txt, a line each: "fuel|-previewScreen fuel". The first line is the language and "audit" or "places".
    func testEveryPage() {
        continueAfterFailure = true
        let list: [String] = ((try? String(contentsOfFile: "/tmp/pages.txt", encoding: .utf8)) ?? "").components(separatedBy: "\n").filter { !$0.isEmpty }
        let head: [String] = (list.first ?? "en audit").components(separatedBy: " ")
        let language: String = head[0], audits: Bool = head.count > 1 && head[1] == "audit"
        let common: [String] = ["-appLanguage", language, "-completedUsageGuide", "YES", "-automaticSystemAlertsBuild65", "YES", "-automationNotifications", "NO", "-festivalThemes", "NO",
                                "-openingAnimationEnabled", "NO", "-screenshotSample", "YES", "-expense-draft-v1.new", "none", "-feedbackSounds", "NO", "-previewStill", "YES",
                                "-yearStory.offered.v1", "2026+", "-moon.greeted.v1", "YES"]
        try? FileManager.default.createDirectory(atPath: "/tmp/pages", withIntermediateDirectories: true)
        var places: [String] = [], said: [String] = []
        let began = Date()
        func keep() {
            try? places.joined(separator: "\n").write(toFile: "/tmp/layout.jsonl", atomically: true, encoding: .utf8)
            try? said.joined(separator: "\n").write(toFile: "/tmp/audit.txt", atomically: true, encoding: .utf8)
        }
        /// Everything on the screen that has words or can be tapped.
        func parts() -> [[Any]] {
            guard let top = try? app.snapshot() else { return [] }
            var found: [[Any]] = []
            func walk(_ part: XCUIElementSnapshot, _ depth: Int) {
                let kind = Int(part.elementType.rawValue), box: CGRect = part.frame
                if kind == 19 { return }
                if !part.label.isEmpty || [9, 21, 22, 24, 32, 33, 37, 40, 42, 45, 46, 49, 50, 52, 75].contains(kind) {
                    let numbers: [Double] = [box.minX, box.minY, box.width, box.height].map { $0.isFinite ? (Double($0) * 10).rounded() / 10 : -999 }
                    found.append([kind, numbers[0], numbers[1], numbers[2], numbers[3], String(part.label.prefix(90)), part.identifier, part.isEnabled ? 1 : 0, depth])
                }
                for child in part.children { walk(child, depth + 1) }
            }
            walk(top, 0)
            return found
        }
        func text(_ parts: [[Any]]) -> String { parts.map { $0.map { String(describing: $0) }.joined(separator: ",") }.joined(separator: ";") }
        app.launchArguments = common + ["-previewTab", "0"]
        app.terminate(); app.launch(); sleep(15)
        for line in list.dropFirst() {
            guard Date().timeIntervalSince(began) < 2600 else { said.append("stopped before " + line); break }
            let halves: [String] = line.components(separatedBy: "|")
            guard halves.count == 2 else { continue }
            let name: String = halves[0]
            app.launchArguments = common + halves[1].components(separatedBy: " ").filter { !$0.isEmpty }
            app.terminate(); app.launch(); usleep(2_800_000)
            var before = ""
            for step in 0..<5 {
                let found: [[Any]] = parts(), now: String = text(found)
                if now == before { break }
                before = now
                if let data = try? JSONSerialization.data(withJSONObject: ["page": name, "step": step, "items": found] as [String: Any]), let words = String(data: data, encoding: .utf8) { places.append(words) }
                try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "/tmp/pages/" + name + "_" + String(step) + ".png"))
                if audits {
                    do {
                        try app.performAccessibilityAudit(for: [.hitRegion, .textClipped, .contrast, .sufficientElementDescription, .trait]) { issue in
                            let box: CGRect = issue.element?.frame ?? .zero
                            let where_: String = [box.minX, box.minY, box.width, box.height].map { String(format: "%.0f", Double($0)) }.joined(separator: ",")
                            said.append([name, String(step), String(issue.auditType.rawValue), issue.compactDescription, issue.element?.label ?? "-", where_].joined(separator: "|").replacingOccurrences(of: "\n", with: " "))
                            return true
                        }
                    } catch { said.append([name, String(step), "error", String(describing: error).replacingOccurrences(of: "\n", with: " ")].joined(separator: "|")) }
                }
                // As far as the page's lower part, and held there, so that nothing is flown past.
                let low = app.coordinate(withNormalizedOffset: CGVector(dx: 0.96, dy: 0.8)), high = app.coordinate(withNormalizedOffset: CGVector(dx: 0.96, dy: 0.26))
                low.press(forDuration: 0.04, thenDragTo: high, withVelocity: .fast, thenHoldForDuration: 0.12)
                usleep(700_000)
            }
            print("EVERYPAGE|" + name + "|" + String(Int(Date().timeIntervalSince(began))))
            keep()
        }
        keep()
    }
    /// The timer in its other states and in the app's other languages, in the island and on the Lock Screen.
    func testParkingStates() {
        continueAfterFailure = true
        let home = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let lock = NSSelectorFromString("pressLockButton")
        for (way, language) in [("paid", "en"), ("over", "en"), ("free", "en"), ("ended", "en"), ("long", "ms"), ("paid", "zh")] {
            app.launchArguments = ["-appLanguage", language, "-completedUsageGuide", "YES", "-automaticSystemAlertsBuild65", "YES", "-automationNotifications", "NO", "-festivalThemes", "NO",
                                   "-openingAnimationEnabled", "NO", "-screenshotSample", "YES", "-previewScreen", "x_activity", "-previewParking", way]
            app.terminate(); app.launch(); sleep(way == "paid" && language == "en" ? 30 : 9)
            let name: String = "parks_" + way + "_" + language
            XCUIDevice.shared.press(.home); sleep(6); shot(name + "_island")
            home.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.03)).press(forDuration: 1.3); sleep(2); shot(name + "_opened")
            home.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7)).tap(); sleep(2)
            guard XCUIDevice.shared.responds(to: lock) else { print("MOTIONMISS|lock button"); continue }
            _ = XCUIDevice.shared.perform(lock); sleep(2)
            _ = XCUIDevice.shared.perform(lock); sleep(4)
            let question = home.buttons["Allow"].firstMatch
            if question.exists { question.tap(); sleep(2) }
            shot(name + "_locked")
        }
    }
    /// The moment the paid time runs out, and a timer that starts when it already has: with the date it goes stale at, as the
    /// app gives it, and without one.
    /// The small buttons in rows: each does what it says, nothing beside it is pressed with it, and the row still opens.
    func testSmallActions() {
        continueAfterFailure = true
        var asked = false
        func page(_ screen: String, _ extra: [String] = []) {
            app.launchArguments = ["-appLanguage", "en", "-completedUsageGuide", "YES", "-automaticSystemAlertsBuild65", "YES", "-automationNotifications", "NO", "-festivalThemes", "NO",
                                   "-openingAnimationEnabled", "NO", "-feedbackSounds", "NO", "-screenshotSample", "YES", "-previewScreen", screen] + extra
            app.terminate(); app.launch(); sleep(3)
            if !asked {
                asked = true
                let question = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
                if question.waitForExistence(timeout: 3) { question.buttons.element(boundBy: 0).tap(); sleep(1) }
            }
        }
        func buttons(_ words: String) -> XCUIElementQuery { app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", words)) }
        func rows() -> Int { app.cells.count }
        @discardableResult func press(_ words: String, _ name: String, scroll: Bool = false) -> Bool {
            let button = buttons(words).firstMatch
            if scroll { find(button) }
            guard button.waitForExistence(timeout: 6), button.isHittable else { print("MOTIONSMALL|\(name)|not there"); shot("small_" + name + "_miss"); return false }
            let before = buttons(words).count; let cells = rows(); let frame = button.frame
            shot("small_" + name + "_1"); button.tap(); sleep(2); shot("small_" + name + "_2")
            print("MOTIONSMALL|\(name)|\(words)|\(Int(frame.width))x\(Int(frame.height))|buttons \(before) to \(buttons(words).count)|rows \(cells) to \(rows())|title \(app.navigationBars.firstMatch.identifier)")
            return true
        }
        page("x_ignored", ["-previewPages", "YES"]); press("Restore", "ignored")
        page("x_hiddensubs", ["-previewPages", "YES"]); press("Restore", "hiddensubs")
        page("x_chargewatch", ["-previewPages", "YES"]); press("It's fine", "charge_fine")
        page("x_pricealerts"); press("Seen", "alert_seen")
        page("warranties"); press("Not needed", "warranty_cross"); press("Add a warranty: ", "warranty_add")
        page("tax")
        let group = app.cells.containing(.button, identifier: "Add all to this relief").firstMatch
        find(app.buttons["Add all to this relief"].firstMatch)
        print("MOTIONSMALL|tax groups|\(buttons("Add all to this relief").count)")
        if group.exists { shot("small_tax_open") }
        press("Not eligible", "tax_cross", scroll: true)
        press("Add to tax relief", "tax_add", scroll: true)
        page("tax"); press("Add all to this relief", "tax_all", scroll: true)
        page("priceitem"); press("Add to the shopping list", "item_list", scroll: true)
        page("x_shops", ["-previewPages", "YES"]); shot("small_shops")
        let first = app.cells.element(boundBy: 0)
        if first.exists {
            print("MOTIONSMALL|shop|\(first.staticTexts.firstMatch.label)|\(rows()) rows")
            first.tap(); sleep(2); shot("small_shop_open")
            press("Food", "shop_category")
            app.cells.element(boundBy: 0).tap(); sleep(2)
            press("Forget this shop", "shop_forget", scroll: true)
        }
        page("incomepage"); find(app.staticTexts["Budget"].firstMatch); shot("small_income")
        press("December budget", "income_month", scroll: true)
        page("friend"); shot("small_friend")
        press("Undo", "friend_undo", scroll: true)
        page("x_barcode"); press("Look up", "lookup_empty")
        page("pricescan"); press("By hand", "scan_by_hand"); press("Remove item", "scan_cross", scroll: true)
        page("categories"); shot("small_categories")
    }
    /// Every kind of question the app asks before something is deleted or undone, and where it stands beside what raised it.
    func testQuestions() {
        continueAfterFailure = true
        var asked = false
        func page(_ screen: String, _ extra: [String] = []) {
            app.launchArguments = ["-appLanguage", "en", "-completedUsageGuide", "YES", "-automaticSystemAlertsBuild65", "YES", "-automationNotifications", "NO", "-festivalThemes", "NO",
                                   "-openingAnimationEnabled", "NO", "-feedbackSounds", "NO", "-screenshotSample", "YES"] + (screen.isEmpty ? [] : ["-previewScreen", screen]) + extra
            app.terminate(); app.launch(); sleep(3)
            if !asked {
                asked = true
                let question = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
                if question.waitForExistence(timeout: 3) { question.buttons.element(boundBy: 0).tap(); sleep(1) }
            }
        }
        func text(_ r: CGRect) -> String { "\(Int(r.minX)),\(Int(r.minY)),\(Int(r.width)),\(Int(r.height))" }
        func report(_ name: String, _ frame: CGRect) {
            sleep(2); shot("ask_" + name)
            let sheet = app.sheets.firstMatch, popover = app.popovers.firstMatch, alert = app.alerts.firstMatch
            let kind: String = sheet.exists ? "sheet" : (popover.exists ? "popover" : (alert.exists ? "alert" : "none"))
            let place: CGRect = sheet.exists ? sheet.frame : (popover.exists ? popover.frame : (alert.exists ? alert.frame : .zero))
            print("MOTIONASK|\(name)|raised by \(text(frame))|\(kind) \(text(place))")
        }
        func miss(_ name: String) { print("MOTIONASK|\(name)|not there"); shot("ask_" + name + "_miss") }
        func ask(_ name: String, _ button: XCUIElement) {
            find(button)
            guard button.waitForExistence(timeout: 5), button.isHittable else { miss(name); return }
            let frame = button.frame; button.tap(); report(name, frame)
        }
        func begins(_ words: String) -> XCUIElement { app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", words)).firstMatch }
        func row(_ words: String) -> XCUIElement { app.cells.containing(NSPredicate(format: "label CONTAINS %@", words)).firstMatch }
        /// Swipe or hold on a row, then its Delete.
        func rowAsk(_ name: String, _ cell: XCUIElement, hold: Bool) {
            find(cell)
            guard cell.waitForExistence(timeout: 5) else { miss(name); return }
            let frame = cell.frame
            if hold { cell.press(forDuration: 1.3) } else { cell.swipeLeft() }
            sleep(1)
            let delete = app.buttons["Delete"].firstMatch
            guard delete.waitForExistence(timeout: 4) else { miss(name); return }
            delete.tap(); report(name, frame)
        }
        page("detail"); ask("entry", app.buttons["transaction.delete"])
        page("", ["-previewTab", "1"]); rowAsk("ledger_swipe", row("Sushi King"), hold: false)
        page("", ["-previewTab", "1"]); rowAsk("ledger_hold", row("Sushi King"), hold: true)
        page("detail"); app.buttons["transaction.edit"].tap(); sleep(2); ask("editor", app.buttons["Delete this entry"])
        page("incomepage"); ask("income", app.buttons["record.delete"])
        page("tax"); ask("tax_group", app.buttons["Add all to this relief"].firstMatch)
        page("tax"); ask("tax_all", app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Add all' AND NOT label CONTAINS 'relief'")).firstMatch)
        page("account"); for _ in 0..<9 where !app.buttons["bankAccount.delete"].isHittable { app.swipeUp() }; ask("account", app.buttons["bankAccount.delete"])
        page("savings"); app.cells.element(boundBy: 1).tap(); sleep(2)
        let more = app.navigationBars.buttons
        if more.count > 1 { let menu = more.element(boundBy: more.count - 1); let frame = menu.frame; menu.tap(); sleep(1)
            if app.buttons["Delete goal"].firstMatch.waitForExistence(timeout: 3) { app.buttons["Delete goal"].firstMatch.tap(); report("goal", frame) } else { miss("goal") } }
        page("bills"); rowAsk("bill_hold", app.cells.element(boundBy: 2), hold: true)
        page("bills"); app.cells.element(boundBy: 2).tap(); sleep(2); ask("bill_cancel", app.buttons["bill.cancel"])
        page("parking", ["-previewScope", "preview", "-previewParking", "paid"]); ask("parking", app.buttons["parking.end"])
        page("inbox")
        let dots = app.navigationBars.buttons["More"].firstMatch
        if dots.waitForExistence(timeout: 4) { let frame = dots.frame; dots.tap(); sleep(1)
            let clear = app.buttons["Clear processed notices"].firstMatch
            if clear.waitForExistence(timeout: 3) { clear.tap(); report("notices", frame) } else { miss("notices") } } else { miss("notices") }
        page("recorded"); ask("notice", app.navigationBars.buttons["Delete"].firstMatch)
        page("duplicatesfull"); ask("duplicate", app.buttons["duplicate.delete"].firstMatch)
        page("warranties"); row("Dyson").tap(); sleep(2); ask("warranty", app.buttons["Delete this warranty"].firstMatch)
        page("tripedit", ["-previewPages", "YES"]); ask("trip", app.buttons["Delete Travel Book"])
        page("cloud", ["-previewCloud", "in"]); ask("signout", app.buttons["Sign out"].firstMatch)
        page("x_refunds", ["-previewPages", "YES"]); ask("refund", app.buttons["Undo"].firstMatch)
        page("splits"); app.buttons["Settled"].firstMatch.tap(); sleep(1); ask("repayment", app.buttons["Undo"].firstMatch)
        page("transferedit"); ask("transfer", app.buttons["Delete transfer"])
        page("x_networthedit"); ask("networth", app.buttons["Delete this item"].firstMatch)
    }
    /// The sky beside the title while the page is swiped: slowly up and back, pulled down, and flicked.
    func testSkySwipes() {
        continueAfterFailure = true
        func mark(_ name: String) { print("MOTION|\(name)|\(Date().timeIntervalSince1970)") }
        func swipe(_ from: CGFloat, _ by: CGFloat, _ speed: CGFloat, _ hold: TimeInterval) {
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: from))
            start.press(forDuration: 0.02, thenDragTo: start.withOffset(CGVector(dx: 0, dy: by)), withVelocity: XCUIGestureVelocity(speed), thenHoldForDuration: hold)
        }
        for tab in ["0", "5"] {
            app.launchArguments = ["-appLanguage", "en", "-completedUsageGuide", "YES", "-automaticSystemAlertsBuild65", "YES", "-automationNotifications", "NO", "-festivalThemes", "NO",
                                   "-openingAnimationEnabled", "NO", "-feedbackSounds", "NO", "-screenshotSample", "YES", "-yearStory.offered.v1", "2026+", "-moon.greeted.v1", "YES", "-previewTab", tab]
            app.terminate(); app.launch(); sleep(5)
            shot("sky\(tab)_rest")
            mark("newSkyUp" + tab); swipe(0.7, -70, 60, 0.5); sleep(2); shot("sky\(tab)_up")
            mark("newSkyBack" + tab); swipe(0.5, 110, 80, 0.2); sleep(3); shot("sky\(tab)_back")
            mark("newSkyPull" + tab); swipe(0.4, 160, 120, 0.5); sleep(3); shot("sky\(tab)_pulled")
            mark("newSkyFlick" + tab); app.swipeUp(velocity: .fast); sleep(2); app.swipeDown(velocity: .fast); app.swipeDown(velocity: .fast); sleep(3); shot("sky\(tab)_flicked")
        }
    }
    /// The small title of an entry's page while the page is scrolled up and down, and the date row of money that came in.
    func testSettledRows() {
        continueAfterFailure = true
        func page(_ screen: String) {
            app.launchArguments = ["-appLanguage", "en", "-completedUsageGuide", "YES", "-automaticSystemAlertsBuild65", "YES", "-automationNotifications", "NO", "-festivalThemes", "NO",
                                   "-openingAnimationEnabled", "NO", "-feedbackSounds", "NO", "-screenshotSample", "YES", "-previewScreen", screen]
            app.terminate(); app.launch(); sleep(3)
        }
        func drag(_ by: CGFloat) {
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: by > 0 ? 0.7 : 0.35))
            from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: -by)), withVelocity: 300, thenHoldForDuration: 0.3); sleep(1)
        }
        page("detail"); shot("title_0")
        for step in 1...7 {
            drag(step < 5 ? 190 : -190)
            let small = app.descendants(matching: .any).matching(identifier: "transaction.detail.compactTitle").firstMatch
            let full = app.navigationBars.staticTexts["Entry details"].firstMatch
            print("MOTIONTITLE|step \(step)|small \(small.exists)|full \(full.exists)"); shot("title_\(step)")
        }
        page("incoming")
        for step in 0...5 {
            let label = app.staticTexts["Received"].firstMatch, next = app.staticTexts["Goes into"].firstMatch
            print("MOTIONDATE|step \(step)|received \(label.exists ? Int(label.frame.midY) : -1)|goes into \(next.exists ? Int(next.frame.midY) : -1)"); shot("date_\(step)")
            drag(step < 3 ? 260 : -200)
        }
    }
    /// The ledger in use: after another month the month's own head is still there, and coming back finds the page as it was left.
    func testKeptPlace() {
        continueAfterFailure = true
        app.launchArguments = ["-appLanguage", "en", "-completedUsageGuide", "YES", "-automaticSystemAlertsBuild65", "YES", "-automationNotifications", "NO", "-festivalThemes", "NO",
                               "-expense-draft-v1.new", "none", "-openingAnimationEnabled", "NO", "-feedbackSounds", "NO", "-previewSeed", "YES", "-previewRun", "12"]
        app.terminate(); app.launch()
        let tab = app.tabBars.buttons["Ledger"].firstMatch
        _ = tab.waitForExistence(timeout: 25); sleep(5)
        let question = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if question.waitForExistence(timeout: 2) { question.buttons.element(boundBy: 0).tap(); sleep(1) }
        tab.tap(); sleep(3)
        func note(_ step: String) {
            let back = app.buttons["Previous month"].firstMatch
            let head = back.exists ? Int(back.frame.midY) : -1
            let total = app.staticTexts["My spending"].firstMatch
            let days = app.staticTexts.allElementsBoundByIndex.filter { $0.frame.minY > 90 && $0.frame.minY < 700 && $0.frame.minX < 60 }.prefix(4).map { $0.label + "@" + String(Int($0.frame.minY)) }
            print("MOTIONPLACE|\(step)|arrows \(head) usable \(back.exists && back.isHittable)|total \(total.exists ? Int(total.frame.midY) : -1)|\(days.joined(separator: " ; "))")
            shot("place_" + step)
        }
        func go(_ name: String, _ step: String) {
            let button = app.buttons[name].firstMatch
            if button.exists && button.isHittable { button.tap() } else { print("MOTIONPLACE|\(step)|\(name) can't be reached"); app.swipeDown(velocity: .fast); app.swipeDown(velocity: .fast); sleep(1); if button.exists && button.isHittable { button.tap() } }
            sleep(2); note(step)
        }
        note("0_start")
        go("Previous month", "1_back"); go("Previous month", "2_back"); go("Next month", "3_forth")
        app.swipeUp(); app.swipeUp(); sleep(1); note("4_down")
        app.swipeDown(velocity: .fast); app.swipeDown(velocity: .fast); app.swipeDown(velocity: .fast); sleep(1); note("5_top")
        go("Previous month", "6_back"); go("Next month", "7_forth"); go("Next month", "8_now")
    }
    func testParkingOver() {
        continueAfterFailure = true
        let home = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let lock = NSSelectorFromString("pressLockButton")
        for way in ["late", "ending"] {
            app.launchArguments = ["-appLanguage", "en", "-completedUsageGuide", "YES", "-automaticSystemAlertsBuild65", "YES", "-automationNotifications", "NO", "-festivalThemes", "NO",
                                   "-openingAnimationEnabled", "NO", "-screenshotSample", "YES", "-previewScreen", "x_activity", "-previewParking", way]
            app.terminate(); app.launch(); sleep(9)
            let name: String = "parkz_" + way
            shot(name + "_app")
            XCUIDevice.shared.press(.home); sleep(4); shot(name + "_island")
            // iOS marks a timer as over two minutes after its start at the earliest.
            if way == "ending" { sleep(142); shot(name + "_after") }
            home.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.03)).press(forDuration: 1.6); sleep(2); shot(name + "_opened")
            home.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7)).tap(); sleep(2)
            guard XCUIDevice.shared.responds(to: lock) else { continue }
            _ = XCUIDevice.shared.perform(lock); sleep(2)
            _ = XCUIDevice.shared.perform(lock); sleep(4)
            let question = home.buttons["Always Allow"].firstMatch
            shot(name + "_locked")
            if question.exists { question.tap(); sleep(2) }
        }
    }
    func testJarWidget() {
        continueAfterFailure = true
        let home = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        /// Everything the screen says, read at one moment: an element that has gone since is not asked again.
        func labels(_ query: XCUIElementQuery) -> String {
            guard let top = try? home.snapshot() else { return "nothing" }
            var words: [String] = []
            func walk(_ part: XCUIElementSnapshot) { if !part.label.isEmpty { words.append(part.label) }; for child in part.children { walk(child) } }
            walk(top)
            return words.prefix(60).joined(separator: " / ")
        }
        func thing(_ words: String) -> XCUIElement { home.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", words)).firstMatch }
        app.launchArguments = ["-appLanguage", "en", "-completedUsageGuide", "YES", "-automaticSystemAlertsBuild65", "YES", "-automationNotifications", "NO", "-festivalThemes", "NO",
                               "-expense-draft-v1.new", "none", "-openingAnimationEnabled", "NO", "-previewSeed", "YES", "-previewRun", "12", "-previewJars", "YES"]
        app.terminate(); app.launch()
        _ = app.tabBars.buttons["Overview"].waitForExistence(timeout: 25); sleep(6)
        let question = home.alerts.firstMatch
        if question.waitForExistence(timeout: 3) { question.buttons.element(boundBy: 0).tap(); sleep(1) }
        /// The list of widgets, at one of the app's pages, and that one put on the Home Screen.
        func place(_ page: Int, _ step: String) -> Bool {
            XCUIDevice.shared.press(.home); sleep(3)
            home.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.62)).press(forDuration: 2.4); sleep(2)
            let edit = home.buttons["Edit"].firstMatch
            if edit.waitForExistence(timeout: 5) { edit.tap(); sleep(2) } else { print("MOTIONMISS|edit among " + labels(home.buttons)) }
            let add = home.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Add Widget'")).firstMatch
            guard add.waitForExistence(timeout: 6) else { print("MOTIONMISS|add among " + labels(home.buttons)); shot(step + "_miss"); return false }
            add.tap(); sleep(5)
            let name = NSPredicate(format: "label CONTAINS '月记' OR label CONTAINS 'YueJi'")
            var row: XCUIElement? = home.cells.matching(name).allElementsBoundByIndex.last ?? home.staticTexts.matching(name).allElementsBoundByIndex.last
            if row == nil || row?.isHittable == false {
                let search = home.searchFields.firstMatch
                if search.waitForExistence(timeout: 4) { search.tap(); sleep(1); search.typeText("月记"); sleep(3) }
                row = home.cells.matching(name).allElementsBoundByIndex.last ?? home.staticTexts.matching(name).allElementsBoundByIndex.last
            }
            guard let row, row.exists else { print("MOTIONMISS|row"); shot(step + "_miss"); return false }
            row.tap(); sleep(5)
            for turned in 1..<max(2, page) where page > 1 { home.swipeLeft(velocity: .slow); sleep(2); if turned >= 2 || page < 3 { shot(step + "_page" + String(turned + 1)) } }
            let put = home.buttons.matching(NSPredicate(format: "label CONTAINS 'Add Widget'")).allElementsBoundByIndex.last
            guard let put else { print("MOTIONMISS|place among " + labels(home.buttons)); shot(step + "_miss"); return false }
            put.tap(); sleep(4)
            XCUIDevice.shared.press(.home); sleep(5); shot(step + "_home")
            return true
        }
        // The moon's two sizes come first, then the jar's.
        guard place(4, "jarw_medium") else { return }
        let jar = thing("Laptop")
        if jar.waitForExistence(timeout: 5) { print("MOTION-JARW|jars: " + jar.label + " at \(jar.frame)"); jar.tap(); sleep(7); shot("jarw_opened") } else { print("MOTIONMISS|jar among " + labels(home.staticTexts)) }
        guard place(3, "jarw_small") else { return }
        // Its settings: another goal.
        let small = home.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Japan trip'")).allElementsBoundByIndex
        print("MOTION-JARW|small among \(small.map { $0.label + String(describing: $0.frame) })")
        guard let one = small.min(by: { $0.frame.minY == $1.frame.minY ? $0.frame.width > $1.frame.width : $0.frame.minY < $1.frame.minY }) else { return }
        one.press(forDuration: 1.8); sleep(2); shot("jarw_menu")
        let change = home.buttons["Edit Widget"].firstMatch
        guard change.waitForExistence(timeout: 5) else { print("MOTIONMISS|edit widget among " + labels(home.buttons)); return }
        change.tap()
        // The first time the phone is slow to read what there is to choose.
        _ = home.buttons.matching(NSPredicate(format: "label CONTAINS 'Goal' OR label CONTAINS 'Choose'")).firstMatch.waitForExistence(timeout: 40)
        sleep(2); shot("jarw_settings")
        print("MOTION-JARW|settings: " + labels(home.buttons) + " || " + labels(home.staticTexts))
        let choose = home.buttons.matching(NSPredicate(format: "label CONTAINS 'Goal' OR label CONTAINS 'Choose'")).firstMatch
        if choose.exists { choose.tap(); sleep(4); shot("jarw_goals"); print("MOTION-JARW|goals: " + labels(home.buttons) + " || " + labels(home.staticTexts)) }
        let other = home.descendants(matching: .any).matching(NSPredicate(format: "label == 'Emergency fund'")).allElementsBoundByIndex.last
        if let other, other.isHittable { other.tap(); sleep(3); shot("jarw_chosen") } else { print("MOTIONMISS|the other goal") }
        XCUIDevice.shared.press(.home); sleep(6); shot("jarw_turned")
    }
    /// A finger sliding over the bars, slowly after the audio has gone to sleep, then fast, then one tap.
    func testSlide() {
        continueAfterFailure = true
        app.launchArguments = ["-appLanguage", "en", "-completedUsageGuide", "YES", "-automaticSystemAlertsBuild65", "YES", "-automationNotifications", "NO", "-festivalThemes", "NO",
                               "-expense-draft-v1.new", "none", "-openingAnimationEnabled", "NO", "-screenshotSample", "YES"]
        app.terminate(); app.launch()
        _ = app.tabBars.buttons["Overview"].waitForExistence(timeout: 25); sleep(3)
        func step(_ name: String) { print(String(format: "MOTIONCARD|STEP %@||%.3f", name, Date().timeIntervalSince1970)) }
        func slide(_ bars: XCUIElement, _ name: String) {
            let from = bars.coordinate(withNormalizedOffset: CGVector(dx: 0.04, dy: 0.5)), to = bars.coordinate(withNormalizedOffset: CGVector(dx: 0.96, dy: 0.5))
            sleep(9); step(name + " slowly")
            from.press(forDuration: 0.05, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.3); sleep(2)
            step(name + " fast")
            to.press(forDuration: 0.05, thenDragTo: from, withVelocity: .fast, thenHoldForDuration: 0.1); sleep(2)
            step(name + " tap")
            bars.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.5)).tap(); sleep(2); shot("slide_" + name)
        }
        app.tabBars.buttons["Ledger"].firstMatch.tap(); sleep(2)
        let strip = app.descendants(matching: .any)["ledger.days"].firstMatch
        if strip.waitForExistence(timeout: 6) { slide(strip, "days") } else { print("MOTIONMISS|strip") }
        app.tabBars.buttons["Overview"].firstMatch.tap(); sleep(2)
        let door = app.buttons["overview.insights"].firstMatch.exists ? app.buttons["overview.insights"].firstMatch : app.buttons["overview.whereItWent"].firstMatch
        find(door); door.tap(); sleep(3)
        let chart = app.otherElements["Spending trend"].firstMatch
        find(chart)
        if chart.exists { slide(chart, "trend") } else { print("MOTIONMISS|trend") }
    }
    /// Why the walkthrough misses the last row of Insights & plans: its own launch and swipes, one line for each.
    func testInsightsEnd() {
        continueAfterFailure = true
        app.launchArguments = ["-appLanguage", "en", "-completedUsageGuide", "YES", "-openingAnimationEnabled", "NO", "-playfulAnimations", "NO",
                               "-expense-draft-v1.new", "none", "-automaticSystemAlertsBuild65", "YES", "-automationNotifications", "NO", "-screenshotSample", "YES"]
        app.terminate(); app.launch()
        _ = app.tabBars.buttons["Overview"].waitForExistence(timeout: 25); sleep(2)
        let door = app.buttons["overview.insights"].firstMatch.exists ? app.buttons["overview.insights"].firstMatch : app.buttons["overview.whereItWent"].firstMatch
        find(door); door.tap(); sleep(3)
        let last = app.buttons["overview.budgetSavings"].firstMatch
        let chart = app.otherElements["Spending trend"].firstMatch
        for swipe in 0...6 {
            print("MOTION-WALK|\(swipe): exists \(last.exists), hittable \(last.exists && last.isHittable), chart \(chart.exists ? chart.frame : .zero)")
            shot("walkend\(swipe)")
            app.swipeUp()
        }
        // A drag that begins on the chart itself: does the page move?
        for _ in 0..<8 { app.swipeDown() }
        find(chart); sleep(1)
        let before = chart.frame.minY
        chart.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6)).press(forDuration: 0.02, thenDragTo: chart.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: -0.8)))
        sleep(1)
        print("MOTION-CHART|before \(before), after \(chart.exists ? chart.frame.minY : -1)")
        // Sideways, from December's bar to November's, and then a tap back: both still choose the month.
        for _ in 0..<8 { app.swipeDown() }
        find(chart); sleep(1)
        print("MOTION-PICK|value before: \(app.staticTexts["Where it went"].exists)")
        chart.coordinate(withNormalizedOffset: CGVector(dx: 0.79, dy: 0.5)).press(forDuration: 0.1, thenDragTo: chart.coordinate(withNormalizedOffset: CGVector(dx: 0.66, dy: 0.5)))
        sleep(2); shot("pick_drag")
        chart.coordinate(withNormalizedOffset: CGVector(dx: 0.79, dy: 0.5)).tap(); sleep(2); shot("pick_tap")
    }
    /// Settling in a real ledger, from the swipe to the empty list.
    func testSettle() {
        continueAfterFailure = true
        let arguments = ["-appLanguage", "en", "-completedUsageGuide", "YES", "-openingAnimationEnabled", "NO", "-automaticSystemAlertsBuild65", "YES",
                         "-automationNotifications", "NO", "-feedbackSounds", "NO", "-festivalThemes", "NO", "-previewStill", "YES"]
        app.launchArguments = arguments + ["-previewSeed", "YES"]
        app.terminate(); app.launch(); sleep(6)
        app.terminate(); app.launchArguments = arguments; app.launch()
        _ = app.tabBars.buttons["Accounts"].waitForExistence(timeout: 25)
        sleep(2)
        let question = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if question.waitForExistence(timeout: 3) { question.buttons.element(boundBy: 0).tap(); sleep(1) }
        app.tabBars.buttons["Accounts"].tap(); sleep(2); shot("real_accounts_before")
        app.tabBars.buttons["Friends"].tap(); sleep(2); shot("real_friends_before")
        let amy = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Amy")).firstMatch
        guard amy.waitForExistence(timeout: 5) else { print("MOTIONMISS|amy"); return }
        amy.swipeRight(velocity: .slow); sleep(1); shot("real_swiped")
        let settle = app.buttons["Settle"].firstMatch
        if settle.exists, settle.isHittable { tap(settle, "realSettle") }
        shot("real_sheet")
        mark("realConfirm")
        let confirm = app.buttons["settle.confirm"].firstMatch
        if confirm.exists { confirm.tap(); usleep(900_000); shot("real_confirmed"); sleep(3) }
        shot("real_friends_after")
        print("MOTION-REAL|alert \(app.alerts.count), sheet still open \(app.buttons["settle.confirm"].exists)")
        app.tabBars.buttons["Accounts"].tap(); sleep(2); shot("real_accounts_after")
    }
    /// The Ledger's days under a finger, the choices behind the +, and a transfer being filled in.
    func testDays() {
        continueAfterFailure = true
        let arguments = ["-appLanguage", "en", "-completedUsageGuide", "YES", "-openingAnimationEnabled", "NO", "-automaticSystemAlertsBuild65", "YES",
                         "-automationNotifications", "NO", "-feedbackSounds", "NO", "-festivalThemes", "NO", "-previewStill", "YES", "-expense-draft-v1.new", "none"]
        app.launchArguments = arguments + ["-screenshotSample", "YES"]
        app.terminate(); app.launch()
        _ = app.tabBars.buttons["Ledger"].waitForExistence(timeout: 25); sleep(2)
        let question = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if question.waitForExistence(timeout: 3) { question.buttons.element(boundBy: 0).tap(); sleep(1) }
        app.tabBars.buttons["Ledger"].tap(); sleep(2)
        let strip = app.otherElements["ledger.days"].firstMatch
        guard strip.waitForExistence(timeout: 5) else { print("MOTIONMISS|days"); return }
        print("MOTION-DAYS|value \(strip.value ?? "none"), frame \(strip.frame)")
        mark("days")
        strip.coordinate(withNormalizedOffset: CGVector(dx: 0.12, dy: 0.4)).press(forDuration: 0.05, thenDragTo: strip.coordinate(withNormalizedOffset: CGVector(dx: 0.62, dy: 0.4)), withVelocity: .slow, thenHoldForDuration: 1.2)
        sleep(2); shot("days_after")
        // Up from the strip itself: the page has to move.
        let before = strip.frame.minY
        strip.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.02, thenDragTo: strip.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: -3)))
        sleep(1); print("MOTION-DAYS|scroll before \(before), after \(strip.exists ? strip.frame.minY : -1)")
        app.swipeDown(); app.swipeDown(); sleep(1)
        mark("dayTap")
        strip.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.4)).tap(); sleep(2); shot("days_tap")
        app.swipeDown(); app.swipeDown(); app.swipeDown(); sleep(1)
        app.buttons["ledger.filters.toggle"].firstMatch.tap(); sleep(1); shot("ledger_menu")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6)).tap(); sleep(1)
        // The + of both pages answers the first tap, and is still there once the form has closed.
        let form = app.navigationBars["New entry"]
        for page in ["Ledger", "Overview"] {
            app.tabBars.buttons[page].tap(); sleep(2)
            let plus = app.buttons["Add entry"].firstMatch
            tap(plus, "plus" + page)
            print("MOTION-PLUS|\(page): form open \(form.exists)")
            if form.exists { app.buttons["Cancel"].firstMatch.tap(); sleep(2) }
            print("MOTION-PLUS|\(page): form closed \(!form.exists), + back \(plus.exists && plus.isHittable)")
        }
        app.tabBars.buttons["Ledger"].tap(); sleep(2)
        app.buttons["More tools"].firstMatch.tap(); sleep(1); shot("ledger_more")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7)).tap(); sleep(1)
        app.tabBars.buttons["Overview"].tap(); sleep(2)
        tap(app.buttons["overview.transfer"].firstMatch, "plusTransfer", wait: 3)
        shot("transfer_new")
        let amount = app.textFields["transfer.amount"].firstMatch
        print("MOTION-TRANSFER|keyboard \(app.keyboards.firstMatch.exists), amount \(amount.exists)")
        tap(app.buttons.matching(identifier: "transfer.amount.usual").element(boundBy: 1), "transferChip")
        tap(app.buttons["transfer.swap"].firstMatch, "transferSwap")
        shot("transfer_swapped")
        app.swipeDown(velocity: .slow); sleep(1)
        app.buttons["transfer.from"].firstMatch.tap(); sleep(1); shot("transfer_menu")
    }
    /// What a notice was: the tiles, the rarer answers, the entry a refund belongs to; then Settle from the list.
    func testAnswers() {
        continueAfterFailure = true
        let arguments = ["-appLanguage", "en", "-completedUsageGuide", "YES", "-openingAnimationEnabled", "NO", "-automaticSystemAlertsBuild65", "YES",
                         "-automationNotifications", "NO", "-feedbackSounds", "NO", "-festivalThemes", "NO", "-previewStill", "YES", "-screenshotSample", "YES"]
        app.launchArguments = arguments + ["-previewScreen", "notice"]
        app.terminate(); app.launch(); sleep(4)
        let question = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if question.waitForExistence(timeout: 3) { question.buttons.element(boundBy: 0).tap(); sleep(1) }
        shot("answers_open")
        tap(app.buttons["notice.purpose.settlement"].firstMatch, "answerFriend")
        tap(app.buttons["notice.purpose.others"].firstMatch, "answerOthers")
        tap(app.buttons["notice.purpose.refund"].firstMatch, "answerRefund")
        let linked = app.buttons.matching(identifier: "notice.linked")
        print("MOTION-ANSWERS|linked \(linked.count), search \(app.textFields["notice.linked.search"].exists)")
        tap(linked.element(boundBy: 0), "answerLink", scroll: true)
        shot("answers_refund")
        app.launchArguments = arguments + ["-previewTab", "3"]
        app.terminate(); app.launch(); sleep(4)
        tap(app.buttons.matching(identifier: "friends.settle").element(boundBy: 1), "settleOpen", wait: 3)
        let item = app.buttons.matching(identifier: "settle.item").firstMatch
        tap(item, "settleItem")
        shot("settle_after")
    }
    /// Which button in a row gets the tap, in every arrangement; then the real Friends page: the pill settles, the row opens.
    func testTaps() {
        continueAfterFailure = true
        let arguments = ["-appLanguage", "en", "-completedUsageGuide", "YES", "-openingAnimationEnabled", "NO", "-automaticSystemAlertsBuild65", "YES",
                         "-automationNotifications", "NO", "-feedbackSounds", "NO", "-festivalThemes", "NO", "-previewStill", "YES", "-screenshotSample", "YES"]
        app.launchArguments = arguments + ["-previewScreen", "taps"]
        app.terminate(); app.launch(); sleep(4)
        let question = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if question.waitForExistence(timeout: 3) { question.buttons.element(boundBy: 0).tap(); sleep(1) }
        shot("lab")
        for name in ["a", "b", "c", "d", "e", "f", "g", "h"] {
            let pill = app.buttons["lab." + name].firstMatch
            guard pill.waitForExistence(timeout: 5) else { print("MOTION-LAB|" + name + "|missing"); continue }
            let frame: CGRect = pill.frame
            pill.tap(); sleep(2)
            let away: Bool = app.navigationBars["Opened"].exists
            if away { app.navigationBars.buttons.element(boundBy: 0).tap(); sleep(2) }
            print("MOTION-LAB|\(name)|pill \(Int(frame.minX)),\(Int(frame.minY)) \(Int(frame.width))x\(Int(frame.height))|opened the row: \(away)|said: " + app.staticTexts["lab.said"].firstMatch.label)
        }
        app.launchArguments = arguments + ["-previewTab", "3"]
        app.terminate(); app.launch(); sleep(4)
        let pills = app.buttons.matching(identifier: "friends.settle")
        let rows = app.buttons.matching(identifier: "friends.open")
        print("MOTION-FRIENDS|\(rows.count) rows, \(pills.count) pills; first row: " + rows.firstMatch.label + "; first pill: " + pills.firstMatch.label)
        tap(pills.element(boundBy: 1), "settleOpen", wait: 3)
        let item = app.buttons.matching(identifier: "settle.item").firstMatch
        print("MOTION-FRIENDS|settle form: \(item.exists)")
        tap(item, "settleItem")
        shot("settle_after")
        let cancel = app.navigationBars.buttons["Cancel"].firstMatch
        if cancel.exists { mark("settleCancel"); cancel.tap(); sleep(2); shot("settle_cancelled") }
        tap(rows.element(boundBy: 1), "friendOpen", wait: 3)
        print("MOTION-FRIENDS|friend page: \(app.navigationBars["Friend balance"].exists)")
        back("friendBack")
        print("MOTION-FRIENDS|back on the list: \(app.navigationBars["Friends"].exists)")
    }
    /// How long the new-entry form takes from the tap to its first field, three times over; sampled from outside.
    func testOpenForm() {
        continueAfterFailure = true
        app.launchArguments = ["-appLanguage", "en", "-completedUsageGuide", "YES", "-openingAnimationEnabled", "NO", "-automaticSystemAlertsBuild65", "YES",
                               "-automationNotifications", "NO", "-feedbackSounds", "NO", "-festivalThemes", "NO", "-previewStill", "YES", "-screenshotSample", "YES",
                               "-expense-draft-v1.new", "none"]
        app.terminate(); app.launch()
        _ = app.tabBars.buttons["Overview"].waitForExistence(timeout: 25)
        sleep(3)
        let question = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if question.waitForExistence(timeout: 3) { question.buttons.element(boundBy: 0).tap(); sleep(1) }
        print("PROFILE-READY"); fflush(stdout); sleep(3)
        for round in 1...4 {
            let plus = app.buttons["overview.manualEntry"].firstMatch
            guard plus.waitForExistence(timeout: 5) else { print("PROFILE|no plus \(round)"); return }
            plus.tap()
            let start = Date()
            let there: Bool = app.textFields["transaction.amount"].firstMatch.waitForExistence(timeout: 8)
            print(String(format: "PROFILE|form %d: %.2f s, there %@", round, Date().timeIntervalSince(start), there ? "yes" : "no"))
            sleep(2)
            app.navigationBars.buttons["Cancel"].firstMatch.tap(); sleep(2)
        }
        let transfer = app.buttons["overview.transfer"].firstMatch
        if transfer.exists {
            transfer.tap()
            let start = Date()
            let there: Bool = app.navigationBars["Record transfer"].firstMatch.waitForExistence(timeout: 8)
            print(String(format: "PROFILE|transfer: %.2f s, there %@", Date().timeIntervalSince(start), there ? "yes" : "no"))
        }
    }
    /// Income from + on one page, in a small real ledger: amount, kind, who paid, tick.
    func testIncome() {
        guard openSeeded("incomeForm") else { return }
        chooseType(["Income"], "income")
        let amount = app.textFields["receipt.amount"].firstMatch
        guard amount.waitForExistence(timeout: 5) else { print("MOTIONMISS|income page"); shot("miss_income_page"); return }
        shot("income_empty")
        amount.tap(); amount.typeText("2500"); sleep(1)
        let kind = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Salary")).firstMatch
        print("MOTION-INCOME|salary there: \(kind.exists) chosen: \(kind.exists && kind.isSelected)")
        let sender = app.textFields["receipt.sender"].firstMatch
        find(sender); sender.tap(); sender.typeText("ACME"); sleep(1); shot("income_filled")
        let accounts = app.buttons.matching(identifier: "account.choice")
        if accounts.count > 0, !accounts.element(boundBy: 0).isSelected { find(accounts.element(boundBy: 0)); accounts.element(boundBy: 0).tap(); sleep(1) }
        shot("income_ready")
        tap(app.buttons["receipt.save"].firstMatch, "savingIncome", wait: 5)
        print("MOTION-INCOME|form gone: \(!amount.exists)")
        app.tabBars.buttons["Accounts"].firstMatch.tap(); sleep(2); shot("income_accounts")
    }
    /// The amount typed first stays when the kind of entry changes, there and back.
    func testCarry() {
        guard openSeeded("carryForm") else { return }
        let first = app.textFields["transaction.amount"].firstMatch
        if !app.keyboards.firstMatch.exists { first.tap() }
        first.typeText("50"); sleep(1)
        guard chooseType(["Income"], "carryIncome") else { return }
        let second = app.textFields["receipt.amount"].firstMatch
        print("MOTION-CARRY|income: \(second.value ?? "none")"); shot("carry_income")
        guard chooseType(["Transfer or top-up"], "carryTransfer") else { return }
        let third = app.textFields["transfer.amount"].firstMatch
        print("MOTION-CARRY|transfer: \(third.value ?? "none")"); shot("carry_transfer")
        third.tap(); third.typeText(".5"); sleep(1)
        guard chooseType(["Expense"], "carryExpense") else { return }
        print("MOTION-CARRY|expense again: \(first.value ?? "none")"); shot("carry_expense")
    }
    /// A shared meal: the message after saving offers "Split", which opens the page to share it.
    func testSplitOffer() {
        guard openSeeded("offerForm") else { return }
        let amount = app.textFields["transaction.amount"].firstMatch
        if !app.keyboards.firstMatch.exists { amount.tap() }
        amount.typeText("86.40")
        let food = app.buttons.matching(identifier: "transaction.category.tile").matching(NSPredicate(format: "label == %@", "Food")).firstMatch
        if food.exists { food.tap(); sleep(1) }
        shot("offer_filled")
        tap(app.buttons["transaction.keyboardSave"].firstMatch, "savingOffer", wait: 3)
        let offer = app.buttons["Split"].firstMatch
        print("MOTION-OFFER|offered: \(offer.waitForExistence(timeout: 4))"); shot("offer_message")
        guard tap(offer, "offerSplit", wait: 3) else { return }
        let amy = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Amy")).firstMatch
        if amy.exists { tap(amy, "offerFriend", wait: 2) } else { print("MOTIONMISS|no Amy to pick"); shot("miss_offer_amy") }
        tap(app.navigationBars.buttons["Save"].firstMatch, "savingShare", wait: 5)
        app.tabBars.buttons["Friends"].firstMatch.tap(); sleep(2); shot("offer_friends")
    }
    /// "A friend paid me back": who, how much and what for on one page, saved from it.
    func testRepayment() {
        guard openSeeded("repayForm", notice: true) else { return }
        guard chooseType(["A friend paid me back"], "repay") else { return }
        shot("repay_empty")
        tap(app.buttons.matching(identifier: "friend.face").firstMatch, "repayFace", wait: 2)
        let rows = app.descendants(matching: .any).matching(identifier: "repayment.payback")
        print("MOTION-REPAY|debts shown \(rows.count), amount \(app.textFields["receipt.amount"].firstMatch.value ?? "none"), save on \(app.buttons["receipt.save"].firstMatch.isEnabled)")
        tap(app.buttons["receipt.save"].firstMatch, "savingRepay", wait: 4)
        print("MOTION-REPAY|form gone \(!app.buttons["receipt.save"].firstMatch.exists)")
        app.tabBars.buttons["Friends"].firstMatch.tap(); sleep(2); shot("repay_friends")
    }
    /// The same by a bank's notification: the answer, the ticked debts, one button.
    func testNoticeRepayment() {
        guard openSeeded(nil, notice: true) else { return }
        shot("notice_overview")
        let waiting = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Amy")).firstMatch
        find(waiting)
        guard tap(waiting, "noticeOpen", wait: 3) else { return }
        let answer = app.buttons["notice.purpose.repayment"].firstMatch
        if answer.exists, !answer.isSelected { tap(answer, "noticeAnswer", wait: 2) }
        let confirm = app.buttons["notice.confirm"].firstMatch
        find(confirm); print("MOTION-NOTICE|button says " + confirm.label); shot("notice_ready")
        tap(confirm, "savingNotice", wait: 4)
        print("MOTION-NOTICE|page gone \(!confirm.exists), second page \(app.navigationBars["Review repayment"].exists)")
    }
    /// Adding to a goal from the list until it is reached, then opening it; and a bill's payment answered under the bill.
    func testPlans() {
        func start(_ screen: String) {
            continueAfterFailure = true
            app.launchArguments = ["-appLanguage", "en", "-completedUsageGuide", "YES", "-openingAnimationEnabled", "NO", "-automaticSystemAlertsBuild65", "YES", "-automationNotifications", "NO",
                                   "-feedbackSounds", "NO", "-festivalThemes", "NO", "-previewStill", "YES", "-previewSeed", "YES", "-previewPlans", "YES", "-previewScreen", screen]
            app.terminate(); app.launch(); sleep(6)
            let question = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
            if question.waitForExistence(timeout: 2) { question.buttons.element(boundBy: 0).tap(); sleep(1) }
        }
        start("savings"); shot("goals_before")
        for (step, text) in ["100", "320"].enumerated() {
            guard tap(app.buttons["savings.add"].firstMatch, "goalAdd\(step)", wait: 2) else { break }
            let field = app.alerts.textFields.firstMatch
            print("MOTION-PLANS|alert \(app.alerts.firstMatch.label)")
            field.typeText(text)
            tap(app.alerts.buttons["Confirm"].firstMatch, "savingGoal\(step)", wait: 3)
        }
        let row = app.buttons["savings.open"].firstMatch
        print("MOTION-PLANS|goal row: \(row.label)")
        tap(row, "goalOpen", wait: 2)
        print("MOTION-PLANS|page: \(app.navigationBars["Japan trip"].exists)")
        start("bills"); shot("bills_before")
        let yes = app.buttons["bills.payment.yes"].firstMatch
        find(yes); tap(yes, "savingBill", wait: 3)
        print("MOTION-PLANS|question gone \(!yes.exists), row: \(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Unifi")).firstMatch.label)")
    }
    /// A trip from nothing: a name, its page by itself, an entry on it, older payments brought in, and deleting it again.
    func testTrip() {
        continueAfterFailure = true
        app.launchArguments = ["-appLanguage", "en", "-completedUsageGuide", "YES", "-openingAnimationEnabled", "NO", "-automaticSystemAlertsBuild65", "YES", "-automationNotifications", "NO",
                               "-feedbackSounds", "NO", "-festivalThemes", "NO", "-previewStill", "YES", "-previewSeed", "YES", "-previewPlans", "YES", "-previewScreen", "trips", "-expense-draft-v1.new", "none"]
        app.terminate(); app.launch(); sleep(6)
        let question = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if question.waitForExistence(timeout: 2) { question.buttons.element(boundBy: 0).tap(); sleep(1) }
        shot("trip_empty")
        guard tap(app.buttons["trip.new"].firstMatch, "tripNew", wait: 3) else { return }
        let name = app.textFields["trip.name"].firstMatch
        print("MOTION-TRIP|keyboard by itself \(app.keyboards.firstMatch.exists)")
        if !app.keyboards.firstMatch.exists { name.tap() }
        name.typeText("Ipoh weekend\n"); sleep(1); shot("trip_named")
        let face = app.buttons["trip.person.chip"].firstMatch
        if face.waitForExistence(timeout: 2) { face.tap(); sleep(1); print("MOTION-TRIP|chip \(face.label), chosen \(face.isSelected)"); shot("trip_person") }
        tap(app.buttons["trip.save"].firstMatch, "savingTrip", wait: 4)
        print("MOTION-TRIP|its page by itself \(app.navigationBars["Ipoh weekend"].exists)")
        if tap(app.buttons["trip.add"].firstMatch, "tripAdd", wait: 3) {
            let amount = app.textFields["transaction.amount"].firstMatch
            let belongs = app.switches["entry.trip"].firstMatch
            print("MOTION-TRIP|entry form: keyboard by itself \(app.keyboards.firstMatch.exists), amount \(amount.value as? String ?? "?"), trip switch \(belongs.exists ? belongs.value as? String ?? "?" : "none")")
            if !app.keyboards.firstMatch.exists { amount.tap() }
            amount.typeText("45"); sleep(1); shot("trip_typed")
            tap(app.buttons["transaction.keyboardSave"].firstMatch, "savingTripEntry", wait: 5); shot("trip_added")
            let sums: [String] = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "RM ")).allElementsBoundByIndex.prefix(5).map(\.label)
            print("MOTION-TRIP|after the entry: " + sums.joined(separator: " | "))
        }
        if tap(app.buttons["trip.choose"].firstMatch, "tripChoose", wait: 3) {
            tap(app.buttons["Select all"].firstMatch, "tripAll", wait: 1)
            tap(app.navigationBars.buttons["Done"].firstMatch, "savingTripEntries", wait: 4)
            let sums: [String] = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "RM ")).allElementsBoundByIndex.prefix(8).map(\.label)
            print("MOTION-TRIP|after choosing: " + sums.joined(separator: " | "))
            app.swipeUp(); sleep(1); shot("trip_lower")
            app.swipeDown(); sleep(1)
        }
        if tap(app.buttons["trip.edit"].firstMatch, "tripEdit", wait: 3) {
            let delete = app.buttons["Delete Travel Book"].firstMatch
            find(delete); tap(delete, "tripDelete", wait: 2)
            let sure = app.sheets.buttons["Delete Travel Book"].firstMatch
            if sure.exists { sure.tap() } else { app.buttons.matching(NSPredicate(format: "label == %@", "Delete Travel Book")).element(boundBy: 1).tap() }
            sleep(5); shot("trip_deleted")
            print("MOTION-TRIP|back at the list \(app.navigationBars["Travel books"].exists), trips left \(app.buttons.matching(identifier: "trip.row").count)")
        }
    }
    /// A trip's bars: a tap takes the list to that day, as in the Ledger.
    func testTripBars() {
        continueAfterFailure = true
        app.launchArguments = ["-appLanguage", "en", "-completedUsageGuide", "YES", "-openingAnimationEnabled", "NO", "-automaticSystemAlertsBuild65", "YES", "-automationNotifications", "NO",
                               "-feedbackSounds", "NO", "-festivalThemes", "NO", "-previewStill", "YES", "-screenshotSample", "YES", "-previewScreen", "trip"]
        app.terminate(); app.launch(); sleep(7)
        let question = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if question.waitForExistence(timeout: 2) { question.buttons.element(boundBy: 0).tap(); sleep(1) }
        let title = app.staticTexts["Each day"].firstMatch
        guard title.waitForExistence(timeout: 5) else { print("MOTION-BARS|no chart"); shot("bars_none"); return }
        let place: CGRect = title.frame, farm = app.staticTexts["Entopia Butterfly Farm"].firstMatch
        print("MOTION-BARS|before: farm in view \(farm.exists && farm.isHittable)")
        mark("tripBars")
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 32 + (app.frame.width - 64) * 0.3, dy: place.maxY + 60)).tap(); usleep(1_300_000); shot("bars_tint"); sleep(3)
        print("MOTION-BARS|after the 22nd: farm in view \(farm.exists && farm.isHittable), at \(farm.exists ? farm.frame : .zero)"); shot("bars_day")
    }
    /// Settling from a friend's own page: once confirmed it comes back there by itself.
    func testSettleOnPage() {
        guard openSeeded("pageForm") else { return }
        app.navigationBars.buttons["Cancel"].firstMatch.tap(); sleep(1)
        app.tabBars.buttons["Friends"].firstMatch.tap(); sleep(2)
        tap(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Amy")).firstMatch, "pageOpen", wait: 3)
        tap(app.buttons["Settle"].firstMatch, "pageSettle", wait: 3)
        // A part of it first, to see what stays open; then all of it.
        let amount = app.textFields["settle.amount"].firstMatch
        if amount.exists {
            let all = amount.value as? String ?? ""
            replace(amount, with: "20"); shot("page_part")
            replace(amount, with: all); shot("page_all")
        }
        let confirm = app.buttons["settle.confirm"].firstMatch
        find(confirm); tap(confirm, "savingPage", wait: 5); shot("page_back")
        print("MOTION-PAGE|back on the friend's page: \(app.navigationBars["Friend balance"].exists)")
        let record = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Friend repayment")).firstMatch
        find(record)
        if tap(record, "pageDetails", wait: 3) { print("MOTION-PAGE|its page \(app.navigationBars["Settlement details"].exists)"); shot("page_details") }
    }
    private func replace(_ field: XCUIElement, with text: String) {
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap(); usleep(600_000)
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 9) + text); sleep(1)
    }
    /// The app with a small real ledger, the entry form open.
    private func openSeeded(_ name: String?, notice: Bool = false) -> Bool {
        continueAfterFailure = true
        app.launchArguments = ["-appLanguage", "en", "-completedUsageGuide", "YES", "-openingAnimationEnabled", "NO", "-automaticSystemAlertsBuild65", "YES",
                               "-automationNotifications", "NO", "-feedbackSounds", "NO", "-festivalThemes", "NO", "-previewStill", "YES", "-previewSeed", "YES", "-previewNotice", notice ? "YES" : "NO", "-expense-draft-v1.new", "none"]
        app.terminate(); app.launch(); sleep(6)
        let question = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if question.waitForExistence(timeout: 3) { question.buttons.element(boundBy: 0).tap(); sleep(1) }
        guard let name else { return true }
        let opened = tap(app.buttons["overview.manualEntry"].firstMatch, name, wait: 3)
        if question.exists { question.buttons.element(boundBy: 0).tap(); sleep(1) }
        return opened
    }
    /// Picks a kind of entry from the menu on the form, by any of the names it has had.
    @discardableResult private func chooseType(_ names: [String], _ type: String) -> Bool {
        let menu = app.buttons["entry.type"].firstMatch
        for _ in 0..<3 where !menu.isHittable { app.swipeDown(); sleep(1) }
        guard menu.exists, menu.isHittable else { print("MOTIONMISS|menu " + type); shot("miss_menu_" + type); return false }
        mark("kinds_" + type)
        // On the words themselves: the row may report its whole width as the frame of the capsule.
        menu.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 50, dy: menu.frame.height / 2)).tap()
        let choice = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label IN %@", "entry.kind.", names)).firstMatch
        guard choice.waitForExistence(timeout: 4) else { print("MOTIONMISS|choice " + type); shot("miss_choice_" + type); return false }
        sleep(1)
        return tap(choice, "kind_" + type, wait: 2)
    }
    /// How long saving takes, from the tap to the form being gone and the message being there, in a small real ledger.
    /// The Overview simply lying there: what the living moon costs, against the same page standing still.
    private func idle(_ extra: [String], name: String) {
        continueAfterFailure = true
        app.launchArguments = ["-appLanguage", "en", "-completedUsageGuide", "YES", "-openingAnimationEnabled", "NO", "-automaticSystemAlertsBuild65", "YES",
                               "-automationNotifications", "NO", "-feedbackSounds", "NO", "-festivalThemes", "NO", "-moon.greeted.v1", "YES", "-previewSeed", "YES"] + extra
        app.terminate(); app.launch()
        _ = app.tabBars.buttons["Overview"].waitForExistence(timeout: 25)
        sleep(3)
        let question = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if question.waitForExistence(timeout: 3) { question.buttons.element(boundBy: 0).tap(); sleep(1) }
        sleep(6)
        print("PROFILE-READY \(name)"); fflush(stdout)
        sleep(34)
        let shot = XCTAttachment(screenshot: app.screenshot()); shot.name = "motion_idle_" + name; shot.lifetime = .keepAlways; add(shot)
    }
    func testIdle() { idle([], name: "alive") }
    func testIdleStill() { idle(["-previewStill", "YES"], name: "still") }
    /// The same page with each everyday sky, and without one: what the sky itself costs.
    func testIdleNoSky() { idle(["-skyScenes", "NO"], name: "nosky") }
    func testIdleKites() { idle(["-skyScene", "kites"], name: "kites") }
    func testIdleBalloons() { idle(["-skyScene", "balloons"], name: "balloons") }
    func testIdleSeeds() { idle(["-skyScene", "seeds"], name: "seeds") }
    func testIdleNewYear() { idle(["-festivalThemes", "YES", "-festivalPreview", "newYear"], name: "newyear") }
    /// The drawn festivals: hanging things, standing ones, and many small lights.
    func testIdleChristmas() { idle(["-festivalThemes", "YES", "-festivalPreview", "christmas"], name: "christmas") }
    func testIdleLanterns() { idle(["-festivalThemes", "YES", "-festivalPreview", "chineseNewYear"], name: "chinesenewyear") }
    func testIdleLamps() { idle(["-festivalThemes", "YES", "-festivalPreview", "deepavali"], name: "deepavali") }
    func testIdleRaya() { idle(["-festivalThemes", "YES", "-festivalPreview", "hariRaya"], name: "hariraya") }
    func testSaveSpeed() {
        continueAfterFailure = true
        app.launchArguments = ["-appLanguage", "en", "-completedUsageGuide", "YES", "-openingAnimationEnabled", "NO", "-automaticSystemAlertsBuild65", "YES",
                               "-automationNotifications", "NO", "-feedbackSounds", "NO", "-festivalThemes", "NO", "-previewStill", "YES", "-previewSeed", "YES", "-expense-draft-v1.new", "none"]
        app.terminate(); app.launch()
        _ = app.tabBars.buttons["Overview"].waitForExistence(timeout: 25)
        sleep(3)
        let question = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if question.waitForExistence(timeout: 3) { question.buttons.element(boundBy: 0).tap(); sleep(1) }
        print("PROFILE-READY"); fflush(stdout); sleep(2)
        for round in 1...3 {
            app.buttons["overview.manualEntry"].firstMatch.tap()
            let amount = app.textFields["transaction.amount"].firstMatch
            guard amount.waitForExistence(timeout: 8) else { print("PROFILE|no form \(round)"); return }
            sleep(1)
            if question.exists { question.buttons.element(boundBy: 0).tap(); sleep(1) }
            if !app.keyboards.firstMatch.exists { amount.tap() }
            amount.typeText("4\(round).50"); sleep(1)
            let save = app.buttons["transaction.keyboardSave"].firstMatch
            guard save.waitForExistence(timeout: 3) else { print("PROFILE|no save \(round)"); return }
            mark("saveSpeed\(round)")
            let start = Date()
            save.tap()
            let tapped = Date()
            while amount.exists, Date().timeIntervalSince(start) < 12 { usleep(30_000) }
            print(String(format: "PROFILE|save %d: tap %.2f s, form gone after %.2f s", round, tapped.timeIntervalSince(start), Date().timeIntervalSince(start)))
            sleep(8)
        }
    }
    /// The sheet with the kinds of entry: all of them in view, the number pad away and back again, the amount that goes along.
    func testKinds() {
        guard openSeeded("kindsForm") else { return }
        let menu = app.buttons["entry.type"].firstMatch
        let pad = app.keyboards.firstMatch
        let tiles = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "entry.kind."))
        let press = { menu.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 50, dy: menu.frame.height / 2)).tap() }
        print("MOTION-KINDS|pad at the start \(pad.waitForExistence(timeout: 3))")
        mark("kindsOpen"); press()
        guard tiles.firstMatch.waitForExistence(timeout: 4) else { print("MOTIONMISS|kinds"); shot("miss_kinds"); return }
        sleep(2)
        let seen: Int = tiles.allElementsBoundByIndex.filter { $0.isHittable && $0.frame.maxY < app.frame.maxY }.count
        print("MOTION-KINDS|tiles in view \(seen) of \(tiles.count), pad \(pad.exists)"); shot("kinds")
        tap(app.navigationBars["What are you recording?"].buttons["Cancel"].firstMatch, "kindsClose", wait: 3)
        print("MOTION-KINDS|closed without a choice: \(!tiles.firstMatch.exists), pad back \(pad.exists)"); shot("kinds_closed")
        chooseType(["Lend money"], "loan")
        let lent = app.textFields["loan.amount"].firstMatch
        sleep(1); print("MOTION-KINDS|loan form \(lent.exists), pad by itself \(pad.exists)"); shot("kinds_loan")
        if pad.exists { lent.typeText("50") } else { lent.tap(); lent.typeText("50") }
        sleep(1)
        let save = app.buttons["entry.keyboardSave"].firstMatch
        print("MOTION-KINDS|Done there \(app.buttons["Done"].firstMatch.exists), Save there \(save.exists)")
        let face = app.buttons.matching(identifier: "friend.face").firstMatch
        if face.exists, face.isHittable { tap(face, "kindsFace", wait: 2) }
        print("MOTION-KINDS|after the face: Save there \(save.exists) " + (save.exists ? save.label : "")); shot("kinds_loan_ready")
        tap(app.buttons["Done"].firstMatch, "kindsDone", wait: 2)
        print("MOTION-KINDS|pad away \(!pad.exists)")
        chooseType(["Expense"], "expense")
        print("MOTION-KINDS|expense: \(app.textFields["transaction.amount"].firstMatch.value ?? "none"), pad \(pad.exists)"); shot("kinds_expense")
    }
    /// A long press on the app's icon, with the app open behind it and with it closed.
    func testIconShortcuts() {
        guard openSeeded(nil) else { return }
        let home = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let icon = home.icons.matching(NSPredicate(format: "label IN %@", ["月记", "YueJi"])).firstMatch
        func press(_ title: String, _ name: String) -> Bool {
            XCUIDevice.shared.press(.home); sleep(2)
            for _ in 0..<3 where !(icon.exists && icon.isHittable) { home.swipeLeft(); sleep(1) }
            guard icon.exists else { print("MOTIONMISS|icon"); shot("miss_icon"); return false }
            icon.press(forDuration: 1.4); sleep(2); shot("icon_" + name)
            let choice = home.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch
            guard choice.waitForExistence(timeout: 3) else { print("MOTIONMISS|shortcut " + title); shot("miss_shortcut"); return false }
            choice.tap(); sleep(6)
            return true
        }
        if press("Income", "warm") {
            print("MOTION-ICON|open already: income form \(app.navigationBars["Record income"].firstMatch.exists)"); shot("icon_income")
        }
        app.terminate(); sleep(1)
        if press("New entry", "cold") {
            print("MOTION-ICON|was closed: entry form \(app.navigationBars["New entry"].firstMatch.waitForExistence(timeout: 15))"); shot("icon_entry")
        }
        // The widget's link has to reach the app as before: while it is open behind the Home Screen, and closed.
        for closed in [false, true] {
            app.terminate(); sleep(1)
            if !closed { app.launch(); sleep(4); XCUIDevice.shared.press(.home); sleep(2) }
            XCUIDevice.shared.system.open(URL(string: "yueji://add")!)
            let ask = home.alerts.buttons["Open"].firstMatch
            if ask.waitForExistence(timeout: 4) { ask.tap() }
            print("MOTION-ICON|link, closed \(closed): entry form \(app.navigationBars["New entry"].firstMatch.waitForExistence(timeout: 15))"); shot("icon_link_\(closed)")
        }
    }
    /// The icon's menu with the app closed: what the screen shows after the tap, second by second.
    func testIconCold() {
        continueAfterFailure = true
        guard openSeeded(nil) else { return }
        let home = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let icon = home.icons.matching(NSPredicate(format: "label IN %@", ["月记", "YueJi"])).firstMatch
        // The app names its shortcuts when it is left.
        XCUIDevice.shared.press(.home); sleep(3)
        func watch(_ round: Int, _ menu: XCUIElement?) {
            for second in 1...8 { sleep(1); print("MOTION-COLD|round \(round), \(second) s: state \(app.state.rawValue), menu \(menu?.exists ?? false)") }
            let bars: String = app.state == .runningForeground ? app.navigationBars.allElementsBoundByIndex.map(\.identifier).joined(separator: ", ") : "none"
            print("MOTION-COLD|round \(round) end: bars " + bars); shot("cold_\(round)")
        }
        // Closed by the test, as when iOS needs the memory: the third item, then the first one by its place, then the icon itself.
        for (round, title) in ["Transfer", "New entry", ""].enumerated() {
            app.terminate(); sleep(2)
            XCUIDevice.shared.press(.home); sleep(2)
            for _ in 0..<3 where !(icon.exists && icon.isHittable) { home.swipeLeft(); sleep(1) }
            guard icon.exists else { print("MOTION-COLD|round \(round): no icon"); shot("cold_\(round)_noicon"); continue }
            if title.isEmpty { icon.tap(); watch(round, nil); continue }
            icon.press(forDuration: 1.4); sleep(2)
            let choice = home.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch
            guard choice.exists else { print("MOTION-COLD|round \(round): no " + title); shot("cold_\(round)_nomenu"); continue }
            print("MOTION-COLD|round \(round) \(title): frame \(choice.frame), hittable \(choice.isHittable)")
            if round == 1 {
                let place: CGRect = choice.frame
                home.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: place.midX, dy: place.midY)).tap()
            } else { choice.tap() }
            watch(round, choice)
        }
        // Closed as a person does it: out of the app switcher.
        app.activate(); sleep(3)
        home.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.999))
            .press(forDuration: 0.1, thenDragTo: home.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.55)), withVelocity: .slow, thenHoldForDuration: 1)
        sleep(2); shot("cold_switcher")
        home.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: home.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.02)), withVelocity: .fast, thenHoldForDuration: 0)
        sleep(2)
        print("MOTION-COLD|round 3: state after the switcher \(app.state.rawValue)")
        XCUIDevice.shared.press(.home); sleep(2)
        for _ in 0..<3 where !(icon.exists && icon.isHittable) { home.swipeLeft(); sleep(1) }
        guard icon.exists else { print("MOTION-COLD|round 3: no icon"); shot("cold_3_noicon"); return }
        icon.press(forDuration: 1.4); sleep(2)
        let choice = home.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Income")).firstMatch
        guard choice.exists else { print("MOTION-COLD|round 3: no Income"); shot("cold_3_nomenu"); return }
        choice.tap(); watch(3, choice)
    }
    /// After an update: the window iOS remembers was made by a version that knew no shortcuts. The plan has put this one over it.
    func testIconAfterUpdate() {
        continueAfterFailure = true
        let home = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let icon = home.icons.matching(NSPredicate(format: "label IN %@", ["月记", "YueJi"])).firstMatch
        func press(_ element: XCUIElement) {
            let place: CGRect = element.frame
            home.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: place.midX, dy: place.midY)).tap()
        }
        func toIcon() -> Bool {
            XCUIDevice.shared.press(.home); sleep(2)
            for _ in 0..<3 where !(icon.exists && icon.isHittable) { home.swipeLeft(); sleep(1) }
            if !icon.exists { print("MOTION-UPDATE|no icon"); shot("update_noicon") }
            return icon.exists
        }
        func bars() -> String {
            app.state == .runningForeground ? app.navigationBars.allElementsBoundByIndex.map(\.identifier).joined(separator: ", ") : "state \(app.state.rawValue)"
        }
        func choice(_ name: String) -> XCUIElement { home.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch }
        func offered() -> String { ["New entry", "Income", "Transfer", "Scan receipt"].filter { choice($0).exists }.joined(separator: ", ") }
        guard toIcon() else { return }
        icon.press(forDuration: 1.4); sleep(2)
        print("MOTION-UPDATE|1 before the first start: [\(offered())]"); shot("update_1_menu")
        guard toIcon() else { return }
        press(icon); sleep(9)
        let question = home.alerts.firstMatch
        if question.waitForExistence(timeout: 3) { question.buttons.element(boundBy: 0).tap(); sleep(1) }
        print("MOTION-UPDATE|2 first start: " + bars()); shot("update_2_first")
        guard toIcon() else { return }
        icon.press(forDuration: 1.4); sleep(2)
        print("MOTION-UPDATE|3 after it: [\(offered())]"); shot("update_3_menu")
        if choice("New entry").exists { press(choice("New entry")); sleep(5); print("MOTION-UPDATE|4 app open behind: " + bars()); shot("update_4_warm") }
        app.terminate(); sleep(2)
        guard toIcon() else { return }
        icon.press(forDuration: 1.4); sleep(2)
        print("MOTION-UPDATE|5 app closed: [\(offered())]"); shot("update_5_menu")
        if choice("Transfer").exists { press(choice("Transfer")); sleep(8); print("MOTION-UPDATE|6 started by Transfer: " + bars()); shot("update_6_cold") }
    }
    /// The medium widget's tiles: every link opens its own form, while the app is behind the Home Screen and when it is closed.
    func testWidgetLinks() {
        guard openSeeded(nil) else { return }
        let home = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let links: [(String, Bool)] = [("income", false), ("transfer", false), ("scan", false), ("scan", true), ("unknown", false)]
        for (host, closed) in links {
            app.terminate(); sleep(1)
            if !closed { app.launch(); sleep(4); XCUIDevice.shared.press(.home); sleep(2) }
            XCUIDevice.shared.system.open(URL(string: "yueji://" + host)!)
            let ask = home.alerts.buttons["Open"].firstMatch
            if ask.waitForExistence(timeout: 4) { ask.tap() }
            sleep(6)
            let bars: String = app.navigationBars.allElementsBoundByIndex.map(\.identifier).joined(separator: ", ")
            print("MOTION-WIDGET|\(host), closed \(closed): " + bars); shot("link_" + host + (closed ? "_cold" : ""))
        }
    }
    /// Income from the Overview: the pad is up already, and Save sits above the keyboard once the page is complete.
    func testQuickIncome() {
        guard openSeeded(nil) else { return }
        guard tap(app.buttons["overview.recordIncome"].firstMatch, "quickOpen", wait: 3) else { return }
        let amount = app.textFields["income.amount"].firstMatch
        print("MOTION-QUICK|pad by itself \(app.keyboards.firstMatch.exists)"); shot("quick_open")
        if !app.keyboards.firstMatch.exists { amount.tap() }
        amount.typeText("2500"); sleep(1); shot("quick_typed")
        let save = app.buttons["entry.keyboardSave"].firstMatch
        print("MOTION-QUICK|Save before a source \(save.exists), Done \(app.buttons["Done"].firstMatch.exists)")
        tap(app.buttons["Done"].firstMatch, "quickDone", wait: 2)
        let source = app.textFields["income.source"].firstMatch
        find(source); source.tap(); source.typeText("ACME"); sleep(1); shot("quick_source")
        guard tap(save, "savingQuick", wait: 5) else { return }
        print("MOTION-QUICK|form gone \(!amount.exists)"); shot("quick_saved")
    }
    /// The entry form as a person meets it: a real, empty ledger, so the keyboard opens by itself.
    /// The guide as a new user meets it: the list, one topic to its end, the tick, and the settings page's Apple Pay steps.
    func testGuide() {
        continueAfterFailure = true
        app.launchArguments = ["-appLanguage", "en", "-completedUsageGuide", "NO", "-openingAnimationEnabled", "NO", "-automaticSystemAlertsBuild65", "YES",
                               "-automationNotifications", "NO", "-feedbackSounds", "NO", "-festivalThemes", "NO", "-screenshotSample", "YES", "-previewScreen", "guide"]
        app.terminate(); app.launch(); sleep(4)
        let question = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if question.waitForExistence(timeout: 3) { question.buttons.element(boundBy: 0).tap(); sleep(1) }
        shot("guide_list")
        tap(app.buttons["guide.ledger"].firstMatch, "guideTopic", wait: 5)
        tap(app.buttons["guide.next"].firstMatch, "guideNext1", wait: 5)
        tap(app.buttons["guide.next"].firstMatch, "guideNext2", wait: 3)
        print("MOTION-GUIDE|last button: " + app.buttons["guide.next"].firstMatch.label)
        tap(app.buttons["guide.next"].firstMatch, "guideDone", wait: 3)
        print("MOTION-GUIDE|tick: \(app.images["Finished"].exists || app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Finished")).count > 0)")
        tap(app.buttons["guide.split"].firstMatch, "guideSplit", wait: 4)
        app.swipeLeft(); sleep(3); shot("guide_swiped")
        print("MOTION-GUIDE|after a swipe: " + app.buttons["guide.next"].firstMatch.label)
    }
    /// What the app says once something is saved: a payment, a transfer, a debt settled. In a small real ledger.
    func testSaved() {
        continueAfterFailure = true
        app.launchArguments = ["-appLanguage", "en", "-completedUsageGuide", "YES", "-openingAnimationEnabled", "NO", "-automaticSystemAlertsBuild65", "YES",
                               "-automationNotifications", "NO", "-feedbackSounds", "NO", "-festivalThemes", "NO", "-previewStill", "YES", "-previewSeed", "YES", "-expense-draft-v1.new", "none"]
        app.terminate(); app.launch(); sleep(6)
        let question = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if question.waitForExistence(timeout: 3) { question.buttons.element(boundBy: 0).tap(); sleep(1) }
        tap(app.buttons["overview.manualEntry"].firstMatch, "savedOpen", wait: 3)
        if question.exists { question.buttons.element(boundBy: 0).tap(); sleep(1) }
        let amount = app.textFields["transaction.amount"].firstMatch
        if !app.keyboards.firstMatch.exists { amount.tap() }
        amount.typeText("12.50"); shot("saved_amount")
        tap(app.buttons["transaction.keyboardSave"].firstMatch, "savedPayment", wait: 2)
        sleep(4)
        app.tabBars.buttons["Friends"].firstMatch.tap(); sleep(2)
        tap(app.buttons.matching(identifier: "friends.settle").firstMatch, "savedSettle", wait: 3)
        let item = app.buttons.matching(identifier: "settle.item").firstMatch
        if item.exists, !item.isSelected { item.tap(); sleep(1) }
        shot("saved_settle_form")
        app.swipeUp(); sleep(1)
        let next = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@ OR label BEGINSWITH %@", "Next", "Review")).firstMatch
        if tap(next, "savedNext", wait: 3) {
            let confirm = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Confirm")).firstMatch
            find(confirm); tap(confirm, "savedConfirm", wait: 2)
        }
    }
    /// The forms about money between friends, in a small real ledger: a face is one tap, and the amount follows it.
    func testFriendForms() {
        continueAfterFailure = true
        app.launchArguments = ["-appLanguage", "en", "-completedUsageGuide", "YES", "-openingAnimationEnabled", "NO", "-automaticSystemAlertsBuild65", "YES",
                               "-automationNotifications", "NO", "-feedbackSounds", "NO", "-festivalThemes", "NO", "-previewStill", "YES", "-previewSeed", "YES", "-expense-draft-v1.new", "none"]
        app.terminate(); app.launch(); sleep(6)
        let question = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if question.waitForExistence(timeout: 3) { question.buttons.element(boundBy: 0).tap(); sleep(1) }
        tap(app.buttons["overview.manualEntry"].firstMatch, "formsOpen", wait: 3)
        if question.exists { question.buttons.element(boundBy: 0).tap(); sleep(1) }
        for (names, type) in [(["A friend paid me back", "Repayment received"], "received"), (["Lend money"], "lend"), (["Return money to a friend", "Return money"], "return"), (["Settle with a friend", "Repayment / net settlement"], "settle")] {
            guard chooseType(names, type) else { continue }
            let face = app.buttons.matching(identifier: "friend.face").firstMatch
            if face.exists, face.isHittable {
                tap(face, "face_" + type, wait: 2)
                let field = app.textFields.matching(NSPredicate(format: "value MATCHES %@", "[0-9.]+")).firstMatch
                print("MOTION-FACE|" + type + ": " + face.label + " chosen \(face.isSelected), amount " + (field.exists ? "\(field.value ?? "")" : "none"))
            } else { shot("form_" + type); print("MOTION-FACE|" + type + ": no faces") }
        }
        let person = app.buttons.matching(identifier: "settle.person").firstMatch
        if person.waitForExistence(timeout: 3) { tap(person, "settlePerson", wait: 3) }
    }
    /// A new bill: a common name in one tap, the category follows.
    func testBill() {
        continueAfterFailure = true
        app.launchArguments = ["-appLanguage", "en", "-completedUsageGuide", "YES", "-openingAnimationEnabled", "NO", "-automaticSystemAlertsBuild65", "YES",
                               "-automationNotifications", "NO", "-feedbackSounds", "NO", "-festivalThemes", "NO", "-previewStill", "YES", "-screenshotSample", "YES", "-previewScreen", "billnew"]
        app.terminate(); app.launch(); sleep(5)
        let question = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if question.waitForExistence(timeout: 3) { question.buttons.element(boundBy: 0).tap(); sleep(1) }
        shot("bill_empty")
        let amount = app.textFields["recurring.amount"].firstMatch
        if amount.waitForExistence(timeout: 4) { if !app.keyboards.firstMatch.exists { amount.tap() }; amount.typeText("129") }
        let common = app.buttons.matching(identifier: "recurring.common")
        print("MOTION-BILL|names offered: \(common.count)")
        tap(common.firstMatch, "billName", wait: 2)
        print("MOTION-BILL|name: \(app.textFields["recurring.name"].firstMatch.value ?? "")")
    }
    /// The account as one tap on a logo, a known shop that brings its account along, and a row that opens more under it.
    func testAccountRow() {
        continueAfterFailure = true
        app.launchArguments = ["-appLanguage", "en", "-completedUsageGuide", "YES", "-openingAnimationEnabled", "NO", "-automaticSystemAlertsBuild65", "YES",
                               "-automationNotifications", "NO", "-feedbackSounds", "NO", "-festivalThemes", "NO", "-previewStill", "YES", "-screenshotSample", "YES", "-expense-draft-v1.new", "none"]
        app.terminate(); app.launch(); sleep(5)
        let question = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if question.waitForExistence(timeout: 3) { question.buttons.element(boundBy: 0).tap(); sleep(1) }
        tap(app.buttons["overview.manualEntry"].firstMatch, "accountOpen", wait: 3)
        let chips = app.buttons.matching(identifier: "account.choice")
        let chosen = { () -> String in
            var names: [String] = []
            for index in 0..<chips.count where chips.element(boundBy: index).isSelected { names.append(chips.element(boundBy: index).label) }
            return names.isEmpty ? "none" : names.joined(separator: ", ")
        }
        app.swipeUp(velocity: .slow); sleep(1)
        print("MOTION-ACCOUNT|accounts offered: \(chips.count), chosen: " + chosen())
        tap(chips.element(boundBy: 1), "accountPick")
        print("MOTION-ACCOUNT|after a tap: " + chosen())
        tap(chips.element(boundBy: 1), "accountUnpick")
        print("MOTION-ACCOUNT|after a second tap: " + chosen())
        let shop = app.textFields["transaction.merchant"].firstMatch
        for _ in 0..<3 where !shop.isHittable { app.swipeDown(velocity: .slow); sleep(1) }
        shop.tap(); sleep(1); shop.typeText("Fam"); sleep(1); shot("shop_typed")
        tap(app.buttons.matching(identifier: "transaction.merchant.suggestion").firstMatch, "shopPick")
        print("MOTION-ACCOUNT|after picking the shop: " + chosen())
        let more = app.buttons["transaction.moreOptions"].firstMatch
        find(more); tap(more, "moreOptions")
        let rate = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Currency and rate")).firstMatch
        find(rate)
        if tap(rate, "discloseOpen") {
            print("MOTION-ACCOUNT|opened: \(rate.value ?? "")")
            tap(rate, "discloseClose")
            print("MOTION-ACCOUNT|closed: \(rate.value ?? "")")
        }
    }
    func testEntry() {
        continueAfterFailure = true
        app.launchArguments = ["-appLanguage", "en", "-completedUsageGuide", "YES", "-openingAnimationEnabled", "NO",
                               "-automaticSystemAlertsBuild65", "YES", "-automationNotifications", "NO",
                               "-expense-draft-v1.new", "none", "-feedbackSounds", "NO", "-festivalThemes", "NO", "-previewStill", "YES"]
        app.terminate(); sleep(1)
        app.launch()
        _ = app.tabBars.buttons["Overview"].waitForExistence(timeout: 25)
        sleep(2)
        let question = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if question.waitForExistence(timeout: 3) { question.buttons.element(boundBy: 0).tap(); sleep(1) }
        for round in 1...2 {
            tap(app.buttons["overview.manualEntry"].firstMatch, "entryOpen\(round)", wait: 3)
            if question.exists { question.buttons.element(boundBy: 0).tap(); sleep(1) }
            if round == 1 { tap(app.navigationBars["New entry"].buttons["Save"].firstMatch, "entryMissing") }
            let amount = app.textFields["transaction.amount"].firstMatch
            if !app.keyboards.firstMatch.exists { print("MOTIONMISS|keyboard\(round)"); amount.tap() }
            amount.typeText("12.50"); shot("entryAmount\(round)")
            if round == 1 {
                tap(app.buttons.matching(identifier: "transaction.category.tile").matching(NSPredicate(format: "label == %@", "Food")).firstMatch, "entryCategory")
                let shop = app.textFields["transaction.merchant"].firstMatch
                find(shop); shop.tap(); shop.typeText("Sushi King"); sleep(1); shot("entryShop1")
            } else {
                let shop = app.textFields["transaction.merchant"].firstMatch
                find(shop); shop.tap(); shop.typeText("su"); sleep(1); shot("entryTyping")
                tap(app.buttons["transaction.merchant.suggestion"].firstMatch, "entrySuggestion")
                app.swipeDown(velocity: .slow); sleep(1); amount.tap(); sleep(1); shot("entryReady")
            }
            tap(app.buttons["transaction.keyboardSave"].firstMatch, "entrySave\(round)", wait: 3)
        }
    }
}
