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
    case useItems, heldLevelUp, other

    var items: [EvolutionItem] {
        EvolutionItem.allCases.filter {
            let group: EvolutionItemGroup = $0 == .peatBlock ? .other
                : $0.role == .use ? .useItems : $0.role == .heldLevelUp ? .heldLevelUp : .other
            return group == self
        }
    }

    func title(_ language: AppLanguage) -> String {
        let l = L(language)
        switch self {
        case .useItems: return l.evolutionGroupUse
        case .heldLevelUp: return l.evolutionGroupHeld
        case .other: return l.evolutionGroupOther
        }
    }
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

extension CompanionStore {
    func shopEntries(for tab: ShopTab) -> [ShopEntry] {
        shopEntries.filter {
            if case .evolutionItem = $0 { return tab == .evolutionItems }
            return tab == .basic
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
