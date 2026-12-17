import Observation
import XCTest
@testable import PokeTokenBar

// Limit-100% detection (kept for D24, special evolutions). #61 removed the Rare Candy reward: reaching a limit now
// only records the detection state (`candyGrantTier`, `candyWindowEpoch`, `candyFeatureSeeded`) and grants nothing.

// MARK: 헬퍼 (CompanionTests 의 private 라인 헬퍼와 독립)

private func rcNode(_ id: Int, _ children: [EvoNode] = []) -> EvoNode { EvoNode(speciesID: id, children: children) }
private func rcLine(base: Int, tree: EvoNode, rarity: Rarity = .common) -> EvoLine {
    func ids(_ n: EvoNode) -> [Int] { [n.speciesID] + n.children.flatMap(ids) }
    var names: [Int: [String: String]] = [:]
    for id in ids(tree) { names[id] = ["en": "P\(id)", "ko": "포\(id)", "ja": "ポ\(id)"] }
    return EvoLine(baseID: base, tree: tree, rarity: rarity, names: names)
}
private let rcLinear3 = rcLine(base: 1, tree: rcNode(1, [rcNode(2, [rcNode(3)])]))   // 커먼 3형태: 125M/250M/375M
private let rcNow = Date(timeIntervalSince1970: 1_700_000_000)

private func w(_ key: String, _ kind: WindowClass, _ util: Double, name: String = "T",
               epoch: String? = nil) -> CandyWindow {
    CandyWindow(key: key, name: name, kind: kind, utilization: util, epoch: epoch)
}

// MARK: 순수 판정 (evaluateCandyGrants — 부수효과 분리)

@MainActor
final class CandyGrantEvaluationTests: XCTestCase {
    func testSessionReachingFullIsDetected() {
        var tier: [String: Int] = [:]
        var epochs: [String: String] = [:]
        let grants = CompanionStore.evaluateCandyGrants(
            windows: [w("s", .session, 100)], grantTier: &tier, windowEpoch: &epochs)
        XCTAssertEqual(grants.map(\.windowKey), ["s"])
        XCTAssertEqual(tier["s"], 1)
    }

    func testWeeklyReachingFullIsDetected() {
        var tier: [String: Int] = [:]
        var epochs: [String: String] = [:]
        let grants = CompanionStore.evaluateCandyGrants(
            windows: [w("wk", .weekly, 100)], grantTier: &tier, windowEpoch: &epochs)
        XCTAssertEqual(grants.map(\.windowKey), ["wk"])
    }

    func testBelow100NoGrant() {
        var tier: [String: Int] = [:]
        var epochs: [String: String] = [:]
        let grants = CompanionStore.evaluateCandyGrants(
            windows: [w("s", .session, 99.9)], grantTier: &tier, windowEpoch: &epochs)
        XCTAssertTrue(grants.isEmpty)
        XCTAssertNil(tier["s"])
    }

    /// 같은 tier 유지 중엔 재지급 안 함(80·81·84… 억제의 사탕 버전).
    func testNoDoubleGrantWhileAt100() {
        var tier: [String: Int] = [:]
        var epochs: [String: String] = [:]
        _ = CompanionStore.evaluateCandyGrants(
            windows: [w("s", .session, 100, epoch: "E1")], grantTier: &tier, windowEpoch: &epochs)
        let again = CompanionStore.evaluateCandyGrants(
            windows: [w("s", .session, 100, epoch: "E1")], grantTier: &tier, windowEpoch: &epochs)
        XCTAssertTrue(again.isEmpty, "이미 지급한 창은 재지급 안 함")
    }

    /// 100% 아래로 내려가면 재무장(맵에서 제거) → 다시 채우면 재지급.
    func testRearmAfterDropBelow100() {
        var tier: [String: Int] = [:]
        var epochs: [String: String] = [:]
        _ = CompanionStore.evaluateCandyGrants(
            windows: [w("s", .session, 100)], grantTier: &tier, windowEpoch: &epochs)
        _ = CompanionStore.evaluateCandyGrants(
            windows: [w("s", .session, 40)], grantTier: &tier, windowEpoch: &epochs)
        XCTAssertNil(tier["s"], "경고선 아래 → 제거(재무장)")
        let regrant = CompanionStore.evaluateCandyGrants(
            windows: [w("s", .session, 100)], grantTier: &tier, windowEpoch: &epochs)
        XCTAssertEqual(regrant.map(\.windowKey), ["s"], "리셋 후 다시 채우면 다시 감지")
    }

    /// [#326] 창이 리셋됐는데 앱이 중간 &lt;100% 샘플을 못 보면(슬립·종료) util 은 계속 100%다.
    /// key 는 안정(claude.fiveHour)이라 util-only 재무장은 안 되고, epoch(`resets_at`) 교체로 재무장한다.
    func testRearmWhenWindowEpochAdvancesWhileStillAt100() {
        var tier: [String: Int] = [:]
        var epochs: [String: String] = [:]
        _ = CompanionStore.evaluateCandyGrants(
            windows: [w("claude.fiveHour", .session, 100, epoch: "2026-09-17T10:00:00Z")],
            grantTier: &tier, windowEpoch: &epochs)
        XCTAssertEqual(tier["claude.fiveHour"], 1)

        let grants = CompanionStore.evaluateCandyGrants(
            windows: [w("claude.fiveHour", .session, 100, epoch: "2026-09-17T15:00:00Z")],
            grantTier: &tier, windowEpoch: &epochs)
        XCTAssertEqual(grants.map(\.windowKey), ["claude.fiveHour"], "새 창 epoch + 100% 는 다시 감지(슬립 중 리셋 누락 방지)")
        XCTAssertEqual(epochs["claude.fiveHour"], "2026-09-17T15:00:00Z")
    }

