import Foundation

/// 표시 상태 — 사용량/burn 으로 결정(스프라이트 모션 강도·상태 문구).
enum CompanionStateKind: String, Sendable {
    case egg, idle, working, focus, tired, sleep, levelUp
}

/// 앱 언어. 포켓몬 이름은 PokéAPI 다국어 names 에서 가져온다.
enum AppLanguage: String, Codable, Sendable, CaseIterable {
    case ko, en, ja, es, fr, pt, de, ru
    /// PokéAPI language.name 후보(첫 매칭 사용)
    var apiCodes: [String] {
        switch self {
        case .ko: return ["ko"]
        case .en: return ["en"]
        case .ja: return ["ja-hrkt", "ja"]
        case .es: return ["es"]
        case .fr: return ["fr"]
        case .pt: return ["pt-br", "pt"]
        case .de: return ["de"]
        // 공식 러시아어 이름(Пикачу·Иви 등)은 있지만 PokéAPI 에 ru 데이터가 아직 없어 지금은 영어로 폴백된다 —
        // 데이터 부재에 따른 임시 범위이지 러시아의 표기 관행이 아니다. PokéAPI 가 ru 를 제공하면 그대로 쓰인다.
        case .ru: return ["ru"]
        }
    }
    var label: String {
        switch self { case .ko: return "한국어"; case .en: return "English"; case .ja: return "日本語"; case .es: return "Español"; case .fr: return "Français"; case .pt: return "Português"; case .de: return "Deutsch"; case .ru: return "Русский" }
    }

    var displayLocale: Locale { Locale(identifier: rawValue) }

    /// byLang(langCode→name) 에서 이 언어의 이름을 고른다(apiCodes 첫 매칭 → 영어 폴백).
    func resolveName(_ byLang: [String: String]) -> String? {
        PokemonNameLocalization.resolve(byLang, preferredCodes: apiCodes)
    }

    /// 신규 설치 기본 언어 — 시스템 선호 언어에서 유추(글로벌 출시: 한국어 강제 금지).
    /// ko/ja/es/fr/pt/de/ru 만 매칭, 그 외 전부 영어(fallback-of-fallback). 기존 사용자는 저장된 언어를 그대로 쓴다.
    static var systemDefault: AppLanguage {
        systemDefault(for: Locale.preferredLanguages.first)
    }

    /// 시스템 언어 매핑의 순수 판정 — 실제 환경을 바꾸지 않고 locale 분기를 검증할 수 있게 분리한다.
    static func systemDefault(for preferredLanguage: String?) -> AppLanguage {
        switch preferredLanguage?.prefix(2).lowercased() {
        case "ko": return .ko
        case "ja": return .ja
        case "es": return .es
        case "fr": return .fr
        case "pt": return .pt
        case "de": return .de
        case "ru": return .ru
        default:   return .en
        }
    }
}

/// 희귀도 — PokéAPI capture_rate / is_legendary 로 판정.
enum Rarity: String, Codable, Sendable {
    case common, uncommon, rare, legendary
    /// 등급 크기(높을수록 희귀) — 두 `Rarity` 를 비교하기 위한 순위.
    /// **목록 정렬용이 아니다**: 도감은 도감 번호순이고 희귀도는 필터로만 좁힌다.
    /// 유일한 소비자는 프리미엄 알의 보증 관문(`hatch` 의 `line.rarity.sortRank < tier.sortRank`) —
    /// 뽑힌 등급이 산 보증보다 낮은지 판정한다. 순서가 뒤집히면 고급/희귀 알이 조용히 낮은 등급을
    /// 통과시키므로 `testSortRankOrdersRarityAscendingByValue` 가 순서를 고정한다.
    var sortRank: Int {
        switch self {
        case .common:    return 0
        case .uncommon:  return 1
        case .rare:      return 2
        case .legendary: return 3
        }
    }
    /// 이 등급의 capture_rate 상한 — 이 값 이하면 그 종은 이 등급 **이상**이다.
    /// `from(captureRate:…)` 의 분류 임계이자, 프리미엄 알이 부화 후보를 미리 거르는 기준이다.
    /// 두 곳에 임계를 따로 적으면 한쪽만 바뀌었을 때 등급 보증이 조용히 깨지므로 **여기가 단일 소스**다.
    ///
    /// nil = capture_rate 로 표현할 수 없는 등급. 전설은 `is_legendary`/`is_mythical` 로만 판정되는데
    /// 부화 후보 인덱스(`BaseSpecies`)에는 그 플래그가 없다 → 전설 **전용** 알은 만들 수 없다(팔지도 않는다).
    /// 반대로 전설은 전원 capture_rate ≤ 45 라 하한을 *위로만* 벗어나므로, 고급/희귀 알의 capture_rate
    /// 필터에는 자연스럽게 포함된다("고급 이상"·"희귀 이상" 규칙이 그대로 성립).
    var captureRateCeiling: Int? {
        switch self {
        case .rare:      return 45
        case .uncommon:  return 120
        case .common:    return 255
        case .legendary: return nil
        }
    }
    /// capture_rate 가 이 등급 이상을 뜻하는지 — 전설은 capture_rate 로 판정할 수 없어 항상 false.
    func includes(captureRate: Int) -> Bool {
        guard let ceiling = captureRateCeiling else { return false }
        return captureRate <= ceiling
    }
    static func from(captureRate: Int, isLegendary: Bool, isMythical: Bool) -> Rarity {
        if isLegendary || isMythical { return .legendary }
        if Rarity.rare.includes(captureRate: captureRate) { return .rare }
        if Rarity.uncommon.includes(captureRate: captureRate) { return .uncommon }
        return .common
    }
}

/// 토큰 경제 — 실측 평균(~253M/일) 기준.
/// 성장은 레벨이다(#59): Lv.1당 토큰은 종의 경험치 그룹이 정하고(`ExperienceGroup`), 난이도를 곱하고 반복 보정으로 나눈다.
enum PokemonBalance {
    /// 알 부화 임계 — 이만큼 토큰을 써야 알이 깨진다(즉시 부화 대신 기대감). 초과분은 부화체 성장에 이월.
    static let eggHatchThreshold = 5_000_000
    static let repeatGrowthMultiplier = 2
    /// 부화 직후 레벨과 상한. 상한에 닿은 개체는 경험치를 더 받지 않는다.
    static let hatchLevel = 5
    static let maxLevel = 100

    /// 한 레벨에 필요한 토큰 — 그룹 기본값 × 난이도 ÷ 반복 보정, 반올림, 최소 1.
    static func tokensPerLevel(group: ExperienceGroup, difficulty: Double = defaultDifficulty,
                               growthMultiplier: Int = 1) -> Int {
        let tokens = Double(group.tokensPerLevel) * clampDifficulty(difficulty) / Double(max(1, growthMultiplier))
        return max(1, Int(tokens.rounded()))
    }

    /// 받은 누적 토큰으로 정해지는 레벨: min(100, 5 + ⌊누적 ÷ Lv.1당 토큰⌋).
    static func level(cumulative: Int, group: ExperienceGroup, difficulty: Double = defaultDifficulty,
                      growthMultiplier: Int = 1) -> Int {
        let perLevel = tokensPerLevel(group: group, difficulty: difficulty, growthMultiplier: growthMultiplier)
        return min(maxLevel, max(hatchLevel, hatchLevel + max(0, cumulative) / perLevel))
    }

