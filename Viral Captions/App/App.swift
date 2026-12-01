import Combine
import SubclipComposition
import SwiftUI

@main
struct ViralCaptionsApp: App {
    @StateObject private var app = AppState()
    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(app)
                .environmentObject(app.settings)
                .onChange(of: app.showingEditor) { _, editing in UIApplication.shared.isIdleTimerDisabled = editing }
        }
    }
}

/// Sheets the whole app can raise.
enum AppSheet: Identifiable {
    case signIn(SignInView.Reason)
    case pass(PassView.Reason)
    case deleteAccount
    var id: String {
        switch self { case .signIn: "signin"; case .pass: "pass"; case .deleteAccount: "delete" }
    }
}

/// What adding captions did (Sendable summary of Captions.add's result).
struct CaptionsResult: Sendable { let ok: Bool; let message: String?; let words: Int }

/// Why the last transcription stopped, and where it ran.
struct TranscribeFailure: Equatable {
    let message: String
    let cloud: Bool
}

/// A video picked on Home, waiting for the transcribe choice.
struct PendingVideo: Identifiable, Equatable {
    let id = UUID()
    let url: URL
    let name: String
}

@MainActor
final class AppState: ObservableObject {
    let settings = AppSettings()
    let auth = BetterAuthStore()
    let purchases = PassStore()
    /// Cloud export job (lives here so it keeps going when the export screens close). Same service as the AI Editor.
    let cloud = CloudRender()
    /// The project the cloud job belongs to (for the status chip on Home).
    @Published var cloudProjectID: String?
    /// A finished cloud render to show (Done screen), set when the job ends.
    @Published var cloudDone: URL?
    let engine = WebEngine()
    private var bag: [AnyCancellable] = []
    private var exportTask: Task<Void, Never>?

    @Published var model: EditorModel?
    @Published var showingEditor = false
    @Published var sheet: AppSheet?
    @Published var toast: String?
    /// The transcribe choice for a picked video.
    @Published var pendingVideo: PendingVideo?
    /// Speech-to-captions running for the open project ("Listening…").
    @Published var transcribing: String?
    /// The running transcription is in the cloud (subclip.app), not on this iPhone.
    @Published var transcribingInCloud = false
    /// 0...1 while the transcription reports how far it got (nil: not known yet).
    @Published var transcribeProgress: Double?
    /// The last transcription failed: shown on the progress card with Retry and the other place to transcribe.
    @Published var transcribeFailure: TranscribeFailure?
    private var transcribeTask: Task<CaptionsResult, Error>?
    private var transcribeRetry: (() -> Void)?
    private(set) var transcribeLanguage = "auto"
    /// Work waiting for sign-in (transcribe a picked video, export).
    var afterSignIn: (() -> Void)?

    /// Signed in to a Subclip account (Better Auth, subclip.app).
    var signedIn: Bool {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-testSignedIn") { return true }
        #endif
        return auth.isAuthenticated
    }
    /// An active pass on the signed-in account (subclip.app's billing access, which RevenueCat purchases feed).
    var hasPass: Bool {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-testHasPass") { return true }
        #endif
        return purchases.access?.hasAccess == true
    }
    /// Debug builds can skip the sign-in and pass gates (Settings, Developer).
    var skipGates: Bool {
        #if DEBUG
        return settings.devExportWithoutSignIn
        #else
        return false
        #endif
    }

