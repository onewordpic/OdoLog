import Foundation

/// A row that lives in one Supabase table and in the on-device store.
protocol Record: Codable, Identifiable, Hashable, Sendable where ID == String {
    static var table: String { get }
    var id: String { get }
    var userId: String? { get set }
    /// Every column name, so updates can send explicit nulls.
    static var columns: [String] { get }
}

enum FuelType: String, Codable, CaseIterable, Identifiable, Sendable {
    case petrol, diesel, cng, electric
    var id: String { rawValue }
    var label: String {
        switch self {
        case .petrol: "Petrol"
        case .diesel: "Diesel"
        case .cng: "CNG"
        case .electric: "Electric"
        }
    }
    /// Unit used for the refuel quantity.
    var unit: String {
        switch self {
        case .petrol, .diesel: "L"
        case .cng: "kg"
        case .electric: "kWh"
        }
    }
    var efficiencyUnit: String { "km/\(unit)" }
}

enum VehicleKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case car, bike, scooter
    var id: String { rawValue }
    var label: String { rawValue.capitalized }
    var symbol: String {
        switch self {
        case .car: "car.side.fill"
        case .bike: "motorcycle.fill"
        case .scooter: "scooter"
        }
    }
}

struct Vehicle: Record {
    static var columns: [String] { CodingKeys.allCases.map(\.rawValue) }
    static let table = "vehicles"
    var id: String = UUID().uuidString.lowercased()
    var userId: String?
    var name: String
    var fuelType: FuelType = .petrol
    var icon: String = VehicleKind.car.rawValue
    var make: String?
    var modelYear: Int?
    var regNumber: String?
    var imageUrl: String?
    var insuranceExpiry: String?
    var pucExpiry: String?
    var purchaseDate: String?
    var purchasePriceInr: Double?
    var isGuest: Bool = false
    var ownerName: String?
    var createdAt: String = ISODate.timestamp(Date())

    var kind: VehicleKind {
        get { VehicleKind(rawValue: icon) ?? .car }
        set { icon = newValue.rawValue }
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case id, name, icon, make
        case userId = "user_id", fuelType = "fuel_type", modelYear = "model_year"
        case regNumber = "reg_number", imageUrl = "image_url"
        case insuranceExpiry = "insurance_expiry", pucExpiry = "puc_expiry"
        case purchaseDate = "purchase_date", purchasePriceInr = "purchase_price_inr"
        case isGuest = "is_guest", ownerName = "owner_name", createdAt = "created_at"
    }
}

enum FuelSubtype: String, Codable, CaseIterable, Identifiable, Sendable {
    case normal, e20, xp95, xp100
    var id: String { rawValue }
    var label: String {
        switch self {
        case .normal: "Regular"
        case .e20: "E20"
        case .xp95: "Premium 95"
        case .xp100: "Premium 100"
        }
    }
}

struct Refuel: Record {
    static var columns: [String] { CodingKeys.allCases.map(\.rawValue) }
    static let table = "refuels"
    var id: String = UUID().uuidString.lowercased()
    var userId: String?
    var vehicleId: String
    var refuelDate: String = ISODate.day(Date())
    var amountInr: Double
    var ratePerLitre: Double
    var litres: Double
    var odoKm: Double?
    var fullTank: Bool = true
    var notes: String?
    var fuelSubtype: FuelSubtype?
    var fuelBrand: String?
    var createdAt: String = ISODate.timestamp(Date())

    enum CodingKeys: String, CodingKey, CaseIterable {
        case id, litres, notes
        case userId = "user_id", vehicleId = "vehicle_id", refuelDate = "refuel_date"
        case amountInr = "amount_inr", ratePerLitre = "rate_per_litre", odoKm = "odo_km"
        case fullTank = "full_tank", fuelSubtype = "fuel_subtype", fuelBrand = "fuel_brand"
        case createdAt = "created_at"
    }
}

struct MaintenanceLog: Record {
    static var columns: [String] { CodingKeys.allCases.map(\.rawValue) }
    static let table = "maintenance_logs"
    var id: String = UUID().uuidString.lowercased()
    var userId: String?
    var vehicleId: String
    var serviceDate: String = ISODate.day(Date())
    var serviceType: String
    var odoKm: Double?
    var costInr: Double?
    var notes: String?
    var condition: String?
    var nextServiceOdoKm: Double?
    var nextServiceDate: String?
    var createdAt: String = ISODate.timestamp(Date())

    enum CodingKeys: String, CodingKey, CaseIterable {
        case id, notes, condition
        case userId = "user_id", vehicleId = "vehicle_id", serviceDate = "service_date"
        case serviceType = "service_type", odoKm = "odo_km", costInr = "cost_inr"
        case nextServiceOdoKm = "next_service_odo_km", nextServiceDate = "next_service_date"
        case createdAt = "created_at"
    }
}

struct Trip: Record {
    static var columns: [String] { CodingKeys.allCases.map(\.rawValue) }
    static let table = "trips"
    var id: String = UUID().uuidString.lowercased()
    var userId: String?
    var vehicleId: String
    var startOdoKm: Double?
    var endOdoKm: Double?
    var purpose: String?
    var tollsInr: Double?
    var notes: String?
    var tripDate: String = ISODate.day(Date())
    var createdAt: String = ISODate.timestamp(Date())

    var distanceKm: Double? {
        guard let s = startOdoKm, let e = endOdoKm, e >= s else { return nil }
        return e - s
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case id, purpose, notes
        case userId = "user_id", vehicleId = "vehicle_id", startOdoKm = "start_odo_km"
        case endOdoKm = "end_odo_km", tollsInr = "tolls_inr", tripDate = "trip_date"
        case createdAt = "created_at"
    }
}

struct Profile: Codable, Hashable, Sendable {
    var displayName: String = ""
    var defaultCity: String = "delhi"

    enum CodingKeys: String, CodingKey {
        case displayName = "display_name", defaultCity = "default_city"
    }
}

extension Profile {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        displayName = try c.decodeIfPresent(String.self, forKey: .displayName) ?? ""
        defaultCity = try c.decodeIfPresent(String.self, forKey: .defaultCity) ?? "delhi"
    }
}

/// Everything the app shows, loaded in one go.
struct Snapshot: Codable, Sendable {
    var vehicles: [Vehicle] = []
    var refuels: [Refuel] = []
    var maintenance: [MaintenanceLog] = []
    var trips: [Trip] = []
    var profile = Profile()
}

// MARK: - Dates

/// Supabase stores `date` columns as yyyy-MM-dd and timestamps as ISO 8601.
enum ISODate {
    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    static func day(_ date: Date) -> String { dayFormatter.string(from: date) }

    static func date(_ day: String?) -> Date? {
        guard let day, !day.isEmpty else { return nil }
        return dayFormatter.date(from: String(day.prefix(10)))
    }

    static func timestamp(_ date: Date) -> String {
        date.formatted(.iso8601)
    }
}
