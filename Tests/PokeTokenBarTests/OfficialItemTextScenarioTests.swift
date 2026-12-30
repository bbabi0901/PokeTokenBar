import SwiftUI
import Vision
import XCTest
@testable import PokeTokenBar

/// #141: the official item texts are fetched at runtime (memory, disk, network) and never shipped.
/// Every "official" sentence here is invented. Our own texts are those of a5b740d, plus the condition
/// sentences of the four items that only work at a certain time.

private let shown: [AppLanguage] = [.ko, .en, .ja, .es, .fr, .de]

/// Invented sample sentence, different per language and per item.
private func sample(_ language: AppLanguage, _ name: String) -> String {
    switch language {
    case .ko: "시험용 문장 \(name)."
    case .ja: "見本の文\(name)。"
    case .es: "Frase de muestra \(name)."
    case .fr: "Phrase d’essai \(name)."
    case .de: "Ein Mustersatz \(name)."
    default: "Sample sentence \(name)."
    }
}

private func row(_ language: String, _ text: String, _ game: String = "sword-shield", _ order: Int = 20) -> ItemText {
    ItemText(language: language, text: text, game: game, gameOrder: order)
}

private func rows(_ name: String) -> [ItemText] { shown.map { row($0.rawValue, sample($0, name)) } }

/// Records every request and answers by the requested name; fails the first `failFirst` calls.
private actor ItemProvider: PokeProviding, ItemTextProviding {
    private(set) var calls: [String] = []
    private var failuresLeft: Int
    private let delay: Duration
    private let answer: @Sendable (String) -> [ItemText]

    init(failFirst: Int = 0, delay: Duration = .zero,
         answer: @escaping @Sendable (String) -> [ItemText] = { rows($0) }) {
        (failuresLeft, self.delay, self.answer) = (failFirst, delay, answer)
    }

    func itemTexts(itemName: String) async throws -> [ItemText] {
        calls.append(itemName)
        if delay > .zero { try await Task.sleep(for: delay) }
        if failuresLeft > 0 { failuresLeft -= 1; throw URLError(.notConnectedToInternet) }
        return answer(itemName)
    }

    func line(baseSpeciesID: Int) async throws -> EvoLine { throw URLError(.notConnectedToInternet) }
    func baseSpeciesIndex() async throws -> [BaseSpecies] { [] }
    func baseSpecies(id: Int) async throws -> BaseSpecies? { nil }
}

/// The condition sentence of the four items, as they read today.
private func condition(_ item: EvolutionItem, _ language: AppLanguage) -> String? {
    let l = L(language)
    switch item {
    case .peatBlock:
        return l.t("보름달 밤에 링곰을 진화시킨다.",
                   "It makes Ursaring evolve on a full-moon night.",
                   "満月の夜にリングマを進化させる。",
                   "Hace evolucionar a Ursaring en una noche de luna llena.",
                   "Il fait évoluer Ursaring une nuit de pleine lune.",
                   "Um bloco de turfa que faz Ursaring evoluir em uma noite de lua cheia.",
                   "In einer Vollmondnacht entwickelt sich Ursaring damit.",
                   "Брикет торфа, который заставляет Ursaring эволюционировать в полнолуние ночью.")
    case .ovalStone:
        return l.t("대표 포켓몬이 지니고 낮에 레벨이 오르면 진화한다.",
                   "If your representative Pokémon levels up during the day while holding it, it evolves.",
                   "代表ポケモンが持って昼にレベルアップすると進化する。",
                   "Si el Pokémon representante sube de nivel de día con este objeto, evoluciona.",
                   "Si le Pokémon représentant monte de niveau le jour avec cet objet, il évolue.",
                   "Se o Pokémon representante subir de nível de dia segurando este item, ele evolui.",
                   "Steigt das Repräsentanten-Pokémon tagsüber ein Level auf, während es dieses Item trägt, entwickelt es sich.",
                   "Если главный покемон держит этот предмет и повышает уровень днём, он эволюционирует.")
    case .razorClaw, .razorFang:
        return l.t("대표 포켓몬이 지니고 밤에 레벨이 오르면 진화한다.",
                   "If your representative Pokémon levels up during the night while holding it, it evolves.",
                   "代表ポケモンが持って夜にレベルアップすると進化する。",
                   "Si el Pokémon representante sube de nivel de noche con este objeto, evoluciona.",
                   "Si le Pokémon représentant monte de niveau la nuit avec cet objet, il évolue.",
                   "Se o Pokémon representante subir de nível à noite segurando este item, ele evolui.",
                   "Steigt das Repräsentanten-Pokémon nachts ein Level auf, während es dieses Item trägt, entwickelt es sich.",
                   "Если главный покемон держит этот предмет и повышает уровень ночью, он эволюционирует.")
    default:
        return nil
    }
}

