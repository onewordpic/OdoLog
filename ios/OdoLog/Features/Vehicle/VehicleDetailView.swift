import SwiftUI
import Charts

struct VehicleDetailView: View {
    let vehicleId: String
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var tab: LogTab = .fuel
    @State private var sheet: FormSheet?
    @State private var confirmDelete = false
    @State private var error: String?

    enum LogTab: String, CaseIterable { case fuel = "Fuel", service = "Service", trips = "Trips" }

    var body: some View {
        if let v = store.vehicle(vehicleId) {
            content(v)
        } else {
            ContentUnavailableView("Vehicle removed", systemImage: "car.side")
        }
    }

    private func content(_ v: Vehicle) -> some View {
        let s = store.summary(for: v.id)
        return List {
            Section {
                VStack(alignment: .leading, spacing: 14) {
                    VehicleHero(vehicle: v, height: 170)
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(s.kmPerUnit.map { Fmt.num($0) } ?? "—").font(.hero(64))
                        Text(v.fuelType.efficiencyUnit).font(.title3).foregroundStyle(Theme.secondaryText)
                    }
                    Text(s.usesFullTankMethod ? "Average from \(s.segments.count) full-tank fills" : s.hint ?? "Average across \(s.segments.count) odometer spans")
                        .font(.footnote).foregroundStyle(Theme.secondaryText)
                    HStack(spacing: 10) {
                        StatTile(caption: "Cost / km", value: Fmt.inr(s.costPerKm, decimals: 2))
                        StatTile(caption: "Odometer", value: Fmt.num(s.latestOdo, decimals: 0), unit: "km")
                        StatTile(caption: "Fuel spend", value: Fmt.inr(s.totalSpend))
                    }
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 8, trailing: 0))

                if s.segments.count >= 2 {
                    MileageChart(segments: s.segments, outliers: s.outliers, unit: v.fuelType.efficiencyUnit)
                        .card()
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                }

                Picker("Logs", selection: $tab) {
                    ForEach(LogTab.allCases, id: \.self) { Text($0.rawValue) }
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 12, leading: 0, bottom: 4, trailing: 0))
            }
            .listRowSeparator(.hidden)

            Section {
                switch tab {
                case .fuel:
                    rows(store.refuels(for: v.id), empty: "No refuels yet") { r in
                        ActivityRow(item: ActivityItem(kind: .refuel(r), day: r.refuelDate, created: r.createdAt))
                            .overlay(alignment: .topLeading) {
                                if s.outliers.contains(r.id) {
                                    Circle().fill(Theme.amber).frame(width: 8, height: 8).offset(x: 6, y: 6)
                                }
                            }
                    } edit: { sheet = .refuel(vehicleId: v.id, existing: $0, prefillOdo: nil) }
                case .service:
                    rows(store.maintenance(for: v.id), empty: "No services logged") { m in
                        ActivityRow(item: ActivityItem(kind: .service(m), day: m.serviceDate, created: m.createdAt))
                    } edit: { sheet = .service(vehicleId: v.id, existing: $0) }
                case .trips:
                    rows(store.trips(for: v.id), empty: "No trips yet") { t in
                        ActivityRow(item: ActivityItem(kind: .trip(t), day: t.tripDate, created: t.createdAt))
                    } edit: { sheet = .trip(vehicleId: v.id, existing: $0) }
                }
            }
            .listRowBackground(Theme.card)
            .listRowInsets(EdgeInsets(top: 0, leading: 6, bottom: 0, trailing: 6))
            .listRowSeparatorTint(Theme.stroke)
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Theme.background.ignoresSafeArea())
        .contentMargins(.horizontal, 20, for: .scrollContent)
        .refreshable { await store.refresh() }
        .navigationTitle(v.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button { sheet = .refuel(vehicleId: v.id, existing: nil, prefillOdo: nil) } label: { Label(v.fuelType == .electric ? "Add charge" : "Add refuel", systemImage: "fuelpump") }
                    Button { sheet = .service(vehicleId: v.id, existing: nil) } label: { Label("Log service", systemImage: "wrench.and.screwdriver") }
                    Button { sheet = .trip(vehicleId: v.id, existing: nil) } label: { Label("Add trip", systemImage: "road.lanes") }
                    Divider()
                    Button { sheet = .vehicle(v) } label: { Label("Edit vehicle", systemImage: "pencil") }
                    Button(role: .destructive) { confirmDelete = true } label: { Label("Delete vehicle", systemImage: "trash") }
                } label: {
                    Image(systemName: "plus")
                }
            }
        }
        .sheet(item: $sheet) { FormSheetView(sheet: $0) }
        .confirmationDialog("Delete \(v.name)?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete vehicle and all its logs", role: .destructive) {
                Task {
                    do { try await store.delete(v); dismiss() } catch { self.error = error.localizedDescription }
                }
            }
        } message: {
            Text("This removes it from every device you're signed in on.")
        }
        .alert("Something went wrong", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(error ?? "") }
    }

    @ViewBuilder
    private func rows<T: Record, Row: View>(_ items: [T], empty: String, @ViewBuilder row: @escaping (T) -> Row, edit: @escaping (T) -> Void) -> some View {
        if items.isEmpty {
            Text(empty).font(.subheadline).foregroundStyle(Theme.secondaryText).padding(.vertical, 14)
        }
        ForEach(items) { item in
            Button { edit(item) } label: { row(item) }
                .buttonStyle(.plain)
                .swipeActions {
                    Button(role: .destructive) {
                        Task {
                            do { try await store.delete(item) } catch { self.error = error.localizedDescription }
                        }
                    } label: { Label("Delete", systemImage: "trash") }
                }
        }
    }
}

struct MileageChart: View {
    let segments: [MileageSegment]
    let outliers: Set<String>
    let unit: String
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Mileage trend").font(.subheadline.weight(.semibold))
            let avg = segments.reduce(0) { $0 + $1.km } / max(segments.reduce(0) { $0 + $1.litres }, 0.001)
            Chart {
                ForEach(segments.suffix(16)) { seg in
                    BarMark(x: .value("Date", seg.date, unit: .day), y: .value(unit, seg.kmPerUnit), width: .fixed(12))
                        .foregroundStyle(outliers.contains(seg.id) ? Theme.amber : Theme.lime)
                        .clipShape(Capsule())
                }
                RuleMark(y: .value("Average", avg))
                    .foregroundStyle(.white.opacity(0.35))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    .annotation(position: .top, alignment: .leading) {
                        Text("avg \(Fmt.num(avg))").font(.caption2).foregroundStyle(Theme.secondaryText)
                    }
            }
            .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) { _ in AxisValueLabel(format: .dateTime.day().month(.abbreviated)) } }
            .chartYAxis { AxisMarks(position: .trailing) { _ in AxisGridLine().foregroundStyle(Theme.stroke); AxisValueLabel() } }
            .frame(height: 170)
        }
    }
}
