import AVFoundation
import Foundation
import Speech
import SubclipComposition
import UIKit

/// On-device transcription of every clip with sound, with word timings on the project timeline (copied from the AI Editor;
/// Viral Captions adds the spoken-language choice and drops the AI-agent storyboard tools).
@MainActor
enum MediaInsight {
    struct Word: Codable { let w: String; let s: Double; let e: Double }

    /// How far the running transcription got (0...1), for the progress card. Set by AppState while it transcribes.
    static var progress: ((Double) -> Void)?

    // MARK: transcription

    /// Transcript of one source file (seconds in the file), cached in the project's transcripts/ folder.
    /// With `cloud`, the sound is transcribed by subclip.app instead (cached separately from the on-device transcript).
    static func transcribeFile(_ m: EditorModel, fileId: String, path: String, language: String = "auto", cloud: CloudTranscriber? = nil) async throws -> [Word] {
        let cacheDir = m.dir.appendingPathComponent("transcripts")
        let cache = cacheDir.appendingPathComponent(cloud == nil ? "\(fileId).\(language).v4.json" : "\(fileId).\(language).cloud.v1.json")
        if let data = try? Data(contentsOf: cache), let words = try? JSONDecoder().decode([Word].self, from: data) { return words }
        if let cloud {
            let words = try await cloud.transcribe(m.dir.appendingPathComponent(path), language: language)
            try? FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
            if let data = try? JSONEncoder().encode(words) { try? data.write(to: cache) }
            return words
        }
        let status = await speechAuthorization()
        guard status == .authorized else {
            throw EditError.invalid(status == .notDetermined
                ? "Speech recognition permission wasn't answered. Try again and allow it, or transcribe in the cloud."
                : "Speech recognition is off for Viral Captions. Turn it on in Settings > Privacy & Security > Speech Recognition, or transcribe in the cloud.")
        }
        let source = m.dir.appendingPathComponent(path)
        // Speech reads plain audio files most reliably: pull the sound out of videos first.
        let audioURL = FileManager.default.temporaryDirectory.appendingPathComponent("tx-\(fileId)-\(UUID().uuidString.prefix(6)).m4a")
        let asset = AVURLAsset(url: source)
        guard try await !asset.loadTracks(withMediaType: .audio).isEmpty else { return [] }
        let duration = try await asset.load(.duration).seconds
        progress?(0.02)
        guard let export = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A) else { throw EditError.invalid("Could not read the sound of this video.") }
        defer { try? FileManager.default.removeItem(at: audioURL) }
        do { try await export.export(to: audioURL, as: .m4a) }
        catch is CancellationError { throw CancellationError() }
        catch { throw EditError.invalid("Could not read the sound of this video (\(error.localizedDescription)).") }
        try Task.checkCancellation()
        progress?(0.08)
        let words = try await recognize(audioURL, duration: duration, language: language)
        try? FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(words) { try? data.write(to: cache) }
        return words
    }

    /// Asks for speech permission once; later calls return the saved answer right away.
    private static func speechAuthorization() async -> SFSpeechRecognizerAuthorizationStatus {
        let now = SFSpeechRecognizer.authorizationStatus()
        if now != .notDetermined { return now }
        return await withCheckedContinuation { c in SFSpeechRecognizer.requestAuthorization { @Sendable s in c.resume(returning: s) } }
    }

    /// The recognizer for a spoken language ("auto" = this iPhone's language). Viral Captions: the language is picked by the user.
    static func recognizer(for language: String) -> SFSpeechRecognizer? {
        if language == "auto" || language.isEmpty { return SFSpeechRecognizer(locale: Locale.current) ?? SFSpeechRecognizer(locale: Locale(identifier: "en-US")) }
        // A bare language code ("es") picks the first locale Speech supports for it ("es-ES").
        let supported = SFSpeechRecognizer.supportedLocales()
        if let exact = supported.first(where: { $0.identifier.replacingOccurrences(of: "_", with: "-").lowercased() == language.lowercased() }) { return SFSpeechRecognizer(locale: exact) }
        let regional = Locale.current.region.map { "\(language)-\($0.identifier)".lowercased() }
        let matches = supported.filter { $0.language.languageCode?.identifier == language }
        if let r = regional, let m = matches.first(where: { $0.identifier.replacingOccurrences(of: "_", with: "-").lowercased() == r }) { return SFSpeechRecognizer(locale: m) }
        return matches.sorted { $0.identifier < $1.identifier }.first.flatMap { SFSpeechRecognizer(locale: $0) }
    }

    /// True when this iPhone can turn speech in `language` into text.
    static func supports(_ language: String) -> Bool { recognizer(for: language) != nil }

    /// Speech to words with a hard end: it always returns or throws. The time limit scales with the length of the sound,
    /// and a recognizer that goes quiet (no result at all for a while) is stopped too.
    private static func recognize(_ url: URL, duration: Double = 0, language: String = "auto") async throws -> [Word] {
        guard let rec = recognizer(for: language) else {
            throw EditError.invalid("This iPhone can't transcribe \(LanguageOption.name(language)). Pick another spoken language, or transcribe in the cloud.")
        }
        guard rec.isAvailable else { throw EditError.invalid("Speech recognition is not available right now (it may need a connection, or Siri & Dictation is off). Try again, or transcribe in the cloud.") }
        let req = SFSpeechURLRecognitionRequest(url: url)
        // Partial results drive the progress bar (how far into the sound the recognizer is).
        req.shouldReportPartialResults = true
        req.addsPunctuation = true
        // Apple's server model is clearly better on noisy footage but takes at most about a minute of audio;
        // longer files (or no network) use the on-device model.
        if rec.supportsOnDeviceRecognition && (duration == 0 || duration > 55) { req.requiresOnDeviceRecognition = true }
        // The recognizer is kept alive by the box: a recognizer that is released mid-task can stop calling back.
        final class Box: @unchecked Sendable { var words: [Word] = []; var done = false; var task: SFSpeechRecognitionTask?; var rec: SFSpeechRecognizer?; var lastHeard = Date(); var cancel: (@Sendable () -> Void)? }
        let box = Box()
        box.rec = rec
        let limit = 45 + max(duration, 10) * 2      // 46 s of sound: about 2 min 15 s at most
        let quiet = 40.0                             // no result at all for this long: give up
        try Task.checkCancellation()
        let timedOut = EditError.invalid("Transcribing on this iPhone didn't finish. Try again, or transcribe in the cloud.")
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (c: CheckedContinuation<[Word], Error>) in
                let finish: @Sendable (Result<[Word], Error>) -> Void = { r in
                    DispatchQueue.main.async {
                        guard !box.done else { return }
                        box.done = true
                        box.task?.cancel()
                        box.rec = nil
                        c.resume(with: r)
                    }
                }
                box.cancel = { finish(.failure(CancellationError())) }
                box.task = rec.recognitionTask(with: req) { result, error in
                    if let result {
                        let segs = result.bestTranscription.segments.map { Word(w: $0.substring, s: $0.timestamp, e: $0.timestamp + $0.duration) }
                        let final = result.isFinal
                        DispatchQueue.main.async {
                            box.lastHeard = Date()
                            if let end = segs.last?.e, duration > 0 { progress?(0.08 + 0.9 * min(1, end / duration)) }
                            // On-device recognition can deliver several final chunks after pauses; keep every segment once.
                            guard final else { return }
                            let known = Set(box.words.map { Int($0.s * 100) })
                            box.words += segs.filter { !known.contains(Int($0.s * 100)) }
                            box.words.sort { $0.s < $1.s }
                        }
                    }
                    if let error {
                        // "No speech detected" (music, ambience) is an empty transcript, not a failure.
                        let ns = error as NSError
                        let silent = ns.code == 1110 || ns.code == 203 || ns.localizedDescription.lowercased().contains("no speech")
                        DispatchQueue.main.async {
                            if box.words.isEmpty && !silent {
                                let why = ns.code == 1101 || ns.code == 1107 ? "The speech model for this language isn't on this iPhone yet." : ns.localizedDescription
                                finish(.failure(EditError.invalid("Couldn't transcribe on this iPhone. \(why)")))
                            } else { finish(.success(box.words)) }
                        }
                    }
                }
                let started = Date()
                Task { @MainActor in
                    while !box.done {
                        try? await Task.sleep(for: .milliseconds(500))
                        if box.done { break }
                        // The last result is delivered on another queue: give it a moment to land before returning.
                        if let t = box.task, t.state == .completed { try? await Task.sleep(for: .milliseconds(800)); finish(.success(box.words)); break }
                        if let t = box.task, t.state == .canceling { try? await Task.sleep(for: .milliseconds(800)); finish(box.words.isEmpty ? .failure(timedOut) : .success(box.words)); break }
                        let over = Date().timeIntervalSince(started) > limit, silent = Date().timeIntervalSince(box.lastHeard) > quiet
                        if over || silent {
                            box.task?.finish()
                            try? await Task.sleep(for: .seconds(2))
                            finish(box.words.isEmpty ? .failure(timedOut) : .success(box.words))
                            break
                        }
                    }
                }
            }
        } onCancel: {
            DispatchQueue.main.async { box.cancel?() }
        }
    }

    /// Words of every audible clip placed on the project timeline, plus sentences split at pauses.
    static func transcript(_ m: EditorModel, only id: String? = nil, language: String = "auto", cloud: CloudTranscriber? = nil) async throws -> JSON {
        var placed: [(w: String, s: Double, e: Double, clip: String)] = []
        var clips: [JSON] = []
        for lane in ["mediaData", "audioData"] {
            let files = m.state[lane]?["files"]?.arrayValue ?? []
            for item in m.items(lane) {
                guard let cid = item["id"]?.string, id == nil || id == cid, item["muted"]?.boolValue != true, item["type"]?.string != "image" else { continue }
                guard let file = files.first(where: { $0["id"]?.string == item["fileId"]?.string }), let fid = file["id"]?.string,
                      let path = file["projectRelativePath"]?.string else { continue }
                let words: [Word]
                do { words = try await transcribeFile(m, fileId: fid, path: path, language: language, cloud: cloud) }
                catch let e as CloudTranscriber.Failure { throw e }   // account problems (credits, sign-in) stop the whole run
                catch is CancellationError { throw CancellationError() }
                catch { clips.append(obj(("id", str(cid)), ("name", str(EditorModel.label(item))), ("error", str(error.localizedDescription)))); continue }
                let start = item["startTime"]?.number ?? 0, end = item["endTime"]?.number ?? 0
                let rate = item["playbackRate"]?.number ?? 1
                let srcStart = item["sourceStartTime"]?.number ?? 0
                let srcEnd = item["sourceEndTime"]?.number ?? (srcStart + (end - start) * rate)
                var n = 0
                for w in words where w.s >= srcStart - 0.05 && w.s < srcEnd {
                    let t = start + (w.s - srcStart) / rate
                    guard t < end else { continue }
                    placed.append((w.w, t, min(end, start + (w.e - srcStart) / rate), cid)); n += 1
                }
                clips.append(obj(("id", str(cid)), ("name", str(EditorModel.label(item))), ("lane", str(lane)), ("words", num(Double(n)))))
            }
        }
        placed.sort { $0.s < $1.s }
        let r2 = { (d: Double) in (d * 100).rounded() / 100 }
        var sentences: [JSON] = []
        var cur: [(w: String, s: Double, e: Double, clip: String)] = []
        func flush() {
            guard let a = cur.first, let b = cur.last else { return }
            sentences.append(obj(("start", num(r2(a.s))), ("end", num(r2(b.e))), ("text", str(cur.map(\.w).joined(separator: " ")))))
            cur = []
        }
        for w in placed {
            if let last = cur.last, w.s - last.e > 0.6 || cur.count >= 14 || last.w.hasSuffix(".") || last.w.hasSuffix("?") || last.w.hasSuffix("!") || w.clip != last.clip { flush() }
            cur.append(w)
        }
        flush()
        return obj(("clips", .array(clips)), ("text", str(placed.map(\.w).joined(separator: " "))),
                   ("sentences", .array(sentences)),
                   ("words", .array(placed.map { obj(("w", str($0.w)), ("s", num(r2($0.s))), ("e", num(r2($0.e)))) })),
                   ("note", str(placed.isEmpty ? "No speech found in the clips with sound." : "Times are project timeline seconds. Use them for captions, cuts (remove pauses and filler words) and the storyboard.")))
    }

}
