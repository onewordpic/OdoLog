import AppIntents
import SwiftData
import SwiftUI

private enum AppTab: Hashable {
    case log, analytics, obd, garage, settings
}

private struct LogFuelButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.7 : 1)
            .onChange(of: configuration.isPressed) { _, isPressed in
                if isPressed {
                    LogFuelPerformance.touchDown()
                }
            }
    }
}

struct RootView: View {
    @Environment(OdoLogStore.self) private var store
    @Environment(FuelPriceStore.self) private var fuelPrices
    @Environment(WeatherStore.self) private var weather
    @Environment(AppSettings.self) private var settings
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase

    @State private var selectedTab: AppTab = .log
    @State private var showAddVehicle = false
    @State private var logFuelVehicle: Vehicle?
    @State private var reserveVehicle: Vehicle?
    @State private var reserveOdoText = ""
    @State private var reserveOdoError: String?

    var body: some View {
        // Every tab stays alive (keeps its scroll and navigation state); only the selected
        // one is visible and interactive.
        ZStack {
            page(.log) { NavigationStack { DashboardView() } }
            page(.analytics) { NavigationStack { AnalyticsView() } }
            page(.obd) { NavigationStack { OBDView() } }
            page(.garage) { GarageView() }
            page(.settings) { NavigationStack { SettingsView() } }
        }
        .overlay(alignment: .bottom) {
            PillTabBar(tabs: [
                (AppTab.log, "house.fill", "Home"),
                (AppTab.analytics, "chart.bar.fill", "Analytics"),
                (AppTab.obd, "gauge.with.dots.needle.67percent", "OBD"),
                (AppTab.garage, "car.fill", "Garage"),
                (AppTab.settings, "gearshape.fill", "Settings"),
            ], selection: $selectedTab) {
                logFuelButton
            }
            .padding(.bottom, 4)
        }
        .modifier(DrivingDashboardPresentation(canPresent: !showAddVehicle && logFuelVehicle == nil && reserveVehicle == nil))
        .modifier(VehicleCareObserver())
        .tint(settings.accentColor)
        .background { DashBackdrop() }
        .onAppear {
            KeyboardDismisser.shared.install()
            store.attach(modelContext: modelContext)
            AutoDrive.shared.start(store: store)
            HACarSync.shared.start(store: store)
            refreshQuickActions()
            openPendingQuickActionIfNeeded()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                AutoDrive.shared.start(store: store)
                HACarSync.shared.start(store: store)
                refreshQuickActions()
                openPendingQuickActionIfNeeded()
                // Defer reminders off the first frames so Garage stays responsive.
                Task(priority: .utility) {
                    await ReminderService.reschedule(using: store, enabled: settings.remindersEnabled)
                }
                Task { await store.refresh(reportError: false) }
            }
        }
        .onChange(of: store.vehicles.count) { _, _ in
            refreshQuickActions()
            OdoLogAppShortcuts.updateAppShortcutParameters()
        }
        // NFC tag links and Shortcuts can arrive while OdoLog is already open.
        .onChange(of: QuickActionsRouter.shared.pendingLogFuel) { _, pending in
            if pending { openPendingQuickActionIfNeeded() }
        }
        .onChange(of: fuelPrices.city) { _, city in
            Task { await weather.refresh(for: city) }
        }
        .task {
            await store.refresh()
            if !store.defaultCity.isEmpty {
                let city = store.defaultCity.capitalized
                if fuelPrices.city.lowercased() == "delhi", store.defaultCity.lowercased() != "delhi" {
                    fuelPrices.city = city
                }
            }
            await fuelPrices.refresh()
            await weather.refresh(for: fuelPrices.city)
            refreshQuickActions()
            openPendingQuickActionIfNeeded()
            Task(priority: .utility) {
                await ReminderService.reschedule(using: store, enabled: settings.remindersEnabled)
            }
        }
        .sheet(isPresented: $showAddVehicle) { NavigationStack { AddVehicleSheet() } }
        .sheet(isPresented: Binding(
            get: { store.isRecoveringPassword },
            set: { if !$0 { store.isRecoveringPassword = false } }
        )) {
            NavigationStack { SetNewPasswordSheet() }
                .presentationDetents([.medium])
        }
        .sheet(item: $logFuelVehicle) { vehicle in NavigationStack { LogFuelSheet(vehicle: vehicle) } }
        .sheet(item: $reserveVehicle) { vehicle in
            NavigationStack {
                Form {
                    Section {
                        TextField("Odometer", text: $reserveOdoText)
                            .keyboardType(.decimalPad)
                    } footer: {
                        if let last = store.lastOdo(for: vehicle.id) {
                            Text("Last logged reading: \(Format.km(last))")
                        }
                    }
                    if let reserveOdoError {
                        Text(reserveOdoError).foregroundStyle(.red)
                    }
                }
                .navigationTitle("Start reserve")
                .keyboardDoneButton()
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { reserveVehicle = nil }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") { saveReserveStart(for: vehicle) }
                            .fontWeight(.semibold)
                    }
                }
            }
            .presentationDetents([.medium])
        }
    }

    private func page<Content: View>(_ tab: AppTab, @ViewBuilder content: () -> Content) -> some View {
        content()
            // Keep the last row of every screen clear of the floating tab bar.
            .safeAreaPadding(.bottom, 70)
            .opacity(selectedTab == tab ? 1 : 0)
            .allowsHitTesting(selectedTab == tab)
            .accessibilityHidden(selectedTab != tab)
    }

    private var logFuelButton: some View {
        Button(action: {
            LogFuelPerformance.tapFired()
            startLogFuel()
        }) {
            Image(systemName: "fuelpump.fill")
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(settings.onAccent)
                .frame(width: 58, height: 58)
                .background(settings.accentColor, in: Circle())
        }
        .buttonStyle(LogFuelButtonStyle())
        .accessibilityLabel("Log fuel")
        .accessibilityHint("Opens the last filled vehicle. Long press to choose another.")
        .contextMenu {
            if store.fuelableVehicles.isEmpty {
                Button("Add vehicle", systemImage: "plus") {
                    selectedTab = .log
                    showAddVehicle = true
                }
            } else {
                ForEach(store.fuelableVehicles) { vehicle in
                    Button("Log fuel for \(vehicle.displayName)", systemImage: "fuelpump.fill") {
                        selectedTab = .log
                        logFuelVehicle = vehicle
                    }
                    if vehicle.tracksReserve {
                        if store.reserveOdo(for: vehicle.id) != nil {
                            Button("Clear \(vehicle.reserveTerm.lowercased()) for \(vehicle.displayName)", systemImage: "fuelpump") {
                                if vehicle.icon == .car {
                                    store.clearReserve(for: vehicle.id, at: store.lastOdo(for: vehicle.id), note: "Fuel light cleared")
                                } else {
                                    store.clearReserveWithoutRefuel(for: vehicle.id, at: store.lastOdo(for: vehicle.id))
                                }
                            }
                        } else {
                            Button(vehicle.icon == .car ? "Fuel light on for \(vehicle.displayName)" : "Set reserve for \(vehicle.displayName)", systemImage: "fuelpump.exclamationmark.fill") {
                                beginReservePrompt(for: vehicle)
                            }
                        }
                    }
                }
            }
        }
    }

    private func startLogFuel() {
        selectedTab = .log
        if store.fuelableVehicles.isEmpty {
            showAddVehicle = true
        } else if let preferred = store.preferredLogVehicle {
            logFuelVehicle = preferred
        } else {
            showAddVehicle = true
        }
    }

    private func beginReservePrompt(for vehicle: Vehicle) {
        reserveOdoError = nil
        reserveOdoText = store.lastOdo(for: vehicle.id).map { String(format: "%.0f", $0) } ?? ""
        reserveVehicle = vehicle
    }

    private func saveReserveStart(for vehicle: Vehicle) {
        let cleaned = reserveOdoText.replacingOccurrences(of: ",", with: "")
        guard let odo = Double(cleaned), odo > 0 else {
            reserveOdoError = OdoLogError.odoRequired.localizedDescription
            return
        }
        do {
            try store.validateReserveOdometer(odo, for: vehicle.id)
            store.markReserve(for: vehicle.id, at: odo, note: "Switched to reserve from Log fuel menu")
            reserveVehicle = nil
        } catch {
            reserveOdoError = error.localizedDescription
        }
    }

    private func openPendingQuickActionIfNeeded() {
        guard QuickActionsRouter.shared.consumeLogFuel() else { return }
        if let id = QuickActionsRouter.shared.takeVehicleID(), let vehicle = store.vehicle(id: id) {
            selectedTab = .log
            logFuelVehicle = vehicle
        } else {
            startLogFuel()
        }
    }

    private func refreshQuickActions() {
        // Home Screen long-press quick action only — no WidgetKit extension.
        let subtitle = store.preferredLogVehicle?.displayName
        QuickActionsRouter.shared.refreshShortcutItems(subtitle: subtitle)
    }
}