/// Our own text of an evolution item.
private func own(_ item: EvolutionItem, _ language: AppLanguage) -> String {
    if let condition = condition(item, language) { return condition }
    let l = L(language)
    switch item {   // #159: the D67 items each name their own species
    case .strawberrySweet:
        return l.t("마빌크에게 쓰면 마휘핑이 된다.",
                   "Use it on Milcery to get Alcremie.",
                   "マホミルに使うとマホイップに進化する。",
                   "Úsalo en Milcery para que evolucione a Alcremie.",
                   "Utilisé sur Crèmy, il le fait évoluer en Charmilly.",
                   "Use em Milcery para que evolua para Alcremie.",
                   "Auf Hokumil angewendet, entsteht Pokusan.",
                   "Используйте на Milcery, чтобы получить Alcremie.")
    case .scrollOfDarkness:
        return l.t("치고마를 일격의 태세 우라오스로 진화시킨다.",
                   "It evolves Kubfu into Single Strike Urshifu.",
                   "ダクマをいちげきのかたのウーラオスに進化させる。",
                   "Hace evolucionar a Kubfu en Urshifu Estilo Brusco.",
                   "Il fait évoluer Wushours en Shifours Style Poing Final.",
                   "Faz Kubfu evoluir para Urshifu de Golpe Decisivo.",
                   "Entwickelt Dakuma zu Wulaosu im fokussierten Stil.",
                   "Превращает Kubfu в Urshifu стиля одного удара.")
    case .scrollOfWaters:
        return l.t("치고마를 연격의 태세 우라오스로 진화시킨다.",
                   "It evolves Kubfu into Rapid Strike Urshifu.",
                   "ダクマをれんげきのかたのウーラオスに進化させる。",
                   "Hace evolucionar a Kubfu en Urshifu Estilo Fluido.",
                   "Il fait évoluer Wushours en Shifours Style Mille Poings.",
                   "Faz Kubfu evoluir para Urshifu de Golpe Fluido.",
                   "Entwickelt Dakuma zu Wulaosu im fließenden Stil.",
                   "Превращает Kubfu в Urshifu стиля серии ударов.")
    default: break
    }
    switch item.role {
    case .use where item.isStone:
        return l.t("어느 특정 포켓몬을 진화시키는 이상한 돌.",
                   "A peculiar stone that can make certain species of Pokémon evolve.",
                   "ある特定のポケモンを進化させる不思議な石。",
                   "Una piedra peculiar que hace evolucionar a ciertas especies de Pokémon.",
                   "Une pierre étrange qui fait évoluer certaines espèces de Pokémon.",
                   "Uma pedra peculiar que faz certas espécies de Pokémon evoluírem.",
                   "Ein sonderbarer Stein, durch den sich bestimmte Pokémon entwickeln.",
                   "Странный камень, который заставляет некоторых покемонов эволюционировать.")
    case .use:
        return l.t("어느 특정 포켓몬을 진화시키는 도구.",
                   "An item that can make certain species of Pokémon evolve.",
                   "ある特定のポケモンを進化させる道具。",
                   "Un objeto que hace evolucionar a ciertas especies de Pokémon.",
                   "Un objet qui fait évoluer certaines espèces de Pokémon.",
                   "Um item que faz certas espécies de Pokémon evoluírem.",
                   "Ein Item, durch das sich bestimmte Pokémon entwickeln.",
                   "Предмет, который заставляет некоторых покемонов эволюционировать.")
    case .heldTrade:
        return l.t("지니게 하고 교환하면 어느 특정 포켓몬이 진화한다.",
                   "Certain Pokémon evolve when traded while holding it.",
                   "持たせて交換すると、ある特定のポケモンが進化します。",
                   "Ciertos Pokémon evolucionan si se intercambian llevándolo.",
                   "Certains Pokémon évoluent s'ils sont échangés en le tenant.",
                   "Certos Pokémon evoluem se forem trocados segurando-o.",
                   "Bestimmte Pokémon entwickeln sich, wenn sie ihn beim Tausch tragen.",
                   "Некоторые покемоны эволюционируют, если обменять их с этим предметом.")
    case .preventsEvolution, .heldLevelUp:
        return l.t("지닌 동안에는 진화하지 않게 되는 이상한 돌.",
                   "A Pokémon holding this peculiar stone is prevented from evolving.",
                   "持たせている間はポケモンが進化しなくなる不思議な石。",
                   "Una piedra peculiar que impide evolucionar al Pokémon que la lleve.",
                   "Une pierre étrange qui empêche d'évoluer le Pokémon qui la tient.",
                   "Uma pedra peculiar que impede de evoluir o Pokémon que a segurar.",
                   "Ein sonderbarer Stein, der ein Pokémon am Entwickeln hindert, solange es ihn trägt.",
                   "Странный камень: пока покемон держит его, он не эволюционирует.")
    }
}

