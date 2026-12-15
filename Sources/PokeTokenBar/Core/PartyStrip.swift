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
}

struct PartyStripAction: Equatable {
    enum Kind { case makeRepresentative, sendToBox, release }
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

/// Cell and action frames in the strip's own coordinate space, reported to tests via `PartyStripView.onLayout`.
struct PartyStripLayout: Equatable {
    var cells: [CGRect]
    var actionArea: CGRect?
}

enum PartyStrip {
    /// The mon's own saved name for its current species, `#<id>` while none is saved (#9). Eggs have no mon: "".
    @MainActor static func displayName(for slot: PartySlot, language: AppLanguage) -> String {
        guard let mon = slot.mon else { return "" }
        let id = mon.currentID
        let name = mon.names?[id].flatMap { language.resolveName($0) } ?? "#\(id)"
        return PokemonForm.displayName(name, speciesID: id, form: mon.form, language: language)
    }

    static func cells(for state: CompanionState) -> [PartyStripCell] {
        let rep = state.representativeID
        let filled = state.party.prefix(CompanionState.maxPartySize).map { slot -> PartyStripCell in
            let kind: PartyStripCell.Kind = slot.mon.map {
                .mon(speciesID: $0.currentID, isShiny: $0.displaysShiny, form: $0.form)
            } ?? .egg
            return PartyStripCell(slotID: slot.id, kind: kind, isRepresentative: slot.id == rep)
        }
        let empties = (filled.count..<CompanionState.maxPartySize).map { _ in
            PartyStripCell(slotID: nil, kind: .empty, isRepresentative: false)
        }
        return filled + empties
    }

    static func actions(for slotID: String, in state: CompanionState) -> [PartyStripAction] {
        guard slotID != state.representativeID, state.party.contains(where: { $0.id == slotID }) else { return [] }
        let boxesFull = !state.boxes.isEmpty && !state.boxes.contains(where: \.hasRoom)
        return [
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
        }
    }

    func requestRelease() {
        guard let id = liveSelection, !PartyStrip.actions(for: id, in: store.state).isEmpty else { return }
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
