import Foundation
import MapKit
import CoreLocation

@MainActor @Observable
final class NavigationEngine: NSObject {
    var authorization: CLAuthorizationStatus = .notDetermined
    var lastLocation: CLLocation?
    var destination: MKMapItem?
    var route: MKRoute?
    var snapshot: NavSnapshot?
    var isRouting = false
    var errorMessage: String?
    var simulating = false
    var arrived = false
    var isNavigating: Bool { destination != nil && route != nil }

    /// Called with every new snapshot (nil when navigation ends). Wired to the BLE link.
    @ObservationIgnored var onSnapshot: ((NavSnapshot?) -> Void)?

    @ObservationIgnored private let manager = CLLocationManager()
    @ObservationIgnored private var tracker: RouteTracker?
    @ObservationIgnored private var offRouteCount = 0
    @ObservationIgnored private var lastReroute = Date.distantPast
    @ObservationIgnored private var arrivedAt: Date?
    @ObservationIgnored private var simTimer: Timer?
    @ObservationIgnored private var simDistance = 0.0

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        manager.activityType = .automotiveNavigation
        manager.pausesLocationUpdatesAutomatically = false
        authorization = manager.authorizationStatus
    }

    func requestPermission() {
        if manager.authorizationStatus == .notDetermined { manager.requestWhenInUseAuthorization() }
    }

    /// Foreground location for search biasing and the map. Navigation keeps it on in the background.
    func setForeground(_ active: Bool) {
        if active || isNavigating { manager.startUpdatingLocation() } else { manager.stopUpdatingLocation() }
    }

    func navigate(to item: MKMapItem) async {
        stop()
        errorMessage = nil
        destination = item
        await computeRoute()
        guard route != nil else { destination = nil; return }
        manager.allowsBackgroundLocationUpdates = true
        manager.showsBackgroundLocationIndicator = true
        manager.startUpdatingLocation()
    }

    func stop() {
        setSimulation(false)
        destination = nil
        route = nil
        tracker = nil
        snapshot = nil
        arrived = false
        arrivedAt = nil
        if manager.allowsBackgroundLocationUpdates { manager.allowsBackgroundLocationUpdates = false }
        onSnapshot?(nil)
    }

    /// Drives along the route at ~50 km/h so the HUD can be tested parked or at a desk.
    func setSimulation(_ on: Bool) {
        simTimer?.invalidate()
        simTimer = nil
        simulating = on && tracker != nil
        guard simulating else { return }
        simDistance = tracker?.progress ?? 0
        simTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.simTick() }
        }
    }

    private func simTick() {
        guard let t = tracker else { return }
        let next = t.snapshot(at: simDistance)
        let speed = next.distanceToManeuver < 60 ? 6.0 : 13.9
        simDistance = min(t.totalDistance, simDistance + speed)
        let (coord, course) = t.coordinate(atDistance: simDistance)
        process(CLLocation(coordinate: coord, altitude: 0, horizontalAccuracy: 5, verticalAccuracy: 5,
                           course: course, speed: speed, timestamp: Date()))
    }

    private func computeRoute() async {
        guard let dest = destination else { return }
        isRouting = true
        defer { isRouting = false }
        let req = MKDirections.Request()
        if let loc = lastLocation {
            req.source = MKMapItem(placemark: MKPlacemark(coordinate: loc.coordinate))
        } else {
            req.source = .forCurrentLocation()
        }
        req.destination = dest
        req.transportType = .automobile
        do {
            let resp = try await MKDirections(request: req).calculate()
            guard let r = resp.routes.first else { throw URLError(.cannotFindHost) }
            let t = RouteTracker(route: r, destinationName: dest.name ?? "Destination")
            route = r
            tracker = t
            offRouteCount = 0
            lastReroute = Date()
            simDistance = 0
            if let loc = lastLocation, !simulating {
                process(loc)
            } else {
                publish(t.snapshot(at: 0))
            }
        } catch {
            errorMessage = "Couldn't get directions: \(error.localizedDescription)"
        }
    }

    private func publish(_ s: NavSnapshot) {
        snapshot = s
        onSnapshot?(s)
    }

    private func process(_ loc: CLLocation) {
        lastLocation = loc
        guard var t = tracker, destination != nil else { return }
        let result = t.update(with: loc)
        tracker = t
        var snap = result.snapshot

        if snap.remainingDistance < 30 {
            if arrivedAt == nil { arrivedAt = Date() }
            arrived = true
            snap.maneuver = .arrive
            snap.distanceToManeuver = 0
            snap.street = destination?.name ?? "Destination"
        }
        publish(snap)
        if let a = arrivedAt, Date().timeIntervalSince(a) > 45 { stop(); return }
        if arrived { return }

        let acc = loc.horizontalAccuracy
        let threshold = max(45, acc * 1.5)
        if acc >= 0, acc < 65, result.offRouteDistance > threshold { offRouteCount += 1 } else { offRouteCount = 0 }
        if offRouteCount >= 3, !isRouting, Date().timeIntervalSince(lastReroute) > 8 {
            offRouteCount = 0
            lastReroute = Date()
            Task { await computeRoute() }
        }
    }
}

extension NavigationEngine: CLLocationManagerDelegate {
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        MainActor.assumeIsolated {
            authorization = manager.authorizationStatus
            if authorization == .authorizedWhenInUse || authorization == .authorizedAlways {
                manager.startUpdatingLocation()
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        MainActor.assumeIsolated {
            guard let loc = locations.last, !simulating else { return }
            if isNavigating { process(loc) } else { lastLocation = loc }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}
}
