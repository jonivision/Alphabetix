import SwiftUI

struct ContentView: View {
    @Environment(\.scenePhase) private var phase
    @Environment(\.openURL) private var openURL
    // Retain the original preferences so existing installs keep their selections.
    @AppStorage("theem") private var theme = "system"
    @AppStorage("powerLetter") private var localPower = ""
    @EnvironmentObject private var account: PersonalStore
    private var power: String { account.linked ? account.space?.powerLetter ?? "" : localPower }
    @AppStorage("reminders") private var reminders = true
    @State private var today = Date.now
    @State private var selection = Date.now
    @State private var days = LetterCalendar()
    @State private var permission = false
    @State private var requesting = false
    @State private var failed = false
    @State private var settings = false
    @State private var jump = false
    @State private var booking = false
    @State private var viewing = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    private var dark: Bool { scheme == .dark }
    private var ink: Color { dark ? .white : Color(red: 0.09, green: 0.12, blue: 0.29) }
    private var accent: Color { dark ? .cyan : .indigo }

    private var calendar: Calendar { days.calendar }
    private var month: Date { days.month(containing: selection) }
    private var isToday: Bool { calendar.isDate(selection, inSameDayAs: today) }

    var body: some View {
        GeometryReader { proxy in
            let wide = proxy.size.width >= 610 && !typeSize.isAccessibilitySize
            let compact = !wide && proxy.size.height < 710 && !typeSize.isAccessibilitySize
            let layout = wide ? AnyLayout(HStackLayout(spacing: 24)) : AnyLayout(VStackLayout(spacing: compact ? 12 : 22))
            let side = wide ? min(350, proxy.size.width * 0.39) : compact ? 90 : min(200, max(126, proxy.size.height * 0.20))
            VStack(spacing: 0) {
                header
                ScrollView {
                    layout {
                        dial(side: side, wide: wide, compact: compact)
                            .frame(width: wide ? min(510, (proxy.size.width - 52) / 2) : nil)
                        VStack(spacing: 14) {
                            monthControls
                            grid
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 16)
                        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 32))
                        .overlay { RoundedRectangle(cornerRadius: 32).stroke(.white.opacity(dark ? 0.2 : 0.65)) }
                        .shadow(color: .indigo.opacity(0.08), radius: 16, y: 10)
                        .frame(maxWidth: 510)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, compact ? 6 : 12)
                    .frame(maxWidth: .infinity, minHeight: max(0, proxy.size.height - 130))
                }
                .scrollIndicators(.hidden)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) { freestyleActions }.fixedSize(horizontal: true, vertical: false)
                    VStack(spacing: 6) { freestyleActions }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 8)
            }
            .foregroundStyle(ink)
            .fontDesign(.rounded)
        }
        .background { sky.ignoresSafeArea() }
        .sheet(isPresented: $settings) { preferences }
        .sheet(isPresented: $viewing) { FreestyleViewer(selected: selection) }
        .sheet(isPresented: $booking) {
            BookingView(letter: days.letter(on: selection))
        }
        .sheet(isPresented: $jump) {
            NavigationStack {
                DatePicker("Jump to date", selection: $selection, in: days.start..., displayedComponents: .date)
                    .datePickerStyle(.graphical).padding()
                    .navigationTitle("Jump to date").navigationBarTitleDisplayMode(.inline)
                    .toolbar { Button("Done") { jump = false } }
            }
            .presentationDetents([.medium, .large])
        }
        .environment(\.calendar, calendar)
        .preferredColorScheme(theme == "dark" ? .dark : theme == "lite" ? .light : nil)
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
            updateDate()
        }
        .task(id: phase) {
            if phase == .active {
                updateDate()
                await account.refresh()
            }
        }
        .task(id: Refresh(active: phase == .active, enabled: reminders, request: requesting, date: today)) {
            guard phase == .active else { return }
            do {
                let allowed = try await Reminders.refresh(enabled: reminders, requestPermission: requesting)
                try Task.checkCancellation()
                permission = allowed
                failed = false
                if allowed { requesting = false }
            } catch {
                if !Task.isCancelled { failed = true }
            }
        }
    }

    @ViewBuilder private var freestyleActions: some View {
        Button { viewing = true } label: {
            Label("Freestyles", systemImage: "play.circle.fill")
                .font(.headline).padding(.horizontal, 18).frame(minHeight: 48)
        }.liquidControl()
        Button { booking = true } label: {
            Label("Book a Freestyle", systemImage: "waveform")
                .font(.headline).padding(.horizontal, 16).frame(minHeight: 48)
        }.liquidControl()
    }

    private struct Refresh: Equatable {
        let active: Bool
        let enabled: Bool
        let request: Bool
        let date: Date
    }

    private func updateDate() {
        let followingToday = isToday
        days = LetterCalendar()
        today = .now
        if followingToday { selection = today }
    }

    private var sky: some View {
        GeometryReader { proxy in
            let width = max(proxy.size.width, proxy.size.height)
            (dark ? Color(red: 0.035, green: 0.05, blue: 0.15) : Color(red: 0.91, green: 0.93, blue: 1))
                .overlay(RadialGradient(colors: [.cyan.opacity(dark ? 0.36 : 0.52), .clear],
                                        center: .init(x: 0.05, y: 0.28), startRadius: 0, endRadius: width * 0.53))
                .overlay(RadialGradient(colors: [.purple.opacity(dark ? 0.43 : 0.32), .clear],
                                        center: .init(x: 0.92, y: 0.08), startRadius: 0, endRadius: width * 0.58))
                .overlay(RadialGradient(colors: [.pink.opacity(dark ? 0.24 : 0.3), .clear],
                                        center: .bottomTrailing, startRadius: 0, endRadius: width * 0.54))
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Text("Alphabetix").font(.title.bold()).minimumScaleFactor(0.65).lineLimit(1)
            Spacer()
            Button { selection = today } label: {
                Text("Today").font(.subheadline.bold()).padding(.horizontal, 17).frame(height: 44)
            }
            .liquidControl()
            Button { settings = true } label: {
                Image(systemName: "slider.horizontal.3").frame(width: 44, height: 44)
            }
            .accessibilityLabel("Settings").liquidControl()
        }
        .padding(.horizontal, 20).frame(maxWidth: 936, minHeight: 64)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private func dial(side: CGFloat, wide: Bool, compact: Bool) -> some View {
        let letter = days.letter(on: selection)
        let index = LetterCalendar.letters.firstIndex(of: letter) ?? 0
        let layout = compact ? AnyLayout(HStackLayout(spacing: 16)) : AnyLayout(VStackLayout(spacing: wide ? 18 : 9))
        let caption = Text(isToday ? "LETTER OF THE DAY" : "SELECTED LETTER")
            .font(.caption.bold()).tracking(2).foregroundStyle(ink.opacity(0.75))
        return layout {
            if !compact { caption }
            ZStack {
                Circle().fill(.ultraThinMaterial)
                    .overlay(Circle().stroke(.white.opacity(0.65), lineWidth: 1.5))
                    .shadow(color: .indigo.opacity(0.18), radius: 20, y: 10)
                ForEach(0..<26, id: \.self) { position in
                    Circle().fill(position == index ? accent : ink.opacity(0.25))
                        .frame(width: position == index ? 9 : 3.5)
                        .offset(y: -side * 0.435)
                        .rotationEffect(.degrees(Double(position) * 360 / 26))
                }
                Text(letter)
                    .font(.system(size: side * 0.69, weight: .heavy, design: .rounded))
                    .foregroundStyle(LinearGradient(colors: dark ? [.white, .cyan] : [.indigo, .blue],
                                                    startPoint: .topLeading, endPoint: .bottomTrailing))
                    .id(letter).transition(.scale(scale: 0.85).combined(with: .opacity))
            }
            .frame(width: side, height: side)
            .animation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.8), value: letter)
            VStack(alignment: compact ? .leading : .center, spacing: 6) {
                if compact { caption }
                Text(selection, format: .dateTime.weekday(.wide).month(.wide).day())
                    .font(.headline).multilineTextAlignment(compact ? .leading : .center)
                if power == letter {
                    Label("Your power letter", systemImage: "star.fill").font(.subheadline.bold())
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var preferences: some View {
        NavigationStack {
            Form {
                NavigationLink("My space · iPhone sync") { PersonalView(selected: selection) }
                Picker("Power letter", selection: Binding(get: { power }, set: { letter in
                    if account.linked { Task { await account.setPower(letter) } }
                    else { localPower = letter }
                })) {
                    Text("None").tag("")
                    ForEach(LetterCalendar.letters, id: \.self) { Text($0) }
                }
                Picker("Appearance", selection: $theme) {
                    Text("System").tag("system")
                    Text("Light").tag("lite")
                    Text("Dark").tag("dark")
                }
                Toggle("Midnight and noon reminders", isOn: Binding(
                    get: { reminders && permission },
                    set: { reminders = $0; requesting = $0 && !permission }
                ))
                if failed {
                    Text("Couldn’t schedule reminders. Try again when you reopen Alphabetix.")
                } else if requesting && !permission {
                    Button("Open notification settings") {
                        if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
                    }
                }
            }
            .navigationTitle("Settings").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { settings = false } }
        }
        .presentationDetents([.medium, .large])
    }

    private var monthControls: some View {
        HStack(spacing: 6) {
            Button { jump = true } label: {
                HStack(spacing: 5) {
                    Text(month, format: .dateTime.month(.wide).year()).font(.title3.bold())
                    Image(systemName: "chevron.down").font(.caption.bold())
                }
                .lineLimit(1).minimumScaleFactor(0.6).frame(minHeight: 44)
            }
            .accessibilityHint("Jump to date")
            Spacer(minLength: 0)
            Button { move(-1) } label: { Image(systemName: "chevron.left").frame(width: 44, height: 44) }
                .disabled(month <= days.start)
                .accessibilityLabel("Previous month")
                .liquidControl()
            Button { move(1) } label: { Image(systemName: "chevron.right").frame(width: 44, height: 44) }
                .accessibilityLabel("Next month")
                .liquidControl()
        }
        .padding(.leading, 6).buttonStyle(.plain)
    }

    private func move(_ offset: Int) {
        if let next = calendar.date(byAdding: .month, value: offset, to: month), next >= days.start {
            selection = next
        }
    }

    private var grid: some View {
        let cells = days.cells(for: selection)
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 3), count: 7), spacing: 6) {
            ForEach(0..<7, id: \.self) { index in
                Text(calendar.veryShortStandaloneWeekdaySymbols[(index + calendar.firstWeekday - 1) % 7])
                    .font(.caption.bold()).foregroundStyle(ink.opacity(0.7))
                    .accessibilityHidden(true)
            }
            ForEach(cells.indices, id: \.self) { index in
                if let date = cells[index] {
                    cell(date)
                } else {
                    Color.clear
                }
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private func cell(_ date: Date) -> some View {
        let selected = calendar.isDate(date, inSameDayAs: selection)
        let current = calendar.isDate(date, inSameDayAs: today)
        let letter = days.letter(on: date)
        return Button { selection = date } label: {
            VStack(spacing: 2) {
                Text("\(calendar.component(.day, from: date))").font(.caption.weight(.medium)).opacity(selected ? 1 : 0.68)
                Text(letter).font(.headline)
            }
            .lineLimit(1).minimumScaleFactor(0.6)
            .frame(maxWidth: .infinity, minHeight: 48)
            .foregroundStyle(selected ? Color.white : ink)
            .background(selected ? Color.indigo : power == letter ? accent.opacity(0.2) : .clear,
                        in: RoundedRectangle(cornerRadius: 12))
            .overlay { if current && !selected { RoundedRectangle(cornerRadius: 12).stroke(accent, lineWidth: 1.5) } }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(date, style: .date), \(letter)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private extension View {
    @ViewBuilder func liquidControl() -> some View {
        if #available(iOS 26, *) {
            buttonStyle(.plain).glassEffect(.regular.interactive(), in: Capsule())
        } else {
            buttonStyle(.plain).background(.regularMaterial, in: Capsule())
        }
    }
}
