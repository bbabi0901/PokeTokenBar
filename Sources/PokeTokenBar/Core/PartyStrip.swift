import Foundation
import Observation

/// One of the six home party cells. Pure data: the view only draws it.
struct PartyStripCell: Equatable {
    enum Kind: Equatable {
        case mon(speciesID: Int, isShiny: Bool, form: PokemonForm?)
        case egg
        case empty
    }
    /// nil = an empty cell (never selectable).
    let slotID: String?
    let kind: Kind
    let isRepresentative: Bool
    var pokerusMark: PokerusMark? = nil
    /// Ticked in the Box tab's multi-select mode.
    var isPicked: Bool = false
}

struct PartyStripAction: Equatable {
    enum Kind: Hashable {
        case makeRepresentative, sendToBox, release, megaEvolve(Int), revertMega, gigantamax, revertGigantamax
        /// The mega and gmax buttons sit on their own line: with two stones the row would not fit.
        var isMega: Bool { if case .megaEvolve = self { true } else { [.revertMega, .gigantamax, .revertGigantamax].contains(self) } }
    }
    enum DisabledReason: Equatable {
        case boxesFull
        func text(in l: L) -> String {
            switch self {
            case .boxesFull: l.partyBoxesFull
            }
        }
    }
    var kind: Kind
    var disabledReason: DisabledReason?
    init(kind: Kind, disabledReason: DisabledReason? = nil) {
        self.kind = kind
        self.disabledReason = disabledReason
    }
}

enum PartyStrip {
    /// The mon's own saved name for its current species, `#<id>` while none is saved (#9). Eggs have no mon: "".
    @MainActor static func displayName(for slot: PartySlot, language: AppLanguage) -> String {
        guard let mon = slot.mon else { return "" }
        let id = mon.currentID
        let speciesName = mon.names?[id].flatMap { language.resolveName($0) }
        if let mega = mon.megaEntry { return MegaEvolutions.label(mega, language: language, speciesName: speciesName) }
        if let gmax = mon.gmaxEntry { return Gigantamax.label(gmax, language: language, speciesName: speciesName) }
        let name = speciesName ?? "#\(id)"
        return PokemonForm.displayName(name, speciesID: id, form: mon.form, language: language)
    }

    static func cells(for state: CompanionState) -> [PartyStripCell] {
        let rep = state.representativeID
        let filled = state.party.prefix(CompanionState.maxPartySize).map { slot -> PartyStripCell in
            let kind: PartyStripCell.Kind = slot.mon.map {
                .mon(speciesID: $0.currentID, isShiny: $0.displaysShiny, form: $0.specialLook ?? $0.form)
            } ?? .egg
            return PartyStripCell(slotID: slot.id, kind: kind, isRepresentative: slot.id == rep,
                                  pokerusMark: PokerusMark.of(slot.mon?.pokerus))
        }
        let empties = (filled.count..<CompanionState.maxPartySize).map { _ in
            PartyStripCell(slotID: nil, kind: .empty, isRepresentative: false)
        }
        return filled + empties
    }

    /// [Mega Evolve] per option, or [Revert] while mega (#86); [Gigantamax] / [Revert] with a Max Soup (#88). The same row of the box grid.
    static func megaKinds(for slotID: String, in state: CompanionState) -> [PartyStripAction.Kind] {
        let mon = state.individual(id: slotID)
        if mon?.megaEntry != nil { return [.revertMega] }
        if mon?.gmaxEntry != nil { return state.maxSoupCount >= 1 ? [.revertGigantamax] : [] }
        return state.megaOptions(forIndividual: slotID).map { .megaEvolve($0.pokemonID) }
            + (state.gigantamaxOption(forIndividual: slotID) == nil ? [] : [.gigantamax])
    }

    /// The representative only gets the mega buttons: it stays the lead and cannot be boxed or released here.
    static func actions(for slotID: String, in state: CompanionState) -> [PartyStripAction] {
        guard state.party.contains(where: { $0.id == slotID }) else { return [] }
        let mega = megaKinds(for: slotID, in: state).map { PartyStripAction(kind: $0) }
        guard slotID != state.representativeID else { return mega }
        let boxesFull = !state.boxes.isEmpty && !state.boxes.contains(where: \.hasRoom)
        return mega + [
            PartyStripAction(kind: .makeRepresentative),
            PartyStripAction(kind: .sendToBox, disabledReason: boxesFull ? .boxesFull : nil),
            PartyStripAction(kind: .release),
        ]
    }
}

/// Selection and the inline release confirmation for the home party strip.
/// Every method re-checks that the selected slot is still in the party first: `store.release` would also
/// delete a boxed slot, so a stale selection must never reach it.
@MainActor @Observable
final class PartyStripController {
    enum Stage { case actions, confirmingRelease }

    private let store: CompanionStore
    private(set) var selectedSlotID: String?
    private(set) var stage: Stage = .actions

    init(store: CompanionStore) { self.store = store }

    func select(_ slotID: String?) {
        guard let slotID, store.state.party.contains(where: { $0.id == slotID }) else { return }
        selectedSlotID = selectedSlotID == slotID ? nil : slotID
        stage = .actions
    }

    func perform(_ kind: PartyStripAction.Kind) {
        guard let id = liveSelection,
              let action = PartyStrip.actions(for: id, in: store.state).first(where: { $0.kind == kind }),
              action.disabledReason == nil else { return }
        switch kind {
        case .release: requestRelease()
        case .makeRepresentative: if store.setRepresentative(slotID: id) { clear() }
        case .sendToBox: if store.moveToBox(slotID: id) { clear() }
        case .megaEvolve(let pokemonID): if let entry = MegaEvolutions.entry(pokemonID: pokemonID) { store.megaEvolve(id, to: entry) }
        case .revertMega: store.revertMega(id)
        case .gigantamax: if let entry = store.state.gigantamaxOption(forIndividual: id) { store.gigantamax(id, to: entry) }
        case .revertGigantamax: store.revertGigantamax(id)
        }
    }

    func requestRelease() {
        guard let id = liveSelection, PartyStrip.actions(for: id, in: store.state).contains(where: { $0.kind == .release }) else { return }
        stage = .confirmingRelease
    }

    func confirmRelease() {
        guard stage == .confirmingRelease, let id = liveSelection else { return }
        if store.release(slotID: id) { clear() }
    }

    func cancelRelease() {
        guard liveSelection != nil else { return }
        stage = .actions
    }

    /// The selection if its slot is still in the party; otherwise the selection is dropped.
    private var liveSelection: String? {
        guard let id = selectedSlotID else { return nil }
        if store.state.party.contains(where: { $0.id == id }) { return id }
        clear()
        return nil
    }

    private func clear() {
        selectedSlotID = nil
        stage = .actions
    }
}
