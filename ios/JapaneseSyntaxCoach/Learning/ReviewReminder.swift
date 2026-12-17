import Foundation
import UserNotifications

@MainActor
final class ReviewReminder {
    private let center = UNUserNotificationCenter.current()
    private let identifier = "learning.mistakes.review"
    private var updateTask: Task<Void, Never>?

    func requestPermission() async throws -> Bool {
        try await center.requestAuthorization(options: [.alert, .sound])
    }

    func update(nextDue: Date?) {
        let previous = updateTask
        previous?.cancel()
        if nextDue == nil {
            center.removePendingNotificationRequests(withIdentifiers: [identifier])
            center.removeDeliveredNotifications(withIdentifiers: [identifier])
        }
        updateTask = Task {
            await previous?.value
            guard !Task.isCancelled else { return }
            guard let nextDue, let fireDate = Self.fireDate(for: nextDue, now: .now) else {
                center.removePendingNotificationRequests(withIdentifiers: [identifier])
                return
            }
            let settings = await center.notificationSettings()
            guard !Task.isCancelled else { return }
            guard [.authorized, .provisional, .ephemeral].contains(settings.authorizationStatus) else {
                center.removePendingNotificationRequests(withIdentifiers: [identifier])
                return
            }
            let content = UNMutableNotificationContent()
            content.title = "错题复习提醒"
            content.body = "有错题到了复习时间，打开日句的错题本继续练习。"
            content.sound = .default
            let components = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: fireDate)
            let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
            do {
                try await center.add(UNNotificationRequest(identifier: identifier, content: content, trigger: trigger))
            } catch {
                // A subsequent state or foreground refresh retries scheduling.
            }
        }
    }

    nonisolated static func fireDate(for due: Date, now: Date, calendar: Calendar = .current) -> Date? {
        let evening = DateComponents(hour: 20, minute: 0, second: 0)
        let day = calendar.startOfDay(for: max(due, now))
        return calendar.nextDate(after: day, matching: evening, matchingPolicy: .nextTime).flatMap { time in
            time >= due && time > now ? time : calendar.nextDate(after: time, matching: evening, matchingPolicy: .nextTime)
        }
    }
}
