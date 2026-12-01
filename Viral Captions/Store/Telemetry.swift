import Foundation
import PostHog
import UIKit

/// Product analytics (copied from the AI Editor: PostHog, same project as the other Subclip apps, EU cloud).
/// Privacy: no prompt text, script text, file names or media ever leave the phone; only counts, durations and choices.
/// Users can turn it off in Settings. Development builds are tagged `dev_build` so they can be filtered out.
@MainActor
enum Telemetry {
    private static var started = false
    private static let optOutKey = "telemetryOptOut"

    static var optedOut: Bool {
        get { UserDefaults.standard.bool(forKey: optOutKey) }
        set {
            UserDefaults.standard.set(newValue, forKey: optOutKey)
            if newValue { PostHogSDK.shared.optOut() } else { PostHogSDK.shared.optIn() }
        }
    }

    static func start() {
        guard !started,
              let token = Bundle.main.object(forInfoDictionaryKey: "SubclipPostHogProjectToken") as? String, token.hasPrefix("phc_"),
              let host = Bundle.main.object(forInfoDictionaryKey: "SubclipPostHogHost") as? String else { return }
        started = true
        let config = PostHogConfig(apiKey: token, host: host)
        config.captureApplicationLifecycleEvents = true
        config.captureScreenViews = false
        config.sessionReplay = false
        config.personProfiles = .identifiedOnly
        config.flushAt = 10
        PostHogSDK.shared.setup(config)
        if optedOut { PostHogSDK.shared.optOut() }
        let info = Bundle.main.infoDictionary ?? [:]
        PostHogSDK.shared.register([
            "app": "viral-captions-ios",
            "app_version": info["CFBundleShortVersionString"] as? String ?? "",
            "app_build": info["CFBundleVersion"] as? String ?? "",
            "dev_build": isDevBuild,
            "device_model": DeviceInfo.model,
            "device_type": UIDevice.current.model,
            "os_version": UIDevice.current.systemVersion,
        ])
        capture("app_opened")
    }

    static var isDevBuild: Bool {
        #if DEBUG
        true
        #else
        false
        #endif
    }

    static func capture(_ event: String, _ properties: [String: Any] = [:]) {
        guard started else { return }
        PostHogSDK.shared.capture(event, properties: properties)
    }

    /// Called after sign-in (matches the desktop app, which identifies by the normalized email).
    static func identify(email: String?, userId: String?) {
        guard started, let id = (email?.lowercased()).flatMap({ $0.isEmpty ? nil : $0 }) ?? userId else { return }
        PostHogSDK.shared.identify(id, userProperties: ["email": email ?? "", "platform": "ios"])
    }

    static func reset() { guard started else { return }; PostHogSDK.shared.reset() }

    static func flush() { guard started else { return }; PostHogSDK.shared.flush() }
}

