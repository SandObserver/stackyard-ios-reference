import SwiftUI

/// First launch, and after signing out: connect to a Stackyard server or
/// open the demo.
struct ConnectScreen: View {
    @Environment(ConfigStore.self) private var store
    @State private var address = ""
    @State private var password = ""
    @State private var needsPassword = false
    @State private var working = false
    @State private var error: ServerError?
    @FocusState private var focus: Field?

    private enum Field { case address, password }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ConnectHeader()
                }

                Section {
                    TextField("Server Address", text: $address, prompt: Text(verbatim: "http://192.168.1.10:8702"))
                        .keyboardType(.URL)
                        .textContentType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.continue)
                        .focused($focus, equals: .address)
                        .onSubmit { Task { await submit() } }
                        .onChange(of: address) { needsPassword = false; error = nil }
                        .accessibilityLabel("Server Address")
                    if needsPassword {
                        SecureField("Password", text: $password)
                            .textContentType(.password)
                            .submitLabel(.go)
                            .focused($focus, equals: .password)
                            .onSubmit { Task { await submit() } }
                    }
                } header: {
                    Text("Server Address")
                } footer: {
                    if let error {
                        Text(error.message)
                            .foregroundStyle(Color.accessibleRed)
                    }
                }

                Section {
                    Button {
                        Task { await submit() }
                    } label: {
                        HStack {
                            Text(needsPassword ? String(localized: "Sign In") : String(localized: "Continue"))
                            if working {
                                Spacer()
                                ProgressView()
                            }
                        }
                    }
                    .disabled(working || address.trimmingCharacters(in: .whitespaces).isEmpty || (needsPassword && password.isEmpty))
                }

                Section {
                    Button("Try the Demo") { store.useDemo() }
                        .disabled(working)
                } footer: {
                    Text("Shows a sample dashboard. Nothing is sent anywhere.").foregroundStyle(Color.accessibleSecondary)
                }

                Section {
                    Link(destination: URL(string: "https://stackyard.sandobserver.com/docs/")!) {
                        Label("What Is Stackyard?", systemImage: "questionmark.circle")
                    }
                } footer: {
                    Text("Stackyard is a dashboard you run on your own server. The docs show how to install it.").foregroundStyle(Color.accessibleSecondary)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .onChange(of: error) { _, error in
                if let error { announce(error.message) }
            }
        }
    }

    private func submit() async {
        guard !working else { return }
        guard let url = ServerClient.normalisedURL(address) else {
            error = .invalidAddress
            return
        }
        working = true
        defer { working = false }
        error = nil
        do {
            if !needsPassword {
                let status = try await ServerClient(baseURL: url).authStatus()
                if status.enabled, !status.authenticated {
                    needsPassword = true
                    focus = .password
                    return
                }
            }
            try await store.connect(to: url, password: needsPassword ? password : nil)
            password = ""
        } catch {
            self.error = error
            if error == .incorrectPassword { password = "" }
        }
    }
}

private struct ConnectHeader: View {
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "square.grid.2x2")
                .resizable()
                .scaledToFit()
                .frame(width: 56, height: 56)
                .foregroundStyle(.tint)
                .accessibilityHidden(true)
            Text("Connect to Stackyard")
                .font(.title2.bold())
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
            Text("Enter the address you open your dashboard at.")
                .font(.subheadline)
                .foregroundStyle(Color.accessibleSecondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .listRowBackground(Color.clear)
    }
}
