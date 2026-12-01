import AVFoundation
import SubclipComposition
import SwiftUI

/// Two lanes, captions above video, under a fixed playhead (the AI Editor's timeline model, trimmed to captions), with
/// the AI Editor's zoom bar (− slider +, Fit) and time ruler. Swipe to move through time, pinch or slide to zoom.
/// Tap a caption to select it; drag its ends to retime it, hold and drag to move it.
struct CaptionTimeline: View {
    @ObservedObject var model: EditorModel
    @ObservedObject var engine: WebEngine
    @State private var pps: CGFloat = 70
    @State private var position = ScrollPosition(edge: .leading)
    @State private var userScrolling = false
    @State private var lastProgrammaticX: CGFloat = -1
    @State private var drag: (id: String, mode: Int, dx: CGFloat)?
    @State private var pinchBase: CGFloat?
    @State private var confirmDelete = false
    /// Width of the lanes' window, for Fit.
    @State private var viewportWidth: CGFloat = 0
    static let minPPS: CGFloat = 6
    static let maxPPS: CGFloat = 400
    /// Height the timeline needs: header, ruler, the two lanes and their padding.
    static let preferredHeight: CGFloat = 26 + 20 + 6 + 40 + 6 + 44 + 6

    private let videoHeight: CGFloat = 44
    private let captionHeight: CGFloat = 40

