import ActivityKit
import Foundation

/// Live Activity shown in the Dynamic Island and on the Lock Screen while driving.
/// Shared by the app (which starts and updates it) and the OdoLogWidgets extension (which draws it).
nonisolated struct DriveActivityAttributes: ActivityAttributes {
    nonisolated struct ContentState: Codable, Hashable, Sendable {
        /// km/h, nil when there's no speed source.
        var speedKmh: Double?
        /// Current gear from OBD ("N", "1"…), when known.
        var gear: String?
        var distanceKm: Double
        /// True while a drive is being recorded as a trip.
        var recording: Bool
    }

    var vehicleName: String
    var startedAt: Date
}
