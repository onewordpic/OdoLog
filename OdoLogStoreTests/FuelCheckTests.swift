import Foundation
import Testing
@testable import OdoLog

/// Between-fill gauge checks, dash-photo odometer parsing and km-based service forecasts.
@Suite
struct FuelCheckTests {
    private let t0 = Date(timeIntervalSince1970: 1_790_000_000)

    /// Car, 45 L tank, true 15 km/L, partial fills with no gauge reading at the pump.
    /// Returns the fills plus the gauge checks you'd take in between (true level, read in eighths).
    private func history() -> (fills: [MileageCalculator.Fill], checks: [MileageCalculator.LevelCheck]) {
        let capacity = 45.0, kmpl = 15.0
        var level = 0.5, odo = 100_000.0, day = 0
        var fills: [MileageCalculator.Fill] = [], checks: [MileageCalculator.LevelCheck] = []
        for add in [10.0, 20.0, 7.0, 15.0, 5.0, 18.0] {
            // Drive, check the gauge halfway, drive on, then fill.
            for leg in 0..<2 {
                let km = (level * capacity - 4) * kmpl * 0.4
                odo += km
                level -= km / kmpl / capacity
                day += 1
                if leg == 0 {
                    checks.append(.init(date: String(format: "2026-03-%02d", day), createdAt: t0.addingTimeInterval(Double(day) * 86_400),
                                        odoKm: odo, level: (level * 8).rounded() / 8))
                }
            }
            level = min(1, level + add / capacity)
            day += 1
            fills.append(.init(date: String(format: "2026-03-%02d", day), createdAt: t0.addingTimeInterval(Double(day) * 86_400),
                               odoKm: odo, litres: add, amount: add * 100, rate: 100, isFull: false))
        }
        return (fills, checks)
    }

    @Test
    func checksAloneGiveAGaugeEstimate() {
        let h = history()
        let without = MileageCalculator.gaugeEstimate(.init(mode: .fullFill, claimedKmpl: 15, fills: h.fills, tankCapacity: 45))
        #expect(without == nil)
        let with = MileageCalculator.gaugeEstimate(.init(mode: .fullFill, claimedKmpl: 15, fills: h.fills, tankCapacity: 45, levelChecks: h.checks))
        #expect(with != nil)
        #expect(abs((with?.kmpl ?? 0) - 15) < 2)
    }

    @Test
    func checksNeverDisturbExactFigures() {
        let full = (0..<6).map { i in
            MileageCalculator.Fill(date: String(format: "2026-04-%02d", i + 1), createdAt: t0.addingTimeInterval(Double(i) * 86_400),
                                   odoKm: 50_000 + Double(i) * 600, litres: 40, isFull: true)
        }
        let check = MileageCalculator.LevelCheck(date: "2026-04-02", createdAt: t0.addingTimeInterval(86_400 + 3600), odoKm: 50_900, level: 0.25)
        let a = MileageCalculator.calculate(.init(mode: .fullFill, claimedKmpl: 15, fills: full, tankCapacity: 45))
        let b = MileageCalculator.calculate(.init(mode: .fullFill, claimedKmpl: 15, fills: full, tankCapacity: 45, levelChecks: [check]))
        #expect(a.kmpl == b.kmpl)
        #expect(b.method == .fullFill)
    }

    @Test
    func readsOdometerNearLastReading() {
        let lines = ["12:45", "ODO 137207 km", "TRIP A 345.6", "27°C", "1372O8"]
        #expect(DashPhotoReader.parse(lines, lastOdo: 137_100).odometer == 137_207)
        #expect(DashPhotoReader.parse(["137,207"], lastOdo: 137_000).odometer == 137_207)
        #expect(DashPhotoReader.parse(lines, lastOdo: nil).odometer == 137_208)
    }

    @Test
    func ignoresReadingsBelowLastOdometer() {
        #expect(DashPhotoReader.parse(["ODO 99800"], lastOdo: 100_000).odometer == nil)
    }

    @Test
    func readsPrintedFuelPercentage() {
        #expect(DashPhotoReader.parse(["FUEL 45%"], lastOdo: nil).fuelLevel == 0.45)
    }

    @Test
    func kmServicesAreScheduledForTheForecastDay() {
        let now = Date(timeIntervalSince1970: 1_790_000_000)
        let rule = ServiceRule(vehicleID: UUID(), name: "Engine oil", intervalKm: 10_000, lastDoneOdo: 0)
        // 8,000 km on the clock at 50 km/day: soon at 9,000 (20 days), due at 10,000 (40 days).
        let alerts = CareAlertPlan.service(rule, vehicleName: "Car", odometer: 8_000, now: now, kmPerDay: 50)
        let soon = alerts.first { $0.id.hasSuffix(".soon") }
        let due = alerts.first { $0.id.hasSuffix(".overdue") }
        let cal = Calendar.current
        #expect(soon.map { cal.dateComponents([.day], from: cal.startOfDay(for: now), to: cal.startOfDay(for: $0.date)).day } == 20)
        #expect(due.map { cal.dateComponents([.day], from: cal.startOfDay(for: now), to: cal.startOfDay(for: $0.date)).day } == 40)
        #expect(due?.body.contains("10,000") == true || due?.body.contains("10000") == true)
        // Without a driving rate there's nothing to forecast for a km-only rule.
        #expect(CareAlertPlan.service(rule, vehicleName: "Car", odometer: 8_000, now: now).isEmpty)
    }

    @Test
    func comingUpUsesTheVehiclesOwnPace() {
        let fast = UpcomingItem(id: "a", vehicleName: "Car", title: "Oil", symbol: "", daysLeft: nil, kmLeft: 1000, urgency: .later, kmPerDay: 100)
        let slow = UpcomingItem(id: "b", vehicleName: "Bike", title: "Oil", symbol: "", daysLeft: nil, kmLeft: 1000, urgency: .later, kmPerDay: 10)
        #expect(fast.sortKey == 10)
        #expect(slow.sortKey == 100)
        #expect(fast.dueText.contains("~10d"))
    }
}
