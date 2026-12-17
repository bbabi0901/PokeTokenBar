import XCTest
@testable import PokeTokenBar

// MARK: 메타몽 위장/리빌

private func dNode(_ id: Int, _ children: [EvoNode] = []) -> EvoNode { EvoNode(speciesID: id, children: children) }
private func dLine(base: Int, tree: EvoNode, rarity: Rarity) -> EvoLine {
    func ids(_ n: EvoNode) -> [Int] { [n.speciesID] + n.children.flatMap(ids) }
    var names: [Int: [String: String]] = [:]
    for id in ids(tree) { names[id] = ["en": "P\(id)", "ko": "포\(id)", "ja": "ポ\(id)"] }
    return EvoLine(baseID: base, tree: tree, rarity: rarity, names: names)
}
private let disguiseLine = dLine(base: 1, tree: dNode(1, [dNode(2, [dNode(3)])]), rarity: .common) // 커먼 3형태: 첫 진화 Lv.16
private let dittoGroup = SpeciesGrowth.group(of: PokemonOdds.dittoSpeciesID)
private let toReveal = 11 * ExperienceGroup.mediumSlow.tokensPerLevel   // Lv.5 -> Lv.16 Bulbasaur at difficulty 1.0
private let prunedDisguiseLine = dLine(base: 206, tree: dNode(206, [dNode(1026)]), rarity: .common)
private let dittoLine = dLine(base: 132, tree: dNode(132), rarity: .rare)                           // 메타몽: rare 단일형태
private let dNow = Date(timeIntervalSince1970: 1_700_000_000)

/// base 1=위장체 라인, 132=메타몽 라인 반환(리빌 시 필요). StubProvider 는 단일 라인이라 부적합.
private struct DittoTestProvider: PokeProviding, PokemonDetailProviding {
    func line(baseSpeciesID: Int) async throws -> EvoLine {
        baseSpeciesID == PokemonOdds.dittoSpeciesID ? dittoLine : disguiseLine
    }
    func baseSpeciesIndex() async throws -> [BaseSpecies] { [BaseSpecies(id: 1, captureRate: 255)] }
    func pokemonDetails(speciesID: Int) async throws -> PokemonDetails {
        let isDitto = speciesID == PokemonOdds.dittoSpeciesID
        return PokemonDetails(
            speciesID: speciesID, name: isDitto ? "ditto" : "bulbasaur",
            height: isDitto ? 3 : 7, weight: isDitto ? 40 : 69, baseExperience: 64,
            genderRate: isDitto ? -1 : 1, types: [isDitto ? "normal" : "grass"],
            baseStats: ["hp": isDitto ? 48 : 45],
            abilities: [PokemonAbilityOption(name: isDitto ? "limber" : "overgrow",
                                             slot: 1, isHidden: false)],
            moves: [PokemonMoveOption(name: isDitto ? "transform" : "tackle",
                                      learnMethods: [PokemonMoveLearnMethod(method: "level-up", level: 1)])])
    }
}

/// #1026은 전국도감 범위 밖이라 EvoLine 초기화 때 제거되고, #206만 leaf로 남는다.
private struct PrunedDittoTestProvider: PokeProviding {
    func line(baseSpeciesID: Int) async throws -> EvoLine {
        baseSpeciesID == PokemonOdds.dittoSpeciesID ? dittoLine : prunedDisguiseLine
    }
    func baseSpeciesIndex() async throws -> [BaseSpecies] { [BaseSpecies(id: 206, captureRate: 190)] }
}

