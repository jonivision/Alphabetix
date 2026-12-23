import SwiftUI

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
                Section(space.email) {
                    Button("Refresh") { Task { await account.refresh() } }
                    Button("Disconnect iPhone", role: .destructive) { Task { await account.unlink() } }
                }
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

    private func edit(_ key: String, in space: PersonalSpace) {
        draft = space.entries.first { $0.key == key } ?? Writing(key: key, body: "", version: -1)
    }

    private func removeFile() {
        if let download { try? FileManager.default.removeItem(at: download) }
        download = nil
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
