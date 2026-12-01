import RevenueCat
import SwiftUI

enum Legal {
    static let privacy = URL(string: "https://www.subclip.app/privacy")!
    static let terms = URL(string: "https://www.subclip.app/terms")!
}

/// Sign in to the Subclip account: Google, Apple, or an emailed 6-digit code (the AI Editor's flow). No prices here.
struct SignInView: View {
    enum Reason { case export, transcribe, account }
    let reason: Reason
    var embedded = false
    var onSignedIn: () -> Void = {}
    var onClose: (() -> Void)? = nil
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @FocusState private var focus: Field?
    @State private var resendIn = 0
    @State private var finished = false
    @State private var method: String?
    enum Field { case email, code }

    private var auth: BetterAuthStore { app.auth }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Button {
                        if auth.codeSentTo != nil { auth.resetCodeFlow() } else if let onClose { onClose() } else { dismiss() }
                    } label: { IconCircle(icon: auth.codeSentTo != nil ? "chevron.left" : "xmark", size: 36, bg: T.surface) }
                    .accessibilityLabel(auth.codeSentTo != nil ? "Back" : "Close")
                    Spacer()
                }
                .padding(.bottom, 10)
                if auth.codeSentTo == nil { emailStep } else { codeStep }
                if let m = auth.message { Text(m).font(.system(size: 13)).foregroundStyle(T.danger).padding(.top, 4) }
            }
            .padding(.horizontal, 22).padding(.top, 14).padding(.bottom, 24)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(T.bg.ignoresSafeArea())
        .onAppear { if auth.codeSentTo != nil { focus = .code }; auth.message = nil }
        .onChange(of: app.signedIn) { _, now in if now { complete() } }
        .task(id: auth.codeSentTo) {
            guard auth.codeSentTo != nil else { return }
            focus = .code
            resendIn = 30
            while resendIn > 0 { try? await Task.sleep(for: .seconds(1)); resendIn -= 1 }
        }
    }

    private var icon: String {
        switch reason { case .export: "square.and.arrow.up"; case .transcribe: "waveform"; case .account: "person.crop.circle" }
    }
    private var title: String {
        switch reason { case .export: "Sign in to export"; case .transcribe: "Sign in to caption"; case .account: "Sign in" }
    }
    private var subtitle: String {
        switch reason {
        case .export: "Exports are saved to your free Subclip account, so your pass works on every device."
        case .transcribe: "A free Subclip account is needed to transcribe your videos. Your video stays on this iPhone."
        case .account: "Use your free Subclip account, the same one as on subclip.app."
        }
    }

    private var emailStep: some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: icon).font(.system(size: 24, weight: .semibold)).foregroundStyle(T.onAccent)
                .frame(width: 56, height: 56).background(T.accent, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .padding(.bottom, 6)
            Text(title).font(.display(30, .heavy)).foregroundStyle(T.text)
            Text(subtitle).font(.system(size: 15)).foregroundStyle(T.text2)
            VStack(spacing: 10) {
                Button { social("apple") } label: {
                    HStack(spacing: 8) { Image(systemName: "apple.logo").font(.system(size: 19, weight: .medium)); Text("Continue with Apple") }
                        .font(.system(size: 17, weight: .semibold)).foregroundStyle(scheme == .dark ? .black : .white)
                        .frame(maxWidth: .infinity).frame(height: 54)
                        .background(scheme == .dark ? Color.white : Color.black, in: Capsule())
                }
                Button { social("google") } label: {
                    HStack(spacing: 10) { Image("LogoGoogle").resizable().scaledToFit().frame(width: 19, height: 19); Text("Continue with Google") }
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(scheme == .dark ? Color(white: 0.9) : Color(white: 0.12))
                        .frame(maxWidth: .infinity).frame(height: 54)
                        .background(scheme == .dark ? Color(white: 0.08) : .white, in: Capsule())
                        .overlay(Capsule().stroke(T.stroke, lineWidth: 1))
                }
            }
            .buttonStyle(.plain).disabled(auth.isLoading).padding(.top, 18)
            HStack { Rectangle().fill(T.stroke).frame(height: 1); Text("or").font(.system(size: 13)).foregroundStyle(T.text3); Rectangle().fill(T.stroke).frame(height: 1) }
                .padding(.vertical, 8)
            TextField("you@example.com", text: Binding(get: { auth.email }, set: { auth.email = $0 }))
                .textContentType(.emailAddress).keyboardType(.emailAddress).textInputAutocapitalization(.never).autocorrectionDisabled()
                .focused($focus, equals: .email).submitLabel(.go).onSubmit(send)
                .font(.system(size: 17)).padding(.horizontal, 18).frame(height: 54)
                .background(T.surface, in: Capsule())
                .overlay(Capsule().stroke(focus == .email ? T.accent : T.stroke, lineWidth: focus == .email ? 2 : 1))
            PrimaryButton(title: "Continue with email", busy: auth.isLoading, action: send).padding(.top, 6)
            Label("We'll email you a 6-digit code. No password.", systemImage: "envelope").font(.system(size: 13)).foregroundStyle(T.text3)
                .frame(maxWidth: .infinity).padding(.top, 4)
            HStack(spacing: 14) {
                Link("Terms of Use", destination: Legal.terms)
                Link("Privacy Policy", destination: Legal.privacy)
            }
            .font(.system(size: 12, weight: .medium)).foregroundStyle(T.text3).frame(maxWidth: .infinity).padding(.top, 10)
        }
    }

    private var codeStep: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Check your email").font(.display(30, .heavy)).foregroundStyle(T.text)
            (Text("We sent a 6-digit code to ") + Text(auth.codeSentTo ?? "").bold().foregroundColor(T.text) + Text(". It can take a minute; check spam too."))
                .font(.system(size: 15)).foregroundStyle(T.text2)
            ZStack {
                TextField("", text: Binding(get: { auth.verificationCode }, set: { v in
                    auth.verificationCode = String(v.filter(\.isNumber).prefix(6))
                    if auth.verificationCode.count == 6 { verify() }
                }))
                .textContentType(.oneTimeCode).keyboardType(.numberPad).focused($focus, equals: .code)
                .foregroundStyle(.clear).tint(.clear)
                HStack(spacing: 8) {
                    let digits = Array(auth.verificationCode)
                    ForEach(0..<6, id: \.self) { i in
                        Text(i < digits.count ? String(digits[i]) : "").font(.system(size: 26, weight: .bold, design: .rounded)).foregroundStyle(T.text)
                            .frame(maxWidth: .infinity).frame(height: 60)
                            .background(T.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(i == digits.count ? T.accent : T.stroke, lineWidth: i == digits.count ? 2 : 1))
                    }
                }
                .allowsHitTesting(false)
            }
            .contentShape(Rectangle()).onTapGesture { focus = .code }
            .padding(.top, 20)
            HStack {
                if auth.isLoading { ProgressView() }
                else if resendIn > 0 { Text("Resend in 0:\(String(format: "%02d", resendIn))").foregroundStyle(T.text3) }
                else { Button("Send a new code") { Task { _ = await auth.sendSignInCode() } }.foregroundStyle(T.accent) }
                Spacer()
                Button("Use another email") { auth.resetCodeFlow() }.foregroundStyle(T.accent)
            }
            .font(.system(size: 14, weight: .medium)).padding(.top, 12)
        }
    }

    private func send() { Task { if await auth.sendSignInCode() { focus = .code } } }
    private func social(_ provider: String) {
        focus = nil
        method = provider
        Task { if await auth.signInSocial(provider) { complete() } }
    }
    private func verify() { Task { if await auth.signInWithCode() { complete() } } }

    /// Closes as soon as a session exists, then does the account work (welcome credits, passes) in the background.
    private func complete() {
        guard !finished, app.signedIn else { return }
        finished = true
        let used = method ?? "email_otp"
        if !embedded { dismiss() }
        onSignedIn()
        Task { @MainActor [app] in
            Telemetry.identify(email: app.auth.session?.user.email, userId: app.auth.session?.user.id)
            Telemetry.capture("signed_in", ["method": used])
            await PassStore.bootstrapAccount(method: used)
            await app.accountChanged()
        }
    }
}

