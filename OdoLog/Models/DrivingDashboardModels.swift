import Foundation

/// Units are explicit so a future OBD source can feed the same trip model.
nonisolated struct DashboardTrip: Equatable, Sendable {
    let startTime: Date
    var distanceKm = 0.0
    var maxSpeedKmh = 0.0
}

nonisolated struct DashboardSpeedFilter {
    private(set) var speedKmh: Double?
    private(set) var rawSpeedKmh: Double?
    private(set) var lastAcceptedTime: Date?
    private(set) var trip: DashboardTrip

    init(startTime: Date = .now) {
        trip = DashboardTrip(startTime: startTime)
    }

    func isLost(at now: Date) -> Bool {
        guard let lastAcceptedTime else { return true }
        return now.timeIntervalSince(lastAcceptedTime) > 5
    }

    mutating func breakContinuity() {
        lastAcceptedTime = nil
        speedKmh = nil
        rawSpeedKmh = nil
    }

    @discardableResult
    mutating func ingest(speedMPS: Double, horizontalAccuracy: Double, timestamp: Date, now: Date) -> Bool {
        let age = now.timeIntervalSince(timestamp)
        guard speedMPS.isFinite, speedMPS >= 0,
              horizontalAccuracy.isFinite, (0...35).contains(horizontalAccuracy),
              age.isFinite, (-1...5).contains(age) else { return false }
        let speed = speedMPS * 3.6
        guard speed.isFinite else { return false }
        if let previous = lastAcceptedTime {
            let elapsed = timestamp.timeIntervalSince(previous)
            guard elapsed > 0 else { return false }
            if elapsed <= 5, let rawSpeedKmh {
                // Integrating GPS Doppler speed avoids stationary coordinate jitter.
                trip.distanceKm += (rawSpeedKmh + speed) / 2 * elapsed / 3600
                let alpha = 1 - exp(-elapsed / 0.8)
                speedKmh = (speedKmh ?? speed) + alpha * (speed - (speedKmh ?? speed))
            } else {
                speedKmh = speed
            }
        } else {
            speedKmh = speed
        }
        rawSpeedKmh = speed
        lastAcceptedTime = timestamp
        trip.maxSpeedKmh = max(trip.maxSpeedKmh, speed)
        return true
    }

    func canLogFuel(at now: Date) -> Bool {
        !isLost(at: now) && (rawSpeedKmh ?? .infinity) <= 5
    }
}

nonisolated struct DashboardOdometer: Codable, Equatable, Sendable {
    let kilometres: Double
    let timestamp: Date
}

nonisolated struct DashboardFuelEstimate: Equatable {
    enum Level { case normal, low, critical }
    let litres: Double
    let rangeKm: Double
    let fraction: Double
    var level: Level { fraction < 0.1 ? .critical : fraction < 0.25 ? .low : .normal }

    static func calculate(capacity: Double?, kmPerLitre: Double?, fullFill: DashboardOdometer?,
                          manual: DashboardOdometer?, gps: DashboardOdometer?) -> Self? {
        guard let capacity, capacity.isFinite, capacity > 0,
              let kmPerLitre, kmPerLitre.isFinite, kmPerLitre > 0,
              let fullFill, fullFill.kilometres.isFinite, fullFill.kilometres >= 0 else { return nil }
        let candidates = [manual, gps].compactMap { $0 }.filter {
            $0.timestamp >= fullFill.timestamp && $0.kilometres.isFinite && $0.kilometres >= fullFill.kilometres
        }
        let latest = candidates.max { $0.timestamp < $1.timestamp } ?? fullFill
        let distance = max(0, latest.kilometres - fullFill.kilometres)
        let litres = min(capacity, max(0, capacity - distance / kmPerLitre))
        let range = litres * kmPerLitre
        guard range.isFinite else { return nil }
        return Self(litres: litres, rangeKm: range, fraction: litres / capacity)
    }

    /// On reserve (or with a car's low-fuel light on) the reading at that moment wins: count
    /// the reserve litres down from the odometer where it started.
    static func onReserve(capacity: Double?, kmPerLitre: Double?, reserveLitres: Double,
                          markedKm: Double, currentKm: Double?) -> Self? {
        guard let kmPerLitre, kmPerLitre.isFinite, kmPerLitre > 0, reserveLitres > 0 else { return nil }
        let driven = max(0, (currentKm ?? markedKm) - markedKm)
        let litres = max(0, reserveLitres - driven / kmPerLitre)
        let fraction: Double
        if let capacity, capacity.isFinite, capacity > 0 {
            fraction = min(1, litres / capacity)
        } else {
            fraction = 0.1 * litres / reserveLitres
        }
        return Self(litres: litres, rangeKm: litres * kmPerLitre, fraction: fraction)
    }
}

nonisolated enum DashboardTheme: String, CaseIterable, Identifiable {
    case dark, dim
    var id: String { rawValue }
    var title: String { self == .dark ? "Dark" : "Dim" }
}
