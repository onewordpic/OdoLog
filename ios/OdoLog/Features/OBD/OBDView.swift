import SwiftUI

struct OBDView: View {
    @Environment(AppStore.self) private var store
    @Environment(OBDSession.self) private var obd
    @Environment(HUDLink.self) private var hud
    @State private var showPicker = false
    @State private var showNavigation = false
    @State private var showCodes = false
    @State private var sheet: FormSheet?
    @State private var finishedDrive: RecordedDrive?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                NavigateEntryCard { showNavigation = true }
                switch obd.status {
                case .live: liveContent
                default:
                    // The user's classic-Bluetooth adapter is read by the OdoLog Display, which relays it.
                    if usingDisplay {
                        DisplayCarDataView { showPicker = true }
                    } else {
                        connectCard
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .background(Theme.background.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $showPicker) { AdapterPickerView() }
        .fullScreenCover(isPresented: $showNavigation) { NavigateView() }
        .sheet(isPresented: $showCodes) { NavigationStack { DTCView() } .presentationBackground(Theme.background) }
        .sheet(item: $sheet) { FormSheetView(sheet: $0) }
        .sheet(item: Binding(get: { finishedDrive.map(DriveBox.init) }, set: { finishedDrive = $0?.drive })) { box in
            NavigationStack { SaveDriveView(drive: box.drive) }.presentationBackground(Theme.background)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            DisplayStatusPill()
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(statusLine).font(.subheadline).foregroundStyle(Theme.secondaryText)
                    Text(title)
                        .font(.system(size: 30, weight: .medium))
                        .lineLimit(1).minimumScaleFactor(0.7)
                }
                Spacer()
                if obd.status.isConnected {
                    CircleIconButton(systemImage: "xmark", tint: .white) { obd.disconnect() }
                }
            }
        }
        .padding(.top, 12)
    }

    /// Car data comes from the dashboard display when it's connected and no BLE adapter is.
    private var usingDisplay: Bool { hud.state == .connected && !obd.status.isConnected && !isBusy }

    private var title: String {
        if obd.status.isConnected { return obd.adapterName ?? "Connected" }
        if usingDisplay { return hud.deviceName ?? "OdoLog Display" }
        return "Live diagnostics"
    }

    private var statusLine: String {
        switch obd.status {
        case .disconnected where usingDisplay: "Car data via display"
        case .disconnected: "Not connected"
        case .connecting(let n): "Connecting to \(n)…"
        case .initializing: "Talking to your car…"
        case .live: obd.vin.map { "VIN \($0)" } ?? "Connected"
        case .failed: "Connection failed"
        }
    }

    // MARK: Disconnected

    private var connectCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 14) {
                Image(systemName: "dot.radiowaves.left.and.right")
                    .font(.system(size: 34, weight: .light)).foregroundStyle(Theme.lime)
                Text("Plug in your OBD-II adapter").font(.title3.weight(.semibold))
                Text("Turn the ignition on, then connect to your Bluetooth LE ELM327 adapter. You'll get live gauges, fault codes, automatic odometer readings and trip recording.")
                    .font(.subheadline).foregroundStyle(Theme.secondaryText)
                if case .failed(let msg) = obd.status {
                    Label(msg, systemImage: "exclamationmark.triangle.fill").font(.footnote).foregroundStyle(Theme.coral)
                }
                vehiclePicker
                Button {
                    showPicker = true
                } label: {
                    HStack {
                        if isBusy { ProgressView().tint(.black) }
                        Text(isBusy ? "Connecting…" : "Find adapter").fontWeight(.semibold)
                    }
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .background(Theme.lime, in: .capsule)
                    .foregroundStyle(.black)
                }
                .disabled(isBusy)
                Button {
                    Task { await obd.connectDemo(vehicle: store.selectedVehicle) }
                } label: {
                    Text("Try demo mode").frame(maxWidth: .infinity, minHeight: 46).background(Theme.cardRaised, in: .capsule).foregroundStyle(.white)
                }
                .disabled(isBusy)
            }
            .card(padding: 20)

            VStack(alignment: .leading, spacing: 10) {
                Text("Compatible adapters").font(.subheadline.weight(.semibold))
                ForEach(["Vgate iCar Pro BLE 4.0", "Veepeak OBDCheck BLE", "OBDLink CX", "Any ELM327 marked \u{201C}BLE\u{201D} / \u{201C}iOS\u{201D}"], id: \.self) {
                    Label($0, systemImage: "checkmark.circle.fill").font(.footnote).foregroundStyle(Theme.secondaryText)
                }
                Text("Classic Bluetooth (non-BLE) ELM327 adapters can't be used on iPhone.")
                    .font(.caption).foregroundStyle(Theme.tertiaryText).padding(.top, 2)
            }
            .card()
        }
    }

    private var isBusy: Bool {
        switch obd.status { case .connecting, .initializing: true; default: false }
    }

    @ViewBuilder private var vehiclePicker: some View {
        if store.vehicles.count > 1 {
            Picker("Vehicle", selection: Binding(get: { store.selectedVehicleId ?? "" }, set: { store.selectedVehicleId = $0 })) {
                ForEach(store.vehicles) { Text($0.name).tag($0.id) }
            }
            .pickerStyle(.menu)
        }
    }

    // MARK: Live

    @ViewBuilder private var liveContent: some View {
        // Speed hero, like the "74%" in the reference.
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(Fmt.num(obd.values[.speed], decimals: 0)).font(.hero(96)).contentTransition(.numericText())
            Text("km/h").font(.title3).foregroundStyle(Theme.secondaryText)
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(Fmt.num(obd.values[.rpm], decimals: 0)).font(.metric(20)).contentTransition(.numericText())
                Text("rpm").font(.caption).foregroundStyle(Theme.secondaryText)
            }
        }
        .animation(.snappy, value: obd.values[.speed])

        // Rpm bar like the charging progress bar.
        ProgressView(value: min((obd.values[.rpm] ?? 0) / 7000, 1))
            .tint(Theme.lime)
            .scaleEffect(y: 1.6)

        HStack(spacing: 10) {
            StatTile(caption: "Odometer", value: obd.currentOdometer.map { Fmt.num($0.value, decimals: 0) } ?? "—",
                     unit: obd.currentOdometer?.isEstimate == true ? "km est." : "km")
            StatTile(caption: "Fuel level", value: Fmt.num(obd.values[.fuelLevel], decimals: 0), unit: "%")
            StatTile(caption: "Battery", value: Fmt.num(obd.values[.moduleVoltage]), unit: "V")
        }

        driveSection

        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
            GaugeCard(pid: .coolantTemp, value: obd.values[.coolantTemp])
            GaugeCard(pid: .engineLoad, value: obd.values[.engineLoad])
            GaugeCard(pid: .throttle, value: obd.values[.throttle])
            if obd.values[.oilTemp] != nil {
                GaugeCard(pid: .oilTemp, value: obd.values[.oilTemp])
            } else {
                GaugeCard(pid: .intakeTemp, value: obd.values[.intakeTemp])
            }
            if obd.values[.maf] != nil { GaugeCard(pid: .maf, value: obd.values[.maf], decimals: 1) }
            if obd.values[.intakeMAP] != nil { GaugeCard(pid: .intakeMAP, value: obd.values[.intakeMAP]) }
        }

        Button { showCodes = true } label: {
            HStack(spacing: 12) {
                Image(systemName: obd.codes.isEmpty ? "checkmark.shield.fill" : "engine.combustion.badge.exclamationmark.fill")
                    .font(.title2)
                    .foregroundStyle(obd.codes.isEmpty ? Theme.lime : Theme.coral)
                VStack(alignment: .leading, spacing: 2) {
                    Text(obd.codes.isEmpty ? "No fault codes" : "\(obd.codes.count) fault code\(obd.codes.count == 1 ? "" : "s")")
                        .font(.headline)
                    Text(obd.isScanningCodes ? "Scanning…" : obd.lastCodeScan.map { "Checked \($0.formatted(.relative(presentation: .named)))" } ?? "Tap to scan")
                        .font(.caption).foregroundStyle(Theme.secondaryText)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(Theme.tertiaryText)
            }
            .card()
        }
        .buttonStyle(.plain)

        if let v = store.vehicle(obd.vehicleId ?? "") {
            Button {
                obd.snapshotReadings()
                sheet = .refuel(vehicleId: v.id, existing: nil, prefillOdo: obd.currentOdometer?.value)
            } label: {
                Label("Log refuel with this odometer", systemImage: "fuelpump.fill")
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(Theme.card, in: .capsule)
                    .foregroundStyle(.white)
            }
        }
    }

    @ViewBuilder private var driveSection: some View {
        if let d = obd.drive {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Circle().fill(Theme.coral).frame(width: 8, height: 8)
                    Text("Recording drive").font(.subheadline.weight(.semibold))
                    Spacer()
                    TimelineView(.periodic(from: .now, by: 1)) { _ in
                        Text(Duration.seconds(d.duration).formatted(.time(pattern: .minuteSecond))).font(.subheadline.monospacedDigit())
                    }
                }
                HStack(spacing: 10) {
                    StatTile(caption: "Distance", value: Fmt.num(d.distanceKm, decimals: 2), unit: "km")
                    StatTile(caption: "Avg speed", value: Fmt.num(d.averageSpeed, decimals: 0), unit: "km/h")
                    StatTile(caption: "Fuel used", value: d.hasFuelData ? Fmt.num(d.fuelLitres, decimals: 2) : "—", unit: "L")
                }
                HStack(spacing: 10) {
                    Button {
                        finishedDrive = obd.finishDrive()
                    } label: {
                        Label("Finish", systemImage: "stop.fill")
                            .frame(maxWidth: .infinity, minHeight: 52)
                            .background(Theme.coral, in: .capsule)
                            .foregroundStyle(.black)
                            .fontWeight(.semibold)
                    }
                }
            }
            .card()
        } else {
            SlideToAct(title: "Slide to record a drive", symbol: "record.circle") { obd.startDrive() }
        }
    }
}

