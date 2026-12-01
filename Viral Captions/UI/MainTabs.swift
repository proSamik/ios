import AVFoundation
import Photos
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

enum MainTab: String, CaseIterable { case home, projects, styles, settings }

/// Home, Projects, Styles, Settings with a floating tab bar. Opening a project pushes the caption editor.
struct MainTabs: View {
    @EnvironmentObject var app: AppState
    @State private var tab: MainTab = .home
    @State private var keyboard = false

    var body: some View {
        VStack(spacing: 0) {
            Group {
                switch tab {
                case .home: NavigationStack { HomeView { tab = $0 }.editorDestination() }
                case .projects: NavigationStack { ProjectsView().editorDestination() }
                case .styles: NavigationStack { StylesView().editorDestination() }
                case .settings: NavigationStack { SettingsView() }
                }
            }
            .frame(maxHeight: .infinity)
            if !app.showingEditor && !keyboard { bar }
        }
        .background(T.bg.ignoresSafeArea())
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in keyboard = true }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in keyboard = false }
        #if DEBUG
        .onAppear {
            let d = UserDefaults.standard
            if let t = d.string(forKey: "debugTab").flatMap(MainTab.init(rawValue:)) { tab = t }
            // Screenshot hooks: `-debugCaptionVideo /path/to.mp4` captions a video; `-debugPickVideo /path/to.mp4` shows the
            // transcribe choice for it; `-debugOpenLatest YES` opens the newest project.
            if let path = d.string(forKey: "debugPickVideo"), FileManager.default.fileExists(atPath: path) {
                app.picked(URL(fileURLWithPath: path))
            } else if let path = d.string(forKey: "debugCaptionVideo"), FileManager.default.fileExists(atPath: path) {
                let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("debug-\(UUID().uuidString.prefix(6)).mp4")
                try? FileManager.default.copyItem(at: URL(fileURLWithPath: path), to: tmp)
                app.startCaptioning(PendingVideo(url: tmp, name: "Three tips"), language: app.settings.language)
            } else if d.bool(forKey: "debugOpenLatest"), let p = ProjectStore.list().first {
                Task { try? await Task.sleep(for: .seconds(2.5)); try? await app.open(p.dir); if let m = app.model, !m.hasCaptions { await app.transcribe(m, language: app.settings.language, keepStyle: false) } }
            }
        }
        #endif
    }

    private var bar: some View {
        HStack(spacing: 4) {
            item(.home, "house", "Home")
            item(.projects, "rectangle.stack", "Projects")
            item(.styles, "captions.bubble", "Styles")
            item(.settings, "gearshape", "Settings")
        }
        .padding(5)
        .background(T.surface, in: Capsule())
        .overlay(Capsule().stroke(T.stroke, lineWidth: 1))
        .shadow(color: .black.opacity(0.08), radius: 16, y: 6)
        .padding(.horizontal, 18).padding(.top, 6).padding(.bottom, 4)
        .background(T.bg.ignoresSafeArea(edges: .bottom))
    }

    private func item(_ t: MainTab, _ icon: String, _ title: String) -> some View {
        let on = tab == t
        return Button { withAnimation(.snappy(duration: 0.2)) { tab = t } } label: {
            VStack(spacing: 2) {
                Image(systemName: on ? icon + ".fill" : icon).font(.system(size: 16, weight: .semibold)).frame(height: 20)
                Text(title).font(.system(size: 10.5, weight: .semibold))
            }
            .foregroundStyle(on ? T.onAccent : T.text2)
            .frame(maxWidth: .infinity).frame(height: 50)
            .background(on ? T.accent : Color.clear, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

extension View {
    func editorDestination() -> some View { modifier(EditorDestination()) }
}

private struct EditorDestination: ViewModifier {
    @EnvironmentObject var app: AppState
    func body(content: Content) -> some View {
        content.navigationDestination(isPresented: $app.showingEditor) {
            if let model = app.model { CaptionEditorView(model: model, engine: app.engine) }
        }
    }
}

/// A movie from the Photos picker, copied to a temporary file.
struct PickedMovie: Transferable {
    let url: URL
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { SentTransferredFile($0.url) } importing: { received in
            let dest = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).\(received.file.pathExtension.isEmpty ? "mov" : received.file.pathExtension)")
            try FileManager.default.copyItem(at: received.file, to: dest)
            return PickedMovie(url: dest)
        }
    }
}

/// Photos and Files pickers for a new video, with the one-time Photos primer before the first pick.
/// A video picked from Photos is copied in by `PhotoImport` (with iCloud download progress, Cancel and Retry); the
/// transcribe choice opens only once the file is fully on this iPhone.
struct VideoPickers: ViewModifier {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var settings: AppSettings
    @Binding var photos: Bool
    @Binding var files: Bool
    @State private var showPicker = false
    @State private var primer = false
    @State private var picked: PhotosPickerItem?
    @StateObject private var importer = PhotoImport()

    func body(content: Content) -> some View {
        content
            .onChange(of: photos) { _, v in
                guard v else { return }
                photos = false
                if settings.photosPrimerShown { showPicker = true } else { primer = true }
            }
            .sheet(isPresented: $primer) {
                PhotosPrimer {
                    settings.photosPrimerShown = true
                    primer = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { showPicker = true }
                }
                .presentationDetents([.medium]).preferredColorScheme(settings.appearance.scheme)
            }
            .photosPicker(isPresented: $showPicker, selection: $picked, matching: .videos, preferredItemEncoding: .current, photoLibrary: .shared())
            .onChange(of: picked) { _, item in
                guard let item else { return }
                picked = nil
                importer.start(item) { url in app.picked(url) }
            }
            .fileImporter(isPresented: $files, allowedContentTypes: [.movie, .video, .mpeg4Movie, .quickTimeMovie]) { result in
                guard case .success(let url) = result else { return }
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                let dest = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).\(url.pathExtension.isEmpty ? "mov" : url.pathExtension)")
                do { try FileManager.default.copyItem(at: url, to: dest); app.picked(dest) } catch { app.toast = error.localizedDescription }
            }
            .overlay { if importer.phase != .idle { PhotoImportCard(importer: importer) } }
            #if DEBUG
            .onAppear {
                // Screenshot hook: `-debugImport 0.42` shows the iCloud download card, `-debugImport fail` the error.
                guard let v = UserDefaults.standard.string(forKey: "debugImport") else { return }
                importer.phase = v == "fail" ? .failed("The video couldn't be downloaded from iCloud. Check your connection and try again.") : .loading(Double(v) ?? 0.42, iCloud: true)
            }
            #endif
    }
}