    /// 그 레벨이 시작되는 누적 토큰(`level` 의 역).
    static func cumulativeAtStart(of level: Int, group: ExperienceGroup, difficulty: Double = defaultDifficulty,
                                  growthMultiplier: Int = 1) -> Int {
        let perLevel = tokensPerLevel(group: group, difficulty: difficulty, growthMultiplier: growthMultiplier)
        return (min(maxLevel, max(hatchLevel, level)) - hatchLevel) * perLevel
    }

    // MARK: 난이도 배율 (설정 슬라이더)

    /// 사용자 조절 배율의 허용 범위. 1 미만이면 기본보다 빠르고·싸며, 1 초과면 느리고·비싸다.
    static let difficultyRange: ClosedRange<Double> = 0.1...2.0
    /// 기본값 — 이 값에서 모든 밸런스가 위 상수표 그대로다(기존 동작과 동일).
    static let defaultDifficulty: Double = 1.0

    /// 저장값을 허용 범위로 조인다. UserDefaults 는 `defaults write` 로 외부에서 쓸 수 있어
    /// 0·음수·NaN 이 실제로 들어올 수 있고, 배율 0 은 임계 0(진행률 0 나눗셈·퇴화한 진화 루프)이 된다.
    static func clampDifficulty(_ value: Double) -> Double {
        guard value.isFinite else { return defaultDifficulty }
        return min(max(value, difficultyRange.lowerBound), difficultyRange.upperBound)
    }

    /// 기본값 × 난이도 — 알 임계·가격 공통. **상수표 자체는 스케일하지 않는다**: 소비 지점에서만 곱해
    /// 성장 배율과 상점 배율을 서로 독립으로 유지한다.
    static func scaled(_ base: Int, by difficulty: Double) -> Int {
        Int((Double(base) * clampDifficulty(difficulty)).rounded())
    }

    // MARK: 슬라이더 위치 ↔ 배율 (로그 매핑)
    // 같은 비율의 변화가 같은 거리를 차지한다. 기본값은 트랙의 ±1%에서 스냅한다.
    private static let defaultSnapWidth = 0.01

    /// 슬라이더 위치(0…1) → 배율.
    static func difficulty(atPosition position: Double) -> Double {
        let lo = difficultyRange.lowerBound, hi = difficultyRange.upperBound
        let p = min(max(position, 0), 1)
        if abs(p - difficultyPosition(defaultDifficulty)) < defaultSnapWidth { return defaultDifficulty }
        return snapDifficulty(lo * pow(hi / lo, p))
    }

    /// 배율 → 슬라이더 위치(0…1).
    static func difficultyPosition(_ value: Double) -> Double {
        let lo = difficultyRange.lowerBound, hi = difficultyRange.upperBound
        return log(clampDifficulty(value) / lo) / log(hi / lo)
    }

    /// 로그 슬라이더에서 나온 값을 유효숫자 2자리로 정리한다 — 없으면 1.0473 같은 값이 그대로 표시된다.
    /// 기본값 되돌리기는 여기가 아니라 `difficulty(atPosition:)` 의 위치 스냅이 담당한다.
    static func snapDifficulty(_ value: Double) -> Double {
        guard value > 0 else { return difficultyRange.lowerBound }
        let magnitude = pow(10, (log10(value)).rounded(.down) - 1)
        return ((value / magnitude).rounded() * magnitude)
    }
}

/// 인벤토리 아이템 종류 — 보유형 2종(이로치 부적·학습장치, 각 1회 구매). rawValue 로 CompanionState.inventory 에 저장.
/// 성격민트·이상한사탕은 #61 에서 없앴다 — 세이브에 남은 키는 `LegacyItemRefund` 가 한 번 환불하고 지운다.
enum ItemKind: String, Codable, Sendable, CaseIterable {
    case shinyCharm
    case expShare

    /// PokéAPI 아이템 스프라이트 파일명(.../sprites/items/{name}.png).
    var spriteName: String? { self == .expShare ? "exp-share" : "shiny-charm" }
    /// 스프라이트 로딩 전/미제공/실패 시 폴백 이모지.
    var fallbackEmoji: String { self == .expShare ? "📘" : "✨" }
    /// 상점 판매가(재화 = 사용한 토큰).
    var shopPrice: Int? { self == .expShare ? ExpShare.price : ShinyCharm.price }
}

/// 학습장치(Exp. Share, D40) 밸런스 상수 — 보유형(1회 구매·영구). 켜면 대표가 받는 토큰의 절반을 파티의 나머지가 받는다.
enum ExpShare {
    /// 상점 구매가(난이도 1.0 기준 15억, D56).
    static let price = 1_500_000_000
}

/// #61 이전 세이브에 남은 민트·이상한사탕의 일회성 환불 단가(그때의 상점 기본가, 상점 난이도는 환불 때 곱한다).
/// 인벤토리는 rawValue 문자열 키라 `ItemKind` 에서 케이스가 사라져도 옛 세이브는 그대로 디코드된다.
enum LegacyItemRefund {
    static let mintKey = "mint"
    static let mintPrice = 100_000_000
    static let rareCandyKey = "rareCandy"
    static let rareCandyPrice = 500_000_000
    /// 개수가 손상돼 터무니없이 커도 곱셈이 넘치지 않게 거는 상한.
    static let maxCount = 1_000_000
}

/// 이로치 부적 밸런스 상수 — 보유형(1회 구매·영구, 소비 안 됨).
enum ShinyCharm {
    /// 상점 구매가(D56: 50억). 앞으로의 모든 부화에 적용되는 영구 럭 업그레이드라 프리미엄.
    static let price = 5_000_000_000
    /// 보유 시 이로치 부화 확률 분모 — 1/64 → 1/48 (+33%). 본가 '반짝이 부적'(이로치 확률↑) 오마주.
    /// ×2(1/32)는 과해 절제. 이미 부화한 개체엔 소급 없음(이로치는 부화 순간 확정).
    static let shinyDenominator: UInt64 = 48
}

/// 추가 박스 밸런스 상수(D27·D32). 첫 박스(30칸)는 무료라 `maxBoxes` 는 그것까지 센 총 개수다.
enum ExtraBox {
    static let maxBoxes = 10
    /// 난이도 1.0 기준 가격표(순서대로 10/12.5/20/30/40억, 이후 50억 고정, D56).
    private static let prices = [1_000_000_000, 1_250_000_000, 2_000_000_000, 3_000_000_000, 4_000_000_000]
    private static let capPrice = 5_000_000_000
    /// 지금까지 산 추가 박스 수(`forPurchased`)에 따른 다음 박스의 기본가.
    static func price(forPurchased purchased: Int) -> Int {
        let index = max(0, purchased)
        return index < prices.count ? prices[index] : capPrice
    }
}

/// 새 알(리롤) 밸런스 상수 — 상점 구매 시 현재 포켓몬을 폐기하고 새 알로 되돌린다.
enum FreshEgg {
    /// 상점 구매가(D56: 5억). 마음에 안 드는 부화를 리롤하는 프리미엄(쌓인 토큰의 활용처). 폐기 개체는 졸업이
    /// 아니라 그냥 사라지므로 도감·확률(collectedFinals)에 무영향 — "뽑은 적 없던 것처럼". 새 알은
    /// 처음부터 재인큐베이션(5M) 필요 + 성장(usedAtStage) 소멸이라 스팸/파밍이 자연 억제된다.
    static let price = 500_000_000