    /// Claude API microsecond variations across polls must NOT trigger candy regranting.
    func testVolatileMicrosecondEpochDoesNotRegrant() {
        var tier: [String: Int] = [:]
        var epochs: [String: String] = [:]
        let initial = CompanionStore.evaluateCandyGrants(
            windows: [w("claude.152146ba.fiveHour", .session, 100, epoch: "2026-09-28T17:10:00.928794+00:00")],
            grantTier: &tier, windowEpoch: &epochs)
        XCTAssertEqual(initial.map(\.windowKey), ["claude.152146ba.fiveHour"], "Initial 100% is detected")

        let nextPoll = CompanionStore.evaluateCandyGrants(
            windows: [w("claude.152146ba.fiveHour", .session, 100, epoch: "2026-09-28T17:10:00.935515+00:00")],
            grantTier: &tier, windowEpoch: &epochs)
        XCTAssertTrue(nextPoll.isEmpty, "Microsecond timestamp variance must not regrant candy")
        XCTAssertEqual(tier["claude.152146ba.fiveHour"], 1)
    }

    /// Codex server-side ±1s timestamp jitter must NOT trigger candy regranting.
    func testCodexJitterEpochDoesNotRegrant() {
        var tier: [String: Int] = [:]
        var epochs: [String: String] = [:]
        let initial = CompanionStore.evaluateCandyGrants(
            windows: [w("codex.codex.primary", .session, 100, epoch: "1790613843")],
            grantTier: &tier, windowEpoch: &epochs)
        XCTAssertEqual(initial.map(\.windowKey), ["codex.codex.primary"], "Initial 100% is detected")

        let nextPollJitterForward = CompanionStore.evaluateCandyGrants(
            windows: [w("codex.codex.primary", .session, 100, epoch: "1790613844")],
            grantTier: &tier, windowEpoch: &epochs)
        XCTAssertTrue(nextPollJitterForward.isEmpty, "+1s timestamp jitter must not regrant candy")

        let nextPollJitterBack = CompanionStore.evaluateCandyGrants(
            windows: [w("codex.codex.primary", .session, 100, epoch: "1790613843")],
            grantTier: &tier, windowEpoch: &epochs)
        XCTAssertTrue(nextPollJitterBack.isEmpty, "Jitter back to original must not regrant candy")
        XCTAssertEqual(tier["codex.codex.primary"], 1)
    }

    /// Rolling window minor drift (1-2 minutes) must NOT trigger candy regranting.
    func testRollingWindowMinorDriftDoesNotRegrant() {
        var tier: [String: Int] = [:]
        var epochs: [String: String] = [:]
        _ = CompanionStore.evaluateCandyGrants(
            windows: [w("antigravity.3p.5h", .session, 100, epoch: "2026-09-28T19:10:12Z")],
            grantTier: &tier, windowEpoch: &epochs)
        XCTAssertEqual(tier["antigravity.3p.5h"], 1)

        let drift1Min = CompanionStore.evaluateCandyGrants(
            windows: [w("antigravity.3p.5h", .session, 100, epoch: "2026-09-28T19:11:12Z")],
            grantTier: &tier, windowEpoch: &epochs)
        XCTAssertTrue(drift1Min.isEmpty, "1-minute rolling drift must not regrant candy")

        let drift5Min = CompanionStore.evaluateCandyGrants(
            windows: [w("antigravity.3p.5h", .session, 100, epoch: "2026-09-28T19:15:12Z")],
            grantTier: &tier, windowEpoch: &epochs)
        XCTAssertTrue(drift5Min.isEmpty, "5-minute rolling drift must not regrant candy")
    }

    /// Full session window advancement (e.g. 5h) while still at 100% regrants candy.
    func testSessionFullResetWhileStillAt100Regrants() {
        var tier: [String: Int] = [:]
        var epochs: [String: String] = [:]
        _ = CompanionStore.evaluateCandyGrants(
            windows: [w("codex.codex.primary", .session, 100, epoch: "1790613843")],
            grantTier: &tier, windowEpoch: &epochs)

        // 5 hours later = +18000s
        let nextSession = CompanionStore.evaluateCandyGrants(
            windows: [w("codex.codex.primary", .session, 100, epoch: "1790631843")],
            grantTier: &tier, windowEpoch: &epochs)
        XCTAssertEqual(nextSession.map(\.windowKey), ["codex.codex.primary"], "5h advancement is detected again")
        XCTAssertEqual(epochs["codex.codex.primary"], "1790631843")
    }

    /// Full weekly window advancement (7d) while still at 100% regrants weekly candy grant.
    func testWeeklyFullResetWhileStillAt100Regrants() {
        var tier: [String: Int] = [:]
        var epochs: [String: String] = [:]
        _ = CompanionStore.evaluateCandyGrants(
            windows: [w("claude.sevenDay", .weekly, 100, epoch: "2026-09-20T00:00:00Z")],
            grantTier: &tier, windowEpoch: &epochs)

        // 7 days later
        let nextWeek = CompanionStore.evaluateCandyGrants(
            windows: [w("claude.sevenDay", .weekly, 100, epoch: "2026-09-27T00:00:00Z")],
            grantTier: &tier, windowEpoch: &epochs)
        XCTAssertEqual(nextWeek.map(\.windowKey), ["claude.sevenDay"], "7d advancement is detected again")
        XCTAssertEqual(epochs["claude.sevenDay"], "2026-09-27T00:00:00Z")
    }

