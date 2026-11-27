import Foundation
import Testing
@testable import OdoLog

@Suite
struct MileageRollingTests {
    private let t0 = Date(timeIntervalSince1970: 1_790_000_000)

    /// Partial fills every `gap` km of `litres` each: true efficiency = gap / litres.
    private func partialFills(count: Int, gap: Double, litres: Double, startOdo: Double = 10_000) -> [MileageCalculator.Fill] {
        (0..<count).map { i in
            MileageCalculator.Fill(
                date: String(format: "2026-%02d-%02d", 1 + i / 28, 1 + i % 28),
                createdAt: t0.addingTimeInterval(Double(i) * 86_400),
                odoKm: startOdo + Double(i) * gap, litres: litres,
                amount: litres * 100, rate: 100, isFull: false
            )
        }
    }

    @Test
    func partialFillsOnlyGetRollingEstimate() {
        let result = MileageCalculator.calculate(.init(mode: .fullFill, claimedKmpl: 20, fills: partialFills(count: 20, gap: 100, litres: 6)))
        #expect(result.method == .rolling)
        #expect(abs((result.kmpl ?? 0) - 100.0 / 6) < 0.01)
        #expect((result.uncertainty ?? 1) <= MileageCalculator.rollingTargetUncertainty)
    }

    @Test
    func tooLittleHistoryShowsNothing() {
        let result = MileageCalculator.calculate(.init(mode: .fullFill, claimedKmpl: 20, fills: partialFills(count: 3, gap: 100, litres: 6)))
        #expect(result.kmpl == nil)
    }

    @Test
    func duplicateFillsAreIgnored() {
        let fills = partialFills(count: 20, gap: 100, litres: 6)
        let doubled = fills + fills.map {
            MileageCalculator.Fill(date: $0.moment.date, createdAt: $0.moment.createdAt, odoKm: $0.odoKm,
                                   litres: $0.litres, amount: $0.amount, rate: $0.rate, isFull: $0.isFull)
        }
        let once = MileageCalculator.calculate(.init(mode: .fullFill, claimedKmpl: 20, fills: fills))
        let twice = MileageCalculator.calculate(.init(mode: .fullFill, claimedKmpl: 20, fills: doubled))
        #expect(once.kmpl == twice.kmpl)
    }

    @Test
    func reserveBikeWithoutReservePointsUsesAllFuel() {
        // Every fill counts, whatever tank it went into: 50 km per 1.5 L = 33.3 km/L.
        let result = MileageCalculator.calculate(.init(mode: .reserve, claimedKmpl: 37, fills: partialFills(count: 30, gap: 50, litres: 1.5)))
        #expect(result.method == .rolling)
        #expect(abs((result.kmpl ?? 0) - 50.0 / 1.5) < 0.01)
    }

    @Test
    func exactFullTankFigureStillWins() {
        var fills = partialFills(count: 12, gap: 100, litres: 6)
        fills = fills.enumerated().map { i, f in
            MileageCalculator.Fill(date: f.moment.date, createdAt: f.moment.createdAt, odoKm: f.odoKm,
                                   litres: 8, amount: 800, rate: 100, isFull: i % 3 == 0)
        }
        let result = MileageCalculator.calculate(.init(mode: .fullFill, claimedKmpl: 20, fills: fills))
        #expect(result.method == .fullFill)
    }

    @Test
    func claimedFiguresMatchSpacingAndFuel() {
        #expect(VehicleCatalog.claimedMileage(make: "Hyundai", model: "i 20", fuel: .diesel) == 21.9)
        #expect(VehicleCatalog.claimedMileage(make: "Hero", model: "Glamour") == 63)
        #expect(VehicleCatalog.claimedMileage(make: "Royal Enfield", model: "Bullet 350") == 37)
    }

    @Test
    func vehicleIdentityIgnoresSpacing() {
        let a = Vehicle(name: "i 20", fuelType: .diesel, icon: .car, make: "Hyundai")
        let b = Vehicle(name: "Hyundai i20", fuelType: .diesel, icon: .car, make: "Hyundai")
        #expect(VehicleIdentity.mentions(a, "i20"))
        #expect(VehicleIdentity.isSame(a, b))
    }
}

@Suite
struct MileageGaugeTests {
    private let t0 = Date(timeIntervalSince1970: 1_790_000_000)

    /// Car, 45 L tank, true 15 km/L. Fills of varying size, each gauge reading the true level.
    private func fills(withLevels: Bool, every: Int = 1) -> [MileageCalculator.Fill] {
        let capacity = 45.0, kmpl = 15.0
        var level = 0.5, odo = 100_000.0
        let adds = [10.0, 20.0, 7.0, 15.0, 5.0, 18.0, 9.0, 12.0, 6.0, 14.0]
        var out: [MileageCalculator.Fill] = []
        for (i, add) in adds.enumerated() {
            let km = (level * capacity - 3) * kmpl * 0.6
            odo += km
            level -= km / kmpl / capacity
            level = min(1, level + add / capacity)
            let snapped = (level * 8).rounded() / 8
            out.append(MileageCalculator.Fill(
                date: String(format: "2026-03-%02d", i + 1), createdAt: t0.addingTimeInterval(Double(i) * 86_400),
                odoKm: odo, litres: add, amount: add * 100, rate: 100, isFull: false,
                levelAfter: withLevels && i % every == 0 ? snapped : nil, levelError: 1.0 / 16))
        }
        return out
    }

    @Test
    func noLevelsGivesSameResultAsBefore() {
        let plain = fills(withLevels: false)
        let result = MileageCalculator.calculate(.init(mode: .fullFill, claimedKmpl: 15, fills: plain, tankCapacity: 45))
        let withoutCapacity = MileageCalculator.calculate(.init(mode: .fullFill, claimedKmpl: 15, fills: plain))
        #expect(result.kmpl == withoutCapacity.kmpl)
        #expect(result.method != .gauge)
    }

    @Test
    func levelsTightenTheEstimate() {
        let result = MileageCalculator.calculate(.init(mode: .fullFill, claimedKmpl: 15, fills: fills(withLevels: true), tankCapacity: 45))
        #expect(result.method == .gauge)
        #expect(abs((result.kmpl ?? 0) - 15) < 1.5)
        #expect((result.uncertainty ?? 1) <= MileageCalculator.rollingTargetUncertainty)
    }

    @Test
    func someLevelsMissingIsFine() {
        let result = MileageCalculator.calculate(.init(mode: .fullFill, claimedKmpl: 15, fills: fills(withLevels: true, every: 3), tankCapacity: 45))
        #expect(result.kmpl != nil)
    }

    @Test
    func gaugeNeedsTankSize() {
        #expect(MileageCalculator.gaugeEstimate(.init(mode: .fullFill, claimedKmpl: 15, fills: fills(withLevels: true))) == nil)
    }
}