    /// 상점에서 파는 알 — 보증 없는 알 하나뿐(D37). `nil` = 등급 보증 없음. 등급 보증 알은 팔지 않는다
    /// (저장된 보증 알은 그대로 부화한다).
    static let shopTiers: [Rarity?] = [nil]

    /// 알의 가격. 등급 보증 알을 팔지 않으므로 항상 `price` — 인자는 호출부(`ShopEntry`·시나리오) 시그니처 유지용.
    static func price(guaranteeing tier: Rarity?) -> Int { price }

    /// 포켓몬(알 제외)을 이만큼 내보낼 때마다 무료 알 1개(D17).
    static let releasesPerFreeEgg = 5
}

/// 상점 표시 한 줄 — 판매 아이템(ItemKind), 알, 추가 박스(즉시 액션이라 ItemKind 가 아님).
/// `egg` 의 연관값은 **보증 등급 하한**(nil = 보증 없는 기존 알).
/// CompanionStore.shopEntries 가 이들을 가격 오름차순으로 병합해 뷰가 단일 목록으로 그린다.
enum ShopEntry: Hashable, Sendable {
    case item(ItemKind)
    case evolutionItem(EvolutionItem)
    case egg(Rarity?)
    case extraBox
    case megaStone(MegaStone)
    case maxSoup
}

/// 한도 창의 분류 — session(≈5h)·weekly(7d). 창 리셋 판정(`isNewEpoch`)의 최소 전진 폭이 다르다.
enum WindowClass: Sendable { case session, weekly }

/// 한도 100% 도달 감지 입력 — 프로바이더 무관 한도 창 1개. (UsageStore.candyEligibleWindows 가 생성)
/// 사탕 보상은 #61 에서 없앴다. 감지는 D24(특수 진화)가 다시 쓰려고 남겼다.
struct CandyWindow: Sendable {
    let key: String          // 안정 식별자(tier 추적) — resets_at 등 휘발 필드는 key 에 넣지 않는다
    let name: String         // 표시용(알림 "왜 받는지")
    let kind: WindowClass    // session · weekly
    let utilization: Double  // 0~100+
    /// 창 epoch (`resets_at` / reset unix). key 는 안정, epoch 가 바뀌면 새 창 → 재무장(#326).
    /// nil 이면 100% 미만 관측으로만 재무장한다(Codex — credits 로 100% 를 넘겨 쓴다).
    let epoch: String?

    init(key: String, name: String, kind: WindowClass, utilization: Double, epoch: String? = nil) {
        self.key = key
        self.name = name
        self.kind = kind
        self.utilization = utilization
        self.epoch = epoch
    }
}

/// 한도 100% 새 도달 1건(순수 판정 결과) — 부수효과와 분리해 테스트 가능하게. 지금은 아무것도 지급하지 않는다.
struct CandyGrant: Equatable, Sendable {
    let windowKey: String
    let windowName: String
}

/// 현재 서비스가 제공하는 움직이는 포켓몬 스프라이트 범위.
/// 전국도감 전 범위(#1~1025)에 움직이는 에셋을 요청한다. GIF 가 없는 번호는 요청 실패 시 정지 스프라이트로 떨어진다.
enum PokemonAssets {
    static let animatedSpeciesIDs = PokedexRegion.nationalRange

    static func hasAnimatedSprite(speciesID: Int) -> Bool {
        animatedSpeciesIDs.contains(speciesID)
    }
}

/// PokéAPI evolution-chain 을 파싱한 트리. 분기(evolves_to 다수)를 children 으로.
struct EvoNode: Codable, Sendable {
    let speciesID: Int
    let children: [EvoNode]

    /// 최장 경로 길이(형태 수). 분기는 보통 같은 깊이라 대표값으로 사용.
    var depth: Int { 1 + (children.map(\.depth).max() ?? 0) }
    func node(withID id: Int) -> EvoNode? {
        if speciesID == id { return self }
        for c in children { if let f = c.node(withID: id) { return f } }
        return nil
    }
    /// 이 노드에서 도달 가능한 모든 최종체 id
    var finalIDs: [Int] {
        children.isEmpty ? [speciesID] : children.flatMap(\.finalIDs)
    }

    /// 서비스에 GIF 에셋이 있는 종만 남긴 진화 트리. 지원하지 않는 종부터 그 하위 체인도 제외한다.
    func keepingAnimatedSprites() -> EvoNode? {
        guard PokemonAssets.hasAnimatedSprite(speciesID: speciesID) else { return nil }
        return EvoNode(speciesID: speciesID, children: children.compactMap { $0.keepingAnimatedSprites() })
    }
}


/// 부화 시 확정되는 라인 정보(트리 + 희귀도 + 다국어 이름).
struct EvoLine: Sendable {
    let baseID: Int
    let tree: EvoNode
    let rarity: Rarity
    /// speciesID → (langCode → name)
    let names: [Int: [String: String]]
    var totalForms: Int { tree.depth }

    init(baseID: Int, tree: EvoNode, rarity: Rarity, names: [Int: [String: String]]) {
        self.baseID = baseID
        self.tree = tree.keepingAnimatedSprites() ?? EvoNode(speciesID: baseID, children: [])
        self.rarity = rarity
        self.names = names
    }

    func localizedName(_ id: Int, _ lang: AppLanguage) -> String {
        lang.resolveName(names[id] ?? [:]) ?? "#\(id)"   // 폴백 순서는 AppLanguage.resolveName 단일 소스
    }
}

/// 성격 — 본가 25종. 부화 시 확정, 능력치 영향 없음(개체 아이덴티티 표시용).
enum PokemonNature: String, Codable, Sendable, CaseIterable {
    case hardy, lonely, brave, adamant, naughty
    case bold, docile, relaxed, impish, lax
    case timid, hasty, serious, jolly, naive
    case modest, mild, quiet, bashful, rash
    case calm, gentle, sassy, careful, quirky

