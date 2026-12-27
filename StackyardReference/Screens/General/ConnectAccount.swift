import AuthenticationServices
import SwiftUI

/// Asks for the current password, then signs in to the login service in the
/// system sign-in sheet and adds the account.
struct ConnectAccount: ViewModifier {
    @Binding var isPresented: Bool
    let onConnected: (ServerClient.LoginService) -> Void

    @Environment(ConfigStore.self) private var store
    @Environment(\.webAuthenticationSession) private var webAuthentication
    @State private var password = ""
    @State private var problem: String?
    @State private var connected = 0

    func body(content: Content) -> some View {
        content
            .alert("Current Password", isPresented: $isPresented) {
                SecureField("Password", text: $password)
                    .textContentType(.password)
                Button("Continue") { Task { await connect() } }
                Button("Cancel", role: .cancel) { password = "" }
            } message: {
                Text("Connecting an account needs your current password.")
            }
            .alert("Account Not Connected", isPresented: Binding { problem != nil } set: { if !$0 { problem = nil } }) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(problem ?? "")
            }
            .sensoryFeedback(.success, trigger: connected)
    }

    private func connect() async {
        guard let client = store.client else { return }
        let typed = password
        password = ""
        let start: URL
        do throws(ServerError) {
            start = try await client.connectLoginAccount(currentPassword: typed)
        } catch {
            problem = error.message
            return
        }
        let reply: URL
        do {
            reply = try await webAuthentication.authenticate(
                using: start,
                callback: .customScheme("stackyard"),
                preferredBrowserSession: .shared,
                additionalHeaderFields: [:]
            )
        } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
            return
        } catch {
            problem = error.localizedDescription
            return
        }
        let result = URLComponents(url: reply, resolvingAgainstBaseURL: false)?
            .queryItems?.first { $0.name == "result" }?.value ?? "failed"
        if result == "cancelled" { return }
        guard result == "connected" else {
            problem = Self.message(for: result)
            return
        }
        do throws(ServerError) {
            onConnected(try await client.loginService())
            connected += 1
        } catch {
            problem = error.message
        }
    }

    private static func message(for result: String) -> String {
        switch result {
        case "expired": String(localized: "The sign-in took too long or was already used. Try again.")
        case "too-many": String(localized: "Too many accounts are connected. Remove one first.")
        case "busy": String(localized: "Too many tries. Wait a minute, then try again.")
        case "certificate": String(localized: "Stackyard does not trust the login service's certificate.")
        case "unreachable": String(localized: "Stackyard could not reach the login service.")
        case "client": String(localized: "The login service refused the client ID or client secret.")
        case "clock": String(localized: "The server's clock and the login service's clock do not match.")
        case "signing-key", "algorithm": String(localized: "The login service signs its replies in a way Stackyard does not accept.")
        case "disk-full", "not-writable", "file-mounted": String(localized: "Stackyard could not save its settings.")
        default: String(localized: "The login service did not connect the account.")
        }
    }
}

extension View {
    func connectAccount(isPresented: Binding<Bool>, onConnected: @escaping (ServerClient.LoginService) -> Void) -> some View {
        modifier(ConnectAccount(isPresented: isPresented, onConnected: onConnected))
    }
}
