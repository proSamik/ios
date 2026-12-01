import BetterAuth
import BetterAuthEmailOTP
import Combine
import Foundation

@MainActor
final class BetterAuthStore: ObservableObject {
    private static let pendingIOSWelcomeEmailKey = "pendingIOSWelcomeCreditsEmail"
    enum Mode: String, CaseIterable, Identifiable {
        case signIn = "Sign In"
        case signUp = "Create Account"

        var id: String { rawValue }
    }

    let client: BetterAuthClient

    @Published var mode: Mode = .signIn
    @Published var name = ""
    @Published var email = ""
    @Published var password = ""
    @Published var verificationCode = ""
    @Published private(set) var isLoading = false
    @Published private(set) var hasRestoredSession = false
    @Published private(set) var needsVerification = false
    @Published var message: String?

    private var clientObservation: AnyCancellable?

    init() {
        client = BetterAuthClient(
            baseURL: URL(string: "https://www.subclip.app")!,
            scheme: "subclip://",
            plugins: [EmailOTPPlugin()]
        )
        clientObservation = client.objectWillChange.sink { [weak self] _ in
            self?.objectWillChange.send()
        }
    }

    var session: Session? { client.session.data }
    var isAuthenticated: Bool { session != nil }

    func restoreSession() async {
        guard !hasRestoredSession, !isLoading else { return }
        isLoading = true
        defer {
            isLoading = false
            hasRestoredSession = true
        }
        // CookieStorage loads the persisted BetterAuth cookie from Keychain
        // during client initialization. Do not race/cancel the first session
        // request after two seconds: that caused valid restored cookies to be
        // followed by `Session updated: nil` on slower rebuild launches.
        guard client.getCookie() != nil else { return }
        for attempt in 0..<3 {
            await client.session.refreshSession()
            if client.session.data != nil { break }
            if attempt < 2 {
                try? await Task.sleep(for: .milliseconds(650))
            }
        }
    }

    func submit() async {
        let normalizedEmail = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalizedEmail.isEmpty, !password.isEmpty else {
            message = "Enter your email and password."
            return
        }

        isLoading = true
        message = nil
        defer { isLoading = false }

        do {
            switch mode {
            case .signIn:
                _ = try await client.signIn.email(
                    with: .init(email: normalizedEmail, password: password, rememberMe: true)
                )
                await waitForSessionRefresh(expectAuthenticatedSession: true)
                needsVerification = false
            case .signUp:
                let normalizedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !normalizedName.isEmpty else {
                    message = "Enter your name."
                    return
                }
                let response = try await client.signUp.email(
                    with: .init(
                        email: normalizedEmail,
                        password: password,
                        name: normalizedName,
                        rememberMe: true
                    )
                )
                UserDefaults.standard.set(
                    normalizedEmail,
                    forKey: Self.pendingIOSWelcomeEmailKey
                )
                needsVerification = response.data.token == nil || !response.data.user.emailVerified
                if needsVerification {
                    message = "We sent a 6-digit verification code to \(normalizedEmail)."
                } else {
                    await waitForSessionRefresh(expectAuthenticatedSession: true)
                }
            }
        } catch {
            if let apiError = error as? BetterAuthApiError,
               apiError.code == "ALREADY_REGISTERED" ||
               apiError.code == "USER_ALREADY_EXISTS" ||
               apiError.localizedDescription.localizedCaseInsensitiveContains("already registered") ||
               apiError.localizedDescription.localizedCaseInsensitiveContains("already exists") {
                needsVerification = false
                verificationCode = ""
                UserDefaults.standard.removeObject(forKey: Self.pendingIOSWelcomeEmailKey)
                message = "Already registered"
                return
            }
            if let apiError = error as? BetterAuthApiError,
               apiError.code == "EMAIL_NOT_VERIFIED" {
                needsVerification = true
                try? await sendVerificationCode(to: normalizedEmail)
                message = "Verify your email with the 6-digit code we sent."
                return
            }
            message = error.localizedDescription
        }
    }

    var shouldClaimIOSWelcomeCredits: Bool {
        guard let sessionEmail = session?.user.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              let pendingEmail = UserDefaults.standard.string(forKey: Self.pendingIOSWelcomeEmailKey)
        else { return false }
        return sessionEmail == pendingEmail
    }

    func markIOSWelcomeCreditsClaimed() {
        UserDefaults.standard.removeObject(forKey: Self.pendingIOSWelcomeEmailKey)
    }