private actor DelayedDittoProvider: PokeProviding {
    private var continuation: CheckedContinuation<EvoLine, Never>?
    private var suspended = false

    func line(baseSpeciesID: Int) async throws -> EvoLine {
        guard baseSpeciesID == PokemonOdds.dittoSpeciesID else { return disguiseLine }
        return await withCheckedContinuation { continuation in
            precondition(self.continuation == nil, "only one Ditto request may be suspended")
            self.continuation = continuation
            suspended = true
        }
    }

    func baseSpeciesIndex() async throws -> [BaseSpecies] { [BaseSpecies(id: 1, captureRate: 255)] }
    func isSuspended() -> Bool { suspended }
    func resume() {
        let pending = continuation
        continuation = nil
        suspended = false
        pending?.resume(returning: dittoLine)
    }
}

// MARK: 위장 롤 판정(순수) — 부화 롤은 .app 게이트라 실앱에서만 발동, 판정 로직은 순수 함수로 검증

final class DittoDisguiseRollTests: XCTestCase {
    func testHitCommonMultiFormOnMultipleOfDenominator() {
        XCTAssertTrue(CompanionStore.dittoDisguiseHit(rarity: .common, totalForms: 2, roll: 0))
        XCTAssertTrue(CompanionStore.dittoDisguiseHit(rarity: .common, totalForms: 3, roll: 128))
        XCTAssertTrue(CompanionStore.dittoDisguiseHit(rarity: .common, totalForms: 3, roll: 256))
    }
    func testMissWhenRollNotMultipleOfDenominator() {
        XCTAssertFalse(CompanionStore.dittoDisguiseHit(rarity: .common, totalForms: 3, roll: 1))
        XCTAssertFalse(CompanionStore.dittoDisguiseHit(rarity: .common, totalForms: 3, roll: 127))
        XCTAssertFalse(CompanionStore.dittoDisguiseHit(rarity: .common, totalForms: 3, roll: 129))
    }
    /// 단일형태 제외 — 진화를 못 하면 리빌 트리거(첫 진화 순간)가 없다.
    func testExcludesSingleForm() {
        XCTAssertFalse(CompanionStore.dittoDisguiseHit(rarity: .common, totalForms: 1, roll: 0))
    }
    /// common 만 — uncommon/rare/legendary 위장 불가.
    func testExcludesNonCommon() {
        XCTAssertFalse(CompanionStore.dittoDisguiseHit(rarity: .uncommon, totalForms: 3, roll: 0))
        XCTAssertFalse(CompanionStore.dittoDisguiseHit(rarity: .rare, totalForms: 3, roll: 0))
        XCTAssertFalse(CompanionStore.dittoDisguiseHit(rarity: .legendary, totalForms: 3, roll: 0))
    }
    func testDenominatorIs128() {
        XCTAssertEqual(PokemonOdds.dittoDisguiseDenominator, 128)
    }
}

// MARK: 위장 → 리빌 상태 전환

@MainActor
final class DittoRevealTests: XCTestCase {
    /// A saved individual profile at `level` holding `experience` (difficulty 1.0); `checked` is the level evolution was last
    /// evaluated at (nil = not stored, which the store reads as "up to date").
    private func profileJSON(experience: Int, boosted: Bool, checked: Int? = nil) -> String {
        let level = PokemonBalance.level(cumulative: experience, group: .mediumSlow, growthMultiplier: boosted ? 2 : 1)
        let checkedField = checked.map { "\"evolutionCheckedLevel\":\($0)," } ?? ""
        return "{\"instanceID\":\"ditto-test\",\"seed\":42,\"ivs\":{\"hp\":1,\"attack\":2,\"defense\":3,\"specialAttack\":4,"
            + "\"specialDefense\":5,\"speed\":6},\"abilityIsHidden\":false,\"level\":\(level),\"experienceTokens\":\(experience),"
            + checkedField + "\"moves\":[]}"
    }

