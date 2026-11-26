import SwiftUI

struct HomeView: View {
    @Environment(AppStore.self) private var store
    @Environment(OBDSession.self) private var obd
    @State private var sheet: FormSheet?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let v = store.selectedVehicle {
                    header(v)
                    NavigationLink(value: v) {
                        VehicleHero(vehicle: v, height: 200)
                    }
                    .buttonStyle(.plain)
                    bento(v)
                    quickActions(v)
                    remindersSection
                    recentSection(v)
                } else {
                    TwoToneTitle(muted: "Hello\(store.snapshot.profile.displayName.isEmpty ? "" : ", \(store.snapshot.profile.displayName)").", bold: "Add your first vehicle")
                        .padding(.top, 20)
                    Button { sheet = .vehicle(nil) } label: {
                        EmptyStateView(symbol: "plus.circle", title: "Add a vehicle", message: "Track fuel, mileage, services and trips. Connect an OBD adapter for live data.")
                    }
                    .buttonStyle(.plain)
                }
                if let err = store.lastError {
                    Label(err, systemImage: "exclamationmark.triangle.fill").font(.footnote).foregroundStyle(Theme.coral)
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .background(Theme.background.ignoresSafeArea())
        .refreshable { await store.refresh() }
        .navigationDestination(for: Vehicle.self) { VehicleDetailView(vehicleId: $0.id) }
        .sheet(item: $sheet) { FormSheetView(sheet: $0) }
        .toolbar(.hidden, for: .navigationBar)
    }