/// Our own text of a shop item.
private func own(_ kind: ItemKind, _ language: AppLanguage) -> String {
    let l = L(language)
    switch kind {
    case .shinyCharm:
        return l.t("지니고 있으면 빛나는 포켓몬이 태어나기 쉬워지는 이상한 부적.",
                   "A mysterious charm that makes Shiny Pokémon more likely to hatch while you have it.",
                   "持っていると色違いのポケモンが生まれやすくなる不思議なおまもり。",
                   "Un misterioso amuleto que, mientras lo tengas, hace más probable que nazca un Pokémon variocolor.",
                   "Un charme mystérieux qui augmente les chances qu'un Pokémon chromatique éclose tant que tu le possèdes.",
                   "Um amuleto misterioso que, enquanto estiver com você, aumenta a chance de nascer um Pokémon shiny.",
                   "Ein mysteriöser Pin, durch den leichter ein schillerndes Pokémon schlüpft, solange du ihn besitzt.",
                   "Загадочный талисман: пока он у вас, шанс вылупления шайни выше.")
    case .expShare:
        return l.t("스위치를 켜면 파티의 다른 포켓몬도 경험치를 절반 받는 장치.",
                   "A device that, when switched on, also gives the rest of your party half the experience.",
                   "スイッチを入れると、パーティの他のポケモンも経験値を半分もらえる装置。",
                   "Un dispositivo que, al encenderlo, hace que el resto del equipo también reciba la mitad de la experiencia.",
                   "Un appareil qui, une fois allumé, donne aussi la moitié de l'expérience au reste de l'équipe.",
                   "Um aparelho que, quando ligado, também dá metade da experiência ao resto da equipe.",
                   "Ein Gerät, durch das eingeschaltet auch die anderen Pokémon im Team die halbe Erfahrung erhalten.",
                   "Устройство, которое во включённом состоянии даёт половину опыта и остальной команде.")
    }
}

private let allNames = ItemKind.allCases.map(\.apiName) + EvolutionItem.allCases.map(\.rawValue)

@MainActor
final class OfficialItemTextScenarioTests: XCTestCase {

    // MARK: Picking

