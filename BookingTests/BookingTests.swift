import XCTest
import AVFoundation
import StoreKit
import StoreKitTest
import Combine
@testable import Alphabetix

final class BookingTests: XCTestCase {
    @MainActor
    func testFreestylePlayback() async throws {
        guard let code = ProcessInfo.processInfo.environment["ALPHABETIX_VIEWER_CODE"] else {
            throw XCTSkip("Local gallery fixture: public W audio and private V video")
        }
        let account = PersonalStore(keychainService: "Alphabetix.Playback.Tests")
        let gallery = try await account.publicRecordings()
        let audio = try XCTUnwrap(gallery.first { $0.letter == "W" })
        let playback = Playback()
        defer { playback.stop() }
        await playback.prepare(audio, mine: false, account: account)
        let file = try XCTUnwrap(playback.file)
        XCTAssertFalse(playback.video)
        XCTAssertNotNil(playback.player.currentItem)
        playback.stop()
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        try await account.pair(code)
        let video = try XCTUnwrap(account.space?.bookings.first { $0.letter == "V" })
        XCTAssertFalse(gallery.contains { $0.id == video.id })
        await playback.prepare(Recording(video), mine: false, account: account)
        XCTAssertTrue(playback.failed)
        XCTAssertNil(playback.file)
        await playback.prepare(Recording(video), mine: true, account: account)
        let privateFile = try XCTUnwrap(playback.file)
        XCTAssertTrue(playback.video)
        let ready = expectation(description: "Video playback advances")
        let observer = playback.player.addBoundaryTimeObserver(
            forTimes: [NSValue(time: CMTime(seconds: 0.1, preferredTimescale: 600))],
            queue: .main
        ) { ready.fulfill() }
        playback.play()
        await fulfillment(of: [ready], timeout: 8)
        playback.player.removeTimeObserver(observer)
        playback.stop()
        XCTAssertFalse(FileManager.default.fileExists(atPath: privateFile.path))
        await account.unlink()
        await playback.prepare(Recording(video), mine: true, account: account)
        XCTAssertNil(playback.file)
    }

    #if DEBUG && targetEnvironment(simulator)
    @MainActor
    func testLocalPreview() async throws {
        guard ProcessInfo.processInfo.environment["ALPHABETIX_TEST_PREVIEW"] == "1" else {
            throw XCTSkip("Optional: run with local Rails in demo mode")
        }
        let account = PersonalStore(keychainService: "Alphabetix.Preview.Tests")
        try await account.preview()
        XCTAssertTrue(account.space?.label.hasPrefix("preview-") == true)
        XCTAssertEqual(account.space?.entries.count, 0)
        await account.setPower("X")
        XCTAssertEqual(account.space?.powerLetter, "X")
        await account.unlink()
        XCTAssertFalse(account.linked)
    }
    #endif

    @MainActor
    func testLocalPhoneLogin() async throws {
        guard let phone = ProcessInfo.processInfo.environment["ALPHABETIX_TEST_PHONE"] else {
            throw XCTSkip("Optional: use a fictional phone with the local demo API")
        }
        let account = PersonalStore(keychainService: "Alphabetix.SMS.Tests")
        let request = try await account.startLogin("sms", destination: phone)
        let code = try XCTUnwrap(request.previewCode)
        try await account.confirmLogin(request, value: code)
        XCTAssertEqual(account.space?.messages?.smsDailyAt, false)
        await account.changeText("sms_daily_at", enabled: true)
        XCTAssertEqual(account.space?.messages?.smsDailyAt, true)
        XCTAssertEqual(account.space?.messages?.smsMarketingConsentAt, false)
        await account.unlink()
        XCTAssertFalse(account.linked)
    }

    @MainActor
    func testRailsSync() async throws {
        guard let code = ProcessInfo.processInfo.environment["ALPHABETIX_TEST_CODE"] else {
            throw XCTSkip("Optional: pair a disposable account on localhost:3210")
        }
        let account = PersonalStore(keychainService: "Alphabetix.Sync.Tests")
        try await account.pair(code)
        await account.setPower("J")
        XCTAssertEqual(account.space?.powerLetter, "J")
        try await account.write(Writing(key: "page-1", body: "A test answer", version: -1))
        try await account.write(Writing(key: "2026-12-23", body: "A test journal", version: -1))
        await account.refresh()
        XCTAssertEqual(account.space?.entries.count, 2)
        XCTAssertEqual(account.space?.bookings.first?.letter, "B")
        let order = try XCTUnwrap(account.space?.bookings.first)
        await account.toggle(order)
        XCTAssertEqual(account.space?.bookings.first?.published, true)
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "Freestyles", withExtension: "storekit"))
        let session = try SKTestSession(contentsOf: url)
        session.resetToDefaultState()
        session.disableDialogs = true
        session.clearTransactions()
        defer { session.clearTransactions() }
        let file = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        let store = BookingStore(file: file, personal: account)
        let listener = Task { await store.listen() }
        defer { listener.cancel() }
        await store.load()
        await store.purchase(.deluxe, letter: "J", note: "Demo dedication", published: false)
        XCTAssertNotNil(store.receipt, store.message ?? "Missing demo booking")
        XCTAssertEqual(account.space?.bookings.first?.status, "paid")
        XCTAssertEqual(account.space?.bookings.first?.published, false)
        await account.unlink()
        XCTAssertFalse(account.linked)
    }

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
        let store = BookingStore(file: file, personal: PersonalStore(keychainService: "Alphabetix.Offline.Tests"))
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
            await store.purchase(tier, letter: "Q", note: "  For a birthday  ", published: tier == .deluxe)
            let booking = try XCTUnwrap(store.receipt, store.message ?? "No receipt")
            XCTAssertEqual(booking.letter, "Q")
            XCTAssertEqual(booking.tier, tier)
            XCTAssertEqual(booking.note, "For a birthday")
            XCTAssertEqual(booking.published, tier == .deluxe)
            XCTAssertNotNil(booking.transactionID)
        }
        let restored = BookingStore(file: file, personal: PersonalStore(keychainService: "Alphabetix.Offline.Tests"))
        XCTAssertEqual(restored.bookings.map(\.tier), [.standard, .deluxe, .standard])
        XCTAssertEqual(Set(restored.bookings.compactMap(\.transactionID)).count, 3)

        session.askToBuyEnabled = true
        await store.purchase(.deluxe, letter: "R", note: "For Riley")
        XCTAssertNil(store.receipt)
        XCTAssertNil(store.bookings.first?.transactionID)
        let pending = try XCTUnwrap(session.allTransactions().first { $0.state == .deferred })
        listener.cancel()
        await listener.value
        let reopened = BookingStore(file: file, personal: PersonalStore(keychainService: "Alphabetix.Offline.Tests"))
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