    /// epoch 를 처음 알게 된 것만으로 재지급하지 않는다(구세이브 → 신규 필드 도입 시 폭탄 방지).
    func testLearningEpochForFirstTimeDoesNotRegrant() {
        var tier: [String: Int] = ["claude.fiveHour": 1]
        var epochs: [String: String] = [:]
        let grants = CompanionStore.evaluateCandyGrants(
            windows: [w("claude.fiveHour", .session, 100, epoch: "E1")],
            grantTier: &tier, windowEpoch: &epochs)
        XCTAssertTrue(grants.isEmpty, "nil→E1 은 재무장이 아니라 epoch 기록만")
        XCTAssertEqual(epochs["claude.fiveHour"], "E1")
        XCTAssertEqual(tier["claude.fiveHour"], 1)
    }

    /// 세션+주간+미달 혼합 — 100% 에 닿은 두 창만 담긴다, 미달 창은 무시.
    func testMixedWindows() {
        var tier: [String: Int] = [:]
        var epochs: [String: String] = [:]
        let grants = CompanionStore.evaluateCandyGrants(windows: [
            w("claude.fiveHour", .session, 100),
            w("claude.sevenDay", .weekly, 100),
            w("codex.codex.primary", .session, 50),
        ], grantTier: &tier, windowEpoch: &epochs)
        XCTAssertEqual(grants.map(\.windowKey), ["claude.fiveHour", "claude.sevenDay"])
    }

    /// 감지 결과는 발화 창 이름을 담는다.
    func testGrantCarriesWindowName() {
        var tier: [String: Int] = [:]
        var epochs: [String: String] = [:]
        let grants = CompanionStore.evaluateCandyGrants(
            windows: [w("claude.fiveHour", .session, 100, name: "Claude 5시간 세션")],
            grantTier: &tier, windowEpoch: &epochs)
        XCTAssertEqual(grants.first?.windowName, "Claude 5시간 세션")
    }

    /// Codex-style windows carry no epoch: staying at 100% never fires again, only a sample below 100% re-arms.
    func testWindowWithoutEpochRearmsOnlyAfterADipBelow100() {
        var tier: [String: Int] = [:]
        var epochs: [String: String] = [:]
        let first = CompanionStore.evaluateCandyGrants(
            windows: [w("codex.codex.primary", .session, 100)], grantTier: &tier, windowEpoch: &epochs)
        let again = CompanionStore.evaluateCandyGrants(
            windows: [w("codex.codex.primary", .session, 100)], grantTier: &tier, windowEpoch: &epochs)
        XCTAssertEqual(first.map(\.windowKey), ["codex.codex.primary"])
        XCTAssertTrue(again.isEmpty)
        _ = CompanionStore.evaluateCandyGrants(
            windows: [w("codex.codex.primary", .session, 99)], grantTier: &tier, windowEpoch: &epochs)
        let afterDip = CompanionStore.evaluateCandyGrants(
            windows: [w("codex.codex.primary", .session, 100)], grantTier: &tier, windowEpoch: &epochs)
        XCTAssertEqual(afterDip.map(\.windowKey), ["codex.codex.primary"])
        XCTAssertTrue(epochs.isEmpty)
    }

    /// Codex 창 분류 — ≤24h=세션, 초과=주간, 미상=세션.
    func testCodexWindowClassification() {
        XCTAssertEqual(UsageStore.windowClass(minutes: 300), .session)     // 5h
        XCTAssertEqual(UsageStore.windowClass(minutes: 1440), .session)    // 24h 경계
        XCTAssertEqual(UsageStore.windowClass(minutes: 10_080), .weekly)   // 7d
        XCTAssertEqual(UsageStore.windowClass(minutes: nil), .session)
    }
}

// MARK: 하위호환 디코딩

final class InventoryDecodeTests: XCTestCase {
    /// 구버전 저장(인벤토리 키 없음)도 깨지지 않고 기본값으로 로드.
    func testDecodesWithoutInventoryFields() throws {
        let json = #"{"installBaselineSet":true,"usedSinceInstall":5,"lastDate":"d","dex":[],"language":"ko"}"#
        let s = try JSONDecoder().decode(CompanionState.self, from: Data(json.utf8))
        XCTAssertEqual(s.inventory, [:])
        XCTAssertEqual(s.candyGrantTier, [:])
        XCTAssertFalse(s.candyFeatureSeeded)
        XCTAssertEqual(s.releasedMonCount, 0, "a save from before the free-egg counter starts at 0")
    }

    /// Mints and rare candies are gone from `ItemKind`; the inventory is keyed by raw strings so an old save still decodes.
    func testOldSaveWithRemovedItemKeysStillDecodes() throws {
        let json = #"{"installBaselineSet":true,"usedSinceInstall":5,"inventory":{"mint":2,"rareCandy":3,"shinyCharm":1}}"#
        let s = try JSONDecoder().decode(CompanionState.self, from: Data(json.utf8))
        XCTAssertEqual(s.inventory, ["mint": 2, "rareCandy": 3, "shinyCharm": 1])
    }

    func testInventoryRoundTrip() throws {
        var st = CompanionState()
        st.inventory = ["shinyCharm": 1]
        st.candyGrantTier = ["claude.fiveHour": 1]
        st.candyFeatureSeeded = true
        let round = try JSONDecoder().decode(CompanionState.self, from: JSONEncoder().encode(st))
        XCTAssertEqual(round.inventory, ["shinyCharm": 1])
        XCTAssertEqual(round.candyGrantTier, ["claude.fiveHour": 1])
        XCTAssertTrue(round.candyFeatureSeeded)
    }
}

