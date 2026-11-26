import Foundation

struct MileageCalculator {
    enum Mode: Sendable {
        case reserve
        case fullFill
    }

    struct Moment: Comparable, Sendable {
        let date: String
        let createdAt: Date

        static func < (lhs: Moment, rhs: Moment) -> Bool {
            lhs.date == rhs.date ? lhs.createdAt < rhs.createdAt : lhs.date < rhs.date
        }
    }

    struct Fill: Identifiable, Sendable {
        let id: UUID
        let moment: Moment
        let odoKm: Double?
        let litres: Double
        let amount: Double
        let rate: Double
        let isFull: Bool
        let wasEdited: Bool

        init(
            id: UUID = UUID(),
            date: String,
            createdAt: Date,
            odoKm: Double?,
            litres: Double,
            amount: Double = 0,
            rate: Double = 0,
            isFull: Bool,
            wasEdited: Bool = false
        ) {
            self.id = id
            moment = Moment(date: date, createdAt: createdAt)
            self.odoKm = odoKm
            self.litres = litres
            self.amount = amount
            self.rate = rate
            self.isFull = isFull
            self.wasEdited = wasEdited
        }

        var resolvedLitres: Double {
            if litres > 0 { return litres }
            guard amount > 0, rate > 0 else { return 0 }
            return amount / rate
        }
    }

    struct ReservePoint: Identifiable, Sendable {
        let id: UUID
        let moment: Moment
        let odoKm: Double

        init(id: UUID = UUID(), date: String, createdAt: Date, odoKm: Double) {
            self.id = id
            moment = Moment(date: date, createdAt: createdAt)
            self.odoKm = odoKm
        }
    }

    struct ChainBreak: Sendable {
        let moment: Moment
        let reason: DropReason

        init(moment: Moment, reason: DropReason = .editedOrDeletedLog) {
            self.moment = moment
            self.reason = reason
        }
    }

    enum DropReason: Equatable, Sendable {
        case nonPositiveDistance
        case missingFuel
        case editedOrDeletedLog
        case reserveClearedWithoutRefuel
        case implausibleMileage(actual: Double, expectedLow: Double, expectedHigh: Double)

        var message: String {
            switch self {
            case .nonPositiveDistance:
                "Odometer did not increase."
            case .missingFuel:
                "Fuel quantity is missing."
            case .editedOrDeletedLog:
                "A fill in this stretch was edited or deleted."
            case .reserveClearedWithoutRefuel:
                "reserve cleared without a refuel"
            case .implausibleMileage(let actual, let low, let high):
                String(format: "%.1f km/L is outside the expected %.1f–%.1f range.", actual, low, high)
            }
        }
    }

    struct Segment: Identifiable, Sendable {
        let id: UUID
        let date: String
        let km: Double
        let litres: Double
        let fuelCost: Double?

        init(id: UUID = UUID(), date: String, km: Double, litres: Double, fuelCost: Double? = nil) {
            self.id = id
            self.date = date
            self.km = km
            self.litres = litres
            self.fuelCost = fuelCost
        }

        var kmpl: Double { km / litres }
    }

    struct DroppedSegment: Identifiable, Sendable {
        let id: UUID
        let segment: Segment
        let reason: DropReason

        init(segment: Segment, reason: DropReason) {
            id = segment.id
            self.segment = segment
            self.reason = reason
        }
    }

    struct Input: Sendable {
        let mode: Mode
        let claimedKmpl: Double?
        let fills: [Fill]
        let reservePoints: [ReservePoint]
        let chainBreaks: [ChainBreak]
        let intervalLimit: Int

        init(
            mode: Mode,
            claimedKmpl: Double?,
            fills: [Fill],
            reservePoints: [ReservePoint] = [],
            chainBreaks: [ChainBreak] = [],
            intervalLimit: Int = 8
        ) {
            self.mode = mode
            self.claimedKmpl = claimedKmpl
            self.fills = fills
            self.reservePoints = reservePoints
            self.chainBreaks = chainBreaks
            self.intervalLimit = max(1, intervalLimit)
        }
    }

    struct Result: Sendable {
        let kmpl: Double?
        let validSegments: [Segment]
        let droppedSegments: [DroppedSegment]

        var costPerKm: Double? {
            guard kmpl != nil else { return nil }
            return MileageCalculator.costPerKm(for: validSegments)
        }
    }

    /// Filter at the calculation boundary, even when callers provide the whole garage.
    static func calculate(
        vehicle: Vehicle, refuels: [Refuel], mode: Mode = .fullFill,
        editedIDs: Set<String> = [], reservePoints: [ReservePoint] = [],
        chainBreaks: [ChainBreak] = [], intervalLimit: Int = 8
    ) -> Result {
        let fills = refuels.filter { $0.vehicleId == vehicle.id }.map {
            Fill(id: $0.id, date: $0.refuelDate, createdAt: $0.createdAt,
                 odoKm: $0.odoKm, litres: $0.litres, amount: $0.amountInr,
                 rate: $0.ratePerLitre, isFull: $0.fullTank,
                 wasEdited: editedIDs.contains($0.id.uuidString))
        }
        return calculate(Input(mode: mode, claimedKmpl: vehicle.resolvedClaimedKmpl,
                               fills: fills, reservePoints: reservePoints,
                               chainBreaks: chainBreaks, intervalLimit: intervalLimit))
    }