    func verifyEmail() async {
        let normalizedEmail = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        // Better Auth's email-OTP API explicitly expects a JSON string. Keep it
        // as a string so codes such as "012345" do not lose their leading zero,
        // while stripping spaces/dashes introduced by OTP autofill or pasting.
        let code = verificationCode.unicodeScalars
            .filter { CharacterSet.decimalDigits.contains($0) && $0.isASCII }
            .map(String.init)
            .joined()
        guard code.count == 6 else {
            message = "Enter the 6-digit verification code."
            return
        }

        verificationCode = code

        isLoading = true
        message = nil
        defer { isLoading = false }
        do {
            let response = try await client.emailOtp.verifyEmail(
                with: .init(email: normalizedEmail, otp: code)
            )

            if !response.data.status {
                message = "Invalid verification code. Please try again."
                return
            }

            verificationCode = ""
            needsVerification = false
            await waitForSessionRefresh(expectAuthenticatedSession: true, maxIterations: 8)

            if !isAuthenticated {
                mode = .signIn
                password = ""
                message = "Email verified. Sign in to continue."
            } else {
                message = nil
            }
        } catch {
            message = error.localizedDescription
        }
    }

    func resendVerificationCode() async {
        let normalizedEmail = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalizedEmail.isEmpty else { return }
        isLoading = true
        message = nil
        defer { isLoading = false }
        do {
            try await sendVerificationCode(to: normalizedEmail)
            message = "A new verification code was sent."
        } catch {
            message = error.localizedDescription
        }
    }

    @discardableResult
    func requestPasswordReset(for resetEmail: String) async -> Bool {
        let normalizedEmail = resetEmail.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard normalizedEmail.contains("@") else {
            message = "Enter a valid email address."
            return false
        }

        isLoading = true
        message = nil
        defer { isLoading = false }
        do {
            _ = try await client.requestPasswordReset(
                with: .init(
                    email: normalizedEmail,
                    redirectTo: "https://www.subclip.app/reset-password"
                )
            )
            message = "If that account exists, a reset link has been sent."
            return true
        } catch {
            message = error.localizedDescription
            return false
        }
    }

