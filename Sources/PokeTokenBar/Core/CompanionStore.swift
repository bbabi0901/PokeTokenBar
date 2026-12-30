import Foundation
import Observation
import UserNotifications

/// 게임 상태의 출처. 설치 이후 토큰 사용량으로 포켓몬을 진화시키고, 최종체 + 추가 임계 도달 시
/// 도감(라인 전체)에 보존 + 새 알. 진화 트리/희귀도/이름은 PokeProviding 으로 런타임 주입.
@MainActor
@Observable
final class CompanionStore {
    private(set) var state = CompanionState()
    /// The Exp. Share glue (`ExpShare.swift`) edits the save through this: `state` is only settable in this file.
    /// Edits `state` in place and does NOT save: callers must call `save()` themselves (never use it to skip persistence).
    func mutateState(_ body: (inout CompanionState) -> Void) { body(&state) }
    /// A trade session is running on this store (#96): one at a time. Set by `TradeSession` only.
    @ObservationIgnored var isTradeSessionRunning = false
    /// The individual the running trade session currently offers: release / move are refused until the offer changes or the session ends.
    @ObservationIgnored var tradeOfferedID: String?
    /// Offered in the running trade, or promised in an interrupted one (#96): the partner may already have it as it is, so it
    /// is not released or moved, and nothing is put into or taken out of its hands.
    func isPromisedInTrade(_ instanceID: String) -> Bool {
        instanceID == tradeOfferedID || instanceID == state.pendingTrade?.givenID
    }
    private(set) var isSharingPartyProgress = false   // one share pass (egg hatch / slot evolution) at a time
    func setSharingPartyProgress(_ on: Bool) { isSharingPartyProgress = on }
    /// Draws from the injected generator for the Exp. Share hatch (`ExpShare.swift`); `rng` itself is not settable there.
    func nextRandom() -> UInt64 { rng.next() }
    var now: Date { clock() }
    /// Ready shared eggs whose species roll / line fetch failed: slot id -> earliest next attempt (like `isHatchRetryDelayed`).
    var sharedHatchRetryAfter: [String: Date] = [:]
    /// The latest five-hour (session) window the limit detection saw, with its epoch (#70 segments). Memory only: the next refresh sets it again.
    @ObservationIgnored var latestSessionWindow: CandyWindow?
    /// The weekly window with the highest utilization the limit detection saw (#84, Runerigus). Memory only, like the session window.
    @ObservationIgnored var latestWeeklyWindow: CandyWindow?
    private(set) var displayState: CompanionStateKind = .egg
    /// Sprite cache key of the representative (always the front); nil for an egg.
    func representativeSpriteCacheKey(animated: Bool) -> String? {
        representativeSubject.speciesID.map {
            SpriteStore.cacheKey(speciesID: $0, animated: animated, shiny: representativeSubject.isShiny,
                                 form: representativeSubject.form, back: false)
        }
    }

    /// The home status line for `displayState`.
    func statusText(l: L) -> String {
        switch displayState {
        case .egg:     return l.statusEgg
        case .idle:    return l.statusIdle
        case .working: return l.statusWorking
        case .focus:   return l.statusFocus
        case .tired:   return l.statusTired
        case .sleep:   return l.statusSleep
        case .levelUp: return justEvolvedTo.map { l.statusEvolved($0) } ?? l.statusGrew
        }
    }
    private(set) var currentLine: EvoLine?
    private(set) var representativeSubject = RepresentativeSubject(speciesID: nil, isShiny: false)
    /// Mirror of `UsageStore.floatingPetDisplayMode`. Changing it re-picks at once.
    var petDisplayMode: PetDisplayMode = .representative {
        didSet {
            guard oldValue != petDisplayMode else { return }
            petShown = nil
            refreshPetSubject()
        }
    }
    /// Party slot the floating pet shows; the menu bar keeps reading `representativeSubject`.
    private(set) var petSlotID: String?
    private(set) var petSubject = RepresentativeSubject(speciesID: nil, isShiny: false)
    private var petShown: PetSubjectPicker.Shown?   // not persisted: every launch picks anew
    private(set) var isHatching = false
    private var isRevealingDitto = false   // 메타몽 리빌 비동기 중복 방지(isHatching 자매)
    private(set) var justEvolvedTo: String?     // 이름(연출/문구)
    private(set) var justGraduated: String?
    private var eventUntil: Date?

    /// 부화/진화 연출 트리거 — seq 증가로 UI 가 감지, 팝오버가 닫혀 있었어도 다음 오픈에 1회 재생.
    enum Celebration: Equatable { case hatch(shiny: Bool), evolve, dittoReveal(shiny: Bool) }
    private(set) var celebration: Celebration?
    private(set) var celebrationSeq = 0
    private func fireCelebration(_ c: Celebration) { celebration = c; celebrationSeq += 1 }
    /// 연출 재생 후 UI 가 호출(1회성 보장).
    func consumeCelebration() { celebration = nil }

    let provider: any PokeProviding
    private var dexNameRequests: [Int: Task<EvoLine, Error>] = [:]
    private let detailProvider: (any PokemonDetailProviding)?
    private let clock: () -> Date
    private let fileURL: URL
    private(set) var rng: any RandomNumberGenerator
    let dittoDisguiseRollingEnabled: Bool
    private(set) var pokemonDetailsByID: [Int: PokemonDetails] = [:]
    private(set) var loadingPokemonDetailIDs: Set<Int> = []
    private(set) var failedPokemonDetailIDs: Set<Int> = []
    private let pokedexEntryProvider: (any PokedexEntryProviding)?
    private let pokedexEntryDirectory: URL
    private var pokedexEntriesByID: [Int: [FlavorText]] = [:]
    private var loadingPokedexEntryIDs: Set<Int> = []
    /// Observable: the detail page shows the retry state for these. Failures are never cached or written.
    private(set) var failedPokedexEntryIDs: Set<Int> = []
    private let itemTextProvider: (any ItemTextProviding)?
    private let itemTextDirectory: URL
    private var itemTextsByName: [String: [ItemText]] = [:]
    private var itemTextRequests: [String: Task<Void, Never>] = [:]
    private let defaults: UserDefaults
    /// 세션 내 활성 개체 교체 감지용. await 뒤 이전 개체의 결과가 새 개체를 덮지 않게 한다.
    private var activeGeneration = 0
    private var lastAutoSnapshotDate: Date?
    /// Set by `load()` when the file on disk was the v1 structure; the converted state is written once at init.
    private var convertedFromLegacy = false
    /// The v1 file must not be overwritten until its `pre-party-v2` copy exists; `save()` retries the copy.
    private var legacyBackupPending = false
    /// The original bytes while the `pre-held-items-v1` copy could not be written: `save()` retries and holds until then.
    private var pendingHeldItemsBackup: Data?
    private(set) var availableSnapshots: [SaveSnapshot] = []

    /// Set while converted progress is not on disk yet; `save()` then drops the stored scale keys.
    private var storedScalesPendingRemoval = false
    /// A `PTB_STATE_DIR` run works on another save: the stored keys belong to the real one and stay.
    private let keepsStoredScales: Bool
    /// The dice of the Pokérus day, and the hook for what a tick's judged days produced (#115; notifications hang here).
    @ObservationIgnored var pokerusRandom: any PokerusRandom
    @ObservationIgnored var onPokerusEvents: (([PokerusEvent]) -> Void)?
    /// Test seam: when set, a companion notification goes here instead of the system notification center.
    @ObservationIgnored var companionNotificationSink: ((_ title: String, _ body: String) -> Void)?

