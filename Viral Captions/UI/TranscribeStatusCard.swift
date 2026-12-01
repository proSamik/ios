import SwiftUI

/// Slim card over the captions lane while speech is turned into captions (the AI Editor's compact progress style):
/// what is running, how far it got and Cancel. When it fails: why, Retry, and the other place to transcribe.
/// It never covers the video, so the person can keep watching while it works.
struct TranscribeStatusCard: View {
    @EnvironmentObject var app: AppState

    var body: some View {
        Group {
            if let f = app.transcribeFailure { failure(f) } else if let title = app.transcribing { running(title) }
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(T.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(T.stroke, lineWidth: 1))
        .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
    }

    private func running(_ title: String) -> some View {
        let p = app.transcribeProgress
        return HStack(spacing: 10) {
            Image(systemName: app.transcribingInCloud ? "icloud.and.arrow.up" : "waveform")
                .font(.system(size: 15, weight: .semibold)).foregroundStyle(T.accent)
                .symbolEffect(.pulse, options: .repeating)
                .frame(width: 30, height: 30).background(T.accentSoft, in: Circle())
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Text(title).font(.system(size: 13.5, weight: .bold)).foregroundStyle(T.text).lineLimit(1)
                    Spacer(minLength: 4)
                    if let p { Text("\(Int((p * 100).rounded()))%").font(.system(size: 12, weight: .semibold, design: .monospaced)).foregroundStyle(T.text2) }
                }
                if let p {
                    ProgressView(value: p).tint(T.accent)
                } else {
                    Text(app.transcribingInCloud ? "Only the sound is uploaded" : "On this iPhone, your video doesn't leave it")
                        .font(.system(size: 11.5)).foregroundStyle(T.text3).lineLimit(1)
                }
            }
            Button("Cancel") { app.cancelTranscription() }
                .font(.system(size: 13, weight: .semibold)).foregroundStyle(T.text2)
                .padding(.horizontal, 10).frame(height: 30).background(T.surface2, in: Capsule())
                .buttonStyle(.plain)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title) \(p.map { "\(Int($0 * 100)) percent" } ?? "")")
    }

    private func failure(_ f: TranscribeFailure) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 14, weight: .semibold)).foregroundStyle(T.warn)
                    .frame(width: 30, height: 30).background(T.warn.opacity(0.15), in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text("Captions didn't finish").font(.system(size: 13.5, weight: .bold)).foregroundStyle(T.text)
                    Text(f.message).font(.system(size: 12)).foregroundStyle(T.text2).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Button { app.transcribeFailure = nil } label: {
                    Image(systemName: "xmark").font(.system(size: 11, weight: .bold)).foregroundStyle(T.text3).frame(width: 26, height: 26)
                }
                .buttonStyle(.plain).accessibilityLabel("Close")
            }
            HStack(spacing: 8) {
                Button { app.retryTranscription() } label: {
                    Label("Retry", systemImage: "arrow.clockwise").font(.system(size: 13, weight: .bold)).foregroundStyle(T.onAccent)
                        .padding(.horizontal, 14).frame(height: 32).background(T.accent, in: Capsule())
                }
                .buttonStyle(.plain)
                Button { app.retryTranscription(switchTo: f.cloud ? .iphone : .cloud) } label: {
                    Label(f.cloud ? "Use this iPhone" : "Transcribe in the cloud", systemImage: f.cloud ? "iphone" : "icloud")
                        .font(.system(size: 13, weight: .semibold)).foregroundStyle(T.text)
                        .padding(.horizontal, 14).frame(height: 32).background(T.surface2, in: Capsule())
                }
                .buttonStyle(.plain)
            }
            .padding(.leading, 40)
        }
    }
}
