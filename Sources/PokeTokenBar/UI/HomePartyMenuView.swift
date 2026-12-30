import SwiftUI

/// Lead card and row frames in the menu's named coordinate space; reduced into a `HomePartyLayout`.
private struct HomeFramesKey: PreferenceKey {
    struct Frames: Equatable, Sendable {
        var lead: CGRect?
        var rows: [Int: CGRect] = [:]
    }
    static let defaultValue = Frames()
    static func reduce(value: inout Frames, nextValue: () -> Frames) {
        let next = nextValue()
        value.lead = next.lead ?? value.lead
        value.rows.merge(next.rows) { _, new in new }
    }
}

/// Reports a view's frame through `HomeFramesKey`; attaches nothing when the menu has no `onLayout` listener.
@MainActor
private struct FrameReport: ViewModifier {
    let enabled: Bool
    let space: String
    let frames: (CGRect) -> HomeFramesKey.Frames

    @ViewBuilder
    func body(content: Content) -> some View {
        if enabled {
            content.background(GeometryReader { proxy in
                Color.clear.preference(key: HomeFramesKey.self, value: frames(proxy.frame(in: .named(space))))
            })
        } else {
            content
        }
    }
}

/// Collects `HomeFramesKey` into a `HomePartyLayout`, only once the lead and all five rows are known (indices never shift).
@MainActor
private struct LayoutReport: ViewModifier {
    let onLayout: (@MainActor (HomePartyLayout) -> Void)?
    let space: String

    @ViewBuilder
    func body(content: Content) -> some View {
        if let report = onLayout {
            content.coordinateSpace(name: space).onPreferenceChange(HomeFramesKey.self) { frames in
                let rows = (0..<HomePartyMenu.listSize).map { frames.rows[$0] }
                guard let lead = frames.lead, rows.allSatisfy({ $0 != nil }) else { return }
                let layout = HomePartyLayout(lead: lead, rows: rows.compactMap { $0 })
                Task { @MainActor in report(layout) }
            }
        } else {
            content
        }
    }
}

/// Home party menu: the lead card on the left, five member rows on the right, and under them the selected
/// row's actions. The cards never resize on selection (the action area is below, full width).
/// The lead sprite comes from `CompanionHeader`, which owns its celebration state and dex link.
@MainActor
struct HomePartyMenuView<LeadSprite: View>: View {
    let store: CompanionStore
    let eggImminent: Bool
    var spriteStore: SpriteStore = .shared
    /// My own trainer name for my own individuals; nil = the app setting.
    private let trainerName: String?
    /// nil = this view owns its controller.
    private let injected: PartyStripController?
    @State private var owned: PartyStripController
    private let leadSprite: LeadSprite
    private let onLayout: (@MainActor (HomePartyLayout) -> Void)?

    private static var space: String { "homeParty" }
    static var leadWidth: CGFloat { 112 }
    static var rowGap: CGFloat { 4 }
    /// The lead card is exactly as tall as the five side rows.
    static var leadHeight: CGFloat { rowHeight * CGFloat(HomePartyMenu.listSize) + rowGap * CGFloat(HomePartyMenu.listSize - 1) }

    init(store: CompanionStore, controller: PartyStripController?, eggImminent: Bool,
         spriteStore: SpriteStore = .shared, trainerName: String? = nil, onLayout: (@MainActor (HomePartyLayout) -> Void)? = nil,
         @ViewBuilder leadSprite: () -> LeadSprite) {
        self.onLayout = onLayout
        self.store = store
        self.injected = controller
        self.eggImminent = eggImminent
        self.spriteStore = spriteStore
        self.trainerName = trainerName
        self.leadSprite = leadSprite()
        _owned = State(initialValue: PartyStripController(store: store))
    }

    private var controller: PartyStripController { injected ?? owned }

