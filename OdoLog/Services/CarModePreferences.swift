import Foundation
import Observation

@MainActor
@Observable
final class CarModePreferences {
    static let shared = CarModePreferences()
    private let defaults: UserDefaults
    var selectedVehicleID: UUID? { didSet { defaults.set(selectedVehicleID?.uuidString, forKey: "carMode.vehicle") } }
    var autoEnter: Bool { didSet { defaults.set(autoEnter, forKey: "carMode.autoEnter") } }
    var bluetoothRouteID: String { didSet { defaults.set(bluetoothRouteID, forKey: "carMode.bluetoothRoute") } }
    var bluetoothRouteName: String { didSet { defaults.set(bluetoothRouteName, forKey: "carMode.bluetoothName") } }
    var accessories: [Accessory] {
        didSet {
            if let data = try? JSONEncoder().encode(accessories) {
                defaults.set(data, forKey: "carMode.accessories")
            }
        }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        selectedVehicleID = defaults.string(forKey: "carMode.vehicle").flatMap(UUID.init(uuidString:))
        autoEnter = defaults.bool(forKey: "carMode.autoEnter")
        bluetoothRouteID = defaults.string(forKey: "carMode.bluetoothRoute") ?? ""
        bluetoothRouteName = defaults.string(forKey: "carMode.bluetoothName") ?? ""
        accessories = defaults.data(forKey: "carMode.accessories")
            .flatMap { try? JSONDecoder().decode([Accessory].self, from: $0) } ?? Accessory.defaults
    }
}
