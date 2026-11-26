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
