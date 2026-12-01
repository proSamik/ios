// Native render spike: renders a Subclip composition (media + text + word
// captions) with AVFoundation + Core Animation only — no browser, no Remotion.
//
// usage: native-render <bundle.subclip> <out.mp4> [fontDir]
import AVFoundation
import CoreText
import Foundation
import QuartzCore
import SubclipComposition

#if canImport(AppKit)
import AppKit
typealias PlatformColor = NSColor
#else
import UIKit
typealias PlatformColor = UIColor
#endif

func cgColor(_ css: String, alpha: Double = 1) -> CGColor {
    var hex = css.trimmingCharacters(in: .whitespaces)
    if hex == "transparent" { return CGColor(red: 0, green: 0, blue: 0, alpha: 0) }
    if hex.hasPrefix("#") { hex.removeFirst() }
    let v = UInt64(hex.prefix(6), radix: 16) ?? 0
    var a = alpha
    if hex.count == 8, let aa = UInt64(hex.suffix(2), radix: 16) { a *= Double(aa) / 255 }
    return CGColor(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255, alpha: a)
}

let ctFontKey = NSAttributedString.Key(kCTFontAttributeName as String)
let ctColorKey = NSAttributedString.Key(kCTForegroundColorAttributeName as String)

func registerFonts(in dir: URL) {
    for name in ["inter-latin-700-normal.woff2", "inter-latin-800-normal.woff2"] {
        var error: Unmanaged<CFError>?
        if !CTFontManagerRegisterFontsForURL(dir.appendingPathComponent(name) as CFURL, .process, &error) {
            print("font register failed \(name): \(String(describing: error?.takeRetainedValue()))")
        }
    }
}

func interFont(size: CGFloat, weight: Int) -> CTFont {
    let attrs: [CFString: Any] = [
        kCTFontFamilyNameAttribute: "Inter",
        kCTFontTraitsAttribute: [kCTFontWeightTrait: weight >= 800 ? 0.56 : 0.4],
    ]
    return CTFontCreateWithFontDescriptor(CTFontDescriptorCreateWithAttributes(attrs as CFDictionary), size, nil)
}

/// A layer visible only during [start, end) on the composition timeline.
func showOnly(_ layer: CALayer, from start: Double, to end: Double, total: Double) {
    layer.opacity = 0
    let anim = CAKeyframeAnimation(keyPath: "opacity")
    // .discrete requires keyTimes.count == values.count + 1, ending at exactly 1.
    let s = max(0, start) / total, e = min(total, end) / total
    anim.values = [0, 1, 0]
    anim.keyTimes = [0, NSNumber(value: s), NSNumber(value: e), 1]
    anim.calculationMode = .discrete
    anim.duration = total
    anim.beginTime = AVCoreAnimationBeginTimeAtZero
    anim.isRemovedOnCompletion = false
    anim.fillMode = .both
    layer.add(anim, forKey: "visibility")
}

/// Text is laid out with Core Text and rasterized into the layer's contents
/// (CATextLayer does not draw reliably inside an offscreen AVFoundation export).
func textLayer(_ string: NSAttributedString, centerX: CGFloat, centerY: CGFloat, maxWidth: CGFloat) -> CALayer {
    let centered = NSMutableAttributedString(attributedString: string)
    var align = CTTextAlignment.center
    let para = withUnsafeBytes(of: &align) { ptr in
        CTParagraphStyleCreate([CTParagraphStyleSetting(spec: .alignment, valueSize: MemoryLayout<CTTextAlignment>.size, value: ptr.baseAddress!)], 1)
    }
    centered.addAttribute(NSAttributedString.Key(kCTParagraphStyleAttributeName as String), value: para, range: NSRange(location: 0, length: centered.length))
    let framesetter = CTFramesetterCreateWithAttributedString(centered)
    let fit = CTFramesetterSuggestFrameSizeWithConstraints(framesetter, CFRange(), nil, CGSize(width: maxWidth, height: .greatestFiniteMagnitude), nil)
    let w = Int(ceil(fit.width)) + 4, h = Int(ceil(fit.height)) + 2
    let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let frame = CTFramesetterCreateFrame(framesetter, CFRange(), CGPath(rect: CGRect(x: 0, y: 0, width: w, height: h), transform: nil), nil)
    CTFrameDraw(frame, ctx)
    let layer = CALayer()
    layer.contents = ctx.makeImage()
    layer.contentsScale = 1
    layer.frame = CGRect(x: centerX - CGFloat(w) / 2, y: centerY - CGFloat(h) / 2, width: CGFloat(w), height: CGFloat(h))
    return layer
}

