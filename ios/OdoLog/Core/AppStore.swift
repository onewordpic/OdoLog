import Foundation
import Observation
import SwiftUI

enum StorageMode: String {
    case cloud, local
}

struct Reminder: Identifiable, Hashable {
    enum Kind { case insurance, puc, service }
    let id: String
    let vehicleId: String
    let vehicleName: String
    let kind: Kind
    let title: String
    let dueDate: Date?
    let dueOdo: Double?
    let kmLeft: Double?

    var daysLeft: Int? {
        guard let dueDate else { return nil }
        return Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: .now), to: dueDate).day
    }
    var isUrgent: Bool { (daysLeft ?? .max) <= 14 || (kmLeft ?? .infinity) <= 300 }
    var isOverdue: Bool { (daysLeft ?? 1) < 0 || (kmLeft ?? 1) < 0 }
    var symbol: String {
        switch kind {
        case .insurance: "shield.lefthalf.filled"
        case .puc: "aqi.medium"
        case .service: "wrench.and.screwdriver.fill"
        }
    }
    var dueText: String {
        var parts: [String] = []
        if let d = daysLeft { parts.append(d < 0 ? "\(-d)d overdue" : d == 0 ? "Today" : "in \(d)d") }
        if let k = kmLeft { parts.append(k < 0 ? "\(Fmt.num(-k, decimals: 0)) km over" : "\(Fmt.num(k, decimals: 0)) km left") }
        return parts.joined(separator: " · ")
    }
}

@Observable
final class AppStore {
    static let shared = AppStore()

    var mode: StorageMode? {
        didSet { UserDefaults.standard.set(mode?.rawValue, forKey: "odolog.mode") }
    }
    var email: String?
    var snapshot = Snapshot()
    var isLoading = false
    var lastError: String?
    var lastSynced: Date?
    /// Bumped when a vehicle photo or 3D model changes on disk.
    var mediaVersion = 0
    var selectedVehicleId: String? {
        didSet { UserDefaults.standard.set(selectedVehicleId, forKey: "odolog.selectedVehicle") }
    }
    /// Latest odometer per vehicle as read from OBD (kept on device).
    var obdOdometer: [String: Double] = (UserDefaults.standard.dictionary(forKey: "odolog.obdOdo") as? [String: Double]) ?? [:] {
        didSet { UserDefaults.standard.set(obdOdometer, forKey: "odolog.obdOdo") }
    }
    /// Latest fuel level (0–100) per vehicle as read from OBD.
    var obdFuelLevel: [String: Double] = (UserDefaults.standard.dictionary(forKey: "odolog.obdFuel") as? [String: Double]) ?? [:] {
        didSet { UserDefaults.standard.set(obdFuelLevel, forKey: "odolog.obdFuel") }
    }

    private var backend: DataBackend = LocalBackend()

    init() {
        selectedVehicleId = UserDefaults.standard.string(forKey: "odolog.selectedVehicle")
        if let raw = UserDefaults.standard.string(forKey: "odolog.mode"), let m = StorageMode(rawValue: raw) {
            mode = m
        }
    }

    // MARK: Session

    func bootstrap() async {
        if mode == .cloud {
            if let s = await SupabaseClient.shared.currentSession {
                email = s.email
                backend = RemoteBackend(userId: s.userId)
            } else {
                mode = nil
                return
            }
        } else {
            backend = LocalBackend()
        }
        await refresh()
    }

    func signIn(email: String, password: String) async throws {
        let s = try await SupabaseClient.shared.signIn(email: email, password: password)
        await activateCloud(s)
    }

    /// Returns false if the account needs email confirmation before signing in.
    func signUp(email: String, password: String, name: String) async throws -> Bool {
        guard let s = try await SupabaseClient.shared.signUp(email: email, password: password, name: name) else { return false }
        await activateCloud(s)
        return true
    }

    private func activateCloud(_ s: AuthSession) async {
        email = s.email
        backend = RemoteBackend(userId: s.userId)
        mode = .cloud
        snapshot = Snapshot()
        await refresh()
    }

    func useLocally() async {
        backend = LocalBackend()
        mode = .local
        await refresh()
    }

    func signOut() async {
        await SupabaseClient.shared.signOut()
        email = nil
        snapshot = Snapshot()
        mode = nil
    }

