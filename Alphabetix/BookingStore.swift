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
    var published: Bool?
    var serverTest: Bool?
    var transactionID: UInt64?
}

@MainActor
final class BookingStore: ObservableObject {
    let personal: PersonalStore
    var localTest: Bool {
        #if DEBUG && targetEnvironment(simulator)
        true
        #else
        false
        #endif
    }
    @Published private(set) var products: [String: Product] = [:]
    @Published private(set) var bookings: [Booking] = []
    @Published private(set) var busy = false
    @Published private(set) var loading = false
    @Published var message: String?
    @Published var receipt: Booking?
    private let file: URL
    private var storageAvailable = true

    init(file: URL = URL.applicationSupportDirectory.appending(path: "test-bookings.json"), personal: PersonalStore = PersonalStore()) {
        self.personal = personal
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
        guard !loading else { return }
        if personal.linked { await personal.refresh() }
        if !localTest {
            guard personal.space?.appleEnvironment != nil else { products = [:]; return }
        }
        guard storageAvailable else { return }
        loading = true
        defer { loading = false }
        do {
            let items = try await Product.products(for: Freestyle.allCases.map(\.rawValue))
            products = Dictionary(uniqueKeysWithValues: items.filter { $0.type == .consumable }.map { ($0.id, $0) })
        } catch {
            products = [:]
        }
    }

    func purchase(_ tier: Freestyle, letter: String, note: String, published: Bool = false) async {
        guard !busy, storageAvailable, LetterCalendar.letters.contains(letter), note.count <= 2000,
              let product = products[tier.rawValue] else { return }
        busy = true
        defer { busy = false }
        message = nil
        receipt = nil
        let reference: UUID
        let serverTest = localTest && personal.linked
        do {
            if localTest && !serverTest {
                reference = UUID()
            } else {
                guard serverTest ? personal.space?.demoEnabled == true : personal.space?.appleEnvironment != nil else {
                    throw SyncFailure.unavailable
                }
                reference = try await personal.draft(tier: tier, letter: letter, note: note, published: published, demo: serverTest)
            }
        } catch {
            message = "Couldn’t save this request to your account. Checkout hasn’t started."
            return
        }
        let draft = Booking(id: reference, tier: tier, letter: letter,
                            note: serverTest ? "" : note.trimmingCharacters(in: .whitespacesAndNewlines),
                            date: .now, published: published, serverTest: serverTest)
        // Persist before calling StoreKit so delayed approvals retain the original form.
        do {
            if localTest { try save([draft] + bookings) }
        } catch {
            message = "Couldn’t save this request. Checkout hasn’t started."
            return
        }
        do {
            switch try await product.purchase(options: [.appAccountToken(draft.id)]) {
            case .success(let result):
                await record(result)
            case .pending:
                message = "Awaiting approval. Your request has been saved."
            case .userCancelled:
                try discard(draft)
                message = "Checkout cancelled. Your form is still here."
            @unknown default:
                message = "StoreKit hasn’t confirmed the purchase."
            }
        } catch {
            do {
                try discard(draft)
                message = "Checkout failed. Check your orders before trying again."
            } catch {
                message = "Couldn’t update local bookings. Reopen the app before trying again."
            }
        }
    }

    private func discard(_ draft: Booking) throws {
        guard localTest else { return }
        try save(bookings.filter { $0.id != draft.id || $0.transactionID != nil })
    }

    func listen() async {
        // Subscribe immediately so approvals arriving during recovery aren't missed.
        let recovery = Task { await recover() }
        defer { recovery.cancel() }
        for await result in Transaction.updates { await record(result) }
    }

    func recover() async {
        for await result in Transaction.unfinished { await record(result) }
    }

    private func record(_ result: VerificationResult<Transaction>) async {
        if !localTest {
            guard case .verified(let transaction) = result,
                  transaction.revocationDate == nil, let id = transaction.appAccountToken,
                  let tier = Freestyle(rawValue: transaction.productID) else {
                message = "Unverified transaction. No booking was confirmed."
                return
            }
            do {
                try await personal.verify(id, signed: result.jwsRepresentation)
                await transaction.finish()
                if let order = personal.space?.bookings.first(where: { $0.id == id }) {
                    receipt = Booking(id: id, tier: tier, letter: order.letter, note: "",
                                      date: transaction.purchaseDate, published: order.published, transactionID: transaction.id)
                }
                message = "Booking confirmed. See My space for updates."
            } catch {
                message = "Payment awaits server verification. Reconnect the original account and reopen this form to retry."
            }
            return
        }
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
        do {
            #if DEBUG && targetEnvironment(simulator)
            if bookings[index].serverTest == true { try await personal.confirmDemo(token) }
            #endif
            guard let current = bookings.firstIndex(where: { $0.id == token }) else { return }
            var updated = bookings
            updated[current].transactionID = transaction.id
            try save(updated)
            receipt = updated[current]
            message = nil
            await transaction.finish()
        } catch {
            message = "StoreKit verified your purchase. Reopen the app to retry saving it."
        }
    }
}
