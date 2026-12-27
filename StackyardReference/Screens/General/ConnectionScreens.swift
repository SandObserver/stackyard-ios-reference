import SwiftUI

struct DockerScreen: View {
    @Environment(ConfigStore.self) private var store

    var body: some View {
        @Bindable var store = store

        Form {
            URLFieldSection(
                title: "Docker Socket URL",
                text: $store.config.settings.socketProxyUrl,
                prompt: "http://socket-proxy:2375",
                footer: "Use the URL of a **socket proxy** container, never the Docker socket itself. A name such as `http://socket-proxy:2375` works only when this container and the proxy share a Docker network. An IP address works only when the proxy publishes its port beyond the host's own loopback."
            )
            ConnectionTest {
                let url = store.config.settings.socketProxyUrl.trimmingCharacters(in: .whitespaces)
                guard !url.isEmpty else { return (false, String(localized: "Enter the Docker Socket URL first.")) }
                guard let client = store.client else { return (true, String(localized: "Connected (Docker API 1.47)")) }
                do throws(ServerError) {
                    let probe = try await client.testDocker(url)
                    if probe.ok {
                        return (true, probe.version.map { String(localized: "Connected (Docker API \($0))") } ?? String(localized: "Connected"))
                    }
                    return (false, Self.reason(probe))
                } catch {
                    return (false, error.message)
                }
            }
        }
        .navigationTitle("Docker Socket")
        .navigationBarTitleDisplayMode(.inline)
    }

    /// The server's reason, with the network advice the web page adds.
    static func reason(_ probe: ServerClient.Probe) -> String {
        var text = probe.kind == "network"
            ? String(localized: "Nothing answered at that address. Check that the socket proxy is running.")
            : (probe.error ?? String(localized: "The socket proxy did not answer."))
        switch probe.hint {
        case "shared-network":
            text += " " + String(localized: "That name is resolved by Docker, which answers only for containers on a shared network. Put both on the same network, or use an address the proxy publishes.")
        case "publish-port":
            text += " " + String(localized: "A socket proxy published on the host's loopback cannot be reached from inside a container. Publish it on the Docker bridge address, or put both containers on a shared network and use the proxy's name.")
        default: break
        }
        return text
    }
}

struct ProxmoxScreen: View {
    @Environment(ConfigStore.self) private var store
    @State private var secret = ""

    var body: some View {
        @Bindable var store = store
        let settings = store.config.settings

        Form {
            URLFieldSection(title: "Proxmox URL", text: $store.config.settings.proxmoxUrl, prompt: "https://pve.example.com:8006")
            Section {
                FieldRow(title: String(localized: "Token ID"), text: $store.config.settings.proxmoxTokenId)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                FieldRow(
                    title: String(localized: "Secret"),
                    text: $secret,
                    prompt: settings.proxmoxSecretSet ? String(localized: "Configured") : String(localized: "Not Set"),
                    secure: true
                )
                .onSubmit { saveSecret() }
                .onDisappear { saveSecret() }
                Toggle("Allow Self-Signed Certificate", isOn: $store.config.settings.proxmoxSelfSigned)
            } footer: {
                Text("For Proxmox checks. Use an API token with the PVEAuditor role. If Privilege Separation is on, give the role to the token itself. Leave Secret blank to keep the stored one.").foregroundStyle(Color.accessibleSecondary)
            }
            ConnectionTest {
                let s = store.config.settings
                guard let client = store.client else { return (true, String(localized: "Connected (3 guests)")) }
                do throws(ServerError) {
                    let typed = secret.trimmingCharacters(in: .whitespaces)
                    let probe = try await client.testProxmox(url: s.proxmoxUrl, tokenId: s.proxmoxTokenId, secret: typed.isEmpty ? nil : typed, skipTlsVerify: s.proxmoxSelfSigned)
                    if probe.ok { return (true, String(localized: "Connected (\(probe.guests ?? 0) guests)")) }
                    return (false, probe.error ?? String(localized: "Proxmox did not answer."))
                } catch {
                    return (false, error.message)
                }
            }
        }
        .navigationTitle("Proxmox")
        .navigationBarTitleDisplayMode(.inline)
    }

    /// A typed secret replaces the stored one on the next save. Blank keeps it.
    private func saveSecret() {
        let typed = secret.trimmingCharacters(in: .whitespaces)
        guard !typed.isEmpty else { return }
        store.config.settings.proxmoxSecret = typed
        secret = ""
    }
}

struct AllowedAddressesScreen: View {
    @Environment(ConfigStore.self) private var store
    @State private var adding = false
    @State private var newAddress = ""
    @State private var refusal: String?

    /// The host this app talks to the server on, when it is not a local one.
    private var currentHost: String? {
        guard let host = store.client?.baseURL.host().flatMap(HostNames.hostname), !HostNames.isLocal(host) else { return nil }
        return host
    }

