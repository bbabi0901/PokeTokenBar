import SwiftUI

extension HomePartyMenuView {
    /// A mon's lines under the sprite: growth bar, progress caption, types, form note, nature, original trainer, growth badge.
    /// `splitTrainer` puts the original trainer's name on its own line under a small label, and a divider above the nature.
    func leadInfo(_ lead: HomePartyRow, spacing: CGFloat, font: Font, badgeSize: CGFloat, splitTrainer: Bool) -> some View {
        let l = store.l
        return VStack(alignment: .leading, spacing: spacing) {
            let levelTokens = store.state.active.map(store.levelProgressTokens(of:)) ?? (used: 0, total: 1)
            LabeledProgressBar(value: lead.progress,
                               label: CompanionHeader.progressDetail(used: levelTokens.used, total: levelTokens.total))
            if let text = HomeProgressCaption.make(store: store).text(l) {
                singleLine(Text(text).font(font).foregroundStyle(.tertiary))
            }
            if !lead.types.isEmpty { TypeBadges(types: lead.types, language: store.language, size: badgeSize, fitsWidth: true) }
            if let id = lead.speciesID, !lead.types.isEmpty, !PokemonForm.isDefault(store.currentForm, speciesID: id),
               lead.form?.isRegional != true, lead.mega == nil, lead.gmax == nil {   // a regional form's types are its own
                singleLine(Text(l.defaultFormDataNote).font(font).foregroundStyle(.secondary))
            }
            if splitTrainer { Rectangle().fill(Color.secondary.opacity(0.2)).frame(height: 1) }
            let caption = HomePartyMenu.leadCaption(store: store)
            if !caption.isEmpty { singleLine(Text(caption).font(font).foregroundStyle(.secondary)) }
            let myName = trainerName ?? TrainerName.current(defaults: .standard, hostName: TrainerName.hostName)
            if let ot = HomePartyMenu.originalTrainerParts(store: store, myName: myName) {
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
            if let multiplier = store.growthMultiplier { Badge(l.growthBoost(multiplier), tint: .orange, style: .tinted, size: badgeSize).fixedSize() }
        }
    }
}
