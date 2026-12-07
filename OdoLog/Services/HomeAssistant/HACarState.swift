import Foundation

/// Works out car state, warm-up, turbo cool-down and battery health from OBD samples.
nonisolated struct HACarStateTracker: Codable, Equatable {
    static let runningRPM = 300.0
    static let warmCoolant = 75.0
    /// A "hard" pull: this much boost (kPa above outside air), or high load at high RPM.
    static let hardBoost = 40.0
    static let hardLoad = 80.0
    static let hardRPM = 2500.0
    /// Cool-down applies after a hard pull in the last 5 minutes, for the first 90 s of idling.
    static let cooldownWindow: TimeInterval = 5 * 60
    static let cooldownIdle: TimeInterval = 90
    static let lowVoltageOff = 12.2
    static let lowVoltageRunning = 13.5
    /// Charging voltage settles after the first minute.
    static let runningSettle: TimeInterval = 60

    enum CarState: String { case parked, ignitionOn = "ignition_on", idling, driving }

    struct Sample {
        var speed: Double?
        var rpm: Double?
        var coolant: Double?
        var load: Double?
        var boost: Double?
        var voltage: Double?
    }

    // Kept across launches.
    var batteryAtStart: Double?
    var batteryAtStartDate: Date?
    var batteryRunning: Double?
    var batteryRunningDate: Date?

    // This connection only.
    var lastHardAt: Date?
    var idleSince: Date?
    var engineStartedAt: Date?
    var preCrankVoltage: Double?
    var runningAverage: Double?

    enum CodingKeys: String, CodingKey {
        case batteryAtStart, batteryAtStartDate, batteryRunning, batteryRunningDate
    }

    static func isRunning(_ s: Sample) -> Bool { (s.rpm ?? 0) > runningRPM }

    mutating func update(_ s: Sample, now: Date) {
        guard Self.isRunning(s) else {
            engineStartedAt = nil
            idleSince = nil
            runningAverage = nil
            if let v = s.voltage { preCrankVoltage = v }
            return
        }
        if engineStartedAt == nil {
            engineStartedAt = now
            if let v = preCrankVoltage {
                batteryAtStart = v
                batteryAtStartDate = now
            }
            preCrankVoltage = nil
        }
        if let v = s.voltage, let started = engineStartedAt, now.timeIntervalSince(started) >= Self.runningSettle {
            let avg = runningAverage.map { $0 * 0.8 + v * 0.2 } ?? v
            runningAverage = avg
            batteryRunning = (avg * 100).rounded() / 100
            batteryRunningDate = now
        }
        if (s.boost ?? -.infinity) >= Self.hardBoost || ((s.load ?? 0) >= Self.hardLoad && (s.rpm ?? 0) >= Self.hardRPM) {
            lastHardAt = now
        }
        if (s.speed ?? 0) < 2 {
            if idleSince == nil { idleSince = now }
        } else {
            idleSince = nil
        }
    }

    /// The adapter went away: the engine is off as far as we know.
    mutating func disconnected() {
        engineStartedAt = nil
        idleSince = nil
        lastHardAt = nil
        preCrankVoltage = nil
        runningAverage = nil
    }

    func carState(_ s: Sample) -> CarState {
        if (s.speed ?? 0) >= 2 { return .driving }
        return Self.isRunning(s) ? .idling : .ignitionOn
    }

    func warmedUp(_ s: Sample) -> Bool? {
        s.coolant.map { $0 >= Self.warmCoolant }
    }

    func turboCooldown(_ s: Sample, now: Date) -> Bool {
        guard Self.isRunning(s), let idleSince, let lastHardAt,
              now.timeIntervalSince(lastHardAt) <= Self.cooldownWindow else { return false }
        return now.timeIntervalSince(idleSince) < Self.cooldownIdle
    }

    /// Low below 12.2 V at the last start (engine off) or 13.5 V while running.
    var lowBattery: Bool? {
        guard batteryAtStart != nil || batteryRunning != nil else { return nil }
        return (batteryAtStart.map { $0 < Self.lowVoltageOff } ?? false)
            || (batteryRunning.map { $0 < Self.lowVoltageRunning } ?? false)
    }

    // MARK: Persistence

    private static let key = "odolog.ha2.battery"

    static func load(_ defaults: UserDefaults = .standard) -> HACarStateTracker {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(Self.self, from: $0) } ?? HACarStateTracker()
    }

    func save(_ defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) { defaults.set(data, forKey: Self.key) }
    }
}
