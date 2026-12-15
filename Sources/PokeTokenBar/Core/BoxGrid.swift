import Foundation
import Observation

/// Collection tab sections, in display order.
enum CollectionSection: CaseIterable {
    case dex, box, log

    func title(in l: L) -> String {
        switch self {
        case .dex: l.dexTitle
        case .box: l.boxTitle
        case .log: l.catchLogTitle
        }
    }
}

/// What the Collection tab draws. With nothing registered the dex/log have nothing to show, but a box
/// can still hold eggs or mons moved out of the party, so the section row stays reachable then.
enum CollectionLayout: Equatable {
    case empty
    case sections(showing: CollectionSection, isPlaceholder: Bool)

    static func resolve(hasRegisteredSpecies: Bool, hasBoxedContent: Bool,
                        selected: CollectionSection, userPickedSection: Bool) -> CollectionLayout {
        if hasRegisteredSpecies { return .sections(showing: selected, isPlaceholder: false) }
        guard hasBoxedContent else { return .empty }
        guard userPickedSection else { return .sections(showing: .box, isPlaceholder: false) }
        return .sections(showing: selected, isPlaceholder: selected != .box)
    }

    @MainActor
    static func resolve(store: CompanionStore, navigation: PopoverNavigation) -> CollectionLayout {
        resolve(hasRegisteredSpecies: store.hasRegisteredSpecies, hasBoxedContent: store.hasBoxedContent,
                selected: navigation.collectionSection, userPickedSection: navigation.userPickedCollectionSection)
    }
}

/// One of a box's 30 cells. Same data as a party cell; `isRepresentative` is always false here.
typealias BoxGridCell = PartyStripCell

struct BoxGridAction: Equatable {
    enum Kind { case moveToParty, release }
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

enum BoxGrid {
    /// Always `Box.capacity` cells: individuals, then eggs, then empties.
    static func cells(forBoxAt index: Int, in state: CompanionState) -> [BoxGridCell] {
        let source = state.boxes[index]
        let mons = source.mons.map {
            BoxGridCell(slotID: $0.profile?.instanceID,
                        kind: .mon(speciesID: $0.currentID, isShiny: $0.displaysShiny, form: $0.form),
                        isRepresentative: false)
        }
        let eggs = source.eggs.map { BoxGridCell(slotID: $0.id, kind: .egg, isRepresentative: false) }
        let filled = Array((mons + eggs).prefix(Box.capacity))
        let empties = (filled.count..<Box.capacity).map { _ in
            BoxGridCell(slotID: nil, kind: .empty, isRepresentative: false)
        }
        return filled + empties
    }

    static func actions(for slotID: String, in state: CompanionState) -> [BoxGridAction] {
        guard boxIndex(of: slotID, in: state) != nil else { return [] }
        let full = state.party.count >= CompanionState.maxPartySize
        return [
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

    static func boxIndex(of slotID: String, in state: CompanionState) -> Int? {
        state.boxes.firstIndex { box in
            box.mons.contains { $0.profile?.instanceID == slotID } || box.eggs.contains { $0.id == slotID }
        }
    }
}

/// Box paging, selection and the inline release confirmation.
/// Every method re-checks that the selected slot is still in the shown box first: `store.release` and
/// `store.moveToParty` only look at the id, so a stale selection must never reach them.
@MainActor @Observable
final class BoxController {
    enum Stage { case actions, confirmingRelease }

    private let store: CompanionStore
    private(set) var boxIndex = 0
    private(set) var selectedSlotID: String?
    private(set) var stage: Stage = .actions

    init(store: CompanionStore) { self.store = store }

    var canGoPrevious: Bool { boxIndex > 0 }
    var canGoNext: Bool { boxIndex < store.state.boxes.count - 1 }

    func goPrevious() { if canGoPrevious { boxIndex -= 1; clear() } }
    func goNext() { if canGoNext { boxIndex += 1; clear() } }

    func select(_ slotID: String?) {
        guard let slotID, isShown(slotID) else { return }
        selectedSlotID = selectedSlotID == slotID ? nil : slotID
        stage = .actions
    }

    func perform(_ kind: BoxGridAction.Kind) {
        guard let id = liveSelection,
              let action = BoxGrid.actions(for: id, in: store.state).first(where: { $0.kind == kind }),
              action.disabledReason == nil else { return }
        switch kind {
        case .release: requestRelease()
        case .moveToParty: if store.moveToParty(slotID: id) { clear() }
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
