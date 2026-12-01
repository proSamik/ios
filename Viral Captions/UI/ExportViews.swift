import SwiftUI

/// Export: where it renders (this iPhone, free; or the cloud, credits), the output facts, then the gates.
/// Exporting always needs sign-in first, then an active pass (two separate screens).
struct ExportFlowView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var settings: AppSettings
    @ObservedObject var model: EditorModel
    /// Called when the export starts (true = cloud). The editor shows the progress.
    let started: (Bool) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var inCloud = false
    @State private var stage: Stage = .options
    @State private var thumb: UIImage?
    enum Stage { case options, signIn, pass }

    private var cloudCredits: Double {
        CloudQuote.estimate(durationSeconds: model.duration, fps: model.fps, width: model.canvas.width, height: model.canvas.height,
                            quality: "1080p", heavySeconds: 0).first { $0.tier == "standard" }?.credits ?? 0
    }
    private var balance: Double? { app.purchases.access?.credits }
    private var shortOfCredits: Bool { inCloud && app.signedIn && (balance.map { $0 < cloudCredits } ?? false) }

    var body: some View {
        Group {
            switch stage {
            case .options: options
            case .signIn:
                SignInView(reason: .export, embedded: true, onSignedIn: {
                    Task {
                        await app.accountChanged()
                        withAnimation { stage = app.hasPass ? .options : .pass }
                        if app.hasPass { go() }
                    }
                }, onClose: { withAnimation { stage = .options } })
            case .pass:
                PassView(reason: .export, embedded: true, onActive: { withAnimation { stage = .options }; go() }, onNotNow: { withAnimation { stage = .options } })
            }
        }
        .background(T.bg.ignoresSafeArea())
        .task { thumb = await ProjectThumb.load(model.dir) }
        .task { if app.signedIn { await app.purchases.refreshAccess() } }
        #if DEBUG
        .onAppear {   // screenshot hook: `-debugExportStage signIn|pass`
            switch UserDefaults.standard.string(forKey: "debugExportStage") { case "signIn": stage = .signIn; case "pass": stage = .pass; default: break }
        }
        #endif
    }

    private var statusLine: (String, String, Color) {
        if app.hasPass { return ("Included with your pass", "checkmark.seal.fill", T.good) }
        if app.skipGates { return ("Development build: export without sign-in", "hammer.fill", T.warn) }
        if app.signedIn { return ("Needs a pass", "lock.fill", T.text2) }
        return ("Sign in, then get a pass to export", "person.crop.circle", T.text2)
    }

    private var options: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Spacer()
                Button { dismiss() } label: { IconCircle(icon: "xmark", size: 36, bg: T.surface) }.accessibilityLabel("Close")
            }
            HStack(spacing: 14) {
                Group { if let thumb { Image(uiImage: thumb).resizable().scaledToFill() } else { T.surface2 } }
                    .frame(width: 70, height: 112).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(T.stroke, lineWidth: 1))
                VStack(alignment: .leading, spacing: 4) {
                    Text("Export").font(.display(28, .heavy)).foregroundStyle(T.text)
                    Text("\(model.name), \(fmt(model.duration))").font(.system(size: 14)).foregroundStyle(T.text2).lineLimit(1)
                    let s = statusLine
                    Label(s.0, systemImage: s.1).font(.system(size: 13, weight: .semibold)).foregroundStyle(s.2)
                }
            }
            Picker("Render", selection: $inCloud) {
                Text("On this iPhone").tag(false)
                Text("In the cloud").tag(true)
            }
            .pickerStyle(.segmented)
            VStack(spacing: 0) {
                let (w, h) = model.exportSize
                row("Size", "\(w)×\(h)")
                Divider().overlay(T.stroke)
                row("Frame rate", "\(Int(model.fps)) fps")
                Divider().overlay(T.stroke)
                row("Credits", inCloud ? "\(CloudCredits.format(cloudCredits)) credits" : "None on this iPhone")
                Divider().overlay(T.stroke)
                Toggle(isOn: $settings.saveToPhotos) { Text("Save to Photos").font(.system(size: 15)).foregroundStyle(T.text) }
                    .tint(T.highlight).padding(.vertical, 10)
            }
            .padding(.horizontal, 16)
            .background(T.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(T.stroke, lineWidth: 1))
            if inCloud, app.signedIn, let balance {
                Text("Balance: \(CloudCredits.format(balance)) credits").font(.system(size: 13)).foregroundStyle(shortOfCredits ? T.danger : T.text2)
            }
            Spacer(minLength: 0)
            Text(inCloud ? "Renders on Subclip's servers. You can leave the app while it renders; credits are charged for the actual render."
                         : "Renders on this iPhone, no credits. Keep the app open until it's done.")
                .font(.system(size: 12.5)).foregroundStyle(T.text3)
            if shortOfCredits {
                PrimaryButton(title: "Get credits", icon: "plus.circle") { withAnimation { stage = .pass } }
            } else {
                PrimaryButton(title: "Export video", icon: "square.and.arrow.up", action: proceed)
            }
        }
        .padding(20)
    }

    private func row(_ k: String, _ v: String) -> some View {
        HStack { Text(k).foregroundStyle(T.text); Spacer(); Text(v).foregroundStyle(T.text2) }.font(.system(size: 15)).padding(.vertical, 13)
    }

    private func proceed() {
        if !(app.signedIn || app.skipGates) { withAnimation { stage = .signIn }; return }
        if !(app.hasPass || app.skipGates) { withAnimation { stage = .pass }; return }
        go()
    }

    private func go() {
        if inCloud {
            guard app.signedIn else { withAnimation { stage = .signIn }; return }
            app.startCloudExport()
            started(true)
        } else {
            started(false)
        }
    }
}