    /// 본가 공식 번역 명칭 (ko/en/ja/es/fr/de).
    /// pt 만 예외 — 본가에 포르투갈어판이 없어 공식 명칭이 없다. "natureza"(여성 명사)에
    /// 맞춘 자체 번역이며 25종이 겹치지 않게 골랐다(`testNatureNamesComplete` 가 중복·공백을 막는다).
    /// ru 도 예외 — 성격 명칭의 공식 러시아어 출처를 찾지 못했다(본가 게임은 러시아어 미지원). 그래서 커뮤니티
    /// 번역(러시아어 Pixelmon 위키의 характеры 표)을 기준으로 "характер"(남성 명사)에 맞춘 남성형이며, 공식 출처가
    /// 확인되면 그쪽으로 바꾼다. 뜻이 어긋난 2종만 고쳤다:
    /// Lax Слабый→Беспечный, Gentle Вежливый→Кроткий.
    func name(_ lang: AppLanguage) -> String {
        let names: (String, String, String, String, String, String, String, String)
        switch self {
        case .hardy:   names = ("노력", "Hardy", "がんばりや", "Fuerte", "Hardi", "Esforçada", "Robust", "Выносливый")
        case .lonely:  names = ("외로움", "Lonely", "さみしがり", "Huraña", "Solo", "Carente", "Solo", "Одинокий")
        case .brave:   names = ("용감", "Brave", "ゆうかん", "Audaz", "Brave", "Corajosa", "Mutig", "Храбрый")
        case .adamant: names = ("고집", "Adamant", "いじっぱり", "Firme", "Rigide", "Teimosa", "Hart", "Непреклонный")
        case .naughty: names = ("개구쟁이", "Naughty", "やんちゃ", "Pícara", "Mauvais", "Levada", "Frech", "Непослушный")
        case .bold:    names = ("대담", "Bold", "ずぶとい", "Osada", "Assuré", "Ousada", "Kühn", "Смелый")
        case .docile:  names = ("온순", "Docile", "すなお", "Dócil", "Docile", "Dócil", "Sanft", "Послушный")
        case .relaxed: names = ("무사태평", "Relaxed", "のんき", "Plácida", "Relax", "Descontraída", "Locker", "Расслабленный")
        case .impish:  names = ("장난꾸러기", "Impish", "わんぱく", "Agitada", "Malin", "Travessa", "Pfiffig", "Проказливый")
        case .lax:     names = ("촐랑", "Lax", "のうてんき", "Floja", "Lâche", "Despreocupada", "Lasch", "Беспечный")
        case .timid:   names = ("겁쟁이", "Timid", "おくびょう", "Miedosa", "Timide", "Medrosa", "Scheu", "Робкий")
        case .hasty:   names = ("성급", "Hasty", "せっかち", "Activa", "Pressé", "Apressada", "Hastig", "Торопливый")
        case .serious: names = ("성실", "Serious", "まじめ", "Seria", "Sérieux", "Séria", "Ernst", "Серьёзный")
        case .jolly:   names = ("명랑", "Jolly", "ようき", "Alegre", "Jovial", "Alegre", "Froh", "Весёлый")
        case .naive:   names = ("천진난만", "Naive", "むじゃき", "Ingenua", "Naïf", "Ingênua", "Naiv", "Наивный")
        case .modest:  names = ("조심", "Modest", "ひかえめ", "Modesta", "Modeste", "Modesta", "Mäßig", "Скромный")
        case .mild:    names = ("의젓", "Mild", "おっとり", "Afable", "Doux", "Meiga", "Mild", "Мягкий")
        case .quiet:   names = ("냉정", "Quiet", "れいせい", "Mansa", "Discret", "Discreta", "Ruhig", "Тихий")
        case .bashful: names = ("수줍음", "Bashful", "てれや", "Tímida", "Pudique", "Tímida", "Zaghaft", "Застенчивый")
        case .rash:    names = ("덜렁", "Rash", "うっかりや", "Alocada", "Foufou", "Impulsiva", "Hitzig", "Опрометчивый")
        case .calm:    names = ("차분", "Calm", "おだやか", "Serena", "Calme", "Calma", "Still", "Спокойный")
        case .gentle:  names = ("얌전", "Gentle", "おとなしい", "Amable", "Gentil", "Gentil", "Zart", "Кроткий")
        case .sassy:   names = ("건방", "Sassy", "なまいき", "Grosera", "Malpoli", "Atrevida", "Forsch", "Нахальный")
        case .careful: names = ("신중", "Careful", "しんちょう", "Cauta", "Prudent", "Cautelosa", "Sacht", "Внимательный")
        case .quirky:  names = ("변덕", "Quirky", "きまぐれ", "Rara", "Bizarre", "Excêntrica", "Kauzig", "Ловкий")
        }
        switch lang { case .ko: return names.0; case .en: return names.1; case .ja: return names.2; case .es: return names.3; case .fr: return names.4; case .pt: return names.5; case .de: return names.6; case .ru: return names.7 }
    }
}

/// 게임 밸런스 — 개체 롤 확률.
enum PokemonOdds {
    /// 색이 다른 포켓몬(shiny) 부화 확률 분모 — 1/64 (본가 1/4096 은 데스크톱 앱 규모에선 평생 못 봄).
    static let shinyDenominator: UInt64 = 64
    /// 메타몽 위장 확률 분모 — common·≥2형태 부화에 한해 1/128 (GO 변장 메타몽 추정 1/50~70보다 귀하게).
    static let dittoDisguiseDenominator: UInt64 = 128
    /// 메타몽 종 id — 위장 리빌 전용(일반 부화 풀에서 제외).
    static let dittoSpeciesID = 132
}

/// Prayers said over an egg, carried onto the individual that hatched from it.
/// Purely cosmetic: no roll (species, rarity, shiny, nature, form, profile) ever reads it.
struct PrayerRecord: Codable, Sendable, Equatable {
    var count: Int
}

/// Who first got an individual (#100, D52): the trainer's device ID and name. Nil on an individual means "I am the original trainer".
struct OriginalTrainer: Codable, Sendable, Equatable {
    var id: String
    var name: String
}

/// 현재 키우는 포켓몬.
struct MonState: Codable, Sendable {
    var baseID: Int
    var pathIDs: [Int]      // 실제 진화 경로(분기 선택 반영)
    var plannedPathIDs: [Int] // 사전에 선택한 전체 진화 경로
    var stageIndex: Int     // pathIDs 내 현재 위치
    /// Legacy (before #59): usage in the current form. Kept so saves keep decoding; growth reads `profile.experienceTokens`.
    var usedAtStage: Int
    var rarity: Rarity
    var totalForms: Int
    var isShiny = false             // 부화 시 확정, 진화해도 유지
    var nature: PokemonNature?      // 부화 시 확정 (구버전 저장은 nil)
    /// Chosen at hatch for the whole line and resolved per species (`PokemonForm.resolved`).
    var form: PokemonForm?
    /// 개체 고유 전투 프로필. 구버전 저장은 nil이며 `CompanionStore`가 한 번만 마이그레이션한다.
    var profile: PokemonProfile?
    var hasGrowthBoost = false
    // 메타몽 위장 — nil=일반. 값=정체 메타몽, 이 종으로 위장 중(위장 구간엔 baseID 와 동일, 리빌 후에도 원 위장체 보존).
    var dittoDisguise: Int?
    var dittoRevealed = false       // 위장 → 리빌(정체 공개) 전환 여부
    /// Prayers said over the egg this individual hatched from. Nil = none (and every pre-prayer save).
    var prayers: PrayerRecord?
    /// When the individual was caught. Set on boxed individuals revived from graduation records.
    var caughtAt: Date?
    /// Per-species localized names of the reached line, carried over from graduation records (see `DexEntry.names`).
    var names: [Int: [String: String]]?
    var namesVersion: Int?
    /// The evolution item this individual holds (#65, D23). Nil = none; an unknown or malformed saved value decodes to nil.
    var heldItem: EvolutionItem?
    /// Friendship with the player, 0...10 (#68). Grows on token days; 6 or more opens the friendship evolutions. Absent = 0.
    var friendship = 0
    /// Five-hour segments this individual used tokens in as the representative (#70, Stantler), and the key of the last one counted.
    var usageSegments = 0
    var usageSegmentKey: String?
    /// Five-hour segments with half the limit (or 100M x difficulty tokens without limit info) used as the representative (Primeape).
    var heavySegments = 0
    var heavySegmentKey: String?
    /// Five-hour segments that reached 100% of the limit (200M x difficulty tokens without limit info) as the representative
    /// (#84, Sirfetch'd), the key of the last one counted ("t:<unix>" like `heavySegmentKey`), and the weekly limit hits as the
    /// representative (Runerigus) with the key of the last weekly window counted.
    var fullSegments = 0
    var fullSegmentKey: String?
    var fullWeeks = 0
    var fullWeekKey: String?
    /// Other individuals released while this one was in the party (Basculegion).
    var partyReleases = 0
    /// The Mega / Primal form the individual is in (`MegaEntry.value`), nil = its usual look (#86). Absent in old saves;
    /// an unknown value or one that does not fit its species / look / gender reads as nil (`megaEntry`).
    var mega: String?
    /// The Gigantamax form the individual is in (`GigantamaxEntry.value`), nil = its usual look (#88). Absent in old saves; an
    /// unknown value or one that does not fit its species / look reads as nil (`gmaxEntry`).
    var gmax: String?
    /// The original trainer (#100). Nil = this Mac's player (hatched here, or came back home); set only by a trade.
    var originalTrainer: OriginalTrainer?
    /// Pokérus (#115, D58). Nil = none; absent in old saves, and an out-of-range saved status reads as nil (`PokerusStatus.init(from:)`).
    var pokerus: PokerusStatus?
    /// 화면에 이로치로 보여도 되는가 — 위장 중 메타몽은 리빌 전까지 숨긴다. 표시 경로는 전부 이것만 쓴다.
    var displaysShiny: Bool { isShiny && (dittoDisguise == nil || dittoRevealed) }
    // pathIDs 가 비면(손상된 상태 파일) baseID 로 폴백 — 렌더마다 읽히므로 out-of-bounds 크래시 방지.
    var currentID: Int { pathIDs.isEmpty ? baseID : pathIDs[min(stageIndex, pathIDs.count - 1)] }

