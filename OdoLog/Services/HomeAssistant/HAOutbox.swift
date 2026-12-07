import Foundation

/// One batch waiting to go to Home Assistant, in the order it was made.
nonisolated struct HAOutboxItem: Codable, Equatable, Identifiable, Sendable {
    enum Kind: String, Codable, Sendable {
        /// Live OBD readings: worthless once old, dropped after `HAOutbox.liveMaxAge`.
        case live
        /// Car state, odometer and health: kept, but may be trimmed when the queue is full.
        case info
        /// Trip summaries, fuel logs and parked location: never dropped.
        case trip, fuel, location
    }

    var id = UUID()
    var kind: Kind
    var createdAt: Date
    var sensors: [HASensor] = []
    var location: HALocation?

    var isProtected: Bool { kind == .trip || kind == .fuel || kind == .location }
}

/// Ordered, persisted queue so updates made offline (or while Home Assistant is down)
/// arrive later, oldest first.
nonisolated struct HAOutbox: Equatable, Sendable {
    static let liveMaxAge: TimeInterval = 10 * 60
    static let capacity = 300

    private(set) var items: [HAOutboxItem] = []

    init(items: [HAOutboxItem] = []) { self.items = items }

    var isEmpty: Bool { items.isEmpty }
    var count: Int { items.count }
    var first: HAOutboxItem? { items.first }

    /// Adds a batch. When full, drops the oldest live batch, then the oldest info batch;
    /// trips, fills and locations always stay.
    mutating func append(_ item: HAOutboxItem) {
        items.append(item)
        while items.count > Self.capacity {
            if let i = items.firstIndex(where: { $0.kind == .live }) ?? items.firstIndex(where: { !$0.isProtected }) {
                items.remove(at: i)
            } else {
                break
            }
        }
    }

    /// Removes live readings older than ten minutes. Returns how many were dropped.
    @discardableResult
    mutating func dropStale(now: Date = .now) -> Int {
        let before = items.count
        items.removeAll { $0.kind == .live && now.timeIntervalSince($0.createdAt) > Self.liveMaxAge }
        return before - items.count
    }

    mutating func remove(_ id: UUID) {
        items.removeAll { $0.id == id }
    }

    mutating func removeAll() { items = [] }

    // MARK: Persistence

    static let defaultURL = URL.applicationSupportDirectory.appending(path: "home-assistant-outbox.json")

    static func load(from url: URL = defaultURL) -> HAOutbox {
        guard let data = try? Data(contentsOf: url),
              let items = try? JSONDecoder().decode([HAOutboxItem].self, from: data) else { return HAOutbox() }
        return HAOutbox(items: items)
    }

    func save(to url: URL = Self.defaultURL) {
        if items.isEmpty {
            try? FileManager.default.removeItem(at: url)
            return
        }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(items) {
            try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        }
    }
}
