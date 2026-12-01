import SwiftUI

/// Header of every caption tool sheet (the AI Editor's tool sheets): title on the left, a check on the right that closes it.
struct SheetHeader: View {
    let title: String
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        HStack(spacing: 8) {
            Text(title).font(.display(18, .bold)).foregroundStyle(T.text).lineLimit(1)
            Spacer(minLength: 8)
            Button { dismiss() } label: {
                Image(systemName: "checkmark").font(.system(size: 15, weight: .bold)).foregroundStyle(T.onAccent)
                    .frame(width: 34, height: 34).background(T.accent, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Done")
        }
        .frame(height: 44)
    }
}

extension View {
    /// How every caption tool sheet sits: low enough that the video stays visible above it, the editor behind it stays
    /// usable (move or select captions while the sheet is open), and it can be pulled up when it has more to show.
    func captionToolSheet(_ detents: Set<PresentationDetent> = [.medium, .large], interactUpThrough: PresentationDetent = .medium) -> some View {
        self.presentationDetents(detents)
            .presentationBackgroundInteraction(.enabled(upThrough: interactUpThrough))
            .presentationContentInteraction(.scrolls)
            .presentationDragIndicator(.visible)
            .presentationCornerRadius(24)
            .presentationBackground(T.bg)
    }
}

/// Style: every preset (posters, the selected one plays) plus quick controls for words and position.
struct StyleToolSheet: View {
    @EnvironmentObject var app: AppState
    @ObservedObject var model: EditorModel
    let note: (String) -> Void
    @State private var busy: String?

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: "Style").padding(.horizontal, 20).padding(.top, 14)
            ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 12) {
                    ForEach(CaptionPresets.all) { p in
                        Button { apply(p) } label: {
                            StyleTile(preset: p, selected: model.captionPresetID == p.id, playing: model.captionPresetID == p.id)
                                .overlay { if busy == p.id { ProgressView().tint(.white) } }
                        }
                        .buttonStyle(.plain).disabled(busy != nil || !model.hasCaptions)
                    }
                }
                if model.hasCaptions {
                    SectionLabel(text: "Words per line")
                    WordsPicker(model: model)
                    SectionLabel(text: "Position")
                    PositionPicker(model: model)
                } else {
                    Text("Add captions first, then pick their style.").font(.system(size: 14)).foregroundStyle(T.text2)
                }
            }
            .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 20)
            }
        }
        .background(T.bg.ignoresSafeArea())
        .captionToolSheet()
    }

    private func apply(_ p: CaptionPreset) {
        guard p.id != model.captionPresetID else { return }
        busy = p.id
        Task {
            defer { busy = nil }
            do {
                let r = try await Captions.restyle(model, preset: p.id, positionY: model.captionY, positionX: model.captionX, source: "you")
                if let n = r["note"] as? String { note(n) }
            } catch { note(error.localizedDescription) }
        }
    }
}