/// Copies a video picked in Photos into the app's temporary folder. Videos whose original is only in iCloud are
/// downloaded first, with progress. Path 1 is the picker's own transfer (no library permission needed; its Progress
/// reports the download). If that fails and the person allows Photos access, path 2 asks Photos directly with network
/// access allowed (PHImageManager), which is the most reliable way to pull an iCloud original.
@MainActor
final class PhotoImport: ObservableObject {
    enum Phase: Equatable { case idle, loading(Double, iCloud: Bool), failed(String) }
    @Published var phase: Phase = .idle
    private var item: PhotosPickerItem?
    private var done: ((URL) -> Void)?
    private var progress: Progress?
    private var request: PHImageRequestID?
    private var task: Task<Void, Never>?
    private var cancelled = false

    func start(_ item: PhotosPickerItem, done: @escaping (URL) -> Void) {
        self.item = item; self.done = done
        retry()
    }

    func retry() {
        guard let item else { return }
        cancel(keepItem: true)
        cancelled = false
        phase = .loading(0, iCloud: false)
        task = Task { await run(item) }
    }

    func cancel(keepItem: Bool = false) {
        cancelled = true
        progress?.cancel(); progress = nil
        if let request { PHImageManager.default().cancelImageRequest(request); self.request = nil }
        task?.cancel(); task = nil
        phase = .idle
        if !keepItem { item = nil; done = nil }
    }

