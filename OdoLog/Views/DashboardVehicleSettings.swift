import SwiftUI

struct DashboardVehicleSettings: View {
    let vehicle: Vehicle
    @State private var preferences = DashboardPreferences.shared
    @State private var capacityText = ""
    @State private var message: String?

    var body: some View {
        DashCard {
            VStack(alignment: .leading, spacing: 12) {
                Text("Dashboard").font(.headline)
                HStack {
                    TextField("Tank capacity (litres)", text: $capacityText)
                        .keyboardType(.decimalPad)
                        .accessibilityLabel("Tank capacity in litres")
                    Button("Save") {
                        let normalized = capacityText.replacingOccurrences(of: Locale.current.decimalSeparator ?? ".", with: ".")
                        guard let value = Double(normalized), value.isFinite, value > 0 else {
                            message = "Enter a positive capacity in litres."
                            return
                        }
                        preferences.setTankCapacityLitres(value, for: vehicle.id)
                        message = "Tank capacity saved on this device."
                    }
                }
                Text("Tank capacity in litres • used for the Dashboard estimate")
                    .font(.caption).foregroundStyle(.secondary)
                if let message { Text(message).font(.caption) }
                Button("Open Dashboard", systemImage: "speedometer") {
                    DashboardRouter.shared.open(vehicleID: vehicle.id)
                }
                .frame(minHeight: 44)
            }
        }
        .onAppear {
            capacityText = preferences.tankCapacityLitres(for: vehicle)
                .map { $0.formatted(.number.grouping(.never)) } ?? ""
        }
    }
}
