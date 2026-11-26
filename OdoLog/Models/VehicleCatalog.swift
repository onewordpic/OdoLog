import Foundation

nonisolated struct VehicleCatalogEntry: Identifiable, Hashable {
    let make: String
    let model: String
    let kind: VehicleIconKind
    let fuel: FuelType
    var id: String { "\(make)|\(model)|\(kind.rawValue)" }
    var title: String { "\(make) \(model)" }
}

nonisolated enum VehicleCatalog {
    static let entries: [VehicleCatalogEntry] = [
        // Cars
        .init(make: "Maruti Suzuki", model: "Swift", kind: .car, fuel: .petrol), .init(make: "Maruti Suzuki", model: "Baleno", kind: .car, fuel: .petrol), .init(make: "Maruti Suzuki", model: "Wagon R", kind: .car, fuel: .cng), .init(make: "Maruti Suzuki", model: "Brezza", kind: .car, fuel: .petrol), .init(make: "Maruti Suzuki", model: "Ertiga", kind: .car, fuel: .cng),
        .init(make: "Hyundai", model: "i20", kind: .car, fuel: .petrol), .init(make: "Hyundai", model: "Creta", kind: .car, fuel: .petrol), .init(make: "Hyundai", model: "Venue", kind: .car, fuel: .petrol), .init(make: "Hyundai", model: "Verna", kind: .car, fuel: .petrol), .init(make: "Hyundai", model: "Exter", kind: .car, fuel: .cng),
        .init(make: "Tata", model: "Nexon", kind: .car, fuel: .petrol), .init(make: "Tata", model: "Punch", kind: .car, fuel: .cng), .init(make: "Tata", model: "Harrier", kind: .car, fuel: .diesel), .init(make: "Tata", model: "Safari", kind: .car, fuel: .diesel), .init(make: "Tata", model: "Tiago", kind: .car, fuel: .cng),
        .init(make: "Mahindra", model: "Thar", kind: .car, fuel: .diesel), .init(make: "Mahindra", model: "XUV700", kind: .car, fuel: .diesel), .init(make: "Mahindra", model: "Scorpio N", kind: .car, fuel: .diesel), .init(make: "Kia", model: "Seltos", kind: .car, fuel: .petrol), .init(make: "Kia", model: "Sonet", kind: .car, fuel: .diesel),
        .init(make: "Honda", model: "City", kind: .car, fuel: .petrol), .init(make: "Honda", model: "Amaze", kind: .car, fuel: .petrol), .init(make: "Toyota", model: "Innova Crysta", kind: .car, fuel: .diesel), .init(make: "Toyota", model: "Fortuner", kind: .car, fuel: .diesel), .init(make: "Volkswagen", model: "Virtus", kind: .car, fuel: .petrol),
        // Motorbikes
        .init(make: "Royal Enfield", model: "Classic 350", kind: .bike, fuel: .petrol), .init(make: "Royal Enfield", model: "Bullet 350", kind: .bike, fuel: .petrol), .init(make: "Royal Enfield", model: "Hunter 350", kind: .bike, fuel: .petrol), .init(make: "Royal Enfield", model: "Meteor 350", kind: .bike, fuel: .petrol), .init(make: "Bajaj", model: "Pulsar NS200", kind: .bike, fuel: .petrol), .init(make: "Bajaj", model: "Pulsar 150", kind: .bike, fuel: .petrol),
        .init(make: "Hero", model: "Splendor Plus", kind: .bike, fuel: .petrol), .init(make: "Hero", model: "HF Deluxe", kind: .bike, fuel: .petrol), .init(make: "Honda", model: "Shine 125", kind: .bike, fuel: .petrol), .init(make: "Honda", model: "SP 125", kind: .bike, fuel: .petrol), .init(make: "TVS", model: "Apache RTR 160", kind: .bike, fuel: .petrol), .init(make: "TVS", model: "Raider 125", kind: .bike, fuel: .petrol), .init(make: "Yamaha", model: "MT-15", kind: .bike, fuel: .petrol), .init(make: "KTM", model: "Duke 200", kind: .bike, fuel: .petrol),
        // Petrol scooters
        .init(make: "Honda", model: "Activa 6G", kind: .scooter, fuel: .petrol), .init(make: "Honda", model: "Dio", kind: .scooter, fuel: .petrol), .init(make: "TVS", model: "Jupiter 125", kind: .scooter, fuel: .petrol), .init(make: "TVS", model: "Ntorq 125", kind: .scooter, fuel: .petrol), .init(make: "Suzuki", model: "Access 125", kind: .scooter, fuel: .petrol), .init(make: "Suzuki", model: "Burgman Street", kind: .scooter, fuel: .petrol), .init(make: "Yamaha", model: "Fascino 125", kind: .scooter, fuel: .petrol), .init(make: "Hero", model: "Pleasure Plus", kind: .scooter, fuel: .petrol), .init(make: "Aprilia", model: "SR 160", kind: .scooter, fuel: .petrol),
    ]

    static func search(_ query: String, kind: VehicleIconKind) -> [VehicleCatalogEntry] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard q.count >= 2 else { return [] }
        return entries.filter { $0.kind == kind && $0.title.lowercased().contains(q) }.prefix(8).map { $0 }
    }

    /// Company (ARAI) claimed km/L. Keys ignore case and spacing ("i 20" = "i20").
    /// `fuel` picks the right figure where petrol and diesel versions differ.
    static func claimedMileage(make: String?, model: String?, fuel: FuelType? = nil) -> Double? {
        let makeKey = VehicleIdentity.squash(make)
        var modelKey = VehicleIdentity.squash(model)
        if !makeKey.isEmpty, modelKey.hasPrefix(makeKey), modelKey.count > makeKey.count {
            modelKey = String(modelKey.dropFirst(makeKey.count))
        }
        // Hyundai i20 (2012–14): 1.4 CRDi diesel is rated 21.9 km/L by ARAI.
        if modelKey == "i20", fuel == .diesel { return 21.9 }
        let table: [String: Double] = [
            "marutisuzuki|swift": 22.4, "marutisuzuki|baleno": 22.3, "marutisuzuki|wagonr": 24.4,
            "hyundai|creta": 17.7, "hyundai|i20": 20.0, "tata|nexon": 17.4, "tata|punch": 18.8,
            "mahindra|thar": 15.2, "honda|city": 17.8, "royalenfield|classic350": 41.0,
            "royalenfield|hunter350": 36.2, "royalenfield|bullet350": 37.0,
            "hero|splendorplus": 80.6, "hero|glamour": 63.0, "honda|shine125": 55.0,
            "honda|sp125": 65.0, "tvs|apachertr160": 45.0, "yamaha|mt15": 56.9,
            "honda|activa6g": 50.0, "tvs|jupiter125": 50.0, "suzuki|access125": 45.0,
        ]
        if let exact = table["\(makeKey)|\(modelKey)"] { return exact }
        // Make missing or spelled differently: match on the model alone when it's unique.
        let byModel = table.filter { $0.key.hasSuffix("|\(modelKey)") }
        return !modelKey.isEmpty && byModel.count == 1 ? byModel.first?.value : nil
    }

    static func reserveLitres(make: String?, model: String?) -> Double? {
        let key = "\((make ?? "").lowercased())|\((model ?? "").lowercased())"
        return [
            "royal enfield|bullet 350": 2.0
        ][key]
    }
}
