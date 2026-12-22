import SwiftUI

/// A line or two over the board when a game ends: a new best time, a streak, or whether a lost
/// game could have been saved. It goes by itself and never takes a click, so the finished
/// board is there to look at under it.
struct OutcomeBanner: View {
    let highlights: [String]

    /// Long enough to read, short enough not to be in the way.
    static let duration: Duration = .seconds(4)

    var body: some View {
        VStack(spacing: 2) {
            ForEach(highlights, id: \.self) { highlight in
                Text(highlight)
                    .font(.callout.weight(.semibold))
            }
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .shadow(radius: 6, y: 2)
        .frame(maxWidth: GameBoardView.width - 24)
        .allowsHitTesting(false)
        // VoiceOver hears this in the announcement of the result.
        .accessibilityHidden(true)
    }
}

#Preview {
    VStack(spacing: 20) {
        OutcomeBanner(highlights: ["New best time", "12 days in a row"])
        OutcomeBanner(highlights: ["Unlucky: no move was safe"])
    }
    .padding()
}
