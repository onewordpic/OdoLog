import SwiftUI
import Charts

struct InsightsView: View {
    @Environment(AppStore.self) private var store
    @State private var vehicleFilter: String? = nil
    @State private var months = 6

    private let categoryColors: KeyValuePairs<String, Color> = ["Fuel": Theme.lime, "Service": Theme.amber, "Tolls": Color(red: 0.55, green: 0.75, blue: 1)]

    var body: some View {
        let data = store.monthlySpend(months: months, vehicleId: vehicleFilter)
        let total = data.reduce(0) { $0 + $1.amount }
        let byCat = Dictionary(grouping: data, by: \.category).mapValues { $0.reduce(0) { $0 + $1.amount } }

        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Running costs").font(.system(size: 30, weight: .regular)).frame(maxWidth: .infinity).padding(.top, 12)

                Picker("Period", selection: $months) {
                    Text("3 months").tag(3); Text("6 months").tag(6); Text("12 months").tag(12)
                }
                .pickerStyle(.segmented)

                if store.vehicles.count > 1 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            chip("All vehicles", selected: vehicleFilter == nil) { vehicleFilter = nil }
                            ForEach(store.vehicles) { v in chip(v.name, selected: vehicleFilter == v.id) { vehicleFilter = v.id } }
                        }
                    }
                }

                HStack(spacing: 12) {
                    statCard("Total spent", Fmt.inr(total))
                    statCard("Per month", Fmt.inr(total / Double(months)))
                }

                VStack(alignment: .leading, spacing: 12) {
                    Text("Monthly spend").font(.subheadline.weight(.semibold))
                    Chart(data) { item in
                        BarMark(x: .value("Month", item.month, unit: .month), y: .value("₹", item.amount), width: .ratio(0.45))
                            .foregroundStyle(by: .value("Category", item.category))
                            .clipShape(Capsule())
                    }
                    .chartForegroundStyleScale(categoryColors)
                    .chartLegend(.hidden)
                    .chartXAxis { AxisMarks(values: .stride(by: .month)) { _ in AxisValueLabel(format: .dateTime.month(.narrow)) } }
                    .chartYAxis { AxisMarks(position: .trailing) { v in AxisGridLine().foregroundStyle(Theme.stroke); AxisValueLabel { if let d = v.as(Double.self) { Text(compact(d)) } } } }
                    .frame(height: 210)

                    // Split bar showing the share of each category.
                    if total > 0 {
                        GeometryReader { geo in
                            HStack(spacing: 4) {
                                ForEach(categoryColors, id: \.key) { cat, color in
                                    let share = (byCat[cat] ?? 0) / total
                                    if share > 0 { Capsule().fill(color).frame(width: max(6, (geo.size.width - 8) * share)) }
                                }
                            }
                        }
                        .frame(height: 6)
                        HStack {
                            ForEach(categoryColors, id: \.key) { cat, color in
                                HStack(spacing: 8) {
                                    Circle().fill(color).frame(width: 26, height: 26)
                                        .overlay(Image(systemName: cat == "Fuel" ? "fuelpump.fill" : cat == "Service" ? "wrench.fill" : "road.lanes").font(.caption2).foregroundStyle(.black))
                                    VStack(alignment: .leading, spacing: 0) {
                                        Text("\(Int(((byCat[cat] ?? 0) / total * 100).rounded()))%").font(.subheadline.weight(.semibold))
                                        Text(cat).font(.caption2).foregroundStyle(Theme.secondaryText)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                }
                .card()

                efficiencySection
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .background(Theme.background.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .refreshable { await store.refresh() }
    }

    @ViewBuilder private var efficiencySection: some View {
        let vehicles = store.vehicles.filter { vehicleFilter == nil || $0.id == vehicleFilter }
        if !vehicles.isEmpty {
            SectionHeader(title: "Efficiency")
            VStack(spacing: 12) {
                ForEach(vehicles) { v in
                    let s = store.summary(for: v.id)
                    HStack(spacing: 14) {
                        Image(systemName: v.kind.symbol).font(.title3).foregroundStyle(Theme.lime)
                            .frame(width: 44, height: 44).background(Theme.cardRaised, in: .circle)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(v.name).font(.subheadline.weight(.medium))
                            Text("\(Fmt.inr(s.costPerKm, decimals: 2))/km · \(Fmt.num(s.totalLitres, decimals: 0)) \(v.fuelType.unit) total")
                                .font(.caption).foregroundStyle(Theme.secondaryText)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 0) {
                            Text(Fmt.num(s.kmPerUnit)).font(.metric(22))
                            Text(v.fuelType.efficiencyUnit).font(.caption2).foregroundStyle(Theme.secondaryText)
                        }
                    }
                    .card(padding: 12)
                }
            }
        }
    }

    private func statCard(_ caption: String, _ value: String) -> some View {
        VStack(spacing: 6) {
            Text(caption).font(.caption).foregroundStyle(Theme.secondaryText)
            Text(value).font(.metric(24)).lineLimit(1).minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity)
        .card()
    }

    private func chip(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .font(.subheadline)
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(selected ? Color.white : Theme.card, in: .capsule)
            .foregroundStyle(selected ? .black : .white)
    }

    private func compact(_ v: Double) -> String {
        v >= 100_000 ? "\(Fmt.num(v / 100_000))L" : v >= 1000 ? "\(Fmt.num(v / 1000))k" : Fmt.num(v, decimals: 0)
    }
}
