import SwiftUI

/// Cell and action-area frames in the grid's named coordinate space; reduced into a `BoxGridLayout`.
private struct BoxGridFramesKey: PreferenceKey {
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

/// The Box tab: header (name, filled/30, paging), a 5x6 grid of 60pt cells, and the
/// selected cell's action row right under the grid. The cell width does not depend on the action row.
@MainActor
struct BoxGridView: View {
    let store: CompanionStore
    let controller: BoxController
    var spriteStore: SpriteStore = .shared
    var onLayout: (@MainActor (BoxGridLayout) -> Void)? = nil
    /// Shows the [Trade] button left of the page arrows (#102); nil in tests and anywhere without a trade entry.
    var onTrade: (@MainActor () -> Void)? = nil
    /// Opens a species' Pokédex detail page (`PopoverNavigation.openDexEntry`). nil = no [Pokédex] button.
    var onOpenDexEntry: ((String) -> Void)? = nil

    private static let space = "boxGrid"
    private static let spacing: CGFloat = 4
    private static let columns = 5

    var body: some View {
        let l = store.l
        let cells = BoxGrid.cells(forBoxAt: controller.boxIndex, in: store.state, picked: controller.picked)
        let head = BoxGrid.header(forBoxAt: controller.boxIndex, in: store.state)
        let report = onLayout
        VStack(alignment: .leading, spacing: 6) {
            header(head, l)
            VStack(alignment: .leading, spacing: Self.spacing) {
                ForEach(0..<(Box.capacity / Self.columns), id: \.self) { row in
                    HStack(spacing: Self.spacing) {
                        ForEach(0..<Self.columns, id: \.self) { column in
                            let index = row * Self.columns + column
                            cellView(cells[index], l)
                                .background(GeometryReader { proxy in
                                    Color.clear.preference(key: BoxGridFramesKey.self,
                                                           value: .init(cells: [index: proxy.frame(in: .named(Self.space))]))
                                })
                        }
                    }
                }
            }
            if controller.isSelecting {
                bulkRow(l)
                    .background(GeometryReader { proxy in
                        Color.clear.preference(key: BoxGridFramesKey.self,
                                               value: .init(actionArea: proxy.frame(in: .named(Self.space))))
                    })
            } else if let id = controller.selectedSlotID, BoxGrid.boxIndex(of: id, in: store.state) == controller.boxIndex {
                actionRow(id, l)
                    .background(GeometryReader { proxy in
                        Color.clear.preference(key: BoxGridFramesKey.self,
                                               value: .init(actionArea: proxy.frame(in: .named(Self.space))))
                    })
            }
        }
        .frame(maxWidth: PopoverMetrics.scrollContentWidth, alignment: .leading)
        .coordinateSpace(name: Self.space)
        .onPreferenceChange(BoxGridFramesKey.self) { frames in
            guard let report else { return }
            let layout = BoxGridLayout(cells: (0..<Box.capacity).compactMap { frames.cells[$0] }, actionArea: frames.actionArea)
            Task { @MainActor in report(layout) }
        }
        .task { await store.backfillMissingDexNames() }   // boxed mons' names must not wait for the dex (#9)
    }

    // MARK: header

    private func header(_ head: BoxHeader, _ l: L) -> some View {
        HStack(spacing: 6) {
            HStack(spacing: 6) {
                Text(l.boxName(head.number)).font(.system(size: 13, weight: .semibold))
                Text("\(head.filled) / \(head.capacity)")
                    .font(.system(size: 12)).monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1).fixedSize().layoutPriority(1)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(l.boxName(head.number)), \(head.filled) / \(head.capacity)")
            Spacer(minLength: 4)
            Button { controller.toggleSelecting() } label: {
                HStack(spacing: 4) {
                    Image(systemName: controller.isSelecting ? "checkmark.circle.fill" : "checkmark.circle")
                    if let n = controller.pickBadge { Text("\(n)").font(.system(size: 12, weight: .semibold)).monospacedDigit() }
                }
                .foregroundStyle(controller.isSelecting ? Color.accentColor : Color.primary)
            }
            .buttonStyle(.bordered).controlSize(.small).fixedSize()
            .accessibilityLabel([controller.isSelecting ? l.boxSelectDone : l.boxSelect, controller.pickBadge.map(l.boxPickedCount)]
                .compactMap { $0 }.joined(separator: ", "))
            .help(controller.isSelecting ? l.boxSelectDone : l.boxSelect)
            if let onTrade, !controller.isSelecting {
                Button(action: onTrade) { Image(systemName: "arrow.left.arrow.right") }
                    .buttonStyle(.bordered).controlSize(.small).fixedSize()
                    .accessibilityLabel(l.tradeTitle).help(l.tradeTitle)
            }
            if store.state.boxes.count > 1 {
                DexPageButton(forward: false, label: l.dexPagePrev) { controller.goPrevious() }
                    .disabled(!controller.canGoPrevious)
                DexPageButton(forward: true, label: l.dexPageNext) { controller.goNext() }
                    .disabled(!controller.canGoNext)
            }
        }
        .frame(height: 28)
    }

