import SwiftUI

/// Studio cut-outs of specific vehicles that ship with the app, shown still on the
/// vehicle card. Matched by a word in the name or make, or by registration number.
enum VehiclePhoto {
    private static let catalog: [(keywords: [String], registration: String?, asset: String)] = [
        (["i20"], "KL01BG5088", "CarI20"),
        (["glamour"], nil, "BikeGlamour"),
    ]

    static func asset(for vehicle: Vehicle) -> String? {
        let reg = VehicleIdentity.squash(vehicle.regNumber)
        return catalog.first { entry in
            entry.keywords.contains { VehicleIdentity.mentions(vehicle, $0) }
                || (entry.registration.map { !reg.isEmpty && reg == VehicleIdentity.squash($0) } ?? false)
        }?.asset
    }
}
