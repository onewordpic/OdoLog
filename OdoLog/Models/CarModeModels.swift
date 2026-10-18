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

nonisolated enum CarModeError: LocalizedError {
    case notImplemented
    var errorDescription: String? { "Hardware control is not available yet." }
}
