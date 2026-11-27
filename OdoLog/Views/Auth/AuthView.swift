import SwiftUI

/// Username + password sign-in to your own Supabase project. Accounts are made in the
/// Supabase dashboard, so there's no sign-up, Google or email reset here.
struct AuthView: View {
    @Environment(OdoLogStore.self) private var store
    @Environment(AppSettings.self) private var settings
    @Environment(\.dismiss) private var dismiss

    @State private var username = ""
    @State private var password = ""
    @State private var isWorking = false
    @State private var errorText: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Welcome")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text("Sign in to sync this garage, or keep it on this iPhone.")
                        .font(.title2.weight(.bold))
                        .fixedSize(horizontal: false, vertical: true)
                }

                DashCard {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("Sign in")
                            .font(.headline)
                        TextField("Username", text: $username)
                            .textContentType(.username)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .padding(12)
                            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        SecureField("Password", text: $password)
                            .textContentType(.password)
                            .padding(12)
                            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .onSubmit { Task { await submit() } }

                        Button {
                            Task { await submit() }
                        } label: {
                            Group {
                                if isWorking { ProgressView() } else { Text("Sign in").font(.headline) }
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .foregroundStyle(settings.onAccent)
                            .background(settings.accentColor.opacity(canSubmit ? 1 : 0.4), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .disabled(!canSubmit || isWorking)
                    }
                }

                DashCard {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Guest")
                            .font(.headline)
                        Text("Stays on this iPhone until you sign in, then uploads to your account automatically.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Button { dismiss() } label: {
                            Label("Continue as guest", systemImage: "iphone")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                                .background(Color.primary.opacity(0.06), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }

                if let errorText {
                    DashCard {
                        Text(errorText)
                            .font(.subheadline)
                            .foregroundStyle(.red)
                    }
                }
            }
            .padding(16)
        }
        .background { DashBackdrop() }
        .fontDesign(.rounded)
        .navigationTitle("Account")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Close") { dismiss() }
            }
        }
        .disabled(isWorking)
    }

    private var canSubmit: Bool {
        !username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !password.isEmpty
    }

    private func submit() async {
        guard canSubmit else { return }
        isWorking = true
        errorText = nil
        defer { isWorking = false }
        do {
            try await store.signIn(username: username, password: password)
            dismiss()
        } catch {
            let text = error.localizedDescription
            errorText = text.localizedCaseInsensitiveContains("invalid")
                ? "Wrong username or password."
                : text
        }
    }
}
