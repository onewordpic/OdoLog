import AppIntents
import SwiftData
import SwiftUI

@main
struct OdoLogApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var store: OdoLogStore
    @State private var settings = AppSettings()
    @State private var fuelPrices = FuelPriceStore()
    @State private var weather = WeatherStore()
    @State private var incomingMessage: String?
    // OdoLog Display (ESP32 dashboard display): BLE link + turn-by-turn that feeds it.
    @State private var hudLink: HUDLink
    @State private var nav: NavigationEngine

    init() {
        let store = OdoLogStore()
        _store = State(initialValue: store)
        let hudLink = HUDLink()
        let nav = NavigationEngine()
        nav.onSnapshot = { [weak hudLink] in hudLink?.sendNav($0) }
        _hudLink = State(initialValue: hudLink)
        _nav = State(initialValue: nav)
        AppDependencyManager.shared.add(dependency: store)
        // Early, so iOS can hand back a Bluetooth connection it made while OdoLog was closed.
        AutoDrive.shared.start(store: store)
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
                .environment(settings)
                .environment(fuelPrices)
                .environment(weather)
                .environment(hudLink)
                .environment(nav)
                .preferredColorScheme(settings.appearance.colorScheme)
                .formStyle(OdoFormStyle())
                .onOpenURL { url in
                    Task { await handleOpen(url) }
                }
                .alert("OdoLog", isPresented: Binding(
                    get: { incomingMessage != nil || store.statusMessage != nil },
                    set: { if !$0 { incomingMessage = nil; store.statusMessage = nil } }
                )) {
                    Button("OK", role: .cancel) {
                        incomingMessage = nil
                        store.statusMessage = nil
                    }
                } message: {
                    Text(incomingMessage ?? store.statusMessage ?? "")
                }
        }
        .modelContainer(for: [LocalVehicle.self, LocalRefuel.self, LocalMaintenance.self, LocalTrip.self])
    }

    private func handleOpen(_ url: URL) async {
        if QuickActionsRouter.shared.handle(url: url, vehicles: store.vehicles) { return }
        if url.scheme?.lowercased() == "odolog" {
            await store.handleAuthURL(url)
            return
        }
        let ext = url.pathExtension.lowercased()
        if url.isFileURL || ["csv", "json", "txt"].contains(ext) {
            do {
                let message = try await store.handleIncomingFile(
                    url: url,
                    replaceVehicleLogs: settings.replaceVehicleLogsOnImport
                )
                incomingMessage = message
            } catch {
                if !RefreshError.isCancellation(error) {
                    incomingMessage = error.localizedDescription
                }
            }
            return
        }
        await store.handleAuthURL(url)
    }
}