    init() {
        for o in [auth.objectWillChange.eraseToAnyPublisher(), settings.objectWillChange.eraseToAnyPublisher(),
                  purchases.objectWillChange.eraseToAnyPublisher(), cloud.objectWillChange.eraseToAnyPublisher()] {
            o.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &bag)
        }
        SubclipAPI.cookie = { [weak self] in
            guard let c = self?.auth.client.getCookie() else { return nil }
            return "\(c.name)=\(c.value)"
        }
        cloud.$phase.receive(on: RunLoop.main).sink { [weak self] phase in
            guard let self else { return }
            if case .done(let url) = phase {
                self.cloudDone = url
                if let id = self.cloudProjectID { ProjectMeta.save({ var m = ProjectMeta.load(ProjectStore.root.appendingPathComponent(id)); m.lastExport = url.lastPathComponent; m.exportedAt = Date(); return m }(), ProjectStore.root.appendingPathComponent(id)) }
            }
            if case .failed(let e) = phase { self.toast = "Cloud render failed. \(e)" }
        }.store(in: &bag)
        if settings.shareUsage { Telemetry.start() }
        Task {
            await auth.restoreSession()
            if auth.isAuthenticated { Telemetry.identify(email: auth.session?.user.email, userId: auth.session?.user.id) }
            await accountChanged()
        }
    }

    /// After sign-in, sign-out or account deletion: passes follow the Subclip account.
    func accountChanged() async {
        await purchases.configure(userID: auth.session?.user.id, email: auth.session?.user.email, name: auth.session?.user.name)
    }

    // MARK: projects

    func open(_ dir: URL) async throws {
        cancelExport()
        transcribeFailure = nil
        await engine.settle()
        let m = try EditorModel(dir: dir)
        if m.doc["project"]?["video"] == nil {
            m.patchSilently([PatchOp(op: .add, path: m.doc["project"] == nil ? "/project" : "/project/video",
                                     value: m.doc["project"] == nil ? obj(("video", ProjectStore.blankVideo(id: dir.lastPathComponent, name: m.name))) : ProjectStore.blankVideo(id: dir.lastPathComponent, name: m.name))])
        }
        model = m
        Telemetry.capture("project_opened", ["duration_s": m.duration])
        showingEditor = true
        await engine.open(m)
    }

    /// Picked a video on Home: the transcribe choice comes next.
    func picked(_ url: URL) {
        pendingVideo = PendingVideo(url: url, name: url.deletingPathExtension().lastPathComponent)
    }

    /// Makes the project (canvas from where the person posts), opens the editor and captions it (on this iPhone or in
    /// the cloud, from settings.transcribeOn).
    func startCaptioning(_ video: PendingVideo, language: String) {
        pendingVideo = nil
        guard signedIn || skipGates else {
            afterSignIn = { [weak self] in self?.startCaptioning(video, language: language) }
            // The transcribe sheet is closing: present sign-in once it is gone.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in self?.sheet = .signIn(.transcribe) }
            return
        }
        Task {
            // Cloud needs a pass: ask before the project is made (the transcribe sheet is closing, so wait for it).
            guard await cloudReady(presentAfter: 0.6, retry: { self.startCaptioning(video, language: language) }) else { return }
            do {
                let dir = try await ProjectStore.createFromVideo(video.url, name: video.name.isEmpty ? "My video" : video.name, aspect: settings.newVideoAspect)
                ProjectMeta.save(.init(language: language), dir)
                Telemetry.capture("project_created", ["aspect": settings.newVideoAspect, "language": language])
                try await open(dir)
                if let m = model { await transcribe(m, language: language, keepStyle: false) }
            } catch {
                toast = error.localizedDescription
            }
        }
    }

    /// Speech to captions on this iPhone, styled with the default caption style at the platform's safe height.
    /// `keepStyle` re-uses the project's current style, words per line and height (Language tool: redo in another language).
    func transcribe(_ m: EditorModel, language: String, keepStyle: Bool) async {
        let retry: () -> Void = { [weak self] in Task { await self?.transcribe(m, language: language, keepStyle: keepStyle) } }
        guard signedIn || skipGates else {
            afterSignIn = retry
            sheet = .signIn(.transcribe)
            return
        }
        guard await cloudReady(retry: retry) else { return }
        let cloud = settings.transcribeOn == .cloud ? CloudTranscriber(auth: auth) : nil
        engine.pause()
        #if DEBUG
        // Screenshot hook (`-debugFakeWords "some spoken text"`): seeds the transcript cache, since the simulator's speech
        // permission prompt can't be answered from scripts. Real transcription is untouched.
        if let text = UserDefaults.standard.string(forKey: "debugFakeWords") {
            let words = text.split(separator: " ").map(String.init)
            let step = max(0.2, m.duration / Double(max(1, words.count)))
            let list = words.enumerated().map { MediaInsight.Word(w: $0.element, s: Double($0.offset) * step, e: Double($0.offset) * step + step * 0.9) }
            try? FileManager.default.createDirectory(at: m.dir.appendingPathComponent("transcripts"), withIntermediateDirectories: true)
            for f in m.state["mediaData"]?["files"]?.arrayValue ?? [] {
                if let id = f["id"]?.string, let data = try? JSONEncoder().encode(list) {
                    try? data.write(to: m.dir.appendingPathComponent("transcripts/\(id).\(language).v4.json"))
                    try? data.write(to: m.dir.appendingPathComponent("transcripts/\(id).\(language).cloud.v1.json"))
                }
            }
        }
        #endif
        transcribingInCloud = cloud != nil
        transcribing = cloud != nil ? "Transcribing in the cloud…" : "Listening to your video…"
        transcribeFailure = nil
        transcribeProgress = nil
        transcribeRetry = retry
        transcribeLanguage = language
        MediaInsight.progress = { [weak self] p in
            guard let self, self.transcribing != nil else { return }
            // Never go backwards (several clips or late callbacks).
            self.transcribeProgress = max(self.transcribeProgress ?? 0, min(1, p))
        }
        let creditsBefore = purchases.access?.credits ?? 0, hadPass = hasPass
        let style = keepStyle ? (m.captionPresetID ?? settings.captionStyle) : settings.captionStyle
        let y = keepStyle && m.hasCaptions ? m.captionY : settings.captionY(for: m.canvas)
        let x: Double? = keepStyle && m.hasCaptions ? m.captionX : nil
        let words = keepStyle && m.hasCaptions ? m.wordsPerLine : nil
        let work = Task { @MainActor () throws -> CaptionsResult in
            let r = try await Captions.add(m, clip: nil, script: nil, maxWords: words, style: style, positionY: y, positionX: x, fontSize: nil,
                                           textColor: nil, highlightColor: nil, language: language, cloud: cloud, source: "you")
            return CaptionsResult(ok: r["ok"] as? Bool != false, message: r["message"] as? String, words: r["words"] as? Int ?? 0)
        }
        transcribeTask = work
        defer {
            transcribing = nil; transcribingInCloud = false; transcribeProgress = nil
            MediaInsight.progress = nil
            if transcribeTask == work { transcribeTask = nil }
        }
        do {
            let r = try await work.value
            m.updateMeta { $0.language = language }
            if !r.ok { toast = r.message ?? "No speech found." }
            else {
                Telemetry.capture("captions_added", ["words": r.words, "language": language, "where": cloud != nil ? "cloud" : "iphone"])
                if model === m, !m.playing { _ = await captureThumbnail(m, restore: true) }
                if cloud != nil { Task { await purchases.refreshAccess() } }   // show the credits left
            }
        } catch is CancellationError {
            // Cancelled from the progress card: nothing to report.
        } catch let failure as CloudTranscriber.Failure {
            switch failure {
            case .noCredits:
                toast = failure.localizedDescription
                // Get more credits, then try again (only when the balance actually went up, so Not now doesn't loop).
                afterSignIn = { [weak self] in
                    guard let self else { return }
                    Task {
                        await self.purchases.refreshAccess()
                        if (self.purchases.access?.credits ?? 0) > creditsBefore || (!hadPass && self.hasPass) { retry() }
                    }
                }
                sheet = .pass(.credits)
            case .signedOut:
                toast = failure.localizedDescription
                afterSignIn = retry
                sheet = .signIn(.transcribe)
            default:
                transcribeFailure = TranscribeFailure(message: failure.localizedDescription, cloud: true)
            }
        } catch {
            if work.isCancelled || (error as NSError).code == NSURLErrorCancelled { return }
            Telemetry.capture("transcribe_failed", ["where": cloud != nil ? "cloud" : "iphone", "error": error.localizedDescription])
            transcribeFailure = TranscribeFailure(message: error.localizedDescription, cloud: cloud != nil)
        }
    }

    /// Stops the running transcription (the Cancel button on the progress card).
    func cancelTranscription() {
        transcribeTask?.cancel()
        transcribeTask = nil
        transcribing = nil; transcribingInCloud = false; transcribeProgress = nil
    }

    /// Runs the failed transcription again; `switchTo` changes where it runs first (on this iPhone or in the cloud).
    func retryTranscription(switchTo place: TranscribeWhere? = nil) {
        let retry = transcribeRetry
        transcribeFailure = nil
        if let place { settings.transcribeOn = place }
        retry?()
    }

    /// Cloud transcription needs a pass (credits on the account); this iPhone is free. True when transcription can go
    /// ahead; otherwise presents the pass sheet and runs `retry` once a pass is active.
    private func cloudReady(presentAfter delay: Double = 0, retry: @escaping () -> Void) async -> Bool {
        guard settings.transcribeOn == .cloud, !skipGates else { return true }
        if !hasPass { await purchases.refreshAccess() }
        if hasPass { return true }
        afterSignIn = { [weak self] in
            guard let self else { return }
            if self.hasPass { retry() }
            else { self.toast = "Cloud transcription needs a pass. Or switch Transcribe on to This iPhone in Settings (free)." }
        }
        if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
        sheet = .pass(.transcribe)
        return false
    }

    func close(saveThumb: Bool = true) {
        if saveThumb, showingEditor, model != nil { closeEditor(); return }
        cancelExport()
        engine.pause()
        showingEditor = false
        model = nil
    }

    func deleteOpenProject() {
        guard let m = model else { return }
        let dir = m.dir
        m.discardPendingSave()
        close(saveThumb: false)
        ProjectStore.delete(dir)
    }

    /// Takes the thumbnail while the preview is still on screen, then closes (a frame taken later can come out blank).
    func closeEditor() {
        guard let m = model else { close(); return }
        engine.pause()
        m.flush()
        Task { @MainActor in
            _ = await captureThumbnail(m, restore: false)
            if model === m { close(saveThumb: false) }
        }
    }

    @discardableResult
    func captureThumbnail(_ m: EditorModel, restore: Bool) async -> Bool {
        let dir = m.dir, back = m.playheadFrame
        let frame = m.playheadFrame > 0 ? m.playheadFrame : max(0, min(m.totalFrames - 1, m.totalFrames / 3))
        guard engine.model?.dir == dir, let img = try? await engine.frame(at: frame, width: 360), engine.model?.dir == dir,
              let data = img.jpegData(compressionQuality: 0.75) else { return false }
        try? data.write(to: dir.appendingPathComponent("thumb.jpg"))
        if restore { engine.scrub(to: back) }
        NotificationCenter.default.post(name: .projectThumbSaved, object: dir.lastPathComponent)
        return true
    }

    // MARK: export (the AI Editor's iPhone export path)

    func cancelExport() {
        exportTask?.cancel(); exportTask = nil
        if let m = model, case .running = m.exportState { m.exportState = .idle }
    }

    func startExport() {
        guard let model else { return }
        if case .running = model.exportState { return }
        engine.exportPreview = engine.captureVisible()
        model.exportState = .running(progress: 0)
        let name = model.name.replacingOccurrences(of: "/", with: "-")
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("Exports", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("\(name)-\(Int(Date().timeIntervalSince1970)).mp4")
        let save = settings.saveToPhotos
        let started = Date()
        Telemetry.capture("export_started", ["where": "iphone", "duration_s": model.duration])
        exportTask = Task {
            do {
                try await engine.export(to: url) { p in Task { @MainActor in if case .running = model.exportState { model.exportState = .running(progress: p) } } }
                model.savedToPhotos = nil
                model.exportState = .done(url)
                model.updateMeta { $0.lastExport = url.lastPathComponent; $0.exportedAt = Date() }
                Telemetry.capture("export_completed", ["where": "iphone", "render_s": Date().timeIntervalSince(started)])
                guard save else { model.savedToPhotos = .failure(.init(message: "Saving to Photos is off.")); return }
                do { try await WebEngine.saveToPhotos(url); model.savedToPhotos = .success(true) }
                catch { model.savedToPhotos = .failure(.init(message: error.localizedDescription)) }
            } catch is CancellationError {
                model.exportState = .idle
            } catch {
                model.exportState = .failed(error.localizedDescription)
            }
        }
    }

    func startCloudExport() {
        guard let model else { return }
        cloudProjectID = model.dir.lastPathComponent
        cloudDone = nil
        model.flush()
        cloud.start(model, tier: "standard", quality: "1080p", saveToPhotos: settings.saveToPhotos, auth: auth)
        Telemetry.capture("export_started", ["where": "cloud", "duration_s": model.duration])
    }

    /// Status for a project card: an export running here or in the cloud, or a finished one.
    func status(of project: ProjectSummary) -> (text: String, tint: Color)? {
        if let m = model, m.dir == project.dir, case .running(let p) = m.exportState { return ("Rendering \(Int(p * 100))%", T.highlight) }
        if cloudProjectID == project.id {
            switch cloud.phase {
            case .preparing, .uploading: return ("Queued", T.warn)
            case .rendering(let pct, _): return ("Rendering \(pct)%", T.highlight)
            case .downloading: return ("Rendering 99%", T.highlight)
            default: break
            }
        }
        if ProjectMeta.load(project.dir).lastExport != nil { return ("Ready", T.good) }
        return nil
    }
}