// MARK: 감지 (grantCandies — 시드·영속, 보상 없음)

@MainActor
final class LimitDetectionStoreTests: XCTestCase {
    private func store(_ line: EvoLine, seed: UInt64 = 7) -> CompanionStore {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("rc-\(UUID().uuidString).json")
        return CompanionStore(provider: StubProvider(value: line), clock: { rcNow }, fileURL: url, rng: SeededRNG(seed: seed))
    }

    /// [#326] 시드 후 util 이 계속 100%여도 창 epoch 가 바뀌면 새 epoch 를 기록한다(보상은 없다).
    func testNewEpochAtFullIsRecordedAndNothingIsGranted() {
        let s = store(rcLinear3)
        s.grantCandies(from: [w("claude.fiveHour", .session, 100, epoch: "E1")], limitsReady: true)  // 시드
        XCTAssertTrue(s.state.inventory.isEmpty)
        s.grantCandies(from: [w("claude.fiveHour", .session, 100, epoch: "E2")], limitsReady: true)
        XCTAssertTrue(s.state.inventory.isEmpty, "no candy at a new epoch either")
        XCTAssertEqual(s.state.candyWindowEpoch["claude.fiveHour"], "E2")
        XCTAssertEqual(s.state.candyGrantTier["claude.fiveHour"], 1)
    }

    // MARK: 감지

    /// 첫 실행: 이미 100%인 창은 소급 지급 안 하고 tier 시드만(candyFeatureSeeded=true).
    func testFirstRunSeedsWithoutGranting() {
        let s = store(rcLinear3)
        s.grantCandies(from: [w("claude.fiveHour", .session, 100)], limitsReady: true)
        XCTAssertTrue(s.state.inventory.isEmpty)
        XCTAssertTrue(s.state.candyFeatureSeeded)
        XCTAssertEqual(s.state.candyGrantTier["claude.fiveHour"], 1, "tier 시드됨")
    }

    /// 한도 미로딩(limitsReady=false)이면 시드조차 하지 않는다(다음 refresh 재시도).
    func testNoSeedWhenLimitsNotReady() {
        let s = store(rcLinear3)
        s.grantCandies(from: [w("claude.fiveHour", .session, 100)], limitsReady: false)
        XCTAssertFalse(s.state.candyFeatureSeeded)
        XCTAssertTrue(s.state.candyGrantTier.isEmpty)
    }

    /// 시드 후 새 창이 100%를 새로 넘으면 감지 상태만 남고 아무것도 주지 않는다(세션·주간 모두).
    func testReachingTheLimitAfterSeedRecordsTheTierAndGrantsNothing() {
        let s = store(rcLinear3)
        s.grantCandies(from: [], limitsReady: true)   // 시드
        s.grantCandies(from: [w("claude.fiveHour", .session, 100), w("claude.sevenDay", .weekly, 100)], limitsReady: true)
        XCTAssertEqual(s.state.candyGrantTier, ["claude.fiveHour": 1, "claude.sevenDay": 1])
        XCTAssertTrue(s.state.inventory.isEmpty)
        XCTAssertNil(s.latestEvent, "no candy notification")
    }

    /// [핵심 회귀] 감지 tier 는 영속 — 재시작(같은 파일 재로드) 후에도 남아 같은 100% 창이 새 도달로 오인되지 않는다(D24).
    func testGrantTierPersistsAcrossRestart() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("rc-persist-\(UUID().uuidString).json")
        let s1 = CompanionStore(provider: StubProvider(value: rcLinear3), clock: { rcNow }, fileURL: url, rng: SeededRNG(seed: 1))
        s1.grantCandies(from: [], limitsReady: true)                                        // 시드
        s1.grantCandies(from: [w("claude.fiveHour", .session, 100)], limitsReady: true)     // 도달
        XCTAssertEqual(s1.state.candyGrantTier["claude.fiveHour"], 1)

        // 재시작: 같은 파일 로드
        let s2 = CompanionStore(provider: StubProvider(value: rcLinear3), clock: { rcNow }, fileURL: url, rng: SeededRNG(seed: 1))
        XCTAssertEqual(s2.state.candyGrantTier["claude.fiveHour"], 1, "tier 영속")
        XCTAssertTrue(s2.state.inventory.isEmpty)
    }

    /// [회귀] 재무장(100%→아래로)으로 grantTier 에서 제거된 것이 영속돼야 재시작 후 감지 누락이 없다.
    /// 재무장만 발생한 경우에도 save() 돼야 한다(과거: grants 비면 save 스킵 → stale tier 잔존).
    func testRearmPersistsAcrossRestart() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("rc-rearm-\(UUID().uuidString).json")
        let s1 = CompanionStore(provider: StubProvider(value: rcLinear3), clock: { rcNow }, fileURL: url, rng: SeededRNG(seed: 1))
        s1.grantCandies(from: [], limitsReady: true)                                      // 시드
        s1.grantCandies(from: [w("claude.fiveHour", .session, 100)], limitsReady: true)   // 도달 (tier=1)
        XCTAssertEqual(s1.state.candyGrantTier["claude.fiveHour"], 1)
        s1.grantCandies(from: [w("claude.fiveHour", .session, 40)], limitsReady: true)    // 재무장(제거)
        XCTAssertNil(s1.state.candyGrantTier["claude.fiveHour"])

        // 재시작: 재무장이 영속됐어야 함
        let s2 = CompanionStore(provider: StubProvider(value: rcLinear3), clock: { rcNow }, fileURL: url, rng: SeededRNG(seed: 1))
        XCTAssertNil(s2.state.candyGrantTier["claude.fiveHour"], "재무장이 영속돼야 함")
        // 다시 100% → 다시 감지
        s2.grantCandies(from: [w("claude.fiveHour", .session, 100)], limitsReady: true)
        XCTAssertEqual(s2.state.candyGrantTier["claude.fiveHour"], 1, "재무장 후 재도달은 다시 감지돼야 함(누락 회귀 방지)")
    }

}

