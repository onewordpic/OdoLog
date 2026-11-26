import SwiftUI

/// A refuel, service or trip shown in a combined timeline.
struct ActivityItem: Identifiable {
    enum Kind { case refuel(Refuel), service(MaintenanceLog), trip(Trip) }
    let kind: Kind
    let day: String
    let created: String

    var id: String {
        switch kind {
        case .refuel(let r): "r-\(r.id)"
        case .service(let m): "m-\(m.id)"
        case .trip(let t): "t-\(t.id)"
        }
    }

    static func recent(store: AppStore, vehicleId: String, limit: Int) -> [ActivityItem] {
        let items = store.refuels(for: vehicleId).map { ActivityItem(kind: .refuel($0), day: $0.refuelDate, created: $0.createdAt) }
            + store.maintenance(for: vehicleId).map { ActivityItem(kind: .service($0), day: $0.serviceDate, created: $0.createdAt) }
            + store.trips(for: vehicleId).map { ActivityItem(kind: .trip($0), day: $0.tripDate, created: $0.createdAt) }
        return Array(items.sorted { ($0.day, $0.created) > ($1.day, $1.created) }.prefix(limit))
    }
}

struct ActivityRow: View {
    let item: ActivityItem
    @Environment(AppStore.self) private var store

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.subheadline)
                .foregroundStyle(tint)
                .frame(width: 36, height: 36)
                .background(Theme.cardRaised, in: .circle)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.medium)).lineLimit(1)
                Text(subtitle).font(.caption).foregroundStyle(Theme.secondaryText).lineLimit(1)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(amount).font(.subheadline.weight(.semibold)).monospacedDigit()
                Text(Fmt.day(item.day)).font(.caption).foregroundStyle(Theme.tertiaryText)
            }
        }
        .padding(10)
        .contentShape(.rect)
    }

    private var symbol: String {
        switch item.kind {
        case .refuel: "fuelpump.fill"
        case .service: "wrench.and.screwdriver.fill"
        case .trip: "road.lanes"
        }
    }

    private var tint: Color {
        switch item.kind {
        case .refuel: Theme.lime
        case .service: Theme.amber
        case .trip: Color(red: 0.55, green: 0.75, blue: 1)
        }
    }

    private var title: String {
        switch item.kind {
        case .refuel(let r):
            let unit = store.vehicle(r.vehicleId)?.fuelType.unit ?? "L"
            return "\(Fmt.num(MileageEngine.litres(r), decimals: 2)) \(unit)" + (r.fullTank ? " · Full" : "")
        case .service(let m): return m.serviceType
        case .trip(let t): return t.purpose?.isEmpty == false ? t.purpose! : "Trip"
        }
    }

    private var subtitle: String {
        switch item.kind {
        case .refuel(let r):
            return [r.odoKm.map { Fmt.km($0) }, r.fuelBrand, "\(Fmt.inr(r.ratePerLitre, decimals: 2))/\(store.vehicle(r.vehicleId)?.fuelType.unit ?? "L")"]
                .compactMap { $0 }.joined(separator: " · ")
        case .service(let m):
            return [m.odoKm.map { Fmt.km($0) }, m.condition].compactMap { $0 }.joined(separator: " · ").ifEmpty("Service")
        case .trip(let t):
            return [t.distanceKm.map { Fmt.km($0) }, t.notes?.components(separatedBy: "\n").first].compactMap { $0 }.joined(separator: " · ").ifEmpty("—")
        }
    }

    private var amount: String {
        switch item.kind {
        case .refuel(let r): Fmt.inr(r.amountInr)
        case .service(let m): m.costInr.map { Fmt.inr($0) } ?? ""
        case .trip(let t): (t.tollsInr ?? 0) > 0 ? Fmt.inr(t.tollsInr) : ""
        }
    }
}

extension String {
    func ifEmpty(_ fallback: String) -> String { isEmpty ? fallback : self }
}
