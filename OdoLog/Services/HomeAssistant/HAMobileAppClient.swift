import Foundation
import Security

// Home Assistant's mobile_app protocol: register once with a long-lived token, get a
// webhook id back, then register sensors and push their states to that webhook.
// https://developers.home-assistant.io/docs/api/native-app-integration

/// A JSON value for sensor states and attributes.
nonisolated enum HAValue: Codable, Equatable, Hashable, Sendable {
    case string(String)
    case number(Double)
    case bool(Bool)
    case array([HAValue])
    case object([String: HAValue])
    case null

    static let unavailable = HAValue.string("unavailable")

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let b = try? c.decode(Bool.self) { self = .bool(b) }
        else if let n = try? c.decode(Double.self) { self = .number(n) }
        else if let s = try? c.decode(String.self) { self = .string(s) }
        else if let a = try? c.decode([HAValue].self) { self = .array(a) }
        else { self = .object(try c.decode([String: HAValue].self)) }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .string(let s): try c.encode(s)
        case .number(let n): try c.encode(n)
        case .bool(let b): try c.encode(b)
        case .array(let a): try c.encode(a)
        case .object(let o): try c.encode(o)
        case .null: try c.encodeNil()
        }
    }
}

/// One entity on the car's device. `name` becomes the entity id after the device name,
/// e.g. "Speed" on "Hyundai i20" → sensor.hyundai_i20_speed.
nonisolated struct HASensor: Codable, Equatable, Sendable {
    enum Kind: String, Codable, Sendable { case sensor, binarySensor = "binary_sensor" }

    var uniqueID: String
    var name: String
    var kind: Kind = .sensor
    var state: HAValue
    var icon: String?
    var unit: String?
    var deviceClass: String?
    var stateClass: String?
    var entityCategory: String?
    var attributes: [String: HAValue] = [:]

    /// Body for `register_sensor`.
    var registration: [String: HAValue] {
        var d: [String: HAValue] = [
            "unique_id": .string(uniqueID), "name": .string(name), "type": .string(kind.rawValue),
            "state": state, "attributes": .object(attributes),
        ]
        if let icon { d["icon"] = .string(icon) }
        if let unit { d["unit_of_measurement"] = .string(unit) }
        if let deviceClass { d["device_class"] = .string(deviceClass) }
        if let stateClass { d["state_class"] = .string(stateClass) }
        if let entityCategory { d["entity_category"] = .string(entityCategory) }
        return d
    }

    /// Body item for `update_sensor_states`.
    var update: [String: HAValue] {
        var d: [String: HAValue] = [
            "unique_id": .string(uniqueID), "type": .string(kind.rawValue),
            "state": state, "attributes": .object(attributes),
        ]
        if let icon { d["icon"] = .string(icon) }
        return d
    }
}

nonisolated struct HALocation: Codable, Equatable, Sendable {
    var latitude: Double
    var longitude: Double
    var accuracy: Double
}

/// What we keep after registering (in the Keychain: the webhook id works like a password).
nonisolated struct HARegistration: Codable, Equatable, Sendable {
    var webhookID: String
    var cloudhookURL: String?
    var remoteUIURL: String?
    var deviceID: String
    var deviceName: String
    var vehicleID: UUID
    var registeredAt: Date
}

nonisolated enum HAError: LocalizedError, Equatable {
    case badURL
    case unauthorized
    /// The registration was deleted in Home Assistant.
    case gone
    case http(Int)
    case invalidResponse

    var errorDescription: String? {
        switch self {
        case .badURL: "Enter your Home Assistant address, e.g. https://ha.example.com."
        case .unauthorized: "Home Assistant refused the token. Create a new long-lived token and try again."
        case .gone: "OdoLog was removed in Home Assistant. Register again."
        case .http(let code): "Home Assistant answered HTTP \(code)."
        case .invalidResponse: "Home Assistant sent an unexpected reply."
        }
    }
}

