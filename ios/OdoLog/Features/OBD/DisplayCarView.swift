import SwiftUI

/// Everything for the OdoLog Display, in one card on the OBD panel: link status, Navigate,
/// and the display's own settings (units, brightness, demo, forget).
struct DashboardDisplayCard: View {
    @Environment(NavigationEngine.self) private var nav
    @Environment(HUDLink.self) private var hud
    let openNavigation: () -> Void
    @State private var showSettings = false
    @State private var confirmForget = false

    var body: some View {
        @Bindable var hud = hud
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Dashboard display").font(.subheadline.weight(.semibold))
                Spacer()
                DisplayStatusPill()
            }

            Button(action: openNavigation) {
                HStack(spacing: 14) {
                    Image(systemName: nav.isNavigating ? (nav.snapshot?.maneuver.symbolName ?? "location.north.fill")
                                                       : "arrow.triangle.turn.up.right.diamond.fill")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(.black)
                        .frame(width: 48, height: 48)
                        .background(Theme.lime, in: .circle)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(navTitle).font(.headline).foregroundStyle(.white).lineLimit(1)
                        Text(navSubtitle).font(.caption).foregroundStyle(Theme.secondaryText).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").foregroundStyle(Theme.tertiaryText)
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
                        Image(systemName: "sun.min").foregroundStyle(Theme.secondaryText)
                        Slider(value: $hud.brightness, in: 1...255).tint(Theme.lime)
                        Image(systemName: "sun.max.fill").foregroundStyle(Theme.secondaryText)
                    }
                    .accessibilityLabel("Display brightness")
                    HStack(spacing: 10) {
                        Button("Show demo") { hud.sendDemo() }
                            .disabled(hud.state != .connected)
                        Spacer()
                        if hud.hasPairedDevice {
                            Button("Forget display", role: .destructive) { confirmForget = true }
                                .foregroundStyle(Theme.coral)
                        }
                    }
                    .font(.subheadline.weight(.medium))
                    if !hud.diagnostics.isEmpty {
                        Text(hud.diagnostics).font(.caption).foregroundStyle(Theme.tertiaryText)
                    }
                }
                .padding(.top, 10)
            } label: {
                Text(hud.deviceName ?? (hud.hasPairedDevice ? "OdoLog Display" : "Display settings"))
                    .font(.subheadline).foregroundStyle(Theme.secondaryText)
            }
            .tint(Theme.secondaryText)
        }
        .card()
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

/// Live car data relayed by the OdoLog Display, which reads the classic-Bluetooth ELM327 itself.
/// Shown when the display is connected and OdoLog's own BLE OBD session isn't.
struct DisplayCarDataView: View {
    @Environment(HUDLink.self) private var hud
    let useAdapter: () -> Void

    private var car: HUDCarData { hud.car }
    private func d(_ v: Int?) -> Double? { v.map(Double.init) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if car.obd != .connected {
                Label(car.obd.label, systemImage: car.obd == .noEcu ? "key.slash" : "dot.radiowaves.left.and.right")
                    .font(.footnote)
                    .foregroundStyle(car.obd == .noEcu ? Theme.amber : Theme.secondaryText)
            }

            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(Fmt.num(d(car.speed), decimals: 0)).font(.hero(96)).contentTransition(.numericText())
                Text("km/h").font(.title3).foregroundStyle(Theme.secondaryText)
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text(Fmt.num(d(car.rpm), decimals: 0)).font(.metric(20)).contentTransition(.numericText())
                    Text("rpm").font(.caption).foregroundStyle(Theme.secondaryText)
                }
            }
            .animation(.snappy, value: car.speed)

            ProgressView(value: min(Double(car.rpm ?? 0) / 7000, 1))
                .tint(Theme.lime)
                .scaleEffect(y: 1.6)

            HStack(spacing: 10) {
                StatTile(caption: "Fuel level", value: Fmt.num(d(car.fuel), decimals: 0), unit: "%")
                StatTile(caption: "Battery", value: Fmt.num(car.voltage), unit: "V",
                         tint: (car.voltage ?? 13) < 12 ? Theme.coral : .white)
                StatTile(caption: "Outside", value: Fmt.num(d(car.ambient), decimals: 0), unit: "°C")
            }

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                GaugeCard(pid: .coolantTemp, value: d(car.coolant))
                GaugeCard(pid: .engineLoad, value: d(car.load))
                GaugeCard(pid: .intakeTemp, value: d(car.intake))
                GaugeCard(pid: .rpm, value: d(car.rpm))
            }

            HStack {
                Text(car.updated.map { "Updated \($0.formatted(date: .omitted, time: .standard))" } ?? "Waiting for car data…")
                    .font(.caption).foregroundStyle(Theme.tertiaryText)
                Spacer()
                Button("Use a BLE adapter instead", action: useAdapter)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Theme.lime)
            }
        }
    }
}
