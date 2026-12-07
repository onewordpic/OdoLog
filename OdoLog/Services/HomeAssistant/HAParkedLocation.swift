import CoreLocation
import Foundation
import Observation

/// One location fix when a trip ends, for the car's device tracker in Home Assistant.
/// Trips usually end with OdoLog in the background, so this needs "Always" access.
@MainActor @Observable
final class HAParkedLocation: NSObject, CLLocationManagerDelegate {
    static let shared = HAParkedLocation()

    private(set) var authorization: CLAuthorizationStatus
    @ObservationIgnored private let manager = CLLocationManager()
    @ObservationIgnored private var waiters: [CheckedContinuation<HALocation?, Never>] = []

    override init() {
        authorization = manager.authorizationStatus
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
    }

    var hasAlways: Bool { authorization == .authorizedAlways }

    /// Shows the iOS prompt (When In Use first time, then the upgrade to Always).
    func requestAlways() {
        manager.requestAlwaysAuthorization()
    }

    /// A single fix, or nil without access or when iOS can't get one.
    func currentLocation() async -> HALocation? {
        guard authorization == .authorizedAlways || authorization == .authorizedWhenInUse else { return nil }
        return await withCheckedContinuation { continuation in
            waiters.append(continuation)
            if waiters.count == 1 { manager.requestLocation() }
        }
    }

    private func finish(_ location: HALocation?) {
        let pending = waiters
        waiters = []
        pending.forEach { $0.resume(returning: location) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let fix = locations.last.flatMap { l -> HALocation? in
            guard l.horizontalAccuracy >= 0, l.horizontalAccuracy <= 200 else { return nil }
            return HALocation(latitude: l.coordinate.latitude, longitude: l.coordinate.longitude, accuracy: l.horizontalAccuracy)
        }
        Task { @MainActor in self.finish(fix) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in self.finish(nil) }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in self.authorization = status }
    }
}
