import Foundation

/// Port of the web app's `computeSummary`: mileage comes from full-tank to
/// full-tank segments, falling back to any two odometer readings.
struct MileageSegment: Identifiable, Hashable {
    var id: String { refuelId }
    let refuelId: String
    let date: Date
    let fromOdo: Double
    let toOdo: Double
    let km: Double
    let litres: Double
    let spend: Double
    var kmPerUnit: Double { km / litres }
    var costPerKm: Double { spend / km }
}

struct VehicleSummary {
    var totalSpend: Double = 0
    var totalLitres: Double = 0
    var refuelCount = 0
    var latestOdo: Double?
    var segments: [MileageSegment] = []
    var kmPerUnit: Double?
    var costPerKm: Double?
    var usesFullTankMethod = false
    var hint: String?

    /// Segment ids whose efficiency looks off compared with the median.
    var outliers: Set<String> {
        let sorted = segments.map(\.kmPerUnit).sorted()
        guard sorted.count >= 3 else { return [] }
        let median = sorted[sorted.count / 2]
        return Set(segments.filter { $0.kmPerUnit < median * 0.6 || $0.kmPerUnit > median * 1.6 }.map(\.id))
    }
}

enum MileageEngine {
    private struct Ordered { let r: Refuel; let index: Int }

    static func litres(_ r: Refuel) -> Double {
        if r.litres > 0 { return r.litres }
        return r.amountInr > 0 && r.ratePerLitre > 0 ? r.amountInr / r.ratePerLitre : 0
    }

    private static func hasFuel(_ r: Refuel) -> Bool { r.amountInr > 0 && litres(r) > 0 }

    static func summarize(_ refuels: [Refuel], extraOdo: [Double] = []) -> VehicleSummary {
        var s = VehicleSummary()
        s.totalSpend = refuels.reduce(0) { $0 + $1.amountInr }
        s.totalLitres = refuels.reduce(0) { $0 + litres($1) }
        s.refuelCount = refuels.count

        let asc = refuels.sorted {
            $0.refuelDate == $1.refuelDate ? $0.createdAt < $1.createdAt : $0.refuelDate < $1.refuelDate
        }.enumerated().map { Ordered(r: $0.element, index: $0.offset) }

        let odos = asc.compactMap(\.r.odoKm) + extraOdo
        s.latestOdo = odos.max()

        func segment(_ prev: Ordered, _ cur: Ordered, fuel: [Ordered]) -> MileageSegment? {
            guard let from = prev.r.odoKm, let to = cur.r.odoKm, to > from else { return nil }
            let l = fuel.reduce(0) { $0 + litres($1.r) }
            let spend = fuel.reduce(0) { $0 + $1.r.amountInr }
            guard l > 0, spend > 0 else { return nil }
            return MileageSegment(refuelId: cur.r.id, date: ISODate.date(cur.r.refuelDate) ?? .now,
                                  fromOdo: from, toOdo: to, km: to - from, litres: l, spend: spend)
        }

        let fulls = asc.filter { $0.r.fullTank && $0.r.odoKm != nil }
        var fullSegments: [MileageSegment] = []
        if fulls.count > 1 {
            for i in 1..<fulls.count {
                let prev = fulls[i - 1], cur = fulls[i]
                let fuel = asc.filter { $0.index > prev.index && $0.index <= cur.index }
                if let seg = segment(prev, cur, fuel: fuel) { fullSegments.append(seg) }
            }
        }

        let withOdo = asc.filter { $0.r.odoKm != nil }
        var odoSegments: [MileageSegment] = []
        if withOdo.count > 1 {
            for i in 1..<withOdo.count {
                let prev = withOdo[i - 1], cur = withOdo[i]
                let between = asc.filter { $0.index > prev.index && $0.index < cur.index && hasFuel($0.r) }
                let fuel = !between.isEmpty ? between : hasFuel(prev.r) ? [prev] : hasFuel(cur.r) ? [cur] : []
                if let seg = segment(prev, cur, fuel: fuel) { odoSegments.append(seg) }
            }
        }

        s.usesFullTankMethod = !fullSegments.isEmpty
        s.segments = fullSegments.isEmpty ? odoSegments : fullSegments
        let km = s.segments.reduce(0) { $0 + $1.km }
        let l = s.segments.reduce(0) { $0 + $1.litres }
        let spend = s.segments.reduce(0) { $0 + $1.spend }
        if km > 0, l > 0 { s.kmPerUnit = km / l; s.costPerKm = spend / km }

        if refuels.isEmpty {
            s.hint = "Log your first refuel to start tracking."
        } else if withOdo.count < 2 {
            s.hint = "Add the odometer reading on your next refuel to calculate mileage."
        }
        return s
    }
}