    var body: some View {
        let lead = HomePartyMenu.lead(store: store)
        let rows = HomePartyMenu.rows(store: store)
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 8) {
                leadCard(lead)
                    .modifier(FrameReport(enabled: onLayout != nil, space: Self.space) { .init(lead: $0) })
                VStack(spacing: Self.rowGap) {
                    ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                        memberRow(row)
                            .modifier(FrameReport(enabled: onLayout != nil, space: Self.space) { .init(rows: [index: $0]) })
                    }
                }
                .frame(maxWidth: .infinity)
            }
            if let id = controller.selectedSlotID, let slot = store.state.party.first(where: { $0.id == id }),
               !PartyStrip.actions(for: id, in: store.state).isEmpty {
                actionRow(slot)
            }
        }
        .modifier(LayoutReport(onLayout: onLayout, space: Self.space))
        .heldItemWindow(controller.itemWindowSlotID) { [controller] in controller.closeItemWindow() }
        // Types for the lead card and the stripes; cached after the first fetch.
        // Keyed by the set of species, not the party order: reordering ([Make lead]) must not cancel a
        // fetch in flight, which would leave that species' types neutral until the Home reopens.
        .task(id: detailRequests([lead] + rows).map { "\($0.0)-\($0.1?.rawValue ?? "")" }) {
            for (id, form) in detailRequests([lead] + rows) {
                if Task.isCancelled { return }
                await store.loadPokemonDetails(speciesID: id, form: form)
            }
        }
        // The mega rows' own types and names (#86); each appearance is fetched once.
        .task(id: megaEntries([lead] + rows).map(\.pokemonID)) {
            let entries = megaEntries([lead] + rows)
            for entry in entries {
                if Task.isCancelled { return }
                await store.loadMegaDetails(entry)
            }
            await store.loadFormNames(entries.map(MegaEvolutions.nameResource))
        }
        .task(id: gmaxEntries([lead] + rows).map(\.pokemonID)) {
            let entries = gmaxEntries([lead] + rows)
            for entry in entries {
                if Task.isCancelled { return }
                await store.loadGigantamaxDetails(entry)
            }
            await store.loadFormNames(entries.map(Gigantamax.nameResource))
        }
        .task { await store.backfillMissingDexNames() }   // party mons' names must not wait for the collection tab (#9)
    }

    private func megaEntries(_ rows: [HomePartyRow]) -> [MegaEntry] {
        var seen = Set<Int>()
        return rows.compactMap { row in
            row.speciesID.flatMap { id in row.mega.flatMap { MegaEvolutions.entry(speciesID: id, value: $0) } }
        }.filter { seen.insert($0.pokemonID).inserted }
    }

    private func gmaxEntries(_ rows: [HomePartyRow]) -> [GigantamaxEntry] {
        var seen = Set<Int>()
        return rows.compactMap { row in
            row.speciesID.flatMap { id in row.gmax.flatMap { Gigantamax.entry(speciesID: id, value: $0) } }
        }.filter { seen.insert($0.pokemonID).inserted }
    }

    /// One details request per (species, appearance), so an Alolan and a plain Vulpix each get their own types.
    private func detailRequests(_ rows: [HomePartyRow]) -> [(Int, PokemonForm?)] {
        var seen = Set<String>()
        return rows.compactMap { row in row.speciesID.map { ($0, row.form) } }
            .filter { seen.insert("\($0.0)-\($0.1?.rawValue ?? "")").inserted }
            .sorted { ($0.0, $0.1?.rawValue ?? "") < ($1.0, $1.1?.rawValue ?? "") }
    }

    // MARK: lead card

    private func leadCard(_ lead: HomePartyRow) -> some View {
        let l = store.l
        return VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                // The lead is not a row, so a mega-capable lead opens its action row from its name (the only actions it has).
                let leadHasActions = lead.slotID.map { !PartyStrip.actions(for: $0, in: store.state).isEmpty } ?? false
                Button { controller.select(lead.slotID) } label: {
                    HStack(spacing: 4) {
                        Text(lead.name).font(.callout.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
                        if lead.isShiny { Text("✨").font(.system(size: 11)) }
                        if leadHasActions { Image(systemName: "chevron.down.circle").font(.caption2).foregroundStyle(.secondary) }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!leadHasActions)
                if let level = lead.level { Text("Lv.\(level)").font(.caption.weight(.medium)).foregroundStyle(.secondary) }
                leadSprite
                    .overlay(alignment: .bottomTrailing) { badge(lead) }
                    .frame(maxWidth: .infinity)
            }
            .fixedSize(horizontal: false, vertical: true)   // never squeezed to make room for a roomier block below
            if lead.kind == .mon {
                // The info block sits on the card's bottom edge; what is left over goes between it and the sprite.
                Spacer(minLength: 4)
                // The roomiest block that fits the card: a form note or a growth badge leaves less height.
                let info = HomeLeadCardInfo.Content(store: store, lead: lead, trainerName: trainerName)
                ViewThatFits(in: .vertical) {
                    HomeLeadCardInfo(content: info, spacing: 6, font: .subheadline, badgeSize: 9, splitTrainer: true)
                    HomeLeadCardInfo(content: info, spacing: 5, font: .caption2, badgeSize: 8, splitTrainer: true)
                    HomeLeadCardInfo(content: info, spacing: 4, font: .caption2, badgeSize: 8, splitTrainer: true)
                    HomeLeadCardInfo(content: info, spacing: 2, font: .caption2, badgeSize: 8, splitTrainer: true)
                    HomeLeadCardInfo(content: info, spacing: 5, font: .subheadline, badgeSize: 9, splitTrainer: false)
                    HomeLeadCardInfo(content: info, spacing: 4, font: .caption2, badgeSize: 8, splitTrainer: false)
                }
                .layoutPriority(1)
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    // Egg incubation: progress to hatching; the label and colour switch when it is imminent.
                    singleLine(Text(eggImminent ? l.eggImminent : l.eggIncubating).font(.caption2)
                        .foregroundStyle(eggImminent ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary)))
                    LabeledProgressBar(value: lead.progress,
                                       label: CompanionHeader.progressDetail(used: store.state.eggUsage, total: store.eggHatchThreshold))
                    if store.isHatchRetryDelayed {
                        singleLine(Text(l.eggHatchDelayed).font(.caption2).foregroundStyle(.orange))
                    } else {
                        singleLine(Text(l.eggToHatch(TokenFormatter.compact(store.eggTokensToHatch))).font(.caption2).foregroundStyle(.tertiary))
                    }
                    if !store.eggStarted {
                        singleLine(Text(l.eggFirstRunHint(TokenFormatter.compact(store.eggHatchThreshold))).font(.caption2)
                            .foregroundStyle(.tertiary))
                    }
                }
                .padding(.top, 4)
            }
        }
        .padding(.leading, 10).padding(.trailing, 6).padding(.vertical, 8)
        .frame(width: Self.leadWidth, height: Self.leadHeight, alignment: .topLeading)
        .background(Color.secondary.opacity(0.06))
        .overlay(alignment: .leading) { Rectangle().fill(lead.stripeType?.color ?? Color.secondary.opacity(0.35)).frame(width: 4) }
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    private func singleLine(_ text: Text) -> some View {
        text.lineLimit(1).minimumScaleFactor(0.6).truncationMode(.tail)
    }

    // MARK: member rows

    static var rowHeight: CGFloat { 44 }
    /// Side sprites fit whole into this square, at most 1px = 1pt (D49).
    static var rowSpriteBox: CGFloat { 40 }
    static var eggRowSpriteSize: CGFloat { 34 }
    private var rowHeight: CGFloat { Self.rowHeight }

    @ViewBuilder
    private func memberRow(_ row: HomePartyRow) -> some View {
        let shape = RoundedRectangle(cornerRadius: 8)
        if row.kind == .empty {
            shape.strokeBorder(Color.secondary.opacity(0.3), style: StrokeStyle(lineWidth: 1, dash: [3]))
                .frame(height: rowHeight)
                .accessibilityLabel(store.l.partyEmptySlot)
        } else {
            let selected = row.slotID == controller.selectedSlotID
            Button { controller.select(row.slotID) } label: {
                HStack(spacing: 6) {
                    SpriteView(speciesID: row.speciesID, size: row.kind == .egg ? Self.eggRowSpriteSize : Self.rowSpriteBox,
                               shiny: row.isShiny, spriteStore: spriteStore, form: row.mega.map(PokemonForm.megaLook) ?? row.gmax.map(PokemonForm.gmaxLook) ?? row.form,
                               fit: .content(maxScale: 1, bottom: false))
                        .frame(width: Self.rowSpriteBox, height: Self.rowSpriteBox)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 4) {
                            Text(row.name).font(.caption.weight(.semibold)).lineLimit(1).truncationMode(.tail)
                            if row.isShiny { Text("✨").font(.system(size: 9)) }
                            if let mark = row.pokerusMark {
                                PokerusMarkView(mark: mark, help: PokerusText.help(slotID: row.slotID, in: store.state, l: store.l), size: 7, horizontalPadding: 4)
                            }
                            Spacer(minLength: 2)
                            if let level = row.level { Text("Lv.\(level)").font(.caption2).foregroundStyle(.secondary).fixedSize() }
                        }
                        Capsule().fill(Color.secondary.opacity(0.2)).frame(height: 4)
                            .overlay(alignment: .leading) {
                                GeometryReader { geo in Capsule().fill(Color.orange).frame(width: geo.size.width * row.progress) }
                            }
                    }
                }
                .padding(.horizontal, 6)
                .frame(height: rowHeight)
                .background(Color.secondary.opacity(selected ? 0.16 : 0.06))
                .clipShape(shape)
                .overlay { if selected { shape.strokeBorder(Color.accentColor, lineWidth: 1.5) } }
            }
            .buttonStyle(.plain)
            .help(row.name)
            .accessibilityLabel(row.name)
            // Beside the row button, not inside it, so it is clickable: the sprite's bottom right corner.
            .overlay(alignment: .bottomLeading) { badge(row).offset(x: 6 + Self.rowSpriteBox - 13, y: -1) }
        }
    }

    @ViewBuilder
    private func badge(_ row: HomePartyRow) -> some View {
        if let entry = row.heldItem, let id = row.slotID {
            HeldItemBadge(entry: entry, name: store.shopEntryName(entry)) { controller.openItemWindow(id) }
        }
    }

    // MARK: action row

    @ViewBuilder
    private func actionRow(_ slot: PartySlot) -> some View {
        let l = store.l
        let slotName = slot.mon == nil ? l.partyEgg : PartyStrip.displayName(for: slot, language: store.language)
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
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    ForEach(actions, id: \.kind) { action in
                        Button { controller.perform(action.kind) } label: {
                            if action.kind == .heldItem { Image(systemName: "bag") } else { Text(title(action.kind, l)) }
                        }
                        .buttonStyle(.bordered).controlSize(.small).fixedSize()
                        .disabled(action.disabledReason != nil)
                        .help(action.disabledReason?.text(in: l) ?? title(action.kind, l))
                        .accessibilityLabel(title(action.kind, l))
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
        case .heldItem: l.partyItem
        }
    }
}