    init(provider: any PokeProviding = PokeAPIClient.shared,
         detailProvider: (any PokemonDetailProviding)? = nil,
         clock: @escaping () -> Date = Date.init,
         fileURL: URL? = nil,
         rng: any RandomNumberGenerator = SystemRandomNumberGenerator(),
         dittoDisguiseRollingEnabled: Bool = AppEnv.isBundledApp,
         defaults: UserDefaults = .standard,
         itemTextProvider: (any ItemTextProviding)? = nil,
         itemTextDirectory: URL? = nil,
         pokedexEntryProvider: (any PokedexEntryProviding)? = nil,
         pokedexEntryDirectory: URL? = nil,
         pokerusRandom: any PokerusRandom = SystemPokerusRandom(),
         stateDirOverride: String? = AppStatePaths.stateDirOverride) {
        keepsStoredScales = !(stateDirOverride ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        self.pokerusRandom = pokerusRandom
        self.provider = provider
        self.detailProvider = detailProvider ?? (provider as? any PokemonDetailProviding)
        self.pokedexEntryProvider = pokedexEntryProvider ?? (provider as? any PokedexEntryProviding)
        self.pokedexEntryDirectory = pokedexEntryDirectory
            ?? AppStatePaths.directory().appendingPathComponent("pokedex-entries-v1", isDirectory: true)
        self.itemTextProvider = itemTextProvider ?? (provider as? any ItemTextProviding)
        self.itemTextDirectory = itemTextDirectory
            ?? AppStatePaths.directory().appendingPathComponent("item-texts-v1", isDirectory: true)
        self.clock = clock
        self.fileURL = fileURL ?? Self.defaultURL()
        self.rng = rng
        self.dittoDisguiseRollingEnabled = dittoDisguiseRollingEnabled
        self.defaults = defaults
        load()
        fixCosts()   // in memory only, and first: experience filled in below is already at today's price
        migrateExperienceIfNeeded()   // takes the pre-levels backup of the original bytes, so the refund's save() must come after
        refundLegacyItemsIfNeeded()
        if storedScalesPendingRemoval { save() }
        migratePokemonProfilesIfNeeded()
        seedDexCompletionsIfNeeded()
        if convertedFromLegacy { save() }
        refreshRepresentativeSubject()
        refreshPetSubject()
        refreshSnapshots()
        if state.active != nil { displayState = .idle }
        onPokerusEvents = { [weak self] events in
            guard let self else { return }
            let names = Dictionary(self.state.party.map { ($0.id, PartyStrip.displayName(for: $0, language: self.language)) }, uniquingKeysWith: { a, _ in a })
            for n in PokerusText.notifications(for: events, names: names, l: self.l) { self.notifyCompanionEvent(n.title, n.body, showsOnPet: false) }
        }
    }

    static func defaultURL() -> URL {
        // 상태 파일 위치. 기본은 Application Support/PokeTokenBarV2. `PTB_STATE_DIR` 환경변수가 있으면
        // 그 디렉토리를 쓴다 — 개발/QA 격리용(실제 companion 상태를 건드리지 않고 데모 상태로 실행).
        // 프로덕션은 이 변수가 없어 무영향.
        AppStatePaths.directory().appendingPathComponent("companion-state.json")
    }

    // MARK: 파생값 (UI)

    var language: AppLanguage { state.language }
    func setLanguage(_ lang: AppLanguage) { state.language = lang; save() }

    // MARK: 고정 비용 (#151, D65)

    /// Releases before D65 let growth and shop costs be scaled. Every way a state gets in (launch, import, snapshot
    /// restore, automatic recovery) converts it here, and `costsFixed` stops a second conversion. The scale is the
    /// envelope's when there is one, else the stored setting. The stored keys go only once that progress is on disk.
    private func fixCosts(envelopeScale: Double? = nil, keepingCopy: Bool = true) {
        let stored = envelopeScale ?? defaults.object(forKey: "growthDifficulty") as? Double ?? PokemonBalance.defaultDifficulty
        // Releases accepted 0.01%–2000%. NaN, infinity, zero and negative values name no scale to convert from.
        let scale = stored.isFinite && stored > 0 ? min(20, max(0.0001, stored)) : PokemonBalance.defaultDifficulty
        if !state.costsFixed, scale != PokemonBalance.defaultDifficulty {
            if keepingCopy { keepPreFixedCostsCopy() }
            rescaleBankedGrowth(from: scale)
            storedScalesPendingRemoval = true
        }
        state.costsFixed = true
        if !storedScalesPendingRemoval { removeStoredScales() }
    }

    /// One recoverable copy of the save from before the conversion (same scheme as `pre-levels-v1`). Never overwritten.
    private func keepPreFixedCostsCopy() {
        let backup = fileURL.deletingLastPathComponent().appendingPathComponent("companion-state.pre-fixed-costs-v1.json")
        guard FileManager.default.fileExists(atPath: fileURL.path), !FileManager.default.fileExists(atPath: backup.path) else { return }
        do { try FileManager.default.copyItem(at: fileURL, to: backup) } catch { AppLog.write("fixed-costs backup failed: \(error)") }
    }

    private func removeStoredScales() {
        guard !keepsStoredScales else { return }
        defaults.removeObject(forKey: "growthDifficulty")
        defaults.removeObject(forKey: "shopDifficulty")
    }

    /// Keep the earned fraction of every egg and the earned level and in-level fraction of every individual, banked when costs
    /// were `old` times today's. These are progression credits, not actual usage: lifetime tokens, provider ledgers and
    /// wallet never change here.
    private func rescaleBankedGrowth(from old: Double) {
        func rescaled(_ credits: Int, base: Int) -> Int {
            let oldThreshold = max(1, Int((Double(base) * old).rounded()))
            let newThreshold = base
            let value = Double(credits) / Double(oldThreshold) * Double(newThreshold)
            let rounded = Int(min(Double(SaveTransfer.maxTokenValue), max(0, value.rounded(.down))))
            // Rounding must never turn an incomplete stage into a completed one.
            return credits < oldThreshold ? min(newThreshold - 1, rounded) : rounded
        }
        // Every cell that carries progress — not only the representative: a slot taken off the
        // representative keeps its credits, and so do boxed individuals and eggs.
        // An individual keeps its level and the fraction of it already earned; its experience is re-priced (no evolution here).
        func mon(_ m: MonState) -> MonState {
            var m = m
            let group = SpeciesGrowth.group(of: m.currentID)
            let multiplier = m.hasGrowthBoost ? PokemonBalance.repeatGrowthMultiplier : 1
            m.profile?.rebaseExperience(group: group, growthMultiplier: multiplier, from: old, to: PokemonBalance.defaultDifficulty)
            return m
        }
        func egg(_ e: EggState) -> EggState {
            var e = e
            e.usage = rescaled(e.usage, base: PokemonBalance.eggHatchThreshold)
            return e
        }
        func slot(_ s: PartySlot) -> PartySlot {
            var s = s
            s.mon = s.mon.map(mon)
            s.egg = s.egg.map(egg)
            return s
        }
        state.party = state.party.map(slot)
        state.boxes = state.boxes.map { Box(mons: $0.mons.map(mon), eggs: $0.eggs.map(slot)) }
    }

    /// 알 부화 임계. 첫 실행 안내 문구도 이 값을 보여준다.
    var eggHatchThreshold: Int { PokemonBalance.eggHatchThreshold }

    // MARK: 레벨 (#59) — 경험치 그룹·반복 보정은 이 헬퍼들만 거친다

    func group(of mon: MonState) -> ExperienceGroup { SpeciesGrowth.group(of: mon.currentID) }
    func growthMultiplier(of mon: MonState) -> Int { mon.hasGrowthBoost ? PokemonBalance.repeatGrowthMultiplier : 1 }
    func level(of mon: MonState) -> Int { mon.profile?.level ?? PokemonBalance.hatchLevel }
    private func experience(of mon: MonState) -> Int { mon.profile?.experienceTokens ?? 0 }

    /// Tokens one level costs this individual (group / repeat boost).
    private func tokensPerLevel(of mon: MonState) -> Int {
        PokemonBalance.tokensPerLevel(group: group(of: mon), growthMultiplier: growthMultiplier(of: mon))
    }
    private func experienceAtStart(of level: Int, for mon: MonState) -> Int {
        PokemonBalance.cumulativeAtStart(of: level, group: group(of: mon),
                                         growthMultiplier: growthMultiplier(of: mon))
    }
    /// Tokens still to receive before the individual reaches `level` (0 once there).
    func tokens(toLevel level: Int, of mon: MonState) -> Int {
        max(0, experienceAtStart(of: level, for: mon) - experience(of: mon))
    }

    /// The bar's numbers: experience inside the current level and what the level costs. Lv.100 is a full bar.
    func levelProgressTokens(of mon: MonState) -> (used: Int, total: Int) {
        let total = tokensPerLevel(of: mon)
        guard level(of: mon) < PokemonBalance.maxLevel else { return (total, total) }
        return (min(total, max(0, experience(of: mon) - experienceAtStart(of: level(of: mon), for: mon))), total)
    }

    /// The level at which the individual evolves next by level-up (the planned path's child), nil when it never does.
    /// Past that level already (migrated saves), the evolution comes with the next level-up.
    func nextLevelEvolutionLevel(of mon: MonState) -> Int? {
        let next = mon.plannedPathIDs.indices.contains(mon.stageIndex + 1) ? mon.plannedPathIDs[mon.stageIndex + 1] : nil
        guard let next, let evolution = RegionalEvolutions.rules(for: mon).levels.first(where: { $0.to == next })
        else { return nil }
        return max(evolution.minLevel, level(of: mon) + 1)
    }

    /// The level a disguised Ditto shows its true self: its disguise's first level evolution (Lv.20 when it has none).
    private func dittoRevealLevel(of mon: MonState) -> Int {
        SpeciesGrowth.levelEvolutions(from: mon.currentID).map(\.minLevel).min() ?? 20
    }
    private func dittoRevealDue(_ mon: MonState) -> Bool {
        mon.dittoDisguise != nil && !mon.dittoRevealed && level(of: mon) >= dittoRevealLevel(of: mon)
            && level(of: mon) > (mon.profile?.evolutionCheckedLevel ?? level(of: mon))
    }

    /// 상점 표시·결제에 쓰는 실제 가격 — 미판매면 nil.
    func price(of kind: ItemKind) -> Int? {
        kind.shopPrice
    }

    /// 알을 포함한 상점 한 줄의 실제 가격.
    func price(of entry: ShopEntry) -> Int {
        switch entry {
        case .item(let kind): return price(of: kind) ?? 0
        case .evolutionItem(let item): return price(of: item)
        case .egg(let tier): return FreshEgg.price(guaranteeing: tier)
        case .extraBox: return extraBoxPrice ?? 0
        case .megaStone(let stone): return price(of: stone)
        case .maxSoup: return maxSoupPrice
        }
    }
    /// 앱 전체 UI 문자열 — language 변경 시 자동 재렌더.
    var l: L { L(language) }

    var hasActive: Bool { state.active != nil }
    var rarity: Rarity? { state.active?.rarity }
    var currentIsShiny: Bool { state.active?.displaysShiny ?? false }   // 위장 중엔 이로치 숨김(리빌 때 공개)
    var currentNature: PokemonNature? { state.active?.nature }
    var growthMultiplier: Int? {
        state.active?.hasGrowthBoost == true ? PokemonBalance.repeatGrowthMultiplier : nil
    }

    /// 메뉴바와 플로팅 펫이 그릴 대표 종과 색.
    /// 저장된 값이라 상시 렌더링 경로가 도감 전체를 다시 접거나 불필요한 상태를 관찰하지 않는다.
    struct RepresentativeSubject: Equatable, Sendable {
        let speciesID: Int?
        let isShiny: Bool
        var form: PokemonForm? = nil
    }

    /// 관련 상태가 바뀌어 저장되는 경계에서만 갱신한다. 파티 대표 칸(개체면 현재 종·이로치·폼, 알이면 종 없음)에서만 나온다.
    private func refreshRepresentativeSubject() {
        let next = RepresentativeSubject(speciesID: currentSpeciesID, isShiny: currentIsShiny, form: currentSpriteForm)
        if representativeSubject != next { representativeSubject = next }
    }

    /// A representative evolution/hatch bubble must sit over the representative: switch now, counted as a pick.
    func showRepresentativeOnPet() {
        guard petDisplayMode == .randomParty, let id = state.representativeID else { return }
        petShown = .init(slotID: id, switchedAt: clock())
        refreshPetSubject()
    }

    /// Re-evaluate who the floating pet shows (mode, party changes, and the period via the injected clock).
    func refreshPetSubject() {
        let repID = state.representativeID ?? ""   // normalizeParty keeps it non-nil
        let shown = PetSubjectPicker.pick(
            mode: petDisplayMode, party: state.party.map { .init(id: $0.id, isEgg: $0.mon == nil) },
            representativeID: repID, lastShown: petShown, now: clock(),
            random: { [self] n in Int(rng.next() % UInt64(n)) })
        petShown = shown
        if petSlotID != shown.slotID { petSlotID = shown.slotID }
        let next: RepresentativeSubject
        if shown.slotID != repID, let mon = state.party.first(where: { $0.id == shown.slotID })?.mon {
            next = RepresentativeSubject(speciesID: mon.currentID, isShiny: mon.displaysShiny,
                                         form: mon.specialLook ?? PokemonForm.resolved(speciesID: mon.currentID, form: mon.form))
        } else {
            next = representativeSubject   // representative (an egg included); the picker never picks a non-representative egg
        }
        if petSubject != next { petSubject = next }
    }

    // 알 인큐베이션 (active 없을 때)
    var isEgg: Bool { state.active == nil }
    var eggStarted: Bool { state.eggUsage > 0 }
    var eggProgress: Double { min(1, max(0, Double(state.eggUsage) / Double(eggHatchThreshold))) }
    var eggTokensToHatch: Int { max(0, eggHatchThreshold - state.eggUsage) }
    /// 알이 부화 준비(100%)가 되었으나 PokéAPI 요청/후보 선택 실패로 다음 갱신을 기다리는 상태.
    private(set) var isHatchRetryDelayed = false

    var displayName: String {
        guard let a = state.active, let line = currentLine else { return l.partyEgg }
        if let mega = a.megaEntry {
            return MegaEvolutions.label(mega, language: state.language, speciesName: line.localizedName(a.currentID, state.language))
        }
        if let gmax = a.gmaxEntry {
            return Gigantamax.label(gmax, language: state.language, speciesName: line.localizedName(a.currentID, state.language))
        }
        return formDisplayName(line.localizedName(a.currentID, state.language),
                               speciesID: a.currentID, form: currentForm)
    }
    var currentSpeciesID: Int? { state.active?.currentID }
    /// What the representative's sprite draws: the mega / gmax look while it has one, else `currentForm`.
    var currentSpriteForm: PokemonForm? { state.active?.specialLook ?? currentForm }
    var currentForm: PokemonForm? {
        PokemonForm.resolved(speciesID: currentSpeciesID ?? 0, form: state.active?.form)
    }
    var isFinalStage: Bool {
        guard let a = state.active, let line = currentLine else { return false }
        return line.tree.node(withID: a.currentID)?.children.isEmpty ?? true
    }
    var progress: Double { state.active.map(growthProgress(of:)) ?? 0 }
    /// Growth-bar fraction of any party mon (not only the representative): progress inside its current level.
    func growthProgress(of mon: MonState) -> Double {
        let (used, total) = levelProgressTokens(of: mon)
        return min(1, max(0, Double(used) / Double(max(1, total))))
    }
    /// Follow the companion being raised, even when a Pokédex representative is pinned.
    var menuGrowthText: String {
        let progress = state.active.map(levelProgressTokens(of:))
        let total = isEgg ? eggHatchThreshold : progress?.total ?? 1
        let credits = isEgg ? state.eggUsage : progress?.used ?? 0
        let used = min(max(0, credits), total)
        // Match Home's integer flooring without losing exact boundaries to Double rounding.
        let percent = total > 0 ? used * 100 / total : 0
        return l.menuGrowthProgress(percent, isEgg: isEgg)
    }

    /// 도감에는 영구 보존된 졸업 개체와 현재 키우는 포켓몬을 함께 표시한다.
    /// 현재 개체는 영속 dex 에 중복 저장하지 않고 화면용 항목으로 합성한다. 졸업 시 active 가 사라지고
    /// 같은 개체의 영구 DexEntry 가 추가되므로 목록 개수는 그대로 유지된다.
    private var activeDexEntry: DexEntry? {
        guard let active = state.active else { return nil }
        var entry = DexEntry(
            id: "active-\(active.baseID)-\(active.currentID)",
            baseID: active.baseID,
            finalID: active.currentID,
            chainOrder: active.pathIDs,
            rarity: active.rarity,
            caughtAt: nil,
            isShiny: currentIsShiny,   // 위장 메타몽은 리빌 전까지 이로치를 숨긴다(판정 단일 소스)
            nature: active.nature,
            profile: active.profile,
            names: currentLine.map { line in
                Dictionary(uniqueKeysWithValues:
                    active.pathIDs.compactMap { id in line.names[id].map { (id, $0) } })
            },
            form: active.form,
            prayers: active.prayers
        )
        entry.originalTrainer = active.originalTrainer
        return entry
    }

    var dexEntries: [DexEntry] {
        guard let activeDexEntry else { return state.registeredEntries }
        return state.registeredEntries + [activeDexEntry]
    }

    var hasRegisteredSpecies: Bool { !dexEntries.isEmpty }

    /// 합성된 현재 포켓몬 항목인지 판별한다. caughtAt 이 없는 구버전 졸업 항목과 혼동하지 않는다.
    func isActiveDexEntry(_ entry: DexEntry) -> Bool {
        entry.id == activeDexEntry?.id
    }

    /// 도감 항목 표시 순서 — 현재 키우는 포켓몬을 맨 앞에 고정하고, 졸업 항목은 **기록 시각 최신순**.
    ///
    /// 과거에는 희귀도 내림차순이 먼저였다(종 단위 도감의 규칙). 로그는 시간순 기록이라 희귀도로
    /// 먼저 묶으면 방금 졸업한 개체가 며칠 전에 잡은 상위 희귀도 밑에 묻힌다. 희귀도로 좁히는 일은
    /// 이제 필터 캡슐과 도감이 담당한다.
    ///
    /// caughtAt 이 없는 구버전 항목은 .distantPast 로 묶여 맨 뒤에 온다(그들끼리의 순서는 미정).
    var dexEntriesSorted: [DexEntry] {
        let graduated = state.registeredEntries.sorted {
            ($0.caughtAt ?? .distantPast) > ($1.caughtAt ?? .distantPast)
        }
        guard let activeDexEntry else { return graduated }
        return [activeDexEntry] + graduated
    }

    enum DexSortOption: String, CaseIterable, Identifiable, Sendable {
        case numberAsc
        case numberDesc
        case nameAsc
        case nameDesc

        var id: String { rawValue }
    }

    /// 도감 한 칸 — 메인 목록은 종별, 폼이 있는 종의 상세 목록은 폼별로 중복 기록을 합친다.
    /// **종 정보만 담는다** — 성격·획득 횟수처럼 개체에 딸린 것은 박스가 개체 단위로 보여준다.
    struct DexSpecies: Sendable {
        let id: Int                     // speciesID = 도감 번호(정렬 키)
        let name: String
        let rarity: Rarity
        let isShiny: Bool               // 이 종을 이로치로 보유한 적이 있는가
        /// 이 종이 현재 키우는 개체의 **현재 형태**인가. 지나온 진화 단계에는 서지 않는다.
        let isRaising: Bool
        var form: PokemonForm? = nil
        var names: [String: String]? = nil
        var hasNormal = false

        /// Species IDs remain Pokédex numbers; selection also includes the form.
        var collectionID: String {
            guard let form else { return String(id) }
            return "\(id)-\(form.rawValue)"
        }
    }

    private struct DexKey: Hashable {
        let speciesID: Int
        let form: PokemonForm?

        init(_ speciesID: Int, form: PokemonForm?, groupForms: Bool) {
            self.speciesID = speciesID
            self.form = groupForms ? PokemonForm.resolved(speciesID: speciesID, form: form) : nil
        }
    }

    /// 종 하나가 모으는 것 — 누적 전용. 병렬 딕셔너리를 여러 개 두면 키 집합이 서로 어긋날 수 있고
    /// (한쪽에만 써서 그 종이 조용히 사라지거나), 읽는 쪽에 도달 불가한 기본값이 생긴다. 하나로 묶어
    /// 두 여지를 함께 없앤다.
    private struct DexAccumulator {
        /// 첫 발견 때 확정 — 같은 종은 항상 같은 base 라인에서 오므로 갱신할 값이 없다.
        let rarity: Rarity
        var names: [String: String]?
        var isShiny = false
        var hasNormal = false
    }

    /// 도감 목록 — 보유 종만, 도감 번호 오름차순.
    ///
    /// 포함 종 = 졸업분 `chainOrder` ∪ 현재 개체의 **도달분** `pathIDs[0...stageIndex]`.
    /// `plannedPathIDs`(사전 선택된 전체 경로)는 미도달 단계를 포함하므로 절대 쓰지 않는다 — 쓰면
    /// 아직 진화하지 않은 종이 보유로 잡힌다.
    var dexSpecies: [DexSpecies] {
        collectedDexSpecies(groupForms: false)
    }

    /// Sprite → Pokédex detail link targets (species number → dex cell `collectionID`). Only species
    /// in the dex have a key, so eggs, unreached evolutions and uncaught species are not clickable.
    /// The main dex does not split forms (the form is picked on the detail page), so a
    /// species number maps to exactly one cell.
    var dexLinkTargets: [Int: String] {
        dexSpecies.reduce(into: [:]) { links, species in links[species.id] = species.collectionID }
    }

    /// Collected form summaries for the detail picker; missing forms remain visible but disabled.
    func formSpecies(speciesID: Int) -> [DexSpecies] {
        guard PokemonForm.hasForms(speciesID: speciesID) else { return [] }
        return collectedDexSpecies(groupForms: true).filter { $0.id == speciesID }
    }

    // MARK: 세대(지역) 도감 완성 추적

    /// Owned species reduced to the (dex number, shiny) pairs the generation math needs.
    private var ownedDexForProgress: [(id: Int, isShiny: Bool)] {
        dexSpecies.map { (id: $0.id, isShiny: $0.isShiny) }
    }

    /// Per-region owned/total progress, in National Dex order. Drives the Pokédex generation chips.
    var dexCompletions: [DexCompletion] {
        DexProgress.regionCompletions(owned: ownedDexForProgress)
    }

    /// National (Gen 1–9) progress for the Pokédex header.
    var nationalDexProgress: (owned: Int, shinyOwned: Int, total: Int) {
        DexProgress.nationalProgress(owned: ownedDexForProgress)
    }

    /// Every completion badge currently earned — derived, never persisted (ownership only grows).
    var earnedDexBadges: [DexBadge] {
        DexProgress.earnedBadges(owned: ownedDexForProgress,
                                 unownFormsCollected: state.collectedForms(speciesID: PokemonForm.unownSpeciesID).count)
    }

    /// Fire a one-time completion notification for every badge earned since the last check.
    /// Idempotent: a badge already in `notifiedDexCompletions` never re-fires. Does not persist on its
    /// own — `save()` calls it just before encoding, so the recorded keys are written in the same pass.
    /// Guarded on seeding so pre-feature completions are announced by `seedDexCompletionsIfNeeded`, not here.
    func checkDexCompletions() {
        guard state.dexCompletionsSeeded else { return }
        let newly = DexProgress.newlyEarnedBadges(earned: earnedDexBadges,
                                                  alreadyNotified: state.notifiedDexCompletions)
        for badge in newly {
            let (title, body) = dexCompletionNotification(badge)
            notifyCompanionEvent(title, body)
            state.notifiedDexCompletions.insert(badge.notificationKey)
        }
    }

    /// On first run after this feature ships, record already-earned badges as announced *without*
    /// firing — a player who finished a region months ago should not get a notification burst.
    private func seedDexCompletionsIfNeeded() {
        guard !state.dexCompletionsSeeded else { return }
        state.dexCompletionsSeeded = true
        let keys = earnedDexBadges.map(\.notificationKey)
        // A fresh or just-reset save owns nothing — don't rewrite the state file just to seed an empty
        // set (that would clobber the "corrupt original moved aside, not recreated" invariant). The
        // seeded flag then persists on the next natural save; re-seeding meanwhile is idempotent.
        guard !keys.isEmpty else { return }
        state.notifiedDexCompletions.formUnion(keys)
        save()
    }

    private func dexCompletionNotification(_ badge: DexBadge) -> (title: String, body: String) {
        switch badge {
        case .region(let r):
            return (l.notifDexRegionCompleteTitle(l.regionName(r)), l.notifDexRegionCompleteBody(l.regionName(r)))
        case .regionShiny(let r):
            return (l.notifDexRegionShinyCompleteTitle(l.regionName(r)), l.notifDexRegionShinyCompleteBody(l.regionName(r)))
        case .unown:
            return (l.notifDexUnownCompleteTitle, l.notifDexUnownCompleteBody)
        case .national:
            return (l.notifDexNationalCompleteTitle, l.notifDexNationalCompleteBody)
        case .nationalShiny:
            return (l.notifDexNationalShinyCompleteTitle, l.notifDexNationalShinyCompleteBody)
        }
    }

    private func collectedDexSpecies(groupForms: Bool) -> [DexSpecies] {
        // 종별 누적을 한 번에 훑는다(뷰가 body 에서 1회 소비 — 메모이즈 없이 충분).
        var acc: [DexKey: DexAccumulator] = [:]
        for entry in state.registeredEntries {
            for id in entry.chainOrder {
                let key = DexKey(id, form: entry.form, groupForms: groupForms)
                var a = acc[key] ?? DexAccumulator(rarity: entry.rarity)
                if let n = entry.names?[id] { a.names = n }   // 이름 없는 구버전 항목이 덮어쓰지 않게
                if entry.isShiny { a.isShiny = true } else { a.hasNormal = true }
                acc[key] = a
            }
        }
        if let active = state.active {
            // 도달분만 — stageIndex 가 pathIDs 범위 안임은 두 입구가 보장한다:
            // MonState.init(from:) 의 clamp, 그리고 SaveTransfer 의 가져오기 정규화.
            for id in active.pathIDs.prefix(active.stageIndex + 1) {
                let key = DexKey(id, form: active.form, groupForms: groupForms)
                var a = acc[key] ?? DexAccumulator(rarity: active.rarity)
                if let n = currentLine?.names[id] { a.names = n }
                if currentIsShiny { a.isShiny = true } else { a.hasNormal = true }   // 위장 중 숨김 규칙 재사용
                acc[key] = a
            }
        }
        return acc.sorted {
            ($0.key.speciesID, PokemonForm.sortOrder($0.key.form, speciesID: $0.key.speciesID))
                < ($1.key.speciesID, PokemonForm.sortOrder($1.key.form, speciesID: $1.key.speciesID))
        }.map { key, a in
            let name = a.names.flatMap { state.language.resolveName($0) } ?? "#\(key.speciesID)"
            return DexSpecies(
                id: key.speciesID,
                name: groupForms ? formDisplayName(name, speciesID: key.speciesID, form: key.form) : name,
                rarity: a.rarity,
                isShiny: a.isShiny,
                isRaising: key.speciesID == state.active?.currentID && (!groupForms || key.form == currentForm),
                form: key.form,
                names: a.names,
                hasNormal: a.hasNormal)
        }
    }

    /// The one search rule used by the Pokédex grid. A query matches a Pokédex number (`25` or `#25`) or part of any stored name
    /// in any language, ignoring case and diacritics ("flabebe" finds Flabébé).
    struct DexSearchMatcher: Sendable {
        private let query: String
        private let number: Int?

        /// `nil` for a blank query, which filters nothing out.
        init?(_ rawQuery: String) {
            let trimmed = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return nil }
            query = trimmed
            number = Int(trimmed.hasPrefix("#") ? String(trimmed.dropFirst()) : trimmed)
        }

        func matches(_ species: DexSpecies) -> Bool {
            matches(ids: [species.id], names: [species.name] + (species.names.map { Array($0.values) } ?? []))
        }

        /// The number rule alone, for cells of species not owned (their name is never shown or searched).
        func matches(number: Int) -> Bool { matches(ids: [number], names: []) }

        private func matches(ids: [Int], names: [String]) -> Bool {
            if let number, ids.contains(number) { return true }
            // Partial numbers keep working: "25" also finds #125, "#25" finds #25 and #250.
            if ids.contains(where: { "#\($0)".contains(query) }) { return true }
            return names.contains { $0.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
        }
    }

    /// Filters and sorts DexSpecies for the Pokédex grid.
    func filteredDexSpecies(
        query: String = "",
        shinyOnly: Bool = false,
        region: PokedexRegion? = nil,
        sort: DexSortOption = .numberAsc
    ) -> [DexSpecies] {
        filteredDexSpecies(of: dexSpecies, query: query, shinyOnly: shinyOnly, region: region, sort: sort)
    }

    private func filteredDexSpecies(of species: [DexSpecies], query: String, shinyOnly: Bool,
                                    region: PokedexRegion?, sort: DexSortOption) -> [DexSpecies] {
        var result = species
        if let region {
            let range = region.dexRange
            result = result.filter { range.contains($0.id) }
        }
        if shinyOnly {
            result = result.filter { $0.isShiny }
        }
        if let matcher = DexSearchMatcher(query) {
            result = result.filter { matcher.matches($0) }
        }
        return sortDexSpecies(result, by: sort)
    }

    /// Every cell of the Pokédex grid: owned species (filtered and sorted by `filteredDexSpecies`) plus a
    /// missing cell for each number of the National Dex not owned. `ownership` keeps only owned or only missing
    /// cells. The shiny filter applies to owned species only, so it leaves no missing cells; a name query
    /// matches owned species only. `type` keeps cells whose number has that type in `typeTable`.
    func dexCells(query: String, ownership: DexOwnership, type: PokemonType?, shinyOnly: Bool,
                  region: PokedexRegion?, sort: DexSortOption,
                  typeTable: [Int: [PokemonType]] = SpeciesTypes.table) -> [DexCell] {
        let all = dexSpecies
        // A number missing from the table never matches a type (species outside the National Dex, or an empty table).
        // ponytail: the table is keyed by number (base form), so a species whose forms differ in type
        // (Rotom #479, ...) matches only its base-form types; widen with a per-form table.
        func hasType(_ number: Int) -> Bool {
            guard let type else { return true }
            return typeTable[number]?.contains(type) ?? false
        }
        let owned = ownership == .missing ? [] : filteredDexSpecies(of: all, query: query, shinyOnly: shinyOnly, region: region, sort: sort)
            .filter { hasType($0.id) }
            .map { DexCell.owned(id: $0.id, collectionID: $0.collectionID, isShiny: $0.isShiny) }
        guard ownership != .owned, !shinyOnly else { return owned }
        let ownedIDs = Set(all.map(\.id))
        let matcher = DexSearchMatcher(query)
        let missing = (region?.dexRange ?? PokedexRegion.nationalRange)
            .filter { !ownedIDs.contains($0) && hasType($0) && (matcher?.matches(number: $0) ?? true) }
            .map { DexCell.missing(number: $0) }
        switch sort {
        case .numberAsc: return (owned + missing).sorted { $0.number < $1.number }
        case .numberDesc: return (owned + missing).sorted { $0.number > $1.number }
        case .nameAsc, .nameDesc: return owned + missing
        }
    }

    /// Sorts DexSpecies by the given option.
    func sortDexSpecies(_ species: [DexSpecies], by sort: DexSortOption) -> [DexSpecies] {
        switch sort {
        case .numberAsc:
            return species.sorted { $0.id < $1.id }
        case .numberDesc:
            return species.sorted { $0.id > $1.id }
        case .nameAsc:
            return species.sorted {
                let cmp = $0.name.localizedCompare($1.name)
                return cmp == .orderedAscending ? true : (cmp == .orderedSame ? $0.id < $1.id : false)
            }
        case .nameDesc:
            return species.sorted {
                let cmp = $0.name.localizedCompare($1.name)
                return cmp == .orderedDescending ? true : (cmp == .orderedSame ? $0.id < $1.id : false)
            }
        }
    }

    /// Refresh legacy names once, including saves that retained only app-supported languages.
    ///
    /// 격자는 저장된 이름만 읽으므로 백필이 없으면 칸이 종 번호(`#41`)로 남는다. 도감을 열기 전에
    /// 이름을 채워 둔다.
    /// 라인 조회는 `PokeAPIClient` 가 base 단위로 캐시하므로 같은 라인이 여러 항목이어도 네트워크는 1회.
    /// 오프라인이면 `dexResolveChainNames` 가 저장 없이 폴백만 돌려주므로 다음 진입에서 다시 시도한다.
    func backfillMissingDexNames() async {
        for entry in state.registeredEntries where entry.needsNamesRefresh {
            _ = await dexResolveChainNames(entry)   // 성공분만 내부에서 저장
        }
    }

    /// 도감 항목 진화 체인 각 종의 이름(speciesID → 현재 언어 이름). 저장돼 있으면 즉시(네트워크 0),
    /// 없으면 nil(뷰가 async 조회로 폴백).
    func dexStoredChainNames(_ entry: DexEntry) -> [Int: String]? {
        guard let names = entry.names, !names.isEmpty else { return nil }
        return names.compactMapValues { state.language.resolveName($0) }
    }

    /// Refresh missing/legacy multilingual names; current versions require no lookup.
    /// Offline, keep saved names and use species numbers only where no name is available.
    /// 반환은 chainOrder 전 종을 채운 [speciesID: 현재 언어 이름].
    private func dexNameLine(baseID: Int) async throws -> EvoLine {
        if let request = dexNameRequests[baseID] { return try await request.value }
        let provider = self.provider
        let request = Task { try await provider.line(baseSpeciesID: baseID) }
        dexNameRequests[baseID] = request
        defer { dexNameRequests[baseID] = nil }
        return try await request.value
    }

    func dexResolveChainNames(_ entry: DexEntry) async -> [Int: String] {
        // Another row of this evolution line may already have refreshed the stored entry.
        let entry = state.registeredEntries.first { $0.id == entry.id } ?? entry
        if !entry.needsNamesRefresh, let stored = dexStoredChainNames(entry) { return stored }
        let oldNames = dexStoredChainNames(entry) ?? [:]
        guard let line = try? await dexNameLine(baseID: entry.baseID) else {
            return Dictionary(uniqueKeysWithValues: entry.chainOrder.map { ($0, oldNames[$0] ?? "#\($0)") })
        }
        // Preserve usable older names if a response is partial. Only a complete chain gets
        // the new version, so partial/offline responses remain eligible for retry.
        func refreshed(_ original: DexEntry) -> DexEntry {
            var result = original
            var merged = original.names ?? [:]
            for id in original.chainOrder {
                if let incoming = line.names[id], !incoming.isEmpty {
                    merged[id] = (merged[id] ?? [:]).merging(incoming) { _, new in new }
                }
            }
            result.names = merged.isEmpty ? nil : merged
            if original.chainOrder.allSatisfy({ line.names[$0]?.isEmpty == false }) {
                result.namesVersion = DexEntry.currentNamesVersion
            }
            return result
        }
        // One successful lookup also refreshes duplicate catches of the same evolution line.
        for index in state.dex.indices where state.dex[index].baseID == entry.baseID
            && state.dex[index].needsNamesRefresh {
            state.dex[index] = refreshed(state.dex[index])
        }
        state.updateEveryMon { mon in
            guard mon.baseID == entry.baseID else { return }
            let current = DexEntry(mon, id: nil)
            guard current.needsNamesRefresh else { return }
            let updated = refreshed(current)
            mon.names = updated.names
            mon.namesVersion = updated.namesVersion
        }
        save()
        let chainNames = refreshed(entry).names ?? [:]
        return Dictionary(uniqueKeysWithValues: entry.chainOrder.map { id in
            (id, chainNames[id].flatMap { state.language.resolveName($0) } ?? "#\(id)")
        })
    }

    // MARK: 갱신 (AppDelegate 가 UsageStore 값으로 호출)

    /// `timeSinceLastUsage` is ignored (the companion no longer sulks); kept so existing callers compile.
    func update(todayTokensByProvider: [String: Int], todayDate: String, monthTotal: Int,
                burnTier: BurnTier, limitWarning: Bool, hasUsageData: Bool,
                timeSinceLastUsage: TimeInterval? = nil) {
        let todayTokens = todayTokensByProvider.values.reduce(0, +)
        // `hasUsageData`는 표시용 snapshot 존재 여부이고, 이 map은 오늘 날짜가 확인된
        // provider 데이터만 담는다. stale snapshot이나 today == nil carrier만 있는 refresh는
        // ledger의 기준점을 움직일 수 있는 관측으로 취급하지 않는다.
        let hasCurrentProviderData = hasUsageData && !todayTokensByProvider.isEmpty
        // The ended day is judged before this tick's tokens land (Pokérus multiplies by the post-judgment state).
        var pokerusJudged = false
        func judgePokerus(tokensUsedNow: Bool) {
            guard !pokerusJudged, hasCurrentProviderData, Pokerus.isDay(todayDate) else { return }
            pokerusJudged = true
            advancePokerus(todayDate: todayDate, tokensUsedNow: tokensUsedNow)
        }
        if !state.installBaselineSet {
            // 설치 기준선 — 실제 데이터가 도착한 시점의 today 를 baseline 으로(이전 사용량 미카운트).
            // 데이터 도착 전(기동 직후 빈 새로고침)에는 잡지 않는다.
            guard hasCurrentProviderData else {
                // 세이브 불러오기가 baseline 판정을 이 경로에 넘겼을 수 있다(SaveTransfer.rebasedForThisDevice).
                // 그 경우 개체는 이미 들어와 있으므로 알로 표시하면 안 되고, 진화 라인 로드도 계속 재시도해야
                // 한다 — 새 Mac 은 AI CLI 를 처음 쓸 때까지 hasUsageData 가 false 라 여기서 막히면 그날 내내
                // 알로 보인다(재시작해도 동일).
                displayState = state.active == nil ? .egg : .idle
                kickLineLoadIfNeeded()
                return
            }
            state.installBaselineSet = true
            state.claimedTodayTokensByProvider = todayTokensByProvider
            state.lastDate = todayDate
            save()
        } else {
            // `today == nil` carrier만 남거나 파싱이 실패한 refresh는 현재 map이 비어 있을 수
            // 있다. 그런 관측으로 날짜·ledger를 움직이면 다음 정상 snapshot을 당일 전체 신규
            // 사용량으로 오인할 수 있으므로, 유효한 사용량이 있는 refresh만 ledger를 갱신한다.
            if hasCurrentProviderData {
                let dateChanged = todayDate != state.lastDate
                if state.claimedTodayTokensByProvider == nil {
                    // 구버전 세이브에는 aggregate high-water mark만 있어 프로바이더별로 분해할 수 없다.
                    // 첫 유효 관측을 새 장부의 기준점으로만 저장해 과거 사용량을 소급 지급하지 않는다.
                    state.claimedTodayTokensByProvider = todayTokensByProvider
                    state.lastDate = todayDate
                    AppLog.write("companion provider ledger seeded date=\(todayDate) providers=\(todayTokensByProvider.keys.sorted().joined(separator: ","))")
                } else if dateChanged {
                    // 일자별 snapshot은 서로 비교할 수 없다. 새 날짜에는 이전 날짜의 ledger를
                    // 기준으로 삼지 않고, 현재 날짜의 누적값 전체를 새 날짜 사용량으로 적립한다.
                    // 단, 위의 nil migration 경로는 구버전 aggregate를 분해할 수 없으므로 seed만 한다.
                    //
                    // 이전 날짜에 이미 알려진 provider가 첫 새로고침에서 빠질 수 있다(오늘 데이터
                    // 없음, stale 응답, 일시 실패). 그 provider를 아예 ledger에서 제거하면 같은
                    // 날짜에 복구될 때 현재 누적값을 "이미 적립한 값"으로 seed해 사용량이 누락된다.
                    // 이전 날짜의 숫자는 비교에 사용할 수 없으므로, 알려진 provider의 새 날짜 기준을
                    // 0으로 열어 둔다. 이후 복구된 현재 날짜 값은 그 날짜의 실제 사용량으로 적립되고,
                    // 같은 날짜의 부분 응답에서는 이 기준을 그대로 보존한다.
                    state.lastDate = todayDate
                    var newLedger = Dictionary(uniqueKeysWithValues:
                        state.claimedTodayTokensByProvider!.keys.map { ($0, 0) })
                    for (providerID, current) in todayTokensByProvider {
                        newLedger[providerID] = current
                    }
                    state.claimedTodayTokensByProvider = newLedger
                    let delta = todayTokensByProvider.values.reduce(0, +)
                    judgePokerus(tokensUsedNow: delta > 0)
                    if delta > 0 {
                        grantDailyFriendship(todayDate: todayDate)
                        countSegments(delta: delta)   // before the level-up is judged (#70)
                        state.usedSinceInstall += delta
                        if state.active == nil {
                            state.eggUsage += delta
                        } else {
                            applyUsage(delta)
                        }
                        shareExperience(delta)
                    }
                } else {
                    var ledger = state.claimedTodayTokensByProvider ?? [:]
                    var delta = 0
                    for (providerID, current) in todayTokensByProvider {
                        guard let previous = ledger[providerID] else {
                            // 새로 관측된 프로바이더의 과거 로그를 소급하지 않는다. 이후 refresh부터
                            // 해당 프로바이더의 증가분을 추적할 수 있도록 현재 값을 seed한다.
                            ledger[providerID] = current
                            continue
                        }
                        if current < previous {
                            // 전체 합계가 아니라 해당 프로바이더의 line만 rebase한다. 다른 프로바이더가
                            // 이번 refresh에서 보고하지 않았거나 carrier snapshot만 남은 경우에는 map에
                            // line 자체가 없으므로 기존 기준값을 건드리지 않는다.
                            ledger[providerID] = current
                            AppLog.write("companion usage regression provider=\(providerID) date=\(todayDate) previous=\(previous) current=\(current) drop=\(previous - current) — rebased provider ledger")
                            continue
                        }
                        delta += current - previous
                        ledger[providerID] = current
                    }
                    state.claimedTodayTokensByProvider = ledger
                    judgePokerus(tokensUsedNow: delta > 0)
                    if delta > 0 {
                        grantDailyFriendship(todayDate: todayDate)
                        countSegments(delta: delta)   // before the level-up is judged (#70)
                        state.usedSinceInstall += delta
                        if state.active == nil {
                            state.eggUsage += delta   // 알 인큐베이션 누적
                        } else {
                            applyUsage(delta)
                        }
                        shareExperience(delta)
                    }
                }
            }
        }
        judgePokerus(tokensUsedNow: false)
        // 이벤트(진화/졸업/부화) 창 만료 — .levelUp 창이 끝날 때 문구 플래그를 함께 정리한다.
        // justEvolvedTo 는 여기(창 만료)에서만 지운다: 과거엔 매 update() 초입에 무조건 nil 로 밀어,
        // 진화 후 4초 창 도중 update 틱이 끼면 "…(으)로 진화했다!"→"성장했다!"로 되돌아갔다(회귀 #4).
        if let until = eventUntil, clock() > until {
            justGraduated = nil; justEvolvedTo = nil; eventUntil = nil
        }
        if state.active == nil, state.installBaselineSet, !isHatching {
            if state.eggUsage >= eggHatchThreshold {
                // ready egg 는 부화를 우선한다. 같은 틱에 프리패치와 별도 Task 로 경쟁시키면
                // 프리패치 락을 본 부화가 반환하고 실패 상태도 놓칠 수 있다.
                Task { await hatchIfNeeded() }
            } else {
                // 임계 전에는 종 pre-roll + 라인/스프라이트 예열(부화 순간 딜레이 제거).
                Task { await ensureEggPrefetch() }
            }
        }
        // active 인데 라인 미로딩(앱 재시작) → 로드
        if state.active != nil, currentLine == nil, !isHatching {
            Task { await loadCurrentLine() }
        }
        // 위장 메타몽이 첫 진화 레벨 도달 → 리빌(재시작 등 applyUsage 킥을 못 탄 경우 백업 트리거)
        if let a = state.active, currentLine != nil, !isHatching, !isRevealingDitto, dittoRevealDue(a) {
            Task { await revealDitto() }
        }
        if isExpShareEnabled, !isSharingPartyProgress { Task { await settleSharedParty() } }
        displayState = computeState(burnTier: burnTier, limitWarning: limitWarning,
                                    hasUsageData: hasUsageData, today: todayTokens)
        save()
        autoSnapshotIfNeeded()
    }

    /// 토큰 증분을 현재 포켓몬에 경험치로 적용 — 레벨이 오르면 레벨 진화.
    /// 라인 미로딩(재시작 직후·오프라인)이어도 사용량은 항상 적립한다 — 여기서 드롭하면
    /// 프로바이더별 ledger 는 이미 전진해 델타가 영구 유실된다. 진화 판정만 라인 로드 후로 미룬다
    /// (`evolutionCheckedLevel` 이 판정이 못 본 레벨업을 기억한다).
    func applyUsage(_ delta: Int) {
        guard var a = state.active else { return }
        let (group, multiplier) = (group(of: a), growthMultiplier(of: a))
        if let profile = a.profile { a.profile?.evolutionCheckedLevel = profile.evolutionCheckedLevel ?? profile.level }
        let experience = a.pokerusExperience(delta)
        a.profile?.receiveExperience(experience, group: group, growthMultiplier: multiplier)
        if let details = pokemonDetailsByID[a.currentID] { a.profile?.enrich(with: details) }
        state.active = a
        guard let line = currentLine else { save(); return }
        evolveByLevel(in: line)
        save()
    }

    /// Evolve along the planned path while the level has reached the next level evolution's minimum. Only a level-up
    /// the check has not seen yet starts it (a migrated save already past its level waits for the next one), and one
    /// update may pass several evolution levels (Lv.5 -> Lv.40 Bulbasaur is Venusaur). Evolutions that are not level-ups
    /// are not in the table, so those species only gain levels.
    private func evolveByLevel(in line: EvoLine) {
        guard let start = state.active, let profile = start.profile else { return }
        let level = profile.level
        let armed = level > (profile.evolutionCheckedLevel ?? level)
        let leveledUp = armed
        // A hidden condition (#68) also fires at Lv.100 on any update: no further level-up can come (D18).
        let hiddenArmed = armed || level >= PokemonBalance.maxLevel
        var guardCount = 0
        while hiddenArmed, let a = state.active, guardCount < 50 {
            guardCount += 1
            // 위장체는 부화 때는 다형태지만, 에셋 정규화/마이그레이션 뒤 leaf가 될 수 있다.
            // 따라서 위장 종은 진화 대신 먼저 리빌한다(리빌이 확정되면 판정 레벨을 그쪽에서 올린다).
            if a.dittoDisguise != nil, !a.dittoRevealed {
                if dittoRevealDue(a) {
                    if !isRevealingDitto { Task { await revealDitto() } }
                    return
                }
                break
            }
            if a.heldItem == .everstone || a.hasSpecialLook { break }   // mega and gmax individuals do not evolve (D47, D48)   // the Everstone keeps the individual as it is; the checked level still advances
            guard let node = line.tree.node(withID: a.currentID), !node.children.isEmpty else { break }
            var next = armed ? plainLevelChild(of: a, in: node, level: level) : nil
            let isHidden = next == nil
            if next == nil { next = hiddenChild(of: a, in: node, level: level, isRepresentative: true) }
            guard let next else { break }
            let oldName = formDisplayName(line.localizedName(a.currentID, state.language),
                                          speciesID: a.currentID, form: a.form)
            let shed = isHidden ? nil : shedEdge(from: a, level: level)
            if isHidden {
                state.active = evolvedByHidden(a, to: next)
                loadDetailsIfMissing(for: next.speciesID)
            } else {
                state.active!.pathIDs = Array(a.pathIDs.prefix(a.stageIndex + 1)) + [next.speciesID]
                state.active!.stageIndex += 1
                state.active!.adoptFormOfEvolution(to: next.speciesID)
                replanIfRedirected(&state.active!, at: next)
                if let details = pokemonDetailsByID[next.speciesID] {
                    state.active!.profile?.enrich(with: details)
                } else if detailProvider != nil {
                    Task { await self.loadPokemonDetails(speciesID: next.speciesID) }
                }
            }
            let newName = formDisplayName(line.localizedName(next.speciesID, state.language),
                                          speciesID: next.speciesID, form: state.active?.form)   // the evolved form (e.g. Basculegion female)
            celebrateRepresentativeEvolution(from: oldName, to: newName)
            if let shed { spawnShedinja(shed, from: a, level: level) }
        }
        // A held level-up item evolves on a level-up, or at Lv.100 on any update (no further level-up can come).
        if leveledUp || level >= PokemonBalance.maxLevel { evolveByHeldItem(in: line) }
        state.active?.profile?.evolutionCheckedLevel = level
        if level >= PokemonBalance.maxLevel { reachMaxLevel(in: line) }
    }

    /// The child the planned path takes by a plain level evolution at `level`, nil when the planned child is not one.
    /// A planned child missing from the line is repaired first (the plan is rolled at hatch).
    private func plainLevelChild(of a: MonState, in node: EvoNode, level: Int) -> EvoNode? {
        let due = RegionalEvolutions.rules(for: a).levels.filter { level >= $0.minLevel }
        guard !due.isEmpty else { return nil }
        var next: EvoNode
        let takeable = takeableChildren(of: node, form: a.form)
        if a.plannedPathIDs.indices.contains(a.stageIndex + 1),
           let planned = takeable.first(where: { $0.speciesID == a.plannedPathIDs[a.stageIndex + 1] }) {
            next = planned
        } else {
            // The plan is missing from the line, or points to a branch this individual cannot take (a regional / plain mix-up).
            guard !takeable.isEmpty else { return nil }
            next = pickPlannedChild(node, baseID: a.baseID, form: a.form)
            let fallbackRoute = [node.speciesID] + makeEvolutionPlan(from: next, baseID: a.baseID, form: a.form)
            let repaired = Self.repairedPlan(realizedPath: a.pathIDs, stageIndex: a.stageIndex,
                                             fallbackRoute: fallbackRoute)
            state.active!.plannedPathIDs = repaired
            state.active!.totalForms = repaired.count
            AppLog.write("evolve: repaired invalid planned path for base \(a.baseID)")
        }
        next = levelChild(instead: next, from: a.currentID, in: node, level: level)
        return due.contains(where: { $0.to == next.speciesID }) ? next : nil
    }

    /// The representative evolved: celebration, "evolved" status window, pet bubble and notification.
    func celebrateRepresentativeEvolution(from oldName: String, to newName: String) {
        justEvolvedTo = newName
        fireCelebration(.evolve)
        // 짧은 levelUp 창 — 진화 순간 "…(으)로 진화했다!" 문구 노출(hatch/graduate 와 동일 패턴).
        // 이게 없으면 computeState 가 .levelUp 을 안 내 statusEvolved 가 도달 불가(dead code)였다.
        eventUntil = clock().addingTimeInterval(4)
        showRepresentativeOnPet()
        notifyCompanionEvent(l.notifEvolveTitle, l.notifEvolveBody(from: oldName, to: newName))
    }

    /// The children of `node` an individual of `form` can take (`RegionalEvolutions.takeable`), in tree order.
    func takeableChildren(of node: EvoNode, form: PokemonForm?) -> [EvoNode] {
        let ids = RegionalEvolutions.takeable(node.children.map(\.speciesID), from: node.speciesID, form: form)
        return node.children.filter { ids.contains($0.speciesID) }
    }

    /// Only call with a node that has takeable children.
    func pickPlannedChild(_ node: EvoNode, baseID: Int, form: PokemonForm? = nil) -> EvoNode {
        let children = takeableChildren(of: node, form: form)
        let fresh = children.filter { ch in
            ch.finalIDs.contains { !state.collectedFinals.contains("\(baseID):\($0)") }
        }
        let pool = fresh.isEmpty ? children : fresh
        return pool[Int(rng.next() % UInt64(pool.count))]
    }

    /// The plan stops where the individual has no child it can take (a plain Zigzagoon's Linoone, never Obstagoon).
    func makeEvolutionPlan(from root: EvoNode, baseID: Int, form: PokemonForm? = nil) -> [Int] {
        var plan = [root.speciesID]
        var node = root
        while !takeableChildren(of: node, form: form).isEmpty {
            let next = pickPlannedChild(node, baseID: baseID, form: form)
            plan.append(next.speciesID)
            node = next
        }
        return plan
    }

    /// A plan rolled before the form was known (the hatch rolls keep their order), made to follow only branches `form` can take:
    /// from the first step it cannot take, and where it stopped short of a branch only `form` can take, the rest is planned again.
    func plan(_ plan: [Int], following form: PokemonForm?, in tree: EvoNode, baseID: Int) -> [Int] {
        var node = tree
        var out = [tree.speciesID]
        for id in plan.dropFirst() {
            guard let child = takeableChildren(of: node, form: form).first(where: { $0.speciesID == id }) else {
                return out + makeEvolutionPlan(from: node, baseID: baseID, form: form).dropFirst()
            }
            out.append(id)
            node = child
        }
        // The plan was rolled for a plain individual and stopped short of a branch only `form` can take (Obstagoon).
        return takeableChildren(of: node, form: form).isEmpty ? out : out + makeEvolutionPlan(from: node, baseID: baseID, form: form).dropFirst()
    }

    static func repairedPlan(realizedPath: [Int], stageIndex: Int, fallbackRoute: [Int]) -> [Int] {
        guard !realizedPath.isEmpty else { return fallbackRoute }
        let currentIndex = min(stageIndex, realizedPath.count - 1)
        let prefix = Array(realizedPath.prefix(currentIndex + 1))
        guard fallbackRoute.first == prefix.last else { return prefix }
        return prefix + fallbackRoute.dropFirst()
    }

    /// 루트부터 실제로 이어지는 가장 긴 ID 경로와 마지막 유효 노드. 첫 ID가 루트와 다르면 루트로 복구한다.
    private func longestValidPath(_ ids: [Int], from root: EvoNode) -> (path: [Int], lastNode: EvoNode) {
        var path = [root.speciesID]
        var node = root
        guard ids.first == root.speciesID else { return (path, node) }
        for id in ids.dropFirst() {
            guard let child = node.children.first(where: { $0.speciesID == id }) else { break }
            path.append(id)
            node = child
        }
        return (path, node)
    }

    /// 저장된 실제 경로와 계획을 현재 에셋 트리에 맞춘다. 완전한 계획만 재사용해 재시작 시 RNG를 소비하지 않는다.
    func normalizedEvolutionState(_ saved: MonState, from root: EvoNode) -> MonState {
        var normalized = saved
        let realized = longestValidPath(saved.pathIDs, from: root)
        let canFollow = saved.plannedPathIDs.first == root.speciesID && saved.plannedPathIDs.starts(with: realized.path)
        // A step this form cannot take (a plan saved before #84) is cut and the rest planned again; a stable plan uses no RNG.
        let followed = canFollow ? plan(saved.plannedPathIDs, following: saved.form, in: root, baseID: saved.baseID) : []
        let plan: [Int]
        if canFollow, followed.starts(with: realized.path) {
            plan = followed
        } else {
            let suffix = makeEvolutionPlan(from: realized.lastNode, baseID: saved.baseID, form: saved.form)
            plan = realized.path + suffix.dropFirst()
        }
        normalized.pathIDs = realized.path
        normalized.plannedPathIDs = plan
        normalized.stageIndex = realized.path.count - 1
        normalized.totalForms = plan.count
        return normalized
    }

    /// Lv.100: the individual stays in the party (no graduation, no new egg) and receives no more experience.
    /// The tokens still count toward `usedSinceInstall` (the wallet). The line counts as collected (repeat boost, odds).
    /// Only a final form (no outgoing evolution in the line, stone ones included) counts as collected.
    func reachMaxLevel(in line: EvoLine) {
        guard let a = state.active, line.tree.node(withID: a.currentID)?.children.isEmpty ?? true else { return }
        state.collectedFinals.insert("\(a.baseID):\(a.currentID)")
    }

    // MARK: 인벤토리

    func itemCount(_ kind: ItemKind) -> Int { state.inventory[kind.rawValue] ?? 0 }
    /// 이로치 부적 보유 여부 — 보유형이라 개수>0 = 소유(부화 shiny 분모를 낮춘다).
    var ownsShinyCharm: Bool { itemCount(.shinyCharm) > 0 }
    /// 학습장치(D40) — 보유 여부, 그리고 실제로 켜져 있는지(보유 && 스위치 on).
    var ownsExpShare: Bool { itemCount(.expShare) > 0 }
    var isExpShareEnabled: Bool { ownsExpShare && state.expShareEnabled }
    /// 스위치만 바꾼다. 보유하지 않으면 아무 일도 없다.
    func setExpShareEnabled(_ on: Bool) {
        guard ownsExpShare, state.expShareEnabled != on else { return }
        state.expShareEnabled = on
        save()
    }

    /// 소유 아이템(개수>0) — 가방 목록. 정렬은 ItemKind.allCases 순서.
    var ownedItems: [(kind: ItemKind, count: Int)] {
        ItemKind.allCases.compactMap { k in
            let c = itemCount(k)
            return c > 0 ? (k, c) : nil
        }
    }

    // MARK: 상점 (재화 = 사용한 토큰)

    /// 상점에서 쓸 수 있는 토큰(재화) = 실사용 누적 − 상점 지출 누적 + 환불로 받은 토큰(#61). 성장 미터(usedSinceInstall)는
    /// 여기선 읽기만 — 구매는 spentTokens 만 올려 잔액을 깎는다(진화 진행·오늘/주/월 통계 무영향).
    var availableTokens: Int { max(0, state.usedSinceInstall - state.spentTokens + state.refundedTokens) }

    /// 상점 표시 순서 — 알 · 이로치 부적(미보유 시) · 추가 박스(10개 미만일 때)를 가격 오름차순으로(같으면 이 순서).
    /// 부적은 1회 구매라 사면 목록에서 빠지고(가방에 "적용 중"으로 남는다), 박스는 10개가 되면 빠진다.
    ///
    /// 알은 대표가 알이어도(활성 포켓몬 없음) 목록에 남고 살 수도 있다 — 구매는 새 칸을 더할 뿐 아무것도
    /// 대체하지 않는다. 막는 건 `canBuyEgg` 의 빈 칸·지갑·판매 티어 검사뿐이고, 못 사는 알은 EggCard 가
    /// 비활성 버튼 + 사유 한 줄로 보여준다. 목록에서 통째로 빼면 "상점에 알이 원래 없다"로 읽힌다.
    var shopEntries: [ShopEntry] {
        var entries: [ShopEntry] = FreshEgg.shopTiers.map { ShopEntry.egg($0) }
        if !ownsShinyCharm { entries.append(.item(.shinyCharm)) }
        if !ownsExpShare { entries.append(.item(.expShare)) }
        if extraBoxPrice != nil { entries.append(.extraBox) }
        entries += EvolutionItem.allCases.map { ShopEntry.evolutionItem($0) }
        entries += shopMegaStones.map { ShopEntry.megaStone($0) }
        entries.append(.maxSoup)
        return entries.enumerated()
            .sorted { (price(of: $0.element), $0.offset) < (price(of: $1.element), $1.offset) }
            .map(\.element)
    }

    /// 구매 가능 — 아직 없고(1회 구매) 잔액이 가격 이상.
    func canBuy(_ kind: ItemKind) -> Bool {
        guard let price = price(of: kind), itemCount(kind) == 0 else { return false }
        return availableTokens >= price
    }

    /// 아이템 구매 — 지갑에서 가격 차감, 인벤토리 +1. usedSinceInstall(성장·통계)·진화 진행엔 무영향(지출 원장만 증가).
    /// 잔액 부족/이미 보유면 no-op(false).
    @discardableResult
    func buy(_ kind: ItemKind) -> Bool {
        guard canBuy(kind), let price = price(of: kind) else { return false }
        state.spentTokens += price
        state.inventory[kind.rawValue, default: 0] += 1
        if kind == .expShare { state.expShareEnabled = true }   // a fresh purchase is on
        save()
        return true
    }

    // MARK: 추가 박스 (첫 박스는 무료 — 산 수 = 박스 수 − 1)

    /// 다음 추가 박스의 가격. 박스가 최대(10개)면 nil.
    var extraBoxPrice: Int? {
        guard state.boxes.count < ExtraBox.maxBoxes else { return nil }
        return ExtraBox.price(forPurchased: state.boxes.count - 1)
    }

    var canBuyExtraBox: Bool { extraBoxPrice.map { availableTokens >= $0 } ?? false }

    /// 빈 박스 하나를 더하고 가격을 지출 원장에 올린다. 실패하면 아무것도 바뀌지 않는다.
    @discardableResult
    func buyExtraBox() -> Bool {
        guard canBuyExtraBox, let price = extraBoxPrice else { return false }
        state.boxes.append(Box())
        state.spentTokens += price
        AppLog.write("extra box purchased: boxes=\(state.boxes.count)")
        save()
        return true
    }

    // MARK: 알 (리롤 — 현재 포켓몬 폐기, 도감·확률 무영향)

    /// An egg can be bought when the tier is sold, the wallet covers it, and a party or box cell is free.
    /// The representative may be an individual or an egg: buying adds a cell, it replaces nothing.
    func canBuyEgg(_ tier: Rarity?) -> Bool {
        // 파는 티어인지 먼저 확인한다 — 만족 불가능한 보증(전설: capture_rate 로 표현 불가)을 사면
        // 두 롤 경로 모두 후보가 0개라 알이 영영 안 깨지고 보증도 안 풀린다. 가격만 계산되면 값이
        // 빠져나가므로 판매 목록을 여기서 강제한다(호출부 하나가 실수하면 토큰이 통째로 사라진다).
        guard FreshEgg.shopTiers.contains(tier) else { return false }
        return state.hasRoomForEgg && availableTokens >= price(of: .egg(tier))
    }

    /// 알 구매 — 파티 끝(가득이면 박스의 첫 빈 칸)에 새 알 한 칸을 더한다. 지갑에서 가격 차감.
    /// 대표·기존 개체·대표 알의 진행/보증/기도는 그대로이고 방출 기록도 만들지 않는다.
    ///
    /// 여기서 종을 롤하지 않는다 — 롤에는 네트워크가 필요해서 오프라인이면 토큰만 사라진다. 보증만
    /// 알 칸(`EggState.tier`)에 적고, 실제 롤은 프리패치/부화 경로가 그 보증을 읽어 수행한다.
    @discardableResult
    func buyEgg(_ tier: Rarity?) -> Bool {
        guard canBuyEgg(tier) else { return false }
        var egg = EggState()
        egg.tier = tier   // 등급 보증(nil = 보증 없음)
        state.addEgg(egg)   // room was checked by `canBuyEgg`
        state.spentTokens += price(of: .egg(tier))
        AppLog.write("egg purchased: tier=\(tier?.rawValue ?? "none")")
        save()
        return true
    }

    /// Box -> party end / non-representative party -> box / release. Only non-representative slots change, so the
    /// raised individual's generation, line cache and prefetch stay untouched. Failure leaves state as it was.
    @discardableResult
    func moveToParty(slotID: String) -> Bool { !isPromisedInTrade(slotID) && commit(state.moveToParty(slotID: slotID)) }

    @discardableResult
    func moveToBox(slotID: String) -> Bool { !isPromisedInTrade(slotID) && commit(state.moveToBox(slotID: slotID)) }

    @discardableResult
    func release(slotID: String) -> Bool {
        guard releaseWithoutSaving(slotID) else { return false }
        save()
        return true
    }

    /// Several single releases (free-egg rule and notification per released individual), one save.
    @discardableResult
    func release(slotIDs: [String]) -> Int {
        let count = slotIDs.filter(releaseWithoutSaving).count
        if count > 0 { save() }
        return count
    }

    private func releaseWithoutSaving(_ slotID: String) -> Bool {
        let before = state.releasedMonCount
        guard !isPromisedInTrade(slotID), state.release(slotID: slotID, at: clock()) else { return false }
        // Every fifth released individual (eggs do not count) adds a free egg. The release freed a cell, so there is room.
        if state.releasedMonCount != before, state.releasedMonCount % FreshEgg.releasesPerFreeEgg == 0,
           state.addEgg(EggState()) {
            AppLog.write("free egg: \(state.releasedMonCount) released")
            notifyCompanionEvent(l.notifFreeEggTitle, l.notifFreeEggBody)
        }
        return true
    }

    private func commit(_ changed: Bool) -> Bool {
        if changed { save() }
        return changed
    }

    /// Make a party slot (individual or egg) the one that receives tokens. Boxed ids and unknown ids are
    /// rejected. Everything keyed to "the one being raised" is dropped so an in-flight task for the old
    /// representative cannot land on the new one.
    @discardableResult
    func setRepresentative(slotID: String) -> Bool {
        guard state.party.contains(where: { $0.id == slotID }) else { return false }
        guard slotID != state.representativeID else { return true }
        state.representativeID = slotID
        activeGeneration += 1
        currentLine = nil
        prefetchedLineID = nil
        justEvolvedTo = nil
        justGraduated = nil
        eventUntil = nil
        celebration = nil
        isHatchRetryDelayed = false
        displayState = state.active != nil ? .idle : .egg
        save()
        if state.active != nil { Task { await loadCurrentLine() } }
        else { Task { await ensureEggPrefetch() } }
        return true
    }

    /// Pray over the egg. A placebo: it only counts, and never touches an RNG or a roll — the species is
    /// usually already in `pendingHatchID` (prefetched at purchase) long before anyone prays.
    func pray() {
        guard state.active == nil else { return }
        var record = state.eggPrayers ?? PrayerRecord(count: 0)
        record.count += 1
        state.eggPrayers = record
        save()
    }

    // 보증 없는 기본 알 래퍼 — 기존 호출부/테스트 호환.
    var canBuyFreshEgg: Bool { canBuyEgg(nil) }
    @discardableResult
    func buyFreshEgg() -> Bool { buyEgg(nil) }

    /// Parse an epoch string into a Date, supporting Unix timestamp (seconds or ms) or ISO8601 strings.
    static func parseEpochDate(_ string: String) -> Date? {
        if let ts = Double(string) {
            if ts > 1_000_000_000_000 {
                return Date(timeIntervalSince1970: ts / 1000.0)
            } else if ts > 100_000_000 {
                return Date(timeIntervalSince1970: ts)
            }
        }
        return ISO8601Parser.date(from: string)
    }

    /// Determines if a new epoch represents an actual window advancement (reset) rather than
    /// volatile network jitter (e.g. Codex ±1s) or fractional-second differences (Claude microseconds).
    /// For session windows (≈5h), requires advancing forward by at least 30 minutes.
    /// For weekly windows (7d), requires advancing forward by at least 24 hours.
    /// Non-date strings (used in synthetic unit tests) fall back to string inequality.
    static func isNewEpoch(previous: String, current: String, kind: WindowClass) -> Bool {
        guard previous != current else { return false }
        guard let dPrev = parseEpochDate(previous), let dCurr = parseEpochDate(current) else {
            return true
        }
        let delta = dCurr.timeIntervalSince(dPrev)
        let minAdvance: TimeInterval = kind == .weekly ? 86400 : 1800
        return delta >= minAdvance
    }

    /// 100% 도달 판정(순수·엣지 트리거) — 한도 창이 100% 를 새로 넘어선 순간에만 결과에 담는다. #61 부터 보상은 없고
    /// 감지만 남아 있다(D24 특수 진화가 다시 쓴다).
    /// - 100% 미만 → 맵에서 제거(재무장).
    /// - 같은 key 라도 epoch(`resets_at`)가 바뀌면 새 창으로 보고 재무장 — 슬립·종료로 &lt;100% 샘플을
    ///   못 본 채 다시 100%만 관측해도 지급 누락이 없다(#326). key 자체엔 epoch 를 넣지 않는다
    ///   (알림 dedup 과 같은 이유로 매 fetch 새 키 폭탄 방지).
    /// - epoch 없는 창(Codex)은 100% 미만 관측으로만 재무장한다.
    /// - 이미 감지한 창(tier≥1)은 다시 담지 않는다.
    /// - 부수효과와 분리해 xctest 가능. (evaluateLimitAlerts 자매)
    static func evaluateCandyGrants(
        windows: [CandyWindow],
        grantTier: inout [String: Int],
        windowEpoch: inout [String: String]
    ) -> [CandyGrant] {
        var grants: [CandyGrant] = []
        for w in windows {
            if let epoch = w.epoch {
                if let previousEpoch = windowEpoch[w.key] {
                    if isNewEpoch(previous: previousEpoch, current: epoch, kind: w.kind) {
                        grantTier[w.key] = nil
                        windowEpoch[w.key] = epoch
                    }
                } else {
                    windowEpoch[w.key] = epoch
                }
            }
            guard w.utilization >= 100 else {
                grantTier[w.key] = nil
                if let epoch = w.epoch {
                    windowEpoch[w.key] = epoch
                }
                continue
            }
            let previous = grantTier[w.key] ?? 0
            guard previous < 1 else { continue }
            grantTier[w.key] = 1
            if let epoch = w.epoch {
                windowEpoch[w.key] = epoch
            }
            grants.append(CandyGrant(windowKey: w.key, windowName: w.name))
        }
        return grants
    }

    /// 한도 창 상태의 100% 도달 감지(엣지·영속). AppDelegate 가 매 refresh 완료 시(한도 로드 후) 호출한다.
    /// #61 부터 사탕을 주지 않는다 — 감지 상태(`candyGrantTier`·`candyWindowEpoch`·`candyFeatureSeeded`)만 갱신한다.
    /// - 첫 실행: 현재 100% 창의 tier 만 시드(이후 "새로 넘어서는" 순간부터 감지).
    /// - limitsReady=false(한도 미로딩)면 시드/감지 모두 대기(다음 refresh 에 재시도).
    func grantCandies(from windows: [CandyWindow], limitsReady: Bool) {
        guard limitsReady else { return }
        recordSessionWindow(from: windows)
        if !state.candyFeatureSeeded {
            // 한계(수용): 첫 refresh 에 한 프로바이더 한도만 로드되면 그 프로바이더 창만 시드된다.
            for w in windows where w.utilization >= 100 {
                state.candyGrantTier[w.key] = 1
                if let epoch = w.epoch { state.candyWindowEpoch[w.key] = epoch }
            }
            state.candyFeatureSeeded = true
            save()
            return
        }
        let beforeTier = state.candyGrantTier
        let beforeEpoch = state.candyWindowEpoch
        var grantTier = state.candyGrantTier
        var windowEpoch = state.candyWindowEpoch
        _ = Self.evaluateCandyGrants(windows: windows, grantTier: &grantTier, windowEpoch: &windowEpoch)
        state.candyGrantTier = grantTier
        state.candyWindowEpoch = windowEpoch
        // 재무장(util dip / epoch 교체)도 영속해야 한다 — 안 하면 재시작 시 stale tier=1 로 다음 100% 도달을 놓친다.
        if state.candyGrantTier != beforeTier || state.candyWindowEpoch != beforeEpoch { save() }
    }

    /// companion 이벤트 시스템 알림(.app + 토글 ON 일 때만). 한도 알림과 독립.
    private var notifSeq = 0
    /// The newest hatch / evolution / graduation / Ditto line; the floating pet pops it once. Recorded before the
    /// bundled-app guard below so a dev build (no system notifications) shows it too.
    /// `seq` tells a new event from one already shown, even when two share a clock instant.
    struct CompanionEvent: Equatable { let seq: Int; let text: String; let at: Date }
    private(set) var latestEvent: CompanionEvent?
    private var eventSeq = 0

    func notifyCompanionEvent(_ title: String, _ body: String, showsOnPet: Bool = true) {
        if showsOnPet {
            eventSeq += 1
            latestEvent = CompanionEvent(seq: eventSeq, text: body, at: clock())
        }
        guard defaults.object(forKey: "companionNotifications") as? Bool ?? true else { return }
        if let companionNotificationSink { companionNotificationSink(title, body); return }
        guard AppEnv.isBundledApp else { return }
        notifSeq += 1
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: "companion-event-\(notifSeq)", content: content, trigger: nil))
    }

    // MARK: 부화

    func hatchIfNeeded() async {
        guard state.active == nil, !isHatching, state.eggUsage >= eggHatchThreshold else { return }
        // 프리패치가 "종 롤 중"(pending 미확정)일 때만 대기 — 이중 rng 소비 방지.
        // pending 확정 후의 예열(라인/스프라이트)과는 동시 진행해도 안전하다.
        guard state.pendingHatchID != nil || !prefetchInFlight else { return }
        // isHatching 을 롤~부화 전체에 defer 로 잠근다. 과거엔 chooseBase 후 isHatching 을 잠깐
        // 내렸다가(hatch 자체 가드 통과용) hatch 를 호출해, 그 await 창에서 다른 update 틱이
        // 두 번째 종을 롤하는 경합이 있었다. hatchCore 는 isHatching 을 재검사하지 않으므로
        // 여기서 소유한 락 하나로 롤·부화가 원자적으로 보호된다.
        let generation = activeGeneration
        isHatching = true
        defer { isHatching = false }
        // 프리패칭된 종이 있으면 그대로 사용(라인·스프라이트 예열됨 → 딜레이 ~0), 없으면 지금 롤.
        let base: Int?
        if let pending = state.pendingHatchID {
            base = pending
        } else {
            base = await chooseBase(tier: state.eggTier)
        }
        guard isCurrentReadyEgg(generation: generation) else {
            AppLog.write("hatch: discarded before result handling — subject replaced during species roll")
            kickLineLoadIfNeeded()
            return
        }
        guard let base else {
            isHatchRetryDelayed = true
            return
        }
        let pendingForm = state.pendingHatchID == base ? state.pendingForm : nil
        await hatchCore(baseID: base, generation: generation, form: pendingForm)
    }

    /// 부화가 폐기된 뒤 남은 개체(대개 방금 불러온 개체)의 진화 라인을 다시 로드한다.
    /// `loadCurrentLine` 은 `!isHatching` 을 요구하므로 부화 중에 걸린 로드는 조용히 실패한다 —
    /// 아무도 재시도하지 않으면 다음 update 틱(기본 120초)까지 이름이 알(`partyEgg`)로 남는다.
    /// Task 본문은 현재 동기 실행(= defer 로 isHatching 해제)이 끝난 뒤 돌므로 락이 이미 풀려 있다.
    private func kickLineLoadIfNeeded() {
        guard state.active != nil, currentLine == nil else { return }
        Task { await loadCurrentLine() }
    }

    // MARK: 알 프리패칭

    private var prefetchInFlight = false
    private var prefetchedLineID: Int?   // 라인·스프라이트 예열 완료한 종(세션 메모리)

    private func isCurrentEgg(generation: Int) -> Bool {
        activeGeneration == generation && state.active == nil
    }

    private func isCurrentReadyEgg(generation: Int) -> Bool {
        isCurrentEgg(generation: generation) && state.eggUsage >= eggHatchThreshold
    }

    private func markHatchRetryDelayedIfReady(generation: Int) {
        guard isCurrentReadyEgg(generation: generation) else { return }
        isHatchRetryDelayed = true
    }

    private func finishEggPrefetch(generation: Int, shouldHatch: Bool) {
        prefetchInFlight = false
        guard shouldHatch, isCurrentReadyEgg(generation: generation) else { return }
        Task { await self.hatchIfNeeded() }
    }

    /// 알 상태에서 부화를 미리 준비 — ① 종 pre-roll(pendingHatchID, 영속) ② 진화 라인
    /// fetch(provider 캐시 적재) ③ 스프라이트 예열(정적+애니메이션+shiny 애니메이션).
    /// 전부 성공하면 부화 순간 네트워크 0. 실패 지점부터 다음 update 틱에 이어서 재시도.
    private func ensureEggPrefetch() async {
        guard state.active == nil, !isHatching, !prefetchInFlight else { return }
        let generation = activeGeneration
        var shouldHatch = false
        prefetchInFlight = true
        defer { finishEggPrefetch(generation: generation, shouldHatch: shouldHatch) }

        if state.pendingHatchID == nil {
            let selected = await chooseBase(tier: state.eggTier)
            // await 사이에 부화가 끝났거나(active != nil) 상태가 통째로 교체됐으면(세이브 불러오기)
            // 이 롤을 버린다 — 안 그러면 불러온 알의 pre-roll 을 남의 롤로 덮어쓴다.
            guard isCurrentEgg(generation: generation) else { return }
            guard let id = selected else {
                markHatchRetryDelayedIfReady(generation: generation)
                return
            }
            state.pendingHatchID = id
            state.pendingForm = rollLineForm(baseID: id)
            save()
        }
        guard let id = state.pendingHatchID else { return }
        if prefetchedLineID == id {
            isHatchRetryDelayed = false
            shouldHatch = true
            return
        }
        let form = state.pendingForm
        let line: EvoLine
        do {
            line = try await provider.line(baseSpeciesID: id)
        } catch {
            markHatchRetryDelayedIfReady(generation: generation)
            return
        }
        guard isCurrentEgg(generation: generation), state.pendingHatchID == id else { return }
        // 스프라이트 예열 — 부화 직후 보일 것들: base 정적+애니메이션, shiny 롤(1/64) 대비 shiny 애니메이션.
        // .app 번들에서만(단위 테스트가 실네트워크에 닿지 않도록 — 알림과 동일한 게이트).
        if AppEnv.isBundledApp {
            _ = await SpriteStore.shared.data(speciesID: line.baseID, animated: false, shiny: false, form: form)
            _ = await SpriteStore.shared.data(speciesID: line.baseID, animated: true, shiny: false, form: form)
            _ = await SpriteStore.shared.data(speciesID: line.baseID, animated: true, shiny: true, form: form)
            if PokemonForm.hasForms(speciesID: line.baseID) {
                _ = await SpriteStore.shared.data(speciesID: line.baseID, animated: false, shiny: true, form: form)
            }
            await loadFormNames(baseID: line.baseID, form: form)
        }
        guard isCurrentEgg(generation: generation), state.pendingHatchID == id else { return }
        prefetchedLineID = id
        isHatchRetryDelayed = false
        shouldHatch = true
    }

    /// Draws only for lines with forms, so other species keep their random sequence.
    /// A line with regional forms hatches one 20% of the time (split evenly, whatever is collected). The base species may carry
    /// the form itself or only a later species of the line (a hidden origin region, #84); otherwise, and for the other 80%,
    /// the line's non-regional forms roll as before.
    func rollLineForm(baseID: Int) -> PokemonForm? {
        let forms = PokemonForm.lineForms(baseID: baseID).filter(\.isHatchable)
        guard !forms.isEmpty else { return nil }
        // A regional form anywhere in the line: the base itself carries it, or it is a hidden origin region (Pikachu -> Alolan Raichu, #84).
        let regional = forms.filter(\.isRegional)
        if !regional.isEmpty {
            let roll = rng.next()
            if roll % 5 == 0 { return regional[Int((roll / 5) % UInt64(regional.count))] }
        }
        let plain = forms.filter { !$0.isRegional }
        // Only the line default left (Vulpix): no draw, so the random sequence matches a line without forms.
        if plain.count <= 1 { return plain.first }
        return PokemonForm.roll(rng.next(), among: plain, collected: state.collectedLineForms(baseID: baseID))
    }

    /// Warms the localized names the hatch, evolution and graduation messages of this line show.
    private func loadFormNames(baseID: Int, form: PokemonForm?) async {
        await loadFormNames(Self.lineNameResources(baseID: baseID, form: form))
    }

    /// Species whose look is decided by the evolution itself (clock, draw, scroll, gender): every look's name is
    /// needed before the notice that announces it.
    private static let lookDecidedAtEvolution: Set<Int> = [745, 892, 902, 982]

    static func lineNameResources(baseID: Int, form: PokemonForm?) -> [PokemonNameResource] {
        PokemonForm.formSpecies(baseID: baseID).flatMap { species in
            lookDecidedAtEvolution.contains(species) ? PokemonForm.nameResources(speciesID: species)
                : [PokemonForm.nameResource(speciesID: species, form: form)].compactMap { $0 }
        }
    }

    /// The raised Pokémon's form names, for its title and its evolution and graduation messages.
    func loadActiveFormNames() async {
        guard let active = state.active else { return }
        await loadFormNames(baseID: active.baseID, form: active.form)
    }

    func loadFormNames(_ resources: [PokemonNameResource]) async {
        for resource in Set(resources) {
            _ = await PokemonNameDisplayStore.shared.load(resource, provider: PokemonNameClient.shared)
        }
    }

    func formDisplayName(_ name: String, speciesID: Int, form: PokemonForm?) -> String {
        PokemonForm.displayName(name, speciesID: speciesID, form: form, language: state.language)
    }

    func hatch(baseID: Int) async {
        guard !isHatching else { return }
        let generation = activeGeneration
        isHatching = true
        defer { isHatching = false }
        await hatchCore(baseID: baseID, generation: generation)
    }

    // MARK: 메타몽 위장/리빌

    /// 메타몽 위장 롤 판정(순수) — common·≥2형태만, 미리 뽑은 roll 값으로 1/128. (부수효과 없이 xctest)
    nonisolated static func dittoDisguiseHit(rarity: Rarity, totalForms: Int, roll: UInt64) -> Bool {
        rarity == .common && totalForms >= 2 && roll % PokemonOdds.dittoDisguiseDenominator == 0
    }

    /// 이로치 부화 분모 — 부적 보유 48, 없으면 64. 판정과 알림 문구가 같은 값을 쓰도록 여기가 단일 소스다.
    nonisolated static func shinyDenominator(charmOwned: Bool) -> UInt64 {
        charmOwned ? ShinyCharm.shinyDenominator : PokemonOdds.shinyDenominator
    }

    /// 지금 부화하면 적용될 이로치 분모.
    var shinyDenominator: UInt64 { Self.shinyDenominator(charmOwned: ownsShinyCharm) }

    /// 이로치 부화 판정(순수) — 미리 뽑은 roll 값 % 분모==0. (부수효과 없이 xctest)
    nonisolated static func rollsShiny(roll: UInt64, charmOwned: Bool) -> Bool {
        roll % shinyDenominator(charmOwned: charmOwned) == 0
    }

    /// 실제 부화 로직 — isHatching 락은 호출자(hatch / hatchIfNeeded)가 소유·해제한다.
    private func hatchCore(baseID: Int, generation: Int, form pendingForm: PokemonForm? = nil) async {
        let line: EvoLine
        do {
            line = try await provider.line(baseSpeciesID: baseID)
        } catch {
            markHatchRetryDelayedIfReady(generation: generation)
            AppLog.write("hatch: line fetch failed for base \(baseID) — egg kept, retry next tick")
            return
        }
        // 라인 fetch 창(네트워크) 동안 활성 개체가 교체됐으면 이 부화 결과를 폐기한다. 세이브 불러오기가
        // 그 창에 들어오면, 여기서 멈추지 않는 한 갓 부화한 개체가 방금 불러온 개체를 덮어쓴다.
        // (loadCurrentLine·revealDitto 와 같은 세대 가드 — isHatching 락은 같은 앱 내 중복 부화만 막는다.)
        guard activeGeneration == generation else {
            AppLog.write("hatch: discarded — active subject replaced during line fetch")
            kickLineLoadIfNeeded()
            return
        }
        // 산 보증을 지키는 마지막 관문 — 진짜 등급을 아는 건 여기뿐이다(후보 인덱스엔 capture_rate 만
        // 있고 is_legendary 가 없다). 필터가 어긋났으면(인덱스 stale 등) 낮은 등급을 그냥 내주지 말고
        // 알을 유지한 채 pre-roll 만 버려 다음 틱에 다시 뽑는다 — 사용자는 산 보증을 계속 들고 있는다.
        if let tier = state.eggTier, line.rarity.sortRank < tier.sortRank {
            AppLog.write("hatch: rolled \(line.rarity) below guaranteed \(tier) — discarded, re-roll next tick")
            state.pendingHatchID = nil
            state.pendingForm = nil
            prefetchedLineID = nil
            markHatchRetryDelayedIfReady(generation: generation)
            save()
            return
        }
        state.pendingHatchID = nil
        state.pendingForm = nil
        // A later egg can roll the same species with another form and must warm its own sprite.
        prefetchedLineID = nil
        currentLine = line
        isHatchRetryDelayed = false
        // 부화 임계 초과분은 부화체 성장에 이월(낭비 없음).
        let overflow = max(0, state.eggUsage - eggHatchThreshold)
        state.eggUsage = 0
        state.eggTier = nil   // 보증은 이 부화로 소비된다(다음 알은 다시 무보증)
        let prayers = state.eggPrayers   // 부화체에 옮기고 알 쪽은 비운다
        state.resetEggPrayers()
        activeGeneration += 1
        let (hatchling, showShiny, shinyOdds) = makeHatchling(line: line, pendingForm: pendingForm, prayers: prayers)
        state.active = hatchling
        AppLog.write("hatch: base=\(line.baseID) rarity=\(line.rarity) shiny=\(hatchling.isShiny) forms=\(hatchling.plannedPathIDs.count) boost=\(hatchling.hasGrowthBoost) ditto=\(hatchling.dittoDisguise != nil)")
        let (hatchTitle, hatchBody) = hatchAnnouncement(line: line, mon: hatchling, showShiny: showShiny, shinyOdds: shinyOdds)
        showRepresentativeOnPet()
        notifyCompanionEvent(hatchTitle, hatchBody)
        justEvolvedTo = nil        // 새 부화는 "성장" 문구(진화 아님) — 직전 진화명이 남아 표시되지 않게
        displayState = .levelUp
        eventUntil = clock().addingTimeInterval(4)
        if overflow > 0 { applyUsage(overflow) }   // 이월분 즉시 반영(필요 시 진화/리빌까지)
        // 연출은 이월 진화 뒤에 발화 — 이월 evolve 가 shiny 부화 버스트를 덮지 않도록
        // 마지막 이벤트를 hatch 로 유지한다.
        if state.active != nil { fireCelebration(.hatch(shiny: showShiny)) }
        save()
        if detailProvider != nil { Task { await self.loadPokemonDetails(speciesID: line.baseID) } }
    }

    /// 위장 → 리빌: 진화 못 하는 메타몽이 "첫 진화 레벨"에서 진화 대신 정체를 드러내는 순간.
    /// Ditto 라인 로드 후 상태 변환(단일형태, 레벨·레벨 안 진행도 유지, isShiny/nature 유지) + 연출·알림.
    private func revealDitto() async {
        guard let a = state.active, a.dittoDisguise != nil, !a.dittoRevealed, !isRevealingDitto else { return }
        let generation = activeGeneration
        guard level(of: a) >= dittoRevealLevel(of: a) else { return }   // 레벨 미달 방어
        isRevealingDitto = true
        defer { isRevealingDitto = false }
        guard let dittoLine = try? await provider.line(baseSpeciesID: PokemonOdds.dittoSpeciesID) else {
            AppLog.write("ditto reveal: line fetch failed — retry next tick"); return
        }
        guard activeGeneration == generation,
              var m = state.active, m.dittoDisguise != nil, !m.dittoRevealed else { return }
        guard level(of: m) >= dittoRevealLevel(of: m) else { return }
        let disguiseName = formDisplayName(currentLine?.localizedName(m.baseID, state.language) ?? "#\(m.baseID)",
                                           speciesID: m.baseID, form: m.form)
        let levelFraction = growthProgress(of: m)   // 레벨 안 진행도는 메타몽의 Lv.1당 토큰으로 옮겨 유지
        // 메타몽으로 전환 — rarity/forms 는 로드한 라인에서, isShiny/nature/dittoDisguise 는 유지.
        m.baseID = dittoLine.baseID
        let evolutionPlan = makeEvolutionPlan(from: dittoLine.tree, baseID: dittoLine.baseID)
        m.pathIDs = [dittoLine.baseID]
        m.plannedPathIDs = evolutionPlan
        m.stageIndex = 0
        m.rarity = dittoLine.rarity
        m.totalForms = evolutionPlan.count
        m.dittoRevealed = true
        m.form = nil
        // The hatch boost came from the disguise's line; from now on only a repeat Ditto earns it.
        m.hasGrowthBoost = state.hasCollectedFinal(forBaseID: dittoLine.baseID)
        m.profile?.rebaseForSpeciesIdentity()
        if m.profile != nil, level(of: m) < PokemonBalance.maxLevel {
            let carried = experienceAtStart(of: level(of: m), for: m) + Int(Double(tokensPerLevel(of: m)) * levelFraction)
            m.profile?.experienceTokens = carried
        }
        let revealedLevel = level(of: m)
        m.profile?.evolutionCheckedLevel = revealedLevel
        if let details = pokemonDetailsByID[dittoLine.baseID] {
            m.profile?.enrich(with: details)
        }
        let shiny = m.isShiny
        state.active = m
        currentLine = dittoLine
        AppLog.write("ditto reveal: disguise=\(m.dittoDisguise ?? -1) → ditto rarity=\(dittoLine.rarity) shiny=\(shiny)")
        fireCelebration(.dittoReveal(shiny: shiny))
        displayState = .levelUp
        eventUntil = clock().addingTimeInterval(5)
        showRepresentativeOnPet()
        notifyCompanionEvent(shiny ? l.notifShinyDittoRevealTitle : l.notifDittoRevealTitle,
                             shiny ? l.notifShinyDittoRevealBody(disguiseName) : l.notifDittoRevealBody(disguiseName))
        save()
        isRevealingDitto = false   // Details are enrichment, not part of the reveal transaction.
        if detailProvider != nil {
            await loadPokemonDetails(speciesID: PokemonOdds.dittoSpeciesID)
        }
    }

    private func loadCurrentLine() async {
        guard let a = state.active, currentLine == nil, !isHatching else { return }
        let generation = activeGeneration
        isHatching = true
        defer { isHatching = false }
        if let line = try? await provider.line(baseSpeciesID: a.baseID) {
            // await 중 사용량·민트 등 활성 상태는 계속 바뀔 수 있다. 요청 당시 스냅샷을 다시 쓰지 말고
            // 같은 개체가 아직 활성인 경우에만 최신 상태를 정규화한다.
            guard activeGeneration == generation,
                  let latest = state.active, latest.baseID == a.baseID, currentLine == nil else { return }
            state.active = normalizedEvolutionState(latest, from: line.tree)
            currentLine = line
            save()   // 마이그레이션 선택을 사용량 재평가 전에 영속화해 재시작마다 다시 롤리지 않는다.
            applyUsage(0)   // 라인 미로딩 동안 적립된 사용량이 임계를 넘었으면 지금 진화 판정
            // Path normalization can change currentID without entering the regular evolution branch.
            isHatching = false   // Do not hold the line-load lock across detail HTTP requests.
            // After a relaunch only the popover loads form names; evolution and graduation
            // notifications need them before it is opened.
            if AppEnv.isBundledApp { await loadActiveFormNames() }
            if let speciesID = state.active?.currentID, detailProvider != nil {
                await loadPokemonDetails(speciesID: speciesID)
            }
        }
    }

    /// 부화 종 선정 — 하드코딩 풀 없이 PokéAPI 1~9세대 base 전체에서 가중 선택.
    ///   ① base 인덱스(id + capture_rate)를 GraphQL 1쿼리로 취득(30일 디스크 캐시 → 보통 0콜)
    ///   ② 가중치 = 공식 capture_rate 그대로(캐터피 255 vs 뮤츠 3 = 85:1, 전설군 ≈ 0.77%)
    ///      단, 이미 수집한 base 는 가중치 ½(미수집 부스트 — 재부화/shiny 사냥은 열어둠)
    ///   ③ 누적 가중치에서 정확히 1롤 — 루프/재롤 없음, 시간 상한 확정적
    /// 인덱스 취득 실패(오프라인 + 캐시 없음) 시 nil → 알 유지, 다음 갱신 틱 재시도.
    func chooseBase(tier: Rarity?) async -> Int? {
        if let full = try? await provider.baseSpeciesIndex(), !full.isEmpty {
            // 등급 보증 알은 후보를 먼저 좁힌다 — capture_rate 상한이 곧 등급 하한이므로
            // (Rarity.captureRateCeiling) 전설도 자연히 포함된다("희귀 이상"에 전설이 들어가는 게 정상).
            // 좁힌 결과가 비면 보증을 못 지키므로 전체 풀로 폴백하지 말고 알을 유지한다(다음 틱 재시도).
            let index = tier.map { t in full.filter { t.includes(captureRate: $0.captureRate) } } ?? full
            guard !index.isEmpty else {
                AppLog.write("hatch: no candidate for guaranteed \(tier?.rawValue ?? "none") — egg kept, retry next tick")
                return nil
            }
            let weights = index.map { e in
                CollectionWeight.adjusted(e.captureRate, isCollected: state.hasCollectedFinal(forBaseID: e.id))
            }
            let total = weights.reduce(0, +)
            var r = Int(rng.next() % UInt64(total))
            for (i, w) in weights.enumerated() {
                r -= w
                if r < 0 { return index[i].id }
            }
            return index.last?.id   // 도달 불가(방어)
        }
        // GraphQL base 인덱스 엔드포인트 장애 → REST 폴백. 부화가 한 엔드포인트에 묶이지 않게.
        AppLog.write("hatch: base index unavailable — REST fallback")
        return await chooseBaseViaREST(tier: tier)
    }

    /// REST 폴백 — animated 에셋 지원 범위에서 무작위 id 를 뽑아 base 인지 확인(rejection sampling).
    /// GraphQL 인덱스가 죽어도 부화가 되게 한다. 가중치(capture_rate)는 생략 — 희귀도는 부화 후
    /// line() 이 실제 capture_rate 로 계산하므로 결과 개체의 등급은 정확하다. 인덱스 복구 시 가중 선택 재개.
    private func chooseBaseViaREST(tier: Rarity?) async -> Int? {
        for attempt in 1...16 {
            let ids = PokemonAssets.animatedSpeciesIDs
            let id = Int(rng.next() % UInt64(ids.count)) + ids.lowerBound
            do {
                if let bs = try await provider.baseSpecies(id: id) {
                    // 등급 보증은 가중 경로와 **같은 기준**으로 여기서도 걸러야 한다 — 이 폴백만 빠지면
                    // GraphQL 인덱스 장애 때 보증이 조용히 깨진다. 못 찾으면 알 유지(구매 소멸 금지).
                    if let tier, !tier.includes(captureRate: bs.captureRate) { continue }
                    AppLog.write("hatch: REST fallback picked base \(id) (cap \(bs.captureRate), \(attempt) tries)")
                    return id
                }
                // nil = base 아님(진화 중간체) → 다음 시도
            } catch {
                AppLog.write("hatch: REST fallback network error — retry next tick: \(error)")
                return nil   // REST 도 불가 → 알 유지, 다음 update 틱 재시도
            }
        }
        AppLog.write("hatch: REST fallback exhausted 16 tries")
        return nil
    }

    private func computeState(burnTier: BurnTier, limitWarning: Bool, hasUsageData: Bool, today: Int) -> CompanionStateKind {
        if state.active == nil { return .egg }
        if justGraduated != nil || (eventUntil != nil && clock() < eventUntil!) { return .levelUp }
        if limitWarning { return .tired }
        if !hasUsageData || today == 0 { return .sleep }
        switch burnTier {
        case .idle: return .idle
        case .normal: return .working
        case .fast, .blazing: return .focus
        }
    }

    // MARK: 세이브 이전 (기기 교체)

    /// 덮어쓰기 확인에 쓸 "이 기기의 현재 진행" 요약.
    var transferSummary: SaveSummary { SaveSummary(state: state) }

    /// 저장 패널에 채울 기본 파일명. 봉투의 `exportedAt` 과 **같은 시계**에서 뽑는다 — 뷰가 따로
    /// `Date()` 를 부르면 파일명 날짜와 내용의 날짜가 갈릴 수 있다(자정 경계).
    var suggestedExportFileName: String { SaveTransfer.suggestedFileName(date: clock()) }

    /// 내보내기 페이로드. 파일 쓰기는 호출자(UI)가 사용자가 고른 위치에 수행한다.
    func exportedSaveData(appVersion: String, deviceName: String) throws -> Data {
        try SaveTransfer.encode(state: state, appVersion: appVersion, deviceName: deviceName, now: clock(),
                                growthDifficulty: PokemonBalance.defaultDifficulty)
    }

    /// 검증된 세이브를 이 기기에 적용 — 기존 상태 백업 → 기기 기준 재정렬 → 저장 → 라인 재로딩.
    /// 백업을 못 남기면 **적용하지 않고** throw 한다 — 확인창이 "직전 상태가 남는다"고 약속하므로,
    /// 그 약속을 못 지키는 채로 덮어쓰면 사용자는 되돌릴 수단 없이 진행을 잃는다.
    func applySave(_ envelope: SaveEnvelope, todayTokensByProvider: [String: Int], todayDate: String,
                   hasUsageData: Bool) throws {
        try backupStateBeforeImport()
        // Sanitized again here: an old-style snapshot file reaches this without `SaveTransfer.decode`.
        state = SaveTransfer.rebasedForThisDevice(SaveTransfer.sanitized(envelope.state),
                                                  current: state,
                                                  todayTokensByProvider: todayTokensByProvider,
                                                  todayDate: todayDate,
                                                  hasUsageData: hasUsageData)
        // Credits of an older export are tokens at the exporter's scale. `backupStateBeforeImport` kept what this replaces.
        fixCosts(envelopeScale: envelope.growthDifficulty, keepingCopy: false)
        // 이전 개체 기준으로 진행 중이던 비동기·연출을 전부 무효화한다. activeGeneration 을 올리지
        // 않으면 먼저 떠 있던 라인 로드가 완료되며 새로 불러온 개체를 덮어쓴다.
        activeGeneration += 1
        currentLine = nil
        prefetchedLineID = nil
        justEvolvedTo = nil
        justGraduated = nil
        eventUntil = nil
        celebration = nil
        isHatchRetryDelayed = false
        displayState = state.active != nil ? .idle : .egg
        refundLegacyItemsIfNeeded(backUp: false)
        migrateExperienceIfNeeded(backUp: false)
        migratePokemonProfilesIfNeeded()
        seedDexCompletionsIfNeeded()
        save()
        if state.active != nil { Task { await loadCurrentLine() } }
        if detailProvider != nil { Task { await preparePokemonProfiles() } }
        AppLog.write("save imported from \(envelope.sourceDevice): dex=\(state.dexCount) lifetime=\(state.usedSinceInstall)")
    }

    /// 덮어쓰기 직전 현재 상태를 옆에 남긴다 — 잘못 불러왔을 때 되돌릴 수단.
    /// 슬롯을 하나만 쓰면 두 번째 불러오기가 **원본**을 덮어써, "잘못 불러왔으니 되돌린다"는 바로 그
    /// 상황에서 되돌릴 대상이 사라진다. 불러올 때마다 새 슬롯을 쓰고 오래된 것부터 정리한다.
    @discardableResult
    private func backupStateBeforeImport() throws -> URL {
        guard let data = try? JSONEncoder().encode(state) else { throw SaveTransferError.backupFailed }
        let dir = fileURL.deletingLastPathComponent()
        let backup = dir.appendingPathComponent(SaveTransfer.backupFileName(date: clock()))
        do {
            try data.write(to: backup, options: .atomic)
        } catch {
            AppLog.write("save import aborted — backup write failed: \(error)")
            throw SaveTransferError.backupFailed
        }
        pruneImportBackups(in: dir)
        return backup
    }

    /// 최근 N 개만 남기고 오래된 백업을 지운다. 파일명이 `yyyy-MM-dd-HHmmss` 라 사전순 = 시간순이다.
    private func pruneImportBackups(in dir: URL) {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: dir.path) else { return }
        let backups = names.filter { $0.hasPrefix(SaveTransfer.backupFilePrefix) }.sorted()
        guard backups.count > SaveTransfer.backupsToKeep else { return }
        for stale in backups.dropLast(SaveTransfer.backupsToKeep) {
            try? FileManager.default.removeItem(at: dir.appendingPathComponent(stale))
        }
    }

    // MARK: 스냅샷 (로컬 자동 백업 & 복원)

    func refreshSnapshots() {
        availableSnapshots = SaveSnapshotManager.listSnapshots(for: fileURL)
    }

    @discardableResult
    func createManualSnapshot(now: Date? = nil) throws -> SaveSnapshot {
        let timestamp = now ?? clock()
        let snapshot = try SaveSnapshotManager.createSnapshot(
            state: state,
            for: fileURL,
            date: timestamp,
            appVersion: SaveSnapshotManager.defaultAppVersion,
            deviceName: SaveSnapshotManager.defaultDeviceName,
            growthDifficulty: PokemonBalance.defaultDifficulty
        )
        lastAutoSnapshotDate = timestamp
        refreshSnapshots()
        return snapshot
    }

    private var automaticSnapshotInterval: TimeInterval {
        SaveSnapshotManager.minAutoSnapshotInterval
    }

    func autoSnapshotIfNeeded(now: Date? = nil) {
        let timestamp = now ?? clock()
        let newest = availableSnapshots.first

        guard newest == nil ||
              timestamp.timeIntervalSince(newest!.date) >= automaticSnapshotInterval
        else {
            return
        }

        guard state.usedSinceInstall > 0 || state.dexCount > 0 || state.active != nil else { return }

        _ = try? createManualSnapshot(now: timestamp)
    }

    func restoreSnapshot(
        _ snapshot: SaveSnapshot,
        todayTokensByProvider: [String: Int] = [:],
        todayDate: String = "",
        hasUsageData: Bool = false
    ) throws {
        // Read and validate the selected snapshot before taking the safety snapshot: at the retention
        // limit, that extra file prunes the oldest one, which may be the snapshot being restored.
        // A snapshot that no longer decodes also fails here, before anything is written or pruned.
        let envelope = try SaveSnapshotManager.loadEnvelope(from: snapshot.fileURL)
        _ = try? createManualSnapshot()
        try applySave(envelope,
                      todayTokensByProvider: todayTokensByProvider,
                      todayDate: todayDate,
                      hasUsageData: hasUsageData)
        refreshSnapshots()
        AppLog.write("snapshot restored: \(snapshot.id)")
    }

    // MARK: Pokémon combat profiles / details

    /// Exact current/final individuals for a Pokédex species. Earlier evolution stages remain
    /// species reference pages; the same evolved individual is not duplicated as a second creature.
    func pokemonIndividuals(speciesID: Int, form: PokemonForm? = nil) -> [DexEntry] {
        let form = PokemonForm.resolved(speciesID: speciesID, form: form)
        return dexEntriesSorted.filter {
            $0.finalID == speciesID && $0.profile != nil
                && PokemonForm.resolved(speciesID: speciesID, form: $0.form) == form
        }
    }

    /// Key of `pokemonDetailsByID`: the species id, or a regional form's PokéAPI variety id (never a species id),
    /// so a form's details never overwrite the default's.
    static func detailsKey(speciesID: Int, form: PokemonForm?) -> Int {
        PokemonForm.detailsVarietyID(speciesID: speciesID, form: form)
    }

    /// The individual's own appearance data: a regional form has its types and stats, other forms the species'.
    func pokemonDetails(speciesID: Int, form: PokemonForm?) -> PokemonDetails? {
        pokemonDetailsByID[Self.detailsKey(speciesID: speciesID, form: form)]
    }

    func isPokemonDetailsFailed(speciesID: Int, form: PokemonForm?) -> Bool {
        failedPokemonDetailIDs.contains(Self.detailsKey(speciesID: speciesID, form: form))
    }

    func loadPokemonDetails(speciesID: Int) async { await loadPokemonDetails(speciesID: speciesID, form: nil) }

    /// Loads immutable PokéAPI metadata and persists any deferred profile fields exactly once.
    /// A regional form's details only feed display; profiles are enriched from the species' own data.
    func loadPokemonDetails(speciesID: Int, form: PokemonForm?) async {
        let key = Self.detailsKey(speciesID: speciesID, form: form)
        if let details = pokemonDetailsByID[key] {
            if key == speciesID { enrichProfiles(for: speciesID, with: details) }
            return
        }
        guard let detailProvider, !loadingPokemonDetailIDs.contains(key) else { return }
        loadingPokemonDetailIDs.insert(key)
        failedPokemonDetailIDs.remove(key)
        defer { loadingPokemonDetailIDs.remove(key) }
        do {
            let details = try await detailProvider.pokemonDetails(speciesID: speciesID, form: key == speciesID ? nil : form)
            pokemonDetailsByID[key] = details
            if key == speciesID { enrichProfiles(for: speciesID, with: details) }
        } catch {
            failedPokemonDetailIDs.insert(key)
            AppLog.write("pokemon details fetch failed id=\(key): \(error)")
        }
    }

    func megaDetails(_ entry: MegaEntry) -> PokemonDetails? { pokemonDetailsByID[entry.pokemonID] }

    /// The mega variety's own types and stats, cached per appearance (keyed by its variety id like a regional form's).
    func loadMegaDetails(_ entry: MegaEntry) async {
        let key = entry.pokemonID
        guard pokemonDetailsByID[key] == nil, let detailProvider, !loadingPokemonDetailIDs.contains(key) else { return }
        loadingPokemonDetailIDs.insert(key)
        failedPokemonDetailIDs.remove(key)
        defer { loadingPokemonDetailIDs.remove(key) }
        do {
            pokemonDetailsByID[key] = try await detailProvider.pokemonDetails(megaPokemonID: key, speciesID: entry.speciesID)
        } catch {
            failedPokemonDetailIDs.insert(key)
            AppLog.write("mega details fetch failed id=\(key): \(error)")
        }
    }

    func gigantamaxDetails(_ entry: GigantamaxEntry) -> PokemonDetails? { pokemonDetailsByID[entry.pokemonID] }

    /// The Gigantamax variety's own types and stats, cached per appearance (keyed by its variety id like a mega's).
    func loadGigantamaxDetails(_ entry: GigantamaxEntry) async {
        let key = entry.pokemonID
        guard pokemonDetailsByID[key] == nil, let detailProvider, !loadingPokemonDetailIDs.contains(key) else { return }
        loadingPokemonDetailIDs.insert(key)
        failedPokemonDetailIDs.remove(key)
        defer { loadingPokemonDetailIDs.remove(key) }
        do {
            pokemonDetailsByID[key] = try await detailProvider.pokemonDetails(gmaxPokemonID: key, speciesID: entry.speciesID)
        } catch {
            failedPokemonDetailIDs.insert(key)
            AppLog.write("gmax details fetch failed id=\(key): \(error)")
        }
    }

    /// Pokédex entry text: memory → `<dir>/<id>.json` → provider. Only a success is written.
    func loadPokedexEntry(speciesID: Int) async {
        if pokedexEntriesByID[speciesID] != nil { return }
        let file = pokedexEntryDirectory.appendingPathComponent("\(speciesID).json")
        if let disk = (try? Data(contentsOf: file)).flatMap({ try? JSONDecoder().decode([FlavorText].self, from: $0) }) {
            pokedexEntriesByID[speciesID] = disk
            failedPokedexEntryIDs.remove(speciesID)
            return
        }
        guard !loadingPokedexEntryIDs.contains(speciesID) else { return }
        guard let pokedexEntryProvider else { failedPokedexEntryIDs.insert(speciesID); return }   // no provider: Retry, not a spinner
        loadingPokedexEntryIDs.insert(speciesID)
        failedPokedexEntryIDs.remove(speciesID)
        defer { loadingPokedexEntryIDs.remove(speciesID) }
        do {
            let entries = try await pokedexEntryProvider.pokedexEntries(speciesID: speciesID)
            pokedexEntriesByID[speciesID] = entries
            try? FileManager.default.createDirectory(at: pokedexEntryDirectory, withIntermediateDirectories: true)
            if let data = try? JSONEncoder().encode(entries) { try? data.write(to: file, options: .atomic) }
        } catch {
            failedPokedexEntryIDs.insert(speciesID)
            AppLog.write("pokedex entry fetch failed id=\(speciesID): \(error)")
        }
    }

    func pokedexEntryState(speciesID: Int) -> PokedexEntryState {
        if pokedexEntriesByID[speciesID] != nil {
            return pokedexEntryText(speciesID: speciesID).map(PokedexEntryState.text) ?? .none
        }
        return failedPokedexEntryIDs.contains(speciesID) ? .failed : .loading
    }

    func pokedexEntryText(speciesID: Int) -> String? {
        pokedexEntriesByID[speciesID]
            .flatMap { PokedexEntryText.pick($0, language: language) }
            .map(PokedexEntryText.clean)
    }

    /// Official item text: memory → `<dir>/<name>.json` → provider. Only a success is written.
    /// `itemName` comes from `ItemKind.apiName` or `EvolutionItem.rawValue` only (it names a file and a URL).
    func loadItemText(itemName: String) async {
        if itemTextsByName[itemName] != nil { return }
        if let running = itemTextRequests[itemName] { return await running.value }
        let file = itemTextDirectory.appendingPathComponent("\(itemName).json")
        if let disk = (try? Data(contentsOf: file)).flatMap({ try? JSONDecoder().decode([ItemText].self, from: $0) }) {
            itemTextsByName[itemName] = disk
            return
        }
        guard let itemTextProvider else { return }
        // Unstructured: a row closing must not cancel the request another view is waiting on.
        let request = Task {
            defer { itemTextRequests[itemName] = nil }
            do {
                let texts = try await itemTextProvider.itemTexts(itemName: itemName)
                itemTextsByName[itemName] = texts
                try? FileManager.default.createDirectory(at: itemTextDirectory, withIntermediateDirectories: true)
                if let data = try? JSONEncoder().encode(texts) { try? data.write(to: file, options: .atomic) }
            } catch {
                AppLog.write("item text fetch failed name=\(itemName): \(error)")
            }
        }
        itemTextRequests[itemName] = request
        await request.value
    }

    func itemDescription(_ kind: ItemKind) -> String {
        l.itemDescription(kind, official: officialItemText(kind.apiName))
    }

    func evolutionItemDescription(_ item: EvolutionItem) -> String {
        l.evolutionItemDescription(item, official: officialItemText(item.rawValue))
    }

    private func officialItemText(_ itemName: String) -> String? {
        itemTextsByName[itemName].flatMap { ItemTextRules.pick($0, itemName: itemName, language: language) }
    }

    /// Startup/background warmup for the only profile needed before a detail page is opened.
    func preparePokemonProfiles() async {
        guard let speciesID = state.active?.currentID else { return }
        await loadPokemonDetails(speciesID: speciesID)
    }

    private func enrichProfiles(for speciesID: Int, with details: PokemonDetails) {
        var changed = false
        for index in state.dex.indices where state.dex[index].finalID == speciesID {
            guard var profile = state.dex[index].profile else { continue }
            let before = profile
            profile.enrich(with: details)
            if profile != before {
                state.dex[index].profile = profile
                changed = true
            }
        }
        state.updateEveryMon { mon in
            guard mon.currentID == speciesID, var profile = mon.profile else { return }
            let before = profile
            profile.enrich(with: details)
            if profile != before {
                mon.profile = profile
                changed = true
            }
        }
        if changed { save() }
    }

    /// Additive migration for pre-profile saves. It never needs network and therefore cannot block launch.
    /// Deferred fields (gender/ability) are filled after the cached/detail fetch succeeds.
    private func migratePokemonProfilesIfNeeded() {
        var changed = false
        if var active = state.active, active.profile == nil {
            let key = "active:\(active.baseID):\(active.pathIDs.map(String.init).joined(separator: ",")):\(state.lastDate)"
            active.profile = rebuiltProfile(seed: PokemonProfileMigration.seed(key), instanceID: UUID().uuidString,
                                            reached: Array(active.pathIDs.prefix(active.stageIndex + 1)),
                                            boosted: active.hasGrowthBoost)
            state.active = active
            changed = true
        }
        for index in state.dex.indices {
            let entry = state.dex[index]
            if entry.profile == nil {
                // A graduate was fully grown; a released record only kept its reached forms.
                state.dex[index].profile = rebuiltProfile(
                    seed: PokemonProfileMigration.seed("dex:\(entry.id):\(entry.finalID)"), instanceID: entry.id,
                    reached: entry.chainOrder.isEmpty ? [entry.finalID] : entry.chainOrder, boosted: false,
                    fullyGrown: !entry.isReleased)
                changed = true
            }
        }
        if recoverMissingProfilesOfStoredMons() { changed = true }
        if !changed { return }

        // One recoverable snapshot before the first format expansion. Never overwrite it.
        let backup = fileURL.deletingLastPathComponent()
            .appendingPathComponent("companion-state.pre-profiles-v1.json")
        if FileManager.default.fileExists(atPath: fileURL.path),
           !FileManager.default.fileExists(atPath: backup.path) {
            try? FileManager.default.copyItem(at: fileURL, to: backup)
        }
        save()
        AppLog.write("pokemon profile migration complete — previous state kept as \(backup.lastPathComponent)")
    }

    /// Boxed and non-representative party individuals whose profile failed to decode get one back, keyed by
    /// the party slot id (kept in sync) or a deterministic box position id so a re-read yields the same id.
    private func recoverMissingProfilesOfStoredMons() -> Bool {
        func profile(for mon: MonState, key: String, instanceID: String) -> PokemonProfile {
            rebuiltProfile(seed: PokemonProfileMigration.seed(key), instanceID: instanceID,
                           reached: Array(mon.pathIDs.prefix(mon.stageIndex + 1)), boosted: mon.hasGrowthBoost)
        }
        var changed = false
        let representative = state.party.firstIndex { $0.id == state.representativeID } ?? 0
        for i in state.party.indices where i != representative {
            guard let mon = state.party[i].mon, mon.profile == nil else { continue }
            let id = state.party[i].id
            state.party[i].mon?.profile = profile(for: mon, key: "party:\(id):\(mon.baseID)", instanceID: id)
            changed = true
        }
        for b in state.boxes.indices {
            for m in state.boxes[b].mons.indices where state.boxes[b].mons[m].profile == nil {
                let mon = state.boxes[b].mons[m]
                let key = "box:\(b):\(m):\(mon.baseID):\(mon.pathIDs.map(String.init).joined(separator: ","))"
                state.boxes[b].mons[m].profile = profile(for: mon, key: key,
                                                         instanceID: "mon-\(String(PokemonProfileMigration.seed(key), radix: 16))")
                changed = true
            }
        }
        return changed
    }

    /// A profile for an individual whose own was lost (decode failure, pre-profile saves): the level is what the forms it
    /// reached demand (the highest evolution level on the way, else the hatch level), Lv.100 for a graduate.
    private func rebuiltProfile(seed: UInt64, instanceID: String, reached chain: [Int], boosted: Bool,
                                fullyGrown: Bool = false) -> PokemonProfile {
        var profile = PokemonProfile.generate(seed: seed, instanceID: instanceID)
        let evolutionLevels = zip(chain, chain.dropFirst()).compactMap { from, to in
            SpeciesGrowth.levelEvolutions(from: from).first { $0.to == to }?.minLevel
        }
        profile.level = fullyGrown ? PokemonBalance.maxLevel : evolutionLevels.max() ?? PokemonBalance.hatchLevel
        profile.experienceTokens = PokemonBalance.cumulativeAtStart(
            of: profile.level, group: SpeciesGrowth.group(of: chain.last ?? 0),
            growthMultiplier: boosted ? PokemonBalance.repeatGrowthMultiplier : 1)
        profile.evolutionCheckedLevel = profile.level
        return profile
    }

    /// One-time migration of a pre-levels save (#59): keep every individual's level and start its experience where
    /// that level starts, (level - 5) x the species' tokens per level. It never evolves anyone: a mon already past its
    /// evolution level evolves with its next level-up (`evolutionCheckedLevel` = the kept level). The file is copied
    /// next to the save first and never overwritten (same scheme as `pre-profiles-v1`).
    /// An imported save skips the copy: `backupStateBeforeImport` already kept what it replaces, and the file on disk
    /// is not the state being migrated.
    private func migrateExperienceIfNeeded(backUp: Bool = true) {
        var needed = false
        state.updateEveryMon { if $0.profile?.experienceTokens == nil, $0.profile != nil { needed = true } }
        guard needed else { return }
        let backup = fileURL.deletingLastPathComponent().appendingPathComponent("companion-state.pre-levels-v1.json")
        if backUp, FileManager.default.fileExists(atPath: fileURL.path), !FileManager.default.fileExists(atPath: backup.path) {
            try? FileManager.default.copyItem(at: fileURL, to: backup)
        }
        state.updateEveryMon { mon in
            guard mon.profile?.experienceTokens == nil, let level = mon.profile?.level else { return }
            let start = experienceAtStart(of: level, for: mon)
            mon.profile?.experienceTokens = start
            mon.profile?.evolutionCheckedLevel = level
        }
        save()
        AppLog.write("experience migration complete — previous state kept as \(backup.lastPathComponent)")
    }

    /// One-time migration (#61, D39): mints and rare candies left in the bag are paid back at their old shop prices
    /// into the spendable balance (`refundedTokens`) and removed from the inventory. The original file is copied next to the save first
    /// and never overwritten; nothing to refund (no keys, or only zero counts) means no copy. An imported save skips
    /// the copy (`backupStateBeforeImport` kept what it replaces).
    private func refundLegacyItemsIfNeeded(backUp: Bool = true) {
        let keys = [LegacyItemRefund.mintKey, LegacyItemRefund.rareCandyKey]
        guard keys.contains(where: { state.inventory[$0] != nil }) else { return }
        func owed(_ key: String, price: Int) -> Int {
            let count = min(max(0, state.inventory[key] ?? 0), LegacyItemRefund.maxCount)
            return price * count
        }
        let refund = owed(LegacyItemRefund.mintKey, price: LegacyItemRefund.mintPrice)
            + owed(LegacyItemRefund.rareCandyKey, price: LegacyItemRefund.rareCandyPrice)
        if refund > 0, backUp {
            let backup = fileURL.deletingLastPathComponent()
                .appendingPathComponent("companion-state.pre-shop-cleanup-v1.json")
            if FileManager.default.fileExists(atPath: fileURL.path), !FileManager.default.fileExists(atPath: backup.path) {
                try? FileManager.default.copyItem(at: fileURL, to: backup)
            }
        }
        keys.forEach { state.inventory[$0] = nil }
        state.refundedTokens = min(SaveTransfer.maxTokenValue, state.refundedTokens + refund)
        save()
        AppLog.write("shop cleanup refund: \(refund) tokens for removed mints and rare candies")
    }

    // MARK: 영속
    private func load() {
        guard let data = try? Data(contentsOf: fileURL) else { return }   // 파일 없음 = 신규 설치
        guard let s = try? JSONDecoder().decode(CompanionState.self, from: data) else {
            // 디코드 실패(전면 손상/미래 스키마) → 원본을 .corrupt 로 백업 후 유효한 스냅샷으로 복구 시도.
            let backup = fileURL.appendingPathExtension("corrupt")
            try? FileManager.default.removeItem(at: backup)
            do {
                try FileManager.default.moveItem(at: fileURL, to: backup)
                AppLog.write("companion state decode failed — original backed up to \(backup.lastPathComponent)")
            } catch {
                AppLog.write("failed to move corrupt state file to \(backup.lastPathComponent): \(error)")
            }

            if let recovered = SaveSnapshotManager.loadLatestValidSnapshot(for: fileURL) {
                state = SaveTransfer.sanitized(recovered.state)
                fixCosts(envelopeScale: recovered.growthDifficulty)   // before the save: the envelope is the only record of its scale
                AppLog.write("automatically recovered companion state from snapshot")
                save()
            } else {
                state = CompanionState()
                AppLog.write("no snapshot available, starting fresh")
            }
            return
        }
        // 불러오기 경계와 같은 정규화를 디스크에서 읽을 때도 건다. 불러오기만 막으면 **이미 저장된**
        // 극단값은 그대로 남아, 앱이 매 기동마다 같은 값을 읽어 산술 트랩으로 죽는 상태를 못 벗어난다
        // (디코드는 *성공*하므로 위의 .corrupt 복구도 발동하지 않는다). 여기서 걸면 자가 복구된다.
        state = SaveTransfer.sanitized(s)
        backUpBeforeHeldItems(data, decoded: s)
        backUpBeforeMovesRemoval(data)
        if CompanionState.isLegacyJSON(data) {
            legacyBackupPending = true
            convertedFromLegacy = true
            if ensureLegacyBackup() { legacyBackupPending = false }
        }
    }

    /// The original file, kept once when loading it moves or drops something in an individual's hands (D66). Never
    /// overwritten, and the file is not saved over until the copy exists. The conversion needs no marker: what it produces it leaves unchanged the next time.
    private func backUpBeforeHeldItems(_ data: Data, decoded: CompanionState) {
        func hands(_ s: CompanionState) -> [[String?]] {
            s.ownedMons.map { [$0.mega, $0.megaStone, $0.heldItem?.rawValue, $0.gmaxFed ? "fed" : nil] }
        }
        guard hands(decoded) != hands(state) else { return }
        pendingHeldItemsBackup = data
        _ = ensureHeldItemsBackup()
    }

    private func ensureHeldItemsBackup() -> Bool {
        guard let data = pendingHeldItemsBackup else { return true }
        let backup = fileURL.deletingLastPathComponent().appendingPathComponent("companion-state.pre-held-items-v1.json")
        if !FileManager.default.fileExists(atPath: backup.path) {
            do { try data.write(to: backup, options: .atomic) } catch {
                AppLog.write("held-items backup failed, keeping the file as is: \(error)")
                return false
            }
        }
        pendingHeldItemsBackup = nil
        return true
    }

    /// One-time copy of a save that still carries the removed `moves` key (#71), same scheme as `pre-profiles-v1`. Never overwritten.
    private func backUpBeforeMovesRemoval(_ data: Data) {
        guard data.range(of: Data("\"moves\"".utf8)) != nil else { return }
        let backup = fileURL.deletingLastPathComponent().appendingPathComponent("companion-state.pre-moves-removal-v1.json")
        guard !FileManager.default.fileExists(atPath: backup.path) else { return }
        do { try data.write(to: backup) } catch { AppLog.write("moves-removal backup failed: \(error)") }
    }

    /// One recoverable copy of the pre-conversion file (same scheme as `pre-profiles-v1`). Never overwritten.
    /// An existing copy counts as done; a failed copy leaves the original untouched (see `save()`).
    private func ensureLegacyBackup() -> Bool {
        let backup = fileURL.deletingLastPathComponent()
            .appendingPathComponent("companion-state.pre-party-v2.json")
        if !FileManager.default.fileExists(atPath: backup.path) {
            do { try FileManager.default.copyItem(at: fileURL, to: backup) } catch {
                AppLog.write("save v2 backup failed, keeping the v1 file as is: \(error)")
                return false
            }
        }
        AppLog.write("save v2 conversion — previous state kept as \(backup.lastPathComponent)")
        return true
    }
    func save() {
        if state.hasUnfitStone { state.returnUnfitStones() }   // an evolution can leave a stone that no longer fits
        refreshRepresentativeSubject()
        refreshPetSubject()
        checkDexCompletions()   // 보유 성장분이 영속되는 매 지점에서 세대 완성 알림을 한 번만 띄운다
        guard let data = try? JSONEncoder().encode(state) else { return }
        if legacyBackupPending {
            guard ensureLegacyBackup() else { return }   // keep the v1 original until it is backed up
            legacyBackupPending = false
        }
        guard ensureHeldItemsBackup() else { return }   // likewise the pre-D66 original
        guard (try? data.write(to: fileURL, options: .atomic)) != nil else { return }   // 부분 쓰기 손상 방지(펫 상태)
        if storedScalesPendingRemoval {
            removeStoredScales()
            storedScalesPendingRemoval = false
        }
    }
}
