import Foundation

// Item search in the shop and bag (#122, D59): which names match is decided here; the views only draw.

enum ShopSearch {
    /// The query trimmed; nil when it is empty or only whitespace (= no search).
    static func normalized(_ query: String) -> String? {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return q.isEmpty ? nil : q
    }

    static func matches(name: String, query: String) -> Bool {
        guard let q = normalized(query) else { return false }
        return name.localizedCaseInsensitiveContains(q)
    }
}

/// What the shop / bag view keeps: the browsed tab and the query. Clearing the query shows the same tab again.
struct ShopSearchState: Equatable {
    var tab: ShopTab
    var query: String
    init(tab: ShopTab = .basic, query: String = "") {
        self.tab = tab
        self.query = query
    }

    var isSearching: Bool { ShopSearch.normalized(query) != nil }
}

extension CompanionStore {
    /// The name a row shows for `entry` in the current language.
    func shopEntryName(_ entry: ShopEntry) -> String {
        switch entry {
        case .item(let kind): return l.itemName(kind)
        case .evolutionItem(let item): return item.displayName(language)
        case .egg(let tier): return l.eggName(tier)
        case .extraBox: return l.extraBoxName
        case .megaStone(let stone): return stone.displayName(language)
        case .maxSoup: return Gigantamax.soupName(language)
        }
    }

    /// The evolution tab's entries in screen order: mega stones, then each group (Max Soup closes `.other`).
    func shopEvolutionTabEntries() -> [ShopEntry] {
        shopMegaStones.map { .megaStone($0) } + shopEvolutionSections().flatMap { section in
            section.items.map { ShopEntry.evolutionItem($0) } + (section.group == .other ? [ShopEntry.maxSoup] : [])
        }
    }

    /// The bag's evolution tab in screen order: mega stones, owned groups, then Max Soup.
    func bagEvolutionTabEntries() -> [ShopEntry] {
        bagMegaStones.map { .megaStone($0) } + bagEvolutionSections().flatMap { $0.items.map { ShopEntry.evolutionItem($0) } }
            + (maxSoupCount > 0 ? [ShopEntry.maxSoup] : [])
    }

    /// Everything on sale whose name matches, in the order the tabs draw it (basic tab, then evolution tab).
    func shopSearchResults(_ query: String) -> [ShopEntry] {
        (shopEntries(for: .basic) + shopEvolutionTabEntries()).filter { ShopSearch.matches(name: shopEntryName($0), query: query) }
    }

    /// Only what the bag holds, in the order the bag draws it (owned items, then the evolution tab).
    func bagSearchResults(_ query: String) -> [ShopEntry] {
        (ownedItems.map { ShopEntry.item($0.kind) } + bagEvolutionTabEntries()).filter { ShopSearch.matches(name: shopEntryName($0), query: query) }
    }
}