    func test_GivenRowsFromThreeGamesInMixedOrder_WhenPicking_ThenTheHighestGameWins() {
        // 9 > 25 as strings, 25 > 9 as numbers.
        let mixed = [row("en", "From nine.", "g9", 9), row("en", "From twenty-five.", "g25", 25),
                     row("en", "From three.", "g3", 3), row("ko", "아홉.", "g9", 9), row("ko", "스물다섯.", "g25", 25)]
        XCTAssertEqual(ItemTextRules.pick(mixed, itemName: "fire-stone", language: .en), "From twenty-five.")
        XCTAssertEqual(ItemTextRules.pick(mixed.reversed(), itemName: "fire-stone", language: .ko), "스물다섯.")
    }

    func test_GivenALegendsArceusRow_WhenPicking_ThenOnlyMetalCoatRazorClawAndRazorFangTakeIt() {
        let both = [row("en", "Arceus one.", "legends-arceus", 24), row("en", "Newer one.", "scarlet-violet", 25)]
        for name in ["metal-coat", "razor-claw", "razor-fang"] {
            XCTAssertEqual(ItemTextRules.pick(both, itemName: name, language: .en), "Arceus one.", name)
        }
        for name in ["fire-stone", "kings-rock", "shiny-charm"] {
            XCTAssertEqual(ItemTextRules.pick(both, itemName: name, language: .en), "Newer one.", name)
        }
    }

    func test_GivenNoLegendsArceusRow_WhenPickingMetalCoat_ThenTheNewest() {
        let older = [row("en", "Old.", "gold-silver", 3), row("en", "New.", "scarlet-violet", 25)]
        XCTAssertEqual(ItemTextRules.pick(older, itemName: "metal-coat", language: .en), "New.")
    }

    func test_GivenOnlyJaHrktOrOnlyEnglishRows_WhenPickingJapaneseOrKorean_ThenNothing() {
        XCTAssertNil(ItemTextRules.pick([row("ja-hrkt", "かな。"), row("ja-Hrkt", "かな。")], itemName: "fire-stone", language: .ja))
        XCTAssertEqual(ItemTextRules.pick([row("ja-hrkt", "かな。", "g", 30), row("ja", "漢字。")], itemName: "fire-stone", language: .ja), "漢字。")
        XCTAssertNil(ItemTextRules.pick([row("en", "English only.")], itemName: "fire-stone", language: .ko))
    }

    func test_GivenPortugueseAndRussianRows_WhenPickingThoseLanguages_ThenNothing() {
        let all = [row("pt-BR", "Frase."), row("pt", "Frase."), row("ru", "Фраза."), row("en", "Sentence.")]
        XCTAssertNil(ItemTextRules.pick(all, itemName: "fire-stone", language: .pt))
        XCTAssertNil(ItemTextRules.pick(all, itemName: "fire-stone", language: .ru))
    }

    // MARK: Cleaning

    func test_GivenBreaksSoftHyphensAndIdeographicSpaces_WhenPickingKoreanGermanJapanese_ThenCleanText() {
        let raw = [row("ko", "시험용\n문장은\u{0C}이렇게  끝난다. "),
                   row("de", "Ein Muster\u{00AD}\nsatz mit\nUm\u{00AD}bruch."),
                   row("ja", "見本の　文は\nここで　\u{0C}終わる。")]
        XCTAssertEqual(ItemTextRules.pick(raw, itemName: "fire-stone", language: .ko), "시험용 문장은 이렇게 끝난다.")
        XCTAssertEqual(ItemTextRules.pick(raw, itemName: "fire-stone", language: .de), "Ein Mustersatz mit Umbruch.")
        XCTAssertEqual(ItemTextRules.pick(raw, itemName: "fire-stone", language: .ja), "見本の文はここで終わる。")
    }

    // MARK: Rows from the response