    /// 활성 = 커먼 3형태 위장 메타몽(정체). currentLine 은 nil(재시작류) → update 로 로드해 리빌 트리거.
    /// `experience` = the experience it already holds (Lv.5 at 0).
    private func seedDisguise(experience: Int = 0, shiny: Bool = false, revealed: Bool = false,
                              boosted: Bool = false, collectedFinals: [String] = [], checked: Int? = nil,
                              defaults: UserDefaults = .standard) -> CompanionStore {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("ditto-\(UUID().uuidString).json")
        let active = "{\"baseID\":1,\"pathIDs\":[1],\"plannedPathIDs\":[1,2,3],\"stageIndex\":0,\"usedAtStage\":0,"
            + "\"rarity\":\"common\",\"totalForms\":3,\"isShiny\":\(shiny),\"hasGrowthBoost\":\(boosted),"
            + "\"profile\":\(profileJSON(experience: experience, boosted: boosted, checked: checked)),"
            + "\"dittoDisguise\":1,\"dittoRevealed\":\(revealed)}"
        let finals = collectedFinals.map { "\"\($0)\"" }.joined(separator: ",")
        let json = "{\"installBaselineSet\":true,\"usedSinceInstall\":1000000000,\"spentTokens\":0,"
            + "\"lastDate\":\"d1\",\"active\":\(active),\"dex\":[],\"collectedFinals\":[\(finals)]}"
        try? json.data(using: .utf8)!.write(to: url)
        return CompanionStore(provider: DittoTestProvider(), clock: { dNow }, fileURL: url, rng: SeededRNG(seed: 7), defaults: defaults)
    }

    /// update → loadCurrentLine → applyUsage(0) → (임계 초과 시) revealDitto 비동기 체인을 드레인.
    private func drainReveal(_ s: CompanionStore) async {
        s.update(todayTokensByProvider: ["test": 0], todayDate: "d1", monthTotal: 0, burnTier: .idle, limitWarning: false, hasUsageData: true)
        for _ in 0..<200 where !(s.state.active?.dittoRevealed ?? false) { await Task.yield() }
    }

    /// 위장 중엔 이로치가 표시상 숨겨진다(내부 isShiny 는 유지 — 리빌 때 공개).
    func testShinyHiddenDuringDisguise() {
        let s = seedDisguise(shiny: true)
        XCTAssertTrue(s.state.active?.isShiny ?? false, "내부적으론 이로치")
        XCTAssertFalse(s.currentIsShiny, "위장 중엔 표시상 숨김")
    }

    /// [트리거 브랜치] 첫 진화 임계에서 진화 대신 메타몽으로 리빌 — 진화 자체를 밟지 않는다.
    func testRevealAtFirstEvolution() async {
        let s = seedDisguise()
        s.applyUsage(500_000_000)   // 라인 미로딩 중 적립(Lv.16 을 넘는 Lv.17) — 진화/리빌 보류
        XCTAssertEqual(s.state.active?.profile?.experienceTokens, 500_000_000)
        XCTAssertEqual(s.currentSpeciesID, 1, "아직 위장체 표시")
        XCTAssertFalse(s.state.active?.dittoRevealed ?? true)
        await drainReveal(s)
        XCTAssertTrue(s.state.active?.dittoRevealed ?? false, "첫 진화 임계에서 리빌돼야 한다")
        XCTAssertEqual(s.state.active?.baseID, PokemonOdds.dittoSpeciesID, "메타몽으로 전환")
        XCTAssertEqual(s.currentSpeciesID, PokemonOdds.dittoSpeciesID)
        XCTAssertNotEqual(s.currentSpeciesID, 2, "위장체는 진화하지 않는다")
        XCTAssertEqual(s.state.active?.rarity, .rare, "메타몽 rare")
        XCTAssertEqual(s.state.active?.totalForms, 1, "메타몽 단일형태")
        XCTAssertEqual(s.state.active?.stageIndex, 0)
        XCTAssertEqual(s.state.active?.pathIDs, [132])
        XCTAssertEqual(s.state.active?.plannedPathIDs, [132])
        XCTAssertEqual(s.activeLevel, 17, "리빌해도 레벨은 그대로")
        XCTAssertEqual(s.progress, 32.0 / 39.0, accuracy: 1e-6, "레벨 안 진행도는 메타몽의 Lv.1당 토큰으로 옮겨 유지")
        XCTAssertNotNil(s.state.active?.dittoDisguise, "위장 마커 보존")
        XCTAssertEqual(s.celebration, .dittoReveal(shiny: false), "리빌 연출 발화")
    }

