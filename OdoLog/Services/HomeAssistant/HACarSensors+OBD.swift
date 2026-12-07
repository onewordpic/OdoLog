import Foundation

extension HACarSensors {

    struct LiveSpec {
        var id: String
        var name: String
        var places: Int
        var unit: String
        var deviceClass: String?
        var icon: String
        var stateClass = "measurement"
    }

    /// Entity for each PID. The odometer goes to the Odometer group instead.
    static func liveSpec(_ pid: PID) -> LiveSpec? {
        switch pid {
        case .speed: LiveSpec(id: "speed", name: "Speed", places: 0, unit: "km/h", deviceClass: "speed", icon: "mdi:speedometer")
        case .rpm: LiveSpec(id: "rpm", name: "RPM", places: 0, unit: "rpm", icon: "mdi:gauge")
        case .throttle: LiveSpec(id: "throttle", name: "Throttle", places: 0, unit: "%", icon: "mdi:speedometer-medium")
        case .engineLoad: LiveSpec(id: "engine_load", name: "Engine load", places: 0, unit: "%", icon: "mdi:engine")
        case .coolantTemp: LiveSpec(id: "coolant_temperature", name: "Coolant temperature", places: 0, unit: "°C", deviceClass: "temperature", icon: "mdi:coolant-temperature")
        case .intakeTemp: LiveSpec(id: "intake_air_temperature", name: "Intake air temperature", places: 0, unit: "°C", deviceClass: "temperature", icon: "mdi:thermometer")
        case .intakeMAP: LiveSpec(id: "intake_pressure", name: "Intake pressure", places: 0, unit: "kPa", deviceClass: "pressure", icon: "mdi:gauge")
        case .baroPressure: LiveSpec(id: "barometric_pressure", name: "Barometric pressure", places: 0, unit: "kPa", deviceClass: "atmospheric_pressure", icon: "mdi:gauge")
        case .maf: LiveSpec(id: "air_flow", name: "Air flow", places: 1, unit: "g/s", icon: "mdi:weather-windy")
        case .moduleVoltage: LiveSpec(id: "battery_voltage", name: "Battery voltage", places: 2, unit: "V", deviceClass: "voltage", icon: "mdi:car-battery")
        case .fuelLevel: LiveSpec(id: "fuel_level", name: "Fuel level", places: 0, unit: "%", icon: "mdi:gas-station")
        case .oilTemp: LiveSpec(id: "oil_temperature", name: "Oil temperature", places: 0, unit: "°C", deviceClass: "temperature", icon: "mdi:oil-temperature")
        case .ambientTemp: LiveSpec(id: "outside_temperature", name: "Outside temperature", places: 0, unit: "°C", deviceClass: "temperature", icon: "mdi:thermometer")
        case .fuelRate: LiveSpec(id: "fuel_rate", name: "Fuel rate", places: 1, unit: "L/h", icon: "mdi:fuel")
        case .runTime: LiveSpec(id: "engine_run_time", name: "Engine run time", places: 0, unit: "s", deviceClass: "duration", icon: "mdi:timer-outline")
        case .distanceSinceClear: LiveSpec(id: "distance_since_codes_cleared", name: "Distance since codes cleared", places: 0, unit: "km", deviceClass: "distance", icon: "mdi:map-marker-distance", stateClass: "total_increasing")
        case .odometer: nil
        }
    }

    static let boostSpec = LiveSpec(id: "boost", name: "Boost", places: 0, unit: "kPa", deviceClass: "pressure", icon: "mdi:turbine")
    static let gearID = "gear"

    private static func sensor(_ spec: LiveSpec, _ value: Double?) -> HASensor? {
        number(spec.id, spec.name, value, places: spec.places, unit: spec.unit, deviceClass: spec.deviceClass,
               stateClass: spec.stateClass, icon: spec.icon)
    }

    // MARK: Live OBD

    /// Every reading the adapter returned this connection, plus boost and the estimated gear.
    static func live(_ obd: OBDSession) -> [HASensor] {
        var out = PID.allCases.compactMap { pid in liveSpec(pid).flatMap { sensor($0, obd.values[pid]) } }
        if let boost = sensor(boostSpec, obd.boost) { out.append(boost) }
        if let gear = text(gearID, "Gear", obd.gear, icon: "mdi:car-shift-pattern") { out.append(gear) }
        return out
    }

    /// The live entities marked unavailable, for when the adapter disconnects.
    static func liveUnavailable() -> [HASensor] {
        var specs = PID.allCases.compactMap { liveSpec($0) }
        specs.append(boostSpec)
        var out = specs.map {
            HASensor(uniqueID: $0.id, name: $0.name, state: .unavailable, icon: $0.icon, unit: $0.unit,
                     deviceClass: $0.deviceClass, stateClass: $0.stateClass)
        }
        out.append(HASensor(uniqueID: gearID, name: "Gear", state: .unavailable, icon: "mdi:car-shift-pattern"))
        return out
    }

    // MARK: Car state

    static func sample(_ obd: OBDSession) -> HACarStateTracker.Sample {
        HACarStateTracker.Sample(speed: obd.values[.speed], rpm: obd.values[.rpm], coolant: obd.values[.coolantTemp],
                                 load: obd.values[.engineLoad], boost: obd.boost, voltage: obd.values[.moduleVoltage])
    }