    var body: some View {
        let hosts = store.config.settings.allowedHosts
        let offerCurrent = currentHost.map { !hosts.contains($0) } ?? false
            && store.config.settings.passwordProtection && store.passwordSet

        List {
            Section {
                ForEach(hosts, id: \.self) { host in
                    Text(verbatim: host)
                }
                .onDelete(perform: remove)
                if offerCurrent, let currentHost {
                    Button {
                        add(currentHost)
                    } label: {
                        Label("Add \(currentHost)", image: "sy-plus")
                    }
                }
                Button {
                    newAddress = ""
                    adding = true
                } label: {
                    Label("Add Address", image: "sy-plus")
                }
                .disabled(hosts.count >= HostNames.max)
            } footer: {
                if offerCurrent {
                    Text("This app reaches Stackyard on an address that isn't listed. Add it to protect your sign-in attempts.").foregroundStyle(Color.accessibleSecondary)
                } else {
                    Text("With no password, Stackyard opens only on local addresses and the ones listed here. Up to \(HostNames.max) addresses.").foregroundStyle(Color.accessibleSecondary)
                }
            }
        }
        .navigationTitle("Allowed Addresses")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !hosts.isEmpty { EditButton() }
        }
        .alert("Add Address", isPresented: $adding) {
            TextField("nas.local", text: $newAddress)
                .accessibilityLabel("Address")
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
            Button("Add") { add(newAddress) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("A host name or IP address, such as nas.local or 192.168.1.10.")
        }
        .alert(
            String(localized: "Address Not Added"),
            isPresented: Binding { refusal != nil } set: { if !$0 { refusal = nil } },
            presenting: refusal
        ) { _ in
            Button("OK") {}
        } message: { text in
            Text(text)
        }
    }

    private func add(_ typed: String) {
        let trimmed = typed.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        guard let host = HostNames.hostname(trimmed) else {
            refusal = String(localized: "\(trimmed) is not a host name or IP address. Enter one such as nas.local or 192.168.1.10.")
            return
        }
        var hosts = store.config.settings.allowedHosts
        guard !hosts.contains(host) else { return }
        guard hosts.count < HostNames.max else {
            refusal = String(localized: "Too many addresses. The limit is \(HostNames.max).")
            return
        }
        hosts.append(host)
        store.config.settings.allowedHosts = hosts
    }

    /// Without a password, removing the address this app uses would lock it out.
    private func remove(_ offsets: IndexSet) {
        let hosts = store.config.settings.allowedHosts
        if let currentHost, !store.config.settings.passwordProtection,
           offsets.contains(where: { hosts[$0] == currentHost }) {
            refusal = String(localized: "Keep \(currentHost) in Allowed Addresses, or this app stops working. To remove it, use another address.")
            return
        }
        store.config.settings.allowedHosts.remove(atOffsets: offsets)
    }
}

struct PasswordSheet: View {
    let isChange: Bool
    var asksCurrent = false
    var asksCode = false
    /// Returns why the save failed, or nil.
    let onSave: (_ password: String, _ current: String?, _ code: String?) async -> String?
    @Environment(\.dismiss) private var dismiss
    @State private var password = ""
    @State private var confirmation = ""
    @State private var current = ""
    @State private var code = ""
    @State private var error: String?
    @State private var saving = false

    private static let minimum = 15

    private var ready: Bool {
        password.count >= Self.minimum && password == confirmation && (!asksCurrent || !current.isEmpty) && (!asksCode || !code.isEmpty)
    }

    private var mismatch: Bool { !confirmation.isEmpty && password != confirmation }

    var body: some View {
        NavigationStack {
            Form {
                if asksCurrent {
                    Section {
                        SecureField("Current Password", text: $current)
                            .textContentType(.password)
                    }
                }
                if asksCode {
                    Section {
                        TextField("Setup Code", text: $code)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    } footer: {
                        Text("Enter the setup code from the container log. Stackyard makes a new one at each restart.").foregroundStyle(Color.accessibleSecondary)
                    }
                }
                Section {
                    SecureField("Password", text: $password)
                        .textContentType(.newPassword)
                    SecureField("Confirm Password", text: $confirmation)
                        .textContentType(.newPassword)
                } footer: {
                    if mismatch {
                        Label("The passwords do not match.", image: "sy-warning")
                            .foregroundStyle(Color.accessibleRed)
                    } else if let error {
                        Label(error, image: "sy-warning")
                            .foregroundStyle(Color.accessibleRed)
                    } else {
                        Text("Use at least \(Self.minimum) characters.").foregroundStyle(Color.accessibleSecondary)
                    }
                }
            }
            .navigationTitle(isChange ? String(localized: "Change Password") : String(localized: "Set Password"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if saving {
                        ProgressView()
                    } else {
                        Button("Save", role: .confirm) {
                            saving = true
                            Task {
                                error = await onSave(password, asksCurrent ? current : nil, asksCode ? code.trimmingCharacters(in: .whitespaces) : nil)
                                saving = false
                                if let error { announce(error) }
                                if error == nil { dismiss() }
                            }
                        }
                        .disabled(!ready)
                        .foregroundStyle(Color.onAccent)
                    }
                }
            }
        }
        .interactiveDismissDisabled(!password.isEmpty)
        .onChange(of: mismatch) { _, now in
            if now { announce(String(localized: "The passwords do not match.")) }
        }
    }
}
