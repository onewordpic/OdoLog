import SwiftUI

/// Settings for the OdoLog Display (ESP32 dashboard with two OLEDs).
struct DashboardDisplaySection: View {
    @Environment(HUDLink.self) private var hud
    @State private var confirmForget = false

    var body: some View {
        @Bindable var hud = hud
        Section {
            LabeledContent("Status") { DisplayStatusPill() }
            LabeledContent("Device", value: hud.deviceName ?? (hud.hasPairedDevice ? "OdoLog Display" : "Not paired yet"))
            Picker("Distance units", selection: $hud.units) {
                ForEach(HUDUnits.allCases) { Text($0.label).tag($0) }
            }
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Brightness")
                    Spacer()
                    Text("\(Int((hud.brightness / 255 * 100).rounded()))%")
                        .font(.subheadline.monospacedDigit()).foregroundStyle(Theme.secondaryText)
                }
                Slider(value: $hud.brightness, in: 1...255) {
                    Text("Brightness")
                } minimumValueLabel: {
                    Image(systemName: "sun.min").foregroundStyle(Theme.secondaryText)
                } maximumValueLabel: {
                    Image(systemName: "sun.max.fill").foregroundStyle(Theme.secondaryText)
                }
            }
            .padding(.vertical, 2)
            Button("Show demo on display") { hud.sendDemo() }
                .disabled(hud.state != .connected)
            if hud.hasPairedDevice {
                Button("Forget this display", role: .destructive) { confirmForget = true }
            }
        } header: {
            Text("Dashboard display")
        } footer: {
            Text("Once paired, OdoLog reconnects to the display by itself when the car powers it up, even in the background. Units and brightness are sent each time it connects. The display reads your OBD adapter and sends car data to the Drive tab.")
        }
        .confirmationDialog("Forget this display?", isPresented: $confirmForget, titleVisibility: .visible) {
            Button("Forget display", role: .destructive) { hud.forget() }
        } message: {
            Text("OdoLog will look for a display again and pair with the first one it finds.")
        }
    }
}
