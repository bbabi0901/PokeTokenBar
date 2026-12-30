import Foundation

// Evolution items (#65, D8 / D18 / D22 / D23 / D41): the "use" items, the three held level-up items and the Everstone.
// Item names come from PokéAPI `item/{name}` (fetched 2026-12-18); Portuguese and Russian are not in PokéAPI and fall back to English.
// The evolution rows these items drive live in `ItemEvolutionTable.swift` (`ItemEvolutions`).

enum EvolutionItemRole: Sendable {
    /// Used from the bag: evolves the target at once and is consumed.
    case use
    /// Held: evolves the representative on a level-up when the time of day fits, then disappears.
    case heldLevelUp
    /// Held: the individual does not evolve at all. Never consumed.
    case preventsEvolution
    /// Held through a trade (#94): evolves the individual that receives it, then disappears. Never consumed otherwise.
    case heldTrade
}

/// rawValue = PokéAPI item name = the inventory key = the sprite name (`sprites/items/{name}.png`).
enum EvolutionItem: String, Codable, Sendable, CaseIterable, Hashable {
    case fireStone = "fire-stone"
    case waterStone = "water-stone"
    case thunderStone = "thunder-stone"
    case leafStone = "leaf-stone"
    case moonStone = "moon-stone"
    case sunStone = "sun-stone"
    case shinyStone = "shiny-stone"
    case duskStone = "dusk-stone"
    case dawnStone = "dawn-stone"
    case iceStone = "ice-stone"
    case tartApple = "tart-apple"
    case sweetApple = "sweet-apple"
    case syrupyApple = "syrupy-apple"
    case crackedPot = "cracked-pot"
    case chippedPot = "chipped-pot"
    case auspiciousArmor = "auspicious-armor"
    case maliciousArmor = "malicious-armor"
    case metalAlloy = "metal-alloy"
    case unremarkableTeacup = "unremarkable-teacup"
    case masterpieceTeacup = "masterpiece-teacup"
    case blackAugurite = "black-augurite"
    case razorFang = "razor-fang"
    case razorClaw = "razor-claw"
    case ovalStone = "oval-stone"
    case everstone
    /// Used on a full-moon night on Ursaring (#70, D24). Has no row in `ItemEvolutions`: the moon gates it, not a species table.
    case peatBlock = "peat-block"
    /// Galarian Slowpoke -> Slowbro / Slowking (#84). Their rows live in `RegionalEvolutions` only.
    case galaricaCuff = "galarica-cuff"
    case galaricaWreath = "galarica-wreath"
    /// Milcery and Kubfu (D67); the scroll decides Urshifu's look.
    case strawberrySweet = "strawberry-sweet"
    case scrollOfDarkness = "scroll-of-darkness"
    case scrollOfWaters = "scroll-of-waters"
    /// Held through a trade (#94, D41): the fourteen distinct items of the 16 category C trade evolutions.
    case kingsRock = "kings-rock"
    case metalCoat = "metal-coat"
    case protector
    case dragonScale = "dragon-scale"
    case electirizer
    case magmarizer
    case upGrade = "up-grade"
    case dubiousDisc = "dubious-disc"
    case prismScale = "prism-scale"
    case reaperCloth = "reaper-cloth"
    case deepSeaTooth = "deep-sea-tooth"
    case deepSeaScale = "deep-sea-scale"
    case sachet
    case whippedDream = "whipped-dream"

    var role: EvolutionItemRole {
        switch self {
        case .razorFang, .razorClaw, .ovalStone: return .heldLevelUp
        case .everstone: return .preventsEvolution
        case .kingsRock, .metalCoat, .protector, .dragonScale, .electirizer, .magmarizer, .upGrade, .dubiousDisc,
             .prismScale, .reaperCloth, .deepSeaTooth, .deepSeaScale, .sachet, .whippedDream: return .heldTrade
        default: return .use
        }
    }

