import SwiftUI

/// Settings (the AI Editor's layout, Viral Captions' sections): account, appearance, captions, create, pass, privacy, legal.
struct SettingsView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var settings: AppSettings
    @State private var confirmSignOut = false
    @State private var restoring = false
    @State private var pickingLanguage = false
    @State private var storage = "…"

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Text("Settings").font(.display(30, .heavy)).foregroundStyle(T.text).padding(.bottom, 4)
                account
                label("Appearance")
                appearance
                label("Captions")
                group {
                    NavigationLink { DefaultStyleView() } label: { row("captions.bubble.fill", T.navy, "Default caption style", settings.styleName) }
                    divider
                    Button { pickingLanguage = true } label: { row("globe", .teal, "Spoken language", settings.languageName) }
                    divider
                    Menu {
                        Picker("Transcribe on", selection: $settings.transcribeOn) {
                            Label("This iPhone", systemImage: "iphone").tag(TranscribeWhere.iphone)
                            Label("In the cloud", systemImage: "icloud").tag(TranscribeWhere.cloud)
                        }
                    } label: { row("waveform", .purple, "Transcribe on", settings.transcribeOn.title) }
                }
                label("Create")
                group {
                    NavigationLink { ExportsListView() } label: { row("square.and.arrow.up.on.square.fill", .indigo, "Exports", app.cloud.phase.busy ? "Rendering…" : "") }
                    divider
                    Toggle(isOn: $settings.saveToPhotos) { HStack(spacing: 12) { tile("photo.badge.arrow.down.fill", .green); Text("Save exports to Photos").foregroundStyle(T.text) } }
                        .tint(T.highlight).padding(.horizontal, 16).frame(minHeight: 52)
                    divider
                    HStack(spacing: 12) {
                        tile("internaldrive.fill", .gray)
                        Text("Projects on this iPhone").foregroundStyle(T.text)
                        Spacer()
                        Text(storage).foregroundStyle(T.text2)
                    }
                    .font(.system(size: 16)).padding(.horizontal, 16).frame(minHeight: 52)
                }
                label("Pass")
                group {
                    Button { app.sheet = app.signedIn ? .pass(.settings) : .signIn(.account) } label: {
                        row("sparkles", T.cyan, app.hasPass ? "Your pass" : "Get a pass", app.hasPass ? "Active" : "")
                    }
                    divider
                    Button {
                        guard app.signedIn else { app.sheet = .signIn(.account); return }
                        restoring = true
                        Task { app.toast = await app.purchases.restore(); restoring = false }
                    } label: { row("arrow.clockwise", .orange, restoring ? "Restoring…" : "Restore purchases", "") }
                    .disabled(restoring)
                }
                #if DEBUG
                label("Developer")
                group {
                    Toggle(isOn: $settings.devExportWithoutSignIn) {
                        HStack(spacing: 12) {
                            tile("hammer.fill", .orange)
                            VStack(alignment: .leading, spacing: 1) {
                                Text("Export without sign-in").foregroundStyle(T.text)
                                Text("Debug builds only. Also skips the pass and the sign-in before transcribing.").font(.system(size: 12)).foregroundStyle(T.text3)
                            }
                        }
                    }
                    .tint(T.highlight).padding(.horizontal, 16).padding(.vertical, 8)
                }
                #endif
                label("Privacy")
                group {
                    Toggle(isOn: $settings.shareUsage) {
                        HStack(spacing: 12) {
                            tile("chart.bar.fill", .blue)
                            VStack(alignment: .leading, spacing: 1) {
                                Text("Share usage data").foregroundStyle(T.text)
                                Text("Counts and timings only. Never your videos or captions.").font(.system(size: 12)).foregroundStyle(T.text3)
                            }
                        }
                    }
                    .tint(T.highlight).padding(.horizontal, 16).padding(.vertical, 8)
                }
                label("Legal")
                group {
                    Link(destination: Legal.privacy) { row("hand.raised.fill", .blue, "Privacy Policy", "") }
                    divider
                    Link(destination: Legal.terms) { row("doc.text.fill", .gray, "Terms of Use", "") }
                }
                Button("Show onboarding again") { settings.onboarded = false }
                    .font(.system(size: 14, weight: .semibold)).foregroundStyle(T.text2).padding(.top, 16).frame(maxWidth: .infinity)
                Text(versionLine).font(.system(size: 12)).foregroundStyle(T.text3).frame(maxWidth: .infinity).padding(.top, 4)
            }
            .padding(.horizontal, 18).padding(.top, 8).padding(.bottom, 24)
        }
        .background(T.bg.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .task { storage = await Self.storageText() }
        .task { if app.signedIn { await app.purchases.refreshAccess() } }
        .sheet(isPresented: $pickingLanguage) {
            LanguagePickerSheet(selected: settings.language) { settings.language = $0; pickingLanguage = false }
                .presentationDetents([.large]).preferredColorScheme(settings.appearance.scheme)
        }
        .confirmationDialog("Sign out?", isPresented: $confirmSignOut, titleVisibility: .visible) {
            Button("Sign out", role: .destructive) {
                Task { await app.auth.signOut(); Telemetry.reset(); await app.accountChanged() }
            }
        } message: { Text("Your projects stay on this iPhone. Sign in again to export.") }
    }

    private var versionLine: String {
        let i = Bundle.main.infoDictionary ?? [:]
        return "Viral Captions \(i["CFBundleShortVersionString"] as? String ?? "") (\(i["CFBundleVersion"] as? String ?? ""))"
    }

    // MARK: account

    private var account: some View {
        VStack(spacing: 0) {
            if app.signedIn {
                HStack(spacing: 12) {
                    UserAvatar(size: 50)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(displayName).font(.system(size: 17, weight: .bold)).foregroundStyle(T.text).lineLimit(1)
                        Text(passLine).font(.system(size: 13)).foregroundStyle(T.text2).lineLimit(1)
                    }
                    Spacer()
                }
                .padding(14)
                Divider().overlay(T.stroke)
                HStack(spacing: 0) {
                    Button { confirmSignOut = true } label: {
                        Text("Sign out").font(.system(size: 15, weight: .semibold)).foregroundStyle(T.text).frame(maxWidth: .infinity).frame(height: 46)
                    }
                    Rectangle().fill(T.stroke).frame(width: 1, height: 24)
                    Button { app.sheet = .deleteAccount } label: {
                        Text("Delete account").font(.system(size: 15, weight: .semibold)).foregroundStyle(T.danger).frame(maxWidth: .infinity).frame(height: 46)
                    }
                }
            } else {
                Button { app.sheet = .signIn(.account) } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "person.crop.circle.fill").font(.system(size: 40)).foregroundStyle(T.text3)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Sign in").font(.system(size: 17, weight: .bold)).foregroundStyle(T.text)
                            Text("Needed to export and transcribe").font(.system(size: 13)).foregroundStyle(T.text2)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(T.text3)
                    }
                    .padding(14).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .background(T.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(T.stroke, lineWidth: 1))
    }

    private var displayName: String {
        let u = app.auth.session?.user
        if let n = u?.name, !n.trimmingCharacters(in: .whitespaces).isEmpty { return n }
        return u?.email ?? "Subclip account"
    }

    private var passLine: String {
        guard let a = app.purchases.access, a.hasAccess else { return "No pass yet" }
        var parts: [String] = [a.isLifetime ? "Lifetime Pass" : "Pass active"]
        if let e = a.expiresAt, !a.isLifetime { parts.append("until \(e.formatted(date: .abbreviated, time: .omitted))") }
        if let c = a.credits { parts.append("\(Int(c.rounded())) credits") }
        return parts.joined(separator: ", ")
    }

    // MARK: appearance

    private var appearance: some View {
        HStack(spacing: 10) {
            ForEach(Appearance.allCases) { a in
                let on = settings.appearance == a
                Button { settings.appearance = a } label: {
                    VStack(spacing: 8) {
                        AppearanceSwatch(kind: a).frame(height: 96)
                            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(on ? T.accent : T.stroke, lineWidth: on ? 2.5 : 1))
                        Text(a.title).font(.system(size: 13, weight: .bold)).foregroundStyle(on ? T.accent : T.text)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(a.title) appearance")
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(14)
        .background(T.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(T.stroke, lineWidth: 1))
    }

    // MARK: pieces

    private func label(_ s: String) -> some View { SectionLabel(text: s).padding(.top, 14).padding(.leading, 6) }

    private func group<C: View>(@ViewBuilder _ c: () -> C) -> some View {
        VStack(spacing: 0, content: c)
            .background(T.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(T.stroke, lineWidth: 1))
    }
    private var divider: some View { Divider().overlay(T.stroke).padding(.leading, 58) }

    private func tile(_ icon: String, _ bg: Color) -> some View {
        Image(systemName: icon).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
            .frame(width: 30, height: 30).background(bg, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }

    private func row(_ icon: String, _ bg: Color, _ title: String, _ value: String) -> some View {
        HStack(spacing: 12) {
            tile(icon, bg)
            Text(title).foregroundStyle(T.text).lineLimit(1).layoutPriority(1)
            Spacer(minLength: 8)
            Text(value).foregroundStyle(T.text2).lineLimit(1)
            Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(T.text3)
        }
        .font(.system(size: 16)).padding(.horizontal, 16).frame(minHeight: 52).contentShape(Rectangle())
    }

    static func storageText() async -> String {
        await Task.detached(priority: .utility) {
            let root = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("Projects")
            let bytes = (FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.fileSizeKey])?.compactMap { ($0 as? URL).flatMap { try? $0.resourceValues(forKeys: [.fileSizeKey]).fileSize } }.reduce(0, +)) ?? 0
            return ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
        }.value
    }
}

struct AppearanceSwatch: View {
    let kind: Appearance
    var body: some View {
        GeometryReader { g in
            HStack(spacing: 0) {
                if kind == .system {
                    half(.light).frame(width: g.size.width / 2)
                    half(.dark).frame(width: g.size.width / 2)
                } else {
                    half(kind == .light ? .light : .dark)
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
    private func half(_ s: ColorScheme) -> some View {
        let bg = Color(UIColor(rgb: s == .light ? 0xF3F6FC : 0x0B0B0D))
        let card = Color(UIColor(rgb: s == .light ? 0xFFFFFF : 0x161618))
        let line = Color(UIColor(rgb: s == .light ? 0xD6DEEE : 0x2C2C31))
        return ZStack(alignment: .top) {
            bg
            VStack(alignment: .leading, spacing: 5) {
                RoundedRectangle(cornerRadius: 5).fill(T.heroGradient).frame(height: 28)
                RoundedRectangle(cornerRadius: 4).fill(card).frame(height: 18).overlay(RoundedRectangle(cornerRadius: 4).stroke(line, lineWidth: 1))
                Capsule().fill(line).frame(height: 4).padding(.trailing, 14)
                Capsule().fill(line).frame(height: 4).padding(.trailing, 24)
            }
            .padding(7)
        }
        .clipped()
    }
}

struct UserAvatar: View {
    @EnvironmentObject var app: AppState
    var size: CGFloat = 48
    var body: some View {
        let user = app.auth.session?.user
        let initial = String((user?.name.isEmpty == false ? user!.name : (user?.email ?? "S")).prefix(1)).uppercased()
        let fallback = Text(initial).font(.system(size: size * 0.4, weight: .heavy, design: .rounded)).foregroundStyle(.white)
            .frame(width: size, height: size).background(T.heroGradient, in: Circle())
        Group {
            if let s = user?.image, let url = URL(string: s), url.scheme?.hasPrefix("http") == true {
                AsyncImage(url: url) { phase in
                    if let img = phase.image { img.resizable().scaledToFill() } else { fallback }
                }
                .frame(width: size, height: size).clipShape(Circle())
            } else { fallback }
        }
        .accessibilityHidden(true)
    }
}

struct DefaultStyleView: View {
    @EnvironmentObject var settings: AppSettings
    var body: some View {
        ScrollView {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 14) {
                ForEach(CaptionPresets.all) { p in
                    Button { settings.captionStyle = p.id } label: { StyleTile(preset: p, selected: settings.captionStyle == p.id, playing: settings.captionStyle == p.id) }
                        .buttonStyle(.plain)
                }
            }
            .padding(18)
        }
        .background(T.bg.ignoresSafeArea())
        .navigationTitle("Default caption style")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Exports kept on this iPhone (Documents/Exports), newest first.
struct ExportsListView: View {
    @State private var files: [URL] = []
    var body: some View {
        List {
            if files.isEmpty {
                Text("Videos you export appear here.").foregroundStyle(T.text2).listRowBackground(T.surface)
            }
            ForEach(files, id: \.self) { url in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(url.deletingPathExtension().lastPathComponent).font(.system(size: 15, weight: .semibold)).foregroundStyle(T.text).lineLimit(1)
                        Text(((try? url.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? Date()).formatted(date: .abbreviated, time: .shortened))
                            .font(.system(size: 12)).foregroundStyle(T.text3)
                    }
                    Spacer()
                    ShareLink(item: url) { Image(systemName: "square.and.arrow.up").foregroundStyle(T.accent) }
                }
                .listRowBackground(T.surface)
            }
            .onDelete { idx in for i in idx { try? FileManager.default.removeItem(at: files[i]) }; reload() }
        }
        .scrollContentBackground(.hidden)
        .background(T.bg.ignoresSafeArea())
        .navigationTitle("Exports")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: reload)
    }

    private func reload() {
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("Exports")
        files = ((try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.creationDateKey])) ?? [])
            .filter { $0.pathExtension.lowercased() == "mp4" }
            .sorted { ((try? $0.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast) > ((try? $1.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast) }
    }
}
