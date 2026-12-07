import Foundation
import Observation
import UIKit

/// What you can choose to share, each on its own switch.
enum HAGroup: String, CaseIterable, Identifiable, Codable {
    case live, state, trips, fuel, odometer, health, location

    var id: String { rawValue }

    var title: String {
        switch self {
        case .live: "Live OBD"
        case .state: "Car state"
        case .trips: "Trip summary"
        case .fuel: "Fuel and costs"
        case .odometer: "Odometer"
        case .health: "Health"
        case .location: "Parked location"
        }
    }

    var detail: String {
        switch self {
        case .live: "Speed, RPM, temperatures, boost, voltage and every other reading your adapter supports."
        case .state: "Parked, idling or driving, engine running, warm-up, turbo cool-down and OBD connection."
        case .trips: "Distance, time, speeds, max boost and coolant, idle time — sent when a trip ends."
        case .fuel: "Last fill, km/L, range, this month's spend and cost per km."
        case .odometer: "Best-known odometer, last logged reading and distance since the last fill."
        case .health: "Battery voltage, trouble codes, next service and document expiry."
        case .location: "Where the car was parked, as a device tracker. Needs “Always” location access."
        }
    }

    static let defaults: Set<HAGroup> = Set(allCases).subtracting([.location])
}

/// Shares the car with Home Assistant as one mobile_app device. Runs next to the older
/// webhook (`HomeAssistantSync`), which keeps working unchanged.
@MainActor @Observable
final class HACarSync {
    static let shared = HACarSync()

    private enum Key {
        static let enabled = "odolog.ha2.enabled"
        static let url = "odolog.ha2.url"
        static let groups = "odolog.ha2.groups"
        static let interval = "odolog.ha2.interval"
        static let vehicle = "odolog.ha2.vehicle"
        static let registered = "odolog.ha2.registeredSensors"
        static let fingerprints = "odolog.ha2.fingerprints"
        static let lastSync = "odolog.ha2.lastSync"
        static let token = "token"
        static let registration = "registration"
    }

    static let intervalChoices = [10, 15, 30, 60]

    // MARK: Settings

    var isEnabled: Bool {
        didSet {
            defaults.set(isEnabled, forKey: Key.enabled)
            if isEnabled { refreshAll(force: false) }
        }
    }
    var baseURLText: String {
        didSet { defaults.set(baseURLText.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Key.url) }
    }
    var groups: Set<HAGroup> {
        didSet {
            defaults.set(groups.map(\.rawValue).sorted(), forKey: Key.groups)
            if !groups.subtracting(oldValue).isEmpty { refreshAll(force: false) }
        }
    }
    /// Seconds between live batches while the adapter is connected.
    var intervalSeconds: Int {
        didSet { defaults.set(intervalSeconds, forKey: Key.interval) }
    }
    /// The car to register (before registering). Nil: the car auto-drive uses.
    var vehicleID: UUID? {
        didSet { defaults.set(vehicleID?.uuidString, forKey: Key.vehicle) }
    }

    // MARK: Status

    private(set) var registration: HARegistration?
    private(set) var lastSyncAt: Date?
    private(set) var lastStatus: String?
    private(set) var lastFailed = false
    private(set) var queuedCount = 0
    private(set) var isBusy = false
    var hasToken: Bool { HAKeychain.string(Key.token) != nil }
    var baseURL: URL? { HAMobileAppClient.baseURL(from: baseURLText) }