    static func costPerKm(for segments: [Segment]) -> Double? {
        guard !segments.isEmpty, segments.allSatisfy({ $0.fuelCost != nil }) else { return nil }
        let km = segments.reduce(0) { $0 + $1.km }
        let cost = segments.reduce(0) { $0 + ($1.fuelCost ?? 0) }
        return km > 0 && cost > 0 ? cost / km : nil
    }

    private static func fuelCost(_ fills: [Fill]) -> Double? {
        var total = 0.0
        for fill in fills {
            let cost = fill.amount > 0 ? fill.amount : fill.resolvedLitres * fill.rate
            guard cost.isFinite, cost > 0 else { return nil }
            total += cost
        }
        return total
    }

    static func calculate(_ input: Input) -> Result {
        let candidates: [(Segment, DropReason?)]
        let minimum: Int
        switch input.mode {
        case .reserve:
            candidates = reserveCandidates(input)
            minimum = 2
        case .fullFill:
            candidates = fullFillCandidates(input)
            minimum = 3
        }

        var valid: [Segment] = []
        var dropped: [DroppedSegment] = []
        let efficiencies = candidates.compactMap { segment, reason -> Double? in
            guard reason == nil, segment.km.isFinite, segment.litres.isFinite,
                  segment.km > 0, segment.litres > 0 else { return nil }
            return segment.kmpl
        }.sorted()
        let median: Double? = efficiencies.isEmpty ? nil
            : (efficiencies[(efficiencies.count - 1) / 2] + efficiencies[efficiencies.count / 2]) / 2
        // Keep the claimed-mileage sanity check for reserve estimates.
        let reference = input.mode == .reserve ? input.claimedKmpl ?? median : median
        for (segment, dropReason) in candidates {
            if !segment.km.isFinite || segment.km <= 0 {
                dropped.append(DroppedSegment(segment: segment, reason: .nonPositiveDistance))
            } else if !segment.litres.isFinite || segment.litres <= 0 {
                dropped.append(DroppedSegment(segment: segment, reason: .missingFuel))
            } else if let dropReason {
                dropped.append(DroppedSegment(segment: segment, reason: dropReason))
            } else if let claimed = reference, claimed > 0,
                      segment.kmpl < claimed * 0.4 || segment.kmpl > claimed * 2 {
                dropped.append(DroppedSegment(
                    segment: segment,
                    reason: .implausibleMileage(
                        actual: segment.kmpl,
                        expectedLow: claimed * 0.4,
                        expectedHigh: claimed * 2
                    )
                ))
            } else {
                valid.append(segment)
            }
        }

        valid = Array(valid.suffix(input.intervalLimit))
        guard valid.count >= minimum else {
            return Result(kmpl: nil, validSegments: valid, droppedSegments: dropped)
        }
        let totalKm = valid.reduce(0) { $0 + $1.km }
        let totalLitres = valid.reduce(0) { $0 + $1.litres }
        let kmpl = totalKm > 0 && totalLitres > 0 ? totalKm / totalLitres : nil
        return Result(kmpl: kmpl, validSegments: valid, droppedSegments: dropped)
    }

    private static func reserveCandidates(_ input: Input) -> [(Segment, DropReason?)] {
        let points = input.reservePoints.sorted { $0.moment < $1.moment }
        guard points.count >= 2 else { return [] }
        let fills = input.fills.sorted { $0.moment < $1.moment }

        return (1..<points.count).map { index in
            let start = points[index - 1]
            let end = points[index]
            let included = fills.filter { $0.moment > start.moment && $0.moment <= end.moment }
            let litres = included.reduce(0) { $0 + $1.resolvedLitres }
            let chainBreak = input.chainBreaks.first { $0.moment > start.moment && $0.moment <= end.moment }
            let reason: DropReason? = included.contains { $0.resolvedLitres <= 0 }
                ? .missingFuel
                : included.contains(where: \.wasEdited)
                ? .editedOrDeletedLog
                : chainBreak?.reason
            return (Segment(date: end.moment.date, km: end.odoKm - start.odoKm, litres: litres, fuelCost: fuelCost(included)), reason)
        }
    }

    private static func fullFillCandidates(_ input: Input) -> [(Segment, DropReason?)] {
        let fills = input.fills.sorted { $0.moment < $1.moment }
        let endpoints = fills.filter(\.isFull)
        guard endpoints.count >= 2 else { return [] }

        return (1..<endpoints.count).map { index in
            let start = endpoints[index - 1]
            let end = endpoints[index]
            let included = fills.filter { $0.moment > start.moment && $0.moment <= end.moment }
            let litres = included.reduce(0) { $0 + $1.resolvedLitres }
            let chainBreak = input.chainBreaks.first { $0.moment > start.moment && $0.moment <= end.moment }
            let reason: DropReason? = included.contains { !$0.resolvedLitres.isFinite || $0.resolvedLitres <= 0 }
                ? .missingFuel
                : included.contains(where: \.wasEdited)
                ? .editedOrDeletedLog
                : chainBreak?.reason
            return (
                Segment(date: end.moment.date, km: (end.odoKm != nil && start.odoKm != nil ? (end.odoKm ?? 0) - (start.odoKm ?? 0) : 0), litres: litres, fuelCost: fuelCost(included)),
                reason
            )
        }
    }
}