// MARK: 감지 통합 (UsageStore 한도 → candyEligibleWindows → grantCandies)
// "한도 100% 도달 감지" — 수동으로 열기 힘든 경로를 주입 한도로 결정적 검증.

private struct RCFakeClaude: ClaudeLimitsProviding {
    var status: LimitStatus?
    func fetch(allowKeychainPrompt: Bool) async throws -> LimitStatus {
        guard let status else { throw LimitsError.keychainInteractionNotAllowed }
        return status
    }
}
private struct RCFakeCodex: CodexLimitsProviding {
    var status: CodexRateLimitStatus?
    func fetch() async throws -> CodexRateLimitStatus? { status }
}
private struct RCFakeAntigravity: AntigravityLimitsProviding {
    var status: AntigravityRateLimitStatus?
    func fetch(allowKeychainPrompt: Bool) async throws -> AntigravityRateLimitStatus {
        guard let status else { throw LimitsError.keychainInteractionNotAllowed }
        return status
    }
}
private final class RCFakeStatus: ProviderStatusProviding, @unchecked Sendable {
    func fetch() async -> [String: ProviderStatus] { [:] }
}
private final class RCFakeProvider: UsageProvider, @unchecked Sendable {
    let id: String
    let displayName: String
    nonisolated(unsafe) var daily: DailyUsage?
    init(id: String, displayName: String, daily: DailyUsage?) {
        self.id = id; self.displayName = displayName; self.daily = daily
    }
    func fetchDaily() async throws -> DailyUsage? { daily }
    func fetchEnrichment() async -> ProviderEnrichment { ProviderEnrichment() }
}
private func rcDaily(_ tokens: Int) -> DailyUsage {
    DailyUsage(date: LocalUsageReader.todayKey(), inputTokens: 0, outputTokens: 0,
               cacheCreationTokens: 0, cacheReadTokens: 0, totalTokens: tokens, totalCost: 0)
}
private func rcClaude(fiveHour: Double? = nil, sevenDay: Double? = nil,
                      opus: Double? = nil, sonnet: Double? = nil) -> LimitStatus {
    var parts: [String] = []
    if let fiveHour { parts.append("\"five_hour\":{\"utilization\":\(fiveHour)}") }
    if let sevenDay { parts.append("\"seven_day\":{\"utilization\":\(sevenDay)}") }
    if let opus { parts.append("\"seven_day_opus\":{\"utilization\":\(opus)}") }
    if let sonnet { parts.append("\"seven_day_sonnet\":{\"utilization\":\(sonnet)}") }
    return try! JSONDecoder().decode(LimitStatus.self, from: Data("{\(parts.joined(separator: ","))}".utf8))
}
private func rcCodex(primary: Int? = nil, secondary: Int? = nil, individual: Int? = nil) -> CodexRateLimitStatus {
    func win(_ p: Int, _ mins: Int) -> String { "{\"usedPercent\":\(p),\"windowDurationMins\":\(mins)}" }
    var parts: [String] = []
    if let primary { parts.append("\"primary\":\(win(primary, 300))") }
    if let secondary { parts.append("\"secondary\":\(win(secondary, 10080))") }
    if let individual {
        parts.append("\"individualLimit\":{\"limit\":\"$10\",\"remainingPercent\":\(100 - individual),\"resetsAt\":9999999999,\"used\":\"$1\"}")
    }
    return try! JSONDecoder().decode(CodexRateLimitStatus.self, from: Data("{\"rateLimits\":{\(parts.joined(separator: ","))}}".utf8))
}

/// app-server account/rateLimits/read wire format, with reset values observed in local rollouts.
/// A weekly primary with no secondary is also a real Codex response, not necessarily a 5h window.
private func rcCodexCredits(utilization: Int = 100, reset: Int = 1_792_199_349,
                           balance: String = "100.0000", weeklyPrimary: Bool = false) throws -> CodexRateLimitStatus {
    let primaryMinutes = weeklyPrimary ? 10_080 : 300
    let secondary = weeklyPrimary ? "null" :
        "{\"usedPercent\":\(utilization),\"windowDurationMins\":10080,\"resetsAt\":\(reset)}"
    let json = """
    {"rateLimits":{"limitId":"codex","limitName":null,
      "primary":{"usedPercent":\(utilization),"windowDurationMins":\(primaryMinutes),"resetsAt":\(reset)},
      "secondary":\(secondary),"credits":{"balance":"\(balance)","hasCredits":true,"unlimited":false},
      "individualLimit":null,"planType":"pro","rateLimitReachedType":null}}
    """
    return try JSONDecoder().decode(CodexRateLimitStatus.self, from: Data(json.utf8))
}

