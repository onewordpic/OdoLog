import Foundation

enum ServiceStatus: String, Codable, CaseIterable {
    case ok = "OK"
    case dueSoon = "Due soon"
    case overdue = "Overdue"
    case needsBaseline = "Set last done"
}

struct ServiceRule: Identifiable, Codable, Equatable {
    var id = UUID()
    var vehicleID: UUID
    var name: String
    var intervalKm: Double?
    var intervalMonths: Int?
    var lastDoneOdo: Double?
    var lastDoneDate: Date?

    static let names = ["Engine oil", "Diesel filter", "Petrol filter", "Air filter", "Coolant", "Brake fluid", "Tyres", "Battery"]

    static func normalized(_ name: String) -> String {
        let value = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return value == "oil change" ? "engine oil" : value
    }

    func resolved(using entries: [MaintenanceLog]) -> ServiceRule {
        var result = self
        let latest = entries.filter {
            $0.vehicleId == vehicleID && Self.normalized($0.serviceType) == Self.normalized(name)
        }.sorted {
            if $0.serviceDate != $1.serviceDate { return $0.serviceDate > $1.serviceDate }
            return $0.createdAt > $1.createdAt
        }.first
        if let latest, let date = Format.date(fromYMD: latest.serviceDate),
           date >= lastDoneDate.map { Calendar.current.startOfDay(for: $0) } ?? .distantPast {
            result.lastDoneDate = date
            result.lastDoneOdo = latest.odoKm
        }
        return result
    }

    var dueOdo: Double? {
        guard let intervalKm, intervalKm.isFinite, intervalKm > 0,
              let lastDoneOdo, lastDoneOdo.isFinite, lastDoneOdo >= 0 else { return nil }
        return lastDoneOdo + intervalKm
    }

    func dueDate(calendar: Calendar = .current) -> Date? {
        guard let intervalMonths, intervalMonths > 0, let lastDoneDate else { return nil }
        return calendar.date(byAdding: .month, value: intervalMonths, to: calendar.startOfDay(for: lastDoneDate))
    }

    func soonDate(calendar: Calendar = .current) -> Date? {
        guard let due = dueDate(calendar: calendar), let lastDoneDate else { return nil }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: lastDoneDate), to: due).day ?? 0
        return calendar.date(byAdding: .day, value: -max(14, Int(ceil(Double(days) * 0.1))), to: due)
    }

    /// Odometer at which the service counts as due soon.
    var soonOdo: Double? { dueOdo.map { $0 - max(500, (intervalKm ?? 0) * 0.1) } }

    /// Day the odometer should reach `target`, driving `kmPerDay` from `odometer` today.
    static func forecast(_ target: Double?, from odometer: Double?, kmPerDay: Double?,
                         now: Date = .now, calendar: Calendar = .current) -> Date? {
        guard let target, let odometer, let kmPerDay, kmPerDay > 0, odometer.isFinite else { return nil }
        let days = (target - odometer) / kmPerDay
        guard days.isFinite, days < 3650 else { return nil }
        return calendar.date(byAdding: .day, value: max(0, Int(days.rounded(.down))), to: calendar.startOfDay(for: now))
    }

    func status(odometer: Double?, now: Date = .now, calendar: Calendar = .current) -> ServiceStatus {
        let today = calendar.startOfDay(for: now)
        if let due = dueDate(calendar: calendar), today >= due { return .overdue }
        if let dueOdo, let odometer, odometer.isFinite, odometer >= dueOdo { return .overdue }
        if let soon = soonDate(calendar: calendar), today >= soon { return .dueSoon }
        if let soonOdo, let odometer, odometer.isFinite, odometer >= soonOdo { return .dueSoon }
        if (intervalKm != nil && dueOdo == nil) || (intervalMonths != nil && dueDate(calendar: calendar) == nil) {
            return .needsBaseline
        }
        return .ok
    }

    // Stable across launches; a new service baseline creates a fresh notification cycle.
    var cycleID: String {
        "\(id.uuidString).\(lastDoneDate.map { Format.ymd($0) } ?? "none").\(lastDoneOdo ?? -1).\(intervalKm ?? -1).\(intervalMonths ?? -1)"
    }

    static func suggestions(for vehicle: Vehicle) -> [ServiceRule] {
        let bike = vehicle.icon != .car
        var values: [(String, Double?, Int?)] = [
            ("Engine oil", bike ? 3000 : 10000, bike ? 6 : 12),
            ("Air filter", bike ? 6000 : 15000, 12),
            ("Tyres", bike ? 20000 : 40000, 48),
            ("Battery", nil, 36)
        ]
        if !bike {
            values += [("Coolant", nil, 24), ("Brake fluid", nil, 24)]
            if vehicle.fuelType == .diesel { values.append(("Diesel filter", 20000, 24)) }
            if vehicle.fuelType == .petrol { values.append(("Petrol filter", 30000, 24)) }
        }
        if vehicle.fuelType == .electric { values.removeAll { ["Engine oil", "Air filter"].contains($0.0) } }
        return values.map { ServiceRule(vehicleID: vehicle.id, name: $0.0, intervalKm: $0.1, intervalMonths: $0.2) }
    }
}