/// "Get a pass to export": the Viral Captions passes with their App Store prices (unchanged products), and Not now.
struct PassView: View {
    enum Reason {
        case export, settings, transcribe, credits
        var title: String {
            switch self {
            case .export: "Get a pass to export"
            case .transcribe: "Get a pass for cloud captions"
            case .credits: "Get more credits"
            case .settings: "Get a pass"
            }
        }
        var subtitle: String {
            switch self {
            case .transcribe: "Cloud transcription uses credits, 1 per minute of video. A pass comes with credits. Captioning on this iPhone stays free."
            case .credits: "You're out of credits for cloud transcription (1 credit per minute of video). A pass adds credits. Captioning on this iPhone stays free."
            default: "Pay once, no subscription. Export your captioned videos in HD, on this iPhone or in the cloud."
            }
        }
    }
    let reason: Reason
    var embedded = false
    var onActive: () -> Void = {}
    var onNotNow: (() -> Void)? = nil
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var selected: String?
    @State private var restoring = false
    private var store: PassStore { app.purchases }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button { notNow() } label: { IconCircle(icon: "xmark", size: 36, bg: T.surface) }.accessibilityLabel("Close")
                Spacer()
                Button(restoring ? "Restoring…" : "Restore") { restore() }
                    .font(.system(size: 15, weight: .semibold)).foregroundStyle(T.text2).disabled(restoring)
            }
            .padding(.horizontal, 18).padding(.top, 12)
            ScrollView {
                VStack(spacing: 18) {
                    VStack(spacing: 10) {
                        Image(systemName: "sparkles").font(.system(size: 26, weight: .bold)).foregroundStyle(.white)
                            .frame(width: 64, height: 64).background(T.heroGradient, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                        Text(reason.title).font(.display(28, .heavy)).foregroundStyle(T.text).multilineTextAlignment(.center)
                        Text(reason.subtitle)
                            .font(.system(size: 15)).foregroundStyle(T.text2).multilineTextAlignment(.center)
                    }
                    HStack(spacing: 8) {
                        benefit("captions.bubble", "All styles")
                        benefit("arrow.down.circle", "HD exports")
                        benefit("icloud", "Cloud credits")
                    }
                    if store.packages.isEmpty {
                        VStack(spacing: 8) {
                            if let e = store.lastError { Text(e).font(.system(size: 13)).foregroundStyle(T.text2).multilineTextAlignment(.center) }
                            else { ProgressView().padding(30) }
                            if store.lastError != nil { Button("Try again") { Task { store.lastError = nil; await store.loadOfferings() } }.foregroundStyle(T.accent) }
                        }
                    } else {
                        VStack(spacing: 10) {
                            ForEach(store.packages, id: \.identifier) { pkg in
                                Button { selected = pkg.identifier } label: { planRow(pkg) }.buttonStyle(.plain)
                            }
                        }
                    }
                    VStack(spacing: 6) {
                        Text("One-time purchases charged to your Apple ID. Timed passes end after their period; buy another to export again. The Lifetime Pass doesn't expire.")
                            .font(.system(size: 11.5)).foregroundStyle(T.text3).multilineTextAlignment(.center)
                        HStack(spacing: 14) {
                            Link("Terms of Use", destination: Legal.terms)
                            Link("Privacy Policy", destination: Legal.privacy)
                        }
                        .font(.system(size: 12, weight: .medium)).foregroundStyle(T.accent)
                    }
                }
                .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 12)
            }
            VStack(spacing: 6) {
                if let e = store.lastError, !store.packages.isEmpty { Text(e).font(.system(size: 12.5)).foregroundStyle(T.danger).multilineTextAlignment(.center) }
                PrimaryButton(title: selectedPackage.map { "Continue, \($0.storeProduct.localizedPriceString)" } ?? "Continue", busy: store.loading, enabled: selectedPackage != nil) { buy() }
                Button("Not now") { notNow() }.font(.system(size: 15, weight: .semibold)).foregroundStyle(T.text2).frame(height: 40)
            }
            .padding(.horizontal, 20).padding(.bottom, 8)
        }
        .background(T.bg.ignoresSafeArea())
        .task { if store.packages.isEmpty { await store.loadOfferings() } }
        .onChange(of: store.packages.count) { _, _ in pickDefault() }
        .onAppear { pickDefault(); Telemetry.capture("paywall_shown", ["reason": "\(reason)"]) }
    }

    private var selectedPackage: Package? { store.packages.first { $0.identifier == selected } }
    private func pickDefault() {
        if selected == nil { selected = store.packages.first(where: { $0.identifier.contains("lifetime") })?.identifier ?? store.packages.first?.identifier }
    }

    private func benefit(_ icon: String, _ title: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: icon).font(.system(size: 17, weight: .semibold)).foregroundStyle(T.accent).frame(height: 22)
            Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(T.text).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 12)
        .background(T.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(T.stroke, lineWidth: 1))
    }

    private func planRow(_ pkg: Package) -> some View {
        let on = pkg.identifier == selected
        let info = PassInfo.detail(for: pkg)
        return HStack(spacing: 12) {
            RadioDot(on: on)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(info.name).font(.system(size: 16, weight: .bold)).foregroundStyle(T.text)
                    if let b = info.badge {
                        Text(b.uppercased()).font(.system(size: 10, weight: .heavy)).padding(.horizontal, 7).padding(.vertical, 3)
                            .foregroundStyle(on ? T.onAccent : T.text2).background(on ? T.accent : T.surface3, in: Capsule())
                    }
                }
                Text(info.detail).font(.system(size: 13)).foregroundStyle(T.text2).lineLimit(2)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 1) {
                Text(pkg.storeProduct.localizedPriceString).font(.system(size: 16, weight: .bold)).foregroundStyle(T.text)
                Text("one-time").font(.system(size: 12)).foregroundStyle(T.text3)
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 14)
        .background(on ? T.accentSoft : T.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(on ? T.accent : T.stroke, lineWidth: on ? 2 : 1))
    }

    private func buy() {
        guard let pkg = selectedPackage else { return }
        Task {
            guard await store.purchase(pkg) else { return }
            app.toast = "\(PassInfo.detail(for: pkg).name) active."
            finish()
        }
    }

    private func restore() {
        restoring = true
        Task {
            app.toast = await store.restore()
            restoring = false
            if app.hasPass { finish() }
        }
    }

    private func finish() { if !embedded { dismiss() }; onActive() }
    private func notNow() {
        Telemetry.capture("paywall_dismissed", ["reason": "\(reason)"])
        if let onNotNow { onNotNow() } else { dismiss() }
    }
}

