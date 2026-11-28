import AuthenticationServices
import CryptoKit
import GoogleSignIn
import SwiftUI

/// Native Google and Apple sign-in. Both hand an ID token to Supabase (`signInWithIdToken`), like the web GIS flow.
enum AuthNonce {
    static func random(length: Int = 32) -> String {
        let charset = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVXYZabcdefghijklmnopqrstuvwxyz-._")
        var generator = SystemRandomNumberGenerator()
        return String((0..<length).map { _ in charset.randomElement(using: &generator)! })
    }

    static func sha256(_ input: String) -> String {
        SHA256.hash(data: Data(input.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

@MainActor
enum GoogleAuth {
    static var isConfigured: Bool {
        let id = Bundle.main.object(forInfoDictionaryKey: "GIDClientID") as? String ?? ""
        return id.hasSuffix(".apps.googleusercontent.com")
    }

    struct Tokens { let idToken: String; let accessToken: String; let nonce: String }

    static func signIn() async throws -> Tokens {
        guard isConfigured else { throw BackendError.message("Google sign-in isn't configured. Add KS_GOOGLE_IOS_CLIENT_ID to Secrets.xcconfig.") }
        guard let root = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.keyWindow?.rootViewController }).first else {
            throw BackendError.message("Couldn't open Google sign-in.")
        }
        let nonce = AuthNonce.random()
        let result = try await GIDSignIn.sharedInstance.signIn(withPresenting: root.topMost, hint: nil, additionalScopes: nil,
                                                               nonce: AuthNonce.sha256(nonce))
        guard let idToken = result.user.idToken?.tokenString else { throw BackendError.message("Google didn't return an ID token.") }
        return Tokens(idToken: idToken, accessToken: result.user.accessToken.tokenString, nonce: nonce)
    }

    static func handle(_ url: URL) -> Bool { GIDSignIn.sharedInstance.handle(url) }
}

private extension UIViewController {
    var topMost: UIViewController { presentedViewController?.topMost ?? self }
}

/// Sign in with Apple plus Google, shown wherever the web app showed "Host Login".
struct SignInButtons: View {
    @Environment(AppModel.self) private var model
    @State private var appleNonce = ""
    @State private var error = ""

    var body: some View {
        VStack(spacing: 12) {
            if model.isUITesting {
                Button { Task { await model.signIn(provider: .apple, idToken: "ui-test", accessToken: nil, nonce: nil) } } label: {
                    Label("Sign in with Apple", systemImage: "apple.logo")
                }
                .buttonStyle(NeonButtonStyle(color: Theme.paper))
                .accessibilityIdentifier("signInApple")
            } else {
                SignInWithAppleButton(.signIn) { request in
                    appleNonce = AuthNonce.random()
                    request.requestedScopes = [.fullName, .email]
                    request.nonce = AuthNonce.sha256(appleNonce)
                } onCompletion: { result in
                    switch result {
                    case .success(let auth):
                        guard let credential = auth.credential as? ASAuthorizationAppleIDCredential,
                              let token = credential.identityToken.flatMap({ String(data: $0, encoding: .utf8) }) else {
                            error = "Apple didn't return an ID token."; return
                        }
                        let name = credential.fullName.map { PersonNameComponentsFormatter().string(from: $0) }
                        Task { await model.signIn(provider: .apple, idToken: token, accessToken: nil, nonce: appleNonce, fullName: name) }
                    case .failure(let failure):
                        if (failure as? ASAuthorizationError)?.code != .canceled { error = failure.localizedDescription }
                    }
                }
                .signInWithAppleButtonStyle(.white)
                .frame(height: 52)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .accessibilityIdentifier("signInApple")
            }

            Button {
                Task {
                    if model.isUITesting {
                        await model.signIn(provider: .google, idToken: "ui-test", accessToken: nil, nonce: nil)
                        return
                    }
                    do {
                        let tokens = try await GoogleAuth.signIn()
                        await model.signIn(provider: .google, idToken: tokens.idToken, accessToken: tokens.accessToken, nonce: tokens.nonce)
                    } catch let failure as GIDSignInError where failure.code == .canceled {
                    } catch let failure {
                        error = failure.localizedDescription
                    }
                }
            } label: { Label("Continue with Google", systemImage: "g.circle.fill") }
                .buttonStyle(NeonButtonStyle(color: Theme.cyan, filled: false))
                .accessibilityIdentifier("signInGoogle")

            ErrorText(text: error.isEmpty ? model.authError : error)
        }
    }
}
