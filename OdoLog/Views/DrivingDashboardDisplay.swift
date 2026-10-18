import SwiftUI

/// Shared components and value inputs keep previews independent of GPS and the store.
struct DrivingDashboardDisplay: View {
    let vehicleName: String
    let speed: Double?
    let gpsStatus: String
    let fuel: DashboardFuelEstimate?
    let calibrationMessage: String
    let tripKm: Double
    let canLogFuel: Bool
    @Binding var theme: DashboardTheme
    @Binding var keepScreenOn: Bool
    let onLogFuel: () -> Void
    let onClose: () -> Void

    private var primary: Color {
        theme == .dark ? .white : Color(red: 0.70, green: 0.67, blue: 0.61)
    }
    private let muted = Color(white: 0.55)

    var body: some View {
        GeometryReader { geometry in
            let landscape = geometry.size.width > geometry.size.height
            ScrollView {
                VStack(spacing: 16) {
                    header(landscape: landscape)
                    if landscape {
                        HStack(spacing: 40) {
                            speedPanel(size: min(140, geometry.size.height * 0.4))
                                .frame(maxWidth: .infinity)
                            VStack(alignment: .leading, spacing: 24) {
                                fuelPanel
                                tripAndLog
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .frame(maxHeight: .infinity)
                    } else {
                        speedPanel(size: min(180, geometry.size.width * 0.47))
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        fuelPanel
                        Spacer(minLength: 24)
                        tripAndLog
                    }
                    if !landscape { screenToggle }
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 12)
                .frame(minHeight: geometry.size.height)
            }
        }
        .foregroundStyle(primary)
        .fontDesign(.rounded)
        .background(.black)
        .tint(primary)
        .buttonStyle(.plain)
        .preferredColorScheme(.dark)
    }

    private func header(landscape: Bool) -> some View {
        HStack {
            Text(vehicleName).font(.subheadline).foregroundStyle(muted)
            Spacer(minLength: 12)
            if landscape { screenToggle.fixedSize(horizontal: true, vertical: false) }
            Menu {
                Picker("Theme", selection: $theme) {
                    ForEach(DashboardTheme.allCases) { choice in Text(choice.title).tag(choice) }
                }
            } label: {
                Text(theme.title).frame(minWidth: 64, minHeight: 64)
            }
            .accessibilityLabel("Dashboard theme")
            .accessibilityValue(theme.title)
            Button(action: onClose) {
                Image(systemName: "xmark").frame(width: 64, height: 64).contentShape(Rectangle())
            }
            .accessibilityLabel("Close Dashboard")
        }
        .font(.headline)
    }

    private func speedPanel(size: CGFloat) -> some View {
        VStack(spacing: 0) {
            Text(speed.map { $0.formatted(.number.precision(.fractionLength(0))) } ?? "—")
                .font(.system(size: size, weight: .ultraLight, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .accessibilityLabel("Speed")
                .accessibilityValue(speed.map { "\($0.formatted()) kilometres per hour" } ?? "Unavailable")
            label("KM/H")
            if speed == nil {
                Text(gpsStatus).font(.caption).foregroundStyle(muted).padding(.top, 8)
            }
        }
    }

    private var fuelPanel: some View {
        VStack(alignment: .leading, spacing: 14) {
            label("FUEL · ESTIMATE")
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Rectangle().fill(muted.opacity(0.2))
                    Rectangle().fill(fuelColor)
                        .frame(width: geometry.size.width * (fuel?.fraction ?? 0))
                }
            }
            .frame(height: 4)
            .accessibilityLabel("Estimated fuel level")
            .accessibilityValue(fuel.map { $0.fraction.formatted(.percent) } ?? "Uncalibrated")
            if let fuel {
                HStack(alignment: .firstTextBaseline) {
                    Text("\(fuel.litres.formatted(.number.precision(.fractionLength(1)))) L")
                        .font(.title.weight(.light))
                    Spacer()
                    VStack(alignment: .trailing, spacing: 4) {
                        Text("\(fuel.rangeKm.formatted(.number.precision(.fractionLength(0)))) km")
                            .font(.title.weight(.light))
                        label("RANGE")
                    }
                }
                .monospacedDigit()
                if fuel.level != .normal {
                    Text(fuel.level == .critical ? "Very low fuel" : "Low fuel")
                        .font(.caption).foregroundStyle(fuelColor)
                }
            } else {
                Text(calibrationMessage).font(.subheadline).foregroundStyle(muted)
            }
        }
    }

    private var fuelColor: Color {
        guard let fuel else { return primary }
        switch fuel.level {
        case .normal: return primary
        case .low: return Color(red: 0.9, green: 0.62, blue: 0.2)
        case .critical: return Color(red: 0.95, green: 0.25, blue: 0.2)
        }
    }

    private var tripAndLog: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                label("TRIP")
                Text("\(tripKm.formatted(.number.precision(.fractionLength(1)))) km")
                    .font(.title2.weight(.light)).monospacedDigit()
            }
            Spacer(minLength: 12)
            Button(action: onLogFuel) {
                Label("Log fuel", systemImage: "fuelpump")
                    .font(.headline)
                    .frame(minWidth: 120, minHeight: 64)
                    .contentShape(Rectangle())
            }
            .disabled(!canLogFuel)
            .foregroundStyle(canLogFuel ? primary : muted)
            .accessibilityHint("Available with a GPS fix at five kilometres per hour or less.")
        }
    }

    private var screenToggle: some View {
        Button {
            keepScreenOn.toggle()
        } label: {
            HStack(spacing: 8) {
                Image(systemName: keepScreenOn ? "checkmark.circle" : "circle")
                Text("Keep screen on")
            }
            .font(.subheadline)
            .frame(maxWidth: .infinity, minHeight: 64)
            .contentShape(Rectangle())
        }
        .foregroundStyle(muted)
        .accessibilityValue(keepScreenOn ? "On" : "Off")
    }

    private func label(_ text: LocalizedStringKey) -> some View {
        Text(text).font(.caption.weight(.medium)).tracking(1.5).foregroundStyle(muted)
    }
}

private struct DashboardPreview: View {
    @State private var theme: DashboardTheme = .dark
    @State private var awake = true
    var body: some View {
        DrivingDashboardDisplay(
            vehicleName: "Hyundai i20", speed: 64, gpsStatus: "GPS lost",
            fuel: DashboardFuelEstimate(litres: 23.4, rangeKm: 351, fraction: 0.52),
            calibrationMessage: "Log a full tank to calibrate", tripKm: 18.6,
            canLogFuel: false, theme: $theme, keepScreenOn: $awake,
            onLogFuel: {}, onClose: {}
        )
    }
}

#Preview("Portrait", traits: .fixedLayout(width: 393, height: 759)) { DashboardPreview() }
#Preview("Landscape", traits: .fixedLayout(width: 759, height: 350)) { DashboardPreview() }
#Preview("Small iPhone", traits: .fixedLayout(width: 320, height: 548)) { DashboardPreview() }
