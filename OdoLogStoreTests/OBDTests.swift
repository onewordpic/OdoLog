import Foundation
import Testing
@testable import OdoLog

@Suite
struct GearEstimatorTests {
    /// km/h per 1000 rpm for a typical five/six-speed hatchback.
    private let ratios: [Double] = [8, 14.5, 22, 30, 38]

    private func trained() -> GearEstimator {
        var g = GearEstimator()
        for (i, r) in ratios.enumerated() {
            for k in 0..<40 {
                let rpm = 1500 + Double(k * 20 + i * 7)
                g.learn(speed: r * rpm / 1000, rpm: rpm, throttle: 25)
            }
        }
        return g
    }

    @Test
    func learnsOneBandPerGear() {
        #expect(trained().learnedGearCount == ratios.count)
    }

    @Test
    func identifiesEachGear() {
        let g = trained()
        for (i, r) in ratios.enumerated() {
            #expect(g.gear(speed: r * 2.2, rpm: 2200) == String(i + 1))
        }
    }

    @Test
    func idleWhileStoppedIsNeutral() {
        #expect(trained().gear(speed: 0, rpm: 800) == "N")
    }

    @Test
    func unmatchedRatioIsUnknownNotNeutral() {
        // 40 km/h at 850 rpm matches no gear (clutch in or coasting): unknown, not "N".
        #expect(trained().gear(speed: 40, rpm: 850) == nil)
    }

    @Test
    func lowRPMInGearStillCounts() {
        // Diesel lugging in 2nd at ~1000 rpm is still 2nd.
        #expect(trained().gear(speed: 14.5, rpm: 1000) == "2")
    }

    @Test
    func topGearLearnedFirstIsStillTopGear() {
        // Cruising teaches 5th before any other gear; it must not be shown as "1".
        var g = GearEstimator()
        for k in 0..<40 { g.learn(speed: 38 * (1.6 + Double(k) * 0.01), rpm: 1600 + Double(k * 10), throttle: 20) }
        #expect(g.gear(speed: 62, rpm: 1632) == "5")
    }

    @Test
    func unknownUntilEnoughSamples() {
        var g = GearEstimator()
        for _ in 0..<5 { g.learn(speed: 30, rpm: 2000, throttle: 20) }
        #expect(g.gear(speed: 30, rpm: 2000) == nil)
    }
}

@Suite
struct ELM327ParsingTests {
    @Test
    func decodesRPM() {
        let bytes = ELM327.payload("41 0C 1A F8\r", mode: 0x41, pid: 0x0C)
        #expect(bytes.flatMap { PID.rpm.decode($0) } == 1726)
    }

    @Test
    func decodesCANFaultCodes() {
        #expect(ELM327.parseDTCs("43 02 01 33 04 20\r", responseMode: 0x43, isCAN: true) == ["P0133", "P0420"])
    }

    @Test
    func noCodesMeansEmpty() {
        #expect(ELM327.parseDTCs("43 00\r", responseMode: 0x43, isCAN: true).isEmpty)
    }

    @Test
    func ignoresSearchingPrefix() {
        let bytes = ELM327.payload("SEARCHING...\r41 0D 3C\r", mode: 0x41, pid: 0x0D)
        #expect(bytes.flatMap { PID.speed.decode($0) } == 60)
    }
}

@Suite
struct ComingUpTests {
    private let cal = Calendar(identifier: .gregorian)
    private func date(_ ymd: String) -> Date { Format.date(fromYMD: ymd)! }
    private let now = Format.date(fromYMD: "2026-11-26")!

    @Test
    func mergesDocumentsRulesAndLogsMostUrgentFirst() {
        let car = Vehicle(name: "i20", fuelType: .diesel, icon: .car, make: "Hyundai")
        let insurance = VehicleDocument(vehicleID: car.id, name: "Insurance", expiryDate: date("2026-12-05"))
        let puc = VehicleDocument(vehicleID: car.id, name: "PUC", expiryDate: date("2027-01-13"))
        let oil = ServiceRule(vehicleID: car.id, name: "Engine oil", intervalKm: 10000, intervalMonths: 12,
                              lastDoneOdo: 20000, lastDoneDate: date("2026-06-01"))
        let items = UpcomingItem.build(vehicles: [car], rules: [oil], documents: [puc, insurance],
                                       maintenance: [], odometer: { _ in 29_800 }, now: now, calendar: cal)
        #expect(items.map(\.title) == ["Engine oil", "Insurance renewal", "PUC certificate"])
        #expect(items.first?.kmLeft == 200)
        #expect(items.first?.urgency == .soon)
        #expect(items[1].daysLeft == 9)
    }

    @Test
    func overdueComesFirstAndReadsOverdue() {
        let bike = Vehicle(name: "Glamour", fuelType: .petrol, icon: .bike)
        let expired = VehicleDocument(vehicleID: bike.id, name: "PUC", expiryDate: date("2026-11-20"))
        let items = UpcomingItem.build(vehicles: [bike], rules: [], documents: [expired],
                                       maintenance: [], odometer: { _ in nil }, now: now, calendar: cal)
        #expect(items.first?.urgency == .overdue)
        #expect(items.first?.dueText == "6d overdue")
    }

    @Test
    func serviceLogNextServiceUsedOnlyWithoutMatchingRule() {
        let car = Vehicle(name: "i20", fuelType: .diesel, icon: .car)
        let log = MaintenanceLog(vehicleId: car.id, serviceDate: "2026-10-01", serviceType: "Oil change",
                                 odoKm: 29_000, costInr: 3000, notes: nil, nextServiceOdoKm: 34_000, nextServiceDate: nil)
        let withoutRule = UpcomingItem.build(vehicles: [car], rules: [], documents: [], maintenance: [log],
                                             odometer: { _ in 29_500 }, now: now, calendar: cal)
        #expect(withoutRule.map(\.kmLeft) == [4500])
        let rule = ServiceRule(vehicleID: car.id, name: "Engine oil", intervalKm: 10000, intervalMonths: nil,
                               lastDoneOdo: 29_000, lastDoneDate: date("2026-10-01"))
        let withRule = UpcomingItem.build(vehicles: [car], rules: [rule], documents: [], maintenance: [log],
                                          odometer: { _ in 29_500 }, now: now, calendar: cal)
        #expect(withRule.map(\.title) == ["Engine oil"])
    }
}