@MainActor
final class LimitDetectionIntegrationTests: XCTestCase {
    // nonisolated(unsafe): sync setUp/tearDown 은 릴리스 Swift 에서 nonisolated → main-actor 프로퍼티
    // 접근이 컴파일 에러. XCTest 인스턴스별 직렬 실행이라 데이터 레이스 없음. (UsageStoreTests 와 동일)
    nonisolated(unsafe) private var defaults: UserDefaults!
    nonisolated(unsafe) private var suiteName: String!
    override func setUp() {
        super.setUp()
        suiteName = "rc-int-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }
    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        super.tearDown()
    }

    private func usage(claude: LimitStatus? = nil, codex: CodexRateLimitStatus? = nil,
                       antigravity: AntigravityRateLimitStatus? = nil,
                       providers: [any UsageProvider]? = nil) -> UsageStore {
        UsageStore(
            providers: providers ?? [RCFakeProvider(id: "claude_code", displayName: "Claude Code", daily: rcDaily(1_000))],
            claudeLimitsProvider: RCFakeClaude(status: claude),
            codexLimitsProvider: RCFakeCodex(status: codex),
            antigravityLimitsProvider: RCFakeAntigravity(status: antigravity),
            statusProvider: RCFakeStatus(),
            autoRefresh: false, defaults: defaults)
    }
    private func companion(fileURL: URL? = nil) -> CompanionStore {
        let url = fileURL ?? FileManager.default.temporaryDirectory.appendingPathComponent("rc-int-\(UUID().uuidString).json")
        return CompanionStore(provider: StubProvider(value: rcLinear3), clock: { rcNow }, fileURL: url,
                              rng: SeededRNG(seed: 7), defaults: defaults)
    }

    private func pollCodex(_ status: CodexRateLimitStatus?, companion: CompanionStore) async {
        let store = usage(codex: status,
                          providers: [RCFakeProvider(id: "codex", displayName: "Codex", daily: rcDaily(1_000))])
        await store.refresh(scheduleEmptyRetry: false)
        companion.grantCandies(from: store.candyEligibleWindows, limitsReady: store.limitsReady)
    }

    /// Codex windows carry no reset epoch even when app-server sends `resetsAt`, so only a sub-100%
    /// sample rearms them.
    func testEligibleWindowsCodexOmitsResetEpoch() async throws {
        let store = usage(codex: try rcCodexCredits(),
                          providers: [RCFakeProvider(id: "codex", displayName: "Codex", daily: rcDaily(1_000))])
        await store.refresh(scheduleEmptyRetry: false)
        let codex = store.candyEligibleWindows.filter { $0.key.hasPrefix("codex.") }
        XCTAssertEqual(codex.map(\.key), ["codex.codex.primary", "codex.codex.secondary"])
        XCTAssertTrue(codex.allSatisfy { $0.epoch == nil })
    }

    func testCodexCreditsFirstRunSeedsFullWindowsWithoutRetroactiveGrant() async throws {
        let c = companion()
        await pollCodex(try rcCodexCredits(), companion: c)
        XCTAssertTrue(c.state.candyFeatureSeeded)
        XCTAssertEqual(c.state.candyGrantTier["codex.codex.primary"], 1)
        XCTAssertEqual(c.state.candyGrantTier["codex.codex.secondary"], 1)
        await pollCodex(try rcCodexCredits(reset: 1_792_804_149), companion: c)
        XCTAssertTrue(c.state.inventory.isEmpty)
    }

    func testCodexCreditsLedgerPersistsAcrossRestartAndMissingLimits() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("rc-credits-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("companion.json")
        let c = companion(fileURL: url)
        await pollCodex(try rcCodexCredits(utilization: 99), companion: c)   // seeds below 100
        await pollCodex(try rcCodexCredits(), companion: c)                  // reaches 100
        let restarted = companion(fileURL: url)
        XCTAssertEqual(restarted.state.candyGrantTier["codex.codex.primary"], 1)
        XCTAssertEqual(restarted.state.candyGrantTier["codex.codex.secondary"], 1)
        await pollCodex(nil, companion: restarted)   // missing limits must not re-arm
        XCTAssertEqual(companion(fileURL: url).state.candyGrantTier["codex.codex.primary"], 1)
        await pollCodex(try rcCodexCredits(utilization: 99, reset: 1_792_804_149), companion: restarted)
        let rearmed = companion(fileURL: url)
        XCTAssertNil(rearmed.state.candyGrantTier["codex.codex.primary"])
        XCTAssertNil(rearmed.state.candyGrantTier["codex.codex.secondary"])
        await pollCodex(try rcCodexCredits(reset: 1_792_804_149), companion: rearmed)
        XCTAssertEqual(rearmed.state.candyGrantTier["codex.codex.primary"], 1)
        XCTAssertTrue(rearmed.state.inventory.isEmpty)
    }

    func testClaudeAndAntigravityStillRearmOnEpochChangeAtFullLimit() async throws {
        let c = companion()
        c.grantCandies(from: [], limitsReady: true)
        for reset in ["2026-10-11T10:00:00Z", "2026-10-11T15:00:00Z"] {
            let claude = try JSONDecoder().decode(LimitStatus.self, from: Data("""
                {"five_hour":{"utilization":100,"resets_at":"\(reset)"}}
                """.utf8))
            let antigravity = AntigravityRateLimitStatus(groups: [AntigravityQuotaGroup(
                displayName: "Gemini", buckets: [AntigravityQuotaBucket(
                    bucketId: "gemini-5h", displayName: "Gemini", window: "5h",
                    resetTime: reset, remainingFraction: 0)])])
            let store = usage(claude: claude, antigravity: antigravity)
            await store.refresh(scheduleEmptyRetry: false)
            XCTAssertEqual(store.candyEligibleWindows.count, 2)
            c.grantCandies(from: store.candyEligibleWindows, limitsReady: store.limitsReady)
        }
        XCTAssertEqual(Set(c.state.candyGrantTier.keys).count, 2, "both accounts' windows are tracked")
        XCTAssertEqual(Set(c.state.candyWindowEpoch.values), ["2026-10-11T15:00:00Z"], "the new epoch is recorded")
        XCTAssertTrue(c.state.inventory.isEmpty)
    }

