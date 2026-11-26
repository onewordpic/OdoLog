import SwiftUI

// Building blocks of the lime-on-black look: thin oversized numerals, two-tone titles,
// a floating pill tab bar and the vehicle stage on Home.

extension Font {
    /// Big thin hero numerals, e.g. "74%".
    static func hero(_ size: CGFloat = 72) -> Font { .system(size: size, weight: .thin) }
    /// Medium rounded figures for tiles.
    static func metric(_ size: CGFloat = 22) -> Font { .system(size: size, weight: .medium, design: .rounded).monospacedDigit() }
}

/// Grey line over a bold white line.
struct TwoToneTitle: View {
    let muted: String
    let bold: String
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(muted).foregroundStyle(.secondary)
            Text(bold).fontWeight(.medium)
        }
        .font(.system(size: 30))
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Vertical fuel-tank fill.
struct FuelLevelBar: View {
    let fraction: Double?
    var tint: Color
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .bottom) {
                RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.primary.opacity(0.07))
                if let fraction {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(LinearGradient(colors: [tint, tint.opacity(0.55)], startPoint: .top, endPoint: .bottom))
                        .frame(height: max(14, geo.size.height * min(max(fraction, 0), 1)))
                }
                Text(fraction.map { "\(Int(($0 * 100).rounded()))%" } ?? "—")
                    .font(.footnote.weight(.semibold))
                    .frame(maxHeight: .infinity, alignment: .top)
                    .padding(.top, 10)
                    .opacity((fraction ?? 0) > 0.8 ? 0 : 1)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(fraction.map { "Fuel \(Int(($0 * 100).rounded())) percent" } ?? "Fuel level unknown")
    }
}

/// The vehicle on Home: its studio photo if it has one, otherwise a large symbol on a soft glow.
struct VehicleStage: View {
    let vehicle: Vehicle
    var height: CGFloat = 200
    @Environment(AppSettings.self) private var settings

    var body: some View {
        ZStack {
            Ellipse()
                .fill(RadialGradient(colors: [settings.accentColor.opacity(0.20), .clear], center: .center, startRadius: 4, endRadius: 170))
                .frame(height: height * 0.55)
                .offset(y: height * 0.34)
            if let asset = VehiclePhoto.asset(for: vehicle) {
                Image(asset)
                    .resizable()
                    .scaledToFit()
                    .frame(height: height * 0.92)
                    .shadow(color: .black.opacity(0.6), radius: 18, y: 14)
            } else {
                Image(systemName: vehicle.icon.systemImage)
                    .resizable()
                    .scaledToFit()
                    .fontWeight(.ultraLight)
                    .foregroundStyle(LinearGradient(colors: [.primary, .primary.opacity(0.45)], startPoint: .top, endPoint: .bottom))
                    .padding(.horizontal, 80)
                    .padding(.vertical, 40)
            }
        }
        .frame(height: height)
        .frame(maxWidth: .infinity)
        .accessibilityHidden(true)
    }
}

/// Floating pill tab bar with the active tab in a filled circle, plus a separate
/// round action button (Log fuel) beside it.
struct PillTabBar<Tab: Hashable, Action: View>: View {
    let tabs: [(tab: Tab, symbol: String, label: String)]
    @Binding var selection: Tab
    @ViewBuilder var action: () -> Action
    @Environment(AppSettings.self) private var settings
    @Namespace private var ns

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 2) {
                ForEach(tabs, id: \.tab) { item in
                    let active = item.tab == selection
                    Button {
                        UISelectionFeedbackGenerator().selectionChanged()
                        withAnimation(.snappy(duration: 0.3)) { selection = item.tab }
                    } label: {
                        Image(systemName: item.symbol)
                            .font(.system(size: 17, weight: .medium))
                            .foregroundStyle(active ? Color.black : Color.white.opacity(0.65))
                            .frame(width: 50, height: 50)
                            .background {
                                if active { Circle().fill(.white).matchedGeometryEffect(id: "pill", in: ns) }
                            }
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(item.label)
                    .accessibilityAddTraits(active ? .isSelected : [])
                }
            }
            .padding(5)
            .background(.ultraThinMaterial, in: .capsule)
            .background(Color(white: 0.12).opacity(0.75), in: .capsule)
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.07)))
            action()
        }
        .shadow(color: .black.opacity(0.5), radius: 20, y: 8)
        .environment(\.colorScheme, .dark)
    }
}
