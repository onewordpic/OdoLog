import MapKit
import SwiftUI

/// Everything for the OdoLog Display (ESP32 dashboard display), in one card on the OBD panel:
/// link status, Navigate, and the display's own settings (units, brightness, demo, forget).
struct DashboardDisplayCard: View {
    @Environment(NavigationEngine.self) private var nav
    @Environment(HUDLink.self) private var hud
    @Environment(AppSettings.self) private var settings
    let openNavigation: () -> Void
    @State private var showSettings = false
    @State private var confirmForget = false

    var body: some View {
        @Bindable var hud = hud
        DashCard {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("Dashboard display").font(.headline)
                    Spacer()
                    DisplayStatusPill()
                }

                Button(action: openNavigation) {
                    HStack(spacing: 14) {
                        Image(systemName: nav.isNavigating ? (nav.snapshot?.maneuver.symbolName ?? "location.north.fill")
                                                           : "arrow.triangle.turn.up.right.diamond.fill")
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundStyle(settings.onAccent)
                            .frame(width: 48, height: 48)
                            .background(settings.accentColor, in: .circle)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(navTitle).font(.headline).foregroundStyle(.primary).lineLimit(1)
                            Text(navSubtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)

                DisclosureGroup(isExpanded: $showSettings) {
                    VStack(alignment: .leading, spacing: 14) {
                        Picker("Distance units", selection: $hud.units) {
                            ForEach(HUDUnits.allCases) { Text($0.label).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        HStack(spacing: 10) {
                            Image(systemName: "sun.min").foregroundStyle(.secondary)
                            Slider(value: $hud.brightness, in: 1...255).tint(settings.accentColor)
                            Image(systemName: "sun.max.fill").foregroundStyle(.secondary)
                        }
                        .accessibilityLabel("Display brightness")
                        Toggle(isOn: $hud.rotated) {
                            Label("Rotate 180°", systemImage: "rotate.right")
                                .font(.subheadline)
                        }
                        .tint(settings.accentColor)
                        HStack(spacing: 10) {
                            Button("Show demo") { hud.sendDemo() }
                                .tint(settings.accentColor)
                                .disabled(hud.state != .connected)
                            Spacer()
                            if hud.hasPairedDevice {
                                Button("Forget display", role: .destructive) { confirmForget = true }
                                    .foregroundStyle(.red)
                            }
                        }
                        .font(.subheadline.weight(.medium))
                        if !hud.diagnostics.isEmpty {
                            Text(hud.diagnostics).font(.caption).foregroundStyle(.tertiary)
                        }
                    }
                    .padding(.top, 10)
                } label: {
                    Text(hud.deviceName ?? (hud.hasPairedDevice ? "OdoLog Display" : "Display settings"))
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                .tint(.secondary)
            }
        }
        .onAppear { if hud.state != .connected { hud.connect() } }
        .confirmationDialog("Forget this display?", isPresented: $confirmForget, titleVisibility: .visible) {
            Button("Forget display", role: .destructive) { hud.forget() }
        } message: {
            Text("OdoLog will look for a display again and pair with the first one it finds.")
        }
    }

    private var navTitle: String {
        guard nav.isNavigating else { return "Navigate" }
        return "To \(nav.destination?.name ?? "destination")"
    }

    private var navSubtitle: String {
        if nav.isNavigating, let s = nav.snapshot {
            return "\(HUDFormat.duration(s.remainingTime)) · \(HUDFormat.distance(s.remainingDistance, hud.units)) · arrive \(HUDFormat.arrival(s.remainingTime))"
        }
        return "Turn-by-turn on your dashboard display"
    }
}

/// Live car data relayed by the OdoLog Display, which reads its own classic-Bluetooth ELM327.
/// Shown when the display is connected and OdoLog's own BLE OBD session isn't.
struct DisplayCarDataView: View {
    @Environment(HUDLink.self) private var hud
    @Environment(AppSettings.self) private var settings
    let useAdapter: () -> Void

    private var car: HUDCarData { hud.car }
    private func d(_ v: Int?) -> Double? { v.map(Double.init) }
    private func text(_ v: Int?, _ unit: String) -> String { v.map { "\($0)\(unit)" } ?? "—" }

    var body: some View {
        DashCard {
            VStack(alignment: .leading, spacing: 12) {
                if car.obd != .connected {
                    Label(car.obd.label, systemImage: car.obd == .noEcu ? "key.slash" : "dot.radiowaves.left.and.right")
                        .font(.footnote)
                        .foregroundStyle(car.obd == .noEcu ? .orange : .secondary)
                }
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("\(car.speed ?? 0)")
                        .font(.system(size: 88, weight: .thin, design: .rounded).monospacedDigit())
                        .contentTransition(.numericText())
                    Text("km/h").font(.title3).foregroundStyle(.secondary)
                    Spacer()
                    VStack(alignment: .trailing) {
                        Text("\(car.rpm ?? 0)")
                            .font(.title3.weight(.semibold).monospacedDigit())
                            .contentTransition(.numericText())
                        Text("rpm").font(.caption).foregroundStyle(.secondary)
                    }
                }
                .animation(.snappy, value: car.speed)
                ProgressView(value: min(Double(car.rpm ?? 0) / 7000, 1))
                    .tint(settings.accentColor)
            }
        }

        HStack(spacing: 12) {
            StatTile(title: "Fuel level", value: text(car.fuel, "%"), tint: settings.accentColor)
            StatTile(title: "Outside", value: text(car.ambient, "°C"), tint: settings.accentTertiary)
        }

        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
            GaugeCard(pid: .coolantTemp, value: d(car.coolant))
            GaugeCard(pid: .moduleVoltage, value: car.voltage, decimals: 1)
            GaugeCard(pid: .engineLoad, value: d(car.load))
            GaugeCard(pid: .intakeTemp, value: d(car.intake))
        }

        HStack {
            Text(car.updated.map { "From your dashboard display · \($0.formatted(date: .omitted, time: .standard))" } ?? "Waiting for car data from the display…")
                .font(.caption).foregroundStyle(.tertiary)
            Spacer()
            Button("Use a BLE adapter", action: useAdapter)
                .font(.caption.weight(.medium))
                .foregroundStyle(settings.accentColor)
        }
    }
}