struct RootView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var settings: AppSettings
    var body: some View {
        Group {
            if !settings.onboarded { OnboardingFlow() } else { MainTabs() }
        }
        .tint(T.accent)
        .preferredColorScheme(settings.appearance.scheme)
        .sheet(item: $app.sheet, onDismiss: {
            // Work that waited for sign-in runs once the sheet is gone (and is dropped when it wasn't completed).
            let next = app.afterSignIn; app.afterSignIn = nil
            if app.signedIn, let next { DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { next() } }
        }) { s in
            Group {
                switch s {
                case .signIn(let reason): SignInView(reason: reason)
                case .pass(let reason): PassView(reason: reason)
                case .deleteAccount: DeleteAccountView()
                }
            }
            .environmentObject(app).environmentObject(settings)
            .preferredColorScheme(settings.appearance.scheme)
        }
        .sheet(item: $app.pendingVideo) { v in
            TranscribeChoiceSheet(video: v).environmentObject(app).environmentObject(settings)
                .presentationDetents([.large]).preferredColorScheme(settings.appearance.scheme)
        }
        .fullScreenCover(item: Binding(get: { app.cloudDone.map { DoneURL(url: $0) } }, set: { if $0 == nil { app.cloudDone = nil; app.cloud.reset() } })) { d in
            ExportDoneScreen(url: d.url, savedToPhotos: app.cloud.savedToPhotos, cloud: true) { app.cloudDone = nil; app.cloud.reset() }
                .environmentObject(app).environmentObject(settings).preferredColorScheme(settings.appearance.scheme)
        }
        .overlay(alignment: .top) {
            if let t = app.toast {
                ToastView(text: t).padding(.top, 6)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .onTapGesture { app.toast = nil }
                    .task(id: t) { try? await Task.sleep(for: .seconds(4)); if app.toast == t { withAnimation { app.toast = nil } } }
            }
        }
        .animation(.snappy, value: app.toast)
    }
}

struct DoneURL: Identifiable { let url: URL; var id: String { url.path } }
