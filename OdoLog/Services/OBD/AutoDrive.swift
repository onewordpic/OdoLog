import CoreMotion
import Foundation
import Observation
import UIKit
import UserNotifications

/// Auto-connect and auto-record. When on:
/// - OdoLog keeps a standing Bluetooth request to your last adapter, so iOS connects as soon
///   as it powers up with the ignition, even with OdoLog in the background.
/// - iPhone motion detection ("you're in a vehicle") retries the connection while OdoLog is open.
/// - Once connected, a drive starts recording above 8 km/h and is saved as a trip after
///   3 minutes stopped or when the adapter switches off.
@Observable
final class AutoDrive {
    static let shared = AutoDrive()
    static let enabledKey = "odolog.autoDrive"

    static let startSpeedKmh = 8.0
    static let stopAfter: TimeInterval = 180
    static let minimumKm = 0.3

    var enabled: Bool {
        didSet {
            UserDefaults.standard.set(enabled, forKey: Self.enabledKey)
            enabled ? arm() : disarm()
        }
    }
    /// Short note about the last automatic save, for the OBD screen.
    var lastSaved: String?

    @ObservationIgnored private weak var store: OdoLogStore?
    @ObservationIgnored private let motion = CMMotionActivityManager()
    @ObservationIgnored private var motionRunning = false
    @ObservationIgnored private var hooked = false
    @ObservationIgnored private var autoStarted = false
    @ObservationIgnored private var stillSince: Date?
    @ObservationIgnored private var lastAttempt = Date.distantPast

    private init() {
        enabled = UserDefaults.standard.bool(forKey: Self.enabledKey)
    }

    /// Call at launch and when returning to the foreground. Does nothing (and doesn't touch
    /// Bluetooth) unless auto mode is on.
    func start(store: OdoLogStore) {
        self.store = store
        if enabled { arm() }
    }

    private var obd: OBDSession { OBDSession.shared }

    private var vehicle: Vehicle? {
        guard let store else { return nil }
        // The car by default; a vehicle you connected by hand that's also a car wins.
        let cars = store.vehicles.filter { $0.icon == .car }
        return cars.first { $0.id == OBDSession.lastVehicleId } ?? cars.first
            ?? store.vehicles.first { $0.id == OBDSession.lastVehicleId } ?? store.vehicles.first
    }

    private func hook() {
        guard !hooked else { return }
        hooked = true
        obd.store = store
        obd.ble.onAutoConnect = { [weak self] transport in
            guard let self, self.enabled else { return }
            Task { await self.obd.adopt(transport, vehicle: self.vehicle) }
        }
        obd.onSample = { [weak self] in self?.tick() }
        obd.onDrop = { [weak self] in self?.adapterDropped() }
        obd.onWillDisconnect = { [weak self] in self?.saveIfAuto() }
    }

    private func arm() {
        hook()
        if !obd.status.isConnected { obd.ble.armAutoConnect() }
        startMotion()
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    private func disarm() {
        if hooked { obd.ble.disarmAutoConnect() }
        motion.stopActivityUpdates()
        motionRunning = false
    }

    // MARK: Motion

    private func startMotion() {
        guard !motionRunning, CMMotionActivityManager.isActivityAvailable() else { return }
        motionRunning = true
        motion.startActivityUpdates(to: .main) { [weak self] activity in
            guard let self, let activity, activity.automotive, activity.confidence != .low else { return }
            self.drivingDetected()
        }
    }

    private func drivingDetected() {
        guard enabled, obd.canReconnect, Date().timeIntervalSince(lastAttempt) > 60 else { return }
        switch obd.status {
        case .live, .connecting, .initializing: return
        default: break
        }
        lastAttempt = .now
        Task { await obd.reconnectLast(vehicle: vehicle) }
    }

    // MARK: Recording

    private func tick() {
        guard enabled else { return }
        let speed = obd.values[.speed] ?? 0
        guard obd.drive != nil else {
            if speed >= Self.startSpeedKmh {
                obd.startDrive()
                autoStarted = true
                stillSince = nil
            }
            return
        }
        guard autoStarted else { return } // a drive you started by hand is yours to finish
        if speed < 2 {
            if let since = stillSince {
                if Date().timeIntervalSince(since) >= Self.stopAfter { saveIfAuto() }
            } else {
                stillSince = .now
            }
        } else {
            stillSince = nil
        }
    }

    private func adapterDropped() {
        saveIfAuto()
        if enabled { obd.ble.armAutoConnect() }
    }

    private func saveIfAuto() {
        guard autoStarted else { return }
        autoStarted = false
        stillSince = nil
        guard let vehicleID = obd.vehicleId, let drive = obd.finishDrive(), drive.distanceKm >= Self.minimumKm else { return }
        Task { await save(drive, vehicleID: vehicleID) }
    }

    private func save(_ drive: RecordedDrive, vehicleID: UUID) async {
        guard let store else { return }
        var notes = "Auto-recorded via OBD · avg \(Int(drive.averageSpeed.rounded())) km/h · max \(Int(drive.maxSpeed.rounded())) km/h"
        if drive.hasFuelData { notes += " · ≈\(Format.litres(drive.fuelLitres))" }
        let start = drive.startOdo.map { ($0 * 10).rounded() / 10 }
        do {
            try await store.addTrip(
                vehicleId: vehicleID,
                date: drive.startedAt,
                purpose: "Drive",
                notes: notes,
                startOdo: start,
                endOdo: start.map { (($0 + drive.distanceKm) * 10).rounded() / 10 },
                tolls: nil
            )
            let summary = "Saved a \(Format.km(drive.distanceKm)) drive"
            lastSaved = "\(summary) at \(Date().formatted(date: .omitted, time: .shortened))"
            notify(summary + ".")
        } catch {
            lastSaved = "Couldn't save the drive: \(error.localizedDescription)"
        }
    }

    private func notify(_ body: String) {
        guard UIApplication.shared.applicationState != .active else { return }
        let content = UNMutableNotificationContent()
        content.title = "Trip recorded"
        content.body = body
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: "odolog.autodrive.\(UUID().uuidString)", content: content, trigger: nil))
    }
}
