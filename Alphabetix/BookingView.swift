import SwiftUI
import StoreKit

struct BookingView: View {
    @EnvironmentObject private var store: BookingStore
    @Environment(\.dismiss) private var dismiss
    @State var letter: String
    @State private var tier = Freestyle.standard
    @State private var note = ""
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
                    Text("Test mode • No charge. This request stays on your device and won’t be sent to an artist.")
                }
                Section("Your request") {
                    Picker("Letter", selection: $letter) {
                        ForEach(LetterCalendar.letters, id: \.self) { Text($0) }
                    }
                    TextField("Add a note (optional)", text: $note, axis: .vertical)
                        .lineLimit(3...8).focused($editing)
                }
                Section {
                    Button {
                        editing = false
                        Task { await store.purchase(tier, letter: letter, note: note) }
                    } label: {
                        HStack {
                            Spacer()
                            if store.busy || store.loading {
                                ProgressView()
                            } else {
                                Text("Test purchase • \(price(tier))").bold()
                            }
                            Spacer()
                        }.frame(minHeight: 44)
                    }
                    .disabled(store.products[tier.rawValue] == nil || store.loading)
                    if !store.loading && store.products[tier.rawValue] == nil {
                        #if DEBUG && targetEnvironment(simulator)
                        Text("Run the Alphabetix scheme from Xcode with Freestyles.storekit enabled to test checkout.")
                        Button("Retry StoreKit") { Task { await store.load() } }
                        #else
                        Text("Checkout is available only in the Xcode simulator during development.")
                        #endif
                    }
                    if let message = store.message { Text(message).font(.subheadline) }
                }
                if !store.bookings.isEmpty {
                    Section("Test bookings on this device") {
                        ForEach(store.bookings) { booking in
                            DisclosureGroup {
                                Text(booking.date, format: .dateTime.month().day().year().hour().minute())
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
                Alert(title: Text("Test booking saved"),
                      message: Text("\(booking.tier.name) • \(booking.letter)\nNo charge or artist request was made."),
                      dismissButton: .default(Text("Done")) { dismiss() })
            }
        }
        .fontDesign(.rounded)
        .interactiveDismissDisabled(store.busy)
        .task { await store.load() }
    }
}
