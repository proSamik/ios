import SubclipComposition
import SwiftUI

/// On the preview: tap the caption on screen to select it, tap it again (or its badge) to edit its words.
/// Move and size work like a text layer in the AI Editor: drag moves every caption with the finger (position in percent of
/// the canvas), pinch scales them (the page style, key-word styles and word overrides by the same factor).
/// The captions update live under the finger and each gesture is one undo step. The border is the box the renderer really
/// draws (measured in the page); during a gesture it is that box moved and scaled about the captions' anchor, exactly as the
/// renderer moves and scales the words, and it is measured again when the fingers lift.
struct CaptionCanvasOverlay: View {
    @ObservedObject var model: EditorModel
    let engine: WebEngine
    let togglePlay: () -> Void
    let edit: (String) -> Void
    @State private var measured: (key: String, rect: CGRect)?
    /// The last box shown for a page (measured, or where a gesture left it), held while the next measurement runs.
    @State private var held: (page: Int, rect: CGRect)?
    /// Gesture state: the captions' layout and drawn box when it started, plus the fingers' movement and scale.
    @State private var base: EditorModel.CaptionLayout?
    @State private var startBox: CGRect?
    @State private var drag: CGSize = .zero
    @State private var scale: CGFloat = 1
    @State private var pinching = false
    @State private var pushed = false
    @State private var snapX = false
    @State private var lastPush = Date.distantPast
    @State private var canvasSize: CGSize = .zero
    private static let space = "captionCanvas"

    /// The caption page on screen now.
    private var page: Int? { model.captionPage(at: model.playheadSeconds) }
    private var pageId: String? { page.map { "caption-page-\($0)" } }
    private var measureKey: String {
        guard !model.playing, base == nil, let page else { return "" }
        return "\(page)|\(model.doc["revision"]?.number ?? 0)|\(model.playheadFrame)"
    }

    /// The box to draw (canvas fractions): live during a gesture, else measured, else the last one held for this page.
    private func shownBox(_ size: CGSize) -> CGRect? {
        guard let page else { return nil }
        if base != nil { return liveBox(size) }
        if let m = measured, !measureKey.isEmpty, m.key == measureKey { return m.rect }
        if let h = held, h.page == page { return h.rect }
        return nil
    }

    /// For touches before the first measurement: a band around the captions' height.
    private var estimate: CGRect? {
        guard page != nil else { return nil }
        let y = model.captionY / 100
        return CGRect(x: 0.1, y: y - 0.06, width: 0.8, height: 0.12)
    }

    private func pixels(_ r: CGRect, _ size: CGSize) -> CGRect {
        CGRect(x: r.minX * size.width, y: r.minY * size.height, width: r.width * size.width, height: r.height * size.height)
    }

    /// Where the fingers put the captions: anchor in percent and the size factor (both clamped like the writer clamps them).
    private func target(_ size: CGSize) -> (x: Double, y: Double, k: Double)? {
        guard let base, size.width > 0, size.height > 0 else { return nil }
        let r = EditorModel.captionPositionRange
        var x = base.x + Double(drag.width / size.width) * 100
        if snapX { x = 50 }
        let y = base.y + Double(drag.height / size.height) * 100
        return (min(r.upperBound, max(r.lowerBound, x)), min(r.upperBound, max(r.lowerBound, y)),
                EditorModel.clampCaptionScale(Double(scale), from: base.size))
    }

    /// The start box moved with the anchor and scaled about it: the renderer lays every line out around `position`
    /// (centred on x; centred on y, or hanging from it for top-anchored styles) in pixels that scale with `fontSize`.
    private func liveBox(_ size: CGSize) -> CGRect? {
        guard let base, let s = startBox, let t = target(size) else { return startBox }
        let ax = base.x / 100, ay = base.y / 100, k = t.k
        return CGRect(x: t.x / 100 + (s.minX - ax) * k, y: t.y / 100 + (s.minY - ay) * k, width: s.width * k, height: s.height * k)
    }

    /// Where the "Tap to edit" badge sits: centred above the box, or below it when the box is at the top of the video.
    private func badgeRect(_ r: CGRect, _ size: CGSize) -> CGRect {
        let w: CGFloat = 108, h: CGFloat = 28
        let y = r.minY - h - 8 >= 2 ? r.minY - h - 8 : min(size.height - h - 2, r.maxY + 8)
        return CGRect(x: min(max(2, r.midX - w / 2), max(2, size.width - w - 2)), y: y, width: w, height: h)
    }

