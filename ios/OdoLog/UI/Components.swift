import SwiftUI

/// Arc of tick marks with a lime marker at the current value.
struct TickArcGauge: View {
    let value: Double?
    let range: ClosedRange<Double>
    var ticks = 25
    var tint: Color = Theme.lime

    private var fraction: Double {
        guard let value else { return 0 }
        return min(max((value - range.lowerBound) / (range.upperBound - range.lowerBound), 0), 1)
    }

    var body: some View {
        GeometryReader { geo in
            let size = min(geo.size.width, geo.size.height * 2)
            let r = size / 2
            let center = CGPoint(x: geo.size.width / 2, y: r)
            ZStack {
                ForEach(0..<ticks, id: \.self) { i in
                    let f = Double(i) / Double(ticks - 1)
                    let angle = Angle.degrees(180 + 180 * f)
                    let lit = value != nil && f <= fraction
                    let major = i % 4 == 0
                    Capsule()
                        .fill(lit ? tint.opacity(0.35 + 0.65 * f) : Color.white.opacity(0.16))
                        .frame(width: 2, height: major ? r * 0.2 : r * 0.13)
                        .offset(y: -(r - r * 0.16))
                        .rotationEffect(angle + .degrees(90))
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

/// Live gauge card: tick arc, big value and label.
struct GaugeCard: View {
    let pid: PID
    let value: Double?
    var decimals = 0
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(pid.label).font(.caption).foregroundStyle(Theme.secondaryText)
                Spacer()
                Image(systemName: pid.symbol).font(.caption).foregroundStyle(Theme.tertiaryText)
            }
            TickArcGauge(value: value, range: pid.range, tint: tint)
                .padding(.horizontal, 4)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value.map { Fmt.num($0, decimals: decimals) } ?? "—")
                    .font(.metric(24)).contentTransition(.numericText())
                Text(pid.unit).font(.caption).foregroundStyle(Theme.secondaryText)
            }
            .frame(maxWidth: .infinity)
            .animation(.snappy, value: value)
        }
        .card(padding: 14)
    }

    private var tint: Color {
        guard let value else { return Theme.lime }
        switch pid {
        case .coolantTemp, .oilTemp: return value > 110 ? Theme.coral : Theme.lime
        case .rpm: return value > 5000 ? Theme.coral : Theme.lime
        case .moduleVoltage: return value < 12 ? Theme.coral : Theme.lime
        default: return Theme.lime
        }
    }
}

/// Vertical fuel tank fill, like the battery tile in the reference.
struct FuelLevelBar: View {
    let fraction: Double?
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .bottom) {
                RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.06))
                if let fraction {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(LinearGradient(colors: [Theme.lime, Theme.lime.opacity(0.55)], startPoint: .top, endPoint: .bottom))
                        .frame(height: max(14, geo.size.height * fraction))
                        .overlay(alignment: .top) {
                            Image(systemName: "chevron.up").font(.caption.bold()).foregroundStyle(.black.opacity(0.35)).padding(.top, 8)
                        }
                }
                Text(fraction.map { "\(Int(($0 * 100).rounded()))%" } ?? "—")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .padding(.top, 10)
                    .opacity(fraction ?? 0 > 0.8 ? 0 : 1)
            }
        }
    }
}

/// Capsule track with a knob you drag to the end to confirm.
struct SlideToAct: View {
    let title: String
    var symbol = "play.fill"
    var tint: Color = Theme.lime
    let action: () -> Void
    @State private var offset: CGFloat = 0

    var body: some View {
        GeometryReader { geo in
            let knob: CGFloat = 56
            let maxX = geo.size.width - knob - 8
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.cardRaised)
                HStack(spacing: 4) {
                    Text(title).font(.subheadline.weight(.medium))
                    Image(systemName: "chevron.right.2").font(.caption)
                }
                .foregroundStyle(Theme.secondaryText)
                .frame(maxWidth: .infinity)
                .opacity(1 - offset / max(maxX, 1))
                Circle().fill(tint)
                    .frame(width: knob, height: knob)
                    .overlay(Image(systemName: symbol).font(.title3.weight(.semibold)).foregroundStyle(.black))
                    .offset(x: 4 + offset)
                    .gesture(
                        DragGesture()
                            .onChanged { offset = min(max(0, $0.translation.width), maxX) }
                            .onEnded { _ in
                                if offset > maxX * 0.85 {
                                    offset = maxX
                                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                                    action()
                                }
                                withAnimation(.spring) { offset = 0 }
                            }
                    )
            }
        }
        .frame(height: 64)
    }
}

