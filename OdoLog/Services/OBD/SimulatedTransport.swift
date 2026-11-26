import Foundation

/// A fake ELM327 that answers like a petrol car on CAN, so the OBD screens can
/// be tried without an adapter or a car.
final class SimulatedTransport: OBDTransport {
    let name = "Demo adapter"
    private let start = Date()
    private var dtcs: [String] = ["0133", "0420"] // P0133, P0420
    private var odometer: Double
    private var lastTick = Date()

    init(startOdometer: Double = 24_816) {
        odometer = startOdometer
    }

    private var t: Double { Date().timeIntervalSince(start) }
    /// A loop of city driving: accelerate, cruise, brake, idle.
    private var speed: Double {
        let phase = t.truncatingRemainder(dividingBy: 40)
        switch phase {
        case ..<8: return phase / 8 * 62
        case ..<22: return 62 + sin(phase) * 4
        case ..<30: return max(0, 62 - (phase - 22) / 8 * 62)
        default: return 0
        }
    }
    /// Five-speed gearbox: km/h per 1000 rpm in each gear, shifting up with speed.
    private var rpm: Double {
        guard speed >= 1 else { return 780 + sin(t * 3) * 20 }
        let ratios = [8.0, 14.5, 22, 30, 38]
        let gear = speed < 14 ? 0 : speed < 26 ? 1 : speed < 40 ? 2 : speed < 55 ? 3 : 4
        return max(900, speed / ratios[gear] * 1000 + sin(t) * 15)
    }

    func send(_ command: String, timeout: TimeInterval) async throws -> String {
        try await Task.sleep(for: .milliseconds(command.hasPrefix("AT") ? 20 : 45))
        let now = Date()
        odometer += speed * now.timeIntervalSince(lastTick) / 3600
        lastTick = now
        let cmd = command.uppercased()
        func hex(_ v: Double, bytes: Int = 1) -> String {
            let n = max(0, Int(v.rounded()))
            return bytes == 1 ? String(format: "%02X", min(n, 255)) : (0..<bytes).reversed().map { String(format: "%02X", (n >> ($0 * 8)) & 0xFF) }.joined(separator: " ")
        }
        switch cmd {
        case "ATZ": return "ELM327 v2.1\r\r"
        case "ATDPN": return "A6\r"
        case "ATRV": return String(format: "%.1fV\r", 14.1 + sin(t / 5) * 0.2)
        case _ where cmd.hasPrefix("AT"): return "OK\r"
        case "0100": return "41 00 BE 3F A8 13\r"
        case "0120": return "41 20 80 07 80 01\r"
        case "0140": return "41 40 7E DC 00 11\r"
        case "0160": return "41 60 00 00 00 01\r"
        case "0180": return "41 80 00 00 00 01\r"
        case "01A0": return "41 A0 04 00 00 00\r"
        case "0104": return "41 04 \(hex((speed < 1 ? 22 : 35 + speed / 3) * 2.55))\r"
        case "0105": return "41 05 \(hex(min(91, 40 + t * 1.5) + 40))\r"
        case "010B": return "41 0B \(hex(30 + speed))\r"
        case "010C": return "41 0C \(hex(rpm * 4, bytes: 2))\r"
        case "010D": return "41 0D \(hex(speed))\r"
        case "010F": return "41 0F \(hex(34 + 40))\r"
        case "0110": return "41 10 \(hex((2.5 + speed * 0.22) * 100, bytes: 2))\r"
        case "0111": return "41 11 \(hex((speed < 1 ? 14 : 18 + speed / 4) * 2.55))\r"
        case "011F": return "41 1F \(hex(t, bytes: 2))\r"
        case "012F": return "41 2F \(hex((62 - t / 120) * 2.55))\r"
        case "0131": return "41 31 \(hex(1_284, bytes: 2))\r"
        case "0142": return "41 42 \(hex((14.1 + sin(t / 5) * 0.2) * 1000, bytes: 2))\r"
        case "0146": return "41 46 \(hex(29 + 40))\r"
        case "015C": return "41 5C \(hex(min(98, 40 + t) + 40))\r"
        case "01A6": return "41 A6 \(hex(odometer * 10, bytes: 4))\r"
        case "03":
            guard !dtcs.isEmpty else { return "43 00\r" }
            return "43 \(String(format: "%02X", dtcs.count)) " + dtcs.map { "\($0.prefix(2)) \($0.suffix(2))" }.joined(separator: " ") + "\r"
        case "07": return "47 00\r"
        case "04": dtcs = []; return "44\r"
        case "0902": return "014\r0: 49 02 01 4D 41 33\r1: 46 4A 45 42 31 53 30\r2: 31 32 33 34 35 36 37\r"
        default: return "NO DATA\r"
        }
    }

    func disconnect() {}
}
