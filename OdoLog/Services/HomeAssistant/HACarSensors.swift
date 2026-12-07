import Foundation

/// Builds the car's Home Assistant entities from what OdoLog knows. A sensor with no
/// value (the car reports n/a, nothing logged yet) is left out rather than sent empty.
enum HACarSensors {

    // MARK: Fuel and costs

    static func fuel(store: OdoLogStore, vehicle: Vehicle, now: Date = .now) -> [HASensor] {
        let fills = store.refuels(for: vehicle.id)
        let last = fills.first
        let range = store.range(for: vehicle)
        let measured = store.kmpl(for: vehicle.id)
        let kmpl = range?.kmPerL ?? measured ?? store.effectiveKmpl(for: vehicle)
        let thisMonth = String(Format.ymd(now).prefix(7))
        let monthFills = fills.filter { $0.refuelDate.hasPrefix(thisMonth) }

        var out: [HASensor?] = []
        if let last {
            out += [
                number("last_refuel_litres", "Last refuel litres", last.litres, places: 2, unit: "L",
                       deviceClass: "volume", stateClass: nil, icon: "mdi:gas-station",
                       attributes: ["full_tank": .bool(last.fullTank), "brand": last.fuelBrand.map(HAValue.string) ?? .null,
                                    "rate_per_litre": .number(round(last.ratePerLitre, 2))]),
                number("last_refuel_cost", "Last refuel cost", last.amountInr, places: 2, unit: "INR",
                       deviceClass: "monetary", stateClass: nil, icon: "mdi:cash"),
                number("last_refuel_odometer", "Last refuel odometer", last.odoKm, places: 0, unit: "km",
                       deviceClass: "distance", stateClass: nil, icon: "mdi:counter"),
                date("last_refuel_date", "Last refuel date", last.refuelDate, icon: "mdi:calendar"),
            ]
        }
        out.append(number("mileage", "Mileage", kmpl, places: 2, unit: "km/L", icon: "mdi:speedometer",
                          attributes: ["estimated": .bool(range?.estimated ?? (measured == nil))]))
        if let range {
            out.append(number("range", "Range", range.kmLeft, places: 0, unit: "km", deviceClass: "distance",
                              icon: "mdi:map-marker-distance",
                              attributes: ["refuel_by_odometer": .number(round(range.nextOdo, 0)),
                                           "full_tank_range": .number(round(range.fullRangeKm, 0)),
                                           "from_gauge": .bool(range.checkedAt != nil)]))
            out.append(number("fuel_left", "Fuel left", range.litresLeft, places: 1, unit: "L",
                              deviceClass: "volume_storage", icon: "mdi:fuel"))
            if range.fullRangeKm > 0 {
                out.append(number("tank_level", "Tank level", min(100, range.kmLeft / range.fullRangeKm * 100),
                                  places: 0, unit: "%", icon: "mdi:gauge"))
            }
        }
        if !fills.isEmpty {
            out.append(number("fuel_spend_this_month", "Fuel spend this month",
                              monthFills.reduce(0) { $0 + $1.amountInr }, places: 2, unit: "INR",
                              deviceClass: "monetary", stateClass: "total", icon: "mdi:cash-multiple",
                              attributes: ["month": .string(thisMonth), "fills": .number(Double(monthFills.count))]))
        }
        if let rate = last?.ratePerLitre, let kmpl, kmpl > 0 {
            out.append(number("cost_per_km", "Cost per km", rate / kmpl, places: 2, unit: "INR/km", icon: "mdi:cash-fast"))
        }
        return out.compactMap { $0 }
    }

    // MARK: Odometer

    static func odometer(store: OdoLogStore, vehicle: Vehicle, obd: OBDSession) -> [HASensor] {
        let logged = store.lastOdo(for: vehicle.id)
        var best = store.careOdometer(for: vehicle.id)
        var source = "logged"
        if obd.status.isConnected, obd.vehicleId == vehicle.id, let current = obd.currentOdometer,
           current.value >= (best ?? 0) {
            best = current.value
            source = current.isEstimate ? "logged_plus_driven" : "car"
        }
        if let saved = OBDSession.savedOdometer(for: vehicle.id), saved > (best ?? 0) {
            best = saved
            source = "car"
        }
        let lastFillOdo = store.refuels(for: vehicle.id).first { $0.odoKm != nil }?.odoKm
        var sinceFill: Double?
        if let best, let lastFillOdo, best >= lastFillOdo { sinceFill = best - lastFillOdo }

        return [
            number("odometer", "Odometer", best, places: 1, unit: "km", deviceClass: "distance",
                   stateClass: "total_increasing", icon: "mdi:counter", attributes: ["source": .string(source)]),
            number("last_logged_odometer", "Last logged odometer", logged, places: 0, unit: "km",
                   deviceClass: "distance", stateClass: nil, icon: "mdi:notebook-edit"),
            number("distance_since_fill", "Distance since fill", sinceFill, places: 1, unit: "km",
                   deviceClass: "distance", icon: "mdi:map-marker-path"),
        ].compactMap { $0 }
    }

