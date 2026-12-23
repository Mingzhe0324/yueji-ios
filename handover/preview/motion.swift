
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
        back("closeInsights")
        tap(app.tabBars.buttons["Tools"].firstMatch, "openTools")
        if tap(app.buttons["tools.warranties"].firstMatch, "openTile", scroll: true) { back("closeTile") }
        if tap(app.buttons["tools.challenges"].firstMatch, "openChallenges", scroll: true) { back("closeChallenges") }
        tap(app.tabBars.buttons["Ledger"].firstMatch, "openLedger")
        app.swipeUp(velocity: .slow); sleep(1); shot("ledger_scrolled")
        tap(app.tabBars.buttons["Accounts"].firstMatch, "openAccounts")
        tap(app.tabBars.buttons["Friends"].firstMatch, "openFriends")
    }
}
