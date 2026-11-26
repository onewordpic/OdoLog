import SwiftUI

/// Shown after opening a password-reset link: you're signed in, choose a new password.
struct SetNewPasswordSheet: View {
    @Environment(OdoLogStore.self) private var store
    @Environment(AppSettings.self) private var settings
    @Environment(\.dismiss) private var dismiss
    @State private var password = ""
    @State private var confirm = ""
    @State private var isSaving = false
    @State private var errorText: String?

    private var problem: String? {
        if !password.isEmpty && password.count < 6 { return "Use at least 6 characters." }
        if !confirm.isEmpty && confirm != password { return "Passwords don't match." }
        return nil
    }
    private var canSave: Bool { password.count >= 6 && password == confirm && !isSaving }

    var body: some View {
        Form {
            Section {
                SecureField("New password", text: $password)
                    .textContentType(.newPassword)
                SecureField("Confirm new password", text: $confirm)
                    .textContentType(.newPassword)
            } footer: {
                Text(problem ?? errorText ?? "You're signed in from your reset link. This password works on every device and on odolog.online.")
                    .foregroundStyle(problem != nil || errorText != nil ? .red : .secondary)
            }
        }
        .navigationTitle("Set new password")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Later") {
                    store.isRecoveringPassword = false
                    dismiss()
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                if isSaving {
                    ProgressView()
                } else {
                    Button("Save") { Task { await save() } }
                        .fontWeight(.semibold)
                        .disabled(!canSave)
                }
            }
        }
        .tint(settings.accentColor)
        .interactiveDismissDisabled(isSaving)
    }

    private func save() async {
        isSaving = true
        errorText = nil
        defer { isSaving = false }
        do {
            try await store.updatePassword(password)
            store.statusMessage = "Password updated."
            dismiss()
        } catch {
            errorText = error.localizedDescription
        }
    }
}