    var body: some View {
        GeometryReader { g in
            let viewport = max(1, g.size.width)
            let lead = (viewport / 2).rounded()
            VStack(spacing: 0) {
                header.frame(height: 26)
                rulerRow(lead: lead, viewport: viewport).frame(height: 20)
                ScrollView(.horizontal, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 6) {
                        captionLane.frame(width: contentWidth, height: captionHeight, alignment: .topLeading)
                        videoLane.frame(width: contentWidth, height: videoHeight, alignment: .topLeading)
                    }
                    .padding(.leading, lead).padding(.trailing, viewport - lead)
                    .padding(.vertical, 6)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .onTapGesture { model.selection = nil }
                }
                .scrollPosition($position)
                .onScrollPhaseChange { _, phase in
                    let active = phase == .interacting || phase == .decelerating || phase == .tracking
                    if active && !userScrolling { engine.pause() }
                    userScrolling = active
                }
                .onScrollGeometryChange(for: CGFloat.self, of: { $0.contentOffset.x }) { _, x in
                    if userScrolling { seek(Double(x / pps)) }
                }
                .overlay(alignment: .top) {
                    // The playhead: fixed in the middle, the lanes scroll under it.
                    VStack(spacing: 0) {
                        Circle().fill(T.highlight).frame(width: 9, height: 9)
                        Rectangle().fill(T.highlight).frame(width: 2)
                    }
                    .frame(maxHeight: .infinity).allowsHitTesting(false)
                }
            }
            .simultaneousGesture(MagnifyGesture()
                .onChanged { v in
                    let base = pinchBase ?? pps
                    if pinchBase == nil { pinchBase = pps }
                    pps = min(Self.maxPPS, max(Self.minPPS, base * v.magnification))
                }
                .onEnded { _ in pinchBase = nil })
            .onAppear {
                viewportWidth = viewport
                #if DEBUG
                // Screenshot hook: `-debugPPS 200` sets the zoom.
                let z = UserDefaults.standard.double(forKey: "debugPPS"); if z > 0 { pps = CGFloat(z) }
                #endif
                follow(force: true)
            }
            .onChange(of: viewport) { _, w in viewportWidth = w }
            .onChange(of: model.playheadFrame) { _, _ in if !userScrolling { follow() } }
            .onChange(of: pps) { _, _ in follow(force: true) }
            .onChange(of: model.duration) { _, _ in follow(force: true) }
        }
        .background(T.bg)
        .confirmationDialog("Delete this caption?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete caption", role: .destructive) {
                if let s = model.selection { try? model.delete(id: s, source: "you"); model.selection = nil }
            }
        }
    }

    private var contentWidth: CGFloat { max(1, CGFloat(model.duration) * pps) }

    /// Lane names in lane order (captions, then video) on the left; zoom (− slider +) and Fit on the right, or Delete and
    /// Done while a caption is selected.
    private var header: some View {
        HStack(spacing: 8) {
            Label("Captions \(model.captionPages.count)", systemImage: "captions.bubble").font(.system(size: 11, weight: .semibold)).foregroundStyle(T.text3)
                .lineLimit(1).fixedSize()
            Label("Video", systemImage: "film").font(.system(size: 11, weight: .semibold)).foregroundStyle(T.text3).lineLimit(1).fixedSize()
            Spacer(minLength: 4)
            if let sel = model.selection, EditorModel.captionIndex(sel) != nil {
                Button { confirmDelete = true } label: {
                    Label("Delete", systemImage: "trash").font(.system(size: 12, weight: .semibold)).foregroundStyle(T.danger)
                        .padding(.horizontal, 10).frame(height: 24).background(T.danger.opacity(0.12), in: Capsule())
                }
                .buttonStyle(.plain)
                Button { model.selection = nil } label: {
                    Text("Done").font(.system(size: 12, weight: .semibold)).foregroundStyle(T.accent)
                        .padding(.horizontal, 10).frame(height: 24).background(T.accentSoft, in: Capsule())
                }
                .buttonStyle(.plain)
            } else {
                HStack(spacing: 6) {
                    Image(systemName: "minus.magnifyingglass").font(.system(size: 10)).foregroundStyle(T.text3)
                    MiniSlider(value: Binding(get: { log(Double(pps)) }, set: { pps = CGFloat(exp($0)) }), range: log(Double(Self.minPPS))...log(Double(Self.maxPPS)))
                        .frame(width: 84, height: 20)
                        .accessibilityLabel("Timeline zoom")
                    Image(systemName: "plus.magnifyingglass").font(.system(size: 10)).foregroundStyle(T.text3)
                }
                Button(action: fit) {
                    Text("Fit").font(.system(size: 11, weight: .semibold)).foregroundStyle(T.text)
                        .padding(.horizontal, 8).frame(height: 22).background(T.surface2, in: Capsule())
                }
                .buttonStyle(.plain).accessibilityLabel("Fit the whole video in the timeline")
            }
        }
        .padding(.horizontal, 14)
    }

    // MARK: ruler (drawn for the visible window around the playhead, so it never scrolls out of sync)

    /// Label every `label` seconds (about every 56 points) with `ticks` minor ticks between labels.
    private var rulerSteps: (label: Double, ticks: Int) {
        for (step, ticks) in [(0.25, 5), (0.5, 5), (1.0, 4), (2.0, 4), (5.0, 5), (10.0, 5), (15.0, 3), (30.0, 6), (60.0, 6), (120.0, 4)] where Double(pps) * step >= 56 {
            return (step, ticks)
        }
        return (300, 5)
    }

    private func rulerRow(lead: CGFloat, viewport: CGFloat) -> some View {
        let now = model.playheadSeconds
        let (label, ticks) = rulerSteps
        return Canvas { ctx, size in
            let minor = label / Double(ticks)
            let t0 = now - Double(lead / pps), t1 = now + Double((viewport - lead) / pps)
            var i = Int((max(0, t0) / minor).rounded(.down))
            while Double(i) * minor <= min(model.duration, t1) {
                let t = Double(i) * minor
                let x = lead + CGFloat(t - now) * pps
                let major = i % ticks == 0
                ctx.fill(Path(CGRect(x: x, y: size.height - (major ? 8 : 4), width: 1, height: major ? 8 : 4)), with: .color(major ? T.text2 : T.text3))
                if major {
                    let txt = t < 60 ? (label < 1 ? String(format: "%gs", (t * 100).rounded() / 100) : "\(Int(t))s") : String(format: "%d:%02d", Int(t) / 60, Int(t) % 60)
                    ctx.draw(Text(txt).font(.system(size: 10, weight: .medium, design: .monospaced)).foregroundStyle(T.text2), at: CGPoint(x: x + 3, y: 6), anchor: .leading)
                }
                i += 1
            }
        }
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0).onChanged { g in
            engine.pause()
            seek(now + Double((g.location.x - lead) / pps)); follow(force: true)
        })
        .accessibilityHidden(true)
    }

    // MARK: lanes

    private var videoLane: some View {
        ZStack(alignment: .topLeading) {
            ForEach(Array(model.items("mediaData").enumerated()), id: \.offset) { _, item in
                let s = item["startTime"]?.number ?? 0, e = item["endTime"]?.number ?? s
                let file = (model.state["mediaData"]?["files"]?.arrayValue ?? []).first { $0["id"]?.string == item["fileId"]?.string }
                let url = file?["projectRelativePath"]?.string.map { model.dir.appendingPathComponent($0) }
                Filmstrip(url: url, sourceStart: item["sourceStartTime"]?.number ?? 0, seconds: e - s, pps: pps, height: videoHeight)
                    .frame(width: max(4, CGFloat(e - s) * pps), height: videoHeight)
                    .clipped()
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(T.stroke, lineWidth: 1))
                    .offset(x: CGFloat(s) * pps)
                    .onTapGesture { model.selection = nil }
            }
        }
    }

    private var captionLane: some View {
        ZStack(alignment: .topLeading) {
            Color.clear.contentShape(Rectangle()).onTapGesture { model.selection = nil }
            ForEach(Array(model.items("captions").enumerated()), id: \.offset) { _, item in caption(item) }
        }
    }

    private func caption(_ item: JSON) -> some View {
        let start = item["startTime"]?.number ?? 0, end = item["endTime"]?.number ?? start
        let id = item["id"]?.string ?? ""
        let selected = model.selection == id
        let d = drag?.id == id ? drag : nil
        let dx = d?.dx ?? 0
        let x0 = CGFloat(start) * pps + (d?.mode == 0 || d?.mode == 1 ? dx : 0)
        let w = max(8, CGFloat(end - start) * pps - 2 + (d?.mode == 2 ? dx : d?.mode == 1 ? -dx : 0))
        let now = model.playheadSeconds >= start && model.playheadSeconds < end
        let hidden = EditorModel.captionIndex(id).map { model.isCaptionHidden($0) } ?? false
        let fill: Color = selected ? T.highlight : (now ? T.accent.opacity(0.85) : T.accent.opacity(0.6))
        return RoundedRectangle(cornerRadius: 9, style: .continuous)
            .fill(hidden ? fill.opacity(selected ? 0.55 : 0.3) : fill)
            .overlay {
                // Hidden segments: diagonal stripes, so they read as "off" but can still be tapped and shown again.
                if hidden {
                    Stripes().stroke(Color.white.opacity(0.28), lineWidth: 2)
                        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous)).allowsHitTesting(false)
                }
            }
            .overlay(alignment: .leading) {
                HStack(spacing: 4) {
                    if hidden { Image(systemName: "eye.slash").font(.system(size: 10, weight: .bold)) }
                    Text(item["name"]?.string ?? "").font(.system(size: 11.5, weight: .semibold)).lineLimit(1)
                        .strikethrough(hidden, color: .white.opacity(0.7))
                }
                .foregroundStyle(.white.opacity(hidden ? 0.85 : 1)).padding(.horizontal, selected ? 15 : 7)
            }
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(selected ? Color.white : .clear, lineWidth: 2))
            .frame(width: w, height: captionHeight)
            .overlay(alignment: .leading) { if selected { handle(id, mode: 1, start: start, end: end, left: true) } }
            .overlay(alignment: .trailing) { if selected { handle(id, mode: 2, start: start, end: end, left: false) } }
            .offset(x: x0)
            .onTapGesture {
                model.selection = id
                if !(model.playheadSeconds >= start && model.playheadSeconds < end) { seek(start + 0.01); follow(force: true) }
            }
            .gesture(selected ? moveGesture(id, start: start, end: end) : nil)
            .accessibilityElement()
            .accessibilityLabel("\(hidden ? "Hidden caption" : "Caption"): \(item["name"]?.string ?? "")")
            .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }

    private func handle(_ id: String, mode: Int, start: Double, end: Double, left: Bool) -> some View {
        UnevenRoundedRectangle(topLeadingRadius: left ? 9 : 0, bottomLeadingRadius: left ? 9 : 0, bottomTrailingRadius: left ? 0 : 9, topTrailingRadius: left ? 0 : 9)
            .fill(Color.white).frame(width: 13, height: captionHeight)
            .overlay(Image(systemName: left ? "chevron.compact.left" : "chevron.compact.right").font(.system(size: 13, weight: .heavy)).foregroundStyle(T.navy))
            .offset(x: left ? -6 : 6)
            .contentShape(Rectangle().inset(by: -10))
            .highPriorityGesture(edgeGesture(id, mode: mode, start: start, end: end))
            .accessibilityLabel(left ? "Caption start" : "Caption end")
    }

    private func moveGesture(_ id: String, start: Double, end: Double) -> some Gesture {
        LongPressGesture(minimumDuration: 0.25, maximumDistance: 8)
            .onEnded { _ in UIImpactFeedbackGenerator(style: .light).impactOccurred() }
            .sequenced(before: DragGesture(minimumDistance: 0))
            .onChanged { v in
                if case .second(true, let d?) = v { var t = Transaction(); t.disablesAnimations = true; withTransaction(t) { drag = (id, 0, d.translation.width) } }
            }
            .onEnded { v in
                guard case .second(true, let d?) = v else { drag = nil; return }
                let dt = Double(d.translation.width / pps)
                drag = nil
                let s = max(0, ((start + dt) * model.fps).rounded() / model.fps)
                if abs(dt) > 0.001 { try? model.retime(id: id, start: s, end: s + (end - start), source: "you") }
            }
    }

    private func edgeGesture(_ id: String, mode: Int, start: Double, end: Double) -> some Gesture {
        DragGesture(minimumDistance: 3)
            .onChanged { g in var t = Transaction(); t.disablesAnimations = true; withTransaction(t) { drag = (id, mode, g.translation.width) } }
            .onEnded { g in
                let dt = Double(g.translation.width / pps)
                drag = nil
                let snap = { (t: Double) in (t * model.fps).rounded() / model.fps }
                if mode == 1 { try? model.retime(id: id, start: min(max(0, snap(start + dt)), end - 0.1), end: end, source: "you") }
                else { try? model.retime(id: id, start: start, end: max(start + 0.1, snap(end + dt)), source: "you") }
            }
    }

    // MARK: time

    private func follow(force: Bool = false) {
        let x = (CGFloat(model.playheadSeconds) * pps).rounded()
        guard force || x != lastProgrammaticX else { return }
        lastProgrammaticX = x
        var t = Transaction(); t.disablesAnimations = true
        withTransaction(t) { position.scrollTo(x: x) }
    }

    private func fit() {
        guard model.duration > 0 else { return }
        seek(0)
        // The playhead is in the middle: the whole video fits in the right half.
        let half = (viewportWidth > 0 ? viewportWidth : UIScreen.main.bounds.width) / 2 - 16
        withAnimation(.snappy(duration: 0.25)) { pps = min(Self.maxPPS, max(Self.minPPS, half / CGFloat(model.duration))) }
    }

    private func seek(_ t: Double) {
        let t = max(0, min(model.duration, t))
        let frame = min(model.totalFrames - 1, Int((t * model.fps).rounded()))
        guard frame != model.playheadFrame else { return }
        model.playheadFrame = frame
        engine.scrub(to: frame)
    }
}

