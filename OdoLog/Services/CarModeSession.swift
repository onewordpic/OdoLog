import Foundation
import Observation
import UIKit

@MainActor
@Observable
final class CarModeSession {
    private(set) var reading: OBDReading?
    private(set) var trip: OBDTrip
    private(set) var isDemo = false
    private(set) var message = "No adapter"
    private let provider: (any OBDProvider)?

    init(vehicleID: UUID, provider: (any OBDProvider)? = nil, isDemo: Bool = false) {
        trip = OBDTrip(vehicleID: vehicleID)
        self.provider = provider
        self.isDemo = isDemo
    }

    /// Owned by a SwiftUI task so dismissing or backgrounding cancels consumption.
    func run() async {
        guard let provider else { return }
        trip = OBDTrip(vehicleID: trip.vehicleID)
        message = "Connecting…"
        do {
            try await provider.connect()
            try Task.checkCancellation()
            message = isDemo ? "Demo OBD • simulated" : "Live OBD"
            for await value in provider.readings {
                guard !Task.isCancelled else { break }
                reading = value
                trip.ingest(value)
            }
        } catch is CancellationError {
        } catch {
            message = error.localizedDescription
        }
        await provider.disconnect()
        trip.finish()
        reading = nil
        if Task.isCancelled { message = "No adapter" }
    }
}

/// Restores the prior idle timer setting, including when another scene owns a lease.
@MainActor
final class CarModeAwakeLease {
    private static var owners = Set<UUID>()
    private static var previousValue = false
    private let id = UUID()

    func setActive(_ active: Bool) {
        if active {
            guard !Self.owners.contains(id) else { return }
            if Self.owners.isEmpty {
                Self.previousValue = UIApplication.shared.isIdleTimerDisabled
            }
            Self.owners.insert(id)
            UIApplication.shared.isIdleTimerDisabled = true
        } else {
            guard Self.owners.remove(id) != nil else { return }
            if Self.owners.isEmpty {
                UIApplication.shared.isIdleTimerDisabled = Self.previousValue
            }
        }
    }
}
