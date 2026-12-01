import SubclipComposition
import SwiftUI

/// The captions-only editor: preview with tap-to-edit captions, transport, a two-lane timeline (video, captions) and the
/// caption tools (Edit text, Hide or Show for a selected segment, Style, Words, Position, Colors, Language). Rendering is the AI Editor's engine.
struct CaptionEditorView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var settings: AppSettings
    @ObservedObject var model: EditorModel
    @ObservedObject var engine: WebEngine
    @State private var tool: CaptionTool?
    @State private var textEditor: (id: String, text: String)?
    @State private var showExport = false
    @State private var showCloud = false
    @State private var renaming = false
    @State private var renameDraft = ""
    @State private var confirmDelete = false
    @State private var muted = false
    @State private var note: String?
    /// Top of the open tool sheet and of the controls under the preview (screen points): the preview shrinks to stay
    /// fully visible above a sheet, so the captions can be watched (and dragged) while a tool is open.
    @State private var sheetTop: CGFloat?
    @State private var controlsTop: CGFloat = 0

    enum CaptionTool: String, Identifiable { case style, font, words, position, colors, language; var id: String { rawValue } }

    private var isExporting: Bool { if case .running = model.exportState { return true }; return false }
    private var cloudBusy: Bool { app.cloudProjectID == model.dir.lastPathComponent && app.cloud.phase.busy }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            preview.padding(.bottom, previewInset).frame(maxHeight: .infinity)
            transport
                .onGeometryChange(for: CGFloat.self, of: { $0.frame(in: .global).minY }) { controlsTop = $0 }
            CaptionTimeline(model: model, engine: engine)
                .frame(height: CaptionTimeline.preferredHeight)
                .overlay(alignment: .top) {
                    // Transcription progress (or why it stopped) sits over the captions lane, not over the video.
                    if app.transcribing != nil || app.transcribeFailure != nil {
                        TranscribeStatusCard().padding(.horizontal, 10).padding(.top, 4)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
                .animation(.snappy(duration: 0.25), value: app.transcribing != nil || app.transcribeFailure != nil)
            toolRow
        }
        .background(T.bg.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .overlay {
            if let e = textEditor {
                TextEditorModal(title: "Caption", text: e.text,
                                save: { saveText(e.id, $0, deselect: false) }, outside: { saveText(e.id, $0, deselect: true) }, cancel: { textEditor = nil })
                    .id(e.id).transition(.opacity)
            }
        }
        .overlay {
            if model.exportState != .idle {
                ExportProgressScreen(model: model, engine: engine).transition(.opacity)
            } else if showCloud && cloudBusy {
                CloudProgressScreen(cloud: app.cloud, name: model.name, hide: { showCloud = false }, home: { showCloud = false; app.closeEditor() })
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: model.exportState == .idle)
        .overlay(alignment: .top) {
            if let note {
                Text(note).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white).padding(.horizontal, 14).padding(.vertical, 8)
                    .background(.black.opacity(0.78), in: Capsule()).padding(.top, 58)
                    .task(id: note) { try? await Task.sleep(for: .seconds(2.5)); if self.note == note { withAnimation { self.note = nil } } }
            }
        }
        .sheet(item: $tool) { t in
            Group {
                switch t {
                case .style: StyleToolSheet(model: model, note: { show($0) })
                case .font: FontToolSheet(model: model, note: { show($0) })
                case .words: WordsToolSheet(model: model)
                case .position: PositionToolSheet(model: model)
                case .colors: ColorsToolSheet(model: model)
                case .language: LanguageToolSheet(model: model) { lang in
                    tool = nil
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { Task { await app.transcribe(model, language: lang, keepStyle: true) } }
                }
                }
            }
            .environmentObject(app).environmentObject(settings)
            .preferredColorScheme(settings.appearance.scheme)
            .onGeometryChange(for: CGFloat.self, of: { $0.frame(in: .global).minY }) { y in
                withAnimation(.snappy(duration: 0.25)) { sheetTop = y }
            }
            .onDisappear { withAnimation(.snappy(duration: 0.25)) { sheetTop = nil } }
        }
        .fullScreenCover(isPresented: $showExport) {
            ExportFlowView(model: model) { cloud in
                showExport = false
                if cloud { showCloud = true } else { DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { app.startExport() } }
            }
            .environmentObject(app).environmentObject(settings)
            .preferredColorScheme(settings.appearance.scheme)
        }
        .alert("Rename video", isPresented: $renaming) {
            TextField("Name", text: $renameDraft)
            Button("Save") { try? model.renameProject(renameDraft, source: "you") }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Delete “\(model.name)”?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete video project", role: .destructive) { app.deleteOpenProject() }
        } message: { Text("The project is removed from this iPhone. Videos you exported stay in Photos.") }
        .onAppear { engine.setMuted(muted) }
        .onChange(of: model.canvas) { _, _ in Task { await engine.open(model) } }
        .onChange(of: model.selection) { _, id in
            // Selecting a caption on the timeline shows it: jump into it if it isn't on screen.
            guard let id, let i = EditorModel.captionIndex(id), model.captionPages.indices.contains(i) else { return }
            let p = model.captionPages[i]
            let s = (p["startMs"]?.number ?? 0) / 1000, e = s + (p["durationMs"]?.number ?? 0) / 1000
            if model.playheadSeconds < s || model.playheadSeconds >= e {
                engine.pause()
                let f = min(model.totalFrames - 1, Int(((s + min(0.05, (e - s) / 2)) * model.fps).rounded()))
                model.playheadFrame = f; engine.scrub(to: f)
            }
        }
        #if DEBUG
        .task {
            // Screenshot hooks: `-debugEditor style|font|words|position|colors|language|export|select`.
            // `-debugSeek 30` moves the playhead first (seconds).
            let seekTo = UserDefaults.standard.double(forKey: "debugSeek")
            if seekTo > 0 {
                try? await Task.sleep(for: .seconds(2))
                for _ in 0..<40 where !engine.ready { try? await Task.sleep(for: .milliseconds(250)) }
                let f = min(model.totalFrames - 1, Int(seekTo * model.fps)); model.playheadFrame = f; engine.scrub(to: f)
            }
            // `-debugCaptionSize 150`, `-debugCaptionFont Bangers`, `-debugCaptionLook YES` (box, outline, spoken-word box): style hooks.
            let d = UserDefaults.standard
            if d.double(forKey: "debugCaptionSize") > 0, let b = model.captionSizeBase() { try? model.setCaptionFontSize(d.double(forKey: "debugCaptionSize"), from: b, source: "you") }
            if let f = d.string(forKey: "debugCaptionFont") { try? model.setCaptionFont(f, source: "you") }
            if d.bool(forKey: "debugCaptionLook") {
                try? model.setCaptionBox("#000000", source: "you"); try? model.setCaptionOutline("#FF4D6D", source: "you")
                try? model.setCaptionSpokenHighlight(mode: "highlight", color: "#2E7DFF", source: "you")
            }
            guard let v = UserDefaults.standard.string(forKey: "debugEditor") else { return }
            try? await Task.sleep(for: .seconds(2.5))
            switch v {
            case "export": showExport = true
            case "txrun": app.transcribing = "Listening to your video…"; app.transcribeProgress = 0.42
            case "txfail": app.transcribeFailure = TranscribeFailure(message: "Transcribing on this iPhone didn't finish. Try again, or transcribe in the cloud.", cloud: false)
            case "runexport": app.startExport()
            case "select", "edit", "hide":
                if let i = model.captionPage(at: model.playheadSeconds) ?? (model.captionPages.isEmpty ? nil : 0) {
                    model.selection = "caption-page-\(i)"
                    if v == "edit" { try? await Task.sleep(for: .seconds(1)); openTextEditor("caption-page-\(i)") }
                    if v == "hide" { toggleHidden(i) }
                }
            default: tool = CaptionTool(rawValue: v)
            }
        }
        #endif
    }

    private func show(_ s: String) { withAnimation { note = s } }

    /// Space kept under the preview while a tool sheet covers the controls (a pulled-up sheet covers the video anyway).
    private var previewInset: CGFloat {
        guard tool != nil, let top = sheetTop, controlsTop > 0 else { return 0 }
        let inset = controlsTop - top + 6
        return inset > 0 && inset < controlsTop * 0.6 ? inset : 0
    }

    // MARK: top bar

    private var topBar: some View {
        HStack(spacing: 8) {
            Button { app.closeEditor() } label: { IconCircle(icon: "chevron.left", size: 36, bg: T.surface) }
                .accessibilityLabel("Back to Home")
            Menu {
                Button("Rename", systemImage: "pencil") { renameDraft = model.name; renaming = true }
                Menu("Canvas shape", systemImage: "aspectratio") {
                    ForEach(["9:16", "4:5", "1:1", "16:9"], id: \.self) { a in
                        Button { engine.pause(); try? model.setAspect(a, source: "you") } label: {
                            if model.aspectId == a { Label(a, systemImage: "checkmark") } else { Text(a) }
                        }
                    }
                }
                Button("Delete project", systemImage: "trash", role: .destructive) { engine.pause(); confirmDelete = true }
            } label: {
                HStack(spacing: 5) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(model.name).font(.system(size: 15, weight: .bold)).foregroundStyle(T.text).lineLimit(1)
                        Text("\(model.aspectId), \(fmt(model.duration))").font(.system(size: 11.5, weight: .medium)).foregroundStyle(T.text3)
                    }
                    Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold)).foregroundStyle(T.text3)
                }
                .contentShape(Rectangle())
            }
            .accessibilityLabel("Project \(model.name). Rename, canvas shape or delete")
            Spacer()
            Button { engine.pause(); model.selection = nil; showExport = true } label: {
                HStack(spacing: 6) {
                    Image(systemName: "square.and.arrow.up").font(.system(size: 13, weight: .bold))
                    Text("Export").font(.display(15, .bold))
                }
                .foregroundStyle(T.onAccent).padding(.horizontal, 16).frame(height: 36).background(T.accent, in: Capsule())
            }
            .disabled(app.transcribing != nil)
        }
        .padding(.horizontal, 12).frame(height: 54)
    }

    // MARK: preview

    private var preview: some View {
        ZStack {
            T.canvas
            PreviewView(engine: engine)
                .aspectRatio(model.canvas.width / max(1, model.canvas.height), contentMode: .fit)
                .overlay {
                    if engine.ready && !isExporting && app.transcribing == nil {
                        CaptionCanvasOverlay(model: model, engine: engine, togglePlay: togglePlay) { id in openTextEditor(id) }
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .padding(.vertical, 8)
            if !engine.ready {
                VStack(spacing: 8) {
                    if let e = engine.loadError { Text(e).font(.system(size: 13)).foregroundStyle(T.text2).multilineTextAlignment(.center).padding() }
                    else { ProgressView(); Text("Loading preview…").font(.caption).foregroundStyle(T.text2) }
                }
            }
            if engine.ready && !model.hasCaptions && app.transcribing == nil && app.transcribeFailure == nil { emptyCaptions }
        }
        .frame(maxWidth: .infinity)
        .clipped()
        .overlay(alignment: .leading) {
            // Caption size: a rail at the left edge while a caption is selected (like the AI Editor's text size rail).
            if selectedCaption != nil, engine.ready, !model.playing, !isExporting, app.transcribing == nil {
                CaptionSizeRail(model: model, engine: engine).padding(.vertical, 28).padding(.leading, 8)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: selectedCaption != nil)
        .overlay(alignment: .bottomTrailing) {
            Button { muted.toggle(); engine.setMuted(muted) } label: {
                Image(systemName: muted ? "speaker.slash.fill" : "speaker.wave.2.fill").font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                    .frame(width: 32, height: 32).background(.black.opacity(0.5), in: Circle())
            }
            .accessibilityLabel(muted ? "Sound off" : "Sound on")
            .padding(14)
        }
    }

    private var emptyCaptions: some View {
        VStack(spacing: 10) {
            Text("No captions yet").font(.display(17, .bold)).foregroundStyle(.white)
            Button {
                Task { await app.transcribe(model, language: model.meta.language ?? settings.language, keepStyle: false) }
            } label: {
                Label("Add captions", systemImage: "captions.bubble.fill").font(.display(15, .bold)).foregroundStyle(T.navy)
                    .padding(.horizontal, 18).frame(height: 42).background(.white, in: Capsule())
            }
        }
        .padding(18)
        .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func togglePlay() { model.playing ? engine.pause() : engine.play() }

    // MARK: transport

    private var transport: some View {
        HStack(spacing: 4) {
            HStack(spacing: 0) {
                Text(timecode(model.playheadSeconds)).foregroundStyle(T.text)
                Text(" / \(timecode(model.duration))").foregroundStyle(T.text3)
            }
            .font(.system(size: 12, weight: .semibold, design: .monospaced)).lineLimit(1).fixedSize()
            .frame(maxWidth: .infinity, alignment: .leading)
            Button(action: togglePlay) {
                Image(systemName: model.playing ? "pause.fill" : "play.fill").font(.system(size: 18, weight: .bold)).foregroundStyle(T.onAccent)
                    .frame(width: 46, height: 46).background(T.accent, in: Circle())
            }
            .accessibilityLabel(model.playing ? "Pause" : "Play")
            HStack(spacing: 2) {
                Button { model.undo() } label: { Image(systemName: "arrow.uturn.backward").frame(width: 40, height: 40) }.disabled(!model.canUndo)
                    .accessibilityLabel("Undo")
                Button { model.redo() } label: { Image(systemName: "arrow.uturn.forward").frame(width: 40, height: 40) }.disabled(!model.canRedo)
                    .accessibilityLabel("Redo")
            }
            .font(.system(size: 16, weight: .semibold)).foregroundStyle(T.text)
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.horizontal, 16).frame(height: 56)
    }

    // MARK: tools

    private var toolRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                toolButton("Edit text", "character.cursor.ibeam") { editTextTool() }
                if let i = selectedCaption {
                    let hidden = model.isCaptionHidden(i)
                    toolButton(hidden ? "Show" : "Hide", hidden ? "eye" : "eye.slash") { toggleHidden(i) }
                        .transition(.opacity.combined(with: .scale(scale: 0.9)))
                }
                toolButton("Style", "paintpalette", .style) { tool = .style }
                toolButton("Font", "textformat", .font) { tool = .font }
                toolButton("Words", "text.word.spacing", .words) { tool = .words }
                toolButton("Position", "arrow.up.and.down.text.horizontal", .position) { tool = .position }
                toolButton("Colors", "drop.halffull", .colors) { tool = .colors }
                toolButton("Language", "globe", .language) { tool = .language }
            }
            .padding(.horizontal, 8)
            .animation(.snappy(duration: 0.2), value: selectedCaption != nil)
        }
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .padding(.top, 6).padding(.bottom, 2)
        .background(T.surface.ignoresSafeArea(edges: .bottom).overlay(alignment: .top) { Rectangle().fill(T.stroke).frame(height: 1) })
        .disabled(app.transcribing != nil)
    }

    /// One tool: a fixed-width cell (icon over a label that never shrinks or clips), like the AI Editor's tool row. The width
    /// leaves part of the next tool showing at the edge, so the row reads as scrollable.
    private func toolButton(_ title: String, _ icon: String, _ sheet: CaptionTool? = nil, action: @escaping () -> Void) -> some View {
        let open = sheet != nil && tool == sheet
        let enabled = model.hasCaptions || title == "Language"
        return Button { engine.pause(); action() } label: {
            VStack(spacing: 5) {
                Image(systemName: icon).font(.system(size: 19, weight: .medium)).frame(height: 24)
                Text(title).font(.system(size: 11, weight: .semibold)).lineLimit(1).fixedSize()
            }
            .foregroundStyle(open ? T.accent : enabled ? T.text : T.text3)
            .frame(width: 56, height: 56)
            .background(open ? T.accentSoft : .clear, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }

    /// The caption segment selected on the canvas or the timeline.
    private var selectedCaption: Int? {
        guard let i = EditorModel.captionIndex(model.selection), model.captionPages.indices.contains(i) else { return nil }
        return i
    }

    private func toggleHidden(_ i: Int) {
        let hide = !model.isCaptionHidden(i)
        do { try model.setCaptionHidden(i, hide, source: "you"); show(hide ? "Caption hidden. Tap Show to bring it back." : "Caption shown") }
        catch { show(error.localizedDescription) }
    }

    private func editTextTool() {
        if let sel = model.selection, EditorModel.captionIndex(sel) != nil { openTextEditor(sel); return }
        if let i = model.captionPage(at: model.playheadSeconds) { model.selection = "caption-page-\(i)"; openTextEditor("caption-page-\(i)") }
        else { show(model.hasCaptions ? "Move to a caption, or tap one on the timeline" : "Add captions first") }
    }

    private func openTextEditor(_ id: String) {
        guard let i = EditorModel.captionIndex(id), model.captionPages.indices.contains(i) else { return }
        engine.pause()
        textEditor = (id, model.captionPages[i]["text"]?.string ?? "")
    }

    private func saveText(_ id: String, _ text: String, deselect: Bool) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        textEditor = nil
        if let i = EditorModel.captionIndex(id), model.captionPages.indices.contains(i), !t.isEmpty, t != model.captionPages[i]["text"]?.string {
            do { try model.editCaptionText(i, text: t, source: "you") } catch { show(error.localizedDescription) }
        }
        if deselect { model.selection = nil }
    }
}

/// 0:01.19: minutes, seconds and hundredths.
func timecode(_ s: Double) -> String {
    let s = max(0, s.isFinite ? s : 0)
    let whole = Int(s), hundredths = Int(((s - Double(whole)) * 100).rounded(.down))
    return String(format: "%d:%02d.%02d", whole / 60, whole % 60, hundredths)
}
