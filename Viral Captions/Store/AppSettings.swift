import Foundation
import SwiftUI

/// Where the speech in a video is turned into text.
enum TranscribeWhere: String, CaseIterable, Identifiable {
    case iphone, cloud
    var id: String { rawValue }
    var title: String { self == .iphone ? "This iPhone" : "In the cloud" }
}

/// Where a video posts. Picked on onboarding step 2; sets the canvas shape and the caption safe zone of new videos.
struct Platform: Identifiable, Hashable {
    let id: String
    let name: String
    /// Canvas shape for new videos made for this platform.
    let aspect: String
    /// Caption centre (percent from the top) that stays clear of the platform's buttons and description.
    let captionY: Double
    let symbol: String
    let tint: UInt32

    static let all: [Platform] = [
        Platform(id: "tiktok", name: "TikTok", aspect: "9:16", captionY: 62, symbol: "music.note", tint: 0x111111),
        Platform(id: "instagram", name: "Instagram", aspect: "9:16", captionY: 64, symbol: "camera", tint: 0xD62976),
        Platform(id: "shorts", name: "Shorts", aspect: "9:16", captionY: 64, symbol: "bolt.fill", tint: 0xFF0033),
        Platform(id: "youtube", name: "YouTube", aspect: "16:9", captionY: 80, symbol: "play.rectangle.fill", tint: 0xFF0000),
        Platform(id: "linkedin", name: "LinkedIn", aspect: "4:5", captionY: 74, symbol: "briefcase.fill", tint: 0x0A66C2),
        Platform(id: "x", name: "X", aspect: "16:9", captionY: 80, symbol: "xmark", tint: 0x000000),
        Platform(id: "facebook", name: "Facebook", aspect: "9:16", captionY: 64, symbol: "person.2.fill", tint: 0x1877F2),
        Platform(id: "snapchat", name: "Snapchat", aspect: "9:16", captionY: 60, symbol: "bubble.left.fill", tint: 0xF2C200),
    ]

    /// Canvas and caption height for a set of platforms: vertical wins when any vertical platform is picked (the
    /// strictest safe zone of those), then 16:9, then 4:5. Nothing picked: 9:16 with the house caption height.
    static func defaults(for ids: Set<String>) -> (aspect: String, captionY: Double) {
        let picked = all.filter { ids.contains($0.id) }
        for aspect in ["9:16", "16:9", "4:5"] {
            let group = picked.filter { $0.aspect == aspect }
            if let y = group.map(\.captionY).min() { return (aspect, y) }
        }
        return ("9:16", 65)
    }
}

@MainActor
final class AppSettings: ObservableObject {
    private let d = UserDefaults.standard

    @Published var appearance: Appearance { didSet { d.set(appearance.rawValue, forKey: "appearance") } }
    @Published var onboarded: Bool { didSet { d.set(onboarded, forKey: "vc.onboarded.v2") } }
    @Published var platforms: Set<String> { didSet { d.set(Array(platforms).sorted(), forKey: "vc.platforms") } }
    /// Default caption style (a preset id from caption-presets.json, same ids as Viral Captions 1.x).
    @Published var captionStyle: String { didSet { d.set(captionStyle, forKey: "vc.captionStyle") } }
    /// Spoken language id ("auto" or an ISO code from LanguageOption).
    @Published var language: String { didSet { d.set(language, forKey: "vc.language") } }
    @Published var transcribeOn: TranscribeWhere { didSet { d.set(transcribeOn.rawValue, forKey: "vc.transcribeOn") } }
    @Published var saveToPhotos: Bool { didSet { d.set(saveToPhotos, forKey: "saveToPhotos") } }
    @Published var shareUsage: Bool { didSet { Telemetry.optedOut = !shareUsage; if shareUsage { Telemetry.start() } } }
    /// The Photos primer is shown once, the first time someone picks a video.
    @Published var photosPrimerShown: Bool { didSet { d.set(photosPrimerShown, forKey: "vc.photosPrimerShown") } }
    /// Development builds only: export (and transcribe) without signing in or a pass, for testing.
    @Published var devExportWithoutSignIn: Bool { didSet { d.set(devExportWithoutSignIn, forKey: "devExportWithoutSignIn") } }

    init() {
        appearance = Appearance(rawValue: d.string(forKey: "appearance") ?? "") ?? .system
        onboarded = d.bool(forKey: "vc.onboarded.v2")
        platforms = Set(d.stringArray(forKey: "vc.platforms") ?? [])
        captionStyle = d.string(forKey: "vc.captionStyle") ?? "bold-clean"
        language = d.string(forKey: "vc.language") ?? "auto"
        transcribeOn = TranscribeWhere(rawValue: d.string(forKey: "vc.transcribeOn") ?? "") ?? .iphone
        saveToPhotos = d.object(forKey: "saveToPhotos") as? Bool ?? true
        shareUsage = !Telemetry.optedOut
        photosPrimerShown = d.bool(forKey: "vc.photosPrimerShown")
        #if DEBUG
        devExportWithoutSignIn = d.bool(forKey: "devExportWithoutSignIn")
        if d.bool(forKey: "skipOnboarding") { onboarded = true }   // test hook: `-skipOnboarding YES`
        #else
        devExportWithoutSignIn = false
        #endif
    }

    var canvasDefaults: (aspect: String, captionY: Double) { Platform.defaults(for: platforms) }
    /// New videos keep their own shape unless platforms were picked (older installs).
    var newVideoAspect: String { platforms.isEmpty ? "auto" : canvasDefaults.aspect }
    /// Where new captions sit: the platform safe zone when one was picked, else by the canvas shape.
    func captionY(for canvas: CGSize) -> Double {
        if !platforms.isEmpty { return canvasDefaults.captionY }
        return canvas.height > canvas.width ? 65 : 80
    }
    var languageName: String { LanguageOption.name(language) }
    var styleName: String { CaptionPresets.find(captionStyle)?.name ?? "Bold" }
}