nonisolated struct HAMobileAppClient: Sendable {
    var session: URLSession = .shared

    /// Normalises "ha.local:8123/" → "https://ha.local:8123".
    static func baseURL(from text: String) -> URL? {
        var s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        while s.hasSuffix("/") { s.removeLast() }
        if !s.contains("://") { s = "https://" + s }
        guard let url = URL(string: s), let scheme = url.scheme?.lowercased(),
              scheme == "https" || scheme == "http", url.host != nil else { return nil }
        return url
    }

    struct DeviceInfo: Sendable {
        var deviceID: String
        var deviceName: String
        var manufacturer: String
        var model: String
        var appVersion: String
        var osVersion: String
    }

    func register(baseURL: URL, token: String, device: DeviceInfo, vehicleID: UUID) async throws -> HARegistration {
        let body: [String: HAValue] = [
            "device_id": .string(device.deviceID),
            "app_id": .string("safwan.odolog.car"),
            "app_name": .string("OdoLog"),
            "app_version": .string(device.appVersion),
            "device_name": .string(device.deviceName),
            "manufacturer": .string(device.manufacturer),
            "model": .string(device.model),
            "os_name": .string("iOS"),
            "os_version": .string(device.osVersion),
            "supports_encryption": .bool(false),
            "app_data": .object([:]),
        ]
        var request = URLRequest(url: baseURL.appending(path: "api/mobile_app/registrations"), timeoutInterval: 20)
        request.httpMethod = "POST"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let data = try await send(request, body: body)

        struct Reply: Decodable {
            var webhook_id: String
            var cloudhook_url: String?
            var remote_ui_url: String?
        }
        guard let reply = try? JSONDecoder().decode(Reply.self, from: data) else { throw HAError.invalidResponse }
        return HARegistration(webhookID: reply.webhook_id, cloudhookURL: reply.cloudhook_url,
                              remoteUIURL: reply.remote_ui_url, deviceID: device.deviceID,
                              deviceName: device.deviceName, vehicleID: vehicleID, registeredAt: .now)
    }

    /// Nabu Casa's cloudhook works from anywhere; otherwise the address you entered.
    static func webhookURL(_ reg: HARegistration, baseURL: URL) -> URL {
        if let cloud = reg.cloudhookURL, let url = URL(string: cloud) { return url }
        return baseURL.appending(path: "api/webhook/\(reg.webhookID)")
    }

    func registerSensor(_ sensor: HASensor, reg: HARegistration, baseURL: URL) async throws {
        _ = try await webhook("register_sensor", data: .object(sensor.registration), reg: reg, baseURL: baseURL)
    }

    /// Returns the unique ids Home Assistant doesn't know (they need registering first).
    func updateStates(_ sensors: [HASensor], reg: HARegistration, baseURL: URL) async throws -> [String] {
        let data = try await webhook("update_sensor_states", data: .array(sensors.map { .object($0.update) }),
                                     reg: reg, baseURL: baseURL)
        guard let reply = try? JSONDecoder().decode([String: HAValue].self, from: data) else { return [] }
        return reply.compactMap { id, result in
            guard case .object(let r) = result, r["success"] == .bool(false),
                  case .object(let error)? = r["error"], error["code"] == .string("not_registered") else { return nil }
            return id
        }
    }

    func updateLocation(_ location: HALocation, reg: HARegistration, baseURL: URL) async throws {
        _ = try await webhook("update_location", data: .object([
            "gps": .array([.number(location.latitude), .number(location.longitude)]),
            "gps_accuracy": .number(location.accuracy.rounded()),
        ]), reg: reg, baseURL: baseURL)
    }

    private func webhook(_ type: String, data: HAValue, reg: HARegistration, baseURL: URL) async throws -> Data {
        var request = URLRequest(url: Self.webhookURL(reg, baseURL: baseURL), timeoutInterval: 20)
        request.httpMethod = "POST"
        return try await send(request, body: ["type": .string(type), "data": data])
    }

    private func send(_ request: URLRequest, body: [String: HAValue]) async throws -> Data {
        var request = request
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(body)
        let (data, response) = try await session.data(for: request)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        switch code {
        case 200..<300: return data
        case 401, 403: throw HAError.unauthorized
        case 404, 410: throw HAError.gone
        default: throw HAError.http(code)
        }
    }
}

/// Keeps the token and registration on this iPhone only. Readable after first unlock so
/// trips that end with the phone locked still sync.
nonisolated enum HAKeychain {
    private static let service = "safwan.odolog.homeassistant"

    static func string(_ account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
            kSecAttrAccount as String: account, kSecReturnData as String: true,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func set(_ value: String?, for account: String) {
        let match: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(match as CFDictionary)
        guard let value, !value.isEmpty else { return }
        var add = match
        add[kSecValueData as String] = Data(value.utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(add as CFDictionary, nil)
    }
}
