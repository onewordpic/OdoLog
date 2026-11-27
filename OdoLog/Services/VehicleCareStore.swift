import Foundation
import Observation

@MainActor @Observable
final class VehicleCareStore {
    static let shared = VehicleCareStore()
    private(set) var rules: [ServiceRule] = []
    private(set) var documents: [VehicleDocument] = []
    var errorMessage: String?
    var notificationMessage: String?
    private let fileURL: URL

    private struct Snapshot: Codable {
        var rules: [ServiceRule]
        var documents: [VehicleDocument]
    }

    init(fileURL: URL? = nil) {
        self.fileURL = fileURL ?? URL.applicationSupportDirectory.appending(path: "vehicle-care.json")
        do {
            if FileManager.default.fileExists(atPath: self.fileURL.path) {
                let snapshot = try JSONDecoder().decode(Snapshot.self, from: Data(contentsOf: self.fileURL))
                rules = snapshot.rules
                documents = snapshot.documents
            }
        } catch { errorMessage = "Could not read reminders: \(error.localizedDescription)" }
    }

    func save(_ rule: ServiceRule) throws {
        var updated = rules.filter { $0.id != rule.id }
        updated.append(rule)
        try persist(rules: updated, documents: documents)
    }

    func save(_ document: VehicleDocument) throws {
        var updated = documents.filter { $0.id != document.id }
        updated.append(document)
        try persist(rules: rules, documents: updated)
    }

    func deleteRule(_ id: UUID) throws {
        try persist(rules: rules.filter { $0.id != id }, documents: documents)
    }

    func deleteDocument(_ id: UUID) throws {
        try persist(rules: rules, documents: documents.filter { $0.id != id })
    }

    func seed(for vehicle: Vehicle, entries: [MaintenanceLog]) throws {
        let existing = Set(rules.filter { $0.vehicleID == vehicle.id }.map { ServiceRule.normalized($0.name) })
        let additions = ServiceRule.suggestions(for: vehicle)
            .filter { !existing.contains(ServiceRule.normalized($0.name)) }
            .map { $0.resolved(using: entries) }
        try persist(rules: rules + additions, documents: documents)
    }

    private func persist(rules: [ServiceRule], documents: [VehicleDocument]) throws {
        let data = try JSONEncoder().encode(Snapshot(rules: rules, documents: documents))
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: fileURL, options: .atomic)
        self.rules = rules
        self.documents = documents
        errorMessage = nil
    }
}

extension OdoLogStore {
    /// Use the greatest recorded reading, including service and trip odometers.
    func careOdometer(for vehicleID: UUID) -> Double? {
        var readings: [Double] = allRefuels.filter { $0.vehicleId == vehicleID }.compactMap(\.odoKm)
        readings += allMaintenance.filter { $0.vehicleId == vehicleID }.compactMap(\.odoKm)
        for trip in allTrips where trip.vehicleId == vehicleID {
            readings += [trip.startOdoKm, trip.endOdoKm].compactMap { $0 }
        }
        readings += FuelLevelStore.shared.checks(for: vehicleID).map(\.odoKm)
        if let live = liveOBDOdometer(for: vehicleID) { readings.append(live) }
        return readings.filter { $0.isFinite && $0 >= 0 }.max()
    }

    private func liveOBDOdometer(for vehicleID: UUID) -> Double? {
        let obd = OBDSession.shared
        guard obd.status.isConnected, obd.vehicleId == vehicleID,
              let reading = obd.currentOdometer, !reading.isEstimate else { return nil }
        return reading.value
    }

    /// Typical km per day over the last four months of odometer readings (fills, services,
    /// trips and fuel checks). Nil until there are at least two weeks of readings.
    func dailyKm(for vehicleID: UUID, now: Date = .now) -> Double? {
        var readings: [(Date, Double)] = []
        for r in allRefuels where r.vehicleId == vehicleID {
            if let odo = r.odoKm, let d = Format.date(fromYMD: r.refuelDate) { readings.append((d, odo)) }
        }
        for m in allMaintenance where m.vehicleId == vehicleID {
            if let odo = m.odoKm, let d = Format.date(fromYMD: m.serviceDate) { readings.append((d, odo)) }
        }
        for t in allTrips where t.vehicleId == vehicleID {
            if let odo = t.endOdoKm, let d = Format.date(fromYMD: t.tripDate) { readings.append((d, odo)) }
        }
        readings += FuelLevelStore.shared.checks(for: vehicleID).map { ($0.takenAt, $0.odoKm) }
        let cutoff = now.addingTimeInterval(-120 * 86_400)
        let recent = readings.filter { $0.0 >= cutoff && $0.1 > 0 }
        guard let first = recent.min(by: { $0.0 < $1.0 }), let last = recent.max(by: { $0.0 < $1.0 }) else { return nil }
        let days = last.0.timeIntervalSince(first.0) / 86_400
        let km = (recent.map(\.1).max() ?? 0) - (recent.map(\.1).min() ?? 0)
        guard days >= 14, km > 0 else { return nil }
        return min(max(km / days, 1), 500)
    }
}
