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
    var hasPairedDevice: Bool { savedID != nil }

    @ObservationIgnored private var central: CBCentralManager!
    @ObservationIgnored private var peripheral: CBPeripheral?
    @ObservationIgnored private var commandChar: CBCharacteristic?
    @ObservationIgnored private var lastNav = HUDProtocol.clear
    @ObservationIgnored private var lastNavSent = Date.distantPast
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
        write(HUDProtocol.settings(units: units, brightness: Int(brightness)), reliable: true)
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
            central.scanForPeripherals(withServices: [HUDProtocol.service])
        }
    }

    private func adopt(_ p: CBPeripheral) {
        peripheral = p
        p.delegate = self
        deviceName = p.name
    }

    private func didBecomeReady() {
        state = .connected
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
            if let id = savedID, id != peripheral.identifier { return }
            central.stopScan()
            adopt(peripheral)
            state = .connecting
            central.connect(peripheral)
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        MainActor.assumeIsolated {
            central.stopScan()
            savedID = peripheral.identifier
            adopt(peripheral)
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
            central.connect(peripheral) // auto-reconnect when the car turns back on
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