    init(baseID: Int, pathIDs: [Int], plannedPathIDs: [Int]? = nil, stageIndex: Int, usedAtStage: Int,
         rarity: Rarity, totalForms: Int, isShiny: Bool = false, nature: PokemonNature? = nil,
         profile: PokemonProfile? = nil, hasGrowthBoost: Bool = false,
         dittoDisguise: Int? = nil, dittoRevealed: Bool = false, form: PokemonForm? = nil,
         prayers: PrayerRecord? = nil) {
        self.baseID = baseID
        self.pathIDs = pathIDs
        if let plannedPathIDs, !plannedPathIDs.isEmpty {
            self.plannedPathIDs = plannedPathIDs
        } else {
            self.plannedPathIDs = pathIDs
        }
        self.stageIndex = stageIndex
        self.usedAtStage = usedAtStage
        self.rarity = rarity
        self.totalForms = totalForms
        self.isShiny = isShiny
        self.nature = nature
        self.profile = profile
        self.hasGrowthBoost = hasGrowthBoost
        self.dittoDisguise = dittoDisguise
        self.dittoRevealed = dittoRevealed
        self.prayers = prayers
        self.form = PokemonForm.resolved(baseID: baseID, form: form)
    }

    // 하위호환 디코딩: 구버전 저장에 없는 부화 속성은 기본값.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        baseID = try c.decode(Int.self, forKey: .baseID)
        pathIDs = try c.decode([Int].self, forKey: .pathIDs)
        // 빈 pathIDs 는 손상 상태 → 디코드 실패시켜 전체 CompanionState 가 기본(알)로 폴백되게 한다.
        guard !pathIDs.isEmpty else {
            throw DecodingError.dataCorruptedError(forKey: .pathIDs, in: c, debugDescription: "empty pathIDs")
        }
        if let savedPlan = try c.decodeIfPresent([Int].self, forKey: .plannedPathIDs), !savedPlan.isEmpty {
            plannedPathIDs = savedPlan
        } else {
            plannedPathIDs = pathIDs
        }
        let decodedStageIndex = try c.decode(Int.self, forKey: .stageIndex)
        stageIndex = min(max(0, decodedStageIndex), pathIDs.count - 1)
        usedAtStage = try c.decode(Int.self, forKey: .usedAtStage)
        rarity = try c.decode(Rarity.self, forKey: .rarity)
        totalForms = try c.decode(Int.self, forKey: .totalForms)
        isShiny = try c.decodeIfPresent(Bool.self, forKey: .isShiny) ?? false
        nature = try c.decodeIfPresent(PokemonNature.self, forKey: .nature)
        // 손상된 신규 프로필 하나 때문에 기존 성장 상태 전체를 잃지 않는다. nil이면 스토어가 재마이그레이션한다.
        profile = (try? c.decodeIfPresent(PokemonProfile.self, forKey: .profile)) ?? nil
        hasGrowthBoost = try c.decodeIfPresent(Bool.self, forKey: .hasGrowthBoost) ?? false
        dittoDisguise = try c.decodeIfPresent(Int.self, forKey: .dittoDisguise)
        dittoRevealed = try c.decodeIfPresent(Bool.self, forKey: .dittoRevealed) ?? false
        prayers = (try? c.decodeIfPresent(PrayerRecord.self, forKey: .prayers)) ?? nil
        caughtAt = (try? c.decodeIfPresent(Date.self, forKey: .caughtAt)) ?? nil
        names = (try? c.decodeIfPresent([Int: [String: String]].self, forKey: .names)) ?? nil
        namesVersion = (try? c.decodeIfPresent(Int.self, forKey: .namesVersion)) ?? nil
        heldItem = c.lenientOptional(EvolutionItem.self, forKey: .heldItem)
        friendship = c.lenient(Int.self, forKey: .friendship, default: 0)   // out-of-range values are clamped by SaveTransfer.sanitized
        usageSegments = c.lenient(Int.self, forKey: .usageSegments, default: 0)   // clamped by SaveTransfer.sanitized
        usageSegmentKey = c.lenientOptional(String.self, forKey: .usageSegmentKey)
        heavySegments = c.lenient(Int.self, forKey: .heavySegments, default: 0)
        heavySegmentKey = c.lenientOptional(String.self, forKey: .heavySegmentKey)
        fullSegments = c.lenient(Int.self, forKey: .fullSegments, default: 0)   // clamped by SaveTransfer.sanitized
        fullSegmentKey = c.lenientOptional(String.self, forKey: .fullSegmentKey)
        fullWeeks = c.lenient(Int.self, forKey: .fullWeeks, default: 0)
        fullWeekKey = c.lenientOptional(String.self, forKey: .fullWeekKey)
        partyReleases = c.lenient(Int.self, forKey: .partyReleases, default: 0)
        mega = c.lenientOptional(String.self, forKey: .mega)
        gmax = c.lenientOptional(String.self, forKey: .gmax)
        originalTrainer = c.lenientOptional(OriginalTrainer.self, forKey: .originalTrainer)
        pokerus = c.lenientOptional(PokerusStatus.self, forKey: .pokerus)
        form = PokemonForm.resolved(baseID: baseID, form: PokemonForm.decoded(from: decoder, keys: "form", "unownForm"))
    }
}

