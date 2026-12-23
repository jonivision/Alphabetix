import SwiftUI
import AuthenticationServices

struct PersonalView: View {
    @EnvironmentObject private var account: PersonalStore
    @State private var code = ""
    @State private var draft: Writing?
    @State private var sharing: Order?
    @State private var download: URL?
    @State private var working = false
    let selected: Date

    private var day: String {
        let parts = LetterCalendar().calendar.dateComponents([.year, .month, .day], from: selected)
        return String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
    }

    var body: some View {
        List {
            if let message = account.message { Text(message).foregroundStyle(.secondary) }
            if let space = account.space {
                Section(space.label) {
                    Button("Refresh") { Task { await account.refresh() } }
                    Button("Disconnect iPhone", role: .destructive) { Task { await account.unlink() } }
                }
                if let prefs = space.messages {
                    Section("Optional texts") {
                        if prefs.stopped {
                            Text("Texts stopped. Reply START to your previous message to enable preferences again.")
                        } else {
                            Text("Recurring messages. Rates may apply. Reply STOP to unsubscribe or HELP for help. No purchase requires consent.")
                            preference("Booking and delivery", "sms_bookings_at", prefs.smsBookingsAt)
                            preference("Daily letter", "sms_daily_at", prefs.smsDailyAt)
                            preference("Power letter days", "sms_power_at", prefs.smsPowerAt)
                            preference("Occasional news and offers", "sms_marketing_consent_at", prefs.smsMarketingConsentAt)
                            Text("Letters arrive at 9 AM (\(prefs.timeZone)). Change time zone in My space on the website.")
                        }
                    }
                }
                Text("Link another sign-in method or recovery email in My space on the website.")
                Section("My journal") {
                    Button("Write for \(day)") { edit(day, in: space) }
                    ForEach(space.entries.filter { !$0.key.hasPrefix("page-") }) { entry in
                        Button(entry.key) { draft = entry }
                    }
                }
                Section("Workbook answers") {
                    ForEach(1...12, id: \.self) { page in
                        let key = "page-\(page)"
                        Button { edit(key, in: space) } label: {
                            HStack {
                                Text("Page \(page)")
                                Spacer()
                                if space.entries.contains(where: { $0.key == key }) {
                                    Image(systemName: "checkmark.circle.fill")
                                }
                            }
                        }
                    }
                }
                Section("Freestyles") {
                    if space.bookings.isEmpty { Text("No bookings yet.") }
                    ForEach(space.bookings) { order in
                        VStack(alignment: .leading, spacing: 12) {
                            Text("\(order.tier.capitalized) · \(order.letter) · \(order.status.capitalized)").bold()
                            Button(order.published ? "Make private" : "Publish on delivery") {
                                if order.published { Task { await account.toggle(order) } }
                                else { sharing = order }
                            }
                            if order.status == "delivered" {
                                NavigationLink {
                                    RecordingPlayer(recording: Recording(order), mine: true)
                                } label: {
                                    Label("Play freestyle", systemImage: "play.circle.fill")
                                }
                                Button("Download recording") {
                                    Task {
                                        do {
                                            removeFile()
                                            download = try await account.download(order)
                                        } catch { account.message = error.localizedDescription }
                                    }
                                }
                            }
                        }
                        .buttonStyle(.borderless)
                    }
                    if let download { ShareLink(item: download) { Label("Save or share recording", systemImage: "square.and.arrow.up") } }
                }
            } else if account.linked {
                Button("Retry sync") { Task { await account.refresh() } }
                Button("Disconnect") { Task { await account.unlink() } }
            } else {
                LoginOptions()
                Section("Link your account") {
                    Text("On the AlphabetiX website, open My space and get a one-time pairing code. Your website power letter will be used while connected.")
                    SecureField("Pairing code", text: $code).textInputAutocapitalization(.never)
                    Button("Connect") {
                        working = true
                        Task {
                            defer { working = false }
                            do { try await account.pair(code); code = "" }
                            catch { account.message = error.localizedDescription }
                        }
                    }.disabled(working || code.isEmpty)
                }
            }
        }
        .navigationTitle("My space")
        .navigationBarTitleDisplayMode(.inline)
        .task { await account.refresh() }
        .onDisappear { removeFile() }
        .sheet(item: $draft) { WritingEditor(original: $0) }
        .alert(item: $sharing) { item in
            Alert(title: Text("Publish this freestyle?"),
                  message: Text("Anyone can download the delivered recording, including any personal details in it. Existing copies can’t be recalled."),
                  primaryButton: .default(Text("Publish")) { Task { await account.toggle(item) } },
                  secondaryButton: .cancel())
        }
    }

