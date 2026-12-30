import Foundation

// Regional forms (Alolan, Galarian, Hisuian, Paldean) of every species in #1...1025.
//
// Generated once from PokéAPI (the app never fetches this catalog at runtime):
//   1. For each species 1...1025, `GET /pokemon-species/{id}` and keep `varieties[].pokemon.name` equal to
//      `<species>` + one of -alola, -galar, -galar-standard (Darmanitan), -hisui, -paldea,
//      -paldea-combat-breed, -paldea-blaze-breed, -paldea-aqua-breed. Totem, cap, Zen, Mega and Gigantamax
//      varieties do not match.
//   2. `GET /pokemon/{variety}` gives `pokemonID` (the variety id: its sprite file and its types) and
//      `forms[0]` the `formID` (`pokemon-form`, which holds the localized form names).
//   3. The line's base is the species of `evolution_chain.chain` (`lineBaseIDs`).
// Generator: gen82/gen.py outside the repository. Re-run it when PokéAPI adds a regional form.

extension PokemonForm {
    /// The default look of a regional species (Meowth without a regional form). Castform-style catalogued
    /// species keep their own names for it (Darmanitan: `standard`).
    static let regionalDefault = "default"

    /// Per species: the default first, then its regional forms. `catalog` appends these to its own lists.
    static let regionalCatalog: [Int: [Entry]] = [
        19: [.init("default", formID: 19), .init("alola", formID: 10193, pokemonID: 10091)],
        20: [.init("default", formID: 20), .init("alola", formID: 10194, pokemonID: 10092)],
        26: [.init("default", formID: 26), .init("alola", formID: 10202, pokemonID: 10100)],
        27: [.init("default", formID: 27), .init("alola", formID: 10203, pokemonID: 10101)],
        28: [.init("default", formID: 28), .init("alola", formID: 10204, pokemonID: 10102)],
        37: [.init("default", formID: 37), .init("alola", formID: 10205, pokemonID: 10103)],
        38: [.init("default", formID: 38), .init("alola", formID: 10206, pokemonID: 10104)],
        50: [.init("default", formID: 50), .init("alola", formID: 10207, pokemonID: 10105)],
        51: [.init("default", formID: 51), .init("alola", formID: 10208, pokemonID: 10106)],
        52: [.init("default", formID: 52), .init("alola", formID: 10209, pokemonID: 10107), .init("galar", formID: 10320, pokemonID: 10161)],
        53: [.init("default", formID: 53), .init("alola", formID: 10210, pokemonID: 10108)],
        58: [.init("default", formID: 58), .init("hisui", formID: 10398, pokemonID: 10229)],
        59: [.init("default", formID: 59), .init("hisui", formID: 10399, pokemonID: 10230)],
        74: [.init("default", formID: 74), .init("alola", formID: 10211, pokemonID: 10109)],
        75: [.init("default", formID: 75), .init("alola", formID: 10212, pokemonID: 10110)],
        76: [.init("default", formID: 76), .init("alola", formID: 10213, pokemonID: 10111)],
        77: [.init("default", formID: 77), .init("galar", formID: 10321, pokemonID: 10162)],
        78: [.init("default", formID: 78), .init("galar", formID: 10322, pokemonID: 10163)],
        79: [.init("default", formID: 79), .init("galar", formID: 10323, pokemonID: 10164)],
        80: [.init("default", formID: 80), .init("galar", formID: 10324, pokemonID: 10165)],
        83: [.init("default", formID: 83), .init("galar", formID: 10325, pokemonID: 10166)],
        88: [.init("default", formID: 88), .init("alola", formID: 10214, pokemonID: 10112)],
        89: [.init("default", formID: 89), .init("alola", formID: 10215, pokemonID: 10113)],
        100: [.init("default", formID: 100), .init("hisui", formID: 10400, pokemonID: 10231)],
        101: [.init("default", formID: 101), .init("hisui", formID: 10401, pokemonID: 10232)],
        103: [.init("default", formID: 103), .init("alola", formID: 10216, pokemonID: 10114)],
        105: [.init("default", formID: 105), .init("alola", formID: 10217, pokemonID: 10115)],
        110: [.init("default", formID: 110), .init("galar", formID: 10326, pokemonID: 10167)],
        122: [.init("default", formID: 122), .init("galar", formID: 10327, pokemonID: 10168)],
        128: [.init("default", formID: 128), .init("paldea-combat", formID: 10419, pokemonID: 10250), .init("paldea-blaze", formID: 10420, pokemonID: 10251), .init("paldea-aqua", formID: 10421, pokemonID: 10252)],
        144: [.init("default", formID: 144), .init("galar", formID: 10328, pokemonID: 10169)],
        145: [.init("default", formID: 145), .init("galar", formID: 10329, pokemonID: 10170)],
        146: [.init("default", formID: 146), .init("galar", formID: 10330, pokemonID: 10171)],
        157: [.init("default", formID: 157), .init("hisui", formID: 10402, pokemonID: 10233)],
        194: [.init("default", formID: 194), .init("paldea", formID: 10422, pokemonID: 10253)],
        199: [.init("default", formID: 199), .init("galar", formID: 10331, pokemonID: 10172)],
        211: [.init("default", formID: 211), .init("hisui", formID: 10403, pokemonID: 10234)],
        215: [.init("default", formID: 215), .init("hisui", formID: 10404, pokemonID: 10235)],
        222: [.init("default", formID: 222), .init("galar", formID: 10332, pokemonID: 10173)],
        263: [.init("default", formID: 263), .init("galar", formID: 10333, pokemonID: 10174)],
        264: [.init("default", formID: 264), .init("galar", formID: 10334, pokemonID: 10175)],
        503: [.init("default", formID: 503), .init("hisui", formID: 10405, pokemonID: 10236)],
        549: [.init("default", formID: 549), .init("hisui", formID: 10406, pokemonID: 10237)],
        554: [.init("standard", formID: 554), .init("galar", formID: 10335, pokemonID: 10176)],
        555: [.init("standard", formID: 555), .init("galar", formID: 10336, pokemonID: 10177)],
        562: [.init("default", formID: 562), .init("galar", formID: 10338, pokemonID: 10179)],
        570: [.init("default", formID: 570), .init("hisui", formID: 10407, pokemonID: 10238)],
        571: [.init("default", formID: 571), .init("hisui", formID: 10408, pokemonID: 10239)],
        618: [.init("default", formID: 618), .init("galar", formID: 10339, pokemonID: 10180)],
        628: [.init("default", formID: 628), .init("hisui", formID: 10409, pokemonID: 10240)],
        705: [.init("default", formID: 705), .init("hisui", formID: 10410, pokemonID: 10241)],
        706: [.init("default", formID: 706), .init("hisui", formID: 10411, pokemonID: 10242)],
        713: [.init("default", formID: 713), .init("hisui", formID: 10412, pokemonID: 10243)],
        724: [.init("default", formID: 724), .init("hisui", formID: 10413, pokemonID: 10244)],
    ]

