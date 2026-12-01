import AVFoundation
import Photos
import SubclipComposition
import SwiftUI
import WebKit

/// The render engine: the Subclip composition in a Remotion Player inside a WKWebView, served from
/// the phone itself (127.0.0.1 — a secure context). Preview = the Player; export = seek → WebKit
/// snapshot → H.264 in 10 s segments (survives backgrounding) + native audio mix.
@MainActor
final class WebEngine: NSObject, ObservableObject, WKScriptMessageHandler, WKNavigationDelegate {
    let webView: WKWebView
    @Published var ready = false
    @Published var loadError: String?
    /// A small copy of the frame just rendered, for the export screen (updated a few times a second).
    @Published var exportPreview: UIImage?
    /// Export is waiting because the page can't draw (screen locked, iPhone Mirroring, app in background).
    @Published var exportWaiting = false
    weak var model: EditorModel?
    private var server: HTTPServer?
    private var loaded: CheckedContinuation<Void, Never>?
    private var pushTask: Task<Void, Never>?
    private var hydrated = Data()
    private(set) var pageSize = CGSize(width: 640, height: 360)
    var isExporting = false
    private var resignedActive = false

    override init() {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 640, height: 360), configuration: config)
        webView.isOpaque = false
        webView.backgroundColor = .black
        webView.scrollView.isScrollEnabled = false
        #if DEBUG
        webView.isInspectable = true
        #endif
        super.init()
        config.userContentController.add(self, name: "wk")
        webView.navigationDelegate = self
        NotificationCenter.default.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.resignedActive = true }
        }
        NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.enteredBackground() }
        }
        NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.resignedActive = false
                if self.wasInBackground { self.wasInBackground = false; Task { await self.resume() } }
            }
        }
    }

    // MARK: background and resume

    /// The app went to the background since the last resume.
    private var wasInBackground = false
    /// WebKit killed the page's process (memory, or while suspended in the background).
    private var processGone = false

    /// Leaving the app: stop playback ourselves, so the Player's and the app's "playing" state can't disagree when
    /// WebKit suspends the page's media.
    private func enteredBackground() {
        wasInBackground = true
        guard !isExporting, model != nil else { return }
        model?.playing = false
        pause()
    }

    /// Back in the app: make Play work again. A page whose process was killed is reloaded at the same playhead; a live
    /// page that doesn't answer within a few seconds counts as gone too; otherwise the Player is paused and re-seeked
    /// (WebKit may have suspended its video and audio elements) and the sound state is sent again.
    func resume() async {
        guard let model, !isExporting else { return }
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
        let frame = model.playheadFrame
        model.playing = false
        let alive = processGone ? false : await answers()
        if !alive {
            processGone = false
            await open(model)
            if ready, frame > 0 { scrub(to: frame) }
            return
        }
        _ = try? await js("window.__iosPlaying = false; window.__wk.pause(); window.__wk.setMuted(\(wantsMuted)); return true")
        _ = try? await js("return await window.__wk.seek(\(frame))")
        if !ready && loadError == nil { ready = true }
    }

    /// True when the page answers a trivial call within 3 seconds.
    private func answers() async -> Bool {
        // Not a task group: a hung page never returns, and a group would wait for it.
        final class Once: @unchecked Sendable { var done = false }
        let once = Once()
        return await withCheckedContinuation { (c: CheckedContinuation<Bool, Never>) in
            let finish: @MainActor (Bool) -> Void = { v in guard !once.done else { return }; once.done = true; c.resume(returning: v) }
            Task { @MainActor in finish(((try? await self.js("return !!(window.__wk && window.__wk.play)")) as? Bool) == true) }
            Task { @MainActor in try? await Task.sleep(for: .seconds(3)); finish(false) }
        }
    }

    // MARK: lifecycle

    /// Work that must finish against the current project before another one is loaded (e.g. the thumbnail grab).
    var pending: Task<Void, Never>?
    private var openGeneration = 0
    /// The page load we're waiting for; a "loaded" message from an older page must not wake a newer open.
    private var loadToken = ""
    func settle() async { await pending?.value; pending = nil }

    func open(_ model: EditorModel) async {
        await settle()
        openGeneration += 1
        let gen = openGeneration
        loaded?.resume(); loaded = nil   // an earlier open still waiting for its page: let it finish (it will see it's stale)
        pushTask?.cancel(); pushTask = nil; dirty = false
        self.model = model
        model.engine = self
        ready = false
        loadError = nil
        let size = model.canvas
        pageSize = size.width >= size.height ? CGSize(width: 640, height: 640 * size.height / size.width) : CGSize(width: 360, height: 360 * size.height / size.width)
        if server == nil { startServer() }
        hydrated = Data(model.hydratedOpenResult(base: "http://127.0.0.1:\(port)/project/").serialized().utf8)
        guard server != nil else { loadError = "Could not start the preview engine (no free local port)."; return }
        let token = UUID().uuidString
        loadToken = token
        await withCheckedContinuation { c in loaded = c; webView.load(URLRequest(url: URL(string: "http://127.0.0.1:\(port)/index.html?\(token)")!)) }
        guard gen == openGeneration else { return } // a newer project was opened meanwhile
        do {
            // Report the real exception (WebKit only says "A JavaScript exception occurred").
            let r = try await js("try { return await window.__wk.init() } catch (e) { return 'ERR: ' + String((e && (e.stack || e.message)) || e) }")
            if let msg = r as? String, msg.hasPrefix("ERR: ") { throw EditError.invalid(String(msg.dropFirst(5)).prefix(600).description) }
            _ = try? await js(Self.pauseGuardJS)
            _ = try? await js("return window.__wk.setMuted(\(wantsMuted))")
            guard gen == openGeneration else { return }
            preloadedFonts = Self.documentFonts(model)
            ready = true
        } catch {
            loadError = "\(error)"
        }
    }

    /// The engine's own loopback port (another app may hold one; the next free one is used).
    private(set) var port: UInt16 = 48190

    private func startServer() {
        for candidate in UInt16(48190)...UInt16(48199) {
            let s = makeServer(port: candidate)
            if (try? s.start()) != nil { server = s; port = candidate; return }
        }
    }

    private func makeServer(port: UInt16) -> HTTPServer {
        let payload = ProjectStore.payload
        let web = Bundle.main.url(forResource: "web", withExtension: nil)!
        return HTTPServer(host: "127.0.0.1", port: port) { [weak self] request in
            guard let self else { return .error("gone", status: 500) }
            if request.path == "/project/openResult.json" { return await .data(self.currentDocument(), type: "application/json") }
            let projectDir = await self.model?.dir
            let routes: [(String, URL?)] = [
                ("/project/", projectDir), ("/vendor/", payload.appendingPathComponent("vendor")),
                ("/", web),
            ]
            var path = request.path == "/" ? "/index.html" : request.path
            if path.contains("..") { return .error("forbidden", status: 403) }
            for (prefix, dir) in routes where path.hasPrefix(prefix) {
                guard let dir else { continue }
                let file = dir.appendingPathComponent(String(path.dropFirst(prefix.count)))
                if FileManager.default.fileExists(atPath: file.path) { return .file(file, request: request) }
            }
            path = ""
            return .error("not found", status: 404)
        }
    }

    private func currentDocument() -> Data { hydrated }

    private var dirty = false

    /// Debounced push of the edited document into the live Player.
    func documentChanged() {
        guard let model else { return }
        hydrated = Data(model.hydratedOpenResult(base: "http://127.0.0.1:\(port)/project/").serialized().utf8)
        dirty = true
        // Throttle, not debounce: a live canvas drag keeps changing the document and must still redraw.
        guard pushTask == nil else { return }
        pushTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(model.isCoalescing ? 50 : 100))
            guard let self, !Task.isCancelled else { return }
            self.pushTask = nil
            await self.flushDocument()
        }
    }

    /// Fonts the page loaded when it opened. The renderer preloads a project's fonts only in `init()` (from the
    /// caption styles, word overrides and text layers), not on `setDocument`, so a family it hasn't seen would draw
    /// in a fallback face: the page is reopened instead (same playhead).
    private var preloadedFonts: Set<String> = []

    static func documentFonts(_ model: EditorModel) -> Set<String> {
        var out = Set<String>()
        let sd = model.state["subtitleData"]
        if let f = (sd?["advancedStyle"] ?? sd?["style"])?["font"]?.string { out.insert(f) }
        for c in sd?["captions"]?.arrayValue ?? [] {
            if let f = c["wordStyleOverride"]?["font"]?.string { out.insert(f) }
            if let f = c["cinematicStyle"]?["font"]?.string { out.insert(f) }
        }
        for t in model.state["customTextData"]?["items"]?.arrayValue ?? [] { if let f = t["style"]?["font"]?.string { out.insert(f) } }
        return out
    }

    /// Make sure the Player shows the latest document (before a frame capture or an export).
    func flushDocument() async {
        guard dirty, ready else { return }
        if let model, !Self.documentFonts(model).isSubset(of: preloadedFonts) {
            let frame = model.playheadFrame
            await open(model)
            if ready, frame > 0 { _ = try? await js("return await window.__wk.seek(\(frame))") }
            return
        }
        dirty = false
        pushTask?.cancel(); pushTask = nil
        _ = try? await js("return await window.__wk.setDocument(\(String(decoding: hydrated, as: UTF8.self)))")
    }

    // MARK: transport

    // The web player starts muted (autoplay rules), so the wanted sound state is sent with every play
    // and again when the player becomes ready; before this, sound only came on after toggling mute.
    private var wantsMuted = false
    func play() { Task { _ = try? await js("window.__iosPlaying = true; window.__wk.setMuted(\(wantsMuted)); return window.__wk.play()") } }
    func setMuted(_ muted: Bool) { wantsMuted = muted; Task { _ = try? await js("return window.__wk.setMuted(\(muted))") } }
    func pause() { Task { _ = try? await js("window.__iosPlaying = false; return window.__wk.pause()") } }

    /// HyperFrames compositions start their own GSAP timelines when their iframe loads, so a paused editor
    /// would show layers animating by themselves. While the player is paused (and not exporting), any
    /// running timeline is stopped and re-synced to the playhead.
    static let pauseGuardJS = """
    if (!window.__iosGuard) window.__iosGuard = setInterval(async () => {
      if (window.__iosBusy || window.__iosPlaying || window.__iosExporting) return;
      // Each composition has a runtime player (window.__player) with its own clock, plus GSAP timelines.
      const running = [];
      for (const i of document.querySelectorAll('iframe')) {
        let w; try { w = i.contentWindow; if (!w) continue; } catch (e) { continue; }
        const p = w.__player;
        if (p && typeof p.isPlaying === 'function' && p.isPlaying()) running.push(() => p.pause());
        const tls = w.__timelines || {};
        for (const k of Object.keys(tls)) { const t = tls[k]; if (t && typeof t.paused === 'function' && !t.paused()) running.push(() => t.pause()); }
      }
      if (!running.length) return;
      window.__iosBusy = true;
      try { running.forEach((stop) => stop()); await window.__wk.seek(window.__wk.pause()); running.forEach((stop) => stop()); }
      catch (e) {} finally { window.__iosBusy = false; }
    }, 150);
    return true;
    """
    func scrub(to frame: Int) { Task { _ = try? await js("return window.__wk.scrub(\(frame))") } }

    private func drawFrame(width: Int) -> UIImage? {
        guard webView.window != nil, webView.bounds.width > 0 else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = CGFloat(width) / webView.bounds.width
        format.opaque = true
        return UIGraphicsImageRenderer(bounds: webView.bounds, format: format).image { _ in
            webView.drawHierarchy(in: webView.bounds, afterScreenUpdates: true)
        }
    }

    /// What the preview shows right now, taken from the screen (works even when WebKit snapshots don't).
    func captureVisible() -> UIImage? {
        guard webView.window != nil, webView.bounds.width > 0 else { return nil }
        let r = UIGraphicsImageRenderer(bounds: webView.bounds)
        return r.image { _ in webView.drawHierarchy(in: webView.bounds, afterScreenUpdates: false) }
    }

    /// A settled frame as an image (for the agent and for annotations).
    func frame(at frame: Int, width: Int) async throws -> UIImage {
        await flushDocument()
        _ = try await js("window.__wk.pause(); return true")
        _ = try await js("return await window.__wk.seek(\(frame))")
        let snap = WKSnapshotConfiguration()
        snap.rect = webView.bounds
        snap.snapshotWidth = NSNumber(value: Double(width) / Double(webView.window?.screen.scale ?? 3))
        snap.afterScreenUpdates = true
        return try await webView.takeSnapshot(configuration: snap)
    }

    func js(_ body: String) async throws -> Any? {
        try await webView.callAsyncJavaScript(body, arguments: [:], in: nil, contentWorld: .page)
    }

    // MARK: messages from the page

    nonisolated func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        let body = message.body as? [String: Any] ?? [:]
        let pageURL = message.frameInfo.request.url?.absoluteString ?? ""
        Task { @MainActor in
            switch body["type"] as? String {
            case "loaded":
                guard pageURL.contains(self.loadToken) else { return }
                self.loaded?.resume(); self.loaded = nil
            case "frame":
                if !self.isExporting, let f = body["frame"] as? Int { self.model?.playheadFrame = f; self.model?.playing = body["playing"] as? Bool ?? false }
            case "playstate":
                let playing = body["playing"] as? Bool ?? false
                self.model?.playing = playing
                _ = try? await self.js("window.__iosPlaying = \(playing)")
            case "js-error": print("[engine] JS error: \(body["message"] ?? "")")
            default: break
            }
        }
    }

    nonisolated func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        Task { @MainActor in
            self.model?.playing = false
            guard !self.isExporting, let model = self.model else {
                self.ready = false; self.loadError = "The preview engine stopped (memory). Reopen the project."
                return
            }
            // Reload the composition at the same playhead (now if the app is on screen, else when it comes back).
            if UIApplication.shared.applicationState == .active {
                let frame = model.playheadFrame
                await self.open(model)
                if self.ready, frame > 0 { self.scrub(to: frame) }
            } else {
                self.processGone = true
            }
        }
    }

    // MARK: export

    func export(to url: URL, progress: @escaping (Double) -> Void) async throws {
        guard let model else { throw EditError.invalid("no project") }
        await flushDocument()
        isExporting = true
        _ = try? await js("window.__iosExporting = true")
        defer { isExporting = false; Task { _ = try? await self.js("window.__iosExporting = false") } }
        let frames = model.totalFrames, fps = model.fps
        let (width, height) = model.exportSize
        let segDir = FileManager.default.temporaryDirectory.appendingPathComponent("export-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: segDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: segDir) }
        _ = try await js("window.__wk.pause(); return true")

        let snap = WKSnapshotConfiguration()
        snap.rect = webView.bounds
        snap.snapshotWidth = NSNumber(value: Double(width) / Double(webView.window?.screen.scale ?? 3))
        snap.afterScreenUpdates = true

        var finished: [URL] = []
        var f = 0, segIndex = 0, restarts = 0
        // WebKit stops drawing while the page is hidden (locked screen, iPhone Mirroring); snapshots
        // then come back black. Never write those: wait until the page is visible again.
        var pageHidden = ((try? await js("return document.hidden")) as? Bool) ?? false
        defer { exportWaiting = false }
        while f < frames {
            while resignedActive {
                exportWaiting = true
                try await Task.sleep(for: .milliseconds(300))
                try Task.checkCancellation()
                pageHidden = ((try? await js("return document.hidden")) as? Bool) ?? false
            }
            exportWaiting = false
            let segURL = segDir.appendingPathComponent(String(format: "seg-%04d.mp4", segIndex))
            let writer = try AVAssetWriter(outputURL: segURL, fileType: .mp4)
            let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
                AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
                AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 10_000_000, AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel],
                AVVideoColorPropertiesKey: [AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2, AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                                            AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2],
            ])
            input.expectsMediaDataInRealTime = false
            let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height,
            ])
            writer.add(input)
            writer.startWriting()
            writer.startSession(atSourceTime: .zero)
            let first = f
            var failed = false
            while f < frames && f - first < 300 && !resignedActive {
                try Task.checkCancellation()
                pageHidden = ((try await js("await window.__wk.seek(\(f)); return document.hidden")) as? Bool) ?? false
                // WebKit snapshots are black while the page is hidden (locked screen, iPhone Mirroring);
                // drawing the view hierarchy still captures what was composited.
                let image: UIImage
                if pageHidden, let drawn = drawFrame(width: width) { image = drawn }
                else { image = try await webView.takeSnapshot(configuration: snap) }
                guard let cg = image.cgImage else { throw EditError.invalid("snapshot failed at frame \(f)") }
                if f % 10 == 0 { exportPreview = image.preparingThumbnail(of: CGSize(width: image.size.width / 3, height: image.size.height / 3)) ?? image }
                if resignedActive { break }
                var buffer: CVPixelBuffer?
                if let pool = adaptor.pixelBufferPool { CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer) }
                guard let buffer else { failed = true; break }
                CVPixelBufferLockBaseAddress(buffer, [])
                let ctx = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: width, height: height, bitsPerComponent: 8,
                                    bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                    bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
                ctx.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
                CVPixelBufferUnlockBaseAddress(buffer, [])
                while !input.isReadyForMoreMediaData && writer.status == .writing { try await Task.sleep(for: .milliseconds(2)) }
                if writer.status != .writing || !adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(f - first), timescale: CMTimeScale(fps))) { failed = true; break }
                f += 1
                if f % 15 == 0 { progress(Double(f) / Double(frames) * 0.95) }
            }
            if failed || f == first {
                writer.cancelWriting(); try? FileManager.default.removeItem(at: segURL)
                f = first
                if failed { restarts += 1; if restarts > 6 { throw EditError.invalid("The video encoder kept failing.") } }
                continue
            }
            input.markAsFinished()
            await writer.finishWriting()
            if writer.status != .completed { f = first; restarts += 1; continue }
            finished.append(segURL); segIndex += 1
        }
        // Join segments (no re-encode) with the project's audio.
        let comp = AVMutableComposition()
        let vTrack = comp.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid)!
        var cursor = CMTime.zero
        for seg in finished {
            let asset = AVURLAsset(url: seg)
            guard let v = try await asset.loadTracks(withMediaType: .video).first else { continue }
            let d = try await asset.load(.duration)
            try vTrack.insertTimeRange(CMTimeRange(start: .zero, duration: d), of: v, at: cursor)
            cursor = cursor + d
        }
        try? FileManager.default.removeItem(at: url)
        if let audio = try await buildAudio(seconds: Double(frames) / fps) {
            let (audioComp, mix) = audio
            let m4a = segDir.appendingPathComponent("audio.m4a")
            guard let audioSession = AVAssetExportSession(asset: audioComp, presetName: AVAssetExportPresetAppleM4A) else { throw EditError.invalid("no audio session") }
            audioSession.audioMix = mix
            audioSession.timeRange = CMTimeRange(start: .zero, duration: cursor)
            try await audioSession.export(to: m4a, as: .m4a)
            let audioAsset = AVURLAsset(url: m4a)
            if let a = try await audioAsset.loadTracks(withMediaType: .audio).first {
                try comp.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)!
                    .insertTimeRange(CMTimeRange(start: .zero, duration: min(cursor, try await audioAsset.load(.duration))), of: a, at: .zero)
            }
        }
        guard let mux = AVAssetExportSession(asset: comp, presetName: AVAssetExportPresetPassthrough) else { throw EditError.invalid("no export session") }
        try await mux.export(to: url, as: .mp4)
        progress(1)
    }

    /// Native mix of clip audio and audio items (volume, fades, loop), the same model as the desktop timeline.
    private func buildAudio(seconds: Double) async throws -> (AVMutableComposition, AVMutableAudioMix)? {
        guard let model else { return nil }
        let comp = AVMutableComposition()
        let es = model.state
        var params: [AVMutableAudioMixInputParameters] = []
        let scale: CMTimeScale = 48_000
        for (group, isMedia) in [("mediaData", true), ("audioData", false)] {
            let files = Dictionary(uniqueKeysWithValues: (es[group]?["files"]?.arrayValue ?? []).compactMap { f in f["id"]?.string.map { ($0, f) } })
            for item in es[group]?["items"]?.arrayValue ?? [] {
                if isMedia && item["type"]?.string != "video" { continue }
                if item["muted"]?.boolValue == true { continue }
                guard let rel = files[item["fileId"]?.string ?? ""]?["projectRelativePath"]?.string else { continue }
                let asset = AVURLAsset(url: model.dir.appendingPathComponent(rel))
                guard let src = try await asset.loadTracks(withMediaType: .audio).first else { continue }
                let assetDuration = try await asset.load(.duration).seconds
                let start = item["startTime"]?.number ?? 0, end = min(item["endTime"]?.number ?? seconds, seconds)
                guard end > start else { continue }
                let srcStart = item["sourceStartTime"]?.number ?? 0
                let track = comp.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)!
                var at = start
                repeat {
                    let length = min(end - at, assetDuration - srcStart)
                    guard length > 0.001 else { break }
                    try track.insertTimeRange(CMTimeRange(start: CMTime(seconds: srcStart, preferredTimescale: scale), duration: CMTime(seconds: length, preferredTimescale: scale)),
                                              of: src, at: CMTime(seconds: at, preferredTimescale: scale))
                    at += length
                } while item["loop"]?.boolValue == true && at < end - 0.001
                let p = AVMutableAudioMixInputParameters(track: track)
                let volume = Float(item["volume"]?.number ?? 1)
                p.setVolume(volume, at: .zero)
                if let fi = item["fadeIn"]?.number, fi > 0 { p.setVolumeRamp(fromStartVolume: 0, toEndVolume: volume, timeRange: CMTimeRange(start: CMTime(seconds: start, preferredTimescale: scale), duration: CMTime(seconds: fi, preferredTimescale: scale))) }
                if let fo = item["fadeOut"]?.number, fo > 0 { p.setVolumeRamp(fromStartVolume: volume, toEndVolume: 0, timeRange: CMTimeRange(start: CMTime(seconds: end - fo, preferredTimescale: scale), duration: CMTime(seconds: fo, preferredTimescale: scale))) }
                params.append(p)
            }
        }
        guard !params.isEmpty else { return nil }
        let mix = AVMutableAudioMix(); mix.inputParameters = params
        return (comp, mix)
    }

    /// Nonisolated: Photos runs the change block on its own queue.
    nonisolated static func saveToPhotos(_ url: URL) async throws {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else { throw EditError.invalid("Allow Photos access to save the video.") }
        try await PHPhotoLibrary.shared().performChanges { @Sendable in _ = PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url) }
    }
}

