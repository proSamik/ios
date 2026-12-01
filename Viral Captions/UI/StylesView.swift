import SwiftUI

/// One caption style as a 9:16 tile: its poster, and its preview video while selected (`playing`).
struct StyleTile: View {
    let preset: CaptionPreset
    var selected = false
    var playing = false
    var showName = true
    var body: some View {
        VStack(spacing: 6) {
            Color.black
                .aspectRatio(9 / 16, contentMode: .fit)
                .overlay {
                    AsyncImage(url: preset.thumbnail) { phase in
                        if let img = phase.image { img.resizable().scaledToFill() } else { styleFallback }
                    }
                }
                .overlay { if playing { LoopingVideo(url: preset.video) } }
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(selected ? T.highlight : T.stroke, lineWidth: selected ? 3 : 1))
                .overlay(alignment: .topTrailing) {
                    if selected {
                        Image(systemName: "checkmark").font(.system(size: 11, weight: .black)).foregroundStyle(.white)
                            .frame(width: 22, height: 22).background(T.highlight, in: Circle()).padding(7)
                    }
                }
            if showName {
                Text(preset.name).font(.system(size: 13, weight: selected ? .bold : .semibold)).foregroundStyle(selected ? T.text : T.text2).lineLimit(1)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(preset.name) caption style")
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }

    /// Offline: the style's name drawn in its own colour on dark.
    private var styleFallback: some View {
        ZStack {
            LinearGradient(colors: [Color(white: 0.16), Color(white: 0.05)], startPoint: .top, endPoint: .bottom)
            Text(preset.name.uppercased()).font(.system(size: 14, weight: .black, design: .rounded))
                .foregroundStyle(Color(hexString: (preset.style["textColor"] as? String) ?? "#FFFFFF") ?? .white)
                .multilineTextAlignment(.center).padding(6)
        }
    }
}

/// Styles tab: every caption preset. Tap one to see it move and make it the default.
struct StylesView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var settings: AppSettings
    @State private var focused: CaptionPreset?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Styles").font(.display(30, .heavy)).foregroundStyle(T.text)
                Text("Pick the look new videos start with. You can switch styles any time in the editor.")
                    .font(.system(size: 14.5)).foregroundStyle(T.text2)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 14) {
                    ForEach(CaptionPresets.all) { p in
                        Button { focused = p } label: { StyleTile(preset: p, selected: settings.captionStyle == p.id) }.buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal, 18).padding(.top, 8).padding(.bottom, 24)
        }
        .background(T.bg.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .sheet(item: Binding(get: { focused.map { PresetBox(preset: $0) } }, set: { focused = $0?.preset })) { box in
            StyleDetailSheet(preset: box.preset) { focused = nil }
                .environmentObject(app).environmentObject(settings)
                .presentationDetents([.large]).preferredColorScheme(settings.appearance.scheme)
        }
    }
}

struct PresetBox: Identifiable { let preset: CaptionPreset; var id: String { preset.id } }

struct StyleDetailSheet: View {
    @EnvironmentObject var settings: AppSettings
    let preset: CaptionPreset
    let close: () -> Void
    var body: some View {
        VStack(spacing: 16) {
            HStack {
                Text(preset.name).font(.display(24, .heavy)).foregroundStyle(T.text)
                Spacer()
                Button(action: close) { IconCircle(icon: "xmark", size: 34) }.accessibilityLabel("Close")
            }
            StyleTile(preset: preset, selected: false, playing: true, showName: false)
                .frame(maxHeight: 460)
            HStack(spacing: 8) {
                Label("\(preset.maxWords == 1 ? "One word" : "Up to \(preset.maxWords) words") at a time", systemImage: "text.word.spacing")
                if preset.priorityStyles != nil { Label("Key words pop", systemImage: "sparkles") }
            }
            .font(.system(size: 13, weight: .medium)).foregroundStyle(T.text2)
            Spacer(minLength: 0)
            if settings.captionStyle == preset.id {
                Label("Your default style", systemImage: "checkmark.circle.fill").font(.display(16, .bold)).foregroundStyle(T.good).frame(height: 54)
            } else {
                PrimaryButton(title: "Use for new videos") { settings.captionStyle = preset.id; close() }
            }
        }
        .padding(20)
        .background(T.bg.ignoresSafeArea())
    }
}
