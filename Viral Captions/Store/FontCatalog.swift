import SwiftUI

/// Ported from the AI Editor (Sources/Store/FontCatalog.swift, generated from the desktop's src/shared/font-catalog.ts).
/// Only fonts the bundled web renderer can draw are listed:
/// - `onDevice`: in Resources/payload/vendor/fonts.css (served offline by the engine) or an iOS system font;
/// - `all`: the renderer's own font catalog (its `ABe` list), which it loads from Google Fonts the first time a project
///   uses one (needs a connection; WebEngine reloads the preview when a new family appears so the renderer preloads it).
///   "Fredoka One" and "Source Sans Pro" are left out: Google Fonts renamed them, so the renderer's request can fail.
enum FontCatalog {
    static let onDevice = ["Inter", "Montserrat", "Archivo Black", "Playfair Display", "Dancing Script", "Apple Garamond", "Caslon", "Sabon", "Georgia"]
    static let all: [(family: String, category: String)] = [
        ("Noto Sans", "Defaults & Core Fonts"),
        ("Roboto", "Defaults & Core Fonts"),
        ("Open Sans", "Defaults & Core Fonts"),
        ("Limelight", "Defaults & Core Fonts"),
        ("Story Script", "Defaults & Core Fonts"),
        ("Permanent Marker", "Defaults & Core Fonts"),
        ("Fredericka the Great", "Defaults & Core Fonts"),
        ("Fascinate Inline", "Defaults & Core Fonts"),
        ("Coral Pixels", "Defaults & Core Fonts"),
        ("Edu SA Hand", "Defaults & Core Fonts"),
        ("Sora", "Trending 2025-2026"),
        ("DM Sans", "Trending 2025-2026"),
        ("Outfit", "Trending 2025-2026"),
        ("Space Grotesk", "Trending 2025-2026"),
        ("Work Sans", "Trending 2025-2026"),
        ("Epilogue", "Trending 2025-2026"),
        ("Plus Jakarta Sans", "Trending 2025-2026"),
        ("Manrope", "Trending 2025-2026"),
        ("Barlow", "Trending 2025-2026"),
        ("Rubik", "Trending 2025-2026"),
        ("Karla", "Trending 2025-2026"),
        ("Inter", "Modern Sans-Serif Fonts"),
        ("Montserrat", "Modern Sans-Serif Fonts"),
        ("Raleway", "Modern Sans-Serif Fonts"),
        ("Poppins", "Modern Sans-Serif Fonts"),
        ("Lato", "Modern Sans-Serif Fonts"),
        ("Nunito", "Modern Sans-Serif Fonts"),
        ("Quicksand", "Modern Sans-Serif Fonts"),
        ("Ubuntu", "Modern Sans-Serif Fonts"),
        ("Lexend Deca", "Geometric & Architectural Fonts"),
        ("Fira Sans Condensed", "Condensed & Display Fonts"),
        ("Anton", "Condensed & Display Fonts"),
        ("Archivo Black", "Condensed & Display Fonts"),
        ("Bebas Neue", "Condensed & Display Fonts"),
        ("Cinzel", "Cinematic & Elegant Fonts"),
        ("Cormorant Garamond", "Cinematic & Elegant Fonts"),
        ("EB Garamond", "Cinematic & Elegant Fonts"),
        ("Libre Baskerville", "Cinematic & Elegant Fonts"),
        ("Playfair Display", "Cinematic & Elegant Fonts"),
        ("Bangers", "Bold & Energetic Fonts"),
        ("Righteous", "Bold & Energetic Fonts"),
        ("Bungee", "Bold & Energetic Fonts"),
        ("Caveat", "Handwritten & Script Fonts"),
        ("Dancing Script", "Handwritten & Script Fonts"),
        ("Pacifico", "Handwritten & Script Fonts"),
        ("Satisfy", "Handwritten & Script Fonts"),
        ("Monoton", "Special Purpose Fonts"),
        ("Courier Prime", "Special Purpose Fonts"),
        ("Special Elite", "Special Purpose Fonts"),
        ("Noto Sans JP", "Multilingual Support (Noto Sans Variants)"),
        ("Noto Sans KR", "Multilingual Support (Noto Sans Variants)"),
        ("Noto Sans SC", "Multilingual Support (Noto Sans Variants)"),
        ("Noto Sans TC", "Multilingual Support (Noto Sans Variants)"),
        ("Noto Sans Arabic", "Multilingual Support (Noto Sans Variants)"),
        ("Noto Sans Devanagari", "Multilingual Support (Noto Sans Variants)"),
        ("Noto Sans Hebrew", "Multilingual Support (Noto Sans Variants)"),
        ("Noto Sans Thai", "Multilingual Support (Noto Sans Variants)"),
        ("Noto Serif", "Multilingual Support (Noto Sans Variants)"),
        ("Gabarito", "Legacy/Existing Fonts"),
    ]
    /// Catalog groups, without the fonts already listed under "On this iPhone".
    static var downloadGroups: [(title: String, fonts: [String])] {
        var out: [(String, [String])] = []
        for f in all where !onDevice.contains(f.family) {
            let title = f.category.replacingOccurrences(of: " (Noto Sans Variants)", with: "").replacingOccurrences(of: "Legacy/Existing Fonts", with: "More")
            if let i = out.firstIndex(where: { $0.0 == title }) { out[i].1.append(f.family) } else { out.append((title, [f.family])) }
        }
        return out
    }
    /// Every family the renderer draws (for checks).
    static var families: Set<String> { Set(onDevice).union(all.map(\.family)) }
}

/// Font list for captions, grouped like the desktop picker. Picking applies right away (the sheet stays open, so the
/// preview above it shows each font as it is tried); `query` filters the list.
struct FontPickerView: View {
    let current: String?
    var query: String = ""
    let pick: (String) -> Void

    private func match(_ f: String) -> Bool { query.isEmpty || f.localizedCaseInsensitiveContains(query) }

    var body: some View {
        List {
            let local = FontCatalog.onDevice.filter(match)
            if !local.isEmpty {
                Section {
                    ForEach(local, id: \.self) { row($0) }
                } header: { Text("On this iPhone") } footer: { Text("These work offline.") }
            }
            ForEach(FontCatalog.downloadGroups, id: \.title) { g in
                let fonts = g.fonts.filter(match)
                if !fonts.isEmpty {
                    Section(g.title) { ForEach(fonts, id: \.self) { row($0) } }
                }
            }
            if query.isEmpty {
                Section { } footer: { Text("Fonts outside “On this iPhone” download the first time you use one, so they need a connection.") }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .contentMargins(.top, 0, for: .scrollContent)
        .background(T.bg)
    }

    private func row(_ family: String) -> some View {
        Button { withAnimation(.snappy(duration: 0.2)) { pick(family) } } label: {
            HStack {
                Text(family).font(.custom(family, size: 17)).foregroundStyle(T.text).lineLimit(1)
                Spacer()
                if family == current { Image(systemName: "checkmark.circle.fill").font(.system(size: 18, weight: .semibold)).foregroundStyle(T.accent) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(family == current ? T.accentSoft : T.surface)
        .accessibilityAddTraits(family == current ? .isSelected : [])
    }
}
