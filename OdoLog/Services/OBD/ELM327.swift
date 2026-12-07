import Foundation

/// Standard SAE J1979 mode 01 PIDs we read live.
enum PID: String, CaseIterable, Identifiable {
    case engineLoad = "04"
    case coolantTemp = "05"
    case intakeMAP = "0B"
    case rpm = "0C"
    case speed = "0D"
    case intakeTemp = "0F"
    case maf = "10"
    case throttle = "11"
    case runTime = "1F"
    case distanceSinceClear = "31"
    case baroPressure = "33"
    case fuelLevel = "2F"
    case moduleVoltage = "42"
    case ambientTemp = "46"
    case oilTemp = "5C"
    case fuelRate = "5E"
    case odometer = "A6"

    var id: String { rawValue }
    var number: Int { Int(rawValue, radix: 16)! }

    var label: String {
        switch self {
        case .engineLoad: "Engine load"
        case .coolantTemp: "Coolant"
        case .intakeMAP: "Intake pressure"
        case .rpm: "RPM"
        case .speed: "Speed"
        case .intakeTemp: "Intake air"
        case .maf: "Air flow"
        case .throttle: "Throttle"
        case .runTime: "Run time"
        case .distanceSinceClear: "Since codes cleared"
        case .baroPressure: "Barometric"
        case .fuelLevel: "Fuel level"
        case .moduleVoltage: "Battery"
        case .ambientTemp: "Outside"
        case .oilTemp: "Oil temp"
        case .fuelRate: "Fuel rate"
        case .odometer: "Odometer"
        }
    }

    var unit: String {
        switch self {
        case .engineLoad, .throttle, .fuelLevel: "%"
        case .coolantTemp, .intakeTemp, .ambientTemp, .oilTemp: "°C"
        case .intakeMAP, .baroPressure: "kPa"
        case .rpm: "rpm"
        case .speed: "km/h"
        case .maf: "g/s"
        case .runTime: "s"
        case .distanceSinceClear, .odometer: "km"
        case .moduleVoltage: "V"
        case .fuelRate: "L/h"
        }
    }

    var symbol: String {
        switch self {
        case .engineLoad: "gauge.with.dots.needle.67percent"
        case .coolantTemp: "thermometer.medium"
        case .intakeMAP: "wind"
        case .rpm: "gauge.with.needle"
        case .speed: "speedometer"
        case .intakeTemp: "wind"
        case .maf: "aqi.low"
        case .throttle: "pedal.accelerator"
        case .runTime: "timer"
        case .distanceSinceClear: "road.lanes"
        case .baroPressure: "barometer"
        case .fuelLevel: "fuelpump.fill"
        case .moduleVoltage: "minus.plus.batteryblock.fill"
        case .ambientTemp: "sun.max.fill"
        case .oilTemp: "drop.fill"
        case .fuelRate: "flame.fill"
        case .odometer: "road.lanes"
        }
    }

    /// Gauge range for display.
    var range: ClosedRange<Double> {
        switch self {
        case .rpm: 0...7000
        case .speed: 0...200
        case .coolantTemp, .oilTemp: 40...130
        case .moduleVoltage: 10...16
        case .intakeMAP: 0...255
        case .baroPressure: 60...110
        case .maf: 0...200
        case .fuelRate: 0...30
        default: 0...100
        }
    }

    /// Decode data bytes (after the `41 XX` header) into a value.
    func decode(_ b: [UInt8]) -> Double? {
        func a(_ i: Int) -> Double? { i < b.count ? Double(b[i]) : nil }
        switch self {
        case .engineLoad, .throttle, .fuelLevel: return a(0).map { $0 * 100 / 255 }
        case .coolantTemp, .intakeTemp, .ambientTemp, .oilTemp: return a(0).map { $0 - 40 }
        case .intakeMAP, .baroPressure, .speed: return a(0)
        case .rpm: guard let x = a(0), let y = a(1) else { return nil }; return (256 * x + y) / 4
        case .maf: guard let x = a(0), let y = a(1) else { return nil }; return (256 * x + y) / 100
        case .runTime, .distanceSinceClear: guard let x = a(0), let y = a(1) else { return nil }; return 256 * x + y
        case .moduleVoltage: guard let x = a(0), let y = a(1) else { return nil }; return (256 * x + y) / 1000
        case .fuelRate: guard let x = a(0), let y = a(1) else { return nil }; return (256 * x + y) / 20
        case .odometer:
            guard b.count >= 4 else { return nil }
            return Double(UInt32(b[0]) << 24 | UInt32(b[1]) << 16 | UInt32(b[2]) << 8 | UInt32(b[3])) / 10
        }
    }
}

/// Talks the ELM327 AT/OBD dialect over any transport.
final class ELM327 {
    let transport: OBDTransport
    private(set) var protocolNumber: String = ""
    private(set) var supported: Set<Int> = []

    init(transport: OBDTransport) { self.transport = transport }

    var isCAN: Bool {
        // Protocols 6–9 and A–C are ISO 15765 CAN.
        let p = protocolNumber.replacingOccurrences(of: "A", with: "", options: .anchored)
        return ["6", "7", "8", "9", "A", "B", "C"].contains(p.uppercased())
    }

