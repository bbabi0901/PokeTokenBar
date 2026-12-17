import Foundation

/// One PokéAPI `flavor_text_entries` row. The API's order is kept: a later row is a more recent version.
struct FlavorText: Codable, Sendable, Equatable {
    let language: String
    let text: String
}

/// Separate from `PokeProviding` (same pattern as `PokemonDetailProviding`) so existing test doubles stay small.
protocol PokedexEntryProviding: Sendable {
    func pokedexEntries(speciesID: Int) async throws -> [FlavorText]
}

enum PokedexEntryState: Equatable { case loading, text(String), none, failed }

enum PokedexEntryText {
    /// Raw text of the chosen row: the first of the language's API codes that has any row wins (its last row =
    /// most recent version), else English's last row, else nil.
    static func pick(_ entries: [FlavorText], language: AppLanguage) -> String? {
        // PokéAPI sends "ja-Hrkt" / "pt-BR"; apiCodes are lowercase, so compare normalized (as name resolution does).
        for code in (language.apiCodes + ["en"]).map(PokemonNameLocalization.languageCode) {
            if let row = entries.last(where: { PokemonNameLocalization.languageCode($0.language) == code }) { return row.text }
        }
        return nil
    }

    /// One readable line. A soft hyphen is an in-word break hint: removed with no space, and a newline/form feed
    /// right after it joins the word. Any other newline/form feed is a space; whitespace runs collapse; trimmed.
    static func clean(_ raw: String) -> String {
        raw.replacingOccurrences(of: "\u{00AD}[\n\u{0C}]?", with: "", options: .regularExpression)
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
    }

    /// The one mapping from a species response's flavor rows (raw text and raw language kept, API order).
    /// `PokeAPIClient.pokedexEntries` calls this with the DTO rows it already decoded.
    static func rows(from dtos: [FlavorTextDTO]?) -> [FlavorText] {
        (dtos ?? []).map { FlavorText(language: $0.language.name, text: $0.flavor_text) }
    }

    /// Pure map of a `pokemon-species` response body; malformed JSON throws.
    static func rows(fromSpeciesJSON data: Data) throws -> [FlavorText] {
        struct Body: Decodable { let flavor_text_entries: [FlavorTextDTO]? }
        return rows(from: try JSONDecoder().decode(Body.self, from: data).flavor_text_entries)
    }
}
