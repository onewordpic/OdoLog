import SwiftUI

/// Optional "how full is the tank now?" control for the Log fuel sheet.
/// Cars get a needle gauge read in eighths; bikes get a bar display like their dash.
struct FuelLevelPicker: View {
    let vehicle: Vehicle
    @Binding var level: Double?
    @Environment(AppSettings.self) private var settings
    @State private var levels = FuelLevelStore.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if vehicle.icon == .car {
                NeedleGauge(level: $level, tint: settings.accentColor)
                    .frame(height: 150)
                    .frame(maxWidth: .infinity)
            } else {
                BarGauge(level: $level, bars: levels.bars(for: vehicle.id), tint: settings.accentColor)
                    .frame(height: 56)
                Stepper("Bars on your display: \(levels.bars(for: vehicle.id))",
                        value: Binding(get: { levels.bars(for: vehicle.id) },
                                       set: { new in
                                           let old = levels.bars(for: vehicle.id)
                                           levels.setBars(new, for: vehicle.id)
                                           // Keep the same number of lit bars where possible.
                                           if let l = level { level = min(1, (l * Double(old)).rounded() / Double(new)) }
                                       }),
                        in: 2...12)
                    .font(.footnote)
            }
            HStack {
                Text(level.map(label) ?? "Not set")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(level == nil ? .secondary : .primary)
                Spacer()
                if level != nil {
                    Button("Clear") { level = nil }
                        .font(.subheadline)
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func label(_ l: Double) -> String {
        if vehicle.icon == .car {
            let eighths = Int((l * 8).rounded())
            switch eighths {
            case 0: return "0 (empty)"
            case 8: return "1 (full)"
            case 4: return "½ tank"
            default: return "\(eighths)/8 tank"
            }
        }
        let n = levels.bars(for: vehicle.id)
        let lit = Int((l * Double(n)).rounded())
        return "\(lit) of \(n) bars"
    }
}

/// Fuel gauge like the i20's: a short arc on the right of a pivot, 0 at the bottom,
/// ½ in the middle, 1 at the top. Drag or tap to move the needle; snaps to eighths.
struct NeedleGauge: View {
    @Binding var level: Double?
    let tint: Color
    /// Sweep each side of horizontal, in degrees.
    private let sweep = 55.0

    private func angle(_ l: Double) -> Angle { .degrees(sweep - 2 * sweep * l) } // screen y points down

    var body: some View {
        GeometryReader { geo in
            let r = min(geo.size.height / 2 - 6, geo.size.width * 0.45)
            let center = CGPoint(x: geo.size.width / 2 - r * 0.45, y: geo.size.height / 2)
            ZStack {
                Path { p in p.addArc(center: center, radius: r, startAngle: angle(0), endAngle: angle(1), clockwise: true) }
                    .stroke(Color.primary.opacity(0.15), style: StrokeStyle(lineWidth: 8, lineCap: .round))
                if let level, level > 0 {
                    Path { p in p.addArc(center: center, radius: r, startAngle: angle(0), endAngle: angle(level), clockwise: true) }
                        .stroke(level <= 0.125 ? OdoPalette.coral : tint, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                }
                ForEach(0...8, id: \.self) { i in
                    let a = angle(Double(i) / 8)
                    Capsule().fill(Color.primary.opacity(i % 4 == 0 ? 0.7 : 0.3))
                        .frame(width: i % 4 == 0 ? 14 : 8, height: 2)
                        .offset(x: r - 18)
                        .rotationEffect(a)
                        .position(center)
                }
                ForEach([(0.0, "0"), (0.5, "½"), (1.0, "1")], id: \.1) { l, text in
                    let a = angle(l).radians
                    Text(text).font(.caption.bold())
                        .position(x: center.x + (r + 16) * cos(a), y: center.y + (r + 16) * sin(a))
                }
                Image(systemName: "fuelpump.fill")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .position(x: center.x + r * 0.35, y: center.y - r * 0.75)
                if let level {
                    Capsule().fill(OdoPalette.coral)
                        .frame(width: r - 10, height: 3)
                        .offset(x: (r - 10) / 2)
                        .rotationEffect(angle(level))
                        .position(center)
                        .animation(.snappy, value: level)
                }
                Circle().fill(Color.primary).frame(width: 12, height: 12).position(center)
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { g in
                let dx = max(g.location.x - center.x, 1), dy = g.location.y - center.y
                let deg = atan2(dy, dx) * 180 / .pi               // + is below the pivot
                let raw = (sweep - min(max(deg, -sweep), sweep)) / (2 * sweep)
                let snapped = (raw * 8).rounded() / 8
                if snapped != level { UISelectionFeedbackGenerator().selectionChanged() }
                level = snapped
            })
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Fuel gauge")
        .accessibilityValue(level.map { "\(Int(($0 * 8).rounded())) eighths" } ?? "Not set")
        .accessibilityAdjustableAction { dir in
            let cur = level ?? 0
            level = dir == .increment ? min(1, cur + 0.125) : max(0, cur - 0.125)
        }
    }
}

/// Row of bars like a digital fuel display: tap a bar to light up to it.
struct BarGauge: View {
    @Binding var level: Double?
    let bars: Int
    let tint: Color

    var body: some View {
        let lit = level.map { Int(($0 * Double(bars)).rounded()) } ?? -1
        HStack(alignment: .bottom, spacing: 6) {
            Text("E").font(.caption.bold()).foregroundStyle(.secondary)
            ForEach(0..<bars, id: \.self) { i in
                RoundedRectangle(cornerRadius: 4)
                    .fill(i < lit ? (lit <= 1 ? OdoPalette.coral : tint) : Color.primary.opacity(0.12))
                    .frame(height: 22 + CGFloat(i) * (30 / CGFloat(max(bars - 1, 1))))
                    .onTapGesture {
                        UISelectionFeedbackGenerator().selectionChanged()
                        // Tapping the top lit bar again turns it off.
                        level = Double(lit == i + 1 ? i : i + 1) / Double(bars)
                    }
            }
            Text("F").font(.caption.bold()).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Fuel bars")
        .accessibilityValue(lit >= 0 ? "\(lit) of \(bars)" : "Not set")
        .accessibilityAdjustableAction { dir in
            let cur = max(lit, 0)
            let next = dir == .increment ? min(bars, cur + 1) : max(0, cur - 1)
            level = Double(next) / Double(bars)
        }
    }
}
