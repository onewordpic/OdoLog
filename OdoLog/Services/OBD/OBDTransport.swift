import Foundation
@preconcurrency import CoreBluetooth

/// A raw text pipe to an ELM327-compatible adapter. `send` writes a command and
/// returns everything up to the `>` prompt.
protocol OBDTransport: AnyObject {
    var name: String { get }
    func send(_ command: String, timeout: TimeInterval) async throws -> String
    func disconnect()
}

struct OBDError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

struct DiscoveredAdapter: Identifiable, Hashable {
    let id: UUID
    let name: String
    let rssi: Int
    /// Adapters whose name looks like an OBD dongle sort to the top.
    var looksLikeOBD: Bool {
        let n = name.lowercased()
        return ["obd", "elm", "vlink", "vgate", "icar", "veepeak", "obdlink", "konnwei", "carista", "ios-vlink"].contains { n.contains($0) }
    }
}

/// CoreBluetooth transport for BLE ELM327 adapters (Vgate iCar Pro BLE,
/// Veepeak BLE, OBDLink CX, …). It discovers whichever characteristic
/// notifies and whichever accepts writes, which covers the FFE0/FFF0/18F0
/// service layouts these adapters use.
@Observable
final class BLEManager: NSObject {
    enum State: Equatable { case poweredOff, unauthorized, idle, scanning, connecting(String), ready, failed(String) }

    var state: State = .idle
    var adapters: [DiscoveredAdapter] = []

    @ObservationIgnored private var central: CBCentralManager!
    @ObservationIgnored private var peripherals: [UUID: CBPeripheral] = [:]
    @ObservationIgnored private var connectContinuation: CheckedContinuation<BLETransport, Error>?
    @ObservationIgnored private var pending: BLETransport?
    @ObservationIgnored private var wantsScan = false
    /// Auto-connect: a standing connect request to the last adapter. iOS completes it
    /// whenever the adapter powers up (usually with the ignition), even in the background.
    @ObservationIgnored private var autoArmed = false
    @ObservationIgnored var onAutoConnect: ((BLETransport) -> Void)?
    private static let restoreID = "safwan.odolog.obd"

    private static let lastAdapterKey = "odolog.obd.lastAdapter"
    var lastAdapterId: UUID? { UserDefaults.standard.string(forKey: Self.lastAdapterKey).flatMap(UUID.init) }

    override init() {
        super.init()
        let restore = UserDefaults.standard.bool(forKey: AutoDrive.enabledKey)
        central = CBCentralManager(delegate: self, queue: .main,
                                   options: restore ? [CBCentralManagerOptionRestoreIdentifierKey: Self.restoreID] : nil)
    }

    func armAutoConnect() {
        autoArmed = true
        guard central.state == .poweredOn, connectContinuation == nil, let id = lastAdapterId,
              let peripheral = peripherals[id] ?? central.retrievePeripherals(withIdentifiers: [id]).first else { return }
        peripherals[id] = peripheral
        guard peripheral.state == .disconnected else { return }
        pending = BLETransport(peripheral: peripheral, manager: self)
        central.connect(peripheral)
    }

    func disarmAutoConnect() {
        autoArmed = false
        guard connectContinuation == nil, let id = lastAdapterId, let p = peripherals[id], p.state == .connecting else { return }
        central.cancelPeripheralConnection(p)
    }

    func startScan() {
        adapters = []
        wantsScan = true
        guard central.state == .poweredOn else { return }
        state = .scanning
        central.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
    }

    func stopScan() {
        wantsScan = false
        if central.isScanning { central.stopScan() }
        if state == .scanning { state = .idle }
    }

    func connect(_ adapter: DiscoveredAdapter) async throws -> BLETransport {
        stopScan()
        let peripheral: CBPeripheral
        if let p = peripherals[adapter.id] {
            peripheral = p
        } else if let p = central.retrievePeripherals(withIdentifiers: [adapter.id]).first {
            peripheral = p
            peripherals[adapter.id] = p
        } else {
            throw OBDError(message: "Adapter not found. Scan again.")
        }
        state = .connecting(adapter.name)
        let transport = BLETransport(peripheral: peripheral, manager: self)
        pending = transport
        return try await withCheckedThrowingContinuation { cont in
            connectContinuation = cont
            central.connect(peripheral)
            DispatchQueue.main.asyncAfter(deadline: .now() + 12) { [weak self] in
                guard let self, let c = self.connectContinuation else { return }
                self.connectContinuation = nil
                self.central.cancelPeripheralConnection(peripheral)
                self.state = .failed("Timed out connecting to \(adapter.name).")
                c.resume(throwing: OBDError(message: "Timed out connecting to \(adapter.name)."))
            }
        }
    }

    func cancel(_ peripheral: CBPeripheral) {
        central.cancelPeripheralConnection(peripheral)
        state = .idle
    }

    fileprivate func transportReady(_ t: BLETransport) {
        UserDefaults.standard.set(t.peripheral.identifier.uuidString, forKey: Self.lastAdapterKey)
        state = .ready
        if let c = connectContinuation {
            connectContinuation = nil
            c.resume(returning: t)
        } else if autoArmed {
            onAutoConnect?(t)
        }
    }

