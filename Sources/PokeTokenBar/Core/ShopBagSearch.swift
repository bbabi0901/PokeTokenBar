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

    /// Everything on sale whose name matches: the basic tab, then the evolution tab, original order within.
    func shopSearchResults(_ query: String) -> [ShopEntry] {
        ShopTab.allCases.flatMap { shopEntries(for: $0) }.filter { ShopSearch.matches(name: shopEntryName($0), query: query) }
    }

    /// Only what the bag holds (owned items, owned or held evolution items, mega stones, Max Soup).
    func bagSearchResults(_ query: String) -> [ShopEntry] {
        var all: [ShopEntry] = ownedItems.map { .item($0.kind) }
        all += bagEvolutionItems.map { .evolutionItem($0) }
        all += bagMegaStones.map { .megaStone($0) }
        if maxSoupCount > 0 { all.append(.maxSoup) }
        return all.filter { ShopSearch.matches(name: shopEntryName($0), query: query) }
    }
}
