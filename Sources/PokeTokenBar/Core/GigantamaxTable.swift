import Foundation

// Gigantamax catalog (#88, D48): the 34 `-gmax` varieties of #1...1025.
//
// Generated once from PokeAPI (the app never fetches it at runtime), 2026-12-21:
//   1. `GET /pokemon?limit=2000`: names ending -gmax -> 34 varieties.
//   2. `GET /pokemon/{name}`: `id` = pokemonID (sprites, details, types), `species.url` = speciesID,
//      `forms[0]` = formID (the `pokemon-form` that holds the localized names).
//   3. `baseForm`: Toxtricity (amped / low-key) and Urshifu (single-strike / rapid-strike) have one gmax per look;
//      the suffix of the name says which one (`toxtricity-low-key-gmax`).
// Re-run it when PokeAPI adds a Gigantamax form. The ko / ja full names are not in PokeAPI (see `Gigantamax.label`).

extension Gigantamax {
    /// PokeAPI variety order.
    static let catalog: [GigantamaxEntry] = [
        GigantamaxEntry(speciesID: 3, value: "gmax", pokemonID: 10195, formID: 10364, baseForm: nil),
        GigantamaxEntry(speciesID: 6, value: "gmax", pokemonID: 10196, formID: 10365, baseForm: nil),
        GigantamaxEntry(speciesID: 9, value: "gmax", pokemonID: 10197, formID: 10366, baseForm: nil),
        GigantamaxEntry(speciesID: 12, value: "gmax", pokemonID: 10198, formID: 10367, baseForm: nil),
        GigantamaxEntry(speciesID: 25, value: "gmax", pokemonID: 10199, formID: 10368, baseForm: nil),
        GigantamaxEntry(speciesID: 52, value: "gmax", pokemonID: 10200, formID: 10369, baseForm: nil),
        GigantamaxEntry(speciesID: 68, value: "gmax", pokemonID: 10201, formID: 10370, baseForm: nil),
        GigantamaxEntry(speciesID: 94, value: "gmax", pokemonID: 10202, formID: 10371, baseForm: nil),
        GigantamaxEntry(speciesID: 99, value: "gmax", pokemonID: 10203, formID: 10372, baseForm: nil),
        GigantamaxEntry(speciesID: 131, value: "gmax", pokemonID: 10204, formID: 10373, baseForm: nil),
        GigantamaxEntry(speciesID: 133, value: "gmax", pokemonID: 10205, formID: 10374, baseForm: nil),
        GigantamaxEntry(speciesID: 143, value: "gmax", pokemonID: 10206, formID: 10375, baseForm: nil),
        GigantamaxEntry(speciesID: 569, value: "gmax", pokemonID: 10207, formID: 10376, baseForm: nil),
        GigantamaxEntry(speciesID: 809, value: "gmax", pokemonID: 10208, formID: 10377, baseForm: nil),
        GigantamaxEntry(speciesID: 812, value: "gmax", pokemonID: 10209, formID: 10378, baseForm: nil),
        GigantamaxEntry(speciesID: 815, value: "gmax", pokemonID: 10210, formID: 10379, baseForm: nil),
        GigantamaxEntry(speciesID: 818, value: "gmax", pokemonID: 10211, formID: 10380, baseForm: nil),
        GigantamaxEntry(speciesID: 823, value: "gmax", pokemonID: 10212, formID: 10381, baseForm: nil),
        GigantamaxEntry(speciesID: 826, value: "gmax", pokemonID: 10213, formID: 10382, baseForm: nil),
        GigantamaxEntry(speciesID: 834, value: "gmax", pokemonID: 10214, formID: 10383, baseForm: nil),
        GigantamaxEntry(speciesID: 839, value: "gmax", pokemonID: 10215, formID: 10384, baseForm: nil),
        GigantamaxEntry(speciesID: 841, value: "gmax", pokemonID: 10216, formID: 10385, baseForm: nil),
        GigantamaxEntry(speciesID: 842, value: "gmax", pokemonID: 10217, formID: 10386, baseForm: nil),
        GigantamaxEntry(speciesID: 844, value: "gmax", pokemonID: 10218, formID: 10387, baseForm: nil),
        GigantamaxEntry(speciesID: 849, value: "amped-gmax", pokemonID: 10219, formID: 10388, baseForm: PokemonForm("amped")),
        GigantamaxEntry(speciesID: 849, value: "low-key-gmax", pokemonID: 10228, formID: 10397, baseForm: PokemonForm("low-key")),
        GigantamaxEntry(speciesID: 851, value: "gmax", pokemonID: 10220, formID: 10389, baseForm: nil),
        GigantamaxEntry(speciesID: 858, value: "gmax", pokemonID: 10221, formID: 10390, baseForm: nil),
        GigantamaxEntry(speciesID: 861, value: "gmax", pokemonID: 10222, formID: 10391, baseForm: nil),
        GigantamaxEntry(speciesID: 869, value: "gmax", pokemonID: 10223, formID: 10392, baseForm: nil),
        GigantamaxEntry(speciesID: 879, value: "gmax", pokemonID: 10224, formID: 10393, baseForm: nil),
        GigantamaxEntry(speciesID: 884, value: "gmax", pokemonID: 10225, formID: 10394, baseForm: nil),
        GigantamaxEntry(speciesID: 892, value: "single-strike-gmax", pokemonID: 10226, formID: 10395, baseForm: PokemonForm("single-strike")),
        GigantamaxEntry(speciesID: 892, value: "rapid-strike-gmax", pokemonID: 10227, formID: 10396, baseForm: PokemonForm("rapid-strike")),
    ]
}
