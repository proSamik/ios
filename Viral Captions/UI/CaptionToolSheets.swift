import SwiftUI

private struct SheetHeader: View {
    let title: String
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        HStack {
            Text(title).font(.display(20, .heavy)).foregroundStyle(T.text)
            Spacer()
            Button { dismiss() } label: { Text("Done").font(.system(size: 15, weight: .bold)).foregroundStyle(T.accent) }
        }
    }
}

/// Style: every preset (posters, the selected one plays) plus quick controls for words and position.
struct StyleToolSheet: View {
    @EnvironmentObject var app: AppState
    @ObservedObject var model: EditorModel
    let note: (String) -> Void
    @State private var busy: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                SheetHeader(title: "Style")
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
            .padding(20)
        }
        .background(T.bg.ignoresSafeArea())
        .presentationDetents([.medium, .large])
    }

    private func apply(_ p: CaptionPreset) {
        guard p.id != model.captionPresetID else { return }
        busy = p.id
        Task {
            defer { busy = nil }
            do {
                let r = try await Captions.restyle(model, preset: p.id, positionY: model.captionY, source: "you")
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
        VStack(alignment: .leading, spacing: 16) {
            SheetHeader(title: "Words per line")
            Text("How many words show at once. One word at a time hits hardest.").font(.system(size: 14)).foregroundStyle(T.text2)
            WordsPicker(model: model)
            Spacer(minLength: 0)
        }
        .padding(20)
        .background(T.bg.ignoresSafeArea())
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
        VStack(alignment: .leading, spacing: 16) {
            SheetHeader(title: "Position")
            Text("Bottom keeps captions clear of the buttons on the apps you post to. You can also drag them on the video.")
                .font(.system(size: 14)).foregroundStyle(T.text2)
            PositionPicker(model: model)
            Spacer(minLength: 0)
        }
        .padding(20)
        .background(T.bg.ignoresSafeArea())
    }
}

struct ColorsToolSheet: View {
    @ObservedObject var model: EditorModel
    static let swatches = ["#FFFFFF", "#FDE638", "#26C9D5", "#FF4D6D", "#7CFF6B", "#FF9F1C", "#B794F6", "#000000"]
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SheetHeader(title: "Colors")
            SectionLabel(text: "Text")
            row(current: model.captionTextColor) { try? model.setCaptionColors(text: $0, highlight: nil, source: "you") }
            SectionLabel(text: "Highlight (key words)")
            row(current: model.captionHighlightColor) { try? model.setCaptionColors(text: nil, highlight: $0, source: "you") }
            Spacer(minLength: 0)
        }
        .padding(20)
        .background(T.bg.ignoresSafeArea())
    }

    private func row(current: String?, pick: @escaping (String) -> Void) -> some View {
        HStack(spacing: 10) {
            ForEach(Self.swatches, id: \.self) { hex in
                let on = current?.uppercased() == hex
                Button { pick(hex) } label: {
                    Circle().fill(Color(hexString: hex) ?? .white).frame(width: 34, height: 34)
                        .overlay(Circle().stroke(T.stroke, lineWidth: 1))
                        .overlay(Circle().stroke(on ? T.highlight : .clear, lineWidth: 3).padding(-5))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(hex)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .frame(maxWidth: .infinity)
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
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    SheetHeader(title: "Language")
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
                .padding(20)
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
        .presentationDetents([.large])
        .onAppear { picked = model.meta.language ?? settings.language }
    }
}