/// Account deletion (kept from Viral Captions 1.x): type the account email to confirm.
struct DeleteAccountView: View {
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var confirmationEmail = ""
    @FocusState private var focused: Bool
    private var auth: BetterAuthStore { app.auth }
    private var accountEmail: String { auth.session?.user.email ?? "" }
    private var matches: Bool { !accountEmail.isEmpty && confirmationEmail.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == accountEmail.lowercased() }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Button { dismiss() } label: { IconCircle(icon: "xmark", size: 36, bg: T.surface) }.disabled(auth.isLoading)
                    Spacer()
                }
                Image(systemName: "trash.fill").font(.system(size: 26, weight: .semibold)).foregroundStyle(T.danger)
                    .frame(width: 64, height: 64).background(T.danger.opacity(0.12), in: Circle())
                Text("Permanently delete your account?").font(.display(26, .heavy)).foregroundStyle(T.text)
                Text("This cannot be undone.").font(.system(size: 14, weight: .bold)).foregroundStyle(T.danger)
                VStack(alignment: .leading, spacing: 10) {
                    notice("Your remaining credits and account benefits are revoked.")
                    notice("Projects, render history, sessions and linked sign-in accounts are removed.")
                    notice("Payment records may be kept, anonymized, where the law requires it.")
                    notice("Projects saved on this iPhone stay here until you delete the app.")
                }
                .padding(16).background(T.danger.opacity(0.07), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                Text("Type \(accountEmail) to confirm").font(.system(size: 13, weight: .bold)).foregroundStyle(T.text)
                TextField("Account email", text: $confirmationEmail)
                    .focused($focused).textContentType(.emailAddress).keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .padding(.horizontal, 16).frame(height: 52)
                    .background(T.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(matches ? T.danger : T.stroke, lineWidth: matches ? 1.5 : 1))
                if let m = auth.message { Label(m, systemImage: "exclamationmark.triangle.fill").font(.system(size: 12.5)).foregroundStyle(T.danger) }
                Button(role: .destructive) {
                    Task {
                        if await auth.deleteAccount(confirmationEmail: confirmationEmail) {
                            await app.accountChanged()
                            Telemetry.reset()
                            app.toast = "Your account was deleted."
                            dismiss()
                        }
                    }
                } label: {
                    HStack(spacing: 8) {
                        if auth.isLoading { ProgressView().tint(.white) }
                        Text(auth.isLoading ? "Deleting account…" : "Delete my account")
                    }
                    .font(.display(16, .bold)).foregroundStyle(.white)
                    .frame(maxWidth: .infinity).frame(height: 54).background(T.danger, in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(!matches || auth.isLoading).opacity(matches ? 1 : 0.45)
            }
            .padding(22)
        }
        .background(T.bg.ignoresSafeArea())
        .interactiveDismissDisabled(auth.isLoading)
        .onAppear { auth.message = nil; focused = true }
    }

    private func notice(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "minus.circle.fill").foregroundStyle(T.danger).padding(.top, 1)
            Text(text).font(.system(size: 13.5, weight: .medium)).foregroundStyle(T.text)
        }
    }
}