    // MARK: candyEligibleWindows 구성

    func testEligibleWindowsClaudeSessionAndWeekly() async {
        let store = usage(claude: rcClaude(fiveHour: 100, sevenDay: 100))
        await store.refresh(scheduleEmptyRetry: false)
        let byKey = Dictionary(uniqueKeysWithValues: store.candyEligibleWindows.map { ($0.key, $0) })
        XCTAssertEqual(byKey["claude.fiveHour"]?.kind, .session)
        XCTAssertEqual(byKey["claude.fiveHour"]?.utilization, 100)
        XCTAssertEqual(byKey["claude.sevenDay"]?.kind, .weekly)
        XCTAssertEqual(store.candyEligibleWindows.count, 2)
    }

    /// Opus/Sonnet 주간은 지급 대상에서 제외(헤드라인 창 중복 방지).
    func testEligibleWindowsExcludeOpusSonnet() async {
        let store = usage(claude: rcClaude(fiveHour: 100, opus: 100, sonnet: 100))
        await store.refresh(scheduleEmptyRetry: false)
        XCTAssertEqual(Set(store.candyEligibleWindows.map(\.key)), ["claude.fiveHour"], "Opus/Sonnet 주간 제외")
    }

    /// Codex primary=세션, secondary=주간. individual spend limit 은 제외.
    func testEligibleWindowsCodexClassificationExcludesSpend() async {
        let store = usage(codex: rcCodex(primary: 100, secondary: 100, individual: 100),
                          providers: [RCFakeProvider(id: "codex", displayName: "Codex", daily: rcDaily(1_000))])
        await store.refresh(scheduleEmptyRetry: false)
        let byKey = Dictionary(uniqueKeysWithValues: store.candyEligibleWindows.map { ($0.key, $0.kind) })
        XCTAssertEqual(byKey["codex.codex.primary"], .session)
        XCTAssertEqual(byKey["codex.codex.secondary"], .weekly)
        XCTAssertFalse(store.candyEligibleWindows.contains { $0.key.contains("individual") }, "spend limit 제외")
    }

    /// Gemini 는 공식 한도 신호가 없어 창 목록에 안 나온다(제외 설계).
    func testEligibleWindowsExcludeGemini() async {
        let store = usage(claude: rcClaude(fiveHour: 100),
                          providers: [RCFakeProvider(id: "gemini", displayName: "Gemini", daily: rcDaily(9_000)),
                                      RCFakeProvider(id: "claude_code", displayName: "Claude Code", daily: rcDaily(1_000))])
        await store.refresh(scheduleEmptyRetry: false)
        XCTAssertFalse(store.candyEligibleWindows.contains { $0.key.contains("gemini") })
    }

    func testLimitsReadyReflectsLoad() async {
        let store = usage(claude: rcClaude(fiveHour: 50))
        XCTAssertFalse(store.limitsReady, "refresh 전")
        await store.refresh(scheduleEmptyRetry: false)
        XCTAssertTrue(store.limitsReady, "한도 로드 후")
    }

    // MARK: 통합 — 한도 100% → 감지만, 보상 없음

    /// [핵심] 시드된 상태에서 100% 도달 → 창별 tier 만 기록되고 가방은 비어 있다(Claude 세션·주간, Codex 세션).
    func testReachingTheLimitRecordsTheTierAndGrantsNothing() async {
        let cases: [(LimitStatus?, CodexRateLimitStatus?, [any UsageProvider]?, [String])] = [
            (rcClaude(fiveHour: 100), nil, nil, ["claude.fiveHour"]),
            (rcClaude(sevenDay: 100), nil, nil, ["claude.sevenDay"]),
            (rcClaude(fiveHour: 100, sevenDay: 100), nil, nil, ["claude.fiveHour", "claude.sevenDay"]),
            (nil, rcCodex(primary: 100),
             [RCFakeProvider(id: "codex", displayName: "Codex", daily: rcDaily(1_000))], ["codex.codex.primary"]),
        ]
        for (claude, codex, providers, expected) in cases {
            let c = companion()
            c.grantCandies(from: [], limitsReady: true)   // 시드(현재 100% 창 없음)
            let store = usage(claude: claude, codex: codex, providers: providers)
            await store.refresh(scheduleEmptyRetry: false)
            c.grantCandies(from: store.candyEligibleWindows, limitsReady: store.limitsReady)
            XCTAssertEqual(Set(c.state.candyGrantTier.keys), Set(expected))
            XCTAssertTrue(c.state.inventory.isEmpty, "\(expected): no candy")
        }
    }

    /// 99.9% 는 감지 안 됨(엄격히 100% 이상).
    func testJustUnder100IsNotDetected() async {
        let c = companion()
        c.grantCandies(from: [], limitsReady: true)
        let store = usage(claude: rcClaude(fiveHour: 99.9))
        await store.refresh(scheduleEmptyRetry: false)
        c.grantCandies(from: store.candyEligibleWindows, limitsReady: store.limitsReady)
        XCTAssertTrue(c.state.candyGrantTier.isEmpty)
    }