/// 도감 항목 — 라인 전체(초기→최종) 순서 보존.
struct DexEntry: Codable, Sendable, Identifiable {
    /// Version 1 preserves every API language; earlier saves retained only app-supported names.
    static let currentNamesVersion = 1
    var id = UUID().uuidString
    var baseID: Int
    var finalID: Int
    var chainOrder: [Int]   // 초기→최종 종 id
    var rarity: Rarity
    var caughtAt: Date?
    var isShiny = false
    var nature: PokemonNature?
    var form: PokemonForm?
    /// The individual profile at graduation/release. Nil only for pre-profile saves until migration.
    var profile: PokemonProfile?
    /// Prayers said over the egg this individual hatched from. Nil = none (and every pre-prayer save).
    var prayers: PrayerRecord?
    /// The original trainer of the individual (#100). Nil = this Mac's player.
    var originalTrainer: OriginalTrainer?
    /// 진화 체인 각 종의 다국어 이름(speciesID → langCode → name). 졸업 시 로드된 라인에서 저장 →
    /// 도감의 단계별 스프라이트 밑 이름 표시가 네트워크 없이 즉시 + 언어 전환 대응. 구버전 저장분엔
    /// 없어(nil) 뷰가 line fetch 로 조회 후 백필한다.
    var names: [Int: [String: String]]?
    var namesVersion: Int?
    var needsNamesRefresh: Bool {
        namesVersion != Self.currentNamesVersion
            || chainOrder.contains { names?[$0]?.isEmpty != false }
    }
    /// 놓아준 시각 — 알을 새로 사서 육성을 포기한 기록. nil = 졸업분(구버전 저장분 포함).
    ///
    /// 두 기록을 한 배열에 두는 이유: 도감(`dexSpecies`)은 종이 어떻게 확보됐는지와 무관하게
    /// **보유 종**을 접는다. 놓아준 개체를 여기 넣지 않으면 그 종이 도감에서 사라진다 —
    /// 수집 화면이 "쌓이기만 한다"는 약속을 깨는 유일한 경로였다.
    var releasedAt: Date?
    /// 졸업이 아니라 놓아준 기록인가.
    var isReleased: Bool { releasedAt != nil }

    init(id: String = UUID().uuidString,
         baseID: Int, finalID: Int, chainOrder: [Int], rarity: Rarity,
         caughtAt: Date?, isShiny: Bool = false, nature: PokemonNature? = nil,
         profile: PokemonProfile? = nil, names: [Int: [String: String]]? = nil, releasedAt: Date? = nil,
         form: PokemonForm? = nil, prayers: PrayerRecord? = nil) {
        self.id = id
        self.baseID = baseID
        self.finalID = finalID
        self.chainOrder = chainOrder
        self.rarity = rarity
        self.caughtAt = caughtAt
        self.isShiny = isShiny
        self.nature = nature
        self.profile = profile
        self.names = names
        self.namesVersion = chainOrder.allSatisfy { names?[$0]?.isEmpty == false }
            ? Self.currentNamesVersion : nil
        self.releasedAt = releasedAt
        self.prayers = prayers
        self.form = PokemonForm.resolved(baseID: baseID, form: form)
    }

    // 하위호환 디코딩 (MonState 와 동일 이유).
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        baseID = try c.decode(Int.self, forKey: .baseID)
        finalID = try c.decode(Int.self, forKey: .finalID)
        chainOrder = try c.decode([Int].self, forKey: .chainOrder)
        rarity = try c.decode(Rarity.self, forKey: .rarity)
        // An unreadable date must not cost the whole record (it is optional metadata).
        caughtAt = (try? c.decodeIfPresent(Date.self, forKey: .caughtAt)) ?? nil
        isShiny = try c.decodeIfPresent(Bool.self, forKey: .isShiny) ?? false
        nature = try c.decodeIfPresent(PokemonNature.self, forKey: .nature)
        // 프로필만 손상되면 개체 기록은 보존하고 프로필을 다시 생성한다.
        profile = (try? c.decodeIfPresent(PokemonProfile.self, forKey: .profile)) ?? nil
        prayers = (try? c.decodeIfPresent(PrayerRecord.self, forKey: .prayers)) ?? nil
        originalTrainer = c.lenientOptional(OriginalTrainer.self, forKey: .originalTrainer)
        // try? — 구버전(최종체 단일 [String:String]) 형식이 남아 있어도 종별 맵 디코딩 실패 시 nil 로
        // 강등(항목 전체 로드는 유지). 뷰가 line 조회로 백필한다.
        names = (try? c.decodeIfPresent([Int: [String: String]].self, forKey: .names)) ?? nil
        namesVersion = try? c.decodeIfPresent(Int.self, forKey: .namesVersion)
        // 이 필드 이전에 저장된 항목은 전부 졸업분이다 — nil 이 곧 "졸업"이라 마이그레이션이 필요 없다.
        releasedAt = try c.decodeIfPresent(Date.self, forKey: .releasedAt)
        form = PokemonForm.resolved(baseID: baseID, form: PokemonForm.decoded(from: decoder, keys: "form", "unownForm"))
    }
}

/// 배열 항목별 격리 디코딩 래퍼 — 손상된 한 항목이 배열 전체(및 상위 상태) 디코드를 실패시키지 않게.
/// 각 항목을 `try?` 로 감싸므로 실패 항목은 `value == nil` 이 되고 배열 디코드 자체는 성공한다.
struct Lossy<T: Decodable>: Decodable {
    let value: T?
    init(from decoder: Decoder) throws { value = try? decoder.singleValueContainer().decode(T.self) }
}

extension KeyedDecodingContainer {
    /// 관대 디코드 — 키 없음/null/타입 불일치를 모두 기본값으로 흡수한다. 한 필드 손상이 상태 전체
    /// (도감·인벤토리)를 날리지 않게(부분 복원 > 전면 리셋). 최상위가 JSON 객체가 아닌 전면 손상은 여전히 throw.
    func lenient<T: Decodable>(_ type: T.Type, forKey key: Key, default def: T) -> T {
        (try? decode(type, forKey: key)) ?? def
    }
    func lenientOptional<T: Decodable>(_ type: T.Type, forKey key: Key) -> T? {
        try? decode(type, forKey: key)
    }
}

