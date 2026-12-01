import AVFoundation
import SwiftUI

struct HomeView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var settings: AppSettings
    @Environment(\.colorScheme) private var scheme
    var goTab: (MainTab) -> Void = { _ in }
    @State private var projects: [ProjectSummary] = []
    @State private var pickPhotos = false
    @State private var pickFiles = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                header
                newVideoCard
                recent
            }
            .padding(.horizontal, 18).padding(.top, 6).padding(.bottom, 24)
        }
        .background(T.bg.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .modifier(VideoPickers(photos: $pickPhotos, files: $pickFiles))
        .onAppear(perform: reload)
        .onChange(of: app.showingEditor) { _, open in if !open { reload() } }
        .onReceive(NotificationCenter.default.publisher(for: .projectsChanged)) { _ in reload() }
    }

    private func reload() { projects = ProjectStore.list() }

    private var header: some View {
        HStack(spacing: 10) {
            SubclipLogo(size: 32)
            VStack(alignment: .leading, spacing: 0) {
                Text("Viral Captions").font(.display(18, .heavy)).foregroundStyle(T.text)
                HStack(spacing: 3) { Text("by").font(.system(size: 11, weight: .medium)).foregroundStyle(scheme == .dark ? Color.white : T.text3); Wordmark(size: 11) }
            }
            Spacer()
            creditsPill
        }
        .padding(.top, 4)
    }

    /// Signed in only: credits (or "Get a pass"). Signed out shows nothing; sign-in comes when it's needed.
    @ViewBuilder private var creditsPill: some View {
        if app.signedIn {
            Button { if !app.hasPass { app.sheet = .pass(.settings) } else { goTab(.settings) } } label: {
                HStack(spacing: 5) {
                    if let c = app.purchases.access?.credits {
                        Image(systemName: "bolt.fill").font(.system(size: 12, weight: .bold))
                        Text("\(Int(c.rounded())) credits")
                    } else {
                        Image(systemName: "sparkles").font(.system(size: 12, weight: .bold))
                        Text("Get a pass")
                    }
                }
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(T.accent)
                .padding(.horizontal, 12).frame(height: 32)
                .background(T.accentSoft, in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Credits and pass")
        }
    }

    /// Compact "new video" card (like the AI Editor's start row): title, one line, Photos / Files, a style poster.
    private var newVideoCard: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Caption a new video").font(.display(19, .heavy)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.8)
                    Text("Word-by-word, in your style.").font(.system(size: 13, weight: .medium)).foregroundStyle(.white.opacity(0.85)).lineLimit(1)
                }
                HStack(spacing: 8) {
                    pickButton("Photos", flower: true) { pickPhotos = true }
                    pickButton("Files", "folder") { pickFiles = true }
                }
            }
            captionSample
        }
        .padding(14)
        .background(T.heroGradient, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .shadow(color: T.navy.opacity(0.22), radius: 12, y: 6)
    }

    /// A caption style poster on the hero card, cropped at the bottom so the preview's "Made with" mark is cut off.
    private var captionSample: some View {
        let w: CGFloat = 54, full = w * 16 / 9
        return AsyncImage(url: CaptionPresets.find(settings.captionStyle)?.thumbnail ?? CaptionPresets.find("bold-clean")?.thumbnail) {
            $0.resizable().scaledToFill()
        } placeholder: { Color.white.opacity(0.15) }
            .frame(width: w, height: full)
            .frame(width: w, height: full * 0.9, alignment: .top)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(.white.opacity(0.6), lineWidth: 2))
            .rotationEffect(.degrees(4))
            .accessibilityHidden(true)
    }

    private func pickButton(_ title: String, _ icon: String = "", flower: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if flower { PhotosFlower(size: 20) } else { Image(systemName: icon) }
                Text(title)
            }
                .font(.display(15, .bold)).foregroundStyle(T.navy)
                .frame(maxWidth: .infinity).frame(height: 40)
                .background(.white, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Pick from \(title)")
    }

    @ViewBuilder private var recent: some View {
        HStack {
            Text("Recent").font(.display(20)).foregroundStyle(T.text)
            Spacer()
            if projects.count > 4 { Button("See all") { goTab(.projects) }.font(.system(size: 14, weight: .semibold)).foregroundStyle(T.accent) }
        }
        if projects.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "captions.bubble").font(.system(size: 28)).foregroundStyle(T.text3)
                Text("Your captioned videos show up here.").font(.system(size: 14)).foregroundStyle(T.text2)
            }
            .frame(maxWidth: .infinity).padding(.vertical, 34)
            .background(T.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(T.stroke, style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
        } else {
            ProjectGrid(projects: Array(projects.prefix(6)))
        }
    }
}

