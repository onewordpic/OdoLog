import SwiftUI

/// Bluetooth LE OBD-II: live gauges, fault codes, odometer and drive recording.
struct OBDView: View {
    @Environment(OdoLogStore.self) private var store
    @Environment(AppSettings.self) private var settings
    @State private var obd = OBDSession.shared
    @State private var vehicleID: UUID?
    @State private var showPicker = false
    @State private var showCodes = false
    @State private var logFuelVehicle: Vehicle?
    @State private var finishedDrive: DriveBox?
    @State private var auto = AutoDrive.shared
    @Environment(HUDLink.self) private var hud
    @State private var showNavigation = false

    private var vehicle: Vehicle? {
        // Defaults to the car: OBD adapters are for cars, not bikes.
        store.vehicles.first { $0.id == (obd.vehicleId ?? vehicleID) }
            ?? store.vehicles.first { $0.icon == .car } ?? store.vehicles.first
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                DashboardDisplayCard { showNavigation = true }
                if obd.status.isConnected { liveContent }
                else if usingDisplay { DisplayCarDataView { showPicker = true } }
                else { connectContent }
            }
            .padding(16)
        }
        .background { DashBackdrop() }
        .navigationTitle(obd.status.isConnected ? (obd.adapterName ?? "OBD") : "OBD")
        .toolbar {
            if obd.status.isConnected {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Disconnect", systemImage: "xmark") { obd.disconnect() }
                }
            }
        }
        .onAppear { obd.store = store }
        .fullScreenCover(isPresented: $showNavigation) { NavigateView() }
        .sheet(isPresented: $showPicker) { AdapterPickerView(vehicle: vehicle) }
        .sheet(isPresented: $showCodes) { NavigationStack { DTCView() } }
        .sheet(item: $logFuelVehicle) { v in NavigationStack { LogFuelSheet(vehicle: v) } }
        .sheet(item: $finishedDrive) { box in NavigationStack { SaveDriveView(drive: box.drive, vehicleID: box.vehicleID) } }
    }

    // MARK: Not connected

    private var isBusy: Bool {
        switch obd.status { case .connecting, .initializing: true; default: false }
    }

    /// The dashboard display relays car data from its own adapter; show that while OdoLog's
    /// own BLE adapter isn't connected.
    private var usingDisplay: Bool {
        hud.state == .connected && !obd.status.isConnected && !isBusy
    }

    @ViewBuilder private var connectContent: some View {
        DashCard {
            VStack(alignment: .leading, spacing: 14) {
                Image(systemName: "dot.radiowaves.left.and.right")
                    .font(.system(size: 32, weight: .light))
                    .foregroundStyle(settings.accentColor)
                Text("Plug in your OBD-II adapter").font(.title3.weight(.bold))
                Text("Turn the ignition on, then connect your Bluetooth LE ELM327 adapter for live gauges, fault codes, odometer readings and drive recording.")
                    .font(.subheadline).foregroundStyle(.secondary)
                switch obd.status {
                case .failed(let msg):
                    Label(msg, systemImage: "exclamationmark.triangle.fill").font(.footnote).foregroundStyle(.red)
                case .connecting(let name):
                    Label("Connecting to \(name)…", systemImage: "antenna.radiowaves.left.and.right").font(.footnote).foregroundStyle(.secondary)
                case .initializing:
                    Label("Talking to your car…", systemImage: "car.side").font(.footnote).foregroundStyle(.secondary)
                default: EmptyView()
                }
                if store.vehicles.count > 1 {
                    Picker("Vehicle", selection: Binding(get: { vehicle?.id }, set: { vehicleID = $0 })) {
                        ForEach(store.vehicles) { Text($0.displayName).tag(Optional($0.id)) }
                    }
                    .pickerStyle(.menu)
                }
                OdoPrimaryButton(title: isBusy ? "Connecting…" : "Find adapter", systemImage: "magnifyingglass") {
                    showPicker = true
                }
                .disabled(isBusy)
                Button {
                    Task { await obd.connectDemo(vehicle: vehicle) }
                } label: {
                    Text("Try demo mode")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(Color.primary.opacity(0.06), in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(isBusy)
            }
        }
        autoCard
        DashCard {
            VStack(alignment: .leading, spacing: 8) {
                Text("Works with").font(.headline)
                ForEach(["Vgate iCar Pro BLE 4.0", "Veepeak OBDCheck BLE", "OBDLink CX", "Any ELM327 sold as \u{201C}BLE\u{201D} or \u{201C}iOS\u{201D}"], id: \.self) {
                    Label($0, systemImage: "checkmark.circle.fill").font(.footnote).foregroundStyle(.secondary)
                }
                Text("Classic Bluetooth ELM327 adapters can't be used by iPhone apps.")
                    .font(.caption).foregroundStyle(.tertiary)
            }
        }
    }

    // MARK: Live

    @ViewBuilder private var liveContent: some View {
        DashCard {
            VStack(alignment: .leading, spacing: 12) {
                if let vin = obd.vin {
                    Text("VIN \(vin)").font(.caption.monospaced()).foregroundStyle(.secondary)
                }
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text((obd.values[.speed] ?? 0).formatted(.number.precision(.fractionLength(0))))
                        .font(.system(size: 88, weight: .thin, design: .rounded).monospacedDigit())
                        .contentTransition(.numericText())
                    Text("km/h").font(.title3).foregroundStyle(.secondary)
                    Spacer()
                    VStack(alignment: .trailing) {
                        Text((obd.values[.rpm] ?? 0).formatted(.number.precision(.fractionLength(0))))
                            .font(.title3.weight(.semibold).monospacedDigit())
                            .contentTransition(.numericText())
                        Text("rpm").font(.caption).foregroundStyle(.secondary)
                    }
                }
                .animation(.snappy, value: obd.values[.speed])
                ProgressView(value: min((obd.values[.rpm] ?? 0) / 7000, 1))
                    .tint(settings.accentColor)
            }
        }

        HStack(spacing: 12) {
            StatTile(title: "Odometer",
                     value: obd.currentOdometer.map { Format.km($0.value) } ?? "—",
                     caption: obd.currentOdometer?.isEstimate == true ? "Estimated" : nil,
                     tint: settings.accentColor)
            StatTile(title: "Fuel level",
                     value: obd.values[.fuelLevel].map { "\(Int($0.rounded()))%" } ?? "—",
                     tint: settings.accentTertiary)
        }

        driveSection
        autoCard

        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
            GaugeCard(pid: .coolantTemp, value: obd.values[.coolantTemp])
            GaugeCard(pid: .moduleVoltage, value: obd.values[.moduleVoltage], decimals: 1)
            GaugeCard(pid: .engineLoad, value: obd.values[.engineLoad])
            GaugeCard(pid: .throttle, value: obd.values[.throttle])
            if obd.values[.oilTemp] != nil { GaugeCard(pid: .oilTemp, value: obd.values[.oilTemp]) }
            if obd.values[.intakeTemp] != nil { GaugeCard(pid: .intakeTemp, value: obd.values[.intakeTemp]) }
        }

        Button { showCodes = true } label: {
            DashCard {
                HStack(spacing: 12) {
                    Image(systemName: obd.codes.isEmpty ? "checkmark.shield.fill" : "engine.combustion.badge.exclamationmark.fill")
                        .font(.title2)
                        .foregroundStyle(obd.codes.isEmpty ? .green : .red)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(obd.codes.isEmpty ? "No fault codes" : "\(obd.codes.count) fault code\(obd.codes.count == 1 ? "" : "s")")
                            .font(.headline)
                        Text(obd.isScanningCodes ? "Scanning…" : obd.lastCodeScan.map { "Checked \($0.formatted(.relative(presentation: .named)))" } ?? "Tap to scan")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                }
            }
        }
        .buttonStyle(.plain)

        if let v = vehicle, v.fuelType.isFuelable {
            OdoPrimaryButton(title: "Log fuel for \(v.displayName)", systemImage: "fuelpump.fill") {
                logFuelVehicle = v
            }
        }
    }

    private var autoCard: some View {
        DashCard {
            VStack(alignment: .leading, spacing: 8) {
                Toggle(isOn: $auto.enabled) {
                    Label("Auto-connect and record", systemImage: "car.badge.gearshape")
                        .font(.headline)
                }
                .tint(settings.accentColor)
                .disabled(!obd.canReconnect && !auto.enabled)
                Text(obd.canReconnect
                     ? "Connects when your adapter powers on with the ignition, even with OdoLog closed. Drives start recording above \(Int(AutoDrive.startSpeedKmh)) km/h and are saved as trips after 3 minutes stopped or when you switch off."
                     : "Connect your adapter once, then turn this on.")
                    .font(.caption).foregroundStyle(.secondary)
                if let saved = auto.lastSaved {
                    Label(saved, systemImage: "checkmark.circle.fill")
                        .font(.caption).foregroundStyle(settings.accentColor)
                }
            }
        }
    }

    @ViewBuilder private var driveSection: some View {
        if let d = obd.drive {
            DashCard {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Circle().fill(.red).frame(width: 8, height: 8)
                        Text("Recording drive").font(.headline)
                        Spacer()
                        TimelineView(.periodic(from: .now, by: 1)) { _ in
                            Text(Duration.seconds(d.duration).formatted(.time(pattern: .minuteSecond)))
                                .font(.subheadline.monospacedDigit())
                        }
                    }
                    HStack(spacing: 12) {
                        StatTile(title: "Distance", value: Format.km(d.distanceKm), tint: settings.accentColor)
                        StatTile(title: "Avg speed", value: "\(Int(d.averageSpeed.rounded())) km/h", tint: settings.accentTertiary)
                    }
                    Button {
                        if let done = obd.finishDrive(), let id = obd.vehicleId ?? vehicle?.id {
                            finishedDrive = DriveBox(drive: done, vehicleID: id)
                        }
                    } label: {
                        Label("Finish drive", systemImage: "stop.fill")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .foregroundStyle(.white)
                            .background(.red, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        } else {
            SlideToAct(title: "Slide to record a drive", tint: settings.accentColor) { obd.startDrive() }
        }
    }
}

struct DriveBox: Identifiable {
    let id = UUID()
    let drive: RecordedDrive
    let vehicleID: UUID
}

// MARK: - Adapter picker

struct AdapterPickerView: View {
    let vehicle: Vehicle?
    @State private var obd = OBDSession.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List { Group {
                Section {
                    switch obd.ble.state {
                    case .poweredOff: Label("Bluetooth is off. Turn it on in Control Center.", systemImage: "bolt.horizontal.circle")
                    case .unauthorized: Label("Allow Bluetooth for OdoLog in Settings.", systemImage: "lock")
                    default: EmptyView()
                    }
                    if obd.ble.adapters.isEmpty {
                        HStack(spacing: 12) {
                            ProgressView()
                            Text("Searching for adapters…").foregroundStyle(.secondary)
                        }
                    }
                    ForEach(obd.ble.adapters) { a in
                        Button {
                            dismiss()
                            Task { await obd.connect(a, vehicle: vehicle) }
                        } label: {
                            HStack {
                                Image(systemName: a.looksLikeOBD ? "car.badge.gearshape.fill" : "antenna.radiowaves.left.and.right")
                                    .frame(width: 28)
                                VStack(alignment: .leading) {
                                    Text(a.name).foregroundStyle(.primary)
                                    if a.id == obd.ble.lastAdapterId {
                                        Text("Last used").font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                                SignalBars(rssi: a.rssi)
                            }
                        }
                    }
                } footer: {
                    Text("Adapters usually show up as OBDII, IOS-Vlink, VEEPEAK or OBDLink.")
                }
            }.odoRowBackground() }.odoListBackground()
            .navigationTitle("Nearby adapters")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
        .onAppear { obd.ble.startScan() }
        .onDisappear { obd.ble.stopScan() }
    }
}

// MARK: - Fault codes

struct DTCView: View {
    @State private var obd = OBDSession.shared
    @Environment(\.dismiss) private var dismiss
    @State private var confirmClear = false
    @State private var error: String?

    var body: some View {
        List { Group {
            if obd.codes.isEmpty {
                Section {
                    ContentUnavailableView("All clear", systemImage: "checkmark.shield.fill",
                                           description: Text("The engine computer has no stored or pending fault codes."))
                }
            } else {
                Section {
                    ForEach(obd.codes) { c in
                        HStack(alignment: .top, spacing: 12) {
                            Text(c.code)
                                .font(.headline.monospaced())
                                .foregroundStyle(.white)
                                .padding(.horizontal, 8).padding(.vertical, 4)
                                .background(color(c), in: .rect(cornerRadius: 8))
                            VStack(alignment: .leading, spacing: 4) {
                                Text(c.description).font(.subheadline)
                                Text(c.pending ? "Pending — not yet confirmed" : "Stored").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                } footer: {
                    Text("Clearing codes turns off the check-engine light but doesn't fix the cause. It also resets emissions readiness monitors.")
                }
            }
        }.odoRowBackground() }.odoListBackground()
        .navigationTitle("Fault codes")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await obd.scanCodes() }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
            ToolbarItem(placement: .primaryAction) {
                if obd.isScanningCodes { ProgressView() } else {
                    Menu {
                        Button("Scan again", systemImage: "arrow.clockwise") { Task { await obd.scanCodes() } }
                        Button("Clear codes", systemImage: "trash", role: .destructive) { confirmClear = true }
                            .disabled(obd.codes.isEmpty)
                    } label: { Image(systemName: "ellipsis.circle") }
                }
            }
        }
        .confirmationDialog("Clear all fault codes?", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("Clear codes", role: .destructive) {
                Task {
                    do { try await obd.clearCodes() } catch { self.error = error.localizedDescription }
                }
            }
        } message: { Text("Do this with the engine off and ignition on. Codes come back if the fault is still there.") }
        .alert("Couldn't clear codes", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(error ?? "") }
    }

    private func color(_ c: DiagnosticCode) -> Color {
        switch c.severity { case .high: .red; case .medium: .orange; case .low: .green }
    }
}

// MARK: - Save recorded drive

struct SaveDriveView: View {
    let drive: RecordedDrive
    let vehicleID: UUID
    @Environment(OdoLogStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var purpose = "Commute"
    @State private var tollsText = ""
    @State private var error: String?
    private let purposes = ["Commute", "Work", "Personal", "Road trip", "Errand"]

    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text(Format.km(drive.distanceKm))
                        .font(.system(size: 52, weight: .thin, design: .rounded))
                    Text("\(Duration.seconds(drive.duration).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))) · avg \(Int(drive.averageSpeed.rounded())) km/h · max \(Int(drive.maxSpeed.rounded())) km/h")
                        .font(.subheadline).foregroundStyle(.secondary)
                    if let kmpl = drive.kmPerLitre {
                        Text("≈ \(Format.litres(drive.fuelLitres)) used · \(Format.kmpl(kmpl))").font(.subheadline)
                    }
                }
            }
            Section {
                Picker("Purpose", selection: $purpose) { ForEach(purposes, id: \.self) { Text($0) } }
                TextField("Tolls & parking (₹)", text: $tollsText).keyboardType(.decimalPad)
                if let start = drive.startOdo {
                    LabeledContent("Odometer", value: "\(Format.km(start)) → \(Format.km(start + drive.distanceKm))")
                }
            } footer: {
                if let error { Text(error).foregroundStyle(.red) }
                else if drive.startOdo == nil { Text("Log an odometer reading for this vehicle to fill in start and end readings.") }
            }
        }
        .navigationTitle("Save drive")
        .keyboardDoneButton()
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Discard") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") { Task { await save() } }
                    .fontWeight(.semibold)
                    .disabled(drive.distanceKm < 0.05)
            }
        }
    }

    private func save() async {
        var notes = "Recorded via OBD · avg \(Int(drive.averageSpeed.rounded())) km/h · max \(Int(drive.maxSpeed.rounded())) km/h"
        if drive.hasFuelData { notes += " · ≈\(Format.litres(drive.fuelLitres))" }
        let start = drive.startOdo.map { ($0 * 10).rounded() / 10 }
        do {
            try await store.addTrip(
                vehicleId: vehicleID,
                date: drive.startedAt,
                purpose: purpose,
                notes: notes,
                startOdo: start,
                endOdo: start.map { (($0 + drive.distanceKm) * 10).rounded() / 10 },
                tolls: Double(tollsText.replacingOccurrences(of: ",", with: ""))
            )
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}