    // MARK: Loading

    func refresh() async {
        isLoading = true
        defer { isLoading = false }
        do {
            var snap = try await backend.load()
            // Newest first, whichever backend the data came from.
            snap.refuels.sort { ($0.refuelDate, $0.createdAt) > ($1.refuelDate, $1.createdAt) }
            snap.maintenance.sort { ($0.serviceDate, $0.createdAt) > ($1.serviceDate, $1.createdAt) }
            snap.trips.sort { ($0.tripDate, $0.createdAt) > ($1.tripDate, $1.createdAt) }
            snap.vehicles.sort { $0.createdAt < $1.createdAt }
            snapshot = snap
            lastSynced = .now
            lastError = nil
            if selectedVehicleId == nil || !snapshot.vehicles.contains(where: { $0.id == selectedVehicleId }) {
                selectedVehicleId = snapshot.vehicles.first?.id
            }
            await ReminderScheduler.reschedule(reminders)
        } catch {
            lastError = error.localizedDescription
            if mode == .cloud, await SupabaseClient.shared.currentSession == nil { mode = nil }
        }
    }

    // MARK: Queries

    var vehicles: [Vehicle] { snapshot.vehicles }
    var selectedVehicle: Vehicle? { vehicles.first { $0.id == selectedVehicleId } ?? vehicles.first }

    func vehicle(_ id: String) -> Vehicle? { vehicles.first { $0.id == id } }
    func refuels(for id: String) -> [Refuel] { snapshot.refuels.filter { $0.vehicleId == id } }
    func maintenance(for id: String) -> [MaintenanceLog] { snapshot.maintenance.filter { $0.vehicleId == id } }
    func trips(for id: String) -> [Trip] { snapshot.trips.filter { $0.vehicleId == id } }

    func summary(for id: String) -> VehicleSummary {
        let extra = maintenance(for: id).compactMap(\.odoKm) + trips(for: id).compactMap(\.endOdoKm) + [obdOdometer[id]].compactMap { $0 }
        return MileageEngine.summarize(refuels(for: id), extraOdo: extra)
    }

    func latestOdo(for id: String) -> Double? { summary(for: id).latestOdo }

    var reminders: [Reminder] {
        var out: [Reminder] = []
        for v in vehicles {
            if let d = ISODate.date(v.insuranceExpiry) {
                out.append(Reminder(id: "ins-\(v.id)", vehicleId: v.id, vehicleName: v.name, kind: .insurance, title: "Insurance renewal", dueDate: d, dueOdo: nil, kmLeft: nil))
            }
            if let d = ISODate.date(v.pucExpiry) {
                out.append(Reminder(id: "puc-\(v.id)", vehicleId: v.id, vehicleName: v.name, kind: .puc, title: "PUC certificate", dueDate: d, dueOdo: nil, kmLeft: nil))
            }
            let odo = latestOdo(for: v.id)
            // Only the latest log of each service type sets the next reminder.
            var seen = Set<String>()
            for m in maintenance(for: v.id).sorted(by: { $0.serviceDate > $1.serviceDate }) {
                let key = m.serviceType.lowercased()
                guard !seen.contains(key) else { continue }
                seen.insert(key)
                guard m.nextServiceDate != nil || m.nextServiceOdoKm != nil else { continue }
                let kmLeft = m.nextServiceOdoKm.flatMap { next in odo.map { next - $0 } }
                out.append(Reminder(id: "svc-\(m.id)", vehicleId: v.id, vehicleName: v.name, kind: .service, title: m.serviceType,
                                    dueDate: ISODate.date(m.nextServiceDate), dueOdo: m.nextServiceOdoKm, kmLeft: kmLeft))
            }
        }
        return out.sorted { ($0.daysLeft ?? Int(($0.kmLeft ?? 1e9) / 40)) < ($1.daysLeft ?? Int(($1.kmLeft ?? 1e9) / 40)) }
    }

    struct MonthSpend: Identifiable {
        var id: String { "\(month.timeIntervalSince1970)-\(category)" }
        let month: Date
        let category: String
        let amount: Double
    }

