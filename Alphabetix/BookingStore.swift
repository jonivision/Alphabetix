import Foundation
import StoreKit
import Combine

enum Freestyle: String, CaseIterable, Codable {
    case standard = "alphabetix.freestyle.standard"
    case deluxe = "alphabetix.freestyle.deluxe"

    var name: String { self == .standard ? "Alphabetix Freestyle" : "Deluxe Freestyle" }
    var usd: Int { self == .standard ? 50 : 150 }
}

struct Booking: Codable, Identifiable {
    let id: UUID
    let tier: Freestyle
    let letter: String
    let note: String
    let date: Date
    var transactionID: UInt64?
}

@MainActor
final class BookingStore: ObservableObject {
    @Published private(set) var products: [String: Product] = [:]
    @Published private(set) var bookings: [Booking] = []
    @Published private(set) var busy = false
    @Published private(set) var loading = false
    @Published var message: String?
    @Published var receipt: Booking?
    private let file: URL
    private var storageAvailable = true

    init(file: URL = URL.applicationSupportDirectory.appending(path: "test-bookings.json")) {
        self.file = file
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            if FileManager.default.fileExists(atPath: file.path) {
                bookings = try JSONDecoder().decode([Booking].self, from: Data(contentsOf: file))
            }
        } catch {
            storageAvailable = false
            message = "Saved test bookings couldn’t be opened. Checkout is disabled to protect them."
        }
    }

    private func save(_ updated: [Booking]) throws {
        try JSONEncoder().encode(updated).write(to: file, options: [.atomic, .completeFileProtection])
        bookings = updated
    }

    func load() async {
        #if DEBUG && targetEnvironment(simulator)
        guard storageAvailable, !loading else { return }
        loading = true
        defer { loading = false }
        do {
            let items = try await Product.products(for: Freestyle.allCases.map(\.rawValue))
            products = Dictionary(uniqueKeysWithValues: items.filter { $0.type == .consumable }.map { ($0.id, $0) })
        } catch {
            products = [:]
        }
        #endif
    }

    func purchase(_ tier: Freestyle, letter: String, note: String) async {
        #if DEBUG && targetEnvironment(simulator)
        guard !busy, storageAvailable, LetterCalendar.letters.contains(letter),
              let product = products[tier.rawValue] else { return }
        busy = true
        defer { busy = false }
        message = nil
        receipt = nil
        let draft = Booking(id: UUID(), tier: tier, letter: letter,
                            note: note.trimmingCharacters(in: .whitespacesAndNewlines), date: .now)
        // Persist before calling StoreKit so delayed approvals retain the original form.
        do {
            try save([draft] + bookings)
        } catch {
            message = "Couldn’t save this request. Checkout hasn’t started."
            return
        }
        do {
            switch try await product.purchase(options: [.appAccountToken(draft.id)]) {
            case .success(let result):
                await record(result)
            case .pending:
                message = "Awaiting approval. Your test request is saved on this device."
            case .userCancelled:
                try discard(draft)
                message = "Checkout cancelled. Your form is still here."
            @unknown default:
                message = "StoreKit hasn’t confirmed the purchase."
            }
        } catch {
            do {
                try discard(draft)
                message = "Test checkout failed. Please try again."
            } catch {
                message = "Couldn’t update local bookings. Reopen the app before trying again."
            }
        }
        #endif
    }

    private func discard(_ draft: Booking) throws {
        try save(bookings.filter { $0.id != draft.id || $0.transactionID != nil })
    }

    func listen() async {
        #if DEBUG && targetEnvironment(simulator)
        // Subscribe immediately so approvals arriving during recovery aren't missed.
        let recovery = Task { await recover() }
        defer { recovery.cancel() }
        for await result in Transaction.updates { await record(result) }
        #endif
    }

    func recover() async {
        #if DEBUG && targetEnvironment(simulator)
        for await result in Transaction.unfinished { await record(result) }
        #endif
    }

    private func record(_ result: VerificationResult<Transaction>) async {
        guard case .verified(let transaction) = result,
              transaction.environment == .xcode, transaction.revocationDate == nil,
              let token = transaction.appAccountToken,
              let index = bookings.firstIndex(where: { $0.id == token && $0.tier.rawValue == transaction.productID })
        else {
            message = "No matching verified Xcode purchase was found. No booking was confirmed."
            return
        }
        if let existing = bookings[index].transactionID {
            if existing == transaction.id { await transaction.finish() }
            return
        }
        var updated = bookings
        updated[index].transactionID = transaction.id
        do {
            try save(updated)
            receipt = updated[index]
            message = nil
            await transaction.finish()
        } catch {
            message = "StoreKit verified your purchase. Reopen the app to retry saving it."
        }
    }
}
