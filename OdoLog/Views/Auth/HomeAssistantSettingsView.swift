import SwiftUI
import UIKit

/// Settings ▸ Advanced ▸ Home Assistant: the car as a Home Assistant device, plus the
/// older webhook.
struct HomeAssistantSettingsView: View {
    @Environment(OdoLogStore.self) private var store
    @Bindable private var sync = HACarSync.shared
    private let location = HAParkedLocation.shared
    @State private var token = ""
    @State private var isTesting = false
    @State private var confirmRemove = false

    private var cars: [Vehicle] { store.vehicles.filter { $0.icon == .car } }

    var body: some View {
        Form {
            Section {
                Toggle("Share with Home Assistant", isOn: $sync.isEnabled)
                TextField("https://homeassistant.example.com", text: $sync.baseURLText)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .font(.footnote.monospaced())
            } header: {
                Text("Home Assistant")
            } footer: {
                Text("Use an address your iPhone can reach away from home (Nabu Casa, a tunnel or your own domain) so drives sync on the road.")
            }

            if let reg = sync.registration {
                Section {
                    LabeledContent("Device", value: reg.deviceName)
                    LabeledContent("Registered", value: reg.registeredAt.formatted(date: .abbreviated, time: .shortened))
                    if reg.cloudhookURL != nil { LabeledContent("Sends via", value: "Nabu Casa cloud") }
                    Button("Remove from this iPhone", role: .destructive) { confirmRemove = true }
                } header: {
                    Text("Car device")
                } footer: {
                    Text("Shows up in Home Assistant under Settings ▸ Devices & services ▸ Mobile App.")
                }
            } else {
                registerSection
            }

            Section {
                ForEach(HAGroup.allCases) { group in
                    Toggle(isOn: binding(for: group)) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(group.title)
                            Text(group.detail).font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                }
                if sync.groups.contains(.location), !location.hasAlways {
                    Button("Allow “Always” location") {
                        if location.authorization == .notDetermined || location.authorization == .authorizedWhenInUse {
                            location.requestAlways()
                        } else if let url = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    }
                }
            } header: {
                Text("Share")
            } footer: {
                Text("Each is its own set of entities. Anything your car doesn't report is left out.")
            }

            Section {
                Picker("Live updates every", selection: $sync.intervalSeconds) {
                    ForEach(HACarSync.intervalChoices, id: \.self) { Text("\($0) s").tag($0) }
                }
                Button(isTesting ? "Sending…" : "Send test") {
                    isTesting = true
                    Task {
                        await sync.sendTest()
                        isTesting = false
                    }
                }
                .disabled(isTesting || sync.registration == nil)
                LabeledContent("Last sync") {
                    if let at = sync.lastSyncAt {
                        Text(at, format: .relative(presentation: .named))
                    } else {
                        Text("Never")
                    }
                }
                if sync.queuedCount > 0 {
                    LabeledContent("Waiting to send", value: "\(sync.queuedCount)")
                }
                if let status = sync.lastStatus {
                    Text(status)
                        .font(.footnote)
                        .foregroundStyle(sync.lastFailed ? Color.red : Color.secondary)
                }
            } header: {
                Text("Updates")
            } footer: {
                Text("While the adapter is connected, readings go out in one batch per interval, and only the ones that changed. Parked, nothing is sent unless something changes. Updates made offline wait and go out in order; live readings older than 10 minutes are dropped, trips and fills are kept.")
            }

            HomeAssistantSection()
        }
        .navigationTitle("Home Assistant")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Remove the car from this iPhone?", isPresented: $confirmRemove, titleVisibility: .visible) {
            Button("Remove", role: .destructive) { sync.forgetRegistration() }
        } message: {
            Text("OdoLog stops sending. The device and its history stay in Home Assistant until you delete it there.")
        }
    }

    private var registerSection: some View {
        Section {
            if cars.count > 1 {
                Picker("Car", selection: vehicleBinding) {
                    ForEach(cars) { Text($0.displayName).tag(Optional($0.id)) }
                }
            } else if let car = sync.candidateVehicle(in: store) {
                LabeledContent("Car", value: car.displayName)
            }
            SecureField(sync.hasToken ? "Saved token — leave blank to reuse" : "Long-lived access token", text: $token)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button(sync.isBusy ? "Registering…" : "Register car") {
                Task {
                    await sync.register(token: token)
                    if sync.registration != nil { token = "" }
                }
            }
            .disabled(sync.isBusy || sync.baseURL == nil || (token.isEmpty && !sync.hasToken))
            if sync.hasToken {
                Button("Forget saved token", role: .destructive) { sync.forgetToken() }
            }
        } header: {
            Text("Register")
        } footer: {
            Text("In Home Assistant open your profile ▸ Security ▸ Long-lived access tokens ▸ Create token, and paste it here. It's only needed to register and stays in this iPhone's Keychain. No YAML needed.")
        }
    }

    private var vehicleBinding: Binding<UUID?> {
        Binding(
            get: { sync.candidateVehicle(in: store)?.id },
            set: { sync.vehicleID = $0 }
        )
    }

    private func binding(for group: HAGroup) -> Binding<Bool> {
        Binding(
            get: { sync.groups.contains(group) },
            set: { on in
                if on {
                    sync.groups.insert(group)
                    if group == .location, location.authorization == .notDetermined || location.authorization == .authorizedWhenInUse {
                        location.requestAlways()
                    }
                } else {
                    sync.groups.remove(group)
                }
            }
        )
    }
}
