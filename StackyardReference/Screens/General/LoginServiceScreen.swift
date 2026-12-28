import SwiftUI

/// Login Service: a sign-in button for an OpenID Connect service. Setup runs
/// as three steps in a sheet. Accounts connect in the system sign-in sheet.
struct LoginServiceScreen: View {
    static let callbackPath = "/api/auth/oidc/callback"

    @Environment(ConfigStore.self) private var store
    @State private var saved: ServerClient.LoginService?
    @State private var problem: String?
    @State private var setup: SetupMode?
    @State private var removingAccount: ServerClient.LoginService.Account?
    @State private var confirmRemoveService = false
    @State private var askingPassword = false
    @State private var password = ""
    @State private var connecting = false

    enum SetupMode: Identifiable {
        case new, edit
        var id: Self { self }
    }

    var body: some View {
        Form {
            if let saved {
                if saved.configured { summary(saved) } else { intro }
            }
        }
        .overlay {
            if !store.isServer {
                ContentUnavailableView("Needs a Server", image: "sy-err-key",
                                       description: Text("Connect to Stackyard to set up a login service."))
            } else if saved == nil, problem == nil {
                ProgressView()
            } else if saved == nil, let problem {
                ContentUnavailableView { Label { Text("Not Loaded") } icon: { MotionGlyph("sy-warning") } } description: { Text(problem) }
            }
        }
        .navigationTitle("Login Service")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if saved?.configured == true {
                ToolbarItem(placement: .primaryAction) {
                    Button("Edit") { setup = .edit }
                }
            }
        }
        .task { await load() }
        .onChange(of: problem) { _, problem in
            if let problem { announce(problem) }
        }
        .connectAccount(isPresented: $connecting) { saved = $0 }
        .sheet(item: $setup) { mode in
            if let saved {
                LoginServiceSetup(mode: mode, saved: saved, callback: callback) { self.saved = $0 }
            }
        }
        .alert(
            String(localized: "Remove \"\(removingAccount?.label ?? "")\"?"),
            isPresented: Binding { removingAccount != nil } set: { if !$0 { removingAccount = nil } },
            presenting: removingAccount
        ) { account in
            Button("Remove", role: .destructive) { Task { await remove(account) } }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("It can no longer sign in, and your other devices are signed out.")
        }
        .alert("Remove Login Service?", isPresented: $confirmRemoveService) {
            Button("Remove", role: .destructive) {
                password = ""
                askingPassword = true
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The sign-in button and all connected accounts are removed. Your password keeps working.")
        }
        .alert("Current Password", isPresented: $askingPassword) {
            SecureField("Password", text: $password)
                .textContentType(.password)
            Button("Remove", role: .destructive) { Task { await removeService() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Removing the login service needs your current password.")
        }
    }

    private var intro: some View {
        Section {
            Button("Set Up Login Service…") { setup = .new }
                .disabled(!secureCallback)
        } footer: {
            if secureCallback {
                Text("Add a sign-in button for a service such as Authentik, Authelia, Keycloak or Pocket ID. Your password keeps working.").foregroundStyle(Color.accessibleSecondary)
            } else {
                Label("The callback address must use HTTPS. Open Stackyard on its HTTPS address to set up a login service.", image: "sy-warning").foregroundStyle(Color.accessibleSecondary)
            }
        }
    }

    @ViewBuilder private func summary(_ saved: ServerClient.LoginService) -> some View {
        Section {
            ValueRow(String(localized: "Button Name"), value: saved.name ?? "")
            ValueRow(String(localized: "Issuer"), value: URLComponents(string: saved.address ?? "")?.host ?? saved.address ?? "")
            ValueRow(String(localized: "Client ID"), value: saved.clientId ?? "")
            CallbackRow(callback: callback)
        } header: {
            Text("Service")
        } footer: {
            if let problem {
                Label(problem, image: "sy-warning")
                    .foregroundStyle(Color.accessibleRed)
            }
        }

        Section {
            ForEach(saved.accounts) { account in
                Text(verbatim: account.label)
                    .swipeActions {
                        Button { removingAccount = account } label: { Label("Remove", image: "sy-trash") }
                            .tint(Color.swipeRed)
                    }
                    .contextMenu {
                        Button(role: .destructive) { removingAccount = account } label: { Label("Remove", image: "sy-trash") }
                    }
            }
            Button(saved.accounts.isEmpty ? String(localized: "Connect an Account…") : String(localized: "Connect Another Account…")) {
                connecting = true
            }
        } header: {
            Text("Accounts That Can Sign In")
        } footer: {
            Text("Sign in to your login service to add an account. Anyone with a connected account can sign in to Stackyard.").foregroundStyle(Color.accessibleSecondary)
        }

        Section {
            Button("Remove Login Service", role: .destructive) { confirmRemoveService = true }
        }
    }

    private var secureCallback: Bool { callback.hasPrefix("https://") }

    private var callback: String {
        if let stored = saved?.callback, !stored.isEmpty { return stored }
        guard let client = store.client else { return Self.callbackPath }
        return client.origin + Self.callbackPath
    }

    private func load() async {
        guard let client = store.client else { return }
        do throws(ServerError) {
            saved = try await client.loginService()
        } catch {
            problem = error.message
        }
    }

    private func removeService() async {
        guard let client = store.client else { return }
        problem = nil
        do throws(ServerError) {
            saved = try await client.saveLoginService(name: "", address: "", clientId: "", clientSecret: nil, callback: callback, currentPassword: password)
        } catch {
            problem = error.message
        }
    }

    private func remove(_ account: ServerClient.LoginService.Account) async {
        guard let client = store.client else { return }
        problem = nil
        do throws(ServerError) {
            saved = try await client.removeLoginAccount(account.id)
        } catch {
            problem = error.message
        }
    }
}

/// The callback address, with a copy button.
private struct CallbackRow: View {
    let callback: String
    @State private var copied = 0
    @State private var showsCheck = false

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Callback URL")
                Text(verbatim: callback)
                    .font(.subheadline)
                    .foregroundStyle(Color.accessibleSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            Button {
                copy()
            } label: {
                StackyardIcon(showsCheck ? "check" : "copy", size: 22)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(minWidth: 44, minHeight: 44)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Copy Callback URL")
        }
        .contentShape(Rectangle())
        .contextMenu {
            Button(action: copy) {
                Label("Copy", image: "sy-copy")
            }
        }
        .sensoryFeedback(.success, trigger: copied)
        .task(id: copied) {
            guard copied > 0 else { return }
            showsCheck = true
            AccessibilityNotification.Announcement(String(localized: "Copied")).post()
            try? await Task.sleep(for: .seconds(1.5))
            if !Task.isCancelled { showsCheck = false }
        }
    }

    private func copy() {
        UIPasteboard.general.string = callback
        copied += 1
    }
}

/// Setup in three steps: add Stackyard to the service, enter and check its
/// details, then name the button and connect an account. Editing opens at
/// the details step.
private struct LoginServiceSetup: View {
    let mode: LoginServiceScreen.SetupMode
    let callback: String
    let onSaved: (ServerClient.LoginService) -> Void

    @Environment(ConfigStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var saved: ServerClient.LoginService
    @State private var path: [Step] = []
    @FocusState private var field: Int?
    @State private var issuer: String
    @State private var clientID: String
    @State private var clientSecret = ""
    @State private var password = ""
    @State private var buttonName: String
    @State private var working = false
    @State private var problem: String?
    @State private var connecting = false

    private enum Step: Hashable { case details, finish }

    init(mode: LoginServiceScreen.SetupMode, saved: ServerClient.LoginService, callback: String, onSaved: @escaping (ServerClient.LoginService) -> Void) {
        self.mode = mode
        self.callback = callback
        self.onSaved = onSaved
        _saved = State(initialValue: saved)
        _issuer = State(initialValue: saved.address ?? "")
        _clientID = State(initialValue: saved.clientId ?? "")
        _buttonName = State(initialValue: saved.name ?? "")
    }

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if mode == .edit { details } else { addStackyard }
            }
            .navigationDestination(for: Step.self) { step in
                switch step {
                case .details: details
                case .finish: finish
                }
            }
        }
        .interactiveDismissDisabled(working)
        .onChange(of: problem) { _, problem in
            if let problem { announce(problem) }
        }
    }

