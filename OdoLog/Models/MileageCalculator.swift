import Foundation

struct MileageCalculator {
    enum Mode: Sendable {
        case reserve
        case fullFill
    }

    /// Which calculation produced the figure.
    enum Method: Equatable, Sendable {
        /// Exact: full tank to full tank.
        case fullFill
        /// Exact: reserve switch to reserve switch.
        case reserve
        /// Estimate for partial fills: distance over a recent stretch divided by all fuel
        /// bought in it except the last fill (that fuel hasn't been used yet).
        case rolling
        /// Like rolling, but both ends are fills with a gauge reading, so the tank level
        /// at the ends is known instead of assumed.
        case gauge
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
        /// Tank fraction (0…1) read off the gauge right after this fill, if logged.
        var levelAfter: Double? = nil
        /// ± fraction of a tank that reading can be off by.
        var levelError: Double = 1.0 / 16

        init(
            id: UUID = UUID(),
            date: String,
            createdAt: Date,
            odoKm: Double?,
            litres: Double,
            amount: Double = 0,
            rate: Double = 0,
            isFull: Bool,
            wasEdited: Bool = false,
            levelAfter: Double? = nil,
            levelError: Double = 1.0 / 16
        ) {
            self.levelAfter = levelAfter
            self.levelError = levelError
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

    /// A gauge reading taken between fills ("Check fuel now"): no fuel added, just the
    /// odometer and where the needle or bars sat.
    struct LevelCheck: Identifiable, Sendable {
        let id: UUID
        let moment: Moment
        let odoKm: Double
        let level: Double
        var levelError: Double = 1.0 / 16

        init(id: UUID = UUID(), date: String, createdAt: Date, odoKm: Double, level: Double, levelError: Double = 1.0 / 16) {
            self.id = id
            moment = Moment(date: date, createdAt: createdAt)
            self.odoKm = odoKm
            self.level = level
            self.levelError = levelError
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
        var tankCapacity: Double? = nil
        var levelChecks: [LevelCheck] = []

        init(
            mode: Mode,
            claimedKmpl: Double?,
            fills: [Fill],
            reservePoints: [ReservePoint] = [],
            chainBreaks: [ChainBreak] = [],
            intervalLimit: Int = 8,
            tankCapacity: Double? = nil,
            levelChecks: [LevelCheck] = []
        ) {
            self.tankCapacity = tankCapacity
            self.levelChecks = levelChecks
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
        var method: Method? = nil
        /// ± fraction for estimates (e.g. 0.08 = ±8%); nil for exact methods.
        var uncertainty: Double? = nil
        /// Kilometres the figure is based on.
        var basisKm: Double? = nil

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

    /// Rolling estimate settings.
    static let rollingMinimumKm = (car: 500.0, bike: 300.0)
    /// Grow the window until the uncertainty is at most this…
    static let rollingTargetUncertainty = 0.10
    /// …and don't show a figure less certain than this.
    static let rollingMaximumUncertainty = 0.15

    /// Drops exact repeats (same day, odometer, amount and litres), e.g. from importing
    /// the same history twice.
    static func removingDuplicates(_ fills: [Fill]) -> [Fill] {
        var seen = Set<String>()
        return fills.sorted { $0.moment < $1.moment }.filter { fill in
            let key = "\(fill.moment.date)|\(fill.odoKm ?? -1)|\(fill.amount)|\(fill.resolvedLitres)"
            return seen.insert(key).inserted
        }
    }

    static func calculate(_ input: Input) -> Result {
        let input = Input(
            mode: input.mode, claimedKmpl: input.claimedKmpl,
            fills: removingDuplicates(input.fills), reservePoints: input.reservePoints,
            chainBreaks: input.chainBreaks, intervalLimit: input.intervalLimit,
            tankCapacity: input.tankCapacity, levelChecks: input.levelChecks
        )
        let exact = exactResult(input)
        if exact.kmpl != nil { return exact }
        // Not enough full-tank or reserve stretches: use the most certain estimate.
        // Gauge readings only ever replace the plain estimate when they're more certain,
        // so not logging a level never makes the figure worse.
        let rolling = rollingEstimate(input)
        let gauge = gaugeEstimate(input)
        let pick: (kmpl: Double, uncertainty: Double, km: Double, method: Method)?
        switch (rolling, gauge) {
        case let (r?, g?): pick = g.uncertainty < r.uncertainty ? (g.kmpl, g.uncertainty, g.km, .gauge) : (r.kmpl, r.uncertainty, r.km, .rolling)
        case let (r?, nil): pick = (r.kmpl, r.uncertainty, r.km, .rolling)
        case let (nil, g?): pick = (g.kmpl, g.uncertainty, g.km, .gauge)
        case (nil, nil): pick = nil
        }
        guard let pick else { return exact }
        return Result(kmpl: pick.kmpl, validSegments: exact.validSegments, droppedSegments: exact.droppedSegments,
                      method: pick.method, uncertainty: pick.uncertainty, basisKm: pick.km)
    }

    /// Between two gauge readings (taken after a fill or with "Check fuel now"), fuel used is
    /// the fuel added after the first up to and including the second, plus the drop in
    /// level × tank size. Every extra reading gives more stretches to choose from, so the
    /// figure gets steadier the more you check.
    static func gaugeEstimate(_ input: Input) -> (kmpl: Double, uncertainty: Double, km: Double)? {
        guard let capacity = input.tankCapacity, capacity > 0 else { return nil }
        struct Point { let moment: Moment; let odo: Double; let added: Double; let level: Double?; let error: Double }
        var points = input.fills
            .filter { ($0.odoKm ?? 0) > 0 && $0.resolvedLitres > 0 && $0.resolvedLitres.isFinite }
            .map { Point(moment: $0.moment, odo: $0.odoKm ?? 0, added: $0.resolvedLitres, level: $0.levelAfter, error: $0.levelError) }
        points += input.levelChecks
            .filter { $0.odoKm > 0 && $0.level.isFinite }
            .map { Point(moment: $0.moment, odo: $0.odoKm, added: 0, level: min(max($0.level, 0), 1), error: $0.levelError) }
        points.sort { $0.moment == $1.moment ? $0.odo < $1.odo : $0.moment < $1.moment }
        guard let endIndex = points.lastIndex(where: { $0.level != nil }), let endLevel = points[endIndex].level else { return nil }
        let end = points[endIndex]
        let minKm = input.mode == .reserve ? rollingMinimumKm.bike : rollingMinimumKm.car
        var added = 0.0
        var best: (kmpl: Double, uncertainty: Double, km: Double)?
        for startIndex in stride(from: endIndex - 1, through: 0, by: -1) {
            added += points[startIndex + 1].added
            let start = points[startIndex]
            guard let startLevel = start.level else { continue }
            let km = end.odo - start.odo
            let used = added + (startLevel - endLevel) * capacity
            guard km > 0, used > 0 else { continue }
            let kmpl = km / used
            if let claimed = input.claimedKmpl, claimed > 0, kmpl < claimed * 0.4 || kmpl > claimed * 2 { continue }
            let uncertainty = (start.error + end.error) * capacity / used
            if best == nil || uncertainty < best!.uncertainty { best = (kmpl, uncertainty, km) }
            if km >= minKm, uncertainty <= rollingTargetUncertainty { break }
        }
        guard let best, best.uncertainty <= rollingMaximumUncertainty, best.km >= 100 else { return nil }
        return best
    }

    /// Distance over the most recent stretch ÷ fuel bought in it, excluding the last fill.
    /// The stretch grows backwards from the latest fill until it's long enough and the
    /// unknown tank level at its two ends (about one typical fill each) is small next to
    /// the fuel counted.
    static func rollingEstimate(_ input: Input, minimumKm: Double? = nil) -> (kmpl: Double, uncertainty: Double, km: Double)? {
        let fills = input.fills
            .filter { ($0.odoKm ?? 0) > 0 && $0.resolvedLitres > 0 && $0.resolvedLitres.isFinite }
            .sorted { $0.moment < $1.moment }
        guard fills.count >= 3, let last = fills.last, let lastOdo = last.odoKm else { return nil }
        let minKm = minimumKm ?? (input.mode == .reserve ? rollingMinimumKm.bike : rollingMinimumKm.car)
        let typical = fills.map(\.resolvedLitres).sorted()[fills.count / 2]

        var best: (kmpl: Double, uncertainty: Double, km: Double)?
        var litres = 0.0
        // Walk back from the second-to-last fill; `start` is the window's first fill.
        for startIndex in stride(from: fills.count - 2, through: 0, by: -1) {
            let start = fills[startIndex]
            litres += start.resolvedLitres
            guard let startOdo = start.odoKm else { continue }
            let km = lastOdo - startOdo
            guard km > 0, litres > 0, fills.count - startIndex >= 3 else { continue }
            let kmpl = km / litres
            let uncertainty = typical / litres
            if let claimed = input.claimedKmpl, claimed > 0, kmpl < claimed * 0.4 || kmpl > claimed * 2 { continue }
            best = (kmpl, uncertainty, km)
            if km >= minKm, uncertainty <= rollingTargetUncertainty { break }
        }
        guard let best, best.uncertainty <= rollingMaximumUncertainty, best.km >= minKm else { return nil }
        return best
    }

    private static func exactResult(_ input: Input) -> Result {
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
        return Result(kmpl: kmpl, validSegments: valid, droppedSegments: dropped,
                      method: input.mode == .reserve ? .reserve : .fullFill, basisKm: totalKm)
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