    var body: some View {
        GeometryReader { g in
            let size = g.size
            ZStack(alignment: .topLeading) {
                Color.clear.contentShape(Rectangle())
                    .gesture(SpatialTapGesture().onEnded { v in tap(v.location, size) })
                    .simultaneousGesture(canvasGesture(size))
                if snapX {
                    Rectangle().fill(T.cyan).frame(width: 1, height: size.height).position(x: size.width / 2, y: size.height / 2)
                        .allowsHitTesting(false)
                }
                if let pageId, model.selection == pageId, !model.playing || base != nil, let box = shownBox(size) {
                    let r = pixels(box, size)
                    selectionBorder(r)
                    if base == nil {
                        let b = badgeRect(r, size)
                        Button { edit(pageId) } label: {
                            Label("Tap to edit", systemImage: "pencil").font(.system(size: 12, weight: .bold)).foregroundStyle(T.navy)
                                .padding(.horizontal, 10).frame(height: 24).background(T.cyan, in: Capsule())
                                .shadow(color: .black.opacity(0.3), radius: 3, y: 1)
                                .frame(width: b.width, height: b.height).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .position(x: b.midX, y: b.midY)
                        .transition(.opacity)
                        .accessibilityLabel("Edit this caption's words")
                    }
                }
            }
            .coordinateSpace(name: Self.space)
            .onAppear { canvasSize = size }
            .onChange(of: size) { _, s in canvasSize = s }
            .animation(.easeOut(duration: 0.15), value: base == nil)
        }
        .task(id: measureKey) { await measure() }
        #if DEBUG
        .task { await debugGesture() }
        #endif
    }

    private func selectionBorder(_ r: CGRect) -> some View {
        RoundedRectangle(cornerRadius: 6, style: .continuous)
            .strokeBorder(T.cyan, lineWidth: 2)
            .shadow(color: .black.opacity(0.45), radius: 1.5)
            .frame(width: max(24, r.width), height: max(20, r.height))
            .position(x: r.midX, y: r.midY)
            .allowsHitTesting(false)
    }

    // MARK: touches

    /// The caption's touch target: its box plus `slop` points, and never smaller than 44 points either way.
    private func hit(_ p: CGPoint, _ size: CGSize, slop: CGFloat = 10) -> Bool {
        guard let box = shownBox(size) ?? estimate else { return false }
        let r = pixels(box, size)
        return r.insetBy(dx: -max(slop, (44 - r.width) / 2), dy: -max(slop, (44 - r.height) / 2)).contains(p)
    }

    /// Tap an unselected caption: select it. Tap the selected caption (or its badge): edit its words.
    /// Tap elsewhere: deselect, or play/pause when nothing is selected.
    private func tap(_ p: CGPoint, _ size: CGSize) {
        guard let pageId else {
            if model.selection != nil { model.selection = nil } else { togglePlay() }
            return
        }
        if model.selection == pageId {
            let onBadge = shownBox(size).map { badgeRect(pixels($0, size), size).insetBy(dx: -8, dy: -8).contains(p) } ?? false
            if onBadge || hit(p, size, slop: 18) { edit(pageId) } else { model.selection = nil }
        } else if hit(p, size) {
            engine.pause(); model.selection = pageId
        } else if model.selection != nil {
            model.selection = nil
        } else {
            togglePlay()
        }
    }

    /// One drag (move) and pinch (scale) on the preview. A selected caption owns every drag and pinch on the preview;
    /// otherwise a drag has to start on the caption (and selects it).
    private func canvasGesture(_ size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 4).simultaneously(with: MagnifyGesture())
            .onChanged { v in
                if base == nil {
                    guard begin(at: v.first?.startLocation ?? v.second?.startLocation, size, pinch: v.second != nil) else { return }
                }
                var t = Transaction(); t.disablesAnimations = true
                withTransaction(t) {
                    if let m = v.second {
                        pinching = true
                        scale = m.magnification
                    } else if !pinching, let d = v.first {
                        // Snap the anchor to the centre line (a guide shows while it holds).
                        snapX = abs(base!.x + Double(d.translation.width / max(1, size.width)) * 100 - 50) < 1.5 && abs(d.translation.width) > 2
                        drag = d.translation
                    }
                }
                push(size)
            }
            .onEnded { _ in finish(size) }
    }