    /// 첫 실행(미시드) + 이미 100% → 소급 감지 없이 시드만.
    func testFirstRunAt100SeedsTheTier() async {
        let c = companion()   // candyFeatureSeeded=false
        let store = usage(claude: rcClaude(fiveHour: 100))
        await store.refresh(scheduleEmptyRetry: false)
        c.grantCandies(from: store.candyEligibleWindows, limitsReady: store.limitsReady)
        XCTAssertTrue(c.state.candyFeatureSeeded)
        XCTAssertEqual(c.state.candyGrantTier["claude.fiveHour"], 1)
        XCTAssertTrue(c.state.inventory.isEmpty)
    }

    /// 창 이름이 세션/주간 모두 candyEligibleWindows 에 실제로 담기는지.
    /// Claude: "Claude 5시간 세션"/"Claude 주간". Codex: "Codex 5시간 세션"/"Codex 주간".
    func testEligibleWindowNamesForNotificationBody() async {
        // 로케일 무관하게 한국어 창 이름 검증 — CI 는 영어 로케일이라 명시 고정 필요.
        let claudeStore = usage(claude: rcClaude(fiveHour: 100, sevenDay: 100))
        claudeStore.localizationLanguage = .ko
        await claudeStore.refresh(scheduleEmptyRetry: false)
        let claudeNames = Dictionary(uniqueKeysWithValues: claudeStore.candyEligibleWindows.map { ($0.key, $0.name) })
        XCTAssertEqual(claudeNames["claude.fiveHour"], "Claude 5시간 세션")
        XCTAssertEqual(claudeNames["claude.sevenDay"], "Claude 주간")

        let codexStore = usage(codex: rcCodex(primary: 100, secondary: 100),
                               providers: [RCFakeProvider(id: "codex", displayName: "Codex", daily: rcDaily(1_000))])
        codexStore.localizationLanguage = .ko
        await codexStore.refresh(scheduleEmptyRetry: false)
        let codexNames = Dictionary(uniqueKeysWithValues: codexStore.candyEligibleWindows.map { ($0.key, $0.name) })
        XCTAssertEqual(codexNames["codex.codex.primary"], "Codex 5시간 세션")
        XCTAssertEqual(codexNames["codex.codex.secondary"], "Codex 주간")
    }

    /// utilization nil(five_hour 존재하나 값 없음) 창은 감지 대상 제외 — 옵셔널 tautology 방지
    /// (CompanionState "값이 있나"는 의미값으로 검사 — CLAUDE.md 회귀 부류).
    func testEligibleWindowsSkipNilUtilization() async {
        let claude = try! JSONDecoder().decode(LimitStatus.self, from: Data(#"{"five_hour":{}}"#.utf8))
        let store = usage(claude: claude)
        await store.refresh(scheduleEmptyRetry: false)
        XCTAssertNil(store.limits?.fiveHour?.utilization, "five_hour 는 있으나 utilization 은 nil")
        XCTAssertTrue(store.candyEligibleWindows.isEmpty, "utilization nil → 감지 창 아님")
    }

    /// 감지 임계(100)와 알림 임계(crit 95)는 분리 — 97%는 경고는 켜지되 감지는 안 된다.
    /// (두 임계가 리팩터에서 조용히 수렴하지 않도록 잠금.)
    func testCandyThresholdSeparateFromAlertThreshold() async {
        let c = companion()
        c.grantCandies(from: [], limitsReady: true)   // 시드(현재 100% 없음)
        let store = usage(claude: rcClaude(fiveHour: 97))
        await store.refresh(scheduleEmptyRetry: false)
        XCTAssertTrue(store.isLimitWarning, "97% ≥ crit 95 → 한도 경고 켜짐")
        c.grantCandies(from: store.candyEligibleWindows, limitsReady: store.limitsReady)
        XCTAssertTrue(c.state.candyGrantTier.isEmpty, "97% < 감지 임계 100 → 기록 없음")
    }

    /// [문서화된 한계 잠금] 첫 시드에 한 프로바이더만 로드되면 그 프로바이더만 시드된다.
    /// 이후 늦게 등장한 프로바이더가 이미 100%면 새 도달로 감지된다(정상 경로는 둘 다 await 후라 원자적).
    /// 이 동작을 잠가, 향후 "수정"이 의식적 선택이 되게 한다.
    func testStaggeredProviderSeedDetectsTheLateWindow() async {
        let c = companion()
        let claudeStore = usage(claude: rcClaude(fiveHour: 50))   // 시드 시점 Claude 는 100 아님
        await claudeStore.refresh(scheduleEmptyRetry: false)
        c.grantCandies(from: claudeStore.candyEligibleWindows, limitsReady: claudeStore.limitsReady)  // 시드(Claude만)
        XCTAssertTrue(c.state.candyFeatureSeeded)
        XCTAssertNil(c.state.candyGrantTier["codex.codex.primary"])
        // 이후: Codex 가 이미 100% 인 채 처음 등장 → 시드 안 돼 새 도달로 감지
        let codexStore = usage(codex: rcCodex(primary: 100),
                               providers: [RCFakeProvider(id: "codex", displayName: "Codex", daily: rcDaily(1_000))])
        await codexStore.refresh(scheduleEmptyRetry: false)
        c.grantCandies(from: codexStore.candyEligibleWindows, limitsReady: codexStore.limitsReady)
        XCTAssertEqual(c.state.candyGrantTier["codex.codex.primary"], 1, "문서화된 한계: 늦게 등장한 100% 창도 감지된다")
        XCTAssertTrue(c.state.inventory.isEmpty)
    }
}