/// 영속 상태(Application Support JSON). 포켓몬 전환 — 이전 커스텀 캐릭터 상태는 폐기(새로 시작).
struct CompanionState: Codable, Sendable {
    // 토큰: 설치 이후만 측정
    var installBaselineSet = false
    var usedSinceInstall = 0
    // 상점에서 쓴 토큰 누적(재화 지출 원장). 쓸 수 있는 재화 = usedSinceInstall − spentTokens (+ refundedTokens).
    // 성장 미터(usedSinceInstall)는 불변 — 구매는 이 값만 올려 잔액을 깎는다(성장 되감김 없음).
    var spentTokens = 0
    // 일회성 환불로 받은 토큰(#61: 없앤 민트·이상한사탕, D39). 쓸 수 있는 재화 = usedSinceInstall − spentTokens + refundedTokens.
    // spentTokens 를 음수로 만들지 않으려고 따로 둔다(신뢰경계가 spentTokens 를 0 이상으로 자른다).
    var refundedTokens = 0
    // Egg state (incubation tokens, tier guarantee, pre-rolled species/form, prayers) lives on each egg
    // slot (`EggState`). `eggUsage`/`eggTier`/`pendingHatchID`/`pendingForm`/`eggPrayers` are accessors
    // for the representative egg (see PartyBox.swift).
    /// 오늘 사용량 적립 기준값 — 프로바이더별로 독립 관리한다.
    ///
    /// `nil`은 aggregate `claimedTodayTokens`만 가지고 있던 구버전 세이브가 아직 첫 유효
    /// snapshot을 기준으로 seed되지 않았다는 뜻이다. 첫 update에서 현재 프로바이더 값을
    /// 기준값으로만 저장하고, 과거 사용량은 소급 지급하지 않는다. 빈 map은 이미 seed된 뒤
    /// 오늘 보고한 프로바이더가 없는 정상 상태와 구분되어야 하므로 `nil`과 별도로 유지한다.
    /// 키는 `UsageProvider.id`를 그대로 사용한다.
    var claimedTodayTokensByProvider: [String: Int]? = nil
    var lastDate = ""
    /// Save structure version. 1 = legacy (one raised individual + graduation records), 2 = party/box.
    /// A legacy file is converted while decoding; `isLegacyJSON` tells the store a backup is due.
    var saveVersion = 2
    /// Up to 6 cells, each an individual or an egg. The representative slot is the one being raised
    /// (`active`); only it receives tokens.
    var party: [PartySlot] = []
    /// Individuals outside the party (graduated ones after conversion).
    var boxes: [Box] = [Box()]
    /// Party slot id (== `profile.instanceID` for an individual) of the representative.
    var representativeID: String?
    // Pokédex registrations that are not owned individuals (released records after conversion).
    // Owned individuals (party + boxes) are read through `registeredEntries`.
    var dex: [DexEntry] = []
    // 소유한 (base,final) 쌍 — 분기 다양성용
    var collectedFinals: Set<String> = []
    /// Mega / Primal varieties (`MegaEntry.pokemonID`) an individual has been in at least once: the Pokédex form picker's mega slots (#86, D47).
    var megaSeen: Set<Int> = []
    /// Gigantamax varieties (`GigantamaxEntry.pokemonID`) an individual has been in at least once: the Pokédex form picker's gmax slots (#88).
    var gmaxSeen: Set<Int> = []
    var language: AppLanguage = .systemDefault   // 신규 설치 = 시스템 로케일
    // 인벤토리 (ItemKind.rawValue → 개수)
    var inventory: [String: Int] = [:]
    // 학습장치 on/off(D40). 보유하지 않으면 무시된다(`CompanionStore.isExpShareEnabled`).
    var expShareEnabled = false
    // 사탕 지급 엣지 상태(창 key → 지급한 tier). ★영속 — notifiedTier(인메모리)와 달리 재시작 무한지급 방지.
    var candyGrantTier: [String: Int] = [:]
    // 창 key → 마지막으로 본 epoch(`resets_at`). util 이 계속 100%여도 epoch 교체로 재무장(#326).
    var candyWindowEpoch: [String: String] = [:]
    // 사탕 지급 첫 실행 시드 완료 — 업데이트 직후 이미 100%였던 창의 소급 지급 차단.
    var candyFeatureSeeded = false
    // 세대(지역) 도감 완성 알림을 이미 보낸 배지 키. 재시작마다 다시 알리지 않게 영속.
    var notifiedDexCompletions: Set<String> = []
    // 완성 추적 첫 실행 시드 완료 — 기능 출시 전 이미 완성한 세대에 알림 폭주를 막는다(candyFeatureSeeded 패턴).
    var dexCompletionsSeeded = false
    // 내보낸 포켓몬 수(알 제외) — 5마리마다 무료 알(D17). 이 필드 이전 세이브는 0부터 센다.
    var releasedMonCount = 0
    // The todayDate on which the day's friendship was granted (#68); nil = never. One grant per day.
    var friendshipDate: String?
    /// The day Pokérus is accumulating ("yyyy-MM-dd") and whether tokens were used on it (#115). Nil / false in old saves.
    var pokerusDate: String?
    var pokerusTokensUsed = false
    /// Individuals released per species at the time of release, eggs excluded (#70, Bisharp). Only releases after this field existed count.
    /// Saved with the species id as a string key.
    var releasedBySpecies: [Int: Int] = [:]
    /// The token fallback five-hour segment (no limit info, #70): when it started and the tokens used in it so far.
    var tokenSegmentStart: Date?
    var tokenSegmentTokens = 0
    /// Tokens used per local calendar day ("yyyy-MM-dd"), the last 7 days only (#84): the weekly-limit fallback without limit info.
    var recentDayTokens: [String: Int] = [:]
    /// The trade this side committed to but has not seen finish (#96, D28). Locks `givenID`; nil is omitted from the save.
    var pendingTrade: PendingTrade?
    /// Ids of the trades this device applied, newest last, at most `PendingTrade.appliedCapacity` (#96): a partner that missed the commit asks about them.
    var appliedTradeIDs: [String] = []

    /// Keys of the v1 structure that no longer exist as stored properties.
    private enum LegacyKeys: String, CodingKey { case active }
    /// Egg fields that sat at the top of the save before eggs became slots (#2 and v1 files).
    private enum TopLevelEggKeys: String, CodingKey { case eggUsage, eggTier, pendingHatchID, eggPrayers }

    init() { normalizeParty() }

