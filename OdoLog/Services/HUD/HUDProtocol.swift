import Foundation
import CoreBluetooth

/// Wire format shared with the ESP32. See docs/PROTOCOL.md.
enum HUDProtocol {
    static let service = CBUUID(string: "7A1E0001-5C3B-4F6A-9D2E-1B8C4E6F0A11")
    static let command = CBUUID(string: "7A1E0002-5C3B-4F6A-9D2E-1B8C4E6F0A11")
    static let car = CBUUID(string: "7A1E0003-5C3B-4F6A-9D2E-1B8C4E6F0A11")
    /// The firmware's advertised name (BLE_NAME in Config.h).
    static let deviceName = "OdoLog Display"

    static let clear = "X"
    static let demo = "D"

    static func nav(_ s: NavSnapshot) -> String {
        let eta = Int((s.remainingTime / 60).rounded(.up))
        return "N|\(s.maneuver.rawValue)|\(Int(s.distanceToManeuver))|\(clean(s.street))|\(Int(s.remainingDistance))|\(eta)"
    }

    static func time(_ date: Date = Date()) -> String {
        "T|\(Int(date.timeIntervalSince1970))|\(TimeZone.current.secondsFromGMT(for: date))"
    }

    /// `S|units|brightness|rotation`: the 4th field (1 = upside down) is ignored by older firmware.
    static func settings(units: HUDUnits, brightness: Int, rotated: Bool = false) -> String {
        "S|\(units == .metric ? "m" : "i")|\(max(0, min(255, brightness)))|\(rotated ? 1 : 0)"
    }

    /// The OLED font is ASCII only, so transliterate (e.g. "Müller Straße" -> "Muller Strasse").
    static func clean(_ text: String, max: Int = 40) -> String {
        let latin = text.applyingTransform(.toLatin, reverse: false) ?? text
        let plain = latin.applyingTransform(.stripDiacritics, reverse: false) ?? latin
        let ascii = plain.unicodeScalars.filter { $0.isASCII && $0.value >= 32 && $0 != "|" }
        return String(String(String.UnicodeScalarView(ascii)).prefix(max))
    }

    static func parseCar(_ text: String) -> HUDCarData? {
        let f = text.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        guard f.count >= 10, f[0] == "O" else { return nil }
        func int(_ i: Int) -> Int? { Int(f[i]) }
        return HUDCarData(rpm: int(1), speed: int(2), coolant: int(3), intake: int(4),
                       voltage: int(5).map { Double($0) / 10 }, load: int(6), fuel: int(7),
                       ambient: int(8), obd: HUDObdState(rawValue: int(9) ?? 0) ?? .disconnected,
                       updated: Date())
    }
}
