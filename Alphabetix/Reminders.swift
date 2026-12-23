import UserNotifications

enum Reminders {
    static func refresh(enabled: Bool, requestPermission: Bool) async throws -> Bool {
        let center = UNUserNotificationCenter.current()
        if enabled && requestPermission {
            _ = try await center.requestAuthorization(options: [.alert, .sound])
        }
        let status = await center.notificationSettings().authorizationStatus
        let allowed = [.authorized, .provisional, .ephemeral].contains(status)
        let plans = enabled && allowed ? LetterCalendar().reminders(after: .now) : []
        let wanted = Set(plans.map(\.id))
        let pending = await center.pendingNotificationRequests()
        try Task.checkCancellation()
        // Older releases used random UUIDs for each launch.
        let obsolete = pending.filter {
            ($0.identifier.hasPrefix("alphabetix.") || $0.content.title == "AlphabetiX Magicalendar")
                && !wanted.contains($0.identifier)
        }
        center.removePendingNotificationRequests(withIdentifiers: obsolete.map(\.identifier))
        let existing = Set(pending.map(\.identifier))
        for plan in plans where !existing.contains(plan.id) {
            try Task.checkCancellation()
            let content = UNMutableNotificationContent()
            content.title = "Alphabetix"
            content.body = "Today is Day \(plan.letter)"
            content.sound = .default
            let trigger = UNCalendarNotificationTrigger(dateMatching: plan.components, repeats: false)
            try await center.add(UNNotificationRequest(identifier: plan.id, content: content, trigger: trigger))
        }
        return allowed
    }
}