    private func begin(at p: CGPoint?, _ size: CGSize, pinch: Bool = false) -> Bool {
        guard let pageId else { return false }
        let selected = model.selection == pageId
        if !selected { guard let p, !pinch, hit(p, size) else { return false } }
        guard let b = model.captionLayout() else { return false }
        engine.pause()
        if !selected { model.selection = pageId }
        startBox = shownBox(size) ?? estimate
        base = b
        drag = .zero; scale = 1; pinching = false; pushed = false; snapX = false
        lastPush = .distantPast
        model.beginCoalescing()
        return true
    }

    /// Writes the gesture into the document (about 20 times a second) so the real captions follow the fingers.
    private func push(_ size: CGSize) {
        let now = Date()
        guard now.timeIntervalSince(lastPush) > 0.05 else { return }
        lastPush = now
        write(size)
    }

    private func write(_ size: CGSize) {
        guard let base, let t = target(size) else { return }
        pushed = true
        try? model.setCaptionLayout(base, x: t.x, y: t.y, scale: t.k, summary: "Moved captions", source: "you")
    }

    private func finish(_ size: CGSize) {
        guard let base else { return }
        let t = target(size)
        let moved = t.map { abs($0.x - base.x) > 0.05 || abs($0.y - base.y) > 0.05 } ?? false
        let resized = t.map { abs($0.k - 1) > 0.001 } ?? false
        if moved || resized || pushed { write(size) }
        if let page, let r = liveBox(size) { held = (page, r) }
        model.endCoalescing(summary: resized ? (moved ? "Moved and resized captions" : "Resized captions") : "Moved captions")
        self.base = nil; startBox = nil; drag = .zero; scale = 1; pinching = false; pushed = false; snapX = false
    }

    #if DEBUG
    /// `-debugCaptionGesture "dx,dy,scale,end"`: plays one canvas gesture on the caption on screen (points, factor) for
    /// screenshots; end 0 leaves it mid-gesture (live border), 1 lifts the fingers (re-measured border).
    private func debugGesture() async {
        guard let spec = UserDefaults.standard.string(forKey: "debugCaptionGesture") else { return }
        let n = spec.split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }   // " -90,..." (a leading space keeps it a value)
        guard n.count >= 3 else { return }
        try? await Task.sleep(for: .seconds(6))
        for _ in 0..<40 where (pageId == nil || shownBox(canvasSize) == nil) { try? await Task.sleep(for: .milliseconds(250)) }
        guard let pageId else { return }
        model.selection = pageId
        try? await Task.sleep(for: .seconds(1))
        guard begin(at: nil, canvasSize) else { return }
        for step in 1...10 {
            let f = Double(step) / 10
            drag = CGSize(width: n[0] * f, height: n[1] * f); scale = CGFloat(1 + (n[2] - 1) * f)
            lastPush = .distantPast; push(canvasSize)
            try? await Task.sleep(for: .milliseconds(60))
        }
        if n.count > 3, n[3] > 0 { finish(canvasSize) }
    }
    #endif

    /// Finds the drawn caption in the preview page and reads its box (retries while the preview catches up after a seek).
    /// The box is the union of the glyph boxes of the caption's text (a DOM Range over each text node), so it hugs the
    /// widest line: word wrappers are padded and the page container is as wide as the style's max width, so element
    /// boxes would be wider than the words. Stroke and shadow sit outside the glyph boxes, hence the small pad.
    private func measure() async {
        let key = measureKey
        guard !key.isEmpty, let page, model.captionPages.indices.contains(page), let text = model.captionPages[page]["text"]?.string else { return }
        // The edit that changed the revision may not be on the page yet (pushes are throttled): measure what will be drawn.
        await engine.flushDocument()
        for attempt in 0..<5 {
            if Task.isCancelled || key != measureKey { return }
            let js = """
            var st = document.getElementById('root'); if (!st) return null;
            var sr = st.getBoundingClientRect();
            var norm = function (v) { return (v || '').replace(/\\s+/g, '').toLowerCase(); };
            var target = norm(\(JSON.string(text).serialized()));
            var all = st.querySelectorAll('div,span,p'); var host = null, area = 1e12;
            for (var i = 0; i < all.length; i++) { var el = all[i]; if (norm(el.textContent) !== target) continue; var r = el.getBoundingClientRect(); if (r.width < 1 || r.height < 1) continue; if (r.width * r.height < area) { area = r.width * r.height; host = el; } }
            if (!host) return null;
            var l = 1e9, tp = 1e9, rt = -1e9, bt = -1e9, any = false, range = document.createRange();
            var walk = document.createTreeWalker(host, NodeFilter.SHOW_TEXT), n;
            while ((n = walk.nextNode())) {
              if (!norm(n.nodeValue)) continue;
              var pe = n.parentElement, cs = pe && getComputedStyle(pe);
              if (cs && (cs.visibility === 'hidden' || cs.display === 'none')) continue;
              range.selectNodeContents(n);
              var rects = range.getClientRects();
              for (var k = 0; k < rects.length; k++) { var q = rects[k]; if (q.width < 1 || q.height < 1) continue; any = true; l = Math.min(l, q.left); tp = Math.min(tp, q.top); rt = Math.max(rt, q.right); bt = Math.max(bt, q.bottom); }
            }
            if (!any) { var hb = host.getBoundingClientRect(); l = hb.left; tp = hb.top; rt = hb.right; bt = hb.bottom; }
            return JSON.stringify({ x: (l - sr.left) / sr.width, y: (tp - sr.top) / sr.height, w: (rt - l) / sr.width, h: (bt - tp) / sr.height, cw: sr.width, ch: sr.height });
            """
            if let raw = try? await engine.js(js) as? String, let d = raw.data(using: .utf8),
               let o = try? JSONSerialization.jsonObject(with: d) as? [String: Double],
               let x = o["x"], let y = o["y"], let w = o["w"], let h = o["h"], w > 0, h > 0, key == measureKey {
                // Pad by the same number of canvas pixels on every side (about a fifth of the line height, at least 10 px).
                let cw = max(1, o["cw"] ?? 1), ch = max(1, o["ch"] ?? 1)
                let padPx = max(10, h * ch * 0.18)
                let px = padPx / cw, py = padPx / ch
                let r = CGRect(x: x - px, y: y - py, width: w + px * 2, height: h + py * 2)
                measured = (key, r)
                held = (page, r)
                return
            }
            try? await Task.sleep(for: .milliseconds(attempt == 0 ? 80 : 140))
        }
    }
}