    func initialize() async throws {
        _ = try? await transport.send("ATZ", timeout: 3)
        for cmd in ["ATE0", "ATL0", "ATS0", "ATH0", "ATAT1", "ATSP0"] {
            _ = try await transport.send(cmd, timeout: 2)
        }
        // First query triggers protocol search; allow it time.
        let probe = try await transport.send("0100", timeout: 12)
        if probe.uppercased().contains("UNABLE TO CONNECT") || probe.uppercased().contains("NO DATA") && !probe.contains("41") {
            throw OBDError(message: "Adapter found, but the car didn't answer. Turn the ignition on and try again.")
        }
        protocolNumber = (try? await transport.send("ATDPN", timeout: 2))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        supported = try await readSupportedPIDs(first: probe)
    }

    private func readSupportedPIDs(first: String) async throws -> Set<Int> {
        var set = Set<Int>()
        var response: String? = first
        var base = 0
        while base <= 0xA0, let r = response, let bytes = Self.payload(r, mode: 0x41, pid: base), bytes.count >= 4 {
            let mask = UInt32(bytes[0]) << 24 | UInt32(bytes[1]) << 16 | UInt32(bytes[2]) << 8 | UInt32(bytes[3])
            for bit in 0..<32 where mask & (1 << (31 - UInt32(bit))) != 0 {
                set.insert(base + bit + 1)
            }
            let next = base + 0x20
            guard set.contains(next) else { break }
            base = next
            response = try? await transport.send(String(format: "01%02X", base), timeout: 3)
        }
        return set
    }

    func isSupported(_ pid: PID) -> Bool { supported.isEmpty ? pid.number < 0x20 : supported.contains(pid.number) }

    func read(_ pid: PID) async throws -> Double? {
        let r = try await transport.send("01" + pid.rawValue, timeout: 2.5)
        guard let bytes = Self.payload(r, mode: 0x41, pid: pid.number) else { return nil }
        return pid.decode(bytes)
    }

    func batteryVoltage() async -> Double? {
        guard let r = try? await transport.send("ATRV", timeout: 2) else { return nil }
        return Double(r.filter { "0123456789.".contains($0) })
    }

    func readDTCs(pending: Bool = false) async throws -> [String] {
        let mode = pending ? "07" : "03"
        let r = try await transport.send(mode, timeout: 6)
        return Self.parseDTCs(r, responseMode: pending ? 0x47 : 0x43, isCAN: isCAN)
    }

    func clearDTCs() async throws {
        let r = try await transport.send("04", timeout: 6)
        guard r.contains("44") else { throw OBDError(message: "The car refused to clear codes. Engine must be off with ignition on.") }
    }

    func readVIN() async -> String? {
        guard let r = try? await transport.send("0902", timeout: 5) else { return nil }
        let hex = Self.hexBytes(Self.cleanLines(r).filter { $0.count > 3 }.joined())
        guard let start = hex.firstIndex(of: 0x49) else { return nil }
        let chars = hex[start...].dropFirst(3).filter { (0x30...0x5A).contains($0) }
        let vin = String(bytes: chars.suffix(17), encoding: .ascii)
        return vin?.count == 17 ? vin : nil
    }

    // MARK: Parsing

    static func cleanLines(_ raw: String) -> [String] {
        raw.uppercased()
            .replacingOccurrences(of: "SEARCHING...", with: "")
            .components(separatedBy: CharacterSet(charactersIn: "\r\n"))
            .map { line -> String in
                var l = line.replacingOccurrences(of: " ", with: "")
                // CAN multi-frame lines look like "0:4902..." — drop the index.
                if let colon = l.firstIndex(of: ":") { l = String(l[l.index(after: colon)...]) }
                return l
            }
            .filter { !$0.isEmpty && $0.allSatisfy(\.isHexDigit) }
    }

    static func hexBytes(_ s: String) -> [UInt8] {
        var out: [UInt8] = []
        var i = s.startIndex
        while let j = s.index(i, offsetBy: 2, limitedBy: s.endIndex), i != s.endIndex {
            if let b = UInt8(s[i..<j], radix: 16) { out.append(b) }
            i = j
        }
        return out
    }

    /// Data bytes following `mode pid` in the first ECU line that answered.
    static func payload(_ raw: String, mode: UInt8, pid: Int) -> [UInt8]? {
        for line in cleanLines(raw) {
            let b = hexBytes(line)
            if let i = b.firstIndex(of: mode), i + 1 < b.count, Int(b[i + 1]) == pid {
                return Array(b[(i + 2)...])
            }
        }
        return nil
    }

    static func parseDTCs(_ raw: String, responseMode: UInt8, isCAN: Bool) -> [String] {
        var codes: [String] = []
        let lines = cleanLines(raw).filter { $0.count > 3 } // drop CAN byte-count header lines
        var bytes: [UInt8] = []
        for (n, line) in lines.enumerated() {
            var b = hexBytes(line)
            if let i = b.firstIndex(of: responseMode), n == 0 || !isCAN {
                b = Array(b[(i + 1)...])
                if isCAN, !b.isEmpty { b.removeFirst() } // count byte
            }
            bytes += b
        }
        var i = 0
        while i + 1 < bytes.count {
            let a = bytes[i], b = bytes[i + 1]
            i += 2
            if a == 0 && b == 0 { continue }
            let system = ["P", "C", "B", "U"][Int(a >> 6)]
            let code = system + String(a >> 4 & 0x3) + String(format: "%01X%02X", a & 0x0F, b)
            if !codes.contains(code) { codes.append(code) }
        }
        return codes
    }
}
