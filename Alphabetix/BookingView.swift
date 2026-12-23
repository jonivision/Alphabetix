import SwiftUI
import StoreKit

struct BookingView: View {
    @EnvironmentObject private var store: BookingStore
    @EnvironmentObject private var account: PersonalStore
    @Environment(\.dismiss) private var dismiss
    @State var letter: String
    @State private var tier = Freestyle.standard
    @State private var note = ""
    @State private var published = false
    @FocusState private var editing: Bool

    private func price(_ option: Freestyle) -> String {
        store.products[option.rawValue]?.displayPrice ?? "$\(option.usd)"
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(Freestyle.allCases, id: \.self) { option in
                        Button { tier = option } label: {
                            HStack(spacing: 12) {
                                Image(systemName: tier == option ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(Color.accentColor)
                                Text(option.name).font(.headline)
                                Spacer()
                                Text(price(option)).font(.headline.monospacedDigit())
                            }
                            .frame(minHeight: 44).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(tier == option ? .isSelected : [])
                    }
                } header: {
                    Text("Choose a freestyle")
                } footer: {
                    if store.localTest {
                        Text(account.linked ? "Test mode • No charge. A demo request will be sent to your local AlphabetiX studio." : "Test mode • No charge. This request stays on your device and won’t be sent to an artist.")
                    }
                }
                Section("Your request") {
                    Picker("Letter", selection: $letter) {
                        ForEach(LetterCalendar.letters, id: \.self) { Text($0) }
                    }
                    TextField("Add a note (optional)", text: $note, axis: .vertical)
                        .lineLimit(3...8).focused($editing)
                    if note.count > 2000 { Text("Notes can contain up to 2,000 characters.").foregroundStyle(.red) }
                }
                Section {
                    Toggle("Publish on delivery", isOn: $published)
                } footer: {
                    Text("Private by default. If published, anyone can download your recording. Your note stays private, but the recording may contain personal details. Copies can’t be recalled.")
                }
                Section {
                    Button {
                        editing = false
                        Task { await store.purchase(tier, letter: letter, note: note, published: published) }
                    } label: {
                        HStack {
                            Spacer()
                            if store.busy || store.loading {
                                ProgressView()
                            } else {
                                Text("\(store.localTest ? "Test purchase" : "Purchase") • \(price(tier))").bold()
                            }
                            Spacer()
                        }.frame(minHeight: 44)
                    }
                    .disabled(store.products[tier.rawValue] == nil || store.loading || note.count > 2000 ||
                              (store.localTest && account.linked && account.space?.demoEnabled != true))
                    if store.localTest && account.linked && account.space?.demoEnabled == false {
                        Text("Demo checkout is disabled on the linked server.")
                    }
                    if !store.loading && store.products[tier.rawValue] == nil {
                        #if DEBUG && targetEnvironment(simulator)
                        Text("Run the Alphabetix scheme from Xcode with Freestyles.storekit enabled to test checkout.")
                        Button("Retry StoreKit") { Task { await store.load() } }
                        #else
                        Text("Checkout needs a linked account and an enabled App Store catalog. Connect in Settings → My space.")
                        #endif
                    }
                    if let message = store.message { Text(message).font(.subheadline) }
                }
                if store.localTest && !account.linked && store.bookings.contains(where: { $0.serverTest != true }) {
                    Section("Test bookings on this device") {
                        ForEach(store.bookings.filter { $0.serverTest != true }) { booking in
                            DisclosureGroup {
                                Text(booking.date, format: .dateTime.month().day().year().hour().minute())
                                Text(booking.published == true ? "Public on delivery" : "Private")
                                if !booking.note.isEmpty { Text(booking.note) }
                            } label: {
                                VStack(alignment: .leading) {
                                    Text("\(booking.tier.name) • \(booking.letter)")
                                    Text(booking.transactionID == nil ? "Unconfirmed" : "Verified test purchase")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .disabled(store.busy)
            .navigationTitle("Book a Freestyle")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }.disabled(store.busy)
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { editing = false }
                }
            }
            .alert(item: $store.receipt) { booking in
                Alert(title: Text(store.localTest ? "Test booking saved" : "Freestyle booked"),
                      message: Text("\(booking.tier.name) • \(booking.letter)\n\(store.localTest && booking.serverTest != true ? "No charge or artist request was made." : "Follow progress in My space.")"),
                      dismissButton: .default(Text("Done")) { dismiss() })
            }
        }
        .fontDesign(.rounded)
        .interactiveDismissDisabled(store.busy)
        .task {
            await store.load()
            await store.recover()
        }
    }
}
