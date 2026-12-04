import Foundation
import CoreLocation

/// Maneuver codes shared with the ESP32 firmware (see docs/PROTOCOL.md).
enum Maneuver: Int, CaseIterable {
    case none = 0, straight, slightLeft, left, sharpLeft, slightRight, right, sharpRight,
         uTurn, keepLeft, keepRight, roundabout, exitLeft, exitRight, merge, arrive, depart, ferry

    var symbolName: String {
        switch self {
        case .none: "circle"
        case .straight: "arrow.up"
        case .slightLeft, .keepLeft: "arrow.up.left"
        case .left: "arrow.turn.up.left"
        case .sharpLeft: "arrow.down.left"
        case .slightRight, .keepRight: "arrow.up.right"
        case .right: "arrow.turn.up.right"
        case .sharpRight: "arrow.down.right"
        case .uTurn: "arrow.uturn.down"
        case .roundabout: "arrow.triangle.2.circlepath"
        case .exitLeft: "arrow.up.left.circle"
        case .exitRight: "arrow.up.right.circle"
        case .merge: "arrow.triangle.merge"
        case .arrive: "flag.checkered"
        case .depart: "location.north.fill"
        case .ferry: "ferry"
        }
    }
}

struct NavSnapshot: Equatable {
    var maneuver: Maneuver
    var distanceToManeuver: Double
    var street: String
    var instruction: String
    var remainingDistance: Double
    var remainingTime: TimeInterval
    var stepIndex: Int
}

enum HUDUnits: String, CaseIterable, Identifiable {
    case metric, imperial
    var id: String { rawValue }
    var label: String { self == .metric ? "Kilometres" : "Miles" }
}

enum HUDObdState: Int {
    case disconnected = 0, connecting, initializing, connected, noEcu

    var label: String {
        switch self {
        case .disconnected: "OBD adapter not found"
        case .connecting: "Connecting to OBD adapter"
        case .initializing: "Talking to adapter"
        case .connected: "Reading car data"
        case .noEcu: "Adapter connected, car off"
        }
    }
}

struct HUDCarData {
    var rpm: Int?
    var speed: Int?
    var coolant: Int?
    var intake: Int?
    var voltage: Double?
    var load: Int?
    var fuel: Int?
    var ambient: Int?
    var obd: HUDObdState = .disconnected
    var updated: Date?
}

struct SavedPlace: Codable, Identifiable, Equatable {
    var id: String { "\(latitude),\(longitude)" }
    var name: String
    var subtitle: String
    var latitude: Double
    var longitude: Double
}

enum HUDFormat {
    private static let arrivalFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "h:mm"  // 12-hour, no AM/PM
        return f
    }()

    static func distance(_ meters: Double, _ units: HUDUnits) -> String {
        switch units {
        case .metric:
            if meters < 1000 { return "\(Int((meters / 10).rounded()) * 10) m" }
            return String(format: meters < 10_000 ? "%.1f km" : "%.0f km", meters / 1000)
        case .imperial:
            let miles = meters / 1609.344
            if miles < 0.1 { return "\(Int((meters * 3.28084 / 50).rounded()) * 50) ft" }
            return String(format: miles < 10 ? "%.1f mi" : "%.0f mi", miles)
        }
    }

    static func duration(_ seconds: TimeInterval) -> String {
        let mins = Int((seconds / 60).rounded(.up))
        return mins < 60 ? "\(mins) min" : "\(mins / 60) h \(mins % 60) min"
    }

    static func arrival(_ seconds: TimeInterval) -> String {
        arrivalFormatter.string(from: Date().addingTimeInterval(seconds))
    }
}
