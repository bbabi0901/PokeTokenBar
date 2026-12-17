import Foundation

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
