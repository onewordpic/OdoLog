import CoreLocation
import SwiftUI

struct DrivingDashboardView: View {
    let vehicle: Vehicle
    @Environment(OdoLogStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var preferences = DashboardPreferences.shared
    @State private var location: DashboardLocation
    @State private var keepScreenOn = true
    @State private var night = false
    @State private var showFuel = false
    @State private var orientationError: String?

    init(vehicle: Vehicle) {
        self.vehicle = vehicle
        _location = State(initialValue: DashboardLocation(vehicleID: vehicle.id))
    }

    private var accent: Color {
        switch preferences.theme {
        case .neonCyan: Color(red: 0.25, green: 0.95, blue: 1)
        case .amberRetro: Color(red: 1, green: 0.73, blue: 0.25)
        case .stealth: .white
        }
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
            let lost = location.filter.isLost(at: timeline.date)
            GeometryReader { geometry in
                ScrollView {
                    VStack(spacing: 12) {
                        header
                        let layout = geometry.size.width > 600
                            ? AnyLayout(HStackLayout(alignment: .center, spacing: 32))
                            : AnyLayout(VStackLayout(spacing: 16))
                        layout {
                            speedPanel(lost: lost)
                            fuelPanel
                        }
                        .frame(minHeight: max(140, geometry.size.height - 170))
                        controls(now: timeline.date)
                        if let orientationError {
                            Text("Landscape unavailable: \(orientationError)").font(.caption)
                        }
                    }
                    .padding(.horizontal, 24)
                    .padding(.vertical, 12)
                }
            }
        }
        .foregroundStyle(accent.opacity(night ? 0.65 : 1))
        .background(.black)
        .tint(accent)
        .preferredColorScheme(.dark)
        .statusBarHidden()
        .background {
            DashboardScreen(keepAwake: keepScreenOn, active: scenePhase == .active) { orientationError = $0 }
                .frame(width: 0, height: 0)
        }
        .onAppear {
            location.synchronize(manual: latestManual)
            if scenePhase == .active { location.start() }
        }
        .onChange(of: latestManual) { _, reading in location.synchronize(manual: reading) }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { location.start() } else { location.stop() }
        }
        .onDisappear { location.stop() }
        .sheet(isPresented: $showFuel) {
            NavigationStack { LogFuelSheet(vehicle: vehicle) }
        }
    }

    private var header: some View {
        HStack {
            Text(vehicle.displayName).font(.title3.bold())
            Spacer()
            Menu {
                Picker("Theme", selection: $preferences.theme) {
                    ForEach(DashboardTheme.allCases) { theme in
                        Text(theme.title).tag(theme)
                    }
                }
            } label: {
                Label(preferences.theme.title, systemImage: "circle.lefthalf.filled")
                    .frame(minWidth: 64, minHeight: 64)
            }
            Button("Close", systemImage: "xmark") { dismiss() }
                .frame(minWidth: 64, minHeight: 64)
        }
        .font(.headline)
        .buttonStyle(.plain)
    }

    private func speedPanel(lost: Bool) -> some View {
        VStack(spacing: 0) {
            Text(lost ? "—" : (location.filter.speedKmh ?? 0).formatted(.number.precision(.fractionLength(0))))
                .font(.system(size: 100, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .minimumScaleFactor(0.6)
                .lineLimit(1)
                .shadow(color: accent.opacity(preferences.theme == .stealth || night ? 0 : 0.35), radius: 10)
                .accessibilityLabel(lost ? "Speed unavailable" : "\(Int(location.filter.speedKmh ?? 0)) kilometres per hour")
            Text(lost ? gpsStatus : "km/h").font(.title3.bold())
            HStack(spacing: 20) {
                Text("Trip \(location.filter.trip.distanceKm.formatted(.number.precision(.fractionLength(1)))) km")
                Text("Max \(location.filter.trip.maxSpeedKmh.formatted(.number.precision(.fractionLength(0))))")
            }
            .font(.headline).monospacedDigit().padding(.top, 12)
        }
        .frame(maxWidth: .infinity)
    }

    private var gpsStatus: String {
        switch location.authorization {
        case .denied, .restricted: "GPS lost • location unavailable"
        case .notDetermined: "Waiting for location permission"
        default: "GPS lost"
        }
    }

    private var fuelPanel: some View {
        VStack(spacing: 8) {
            if let estimate {
                let gaugeColor: Color = estimate.level == .critical ? .red : estimate.level == .low ? .orange : accent
                ZStack {
                    Circle().trim(from: 0.1, to: 0.9).stroke(accent.opacity(0.15), style: StrokeStyle(lineWidth: 12, lineCap: .round))
                    Circle().trim(from: 0.1, to: 0.1 + 0.8 * estimate.fraction)
                        .stroke(gaugeColor, style: StrokeStyle(lineWidth: 12, lineCap: .round))
                        .animation(reduceMotion ? nil : .easeInOut(duration: 0.6), value: estimate.fraction)
                    VStack(spacing: 2) {
                        Text("\(estimate.litres.formatted(.number.precision(.fractionLength(1)))) L")
                            .font(.largeTitle.bold())
                        Text("Estimate").font(.headline)
                    }
                    .rotationEffect(.degrees(-90))
                }
                .rotationEffect(.degrees(90))
                .frame(width: 150, height: 150)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Estimated fuel")
                .accessibilityValue("\(estimate.litres.formatted()) litres, \(estimate.fraction.formatted(.percent))")
                Text("Range \(estimate.rangeKm.formatted(.number.precision(.fractionLength(0)))) km")
                    .font(.title2.bold())
                if estimate.level != .normal {
                    Text(estimate.level == .critical ? "Very low fuel" : "Low fuel").font(.headline).foregroundStyle(gaugeColor)
                }
            } else {
                Image(systemName: "fuelpump").font(.largeTitle)
                Text("Estimate").font(.title2.bold())
                Text(calibrationMessage).font(.headline).multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func controls(now: Date) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 16) { controlButtons(now: now) }
            VStack(spacing: 12) { controlButtons(now: now) }
        }
        .font(.headline)
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func controlButtons(now: Date) -> some View {
        Toggle("Keep screen on", isOn: $keepScreenOn).toggleStyle(.button)
            .frame(minHeight: 64)
        Toggle("Night", isOn: $night).toggleStyle(.button)
            .frame(minWidth: 64, minHeight: 64)
        Button {
            guard location.filter.canLogFuel(at: .now) else { return }
            showFuel = true
        } label: {
            Label("Log fuel", systemImage: "fuelpump.fill")
                .frame(minWidth: 120, minHeight: 64)
        }
        .disabled(!vehicle.fuelType.isFuelable || !location.filter.canLogFuel(at: now))
        .opacity(location.filter.canLogFuel(at: now) ? 1 : 0.4)
        .accessibilityHint("Available with a GPS fix at five kilometres per hour or less.")
    }
}