    /// Regional species whose line starts elsewhere (Ninetales 38 → Vulpix 37). A regional form of a later
    /// species is carried by the individual of the line's base, like Burmy's cloak.
    static let regionalLineBaseIDs: [Int: Int] = [20: 19, 26: 172, 28: 27, 38: 37, 51: 50, 53: 52, 59: 58, 75: 74, 76: 74, 78: 77, 80: 79, 89: 88, 101: 100, 103: 102, 105: 104, 110: 109, 122: 439, 157: 155, 199: 79, 264: 263, 503: 501, 549: 548, 555: 554, 571: 570, 628: 627, 705: 704, 706: 704, 713: 712, 724: 722]

    /// Alola, Galar, Hisui and every Paldean breed, plus Basculin's white-striped form (it has no regional suffix but takes the
    /// Hisuian evolution, #84). Never the species default.
    var isRegional: Bool {
        rawValue == "alola" || rawValue == "galar" || rawValue == "hisui" || rawValue.hasPrefix("paldea") || rawValue == "white-striped"
    }

    /// Basculegion's gender, Lycanroc's and Dudunsparce's looks are results of an evolution; nothing hatches with them.
    var isHatchable: Bool { !["male", "female", "midday", "midnight", "dusk", "two-segment", "three-segment"].contains(rawValue) }

