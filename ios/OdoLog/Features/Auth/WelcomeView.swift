import SwiftUI

struct WelcomeView: View {
    @Environment(AppStore.self) private var store
    @State private var isSignUp = false
    @State private var name = ""
    @State private var email = ""
    @State private var password = ""
    @State private var busy = false
    @State private var message: String?
    @State private var info: String?
    @State private var sendingReset = false
    @FocusState private var focus: Field?
    enum Field { case name, email, password }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                Spacer(minLength: 40)
                Image(systemName: "car.side.fill")
                    .font(.system(size: 84, weight: .ultraLight))
                    .foregroundStyle(LinearGradient(colors: [.white, .white.opacity(0.4)], startPoint: .top, endPoint: .bottom))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 20)
                    .background(
                        Ellipse().fill(RadialGradient(colors: [Theme.lime.opacity(0.22), .clear], center: .center, startRadius: 2, endRadius: 160))
                            .offset(y: 50)
                    )

                TwoToneTitle(muted: isSignUp ? "Let's get rolling." : "Welcome back.", bold: "Every kilometre, logged.")

                VStack(spacing: 12) {
                    if isSignUp {
                        field("Name", text: $name, field: .name).textContentType(.name)
                    }
                    field("Email", text: $email, field: .email)
                        .textContentType(.emailAddress).keyboardType(.emailAddress).textInputAutocapitalization(.never)
                    SecureField("Password", text: $password)
                        .textContentType(isSignUp ? .newPassword : .password)
                        .focused($focus, equals: .password)
                        .submitLabel(.go)
                        .onSubmit(submit)
                        .padding(16)
                        .background(Theme.card, in: .rect(cornerRadius: 16, style: .continuous))
                    if !isSignUp {
                        HStack {
                            Spacer()
                            Button(action: sendReset) {
                                HStack(spacing: 6) {
                                    if sendingReset { ProgressView().controlSize(.small) }
                                    Text("Forgot password?")
                                }
                            }
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(Theme.lime)
                            .disabled(sendingReset)
                        }
                    }
                }

                if let message {
                    Text(message).font(.footnote).foregroundStyle(Theme.coral)
                }
                if let info {
                    Label(info, systemImage: "envelope.badge")
                        .font(.footnote).foregroundStyle(Theme.lime)
                }

                Button(action: submit) {
                    HStack {
                        if busy { ProgressView().tint(.black) }
                        Text(isSignUp ? "Create account" : "Sign in").fontWeight(.semibold)
                    }
                    .frame(maxWidth: .infinity, minHeight: 54)
                    .background(Theme.lime, in: .capsule)
                    .foregroundStyle(.black)
                }
                .disabled(busy || email.isEmpty || password.count < 6)
                .opacity(email.isEmpty || password.count < 6 ? 0.5 : 1)

                Button(isSignUp ? "Have an account? Sign in" : "New here? Create an account") {
                    withAnimation { isSignUp.toggle(); message = nil; info = nil }
                }
                .font(.subheadline).foregroundStyle(Theme.secondaryText)
                .frame(maxWidth: .infinity)

                VStack(spacing: 8) {
                    Button {
                        Task { await store.useLocally() }
                    } label: {
                        Text("Use without an account")
                            .frame(maxWidth: .infinity, minHeight: 50)
                            .background(Theme.card, in: .capsule)
                            .foregroundStyle(.white)
                    }
                    Text("Data stays on this iPhone only and won't sync.")
                        .font(.caption).foregroundStyle(Theme.tertiaryText)
                }
                .padding(.top, 8)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 30)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Theme.background.ignoresSafeArea())
    }

    private func field(_ title: String, text: Binding<String>, field: Field) -> some View {
        TextField(title, text: text)
            .focused($focus, equals: field)
            .autocorrectionDisabled()
            .padding(16)
            .background(Theme.card, in: .rect(cornerRadius: 16, style: .continuous))
    }

    private func sendReset() {
        let address = email.trimmingCharacters(in: .whitespaces)
        message = nil
        info = nil
        guard address.contains("@") else {
            message = "Enter your email above first."
            focus = .email
            return
        }
        sendingReset = true
        Task {
            defer { sendingReset = false }
            do {
                try await SupabaseClient.shared.sendPasswordReset(email: address)
                info = "Reset link sent to \(address). Open it on any device, set a new password on odolog.online, then sign in here."
            } catch {
                message = error.localizedDescription
            }
        }
    }

    private func submit() {
        guard !busy, !email.isEmpty, password.count >= 6 else { return }
        busy = true
        message = nil
        Task {
            defer { busy = false }
            do {
                if isSignUp {
                    let ok = try await store.signUp(email: email.trimmingCharacters(in: .whitespaces), password: password, name: name)
                    if !ok { message = "Check your inbox to confirm your email, then sign in." ; isSignUp = false }
                } else {
                    try await store.signIn(email: email.trimmingCharacters(in: .whitespaces), password: password)
                }
            } catch {
                message = error.localizedDescription
            }
        }
    }
}
