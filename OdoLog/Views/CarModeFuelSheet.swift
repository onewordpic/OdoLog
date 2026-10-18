import SwiftUI

struct CarModeFuelSheet: View {
    let vehicle: Vehicle
    @Environment(OdoLogStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var litres = ""
    @State private var amount = ""
    @State private var odometer: String
    @State private var fullTank = false
    @State private var isSaving = false
    @State private var errorMessage: String?

    init(vehicle: Vehicle, lastOdometer: Double?) {
        self.vehicle = vehicle
        _odometer = State(initialValue: lastOdometer.map {
            $0.formatted(.number.grouping(.never).precision(.fractionLength(0...3)))
        } ?? "")
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Log fuel").font(.largeTitle.bold())
                Text(vehicle.displayName).font(.title2)
                field("Litres", text: $litres)
                field("Amount (₹)", text: $amount)
                field("Odometer (km)", text: $odometer)
                Text("Update the prefilled odometer to the current reading.").font(.headline)
                Button { fullTank.toggle() } label: {
                    Label(fullTank ? "Full tank: On" : "Full tank: Off",
                          systemImage: fullTank ? "checkmark.square.fill" : "square")
                }
                .buttonStyle(CarModeButtonStyle())
                if let errorMessage { Text(errorMessage).font(.headline).foregroundStyle(.yellow) }
                Button(isSaving ? "Saving…" : "Save fuel") {
                    Task { await save() }
                }
                .buttonStyle(CarModeButtonStyle())
                Button("Cancel") { dismiss() }
                    .buttonStyle(CarModeButtonStyle())
            }
            .padding(20)
            .disabled(isSaving)
        }
        .background(.black)
        .foregroundStyle(.white)
        .tint(.white)
        .preferredColorScheme(.dark)
        .interactiveDismissDisabled(isSaving)
    }

    private func field(_ title: LocalizedStringKey, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.headline)
            TextField(title, text: text)
                .font(.title)
                .keyboardType(.decimalPad)
                .padding(.horizontal, 16)
                .frame(minHeight: 64)
                .background(.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 12))
                .accessibilityLabel(title)
        }
    }

    private func save() async {
        guard !isSaving else { return }
        isSaving = true
        defer { isSaving = false }
        do {
            let input = try CarFuelInput(litres: litres, amount: amount, odometer: odometer)
            try await store.addRefuel(
                vehicleId: vehicle.id, date: .now, amount: input.amount,
                rate: input.rate, litres: input.litres, odoKm: input.odometer,
                fullTank: fullTank, notes: nil, fuelSubtype: nil, fuelBrand: nil, tankState: nil
            )
            dismiss()
        } catch { errorMessage = error.localizedDescription }
    }
}
