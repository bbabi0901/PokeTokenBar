import SwiftUI

/// [Basic | Evolution Items] segmented control under the balance card (shop and bag share it, #76).
@MainActor
struct ShopTabPicker: View {
    let language: AppLanguage
    @Binding var tab: ShopTab

    var body: some View {
        Picker("", selection: $tab) {
            ForEach(ShopTab.allCases, id: \.self) { Text($0.title(language)).tag($0) }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
    }
}

/// Search field above the tab row (shop and bag); looks like the Pokédex filter field.
@MainActor
struct ShopSearchField: View {
    let l: L
    @Binding var query: String

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary).font(.system(size: 13))
            TextField(l.shopSearchPlaceholder, text: $query).textFieldStyle(.plain).font(.system(size: 13))
            if !query.isEmpty {
                Button { query = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary).font(.system(size: 13))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(l.clearFilters)
            }
        }
        .padding(.horizontal, 6).padding(.vertical, 4)
        .background(Color(nsColor: .controlBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.secondary.opacity(0.2), lineWidth: 0.5))
    }
}

@MainActor
struct ShopSearchNoResult: View {
    let l: L
    var body: some View {
        Text(l.shopSearchNoResult).font(.callout).foregroundStyle(.secondary)
            .frame(maxWidth: .infinity).padding(.vertical, 28)
    }
}

@MainActor
private struct GroupHeader: View {
    let title: String
    var body: some View {
        Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 4)
    }
}

/// Shop [Evolution Items]: grouped compact rows; tapping a row opens its description, one at a time.
@MainActor
struct ShopEvolutionList: View {
    let store: CompanionStore
    @State private var rows: ExpandedItemRow

    init(store: CompanionStore, initialExpanded: EvolutionItem? = nil) {
        self.store = store
        _rows = State(initialValue: ExpandedItemRow(expanded: initialExpanded))
    }

    var body: some View {
        // On top: the stones the player can buy now are new, and the 26 items below fill the 520 pt viewport on their own.
        let stones = store.shopMegaStones
        if !stones.isEmpty {
            GroupHeader(title: MegaEvolutions.groupTitle(store.language))
            ForEach(stones, id: \.self) { MegaStoneShopRow(store: store, stone: $0) }
        }
        ForEach(store.shopEvolutionSections(), id: \.group) { section in
            GroupHeader(title: section.group.title(store.language))
            ForEach(section.items, id: \.self) { item in
                ShopEvolutionRow(store: store, item: item, isExpanded: rows.expanded == item) { rows.tap(item) }
            }
            if section.group == .other { MaxSoupShopRow(store: store) }
        }
    }
}

/// A mega stone for sale: bought once, then it moves to the bag.
@MainActor
struct MegaStoneShopRow: View {
    let store: CompanionStore
    let stone: MegaStone

    var body: some View {
        SimpleShopRow(store: store, spriteName: stone.spriteName, name: stone.displayName(store.language),
                      price: store.price(of: stone), canBuy: store.canBuy(stone)) { _ = store.buy(stone) }
    }
}

/// Max Soup (#88): always for sale; several can be owned.
@MainActor
struct MaxSoupShopRow: View {
    let store: CompanionStore

    var body: some View {
        SimpleShopRow(store: store, spriteName: Gigantamax.soupSpriteName, name: Gigantamax.soupName(store.language),
                      price: store.maxSoupPrice, canBuy: store.canBuyMaxSoup) { _ = store.buyMaxSoup() }
    }
}

@MainActor
private struct SimpleShopRow: View {
    let store: CompanionStore
    let spriteName: String
    let name: String
    let price: Int
    let canBuy: Bool
    let buy: () -> Void
    @State private var confirming = false

    var body: some View {
        let l = store.l
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                ItemIconView(spriteName: spriteName, fallbackEmoji: "💎", size: 22)
                Text(name).font(.callout.weight(.semibold)).lineLimit(1)
                Spacer(minLength: 0)
                if confirming {
                    Button(l.buy) { confirming = false; buy() }
                        .buttonStyle(.borderedProminent).controlSize(.small)
                    Button(l.cancel) { confirming = false }.buttonStyle(.borderless).controlSize(.small)
                } else {
                    Text(TokenFormatter.compact(price))
                        .font(.caption2).foregroundStyle(.tertiary).monospacedDigit()
                    Button(l.buy) { confirming = true }
                        .buttonStyle(.bordered).controlSize(.small).disabled(!canBuy)
                }
            }
            if confirming { Text(l.buyConfirm(name)).font(.caption2).foregroundStyle(.secondary) }
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.secondary.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }
}

