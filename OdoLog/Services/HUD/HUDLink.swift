import Foundation
import CoreBluetooth

/// Keeps a connection to the CarHUD ESP32. Once paired it holds a pending connection that iOS
/// completes on its own when the HUD powers up in the car, even with the app in the background.
@MainActor @Observable
final class HUDLink: NSObject {
    enum LinkState: String {
        case poweredOff = "Bluetooth is off"
        case unauthorized = "Bluetooth not allowed"
        case unsupported = "Bluetooth unavailable"
        case searching = "Looking for HUD"
        case connecting = "Waiting for HUD"
        case connected = "HUD connected"
    }

    var state: LinkState = .poweredOff
    var deviceName: String?
    var car = HUDCarData()
    var units: HUDUnits = HUDUnits(rawValue: UserDefaults.standard.string(forKey: "hud.units") ?? "") ?? .metric {
        didSet { UserDefaults.standard.set(units.rawValue, forKey: "hud.units"); sendSettings() }
    }
    var brightness: Double = UserDefaults.standard.object(forKey: "hud.brightness") as? Double ?? 200 {
        didSet { UserDefaults.standard.set(brightness, forKey: "hud.brightness"); sendSettings() }
    }
    /// Turns the display picture upside down, for displays mounted the other way round.
    var rotated: Bool = UserDefaults.standard.bool(forKey: "hud.rotated") {
        didSet { UserDefaults.standard.set(rotated, forKey: "hud.rotated"); sendSettings() }
    }
    var hasPairedDevice: Bool { savedID != nil }
    /// What the link is doing right now, for troubleshooting in the UI.
    var diagnostics = ""

    @ObservationIgnored private var central: CBCentralManager!
    @ObservationIgnored private var peripheral: CBPeripheral?
    @ObservationIgnored private var commandChar: CBCharacteristic?
    @ObservationIgnored private var lastNav = HUDProtocol.clear
    @ObservationIgnored private var lastNavSent = Date.distantPast
    @ObservationIgnored private var retryTimer: Timer?
    @ObservationIgnored private var retryTicks = 0
    @ObservationIgnored private var connectingSince: Date?
    @ObservationIgnored private var nearby = Set<UUID>()
    @ObservationIgnored private var savedID: UUID? {
        get { UserDefaults.standard.string(forKey: "hud.peripheralID").flatMap(UUID.init(uuidString:)) }
        set { UserDefaults.standard.set(newValue?.uuidString, forKey: "hud.peripheralID") }
    }

    override init() {
        super.init()
        central = CBCentralManager(delegate: self, queue: nil, options: [
            CBCentralManagerOptionRestoreIdentifierKey: "CarHUDCentral",
            CBCentralManagerOptionShowPowerAlertKey: true,
        ])
    }

    // MARK: - Sending

    func sendNav(_ snapshot: NavSnapshot?) {
        let msg = snapshot.map(HUDProtocol.nav) ?? HUDProtocol.clear
        guard msg != lastNav || Date().timeIntervalSince(lastNavSent) > 2 else { return }
        lastNav = msg
        lastNavSent = Date()
        write(msg, reliable: snapshot == nil)
    }

    func sendDemo() { write(HUDProtocol.demo, reliable: true) }

    private func sendSettings() {
        write(HUDProtocol.settings(units: units, brightness: Int(brightness), rotated: rotated), reliable: true)
    }

    private func write(_ text: String, reliable: Bool) {
        guard let p = peripheral, p.state == .connected, let c = commandChar,
              let data = text.data(using: .utf8) else { return }
        if !reliable, c.properties.contains(.writeWithoutResponse), p.canSendWriteWithoutResponse {
            p.writeValue(data, for: c, type: .withoutResponse)
        } else if c.properties.contains(.write) {
            p.writeValue(data, for: c, type: .withResponse)
        } else if c.properties.contains(.writeWithoutResponse) {
            p.writeValue(data, for: c, type: .withoutResponse)
        }
    }

    // MARK: - Connection

    func forget() {
        if let p = peripheral { central.cancelPeripheralConnection(p) }
        peripheral = nil
        commandChar = nil
        savedID = nil
        deviceName = nil
        car = HUDCarData()
        connect()
    }

    func connect() {
        guard central.state == .poweredOn else { return }
        if let p = peripheral {
            switch p.state {
            case .connected:
                if commandChar == nil { p.discoverServices([HUDProtocol.service]) }
                return
            case .connecting:
                return
            default:
                break
            }
        }
        if let id = savedID, let p = central.retrievePeripherals(withIdentifiers: [id]).first {
            adopt(p)
            state = .connecting
            central.connect(p) // never times out: completes whenever the HUD is in range
        } else if let p = central.retrieveConnectedPeripherals(withServices: [HUDProtocol.service]).first {
            adopt(p)
            state = .connecting
            central.connect(p)
        } else {
            state = .searching
            startScan(filtered: true)
        }
        startRetryTimer()
    }

    /// Scans for the display. Alternates between a service-filtered scan (works in the background)
    /// and an unfiltered one matched by name/service (catches displays iOS doesn't match by filter).
    private func startScan(filtered: Bool) {
        if central.isScanning { central.stopScan() }
        central.scanForPeripherals(withServices: filtered ? [HUDProtocol.service] : nil)
        diagnostics = "Searching (\(filtered ? "by service" : "all devices")) · \(nearby.count) Bluetooth devices seen"
    }

