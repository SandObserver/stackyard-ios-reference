import SwiftUI

/// Login Service as one plain screen. Stackyard walks through it in three
/// steps; the fields and actions are the same.
struct LoginServiceScreen: View {
    private static let callbackURL = "https://stackyard.example.com/api/auth/oidc/callback"

    @State private var buttonName = ""
    @State private var issuer = ""
    @State private var clientID = ""
    @State private var clientSecret = ""
    @State private var accounts: [String] = []
    @State private var removingAccount: String?
    @State private var confirmRemoveService = false

    private var isConfigured: Bool { !issuer.isEmpty && !clientID.isEmpty }

    var body: some View {
        Form {
            Section {
                Text("Add a sign-in button for a service that supports OpenID Connect.")
                    .foregroundStyle(Color.accessibleSecondary)
            }

            Section {
                ValueRow("Callback URL", value: Self.callbackURL)
                    .textSelection(.enabled)
                ConfirmingButton(title: "Copy", doneTitle: "Copied") {
                    UIPasteboard.general.string = Self.callbackURL
                }
            } header: {
                Group {
                    Text("Add Stackyard to your login service")
                }
                .foregroundStyle(Color.accessibleSecondary)
            } footer: {
                Text("In your login service, create a client for Stackyard. When it asks for a redirect or callback URL, paste this one.")
                    .foregroundStyle(Color.accessibleSecondary)
            }

            Section(titled: "Service Details") {
                FieldRow(title: "Button Name", text: $buttonName)
                FieldRow(title: "Issuer URL", text: $issuer, prompt: "https://auth.example.com")
                    .keyboardType(.URL)
                    .textContentType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                FieldRow(title: "Client ID", text: $clientID)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                FieldRow(title: "Client Secret", text: $clientSecret, secure: true)
            }

            Section(titled: "Accounts That Can Sign In") {
                ForEach(accounts, id: \.self) { account in
                    Text(account)
                        .swipeActions {
                            Button("Remove") { removingAccount = account }
                                .tint(Color.swipeRed)
                        }
                }
                Button(accounts.isEmpty ? "Connect an Account…" : "Connect Another Account…") {
                    accounts.append("user\(accounts.count + 1)@example.com")
                }
                .disabled(!isConfigured)
            }

            if isConfigured {
                Section {
                    Button("Remove Login Service", role: .destructive) { confirmRemoveService = true }
                        .foregroundStyle(Color.accessibleRed)
                }
            }
        }
        .navigationTitle("Login Service")
        .navigationBarTitleDisplayMode(.inline)
        .alert(
            "Remove \"\(removingAccount ?? "")\"?",
            isPresented: Binding { removingAccount != nil } set: { if !$0 { removingAccount = nil } },
            presenting: removingAccount
        ) { account in
            Button("Remove", role: .destructive) { accounts.removeAll { $0 == account } }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("It can no longer sign in, and your other devices are signed out.")
        }
        .alert("Remove Login Service?", isPresented: $confirmRemoveService) {
            Button("Remove", role: .destructive) {
                buttonName = ""
                issuer = ""
                clientID = ""
                clientSecret = ""
                accounts = []
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The sign-in button and all connected accounts are removed. Your password keeps working.")
        }
    }
}
