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
        walkOpen("Add account", app.navigationBars.buttons.matching(identifier: "bankAccount.add").firstMatch)
        for item in ["Investments", "Parking assistant"] {
            let menu = app.buttons["bankAccount.tools"].firstMatch
            guard walkReveal(menu) else { walkNote("Accounts › " + item, "the account tools menu is missing"); continue }
            // The screen to come back to, read before the open menu covers it.
            let accounts: String = walkBars()
            menu.tap()
            let choice = app.buttons[item].firstMatch
            guard choice.waitForExistence(timeout: 3) else {
                walkNote("Accounts › " + item, "not in the account tools menu")
                walkRestart()
                continue
            }
            walkOpen("Accounts › " + item, choice, back: accounts)
        }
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
            // Only an account that is signed in has a password to change.
            let security = self.app.buttons["settings.accountSecurity"].firstMatch
            if security.exists { self.walkOpen("Settings › Account security", security) }
            let pages: [String] = ["AI features", "Appearance & language", "Reminders & notifications", "Automatic recording",
                                   "Spending categories", "Foreign currency", "Backups & export", "About YueJi"]
            for page in pages {
                self.walkOpen("Settings › " + page, self.walkButton(beginning: page)) {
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
