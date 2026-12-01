import AVFoundation
import Foundation
import SubclipComposition
import Vision

/// Text that is already part of the video pictures: burned-in captions, titles, lower thirds.
/// Found with Apple Vision on the clips' source files (never on rendered frames, which would
/// include our own captions), so new captions and text can stay clear of it.
@MainActor
enum BurnedText {
    /// `t` is the timeline time; `rect` is in canvas units (0…1, top-left origin).
    struct Hit { let t: Double; let rect: CGRect; let text: String }

    struct Scan { let hits: [Hit]; let samples: Int }

    private static var cache: [String: Scan] = [:]

    /// Samples every video clip on the timeline about every `step` seconds (at most 24 frames a clip).
    static func scan(_ m: EditorModel, step: Double = 2) async -> Scan {
        let files = m.state["mediaData"]?["files"]?.arrayValue ?? []
        let videos = m.items("mediaData").filter { $0["type"]?.string != "image" }
        let key = m.dir.lastPathComponent + "|" + videos.map { "\($0["id"]?.string ?? "")@\($0["startTime"]?.number ?? 0)-\($0["endTime"]?.number ?? 0)" }.joined(separator: ",")
        if let hit = cache[key] { return hit }
        var out: [Hit] = []
        var samples = 0
        let canvas = m.canvas
        for item in videos {
            guard let file = files.first(where: { $0["id"]?.string == item["fileId"]?.string }),
                  let path = file["projectRelativePath"]?.string else { continue }
            let url = m.dir.appendingPathComponent(path)
            guard FileManager.default.fileExists(atPath: url.path) else { continue }
            let start = item["startTime"]?.number ?? 0, end = item["endTime"]?.number ?? 0
            let rate = item["playbackRate"]?.number ?? 1, srcStart = item["sourceStartTime"]?.number ?? 0
            guard end > start else { continue }
            let n = min(24, max(1, Int(((end - start) / step).rounded(.up))))
            samples += n
            let times = (0..<n).map { start + (Double($0) + 0.5) * (end - start) / Double(n) }
            let found = await Task.detached(priority: .userInitiated) { () -> [Hit] in
                let asset = AVURLAsset(url: url)
                let gen = AVAssetImageGenerator(asset: asset)
                gen.appliesPreferredTrackTransform = true
                gen.maximumSize = CGSize(width: 720, height: 720)
                gen.requestedTimeToleranceBefore = CMTime(seconds: 0.2, preferredTimescale: 600)
                gen.requestedTimeToleranceAfter = CMTime(seconds: 0.2, preferredTimescale: 600)
                var hits: [Hit] = []
                for t in times {
                    let src = srcStart + (t - start) * rate
                    guard let cg = try? await gen.image(at: CMTime(seconds: src, preferredTimescale: 600)).image else { continue }
                    let req = VNRecognizeTextRequest()
                    req.recognitionLevel = .fast
                    req.usesLanguageCorrection = false
                    req.minimumTextHeight = 0.02
                    try? VNImageRequestHandler(cgImage: cg).perform([req])
                    // Where the picture sits on the canvas (fitted and centred, the player's default).
                    let iw = Double(cg.width), ih = Double(cg.height)
                    let scale = min(canvas.width / iw, canvas.height / ih)
                    let fw = iw * scale / canvas.width, fh = ih * scale / canvas.height
                    let ox = (1 - fw) / 2, oy = (1 - fh) / 2
                    for o in req.results ?? [] {
                        guard let c = o.topCandidates(1).first, c.confidence >= 0.4, c.string.count >= 2 else { continue }
                        let b = o.boundingBox
                        let r = CGRect(x: ox + b.minX * fw, y: oy + (1 - b.maxY) * fh, width: b.width * fw, height: b.height * fh)
                        hits.append(Hit(t: t, rect: r, text: c.string))
                    }
                }
                return hits
            }.value
            out += found
        }
        let result = Scan(hits: out, samples: samples)
        if cache.count > 40 { cache.removeAll() }
        cache[key] = result
        return result
    }

    /// Hits shown at timeline time `t` (the nearest sample of each clip, within `step`).
    static func at(_ hits: [Hit], _ t: Double, step: Double = 2) -> [Hit] {
        hits.filter { abs($0.t - t) <= step * 0.75 }
    }

    /// Caption centre (percent of height) that keeps a band of `halfHeight` clear of the burned-in text.
    /// Returns nil when there is no burned-in text worth avoiding.
    static func clearCaptionY(_ hits: [Hit], samples: Int, preferred: Double, halfHeight: Double) -> (y: Double, textY: Double)? {
        // Only care about text that keeps coming back (captions, a title), not one stray sign in the background.
        let times = Set(hits.map(\.t))
        guard samples > 0, Double(times.count) / Double(samples) >= 0.25 else { return nil }
        let textY = hits.map { $0.rect.midY }.sorted()[hits.count / 2] * 100
        let candidates = [preferred, 80, 84, 64, 58, 30, 22]
        func clashes(_ y: Double) -> Int {
            let band = (y / 100 - halfHeight)...(y / 100 + halfHeight)
            return hits.filter { band.overlaps(Double($0.rect.minY)...Double($0.rect.maxY)) }.count
        }
        let best = candidates.min { clashes($0) < clashes($1) } ?? preferred
        return clashes(preferred) == 0 ? nil : (best, textY)
    }
}
