import SwiftUI

/// Arc of tick marks with a marker at the current value.
struct TickArcGauge: View {
    let value: Double?
    let range: ClosedRange<Double>
    var ticks = 25
    var tint: Color

    private var fraction: Double {
        guard let value else { return 0 }
        return min(max((value - range.lowerBound) / (range.upperBound - range.lowerBound), 0), 1)
    }

    var body: some View {
        GeometryReader { geo in
            let r = min(geo.size.width, geo.size.height * 2) / 2
            let center = CGPoint(x: geo.size.width / 2, y: r)
            ZStack {
                ForEach(0..<ticks, id: \.self) { i in
                    let f = Double(i) / Double(ticks - 1)
                    let lit = value != nil && f <= fraction
                    Capsule()
                        .fill(lit ? tint.opacity(0.35 + 0.65 * f) : Color.secondary.opacity(0.25))
                        .frame(width: 2, height: i % 4 == 0 ? r * 0.2 : r * 0.13)
                        .offset(y: -(r - r * 0.16))
                        .rotationEffect(.degrees(-90 + 180 * f))
                        .position(center)
                }
                if value != nil {
                    Image(systemName: "arrowtriangle.down.fill")
                        .font(.system(size: r * 0.11))
                        .foregroundStyle(tint)
                        .offset(y: -(r - r * 0.02))
                        .rotationEffect(.degrees(180 * fraction - 90))
                        .position(center)
                        .animation(.smooth(duration: 0.35), value: fraction)
                }
            }
        }
        .aspectRatio(2, contentMode: .fit)
    }
}

/// Live gauge card: tick arc, value and label.
struct GaugeCard: View {
    let pid: PID
    let value: Double?
    var decimals = 0
    @Environment(AppSettings.self) private var settings

    var body: some View {
        DashCard(padding: 14, radius: 24) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(pid.label).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Spacer()
                    Image(systemName: pid.symbol).font(.caption).foregroundStyle(.tertiary)
                }
                TickArcGauge(value: value, range: pid.range, tint: tint).padding(.horizontal, 4)
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(value.map { $0.formatted(.number.precision(.fractionLength(decimals))) } ?? "—")
                        .font(.title2.weight(.semibold).monospacedDigit())
                        .contentTransition(.numericText())
                    Text(pid.unit).font(.caption).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .animation(.snappy, value: value)
            }
        }
    }

    private var tint: Color {
        guard let value else { return settings.accentColor }
        switch pid {
        case .coolantTemp, .oilTemp: return value > 110 ? .red : settings.accentColor
        case .rpm: return value > 5000 ? .red : settings.accentColor
        case .moduleVoltage: return value < 12 ? .red : settings.accentColor
        default: return settings.accentColor
        }
    }
}

/// Capsule track with a knob you drag to the end to confirm.
struct SlideToAct: View {
    let title: String
    var symbol = "record.circle"
    let tint: Color
    let action: () -> Void
    @State private var offset: CGFloat = 0

    var body: some View {
        GeometryReader { geo in
            let knob: CGFloat = 56
            let maxX = geo.size.width - knob - 8
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.07))
                HStack(spacing: 4) {
                    Text(title).font(.subheadline.weight(.semibold))
                    Image(systemName: "chevron.right.2").font(.caption)
                }
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
                .opacity(1 - offset / max(maxX, 1))
                Circle().fill(tint)
                    .frame(width: knob, height: knob)
                    .overlay(Image(systemName: symbol).font(.title3.weight(.semibold)).foregroundStyle(.white))
                    .offset(x: 4 + offset)
                    .gesture(
                        DragGesture()
                            .onChanged { offset = min(max(0, $0.translation.width), maxX) }
                            .onEnded { _ in
                                if offset > maxX * 0.85 {
                                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                                    action()
                                }
                                withAnimation(.spring) { offset = 0 }
                            }
                    )
            }
        }
        .frame(height: 64)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { action() }
    }
}

struct SignalBars: View {
    let rssi: Int
    var body: some View {
        let level = rssi > -60 ? 3 : rssi > -75 ? 2 : 1
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(1...3, id: \.self) { i in
                RoundedRectangle(cornerRadius: 1)
                    .fill(i <= level ? Color.primary : Color.primary.opacity(0.2))
                    .frame(width: 4, height: CGFloat(4 + i * 4))
            }
        }
        .accessibilityLabel("Signal \(level) of 3")
    }
}
