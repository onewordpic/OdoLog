import CoreLocation
import Foundation
import Observation

@MainActor
@Observable
final class DashboardLocation: NSObject, CLLocationManagerDelegate {
    private let manager: CLLocationManager
    private(set) var filter = DashboardSpeedFilter()
    private(set) var authorization: CLAuthorizationStatus = .notDetermined
    private(set) var gpsOdometer: DashboardOdometer?
    private var active = false
    private var manualAnchor: DashboardOdometer?
    private let vehicleID: UUID
    private let preferences: DashboardPreferences

    init(vehicleID: UUID, preferences: DashboardPreferences = .shared, manager: CLLocationManager = CLLocationManager()) {
        self.manager = manager
        self.vehicleID = vehicleID
        self.preferences = preferences
        gpsOdometer = preferences.gpsOdometer(for: vehicleID)
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        manager.activityType = .automotiveNavigation
        manager.distanceFilter = kCLDistanceFilterNone
        manager.pausesLocationUpdatesAutomatically = false
        manager.allowsBackgroundLocationUpdates = false
        authorization = manager.authorizationStatus
    }

    func start() {
        active = true
        authorization = manager.authorizationStatus
        switch authorization {
        case .notDetermined: manager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse, .authorizedAlways: manager.startUpdatingLocation()
        default: break
        }
    }

    func stop() {
        active = false
        manager.stopUpdatingLocation()
        filter.breakContinuity()
        if let gpsOdometer { preferences.saveGPSOdometer(gpsOdometer, for: vehicleID) }
    }

    func synchronize(manual: DashboardOdometer?) {
        guard manual != manualAnchor else { return }
        manualAnchor = manual
        guard let manual else {
            gpsOdometer = nil
            return
        }
        if gpsOdometer == nil || manual.timestamp >= (gpsOdometer?.timestamp ?? .distantPast) {
            gpsOdometer = manual
            filter.breakContinuity()
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        authorization = manager.authorizationStatus
        if active {
            if authorization == .authorizedWhenInUse || authorization == .authorizedAlways {
                manager.startUpdatingLocation()
            } else {
                manager.stopUpdatingLocation()
                filter.breakContinuity()
            }
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard active else { return }
        for location in locations {
            let before = filter.trip.distanceKm
            if filter.ingest(speedMPS: location.speed, horizontalAccuracy: location.horizontalAccuracy,
                             timestamp: location.timestamp, now: .now),
               let baseline = gpsOdometer, location.timestamp >= baseline.timestamp {
                gpsOdometer = DashboardOdometer(
                    kilometres: baseline.kilometres + filter.trip.distanceKm - before,
                    timestamp: location.timestamp
                )
            }
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        filter.breakContinuity()
    }
}

/// Refuel dates are day-granular. Preserve creation time only for same-day logs;
/// entering an old fill today must not make its odometer newer than today's GPS.
enum DashboardLogTime {
    static func date(_ day: String, createdAt: Date) -> Date {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        guard let date = formatter.date(from: day) else { return createdAt }
        return Calendar.current.isDate(date, inSameDayAs: createdAt) ? createdAt : date
    }
}