    private var addStackyard: some View {
        Form {
            Section {
                CallbackRow(callback: callback)
            } footer: {
                Text("In your login service, create a client for Stackyard. When it asks for a redirect or callback URL, paste this one.").foregroundStyle(Color.accessibleSecondary)
            }
        }
        .navigationTitle("Add Stackyard")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel", role: .cancel) { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Next") { path.append(.details) }
            }
        }
    }

    private var details: some View {
        Form {
            URLFieldSection(
                title: "Issuer URL",
                text: $issuer,
                prompt: "https://auth.example.com",
                footer: issuerFooter,
                chain: FieldChain(focus: $field, index: 0, next: 1)
            )
            Section {
                FieldRow(title: String(localized: "Client ID"), text: $clientID, chain: FieldChain(focus: $field, index: 1, next: 2))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                FieldRow(
                    title: String(localized: "Client Secret"),
                    text: $clientSecret,
                    prompt: saved.configured ? String(localized: "Configured") : String(localized: "Required"),
                    secure: true,
                    chain: FieldChain(focus: $field, index: 2, next: needsPassword ? 3 : nil)
                )
            } footer: {
                if saved.configured {
                    Text("Leave Client Secret blank to keep the stored one. A different service or client removes the connected accounts.").foregroundStyle(Color.accessibleSecondary)
                } else {
                    Text("Copy these from the client you created in your login service.").foregroundStyle(Color.accessibleSecondary)
                }
            }
            if needsPassword {
                Section {
                    SecureField("Current Password", text: $password)
                        .textContentType(.password)
                        .chained(FieldChain(focus: $field, index: 3, next: nil))
                } footer: {
                    Text("Changing the login service needs your current password.").foregroundStyle(Color.accessibleSecondary)
                }
            }
            if let problem {
                Section {
                } footer: {
                    Label(problem, image: "sy-warning")
                        .foregroundStyle(Color.accessibleRed)
                }
            }
        }
        .navigationTitle("Service Details")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if mode == .edit {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                if working {
                    ProgressView()
                } else {
                    Button(mode == .edit ? String(localized: "Save") : String(localized: "Next"), role: .confirm) { Task { await saveDetails() } }
                        .disabled(!canSave)
                        .foregroundStyle(Color.onAccent)
                }
            }
        }
    }

    private var finish: some View {
        Form {
            Section {
                FieldRow(title: String(localized: "Button Name"), text: $buttonName, prompt: String(localized: "Optional"))
            } footer: {
                Text("The sign-in page shows this on the button.").foregroundStyle(Color.accessibleSecondary)
            }
            Section {
                ForEach(saved.accounts) { account in
                    Label { Text(verbatim: account.label) } icon: {
                        StackyardIcon("success").foregroundStyle(Color.success)
                    }
                }
                Button(saved.accounts.isEmpty ? String(localized: "Connect an Account…") : String(localized: "Connect Another Account…")) { connecting = true }
            } footer: {
                Text("Sign in to your login service to add an account. You can also do it later.").foregroundStyle(Color.accessibleSecondary)
            }
            if let problem {
                Section {
                } footer: {
                    Label(problem, image: "sy-warning")
                        .foregroundStyle(Color.accessibleRed)
                }
            }
        }
        .navigationTitle("Connect an Account")
        .navigationBarTitleDisplayMode(.inline)
        .connectAccount(isPresented: $connecting) { result in
            saved = result
            onSaved(result)
        }
        .navigationBarBackButtonHidden()
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                if working {
                    ProgressView()
                } else {
                    Button("Done", role: .confirm) { Task { await finishSetup() } }
                }
            }
        }
    }

    private var trimmedIssuer: String { issuer.trimmingCharacters(in: .whitespaces) }
    private var trimmedClient: String { clientID.trimmingCharacters(in: .whitespaces) }

    private var issuerIsSecure: Bool { trimmedIssuer.lowercased().hasPrefix("https://") }

    private var issuerFooter: LocalizedStringKey? {
        issuerIsSecure ? nil : "The Issuer URL must start with https://."
    }

    private var canSave: Bool {
        guard issuerIsSecure, !trimmedClient.isEmpty else { return false }
        guard saved.configured || !clientSecret.isEmpty else { return false }
        return !needsPassword || !password.isEmpty
    }

    /// The server takes a renamed button with the session alone. Any other change to a stored service needs the password.
    private var needsPassword: Bool {
        guard saved.configured else { return false }
        return !(trimmedIssuer == saved.address && trimmedClient == saved.clientId && clientSecret.isEmpty)
    }

    private func saveDetails() async {
        guard let client = store.client else { return }
        if saved.configured, !needsPassword {
            dismiss()
            return
        }
        working = true
        problem = nil
        defer { working = false }
        do throws(ServerError) {
            let result = try await client.saveLoginService(
                name: buttonName.trimmingCharacters(in: .whitespaces),
                address: trimmedIssuer,
                clientId: trimmedClient,
                clientSecret: clientSecret.trimmingCharacters(in: .whitespaces),
                callback: callback,
                currentPassword: needsPassword ? password : nil
            )
            saved = result
            buttonName = result.name ?? ""
            clientSecret = ""
            password = ""
            onSaved(result)
            if mode == .edit { dismiss() } else { path.append(.finish) }
        } catch {
            problem = error.message
        }
    }

    private func finishSetup() async {
        let name = buttonName.trimmingCharacters(in: .whitespaces)
        guard let client = store.client, name != (saved.name ?? "") else { return dismiss() }
        working = true
        problem = nil
        defer { working = false }
        do throws(ServerError) {
            onSaved(try await client.saveLoginService(
                name: name, address: saved.address ?? trimmedIssuer, clientId: saved.clientId ?? trimmedClient,
                clientSecret: nil, callback: callback, currentPassword: nil
            ))
            dismiss()
        } catch {
            problem = error.message
        }
    }
}