    private func header(_ v: Vehicle) -> some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Text(greeting).font(.subheadline).foregroundStyle(Theme.secondaryText)
                Menu {
                    Picker("Vehicle", selection: Binding(get: { store.selectedVehicleId ?? v.id }, set: { store.selectedVehicleId = $0 })) {
                        ForEach(store.vehicles) { veh in
                            Label(veh.name, systemImage: veh.kind.symbol).tag(veh.id)
                        }
                    }
                    Divider()
                    Button { sheet = .vehicle(nil) } label: { Label("Add vehicle", systemImage: "plus") }
                } label: {
                    HStack(spacing: 6) {
                        Text(v.name).font(.system(size: 32, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                        if store.vehicles.count > 0 {
                            Image(systemName: "chevron.down").font(.subheadline.weight(.bold)).foregroundStyle(Theme.secondaryText)
                        }
                    }
                }
                if let reg = v.regNumber, !reg.isEmpty {
                    Text(reg.uppercased()).font(.caption.monospaced()).foregroundStyle(Theme.tertiaryText)
                }
            }
            Spacer()
            if obd.status.isConnected {
                Label("Live", systemImage: "dot.radiowaves.left.and.right")
                    .font(.caption.weight(.semibold)).foregroundStyle(.black)
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(Theme.lime, in: .capsule)
            }
        }
        .padding(.top, 12)
    }

    private var greeting: String {
        let h = Calendar.current.component(.hour, from: .now)
        let name = store.snapshot.profile.displayName.split(separator: " ").first.map(String.init)
        let base = h < 12 ? "Good morning" : h < 17 ? "Ready for a drive today?" : "Good evening"
        return h >= 12 && h < 17 ? base : base + (name.map { ", \($0)" } ?? "")
    }

    private func bento(_ v: Vehicle) -> some View {
        let s = store.summary(for: v.id)
        let liveFuel = obd.vehicleId == v.id ? obd.values[.fuelLevel] : nil
        let fuel = liveFuel ?? store.obdFuelLevel[v.id]
        return HStack(alignment: .top, spacing: 12) {
            // Fuel tile
            VStack(alignment: .leading, spacing: 10) {
                Text(v.fuelType == .electric ? "Charge" : "Fuel").font(.title3.weight(.semibold))
                Text(fuel == nil ? "Connect OBD for level" : liveFuel != nil ? "Live from car" : "Last OBD reading")
                    .font(.caption).foregroundStyle(Theme.secondaryText)
                HStack(alignment: .bottom, spacing: 12) {
                    FuelLevelBar(fraction: fuel.map { $0 / 100 })
                        .frame(width: 58, height: 112)
                    VStack(alignment: .leading, spacing: 6) {
                        metric(Fmt.num(s.kmPerUnit), v.fuelType.efficiencyUnit)
                        Divider().overlay(Theme.stroke)
                        metric(Fmt.num(s.latestOdo, decimals: 0), "km")
                    }
                }
            }
            .card()
            .frame(maxWidth: .infinity)

            VStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    Image(systemName: "indianrupeesign.circle").font(.title3).foregroundStyle(Theme.lime)
                    Text(Fmt.inr(s.costPerKm, decimals: 2)).font(.metric(22))
                    Text("per km").font(.caption).foregroundStyle(Theme.secondaryText)
                }
                .card()
                VStack(alignment: .leading, spacing: 6) {
                    Text("This month").font(.caption).foregroundStyle(Theme.secondaryText)
                    Text(Fmt.inr(monthSpend(v.id))).font(.metric(22))
                    Text("\(store.refuels(for: v.id).filter { isThisMonth($0.refuelDate) }.count) refuels")
                        .font(.caption).foregroundStyle(Theme.tertiaryText)
                }
                .card()
            }
            .frame(maxWidth: .infinity)
        }
    }

    private func metric(_ value: String, _ unit: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(value).font(.metric(22)).lineLimit(1).minimumScaleFactor(0.6)
            Text(unit).font(.caption2).foregroundStyle(Theme.secondaryText)
        }
    }

    private func isThisMonth(_ day: String) -> Bool {
        guard let d = ISODate.date(day) else { return false }
        return Calendar.current.isDate(d, equalTo: .now, toGranularity: .month)
    }

    private func monthSpend(_ id: String) -> Double {
        store.refuels(for: id).filter { isThisMonth($0.refuelDate) }.reduce(0) { $0 + $1.amountInr }
            + store.maintenance(for: id).filter { isThisMonth($0.serviceDate) }.reduce(0) { $0 + ($1.costInr ?? 0) }
    }

    private func quickActions(_ v: Vehicle) -> some View {
        HStack(spacing: 10) {
            action("fuelpump.fill", v.fuelType == .electric ? "Charge" : "Refuel") { sheet = .refuel(vehicleId: v.id, existing: nil, prefillOdo: nil) }
            action("wrench.and.screwdriver.fill", "Service") { sheet = .service(vehicleId: v.id, existing: nil) }
            action("road.lanes", "Trip") { sheet = .trip(vehicleId: v.id, existing: nil) }
        }
    }

    private func action(_ symbol: String, _ title: String, run: @escaping () -> Void) -> some View {
        Button(action: run) {
            VStack(spacing: 8) {
                Image(systemName: symbol).font(.title3)
                Text(title).font(.caption.weight(.medium))
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 74)
            .background(Theme.card, in: .rect(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Theme.stroke))
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder private var remindersSection: some View {
        let reminders = Array(store.reminders.prefix(4))
        if !reminders.isEmpty {
            SectionHeader(title: "Coming up")
            VStack(spacing: 0) {
                ForEach(reminders) { r in
                    ReminderRow(reminder: r)
                    if r.id != reminders.last?.id { Divider().overlay(Theme.stroke).padding(.leading, 52) }
                }
            }
            .card(padding: 4)
        }
    }

    @ViewBuilder private func recentSection(_ v: Vehicle) -> some View {
        let items = ActivityItem.recent(store: store, vehicleId: v.id, limit: 5)
        HStack {
            Text("Recent").font(.headline)
            Spacer()
            NavigationLink("See all", value: v).font(.subheadline).foregroundStyle(Theme.lime)
        }
        .padding(.top, 8)
        if items.isEmpty {
            EmptyStateView(symbol: "list.bullet.rectangle", title: "No logs yet", message: "Your refuels, services and trips will show up here.")
        } else {
            VStack(spacing: 0) {
                ForEach(items) { item in
                    ActivityRow(item: item)
                    if item.id != items.last?.id { Divider().overlay(Theme.stroke).padding(.leading, 52) }
                }
            }
            .card(padding: 4)
        }
    }
}

struct ReminderRow: View {
    let reminder: Reminder
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: reminder.symbol)
                .font(.subheadline)
                .foregroundStyle(reminder.isOverdue ? Theme.coral : reminder.isUrgent ? Theme.amber : Theme.lime)
                .frame(width: 36, height: 36)
                .background(Theme.cardRaised, in: .circle)
            VStack(alignment: .leading, spacing: 2) {
                Text(reminder.title).font(.subheadline.weight(.medium))
                Text(reminder.vehicleName).font(.caption).foregroundStyle(Theme.secondaryText)
            }
            Spacer()
            Text(reminder.dueText)
                .font(.caption.weight(.medium))
                .foregroundStyle(reminder.isOverdue ? Theme.coral : reminder.isUrgent ? Theme.amber : Theme.secondaryText)
                .multilineTextAlignment(.trailing)
        }
        .padding(10)
    }
}
