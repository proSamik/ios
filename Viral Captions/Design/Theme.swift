import SwiftUI
import UIKit

/// Viral Captions colour tokens. Light uses the brand navy (#153592) and cyan (#26C9D5) on soft blue-white surfaces;
/// dark uses neutral greys (like the AI Editor) with the same cyan accent. Every view uses these tokens, never raw colours.
enum T {
    private static func dyn(_ light: UInt32, _ dark: UInt32, _ alpha: CGFloat = 1, darkAlpha: CGFloat? = nil) -> Color {
        Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(rgb: dark, alpha: darkAlpha ?? alpha) : UIColor(rgb: light, alpha: alpha) })
    }
    static let navy = Color(UIColor(rgb: 0x153592))
    static let cyan = Color(UIColor(rgb: 0x26C9D5))

    static let bg = dyn(0xF3F6FC, 0x0B0B0D)
    static let surface = dyn(0xFFFFFF, 0x161618)
    static let surface2 = dyn(0xE9EEF8, 0x202024)
    static let surface3 = dyn(0xDCE3F2, 0x2A2A2F)
    static let stroke = dyn(0xD6DEEE, 0x2C2C31)
    static let line = stroke
    static let text = dyn(0x0D1633, 0xF5F5F7)
    static let text2 = dyn(0x4D5875, 0xA1A1A9)
    static let text3 = dyn(0x8790A8, 0x6C6C74)
    /// Interactive colour: navy on light, cyan on dark (both pass contrast on their background).
    static let accent = dyn(0x153592, 0x26C9D5)
    static let onAccent = dyn(0xFFFFFF, 0x0B0B0D)
    static let accentSoft = dyn(0x153592, 0x26C9D5, 0.10, darkAlpha: 0.16)
    /// Highlight (selection rings, progress, the active word): cyan in both themes, a deeper cyan on light.
    static let highlight = dyn(0x13A9B5, 0x26C9D5)
    static let highlightSoft = dyn(0x26C9D5, 0x26C9D5, 0.16, darkAlpha: 0.18)
    static let canvas = dyn(0xE2E8F3, 0x000000)
    static let good = dyn(0x12955F, 0x3DD68C)
    static let warn = dyn(0xB7770A, 0xF5B544)
    static let danger = dyn(0xD93A42, 0xFF6B70)
    /// The hero gradient (Home "Caption a new video" card, onboarding).
    /// Welcome screen band behind the style previews: pale cyan on light, neutral grey on dark.
    static let welcomeBand = dyn(0xE3F7F9, 0x161618)
    static let heroGradient = LinearGradient(colors: [Color(UIColor(rgb: 0x153592)), Color(UIColor(rgb: 0x1C5FB8)), Color(UIColor(rgb: 0x26C9D5))],
                                             startPoint: .topLeading, endPoint: .bottomTrailing)
    static let text1 = text
}

extension UIColor {
    convenience init(rgb: UInt32, alpha: CGFloat = 1) {
        self.init(red: CGFloat((rgb >> 16) & 0xFF) / 255, green: CGFloat((rgb >> 8) & 0xFF) / 255, blue: CGFloat(rgb & 0xFF) / 255, alpha: alpha)
    }
}

extension Color {
    /// "#RRGGBB" from the caption styles.
    init?(hexString: String) {
        var s = hexString.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6, let v = UInt32(s, radix: 16) else { return nil }
        self = Color(UIColor(rgb: v))
    }
}

enum Appearance: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    var scheme: ColorScheme? { self == .light ? .light : self == .dark ? .dark : nil }
}

/// Rounded headline type (Viral Captions' voice); body text stays the system face.
extension Font {
    static func display(_ size: CGFloat, _ weight: Font.Weight = .bold) -> Font { .system(size: size, weight: weight, design: .rounded) }
}

// MARK: building blocks