/// Caption size: a vertical slider at the left of the preview. Sizes every caption live while dragging (key words and
/// words with their own style scale with it) and lands as one undo step.
struct CaptionSizeRail: View {
    @ObservedObject var model: EditorModel
    let engine: WebEngine
    @State private var live: Double?
    @State private var base: EditorModel.CaptionSizeBase?
    @State private var lastPush = Date.distantPast
    private let range = EditorModel.captionSizeRange

    var body: some View {
        let value = live ?? model.captionFontSize
        GeometryReader { g in
            let h = g.size.height
            let frac = min(1, max(0, (value - range.lowerBound) / (range.upperBound - range.lowerBound)))
            ZStack(alignment: .bottom) {
                Capsule().fill(.black.opacity(0.45)).frame(width: 6)
                Capsule().fill(.white).frame(width: 6, height: max(6, h * frac)).overlay(Capsule().stroke(.black.opacity(0.25), lineWidth: 0.5))
                Circle().fill(.white).frame(width: 26, height: 26).shadow(color: .black.opacity(0.35), radius: 3)
                    .overlay(Text("\(Int(value))").font(.system(size: 9, weight: .bold, design: .rounded)).foregroundStyle(.black).minimumScaleFactor(0.7))
                    .offset(y: -(h - 26) * frac)
            }
            .frame(width: 36, height: h)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { gs in
                    if base == nil {
                        guard let b = model.captionSizeBase() else { return }
                        engine.pause(); base = b; model.beginCoalescing()
                    }
                    let f = 1 - min(1, max(0, (gs.location.y - 13) / max(1, h - 26)))
                    let size = (range.lowerBound + f * (range.upperBound - range.lowerBound)).rounded()
                    guard size != live else { return }
                    live = size
                    let now = Date()
                    if now.timeIntervalSince(lastPush) > 0.05, let base {
                        lastPush = now
                        try? model.setCaptionFontSize(size, from: base, source: "you")
                    }
                }
                .onEnded { _ in
                    if let base, let live { try? model.setCaptionFontSize(live, from: base, source: "you") }
                    model.endCoalescing(summary: "Caption size \(Int(live ?? model.captionFontSize))")
                    live = nil; base = nil
                })
        }
        .frame(width: 36)
        .accessibilityElement()
        .accessibilityLabel("Caption size")
        .accessibilityValue("\(Int(value))")
        .accessibilityAdjustableAction { dir in
            guard let b = model.captionSizeBase() else { return }
            try? model.setCaptionFontSize(b.size + (dir == .increment ? 6 : -6), from: b, source: "you")
        }
    }
}