private struct DriveBox: Identifiable {
    let id = UUID()
    let drive: RecordedDrive
}

// MARK: - Adapter picker

struct AdapterPickerView: View {
    @Environment(OBDSession.self) private var obd
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    switch obd.ble.state {
                    case .poweredOff: Label("Bluetooth is off. Turn it on in Control Center.", systemImage: "bolt.horizontal.circle")
                    case .unauthorized: Label("Allow Bluetooth for OdoLog in Settings.", systemImage: "lock")
                    default: EmptyView()
                    }
                    if obd.ble.adapters.isEmpty {
                        HStack(spacing: 12) {
                            ProgressView()
                            Text("Searching for adapters…").foregroundStyle(Theme.secondaryText)
                        }
                    }
                    ForEach(obd.ble.adapters) { a in
                        Button {
                            dismiss()
                            Task { await obd.connect(a, vehicle: store.selectedVehicle) }
                        } label: {
                            HStack {
                                Image(systemName: a.looksLikeOBD ? "car.badge.gearshape.fill" : "antenna.radiowaves.left.and.right")
                                    .foregroundStyle(a.looksLikeOBD ? Theme.lime : Theme.secondaryText)
                                    .frame(width: 28)
                                VStack(alignment: .leading) {
                                    Text(a.name)
                                    if a.id == obd.ble.lastAdapterId {
                                        Text("Last used").font(.caption).foregroundStyle(Theme.lime)
                                    }
                                }
                                Spacer()
                                SignalBars(rssi: a.rssi)
                            }
                        }
                        .foregroundStyle(.white)
                    }
                } footer: {
                    Text("Adapters usually show up as OBDII, IOS-Vlink, VEEPEAK or OBDLink.")
                }
                .listRowBackground(Theme.card)
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Nearby adapters")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
        .presentationBackground(Theme.background)
        .onAppear { obd.ble.startScan() }
        .onDisappear { obd.ble.stopScan() }
    }
}

