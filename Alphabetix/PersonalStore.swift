import Foundation
import Security
import Combine

struct Writing: Codable, Identifiable {
    let key: String
    let body: String
    let version: Int
    var id: String { key }
}

struct Order: Codable, Identifiable {
    let reference: UUID
    let tier: String
    let letter: String
    let status: String
    let published: Bool
    var id: UUID { reference }
    var path: String { "bookings/\(reference.uuidString.lowercased())" }
}

struct LoginRequest: Decodable {
    let id: String
    let nonce: String?
    let previewCode: String?
}

struct TextPreferences: Decodable {
    let smsBookingsAt, smsDailyAt, smsPowerAt, smsMarketingConsentAt, stopped: Bool
    let timeZone: String
}

struct PersonalSpace: Decodable {
    let label: String
    let messages: TextPreferences?
    let powerLetter: String?
    let entries: [Writing]
    let bookings: [Order]
    let appleEnvironment: String?
    let demoEnabled: Bool
}

enum SyncFailure: LocalizedError {
    case unavailable, stale, unauthorized, keychain, verification, limited, provider
    var errorDescription: String? {
        switch self {
        case .verification: "Check the number, address or code. You may need a new code."
        case .limited: "Please wait before requesting another code."
        case .provider: "This sign-in service is unavailable."
        case .unavailable: "Couldn’t sync. Check your connection and try again."
        case .stale: "Another device edited this entry. Copy your draft before refreshing."
        case .unauthorized: "Access expired. Get a new code from My space on the website."
        case .keychain: "Couldn’t save your connection securely."
        }
    }
}

@MainActor
final class PersonalStore: ObservableObject {
    @Published private(set) var space: PersonalSpace?
    @Published private(set) var linked = false
    @Published var message: String?
    private var token: String?
    private let session = URLSession(configuration: .ephemeral)
    private let server: URL?
    private let keychainService: String
    private var revision = 0

    init(keychainService: String = "Alphabetix.Sync") {
        self.keychainService = keychainService
        #if DEBUG && targetEnvironment(simulator)
        server = URL(string: "http://127.0.0.1:3210/api/")
        #else
        if let host = Bundle.main.object(forInfoDictionaryKey: "AlphabetixHost") as? String, !host.isEmpty {
            server = URL(string: "https://\(host)/api/")
        } else {
            server = nil
        }
        #endif
        var query = keychainQuery
        query[kSecReturnData as String] = true
        var result: CFTypeRef?
        if SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data {
            token = String(decoding: data, as: UTF8.self)
            linked = true
        }
    }