    func test_GivenAnItemResponse_WhenMappingRows_ThenLanguageTextGameAndGameOrderAreRead() throws {
        func entry(_ text: String, _ language: String, _ game: String, _ id: Int) -> String {
            #"{"text": "\#(text)", "language": {"name": "\#(language)", "url": "https://pokeapi.co/api/v2/language/9/"}, "version_group": {"name": "\#(game)", "url": "https://pokeapi.co/api/v2/version-group/\#(id)/"}}"#
        }
        let json = #"{"name": "fire-stone", "flavor_text_entries": [\#(entry("Second game.", "en", "scarlet-violet", 25)), \#(entry("첫 게임.", "ko", "x-y", 15))]}"#
        XCTAssertEqual(try ItemTextRules.rows(fromItemJSON: Data(json.utf8)),
                       [row("en", "Second game.", "scarlet-violet", 25), row("ko", "첫 게임.", "x-y", 15)])
        XCTAssertThrowsError(try ItemTextRules.rows(fromItemJSON: Data("{not json".utf8)))
    }

    func test_GivenThePokeAPIClient_WhenUsedForItemTexts_ThenItConforms() {
        XCTAssertTrue((PokeAPIClient.shared as Any) is any ItemTextProviding)
    }

    // MARK: AC1 loaded text

    func test_GivenLoadedItems_WhenReadingInEachOfTheSixLanguages_ThenEachShowsItsOwnOfficialTextWithoutANewRequest() async throws {
        let provider = ItemProvider()
        let store = try makeStore(provider)
        await store.loadItemText(itemName: "fire-stone")
        await store.loadItemText(itemName: "shiny-charm")
        await store.loadItemText(itemName: "exp-share")
        for language in shown {
            store.setLanguage(language)
            await store.loadItemText(itemName: "fire-stone")
            XCTAssertEqual(store.evolutionItemDescription(.fireStone), sample(language, "fire-stone"), "\(language)")
            XCTAssertEqual(store.itemDescription(.shinyCharm), sample(language, "shiny-charm"), "\(language)")
            XCTAssertEqual(store.itemDescription(.expShare), sample(language, "exp-share"), "\(language)")
        }
        let calls = await provider.calls
        XCTAssertEqual(calls, ["fire-stone", "shiny-charm", "exp-share"])
    }

    func test_GivenTheFourLoadedItemsWithACondition_WhenReading_ThenTheOfficialTextIsFollowedByTheConditionSentence() async throws {
        let store = try makeStore(ItemProvider())
        let four: [EvolutionItem] = [.ovalStone, .razorClaw, .razorFang, .peatBlock]
        for item in four { await store.loadItemText(itemName: item.rawValue) }
        for language in shown {
            store.setLanguage(language)
            for item in four {
                let gap = language == .ja ? "" : " "
                XCTAssertEqual(store.evolutionItemDescription(item),
                               sample(language, item.rawValue) + gap + condition(item, language)!, "\(language).\(item)")
            }
        }
    }

    // MARK: AC2 our own text

    func test_GivenNothingLoaded_WhenReadingEveryItemInEveryLanguage_ThenOurOwnText() throws {
        let store = try makeStore(ItemProvider())
        for language in AppLanguage.allCases {
            store.setLanguage(language)
            for item in EvolutionItem.allCases {
                XCTAssertEqual(store.evolutionItemDescription(item), own(item, language), "\(language).\(item)")
            }
            for kind in ItemKind.allCases {
                XCTAssertEqual(store.itemDescription(kind), own(kind, language), "\(language).\(kind)")
            }
        }
    }

    func test_GivenAFailingProvider_WhenReading_ThenOurOwnTextNothingOnDiskAndTheNextLoadAsksAgain() async throws {
        let provider = ItemProvider(failFirst: 2)
        let directory = try makeDirectory()
        let store = try makeStore(provider, directory: directory)
        store.setLanguage(.ko)
        await store.loadItemText(itemName: "fire-stone")
        XCTAssertEqual(store.evolutionItemDescription(.fireStone), own(EvolutionItem.fireStone, .ko))
        XCTAssertEqual(files(in: directory), [])
        await store.loadItemText(itemName: "fire-stone")
        XCTAssertEqual(store.evolutionItemDescription(.fireStone), own(EvolutionItem.fireStone, .ko))
        await store.loadItemText(itemName: "fire-stone")
        XCTAssertEqual(store.evolutionItemDescription(.fireStone), sample(.ko, "fire-stone"))
        let calls = await provider.calls
        XCTAssertEqual(calls, ["fire-stone", "fire-stone", "fire-stone"])
    }