    private func run(_ item: PhotosPickerItem) async {
        // Local videos copy in well under a second; anything slower is being downloaded from iCloud.
        let watcher = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(800))
            guard !Task.isCancelled, let self, case .loading(let f, false) = self.phase else { return }
            self.phase = .loading(f, iCloud: true)
        }
        defer { watcher.cancel() }
        var firstError: Error?
        do {
            let url = try await viaPicker(item)
            return finish(url)
        } catch {
            if cancelled { return }
            firstError = error
        }
        // Path 2: Photos directly (needs library access; asks once).
        if let id = item.itemIdentifier {
            do {
                let url = try await viaPhotos(id)
                return finish(url)
            } catch {
                if cancelled { return }
                if firstError == nil { firstError = error }
            }
        }
        guard !cancelled else { return }
        let why = (firstError as NSError?)?.localizedDescription ?? ""
        Telemetry.capture("photo_import_failed", ["error": why])
        phase = .failed("The video couldn't be downloaded from iCloud. Check your connection (and that iCloud Photos can download over cellular), then try again.")
    }

    private func finish(_ url: URL) {
        guard !cancelled else { try? FileManager.default.removeItem(at: url); return }
        phase = .idle
        let done = self.done
        item = nil; self.done = nil
        done?(url)
    }

    private func setFraction(_ f: Double) {
        guard case .loading(let old, let cloud) = phase else { return }
        let v = min(1, max(old, f))
        if v != old { phase = .loading(v, iCloud: cloud) }
    }

    /// The picker's transfer, with its Progress (the iCloud download shows up in it).
    private func viaPicker(_ item: PhotosPickerItem) async throws -> URL {
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<URL, Error>) in
            let p = item.loadTransferable(type: PickedMovie.self) { result in
                switch result {
                case .success(let movie?): c.resume(returning: movie.url)
                case .success(nil): c.resume(throwing: EditError.invalid("That video couldn't be opened."))
                case .failure(let e): c.resume(throwing: e)
                }
            }
            progress = p
            Task { @MainActor [weak self, weak p] in
                while let self, let p, !p.isFinished, !p.isCancelled, self.progress === p {
                    self.setFraction(p.fractionCompleted)
                    try? await Task.sleep(for: .milliseconds(150))
                }
            }
        }
    }

    /// Photos with network access allowed: downloads the original from iCloud, with progress.
    private func viaPhotos(_ id: String) async throws -> URL {
        var status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        if status == .notDetermined { status = await PHPhotoLibrary.requestAuthorization(for: .readWrite) }
        guard status == .authorized || status == .limited,
              let asset = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject else {
            throw EditError.invalid("No access to this video in Photos.")
        }
        let options = PHVideoRequestOptions()
        options.isNetworkAccessAllowed = true
        options.deliveryMode = .highQualityFormat
        options.version = .current
        options.progressHandler = { [weak self] p, _, _, _ in Task { @MainActor in self?.setFraction(p) } }
        final class Box: @unchecked Sendable { let asset: AVAsset; init(_ a: AVAsset) { asset = a } }
        let avAsset: AVAsset = try await withCheckedThrowingContinuation { (c: CheckedContinuation<Box, Error>) in
            request = PHImageManager.default().requestAVAsset(forVideo: asset, options: options) { av, _, info in
                if let av { c.resume(returning: Box(av)); return }
                let err = info?[PHImageErrorKey] as? Error
                let cancelled = (info?[PHImageCancelledKey] as? Bool) == true
                c.resume(throwing: cancelled ? CancellationError() : (err ?? EditError.invalid("Photos couldn't give this video.")))
            }
        }
        .asset
        request = nil
        let dest = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        if let u = (avAsset as? AVURLAsset)?.url {
            let out = dest.appendingPathExtension(u.pathExtension.isEmpty ? "mov" : u.pathExtension)
            try FileManager.default.copyItem(at: u, to: out)
            return out
        }
        // Edited or slow-motion videos come as a composition: render it to a file.
        guard let export = AVAssetExportSession(asset: avAsset, presetName: AVAssetExportPresetHighestQuality) else { throw EditError.invalid("That video couldn't be opened.") }
        let out = dest.appendingPathExtension("mp4")
        try await export.export(to: out, as: .mp4)
        return out
    }
}