    // MARK: Service and documents

    static func care(store: OdoLogStore, vehicle: Vehicle, care: VehicleCareStore, now: Date = .now) -> [HASensor] {
        let odo = store.careOdometer(for: vehicle.id)
        let kmPerDay = store.dailyKm(for: vehicle.id, now: now)
        func due(_ rule: ServiceRule) -> Date? {
            [rule.dueDate(), ServiceRule.forecast(rule.dueOdo, from: odo, kmPerDay: kmPerDay, now: now)].compactMap { $0 }.min()
        }
        func rank(_ status: ServiceStatus) -> Int {
            switch status {
            case .overdue: 0
            case .dueSoon: 1
            case .ok: 2
            case .needsBaseline: 3
            }
        }
        let rules = care.rules
            .filter { $0.vehicleID == vehicle.id }
            .map { $0.resolved(using: store.allMaintenance) }
            .filter { $0.status(odometer: odo, now: now) != .needsBaseline }
        let next = rules.min {
            (rank($0.status(odometer: odo, now: now)), due($0) ?? .distantFuture)
                < (rank($1.status(odometer: odo, now: now)), due($1) ?? .distantFuture)
        }

        var out: [HASensor?] = []
        if let next {
            var attrs: [String: HAValue] = ["status": .string(next.status(odometer: odo, now: now).rawValue)]
            if let dueOdo = next.dueOdo {
                attrs["due_odometer"] = .number(round(dueOdo, 0))
                if let odo { attrs["km_left"] = .number(round(dueOdo - odo, 0)) }
            }
            let dueDate = due(next)
            if let dueDate { attrs["due_date"] = .string(Format.ymd(dueDate)) }
            out.append(text("next_service", "Next service", next.name, icon: "mdi:wrench-clock", attributes: attrs))
            out.append(date("next_service_due", "Next service due", dueDate.map { Format.ymd($0) }, icon: "mdi:calendar-clock",
                            attributes: ["service": .string(next.name)]))
        }
        if let doc = care.documents.filter({ $0.vehicleID == vehicle.id }).min(by: { $0.expiryDate < $1.expiryDate }) {
            let days = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: now),
                                                       to: Calendar.current.startOfDay(for: doc.expiryDate)).day ?? 0
            out.append(date("next_document_expiry", "Next document expiry", Format.ymd(doc.expiryDate),
                            icon: "mdi:file-certificate",
                            attributes: ["document": .string(doc.name), "days_left": .number(Double(days))]))
        }
        return out.compactMap { $0 }
    }

    // MARK: Builders

    static func round(_ value: Double, _ places: Int) -> Double {
        let f = pow(10, Double(places))
        return (value * f).rounded() / f
    }

    static func number(_ id: String, _ name: String, _ value: Double?, places: Int = 1, unit: String?,
                       deviceClass: String? = nil, stateClass: String? = "measurement", icon: String,
                       category: String? = nil, attributes: [String: HAValue] = [:]) -> HASensor? {
        guard let value, value.isFinite else { return nil }
        return HASensor(uniqueID: id, name: name, state: .number(round(value, places)), icon: icon, unit: unit,
                        deviceClass: deviceClass, stateClass: stateClass, entityCategory: category, attributes: attributes)
    }

    static func text(_ id: String, _ name: String, _ value: String?, icon: String,
                     category: String? = nil, attributes: [String: HAValue] = [:]) -> HASensor? {
        guard let value, !value.isEmpty else { return nil }
        return HASensor(uniqueID: id, name: name, state: .string(value), icon: icon, entityCategory: category,
                        attributes: attributes)
    }

    /// `ymd` is "2026-12-07".
    static func date(_ id: String, _ name: String, _ ymd: String?, icon: String,
                     attributes: [String: HAValue] = [:]) -> HASensor? {
        guard let ymd, Format.date(fromYMD: ymd) != nil else { return nil }
        return HASensor(uniqueID: id, name: name, state: .string(ymd), icon: icon, deviceClass: "date",
                        attributes: attributes)
    }

    static func timestamp(_ id: String, _ name: String, _ value: Date?, icon: String,
                          attributes: [String: HAValue] = [:]) -> HASensor? {
        guard let value else { return nil }
        return HASensor(uniqueID: id, name: name, state: .string(iso(value)), icon: icon, deviceClass: "timestamp",
                        attributes: attributes)
    }

    static func binary(_ id: String, _ name: String, _ on: Bool?, icon: String, deviceClass: String? = nil,
                       category: String? = nil, attributes: [String: HAValue] = [:]) -> HASensor {
        HASensor(uniqueID: id, name: name, kind: .binarySensor, state: on.map(HAValue.bool) ?? .unavailable,
                 icon: icon, deviceClass: deviceClass, entityCategory: category, attributes: attributes)
    }

    static func iso(_ date: Date) -> String {
        date.formatted(.iso8601.year().month().day().time(includingFractionalSeconds: false).timeZone(separator: .omitted))
    }
}
