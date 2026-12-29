import SwiftUI

/// The result page: what arrived (with the arrival evolution), or why nothing happened.
@MainActor
struct TradeResultView: View {
    let store: CompanionStore
    let model: TradeScreenModel
    let result: TradeScreenResult
    let spriteStore: SpriteStore

    var body: some View {
        let l = store.l
        let received = receivedMon
        let name = shownName(received, l)
        VStack(spacing: 10) {
            TradeTitleRow(title: l.tradeTitle, trailing: model.partnerName)
            switch result {
            case .received(_, let species, let evolvedFrom):
                if let from = evolvedFrom, let species {
                    HStack(alignment: .bottom, spacing: 8) {
                        sprite(from, 54, scale: 1)
                        Image(systemName: "arrow.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(.secondary).padding(.bottom, 20)
                        sprite(species, 120, mon: received)
                    }
                } else {
                    sprite(species, 96, mon: received)
                }
                Text(result.title(in: l, name: name)).font(.system(size: 15, weight: .semibold)).multilineTextAlignment(.center).lineLimit(2)
                if let detail = result.detail(in: l, name: name, fromName: fromName(received)) {
                    Text(detail).font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center).lineLimit(3)
                }
                if let mon = received {
                    HStack(spacing: 4) {
                        Text("Lv.\(store.level(of: mon))").font(.caption).monospacedDigit().foregroundStyle(.secondary)
                        Text("·").font(.caption).foregroundStyle(.tertiary)
                        HeldItemLabel(item: mon.heldEntry, language: store.language, l: l)
                    }
                    Text(OriginalTrainerText.line(for: mon.originalTrainer, myName: model.trainerName, l: l))
                        .font(.caption).foregroundStyle(.secondary)
                }
            case .cancelled:
                icon("xmark.circle", l, name)
                Text(l.tradeNothingChanged).font(.caption2).foregroundStyle(.tertiary)
            case .interrupted:
                icon("exclamationmark.triangle", l, name)
            case .recovered(let applied):
                icon(applied ? "checkmark.circle" : "arrow.triangle.2.circlepath", l, name)
            }
            Button(l.close) { model.dismissResult() }.buttonStyle(.borderedProminent).controlSize(.large).padding(.top, 6)
        }
        .frame(maxWidth: .infinity)
    }

    /// The received individual as it sits in this save now (nil for an egg or a result without one).
    private var receivedMon: MonState? {
        if case .received(let id, _, _) = result { return store.state.individual(id: id) }
        return nil
    }

    private func shownName(_ mon: MonState?, _ l: L) -> String {
        guard let mon, case .received(let id, _, _) = result else { return l.partyEgg }
        return PartyStrip.displayName(for: PartySlot(id: id, mon: mon), language: store.language)
    }

    /// The received individual's name before the arrival evolution, from the names it carries. A trade evolution
    /// keeps `form`, so it is also the form it had before.
    private func fromName(_ mon: MonState?) -> String? {
        guard case .received(_, _, let from?) = result else { return nil }
        let name = mon?.names?[from].flatMap { store.language.resolveName($0) } ?? "#\(from)"
        return store.formDisplayName(name, speciesID: from, form: mon?.form)
    }

    @ViewBuilder
    private func icon(_ symbol: String, _ l: L, _ name: String) -> some View {
        Image(systemName: symbol).font(.system(size: 40)).foregroundStyle(.secondary).padding(.vertical, 12)
        Text(result.title(in: l, name: name)).font(.system(size: 15, weight: .semibold)).multilineTextAlignment(.center).lineLimit(2)
        if let detail = result.detail(in: l, name: name) {
            Text(detail).font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center).lineLimit(3)
        }
    }

    private func sprite(_ species: Int?, _ size: CGFloat, scale: CGFloat = 2, mon: MonState? = nil) -> some View {
        SpriteView(speciesID: species, size: size, shiny: mon?.displaysShiny ?? false, spriteStore: spriteStore,
                   form: mon.flatMap { $0.specialLook ?? $0.form }, fit: .content(maxScale: scale, bottom: true))
            .frame(width: size, height: size)
    }
}
