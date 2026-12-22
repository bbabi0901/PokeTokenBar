import SwiftUI

/// One 48pt cell shared by the home party strip and the box grid: sprite, selection border, dashed empty cell.
/// The representative star only ever shows in the party (`cell.isRepresentative` is false in a box).
@MainActor
struct StripCellView: View {
    static let size: CGFloat = 48
    /// The sprite is drawn this big and clipped to the cell: GIF sprites carry wide transparent margins.
    static let spriteDrawSize: CGFloat = 58

    let cell: PartyStripCell
    let selected: Bool
    /// Tooltip and accessibility label of a filled cell.
    let label: String
    let emptyLabel: String
    let spriteStore: SpriteStore
    let onTap: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 8)
        if cell.kind == .empty {
            shape.strokeBorder(Color.secondary.opacity(0.3), style: StrokeStyle(lineWidth: 1, dash: [3]))
                .frame(width: Self.size, height: Self.size)
                .accessibilityLabel(emptyLabel)
        } else {
            Button(action: onTap) {
                sprite
                    .frame(width: Self.size, height: Self.size)
                    // Representative = persistent accent fill (same as the Pokédex grid), selection = accent border.
                    .background(cell.isRepresentative ? Color.accentColor.opacity(0.16)
                                                      : Color.secondary.opacity(selected ? 0.16 : 0.06))
                    .clipShape(shape)
                    .overlay(alignment: .topLeading) {
                        if cell.isRepresentative {
                            Image(systemName: "star.fill").font(.system(size: 9)).foregroundStyle(.yellow).padding(3)
                        }
                    }
                    .overlay { if selected { shape.strokeBorder(Color.accentColor, lineWidth: 1.5) } }
            }
            .buttonStyle(.plain)
            .help(label)
            .accessibilityLabel(label)
        }
    }

    @ViewBuilder
    private var sprite: some View {
        switch cell.kind {
        case .mon(let id, let shiny, let form):
            // A gmax sprite can be 247x144: drawn at the cell size it fits whole instead of being clipped (#88).
            SpriteView(speciesID: id, size: form?.gmaxValue != nil ? Self.size : Self.spriteDrawSize, shiny: shiny, spriteStore: spriteStore, form: form)
                .frame(width: Self.size, height: Self.size)
        case .egg, .empty:
            SpriteView(speciesID: nil, size: 32, spriteStore: spriteStore).frame(width: 40, height: 40)
        }
    }
}