struct WordsPicker: View {
    @ObservedObject var model: EditorModel
    var body: some View {
        HStack(spacing: 8) {
            ForEach(1...6, id: \.self) { n in
                let on = model.wordsPerLine == n
                Button { try? model.setWordsPerLine(n, source: "you") } label: {
                    Text("\(n)").font(.display(18, .bold)).foregroundStyle(on ? T.onAccent : T.text)
                        .frame(maxWidth: .infinity).frame(height: 48)
                        .background(on ? T.accent : T.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(on ? .clear : T.stroke, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(n == 1 ? "One word at a time" : "\(n) words per line")
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }
}

struct WordsToolSheet: View {
    @ObservedObject var model: EditorModel
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SheetHeader(title: "Words per line")
            Text("How many words show at once. One word at a time hits hardest.").font(.system(size: 14)).foregroundStyle(T.text2)
            WordsPicker(model: model)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20).padding(.top, 14)
        .background(T.bg.ignoresSafeArea())
        .captionToolSheet([.height(214)], interactUpThrough: .height(214))
    }
}

struct PositionPicker: View {
    @EnvironmentObject var settings: AppSettings
    @ObservedObject var model: EditorModel
    private var spots: [(String, String, Double)] {
        [("Top", "rectangle.tophalf.inset.filled", 22), ("Middle", "rectangle.center.inset.filled", 50),
         ("Bottom", "rectangle.bottomhalf.inset.filled", model.aspectId == settings.canvasDefaults.aspect ? settings.canvasDefaults.captionY : (model.canvas.height > model.canvas.width ? 65 : 80))]
    }
    var body: some View {
        HStack(spacing: 10) {
            ForEach(spots, id: \.0) { s in
                let on = abs(model.captionY - s.2) < 6
                Button { try? model.setCaptionY(s.2, source: "you") } label: {
                    VStack(spacing: 6) {
                        Image(systemName: s.1).font(.system(size: 24, weight: .medium))
                        Text(s.0).font(.system(size: 13, weight: .bold))
                    }
                    .foregroundStyle(on ? T.onAccent : T.text)
                    .frame(maxWidth: .infinity).frame(height: 84)
                    .background(on ? T.accent : T.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(on ? .clear : T.stroke, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }
}

struct PositionToolSheet: View {
    @ObservedObject var model: EditorModel
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SheetHeader(title: "Position")
            Text("Bottom keeps captions clear of the buttons on the apps you post to. You can also drag them on the video, and pinch to size them.")
                .font(.system(size: 14)).foregroundStyle(T.text2).fixedSize(horizontal: false, vertical: true)
            PositionPicker(model: model)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20).padding(.top, 14)
        .background(T.bg.ignoresSafeArea())
        .captionToolSheet([.height(268)], interactUpThrough: .height(268))
    }
}

/// Colours for every caption at once: text, key words, the spoken word's highlight, a box behind the caption and an
/// outline. Each row is swatches, then the full colour wheel; rows that can be off start with "No colour".
struct ColorsToolSheet: View {
    @ObservedObject var model: EditorModel
    @State private var error: String?
    static let defaultSpoken = "#FDE638"

    var body: some View {
        let text = model.captionTextColor ?? "#FFFFFF"
        let mode = model.captionSpokenMode
        VStack(spacing: 0) {
            SheetHeader(title: "Colors").padding(.horizontal, 20).padding(.top, 14)
            ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                CaptionColorRow(title: "Text", current: text) { c in run { try model.setCaptionColors(text: c, highlight: nil, source: "you") } }
                CaptionColorRow(title: "Key words", current: model.captionKeyWordsPlain ? nil : model.captionHighlightColor, noneLabel: "Same as text") { c in
                    run { try model.setCaptionColors(text: nil, highlight: c ?? text, source: "you") }
                }
                VStack(alignment: .leading, spacing: 10) {
                    CaptionColorRow(title: "Spoken word", current: model.captionSpokenColor, noneLabel: "No highlight") { c in
                        if let c { setSpoken(mode == "none" ? "emphasis" : mode, c) } else { setSpoken("none", nil) }
                    }
                    if mode != "none" {
                        HStack(spacing: 8) {
                            Chip(title: "Word color", icon: "character", selected: mode == "emphasis") { setSpoken("emphasis", nil) }
                            Chip(title: "Box behind word", icon: "rectangle.fill", selected: mode == "highlight") { setSpoken("highlight", nil) }
                        }
                    }
                }
                CaptionColorRow(title: "Caption box", current: model.captionBoxColor, noneLabel: "No box") { c in run { try model.setCaptionBox(c, source: "you") } }
                CaptionColorRow(title: "Outline", current: model.captionOutlineColor, noneLabel: "No outline") { c in run { try model.setCaptionOutline(c, source: "you") } }
                if let error { Text(error).font(.system(size: 13)).foregroundStyle(T.danger) }
            }
            .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 20)
            }
        }
        .background(T.bg.ignoresSafeArea())
        .captionToolSheet()
    }

    private func run(_ f: () throws -> Void) {
        do { try f(); error = nil } catch { self.error = error.localizedDescription }
    }

    /// Turning the highlight on with no colour of its own (or the text's colour) would show nothing: start from yellow.
    private func setSpoken(_ mode: String, _ color: String?) {
        var color = color
        if mode != "none", color == nil {
            let cur = model.captionStyle?["highlighterColor"]?.string?.uppercased()
            if model.captionSpokenMode == "none" || cur == nil || cur == (model.captionTextColor ?? "#FFFFFF").uppercased() { color = Self.defaultSpoken }
        }
        run { try model.setCaptionSpokenHighlight(mode: mode, color: color, source: "you") }
    }
}

/// One colour choice: optional "No colour" (`pick(nil)`), the swatches, then the system colour wheel for any other colour.
struct CaptionColorRow: View {
    let title: String
    let current: String?
    /// Shown as the first option when the colour can be off.
    var noneLabel: String? = nil
    let pick: (String?) -> Void
    static let swatches = ["#FFFFFF", "#000000", "#FDE638", "#FF9F1C", "#FF4D6D", "#26C9D5", "#2E7DFF"]
    @State private var wheel = Color.white

    private var isCustom: Bool { current.map { c in !Self.swatches.contains(c.uppercased()) } ?? false }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(text: title)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 9) {
                    if let noneLabel {
                        Button { pick(nil) } label: {
                            Image(systemName: "nosign").font(.system(size: 17, weight: .medium)).foregroundStyle(T.text2)
                                .frame(width: 32, height: 32).background(T.surface, in: Circle())
                                .overlay(Circle().stroke(T.stroke, lineWidth: 1))
                                .overlay(Circle().stroke(current == nil ? T.highlight : .clear, lineWidth: 3).padding(-5))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(noneLabel)
                        .accessibilityAddTraits(current == nil ? .isSelected : [])
                    }
                    ForEach(Self.swatches, id: \.self) { hex in
                        let on = current?.uppercased() == hex
                        Button { pick(hex) } label: {
                            Circle().fill(Color(hexString: hex) ?? .white).frame(width: 32, height: 32)
                                .overlay(Circle().stroke(T.stroke, lineWidth: 1))
                                .overlay(Circle().stroke(on ? T.highlight : .clear, lineWidth: 3).padding(-5))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(hex)
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                    ColorPicker("Other colour", selection: Binding(get: { current.flatMap { Color(hexString: $0) } ?? wheel },
                                                                set: { wheel = $0; pick($0.hexString) }), supportsOpacity: false)
                        .labelsHidden()
                        .frame(width: 32, height: 32)
                        .overlay(Circle().stroke(isCustom ? T.highlight : .clear, lineWidth: 3).padding(-5).allowsHitTesting(false))
                        .accessibilityLabel("\(title): other colour")
                }
                .padding(6)
            }
            .padding(.horizontal, -6)
        }
    }
}

extension Color {
    /// "#RRGGBB" for the caption styles.
    var hexString: String {
        let c = UIColor(self).resolvedColor(with: .current)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        c.getRed(&r, green: &g, blue: &b, alpha: &a)
        return String(format: "#%02X%02X%02X", Int((max(0, min(1, r)) * 255).rounded()), Int((max(0, min(1, g)) * 255).rounded()), Int((max(0, min(1, b)) * 255).rounded()))
    }
}

/// Font: one family for every caption word (see EditorModel.setCaptionFont). A half-height sheet like the AI Editor's
/// font picker: the video stays visible above it and each tap applies the font right away; the check closes it.
struct FontToolSheet: View {
    @ObservedObject var model: EditorModel
    let note: (String) -> Void
    @State private var query = ""
    var body: some View {
        VStack(spacing: 10) {
            SheetHeader(title: "Font").padding(.horizontal, 20).padding(.top, 14)
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(T.text3)
                TextField("Search fonts", text: $query).foregroundStyle(T.text).autocorrectionDisabled().textInputAutocapitalization(.never)
                if !query.isEmpty {
                    Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(T.text3) }.buttonStyle(.plain)
                        .accessibilityLabel("Clear search")
                }
            }
            .padding(.horizontal, 14).frame(height: 40)
            .background(T.surface, in: Capsule()).overlay(Capsule().stroke(T.stroke, lineWidth: 1))
            .padding(.horizontal, 20)
            FontPickerView(current: model.captionFont, query: query) { family in
                guard family != model.captionFont else { return }
                do {
                    try model.setCaptionFont(family, source: "you")
                    if !FontCatalog.onDevice.contains(family) { note("\(family) downloads the first time, so it needs a connection") }
                } catch { note(error.localizedDescription) }
            }
        }
        .background(T.bg.ignoresSafeArea())
        .captionToolSheet()
    }
}

