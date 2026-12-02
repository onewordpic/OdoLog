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
    @State private var motion = DashboardMotion()
    @State private var obd = OBDSession.shared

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
        let kmPerLitre = store.mileageResult(for: vehicle.id).kmpl ?? store.effectiveKmpl(for: vehicle)
        if let marked = store.reserveOdo(for: vehicle.id), let reserveLitres = vehicle.reserveCapacityLitres {
            let current = [obdOdometer, latestManual, location.gpsOdometer]
                .compactMap { $0?.kilometres }.filter { $0.isFinite && $0 >= marked }.max()
            let logged = store.lastOdo(for: vehicle.id).flatMap { $0 >= marked ? $0 : nil }
            if let onReserve = DashboardFuelEstimate.onReserve(
                capacity: preferences.tankCapacityLitres(for: vehicle), kmPerLitre: kmPerLitre,
                reserveLitres: reserveLitres, markedKm: marked, currentKm: [current, logged].compactMap { $0 }.max()) {
                return onReserve
            }
        }
        return DashboardFuelEstimate.calculate(
            capacity: preferences.tankCapacityLitres(for: vehicle),
            kmPerLitre: store.mileageResult(for: vehicle.id).kmpl,
            fullFill: calibration, manual: latestManual, gps: obdOdometer ?? location.gpsOdometer
        )
    }

    private var obdLive: Bool { obd.status.isConnected && obd.vehicleId == vehicle.id }

    private var obdOdometer: DashboardOdometer? {
        guard obdLive, let reading = obd.currentOdometer else { return nil }
        return DashboardOdometer(kilometres: reading.value, timestamp: .now)
    }

    private var obdStatus: String {
        switch obd.status {
        case .live: return obdLive ? "OBD live" : "OBD on another vehicle"
        case .connecting, .initializing: return "Connecting OBD…"
        default: return obd.canReconnect ? "Connect OBD" : "No OBD adapter yet"
        }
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
                speed: obdLive ? obd.values[.speed] : (location.filter.isLost(at: timeline.date) ? nil : location.filter.speedKmh),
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
                onClose: { dismiss() },
                gear: obdLive ? obd.gear : nil,
                rpm: obdLive ? obd.values[.rpm] : nil,
                gForce: motion.isAvailable ? (motion.longitudinal, motion.lateral) : nil,
                peakG: motion.isAvailable ? (motion.peakAccel, motion.peakBrake, motion.peakLateral) : nil,
                obdStatus: obdStatus,
                onConnectOBD: (!obdLive && obd.canReconnect && !isConnecting) ? {
                    obd.store = store
                    Task { await obd.reconnectLast(vehicle: vehicle) }
                } : nil,
                onZeroMotion: { motion.zero() }
            )
        }
        .preferredColorScheme(.dark)
        .statusBarHidden()
        .task {
            // Dynamic Island / Lock Screen while the dashboard runs.
            DriveLiveActivity.dashboardOpen = true
            DriveLiveActivity.ensureStarted(vehicleName: vehicle.displayName)
            while !Task.isCancelled {
                pushLiveActivity()
                try? await Task.sleep(for: .seconds(2))
            }
        }
        .onAppear {
            location.synchronize(manual: latestManual)
            if scenePhase == .active { location.start(); motion.start() }
            updateAwake()
        }
        .onChange(of: latestManual) { _, reading in location.synchronize(manual: reading) }
        .onChange(of: keepScreenOn) { _, _ in updateAwake() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { location.start(); motion.start() } else { location.stop(); motion.stop() }
            updateAwake()
        }
        .onDisappear {
            DriveLiveActivity.dashboardOpen = false
            if obd.drive == nil { DriveLiveActivity.end() }
            location.stop()
            motion.stop()
            DashboardScreenAwake.shared.setActive(false, owner: awakeOwner)
        }
        .sheet(isPresented: $showFuel) {
            NavigationStack { LogFuelSheet(vehicle: vehicle) }
        }
    }

    private func pushLiveActivity() {
        let speed = obdLive ? obd.values[.speed] : (location.filter.isLost(at: .now) ? nil : location.filter.speedKmh)
        DriveLiveActivity.update(
            speedKmh: speed,
            gear: obdLive ? obd.gear : nil,
            distanceKm: obd.drive?.distanceKm ?? location.filter.trip.distanceKm,
            recording: obd.drive != nil
        )
    }

    private var isConnecting: Bool {
        switch obd.status { case .connecting, .initializing: true; default: false }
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
