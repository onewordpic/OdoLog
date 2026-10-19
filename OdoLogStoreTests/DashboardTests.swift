import CoreLocation
import Foundation
import Testing
@testable import OdoLog

@MainActor
private final class DashboardLocationSpy: CLLocationManager {
    var status: CLAuthorizationStatus = .notDetermined
    var whenInUseRequests = 0
    var alwaysRequests = 0
    var starts = 0
    var stops = 0
    override var authorizationStatus: CLAuthorizationStatus { status }
    override func requestWhenInUseAuthorization() { whenInUseRequests += 1 }
    override func requestAlwaysAuthorization() { alwaysRequests += 1 }
    override func startUpdatingLocation() { starts += 1 }
    override func stopUpdatingLocation() { stops += 1 }
}

struct DashboardSpeedTests {
    private let start = Date(timeIntervalSince1970: 1_000)

    @Test func convertsMetresPerSecondAndTracksMaximum() {
        var filter = DashboardSpeedFilter(startTime: start)
        let accepted1 = filter.ingest(speedMPS: 10, horizontalAccuracy: 5, timestamp: start, now: start)
        #expect(accepted1)
        #expect(filter.speedKmh == 36)
        #expect(filter.trip.maxSpeedKmh == 36)
        #expect(filter.trip.startTime == start)
    }

    @Test func rejectsNegativePoorStaleAndNonfiniteSamples() {
        var filter = DashboardSpeedFilter(startTime: start)
        let accepted2 = filter.ingest(speedMPS: -1, horizontalAccuracy: 5, timestamp: start, now: start)
        #expect(!accepted2)
        let accepted3 = filter.ingest(speedMPS: 10, horizontalAccuracy: 36, timestamp: start, now: start)
        #expect(!accepted3)
        let accepted4 = filter.ingest(speedMPS: 10, horizontalAccuracy: -1, timestamp: start, now: start)
        #expect(!accepted4)
        let accepted5 = filter.ingest(speedMPS: .nan, horizontalAccuracy: 5, timestamp: start, now: start)
        #expect(!accepted5)
        let accepted6 = filter.ingest(speedMPS: 10, horizontalAccuracy: 5, timestamp: start, now: start.addingTimeInterval(6))
        #expect(!accepted6)
        let accepted7 = filter.ingest(speedMPS: 10, horizontalAccuracy: 5, timestamp: start.addingTimeInterval(2), now: start)
        #expect(!accepted7)
        #expect(filter.trip.distanceKm == 0)
        #expect(filter.isLost(at: start))
    }

    @Test func integratesDistanceAndSmoothsDisplayOnly() throws {
        var filter = DashboardSpeedFilter(startTime: start)
        filter.ingest(speedMPS: 0, horizontalAccuracy: 5, timestamp: start, now: start)
        let next = start.addingTimeInterval(0.1)
        filter.ingest(speedMPS: 10, horizontalAccuracy: 5, timestamp: next, now: next)
        let displayed = try #require(filter.speedKmh)
        #expect(displayed > 0 && displayed < 5)
        #expect(filter.rawSpeedKmh == 36)
        #expect(!filter.canLogFuel(at: next))
        #expect(abs(filter.trip.distanceKm - 0.0005) < 0.000001)
    }

    @Test func doesNotIntegrateAcrossGPSLossOrSuspension() {
        var filter = DashboardSpeedFilter(startTime: start)
        filter.ingest(speedMPS: 10, horizontalAccuracy: 5, timestamp: start, now: start)
        #expect(filter.isLost(at: start.addingTimeInterval(6)))
        let later = start.addingTimeInterval(60)
        filter.ingest(speedMPS: 10, horizontalAccuracy: 5, timestamp: later, now: later)
        #expect(filter.trip.distanceKm == 0)
        filter.breakContinuity()
        filter.ingest(speedMPS: 10, horizontalAccuracy: 5, timestamp: later.addingTimeInterval(1), now: later.addingTimeInterval(1))
        #expect(filter.trip.distanceKm == 0)
    }

