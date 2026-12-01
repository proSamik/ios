import SwiftUI

/// Three steps, then Home: Welcome, caption style, spoken language. No sign-in or paywall here.
struct OnboardingFlow: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var settings: AppSettings
    @State private var step = 0
    @State private var query = ""

    var body: some View {
        VStack(spacing: 0) {
            if step > 0 { topBar }
            Group {
                switch step {
                case 0: welcome
                case 1: style
                default: language
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .opacity))
        }
        .background(T.bg.ignoresSafeArea())
        .animation(.snappy(duration: 0.3), value: step)
        #if DEBUG
        .onAppear { let s = UserDefaults.standard.integer(forKey: "debugOnboardingStep"); if s > 0 { step = min(2, s) } }
        #endif
    }

    private var topBar: some View {
        HStack(spacing: 12) {
            Button { step -= 1 } label: { IconCircle(icon: "chevron.left", size: 36, bg: T.surface) }
                .accessibilityLabel("Back")
            HStack(spacing: 5) {
                ForEach(0..<3, id: \.self) { i in
                    Capsule().fill(i <= step ? T.accent : T.surface3).frame(height: 5)
                }
            }
            Text("\(step + 1)/3").font(.system(size: 13, weight: .bold, design: .rounded)).foregroundStyle(T.text3).monospacedDigit()
        }
        .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 4)
    }

    private func heading(_ title: String, _ subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.display(28, .heavy)).foregroundStyle(T.text)
            Text(subtitle).font(.system(size: 15)).foregroundStyle(T.text2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20).padding(.top, 14)
    }

    // MARK: 01 Welcome

    private var welcome: some View {
        VStack(spacing: 0) {
            // Real caption styles up front: three preset stills on a light cyan band.
            ZStack {
                T.welcomeBand.ignoresSafeArea(edges: .top)
                HStack(spacing: -18) {
                    presetCard("ivory-spotlight", width: 128).rotationEffect(.degrees(-5)).offset(y: 14)
                    presetCard("bold-clean", width: 176, lift: true).zIndex(1)
                    presetCard("serif-storyteller", width: 128).rotationEffect(.degrees(5)).offset(y: 14)
                }
                .padding(.top, 24)
            }
            .frame(maxHeight: .infinity)
            .clipped()
            .ignoresSafeArea(edges: .top)
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    SubclipLogo(size: 30)
                    Wordmark(size: 19)
                    Text("Viral Captions").font(.system(size: 16, weight: .medium)).foregroundStyle(T.text2)
                }
                Text("Captions people stop for.").font(.display(36, .heavy)).foregroundStyle(T.text)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Word-by-word captions in your style, ready in about a minute.").font(.system(size: 16)).foregroundStyle(T.text2)
                    .fixedSize(horizontal: false, vertical: true)
                welcomeChip("character.bubble", "99 languages")
                PrimaryButton(title: "Get started") { step = 1 }.padding(.top, 8)
            }
            .padding(.horizontal, 22).padding(.top, 20).padding(.bottom, 12)
        }
    }

    /// One caption style preview (still poster, no playback), cropped at the bottom so the preview's
    /// "Made with Subclip.app" mark is cut off.
    private func presetCard(_ id: String, width: CGFloat, lift: Bool = false) -> some View {
        let full = width * 16 / 9
        return AsyncImage(url: CaptionPresets.find(id)?.thumbnail) { $0.resizable().scaledToFill() } placeholder: { T.surface2 }
            .frame(width: width, height: full)
            .frame(width: width, height: full * 0.9, alignment: .top)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(.white, lineWidth: lift ? 4 : 0))
            .shadow(color: .black.opacity(lift ? 0.25 : 0.12), radius: lift ? 18 : 8, y: 8)
            .accessibilityHidden(true)
    }

    private func welcomeChip(_ icon: String, _ text: String) -> some View {
        Label(text, systemImage: icon)
            .font(.system(size: 13, weight: .semibold)).foregroundStyle(T.accent)
            .padding(.horizontal, 11).frame(height: 30)
            .background(T.accentSoft, in: Capsule())
            .lineLimit(1).fixedSize()
    }

    // MARK: 02 Caption style

    private var style: some View {
        VStack(spacing: 0) {
            heading("Pick your caption style", "This is how captions look on new videos. Change it any time.")
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 12) {
                    ForEach(CaptionPresets.all) { p in
                        Button { settings.captionStyle = p.id } label: {
                            StyleTile(preset: p, selected: settings.captionStyle == p.id, playing: settings.captionStyle == p.id)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 20).padding(.vertical, 16)
            }
            footer(title: "Continue", enabled: true) { step = 2 }
        }
    }

    // MARK: 03 Spoken language

    private var language: some View {
        VStack(spacing: 0) {
            heading("What language do you speak?", "Captions are written in the language spoken in your videos.")
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Button { settings.language = "auto" } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "waveform.badge.magnifyingglass").font(.system(size: 18, weight: .semibold)).foregroundStyle(T.accent)
                                .frame(width: 40, height: 40).background(T.accentSoft, in: Circle())
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text("Auto-detect").font(.system(size: 16, weight: .bold)).foregroundStyle(T.text)
                                    Text("Recommended").font(.system(size: 11, weight: .bold)).foregroundStyle(T.onAccent)
                                        .padding(.horizontal, 7).padding(.vertical, 2).background(T.accent, in: Capsule())
                                }
                                Text("Uses your iPhone's language").font(.system(size: 13)).foregroundStyle(T.text2)
                            }
                            Spacer()
                            RadioDot(on: settings.language == "auto")
                        }
                        .padding(14)
                        .background(T.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(settings.language == "auto" ? T.accent : T.stroke, lineWidth: settings.language == "auto" ? 2 : 1))
                    }
                    .buttonStyle(.plain)
                    SectionLabel(text: "Popular")
                    FlowChips(items: LanguageOption.popular.map { ($0.id, $0.name) }, selected: settings.language) { settings.language = $0 }
                    SectionLabel(text: "All languages")
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass").foregroundStyle(T.text3)
                        TextField("Search languages", text: $query).foregroundStyle(T.text).autocorrectionDisabled()
                    }
                    .padding(.horizontal, 14).frame(height: 44)
                    .background(T.surface, in: Capsule()).overlay(Capsule().stroke(T.stroke, lineWidth: 1))
                    LanguageList(query: query, selected: settings.language) { settings.language = $0 }
                }
                .padding(.horizontal, 20).padding(.vertical, 16)
            }
            footer(title: "Start captioning", enabled: true) {
                Telemetry.capture("onboarding_done", ["style": settings.captionStyle, "language": settings.language])
                settings.onboarded = true
            }
        }
    }

    private func footer(title: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        PrimaryButton(title: title, enabled: enabled, action: action)
            .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 8)
            .background(T.bg)
    }
}

