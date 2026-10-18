import UIKit

/// Injectable idle-timer boundary, shared across Dashboard presentations.
@MainActor
final class DashboardScreenAwake {
    static let shared = DashboardScreenAwake(
        read: { UIApplication.shared.isIdleTimerDisabled },
        write: { UIApplication.shared.isIdleTimerDisabled = $0 }
    )
    private let read: () -> Bool
    private let write: (Bool) -> Void
    private var owners = Set<UUID>()
    private var previousValue = false

    init(read: @escaping () -> Bool, write: @escaping (Bool) -> Void) {
        self.read = read
        self.write = write
    }

    func setActive(_ active: Bool, owner: UUID) {
        if active {
            guard !owners.contains(owner) else { return }
            if owners.isEmpty { previousValue = read() }
            owners.insert(owner)
            write(true)
        } else {
            guard owners.remove(owner) != nil else { return }
            if owners.isEmpty { write(previousValue) }
        }
    }
}
