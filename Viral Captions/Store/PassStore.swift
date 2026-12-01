import Foundation
import RevenueCat
import UIKit

/// Viral Captions passes: the same RevenueCat app, products, entitlement and offering as Viral Captions 1.x (nothing about
/// pricing or the catalogue changes here). Purchases are made on the signed-in Subclip account (RevenueCat app user id =
/// Better Auth user id); subclip.app's RevenueCat webhook adds the pass credits to the account, so the server's
/// /api/v1/billing/access is the source of truth for "has a pass" and the credit balance (the AI Editor's PurchaseStore
/// works the same way).
@MainActor
final class PassStore: ObservableObject {
    /// RevenueCat's public Apple SDK key for Viral Captions (safe to ship; secret keys stay server-side).
    private static let applePublicSDKKey = "appl_dDGhBfEHRRYGBUhOrBzpudOMIdJ"
    /// Entitlement and lifetime product ids from Viral Captions 1.x.
    static let entitlementID = "premium"
    static let lifetimeProducts: Set<String> = ["app.subclip.viralcaptions.lifetimepass", "subclip_lifetime_pass"]

    struct Access: Equatable {
        var hasAccess: Bool
        var credits: Double?
        var expiresAt: Date?
        var isLifetime: Bool
    }

    @Published private(set) var packages: [Package] = []
    @Published private(set) var access: Access?
    @Published private(set) var loading = false
    @Published var lastError: String?
    private var configuredUser: String?

    /// Call after sign-in / sign-out. Purchases are always made on the signed-in account.
    func configure(userID: String?, email: String?, name: String?) async {
        guard let userID, !userID.isEmpty else {
            if Purchases.isConfigured, configuredUser != nil { _ = try? await Purchases.shared.logOut() }
            configuredUser = nil; access = nil; packages = []
            return
        }
        if !Purchases.isConfigured {
            #if DEBUG
            Purchases.logLevel = .debug
            #endif
            Purchases.configure(withAPIKey: Self.applePublicSDKKey, appUserID: userID)
        } else if configuredUser != userID {
            _ = try? await Purchases.shared.logIn(userID)
        }
        configuredUser = userID
        // The same subscriber attributes as Viral Captions 1.x.
        if let email, !email.isEmpty { Purchases.shared.attribution.setEmail(email) }
        if let name, !name.isEmpty { Purchases.shared.attribution.setDisplayName(name) }
        let info = Bundle.main.infoDictionary ?? [:]
        Purchases.shared.attribution.setAttributes([
            "better_auth_user_id": userID, "platform": "ios", "account_source": "subclip_ios",
            "app_version": info["CFBundleShortVersionString"] as? String ?? "unknown",
            "app_build": info["CFBundleVersion"] as? String ?? "unknown", "locale": Locale.current.identifier,
        ])
        await refreshAccess()
        await loadOfferings()
    }

    func loadOfferings() async {
        guard Purchases.isConfigured else { lastError = "Sign in to see the passes."; return }
        do {
            let offerings = try await Purchases.shared.offerings()
            packages = (offerings.current?.availablePackages ?? []).sorted { PassInfo.detail(for: $0).rank < PassInfo.detail(for: $1).rank }
            lastError = packages.isEmpty ? "Passes are temporarily unavailable. Please try again shortly." : nil
        } catch {
            lastError = error.localizedDescription
        }
    }

    /// Returns true when the purchase went through (the server may take a few seconds to see it).
    func purchase(_ package: Package) async -> Bool {
        loading = true; lastError = nil
        defer { loading = false }
        do {
            let result = try await Purchases.shared.purchase(package: package)
            if result.userCancelled { return false }
            Telemetry.capture("pass_purchased", ["product": package.storeProduct.productIdentifier])
            await waitForServerAccess()
            // RevenueCat confirmed it: treat the pass as active even if the webhook is still on its way.
            if access?.hasAccess != true { access = Access(hasAccess: true, credits: access?.credits, expiresAt: nil, isLifetime: false) }
            return true
        } catch let e as ErrorCode where e == .purchaseCancelledError {
            return false
        } catch {
            lastError = error.localizedDescription
            return false
        }
    }

    /// Restores earlier purchases on this Apple ID to the signed-in account. Returns a message for the user.
    func restore() async -> String {
        guard Purchases.isConfigured else { return "Sign in first, then restore." }
        loading = true; defer { loading = false }
        do {
            let info = try await Purchases.shared.restorePurchases()
            await refreshAccess()
            if access?.hasAccess == true { return "Your pass is active." }
            if let product = info.entitlements[Self.entitlementID]?.productIdentifier, Self.lifetimeProducts.contains(product) {
                access = Access(hasAccess: true, credits: access?.credits, expiresAt: nil, isLifetime: true)
                return "Your Lifetime Pass is restored."
            }
            return "No restorable Subclip pass was found for this Apple ID."
        } catch {
            return error.localizedDescription
        }
    }

    /// The webhook from RevenueCat to subclip.app lands a moment after the purchase: re-check a few times.
    private func waitForServerAccess() async {
        let before = access?.credits ?? 0
        for _ in 0..<8 {
            await refreshAccess()
            if access?.hasAccess == true, (access?.credits ?? 0) > before { return }
            try? await Task.sleep(for: .seconds(1.5))
        }
    }