    /// Emails a 6-digit code that confirms account deletion (POST /api/v1/account/delete-code).
    func sendDeleteCode() async -> Bool {
        guard let cookie = client.getCookie() else { message = "Your session expired. Sign in again before deleting your account."; return false }
        isLoading = true; message = nil
        defer { isLoading = false }
        var request = URLRequest(url: URL(string: "https://www.subclip.app/api/v1/account/delete-code")!)
        request.httpMethod = "POST"
        request.setValue("subclip://", forHTTPHeaderField: "Origin")
        request.setValue("ios-app", forHTTPHeaderField: "X-Subclip-Client")
        request.setValue("\(cookie.name)=\(cookie.value)", forHTTPHeaderField: "Cookie")
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            if (response as? HTTPURLResponse)?.statusCode == 200 { return true }
            message = (try? JSONDecoder().decode(DeleteAccountErrorResponse.self, from: data))?.message ?? "The code could not be sent. Please try again."
        } catch { message = error.localizedDescription }
        return false
    }

    /// Deletes the account with the emailed code. The server then sends the "account deleted" email.
    func deleteAccount(code: String) async -> Bool {
        let digits = code.filter(\.isNumber)
        guard digits.count == 6 else { message = "Enter the 6-digit code."; return false }
        return await performDelete(body: ["code": digits])
    }

    @discardableResult
    func deleteAccount(confirmationEmail: String) async -> Bool {
        guard let accountEmail = session?.user.email else { message = "Sign in again before deleting your account."; return false }
        let normalized = confirmationEmail.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard normalized == accountEmail.lowercased() else { message = "The email address does not match this account."; return false }
        return await performDelete(body: ["confirmationEmail": normalized])
    }

    private func performDelete(body: [String: String]) async -> Bool {
        guard session != nil else { message = "Sign in again before deleting your account."; return false }
        guard let cookie = client.getCookie() else { message = "Your session expired. Sign in again before deleting your account."; return false }
        isLoading = true
        message = nil
        defer { isLoading = false }
        do {
            var request = URLRequest(url: URL(string: "https://www.subclip.app/api/v1/account")!)
            request.httpMethod = "DELETE"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            request.setValue("subclip://", forHTTPHeaderField: "Origin")
            request.setValue("ios-app", forHTTPHeaderField: "X-Subclip-Client")
            request.setValue("\(cookie.name)=\(cookie.value)", forHTTPHeaderField: "Cookie")
            request.httpBody = try JSONEncoder().encode(body)
            request.timeoutInterval = 90

            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw DeleteAccountFailure(message: "The server did not return a valid response.")
            }
            guard (200..<300).contains(http.statusCode) else {
                let serverError = try? JSONDecoder().decode(DeleteAccountErrorResponse.self, from: data)
                throw DeleteAccountFailure(message: serverError?.message ?? "Your account could not be deleted. Please try again.")
            }
            // The remote account no longer exists, so sign-out is best-effort and must not change deletion success.
            _ = try? await client.signOut()
            await waitForSessionRefresh(expectAuthenticatedSession: false, maxIterations: 8)
            password = ""
            verificationCode = ""
            needsVerification = false
            message = nil
            return true
        } catch {
            message = error.localizedDescription
            return false
        }
    }

    func signOut() async {
        isLoading = true
        message = nil
        defer { isLoading = false }
        do {
            _ = try await client.signOut()
            await waitForSessionRefresh(expectAuthenticatedSession: false)
            password = ""
            verificationCode = ""
            needsVerification = false
        } catch {
            message = error.localizedDescription
        }
    }

    // MARK: passwordless sign-in (6-digit email code; the same email carries a magic link)

    @Published private(set) var codeSentTo: String?

    /// Sends a sign-in code. Returns true when the email was sent.
    func sendSignInCode() async -> Bool {
        let normalized = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard normalized.contains("@"), normalized.contains(".") else { message = "Enter your email address."; return false }
        isLoading = true; message = nil
        defer { isLoading = false }
        do {
            _ = try await client.emailOtp.sendVerificationOtp(with: .init(email: normalized, type: .signIn))
            email = normalized
            codeSentTo = normalized
            return true
        } catch {
            message = error.localizedDescription
            return false
        }
    }

    /// Verifies the code and signs in (creates the account on first sign-in). Returns true when signed in.
    func signInWithCode() async -> Bool {
        let code = verificationCode.unicodeScalars.filter { CharacterSet.decimalDigits.contains($0) && $0.isASCII }.map(String.init).joined()
        guard code.count == 6, let email = codeSentTo else { message = "Enter the 6-digit code."; return false }
        isLoading = true; message = nil
        defer { isLoading = false }
        do {
            _ = try await client.signIn.emailOtp(with: .init(email: email, otp: code))
            await client.session.refreshSession()
            await waitForSessionRefresh(expectAuthenticatedSession: true, maxIterations: 10)
            if isAuthenticated { verificationCode = ""; codeSentTo = nil; return true }
            message = "That code didn't work. Try again or send a new one."
            return false
        } catch {
            message = error.localizedDescription
            return false
        }
    }

    /// Sign in with Apple or Google: the provider's ID token goes to subclip.app (same account as the web and email code).
    /// Returns true when signed in; false when cancelled or failed (`message` says why).
    func signInSocial(_ provider: String) async -> Bool {
        message = nil
        let token: SocialSignIn.Token
        do { token = provider == "apple" ? try await SocialSignIn.apple() : try await SocialSignIn.google() }
        catch is SocialSignIn.Cancelled { return false }
        catch { message = error.localizedDescription; return false }
        isLoading = true
        defer { isLoading = false }
        do {
            _ = try await client.signIn.social(with: .init(provider: token.provider, idToken: .init(token: token.idToken, nonce: token.nonce)))
            await client.session.refreshSession()
            await waitForSessionRefresh(expectAuthenticatedSession: true, maxIterations: 10)
            guard isAuthenticated else { message = "Sign-in didn't finish. Try again."; return false }
            if let code = token.appleCode { await storeAppleCode(code) }
            return true
        } catch {
            message = error.localizedDescription
            return false
        }
    }

    /// Lets the server revoke Sign in with Apple when the account is deleted (App Review 5.1.1(v)). Best-effort.
    private func storeAppleCode(_ code: String) async {
        var req = URLRequest(url: URL(string: "https://www.subclip.app/api/v1/mobile/apple-token")!)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "content-type")
        if let c = client.getCookie() { req.setValue("\(c.name)=\(c.value)", forHTTPHeaderField: "cookie") }
        req.httpBody = try? JSONSerialization.data(withJSONObject: ["code": code, "bundleId": Bundle.main.bundleIdentifier ?? ""])
        _ = try? await URLSession.shared.data(for: req)
    }

    func resetCodeFlow() { codeSentTo = nil; verificationCode = ""; message = nil }

    private func sendVerificationCode(to email: String) async throws {
        _ = try await client.emailOtp.sendVerificationOtp(
            with: .init(email: email, type: .emailVerification)
        )
    }

    private func waitForSessionRefresh(
        expectAuthenticatedSession: Bool,
        maxIterations: Int = 6
    ) async {
        for _ in 0..<maxIterations {
            let hasSession = client.session.data != nil
            if expectAuthenticatedSession ? hasSession : !hasSession {
                break
            }
            try? await Task.sleep(for: .milliseconds(120))
        }
    }
}

private struct DeleteAccountErrorResponse: Decodable {
    let message: String
}

private struct DeleteAccountFailure: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}