    // MARK: Internals

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let client = HAMobileAppClient()
    @ObservationIgnored private weak var store: OdoLogStore?
    @ObservationIgnored private var outbox = HAOutbox.load()
    /// Unique ids Home Assistant already knows for this registration.
    @ObservationIgnored private var registered: Set<String>
    /// Last queued state + attributes per sensor, so unchanged values aren't sent again.
    @ObservationIgnored private var fingerprints: [String: String]
    @ObservationIgnored private var parkedTask: Task<Void, Never>?
    @ObservationIgnored private var retryTask: Task<Void, Never>?
    @ObservationIgnored private var retryDelay: TimeInterval = 30
    @ObservationIgnored private var flushing = false

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        isEnabled = defaults.bool(forKey: Key.enabled)
        baseURLText = defaults.string(forKey: Key.url) ?? ""
        let savedGroups = defaults.stringArray(forKey: Key.groups)?.compactMap(HAGroup.init(rawValue:))
        groups = savedGroups.map(Set.init) ?? HAGroup.defaults
        let interval = defaults.integer(forKey: Key.interval)
        intervalSeconds = interval > 0 ? interval : 15
        vehicleID = defaults.string(forKey: Key.vehicle).flatMap(UUID.init)
        registration = HAKeychain.string(Key.registration).flatMap {
            try? JSONDecoder().decode(HARegistration.self, from: Data($0.utf8))
        }
        registered = Set(defaults.stringArray(forKey: Key.registered) ?? [])
        fingerprints = defaults.dictionary(forKey: Key.fingerprints) as? [String: String] ?? [:]
        lastSyncAt = defaults.object(forKey: Key.lastSync) as? Date
        queuedCount = outbox.count
    }

    /// Call at launch and when OdoLog comes to the foreground: sends anything queued.
    func start(store: OdoLogStore) {
        self.store = store
        flush()
        schedule(from: store)
    }

    /// The car to offer for registration: your pick, else the car auto-drive connects to.
    func candidateVehicle(in store: OdoLogStore) -> Vehicle? {
        if let vehicleID, let v = store.vehicle(id: vehicleID) { return v }
        let cars = store.vehicles.filter { $0.icon == .car }
        return cars.first { $0.id == OBDSession.lastVehicleId } ?? cars.first ?? store.featured
    }

    /// The registered car, if it still exists.
    var registeredVehicle: Vehicle? {
        guard let registration else { return nil }
        return store?.vehicle(id: registration.vehicleID)
    }

    private var isActive: Bool { isEnabled && registration != nil }

    // MARK: Registration

    func register(token: String) async {
        guard let base = baseURL else { return fail(HAError.badURL.localizedDescription) }
        guard let store, let vehicle = candidateVehicle(in: store) else { return fail("Add a car in OdoLog first.") }
        let typed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        if !typed.isEmpty { HAKeychain.set(typed, for: Key.token) }
        guard let token = HAKeychain.string(Key.token) else {
            return fail("Paste a long-lived access token from your Home Assistant profile.")
        }
        isBusy = true
        defer { isBusy = false }
        let device = HAMobileAppClient.DeviceInfo(
            // A fresh id each time so Home Assistant never confuses it with an old registration.
            deviceID: UUID().uuidString,
            deviceName: vehicle.displayName,
            manufacturer: vehicle.make.flatMap { $0.isEmpty ? nil : $0 } ?? "OdoLog",
            model: vehicle.name,
            appVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1",
            osVersion: UIDevice.current.systemVersion
        )
        do {
            let reg = try await client.register(baseURL: base, token: token, device: device, vehicleID: vehicle.id)
            setRegistration(reg)
            lastStatus = "Registered as \(reg.deviceName)."
            lastFailed = false
            refreshAll(force: true)
        } catch {
            fail(error.localizedDescription)
        }
    }

    /// Forgets the registration on this iPhone. The device stays in Home Assistant until
    /// you delete it there.
    func forgetRegistration() {
        setRegistration(nil)
        outbox.removeAll()
        outbox.save()
        queuedCount = 0
        lastStatus = "Removed from this iPhone. Delete the OdoLog device in Home Assistant ▸ Settings ▸ Devices & services ▸ Mobile App."
        lastFailed = false
    }

    func forgetToken() {
        HAKeychain.set(nil, for: Key.token)
    }

    private func setRegistration(_ reg: HARegistration?) {
        registration = reg
        let json = reg.flatMap { try? JSONEncoder().encode($0) }.flatMap { String(data: $0, encoding: .utf8) }
        HAKeychain.set(json, for: Key.registration)
        registered = []
        fingerprints = [:]
        defaults.removeObject(forKey: Key.registered)
        defaults.removeObject(forKey: Key.fingerprints)
    }

    // MARK: Triggers

    /// OdoLog's data changed (a fill, a sync, reserve…). Coalesces bursts into one update.
    func schedule(from store: OdoLogStore) {
        self.store = store
        guard isActive else { return }
        parkedTask?.cancel()
        parkedTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            self?.refreshParked(force: false)
        }
    }

    /// Sends every enabled group now, even unchanged values, and waits for the result.
    func sendTest() async {
        guard registration != nil else { return fail("Register with Home Assistant first.") }
        guard isEnabled else { return fail("Turn on “Share with Home Assistant” first.") }
        refreshAll(force: true)
        await flushNow()
        if !lastFailed { lastStatus = "Test sent." }
    }

    private func refreshAll(force: Bool) {
        refreshParked(force: force)
        guard isActive else { return }
        let obd = OBDSession.shared
        let ours = obdIsOurCar && obd.status.isConnected
        if groups.contains(.state), ours || !obd.status.isConnected {
            enqueue(.info, HACarSensors.state(obd, tracker: tracker), force: force)
        }
        if groups.contains(.live), ours {
            enqueue(.live, HACarSensors.live(obd), force: force)
        }
    }

    private func refreshParked(force: Bool) {
        guard isActive, let store, let vehicle = registeredVehicle else { return }
        if groups.contains(.fuel) {
            enqueue(.fuel, HACarSensors.fuel(store: store, vehicle: vehicle), force: force)
        }
        if groups.contains(.odometer) {
            enqueue(.info, HACarSensors.odometer(store: store, vehicle: vehicle, obd: .shared), force: force)
        }
        if groups.contains(.health) {
            var health = HACarSensors.care(store: store, vehicle: vehicle, care: .shared) + HACarSensors.battery(tracker)
            if obdIsOurCar { health += HACarSensors.troubleCodes(.shared) }
            enqueue(.info, health, force: force)
        }
    }

    // MARK: OBD

    @ObservationIgnored private var tracker = HACarStateTracker.load()
    @ObservationIgnored private var lastLiveAt = Date.distantPast
    @ObservationIgnored private var lastTrackerSave = Date.distantPast

    /// The adapter is connected to the registered car (not a bike or another car).
    private var obdIsOurCar: Bool {
        guard let registration else { return false }
        return OBDSession.shared.vehicleId == registration.vehicleID
    }

    /// Every OBD polling cycle. State changes (parked → driving, warm-up done…) go out at
    /// once; readings, battery and odometer are batched every `intervalSeconds`.
    func obdSampled(_ obd: OBDSession, now: Date = .now) {
        guard isActive, obdIsOurCar else { return }
        let previousStart = tracker.batteryAtStartDate
        tracker.update(HACarSensors.sample(obd), now: now)
        if tracker.batteryAtStartDate != previousStart || now.timeIntervalSince(lastTrackerSave) > 60 {
            tracker.save()
            lastTrackerSave = now
        }
        if groups.contains(.state) {
            enqueue(.info, HACarSensors.state(obd, tracker: tracker, now: now), now: now)
        }
        guard now.timeIntervalSince(lastLiveAt) >= Double(intervalSeconds) else { return }
        lastLiveAt = now
        var batch: [HASensor] = []
        if groups.contains(.live) { batch += HACarSensors.live(obd) }
        if groups.contains(.health) { batch += HACarSensors.battery(tracker) + HACarSensors.troubleCodes(obd) }
        if groups.contains(.odometer), let store, let vehicle = registeredVehicle {
            batch += HACarSensors.odometer(store: store, vehicle: vehicle, obd: obd)
        }
        enqueue(.live, batch, now: now)
    }

    /// The adapter connected or went away. On disconnect, live readings are marked
    /// unavailable instead of freezing on their last value.
    func obdConnectionChanged() {
        let obd = OBDSession.shared
        guard isActive, obdIsOurCar else { return }
        lastLiveAt = .distantPast
        var sensors: [HASensor] = []
        if !obd.status.isConnected {
            tracker.disconnected()
            tracker.save()
            if groups.contains(.live) {
                sensors += HACarSensors.liveUnavailable().filter { isRegistered($0.uniqueID) }
            }
        }
        if groups.contains(.state) { sensors += HACarSensors.state(obd, tracker: tracker) }
        enqueue(.info, sensors)
        if !obd.status.isConnected { refreshParked(force: false) }
    }

    /// A recorded drive ended (auto or by hand).
    func driveFinished(_ drive: RecordedDrive, vehicleID: UUID?) {
        guard isActive, let registration, vehicleID == registration.vehicleID,
              drive.distanceKm >= AutoDrive.minimumKm else { return }
        if groups.contains(.trips) {
            enqueue(.trip, HACarSensors.trip(drive), force: true)
        }
        if groups.contains(.location) {
            Task {
                guard let fix = await HAParkedLocation.shared.currentLocation() else { return }
                enqueue(.location, [], location: fix)
            }
        }
    }

    // MARK: Queue

    /// Queues the sensors whose state or attributes changed (all of them when forced).
    func enqueue(_ kind: HAOutboxItem.Kind, _ sensors: [HASensor], location: HALocation? = nil,
                 force: Bool = false, now: Date = .now) {
        guard isActive else { return }
        var changed: [HASensor] = []
        for sensor in sensors {
            let print = Self.fingerprint(sensor)
            if force || fingerprints[sensor.uniqueID] != print {
                fingerprints[sensor.uniqueID] = print
                var stamped = sensor
                stamped.attributes["measured_at"] = .string(HACarSensors.iso(now))
                changed.append(stamped)
            }
        }
        guard !changed.isEmpty || location != nil else { return }
        defaults.set(fingerprints, forKey: Key.fingerprints)
        outbox.append(HAOutboxItem(kind: kind, createdAt: now, sensors: changed, location: location))
        outbox.save()
        queuedCount = outbox.count
        flush()
    }

    private static func fingerprint(_ sensor: HASensor) -> String {
        let value = HAValue.object(["s": sensor.state, "a": .object(sensor.attributes)])
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return (try? encoder.encode(value)).flatMap { String(data: $0, encoding: .utf8) } ?? UUID().uuidString
    }

    func flush() {
        guard !flushing, isActive, !outbox.isEmpty else { return }
        Task { await flushNow() }
    }

    /// Sends queued batches oldest first; stops at the first failure and retries later.
    func flushNow() async {
        guard !flushing, isEnabled, let reg = registration, let base = baseURL else { return }
        flushing = true
        defer {
            flushing = false
            queuedCount = outbox.count
        }
        let staleIDs = outbox.items
            .filter { $0.kind == .live && Date().timeIntervalSince($0.createdAt) > HAOutbox.liveMaxAge }
            .flatMap { $0.sensors.map(\.uniqueID) }
        if outbox.dropStale() > 0 {
            outbox.save()
            // Those values never arrived, so let them go out again next time.
            for id in staleIDs { fingerprints[id] = nil }
            defaults.set(fingerprints, forKey: Key.fingerprints)
        }
        while let item = outbox.first {
            do {
                try await deliver(item, reg: reg, base: base)
                outbox.remove(item.id)
                outbox.save()
                queuedCount = outbox.count
                lastSyncAt = .now
                defaults.set(lastSyncAt, forKey: Key.lastSync)
                lastStatus = "Synced."
                lastFailed = false
                retryDelay = 30
            } catch HAError.gone {
                setRegistration(nil)
                return fail(HAError.gone.localizedDescription)
            } catch HAError.http(let code) where (400..<500).contains(code) {
                // Home Assistant rejected this batch outright; retrying won't help.
                outbox.remove(item.id)
                outbox.save()
                fail("Home Assistant rejected an update (HTTP \(code)).")
            } catch {
                fail(error.localizedDescription)
                scheduleRetry()
                return
            }
        }
    }

    private func deliver(_ item: HAOutboxItem, reg: HARegistration, base: URL) async throws {
        if let location = item.location {
            try await client.updateLocation(location, reg: reg, baseURL: base)
        }
        let fresh = item.sensors.filter { !registered.contains($0.uniqueID) }
        for sensor in fresh {
            try await client.registerSensor(sensor, reg: reg, baseURL: base)
            markRegistered(sensor.uniqueID)
        }
        let known = item.sensors.filter { registered.contains($0.uniqueID) && !fresh.contains($0) }
        guard !known.isEmpty else { return }
        let missing = try await client.updateStates(known, reg: reg, baseURL: base)
        for sensor in known where missing.contains(sensor.uniqueID) {
            try await client.registerSensor(sensor, reg: reg, baseURL: base)
        }
    }

    private func markRegistered(_ id: String) {
        registered.insert(id)
        defaults.set(Array(registered), forKey: Key.registered)
    }

    func isRegistered(_ id: String) -> Bool { registered.contains(id) }

    private func scheduleRetry() {
        retryTask?.cancel()
        let delay = retryDelay
        retryDelay = min(retryDelay * 2, 600)
        retryTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            self?.flush()
        }
    }

    private func fail(_ message: String) {
        lastStatus = message
        lastFailed = true
    }
}
