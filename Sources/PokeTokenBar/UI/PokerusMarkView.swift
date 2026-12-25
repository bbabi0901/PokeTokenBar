import SwiftUI

/// The "PKRS" capsule (#117): infected = white on the poison-type purple, cured = outlined in secondary.
/// Label and help are the detail screen's line.
@MainActor
struct PokerusMarkView: View {
    let mark: PokerusMark
    let label: String
    let size: CGFloat
    var horizontalPadding: CGFloat = 4

    var body: some View {
        let infected = mark == .infected
        Text(PokerusText.badge)
            .font(.system(size: size, weight: .bold))
            .foregroundStyle(infected ? AnyShapeStyle(Color.white) : AnyShapeStyle(.secondary))
            .padding(.horizontal, horizontalPadding).padding(.vertical, 1)
            .background(infected ? PokemonType.poison.color : .clear, in: Capsule())
            .overlay { if !infected { Capsule().strokeBorder(Color.secondary.opacity(0.5), lineWidth: 1) } }
            .fixedSize()
            .help(label)
            .accessibilityLabel(label.isEmpty ? PokerusText.badge : label)
    }
}
