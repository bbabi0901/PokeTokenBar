import XCTest
@testable import PokeTokenBar

// MARK: 새 알 (리롤 — 현재 포켓몬 폐기, 도감·확률 무영향)

private struct FreshEggNoProvider: PokeProviding {
    func line(baseSpeciesID: Int) async throws -> EvoLine { throw URLError(.notConnectedToInternet) }
    func baseSpeciesIndex() async throws -> [BaseSpecies] { [] }
    func baseSpecies(id: Int) async throws -> BaseSpecies? { nil }
}

@MainActor
final class FreshEggTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_700_000_000)

    /// 활성 포켓몬(baseID 10, common 3형태, 성장 200M) + 도감 1개 + 수집기록 1개(1:3) + 지갑.
    /// active=false 면 알(활성 없음) 상태.
    private func store(active: Bool = true, shiny: Bool = false, used: Int = 5_000_000_000,
                       spent: Int = 0) -> CompanionStore {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("egg-\(UUID().uuidString).json")
        let mon = "{\"baseID\":10,\"pathIDs\":[10],\"stageIndex\":0,\"usedAtStage\":200000000,"
            + "\"rarity\":\"common\",\"totalForms\":3,\"isShiny\":\(shiny)}"
        let dex = "{\"baseID\":1,\"finalID\":3,\"chainOrder\":[1,2,3],\"rarity\":\"common\"}"
        let json = "{\"installBaselineSet\":true,\"usedSinceInstall\":\(used),\"spentTokens\":\(spent),"
            + "\"lastDate\":\"d\",\"active\":\(active ? mon : "null"),\"dex\":[\(dex)],\"collectedFinals\":[\"1:3\"]}"
        try? json.data(using: .utf8)!.write(to: url)
        return CompanionStore(provider: FreshEggNoProvider(), clock: { self.now }, fileURL: url, rng: SeededRNG(seed: 7))
    }

    func testPriceIsHalfBillion() { XCTAssertEqual(FreshEgg.price, 500_000_000) }

    /// [핵심] 알 구매 = 알 한 칸 추가: 키우던 개체는 그대로 활성이고, 방출 기록이 생기지 않으며,
    /// 확률 가중(collectedFinals)은 불변이다.
    func testBuyFreshEggAddsAnEggSlotAndKeepsTheActiveMon() {
        let s = store(used: 5_000_000_000, spent: 0)
        let registeredBefore = s.state.registeredEntries.count
        let dexBefore = s.state.dex
        let collectedBefore = s.state.collectedFinals
        XCTAssertTrue(s.hasActive)
        XCTAssertTrue(s.buyFreshEgg())
        XCTAssertEqual(s.state.active?.baseID, 10, "키우던 개체는 그대로 대표")
        XCTAssertFalse(s.isEgg)
        XCTAssertEqual(s.state.party.count, 2)
        XCTAssertEqual(s.state.party[1].egg?.usage, 0, "새 알은 처음부터 인큐베이션")
        XCTAssertNil(s.state.party[1].egg?.pendingHatchID)
        XCTAssertEqual(s.state.dex.count, dexBefore.count, "방출 기록이 생기지 않는다")
        XCTAssertTrue(s.state.dex.filter(\.isReleased).isEmpty)
        XCTAssertEqual(s.state.registeredEntries.count, registeredBefore, "알은 도감에 개체로 세지 않는다")
        XCTAssertEqual(s.state.collectedFinals, collectedBefore, "확률 가중(collectedFinals) 불변")
        XCTAssertEqual(s.state.spentTokens, FreshEgg.price, "지갑에서 1B 차감")
        XCTAssertEqual(s.availableTokens, 5_000_000_000 - FreshEgg.price)
    }

    /// 종은 도감에서 사라지지 않고, 키우는 중 표시도 그대로다(알 구매가 개체를 건드리지 않는다).
    func testSpeciesStaysInTheDexAndKeepsRaisingBadgeAfterBuyingAnEgg() {
        let s = store()
        XCTAssertTrue(s.dexSpecies.contains { $0.id == 10 }, "육성 중엔 도감에 보인다")
        XCTAssertTrue(s.buyFreshEgg())
        XCTAssertTrue(s.dexSpecies.contains { $0.id == 10 })
        XCTAssertTrue(s.dexSpecies.first { $0.id == 10 }?.isRaising ?? false, "여전히 키우는 중")
    }

    /// 대표가 알일 때도 살 수 있다 — 알 칸이 하나 더 생기고 대표 알은 그대로다.
    func testCanBuyAnEggWhileTheRepresentativeIsAnEgg() {
        let s = store(active: false, used: 5_000_000_000)
        XCTAssertFalse(s.hasActive)
        XCTAssertTrue(s.canBuyFreshEgg)
        XCTAssertTrue(s.buyFreshEgg())
        XCTAssertEqual(s.state.party.count, 2)
        XCTAssertTrue(s.isEgg)
        XCTAssertEqual(s.state.spentTokens, FreshEgg.price)
    }

    /// 잔액이 가격 미만이면 불가 — 활성 유지.
    func testCannotRerollWithoutFunds() {
        let s = store(used: 400_000_000)   // 0.5B 미만
        XCTAssertFalse(s.canBuyFreshEgg)
        XCTAssertFalse(s.buyFreshEgg())
        XCTAssertNotNil(s.state.active, "활성 유지")
        XCTAssertEqual(s.state.spentTokens, 0)
    }

    /// 이로치 대표도 알을 사도 그대로다(방출이 없으니 고가치 개체 경고가 필요한 경로도 없다).
    func testBuyingAnEggKeepsAShinyRepresentative() {
        let s = store(shiny: true)
        XCTAssertTrue(s.currentIsShiny)
        XCTAssertTrue(s.buyFreshEgg())
        XCTAssertNotNil(s.state.active)
        XCTAssertTrue(s.currentIsShiny)
    }
}
