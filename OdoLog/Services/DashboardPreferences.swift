import Foundation
import Observation

@MainActor
@Observable
final class DashboardPreferences {
    static let shared = DashboardPreferences()
    private let defaults: UserDefaults
    private var revision = 0
    var theme: DashboardTheme {
        didSet { defaults.set(theme.rawValue, forKey: "dashboard.theme") }
    }
    var selectedVehicleID: UUID? {
        didSet { defaults.set(selectedVehicleID?.uuidString, forKey: "dashboard.vehicle") }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        theme = defaults.string(forKey: "dashboard.theme").flatMap(DashboardTheme.init(rawValue:)) ?? .dark
        selectedVehicleID = defaults.string(forKey: "dashboard.vehicle").flatMap(UUID.init(uuidString:))
    }

    func tankCapacityLitres(for vehicle: Vehicle) -> Double? {
        _ = revision
        let saved = defaults.double(forKey: "dashboard.tank.\(vehicle.id)")
        if saved.isFinite, saved > 0 { return saved }
        let tokens = vehicle.name.lowercased().split { !$0.isLetter && !$0.isNumber }
        // Factory tank sizes for the two garage vehicles: Hyundai i20 (45 L), Hero Glamour Fi (10 L).
        if tokens.contains("i20") { return 45 }
        if tokens.contains("glamour") { return 10 }
        return nil
    }

    func setTankCapacityLitres(_ value: Double?, for vehicleID: UUID) {
        let key = "dashboard.tank.\(vehicleID)"
        if let value, value.isFinite, value > 0 { defaults.set(value, forKey: key) }
        else { defaults.removeObject(forKey: key) }
        revision += 1
    }

    func gpsOdometer(for vehicleID: UUID) -> DashboardOdometer? {
        defaults.data(forKey: "dashboard.gps.\(vehicleID)")
            .flatMap { try? JSONDecoder().decode(DashboardOdometer.self, from: $0) }
    }

    func saveGPSOdometer(_ value: DashboardOdometer, for vehicleID: UUID) {
        if let data = try? JSONEncoder().encode(value) {
            defaults.set(data, forKey: "dashboard.gps.\(vehicleID)")
        }
    }
}