    func test_GivenOnlyEnglishRows_WhenTheAppIsInKorean_ThenOurOwnKoreanText() async throws {
        let store = try makeStore(ItemProvider { [row("en", sample(.en, $0))] })
        await store.loadItemText(itemName: "fire-stone")
        await store.loadItemText(itemName: "peat-block")
        await store.loadItemText(itemName: "exp-share")
        store.setLanguage(.ko)
        XCTAssertEqual(store.evolutionItemDescription(.fireStone), own(EvolutionItem.fireStone, .ko))
        XCTAssertEqual(store.evolutionItemDescription(.peatBlock), own(EvolutionItem.peatBlock, .ko))
        XCTAssertEqual(store.itemDescription(.expShare), own(ItemKind.expShare, .ko))
    }

    func test_GivenARowThatIsOnlyWhitespace_WhenReading_ThenOurOwnTextNotAnEmptyLine() async throws {
        let store = try makeStore(ItemProvider { _ in [row("en", " \n\u{0C} ")] })
        store.setLanguage(.en)
        await store.loadItemText(itemName: "fire-stone")
        XCTAssertEqual(store.evolutionItemDescription(.fireStone), own(EvolutionItem.fireStone, .en))
    }

    func test_GivenLoadedRows_WhenTheAppIsInPortugueseOrRussian_ThenOurOwnText() async throws {
        let store = try makeStore(ItemProvider { rows($0) + [row("pt-BR", "Frase."), row("pt", "Frase."), row("ru", "Фраза.")] })
        for name in ["fire-stone", "razor-claw", "shiny-charm"] { await store.loadItemText(itemName: name) }
        for language in [AppLanguage.pt, .ru] {
            store.setLanguage(language)
            XCTAssertEqual(store.evolutionItemDescription(.fireStone), own(EvolutionItem.fireStone, language))
            XCTAssertEqual(store.evolutionItemDescription(.razorClaw), own(EvolutionItem.razorClaw, language))
            XCTAssertEqual(store.itemDescription(.shinyCharm), own(ItemKind.shinyCharm, language))
        }
    }

    // MARK: AC3 cache

    func test_GivenADiskCache_WhenANewStoreLoads_ThenNoRequestAndTheSameText() async throws {
        let provider = ItemProvider()
        let directory = try makeDirectory()
        let first = try makeStore(provider, directory: directory)
        await first.loadItemText(itemName: "fire-stone")
        let second = try makeStore(provider, directory: directory)
        second.setLanguage(.de)
        await second.loadItemText(itemName: "fire-stone")
        XCTAssertEqual(second.evolutionItemDescription(.fireStone), sample(.de, "fire-stone"))
        let calls = await provider.calls
        XCTAssertEqual(calls, ["fire-stone"])
    }

    func test_GivenABrokenCacheFile_WhenANewStoreLoads_ThenOneRequestAndTheFileIsGoodAgain() async throws {
        let provider = ItemProvider()
        let directory = try makeDirectory()
        await (try makeStore(provider, directory: directory)).loadItemText(itemName: "fire-stone")
        let written = files(in: directory)
        XCTAssertFalse(written.isEmpty, "a success is written")
        for name in written { try Data("{broken".utf8).write(to: directory.appendingPathComponent(name)) }
        let second = try makeStore(provider, directory: directory)
        second.setLanguage(.en)
        await second.loadItemText(itemName: "fire-stone")
        XCTAssertEqual(second.evolutionItemDescription(.fireStone), sample(.en, "fire-stone"))
        await (try makeStore(provider, directory: directory)).loadItemText(itemName: "fire-stone")
        let calls = await provider.calls
        XCTAssertEqual(calls, ["fire-stone", "fire-stone"])
    }