/// Car photo if the vehicle has one, otherwise a big symbol on a soft glow.
struct VehicleHero: View {
    let vehicle: Vehicle
    var height: CGFloat = 190
    @Environment(AppStore.self) private var store
    var body: some View {
        let _ = store.mediaVersion
        ZStack {
            Ellipse()
                .fill(RadialGradient(colors: [Theme.lime.opacity(0.18), .clear], center: .center, startRadius: 4, endRadius: 170))
                .frame(height: height * 0.6)
                .offset(y: height * 0.32)
            if let model = VehicleMedia.modelURL(vehicle.id) {
                Car3DView(url: model)
                    .id(model)
            } else if isI20 {
                TiltableCar(image: Image("CarI20"), height: height)
            } else if let photo = VehicleMedia.photo(vehicle.id) {
                Image(uiImage: photo)
                    .resizable().scaledToFill()
                    .frame(height: height)
                    .clipShape(.rect(cornerRadius: Theme.radius, style: .continuous))
            } else if let s = vehicle.imageUrl, let url = URL(string: s), s.hasPrefix("http") {
                AsyncImage(url: url) { img in
                    img.resizable().scaledToFit()
                } placeholder: {
                    symbol
                }
            } else {
                symbol
            }
        }
        .frame(height: height)
        .frame(maxWidth: .infinity)
    }

    /// Your i20 gets its bundled studio cutout unless you've set your own photo or model.
    private var isI20: Bool {
        vehicle.kind == .car && VehicleMedia.photo(vehicle.id) == nil
            && "\(vehicle.name) \(vehicle.make ?? "")".lowercased().contains("i20")
    }

    private var symbol: some View {
        Image(systemName: vehicle.kind.symbol)
            .resizable().scaledToFit()
            .fontWeight(.ultraLight)
            .foregroundStyle(LinearGradient(colors: [.white, .white.opacity(0.45)], startPoint: .top, endPoint: .bottom))
            .padding(.horizontal, 80)
            .padding(.vertical, 36)
    }
}

/// Cut-out car render with a ground shadow; drag sideways to tilt it in 3D.
struct TiltableCar: View {
    let image: Image
    let height: CGFloat
    @State private var tilt: CGSize = .zero
    @State private var appeared = false

    var body: some View {
        ZStack {
            Ellipse()
                .fill(.black.opacity(0.85))
                .frame(width: height * 1.5, height: height * 0.12)
                .blur(radius: 12)
                .offset(x: -tilt.width * 0.15, y: height * 0.40)
            image
                .resizable()
                .scaledToFit()
                .frame(height: height * 0.92)
                .rotation3DEffect(.degrees(Double(tilt.width) / 6), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
                .rotation3DEffect(.degrees(Double(-tilt.height) / 12), axis: (x: 1, y: 0, z: 0), perspective: 0.5)
                .scaleEffect(appeared ? 1 : 0.92)
                .opacity(appeared ? 1 : 0)
        }
        .contentShape(.rect)
        .gesture(
            DragGesture(minimumDistance: 4)
                .onChanged { v in
                    tilt = CGSize(width: max(-140, min(140, v.translation.width)), height: max(-80, min(80, v.translation.height)))
                }
                .onEnded { _ in withAnimation(.spring(response: 0.5, dampingFraction: 0.55)) { tilt = .zero } }
        )
        .onAppear { withAnimation(.smooth(duration: 0.6)) { appeared = true } }
    }
}

/// Floating pill tab bar with the active tab in a white circle.
struct PillTabBar<Tab: Hashable>: View {
    let tabs: [(tab: Tab, symbol: String, label: String)]
    @Binding var selection: Tab
    @Namespace private var ns

    var body: some View {
        HStack(spacing: 6) {
            ForEach(tabs, id: \.tab) { item in
                let active = item.tab == selection
                Button {
                    UISelectionFeedbackGenerator().selectionChanged()
                    withAnimation(.snappy(duration: 0.3)) { selection = item.tab }
                } label: {
                    Image(systemName: item.symbol)
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(active ? .black : .white.opacity(0.65))
                        .frame(width: 54, height: 54)
                        .background {
                            if active { Circle().fill(.white).matchedGeometryEffect(id: "pill", in: ns) }
                        }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(item.label)
            }
        }
        .padding(6)
        .background(.ultraThinMaterial, in: .capsule)
        .background(Color(white: 0.12).opacity(0.7), in: .capsule)
        .overlay(Capsule().strokeBorder(Theme.stroke))
        .shadow(color: .black.opacity(0.5), radius: 20, y: 8)
    }
}

/// Inline sparkline of recent values.
struct Sparkline: View {
    let values: [Double]
    var tint: Color = Theme.lime
    var body: some View {
        GeometryReader { geo in
            if values.count > 1, let lo = values.min(), let hi = values.max() {
                let span = max(hi - lo, 0.0001)
                Path { p in
                    for (i, v) in values.enumerated() {
                        let pt = CGPoint(x: geo.size.width * Double(i) / Double(values.count - 1),
                                         y: geo.size.height * (1 - (v - lo) / span))
                        i == 0 ? p.move(to: pt) : p.addLine(to: pt)
                    }
                }
                .stroke(tint, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            }
        }
    }
}
