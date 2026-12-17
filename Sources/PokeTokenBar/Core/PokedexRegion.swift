import Foundation

/// A Pokémon generation, identified by its home region. Named "region" (not "generation") on purpose:
/// the companion code already uses `generation`/`activeGeneration` for egg-hatch attempt tokens.
///
/// Membership is derived purely from the National Dex number — Gen 1 = 1–151, Gen 2 = 152–251,
/// Gen 3 = 252–386, Gen 4 = 387–493, Gen 5 = 494–649, Gen 6 = 650–721, Gen 7 = 722–809,
/// Gen 8 = 810–905, Gen 9 = 906–1025 — so no PokéAPI call is needed to place a species.
enum PokedexRegion: String, CaseIterable, Codable, Sendable, Identifiable {
    case kanto, johto, hoenn, sinnoh, unova, kalos, alola, galar, paldea

    var id: String { rawValue }

    /// First National Dex number of the generation; a region ends where the next one starts.
    private var firstNumber: Int {
        switch self {
        case .kanto: return 1
        case .johto: return 152
        case .hoenn: return 252
        case .sinnoh: return 387
        case .unova: return 494
        case .kalos: return 650
        case .alola: return 722
        case .galar: return 810
        case .paldea: return 906
        }
    }

    /// National Dex numbers that belong to this region. The last region ends at `nationalRange`.
    var dexRange: ClosedRange<Int> {
        let all = Self.allCases
        let next = all.firstIndex(of: self)! + 1
        let end = next < all.count ? all[next].firstNumber - 1 : Self.nationalRange.upperBound
        return firstNumber...end
    }

    /// Number of species in the generation (what a complete regional dex requires).
    var total: Int { dexRange.count }

    /// The region a National Dex number belongs to, or `nil` outside the National Dex.
    static func region(forDexNumber dexNumber: Int) -> PokedexRegion? {
        allCases.first { $0.dexRange.contains(dexNumber) }
    }

    /// The full National Dex (Gen 1–9) — the one range value the sprites, hatch pool and type table derive from.
    static let nationalRange = 1...1025
    static var nationalTotal: Int { nationalRange.count }
}

/// One cell of the Pokédex grid: a species the player owns, or a number not owned yet.
enum DexCell: Equatable, Sendable {
    case owned(id: Int, collectionID: String, isShiny: Bool)
    case missing(number: Int)

    var number: Int {
        switch self {
        case .owned(let id, _, _): return id
        case .missing(let number): return number
        }
    }

    /// What a detail page opens by; nil for a missing cell, which cannot be opened.
    var collectionID: String? {
        if case .owned(_, let collectionID, _) = self { return collectionID }
        return nil
    }

    var isOwned: Bool { collectionID != nil }
}

/// The Pokédex grid's ownership filter: every number, only owned species, or only numbers not owned yet.
enum DexOwnership: CaseIterable, Sendable {
    case all, owned, missing
}

enum DexCells {
    /// The page that shows `collectionID` — where Back from a detail page lands. 0 when it is nil or
    /// not in `cells`, the same page a fresh grid opens on.
    static func page(containing collectionID: String?, in cells: [DexCell], pageSize: Int) -> Int {
        guard let collectionID, let index = cells.firstIndex(where: { $0.collectionID == collectionID }) else { return 0 }
        return index / pageSize
    }
}

/// Owned/total progress for one region, including the harder shiny tier.
struct DexCompletion: Sendable, Equatable, Identifiable {
    let region: PokedexRegion
    let owned: Int
    let shinyOwned: Int

    var total: Int { region.total }
    var isComplete: Bool { owned >= total }
    var isShinyComplete: Bool { shinyOwned >= total }
    var id: String { region.rawValue }
}

/// A cosmetic completion achievement. Cases carry a stable `notificationKey` because the
/// "already notified" set is persisted — the keys must never drift across releases.
enum DexBadge: Equatable, Hashable, Sendable {
    case region(PokedexRegion)
    case regionShiny(PokedexRegion)
    case unown
    case national
    case nationalShiny

    var notificationKey: String {
        switch self {
        case .region(let r): return "region.\(r.rawValue)"
        case .regionShiny(let r): return "regionShiny.\(r.rawValue)"
        case .unown: return "unown"
        // "national" / "nationalShiny" in existing saves record finishing Gen 1–5 (#1…649); the all-species badges
        // get their own keys so that record is neither lost nor promoted.
        case .national: return "nationalAll"
        case .nationalShiny: return "nationalShinyAll"
        }
    }
}

/// Pure computation of dex completion from the set of owned species. Kept store-independent so the
/// generation math is unit-testable without spinning up the whole companion store.
enum DexProgress {
    /// Number of Unown letter forms required for the Unown badge (all 28).
    static var unownTotal: Int { PokemonForm.forms(speciesID: PokemonForm.unownSpeciesID).count }

    /// Per-region owned/total (and shiny-owned) counts. Duplicate ids contribute once per form;
    /// a species counts as shiny-owned if any owned individual of it is shiny.
    static func regionCompletions(owned: [(id: Int, isShiny: Bool)]) -> [DexCompletion] {
        var shinyByID: [Int: Bool] = [:]
        for species in owned {
            shinyByID[species.id, default: false] = shinyByID[species.id, default: false] || species.isShiny
        }
        return PokedexRegion.allCases.map { region in
            let range = region.dexRange
            let ids = shinyByID.keys.filter { range.contains($0) }
            let shiny = ids.filter { shinyByID[$0] == true }.count
            return DexCompletion(region: region, owned: ids.count, shinyOwned: shiny)
        }
    }

    /// National (Gen 1–9) owned/total, reusing `DexCompletion` with a nil-less synthetic region slot
    /// is avoided — national progress is returned as a plain tuple the header formats directly.
    static func nationalProgress(owned: [(id: Int, isShiny: Bool)]) -> (owned: Int, shinyOwned: Int, total: Int) {
        var shinyByID: [Int: Bool] = [:]
        for species in owned where PokedexRegion.nationalRange.contains(species.id) {
            shinyByID[species.id, default: false] = shinyByID[species.id, default: false] || species.isShiny
        }
        let shiny = shinyByID.values.filter { $0 }.count
        return (owned: shinyByID.count, shinyOwned: shiny, total: PokedexRegion.nationalTotal)
    }

    /// Every badge the player has currently earned, in a stable order (regions, then Unown, then national).
    static func earnedBadges(owned: [(id: Int, isShiny: Bool)], unownFormsCollected: Int) -> [DexBadge] {
        var badges: [DexBadge] = []
        for completion in regionCompletions(owned: owned) {
            if completion.isComplete { badges.append(.region(completion.region)) }
            if completion.isShinyComplete { badges.append(.regionShiny(completion.region)) }
        }
        if unownFormsCollected >= unownTotal { badges.append(.unown) }
        let national = nationalProgress(owned: owned)
        if national.owned >= national.total { badges.append(.national) }
        if national.shinyOwned >= national.total { badges.append(.nationalShiny) }
        return badges
    }

    /// Badges that are earned but not yet announced — the ones a completion notification should fire for.
    /// Order is preserved so the notifications arrive in the stable badge order.
    static func newlyEarnedBadges(earned: [DexBadge], alreadyNotified: Set<String>) -> [DexBadge] {
        earned.filter { !alreadyNotified.contains($0.notificationKey) }
    }
}
