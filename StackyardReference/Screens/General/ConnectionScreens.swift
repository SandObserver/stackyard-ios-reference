import SwiftUI

struct DockerScreen: View {
    @Environment(ConfigStore.self) private var store

    var body: some View {
        @Bindable var store = store

        Form {
            Section {
                FieldRow(title: "Docker Socket URL", text: $store.config.settings.socketProxyUrl, prompt: "tcp://socket-proxy:2375")
                    .keyboardType(.URL)
                    .textContentType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }
            Section {
                ConnectionTest(
                    isConfigured: !store.config.settings.socketProxyUrl.isEmpty,
                    missingMessage: "Enter the Docker Socket URL first.",
                    successMessage: "Connected (Docker API 1.47)"
                )
            }
        }
        .navigationTitle("Docker Socket")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct ProxmoxScreen: View {
    @Environment(ConfigStore.self) private var store
    @State private var secret = ""

    var body: some View {
        @Bindable var store = store

        Form {
            Section {
                FieldRow(title: "Proxmox URL", text: $store.config.settings.proxmoxUrl, prompt: "https://pve.example.com:8006")
                    .keyboardType(.URL)
                    .textContentType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                FieldRow(title: "Token ID", text: $store.config.settings.proxmoxTokenId)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                FieldRow(title: "Secret", text: $secret, secure: true)
                Toggle("Allow Self-Signed Certificate", isOn: $store.config.settings.proxmoxSelfSigned)
                .tint(Color.success)
            }
            Section {
                ConnectionTest(
                    isConfigured: !store.config.settings.proxmoxUrl.isEmpty,
                    missingMessage: "Enter the Proxmox URL first.",
                    successMessage: "Connected (3 guests)"
                )
            }
        }
        .navigationTitle("Proxmox")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct AllowedAddressesScreen: View {
    @Environment(ConfigStore.self) private var store
    @State private var adding = false
    @State private var newAddress = ""

    var body: some View {
        let hosts = store.config.settings.allowedHosts

        List {
            if hosts.isEmpty {
                Text("Local addresses only")
                    .foregroundStyle(Color.accessibleSecondary)
            } else {
                ForEach(hosts, id: \.self) { host in
                    Text(host)
                }
                .onDelete { offsets in
                    store.config.settings.allowedHosts.remove(atOffsets: offsets)
                }
            }
        }
        .navigationTitle("Allowed Addresses")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    newAddress = ""
                    adding = true
                } label: {
                    Label("Add", image: "sy-plus")
                }
            }
        }
        .alert("Add Address", isPresented: $adding) {
            TextField("stackyard.example.com", text: $newAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
            Button("Add") {
                let address = newAddress.trimmingCharacters(in: .whitespaces)
                if !address.isEmpty, !hosts.contains(address) {
                    store.config.settings.allowedHosts.append(address)
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("A host name or IP address that may open Stackyard.")
        }
    }
}

struct PasswordSheet: View {
    let isChange: Bool
    let onSave: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var password = ""
    @State private var confirmation = ""

    private var mismatch: Bool { !confirmation.isEmpty && password != confirmation }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    SecureField("Password", text: $password)
                        .textContentType(.newPassword)
                    SecureField("Confirm Password", text: $confirmation)
                        .textContentType(.newPassword)
                } footer: {
                    Group {
                        if mismatch {
                            Label("The passwords do not match.", image: "sy-warning")
                                .foregroundStyle(Color.accessibleRed)
                        }
                    }
                    .foregroundStyle(Color.accessibleSecondary)
                }
            }
            .navigationTitle(isChange ? "Change Password" : "Set Password")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", role: .confirm) {
                        onSave()
                        dismiss()
                    }
                    .disabled(password.isEmpty || password != confirmation)
                }
            }
        }
        .interactiveDismissDisabled(!password.isEmpty)
    }
}
