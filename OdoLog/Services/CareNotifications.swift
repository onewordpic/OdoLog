import Foundation
import UserNotifications

@MainActor
enum CareNotifications {
    private static let ledgerKey = "odolog.care.alertLedger"

    static func reconcile(store: OdoLogStore, enabled: Bool) async {
        let care = VehicleCareStore.shared
        let center = UNUserNotificationCenter.current()
        let permission = await center.notificationSettings().authorizationStatus
        let requests = await center.pendingNotificationRequests()
        let now = Date()
        var plans: [CareAlert] = []
        if enabled && (permission == .authorized || permission == .provisional) {
            for vehicle in store.vehicles {
                plans += care.rules.filter { $0.vehicleID == vehicle.id }.flatMap {
                    CareAlertPlan.service($0.resolved(using: store.allMaintenance),
                                          vehicleName: vehicle.displayName,
                                          odometer: store.careOdometer(for: vehicle.id), now: now,
                                          kmPerDay: store.dailyKm(for: vehicle.id, now: now))
                }
                plans += care.documents.filter { $0.vehicleID == vehicle.id }.flatMap {
                    CareAlertPlan.document($0, vehicleName: vehicle.displayName, now: now)
                }
            }
        }
        var ledger = (UserDefaults.standard.dictionary(forKey: ledgerKey) as? [String: Double] ?? [:])
        let pending = Set(requests.map(\.identifier))
        let eligible = plans.filter { ledger[$0.id].map { $0 > now.timeIntervalSince1970 } ?? true }
            .sorted { $0.date == $1.date ? $0.id < $1.id : $0.date < $1.date }
        // Leave room for the app's existing reserve and legacy service reminders.
        let otherCount = requests.filter { !$0.identifier.hasPrefix(CareAlertPlan.prefix) }.count
        let selected = Array(eligible.prefix(max(0, 64 - otherCount)))
        let wanted = Set(selected.map(\.id))
        center.removePendingNotificationRequests(withIdentifiers: requests.map(\.identifier).filter {
            $0.hasPrefix(CareAlertPlan.prefix) && !wanted.contains($0)
                && (ledger[$0].map { $0 > now.timeIntervalSince1970 } ?? true)
        })
        care.notificationMessage = eligible.count > selected.count
            ? "The nearest alerts are scheduled. Open OdoLog regularly to schedule later alerts." : nil
        for plan in selected {
            let previous = ledger[plan.id].map { Date(timeIntervalSince1970: $0) }
            guard plan.shouldSchedule(previousDate: previous, pending: pending.contains(plan.id), now: now) else { continue }
            let content = UNMutableNotificationContent()
            content.title = plan.title
            content.body = plan.body
            content.sound = .default
            let fireDate = max(plan.date, now.addingTimeInterval(2))
            let trigger = UNCalendarNotificationTrigger(
                dateMatching: Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: fireDate),
                repeats: false)
            do {
                try await center.add(UNNotificationRequest(identifier: plan.id, content: content, trigger: trigger))
                ledger[plan.id] = fireDate.timeIntervalSince1970
                UserDefaults.standard.set(ledger, forKey: ledgerKey)
            } catch {
                care.notificationMessage = "An alert could not be scheduled: \(error.localizedDescription)"
            }
        }
    }
}
