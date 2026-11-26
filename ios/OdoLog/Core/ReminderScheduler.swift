import Foundation
import UserNotifications

/// Schedules local notifications for date-based reminders (insurance, PUC,
/// next service) at 9 AM, 7 days before and on the due date.
enum ReminderScheduler {
    static var isEnabled: Bool {
        get { UserDefaults.standard.object(forKey: "odolog.notify") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "odolog.notify") }
    }

    static func requestAuthorization() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    static func reschedule(_ reminders: [Reminder]) async {
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        guard isEnabled else { return }
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else { return }

        for r in reminders {
            guard let due = r.dueDate else { continue }
            for offset in [-7, 0] {
                guard let fire = Calendar.current.date(byAdding: .day, value: offset, to: due),
                      let at9 = Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: fire),
                      at9 > .now else { continue }
                let content = UNMutableNotificationContent()
                content.title = "\(r.title) · \(r.vehicleName)"
                content.body = offset == 0 ? "Due today." : "Due in a week, on \(due.formatted(date: .abbreviated, time: .omitted))."
                content.sound = .default
                let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: at9)
                let req = UNNotificationRequest(identifier: "\(r.id)\(offset)", content: content,
                                                trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false))
                try? await center.add(req)
            }
        }
    }
}