/// Frames of a video clip side by side, filling the whole clip at any zoom and scroll position.
/// Frames are taken once per clip at fixed times (about two a second, at most 120) and cached; each tile then shows
/// the frame nearest its own time, so zooming only re-lays the tiles. (Before, the tile count was capped at 60 tiles
/// of fixed width, so a zoomed-in 46 s clip had thumbnails for its first ~28 s only and an empty lane after that.)
struct Filmstrip: View {
    let url: URL?
    let sourceStart: Double
    let seconds: Double
    let pps: CGFloat
    let height: CGFloat
    @State private var frames: [UIImage?] = []

    /// At most this many tiles: wider tiles when zoomed far in (each still shows its own moment).
    private static let maxTiles = 240
    private var totalWidth: CGFloat { max(1, CGFloat(seconds) * pps) }
    private var tileWidth: CGFloat { max(height * 0.75, totalWidth / CGFloat(Self.maxTiles)) }
    private var count: Int { max(1, Int((totalWidth / tileWidth).rounded(.up))) }
    private var key: String { "\(url?.path ?? "")|\(sourceStart)|\(seconds)" }

    var body: some View {
        let n = count, tw = tileWidth
        HStack(spacing: 0) {
            ForEach(0..<n, id: \.self) { i in
                Group {
                    // The frame nearest the middle of this tile's time (a plain tile until it has loaded).
                    let t = (Double(i) + 0.5) / Double(n)
                    if !frames.isEmpty, let img = frames[min(frames.count - 1, max(0, Int(t * Double(frames.count))))] {
                        Image(uiImage: img).resizable().scaledToFill()
                    } else { T.surface3 }
                }
                .frame(width: tw, height: height).clipped()
            }
        }
        .frame(width: totalWidth, height: height, alignment: .leading)
        .clipped()
        .background(T.surface3)
        .task(id: key) { await load() }
    }

