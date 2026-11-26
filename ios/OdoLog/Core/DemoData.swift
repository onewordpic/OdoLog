#if DEBUG
import Foundation

/// Launch with `-seedDemo` to fill the on-device store with sample data.
enum DemoData {
    static func seedIfRequested(_ store: AppStore) async {
        guard ProcessInfo.processInfo.arguments.contains("-seedDemo") else { return }
        await store.useLocally()
        try? await store.wipeAll()
        let cal = Calendar.current
        func day(_ ago: Int) -> String { ISODate.day(cal.date(byAdding: .day, value: -ago, to: .now)!) }

        var car = Vehicle(name: "i20 Sportz", fuelType: .petrol, make: "Hyundai i20", modelYear: 2013, regNumber: "KL 01 BG 5088")
        car.insuranceExpiry = day(-9)
        car.pucExpiry = day(-48)
        try? await store.save(car)
        let bike = Vehicle(name: "Classic 350", fuelType: .petrol, icon: VehicleKind.bike.rawValue, make: "Royal Enfield")
        try? await store.save(bike)

        var odo = 24_100.0
        for i in stride(from: 170, through: 4, by: -11) {
            let km = Double.random(in: 280...410)
            odo += km
            let litres = (km / Double.random(in: 14.2...17.4) * 100).rounded() / 100
            let rate = 102.9 + Double(i % 3) * 0.4
            try? await store.save(Refuel(vehicleId: car.id, refuelDate: day(i), amountInr: (litres * rate).rounded(), ratePerLitre: rate, litres: litres, odoKm: odo.rounded(), fullTank: true, fuelSubtype: .normal, fuelBrand: ["HP", "IOCL", "BPCL"][i % 3]))
        }
        try? await store.save(MaintenanceLog(vehicleId: car.id, serviceDate: day(60), serviceType: "Oil change", odoKm: 24_900, costInr: 3_850, condition: "Fresh", nextServiceOdoKm: 29_900, nextServiceDate: day(-120)))
        try? await store.save(MaintenanceLog(vehicleId: car.id, serviceDate: day(25), serviceType: "Tyre rotation", odoKm: 28_100, costInr: 600, condition: "Good"))
        try? await store.save(Trip(vehicleId: car.id, startOdoKm: 29_000, endOdoKm: 29_212, purpose: "Road trip", tollsInr: 340, notes: "Kochi → Munnar", tripDate: day(12)))
        store.selectedVehicleId = car.id
    }
}
#endif