enum CloudCredits {
    static func format(_ v: Double) -> String { v >= 100 || v == v.rounded() ? "\(Int(v.rounded()))" : String(format: "%.1f", v) }
}

/// Exporting on this iPhone (keep the app open), then the Done screen. Covers the editor so the frame-by-frame
/// seeking underneath is never seen.
struct ExportProgressScreen: View {
    @EnvironmentObject var app: AppState
    @ObservedObject var model: EditorModel
    @ObservedObject var engine: WebEngine
    @State private var poster: UIImage?

    var body: some View {
        switch model.exportState {
        case .done(let url):
            ExportDoneScreen(url: url, savedToPhotos: savedFlag, cloud: false) { model.exportState = .idle }
        default:
            running
        }
    }

    private var savedFlag: Bool? {
        switch model.savedToPhotos { case nil: nil; case .success: true; case .failure: false }
    }

    private var running: some View {
        VStack(spacing: 22) {
            HStack {
                if case .running = model.exportState {
                    Button("Cancel") { app.cancelExport() }.font(.system(size: 16, weight: .semibold)).foregroundStyle(T.text2)
                } else {
                    Button { model.exportState = .idle } label: { IconCircle(icon: "xmark", size: 36, bg: T.surface) }
                }
                Spacer()
            }
            .padding(.horizontal, 20).padding(.top, 8)
            Spacer(minLength: 0)
            ZStack {
                RoundedRectangle(cornerRadius: 22, style: .continuous).fill(T.surface2)
                if let img = engine.exportPreview ?? poster { Image(uiImage: img).resizable().scaledToFill().opacity(0.55) }
                if case .running(let p) = model.exportState {
                    ZStack {
                        Circle().stroke(.white.opacity(0.25), lineWidth: 7)
                        Circle().trim(from: 0, to: max(0.02, p)).stroke(T.cyan, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                            .rotationEffect(.degrees(-90)).animation(.linear(duration: 0.25), value: p)
                        Text("\(Int(p * 100))%").font(.display(24, .heavy)).foregroundStyle(.white).monospacedDigit()
                    }
                    .frame(width: 96, height: 96)
                    .shadow(color: .black.opacity(0.4), radius: 8)
                }
            }
            .aspectRatio(model.canvas.width / max(1, model.canvas.height), contentMode: .fit)
            .frame(maxWidth: model.canvas.width >= model.canvas.height ? 330 : 220, maxHeight: 400)
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            VStack(spacing: 6) {
                if case .failed(let e) = model.exportState {
                    Text("Export didn't finish").font(.display(22, .heavy)).foregroundStyle(T.text)
                    Text(e).font(.system(size: 14)).foregroundStyle(T.text2)
                } else {
                    Text(engine.exportWaiting ? "Export paused" : "Exporting on your iPhone").font(.display(22, .heavy)).foregroundStyle(T.text)
                    Text(engine.exportWaiting ? "Come back to the app. It continues where it stopped." : "Keep the app open until it's done. No credits are used.")
                        .font(.system(size: 14)).foregroundStyle(T.text2)
                }
            }
            .multilineTextAlignment(.center).padding(.horizontal, 30)
            Spacer(minLength: 0)
            if case .failed = model.exportState {
                PrimaryButton(title: "Try again") { model.exportState = .idle; app.startExport() }.padding(.horizontal, 24)
            }
            Color.clear.frame(height: 30)
        }
        .background(T.bg.ignoresSafeArea())
        .task { poster = await ProjectThumb.load(model.dir) }
    }
}

/// Rendering in the cloud: progress, and you can leave (it keeps rendering; Home shows its status).
struct CloudProgressScreen: View {
    @EnvironmentObject var app: AppState
    @ObservedObject var cloud: CloudRender
    let name: String
    let hide: () -> Void
    let home: () -> Void