struct SignalBars: View {
    let rssi: Int
    var body: some View {
        let level = rssi > -60 ? 3 : rssi > -75 ? 2 : 1
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(1...3, id: \.self) { i in
                RoundedRectangle(cornerRadius: 1).fill(i <= level ? Color.white : Color.white.opacity(0.2))
                    .frame(width: 4, height: CGFloat(4 + i * 4))
            }
        }
    }
}

// MARK: - Fault codes

struct DTCView: View {
    @Environment(OBDSession.self) private var obd
    @Environment(\.dismiss) private var dismiss
    @State private var confirmClear = false
    @State private var error: String?

    var body: some View {
        List {
            if obd.codes.isEmpty {
                Section {
                    VStack(spacing: 10) {
                        Image(systemName: "checkmark.shield.fill").font(.system(size: 44)).foregroundStyle(Theme.lime)
                        Text("All clear").font(.title3.weight(.semibold))
                        Text("The engine computer has no stored or pending fault codes.").font(.subheadline).foregroundStyle(Theme.secondaryText).multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 24)
                }
                .listRowBackground(Theme.card)
            } else {
                Section {
                    ForEach(obd.codes) { c in
                        HStack(alignment: .top, spacing: 12) {
                            Text(c.code)
                                .font(.headline.monospaced())
                                .foregroundStyle(.black)
                                .padding(.horizontal, 8).padding(.vertical, 4)
                                .background(color(c), in: .rect(cornerRadius: 8))
                            VStack(alignment: .leading, spacing: 4) {
                                Text(c.description).font(.subheadline)
                                Text(c.pending ? "Pending — not yet confirmed" : "Stored").font(.caption).foregroundStyle(Theme.secondaryText)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                } footer: {
                    Text("Clearing codes turns off the check-engine light but doesn't fix the cause. It also resets emissions readiness monitors.")
                }
                .listRowBackground(Theme.card)
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("Fault codes")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await obd.scanCodes() }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
            ToolbarItem(placement: .primaryAction) {
                if obd.isScanningCodes { ProgressView() } else {
                    Menu {
                        Button { Task { await obd.scanCodes() } } label: { Label("Scan again", systemImage: "arrow.clockwise") }
                        Button(role: .destructive) { confirmClear = true } label: { Label("Clear codes", systemImage: "trash") }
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
        switch c.severity { case .high: Theme.coral; case .medium: Theme.amber; case .low: Theme.lime }
    }
}

// MARK: - Save recorded drive

struct SaveDriveView: View {
    let drive: RecordedDrive
    @Environment(AppStore.self) private var store
    @Environment(OBDSession.self) private var obd
    @State private var purpose = "Commute"
    @State private var tolls: Double?

    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(Fmt.num(drive.distanceKm, decimals: 1)).font(.hero(64))
                        Text("km").font(.title3).foregroundStyle(Theme.secondaryText)
                    }
                    Text("\(Duration.seconds(drive.duration).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))) · avg \(Fmt.num(drive.averageSpeed, decimals: 0)) km/h · max \(Fmt.num(drive.maxSpeed, decimals: 0)) km/h")
                        .font(.subheadline).foregroundStyle(Theme.secondaryText)
                    if let kmpl = drive.kmPerLitre {
                        Text("≈ \(Fmt.num(drive.fuelLitres, decimals: 2)) L used · \(Fmt.num(kmpl)) km/L").font(.subheadline).foregroundStyle(Theme.lime)
                    }
                }
                .listRowBackground(Color.clear)
            }
            Section {
                Picker("Purpose", selection: $purpose) { ForEach(TripForm.purposes, id: \.self) { Text($0) } }
                NumberRow(label: "Tolls & parking", value: $tolls, unit: "₹", decimals: 0)
                LabeledContent("Odometer", value: "\(Fmt.num(drive.startOdo, decimals: 1)) → \(Fmt.num(drive.startOdo.map { $0 + drive.distanceKm }, decimals: 1)) km")
            } footer: {
                if drive.startOdo == nil { Text("Log an odometer reading for this vehicle first to fill in start and end readings.") }
            }
        }
        .formChrome("Save drive", canSave: obd.vehicleId != nil && drive.distanceKm > 0.05) {
            guard let vid = obd.vehicleId else { return }
            var notes = "Recorded via OBD · \(Fmt.num(drive.distanceKm, decimals: 1)) km · avg \(Fmt.num(drive.averageSpeed, decimals: 0)) km/h · max \(Fmt.num(drive.maxSpeed, decimals: 0)) km/h"
            if drive.hasFuelData { notes += " · ≈\(Fmt.num(drive.fuelLitres, decimals: 2)) L" }
            let start = drive.startOdo.map { ($0 * 10).rounded() / 10 }
            let trip = Trip(vehicleId: vid, startOdoKm: start, endOdoKm: start.map { (($0 + drive.distanceKm) * 10).rounded() / 10 },
                            purpose: purpose, tollsInr: tolls, notes: notes, tripDate: ISODate.day(drive.startedAt))
            try await store.save(trip)
        }
    }
}
