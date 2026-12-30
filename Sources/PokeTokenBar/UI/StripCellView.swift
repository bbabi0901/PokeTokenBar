import SwiftUI

/// One 60pt box cell: sprite, selection border, dashed empty cell.
/// The representative star only ever shows in the party (`cell.isRepresentative` is false in a box).
@MainActor
struct StripCellView: View {
    static let size: CGFloat = 60
    /// The sprite's content box is fitted whole into this square, centred horizontally and sitting on its bottom (D49).
    static let spriteBox: CGFloat = 54

    let cell: PartyStripCell
    let selected: Bool
    /// Tooltip and accessibility label of a filled cell.
    let label: String
    let emptyLabel: String
    /// The mark's hover bubble; nil = no individual to describe.
    var pokerusHelp: PokerusHelp? = nil
    let spriteStore: SpriteStore
    /// The held item's name, and what a click on its icon does (nil = the icon only shows).
    var itemName: String? = nil
    var onItem: (() -> Void)? = nil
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
                    .overlay(alignment: .topTrailing) {
                        if let mark = cell.pokerusMark {
                            PokerusMarkView(mark: mark, help: pokerusHelp, size: 6, horizontalPadding: 3).padding(3)
                        }
                    }
                    .overlay { if selected || cell.isPicked { shape.strokeBorder(Color.accentColor, lineWidth: 1.5) } }
                    .overlay(alignment: .topLeading) {
                        if cell.isPicked {
                            Image(systemName: "checkmark.circle.fill").font(.system(size: 15))
                                .foregroundStyle(.white, Color.accentColor).padding(3)
                        }
                    }
            }
            .buttonStyle(.plain)
            .help(label)
            .accessibilityLabel(label)
            .overlay(alignment: .bottomTrailing) {
                if let entry = cell.heldItem {
                    HeldItemBadge(entry: entry, name: itemName ?? "", action: onItem).padding(2)
                }
            }
        }
    }

    @ViewBuilder
    private var sprite: some View {
        switch cell.kind {
        case .mon(let id, let shiny, let form):
            SpriteView(speciesID: id, size: Self.spriteBox, shiny: shiny, spriteStore: spriteStore, form: form,
                       fit: .content(maxScale: 1, bottom: true))
                .frame(width: Self.size, height: Self.size)
        case .egg, .empty:
            SpriteView(speciesID: nil, size: 32, spriteStore: spriteStore).frame(width: 40, height: 40)
        }
    }
}