@MainActor
struct ShopEvolutionRow: View {
    let store: CompanionStore
    let item: EvolutionItem
    let isExpanded: Bool
    let toggle: () -> Void
    @State private var confirming = false

    var body: some View {
        let l = store.l
        let name = item.displayName(store.language)
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                HStack(spacing: 8) {
                    ItemIconView(item: item, size: 22)
                    Text(name).font(.callout.weight(.semibold)).lineLimit(1)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
                .onTapGesture(perform: toggle)
                if confirming {
                    Button(l.buy) { confirming = false; _ = store.buy(item) }
                        .buttonStyle(.borderedProminent).controlSize(.small)
                    Button(l.cancel) { confirming = false }.buttonStyle(.borderless).controlSize(.small)
                } else {
                    Text(TokenFormatter.compact(store.price(of: item)))
                        .font(.caption2).foregroundStyle(.tertiary).monospacedDigit()
                    Button(l.buy) { confirming = true }
                        .buttonStyle(.bordered).controlSize(.small).disabled(!store.canBuy(item))
                }
            }
            if confirming { Text(l.buyConfirm(name)).font(.caption2).foregroundStyle(.secondary) }
            if isExpanded {
                Text(l.evolutionItemDescription(item)).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.secondary.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }
}

/// Bag [Evolution Items]: owned or held items only, grouped; the empty text when there are none.
@MainActor
struct BagEvolutionList: View {
    let store: CompanionStore
    @State private var rows: BagRowState

    init(store: CompanionStore, initialExpanded: EvolutionItem? = nil, initialChoosing: EvolutionItem? = nil) {
        self.store = store
        _rows = State(initialValue: BagRowState(expanded: initialExpanded, choosing: initialChoosing))
    }

    var body: some View {
        let sections = store.bagEvolutionSections()
        let stones = store.bagMegaStones
        let soup = store.maxSoupCount
        if sections.isEmpty && stones.isEmpty && soup == 0 {
            Text(ShopTab.bagEvolutionEmptyText(store.language))
                .font(.callout).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity).padding(.vertical, 28)
        }
        if !stones.isEmpty {
            GroupHeader(title: MegaEvolutions.groupTitle(store.language))
            ForEach(stones, id: \.self) { BagMegaStoneRow(store: store, stone: $0) }
        }
        ForEach(sections, id: \.group) { section in
            GroupHeader(title: section.group.title(store.language))
            ForEach(section.items, id: \.self) { item in
                EvolutionItemCard(store: store, item: item, rows: $rows)
            }
        }
        if soup > 0 {
            if !sections.contains(where: { $0.group == .other }) { GroupHeader(title: EvolutionItemGroup.other.title(store.language)) }
            BagMaxSoupRow(store: store, count: soup)
        }
    }
}

@MainActor
struct BagMegaStoneRow: View {
    let store: CompanionStore
    let stone: MegaStone

    var body: some View {
        HStack(spacing: 8) {
            ItemIconView(spriteName: stone.spriteName, fallbackEmoji: "💎", size: 22)
            Text(stone.displayName(store.language)).font(.callout.weight(.semibold)).lineLimit(1)
            Spacer(minLength: 0)
            Text(MegaEvolutions.ownedText(store.language)).font(.caption2.weight(.semibold)).foregroundStyle(.green)
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.secondary.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }
}

@MainActor
struct BagMaxSoupRow: View {
    let store: CompanionStore
    let count: Int

    var body: some View {
        HStack(spacing: 8) {
            ItemIconView(spriteName: Gigantamax.soupSpriteName, fallbackEmoji: "🍲", size: 22)
            Text(Gigantamax.soupName(store.language)).font(.callout.weight(.semibold)).lineLimit(1)
            Spacer(minLength: 0)
            Text("×\(count)").font(.caption.weight(.semibold)).foregroundStyle(.secondary).monospacedDigit()
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.secondary.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }
}
