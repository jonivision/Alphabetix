import SwiftUI
import AVKit

struct Recording: Decodable, Identifiable {
    let reference: UUID
    let tier: String
    let letter: String
    var id: UUID { reference }
    var title: String { tier == "deluxe" ? "Deluxe Freestyle" : "Alphabetix Freestyle" }

    init(_ order: Order) {
        reference = order.reference
        tier = order.tier
        letter = order.letter
    }
}

struct FreestyleViewer: View {
    @EnvironmentObject private var account: PersonalStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @State private var mine = false
    @State private var gallery: [Recording] = []
    @State private var loading = true
    @State private var failed = false
    let selected: Date

    private var recordings: [Recording] {
        guard mine else { return gallery }
        return account.space?.bookings.filter { $0.status == "delivered" }.map(Recording.init) ?? []
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    Picker("Collection", selection: $mine) {
                        Text("Public").tag(false)
                        Text("Mine").tag(true)
                    }.pickerStyle(.segmented)
                    if mine && !account.linked {
                        placeholder("lock.fill", "Your recordings", "Connect to see your delivered freestyles, including private ones.")
                        NavigationLink("Connect in My space") { PersonalView(selected: selected) }
                            .buttonStyle(.borderedProminent)
                    } else if loading && recordings.isEmpty {
                        ProgressView("Loading freestyles…").padding(.top, 64)
                    } else if failed && recordings.isEmpty {
                        placeholder("wifi.exclamationmark", "Can’t load recordings", "Check your connection, then try again.")
                        Button("Retry") { Task { await reload() } }.buttonStyle(.bordered)
                    } else if recordings.isEmpty {
                        placeholder("waveform", mine ? "No deliveries yet" : "No public freestyles yet",
                                    mine ? "Your recordings will appear here when the artist delivers them." :
                                    "When someone shares their freestyle, you’ll find it here.")
                    } else {
                        if failed { Text("Couldn’t refresh. Pull down to retry.").foregroundStyle(.secondary) }
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 148), spacing: 14)], spacing: 20) {
                            ForEach(recordings) { recording in
                                NavigationLink {
                                    RecordingPlayer(recording: recording, mine: mine)
                                } label: {
                                    VStack(alignment: .leading, spacing: 8) {
                                        LetterCover(recording: recording)
                                            .overlay(alignment: .bottomTrailing) {
                                                Image(systemName: "play.circle.fill").font(.title)
                                                    .foregroundStyle(.white).padding(12)
                                            }
                                        Text(recording.title).font(.subheadline.bold())
                                        if mine {
                                            let shared = account.space?.bookings.first { $0.id == recording.id }?.published == true
                                            Label(shared ? "Public" : "Private", systemImage: shared ? "globe" : "lock.fill")
                                                .font(.caption).foregroundStyle(.secondary)
                                        }
                                    }
                                }.buttonStyle(.plain)
                            }
                        }
                    }
                    if mine && account.linked {
                        NavigationLink("Bookings & privacy") { PersonalView(selected: selected) }
                    }
                }.padding()
            }
            .refreshable { await reload() }
            .navigationTitle("Freestyles")
            .toolbar { Button("Done") { dismiss() } }
            .task(id: mine) { await reload() }
            .onChange(of: phase) { state in
                if state == .active { Task { await reload() } }
            }
        }
    }

    private func placeholder(_ symbol: String, _ title: String, _ text: String) -> some View {
        VStack(spacing: 12) {
            Image(systemName: symbol).font(.largeTitle).foregroundStyle(.indigo)
            Text(title).font(.title2.bold())
            Text(text).foregroundStyle(.secondary).frame(maxWidth: 340)
        }.multilineTextAlignment(.center).padding(.top, 60)
    }

    private func reload() async {
        loading = true
        failed = false
        if mine {
            await account.refresh()
            guard !Task.isCancelled, mine else { return }
            failed = account.message != nil
        } else {
            do {
                let result = try await account.publicRecordings()
                guard !Task.isCancelled, !mine else { return }
                gallery = result
            } catch {
                guard !Task.isCancelled, !mine else { return }
                failed = true
            }
        }
        loading = false
    }
}

private struct LetterCover: View {
    let recording: Recording

    var body: some View {
        let hue = Double((recording.letter.utf8.first ?? 65) % 26) / 26
        RoundedRectangle(cornerRadius: 24, style: .continuous)
            .fill(LinearGradient(colors: [Color(hue: hue, saturation: 0.68, brightness: 0.86), .indigo, .black],
                                 startPoint: .topLeading, endPoint: .bottomTrailing))
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                GeometryReader { geometry in
                    ZStack {
                        ForEach(1...5, id: \.self) { ring in
                            Circle().stroke(.white.opacity(0.18)).padding(CGFloat(ring) * geometry.size.width * 0.037)
                        }
                        Text(recording.letter).font(.system(size: geometry.size.width * 0.52, weight: .black, design: .rounded))
                            .foregroundStyle(.white)
                    }
                }
            }
            .accessibilityLabel("Letter \(recording.letter)")
    }
}