    private var keychainQuery: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: keychainService,
         kSecAttrAccount as String: server?.absoluteString ?? "unconfigured"]
    }

    private func clear() {
        revision += 1
        SecItemDelete(keychainQuery as CFDictionary)
        token = nil
        linked = false
        space = nil
    }

    private func call(_ path: String, method: String = "GET", body: [String: Any]? = nil) async throws -> Data {
        guard let server, path == "pair" || path.hasPrefix("auth/") || token != nil else { throw SyncFailure.unavailable }
        let credential = token
        var request = URLRequest(url: server.appending(path: path))
        request.httpMethod = method
        request.timeoutInterval = 20
        if let credential { request.setValue("Bearer \(credential)", forHTTPHeaderField: "Authorization") }
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let (data, response) = try await session.data(for: request)
        guard credential == token, let http = response as? HTTPURLResponse else { throw SyncFailure.unavailable }
        switch http.statusCode {
        case 200..<300: return data
        case 401:
            clear()
            throw SyncFailure.unauthorized
        case 409: throw SyncFailure.stale
        case 422 where path.hasPrefix("auth/"): throw SyncFailure.verification
        case 429: throw SyncFailure.limited
        case 503: throw SyncFailure.provider
        default: throw SyncFailure.unavailable
        }
    }

    #if DEBUG && targetEnvironment(simulator)
    func preview() async throws {
        let data = try await call("auth/preview", method: "POST", body: [:])
        try await connect(data)
    }
    #endif

    func startLogin(_ kind: String, destination: String = "") async throws -> LoginRequest {
        let data = try await call("auth/start", method: "POST", body: ["kind": kind, "destination": destination])
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(LoginRequest.self, from: data)
    }

    func confirmLogin(_ request: LoginRequest, value: String) async throws {
        let field = request.nonce == nil ? "verification_code" : "identity_token"
        let data = try await call("auth/confirm", method: "POST", body: ["challenge": request.id, field: value])
        try await connect(data)
    }

    func changeText(_ key: String, enabled: Bool) async {
        do { try await sync("messages", method: "PATCH", body: [key: enabled]) }
        catch { message = error.localizedDescription }
    }

    func pair(_ code: String) async throws {
        let data = try await call("pair", method: "POST", body: ["pairing_code": code.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)])
        try await connect(data)
    }

    private func connect(_ data: Data) async throws {
        struct Connection: Decodable { let token: String }
        let connection = try JSONDecoder().decode(Connection.self, from: data)
        clear()
        var item = keychainQuery
        item[kSecValueData as String] = Data(connection.token.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        guard SecItemAdd(item as CFDictionary, nil) == errSecSuccess else { throw SyncFailure.keychain }
        token = connection.token
        linked = true
        await refresh()
    }

    func unlink() async {
        do {
            _ = try await call("me", method: "DELETE")
            message = nil
        } catch {
            message = "Disconnected locally. Revoke phone access on the website too."
        }
        clear()
    }

    func refresh() async {
        guard linked else { return }
        do { try await sync("me", method: "GET") }
        catch { message = error.localizedDescription }
    }

    private func sync(_ path: String, method: String, body: [String: Any]? = nil) async throws {
        revision += 1
        let current = revision
        let data = try await call(path, method: method, body: body)
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        guard current == revision else { return }
        space = try decoder.decode(PersonalSpace.self, from: data)
        message = nil
    }

    func setPower(_ letter: String) async {
        do { try await sync("me", method: "PATCH", body: ["power_letter": letter]) }
        catch { message = error.localizedDescription }
    }

    func write(_ draft: Writing) async throws {
        try await sync("entries", method: "POST", body: ["key": draft.key, "body": draft.body, "version": draft.version])
    }

    func toggle(_ order: Order) async {
        do { try await sync(order.path, method: "PATCH", body: ["published": !order.published]) }
        catch { message = error.localizedDescription }
    }

    func draft(tier: Freestyle, letter: String, note: String, published: Bool, demo: Bool) async throws -> UUID {
        struct Draft: Decodable { let reference: UUID }
        let data = try await call("bookings", method: "POST", body: [
            "tier": tier == .standard ? "standard" : "deluxe", "letter": letter, "note": note, "published": published, "demo": demo
        ])
        return try JSONDecoder().decode(Draft.self, from: data).reference
    }

    #if DEBUG && targetEnvironment(simulator)
    func confirmDemo(_ id: UUID) async throws {
        _ = try await call("bookings/\(id.uuidString.lowercased())/demo", method: "POST")
        await refresh()
    }
    #endif

    func verify(_ reference: UUID, signed: String) async throws {
        _ = try await call("bookings/\(reference.uuidString.lowercased())/verify", method: "POST",
                           body: ["signed_transaction": signed])
        await refresh()
    }

    func publicRecordings() async throws -> [Recording] {
        guard let server else { throw SyncFailure.unavailable }
        let url = server.deletingLastPathComponent().appending(path: "gallery.json")
        let (data, response) = try await session.data(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw SyncFailure.unavailable }
        return try JSONDecoder().decode([Recording].self, from: data)
    }

    func download(_ order: Order) async throws -> URL {
        try await recordingFile(Recording(order), mine: true)
    }

    func recordingFile(_ recording: Recording, mine: Bool) async throws -> URL {
        guard let server else { throw SyncFailure.unavailable }
        let base = mine ? server : server.deletingLastPathComponent()
        let credential = token
        var request = URLRequest(url: base.appending(path: "bookings/\(recording.id.uuidString.lowercased())/download"))
        if mine {
            guard let credential else { throw SyncFailure.unauthorized }
            request.setValue("Bearer \(credential)", forHTTPHeaderField: "Authorization")
        }
        let (temporary, response) = try await session.download(for: request)
        try Task.checkCancellation()
        let formats = ["audio/mpeg": "mp3", "audio/mp4": "m4a", "audio/x-wav": "wav", "audio/wav": "wav", "video/mp4": "mp4"]
        guard !mine || credential == token, (response as? HTTPURLResponse)?.statusCode == 200,
              let ext = formats[response.mimeType ?? ""] else { throw SyncFailure.unavailable }
        let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
            .appendingPathExtension(ext)
        try FileManager.default.moveItem(at: temporary, to: url)
        return url
    }
}
