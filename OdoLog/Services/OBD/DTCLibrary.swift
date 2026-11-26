import Foundation

/// Plain-English descriptions for common generic (SAE) fault codes.
/// Manufacturer-specific codes (P1xxx, etc.) fall back to a category.
enum DTCLibrary {
    enum Severity { case low, medium, high }

    static func describe(_ code: String) -> String {
        if let d = known[code] { return d }
        let c = code.uppercased()
        guard c.count == 5 else { return "Unknown code" }
        let sys = c.prefix(1)
        let generic = c.dropFirst().prefix(1) == "0" || c.dropFirst().prefix(1) == "2"
        let group = c.dropFirst(2).prefix(1)
        switch sys {
        case "P":
            let area: String = switch group {
            case "0", "1", "2": "Fuel and air metering"
            case "3": "Ignition system or misfire"
            case "4": "Emission controls"
            case "5": "Speed control and idle"
            case "6": "Computer and output circuits"
            case "7", "8", "9": "Transmission"
            default: "Powertrain"
            }
            return generic ? area : "\(area) (manufacturer-specific)"
        case "C": return "Chassis (brakes, steering, suspension)"
        case "B": return "Body (airbags, seats, lighting, A/C)"
        case "U": return "Network communication between modules"
        default: return "Unknown code"
        }
    }

    static func severity(_ code: String) -> Severity {
        if code.hasPrefix("P03") || ["P0217", "P0218", "P0524", "P0118", "P0117"].contains(code) { return .high }
        if code.hasPrefix("P044") || code.hasPrefix("P045") { return .low }
        return .medium
    }

    static let known: [String: String] = [
        "P0010": "Camshaft position actuator circuit (Bank 1)",
        "P0011": "Camshaft timing over-advanced (Bank 1)",
        "P0016": "Crankshaft/camshaft position correlation",
        "P0087": "Fuel rail pressure too low",
        "P0100": "Mass air flow sensor circuit",
        "P0101": "Mass air flow sensor range/performance",
        "P0102": "Mass air flow sensor low input",
        "P0106": "Manifold pressure sensor range/performance",
        "P0110": "Intake air temperature sensor circuit",
        "P0113": "Intake air temperature sensor high input",
        "P0115": "Coolant temperature sensor circuit",
        "P0117": "Coolant temperature sensor low input",
        "P0118": "Coolant temperature sensor high input",
        "P0120": "Throttle position sensor circuit",
        "P0121": "Throttle position sensor range/performance",
        "P0128": "Coolant thermostat below regulating temperature",
        "P0130": "O2 sensor circuit (Bank 1, Sensor 1)",
        "P0133": "O2 sensor slow response (Bank 1, Sensor 1)",
        "P0135": "O2 sensor heater circuit (Bank 1, Sensor 1)",
        "P0141": "O2 sensor heater circuit (Bank 1, Sensor 2)",
        "P0171": "System too lean (Bank 1)",
        "P0172": "System too rich (Bank 1)",
        "P0174": "System too lean (Bank 2)",
        "P0175": "System too rich (Bank 2)",
        "P0217": "Engine overheating",
        "P0218": "Transmission overheating",
        "P0230": "Fuel pump primary circuit",
        "P0234": "Turbo/supercharger overboost",
        "P0299": "Turbo/supercharger underboost",
        "P0300": "Random/multiple cylinder misfire",
        "P0301": "Cylinder 1 misfire",
        "P0302": "Cylinder 2 misfire",
        "P0303": "Cylinder 3 misfire",
        "P0304": "Cylinder 4 misfire",
        "P0305": "Cylinder 5 misfire",
        "P0306": "Cylinder 6 misfire",
        "P0325": "Knock sensor circuit (Bank 1)",
        "P0335": "Crankshaft position sensor circuit",
        "P0340": "Camshaft position sensor circuit",
        "P0351": "Ignition coil A circuit",
        "P0400": "EGR flow malfunction",
        "P0401": "EGR flow insufficient",
        "P0402": "EGR flow excessive",
        "P0420": "Catalytic converter efficiency below threshold (Bank 1)",
        "P0430": "Catalytic converter efficiency below threshold (Bank 2)",
        "P0440": "Evaporative emission system malfunction",
        "P0441": "Evaporative emission incorrect purge flow",
        "P0442": "Evaporative emission small leak",
        "P0443": "Evaporative emission purge valve circuit",
        "P0446": "Evaporative emission vent control circuit",
        "P0455": "Evaporative emission large leak (check fuel cap)",
        "P0456": "Evaporative emission very small leak",
        "P0457": "Evaporative emission leak (fuel cap loose)",
        "P0500": "Vehicle speed sensor",
        "P0505": "Idle air control system",
        "P0506": "Idle speed lower than expected",
        "P0507": "Idle speed higher than expected",
        "P0520": "Oil pressure sensor circuit",
        "P0524": "Engine oil pressure too low",
        "P0562": "System voltage low",
        "P0563": "System voltage high",
        "P0600": "Serial communication link",
        "P0601": "Engine control module memory error",
        "P0606": "Engine control module processor fault",
        "P0700": "Transmission control system malfunction",
        "P0715": "Transmission input speed sensor",
        "P0720": "Transmission output speed sensor",
        "P0740": "Torque converter clutch circuit",
        "P0750": "Shift solenoid A",
        "P2002": "Diesel particulate filter efficiency below threshold",
        "P2135": "Throttle position sensor A/B correlation",
        "P242F": "Diesel particulate filter ash accumulation",
        "U0100": "Lost communication with engine control module",
        "U0101": "Lost communication with transmission control module",
        "U0121": "Lost communication with ABS module",
        "U0140": "Lost communication with body control module",
        "U0155": "Lost communication with instrument cluster",
    ]
}