    func testRevealRebasesDisguiseProfileAndLoadsDittoDetails() async {
        let s = seedDisguise()
        await s.loadPokemonDetails(speciesID: 1)
        XCTAssertNotEqual(s.state.active?.profile?.gender, .genderless)
        XCTAssertEqual(s.state.active?.profile?.abilityName, "overgrow")
        XCTAssertEqual(s.state.active?.profile?.moves.map(\.name), ["tackle"])

        s.applyUsage(500_000_000)
        await drainReveal(s)
        for _ in 0..<200 {
            if s.state.active?.profile?.gender == .genderless { break }
            await Task.yield()
        }

        let profile = s.state.active?.profile
        XCTAssertEqual(profile?.gender, .genderless)
        XCTAssertEqual(profile?.abilityName, "limber")
        XCTAssertEqual(profile?.moves.map(\.name), ["transform"])
        XCTAssertEqual(profile?.level, 17, "revealing Ditto preserves the earned level")
        XCTAssertEqual(profile?.experienceTokens, 12 * dittoGroup.tokensPerLevel + Int(Double(dittoGroup.tokensPerLevel) * (32.0 / 39.0)))
    }

    func testBoostedEasyDittoRetainsLevelAndIdentityAcrossReveal() async throws {
        let suite = "ditto-profile-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let s = seedDisguise(boosted: true, defaults: defaults)
        s.setGrowthDifficulty(0.1)
        await s.loadPokemonDetails(speciesID: 1)
        let initial = try XCTUnwrap(s.state.active?.profile)
        let perLevel = ExperienceGroup.mediumSlow.tokensPerLevel / 20   // difficulty 0.1, repeat boost 2
        s.applyUsage(11 * perLevel + perLevel / 2) // Lv.16 (the reveal) plus half a level
        let earnedLevel = s.state.active?.profile?.level
        XCTAssertEqual(earnedLevel, 16)
        await drainReveal(s)
        await s.loadPokemonDetails(speciesID: PokemonOdds.dittoSpeciesID)
        for _ in 0..<200 {
            if s.state.active?.profile?.gender == .genderless { break }
            await Task.yield()
        }
        let revealed = try XCTUnwrap(s.state.active)
        XCTAssertEqual(s.progress, 0.5, accuracy: 1e-6, "half a level into Lv.16 stays half a level")
        XCTAssertFalse(revealed.hasGrowthBoost, "a new Ditto drops the disguise's boost but keeps its level")
        XCTAssertEqual(revealed.profile?.instanceID, initial.instanceID)
        XCTAssertEqual(revealed.profile?.ivs, initial.ivs)
        XCTAssertEqual(revealed.profile?.level, earnedLevel)
        XCTAssertEqual(revealed.profile?.gender, .genderless)
        XCTAssertEqual(revealed.profile?.moves.map(\.name), ["transform"])
        s.applyUsage(s.tokensToMaxLevel)
        XCTAssertEqual(s.state.active?.profile?.level, 100)
    }

    /// The disguise hatches with its own line's boost. After the reveal only a repeat Ditto keeps it.
    func testBoostedDisguiseRevealsAtTheHalvedThresholdAndANewDittoDropsTheBoost() async throws {
        let s = seedDisguise(boosted: true)
        s.applyUsage(toReveal / 2)   // the repeat boost halves a level: Lv.16 comes at half the tokens
        XCTAssertEqual(s.activeLevel, 16)

        await drainReveal(s)

        let revealed = try XCTUnwrap(s.state.active)
        XCTAssertTrue(revealed.dittoRevealed)
        XCTAssertFalse(revealed.hasGrowthBoost)
        XCTAssertEqual(s.state.active?.profile?.experienceTokens, PokemonBalance.cumulativeAtStart(of: 16, group: dittoGroup))
        XCTAssertEqual(s.tokensToMaxLevel, 84 * dittoGroup.tokensPerLevel, "Ditto's own group at the full, unboosted cost")
    }