@main
struct NativeRender {
    static func main() async throws {
        let args = CommandLine.arguments
        guard args.count >= 3 else { print("usage: native-render <bundle.subclip> <out.mp4> [fontDir]"); exit(2) }
        let bundleURL = URL(fileURLWithPath: args[1])
        let outURL = URL(fileURLWithPath: args[2])
        registerFonts(in: URL(fileURLWithPath: args.count > 3 ? args[3] : "/Volumes/Projects/prod_app/Subclip/Ai-video-editor/node_modules/@fontsource/inter/files"))

        let t0 = Date()
        let bundle = try SubclipBundle(url: bundleURL)
        let (doc, _) = try bundle.resolved()
        let c = Composition(document: doc)
        let W = CGFloat(c.width), H = CGFloat(c.height), unit = min(W, H)
        let total = c.durationSeconds
        let fps = Int32(c.fps.rounded())

        // ---- media timeline (AVMutableComposition) ----
        let comp = AVMutableComposition()
        let videoTrack = comp.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid)!
        let audioTrack = comp.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)!
        let layerInstruction = AVMutableVideoCompositionLayerInstruction(assetTrack: videoTrack)
        let filesById = Dictionary(uniqueKeysWithValues: c.mediaFiles.compactMap { f in f["id"]?.stringValue.map { ($0, f) } })

        for item in c.items(in: "mediaData") where item["type"]?.stringValue == "video" {
            guard let fileId = item["fileId"]?.stringValue, let rel = filesById[fileId]?["projectRelativePath"]?.stringValue else { continue }
            let asset = AVURLAsset(url: bundleURL.appendingPathComponent(rel))
            let srcStart = item["sourceStartTime"]?.doubleValue ?? 0
            let srcEnd = item["sourceEndTime"]?.doubleValue ?? (item["endTime"]?.doubleValue ?? 0)
            let at = item["startTime"]?.doubleValue ?? 0
            let range = CMTimeRange(start: CMTime(seconds: srcStart, preferredTimescale: 600), end: CMTime(seconds: srcEnd, preferredTimescale: 600))
            let insertAt = CMTime(seconds: at, preferredTimescale: 600)
            if let v = try await asset.loadTracks(withMediaType: .video).first {
                try videoTrack.insertTimeRange(range, of: v, at: insertAt)
                // Media geometry: top-left position + size in units of min(W,H), fit "contain".
                let natural = try await v.load(.naturalSize).applying(try await v.load(.preferredTransform))
                let boxX = CGFloat(item["position"]?["x"]?.doubleValue ?? 0) * unit
                let boxY = CGFloat(item["position"]?["y"]?.doubleValue ?? 0) * unit
                let boxW = CGFloat(item["size"]?["width"]?.doubleValue ?? 1) * unit
                let boxH = CGFloat(item["size"]?["height"]?.doubleValue ?? 1) * unit
                let s = min(boxW / abs(natural.width), boxH / abs(natural.height)) * CGFloat(item["scale"]?.doubleValue ?? 1)
                let dx = boxX + (boxW - abs(natural.width) * s) / 2, dy = boxY + (boxH - abs(natural.height) * s) / 2
                layerInstruction.setTransform(CGAffineTransform(scaleX: s, y: s).concatenating(.init(translationX: dx, y: dy)), at: insertAt)
            }
            if item["muted"]?.boolValue != true, let a = try await asset.loadTracks(withMediaType: .audio).first {
                try audioTrack.insertTimeRange(range, of: a, at: insertAt)
            }
        }

        let instruction = AVMutableVideoCompositionInstruction()
        instruction.timeRange = CMTimeRange(start: .zero, duration: CMTime(seconds: total, preferredTimescale: 600))
        instruction.backgroundColor = cgColor(c.backgroundColor)
        instruction.layerInstructions = [layerInstruction]

        // ---- overlays (Core Animation), top-left coordinates like CSS ----
        let parent = CALayer(); parent.frame = CGRect(x: 0, y: 0, width: W, height: H); parent.isGeometryFlipped = true
        let videoLayer = CALayer(); videoLayer.frame = parent.frame
        parent.addSublayer(videoLayer)

        // Captions (word pages). Style calibrated to what the desktop renders
        // for this project — the document does not state it explicitly.
        let capFont = interFont(size: 58, weight: 700)
        for page in c.captionPages {
            let str = NSAttributedString(string: page.text, attributes: [
                ctFontKey: capFont, ctColorKey: cgColor("#FFFFFF"),
            ])
            let layer = textLayer(str, centerX: W * 0.5, centerY: H * 0.786, maxWidth: W * 0.84)
            layer.shadowColor = cgColor("#000000"); layer.shadowOpacity = 0.6; layer.shadowRadius = 6; layer.shadowOffset = CGSize(width: 0, height: 2)
            showOnly(layer, from: page.startMs / 1000, to: (page.startMs + page.durationMs) / 1000, total: total)
            parent.addSublayer(layer)
        }

        // Text items: style.position = center in % of canvas; fontSize in px.
        for item in c.items(in: "customTextData") {
            guard let style = item["style"]?.objectValue, let text = item["text"]?.stringValue else { continue }
            let font = interFont(size: CGFloat(style["fontSize"]?.doubleValue ?? 48), weight: Int(style["fontWeight"]?.doubleValue ?? 700))
            let str = NSAttributedString(string: text, attributes: [ctFontKey: font, ctColorKey: cgColor(style["textColor"]?.stringValue ?? "#FFFFFF")])
            let layer = textLayer(str, centerX: W * CGFloat(style["position"]?["x"]?.doubleValue ?? 50) / 100,
                                  centerY: H * CGFloat(style["position"]?["y"]?.doubleValue ?? 50) / 100, maxWidth: W)
            layer.shadowColor = cgColor(style["shadowColor"]?.stringValue ?? "#000000")
            layer.shadowOpacity = Float((style["shadowColorOpacity"]?.doubleValue ?? 70) / 100)
            layer.shadowRadius = CGFloat(style["shadowBlur"]?.doubleValue ?? 4) / 2
            layer.shadowOffset = CGSize(width: style["shadowOffsetX"]?.doubleValue ?? 2, height: style["shadowOffsetY"]?.doubleValue ?? 2)
            showOnly(layer, from: item["startTime"]?.doubleValue ?? 0, to: item["endTime"]?.doubleValue ?? total, total: total)
            parent.addSublayer(layer)
        }

        let videoComposition = AVMutableVideoComposition()
        videoComposition.renderSize = CGSize(width: W, height: H)
        videoComposition.frameDuration = CMTime(value: 1, timescale: fps)
        videoComposition.instructions = [instruction]
        videoComposition.animationTool = AVVideoCompositionCoreAnimationTool(postProcessingAsVideoLayer: videoLayer, in: parent)
        let tBuild = Date()

        // ---- export ----
        try? FileManager.default.removeItem(at: outURL)
        guard let export = AVAssetExportSession(asset: comp, presetName: AVAssetExportPreset1920x1080) else { fatalError("no export session") }
        export.videoComposition = videoComposition
        try await export.export(to: outURL, as: .mp4)
        let tDone = Date()

        let size = (try? FileManager.default.attributesOfItem(atPath: outURL.path)[.size] as? Int) ?? 0
        print(String(format: "composition build: %.0f ms", tBuild.timeIntervalSince(t0) * 1000))
        print(String(format: "export: %.2f s for %.0f s of 1080p%d video (%.1fx realtime, %.0f fps), %.1f MB",
                     tDone.timeIntervalSince(tBuild), total, fps, total / tDone.timeIntervalSince(tBuild),
                     total * Double(fps) / tDone.timeIntervalSince(tBuild), Double(size) / 1_000_000))
    }
}