    /// Shop price (D67): 500M for every item.
    var basePrice: Int { 500_000_000 }

    var spriteName: String { rawValue }
    var fallbackEmoji: String { role == .use ? "💎" : "🪨" }

    func displayName(_ language: AppLanguage) -> String {
        let byLanguage = Self.names[self] ?? [:]
        return byLanguage[language.rawValue] ?? byLanguage["en"] ?? rawValue
    }

    private static let names: [EvolutionItem: [String: String]] = [
        .fireStone: ["ko": "불꽃의돌", "en": "Fire Stone", "ja": "ほのおのいし", "es": "Piedra Fuego", "fr": "Pierre Feu", "de": "Feuerstein"],
        .waterStone: ["ko": "물의돌", "en": "Water Stone", "ja": "みずのいし", "es": "Piedra Agua", "fr": "Pierre Eau", "de": "Wasserstein"],
        .thunderStone: ["ko": "천둥의돌", "en": "Thunder Stone", "ja": "かみなりのいし", "es": "Piedra Trueno", "fr": "Pierre Foudre", "de": "Donnerstein"],
        .leafStone: ["ko": "리프의돌", "en": "Leaf Stone", "ja": "リーフのいし", "es": "Piedra Hoja", "fr": "Pierre Plante", "de": "Blattstein"],
        .moonStone: ["ko": "달의돌", "en": "Moon Stone", "ja": "つきのいし", "es": "Piedra Lunar", "fr": "Pierre Lune", "de": "Mondstein"],
        .sunStone: ["ko": "태양의돌", "en": "Sun Stone", "ja": "たいようのいし", "es": "Piedra Solar", "fr": "Pierre Soleil", "de": "Sonnenstein"],
        .shinyStone: ["ko": "빛의돌", "en": "Shiny Stone", "ja": "ひかりのいし", "es": "Piedra Día", "fr": "Pierre Éclat", "de": "Leuchtstein"],
        .duskStone: ["ko": "어둠의돌", "en": "Dusk Stone", "ja": "やみのいし", "es": "Piedra Noche", "fr": "Pierre Nuit", "de": "Finsterstein"],
        .dawnStone: ["ko": "각성의돌", "en": "Dawn Stone", "ja": "めざめいし", "es": "Piedra Alba", "fr": "Pierre Aube", "de": "Funkelstein"],
        .iceStone: ["ko": "얼음의돌", "en": "Ice Stone", "ja": "こおりのいし", "es": "Piedra Hielo", "fr": "Pierre Glace", "de": "Eisstein"],
        .tartApple: ["ko": "새콤한사과", "en": "Tart Apple", "ja": "すっぱいりんご", "es": "Manzana Ácida", "fr": "Pomme Acidulée", "de": "Saurer Apfel"],
        .sweetApple: ["ko": "달콤한사과", "en": "Sweet Apple", "ja": "あまーいりんご", "es": "Manzana Dulce", "fr": "Pomme Sucrée", "de": "Süßer Apfel"],
        .syrupyApple: ["ko": "꿀맛사과", "en": "Syrupy Apple", "ja": "みついりりんご", "es": "Manzana Melosa", "fr": "Pomme Nectar", "de": "Saftiger Apfel"],
        .crackedPot: ["ko": "깨진포트", "en": "Cracked Pot", "ja": "われたポット", "es": "Tetera Agrietada", "fr": "Théière Fêlée", "de": "Rissige Kanne"],
        .chippedPot: ["ko": "이빠진포트", "en": "Chipped Pot", "ja": "かけたポット", "es": "Tetera Rota", "fr": "Théière Ébréchée", "de": "Löchrige Kanne"],
        .auspiciousArmor: ["ko": "축복받은갑옷", "en": "Auspicious Armor", "ja": "イワイノヨロイ", "es": "Armadura Auspiciosa", "fr": "Armure de la Fortune", "de": "Glorienrüstung"],
        .maliciousArmor: ["ko": "저주받은갑옷", "en": "Malicious Armor", "ja": "ノロイノヨロイ", "es": "Armadura Maldita", "fr": "Armure de la Rancune", "de": "Fluchrüstung"],
        .metalAlloy: ["ko": "복합금속", "en": "Metal Alloy", "ja": "ふくごうきんぞく", "es": "Metal Compuesto", "fr": "Métal Composite", "de": "Legierungsmetall"],
        .unremarkableTeacup: ["ko": "범작찻잔", "en": "Unremarkable Teacup", "ja": "ボンサクのちゃわん", "es": "Cuenco Mediocre", "fr": "Bol Médiocre", "de": "Simple Teeschale"],
        .masterpieceTeacup: ["ko": "걸작찻잔", "en": "Masterpiece Teacup", "ja": "ケッサクのちゃわん", "es": "Cuenco Exquisito", "fr": "Bol Exceptionnel", "de": "Edle Teeschale"],
        .blackAugurite: ["ko": "검은휘석", "en": "Black Augurite", "ja": "くろのきせき", "es": "Mineral Negro", "fr": "Obsidienne", "de": "Schwarzaugit"],
        .razorFang: ["ko": "예리한이빨", "en": "Razor Fang", "ja": "するどいキバ", "es": "Colmillo Agudo", "fr": "Croc Rasoir", "de": "Scharfzahn"],
        .razorClaw: ["ko": "예리한손톱", "en": "Razor Claw", "ja": "するどいツメ", "es": "Garra Afilada", "fr": "Griffe Rasoir", "de": "Scharfklaue"],
        .ovalStone: ["ko": "동글동글돌", "en": "Oval Stone", "ja": "まんまるいし", "es": "Piedra Oval", "fr": "Pierre Ovale", "de": "Ovaler Stein"],
        .everstone: ["ko": "변함없는돌", "en": "Everstone", "ja": "かわらずのいし", "es": "Piedra Eterna", "fr": "Pierre Stase", "de": "Ewigstein"],
        .galaricaCuff: ["ko": "가라두구팔찌", "en": "Galarica Cuff", "ja": "ガラナツブレス", "es": "Brazal Galanuez", "fr": "Bracelet Galanoa", "de": "Galarnuss-Reif"],
        .galaricaWreath: ["ko": "가라두구머리장식", "en": "Galarica Wreath", "ja": "ガラナツリース", "es": "Corona Galanuez", "fr": "Couronne Galanoa", "de": "Galarnuss-Kranz"],
        .strawberrySweet: ["ko": "딸기사탕공예", "en": "Strawberry Sweet", "ja": "いちごアメざいく", "es": "Confite Fresa", "fr": "Fraise en Sucre", "de": "Zucker-Erdbeere"],
        .scrollOfDarkness: ["ko": "악의 족자", "en": "Scroll of Darkness", "ja": "あくのかけじく", "es": "Manuscrito Sombras", "fr": "Rouleau des Ténèbres", "de": "Unlicht-Schriftrolle"],
        .scrollOfWaters: ["ko": "물의 족자", "en": "Scroll of Waters", "ja": "みずのかけじく", "es": "Manuscrito Aguas", "fr": "Rouleau de l'Eau", "de": "Wasser-Schriftrolle"],
        .kingsRock: ["ko": "왕의징표석", "en": "King's Rock", "ja": "おうじゃのしるし", "es": "Roca del Rey", "fr": "Roche Royale", "de": "King-Stein"],
        .metalCoat: ["ko": "금속코트", "en": "Metal Coat", "ja": "メタルコート", "es": "Revest. Metálico", "fr": "Peau Métal", "de": "Metallmantel"],
        .protector: ["ko": "프로텍터", "en": "Protector", "ja": "プロテクター", "es": "Protector", "fr": "Protecteur", "de": "Schutzschild"],
        .dragonScale: ["ko": "용의비늘", "en": "Dragon Scale", "ja": "りゅうのウロコ", "es": "Escama Dragón", "fr": "Écaille Draco", "de": "Drachenhaut"],
        .electirizer: ["ko": "에레키부스터", "en": "Electirizer", "ja": "エレキブースター", "es": "Electrizador", "fr": "Électriseur", "de": "Elektrisierer"],
        .magmarizer: ["ko": "마그마부스터", "en": "Magmarizer", "ja": "マグマブースター", "es": "Magmatizador", "fr": "Magmariseur", "de": "Magmaisierer"],
        .upGrade: ["ko": "업그레이드", "en": "Up-Grade", "ja": "アップグレード", "es": "Mejora", "fr": "Améliorator", "de": "Up-Grade"],
        .dubiousDisc: ["ko": "괴상한패치", "en": "Dubious Disc", "ja": "あやしいパッチ", "es": "Disco Extraño", "fr": "CD Douteux", "de": "Dubiosdisc"],
        .prismScale: ["ko": "고운비늘", "en": "Prism Scale", "ja": "きれいなウロコ", "es": "Escama Bella", "fr": "Bel'Écaille", "de": "Schönschuppe"],
        .reaperCloth: ["ko": "영계의천", "en": "Reaper Cloth", "ja": "れいかいのぬの", "es": "Tela Terrible", "fr": "Tissu Fauche", "de": "Düsterumhang"],
        .deepSeaTooth: ["ko": "심해의이빨", "en": "Deep Sea Tooth", "ja": "しんかいのキバ", "es": "Diente Marino", "fr": "Dent Océan", "de": "Abgrundzahn"],
        .deepSeaScale: ["ko": "심해의비늘", "en": "Deep Sea Scale", "ja": "しんかいのウロコ", "es": "Escama Marina", "fr": "Écaille Océan", "de": "Abgrundschuppe"],
        .sachet: ["ko": "향주머니", "en": "Sachet", "ja": "においぶくろ", "es": "Saquito Fragante", "fr": "Sachet Senteur", "de": "Duftbeutel"],
        .whippedDream: ["ko": "휘핑팝", "en": "Whipped Dream", "ja": "ホイップポップ", "es": "Nata Montada", "fr": "Chantibonbon", "de": "Sahnehäubchen"],
        .peatBlock: ["ko": "피트블록", "en": "Peat Block", "ja": "ピートブロック", "es": "Bloque de Turba", "fr": "Bloc de Tourbe", "de": "Torfblock"],
    ]
}

