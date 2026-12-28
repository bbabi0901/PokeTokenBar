import SwiftUI

/// The "PKRS" capsule (#117): infected = white on the poison-type purple, cured = outlined in secondary.
/// Hovering shows the status line and its effect in a bubble (D61); a popover, so no scroll view clips it.
@MainActor
struct PokerusMarkView: View {
    let mark: PokerusMark
    let help: PokerusHelp?
    let size: CGFloat
    var horizontalPadding: CGFloat = 4
    @State private var hovering = false

    var body: some View {
        let infected = mark == .infected
        Text(PokerusText.badge)
            .font(.system(size: size, weight: .bold))
            .foregroundStyle(infected ? AnyShapeStyle(Color.white) : AnyShapeStyle(.secondary))
            .padding(.horizontal, horizontalPadding).padding(.vertical, 1)
            .background(infected ? PokemonType.poison.color : .clear, in: Capsule())
            .overlay { if !infected { Capsule().strokeBorder(Color.secondary.opacity(0.5), lineWidth: 1) } }
            .fixedSize()
            .accessibilityLabel(help.map { "\($0.title), \($0.effect)" } ?? PokerusText.badge)
            .onHover { hovering = $0 && help != nil }   // hover only: clicks still reach the cell or row underneath
            .popover(isPresented: $hovering, arrowEdge: .top) {
                if let help {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(help.title).font(.caption.weight(.semibold))
                        Text(help.effect).font(.caption2).foregroundStyle(.secondary)
                    }
                    .fixedSize()
                    .padding(8)
                }
            }
            .onDisappear { hovering = false }
    }
}