struct ProjectGrid: View {
    @EnvironmentObject var app: AppState
    let projects: [ProjectSummary]
    var selecting = false
    var selected: Binding<Set<String>>? = nil
    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 16) {
            ForEach(projects) { p in
                Button {
                    if selecting, let selected {
                        if selected.wrappedValue.contains(p.id) { selected.wrappedValue.remove(p.id) } else { selected.wrappedValue.insert(p.id) }
                    } else {
                        Task { do { try await app.open(p.dir) } catch { app.toast = error.localizedDescription } }
                    }
                } label: {
                    ProjectCard(project: p, status: app.status(of: p), selecting: selecting, selected: selected?.wrappedValue.contains(p.id) == true)
                }
                .buttonStyle(.plain)
                .contextMenu {
                    Button("Delete", systemImage: "trash", role: .destructive) { ProjectStore.delete(p.dir) }
                }
            }
        }
    }
}

struct ProjectCard: View {
    let project: ProjectSummary
    let status: (text: String, tint: Color)?
    var selecting = false
    var selected = false
    @State private var thumb: UIImage?
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Color.clear
                .aspectRatio(9 / 14, contentMode: .fit)
                .overlay {
                    if let thumb { Image(uiImage: thumb).resizable().scaledToFill() }
                    else { ZStack { T.surface2; Image(systemName: "film").font(.system(size: 24)).foregroundStyle(T.text3) } }
                }
                .overlay(alignment: .topLeading) { if let status { StatusChip(text: status.text, tint: status.tint).padding(8) } }
                .overlay(alignment: .bottomTrailing) {
                    Text(fmt(project.duration)).font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
                        .padding(.horizontal, 7).padding(.vertical, 3).background(.black.opacity(0.55), in: Capsule()).padding(8)
                }
                .overlay(alignment: .topTrailing) {
                    if selecting {
                        Image(systemName: selected ? "checkmark.circle.fill" : "circle").font(.system(size: 22, weight: .semibold))
                            .foregroundStyle(selected ? T.highlight : .white).shadow(radius: 3).padding(8)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(selected ? T.highlight : T.stroke, lineWidth: selected ? 2.5 : 1))
            Text(project.name).font(.system(size: 14, weight: .semibold)).foregroundStyle(T.text).lineLimit(1)
            Text(project.updatedAt.formatted(.relative(presentation: .named))).font(.system(size: 12)).foregroundStyle(T.text3).lineLimit(1)
        }
        .contentShape(Rectangle())
        .task(id: project.updatedAt) { thumb = await ProjectThumb.load(project.dir) }
        .onReceive(NotificationCenter.default.publisher(for: .projectThumbSaved)) { n in
            guard (n.object as? String) == project.dir.lastPathComponent else { return }
            Task { thumb = await ProjectThumb.load(project.dir) }
        }
    }
}

struct ProjectsView: View {
    @EnvironmentObject var app: AppState
    @State private var projects: [ProjectSummary] = []
    @State private var query = ""
    @State private var selecting = false
    @State private var selected: Set<String> = []
    @State private var confirmDelete = false