    @MainActor private static var cache: [String: [UIImage?]] = [:]

    private func load() async {
        if let hit = Self.cache[key] { frames = hit; return }
        guard let url, seconds > 0 else { return }
        let k = key
        let n = max(2, min(120, Int((seconds * 2).rounded(.up))))
        let gen = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        gen.appliesPreferredTrackTransform = true
        gen.maximumSize = CGSize(width: 120, height: 120)
        gen.requestedTimeToleranceBefore = CMTime(value: 1, timescale: 4); gen.requestedTimeToleranceAfter = CMTime(value: 1, timescale: 4)
        let times = (0..<n).map { CMTime(seconds: sourceStart + seconds * (Double($0) + 0.5) / Double(n), preferredTimescale: 600) }
        var out = [UIImage?](repeating: nil, count: n)
        var got = 0
        for await r in gen.images(for: times) {
            if Task.isCancelled { return }
            if let cg = try? r.image, let i = times.firstIndex(of: r.requestedTime) { out[i] = UIImage(cgImage: cg); got += 1 }
            // Show what is ready early (missing frames borrow their neighbours), then refine.
            if got > 0, got % 12 == 0, k == key { frames = Self.filled(out) }
        }
        guard got > 0 else { return }
        let all = Self.filled(out, reach: n)
        Self.cache[k] = all
        if k == key { frames = all }
    }

