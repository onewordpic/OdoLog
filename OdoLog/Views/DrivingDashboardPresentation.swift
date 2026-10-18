import SwiftUI

struct DrivingDashboardPresentation: ViewModifier {
    let canPresent: Bool
    @Environment(OdoLogStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase
    @State private var router = DashboardRouter.shared
    @State private var vehicle: Vehicle?
    @State private var showMissingVehicle = false

    func body(content: Content) -> some View {
        content
            .fullScreenCover(item: $vehicle) { vehicle in
                DrivingDashboardView(vehicle: vehicle)
            }
            .alert("Add a vehicle in Garage to open Dashboard.", isPresented: $showMissingVehicle) {
                Button("OK", role: .cancel) {}
            }
            .onChange(of: router.pending) { _, _ in presentPending() }
            .onChange(of: canPresent) { _, _ in presentPending() }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { presentPending() }
            }
            .onAppear { presentPending() }
    }

    private func presentPending() {
        guard router.pending, canPresent, scenePhase == .active else { return }
        router.pending = false
        guard vehicle == nil else { return }
        let requestedID = router.vehicleID ?? DashboardPreferences.shared.selectedVehicleID
        vehicle = requestedID.flatMap { store.vehicle(id: $0) }
            ?? store.vehicles.first(where: { $0.name.lowercased().contains("i20") })
            ?? store.preferredLogVehicle ?? store.vehicles.first
        if let vehicle { DashboardPreferences.shared.selectedVehicleID = vehicle.id }
        else { showMissingVehicle = true }
    }
}