/// Local clock: day is 06:00 up to 18:00, night is the rest (D18).
enum EvolutionTimeOfDay: Sendable {
    /// `dusk` only labels Lycanroc's row in the evolution section (D67): `at(_:)` never answers it.
    case day, night, dusk

    static func at(_ date: Date, calendar: Calendar = .current) -> EvolutionTimeOfDay {
        (6..<18).contains(calendar.component(.hour, from: date)) ? .day : .night
    }
}

/// One item evolution: the species becomes `to` when `item` is used (use items) or held through a level-up (held items).
/// `gender` limits who can evolve (Dawn Stone); `timeOfDay` belongs to held level-up items only.
struct ItemEvolution: Equatable, Sendable {
    let to: Int
    let item: EvolutionItem
    let gender: PokemonGender?
    let timeOfDay: EvolutionTimeOfDay?
    /// The look the item gives the evolved species (scrolls, D67); nil keeps the individual's own.
    let evolvedForm: PokemonForm?

    init(to: Int, item: EvolutionItem, gender: PokemonGender? = nil, timeOfDay: EvolutionTimeOfDay? = nil, evolvedForm: PokemonForm? = nil) {
        self.to = to
        self.item = item
        self.gender = gender
        self.timeOfDay = timeOfDay
        self.evolvedForm = evolvedForm
    }
}

enum ItemEvolutions {
    static func edges(from number: Int) -> [ItemEvolution] { table[number] ?? [] }
}