    func testRevealingAnAlreadyGraduatedDittoGrantsTheRepeatBoost() async throws {
        let s = seedDisguise(collectedFinals: ["\(PokemonOdds.dittoSpeciesID):\(PokemonOdds.dittoSpeciesID)"])
        s.applyUsage(toReveal)

        await drainReveal(s)

        let revealed = try XCTUnwrap(s.state.active)
        XCTAssertTrue(revealed.dittoRevealed)
        XCTAssertTrue(revealed.hasGrowthBoost)
        XCTAssertEqual(s.tokensToMaxLevel, 84 * dittoGroup.tokensPerLevel / PokemonBalance.repeatGrowthMultiplier)
    }

    /// [회귀] 위장 중에는 대표 값이 위장 종을 그리되 이로치를 숨기고, 공개 뒤에는 실제 메타몽과
    /// 공개된 이로치 상태를 즉시 반영해야 한다.
    func testRevealSwitchesRepresentativeSubjectFromDisguiseToDitto() async {
        let s = seedDisguise(shiny: true)
        XCTAssertEqual(s.representativeSubject,
                       CompanionStore.RepresentativeSubject(speciesID: 1, isShiny: false),
                       "위장 중에는 대표 스프라이트도 이로치를 숨김")

        s.applyUsage(500_000_000)
        await drainReveal(s)

        XCTAssertTrue(s.state.active?.dittoRevealed ?? false)
        XCTAssertEqual(s.representativeSubject,
                       CompanionStore.RepresentativeSubject(speciesID: PokemonOdds.dittoSpeciesID,
                                                            isShiny: true),
                       "공개된 이로치 메타몽을 표시")
    }

    /// [회귀] 에셋 정규화로 위장체가 leaf가 되어도, 위장체로 졸업하지 않고 현재 단일형태 임계에서 리빌한다.
    func testPrunedLeafDisguiseRevealsBeforeGraduation() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("ditto-pruned-\(UUID().uuidString).json")
        // #206 has no level evolution, so its disguise reveals at Lv.20 (a level-up the line-less launch has not evaluated).
        let perLevel = SpeciesGrowth.group(of: 206).tokensPerLevel
        XCTAssertTrue(SpeciesGrowth.levelEvolutions(from: 206).isEmpty)
        XCTAssertTrue(prunedDisguiseLine.tree.children.isEmpty, "#1026 제거 후 #206은 leaf여야 한다")
        let profile = "{\"instanceID\":\"pruned\",\"seed\":42,\"ivs\":{\"hp\":1,\"attack\":2,\"defense\":3,\"specialAttack\":4,"
            + "\"specialDefense\":5,\"speed\":6},\"abilityIsHidden\":false,\"level\":20,\"experienceTokens\":\(15 * perLevel),"
            + "\"evolutionCheckedLevel\":19,\"moves\":[]}"
        let active = "{\"baseID\":206,\"pathIDs\":[206],\"plannedPathIDs\":[206,1026],\"stageIndex\":0,"
            + "\"usedAtStage\":0,\"rarity\":\"common\",\"totalForms\":2,\"isShiny\":true,\"profile\":\(profile),"
            + "\"nature\":\"timid\",\"dittoDisguise\":206,\"dittoRevealed\":false}"
        let json = "{\"installBaselineSet\":true,\"usedSinceInstall\":1000000000,\"lastDate\":\"d1\","
            + "\"active\":\(active),\"dex\":[],\"collectedFinals\":[]}"
        try Data(json.utf8).write(to: url)
        let s = CompanionStore(provider: PrunedDittoTestProvider(), clock: { dNow }, fileURL: url,
                               rng: SeededRNG(seed: 7))

