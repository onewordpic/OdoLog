import Foundation
import Observation
import UIKit

struct DiagnosticCode: Identifiable, Hashable {
    var id: String { code + (pending ? "-p" : "") }
    let code: String
    let pending: Bool
    var description: String { DTCLibrary.describe(code) }
    var severity: DTCLibrary.Severity { DTCLibrary.severity(code) }
}

/// A drive recorded from live OBD data.
struct RecordedDrive {
    var startedAt = Date()
    var distanceKm: Double = 0
    var fuelLitres: Double = 0
    var hasFuelData = false
    var maxSpeed: Double = 0
    var movingSeconds: Double = 0
    var startOdo: Double?
    /// Highest boost above atmospheric pressure, in kPa (needs the intake pressure PID).
    var maxBoost: Double?
    var maxCoolant: Double?
    /// Engine running but not moving.
    var idleSeconds: Double = 0
    var endedAt: Date?

    var duration: TimeInterval { (endedAt ?? Date()).timeIntervalSince(startedAt) }
    var averageSpeed: Double { movingSeconds > 0 ? distanceKm / (movingSeconds / 3600) : 0 }
    var kmPerLitre: Double? { hasFuelData && fuelLitres > 0.01 ? distanceKm / fuelLitres : nil }
}

/// Connection, live polling, fault codes and drive recording for one Bluetooth LE
/// ELM327 adapter (or the built-in demo adapter).
@Observable
final class OBDSession {
    static let shared = OBDSession()

    enum Status: Equatable {
        case disconnected, connecting(String), initializing, live, failed(String)
        var isConnected: Bool { self == .live }
    }

    let ble = BLEManager()
    var status: Status = .disconnected
    var adapterName: String?
    var values: [PID: Double] = [:]
    var vin: String?
    var codes: [DiagnosticCode] = []
    var lastCodeScan: Date?
    var isScanningCodes = false
    var drive: RecordedDrive?
    var vehicleId: UUID?

    /// Used for the "last logged odometer + distance driven" fallback.
    @ObservationIgnored weak var store: OdoLogStore?
    @ObservationIgnored private var elm: ELM327?
    @ObservationIgnored private var pollTask: Task<Void, Never>?
    @ObservationIgnored private var lastSample: Date?
    @ObservationIgnored private var busy = false
    @ObservationIgnored private var fuelType: FuelType = .petrol
    @ObservationIgnored private var gears = GearEstimator()
    @ObservationIgnored private var gearSamplesSinceSave = 0
    /// Called after every polling cycle (auto-record uses it).
    @ObservationIgnored var onSample: (() -> Void)?
    /// Called when the adapter drops out on its own (usually the ignition going off).
    @ObservationIgnored var onDrop: (() -> Void)?
    /// Called just before a manual disconnect, while any drive is still in progress.
    @ObservationIgnored var onWillDisconnect: (() -> Void)?

    private static let lastVehicleKey = "odolog.obd.lastVehicle"
    /// Vehicle the adapter was last used with; auto-connect reuses it.
    static var lastVehicleId: UUID? { UserDefaults.standard.string(forKey: lastVehicleKey).flatMap(UUID.init) }

    /// Estimated gear from speed ÷ RPM, learned per vehicle ("N" when coasting/idle).
    var gear: String? { gears.gear(speed: values[.speed], rpm: values[.rpm]) }
    var learnedGearCount: Int { gears.learnedGearCount }

    /// Intake pressure above the outside air (negative is vacuum). Uses the barometric
    /// PID when the car has it, otherwise sea-level pressure.
    var boost: Double? {
        values[.intakeMAP].map { $0 - (values[.baroPressure] ?? 101.3) }
    }

    /// Fast PIDs every cycle; slow ones every few cycles.
    private let fastPIDs: [PID] = [.speed, .rpm, .throttle, .engineLoad, .maf, .fuelRate]
    private let slowPIDs: [PID] = [.coolantTemp, .fuelLevel, .moduleVoltage, .intakeTemp, .oilTemp, .ambientTemp, .intakeMAP, .odometer, .distanceSinceClear, .baroPressure]

    // MARK: Connection

    func connect(_ adapter: DiscoveredAdapter, vehicle: Vehicle?) async {
        status = .connecting(adapter.name)
        do {
            let t = try await ble.connect(adapter)
            t.onDisconnect = { [weak self] in
                Task { @MainActor in self?.handleDrop() }
            }
            await start(with: t, vehicle: vehicle)
        } catch {
            status = .failed(error.localizedDescription)
        }
    }

