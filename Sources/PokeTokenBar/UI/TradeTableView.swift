import SwiftUI

/// One individual as a table card shows it. `species` nil = an egg.
private struct TradeCardData {
    var species: Int?
    var form: PokemonForm?
    var shiny = false
    var name: String
    var level: Int?
    var item: ShopEntry?
}

/// The held item with its icon, or "no held item".
@MainActor
struct HeldItemLabel: View {
    let item: ShopEntry?
    let language: AppLanguage
    let l: L

    var body: some View {
        HStack(spacing: 2) {
            if let item {
                ItemIconView(held: item, size: 16).id(item)
                Text(name(item)).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            } else {
                Text(l.tradeNoHeldItem).font(.caption2).foregroundStyle(.tertiary).lineLimit(1)
            }
        }
        .frame(height: 16)
    }

    private func name(_ entry: ShopEntry) -> String {
        switch entry {
        case .evolutionItem(let item): item.displayName(language)
        case .megaStone(let stone): stone.displayName(language)
        default: ""
        }
    }
}

/// The table (T1): two cards, the box grid to pick from, and the bottom bar.
@MainActor
struct TradeTableView: View {
    let store: CompanionStore
    let model: TradeScreenModel
    let spriteStore: SpriteStore
    let onBack: () -> Void

    private static let sprite: CGFloat = 76
    private static let gridHeight: CGFloat = 188   // three rows of the box; the rest scrolls

    var body: some View {
        let l = store.l
        let peerName = model.partnerName
        VStack(alignment: .leading, spacing: 8) {
            TradeTitleRow(title: l.tradeWith(peerName), onBack: model.phase == .table ? onBack : nil, backLabel: l.back)
            HStack(spacing: 6) {
                card(l.tradeMe, mine, confirmed: model.iConfirmed, placeholder: l.tradePickFromBox, l)
                Image(systemName: "arrow.left.arrow.right").font(.system(size: 14, weight: .semibold)).foregroundStyle(.secondary).frame(width: 20)
                card(peerName, theirs, confirmed: model.theyConfirmed, placeholder: l.tradeNotPicked, l)
            }
            boxHeader(l)
            grid(l)
            Divider()
            bottomBar(l)
        }
    }

    // MARK: cards

    private var mine: TradeCardData? {
        guard let id = model.myOffer else { return nil }
        if let mon = store.state.individual(id: id) {
            return TradeCardData(species: mon.currentID, form: mon.specialLook ?? mon.form, shiny: mon.displaysShiny,
                                 name: PartyStrip.displayName(for: PartySlot(id: id, mon: mon), language: store.language),
                                 level: store.level(of: mon), item: mon.heldEntry)
        }
        return TradeCardData(species: nil, name: store.l.partyEgg)   // an egg offer
    }

    private var theirs: TradeCardData? {
        guard let offer = model.theirOffer else { return nil }
        guard let mon = model.theirMon, !offer.isEgg else { return TradeCardData(species: nil, name: model.theirName) }
        return TradeCardData(species: mon.currentID, form: mon.specialLook ?? mon.form, shiny: mon.displaysShiny,
                             name: model.theirName, level: store.level(of: mon), item: mon.heldEntry)
    }