    private var shown: [ProjectSummary] {
        let q = query.trimmingCharacters(in: .whitespaces)
        return q.isEmpty ? projects : projects.filter { $0.name.localizedCaseInsensitiveContains(q) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Projects").font(.display(30, .heavy)).foregroundStyle(T.text)
                    Spacer()
                    if !projects.isEmpty {
                        Button(selecting ? "Done" : "Select") { withAnimation { selecting.toggle(); selected = [] } }
                            .font(.system(size: 15, weight: .semibold)).foregroundStyle(T.accent)
                            .padding(.horizontal, 14).frame(height: 34).background(T.accentSoft, in: Capsule())
                    }
                }
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(T.text3)
                    TextField("Search projects", text: $query).foregroundStyle(T.text)
                }
                .padding(.horizontal, 14).frame(height: 44)
                .background(T.surface, in: Capsule()).overlay(Capsule().stroke(T.stroke, lineWidth: 1))
                if shown.isEmpty {
                    Text(projects.isEmpty ? "No projects yet. Caption a video from Home." : "Nothing matches “\(query)”.")
                        .font(.system(size: 14)).foregroundStyle(T.text2).frame(maxWidth: .infinity).padding(.top, 40)
                } else {
                    ProjectGrid(projects: shown, selecting: selecting, selected: $selected)
                }
            }
            .padding(.horizontal, 18).padding(.top, 8).padding(.bottom, 24)
        }
        .background(T.bg.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .safeAreaInset(edge: .bottom) {
            if selecting && !selected.isEmpty {
                Button(role: .destructive) { confirmDelete = true } label: {
                    Label("Delete \(selected.count)", systemImage: "trash").font(.display(16, .bold)).foregroundStyle(.white)
                        .frame(maxWidth: .infinity).frame(height: 50).background(T.danger, in: Capsule())
                }
                .padding(.horizontal, 18).padding(.bottom, 6)
            }
        }
        .confirmationDialog("Delete \(selected.count) project\(selected.count == 1 ? "" : "s")?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                for p in projects where selected.contains(p.id) { ProjectStore.delete(p.dir) }
                selected = []; selecting = false; reload()
            }
        } message: { Text("They're removed from this iPhone. Videos you exported stay in Photos.") }
        .onAppear(perform: reload)
        .onChange(of: app.showingEditor) { _, open in if !open { reload() } }
        .onReceive(NotificationCenter.default.publisher(for: .projectsChanged)) { _ in reload() }
    }

    private func reload() { projects = ProjectStore.list() }
}

// MARK: shared media helpers (from the AI Editor)

/// A muted, looping video that plays inside cards.
struct LoopingVideo: View {
    let url: URL?
    var body: some View {
        if let url { LoopingPlayerView(url: url) } else { T.surface2 }
    }
}

private struct LoopingPlayerView: UIViewRepresentable {
    let url: URL
    final class PlayerUIView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
        var looper: AVPlayerLooper?
        let player = AVQueuePlayer()
        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window == nil { player.pause() } else { player.play() }
        }
    }
    func makeUIView(context: Context) -> PlayerUIView {
        let v = PlayerUIView()
        v.player.isMuted = true
        v.player.preventsDisplaySleepDuringVideoPlayback = false
        v.playerLayer.player = v.player
        v.playerLayer.videoGravity = .resizeAspectFill
        v.looper = AVPlayerLooper(player: v.player, templateItem: AVPlayerItem(url: url))
        v.player.play()
        return v
    }
    func updateUIView(_ uiView: PlayerUIView, context: Context) {}
    static func dismantleUIView(_ uiView: PlayerUIView, coordinator: ()) { uiView.player.pause(); uiView.looper = nil }
}

/// Project thumbnail: the saved frame, else a frame from the project's video (cached), else nil.
enum ProjectThumb {
    static func load(_ dir: URL) async -> UIImage? {
        let thumbURL = dir.appendingPathComponent("thumb.jpg")
        if let img = UIImage(contentsOfFile: thumbURL.path) { return img }
        let exts = ["mp4", "mov", "m4v"]
        guard let e = FileManager.default.enumerator(at: dir.appendingPathComponent("media"), includingPropertiesForKeys: nil),
              let video = e.compactMap({ $0 as? URL }).first(where: { exts.contains($0.pathExtension.lowercased()) }) else { return nil }
        let gen = AVAssetImageGenerator(asset: AVURLAsset(url: video))
        gen.appliesPreferredTrackTransform = true
        gen.maximumSize = CGSize(width: 480, height: 480)
        guard let cg = try? await gen.image(at: CMTime(seconds: 1, preferredTimescale: 600)).image else { return nil }
        let img = UIImage(cgImage: cg)
        try? img.jpegData(compressionQuality: 0.75)?.write(to: thumbURL)
        return img
    }

    static func frame(of url: URL) async -> UIImage? {
        let gen = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        gen.appliesPreferredTrackTransform = true
        gen.maximumSize = CGSize(width: 400, height: 400)
        guard let cg = try? await gen.image(at: CMTime(seconds: 0.5, preferredTimescale: 600)).image else { return nil }
        return UIImage(cgImage: cg)
    }
}