        await drainReveal(s)

        let revealed = try XCTUnwrap(s.state.active)
        XCTAssertEqual(revealed.baseID, PokemonOdds.dittoSpeciesID)
        XCTAssertEqual(revealed.pathIDs, [PokemonOdds.dittoSpeciesID])
        XCTAssertEqual(revealed.plannedPathIDs, [PokemonOdds.dittoSpeciesID])
        XCTAssertEqual(revealed.profile?.level, 20)
        XCTAssertEqual(revealed.dittoDisguise, 206)
        XCTAssertTrue(revealed.dittoRevealed)
        XCTAssertTrue(revealed.isShiny)
        XCTAssertEqual(revealed.nature, .timid)
        XCTAssertFalse(s.state.dex.contains { $0.finalID == 206 }, "위장체를 졸업 처리하면 안 된다")
        XCTAssertFalse(s.state.collectedFinals.contains("206:206"))
    }

    func testDelayedRevealDoesNotConvertSameBaseReplacementDisguise() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("ditto-race-\(UUID().uuidString).json")
        let active = "{\"baseID\":1,\"pathIDs\":[1],\"plannedPathIDs\":[1,2,3],\"stageIndex\":0,\"usedAtStage\":0,\"rarity\":\"common\","
            + "\"totalForms\":3,\"dittoDisguise\":1,\"profile\":\(profileJSON(experience: toReveal, boosted: false, checked: 5))}"
        let json = "{\"installBaselineSet\":true,\"usedSinceInstall\":2000000000,\"lastDate\":\"d1\",\"active\":\(active),\"dex\":[],\"collectedFinals\":[]}"
        try Data(json.utf8).write(to: url)
        let provider = DelayedDittoProvider()
        var seed: UInt64?
        for candidate: UInt64 in 0..<100_000 {
            var rng = SeededRNG(seed: candidate)
            _ = rng.next(); _ = rng.next()
            if rng.next() % PokemonOdds.dittoDisguiseDenominator == 0 { seed = candidate; break }
        }
        let selectedSeed = try XCTUnwrap(seed)
        let s = CompanionStore(provider: provider, clock: { dNow }, fileURL: url,
                               rng: SeededRNG(seed: selectedSeed), dittoDisguiseRollingEnabled: true)

        s.update(todayTokensByProvider: ["test": 0], todayDate: "d1", monthTotal: 0,
                 burnTier: .idle, limitWarning: false, hasUsageData: true)
        let deadline = Date().addingTimeInterval(1)
        while !(await provider.isSuspended()), Date() < deadline {
            try? await Task.sleep(nanoseconds: 1_000_000)
        }
        let isSuspended = await provider.isSuspended()
        XCTAssertTrue(isSuspended)

        XCTAssertTrue(s.buyFreshEgg())
        await s.hatch(baseID: 1)
        XCTAssertEqual(s.state.active?.baseID, 1)
        XCTAssertFalse(s.state.active?.dittoRevealed ?? true)
        XCTAssertNotNil(s.state.active?.dittoDisguise)
        XCTAssertEqual(s.state.active?.profile?.experienceTokens, 0)

        await provider.resume()
        for _ in 0..<200 { await Task.yield() }
        XCTAssertEqual(s.state.active?.baseID, 1)
        XCTAssertFalse(s.state.active?.dittoRevealed ?? true)
        XCTAssertNotNil(s.state.active?.dittoDisguise)
        XCTAssertEqual(s.state.active?.profile?.experienceTokens, 0)
        XCTAssertNotEqual(s.currentSpeciesID, PokemonOdds.dittoSpeciesID)
    }

    /// 리빌 후 이로치가 공개된다(위장 중 숨겼던 것) + 이로치 리빌 연출.
    func testShinyUnmaskedAfterReveal() async {
        let s = seedDisguise(shiny: true)
        s.applyUsage(500_000_000)
        XCTAssertFalse(s.currentIsShiny, "리빌 전 숨김")
        await drainReveal(s)
        XCTAssertTrue(s.state.active?.dittoRevealed ?? false)
        XCTAssertTrue(s.currentIsShiny, "리빌 후 이로치 공개")
        XCTAssertEqual(s.celebration, .dittoReveal(shiny: true), "이로치 리빌 연출")
    }

    /// 임계 미달이면 리빌하지 않는다(위장 유지).
    func testNoRevealBelowThreshold() async {
        let s = seedDisguise()
        s.applyUsage(100_000_000)   // Lv.16 미달(Lv.7)
        await drainReveal(s)        // (드레인해도 리빌 조건 미충족)
        XCTAssertFalse(s.state.active?.dittoRevealed ?? true, "임계 미달 → 위장 유지")
        XCTAssertEqual(s.currentSpeciesID, 1, "여전히 위장체")
    }

    func testCandyPickerMatchesApparentPokemonButOnlySpendsEnoughToReveal() async throws {
        let s = seedDisguise(experience: 100_000_000)
        await drainReveal(s)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("normal-candy-\(UUID()).json")
        let normal = CompanionStore(provider: DittoTestProvider(), clock: { dNow }, fileURL: url,
                                    dittoDisguiseRollingEnabled: false)
        await normal.hatch(baseID: 1)
        normal.applyUsage(100_000_000)
        for store in [s, normal] {
            store.grantCandies(from: [], limitsReady: true)
            store.grantCandies(from: [CandyWindow(key: "batch.weekly", name: "Test", kind: .weekly,
                                                 utilization: 100)], limitsReady: true)
        }
        XCTAssertEqual(s.maxRareCandyUseCount, normal.maxRareCandyUseCount)
        for count in 1...5 {
            let disguised = try XCTUnwrap(s.planRareCandyUse(count: count))
            let apparent = try XCTUnwrap(normal.planRareCandyUse(count: count))
            XCTAssertEqual(disguised.count, apparent.count)
            XCTAssertEqual(disguised.xp, apparent.xp)
            XCTAssertEqual(disguised.evolves, apparent.evolves)
            XCTAssertEqual(disguised.graduates, apparent.graduates)
            XCTAssertEqual(disguised.carryoverXP, apparent.carryoverXP)
            XCTAssertEqual(disguised.discardedXP, apparent.discardedXP)
        }
        // 329M of experience are missing to Lv.16: four candies reach the reveal, the fifth is kept.
        _ = s.useRareCandy(count: 5)
        XCTAssertEqual(s.rareCandyCount, 1)
        XCTAssertEqual(s.candyFeedbackAmount, 4 * RareCandy.xp)
        XCTAssertEqual(s.useRareCandy(count: 5), .unavailable, "Do not spend while the reveal is pending")
        await drainReveal(s)
        XCTAssertEqual(s.currentSpeciesID, PokemonOdds.dittoSpeciesID)
        XCTAssertEqual(s.activeLevel, 17, "500M of experience at 39M per level")
        XCTAssertEqual(s.maxRareCandyUseCount, 1)
        XCTAssertEqual(s.useRareCandy(count: 2), .progressed)
        XCTAssertEqual(s.rareCandyCount, 0)
    }

    func testApparentGraduationBatchPreservesUnusedCandiesAtDittoReveal() async throws {
        for difficulty in [0.1, 1.0, 2.0] {
            for boosted in [false, true] {
                let suiteName = "ditto-candy-\(UUID())"
                let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
                defer { defaults.removePersistentDomain(forName: suiteName) }
                defaults.set(difficulty, forKey: "growthDifficulty")
                let s = seedDisguise(boosted: boosted, defaults: defaults)
                await drainReveal(s)
                s.grantCandies(from: [], limitsReady: true)
                for i in 0..<4 {
                    s.grantCandies(from: [CandyWindow(key: "batch.\(i)", name: "Test", kind: .weekly,
                                                     utilization: 100)], limitsReady: true)
                }
                let revealCost = try XCTUnwrap(s.state.active.map { s.tokens(toLevel: 16, of: $0) })
                let toMax = s.tokensToMaxLevel
                let preview = try XCTUnwrap(s.planRareCandyUse(count: 20))
                XCTAssertEqual(preview.graduates, 20 * RareCandy.xp >= toMax, "Preview must use the apparent path (Lv.100), not the reveal")
                let consumed = (revealCost + RareCandy.xp - 1) / RareCandy.xp
                _ = s.useRareCandy(count: 20)
                await drainReveal(s)
                XCTAssertEqual(s.currentSpeciesID, PokemonOdds.dittoSpeciesID)
                XCTAssertEqual(s.activeLevel, PokemonBalance.level(cumulative: consumed * RareCandy.xp, group: .mediumSlow,
                                                                   difficulty: difficulty, growthMultiplier: boosted ? 2 : 1))
                XCTAssertEqual(s.candyFeedbackAmount, consumed * RareCandy.xp)
                XCTAssertEqual(s.rareCandyCount, 20 - consumed)
                XCTAssertTrue(s.state.dex.isEmpty)
            }
        }
    }

    func testCandyBatchStopsExactlyAtRevealWithoutOverflow() async throws {
        let s = seedDisguise(experience: toReveal - RareCandy.xp)   // exactly one candy short of Lv.16
        await drainReveal(s)
        s.grantCandies(from: [], limitsReady: true)
        s.grantCandies(from: [CandyWindow(key: "batch.exact", name: "Test", kind: .weekly,
                                         utilization: 100)], limitsReady: true)
        _ = s.useRareCandy(count: 5)
        await drainReveal(s)
        XCTAssertEqual(s.currentSpeciesID, PokemonOdds.dittoSpeciesID)
        XCTAssertEqual(s.state.active?.profile?.experienceTokens, PokemonBalance.cumulativeAtStart(of: 16, group: dittoGroup),
                       "exactly at the start of Lv.16: nothing carried over")
        XCTAssertEqual(s.rareCandyCount, 4)
    }

    /// 구버전 저장(ditto 필드 없음) → nil/false, 일반 포켓몬으로 동작(이로치는 그대로 표시).
    func testBackwardCompatDecodeNoDittoFields() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("ditto-bc-\(UUID().uuidString).json")
        let active = "{\"baseID\":1,\"pathIDs\":[1],\"stageIndex\":0,\"usedAtStage\":0,"
            + "\"rarity\":\"common\",\"totalForms\":3,\"isShiny\":true}"   // ditto 필드 없음
        let json = "{\"installBaselineSet\":true,\"usedSinceInstall\":0,\"spentTokens\":0,"
            + "\"lastDate\":\"d1\",\"active\":\(active),\"dex\":[],\"collectedFinals\":[]}"
        try? json.data(using: .utf8)!.write(to: url)
        let s = CompanionStore(provider: DittoTestProvider(), clock: { dNow }, fileURL: url, rng: SeededRNG(seed: 7))
        XCTAssertNil(s.state.active?.dittoDisguise)
        XCTAssertFalse(s.state.active?.dittoRevealed ?? true)
        XCTAssertTrue(s.currentIsShiny, "위장 아님 → 이로치 그대로 표시")
    }

    /// 메타몽(#132)은 REST 폴백 부화 후보에서 제외(위장 리빌 전용) — 가드는 네트워크 전 조기 반환.
    func testDittoExcludedFromRestFallback() async throws {
        let result = try await PokeAPIClient().baseSpecies(id: PokemonOdds.dittoSpeciesID)
        XCTAssertNil(result, "메타몽은 일반 부화 후보 아님")
    }
}