/// Language: pick the spoken language, then redo the captions from the speech (replaces the current words).
struct LanguageToolSheet: View {
    @EnvironmentObject var settings: AppSettings
    @ObservedObject var model: EditorModel
    let redo: (String) -> Void
    @State private var picked = "auto"
    @State private var query = ""
    /// Redo follows Settings > Transcribe on (this iPhone or the cloud).
    private var cloud: Bool { settings.transcribeOn == .cloud }

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: "Language").padding(.horizontal, 20).padding(.top, 14)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Captions are rewritten from the speech in this language. Your style stays; word edits are replaced.")
                        .font(.system(size: 14)).foregroundStyle(T.text2)
                    Chip(title: "Auto-detect (recommended)", icon: "waveform", selected: picked == "auto") { picked = "auto" }
                    FlowChips(items: LanguageOption.popular.map { ($0.id, $0.name) }, selected: picked) { picked = $0 }
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass").foregroundStyle(T.text3)
                        TextField("Search languages", text: $query).foregroundStyle(T.text).autocorrectionDisabled()
                    }
                    .padding(.horizontal, 14).frame(height: 44)
                    .background(T.surface, in: Capsule()).overlay(Capsule().stroke(T.stroke, lineWidth: 1))
                    LanguageList(query: query, selected: picked) { picked = $0 }
                }
                .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 20)
            }
            VStack(spacing: 4) {
                if cloud {
                    Text("Transcribed in the cloud, \(CloudTranscriber.creditsText(seconds: model.duration)).").font(.system(size: 12.5)).foregroundStyle(T.text2)
                } else if !MediaInsight.supports(picked) {
                    Text("This iPhone can't transcribe \(LanguageOption.name(picked)).").font(.system(size: 12.5)).foregroundStyle(T.warn)
                }
                PrimaryButton(title: model.hasCaptions ? "Redo captions in \(LanguageOption.name(picked))" : "Caption in \(LanguageOption.name(picked))",
                              icon: "arrow.clockwise", enabled: cloud || MediaInsight.supports(picked)) {
                    settings.language = picked
                    redo(picked)
                }
            }
            .padding(.horizontal, 20).padding(.vertical, 10)
            .background(T.bg)
        }
        .background(T.bg.ignoresSafeArea())
        .captionToolSheet()
        .onAppear { picked = model.meta.language ?? settings.language }
    }
}
