import XCTest
@testable import PokeTokenBar

// MARK: 상점 (재화 = usedSinceInstall − spentTokens, 이로치 부적 구매)

/// 라인 로딩이 필요 없는 상점 테스트용 provider(항상 throw — 지갑/구매는 라인과 무관).
private struct ShopNoProvider: PokeProviding {
    func line(baseSpeciesID: Int) async throws -> EvoLine { throw URLError(.notConnectedToInternet) }
    func baseSpeciesIndex() async throws -> [BaseSpecies] { [] }
    func baseSpecies(id: Int) async throws -> BaseSpecies? { nil }
}

@MainActor
final class ShopTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_700_000_000)

    /// usedSinceInstall/spentTokens 를 직접 지정한 상태 파일을 만들어 로드 — 지갑 잔액을 결정적으로
    /// 세팅(update() 의 delta 적립 경로를 우회). testCannotUseWhileLineUnloaded 와 동일한 JSON 시드 패턴.
    private func store(used: Int, spent: Int = 0, charm: Int = 0,
                       file: String = #filePath) -> CompanionStore {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("shop-\(UUID().uuidString).json")
        let inv = charm > 0 ? ",\"inventory\":{\"shinyCharm\":\(charm)}" : ""
        let json = "{\"installBaselineSet\":true,\"usedSinceInstall\":\(used),\"spentTokens\":\(spent),"
            + "\"lastDate\":\"d\",\"dex\":[],\"collectedFinals\":[]\(inv)}"
        try? json.data(using: .utf8)!.write(to: url)
        return CompanionStore(provider: ShopNoProvider(), clock: { self.now }, fileURL: url, rng: SeededRNG(seed: 1))
    }

    // MARK: 잔액 계산

    func testAvailableEqualsUsedWhenNothingSpent() {
        XCTAssertEqual(store(used: 1_000_000_000).availableTokens, 1_000_000_000)
    }

    func testAvailableSubtractsSpent() {
        XCTAssertEqual(store(used: 1_000_000_000, spent: 300_000_000).availableTokens, 700_000_000)
    }

    /// spent > used(비정상 상태 파일)이어도 음수로 새지 않는다(max 가드).
    func testAvailableNeverNegative() {
        XCTAssertEqual(store(used: 100_000_000, spent: 500_000_000).availableTokens, 0)
    }

    /// 하위호환: spentTokens 키 없는 구버전 저장 → 0 으로 로드(잔액 = used).
    func testDecodesWithoutSpentTokens() throws {
        let json = #"{"installBaselineSet":true,"usedSinceInstall":900,"lastDate":"d","dex":[]}"#
        let s = try JSONDecoder().decode(CompanionState.self, from: Data(json.utf8))
        XCTAssertEqual(s.spentTokens, 0)
        XCTAssertEqual(s.usedSinceInstall, 900)
    }

    func testSpentTokensRoundTrip() throws {
        var st = CompanionState()
        st.usedSinceInstall = 1000
        st.spentTokens = 400
        let round = try JSONDecoder().decode(CompanionState.self, from: JSONEncoder().encode(st))
        XCTAssertEqual(round.spentTokens, 400)
    }

    // MARK: 구매 가능 판정 (경계)

    func testCanBuyAtExactPrice() {
        XCTAssertTrue(store(used: ShinyCharm.price).canBuy(.shinyCharm))
    }

    func testCannotBuyOneBelowPrice() {
        XCTAssertFalse(store(used: ShinyCharm.price - 1).canBuy(.shinyCharm))
    }

    // MARK: 구매 (차감 + 적립 + 영속)

    func testBuyDebitsWalletAndCreditsInventory() {
        let s = store(used: 15_000_000_000)
        XCTAssertTrue(s.buy(.shinyCharm))
        XCTAssertEqual(s.itemCount(.shinyCharm), 1)
        XCTAssertEqual(s.state.spentTokens, ShinyCharm.price)
        XCTAssertEqual(s.availableTokens, 15_000_000_000 - ShinyCharm.price)
        XCTAssertEqual(s.state.usedSinceInstall, 15_000_000_000, "성장 미터(usedSinceInstall)는 불변")
        XCTAssertEqual(s.ownedItems.first?.kind, .shinyCharm)
    }

    /// 잔액 부족이면 no-op — 인벤토리·지출 원장 불변, false 반환.
    func testBuyInsufficientIsNoOp() {
        let s = store(used: 4_000_000_000)
        XCTAssertFalse(s.buy(.shinyCharm))
        XCTAssertEqual(s.itemCount(.shinyCharm), 0)
        XCTAssertEqual(s.state.spentTokens, 0)
    }

    /// 보유형은 1회 구매 — 잔액이 두 개 값이어도 두 번째는 거부되고 지출·개수가 그대로다.
    func testSecondPurchaseOfTheCharmIsRejected() {
        let s = store(used: 3 * ShinyCharm.price)
        XCTAssertTrue(s.buy(.shinyCharm))
        XCTAssertFalse(s.canBuy(.shinyCharm))
        XCTAssertFalse(s.buy(.shinyCharm))
        XCTAssertEqual(s.itemCount(.shinyCharm), 1)
        XCTAssertEqual(s.state.spentTokens, ShinyCharm.price)
    }

    /// [영속] 재시작(같은 파일 재로드) 후 지출·재고가 유지된다.
    func testBuyPersistsAcrossRestart() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("shop-persist-\(UUID().uuidString).json")
        let json = "{\"installBaselineSet\":true,\"usedSinceInstall\":15000000000,\"spentTokens\":0,"
            + "\"lastDate\":\"d\",\"dex\":[],\"collectedFinals\":[]}"
        try? json.data(using: .utf8)!.write(to: url)
        let s1 = CompanionStore(provider: ShopNoProvider(), clock: { self.now }, fileURL: url, rng: SeededRNG(seed: 1))
        XCTAssertTrue(s1.buy(.shinyCharm))

        let s2 = CompanionStore(provider: ShopNoProvider(), clock: { self.now }, fileURL: url, rng: SeededRNG(seed: 1))
        XCTAssertEqual(s2.itemCount(.shinyCharm), 1, "재고 영속")
        XCTAssertEqual(s2.state.spentTokens, ShinyCharm.price, "지출 영속")
        XCTAssertEqual(s2.availableTokens, 15_000_000_000 - ShinyCharm.price)
    }

    // MARK: shopEntries (알 · 부적 · 추가 박스를 하나의 가격 오름차순 목록으로)

    /// 활성 포켓몬이 있어도 같다: 알(1B) < 추가 박스(2B) < 이로치 부적(10B). 가격 상수가 바뀌어도 오름차순 불변식은 유지.
    /// (회귀: 알이 ForEach 밖에서 무조건 맨 아래로 append 돼 더 비싼 부적보다 아래에 놓이던 표시.)
    func testShopEntriesAreSortedByPrice() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("shop-entries-\(UUID().uuidString).json")
        let mon = "{\"baseID\":10,\"pathIDs\":[10],\"stageIndex\":0,\"usedAtStage\":200000000,"
            + "\"rarity\":\"common\",\"totalForms\":3,\"isShiny\":false}"
        let json = "{\"installBaselineSet\":true,\"usedSinceInstall\":5000000000,\"spentTokens\":0,"
            + "\"lastDate\":\"d\",\"active\":\(mon),\"dex\":[],\"collectedFinals\":[]}"
        try? json.data(using: .utf8)!.write(to: url)
        let s = CompanionStore(provider: ShopNoProvider(), clock: { self.now }, fileURL: url, rng: SeededRNG(seed: 1))
        XCTAssertTrue(s.hasActive)
        XCTAssertEqual(s.shopEntries.withoutEvolutionItems, [.egg(nil), .extraBox, .item(.expShare), .item(.shinyCharm)])
        let prices = s.shopEntries.map { s.price(of: $0) }
        XCTAssertEqual(prices, prices.sorted(), "가격 상수가 바뀌어도 오름차순 불변식 유지")
    }

    /// 대표가 알이어도 알 1종은 목록에 남고 살 수 있다 — 알 구매는 칸을 더할 뿐 대표를 바꾸지 않는다.
    func testShopEntriesKeepsEggsVisibleAndBuyableWhenRepresentativeIsAnEgg() {
        let s = store(used: 5_000_000_000)   // active 없음, 잔액은 알 가격 이상
        XCTAssertFalse(s.hasActive)
        XCTAssertEqual(s.shopEntries.withoutEvolutionItems, [.egg(nil), .extraBox, .item(.expShare), .item(.shinyCharm)])
        for tier in FreshEgg.shopTiers {
            XCTAssertTrue(s.shopEntries.contains(.egg(tier)))
            XCTAssertTrue(s.canBuyEgg(tier), "\(tier?.rawValue ?? "기본") 알은 대표가 알이어도 살 수 있다")
        }
        XCTAssertTrue(s.buyEgg(nil))
        XCTAssertEqual(s.availableTokens, 5_000_000_000 - FreshEgg.price)
        XCTAssertEqual(s.state.party.count, 2)
    }

    /// 박스가 늘면 추가 박스의 가격이 올라 목록 안의 자리도 따라 움직인다(10B 에서는 부적과 값이 같고, 값이 같으면 부적이 앞).
    func testExtraBoxMovesDownTheListAsItsPriceRises() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("shop-box-order-\(UUID().uuidString).json")
        let boxes = Array(repeating: "{\"mons\":[],\"eggs\":[]}", count: 7).joined(separator: ",")   // 6 extra boxes bought
        let json = "{\"saveVersion\":2,\"installBaselineSet\":true,\"usedSinceInstall\":0,\"spentTokens\":0,"
            + "\"lastDate\":\"d\",\"boxes\":[\(boxes)],\"dex\":[],\"collectedFinals\":[]}"
        try? json.data(using: .utf8)!.write(to: url)
        let s = CompanionStore(provider: ShopNoProvider(), clock: { self.now }, fileURL: url, rng: SeededRNG(seed: 1))
        XCTAssertEqual(s.extraBoxPrice, 10_000_000_000)
        XCTAssertEqual(s.shopEntries.withoutEvolutionItems, [.egg(nil), .item(.expShare), .item(.shinyCharm), .extraBox])
    }
}

private extension Array where Element == ShopEntry {
    /// The pre-#65 goods: the evolution items (always listed, #65) have their own scenarios.
    var withoutEvolutionItems: [ShopEntry] { filter { switch $0 { case .evolutionItem, .maxSoup: false; default: true } } }
}