struct VehicleDocument: Identifiable, Codable, Equatable {
    var id = UUID()
    var vehicleID: UUID
    var name: String
    var expiryDate: Date
    var notes = ""
    var photo: Data?
    var costInr: Double?
    var paidDate: Date = .now

    static let names = ["Insurance", "PUC", "RC / fitness", "Driving licence"]
    func isExpiring(now: Date = .now, calendar: Calendar = .current) -> Bool {
        expiryDate < (calendar.date(byAdding: .day, value: 31, to: calendar.startOfDay(for: now)) ?? now)
    }
}

struct CareAlert: Equatable {
    var id: String
    var title: String
    var body: String
    var date: Date

    /// A scheduled alert may move earlier when mileage reaches its threshold.
    /// A delivered (or previously scheduled and elapsed) alert must never repeat.
    func shouldSchedule(previousDate: Date?, pending: Bool, now: Date) -> Bool {
        guard let previousDate else { return true }
        if previousDate <= now { return false }
        return !pending || date < previousDate
    }
}

enum CareAlertPlan {
    static let prefix = "odolog.care."

    /// `kmPerDay` (how far this vehicle usually goes in a day) lets km-based services be
    /// scheduled ahead for the day you're expected to reach them, so the alert arrives even if
    /// OdoLog isn't opened. Whichever comes first, date or distance, wins.
    static func service(_ rule: ServiceRule, vehicleName: String, odometer: Double?, now: Date,
                        kmPerDay: Double? = nil, calendar: Calendar = .current) -> [CareAlert] {
        let status = rule.status(odometer: odometer, now: now, calendar: calendar)
        func earliest(_ a: Date?, _ b: Date?) -> Date? { [a, b].compactMap { $0 }.min() }
        let soonByKm = ServiceRule.forecast(rule.soonOdo, from: odometer, kmPerDay: kmPerDay, now: now, calendar: calendar)
        let dueByKm = ServiceRule.forecast(rule.dueOdo, from: odometer, kmPerDay: kmPerDay, now: now, calendar: calendar)
        let dates: [(String, Date?)] = [
            ("soon", status == .dueSoon ? now : earliest(rule.soonDate(calendar: calendar), soonByKm)),
            ("overdue", status == .overdue ? now : earliest(rule.dueDate(calendar: calendar), dueByKm))
        ]
        let at = rule.dueOdo.map { " at \(Format.km($0))" } ?? ""
        return dates.compactMap { stage, date in
            // Do not send a stale "soon" alert alongside an overdue alert.
            if stage == "soon" && status == .overdue { return nil }
            guard let date else { return nil }
            let fire = date <= now ? now : calendar.date(bySettingHour: 9, minute: 0, second: 0, of: date) ?? date
            return CareAlert(id: prefix + rule.cycleID + "." + stage,
                             title: stage == "soon" ? "Service due soon" : "Service overdue",
                             body: "\(vehicleName): \(rule.name)\(at)", date: fire)
        }
    }

    static func document(_ document: VehicleDocument, vehicleName: String, now: Date,
                         calendar: Calendar = .current) -> [CareAlert] {
        [30, 7, 1, 0].compactMap { days in
            guard let day = calendar.date(byAdding: .day, value: -days, to: document.expiryDate),
                  calendar.startOfDay(for: day) >= calendar.startOfDay(for: now) else { return nil }
            let fire = max(now, calendar.date(bySettingHour: 9, minute: 0, second: 0, of: day) ?? day)
            return CareAlert(id: prefix + "\(document.id.uuidString).\(Format.ymd(document.expiryDate)).\(days)",
                             title: days == 0 ? "Document expires today" : "Document expiring",
                             body: "\(vehicleName): \(document.name) expires \(Format.ymd(document.expiryDate)).",
                             date: fire)
        }
    }
}
