import AuthenticationServices
import CryptoKit
import Foundation
import UIKit

/// Sign in with Apple and Google on iPhone. Both end the same way: an ID token (with a nonce) goes to
/// subclip.app's POST /api/auth/sign-in/social, which checks it and signs in to the same Subclip account as the
/// web and the email code (see ai-editor-ios/docs/SOCIAL_SIGN_IN_SETUP.md in the Subclip repo).
///
/// Google runs its standard OAuth (PKCE, iOS client, no secret) in an ASWebAuthenticationSession, so no Google SDK.
@MainActor
enum SocialSignIn {
    struct Token { let provider: String; let idToken: String; let nonce: String; let name: String?; var appleCode: String? = nil }
    struct Cancelled: Error {}
    struct Failed: LocalizedError { let message: String; var errorDescription: String? { message } }

    /// This app's Google iOS client (Google Cloud Console → Credentials → iOS client for app.subclip.Viral-Captions).
    static let googleClientID = "142617835249-9cvqp0gqqjf1gquqdkb470veuju8douk.apps.googleusercontent.com"
    private static var googleScheme: String { "com.googleusercontent.apps." + googleClientID.replacingOccurrences(of: ".apps.googleusercontent.com", with: "") }

    static func randomString(_ length: Int = 32) -> String {
        var bytes = [UInt8](repeating: 0, count: length)
        _ = SecRandomCopyBytes(kSecRandomDefault, length, &bytes)
        return Data(bytes).base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
    static func sha256Hex(_ s: String) -> String { SHA256.hash(data: Data(s.utf8)).map { String(format: "%02x", $0) }.joined() }
    private static func sha256B64URL(_ s: String) -> String {
        Data(SHA256.hash(data: Data(s.utf8))).base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }

    // MARK: Apple

    static func apple() async throws -> Token {
        let nonce = randomString()
        let request = ASAuthorizationAppleIDProvider().createRequest()
        request.requestedScopes = [.fullName, .email]
        request.nonce = sha256Hex(nonce)   // Apple puts this hash in the token; the server accepts the raw nonce or its hash.
        let delegate = AppleDelegate()
        let controller = ASAuthorizationController(authorizationRequests: [request])
        controller.delegate = delegate
        controller.presentationContextProvider = delegate
        let credential: ASAuthorizationAppleIDCredential = try await withCheckedThrowingContinuation { c in
            delegate.continuation = c
            controller.performRequests()
        }
        guard let data = credential.identityToken, let token = String(data: data, encoding: .utf8) else { throw Failed(message: "Apple didn't return a sign-in token. Try again.") }
        // Apple only sends the name the first time someone signs in to the app.
        let name = [credential.fullName?.givenName, credential.fullName?.familyName].compactMap { $0 }.joined(separator: " ")
        _ = delegate   // keep alive until here
        let code = credential.authorizationCode.flatMap { String(data: $0, encoding: .utf8) }
        return Token(provider: "apple", idToken: token, nonce: nonce, name: name.isEmpty ? nil : name, appleCode: code)
    }

    private final class AppleDelegate: NSObject, ASAuthorizationControllerDelegate, ASAuthorizationControllerPresentationContextProviding {
        var continuation: CheckedContinuation<ASAuthorizationAppleIDCredential, Error>?
        func authorizationController(controller: ASAuthorizationController, didCompleteWithAuthorization authorization: ASAuthorization) {
            if let c = authorization.credential as? ASAuthorizationAppleIDCredential { continuation?.resume(returning: c) }
            else { continuation?.resume(throwing: Failed(message: "Apple sign-in didn't finish.")) }
            continuation = nil
        }
        func authorizationController(controller: ASAuthorizationController, didCompleteWithError error: Error) {
            let cancelled = (error as? ASAuthorizationError)?.code == .canceled
            continuation?.resume(throwing: cancelled ? Cancelled() : error)
            continuation = nil
        }
        func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor { SocialSignIn.window() }
    }

    // MARK: Google

    static func google() async throws -> Token {
        let verifier = randomString(48), state = randomString(16), nonce = randomString()
        let redirect = "\(googleScheme):/oauthredirect"
        var auth = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")!
        auth.queryItems = [
            .init(name: "client_id", value: googleClientID), .init(name: "redirect_uri", value: redirect),
            .init(name: "response_type", value: "code"), .init(name: "scope", value: "openid email profile"),
            .init(name: "code_challenge", value: sha256B64URL(verifier)), .init(name: "code_challenge_method", value: "S256"),
            .init(name: "state", value: state), .init(name: "nonce", value: nonce), .init(name: "prompt", value: "select_account"),
        ]
        let provider = WebContext()
        let callback: URL = try await withCheckedThrowingContinuation { c in
            let session = ASWebAuthenticationSession(url: auth.url!, callbackURLScheme: googleScheme) { url, error in
                if let url { c.resume(returning: url) }
                else if (error as? ASWebAuthenticationSessionError)?.code == .canceledLogin { c.resume(throwing: Cancelled()) }
                else { c.resume(throwing: error ?? Failed(message: "Google sign-in didn't finish.")) }
            }
            session.presentationContextProvider = provider
            session.start()
        }
        let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
        guard items.first(where: { $0.name == "state" })?.value == state else { throw Failed(message: "Google sign-in was interrupted. Try again.") }
        if items.contains(where: { $0.name == "error" }) { throw Cancelled() }
        guard let code = items.first(where: { $0.name == "code" })?.value else { throw Failed(message: "Google didn't return a sign-in code.") }
        // Exchange the code (PKCE; iOS clients have no secret).
        var req = URLRequest(url: URL(string: "https://oauth2.googleapis.com/token")!)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "content-type")
        var form = URLComponents()
        form.queryItems = [.init(name: "code", value: code), .init(name: "client_id", value: googleClientID), .init(name: "redirect_uri", value: redirect),
                           .init(name: "grant_type", value: "authorization_code"), .init(name: "code_verifier", value: verifier)]
        req.httpBody = Data((form.percentEncodedQuery ?? "").utf8)
        let (data, _) = try await URLSession.shared.data(for: req)
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        guard let idToken = json["id_token"] as? String else { throw Failed(message: (json["error_description"] as? String) ?? "Google sign-in failed. Try again.") }
        _ = provider
        return Token(provider: "google", idToken: idToken, nonce: nonce, name: nil)
    }

    private final class WebContext: NSObject, ASWebAuthenticationPresentationContextProviding {
        func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor { SocialSignIn.window() }
    }

    static func window() -> UIWindow {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.flatMap(\.windows).first(where: \.isKeyWindow) ?? scenes.first?.windows.first ?? UIWindow()
    }
}