    private func preference(_ title: String, _ key: String, _ value: Bool) -> some View {
        Toggle(title, isOn: Binding(get: { value }, set: { enabled in
            Task { await account.changeText(key, enabled: enabled) }
        }))
    }

    private func edit(_ key: String, in space: PersonalSpace) {
        draft = space.entries.first { $0.key == key } ?? Writing(key: key, body: "", version: -1)
    }

    private func removeFile() {
        if let download { try? FileManager.default.removeItem(at: download) }
        download = nil
    }
}

private struct LoginOptions: View {
    @EnvironmentObject private var account: PersonalStore
    @State private var kind = "sms"
    @State private var destination = ""
    @State private var code = ""
    @State private var request: LoginRequest?
    @State private var working = false

    var body: some View {
        Section("Sign in or register") {
            if let request {
                if let nonce = request.nonce {
                    SignInWithAppleButton(.continue) { $0.nonce = nonce } onCompletion: { result in
                        guard case .success(let authorization) = result,
                              let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
                              let data = credential.identityToken, let token = String(data: data, encoding: .utf8) else {
                            account.message = "Apple sign-in wasn’t completed."
                            return
                        }
                        run { try await account.confirmLogin(request, value: token) }
                    }.frame(height: 48)
                } else {
                    Text("Enter the six-digit code for \(destination). It expires in 10 minutes.")
                    if let preview = request.previewCode { Text("Local test code: \(preview)") }
                    TextField("Verification code", text: $code).keyboardType(.numberPad).textContentType(.oneTimeCode)
                    Button("Verify and continue") { run { try await account.confirmLogin(request, value: code) } }
                        .disabled(code.count != 6)
                }
                Button("Start over") { self.request = nil; code = ""; account.message = nil }
            } else {
                #if DEBUG && targetEnvironment(simulator)
                Button("Try a test account") { run { try await account.preview() } }
                Text("Local preview · Creates a new account on the demo server. Use fictional details. Data stays on the server after disconnecting.")
                #endif
                Button("Continue with Apple") { run { request = try await account.startLogin("apple") } }
                Picker("Method", selection: $kind) {
                    Text("Phone").tag("sms")
                    Text("Email recovery").tag("email")
                }.pickerStyle(.segmented).onChange(of: kind) { _ in destination = "" }
                if kind == "sms" {
                    TextField("+1 202 555 0126", text: $destination).keyboardType(.phonePad).textContentType(.telephoneNumber)
                    Text("Include your country code. One verification text. Rates may apply. No recurring texts unless you opt in.")
                } else {
                    TextField("Verified email", text: $destination).keyboardType(.emailAddress)
                        .textContentType(.emailAddress).textInputAutocapitalization(.never).autocorrectionDisabled()
                }
                Button("Send code") { run { request = try await account.startLogin(kind, destination: destination) } }
                    .disabled(destination.isEmpty)
            }
            if working { ProgressView() }
        }.disabled(working)
    }

    private func run(_ operation: @escaping @MainActor () async throws -> Void) {
        working = true
        account.message = nil
        Task { @MainActor in
            defer { working = false }
            do { try await operation() } catch { account.message = error.localizedDescription }
        }
    }
}

private struct WritingEditor: View {
    @EnvironmentObject private var account: PersonalStore
    @Environment(\.dismiss) private var dismiss
    let original: Writing
    @State private var text = ""
    @State private var failure: String?
    @State private var saving = false

    var body: some View {
        NavigationStack {
            VStack {
                if let failure { Text(failure) }
                TextEditor(text: $text)
            }
            .padding()
            .navigationTitle(original.key)
            .navigationBarTitleDisplayMode(.inline)
            .onAppear { text = original.body }
            .toolbar {
                Button("Save privately") {
                    saving = true
                    Task {
                        defer { saving = false }
                        do {
                            try await account.write(Writing(key: original.key, body: text, version: original.version))
                            dismiss()
                        } catch { failure = error.localizedDescription }
                    }
                }.disabled(saving || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || text.count > 10000)
            }
        }
    }
}
