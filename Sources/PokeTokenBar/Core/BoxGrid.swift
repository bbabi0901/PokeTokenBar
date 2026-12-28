import Foundation
import Observation

/// One of a box's 30 cells. Same data as a party cell; `isRepresentative` is always false here.
typealias BoxGridCell = PartyStripCell

struct BoxGridAction: Equatable {
    enum Kind: Hashable {
        case moveToParty, release, megaEvolve(Int), revertMega, gigantamax, revertGigantamax
        var isMega: Bool { if case .megaEvolve = self { true } else { [.revertMega, .gigantamax, .revertGigantamax].contains(self) } }
    }
    enum DisabledReason: Equatable {
        case partyFull
        func text(in l: L) -> String {
            switch self {
            case .partyFull: l.boxPartyFull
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

struct BoxHeader: Equatable {
    /// 1-based.
    var number: Int
    var filled: Int
    var capacity: Int
}

/// Cell and action-area frames in the grid's own coordinate space, reported to tests via `BoxGridView.onLayout`.
struct BoxGridLayout: Equatable {
    var cells: [CGRect]
    var actionArea: CGRect?
}

private extension PartyStripAction.Kind {
    var boxKind: BoxGridAction.Kind {
        switch self {
        case .megaEvolve(let id): .megaEvolve(id)
        case .gigantamax: .gigantamax
        case .revertGigantamax: .revertGigantamax
        default: .revertMega
        }
    }
}

enum BoxGrid {
    /// Always `Box.capacity` cells: individuals, then eggs, then empties.
    static func cells(forBoxAt index: Int, in state: CompanionState, picked: Set<String> = []) -> [BoxGridCell] {
        let source = state.boxes[index]
        let mons = source.mons.map {
            BoxGridCell(slotID: $0.profile?.instanceID,
                        kind: .mon(speciesID: $0.currentID, isShiny: $0.displaysShiny, form: $0.specialLook ?? $0.form),
                        isRepresentative: false, pokerusMark: PokerusMark.of($0.pokerus),
                        isPicked: $0.profile.map { picked.contains($0.instanceID) } ?? false)
        }
        let eggs = source.eggs.map { BoxGridCell(slotID: $0.id, kind: .egg, isRepresentative: false, isPicked: picked.contains($0.id)) }
        let filled = Array((mons + eggs).prefix(Box.capacity))
        let empties = (filled.count..<Box.capacity).map { _ in
            BoxGridCell(slotID: nil, kind: .empty, isRepresentative: false)
        }
        return filled + empties
    }

    static func actions(for slotID: String, in state: CompanionState) -> [BoxGridAction] {
        guard boxIndex(of: slotID, in: state) != nil else { return [] }
        let full = state.party.count >= CompanionState.maxPartySize
        return PartyStrip.megaKinds(for: slotID, in: state).map { BoxGridAction(kind: $0.boxKind) } + [
            BoxGridAction(kind: .moveToParty, disabledReason: full ? .partyFull : nil),
            BoxGridAction(kind: .release),
        ]
    }

    static func header(forBoxAt index: Int, in state: CompanionState) -> BoxHeader {
        BoxHeader(number: index + 1,
                  filled: state.boxes[index].filled,
                  capacity: Box.capacity)
    }

    /// The boxed individual's own saved name for its current species, `#<id>` while none is saved. Eggs and unknown ids: "".
    @MainActor static func displayName(for slotID: String, in state: CompanionState, language: AppLanguage) -> String {
        guard let mon = state.boxes.lazy.flatMap(\.mons).first(where: { $0.profile?.instanceID == slotID }) else { return "" }
        return PartyStrip.displayName(for: PartySlot(id: slotID, mon: mon), language: language)
    }

    /// The Pokédex cell of the species a boxed individual's cell shows (a disguised Ditto: the disguise). Eggs and unknown ids: nil.
    @MainActor static func dexTarget(for slotID: String, in store: CompanionStore) -> String? {
        store.state.boxMons.first { $0.profile?.instanceID == slotID }.flatMap { store.dexLinkTargets[$0.currentID] }
    }

    static func boxIndex(of slotID: String, in state: CompanionState) -> Int? {
        state.boxes.firstIndex { box in
            box.mons.contains { $0.profile?.instanceID == slotID } || box.eggs.contains { $0.id == slotID }
        }
    }
}

/// Box paging, selection, multi-select mode and the inline release confirmations.
/// Every single-slot method re-checks that the selected slot is still in the shown box first: `store.release` and
/// `store.moveToParty` only look at the id, so a stale selection must never reach them.
/// Multi-select picks span boxes and are re-checked at request and confirm time (`releasablePicked`):
/// a pick that left the boxes, vanished or is now the trade's offered/given slot is not released.
@MainActor @Observable
final class BoxController {
    enum Stage { case actions, confirmingRelease, confirmingBulkRelease }

    private let store: CompanionStore
    private(set) var boxIndex = 0
    private(set) var selectedSlotID: String?
    private(set) var stage: Stage = .actions
    /// Multi-select mode (D60): taps pick cells of the shown box instead of selecting one.
    private(set) var isSelecting = false
    private(set) var picked: Set<String> = []

    init(store: CompanionStore) { self.store = store }

    var canGoPrevious: Bool { boxIndex > 0 }
    var canGoNext: Bool { boxIndex < store.state.boxes.count - 1 }

    func goPrevious() { if canGoPrevious { boxIndex -= 1; clear() } }
    func goNext() { if canGoNext { boxIndex += 1; clear() } }
    func page(by step: Int) {
        if step > 0 { goNext() } else if step < 0 { goPrevious() }
    }

    func select(_ slotID: String?) {
        guard !isSelecting, let slotID, isShown(slotID) else { return }
        selectedSlotID = selectedSlotID == slotID ? nil : slotID
        stage = .actions
    }

    func toggleSelecting() {
        isSelecting.toggle()
        picked = []
        clear()
    }

    func togglePick(_ slotID: String?) {
        guard isSelecting, let slotID, isShown(slotID), slotID != store.tradeOfferedID,
              slotID != store.state.pendingTrade?.givenID else { return }
        if !picked.insert(slotID).inserted { picked.remove(slotID) }
        stage = .actions
    }

    /// Picks that may still be released right now, sorted. The bar count, the confirmation and the release all use this.
    var releasablePicked: [String] {
        picked.filter {
            BoxGrid.boxIndex(of: $0, in: store.state) != nil && $0 != store.tradeOfferedID && $0 != store.state.pendingTrade?.givenID
        }.sorted()
    }

    /// The number on the header's check button; nil hides it.
    var pickBadge: Int? {
        let n = releasablePicked.count
        return isSelecting && n > 0 ? n : nil
    }

    var canReleasePicked: Bool { isSelecting && !releasablePicked.isEmpty }

    func requestBulkRelease() {
        if canReleasePicked { stage = .confirmingBulkRelease }
    }

    /// Releases the picks still in any box; one that moved or vanished meanwhile is skipped.
    func confirmBulkRelease() {
        guard canReleasePicked, stage == .confirmingBulkRelease else { return }
        store.release(slotIDs: releasablePicked)
        isSelecting = false
        picked = []
        clear()
    }

    func cancelBulkRelease() {
        if stage == .confirmingBulkRelease { stage = .actions }
    }

    func perform(_ kind: BoxGridAction.Kind) {
        guard let id = liveSelection,
              let action = BoxGrid.actions(for: id, in: store.state).first(where: { $0.kind == kind }),
              action.disabledReason == nil else { return }
        switch kind {
        case .release: requestRelease()
        case .moveToParty: if store.moveToParty(slotID: id) { clear() }
        case .megaEvolve(let pokemonID): if let entry = MegaEvolutions.entry(pokemonID: pokemonID) { store.megaEvolve(id, to: entry) }
        case .revertMega: store.revertMega(id)
        case .gigantamax: if let entry = store.state.gigantamaxOption(forIndividual: id) { store.gigantamax(id, to: entry) }
        case .revertGigantamax: store.revertGigantamax(id)
        }
    }

    func requestRelease() {
        guard liveSelection != nil else { return }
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

    private func isShown(_ slotID: String) -> Bool {
        BoxGrid.boxIndex(of: slotID, in: store.state) == boxIndex
    }

    /// The selection if its slot is still in the shown box; otherwise the selection is dropped.
    private var liveSelection: String? {
        guard let id = selectedSlotID else { return nil }
        if isShown(id) { return id }
        clear()
        return nil
    }

    private func clear() {
        selectedSlotID = nil
        stage = .actions
    }
}
