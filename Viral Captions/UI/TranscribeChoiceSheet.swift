import AVFoundation
import SwiftUI

/// After picking a video: where to transcribe it and in which language, then "Start captioning".
/// On this iPhone is free, private and works offline. In the cloud sends only the sound to subclip.app (Whisper, any
/// language), costs 1 credit per minute of video and needs a pass (CloudTranscriber). The choice is saved as
/// settings.transcribeOn, the same setting as Settings > Captions > Transcribe on.
struct TranscribeChoiceSheet: View {
    let video: PendingVideo
    @EnvironmentObject var app: AppState
    @EnvironmentObject var settings: AppSettings
    @Environment(\.dismiss) private var dismiss
    @State private var thumb: UIImage?
    @State private var language = "auto"
    @State private var pickingLanguage = false
    @State private var seconds: Double?
    private var cloud: Bool { settings.transcribeOn == .cloud }
    private var languageOK: Bool { cloud || MediaInsight.supports(language) }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Button { dismiss() } label: { IconCircle(icon: "xmark", size: 36, bg: T.surface) }.accessibilityLabel("Close")
                Spacer()
            }
            HStack(spacing: 14) {
                Group { if let thumb { Image(uiImage: thumb).resizable().scaledToFill() } else { T.surface2 } }
                    .frame(width: 66, height: 104).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                VStack(alignment: .leading, spacing: 4) {
                    Text("Caption this video").font(.display(24, .heavy)).foregroundStyle(T.text)
                    Text(video.name).font(.system(size: 14)).foregroundStyle(T.text2).lineLimit(1)
                    Label(settings.newVideoAspect == "auto" ? "\(settings.styleName) style" : "\(settings.canvasDefaults.aspect), \(settings.styleName) style", systemImage: "captions.bubble").font(.system(size: 13, weight: .medium)).foregroundStyle(T.text3)
                }
            }
            SectionLabel(text: "Transcribe")
            VStack(spacing: 10) {
                Button { settings.transcribeOn = .iphone } label: {
                    option(icon: "iphone", title: "On this iPhone", detail: "Free, private, works offline", on: !cloud, available: true)
                }
                .buttonStyle(.plain).accessibilityAddTraits(!cloud ? .isSelected : [])
                Button { settings.transcribeOn = .cloud } label: {
                    option(icon: "icloud", title: "In the cloud", detail: "Faster and more accurate, \(seconds.map { CloudTranscriber.creditsText(seconds: $0) } ?? "uses credits")", on: cloud, available: true)
                }
                .buttonStyle(.plain).accessibilityAddTraits(cloud ? .isSelected : [])
            }
            SectionLabel(text: "Spoken language")
            Button { pickingLanguage = true } label: {
                HStack {
                    Image(systemName: "globe").foregroundStyle(T.accent)
                    Text(LanguageOption.name(language)).font(.system(size: 16, weight: .semibold)).foregroundStyle(T.text)
                    Spacer()
                    if !languageOK { Text("Not on this iPhone").font(.system(size: 12, weight: .semibold)).foregroundStyle(T.warn) }
                    Image(systemName: "chevron.right").font(.system(size: 13, weight: .bold)).foregroundStyle(T.text3)
                }
                .padding(.horizontal, 16).frame(height: 54)
                .background(T.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(T.stroke, lineWidth: 1))
            }
            .buttonStyle(.plain)
            Spacer(minLength: 0)
            if !app.signedIn && !app.skipGates {
                Label(cloud ? "You'll sign in first, then get a pass for credits." : "You'll sign in first. It's free.", systemImage: "person.crop.circle")
                    .font(.system(size: 13)).foregroundStyle(T.text2).frame(maxWidth: .infinity)
            } else if cloud && !app.hasPass && !app.skipGates {
                Label("The cloud uses credits from a pass.", systemImage: "sparkles").font(.system(size: 13)).foregroundStyle(T.text2).frame(maxWidth: .infinity)
            }
            PrimaryButton(title: "Start captioning", icon: "captions.bubble.fill", enabled: languageOK) {
                settings.language = language
                app.startCaptioning(video, language: language)
            }
        }
        .padding(20)
        .background(T.bg.ignoresSafeArea())
        .task { language = settings.language; thumb = await ProjectThumb.frame(of: video.url) }
        .task { if let d = try? await AVURLAsset(url: video.url).load(.duration).seconds, d.isFinite, d > 0 { seconds = d } }
        .sheet(isPresented: $pickingLanguage) {
            LanguagePickerSheet(selected: language) { language = $0; pickingLanguage = false }
                .presentationDetents([.large]).preferredColorScheme(settings.appearance.scheme)
        }
    }

    private func option(icon: String, title: String, detail: String, on: Bool, available: Bool) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 17, weight: .semibold)).foregroundStyle(available ? T.accent : T.text3)
                .frame(width: 40, height: 40).background(available ? T.accentSoft : T.surface2, in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 16, weight: .bold)).foregroundStyle(available ? T.text : T.text3)
                Text(detail).font(.system(size: 13)).foregroundStyle(T.text2)
            }
            Spacer()
            if available { RadioDot(on: on) }
        }
        .padding(14)
        .background(on ? T.accentSoft : T.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(on ? T.accent : T.stroke, lineWidth: on ? 2 : 1))
        .opacity(available ? 1 : 0.7)
        .accessibilityElement(children: .combine)
    }
}

/// Auto-detect, popular chips and every language with search.
struct LanguagePickerSheet: View {
    let selected: String
    var title = "Spoken language"
    let pick: (String) -> Void
    @State private var query = ""
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(title).font(.display(24, .heavy)).foregroundStyle(T.text)
                Chip(title: "Auto-detect (recommended)", icon: "waveform", selected: selected == "auto") { pick("auto") }
                SectionLabel(text: "Popular")
                FlowChips(items: LanguageOption.popular.map { ($0.id, $0.name) }, selected: selected, pick: pick)
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(T.text3)
                    TextField("Search languages", text: $query).foregroundStyle(T.text).autocorrectionDisabled()
                }
                .padding(.horizontal, 14).frame(height: 44)
                .background(T.surface, in: Capsule()).overlay(Capsule().stroke(T.stroke, lineWidth: 1))
                LanguageList(query: query, selected: selected, pick: pick)
            }
            .padding(20)
        }
        .background(T.bg.ignoresSafeArea())
    }
}
