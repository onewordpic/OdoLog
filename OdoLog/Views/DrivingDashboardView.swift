import CoreLocation
import SwiftUI

struct DrivingDashboardView: View {
    let vehicle: Vehicle
    @Environment(OdoLogStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var preferences = DashboardPreferences.shared
    @State private var location: DashboardLocation
    @State private var keepScreenOn = true
    @State private var showFuel = false
    @State private var awakeOwner = UUID()

    init(vehicle: Vehicle) {
        self.vehicle = vehicle
        _location = State(initialValue: DashboardLocation(vehicleID: vehicle.id))
    }

    private var manualReadings: [DashboardOdometer] {
        let fills = store.refuels(for: vehicle.id).compactMap { fill -> DashboardOdometer? in
            guard let odo = fill.odoKm else { return nil }
            return DashboardOdometer(kilometres: odo,
                                     timestamp: DashboardLogTime.date(fill.refuelDate, createdAt: fill.createdAt))
        }
        let maintenance = store.maintenance(for: vehicle.id).compactMap { log -> DashboardOdometer? in
            guard let odo = log.odoKm else { return nil }
            return DashboardOdometer(kilometres: odo,
                                     timestamp: DashboardLogTime.date(log.serviceDate, createdAt: log.createdAt))
        }
        let trips = store.trips(for: vehicle.id).compactMap { trip -> DashboardOdometer? in
            guard let odo = trip.endOdoKm ?? trip.startOdoKm else { return nil }
            return DashboardOdometer(kilometres: odo,
                                     timestamp: DashboardLogTime.date(trip.tripDate, createdAt: trip.createdAt))
        }
        return (fills + maintenance + trips).filter { $0.kilometres.isFinite && $0.kilometres >= 0 }
    }

    private var latestManual: DashboardOdometer? {
        manualReadings.max { $0.timestamp < $1.timestamp }
    }

    private var fullFill: Refuel? {
        store.refuels(for: vehicle.id).first(where: \.fullTank)
    }

    private var estimate: DashboardFuelEstimate? {
        let calibration = fullFill.flatMap { fill in
            fill.odoKm.map {
                DashboardOdometer(kilometres: $0, timestamp: DashboardLogTime.date(fill.refuelDate, createdAt: fill.createdAt))
            }
        }
        return DashboardFuelEstimate.calculate(
            capacity: preferences.tankCapacityLitres(for: vehicle),
            kmPerLitre: store.mileageResult(for: vehicle.id).kmpl,
            fullFill: calibration, manual: latestManual, gps: location.gpsOdometer
        )
    }

    private var calibrationMessage: String {
        if fullFill == nil { return "Log a full tank to calibrate" }
        if fullFill?.odoKm == nil { return "Add an odometer to the last full fill" }
        if preferences.tankCapacityLitres(for: vehicle) == nil { return "Set tank capacity in the Vehicle screen" }
        return "More fuel logs needed to calculate mileage"
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { timeline in
            DrivingDashboardDisplay(
                vehicleName: vehicle.displayName,
                speed: location.filter.isLost(at: timeline.date) ? nil : location.filter.speedKmh,
                gpsStatus: gpsStatus,
                fuel: estimate,
                calibrationMessage: calibrationMessage,
                tripKm: location.filter.trip.distanceKm,
                canLogFuel: vehicle.fuelType.isFuelable && location.filter.canLogFuel(at: timeline.date),
                theme: $preferences.theme,
                keepScreenOn: $keepScreenOn,
                onLogFuel: {
                    guard location.filter.canLogFuel(at: .now) else { return }
                    showFuel = true
                },
                onClose: { dismiss() }
            )
        }
        .preferredColorScheme(.dark)
        .statusBarHidden()
        .onAppear {
            location.synchronize(manual: latestManual)
            if scenePhase == .active { location.start() }
            updateAwake()
        }
        .onChange(of: latestManual) { _, reading in location.synchronize(manual: reading) }
        .onChange(of: keepScreenOn) { _, _ in updateAwake() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { location.start() } else { location.stop() }
            updateAwake()
        }
        .onDisappear {
            location.stop()
            DashboardScreenAwake.shared.setActive(false, owner: awakeOwner)
        }
        .sheet(isPresented: $showFuel) {
            NavigationStack { LogFuelSheet(vehicle: vehicle) }
        }
    }

    private func updateAwake() {
        DashboardScreenAwake.shared.setActive(keepScreenOn && scenePhase == .active, owner: awakeOwner)
    }

    private var gpsStatus: String {
        switch location.authorization {
        case .denied, .restricted: "GPS lost • location unavailable"
        case .notDetermined: "Waiting for location permission"
        default: "GPS lost"
        }
    }
}