@MainActor
final class Playback: ObservableObject {
    @Published private(set) var file: URL?
    @Published private(set) var video = false
    @Published var failed = false
    let player = AVPlayer()

    func prepare(_ recording: Recording, mine: Bool, account: PersonalStore) async {
        stop()
        failed = false
        do {
            let url = try await account.recordingFile(recording, mine: mine)
            var retained = false
            defer { if !retained { try? FileManager.default.removeItem(at: url) } }
            let asset = AVURLAsset(url: url)
            guard try await asset.load(.isPlayable) else { throw SyncFailure.unavailable }
            let hasVideo = try await !asset.loadTracks(withMediaType: .video).isEmpty
            try Task.checkCancellation()
            player.replaceCurrentItem(with: AVPlayerItem(asset: asset))
            video = hasVideo
            file = url
            retained = true
        } catch {
            if !Task.isCancelled { failed = true }
        }
    }

    func play() {
        // Let AVPlayer activate the session when the item is ready.
        try? AVAudioSession.sharedInstance().setCategory(.playback)
        player.play()
    }

    func stop() {
        player.pause()
        player.replaceCurrentItem(with: nil)
        if let file { try? FileManager.default.removeItem(at: file) }
        file = nil
    }
}

struct RecordingPlayer: View {
    @EnvironmentObject private var account: PersonalStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @StateObject private var playback = Playback()
    @State private var attempt = 0
    let recording: Recording
    let mine: Bool

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                if playback.failed {
                    Label("Unable to play this recording", systemImage: "exclamationmark.circle").font(.headline)
                    Text("Check your connection. This freestyle may no longer be available.").foregroundStyle(.secondary)
                    Button("Try again") { attempt += 1 }.buttonStyle(.bordered)
                } else if let file = playback.file, let item = playback.player.currentItem {
                    Group {
                        if playback.video {
                            VideoPlayer(player: playback.player)
                                .frame(height: 330).clipShape(RoundedRectangle(cornerRadius: 18))
                        } else {
                            LetterCover(recording: recording).frame(maxWidth: 320)
                            AudioControls(player: playback.player)
                        }
                    }
                    .onReceive(item.publisher(for: \.status)) { status in
                        if status == .failed { playback.failed = true }
                    }
                    Text(recording.title).font(.title2.bold())
                    ShareLink(item: file) { Label("Save or share a copy", systemImage: "square.and.arrow.up") }
                        .buttonStyle(.bordered)
                    if mine {
                        Text("Sharing a copy doesn’t change your gallery settings.").font(.footnote).foregroundStyle(.secondary)
                    }
                } else {
                    LetterCover(recording: recording).frame(maxWidth: 320)
                    ProgressView("Preparing recording…")
                }
            }
            .multilineTextAlignment(.center).padding().frame(maxWidth: 640)
        }
        .navigationTitle("Letter \(recording.letter)").navigationBarTitleDisplayMode(.inline)
        .task(id: attempt) {
            await playback.prepare(recording, mine: mine, account: account)
            guard !Task.isCancelled, playback.file != nil else { return }
            if phase == .active { playback.play() }
        }
        .onChange(of: phase) { if $0 != .active { playback.player.pause() } }
        .onChange(of: account.linked) { if mine && !$0 { playback.stop(); dismiss() } }
        .onDisappear { playback.stop() }
    }
}

private struct AudioControls: View {
    let player: AVPlayer
    @State private var scrub: Double?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.25)) { _ in
            let duration = player.currentItem?.duration.seconds ?? 0
            let end = duration.isFinite && duration > 0 ? duration : 0
            let elapsed = player.currentTime().seconds
            let position = scrub ?? (elapsed.isFinite ? min(end, max(0, elapsed)) : 0)
            let playing = player.timeControlStatus != .paused
            VStack {
                Slider(value: Binding(get: { position }, set: { scrub = $0 }), in: 0...max(0.01, end)) { editing in
                    if !editing, let scrub { seek(scrub); self.scrub = nil }
                }.disabled(end == 0).accessibilityLabel("Playback position")
                HStack { Text(clock(position)); Spacer(); Text(clock(end)) }
                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                HStack(spacing: 32) {
                    Button { seek(max(0, position - 10)) } label: { Image(systemName: "gobackward.10") }
                        .accessibilityLabel("Back 10 seconds")
                    Button {
                        if playing { player.pause() }
                        else {
                            if end > 0 && position >= end - 0.05 { seek(0) }
                            player.play()
                        }
                    } label: {
                        Image(systemName: playing ? "pause.circle.fill" : "play.circle.fill").font(.system(size: 58))
                    }.accessibilityLabel(playing ? "Pause" : "Play")
                    Button { seek(min(end, position + 10)) } label: { Image(systemName: "goforward.10") }
                        .accessibilityLabel("Forward 10 seconds")
                }.font(.title).buttonStyle(.plain)
            }
        }.frame(maxWidth: 400)
    }

    private func seek(_ seconds: Double) {
        player.seek(to: CMTime(seconds: seconds, preferredTimescale: 600))
    }

    private func clock(_ seconds: Double) -> String {
        String(format: "%d:%02d", Int(seconds) / 60, Int(seconds) % 60)
    }
}
