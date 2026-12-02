import Foundation
import Observation

/// Pushes each vehicle's latest fill, spend and distance-to-empty to a Home Assistant
/// webhook whenever the numbers change. Off until a webhook URL is saved in Advanced settings.
@MainActor @Observable
final class HomeAssistantSync {
    static let shared = HomeAssistantSync()

    private static let urlKey = "odolog.ha.webhookURL"
    private static let enabledKey = "odolog.ha.enabled"

    var webhookURL: String {
        didSet { defaults.set(webhookURL.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Self.urlKey); lastSentBody = nil }
    }
    var isEnabled: Bool {
        didSet { defaults.set(isEnabled, forKey: Self.enabledKey); lastSentBody = nil }
    }
    private(set) var lastResult: String?
    private(set) var lastSentAt: Date?

    private let defaults: UserDefaults
    private var pending: Task<Void, Never>?
    /// Skips posting when nothing changed since the last successful send.
    private var lastSentBody: Data?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        webhookURL = defaults.string(forKey: Self.urlKey) ?? ""
        isEnabled = defaults.bool(forKey: Self.enabledKey)
    }

    private var endpoint: URL? {
        guard let url = URL(string: webhookURL.trimmingCharacters(in: .whitespacesAndNewlines)),
              let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http",
              url.host != nil else { return nil }
        return url
    }

    /// Coalesces bursts of changes (refresh + recompute) into one post.
    func schedule(from store: OdoLogStore) {
        guard isEnabled, endpoint != nil else { return }
        pending?.cancel()
        pending = Task { [weak self, weak store] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled, let self, let store else { return }
            await self.send(from: store, force: false)
        }
    }

    /// Sends now, even if unchanged. Used by the "Send now" button.
    func sendNow(from store: OdoLogStore) async {
        await send(from: store, force: true)
    }

    private func send(from store: OdoLogStore, force: Bool) async {
        guard let endpoint else {
            lastResult = "Enter a valid webhook URL."
            return
        }
        let payload = Self.payload(from: store)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let comparable = try? encoder.encode(payload.withoutTimestamp) else { return }
        if !force, comparable == lastSentBody { return }
        guard let body = try? encoder.encode(payload) else { return }

        var request = URLRequest(url: endpoint, timeoutInterval: 15)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = body
        do {
            let (_, response) = try await URLSession.shared.data(for: request)
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            if (200..<300).contains(code) {
                lastSentBody = comparable
                lastSentAt = .now
                lastResult = "Sent \(payload.vehicles.count) vehicle\(payload.vehicles.count == 1 ? "" : "s")."
            } else {
                lastResult = "Home Assistant answered HTTP \(code)."
            }
        } catch {
            lastResult = error.localizedDescription
        }
    }

    // MARK: Payload

    nonisolated struct Payload: Encodable {
        var source = "odolog"
        var sentAt: String?
        var featured: String?
        var vehicles: [String: VehicleStats]

        var withoutTimestamp: Payload { var copy = self; copy.sentAt = nil; return copy }

        enum CodingKeys: String, CodingKey {
            case source, featured, vehicles
            case sentAt = "sent_at"
        }
    }

    nonisolated struct LastRefuel: Encodable {
        var date: String
        var amountInr: Double
        var litres: Double
        var ratePerLitre: Double
        var odoKm: Double?
        var fullTank: Bool
        var brand: String?

        enum CodingKeys: String, CodingKey {
            case date, litres, brand
            case amountInr = "amount_inr"
            case ratePerLitre = "rate_per_litre"
            case odoKm = "odo_km"
            case fullTank = "full_tank"
        }
    }

    nonisolated struct VehicleStats: Encodable {
        var id: String
        var name: String
        var fuelType: String
        var odoKm: Double?
        var lastRefuel: LastRefuel?
        var refuelCount: Int
        var spendThisMonthInr: Double
        var spendLastMonthInr: Double
        var spendTotalInr: Double
        var kmpl: Double?
        var kmplEstimated: Bool?
        var toEmptyKm: Double?
        var fuelLeftL: Double?
        var tankPercent: Double?
        var fullRangeKm: Double?
        var refuelByOdoKm: Double?
        var rangeFromGauge: Bool?
        var reserveActive: Bool?
        var reserveKmLeft: Double?
        var reserveStatus: String?

        enum CodingKeys: String, CodingKey {
            case id, name, kmpl
            case fuelType = "fuel_type"
            case odoKm = "odo_km"
            case lastRefuel = "last_refuel"
            case refuelCount = "refuel_count"
            case spendThisMonthInr = "spend_this_month_inr"
            case spendLastMonthInr = "spend_last_month_inr"
            case spendTotalInr = "spend_total_inr"
            case kmplEstimated = "kmpl_estimated"
            case toEmptyKm = "to_empty_km"
            case fuelLeftL = "fuel_left_l"
            case tankPercent = "tank_percent"
            case fullRangeKm = "full_range_km"
            case refuelByOdoKm = "refuel_by_odo_km"
            case rangeFromGauge = "range_from_gauge"
            case reserveActive = "reserve_active"
            case reserveKmLeft = "reserve_km_left"
            case reserveStatus = "reserve_status"
        }
    }

    /// Stable key for HA templates: "Hyundai i20" → "hyundai_i20".
    static func slug(_ name: String) -> String {
        let lowered = name.lowercased().map { $0.isLetter || $0.isNumber ? $0 : "_" }
        let collapsed = String(lowered).split(separator: "_", omittingEmptySubsequences: true).joined(separator: "_")
        return collapsed.isEmpty ? "vehicle" : collapsed
    }

    private static func round(_ value: Double?, _ places: Int = 1) -> Double? {
        guard let value, value.isFinite else { return nil }
        let factor = pow(10, Double(places))
        return (value * factor).rounded() / factor
    }

    static func payload(from store: OdoLogStore, now: Date = .now) -> Payload {
        let calendar = Calendar(identifier: .gregorian)
        let thisMonth = String(Format.ymd(now).prefix(7))
        let lastMonth = calendar.date(byAdding: .month, value: -1, to: now).map { String(Format.ymd($0).prefix(7)) } ?? ""

        var vehicles: [String: VehicleStats] = [:]
        for vehicle in store.vehicles {
            let fills = store.refuels(for: vehicle.id)
            let last = fills.first
            let range = store.range(for: vehicle)
            let reserve = store.reserveRange(for: vehicle)
            let measured = store.kmpl(for: vehicle.id)
            var stats = VehicleStats(
                id: vehicle.id.uuidString,
                name: vehicle.displayName,
                fuelType: vehicle.fuelType.rawValue,
                odoKm: store.lastOdo(for: vehicle.id),
                lastRefuel: last.map {
                    LastRefuel(date: $0.refuelDate, amountInr: $0.amountInr, litres: $0.litres,
                               ratePerLitre: $0.ratePerLitre, odoKm: $0.odoKm, fullTank: $0.fullTank,
                               brand: $0.fuelBrand)
                },
                refuelCount: fills.count,
                spendThisMonthInr: fills.filter { $0.refuelDate.hasPrefix(thisMonth) }.reduce(0) { $0 + $1.amountInr },
                spendLastMonthInr: fills.filter { $0.refuelDate.hasPrefix(lastMonth) }.reduce(0) { $0 + $1.amountInr },
                spendTotalInr: store.spend(for: vehicle.id),
                kmpl: round(range?.kmPerL ?? measured ?? store.effectiveKmpl(for: vehicle), 2),
                kmplEstimated: range?.estimated ?? (measured == nil)
            )
            if let range {
                stats.toEmptyKm = round(range.kmLeft, 0)
                stats.fuelLeftL = round(range.litresLeft, 1)
                stats.fullRangeKm = round(range.fullRangeKm, 0)
                stats.tankPercent = range.fullRangeKm > 0 ? round(min(100, range.kmLeft / range.fullRangeKm * 100), 0) : nil
                stats.refuelByOdoKm = round(range.nextOdo, 0)
                stats.rangeFromGauge = range.checkedAt != nil
            }
            if let reserve {
                stats.reserveActive = reserve.isActive
                stats.reserveKmLeft = round(reserve.kmLeft, 0)
                stats.reserveStatus = switch reserve.status {
                case .ok: "ok"
                case .refuelSoon: "refuel_soon"
                case .critical: "critical"
                }
            }
            var key = slug(vehicle.displayName)
            if vehicles[key] != nil { key += "_" + vehicle.id.uuidString.prefix(4).lowercased() }
            vehicles[key] = stats
        }
        let featuredKey = store.featured.flatMap { f in vehicles.first { $0.value.id == f.id.uuidString }?.key }
        return Payload(sentAt: ISO8601DateFormatter().string(from: now), featured: featuredKey, vehicles: vehicles)
    }
}
