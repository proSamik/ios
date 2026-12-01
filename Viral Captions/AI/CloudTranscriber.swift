import AVFoundation
import Foundation

/// Cloud transcription: the sound of a clip goes to subclip.app (POST /api/remotion/transcribe, OpenAI Whisper, direct
/// mode) and comes back as word timings in the same shape as the on-device path (MediaInsight.Word, seconds in the file),
/// so MediaInsight.transcript and Captions.add work unchanged. Billed in credits on the signed-in account
/// (1 credit per minute, calculateTranscriptionCredits on the server). No clientSource is sent: that field marks the free
/// Dynamic Captions web uploads and must not be used here.
@MainActor
struct CloudTranscriber {
    let auth: BetterAuthStore

    static let endpoint = URL(string: "https://www.subclip.app/api/remotion/transcribe")!
    /// The route refuses audio over 24 MB (413).
    static let maxUploadBytes = 24 * 1024 * 1024
    /// Mono AAC at 32 kbps is about 0.24 MB a minute, so 24 MB covers about 100 minutes of speech.
    nonisolated static let audioBitRate = 32_000
    nonisolated static let audioSampleRate = 16_000.0

    enum Failure: LocalizedError, Equatable {
        case signedOut
        case noCredits(String?)
        case tooLong
        case server(String)
        var errorDescription: String? {
            switch self {
            case .signedOut: "Sign in again to transcribe in the cloud."
            case .noCredits: "Not enough credits to transcribe this video in the cloud. Get a pass for more credits, or switch Transcribe on to This iPhone in Settings (free)."
            case .tooLong: "This video is too long to transcribe in the cloud. Switch Transcribe on to This iPhone in Settings, or trim the video."
            case .server(let m): m
            }
        }
    }

    // MARK: credits

    /// Credits the server charges for this many seconds (calculateTranscriptionCredits: minutes rounded to 2 decimals).
    static func credits(seconds: Double) -> Double {
        let s = seconds.isFinite ? max(0, seconds) : 0
        return ((s / 60) * 100).rounded() / 100
    }

    /// "about 1 credit", "about 2.5 credits" (one decimal, at least 0.1).
    static func creditsText(seconds: Double) -> String {
        let c = max(0.1, (credits(seconds: seconds) * 10).rounded() / 10)
        if c == 1 { return "about 1 credit" }
        let n = c == c.rounded() ? String(Int(c)) : String(format: "%.1f", c)
        return "about \(n) credits"
    }

    // MARK: language

    /// The app's language ids are Whisper's codes already (same list as Viral Captions 1.x and subclip.app's
    /// WHISPER_LANGUAGE_OPTIONS). "auto" lets Whisper detect the language; a regional id ("pt-BR") is cut to its
    /// language; anything unknown goes as "auto" (the server also retries unsupported codes with auto-detect).
    static func whisperLanguage(_ id: String) -> String {
        let code = id.lowercased().split(whereSeparator: { $0 == "-" || $0 == "_" }).first.map(String.init) ?? ""
        if code.isEmpty || code == "auto" { return "auto" }
        switch code {
        case "iw": return "he"
        case "jv": return "jw"
        case "nb": return "no"
        case "fil": return "tl"
        default: break
        }
        return LanguageOption.find(code) != nil ? code : "auto"
    }

    // MARK: transcription