    /// Reconnects to the adapter used last time, without scanning.
    func reconnectLast(vehicle: Vehicle?) async {
        guard let id = ble.lastAdapterId else { return }
        await connect(DiscoveredAdapter(id: id, name: "OBD adapter", rssi: 0), vehicle: vehicle)
    }

    var canReconnect: Bool { ble.lastAdapterId != nil }

    /// Takes over a connection that iOS made on its own (auto-connect).
    func adopt(_ transport: BLETransport, vehicle: Vehicle?) async {
        guard !status.isConnected else { return }
        status = .connecting(transport.name)
        transport.onDisconnect = { [weak self] in
            Task { @MainActor in self?.handleDrop() }
        }
        await start(with: transport, vehicle: vehicle)
    }

    func connectDemo(vehicle: Vehicle?) async {
        status = .connecting("Demo adapter")
        let odo = vehicle.flatMap { store?.lastOdo(for: $0.id) } ?? 24_816
        await start(with: SimulatedTransport(startOdometer: odo), vehicle: vehicle)
    }

    private func start(with transport: OBDTransport, vehicle: Vehicle?) async {
        adapterName = transport.name
        vehicleId = vehicle?.id
        if let id = vehicle?.id, !(transport is SimulatedTransport) {
            UserDefaults.standard.set(id.uuidString, forKey: Self.lastVehicleKey)
        }
        fuelType = vehicle?.fuelType ?? .petrol
        gears = vehicle.map { GearEstimator.load(for: $0.id) } ?? GearEstimator()
        status = .initializing
        let elm = ELM327(transport: transport)
        do {
            try await elm.initialize()
            self.elm = elm
            vin = await elm.readVIN()
            values = [:]
            status = .live
            HACarSync.shared.obdConnectionChanged()
            UIApplication.shared.isIdleTimerDisabled = true
            startPolling()
            await scanCodes()
        } catch {
            transport.disconnect()
            status = .failed(error.localizedDescription)
        }
    }

    func disconnect() {
        onWillDisconnect?()
        if let id = vehicleId { gears.save(for: id) }
        pollTask?.cancel()
        pollTask = nil
        elm?.transport.disconnect()
        elm = nil
        drive = nil
        status = .disconnected
        UIApplication.shared.isIdleTimerDisabled = false
        persistReadings()
        HACarSync.shared.obdConnectionChanged()
        if !DriveLiveActivity.dashboardOpen { DriveLiveActivity.end() }
    }

    private func handleDrop() {
        guard status == .live else { return }
        pollTask?.cancel()
        elm = nil
        persistReadings()
        UIApplication.shared.isIdleTimerDisabled = false
        status = .failed("Lost connection to the adapter.")
        onDrop?()
        HACarSync.shared.obdConnectionChanged()
        if drive == nil, !DriveLiveActivity.dashboardOpen { DriveLiveActivity.end() }
    }

    // MARK: Polling