    // MARK: cells

    private func cellView(_ cell: BoxGridCell, _ l: L) -> some View {
        StripCellView(cell: cell,
                      selected: cell.slotID != nil && cell.slotID == controller.selectedSlotID,
                      label: cell.slotID.map { slotName($0, l) } ?? "",
                      emptyLabel: l.partyEmptySlot,
                      pokerusHelp: PokerusText.help(slotID: cell.slotID, in: store.state, l: l),
                      spriteStore: spriteStore) {
            if controller.isSelecting { controller.togglePick(cell.slotID) } else { controller.select(cell.slotID) }
        }
    }

    private func slotName(_ id: String, _ l: L) -> String {
        let shown = BoxGrid.displayName(for: id, in: store.state, language: store.language)
        return shown.isEmpty ? l.partyEgg : shown
    }

    // MARK: bulk row

    private func bulkRow(_ l: L) -> some View {
        let n = controller.releasablePicked.count
        return HStack(spacing: 8) {
            if controller.stage == .confirmingBulkRelease {
                Text(l.boxBulkReleaseConfirm(n)).font(.caption2).foregroundStyle(.secondary).lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button(l.partyRelease) { controller.confirmBulkRelease() }
                    .buttonStyle(.borderedProminent).controlSize(.small).tint(.red).fixedSize()
                Button(l.cancel) { controller.cancelBulkRelease() }
                    .buttonStyle(.borderless).controlSize(.small).fixedSize()
            } else {
                Text(l.boxPickedCount(n)).font(.caption.weight(.semibold))
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button(l.partyRelease) { controller.requestBulkRelease() }
                    .buttonStyle(.borderedProminent).controlSize(.small).tint(.red).fixedSize()
                    .disabled(!controller.canReleasePicked)
            }
        }
        .padding(6)
        .background(Color.secondary.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    // MARK: action row

    @ViewBuilder
    private func actionRow(_ id: String, _ l: L) -> some View {
        let shownName = slotName(id, l)
        VStack(alignment: .leading, spacing: 4) {
            if controller.stage == .confirmingRelease {
                HStack(spacing: 8) {
                    Text(l.partyReleaseConfirm(shownName))
                        .font(.caption2).foregroundStyle(.secondary).lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button(l.partyRelease) { controller.confirmRelease() }
                        .buttonStyle(.borderedProminent).controlSize(.small).tint(.red).fixedSize()
                    Button(l.cancel) { controller.cancelRelease() }
                        .buttonStyle(.borderless).controlSize(.small).fixedSize()
                }
            } else {
                let actions = BoxGrid.actions(for: id, in: store.state)
                HStack(spacing: 6) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(shownName).font(.caption.weight(.semibold)).lineLimit(1).truncationMode(.tail)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if let onOpenDexEntry, let target = BoxGrid.dexTarget(for: id, in: store) {
                        Button(l.dexTitle) { onOpenDexEntry(target) }
                            .buttonStyle(.bordered).controlSize(.small).fixedSize()
                    }
                    ForEach(actions.filter { !$0.kind.isMega }, id: \.kind) { action in
                        Button(title(action.kind, l)) { controller.perform(action.kind) }
                            .buttonStyle(.bordered).controlSize(.small).fixedSize()
                            .disabled(action.disabledReason != nil)
                            .help(action.disabledReason?.text(in: l) ?? title(action.kind, l))
                    }
                }
                let megaActions = actions.filter { $0.kind.isMega }
                if !megaActions.isEmpty {
                    HStack(spacing: 6) {
                        ForEach(megaActions, id: \.kind) { action in
                            Button(title(action.kind, l)) { controller.perform(action.kind) }
                                .buttonStyle(.bordered).controlSize(.small).fixedSize()
                        }
                        Spacer(minLength: 0)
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

    private func title(_ kind: BoxGridAction.Kind, _ l: L) -> String {
        switch kind {
        case .moveToParty: l.boxMoveToParty
        case .release: l.partyRelease
        case .megaEvolve(let pokemonID): MegaEvolutions.buttonTitle(pokemonID: pokemonID, language: store.language)
        case .revertMega, .revertGigantamax: l.partyRevertMega
        case .gigantamax: l.partyGigantamax
        }
    }
}
