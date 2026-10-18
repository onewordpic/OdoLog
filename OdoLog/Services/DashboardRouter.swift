import AppIntents
import Observation

@MainActor
@Observable
final class DashboardRouter {
    static let shared = DashboardRouter()
    var pending = false
    var vehicleID: UUID?

    func open(vehicleID: UUID? = nil) {
        self.vehicleID = vehicleID
        pending = true
    }
}

struct OpenDashboardIntent: AppIntent {
    static let title: LocalizedStringResource = "Open Dashboard"
    static let description = IntentDescription("Open OdoLog’s mounted-phone Dashboard for the last selected vehicle.")
    static let supportedModes: IntentModes = .foreground

    func perform() async throws -> some IntentResult {
        await MainActor.run { DashboardRouter.shared.open() }
        return .result()
    }
}