    private func startPolling() {
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            var cycle = 0
            while !Task.isCancelled {
                guard let self, let elm = self.elm else { return }
                if !self.busy {
                    var pids = self.fastPIDs
                    if cycle % 5 == 0 { pids += self.slowPIDs }
                    for pid in pids where elm.isSupported(pid) {
                        if Task.isCancelled || self.busy { break }
                        if let v = try? await elm.read(pid) { self.values[pid] = v }
                    }
                    if cycle % 5 == 0, !elm.isSupported(.moduleVoltage), let v = await elm.batteryVoltage() {
                        self.values[.moduleVoltage] = v
                    }
                    self.learnGear()
                    self.integrateDrive()
                    self.onSample?()
                    HACarSync.shared.obdSampled(self)
                    self.pushLiveActivity()
                    cycle += 1
                }
                try? await Task.sleep(for: .milliseconds(150))
            }
        }
    }

    private func learnGear() {
        guard let speed = values[.speed], let rpm = values[.rpm] else { return }
        gears.learn(speed: speed, rpm: rpm, throttle: values[.throttle])
        gearSamplesSinceSave += 1
        if gearSamplesSinceSave >= 100, let id = vehicleId {
            gears.save(for: id)
            gearSamplesSinceSave = 0
        }
    }

    /// Integrates speed and fuel flow since the previous sample.
    private func integrateDrive() {
        let now = Date()
        defer { lastSample = now }
        guard var d = drive, let last = lastSample else { return }
        let dt = min(now.timeIntervalSince(last), 5)
        let speed = values[.speed] ?? 0
        d.distanceKm += speed * dt / 3600
        if speed > 1 { d.movingSeconds += dt }
        d.maxSpeed = max(d.maxSpeed, speed)
        if speed < 2, (values[.rpm] ?? 0) > 300 { d.idleSeconds += dt }
        if let coolant = values[.coolantTemp] { d.maxCoolant = max(d.maxCoolant ?? coolant, coolant) }
        if let boost { d.maxBoost = max(d.maxBoost ?? boost, boost) }
        if let rate = values[.fuelRate] {
            d.fuelLitres += rate * dt / 3600
            d.hasFuelData = true
        } else if let maf = values[.maf], fuelType == .petrol {
            // Petrol runs near stoichiometric: grams of air ÷ 14.7 ÷ 745 g/L.
            // Diesels run lean with a varying air-fuel ratio, so air flow can't give fuel
            // for them; without the fuel-rate PID their fuel comes from distance and km/L.
            d.fuelLitres += maf / 14.7 / 745 * dt
            d.hasFuelData = true
        }
        drive = d
    }

    // MARK: Readings

    /// The car's own odometer (PID A6) when it reports one, otherwise your last logged
    /// reading plus the distance driven since connecting.
    var currentOdometer: (value: Double, isEstimate: Bool)? {
        if let o = values[.odometer] { return (o, false) }
        guard let id = vehicleId, let base = store?.lastOdo(for: id) ?? Self.savedOdometer(for: id) else { return nil }
        return (base + (drive?.distanceKm ?? 0), true)
    }

    /// Last fuel level (0–100) read for a vehicle, kept on this iPhone.
    static func savedFuelLevel(for id: UUID) -> Double? {
        UserDefaults.standard.object(forKey: "obd.fuel.\(id.uuidString)") as? Double
    }

    static func savedOdometer(for id: UUID) -> Double? {
        UserDefaults.standard.object(forKey: "obd.odo.\(id.uuidString)") as? Double
    }

    private func persistReadings() {
        guard let id = vehicleId else { return }
        if let o = values[.odometer] { UserDefaults.standard.set(o, forKey: "obd.odo.\(id.uuidString)") }
        if let f = values[.fuelLevel] { UserDefaults.standard.set(f, forKey: "obd.fuel.\(id.uuidString)") }
    }

    // MARK: Fault codes

    func scanCodes() async {
        guard let elm else { return }
        isScanningCodes = true
        busy = true
        defer { busy = false; isScanningCodes = false }
        var found: [DiagnosticCode] = []
        if let stored = try? await elm.readDTCs() { found += stored.map { DiagnosticCode(code: $0, pending: false) } }
        if let pending = try? await elm.readDTCs(pending: true) {
            found += pending.filter { p in !found.contains { $0.code == p } }.map { DiagnosticCode(code: $0, pending: true) }
        }
        codes = found
        lastCodeScan = .now
    }

    func clearCodes() async throws {
        guard let elm else { throw OBDError(message: "Not connected.") }
        busy = true
        defer { busy = false }
        try await elm.clearDTCs()
        codes = []
        await scanCodes()
    }

    // MARK: Drive recording

    func startDrive() {
        var d = RecordedDrive()
        d.startOdo = currentOdometer?.value
        drive = d
        lastSample = Date()
        let name = vehicleId.flatMap { store?.vehicle(id: $0)?.displayName } ?? adapterName ?? "Drive"
        DriveLiveActivity.ensureStarted(vehicleName: name)
        pushLiveActivity()
    }

    func finishDrive() -> RecordedDrive? {
        defer {
            drive = nil
            if !DriveLiveActivity.dashboardOpen { DriveLiveActivity.end() }
        }
        persistReadings()
        if var finished = drive {
            finished.endedAt = .now
            drive = finished
            HACarSync.shared.driveFinished(finished, vehicleID: vehicleId)
        }
        return drive
    }

    /// While recording (and the Drive dashboard isn't feeding its own numbers), keep the
    /// Dynamic Island current.
    private func pushLiveActivity() {
        guard let drive, !DriveLiveActivity.dashboardOpen else { return }
        DriveLiveActivity.update(speedKmh: values[.speed], gear: gear, distanceKm: drive.distanceKm, recording: true)
    }
}