/// Over Home while a picked video is copied in: "Downloading from iCloud 42%" with Cancel, or why it failed with Retry.
struct PhotoImportCard: View {
    @ObservedObject var importer: PhotoImport

    var body: some View {
        ZStack {
            Color.black.opacity(0.35).ignoresSafeArea()
            VStack(spacing: 14) {
                switch importer.phase {
                case .loading(let f, let cloud):
                    Image(systemName: cloud ? "icloud.and.arrow.down" : "film").font(.system(size: 26, weight: .semibold)).foregroundStyle(T.accent)
                        .frame(width: 54, height: 54).background(T.accentSoft, in: Circle())
                        .symbolEffect(.pulse, options: .repeating, isActive: cloud)
                    VStack(spacing: 4) {
                        Text(cloud ? "Downloading from iCloud…" : "Opening video…").font(.display(18, .bold)).foregroundStyle(T.text)
                        Text(cloud ? "This video is stored in iCloud. It opens as soon as it's on this iPhone." : "Getting your video ready.")
                            .font(.system(size: 13)).foregroundStyle(T.text2).multilineTextAlignment(.center)
                    }
                    HStack(spacing: 10) {
                        ProgressView(value: f).tint(T.accent)
                        Text("\(Int((f * 100).rounded(.down)))%").font(.system(size: 13, weight: .semibold, design: .monospaced)).foregroundStyle(T.text2)
                            .frame(width: 44, alignment: .trailing)
                    }
                    Button("Cancel") { importer.cancel() }
                        .font(.system(size: 15, weight: .semibold)).foregroundStyle(T.text2)
                        .frame(maxWidth: .infinity).frame(height: 44).background(T.surface2, in: Capsule())
                        .buttonStyle(.plain)
                case .failed(let message):
                    Image(systemName: "exclamationmark.icloud").font(.system(size: 26, weight: .semibold)).foregroundStyle(T.warn)
                        .frame(width: 54, height: 54).background(T.warn.opacity(0.15), in: Circle())
                    VStack(spacing: 4) {
                        Text("Couldn't open this video").font(.display(18, .bold)).foregroundStyle(T.text)
                        Text(message).font(.system(size: 13)).foregroundStyle(T.text2).multilineTextAlignment(.center)
                    }
                    HStack(spacing: 10) {
                        Button("Cancel") { importer.cancel() }
                            .font(.system(size: 15, weight: .semibold)).foregroundStyle(T.text2)
                            .frame(maxWidth: .infinity).frame(height: 44).background(T.surface2, in: Capsule())
                        Button { importer.retry() } label: {
                            Label("Retry", systemImage: "arrow.clockwise").font(.system(size: 15, weight: .bold)).foregroundStyle(T.onAccent)
                                .frame(maxWidth: .infinity).frame(height: 44).background(T.accent, in: Capsule())
                        }
                    }
                    .buttonStyle(.plain)
                case .idle: EmptyView()
                }
            }
            .padding(20)
            .frame(maxWidth: 320)
            .background(T.surface, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .shadow(color: .black.opacity(0.2), radius: 20, y: 8)
            .padding(.horizontal, 24)
        }
        .transition(.opacity)
    }
}

/// Shown once, before the Photos picker opens for the first time.
struct PhotosPrimer: View {
    let onContinue: () -> Void
    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "photo.stack").font(.system(size: 34, weight: .semibold)).foregroundStyle(T.onAccent)
                .frame(width: 72, height: 72).background(T.accent, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                .padding(.top, 28)
            Text("Pick a video from Photos").font(.display(24)).foregroundStyle(T.text)
            Text("You choose the video. Viral Captions only sees the ones you pick, and they stay on this iPhone while you caption them.")
                .font(.system(size: 15)).foregroundStyle(T.text2).multilineTextAlignment(.center).padding(.horizontal, 8)
            Spacer(minLength: 0)
            PrimaryButton(title: "Continue", action: onContinue)
        }
        .padding(.horizontal, 24).padding(.bottom, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(T.bg.ignoresSafeArea())
    }
}
