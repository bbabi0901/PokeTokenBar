import Foundation

// Shop and bag tabs [Basic | Evolution Items] and the grouping of the 26 evolution items (#76, D44).

enum ShopTab: CaseIterable {
    case basic, evolutionItems

    func title(_ language: AppLanguage) -> String {
        let l = L(language)
        return self == .basic ? l.shopTabBasic : l.shopTabEvolutionItems
    }

    static func bagEvolutionEmptyText(_ language: AppLanguage) -> String { L(language).bagEvolutionEmpty }
}

enum EvolutionItemGroup: CaseIterable {
    case stones, useItems, heldLevelUp, trade, other

    var items: [EvolutionItem] {
        EvolutionItem.allCases.filter {
            let group: EvolutionItemGroup = $0 == .peatBlock ? .other
                : $0.role == .use ? ($0.isStone ? .stones : .useItems) : $0.role == .heldLevelUp ? .heldLevelUp : $0.role == .heldTrade ? .trade : .other
            return group == self
        }
    }

    func title(_ language: AppLanguage) -> String {
        let l = L(language)
        switch self {
        case .stones: return l.evolutionGroupStones
        case .useItems: return l.evolutionGroupUse
        case .heldLevelUp: return l.evolutionGroupHeld
        case .trade: return l.evolutionGroupTrade
        case .other: return l.evolutionGroupOther
        }
    }
}

private extension EvolutionItem {
    var isStone: Bool { [.fireStone, .waterStone, .thunderStone, .leafStone, .moonStone, .sunStone, .shinyStone, .duskStone, .dawnStone, .iceStone].contains(self) }
}

struct EvolutionItemSection: Equatable {
    let group: EvolutionItemGroup
    let items: [EvolutionItem]
}

/// At most one compact row is open; tapping the open row closes it again.
struct ExpandedItemRow: Equatable {
    var expanded: EvolutionItem?
    mutating func tap(_ item: EvolutionItem) { expanded = expanded == item ? nil : item }
}

/// The bag's evolution list: one open row at a time plus which open row is picking a target.
struct BagRowState: Equatable {
    private(set) var expanded: EvolutionItem?
    private(set) var choosing: EvolutionItem?

    init(expanded: EvolutionItem? = nil, choosing: EvolutionItem? = nil) {
        self.choosing = choosing
        self.expanded = choosing ?? expanded
    }

    mutating func tap(_ item: EvolutionItem) {
        expanded = expanded == item ? nil : item
        choosing = nil
    }

    mutating func startChoosing(_ item: EvolutionItem) { expanded = item; choosing = item }
    mutating func cancelChoosing() { choosing = nil }
    func isExpanded(_ item: EvolutionItem) -> Bool { expanded == item }
    func isChoosing(_ item: EvolutionItem) -> Bool { choosing == item }
}

extension CompanionStore {
    func shopEntries(for tab: ShopTab) -> [ShopEntry] {
        shopEntries.filter {
            switch $0 {
            case .evolutionItem, .megaStone, .maxSoup: return tab == .evolutionItems
            default: return tab == .basic
            }
        }
    }

    func shopEvolutionSections() -> [EvolutionItemSection] {
        EvolutionItemGroup.allCases.map { EvolutionItemSection(group: $0, items: $0.items) }
    }

    func bagEvolutionSections() -> [EvolutionItemSection] {
        let owned = Set(bagEvolutionItems)
        return EvolutionItemGroup.allCases.compactMap { group in
            let items = group.items.filter(owned.contains)
            return items.isEmpty ? nil : EvolutionItemSection(group: group, items: items)
        }
    }
}
