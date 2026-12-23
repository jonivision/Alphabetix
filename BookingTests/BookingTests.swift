import XCTest
import StoreKit
import StoreKitTest
import Combine
@testable import Alphabetix

final class BookingTests: XCTestCase {
    @MainActor
    func testLocalCheckout() async throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "Freestyles", withExtension: "storekit"))
        let session = try SKTestSession(contentsOf: url)
        session.resetToDefaultState()
        session.disableDialogs = true
        session.clearTransactions()
        defer { session.clearTransactions() }

        let file = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        let store = BookingStore(file: file)
        let listener = Task { await store.listen() }
        defer { listener.cancel() }
        await store.load()
        XCTAssertEqual(store.products.count, 2)
        await store.purchase(.standard, letter: "AA", note: "")
        XCTAssertTrue(store.bookings.isEmpty)
        for tier in [Freestyle.standard, .deluxe, .standard] {
            let product = try XCTUnwrap(store.products[tier.rawValue])
            XCTAssertEqual(product.price, Decimal(tier.usd))
            XCTAssertEqual(product.priceFormatStyle.currencyCode, "USD")
            await store.purchase(tier, letter: "Q", note: "  For a birthday  ")
            let booking = try XCTUnwrap(store.receipt, store.message ?? "No receipt")
            XCTAssertEqual(booking.letter, "Q")
            XCTAssertEqual(booking.tier, tier)
            XCTAssertEqual(booking.note, "For a birthday")
            XCTAssertNotNil(booking.transactionID)
        }
        let restored = BookingStore(file: file)
        XCTAssertEqual(restored.bookings.map(\.tier), [.standard, .deluxe, .standard])
        XCTAssertEqual(Set(restored.bookings.compactMap(\.transactionID)).count, 3)

        session.askToBuyEnabled = true
        await store.purchase(.deluxe, letter: "R", note: "For Riley")
        XCTAssertNil(store.receipt)
        XCTAssertNil(store.bookings.first?.transactionID)
        let pending = try XCTUnwrap(session.allTransactions().first { $0.state == .deferred })
        listener.cancel()
        await listener.value
        let reopened = BookingStore(file: file)
        let confirmed = expectation(description: "Deferred purchase verified")
        let subscription = reopened.$receipt.compactMap { $0 }.first().sink { _ in confirmed.fulfill() }
        defer { subscription.cancel() }
        let resumed = Task { await reopened.listen() }
        defer { resumed.cancel() }
        try session.approveAskToBuyTransaction(identifier: pending.identifier)
        await fulfillment(of: [confirmed], timeout: 10)
        XCTAssertEqual(reopened.receipt?.note, "For Riley")
        XCTAssertEqual(reopened.receipt?.letter, "R")
        XCTAssertEqual(reopened.receipt?.tier, .deluxe)
        await reopened.recover()
        XCTAssertEqual(reopened.bookings.compactMap(\.transactionID).count, 4)
    }
}
