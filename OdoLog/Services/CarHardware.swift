import Foundation

@MainActor
protocol OBDProvider: AnyObject {
    var readings: AsyncStream<OBDReading> { get }
    func connect() async throws
    func disconnect() async
}

/// Single-consumer stream; each connection creates a fresh stream.
@MainActor
final class MockOBDProvider: OBDProvider {
    private(set) var readings: AsyncStream<OBDReading> = AsyncStream { $0.finish() }
    private var continuation: AsyncStream<OBDReading>.Continuation?
    private var producer: Task<Void, Never>?

    func connect() async throws {
        await disconnect()
        let pair = AsyncStream<OBDReading>.makeStream(bufferingPolicy: .bufferingNewest(1))
        readings = pair.stream
        continuation = pair.continuation
        let task = Task {
            var tick = 0
            while !Task.isCancelled {
                pair.continuation.yield(Self.sample(at: .now, tick: tick))
                tick += 1
                do { try await Task.sleep(for: .seconds(1)) }
                catch { break }
            }
            pair.continuation.finish()
        }
        producer = task
        pair.continuation.onTermination = { _ in task.cancel() }
    }

    static func sample(at date: Date, tick: Int) -> OBDReading {
        let wave = sin(Double(tick) / 8)
        return OBDReading(timestamp: date, speed: 45 + 15 * wave,
                          rpm: 1800 + 500 * wave, coolantTemp: 88 + 2 * wave,
                          fuelLevel: 0.65)
    }

    func disconnect() async {
        producer?.cancel()
        producer = nil
        continuation?.finish()
        continuation = nil
    }

    deinit { producer?.cancel() }
}

@MainActor
final class BLEOBDProvider: OBDProvider {
    let readings: AsyncStream<OBDReading> = AsyncStream { $0.finish() }

    func connect() async throws {
        // TODO: CoreBluetooth permission, discovery, service/characteristic selection.
        // TODO: ELM327 initialization, serialized commands, PID capability discovery,
        // framing, units, timeouts, reconnect policy, and cancellation.
        // Classic Bluetooth ELM327 adapters are not interchangeable with BLE adapters.
        throw CarModeError.notImplemented
    }

    func disconnect() async {
        // TODO: Cancel peripheral connection and finish the current reading stream.
    }
}

nonisolated struct AccessoryColor: Equatable, Sendable {
    let red: UInt8
    let green: UInt8
    let blue: UInt8
}

protocol AccessoryController {
    func turnOn() async throws
    func turnOff() async throws
    func setColor(_ color: AccessoryColor) async throws
}

struct IRBlasterController: AccessoryController {
    let endpoint: URL

    func turnOn() async throws { throw CarModeError.notImplemented }
    func turnOff() async throws { throw CarModeError.notImplemented }
    func setColor(_ color: AccessoryColor) async throws { throw CarModeError.notImplemented }
    // TODO: Define local HTTP device API, authentication, IR codes, local-network
    // permission, timeout/retry semantics and injectable transport. No requests yet.
}
