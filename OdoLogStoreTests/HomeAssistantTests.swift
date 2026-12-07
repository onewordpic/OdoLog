import Foundation
import Testing
@testable import OdoLog

struct HomeAssistantOutboxTests {
    private func item(_ kind: HAOutboxItem.Kind, ageMinutes: Double, now: Date) -> HAOutboxItem {
        HAOutboxItem(kind: kind, createdAt: now.addingTimeInterval(-ageMinutes * 60))
    }

    @Test func dropsOnlyStaleLiveReadings() {
        let now = Date()
        var box = HAOutbox()
        box.append(item(.live, ageMinutes: 11, now: now))
        box.append(item(.trip, ageMinutes: 60, now: now))
        box.append(item(.fuel, ageMinutes: 600, now: now))
        box.append(item(.info, ageMinutes: 30, now: now))
        box.append(item(.live, ageMinutes: 2, now: now))
        #expect(box.dropStale(now: now) == 1)
        #expect(box.items.map(\.kind) == [.trip, .fuel, .info, .live])
    }

    @Test func keepsOrderAndProtectsTripsWhenFull() {
        let now = Date()
        var box = HAOutbox()
        box.append(item(.trip, ageMinutes: 0, now: now))
        for _ in 0..<HAOutbox.capacity { box.append(item(.live, ageMinutes: 0, now: now)) }
        box.append(item(.fuel, ageMinutes: 0, now: now))
        #expect(box.count == HAOutbox.capacity)
        #expect(box.first?.kind == .trip)
        #expect(box.items.last?.kind == .fuel)
    }

    @Test func persistsInOrder() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "ha-outbox-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        var box = HAOutbox()
        let sensor = HASensor(uniqueID: "speed", name: "Speed", state: .number(42), unit: "km/h")
        box.append(HAOutboxItem(kind: .live, createdAt: .now, sensors: [sensor]))
        box.append(HAOutboxItem(kind: .location, createdAt: .now,
                                location: HALocation(latitude: 12.97, longitude: 77.59, accuracy: 8)))
        box.save(to: url)
        let loaded = HAOutbox.load(from: url)
        #expect(loaded == box)
        #expect(loaded.first?.sensors.first?.state == .number(42))
    }

    @Test func sensorBodiesEncode() throws {
        let sensor = HASensor(uniqueID: "obd_connected", name: "OBD connected", kind: .binarySensor,
                              state: .bool(true), deviceClass: "connectivity", attributes: ["adapter": .string("Vgate")])
        let data = try JSONEncoder().encode(sensor.registration)
        let decoded = try JSONDecoder().decode([String: HAValue].self, from: data)
        #expect(decoded["type"] == .string("binary_sensor"))
        #expect(decoded["state"] == .bool(true))
        #expect(decoded["device_class"] == .string("connectivity"))
        #expect(sensor.update["name"] == nil)
    }

    @Test func baseURLNormalises() {
        #expect(HAMobileAppClient.baseURL(from: " ha.example.com:8123/ ")?.absoluteString == "https://ha.example.com:8123")
        #expect(HAMobileAppClient.baseURL(from: "http://192.168.1.5:8123")?.absoluteString == "http://192.168.1.5:8123")
        #expect(HAMobileAppClient.baseURL(from: "") == nil)
    }
}