    // 하위호환 + 손상 복원 디코딩: 누락 키·타입 불일치·일부 손상 필드를 모두 기본값으로 흡수한다 —
    // 한 필드가 깨져도 상태 전체(도감·인벤토리)를 날리지 않는다(부분 복원). 최상위가 JSON 객체가 아닌
    // 전면 손상만 throw → load() 가 원본을 .corrupt 로 백업하고 fresh 로 시작.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        installBaselineSet = c.lenient(Bool.self, forKey: .installBaselineSet, default: false)
        usedSinceInstall   = c.lenient(Int.self, forKey: .usedSinceInstall, default: 0)
        spentTokens        = c.lenient(Int.self, forKey: .spentTokens, default: 0)
        refundedTokens     = c.lenient(Int.self, forKey: .refundedTokens, default: 0)
        if c.contains(.claimedTodayTokensByProvider) {
            claimedTodayTokensByProvider = c.lenient([String: Int].self,
                                                      forKey: .claimedTodayTokensByProvider,
                                                      default: [:])
        } else {
            // 구버전의 aggregate claimedTodayTokens 키는 의도적으로 읽지 않는다. 프로바이더별
            // 분해가 불가능하므로 다음 CompanionStore.update에서 현재 snapshot을 기준점으로 seed한다.
            claimedTodayTokensByProvider = nil
        }
        lastDate           = c.lenient(String.self, forKey: .lastDate, default: "")
        // 도감은 항목별 격리 — 손상 항목 하나가 도감 전체를 날리지 않게.
        dex                = c.lenient([Lossy<DexEntry>].self, forKey: .dex, default: []).compactMap(\.value)
        // A broken `saveVersion` must not send a v2 file down the legacy path (that would drop party/boxes).
        if c.lenient(Int.self, forKey: .saveVersion, default: 1) >= 2 || c.contains(.party) || c.contains(.boxes) {
            party          = c.lenient([Lossy<PartySlot>].self, forKey: .party, default: []).compactMap(\.value)
            boxes          = c.lenient([Lossy<Box>].self, forKey: .boxes, default: []).compactMap(\.value)
            representativeID = c.lenientOptional(String.self, forKey: .representativeID)
        } else {
            // active 손상(빈 pathIDs 등) → 알로 폴백하되 도감·인벤토리는 보존.
            let legacy = try decoder.container(keyedBy: LegacyKeys.self)
            adoptLegacy(active: legacy.lenientOptional(MonState.self, forKey: .active), records: dex)
        }
        saveVersion = 2
        normalizeParty()
        moveTopLevelEggOntoRepresentative(decoder)
        collectedFinals    = c.lenient(Set<String>.self, forKey: .collectedFinals, default: [])
        megaSeen           = c.lenient(Set<Int>.self, forKey: .megaSeen, default: [])
        gmaxSeen           = c.lenient(Set<Int>.self, forKey: .gmaxSeen, default: [])
        language           = c.lenient(AppLanguage.self, forKey: .language, default: .systemDefault)
        inventory          = c.lenient([String: Int].self, forKey: .inventory, default: [:])
        expShareEnabled    = c.lenient(Bool.self, forKey: .expShareEnabled, default: false)
        candyGrantTier     = c.lenient([String: Int].self, forKey: .candyGrantTier, default: [:])
        candyWindowEpoch   = c.lenient([String: String].self, forKey: .candyWindowEpoch, default: [:])
        candyFeatureSeeded = c.lenient(Bool.self, forKey: .candyFeatureSeeded, default: false)
        notifiedDexCompletions = c.lenient(Set<String>.self, forKey: .notifiedDexCompletions, default: [])
        dexCompletionsSeeded = c.lenient(Bool.self, forKey: .dexCompletionsSeeded, default: false)
        releasedMonCount   = max(0, c.lenient(Int.self, forKey: .releasedMonCount, default: 0))
        friendshipDate     = c.lenientOptional(String.self, forKey: .friendshipDate)
        pokerusDate        = c.lenientOptional(String.self, forKey: .pokerusDate)
        pokerusTokensUsed  = c.lenient(Bool.self, forKey: .pokerusTokensUsed, default: false)
        // One bad entry (a non-numeric key or value) costs only itself.
        releasedBySpecies  = c.lenient([String: Lossy<Int>].self, forKey: .releasedBySpecies, default: [:])
            .reduce(into: [:]) { result, entry in
                if let id = Int(entry.key), let count = entry.value.value { result[id] = count }
            }
        tokenSegmentStart  = c.lenientOptional(Date.self, forKey: .tokenSegmentStart)
        tokenSegmentTokens = c.lenient(Int.self, forKey: .tokenSegmentTokens, default: 0)
        recentDayTokens = c.lenient([String: Int].self, forKey: .recentDayTokens, default: [:])
        pendingTrade = c.lenientOptional(PendingTrade.self, forKey: .pendingTrade)
        appliedTradeIDs = c.lenient([String].self, forKey: .appliedTradeIDs, default: [])
    }

    /// Files from before per-egg state keep the single egg's fields at the top level: move them onto the
    /// representative egg slot when it has no state of its own. A representative individual drops them.
    private mutating func moveTopLevelEggOntoRepresentative(_ decoder: Decoder) {
        guard let index = party.firstIndex(where: { $0.id == representativeID }),
              party[index].egg == EggState(),
              let c = try? decoder.container(keyedBy: TopLevelEggKeys.self) else { return }
        var egg = EggState()
        egg.usage = c.lenient(Int.self, forKey: .eggUsage, default: 0)
        egg.tier = c.lenientOptional(Rarity.self, forKey: .eggTier)
        egg.pendingHatchID = c.lenientOptional(Int.self, forKey: .pendingHatchID)
        egg.pendingForm = PokemonForm.resolved(baseID: egg.pendingHatchID ?? 0,
            form: PokemonForm.decoded(from: decoder, keys: "pendingForm", "pendingUnownForm"))
        egg.prayers = c.lenientOptional(PrayerRecord.self, forKey: .eggPrayers)
        party[index].egg = egg
    }

    /// 졸업 기록 또는 현재 개체가 실제로 도달한 단계에 이 종이 포함되는가.
    /// 도감 전체 표시 모델을 만들지 않고 대표 종 하나만 확인하는 경량 경로다.
    func ownsSpecies(_ speciesID: Int, form: PokemonForm? = nil) -> Bool {
        let form = PokemonForm.resolved(speciesID: speciesID, form: form)
        if dex.contains(where: {
            $0.chainOrder.contains(speciesID)
                && PokemonForm.resolved(speciesID: speciesID, form: $0.form) == form
        }) { return true }
        return ownedMons.contains {
            $0.pathIDs.prefix($0.stageIndex + 1).contains(speciesID)
                && PokemonForm.resolved(speciesID: speciesID, form: $0.form) == form
        }
    }

    func hasCollectedFinal(forBaseID baseID: Int) -> Bool {
        collectedFinals.contains { $0.hasPrefix("\(baseID):") }
    }

    /// Match Pokédex ownership, including the active Pokémon and released catch records.
    /// Normal and shiny individuals of the same form contribute once.
    func collectedForms(speciesID: Int) -> Set<PokemonForm> {
        guard PokemonForm.hasForms(speciesID: speciesID) else { return [] }
        var forms = Set(dex.filter { $0.chainOrder.contains(speciesID) }.compactMap {
            PokemonForm.resolved(speciesID: speciesID, form: $0.form)
        })
        for mon in ownedMons where mon.pathIDs.prefix(mon.stageIndex + 1).contains(speciesID) {
            if let form = PokemonForm.resolved(speciesID: speciesID, form: mon.form) { forms.insert(form) }
        }
        return forms
    }

    /// Hatch roll weights: a form counts as collected once every species of the line that shows it
    /// is owned in it, so a Sandy Burmy that became Mothim still leaves Sandy Wormadam to find.
    func collectedLineForms(baseID: Int) -> Set<PokemonForm> {
        let owned = PokemonForm.formSpecies(baseID: baseID).map { ($0, collectedForms(speciesID: $0)) }
        return Set(PokemonForm.lineForms(baseID: baseID).filter { form in
            owned.allSatisfy { speciesID, forms in
                !PokemonForm.forms(speciesID: speciesID).contains(form) || forms.contains(form)
            }
        })
    }

    /// 보유한 특정 종의 이로치 여부. 졸업 기록과 현재 도달 단계만 훑으며 이름·정렬·희귀도 등
    /// 도감 표시 모델은 계산하지 않는다. 위장 중인 메타몽의 이로치는 리빌 전까지 숨긴다.
    func ownsShinySpecies(_ speciesID: Int, form: PokemonForm? = nil) -> Bool {
        let form = PokemonForm.resolved(speciesID: speciesID, form: form)
        if dex.contains(where: {
            $0.isShiny && $0.chainOrder.contains(speciesID)
                && PokemonForm.resolved(speciesID: speciesID, form: $0.form) == form
        }) { return true }
        return ownedMons.contains {
            $0.displaysShiny && $0.pathIDs.prefix($0.stageIndex + 1).contains(speciesID)
                && PokemonForm.resolved(speciesID: speciesID, form: $0.form) == form
        }
    }

    /// Forget the prayers of the previous egg. Call on every path that starts a new egg (or consumes this one).
    mutating func resetEggPrayers() { eggPrayers = nil }
}

// NOTE: 부화 후보는 더 이상 하드코딩하지 않는다 — CompanionStore.chooseBase() 가
// PokéAPI 전수(1~9세대)를 capture_rate 가중 rejection sampling 으로 선정한다.
