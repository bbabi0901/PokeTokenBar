import SwiftUI

/// Cell and action-area frames in the strip's named coordinate space; reduced into a `PartyStripLayout`.
private struct PartyStripFramesKey: PreferenceKey {
    struct Frames: Equatable, Sendable {
        var cells: [Int: CGRect] = [:]
        var actionArea: CGRect?
    }
    static let defaultValue = Frames()
    static func reduce(value: inout Frames, nextValue: () -> Frames) {
        let next = nextValue()
        value.cells.merge(next.cells) { _, new in new }
        value.actionArea = next.actionArea ?? value.actionArea
    }
}

/// Home party strip: six fixed-size cells plus, right under them, the selected cell's action row.
/// The cell width does not depend on the action row, so selecting never moves the cells.
@MainActor
struct PartyStripView: View {
    let store: CompanionStore
    let controller: PartyStripController
    var spriteStore: SpriteStore = .shared
    var onLayout: (@MainActor (PartyStripLayout) -> Void)? = nil

    private static let space = "partyStrip"
    private static let cellSize: CGFloat = 48
    private static let spacing: CGFloat = 4

    var body: some View {
        let l = store.l
        let cells = PartyStrip.cells(for: store.state)
        let report = onLayout
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: Self.spacing) {
                ForEach(Array(cells.enumerated()), id: \.offset) { index, cell in
                    cellView(cell, l)
                        .background(GeometryReader { proxy in
                            Color.clear.preference(key: PartyStripFramesKey.self,
                                                   value: .init(cells: [index: proxy.frame(in: .named(Self.space))]))
                        })
                }
            }
            if let id = controller.selectedSlotID, let slot = store.state.party.first(where: { $0.id == id }) {
                actionRow(slot, l)
                    .background(GeometryReader { proxy in
                        Color.clear.preference(key: PartyStripFramesKey.self,
                                               value: .init(actionArea: proxy.frame(in: .named(Self.space))))
                    })
            }
        }
        .frame(maxWidth: PopoverMetrics.scrollContentWidth, alignment: .leading)
        .coordinateSpace(name: Self.space)
        .onPreferenceChange(PartyStripFramesKey.self) { frames in
            guard let report else { return }
            let layout = PartyStripLayout(cells: (0..<6).compactMap { frames.cells[$0] }, actionArea: frames.actionArea)
            Task { @MainActor in report(layout) }
        }
    }

    // MARK: cells

    @ViewBuilder
    private func cellView(_ cell: PartyStripCell, _ l: L) -> some View {
        let shape = RoundedRectangle(cornerRadius: 8)
        if cell.kind == .empty {
            shape.strokeBorder(Color.secondary.opacity(0.3), style: StrokeStyle(lineWidth: 1, dash: [3]))
                .frame(width: Self.cellSize, height: Self.cellSize)
                .accessibilityLabel(l.partyEmptySlot)
        } else {
            let selected = cell.slotID != nil && cell.slotID == controller.selectedSlotID
            let cellLabel = label(of: cell, l)
            Button { controller.select(cell.slotID) } label: {
                sprite(cell)
                    .frame(width: Self.cellSize, height: Self.cellSize)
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
            .help(cellLabel)
            .accessibilityLabel(cellLabel)
        }
    }

    @ViewBuilder
    private func sprite(_ cell: PartyStripCell) -> some View {
        switch cell.kind {
        case .mon(let id, let shiny, let form):
            SpriteView(speciesID: id, size: 40, shiny: shiny, spriteStore: spriteStore, form: form)
                .frame(width: 40, height: 40)
        case .egg, .empty:
            SpriteView(speciesID: nil, size: 32, spriteStore: spriteStore).frame(width: 40, height: 40)
        }
    }

    private func label(of cell: PartyStripCell, _ l: L) -> String {
        let slotName = cell.slotID.flatMap { id in store.state.party.first { $0.id == id } }.map { name(of: $0, l) } ?? ""
        return cell.isRepresentative ? "\(slotName) · \(l.representativeBadge)" : slotName
    }

    /// A non-representative party mon has no loaded line, so its own saved names (or the number) stand in.
    private func name(of slot: PartySlot, _ l: L) -> String {
        guard let mon = slot.mon else { return l.partyEgg }
        if slot.id == store.state.representativeID { return store.displayName }
        let id = mon.currentID
        let line = store.currentLine?.baseID == mon.baseID ? store.currentLine : nil
        let names = mon.names?[id] ?? line?.names[id] ?? [:]
        return store.formDisplayName(store.language.resolveName(names) ?? "#\(id)", speciesID: id, form: mon.form)
    }

    // MARK: action row

    @ViewBuilder
    private func actionRow(_ slot: PartySlot, _ l: L) -> some View {
        let slotName = name(of: slot, l)
        VStack(alignment: .leading, spacing: 4) {
            if controller.stage == .confirmingRelease {
                HStack(spacing: 8) {
                    Text(l.partyReleaseConfirm(slotName))
                        .font(.caption2).foregroundStyle(.secondary).lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button(l.partyRelease) { controller.confirmRelease() }
                        .buttonStyle(.borderedProminent).controlSize(.small).tint(.red).fixedSize()
                    Button(l.cancel) { controller.cancelRelease() }
                        .buttonStyle(.borderless).controlSize(.small).fixedSize()
                }
            } else {
                let actions = PartyStrip.actions(for: slot.id, in: store.state)
                HStack(spacing: 6) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(slotName).font(.caption.weight(.semibold)).lineLimit(1).truncationMode(.tail)
                        if let mon = slot.mon, slot.id != store.state.representativeID {
                            Text(l.stage(mon.stageIndex + 1, mon.totalForms))
                                .font(.caption2).foregroundStyle(.tertiary).lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if actions.isEmpty {
                        Badge(l.representativeBadge, tint: .accent).fixedSize()
                    }
                    ForEach(actions, id: \.kind) { action in
                        Button(title(action.kind, l)) { controller.perform(action.kind) }
                            .buttonStyle(.bordered).controlSize(.small).fixedSize()
                            .disabled(action.disabledReason != nil)
                            .help(action.disabledReason?.text(in: l) ?? title(action.kind, l))
                    }
                }
                if let reason = actions.compactMap(\.disabledReason).first {
                    Text(reason.text(in: l)).font(.caption2).foregroundStyle(.tertiary)
                }
            }
        }
        .padding(6)
        .background(Color.secondary.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    private func title(_ kind: PartyStripAction.Kind, _ l: L) -> String {
        switch kind {
        case .makeRepresentative: l.partyMakeRepresentative
        case .sendToBox: l.partySendToBox
        case .release: l.partyRelease
        }
    }
}

/// The header's own strip when no controller is injected.
@MainActor
struct OwnedPartyStripView: View {
    let store: CompanionStore
    var spriteStore: SpriteStore = .shared
    @State private var controller: PartyStripController

    init(store: CompanionStore, spriteStore: SpriteStore = .shared) {
        self.store = store
        self.spriteStore = spriteStore
        _controller = State(initialValue: PartyStripController(store: store))
    }

    var body: some View { PartyStripView(store: store, controller: controller, spriteStore: spriteStore) }
}
