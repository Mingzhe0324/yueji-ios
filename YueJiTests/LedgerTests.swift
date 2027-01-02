import XCTest
import UserNotifications
import UIKit
import AVFoundation
import SwiftUI
import CoreLocation
@testable import YueJi

final class EverydayFlowTests: XCTestCase {
    private func parkingFix(_ seconds: Double, metres: Double = 0, speed: Double = 0, accuracy: Double = 10) -> CLLocation {
        CLLocation(coordinate: CLLocationCoordinate2D(latitude: 3 + metres / 111_000, longitude: 101), altitude: 0,
                   horizontalAccuracy: accuracy, verticalAccuracy: 10, course: 0, speed: speed,
                   timestamp: Date(timeIntervalSince1970: 1_700_000_000 + seconds))
    }
    func testAutomaticParkingRequiresDrivingThenWalkingAndReturnsBeforeDeparture() {
        var detector = ParkingDetection()
        func feed(_ seconds: Double, _ motion: ParkingDetection.Motion, metres: Double = 0, speed: Double = 0) -> ParkingDetection.Event? {
            let fix = parkingFix(seconds, metres: metres, speed: speed)
            return detector.sample(fix, motion: motion, now: fix.timestamp)
        }
        XCTAssertNil(feed(0, .driving, metres: -600, speed: 10))
        XCTAssertNil(feed(30, .driving, metres: -300, speed: 10))
        XCTAssertNil(feed(60, .driving, metres: -50, speed: 6))
        XCTAssertNil(feed(90, .stationary))
        guard case .parked(let pin) = feed(150, .walking, metres: 10, speed: 1) else { return XCTFail("Expected parking after driving, stopping and walking") }
        XCTAssertEqual(pin.timestamp, parkingFix(90).timestamp)
        XCTAssertNil(feed(210, .walking, metres: 500, speed: 1))
        XCTAssertNil(feed(240, .walking, metres: 900, speed: 1))
        XCTAssertNil(feed(270, .walking, metres: 10, speed: 1))
        XCTAssertNil(feed(300, .driving, metres: 30, speed: 6))
        guard case .departed(let departure) = feed(330, .driving, metres: 250, speed: 8) else { return XCTFail("Expected sustained departure") }
        XCTAssertEqual(departure, parkingFix(300).timestamp)
        XCTAssertNil(feed(360, .driving, metres: 500, speed: 8), "No duplicate departure")
    }
    func testTrafficStopsWalkingOnlyAndDistantRidesDoNotCreateParkingEvents() {
        var detector = ParkingDetection()
        for second in stride(from: 0, through: 180, by: 30) {
            let fix = parkingFix(Double(second), speed: 1)
            XCTAssertNil(detector.sample(fix, motion: .walking, now: fix.timestamp))
        }
        detector = ParkingDetection()
        for second in stride(from: 0, through: 60, by: 30) {
            let fix = parkingFix(Double(second), speed: 8)
            XCTAssertNil(detector.sample(fix, motion: .driving, now: fix.timestamp))
        }
        for second in stride(from: 90, through: 210, by: 30) {
            let fix = parkingFix(Double(second))
            XCTAssertNil(detector.sample(fix, motion: .stationary, now: fix.timestamp))
        }
        detector = ParkingDetection(); detector.parkedAt = parkingFix(0)
        for second in stride(from: 240, through: 360, by: 30) {
            let fix = parkingFix(Double(second), metres: 900, speed: 10)
            XCTAssertNil(detector.sample(fix, motion: .driving, now: fix.timestamp), "Riding elsewhere must not end parking")
        }
    }
    func testParkingRejectsStalePoorAccuracyAndInterruptedDeparture() {
        var detector = ParkingDetection(); detector.parkedAt = parkingFix(0)
        let near = parkingFix(10, speed: 6)
        XCTAssertNil(detector.sample(near, motion: .driving, now: near.timestamp))
        let poor = parkingFix(40, metres: 300, speed: 8, accuracy: 200)
        XCTAssertNil(detector.sample(poor, motion: .driving, now: poor.timestamp))
        let far = parkingFix(70, metres: 500, speed: 8)
        XCTAssertNil(detector.sample(far, motion: .driving, now: far.timestamp))
        let stale = parkingFix(80, speed: 8)
        XCTAssertNil(detector.sample(stale, motion: .driving, now: stale.timestamp.addingTimeInterval(60)))
        let returned = parkingFix(100, speed: 6)
        XCTAssertNil(detector.sample(returned, motion: .driving, now: returned.timestamp))
        let gap = parkingFix(400, metres: 500, speed: 8)
        XCTAssertNil(detector.sample(gap, motion: .driving, now: gap.timestamp))
        XCTAssertNotNil(detector.parkedAt, "Uncertainty keeps the existing parking timer")
    }
    func testComingBackToTheCarWithGPSOffStillCatchesTheDeparture() {
        var detector = ParkingDetection(); detector.parkedAt = parkingFix(0)
        let away = parkingFix(10, metres: 2_000, speed: 1)
        XCTAssertNil(detector.sample(away, motion: .walking, now: away.timestamp))
        // GPS was off for an hour; the area around the car reports the phone coming back.
        detector.cameBack(at: parkingFix(3_600).timestamp)
        let first = parkingFix(3_700, metres: 120, speed: 6)
        XCTAssertNil(detector.sample(first, motion: .driving, now: first.timestamp), "The hour without fixes does not erase the return")
        let next = parkingFix(3_740, metres: 400, speed: 9)
        guard case .departed(let time) = detector.sample(next, motion: .driving, now: next.timestamp) else {
            return XCTFail("Expected departure after returning to the car")
        }
        XCTAssertEqual(time, first.timestamp)
    }
    func testDrivingOffFromAnOvernightSpotWithGPSOffEndsTheTimer() {
        // Parked near home in the evening; the phone never left the area around the car, so iOS never saw it come back.
        let parked = parkingFix(0)
        let at = { (seconds: Double) in self.parkingFix(seconds).timestamp }
        let history = [ParkingMotionSample(start: at(-600), automotive: true),
                       ParkingMotionSample(start: at(200), walking: true),
                       ParkingMotionSample(start: at(3_600), stationary: true),
                       ParkingMotionSample(start: at(40_000), walking: true),
                       ParkingMotionSample(start: at(40_300), automotive: true, stationary: true),
                       ParkingMotionSample(start: at(40_400), automotive: true)]
        // Next morning the phone leaves the area in the car.
        let exit = at(40_520)
        XCTAssertEqual(ParkingMotionHistory.droveAway(history.filter { $0.start <= exit }, parkedAt: parked.timestamp), at(40_400),
                       "Sitting in the parked car is not the drive; moving off is")
        let fixes = [parkingFix(40_525, metres: 900, speed: 9, accuracy: 120), parkingFix(40_530, metres: 950, speed: 9),
                     parkingFix(40_560, metres: 1_200, speed: 10)]
        func run(_ detector: inout ParkingDetection, staleFirst: Bool) -> ParkingDetection.Event? {
            var event: ParkingDetection.Event?
            if staleFirst {
                let cached = parkingFix(40_000, metres: 20)
                XCTAssertNil(detector.sample(cached, motion: .driving, now: exit))
            }
            for fix in fixes where event == nil { event = detector.sample(fix, motion: .driving, now: fix.timestamp) }
            return event
        }
        var before = ParkingDetection(); before.parkedAt = parked
        XCTAssertNil(run(&before, staleFirst: false), "Without knowing the phone left in the car, the fixes alone prove nothing")
        var detector = ParkingDetection(); detector.parkedAt = parked
        detector.leftInCar(at: exit, drivingSince: at(40_400))
        guard case .departed(let time) = run(&detector, staleFirst: true) else {
            return XCTFail("A cached and a coarse first fix must not hide the drive away")
        }
        XCTAssertEqual(time, at(40_400), "The stay ends when the car started moving, not when GPS caught up")
        XCTAssertNil(detector.parkedAt)
    }
    func testWalkingAwayFromTheCarIsNotADriveAway() {
        let parked = parkingFix(0).timestamp
        let at = { (seconds: Double) in self.parkingFix(seconds).timestamp }
        // Drove in, walked off; the area is left on foot two minutes later.
        let walkedOff = [ParkingMotionSample(start: at(-900), automotive: true), ParkingMotionSample(start: at(70), walking: true)]
        XCTAssertNil(ParkingMotionHistory.droveAway(walkedOff, parkedAt: parked), "The drive in is not a drive away")
        // Walked off, then sat on a bench: still no vehicle since parking.
        XCTAssertNil(ParkingMotionHistory.droveAway(walkedOff + [ParkingMotionSample(start: at(400), stationary: true)], parkedAt: parked))
        // A shaky automotive guess counts for nothing.
        XCTAssertNil(ParkingMotionHistory.droveAway(walkedOff + [ParkingMotionSample(start: at(900), automotive: true, confident: false)], parkedAt: parked))
        // Walking at the moment of leaving wins over an earlier ride, such as a lift that dropped the person nearby.
        let lift = [ParkingMotionSample(start: at(600), automotive: true), ParkingMotionSample(start: at(900), walking: true)]
        XCTAssertNil(ParkingMotionHistory.droveAway(lift, parkedAt: parked))
        XCTAssertFalse(ParkingMotionHistory.droveRecently(Array(walkedOff.suffix(1))))
        XCTAssertTrue(ParkingMotionHistory.droveRecently(lift))
        XCTAssertEqual(ParkingMotionHistory.latest(lift), .walking)
        XCTAssertEqual(ParkingMotionHistory.latest([]), .unknown)
        XCTAssertEqual(ParkingMotionSample(start: parked, automotive: true, walking: true).motion, .unknown)
        XCTAssertEqual(ParkingMotionSample(start: parked, automotive: true, stationary: true).motion, .driving, "Waiting at a light")
    }
    func testParkingGPSStaysOnForTheWholeDriveAndThenGoesOff() {
        let start = parkingFix(0).timestamp
        var gps = ParkingGPSWindow()
        XCTAssertFalse(gps.runOut(now: start))
        XCTAssertTrue(gps.open(until: start.addingTimeInterval(600)), "The first drive switches GPS on")
        XCTAssertFalse(gps.open(until: start.addingTimeInterval(300)), "Already on; an earlier end does not shorten it")
        XCTAssertEqual(gps.until, start.addingTimeInterval(600))
        // Forty minutes of driving: each fast fix pushes the end on.
        for minute in stride(from: 1, through: 40, by: 1) {
            let time = start.addingTimeInterval(Double(minute) * 60)
            gps.saw(speed: 12, at: time)
            XCTAssertFalse(gps.runOut(now: time), "GPS must not stop during the drive (minute \(minute))")
        }
        // Parked and walking: slow fixes do not keep it going.
        gps.saw(speed: 1, at: start.addingTimeInterval(45 * 60))
        XCTAssertEqual(gps.until, start.addingTimeInterval(50 * 60))
        XCTAssertFalse(gps.runOut(now: start.addingTimeInterval(50 * 60 - 1)))
        XCTAssertTrue(gps.runOut(now: start.addingTimeInterval(50 * 60)))
        XCTAssertTrue(gps.close())
        XCTAssertFalse(gps.close(), "Switching off twice does nothing")
        gps.saw(speed: 20, at: start.addingTimeInterval(55 * 60))
        XCTAssertFalse(gps.on, "A fix with GPS off does not switch it on")
        // While Using: GPS runs while the app is open, and fixes never put an end to it.
        XCTAssertTrue(gps.open(until: .distantFuture))
        gps.saw(speed: 12, at: start)
        XCTAssertEqual(gps.until, .distantFuture)
    }
    func testOnlyAPreciseParkingPinIsUsedForAutomaticDetection() {
        var session = ParkingSession()
        XCTAssertNil(session.reliablePin)
        session.place = ExpensePlace(name: "Spot", latitude: 3.1, longitude: 101.6, accuracyMeters: 30, capturedAt: Date())
        XCTAssertEqual(session.reliablePin?.coordinate.latitude, 3.1)
        session.place?.accuracyMeters = 80
        XCTAssertNil(session.reliablePin, "A rough fix could put the car on the next street")
        session.place = ExpensePlace(name: "Map pin", latitude: 3.1, longitude: 101.6)
        XCTAssertNil(session.reliablePin, "A pin placed by hand has no accuracy, so the timer is ended by hand")
    }
    @MainActor func testParkingTimerLoadsWhenTheVehicleFileCannotBeRead() throws {
        let store = ParkingStore(scope: "test-parking-" + UUID().uuidString)
        var vehicle = ParkingVehicle(); vehicle.brand = "Perodua"
        try store.saveVehicle(vehicle, plate: "ABC 1234")
        let session = ParkingSession()
        try store.save(session)
        defer { try? store.delete(session); try? FileManager.default.removeItem(at: store.vehiclesURL) }
        let saved: Data = try Data(contentsOf: store.vehiclesURL)
        let damaged = Data("unreadable".utf8)
        try damaged.write(to: store.vehiclesURL)
        let restored = ParkingStore(scope: store.scope)
        try restored.load()
        XCTAssertTrue(restored.loaded)
        XCTAssertEqual(restored.sessions.map(\.id), [session.id], "The running timer doesn't depend on the vehicle file")
        XCTAssertThrowsError(try restored.saveVehicle(vehicle, plate: "XYZ 1"), "Unread vehicles are never written over")
        XCTAssertEqual(try Data(contentsOf: store.vehiclesURL), damaged)
        try saved.write(to: store.vehiclesURL)
        try restored.saveVehicle(vehicle, plate: "XYZ 1")
        XCTAssertNotNil(restored.vehicle(for: "ABC 1234"), "Once readable again, earlier vehicles are kept")
        XCTAssertNotNil(restored.vehicle(for: "XYZ 1"))
    }
    @MainActor func testAutomaticParkingPersistenceAndUndoCannotOverwriteAnotherTimer() throws {
        let store = ParkingStore(scope: "test-parking-" + UUID().uuidString)
        var session = ParkingSession(); session.automaticallyDetected = true
        try store.save(session)
        let stale = session
        session.endedAt = Date(); session.automaticDeparture = true
        try store.save(session)
        XCTAssertThrowsError(try store.save(stale))
        let restored = ParkingStore(scope: store.scope); try restored.load()
        XCTAssertEqual(restored.sessions.first?.endedAt, session.endedAt)
        XCTAssertTrue(restored.sessions.first?.ledgerIDs.isEmpty == true)
        try store.undoAutomaticDeparture(id: session.id)
        XCTAssertNil(store.sessions.first?.endedAt)
        XCTAssertThrowsError(try store.save(ParkingSession()))
        try store.delete(store.sessions[0])
    }

    func testBookkeepingAuditAssignsKnownAccountButOnlyFlagsPossibleDuplicates() throws {
        let date = Date().addingTimeInterval(-3600)
        let account = BankAccount(name: "TNG", openingCents: 10000, openingDate: date.addingTimeInterval(-3600), institution: "TNG eWallet", automaticSource: "TNG")
        let entry = Expense(bankAccountID: account.id, merchant: "Meal", cents: 1200, date: date)
        var ledger = Ledger(expenses: [entry]); ledger.bankAccounts = [account]
        let duplicate = TNGNotice(body: "Payment", title: "", date: date, usesReceivedDate: false, kind: "payment", status: "pending", cents: 1200, party: "Meal")
        let unmatched = TNGNotice(body: "Payment", title: "", date: date, usesReceivedDate: false, kind: "payment", status: "pending", cents: 2300, party: "Shop")
        ledger.tngNotices = [duplicate, unmatched]
        _ = try ledger.auditAutomaticBookkeeping()
        XCTAssertTrue(ledger.tngNotices[0].possibleDuplicate)
        XCTAssertNil(ledger.tngNotices[0].bankAccountID)
        XCTAssertEqual(ledger.tngNotices[1].bankAccountID, account.id)
        XCTAssertEqual(ledger.expenses.count, 1)
        XCTAssertEqual(ledger.bankBalance(account), 8800)
        try ledger.dismissDuplicateNotice(id: duplicate.id, expenseID: entry.id)
        XCTAssertEqual(ledger.bankBalance(account), 8800)
        _ = try ledger.auditAutomaticBookkeeping()
        XCTAssertEqual(ledger.tngNotices[0].status, "ignored")
        XCTAssertEqual(ledger.expenses.count, 1)
    }

    private func cashBank(_ start: Date, _ cents: Int = 100_000) -> (ledger: Ledger, bank: BankAccount) {
        let bank = BankAccount(name: "Ryt Bank", openingCents: cents, openingDate: start.addingTimeInterval(-86_400), institution: "Ryt Bank", automaticSource: "Ryt Bank")
        var ledger = Ledger()
        ledger.bankAccounts = [bank]
        return (ledger, bank)
    }

    /// Cash from a machine moves to a Cash account of its own; back in the bank it isn't income, and nobody holds less than nothing.
    func testCashDrawnAndPaidInMovesBetweenTheBankAndCash() throws {
        let day = Date().addingTimeInterval(-7_200)
        var (ledger, bank) = cashBank(day)
        XCTAssertNil(ledger.cashAccount)
        try ledger.recordCashMove(.out, accountID: bank.id, cents: 20_000, date: day)
        let cash = try XCTUnwrap(ledger.cashAccount)
        XCTAssertEqual(ledger.bankBalance(bank), 80_000)
        XCTAssertEqual(ledger.bankBalance(cash), 20_000)
        XCTAssertTrue(ledger.expenses.isEmpty)
        // Noted down later, though it was drawn earlier.
        try ledger.recordCashMove(.out, accountID: bank.id, cents: 5_000, date: day.addingTimeInterval(-3_600))
        XCTAssertEqual(ledger.bankAccounts.count, 2, "One Cash account")
        XCTAssertEqual(ledger.bankBalance(try XCTUnwrap(ledger.cashAccount)), 25_000)
        try ledger.recordCashMove(.into, accountID: bank.id, cents: 35_000, date: day.addingTimeInterval(600))
        XCTAssertEqual(ledger.bankBalance(bank), 110_000)
        XCTAssertEqual(ledger.bankBalance(try XCTUnwrap(ledger.cashAccount)), 0, "More than it had on record: cash never noted down")
        XCTAssertEqual(LedgerNavigationIndex(ledger: ledger).confirmedIncome, 0)
        XCTAssertThrowsError(try ledger.recordCashMove(.out, accountID: cash.id, cents: 100, date: day), "Cash isn't a bank")
        ledger = try LocalStore.decode(LocalStore.exportData(ledger))
        XCTAssertEqual(ledger.bankBalance(bank), 110_000)
    }

    /// RM350 paid in at a machine: RM50 is someone else's and is sent on, the rest is income.
    func testPartOfADepositIsHeldForSomeoneAndTheRestIsIncome() throws {
        let day = Date().addingTimeInterval(-7_200)
        var (ledger, bank) = cashBank(day)
        var split = IncomingSplit()
        XCTAssertNotNil(split.problem(total: 35_000, date: day, ledger: ledger), "No amount yet")
        split.parts[0].amount = "50"
        XCTAssertNotNil(split.problem(total: 35_000, date: day, ledger: ledger), "Nobody named yet")
        split.parts[0].person = "Amy"
        XCTAssertNil(split.problem(total: 35_000, date: day, ledger: ledger))
        XCTAssertEqual(split.left(of: 35_000), 30_000)
        XCTAssertNotNil(split.problem(total: 4_000, date: day, ledger: ledger), "More than arrived")
        XCTAssertEqual(split.receiptParts(total: 5_000).count, 1, "No part of nothing")
        let id = try ledger.addManualReceipt(id: "atm", sender: "Cash deposit", cents: 35_000, date: day, accountID: bank.id)
        try ledger.allocateReceipt(id: id, parts: split.receiptParts(total: 35_000), date: day)
        XCTAssertEqual(ledger.bankBalance(bank), 135_000, "It arrived once")
        XCTAssertEqual(ledger.incomeSource(IncomeSourceKey.notice(id))?.cents, 30_000)
        XCTAssertEqual(ledger.heldMoney(for: "amy"), 5_000)
        XCTAssertEqual(ledger.netWorth().total, 130_000, "Amy's money isn't mine")
        let held = try XCTUnwrap(ledger.heldMoney.first)
        XCTAssertThrowsError(try ledger.passOnByHand(held.id, cents: 6_000, date: day, accountID: bank.id), "More than is held")
        // Something else for the same amount that day doesn't stand in the way.
        ledger.expenses.append(Expense(bankAccountID: bank.id, merchant: "Shell", cents: 5_000, date: day))
        // Noted a few minutes before the deposit, on the same day.
        let sent: Date = max(day.addingTimeInterval(-60), Calendar.app.startOfDay(for: day))
        try ledger.passOnByHand(held.id, cents: 5_000, date: sent, accountID: bank.id)
        XCTAssertTrue(ledger.heldMoney.isEmpty)
        XCTAssertEqual(ledger.bankBalance(bank), 125_000)
        XCTAssertEqual(ledger.netWorth().total, 125_000)
        XCTAssertEqual(ledger.incomeSource(IncomeSourceKey.notice(id))?.cents, 30_000, "Passing it on changes no income")
        _ = try ledger.validated()
    }

    func testMyOwnCashAmongADepositLeavesCash() throws {
        let day = Date().addingTimeInterval(-7_200)
        var (ledger, bank) = cashBank(day)
        try ledger.recordCashMove(.out, accountID: bank.id, cents: 20_000, date: day)
        let id = try ledger.addManualReceipt(id: "atm", sender: "Cash deposit", cents: 15_000, date: day.addingTimeInterval(60), accountID: bank.id)
        try ledger.allocateReceipt(id: id, parts: [ReceiptPart(purpose: "credit", cents: 5_000, person: "Amy"), ReceiptPart(purpose: "cash", cents: 10_000)], date: day.addingTimeInterval(60))
        let cash = try XCTUnwrap(ledger.cashAccount)
        XCTAssertEqual(ledger.bankBalance(bank), 95_000)
        XCTAssertEqual(ledger.bankBalance(cash), 10_000)
        XCTAssertNil(ledger.incomeSource(IncomeSourceKey.notice(id)))
        ledger = try LocalStore.decode(LocalStore.exportData(ledger))
        try ledger.reopenTNGIncoming(id: id)
        // The account as it was saved: its start is cut to the second with everything else.
        XCTAssertEqual(ledger.bankBalance(try XCTUnwrap(ledger.cashAccount)), 20_000, "Undone, the cash is back")
    }

    /// Bought for somebody: they owe all of it and it isn't my spending; money of theirs I hold can pay it back at once.
    func testPayingForSomeoneIsTheirDebtAndCanComeOutOfTheirMoney() throws {
        let day = Date().addingTimeInterval(-7_200)
        var (ledger, bank) = cashBank(day)
        let plain = try ledger.recordPaidFor(friend: "Amy", shop: "Watsons", cents: 3_000, date: day, category: "购物", accountID: bank.id)
        let entry = try XCTUnwrap(ledger.expenses.first { $0.id == plain })
        XCTAssertEqual(entry.merchant, "Watsons")
        XCTAssertEqual(ledger.friendBalances.first?.owed, 3_000)
        XCTAssertEqual(entry.personalSpending, 0)
        XCTAssertEqual(ledger.bankBalance(bank), 97_000)
        let id = try ledger.addManualReceipt(id: "held", sender: "Ben", cents: 5_000, date: day, accountID: bank.id)
        try ledger.holdReceipt(id: id, person: "Ben", cents: 5_000, date: day)
        _ = try ledger.recordPaidFor(friend: "ben", shop: "TNB", cents: 4_000, date: day.addingTimeInterval(60), category: "账单", accountID: bank.id, usesHeld: true)
        XCTAssertEqual(ledger.heldMoney(for: "Ben"), 1_000)
        XCTAssertEqual(ledger.friendBalances.first { $0.id == friendKey("Ben") }?.owed ?? 0, 0)
        XCTAssertEqual(ledger.bankBalance(bank), 98_000)
        XCTAssertThrowsError(try ledger.recordPaidFor(friend: " ", shop: "TNB", cents: 100, date: day, category: "账单", accountID: bank.id))
    }

    func testRytBankPaymentsAreRead() throws {
        let body = "You've paid RM18.00 to BP HEALTHCARE on 2/1/2027, 9:51 AM (GMT+8) using your Main Account."
        for heading in ["Nice! Payment successful!", "", "Ryt Bank"] {
            let read = try XCTUnwrap(parseFinancialNotification(body, title: heading), heading)
            XCTAssertEqual(read.sourceBank, "Ryt Bank")
            XCTAssertEqual(read.kind, "payment")
            XCTAssertEqual(read.cents, 1_800)
            XCTAssertEqual(read.party, "BP HEALTHCARE")
            XCTAssertEqual(read.transactionDate, ISO8601DateFormatter().date(from: "2027-01-02T01:51:00Z"))
        }
        XCTAssertNil(parseBankNotification("Win up to " + body, title: "Nice! Payment successful!"))
    }

    /// Ryt Bank's other words for a card: no day, and a thumb in the title.
    func testRytCardPaymentRecordsItsShop() throws {
        let day = Date(timeIntervalSince1970: (Date().timeIntervalSince1970 - 7_200).rounded())
        let body = "RM12.50 paid at MR DIY (KK)-ITP using your Main Account."
        for (title, text) in [("Card payment completed 👍", body), ("Card payment completed", body), ("", body), ("", "Card payment completed 👍\n" + body), ("", "Card payment completed 👍 " + body)] {
            let account = BankAccount(name: "Ryt Bank", openingCents: 10_000, openingDate: day.addingTimeInterval(-86_400), institution: "Ryt Bank", automaticSource: "Ryt Bank")
            var ledger = Ledger()
            ledger.bankAccounts = [account]
            _ = try ledger.receiveTNG(body: text, title: title, date: day, eventID: nil)
            let entry = try XCTUnwrap(ledger.expenses.first, title + "|" + text)
            XCTAssertEqual(entry.merchant, "MR DIY (KK)-ITP")
            XCTAssertEqual(entry.cents, 1_250)
            XCTAssertEqual(entry.category, "购物")
            XCTAssertEqual(entry.bankAccountID, account.id)
            XCTAssertEqual(entry.source, "Ryt Bank")
            XCTAssertEqual(ledger.bankBalance(account), 8_750)
            XCTAssertEqual(ledger.tngNotices.first?.status, "recorded")
            _ = try ledger.receiveTNG(body: text, title: title, date: day.addingTimeInterval(20), eventID: nil)
            XCTAssertEqual(ledger.expenses.count, 1, "The same notice twice is one payment")
            _ = try ledger.validated()
        }
        XCTAssertNil(parseFinancialNotification(body, title: "Card payment failed"))
        XCTAssertNil(parseFinancialNotification(body, title: "Promotion"))
    }

    /// Many ways to say one thing. None of these is a bank's own text; they are the words such notices are made of.
    func testEveryBanksPaymentGivesItsShop() throws {
        let shop = "MR DIY (KK)-ITP"
        let evening = ISO8601DateFormatter().date(from: "2027-01-02T10:40:00Z")
        let notices: [(title: String, body: String, suffix: String?, timed: Bool)] = [
            ("", "You have spent RM12.50 at \(shop) with your CIMB Debit Card ending 1234 on 02 Jan 2027, 6:40 PM. If you did not make this transaction, call 03-0000 0000.", "1234", true),
            ("", "RM 12.50 was charged to your UOB Card ending 1234 at \(shop) on 02/01/2027 18:40.", "1234", true),
            ("", "Your HSBC debit card ending in 1234 was used for RM12.50 at \(shop) on 02-Jan-2027 18:40.", "1234", true),
            ("", "Your card xxxx-1234 has been charged MYR12.50 at \(shop).", "1234", false),
            ("Payment successful", "RM12.50 to \(shop)", nil, false),
            ("Payment successful", "Paid to \(shop): RM12.50", nil, false),
            ("Transaction alert", "MYR 12.50 at \(shop) with card ending 1234 on 2/1/2027 6:40PM. Not you? Call us.", "1234", true),
            ("", "Your debit card transaction of RM12.50 at \(shop) was approved on 2027-01-02 18:40", nil, true),
            ("", "Your purchase of RM12.50 at \(shop) on 2 Jan 2027 6:40 PM using card ending 1234 was successful.", "1234", true),
            ("Payment Successful!", "You've paid RM12.50 to \(shop) via DuitNow QR.", nil, false),
            ("", "You spent RM12.50 at \(shop) using your GX Card. Tap to view details.", nil, false),
            ("", "You made an online payment of RM12.50 to \(shop).", nil, false),
            ("", "RM12.50 payment to \(shop) was successful. Ref No: ABC12345", nil, false),
            ("", "Anda telah berbelanja RM12.50 di \(shop) menggunakan kad debit anda pada 02/01/2027 18:40.", nil, true),
            ("", "Pembayaran kad sebanyak RM12.50 di \(shop) telah berjaya.", nil, false),
            ("", "您已在 \(shop) 消费 RM12.50。", nil, false)
        ]
        for source in ["CIMB", "Public Bank", "Hong Leong", "AmBank", "GXBank", "Some New Bank"] {
            for notice in notices where financialProvider(notice.body) == nil || financialProvider(notice.body) == source {
                let read = try XCTUnwrap(parseFinancialNotification(notice.body, title: notice.title, sourceApp: source), notice.body)
                XCTAssertEqual(read.kind, "payment", notice.body)
                XCTAssertEqual(read.party, shop, notice.body)
                XCTAssertEqual(read.cents, 1_250, notice.body)
                XCTAssertEqual(read.sourceBank, source, notice.body)
                XCTAssertEqual(read.accountSuffix, notice.suffix, notice.body)
                XCTAssertEqual(read.transactionDate, notice.timed ? evening : nil, notice.body)
            }
        }
        XCTAssertEqual(parseFinancialNotification(notices[12].body, sourceApp: "CIMB")?.reference, "ABC12345")
    }

    func testWhatIsntAFinishedPaymentIsNeverRecorded() throws {
        for (title, body) in [("HLB Transaction", "Purchase MYR12.00 at NEW SHOP"), ("", "Payment of RM12.50 at CAFE is pending"), ("", "RM10.00 to ALI from your account ending 1234"), ("", "RM50 paid by ALI"),
                              ("", "RM12.50 was charged to your Visa 1234"), ("", "You have paid RM12.50 to your card"), ("Payment unsuccessful", "RM12.50 at SHOP"), ("", "Your payment of RM50 has been received"),
                              ("", "Spend RM50 at AEON with your card ending 1234 to win"), ("", "You spent RM12.50 at SHOP on 31/02/2027 18:40"), ("", "You have paid RM12.50 to SHOP. Balance RM50.00")] {
            XCTAssertNil(parseFinancialNotification(body, title: title, sourceApp: "CIMB"), body)
        }
    }

    /// Not certain, so it waits; but the shop, the amount and the card are there already.
    func testAnUnclearPurchaseIsFilledInAndWaits() throws {
        let day = Date(timeIntervalSince1970: (Date().timeIntervalSince1970 - 7_200).rounded())
        let account = BankAccount(name: "CIMB", openingCents: 100_000, openingDate: day.addingTimeInterval(-86_400), institution: "CIMB", automaticSource: "CIMB")
        for body in ["Purchase MYR12.50 at NEW SHOP", "MYR12.50 card trx at NEW SHOP, card x1234. Bal MYR1,000.10", "Merchant: NEW SHOP\nAmount: RM12.50", "You have paid RM12.50 to NEW SHOP. Balance RM50.00"] {
            var ledger = Ledger()
            ledger.bankAccounts = [account]
            _ = try ledger.receiveTNG(body: body, title: "Transaction", date: day, eventID: nil, sourceApp: "CIMB")
            let notice = try XCTUnwrap(ledger.tngNotices.first, body)
            XCTAssertEqual(notice.party, "NEW SHOP", body)
            XCTAssertEqual(notice.cents, 1_250, body)
            XCTAssertEqual(notice.kind, "payment", body)
            XCTAssertEqual(notice.status, "pending", body)
            XCTAssertTrue(ledger.expenses.isEmpty, body)
            XCTAssertEqual(ledger.bankBalance(account), 100_000, body)
            _ = try ledger.receiveTNG(body: body, title: "Transaction", date: day.addingTimeInterval(30), eventID: nil, sourceApp: "CIMB")
            XCTAssertEqual(ledger.tngNotices.count, 1, body)
            // An older version kept it without its shop.
            var old = ledger
            old.tngNotices = [TNGNotice(id: "old", body: body, title: "Transaction", date: day, usesReceivedDate: true, kind: "unknown", status: "pending", cents: nil, party: nil, sourceBank: "CIMB")]
            XCTAssertEqual(old.readUnclearNotices(), 1, body)
            XCTAssertEqual(old.tngNotices.first?.party, "NEW SHOP", body)
            XCTAssertEqual(old.readUnclearNotices(), 0, body)
            try ledger.confirmTNGExpense(id: notice.id, merchant: "NEW SHOP", cents: 1_250, date: day, category: "购物")
            XCTAssertEqual(ledger.bankBalance(account), 98_750, body)
            _ = try ledger.validated()
        }
        for body in ["RM100.00 was debited from your account", "Transfer of RM50 to ALI", "Reload RM50 at KIOSK", "Your order of RM12.50 is ready"] {
            XCTAssertNil(PaymentWords.hint(title: "", body: body), body)
        }
    }

    /// The card tap comes from Apple Pay and from the bank, which writes the shop's name longer.
    func testApplePayAndTheBankTellOfOnePayment() throws {
        let day = Date(timeIntervalSince1970: (Date().timeIntervalSince1970 - 7_200).rounded())
        let body = "RM12.50 paid at MR DIY (KK)-ITP using your Main Account."
        var first = Ledger()
        XCTAssertTrue(try first.addPayment(amount: 12.5, merchant: "MR DIY", currency: "MYR", date: day, eventID: nil))
        _ = try first.receiveTNG(body: body, title: "Card payment completed 👍", date: day.addingTimeInterval(8), eventID: nil)
        XCTAssertEqual(first.expenses.count, 1)
        XCTAssertEqual(first.tngNotices.first?.resolution, "duplicate", "It doesn't wait as well")
        XCTAssertEqual(first.tngNotices.first?.relatedRecordID, first.expenses.first?.id)
        XCTAssertTrue(LedgerNavigationIndex(ledger: first).reviewItems.isEmpty)
        // A second coffee is a second payment.
        XCTAssertTrue(try first.addPayment(amount: 12.5, merchant: "MR DIY", currency: "MYR", date: day.addingTimeInterval(60), eventID: "second"))
        _ = try first.receiveTNG(body: body, title: "Card payment completed", date: day.addingTimeInterval(400), eventID: nil)
        XCTAssertEqual(first.expenses.count, 3, "Too long after to be the same")
        // Taken apart by hand, it stays apart.
        let joined = try XCTUnwrap(first.tngNotices.first?.id)
        try first.reopenResolvedNotice(id: joined)
        _ = first.readUnclearNotices()
        XCTAssertEqual(first.tngNotices.first?.status, "pending")
        var second = Ledger()
        _ = try second.receiveTNG(body: body, title: "Card payment completed 👍", date: day, eventID: nil)
        XCTAssertFalse(try second.addPayment(amount: 12.5, merchant: "MR DIY", currency: "MYR", date: day.addingTimeInterval(8), eventID: nil))
        XCTAssertEqual(second.expenses.count, 1)
        XCTAssertTrue(LedgerNavigationIndex(ledger: second).reviewItems.isEmpty)
        // Waiting since an older version, it joins when the app opens; the bank's account goes to the entry.
        let bank = BankAccount(name: "Ryt", openingCents: 10_000, openingDate: day.addingTimeInterval(-86_400), institution: "Ryt Bank", automaticSource: "Ryt Bank")
        var old = Ledger(expenses: [Expense(merchant: "MR DIY", cents: 1_250, date: day, source: "Apple Pay")])
        old.bankAccounts = [bank]
        old.tngNotices = [TNGNotice(bankAccountID: bank.id, id: "old", body: body, title: "Card payment completed 👍", date: day.addingTimeInterval(8), usesReceivedDate: true, kind: "payment", status: "pending", cents: 1_250, party: "MR DIY (KK)-ITP", possibleDuplicate: true, sourceBank: "Ryt Bank")]
        XCTAssertEqual(old.readUnclearNotices(), 1)
        XCTAssertEqual(old.expenses.first?.bankAccountID, bank.id)
        XCTAssertEqual(old.bankBalance(bank), 8_750)
        XCTAssertEqual(old.readUnclearNotices(), 0)
        _ = try old.validated()
        XCTAssertFalse(sameShop("MR DIY", "MR DIYA CAFE"))
        XCTAssertFalse(sameShop("KFC", "KFC2 TOWN"))
    }

    func testACardNumberFindsItsAccountWithoutTheBanksName() throws {
        let day = Date(timeIntervalSince1970: (Date().timeIntervalSince1970 - 7_200).rounded())
        let one = BankAccount(name: "CIMB", openingCents: 10_000, openingDate: day.addingTimeInterval(-86_400), institution: "CIMB", automaticSource: "CIMB", automaticSuffix: "1234")
        let two = BankAccount(name: "UOB", openingCents: 10_000, openingDate: day.addingTimeInterval(-86_400), institution: "UOB", automaticSource: "UOB", automaticSuffix: "5678")
        var ledger = Ledger()
        ledger.bankAccounts = [one, two]
        _ = try ledger.receiveTNG(body: "You have spent RM12.50 at SHOP with your debit card ending 5678.", date: day, eventID: nil)
        XCTAssertEqual(ledger.expenses.first?.bankAccountID, two.id)
        XCTAssertNil(ledger.automaticBankAccount(source: "银行 / TNG", suffix: "9999"))
        XCTAssertNil(ledger.automaticBankAccount(source: "银行 / TNG", suffix: nil))
    }

    private static let dollars = "Your card ending 5678 has been debited with USD21.60 at SHOP* ONLINE SUB. Please call us, if you did not make this transaction."

    /// A card payment in dollars, from a bank that never says its name.
    func testACardPaymentInAnotherCurrencyIsFilledInAndWaits() throws {
        let day = Date(timeIntervalSince1970: (Date().timeIntervalSince1970 - 7_200).rounded())
        let bank = BankAccount(name: "Hong Leong", openingCents: 100_000, openingDate: day.addingTimeInterval(-86_400), institution: "Hong Leong Bank", automaticSource: "Hong Leong", automaticSuffix: "1111")
        var ledger = Ledger()
        ledger.bankAccounts = [bank]
        ledger.rates["USD"] = RateQuote(value: Decimal(string: "4.10")!, date: day, source: "Test")
        for source in [nil, "银行 / TNG", "Hong Leong"] as [String?] {
            var copy = ledger
            _ = try copy.receiveTNG(body: Self.dollars, title: "Transaction Notice", date: day, eventID: nil, sourceApp: source)
            let notice = try XCTUnwrap(copy.tngNotices.first)
            XCTAssertEqual(notice.provider, "Hong Leong")
            XCTAssertEqual(notice.party, "SHOP* ONLINE SUB")
            XCTAssertEqual(notice.cardSuffix, "5678")
            XCTAssertEqual(notice.foreign, PaymentWords.Foreign(code: "USD", minor: 2_160))
            XCTAssertEqual(notice.writtenAmount, Currency.display(2_160, "USD"))
            XCTAssertEqual(notice.kind, "payment")
            XCTAssertEqual(notice.status, "pending", "The bank's own ringgit amount isn't known")
            XCTAssertEqual(notice.bankAccountID, bank.id, "The digits are the card's, not the account's")
            XCTAssertEqual(try copy.foreignAmount(of: notice)?.myrCents(), 8_856)
            XCTAssertTrue(copy.expenses.isEmpty)
            XCTAssertEqual(copy.bankBalance(bank), 100_000)
            _ = try copy.validated()
        }
        // One an older version kept unread.
        var old = ledger
        old.tngNotices = [TNGNotice(id: "old", body: Self.dollars, title: "Transaction Notice", date: day, usesReceivedDate: true, kind: "unknown", status: "pending", cents: nil, party: nil, sourceBank: "银行 / TNG")]
        XCTAssertEqual(old.readUnclearNotices(), 1)
        XCTAssertEqual(old.tngNotices.first?.provider, "Hong Leong")
        XCTAssertEqual(old.tngNotices.first?.party, "SHOP* ONLINE SUB")
        XCTAssertEqual(old.tngNotices.first?.bankAccountID, bank.id)
        XCTAssertEqual(old.readUnclearNotices(), 0)
        // In ringgit the same words are a clear payment.
        var ringgit = ledger
        _ = try ringgit.receiveTNG(body: Self.dollars.replacingOccurrences(of: "USD", with: "RM"), title: "Transaction Notice", date: day, eventID: nil)
        XCTAssertEqual(ringgit.expenses.first?.merchant, "SHOP* ONLINE SUB")
        XCTAssertEqual(ringgit.expenses.first?.bankAccountID, bank.id)
        XCTAssertEqual(ringgit.bankBalance(bank), 97_840)
    }

    func testACardChosenOnceIsRemembered() throws {
        let day = Date(timeIntervalSince1970: (Date().timeIntervalSince1970 - 7_200).rounded())
        let start: Date = day.addingTimeInterval(-86_400)
        let savings = BankAccount(name: "Savings", openingCents: 50_000, openingDate: start, institution: "CIMB", automaticSource: "CIMB", automaticSuffix: "1111")
        let credit = BankAccount(name: "Visa", openingCents: 0, openingDate: start, institution: "CIMB", automaticSource: "CIMB", automaticSuffix: "2222")
        var ledger = Ledger()
        ledger.bankAccounts = [savings, credit]
        func words(_ shop: String) -> String { "Your card ending 5678 was used at \(shop) for RM12.50, thank you for shopping." }
        for (i, shop) in ["KEDAI SATU", "KEDAI DUA"].enumerated() {
            ledger.tngNotices.append(TNGNotice(id: shop, body: words(shop), title: "", date: day.addingTimeInterval(Double(i)), usesReceivedDate: true, kind: "payment", status: "pending", cents: 1_250, party: shop, sourceBank: "CIMB", accountSuffix: "5678"))
        }
        XCTAssertNil(ledger.automaticBankAccount(for: ledger.tngNotices[0]), "Two accounts at the bank: nobody can tell yet")
        try ledger.assignNoticeAccount(id: "KEDAI SATU", accountID: credit.id)
        ledger.rememberCard(of: ledger.tngNotices[0], accountID: credit.id)
        XCTAssertEqual(ledger.bankAccounts[1].cardSuffixes, ["5678"])
        XCTAssertEqual(ledger.tngNotices[1].bankAccountID, credit.id, "What waited with the same card follows")
        XCTAssertEqual(ledger.automaticBankAccount(source: "银行 / TNG", suffix: "5678"), credit.id)
        XCTAssertEqual(ledger.automaticBankAccount(source: "Grab Card", suffix: "5678"), credit.id)
        XCTAssertNil(ledger.automaticBankAccount(source: "Apple Pay", suffix: "5678"))
        // A card belongs to one account: choosing another moves it.
        ledger.rememberCard(of: ledger.tngNotices[0], accountID: savings.id)
        XCTAssertEqual(ledger.bankAccounts[0].cardSuffixes, ["5678"])
        XCTAssertNil(ledger.bankAccounts[1].cardSuffixes)
        // An account's own number isn't a card.
        ledger.tngNotices[0].body = "RM5.00 left your account ending 5678."
        ledger.rememberCard(of: ledger.tngNotices[0], accountID: credit.id)
        XCTAssertNil(ledger.bankAccounts[1].cardSuffixes)
        let restored = try LocalStore.decode(LocalStore.encode(ledger))
        XCTAssertEqual(restored.bankAccounts[0].cardSuffixes, ["5678"])
        ledger.bankAccounts[0].cardSuffixes = ["56789"]
        XCTAssertThrowsError(try ledger.validateBankAccounts())
    }

    func testACreditCardIsNotTakenForTheSavingsAccount() throws {
        let day = Date(timeIntervalSince1970: (Date().timeIntervalSince1970 - 7_200).rounded())
        var bank = BankAccount(name: "CIMB", openingCents: 50_000, openingDate: day.addingTimeInterval(-86_400), institution: "CIMB", automaticSource: "CIMB", automaticSuffix: "1111")
        var ledger = Ledger()
        ledger.bankAccounts = [bank]
        XCTAssertEqual(ledger.automaticBankAccount(source: "CIMB", suffix: "5678", words: "your debit card ending 5678"), bank.id)
        XCTAssertNil(ledger.automaticBankAccount(source: "CIMB", suffix: "5678", words: "your credit card ending 5678"))
        XCTAssertNil(ledger.automaticBankAccount(source: "CIMB", suffix: "5678", words: "your account ending 5678"))
        bank.cardSuffixes = ["3333"]
        ledger.bankAccounts = [bank]
        XCTAssertNil(ledger.automaticBankAccount(source: "CIMB", suffix: "5678", words: "your debit card ending 5678"), "Its cards are listed, and this isn't one")
        XCTAssertEqual(ledger.automaticBankAccount(source: "CIMB", suffix: "3333", words: "your credit card ending 3333"), bank.id)
    }

    func testAmountsInOtherCurrenciesAreRead() {
        for (words, code, minor) in [("debited with USD21.60 at SHOP.", "USD", 2_160), ("S$1,234.50 at SHOP", "SGD", 123_450), ("You spent 1200 JPY at SHOP", "JPY", 1_200),
                                     ("US$ 5 at SHOP", "USD", 500), ("€9.99 at SHOP", "EUR", 999)] {
            XCTAssertEqual(PaymentWords.foreign(words), PaymentWords.Foreign(code: code, minor: minor), words)
        }
        for words in ["$21.60 at SHOP", "USD21.60 (RM95.20) at SHOP", "USD21.60 or EUR20.00", "RM21.60 at SHOP", "Rp 150.000 at SHOP"] { XCTAssertNil(PaymentWords.foreign(words), words) }
        XCTAssertEqual(singleNotificationAmount("A purchase of RM12.50."), 1_250)
    }

    /// Words no rule knows are read by the AI, and only what the notice itself says is kept.
    func testAIReadsWhatNoRuleKnows() throws {
        func answer(kind: String = "payment", amount: String = "12.50", currency: String = "MYR", party: String) -> BankNotificationAnalysis {
            BankNotificationAnalysis(kind: kind, amount: amount, currency: currency, party: party, accountSuffix: "", transferPeer: "", evidence: "", completed: true)
        }
        let day = Date(timeIntervalSince1970: (Date().timeIntervalSince1970 - 7_200).rounded())
        let body = "Swoosh! KEDAI ALI just got RM12.50 off your card ending 5678. Balance: RM900.00"
        var ledger = Ledger()
        _ = try ledger.receiveTNG(body: body, title: "Ding", date: day, eventID: nil, analysis: answer(party: "Kedai Ali"))
        let notice = try XCTUnwrap(ledger.tngNotices.first)
        XCTAssertEqual(notice.party, "KEDAI ALI")
        XCTAssertEqual(notice.cents, 1_250)
        XCTAssertEqual(notice.cardSuffix, "5678")
        XCTAssertEqual(notice.kind, "payment")
        XCTAssertEqual(notice.status, "pending")
        XCTAssertNotNil(notice.aiSuggestion)
        XCTAssertTrue(ledger.expenses.isEmpty)
        _ = try ledger.validated()
        XCTAssertFalse(isPromotionalNotification(body, title: ""))
        XCTAssertTrue(isPromotionalNotification("RM12.50 off your next order at KEDAI ALI", title: ""))
        XCTAssertTrue(isPromotionalNotification("RM12.50 off your card payment at KEDAI ALI", title: ""))
        XCTAssertNil(answer(party: "INVENTED").seen(body: body, title: ""))
        XCTAssertNil(answer(party: "KEDAI").seen(body: "Swoosh! KEDAIKU just got RM12.50 off your card.", title: ""), "Half a name")
        XCTAssertNil(answer(kind: "incoming", party: "KEDAI ALI").seen(body: body, title: ""), "Nothing says money came in")
        XCTAssertNil(answer(party: "KEDAI ALI").seen(body: "KEDAI ALI tried to take RM12.50 off your card, which was declined.", title: ""))
        XCTAssertEqual(answer(amount: "99.00", party: "KEDAI ALI").seen(body: body, title: "")?.hint.cents, 1_250, "The printed amount counts")
        // One that was waiting already.
        var old = Ledger()
        old.tngNotices = [TNGNotice(id: "old", body: body, title: "Ding", date: day, usesReceivedDate: true, kind: "unknown", status: "pending", cents: nil, party: nil, sourceBank: "银行 / TNG")]
        XCTAssertEqual(old.takeAnalyses(["old": answer(party: "KEDAI ALI")]), 1)
        XCTAssertEqual(old.takeAnalyses(["old": answer(party: "KEDAI ALI")]), 0)
        XCTAssertEqual(old.tngNotices.first?.party, "KEDAI ALI")
    }

    /// A notice an older version couldn't read becomes a clear payment, which still waits for the person.
    func testAnUnclearNoticeIsReadAgainOnce() throws {
        let words = DateFormatter()
        words.locale = Locale(identifier: "en_US_POSIX"); words.timeZone = TimeZone(identifier: "Asia/Kuala_Lumpur"); words.dateFormat = "d/M/yyyy, h:mm a"
        let day = Date().addingTimeInterval(-7_200)
        var (ledger, bank) = cashBank(day)
        let body = "You've paid RM18.00 to BP HEALTHCARE on \(words.string(from: day)) (GMT+8) using your Main Account."
        ledger.tngNotices = [TNGNotice(id: "old", body: body, title: "Nice! Payment successful!", date: day, usesReceivedDate: true, kind: "unknown", status: "pending", cents: nil, party: nil)]
        XCTAssertEqual(ledger.readUnclearNotices(), 1)
        let notice = try XCTUnwrap(ledger.tngNotices.first)
        XCTAssertEqual(notice.id, "old")
        XCTAssertEqual(notice.kind, "payment")
        XCTAssertEqual(notice.party, "BP HEALTHCARE")
        XCTAssertEqual(notice.cents, 1_800)
        XCTAssertEqual(notice.bankAccountID, bank.id)
        XCTAssertEqual(notice.status, "pending")
        XCTAssertTrue(ledger.expenses.isEmpty)
        XCTAssertEqual(ledger.bankBalance(bank), 100_000, "Nothing moves before it is confirmed")
        XCTAssertEqual(ledger.readUnclearNotices(), 0)
        _ = try ledger.validated()
    }

    private static let rhbOut = "You've paid LEE MEI LING/****0065 MYR 100.00 via DuitNow on 2/1/2027 12:39:53 PM."

    func testRHBPaymentsByDuitNowAreRead() throws {
        for (heading, source) in [("Payment Successful", nil), ("", nil), ("Payment Successful", "RHB"), ("Payment Successful", "银行 / TNG")] as [(String, String?)] {
            let read = try XCTUnwrap(parseFinancialNotification(Self.rhbOut, title: heading, sourceApp: source), heading)
            XCTAssertEqual(read.sourceBank, "RHB")
            XCTAssertEqual(read.kind, "transfer", "To an account: what it was for is asked")
            XCTAssertEqual(read.cents, 10_000)
            XCTAssertEqual(read.party, "LEE MEI LING")
            XCTAssertNil(read.accountSuffix, "0065 is the account it went to, not the one it left")
            XCTAssertEqual(read.transactionDate, ISO8601DateFormatter().date(from: "2027-01-02T04:39:53Z"))
        }
        let shop = try XCTUnwrap(parseFinancialNotification("You've paid KEDAI ALI MYR 8.50 via DuitNow QR on 02/01/2027 09:05:07 AM.", title: "Payment Successful"))
        XCTAssertEqual(shop.kind, "payment")
        XCTAssertEqual(shop.party, "KEDAI ALI")
        XCTAssertEqual(shop.transactionDate, ISO8601DateFormatter().date(from: "2027-01-02T01:05:07Z"))
        XCTAssertNil(parseFinancialNotification(Self.rhbOut, title: "Payment Successful", sourceApp: "CIMB"), "Another bank's name is a contradiction")
    }

    /// RHB and TNG, and the two notices of RM100 that went from one to the other.
    private func twoBanks(_ day: Date) -> (ledger: Ledger, rhb: BankAccount, tng: BankAccount, out: String) {
        let start: Date = day.addingTimeInterval(-86_400)
        let rhb = BankAccount(name: "RHB Bank", openingCents: 50_000, openingDate: start, institution: "RHB Bank", automaticSource: "RHB")
        let tng = BankAccount(name: "TNG", openingCents: 1_000, openingDate: start, institution: "TNG eWallet", automaticSource: "TNG")
        var ledger = Ledger()
        ledger.bankAccounts = [rhb, tng]
        let words = DateFormatter()
        words.locale = Locale(identifier: "en_US_POSIX"); words.timeZone = TimeZone(identifier: "Asia/Kuala_Lumpur"); words.dateFormat = "d/M/yyyy h:mm:ss a"
        return (ledger, rhb, tng, "You've paid LEE MEI LING/****0065 MYR 100.00 via DuitNow on \(words.string(from: day)).")
    }

    func testTheSecondBanksNoticeJoinsATransferAlreadyConfirmed() throws {
        let day = Date(timeIntervalSince1970: (Date().timeIntervalSince1970 - 7_200).rounded())
        var (ledger, rhb, tng, out) = twoBanks(day)
        _ = try ledger.receiveTNG(body: "LEE MEI LING has transferred RM100.00 to you.", title: "You've received money", date: day.addingTimeInterval(5), eventID: nil)
        let first = try XCTUnwrap(ledger.tngNotices.first)
        XCTAssertEqual(first.kind, "incoming")
        try ledger.resolveOwnAccountTransfer(noticeIDs: [first.id], fromAccountID: rhb.id, toAccountID: tng.id, cents: 10_000, date: first.date)
        // Arriving afterwards, it links by itself.
        var later = ledger
        _ = try later.receiveTNG(body: out, title: "Payment Successful", date: day, eventID: nil)
        XCTAssertEqual(later.bankTransfers.count, 1)
        XCTAssertEqual(later.bankTransfers.first?.noticeIDs?.count, 2)
        // Kept unclear by an older version, it links when it is read again.
        var old = ledger
        old.tngNotices.append(TNGNotice(id: "old", body: out, title: "Payment Successful", date: day, usesReceivedDate: true, kind: "unknown", status: "pending", cents: 10_000, party: nil, sourceBank: "银行 / TNG"))
        // Before that, or with words nobody knows, the page finds the transfer and a tap joins it.
        var tapped = old
        let match = try XCTUnwrap(tapped.transferMatch(for: try XCTUnwrap(tapped.tngNotices.last)))
        XCTAssertFalse(match.incoming)
        XCTAssertEqual(match.transfer?.id, ledger.bankTransfers.first?.id)
        try tapped.linkTransferMatch(match, noticeID: "old")
        XCTAssertEqual(old.readUnclearNotices(), 1)
        for done in [later, old, tapped] {
            XCTAssertEqual(done.bankBalance(rhb), 40_000, "Counted once")
            XCTAssertEqual(done.bankBalance(tng), 11_000, "Counted once")
            XCTAssertTrue(done.tngNotices.allSatisfy { $0.resolution == "ownTransfer" })
            XCTAssertTrue(done.expenses.isEmpty)
            _ = try done.validated()
        }
    }

    func testTwoWaitingNoticesOfOneTransferAreJoinedTogether() throws {
        let day = Date(timeIntervalSince1970: (Date().timeIntervalSince1970 - 7_200).rounded())
        var (ledger, rhb, tng, out) = twoBanks(day)
        _ = try ledger.receiveTNG(body: out, title: "Payment Successful", date: day, eventID: nil)
        _ = try ledger.receiveTNG(body: "LEE MEI LING has transferred RM100.00 to you.", title: "You've received money", date: day.addingTimeInterval(5), eventID: nil)
        XCTAssertTrue(ledger.bankTransfers.isEmpty, "Two notices are only ever a question")
        let notice = try XCTUnwrap(ledger.tngNotices.last)
        let match = try XCTUnwrap(ledger.transferMatch(for: notice))
        XCTAssertTrue(match.incoming)
        XCTAssertNil(match.transfer)
        try ledger.linkTransferMatch(match, noticeID: notice.id)
        XCTAssertEqual(ledger.bankTransfers.count, 1)
        XCTAssertEqual(ledger.bankBalance(rhb), 40_000)
        XCTAssertEqual(ledger.bankBalance(tng), 11_000)
        XCTAssertTrue(ledger.tngNotices.allSatisfy { $0.resolution == "ownTransfer" })
    }

    func testOnlyTheSameMoneyIsOfferedAsTheOtherHalf() throws {
        let day = Date(timeIntervalSince1970: (Date().timeIntervalSince1970 - 7_200).rounded())
        let (ledger, rhb, tng, _) = twoBanks(day)
        func notice(_ id: String, _ kind: String, _ account: String?, _ cents: Int, _ minutes: Double) -> TNGNotice {
            TNGNotice(bankAccountID: account, id: id, body: id, title: "", date: day.addingTimeInterval(minutes * 60), usesReceivedDate: false, kind: kind, status: "pending", cents: cents, party: "Me")
        }
        let out = notice("out", "transfer", rhb.id, 10_000, 0)
        func offered(_ others: [TNGNotice]) -> String? {
            var copy = ledger
            copy.tngNotices = [out] + others
            return copy.transferMatch(for: out)?.notice?.id
        }
        XCTAssertEqual(offered([notice("in", "incoming", tng.id, 10_000, 2)]), "in")
        XCTAssertEqual(offered([notice("unclear", "unknown", nil, 10_000, 2)]), "unclear")
        XCTAssertNil(offered([notice("other amount", "incoming", tng.id, 9_999, 2)]))
        XCTAssertEqual(offered([notice("slow bank", "incoming", tng.id, 10_000, 26 * 60)]), "slow bank", "Some banks take a day or two")
        XCTAssertNil(offered([notice("too late", "incoming", tng.id, 10_000, 4 * 24 * 60)]))
        XCTAssertNil(offered([notice("arrived before it left", "incoming", tng.id, 10_000, -45)]))
        var stranger = notice("somebody else, later", "incoming", tng.id, 10_000, 45)
        stranger.party = "TAN WEI LING"
        XCTAssertNil(offered([stranger]))
        stranger.date = day.addingTimeInterval(120)
        XCTAssertEqual(offered([stranger, notice("mine", "incoming", tng.id, 10_000, 3)]), "mine", "The same name decides between two")
        XCTAssertNil(offered([notice("same bank", "incoming", rhb.id, 10_000, 2)]))
        XCTAssertEqual(offered([notice("b", "incoming", tng.id, 10_000, 9), notice("a", "incoming", tng.id, 10_000, 2)]), "a", "The same amount twice: the nearest, and the sums are right either way")
        XCTAssertNil(offered([notice("a", "incoming", tng.id, 10_000, 2), notice("c", "incoming", nil, 10_000, 3)]), "Two places it could have gone: the person chooses in the form")
        // Typed in by hand with a rough time.
        for hours in [-5.0, 5.0] {
            var typed = ledger
            typed.tngNotices = [out]
            typed.bankTransfers = [BankTransfer(id: "typed", fromAccountID: rhb.id, toAccountID: tng.id, cents: 10_000, date: day.addingTimeInterval(hours * 3_600))]
            XCTAssertEqual(typed.transferMatch(for: out)?.transfer?.id, "typed")
        }
        var income = ledger
        var received = notice("salary", "incoming", tng.id, 10_000, 2)
        received.status = "income"
        income.tngNotices = [out, received]
        XCTAssertNil(income.transferMatch(for: out))
        XCTAssertEqual(income.incomeOfTheSameMoney(out)?.id, "salary")
    }

    /// A bank that says "paid" is recorded as spending; when the money then shows up in the other account, it was a transfer.
    func testAPaymentRecordedAsSpendingCanStillBeHalfOfATransfer() throws {
        let day = Date(timeIntervalSince1970: (Date().timeIntervalSince1970 - 7_200).rounded())
        for outFirst in [true, false] {
            var (ledger, rhb, tng, _) = twoBanks(day)
            func out(_ ledger: inout Ledger, to name: String) throws {
                _ = try ledger.receiveTNG(body: "You have paid RM100.00 to \(name).", title: "Payment", date: day, eventID: nil, sourceApp: "RHB")
            }
            if outFirst { try out(&ledger, to: "LEE MEI LING") }
            _ = try ledger.receiveTNG(body: "LEE MEI LING has transferred RM100.00 to you.", title: "You've received money", date: day.addingTimeInterval(5), eventID: nil)
            if !outFirst { try out(&ledger, to: "LEE MEI LING") }
            XCTAssertEqual(ledger.expenses.count, 1)
            // Both pages find the other half.
            for notice in ledger.tngNotices {
                var copy = ledger
                let match = try XCTUnwrap(copy.transferMatch(for: notice), notice.kind)
                try copy.linkTransferMatch(match, noticeID: notice.id)
                XCTAssertTrue(copy.expenses.isEmpty, "It is no longer spending")
                XCTAssertEqual(copy.bankTransfers.count, 1)
                XCTAssertEqual(copy.bankBalance(rhb), 40_000)
                XCTAssertEqual(copy.bankBalance(tng), 11_000)
                _ = try copy.validated()
            }
        }
        // A shop and somebody else's money of the same amount have nothing to do with each other.
        var (ledger, _, _, _) = twoBanks(day)
        _ = try ledger.receiveTNG(body: "You have paid RM100.00 to KEDAI ALI.", title: "Payment", date: day, eventID: nil, sourceApp: "RHB")
        _ = try ledger.receiveTNG(body: "LEE MEI LING has transferred RM100.00 to you.", title: "You've received money", date: day.addingTimeInterval(5), eventID: nil)
        for notice in ledger.tngNotices { XCTAssertNil(ledger.transferMatch(for: notice), notice.body) }
    }

    /// Confirmed once as one's own, the next transfer in that name joins by itself, whichever bank speaks first.
    func testTransfersInANameConfirmedBeforeJoinByThemselves() throws {
        let day = Date(timeIntervalSince1970: (Date().timeIntervalSince1970 - 7_200).rounded())
        for outFirst in [true, false] {
            var (ledger, rhb, tng, out) = twoBanks(day)
            let arrived = "LEE MEI LING has transferred RM100.00 to you."
            _ = try ledger.receiveTNG(body: arrived, title: "You've received money", date: day.addingTimeInterval(-3_600), eventID: nil)
            let first = try XCTUnwrap(ledger.tngNotices.last)
            try ledger.resolveOwnAccountTransfer(noticeIDs: [first.id], fromAccountID: rhb.id, toAccountID: tng.id, cents: 10_000, date: first.date)
            if outFirst { _ = try ledger.receiveTNG(body: out, title: "Payment Successful", date: day, eventID: nil) }
            _ = try ledger.receiveTNG(body: arrived, title: "You've received money", date: day.addingTimeInterval(5), eventID: nil)
            if !outFirst { _ = try ledger.receiveTNG(body: out, title: "Payment Successful", date: day, eventID: nil) }
            XCTAssertEqual(ledger.bankTransfers.count, 2)
            XCTAssertEqual(ledger.bankTransfers.last?.noticeIDs?.count, 2)
            XCTAssertEqual(ledger.bankBalance(rhb), 30_000)
            XCTAssertEqual(ledger.bankBalance(tng), 21_000)
            XCTAssertTrue(ledger.tngNotices.allSatisfy { $0.resolution == "ownTransfer" })
            // Undone, both wait again and nothing stays counted.
            try ledger.deleteBankTransfer(try XCTUnwrap(ledger.bankTransfers.last))
            XCTAssertEqual(ledger.bankBalance(rhb), 40_000)
            XCTAssertEqual(ledger.bankBalance(tng), 11_000)
        }
    }

    /// Typed in by hand, before or after the banks' notices: one transfer either way, whatever words the banks use.
    func testATransferTypedInByHandTakesBothBanksNotices() throws {
        let day = Date(timeIntervalSince1970: (Date().timeIntervalSince1970 - 7_200).rounded())
        let start: Date = day.addingTimeInterval(-86_400)
        let pairs: [(from: String, out: String, to: String, into: String)] = [
            ("CIMB", "You have transferred RM100.00 to LEE MEI LING.", "Maybank", "You have received RM100.00 from LEE MEI LING."),
            ("Public Bank", "RM100.00 was debited from your account. Available balance RM400.00", "Hong Leong", "RM100.00 has been credited to your account. Available balance RM110.00"),
            ("Bank Islam", "Pindahan RM100.00 kepada LEE MEI LING telah diproses daripada akaun anda", "GXBank", "RM100.00 telah dikreditkan ke akaun anda")
        ]
        for pair in pairs {
            for typedFirst in [true, false] {
                let from = BankAccount(name: pair.from, openingCents: 50_000, openingDate: start, institution: pair.from, automaticSource: pair.from)
                let to = BankAccount(name: pair.to, openingCents: 1_000, openingDate: start, institution: pair.to, automaticSource: pair.to)
                var ledger = Ledger()
                ledger.bankAccounts = [from, to]
                let typed = BankTransfer(fromAccountID: from.id, toAccountID: to.id, cents: 10_000, date: day)
                func type() throws { try ledger.saveBankTransfer(typed, replacing: nil); ledger.joinWaitingNotices(to: typed.id) }
                if typedFirst { try type() }
                _ = try ledger.receiveTNG(body: pair.out, date: day.addingTimeInterval(20), eventID: nil, sourceApp: pair.from)
                _ = try ledger.receiveTNG(body: pair.into, date: day.addingTimeInterval(40), eventID: nil, sourceApp: pair.to)
                XCTAssertEqual(ledger.tngNotices.count, 2, pair.from)
                if !typedFirst { try type() }
                XCTAssertEqual(ledger.bankTransfers.count, 1, pair.from)
                XCTAssertEqual(ledger.bankTransfers.first?.noticeIDs?.count, 2, "\(pair.from), typed first: \(typedFirst)")
                XCTAssertEqual(ledger.bankBalance(from), 40_000, pair.from)
                XCTAssertEqual(ledger.bankBalance(to), 11_000, pair.to)
                XCTAssertTrue(ledger.expenses.isEmpty && ledger.incomes.isEmpty)
                _ = try ledger.validated()
            }
        }
    }

    /// Two notices nobody knows the words of, each with the balance left: the shared amount and the direction are enough to ask.
    func testUnclearNoticesWithABalanceStillFindEachOther() throws {
        let day = Date(timeIntervalSince1970: (Date().timeIntervalSince1970 - 7_200).rounded())
        var (ledger, rhb, tng, _) = twoBanks(day)
        _ = try ledger.receiveTNG(body: "RM100.00 was debited from your account. Available balance RM400.00", date: day, eventID: nil, sourceApp: "RHB")
        _ = try ledger.receiveTNG(body: "RM100.00 has been credited to your wallet. Balance RM110.00", date: day.addingTimeInterval(9), eventID: nil, sourceApp: "TNG")
        XCTAssertEqual(ledger.tngNotices.map(\.kind), ["unknown", "unknown"])
        for notice in ledger.tngNotices {
            var copy = ledger
            let match = try XCTUnwrap(copy.transferMatch(for: notice), notice.body)
            XCTAssertEqual(match.cents, 10_000)
            try copy.linkTransferMatch(match, noticeID: notice.id)
            XCTAssertEqual(copy.bankBalance(rhb), 40_000)
            XCTAssertEqual(copy.bankBalance(tng), 11_000)
        }
    }

    /// Cash is there for the choosing: as the account money goes into, and as either side of a transfer.
    func testCashCanReceiveMoneyAndBeHalfOfATransfer() throws {
        let day = Date().addingTimeInterval(-7_200)
        let bank = BankAccount(name: "RHB Bank", openingCents: 50_000, openingDate: day.addingTimeInterval(-86_400), institution: "RHB Bank", automaticSource: "RHB")
        var ledger = Ledger()
        XCTAssertFalse(ledger.canTransfer)
        ledger.bankAccounts = [bank]
        XCTAssertTrue(ledger.canTransfer, "One bank account and the pocket are two places")
        let cash: String = ledger.addCash()
        XCTAssertEqual(ledger.addCash(), cash, "Only one is ever made")
        XCTAssertEqual(ledger.bankAccounts.count, 2)
        func balance(_ id: String) -> Int { ledger.bankAccounts.first { $0.id == id }.map { ledger.bankBalance($0) } ?? -1 }
        XCTAssertEqual(balance(cash), 0)
        let handed: String = try ledger.addManualReceipt(id: "handed-over", sender: "Amy", cents: 5_000, date: day, accountID: cash)
        XCTAssertEqual(balance(cash), 0, "Nothing counts before it is said what it was")
        try ledger.allocateReceipt(id: handed, parts: IncomingSplit(parts: [ReceiptPartDraft(purpose: "credit", amount: "10", person: "Amy")]).receiptParts(total: 5_000), date: day)
        XCTAssertEqual(balance(cash), 5_000)
        XCTAssertEqual(balance(bank.id), 50_000)
        // RM80 paid into the bank out of a pocket known to hold RM50: the rest was cash never noted down.
        let paidIn = BankTransfer(fromAccountID: cash, toAccountID: bank.id, cents: 8_000, date: day.addingTimeInterval(60))
        try ledger.saveBankTransfer(paidIn, replacing: nil)
        try ledger.keepCashPossible(after: paidIn)
        XCTAssertEqual(balance(cash), 0)
        XCTAssertEqual(balance(bank.id), 58_000)
        XCTAssertEqual(ledger.netWorth().liabilities, 1_000, "Only the RM10 kept for Amy")
        XCTAssertTrue(ledger.expenses.isEmpty)
        _ = try ledger.validated()
    }

    func testWordsOnlySayWhichWayTheMoneyWent() {
        for text in ["RM50 has been credited to your account", "ALI sent RM50.00 to you", "You have received RM50", "RM50 telah dikreditkan ke akaun anda", "您的账户收到 RM50"] {
            XCTAssertEqual(transferDirection(text), true, text)
        }
        for text in ["RM50 was debited from your account", "You've transferred RM50.00 to ALI", "Transfer of RM50.00 to ALI was done", "Your transfer to ALI has been received by the bank", "RM50 telah dipindahkan kepada ALI", "从账户转出 RM50"] {
            XCTAssertEqual(transferDirection(text), false, text)
        }
        for text in ["RM50 DuitNow completed", "Your payment of RM50 has been received"] { XCTAssertNil(transferDirection(text), text) }
        XCTAssertEqual(notificationAmounts("RM100.00 in. Balance RM1,234.50"), [10_000, 123_450])
        XCTAssertEqual(samePersonName("LEE MEI LING", "Mei Ling Lee"), true)
        XCTAssertEqual(samePersonName("LEE MEI LING BINTI", "LEE MEI LING BINTI ABDUL"), true)
        XCTAssertEqual(samePersonName("LEE MEI LING", "TAN WEI LING"), false)
        for other in ["", nil, "LEE***", "Maybank"] as [String?] { XCTAssertNil(samePersonName("LEE MEI LING", other)) }
    }

    func testCashMachineWordsOnlyEverAskAQuestion() throws {
        for text in ["ATM withdrawal of RM200.00 from account 1234", "RM200.00 was withdrawn from your account", "Pengeluaran tunai RM200.00 berjaya"] {
            XCTAssertEqual(cashMachineMove(text), .out, text)
            XCTAssertTrue(shouldReviewFinancialNotification(text, title: ""), text)
        }
        for text in ["Cash deposit of RM350.00 to account 1234", "RM350.00 has been deposited at CDM", "Deposit tunai RM350.00 berjaya"] {
            XCTAssertEqual(cashMachineMove(text), .into, text)
        }
        for text in ["Your ATM withdrawal limit is RM1,500", "Place a fixed deposit of RM1,000 today", "You have paid RM12.50 at CAFE"] { XCTAssertNil(cashMachineMove(text), text) }
        // The notice and the entry typed in at the machine are the same cash.
        let day = Date().addingTimeInterval(-7_200)
        var (ledger, bank) = cashBank(day)
        try ledger.recordCashMove(.out, accountID: bank.id, cents: 20_000, date: day)
        ledger.tngNotices = [TNGNotice(bankAccountID: bank.id, id: "atm", body: "ATM withdrawal of RM200.00", title: "", date: day.addingTimeInterval(120), usesReceivedDate: true, kind: "unknown", status: "pending", cents: nil, party: nil)]
        try ledger.resolveNotice(id: "atm", purpose: "cashOut", party: "", cents: 20_000, date: day.addingTimeInterval(120))
        XCTAssertEqual(ledger.bankTransfers.count, 1)
        XCTAssertEqual(ledger.bankBalance(bank), 80_000)
    }

    /// Typed in at the machine as income; the bank's own notice of it offers "Same entry" and adds nothing.
    func testTheBanksNoticeOfATypedDepositIsNotCountedTwice() throws {
        let day = Date().addingTimeInterval(-7_200)
        var (ledger, bank) = cashBank(day)
        let id = try ledger.addManualReceipt(id: "typed", sender: "Cash deposit", cents: 35_000, date: day, accountID: bank.id)
        try ledger.allocateReceipt(id: id, parts: [ReceiptPart(purpose: "credit", cents: 5_000, person: "Amy"), ReceiptPart(purpose: "income", cents: 30_000)], date: day)
        _ = try ledger.receiveTNG(body: "Cash deposit of RM350.00 into your account was completed.", title: "", date: day.addingTimeInterval(300), eventID: nil, sourceApp: "Ryt Bank")
        let notice = try XCTUnwrap(ledger.tngNotices.last)
        XCTAssertEqual(notice.kind, "unknown")
        XCTAssertTrue(notice.possibleDuplicate)
        XCTAssertEqual(ledger.duplicateNoticeCandidates(notice).map(\.id), [id])
        try ledger.dismissDuplicateTransactionNotice(id: notice.id, originalNoticeID: id)
        XCTAssertEqual(ledger.bankBalance(bank), 135_000)
        // The next deposit of the same amount is a new one.
        _ = try ledger.receiveTNG(body: "Cash deposit of RM350.00 into your account was completed.", title: "", date: day.addingTimeInterval(3_600), eventID: nil, sourceApp: "Ryt Bank")
        XCTAssertEqual(ledger.tngNotices.last?.possibleDuplicate, false)
    }

    func testMixedReceiptCreditsAccountOnceAndUndoRestoresAllPurposes() throws {
        let date = Date().addingTimeInterval(-7200)
        let account = BankAccount(name: "Wallet", openingCents: 30000, openingDate: date.addingTimeInterval(-3600))
        let debt = Expense(bankAccountID: account.id, merchant: "Meal", cents: 8000, date: date, shares: [Share(name: "Alex", cents: 6000)])
        var claim = Expense(bankAccountID: account.id, merchant: "Work", cents: 3000, date: date)
        claim.reimbursement = ReimbursementClaim(recipient: "Company", cents: 3000)
        var ledger = Ledger(expenses: [debt, claim])
        ledger.bankAccounts = [account]
        let before = ledger.bankBalance(account)
        let id = try ledger.addManualReceipt(id: "mixed", sender: "Alex", cents: 10000, date: date.addingTimeInterval(60), accountID: account.id)
        let parts = [ReceiptPart(purpose: "repayment", cents: 6000, person: "Alex", expenseID: debt.id),
                     ReceiptPart(purpose: "reimbursement", cents: 3000, expenseID: claim.id),
                     ReceiptPart(purpose: "income", cents: 1000)]
        try ledger.allocateReceipt(id: id, parts: parts, date: date.addingTimeInterval(60))
        XCTAssertEqual(ledger.bankBalance(account), before + 10000)
        XCTAssertEqual(ledger.expenses[0].shares[0].repayments.reduce(0) { $0 + $1.cents }, 6000)
        XCTAssertEqual(ledger.expenses[1].reimbursement?.received, 3000)
        XCTAssertEqual(ledger.incomeSource(IncomeSourceKey.notice(id))?.cents, 1000)
        XCTAssertEqual(LedgerNavigationIndex(ledger: ledger).confirmedIncome, 1000)
        XCTAssertThrowsError(try ledger.allocateReceipt(id: id, parts: parts, date: date.addingTimeInterval(60)))
        ledger = try LocalStore.decode(LocalStore.exportData(ledger))
        XCTAssertEqual(ledger.bankBalance(account), before + 10000)
        try ledger.reopenTNGIncoming(id: id)
        XCTAssertTrue(ledger.expenses[0].shares[0].repayments.isEmpty)
        XCTAssertEqual(ledger.expenses[1].reimbursement?.received, 0)
        XCTAssertNil(ledger.incomeSource(IncomeSourceKey.notice(id)))
        XCTAssertNil(ledger.tngNotices.first?.receiptParts)
        XCTAssertEqual(ledger.bankBalance(account), before)
    }

    func testDatesFollowTheAppLanguage() throws {
        let defaults = UserDefaults.standard
        let previous = defaults.object(forKey: "appLanguage")
        defer {
            if let previous { defaults.set(previous, forKey: "appLanguage") }
            else { defaults.removeObject(forKey: "appLanguage") }
        }
        let date: Date = try XCTUnwrap(Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 23)))
        defaults.set("ms", forKey: "appLanguage")
        XCTAssertTrue(date.appFormatted(.dateTime.year().month(.wide)).contains("Disember"))
        XCTAssertTrue(date.appFormatted(date: .long, time: .omitted).contains("Disember"))
        defaults.set("en", forKey: "appLanguage")
        XCTAssertTrue(date.appFormatted(date: .long, time: .omitted).contains("December"))
    }

    @MainActor func testCachedFiguresNeverCarryOverToAnotherAccount() {
        // Signing in to another account makes a new model; its first revision must not match the old one's.
        let first = LedgerModel(previewLedger: Ledger(expenses: [Expense(merchant: "Lunch", cents: 1000, date: Date())]))
        let second = LedgerModel(previewLedger: Ledger())
        let before: Int = DerivedCache.shared.value("test.accounts", revision: first.ledgerRevision) { first.ledger.expenses.count }
        let after: Int = DerivedCache.shared.value("test.accounts", revision: second.ledgerRevision) { second.ledger.expenses.count }
        XCTAssertEqual(before, 1)
        XCTAssertEqual(after, 0)
        let revision: Int = second.ledgerRevision
        second.ledger = Ledger()
        XCTAssertNotEqual(second.ledgerRevision, revision)
    }

    func testUndoingARepaymentFromAReceiptSendsTheReceiptBackForReview() throws {
        let date = Date().addingTimeInterval(-7200)
        let account = BankAccount(name: "Wallet", openingCents: 0, openingDate: date.addingTimeInterval(-3600))
        let debt = Expense(bankAccountID: account.id, merchant: "Meal", cents: 8000, date: date, shares: [Share(name: "Alex", cents: 6000)])
        var ledger = Ledger(expenses: [debt])
        ledger.bankAccounts = [account]
        let id = try ledger.addManualReceipt(id: "repaid", sender: "Alex", cents: 4000, date: date.addingTimeInterval(60), accountID: account.id)
        try ledger.resolveTNGIncoming(id: id, purpose: "repayment", friend: "Alex", date: date.addingTimeInterval(60))
        let linked = try XCTUnwrap(ledger.expenses[0].shares[0].repayments.first)
        XCTAssertEqual(ledger.noticeOfRepayment(linked.id)?.id, id)
        try ledger.undoRepayment(expenseID: debt.id, shareID: debt.shares[0].id, repaymentID: linked.id)
        XCTAssertTrue(ledger.expenses[0].shares[0].repayments.isEmpty)
        XCTAssertEqual(ledger.tngNotices.first?.status, "pending", "The money must not stay marked as a repayment")
        XCTAssertNoThrow(try ledger.validated())

        // One entered by hand is simply removed.
        ledger.expenses[0].shares[0].repayments = [Repayment(cents: 1000, date: date.addingTimeInterval(60))]
        let manual = ledger.expenses[0].shares[0].repayments[0]
        XCTAssertNil(ledger.noticeOfRepayment(manual.id))
        try ledger.undoRepayment(expenseID: debt.id, shareID: debt.shares[0].id, repaymentID: manual.id)
        XCTAssertTrue(ledger.expenses[0].shares[0].repayments.isEmpty)
    }

    @MainActor func testRowBindingSurvivesARemovedRow() {
        let first = ReceiptPerson(name: "Amy"), second = ReceiptPerson(name: "Ben")
        var people: [ReceiptPerson] = [first, second]
        let rows = Binding<[ReceiptPerson]>(get: { people }, set: { people = $0 })
        let removed = rowBinding(second, in: rows)
        let kept = rowBinding(first, in: rows)
        people.removeLast()
        removed.wrappedValue.name = "Late text"
        XCTAssertEqual(removed.wrappedValue.name, "Ben")
        kept.wrappedValue.name = "Amy Tan"
        XCTAssertEqual(people.map(\.name), ["Amy Tan"])
    }

    func testExcessReceiptCanPayLaterDebtAndReturnFromAnotherAccountWithoutExtraIncome() throws {
        let date = Date().addingTimeInterval(-7200)
        let wallet = BankAccount(name: "Wallet", openingCents: 10000, openingDate: date.addingTimeInterval(-3600))
        let bank = BankAccount(name: "Bank", openingCents: 20000, openingDate: wallet.openingDate)
        let first = Expense(bankAccountID: wallet.id, merchant: "First", cents: 4200, date: date, shares: [Share(name: "Taylor", cents: 4200)])
        let later = Expense(bankAccountID: wallet.id, merchant: "Later", cents: 500, date: date.addingTimeInterval(300), shares: [Share(name: "Taylor", cents: 500)])
        var ledger = Ledger(expenses: [first, later]); ledger.bankAccounts = [wallet, bank]
        let id = try ledger.addManualReceipt(id: "excess", sender: "Taylor", cents: 5500, date: date.addingTimeInterval(60), accountID: wallet.id)
        let credit = ReceiptPart(purpose: "credit", cents: 1300, person: "Taylor")
        try ledger.allocateReceipt(id: id, parts: [ReceiptPart(purpose: "repayment", cents: 4200, person: "Taylor", expenseID: first.id), credit], date: date.addingTimeInterval(60))
        let receivedBalance = ledger.bankBalance(wallet)
        try ledger.useReceiptCredit(receiptID: id, partID: credit.id, cents: 500, date: date.addingTimeInterval(600), expenseID: later.id)
        XCTAssertEqual(ledger.bankBalance(wallet), receivedBalance)
        XCTAssertEqual(ledger.tngNotices.first?.creditRemaining(credit), 800)
        XCTAssertEqual(LedgerNavigationIndex(ledger: ledger).confirmedIncome, 0)
        XCTAssertThrowsError(try ledger.reopenTNGIncoming(id: id))
        XCTAssertThrowsError(try ledger.deleteAutomaticRecord(ledger.tngNotices[0]))
        try ledger.returnReceiptCreditManually(receiptID: id, partID: credit.id, cents: 800, date: date.addingTimeInterval(900), accountID: bank.id)
        XCTAssertEqual(ledger.bankBalance(bank), 19200)
        XCTAssertEqual(ledger.bankBalance(wallet), receivedBalance)
        XCTAssertEqual(ledger.tngNotices.first?.creditRemaining(credit), 0)
        XCTAssertEqual(ledger.ledgerTNGTransfers(in: date).filter { $0.status == "creditReturn" }.count, 1)
        ledger = try LocalStore.decode(LocalStore.exportData(ledger))
        let returned = try XCTUnwrap(ledger.tngNotices[0].creditUses?.last)
        try ledger.undoReceiptCreditUse(receiptID: id, useID: returned.id)
        XCTAssertEqual(ledger.bankBalance(bank), 20000)
        let applied = try XCTUnwrap(ledger.tngNotices[0].creditUses?.first)
        try ledger.undoReceiptCreditUse(receiptID: id, useID: applied.id)
        XCTAssertTrue(ledger.expenses[1].shares[0].repayments.isEmpty)
        XCTAssertEqual(ledger.tngNotices.first?.creditRemaining(credit), 1300)
    }

    func testReceiptAllocationRejectsPartialWritesAndTamperedLinks() throws {
        let date = Date().addingTimeInterval(-3600)
        let account = BankAccount(name: "Wallet", openingCents: 10000, openingDate: date.addingTimeInterval(-3600))
        let entry = Expense(merchant: "Meal", cents: 2000, date: date, shares: [Share(name: "Sam", cents: 2000)])
        var ledger = Ledger(expenses: [entry]); ledger.bankAccounts = [account]
        let id = try ledger.addManualReceipt(id: "atomic", sender: "Sam", cents: 3000, date: date, accountID: account.id)
        let before = try LocalStore.encode(ledger)
        XCTAssertThrowsError(try ledger.allocateReceipt(id: id, parts: [ReceiptPart(purpose: "repayment", cents: 1000, person: "Sam", expenseID: entry.id), ReceiptPart(purpose: "reimbursement", cents: 2000, expenseID: "missing")], date: date))
        XCTAssertEqual(try LocalStore.encode(ledger), before)
        XCTAssertThrowsError(try ledger.allocateReceipt(id: id, parts: [ReceiptPart(purpose: "income", cents: 2999)], date: date))
        try ledger.allocateReceipt(id: id, parts: [ReceiptPart(purpose: "repayment", cents: 2000, person: "Sam", expenseID: entry.id), ReceiptPart(purpose: "credit", cents: 1000, person: "Sam")], date: date)
        var tampered = ledger
        tampered.expenses[0].shares[0].repayments.removeAll()
        XCTAssertThrowsError(try tampered.validated())
        tampered = ledger
        tampered.tngNotices[0].receiptParts?[1].cents = 900
        XCTAssertThrowsError(try tampered.validated())
    }

    func testExpectedRefundDoesNotCreditUntilArrivalAndCanBeUnlinked() throws {
        let date = Date().addingTimeInterval(-3600)
        let account = BankAccount(name: "Wallet", openingCents: 10000, openingDate: date.addingTimeInterval(-3600))
        let expense = Expense(bankAccountID: account.id, merchant: "Food", cents: 2500, date: date)
        var ledger = Ledger(expenses: [expense]); ledger.bankAccounts = [account]
        let id = try ledger.addManualReceipt(id: "refund-pending", sender: "Grab", cents: 2500, date: date, accountID: account.id)
        try ledger.trackExpectedRefund(noticeID: id, expenseID: expense.id)
        ledger = try ledger.validated()
        XCTAssertEqual(ledger.bankBalance(account), 7500)
        XCTAssertEqual(ledger.expenses[0].refunded, 0)
        try ledger.trackExpectedRefund(noticeID: id, expenseID: nil)
        XCTAssertEqual(ledger.bankBalance(account), 7500)
        XCTAssertNil(ledger.tngNotices[0].expectedRefundExpenseID)
        try ledger.trackExpectedRefund(noticeID: id, expenseID: expense.id)
        try ledger.resolveNotice(id: id, purpose: "refund", party: "Grab", cents: 2500, date: date, relatedID: expense.id)
        XCTAssertEqual(ledger.bankBalance(account), 10000)
        XCTAssertEqual(ledger.expenses[0].refunded, 2500)
        try ledger.reopenResolvedNotice(id: id)
        XCTAssertEqual(ledger.bankBalance(account), 7500)
        XCTAssertEqual(ledger.expenses[0].refunded, 0)
        XCTAssertEqual(ledger.tngNotices[0].expectedRefundExpenseID, expense.id)
    }

    func testOutsideBudgetKeepsPaymentAndPersonalSpendingButNotBudgetUsage() throws {
        let date = Date().addingTimeInterval(-60)
        let account = BankAccount(name: "Wallet", openingCents: 20000, openingDate: date.addingTimeInterval(-3600))
        var entry = Expense(bankAccountID: account.id, merchant: "Purchase", cents: 10000, date: date,
                            shares: [Share(name: "Person", cents: 4000)])
        var ledger = Ledger(expenses: [entry], budgets: [monthKey(date): 5000])
        ledger.bankAccounts = [account]
        XCTAssertEqual(ledger.dailyBudgetSpending(in: date), 6000)
        XCTAssertNotNil(BudgetAlertCandidate.make(ledger: ledger, now: date))
        let balance = ledger.bankBalance(account)
        entry.excludedFromBudget = true
        ledger.expenses[0] = entry
        XCTAssertEqual(ledger.bankBalance(account), balance)
        XCTAssertEqual(ledger.spending(in: date), 6000)
        XCTAssertEqual(ledger.dailyBudgetSpending(in: date), 0)
        XCTAssertNil(BudgetAlertCandidate.make(ledger: ledger, now: date))
        XCTAssertTrue(entry.sameSettlementTerms(as: { var old = entry; old.excludedFromBudget = nil; return old }()))
        let year = Calendar.current.component(.year, from: date)
        XCTAssertEqual(ledger.budgetSavings(year: year, now: date).first { $0.id == monthKey(date) }?.spent, 0)
        ledger = try LocalStore.decode(LocalStore.exportData(ledger))
        XCTAssertEqual(ledger.expenses[0].excludedFromBudget, true)
        XCTAssertEqual(ledger.expenses[0].duplicateDraft().excludedFromBudget, true)
        XCTAssertEqual(ledger.bankBalance(account), balance)
        ledger.expenses[0].excludedFromBudget = false
        XCTAssertEqual(ledger.dailyBudgetSpending(in: date), 6000)
        XCTAssertEqual(ledger.bankBalance(account), balance)
        // A refund still reduces actual spend and credits the account while excluded.
        ledger.expenses[0].excludedFromBudget = true
        ledger.expenses[0].refunds = [RefundRecord(cents: 1000, date: date, personalCents: 1000, shares: [:])]
        XCTAssertEqual(ledger.spending(in: date), 5000)
        XCTAssertEqual(ledger.dailyBudgetSpending(in: date), 0)
        XCTAssertEqual(ledger.bankBalance(account), balance + 1000)
        ledger.expenses[0].excludedFromBudget = nil
        XCTAssertEqual(ledger.dailyBudgetSpending(in: date), 5000)
    }

    func testLegacyBudgetFlagDefaultsToIncludedAndTravelStaysSeparate() throws {
        var entry = Expense(merchant: "Legacy", cents: 1200)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(entry)) as? [String: Any])
        object.removeValue(forKey: "excludedFromBudget")
        entry = try JSONDecoder().decode(Expense.self, from: JSONSerialization.data(withJSONObject: object))
        XCTAssertTrue(entry.countsTowardDailyBudget)
        let trip = TravelBook(name: "Trip")
        var ledger = Ledger(expenses: [entry])
        try ledger.saveTrip(trip)
        ledger.expenses[0].excludedFromBudget = true
        try ledger.assignTrip(trip.id, expenseIDs: [entry.id])
        XCTAssertEqual(ledger.tripSpending(trip.id), 1200)
        XCTAssertEqual(ledger.dailyBudgetSpending(in: entry.date), 0)
        try ledger.assignTrip(nil, expenseIDs: [entry.id])
        XCTAssertEqual(ledger.dailyBudgetSpending(in: entry.date), 0)
        XCTAssertEqual(ledger.spending(in: entry.date), 1200)
    }

    func testIgnoringReviewPreservesMoneyAndSurvivesReloadAndNoticeCleanup() throws {
        let date = Date().addingTimeInterval(-120)
        var ledger = Ledger()
        let account = BankAccount(name: "TNG", openingCents: 10000, openingDate: date.addingTimeInterval(-3600))
        ledger.bankAccounts = [account]
        let expense = Expense(merchant: "Shop", cents: 500, date: date, source: "Apple Pay")
        let standalone = Expense(merchant: "Cafe", cents: 600, date: date, source: "Apple Pay")
        ledger.expenses = [expense, standalone]
        let payment = TNGNotice(body: "Payment", title: "", date: date, usesReceivedDate: false, kind: "payment", status: "recorded", cents: 500, party: "Shop", expenseID: expense.id)
        let incoming = TNGNotice(bankAccountID: account.id, body: "Received", title: "", date: date, usesReceivedDate: false, kind: "incoming", status: "pending", cents: 700, party: "Friend")
        ledger.tngNotices = [payment, incoming]
        let before = ledger
        let balance = ledger.bankBalance(account)
        let items = BookkeepingReviewItem.items(in: ledger)
        XCTAssertEqual(items.count, 3)
        for item in items { try ledger.setReviewDismissed(id: item.id, dismissed: true) }
        XCTAssertTrue(LedgerNavigationIndex(ledger: ledger).reviewItems.isEmpty)
        XCTAssertTrue(LedgerNavigationIndex(ledger: ledger).pendingNotices.isEmpty)
        XCTAssertEqual(LedgerNavigationIndex(ledger: ledger).incomingReviewCount, 0)
        XCTAssertEqual(ledger.expenses, before.expenses)
        XCTAssertEqual(ledger.tngNotices, before.tngNotices)
        XCTAssertEqual(ledger.bankBalance(account), balance)
        XCTAssertEqual(ledger.spending(in: date), before.spending(in: date))
        ledger = try LocalStore.decode(LocalStore.encode(ledger))
        XCTAssertTrue(BookkeepingReviewItem.items(in: ledger).isEmpty)
        XCTAssertEqual(BookkeepingReviewItem.items(in: ledger, includingDismissed: true).count, 3)
        // Clearing a processed notice must not bring back its ignored account reminder.
        ledger.tngNotices.removeAll { $0.id == payment.id }
        XCTAssertTrue(BookkeepingReviewItem.items(in: ledger).isEmpty)
        try ledger.setReviewDismissed(id: "expense:" + expense.id, dismissed: false)
        XCTAssertEqual(BookkeepingReviewItem.items(in: ledger).map(\.id), ["expense:" + expense.id])
        try ledger.setReviewDismissed(id: "notice:" + incoming.id, dismissed: false)
        XCTAssertEqual(LedgerNavigationIndex(ledger: ledger).pendingNotices.map(\.id), [incoming.id])
        XCTAssertEqual(ledger.bankBalance(account), balance)
        let dismissed = ledger.dismissedReviewItems
        XCTAssertThrowsError(try ledger.setReviewDismissed(id: "notice:missing", dismissed: true))
        XCTAssertEqual(ledger.dismissedReviewItems, dismissed)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: LocalStore.encode(ledger)) as? [String: Any])
        object.removeValue(forKey: "dismissedReviewItems")
        XCTAssertTrue(try LocalStore.decode(JSONSerialization.data(withJSONObject: object)).dismissedReviewItems.isEmpty)
    }

    func testLedgerSeparatesUnreviewedNoticesFromConfirmedMoneyAndAccountTransfers() throws {
        let date = Date().addingTimeInterval(-120)
        var ledger = Ledger()
        let bank = BankAccount(name: "Bank", openingCents: 10000, openingDate: date.addingTimeInterval(-3600))
        let wallet = BankAccount(name: "Wallet", openingCents: 0, openingDate: bank.openingDate)
        ledger.bankAccounts = [bank, wallet]
        _ = try ledger.receiveTNG(body: "FRIEND has transferred RM40.00 to you.", date: date, eventID: "received")
        _ = try ledger.receiveTNG(body: "RM 20.00 has been successfully transferred to FRIEND.", date: date, eventID: "sent")
        let query = LedgerTimelineQuery(revision: 1, month: date, search: "", filter: LedgerFilter(), provider: "all")
        XCTAssertEqual(try LedgerTimelineSnapshot(ledger: ledger, month: date, query: query).count, 0)
        XCTAssertEqual(BookkeepingReviewItem.items(in: ledger).count, 2)
        let incoming = try XCTUnwrap(ledger.tngNotices.first { $0.kind == "incoming" })
        try ledger.resolveTNGIncoming(id: incoming.id, purpose: "income", date: date)
        let outgoing = try XCTUnwrap(ledger.tngNotices.first { $0.kind == "transfer" })
        try ledger.resolveOwnAccountTransfer(noticeIDs: [outgoing.id], fromAccountID: bank.id, toAccountID: wallet.id, cents: 2000, date: date)
        let snapshot = try LedgerTimelineSnapshot(ledger: ledger, month: date, query: query)
        XCTAssertEqual(snapshot.count, 2, "Confirmed receipt and own-account transfer each appear once")
        XCTAssertEqual(snapshot.transfers.map(\.id), [incoming.id])
        XCTAssertEqual(snapshot.accountTransfers.count, 1)
        XCTAssertEqual(snapshot.personal, 0)
        XCTAssertEqual(ledger.bankBalance(bank), 8000)
        XCTAssertEqual(ledger.bankBalance(wallet), 2000)
    }

    func testCombinedJamesSettlementCompanyClaimTransferAndLateNoticeConserveMoney() throws {
        let date = Date().addingTimeInterval(-600)
        var ledger = Ledger()
        let bank = BankAccount(name: "Bank", openingCents: 100000, openingDate: date.addingTimeInterval(-3600))
        let wallet = BankAccount(name: "TNG", openingCents: 10000, openingDate: bank.openingDate)
        ledger.bankAccounts = [bank, wallet]
        let dinner = Expense(bankAccountID: bank.id, merchant: "Dinner", cents: 4188, date: date,
                             shares: [Share(name: "James", cents: 3098)])
        let utilities = Expense(merchant: "Utilities", cents: 4040, date: date,
                                shares: [Share(name: "James", cents: 0)], paidByFriend: "James")
        ledger.expenses = [dinner, utilities]
        try ledger.setReimbursement(expense: utilities, claim: ReimbursementClaim(recipient: "Company", cents: 4040))
        XCTAssertEqual(ledger.spending(in: date), 1090)

        // Only the receiving wallet's notification is available: both sides must move.
        let topUp = TNGNotice(bankAccountID: wallet.id, body: "Reload", title: "", date: date,
                             usesReceivedDate: false, kind: "incoming", status: "pending", cents: 2000, party: "Me")
        ledger.tngNotices = [topUp]
        try ledger.resolveOwnAccountTransfer(noticeIDs: [topUp.id], fromAccountID: bank.id, toAccountID: wallet.id, cents: 2000, date: date)
        XCTAssertEqual(ledger.bankBalance(bank), 93812)
        XCTAssertEqual(ledger.bankBalance(wallet), 12000)

        let payment = TNGNotice(bankAccountID: wallet.id, body: "Transferred RM9.42", title: "", date: date.addingTimeInterval(60),
                               usesReceivedDate: false, kind: "transfer", status: "pending", cents: 942, party: "CHA JING YUAN")
        ledger.tngNotices.append(payment)
        let plan = try ledger.noticeSettlementPlan(noticeID: payment.id, friend: "James")
        let settlementID = try ledger.confirmNoticeNetSettlement(noticeID: payment.id, plan: plan)
        XCTAssertEqual(ledger.bankBalance(wallet), 11058)
        XCTAssertTrue(ledger.friendDebtItems.allSatisfy { $0.balance == 0 })
        XCTAssertEqual(ledger.expenses[1].reimbursement?.outstanding, 4040)

        try ledger.recordManualReimbursement(expense: ledger.expenses[1], cents: 4100, date: date.addingTimeInterval(120),
                                              accountID: bank.id, roundingCents: 60, id: "company-receipt")
        // A bank notification arrives after the manual receipt. Linking it must not add cash.
        let late = TNGNotice(bankAccountID: bank.id, body: "Received RM41.00", title: "", date: date.addingTimeInterval(180),
                            usesReceivedDate: false, kind: "incoming", status: "pending", cents: 4100, party: "Company", possibleDuplicate: true)
        ledger.tngNotices.append(late)
        try ledger.dismissDuplicateTransactionNotice(id: late.id, originalNoticeID: "company-receipt")
        ledger = try JSONDecoder().decode(Ledger.self, from: JSONEncoder().encode(ledger)).validated()
        XCTAssertEqual(ledger.bankBalance(bank), 97912)
        XCTAssertEqual(ledger.bankBalance(bank) + ledger.bankBalance(wallet), 110000 - 1090 + 60)
        XCTAssertEqual(ledger.spending(in: date), 1090)
        XCTAssertEqual(ledger.expenses.count, 2)
        XCTAssertTrue(ledger.incomes.isEmpty)
        XCTAssertTrue(LedgerNavigationIndex(ledger: ledger).reviewItems.isEmpty)

        // Undo one operation at a time: other claims, debts and cash must stay intact.
        let receipt = try XCTUnwrap(ledger.expenses[1].reimbursement?.receipts.first)
        try ledger.undoReimbursementReceipt(expense: ledger.expenses[1], receiptID: receipt.id)
        XCTAssertEqual(ledger.bankBalance(bank), 93812)
        XCTAssertEqual(ledger.bankBalance(wallet), 11058)
        XCTAssertTrue(ledger.friendDebtItems.allSatisfy { $0.balance == 0 })
        try ledger.undoSettlement(id: settlementID)
        XCTAssertEqual(ledger.bankBalance(wallet), 12000)
        XCTAssertEqual(ledger.friendDebtItems.reduce(0) { $0 + $1.balance }, -942)
        XCTAssertEqual(ledger.expenses[1].reimbursement?.outstanding, 4040)
        try ledger.reopenResolvedNotice(id: topUp.id)
        XCTAssertEqual(ledger.bankBalance(bank), 95812)
        XCTAssertEqual(ledger.bankBalance(wallet), 10000)
        XCTAssertEqual(ledger.spending(in: date), 1090)
        _ = try ledger.validated()
    }

    func testSettlementAndClaimScenarioMatrixPreservesCashSpendingAndIndependentUndo() throws {
        let date = Date().addingTimeInterval(-300)
        for receivable in [0, 1, 3098, 4040, 7777] {
            for payable in [0, 1, 4040] where receivable + payable > 0 {
                let label = "receivable=\(receivable), payable=\(payable)"
                var ledger = Ledger()
                let bank = BankAccount(name: "Payment account", openingCents: 100000, openingDate: date.addingTimeInterval(-3600))
                let wallet = BankAccount(name: "Receipt account", openingCents: 5000, openingDate: bank.openingDate)
                ledger.bankAccounts = [bank, wallet]
                ledger.expenses = [Expense(bankAccountID: bank.id, merchant: "I paid", cents: receivable + 1000, date: date,
                                           shares: receivable > 0 ? [Share(name: "James", cents: receivable)] : [])]
                let claimed = payable > 0 ? max(1, payable / 2) : 0
                if payable > 0 {
                    let entry = Expense(merchant: "Friend paid", cents: payable, date: date,
                                        shares: [Share(name: "James", cents: 0)], paidByFriend: "James")
                    ledger.expenses.append(entry)
                    try ledger.setReimbursement(expense: entry, claim: ReimbursementClaim(recipient: "Company", cents: claimed))
                }
                let net = receivable - payable
                let spending = 1000 + payable - claimed
                let plan = try ledger.settlementPlan(friend: "James", selected: Set(ledger.friendDebtItems.map(\.id)), payment: abs(net), date: date.addingTimeInterval(60))
                let id = try ledger.confirmManualSettlement(plan, id: "settlement", accountID: net == 0 ? nil : bank.id)
                XCTAssertEqual(ledger.bankBalance(bank), 100000 - 1000 - payable, label)
                XCTAssertEqual(ledger.spending(in: date), spending, label)
                XCTAssertTrue(ledger.friendDebtItems.allSatisfy { $0.balance == 0 }, label)
                if claimed > 0 {
                    try ledger.recordManualReimbursement(expense: ledger.expenses[1], cents: claimed, date: date.addingTimeInterval(120), accountID: wallet.id)
                }
                ledger = try JSONDecoder().decode(Ledger.self, from: JSONEncoder().encode(ledger)).validated()
                XCTAssertEqual(ledger.bankBalance(bank) + ledger.bankBalance(wallet), 105000 - spending, label)
                XCTAssertEqual(ledger.spending(in: date), spending, label)
                XCTAssertTrue(ledger.incomes.isEmpty, label)
                XCTAssertEqual(ledger.tngNotices.filter { $0.status == "settlement" }.count, net == 0 ? 0 : 1, label)

                // Reverse the debt settlement first this time; a company receipt survives.
                try ledger.undoSettlement(id: id)
                XCTAssertEqual(ledger.friendDebtItems.reduce(0) { $0 + $1.balance }, net, label)
                XCTAssertEqual(ledger.bankBalance(bank), 100000 - receivable - 1000, label)
                XCTAssertEqual(ledger.bankBalance(wallet), 5000 + claimed, label)
                if claimed > 0 {
                    XCTAssertEqual(ledger.expenses[1].reimbursement?.outstanding, 0, label)
                    let receipt = try XCTUnwrap(ledger.expenses[1].reimbursement?.receipts.first)
                    try ledger.undoReimbursementReceipt(expense: ledger.expenses[1], receiptID: receipt.id)
                    XCTAssertEqual(ledger.expenses[1].reimbursement?.outstanding, claimed, label)
                }
                XCTAssertEqual(ledger.bankBalance(wallet), 5000, label)
                XCTAssertEqual(ledger.spending(in: date), spending, label)
                _ = try ledger.validated()
            }
        }
    }

    func testReviewQueueShowsOneNextStepAndDisappearsWhenResolved() throws {
        let date = Date().addingTimeInterval(-60)
        var ledger = Ledger()
        let account = BankAccount(name: "Wallet", openingCents: 10000, openingDate: date.addingTimeInterval(-3600))
        ledger.bankAccounts = [account]
        let purchase = Expense(merchant: "Shop", cents: 500, date: date, source: "Apple Pay")
        let other = Expense(merchant: "Cafe", cents: 600, date: date, source: "Apple Pay")
        let friendPaid = Expense(merchant: "Utilities", cents: 4040, date: date, source: "Bank", shares: [Share(name: "James", cents: 0)], paidByFriend: "James")
        ledger.expenses = [purchase, other, friendPaid, Expense(merchant: "Cash", cents: 100, date: date)]
        let payment = TNGNotice(body: "Payment", title: "", date: date, usesReceivedDate: false, kind: "payment", status: "recorded", cents: 500, party: "Shop", expenseID: purchase.id)
        let incoming = TNGNotice(bankAccountID: account.id, body: "Received", title: "", date: date, usesReceivedDate: false, kind: "incoming", status: "pending", cents: 700, party: "Company")
        let duplicate = TNGNotice(body: "Similar receipt", title: "", date: date, usesReceivedDate: false, kind: "incoming", status: "pending", cents: 700, party: "Company", possibleDuplicate: true)
        let ignored = TNGNotice(body: "Promotion", title: "", date: date, usesReceivedDate: false, kind: "unknown", status: "ignored", cents: nil, party: nil)
        let friendNotice = TNGNotice(body: "Friend paid", title: "", date: date, usesReceivedDate: false, kind: "payment", status: "recorded", cents: 4040, party: "James", expenseID: friendPaid.id)
        ledger.tngNotices = [payment, incoming, duplicate, ignored, friendNotice]
        let queue = LedgerNavigationIndex(ledger: ledger).reviewItems
        XCTAssertEqual(queue.count, 2, "What stands in the ledger doesn't wait as well")
        XCTAssertEqual(Set(queue.map(\.id)).count, queue.count)
        XCTAssertEqual(queue.filter { $0.reason == .account }.count, 0)
        XCTAssertEqual(Set(ledger.expensesWithoutAccount.map(\.merchant)), ["Shop", "Cafe", "Cash"], "The Accounts tab asks about those")
        XCTAssertEqual(queue.first { $0.id == "notice:" + duplicate.id }?.reason, .duplicate,
                       "Review duplicates before asking for an account; never present two tasks for one receipt")
        XCTAssertEqual(queue.first { $0.id == "notice:" + incoming.id }?.reason, .purpose)
        XCTAssertFalse(queue.contains { $0.id == "expense:" + purchase.id }, "The linked notice owns this review task")
        try ledger.assignNoticeAccount(id: payment.id, accountID: account.id)
        try ledger.assignApplePayAccount(id: other.id, accountID: account.id)
        ledger.tngNotices[1].status = "income"
        ledger.tngNotices[2].status = "ignored"
        XCTAssertTrue(LedgerNavigationIndex(ledger: ledger).reviewItems.isEmpty)
    }

    func testFriendPaidPartialReimbursementCreditsAccountBeforeRepayingFriend() throws {
        let date = Date().addingTimeInterval(-180)
        var ledger = Ledger()
        let account = BankAccount(name: "Wallet", openingCents: 10000, openingDate: date.addingTimeInterval(-3600))
        ledger.bankAccounts = [account]
        ledger.expenses = [Expense(merchant: "Utilities", cents: 4040, date: date, shares: [Share(name: "James", cents: 0)], paidByFriend: "James")]
        try ledger.setReimbursement(expense: ledger.expenses[0], claim: ReimbursementClaim(recipient: "Company", cents: 4040))
        try ledger.recordManualReimbursement(expense: ledger.expenses[0], cents: 2000, date: date.addingTimeInterval(60), accountID: account.id)
        XCTAssertEqual(ledger.bankBalance(account), 12000)
        XCTAssertEqual(ledger.payableToPayer(ledger.expenses[0]), 4040)
        XCTAssertEqual(ledger.expenses[0].reimbursement?.outstanding, 2040)
        XCTAssertEqual(ledger.expenses[0].personalSpending, 0)
        let expected = ledger.expenses[0]
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        let before = try encoder.encode(ledger)
        XCTAssertThrowsError(try ledger.recordManualReimbursement(expense: expected, cents: 2000, date: date.addingTimeInterval(60), accountID: account.id),
                             "A second identical receipt must not silently credit the account again")
        XCTAssertThrowsError(try ledger.recordManualReimbursement(expense: expected, cents: 2040, date: date.addingTimeInterval(120), accountID: "missing"))
        XCTAssertEqual(try encoder.encode(ledger), before, "Rejected receipts must not leave a draft or change cash/debt")
        try ledger.recordManualReimbursement(expense: expected, cents: 2040, date: date.addingTimeInterval(120), accountID: account.id)
        ledger = try JSONDecoder().decode(Ledger.self, from: encoder.encode(ledger)).validated()
        XCTAssertEqual(ledger.bankBalance(account), 14040)
        XCTAssertEqual(ledger.expenses[0].reimbursement?.outstanding, 0)
        XCTAssertEqual(ledger.payableToPayer(ledger.expenses[0]), 4040)
    }

    func testFriendPaidCompanyClaimBeforeAndAfterSettlementKeepsDebtsIndependent() throws {
        for claimFirst in [true, false] {
            let date = Date().addingTimeInterval(-180)
            var ledger = Ledger()
            let account = BankAccount(name: "Wallet", openingCents: 50000, openingDate: date.addingTimeInterval(-86400))
            ledger.bankAccounts = [account]
            ledger.expenses = [Expense(merchant: "James", cents: 4040, date: date, shares: [Share(name: "James", cents: 0)], paidByFriend: "James")]
            let claim = ReimbursementClaim(recipient: "Company", cents: 4040)
            if claimFirst { try ledger.setReimbursement(expense: ledger.expenses[0], claim: claim) }
            XCTAssertEqual(ledger.payableToPayer(ledger.expenses[0]), 4040)
            let plan = try ledger.repaymentPlan(friend: "James", selected: Set(ledger.friendDebtItems.map(\.id)), payment: 4040, date: date.addingTimeInterval(60), direction: .outgoing)
            let settlementID = try ledger.confirmManualSettlement(plan, id: "friend-payment", accountID: account.id)
            if !claimFirst { try ledger.setReimbursement(expense: ledger.expenses[0], claim: claim) }
            XCTAssertEqual(ledger.bankBalance(account), 45960)
            XCTAssertEqual(ledger.payableToPayer(ledger.expenses[0]), 0)
            XCTAssertEqual(ledger.spending(in: date), 0)
            let expected = ledger.expenses[0]
            try ledger.recordManualReimbursement(expense: expected, cents: 4100, date: date.addingTimeInterval(120), accountID: account.id, roundingCents: 60, id: "company-payment")
            XCTAssertThrowsError(try ledger.recordManualReimbursement(expense: expected, cents: 4100, date: date.addingTimeInterval(120), accountID: account.id, roundingCents: 60, id: "company-payment"))
            ledger = try JSONDecoder().decode(Ledger.self, from: JSONEncoder().encode(ledger)).validated()
            XCTAssertEqual(ledger.bankBalance(account), 50060)
            XCTAssertEqual(ledger.expenses.count, 1)
            XCTAssertEqual(ledger.expenses[0].reimbursement?.outstanding, 0)
            XCTAssertEqual(ledger.payableToPayer(ledger.expenses[0]), 0)
            let receipt = try XCTUnwrap(ledger.expenses[0].reimbursement?.receipts.first)
            try ledger.undoReimbursementReceipt(expense: ledger.expenses[0], receiptID: receipt.id)
            XCTAssertEqual(ledger.bankBalance(account), 45960)
            XCTAssertEqual(ledger.expenses[0].reimbursement?.outstanding, 4040)
            XCTAssertEqual(ledger.payableToPayer(ledger.expenses[0]), 0)
            try ledger.undoSettlement(id: settlementID)
            XCTAssertEqual(ledger.payableToPayer(ledger.expenses[0]), 4040)
            XCTAssertEqual(ledger.expenses[0].reimbursement?.outstanding, 4040)
            XCTAssertEqual(ledger.bankBalance(account), 50000)
        }
    }

    func testManualReceiptRepaymentRoundingAndUndoPreserveActualMoney() throws {
        let date = Date().addingTimeInterval(-60)
        var ledger = Ledger()
        let account = BankAccount(name: "TNG", openingCents: 0, openingDate: date.addingTimeInterval(-3600))
        ledger.bankAccounts = [account]
        let debt = Expense(merchant: "Advance", cents: 39900, date: date, shares: [Share(name: "James", cents: 39900)])
        ledger.expenses = [debt]
        let id = try ledger.addManualReceipt(id: "manual-receipt", sender: "James", cents: 40000, date: date, accountID: account.id)
        XCTAssertEqual(ledger.bankBalance(account), 0, "A draft receipt waits for its purpose")
        XCTAssertEqual(try ledger.addManualReceipt(id: id, sender: "James", cents: 40000, date: date, accountID: account.id), id)
        XCTAssertEqual(ledger.tngNotices.count, 1)
        XCTAssertThrowsError(try ledger.resolveTNGIncoming(id: id, purpose: "repayment", friend: "James", date: date, selectedExpenseIDs: [debt.id]))
        try ledger.resolveTNGIncoming(id: id, purpose: "repayment", friend: "James", date: date, selectedExpenseIDs: [debt.id], roundingCents: 100)
        XCTAssertEqual(ledger.bankBalance(account), 40000)
        XCTAssertTrue(ledger.friendDebtItems.allSatisfy { $0.balance == 0 })
        XCTAssertEqual(ledger.tngNotices.first?.repaymentRoundingCents, 100)
        try ledger.reopenTNGIncoming(id: id)
        XCTAssertEqual(ledger.bankBalance(account), 0)
        XCTAssertEqual(ledger.friendBalances.first?.owed, 39900)
    }

    func testNetSettlementRoundingNeedsConsentAndSurvivesReloadAndUndo() throws {
        for incoming in [true, false] {
            let date = Date().addingTimeInterval(-60)
            var ledger = Ledger()
            let account = BankAccount(name: "Wallet", openingCents: 50000, openingDate: date.addingTimeInterval(-3600))
            ledger.bankAccounts = [account]
            ledger.expenses = incoming
                ? [Expense(merchant: "Advance", cents: 39900, date: date, shares: [Share(name: "James", cents: 39900)])]
                : [Expense(merchant: "Friend paid", cents: 39900, date: date, shares: [Share(name: "James", cents: 0)], paidByFriend: "James")]
            let notice = TNGNotice(bankAccountID: account.id, body: "Payment", title: "", date: date, usesReceivedDate: false, kind: incoming ? "incoming" : "transfer", status: "pending", cents: 40000, party: "James")
            ledger.tngNotices = [notice]
            XCTAssertEqual(ledger.noticeSettlementRounding(noticeID: notice.id, friend: "James"), 100)
            XCTAssertThrowsError(try ledger.noticeSettlementPlan(noticeID: notice.id, friend: "James"))
            let plan = try ledger.noticeSettlementPlan(noticeID: notice.id, friend: "James", roundingCents: 100)
            XCTAssertThrowsError(try ledger.confirmNoticeNetSettlement(noticeID: notice.id, plan: plan))
            let id = try ledger.confirmNoticeNetSettlement(noticeID: notice.id, plan: plan, roundingCents: 100)
            ledger = try JSONDecoder().decode(Ledger.self, from: JSONEncoder().encode(ledger)).validated()
            XCTAssertEqual(ledger.bankBalance(account), incoming ? 90000 : 10000)
            XCTAssertTrue(ledger.friendDebtItems.allSatisfy { $0.balance == 0 })
            XCTAssertEqual(ledger.tngNotices[0].settlementRoundingCents, 100)
            try ledger.undoSettlement(id: id)
            XCTAssertNil(ledger.tngNotices[0].settlementRoundingCents)
            XCTAssertEqual(abs(ledger.friendDebtItems[0].balance), 39900)
        }
    }

    func testManualFriendReimbursementDebitsAccountWithoutSecondExpense() throws {
        let date = Date().addingTimeInterval(-60)
        var ledger = Ledger()
        let account = BankAccount(name: "TNG", openingCents: 10000, openingDate: date.addingTimeInterval(-3600))
        ledger.bankAccounts = [account]
        let purchase = Expense(merchant: "Utilities", cents: 4040, date: date, shares: [Share(name: "James", cents: 0)], paidByFriend: "James")
        ledger.expenses = [purchase]
        let plan = try ledger.repaymentPlan(friend: "James", selected: Set(ledger.friendDebtItems.map(\.id)), payment: 4040, date: date, direction: .outgoing)
        XCTAssertThrowsError(try ledger.confirmManualSettlement(plan, id: "payment", accountID: nil))
        let id = try ledger.confirmManualSettlement(plan, id: "payment", accountID: account.id)
        XCTAssertEqual(ledger.bankBalance(account), 5960)
        XCTAssertEqual(ledger.expenses, [purchase])
        XCTAssertEqual(ledger.spending(in: date), 4040)
        XCTAssertTrue(ledger.friendDebtItems.allSatisfy { $0.balance == 0 })
        XCTAssertThrowsError(try ledger.confirmManualSettlement(plan, id: "payment", accountID: account.id))
        try ledger.undoSettlement(id: id)
        XCTAssertEqual(ledger.bankBalance(account), 10000)
        XCTAssertEqual(ledger.payableToPayer(purchase), 4040)
    }

    func testLendingUsesOneDebtAndCreditsActualBankRepaymentsWithoutIncome() throws {
        let date = Date().addingTimeInterval(-120)
        for provider in ["TNG", "CIMB"] {
            var ledger = Ledger()
            let account = BankAccount(name: provider, openingCents: 100000, openingDate: date.addingTimeInterval(-60))
            ledger.bankAccounts = [account]
            let loanID = try ledger.recordLoan(borrower: "Amy", cents: 30000, date: date, accountID: account.id)
            let loan = try XCTUnwrap(ledger.expenses.first)
            XCTAssertTrue(loan.isLoan)
            XCTAssertEqual(ledger.bankBalance(account), 70000)
            XCTAssertEqual(ledger.spending(in: date), 0)
            XCTAssertEqual(ledger.friendSpending(friend: "Amy").net, 0)
            XCTAssertEqual(ledger.friendBalances.first?.owed, 30000)
            let receipt = TNGNotice(bankAccountID: account.id, body: "Received RM100", title: "", date: date.addingTimeInterval(60), usesReceivedDate: false,
                                    kind: "incoming", status: "pending", cents: 10000, party: "Amy", sourceBank: provider)
            ledger.tngNotices = [receipt]
            try ledger.resolveTNGIncoming(id: receipt.id, purpose: "repayment", friend: "Amy", date: receipt.date, selectedExpenseIDs: [loanID])
            XCTAssertEqual(ledger.bankBalance(account), 80000)
            XCTAssertEqual(ledger.friendBalances.first?.owed, 20000)
            XCTAssertFalse(ledger.tngNotices[0].isConfirmedIncome)
            XCTAssertThrowsError(try ledger.deleteLedgerExpense(ledger.expenses[0]))
            XCTAssertThrowsError(try ledger.recordLoan(borrower: "Bob", cents: 30000, date: date, accountID: account.id, replacing: ledger.expenses[0]))
            var restored = try LocalStore.decode(LocalStore.encode(ledger))
            XCTAssertTrue(restored.expenses[0].isLoan)
            try restored.reopenTNGIncoming(id: receipt.id)
            XCTAssertEqual(restored.friendBalances.first?.owed, 30000)
        }
    }

    func testBankAndTNGLoanPurposesConvertExistingPaymentWithoutDoubleDeduction() throws {
        let date = Date().addingTimeInterval(-60)
        for provider in ["TNG", "CIMB"] {
            for kind in ["payment", "transfer", "unknown"] {
                var ledger = Ledger()
                let account = BankAccount(name: provider, openingCents: 100000, openingDate: date.addingTimeInterval(-60))
                ledger.bankAccounts = [account]
                var notice = TNGNotice(bankAccountID: account.id, body: "Sent RM300", title: "", date: date, usesReceivedDate: false,
                                       kind: kind, status: kind == "transfer" ? "transfer" : "pending", cents: 30000, party: "Amy", sourceBank: provider)
                var oldID: String?
                if kind == "payment" {
                    let entry = Expense(bankAccountID: account.id, merchant: "Amy", cents: 30000, date: date, source: provider)
                    ledger.expenses = [entry]; notice.status = "recorded"; notice.expenseID = entry.id; oldID = entry.id
                }
                ledger.tngNotices = [notice]
                try ledger.resolveNotice(id: notice.id, purpose: "loan", party: "Amy", cents: 30000, date: date)
                XCTAssertEqual(ledger.expenses.count, 1)
                XCTAssertTrue(ledger.expenses[0].isLoan)
                if let oldID { XCTAssertEqual(ledger.expenses[0].id, oldID) }
                XCTAssertEqual(ledger.tngNotices[0].expenseID, ledger.expenses[0].id)
                XCTAssertEqual(ledger.bankBalance(account), 70000)
                XCTAssertEqual(ledger.spending(in: date), 0)
                XCTAssertEqual(ledger.friendBalances.first?.owed, 30000)
                XCTAssertThrowsError(try ledger.resolveNotice(id: notice.id, purpose: "loan", party: "Amy", cents: 30000, date: date))
                let plan = try ledger.settlementPlan(friend: "Amy", selected: Set(ledger.friendDebtItems.map(\.id)), payment: 30000, date: date)
                let settlement = try ledger.confirmSettlement(plan)
                XCTAssertEqual(ledger.friendBalances.first?.owed, 0)
                try ledger.undoSettlement(id: settlement)
                XCTAssertEqual(ledger.friendBalances.first?.owed, 30000)
            }
        }
    }

    func testLendingRejectsIncomingDuplicateAndAlreadySplitNotificationsAtomically() throws {
        let date = Date().addingTimeInterval(-60)
        for kind in ["incoming", "transfer", "payment"] {
            var ledger = Ledger()
            var notice = TNGNotice(body: "RM100", title: "", date: date, usesReceivedDate: false, kind: kind, status: "pending", cents: 10000, party: "Amy")
            if kind == "transfer" { notice.possibleDuplicate = true }
            if kind == "payment" {
                let entry = Expense(merchant: "Lunch", cents: 10000, date: date, shares: [Share(name: "Amy", cents: 5000)])
                ledger.expenses = [entry]; notice.expenseID = entry.id; notice.status = "recorded"
            }
            ledger.tngNotices = [notice]
            let before = try LocalStore.encode(ledger)
            XCTAssertThrowsError(try ledger.resolveNotice(id: notice.id, purpose: "loan", party: "Amy", cents: 10000, date: date))
            XCTAssertEqual(try LocalStore.encode(ledger), before)
        }
    }

    func testPlaceSearchNeverUsesRecordingLocationPlaceholder() {
        for name in ExpensePlace.placeholderNames {
            let place = ExpensePlace(name: name, address: "Kuala Lumpur")
            XCTAssertEqual(place.searchQuery(merchantHint: "Cafe"), "Cafe Kuala Lumpur")
            XCTAssertEqual(place.searchQuery(), "Kuala Lumpur")
        }
        XCTAssertEqual(ExpensePlace(name: "Location at recording").searchQuery(), "")
        XCTAssertEqual(ExpensePlace(name: "Actual shop", address: "Street").searchQuery(merchantHint: "Other"), "Actual shop Street")
    }

    func testGooglePlaceImportUsesDestinationInsteadOfMapCamera() throws {
        let link = "https://www.google.com/maps/place/Cafe+ABC/@4.1,102.2,15z/data=!4m2!3d3.139!4d101.6869"
        let place = try XCTUnwrap(GoogleMapsLocationLink.place(link))
        XCTAssertEqual(place.name, "Cafe ABC")
        XCTAssertEqual(place.latitude, 3.139)
        XCTAssertEqual(place.longitude, 101.6869)
        XCTAssertEqual(place.googleMapsURL, link)
        XCTAssertNil(place.applePlaceID)
        XCTAssertEqual(place.userConfirmed, true)
        XCTAssertTrue(place.valid)
        XCTAssertEqual(try JSONDecoder().decode(ExpensePlace.self, from: JSONEncoder().encode(place)), place)
        let cameraOnly = try XCTUnwrap(GoogleMapsLocationLink.place("https://www.google.com/maps/place/Cafe/@4.1,102.2,15z"))
        XCTAssertNil(cameraOnly.latitude)
        XCTAssertNotNil(cameraOnly.googleMapsURL)
        let multiple = GoogleMapsLocationLink.place("https://www.google.com/maps/place/Cafe/data=!3d3.1!4d101.1!3d3.2!4d101.2")
        XCTAssertNil(multiple?.latitude)
    }

    func testGooglePlaceImportSupportsCoordinatesAndOpaqueLinksWithoutInventingPins() throws {
        for value in ["3.139, 101.6869", "https://www.google.com/maps/search/?api=1&query=3.139%2C101.6869",
                      "https://maps.google.com/?q=3.139,101.6869"] {
            let place = try XCTUnwrap(GoogleMapsLocationLink.place(value))
            XCTAssertEqual(place.latitude, 3.139)
            XCTAssertEqual(place.longitude, 101.6869)
        }
        for value in ["https://maps.app.goo.gl/example", "https://www.google.com/maps?cid=12345",
                      "https://www.google.com/maps/search/?api=1&query=Cafe&ll=3.139,101.6869"] {
            let place = try XCTUnwrap(GoogleMapsLocationLink.place(value))
            XCTAssertNil(place.latitude)
            XCTAssertNil(place.longitude)
            XCTAssertEqual(place.googleMapsURL, value)
        }
        XCTAssertNil(GoogleMapsLocationLink.coordinates("91,101"))
        XCTAssertNil(GoogleMapsLocationLink.coordinates("3,181"))
        XCTAssertNil(GoogleMapsLocationLink.coordinates("nan,101"))
        XCTAssertNil(GoogleMapsLocationLink.coordinates("3,101,15"))
        XCTAssertNil(try JSONDecoder().decode(ExpensePlace.self, from: Data(#"{"name":"Legacy","address":""}"#.utf8)).googleMapsURL)
    }

    func testGooglePlaceImportRejectsUnsafeLinksAndDirections() {
        for link in ["https://example.com/maps/place/Cafe", "http://www.google.com/maps",
                     "https://www.google.com.evil.test/maps", "https://www.google.com@evil.test/maps",
                     "https://user:password@www.google.com/maps", "https://www.google.com:8443/maps",
                     "https://www.google.com/url?q=https://example.com", "https://goo.gl/not-maps",
                     "https://www.google.com/maps/dir/Start/End", "file:///maps", "javascript:alert(1)"] {
            XCTAssertNil(GoogleMapsLocationLink.allowedURL(link), link)
            XCTAssertNil(GoogleMapsLocationLink.place(link), link)
            XCTAssertFalse(ExpensePlace(name: "Unsafe", googleMapsURL: link).valid)
        }
    }

    func testIncomingNetSettlementConsumesOnlyNetPayment() throws {
        let date = Date().addingTimeInterval(-60)
        var ledger = Ledger()
        let wallet = BankAccount(name: "TNG", openingCents: 0, openingDate: date.addingTimeInterval(-3600), institution: "TNG eWallet", automaticSource: "TNG")
        ledger.bankAccounts = [wallet]
        let mine = Expense(merchant: "I paid", cents: 10000, date: date, shares: [Share(name: "Amy", cents: 10000)])
        let theirs = Expense(merchant: "Amy paid", cents: 4000, date: date, shares: [Share(name: "Amy", cents: 0)], paidByFriend: "Amy")
        ledger.expenses = [mine, theirs]
        ledger = try ledger.validated()
        let notice = TNGNotice(bankAccountID: wallet.id, body: "Received RM60", title: "", date: date, usesReceivedDate: false, kind: "incoming", status: "pending", cents: 6000, party: "Amy")
        ledger.tngNotices = [notice]
        let plan = try ledger.settlementPlan(friend: "amy", selected: Set(ledger.friendDebtItems.map(\.id)), payment: 6000, date: date)
        XCTAssertEqual(plan.offset, 4000)
        let id = try ledger.confirmIncomingNetSettlement(noticeID: notice.id, plan: plan)
        XCTAssertTrue(ledger.friendDebtItems.allSatisfy { $0.balance == 0 })
        XCTAssertEqual(ledger.expenses, [mine, theirs])
        XCTAssertEqual(ledger.tngNotices[0].settlementID, id)
        XCTAssertEqual(ledger.bankBalance(wallet), 6000)
        var bankReceipt = ledger
        bankReceipt.tngNotices[0].sourceBank = "CIMB"
        bankReceipt.tngNotices[0].verifiedIncomingBalance = false
        XCTAssertEqual(bankReceipt.bankBalance(wallet), 6000, "Explicitly linked net receipt counts for bank notifications too")
        XCTAssertFalse(ledger.tngNotices[0].isConfirmedIncome)
        XCTAssertThrowsError(try ledger.confirmIncomingNetSettlement(noticeID: notice.id, plan: plan))
        try ledger.undoSettlement(id: id)
        XCTAssertEqual(ledger.friendDebtItems.reduce(0) { $0 + $1.balance }, 6000)
        XCTAssertEqual(ledger.tngNotices[0].status, "pending")
    }

    func testOutgoingNetSettlementDebitsOnlyActualPaymentForBankAndTNG() throws {
        for source in ["TNG", "CIMB"] {
            let date = Date().addingTimeInterval(-60)
            var ledger = Ledger()
            let account = BankAccount(name: source, openingCents: 20000, openingDate: date.addingTimeInterval(-3600))
            ledger.bankAccounts = [account]
            let mine = Expense(merchant: "I paid", cents: 3000, date: date, shares: [Share(name: "Amy", cents: 3000)])
            let theirs = Expense(merchant: "Amy paid", cents: 10000, date: date, shares: [Share(name: "Amy", cents: 0)], paidByFriend: "Amy")
            ledger.expenses = [mine, theirs]
            var notice = TNGNotice(bankAccountID: account.id, body: "Paid RM70", title: "", date: date, usesReceivedDate: false, kind: "transfer", status: "pending", cents: 7000, party: "Amy")
            if source != "TNG" { notice.sourceBank = source }
            ledger.tngNotices = [notice]
            ledger = try ledger.validated()
            let plan = try ledger.settlementPlan(friend: "amy", selected: Set(ledger.friendDebtItems.map(\.id)), payment: 7000, date: date)
            XCTAssertEqual(plan.transfer, -7000)
            XCTAssertEqual(plan.offset, 3000)
            let id = try ledger.confirmNoticeNetSettlement(noticeID: notice.id, plan: plan)
            XCTAssertTrue(ledger.friendDebtItems.allSatisfy { $0.balance == 0 })
            XCTAssertEqual(ledger.expenses, [mine, theirs])
            XCTAssertEqual(ledger.bankBalance(account), 13000)
            XCTAssertEqual(ledger.settlements.first?.paymentNoticeID, notice.id)
            XCTAssertThrowsError(try ledger.confirmNoticeNetSettlement(noticeID: notice.id, plan: plan))
            try ledger.undoSettlement(id: id)
            XCTAssertEqual(ledger.friendDebtItems.reduce(0) { $0 + $1.balance }, -7000)
            XCTAssertNil(ledger.tngNotices[0].settlementID)
        }
    }

    func testJamesNetPaymentIncludesDebtEnteredTwoMinutesLaterOnSameDay() throws {
        let start = Calendar.current.startOfDay(for: Date().addingTimeInterval(-86400))
        let paymentDate = start.addingTimeInterval(21 * 3600 + 23 * 60)
        var ledger = Ledger()
        let wallet = BankAccount(name: "TNG", openingCents: 10000, openingDate: start)
        ledger.bankAccounts = [wallet]
        let mine = Expense(merchant: "Dinner", cents: 3098, date: start, shares: [Share(name: "James", cents: 3098)])
        let theirs = Expense(merchant: "Utilities", cents: 4040, date: paymentDate.addingTimeInterval(120), shares: [Share(name: "James", cents: 0)], paidByFriend: "James")
        ledger.expenses = [mine, theirs]
        let notice = TNGNotice(bankAccountID: wallet.id, body: "Transferred RM9.42", title: "", date: paymentDate, usesReceivedDate: true, kind: "transfer", status: "transfer", cents: 942, party: "CHA JING YUAN")
        ledger.tngNotices = [notice]
        ledger = try ledger.validated()
        let plan = try ledger.noticeSettlementPlan(noticeID: notice.id, friend: "james")
        XCTAssertEqual(plan.receivable, 3098)
        XCTAssertEqual(plan.payable, 4040)
        XCTAssertEqual(plan.transfer, -942)
        let id = try ledger.confirmNoticeNetSettlement(noticeID: notice.id, plan: plan)
        XCTAssertTrue(ledger.friendDebtItems.allSatisfy { $0.balance == 0 })
        XCTAssertEqual(ledger.bankBalance(wallet), 9058)
        XCTAssertEqual(ledger.expenses, [mine, theirs])
        try ledger.undoSettlement(id: id)
        XCTAssertEqual(ledger.friendDebtItems.reduce(0) { $0 + $1.balance }, -942)
        ledger.expenses[1].date = Calendar.current.date(byAdding: .day, value: 1, to: theirs.date)!
        XCTAssertThrowsError(try ledger.noticeSettlementPlan(noticeID: notice.id, friend: "james"), "A different day's debt must not be pulled into an earlier payment")
    }

    func testNetPaymentRejectsWrongDirectionMissingAccountAndDuplicateAtomically() throws {
        let date = Date().addingTimeInterval(-60)
        var ledger = Ledger()
        let account = BankAccount(name: "TNG", openingCents: 20000, openingDate: date.addingTimeInterval(-3600))
        ledger.bankAccounts = [account]
        ledger.expenses = [Expense(merchant: "Amy paid", cents: 10000, date: date, shares: [Share(name: "Amy", cents: 0)], paidByFriend: "Amy")]
        let notice = TNGNotice(bankAccountID: account.id, body: "Paid RM70", title: "", date: date, usesReceivedDate: false, kind: "transfer", status: "pending", cents: 7000, party: "Amy")
        ledger.tngNotices = [notice]
        ledger = try ledger.validated()
        let plan = try ledger.settlementPlan(friend: "amy", selected: Set(ledger.friendDebtItems.map(\.id)), payment: 7000, date: date)
        for scenario in 0..<4 {
            var changed = ledger
            if scenario == 0 { changed.tngNotices[0].bankAccountID = nil }
            if scenario == 1 { changed.tngNotices[0].kind = "incoming" }
            if scenario == 2 { changed.tngNotices[0].cents = 6000 }
            if scenario == 3 { changed.tngNotices[0].possibleDuplicate = true }
            let before = try JSONEncoder().encode(changed)
            XCTAssertThrowsError(try changed.confirmNoticeNetSettlement(noticeID: notice.id, plan: plan))
            // Compare models through a deterministic encoder, not JSON dictionary ordering.
            let encoder = JSONEncoder(); encoder.outputFormatting = .sortedKeys
            XCTAssertEqual(try encoder.encode(changed), try encoder.encode(JSONDecoder().decode(Ledger.self, from: before)))
        }
        _ = try ledger.confirmNoticeNetSettlement(noticeID: notice.id, plan: plan)
        XCTAssertEqual(ledger.friendDebtItems.reduce(0) { $0 + $1.balance }, -3000)
        XCTAssertEqual(ledger.bankBalance(account), 13000)
    }

    func testReimbursementSuggestionsDoNotGuessBetweenEqualClaims() throws {
        let date = Date().addingTimeInterval(-60)
        var ledger = Ledger()
        var first = Expense(merchant: "Advance A", cents: 39900, date: date.addingTimeInterval(-3600))
        first.reimbursement = ReimbursementClaim(recipient: "Dad", cents: 39900)
        ledger.expenses = [first]
        XCTAssertEqual(ledger.suggestedReimbursements(party: " DAD ", cents: 40000), [first.id])
        XCTAssertTrue(ledger.suggestedReimbursements(party: "Other", cents: 39900).isEmpty)
        var second = first; second.id = UUID().uuidString
        ledger.expenses.append(second)
        XCTAssertTrue(ledger.suggestedReimbursements(party: "Dad", cents: 39900).isEmpty)
        XCTAssertEqual(ledger.suggestedReimbursements(party: "Dad", cents: 79800), [first.id, second.id])
    }

    func testReimbursementCanArriveBeforeTheEntryAndKeepsTheExtraAsIncome() throws {
        let date = Date().addingTimeInterval(-7200)
        let account = BankAccount(name: "Bank", openingCents: 0, openingDate: date.addingTimeInterval(-86400))
        var ledger = Ledger(); ledger.bankAccounts = [account]
        // The company paid before the entry's date, and paid more than the claim.
        var entry = Expense(merchant: "Hotel", cents: 30000, date: date.addingTimeInterval(3600))
        entry.reimbursement = ReimbursementClaim(recipient: "Company", cents: 30000)
        ledger.expenses = [entry]
        let notice = TNGNotice(bankAccountID: account.id, body: "Received RM350", title: "", date: date, usesReceivedDate: true, kind: "incoming", status: "pending", cents: 35000, party: "Company")
        ledger.tngNotices = [notice]
        XCTAssertEqual(ledger.openReimbursements().map(\.id), [entry.id])
        XCTAssertEqual(ledger.suggestedReimbursements(party: "Company", cents: 35000), [entry.id])
        XCTAssertEqual(ledger.reimbursementRounding(cents: 35000, selected: [entry.id]), 5000)
        try ledger.resolveTNGIncoming(id: notice.id, purpose: "reimbursement", date: date, roundingCents: 5000, reimbursementExpenseIDs: [entry.id])
        XCTAssertEqual(ledger.expenses[0].reimbursement?.outstanding, 0)
        XCTAssertEqual(ledger.expenses[0].reimbursement?.receipts.first?.date, date)
        XCTAssertEqual(ledger.bankBalance(account), 35000)
        XCTAssertTrue(ledger.tngNotices[0].isConfirmedIncome)
        XCTAssertEqual(ledger.tngNotices[0].confirmedIncomeCents, 5000)
        let source = IncomeSourceKey.notice(notice.id)
        XCTAssertEqual(ledger.incomeSource(source)?.cents, 5000)
        // Only the extra can go into a budget.
        let outcome = try XCTUnwrap(ledger.settleNewIncome(source: source, autoPercent: 100))
        XCTAssertEqual(outcome.cents, 5000)
        XCTAssertEqual(outcome.automatic, 5000)
        XCTAssertEqual(ledger.allocatedTotal(for: source), 5000)
        var restored = try JSONDecoder().decode(Ledger.self, from: JSONEncoder().encode(ledger)).validated()
        XCTAssertEqual(restored.incomeSource(source)?.cents, 5000)
        // Undoing the receipt reopens the claim and takes the extra out of the budget.
        try restored.reopenTNGIncoming(id: notice.id)
        XCTAssertFalse(restored.tngNotices[0].isConfirmedIncome)
        XCTAssertTrue(restored.budgetAllocations.isEmpty)
        XCTAssertEqual(restored.expenses[0].reimbursement?.outstanding, 30000)
        // The money really arrived, so it stays in the wallet while it waits for review again.
        XCTAssertEqual(restored.tngNotices[0].status, "pending")
        XCTAssertEqual(restored.bankBalance(account), 35000)
    }

    func testReimbursementRoundingUsesActualBankReceiptAndCanUndo() throws {
        let date = Date().addingTimeInterval(-60)
        let account = BankAccount(name: "TNG", openingCents: 0, openingDate: date.addingTimeInterval(-3600), institution: "TNG eWallet", automaticSource: "TNG")
        var ledger = Ledger(); ledger.bankAccounts = [account]
        var entry = Expense(merchant: "Advance", cents: 39900, date: date)
        entry.reimbursement = ReimbursementClaim(recipient: "Dad", cents: 39900)
        ledger.expenses = [entry]
        let notice = TNGNotice(bankAccountID: account.id, body: "Received RM400", title: "", date: date, usesReceivedDate: true, kind: "unknown", status: "pending", cents: 40000, party: "Dad")
        ledger.tngNotices = [notice]
        XCTAssertThrowsError(try ledger.resolveNotice(id: notice.id, purpose: "reimbursement", party: "Dad", cents: 40000, date: date, reimbursementExpenseIDs: [entry.id]))
        XCTAssertEqual(ledger.expenses[0].reimbursement?.received, 0)
        XCTAssertThrowsError(try ledger.resolveNotice(id: notice.id, purpose: "reimbursement", party: "Dad", cents: 40000, date: date, reimbursementExpenseIDs: [entry.id], reimbursementRoundingCents: 50))
        try ledger.resolveNotice(id: notice.id, purpose: "reimbursement", party: "Dad", cents: 40000, date: date, reimbursementExpenseIDs: [entry.id], reimbursementRoundingCents: 100)
        XCTAssertEqual(ledger.expenses[0].reimbursement?.received, 39900)
        XCTAssertEqual(ledger.expenses[0].reimbursement?.outstanding, 0)
        XCTAssertEqual(ledger.bankBalance(account), 40000)
        XCTAssertEqual(ledger.tngNotices[0].reimbursementRoundingCents, 100)
        // The extra RM1 is kept as income; the claim itself never is.
        XCTAssertTrue(ledger.tngNotices[0].isConfirmedIncome)
        XCTAssertEqual(ledger.tngNotices[0].confirmedIncomeCents, 100)
        var restored = try JSONDecoder().decode(Ledger.self, from: JSONEncoder().encode(ledger))
        XCTAssertEqual(restored.tngNotices[0].reimbursementRoundingCents, 100)
        try restored.reopenTNGIncoming(id: notice.id)
        XCTAssertNil(restored.tngNotices[0].reimbursementRoundingCents)
        XCTAssertEqual(restored.expenses[0].reimbursement?.outstanding, 39900)
    }

    func testMultiClaimReceiptAllocatesOnceAndUndoRestoresAll() throws {
        let date = Date().addingTimeInterval(-60)
        var ledger = Ledger()
        var first = Expense(merchant: "Older", cents: 20000, date: date.addingTimeInterval(-86400))
        first.reimbursement = ReimbursementClaim(recipient: "Company", cents: 20000)
        var second = Expense(merchant: "Newer", cents: 30000, date: date)
        second.reimbursement = ReimbursementClaim(recipient: "Company", cents: 30000)
        ledger.expenses = [second, first]
        let notice = TNGNotice(body: "Received RM350", title: "", date: date, usesReceivedDate: false, kind: "incoming", status: "pending", cents: 35000, party: "Company")
        ledger.tngNotices = [notice]
        let selected: Set<String> = [first.id, second.id]
        let preview = try ledger.previewReimbursement(cents: 35000, date: date, selected: selected)
        XCTAssertEqual(preview.map(\.expenseID), [first.id, second.id])
        XCTAssertEqual(preview.map(\.cents), [20000, 15000])
        XCTAssertThrowsError(try ledger.previewReimbursement(cents: 35000, date: date, selected: [first.id, "missing"]))
        try ledger.resolveTNGIncoming(id: notice.id, purpose: "reimbursement", date: date, reimbursementExpenseIDs: selected)
        XCTAssertEqual(ledger.expenses[0].reimbursement?.outstanding, 15000)
        XCTAssertEqual(ledger.expenses[1].reimbursement?.outstanding, 0)
        XCTAssertThrowsError(try ledger.deleteLedgerExpense(ledger.expenses[0]))
        let payment = TNGNotice(body: "Paid RM200", title: "", date: first.date, usesReceivedDate: false, kind: "payment", status: "recorded", cents: first.cents, party: "Older", expenseID: first.id)
        ledger.tngNotices.append(payment)
        XCTAssertThrowsError(try ledger.deleteAutomaticRecord(payment))
        XCTAssertNotNil(ledger.expenses.first { $0.id == first.id })
        XCTAssertThrowsError(try ledger.resolveTNGIncoming(id: notice.id, purpose: "reimbursement", date: date, reimbursementExpenseIDs: selected))
        let removed = try ledger.deleteAutomaticRecord(ledger.tngNotices[0])
        XCTAssertEqual(ledger.expenses[0].reimbursement?.outstanding, 30000)
        XCTAssertEqual(ledger.expenses[1].reimbursement?.outstanding, 20000)
        try ledger.restoreDeletedRecords([removed])
        try ledger.undoReimbursementReceipt(expense: ledger.expenses[0], receiptID: ledger.expenses[0].reimbursement!.receipts[0].id)
        XCTAssertEqual(ledger.expenses[0].reimbursement?.outstanding, 30000)
        XCTAssertEqual(ledger.expenses[1].reimbursement?.outstanding, 20000)
    }

    func testManualReimbursementRoundingPreservesClaimAmount() throws {
        let date = Date().addingTimeInterval(-60)
        var entry = Expense(merchant: "Advance", cents: 39900, date: date)
        entry.reimbursement = ReimbursementClaim(recipient: "Company", cents: 39900)
        var ledger = Ledger(expenses: [entry])
        try ledger.receiveReimbursement(expense: entry, receipt: ReimbursementReceipt(cents: 39900, date: date, roundingCents: 100))
        XCTAssertEqual(ledger.expenses[0].reimbursement?.received, 39900)
        XCTAssertEqual(ledger.expenses[0].reimbursement?.receipts[0].roundingCents, 100)
        try ledger.undoReimbursementReceipt(expense: ledger.expenses[0], receiptID: ledger.expenses[0].reimbursement!.receipts[0].id)
        XCTAssertEqual(ledger.expenses[0].reimbursement?.outstanding, 39900)
    }

    func testFilteredAdsAreQuietBoundedRecoverableAndExcludeOTP() throws {
        var ledger = Ledger()
        for i in 0..<55 {
            let result = try ledger.applyDelivery(AutomationDelivery(kind: "notification", body: "Save RM10 with code DEAL\(i). Apply now!"))
            XCTAssertFalse(result.shouldNotify)
        }
        XCTAssertTrue(ledger.expenses.isEmpty)
        XCTAssertTrue(ledger.tngNotices.isEmpty)
        XCTAssertEqual(ledger.filteredNotifications.count, 50)
        _ = try ledger.receiveTNG(body: "Promo OTP: 123456. Pay RM50", title: "Promo", date: nil, eventID: nil)
        XCTAssertEqual(ledger.filteredNotifications.count, 50)
        let item = ledger.filteredNotifications[0]
        var restored = try JSONDecoder().decode(Ledger.self, from: JSONEncoder().encode(ledger))
        try restored.restoreFilteredNotification(id: item.id)
        XCTAssertEqual(restored.tngNotices[0].body, item.body)
        XCTAssertEqual(restored.tngNotices[0].status, "pending")
        XCTAssertTrue(restored.expenses.isEmpty)
        XCTAssertEqual(restored.filteredNotifications.count, 49)
        XCTAssertThrowsError(try restored.restoreFilteredNotification(id: item.id))
        XCTAssertFalse(isNonTransactionNotification("You have paid RM25.00 to CAFE. Shop now for discounts!", title: "Payment successful"))
        XCTAssertTrue(isNonTransactionNotification("You have received a RM10 voucher. Tap to redeem now", title: "TNG"))
    }

    func testUnknownNotificationReviewCanResolveReimbursement() throws {
        let date = Date().addingTimeInterval(-3600)
        var ledger = Ledger()
        var entry = Expense(merchant: "Advance", cents: 50000, date: date)
        entry.reimbursement = ReimbursementClaim(recipient: "Dad", cents: 50000)
        ledger.expenses = [entry]
        let notice = TNGNotice(body: "Transfer RM350", title: "", date: date, usesReceivedDate: true, kind: "unknown", status: "pending", cents: 35000, party: "Dad", possibleDuplicate: true)
        ledger.tngNotices = [notice]
        XCTAssertThrowsError(try ledger.resolveNotice(id: notice.id, purpose: "reimbursement", party: "Dad", cents: 35000, date: date, relatedID: entry.id))
        XCTAssertEqual(ledger.tngNotices[0].kind, "unknown")
        XCTAssertThrowsError(try ledger.resolveNotice(id: notice.id, purpose: "reimbursement", party: "Dad", cents: 35000, date: date, distinctConfirmed: true))
        try ledger.resolveNotice(id: notice.id, purpose: "reimbursement", party: "Dad", cents: 35000, date: date, relatedID: entry.id, distinctConfirmed: true)
        XCTAssertEqual(ledger.tngNotices[0].status, "reimbursement")
        XCTAssertFalse(ledger.tngNotices[0].isConfirmedIncome)
        XCTAssertEqual(ledger.expenses[0].reimbursement?.received, 35000)
        XCTAssertEqual(ledger.expenses[0].reimbursement?.outstanding, 15000)
        XCTAssertEqual(ledger.expenses.count, 1)
        try ledger.reopenTNGIncoming(id: notice.id)
        XCTAssertEqual(ledger.expenses[0].reimbursement?.received, 0)
        XCTAssertEqual(ledger.tngNotices[0].status, "pending")
    }
    func testIncomingReimbursementLinksOnceAndReopens() throws {
        let date = Date().addingTimeInterval(-3600)
        var ledger = Ledger()
        var entry = Expense(merchant: "Parking Fee", cents: 500, date: date)
        entry.reimbursement = ReimbursementClaim(recipient: "Company", cents: 500)
        ledger.expenses = [entry]
        let notice = TNGNotice(body: "Received RM 3.00", title: "Incoming", date: date, usesReceivedDate: false, kind: "incoming", status: "pending", cents: 300, party: "Company")
        ledger.tngNotices = [notice]
        try ledger.resolveTNGIncoming(id: notice.id, purpose: "reimbursement", date: date, reimbursementExpenseID: entry.id)
        XCTAssertEqual(ledger.expenses[0].reimbursement?.received, 300)
        XCTAssertEqual(ledger.expenses[0].reimbursement?.outstanding, 200)
        XCTAssertFalse(ledger.tngNotices[0].isConfirmedIncome)
        XCTAssertEqual(ledger.expenses.count, 1)
        XCTAssertThrowsError(try ledger.resolveTNGIncoming(id: notice.id, purpose: "reimbursement", date: date, reimbursementExpenseID: entry.id))
        let restored = try JSONDecoder().decode(Ledger.self, from: JSONEncoder().encode(ledger))
        XCTAssertEqual(restored.expenses[0].reimbursement?.receipts.first?.noticeID, notice.id)
        try ledger.undoReimbursementReceipt(expense: ledger.expenses[0], receiptID: ledger.expenses[0].reimbursement!.receipts[0].id)
        XCTAssertEqual(ledger.tngNotices[0].status, "pending")
        XCTAssertEqual(ledger.expenses[0].reimbursement?.received, 0)
        ledger.tngNotices[0].cents = 600
        XCTAssertThrowsError(try ledger.resolveTNGIncoming(id: notice.id, purpose: "reimbursement", date: date, reimbursementExpenseID: entry.id))
        XCTAssertEqual(ledger.tngNotices[0].status, "pending")
    }
    func testPromotionalNotificationsDoNotEnterLedger() throws {
        for body in ["Spend RM20 and get RM5. Shop now!", "Pay with TNG and win RM100!", "Tap to redeem your RM10 voucher"] {
            var ledger = Ledger()
            XCTAssertTrue(isNonTransactionNotification(body, title: "TNG eWallet"))
            _ = try ledger.receiveTNG(body: body, title: "TNG eWallet", date: nil, eventID: nil, sourceApp: "TNG")
            XCTAssertTrue(ledger.expenses.isEmpty)
            XCTAssertTrue(ledger.tngNotices.isEmpty)
        }
        XCTAssertFalse(isNonTransactionNotification("RM 2.21 was deducted via RFID for toll payment on 10-Nov-2026 16:35", title: "Successful Toll Payment"))
        XCTAssertFalse(isNonTransactionNotification("RM5 cashback has been credited to your wallet", title: "Cashback received"))
    }
    func testCampaignRewardsAreFilteredWithoutPostingOrRequestingReview() throws {
        let campaigns = [
            ("TNG eWallet", "You have received RM10 voucher. Use it today!"),
            ("TNG eWallet", "You have received RM10 cashback voucher. Redeem now!"),
            ("Rewards", "RM5 cashback is waiting for you. Claim your reward!"),
            ("Bank", "You are eligible for RM50 cashback on your next payment."),
            ("Grab", "Pay just RM1 for your next ride. Free delivery today!"),
            ("TNG", "Get RM5 off your next payment"),
            ("TNG", "RM5 cashback has been credited when you spend RM50. Claim now!"),
            ("TNG", "When you've paid RM20 you can receive RM5 cashback. Tap to claim."),
            ("TNG", "Cashback will be credited after your next purchase of RM50"),
            ("TNG", "您已收到RM10优惠券，点击领取"),
            ("TNG", "您的返现资格已解锁，消费满RM50可获RM5"),
            ("Grab", "车费低至RM1，立即下单，限时免运费"),
            ("TNG", "Anda telah menerima RM5 baucar. Tebus sekarang!"),
            ("Bank", "Anda layak mendapat pulangan tunai RM10. Tuntut sekarang"),
            ("Grab", "Bayar hanya RM1. Penghantaran percuma hari ini"),
            ("TNG", "You have received ＲＭ１０ voucher. Claim now!"),
            ("TNG", "RM5 cash\u{2060}back available. Claim now!"),
            ("TNG", "You have received RM10 in vouchers. Tap to view."),
            ("TNG", "You have received RM10 worth of reward points."),
            ("TNG", "Anda telah menerima RM10 dalam bentuk baucar."),
            ("TNG", "Anda menerima RM10 dalam bentuk kupon."),
            ("TNG", "Anda telah menerima RM10 baucar."),
            ("TNG", "You have received RM10 cashback once you complete 3 payments."),
            ("TNG", "RM5 cashback has been credited after you spend RM50."),
            ("TNG", "Reload RM50 to enter our lucky draw."),
            ("TNG", "Transfer RM10 for a chance to win a phone."),
            ("TNG", "充值RM50赢取大奖"),
            ("TNG", "TNG付款RM10抽奖赢大奖"),
            ("TNG", "Tambah nilai RM50 untuk menang hadiah."),
            ("Bank", "Credit limit RM5000 available for you. Transfer funds with ease."),
            ("Bank", "Apply for financing RM1000. Get funds transferred to your account."),
            ("TNG", "Get RM5 cash\u{200B}back on your next payment."),
            ("TNG", "You have received ＲＭ１０ in vouchers. Tap to view.")
        ]
        for (title, body) in campaigns {
            var ledger = Ledger()
            let account = BankAccount(name: "TNG", openingCents: 10000, openingDate: Date().addingTimeInterval(-3600), institution: "TNG eWallet")
            ledger.bankAccounts = [account]
            XCTAssertTrue(isNonTransactionNotification(body, title: title), body)
            XCTAssertFalse(shouldReviewFinancialNotification(body, title: title), body)
            XCTAssertNil(parseFinancialNotification(body, title: title), body)
            let result = try ledger.applyDelivery(AutomationDelivery(kind: "notification", body: body, title: title, eventID: "ad-reference"))
            XCTAssertFalse(result.shouldNotify, body)
            XCTAssertTrue(ledger.expenses.isEmpty, body)
            XCTAssertTrue(ledger.tngNotices.isEmpty, body)
            XCTAssertEqual(ledger.bankAccounts, [account])
            XCTAssertEqual(ledger.bankBalance(account), 10000, body)
            XCTAssertEqual(ledger.filteredNotifications.count, 1, body)
        }
    }
    func testCompletedReceiptsKeepMoneyDespiteMarketingFooters() {
        for body in [
            "You have paid RM25.50 to Cafe. Claim your reward now!",
            "RM5.25 cashback has been credited to your wallet. Tap to redeem a voucher.",
            "Cashback of RM10.00 credited to your account. Free delivery today!",
            "Your Visa 5785 has been charged MYR 41.88 for booking ABC. Get RM5 off your next ride.",
            "You have paid SGD25.50 to Cafe. Claim your reward now!",
            "You have paid RM25.50 to IF Cafe. Shop now!",
            "Payment successful\nYou have paid RM25.50 to Cafe. Shop now!",
            "已到账RM5.25。立即领取优惠券",
            "Anda telah membayar RM25.50. Tebus sekarang!",
            "Anda telah menerima RM10 daripada Ali.",
            "Anda telah menerima RM10 daripada Ali. Anda menerima RM5 dalam bentuk baucar.",
            "RM 30.00 received from JAMES for ME. Reload RM50 to enter our lucky draw.",
            "We've reviewed your GrabFood report and issued you a refund of MYR 25.45. Free delivery today!",
            "Your account has been credited RM1000. Apply for financing today.",
            "RM10 has been credited to your account. You have received RM5 in vouchers."
        ] {
            XCTAssertFalse(isNonTransactionNotification(body, title: ""), body)
        }
        for body in ["Payment RM18.50 at Cafe. Tap to view your receipt.",
                     "Refund RM20.00 to your card. Click here to see details."] {
            XCTAssertFalse(isNonTransactionNotification(body, title: ""), body)
            XCTAssertTrue(shouldReviewFinancialNotification(body, title: ""), body)
        }
    }
    func testStreetParkingAutomaticallyRecordsRoundedHoursOnce() throws {
        var session = ParkingSession()
        session.startedAt = Date(timeIntervalSince1970: 1794355200)
        session.automaticStreetFee = true
        for (seconds, cents) in [(1, 60), (3599, 60), (3600, 60), (3601, 120), (7200, 120)] {
            XCTAssertEqual(session.streetFeeCents(at: session.startedAt.addingTimeInterval(Double(seconds))), cents)
        }
        XCTAssertNil(session.streetFeeCents(at: session.startedAt.addingTimeInterval(-1)))
        var ledger = Ledger()
        let wallet = BankAccount(name: "TNG", openingCents: 10000, openingDate: session.startedAt, institution: "TNG eWallet")
        ledger.bankAccounts = [wallet]
        let end = session.startedAt.addingTimeInterval(3601)
        let id = try session.recordStreetFee(in: &ledger, at: end)
        XCTAssertEqual(ledger.expenses.count, 1)
        XCTAssertEqual(ledger.expenses.first?.cents, 120)
        XCTAssertEqual(ledger.expenses.first?.bankAccountID, wallet.id)
        XCTAssertEqual(ledger.expenses.first?.merchant, "Parking Fee")
        XCTAssertEqual(try session.recordStreetFee(in: &ledger, at: end.addingTimeInterval(3600)), id)
        XCTAssertEqual(ledger.expenses.count, 1)
        var paid = ParkingSession()
        paid.startedAt = session.startedAt; paid.automaticStreetFee = true; paid.paidCents = 180
        var actual = Ledger()
        actual.bankAccounts = [wallet]
        _ = try paid.recordStreetFee(in: &actual, at: end)
        XCTAssertEqual(actual.expenses.first?.cents, 180)
        var duplicate = Ledger()
        duplicate.expenses.append(Expense(merchant: "Parking payment", cents: 120, date: end, source: "TNG"))
        XCTAssertThrowsError(try session.recordStreetFee(in: &duplicate, at: end))
        XCTAssertEqual(duplicate.expenses.count, 1)
        var sameAmount = Ledger()
        sameAmount.expenses.append(Expense(merchant: "Council", cents: 120, date: session.startedAt, source: "TNG"))
        XCTAssertThrowsError(try session.recordStreetFee(in: &sameAmount, at: end))
        XCTAssertEqual(sameAmount.expenses.count, 1)
        session.automaticStreetFee = nil
        var legacy = Ledger()
        XCTAssertNil(try session.recordStreetFee(in: &legacy, at: end))
        XCTAssertTrue(legacy.expenses.isEmpty)
    }
    func testParkingFeeRetainsStartLocationAndDoesNotGuessMissingLocation() throws {
        var session = ParkingSession()
        session.startedAt = Date(timeIntervalSince1970: 1_794_355_200)
        session.automaticStreetFee = true
        session.place = ExpensePlace(name: "Jalan SS 2/61", address: "Petaling Jaya",
            latitude: 3.12, longitude: 101.62, accuracyMeters: 12, capturedAt: session.startedAt)
        var ledger = Ledger()
        ledger.bankAccounts = [BankAccount(name: "TNG", openingCents: 10000,
            openingDate: session.startedAt, institution: "TNG eWallet")]
        let id = try session.recordStreetFee(in: &ledger, at: session.startedAt.addingTimeInterval(7200))
        XCTAssertEqual(ledger.expenses.first?.merchant, "Parking Fee · Jalan SS 2/61")
        XCTAssertEqual(ledger.expenses.first?.place, session.place)
        XCTAssertEqual(ledger.expenses.first?.cents, 120)
        XCTAssertEqual(try session.recordStreetFee(in: &ledger, at: session.startedAt.addingTimeInterval(8000)), id)
        XCTAssertEqual(ledger.expenses.count, 1)
        session.place?.accuracyMeters = 400
        XCTAssertEqual(session.expenseMerchant, "Parking Fee")
        XCTAssertNil(session.expensePlace)
        session.place?.accuracyMeters = 12
        session.place?.capturedAt = session.startedAt.addingTimeInterval(-3600)
        XCTAssertNil(session.expensePlace)
        session.place = ExpensePlace(name: "Current location", latitude: 3, longitude: 101)
        XCTAssertEqual(session.expenseMerchant, "Parking Fee")
        session.place = nil
        XCTAssertEqual(session.expenseMerchant, "Parking Fee")
    }
    func testParkingAccountAndFreshVehicleDraft() throws {
        var ledger = Ledger()
        XCTAssertThrowsError(try ledger.parkingTNGAccountID())
        let date = Date()
        let wallet = BankAccount(name: "Wallet", openingCents: 0, openingDate: date, institution: "TNG eWallet")
        let card = BankAccount(name: "TNG Card", openingCents: 0, openingDate: date, institution: "TNG Card")
        ledger.bankAccounts = [card, wallet]
        XCTAssertEqual(try ledger.parkingTNGAccountID(), wallet.id)
        ledger.bankAccounts.append(BankAccount(name: "Other wallet", openingCents: 0, openingDate: date, institution: "TNG eWallet"))
        XCTAssertThrowsError(try ledger.parkingTNGAccountID())
        ledger.bankAccounts[1].automaticSource = "TNG"
        XCTAssertEqual(try ledger.parkingTNGAccountID(), wallet.id)
        var old = ParkingVehicle(); old.brand = "Toyota"; old.model = "Corolla Altis"
        let edit = ParkingVehicleEditorRoute(plate: "W9321A", vehicle: old, adding: false)
        let add = ParkingVehicleEditorRoute()
        XCTAssertTrue(add.adding)
        XCTAssertEqual(add.plate, "")
        XCTAssertEqual(add.vehicle.brand, "")
        XCTAssertNotEqual(add.id, edit.id)
        XCTAssertEqual(edit.vehicle.brand, "Toyota")
    }
    func testApplePayRejectsInvalidInputsWithoutWritingMoney() throws {
        var ledger = Ledger()
        let date = Date()
        for amount in [0.0, -2.0, 1.234] {
            XCTAssertThrowsError(try ledger.addPayment(amount: amount, merchant: "Cafe", currency: "MYR", date: date, eventID: nil))
        }
        XCTAssertThrowsError(try ledger.addPayment(amount: 2.21, merchant: "Cafe", currency: "UNKNOWN", date: date, eventID: nil))
        XCTAssertThrowsError(try ledger.addPayment(amount: 2.21, merchant: "Cafe", currency: "MYR", date: Date(timeIntervalSince1970: -1), eventID: nil))
        XCTAssertTrue(ledger.expenses.isEmpty)
        XCTAssertTrue(try ledger.addPayment(amount: 2.21, merchant: "Cafe", currency: "MYR", date: date, eventID: "valid-payment"))
        XCTAssertEqual(ledger.expenses.last?.cents, 221)
        XCTAssertTrue(try ledger.addPayment(amount: 5.20, merchant: "Shop", currency: " rm ", date: Date(timeIntervalSince1970: 1794355200), eventID: "ringgit-alias"))
        XCTAssertEqual(ledger.expenses.last?.cents, 520)
    }
    func testAutomaticNoticeModesKeepExceptionsImmediate() {
        for mode in AutomaticNoticeMode.allCases {
            XCTAssertTrue(mode.deliversImmediately(recorded: false))
        }
        XCTAssertTrue(AutomaticNoticeMode.every.deliversImmediately(recorded: true))
        XCTAssertFalse(AutomaticNoticeMode.daily.deliversImmediately(recorded: true))
        XCTAssertFalse(AutomaticNoticeMode.attention.deliversImmediately(recorded: true))
    }
    func testSummaryBannerHasAUsableDestination() {
        let notice = ForegroundLedgerNotice(title: "Summary", message: "Ready", userInfo: ["recordID": "daily", "recordKind": "summary"])
        XCTAssertEqual(notice.destination?["kind"], "summary")
        XCTAssertEqual(notice.destination?["recordID"], "daily")
    }
    func testBatchCategoryIsAtomicAndLearnsOnlyWhenRequested() throws {
        let first = Expense(id: "category-one", merchant: "Cafe", cents: 500, date: Date())
        let second = Expense(id: "category-two", merchant: "Shop", cents: 800, date: Date())
        var ledger = Ledger(expenses: [first, second])
        let category = try XCTUnwrap(ledger.categoryNames.first(where: { $0 != first.category }))
        var stale = second; stale.cents += 1
        XCTAssertThrowsError(try ledger.categorise([first, stale], as: category, remember: true))
        XCTAssertEqual(ledger.expenses, [first, second])
        XCTAssertTrue(ledger.merchantCategories.isEmpty)
        XCTAssertThrowsError(try ledger.categorise([first, first], as: category, remember: true))
        try ledger.categorise([first, second], as: category, remember: false)
        XCTAssertTrue(ledger.expenses.allSatisfy { $0.category == category })
        XCTAssertTrue(ledger.merchantCategories.isEmpty)
        let updated = ledger.expenses
        try ledger.categorise(updated, as: category, remember: true)
        XCTAssertEqual(ledger.merchantCategories[friendKey("Cafe")], category)
        XCTAssertEqual(ledger.merchantCategories[friendKey("Shop")], category)
        XCTAssertEqual(ledger.expenses.map(\.cents), [500, 800])
    }
    func testNotificationOpensExactRecordedEntryAndResolvesReviewedNotice() {
        let entry = Expense(id: "auto-entry", merchant: "Cafe", cents: 500, date: Date())
        var ledger = Ledger(expenses: [entry])
        ledger.tngNotices = [TNGNotice(id: "old-review", body: "Payment", title: "Bank", date: entry.date,
            usesReceivedDate: false, kind: "payment", status: "recorded", cents: 500, party: "Cafe", expenseID: entry.id)]
        let direct = NotificationDestination(recordID: entry.id, kind: "expense", action: "edit")
        let reviewed = NotificationDestination(recordID: "old-review", kind: "notice", action: "view")
        XCTAssertEqual(direct.expenseID(in: ledger), entry.id)
        XCTAssertEqual(reviewed.expenseID(in: ledger), entry.id)
        XCTAssertNil(NotificationDestination(recordID: entry.id, kind: "recurring", action: "view").expenseID(in: ledger))
        ledger.expenses.removeAll()
        XCTAssertNil(direct.expenseID(in: ledger))
        XCTAssertNil(reviewed.expenseID(in: ledger))
    }
    func testVehicleBodyMatchingPreservesManualChoiceAndLegacyData() throws {
        let legacy = Data(#"{"brand":"Perodua","model":"Myvi","year":"2022","color":"blue","body":"car"}"#.utf8)
        var vehicle = try JSONDecoder().decode(ParkingVehicle.self, from: legacy)
        XCTAssertEqual(vehicle.displayBody, "hatchback")
        vehicle.bodyOverride = "sedan"
        XCTAssertEqual(try JSONDecoder().decode(ParkingVehicle.self, from: JSONEncoder().encode(vehicle)).displayBody, "sedan")
        XCTAssertEqual(ParkingVehicle(brand: "Toyota", model: "Hilux").displayBody, "pickup")
        XCTAssertEqual(ParkingVehicle(brand: "Perodua", model: "Alza").displayBody, "mpv")
        XCTAssertEqual(ParkingVehicle(brand: "Unknown", model: "Custom", body: "suv").displayBody, "suv")
    }
    func testParkingRenewalOnlyRecordsUnrecordedDifference() {
        let first = Expense(merchant: "Parking", cents: 300, date: Date())
        let renewal = Expense(merchant: "Parking", cents: 200, date: Date())
        var session = ParkingSession()
        session.expenseID = first.id; session.paidCents = 500
        XCTAssertEqual(session.renewalDifference(expenses: [first]), 200)
        session.renewalExpenseIDs = [renewal.id]
        XCTAssertNil(session.renewalDifference(expenses: [first, renewal]))
        session.paidCents = 600
        XCTAssertEqual(session.renewalDifference(expenses: [first, renewal]), 100)
        XCTAssertNil(session.renewalDifference(expenses: [first]))
        session.paidCents = 200
        XCTAssertNil(session.renewalDifference(expenses: [first, renewal]))
    }
    func testParkingVehiclePreservesOldSessionsAndSnapshots() throws {
        var session = ParkingSession()
        let legacy = try JSONEncoder().encode(session)
        XCTAssertNil(try JSONDecoder().decode(ParkingSession.self, from: legacy).vehicle)
        var vehicle = ParkingVehicle(brand: "Perodua", model: "Myvi", year: "2022", color: "blue", body: "car")
        session.vehicle = vehicle
        vehicle.model = "Axia"
        let restored = try JSONDecoder().decode(ParkingSession.self, from: JSONEncoder().encode(session))
        XCTAssertEqual(restored.vehicle?.model, "Myvi")
        XCTAssertEqual(restored.vehicle?.color, "blue")
    }
    func testParkingDurationStopsAtEndAndNeverBecomesNegative() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        var session = ParkingSession(); session.startedAt = start
        XCTAssertEqual(session.durationMinutes(now: start.addingTimeInterval(3660)), 61)
        XCTAssertEqual(session.durationMinutes(now: start.addingTimeInterval(-60)), 0)
        session.endedAt = start.addingTimeInterval(7200)
        XCTAssertEqual(session.durationMinutes(now: start.addingTimeInterval(14400)), 120)
    }
    func testParkingHintsRequireCompleteEndDateAndKeepAmountChoices() {
        let hints = ParkingReceiptHints(text: "RM 3.00\nMYR 5.00\nRM 3.00\nLocation: Mall A\nPaid until: 08/11/2026 15:30")
        XCTAssertEqual(hints.amounts, ["3.00", "5.00"])
        XCTAssertEqual(hints.places, ["Mall A"])
        XCTAssertEqual(hints.endDates.count, 1)
        XCTAssertTrue(ParkingReceiptHints(text: "Paid until: 15:30").endDates.isEmpty)
        XCTAssertTrue(ParkingReceiptHints(text: "08/11/2026 15:30").endDates.isEmpty)
    }
    func testParkingReminderSkipsPastAndEndedSessions() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        var session = ParkingSession()
        XCTAssertNil(session.reminderDate(now: now))
        session.paidUntil = now.addingTimeInterval(3600)
        XCTAssertEqual(session.reminderDate(now: now), now.addingTimeInterval(3000))
        XCTAssertNil(session.reminderDate(now: now.addingTimeInterval(3000)))
        session.endedAt = now
        XCTAssertNil(session.reminderDate(now: now))
    }
    func testParkingExpenseRequiresDuplicateReviewWithoutScreenshotSource() throws {
        let existing = Expense(merchant: "Parking", cents: 300, date: Date().addingTimeInterval(-60))
        let ledger = Ledger(expenses: [existing])
        var entry = Expense(merchant: "Parking", cents: 300, date: existing.date, source: "手动")
        entry.bankAccountID = "parking-payment-account"
        XCTAssertThrowsError(try ledger.validateScreenshotImport(entry, acknowledged: [], forceReview: true))
        XCTAssertNoThrow(try ledger.validateScreenshotImport(entry, acknowledged: ["expense:" + existing.id], forceReview: true))
        entry.bankAccountID = nil
        XCTAssertThrowsError(try ledger.validateScreenshotImport(entry, acknowledged: ["expense:" + existing.id], forceReview: true))
    }
    func testScreenshotAIOnlyAllowsCompletedMYRPurchases() {
        func draft(kind: String = "payment", completed: Bool = true, currency: String = "MYR", amount: String = "3.00") -> ScreenshotAIDraft {
            ScreenshotAIDraft(merchant: "Parking", amount: amount, date: "2026-09-02", currency: currency, kind: kind, description: "Parking fee", completed: completed)
        }
        XCTAssertTrue(draft().eligible)
        for kind in ["transfer", "incoming", "refund", "topup", "unknown"] { XCTAssertFalse(draft(kind: kind).eligible) }
        XCTAssertFalse(draft(completed: false).eligible)
        XCTAssertFalse(draft(currency: "").eligible)
        XCTAssertFalse(draft(amount: "0.00").eligible)
    }
    func testScreenshotDraftOnlyPrefillsExplicitSingleMYRAmount() {
        let draft = ScreenshotPaymentDraft.parse("Payment successful\nMerchant: Mall Parking\nRM 3.00\n2026-09-02")
        XCTAssertEqual(draft.amount, "3.00")
        XCTAssertEqual(draft.merchant, "Mall Parking")
        XCTAssertTrue(draft.parking)
        XCTAssertFalse(draft.blocked)
        XCTAssertNotNil(draft.date)
        XCTAssertEqual(ScreenshotPaymentDraft.parse("RM 3.00\nBalance RM 50.00").amount, "")
        XCTAssertEqual(ScreenshotPaymentDraft.parse("SGD 3.00").amount, "")
        XCTAssertEqual(ScreenshotPaymentDraft.parse("Transaction 123456\n3.00").amount, "")
        XCTAssertEqual(ScreenshotPaymentDraft.parse("MYR 1,234.50").amount, "1234.50")
        for text in ["Pending RM 3.00", "Failed RM 3.00", "Refund RM 3.00", "Transfer RM 3.00", "Received RM 3.00", "Reload RM 3.00"] {
            XCTAssertTrue(ScreenshotPaymentDraft.parse(text).blocked, text)
        }
    }
    func testScreenshotDuplicateReviewRechecksLedgerAndPreservesBalance() throws {
        let now = Date()
        let account = BankAccount(name: "TNG", openingCents: 10000, openingDate: now.addingTimeInterval(-86400))
        var ledger = Ledger()
        ledger.bankAccounts = [account]
        let entry = Expense(bankAccountID: account.id, id: "screenshot-example", merchant: "Parking", cents: 300, date: now, source: "交易截图")
        try ledger.validateScreenshotImport(entry, acknowledged: [])
        ledger.expenses.append(entry)
        XCTAssertEqual(ledger.bankBalance(account), 9700)
        XCTAssertThrowsError(try ledger.validateScreenshotImport(entry, acknowledged: ["expense:" + entry.id]))
        var different = entry; different.id = "screenshot-cropped"
        XCTAssertThrowsError(try ledger.validateScreenshotImport(different, acknowledged: []))
        let checked = ledger.screenshotMatches(cents: 300, date: now)
        try ledger.validateScreenshotImport(different, acknowledged: checked)
        ledger.tngNotices.append(TNGNotice(body: "Payment RM 3.00", title: "TNG", date: now, usesReceivedDate: false, kind: "payment", status: "pending", cents: 300, party: "Parking"))
        XCTAssertThrowsError(try ledger.validateScreenshotImport(different, acknowledged: checked))
        XCTAssertEqual(ledger.bankBalance(account), 9700)
        different.bankAccountID = nil
        XCTAssertThrowsError(try ledger.validateScreenshotImport(different, acknowledged: ledger.screenshotMatches(cents: 300, date: now)))
    }
    func testTravelBudgetUsesPersonalShareWithoutDoubleCountingOrRepaymentIncome() throws {
        let now = Date()
        let trip = TravelBook(name: "Penang", start: now, end: now, budget: 100000)
        var entry = Expense(merchant: "Lunch", cents: 10000, date: now, shares: [Share(name: "Amy", cents: 6000)])
        var ledger = Ledger(expenses: [entry], budgets: [monthKey(now): 3000])
        try ledger.saveTrip(trip)
        XCTAssertNotNil(BudgetAlertCandidate.make(ledger: ledger, now: now))
        try ledger.assignTrip(trip.id, expenseIDs: [entry.id])
        XCTAssertEqual(ledger.expenses.count, 1)
        XCTAssertEqual(ledger.spending(in: now), 4000)
        XCTAssertEqual(ledger.tripSpending(trip.id), 4000)
        XCTAssertEqual(ledger.dailyBudgetSpending(in: now), 0)
        XCTAssertNil(BudgetAlertCandidate.make(ledger: ledger, now: now))
        XCTAssertEqual(trip.budget - ledger.tripSpending(trip.id), 96000)
        ledger.expenses[0].shares[0].repayments = [Repayment(cents: 6000)]
        XCTAssertEqual(ledger.tripSpending(trip.id), 4000)
        XCTAssertEqual(ledger.friendDebtItems.first?.balance, 0)
        try ledger.assignTrip(nil, expenseIDs: [entry.id])
        XCTAssertEqual(ledger.dailyBudgetSpending(in: now), 4000)
        XCTAssertEqual(ledger.tripSpending(trip.id), 0)
        entry.tripID = trip.id
        XCTAssertNil(entry.duplicateDraft().tripID)
    }

    func testTravelBackupCompatibilityAndInvalidReferences() throws {
        var ledger = Ledger(expenses: [Expense(merchant: "Cafe", cents: 1200)])
        let legacy = try JSONEncoder().encode(ledger)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: legacy) as? [String: Any])
        object.removeValue(forKey: "trips")
        let decoded = try JSONDecoder().decode(Ledger.self, from: JSONSerialization.data(withJSONObject: object))
        XCTAssertTrue(decoded.trips.isEmpty)
        XCTAssertNil(decoded.expenses.first?.tripID)
        let trip = TravelBook(name: "Holiday")
        try ledger.saveTrip(trip)
        try ledger.assignTrip(trip.id, expenseIDs: [ledger.expenses[0].id])
        let restored = try LocalStore.decode(LocalStore.exportData(ledger))
        XCTAssertEqual(restored.trips.map(\.id), [trip.id])
        XCTAssertEqual(restored.expenses.first?.tripID, trip.id)
        XCTAssertThrowsError(try ledger.assignTrip("missing", expenseIDs: [ledger.expenses[0].id]))
        XCTAssertThrowsError(try ledger.assignTrip(nil, expenseIDs: ["missing"]))
        ledger.expenses[0].tripID = "missing"
        XCTAssertThrowsError(try ledger.validated())
        var invalid = trip; invalid.end = invalid.start.addingTimeInterval(-1)
        XCTAssertThrowsError(try invalid.validate())
    }

    func testTravelRefundAndClaimReduceOnlyPersonalBudget() throws {
        let trip = TravelBook(name: "Work trip")
        var entry = Expense(merchant: "Hotel", cents: 10000)
        entry.tripID = trip.id
        entry.refunds = [RefundRecord(cents: 1000, date: Date(), personalCents: 1000, shares: [:])]
        entry.reimbursement = ReimbursementClaim(recipient: "Company", cents: 5000)
        var ledger = Ledger(expenses: [entry])
        try ledger.saveTrip(trip)
        XCTAssertEqual(ledger.tripSpending(trip.id), 4000)
        XCTAssertEqual(ledger.dailyBudgetSpending(in: Date()), 0)
        ledger.expenses[0].reimbursement?.receipts = [ReimbursementReceipt(cents: 5000, date: Date())]
        XCTAssertEqual(ledger.tripSpending(trip.id), 4000)
    }

    func testMerchantMatchingRequiresUniqueNearbyExactName() {
        let near = MerchantMatchCandidate(id: "a", name: "Café ABC", distance: 40)
        XCTAssertEqual(MerchantMatching.automaticID(name: "CAFE-ABC", candidates: [near]), "a")
        XCTAssertNil(MerchantMatching.automaticID(name: "Cafe", candidates: [near]))
        XCTAssertNil(MerchantMatching.automaticID(name: "", candidates: [near]))
        XCTAssertNil(MerchantMatching.automaticID(name: "Cafe ABC", candidates: [near,
            MerchantMatchCandidate(id: "b", name: "Cafe ABC", distance: 220)]))
        XCTAssertNil(MerchantMatching.automaticID(name: "Cafe ABC", candidates: [
            MerchantMatchCandidate(id: "a", name: "Cafe ABC", distance: 101)]))
        XCTAssertNil(MerchantMatching.automaticID(name: "Cafe ABC", candidates: [
            MerchantMatchCandidate(id: "a", name: "Cafe ABC", distance: .nan)]))
        XCTAssertEqual(MerchantMatching.automaticID(name: "Cafe ABC", candidates: [near, near]), "a")
    }

    func testCommonsPhotoRequiresExactNameNearbyCoordinatesAndLicense() throws {
        let place = ExpensePlace(name: "Cafe ABC", latitude: 3, longitude: 101, applePlaceID: "test")
        func page(name: String = "Cafe ABC", lat: Double = 3, license: String = "https://creativecommons.org/licenses/by-sa/4.0/", author: String = "<b>Photographer</b>") throws -> CommonsMerchantPhotos.Page {
            let json: [String: Any] = ["title": "File:Photo.jpg", "coordinates": [["lat": lat, "lon": 101]],
                "imageinfo": [["mime": "image/jpeg", "thumburl": "https://upload.wikimedia.org/wikipedia/commons/thumb/a/ab/Photo.jpg/800px-Photo.jpg",
                    "descriptionurl": "https://commons.wikimedia.org/wiki/File:Photo.jpg",
                    "extmetadata": ["ObjectName": ["value": name], "Artist": ["value": author],
                        "Credit": ["value": "Own work"], "LicenseShortName": ["value": "CC BY-SA 4.0"], "LicenseUrl": ["value": license]]]]]
            return try JSONDecoder().decode(CommonsMerchantPhotos.Page.self, from: JSONSerialization.data(withJSONObject: json))
        }
        let photo = CommonsMerchantPhotos.photo(try page(), place: place)
        XCTAssertEqual(photo?.author, "Photographer")
        XCTAssertNotNil(photo?.licenseURL)
        XCTAssertNil(CommonsMerchantPhotos.photo(try page(name: "Cafe XYZ"), place: place))
        XCTAssertNotNil(CommonsMerchantPhotos.photo(try page(name: "Cafe ABC exterior 2026-11-02"), place: place))
        XCTAssertNil(CommonsMerchantPhotos.photo(try page(name: "Cafe ABC Other Branch"), place: place))
        XCTAssertFalse(CommonsMerchantPhotos.matchesName("Cafe ABCD", merchant: "Cafe ABC"))
        XCTAssertFalse(CommonsMerchantPhotos.matchesName("Street near Cafe ABC", merchant: "Cafe ABC"))
        XCTAssertNil(CommonsMerchantPhotos.photo(try page(lat: 3.01), place: place))
        XCTAssertNil(CommonsMerchantPhotos.photo(try page(author: ""), place: place))
        XCTAssertNil(CommonsMerchantPhotos.photo(try page(license: "https://creativecommons.org/licenses/by-nc/4.0/"), place: place))
        XCTAssertNil(CommonsMerchantPhotos.photo(try page(license: "https://evil.example/licenses/by-sa/4.0/"), place: place))
        XCTAssertNil(CommonsMerchantPhotos.photo(try page(), place: ExpensePlace(name: "Cafe ABC", latitude: 3, longitude: 101)))
    }

    func testCommonsQueryUsesOnlySelectedPublicPlaceAndSafeURLs() throws {
        XCTAssertNil(CommonsMerchantPhotos.queryURL(ExpensePlace(name: "Private location", latitude: 3, longitude: 101)))
        let place = ExpensePlace(name: "Cafe ABC", address: "Private note", latitude: 3, longitude: 101, applePlaceID: "poi")
        let url = try XCTUnwrap(CommonsMerchantPhotos.queryURL(place))
        XCTAssertFalse(url.absoluteString.contains("Private"))
        XCTAssertFalse(url.absoluteString.contains("Cafe"))
        XCTAssertEqual(url.host, "commons.wikimedia.org")
        let parameters = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        // colimit is shared across the returned pages, not a per-photo limit.
        XCTAssertEqual(parameters.first(where: { $0.name == "colimit" })?.value, "max")
        XCTAssertEqual(parameters.first(where: { $0.name == "ggsprimary" })?.value, "all")
        XCTAssertEqual(parameters.first(where: { $0.name == "ggslimit" })?.value, "50")
        XCTAssertNil(CommonsMerchantPhotos.safeURL("https://upload.wikimedia.org.evil.example/wikipedia/commons/x.jpg", host: "upload.wikimedia.org", prefix: "/wikipedia/commons/"))
        XCTAssertNil(CommonsMerchantPhotos.safeURL("http://upload.wikimedia.org/wikipedia/commons/x.jpg", host: "upload.wikimedia.org", prefix: "/wikipedia/commons/"))
        let empty = try JSONDecoder().decode(CommonsMerchantPhotos.Response.self, from: Data(#"{"batchcomplete":true}"#.utf8))
        XCTAssertNil(empty.error)
        XCTAssertNil(empty.query)
    }

    func testMerchantMemoryUsesOnlyConfirmedSavedAliasAndKeepsBranches() throws {
        let confirmed = ExpensePlace(name: "Cafe ABC", address: "1 Jalan A", latitude: 3, longitude: 101,
                                     applePlaceID: "branch-a", userConfirmed: true)
        var a = Expense(merchant: "ABC SDN BHD", cents: 100)
        a.place = confirmed
        var b = a; b.id = "b"; b.place?.applePlaceID = "branch-b"
        var preview = a; preview.id = "preview"; preview.place?.applePlaceID = "preview"; preview.place?.userConfirmed = nil
        XCTAssertEqual(Set(MerchantMatching.confirmedPlaces(merchant: "abc sdn bhd", expenses: [a, a, b, preview]).compactMap(\.applePlaceID)), ["branch-a", "branch-b"])
        XCTAssertTrue(MerchantMatching.confirmedPlaces(merchant: "Other", expenses: [a]).isEmpty)
        XCTAssertEqual(try JSONDecoder().decode(Expense.self, from: JSONEncoder().encode(a)).place, confirmed)
    }

    func testReceiptBranchEvidenceRejectsConflictsAndMissingDetails() {
        let candidate = MerchantMatchCandidate(id: "a", name: "Cafe ABC", distance: 20,
            address: "Cafe ABC, 16 Jalan A, 46300", phone: "+60 3-1234 5678")
        XCTAssertTrue(MerchantMatching.receiptAgrees(address: "16 Jalan A 46300", phone: "03 1234 5678", candidate: candidate))
        XCTAssertFalse(MerchantMatching.receiptAgrees(address: "18 Jalan A 46300", phone: "", candidate: candidate))
        XCTAssertFalse(MerchantMatching.receiptAgrees(address: "", phone: "03 8888 9999", candidate: candidate))
        XCTAssertFalse(MerchantMatching.receiptAgrees(address: "16 Jalan A 46300", phone: "", candidate: MerchantMatchCandidate(id: "a", name: "Cafe ABC", distance: 20)))
        XCTAssertTrue(MerchantMatching.receiptAgrees(address: "", phone: "", candidate: candidate))
    }

    func testAutomaticPlaceTimeAndAccuracyRemainOptional() throws {
        let now = Date()
        let automatic = ExpensePlace(name: "Approximate", latitude: 3, longitude: 101,
                                     accuracyMeters: 350, capturedAt: now)
        XCTAssertTrue(automatic.valid)
        XCTAssertTrue(automatic.belongsToRecordingTime(now.addingTimeInterval(299)))
        XCTAssertFalse(automatic.belongsToRecordingTime(now.addingTimeInterval(-3600)))
        XCTAssertEqual(try JSONDecoder().decode(ExpensePlace.self, from: JSONEncoder().encode(automatic)), automatic)
        let legacy = try JSONDecoder().decode(ExpensePlace.self, from: Data(#"{"name":"Old place","address":""}"#.utf8))
        XCTAssertTrue(legacy.belongsToRecordingTime(now.addingTimeInterval(-86400)))
        XCTAssertNil(legacy.accuracyMeters)
        XCTAssertFalse(ExpensePlace(name: "Invalid", accuracyMeters: -1).valid)
    }
    func testAutomaticLocationRejectsCoarseStaleAndFutureFixes() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        XCTAssertTrue(ExpensePlace.usableAutomaticFix(accuracy: 15, capturedAt: now, now: now))
        for accuracy in [-1.0, 51, Double.nan, Double.infinity] {
            XCTAssertFalse(ExpensePlace.usableAutomaticFix(accuracy: accuracy, capturedAt: now, now: now))
        }
        for offset in [-31.0, -3600, 10, Double.infinity] {
            XCTAssertFalse(ExpensePlace.usableAutomaticFix(accuracy: 15, capturedAt: now.addingTimeInterval(offset), now: now))
        }
    }
    func testDelayedAutomationDoesNotAttachTodaysLocationToOldPurchase() throws {
        var delivery = AutomationDelivery(kind: "applePay", date: Date().addingTimeInterval(-86400), amount: 12, merchant: "Cafe")
        delivery.useTransactionDate = true
        delivery.place = ExpensePlace(name: "Current location", latitude: 3, longitude: 101,
            accuracyMeters: 15, capturedAt: Date())
        var ledger = Ledger()
        _ = try ledger.applyDelivery(delivery)
        XCTAssertEqual(ledger.expenses.count, 1)
        XCTAssertEqual(ledger.expenses.first?.cents, 1200)
        XCTAssertNil(ledger.expenses.first?.place)
    }

    func testMerchantAnchorRequiresAccurateTransactionTimeLocation() {
        let transaction = Date(timeIntervalSince1970: 1_700_000_000)
        XCTAssertTrue(MerchantMatching.reliableAnchor(accuracy: 30, capturedAt: transaction, transactionDate: transaction))
        XCTAssertFalse(MerchantMatching.reliableAnchor(accuracy: 350, capturedAt: transaction, transactionDate: transaction))
        XCTAssertFalse(MerchantMatching.reliableAnchor(accuracy: .nan, capturedAt: nil, transactionDate: transaction))
        XCTAssertFalse(MerchantMatching.reliableAnchor(accuracy: -1, capturedAt: nil, transactionDate: transaction))
        XCTAssertFalse(MerchantMatching.reliableAnchor(accuracy: 30, capturedAt: transaction.addingTimeInterval(3600), transactionDate: transaction))
        XCTAssertFalse(MerchantMatching.reliableAnchor(accuracy: 30, capturedAt: transaction, transactionDate: nil))
        // Explicitly chosen map locations do not expire when viewing old entries.
        XCTAssertTrue(MerchantMatching.reliableAnchor(accuracy: nil, capturedAt: nil, transactionDate: transaction))
    }
    func testAutomaticPlaceIsSavedAndRetryDoesNotOverwriteIt() throws {
        var delivery = AutomationDelivery(kind: "applePay", amount: 12, merchant: "Cafe")
        delivery.useTransactionDate = false
        delivery.place = ExpensePlace(name: "Recorded here", latitude: 3, longitude: 101)
        var ledger = Ledger()
        let result = try ledger.applyDelivery(delivery)
        let id = try XCTUnwrap(result.expenseID)
        XCTAssertEqual(ledger.expenses.first(where: { $0.id == id })?.place, delivery.place)
        delivery.place = ExpensePlace(name: "Different place")
        _ = try ledger.applyDelivery(delivery)
        XCTAssertEqual(ledger.expenses.count, 1)
        XCTAssertEqual(ledger.expenses.first?.place?.name, "Recorded here")
    }
    func testExpensePlaceRoundTripAndLegacyCompatibility() throws {
        var entry = Expense(merchant: "Cafe", cents: 1200)
        let legacy = try JSONEncoder().encode(entry)
        XCTAssertNil(try JSONDecoder().decode(Expense.self, from: legacy).place)
        entry.place = ExpensePlace(name: "Cafe", address: "Kuala Lumpur", latitude: 3.139, longitude: 101.687,
                                   applePlaceID: "test-apple-place")
        var ledger = Ledger(); ledger.expenses = [entry]
        let restored = try JSONDecoder().decode(Ledger.self, from: JSONEncoder().encode(ledger)).validated()
        XCTAssertEqual(restored.expenses.first?.place, entry.place)
        XCTAssertNil(entry.duplicateDraft().place, "A copied payment must not claim the original purchase's location")
        ledger.expenses[0].place?.latitude = 91
        XCTAssertThrowsError(try ledger.validated())
        XCTAssertFalse(ExpensePlace(name: "Bad", latitude: 1).valid)
        XCTAssertFalse(ExpensePlace(name: "Bad", applePlaceID: "").valid)
        XCTAssertFalse(ExpensePlace(name: "Bad", applePlaceID: String(repeating: "a", count: 501)).valid)
        XCTAssertTrue(ExpensePlace(name: "Manual address").valid)
    }
    func testDuplicateResetsPaymentHistoryAndIdentities() throws {
        let now = Date()
        var source = Expense(merchant: "Cafe", entryDescription: "Lunch", cents: 2000,
            shares: [Share(name: "Amy", cents: 1000, repayments: [Repayment(cents: 200, date: now)])],
            items: [ExpenseItem(name: "Meal", cents: 2000, category: "其他")])
        source.source = "TNG"; source.transactionReference = "bank-ref"; source.recurringKey = "old-month"
        source.receiptSummary = "Old receipt"; source.timeSource = "notification"
        source.reimbursement = ReimbursementClaim(recipient: "Office", cents: 500)
        let copy = source.duplicateDraft(date: now)
        XCTAssertNotEqual(copy.id, source.id)
        XCTAssertNotEqual(copy.items?.first?.id, source.items?.first?.id)
        XCTAssertNotEqual(copy.shares.first?.id, source.shares.first?.id)
        XCTAssertEqual(copy.date, now)
        XCTAssertEqual(copy.merchant, source.merchant)
        XCTAssertEqual(copy.entryDescription, "Lunch")
        XCTAssertEqual(copy.cents, source.cents)
        XCTAssertTrue(copy.shares[0].repayments.isEmpty)
        XCTAssertNil(copy.refunds); XCTAssertNil(copy.reimbursement)
        XCTAssertNil(copy.transactionReference); XCTAssertNil(copy.recurringKey); XCTAssertNil(copy.receiptSummary)
        XCTAssertEqual(source.shares[0].repaid, 200)
        _ = try Ledger(expenses: [copy]).validated()
    }

    func testIncompleteDraftRoundTripIsolationAndRemoval() throws {
        let suite = "draft-test-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        var fields = ExpenseEditorSnapshot(text: Array(repeating: "", count: 16),
            flags: Array(repeating: false, count: 8), date: Date(),
            items: [ExpenseItemDraft(name: "Unfinished", amount: "1.", category: "其他", quantity: 2)], people: [FriendDraft()])
        fields.text[2] = "12."
        fields.text[15] = "-0.02"
        fields.place = ExpensePlace(name: "Draft place", latitude: 3, longitude: 101)
        let draft = SavedExpenseDraft(base: nil, seed: nil, fields: fields, rateDate: Date(), rateSource: "Manual")
        ExpenseDraftStorage.write(draft, id: nil, defaults: defaults)
        XCTAssertEqual(try XCTUnwrap(ExpenseDraftStorage.read(nil, defaults: defaults)).fields, fields)
        XCTAssertNil(ExpenseDraftStorage.read("other-entry", defaults: defaults))
        var future = draft; future.version = 99
        defaults.set(try JSONEncoder().encode(future), forKey: ExpenseDraftStorage.key("future"))
        XCTAssertNil(ExpenseDraftStorage.read("future", defaults: defaults))
        ExpenseDraftStorage.remove(nil, defaults: defaults)
        XCTAssertNil(ExpenseDraftStorage.read(nil, defaults: defaults))
    }

    func testIncomingPreviewMatchesExactAllocationWithoutMutation() throws {
        let now = Date()
        var ledger = Ledger(expenses: [
            Expense(id: "first", merchant: "Lunch", cents: 1000, date: now.addingTimeInterval(-172800), shares: [Share(name: "Amy", cents: 500)]),
            Expense(id: "second", merchant: "Dinner", cents: 1000, date: now.addingTimeInterval(-86400), shares: [Share(name: "Amy", cents: 500)])])
        let before = ledger.expenses
        let lines = try ledger.previewIncomingRepayment(friend: "Amy", cents: 700, date: now, selected: ["first", "second"])
        XCTAssertEqual(lines.map(\.applied), [500, 200])
        XCTAssertEqual(lines.map { $0.before - $0.applied }, [0, 300])
        XCTAssertEqual(ledger.expenses, before)
        try ledger.batchRepay(friend: "Amy", cents: 700, date: now, selectedExpenseIDs: ["first", "second"])
        XCTAssertEqual(ledger.expenses.map { $0.shares[0].repaid }, lines.map(\.applied))
        XCTAssertThrowsError(try ledger.previewIncomingRepayment(friend: "Amy", cents: 700, date: now, selected: ["first", "second"]))
    }

    func testReceiptIncludesRefundedLunchAndReturnKeepsOtherDebtUntouched() throws {
        let day = Calendar.current.startOfDay(for: Date().addingTimeInterval(-172800))
        let wallet = BankAccount(name: "TNG", openingCents: 10000, openingDate: day.addingTimeInterval(-86400))
        var ledger = Ledger(expenses: [
            Expense(id: "dinner", merchant: "Dinner", cents: 4206, date: day, shares: [Share(id: "dinner-share", name: "James", cents: 4206)]),
            Expense(id: "lunch", merchant: "Grab lunch", cents: 1294, date: day, shares: [Share(id: "lunch-share", name: "James", cents: 1294)]),
            Expense(id: "other", merchant: "Other debt", cents: 3300, date: day, shares: [Share(name: "James", cents: 3300)])])
        ledger.bankAccounts = [wallet]
        try ledger.addRefund(expenseID: "lunch", cents: 1294, date: day, bankAccountID: wallet.id)
        ledger.tngNotices = [TNGNotice(bankAccountID: wallet.id, id: "receipt", body: "Received RM55", title: "Transfer", date: day,
                                      usesReceivedDate: false, kind: "incoming", status: "pending", cents: 5500, party: "James")]
        let selected: Set<String> = ["dinner", "lunch"]
        let before = try LocalStore.encode(ledger)
        XCTAssertThrowsError(try ledger.resolveTNGIncoming(id: "receipt", purpose: "repayment", friend: "James", date: day, selectedExpenseIDs: ["dinner"]))
        XCTAssertEqual(try LocalStore.encode(ledger), before)
        let preview = try ledger.previewIncomingRepayment(friend: "James", cents: 5500, date: day, selected: selected)
        XCTAssertEqual(preview.reduce(0) { $0 + $1.applied }, 5500)
        XCTAssertEqual(preview.first { $0.expense.id == "lunch" }?.applied, 1294)
        try ledger.resolveTNGIncoming(id: "receipt", purpose: "repayment", friend: "James", date: day, selectedExpenseIDs: selected)
        XCTAssertEqual(ledger.bankBalance(wallet), 16794)
        XCTAssertEqual(ledger.friendRefundItems(friend: "James").first?.balance, -1294)
        XCTAssertEqual(ledger.friendDebtItems.first { $0.expense.id == "other" }?.balance, 3300)
        XCTAssertThrowsError(try ledger.batchRepay(friend: "James", cents: 1294, date: day, selectedExpenseIDs: ["lunch"]))
        let returnPlan = try ledger.friendRefundPlan(friend: "James", selected: [FriendDebtItem.key("lunch", "lunch-share")], cents: 1294, date: day)
        ledger.tngNotices.append(TNGNotice(bankAccountID: wallet.id, id: "return", body: "Transferred RM12.94", title: "Transfer", date: day,
                                          usesReceivedDate: false, kind: "transfer", status: "transfer", cents: 1294, party: "James"))
        _ = try ledger.confirmNoticeNetSettlement(noticeID: "return", plan: returnPlan)
        XCTAssertEqual(ledger.bankBalance(wallet), 15500)
        XCTAssertTrue(ledger.friendRefundItems(friend: "James").isEmpty)
        XCTAssertEqual(ledger.friendDebtItems.first { $0.expense.id == "other" }?.balance, 3300)
        XCTAssertEqual(ledger.tngNotices.first { $0.id == "receipt" }?.cents, 5500)
        XCTAssertNoThrow(try LocalStore.decode(LocalStore.encode(ledger)))
    }

    func testIncomingSelectionPreviewAndSaveShareDateEligibility() throws {
        let day = Calendar.current.startOfDay(for: Date().addingTimeInterval(-172800))
        let received = day.addingTimeInterval(13 * 3600 + 5 * 60)
        let account = BankAccount(name: "TNG", openingCents: 10000, openingDate: day.addingTimeInterval(-172800))
        var ledger = Ledger(expenses: [
            Expense(id: "yonny", merchant: "Yonny SS2", cents: 3310, date: day, shares: [Share(name: "Jason", cents: 1655)]),
            Expense(id: "kyodai", merchant: "Kyodai", cents: 2710, date: received.addingTimeInterval(3600), shares: [Share(name: "Jason", cents: 1355)]),
            Expense(id: "later", merchant: "Next day", cents: 2000, date: day.addingTimeInterval(86400), shares: [Share(name: "Jason", cents: 1000)])])
        ledger.bankAccounts = [account]
        ledger.tngNotices = [TNGNotice(bankAccountID: account.id, id: "receipt", body: "Received RM22.91", title: "Transfer", date: received,
                                       usesReceivedDate: false, kind: "incoming", status: "pending", cents: 2291, party: "Jason")]
        let items = ledger.incomingRepaymentItems(friend: " jason ", date: received)
        XCTAssertEqual(Set(items.map { $0.expense.id }), ["yonny", "kyodai"])
        XCTAssertEqual(items.reduce(0) { $0 + $1.balance }, 3010)
        let selected = Set(items.map { $0.expense.id })
        let preview = try ledger.previewIncomingRepayment(friend: "Jason", cents: 2291, date: received, selected: selected)
        XCTAssertEqual(preview.map(\.applied), [1655, 636])
        XCTAssertEqual(preview.reduce(0) { $0 + $1.before - $1.applied }, 719)
        let before = try LocalStore.encode(ledger)
        XCTAssertThrowsError(try ledger.batchRepay(friend: "Jason", cents: 2291, date: received, selectedExpenseIDs: ["yonny", "kyodai", "later"]))
        XCTAssertEqual(try LocalStore.encode(ledger), before)
        try ledger.resolveTNGIncoming(id: "receipt", purpose: "repayment", friend: "Jason", date: received, selectedExpenseIDs: selected)
        XCTAssertEqual(ledger.bankBalance(account), 12291, "Receipt counted once")
        XCTAssertEqual(ledger.incomingRepaymentItems(friend: "Jason", date: received).reduce(0) { $0 + $1.balance }, 719)
        XCTAssertEqual(ledger.expenses.first { $0.id == "later" }?.shares.first?.repaid, 0)
        XCTAssertEqual(ledger.tngNotices[0].repaymentIDs?.count, 2)
        XCTAssertNoThrow(try ledger.validated())
    }
}

final class ExpenseChargeTests: XCTestCase {
    func testSignedReceiptRoundingAndLegacyCharges() throws {
        for (text, expected) in [("-0.02", 11598), ("+0.02", 11602), ("0.00", 11600), ("", 11600)] {
            let charges = try ExpenseCharges.draft(currency: "MYR", subtotal: "100", sst: "6", service: "10", rounding: text)
            XCTAssertEqual(try charges.breakdown().total, expected)
            let original = try purchase()
            let updated = try original.replacingItemCharges(charges, paymentMinor: expected,
                items: original.items ?? [], allowedCategories: categories)
            XCTAssertEqual(updated.items, original.items)
            XCTAssertEqual(updated.personalSpending + updated.shares.reduce(0) { $0 + $1.cents }, expected)
            XCTAssertEqual(try LocalStore.decode(LocalStore.encode(Ledger(expenses: [updated]))).expenses[0], updated)
        }
        let legacy = Data(#"{"currency":"MYR","subtotal":10000,"sstBasisPoints":600,"serviceBasisPoints":1000}"#.utf8)
        let decoded = try JSONDecoder().decode(ExpenseCharges.self, from: legacy)
        XCTAssertNil(decoded.roundingMinor)
        XCTAssertEqual(try decoded.breakdown().total, 11600)
        for invalid in ["-116", "--0.02", "+", "0.001"] {
            XCTAssertThrowsError(try ExpenseCharges.draft(currency: "MYR", subtotal: "100", sst: "6", service: "10", rounding: invalid))
        }
        var overflow = decoded
        overflow.roundingMinor = Int.max
        XCTAssertThrowsError(try overflow.breakdown())
        XCTAssertThrowsError(try ExpenseCharges.draft(currency: "JPY", subtotal: "100", sst: "6", service: "10", rounding: "-0.02"))
    }
    private let date = Date(timeIntervalSince1970: 1_700_000_000)
    private func purchase() throws -> Expense {
        let charges = try ExpenseCharges.draft(currency: "MYR", subtotal: "100", sst: "6", service: "10")
        return try Expense(id: "charged", merchant: "Cafe", cents: 11600, date: date, category: "餐饮",
            items: [ExpenseItem(id: "mine", name: "Lunch", cents: 4000, category: "餐饮", quantity: 2,
                                ownership: ItemOwnership(includesMe: true, friends: [])),
                    ExpenseItem(id: "amy", name: "Supplies", cents: 6000, category: "购物", quantity: 3,
                                ownership: ItemOwnership(includesMe: false, friends: ["Amy"]))],
            charges: charges).applyingItemOwnership()
    }
    func testItemEditorAddsChargesExplicitlyAndKeepsIdentityBasePricesAndHistory() throws {
        let charged = try purchase()
        var original = charged
        original.charges = nil
        original.cents = 10000
        original = try original.applyingItemOwnership()
        original.receiptSummary = "Old receipt"
        let updated = try original.replacingItemCharges(charged.charges, paymentMinor: 11600,
            items: original.items ?? [], allowedCategories: categories)
        _ = try Ledger(expenses: [updated]).validated()
        XCTAssertEqual(updated.id, original.id)
        XCTAssertEqual(updated.date, original.date)
        XCTAssertEqual(updated.items, original.items)
        XCTAssertEqual(updated.shares.map(\.id), original.shares.map(\.id))
        XCTAssertEqual(updated.shares[0].cents, 6960)
        XCTAssertEqual(updated.personalSpending, 4640)
        XCTAssertNil(updated.receiptSummary)
        XCTAssertEqual(try updated.replacingItemCharges(updated.charges, paymentMinor: 11600,
            items: updated.items ?? [], allowedCategories: categories), updated)
        XCTAssertThrowsError(try updated.replacingItemCharges(nil, paymentMinor: 11600,
            items: updated.items ?? [], allowedCategories: categories))
        original.shares[0].repayments = [Repayment(cents: 100, date: date)]
        XCTAssertThrowsError(try original.replacingItemCharges(charged.charges, paymentMinor: 11600,
            items: original.items ?? [], allowedCategories: categories))
        XCTAssertEqual(original.cents, 10000)
        XCTAssertEqual(original.shares[0].repaid, 100)
    }
    func testItemEditorAddsFeesToAutomaticGrossWithoutAddingThemAgain() throws {
        let original = Expense(merchant: "Cafe", cents: 11600, date: date, source: "TNG")
        let charged = try purchase()
        let updated = try original.replacingItemCharges(charged.charges, paymentMinor: original.cents,
            items: charged.items ?? [], allowedCategories: categories)
        XCTAssertEqual(updated.cents, original.cents)
        XCTAssertEqual(updated.source, original.source)
        XCTAssertEqual(updated.id, original.id)
        XCTAssertEqual(updated.personalSpending, 4640)
        XCTAssertEqual(try LocalStore.decode(LocalStore.encode(Ledger(expenses: [updated]))).expenses[0], updated)
    }
    func testItemEditorAppliesForeignGrossWithOriginalQuoteAndBaseItems() throws {
        let quote = RateQuote(value: Decimal(string: "3.2")!, date: date, source: "Manual")
        let original = Expense(merchant: "Cafe", cents: 3200, date: date,
            foreign: ForeignAmount(currency: "SGD", minor: 1000, quote: quote),
            items: [ExpenseItem(name: "Lunch", cents: 1600, category: "餐饮"),
                    ExpenseItem(name: "Paper", cents: 1600, category: "购物")])
        let charges = try ExpenseCharges.draft(currency: "SGD", subtotal: "10", sst: "6", service: "10")
        let updated = try original.replacingItemCharges(charges, paymentMinor: 1160,
            items: original.items ?? [], allowedCategories: categories)
        _ = try Ledger(expenses: [updated]).validated()
        XCTAssertEqual(updated.cents, 3712)
        XCTAssertEqual(updated.itemSubtotalCents, 3200)
        XCTAssertEqual(updated.foreign?.minor, 1160)
        XCTAssertEqual(updated.foreign?.quote, quote)
        XCTAssertEqual(updated.items, original.items)
        XCTAssertEqual(updated.personalAmount(category: "餐饮"), 1856)
        XCTAssertEqual(updated.personalAmount(category: "购物"), 1856)
    }
    func testBothPercentagesUseSubtotalAndRoundSeparately() throws {
        let charges = try ExpenseCharges.draft(currency: "MYR", subtotal: "100", sst: "6%", service: "10")
        let result = try charges.breakdown()
        XCTAssertEqual(result.sst, 600)
        XCTAssertEqual(result.service, 1000)
        XCTAssertEqual(result.total, 11600)
        let small = try ExpenseCharges.draft(currency: "MYR", subtotal: "0.05", sst: "10", service: "10").breakdown()
        XCTAssertEqual(small.sst, 1)
        XCTAssertEqual(small.service, 1)
        XCTAssertEqual(small.total, 7)
        let yen = try ExpenseCharges.draft(currency: "JPY", subtotal: "100", sst: "6", service: "10").breakdown()
        XCTAssertEqual(yen.total, 116)
    }
    func testOptionalPercentagesAndBoundsRejectMalformedMetadata() throws {
        XCTAssertEqual(try ExpenseCharges.percent(""), 0)
        XCTAssertEqual(try ExpenseCharges.percent(" 6.25% "), 625)
        XCTAssertEqual(ExpenseCharges.percentText(625), "6.25")
        XCTAssertEqual(try ExpenseCharges.percent("100"), 10000)
        for input in ["-1", "101", "1.234", "%", "6%%", "NaN", "inf", "1e2", "6,25"] {
            XCTAssertThrowsError(try ExpenseCharges.percent(input), input)
        }
        for charges in [ExpenseCharges(subtotal: 0, sstBasisPoints: 0, serviceBasisPoints: 0),
                        ExpenseCharges(subtotal: Int.max, sstBasisPoints: 0, serviceBasisPoints: 0),
                        ExpenseCharges(subtotal: 100, sstBasisPoints: -1, serviceBasisPoints: 0),
                        ExpenseCharges(subtotal: 100, sstBasisPoints: 0, serviceBasisPoints: 10001),
                        ExpenseCharges(subtotal: 10_000_000_000, sstBasisPoints: 10000, serviceBasisPoints: 10000),
                        ExpenseCharges(currency: "INVALID", subtotal: 100, sstBasisPoints: 0, serviceBasisPoints: 0)] {
            XCTAssertThrowsError(try charges.breakdown())
        }
    }
    func testCategoryMerchantSplitGroupsRanksAndFoldsTheRestIntoOther() {
        let entries = [
            Expense(merchant: "McDonald's", cents: 3000, category: "餐饮"),
            Expense(merchant: " mcdonald's ", cents: 1500, category: "餐饮"),
            Expense(merchant: "Mamak Corner", cents: 4000, category: "餐饮"),
            Expense(merchant: "Starbucks", cents: 1200, category: "餐饮"),
            Expense(merchant: "Tealive", cents: 900, category: "餐饮"),
            Expense(merchant: "Subway", cents: 800, category: "餐饮"),
            Expense(merchant: "KFC", cents: 700, category: "餐饮"),
            Expense(merchant: "Bakery", cents: 600, category: "餐饮"),
            Expense(merchant: "Shell", cents: 5000, category: "交通"),
        ]
        let slices = MerchantSlice.split(entries, category: "餐饮")
        // One merchant whatever its case and spacing, largest first, and past five one "Other".
        XCTAssertEqual(slices.map(\.cents), [4500, 4000, 1200, 900, 800, 1300])
        XCTAssertEqual(slices.first?.name, "McDonald's")
        XCTAssertEqual(slices.first?.payments, 2)
        XCTAssertEqual(slices.last?.id, "")
        XCTAssertEqual(slices.last?.merchants, ["kfc", "bakery"])
        XCTAssertEqual(slices.last?.payments, 2)
        // The donut adds up to the category's total; other categories stay out of it.
        XCTAssertEqual(slices.reduce(0) { $0 + $1.cents }, entries.reduce(0) { $0 + $1.personalAmount(category: "餐饮") })
        XCTAssertEqual(MerchantSlice.split(entries, category: "交通").map(\.name), ["Shell"])
    }
    func testItemPricesAndQuantitiesStayIntactWhileSharesAndReportsIncludeCharges() throws {
        let entry = try purchase()
        let ledger = try Ledger(expenses: [entry]).validated()
        XCTAssertEqual(entry.itemSubtotalCents, 10000)
        XCTAssertEqual(entry.items?.map(\.cents), [4000, 6000])
        XCTAssertEqual(entry.items?.map(\.unitCents), [2000, 2000])
        XCTAssertEqual(entry.items?.map(\.count), [2, 3])
        XCTAssertEqual(entry.chargedItems.map(\.cents), [4640, 6960])
        XCTAssertEqual(entry.personal, 4640)
        XCTAssertEqual(entry.shares.first?.cents, 6960)
        XCTAssertEqual(entry.personalItemAmounts, ["mine": 4640, "amy": 0])
        XCTAssertEqual(entry.personalAmount(category: "餐饮"), 4640)
        XCTAssertEqual(entry.categoryDistribution(total: 6960, friend: "Amy")["购物"], 6960)
        XCTAssertEqual(ledger.spending(in: date), 4640)
        XCTAssertEqual(OverviewSnapshot(ledger: ledger, month: date).paid, 11600)
        XCTAssertEqual(ExpenseCollectionSnapshot(entries: ledger.expenses).personal, 4640)
        XCTAssertEqual(try entry.replacingItems(entry.items ?? [], allowedCategories: categories), entry)
    }
    func testRefundAndReimbursementUseChargedNetShareWithoutChangingBaseItems() throws {
        var ledger = try Ledger(expenses: [purchase()]).validated()
        let items = ledger.expenses[0].items
        try ledger.addRefund(expenseID: "charged", cents: 1160, date: date)
        XCTAssertEqual(ledger.expenses[0].personal, 4176)
        XCTAssertEqual(ledger.expenses[0].personalItemAmounts.values.reduce(0, +), 4176)
        try ledger.setReimbursement(expense: ledger.expenses[0], claim: ReimbursementClaim(recipient: "Company", cents: 2000))
        XCTAssertEqual(ledger.spending(in: date), 2176)
        XCTAssertEqual(ledger.expenses[0].personalAmount(category: "餐饮"), 2176)
        XCTAssertEqual(ledger.expenses[0].items, items)
        _ = try ledger.validated()
    }
    func testForeignChargesConvertGrossAndSubtotalOnlyOnce() throws {
        let charges = try ExpenseCharges.draft(currency: "SGD", subtotal: "10", sst: "6", service: "10")
        let fx = ForeignAmount(currency: "SGD", minor: 1160, quote: RateQuote(value: Decimal(string: "3.2")!, date: date, source: "Manual"))
        let entry = Expense(merchant: "Cafe", cents: 3712, date: date, shares: [Share(name: "Amy", cents: 1856)], foreign: fx,
            items: [ExpenseItem(id: "one", name: "Lunch", cents: 1600, category: "餐饮"),
                    ExpenseItem(id: "two", name: "Paper", cents: 1600, category: "购物")], charges: charges)
        _ = try Ledger(expenses: [entry]).validated()
        XCTAssertEqual(entry.itemSubtotalCents, 3200)
        XCTAssertEqual(entry.chargedItems.map(\.cents), [1856, 1856])
        XCTAssertEqual(entry.personal, 1856)
        XCTAssertEqual(entry.personalAmount(category: "餐饮"), 928)
        XCTAssertEqual(entry.personalAmount(category: "购物"), 928)
        XCTAssertEqual(try LocalStore.decode(LocalStore.encode(Ledger(expenses: [entry]))).expenses[0], entry)
    }
    func testPaymentMismatchAndGrossItemAmountsAreRejected() throws {
        var entry = try purchase()
        entry.cents = 10000
        XCTAssertThrowsError(try Ledger(expenses: [entry]).validated())
        entry = try purchase()
        entry.charges?.currency = "SGD"
        XCTAssertThrowsError(try entry.validateCharges())
        entry = try purchase()
        entry.items?[0].cents = 5600
        XCTAssertThrowsError(try entry.validateItems())
        var automatic = Expense(merchant: "Cafe", cents: 11600, date: date, source: "TNG")
        automatic.charges = try ExpenseCharges.draft(currency: "MYR", subtotal: "100", sst: "6", service: "10")
        let restored = try LocalStore.decode(LocalStore.encode(Ledger(expenses: [automatic]))).expenses[0]
        XCTAssertEqual(restored.cents, 11600)
        XCTAssertNil(restored.items)
        XCTAssertEqual(restored.personalSpending, 11600)
    }
    func testBackupExportDeleteUndoAndLegacyCompatibility() throws {
        var ledger = try Ledger(expenses: [purchase()]).validated()
        let entry = ledger.expenses[0]
        XCTAssertEqual(try LocalStore.decode(LocalStore.encode(ledger)).expenses[0], entry)
        let csv = String(decoding: ledger.csv(month: nil, splits: false), as: UTF8.self)
        let rows = csv.components(separatedBy: "\r\n").filter { !$0.isEmpty }
        let header = rows[0].components(separatedBy: ",").map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "\"\u{FEFF}")) }
        let values = rows[1].components(separatedBy: ",").map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "\"")) }
        XCTAssertEqual(header.count, values.count)
        XCTAssertEqual(Array(header.suffix(7)), ["charges_currency", "subtotal_before_charges", "sst_percent", "service_charge_percent", "sst_amount", "service_charge_amount", "rounding_adjustment"])
        XCTAssertEqual(Array(values.suffix(7)), ["MYR", "100.00", "6", "10", "6.00", "10.00", "0.00"])
        XCTAssertEqual(values[5], "116.00")
        let deleted = try ledger.deleteLedgerExpense(entry)
        try ledger.restoreDeletedRecords([deleted])
        XCTAssertEqual(ledger.expenses[0], entry)
        let legacy = Expense(merchant: "Store", cents: 500, date: date,
                             items: [ExpenseItem(name: "Lunch", cents: 500, category: "餐饮")])
        let data = try LocalStore.encode(Ledger(expenses: [legacy]))
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("\"charges\""))
        XCTAssertEqual(try LocalStore.decode(data).expenses[0], legacy)
        XCTAssertEqual(legacy.chargedItems, legacy.items ?? [])
        XCTAssertEqual(legacy.personalSpending, 500)
    }
    func testRoundingConservesEveryCentAndFinancialHistoryLocksChargeChanges() throws {
        XCTAssertEqual(try allocateChargeTotal(5, weights: [1, 1, 1]), [2, 2, 1])
        XCTAssertEqual(try allocateChargeTotal(10_000_000_000, weights: [9_999_999_999, 1]).reduce(0, +), 10_000_000_000)
        XCTAssertThrowsError(try allocateChargeTotal(5, weights: []))
        XCTAssertThrowsError(try allocateChargeTotal(5, weights: [Int.max]))
        var original = try purchase()
        var edited = original
        edited.charges?.sstBasisPoints = 1000
        edited.charges?.serviceBasisPoints = 600
        XCTAssertFalse(edited.sameSettlementTerms(as: original))
        original.shares[0].repayments = [Repayment(cents: 100, date: date)]
        XCTAssertThrowsError(try edited.validateChargeEdit(replacing: original))
        XCTAssertNoThrow(try original.validateChargeEdit(replacing: original))
        var ledger = Ledger(expenses: [Expense(id: "auto", merchant: "Cafe", cents: 11600, date: date, source: "TNG", charges: original.charges)])
        let notice = TNGNotice(id: "notice", body: "You have paid RM116.00 for Cafe.", title: "Payment", date: date,
                              usesReceivedDate: false, kind: "payment", status: "recorded", cents: 11600, party: "Cafe", expenseID: "auto")
        ledger.tngNotices = [notice]
        let before = ledger.expenses
        XCTAssertThrowsError(try ledger.excludeTNG(id: "notice"))
        XCTAssertEqual(ledger.expenses, before)
    }
}

final class ReimbursementTests: XCTestCase {
    private let date = Date(timeIntervalSince1970: 1_700_000_000)
    private func purchase() -> Expense {
        Expense(id: "purchase", merchant: "Office store", cents: 4000, date: date, category: "购物",
                shares: [Share(id: "amy", name: "Amy", cents: 1000)],
                items: [ExpenseItem(id: "food", name: "Lunch", cents: 2000, category: "餐饮"),
                        ExpenseItem(id: "supplies", name: "Paper", cents: 2000, category: "购物")])
    }
    private func claimed() throws -> Ledger {
        var ledger = Ledger(expenses: [purchase()])
        try ledger.setReimbursement(expense: ledger.expenses[0], claim: ReimbursementClaim(recipient: "Company", cents: 2000))
        return try ledger.validated()
    }

    func testClaimExcludesPersonalSpendingAndBudgetsWithoutChangingPaymentOrDebt() throws {
        var ledger = try claimed()
        ledger.budgets[monthKey(date)] = 1500
        let entry = ledger.expenses[0]
        XCTAssertEqual(entry.cents, 4000)
        XCTAssertEqual(entry.paidFromMyAccount, 4000)
        XCTAssertEqual(entry.personal, 3000)
        XCTAssertEqual(entry.personalSpending, 1000)
        XCTAssertEqual(entry.shares, purchase().shares)
        XCTAssertEqual(entry.personalItemAmounts.values.reduce(0, +), 3000)
        XCTAssertEqual(ledger.friendBalances.first?.owed, 1000)
        XCTAssertEqual(ledger.spending(in: date), 1000)
        XCTAssertEqual(entry.personalAmount(category: "餐饮"), 500)
        XCTAssertEqual(entry.personalAmount(category: "购物"), 500)
        XCTAssertNil(BudgetAlertCandidate.make(ledger: ledger, now: date))
        let overview = OverviewSnapshot(ledger: ledger, month: date)
        XCTAssertEqual(overview.personal, 1000)
        XCTAssertEqual(overview.paid, 4000)
        XCTAssertEqual(overview.categoryTotals.values.reduce(0, +), 1000)
        XCTAssertEqual(overview.reimbursementClaimed, 2000)
        XCTAssertEqual(overview.reimbursementOutstanding, 2000)
        XCTAssertEqual(ExpenseCollectionSnapshot(entries: ledger.expenses).personal, 1000)
        let query = LedgerTimelineQuery(revision: 0, month: date, search: "", filter: LedgerFilter(), provider: "all")
        let timeline = try LedgerTimelineSnapshot(ledger: ledger, month: date, query: query)
        XCTAssertEqual(timeline.personal, 1000)
        XCTAssertEqual(timeline.reimbursementOutstanding, 2000)
    }

    func testPartialFullAndUndoReceiptsDoNotAddIncomeOrDeductSpendingAgain() throws {
        var ledger = try claimed()
        let first = ReimbursementReceipt(id: "receipt-1", cents: 1500, date: date.addingTimeInterval(3600))
        try ledger.receiveReimbursement(expense: ledger.expenses[0], receipt: first)
        XCTAssertEqual(ledger.expenses[0].reimbursement?.received, 1500)
        XCTAssertEqual(ledger.expenses[0].reimbursement?.outstanding, 500)
        XCTAssertEqual(ledger.spending(in: date), 1000)
        let second = ReimbursementReceipt(id: "receipt-2", cents: 500, date: date.addingTimeInterval(7200))
        try ledger.receiveReimbursement(expense: ledger.expenses[0], receipt: second)
        XCTAssertEqual(ledger.expenses[0].reimbursement?.outstanding, 0)
        XCTAssertEqual(ledger.spending(in: date), 1000)
        XCTAssertTrue(ledger.tngNotices.isEmpty)
        try ledger.undoReimbursementReceipt(expense: ledger.expenses[0], receiptID: first.id)
        XCTAssertEqual(ledger.expenses[0].reimbursement?.received, 500)
        XCTAssertEqual(ledger.expenses[0].reimbursement?.outstanding, 1500)
        XCTAssertEqual(ledger.expenses[0].personalSpending, 1000)
        _ = try ledger.validated()
    }

    func testBoundsDuplicatesFutureDatesAndStaleWritesAreRejectedWithoutMutation() throws {
        var ledger = try claimed()
        let original = ledger.expenses[0]
        for cents in [-1, 0, 2001] {
            XCTAssertThrowsError(try ledger.receiveReimbursement(expense: original,
                receipt: ReimbursementReceipt(cents: cents, date: date)))
            XCTAssertEqual(ledger.expenses[0], original)
        }
        XCTAssertThrowsError(try ledger.receiveReimbursement(expense: original,
            receipt: ReimbursementReceipt(cents: 100, date: Date().addingTimeInterval(3600))))
        XCTAssertEqual(ledger.expenses[0], original)
        // Money may arrive before the entry's date, such as an advance; only the future is refused.
        var early = ledger
        try early.receiveReimbursement(expense: original, receipt: ReimbursementReceipt(cents: 100, date: date.addingTimeInterval(-86400)))
        XCTAssertEqual(early.expenses[0].reimbursement?.received, 100)
        XCTAssertEqual(ledger.expenses[0], original)
        let receipt = ReimbursementReceipt(id: "same", cents: 100, date: date)
        try ledger.receiveReimbursement(expense: original, receipt: receipt)
        let updated = ledger.expenses[0]
        XCTAssertThrowsError(try ledger.receiveReimbursement(expense: original, receipt: receipt))
        XCTAssertThrowsError(try ledger.receiveReimbursement(expense: updated, receipt: receipt))
        XCTAssertThrowsError(try ledger.setReimbursement(expense: updated, claim: nil))
        XCTAssertEqual(ledger.expenses[0], updated)
    }

    func testClaimsCannotExceedMyShareRegardlessOfWhoPaid() throws {
        var ledger = Ledger(expenses: [purchase()])
        for claim in [ReimbursementClaim(recipient: "", cents: 100), ReimbursementClaim(recipient: "Company", cents: 3001),
                      ReimbursementClaim(recipient: "Company", cents: 0), ReimbursementClaim(recipient: "Company", cents: Int.max)] {
            XCTAssertThrowsError(try ledger.setReimbursement(expense: ledger.expenses[0], claim: claim))
            XCTAssertEqual(ledger.expenses[0], purchase())
        }
        ledger.expenses[0].paidByFriend = "Amy"
        XCTAssertThrowsError(try ledger.setReimbursement(expense: ledger.expenses[0], claim: ReimbursementClaim(recipient: "Company", cents: 3001)))
        try ledger.setReimbursement(expense: ledger.expenses[0], claim: ReimbursementClaim(recipient: "Company", cents: 100))
        XCTAssertEqual(ledger.expenses[0].reimbursement?.cents, 100)
    }

    func testRefundMustLeaveEnoughNetShareForClaimAndCanBeAdjustedSafely() throws {
        var ledger = try claimed()
        let original = ledger.expenses[0]
        XCTAssertThrowsError(try ledger.addRefund(expenseID: original.id, cents: 2000, date: date,
                                                 custom: ["owner": 2000, "amy": 0]))
        XCTAssertEqual(ledger.expenses[0], original)
        try ledger.setReimbursement(expense: original, claim: ReimbursementClaim(recipient: "Company", cents: 1000))
        try ledger.addRefund(expenseID: original.id, cents: 2000, date: date, custom: ["owner": 2000, "amy": 0])
        XCTAssertEqual(ledger.expenses[0].personalSpending, 0)
        XCTAssertEqual(ledger.expenses[0].shares[0].cents, 1000)
        _ = try ledger.validated()
    }

    func testBackupCSVAndDeleteUndoKeepReimbursementHistoryAndLegacyRecords() throws {
        var ledger = try claimed()
        try ledger.receiveReimbursement(expense: ledger.expenses[0], receipt: ReimbursementReceipt(id: "received", cents: 500, date: date))
        let restored = try LocalStore.decode(LocalStore.encode(ledger))
        XCTAssertEqual(restored.expenses, ledger.expenses)
        let csv = String(decoding: ledger.csv(month: nil, splits: false), as: UTF8.self)
        XCTAssertTrue(csv.contains("reimbursement_outstanding_MYR"))
        XCTAssertTrue(csv.contains("Company"))
        XCTAssertTrue(csv.contains("received:"))
        let entry = ledger.expenses[0]
        let deleted = try ledger.deleteLedgerExpense(entry)
        XCTAssertTrue(ledger.expenses.isEmpty)
        try ledger.restoreDeletedRecords([deleted])
        XCTAssertEqual(ledger.expenses[0], entry)
        let legacy = purchase()
        let legacyData = try LocalStore.encode(Ledger(expenses: [legacy]))
        XCTAssertFalse(String(decoding: legacyData, as: UTF8.self).contains("reimbursement"))
        XCTAssertNil(try LocalStore.decode(legacyData).expenses[0].reimbursement)
        XCTAssertEqual(legacy.personalSpending, legacy.personal)
    }
    func testExcludingBankNoticeCannotSilentlyDeleteAClaim() throws {
        let entry = Expense(id: "auto", merchant: "Store", cents: 1000, date: date, source: "TNG",
                            reimbursement: ReimbursementClaim(recipient: "Company", cents: 1000))
        let notice = TNGNotice(id: "notification", body: "You have paid RM10.00 for Store.", title: "Payment", date: date,
                              usesReceivedDate: false, kind: "payment", status: "recorded", cents: 1000, party: "Store", expenseID: entry.id)
        var ledger = Ledger(expenses: [entry])
        ledger.tngNotices = [notice]
        XCTAssertThrowsError(try ledger.excludeTNG(id: notice.id))
        XCTAssertEqual(ledger.expenses, [entry])
        XCTAssertEqual(ledger.tngNotices, [notice])
    }
}

final class RepaymentPurchasePreviewTests: XCTestCase {
    private let date = Date(timeIntervalSince1970: 1_700_000_000)
    func testPreviewUsesRealPurchaseDetailsDeduplicatesAndLimitsRows() {
        let one = Expense(id: "one", merchant: "Cafe", entryDescription: "Lunch", cents: 1000, date: date)
        let two = Expense(id: "two", merchant: "Store", cents: 1000, date: date,
                          items: [ExpenseItem(name: "Paper", cents: 1000, category: "购物")])
        let three = Expense(id: "three", merchant: "Taxi", cents: 500, date: date)
        let preview = RepaymentPurchasePreview.make([one, one, two, three])
        XCTAssertEqual(preview?.names, "Cafe · Lunch； Store · Paper")
        XCTAssertEqual(preview?.remaining, 1)
        XCTAssertNil(RepaymentPurchasePreview.make([]))
        XCTAssertEqual(RepaymentPurchasePreview.make([three])?.names, "Taxi")
    }
    func testBankRepaymentLinksOlderPurchasesAndDoesNotGuessUnknownIncoming() throws {
        let purchaseDate = date.addingTimeInterval(-40 * 86400)
        let entry = Expense(id: "purchase", merchant: "Cafe", entryDescription: "Lunch", cents: 1000, date: purchaseDate,
                            shares: [Share(id: "share", name: "Amy", cents: 500,
                                           repayments: [Repayment(id: "repayment", cents: 300, date: date)])])
        var ledger = Ledger(expenses: [entry])
        let repayment = TNGNotice(id: "received", body: "Payment", title: "Received", date: date, usesReceivedDate: false,
                                  kind: "incoming", status: "repayment", cents: 300, party: "Amy", expenseID: nil,
                                  resolvedFriend: "Amy", repaymentIDs: ["repayment", "repayment"])
        var unknown = repayment
        unknown.id = "unlinked"; unknown.repaymentIDs = ["missing"]
        var income = repayment
        income.id = "income"; income.status = "income"; income.repaymentIDs = nil
        ledger.tngNotices = [repayment, unknown, income]
        let query = LedgerTimelineQuery(revision: 0, month: date, search: "", filter: LedgerFilter(), provider: "all")
        let snapshot = try LedgerTimelineSnapshot(ledger: ledger, month: date, query: query)
        XCTAssertEqual(snapshot.repaymentPreviews["received"]?.names, "Cafe · Lunch")
        XCTAssertNil(snapshot.repaymentPreviews["unlinked"])
        XCTAssertNil(snapshot.repaymentPreviews["income"])
        XCTAssertEqual(snapshot.personal, 0)
        XCTAssertEqual(ledger.expenses[0], entry)
    }
    func testLinkedSettlementPreviewUsesOnlyAppliedAuditLines() throws {
        let entry = Expense(id: "purchase", merchant: "Cafe", cents: 1000, date: date,
                            shares: [Share(id: "share", name: "Amy", cents: 500)])
        let unused = Expense(id: "unused", merchant: "Unpaid store", cents: 1000, date: date)
        let settlement = FriendSettlement(id: "settlement", friend: "amy", name: "Amy", date: date,
            lines: [SettlementLine(expense: entry, shareID: "share", before: 500, applied: 300),
                    SettlementLine(expense: unused, shareID: nil, before: 0, applied: 0)], transfer: 300, paymentNoticeID: "notice")
        var ledger = Ledger(expenses: [entry, unused])
        ledger.settlements = [settlement]
        ledger.tngNotices = [TNGNotice(id: "notice", body: "Payment", title: "Received", date: date, usesReceivedDate: false,
            kind: "incoming", status: "settlement", cents: 300, party: "Amy", expenseID: nil, settlementID: "settlement")]
        let query = LedgerTimelineQuery(revision: 0, month: date, search: "", filter: LedgerFilter(), provider: "all")
        let snapshot = try LedgerTimelineSnapshot(ledger: ledger, month: date, query: query)
        XCTAssertEqual(snapshot.repaymentPreviews["notice"]?.names, "Cafe")
        XCTAssertEqual(snapshot.repaymentPreviews["notice"]?.remaining, 0)
        XCTAssertEqual(RepaymentPurchasePreview.make(settlement.lines.filter { $0.applied != 0 }.map(\.expense))?.names, "Cafe")
    }
}

final class EntryDescriptionTests: XCTestCase {
    private let date = Date(timeIntervalSince1970: 1_700_000_000)

    func testOptionalDetailsRoundTripWithoutInventingMerchantOrItems() throws {
        let bare = Expense(merchant: "", cents: 1190, date: date)
        var described = bare
        described.id = "description-only"
        described.entryDescription = "Monthly subscription"
        described.note = "Original note"
        let ledger = try Ledger(expenses: [bare, described]).validated()
        let restored = try LocalStore.decode(LocalStore.encode(ledger))
        XCTAssertEqual(restored.expenses, ledger.expenses)
        XCTAssertEqual(restored.expenses.map(\.personal), [1190, 1190])
        XCTAssertEqual(described.displayName, "Monthly subscription")
        XCTAssertFalse(bare.displayName.isEmpty)
        XCTAssertEqual(described.merchant, "")
        XCTAssertNil(described.items)
    }

    func testLegacyBackupKeepsMerchantAndNoteSeparate() throws {
        let original = Expense(merchant: "Cafe", cents: 500, date: date, note: "Old note")
        let data = try LocalStore.encode(Ledger(expenses: [original]))
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("entryDescription"))
        let restored = try LocalStore.decode(data).expenses[0]
        XCTAssertEqual(restored, original)
        XCTAssertNil(restored.entryDescription)
        XCTAssertEqual(restored.displayName, "Cafe")
    }

    /// A search finds a payment whichever month it was in; the month on screen keeps its own list.
    func testSearchAlsoFindsEntriesFromOtherMonths() throws {
        let calendar = Calendar.current
        let now: Date = date
        let earlier: Date = calendar.date(byAdding: .month, value: -2, to: now) ?? now
        let older: Date = calendar.date(byAdding: .month, value: -5, to: now) ?? now
        let here = Expense(id: "here", merchant: "Sushi King KLCC", cents: 4000, date: now, category: "餐饮")
        let before = Expense(id: "before", merchant: "Sushi King Mid Valley", cents: 3000, date: earlier, category: "餐饮")
        let old = Expense(id: "old", merchant: "Sushi King Pavilion", cents: 9000, date: older, category: "餐饮")
        var wallet = Expense(id: "wallet", merchant: "Sushi King Sunway", cents: 2500, date: older, category: "餐饮")
        wallet.source = "TNG"
        let stall = Expense(id: "stall", merchant: "大排档", cents: 1500, date: earlier)
        let ledger = Ledger(expenses: [here, before, old, wallet, stall])
        let found: [Expense] = try ledger.searchOtherMonths(excluding: now, search: "sushi", filter: LedgerFilter())
        XCTAssertEqual(found.first?.id, "before")
        XCTAssertEqual(Set(found.map(\.id)), Set(["before", "old", "wallet"]))
        // The amount filter, the source picker and the limit still apply.
        var dear = LedgerFilter()
        dear.minimum = "50"
        XCTAssertEqual(try ledger.searchOtherMonths(excluding: now, search: "sushi", filter: dear).map(\.id), ["old"])
        XCTAssertEqual(try ledger.searchOtherMonths(excluding: now, search: "sushi", filter: LedgerFilter(), provider: "TNG").map(\.id), ["wallet"])
        XCTAssertEqual(try ledger.searchOtherMonths(excluding: now, search: "sushi", filter: LedgerFilter(), limit: 1).map(\.id), ["before"])
        // One Latin letter would match nearly everything; one Chinese character is a real word.
        XCTAssertTrue(try ledger.searchOtherMonths(excluding: now, search: "s", filter: LedgerFilter()).isEmpty)
        XCTAssertEqual(try ledger.searchOtherMonths(excluding: now, search: "排", filter: LedgerFilter()).map(\.id), ["stall"])
        // Grouped by month, newest month first; the timeline carries them only while searching.
        XCTAssertEqual(LedgerOtherMonth.grouped(found).map { $0.entries.count }, [1, 2])
        let searching = LedgerTimelineQuery(revision: 1, month: now, search: "sushi", filter: LedgerFilter(), provider: "all")
        let timeline = try LedgerTimelineSnapshot(ledger: ledger, month: now, query: searching)
        XCTAssertEqual(timeline.expenses.map(\.id), ["here"])
        XCTAssertEqual(timeline.otherMonths.count, 2)
        XCTAssertFalse(timeline.otherMonthsLimited)
        let browsing = LedgerTimelineQuery(revision: 1, month: now, search: "", filter: LedgerFilter(), provider: "all")
        XCTAssertTrue(try LedgerTimelineSnapshot(ledger: ledger, month: now, query: browsing).otherMonths.isEmpty)
    }

    func testDescriptionIsSearchableExportedAndLengthChecked() throws {
        var entry = Expense(merchant: "Cafe", cents: 500, date: date)
        entry.entryDescription = "Lunch with Amy"
        let ledger = Ledger(expenses: [entry])
        XCTAssertEqual(try ledger.filteredEntries(in: date, search: "with Amy", filter: LedgerFilter()).map(\.id), [entry.id])
        let csv = String(decoding: ledger.csv(month: nil, splits: false), as: UTF8.self)
        XCTAssertTrue(csv.contains("entry_description"))
        XCTAssertTrue(csv.contains("Lunch with Amy"))
        entry.entryDescription = String(repeating: "a", count: 2001)
        XCTAssertThrowsError(try Ledger(expenses: [entry]).validated())
    }
}

final class ItemOwnershipAndQuantityTests: XCTestCase {
    func testEditorSnapshotPreservesUnsavedInvalidAndOwnershipChanges() {
        let item = ExpenseItemDraft(name: "Lunch", amount: "12.00", category: "其他")
        let original = ExpenseEditorSnapshot(text: ["Cafe", "12.00"], flags: [false],
                                             date: Date(timeIntervalSince1970: 1_700_000_000),
                                             items: [item], people: [FriendDraft()])
        var edited = original
        XCTAssertEqual(edited, original)
        edited.items[0].amount = "12."
        XCTAssertNotEqual(edited, original, "Invalid or incomplete input must still count as unsaved")
        edited = original; edited.items[0].quantity = 2
        XCTAssertNotEqual(edited, original)
        edited = original; edited.items[0].ownership = ItemOwnership(includesMe: false, friends: ["Amy"])
        XCTAssertNotEqual(edited, original)
        edited = original; edited.people[0].name = "Amy"
        XCTAssertNotEqual(edited, original)
        edited = original; edited.date = original.date.addingTimeInterval(60)
        XCTAssertNotEqual(edited, original)
        edited = original
        XCTAssertEqual(edited, original, "Reverting edits should permit a direct dismissal")
    }
    private let categories = Ledger().categoryNames
    // LocalStore's existing ISO-8601 backup format stores whole seconds.
    // Keep full-record equality meaningful without comparing fractional Date() precision.
    private let backupDate = Date(timeIntervalSince1970: 1_700_000_000)
    private let mine = ItemOwnership(includesMe: true, friends: [])
    private let amy = ItemOwnership(includesMe: false, friends: ["Amy"])

    func testLegacyItemsKeepAmountsSharesAndBackupShape() throws {
        let json = Data(#"{"id":"old","name":"Tea","cents":480,"category":"餐饮"}"#.utf8)
        let item = try JSONDecoder().decode(ExpenseItem.self, from: json)
        XCTAssertEqual(item.count, 1); XCTAssertNil(item.quantity); XCTAssertNil(item.ownership)
        XCTAssertEqual(try ExpenseItemDraft(item).savedItem(), item)
        let original = Expense(merchant: "Old purchase", cents: 480, date: backupDate, shares: [Share(name: "Amy", cents: 240)], items: [item])
        let restored = try LocalStore.decode(LocalStore.encode(Ledger(expenses: [original]))).expenses[0]
        XCTAssertEqual(restored, original)
        XCTAssertEqual(restored.personalItemAmounts["old"], 240)
        let encoded = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(item)) as? [String: Any])
        XCTAssertNil(encoded["quantity"]); XCTAssertNil(encoded["ownership"])
    }

    func testQuantityMultipliesUnitPriceAndRoundTripsWithoutRounding() throws {
        let draft = ExpenseItemDraft(name: "Tea", amount: "4.80", category: "餐饮", quantity: 3, ownership: mine)
        let item = try draft.savedItem()
        XCTAssertEqual(item.cents, 1440); XCTAssertEqual(item.unitCents, 480)
        XCTAssertEqual(try ExpenseItemDraft(item).savedItem(), item)
        let expense = try Expense(merchant: "Cafe", cents: 1440, date: backupDate).replacingItems([item], allowedCategories: categories)
        XCTAssertEqual(try LocalStore.decode(LocalStore.encode(Ledger(expenses: [expense]))).expenses[0], expense)
        for count in [0, -1, 1000, Int.max] {
            var invalid = draft; invalid.quantity = count
            XCTAssertThrowsError(try invalid.savedItem())
        }
        var overflow = draft; overflow.amount = "100000000.00"
        XCTAssertThrowsError(try overflow.savedItem())
        var malformed = item; malformed.cents = 1441
        XCTAssertThrowsError(try Expense(merchant: "Bad", cents: 1441).replacingItems([malformed], allowedCategories: categories))
    }

    func testOwnershipDrivesPersonalFriendAndCategoryAmounts() throws {
        let items = [ExpenseItem(id: "mine", name: "Tea", cents: 480, category: "餐饮", ownership: mine),
                     ExpenseItem(id: "friend", name: "Supplies", cents: 1200, category: "购物", ownership: amy)]
        let entry = try Expense(merchant: "Store", cents: 1680).replacingItems(items, allowedCategories: categories)
        let ledger = try Ledger(expenses: [entry]).validated()
        XCTAssertEqual(entry.personal, 480)
        XCTAssertEqual(entry.shares.first?.cents, 1200)
        XCTAssertEqual(entry.personalItemAmounts, ["mine": 480, "friend": 0])
        XCTAssertEqual(entry.personalAmount(category: "餐饮"), 480)
        XCTAssertEqual(entry.personalAmount(category: "购物"), 0)
        XCTAssertEqual(ledger.friendSpending(friend: "Amy").categories["购物"], 1200)
        XCTAssertEqual(ledger.friendBalances.first?.owed, 1200)
    }

    func testSharedItemsPreserveEveryCentIncludingZeroShares() throws {
        for cents in 1...101 {
            let item = ExpenseItem(name: "Shared", cents: cents, category: "餐饮", ownership: ItemOwnership(includesMe: true, friends: ["Amy", "Ben"]))
            let entry = try Expense(merchant: "Cafe", cents: cents).replacingItems([item], allowedCategories: categories)
            XCTAssertEqual(entry.personal + entry.shares.reduce(0) { $0 + $1.cents }, cents)
            XCTAssertLessThanOrEqual(abs(entry.shares[0].cents - entry.personal), 1)
            _ = try Ledger(expenses: [entry]).validated()
        }
    }

    func testPartialDuplicateAndMissingOwnersCannotSave() throws {
        let base = Expense(merchant: "Cafe", cents: 200)
        let owned = ExpenseItem(name: "Tea", cents: 100, category: "餐饮", ownership: mine)
        let legacy = ExpenseItem(name: "Water", cents: 100, category: "餐饮")
        XCTAssertThrowsError(try base.replacingItems([owned, legacy], allowedCategories: categories))
        for owner in [ItemOwnership(includesMe: false, friends: []), ItemOwnership(includesMe: true, friends: ["Amy", " AMY "]), ItemOwnership(includesMe: false, friends: [" "])] {
            var invalid = owned; invalid.ownership = owner; invalid.cents = 200
            XCTAssertThrowsError(try base.replacingItems([invalid], allowedCategories: categories))
        }
    }

    func testRefundsUseOwnedCategoriesAndProtectHistory() throws {
        let items = [ExpenseItem(id: "me", name: "Lunch", cents: 1000, category: "餐饮", ownership: mine),
                     ExpenseItem(id: "amy", name: "Supplies", cents: 2000, category: "购物", ownership: amy)]
        let entry = try Expense(merchant: "Store", cents: 3000, date: Date().addingTimeInterval(-3600)).replacingItems(items, allowedCategories: categories)
        var ledger = Ledger(expenses: [entry])
        try ledger.addRefund(expenseID: entry.id, cents: 300, date: Date())
        let refunded = ledger.expenses[0]
        XCTAssertEqual(refunded.personalItemAmounts, ["me": 900, "amy": 0])
        XCTAssertEqual(ledger.friendSpending(friend: "Amy").categories["购物"], 1800)
        XCTAssertEqual(try refunded.replacingItems(items, allowedCategories: categories), refunded)
        var changed = items; changed[1].ownership = mine
        XCTAssertThrowsError(try refunded.replacingItems(changed, allowedCategories: categories))
        var repaid = entry
        repaid.shares[0].repayments = [Repayment(cents: 100)]
        XCTAssertThrowsError(try repaid.replacingItems(changed, allowedCategories: categories))
        _ = try ledger.validated()
    }

    func testFriendPaidItemsOnlyUseMeAndThePayer() throws {
        let base = Expense(merchant: "Cafe", cents: 1000, paidByFriend: "Amy")
        let item = ExpenseItem(name: "Lunch", cents: 1000, category: "餐饮", ownership: ItemOwnership(includesMe: true, friends: ["Amy"]))
        let entry = try base.replacingItems([item], allowedCategories: categories)
        XCTAssertEqual(entry.personal, 500); XCTAssertEqual(entry.paidFromMyAccount, 0)
        XCTAssertEqual(entry.shares.first?.name, "Amy")
        _ = try Ledger(expenses: [entry]).validated()
        var other = item; other.ownership = ItemOwnership(includesMe: true, friends: ["Ben"])
        XCTAssertThrowsError(try base.replacingItems([other], allowedCategories: categories))
    }

    func testEditingAutomaticEntryRetainsIdentityAndSplitIDs() throws {
        let original = Expense(id: "auto", merchant: "Store", cents: 1000, source: "TNG", shares: [Share(id: "amy-share", name: "Amy", cents: 500)], transactionReference: "REF123", note: "Keep", tags: ["Legacy"])
        let item = ExpenseItem(name: "Tea", cents: 1000, category: "餐饮", quantity: 2, ownership: amy)
        let entry = try original.replacingItems([item], allowedCategories: categories)
        XCTAssertEqual(entry.id, original.id); XCTAssertEqual(entry.source, original.source)
        XCTAssertEqual(entry.transactionReference, original.transactionReference); XCTAssertEqual(entry.tags, original.tags)
        XCTAssertEqual(entry.shares[0].id, "amy-share"); XCTAssertEqual(entry.shares[0].cents, 1000)
        var corrupt = entry; corrupt.shares[0].cents = 999
        XCTAssertThrowsError(try LocalStore.decode(LocalStore.encode(Ledger(expenses: [corrupt]))))
    }

    func testPendingAutomaticPaymentUsesTheSameOwnershipCalculation() throws {
        for review in [false, true] {
            let date = Date().addingTimeInterval(-60)
            let notice = TNGNotice(id: "owned-notice", body: "Original source text", title: "Payment", date: date,
                                  usesReceivedDate: true, kind: "unknown", status: "pending", cents: 960, party: "Cafe")
            var ledger = Ledger(); ledger.tngNotices = [notice]
            let items = [ExpenseItem(name: "Tea", cents: 960, category: "餐饮", quantity: 2, ownership: amy)]
            if review {
                try ledger.resolveNotice(id: notice.id, purpose: "expense", party: "Cafe", cents: 960, date: date, items: items)
            } else {
                try ledger.confirmTNGExpense(id: notice.id, merchant: "Cafe", cents: 960, date: date, category: "餐饮", items: items)
            }
            let restored = try LocalStore.decode(LocalStore.encode(ledger))
            XCTAssertEqual(restored.expenses[0].personal, 0)
            XCTAssertEqual(restored.expenses[0].shares[0].cents, 960)
            XCTAssertEqual(restored.expenses[0].items, items)
            XCTAssertEqual(restored.tngNotices[0].body, notice.body)
            XCTAssertEqual(restored.tngNotices[0].expenseID, restored.expenses[0].id)
        }
    }
}

final class NotificationBannerTests: XCTestCase {
    @MainActor func testWaitingNoticesSurviveHigherPriorityBannerDismissal() throws {
        let model = LedgerModel(previewLedger: GuideSample.ledger())
        let encoder = JSONEncoder(); encoder.outputFormatting = .sortedKeys
        let ledgerBefore = try encoder.encode(model.ledger)
        XCTAssertNil(model.activeBanner)
        model.showSaved(message: "Saved")
        let saved = try XCTUnwrap(model.savedNotice)
        XCTAssertEqual(model.activeBanner, .saved)
        model.newTNGCount = 2
        let imported = model.newTNGToken
        XCTAssertEqual(model.activeBanner, .imported)
        let notice = ForegroundLedgerNotice(title: "Recorded", message: "RM35.00", userInfo: [:])
        model.receiveForegroundNotice(notice)
        XCTAssertEqual(model.activeBanner, .foreground)
        model.dismissForegroundNotice(id: notice.id)
        XCTAssertEqual(model.activeBanner, .imported)
        XCTAssertEqual(model.newTNGCount, 2)
        model.dismissNewTNG(id: imported)
        XCTAssertEqual(model.activeBanner, .saved)
        XCTAssertEqual(model.savedNotice, saved)
        model.dismissSavedNotice(id: saved)
        XCTAssertNil(model.activeBanner)
        XCTAssertEqual(try encoder.encode(model.ledger), ledgerBefore)
    }
    func testAcceptsLeftRightAndUpButRejectsDownAndAmbiguousDiagonals() {
        for direction in [CGFloat(-1), CGFloat(1)] {
            XCTAssertTrue(BannerSwipePolicy.accepts(translation: CGPoint(x: direction * 20, y: 3), velocity: .zero))
            XCTAssertEqual(BannerSwipePolicy.accepts(translation: CGPoint(x: 3, y: direction * 20), velocity: .zero), direction < 0)
            XCTAssertFalse(BannerSwipePolicy.accepts(translation: CGPoint(x: direction * 20, y: 20), velocity: .zero))
            XCTAssertTrue(BannerSwipePolicy.accepts(translation: .zero, velocity: CGPoint(x: direction * 800, y: 20)))
        }
        XCTAssertFalse(BannerSwipePolicy.accepts(translation: .zero, velocity: .zero))
        XCTAssertTrue(BannerSwipePolicy.accepts(translation: .zero, velocity: CGPoint(x: 10, y: -800)))
    }
    func testShortSwipesSnapBackAndCancellationNeverDismisses() {
        for direction in [CGFloat(-1), CGFloat(1)] {
            XCTAssertNil(BannerSwipePolicy.dismissalDirection(offset: direction * 40, velocity: 0, width: 320))
            XCTAssertNil(BannerSwipePolicy.dismissalDirection(offset: direction * 8, velocity: direction * 1000, width: 320))
            XCTAssertNil(BannerSwipePolicy.dismissalDirection(offset: direction * 240, velocity: direction * 1000, width: 320, cancelled: true))
        }
    }
    func testDistanceFlickAndReverseGesturesInBothDirections() {
        for direction in [CGFloat(-1), CGFloat(1)] {
            XCTAssertEqual(BannerSwipePolicy.dismissalDirection(offset: direction * 100, velocity: 0, width: 320), direction)
            XCTAssertEqual(BannerSwipePolicy.dismissalDirection(offset: direction * 20, velocity: direction * 800, width: 320), direction)
            XCTAssertNil(BannerSwipePolicy.dismissalDirection(offset: direction * 110, velocity: -direction * 700, width: 320))
            XCTAssertNil(BannerSwipePolicy.dismissalDirection(offset: direction * 200, velocity: -direction * 2500, width: 320))
            XCTAssertNil(BannerSwipePolicy.dismissalDirection(offset: direction * 100, velocity: 0, width: 520))
            XCTAssertEqual(BannerSwipePolicy.dismissalDirection(offset: direction * 145, velocity: 0, width: 520), direction)
        }
    }
    func testForegroundDestinationRequiresAnExplicitValidRecordReference() {
        let valid = ForegroundLedgerNotice(title: "YueJi", message: "RM5", userInfo: ["recordID": "receipt", "recordKind": "notice"])
        XCTAssertEqual(valid.destination, ["recordID": "receipt", "kind": "notice", "action": "view"])
        let invalid: [[AnyHashable: Any]] = [[:], ["recordID": "", "recordKind": "notice"], ["recordID": "receipt", "recordKind": "unknown"]]
        for info in invalid {
            XCTAssertNil(ForegroundLedgerNotice(title: "YueJi", message: "RM5", userInfo: info).destination)
        }
    }
    @MainActor func testOlderDismissalCannotClearANewerNoticeOrChangeMoneyRecords() throws {
        let model = LedgerModel(previewLedger: GuideSample.ledger())
        let encoder = JSONEncoder(); encoder.outputFormatting = .sortedKeys
        let before = try encoder.encode(model.ledger)
        let old = ForegroundLedgerNotice(title: "First", message: "RM5", userInfo: [:])
        let latest = ForegroundLedgerNotice(title: "Second", message: "RM5", userInfo: [:])
        model.receiveForegroundNotice(old); model.receiveForegroundNotice(latest)
        model.dismissForegroundNotice(id: old.id)
        XCTAssertEqual(model.foregroundNotice, latest)
        model.dismissForegroundNotice(id: latest.id)
        XCTAssertNil(model.foregroundNotice)
        model.showSaved(message: "First")
        let oldSaved = try XCTUnwrap(model.savedNotice)
        model.showSaved(message: "Second")
        let latestSaved = try XCTUnwrap(model.savedNotice)
        model.dismissSavedNotice(id: oldSaved)
        XCTAssertEqual(model.savedNotice, latestSaved)
        model.dismissSavedNotice(id: latestSaved)
        XCTAssertNil(model.savedNotice)
        XCTAssertEqual(before, try encoder.encode(model.ledger))
    }
    @MainActor func testRecordSummaryAndInteractionDismissalsArePresentationOnly() {
        let model = LedgerModel(previewLedger: GuideSample.ledger())
        let revision = model.ledgerRevision
        model.newTNGCount = 3
        let token = model.newTNGToken
        model.dismissNewTNG(id: UUID())
        XCTAssertEqual(model.newTNGCount, 3)
        model.setBannerInteraction(id: "old", active: true)
        model.setBannerInteraction(id: "new", active: true)
        model.setBannerInteraction(id: "old", active: false)
        XCTAssertEqual(model.bannerInteraction, "new")
        model.dismissNewTNG(id: token)
        XCTAssertEqual(model.newTNGCount, 0)
        XCTAssertNotEqual(model.newTNGToken, token)
        model.newTNGCount = 1
        model.dismissNewTNG(id: token)
        XCTAssertEqual(model.newTNGCount, 1)
        XCTAssertEqual(model.ledgerRevision, revision)
    }
    @MainActor func testNativeHostTracksFingerCancelsTapAndRestoresAfterCancelledSwipe() throws {
        let gate = BannerInteraction()
        var dismissals = 0
        let controller = SwipeBannerController(content: AnyView(Text("Notice").padding()), interaction: gate,
            reduceMotion: false, onDismiss: { dismissals += 1 }, onInteraction: { _ in })
        controller.loadViewIfNeeded()
        controller.view.frame = CGRect(x: 0, y: 0, width: 320, height: 64)
        controller.view.layoutIfNeeded()
        let card = try XCTUnwrap(controller.children.first?.view)
        controller.beginContact()
        controller.handlePan(state: .began, translation: CGPoint(x: -14, y: 0), velocity: .zero)
        controller.handlePan(state: .changed, translation: CGPoint(x: -80, y: 0), velocity: .zero)
        XCTAssertEqual(card.transform.tx, -80, accuracy: 0.01)
        XCTAssertFalse(gate.canActivate)
        controller.handlePan(state: .cancelled, translation: CGPoint(x: -80, y: 0), velocity: CGPoint(x: -800, y: 0))
        XCTAssertEqual(card.transform, .identity)
        XCTAssertEqual(dismissals, 0)
        controller.beginContact() // A new touch may interrupt the return animation.
        XCTAssertTrue(gate.canActivate)
        controller.movedContact(translation: CGPoint(x: 0, y: 30))
        XCTAssertFalse(gate.canActivate) // A vertical swipe over a button cannot activate it either.
        XCTAssertEqual(dismissals, 0)
        controller.stop()
    }
    @MainActor func testSystemScreensUseNativePresentationInsteadOfAnObscuredBanner() {
        XCTAssertFalse(LedgerNotifications.requiresSystemBanner(UIViewController()))
        XCTAssertTrue(LedgerNotifications.requiresSystemBanner(UIAlertController(title: "Review", message: nil, preferredStyle: .alert)))
        XCTAssertTrue(LedgerNotifications.requiresSystemBanner(UIActivityViewController(activityItems: ["Statement"], applicationActivities: nil)))
    }
    @MainActor func testRapidDismissRequestsCompleteOnceWithoutActivatingBanner() async {
        let gate = BannerInteraction()
        let done = expectation(description: "Banner finished exiting")
        done.assertForOverFulfill = true
        var dismissals = 0
        let controller = SwipeBannerController(content: AnyView(Text("Notice").padding()), interaction: gate,
            reduceMotion: true, onDismiss: { dismissals += 1; done.fulfill() }, onInteraction: { _ in })
        controller.loadViewIfNeeded()
        controller.view.frame = CGRect(x: 0, y: 0, width: 320, height: 64)
        controller.view.layoutIfNeeded()
        gate.dismiss?(); gate.dismiss?()
        XCTAssertFalse(gate.canActivate)
        await fulfillment(of: [done], timeout: 3)
        XCTAssertEqual(dismissals, 1)
        controller.stop()
    }
    @MainActor func testUpwardSwipePausesInteractionBlocksActivationAndReleasesHitArea() async throws {
        let gate = BannerInteraction()
        var contacts: [Bool] = []
        let done = expectation(description: "Upward dismissal completed")
        done.assertForOverFulfill = true
        let controller = SwipeBannerController(content: AnyView(Text("Notice").padding()), interaction: gate,
            reduceMotion: false, onDismiss: { done.fulfill() }, onInteraction: { contacts.append($0) })
        controller.loadViewIfNeeded()
        controller.view.frame = CGRect(x: 0, y: 0, width: 320, height: 64)
        controller.view.layoutIfNeeded()
        let card = try XCTUnwrap(controller.children.first?.view)
        controller.beginContact()
        XCTAssertEqual(contacts, [true])
        controller.handlePan(state: .began, translation: CGPoint(x: 2, y: -15), velocity: .zero)
        controller.handlePan(state: .changed, translation: CGPoint(x: 5, y: -90), velocity: .zero)
        XCTAssertEqual(card.transform.ty, -90, accuracy: 0.01)
        XCTAssertEqual(card.transform.tx, 0, accuracy: 0.01)
        XCTAssertFalse(gate.canActivate)
        controller.handlePan(state: .ended, translation: CGPoint(x: 5, y: -90), velocity: .zero)
        controller.endContact()
        XCTAssertEqual(contacts, [true, false])
        XCTAssertTrue(gate.exiting)
        await fulfillment(of: [done], timeout: 3)
        XCTAssertFalse(controller.view.isUserInteractionEnabled)
        XCTAssertFalse(gate.canActivate)
        controller.stop()
    }
}

final class ExpenseItemPreviewTests: XCTestCase {
    func testPreviewUsesSavedNamesInOrderAndCountsRemainingItemsWithoutChangingMoney() throws {
        for source in ["手动", "TNG"] {
            var entry = Expense(merchant: "Market", cents: 1000, date: Date())
            entry.source = source
            XCTAssertNil(entry.itemPreview)
            entry.items = []
            XCTAssertNil(entry.itemPreview)
            entry.items = [ExpenseItem(name: "Milk", cents: 100, category: "Food")]
            XCTAssertEqual(entry.itemPreview, ExpenseItemPreview(names: "Milk", remaining: 0))
            entry.items?.append(ExpenseItem(name: "Bread\n loaf", cents: 200, category: "Food"))
            XCTAssertEqual(entry.itemPreview, ExpenseItemPreview(names: "Milk · Bread loaf", remaining: 0))
            entry.items?.append(ExpenseItem(name: "Soap", cents: 300, category: "Shopping"))
            entry.items?.append(ExpenseItem(name: "Milk", cents: 400, category: "Food"))
            let original = entry
            XCTAssertEqual(entry.itemPreview, ExpenseItemPreview(names: "Milk · Bread loaf", remaining: 2))
            XCTAssertEqual(entry, original)
            XCTAssertEqual(entry.cents, 1000)
            XCTAssertEqual(entry.categoryDistribution(total: 1000), ["Food": 700, "Shopping": 300])
        }
    }
}

final class ColdLaunchReadinessTests: XCTestCase {
    @MainActor func testColdLaunchUsesSuccessfulSnapshotAndEitherOpeningCompletionOrder() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = LocalStore(folder: folder), worker = LedgerRefreshWorker(store: store)
        let purchase = Expense(merchant: "Saved purchase", cents: 3500, date: Date(timeIntervalSince1970: 1_700_000_000))
        try store.change { $0.expenses = [purchase] }

        for (openingEnabled, openingFinishedBeforeRead) in [(false, false), (true, true), (true, false)] {
            let model = LedgerModel()
            XCTAssertFalse(model.finishLaunchIfReady(openingEnabled: openingEnabled, openingFinished: openingFinishedBeforeRead))
            XCTAssertFalse(model.didFinishLaunch, "Never unlock an empty draft ledger before reading the saved file")
            await model.refresh(postRecurring: false, using: worker)
            XCTAssertTrue(model.loaded)
            XCTAssertEqual(model.ledger.expenses, [purchase])
            if openingEnabled && !openingFinishedBeforeRead {
                XCTAssertFalse(model.finishLaunchIfReady(openingEnabled: true, openingFinished: false))
                XCTAssertFalse(model.didFinishLaunch)
            }
            // No mounted TabView or foreground scene callback is needed to finish.
            let finalOpeningFinished = openingEnabled
            XCTAssertTrue(model.finishLaunchIfReady(openingEnabled: openingEnabled, openingFinished: finalOpeningFinished))
            XCTAssertTrue(model.didFinishLaunch)
            XCTAssertFalse(model.finishLaunchIfReady(openingEnabled: openingEnabled, openingFinished: finalOpeningFinished))
            XCTAssertEqual(model.ledger.expenses, [purchase])
            XCTAssertEqual(try store.read().expenses, [purchase])
        }
    }

    @MainActor func testFailedColdReadKeepsSavedFileLockedUntilSuccessfulRetry() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = LocalStore(folder: folder), worker = LedgerRefreshWorker(store: store)
        let purchase = Expense(merchant: "Keep this record", cents: 1500, date: Date(timeIntervalSince1970: 1_700_000_000))
        try store.change { $0.expenses = [purchase] }
        let file = folder.appendingPathComponent("ledger.json")
        let originalData = try Data(contentsOf: file)
        let unreadable = Data("unreadable ledger".utf8)
        try unreadable.write(to: file)
        let model = LedgerModel()
        await model.refresh(postRecurring: false, using: worker)
        // Nothing has loaded, so the recovery screen explains the failure instead of an alert over an empty app.
        XCTAssertNotNil(model.launchFailure)
        XCTAssertNil(model.error)
        XCTAssertFalse(model.loaded)
        XCTAssertFalse(model.finishLaunchIfReady(openingEnabled: false, openingFinished: true))
        XCTAssertFalse(model.didFinishLaunch)
        XCTAssertEqual(try Data(contentsOf: file), unreadable)

        // Restore only this disposable fixture, then exercise the same retry path.
        try originalData.write(to: file)
        await model.refresh(postRecurring: false, using: worker)
        XCTAssertNil(model.launchFailure)
        XCTAssertNil(model.error)
        XCTAssertTrue(model.finishLaunchIfReady(openingEnabled: false, openingFinished: false))
        XCTAssertEqual(model.ledger.expenses, [purchase])
        XCTAssertEqual(try Data(contentsOf: file), originalData)
    }
}

final class TransactionItemsTests: XCTestCase {
    @MainActor func testItemBindingsFollowIdentityAfterDeletionAndIgnoreLateWrites() {
        let first = ExpenseItemDraft(id: "first", name: "Lunch", amount: "15.00", category: "餐饮")
        let second = ExpenseItemDraft(id: "second", name: "Supplies", amount: "20.00", category: "购物")
        var drafts = [first, second]
        let collection = Binding(get: { drafts }, set: { drafts = $0 })
        let removedBinding = first.binding(in: collection)
        let retainedBinding = second.binding(in: collection)

        drafts.removeFirst()
        // SwiftUI can finish a text or picker callback after a row is removed.
        removedBinding.name.wrappedValue = "Late text"
        removedBinding.category.wrappedValue = "交通"
        XCTAssertEqual(drafts.count, 1)
        XCTAssertEqual(drafts[0].name, "Supplies")
        XCTAssertEqual(drafts[0].category, "购物")
        retainedBinding.amount.wrappedValue = "35.00"
        XCTAssertEqual(drafts[0].id, "second")
        XCTAssertEqual(drafts[0].amount, "35.00")

        drafts.removeAll()
        XCTAssertEqual(retainedBinding.wrappedValue.id, "second")
        retainedBinding.amount.wrappedValue = "99.00"
        XCTAssertTrue(drafts.isEmpty)
        // Replacing all rows must not revive the removed item or redirect a write.
        drafts = [ExpenseItemDraft(id: "third", category: "其他")]
        retainedBinding.name.wrappedValue = "Late update"
        XCTAssertEqual(drafts[0].name, "")
    }

    func testEditingTransactionWithHiddenLegacyTagsPreservesBackupAndReports() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = LocalStore(folder: folder), worker = LedgerRefreshWorker(store: store)
        var expense = purchase()
        expense.tags = ["Trip", "家庭"]
        expense.note = "Legacy note"
        try store.change { $0.expenses = [expense] }
        let before = try store.read()
        let original = try XCTUnwrap(before.expenses.first)
        // General editing starts with the original record; Tags have no UI binding.
        var edited = original
        edited.merchant = "Renamed purchase"
        try await worker.saveExpense(edited, replacing: original, rememberCategory: false)
        let after = try store.read()
        XCTAssertEqual(after.expenses[0].tags, original.tags)
        XCTAssertEqual(after.expenses[0].note, original.note)
        XCTAssertEqual(after.expenses[0].items, original.items)
        XCTAssertEqual(after.expenses[0].cents, original.cents)
        XCTAssertEqual(after.spending(in: date), before.spending(in: date))
        for category in before.categoryNames {
            XCTAssertEqual(after.spending(in: date, category: category), before.spending(in: date, category: category))
        }
        let backup = try LocalStore.decode(LocalStore.exportData(after))
        XCTAssertEqual(backup.expenses, after.expenses)
        XCTAssertEqual(backup.expenses[0].tags, ["Trip", "家庭"])
    }

    private let date = Date(timeIntervalSince1970: 1_700_000_000)
    private var items: [ExpenseItem] {
        [ExpenseItem(id: "lunch-item", name: "Lunch", cents: 1500, category: "餐饮"),
         ExpenseItem(id: "supplies-item", name: "Household supplies", cents: 2000, category: "购物")]
    }
    private func purchase(source: String = "手动") -> Expense {
        Expense(id: "mixed", merchant: "Mixed purchase", cents: 3500, date: date, category: "其他", source: source, items: items)
    }

    func testSharedItemsEditorPreservesNotesHistoryAndSourceAcrossAddEditRemove() async throws {
        for automatic in [false, true] {
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: folder) }
            let store = LocalStore(folder: folder), worker = LedgerRefreshWorker(store: store)
            try store.change { ledger in
                if automatic {
                    _ = try ledger.receiveTNG(body: "You have paid RM35.00 for Shop.", title: "Payment", date: date, eventID: "notes-items")
                    try ledger.setNoticeNote(id: ledger.tngNotices[0].id, note: "旧备注 · Legacy note · Nota lama")
                } else {
                    ledger.expenses = [Expense(merchant: "Shop", cents: 3500, date: date, note: "  Old note\n保留原文  ")]
                }
                ledger.expenses[0].tags = ["Family"]
                ledger.expenses[0].shares = [Share(name: "Amy", cents: 1000, repayments: [Repayment(cents: 200, date: date.addingTimeInterval(60))])]
                try ledger.addRefund(expenseID: ledger.expenses[0].id, cents: 350, date: date.addingTimeInterval(120))
            }
            let initial = try store.read()
            var previous = initial.expenses[0]
            let personal = previous.personal, outstanding = initial.friendBalances.map(\.owed)
            let modified = [ExpenseItem(id: "lunch-item", name: "Dinner", cents: 1000, category: "餐饮"),
                            ExpenseItem(id: "supplies-item", name: "Supplies", cents: 2500, category: "购物")]
            let single = [ExpenseItem(id: "supplies-item", name: "Supplies", cents: 3500, category: "购物")]
            for nextItems in [items, modified, single, []] {
                let edited = try previous.replacingItems(nextItems, allowedCategories: initial.categoryNames)
                try await worker.saveExpense(edited, replacing: previous, rememberCategory: false)
                let after = try store.read()
                XCTAssertEqual(after.expenses.count, 1)
                XCTAssertEqual(after.expenses[0].id, previous.id)
                XCTAssertEqual(after.expenses[0].note, initial.expenses[0].note)
                XCTAssertEqual(after.expenses[0].tags, initial.expenses[0].tags)
                XCTAssertEqual(after.expenses[0].shares, initial.expenses[0].shares)
                XCTAssertEqual(after.expenses[0].refunds, initial.expenses[0].refunds)
                XCTAssertEqual(after.tngNotices, initial.tngNotices)
                XCTAssertEqual(after.seenEvents, initial.seenEvents)
                XCTAssertEqual(after.friendBalances.map(\.owed), outstanding)
                XCTAssertEqual(after.spending(in: date), personal)
                XCTAssertEqual(OverviewSnapshot(ledger: after, month: date).categoryTotals.values.reduce(0, +), personal)
                let backup = try LocalStore.decode(LocalStore.exportData(after))
                XCTAssertEqual(backup.expenses, after.expenses)
                XCTAssertEqual(backup.tngNotices, after.tngNotices)
                previous = after.expenses[0]
            }
        }
    }

    func testSharedItemsEditorRejectsInvalidTotalsAndConcurrentNotesWithoutDataLoss() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = LocalStore(folder: folder), worker = LedgerRefreshWorker(store: store)
        try store.change { ledger in
            _ = try ledger.receiveTNG(body: "You have paid RM35.00 for Shop.", date: date, eventID: "invalid-items-note")
        }
        let original = try XCTUnwrap(store.read().expenses.first)
        XCTAssertThrowsError(try original.replacingItems([ExpenseItem(name: "Incomplete", cents: 1500, category: "餐饮")], allowedCategories: Ledger().categoryNames))
        XCTAssertEqual(try store.read().expenses, [original])
        let valid = try original.replacingItems(items, allowedCategories: Ledger().categoryNames)
        try store.change { try $0.setNoticeNote(id: $0.tngNotices[0].id, note: "Newer note") }
        do { try await worker.saveExpense(valid, replacing: original, rememberCategory: false); XCTFail("A stale item edit must not overwrite newer notes") }
        catch {
            let after = try store.read()
            XCTAssertEqual(after.expenses[0].note, "Newer note")
            XCTAssertEqual(after.tngNotices[0].note, "Newer note")
            XCTAssertNil(after.expenses[0].items)
        }
    }

    func testPendingNotificationCanBeConfirmedWithItemsAndKeepsSourceAndNote() throws {
        for review in [false, true] {
            let notice = TNGNotice(id: "pending-items", body: "Original bank payment description", title: "Bank alert", date: date,
                                   usesReceivedDate: true, kind: "unknown", status: "pending", cents: 3500, party: "Shop", note: "Legacy note")
            var ledger = Ledger()
            ledger.tngNotices = [notice]
            ledger = try ledger.validated()
            if review {
                try ledger.resolveNotice(id: notice.id, purpose: "expense", party: "Shop", cents: 3500, date: date, category: "其他", remember: true, items: items)
            } else {
                XCTAssertThrowsError(try ledger.confirmTNGExpense(id: notice.id, merchant: "Shop", cents: 3500, date: date, category: "其他", items: items, entryDescription: String(repeating: "x", count: 2001)))
                XCTAssertTrue(ledger.expenses.isEmpty)
                XCTAssertEqual(ledger.tngNotices[0], notice)
                try ledger.confirmTNGExpense(id: notice.id, merchant: "Shop", cents: 3500, date: date, category: "其他", remember: true, items: items, entryDescription: "  Lunch and supplies  ")
                ledger = try ledger.validated()
                XCTAssertEqual(ledger.expenses[0].entryDescription, "Lunch and supplies")
                XCTAssertEqual(try LocalStore.decode(LocalStore.encode(ledger)).expenses[0].entryDescription, "Lunch and supplies")
            }
            let entry = try XCTUnwrap(ledger.expenses.first)
            XCTAssertEqual(entry.items, items)
            XCTAssertEqual(entry.note, "Legacy note")
            XCTAssertEqual(ledger.expenses.count, 1)
            XCTAssertEqual(ledger.tngNotices[0].body, notice.body)
            XCTAssertEqual(ledger.tngNotices[0].title, notice.title)
            XCTAssertEqual(ledger.tngNotices[0].expenseID, entry.id)
            XCTAssertEqual(ledger.spending(in: date), 3500)
            XCTAssertEqual(ledger.spending(in: date, category: "餐饮"), 1500)
            XCTAssertEqual(ledger.spending(in: date, category: "购物"), 2000)
            XCTAssertTrue(ledger.merchantCategories.isEmpty)
            XCTAssertThrowsError(try ledger.confirmTNGExpense(id: notice.id, merchant: "Shop", cents: 3500, date: date, category: "其他", items: items))
            XCTAssertEqual(ledger.expenses.count, 1)
        }
    }

    func testInvalidItemsLeavePendingNotificationUnchangedInBothConfirmationPaths() throws {
        for review in [false, true] {
            let notice = TNGNotice(id: "pending", body: "Original source text", title: "Payment", date: date,
                                   usesReceivedDate: true, kind: "unknown", status: "pending", cents: 3500, note: "Keep this")
            var ledger = Ledger()
            ledger.tngNotices = [notice]
            ledger = try ledger.validated()
            let invalid = [ExpenseItem(name: "Lunch", cents: 1500, category: "餐饮")]
            if review {
                XCTAssertThrowsError(try ledger.resolveNotice(id: notice.id, purpose: "expense", party: "Edited merchant", cents: 3500, date: date, category: "其他", items: invalid))
            } else {
                XCTAssertThrowsError(try ledger.confirmTNGExpense(id: notice.id, merchant: "Edited merchant", cents: 3500, date: date, category: "其他", items: invalid))
            }
            XCTAssertTrue(ledger.expenses.isEmpty)
            XCTAssertEqual(ledger.tngNotices, [notice])
            XCTAssertTrue(ledger.merchantCategories.isEmpty)
        }
    }

    func testExpenseSourceIndexKeepsOriginalNotificationsSeparateFromLegacyNotes() throws {
        var ledger = Ledger()
        _ = try ledger.receiveTNG(body: "You have paid RM35.00 for Shop.", title: "Original alert", date: date, eventID: "source-index")
        let original = ledger.tngNotices[0]
        try ledger.setNoticeNote(id: original.id, note: "A personal note, not the source")
        ledger.expenses.append(Expense(id: "manual", merchant: "Manual", cents: 100, date: date))
        ledger.expenses[0] = try ledger.expenses[0].replacingItems(items, allowedCategories: ledger.categoryNames)
        let index = LedgerNavigationIndex(ledger: try ledger.validated())
        let detail = try XCTUnwrap(index.detail(id: ledger.expenses[0].id))
        XCTAssertEqual(detail.sourceNotices.count, 1)
        XCTAssertEqual(detail.sourceNotices[0].body, original.body)
        XCTAssertEqual(detail.sourceNotices[0].title, original.title)
        XCTAssertEqual(detail.entry.note, "A personal note, not the source")
        XCTAssertTrue(try XCTUnwrap(index.detail(id: "manual")).sourceNotices.isEmpty)
        ledger.tngNotices.removeAll()
        XCTAssertTrue(try XCTUnwrap(LedgerNavigationIndex(ledger: ledger).detail(id: detail.entry.id)).sourceNotices.isEmpty)
        XCTAssertEqual(ledger.expenses[0].note, detail.entry.note)
    }

    func testItemsEditorCannotSilentlyChangeActiveSettlement() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = LocalStore(folder: folder), worker = LedgerRefreshWorker(store: store)
        try store.change { ledger in
            ledger.expenses = [Expense(merchant: "Lunch", cents: 3500, date: date, shares: [Share(name: "Amy", cents: 1000)], note: "Stored note")]
            let plan = try ledger.settlementPlan(friend: "Amy", selected: Set(ledger.friendDebtItems.map(\.id)), payment: 1000, date: date.addingTimeInterval(60))
            _ = try ledger.confirmSettlement(plan)
        }
        let before = try store.read(), original = try XCTUnwrap(store.read().expenses.first)
        let edited = try original.replacingItems(items, allowedCategories: before.categoryNames)
        do { try await worker.saveExpense(edited, replacing: original, rememberCategory: false); XCTFail("Undo the settlement before editing its items") }
        catch {
            XCTAssertEqual(try store.read().expenses, before.expenses)
            XCTAssertEqual(try store.read().settlements, before.settlements)
        }
    }

    func testRM35ItemsUseTheirCategoriesWithoutCountingParentTwice() throws {
        for source in ["手动", "TNG", "Apple Pay", "Maybank"] {
            let expense = purchase(source: source)
            let ledger = try Ledger(expenses: [expense]).validated()
            let overview = OverviewSnapshot(ledger: ledger, month: date)
            XCTAssertEqual(ledger.expenses.count, 1)
            XCTAssertEqual(overview.personal, 3500)
            XCTAssertEqual(overview.paid, 3500)
            XCTAssertEqual(overview.categoryTotals["餐饮"], 1500)
            XCTAssertEqual(overview.categoryTotals["购物"], 2000)
            XCTAssertEqual(overview.categoryTotals.values.reduce(0, +), 3500)
            XCTAssertEqual(ledger.spending(in: date, category: "其他"), 0)
            XCTAssertEqual(LedgerTimelineItem.grouped(expenses: ledger.expenses, transfers: []).flatMap(\.entries).count, 1)
            XCTAssertEqual(expense.purchaseDirection.formattedAmount(expense.purchaseDisplayCents), "−RM 35.00")
            XCTAssertEqual(try LocalStore.decode(LocalStore.encode(ledger)).expenses, [expense])
        }
    }

    func testItemsAllowRepeatedCategoriesAndPreserveEverySenWithSharesAndRefunds() throws {
        var expense = purchase()
        expense.shares = [Share(name: "Amy", cents: 1400)]
        var ledger = try Ledger(expenses: [expense]).validated()
        XCTAssertEqual(expense.personalItemAmounts, ["lunch-item": 900, "supplies-item": 1200])
        try ledger.addRefund(expenseID: expense.id, cents: 700, date: date.addingTimeInterval(60))
        let refunded = ledger.expenses[0]
        XCTAssertEqual(refunded.personal, 1680)
        XCTAssertEqual(refunded.personalItemAmounts, ["lunch-item": 720, "supplies-item": 960])
        XCTAssertEqual(refunded.categoryDistribution(total: refunded.personal), ["餐饮": 720, "购物": 960])
        XCTAssertEqual(ledger.friendSpending(friend: "Amy").categories.values.reduce(0, +), 1120)
        XCTAssertEqual(refunded.items, items, "Refunds do not erase original item prices")

        var small = Expense(merchant: "Rounding", cents: 3, date: date, shares: [Share(name: "Amy", cents: 1)])
        small.items = [ExpenseItem(id: "a", name: "A", cents: 1, category: "餐饮"),
                       ExpenseItem(id: "b", name: "B", cents: 1, category: "餐饮"),
                       ExpenseItem(id: "c", name: "C", cents: 1, category: "购物")]
        _ = try Ledger(expenses: [small]).validated()
        XCTAssertEqual(small.personalItemAmounts.values.reduce(0, +), 2)
        XCTAssertEqual(small.categoryDistribution(total: small.personal).values.reduce(0, +), 2)
        XCTAssertEqual(small.personalAmount(category: "餐饮"), (small.personalItemAmounts["a"] ?? 0) + (small.personalItemAmounts["b"] ?? 0))
        XCTAssertEqual(small.categorySummary.components(separatedBy: " / ").count, 2)
    }

    func testInvalidItemsRejectTotalsNamesCategoriesIDsAmountsAndDualAllocation() throws {
        func rejects(_ mutate: (inout Expense) -> Void) {
            var expense = purchase(); mutate(&expense)
            XCTAssertThrowsError(try Ledger(expenses: [expense]).validated())
        }
        rejects { $0.items?[0].cents = 1499 }
        rejects { $0.items?[0].name = " \n " }
        rejects { $0.items?[0].category = "Unknown category" }
        rejects { $0.items?[0].id = "supplies-item" }
        rejects { $0.items?[0].cents = 0 }
        rejects { $0.items?[0].cents = -1 }
        rejects { $0.items?[0].cents = Int.max }
        rejects { $0.items?[0].name = String(repeating: "x", count: 201) }
        rejects { $0.items = (0...100).map { ExpenseItem(id: String($0), name: "Item", cents: 1, category: "其他") } }
        rejects { $0.categoryAllocations = [CategoryAllocation(category: "餐饮", cents: 1500), CategoryAllocation(category: "购物", cents: 2000)] }
    }

    func testAutomaticPaymentStaysSavedDuringInvalidItemEditAndReplay() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = LocalStore(folder: folder)
        let body = "You have paid RM35.00 for Shop."
        try store.change { ledger in
            _ = try ledger.receiveTNG(body: body, date: date, eventID: "auto-items")
        }
        let before = try store.read()
        XCTAssertEqual(before.expenses.count, 1)
        XCTAssertNil(before.expenses[0].items)
        XCTAssertThrowsError(try store.change { ledger in
            ledger.expenses[0].items = [ExpenseItem(name: "Incomplete", cents: 1500, category: "餐饮")]
        })
        XCTAssertEqual(try store.read().expenses, before.expenses)
        try store.change { ledger in ledger.expenses[0].items = items }
        try store.change { ledger in
            _ = try ledger.receiveTNG(body: body, date: date.addingTimeInterval(300), eventID: "auto-items")
        }
        let after = try store.read()
        XCTAssertEqual(after.expenses.count, 1)
        XCTAssertEqual(after.expenses[0].id, before.expenses[0].id)
        XCTAssertEqual(after.expenses[0].items, items)
        XCTAssertEqual(after.tngNotices.map(\.expenseID), before.tngNotices.map(\.expenseID))
        XCTAssertEqual(after.spending(in: date), 3500)
        XCTAssertEqual(after.spending(in: date, category: "购物"), 2000)
    }

    func testEditingAndRemovingItemsUpdatesReportsAndSearchWithoutExtraEntries() throws {
        var ledger = try Ledger(expenses: [purchase()]).validated()
        XCTAssertEqual(try ledger.filteredEntries(in: date, search: "household", filter: LedgerFilter()).map(\.id), ["mixed"])
        var filter = LedgerFilter(); filter.category = "购物"
        XCTAssertEqual(try ledger.filteredEntries(in: date, search: "", filter: filter).count, 1)
        ledger.expenses[0].items?[0].name = "Dinner"
        ledger.expenses[0].items?[0].cents = 1000
        ledger.expenses[0].items?[1].cents = 2500
        ledger = try ledger.validated()
        XCTAssertEqual(ledger.spending(in: date, category: "餐饮"), 1000)
        ledger.expenses[0].items?.removeFirst()
        ledger.expenses[0].items?[0].cents = 3500
        ledger = try ledger.validated()
        XCTAssertEqual(ledger.spending(in: date, category: "购物"), 3500)
        XCTAssertEqual(ledger.expenses.count, 1)
        ledger.expenses[0].items = nil; ledger.expenses[0].category = "其他"
        ledger = try ledger.validated()
        XCTAssertEqual(ledger.spending(in: date, category: "其他"), 3500)
        XCTAssertEqual(try ledger.filteredEntries(in: date, search: "household", filter: LedgerFilter()).count, 0)
    }

    func testACategoryCountsOnlyItsPartOfAMixedReceipt() throws {
        let ledger = try Ledger(expenses: [purchase()]).validated()
        func timeline(_ category: String) throws -> LedgerTimelineSnapshot {
            try LedgerTimelineSnapshot(ledger: ledger, month: date, query: LedgerTimelineQuery(revision: 1, month: date, search: "",
                                                                                               filter: LedgerFilter(category: category), provider: "all"))
        }
        let overview = OverviewSnapshot(ledger: ledger, month: date)
        for (category, cents) in [("餐饮", 1500), ("购物", 2000)] {
            let chosen = try timeline(category)
            XCTAssertEqual(chosen.personal, cents)
            XCTAssertEqual(chosen.days.map(\.spending), [cents])
            XCTAssertEqual(overview.categoryTotals[category], cents, "The Ledger and the Overview say the same")
        }
        XCTAssertEqual(try timeline("").personal, 3500)
        XCTAssertEqual(try timeline("").days.map(\.spending), [3500])
    }

    func testSearchFindsAmountsAndFriendsAndForgivesSpaces() throws {
        for query in ["12", "12.5", "12.50", "RM12.50", "rm 12.50"] { XCTAssertTrue(Ledger.amountMatches(query, 1250), query) }
        XCTAssertTrue(Ledger.amountMatches("1,250", 125_000))
        XCTAssertTrue(Ledger.amountMatches("3", -300), "The way the money went doesn't matter")
        for query in ["1", "2.50", "12.51", "125", "", "RM", ".", "12a", "-", "12.5.0"] { XCTAssertFalse(Ledger.amountMatches(query, 1250), query) }
        var ledger = Ledger(expenses: [
            Expense(id: "shared", merchant: "Dinner", cents: 4000, date: date, shares: [Share(name: "Amy", cents: 2000)]),
            Expense(id: "alone", merchant: "Lunch", cents: 1250, date: date)
        ])
        let bank = BankAccount(name: "Bank", openingCents: 10_000, openingDate: date.addingTimeInterval(-86_400))
        let wallet = BankAccount(name: "Wallet", openingCents: 0, openingDate: bank.openingDate)
        ledger.bankAccounts = [bank, wallet]
        ledger.bankTransfers = [BankTransfer(id: "moved", fromAccountID: bank.id, toAccountID: wallet.id, cents: 3000, date: date)]
        func found(_ search: String) throws -> [String] {
            try LedgerTimelineSnapshot(ledger: ledger, month: date, query: LedgerTimelineQuery(revision: 1, month: date, search: search,
                                                                                               filter: LedgerFilter(), provider: "all"))
                .days.flatMap(\.entries).map(\.id)
        }
        XCTAssertEqual(try found("amy"), ["expense:shared"])
        XCTAssertEqual(try found("12.50"), ["expense:alone"])
        XCTAssertEqual(try found("30"), ["account-transfer:moved"])
        XCTAssertEqual(try found("Wallet "), ["account-transfer:moved"], "The keyboard adds a space after a word")
    }

    func testFriendPaidItemizedPurchaseStaysAnExpenseAfterPartialRepaymentAndUndo() throws {
        var expense = purchase()
        expense.paidByFriend = "Amy"; expense.shares = [Share(id: "amy", name: "Amy", cents: 1400)]
        var ledger = try Ledger(expenses: [expense]).validated()
        XCTAssertEqual(expense.accountDirection, .neutral)
        XCTAssertEqual(expense.paidFromMyAccount, 0)
        XCTAssertEqual(expense.purchaseDirection.formattedAmount(expense.purchaseDisplayCents), "−RM 21.00")
        XCTAssertEqual(ledger.payableToPayer(expense), 2100)
        let plan = try ledger.repaymentPlan(friend: "amy", selected: Set(ledger.friendDebtItems.map(\.id)), payment: 500, date: date.addingTimeInterval(60), direction: .outgoing)
        let id = try ledger.confirmSettlement(plan)
        XCTAssertEqual(ledger.payableToPayer(expense), 1600)
        XCTAssertEqual(ledger.spending(in: date), 2100)
        XCTAssertEqual(OverviewSnapshot(ledger: ledger, month: date).paid, 0)
        XCTAssertEqual(ledger.expenses[0].purchaseDisplayCents, 2100)
        XCTAssertEqual(ledger.expenses[0].items, items)
        XCTAssertEqual(ledger.settlements[0].lines[0].expense.items, items)
        var changed = ledger; changed.expenses[0].items?[0].name = "Different purchase"
        XCTAssertThrowsError(try changed.validated(), "Settled audit details cannot silently change")
        try ledger.undoSettlement(id: id)
        XCTAssertEqual(ledger.payableToPayer(expense), 2100)
        ledger.expenses[0].items?[0].name = "Lunch updated"
        _ = try ledger.validated()
        XCTAssertEqual(ledger.expenses.count, 1)
        XCTAssertEqual(ledger.spending(in: date, category: "餐饮"), 900)
        let finalPlan = try ledger.repaymentPlan(friend: "amy", selected: Set(ledger.friendDebtItems.map(\.id)), payment: 2100, date: date.addingTimeInterval(120), direction: .outgoing)
        try ledger.confirmSettlement(finalPlan)
        XCTAssertEqual(ledger.payableToPayer(ledger.expenses[0]), 0)
        XCTAssertEqual(ledger.expenses[0].purchaseDisplayCents, 2100)
        XCTAssertEqual(ledger.spending(in: date), 2100)
        let restored = try LocalStore.decode(LocalStore.encode(ledger))
        // Backups store whole-second ISO dates; undo uses the current instant.
        let expectedSettlements = ledger.settlements.map { record in
            var expected = record
            if let voidedAt = expected.voidedAt {
                expected.voidedAt = Date(timeIntervalSince1970: voidedAt.timeIntervalSince1970.rounded(.down))
            }
            return expected
        }
        XCTAssertEqual(restored.settlements, expectedSettlements)
        XCTAssertEqual(restored.expenses, ledger.expenses)
    }

    func testEntirelyMineFriendPaidItemsKeepDebtThroughBackupAndUndo() throws {
        var expense = purchase()
        expense.paidByFriend = "Amy"
        // The payer's own share is zero when the purchase is entirely mine.
        expense.shares = [Share(id: "amy", name: "Amy", cents: 0)]
        var ledger = try Ledger(expenses: [expense]).validated()
        XCTAssertEqual(expense.shares[0].cents, 0)
        XCTAssertEqual(expense.purchaseDirection.formattedAmount(expense.purchaseDisplayCents), "−RM 35.00")
        XCTAssertEqual(expense.paidFromMyAccount, 0)
        XCTAssertEqual(ledger.payableToPayer(expense), 3500)
        let plan = try ledger.repaymentPlan(friend: "amy", selected: Set(ledger.friendDebtItems.map(\.id)),
                                            payment: 500, date: date.addingTimeInterval(60), direction: .outgoing)
        let id = try ledger.confirmSettlement(plan)
        ledger = try LocalStore.decode(LocalStore.encode(ledger))
        XCTAssertEqual(ledger.payableToPayer(ledger.expenses[0]), 3000)
        XCTAssertEqual(ledger.expenses, [expense])
        XCTAssertEqual(ledger.settlements[0].lines[0].expense.items, items)
        XCTAssertEqual(OverviewSnapshot(ledger: ledger, month: date).categoryTotals, ["餐饮": 1500, "购物": 2000])
        XCTAssertEqual(ledger.spending(in: date), 3500)
        try ledger.undoSettlement(id: id)
        XCTAssertEqual(ledger.payableToPayer(ledger.expenses[0]), 3500)
        XCTAssertEqual(ledger.spending(in: date), 3500)
        XCTAssertEqual(ledger.expenses.count, 1)
        XCTAssertTrue(ledger.tngNotices.isEmpty)
    }

    func testItemizedExactOffsetKeepsBothPurchasesAndCategoryTotals() throws {
        var mine = purchase(); mine.shares = [Share(name: "Amy", cents: 1750)]
        var friend = purchase(); friend.id = "friend-purchase"
        friend.paidByFriend = "Amy"; friend.shares = [Share(name: "Amy", cents: 1750)]
        var ledger = try Ledger(expenses: [mine, friend]).validated()
        let plan = try ledger.settlementPlan(friend: "amy", selected: Set(ledger.friendDebtItems.map(\.id)), payment: 0, date: date.addingTimeInterval(60))
        let id = try ledger.confirmSettlement(plan)
        XCTAssertEqual(ledger.settlements[0].transfer, 0)
        XCTAssertEqual(ledger.friendBalances[0].owed, 0)
        XCTAssertEqual(ledger.friendBalances[0].payable, 0)
        XCTAssertEqual(ledger.expenses, [mine, friend])
        let overview = OverviewSnapshot(ledger: ledger, month: date)
        XCTAssertEqual(overview.personal, 3500)
        XCTAssertEqual(overview.categoryTotals, ["餐饮": 1500, "购物": 2000])
        XCTAssertTrue(ledger.tngNotices.isEmpty)
        try ledger.undoSettlement(id: id)
        XCTAssertEqual(ledger.friendBalances[0].owed, 1750)
        XCTAssertEqual(ledger.friendBalances[0].payable, 1750)
        XCTAssertEqual(ledger.spending(in: date), 3500)
    }

    func testItemCategoriesRenameDeleteProtectionCSVAndBackupCompatibility() throws {
        var ledger = Ledger(expenses: [purchase()])
        let custom = CustomCategory(name: "Household")
        try ledger.saveCategory(custom)
        ledger.expenses[0].items?[1].category = custom.name
        _ = try ledger.validated()
        XCTAssertThrowsError(try ledger.deleteCategory(custom.id))
        var renamed = custom; renamed.name = "Home supplies"; try ledger.saveCategory(renamed)
        XCTAssertEqual(ledger.expenses[0].items?[1].category, "Home supplies")
        XCTAssertEqual(ledger.spending(in: date, category: "Home supplies"), 2000)
        let exported = String(decoding: ledger.csv(month: date, splits: false), as: UTF8.self)
        XCTAssertTrue(exported.contains("items_MYR"))
        XCTAssertTrue(exported.contains("Household supplies:20.00:Home supplies"))
        let restored = try LocalStore.decode(LocalStore.encode(ledger))
        XCTAssertEqual(restored.version, 6)
        XCTAssertEqual(restored.expenses, ledger.expenses)

        var legacy = purchase(); legacy.items = nil; legacy.note = "Keep me"; legacy.tags = ["Trip"]
        let encoded = try LocalStore.encode(Ledger(expenses: [legacy]))
        for version in 1...5 {
            var object = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
            object["version"] = version
            let migrated = try LocalStore.decode(JSONSerialization.data(withJSONObject: object))
            XCTAssertEqual(migrated.version, 6)
            XCTAssertEqual(migrated.expenses, [legacy])
        }
    }

    func testItemizedAutomaticPurchaseCannotBeConvertedToSettlementPayment() throws {
        var debt = purchase(); debt.paidByFriend = "Amy"
        debt.shares = [Share(name: "Amy", cents: 0)]
        var ledger = Ledger(expenses: [debt])
        let plan = try ledger.repaymentPlan(friend: "amy", selected: Set(ledger.friendDebtItems.map(\.id)), payment: 3500, date: date.addingTimeInterval(60), direction: .outgoing)
        let settlementID = try ledger.confirmSettlement(plan)
        var automatic = purchase(source: "TNG"); automatic.id = "auto-purchase"
        ledger.expenses.append(automatic)
        ledger.tngNotices.append(TNGNotice(id: "bank", body: "Payment RM35.00", title: "Payment", date: date.addingTimeInterval(60), usesReceivedDate: false,
                                         kind: "payment", status: "recorded", cents: 3500, party: "Shop", expenseID: automatic.id, sourceBank: "TNG"))
        _ = try ledger.validated()
        XCTAssertThrowsError(try ledger.linkSettlementPayment(settlementID: settlementID, noticeID: "bank"))
        XCTAssertEqual(ledger.expenses.count, 2)
        XCTAssertEqual(ledger.expenses[1].items, items)
        XCTAssertNil(ledger.settlements[0].paymentNoticeID)
    }
}

final class LedgerTests: XCTestCase {
    private var settlementDate: Date { Date(timeIntervalSince1970: 1_700_000_100) }
    private func settlementExample() -> Ledger {
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        return Ledger(expenses: [
            Expense(id: "lunch", merchant: "Lunch", cents: 6000, date: date, category: "餐饮", shares: [Share(id: "amy-lunch", name: "Amy", cents: 3000)]),
            Expense(id: "drinks", merchant: "Drinks", cents: 2000, date: date, category: "餐饮", shares: [Share(id: "amy-drinks", name: "Amy", cents: 1000)], paidByFriend: "Amy"),
            Expense(id: "mine", merchant: "Personal purchase", cents: 1500, date: date, category: "购物", shares: [Share(id: "amy-mine", name: "Amy", cents: 0)], paidByFriend: "Amy")
        ])
    }
    private func settlementNotice(id: String = "receipt", cents: Int = 500, kind: String = "incoming", reference: String = "BANK-123") -> TNGNotice {
        TNGNotice(id: id, body: "Bank transfer", title: "Transfer", date: settlementDate, usesReceivedDate: false,
                  kind: kind, status: "pending", cents: cents, party: "Amy", expenseID: nil, sourceBank: "TNG", bankReference: reference)
    }
    private func fullSettlement(_ ledger: inout Ledger, payment: Int = 500) throws -> String {
        let selected = Set(ledger.friendDebtItems.map(\.id))
        let plan = try ledger.settlementPlan(friend: "AMY", selected: selected, payment: payment, date: settlementDate)
        return try ledger.confirmSettlement(plan)
    }

    func testNetSettlementExampleKeepsRM55SpendingAndAllOriginalItems() throws {
        var ledger = try settlementExample().validated()
        let original = ledger.expenses
        XCTAssertEqual(ledger.friendBalances[0].owed, 3000)
        XCTAssertEqual(ledger.friendBalances[0].payable, 2500)
        let snapshot = OverviewSnapshot(ledger: ledger, month: settlementDate)
        XCTAssertEqual(snapshot.personal, 5500)
        XCTAssertEqual(snapshot.paid, 6000)
        let id = try fullSettlement(&ledger)
        XCTAssertEqual(ledger.settlements[0].id, id)
        XCTAssertEqual(ledger.settlements[0].transfer, 500)
        XCTAssertEqual(ledger.settlements[0].lines.count, 3)
        XCTAssertEqual(Set(ledger.settlements[0].lines.map { $0.expense.id }), Set(original.map(\.id)))
        XCTAssertEqual(ledger.friendBalances[0].owed, 0)
        XCTAssertEqual(ledger.friendBalances[0].payable, 0)
        XCTAssertEqual(ledger.expenses, original)
        XCTAssertEqual(ledger.spending(in: settlementDate), 5500)
        XCTAssertTrue(ledger.tngNotices.isEmpty, "Manual settlement must not invent a bank receipt or income")
        XCTAssertEqual(try LocalStore.decode(LocalStore.encode(ledger)).settlements, ledger.settlements)
    }

    func testPartialNetPaymentLeavesRemainderAndUnselectedItemsOutstanding() throws {
        var ledger = settlementExample()
        let selected = Set(ledger.friendDebtItems.map(\.id))
        ledger.expenses.append(Expense(id: "unselected", merchant: "Other lunch", cents: 1000, date: settlementDate,
                                       shares: [Share(name: "Amy", cents: 1000)]))
        let plan = try ledger.settlementPlan(friend: "amy", selected: selected, payment: 200, date: settlementDate)
        XCTAssertEqual(plan.offset, 2500)
        XCTAssertEqual(plan.fullNet, 500)
        try ledger.confirmSettlement(plan)
        XCTAssertEqual(ledger.friendDebtItems.first { $0.expense.id == "lunch" }?.balance, 300)
        XCTAssertEqual(ledger.friendDebtItems.first { $0.expense.id == "unselected" }?.balance, 1000)
        XCTAssertEqual(ledger.friendBalances[0].owed, 1300)
        XCTAssertEqual(ledger.friendBalances[0].payable, 0)
        XCTAssertEqual(ledger.spending(in: settlementDate), 5500)
        let lunch = ledger.expenses[0]
        XCTAssertThrowsError(try ledger.repay(expenseID: lunch.id, shareID: lunch.shares[0].id, cents: 301, date: settlementDate))
        try ledger.repay(expenseID: lunch.id, shareID: lunch.shares[0].id, cents: 300, date: settlementDate)
        XCTAssertEqual(ledger.friendBalances[0].owed, 1000)
        _ = try ledger.validated()
    }

    func testExactOffsetNeedsNoTransferAndKeepsOriginalSpending() throws {
        var ledger = settlementExample()
        ledger.expenses[2].cents = 2000 // Friend-paid personal cost now totals RM30 against RM30 receivable.
        let before = ledger.spending(in: settlementDate)
        let id = try fullSettlement(&ledger, payment: 0)
        XCTAssertEqual(ledger.settlements.first { $0.id == id }?.transfer, 0)
        XCTAssertEqual(ledger.friendBalances[0].owed, 0)
        XCTAssertEqual(ledger.friendBalances[0].payable, 0)
        XCTAssertEqual(ledger.spending(in: settlementDate), before)
        ledger.tngNotices.append(settlementNotice())
        XCTAssertThrowsError(try ledger.linkSettlementPayment(settlementID: id, noticeID: "receipt"))
    }

    func testOffsetsOnlyAndInvalidOrStaleSettlementPreviews() throws {
        var ledger = settlementExample()
        let selected = Set(ledger.friendDebtItems.map(\.id))
        XCTAssertThrowsError(try ledger.settlementPlan(friend: "Amy", selected: selected, payment: 501, date: settlementDate))
        XCTAssertThrowsError(try ledger.settlementPlan(friend: "Amy", selected: selected, payment: 500, date: Date(timeIntervalSince1970: 100)))
        let plan = try ledger.settlementPlan(friend: "Amy", selected: selected, payment: 500, date: settlementDate)
        ledger.expenses[0].merchant = "Edited lunch"
        XCTAssertThrowsError(try ledger.confirmSettlement(plan))
        XCTAssertTrue(ledger.settlements.isEmpty)
        try fullSettlement(&ledger, payment: 0)
        XCTAssertEqual(ledger.friendBalances[0].owed, 500)
        XCTAssertEqual(ledger.friendBalances[0].payable, 0)
    }

    func testSettlementPaymentRequiresConfirmationAndCannotBeAppliedTwice() throws {
        var ledger = settlementExample()
        let id = try fullSettlement(&ledger)
        ledger.tngNotices = [settlementNotice()]
        XCTAssertNil(ledger.settlements[0].paymentNoticeID, "Matching amount must not auto-link")
        try ledger.linkSettlementPayment(settlementID: id, noticeID: "receipt")
        XCTAssertEqual(ledger.tngNotices[0].status, "settlement")
        XCTAssertFalse(ledger.tngNotices.contains { $0.status == "income" })
        XCTAssertEqual(ledger.spending(in: settlementDate), 5500)
        XCTAssertThrowsError(try ledger.linkSettlementPayment(settlementID: id, noticeID: "receipt"))
        ledger.expenses.append(Expense(id: "next", merchant: "Next expense", cents: 500, date: settlementDate, shares: [Share(name: "Amy", cents: 500)]))
        let nextItem = try XCTUnwrap(ledger.friendDebtItems.first { $0.expense.id == "next" })
        let nextPlan = try ledger.settlementPlan(friend: "amy", selected: [nextItem.id], payment: 500, date: settlementDate)
        let nextID = try ledger.confirmSettlement(nextPlan)
        XCTAssertThrowsError(try ledger.linkSettlementPayment(settlementID: nextID, noticeID: "receipt"))
        ledger.tngNotices.append(settlementNotice(id: "duplicate-reference"))
        XCTAssertThrowsError(try ledger.linkSettlementPayment(settlementID: nextID, noticeID: "duplicate-reference", distinctConfirmed: true))
        ledger.tngNotices.append(settlementNotice(id: "independent", reference: "BANK-456"))
        try ledger.linkSettlementPayment(settlementID: nextID, noticeID: "independent")
        _ = try ledger.validated()
    }

    func testUndoSettlementRestoresDebtsAndKeepsOneBankPayment() throws {
        var ledger = settlementExample()
        let original = ledger.expenses
        let id = try fullSettlement(&ledger)
        ledger.tngNotices = [settlementNotice()]
        try ledger.linkSettlementPayment(settlementID: id, noticeID: "receipt")
        XCTAssertThrowsError(try ledger.deleteAutomaticRecord(ledger.tngNotices[0]))
        try ledger.undoSettlement(id: id)
        XCTAssertEqual(ledger.expenses, original)
        XCTAssertEqual(ledger.friendBalances[0].owed, 3000)
        XCTAssertEqual(ledger.friendBalances[0].payable, 2500)
        XCTAssertEqual(ledger.spending(in: settlementDate), 5500)
        XCTAssertEqual(ledger.tngNotices.count, 1)
        XCTAssertEqual(ledger.tngNotices[0].id, "receipt")
        XCTAssertEqual(ledger.tngNotices[0].status, "pending")
        XCTAssertNil(ledger.tngNotices[0].settlementID)
        XCTAssertFalse(ledger.settlements[0].active)
        XCTAssertThrowsError(try ledger.undoSettlement(id: id))
        let replacement = try fullSettlement(&ledger)
        try ledger.linkSettlementPayment(settlementID: replacement, noticeID: "receipt")
        XCTAssertEqual(ledger.tngNotices.count, 1)
        XCTAssertEqual(ledger.spending(in: settlementDate), 5500)
        _ = try ledger.validated()
    }

    func testOutgoingSettlementConvertsAutomaticExpenseAndUndoNeverRecreatesIt() throws {
        var ledger = settlementExample()
        let account = BankAccount(name: "TNG", openingCents: 10000, openingDate: settlementDate.addingTimeInterval(-60))
        ledger.bankAccounts = [account]
        ledger.expenses = [ledger.expenses[2]]
        let item = ledger.friendDebtItems[0]
        let plan = try ledger.settlementPlan(friend: "amy", selected: [item.id], payment: 1500, date: settlementDate)
        let id = try ledger.confirmSettlement(plan)
        var automatic = Expense(id: "automatic-transfer", merchant: "Amy transfer", cents: 1500, date: settlementDate, source: "TNG")
        automatic.bankAccountID = account.id
        ledger.expenses.append(automatic)
        var notice = settlementNotice(cents: 1500, kind: "payment")
        notice.status = "recorded"; notice.expenseID = automatic.id
        notice.bankAccountID = account.id
        ledger.tngNotices = [notice]
        XCTAssertEqual(ledger.bankBalance(account), 8500)
        XCTAssertEqual(ledger.spending(in: settlementDate), 3000)
        try ledger.linkSettlementPayment(settlementID: id, noticeID: notice.id)
        XCTAssertEqual(ledger.spending(in: settlementDate), 1500)
        XCTAssertEqual(ledger.settlements[0].convertedPayment, automatic)
        XCTAssertEqual(ledger.bankBalance(account), 8500, "Converting the automatic expense keeps exactly one net payment deduction")
        XCTAssertEqual(ledger.expenses.count, 1)
        XCTAssertEqual(ledger.friendBalances[0].payable, 0)
        try ledger.undoSettlement(id: id)
        XCTAssertEqual(ledger.spending(in: settlementDate), 1500)
        XCTAssertEqual(ledger.friendBalances[0].payable, 1500)
        XCTAssertEqual(ledger.tngNotices.count, 1)
        XCTAssertEqual(ledger.tngNotices[0].status, "transfer")
        XCTAssertNil(ledger.tngNotices[0].expenseID)
        _ = try ledger.validated()
    }

    func testSettledExpenseEditsStayLockedButLaterRefundKeepsSettlement() throws {
        var ledger = settlementExample()
        let id = try fullSettlement(&ledger)
        var refunded = ledger
        try refunded.addRefund(expenseID: "lunch", cents: 1000, date: settlementDate)
        XCTAssertEqual(refunded.settlements, ledger.settlements, "Keep the original payment audit snapshot")
        XCTAssertEqual(refunded.friendBalances[0].payable, 500)
        XCTAssertNoThrow(try refunded.validated())
        XCTAssertThrowsError(try ledger.deleteLedgerExpense(ledger.expenses[0]))
        var changed = ledger
        changed.expenses[0].cents += 100
        XCTAssertThrowsError(try changed.validated())
        changed = ledger; changed.expenses[0].paidByFriend = "Amy"
        XCTAssertThrowsError(try changed.validated())
        changed = ledger; changed.expenses[0].category = "交通"
        XCTAssertThrowsError(try changed.validated())
        changed = ledger; changed.expenses[0].note = "A note is safe to edit"
        XCTAssertNoThrow(try changed.validated())
        try ledger.undoSettlement(id: id)
        try ledger.addRefund(expenseID: "lunch", cents: 1000, date: settlementDate)
        XCTAssertEqual(ledger.spending(in: settlementDate), 5000)
        XCTAssertEqual(ledger.friendBalances[0].owed, 2500)
        _ = try ledger.validated()
    }

    func testRefundAfterFriendsPaidLinksBothReturnsWithoutReplayingReceipts() throws {
        let purchaseDate = settlementDate.addingTimeInterval(-86400)
        let card = BankAccount(name: "Card", openingCents: 10000, openingDate: purchaseDate.addingTimeInterval(-60))
        let wallet = BankAccount(name: "TNG", openingCents: 10000, openingDate: purchaseDate.addingTimeInterval(-60))
        let expense = Expense(bankAccountID: card.id, id: "shared", merchant: "Grab", cents: 6000, date: purchaseDate,
                              shares: [Share(id: "amy", name: "Amy", cents: 2000), Share(id: "bob", name: "Bob", cents: 2000)])
        var ledger = Ledger(expenses: [expense]); ledger.bankAccounts = [card, wallet]
        for share in expense.shares {
            let plan = try ledger.repaymentPlan(friend: share.name, selected: [FriendDebtItem.key(expense.id, share.id)], payment: 2000, date: settlementDate, direction: .incoming)
            _ = try ledger.confirmManualSettlement(plan, id: "received-" + share.id, accountID: wallet.id)
        }
        let receipts = ledger.settlements
        let refundDate = settlementDate.addingTimeInterval(86400)
        _ = try ledger.receiveTNG(body: "We've reviewed your GrabFood report and issued you a refund of MYR 60.00. Tap for more",
                                  title: "Successful Refund!", date: refundDate, eventID: "grab-refund", sourceApp: "Grab")
        let refundNoticeID = try XCTUnwrap(ledger.tngNotices.last?.id)
        XCTAssertEqual(ledger.bankBalance(card), 4000, "Merchant-issued refund must await receipt confirmation")
        ledger.tngNotices[ledger.tngNotices.count - 1].bankAccountID = card.id
        try ledger.resolveNotice(id: refundNoticeID, purpose: "refund", party: "Grab", cents: 6000, date: refundDate, relatedID: expense.id)
        XCTAssertEqual(ledger.settlements, receipts)
        XCTAssertEqual(ledger.friendBalances.reduce(0) { $0 + $1.payable }, 4000)
        XCTAssertEqual(ledger.bankBalance(card), 10000)
        XCTAssertEqual(ledger.bankBalance(wallet), 14000)
        XCTAssertEqual(ledger.expenses[0].personal, 0)

        let returnDate = refundDate.addingTimeInterval(60)
        var payment = TNGNotice(id: "return-notice", body: "You transferred RM20.00", title: "Transfer", date: returnDate,
                                usesReceivedDate: false, kind: "transfer", status: "transfer", cents: 2000, party: "Amy")
        payment.bankAccountID = wallet.id
        ledger.tngNotices.append(payment)
        let amyPlan = try ledger.repaymentPlan(friend: "Amy", selected: [FriendDebtItem.key(expense.id, "amy")], payment: 2000, date: returnDate, direction: .outgoing)
        let amyReturn = try ledger.confirmNoticeNetSettlement(noticeID: payment.id, plan: amyPlan)
        let bobPlan = try ledger.repaymentPlan(friend: "Bob", selected: [FriendDebtItem.key(expense.id, "bob")], payment: 2000, date: returnDate, direction: .outgoing)
        let bobReturn = try ledger.confirmManualSettlement(bobPlan, id: "return-bob", accountID: card.id)
        XCTAssertEqual(ledger.friendBalances.reduce(0) { $0 + $1.payable + $1.owed }, 0)
        XCTAssertEqual(ledger.bankBalance(card), 8000)
        XCTAssertEqual(ledger.bankBalance(wallet), 12000)
        XCTAssertTrue(ledger.incomes.isEmpty)
        XCTAssertEqual(ledger.expenses.count, 1)
        XCTAssertEqual(Array(ledger.settlements.prefix(2)), receipts)
        let refundID = try XCTUnwrap(ledger.expenses[0].refunds?.first?.id)
        let linkedRefund = try XCTUnwrap(ledger.tngNotices.first { $0.id == refundNoticeID })
        XCTAssertEqual(linkedRefund.relatedRecordID, expense.id)
        XCTAssertEqual(linkedRefund.relatedRefundID, refundID)
        let linkedReturn = try XCTUnwrap(ledger.settlements.first { $0.id == amyReturn })
        XCTAssertEqual(linkedReturn.lines.first?.expense.id, linkedRefund.relatedRecordID)
        XCTAssertEqual(linkedReturn.lines.first?.expense.refunds?.first?.id, linkedRefund.relatedRefundID)
        XCTAssertEqual(linkedReturn.paymentNoticeID, payment.id)
        let encoded = try LocalStore.encode(ledger)
        XCTAssertThrowsError(try ledger.confirmNoticeNetSettlement(noticeID: payment.id, plan: amyPlan))
        XCTAssertThrowsError(try ledger.removeRefund(expenseID: expense.id, refundID: refundID))
        XCTAssertThrowsError(try ledger.undoSettlement(id: receipts[0].id))
        XCTAssertEqual(try LocalStore.encode(ledger), encoded, "Rejected changes must be atomic")
        XCTAssertEqual(try LocalStore.decode(encoded).settlements, ledger.settlements)
        try ledger.undoSettlement(id: amyReturn)
        try ledger.undoSettlement(id: bobReturn)
        try ledger.reopenResolvedNotice(id: refundNoticeID)
        XCTAssertEqual(ledger.friendBalances.reduce(0) { $0 + $1.payable + $1.owed }, 0)
    }

    func testRefundDistinguishesUnpaidFriendsFromFriendsWhoAlreadyPaid() throws {
        let expense = Expense(id: "shared", merchant: "Grab", cents: 6000, date: settlementDate,
                              shares: [Share(id: "amy", name: "Amy", cents: 2000), Share(id: "bob", name: "Bob", cents: 2000)])
        var ledger = Ledger(expenses: [expense])
        try ledger.repay(expenseID: expense.id, shareID: "amy", cents: 2000, date: settlementDate)
        try ledger.addRefund(expenseID: expense.id, cents: 3000, date: settlementDate)
        XCTAssertEqual(ledger.friendDebtItems.first { $0.shareID == "amy" }?.balance, -1000)
        XCTAssertEqual(ledger.friendDebtItems.first { $0.shareID == "bob" }?.balance, 1000)
        try ledger.addRefund(expenseID: expense.id, cents: 3000, date: settlementDate)
        XCTAssertEqual(ledger.friendDebtItems.first { $0.shareID == "amy" }?.balance, -2000)
        XCTAssertEqual(ledger.friendDebtItems.first { $0.shareID == "bob" }?.balance, 0)
        XCTAssertEqual(ledger.expenses[0].shares[0].repaid, 2000)
        XCTAssertEqual(ledger.expenses[0].shares[1].repaid, 0)
        XCTAssertNoThrow(try ledger.validated())
    }

    func testOneOutgoingNotificationReturnsMultipleRefundedExpensesOnly() throws {
        let wallet = BankAccount(name: "TNG", openingCents: 10000, openingDate: settlementDate.addingTimeInterval(-86400))
        var ledger = settlementExample()
        ledger.expenses.remove(at: 1) // Keep an unrelated friend-paid debt.
        ledger.expenses.append(Expense(id: "more", merchant: "Another order", cents: 2000, date: settlementDate,
                                       shares: [Share(id: "amy-more", name: "Amy", cents: 1000)]))
        ledger.bankAccounts = [wallet]
        try ledger.repay(expenseID: "lunch", shareID: "amy-lunch", cents: 3000, date: settlementDate)
        try ledger.repay(expenseID: "more", shareID: "amy-more", cents: 1000, date: settlementDate)
        try ledger.addRefund(expenseID: "lunch", cents: 6000, date: settlementDate)
        try ledger.addRefund(expenseID: "more", cents: 2000, date: settlementDate)
        let eligible = ledger.friendRefundItems(friend: "Amy")
        XCTAssertEqual(Set(eligible.map { $0.expense.id }), ["lunch", "more"])
        let selected = Set(eligible.map(\.id))
        let paymentDay = Calendar.current.startOfDay(for: settlementDate)
        XCTAssertNoThrow(try ledger.friendRefundPlan(friend: "Amy", selected: selected, cents: 3000, date: paymentDay), "Same-day entry order must not hide refund confirmation")
        XCTAssertThrowsError(try ledger.friendRefundPlan(friend: "Amy", selected: selected, cents: 3000, date: paymentDay.addingTimeInterval(-1))) { error in
            XCTAssertTrue(error.localizedDescription.contains(dateLabel(paymentDay)), "Show the actual blocking date")
            XCTAssertTrue(eligible.contains { error.localizedDescription.contains($0.expense.displayName) }, "Identify the original expense to review")
        }
        XCTAssertThrowsError(try ledger.friendRefundPlan(friend: "Amy", selected: [FriendDebtItem.key("mine", nil)], cents: 100, date: settlementDate))
        XCTAssertThrowsError(try ledger.friendRefundPlan(friend: "Amy", selected: selected, cents: 4001, date: settlementDate))
        let plan = try ledger.friendRefundPlan(friend: "Amy", selected: selected, cents: 3000, date: settlementDate)
        ledger.tngNotices.append(TNGNotice(bankAccountID: wallet.id, id: "return", body: "Transferred RM30.00", title: "Transfer", date: settlementDate,
                                           usesReceivedDate: false, kind: "transfer", status: "transfer", cents: 3000, party: "Amy"))
        let id = try ledger.confirmNoticeNetSettlement(noticeID: "return", plan: plan)
        XCTAssertEqual(ledger.bankBalance(wallet), 7000)
        XCTAssertEqual(ledger.friendRefundItems(friend: "Amy").reduce(0) { $0 - $1.balance }, 1000)
        XCTAssertEqual(ledger.expenses.first { $0.id == "lunch" }?.shares[0].repaid, 3000)
        XCTAssertEqual(ledger.expenses.first { $0.id == "more" }?.shares[0].repaid, 1000)
        XCTAssertEqual(ledger.friendDebtItems.first { $0.expense.id == "mine" }?.balance, -1500)
        XCTAssertEqual(ledger.settlements.first { $0.id == id }?.paymentNoticeID, "return")
        XCTAssertThrowsError(try ledger.confirmNoticeNetSettlement(noticeID: "return", plan: plan))
        XCTAssertEqual(ledger.bankBalance(wallet), 7000)
        XCTAssertNoThrow(try LocalStore.decode(LocalStore.encode(ledger)))
    }

    func testPartialRefundAndPartialReturnLeaveCorrectOriginalShareBalances() throws {
        var ledger = settlementExample(); ledger.expenses = [ledger.expenses[0]]
        try ledger.repay(expenseID: "lunch", shareID: "amy-lunch", cents: 3000, date: settlementDate)
        try ledger.addRefund(expenseID: "lunch", cents: 2000, date: settlementDate)
        XCTAssertEqual(ledger.friendBalances[0].payable, 1000)
        let selected: Set<String> = [FriendDebtItem.key("lunch", "amy-lunch")]
        let plan = try ledger.repaymentPlan(friend: "Amy", selected: selected, payment: 400, date: settlementDate, direction: .outgoing)
        _ = try ledger.confirmSettlement(plan)
        XCTAssertEqual(ledger.friendBalances[0].payable, 600)
        XCTAssertEqual(ledger.expenses[0].shares[0].repaid, 3000)
        XCTAssertThrowsError(try ledger.repaymentPlan(friend: "Amy", selected: selected, payment: 601, date: settlementDate, direction: .outgoing))
        XCTAssertThrowsError(try ledger.repaymentPlan(friend: "Amy", selected: selected, payment: 600, date: settlementDate, direction: .incoming))
        try ledger.addRefund(expenseID: "lunch", cents: 1000, date: settlementDate)
        XCTAssertEqual(ledger.friendBalances[0].payable, 1100)
        XCTAssertNoThrow(try LocalStore.decode(LocalStore.encode(ledger)))
    }

    func testRefundToOriginalFriendPayerAfterSettlementBecomesReceivable() throws {
        var ledger = settlementExample(); ledger.expenses = [ledger.expenses[2]]
        _ = try fullSettlement(&ledger, payment: 1500)
        try ledger.addRefund(expenseID: "mine", cents: 1500, date: settlementDate)
        XCTAssertEqual(ledger.friendBalances[0].owed, 1500)
        XCTAssertEqual(ledger.friendBalances[0].payable, 0)
        XCTAssertNoThrow(try ledger.validated())
    }

    func testRepaymentsAndRefundsAreIncludedInOutstandingNetBalance() throws {
        var ledger = settlementExample()
        try ledger.repay(expenseID: "lunch", shareID: "amy-lunch", cents: 1000, date: settlementDate)
        try ledger.addRefund(expenseID: "lunch", cents: 1000, date: settlementDate)
        XCTAssertEqual(ledger.friendBalances[0].owed, 1500)
        XCTAssertEqual(ledger.friendBalances[0].payable, 2500)
        let id = try fullSettlement(&ledger, payment: 1000)
        XCTAssertEqual(ledger.settlements.first { $0.id == id }?.transfer, -1000)
        XCTAssertEqual(ledger.friendBalances[0].owed, 0)
        XCTAssertEqual(ledger.friendBalances[0].payable, 0)
        XCTAssertEqual(ledger.spending(in: settlementDate), 5000)
    }

    func testLegacyPayerAndV5SettlementBackupRoundTrip() throws {
        var legacy = settlementExample()
        legacy.expenses = [legacy.expenses[0]]
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: LocalStore.encode(legacy)) as? [String: Any])
        object["version"] = 4; object.removeValue(forKey: "settlements")
        let migrated = try LocalStore.decode(JSONSerialization.data(withJSONObject: object))
        XCTAssertEqual(migrated.version, 6)
        XCTAssertNil(migrated.expenses[0].paidByFriend)
        XCTAssertEqual(migrated.friendBalances[0].owed, 3000)
        XCTAssertTrue(migrated.settlements.isEmpty)
        var ledger = settlementExample()
        let id = try fullSettlement(&ledger)
        ledger.tngNotices = [settlementNotice()]
        try ledger.linkSettlementPayment(settlementID: id, noticeID: "receipt")
        let restored = try LocalStore.decode(LocalStore.exportData(ledger))
        XCTAssertEqual(restored.expenses, ledger.expenses)
        XCTAssertEqual(restored.settlements, ledger.settlements)
        XCTAssertEqual(restored.friendBalances[0].owed, 0)
        XCTAssertEqual(restored.tngNotices[0].settlementID, id)
    }

    func testFriendPaidOwnershipModesKeepSpendingSeparateFromMyAccount() throws {
        for friendShare in [0, 500, 700, 1000] {
            let expense = Expense(merchant: "Purchase", cents: 1000, date: settlementDate,
                                  shares: [Share(name: "Amy", cents: friendShare)], paidByFriend: "Amy")
            let ledger = try Ledger(expenses: [expense]).validated()
            XCTAssertEqual(ledger.spending(in: settlementDate), 1000 - friendShare)
            XCTAssertEqual(ledger.friendBalances[0].payable, 1000 - friendShare)
            XCTAssertEqual(ledger.friendBalances[0].owed, 0)
            XCTAssertEqual(OverviewSnapshot(ledger: ledger, month: settlementDate).paid, 0)
        }
        XCTAssertEqual(try nonnegativeCents("0.00"), 0)
        XCTAssertThrowsError(try nonnegativeCents("-1"))
    }

    func testSettlementCannotReuseClassifiedReceiptAndLegacyFlowCannotReuseSettlement() throws {
        var ledger = settlementExample()
        let id = try fullSettlement(&ledger)
        var used = settlementNotice(id: "already-income")
        used.status = "income"
        ledger.tngNotices = [used, settlementNotice()]
        XCTAssertThrowsError(try ledger.linkSettlementPayment(settlementID: id, noticeID: "receipt", distinctConfirmed: true))
        ledger.tngNotices.removeAll { $0.id == used.id }
        try ledger.linkSettlementPayment(settlementID: id, noticeID: "receipt")
        ledger.tngNotices.append(settlementNotice(id: "second-notification"))
        XCTAssertThrowsError(try ledger.resolveTNGIncoming(id: "second-notification", purpose: "income", date: settlementDate, distinctConfirmed: true))
        XCTAssertEqual(ledger.tngNotices[1].status, "pending")
    }

    func testAutomaticSettlementPaymentNeverReplaysAfterLinkOrUndo() throws {
        var ledger = settlementExample()
        ledger.expenses = [ledger.expenses[2]]
        let item = ledger.friendDebtItems[0]
        let plan = try ledger.settlementPlan(friend: "amy", selected: [item.id], payment: 1500, date: settlementDate)
        let id = try ledger.confirmSettlement(plan)
        let body = "You have paid RM15.00 to AMY."
        let date = settlementDate.addingTimeInterval(86400)
        let result = try ledger.processTNGNotification(body: body, title: "DuitNow Payment", date: date, eventID: "settlement-bank-payment")
        let noticeID = try XCTUnwrap(result.noticeID)
        try ledger.linkSettlementPayment(settlementID: id, noticeID: noticeID, distinctConfirmed: true)
        _ = try ledger.processTNGNotification(body: body, title: "DuitNow Payment", date: date, eventID: "settlement-bank-payment")
        XCTAssertEqual(ledger.expenses.count, 1)
        XCTAssertEqual(ledger.tngNotices.count, 1)
        try ledger.undoSettlement(id: id)
        _ = try ledger.processTNGNotification(body: body, title: "DuitNow Payment", date: date, eventID: "settlement-bank-payment")
        XCTAssertEqual(ledger.expenses.count, 1)
        XCTAssertEqual(ledger.tngNotices.count, 1)
        XCTAssertEqual(ledger.spending(in: settlementDate), 1500)
    }

    func testSettlementEditFailureLeavesStoredLedgerUntouched() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = LocalStore(folder: folder)
        try store.change { $0 = settlementExample() }
        let loaded = try store.read()
        let plan = try loaded.settlementPlan(friend: "amy", selected: Set(loaded.friendDebtItems.map(\.id)), payment: 500, date: settlementDate)
        try store.change { try $0.confirmSettlement(plan, id: "stored-settlement") }
        let committed = try store.readSnapshot()
        XCTAssertThrowsError(try store.change { $0.expenses[0].cents += 100 })
        XCTAssertEqual(try store.readSnapshot().signature, committed.signature)
        XCTAssertEqual(try store.read().settlements.count, 1)
        XCTAssertEqual(try store.read().friendBalances[0].owed, 0)
        XCTAssertEqual(try store.read().spending(in: settlementDate), 5500)
    }

    func testSettlementBackupRejectsInvalidPaymentLinkAndIntegerOverflow() throws {
        var ledger = settlementExample()
        _ = try fullSettlement(&ledger)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: LocalStore.encode(ledger)) as? [String: Any])
        var records = try XCTUnwrap(object["settlements"] as? [[String: Any]])
        records[0]["transfer"] = Int.min
        object["settlements"] = records
        XCTAssertThrowsError(try LocalStore.decode(JSONSerialization.data(withJSONObject: object)))
        ledger.settlements[0].paymentNoticeID = "missing-bank-record"
        XCTAssertThrowsError(try ledger.validated())
    }

    func testSettlementCannotUseBalancesFromLaterRepaymentsOrRefunds() throws {
        var ledger = settlementExample()
        let repaymentDate = settlementDate.addingTimeInterval(86400)
        try ledger.repay(expenseID: "lunch", shareID: "amy-lunch", cents: 1000, date: repaymentDate)
        let selected = Set(ledger.friendDebtItems.map(\.id))
        XCTAssertThrowsError(try ledger.settlementPlan(friend: "amy", selected: selected, payment: 500, date: settlementDate))
        let plan = try ledger.settlementPlan(friend: "amy", selected: selected, payment: 500, date: repaymentDate)
        let id = try ledger.confirmSettlement(plan)
        ledger.tngNotices = [settlementNotice(cents: 500, kind: "transfer")]
        XCTAssertThrowsError(try ledger.linkSettlementPayment(settlementID: id, noticeID: "receipt"))
    }

    func testFriendPaidRefundTracksWhoReceivedCashWithoutChangingSpendingTwice() throws {
        for receivedByMe in [false, true] {
            var ledger = settlementExample()
            ledger.expenses = [ledger.expenses[1]] // RM20 drinks: my original share is RM10.
            try ledger.addRefund(expenseID: "drinks", cents: 400, date: settlementDate, receivedByMe: receivedByMe)
            XCTAssertEqual(ledger.spending(in: settlementDate), 800)
            // If I received the full RM4, I forward the friend's part as well as settling my own cost.
            XCTAssertEqual(ledger.friendBalances[0].payable, receivedByMe ? 1200 : 800)
            let item = ledger.friendDebtItems[0]
            let plan = try ledger.settlementPlan(friend: "amy", selected: [item.id], payment: abs(item.balance), date: settlementDate)
            try ledger.confirmSettlement(plan)
            XCTAssertEqual(ledger.friendBalances[0].payable, 0)
            XCTAssertEqual(ledger.spending(in: settlementDate), 800)
        }
    }

    func testManualIncomingRepaymentSettlesSelectedDebtWithoutOffsetOrIncome() throws {
        var ledger = try settlementExample().validated()
        let original = ledger.expenses
        let lunch = try XCTUnwrap(ledger.friendDebtItems.first { $0.expense.id == "lunch" })
        let plan = try ledger.repaymentPlan(friend: "amy", selected: [lunch.id], payment: 2000, date: settlementDate, direction: .incoming)
        XCTAssertEqual(plan.offset, 0)
        XCTAssertEqual(plan.transfer, 2000)
        let id = try ledger.confirmSettlement(plan)
        XCTAssertEqual(ledger.friendBalances[0].owed, 1000)
        XCTAssertEqual(ledger.friendBalances[0].payable, 2500, "Receiving a repayment must not offset unselected debts I owe")
        XCTAssertEqual(ledger.settlements[0].lines.map { $0.expense.id }, ["lunch"])
        XCTAssertEqual(ledger.expenses, original)
        XCTAssertEqual(ledger.spending(in: settlementDate), 5500)
        XCTAssertEqual(try ledger.ledgerSettlements(in: settlementDate).map(\.id), [id])
        XCTAssertTrue(ledger.tngNotices.isEmpty, "Manual entry must not fabricate income or a bank notification")
        let restored = try LocalStore.decode(LocalStore.encode(ledger))
        XCTAssertEqual(restored.settlements, ledger.settlements)
        XCTAssertEqual(restored.friendBalances[0].owed, 1000)
    }

    func testManualOutgoingPartialRepaymentLeavesOtherDebtsAndSpendingUnchanged() throws {
        var ledger = settlementExample()
        let original = ledger.expenses
        let drinks = try XCTUnwrap(ledger.friendDebtItems.first { $0.expense.id == "drinks" })
        let plan = try ledger.repaymentPlan(friend: "AMY", selected: [drinks.id], payment: 400, date: settlementDate, direction: .outgoing)
        XCTAssertEqual(plan.offset, 0)
        XCTAssertEqual(plan.transfer, -400)
        let id = try ledger.confirmSettlement(plan)
        XCTAssertEqual(ledger.friendDebtItems.first { $0.expense.id == "drinks" }?.balance, -600)
        XCTAssertEqual(ledger.friendDebtItems.first { $0.expense.id == "mine" }?.balance, -1500)
        XCTAssertEqual(ledger.friendBalances[0].owed, 3000)
        XCTAssertEqual(ledger.friendBalances[0].payable, 2100)
        XCTAssertEqual(ledger.expenses, original)
        XCTAssertEqual(ledger.spending(in: settlementDate), 5500)
        XCTAssertEqual(ledger.settlements[0].accountDirection, .outgoing)
        try ledger.undoSettlement(id: id)
        XCTAssertEqual(ledger.friendBalances[0].payable, 2500)
        XCTAssertTrue(try ledger.ledgerSettlements(in: settlementDate).isEmpty)
        XCTAssertEqual(ledger.expenses, original)
    }

    func testManualRepaymentRejectsWrongDirectionMixedDebtsOverpaymentAndInvalidDate() throws {
        let ledger = settlementExample()
        let lunch = try XCTUnwrap(ledger.friendDebtItems.first { $0.expense.id == "lunch" })
        let drinks = try XCTUnwrap(ledger.friendDebtItems.first { $0.expense.id == "drinks" })
        XCTAssertThrowsError(try ledger.repaymentPlan(friend: "amy", selected: [lunch.id], payment: 100, date: settlementDate, direction: .outgoing))
        XCTAssertThrowsError(try ledger.repaymentPlan(friend: "amy", selected: [drinks.id], payment: 100, date: settlementDate, direction: .incoming))
        XCTAssertThrowsError(try ledger.repaymentPlan(friend: "amy", selected: [lunch.id, drinks.id], payment: 100, date: settlementDate, direction: .incoming))
        XCTAssertThrowsError(try ledger.repaymentPlan(friend: "amy", selected: [drinks.id], payment: 1001, date: settlementDate, direction: .outgoing))
        XCTAssertThrowsError(try ledger.repaymentPlan(friend: "amy", selected: [lunch.id], payment: 0, date: settlementDate, direction: .incoming))
        XCTAssertThrowsError(try ledger.repaymentPlan(friend: "amy", selected: [], payment: 100, date: settlementDate, direction: .incoming))
        XCTAssertThrowsError(try ledger.repaymentPlan(friend: "other friend", selected: [lunch.id], payment: 100, date: settlementDate, direction: .incoming))
        XCTAssertThrowsError(try ledger.repaymentPlan(friend: "amy", selected: [lunch.id], payment: 100, date: Date(timeIntervalSince1970: 100), direction: .incoming))
        XCTAssertThrowsError(try ledger.repaymentPlan(friend: "amy", selected: [lunch.id], payment: 100, date: settlementDate, direction: .neutral))
    }

    func testManualRepaymentCannotConfirmSamePreviewOrPaymentIDTwice() throws {
        var ledger = settlementExample()
        let lunch = try XCTUnwrap(ledger.friendDebtItems.first { $0.expense.id == "lunch" })
        let plan = try ledger.repaymentPlan(friend: "amy", selected: [lunch.id], payment: 1000, date: settlementDate, direction: .incoming)
        try ledger.confirmSettlement(plan, id: "manual-repayment")
        XCTAssertThrowsError(try ledger.confirmSettlement(plan))
        let next = try ledger.repaymentPlan(friend: "amy", selected: [lunch.id], payment: 1000, date: settlementDate, direction: .incoming)
        XCTAssertThrowsError(try ledger.confirmSettlement(next, id: "manual-repayment"))
        XCTAssertEqual(ledger.settlements.count, 1)
        XCTAssertEqual(ledger.friendBalances[0].owed, 2000)
    }

    func testLinkedManualRepaymentAppearsOnceInLedgerAndCannotReusePayment() throws {
        var ledger = settlementExample()
        let lunch = try XCTUnwrap(ledger.friendDebtItems.first { $0.expense.id == "lunch" })
        let plan = try ledger.repaymentPlan(friend: "amy", selected: [lunch.id], payment: 500, date: settlementDate, direction: .incoming)
        let id = try ledger.confirmSettlement(plan)
        var rows = LedgerTimelineItem.grouped(expenses: ledger.expenses, transfers: [], settlements: ledger.settlements).flatMap(\.entries)
        XCTAssertEqual(rows.filter { $0.id == "settlement:" + id }.count, 1)
        ledger.tngNotices = [settlementNotice()]
        try ledger.linkSettlementPayment(settlementID: id, noticeID: "receipt")
        XCTAssertTrue(try ledger.ledgerSettlements(in: settlementDate).isEmpty)
        rows = LedgerTimelineItem.grouped(expenses: ledger.expenses, transfers: ledger.ledgerTNGTransfers(in: settlementDate), settlements: ledger.settlements).flatMap(\.entries)
        XCTAssertEqual(rows.count, 4, "Three original purchases plus one payment, with no duplicate manual row")
        XCTAssertFalse(rows.contains { $0.id == "settlement:" + id })
        XCTAssertEqual(rows.filter { $0.id == "tng:receipt" }.count, 1)
        let next = try ledger.repaymentPlan(friend: "amy", selected: [lunch.id], payment: 500, date: settlementDate, direction: .incoming)
        let nextID = try ledger.confirmSettlement(next)
        XCTAssertThrowsError(try ledger.linkSettlementPayment(settlementID: nextID, noticeID: "receipt"))
        try ledger.undoSettlement(id: nextID)
        try ledger.undoSettlement(id: id)
        rows = LedgerTimelineItem.grouped(expenses: ledger.expenses, transfers: ledger.ledgerTNGTransfers(in: settlementDate), settlements: ledger.settlements).flatMap(\.entries)
        XCTAssertEqual(rows.count, 3, "Undo returns the payment to review; only the original purchases remain in the ledger")
        XCTAssertFalse(rows.contains { $0.id == "tng:receipt" })
        XCTAssertEqual(ledger.tngNotices.count, 1)
        XCTAssertEqual(ledger.tngNotices[0].status, "pending")
        XCTAssertTrue(BookkeepingReviewItem.items(in: ledger).contains { $0.id == "notice:receipt" })
        XCTAssertEqual(ledger.friendBalances[0].owed, 3000)
        XCTAssertEqual(ledger.spending(in: settlementDate), 5500)
    }

    func testAccountAmountDirectionUsesCashMovementRegardlessOfManualOrAutomaticSource() throws {
        for source in ["手动", "Apple Pay", "TNG", "Maybank"] {
            var expense = Expense(merchant: "Lunch", cents: 6000, source: source)
            XCTAssertEqual(expense.accountDirection, .outgoing)
            XCTAssertEqual(expense.accountDirection.formattedAmount(expense.cents), "−RM 60.00")
            expense.paidByFriend = "Amy"
            XCTAssertEqual(expense.accountDirection, .neutral)
            XCTAssertEqual(expense.accountDirection.formattedAmount(expense.cents), "RM 60.00")
        }
        for source in ["TNG", "Maybank", "手动"] {
            var notice = settlementNotice()
            notice.sourceBank = source
            XCTAssertEqual(notice.accountDirection, .incoming)
            XCTAssertEqual(tngSignedAmount(notice), "+RM 5.00")
            notice.kind = "transfer"
            XCTAssertEqual(notice.accountDirection, .outgoing)
            XCTAssertEqual(tngSignedAmount(notice), "−RM 5.00")
            notice.kind = "unknown"
            XCTAssertEqual(notice.accountDirection, .neutral)
            XCTAssertEqual(tngSignedAmount(notice), "RM 5.00")
        }
        var ledger = settlementExample()
        ledger.expenses[2].cents = 2000
        _ = try fullSettlement(&ledger, payment: 0)
        XCTAssertEqual(ledger.settlements[0].accountDirection, .neutral)
        XCTAssertEqual(ledger.settlements[0].accountDirection.formattedAmount(0), "RM 0.00")
        let rows = LedgerTimelineItem.grouped(expenses: [], transfers: [], settlements: ledger.settlements).flatMap(\.entries)
        XCTAssertEqual(rows.count, 1, "Offset is auditable in the ledger without pretending there was cash movement")
    }

    func testManualSettlementLedgerFiltersUsePaymentMonthAndOriginalDetails() throws {
        var ledger = settlementExample()
        let lunch = try XCTUnwrap(ledger.friendDebtItems.first { $0.expense.id == "lunch" })
        let date = settlementDate.addingTimeInterval(40 * 86400)
        let plan = try ledger.repaymentPlan(friend: "amy", selected: [lunch.id], payment: 500, date: date, direction: .incoming)
        let id = try ledger.confirmSettlement(plan)
        XCTAssertTrue(try ledger.ledgerSettlements(in: settlementDate).isEmpty)
        XCTAssertEqual(try ledger.ledgerSettlements(in: date, search: "Lunch").map(\.id), [id])
        XCTAssertEqual(try ledger.ledgerSettlements(in: date, search: "aMy", filter: LedgerFilter(category: "餐饮", source: "手动", minimum: "5", maximum: "5")).map(\.id), [id])
        XCTAssertTrue(try ledger.ledgerSettlements(in: date, filter: LedgerFilter(category: "交通")).isEmpty)
        XCTAssertTrue(try ledger.ledgerSettlements(in: date, filter: LedgerFilter(source: "TNG")).isEmpty)
        XCTAssertTrue(try ledger.ledgerSettlements(in: date, filter: LedgerFilter(minimum: "6")).isEmpty)
        XCTAssertThrowsError(try ledger.ledgerSettlements(in: date, filter: LedgerFilter(minimum: "6", maximum: "5")))
    }

    func testMonthKeyPreservesGregorianMonthAcrossTimeZonesAndBoundaries() throws {
        let parser = ISO8601DateFormatter()
        for zoneID in ["UTC", "Asia/Kuala_Lumpur", "America/New_York", "Pacific/Kiritimati"] {
            let zone = try XCTUnwrap(TimeZone(identifier: zoneID))
            let legacy = DateFormatter()
            legacy.locale = Locale(identifier: "en_US_POSIX")
            legacy.dateFormat = "yyyy-MM"
            legacy.timeZone = zone
            for instant in ["2025-12-31T16:00:00Z", "2026-01-01T00:00:00Z",
                            "2026-02-28T23:59:59Z", "2026-03-01T00:00:00Z",
                            "2026-03-08T07:00:00Z", "2026-11-01T06:00:00Z",
                            "2028-02-29T23:59:59Z"] {
                let date = try XCTUnwrap(parser.date(from: instant))
                XCTAssertEqual(monthKey(date, timeZone: zone), legacy.string(from: date), "\(zoneID): \(instant)")
            }
        }
    }

    func testNavigationIndexPreservesDebtsLinkedDetailsAndUndo() throws {
        var ledger = try settlementExample().validated()
        let id = try fullSettlement(&ledger)
        var index = LedgerNavigationIndex(ledger: ledger)
        for expense in ledger.expenses {
            let detail = try XCTUnwrap(index.detail(id: expense.id))
            XCTAssertEqual(detail.entry, expense)
            XCTAssertEqual(detail.settlements, ledger.settlements)
            XCTAssertEqual(detail.payableToPayer, ledger.payableToPayer(expense))
            for share in expense.shares {
                XCTAssertEqual(detail.shareBalances[share.id], ledger.outstanding(expense: expense, share: share))
            }
        }
        XCTAssertNil(index.detail(id: "missing"))
        try ledger.undoSettlement(id: id)
        index = LedgerNavigationIndex(ledger: ledger)
        XCTAssertEqual(index.detail(id: "drinks")?.payableToPayer, 1000)
        XCTAssertEqual(index.detail(id: "mine")?.payableToPayer, 1500)
        XCTAssertEqual(index.detail(id: "lunch")?.shareBalances["amy-lunch"], 3000)
        XCTAssertEqual(index.detail(id: "lunch")?.settlements.first?.active, false)
        ledger.expenses.removeAll { $0.id == "lunch" }
        XCTAssertNil(LedgerNavigationIndex(ledger: ledger).detail(id: "lunch"))
    }

    func testTimelineProjectionsReuseRowsAndPreserveFiltersPaymentsAndEdits() async throws {
        let worker = LedgerProjectionWorker()
        var ledger = try settlementExample().validated()
        _ = try fullSettlement(&ledger)
        ledger.tngNotices = [settlementNotice(id: "unlinked-transfer", cents: 200)]
        let query = LedgerTimelineQuery(revision: 1, month: settlementDate, search: "", filter: LedgerFilter(), provider: "all")
        let first = try await worker.timeline(ledger: ledger, month: settlementDate, query: query)
        XCTAssertEqual(first.personal, 5500)
        XCTAssertEqual(first.expenses, try ledger.filteredEntries(in: settlementDate, search: "", filter: LedgerFilter()))
        XCTAssertEqual(first.transfers, ledger.ledgerTNGTransfers(in: settlementDate))
        XCTAssertEqual(first.settlements, try ledger.ledgerSettlements(in: settlementDate))
        let ids = first.days.flatMap { $0.entries.map(\.id) }
        for _ in 0..<30 {
            let repeated = try await worker.timeline(ledger: ledger, month: settlementDate, query: query)
            XCTAssertEqual(repeated.days.flatMap { $0.entries.map(\.id) }, ids)
        }
        let builds = await worker.timelineBuildCount
        XCTAssertEqual(builds, 1, "Repeated navigation must not refilter, resort or regroup the ledger")
        let filtered = LedgerTimelineQuery(revision: 1, month: settlementDate, search: "Personal", filter: LedgerFilter(category: "购物"), provider: "手动")
        let subset = try await worker.timeline(ledger: ledger, month: settlementDate, query: filtered)
        XCTAssertEqual(subset.expenses.map(\.id), ["mine"])
        XCTAssertTrue(subset.transfers.isEmpty)
        let settlementID = ledger.settlements[0].id
        try ledger.undoSettlement(id: settlementID)
        ledger.expenses[2].cents = 1800
        let updated = LedgerTimelineQuery(revision: 2, month: settlementDate, search: "", filter: LedgerFilter(), provider: "all")
        let fresh = try await worker.timeline(ledger: ledger, month: settlementDate, query: updated)
        XCTAssertEqual(fresh.personal, 5800)
        XCTAssertTrue(fresh.settlements.isEmpty)
        XCTAssertEqual(fresh.expenses.first { $0.id == "mine" }?.cents, 1800)
    }

    @MainActor func testNavigationReadModelsInvalidateAfterChangesButIgnoreFeedback() async throws {
        let model = LedgerModel(previewLedger: try settlementExample().validated())
        let query = LedgerTimelineQuery(revision: model.ledgerRevision, month: settlementDate, search: "", filter: LedgerFilter(), provider: "all")
        let first = try await model.timeline(month: settlementDate, query: query)
        XCTAssertEqual(model.expenseDetail(id: "mine")?.payableToPayer, 1500)
        model.showSaved(message: "Saved")
        XCTAssertEqual(model.ledgerRevision, query.revision)
        let repeated = try await model.timeline(month: settlementDate, query: query)
        XCTAssertEqual(repeated.personal, first.personal)
        model.ledger.expenses[2].cents = 1900
        XCTAssertEqual(model.expenseDetail(id: "mine")?.payableToPayer, 1900)
        do {
            _ = try await model.timeline(month: settlementDate, query: query)
            XCTFail("An old query must not return stale rows after an edit")
        } catch is CancellationError { }
        let freshQuery = LedgerTimelineQuery(revision: model.ledgerRevision, month: settlementDate, search: "", filter: LedgerFilter(), provider: "all")
        let fresh = try await model.timeline(month: settlementDate, query: freshQuery)
        XCTAssertEqual(fresh.personal, 5900)
        model.ledger.expenses.removeAll { $0.id == "mine" }
        XCTAssertNil(model.expenseDetail(id: "mine"))
    }

    func testCancelledProjectionDoesNotPublishOrPopulateCache() async throws {
        let worker = LedgerProjectionWorker()
        let ledger = settlementExample()
        let query = LedgerTimelineQuery(revision: 1, month: settlementDate, search: "", filter: LedgerFilter(), provider: "all")
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await worker.timeline(ledger: ledger, month: settlementDate, query: query)
        }
        do { _ = try await task.value; XCTFail("Cancelled work must not return a projection") }
        catch is CancellationError { }
        let builds = await worker.timelineBuildCount
        XCTAssertEqual(builds, 0)
        do {
            _ = try await worker.timeline(ledger: ledger, month: shiftedMonth(settlementDate, by: 1), query: query)
            XCTFail("A query for a different month must not populate the cache")
        } catch is CancellationError { }
    }

    func testOverviewProjectionCachesAndInvalidatesItemCategoryTotals() async throws {
        let now = Date()
        let entry = Expense(merchant: "TNG purchase", cents: 3500, date: now, category: "其他", items: [
            ExpenseItem(name: "Lunch", cents: 1500, category: "餐饮"),
            ExpenseItem(name: "Supplies", cents: 2000, category: "购物")])
        var ledger = Ledger(expenses: [entry])
        let worker = LedgerProjectionWorker()
        let query = LedgerTimelineQuery(revision: 1, month: now, search: "", filter: LedgerFilter(), provider: "all")
        for _ in 0..<20 {
            let summary = try await worker.overview(ledger: ledger, month: now, query: query)
            XCTAssertEqual(summary.personal, 3500)
            XCTAssertEqual(summary.categoryTotals, ["餐饮": 1500, "购物": 2000])
            XCTAssertEqual(summary.entries.map(\.id), [entry.id])
        }
        let builds = await worker.overviewBuildCount
        XCTAssertEqual(builds, 1)
        ledger.expenses[0].items?[1].category = "账单"
        let changedQuery = LedgerTimelineQuery(revision: 2, month: now, search: "", filter: LedgerFilter(), provider: "all")
        let changed = try await worker.overview(ledger: ledger, month: now, query: changedQuery)
        XCTAssertEqual(changed.categoryTotals, ["餐饮": 1500, "账单": 2000])
        XCTAssertEqual(changed.personal, 3500)
        let changedBuilds = await worker.overviewBuildCount
        XCTAssertEqual(changedBuilds, 2)
    }

    func testPreparedFriendAndInboxIndexMatchesLedgerBeforeAndAfterSettlement() throws {
        var ledger = settlementExample()
        let date = settlementDate
        ledger.tngNotices = [
            TNGNotice(id: "income", body: "RM 3.00 received", title: "Received", date: date,
                      usesReceivedDate: true, kind: "incoming", status: "pending", cents: 300, party: "Employer"),
            TNGNotice(id: "pending", body: "RM 5.00 received", title: "Received", date: date,
                      usesReceivedDate: true, kind: "incoming", status: "pending", cents: 500, party: "Amy")]
        // Incoming notices must contain a sender before any accounting operation.
        // Validate the fixture so this test reaches the index/settlement assertions.
        ledger = try ledger.validated()
        try ledger.resolveTNGIncoming(id: "income", purpose: "income", friend: "", date: date, distinctConfirmed: false)
        func check(_ ledger: Ledger) {
            let index = LedgerNavigationIndex(ledger: ledger)
            XCTAssertEqual(index.debts.map(\.id), ledger.friendDebtItems.map(\.id))
            XCTAssertEqual(index.debts.map(\.balance), ledger.friendDebtItems.map(\.balance))
            XCTAssertEqual(index.friends.map(\.owed), ledger.friendBalances.map(\.owed))
            XCTAssertEqual(index.friends.map(\.payable), ledger.friendBalances.map(\.payable))
            XCTAssertEqual(index.friends.map(\.count), ledger.friendBalances.map(\.count))
            XCTAssertEqual(index.debts(friend: "AMY").map(\.id), ledger.friendDebtItems.filter { friendKey($0.friend) == "amy" }.map(\.id))
            XCTAssertEqual(index.incomingReviewCount, 1)
            XCTAssertEqual(index.confirmedIncome, 300)
            XCTAssertEqual(index.pendingNotices.map(\.id), ["pending"])
            XCTAssertEqual(index.notice(id: "income")?.status, "income")
            XCTAssertNil(index.notice(id: "missing"))
            XCTAssertEqual(index.notices.map(\.id), ["income", "pending"])
        }
        check(ledger)
        let plan = try ledger.settlementPlan(friend: "Amy", selected: Set(ledger.friendDebtItems.map(\.id)), payment: 500, date: date)
        let id = try ledger.confirmSettlement(plan)
        check(ledger)
        try ledger.undoSettlement(id: id)
        check(ledger)
    }

    @MainActor func testRapidRepeatedPaymentActionCommitsOnlyOnceAndClearsBusyState() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = LocalStore(folder: folder), worker = LedgerRefreshWorker(store: store)
        let fixture = settlementExample()
        try store.change { $0 = fixture }
        let model = LedgerModel()
        let expenseID = fixture.expenses[0].id, shareID = fixture.expenses[0].shares[0].id, date = Date()
        var completions = 0
        for _ in 0..<12 {
            model.perform(key: "repayment", using: worker, action: {
                try $0.repay(expenseID: expenseID, shareID: shareID, cents: 500, date: date)
            }, completion: { _ in completions += 1 })
        }
        XCTAssertTrue(model.isWorking("repayment"))
        await model.waitForOperation("repayment")
        XCTAssertFalse(model.isWorking("repayment"))
        XCTAssertEqual(completions, 1)
        XCTAssertEqual(model.ledger.expenses[0].shares[0].repayments.count, 1)
        XCTAssertEqual(model.ledger.expenses[0].shares[0].repaid, 500)
        XCTAssertEqual(model.ledger.expenses.reduce(0) { $0 + $1.personal }, 5500)
        XCTAssertEqual(model.ledger.expenses, try store.read().expenses)
        XCTAssertNil(model.error)
    }

    @MainActor func testOverlappingIndependentOperationsPublishLatestSnapshotAndRejectFailedWrite() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = LocalStore(folder: folder), worker = LedgerRefreshWorker(store: store)
        let fixture = settlementExample()
        try store.change { $0 = fixture }
        let model = LedgerModel()
        model.perform(key: "first", using: worker, action: { $0.expenses[0].note = "Lunch note" })
        model.perform(key: "second", using: worker, action: { $0.expenses[1].note = "Drinks note" })
        await model.waitForOperation("first"); await model.waitForOperation("second")
        XCTAssertEqual(model.ledger.expenses, try store.read().expenses)
        XCTAssertEqual(model.ledger.expenses[0].note, "Lunch note")
        XCTAssertEqual(model.ledger.expenses[1].note, "Drinks note")
        let saved = try LocalStore.encode(store.read())
        model.perform(key: "bad", using: worker, action: { ledger -> Void in
            ledger.expenses.removeAll()
            throw LedgerError.invalid("Rejected operation")
        })
        await model.waitForOperation("bad")
        XCTAssertFalse(model.isWorking("bad"))
        XCTAssertNotNil(model.error)
        XCTAssertEqual(try LocalStore.encode(store.read()), saved)
        XCTAssertEqual(model.ledger.expenses, try store.read().expenses)
    }

    func testCancelledBackgroundMutationDoesNotAlterStoredLedger() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = LocalStore(folder: folder), worker = LedgerRefreshWorker(store: store)
        let fixture = settlementExample()
        try store.change { $0 = fixture }
        let task = Task { () -> Bool in
            withUnsafeCurrentTask { $0?.cancel() }
            do { _ = try await worker.mutate { $0.expenses.removeAll() }; return false }
            catch is CancellationError { return true }
            catch { return false }
        }
        let cancelled = await task.value
        XCTAssertTrue(cancelled)
        XCTAssertEqual(try store.read().expenses, fixture.expenses)
    }

    @MainActor func testCancellationAfterCommitStillPublishesSavedRecord() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = LocalStore(folder: folder), worker = LedgerRefreshWorker(store: store)
        let fixture = settlementExample()
        try store.change { $0 = fixture }
        let model = LedgerModel()
        let task = Task {
            try await model.mutate({ ledger in
                ledger.expenses[0].note = "Committed before cancellation"
                withUnsafeCurrentTask { $0?.cancel() }
            }, using: worker)
        }
        try await task.value
        XCTAssertEqual(model.ledger.expenses, try store.read().expenses)
        XCTAssertEqual(model.expenseDetail(id: fixture.expenses[0].id)?.entry.note, "Committed before cancellation")
    }

    func testBackgroundBackupExportPreviewAndRestorePreserveExistingRecords() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = LocalStore(folder: folder), worker = LedgerRefreshWorker(store: store)
        let fixture = settlementExample()
        try store.change { $0 = fixture }
        let data = try await worker.exportBackup()
        let file = folder.appendingPathComponent("test-export.json")
        try data.write(to: file)
        let preview = try await worker.preview(url: file)
        XCTAssertEqual(preview.ledger.expenses, fixture.expenses)
        try store.change { $0.expenses[0].note = "Changed" }
        try await worker.restore(data: preview.data)
        XCTAssertEqual(try store.read().expenses, fixture.expenses)
        let backups = try await worker.backups()
        XCTAssertFalse(backups.isEmpty)
    }

    func testRepeatedIndexedDetailLookupsWithLargeLedgerPerformance() throws {
        let date = settlementDate
        let ledger = Ledger(expenses: (0..<20_000).map { Expense(id: "entry-\($0)", merchant: "Purchase", cents: 1000, date: date) })
        let index = LedgerNavigationIndex(ledger: ledger)
        measure(metrics: [XCTClockMetric(), XCTCPUMetric(), XCTMemoryMetric()]) {
            for i in 0..<1_000 {
                let detail = index.detail(id: "entry-\(i % 2 == 0 ? 19_999 : 0)")
                XCTAssertEqual(detail?.entry.cents, 1000)
            }
        }
    }

    func testOverviewSnapshotPreservesSplitsRefundsAndLocalMonthBoundaries() throws {
        let zone = try XCTUnwrap(TimeZone(identifier: "Asia/Kuala_Lumpur"))
        let start = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-09-30T16:00:00Z"))
        let end = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-10-31T16:00:00Z"))
        var split = Expense(merchant: "Groceries", cents: 10000, date: start, category: "餐饮",
                            shares: [Share(name: "A", cents: 2500, repayments: [Repayment(cents: 500)], refundCents: 500)],
                            refunds: [RefundRecord(cents: 1500, date: start, personalCents: 1000, shares: [:])],
                            categoryAllocations: [CategoryAllocation(category: "餐饮", cents: 7000), CategoryAllocation(category: "购物", cents: 3000)])
        split.id = "split"
        split.refunds?[0].shares = [split.shares[0].id: 500]
        let later = Expense(merchant: "Dinner", cents: 2000, date: start.addingTimeInterval(3600), category: "餐饮")
        let previous = Expense(merchant: "Previous month", cents: 500, date: start.addingTimeInterval(-1), shares: [Share(name: "B", cents: 200)])
        let next = Expense(merchant: "Next month", cents: 700, date: end)
        var ledger = Ledger(expenses: [previous, split, next, later])
        let received = TNGNotice(body: "Incoming", title: "Bank", date: start, usesReceivedDate: false,
                                 kind: "incoming", status: "income", cents: 1000, party: nil, expenseID: nil)
        var ignored = received; ignored.id = "ignored"; ignored.status = "ignored"
        var duplicate = received; duplicate.id = "duplicate"; duplicate.status = "pending"; duplicate.possibleDuplicate = true
        var nextNotice = received; nextNotice.id = "next"; nextNotice.date = end
        ledger.tngNotices = [received, ignored, duplicate, nextNotice]
        let snapshot = OverviewSnapshot(ledger: ledger, month: start, timeZone: zone)
        XCTAssertEqual(snapshot.entries.map(\.id), [later.id, split.id])
        XCTAssertEqual(snapshot.recent, snapshot.entries)
        XCTAssertEqual(snapshot.personal, 8500)
        XCTAssertEqual(snapshot.paid, 12000)
        XCTAssertEqual(snapshot.refunded, 1500)
        XCTAssertEqual(snapshot.owed, 1700, "Outstanding friends' shares still include other months")
        XCTAssertEqual(snapshot.incoming, 1000)
        for category in ["餐饮", "购物"] {
            XCTAssertEqual(snapshot.categoryTotals[category], [split, later].reduce(0) { $0 + $1.personalAmount(category: category) })
        }
        XCTAssertEqual(snapshot.categoryTotals.values.reduce(0, +), snapshot.personal)
    }

    @MainActor func testOverviewCacheUpdatesAfterEditAndSwitchingMonths() async {
        let now = Date()
        let next = shiftedMonth(now, by: 1)
        let model = LedgerModel(previewLedger: Ledger(expenses: [Expense(merchant: "Lunch", cents: 1000, date: now)]))
        XCTAssertEqual(model.overview(in: now).personal, 1000)
        XCTAssertEqual(model.overview(in: next).personal, 0)
        model.ledger.expenses[0].cents = 1500
        XCTAssertEqual(model.overview(in: now).personal, 1500)
        model.ledger.expenses[0].date = next
        XCTAssertEqual(model.overview(in: now).personal, 0)
        XCTAssertEqual(model.overview(in: next).personal, 1500)
        await model.refresh() // Guide previews must never replace their sample with the real ledger.
        XCTAssertEqual(model.overview(in: next).personal, 1500)
    }

    func testBackgroundExpenseSavePreservesAutomaticLinksAndRejectsStaleEdits() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = LocalStore(folder: folder)
        let worker = LedgerRefreshWorker(store: store)
        try store.change { ledger in
            _ = try ledger.receiveTNG(body: "You have paid RM35.00 for Shop.", date: settlementDate, eventID: "async-items")
            ledger.merchantCategories[friendKey(ledger.expenses[0].merchant)] = "其他"
        }
        let before = try await worker.snapshot(postRecurring: false)
        let original = try XCTUnwrap(before.ledger.expenses.first)
        var edited = original
        edited.items = [ExpenseItem(name: "Lunch", cents: 1500, category: "餐饮"), ExpenseItem(name: "Supplies", cents: 2000, category: "购物")]
        edited.category = "餐饮"
        try await worker.saveExpense(edited, replacing: original, rememberCategory: true)
        let after = try await worker.snapshot(postRecurring: false)
        XCTAssertEqual(after.ledger.expenses, [edited])
        XCTAssertEqual(after.ledger.tngNotices, before.ledger.tngNotices)
        XCTAssertEqual(after.ledger.seenEvents, before.ledger.seenEvents)
        XCTAssertEqual(after.ledger.merchantCategories[friendKey(original.merchant)], "其他", "Item categories must not replace the merchant's default")
        XCTAssertEqual(after.ledger.spending(in: settlementDate), 3500)
        try store.change { $0.expenses[0].note = "Concurrent update" }
        do {
            try await worker.saveExpense(original, replacing: edited, rememberCategory: false)
            XCTFail("A background save must not overwrite a newer edit")
        } catch {
            XCTAssertEqual(try store.read().expenses[0].note, "Concurrent update")
            XCTAssertEqual(try store.read().expenses[0].items, edited.items)
        }
    }

    func testBackgroundExpenseSaveIsAtomicAndRejectsRepeatedIDs() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = LocalStore(folder: folder)
        let worker = LedgerRefreshWorker(store: store)
        var expense = Expense(id: "async-entry", merchant: "Shop", cents: 500, date: settlementDate)
        expense.items = [ExpenseItem(name: "Invalid sum", cents: 400, category: "购物")]
        do { try await worker.saveExpense(expense, replacing: nil, rememberCategory: false); XCTFail("Invalid items must not be committed") }
        catch { XCTAssertTrue(try store.read().expenses.isEmpty) }
        expense.items = [ExpenseItem(name: "Supplies", cents: 500, category: "购物")]
        try await worker.saveExpense(expense, replacing: nil, rememberCategory: false)
        do { try await worker.saveExpense(expense, replacing: nil, rememberCategory: false); XCTFail("Do not save the same entry twice") }
        catch { XCTAssertEqual(try store.read().expenses, [expense]) }
        var invalidEdit = expense; invalidEdit.cents = 600; invalidEdit.category = "购物"
        do { try await worker.saveExpense(invalidEdit, replacing: expense, rememberCategory: true); XCTFail("Invalid edit must not alter the saved purchase") }
        catch { XCTAssertEqual(try store.read().expenses, [expense]); XCTAssertTrue(try store.read().merchantCategories.isEmpty) }
    }

    func testBackgroundSettlementConfirmationRejectsDuplicateAndPreservesSpendingOnUndo() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = LocalStore(folder: folder)
        let worker = LedgerRefreshWorker(store: store)
        try store.change { $0 = settlementExample() }
        let before = try await worker.snapshot(postRecurring: false)
        let plan = try before.ledger.settlementPlan(friend: "amy", selected: Set(before.ledger.friendDebtItems.map(\.id)), payment: 200, date: settlementDate)
        let id = try await worker.confirmSettlement(plan, id: "async-settlement")
        XCTAssertEqual(id, "async-settlement")
        let after = try await worker.snapshot(postRecurring: false)
        XCTAssertEqual(after.ledger.settlements.count, 1)
        XCTAssertEqual(after.ledger.friendBalances[0].owed, 300)
        XCTAssertEqual(after.ledger.friendBalances[0].payable, 0)
        XCTAssertEqual(after.ledger.expenses, before.ledger.expenses)
        XCTAssertEqual(after.ledger.spending(in: settlementDate), 5500)
        do { _ = try await worker.confirmSettlement(plan, id: id); XCTFail("A repeated confirmation must not apply twice") }
        catch { XCTAssertEqual(try store.read().settlements.count, 1) }
        let remaining = Set(after.ledger.friendDebtItems.filter { $0.balance != 0 }.map(\.id))
        let next = try after.ledger.settlementPlan(friend: "amy", selected: remaining, payment: 300, date: settlementDate)
        do { _ = try await worker.confirmSettlement(next, id: id); XCTFail("A new plan must not reuse a committed ID") }
        catch { XCTAssertEqual(try store.read().friendBalances[0].owed, 300) }
        try store.change { try $0.undoSettlement(id: id) }
        let undone = try await worker.snapshot(postRecurring: false)
        XCTAssertEqual(undone.ledger.expenses, before.ledger.expenses)
        XCTAssertEqual(undone.ledger.friendBalances[0].owed, 3000)
        XCTAssertEqual(undone.ledger.friendBalances[0].payable, 2500)
        XCTAssertEqual(undone.ledger.spending(in: settlementDate), 5500)
    }

    func testBackgroundSnapshotsDetectChangesAndPreserveUnreadableLedger() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = LocalStore(folder: folder)
        let worker = LedgerRefreshWorker(store: store)
        try store.change { $0.expenses = [Expense(merchant: "Lunch", cents: 1000)] }
        let first = try await worker.snapshot(postRecurring: false)
        let same = try await worker.snapshot(postRecurring: false)
        XCTAssertEqual(first.signature, same.signature)
        XCTAssertEqual(first.ledger.expenses, same.ledger.expenses)
        try store.change { $0.expenses[0].cents = 1500 }
        let edited = try await worker.snapshot(postRecurring: false)
        XCTAssertNotEqual(first.signature, edited.signature)
        XCTAssertEqual(edited.ledger.expenses[0].cents, 1500)
        let file = folder.appendingPathComponent("ledger.json")
        let corrupt = Data("unreadable ledger".utf8)
        try corrupt.write(to: file)
        do { _ = try await worker.snapshot(postRecurring: true); XCTFail("Must report unreadable data") }
        catch { XCTAssertEqual(try Data(contentsOf: file), corrupt) }
    }

    @MainActor func testOpeningLogoResolvesFromCompiledAssetCatalog() {
        XCTAssertNotNil(UIImage(named: "YueJiLogo"))
    }

    /// iPhone is asked again when it refuses a change of icon, not for ever, and not once the icon has changed.
    @MainActor func testAChangeOfIconIsTriedAgain() async throws {
        struct Busy: Error {}
        var asked: [String?] = []
        try await AppIconChange.wear(.night, waits: [0.01, 0.01, 0.01], worn: { nil }) { name in
            asked.append(name)
            if asked.count < 3 { throw Busy() }
        }
        XCTAssertEqual(asked, ["AppIconNight", "AppIconNight", "AppIconNight"])
        asked = []
        do {
            try await AppIconChange.wear(.moon, waits: [0.01], worn: { "AppIconNight" }) { name in asked.append(name); throw Busy() }
            XCTFail("It was refused every time")
        } catch { XCTAssertTrue(error is Busy) }
        XCTAssertEqual(asked.count, 2)
        XCTAssertNil(asked[0], "The app's own icon has no name")
        // An error, although the icon has changed.
        asked = []
        try await AppIconChange.wear(.hello, waits: [0.01, 0.01], worn: { asked.last ?? nil }) { name in asked.append(name); throw Busy() }
        XCTAssertEqual(asked, ["AppIconHello"])
    }
    /// Every icon that Settings offers has its picture and is declared to iOS. An iPhone leaves the iPad's list out when
    /// it reads this one, so scripts/check_project.py looks at that in the file.
    @MainActor func testEveryAppIconIsBuiltIn() throws {
        let icons = try XCTUnwrap(Bundle.main.object(forInfoDictionaryKey: "CFBundleIcons") as? [String: Any])
        let others = try XCTUnwrap(icons["CFBundleAlternateIcons"] as? [String: Any])
        XCTAssertEqual(Set(others.keys), Set(AppIconChoice.allCases.compactMap(\.iconSet)))
        XCTAssertNotNil(icons["CFBundlePrimaryIcon"])
        for choice in AppIconChoice.allCases {
            XCTAssertNotNil(UIImage(named: choice.picture), choice.rawValue)
            XCTAssertEqual(AppIconChoice.wearing(choice.iconSet), choice)
        }
        XCTAssertEqual(Set(AppIconChoice.allCases.map(\.picture)).count, AppIconChoice.allCases.count)
        XCTAssertEqual(AppIconChoice.wearing("AppIconFromAnotherVersion"), .moon, "An icon this version doesn't have")
    }

    func testLanguageSwitchTranslatesLegacyLabelsWithoutChangingSourceIdentity() {
        let defaults = UserDefaults.standard
        let previous = defaults.object(forKey: "appLanguage")
        defer {
            if let previous { defaults.set(previous, forKey: "appLanguage") }
            else { defaults.removeObject(forKey: "appLanguage") }
        }
        let legacyReason = "与已有账目的金额、商户和时间相近，请核对是否同一笔。"
        let source = notificationProvider(sourceApp: nil, title: "", body: "")
        for code in ["en", "ms"] {
            defaults.set(code, forKey: "appLanguage")
            XCTAssertEqual(sourceLabel(source), "Bank / TNG")
            XCTAssertEqual(source, "银行 / TNG")
            XCTAssertNil(localizedError(legacyReason).range(of: "[\\p{Han}]", options: .regularExpression))
            XCTAssertNil(localizedError("收款不能记为支出。").range(of: "[\\p{Han}]", options: .regularExpression))
            XCTAssertEqual(sourceLabel("Public Bank"), "Public Bank")
            XCTAssertEqual(categoryLabel("自定义分类"), "自定义分类")
            XCTAssertEqual(localizedAppText("用户自己的备注"), "用户自己的备注")
        }
        defaults.set("zh", forKey: "appLanguage")
        XCTAssertEqual(sourceLabel(source), "银行 / TNG")
        XCTAssertEqual(localizedError(legacyReason), legacyReason)
    }

    @MainActor func testSystemNotificationSoundIsInMainBundleAndDecodes() throws {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "YueJiMoonDrop", withExtension: "wav"))
        let player = try AVAudioPlayer(contentsOf: url)
        XCTAssertEqual(player.duration, 1.08, accuracy: 0.002)
        XCTAssertEqual(player.numberOfChannels, 1)
        XCTAssertEqual(LedgerNotifications.automationSoundName, url.lastPathComponent)
    }

    func testRecoveryAfterCommitDoesNotPostAgain() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = LocalStore(folder: folder)
        let inbox = AutomationInbox(folder: folder.appendingPathComponent("AutomationInbox"))
        let delivery = AutomationDelivery(kind: "notification", body: "You have paid RM11.00 to HOW HAN ENG.", title: "DuitNow Payment")
        try inbox.save(delivery)
        _ = try store.change { try $0.applyDelivery(delivery) }
        // Simulate termination after commit but before inbox cleanup, then relaunch.
        let retained = try XCTUnwrap(AutomationInbox(folder: inbox.folder).pending().first)
        _ = try LocalStore(folder: folder).change { try $0.applyDelivery(retained) }
        let ledger = try store.read()
        XCTAssertEqual(ledger.expenses.count, 1)
        XCTAssertEqual(ledger.expenses[0].cents, 1100)
        XCTAssertEqual(ledger.expenses[0].date.timeIntervalSince1970, delivery.receivedAt.timeIntervalSince1970, accuracy: 1)
        XCTAssertTrue(ledger.tngNotices[0].usesReceivedDate)
        XCTAssertTrue(ledger.seenEvents.contains(delivery.marker))
        try inbox.remove(retained)
        XCTAssertTrue(try inbox.pending().isEmpty)
    }

    func testFailedLedgerWriteRetainsInputAndManualRetryRecovers() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent("ledger.json")
        try Data("temporarily unreadable ledger".utf8).write(to: file)
        let store = LocalStore(folder: folder)
        let inbox = AutomationInbox(folder: folder.appendingPathComponent("AutomationInbox"))
        let recovery = AutomationRecovery(store: store, inbox: inbox, sendsNotifications: false)
        let delivery = AutomationDelivery(kind: "notification", body: "You have paid RM11.00 for Cafe.", title: "Payment")
        do { _ = try await recovery.submit(delivery); XCTFail("Expected a storage error") }
        catch {
            // Check the stable recovery error, not text translated for the current UI language.
            guard case LedgerError.invalid(let message) = error else {
                XCTFail("Expected a retained-input recovery error, got: \(error)")
                return
            }
            XCTAssertTrue(message.hasPrefix("交易输入已暂存，等待重试，尚未确认入账："))
        }
        let pending = try XCTUnwrap(inbox.pending().first)
        XCTAssertEqual(pending.id, delivery.id)
        XCTAssertEqual(pending.attempts, 1)
        XCTAssertNotNil(pending.lastError)
        var paused = pending; paused.attempts = 3; paused.lastAttempt = nil
        try inbox.save(paused)
        try LocalStore.encode(Ledger()).write(to: file)
        _ = await recovery.retryPending()
        XCTAssertEqual(try inbox.pending().count, 1)
        XCTAssertTrue(try store.read().expenses.isEmpty)
        let error = await recovery.retryPending(manual: true)
        XCTAssertNil(error)
        XCTAssertTrue(try inbox.pending().isEmpty)
        XCTAssertEqual(try store.read().expenses.count, 1)
    }

    func testDamagedWaitingInputDoesNotHoldUpTheOthers() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = LocalStore(folder: folder)
        let inbox = AutomationInbox(folder: folder.appendingPathComponent("AutomationInbox"))
        let delivery = AutomationDelivery(kind: "notification", body: "You have paid RM11.00 for Cafe.", title: "Payment")
        try inbox.save(delivery)
        let damaged = inbox.folder.appendingPathComponent(UUID().uuidString + ".json")
        try Data("{ cut short".utf8).write(to: damaged)
        XCTAssertEqual(try inbox.pending().map(\.id), [delivery.id])
        XCTAssertEqual(try inbox.unreadableCount(), 1)
        let recovery = AutomationRecovery(store: store, inbox: inbox, sendsNotifications: false)
        let error = await recovery.retryPending()
        XCTAssertNil(error)
        XCTAssertEqual(try store.read().expenses.map(\.cents), [1100])
        XCTAssertTrue(try inbox.pending().isEmpty)
        // The damaged file is kept, never deleted.
        XCTAssertTrue(FileManager.default.fileExists(atPath: damaged.path))
        XCTAssertEqual(try inbox.unreadableCount(), 1)
    }

    func testThreeSourcesUseSameIdempotentIntake() throws {
        var ledger = Ledger(); let now = Date()
        let inputs = [
            AutomationDelivery(kind: "notification", body: "You have paid RM11.00 to HOW HAN ENG.", title: "DuitNow Payment", date: now),
            AutomationDelivery(kind: "notification", body: "Your transfer of RM0.01 to TEST PERSON is SUCCESSFUL.", title: "Transaction Notice", date: now),
            AutomationDelivery(kind: "applePay", date: now, amount: 15, merchant: "Apple Cafe", currency: "MYR")
        ]
        for input in inputs { XCTAssertTrue(try ledger.applyDelivery(input).shouldNotify) }
        for input in inputs { _ = try ledger.applyDelivery(input) }
        XCTAssertEqual(ledger.expenses.count, 2)
        XCTAssertEqual(ledger.tngNotices.count, 2)
        XCTAssertEqual(ledger.spending(in: now), 2600)
        XCTAssertEqual(ledger.tngNotices.last?.status, "transfer")
    }

    func testFailedConversionDoesNotCommitDeliveryMarker() throws {
        var ledger = Ledger()
        let input = AutomationDelivery(kind: "applePay", date: Date(), amount: 10, merchant: "Foreign Cafe", currency: "SGD")
        XCTAssertThrowsError(try ledger.applyDelivery(input))
        XCTAssertFalse(ledger.seenEvents.contains(input.marker))
        XCTAssertTrue(ledger.expenses.isEmpty)
        ledger.rates["SGD"] = RateQuote(value: 3, date: Date(), source: "test")
        _ = try ledger.applyDelivery(input)
        _ = try ledger.applyDelivery(input)
        XCTAssertEqual(ledger.expenses.count, 1)
        XCTAssertEqual(ledger.expenses[0].cents, 3000)
    }

    func testReceiptSavingsLineIsNotTheTotal() {
        let receipt = ScannedReceipt.parse("LOTUS'S\nMILO 1KG 20.00\nBREAD 5.00\nTOTAL 25.00\nTOTAL SAVINGS 3.00")
        XCTAssertEqual(receipt.total, "25.00")
        XCTAssertEqual(receipt.items.map(\.amount), ["20.00", "5.00"])
        let split = ScannedReceipt.parse("LOTUS'S\nMILO 1KG 20.00\nTOTAL 20.00\nTOTAL SAVED\n3.00")
        XCTAssertEqual(split.total, "20.00", "The amount may be on the next line")
    }
    func testBankAmountsWithGroupingCommasMatchTheirTemplates() throws {
        // (title, body with a plain amount, kind, sender or payee, account suffix, reference)
        let samples: [(String, String, String, String, String?, String?)] = [
            ("Maybank2u: Funds Received", "You've just received RM1500.00 in your account ending ***1234. REF: ABC123", "incoming", "", "1234", "ABC123"),
            ("Maybank2u: Card Transaction", "You've just spent RM1500.00 at SHOP with your Maybank Debit Card MasterCard ending 1234. View your receipt now.", "payment", "SHOP", "1234", nil),
            ("Transaction Notice", "HLB: You have received a transfer of RM1500.00 into your bank account ending 1234 @01/12/2026 09:00:00", "incoming", "", "1234", nil),
            ("AmOnline", "AmBank/AmBank Islamic: EMPLOYER transferred MYR 1500.00 to your current/savings account ***1234 on 01/12/26 09:00", "incoming", "EMPLOYER", "1234", nil),
            ("Your money is in!", "You've received RM1500.00 from EMPLOYER on 1/12/2026, 9:00 AM (GMT+8).", "incoming", "EMPLOYER", nil, nil),
            ("Funds Received", "You've received MYR 1500.00 to your account 1234 on 2026-12-01 09:00:00.", "incoming", "", "1234", nil),
            ("You've received money", "EMPLOYER has transferred RM 1500.00 to you.", "incoming", "EMPLOYER", nil, nil)
        ]
        for (title, body, kind, party, suffix, reference) in samples {
            let grouped: String = body.replacingOccurrences(of: "1500.00", with: "1,500.00")
            for text in [body, grouped] {
                let parsed = try XCTUnwrap(parseFinancialNotification(text, title: title), text)
                XCTAssertEqual(parsed.cents, 150_000, text)
                XCTAssertEqual(parsed.kind, kind, text)
                XCTAssertEqual(parsed.party, party, text)
                XCTAssertEqual(parsed.accountSuffix, suffix, text)
                XCTAssertEqual(parsed.reference, reference, text)
            }
            let broken: String = body.replacingOccurrences(of: "1500.00", with: "15,00.00")
            XCTAssertNil(parseBankNotification(broken, title: title), broken)
            XCTAssertNil(parseTNG(broken, title: title), broken)
        }
    }
    func testNotificationVariantsAndUncertainTextAreRetainedSafely() throws {
        XCTAssertEqual(parseTNG("You have paid RM1,234.50 to CAFE", title: "Payment")?.cents, 123450)
        XCTAssertEqual(parseTNG("You have paid RM11.00 for CAFE", title: "DuitNow Payment")?.party, "CAFE")
        XCTAssertNil(parseTNG("You have paid RM1,23.50 to CAFE", title: "Payment"))
        var ledger = Ledger()
        let unknown = AutomationDelivery(kind: "notification", body: "Purchase MYR12.00 at NEW SHOP", title: "HLB Transaction")
        XCTAssertNotNil(try ledger.applyDelivery(unknown).noticeID)
        XCTAssertTrue(ledger.expenses.isEmpty)
        let points = AutomationDelivery(kind: "notification", body: "You've received 11 points from your transaction!", title: "You've just earned 11 points!")
        XCTAssertFalse(try ledger.applyDelivery(points).shouldNotify)
        XCTAssertEqual(ledger.tngNotices.count, 1)
    }

    func testAutoDebitScreenshotRecordsOnceAcrossNotificationLayouts() throws {
        let body = "You have paid RM11.90 for Apple Services."
        let title = "Auto-Debit Payment"
        XCTAssertEqual(parseTNG(body, title: title)?.party, "Apple Services")
        for (input, heading) in [(body, ""), (body, title), (title + "\n" + body, ""), (title + " " + body, "TNG eWallet")] {
            var ledger = Ledger()
            let delivery = AutomationDelivery(kind: "notification", body: input, title: heading,
                                              date: Date(timeIntervalSince1970: 1_700_000_000))
            XCTAssertNotNil(try ledger.applyDelivery(delivery).expenseID)
            _ = try ledger.applyDelivery(delivery)
            XCTAssertEqual(ledger.expenses.count, 1)
            XCTAssertEqual(ledger.expenses.first?.merchant, "Apple Services")
            XCTAssertEqual(ledger.expenses.first?.cents, 1190)
            XCTAssertEqual(ledger.tngNotices.first?.status, "recorded")
            XCTAssertEqual(ledger.automationEvents.first?.outcome, "saved")
        }
        for invalid in ["Your auto-debit payment of RM11.90 is scheduled for tomorrow.",
                        body + " Payment failed.",
                        "You have paid USD11.90 for Apple Services.",
                        "You have paid RM11.90 for Apple Services. Balance RM50.00"] {
            var ledger = Ledger()
            _ = try ledger.processTNGNotification(body: invalid, title: title, date: nil, eventID: nil)
            XCTAssertTrue(ledger.expenses.isEmpty)
        }
    }

    func testScreenshotPaymentTransferAndPoints() throws {
        var ledger = Ledger()
        let payment = try ledger.processTNGNotification(body: "You have paid RM11.00 to HOW HAN ENG.", title: "DuitNow Payment", date: Date(), eventID: nil)
        XCTAssertTrue(payment.accepted)
        XCTAssertNotNil(payment.expenseID)
        XCTAssertEqual(ledger.expenses.first?.cents, 1100)
        XCTAssertEqual(ledger.expenses.first?.merchant, "HOW HAN ENG")
        let transfer = try ledger.processTNGNotification(body: "RM 9.80 has been successfully transferred to TEOH JUN HONG.", title: "Transfer Successful.", date: Date(), eventID: nil)
        XCTAssertTrue(transfer.accepted)
        XCTAssertNil(transfer.expenseID)
        XCTAssertNotNil(transfer.noticeID)
        let points = try ledger.processTNGNotification(body: "You've received 11 points from your transaction! Use them now to redeem great rewards.", title: "You've just earned 11 points!", date: Date(), eventID: nil)
        XCTAssertFalse(points.accepted)
        XCTAssertNil(points.noticeID)
        XCTAssertEqual(ledger.expenses.count, 1)
        XCTAssertEqual(ledger.tngNotices.count, 2)
    }

    func testPointsFilterPreservesMoneyNotifications() throws {
        for title in ["", "You've just earned 11 points!", "TNG eWallet"] {
            let body = "You’ve received 11 points from your transaction!"
            XCTAssertTrue(isNonTransactionNotification(body, title: title))
            XCTAssertFalse(shouldReviewFinancialNotification(body, title: title))
        }
        for body in ["Cashback of RM10.00 credited to your account.",
                     "Payment of RM11.00 successful. You've received 11 points.",
                     "Your purchase of USD10.00 was completed. You received 11 points."] {
            XCTAssertFalse(isNonTransactionNotification(body, title: ""))
            XCTAssertTrue(shouldReviewFinancialNotification(body, title: ""))
        }
    }

    func testCombinedTitleBodyAndCaseVariants() throws {
        let parsed = try XCTUnwrap(parseFinancialNotification("DuitNow Payment\nYou have paid RM11.00 to HOW HAN ENG."))
        XCTAssertEqual(parsed.cents, 1100)
        XCTAssertEqual(parsed.party, "HOW HAN ENG")
        XCTAssertEqual(parseTNG("you have paid RM11.00 to HOW HAN ENG.", title: "DuitNow   Payment")?.kind, "payment")
        XCTAssertNil(parseFinancialNotification("Offer\nYou have paid RM11.00 to HOW HAN ENG."))
        XCTAssertNil(parseFinancialNotification("DuitNow Payment\nPayment failed RM11.00"))
    }

    func testFixedShortcutIDDoesNotHideDifferentTransactions() throws {
        var ledger = Ledger(); let now = Date()
        _ = try ledger.receiveTNG(body: "RM 9.80 has been successfully transferred to TEOH JUN HONG.", title: "Transfer Successful.", date: now, eventID: "TNG")
        _ = try ledger.receiveTNG(body: "You have paid RM11.00 to HOW HAN ENG.", title: "DuitNow Payment", date: now, eventID: "TNG")
        _ = try ledger.receiveTNG(body: "You have paid RM12.00 to HOW HAN ENG.", title: "DuitNow Payment", date: now, eventID: "TNG")
        XCTAssertEqual(ledger.expenses.map(\.cents), [1100, 1200])
        _ = try ledger.receiveTNG(body: "You have paid RM12.00 to HOW HAN ENG.", title: "DuitNow Payment", date: now, eventID: "TNG")
        XCTAssertEqual(ledger.expenses.count, 2)
        XCTAssertEqual(ledger.tngNotices.count, 3)
    }

    func testExcludeReopenReconfirmPreservesNoteWithoutAutomaticSpending() throws {
        var ledger = Ledger(); let now = Date()
        _ = try ledger.receiveTNG(body: "You have paid RM11.00 to HOW HAN ENG.", title: "DuitNow Payment", date: now, eventID: "restore-note")
        let id = try XCTUnwrap(ledger.tngNotices.first?.id)
        try ledger.setNoticeNote(id: id, note: "午餐")
        XCTAssertEqual(ledger.expenses.first?.note, "午餐")
        try ledger.excludeTNG(id: id)
        XCTAssertEqual(ledger.spending(in: now), 0)
        _ = try ledger.receiveTNG(body: "You have paid RM11.00 to HOW HAN ENG.", title: "DuitNow Payment", date: now, eventID: "restore-note")
        XCTAssertTrue(ledger.expenses.isEmpty)
        try ledger.reopenExcludedNotice(id: id)
        XCTAssertEqual(ledger.tngNotices[0].status, "pending")
        XCTAssertNil(ledger.tngNotices[0].expenseID)
        XCTAssertTrue(ledger.expenses.isEmpty)
        try ledger.confirmTNGExpense(id: id, merchant: "HOW HAN ENG", cents: 1100, date: now, category: "餐饮")
        XCTAssertEqual(ledger.spending(in: now), 1100)
        XCTAssertEqual(ledger.expenses.first?.note, "午餐")
        XCTAssertThrowsError(try ledger.confirmTNGExpense(id: id, merchant: "HOW HAN ENG", cents: 1100, date: now, category: "餐饮"))
        let restored = try LocalStore.decode(LocalStore.encode(ledger))
        XCTAssertEqual(restored.tngNotices.first?.note, "午餐")
        XCTAssertEqual(restored.expenses.count, 1)
    }

    func testBankTransferNotesAndExclusionCanBeReopened() throws {
        var ledger = Ledger()
        _ = try ledger.receiveTNG(body: "Your transfer of RM0.01 to TEST PERSON is SUCCESSFUL.", title: "Transaction Notice", date: Date(), eventID: nil)
        let id = try XCTUnwrap(ledger.tngNotices.first?.id)
        try ledger.setNoticeNote(id: id, note: "还朋友的钱")
        XCTAssertTrue(ledger.expenses.isEmpty)
        try ledger.excludeTNG(id: id)
        try ledger.reopenExcludedNotice(id: id)
        XCTAssertEqual(ledger.tngNotices[0].status, "transfer")
        XCTAssertEqual(try LocalStore.decode(LocalStore.encode(ledger)).tngNotices[0].note, "还朋友的钱")
        XCTAssertThrowsError(try ledger.setNoticeNote(id: id, note: String(repeating: "x", count: 2001)))
        XCTAssertEqual(ledger.tngNotices[0].note, "还朋友的钱")
    }

    func testReopeningLinkedExclusionRequiresUndoingResolution() throws {
        var ledger = Ledger()
        _ = try ledger.receiveTNG(body: "You have paid RM11.00 for Cafe.", date: Date(), eventID: nil)
        let id = ledger.tngNotices[0].id
        try ledger.excludeTNG(id: id)
        ledger.tngNotices[0].resolution = "duplicate"
        XCTAssertThrowsError(try ledger.reopenExcludedNotice(id: id))
        XCTAssertEqual(ledger.tngNotices[0].status, "ignored")
    }

    @MainActor func testBundledFeedbackSoundsDecodeWithoutPlaying() throws {
        for name in FeedbackSounds.Cue.allCases.map(\.rawValue) {
            let asset = try XCTUnwrap(NSDataAsset(name: name), name)
            let player = try AVAudioPlayer(data: asset.data)
            XCTAssertGreaterThan(player.duration, 0.15)
            XCTAssertLessThan(player.duration, name == "LaunchChime" ? 1.7 : 1.2)
            XCTAssertEqual(player.numberOfChannels, 1)
        }
    }

    func testUndoRestoresWholeEntriesAndPreservesNewWrites() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = LocalStore(folder: folder)
        let now = Date()
        let shared = Expense(merchant: "Dinner", cents: 6000, date: now.addingTimeInterval(-3600),
                             shares: [Share(name: "Amy", cents: 3000)], receiptSummary: "Dinner receipt")
        try store.change { ledger in
            ledger.expenses = [shared, Expense(merchant: "Coffee", cents: 500)]
            try ledger.repay(expenseID: shared.id, shareID: shared.shares[0].id, cents: 1000, date: now)
            try ledger.addRefund(expenseID: shared.id, cents: 200, date: now)
        }
        let deleted = try store.read().expenses
        for entry in deleted { try store.change { try $0.deleteExpense(entry) } }
        let newEntry = Expense(merchant: "New purchase", cents: 700)
        try store.change { $0.expenses.append(newEntry) }
        try store.change { try $0.restoreDeletedExpenses(deleted) }
        let reopened = try LocalStore(folder: folder).read()
        XCTAssertEqual(Set(reopened.expenses.map(\.id)), Set(deleted.map(\.id) + [newEntry.id]))
        for entry in deleted { XCTAssertEqual(reopened.expenses.first { $0.id == entry.id }, entry) }
        XCTAssertEqual(reopened.friendBalances.first?.owed, deleted[0].shares[0].owed)
    }

    func testUndoConflictIsAtomic() throws {
        let first = Expense(merchant: "First", cents: 1000)
        let second = Expense(merchant: "Second", cents: 2000)
        var ledger = Ledger(expenses: [second])
        XCTAssertThrowsError(try ledger.restoreDeletedExpenses([first, second]))
        XCTAssertEqual(ledger.expenses, [second])
        XCTAssertThrowsError(try ledger.restoreDeletedExpenses([first, first]))
        XCTAssertEqual(ledger.expenses, [second])
        var invalid = first; invalid.category = "missing-category"
        XCTAssertThrowsError(try ledger.restoreDeletedExpenses([invalid]))
        XCTAssertEqual(ledger.expenses, [second])
    }


    func testDeletePersistsAndUpdatesBalancesWithoutTouchingOtherEntries() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = LocalStore(folder: folder)
        let now = Date()
        let shared = Expense(merchant: "Dinner", cents: 6000, date: now.addingTimeInterval(-3600),
                             shares: [Share(name: "Amy", cents: 3000)])
        let keep = Expense(merchant: "Keep", cents: 500)
        try store.change { ledger in
            ledger.expenses = [shared, keep]
            try ledger.repay(expenseID: shared.id, shareID: shared.shares[0].id, cents: 1000, date: now)
            try ledger.addRefund(expenseID: shared.id, cents: 200, date: now)
        }
        let before = try store.read()
        let target = try XCTUnwrap(before.expenses.first)
        XCTAssertFalse(before.friendBalances.isEmpty)
        try store.change { try $0.deleteExpense(target) }
        let reopened = try LocalStore(folder: folder).read()
        XCTAssertEqual(reopened.expenses.map(\.id), [keep.id])
        XCTAssertEqual(reopened.expenses.reduce(0) { $0 + $1.personal }, 500)
        XCTAssertTrue(reopened.friendBalances.isEmpty)
        let snapshots = try store.backups().map { try LocalStore.decode(Data(contentsOf: $0)) }
        XCTAssertTrue(snapshots.contains { $0.expenses == before.expenses })
    }

    func testDeleteRejectsStaleRecordAndPreservesLatestData() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = LocalStore(folder: folder)
        try store.change { $0.expenses = [Expense(merchant: "Cafe", cents: 1000)] }
        let stale = try XCTUnwrap(store.read().expenses.first)
        try store.change { $0.expenses[0].merchant = "Corrected" }
        XCTAssertThrowsError(try store.change { try $0.deleteExpense(stale) })
        let current = try XCTUnwrap(store.read().expenses.first)
        XCTAssertEqual(current.merchant, "Corrected")
        try store.change { try $0.deleteExpense(current) }
        XCTAssertThrowsError(try store.change { try $0.deleteExpense(current) })
        XCTAssertTrue(try store.read().expenses.isEmpty)
    }

    func testDeleteKeepsAutomationDeduplicationAcrossReload() throws {
        var ledger = Ledger()
        let now = Date()
        XCTAssertTrue(try ledger.addPayment(amount: 12.50, merchant: "Cafe", currency: "MYR", date: now, eventID: "delete-regression"))
        let entry = try XCTUnwrap(ledger.expenses.first)
        ledger.postedRecurring.insert("rule:0")
        ledger.tngNotices = [TNGNotice(body: "Paid Cafe", title: "TNG", date: now,
            usesReceivedDate: true, kind: "payment", status: "recorded", cents: 1250,
            party: "Cafe", expenseID: entry.id)]
        try ledger.deleteExpense(entry)
        var restored = try LocalStore.decode(LocalStore.encode(ledger))
        XCTAssertFalse(try restored.addPayment(amount: 12.50, merchant: "Cafe", currency: "MYR", date: now, eventID: "delete-regression"))
        XCTAssertTrue(restored.expenses.isEmpty)
        XCTAssertTrue(restored.postedRecurring.contains("rule:0"))
        XCTAssertEqual(restored.tngNotices.first?.expenseID, entry.id)
        XCTAssertThrowsError(try restored.confirmTNGExpense(id: restored.tngNotices[0].id,
            merchant: "Cafe", cents: 1250, date: now, category: "其他"))
    }

    @MainActor func testGuideUsesValidIsolatedSampleLedger() throws {
        let sample = try GuideSample.ledger().validated()
        let preview = LedgerModel(previewLedger: sample)
        preview.reload()
        preview.change { $0.expenses.removeAll() }
        XCTAssertTrue(preview.isPreview)
        XCTAssertEqual(preview.ledger.expenses, sample.expenses)
        XCTAssertEqual(preview.ledger.tngNotices, sample.tngNotices)
    }
    func testSavingsPlanRoundingAndCompletion() {
        XCTAssertEqual(SavingsPlanMath.monthly(remaining: 10000, installments: 3), 3334)
        XCTAssertEqual(SavingsPlanMath.months(remaining: 10000, contribution: 3334), 3)
        XCTAssertEqual(SavingsPlanMath.monthly(remaining: 0, installments: 6), 0)
        XCTAssertEqual(SavingsPlanMath.months(remaining: 10000, contribution: 0), 0)
    }
    func testSavingsPlanCalendarEdges() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 1, day: 31)))
        let next = try XCTUnwrap(calendar.date(byAdding: .month, value: 1, to: now))
        XCTAssertEqual(SavingsPlanMath.installments(until: next, from: now, calendar: calendar), 1)
        XCTAssertEqual(SavingsPlanMath.installments(until: now, from: now, calendar: calendar), 0)
        let soon = try XCTUnwrap(calendar.date(byAdding: .day, value: 2, to: now))
        XCTAssertEqual(SavingsPlanMath.installments(until: soon, from: now, calendar: calendar), 1)
    }
    func testSavingsOldBackupAndPlanRoundTrip() throws {
        let old = Data(#"{"id":"old","name":"Laptop","target":300000,"entries":[]}"#.utf8)
        var goal = try JSONDecoder().decode(SavingsGoal.self, from: old)
        XCTAssertNil(goal.deadline); XCTAssertNil(goal.monthlyContribution)
        goal.deadline = Date(timeIntervalSince1970: 1_900_000_000)
        goal.monthlyContribution = 50000
        try goal.validate()
        let restored = try JSONDecoder().decode(SavingsGoal.self, from: JSONEncoder().encode(goal))
        XCTAssertEqual(restored, goal)
        XCTAssertTrue(restored.entries.isEmpty)
        goal.monthlyContribution = -1
        XCTAssertThrowsError(try goal.validate())
        goal.monthlyContribution = 1; goal.deadline = Date(timeIntervalSince1970: .infinity)
        XCTAssertThrowsError(try goal.validate())
    }
    func testMoney() throws {
        XCTAssertEqual(try toCents("18.50"), 1850)
        XCTAssertThrowsError(try toCents("1.234"))
        XCTAssertThrowsError(try toCents("-5"))
        XCTAssertEqual(equalShares(total: 1000, count: 2, includeMe: true), [334, 333])
        XCTAssertEqual(equalShares(total: 1000, count: 2, includeMe: false).reduce(0, +), 1000)
    }
    func testAutomaticPaymentDeduplicatesEvenAfterDeletion() throws {
        var ledger = Ledger()
        let date = Date()
        XCTAssertTrue(try ledger.addPayment(amount: 12.50, merchant: "Coffee", currency: "MYR", date: date, eventID: "bank-one"))
        XCTAssertFalse(try ledger.addPayment(amount: 12.50, merchant: "Coffee", currency: "MYR", date: date, eventID: "bank-one"))
        let deletion = try ledger.deleteLedgerExpense(XCTUnwrap(ledger.expenses.first))
        XCTAssertTrue(ledger.expenses.isEmpty)
        XCTAssertFalse(try ledger.addPayment(amount: 12.50, merchant: "Coffee", currency: "MYR", date: date, eventID: "bank-one"))
        try ledger.restoreDeletedRecords([deletion])
        XCTAssertEqual(ledger.expenses.count, 1)
        XCTAssertFalse(try ledger.addPayment(amount: 12.50, merchant: "Coffee", currency: "MYR", date: date, eventID: "bank-one"))
        XCTAssertThrowsError(try ledger.addPayment(amount: 12, merchant: "Shop", currency: "USD", date: date, eventID: nil))
        XCTAssertThrowsError(try ledger.addPayment(amount: -.infinity, merchant: "Shop", currency: "MYR", date: date, eventID: nil))
    }
    func testPartialRepaymentDoesNotChangePersonalSpending() throws {
        let now = Date()
        let friend = Share(name: "Amy", cents: 4000)
        let expense = Expense(merchant: "Dinner", cents: 6000, date: now.addingTimeInterval(-3600), shares: [friend])
        var ledger = Ledger(expenses: [expense])
        try ledger.repay(expenseID: expense.id, shareID: friend.id, cents: 1500, date: now)
        XCTAssertEqual(ledger.expenses[0].personal, 2000)
        XCTAssertEqual(ledger.expenses[0].shares[0].owed, 2500)
        XCTAssertThrowsError(try ledger.repay(expenseID: expense.id, shareID: friend.id, cents: 3000, date: now))
        _ = try ledger.validated()
    }
    func testBackupRestoreAndCorruptFileProtection() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = LocalStore(folder: folder)
        XCTAssertTrue(try store.read().expenses.isEmpty)
        try store.change { $0.expenses.append(Expense(merchant: "Food", cents: 2500)) }
        XCTAssertEqual(try store.read().expenses.count, 1)
        let saved = try LocalStore.encode(store.read())
        try store.change { $0.expenses.append(Expense(merchant: "Fuel", cents: 5000)) }
        XCTAssertEqual(try store.backups().count, 2)
        try store.restore(saved)
        XCTAssertEqual(try store.read().expenses.count, 1)
        let file = folder.appendingPathComponent("ledger.json")
        try Data("corrupt".utf8).write(to: file)
        XCTAssertThrowsError(try store.change { $0.expenses = [] })
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "corrupt")
    }
    func testBackupRejectsOversplit() {
        let ledger = Ledger(expenses: [Expense(merchant: "Fuel", cents: 100, shares: [Share(name: "Amy", cents: 101)])])
        XCTAssertThrowsError(try ledger.validated())
    }
}

final class FeatureTests: XCTestCase {
    private func date(_ y: Int, _ m: Int, _ d: Int) -> Date {
        var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(secondsFromGMT: 0)!
        return c.date(from: DateComponents(year: y, month: m, day: d))!
    }
    func testMonthEndReturnsTo31AndLeapYear() throws {
        var r = RecurringExpense(name: "Rent", minor: 10000, start: date(2024, 1, 31)); r.timeZoneID = "GMT"
        XCTAssertEqual(r.occurrence(1), date(2024, 2, 29))
        XCTAssertEqual(r.occurrence(2), date(2024, 3, 31))
        r.start = date(2024, 2, 29); r.cycle = .yearly
        XCTAssertEqual(r.occurrence(1), date(2025, 2, 28))
        XCTAssertEqual(r.occurrence(4), date(2028, 2, 29))
    }
    func testRecurringIdempotenceAfterDeletionAndPause() throws {
        var r = RecurringExpense(name: "Rent", minor: 10000, start: date(2026, 1, 31)); r.timeZoneID = "GMT"; r.autoPost = true
        var ledger = Ledger(recurring: [r])
        try ledger.postDue(now: date(2026, 3, 31))
        XCTAssertEqual(ledger.expenses.count, 3)
        try ledger.postDue(now: date(2026, 3, 31)); XCTAssertEqual(ledger.expenses.count, 3)
        ledger.expenses.removeAll(); try ledger.postDue(now: date(2026, 3, 31)); XCTAssertTrue(ledger.expenses.isEmpty)
        ledger.recurring[0].active = false
        try ledger.postDue(now: date(2026, 5, 31)); XCTAssertTrue(ledger.expenses.isEmpty)
        ledger.resumeRule(r.id, now: date(2026, 6, 15))
        XCTAssertEqual(ledger.recurring[0].nextDate, date(2026, 6, 30))
        try ledger.postDue(now: date(2026, 6, 30)); XCTAssertEqual(ledger.expenses.count, 1)
    }
    func testWeeklyManualAndMissingFX() throws {
        var weekly = RecurringExpense(name: "Lunch", minor: 1000, start: date(2026, 1, 1), cycle: .weekly); weekly.timeZoneID = "GMT"
        var foreign = RecurringExpense(name: "Cloud", minor: 500, currency: "USD", start: date(2026, 1, 1)); foreign.autoPost = true; foreign.timeZoneID = "GMT"
        var ledger = Ledger(recurring: [weekly, foreign])
        try ledger.postDue(now: date(2026, 1, 15)); XCTAssertTrue(ledger.expenses.isEmpty)
        try ledger.postDue(now: date(2026, 1, 15), only: weekly.id, force: true); XCTAssertEqual(ledger.expenses.count, 3)
        ledger.rates["USD"] = RateQuote(value: 4, date: date(2026, 1, 15), source: "test")
        try ledger.postDue(now: date(2026, 1, 15)); XCTAssertEqual(ledger.expenses.last?.cents, 2000)
    }
    func testCurrencyPrecisionRateDirectionAndSnapshot() throws {
        let q = RateQuote(value: Decimal(string: "4.1234")!, date: Date(), source: "test")
        let fx = ForeignAmount(currency: "USD", minor: 1234, quote: q)
        XCTAssertEqual(try fx.myrCents(), 5088)
        XCTAssertThrowsError(try Currency.parse("100.50", code: "JPY"))
        XCTAssertEqual(try Currency.parse("100", code: "JPY"), 100)
        XCTAssertThrowsError(try parseRate("4abc")); XCTAssertThrowsError(try parseRate("0"))
        var ledger = Ledger(rates: ["USD": q])
        XCTAssertTrue(try ledger.addPayment(amount: 12.34, merchant: "Shop", currency: "USD", date: Date(), eventID: "fx001"))
        ledger.rates["USD"] = RateQuote(value: 5, date: Date(), source: "test")
        XCTAssertEqual(ledger.expenses[0].cents, 5088)
        XCTAssertEqual(ledger.expenses[0].foreign?.quote.value, q.value)
        _ = try ledger.validated()
    }
    func testV1MigrationAndV2RoundTrip() throws {
        let old = Data(#"{"version":1,"expenses":[],"budgets":{"2026-09":10000},"seenEvents":["old"]}"#.utf8)
        var ledger = try LocalStore.decode(old)
        XCTAssertEqual(ledger.version, 6); XCTAssertTrue(ledger.recurring.isEmpty); XCTAssertEqual(ledger.budgets["2026-09"], 10000)
        ledger.recurring = [RecurringExpense(name: "Phone", minor: 3000, start: Date())]
        ledger.rates["SGD"] = RateQuote(value: Decimal(string: "3.2")!, date: date(2026, 1, 1), source: "Manual")
        let restored = try LocalStore.decode(LocalStore.encode(ledger))
        XCTAssertEqual(restored.recurring[0].name, "Phone"); XCTAssertEqual(restored.rates["SGD"], ledger.rates["SGD"])
        XCTAssertTrue(restored.seenEvents.contains("old"))
    }
    func testWalletWithoutRateDoesNotConsumeDedupKey() throws {
        var ledger = Ledger()
        XCTAssertThrowsError(try ledger.addPayment(amount: 10, merchant: "Shop", currency: "SGD", date: Date(), eventID: "pending"))
        XCTAssertTrue(ledger.seenEvents.isEmpty)
        ledger.rates["SGD"] = RateQuote(value: 3, date: Date(), source: "test")
        XCTAssertTrue(try ledger.addPayment(amount: 10, merchant: "Shop", currency: "SGD", date: Date(), eventID: "pending"))
        XCTAssertEqual(ledger.expenses[0].cents, 3000)
    }
}

final class MonthSelectionTests: XCTestCase {
    /// An app kept open into January shows January, and a new entry is dated in it.
    func testThisMonthFollowsTheCalendarAndAnotherMonthStays() throws {
        var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(secondsFromGMT: 0)!
        let december = c.date(from: DateComponents(year: 2026, month: 12, day: 31, hour: 22))!
        let january = c.date(from: DateComponents(year: 2027, month: 1, day: 1, hour: 9))!
        let current: Double = ShownMonth.stored(december, now: december, calendar: c)
        XCTAssertEqual(current, ShownMonth.followsCalendar)
        XCTAssertEqual(ShownMonth.date(current, now: january), january)
        XCTAssertEqual(dateForNewExpense(in: ShownMonth.date(current, now: january), now: january, calendar: c), january)
        let november = shiftedMonth(december, by: -1, calendar: c)
        let picked: Double = ShownMonth.stored(november, now: december, calendar: c)
        XCTAssertEqual(ShownMonth.date(picked, now: january), november)
        // A month picked ahead of time follows the calendar once it arrives.
        let ahead: Double = ShownMonth.stored(january, now: december, calendar: c)
        XCTAssertNotEqual(ahead, ShownMonth.followsCalendar)
        XCTAssertEqual(ShownMonth.stored(ShownMonth.date(ahead), now: january, calendar: c), ShownMonth.followsCalendar)
    }
    func testBackdatedEntryStaysInViewedMonthAndClampsDay() throws {
        var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(secondsFromGMT: 0)!
        let today = c.date(from: DateComponents(year: 2026, month: 3, day: 31, hour: 14, minute: 30))!
        let feb = shiftedMonth(today, by: -1, calendar: c)
        let result = dateForNewExpense(in: feb, now: today, calendar: c)
        XCTAssertEqual(c.component(.month, from: result), 2)
        XCTAssertEqual(c.component(.day, from: result), 28)
        XCTAssertEqual(c.component(.hour, from: result), 14)
        XCTAssertEqual(dateForNewExpense(in: today, now: today, calendar: c), today)
        let march = shiftedMonth(feb, by: 1, calendar: c)
        XCTAssertEqual(c.component(.month, from: march), 3)
        XCTAssertEqual(c.component(.day, from: march), 1)
        let jan = c.date(from: DateComponents(year: 2026, month: 1, day: 31))!
        XCTAssertEqual(c.component(.year, from: shiftedMonth(jan, by: -1, calendar: c)), 2025)
    }
}

final class AccountingToolsTests: XCTestCase {
    func testPartialAndFullRefundAllocateWithoutDoubleCounting() throws {
        let e = Expense(merchant: "Dinner", cents: 6000, date: Date().addingTimeInterval(-3600), shares: [Share(name: "Amy", cents: 4000)])
        var ledger = Ledger(expenses: [e])
        try ledger.addRefund(expenseID: e.id, cents: 1500, date: Date())
        XCTAssertEqual(ledger.expenses[0].personal, 1500)
        XCTAssertEqual(ledger.expenses[0].shares[0].owed, 3000)
        try ledger.addRefund(expenseID: e.id, cents: 4500, date: Date())
        XCTAssertEqual(ledger.expenses[0].personal, 0)
        XCTAssertEqual(ledger.expenses[0].shares[0].owed, 0)
        XCTAssertThrowsError(try ledger.addRefund(expenseID: e.id, cents: 1, date: Date()))
        _ = try ledger.validated()
        let decoded = try LocalStore.decode(LocalStore.encode(ledger))
        XCTAssertEqual(decoded.expenses[0].refunded, 6000)
    }
    func testRefundOfSettledShareCreatesPayableAndCanBeReturned() throws {
        let friend = Share(name: "Amy", cents: 1000)
        let e = Expense(merchant: "Food", cents: 2000, date: Date().addingTimeInterval(-86400), shares: [friend])
        var ledger = Ledger(expenses: [e])
        try ledger.repay(expenseID: e.id, shareID: friend.id, cents: 1000, date: Date().addingTimeInterval(-100))
        try ledger.addRefund(expenseID: e.id, cents: 2000, date: Date().addingTimeInterval(-10))
        XCTAssertEqual(ledger.expenses[0].shares[0].owed, -1000)
        XCTAssertEqual(ledger.friendBalances[0].payable, 1000)
        try ledger.returnToFriend(expenseID: e.id, shareID: friend.id, cents: 600, date: Date())
        XCTAssertEqual(ledger.expenses[0].shares[0].owed, -400)
        _ = try ledger.validated()
        XCTAssertThrowsError(try ledger.returnToFriend(expenseID: e.id, shareID: friend.id, cents: 401, date: Date()))
        let id = ledger.expenses[0].refunds![0].id
        XCTAssertThrowsError(try ledger.removeRefund(expenseID: e.id, refundID: id))
        XCTAssertEqual(ledger.expenses[0].refunded, 2000) // failed undo must be atomic
    }
    func testRefundPenniesAndLargeAmounts() throws {
        XCTAssertEqual(try allocateRefund(1, capacities: [0, 1, 1]).reduce(0, +), 1)
        XCTAssertEqual(try allocateRefund(3, capacities: [1, 1, 1]), [1, 1, 1])
        let allocation = try allocateRefund(10_000_000_000, capacities: [5_000_000_000, 5_000_000_000])
        XCTAssertEqual(allocation, [5_000_000_000, 5_000_000_000])
    }
    func testBatchRepaymentUsesOldestAndRejectsOverpaymentAtomically() throws {
        let old = Expense(merchant: "Old", cents: 1000, date: Date().addingTimeInterval(-86400), shares: [Share(name: " AMY ", cents: 700)])
        let new = Expense(merchant: "New", cents: 1000, date: Date().addingTimeInterval(-3600), shares: [Share(name: "amy", cents: 800)])
        var ledger = Ledger(expenses: [new, old])
        XCTAssertEqual(ledger.friendBalances.count, 1)
        try ledger.batchRepay(friend: "amy", cents: 1000, date: Date())
        XCTAssertEqual(ledger.expenses[1].shares[0].owed, 0)
        XCTAssertEqual(ledger.expenses[0].shares[0].owed, 500)
        XCTAssertEqual(ledger.expenses[0].shares[0].repayments[0].batchID, ledger.expenses[1].shares[0].repayments[0].batchID)
        XCTAssertThrowsError(try ledger.batchRepay(friend: "amy", cents: 501, date: Date()))
        XCTAssertEqual(ledger.friendBalances[0].owed, 500)
    }
    func testDuplicateReviewDoesNotMergeAndCanDismiss() throws {
        let first = Expense(merchant: "Coffee", cents: 1000, date: Date(), source: "Apple Pay")
        let second = Expense(merchant: "Coffee", cents: 1000, date: Date(), source: "手动")
        var ledger = Ledger(expenses: [first, second])
        let pairs = ledger.duplicatePairs()
        XCTAssertEqual(pairs.count, 1); XCTAssertEqual(ledger.expenses.count, 2)
        ledger.dismissedDuplicates.insert(pairs[0].id)
        XCTAssertTrue(ledger.duplicatePairs().isEmpty)
        let restored = try LocalStore.decode(LocalStore.encode(ledger))
        XCTAssertTrue(restored.duplicatePairs().isEmpty)
    }
    func testFuelEstimateDoesNotTouchLedger() throws {
        let estimate = FuelEstimate(distance: 100, litresPer100km: 8, pricePerLitre: Decimal(string: "2.05")!, parking: 500, toll: 300)
        XCTAssertEqual(try estimate.total(), 2440)
        XCTAssertEqual(equalShares(total: try estimate.total(), count: 2, includeMe: true).reduce(0, +), 1627)
        XCTAssertThrowsError(try FuelEstimate(distance: -1, litresPer100km: 8, pricePerLitre: 2, parking: 0, toll: 0).total())
    }
    func testPreviewExcludesPausedAndPostedAndReportsMissingFX() throws {
        var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone.current
        let start = c.date(from: DateComponents(year: 2027, month: 1, day: 15))!
        let now = c.date(from: DateComponents(year: 2027, month: 1, day: 1))!
        let myr = RecurringExpense(name: "Rent", minor: 10000, start: start)
        var paused = RecurringExpense(name: "Paused", minor: 500, start: start); paused.active = false
        let usd = RecurringExpense(name: "Cloud", minor: 500, currency: "USD", start: start)
        var ledger = Ledger(recurring: [myr, paused, usd])
        let plans = ledger.upcoming(in: start, now: now)
        XCTAssertEqual(plans.count, 2); XCTAssertEqual(plans.compactMap(\.myr).reduce(0, +), 10000)
        ledger.postedRecurring.insert("\(myr.id):0")
        XCTAssertEqual(ledger.upcoming(in: start, now: now).count, 1)
        XCTAssertTrue(ledger.expenses.isEmpty)
    }
    func testAutomationLogsAreBoundedAndSurviveBackup() throws {
        var ledger = Ledger()
        for _ in 0..<110 { ledger.logAutomation(source: "Apple Pay", outcome: "saved") }
        XCTAssertEqual(ledger.automationEvents.count, 100)
        let restored = try LocalStore.decode(LocalStore.encode(ledger))
        XCTAssertEqual(restored.automationEvents.count, 100)
        let old = Data(#"{"version":2,"expenses":[],"budgets":{},"seenEvents":[],"rates":{},"recurring":[],"postedRecurring":[]}"#.utf8)
        XCTAssertTrue(try LocalStore.decode(old).automationEvents.isEmpty)
    }
}

final class FriendSpendingTests: XCTestCase {
    func testCategoryOverviewUsesSharesAndRefundsNotFullPayment() throws {
        let date = Date().addingTimeInterval(-3600)
        let a = Share(name: "Amy", cents: 3000)
        let b = Share(name: " AMY ", cents: 1000)
        let meal = Expense(merchant: "Dinner", cents: 6000, date: date, category: "餐饮", shares: [a])
        let fuel = Expense(merchant: "Trip", cents: 2000, date: date, category: "交通", shares: [b])
        var ledger = Ledger(expenses: [meal, fuel])
        try ledger.addRefund(expenseID: meal.id, cents: 2000, date: Date())
        let before = ledger.friendSpending(friend: "amy")
        XCTAssertEqual(before.net, 3000)
        XCTAssertEqual(before.categories["餐饮"], 2000)
        XCTAssertEqual(before.categories["交通"], 1000)
        XCTAssertEqual(before.refunds, 1000)
        try ledger.batchRepay(friend: "amy", cents: 500, date: Date())
        XCTAssertEqual(ledger.friendSpending(friend: "amy").net, before.net)
        XCTAssertEqual(ledger.friendSpending(friend: "amy").owed, 2500)
        XCTAssertEqual(ledger.friendSpending(friend: "other").net, 0)
        let otherMonth = shiftedMonth(date, by: -2)
        XCTAssertEqual(ledger.friendSpending(friend: "amy", month: otherMonth).net, 0)
    }
}

final class ConvenienceFeatureTests: XCTestCase {
    func testMerchantRuleRoundTripAndAutomaticCategory() throws {
        var ledger = Ledger()
        ledger.merchantCategories[friendKey("  ZUS   Coffee ")] = "娱乐"
        ledger = try LocalStore.decode(LocalStore.encode(ledger))
        XCTAssertTrue(try ledger.addPayment(amount: 12, merchant: "zus coffee", currency: "MYR", date: Date(), eventID: "rule-1"))
        XCTAssertEqual(ledger.expenses.last?.category, "娱乐")
        ledger.merchantCategories.removeAll()
        XCTAssertTrue(try ledger.addPayment(amount: 12, merchant: "zus coffee", currency: "MYR", date: Date(), eventID: "rule-2"))
        XCTAssertEqual(ledger.expenses.last?.category, "餐饮")
        XCTAssertEqual(ledger.expenses.first?.category, "娱乐")
    }
    func testOlderBackupHasNoRulesOrInventedBackupDate() throws {
        let data = try LocalStore.encode(Ledger())
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object.removeValue(forKey: "merchantCategories"); object.removeValue(forKey: "backupCreatedAt")
        let ledger = try LocalStore.decode(JSONSerialization.data(withJSONObject: object))
        XCTAssertTrue(ledger.merchantCategories.isEmpty)
        XCTAssertNil(ledger.backupCreatedAt)
        XCTAssertNotNil(try LocalStore.decode(LocalStore.exportData(ledger)).backupCreatedAt)
    }
    func testDeletingAccountIsAtomicAndPreservesLinkedEntries() throws {
        let date = Date().addingTimeInterval(-86400)
        let account = BankAccount(name: "Wallet", openingCents: 2000, openingDate: date)
        var ledger = Ledger()
        ledger.bankAccounts = [account]
        var unused = ledger
        try unused.deleteBankAccount(id: account.id)
        XCTAssertTrue(unused.bankAccounts.isEmpty)
        ledger.expenses = [Expense(bankAccountID: account.id, merchant: "Purchase", cents: 100, date: date)]
        let before = try LocalStore.encode(ledger)
        XCTAssertThrowsError(try ledger.deleteBankAccount(id: account.id))
        XCTAssertEqual(try LocalStore.encode(ledger), before)
        ledger.expenses = []
        _ = try ledger.addManualReceipt(id: "manual", sender: "Person", cents: 300, date: date, accountID: account.id)
        XCTAssertThrowsError(try ledger.deleteBankAccount(id: account.id))
        XCTAssertEqual(ledger.bankAccounts.count, 1)
        XCTAssertNoThrow(try ledger.validated())
    }

    func testManualRepaymentUsesSameRefundAllocationAsNotification() throws {
        let date = Date().addingTimeInterval(-86400)
        let account = BankAccount(name: "Wallet", openingCents: 0, openingDate: date.addingTimeInterval(-86400))
        var ledger = Ledger(expenses: [
            Expense(id: "meal", merchant: "Meal", cents: 1800, date: date, shares: [Share(name: "Colleague", cents: 900)]),
            Expense(id: "other", merchant: "Another purchase", cents: 1200, date: date, shares: [Share(name: "Colleague", cents: 600)])])
        ledger.bankAccounts = [account]
        try ledger.addRefund(expenseID: "meal", cents: 1800, date: date)
        _ = try ledger.addManualReceipt(id: "manual", sender: "Colleague", cents: 1500, date: date, accountID: account.id)
        try ledger.resolveTNGIncoming(id: "manual", purpose: "repayment", friend: "Colleague", date: date, selectedExpenseIDs: ["meal", "other"])
        XCTAssertEqual(ledger.bankBalance(account), 1500)
        XCTAssertEqual(ledger.friendRefundItems(friend: "Colleague").first?.balance, -900)
        XCTAssertEqual(ledger.friendDebtItems.first { $0.expense.id == "other" }?.balance, 0)
        XCTAssertThrowsError(try ledger.resolveTNGIncoming(id: "manual", purpose: "repayment", friend: "Colleague", date: date, selectedExpenseIDs: ["meal", "other"]))
        XCTAssertNoThrow(try LocalStore.decode(LocalStore.encode(ledger)))
    }

    func testSharedStatementIncludesFriendPaidPurchaseAndOnlyRemainingBalance() throws {
        let date = Date().addingTimeInterval(-86400)
        var ledger = Ledger(expenses: [Expense(merchant: "Paid by colleague", cents: 2400, date: date,
                                               shares: [Share(name: "Colleague", cents: 1400)], paidByFriend: "Colleague")])
        let statement = ledger.friendStatement(key: "colleague", month: nil)
        XCTAssertTrue(statement.contains("Paid by colleague"))
        XCTAssertTrue(statement.contains(money(1000)))
        XCTAssertFalse(statement.contains(money(2400)))
        ledger.expenses = [Expense(merchant: "Refunded order", cents: 2000, date: date,
                                  shares: [Share(name: "Colleague", cents: 1000, repayments: [Repayment(cents: 1000, date: date)])])]
        try ledger.addRefund(expenseID: ledger.expenses[0].id, cents: 2000, date: date)
        let refunded = ledger.friendStatement(key: "colleague", month: nil)
        XCTAssertTrue(refunded.contains("Refunded order"))
        XCTAssertTrue(refunded.contains(money(1000)))
        XCTAssertFalse(refunded.contains(money(2000)))
    }

    func testStatementOnlySharesSelectedFriendAndSpendingMonth() throws {
        let now = Date()
        var ledger = Ledger()
        ledger.expenses = [
            Expense(merchant: "VISIBLE-MERCHANT", cents: 2000, date: now, shares: [Share(name: "James", cents: 1000, repayments: [Repayment(cents: 400)]), Share(name: "PRIVATE-FRIEND", cents: 500)]),
            Expense(merchant: "OTHER-MONTH", cents: 1000, date: shiftedMonth(now, by: -1), shares: [Share(name: "James", cents: 500)])
        ]
        let text = ledger.friendStatement(key: friendKey("James"), month: now)
        XCTAssertTrue(text.contains("VISIBLE-MERCHANT"))
        XCTAssertTrue(text.contains(money(600)))
        XCTAssertFalse(text.contains("PRIVATE-FRIEND"))
        XCTAssertFalse(text.contains("OTHER-MONTH"))
    }
    func testRecoveryCopySurvivesSnapshotRotationAndInvalidRestore() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = LocalStore(folder: folder)
        try store.change { $0.expenses.append(Expense(merchant: "Original", cents: 100)) }
        try store.restore(LocalStore.exportData(Ledger()))
        let recovery = try Data(contentsOf: store.recoveryFile)
        XCTAssertEqual(try LocalStore.decode(recovery).expenses.first?.merchant, "Original")
        for i in 0..<35 { try store.change { $0.budgets["2026-09"] = i + 1 } }
        XCTAssertEqual(try Data(contentsOf: store.recoveryFile), recovery)
        XCTAssertThrowsError(try store.restore(Data("bad".utf8)))
        XCTAssertEqual(try Data(contentsOf: store.recoveryFile), recovery)
        XCTAssertEqual(try store.backups().count, 30)
    }

    /// Beside every change stays the ledger exactly as it was before it; a change that alters nothing leaves no copy.
    func testEveryChangeKeepsTheLedgerAsItWasBefore() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = LocalStore(folder: folder)
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        try store.change { $0.expenses.append(Expense(merchant: "Lunch", cents: 1_250, date: date, category: "餐饮")) }
        try store.change { $0.expenses[0].cents = 9_900; $0.expenses.append(Expense(merchant: "Dinner", cents: 3_000, date: date)) }
        let kept = try store.backups().map { try LocalStore.decode(Data(contentsOf: $0)).expenses }
        XCTAssertTrue(kept.contains { $0.map(\.merchant) == ["Lunch"] && $0.map(\.cents) == [1_250] })
        XCTAssertTrue(kept.contains { $0.isEmpty }, "The empty ledger before the first entry")
        XCTAssertEqual(try store.read().expenses.map(\.cents), [9_900, 3_000])
        let copies = try store.backups().count
        try store.change { _ in }
        XCTAssertEqual(try store.backups().count, copies)
        XCTAssertThrowsError(try store.change { $0.expenses[0].cents = -5 }, "An entry that isn't valid is refused")
        XCTAssertEqual(try store.read().expenses.map(\.cents), [9_900, 3_000])
        XCTAssertEqual(try store.backups().count, copies)
    }

    /// Two ledgers read in turn, a change by another reader and a file
    /// replaced from outside are never mixed up, and a damaged file still fails.
    func testRememberedReadsNeverMixLedgers() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appendingPathComponent("a", isDirectory: true)
        let mine = LocalStore(folder: folder), again = LocalStore(folder: folder)
        let other = LocalStore(folder: root.appendingPathComponent("b", isDirectory: true))
        try mine.change { $0.expenses.append(Expense(merchant: "Mine", cents: 100)) }
        try other.change { $0.expenses.append(Expense(merchant: "Other", cents: 200)) }
        XCTAssertEqual(try mine.read().expenses.map(\.merchant), ["Mine"])
        XCTAssertEqual(try other.read().expenses.map(\.merchant), ["Other"])
        XCTAssertEqual(try again.read().expenses.map(\.merchant), ["Mine"])
        try again.change { $0.expenses[0].cents = 300 }
        XCTAssertEqual(try mine.read().expenses.map(\.cents), [300])
        let file = folder.appendingPathComponent("ledger.json")
        try LocalStore.encode(Ledger()).write(to: file)
        XCTAssertTrue(try mine.read().expenses.isEmpty)
        try Data("broken".utf8).write(to: file)
        XCTAssertThrowsError(try mine.read())
        XCTAssertThrowsError(try mine.change { $0.expenses.append(Expense(merchant: "Lost", cents: 1)) })
        XCTAssertEqual(try Data(contentsOf: file), Data("broken".utf8), "A damaged file is never written over")
    }

    /// A ledger that won't open never leaves the app stuck: the newest snapshot that opens can take its place, the
    /// unreadable file is kept aside byte for byte, and a ledger that opens is never replaced this way.
    func testUnreadableLedgerIsReplacedByTheNewestSnapshotThatOpensAndKeptAside() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = LocalStore(folder: folder)
        try store.change { $0.expenses.append(Expense(merchant: "Current", cents: 300)) }
        XCTAssertTrue(store.storedLedgerOpens())
        // A ledger that opens goes through restore, which keeps its own copy.
        XCTAssertThrowsError(try store.replaceUnreadable(with: LocalStore.exportData(Ledger())))
        XCTAssertEqual(try store.read().expenses.map(\.merchant), ["Current"])

        // Two known snapshots, newest first by name: the newer one is damaged too.
        let backups = folder.appendingPathComponent("Backups", isDirectory: true)
        for url in try store.backups() { try FileManager.default.removeItem(at: url) }
        let earlier = Ledger(expenses: [Expense(merchant: "Earlier", cents: 100)])
        try LocalStore.exportData(earlier).write(to: backups.appendingPathComponent("1000-a.json"))
        try Data(#"{"version":"#.utf8).write(to: backups.appendingPathComponent("2000-b.json"))

        // The ledger itself is damaged: reading and changing it fail, so nothing is written over it.
        let ledgerFile = folder.appendingPathComponent("ledger.json")
        let damaged = Data(#"{"version": 6, "expenses": ["#.utf8)
        try damaged.write(to: ledgerFile)
        XCTAssertFalse(store.storedLedgerOpens())
        XCTAssertThrowsError(try store.change { $0.budgets["2026-01"] = 1 })
        XCTAssertEqual(try Data(contentsOf: ledgerFile), damaged)
        let shared = try XCTUnwrap(try store.copyStoredLedger(to: folder.appendingPathComponent("Share", isDirectory: true)))
        XCTAssertEqual(try Data(contentsOf: shared), damaged)

        let snapshot = try XCTUnwrap(try store.newestOpeningSnapshot())
        XCTAssertEqual(snapshot.ledger.expenses.map(\.merchant), ["Earlier"])
        try store.replaceUnreadable(with: snapshot.data)
        XCTAssertTrue(store.storedLedgerOpens())
        XCTAssertEqual(try store.read().expenses.map(\.merchant), ["Earlier"])
        let kept = try FileManager.default.contentsOfDirectory(at: store.unreadableFolder, includingPropertiesForKeys: nil)
        XCTAssertEqual(kept.count, 1)
        XCTAssertEqual(try Data(contentsOf: kept[0]), damaged)
        // The recovered ledger takes changes again.
        try store.change { $0.budgets["2026-01"] = 1 }
        XCTAssertEqual(try store.read().budgets["2026-01"], 1)
    }

    /// The recovery screen carries on by itself when the ledger opens after all (a busy file, a locked iPhone).
    func testRecoveryStateSeesALedgerThatOpensAfterAll() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = LocalStore(folder: folder)
        try store.change { $0.expenses.append(Expense(merchant: "Fine", cents: 100)) }
        let state = try await LedgerRefreshWorker(store: store).recoveryState()
        XCTAssertTrue(state.opens)
        XCTAssertNil(state.snapshot)
        XCTAssertNil(state.unreadableCopy)
    }

    /// Automatic recording keeps working at the 5,000-notice limit: old notices that only record an entry or were
    /// set aside make room, while entries, income, anything to review and account balances stay as they were.
    func testOldProcessedNoticesMakeRoomBeforeTheInboxLimit() throws {
        let now = Date()
        let old = now.addingTimeInterval(-200 * 86_400)
        let recent = now.addingTimeInterval(-10 * 86_400)
        var ledger = Ledger()
        ledger.bankAccounts = [BankAccount(id: "wallet", name: "TNG eWallet", openingCents: 0, openingDate: old.addingTimeInterval(-86_400))]
        let entry = Expense(merchant: "Old shop", cents: 500, date: old)
        ledger.expenses = [entry]
        var recorded = TNGNotice(body: "You have paid RM5.00 to Old shop.", title: "Payment", date: old, usesReceivedDate: false,
                                 kind: "payment", status: "recorded", cents: 500, party: "Old shop")
        recorded.expenseID = entry.id
        let income = TNGNotice(bankAccountID: "wallet", body: "RM 20.00 received from Boss.", title: "Ka-ching! Incoming Money.", date: old,
                               usesReceivedDate: false, kind: "incoming", status: "income", cents: 2000, party: "Boss")
        let waiting = TNGNotice(body: "Unclear old notice RM3.00", title: "Bank", date: old, usesReceivedDate: true,
                                kind: "unknown", status: "pending", cents: nil, party: nil)
        for index in 0..<4400 {
            ledger.tngNotices.append(TNGNotice(body: "Old promotion " + String(index), title: "Bank", date: old, usesReceivedDate: true,
                                               kind: "unknown", status: "ignored", cents: nil, party: nil))
        }
        for index in 0..<120 {
            ledger.tngNotices.append(TNGNotice(body: "Recent promotion " + String(index), title: "Bank", date: recent, usesReceivedDate: true,
                                               kind: "unknown", status: "ignored", cents: nil, party: nil))
        }
        ledger.tngNotices += [recorded, income, waiting]
        XCTAssertNoThrow(try ledger.validated())
        let balance: Int = ledger.bankBalance(ledger.bankAccounts[0])

        // Below the threshold nothing goes.
        var quiet = ledger
        quiet.tngNotices = Array(ledger.tngNotices.prefix(100))
        quiet.makeRoomForNotices(now: now)
        XCTAssertEqual(quiet.tngNotices.count, 100)

        ledger.makeRoomForNotices(now: now)
        XCTAssertEqual(ledger.tngNotices.count, 122)
        XCTAssertFalse(ledger.tngNotices.contains { $0.id == recorded.id })
        XCTAssertTrue(ledger.tngNotices.contains { $0.id == income.id })
        XCTAssertTrue(ledger.tngNotices.contains { $0.id == waiting.id })
        XCTAssertEqual(ledger.expenses.map(\.id), [entry.id])
        XCTAssertEqual(ledger.bankBalance(ledger.bankAccounts[0]), balance)

        // At the very limit a new payment is still recorded.
        var full = Ledger()
        for index in 0..<4999 {
            full.tngNotices.append(TNGNotice(body: "Old promotion " + String(index), title: "Bank", date: old, usesReceivedDate: true,
                                             kind: "unknown", status: "ignored", cents: nil, party: nil))
        }
        let payment = try full.processTNGNotification(body: "You have paid RM11.00 to HOW HAN ENG.", title: "DuitNow Payment", date: now, eventID: nil)
        XCTAssertTrue(payment.accepted)
        XCTAssertNotNil(payment.expenseID)
        XCTAssertLessThan(full.tngNotices.count, 100)
    }
}

final class Version16Tests: XCTestCase {
    func testCustomCategoryRenameKeepsReferencesAndRoundTrips() throws {
        var ledger = Ledger()
        var category = CustomCategory(name: "学费", icon: "book.fill", color: "blue")
        try ledger.saveCategory(category)
        ledger.expenses = [Expense(merchant: "University", cents: 5000, category: "学费")]
        var recurring = RecurringExpense(name: "Fees", minor: 5000, start: Date())
        recurring.category = "学费"; ledger.recurring = [recurring]
        ledger.merchantCategories["university"] = "学费"
        category.name = "教育"; try ledger.saveCategory(category)
        let copy = try LocalStore.decode(LocalStore.encode(ledger))
        XCTAssertEqual(copy.expenses.first?.category, "教育")
        XCTAssertEqual(copy.recurring.first?.category, "教育")
        XCTAssertEqual(copy.merchantCategories["university"], "教育")
        XCTAssertEqual(copy.customCategories.first?.icon, "book.fill")
        XCTAssertThrowsError(try ledger.deleteCategory(category.id))
        XCTAssertThrowsError(try ledger.saveCategory(CustomCategory(name: " 教育 ")))
        XCTAssertThrowsError(try ledger.saveCategory(CustomCategory(name: "餐饮")))
        XCTAssertEqual(categoryLabel("教育"), "教育")
    }
    func testCustomRefundOnlyTargetsChosenFriendAndRejectsOverAllocation() throws {
        let date = Date().addingTimeInterval(-60)
        let friend = Share(name: "James", cents: 1000, repayments: [Repayment(cents: 1000)])
        let other = Share(name: "Jason", cents: 500)
        var ledger = Ledger(expenses: [Expense(merchant: "Trip", cents: 2000, date: date, shares: [friend, other])])
        let id = ledger.expenses[0].id
        try ledger.addRefund(expenseID: id, cents: 400, date: Date(), custom: [friend.id: 400])
        XCTAssertEqual(ledger.expenses[0].personal, 500)
        XCTAssertEqual(ledger.expenses[0].shares[0].owed, -400)
        XCTAssertEqual(ledger.expenses[0].shares[1].owed, 500)
        _ = try ledger.validated()
        let before = try LocalStore.encode(ledger)
        XCTAssertThrowsError(try ledger.addRefund(expenseID: id, cents: 700, date: Date(), custom: [friend.id: 700]))
        XCTAssertThrowsError(try ledger.addRefund(expenseID: id, cents: 100, date: Date(), custom: ["owner": 99]))
        XCTAssertThrowsError(try ledger.addRefund(expenseID: id, cents: 100, date: Date(), custom: ["unknown": 100]))
        XCTAssertEqual(try LocalStore.encode(ledger), before)
    }
    func testMonthComparisonUsesPersonalNetAndRefundMonth() throws {
        let now = Date(), prior = shiftedMonth(now, by: -1)
        var ledger = Ledger(expenses: [Expense(merchant: "Old", cents: 2000, date: prior, category: "餐饮", shares: [Share(name: "James", cents: 1000)]), Expense(merchant: "New", cents: 300, date: now, category: "交通")])
        try ledger.addRefund(expenseID: ledger.expenses[0].id, cents: 200, date: now, custom: ["owner": 200])
        XCTAssertEqual(ledger.spending(in: prior), 800)
        XCTAssertEqual(ledger.spending(in: now), 300)
        XCTAssertEqual(ledger.spending(in: prior, category: "交通"), 0)
    }
    func testFiltersIntersectAndValidateAmountRange() throws {
        let date = Date()
        let ledger = Ledger(expenses: [Expense(merchant: "Shell", cents: 2000, date: date, category: "交通", source: "Apple Pay"), Expense(merchant: "Shell", cents: 3000, date: date, category: "交通"), Expense(merchant: "Old Shell", cents: 2000, date: shiftedMonth(date, by: -1), category: "交通", source: "Apple Pay")])
        let filter = LedgerFilter(category: "交通", source: "Apple Pay", minimum: "20", maximum: "20")
        XCTAssertEqual(try ledger.filteredEntries(in: date, search: "shell", filter: filter).count, 1)
        XCTAssertEqual(try ledger.filteredEntries(in: date, search: "missing", filter: filter).count, 0)
        XCTAssertThrowsError(try LedgerFilter(minimum: "30", maximum: "20").validate())
        XCTAssertThrowsError(try LedgerFilter(minimum: "oops").validate())
        XCTAssertNoThrow(try LedgerFilter(minimum: "0").validate())
    }
    func testTripDefaultsAndOldData() throws {
        var ledger = Ledger()
        ledger.tripDefaults = TripDefaults(consumption: "7.5", price: "2.05", companions: ["James", "Jason"], includeDriver: true)
        let copy = try LocalStore.decode(LocalStore.encode(ledger))
        XCTAssertEqual(copy.tripDefaults, ledger.tripDefaults)
        XCTAssertThrowsError(try TripDefaults(consumption: "7.5", price: "2.05", companions: ["James", " james "], includeDriver: true).validate())
        XCTAssertThrowsError(try TripDefaults(consumption: "101", price: "2.05", companions: [], includeDriver: true).validate())
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: LocalStore.encode(Ledger())) as? [String: Any])
        object.removeValue(forKey: "customCategories"); object.removeValue(forKey: "tripDefaults")
        let old = try LocalStore.decode(JSONSerialization.data(withJSONObject: object))
        XCTAssertTrue(old.customCategories.isEmpty); XCTAssertNil(old.tripDefaults)
    }
    func testCSVQuotesUnicodeFormulaAndSelectedMonth() throws {
        XCTAssertEqual(csvCell("a,\"b\"\nc"), "\"a,\"\"b\"\"\nc\"")
        XCTAssertEqual(csvCell("=SUM(A1)"), "\"'=SUM(A1)\"")
        XCTAssertEqual(csvCell("  @bad"), "\"'  @bad\"")
        let now = Date()
        let ledger = Ledger(expenses: [Expense(merchant: "中文,店", cents: 1000, date: now, shares: [Share(name: "=James", cents: 500)]), Expense(merchant: "OLDER-ONLY", cents: 2000, date: shiftedMonth(now, by: -1))])
        let expense = String(decoding: ledger.csv(month: now, splits: false), as: UTF8.self)
        XCTAssertTrue(expense.hasPrefix("\u{FEFF}")); XCTAssertTrue(expense.contains("中文,店")); XCTAssertFalse(expense.contains("OLDER-ONLY"))
        let split = String(decoding: ledger.csv(month: now, splits: true), as: UTF8.self)
        XCTAssertTrue(split.contains("'=James")); XCTAssertTrue(split.contains("\"5.00\""))
    }
}

final class TNGTests: XCTestCase {
    func testVerifiedSamplesAndUnknownFormats() {
        let payment = parseTNG("You have paid RM2.55 for MySiswaPlace.")
        XCTAssertEqual(payment?.cents, 255); XCTAssertEqual(payment?.party, "MySiswaPlace"); XCTAssertEqual(payment?.kind, "payment")
        let transfer = parseTNG("RM 0.01 has been successfully transferred to CHONG YONG EN.")
        XCTAssertEqual(transfer?.kind, "transfer"); XCTAssertEqual(transfer?.cents, 1)
        for text in ["Payment failed RM2.55", "You received RM2.55", "Reload successful RM50", "You have paid RM-2.55 for Shop.", "You have paid RM2.555 for Shop.", "Offer: You have paid RM2.55 for Shop."] { XCTAssertNil(parseTNG(text)) }
    }
    func testPaymentTransferUnknownAndRoundTrip() throws {
        var ledger = Ledger(); let now = Date()
        _ = try ledger.receiveTNG(body: "You have paid RM2.55 for MySiswaPlace.", date: nil, eventID: nil, now: now)
        _ = try ledger.receiveTNG(body: "RM 0.01 has been successfully transferred to CHONG YONG EN.", date: nil, eventID: nil, now: now)
        _ = try ledger.receiveTNG(body: "Reload successful RM50", date: nil, eventID: nil, now: now)
        XCTAssertEqual(ledger.expenses.count, 1); XCTAssertEqual(ledger.expenses[0].source, "TNG")
        XCTAssertEqual(ledger.spending(in: now), 255)
        XCTAssertEqual(ledger.tngNotices.map(\.status), ["recorded", "transfer", "pending"])
        XCTAssertTrue(ledger.tngNotices[0].usesReceivedDate)
        XCTAssertEqual(try LocalStore.decode(LocalStore.encode(ledger)).tngNotices.count, 3)
    }
    func testPossibleDuplicatePreservedAndCanConfirmDistinctPayment() throws {
        var ledger = Ledger(); let now = Date(); let body = "You have paid RM2.55 for MySiswaPlace."
        _ = try ledger.receiveTNG(body: body, date: now, eventID: nil)
        _ = try ledger.receiveTNG(body: body, date: now.addingTimeInterval(60), eventID: nil)
        XCTAssertEqual(ledger.expenses.count, 1); XCTAssertEqual(ledger.tngNotices.count, 2)
        let id = ledger.tngNotices[1].id
        XCTAssertTrue(ledger.tngNotices[1].possibleDuplicate)
        try ledger.confirmTNGExpense(id: id, merchant: "MySiswaPlace", cents: 255, date: now, category: "餐饮")
        XCTAssertEqual(ledger.expenses.count, 2)
        XCTAssertThrowsError(try ledger.confirmTNGExpense(id: id, merchant: "MySiswaPlace", cents: 255, date: now, category: "餐饮"))
        _ = try ledger.validated()
    }
    func testExplicitIDReplayAndExclusion() throws {
        var ledger = Ledger(); let now = Date(); let body = "You have paid RM2.55 for MySiswaPlace."
        _ = try ledger.receiveTNG(body: body, date: now, eventID: "receipt-1")
        _ = try ledger.receiveTNG(body: body, date: now.addingTimeInterval(90000), eventID: "receipt-1")
        XCTAssertEqual(ledger.tngNotices.count, 1)
        let id = ledger.tngNotices[0].id
        ledger.expenses[0].shares = [Share(name: "James", cents: 100)]
        XCTAssertThrowsError(try ledger.excludeTNG(id: id))
        XCTAssertEqual(ledger.expenses.count, 1)
        ledger.expenses[0].shares = []
        try ledger.excludeTNG(id: id)
        XCTAssertEqual(ledger.expenses.count, 0)
        XCTAssertEqual(ledger.tngNotices[0].status, "ignored")
        _ = try ledger.receiveTNG(body: body, date: now, eventID: "receipt-1")
        XCTAssertTrue(ledger.expenses.isEmpty)
    }
    func testEmptyBodyAndLegacyMigration() throws {
        var ledger = Ledger()
        XCTAssertThrowsError(try ledger.receiveTNG(body: " ", date: nil, eventID: nil))
        XCTAssertTrue(ledger.tngNotices.isEmpty)
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: LocalStore.encode(ledger)) as? [String: Any])
        json.removeValue(forKey: "tngNotices")
        XCTAssertTrue(try LocalStore.decode(JSONSerialization.data(withJSONObject: json)).tngNotices.isEmpty)
    }
}


final class BudgetAlertTests: XCTestCase {
    func testThresholdUsesPersonalShareAndRefunds() {
        let now = Date()
        var ledger = Ledger()
        ledger.budgets[monthKey(now)] = 6000
        ledger.expenses = [Expense(merchant: "Dinner", cents: 10000, date: now,
                                   shares: [Share(name: "Amy", cents: 4000)])]
        XCTAssertEqual(BudgetAlertCandidate.make(ledger: ledger, now: now)?.spent, 6000)
        ledger.expenses[0].refunds = [RefundRecord(cents: 100, date: now, personalCents: 100, shares: [:])]
        XCTAssertNil(BudgetAlertCandidate.make(ledger: ledger, now: now))
    }
    func testNoBudgetOrHistoricalSpendingDoesNotAlert() {
        let now = Date()
        let previous = shiftedMonth(now, by: -1)
        var ledger = Ledger()
        ledger.expenses = [Expense(merchant: "Old purchase", cents: 99999, date: previous)]
        ledger.budgets[monthKey(previous)] = 100
        XCTAssertNil(BudgetAlertCandidate.make(ledger: ledger, now: now))
        ledger.budgets[monthKey(now)] = 100
        XCTAssertNil(BudgetAlertCandidate.make(ledger: ledger, now: now))
        ledger.expenses.append(Expense(merchant: "Today", cents: 99, date: now))
        XCTAssertNil(BudgetAlertCandidate.make(ledger: ledger, now: now))
        ledger.expenses[1].cents = 101
        XCTAssertEqual(BudgetAlertCandidate.make(ledger: ledger, now: now)?.budget, 100)
        ledger.budgets.removeValue(forKey: monthKey(now))
        XCTAssertNil(BudgetAlertCandidate.make(ledger: ledger, now: now))
    }
}


final class BudgetPercentageTests: XCTestCase {
    func testCustomPercentAndFractionalCentBoundary() {
        let now = Date()
        var ledger = Ledger()
        ledger.budgets[monthKey(now)] = 100001
        ledger.expenses = [Expense(merchant: "Test", cents: 80000, date: now)]
        XCTAssertNil(BudgetAlertCandidate.make(ledger: ledger, now: now, percent: 80))
        ledger.expenses[0].cents = 80001
        XCTAssertNotNil(BudgetAlertCandidate.make(ledger: ledger, now: now, percent: 80))
        XCTAssertNil(BudgetAlertCandidate.make(ledger: ledger, now: now, percent: 100))
        XCTAssertNil(BudgetAlertCandidate.make(ledger: ledger, now: now, percent: 0))
        XCTAssertNil(BudgetAlertCandidate.make(ledger: ledger, now: now, percent: 201))
        ledger.expenses[0].cents = 200002
        XCTAssertNotNil(BudgetAlertCandidate.make(ledger: ledger, now: now, percent: 200))
    }
}


final class PartialRepaymentRegressionTests: XCTestCase {
    func test1867PartialReceiptLeaves1467() throws {
        let now = Date()
        var ledger = Ledger()
        ledger.expenses = [Expense(merchant: "sandakan", cents: 1867, date: now.addingTimeInterval(-86400), shares: [Share(name: "ye", cents: 1867)])]
        try ledger.batchRepay(friend: "ye", cents: 400, date: now)
        XCTAssertEqual(ledger.friendBalances.first?.owed, 1467)
        XCTAssertEqual(ledger.expenses[0].shares[0].repaid, 400)
        let restored = try LocalStore.decode(LocalStore.encode(ledger))
        XCTAssertEqual(restored.friendSpending(friend: "ye", month: nil).owed, 1467)
    }
    func testFutureExpenseExplainsFailureAndCanBeCorrected() throws {
        let now = Date()
        var ledger = Ledger()
        ledger.expenses = [Expense(merchant: "sandakan", cents: 1867, date: shiftedMonth(now, by: 1), shares: [Share(name: "ye", cents: 1867)])]
        XCTAssertThrowsError(try ledger.batchRepay(friend: "ye", cents: 400, date: now))
        XCTAssertEqual(ledger.expenses[0].shares[0].repaid, 0)
        XCTAssertEqual(ledger.friendSpending(friend: "ye", month: now).owed, 0)
        XCTAssertEqual(ledger.friendSpending(friend: "ye", month: nil).owed, 1867)
        ledger.expenses[0].date = now.addingTimeInterval(-86400)
        try ledger.repay(expenseID: ledger.expenses[0].id, shareID: ledger.expenses[0].shares[0].id, cents: 400, date: now)
        XCTAssertEqual(ledger.friendSpending(friend: "ye", month: nil).owed, 1467)
        XCTAssertThrowsError(try ledger.batchRepay(friend: "ye", cents: 1468, date: now))
        XCTAssertEqual(ledger.expenses[0].shares[0].repaid, 400)
    }
}

final class ReceiptCalculationTests: XCTestCase {
    func testTaxServiceAndDiscountPreserveExactCents() throws {
        let service = try ReceiptCalculation.percentCharge(base: 10000, percent: 10)
        let tax = try ReceiptCalculation.percentCharge(base: 11000, percent: 8)
        let total = try ReceiptCalculation.total(subtotal: 10000, tax: tax, service: service, discount: 500)
        XCTAssertEqual(service, 1000)
        XCTAssertEqual(tax, 880)
        XCTAssertEqual(total, 11380)
        let parts = equalShares(total: total, count: 3, includeMe: false)
        XCTAssertEqual(parts, [3794, 3793, 3793])
        XCTAssertEqual(parts.reduce(0, +), total)
    }
    func testHalfCentRoundingAndInvalidCharges() throws {
        XCTAssertEqual(try ReceiptCalculation.percentCharge(base: 5, percent: 10), 1)
        XCTAssertThrowsError(try ReceiptCalculation.percentCharge(base: 100, percent: -1))
        XCTAssertThrowsError(try ReceiptCalculation.percentCharge(base: 100, percent: 101))
        XCTAssertThrowsError(try ReceiptCalculation.total(subtotal: 100, tax: 0, service: 0, discount: 101))
        XCTAssertThrowsError(try ReceiptCalculation.total(subtotal: 10_000_000_000, tax: 1, service: 0, discount: 0))
    }
    func testReceiptBackupAndOlderMissingOptionalField() throws {
        var ledger = Ledger()
        ledger.expenses = [Expense(merchant: "Cafe", cents: 1080, category: "餐饮", shares: [Share(name: "Friend", cents: 540)], receiptSummary: "Subtotal RM10.00; tax RM0.80")]
        let data = try LocalStore.encode(ledger)
        let restored = try LocalStore.decode(data)
        XCTAssertEqual(restored.expenses[0].receiptSummary, ledger.expenses[0].receiptSummary)
        XCTAssertEqual(restored.friendBalances.first?.owed, 540)
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        var expenses = try XCTUnwrap(json["expenses"] as? [[String: Any]])
        expenses[0].removeValue(forKey: "receiptSummary")
        json["expenses"] = expenses
        let older = try LocalStore.decode(JSONSerialization.data(withJSONObject: json))
        XCTAssertNil(older.expenses[0].receiptSummary)
        XCTAssertEqual(older.expenses[0].cents, 1080)
        ledger.expenses[0].receiptSummary = String(repeating: "x", count: 20_001)
        XCTAssertThrowsError(try ledger.validated())
    }
}

final class TNGAllowlistTests: XCTestCase {
    func testAdsOnlyUpdateRecoveryArchiveWithoutPostingOrConsumingIDs() throws {
        var ledger = Ledger()
        let original = try LocalStore.encode(ledger)
        let notices = [
            ("Promotion", "Get RM10 cashback when you spend RM50 today!", true),
            ("Payment", "Payment failed RM2.55", false),
            ("", "Offer: You have paid RM2.55 for Shop.", true),
            ("Promo", "You have paid RM2.55 for Shop.", true),
            ("", "No transaction information", false)
        ]
        var expectedArchived = 0
        for (title, body, archived) in notices {
            _ = try ledger.receiveTNG(body: body, title: title, date: nil, eventID: "ignored-event")
            if archived { expectedArchived += 1 }
            XCTAssertEqual(ledger.filteredNotifications.count, expectedArchived)
            if archived {
                XCTAssertEqual(ledger.filteredNotifications.last?.body, body)
                XCTAssertEqual(ledger.filteredNotifications.last?.title, title)
            }
            // Recovery history is allowed; every financial field and event ID stays unchanged.
            var financialState = ledger
            financialState.filteredNotifications = []
            XCTAssertEqual(try LocalStore.encode(financialState), original)
            let archive = ledger.filteredNotifications
            _ = try ledger.receiveTNG(body: body, title: title, date: nil, eventID: "ignored-event")
            XCTAssertEqual(ledger.filteredNotifications, archive, "Repeated delivery must not duplicate recovery history")
        }
        _ = try ledger.receiveTNG(body: "You have paid RM2.55 for Shop.", title: "Payment", date: nil, eventID: "ignored-event")
        XCTAssertEqual(ledger.expenses.count, 1)
        XCTAssertEqual(ledger.expenses[0].cents, 255)
    }
    func testSuccessfulTransferAndOptionalTitle() {
        let body = "RM 0.01 has been successfully transferred to FRIEND."
        XCTAssertEqual(parseTNG(body, title: "Transfer Successful.")?.kind, "transfer")
        XCTAssertEqual(parseTNG(body)?.cents, 1)
        XCTAssertNil(parseTNG(body, title: "Promotion"))
    }
}

final class TNGIncomingTests: XCTestCase {
    private let body = "RM 0.01 received from CHONG YONG EN for CHONG MING ZHE."
    private let title = "Ka-ching! Incoming Money."
    func testIncomingSampleAndTitleConsistency() {
        let p = parseTNG(body, title: title)
        XCTAssertEqual(p?.kind, "incoming")
        XCTAssertEqual(p?.cents, 1)
        XCTAssertEqual(p?.party, "CHONG YONG EN")
        XCTAssertEqual(p?.recipient, "CHONG MING ZHE")
        XCTAssertEqual(parseTNG(body)?.kind, "incoming")
        XCTAssertNil(parseTNG(body, title: "Payment"))
        XCTAssertNil(parseTNG(body, title: "Promotion"))
        XCTAssertNil(parseTNG("Offer: " + body, title: title))
        XCTAssertNil(parseTNG("RM -0.01 received from A for B.", title: title))
        XCTAssertNil(parseTNG("RM 0.001 received from A for B.", title: title))
    }
    func testIncomingDisplaysPositiveAndOutgoingTransferNegativeWithoutChangingSpending() throws {
        var ledger = Ledger()
        _ = try ledger.receiveTNG(body: body, title: title, date: Date(), eventID: "incoming-sign")
        _ = try ledger.receiveTNG(body: "RM 2.00 has been successfully transferred to FRIEND.", title: "Transfer Successful.", date: Date(), eventID: "outgoing-sign")
        XCTAssertEqual(ledger.tngNotices.map(tngSignedAmount), ["+RM 0.01", "−RM 2.00"])
        XCTAssertTrue(ledger.expenses.isEmpty)
    }
    func testIncomingRoundingRequiresConsentPreservesReceiptAndUndoes() throws {
        // LocalStore's ISO-8601 backup format stores whole seconds. Use the same
        // precision so exact record equality still checks every persisted field.
        let now = Date(timeIntervalSince1970: Date().timeIntervalSince1970.rounded(.down))
        for extra in [1, 2] {
            var ledger = Ledger()
            let account = BankAccount(name: "Wallet", openingCents: 5000, openingDate: now.addingTimeInterval(-172800))
            ledger.bankAccounts = [account]
            ledger.expenses = [Expense(id: "debt", merchant: "Cafe", cents: 2000, date: now.addingTimeInterval(-86400), shares: [Share(name: "Amy", cents: 1000)])]
            let notice = TNGNotice(bankAccountID: account.id, body: "Repayment", title: "TNG", date: now, usesReceivedDate: false, kind: "incoming", status: "pending", cents: 1000 + extra, party: "Amy")
            ledger.tngNotices = [notice]
            XCTAssertEqual(try ledger.incomingRepaymentRounding(friend: "Amy", cents: 1000 + extra, date: now, selected: ["debt"]), extra)
            XCTAssertThrowsError(try ledger.resolveTNGIncoming(id: notice.id, purpose: "repayment", friend: "Amy", date: now, selectedExpenseIDs: ["debt"]))
            XCTAssertEqual(ledger.tngNotices, [notice])
            try ledger.resolveTNGIncoming(id: notice.id, purpose: "repayment", friend: "Amy", date: now, selectedExpenseIDs: ["debt"], roundingCents: extra)
            XCTAssertEqual(ledger.expenses[0].shares[0].repaid, 1000)
            XCTAssertEqual(ledger.tngNotices[0].cents, 1000 + extra)
            XCTAssertEqual(ledger.tngNotices[0].repaymentRoundingCents, extra)
            XCTAssertEqual(ledger.bankBalance(account), 6000 + extra)
            var restored = try LocalStore.decode(LocalStore.encode(ledger))
            XCTAssertEqual(restored.tngNotices, ledger.tngNotices)
            try restored.reopenTNGIncoming(id: notice.id)
            XCTAssertNil(restored.tngNotices[0].repaymentRoundingCents)
            XCTAssertEqual(restored.expenses[0].shares[0].repaid, 0)
            XCTAssertEqual(restored.tngNotices[0].cents, 1000 + extra)
            XCTAssertEqual(restored.bankBalance(account), 6000 + extra)
        }
    }
    func testIncomingRoundingRejectsLargeExcessStaleSelectionAndFutureDebt() throws {
        let now = Date()
        var ledger = Ledger()
        ledger.expenses = [Expense(id: "debt", merchant: "Cafe", cents: 2000, date: now.addingTimeInterval(-86400), shares: [Share(name: "Amy", cents: 1000)])]
        XCTAssertThrowsError(try ledger.incomingRepaymentRounding(friend: "Amy", cents: 1101, date: now, selected: ["debt"]))
        XCTAssertThrowsError(try ledger.incomingRepaymentRounding(friend: "Amy", cents: 1001, date: now, selected: ["debt", "missing"]))
        XCTAssertThrowsError(try ledger.incomingRepaymentRounding(friend: "Other", cents: 1001, date: now, selected: ["debt"]))
        XCTAssertThrowsError(try ledger.incomingRepaymentRounding(friend: "Amy", cents: 1001, date: now.addingTimeInterval(-172800), selected: ["debt"]))
        let notice = TNGNotice(body: "Repayment", title: "TNG", date: now, usesReceivedDate: false, kind: "incoming", status: "pending", cents: 1002, party: "Amy")
        ledger.tngNotices = [notice]
        XCTAssertThrowsError(try ledger.resolveTNGIncoming(id: notice.id, purpose: "repayment", friend: "Amy", date: now, selectedExpenseIDs: ["debt"], roundingCents: 1))
        XCTAssertEqual(ledger.expenses[0].shares[0].repaid, 0)
        XCTAssertEqual(ledger.tngNotices, [notice])
    }
    func testFullNoticeEditorPreservesDescriptionAndRejectsReplay() throws {
        let now = Date()
        var ledger = Ledger()
        let notice = TNGNotice(body: "Payment", title: "TNG", date: now, usesReceivedDate: false, kind: "payment", status: "pending", cents: 1200, party: "Cafe")
        ledger.tngNotices = [notice]
        var entry = Expense(merchant: "Cafe", cents: 1200, date: now)
        entry.entryDescription = "Lunch with Amy"
        entry.shares = [Share(name: "Amy", cents: 600)]
        try ledger.saveNoticeExpense(entry, notice: notice)
        XCTAssertEqual(ledger.expenses[0].entryDescription, "Lunch with Amy")
        XCTAssertEqual(ledger.expenses[0].shares, entry.shares)
        XCTAssertEqual(ledger.expenses[0].source, "TNG")
        XCTAssertEqual(ledger.tngNotices[0].expenseID, entry.id)
        XCTAssertThrowsError(try ledger.saveNoticeExpense(entry, notice: notice))
        XCTAssertEqual(ledger.expenses.count, 1)
    }
    func testPendingPartialRepaymentRoundTripAndUndo() throws {
        let now = Date()
        var ledger = Ledger()
        ledger.expenses = [Expense(merchant: "Cafe", cents: 2000, date: now.addingTimeInterval(-86400), shares: [Share(name: "CHONG YONG EN", cents: 1867)])]
        _ = try ledger.receiveTNG(body: "RM 4.00 received from CHONG YONG EN for CHONG MING ZHE.", title: title, date: now, eventID: "incoming-1")
        let id = try XCTUnwrap(ledger.tngNotices.first?.id)
        XCTAssertEqual(ledger.tngNotices[0].status, "pending")
        XCTAssertEqual(ledger.friendBalances.first?.owed, 1867)
        XCTAssertEqual(ledger.expenses.count, 1)
        XCTAssertThrowsError(try ledger.confirmTNGExpense(id: id, merchant: "Sender", cents: 400, date: now, category: "其他"))
        try ledger.resolveTNGIncoming(id: id, purpose: "repayment", friend: "CHONG YONG EN", date: now)
        XCTAssertEqual(ledger.friendBalances.first?.owed, 1467)
        XCTAssertEqual(ledger.tngNotices[0].repaymentIDs?.count, 1)
        XCTAssertThrowsError(try ledger.resolveTNGIncoming(id: id, purpose: "repayment", friend: "CHONG YONG EN", date: now))
        var restored = try LocalStore.decode(LocalStore.encode(ledger))
        try restored.batchRepay(friend: "CHONG YONG EN", cents: 100, date: now)
        try restored.reopenTNGIncoming(id: id)
        XCTAssertEqual(restored.friendBalances.first?.owed, 1767)
        XCTAssertEqual(restored.tngNotices[0].status, "pending")
        try restored.resolveTNGIncoming(id: id, purpose: "income", date: now)
        XCTAssertEqual(restored.friendBalances.first?.owed, 1767)
        XCTAssertEqual(restored.spending(in: now), ledger.spending(in: now))
    }
    func testIncomingRepaysOnlyChosenExpenseAndUndoKeepsOtherPayments() throws {
        let now = Date()
        var ledger = Ledger()
        ledger.expenses = [
            Expense(id: "old", merchant: "Older meal", cents: 2000, date: now.addingTimeInterval(-172800), shares: [Share(name: "CHONG YONG EN", cents: 1000)]),
            Expense(id: "chosen", merchant: "New meal", cents: 2000, date: now.addingTimeInterval(-86400), shares: [Share(name: "CHONG YONG EN", cents: 1000)])]
        _ = try ledger.receiveTNG(body: "RM 4.00 received from CHONG YONG EN for CHONG MING ZHE.", title: title, date: now, eventID: "selected-repayment")
        let id = try XCTUnwrap(ledger.tngNotices.first?.id)
        let before = ledger
        let invalidSelections: [Set<String>] = [[], ["missing"], ["chosen", "missing"]]
        for invalid in invalidSelections {
            XCTAssertThrowsError(try ledger.resolveTNGIncoming(id: id, purpose: "repayment", friend: "CHONG YONG EN", date: now, selectedExpenseIDs: invalid))
            XCTAssertEqual(ledger.expenses, before.expenses)
            XCTAssertEqual(ledger.tngNotices, before.tngNotices)
        }
        try ledger.resolveTNGIncoming(id: id, purpose: "repayment", friend: "CHONG YONG EN", date: now, selectedExpenseIDs: ["chosen"])
        XCTAssertEqual(ledger.expenses[0].shares[0].repaid, 0)
        XCTAssertEqual(ledger.expenses[1].shares[0].repaid, 400)
        XCTAssertEqual(ledger.spending(in: now), before.spending(in: now))
        var restored = try LocalStore.decode(LocalStore.encode(ledger))
        try restored.batchRepay(friend: "CHONG YONG EN", cents: 100, date: now, selectedExpenseIDs: ["old"])
        try restored.reopenTNGIncoming(id: id)
        XCTAssertEqual(restored.expenses[0].shares[0].repaid, 100)
        XCTAssertEqual(restored.expenses[1].shares[0].repaid, 0)
        XCTAssertThrowsError(try restored.batchRepay(friend: "CHONG YONG EN", cents: 1001, date: now, selectedExpenseIDs: ["chosen"]))
    }
    func testOverpaymentAndDuplicateAreNotAppliedSilently() throws {
        let now = Date()
        var ledger = Ledger()
        ledger.expenses = [Expense(merchant: "Cafe", cents: 100, date: now.addingTimeInterval(-86400), shares: [Share(name: "A", cents: 100)])]
        let text = "RM 2.00 received from A for B."
        _ = try ledger.receiveTNG(body: text, title: title, date: now, eventID: nil)
        let id = ledger.tngNotices[0].id
        let before = try LocalStore.encode(ledger)
        XCTAssertThrowsError(try ledger.resolveTNGIncoming(id: id, purpose: "repayment", friend: "A", date: now))
        XCTAssertEqual(try LocalStore.encode(ledger), before)
        try ledger.resolveTNGIncoming(id: id, purpose: "ownTransfer", date: now)
        XCTAssertEqual(ledger.friendBalances.first?.owed, 100)
        _ = try ledger.receiveTNG(body: text, title: title, date: now, eventID: nil)
        let duplicate = ledger.tngNotices[1]
        XCTAssertTrue(duplicate.possibleDuplicate)
        XCTAssertThrowsError(try ledger.resolveTNGIncoming(id: duplicate.id, purpose: "income", date: now))
        try ledger.resolveTNGIncoming(id: duplicate.id, purpose: "ignored", date: now)
        XCTAssertEqual(ledger.tngNotices[1].status, "ignored")
    }
}

final class FriendNameNormalizationTests: XCTestCase {
    func testBatchRepaymentAndSummaryAcceptDisplayNamesAndKeys() throws {
        let now = Date()
        for supplied in ["CHONG YONG EN", "chong yong en", "  Chong   Yong\tEn  "] {
            var ledger = Ledger()
            ledger.expenses = [Expense(merchant: "Cafe", cents: 2000, date: now.addingTimeInterval(-86400), shares: [Share(name: "CHONG YONG EN", cents: 1867)])]
            XCTAssertEqual(ledger.friendSpending(friend: supplied).owed, 1867)
            try ledger.batchRepay(friend: supplied, cents: 400, date: now)
            XCTAssertEqual(ledger.friendSpending(friend: supplied).owed, 1467)
            XCTAssertEqual(ledger.expenses[0].shares[0].repaid, 400)
            XCTAssertThrowsError(try ledger.batchRepay(friend: "Different person", cents: 100, date: now))
            XCTAssertEqual(ledger.expenses[0].shares[0].repaid, 400)
        }
    }
}

final class ReceiptParsingTests: XCTestCase {
    func testReceiptWithMalaysianCommaDecimalsAndRounding() {
        let receipt = ScannedReceipt.parse("""
        ROYAL DINING HALL
        Description Amount (RM)
        DAAL CHANA FRY 1.00 @ 25.00 25.00
        PLAIN NAAN 11.00 @ 3.00 33.00
        Sub Total 208.00
        SST 13,73
        Service Charges 20.80
        Total(RM) 242,53
        Rounding Adjustment 0.02
        Net Total(RM) 242.55
        """)
        XCTAssertEqual(receipt.items.map(\.amount), ["25.00", "33.00"])
        XCTAssertEqual(receipt.subtotal, "208.00")
        XCTAssertEqual(receipt.tax, "13.73")
        XCTAssertEqual(receipt.service, "20.80")
        XCTAssertEqual(receipt.rounding, "0.02")
        XCTAssertEqual(receipt.total, "242.55")
    }

    func testReceiptWithThousandSeparators() {
        let receipt = ScannedReceipt.parse("""
        RESTAURANT
        Lobster Salad @138.00 414.00 S
        Subtotal: 67,306.00
        10% Srv Chg: 6,730.60
        GST @6%: 4,442.20
        Amt Due 78,478.80
        """)
        XCTAssertEqual(receipt.subtotal, "67306.00")
        XCTAssertEqual(receipt.service, "6730.60")
        XCTAssertEqual(receipt.tax, "4442.20")
        XCTAssertEqual(receipt.total, "78478.80")
    }

    func testSupermarketReceiptWithoutHeadingsKeepsEveryItem() {
        let receipt = ScannedReceipt.parse("""
        LOTUS'S KEPONG
        TAX INVOICE
        SST REG NO W10-1234-56789012
        Date 05/12/2026
        GARDENIA BREAD 400G
        2 x 4.20        8.40
        VEGETABLE OIL 2KG   16.50 S
        NUTELLA 350G   15.90
        PROMO DISC   -1.00
        MILO 1KG   21.90
        Sub Total   61.70
        Total   61.70
        """)
        XCTAssertEqual(receipt.items.map(\.name), ["GARDENIA BREAD 400G", "VEGETABLE OIL 2KG", "NUTELLA 350G", "MILO 1KG"],
                       "The tax invoice heading isn't the tax line, and vegetable or Nutella aren't table or phone numbers")
        XCTAssertEqual(receipt.items.map(\.amount), ["8.40", "16.50", "14.90", "21.90"], "The promotion lowers the Nutella; Milo after it still counts")
        XCTAssertEqual(receipt.items.first?.quantity, "2")
        XCTAssertEqual(receipt.items.first?.unitPrice, "4.20")
        XCTAssertEqual(receipt.subtotal, "61.70")
        XCTAssertEqual(receipt.total, "61.70")
        XCTAssertEqual(PriceDraft.from(receipt.items).first?.price, "4.20", "The price of one loaf")
    }
}

final class ReceiptItemSplitTests: XCTestCase {
    func testDateAndSplitLinesWithLeadingQuantityAndWrappedName() throws {
        let receipt = ScannedReceipt.parse("""
        RESTAURANT
        Date 03/11/2025 01:14 PM
        Description Amount (RM)
        DAAL CHANA FRY
        1.00 @ 25.00 25.00
        PLAIN NAAN
        11.00 @ 3.00 33.00
        1 CHICKEN CHEESY 30.00
        KOFTA
        Sub Total
        88.00
        SST 5,28
        Net Total 93.28
        Printed 04/11/2025
        """)
        XCTAssertEqual(receipt.items.map(\.name), ["DAAL CHANA FRY", "PLAIN NAAN", "CHICKEN CHEESY KOFTA"])
        XCTAssertEqual(receipt.items.map(\.amount), ["25.00", "33.00", "30.00"])
        XCTAssertEqual(receipt.subtotal, "88.00")
        let components = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: try XCTUnwrap(receipt.date))
        XCTAssertEqual(components.year, 2025)
        XCTAssertEqual(components.month, 11)
        XCTAssertEqual(components.day, 3)
        XCTAssertNotNil(ScannedReceipt.receiptDate("10 May 17 08:17 PM"))
        XCTAssertNil(ScannedReceipt.receiptDate("31/02/2025"))
        XCTAssertNil(ScannedReceipt.parse("CAFE\nSubtotal 20.00").date)
    }
    func testDifferentDishesAndSharedDishWithProportionalCharges() throws {
        let me = UUID(), friend = UUID()
        let items = [ScannedReceipt.Item(name: "Noodles", amount: "10.00", people: [me]),
                     ScannedReceipt.Item(name: "Rice", amount: "20.00", people: [friend]),
                     ScannedReceipt.Item(name: "Shared side", amount: "5.00", people: [me, friend])]
        let food = try ReceiptSplit.food(items: items, people: [me, friend], subtotal: 3500)
        XCTAssertEqual(food, [1250, 2250])
        // RM3.50 service + RM2.31 tax + RM0.04 rounding.
        let total = try ReceiptSplit.allocate(4085, weights: food)
        XCTAssertEqual(total, [1459, 2626])
        XCTAssertEqual(total.reduce(0, +), 4085)
        XCTAssertEqual(try ReceiptSplit.allocate(3501, weights: [1, 1]), [1751, 1750])
    }
    func testMissingItemsAndMissingAssignmentBlockSaving() throws {
        let me = UUID()
        let item = ScannedReceipt.Item(name: "Lunch", amount: "10.00", people: [me])
        XCTAssertThrowsError(try ReceiptSplit.food(items: [item], people: [me], subtotal: 2000))
        let unassigned = ScannedReceipt.Item(name: "Lunch", amount: "10.00")
        XCTAssertThrowsError(try ReceiptSplit.food(items: [unassigned], people: [me], subtotal: 1000))
        XCTAssertThrowsError(try ReceiptSplit.food(items: [item], people: [UUID()], subtotal: 1000))
        XCTAssertEqual(try ReceiptSplit.allocate(100, weights: [0, 1]), [0, 100])
        XCTAssertEqual(try ReceiptSplit.allocate(9_999_999_999, weights: [5_000_000_000, 4_999_999_999]).reduce(0, +), 9_999_999_999)
    }
}

extension ReceiptItemSplitTests {
    func testCompleteDiningReceiptKeepsZeroItemsAndWrappedNames() {
        let parsed = ScannedReceipt.parse("""
        ROYAL DINING HALL
        Date 03/11/2025 01:14 PM
        Description Amount (RM)
        DAAL CHANA FRY 1.00 @ 25.00 25.00
        PLAIN NAAN 11.00 @ 3.00 33.00
        PALAK PANEER 2.00 @ 25.00 50.00
        CHICKEN CHEESY 1.00 @ 30.00 30.00
        KOFTA
        DAAL MASH FRY 1.00 @ 25.00 25.00
        CH TANDOORI LEG 2.00 @ 15.00 30.00
        PLAIN PARATHA 1.00 @ 5.00 5.00
        SOFT DRINK ( LARGE ) .00 @ 6.00 .00
        COKE
        FRESH LIME JUICE 1.00 @ 10.00 10.00
        MINERAL WATER .00 @ 4.00 .00
        ( LARGE )
        Bill Amount 208.00
        Discount 0.00
        Sub Total 208.00
        SST 13,73
        Service Charges 20.80
        Total(RM) 242,53
        Rounding Adjustment 0.02
        Net Total(RM) 242.55
        """)
        XCTAssertEqual(parsed.items.count, 10)
        XCTAssertEqual(parsed.items[3].name, "CHICKEN CHEESY KOFTA")
        XCTAssertEqual(parsed.items[7].amount, "0.00")
        XCTAssertEqual(parsed.items[9].name, "MINERAL WATER ( LARGE )")
        XCTAssertEqual(parsed.items.reduce(0) { $0 + ((try? optionalMoney($1.amount)) ?? 0) }, 20800)
        XCTAssertEqual(parsed.total, "242.55")
        XCTAssertEqual(ScannedReceipt.parse("Rounding Adjustment -0.02").rounding, "-0.02")
    }
}

final class ReceiptGridTests: XCTestCase {
    private func cell(_ text: String, _ column: Int) -> ReceiptGrid.Cell {
        ReceiptGrid.Cell(text: text, columns: column...column)
    }
    func testWrappedDescriptionAndZeroPricedContinuationsFromRestaurantReceipt() {
        let rows: [[ReceiptGrid.Cell]] = [
            [cell("Description", 0), cell("Qty", 1), cell("Unit price", 2), cell("Amount (RM)", 3)],
            [cell("DAAL CHANA FRY", 0), cell("1.00", 1), cell("25.00", 2), cell("25.00", 3)],
            [cell("PLAIN NAAN", 0), cell("11.00", 1), cell("3.00", 2), cell("33.00", 3)],
            [cell("PALAK PANEER", 0), cell("2.00", 1), cell("25.00", 2), cell("50.00", 3)],
            [cell("CHICKEN CHEESY", 0), cell("1.00", 1), cell("30.00", 2), cell("30.00", 3)],
            [cell("KOFTA", 0)],
            [cell("DAAL MASH FRY", 0), cell("25.00", 3)],
            [cell("CH TANDOORI LEG", 0), cell("30.00", 3)],
            [cell("PLAIN PARATHA", 0), cell("5.00", 3)],
            [cell("SOFT DRINK (LARGE)", 0), cell("6.00", 2), cell(".00", 3)],
            [cell("COKE", 0), cell(".00", 3)],
            [cell("FRESH LIME JUICE", 0), cell("10.00", 3)],
            [cell("MINERAL WATER", 0), cell("4.00", 2), cell(".00", 3)],
            [cell("(LARGE)", 0)],
            [cell("Bill Amount", 0), cell("208.00", 3)],
            [cell("SST", 0), cell("13,73", 3)],
            [cell("Service Charges", 0), cell("20.80", 3)],
            [cell("Rounding Adjustment", 0), cell("0.02", 3)],
            [cell("Net Total(RM)", 0), cell("242.55", 3)]
        ]
        let parsed = ReceiptGrid.parse(rows)
        XCTAssertEqual(parsed.items.count, 10)
        XCTAssertEqual(parsed.items[3].name, "CHICKEN CHEESY KOFTA")
        XCTAssertEqual(parsed.items[7].name, "SOFT DRINK (LARGE) COKE")
        XCTAssertEqual(parsed.items[7].amount, "0.00")
        XCTAssertEqual(parsed.items[9].name, "MINERAL WATER (LARGE)")
        XCTAssertEqual(parsed.items.compactMap { try? toCents($0.amount) }.reduce(0, +), 20800)
        let summary = ScannedReceipt.parse(parsed.summaries.joined(separator: "\n"))
        XCTAssertEqual(summary.subtotal, "208.00")
        XCTAssertEqual(summary.total, "242.55")
    }
    func testMissingItemPriceRemainsVisibleWhenNextItemIsPriced() {
        let parsed = ReceiptGrid.parse([
            [cell("Description", 0), cell("Amount", 1)],
            [cell("Unclear soup", 0)],
            [cell("Rice", 0), cell("12.00", 1)]
        ])
        XCTAssertEqual(parsed.items.map(\.name), ["Unclear soup", "Rice"])
        XCTAssertEqual(parsed.items.map(\.amount), ["", "12.00"])
    }
    func testTwoColumnReceiptsWithPriceAsLineTotalAndMalayLabels() {
        let simple = ReceiptGrid.parse([
            [cell("Item", 0), cell("Price", 1)],
            [cell("Noodles", 0), cell("12.00", 1)],
            [cell("Rice", 0), cell("15.00", 1)],
            [cell("Total", 0), cell("27.00", 1)]
        ])
        XCTAssertEqual(simple.items.map(\.amount), ["12.00", "15.00"])
        let malay = ReceiptGrid.parse([
            [cell("Butiran", 0), cell("Jumlah", 1)],
            [cell("Nasi", 0), cell("8.50", 1)]
        ])
        XCTAssertEqual(malay.items.first?.name, "Nasi")
        XCTAssertEqual(malay.items.first?.amount, "8.50")
    }
    func testAmountColumnWinsOverQuantityAndUnitPriceEvenWhenReordered() {
        let result = ReceiptGrid.parse([
            [cell("Amount (RM)", 0), cell("Description", 1), cell("Unit Price", 2), cell("Qty", 3)],
            [cell("33.00", 0), cell("PLAIN NAAN", 1), cell("3.00", 2), cell("11.00", 3)],
            [cell("30.00", 0), cell("CHICKEN CHEESY\nKOFTA", 1), cell("30.00", 2), cell("1.00", 3)]
        ])
        XCTAssertTrue(result.foundColumns)
        XCTAssertEqual(result.items.map(\.name), ["PLAIN NAAN", "CHICKEN CHEESY KOFTA"])
        XCTAssertEqual(result.items.map(\.amount), ["33.00", "30.00"])
    }
    func testMissingAmountStaysBlankRatherThanTakingUnitPrice() {
        let result = ReceiptGrid.parse([
            [cell("Description", 0), cell("Unit price", 1), cell("Amount", 2)],
            [cell("Lunch", 0), cell("12.00", 1)],
            [cell("Dinner", 0), cell("18.00", 1), cell("18.00 36.00", 2)]
        ])
        XCTAssertEqual(result.items.map(\.amount), ["", ""])
        XCTAssertEqual(result.items.count, 2)
    }
    func testSummaryRowsAreNotFoodAndZeroAmountsArePreserved() {
        let result = ReceiptGrid.parse([
            [cell("Description", 0), cell("Amount (RM)", 1)],
            [cell("Water", 0), cell(".00", 1)],
            [cell("Subtotal", 0), cell("208.00", 1)],
            [cell("SST", 0), cell("13,73", 1)],
            [cell("Net Total", 0), cell("242.55", 1)]
        ])
        XCTAssertEqual(result.items.count, 1)
        XCTAssertEqual(result.items.first?.amount, "0.00")
        XCTAssertEqual(result.summaries.count, 3)
        XCTAssertEqual(ScannedReceipt.parse(result.summaries.joined(separator: "\n")).total, "242.55")
        XCTAssertEqual(ReceiptGrid.amount("RM 1,234.56"), "1234.56")
        XCTAssertNil(ReceiptGrid.amount("3.00 @ 11.00"))
    }
    func testMergedDescriptionAndAmountIsNotGuessed() {
        let result = ReceiptGrid.parse([
            [cell("Description", 0), cell("Amount", 1)],
            [ReceiptGrid.Cell(text: "Lunch 25.00", columns: 0...1)]
        ])
        XCTAssertTrue(result.items.isEmpty)
        XCTAssertFalse(ReceiptGrid.parse([[cell("Lunch", 0), cell("25.00", 1)]]).foundColumns)
    }
}

final class ReceiptRetryTests: XCTestCase {
    func testTextNamesAreRecoveredOnlyWithExactRowAndAmountAgreement() {
        let rows = [ScannedReceipt.Item(name: "", amount: "25.00"), .init(name: "Rice", amount: "33.00")]
        let words = [ScannedReceipt.Item(name: "Soup", amount: "25.00"), .init(name: "Rice", amount: "33.00")]
        XCTAssertEqual(ReceiptOCR.recoverNames(rows, from: words).map(\.name), ["Soup", "Rice"])
        let wrong = [words[0], .init(name: "Rice", amount: "3.00")]
        XCTAssertEqual(ReceiptOCR.recoverNames(rows, from: wrong).map(\.name), ["", "Rice"])
    }
    func testCompleteReconciledPassWinsOverMoreUnreconciledItems() {
        var good = ScannedReceipt()
        good.subtotal = "40.00"; good.tax = "3.20"; good.service = "4.00"; good.total = "47.20"
        good.items = [.init(name: "Noodles", amount: "15.00"), .init(name: "Rice", amount: "25.00")]
        XCTAssertEqual(ReceiptOCR.quality(good), 4)
        var extra = good
        extra.items.append(.init(name: "False extra row", amount: "25.00"))
        XCTAssertLessThan(ReceiptOCR.quality(extra), ReceiptOCR.quality(good))
        var missing = good; missing.items[0].amount = ""
        XCTAssertEqual(ReceiptOCR.quality(missing), 1)
        var noItems = good; noItems.items = []
        XCTAssertEqual(ReceiptOCR.quality(noItems), 0)
        var missingTax = good; missingTax.tax = ""
        XCTAssertEqual(ReceiptOCR.quality(missingTax), 3)
    }
    func testShortHeadersStillUseAmountNotPrice() {
        let parsed = ReceiptGrid.parse([
            [.init(text: "Desc.", columns: 0...0), .init(text: "Price", columns: 1...1), .init(text: "Amt.", columns: 2...2)],
            [.init(text: "Naan", columns: 0...0), .init(text: "3.00", columns: 1...1), .init(text: "33.00", columns: 2...2)]
        ])
        XCTAssertEqual(parsed.items.first?.amount, "33.00")
    }
}

final class SavingsGoalTests: XCTestCase {
    func testSavingsBackupRestoreAndFailedWithdrawalPreservesData() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = LocalStore(folder: folder)
        var goal = SavingsGoal(name: "Computer", target: 100000)
        try goal.record(cents: 20000)
        try goal.record(cents: -2500)
        try store.change {
            $0.savingsGoals = [goal]
            $0.expenses = [Expense(merchant: "Lunch", cents: 1200)]
        }
        let saved = try LocalStore.encode(store.read())
        XCTAssertThrowsError(try store.change { try $0.savingsGoals[0].record(cents: -17501) })
        XCTAssertEqual(try LocalStore.encode(store.read()), saved)
        try store.change { $0.savingsGoals.removeAll() }
        try store.restore(saved)
        let restored = try store.read()
        XCTAssertEqual(restored.savingsGoals.first?.balance, 17500)
        XCTAssertEqual(restored.savingsGoals.first?.entries.map(\.cents), [20000, -2500])
        XCTAssertEqual(restored.expenses.first?.personal, 1200)
    }
    func testOldLedgerMigratesWithoutInventingGoals() throws {
        let data = Data(#"{"version":3,"expenses":[],"budgets":{},"seenEvents":[]}"#.utf8)
        let ledger = try LocalStore.decode(data)
        XCTAssertEqual(ledger.version, 6)
        XCTAssertTrue(ledger.savingsGoals.isEmpty)
    }
    func testSavingsBoundsAndCompletion() throws {
        var goal = SavingsGoal(name: "Books", target: 10000)
        XCTAssertThrowsError(try goal.record(cents: -1))
        XCTAssertThrowsError(try goal.record(cents: 0))
        XCTAssertThrowsError(try goal.record(cents: Int.max))
        XCTAssertTrue(goal.entries.isEmpty)
        try goal.record(cents: 12000)
        XCTAssertEqual(goal.balance, 12000)
        XCTAssertEqual(goal.progress, 1)
        try goal.record(cents: -12000)
        XCTAssertEqual(goal.progress, 0)
        var ledger = Ledger()
        ledger.savingsGoals = [goal, goal]
        XCTAssertThrowsError(try ledger.validated())
        goal.target = 0
        XCTAssertThrowsError(try goal.validate())
    }
}

final class ReceiptColumnDetailTests: XCTestCase {
    func testQuantityAndUnitPriceNeverReplaceLineTotal() {
        func cell(_ text: String, _ column: Int) -> ReceiptGrid.Cell { .init(text: text, columns: column...column) }
        let result = ReceiptGrid.parse([
            [cell("Description", 0), cell("Quantity", 1), cell("Unit Price", 2), cell("Amount", 3)],
            [cell("PLAIN NAAN", 0), cell("11", 1), cell("3.00", 2), cell("33.00", 3)]
        ])
        XCTAssertEqual(result.items.count, 1)
        XCTAssertEqual(result.items.first?.name, "PLAIN NAAN")
        XCTAssertEqual(result.items.first?.quantity, "11")
        XCTAssertEqual(result.items.first?.unitPrice, "3.00")
        XCTAssertEqual(result.items.first?.amount, "33.00")
    }
}
final class TNGNotificationDeliveryTests: XCTestCase {
    func testObservedPaymentTemplateStillRecordsFortyRinggit() throws {
        var ledger = Ledger()
        let result = try ledger.processTNGNotification(body: "You have paid RM40.00 for Maxis Broadband Sdn Bhd.", title: "Payment", date: nil, eventID: "maxis-test")
        XCTAssertTrue(result.accepted)
        XCTAssertEqual(ledger.expenses.first?.cents, 4000)
        XCTAssertEqual(ledger.expenses.first?.merchant, "Maxis Broadband Sdn Bhd")
        XCTAssertEqual(ledger.automationEvents.first?.outcome, "saved")
        _ = try ledger.processTNGNotification(body: "You have paid RM40.00 for Maxis Broadband Sdn Bhd.", title: "Payment", date: nil, eventID: "maxis-test")
        XCTAssertEqual(ledger.expenses.count, 1)
    }
    func testReceivedMoneyTemplatePreservesJointSenderAndRequiresReview() throws {
        let body = "ALICE/BOB has transferred RM 40.00 to you. Tap here to check the transaction details."
        for title in ["", "You've received money!", "You’ve received money!"] {
            let parsed = try XCTUnwrap(parseTNG(body, title: title))
            XCTAssertEqual(parsed.kind, "incoming")
            XCTAssertEqual(parsed.cents, 4000)
            XCTAssertEqual(parsed.party, "ALICE/BOB")
            XCTAssertNil(parsed.recipient)
        }
        XCTAssertNil(parseTNG(body, title: "Payment"))
        XCTAssertNil(parseTNG(body, title: "Promotion"))
        XCTAssertNil(parseTNG(body.replacingOccurrences(of: "40.00", with: "-40.00")))
        XCTAssertNil(parseTNG(body.replacingOccurrences(of: "40.00", with: "40.001")))
        var ledger = Ledger()
        _ = try ledger.processTNGNotification(body: body, title: "You've received money!", date: nil, eventID: nil)
        XCTAssertTrue(ledger.expenses.isEmpty)
        XCTAssertEqual(ledger.tngNotices.first?.status, "pending")
        XCTAssertEqual(ledger.tngNotices.first?.kind, "incoming")
        _ = try ledger.processTNGNotification(body: body, title: "You've received money!", date: nil, eventID: nil)
        XCTAssertEqual(ledger.tngNotices.last?.possibleDuplicate, true)
        XCTAssertTrue(ledger.expenses.isEmpty)
        _ = try ledger.validated()
    }
    func testIgnoredDeliveryLogsWithoutStoringBodyOrConsumingTransactionID() throws {
        var ledger = Ledger()
        for body in ["You have successfully registered your DuitNow ID *******0000.", "You've received 40 points from your transaction! Use them now to redeem great rewards."] {
            let result = try ledger.processTNGNotification(body: body, date: nil, eventID: "not-consumed")
            XCTAssertFalse(result.accepted)
            XCTAssertEqual(ledger.automationEvents.first?.outcome, "ignored")
            XCTAssertFalse(ledger.automationEvents.first?.detail.contains(body) ?? true)
        }
        XCTAssertTrue(ledger.expenses.isEmpty)
        XCTAssertTrue(ledger.tngNotices.isEmpty)
        XCTAssertTrue(ledger.seenEvents.isEmpty)
        _ = try ledger.processTNGNotification(body: "You have paid RM40.00 for Maxis Broadband Sdn Bhd.", date: nil, eventID: "not-consumed")
        XCTAssertEqual(ledger.expenses.count, 1)
        XCTAssertThrowsError(try ledger.processTNGNotification(body: " ", date: nil, eventID: nil))
    }
}

final class LocalSavingsDraftTests: XCTestCase {
    func testChineseTargetAndMonthlyAreSeparate() {
        let d = LocalSavingsDraft.parse("六个月存 RM3000 买电脑，每月存 RM500")
        XCTAssertEqual(d.amount, "3000")
        XCTAssertEqual(d.monthly, "500")
        XCTAssertEqual(d.months, 6)
    }
    func testEnglishAndMalay() {
        let english = LocalSavingsDraft.parse("Save RM3,000 in six months for a computer; RM500 per month")
        XCTAssertEqual(english.amount, "3000")
        XCTAssertEqual(english.monthly, "500")
        XCTAssertEqual(english.months, 6)
        let malay = LocalSavingsDraft.parse("Simpan RM3000 dalam enam bulan untuk komputer")
        XCTAssertEqual(malay.amount, "3000")
        XCTAssertEqual(malay.months, 6)
    }
    func testAmbiguityDoesNotInventMoneyOrDates() {
        XCTAssertEqual(LocalSavingsDraft.parse("RM3000 or RM5000").amount, "")
        XCTAssertEqual(LocalSavingsDraft.parse("USD3000 in 6 months").amount, "")
        XCTAssertEqual(LocalSavingsDraft.parse("每月存 RM500").amount, "")
        XCTAssertEqual(LocalSavingsDraft.parse("每月存 RM500").monthly, "500")
        XCTAssertEqual(LocalSavingsDraft.parse("2027年6月存 RM3000").months, 0)
        XCTAssertEqual(LocalSavingsDraft.parse("买电脑").amount, "")
        XCTAssertEqual(LocalSavingsDraft.parse("RM-50").amount, "")
        XCTAssertEqual(LocalSavingsDraft.parse("RM1.234").amount, "")
    }
}

final class TNGLedgerPresentationTests: XCTestCase {
    func testOnlyConfirmedTransfersAppearWithoutChangingSpending() throws {
        var ledger = Ledger()
        let now = Date()
        _ = try ledger.receiveTNG(body: "RM 20.00 has been successfully transferred to FRIEND.", date: now, eventID: "sent")
        _ = try ledger.receiveTNG(body: "FRIEND has transferred RM40.00 to you.", date: now, eventID: "received")
        XCTAssertTrue(ledger.ledgerTNGTransfers(in: now).isEmpty)
        XCTAssertTrue(ledger.ledgerTNGTransfers(in: now, search: "friend").isEmpty)
        XCTAssertTrue(ledger.ledgerTNGTransfers(in: now, search: "unrelated").isEmpty)
        XCTAssertTrue(ledger.expenses.isEmpty)
        let previous = try XCTUnwrap(Calendar.current.date(byAdding: .month, value: -1, to: now))
        XCTAssertTrue(ledger.ledgerTNGTransfers(in: previous).isEmpty)
        let outgoing = try XCTUnwrap(ledger.tngNotices.first { $0.kind == "transfer" })
        try ledger.confirmTNGExpense(id: outgoing.id, merchant: "FRIEND", cents: 2000, date: now, category: "其他")
        XCTAssertEqual(ledger.expenses.count, 1)
        XCTAssertTrue(ledger.ledgerTNGTransfers(in: now).isEmpty)
        let incoming = try XCTUnwrap(ledger.tngNotices.first { $0.kind == "incoming" })
        try ledger.resolveTNGIncoming(id: incoming.id, purpose: "income", date: now)
        XCTAssertEqual(ledger.ledgerTNGTransfers(in: now).first?.status, "income")
    }
}

final class DuitNowNotificationTests: XCTestCase {
    private let body = "You have successfully transferred RM 0.01 to TEST NAME/SECOND NAME."
    private let title = "DuitNow Transfer is successful!"
    func testScreenshotFormatAndOptionalTitle() throws {
        for heading in [title, ""] {
            let result = try XCTUnwrap(parseTNG(body, title: heading))
            XCTAssertEqual(result.kind, "transfer")
            XCTAssertEqual(result.cents, 1)
            XCTAssertEqual(result.party, "TEST NAME/SECOND NAME")
        }
        XCTAssertNotNil(parseTNG(body.replacingOccurrences(of: " to ", with: " to\n"), title: title))
        for heading in ["Promotion", "Payment", "You've received money!"] {
            XCTAssertNil(parseTNG(body, title: heading))
        }
        for text in [body.replacingOccurrences(of: "0.01", with: "-0.01"),
                     body.replacingOccurrences(of: "0.01", with: "0.001"),
                     body.replacingOccurrences(of: "successfully", with: "unsuccessfully"),
                     "Offer: " + body] {
            XCTAssertNil(parseTNG(text, title: title))
        }
    }
    func testDeliveryStaysInReviewUntilConfirmedAndDeduplicates() throws {
        var ledger = Ledger()
        let date = Date()
        let result = try ledger.processTNGNotification(body: body, title: title, date: date, eventID: "duitnow-test")
        XCTAssertTrue(result.accepted)
        XCTAssertTrue(ledger.ledgerTNGTransfers(in: date).isEmpty)
        XCTAssertEqual(BookkeepingReviewItem.items(in: ledger).count, 1)
        XCTAssertTrue(ledger.expenses.isEmpty)
        _ = try ledger.processTNGNotification(body: body, title: title, date: date, eventID: "duitnow-test")
        XCTAssertEqual(ledger.tngNotices.count, 1)
    }
}

final class FeedbackPolicyTests: XCTestCase {
    func testRecordsMadeByHandAreNotAnnouncedAsNew() {
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        var byHand = TNGNotice(body: "Manual receipt", title: "", date: date, usesReceivedDate: false, kind: "incoming", status: "pending", cents: 1_000, party: "Amy")
        byHand.sourceBank = "手动"
        let bank = TNGNotice(body: "You received RM10.00", title: "TNG", date: date, usesReceivedDate: false, kind: "incoming", status: "pending", cents: 1_000, party: "Amy")
        XCTAssertEqual(TNGReviewTracker.arrivals([byHand, bank]), [bank.id])
        var tracker = TNGReviewTracker(observed: [bank.id])
        tracker.observe(TNGReviewTracker.arrivals([byHand, bank]))
        XCTAssertTrue(tracker.pending.isEmpty, "A settlement shows its own message")
    }
    func testNoticeReviewSurvivesRepeatedReadsAndRemovesDeletedItems() {
        var tracker = TNGReviewTracker(observed: nil)
        tracker.observe(["old"])
        XCTAssertTrue(tracker.pending.isEmpty)
        tracker.observe(["old", "new"])
        XCTAssertEqual(tracker.pending, ["new"])
        tracker.observe(["old", "new"])
        XCTAssertEqual(tracker.pending, ["new"])
        tracker = TNGReviewTracker(observed: tracker.observed, pending: tracker.pending)
        tracker.observe(["old", "new", "later"])
        XCTAssertEqual(tracker.pending, ["new", "later"])
        tracker.observe(["old", "later"])
        XCTAssertEqual(tracker.pending, ["later"])
        tracker.pending = []
        tracker.observe(["old", "later"])
        XCTAssertTrue(tracker.pending.isEmpty)
    }
    @MainActor func testSoundModesRespectMasterMuteAndLimitSuccessMode() {
        let success: Set<FeedbackSounds.Cue> = [.saved, .savedMid, .savedDeep, .goal]
        for cue in FeedbackSounds.Cue.allCases {
            XCTAssertFalse(FeedbackSounds.permits(cue, mode: "full", enabled: false))
            XCTAssertFalse(FeedbackSounds.permits(cue, mode: "off", enabled: true))
            XCTAssertTrue(FeedbackSounds.permits(cue, mode: "full", enabled: true))
            XCTAssertEqual(FeedbackSounds.permits(cue, mode: "success", enabled: true), success.contains(cue))
        }
    }
}

/// The Overview trend totals each month's personal spending in one pass. Display only.
final class SpendingTrendTests: XCTestCase {
    func testTrendMatchesEachMonthsOverviewTotal() async throws {
        let calendar = Calendar(identifier: .gregorian)
        let thisMonth = calendar.dateInterval(of: .month, for: Date())!.start
        let lastMonth = calendar.date(byAdding: .month, value: -1, to: thisMonth)!
        let ledger = Ledger(expenses: [
            Expense(merchant: "Lunch", cents: 1200, date: thisMonth.addingTimeInterval(3600)),
            Expense(merchant: "Books", cents: 3000, date: lastMonth.addingTimeInterval(7200)),
            Expense(merchant: "Bus", cents: 500, date: lastMonth.addingTimeInterval(9000))])
        let months = [lastMonth, thisMonth]
        let totals = try await LedgerProjectionWorker().spendingTrend(ledger: ledger, months: months)
        XCTAssertEqual(totals, [3500, 1200])
        XCTAssertEqual(totals, months.map { OverviewSnapshot(ledger: ledger, month: $0).personal })
    }

    func testMonthsWithoutEntriesAreZero() async throws {
        let calendar = Calendar(identifier: .gregorian)
        let thisMonth = calendar.dateInterval(of: .month, for: Date())!.start
        let months = (0..<6).map { calendar.date(byAdding: .month, value: $0 - 5, to: thisMonth)! }
        let ledger = Ledger(expenses: [Expense(merchant: "Tea", cents: 800, date: months[2].addingTimeInterval(3600))])
        let totals = try await LedgerProjectionWorker().spendingTrend(ledger: ledger, months: months)
        XCTAssertEqual(totals, [0, 0, 800, 0, 0, 0])
    }
}

final class TimelineOrderingTests: XCTestCase {
    func testExpensesAndTransfersShareChronologicalDays() throws {
        let day = Calendar.current.startOfDay(for: Date())
        let expense = Expense(merchant: "Lunch", cents: 1200, date: day.addingTimeInterval(3600))
        let incoming = TNGNotice(body: "test", title: "", date: day.addingTimeInterval(7200), usesReceivedDate: false, kind: "incoming", status: "pending", cents: 500, party: "Friend")
        let groups = LedgerTimelineItem.grouped(expenses: [expense], transfers: [incoming])
        XCTAssertEqual(groups.count, 1)
        XCTAssertEqual(groups[0].entries.map(\.id), ["tng:" + incoming.id, "expense:" + expense.id])
        var old = incoming
        old.id = "older"
        old.date = try XCTUnwrap(Calendar.current.date(byAdding: .day, value: -1, to: day))
        let days = LedgerTimelineItem.grouped(expenses: [expense], transfers: [old, incoming])
        XCTAssertEqual(days.count, 2)
        XCTAssertGreaterThan(days[0].date, days[1].date)
    }
}

final class FeedbackPresentationTests: XCTestCase {
    func testOnlyTopPresentationShowsSaveAndUndoFeedback() {
        var owners = FeedbackPresentationOwners()
        let detail = UUID(), nested = UUID()
        XCTAssertTrue(owners.isVisible(nil))
        owners.present(detail)
        owners.present(detail)
        XCTAssertEqual(owners.modals.count, 1)
        XCTAssertFalse(owners.isVisible(nil))
        XCTAssertTrue(owners.isVisible(detail))
        owners.present(nested)
        XCTAssertFalse(owners.isVisible(detail))
        XCTAssertTrue(owners.isVisible(nested))
        owners.dismiss(nested)
        XCTAssertTrue(owners.isVisible(detail))
        owners.dismiss(detail)
        XCTAssertTrue(owners.isVisible(nil))
        XCTAssertFalse(owners.isVisible(detail))
    }
    func testDismissalOfUnderlyingModalDoesNotStealOwnership() {
        var owners = FeedbackPresentationOwners()
        let first = UUID(), second = UUID()
        owners.present(first); owners.present(second)
        owners.dismiss(first)
        XCTAssertFalse(owners.isVisible(nil))
        XCTAssertTrue(owners.isVisible(second))
    }
}

final class BankNotificationTests: XCTestCase {
    func testRFIDPassesThroughFinancialNotificationRouter() throws {
        let body = "RM 2.21 was deducted via RFID for toll payment on 10-Nov-2026 16:35"
        let expected = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-11-10T08:35:00Z"))
        for title in ["", "Successful Toll Payment", "TNG eWallet"] {
            let parsed = try XCTUnwrap(parseFinancialNotification(body, title: title))
            XCTAssertEqual(parsed.kind, "payment")
            XCTAssertEqual(parsed.cents, 221)
            XCTAssertEqual(parsed.party, "RFID Toll")
            XCTAssertEqual(parsed.sourceBank, "TNG")
            XCTAssertEqual(parsed.transactionDate, expected)
        }
        XCTAssertNil(parseFinancialNotification(body.replacingOccurrences(of: "10-Nov", with: "31-Feb")))
        XCTAssertNil(parseFinancialNotification(body + " Transaction failed."))
        XCTAssertNil(parseFinancialNotification(body + " Balance RM 50.00."))
        XCTAssertNil(parseFinancialNotification(body, sourceApp: "RHB"))
        XCTAssertEqual(notificationChannel("You have paid RM 2.21 to SHOP via RHB")?.name, "RHB")
        var ledger = Ledger()
        _ = try ledger.receiveTNG(body: body, date: expected, eventID: "rfid-router-test", now: expected)
        XCTAssertEqual(ledger.expenses.count, 1)
        XCTAssertEqual(ledger.expenses.first?.cents, 221)
        XCTAssertEqual(ledger.expenses.first?.date, expected)
        XCTAssertEqual(ledger.expenses.first?.source, "TNG")
        XCTAssertEqual(ledger.expenses.first?.merchant, "RFID Toll")
        _ = try ledger.receiveTNG(body: body, date: expected, eventID: "rfid-router-test", now: expected)
        XCTAssertEqual(ledger.expenses.count, 1)
        _ = try ledger.validated()
    }

    func testOnlineBankingPaymentWithInlineDate() throws {
        let title = "Payment Successful"
        let body = "Your payment of MYR 7.00 to TEST RECIPIENT on 9/11/2026 was successful."
        let expected = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-11-08T16:00:00Z"))
        for source in [String?.none, "RHB"] {
            let parsed = try XCTUnwrap(parseFinancialNotification(body, title: title, sourceApp: source))
            XCTAssertEqual(parsed.kind, "payment")
            XCTAssertEqual(parsed.cents, 700)
            XCTAssertEqual(parsed.party, "TEST RECIPIENT")
            XCTAssertEqual(parsed.transactionDate, expected)
            XCTAssertEqual(parsed.sourceBank, source ?? "银行 / TNG")
        }
        for invalid in [
            body.replacingOccurrences(of: "9/11/2026", with: "31/02/2026"),
            body.replacingOccurrences(of: "successful", with: "failed"),
            body.replacingOccurrences(of: "MYR", with: "USD"),
            body.replacingOccurrences(of: "7.00", with: "7.001"),
            body + " Balance MYR 100.00."
        ] { XCTAssertNil(parseFinancialNotification(invalid, title: title, sourceApp: "RHB")) }
        var ledger = Ledger()
        let received = expected.addingTimeInterval(86400)
        _ = try ledger.receiveTNG(body: body, title: title, date: received, eventID: "rhb-online-test", now: received, sourceApp: "RHB")
        XCTAssertEqual(ledger.expenses.count, 1)
        XCTAssertEqual(ledger.expenses.first?.cents, 700)
        XCTAssertEqual(ledger.expenses.first?.merchant, "TEST RECIPIENT")
        XCTAssertEqual(ledger.expenses.first?.source, "RHB")
        XCTAssertEqual(ledger.expenses.first?.date, expected)
        _ = try ledger.receiveTNG(body: body, title: title, date: received, eventID: "rhb-online-test", now: received, sourceApp: "RHB")
        XCTAssertEqual(ledger.expenses.count, 1)
        _ = try ledger.validated()
    }

    func testMaybankObservedDebitCardPurchase() throws {
        let title = "Maybank2u: Card Transaction"
        // Synthetic card suffix; preserve the observed wording and whitespace.
        let body = "You've just spent RM 5.20 at AEON BIG-JAYA  ONE with your Maybank Debit Card MasterCard ending 1234. View your receipt now."
        for heading in [title, ""] {
            for currency in ["RM", "MYR"] {
                let input = body.replacingOccurrences(of: "RM", with: currency)
                let parsed = try XCTUnwrap(parseFinancialNotification(input, title: heading))
                XCTAssertEqual(parsed.kind, "payment")
                XCTAssertEqual(parsed.cents, 520)
                XCTAssertEqual(parsed.party, "AEON BIG-JAYA ONE")
                XCTAssertEqual(parsed.sourceBank, "Maybank")
                XCTAssertEqual(parsed.accountSuffix, "1234")
                XCTAssertNil(parsed.transactionDate)
            }
        }
        for invalid in [
            body.replacingOccurrences(of: "spent", with: "received"),
            body.replacingOccurrences(of: "5.20", with: "-5.20"),
            body.replacingOccurrences(of: "5.20", with: "5.201"),
            body.replacingOccurrences(of: "RM", with: "USD"),
            body + " Transaction declined.",
            body + " Balance RM 100.00."
        ] {
            XCTAssertNil(parseFinancialNotification(invalid, title: title))
        }
        XCTAssertNil(parseFinancialNotification(body, title: "Promotion"))
        var ledger = Ledger()
        let now = Date(timeIntervalSince1970: 1794371760)
        _ = try ledger.receiveTNG(body: body, title: title, date: now, eventID: "maybank-card-test", now: now)
        XCTAssertEqual(ledger.expenses.count, 1)
        XCTAssertEqual(ledger.expenses.first?.cents, 520)
        XCTAssertEqual(ledger.expenses.first?.merchant, "AEON BIG-JAYA ONE")
        XCTAssertEqual(ledger.expenses.first?.source, "Maybank")
        _ = try ledger.receiveTNG(body: body, title: title, date: now, eventID: "maybank-card-test", now: now)
        XCTAssertEqual(ledger.expenses.count, 1)
        _ = try ledger.validated()
    }

    private let samples: [(String, String, String, String, String, Bool)] = [
        ("Maybank", "Maybank2u: Funds Received", "You've just received RM 0.01 in your account ending ***1234. REF: TESTIN001", "incoming", "", true),
        ("Maybank", "Maybank2u: Transfer", "DuitNow of RM 0.01 to TEST PERSON. Mobile Number : ****5678. REF: TESTOUT001", "transfer", "TEST PERSON", true),
        ("Hong Leong", "Transaction Notice", "HLB: You have received a transfer of RM0.01 into your bank account ending 1234 @01/10/2026 22:44:38", "incoming", "", false),
        ("Hong Leong", "Transaction Notice", "Your transfer of RM0.01 to TEST PERSON is SUCCESSFUL.", "transfer", "TEST PERSON", true),
        ("AmBank", "AmOnline", "AmBank/AmBank Islamic: TEST PERSON transferred MYR0.01 to your current/savings account ***1234 on 01/10/26 22:48", "incoming", "TEST PERSON", false),
        ("AmBank", "AmOnline", "AmBank: RM0.01 DuitNow Transfer to ***5678/TEST PERSON on 01/10/2026 22:46. For queries call AmBank.", "transfer", "TEST PERSON", false),
        ("Ryt Bank", "Your money is in!", "You've received RM0.01 from TEST PERSON on 1/10/2026, 10:55 PM (GMT+8).", "incoming", "TEST PERSON", false),
        ("Ryt Bank", "Nice! Transfer settled!", "You've sent RM0.01 to TEST PERSON on 1/10/2026, 10:54 PM (GMT+8) using your Main Account.", "transfer", "TEST PERSON", false),
        ("RHB", "Funds Received", "You've received MYR 0.01 to your account 1234 on 2026-10-01 22:52:31.", "incoming", "", false)
    ]
    func testNineObservedTemplatesWithAndWithoutTitles() throws {
        for (bank, title, body, kind, party, fallback) in samples {
            for heading in [title, ""] {
                let parsed = try XCTUnwrap(parseFinancialNotification(body, title: heading), bank)
                XCTAssertEqual(parsed.sourceBank, bank)
                XCTAssertEqual(parsed.kind, kind)
                XCTAssertEqual(parsed.cents, 1)
                XCTAssertEqual(parsed.party, party)
                XCTAssertEqual(parsed.transactionDate == nil, fallback)
            }
            XCTAssertNil(parseFinancialNotification(body, title: "Promotion"))
            XCTAssertNil(parseFinancialNotification("Offer: " + body, title: title))
            XCTAssertNil(parseFinancialNotification(body.replacingOccurrences(of: "0.01", with: "-0.01"), title: title))
            XCTAssertNil(parseFinancialNotification(body.replacingOccurrences(of: "0.01", with: "0.001"), title: title))
        }
    }
    func testDatesUseMalaysiaTimezoneAndRejectInvalidDates() throws {
        let expected = ISO8601DateFormatter().date(from: "2026-10-01T14:55:00Z")
        XCTAssertEqual(parseFinancialNotification(samples[6].2)?.transactionDate, expected)
        XCTAssertNil(parseFinancialNotification(samples[6].2.replacingOccurrences(of: "1/10/2026", with: "31/02/2026")))
        XCTAssertNil(parseFinancialNotification(samples[3].2.replacingOccurrences(of: "SUCCESSFUL", with: "FAILED")))
        XCTAssertNil(parseFinancialNotification("You've sent MYR 0.01 to FRIEND.", title: "Funds Received"))
    }
    func testPersistenceAndSourceScopedDeduplication() throws {
        var ledger = Ledger()
        let now = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-10-01T15:00:00Z"))
        for (_, title, body, _, _, _) in samples {
            _ = try ledger.receiveTNG(body: body, title: title, date: now, eventID: nil, now: now)
        }
        XCTAssertEqual(ledger.tngNotices.count, 9)
        XCTAssertTrue(ledger.expenses.isEmpty)
        XCTAssertFalse(ledger.tngNotices.contains { $0.possibleDuplicate })
        XCTAssertTrue(ledger.tngNotices[0].usesReceivedDate)
        XCTAssertFalse(ledger.tngNotices[2].usesReceivedDate)
        _ = try ledger.receiveTNG(body: samples[0].2, title: samples[0].1, date: now, eventID: nil, now: now)
        XCTAssertEqual(ledger.tngNotices.count, 9)
        let decoded = try JSONDecoder().decode(Ledger.self, from: JSONEncoder().encode(ledger.validated()))
        XCTAssertEqual(decoded.tngNotices, ledger.tngNotices)
        let outgoing = ledger.tngNotices[1]
        try ledger.confirmTNGExpense(id: outgoing.id, merchant: "TEST PERSON", cents: 1, date: now, category: "其他")
        XCTAssertEqual(ledger.expenses.first?.source, "Maybank")
        XCTAssertFalse(ledger.ledgerTNGTransfers(in: now).contains { $0.id == outgoing.id })
    }
    func testLegacyTNGDecodesAndStillRecords() throws {
        var ledger = Ledger()
        _ = try ledger.receiveTNG(body: "You have paid RM1.00 for Shop.", date: nil, eventID: "legacy")
        let encoded = try JSONEncoder().encode(ledger)
        let decoded = try JSONDecoder().decode(Ledger.self, from: encoded)
        XCTAssertEqual(decoded.tngNotices.first?.provider, "TNG")
        XCTAssertEqual(decoded.expenses.first?.source, "TNG")
    }
}

final class AutomaticRecordDeletionTests: XCTestCase {
    func testDeleteIncomingPreservesOtherBankAndUndoKeepsNewWrites() throws {
        var ledger = Ledger()
        _ = try ledger.receiveTNG(body: "You've just received RM 0.01 in your account ending ***1234. REF: DELETE001", title: "Maybank2u: Funds Received", date: nil, eventID: nil)
        _ = try ledger.receiveTNG(body: "Your transfer of RM0.01 to TEST PERSON is SUCCESSFUL.", title: "Transaction Notice", date: nil, eventID: nil)
        let original = ledger.tngNotices
        let markers = ledger.seenEvents
        let deleted = try ledger.deleteAutomaticRecord(original[0])
        XCTAssertEqual(ledger.tngNotices, [original[1]])
        XCTAssertEqual(ledger.seenEvents, markers)
        let newEntry = Expense(merchant: "New", cents: 100)
        ledger.expenses.append(newEntry)
        try ledger.restoreDeletedRecords([deleted])
        XCTAssertEqual(Set(ledger.tngNotices.map(\.id)), Set(original.map(\.id)))
        XCTAssertEqual(ledger.expenses, [newEntry])
        XCTAssertThrowsError(try ledger.restoreDeletedRecords([deleted]))
    }
    func testDeletingExpenseAlsoRemovesItsNoticeAndRestoresBoth() throws {
        var ledger = Ledger()
        _ = try ledger.receiveTNG(body: "You have paid RM1.00 for Shop.", date: nil, eventID: "delete-payment")
        let entry = try XCTUnwrap(ledger.expenses.first)
        let notice = try XCTUnwrap(ledger.tngNotices.first)
        let deletion = try ledger.deleteLedgerExpense(entry)
        XCTAssertTrue(ledger.expenses.isEmpty)
        XCTAssertTrue(ledger.tngNotices.isEmpty)
        try ledger.restoreDeletedRecords([deletion])
        XCTAssertEqual(ledger.expenses, [entry])
        XCTAssertEqual(ledger.tngNotices, [notice])
        let second = try ledger.deleteAutomaticRecord(notice)
        XCTAssertTrue(ledger.expenses.isEmpty)
        try ledger.restoreDeletedRecords([second])
        XCTAssertEqual(ledger.expenses, [entry])
    }
    func testDeletingReceiptReversesOnlyItsRepaymentAndUndoChecksConflicts() throws {
        var ledger = Ledger(expenses: [Expense(merchant: "Dinner", cents: 1000, shares: [Share(name: "Amy", cents: 500, repayments: [Repayment(cents: 50)])])])
        _ = try ledger.receiveTNG(body: "You've just received RM 1.00 in your account ending ***1234. REF: REPAY001", title: "Maybank2u: Funds Received", date: nil, eventID: nil)
        let id = try XCTUnwrap(ledger.tngNotices.first?.id)
        try ledger.resolveTNGIncoming(id: id, purpose: "repayment", friend: "Amy", date: Date())
        let before = ledger.expenses
        let notice = try XCTUnwrap(ledger.tngNotices.first)
        let deletion = try ledger.deleteAutomaticRecord(notice)
        XCTAssertEqual(ledger.expenses[0].shares[0].repaid, 50)
        var conflict = ledger
        conflict.expenses[0].merchant = "Changed"
        XCTAssertThrowsError(try conflict.restoreDeletedRecords([deletion]))
        XCTAssertTrue(conflict.tngNotices.isEmpty)
        XCTAssertEqual(conflict.expenses[0].merchant, "Changed")
        let expenseDeletion = try ledger.deleteLedgerExpense(ledger.expenses[0])
        try ledger.restoreDeletedRecords([deletion, expenseDeletion])
        XCTAssertEqual(ledger.expenses, before)
        XCTAssertEqual(ledger.tngNotices, [notice])
    }
}


final class ConsecutiveDeletionTests: XCTestCase {
    func testConsecutiveAutomaticDeletesAndBatchUndoPreserveNewTransactions() throws {
        var ledger = Ledger()
        for index in 0..<10 {
            _ = try ledger.receiveTNG(body: "You've just received RM 0.01 in your account ending ***1234. REF: MULTI\(index)", title: "Maybank2u: Funds Received", date: nil, eventID: nil)
        }
        let originals = ledger.tngNotices
        var undo: [DeletedLedgerRecord] = []
        for original in originals {
            undo.append(try ledger.deleteAutomaticRecord(original))
            XCTAssertFalse(ledger.tngNotices.contains { $0.id == original.id })
        }
        XCTAssertTrue(ledger.tngNotices.isEmpty)
        _ = try ledger.receiveTNG(body: "Your transfer of RM0.01 to NEW PERSON is SUCCESSFUL.", title: "Transaction Notice", date: nil, eventID: nil)
        let newID = try XCTUnwrap(ledger.tngNotices.first?.id)
        try ledger.restoreDeletedRecords(undo)
        XCTAssertEqual(ledger.tngNotices.count, 11)
        XCTAssertEqual(Set(ledger.tngNotices.map(\.id)), Set(originals.map(\.id) + [newID]))
    }
}

final class NotificationBuild58Tests: XCTestCase {
    func testDuitNowAndRFID() throws {
        let paid = try XCTUnwrap(parseTNG("You have paid RM40.00 to JENG PAN MEE.", title: "DuitNow Payment"))
        XCTAssertEqual(paid.cents, 4000)
        XCTAssertEqual(paid.party, "JENG PAN MEE")
        let toll = try XCTUnwrap(parseTNG("RM10.58 was deducted via RFID for toll payment on 04-Oct-2026 17:24", title: "Successful Toll Payment"))
        XCTAssertEqual(toll.cents, 1058)
        XCTAssertEqual(toll.transactionDate, ISO8601DateFormatter().date(from: "2026-10-04T09:24:00Z"))
        XCTAssertNil(parseTNG("RM10.58 was deducted via RFID for toll payment on 31-Feb-2026 17:24", title: "Successful Toll Payment"))
    }
    func testUnknownRetainedAndRoundTrip() throws {
        var ledger = Ledger()
        _ = try ledger.receiveTNG(body: "Purchase alert MYR 12.00 NEW SHOP", title: "HLB Transaction", date: nil, eventID: nil)
        XCTAssertEqual(ledger.expenses.count, 0)
        XCTAssertEqual(ledger.tngNotices.first?.kind, "unknown")
        XCTAssertEqual(ledger.tngNotices.first?.provider, "Hong Leong")
        let copy = try JSONDecoder().decode(Ledger.self, from: JSONEncoder().encode(ledger))
        XCTAssertEqual(copy.tngNotices.first?.body, ledger.tngNotices.first?.body)
        XCTAssertNotNil(copy.tngNotices.first?.reviewReason)
    }
    func testPromotionsAndFailuresDoNotEnterReview() {
        XCTAssertFalse(shouldReviewFinancialNotification("Payment failed RM40.00", title: "Payment"))
        XCTAssertFalse(shouldReviewFinancialNotification("Offer: pay RM40.00", title: "Promotion"))
        XCTAssertFalse(shouldReviewFinancialNotification("Your OTP is 123456", title: "TNG"))
        XCTAssertTrue(shouldReviewFinancialNotification("Refund RM40.00 credited", title: "Refund"))
    }
}

final class NotificationDuplicateScopeTests: XCTestCase {
    func testTheSamePaymentFromAnotherSourceIsJoined() throws {
        var ledger = Ledger()
        let now = Date()
        ledger.expenses.append(Expense(merchant: "JENG PAN MEE", cents: 4000, date: now, category: "餐饮", source: "Apple Pay"))
        _ = try ledger.receiveTNG(body: "You have paid RM40.00 to JENG PAN MEE.", title: "DuitNow Payment", date: now.addingTimeInterval(30), eventID: nil)
        XCTAssertEqual(ledger.expenses.count, 1)
        XCTAssertEqual(ledger.tngNotices.first?.status, "ignored")
        XCTAssertEqual(ledger.tngNotices.first?.resolution, "duplicate")
        _ = try ledger.validated()
    }
    func testDifferentMerchantOrLaterPaymentIsRecorded() throws {
        for (merchant, delay) in [("OTHER SHOP", 30.0), ("JENG PAN MEE", 180.0)] {
            var ledger = Ledger()
            let now = Date()
            ledger.expenses.append(Expense(merchant: merchant, cents: 4000, date: now, category: "餐饮", source: "Apple Pay"))
            _ = try ledger.receiveTNG(body: "You have paid RM40.00 to JENG PAN MEE.", title: "DuitNow Payment", date: now.addingTimeInterval(delay), eventID: nil)
            XCTAssertEqual(ledger.expenses.count, 2)
            XCTAssertEqual(ledger.tngNotices.first?.possibleDuplicate, false)
            _ = try ledger.validated()
        }
    }
    func testUnknownNoticeDoesNotRequireParsedTransaction() throws {
        var ledger = Ledger()
        _ = try ledger.receiveTNG(body: "Purchase alert MYR 12.00 NEW SHOP", title: "HLB Transaction", date: nil, eventID: nil)
        XCTAssertEqual(ledger.tngNotices.count, 1)
        XCTAssertEqual(ledger.tngNotices[0].kind, "unknown")
        XCTAssertTrue(ledger.expenses.isEmpty)
        _ = try ledger.validated()
    }
}

final class AutomaticCategoryNotificationTests: XCTestCase {
    func testDescriptionClassification() {
        XCTAssertEqual(guessCategory("JENG PAN MEE"), "餐饮")
        XCTAssertEqual(guessCategory("RFID Toll"), "交通")
        XCTAssertEqual(guessCategory("Maxis Broadband Sdn Bhd"), "账单")
        XCTAssertEqual(guessCategory("ABC SDN BHD", description: "Payment for electricity bill"), "账单")
        XCTAssertEqual(guessCategory("ABC", description: "GrabFood order"), "餐饮")
        XCTAssertEqual(guessCategory("SHELLFISH"), "其他")
        XCTAssertEqual(guessCategory("Unknown merchant"), "其他")
    }
    func testApplePayDescriptionAndUserRule() throws {
        var ledger = Ledger()
        let now = Date()
        _ = try ledger.addPayment(amount: 12, merchant: "ABC", currency: "MYR", date: now, eventID: "description-1", description: "broadband bill")
        XCTAssertEqual(ledger.expenses.last?.category, "账单")
        XCTAssertEqual(ledger.expenses.last?.receiptSummary, "broadband bill")
        ledger.merchantCategories[friendKey("ABC")] = "购物"
        _ = try ledger.addPayment(amount: 13, merchant: "ABC", currency: "MYR", date: now, eventID: "description-2", description: "broadband bill")
        XCTAssertEqual(ledger.expenses.last?.category, "账单", "Specific item descriptions override broad merchant defaults")
        _ = try ledger.addPayment(amount: 14, merchant: "ABC", currency: "MYR", date: now, eventID: "description-3")
        XCTAssertEqual(ledger.expenses.last?.category, "购物", "No item description uses the saved correction")
        _ = try ledger.validated()
    }
    func testTNGResultContainsPersistedCategoryAndAmount() throws {
        var ledger = Ledger()
        let result = try ledger.processTNGNotification(body: "You have paid RM40.00 to JENG PAN MEE.", title: "DuitNow Payment", date: Date(), eventID: "category-1")
        XCTAssertTrue(result.accepted)
        XCTAssertEqual(ledger.expenses.last?.category, "餐饮")
        XCTAssertTrue(result.message.contains("RM 40.00"))
        XCTAssertTrue(result.message.contains("JENG PAN MEE"))
        XCTAssertTrue(result.message.contains(categoryLabel("餐饮")))
        XCTAssertTrue(result.message.contains("TNG"))
    }
    func testBankTransferDoesNotBecomeExpenseFromBillDescription() throws {
        var ledger = Ledger()
        let result = try ledger.processTNGNotification(body: "Your transfer of RM40.00 to MAXIS BROADBAND is SUCCESSFUL.", title: "Transaction Notice", date: Date(), eventID: "bill-transfer")
        XCTAssertTrue(result.accepted)
        XCTAssertTrue(ledger.expenses.isEmpty)
        XCTAssertEqual(ledger.tngNotices.last?.kind, "transfer")
        XCTAssertTrue(result.message.contains("Hong Leong"))
        XCTAssertTrue(result.message.contains(categoryLabel("账单")))
    }
}

final class AutomationWorkflowTests: XCTestCase {
    private func unknown(_ text: String, in ledger: inout Ledger, date: Date) throws -> String {
        _ = try ledger.receiveTNG(body: text, title: "Transaction", date: date, eventID: nil)
        return try XCTUnwrap(ledger.tngNotices.last?.id)
    }
    func testReferenceDistinguishesConsecutiveRealPayments() throws {
        var ledger = Ledger(); let now = Date()
        let text = "You have paid RM40.00 to JENG PAN MEE."
        _ = try ledger.receiveTNG(body: text, title: "DuitNow Payment", date: now, eventID: "order-111")
        _ = try ledger.receiveTNG(body: text, title: "DuitNow Payment", date: now.addingTimeInterval(10), eventID: "order-222")
        XCTAssertEqual(ledger.expenses.count, 2)
        _ = try ledger.receiveTNG(body: text, title: "DuitNow Payment", date: now.addingTimeInterval(20), eventID: "order-222")
        XCTAssertEqual(ledger.expenses.count, 2)
    }
    func testReverseArrivalAndMerchantNormalization() throws {
        var ledger = Ledger(); let now = Date()
        _ = try ledger.receiveTNG(body: "You have paid RM40.00 for Cafe Sdn. Bhd..", title: "Payment", date: now, eventID: nil)
        XCTAssertFalse(try ledger.addPayment(amount: 40, merchant: "CAFE", currency: "MYR", date: now, eventID: "apple-reverse"))
        XCTAssertEqual(ledger.expenses.count, 1)
        let pending = try XCTUnwrap(ledger.tngNotices.last)
        XCTAssertEqual(pending.provider, "Apple Pay")
        XCTAssertTrue(pending.possibleDuplicate)
        XCTAssertEqual(pending.relatedRecordID, ledger.expenses[0].id)
        XCTAssertEqual(ledger.tngNotices.last?.resolution, "duplicate")
        _ = try ledger.validated()
    }
    func testRefundAssociatesOnceAndUndoRestoresTotals() throws {
        var ledger = Ledger(); let now = Date().addingTimeInterval(-60)
        ledger.expenses = [Expense(merchant: "Shop", cents: 5000, date: now.addingTimeInterval(-86400))]
        let id = try unknown("Refund RM10.00 credited", in: &ledger, date: now)
        XCTAssertEqual(ledger.tngNotices.last?.cents, 1000)
        try ledger.resolveNotice(id: id, purpose: "refund", party: "Shop", cents: 1000, date: now, relatedID: ledger.expenses[0].id)
        XCTAssertEqual(ledger.expenses[0].refunded, 1000)
        XCTAssertThrowsError(try ledger.resolveNotice(id: id, purpose: "refund", party: "Shop", cents: 1000, date: now, relatedID: ledger.expenses[0].id))
        try ledger.reopenResolvedNotice(id: id)
        XCTAssertEqual(ledger.expenses[0].refunded, 0)
        XCTAssertEqual(ledger.tngNotices.last?.status, "pending")
    }
    func testExcessRefundLeavesLedgerUnchanged() throws {
        var ledger = Ledger(); let now = Date().addingTimeInterval(-60)
        ledger.expenses = [Expense(merchant: "Shop", cents: 1000, date: now.addingTimeInterval(-100))]
        let id = try unknown("Refund RM20.00 credited", in: &ledger, date: now)
        let before = try LocalStore.encode(ledger)
        XCTAssertThrowsError(try ledger.resolveNotice(id: id, purpose: "refund", party: "Shop", cents: 2000, date: now, relatedID: ledger.expenses[0].id))
        XCTAssertEqual(try LocalStore.encode(ledger), before)
    }
    func testRechargePairExcludedAndUndoReopensBoth() throws {
        var ledger = Ledger(); let now = Date().addingTimeInterval(-60)
        let bank = try unknown("Bank transfer RM50.00 to wallet", in: &ledger, date: now)
        let wallet = try unknown("Reload successful RM50.00", in: &ledger, date: now)
        try ledger.resolveNotice(id: wallet, purpose: "ownTransfer", party: "My TNG wallet", cents: 5000, date: now, relatedID: bank)
        XCTAssertTrue(ledger.expenses.isEmpty)
        XCTAssertTrue(ledger.tngNotices.allSatisfy { $0.resolution == "ownTransfer" && $0.status == "ignored" })
        try ledger.reopenResolvedNotice(id: wallet)
        XCTAssertTrue(ledger.tngNotices.allSatisfy { $0.resolution == nil && $0.status == "pending" })
    }
    func testConfirmedExpenseRemembersMerchantAndCannotReplay() throws {
        var ledger = Ledger(); let now = Date().addingTimeInterval(-60)
        let id = try unknown("Purchase RM20.00 at ABC", in: &ledger, date: now)
        try ledger.resolveNotice(id: id, purpose: "expense", party: "ABC", cents: 2000, date: now, category: "餐饮", remember: true)
        XCTAssertEqual(ledger.merchantCategories[friendKey("ABC")], "餐饮")
        XCTAssertThrowsError(try ledger.resolveNotice(id: id, purpose: "expense", party: "ABC", cents: 2000, date: now, category: "餐饮"))
        XCTAssertEqual(ledger.expenses.count, 1)
    }
    func testUnknownIncomeAndBackupRoundTrip() throws {
        var ledger = Ledger(); let now = Date().addingTimeInterval(-60)
        let id = try unknown("Salary credited RM2000.00", in: &ledger, date: now)
        try ledger.resolveNotice(id: id, purpose: "income", party: "Employer", cents: 200000, date: now)
        let restored = try LocalStore.decode(LocalStore.encode(ledger))
        XCTAssertEqual(restored.tngNotices[0].status, "income")
        XCTAssertTrue(restored.expenses.isEmpty)
    }
    func testAmountExtractionAvoidsBalancesAndMalformedNumbers() {
        XCTAssertEqual(singleNotificationAmount("Refund RM1,234.50 credited"), 123450)
        XCTAssertNil(singleNotificationAmount("RM12.00 paid, balance RM200.00"))
        XCTAssertNil(singleNotificationAmount("RM12.345"))
        XCTAssertNil(singleNotificationAmount("RM-12.00"))
        XCTAssertEqual(notificationReference("REF: TXN-12345"), "TXN-12345")
    }
    func testLogOutcomeAndNotificationTargets() throws {
        var ledger = Ledger()
        let paid = try ledger.processTNGNotification(body: "You have paid RM40.00 to JENG PAN MEE.", title: "DuitNow Payment", date: Date(), eventID: "target-1")
        XCTAssertNotNil(paid.expenseID); XCTAssertNotNil(paid.noticeID)
        XCTAssertEqual(ledger.automationEvents.first?.outcome, "saved")
        let repeated = try ledger.processTNGNotification(body: "You have paid RM40.00 to JENG PAN MEE.", title: "DuitNow Payment", date: Date(), eventID: "target-1")
        XCTAssertNil(repeated.expenseID); XCTAssertNil(repeated.noticeID)
        XCTAssertEqual(ledger.automationEvents.first?.outcome, "duplicate")
        let unknown = try ledger.processTNGNotification(body: "Purchase RM9.00 at NEW", title: "Transaction", date: nil, eventID: nil)
        XCTAssertNil(unknown.expenseID); XCTAssertNotNil(unknown.noticeID)
        XCTAssertEqual(ledger.automationEvents.first?.outcome, "pending")
    }
}

final class ItemsOnlyMigrationTests: XCTestCase {
    private let date = Date(timeIntervalSince1970: 1_700_000_000)
    private func legacyExpense() -> Expense {
        Expense(id: "old-purchase", merchant: "TNG Store", cents: 3500, date: date,
            category: "购物", source: "TNG", categoryAllocations: [
                CategoryAllocation(id: "food-part", category: "餐饮", cents: 1500),
                CategoryAllocation(id: "shopping-part", category: "购物", cents: 2000)])
    }

    func testLegacyCategoryMigrationPreservesRefundsRepaymentsAndAutomaticLink() throws {
        var old = legacyExpense()
        old.foreign = ForeignAmount(currency: "USD", minor: 1750, quote: RateQuote(value: 2, date: date, source: "Manual"))
        old.shares = [Share(id: "amy", name: "Amy", cents: 1000,
            repayments: [Repayment(id: "repayment", cents: 200, date: date.addingTimeInterval(60))], refundCents: 200)]
        old.refunds = [RefundRecord(id: "refund", cents: 600, date: date.addingTimeInterval(120), personalCents: 400, shares: ["amy": 200])]
        old.note = "Keep this note"; old.tags = ["Trip"]
        old.receiptSummary = "Original receipt"; old.transactionReference = "BANK-OLD"
        var ledger = Ledger(expenses: [old], seenEvents: ["bank-event"], postedRecurring: ["schedule-event"])
        ledger.tngNotices = [TNGNotice(id: "bank", body: "Paid RM35.00", title: "Payment", date: date,
            usesReceivedDate: false, kind: "payment", status: "recorded", cents: 3500, party: old.merchant,
            expenseID: old.id, bankReference: "BANK-OLD")]
        let migrated = try LocalStore.decode(LocalStore.encode(ledger))
        var expected = old
        expected.categoryAllocations = nil
        expected.items = [ExpenseItem(id: "food-part", name: "餐饮", cents: 1500, category: "餐饮"),
                          ExpenseItem(id: "shopping-part", name: "购物", cents: 2000, category: "购物")]
        XCTAssertEqual(migrated.expenses, [expected])
        XCTAssertEqual(migrated.tngNotices, ledger.tngNotices)
        XCTAssertEqual(migrated.seenEvents, ledger.seenEvents)
        XCTAssertEqual(migrated.postedRecurring, ledger.postedRecurring)
        XCTAssertEqual(migrated.expenses[0].paidFromMyAccount, 3500)
        XCTAssertEqual(migrated.spending(in: date), 2100)
        XCTAssertEqual(migrated.spending(in: date, category: "餐饮"), 900)
        XCTAssertEqual(migrated.spending(in: date, category: "购物"), 1200)
        XCTAssertEqual(migrated.friendDebtItems.map(\.balance), ledger.friendDebtItems.map(\.balance))
        XCTAssertEqual(migrated.friendSpending(friend: "Amy").categories, ledger.friendSpending(friend: "Amy").categories)
        XCTAssertEqual(OverviewSnapshot(ledger: migrated, month: date).categoryTotals,
                       OverviewSnapshot(ledger: ledger, month: date).categoryTotals)
    }

    func testMigratedItemsPreserveRoundingForEveryPersonalShare() throws {
        for share in 0...3 {
            let old = Expense(id: "tiny", merchant: "Three cents", cents: 3, date: date, category: "餐饮",
                shares: [Share(id: "amy", name: "Amy", cents: share)], categoryAllocations: [
                    CategoryAllocation(id: "first", category: "餐饮", cents: 1),
                    CategoryAllocation(id: "second", category: "购物", cents: 2)])
            let migrated = try Ledger(expenses: [old]).validated().expenses[0]
            XCTAssertEqual(migrated.items?.map(\.id), ["first", "second"])
            for total in 0...3 {
                XCTAssertEqual(migrated.categoryDistribution(total: total), old.categoryDistribution(total: total))
                XCTAssertEqual(migrated.categoryDistribution(total: total).values.reduce(0, +), total)
            }
            XCTAssertEqual(migrated.personalItemAmounts.values.reduce(0, +), old.personal)
        }
    }

    func testMigrationKeepsPartialAndOffsetSettlementsRM55BankLinksAndUndo() throws {
        var lunch = Expense(id: "lunch", merchant: "Lunch", cents: 6000, date: date, category: "餐饮",
            shares: [Share(id: "lunch-amy", name: "Amy", cents: 3000)], categoryAllocations: [
                CategoryAllocation(id: "lunch-food", category: "餐饮", cents: 4000),
                CategoryAllocation(id: "lunch-shopping", category: "购物", cents: 2000)])
        lunch.note = "Do not lose lunch"
        let drinks = Expense(id: "drinks", merchant: "Drinks", cents: 2000, date: date, category: "餐饮",
            shares: [Share(id: "drinks-amy", name: "Amy", cents: 1000)], categoryAllocations: [
                CategoryAllocation(id: "drinks-food", category: "餐饮", cents: 1000),
                CategoryAllocation(id: "drinks-entertainment", category: "娱乐", cents: 1000)], paidByFriend: "Amy")
        let mine = Expense(id: "mine", merchant: "Mine", cents: 1500, date: date, category: "购物",
            shares: [Share(id: "mine-amy", name: "Amy", cents: 0)], paidByFriend: "Amy")
        for payment in [0, 200, 500] {
            var old = Ledger(expenses: [lunch, drinks, mine])
            let settlementDate = date.addingTimeInterval(3600)
            let plan = try old.settlementPlan(friend: "Amy", selected: Set(old.friendDebtItems.map(\.id)), payment: payment, date: settlementDate)
            // Construct the historical audit before normalization, as an old backup did.
            old.settlements = [FriendSettlement(id: "net-settlement", friend: plan.friend, name: plan.name,
                date: plan.date, lines: plan.lines, transfer: plan.transfer, paymentNoticeID: payment == 0 ? nil : "bank")]
            if payment > 0 {
                old.tngNotices = [TNGNotice(id: "bank", body: "Payment received", title: "Incoming", date: settlementDate,
                    usesReceivedDate: false, kind: "incoming", status: "settlement", cents: payment, party: "Amy",
                    bankReference: "NET-PAYMENT", settlementID: "net-settlement")]
            }
            let beforeCategories = OverviewSnapshot(ledger: old, month: date).categoryTotals
            var migrated = try LocalStore.decode(LocalStore.encode(old))
            XCTAssertEqual(migrated.spending(in: date), 5500)
            XCTAssertEqual(OverviewSnapshot(ledger: migrated, month: date).categoryTotals, beforeCategories)
            XCTAssertEqual(migrated.friendBalances[0].owed, 500 - payment)
            XCTAssertEqual(migrated.friendBalances[0].payable, 0)
            XCTAssertEqual(migrated.settlements[0].transfer, payment)
            XCTAssertEqual(migrated.settlements[0].paymentNoticeID, payment == 0 ? nil : "bank")
            XCTAssertEqual(migrated.settlements[0].lines.map(\.before), old.settlements[0].lines.map(\.before))
            XCTAssertEqual(migrated.settlements[0].lines.map(\.applied), old.settlements[0].lines.map(\.applied))
            for line in migrated.settlements[0].lines {
                let entry = try XCTUnwrap(migrated.expenses.first { $0.id == line.expense.id })
                XCTAssertTrue(entry.sameSettlementTerms(as: line.expense))
                XCTAssertNil(line.expense.categoryAllocations)
            }
            let entries = migrated.expenses
            var refunded = migrated
            try refunded.addRefund(expenseID: "lunch", cents: 100, date: settlementDate)
            XCTAssertEqual(refunded.settlements, migrated.settlements)
            XCTAssertNoThrow(try refunded.validated())
            try migrated.undoSettlement(id: "net-settlement")
            XCTAssertEqual(migrated.expenses, entries)
            XCTAssertEqual(migrated.friendBalances[0].owed, 3000)
            XCTAssertEqual(migrated.friendBalances[0].payable, 2500)
            XCTAssertEqual(migrated.tngNotices.count, payment == 0 ? 0 : 1)
            if payment > 0 { XCTAssertEqual(migrated.tngNotices[0].status, "pending") }
            XCTAssertEqual(migrated.spending(in: date), 5500)
            XCTAssertEqual(migrated.expenses[1].purchaseDisplayCents, 1000)
            XCTAssertEqual(migrated.expenses[1].paidFromMyAccount, 0)
        }
    }

    func testVoidedSettlementAndConvertedPaymentAuditsMigrateWithoutExtraSpending() throws {
        var old = Ledger(expenses: [Expense(id: "live", merchant: "Live", cents: 1000, date: date,
            shares: [Share(id: "amy", name: "Amy", cents: 1000)])])
        let plan = try old.settlementPlan(friend: "Amy", selected: Set(old.friendDebtItems.map(\.id)), payment: 1000, date: date)
        var archived = plan.lines[0].expense
        archived.categoryAllocations = [CategoryAllocation(id: "a", category: "餐饮", cents: 600),
                                       CategoryAllocation(id: "b", category: "购物", cents: 400)]
        let archivedLine = SettlementLine(expense: archived, shareID: plan.lines[0].shareID, before: 1000, applied: 1000)
        old.settlements = [FriendSettlement(id: "voided", friend: plan.friend, name: plan.name, date: date,
            lines: [archivedLine], transfer: 1000, voidedAt: date.addingTimeInterval(60), convertedPayment: legacyExpense())]
        let migrated = try LocalStore.decode(LocalStore.encode(old))
        XCTAssertEqual(migrated.expenses, old.expenses)
        XCTAssertEqual(migrated.spending(in: date), old.spending(in: date))
        XCTAssertFalse(migrated.settlements[0].active)
        XCTAssertEqual(migrated.settlements[0].voidedAt, old.settlements[0].voidedAt)
        XCTAssertEqual(migrated.settlements[0].lines[0].expense.items?.map(\.cents), [600, 400])
        XCTAssertNil(migrated.settlements[0].lines[0].expense.categoryAllocations)
        XCTAssertEqual(migrated.settlements[0].convertedPayment?.items?.map(\.cents), [1500, 2000])
        XCTAssertEqual(migrated.settlements[0].convertedPayment?.id, "old-purchase")
    }

    func testAllBackupVersionsMigrateCustomCategoriesAndRemainIdempotent() throws {
        var old = legacyExpense()
        let custom = CustomCategory(name: "Household")
        old.categoryAllocations?[1].category = custom.name
        var ledger = Ledger(expenses: [old]); ledger.customCategories = [custom]
        let data = try LocalStore.encode(ledger)
        for version in 1...6 {
            var object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
            object["version"] = version
            let restored = try LocalStore.decode(JSONSerialization.data(withJSONObject: object))
            XCTAssertEqual(restored.version, 6)
            XCTAssertEqual(restored.expenses[0].items?.map(\.category), ["餐饮", "Household"])
            XCTAssertEqual(restored.spending(in: date, category: "Household"), 2000)
            let exported = try LocalStore.exportData(restored)
            let again = try LocalStore.decode(exported)
            XCTAssertEqual(again.expenses, restored.expenses)
            XCTAssertEqual(try again.validated().expenses, restored.expenses)
            let saved = try XCTUnwrap(JSONSerialization.jsonObject(with: exported) as? [String: Any])
            let entries = try XCTUnwrap(saved["expenses"] as? [[String: Any]])
            XCTAssertNil(entries[0]["categoryAllocations"])
            XCTAssertEqual((entries[0]["items"] as? [[String: Any]])?.count, 2)
        }
        let existing = Expense(id: "itemized", merchant: "Already items", cents: 3500, date: date,
            items: [ExpenseItem(id: "real-lunch", name: "Lunch", cents: 1500, category: "餐饮"),
                    ExpenseItem(id: "real-dinner", name: "Dinner", cents: 2000, category: "餐饮")])
        XCTAssertEqual(try Ledger(expenses: [existing]).validated().expenses, [existing])
    }

    func testStorageMigrationPreservesRawFileUntilSaveAndRejectsCorruptRestore() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent("ledger.json")
        let old = Ledger(expenses: [legacyExpense()])
        let raw = try LocalStore.encode(old)
        try raw.write(to: file)
        let store = LocalStore(folder: folder)
        let visible = try store.read()
        XCTAssertNil(visible.expenses[0].categoryAllocations)
        XCTAssertEqual(visible.expenses[0].items?.count, 2)
        XCTAssertEqual(try Data(contentsOf: file), raw, "Reading migration must not overwrite the original file")
        try store.change { $0.expenses[0].note = "Saved note" }
        let saved = try store.read()
        XCTAssertEqual(saved.spending(in: date), 3500)
        XCTAssertEqual(saved.expenses[0].category, "购物", "Migration must retain the parent category, even when it is not the first split")
        XCTAssertEqual(saved.expenses[0].note, "Saved note")
        XCTAssertEqual(saved.expenses[0].items, visible.expenses[0].items)
        let bytes = try Data(contentsOf: file)
        var corrupt = old; corrupt.expenses[0].categoryAllocations?[0].cents += 1
        XCTAssertThrowsError(try store.restore(LocalStore.encode(corrupt)))
        XCTAssertEqual(try Data(contentsOf: file), bytes)
        let backups = try store.backups()
        XCTAssertFalse(backups.isEmpty)
        XCTAssertEqual(try LocalStore.decode(Data(contentsOf: XCTUnwrap(backups.first))).spending(in: date), 3500)
    }

    func testOversizedLegacyAllocationIDsBecomeStableValidItemIDs() throws {
        var old = legacyExpense()
        old.categoryAllocations?[0].id = String(repeating: "old-id", count: 100)
        let data = try LocalStore.encode(Ledger(expenses: [old]))
        let first = try LocalStore.decode(data).expenses[0]
        let second = try LocalStore.decode(data).expenses[0]
        XCTAssertEqual(first.items, second.items)
        XCTAssertTrue(first.items?.allSatisfy { $0.id.count <= 200 } == true)
        XCTAssertEqual(first.items?[1].id, "shopping-part")
        XCTAssertEqual(first.categoryDistribution(total: first.personal), old.categoryDistribution(total: old.personal))
    }
}

final class BookkeepingBuild62Tests: XCTestCase {
    private func splitExpense() -> Expense {
        Expense(merchant: "Supermarket", cents: 10000, category: "餐饮", categoryAllocations: [CategoryAllocation(category: "餐饮", cents: 7000), CategoryAllocation(category: "购物", cents: 3000)])
    }
    func testCategorySplitTotalsAndRefundProportions() throws {
        var ledger = Ledger(); var expense = splitExpense()
        expense.date = Date().addingTimeInterval(-3600)
        expense.shares = [Share(name: "Friend", cents: 4000)]
        ledger.expenses = [expense]
        XCTAssertEqual(ledger.spending(in: expense.date, category: "餐饮"), 4200)
        XCTAssertEqual(ledger.spending(in: expense.date, category: "购物"), 1800)
        XCTAssertEqual(ledger.spending(in: expense.date), 6000)
        try ledger.addRefund(expenseID: expense.id, cents: 1000, date: Date())
        XCTAssertEqual(ledger.spending(in: expense.date), 5400)
        XCTAssertEqual(ledger.expenses[0].categoryDistribution(total: ledger.expenses[0].personal).values.reduce(0, +), 5400)
        XCTAssertEqual(ledger.friendSpending(friend: "Friend").categories.values.reduce(0, +), 3600)
        _ = try ledger.validated()
    }
    func testSplitRoundingPreservesEveryCentAndRejectsBadSum() throws {
        var e = Expense(merchant: "Test", cents: 3, category: "餐饮", shares: [Share(name: "A", cents: 1)], categoryAllocations: [CategoryAllocation(category: "餐饮", cents: 1), CategoryAllocation(category: "购物", cents: 2)])
        XCTAssertEqual(e.categoryDistribution(total: e.personal).values.reduce(0, +), 2)
        var ledger = Ledger(expenses: [e]); _ = try ledger.validated()
        e.categoryAllocations?[0].cents = 2; ledger.expenses = [e]
        XCTAssertThrowsError(try ledger.validated())
        ledger.expenses = [splitExpense()]; ledger.expenses[0].categoryAllocations?[1].category = "餐饮"
        XCTAssertThrowsError(try ledger.validated())
    }
    func testCustomCategoryRenameUpdatesAllocations() throws {
        var ledger = Ledger(); let custom = CustomCategory(name: "日用品")
        try ledger.saveCategory(custom)
        var expense = splitExpense(); expense.categoryAllocations?[1].category = custom.name; ledger.expenses = [expense]
        XCTAssertThrowsError(try ledger.deleteCategory(custom.id))
        var renamed = custom; renamed.name = "家庭用品"; try ledger.saveCategory(renamed)
        XCTAssertEqual(ledger.expenses[0].categoryAllocations?[1].category, "家庭用品")
        _ = try ledger.validated()
    }
    func testTagsNotesAndSplitSearch() throws {
        var ledger = Ledger()
        var e = splitExpense(); e.note = "Family lunch"; e.tags = normalizedExpenseTags("槟城旅行, 家庭,槟城旅行")
        ledger.expenses = [e]
        XCTAssertEqual(e.tags?.count, 2)
        var filter = LedgerFilter(); filter.category = "购物"
        XCTAssertEqual(try ledger.filteredEntries(in: e.date, search: "槟城", filter: filter).count, 1)
        XCTAssertEqual(try ledger.filteredEntries(in: e.date, search: "family lunch", filter: filter).count, 1)
        // The existing ISO-8601 backup format stores whole seconds, while Date()
        // includes fractional seconds. Compare every field against that contract.
        e.date = Date(timeIntervalSince1970: 1_759_680_000.75)
        ledger.expenses = [e]
        let copy = try LocalStore.decode(LocalStore.encode(ledger))
        var expected = e
        expected.date = Date(timeIntervalSince1970: 1_759_680_000)
        expected.items = (e.categoryAllocations ?? []).map { ExpenseItem(id: $0.id, name: $0.category, cents: $0.cents, category: $0.category) }
        expected.categoryAllocations = nil
        XCTAssertEqual(copy.expenses[0], expected)
        XCTAssertEqual(copy.expenses[0].date.timeIntervalSince1970, 1_759_680_000)
        XCTAssertEqual(try LocalStore.decode(LocalStore.encode(copy)).expenses, copy.expenses)
        XCTAssertEqual(copy.spending(in: e.date), ledger.spending(in: e.date))
        let exported = String(decoding: ledger.csv(month: nil, splits: false), as: UTF8.self)
        XCTAssertTrue(exported.contains("category_allocations_MYR")); XCTAssertTrue(exported.contains("槟城旅行"))
    }
    func testRemovedFeatureFieldsDoNotPreventBackupRestore() throws {
        var e = splitExpense()
        e.date = Date(timeIntervalSince1970: 1_759_680_000)
        e.note = "Keep this purchase"; e.tags = ["旅行"]
        let ledger = Ledger(expenses: [e])
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: LocalStore.encode(ledger)) as? [String: Any])
        object["paymentAccounts"] = [["id": "legacy", "name": "Wallet", "kind": "wallet", "provider": "TNG", "lastFour": "", "archived": false]]
        object["sourceAccountDefaults"] = ["TNG": "legacy"]
        object["expenseHistory"] = [["id": "old-revision", "expenseID": e.id]]
        object["statementLines"] = [["id": "old-line", "expenseID": e.id]]
        var entries = try XCTUnwrap(object["expenses"] as? [[String: Any]])
        entries[0]["paymentAccountID"] = "legacy"; object["expenses"] = entries
        let restored = try LocalStore.decode(JSONSerialization.data(withJSONObject: object))
        var expected = e
        expected.items = (e.categoryAllocations ?? []).map { ExpenseItem(id: $0.id, name: $0.category, cents: $0.cents, category: $0.category) }
        expected.categoryAllocations = nil
        XCTAssertEqual(restored.expenses, [expected])
        let saved = try XCTUnwrap(JSONSerialization.jsonObject(with: LocalStore.encode(restored)) as? [String: Any])
        for key in ["paymentAccounts", "sourceAccountDefaults", "expenseHistory", "statementLines"] { XCTAssertNil(saved[key]) }
        XCTAssertEqual(restored.spending(in: e.date, category: "购物"), 3000)
    }
}

// Synthetic grammar fixtures exercise universal behavior; they are not claimed
// to be real notification samples from the named banks.
final class UniversalBankAndPaymentTimeTests: XCTestCase {
    func testObservedMyPBFPXPayment() throws {
        let body = "FPX Payment: You have paid RM47.08 to SHOPEE MALAYSIA via MyPB."
        for source in [nil, "MyPB", "Public Bank"] as [String?] {
            var ledger = Ledger()
            let date = Date()
            let result = try ledger.processTNGNotification(body: body, title: "Money Paid", date: date, eventID: "pb-fpx-4708", sourceApp: source)
            XCTAssertNotNil(result.expenseID)
            XCTAssertEqual(ledger.expenses.first?.cents, 4708)
            XCTAssertEqual(ledger.expenses.first?.merchant, "SHOPEE MALAYSIA")
            XCTAssertEqual(ledger.expenses.first?.source, "Public Bank")
            _ = try ledger.processTNGNotification(body: body, title: "Money Paid", date: date, eventID: "pb-fpx-4708", sourceApp: source)
            XCTAssertEqual(ledger.expenses.count, 1)
        }
        XCTAssertEqual(parseFinancialNotification("Money Paid\n" + body)?.party, "SHOPEE MALAYSIA")
        XCTAssertEqual(parseFinancialNotification(body)?.sourceBank, "Public Bank")
    }

    func testSharedPaymentWrappersAcrossEntireProviderDirectory() throws {
        // Synthetic fixtures test shared grammar, not real samples from every bank.
        for (provider, aliases) in financialProviderAliases {
            for alias in aliases {
                let body = "FPX Payment: You have paid RM47.08 to SHOPEE MALAYSIA via " + alias + "."
                let parsed = try XCTUnwrap(parseFinancialNotification(body, title: "Money Paid", sourceApp: provider), alias)
                XCTAssertEqual(parsed.party, "SHOPEE MALAYSIA", alias)
                XCTAssertEqual(parsed.sourceBank, provider, alias)
                XCTAssertEqual(parsed.cents, 4708, alias)
            }
        }
        for prefix in ["FPX Payment", "DuitNow QR Payment", "QR Payment", "Card Payment", "Online Payment"] {
            XCTAssertEqual(parseFinancialNotification(prefix + ": You have paid RM47.08 to SHOP via New Bank.", sourceApp: "New Bank")?.party, "SHOP")
        }
        for body in ["FPX Payment: You have paid RM47.08 to SHOP via MyPB. Payment failed.",
                     "FPX Payment: Approve this payment of RM47.08 to SHOP via MyPB.",
                     "FPX Payment: You have paid USD47.08 to SHOP via MyPB.",
                     "FPX Payment: You have paid RM47.08 to SHOP via MyPB. Available balance RM100.00",
                     "FPX Payment: You have paid RM47.08 to SHOP via Unknown Channel."] {
            XCTAssertNil(parseFinancialNotification(body, title: "Money Paid"), body)
        }
        XCTAssertNil(parseFinancialNotification("FPX Payment: You have paid RM47.08 to SHOP via MyPB.", sourceApp: "CIMB"))
    }
    private let captured = ISO8601DateFormatter().date(from: "2026-10-07T14:26:50Z")!
    private let noon = ISO8601DateFormatter().date(from: "2026-10-07T04:00:00Z")!

    func testAnySourceCanSaveCompletedPaymentAndRoundTrip() throws {
        let sources = ["CIMB", "Public Bank", "HSBC", "OCBC", "UOB", "Standard Chartered", "Affin Bank", "Alliance Bank", "BSN", "Bank Islam", "Bank Rakyat", "GXBank", "Boost Bank", "AEON Bank", "KAF Digital Bank", "A New Bank Not In The Directory"]
        for source in sources {
            var ledger = Ledger()
            var input = AutomationDelivery(kind: "notification", body: "Payment of MYR12.50 at LUNCH CAFE was successful.", title: "Card activity")
            input.sourceApp = source; input.receivedAt = captured
            let result = try ledger.applyDelivery(input)
            XCTAssertNotNil(result.expenseID, source)
            XCTAssertEqual(ledger.expenses.first?.cents, 1250, source)
            XCTAssertEqual(ledger.expenses.first?.merchant, "LUNCH CAFE", source)
            XCTAssertEqual(ledger.expenses.first?.source, source, source)
            XCTAssertEqual(ledger.expenses.first?.date, captured, source)
            XCTAssertTrue(ledger.availableSources.contains(source))
            let restored = try LocalStore.decode(LocalStore.encode(ledger))
            XCTAssertEqual(restored.expenses, ledger.expenses)
            XCTAssertEqual(restored.tngNotices, ledger.tngNotices)
            _ = try ledger.applyDelivery(input)
            XCTAssertEqual(ledger.expenses.count, 1)
        }
    }
    func testMultilingualAndStructuredPayment() throws {
        let cases: [(String, String, Int, String)] = [
            ("Card activity", "You have paid RM5.00 to MHH CUISINE.", 500, "MHH CUISINE"),
            ("Card activity", "Your debit card ending 1234 was charged MYR12.50 at LUNCH CAFE.", 1250, "LUNCH CAFE"),
            ("", "Anda telah membayar RM8.50 kepada KEDAI MAKAN.", 850, "KEDAI MAKAN"),
            ("", "Pembayaran RM8.50 kepada KEDAI MAKAN berjaya.", 850, "KEDAI MAKAN"),
            ("", "您已支付RM8.50给早餐店。", 850, "早餐店"),
            ("Payment successful", "Amount: MYR18.20\nMerchant: FRESH MART\nReference: ABC-123", 1820, "FRESH MART")
        ]
        for (title, body, cents, merchant) in cases {
            let parsed = try XCTUnwrap(parseFinancialNotification(body, title: title, sourceApp: "New Bank"), body)
            XCTAssertEqual(parsed.kind, "payment"); XCTAssertEqual(parsed.cents, cents)
            XCTAssertEqual(parsed.party, merchant); XCTAssertEqual(parsed.sourceBank, "New Bank")
        }
        XCTAssertEqual(parseFinancialNotification("Payment of MYR12.50 at CAFE was successful on 2026-10-07 22:26:50 Ref: ABC123", sourceApp: "CIMB")?.transactionDate, captured)
        XCTAssertNil(parseFinancialNotification("Payment of MYR12.50 at CAFE was successful on 2026-02-31 22:26:50", sourceApp: "CIMB"))
    }
    func testPromotionsAndApprovalsIgnoredButUnclearTransactionsRetained() throws {
        for body in ["Make 2 QR payments with NETS QR and earn up to RM10 cashback.", "Payment failed RM20.00", "Your OTP for payment RM20.00 is 123456", "Approve this transaction of RM20.00", "Payment due RM20.00", "消费满RM20最高返现RM10"] {
            var ledger = Ledger()
            var input = AutomationDelivery(kind: "notification", body: body)
            input.sourceApp = "CIMB"
            let result = try ledger.applyDelivery(input)
            XCTAssertFalse(result.shouldNotify, body)
            XCTAssertTrue(ledger.expenses.isEmpty); XCTAssertTrue(ledger.tngNotices.isEmpty)
        }
        for body in ["Your purchase of USD10.00 was completed.", "Payment of RM10.00 successful. Available balance RM200.00", "Cashback of RM10.00 credited to your account.", "Refund RM10.00 credited.", "Top up RM10.00 successful", "Payment successful", "Purchase alert MYR12.00 NEW SHOP"] {
            var ledger = Ledger()
            _ = try ledger.processTNGNotification(body: body, date: captured, eventID: nil, sourceApp: "New Bank")
            XCTAssertTrue(ledger.expenses.isEmpty, body)
            XCTAssertEqual(ledger.tngNotices.count, 1, body)
            XCTAssertEqual(ledger.tngNotices.first?.status, "pending")
        }
        XCTAssertFalse(shouldReviewFinancialNotification("No transaction information", title: ""))
        XCTAssertNil(parseFinancialNotification("You've sent MYR0.01 to FRIEND.", title: "Funds Received"))
        XCTAssertNil(parseFinancialNotification("You have paid RM1,23.00 to SHOP.", title: "Card activity", sourceApp: "CIMB"))
    }
    func testTransfersAndIncomingNeverBecomeExpense() throws {
        for (body, kind) in [("You have transferred MYR10.00 to AMY.", "transfer"), ("You have received MYR10.00 from AMY.", "incoming")] {
            var ledger = Ledger()
            _ = try ledger.processTNGNotification(body: body, date: captured, eventID: nil, sourceApp: "New Bank")
            XCTAssertTrue(ledger.expenses.isEmpty)
            XCTAssertEqual(ledger.tngNotices.first?.kind, kind)
            _ = try ledger.validated()
        }
    }
    func testLiveApplePayIgnoresNoonInputAndSurvivesRecovery() throws {
        var input = AutomationDelivery(kind: "applePay", date: noon, amount: 5, merchant: "CAFE")
        input.receivedAt = captured; input.useTransactionDate = false
        let recovered = try JSONDecoder().decode(AutomationDelivery.self, from: JSONEncoder().encode(input))
        var ledger = Ledger()
        _ = try ledger.applyDelivery(recovered)
        XCTAssertEqual(ledger.expenses.first?.date, captured)
        XCTAssertEqual(ledger.expenses.first?.timeSource, "received")
        _ = try ledger.applyDelivery(recovered)
        XCTAssertEqual(ledger.expenses.count, 1)
        XCTAssertEqual(ledger.expenses.first?.date, captured)
        let restored = try LocalStore.decode(LocalStore.encode(ledger))
        XCTAssertEqual(restored.expenses.first?.timeSource, "received")
    }
    func testImportPreservesNoonAndLegacyQueueRemainsCompatible() throws {
        let modes: [Bool?] = [true, nil]
        for mode in modes {
            var input = AutomationDelivery(kind: "applePay", date: noon, amount: 5, merchant: "CAFE")
            input.receivedAt = captured; input.useTransactionDate = mode
            var ledger = Ledger(); _ = try ledger.applyDelivery(input)
            XCTAssertEqual(ledger.expenses.first?.date, noon)
        }
        var missing = AutomationDelivery(kind: "applePay", amount: 5, merchant: "CAFE")
        missing.useTransactionDate = true
        var ledger = Ledger()
        XCTAssertThrowsError(try ledger.applyDelivery(missing))
        missing.useTransactionDate = false; missing.receivedAt = captured
        _ = try ledger.applyDelivery(missing)
        XCTAssertEqual(ledger.expenses.first?.date, captured)
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(missing)) as? [String: Any])
        json.removeValue(forKey: "sourceApp"); json.removeValue(forKey: "useTransactionDate")
        let old = try JSONDecoder().decode(AutomationDelivery.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertNil(old.useTransactionDate)
    }
    func testBankAndLiveApplePayDuplicateIsReviewable() throws {
        var ledger = Ledger()
        _ = try ledger.processTNGNotification(body: "Payment of MYR5.00 at CAFE was successful.", date: captured, eventID: nil, sourceApp: "CIMB")
        var input = AutomationDelivery(kind: "applePay", date: noon, amount: 5, merchant: "CAFE")
        input.receivedAt = captured.addingTimeInterval(10); input.useTransactionDate = false
        let result = try ledger.applyDelivery(input)
        XCTAssertNil(result.expenseID); XCTAssertNotNil(result.noticeID)
        XCTAssertEqual(ledger.expenses.count, 1)
        XCTAssertTrue(ledger.tngNotices.last?.possibleDuplicate == true)
    }
    func testSourceBoundsAndAliases() {
        XCTAssertEqual(financialProvider("CIMB OCTO"), "CIMB")
        XCTAssertEqual(parseFinancialNotification("Your transfer of RM10.00 to AMY is SUCCESSFUL.", sourceApp: "CIMB")?.sourceBank, "CIMB")
        XCTAssertNil(parseFinancialNotification("HSBC: Payment of RM10.00 at CAFE was successful.", sourceApp: "CIMB"))
        XCTAssertNil(financialProvider("MAESTRO CAFE"))
        XCTAssertFalse(validFinancialSource("\nCIMB"))
        XCTAssertFalse(validFinancialSource(String(repeating: "a", count: 121)))
        XCTAssertTrue(validFinancialSource("Another Bank"))
    }
}

final class DirectionNotificationSoundTests: XCTestCase {
    func testPendingPaymentDirectionDoesNotDependOnAccountAllocation() {
        var ledger = Ledger()
        var notice = TNGNotice(id: "pending-card", body: "Card payment", title: "Bank", date: Date(),
                               usesReceivedDate: false, kind: "payment", status: "pending", cents: 1880, party: "Cafe")
        ledger.tngNotices = [notice]
        XCTAssertEqual(ledger.notificationSound(expenseID: nil, noticeID: notice.id), .outgoing)
        notice.status = "ignored"
        ledger.tngNotices = [notice]
        XCTAssertEqual(ledger.notificationSound(expenseID: nil, noticeID: notice.id), .neutral)
        notice.status = "pending"
        notice.possibleDuplicate = true
        ledger.tngNotices = [notice]
        XCTAssertEqual(ledger.notificationSound(expenseID: nil, noticeID: notice.id), .neutral)
    }

    func testSharedDateLabelsIncludeWeekdayWithAndWithoutTime() throws {
        let locale = Locale(identifier: AppLanguage.localeID)
        let calendar = Calendar(identifier: .gregorian)
        for day in 1...7 {
            let date = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 11, day: day, hour: 12)))
            let weekday = date.formatted(Date.FormatStyle().weekday(.abbreviated).locale(locale))
            let thisYear = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 23)))
            let nextYear = try XCTUnwrap(calendar.date(from: DateComponents(year: 2027, month: 1, day: 2)))
            XCTAssertTrue(dateLabel(date, now: thisYear).contains(weekday))
            XCTAssertTrue(dateLabel(date, time: true, now: thisYear).contains(weekday))
            let later = try XCTUnwrap(calendar.date(from: DateComponents(year: 2027, month: 6, day: 2)))
            // The year is written only when it isn't this one, and not for the weeks around New Year.
            XCTAssertFalse(dateLabel(date, now: thisYear).contains("2026"))
            XCTAssertFalse(dateLabel(date, now: nextYear).contains("2026"))
            XCTAssertTrue(dateLabel(date, now: later).contains("2026"))
            XCTAssertNotEqual(dateLabel(date, now: thisYear), dateLabel(date, time: true, now: thisYear))
        }
    }

    func testDirectionFromSavedResultAndNeutralForDuplicateOrUnknown() throws {
        let now = Date()
        var ledger = Ledger()
        let incoming = try ledger.applyDelivery(AutomationDelivery(kind: "notification", body: "RM 10.00 received from AMY for ME.", title: "Ka-ching! Incoming Money.", date: now))
        XCTAssertEqual(incoming.sound, .incoming)
        XCTAssertTrue(ledger.expenses.isEmpty)
        let transfer = try ledger.applyDelivery(AutomationDelivery(kind: "notification", body: "RM 20.00 has been successfully transferred to SAM.", title: "Transfer Successful", date: now))
        XCTAssertEqual(transfer.sound, .outgoing)
        var apple = AutomationDelivery(kind: "applePay", amount: 8, merchant: "CAFE")
        apple.useTransactionDate = false
        let paid = try ledger.applyDelivery(apple)
        XCTAssertEqual(paid.sound, .outgoing)
        XCTAssertNotNil(paid.expenseID)
        let repeatResult = try ledger.applyDelivery(apple)
        XCTAssertEqual(repeatResult.sound, .neutral)
        let duplicate = try ledger.applyDelivery(AutomationDelivery(kind: "notification", body: "RM 10.00 received from AMY for ME.", title: "Ka-ching! Incoming Money.", date: now.addingTimeInterval(15)))
        XCTAssertEqual(duplicate.sound, .neutral)
        let unknown = try ledger.applyDelivery(AutomationDelivery(kind: "notification", body: "Refund RM5.00 credited", date: now))
        XCTAssertEqual(unknown.sound, .neutral)
        let ad = try ledger.applyDelivery(AutomationDelivery(kind: "notification", body: "Make 2 QR payments and earn up to RM10 cashback."))
        XCTAssertFalse(ad.shouldNotify)
        XCTAssertEqual(ad.sound, .neutral)
    }
    @MainActor func testSystemSoundsAreDistinctBundledDecodableFiles() throws {
        let incoming = LedgerNotifications.soundName(for: .incoming)
        let outgoing = LedgerNotifications.soundName(for: .outgoing)
        XCTAssertNotEqual(incoming, outgoing)
        XCTAssertEqual(LedgerNotifications.soundName(for: .neutral), LedgerNotifications.automationSoundName)
        for name in [incoming, outgoing] {
            let url = try XCTUnwrap(Bundle.main.url(forResource: String(name.dropLast(4)), withExtension: "wav"))
            let audio = try AVAudioPlayer(contentsOf: url)
            XCTAssertGreaterThan(audio.duration, 0.7)
            XCTAssertLessThan(audio.duration, 1.2)
            XCTAssertEqual(audio.numberOfChannels, 1)
        }
    }
}

final class SubscriptionTrackingTests: XCTestCase {
    func testSubscriptionChangeAlertsNewPriceAndExclusions() throws {
        let date = noon(2026, 6, 5), now = noon(2026, 6, 6)
        var ledger = Ledger(expenses: [Expense(merchant: "Spotify", cents: 1590, date: date)])
        let suggestion = try XCTUnwrap(ledger.subscriptionChangeAlerts(now: now).first)
        XCTAssertNil(suggestion.previous)
        var rule = RecurringExpense(name: "Spotify", minor: 1490, start: date, kind: .subscription)
        ledger.recurring = [rule]
        let increase = try XCTUnwrap(ledger.subscriptionChangeAlerts(now: now).first)
        XCTAssertEqual(increase.previous, 1490)
        XCTAssertEqual(increase.amount, 1590)
        XCTAssertEqual(increase.ruleID, rule.id)
        XCTAssertEqual(ledger.recurring[0].minor, 1490)
        // An unchanged higher price is the same event, not a new alert every month.
        ledger.expenses.append(Expense(merchant: "Spotify", cents: 1590, date: noon(2026, 7, 5)))
        XCTAssertEqual(ledger.subscriptionChangeAlerts(now: noon(2026, 7, 6)).first?.id, increase.id)
        ledger.expenses = [Expense(merchant: "Spotify", cents: 1390, date: date)]
        XCTAssertTrue(ledger.subscriptionChangeAlerts(now: now).isEmpty)
        ledger.expenses[0].cents = 1590
        ledger.expenses[0].paidByFriend = "Friend"
        XCTAssertTrue(ledger.subscriptionChangeAlerts(now: now).isEmpty)
        ledger.expenses[0].paidByFriend = nil
        rule.kind = .bill
        ledger.recurring = [rule]
        XCTAssertTrue(ledger.subscriptionChangeAlerts(now: now).isEmpty)
        rule.kind = .subscription
        ledger.recurring = [rule, rule]
        XCTAssertTrue(ledger.subscriptionChangeAlerts(now: now).isEmpty)
    }

    private func noon(_ year: Int, _ month: Int, _ day: Int) -> Date {
        Calendar.current.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
    }
    func testSubscriptionSuggestionsAreTentativeAndFollowRealBilling() throws {
        let calendar = Calendar.current
        let now = noon(2026, 6, 15)
        var ledger = Ledger(expenses: [
            // One payment at a known service is only possible: the cycle is asked, not assumed.
            Expense(merchant: "APPLE.COM/BILL", cents: 1490, date: noon(2026, 6, 10), category: "娱乐", source: "Apple Pay"),
            // Month-end billing, with company suffixes and spacing that don't change the merchant.
            Expense(merchant: "Gym Kita", cents: 12000, date: noon(2026, 1, 31), category: "其他"),
            Expense(merchant: "Gym Kita", cents: 12000, date: noon(2026, 2, 28), category: "其他"),
            Expense(merchant: "Gym Kita", cents: 12000, date: noon(2026, 3, 31), category: "其他"),
            Expense(merchant: "GYM KITA SDN BHD", cents: 12000, date: noon(2026, 4, 30), category: "其他"),
            Expense(merchant: " gym  kita ", cents: 12000, date: noon(2026, 5, 31), category: "其他"),
            // A price change and a charge two days late: still one suggestion, at the new price.
            Expense(merchant: "Spotify", cents: 1490, date: noon(2026, 3, 5), category: "娱乐"),
            Expense(merchant: "Spotify", cents: 1490, date: noon(2026, 4, 7), category: "娱乐"),
            Expense(merchant: "Spotify", cents: 1590, date: noon(2026, 5, 5), category: "娱乐"),
            Expense(merchant: "Spotify", cents: 1590, date: noon(2026, 6, 5), category: "娱乐"),
            // The same charge recorded twice counts once.
            Expense(merchant: "Spotify", cents: 1590, date: noon(2026, 6, 5).addingTimeInterval(60), category: "娱乐"),
            // Groceries change amount, so they aren't a subscription.
            Expense(merchant: "Jaya Grocer", cents: 8000, date: noon(2026, 5, 15), category: "餐饮"),
            Expense(merchant: "Jaya Grocer", cents: 11250, date: noon(2026, 6, 12), category: "餐饮"),
        ])
        let found = ledger.subscriptionCandidates(now: now)
        XCTAssertEqual(found.map(\.name), ["APPLE.COM/BILL", "Spotify", "gym kita"])
        XCTAssertNil(found[0].cycle)
        XCTAssertEqual(found[0].kind, .subscription)
        XCTAssertEqual(found[1].cycle, .monthly)
        XCTAssertEqual([found[1].minor, found[1].previousMinor], [1590, 1490])
        XCTAssertEqual(found[1].expenseIDs.count, 4)
        XCTAssertFalse(found[1].overdue)
        let gym = found[2]
        XCTAssertEqual(gym.kind, .recurring)
        XCTAssertEqual(gym.billingDay, 31)
        let next = calendar.dateComponents([.month, .day], from: gym.expectedNext(.monthly))
        XCTAssertEqual([next.month, next.day], [6, 30])
        XCTAssertTrue(found.contains { $0.merchantKey == "gym kita" && $0.expenseIDs.count == 5 })
        // A missed payment is shown as not seen, not as cancelled; a long-gone run isn't suggested.
        XCTAssertTrue(ledger.subscriptionCandidates(now: noon(2026, 7, 20)).first(where: { $0.id == gym.id })?.overdue == true)
        XCTAssertFalse(ledger.subscriptionCandidates(now: noon(2026, 12, 1)).contains { $0.id == gym.id })
        // Not a subscription hides it until restored; the id holds across new charges.
        ledger.dismissedSubscriptions.insert(gym.id)
        XCTAssertFalse(ledger.subscriptionCandidates(now: now).contains { $0.id == gym.id })
        XCTAssertTrue(ledger.subscriptionCandidates(now: now, includeHidden: true).contains { $0.id == gym.id })
        ledger.expenses.append(Expense(merchant: "Gym Kita", cents: 12000, date: noon(2026, 6, 30), category: "其他"))
        XCTAssertFalse(ledger.subscriptionCandidates(now: noon(2026, 7, 1)).contains { $0.merchantKey == "gym kita" })
        ledger.dismissedSubscriptions.remove(gym.id)
        XCTAssertTrue(ledger.subscriptionCandidates(now: noon(2026, 7, 1)).contains { $0.id == gym.id })
        // Once a schedule follows the merchant, it isn't suggested again.
        ledger.recurring = [RecurringExpense(name: "Spotify Premium", minor: 1590, start: noon(2026, 7, 5))]
        XCTAssertFalse(ledger.subscriptionCandidates(now: now).contains { $0.merchantKey == "spotify" })
        // Whole words only: "viu" isn't inside "Viuva".
        XCTAssertNil(SubscriptionDetector.knownKind(Expense(merchant: "Viuva Bakery", cents: 1490)))
        XCTAssertEqual(SubscriptionDetector.knownKind(Expense(merchant: "TM UNIFI", cents: 12900)), .bill)
    }
    func testSubscriptionDetectionSkipsTransfersFriendPaymentsRefundsAndScheduledEntries() {
        let rentMay = Expense(merchant: "Landlord Ali", cents: 150000, date: noon(2026, 5, 1), category: "账单")
        let rentJune = Expense(merchant: "Landlord Ali", cents: 150000, date: noon(2026, 6, 1), category: "账单")
        var friendMay = Expense(merchant: "Netflix", cents: 5490, date: noon(2026, 5, 3), category: "娱乐")
        friendMay.paidByFriend = "Amy"
        var friendJune = Expense(merchant: "Netflix", cents: 5490, date: noon(2026, 6, 3), category: "娱乐")
        friendJune.paidByFriend = "Amy"
        var refunded = Expense(merchant: "Spotify", cents: 1590, date: noon(2026, 6, 5), category: "娱乐")
        refunded.refunds = [RefundRecord(cents: 1590, date: noon(2026, 6, 6), personalCents: 1590, shares: [:])]
        let scheduled = Expense(merchant: "Disney+ Hotstar", cents: 3990, date: noon(2026, 6, 1), category: "娱乐", source: "固定消费", recurringKey: "rule:0")
        var ledger = Ledger(expenses: [rentMay, rentJune, friendMay, friendJune, refunded, scheduled])
        // The rent was confirmed from bank transfers.
        ledger.tngNotices = [rentMay, rentJune].map {
            TNGNotice(body: "DuitNow transfer", title: "", date: $0.date, usesReceivedDate: false, kind: "transfer", status: "transfer", cents: $0.cents, party: $0.merchant, expenseID: $0.id)
        }
        XCTAssertTrue(ledger.subscriptionCandidates(now: noon(2026, 6, 15)).isEmpty)
    }
    func testRealPaymentsRenewSchedulesWithoutDuplicates() throws {
        // A tracked subscription: a sure payment moves it on, once per billing period.
        let spotify = RecurringExpense(name: "Spotify", minor: 1590, category: "娱乐", start: noon(2026, 6, 5), merchantKey: "spotify")
        var ledger = Ledger(recurring: [spotify])
        ledger.expenses.append(Expense(merchant: "SPOTIFY", cents: 1590, date: noon(2026, 6, 6), source: "Apple Pay"))
        XCTAssertEqual(ledger.reconcileRenewal(expenseID: ledger.expenses[0].id), .renewed(name: "Spotify", next: spotify.occurrence(1)))
        XCTAssertEqual(ledger.expenses[0].renewalOf, spotify.occurrenceKey(0))
        XCTAssertEqual(ledger.recurring[0].nextIndex, 1)
        ledger.expenses.append(Expense(merchant: "SPOTIFY", cents: 1590, date: noon(2026, 6, 8), source: "Apple Pay"))
        XCTAssertEqual(ledger.reconcileRenewal(expenseID: ledger.expenses[1].id), .none)
        // A new price isn't matched for sure: nothing changes until the user confirms it.
        ledger.expenses.append(Expense(merchant: "SPOTIFY", cents: 1790, date: noon(2026, 7, 5), source: "Apple Pay"))
        if case .uncertain = ledger.reconcileRenewal(expenseID: ledger.expenses[2].id) {} else { XCTFail("A changed price must be confirmed") }
        XCTAssertEqual(ledger.recurring[0].nextIndex, 1)
        XCTAssertEqual(ledger.possibleRenewal(for: ledger.recurring[0])?.id, ledger.expenses[2].id)
        try ledger.useRenewalPayment(ruleID: spotify.id, expenseID: ledger.expenses[2].id)
        XCTAssertEqual([ledger.recurring[0].minor, ledger.recurring[0].nextIndex], [1790, 2])
        XCTAssertNil(ledger.possibleRenewal(for: ledger.recurring[0]))

        // An automatic schedule's entry gives way to the real payment: one expense, not two.
        let netflix = RecurringExpense(name: "Netflix", minor: 5490, category: "娱乐", start: noon(2026, 6, 1), autoPost: true, merchantKey: "netflix com")
        var auto = Ledger(recurring: [netflix])
        try auto.postDue(now: noon(2026, 6, 1))
        XCTAssertEqual(auto.expenses.map(\.source), ["固定消费"])
        auto.expenses.append(Expense(merchant: "NETFLIX.COM", cents: 5490, date: noon(2026, 6, 2), category: "其他", source: "Apple Pay"))
        let real = auto.expenses[1].id
        XCTAssertEqual(auto.reconcileRenewal(expenseID: real), .replacedScheduled(name: "Netflix", date: try XCTUnwrap(netflix.occurrence(0))))
        XCTAssertEqual(auto.expenses.map(\.id), [real])
        XCTAssertEqual(auto.expenses[0].renewalOf, netflix.occurrenceKey(0))
        XCTAssertEqual(auto.expenses[0].category, "娱乐")
        try auto.postDue(now: noon(2026, 6, 20))
        XCTAssertEqual(auto.expenses.count, 1)

        // A payment already recorded for a date stands in for the entry the schedule would add.
        var early = Ledger(recurring: [netflix])
        early.expenses.append(Expense(merchant: "NETFLIX.COM", cents: 5490, date: noon(2026, 5, 31), source: "Apple Pay"))
        try early.postDue(now: noon(2026, 6, 2))
        XCTAssertEqual(early.expenses.count, 1)
        XCTAssertEqual(early.expenses[0].renewalOf, netflix.occurrenceKey(0))

        // Unsure next to a scheduled entry: both stay, and the pair is offered for review.
        var unsure = Ledger(recurring: [netflix])
        try unsure.postDue(now: noon(2026, 6, 1))
        unsure.expenses.append(Expense(merchant: "NETFLIX.COM", cents: 5990, date: noon(2026, 6, 2), source: "Apple Pay"))
        if case .uncertain = unsure.reconcileRenewal(expenseID: unsure.expenses[1].id) {} else { XCTFail("A different price must be confirmed") }
        XCTAssertEqual(unsure.expenses.count, 2)
        XCTAssertTrue(unsure.duplicatePairs().contains { Set([$0.first.id, $0.second.id]) == Set(unsure.expenses.map(\.id)) })
    }
    func testMissedPaymentsAreConfirmedNotAssumedCancelled() {
        let gym = RecurringExpense(name: "Gym", minor: 12000, category: "其他", start: noon(2026, 6, 1), merchantKey: "gym")
        var ledger = Ledger(recurring: [gym])
        XCTAssertNil(ledger.awaitedPayment(of: gym, now: noon(2026, 5, 30)))
        XCTAssertEqual(ledger.awaitedPayment(of: gym, now: noon(2026, 6, 3))?.missed, false)
        XCTAssertEqual(ledger.awaitedPayment(of: gym, now: noon(2026, 6, 20))?.missed, true)
        XCTAssertTrue(ledger.recurring[0].isTracking)
        ledger.confirmStillActive(ruleID: gym.id, now: noon(2026, 6, 20))
        XCTAssertEqual(ledger.recurring[0].upcomingDate(now: noon(2026, 6, 20)), gym.occurrence(1))
        XCTAssertNil(ledger.awaitedPayment(of: ledger.recurring[0], now: noon(2026, 6, 20)))
        // Cancelled in YueJi only: no tracking until reactivated.
        ledger.cancelRule(gym.id, now: noon(2026, 6, 20))
        XCTAssertFalse(ledger.recurring[0].isTracking)
        ledger.reactivateRule(gym.id, now: noon(2026, 6, 20))
        XCTAssertTrue(ledger.recurring[0].isTracking)
        // A new next payment date never reuses the markers of earlier payments.
        ledger.postedRecurring.insert(ledger.recurring[0].occurrenceKey(0))
        ledger.changeNextPayment(ruleID: gym.id, to: noon(2026, 7, 10))
        XCTAssertEqual(ledger.recurring[0].nextDate, Calendar.current.startOfDay(for: noon(2026, 7, 10)))
        XCTAssertFalse(ledger.postedRecurring.contains(ledger.recurring[0].occurrenceKey(0)))
    }
    func testRenewalRemindersComeBeforeExpectedPaymentsAndFollowMonthEnds() {
        let defaults = UserDefaults.standard
        let language = defaults.object(forKey: "appLanguage"), hidden = defaults.object(forKey: "hideNotificationDetails")
        defer {
            defaults.set(language, forKey: "appLanguage")
            defaults.set(hidden, forKey: "hideNotificationDetails")
        }
        defaults.set("en", forKey: "appLanguage")
        defaults.set(false, forKey: "hideNotificationDetails")
        let calendar = Calendar.current
        let now = noon(2027, 1, 20)
        // Billed on the 31st: 31 Jan, then 28 Feb 2027, the last day of February.
        let rule = RecurringExpense(name: "Spotify", minor: 1590, start: noon(2027, 1, 31), kind: .subscription, reminderDays: 3, billingDay: 31)
        var ledger = Ledger(recurring: [rule])
        let plan = RenewalReminders.plan(ledger, now: now)
        XCTAssertEqual(plan.map(\.identifier), [RenewalReminders.prefix + rule.occurrenceKey(0), RenewalReminders.prefix + rule.occurrenceKey(1)])
        let first = calendar.dateComponents([.month, .day, .hour], from: plan[0].fire)
        let second = calendar.dateComponents([.month, .day], from: plan[1].fire)
        XCTAssertEqual([first.month, first.day, first.hour, second.month, second.day], [1, 28, 9, 2, 25])
        XCTAssertTrue(plan.allSatisfy { $0.ruleID == rule.id })
        XCTAssertEqual(RenewalReminders.plan(ledger, now: now), plan)
        XCTAssertEqual(plan[0].body, "Spotify is expected to renew in 3 days (\(dateLabel(noon(2027, 1, 31)))) for \(Currency.display(1590, "MYR")).")
        var bill = rule
        bill.kind = .bill
        XCTAssertTrue(RenewalReminders.body(bill, expected: noon(2027, 1, 31), lead: 1).contains("about"))
        // A reminder whose time has passed gives way to the next payment's.
        ledger.recurring[0].reminderDays = 0
        let late = RenewalReminders.plan(ledger, now: noon(2027, 1, 31))
        let lateFirst = calendar.dateComponents([.month, .day, .hour], from: late[0].fire)
        XCTAssertEqual([lateFirst.month, lateFirst.day, lateFirst.hour], [2, 28, 9])
        // Off, paused or cancelled: no reminders.
        ledger.recurring[0].reminderDays = nil
        XCTAssertTrue(RenewalReminders.plan(ledger, now: now).isEmpty)
        ledger.recurring[0].reminderDays = 3
        ledger.recurring[0].active = false
        XCTAssertTrue(RenewalReminders.plan(ledger, now: now).isEmpty)
        ledger.recurring[0].active = true
        ledger.cancelRule(rule.id, now: now)
        XCTAssertTrue(RenewalReminders.plan(ledger, now: now).isEmpty)
    }
    func testRenewalRemindersOpenTheirSchedule() {
        let notice = ForegroundLedgerNotice(title: "t", message: "m", userInfo: ["recordID": "rule-1", "recordKind": "recurring"])
        XCTAssertEqual(notice.destination?["kind"], "recurring")
        XCTAssertEqual(notice.destination?["recordID"], "rule-1")
        let planned = RenewalReminders.Planned(identifier: RenewalReminders.prefix + "rule-1:0", ruleID: "rule-1", fire: Date(),
                                               components: DateComponents(year: 2027, month: 1, day: 28, hour: 9, minute: 0), title: "t", body: "b")
        let request = RenewalReminders.request(planned)
        XCTAssertEqual(request.content.userInfo["recordKind"] as? String, "recurring")
        XCTAssertEqual(request.content.userInfo["recordID"] as? String, "rule-1")
        XCTAssertFalse((request.trigger as? UNCalendarNotificationTrigger)?.repeats ?? true)
    }
    func testSubscriptionStateSurvivesBackupAndOldBackupsStillLoad() throws {
        let start = Date(timeIntervalSince1970: 1_780_000_000)
        var rule = RecurringExpense(name: "Spotify", minor: 1590, start: start, kind: .subscription, reminderDays: 3, billingDay: 31, merchantKey: "spotify")
        rule.generation = 2
        rule.ignoredPaymentIDs = ["payment"]
        var ledger = Ledger(expenses: [Expense(merchant: "Spotify", cents: 1590, date: start)], recurring: [rule])
        ledger.expenses[0].renewalOf = rule.occurrenceKey(0)
        ledger.dismissedSubscriptions = ["netflix com|MYR|first"]
        let restored = try LocalStore.decode(LocalStore.exportData(ledger))
        XCTAssertEqual(restored.recurring, [rule])
        XCTAssertEqual(restored.dismissedSubscriptions, ledger.dismissedSubscriptions)
        XCTAssertEqual(restored.expenses[0].renewalOf, rule.occurrenceKey(0))
        XCTAssertEqual(RenewalReminders.plan(restored, now: start).map(\.identifier), RenewalReminders.plan(ledger, now: start).map(\.identifier))
        // A backup from before these fields loads with reminders off and nothing hidden.
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: LocalStore.encode(ledger)) as? [String: Any])
        json.removeValue(forKey: "dismissedSubscriptions")
        var rules = try XCTUnwrap(json["recurring"] as? [[String: Any]])
        for key in ["kind", "reminderDays", "billingDay", "merchantKey", "cancelledAt", "generation", "ignoredPaymentIDs"] { rules[0].removeValue(forKey: key) }
        json["recurring"] = rules
        let old = try LocalStore.decode(JSONSerialization.data(withJSONObject: json))
        XCTAssertNil(old.recurring[0].reminderDays)
        XCTAssertEqual(old.recurring[0].displayKind, .bill)
        XCTAssertTrue(old.dismissedSubscriptions.isEmpty)
        XCTAssertTrue(RenewalReminders.plan(old, now: start).isEmpty)
    }
    func testDeletingATravelBookKeepsItsEntriesInEverydaySpending() throws {
        let now = Date()
        let trip = TravelBook(name: "Penang", start: now, end: now, budget: 100000)
        var ledger = Ledger(expenses: [Expense(merchant: "Lunch", cents: 4000, date: now)])
        try ledger.saveTrip(trip)
        try ledger.assignTrip(trip.id, expenseIDs: [ledger.expenses[0].id])
        XCTAssertEqual(ledger.dailyBudgetSpending(in: now), 0)
        try ledger.deleteTrip(trip.id)
        XCTAssertTrue(ledger.trips.isEmpty)
        XCTAssertEqual(ledger.expenses.count, 1)
        XCTAssertNil(ledger.expenses[0].tripID)
        XCTAssertEqual(ledger.dailyBudgetSpending(in: now), 4000)
        XCTAssertNoThrow(try ledger.validated())
        XCTAssertThrowsError(try ledger.deleteTrip(trip.id))
    }
}
