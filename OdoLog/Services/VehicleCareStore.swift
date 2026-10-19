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
        let readings = allRefuels.filter { $0.vehicleId == vehicleID }.compactMap(\.odoKm)
            + allMaintenance.filter { $0.vehicleId == vehicleID }.compactMap(\.odoKm)
            + allTrips.filter { $0.vehicleId == vehicleID }.flatMap { [$0.startOdoKm, $0.endOdoKm].compactMap { $0 } }
        return readings.filter { $0.isFinite && $0 >= 0 }.max()
    }
}
