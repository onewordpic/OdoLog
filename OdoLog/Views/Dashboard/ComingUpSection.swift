import SwiftUI

/// One upcoming item on Home: a document expiry, a service-rule due point, or the
/// "next service" written on a service log.
struct UpcomingItem: Identifiable, Equatable {
    enum Urgency: Int, Comparable {
        case overdue = 0, soon, later
        static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
    }

    let id: String
    let vehicleName: String
    let title: String
    let symbol: String
    let daysLeft: Int?
    let kmLeft: Double?
    let urgency: Urgency
    /// How far this vehicle usually goes in a day, when known.
    var kmPerDay: Double? = nil

    /// Comparable "days away", using the vehicle's own km per day (or ~40 km if unknown).
    var sortKey: Double {
        let byDays = daysLeft.map(Double.init) ?? .infinity
        let byKm = kmLeft.map { $0 / (kmPerDay ?? 40) } ?? .infinity
        return min(byDays, byKm)
    }

    var dueText: String {
        var parts: [String] = []
        if let d = daysLeft { parts.append(d < 0 ? "\(-d)d overdue" : d == 0 ? "Today" : "in \(d)d") }
        if let k = kmLeft {
            let km = abs(k).formatted(.number.precision(.fractionLength(0)))
            parts.append(k < 0 ? "\(km) km over" : "\(km) km left")
            if daysLeft == nil, k > 0, let perDay = kmPerDay, perDay > 0 {
                let d = Int((k / perDay).rounded())
                parts.append(d < 1 ? "~today" : "~\(d)d")
            }
        }
        return parts.joined(separator: " · ")
    }

    /// Merges care documents, care service rules and service-log "next service" entries
    /// across vehicles, most urgent first.
    static func build(
        vehicles: [Vehicle],
        rules: [ServiceRule],
        documents: [VehicleDocument],
        maintenance: [MaintenanceLog],
        odometer: (UUID) -> Double?,
        kmPerDay: (UUID) -> Double? = { _ in nil },
        now: Date = .now,
        calendar: Calendar = .current
    ) -> [UpcomingItem] {
        let today = calendar.startOfDay(for: now)
        func days(to date: Date) -> Int {
            calendar.dateComponents([.day], from: today, to: calendar.startOfDay(for: date)).day ?? 0
        }
        var items: [UpcomingItem] = []

        for vehicle in vehicles {
            let odo = odometer(vehicle.id)
            let perDay = kmPerDay(vehicle.id)

            for doc in documents where doc.vehicleID == vehicle.id {
                let d = days(to: doc.expiryDate)
                let name = doc.name.lowercased()
                let symbol = name.contains("insurance") ? "shield.lefthalf.filled"
                    : name.contains("puc") ? "aqi.medium"
                    : name.contains("licence") ? "person.text.rectangle"
                    : "doc.text.fill"
                items.append(UpcomingItem(
                    id: "doc-\(doc.id)", vehicleName: vehicle.displayName,
                    title: doc.name == "Insurance" ? "Insurance renewal" : doc.name == "PUC" ? "PUC certificate" : doc.name,
                    symbol: symbol, daysLeft: d, kmLeft: nil,
                    urgency: d < 0 ? .overdue : d <= 31 ? .soon : .later
                ))
            }

            let vehicleRules = rules.filter { $0.vehicleID == vehicle.id }
            for rule in vehicleRules {
                let status = rule.status(odometer: odo, now: now, calendar: calendar)
                guard status != .needsBaseline else { continue }
                let d = rule.dueDate(calendar: calendar).map(days(to:))
                let k = rule.dueOdo.flatMap { due in odo.map { due - $0 } }
                guard d != nil || k != nil else { continue }
                items.append(UpcomingItem(
                    id: "rule-\(rule.id)", vehicleName: vehicle.displayName, title: rule.name,
                    symbol: "wrench.and.screwdriver.fill", daysLeft: d, kmLeft: k,
                    urgency: status == .overdue ? .overdue : status == .dueSoon ? .soon : .later,
                    kmPerDay: perDay
                ))
            }

            // Service logs carry a "next service" too; only the latest of each type counts,
            // and a care rule for the same service takes precedence.
            let ruled = Set(vehicleRules.map { ServiceRule.normalized($0.name) })
            var seen = Set<String>()
            let logs = maintenance.filter { $0.vehicleId == vehicle.id }.sorted {
                $0.serviceDate != $1.serviceDate ? $0.serviceDate > $1.serviceDate : $0.createdAt > $1.createdAt
            }
            for log in logs {
                let key = ServiceRule.normalized(log.serviceType)
                guard !seen.contains(key) else { continue }
                seen.insert(key)
                guard !ruled.contains(key) else { continue }
                let d = log.nextServiceDate.flatMap(Format.date(fromYMD:)).map(days(to:))
                let k = log.nextServiceOdoKm.flatMap { next in next > 0 ? odo.map { next - $0 } : nil }
                guard d != nil || k != nil else { continue }
                let overdue = (d ?? 1) < 0 || (k ?? 1) < 0
                let soon = (d ?? .max) <= 14 || (k ?? .infinity) <= 300
                items.append(UpcomingItem(
                    id: "log-\(log.id)", vehicleName: vehicle.displayName, title: log.serviceType,
                    symbol: "wrench.and.screwdriver.fill", daysLeft: d, kmLeft: k,
                    urgency: overdue ? .overdue : soon ? .soon : .later,
                    kmPerDay: perDay
                ))
            }
        }
        return items.sorted { ($0.urgency, $0.sortKey) < ($1.urgency, $1.sortKey) }
    }
}

/// "Coming up" card on Home.
struct ComingUpSection: View {
    let items: [UpcomingItem]
    var limit = 4

    var body: some View {
        let shown = Array(items.prefix(limit))
        if !shown.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("Coming up").font(.headline).padding(.top, 4)
                DashCard(padding: 4) {
                    VStack(spacing: 0) {
                        ForEach(shown) { item in
                            row(item)
                            if item.id != shown.last?.id {
                                Divider().overlay(Color.white.opacity(0.07)).padding(.leading, 56)
                            }
                        }
                    }
                }
            }
        }
    }

    private func row(_ item: UpcomingItem) -> some View {
        HStack(spacing: 12) {
            Image(systemName: item.symbol)
                .font(.subheadline)
                .foregroundStyle(tint(item))
                .frame(width: 38, height: 38)
                .background(Color.primary.opacity(0.08), in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title).font(.subheadline.weight(.medium)).lineLimit(1)
                Text(item.vehicleName).font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Text(item.dueText)
                .font(.caption.weight(.medium))
                .foregroundStyle(item.urgency == .later ? Color.secondary : tint(item))
                .multilineTextAlignment(.trailing)
        }
        .padding(10)
        .accessibilityElement(children: .combine)
    }

    private func tint(_ item: UpcomingItem) -> Color {
        switch item.urgency {
        case .overdue: OdoPalette.coral
        case .soon: OdoPalette.amber
        case .later: OdoPalette.lime
        }
    }
}
