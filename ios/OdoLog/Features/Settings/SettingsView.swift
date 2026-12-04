import SwiftUI

struct SettingsView: View {
    @Environment(AppStore.self) private var store
    @State private var profile = Profile()
    @State private var notify = ReminderScheduler.isEnabled
    @State private var confirmWipe = false
    @State private var confirmSignOut = false
    @State private var sheet: FormSheet?
    @State private var error: String?

    var body: some View {
        List {
            Section {
                HStack(spacing: 14) {
                    Text(initials)
                        .font(.title3.weight(.semibold)).foregroundStyle(.black)
                        .frame(width: 54, height: 54).background(Theme.lime, in: .circle)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(profile.displayName.isEmpty ? "You" : profile.displayName).font(.headline)
                        Text(store.mode == .cloud ? (store.email ?? "Signed in") : "On this iPhone only")
                            .font(.subheadline).foregroundStyle(Theme.secondaryText)
                    }
                }
                .padding(.vertical, 4)
                TextField("Display name", text: $profile.displayName)
                    .onSubmit(saveProfile)
                TextField("Home city", text: $profile.defaultCity)
                    .textInputAutocapitalization(.words)
                    .onSubmit(saveProfile)
            }

            Section {
                ForEach(store.vehicles) { v in
                    Button { sheet = .vehicle(v) } label: {
                        Label { Text(v.name).foregroundStyle(.white) } icon: { Image(systemName: v.kind.symbol) }
                    }
                }
                Button { sheet = .vehicle(nil) } label: { Label("Add vehicle", systemImage: "plus.circle.fill") }
            } header: { Text("Garage") }

            Section {
                if store.mode == .cloud {
                    LabeledContent("Sync") {
                        if store.isLoading { ProgressView() } else {
                            Text(store.lastSynced.map { "Updated \($0.formatted(.relative(presentation: .named)))" } ?? "—")
                        }
                    }
                    Button("Sync now") { Task { await store.refresh() } }
                } else {
                    Button("Sign in to sync across devices") { Task { await store.signOut() } }
                }
            } header: { Text("Sync") } footer: {
                Text(store.mode == .cloud
                     ? "Your data lives in your OdoLog account and appears on every iPhone and browser you sign in on. Vehicle photos and 3D models stay on each device."
                     : "Data on this iPhone isn't backed up or synced. Sign in to use the same account as the web app.")
            }

            Section("Reminders") {
                Toggle("Notifications", isOn: $notify)
                    .onChange(of: notify) { _, on in
                        ReminderScheduler.isEnabled = on
                        Task {
                            if on { _ = await ReminderScheduler.requestAuthorization() }
                            await ReminderScheduler.reschedule(store.reminders)
                        }
                    }
            }

            DashboardDisplaySection()

            Section("OBD") {
                LabeledContent("Supported", value: "Bluetooth LE ELM327")
                Link(destination: URL(string: "https://odolog.online")!) { Label("Open OdoLog on the web", systemImage: "safari") }
            }

            Section {
                Button("Erase all data", role: .destructive) { confirmWipe = true }
                if store.mode == .cloud {
                    Button("Sign out", role: .destructive) { confirmSignOut = true }
                }
            } footer: {
                Text("OdoLog \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "") · native")
            }
        }
        .listRowBackground(Theme.card)
        .scrollContentBackground(.hidden)
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle("Settings")
        .onAppear { profile = store.snapshot.profile }
        .onDisappear(perform: saveProfile)
        .sheet(item: $sheet) { FormSheetView(sheet: $0) }
        .confirmationDialog("Erase everything?", isPresented: $confirmWipe, titleVisibility: .visible) {
            Button("Erase all vehicles and logs", role: .destructive) {
                Task { do { try await store.wipeAll() } catch { self.error = error.localizedDescription } }
            }
        } message: {
            Text(store.mode == .cloud ? "This deletes your data from your account on every device. It can't be undone." : "This can't be undone.")
        }
        .confirmationDialog("Sign out?", isPresented: $confirmSignOut, titleVisibility: .visible) {
            Button("Sign out", role: .destructive) { Task { await store.signOut() } }
        }
        .alert("Something went wrong", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(error ?? "") }
    }

    private var initials: String {
        let parts = profile.displayName.split(separator: " ").prefix(2)
        let s = parts.compactMap(\.first).map(String.init).joined()
        return s.isEmpty ? "O" : s.uppercased()
    }

    private func saveProfile() {
        guard profile != store.snapshot.profile else { return }
        let p = profile
        Task { try? await store.saveProfile(p) }
    }
}