    func test_GivenTwoLoadsAtOnce_WhenTheProviderIsSlow_ThenOneRequest() async throws {
        let provider = ItemProvider(delay: .milliseconds(200))
        let store = try makeStore(provider)
        async let first: Void = store.loadItemText(itemName: "fire-stone")
        async let second: Void = store.loadItemText(itemName: "fire-stone")
        _ = await (first, second)
        let calls = await provider.calls
        XCTAssertEqual(calls, ["fire-stone"])
    }

    func test_GivenEachOfThe47Names_WhenLoaded_ThenItsOwnRequestNameAndItsOwnText() async throws {
        XCTAssertEqual(ItemKind.shinyCharm.apiName, "shiny-charm")
        XCTAssertEqual(ItemKind.expShare.apiName, "exp-share")
        XCTAssertEqual(Set(allNames).count, 47)
        let provider = ItemProvider()
        let store = try makeStore(provider)
        store.setLanguage(.en)
        for name in allNames { await store.loadItemText(itemName: name) }
        let calls = await provider.calls
        XCTAssertEqual(calls, allNames)
        for kind in ItemKind.allCases {
            XCTAssertEqual(store.itemDescription(kind), sample(.en, kind.apiName))
        }
        for item in EvolutionItem.allCases {
            let gap = condition(item, .en).map { " " + $0 } ?? ""
            XCTAssertEqual(store.evolutionItemDescription(item), sample(.en, item.rawValue) + gap, "\(item)")
        }
    }

    func test_GivenNoItemTextArguments_WhenAConformingProviderLoads_ThenItIsUsedAndWrittenUnderTheStateDirectory() async throws {
        let directory = AppStatePaths.directory().appendingPathComponent("item-texts-v1")
        try? FileManager.default.removeItem(at: directory)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        let provider = ItemProvider()
        let save = try makeDirectory().appendingPathComponent("save.json")
        let store = CompanionStore(provider: provider, fileURL: save)
        await store.loadItemText(itemName: "fire-stone")
        let calls = await provider.calls
        XCTAssertEqual(calls, ["fire-stone"])
        XCTAssertFalse(files(in: directory).isEmpty)
    }

    // MARK: AC4 only what is on screen (hosted views)

    func test_GivenTheShopBasicTab_WhenRendered_ThenOnlyTheCharmAndExpShareAreAskedForAndTheirTextsDraw() async throws {
        let provider = ItemProvider()
        let store = try makeStore(provider)
        store.setLanguage(.en)
        let host = mount(ShopView(store: store, nav: PopoverNavigation()))
        try await assertRequests(["exp-share", "shiny-charm"], provider)
        try await assertDraws(["shiny-charm", "exp-share"], in: host)
    }

    func test_GivenTheCharmOwned_WhenTheShopBasicTabIsRendered_ThenOnlyExpShareIsAskedFor() async throws {
        let provider = ItemProvider()
        let store = try makeStore(provider, inventory: ["shinyCharm": 1])
        _ = mount(ShopView(store: store, nav: PopoverNavigation()))
        try await assertRequests(["exp-share"], provider)
    }

    func test_GivenTheBagWithOnlyTheCharm_WhenRendered_ThenOnlyTheCharmIsAskedForAndItsTextDraws() async throws {
        let provider = ItemProvider()
        let store = try makeStore(provider, inventory: ["shinyCharm": 1])
        store.setLanguage(.en)
        let host = mount(BagView(store: store, nav: PopoverNavigation()))
        try await assertRequests(["shiny-charm"], provider)
        try await assertDraws(["shiny-charm"], in: host)
    }

    func test_GivenNoRowOpen_WhenTheEvolutionTabsAreRendered_ThenNothingIsAskedFor() async throws {
        let provider = ItemProvider()
        let store = try makeStore(provider, inventory: ["thunder-stone": 1, "everstone": 1])
        _ = mount(ShopView(store: store, nav: PopoverNavigation(), initialTab: .evolutionItems))
        _ = mount(BagView(store: store, nav: PopoverNavigation(), initialTab: .evolutionItems))
        try await Task.sleep(for: .seconds(2))
        let calls = await provider.calls
        XCTAssertEqual(calls, [])
    }

