import SubclipComposition
import SwiftUI

/// On the preview: tap the caption on screen to select it, tap it again to edit its words, drag it up or down to move
/// all captions (one undo step). The box is measured from what the renderer really draws (the AI Editor's method).
struct CaptionCanvasOverlay: View {
    @ObservedObject var model: EditorModel
    let engine: WebEngine
    let togglePlay: () -> Void
    let edit: (String) -> Void
    @State private var measured: (key: String, rect: CGRect)?
    @State private var dragY: CGFloat = 0
    @State private var dragBase: EditorModel.CaptionLayout?
    @State private var lastPush = Date.distantPast

    /// The caption page on screen now.
    private var page: Int? { model.captionPage(at: model.playheadSeconds) }
    private var measureKey: String {
        guard !model.playing, let page else { return "" }
        return "\(page)|\(model.doc["revision"]?.number ?? 0)|\(model.playheadFrame)"
    }

    /// Measured box, else an estimate around the captions' height.
    private var box: CGRect? {
        guard page != nil else { return nil }
        if let m = measured, m.key == measureKey { return m.rect }
        let y = model.captionY / 100
        return CGRect(x: 0.1, y: y - 0.06, width: 0.8, height: 0.12)
    }

    /// The selected caption's box in view points (with the live drag offset).
    private func selectedRect(_ size: CGSize) -> CGRect? {
        guard let page, let box, !model.playing, model.selection == "caption-page-\(page)" || dragBase != nil else { return nil }
        return CGRect(x: box.minX * size.width, y: box.minY * size.height + dragY, width: box.width * size.width, height: box.height * size.height)
    }

    /// Where the "Tap to edit" badge sits: centred above the box (inside the preview when the box is near the top).
    private func badgeRect(_ r: CGRect) -> CGRect {
        let w: CGFloat = 104, h: CGFloat = 26
        return CGRect(x: r.midX - w / 2, y: max(2, r.minY - h - 4), width: w, height: h)
    }

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .topLeading) {
                Color.clear.contentShape(Rectangle())
                    .gesture(SpatialTapGesture().onEnded { v in tap(v.location, g.size) })
                    .simultaneousGesture(dragGesture(g.size))
                if let r = selectedRect(g.size) {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(T.highlight, style: StrokeStyle(lineWidth: 2, dash: dragBase == nil ? [] : [6, 4]))
                        .frame(width: r.width, height: r.height)
                        .position(x: r.midX, y: r.midY)
                        .allowsHitTesting(false)
                    if dragBase == nil, let page {
                        // The badge is its own button (it sits outside the caption's box, so the box's hit test
                        // never saw it): tapping it opens the text editor.
                        let b = badgeRect(r)
                        Button { edit("caption-page-\(page)") } label: {
                            Label("Tap to edit", systemImage: "pencil").font(.system(size: 11, weight: .bold)).foregroundStyle(T.navy)
                                .padding(.horizontal, 8).frame(height: 22).background(T.cyan, in: Capsule())
                                .frame(width: b.width, height: b.height).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .position(x: b.midX, y: b.midY)
                        .accessibilityLabel("Edit this caption's words")
                    }
                }
            }
        }
        .task(id: measureKey) { await measure() }
    }

    private func hit(_ p: CGPoint, _ size: CGSize, slop: CGFloat = 0.03) -> Bool {
        guard let box else { return false }
        return box.insetBy(dx: -slop, dy: -slop).contains(CGPoint(x: p.x / size.width, y: p.y / size.height))
    }

    /// Tap an unselected caption: select it. Tap the selected caption (or its badge): edit its words.
    /// Tap elsewhere: deselect, or play/pause when nothing is selected.
    private func tap(_ p: CGPoint, _ size: CGSize) {
        guard let page else {
            if model.selection != nil { model.selection = nil } else { togglePlay() }
            return
        }
        let id = "caption-page-\(page)"
        if model.selection == id {
            // A selected caption gets a more forgiving target, plus the badge above it.
            let onBadge = selectedRect(size).map { badgeRect($0).insetBy(dx: -8, dy: -8).contains(p) } ?? false
            if onBadge || hit(p, size, slop: 0.05) { edit(id) } else { model.selection = nil }
        } else if hit(p, size) {
            engine.pause(); model.selection = id
        } else if model.selection != nil {
            model.selection = nil
        } else {
            togglePlay()
        }
    }

    private func dragGesture(_ size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 8)
            .onChanged { v in
                if dragBase == nil {
                    guard hit(v.startLocation, size), let base = model.captionLayout() else { return }
                    engine.pause()
                    dragBase = base
                    model.beginCoalescing()
                }
                guard let base = dragBase else { return }
                var t = Transaction(); t.disablesAnimations = true
                withTransaction(t) { dragY = v.translation.height }
                let now = Date()
                if now.timeIntervalSince(lastPush) > 0.06 {
                    lastPush = now
                    try? model.setCaptionLayout(base, x: 50, y: min(92, max(8, base.y + Double(v.translation.height / size.height) * 100)), scale: 1, source: "you")
                }
            }
            .onEnded { v in
                guard let base = dragBase else { return }
                try? model.setCaptionLayout(base, x: 50, y: min(92, max(8, base.y + Double(v.translation.height / size.height) * 100)), scale: 1, source: "you")
                model.endCoalescing(summary: "Moved captions")
                dragBase = nil; dragY = 0
            }
    }

    /// Finds the drawn caption in the preview page and reads its box (retries while the preview catches up after a seek).
    private func measure() async {
        let key = measureKey
        guard !key.isEmpty, let page, model.captionPages.indices.contains(page), let text = model.captionPages[page]["text"]?.string else { return }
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
            var l = 1e9, tp = 1e9, rt = -1e9, bt = -1e9, any = false, leaves = host.querySelectorAll('*');
            for (var j = 0; j < leaves.length; j++) { var e = leaves[j]; if (e.children.length || !norm(e.textContent)) continue; var q = e.getBoundingClientRect(); if (q.width < 1 || q.height < 1) continue; any = true; l = Math.min(l, q.left); tp = Math.min(tp, q.top); rt = Math.max(rt, q.right); bt = Math.max(bt, q.bottom); }
            if (!any) { var hb = host.getBoundingClientRect(); l = hb.left; tp = hb.top; rt = hb.right; bt = hb.bottom; }
            return JSON.stringify({ x: (l - sr.left) / sr.width, y: (tp - sr.top) / sr.height, w: (rt - l) / sr.width, h: (bt - tp) / sr.height });
            """
            if let raw = try? await engine.js(js) as? String, let d = raw.data(using: .utf8),
               let o = try? JSONSerialization.jsonObject(with: d) as? [String: Double],
               let x = o["x"], let y = o["y"], let w = o["w"], let h = o["h"], w > 0, h > 0, key == measureKey {
                let pad = 0.014
                measured = (key, CGRect(x: x - pad, y: y - pad * 0.6, width: w + pad * 2, height: h + pad * 1.2))
                return
            }
            try? await Task.sleep(for: .milliseconds(attempt == 0 ? 80 : 140))
        }
    }
}
