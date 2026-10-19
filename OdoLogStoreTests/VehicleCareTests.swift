import Foundation
import Testing
@testable import OdoLog

@MainActor
struct VehicleCareTests {
    private func date(_ value: String) -> Date { Format.date(fromYMD: value) ?? .distantPast }

    @Test func dueOdometerAndThresholds() {
        let rule = ServiceRule(vehicleID: UUID(), name: "Engine oil", intervalKm: 10000, lastDoneOdo: 20000)
        #expect(rule.dueOdo == 30000)
        #expect(rule.status(odometer: 28999) == .ok)
        #expect(rule.status(odometer: 29000) == .dueSoon)
        #expect(rule.status(odometer: 30000) == .overdue)
        let short = ServiceRule(vehicleID: UUID(), name: "Oil", intervalKm: 3000, lastDoneOdo: 0)
        #expect(short.status(odometer: 2499) == .ok)
        #expect(short.status(odometer: 2500) == .dueSoon)
    }

    @Test func dateThresholdAndMonthEnd() {
        let rule = ServiceRule(vehicleID: UUID(), name: "Oil", intervalMonths: 1, lastDoneDate: date("2026-01-31"))
        #expect(rule.dueDate() == date("2026-02-28"))
        #expect(rule.status(odometer: nil, now: date("2026-02-13")) == .ok)
        #expect(rule.status(odometer: nil, now: date("2026-02-14")) == .dueSoon)
        #expect(rule.status(odometer: nil, now: date("2026-02-28")) == .overdue)
        let annual = ServiceRule(vehicleID: UUID(), name: "Oil", intervalMonths: 12, lastDoneDate: date("2026-01-01"))
        #expect(annual.soonDate() == date("2026-11-25"))
    }

    @Test func matchingServiceResetsOnlyItsVehicleAndType() {
        let vehicleID = UUID()
        let rule = ServiceRule(vehicleID: vehicleID, name: "Engine oil", intervalKm: 10000,
                               intervalMonths: 12, lastDoneOdo: 10000, lastDoneDate: date("2025-01-01"))
        let log = MaintenanceLog(vehicleId: vehicleID, serviceDate: "2026-01-01", serviceType: "Oil change",
                                 odoKm: 20000, costInr: 1000, notes: nil, nextServiceOdoKm: nil, nextServiceDate: nil)
        let resolved = rule.resolved(using: [log])
        #expect(resolved.dueOdo == 30000)
        #expect(resolved.dueDate() == date("2027-01-01"))
        #expect(resolved.cycleID != rule.cycleID)
        var other = log
        other.vehicleId = UUID()
        #expect(rule.resolved(using: [other]) == rule)
        other = log
        other.serviceType = "Air filter"
        #expect(rule.resolved(using: [other]) == rule)
    }

    @Test func missingBaselineDoesNotInventServiceHistory() {
        let rule = ServiceRule(vehicleID: UUID(), name: "Oil", intervalKm: 10000, intervalMonths: 12)
        #expect(rule.status(odometer: 50000) == .needsBaseline)
        #expect(rule.dueOdo == nil)
        #expect(rule.dueDate() == nil)
    }

    @Test func notificationsDeduplicateAndAdvanceWithMileage() {
        let now = date("2026-01-01")
        let alert = CareAlert(id: "test", title: "", body: "", date: now)
        #expect(alert.shouldSchedule(previousDate: nil, pending: false, now: now))
        #expect(!alert.shouldSchedule(previousDate: now, pending: false, now: now))
        #expect(alert.shouldSchedule(previousDate: now.addingTimeInterval(86400), pending: true, now: now))
        #expect(!alert.shouldSchedule(previousDate: now.addingTimeInterval(-1), pending: false, now: now))
        let rule = ServiceRule(vehicleID: UUID(), name: "Oil", intervalKm: 10000, lastDoneOdo: 0)
        let overdue = CareAlertPlan.service(rule, vehicleName: "Car", odometer: 10000, now: now)
        #expect(overdue.count == 1)
        #expect(overdue.first?.id.hasSuffix(".overdue") == true)
    }

    @Test func documentsHaveFourDistinctNonRepeatingDates() {
        let document = VehicleDocument(vehicleID: UUID(), name: "PUC", expiryDate: date("2026-03-31"))
        let plan = CareAlertPlan.document(document, vehicleName: "Car", now: date("2026-02-01"))
        #expect(plan.count == 4)
        #expect(Set(plan.map(\.id)).count == 4)
        #expect(CareAlertPlan.document(document, vehicleName: "Car", now: date("2026-04-01")).isEmpty)
    }

    @Test func localStorageRoundTrip() throws {
        let url = URL.temporaryDirectory.appending(path: UUID().uuidString + ".json")
        defer { try? FileManager.default.removeItem(at: url) }
        let store = VehicleCareStore(fileURL: url)
        let rule = ServiceRule(vehicleID: UUID(), name: "Custom", intervalMonths: 6)
        try store.save(rule)
        let document = VehicleDocument(vehicleID: rule.vehicleID, name: "Insurance", expiryDate: date("2027-01-01"), photo: Data([1, 2]))
        try store.save(document)
        let loaded = VehicleCareStore(fileURL: url)
        #expect(loaded.rules == [rule])
        #expect(loaded.documents == [document])
        try loaded.deleteRule(rule.id)
        #expect(VehicleCareStore(fileURL: url).rules.isEmpty)
    }
}