    /// Words spoken in `source` (seconds in the file). Empty when the file has no sound.
    func transcribe(_ source: URL, language: String) async throws -> [MediaInsight.Word] {
        let asset = AVURLAsset(url: source)
        guard try await !asset.loadTracks(withMediaType: .audio).isEmpty else { return [] }
        let duration = try await asset.load(.duration).seconds
        let audio = FileManager.default.temporaryDirectory.appendingPathComponent("cloud-tx-\(UUID().uuidString).m4a")
        defer { try? FileManager.default.removeItem(at: audio) }
        try await Self.extractAudio(asset, to: audio)
        let size = (try? audio.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        guard size > 0 else { throw Failure.server("Could not read the sound of this video.") }
        guard size <= Self.maxUploadBytes else { throw Failure.tooLong }
        return try await upload(audio, durationSeconds: duration, language: Self.whisperLanguage(language))
    }

    private func upload(_ audio: URL, durationSeconds: Double, language: String) async throws -> [MediaInsight.Word] {
        guard let session = auth.session else { throw Failure.signedOut }
        let boundary = "vc-\(UUID().uuidString)"
        var body = Data()
        func field(_ name: String, _ value: String) {
            body.append("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n".data(using: .utf8)!)
        }
        field("language", language)
        field("estimatedDurationSeconds", String(format: "%.3f", max(0.1, durationSeconds)))
        field("direct", "true")
        body.append("--\(boundary)\r\nContent-Disposition: form-data; name=\"audio\"; filename=\"audio.m4a\"\r\nContent-Type: audio/mp4\r\n\r\n".data(using: .utf8)!)
        body.append(try Data(contentsOf: audio))
        body.append("\r\n--\(boundary)--\r\n".data(using: .utf8)!)

        var req = URLRequest(url: Self.endpoint, timeoutInterval: 300)
        req.httpMethod = "POST"
        req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("Bearer \(session.session.token)", forHTTPHeaderField: "Authorization")
        req.setValue("ios-app", forHTTPHeaderField: "X-Subclip-Client")
        let (data, resp): (Data, URLResponse)
        do { (data, resp) = try await URLSession.shared.upload(for: req, from: body) }
        catch { throw Failure.server("Couldn't reach subclip.app. Check your connection and try again.") }
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        let j = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        switch code {
        case 200..<300: break
        case 401: throw Failure.signedOut
        case 403 where j["error"] as? String == "FREE_TIER_QUOTA_EXCEEDED": throw Failure.noCredits(j["message"] as? String)
        case 413: throw Failure.tooLong
        case 429: throw Failure.server("Too many requests. Wait a moment and try again.")
        case 504: throw Failure.server("Cloud transcription took too long. Try again, or transcribe on this iPhone.")
        default: throw Failure.server((j["message"] as? String) ?? (j["error"] as? String).map { "Cloud transcription failed. \($0)" } ?? "Cloud transcription failed (\(code)).")
        }
        guard let payload = j["data"] as? [String: Any] else { throw Failure.server("Cloud transcription returned no transcript.") }
        return Self.words(from: payload)
    }

    /// Word timings from the response. Uses top-level `words` when present, else each segment's `words`; a segment
    /// without word timings (Whisper's direct response nests them at the top level, which the route may not forward)
    /// has its text spread over the segment by word length.
    nonisolated static func words(from payload: [String: Any]) -> [MediaInsight.Word] {
        func d(_ v: Any?) -> Double? { (v as? NSNumber)?.doubleValue ?? (v as? String).flatMap(Double.init) }
        func parse(_ list: [[String: Any]]) -> [MediaInsight.Word] {
            list.compactMap { w in
                guard let text = (w["word"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty,
                      let s = d(w["start"]), let e = d(w["end"]) else { return nil }
                return MediaInsight.Word(w: text, s: s, e: max(s, e))
            }
        }
        if let top = payload["words"] as? [[String: Any]], case let words = parse(top), !words.isEmpty { return words.sorted { $0.s < $1.s } }
        var out: [MediaInsight.Word] = []
        for seg in payload["segments"] as? [[String: Any]] ?? [] {
            let timed = parse(seg["words"] as? [[String: Any]] ?? [])
            if !timed.isEmpty { out += timed; continue }
            guard let s = d(seg["start"]), let e = d(seg["end"]), e > s else { continue }
            let tokens = ((seg["text"] as? String) ?? "").split(whereSeparator: \.isWhitespace).map(String.init)
            guard !tokens.isEmpty else { continue }
            let total = Double(tokens.reduce(0) { $0 + $1.count + 1 })
            var t = s
            for tok in tokens {
                let len = (e - s) * Double(tok.count + 1) / total
                out.append(MediaInsight.Word(w: tok, s: t, e: t + len * 0.92))
                t += len
            }
        }
        return out.sorted { $0.s < $1.s }
    }

    // MARK: audio

    /// Mono 16 kHz AAC at 32 kbps (speech stays clear for Whisper and long videos fit the 24 MB limit). Falls back to
    /// the Apple M4A preset if the low-bitrate writer can't be set up.
    static func extractAudio(_ asset: AVURLAsset, to url: URL) async throws {
        try? FileManager.default.removeItem(at: url)
        do {
            try await lowBitrate(asset, to: url)
        } catch {
            try? FileManager.default.removeItem(at: url)
            guard let export = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A) else {
                throw Failure.server("Could not read the sound of this video.")
            }
            try await export.export(to: url, as: .m4a)
        }
    }

    nonisolated private static func lowBitrate(_ asset: AVURLAsset, to url: URL) async throws {
        let tracks = try await asset.loadTracks(withMediaType: .audio)
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderAudioMixOutput(audioTracks: tracks, audioSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: audioSampleRate, AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false,
        ])
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else { throw Failure.server("Could not read the sound of this video.") }
        reader.add(output)
        let writer = try AVAssetWriter(outputURL: url, fileType: .m4a)
        let input = AVAssetWriterInput(mediaType: .audio, outputSettings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: audioSampleRate, AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: audioBitRate,
        ])
        input.expectsMediaDataInRealTime = false
        guard writer.canAdd(input) else { throw Failure.server("Could not prepare the sound of this video.") }
        writer.add(input)
        guard reader.startReading(), writer.startWriting() else {
            throw reader.error ?? writer.error ?? Failure.server("Could not read the sound of this video.")
        }
        writer.startSession(atSourceTime: .zero)
        final class Pump: @unchecked Sendable {
            let reader: AVAssetReader, output: AVAssetReaderAudioMixOutput, input: AVAssetWriterInput
            init(_ r: AVAssetReader, _ o: AVAssetReaderAudioMixOutput, _ i: AVAssetWriterInput) { reader = r; output = o; input = i }
        }
        let pump = Pump(reader, output, input)
        let queue = DispatchQueue(label: "vc.cloud-audio")
        let ok: Bool = await withCheckedContinuation { c in
            pump.input.requestMediaDataWhenReady(on: queue) {
                while pump.input.isReadyForMoreMediaData {
                    if let buffer = pump.output.copyNextSampleBuffer() {
                        if !pump.input.append(buffer) { pump.reader.cancelReading(); pump.input.markAsFinished(); c.resume(returning: false); return }
                    } else {
                        pump.input.markAsFinished()
                        c.resume(returning: pump.reader.status == .completed)
                        return
                    }
                }
            }
        }
        guard ok else { writer.cancelWriting(); throw reader.error ?? writer.error ?? Failure.server("Could not prepare the sound of this video.") }
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? Failure.server("Could not prepare the sound of this video.") }
    }
}