    private var progress: (Double?, String) {
        switch cloud.phase {
        case .preparing(let s): (nil, s)
        case .uploading(let p): (p * 0.3, "Uploading \(Int(p * 100))%")
        case .rendering(let pct, let s): (0.3 + Double(pct) / 100 * 0.65, "\(s), \(pct)%")
        case .downloading: (0.97, "Downloading your video…")
        default: (nil, "Starting…")
        }
    }

    var body: some View {
        VStack(spacing: 20) {
            HStack {
                Button(action: hide) { IconCircle(icon: "xmark", size: 36, bg: T.surface) }.accessibilityLabel("Keep editing")
                Spacer()
            }
            .padding(.horizontal, 20).padding(.top, 8)
            Spacer()
            Image(systemName: "icloud.and.arrow.up").font(.system(size: 34, weight: .semibold)).foregroundStyle(.white)
                .frame(width: 84, height: 84).background(T.heroGradient, in: Circle())
            Text("Rendering in the cloud").font(.display(24, .heavy)).foregroundStyle(T.text)
            Text("You can leave. “\(name)” keeps rendering on Subclip's servers and shows up as Ready on Home.")
                .font(.system(size: 14.5)).foregroundStyle(T.text2).multilineTextAlignment(.center).padding(.horizontal, 30)
            VStack(spacing: 8) {
                let p = progress
                if let v = p.0 { ProgressView(value: v).tint(T.highlight) } else { ProgressView().tint(T.highlight) }
                Text(p.1).font(.system(size: 14, weight: .semibold)).foregroundStyle(T.text)
            }
            .padding(.horizontal, 40)
            Spacer()
            VStack(spacing: 8) {
                PrimaryButton(title: "Back to Home", icon: "house", action: home)
                Button("Cancel render", role: .destructive) { cloud.cancel(auth: app.auth); hide() }.font(.system(size: 15, weight: .semibold)).frame(height: 40)
            }
            .padding(.horizontal, 24).padding(.bottom, 12)
        }
        .background(T.bg.ignoresSafeArea())
    }
}

/// Done: Save to Photos and Share.
struct ExportDoneScreen: View {
    let url: URL
    /// nil = still saving, true = saved, false = not saved.
    let savedToPhotos: Bool?
    let cloud: Bool
    let close: () -> Void
    @State private var saving = false
    @State private var saved: Bool?
    @State private var error: String?

    private var isSaved: Bool { (saved ?? savedToPhotos) == true }

    var body: some View {
        VStack(spacing: 18) {
            HStack {
                Spacer()
                Button(action: close) { IconCircle(icon: "xmark", size: 36, bg: T.surface) }.accessibilityLabel("Close")
            }
            .padding(.horizontal, 20).padding(.top, 8)
            Spacer()
            Image(systemName: "checkmark").font(.system(size: 38, weight: .heavy)).foregroundStyle(.white)
                .frame(width: 92, height: 92).background(T.good, in: Circle())
                .shadow(color: T.good.opacity(0.4), radius: 18, y: 8)
            Text("Your video is ready").font(.display(26, .heavy)).foregroundStyle(T.text)
            Group {
                if isSaved { Label("Saved to Photos", systemImage: "photo.badge.checkmark").foregroundStyle(T.good) }
                else if savedToPhotos == nil && saved == nil && !cloud { Label("Saving to Photos…", systemImage: "hourglass").foregroundStyle(T.text2) }
                else { Text(error ?? "Save it to Photos or share it.").foregroundStyle(T.text2) }
            }
            .font(.system(size: 15, weight: .medium)).multilineTextAlignment(.center).padding(.horizontal, 30)
            Spacer()
            VStack(spacing: 10) {
                ShareLink(item: url) {
                    Label("Share", systemImage: "square.and.arrow.up").font(.display(17, .semibold)).foregroundStyle(T.onAccent)
                        .frame(maxWidth: .infinity).frame(height: 54).background(T.accent, in: Capsule())
                }
                if !isSaved {
                    SecondaryButton(title: saving ? "Saving…" : "Save to Photos", icon: "photo.badge.arrow.down") {
                        saving = true
                        Task {
                            do { try await WebEngine.saveToPhotos(url); saved = true } catch { self.error = error.localizedDescription; saved = false }
                            saving = false
                        }
                    }
                    .disabled(saving)
                }
                Text("Also kept in Files, On My iPhone, Viral Captions, Exports.").font(.system(size: 12)).foregroundStyle(T.text3).multilineTextAlignment(.center)
                Button("Done", action: close).font(.system(size: 16, weight: .semibold)).foregroundStyle(T.accent).frame(height: 44)
            }
            .padding(.horizontal, 24).padding(.bottom, 10)
        }
        .background(T.bg.ignoresSafeArea())
    }
}
