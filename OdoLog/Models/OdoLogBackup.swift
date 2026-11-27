import Foundation

struct OdoLogBackup: Codable, Sendable {
    let version: Int
    let exportedAt: Date
    let vehicles: [Vehicle]
    let refuels: [Refuel]
    let maintenance: [MaintenanceLog]
    let trips: [Trip]
    /// Optional gauge readings after each fill, keyed by refuel id. Absent in older backups.
    var fuelLevels: [String: Double]? = nil
    /// Between-fill gauge checks. Absent in older backups.
    var fuelChecks: [FuelCheck]? = nil

    init(vehicles: [Vehicle], refuels: [Refuel], maintenance: [MaintenanceLog], trips: [Trip],
         fuelLevels: [String: Double]? = nil, fuelChecks: [FuelCheck]? = nil) {
        version = 1
        exportedAt = .now
        self.vehicles = vehicles
        self.refuels = refuels
        self.maintenance = maintenance
        self.trips = trips
        self.fuelLevels = fuelLevels
        self.fuelChecks = fuelChecks
    }
}