    private func card(_ title: String, _ data: TradeCardData?, confirmed: Bool, placeholder: String, _ l: L) -> some View {
        VStack(spacing: 4) {
            Text(title).font(.caption2.weight(.semibold)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            if let data {
                SpriteView(speciesID: data.species, size: Self.sprite, shiny: data.shiny, spriteStore: spriteStore, form: data.form,
                           fit: .content(maxScale: 2, bottom: true))
                    .frame(width: Self.sprite, height: Self.sprite)
                HStack(spacing: 4) {
                    Text(data.name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    if let level = data.level { Text("Lv.\(level)").font(.caption).monospacedDigit().foregroundStyle(.secondary) }
                }
                if data.species == nil { Color.clear.frame(height: 16) } else { HeldItemLabel(item: data.item, language: store.language, l: l) }
            } else {
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(Color.secondary.opacity(0.3), style: StrokeStyle(lineWidth: 1, dash: [3]))
                    .frame(width: Self.sprite, height: Self.sprite)
                Text(placeholder).font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                Color.clear.frame(height: 16)
            }
            if data != nil && confirmed {
                Badge(tint: .accent, style: .tinted, size: 10) { Label(l.tradeConfirmedMark, systemImage: "checkmark").labelStyle(.titleAndIcon) }
            } else {
                Badge(l.tradeChoosing, tint: .secondary, style: .tinted, size: 10)
            }
        }
        .padding(8).frame(maxWidth: .infinity)
        .background(Color.secondary.opacity(0.06)).clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay { if data != nil && confirmed { RoundedRectangle(cornerRadius: 8).strokeBorder(Color.accentColor.opacity(0.6), lineWidth: 1) } }
    }

    // MARK: box

    private func boxHeader(_ l: L) -> some View {
        let head = BoxGrid.header(forBoxAt: model.boxes.boxIndex, in: store.state)
        return HStack(spacing: 6) {
            Text(l.tradePickCaption + " ·").font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
            Text(l.boxName(head.number)).font(.system(size: 13, weight: .semibold)).lineLimit(1)
            Text("\(head.filled) / \(head.capacity)").font(.system(size: 12)).monospacedDigit().foregroundStyle(.secondary)
            Spacer(minLength: 4)
            if store.state.boxes.count > 1 {
                DexPageButton(forward: false, label: l.dexPagePrev) { model.boxes.goPrevious() }.disabled(!model.boxes.canGoPrevious)
                DexPageButton(forward: true, label: l.dexPageNext) { model.boxes.goNext() }.disabled(!model.boxes.canGoNext)
            }
        }
        .frame(height: 28)
        .frame(maxWidth: PopoverMetrics.scrollContentWidth)
    }

    private func grid(_ l: L) -> some View {
        let cells = BoxGrid.cells(forBoxAt: model.boxes.boxIndex, in: store.state)
        return ScrollView {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(0..<(Box.capacity / 5), id: \.self) { row in
                    HStack(spacing: 4) {
                        ForEach(0..<5, id: \.self) { column in
                            let cell = cells[row * 5 + column]
                            StripCellView(cell: cell, selected: cell.slotID != nil && cell.slotID == model.myOffer, label: "",
                                          emptyLabel: l.partyEmptySlot,
                                          pokerusHelp: PokerusText.help(slotID: cell.slotID, in: store.state, l: l),
                                          spriteStore: spriteStore,
                                          itemName: cell.heldItem.map(store.shopEntryName)) {
                                if let id = cell.slotID { model.toggleOffer(id) }
                            }
                        }
                    }
                }
            }
            .reservesScrollerLane()
        }
        .frame(height: Self.gridHeight)
        .opacity(model.iConfirmed ? 0.55 : 1)
        .allowsHitTesting(model.phase == .table && !model.iConfirmed)
    }

    // MARK: bottom bar

    private func bottomBar(_ l: L) -> some View {
        HStack(spacing: 8) {
            Button(l.cancel) { model.cancelTrade() }.buttonStyle(.bordered).controlSize(.large).disabled(model.phase != .table || model.iConfirmed)
            Spacer(minLength: 4)
            if model.phase == .trading {
                ProgressView().controlSize(.small)
                Text(l.tradeTrading).font(.system(size: 13, weight: .semibold))
            } else if model.iConfirmed {
                Text(l.tradeWaitingTheirConfirm).font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                Button(l.tradeUnconfirm) { model.unconfirm() }.buttonStyle(.bordered).controlSize(.large)
            } else {
                if model.myOffer == nil { Text(l.tradePickPrompt).font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8) }
                Button(l.tradeConfirm) { model.confirm() }.buttonStyle(.borderedProminent).controlSize(.large).disabled(!model.canConfirm)
            }
        }
        .frame(height: 32)
    }
}