    @Test func ignoresDuplicateAndOutOfOrderReadings() {
        var filter = DashboardSpeedFilter(startTime: start)
        filter.ingest(speedMPS: 0, horizontalAccuracy: 5, timestamp: start, now: start)
        let accepted8 = filter.ingest(speedMPS: 20, horizontalAccuracy: 5, timestamp: start, now: start)
        #expect(!accepted8)
        let accepted9 = filter.ingest(speedMPS: 20, horizontalAccuracy: 5, timestamp: start.addingTimeInterval(-1), now: start)
        #expect(!accepted9)
        #expect(filter.rawSpeedKmh == 0)
        #expect(filter.canLogFuel(at: start))
        #expect(!filter.canLogFuel(at: start.addingTimeInterval(6)))
    }
}

struct DashboardFuelTests {
    private let time = Date(timeIntervalSince1970: 1_000)
    private var full: DashboardOdometer { .init(kilometres: 1000, timestamp: time) }

    @Test func usesNewerGPSWithoutAddingManualDistanceTwice() throws {
        let result = try #require(DashboardFuelEstimate.calculate(
            capacity: 45, kmPerLitre: 15, fullFill: full,
            manual: .init(kilometres: 1100, timestamp: time.addingTimeInterval(10)),
            gps: .init(kilometres: 1150, timestamp: time.addingTimeInterval(20))))
        #expect(result.litres == 35)
        #expect(result.rangeKm == 525)
    }

    @Test func newerManualReadingSupersedesGPS() throws {
        let result = try #require(DashboardFuelEstimate.calculate(
            capacity: 45, kmPerLitre: 15, fullFill: full,
            manual: .init(kilometres: 1300, timestamp: time.addingTimeInterval(30)),
            gps: .init(kilometres: 1150, timestamp: time.addingTimeInterval(20))))
        #expect(result.litres == 25)
        #expect(result.rangeKm == 375)
    }

    @Test func clampsEmptyAndDoesNotExceedCapacity() throws {
        let empty = try #require(DashboardFuelEstimate.calculate(
            capacity: 45, kmPerLitre: 15, fullFill: full,
            manual: .init(kilometres: 2000, timestamp: time.addingTimeInterval(1)), gps: nil))
        #expect(empty.litres == 0)
        #expect(empty.rangeKm == 0)
        #expect(empty.level == .critical)
        let fullResult = try #require(DashboardFuelEstimate.calculate(
            capacity: 45, kmPerLitre: 15, fullFill: full,
            manual: .init(kilometres: 900, timestamp: time.addingTimeInterval(-1)), gps: nil))
        #expect(fullResult.litres == 45)
    }

    @Test func requiresCalibrationCapacityAndMileage() {
        #expect(DashboardFuelEstimate.calculate(capacity: 45, kmPerLitre: 15, fullFill: nil, manual: nil, gps: nil) == nil)
        #expect(DashboardFuelEstimate.calculate(capacity: nil, kmPerLitre: 15, fullFill: full, manual: nil, gps: nil) == nil)
        #expect(DashboardFuelEstimate.calculate(capacity: 45, kmPerLitre: nil, fullFill: full, manual: nil, gps: nil) == nil)
        #expect(DashboardFuelEstimate.calculate(capacity: 45, kmPerLitre: 0, fullFill: full, manual: nil, gps: nil) == nil)
        #expect(DashboardFuelEstimate.calculate(capacity: .infinity, kmPerLitre: 15, fullFill: full, manual: nil, gps: nil) == nil)
    }

    @Test func thresholdsApplyBelowBoundary() {
        #expect(DashboardFuelEstimate(litres: 10, rangeKm: 150, fraction: 0.25).level == .normal)
        #expect(DashboardFuelEstimate(litres: 4, rangeKm: 60, fraction: 0.1).level == .low)
        #expect(DashboardFuelEstimate(litres: 20, rangeKm: 300, fraction: 0.251).level == .normal)
    }

    @Test func ignoresGPSFromBeforeFullFill() throws {
        let result = try #require(DashboardFuelEstimate.calculate(
            capacity: 45, kmPerLitre: 15, fullFill: full, manual: nil,
            gps: .init(kilometres: 2000, timestamp: time.addingTimeInterval(-1))))
        #expect(result.litres == 45)
    }
}