    func test_GivenAnOpenShopRow_WhenRendered_ThenOnlyThatItemIsAskedForAndItsTextDraws() async throws {
        let provider = ItemProvider()
        let store = try makeStore(provider)
        store.setLanguage(.en)
        let host = mount(ShopView(store: store, nav: PopoverNavigation(), initialTab: .evolutionItems, initialExpanded: .fireStone))
        try await assertRequests(["fire-stone"], provider)
        try await assertDraws(["fire-stone"], in: host)
    }

    func test_GivenAnOpenBagRow_WhenRendered_ThenOnlyThatItemIsAskedForAndItsTextDraws() async throws {
        let provider = ItemProvider()
        let store = try makeStore(provider, inventory: ["thunder-stone": 1, "everstone": 1])
        store.setLanguage(.en)
        let host = mount(BagView(store: store, nav: PopoverNavigation(), initialTab: .evolutionItems, initialChoosing: .thunderStone))
        try await assertRequests(["thunder-stone"], provider)
        try await assertDraws(["thunder-stone"], in: host)
    }

    // MARK: Fixtures

    private func makeDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("item-text-\(UUID())")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        return directory
    }

    private func files(in directory: URL) -> [String] {
        (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
    }

    /// Temp save and temp cache; `directory` reuses a cache to model a restart.
    private func makeStore(_ provider: ItemProvider, directory: URL? = nil, inventory: [String: Int] = [:]) throws -> CompanionStore {
        let save = try makeDirectory().appendingPathComponent("save.json")
        var state = CompanionState()
        state.language = .en
        state.inventory = inventory
        try JSONEncoder().encode(state).write(to: save)
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "item-text-\(UUID())"))
        return CompanionStore(provider: provider, fileURL: save, defaults: defaults,
                              itemTextProvider: provider, itemTextDirectory: try directory ?? makeDirectory())
    }

    private func mount<V: View>(_ view: V) -> NSView {
        let size = NSSize(width: PopoverMetrics.contentWidth, height: 520)
        let host = NSHostingView(rootView: view.frame(width: size.width).background(Color.white).environment(\.colorScheme, .light))
        host.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: NSRect(x: -10000, y: -10000, width: size.width, height: size.height),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .aqua)
        window.contentView = host
        window.orderFront(nil)
        addTeardownBlock { @MainActor in window.close() }
        return host
    }

    /// Waits for the expected number of requests, then half a second more for any extra one.
    private func assertRequests(_ expected: [String], _ provider: ItemProvider,
                                file: StaticString = #filePath, line: UInt = #line) async throws {
        for _ in 0..<80 {
            if await provider.calls.count >= expected.count { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        try await Task.sleep(for: .milliseconds(500))
        let calls = await provider.calls
        XCTAssertEqual(calls.sorted(), expected, file: file, line: line)
    }

    /// The English sample sentence of each name is read on screen (spaces ignored, the card wraps lines).
    private func assertDraws(_ names: [String], in host: NSView,
                             file: StaticString = #filePath, line: UInt = #line) async throws {
        func squeeze(_ s: String) -> String { s.lowercased().filter { $0.isLetter } }
        var text = ""
        for _ in 0..<16 {
            host.layoutSubtreeIfNeeded()
            let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: bitmap)
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.recognitionLanguages = ["en-US"]
            let results = try TestOCR.perform(request, on: XCTUnwrap(bitmap.cgImage))
            text = squeeze(results.compactMap { $0.topCandidates(1).first?.string }.joined())
            if names.allSatisfy({ text.contains(squeeze(sample(.en, $0))) }) { return }
            try await Task.sleep(for: .milliseconds(500))
        }
        XCTFail("sample texts of \(names) never read: \(text)", file: file, line: line)
    }
}