/// Wrapping chips (popular languages).
struct FlowChips: View {
    let items: [(id: String, title: String)]
    let selected: String
    let pick: (String) -> Void
    var body: some View {
        FlowLayout(spacing: 8) {
            ForEach(items, id: \.id) { it in Chip(title: it.title, selected: it.id == selected) { pick(it.id) } }
        }
    }
}

struct FlowLayout: Layout {
    var spacing: CGFloat = 8
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 360
        var x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0
        for s in subviews {
            let sz = s.sizeThatFits(.unspecified)
            if x + sz.width > width, x > 0 { x = 0; y += row + spacing; row = 0 }
            x += sz.width + spacing; row = max(row, sz.height)
        }
        return CGSize(width: width, height: y + row)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, row: CGFloat = 0
        for s in subviews {
            let sz = s.sizeThatFits(.unspecified)
            if x + sz.width > bounds.maxX, x > bounds.minX { x = bounds.minX; y += row + spacing; row = 0 }
            s.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(sz))
            x += sz.width + spacing; row = max(row, sz.height)
        }
    }
}

/// Every language, filtered by the search; on-device support is marked.
struct LanguageList: View {
    let query: String
    let selected: String
    let pick: (String) -> Void
    private var shown: [LanguageOption] {
        let q = query.trimmingCharacters(in: .whitespaces)
        let all = LanguageOption.all.filter { $0.id != "auto" }
        return q.isEmpty ? all : all.filter { $0.name.localizedCaseInsensitiveContains(q) || $0.id.hasPrefix(q.lowercased()) }
    }
    var body: some View {
        LazyVStack(spacing: 0) {
            ForEach(shown) { l in
                Button { pick(l.id) } label: {
                    HStack {
                        Text(l.name).font(.system(size: 16)).foregroundStyle(T.text)
                        Spacer()
                        if l.id == selected { Image(systemName: "checkmark").font(.system(size: 15, weight: .bold)).foregroundStyle(T.accent) }
                    }
                    .padding(.horizontal, 14).frame(height: 48).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if l.id != shown.last?.id { Divider().overlay(T.stroke).padding(.leading, 14) }
            }
        }
        .background(T.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(T.stroke, lineWidth: 1))
    }
}