@MainActor
struct DashboardPreferencesTests {
    @Test func locationRequestsOnlyWhenInUseAndStops() {
        let manager = DashboardLocationSpy()
        let location = DashboardLocation(vehicleID: UUID(), manager: manager)
        location.start()
        #expect(manager.whenInUseRequests == 1)
        #expect(manager.alwaysRequests == 0)
        manager.status = .authorizedWhenInUse
        location.locationManagerDidChangeAuthorization(manager)
        #expect(manager.starts == 1)
        location.stop()
        #expect(manager.stops == 1)
        location.locationManagerDidChangeAuthorization(manager)
        #expect(manager.starts == 1)
        #expect(location.filter.isLost(at: .now))
        #expect(!manager.allowsBackgroundLocationUpdates)
    }

    @Test func dashboardAndFuelIntentsStillRoute() async throws {
        let router = DashboardRouter.shared
        let previousPending = router.pending
        let previousVehicle = router.vehicleID
        defer {
            router.pending = previousPending
            router.vehicleID = previousVehicle
            _ = QuickActionsRouter.shared.consumeLogFuel()
        }
        router.pending = false
        _ = try await OpenDashboardIntent().perform()
        #expect(router.pending)
        _ = try await LogFuelAppIntent().perform()
        let requestedFuel = QuickActionsRouter.shared.consumeLogFuel()
        #expect(requestedFuel)
    }

    @Test func bothThemesPersistAndOldThemesFallBack() throws {
        let suite = "DashboardTests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set("neonCyan", forKey: "dashboard.theme")
        #expect(DashboardPreferences(defaults: defaults).theme == .dark)
        for theme in DashboardTheme.allCases {
            let preferences = DashboardPreferences(defaults: defaults)
            preferences.theme = theme
            #expect(DashboardPreferences(defaults: defaults).theme == theme)
        }
    }

    @Test func screenAwakeReleasesAndRestoresPreviousState() {
        var disabled = false
        let controller = DashboardScreenAwake(read: { disabled }, write: { disabled = $0 })
        let first = UUID()
        let second = UUID()
        controller.setActive(true, owner: first)
        controller.setActive(true, owner: first)
        #expect(disabled)
        controller.setActive(true, owner: second)
        controller.setActive(false, owner: first)
        #expect(disabled)
        controller.setActive(false, owner: second)
        #expect(!disabled)
        disabled = true
        controller.setActive(true, owner: first)
        controller.setActive(false, owner: first)
        #expect(disabled)
    }

    @Test func capacityIsLocalPerVehicleAndSurvivesReload() throws {
        let suite = "DashboardTests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let first = Vehicle(name: "i20", fuelType: .petrol, icon: .car, make: "Hyundai")
        let second = Vehicle(name: "Other", fuelType: .petrol, icon: .car)
        let preferences = DashboardPreferences(defaults: defaults)
        #expect(preferences.tankCapacityLitres(for: first) == 45)
        #expect(preferences.tankCapacityLitres(for: second) == nil)
        preferences.setTankCapacityLitres(42, for: first.id)
        preferences.setTankCapacityLitres(50, for: second.id)
        preferences.theme = .dim
        let reloaded = DashboardPreferences(defaults: defaults)
        #expect(reloaded.tankCapacityLitres(for: first) == 42)
        #expect(reloaded.tankCapacityLitres(for: second) == 50)
        #expect(reloaded.theme == .dim)
    }

    @Test func manualAnchorReplacesOlderGPS() throws {
        let suite = "DashboardTests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let preferences = DashboardPreferences(defaults: defaults)
        let vehicleID = UUID()
        let date = Date(timeIntervalSince1970: 1000)
        preferences.saveGPSOdometer(.init(kilometres: 1100, timestamp: date), for: vehicleID)
        let location = DashboardLocation(vehicleID: vehicleID, preferences: preferences)
        location.synchronize(manual: .init(kilometres: 1000, timestamp: date.addingTimeInterval(-1)))
        #expect(location.gpsOdometer?.kilometres == 1100)
        location.synchronize(manual: .init(kilometres: 1200, timestamp: date.addingTimeInterval(1)))
        #expect(location.gpsOdometer?.kilometres == 1200)
    }
}