    fileprivate func transportFailed(_ message: String) {
        state = .failed(message)
        connectContinuation?.resume(throwing: OBDError(message: message))
        connectContinuation = nil
    }
}

extension BLEManager: @preconcurrency CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn:
            state = .idle
            if wantsScan { startScan() }
            if autoArmed { armAutoConnect() }
        case .poweredOff: state = .poweredOff
        case .unauthorized: state = .unauthorized
        default: state = .idle
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let name = peripheral.name ?? (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? ""
        guard !name.isEmpty else { return }
        peripherals[peripheral.identifier] = peripheral
        let adapter = DiscoveredAdapter(id: peripheral.identifier, name: name, rssi: RSSI.intValue)
        if let i = adapters.firstIndex(where: { $0.id == adapter.id }) {
            adapters[i] = adapter
        } else {
            adapters.append(adapter)
        }
        adapters.sort { ($0.looksLikeOBD ? 0 : 1, -$0.rssi) < ($1.looksLikeOBD ? 0 : 1, -$1.rssi) }
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        peripheral.delegate = pending
        peripheral.discoverServices(nil)
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        if connectContinuation == nil, autoArmed {
            armAutoConnect()
            return
        }
        transportFailed(error?.localizedDescription ?? "Couldn't connect.")
    }

    /// iOS relaunched OdoLog in the background for a Bluetooth event (auto-connect).
    func centralManager(_ central: CBCentralManager, willRestoreState dict: [String: Any]) {
        let restored = dict[CBCentralManagerRestoredStatePeripheralsKey] as? [CBPeripheral] ?? []
        guard let peripheral = restored.first(where: { $0.identifier == lastAdapterId }) else { return }
        peripherals[peripheral.identifier] = peripheral
        autoArmed = true
        let transport = BLETransport(peripheral: peripheral, manager: self)
        pending = transport
        if peripheral.state == .connected {
            peripheral.delegate = transport
            peripheral.discoverServices(nil)
        }
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        pending?.handleDisconnect()
        if case .ready = state { state = .idle }
    }
}

final class BLETransport: NSObject, OBDTransport {
    let peripheral: CBPeripheral
    private weak var manager: BLEManager?
    private var writeChar: CBCharacteristic?
    private var notifyChar: CBCharacteristic?
    private var buffer = ""
    private var responseContinuation: CheckedContinuation<String, Error>?
    private var pendingServices = 0
    private(set) var isConnected = true
    var onDisconnect: (() -> Void)?

    var name: String { peripheral.name ?? "OBD adapter" }

    init(peripheral: CBPeripheral, manager: BLEManager) {
        self.peripheral = peripheral
        self.manager = manager
    }

    func send(_ command: String, timeout: TimeInterval) async throws -> String {
        guard isConnected, let writeChar else { throw OBDError(message: "Adapter disconnected.") }
        buffer = ""
        let data = Data((command + "\r").utf8)
        let type: CBCharacteristicWriteType = writeChar.properties.contains(.writeWithoutResponse) ? .withoutResponse : .withResponse
        return try await withCheckedThrowingContinuation { cont in
            responseContinuation = cont
            peripheral.writeValue(data, for: writeChar, type: type)
            DispatchQueue.main.asyncAfter(deadline: .now() + timeout) { [weak self] in
                guard let self, let c = self.responseContinuation else { return }
                self.responseContinuation = nil
                c.resume(throwing: OBDError(message: "No response to \(command)."))
            }
        }
    }

    func disconnect() {
        isConnected = false
        manager?.cancel(peripheral)
    }

    fileprivate func handleDisconnect() {
        isConnected = false
        responseContinuation?.resume(throwing: OBDError(message: "Adapter disconnected."))
        responseContinuation = nil
        onDisconnect?()
    }
}

extension BLETransport: @preconcurrency CBPeripheralDelegate {
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        let services = peripheral.services ?? []
        guard !services.isEmpty else {
            manager?.transportFailed("This device doesn't look like an OBD adapter.")
            return
        }
        pendingServices = services.count
        for s in services { peripheral.discoverCharacteristics(nil, for: s) }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        pendingServices -= 1
        // Ignore standard GATT services (device info, battery, generic access).
        let standard = ["180A", "180F", "1800", "1801"]
        if !standard.contains(service.uuid.uuidString.uppercased()) {
            for c in service.characteristics ?? [] {
                if notifyChar == nil, c.properties.contains(.notify) || c.properties.contains(.indicate) {
                    notifyChar = c
                    peripheral.setNotifyValue(true, for: c)
                }
                if writeChar == nil, c.properties.contains(.write) || c.properties.contains(.writeWithoutResponse) {
                    writeChar = c
                }
            }
        }
        if pendingServices == 0 {
            if writeChar != nil && notifyChar != nil {
                manager?.transportReady(self)
            } else {
                manager?.transportFailed("No OBD serial channel found on this device.")
            }
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard let data = characteristic.value, let chunk = String(data: data, encoding: .ascii) else { return }
        buffer += chunk
        if buffer.contains(">"), let cont = responseContinuation {
            responseContinuation = nil
            let response = buffer.replacingOccurrences(of: ">", with: "")
            buffer = ""
            cont.resume(returning: response)
        }
    }
}