    func monthlySpend(months: Int = 6, vehicleId: String? = nil) -> [MonthSpend] {
        let cal = Calendar.current
        let start = cal.date(byAdding: .month, value: -(months - 1), to: cal.date(from: cal.dateComponents([.year, .month], from: .now))!)!
        var buckets: [String: [Date: Double]] = ["Fuel": [:], "Service": [:], "Tolls": [:]]
        func add(_ cat: String, _ day: String, _ amount: Double?) {
            guard let amount, amount > 0, let d = ISODate.date(day), d >= start else { return }
            let m = cal.date(from: cal.dateComponents([.year, .month], from: d))!
            buckets[cat, default: [:]][m, default: 0] += amount
        }
        for r in snapshot.refuels where vehicleId == nil || r.vehicleId == vehicleId { add("Fuel", r.refuelDate, r.amountInr) }
        for m in snapshot.maintenance where vehicleId == nil || m.vehicleId == vehicleId { add("Service", m.serviceDate, m.costInr) }
        for t in snapshot.trips where vehicleId == nil || t.vehicleId == vehicleId { add("Tolls", t.tripDate, t.tollsInr) }
        var out: [MonthSpend] = []
        for i in 0..<months {
            let m = cal.date(byAdding: .month, value: i, to: start)!
            for cat in ["Fuel", "Service", "Tolls"] {
                out.append(MonthSpend(month: m, category: cat, amount: buckets[cat]?[m] ?? 0))
            }
        }
        return out
    }

    // MARK: Mutations

    func save<T: Record>(_ item: T) async throws {
        let isNew = !exists(item)
        let saved = try await backend.upsert(item, isNew: isNew)
        apply(saved)
        await ReminderScheduler.reschedule(reminders)
    }

    func delete<T: Record>(_ item: T) async throws {
        try await backend.delete(T.self, id: item.id)
        switch item {
        case let v as Vehicle:
            snapshot.vehicles.removeAll { $0.id == v.id }
            snapshot.refuels.removeAll { $0.vehicleId == v.id }
            snapshot.maintenance.removeAll { $0.vehicleId == v.id }
            snapshot.trips.removeAll { $0.vehicleId == v.id }
            if selectedVehicleId == v.id { selectedVehicleId = vehicles.first?.id }
        case is Refuel: snapshot.refuels.removeAll { $0.id == item.id }
        case is MaintenanceLog: snapshot.maintenance.removeAll { $0.id == item.id }
        case is Trip: snapshot.trips.removeAll { $0.id == item.id }
        default: break
        }
    }

    func saveProfile(_ p: Profile) async throws {
        try await backend.saveProfile(p)
        snapshot.profile = p
    }

    func wipeAll() async throws {
        try await backend.wipe()
        snapshot = Snapshot()
    }

    private func exists<T: Record>(_ item: T) -> Bool {
        switch item {
        case is Vehicle: snapshot.vehicles.contains { $0.id == item.id }
        case is Refuel: snapshot.refuels.contains { $0.id == item.id }
        case is MaintenanceLog: snapshot.maintenance.contains { $0.id == item.id }
        case is Trip: snapshot.trips.contains { $0.id == item.id }
        default: false
        }
    }

    private func apply<T: Record>(_ item: T) {
        func put<U: Record>(_ x: U, _ list: inout [U]) {
            if let i = list.firstIndex(where: { $0.id == x.id }) { list[i] = x } else { list.insert(x, at: 0) }
        }
        switch item {
        case let v as Vehicle:
            if let i = snapshot.vehicles.firstIndex(where: { $0.id == v.id }) { snapshot.vehicles[i] = v } else { snapshot.vehicles.append(v) }
            if selectedVehicleId == nil { selectedVehicleId = v.id }
        case let r as Refuel: put(r, &snapshot.refuels); snapshot.refuels.sort { ($0.refuelDate, $0.createdAt) > ($1.refuelDate, $1.createdAt) }
        case let m as MaintenanceLog: put(m, &snapshot.maintenance); snapshot.maintenance.sort { ($0.serviceDate, $0.createdAt) > ($1.serviceDate, $1.createdAt) }
        case let t as Trip: put(t, &snapshot.trips); snapshot.trips.sort { ($0.tripDate, $0.createdAt) > ($1.tripDate, $1.createdAt) }
        default: break
        }
    }
}
