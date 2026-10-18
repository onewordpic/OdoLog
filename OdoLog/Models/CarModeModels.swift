import Foundation

nonisolated struct OBDReading: Equatable, Sendable {
    let timestamp: Date
    /// Kilometres per hour.
    let speed: Double
    let rpm: Double
    /// Degrees Celsius.
    let coolantTemp: Double
    /// Fraction in 0...1, when supported by the adapter.
    let fuelLevel: Double?
}

/// An in-memory trip, separate from the existing synced manual Trip model.
nonisolated struct OBDTrip: Equatable, Sendable {
    let vehicleID: UUID
    private(set) var startTime: Date?
    private(set) var endTime: Date?
    private(set) var distanceKm = 0.0
    private(set) var sampledDuration = 0.0
    private var previous: OBDReading?

    var averageSpeed: Double? {
        sampledDuration > 0 ? distanceKm / sampledDuration * 3600 : nil
    }

    mutating func ingest(_ reading: OBDReading) {
        guard endTime == nil, reading.speed.isFinite, reading.speed >= 0,
              reading.timestamp.timeIntervalSinceReferenceDate.isFinite else { return }
        if let previous {
            let elapsed = reading.timestamp.timeIntervalSince(previous.timestamp)
            guard elapsed > 0 else { return }
            // Do not invent distance across a disconnected or suspended interval.
            if elapsed <= 5 {
                distanceKm += (previous.speed + reading.speed) / 2 * elapsed / 3600
                sampledDuration += elapsed
            }
        } else {
            startTime = reading.timestamp
        }
        previous = reading
    }

    mutating func finish() {
        endTime = previous?.timestamp
    }
}

nonisolated struct Accessory: Identifiable, Codable, Equatable, Sendable {
    enum Kind: String, Codable, CaseIterable, Sendable {
        case fogLamp, ambientLight, other
    }

    enum LaunchAction: Codable, Equatable, Sendable {
        case urlScheme(String)
        case shortcut(String)

        var url: URL? {
            switch self {
            case .urlScheme(let value):
                let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
                guard let url = URL(string: trimmed), let scheme = url.scheme,
                      !["http", "https", "file", "javascript", "data"].contains(scheme.lowercased())
                else { return nil }
                return url
            case .shortcut(let name):
                let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { return nil }
                var components = URLComponents()
                components.scheme = "shortcuts"
                components.host = "run-shortcut"
                components.queryItems = [URLQueryItem(name: "name", value: trimmed)]
                return components.url
            }
        }
    }

    let id: UUID
    var name: String
    var type: Kind
    var launchAction: LaunchAction

    static var defaults: [Accessory] {
        [
            Accessory(id: UUID(), name: "Fog lamp (KVD)", type: .fogLamp, launchAction: .urlScheme("")),
            Accessory(id: UUID(), name: "Ambient light", type: .ambientLight, launchAction: .urlScheme(""))
        ]
    }
}

nonisolated struct CarFuelInput {
    let litres: Double
    let amount: Double
    let odometer: Double
    var rate: Double { amount / litres }

    init(litres: String, amount: String, odometer: String, locale: Locale = .current) throws {
        func number(_ text: String) -> Double? {
            // Strict parsing prevents accepting a numeric prefix followed by junk.
            let separator = locale.decimalSeparator ?? "."
            let normalized = text.trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: separator, with: ".")
            return Double(normalized)
        }
        guard let litres = number(litres), litres.isFinite, litres > 0,
              let amount = number(amount), amount.isFinite, amount > 0,
              let odometer = number(odometer), odometer.isFinite, odometer > 0,
              (amount / litres).isFinite else {
            throw CarModeError.invalidFuelInput
        }
        self.litres = litres
        self.amount = amount
        self.odometer = odometer
    }
}

nonisolated enum CarModeError: LocalizedError {
    case notImplemented
    case invalidFuelInput

    var errorDescription: String? {
        switch self {
        case .notImplemented: "Hardware control is not available yet."
        case .invalidFuelInput: "Enter positive numbers for litres, amount, and odometer."
        }
    }
}
