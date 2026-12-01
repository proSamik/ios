import SwiftUI

/// Large editor for a text layer's or caption segment's words, above the canvas instead of inside it, so the
/// text is big and easy to edit. Tapping outside saves and closes it (and the keyboard).
struct TextEditorModal: View {
    let title: String
    @State var text: String
    let save: (String) -> Void
    /// Tap outside the editor: save, close and deselect.
    let outside: (String) -> Void
    let cancel: () -> Void
    @FocusState private var focused: Bool

    var body: some View {
        ZStack(alignment: .top) {
            Color.black.opacity(0.5).ignoresSafeArea()
                .onTapGesture { outside(text) }
                .accessibilityLabel("Save and close")
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Button("Cancel", action: cancel).foregroundStyle(T.text2)
                    Spacer()
                    Text(title).font(.system(size: 15, weight: .semibold)).foregroundStyle(T.text)
                    Spacer()
                    Button("Done") { save(text) }.fontWeight(.semibold).foregroundStyle(T.accent)
                }
                .font(.system(size: 16))
                TextEditor(text: $text)
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(T.text)
                    .scrollContentBackground(.hidden)
                    .focused($focused)
                    .frame(minHeight: 110, maxHeight: 240)
                    .padding(10)
                    .background(T.surface2, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .padding(16)
            .background(T.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .shadow(color: .black.opacity(0.25), radius: 20, y: 8)
            .padding(.horizontal, 12)
            .padding(.top, 8)
        }
        .onAppear { focused = true }
    }
}
