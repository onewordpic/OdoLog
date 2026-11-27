import SwiftUI

/// "Check fuel now": between fills, enter the odometer and where the gauge sits. The fuel bar
/// restarts from that reading, and each one gives the gauge-based km/L more to learn from.
/// Always optional.
struct FuelCheckSheet: View {
    @Environment(OdoLogStore.self) private var store
    @Environment(AppSettings.self) private var settings
    @Environment(\.dismiss) private var dismiss
    let vehicle: Vehicle

    @State private var odoText = ""
    @State private var level: Double?
    @State private var capacityText = ""
    @State private var errorText: String?
    @State private var levels = FuelLevelStore.shared
    @State private var preferences = DashboardPreferences.shared

    var body: some View {
        Form {
            Section {
                HStack(spacing: 12) {
                    VehicleAvatar(vehicle: vehicle, size: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(vehicle.displayName).font(.headline)
                        if let expected = expectedFraction {
                            Text("OdoLog thinks the tank is about \(percent(expected)) full")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                LabeledContent("Odometer now") {
                    HStack(spacing: 4) {
                        TextField("km", text: $odoText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                        Text("km").foregroundStyle(.secondary)
                    }
                }
                DashPhotoButton(vehicle: vehicle) { reading in
                    if let odo = reading.odometer { odoText = String(Int(odo.rounded())) }
                    if let l = reading.fuelLevel { level = l }
                }
            }

            Section {
                FuelLevelPicker(vehicle: vehicle, level: $level)
            } header: {
                Text("Where's the gauge?")
            } footer: {
                if let level, let expected = expectedFraction {
                    let diff = level - expected
                    Text(abs(diff) < 0.05
                         ? "That matches the estimate. Saving it still helps OdoLog learn."
                         : "That's \(percent(abs(diff))) \(diff > 0 ? "more" : "less") than estimated. The fuel bar will follow your gauge from here.")
                }
            }

            if capacity == nil {
                Section {
                    TextField("Tank size (litres)", text: $capacityText)
                        .keyboardType(.decimalPad)
                } footer: {
                    Text("Needed to turn the gauge into litres. You only enter this once.")
                }
            }

            if let errorText {
                Section { Text(errorText).foregroundStyle(.red) }
            }

            let recent = Array(levels.checks(for: vehicle.id).suffix(5).reversed())
            if !recent.isEmpty {
                Section {
                    ForEach(recent) { check in
                        HStack {
                            Text(check.takenAt.formatted(date: .abbreviated, time: .shortened))
                            Spacer()
                            Text("\(Format.km(check.odoKm)) · \(percent(check.level))")
                                .foregroundStyle(.secondary)
                        }
                        .font(.subheadline)
                    }
                    .onDelete { offsets in
                        for i in offsets { levels.removeCheck(recent[i].id) }
                        store.recomputeMileageAndReserveState()
                    }
                } header: {
                    Text("Recent checks")
                } footer: {
                    Text("Each check is a fixed point for the km/L maths, so the estimate gets steadier the more you check. Swipe to delete a wrong one.")
                }
            }
        }
        .navigationTitle("Check fuel")
        .navigationBarTitleDisplayMode(.inline)
        .keyboardDoneButton()
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") { save() }.disabled(level == nil || odoText.isEmpty)
            }
        }
        .onAppear(perform: prefill)
    }

    private var capacity: Double? { preferences.tankCapacityLitres(for: vehicle) }

    /// Where OdoLog expects the gauge to be at the odometer you've entered.
    private var expectedFraction: Double? {
        guard let range = store.range(for: vehicle), range.fullRangeKm > 0 else { return nil }
        let known = max(store.lastOdo(for: vehicle.id) ?? 0, levels.checks(for: vehicle.id).last?.odoKm ?? 0)
        let typed = Double(odoText.replacingOccurrences(of: ",", with: "")) ?? known
        let kmLeft = range.kmLeft - max(0, typed - known)
        return min(max(kmLeft / range.fullRangeKm, 0), 1)
    }

    private func percent(_ f: Double) -> String { "\(Int((f * 100).rounded()))%" }

    private func prefill() {
        let obd = OBDSession.shared
        if obd.status.isConnected, obd.vehicleId == vehicle.id, let live = obd.currentOdometer {
            odoText = String(Int(live.value.rounded()))
        } else {
            let lastCheck = levels.checks(for: vehicle.id).last?.odoKm ?? 0
            let last = max(store.lastOdo(for: vehicle.id) ?? 0, lastCheck)
            if last > 0 { odoText = String(Int(last.rounded())) }
        }
        if obd.vehicleId == vehicle.id, let pct = obd.values[.fuelLevel] { level = pct / 100 }
    }

    private func save() {
        errorText = nil
        guard let odo = Double(odoText.replacingOccurrences(of: ",", with: "")), odo > 0 else {
            errorText = OdoLogError.odoRequired.localizedDescription
            return
        }
        guard let level else { return }
        if let lastFill = store.refuels(for: vehicle.id).compactMap(\.odoKm).max(), odo < lastFill {
            errorText = "That's below your last fill (\(Format.km(lastFill))). Check the odometer."
            return
        }
        if capacity == nil {
            guard let litres = Double(capacityText.replacingOccurrences(of: ",", with: "")), litres > 0, litres < 500 else {
                errorText = "Enter the tank size in litres."
                return
            }
            preferences.setTankCapacityLitres(litres, for: vehicle.id)
        }
        store.addFuelCheck(vehicleId: vehicle.id, odoKm: odo, level: level)
        // A newer odometer can bring km-based service alerts forward.
        let enabled = settings.remindersEnabled
        Task { await ReminderService.reschedule(using: store, enabled: enabled) }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        dismiss()
    }
}
