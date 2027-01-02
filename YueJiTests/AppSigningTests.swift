import XCTest
@testable import YueJi

/// How long the app opens, when it says so, and the search on Tools.
final class AppSigningTests: XCTestCase {
    private func at(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0) -> Date {
        Calendar.app.date(from: DateComponents(year: year, month: month, day: day, hour: hour)) ?? Date()
    }
    private var signing: AppSigning { AppSigning(signed: at(2027, 1, 2, 14), ends: at(2027, 1, 9, 14)) }

    func testReadsTheDatesInsideTheProfile() throws {
        let content: [String: Any] = ["CreationDate": at(2027, 1, 2, 14), "ExpirationDate": at(2027, 1, 9, 14), "Name": "Example"]
        let xml: Data = try PropertyListSerialization.data(fromPropertyList: content, format: .xml, options: 0)
        // The real file wraps the list in a signature.
        let file: Data = Data([0x30, 0x80, 0x06]) + xml + Data([0x00, 0xA0, 0x80])
        let profile: [String: Any] = try XCTUnwrap(SharedStore.profile(file))
        XCTAssertEqual(AppSigning(profile: profile), signing)
        XCTAssertNil(AppSigning(profile: ["ExpirationDate": at(2027, 1, 9)]))
        XCTAssertNil(SharedStore.profile(Data("nothing".utf8)))
    }

    func testCountsTheDaysUntilItEnds() {
        let fresh = SigningTerm(signing, refreshed: nil, now: at(2027, 1, 2, 15))
        XCTAssertEqual(fresh.days, 7); XCTAssertTrue(fresh.known); XCTAssertFalse(fresh.due)
        XCTAssertFalse(SigningTerm(signing, refreshed: nil, now: at(2027, 1, 6, 23)).due)
        XCTAssertTrue(SigningTerm(signing, refreshed: nil, now: at(2027, 1, 7, 1)).due)
        XCTAssertEqual(SigningTerm(signing, refreshed: nil, now: at(2027, 1, 9, 8)).days, 0)
        // It still opens after that day, so it was refreshed on a day nobody told.
        let after = SigningTerm(signing, refreshed: nil, now: at(2027, 1, 10))
        XCTAssertFalse(after.known); XCTAssertTrue(after.due); XCTAssertEqual(after.days, 0)
    }

    func testARefreshMovesTheEndButNeverEarlier() {
        let moved = SigningTerm(signing, refreshed: at(2027, 1, 7, 21), now: at(2027, 1, 7, 21))
        XCTAssertEqual(moved.ends, at(2027, 1, 14)); XCTAssertEqual(moved.days, 7); XCTAssertFalse(moved.due)
        // A tap from before this copy was installed says nothing about it.
        XCTAssertEqual(SigningTerm(signing, refreshed: at(2026, 12, 20), now: at(2027, 1, 3)).ends, signing.ends)
        XCTAssertEqual(SigningTerm(signing, refreshed: at(2027, 1, 2, 9), now: at(2027, 1, 3)).ends, signing.ends)
    }

    func testRemindsOnTheTwoEveningsBefore() {
        let term = SigningTerm(signing, refreshed: nil, now: at(2027, 1, 3))
        let plan = SigningReminders.plan(term, on: true, now: at(2027, 1, 3))
        XCTAssertEqual(plan.map(\.fire), [at(2027, 1, 7, 20), at(2027, 1, 8, 20)])
        XCTAssertEqual(Set(plan.map(\.identifier)).count, 2)
        XCTAssertEqual(SigningReminders.plan(term, on: true, now: at(2027, 1, 8, 9)).map(\.fire), [at(2027, 1, 8, 20)])
        XCTAssertTrue(SigningReminders.plan(term, on: false, now: at(2027, 1, 3)).isEmpty)
        XCTAssertTrue(SigningReminders.plan(nil, on: true).isEmpty)
        let late = SigningTerm(signing, refreshed: nil, now: at(2027, 1, 12))
        XCTAssertTrue(SigningReminders.plan(late, on: true, now: at(2027, 1, 12)).isEmpty, "Nothing to count from until the day is known")
    }

    func testFindsToolsAndSettingsInEveryLanguage() {
        XCTAssertEqual(ToolSearch.tools("blood"), [.bodyHealth])
        XCTAssertEqual(ToolSearch.tools("验血"), [.bodyHealth])
        XCTAssertEqual(ToolSearch.tools("ujian darah"), [.bodyHealth])
        XCTAssertTrue(ToolSearch.tools("PARK").contains(.parking))
        XCTAssertTrue(ToolSearch.tools("fixed deposit").contains(.netWorth))
        XCTAssertEqual(ToolSearch.pages("backup"), [.backup])
        XCTAssertEqual(ToolSearch.pages("备份"), [.backup])
        XCTAssertEqual(ToolSearch.pages("dark mode"), [.appearance])
        XCTAssertTrue(ToolSearch.tools("   ").isEmpty)
        XCTAssertTrue(ToolSearch.tools("zzz").isEmpty && ToolSearch.pages("zzz").isEmpty)
        // "ark" stands inside "park", but nobody types the middle of a word.
        XCTAssertFalse(ToolSearch.tools("ark").contains(.parking))
    }

    /// Whatever a tool or page is called on screen has to find it.
    func testEveryNameOnScreenFindsItsPage() {
        for route in ToolRoute.allCases {
            XCTAssertTrue(ToolSearch.tools(route.title).contains(route), route.title)
            XCTAssertTrue(ToolSearch.tools(route.shortTitle).contains(route), route.shortTitle)
        }
        for page in SettingsPage.allCases { XCTAssertTrue(ToolSearch.matches(page.title, page.words), page.title) }
    }
}