struct PrimaryButton: View {
    let title: String
    var icon: String? = nil
    var busy = false
    var enabled = true
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if busy { ProgressView().tint(T.onAccent) } else {
                    if let icon { Image(systemName: icon) }
                    Text(title)
                }
            }
            .font(.display(17, .semibold))
            .frame(maxWidth: .infinity).frame(height: 54)
            .foregroundStyle(T.onAccent)
            .background(T.accent.opacity(enabled ? 1 : 0.4), in: Capsule())
        }
        .buttonStyle(.plain)
        .disabled(!enabled || busy)
    }
}

struct SecondaryButton: View {
    let title: String
    var icon: String? = nil
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let icon { Image(systemName: icon) }
                Text(title)
            }
            .font(.display(16, .semibold))
            .frame(maxWidth: .infinity).frame(height: 50)
            .foregroundStyle(T.text)
            .background(T.surface, in: Capsule())
            .overlay(Capsule().stroke(T.stroke, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}

struct Card<Content: View>: View {
    var padding: CGFloat = 16
    @ViewBuilder var content: Content
    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(T.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(T.stroke, lineWidth: 1))
    }
}

struct Chip: View {
    let title: String
    var icon: String? = nil
    var selected = false
    var action: () -> Void = {}
    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let icon { Image(systemName: icon).font(.system(size: 12, weight: .semibold)) }
                Text(title).lineLimit(1)
            }
            .font(.system(size: 14, weight: .semibold))
            .padding(.horizontal, 14).frame(height: 36)
            .foregroundStyle(selected ? T.onAccent : T.text)
            .background(selected ? T.accent : T.surface, in: Capsule())
            .overlay(Capsule().stroke(selected ? Color.clear : T.stroke, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}

struct IconCircle: View {
    let icon: String
    var size: CGFloat = 36
    var bg: Color = T.surface2
    var fg: Color = T.text
    var body: some View {
        Image(systemName: icon).font(.system(size: size * 0.42, weight: .semibold))
            .frame(width: size, height: size).foregroundStyle(fg).background(bg, in: Circle())
    }
}

struct SectionLabel: View {
    let text: String
    var body: some View { Text(text.uppercased()).font(.system(size: 12.5, weight: .bold)).foregroundStyle(T.text3).tracking(0.6) }
}

/// Status chip on project cards (Rendering 42%, Ready, Queued).
struct StatusChip: View {
    let text: String
    var tint: Color = T.highlight
    var body: some View {
        Text(text).font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
            .padding(.horizontal, 8).frame(height: 22)
            .background(tint, in: Capsule())
    }
}

/// The Subclip rounded-square logo.
struct SubclipLogo: View {
    var size: CGFloat = 30
    var body: some View {
        Image("SubclipLogo").resizable().scaledToFill()
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
    }
}

/// "Subclip" wordmark: navy "Sub" + cyan "clip" on light, all white on dark.
struct Wordmark: View {
    var size: CGFloat = 20
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        (Text("Sub").foregroundColor(scheme == .dark ? Color.white : T.navy) + Text("clip").foregroundColor(scheme == .dark ? Color.white : T.cyan))
            .font(.system(size: size, weight: .heavy, design: .rounded))
    }
}

struct RadioDot: View {
    let on: Bool
    var body: some View {
        ZStack {
            Circle().stroke(on ? T.accent : T.text3, lineWidth: 2).frame(width: 22, height: 22)
            if on { Circle().fill(T.accent).frame(width: 12, height: 12) }
        }
    }
}

/// A toast at the top of the screen.
struct ToastView: View {
    let text: String
    var body: some View {
        Text(text).font(.system(size: 14, weight: .semibold)).multilineTextAlignment(.center).foregroundStyle(T.text)
            .padding(.horizontal, 16).padding(.vertical, 12)
            .background(T.surface, in: Capsule())
            .overlay(Capsule().stroke(T.stroke, lineWidth: 1))
            .shadow(color: .black.opacity(0.15), radius: 14, y: 6)
            .padding(.horizontal, 20)
    }
}