    /// The species' regional forms in catalog order. Empty when it has none.
    static func regionalForms(speciesID: Int) -> [PokemonForm] {
        forms(speciesID: speciesID).filter(\.isRegional)
    }

    /// Key of the details of this appearance: a regional form's variety id, else the species id.
    static func detailsVarietyID(speciesID: Int, form: PokemonForm?) -> Int {
        resolved(speciesID: speciesID, form: form)?.isRegional == true
            ? pokemonID(speciesID: speciesID, form: form) : speciesID
    }

    /// PokéAPI `pokemon` variety of the form this species shows: a regional form's own id, else the species id.
    static func pokemonID(speciesID: Int, form: PokemonForm?) -> Int {
        let resolved = resolved(speciesID: speciesID, form: form)
        return entries(speciesID: speciesID).first { $0.form == resolved }?.pokemonID ?? speciesID
    }

    /// A regional form's name in the app language while PokéAPI has none (#155: it has no ko / ja / es / pt / ru
    /// regional names): the region with the species name, plus the look where one region alone does not tell it.
    /// en / de / fr have PokéAPI names, spelled a little differently here (de "Alola-Raichu" against "Alola Raichu"),
    /// so such a name changes once loaded.
    func regionalName(_ species: String, speciesID: Int, language: AppLanguage) -> String {
        let l = L(language)
        let name: String
        switch rawValue {
        case "alola":
            name = l.t("알로라 \(species)", "Alolan \(species)", "アローラ\(species)", "\(species) de Alola",
                       "\(species) d’Alola", "\(species) de Alola", "Alola-\(species)", "Алольский \(species)")
        case "galar":
            name = l.t("가라르 \(species)", "Galarian \(species)", "ガラル\(species)", "\(species) de Galar",
                       "\(species) de Galar", "\(species) de Galar", "Galar-\(species)", "Галарский \(species)")
        case "hisui", "white-striped":
            name = l.t("히스이 \(species)", "Hisuian \(species)", "ヒスイ\(species)", "\(species) de Hisui",
                       "\(species) de Hisui", "\(species) de Hisui", "Hisui-\(species)", "Хисуйский \(species)")
        default:
            name = l.t("팔데아 \(species)", "Paldean \(species)", "パルデア\(species)", "\(species) de Paldea",
                       "\(species) de Paldea", "\(species) de Paldea", "Paldea-\(species)", "Палдейский \(species)")
        }
        let look: String? = switch rawValue {
        case "paldea-combat":
            l.t("컴뱃종", "Combat Breed", "コンバット種", "Variedad Combatiente", "Race Combative", "Raça Combate", "Gefechtsvariante", "боевая порода")
        case "paldea-blaze":
            l.t("블레이즈종", "Blaze Breed", "ブレイズ種", "Variedad Ardiente", "Race Flamboyante", "Raça Chamas", "Flammenvariante", "огненная порода")
        case "paldea-aqua":
            l.t("워터종", "Aqua Breed", "ウォーター種", "Variedad Acuática", "Race Aquatique", "Raça Aquática", "Flutenvariante", "водная порода")
        case "white-striped":
            l.t("백색근", "White-Striped", "しろすじ", "Raya Blanca", "Motif Blanc", "Listra Branca", "Weißlinig", "белополосый")
        // Darmanitan has a second Galarian mode (Zen), so this one is named.
        case "galar" where speciesID == 555:
            l.t("노말모드", "Standard Mode", "ノーマルモード", "Modo Normal", "Mode Normal", "Modo Normal", "Normalmodus", "обычный режим")
        default: nil
        }
        return look.map { "\(name) (\($0))" } ?? name
    }
}