    /// GET /api/v1/billing/access: any paid access the server knows (RevenueCat, Polar, AppSumo, testers) counts.
    func refreshAccess() async {
        guard let cookie = SubclipAPI.cookie() else { access = nil; return }
        var req = URLRequest(url: URL(string: "https://www.subclip.app/api/v1/billing/access")!)
        req.setValue(cookie, forHTTPHeaderField: "Cookie")
        req.setValue("subclip://", forHTTPHeaderField: "Origin")
        req.setValue("ios-app", forHTTPHeaderField: "X-Subclip-Client")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.timeoutInterval = 20
        guard let (data, resp) = try? await URLSession.shared.data(for: req), (resp as? HTTPURLResponse)?.statusCode == 200,
              let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        func num(_ k: String) -> Double? { (o[k] as? NSNumber)?.doubleValue }
        let has = (o["hasAccess"] as? Bool ?? false) || (o["hasPolarAccess"] as? Bool ?? false) || (o["hasRevenueCatAccess"] as? Bool ?? false)
        let expiry = (o["expiresAt"] as? String).flatMap { ISO8601DateFormatter.withFraction.date(from: $0) ?? ISO8601DateFormatter().date(from: $0) }
        access = Access(hasAccess: has, credits: num("creditsBalance") ?? num("credits"), expiresAt: expiry, isLifetime: o["isLifetime"] as? Bool ?? false)
    }

    /// Provisions the mobile account and claims the one-time welcome credits (the server grants them once per account),
    /// like Viral Captions 1.x and the AI Editor.
    static func bootstrapAccount(method: String) async {
        guard let cookie = SubclipAPI.cookie() else { return }
        var req = URLRequest(url: URL(string: "https://www.subclip.app/api/v1/mobile/bootstrap")!)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(cookie, forHTTPHeaderField: "Cookie")
        req.setValue("subclip://", forHTTPHeaderField: "Origin")
        req.setValue("ios-app", forHTTPHeaderField: "X-Subclip-Client")
        req.httpBody = try? JSONSerialization.data(withJSONObject: ["grantWelcomeCredits": true, "signup": DeviceInfo.signup(method: method)])
        _ = try? await URLSession.shared.data(for: req)
    }
}

/// The session cookie for subclip.app calls (set by AppState from Better Auth).
@MainActor
enum SubclipAPI {
    static var cookie: () -> String? = { nil }
}

extension ISO8601DateFormatter {
    nonisolated(unsafe) static let withFraction: ISO8601DateFormatter = { let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f }()
}

/// Names and order of the Viral Captions passes (from the package / product id). The details line shows the App Store
/// product description when there is one, so credit amounts always match what is sold.
enum PassInfo {
    struct Detail { let name: String; let detail: String; let badge: String?; let rank: Int }
    static func detail(_ identifier: String) -> Detail {
        let id = identifier.lowercased()
        if id.contains("lifetime") { return Detail(name: "Lifetime Pass", detail: "Pay once, access never expires", badge: "Best value", rank: 1) }
        if let r = id.range(of: #"(\d+)_?day"#, options: .regularExpression) {
            let days = Int(id[r].filter(\.isNumber)) ?? 30
            return Detail(name: "\(days)-Day Pass", detail: "Access for \(days) days", badge: days == 7 ? "Flexible" : nil, rank: 1 + days)
        }
        if id.contains("day") { return Detail(name: "Day Pass", detail: "Access for 24 hours", badge: "Quick start", rank: 0) }
        return Detail(name: "Pass", detail: "One-time purchase", badge: nil, rank: 99)
    }

    static func detail(for package: Package) -> Detail {
        let d = detail(package.identifier + " " + package.storeProduct.productIdentifier)
        let desc = package.storeProduct.localizedDescription.trimmingCharacters(in: .whitespacesAndNewlines)
        return desc.isEmpty ? d : Detail(name: d.name, detail: desc, badge: d.badge, rank: d.rank)
    }
}

/// Device and app facts sent with the first sign-in (stored as the account's signup source).
@MainActor
enum DeviceInfo {
    static var model: String {
        var u = utsname(); uname(&u)
        let id = withUnsafeBytes(of: &u.machine) { String(decoding: $0.prefix(while: { $0 != 0 }), as: UTF8.self) }
        return id.isEmpty ? UIDevice.current.model : id
    }

    static func signup(method: String) -> [String: Any] {
        let info = Bundle.main.infoDictionary ?? [:]
        return ["method": method, "app": "ios-viral-captions", "platform": "ios",
                "deviceModel": model, "deviceName": UIDevice.current.model, "osVersion": UIDevice.current.systemVersion,
                "appVersion": info["CFBundleShortVersionString"] as? String ?? "", "appBuild": info["CFBundleVersion"] as? String ?? "",
                "locale": Locale.current.identifier, "timeZone": TimeZone.current.identifier,
                "platforms": (UserDefaults.standard.stringArray(forKey: "vc.platforms") ?? []).sorted()]
    }
}
