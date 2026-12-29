import StoreKitTest
import XCTest
@testable import PinchDesk

final class FreeTimeTests: XCTestCase {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()
    private let noon = Date(timeIntervalSince1970: 1_798_459_200)

    func testTimeRunsOutAfterHalfAnHour() {
        var time = FreeTime(on: noon, calendar: calendar)
        XCTAssertEqual(time.remaining, 30 * 60)
        time.use(29 * 60)
        XCTAssertFalse(time.isOver)
        time.use(61)
        XCTAssertTrue(time.isOver)
        XCTAssertEqual(time.remaining, 0)
    }

    func testExtraTimeIsFullEvenWhenTheLimitWasPassedALittleAndComesOnce() {
        var time = FreeTime(on: noon, calendar: calendar)
        time.use(30 * 60 + 2)
        time.takeExtra()
        XCTAssertEqual(time.remaining, 5 * 60)
        time.use(5 * 60)
        time.takeExtra()
        XCTAssertTrue(time.isOver)
        // The way out when the App Store can't sell the license.
        time.takeExtra(again: true)
        XCTAssertEqual(time.remaining, 5 * 60)
    }

    func testANewDayStartsAgainAndTheSameDayDoesNot() {
        var time = FreeTime(on: noon, calendar: calendar)
        time.use(40 * 60)
        time.refresh(on: noon.addingTimeInterval(3_600), calendar: calendar)
        XCTAssertTrue(time.isOver)
        time.refresh(on: noon.addingTimeInterval(86_400), calendar: calendar)
        XCTAssertEqual(time.remaining, FreeTime.daily)
        XCTAssertFalse(time.hasTakenExtra)
    }

    func testAClockThatWasWrongDoesNotLockAnyoneOut() {
        var time = FreeTime(on: noon.addingTimeInterval(400 * 86_400), calendar: calendar)
        time.use(40 * 60)
        time.refresh(on: noon, calendar: calendar)
        XCTAssertFalse(time.isOver)
    }

    func testItSurvivesBeingSaved() throws {
        var time = FreeTime(on: noon, calendar: calendar)
        time.use(61)
        XCTAssertEqual(try JSONDecoder().decode(FreeTime.self, from: JSONEncoder().encode(time)), time)
    }
}

/// Buys from Apple's local test store.
@MainActor
final class LicenseTests: XCTestCase {
    private var store: SKTestSession!

    override func setUp() async throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "Purchases", withExtension: "storekit"))
        store = try SKTestSession(contentsOf: url)
        store.resetToDefaultState()
        store.disableDialogs = true
        store.clearTransactions()
    }

    override func tearDown() async throws {
        store.clearTransactions()
    }

    func testABuildFromSourceHasNoLimit() async {
        let license = License(isLimited: false)
        await license.checkPurchases()
        XCTAssertFalse(license.isMetered)
        XCTAssertFalse(license.isBlocked)
    }

    func testBuyingRemovesTheLimitAndIsRemembered() async throws {
        let license = License(isLimited: true)
        await license.checkPurchases()
        XCTAssertTrue(license.isMetered)
        await license.loadProduct()
        XCTAssertEqual(license.product?.id, License.productID)

        await license.buy()
        XCTAssertEqual(license.purchase, .idle)
        XCTAssertTrue(license.isUnlocked)
        XCTAssertFalse(license.isMetered)

        let nextLaunch = License(isLimited: true)
        await nextLaunch.checkPurchases()
        XCTAssertTrue(nextLaunch.isUnlocked)
    }

    func testARefundBringsTheLimitBack() async throws {
        let license = License(isLimited: true)
        await license.buy()
        XCTAssertTrue(license.isUnlocked)
        let transaction = try XCTUnwrap(store.allTransactions().first)
        try store.refundTransaction(identifier: transaction.identifier)
        for _ in 0..<50 where license.isUnlocked {
            try await Task.sleep(for: .milliseconds(100))
            await license.checkPurchases()
        }
        XCTAssertTrue(license.isMetered)
    }

    func testAFailedPurchaseSaysSoAndKeepsTheLimit() async throws {
        let license = License(isLimited: true)
        await license.loadProduct()
        store.failTransactionsEnabled = true
        store.failureError = .paymentNotAllowed
        await license.buy()
        guard case .failed = license.purchase else { return XCTFail("\(license.purchase)") }
        XCTAssertTrue(license.isMetered)
    }
}
