import SwiftUI
import UserNotifications

struct VehicleCareSection: View {
    @Environment(OdoLogStore.self) private var store
    let vehicle: Vehicle
    private var care: VehicleCareStore { .shared }

    var body: some View {
        DashCard {
            VStack(alignment: .leading, spacing: 12) {
                NavigationLink {
                    VehicleCareView(vehicle: vehicle)
                } label: {
                    Label("Service & documents", systemImage: "wrench.and.screwdriver")
                        .font(.headline)
                }
                ForEach(care.rules.filter { $0.vehicleID == vehicle.id }) { rule in
                    let resolved = rule.resolved(using: store.allMaintenance)
                    HStack {
                        Text(rule.name)
                        Spacer()
                        ServiceStatusChip(status: resolved.status(odometer: store.careOdometer(for: vehicle.id)))
                    }
                }
                if !care.rules.contains(where: { $0.vehicleID == vehicle.id }) {
                    Text("Add service reminders and document expiry alerts.")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            }
        }
    }
}

struct ServiceStatusChip: View {
    let status: ServiceStatus
    var body: some View {
        Text(status.rawValue)
            .font(.caption.weight(.semibold))
            .foregroundStyle(status == .overdue ? .red : status == .dueSoon ? .orange : .secondary)
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(.quaternary, in: Capsule())
    }
}

struct VehicleCareView: View {
    @Environment(OdoLogStore.self) private var store
    @Environment(AppSettings.self) private var settings
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    let vehicle: Vehicle
    @State private var editingRule: ServiceRule?
    @State private var editingDocument: VehicleDocument?
    @State private var showExplanation = false
    @State private var authorization: UNAuthorizationStatus = .notDetermined
    @State private var errorText: String?
    private var care: VehicleCareStore { .shared }

    var body: some View {
        List { Group {
            if authorization == .denied {
                Section {
                    Text("Notifications are off. Your reminders still appear in OdoLog.")
                    Button("Open notification settings") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    }
                }
            } else if !settings.remindersEnabled || authorization == .notDetermined {
                Button("Enable reminder notifications") { showExplanation = true }
            }
            if let error = errorText ?? care.errorMessage ?? care.notificationMessage {
                Text(error).foregroundStyle(.orange)
            }
            Section("Service") {
                ForEach(care.rules.filter { $0.vehicleID == vehicle.id }) { rule in
                    let resolved = rule.resolved(using: store.allMaintenance)
                    Button { editingRule = resolved } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(rule.name).foregroundStyle(.primary)
                                Spacer()
                                ServiceStatusChip(status: resolved.status(odometer: store.careOdometer(for: vehicle.id)))
                            }
                            if let odo = resolved.dueOdo { Text("Due at \(Format.km(odo))").font(.caption) }
                            if let date = resolved.dueDate() { Text("Due \(date.formatted(date: .abbreviated, time: .omitted))").font(.caption) }
                        }
                    }
                }
                Button("Add service reminder", systemImage: "plus") {
                    editingRule = ServiceRule(vehicleID: vehicle.id, name: "Engine oil", intervalKm: 10000, intervalMonths: 12)
                        .resolved(using: store.allMaintenance)
                }
                Button("Add suggested rules") {
                    do {
                        try care.seed(for: vehicle, entries: store.allMaintenance)
                        reminderSaved()
                    } catch { errorText = error.localizedDescription }
                }
                Text("Suggested intervals are starting points. Check your vehicle's service manual and set the actual last-done date and odometer.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Documents") {
                ForEach(care.documents.filter { $0.vehicleID == vehicle.id }) { document in
                    Button { editingDocument = document } label: {
                        VStack(alignment: .leading) {
                            Text(document.name).foregroundStyle(.primary)
                            Text("Expires \(document.expiryDate.formatted(date: .abbreviated, time: .omitted))")
                                .font(.caption)
                                .foregroundStyle(document.isExpiring() ? .orange : .secondary)
                        }
                    }
                }
                Button("Add document", systemImage: "plus") {
                    editingDocument = VehicleDocument(vehicleID: vehicle.id, name: "Insurance", expiryDate: .now)
                }
            }
            Section {
                Text("Reminders, documents and photos are stored on this device. Date alerts work while OdoLog is closed. Mileage alerts update when you save an odometer or open the app.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }.odoRowBackground() }.odoListBackground()
        .navigationTitle("Service & documents")
        .sheet(item: $editingRule, onDismiss: reminderSaved) { rule in
            NavigationStack { ServiceRuleEditor(rule: rule) }
        }
        .sheet(item: $editingDocument, onDismiss: reminderSaved) { document in
            NavigationStack { VehicleDocumentEditor(document: document) }
        }
        .alert("Remind you when something is due?", isPresented: $showExplanation) {
            Button("Allow notifications") {
                Task {
                    settings.remindersEnabled = await ReminderService.requestAuthorization()
                    authorization = await ReminderService.authorizationStatus()
                    await ReminderService.reschedule(using: store, enabled: settings.remindersEnabled)
                }
            }
            Button("Not now", role: .cancel) {}
        } message: {
            Text("OdoLog uses local notifications for service dates, mileage thresholds and document expiry. No push service is used. You can change this in Settings.")
        }
        .task { authorization = await ReminderService.authorizationStatus() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { authorization = await ReminderService.authorizationStatus() } }
        }
    }

    private func reminderSaved() {
        let hasReminder = care.rules.contains { $0.vehicleID == vehicle.id } || care.documents.contains { $0.vehicleID == vehicle.id }
        if hasReminder && authorization == .notDetermined &&
            !UserDefaults.standard.bool(forKey: "odolog.care.explanationShown") {
            UserDefaults.standard.set(true, forKey: "odolog.care.explanationShown")
            showExplanation = true
        }
        Task { await ReminderService.reschedule(using: store, enabled: settings.remindersEnabled) }
    }
}

struct VehicleCareObserver: ViewModifier {
    @Environment(OdoLogStore.self) private var store
    @Environment(AppSettings.self) private var settings
    private var care: VehicleCareStore { .shared }

    func body(content: Content) -> some View {
        content
            .onChange(of: store.allRefuels) { _, _ in refresh() }
            .onChange(of: store.allMaintenance) { _, _ in refresh() }
            .onChange(of: store.allTrips) { _, _ in refresh() }
            .onChange(of: store.vehicles) { _, _ in refresh() }
            .onChange(of: care.rules) { _, _ in refresh() }
            .onChange(of: care.documents) { _, _ in refresh() }
            .onChange(of: settings.remindersEnabled) { _, _ in refresh() }
    }

    private func refresh() {
        Task { await ReminderService.reschedule(using: store, enabled: settings.remindersEnabled) }
    }
}
