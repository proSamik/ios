import SwiftUI

/// The Photos app's flower, drawn (eight coloured petals), for "pick from Photos" buttons.
struct PhotosFlower: View {
    static let petals: [Color] = [
        Color(red: 1.00, green: 0.80, blue: 0.00), Color(red: 1.00, green: 0.58, blue: 0.00), Color(red: 1.00, green: 0.23, blue: 0.19),
        Color(red: 0.88, green: 0.18, blue: 0.55), Color(red: 0.62, green: 0.30, blue: 0.85), Color(red: 0.16, green: 0.45, blue: 0.96),
        Color(red: 0.20, green: 0.76, blue: 0.86), Color(red: 0.30, green: 0.80, blue: 0.33),
    ]
    var size: CGFloat = 22

    var body: some View {
        ZStack {
            ForEach(0..<8, id: \.self) { i in
                Capsule()
                    .fill(Self.petals[i].opacity(0.85))
                    .frame(width: size * 0.3, height: size * 0.5)
                    .offset(y: -size * 0.2)
                    .rotationEffect(.degrees(Double(i) * 45))
                    .blendMode(.multiply)
            }
        }
        .frame(width: size, height: size)
        .compositingGroup()
        .accessibilityHidden(true)
    }
}
