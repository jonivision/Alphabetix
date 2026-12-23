import SwiftUI

@main
struct AlphabetixWatch: App {
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            TimelineView(.everyMinute) { context in
                let date = phase == .active ? Date.now : context.date
                VStack {
                    Text(date, format: .dateTime.weekday().month().day())
                        .foregroundStyle(.secondary)
                    Text(LetterCalendar().letter(on: date))
                        .font(.system(size: 72, weight: .bold, design: .rounded))
                        .foregroundStyle(.orange)
                    Text("Letter of the day").font(.caption)
                }
                .minimumScaleFactor(0.6)
                .accessibilityElement(children: .combine)
            }
        }
    }
}
