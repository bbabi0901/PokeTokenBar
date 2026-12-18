import SwiftUI

/// The detail view's "Evolution" card (#68): one row per next evolution — target sprite and name, then what it takes.
/// Hidden conditions show "???" and a hint line until the evolved species is registered in the Pokédex.
@MainActor
struct EvolutionSectionView: View {
    let store: CompanionStore
    let section: EvolutionSection
    /// The individual whose section this is: revealed counters ("12/20") read its progress.
    let instanceID: String
    /// Base species of the individual's line: the names of the targets come from that line.
    let baseID: Int
    @State private var line: EvoLine?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(store.l.evolutionTitle).font(.callout.weight(.semibold)).foregroundStyle(.secondary)
            ForEach(Array(section.rows.enumerated()), id: \.offset) { _, row in
                HStack(spacing: 8) {
                    SpriteView(speciesID: row.speciesID, size: 32).frame(width: 32, height: 32)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(line?.localizedName(row.speciesID, store.language) ?? "#\(row.speciesID)").font(.callout.weight(.semibold))
                        conditionView(row)
                    }
                    Spacer(minLength: 0)
                }
            }
            if section.holdsEverstone {
                Text(store.l.evolutionEverstone).font(.caption2).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.secondary.opacity(0.07), in: RoundedRectangle(cornerRadius: 9))
        .task(id: baseID) { line = try? await store.provider.line(baseSpeciesID: baseID) }
    }

    @ViewBuilder
    private func conditionView(_ row: EvolutionRow) -> some View {
        let language = store.language
        switch row.condition {
        case .level(let level):
            Text("Lv.\(level)").font(.caption).foregroundStyle(.secondary)
        case .item(let item, let inBag):
            HStack(spacing: 4) {
                ItemIconView(item: item, size: 16)
                Text(item.displayName(language) + (inBag ? " · " + store.l.evolutionInBag : ""))
                    .font(.caption).foregroundStyle(.secondary)
            }
        case .trade:
            Text(store.l.evolutionTrade).font(.caption).foregroundStyle(.secondary)
        case .hidden(let category):
            VStack(alignment: .leading, spacing: 1) {
                Text(store.l.evolutionUnknown).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                Text(category.hint(language)).font(.caption2).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        case .revealed(let edge):
            let progress = store.evolutionProgress(of: instanceID, toward: row.speciesID).map { " (\($0.current)/\($0.goal))" } ?? ""
            Text(edge.conditionText(language) + progress).font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