/// The WebView keeps a fixed point size (page zoom ≥ WebKit's 0.25 minimum) and is only scaled for display.
final class ScaledHost: UIView {
    let webView: WKWebView
    var pageSize: CGSize { didSet { setNeedsLayout() } }
    init(webView: WKWebView, pageSize: CGSize) { self.webView = webView; self.pageSize = pageSize; super.init(frame: .zero); clipsToBounds = true; addSubview(webView) }
    required init?(coder: NSCoder) { fatalError() }
    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil, webView.superview !== self { addSubview(webView); setNeedsLayout() }
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        guard webView.superview === self else { return }
        webView.transform = .identity
        webView.frame = CGRect(origin: .zero, size: pageSize)
        let s = min(bounds.width / pageSize.width, bounds.height / pageSize.height)
        webView.transform = CGAffineTransform(scaleX: s, y: s)
        webView.center = CGPoint(x: bounds.midX, y: bounds.midY)
    }
}

struct PreviewView: UIViewRepresentable {
    @ObservedObject var engine: WebEngine
    func makeUIView(context: Context) -> ScaledHost { ScaledHost(webView: engine.webView, pageSize: engine.pageSize) }
    func updateUIView(_ view: ScaledHost, context: Context) {
        view.pageSize = engine.pageSize
        // One WebView is shared by the editor and the full-screen preview: take it back if another host has it.
        if view.webView.superview !== view { view.addSubview(view.webView); view.setNeedsLayout() }
    }
}
