import Foundation

/// Where data is stored: Supabase when signed in, a JSON file on device otherwise.
protocol DataBackend: Sendable {
    func load() async throws -> Snapshot
    func upsert<T: Record>(_ item: T, isNew: Bool) async throws -> T
    func delete<T: Record>(_ type: T.Type, id: String) async throws
    func saveProfile(_ profile: Profile) async throws
    func wipe() async throws
}

struct RemoteBackend: DataBackend {
    let userId: String
    private var client: SupabaseClient { .shared }

    func load() async throws -> Snapshot {
        async let v = client.select(Vehicle.self, from: Vehicle.table, query: "select=*&order=created_at.asc")
        async let r = client.select(Refuel.self, from: Refuel.table, query: "select=*&order=refuel_date.desc,created_at.desc")
        async let m = client.select(MaintenanceLog.self, from: MaintenanceLog.table, query: "select=*&order=service_date.desc,created_at.desc")
        async let t = client.select(Trip.self, from: Trip.table, query: "select=*&order=trip_date.desc,created_at.desc")
        async let p = client.select(Profile.self, from: "profiles", query: "select=display_name,default_city&id=eq.\(userId)")
        return try await Snapshot(vehicles: v, refuels: r, maintenance: m, trips: t, profile: p.first ?? Profile())
    }

    func upsert<T: Record>(_ item: T, isNew: Bool) async throws -> T {
        var row = item
        row.userId = userId
        if isNew { return try await client.insert(row, into: T.table) }
        try await client.update(row, in: T.table, id: row.id, columns: T.columns)
        return row
    }

    func delete<T: Record>(_ type: T.Type, id: String) async throws {
        try await client.delete(from: T.table, id: id)
    }

    func saveProfile(_ profile: Profile) async throws {
        try await client.update(profile, in: "profiles", id: userId)
    }

    func wipe() async throws {
        for table in [Refuel.table, MaintenanceLog.table, Trip.table, Vehicle.table] {
            try await client.deleteAll(from: table, userId: userId)
        }
        try await saveProfile(Profile())
    }
}

/// On-device storage for using OdoLog without an account.
actor LocalBackend: DataBackend {
    private let url: URL = {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appending(path: "odolog-local.json")
    }()

    private var cache: Snapshot?

    func load() async throws -> Snapshot {
        if let cache { return cache }
        guard let data = try? Data(contentsOf: url) else { return Snapshot() }
        let snap = (try? JSONDecoder().decode(Snapshot.self, from: data)) ?? Snapshot()
        cache = snap
        return snap
    }

    private func write(_ snap: Snapshot) throws {
        cache = snap
        try JSONEncoder().encode(snap).write(to: url, options: .atomic)
    }

    func upsert<T: Record>(_ item: T, isNew: Bool) async throws -> T {
        var snap = try await load()
        switch item {
        case let v as Vehicle: Self.put(v, in: &snap.vehicles)
        case let r as Refuel: Self.put(r, in: &snap.refuels)
        case let m as MaintenanceLog: Self.put(m, in: &snap.maintenance)
        case let t as Trip: Self.put(t, in: &snap.trips)
        default: break
        }
        try write(snap)
        return item
    }

    private static func put<T: Record>(_ item: T, in list: inout [T]) {
        if let i = list.firstIndex(where: { $0.id == item.id }) { list[i] = item } else { list.append(item) }
    }

    func delete<T: Record>(_ type: T.Type, id: String) async throws {
        var snap = try await load()
        switch type {
        case is Vehicle.Type:
            snap.vehicles.removeAll { $0.id == id }
            snap.refuels.removeAll { $0.vehicleId == id }
            snap.maintenance.removeAll { $0.vehicleId == id }
            snap.trips.removeAll { $0.vehicleId == id }
        case is Refuel.Type: snap.refuels.removeAll { $0.id == id }
        case is MaintenanceLog.Type: snap.maintenance.removeAll { $0.id == id }
        case is Trip.Type: snap.trips.removeAll { $0.id == id }
        default: break
        }
        try write(snap)
    }

    func saveProfile(_ profile: Profile) async throws {
        var snap = try await load()
        snap.profile = profile
        try write(snap)
    }

    func wipe() async throws {
        try write(Snapshot())
    }
}