    /// While not connected, keep retrying: the display may already be connected to this phone
    /// through another app (it then stops advertising), or a first connection attempt may hang.
    private func startRetryTimer() {
        guard retryTimer == nil else { return }
        retryTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.retryTick() }
        }
    }

    private func retryTick() {
        guard central.state == .poweredOn else { return }
        retryTicks += 1
        switch state {
        case .connected:
            retryTimer?.invalidate()
            retryTimer = nil
        case .searching:
            if let p = central.retrieveConnectedPeripherals(withServices: [HUDProtocol.service]).first {
                central.stopScan()
                adopt(p)
                state = .connecting
                connectingSince = Date()
                diagnostics = "Display already connected to this phone, joining"
                central.connect(p)
            } else {
                startScan(filtered: retryTicks % 2 == 0)
            }
        case .connecting:
            // A display found by scanning that never finishes connecting: drop it and search again.
            // (A saved display keeps its pending connection, which completes when it powers up.)
            if let since = connectingSince, Date().timeIntervalSince(since) > 15, let p = peripheral {
                central.cancelPeripheralConnection(p)
                peripheral = nil
                connectingSince = nil
                diagnostics = "Connection attempt timed out, searching again"
                state = .searching
                startScan(filtered: true)
            }
        default:
            break
        }
    }

    private func adopt(_ p: CBPeripheral) {
        peripheral = p
        p.delegate = self
        deviceName = p.name
    }

    private func didBecomeReady() {
        state = .connected
        diagnostics = "Connected"
        write(HUDProtocol.time(), reliable: true)
        sendSettings()
        write(lastNav, reliable: true)
        lastNavSent = Date()
    }
}

extension HUDLink: CBCentralManagerDelegate {
    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        MainActor.assumeIsolated {
            switch central.state {
            case .poweredOn: connect()
            case .unauthorized: state = .unauthorized
            case .unsupported: state = .unsupported
            default: state = .poweredOff; commandChar = nil
            }
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, willRestoreState dict: [String: Any]) {
        MainActor.assumeIsolated {
            if let p = (dict[CBCentralManagerRestoredStatePeripheralsKey] as? [CBPeripheral])?.first { adopt(p) }
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                                    advertisementData: [String: Any], rssi RSSI: NSNumber) {
        MainActor.assumeIsolated {
            nearby.insert(peripheral.identifier)
            let services = (advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] ?? [])
                + (advertisementData[CBAdvertisementDataOverflowServiceUUIDsKey] as? [CBUUID] ?? [])
            let name = advertisementData[CBAdvertisementDataLocalNameKey] as? String ?? peripheral.name
            guard services.contains(HUDProtocol.service) || name == HUDProtocol.deviceName else {
                if state == .searching { diagnostics = "Searching · \(nearby.count) Bluetooth devices seen, display not seen yet" }
                return
            }
            // Ignore other displays while our saved one is still known to this phone.
            if let id = savedID, id != peripheral.identifier,
               !central.retrievePeripherals(withIdentifiers: [id]).isEmpty { return }
            central.stopScan()
            adopt(peripheral)
            state = .connecting
            connectingSince = Date()
            diagnostics = "Found \(name ?? "display") (\(RSSI) dBm), connecting"
            central.connect(peripheral)
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        MainActor.assumeIsolated {
            central.stopScan()
            savedID = peripheral.identifier
            adopt(peripheral)
            connectingSince = nil
            diagnostics = "Connected, setting up"
            peripheral.discoverServices([HUDProtocol.service])
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral,
                                    error: Error?) {
        MainActor.assumeIsolated {
            commandChar = nil
            car.obd = .disconnected
            guard self.peripheral == peripheral, savedID != nil else { return }
            state = .connecting
            diagnostics = "Display disconnected\(error.map { " (\($0.localizedDescription))" } ?? ""), waiting for it"
            central.connect(peripheral) // auto-reconnect when the car turns back on
            startRetryTimer()
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral,
                                    error: Error?) {
        MainActor.assumeIsolated {
            self.peripheral = nil
            connect()
        }
    }
}

extension HUDLink: CBPeripheralDelegate {
    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        MainActor.assumeIsolated {
            guard let s = peripheral.services?.first(where: { $0.uuid == HUDProtocol.service }) else { return }
            peripheral.discoverCharacteristics([HUDProtocol.command, HUDProtocol.car], for: s)
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService,
                                error: Error?) {
        MainActor.assumeIsolated {
            for c in service.characteristics ?? [] {
                if c.uuid == HUDProtocol.command { commandChar = c }
                if c.uuid == HUDProtocol.car { peripheral.setNotifyValue(true, for: c) }
            }
            if commandChar != nil { didBecomeReady() }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic,
                                error: Error?) {
        MainActor.assumeIsolated {
            guard characteristic.uuid == HUDProtocol.car, let d = characteristic.value,
                  let text = String(data: d, encoding: .utf8), let data = HUDProtocol.parseCar(text) else { return }
            car = data
        }
    }
}
