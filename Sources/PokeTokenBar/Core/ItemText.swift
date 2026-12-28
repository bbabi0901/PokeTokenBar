import Foundation

/// The text of one `item/{name}` flavor row. `gameOrder` is the version group's id: higher is newer.
struct ItemText: Codable, Sendable, Equatable {
    let language: String
    let text: String
    let game: String
    let gameOrder: Int
}

/// Separate from `PokeProviding` (same pattern as `PokedexEntryProviding`) so existing test doubles stay small.
protocol ItemTextProviding: Sendable {
    func itemTexts(itemName: String) async throws -> [ItemText]
}

/// The part of an `item/{name}` response the app reads.
struct ItemDTO: Decodable, Sendable {
    struct Entry: Decodable, Sendable {
        struct Language: Decodable, Sendable { let name: String }
        struct VersionGroup: Decodable, Sendable { let name: String; let url: String }
        let text: String
        let language: Language
        let version_group: VersionGroup
    }
    let flavor_text_entries: [Entry]
}

enum ItemTextRules {
    /// The newer games rewrote these three for their held level-up use; the app keeps Legends: Arceus.
    private static let arceusItems: Set<String> = ["metal-coat", "razor-claw", "razor-fang"]

    static func rows(from dto: ItemDTO) -> [ItemText] {
        dto.flavor_text_entries.compactMap { entry in
            URL(string: entry.version_group.url).flatMap { Int($0.lastPathComponent) }.map {
                ItemText(language: entry.language.name, text: entry.text, game: entry.version_group.name, gameOrder: $0)
            }
        }
    }

    static func rows(fromItemJSON data: Data) throws -> [ItemText] {
        rows(from: try JSONDecoder().decode(ItemDTO.self, from: data))
    }

    /// The cleaned official text, or nil (the app then shows its own). Portuguese and Russian have none.
    static func pick(_ rows: [ItemText], itemName: String, language: AppLanguage) -> String? {
        guard language != .pt, language != .ru else { return nil }
        let mine = rows.filter { $0.language == language.rawValue }
        let arceus = arceusItems.contains(itemName) ? mine.first { $0.game == "legends-arceus" } : nil
        guard let row = arceus ?? mine.max(by: { $0.gameOrder < $1.gameOrder }) else { return nil }
        var text = PokedexEntryText.clean(row.text)
        if language == .ja { text = text.replacingOccurrences(of: " ", with: "") }   // clean leaves only single spaces
        return text.isEmpty ? nil : text
    }
}

extension ItemKind {
    /// PokéAPI item name.
    var apiName: String {
        switch self {
        case .shinyCharm: "shiny-charm"
        case .expShare: "exp-share"
        }
    }
}
