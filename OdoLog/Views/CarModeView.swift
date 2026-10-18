import SwiftUI

struct CarModeView: View {
    let vehicle: Vehicle
    @Environment(OdoLogStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @State private var preferences = CarModePreferences.shared
    @State private var session: CarModeSession
    @State private var awakeLease = CarModeAwakeLease()
    @State private var showFuel = false
    @State private var errorMessage: String?

    init(vehicle: Vehicle, provider: (any OBDProvider)? = nil, isDemo: Bool = false) {
        self.vehicle = vehicle
        _session = State(initialValue: CarModeSession(vehicleID: vehicle.id, provider: provider, isDemo: isDemo))
    }

    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        VStack(alignment: .leading) {
                            Text("Car Mode").font(.headline)
                            Text(vehicle.displayName).font(.title.bold())
                        }
                        Spacer()
                        Button("Close", systemImage: "xmark") { dismiss() }
                            .buttonStyle(CarModeButtonStyle())
                    }
                    let columns = Array(repeating: GridItem(.flexible(), spacing: 16),
                                        count: geometry.size.width > 650 ? 2 : 1)
                    LazyVGrid(columns: columns, spacing: 16) {
                        CarModeStats(vehicle: vehicle)
                        VStack(alignment: .leading, spacing: 12) {
                            if vehicle.fuelType.isFuelable {
                                Button("Log fuel", systemImage: "fuelpump.fill") { showFuel = true }
                                    .buttonStyle(CarModeButtonStyle())
                            }
                            if vehicle.icon == .bike && vehicle.hasReserve {
                                Button(action: toggleReserve) {
                                    Label(store.reserveOdo(for: vehicle.id) == nil ? "On reserve: Off" : "On reserve: On",
                                          systemImage: "fuelpump")
                                }
                                .buttonStyle(CarModeButtonStyle())
                                .accessibilityValue(store.reserveOdo(for: vehicle.id) == nil ? "Off" : "On")
                            }
                        }
                    }
                    CarModeLiveStrip(session: session)
                    Text("Car Controls").font(.title2.bold())
                    LazyVGrid(columns: columns, spacing: 12) {
                        ForEach(preferences.accessories) { accessory in
                            Button {
                                guard let url = accessory.launchAction.url else {
                                    errorMessage = "Configure \(accessory.name) in Settings → Car Mode → Car Controls."
                                    return
                                }
                                openURL(url) { accepted in
                                    if !accepted { errorMessage = "Could not open \(accessory.name). Check its URL or shortcut in Settings." }
                                }
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(accessory.name)
                                    if accessory.launchAction.url == nil {
                                        Text("Set up in Settings").font(.headline)
                                    }
                                }
                            }
                            .buttonStyle(CarModeButtonStyle())
                        }
                    }
                }
                .padding(20)
            }
        }
        .background(.black)
        .foregroundStyle(.white)
        .tint(.white)
        .preferredColorScheme(.dark)
        .font(.title2)
        .statusBarHidden()
        .onAppear { awakeLease.setActive(scenePhase == .active) }
        .onChange(of: scenePhase) { _, phase in awakeLease.setActive(phase == .active) }
        .onDisappear { awakeLease.setActive(false) }
        .task(id: scenePhase) {
            if scenePhase == .active { await session.run() }
        }
        .sheet(isPresented: $showFuel) {
            CarModeFuelSheet(vehicle: vehicle, lastOdometer: store.lastOdo(for: vehicle.id))
        }
        .alert("Car Mode", isPresented: Binding(
            get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK") { errorMessage = nil }
        } message: { Text(errorMessage ?? "") }
    }

    private func toggleReserve() {
        guard let odo = store.lastOdo(for: vehicle.id) else {
            errorMessage = "Log an odometer reading before marking reserve."
            return
        }
        do {
            if store.reserveOdo(for: vehicle.id) != nil {
                store.clearReserveWithoutRefuel(for: vehicle.id, at: odo)
            } else {
                try store.validateReserveOdometer(odo, for: vehicle.id)
                store.markReserve(for: vehicle.id, at: odo, note: "Car Mode: using last logged odometer")
            }
        } catch { errorMessage = error.localizedDescription }
    }
}

struct CarModeButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.title2.bold())
            .frame(maxWidth: .infinity, minHeight: 64)
            .padding(.horizontal, 16)
            .background(configuration.isPressed ? Color.white.opacity(0.3) : Color.white.opacity(0.14),
                        in: RoundedRectangle(cornerRadius: 16))
            .overlay { RoundedRectangle(cornerRadius: 16).stroke(.white.opacity(0.65)) }
            .contentShape(Rectangle())
    }
}

private struct CarModeStats: View {
    let vehicle: Vehicle
    @Environment(OdoLogStore.self) private var store

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(store.mileageResult(for: vehicle.id).kmpl.map(Format.kmpl) ?? "— km/L")
                .font(.largeTitle.bold()).monospacedDigit()
            Text("Current average").font(.headline)
            if let fill = store.refuels(for: vehicle.id).first {
                Text("Last fill: \(fill.litres.formatted(.number.precision(.fractionLength(1)))) L")
                Text(fill.refuelDate).font(.headline)
            } else {
                Text("No fills yet")
            }
            if let trip = store.trips(for: vehicle.id).first,
               let start = trip.startOdoKm, let end = trip.endOdoKm, end >= start {
                Text("Last trip: \(Format.km(end - start))")
            } else {
                Text("Trip distance: —")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

private struct CarModeLiveStrip: View {
    let session: CarModeSession

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(session.message).font(.headline)
            if let reading = session.reading {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 24) { values(reading) }
                    VStack(alignment: .leading, spacing: 12) { values(reading) }
                }
                Text("\(session.isDemo ? "Demo trip" : "Live trip"): \(Format.km(session.trip.distanceKm))")
            }
        }
        .monospacedDigit()
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .overlay { RoundedRectangle(cornerRadius: 16).stroke(.white.opacity(0.65)) }
    }

    @ViewBuilder
    private func values(_ reading: OBDReading) -> some View {
        Text("\(reading.speed.formatted(.number.precision(.fractionLength(0)))) km/h")
        Text("\(reading.rpm.formatted(.number.precision(.fractionLength(0)))) rpm")
        Text("\(reading.coolantTemp.formatted(.number.precision(.fractionLength(0)))) °C")
        if let fuel = reading.fuelLevel {
            Text("Fuel \(fuel.formatted(.percent.precision(.fractionLength(0))))")
        }
    }
}
