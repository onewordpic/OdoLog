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
    var speeds: [Double] = []

    var duration: TimeInterval { Date().timeIntervalSince(startedAt) }
    var averageSpeed: Double { movingSeconds > 0 ? distanceKm / (movingSeconds / 3600) : 0 }
    var kmPerLitre: Double? { hasFuelData && fuelLitres > 0.01 ? distanceKm / fuelLitres : nil }
}

/// Connection, live polling, fault codes and trip recording for one adapter.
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
    var history: [PID: [Double]] = [:]
    var vin: String?
    var codes: [DiagnosticCode] = []
    var lastCodeScan: Date?
    var isScanningCodes = false
    var drive: RecordedDrive?
    var vehicleId: String?
    var useDemo = UserDefaults.standard.bool(forKey: "odolog.obd.demo") {
        didSet { UserDefaults.standard.set(useDemo, forKey: "odolog.obd.demo") }
    }

    @ObservationIgnored private var elm: ELM327?
    @ObservationIgnored private var pollTask: Task<Void, Never>?
    @ObservationIgnored private var lastSample: Date?
    @ObservationIgnored private var busy = false
    @ObservationIgnored private var fuelType: FuelType = .petrol

    /// Fast PIDs every cycle; slow ones every few cycles.
    private let fastPIDs: [PID] = [.speed, .rpm, .throttle, .engineLoad, .maf, .fuelRate]
    private let slowPIDs: [PID] = [.coolantTemp, .fuelLevel, .moduleVoltage, .intakeTemp, .oilTemp, .ambientTemp, .intakeMAP, .odometer, .distanceSinceClear]

    var supportsOdometer: Bool { values[.odometer] != nil }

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

    func connectDemo(vehicle: Vehicle?) async {
        status = .connecting("Demo adapter")
        let odo = vehicle.flatMap { AppStore.shared.latestOdo(for: $0.id) } ?? 24_816
        await start(with: SimulatedTransport(startOdometer: odo), vehicle: vehicle)
    }

    private func start(with transport: OBDTransport, vehicle: Vehicle?) async {
        adapterName = transport.name
        vehicleId = vehicle?.id
        fuelType = vehicle?.fuelType ?? .petrol
        status = .initializing
        let elm = ELM327(transport: transport)
        do {
            try await elm.initialize()
            self.elm = elm
            vin = await elm.readVIN()
            values = [:]
            history = [:]
            status = .live
            UIApplication.shared.isIdleTimerDisabled = true
            startPolling()
            await scanCodes()
        } catch {
            transport.disconnect()
            status = .failed(error.localizedDescription)
        }
    }

    func disconnect() {
        pollTask?.cancel()
        pollTask = nil
        elm?.transport.disconnect()
        elm = nil
        status = .disconnected
        UIApplication.shared.isIdleTimerDisabled = false
        persistReadings()
    }

    private func handleDrop() {
        guard status == .live else { return }
        pollTask?.cancel()
        elm = nil
        persistReadings()
        UIApplication.shared.isIdleTimerDisabled = false
        status = .failed("Lost connection to the adapter.")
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
                        if let v = try? await elm.read(pid) { self.record(pid, v) }
                    }
                    if cycle % 5 == 0, !elm.isSupported(.moduleVoltage), let v = await elm.batteryVoltage() {
                        self.record(.moduleVoltage, v)
                    }
                    self.integrateDrive()
                    cycle += 1
                }
                try? await Task.sleep(for: .milliseconds(150))
            }
        }
    }

    private func record(_ pid: PID, _ value: Double) {
        values[pid] = value
        var h = history[pid, default: []]
        h.append(value)
        if h.count > 60 { h.removeFirst(h.count - 60) }
        history[pid] = h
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
        if let rate = values[.fuelRate] {
            d.fuelLitres += rate * dt / 3600
            d.hasFuelData = true
        } else if let maf = values[.maf], fuelType != .electric, fuelType != .cng {
            // Stoichiometric estimate: grams of air ÷ AFR ÷ fuel density.
            let (afr, density) = fuelType == .diesel ? (14.5, 832.0) : (14.7, 745.0)
            d.fuelLitres += maf / afr / density * dt
            d.hasFuelData = true
        }
        if d.speeds.count < 2000 { d.speeds.append(speed) }
        drive = d
    }

    // MARK: Readings → app

    /// Best odometer reading: the car's own (PID A6) or last log + distance driven.
    var currentOdometer: (value: Double, isEstimate: Bool)? {
        if let o = values[.odometer] { return (o, false) }
        guard let id = vehicleId, let base = AppStore.shared.latestOdo(for: id) else { return nil }
        return (base + (drive?.distanceKm ?? 0), true)
    }

    private func persistReadings() {
        guard let id = vehicleId else { return }
        if let o = values[.odometer] { AppStore.shared.obdOdometer[id] = o }
        if let f = values[.fuelLevel] { AppStore.shared.obdFuelLevel[id] = f }
    }

    func snapshotReadings() { persistReadings() }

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

    // MARK: Trip recording

    func startDrive() {
        var d = RecordedDrive()
        d.startOdo = currentOdometer?.value
        drive = d
        lastSample = Date()
    }

    func finishDrive() -> RecordedDrive? {
        defer { drive = nil }
        persistReadings()
        return drive
    }
}