    /// A missing frame borrows a neighbour at most `reach` frames away (a failed decode); farther gaps stay empty
    /// (still loading), so a tile never shows a moment from elsewhere in the video.
    private static func filled(_ list: [UIImage?], reach: Int = 2) -> [UIImage?] {
        list.indices.map { i in
            if let f = list[i] { return f }
            for d in 1...reach {
                if i - d >= 0, let f = list[i - d] { return f }
                if i + d < list.count, let f = list[i + d] { return f }
            }
            return nil
        }
    }
}

/// Diagonal hatching for hidden caption segments.
struct Stripes: Shape {
    var spacing: CGFloat = 7
    func path(in rect: CGRect) -> Path {
        var p = Path()
        var x = rect.minX - rect.height
        while x < rect.maxX {
            p.move(to: CGPoint(x: x, y: rect.maxY)); p.addLine(to: CGPoint(x: x + rect.height, y: rect.minY))
            x += spacing
        }
        return p
    }
}

/// A small, light slider (thin track, small knob) for timeline zoom (the AI Editor's).
struct MiniSlider: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    var body: some View {
        GeometryReader { g in
            let f = (value - range.lowerBound) / (range.upperBound - range.lowerBound)
            let x = CGFloat(min(1, max(0, f))) * (g.size.width - 12) + 6
            ZStack(alignment: .leading) {
                Capsule().fill(T.text3.opacity(0.35)).frame(height: 3)
                Capsule().fill(T.text3).frame(width: x, height: 3)
                Circle().fill(T.surface).frame(width: 12, height: 12)
                    .overlay(Circle().stroke(T.text3, lineWidth: 1))
                    .shadow(color: .black.opacity(0.12), radius: 1.5, y: 1)
                    .position(x: x, y: g.size.height / 2)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { v in
                let f = min(1, max(0, Double((v.location.x - 6) / max(1, g.size.width - 12))))
                value = range.lowerBound + f * (range.upperBound - range.lowerBound)
            })
        }
        .accessibilityElement()
        .accessibilityValue("\(Int(((value - range.lowerBound) / (range.upperBound - range.lowerBound) * 100).rounded())) percent")
        .accessibilityAdjustableAction { dir in
            let step = (range.upperBound - range.lowerBound) / 10
            value = min(range.upperBound, max(range.lowerBound, value + (dir == .increment ? step : -step)))
        }
    }
}