    /// While disconnected the car counts as parked and engine-side entities go unavailable.
    static func state(_ obd: OBDSession, tracker: HACarStateTracker, now: Date = .now) -> [HASensor] {
        let connected = obd.status.isConnected
        let s = sample(obd)
        var out: [HASensor?] = [
            text("car_state", "Car state", connected ? tracker.carState(s).rawValue : HACarStateTracker.CarState.parked.rawValue,
                 icon: "mdi:car-info"),
            binary("engine_running", "Engine running", connected ? HACarStateTracker.isRunning(s) : nil,
                   icon: "mdi:engine", deviceClass: "running"),
            binary("obd_connected", "OBD connected", connected, icon: "mdi:bluetooth-connect",
                   deviceClass: "connectivity", category: "diagnostic",
                   attributes: ["adapter": obd.adapterName.map(HAValue.string) ?? .null]),
        ]
        if !connected || s.coolant != nil {
            out.append(binary("warm_up_done", "Warm-up done", connected ? tracker.warmedUp(s) : nil,
                              icon: "mdi:thermometer-check"))
        }
        if !connected || obd.values[.intakeMAP] != nil {
            out.append(binary("turbo_cooldown", "Turbo cool-down", connected ? tracker.turboCooldown(s, now: now) : nil,
                              icon: "mdi:turbine"))
        }
        return out.compactMap { $0 }
    }

    // MARK: Trip

    static func trip(_ drive: RecordedDrive) -> [HASensor] {
        let end = drive.endedAt ?? .now
        let span: [String: HAValue] = ["start": .string(iso(drive.startedAt)), "end": .string(iso(end))]
        return [
            number("last_trip_distance", "Last trip distance", drive.distanceKm, places: 1, unit: "km",
                   deviceClass: "distance", icon: "mdi:map-marker-path", attributes: span),
            number("last_trip_duration", "Last trip duration", end.timeIntervalSince(drive.startedAt) / 60, places: 0,
                   unit: "min", deviceClass: "duration", icon: "mdi:timer-outline"),
            number("last_trip_average_speed", "Last trip average speed", drive.averageSpeed, places: 0, unit: "km/h",
                   deviceClass: "speed", icon: "mdi:speedometer-medium", attributes: ["note": .string("Moving time only")]),
            number("last_trip_top_speed", "Last trip top speed", drive.maxSpeed, places: 0, unit: "km/h",
                   deviceClass: "speed", icon: "mdi:speedometer"),
            number("last_trip_max_boost", "Last trip max boost", drive.maxBoost, places: 0, unit: "kPa",
                   deviceClass: "pressure", icon: "mdi:turbine"),
            number("last_trip_max_coolant", "Last trip max coolant", drive.maxCoolant, places: 0, unit: "°C",
                   deviceClass: "temperature", icon: "mdi:coolant-temperature"),
            number("last_trip_idle_time", "Last trip idle time", drive.idleSeconds / 60, places: 1, unit: "min",
                   deviceClass: "duration", icon: "mdi:timer-sand"),
            number("last_trip_fuel_used", "Last trip fuel used", drive.hasFuelData ? drive.fuelLitres : nil, places: 2,
                   unit: "L", deviceClass: "volume", icon: "mdi:fuel"),
            number("last_trip_mileage", "Last trip mileage", drive.kmPerLitre, places: 1, unit: "km/L", icon: "mdi:leaf"),
            timestamp("last_trip_start", "Last trip start", drive.startedAt, icon: "mdi:clock-start"),
            timestamp("last_trip_end", "Last trip end", end, icon: "mdi:clock-end"),
        ].compactMap { $0 }
    }

    // MARK: Health

    static func battery(_ tracker: HACarStateTracker) -> [HASensor] {
        var out: [HASensor?] = [
            number("battery_at_start", "Battery at start", tracker.batteryAtStart, places: 2, unit: "V",
                   deviceClass: "voltage", icon: "mdi:car-battery",
                   attributes: ["measured": tracker.batteryAtStartDate.map { .string(iso($0)) } ?? .null]),
            number("battery_while_running", "Battery while running", tracker.batteryRunning, places: 2, unit: "V",
                   deviceClass: "voltage", icon: "mdi:car-battery",
                   attributes: ["measured": tracker.batteryRunningDate.map { .string(iso($0)) } ?? .null]),
        ]
        if let low = tracker.lowBattery {
            out.append(binary("low_battery", "Low battery", low, icon: "mdi:battery-alert", deviceClass: "battery",
                              attributes: ["engine_off_below": .number(HACarStateTracker.lowVoltageOff),
                                           "running_below": .number(HACarStateTracker.lowVoltageRunning)]))
        }
        return out.compactMap { $0 }
    }

    /// Count of stored and pending codes from the last scan; the codes are in attributes.
    static func troubleCodes(_ obd: OBDSession) -> [HASensor] {
        guard let scanned = obd.lastCodeScan else { return [] }
        let codes = obd.codes
        return [number("trouble_codes", "Trouble codes", Double(codes.count), places: 0, unit: nil,
                       icon: "mdi:car-wrench", attributes: [
                           "codes": .array(codes.map { .string($0.code) }),
                           "details": .array(codes.map { .string("\($0.code)\($0.pending ? " (pending)" : ""): \($0.description)") }),
                           "last_scan": .string(iso(scanned)),
                       ])].compactMap { $0 }
    }
}
