import SwiftUI

/// The lines under the lead card's sprite: growth bar, progress caption, types, form note, nature, original trainer, growth badge.
/// Everything is read from the store once (`Content`), because the card builds this block once per fit step.
@MainActor
struct HomeLeadCardInfo: View {
    struct Content {
        let progress: Double
        let progressLabel: String
        let progressCaption: String?
        let types: [String]
        let language: AppLanguage
        let formNote: String?
        let nature: String
        let originalTrainer: (label: String, name: String)?
        let growthBadge: String?
        let pokerus: (mark: PokerusMark, label: String)?

        @MainActor init(store: CompanionStore, lead: HomePartyRow, trainerName: String?) {
            let l = store.l
            let tokens = store.state.active.map(store.levelProgressTokens(of:)) ?? (used: 0, total: 1)
            progress = lead.progress
            progressLabel = CompanionHeader.progressDetail(used: tokens.used, total: tokens.total)
            progressCaption = HomeProgressCaption.make(store: store).text(l)
            types = lead.types
            language = store.language
            if let id = lead.speciesID, !lead.types.isEmpty, !PokemonForm.isDefault(store.currentForm, speciesID: id),
               lead.form?.isRegional != true, lead.mega == nil, lead.gmax == nil {   // a regional form's types are its own
                formNote = l.defaultFormDataNote
            } else {
                formNote = nil
            }
            nature = HomePartyMenu.leadCaption(store: store)
            originalTrainer = HomePartyMenu.originalTrainerParts(
                store: store, myName: trainerName ?? TrainerName.current(defaults: .standard, hostName: TrainerName.hostName))
            growthBadge = store.growthMultiplier.map(l.growthBoost)
            pokerus = lead.pokerusMark.map { ($0, PokerusText.detail(slotID: lead.slotID, in: store.state, l: l) ?? "") }
        }
    }

    let content: Content
    let spacing: CGFloat
    let font: Font
    let badgeSize: CGFloat
    /// Puts the original trainer's name on its own line under a small label, and a divider above the nature.
    let splitTrainer: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) {
            LabeledProgressBar(value: content.progress, label: content.progressLabel)
            if let text = content.progressCaption { singleLine(Text(text).font(font).foregroundStyle(.tertiary)) }
            if !content.types.isEmpty { TypeBadges(types: content.types, language: content.language, size: badgeSize, fitsWidth: true) }
            if let note = content.formNote { singleLine(Text(note).font(font).foregroundStyle(.secondary)) }
            if splitTrainer { Rectangle().fill(Color.secondary.opacity(0.2)).frame(height: 1) }
            if !content.nature.isEmpty || content.pokerus != nil {
                HStack(spacing: 4) {
                    if !content.nature.isEmpty { singleLine(Text(content.nature).font(font).foregroundStyle(.secondary)) }
                    if let p = content.pokerus { PokerusMarkView(mark: p.mark, label: p.label, size: 8, horizontalPadding: 5) }
                }
            }
            if let ot = content.originalTrainer {
                if splitTrainer {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(ot.label).font(.system(size: 9)).foregroundStyle(.tertiary).lineLimit(1)
                        Text(ot.name).font(.caption).foregroundStyle(.secondary)
                            .lineLimit(1).minimumScaleFactor(0.8).truncationMode(.tail)
                    }
                } else {
                    singleLine(Text("\(ot.label) \(ot.name)").font(font).foregroundStyle(.secondary))
                }
            }
            if let badge = content.growthBadge { Badge(badge, tint: .orange, style: .tinted, size: badgeSize).fixedSize() }
        }
    }

    private func singleLine(_ text: Text) -> some View {
        text.lineLimit(1).minimumScaleFactor(0.6).truncationMode(.tail)
    }
}
