import Foundation
import Observation

/// A gauge reading taken between fills to correct the fuel estimate.
struct FuelCheck: Codable, Identifiable, Hashable, Sendable {
    var id = UUID()
    let vehicleId: UUID
    let odoKm: Double
    /// Tank fraction (0…1) read off the gauge.
    let level: Double
    var takenAt: Date = .now
}

/// Optional tank levels read off the vehicle's own gauge (needle for cars, bars for bikes):
/// right after a refuel, or any time between fills with "Check fuel now". Kept on this
/// iPhone and in backups; logging them is never required.
@MainActor @Observable
final class FuelLevelStore {
    static let shared = FuelLevelStore()

    /// Refuel id → fraction of the tank (0…1) after that fill.
    private(set) var levels: [UUID: Double]
    private let defaults: UserDefaults
    private static let levelsKey = "odolog.fuelLevels"
    private static let barsPrefix = "odolog.gaugeBars."
    private static let checksKey = "odolog.fuelChecks"

    /// Between-fill gauge readings, oldest first.
    private(set) var checks: [FuelCheck]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let raw = defaults.dictionary(forKey: Self.levelsKey) as? [String: Double] ?? [:]
        levels = Dictionary(uniqueKeysWithValues: raw.compactMap { k, v in UUID(uuidString: k).map { ($0, v) } })
        checks = defaults.data(forKey: Self.checksKey)
            .flatMap { try? JSONDecoder().decode([FuelCheck].self, from: $0) } ?? []
    }

    // MARK: Between-fill checks

    func checks(for vehicleID: UUID) -> [FuelCheck] { checks.filter { $0.vehicleId == vehicleID } }

    func addCheck(_ check: FuelCheck) {
        checks.append(FuelCheck(id: check.id, vehicleId: check.vehicleId, odoKm: check.odoKm,
                                level: min(max(check.level, 0), 1), takenAt: check.takenAt))
        checks.sort { $0.takenAt < $1.takenAt }
        persistChecks()
    }

    func removeCheck(_ id: UUID) {
        checks.removeAll { $0.id == id }
        persistChecks()
    }

    func removeChecks(for vehicleID: UUID) {
        checks.removeAll { $0.vehicleId == vehicleID }
        persistChecks()
    }

    /// Adds checks from a backup, skipping ones already here.
    func mergeChecks(_ incoming: [FuelCheck]) {
        let known = Set(checks.map(\.id))
        checks += incoming.filter { !known.contains($0.id) }
        checks.sort { $0.takenAt < $1.takenAt }
        persistChecks()
    }

    private func persistChecks() {
        defaults.set(try? JSONEncoder().encode(checks), forKey: Self.checksKey)
    }

    func level(for refuelID: UUID) -> Double? { levels[refuelID] }

    func set(_ level: Double?, for refuelID: UUID) {
        levels[refuelID] = level.map { min(max($0, 0), 1) }
        persist()
    }

    func merge(_ incoming: [UUID: Double]) {
        for (id, level) in incoming { levels[id] = min(max(level, 0), 1) }
        persist()
    }

    private func persist() {
        defaults.set(Dictionary(uniqueKeysWithValues: levels.map { ($0.key.uuidString, $0.value) }), forKey: Self.levelsKey)
    }

    // MARK: Gauge style

    /// Number of bars on a bike's digital fuel display (remembered per vehicle).
    func bars(for vehicleID: UUID) -> Int {
        let saved = defaults.integer(forKey: Self.barsPrefix + vehicleID.uuidString)
        return saved > 0 ? saved : 6
    }

    func setBars(_ bars: Int, for vehicleID: UUID) {
        defaults.set(min(max(bars, 2), 12), forKey: Self.barsPrefix + vehicleID.uuidString)
    }

    /// How finely a reading can be trusted: ± half a step (1/16 tank for a needle read in
    /// eighths, half a bar for bar displays).
    func readingError(for vehicle: Vehicle) -> Double {
        vehicle.icon == .car ? 1.0 / 16 : 0.5 / Double(bars(for: vehicle.id))
    }
}
