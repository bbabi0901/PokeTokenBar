import Foundation

/// 부화 후보 — 진화라인 시작점(base) 종과 공식 희귀도.
struct BaseSpecies: Sendable, Codable {
    let id: Int
    let captureRate: Int    // 3(뮤츠급)~255(캐터피급), 공식 희귀도 신호
}

/// 포켓몬 라인 데이터 제공(주입 가능 — 테스트는 스텁 사용).
protocol PokeProviding: Sendable {
    func line(baseSpeciesID: Int) async throws -> EvoLine
    /// 전국도감 범위 base 전체 인덱스 (GraphQL 1쿼리, 디스크 캐시).
    func baseSpeciesIndex() async throws -> [BaseSpecies]
    /// 단일 종이 base(진화 시작점)면 BaseSpecies, 아니면 nil.
    /// GraphQL 인덱스 엔드포인트 장애 시 REST(pokemon-species)로 부화 후보를 뽑는 폴백용.
    func baseSpecies(id: Int) async throws -> BaseSpecies?
}

/// Separate from `PokeProviding` so existing evolution-only test doubles stay small.
protocol PokemonDetailProviding: Sendable {
    func pokemonDetails(speciesID: Int) async throws -> PokemonDetails
    /// The appearance's own data (types, stats): a regional form's `pokemon` variety. Other forms keep the species data.
    func pokemonDetails(speciesID: Int, form: PokemonForm?) async throws -> PokemonDetails
    /// A Mega / Primal variety's own data (types, stats), cached by `megaPokemonID`.
    func pokemonDetails(megaPokemonID: Int, speciesID: Int) async throws -> PokemonDetails
    /// A Gigantamax variety's own data (types, stats), cached by `gmaxPokemonID`.
    func pokemonDetails(gmaxPokemonID: Int, speciesID: Int) async throws -> PokemonDetails
}

extension PokemonDetailProviding {
    func pokemonDetails(speciesID: Int, form: PokemonForm?) async throws -> PokemonDetails {
        try await pokemonDetails(speciesID: speciesID)
    }
    func pokemonDetails(megaPokemonID: Int, speciesID: Int) async throws -> PokemonDetails {
        try await pokemonDetails(speciesID: speciesID)
    }
    func pokemonDetails(gmaxPokemonID: Int, speciesID: Int) async throws -> PokemonDetails {
        try await pokemonDetails(speciesID: speciesID)
    }
}

/// PokéAPI 클라이언트 — 종/진화체인을 런타임 fetch + 파싱. 포켓몬 데이터는 레포에 번들하지 않는다.
/// species 응답은 actor 캐시(다국어 이름 재사용).
actor PokeAPIClient: PokeProviding, PokemonDetailProviding, PokedexEntryProviding, ItemTextProviding {
    static let shared = PokeAPIClient()
    private let base = URL(string: "https://pokeapi.co/api/v2")!
    static var langCodes: [String] { AppLanguage.allCases.flatMap(\.apiCodes) }
    private var speciesCache: [Int: SpeciesDTO] = [:]
    private var lineCache: [Int: EvoLine] = [:]   // 프리패칭 → 부화 순간 네트워크 0
    private var detailsCache: [Int: PokemonDetails] = [:]

    /// Resolved per use (PTB_STATE_DIR can change in tests), never cached.
    private static var detailsDirectory: URL {
        let dir = AppStatePaths.directory().appendingPathComponent("pokemon-details-v1", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
    private struct DetailSnapshot: Codable {
        let fetchedAt: Date
        let details: PokemonDetails
    }

    func pokemonDetails(speciesID: Int) async throws -> PokemonDetails {
        try await pokemonDetails(speciesID: speciesID, form: nil)
    }

    /// Battle metadata of the default form, or of a regional form's variety (cached by variety id, so the
    /// default's entry is never overwritten). Memory → 30-day disk cache → REST, with stale disk fallback offline.
    func pokemonDetails(speciesID: Int, form: PokemonForm?) async throws -> PokemonDetails {
        try await details(varietyID: PokemonForm.detailsVarietyID(speciesID: speciesID, form: form), speciesID: speciesID)
    }

    func pokemonDetails(megaPokemonID: Int, speciesID: Int) async throws -> PokemonDetails {
        try await details(varietyID: megaPokemonID, speciesID: speciesID)
    }

    func pokemonDetails(gmaxPokemonID: Int, speciesID: Int) async throws -> PokemonDetails {
        try await details(varietyID: gmaxPokemonID, speciesID: speciesID)
    }

    private func details(varietyID: Int, speciesID: Int) async throws -> PokemonDetails {
        if let cached = detailsCache[varietyID] { return cached }
        let file = Self.detailsDirectory.appendingPathComponent("\(varietyID).json")
        let disk = (try? Data(contentsOf: file))
            .flatMap { try? JSONDecoder().decode(DetailSnapshot.self, from: $0) }
        if let disk, Date().timeIntervalSince(disk.fetchedAt) < 30 * 86400 {
            detailsCache[varietyID] = disk.details
            return disk.details
        }
        do {
            let dto: PokemonDTO = try await get(base.appendingPathComponent("pokemon/\(varietyID)"))
            let speciesDTO = try await species(speciesID)
            let details = PokemonDetails(
                speciesID: speciesID,
                name: dto.name,
                height: dto.height,
                weight: dto.weight,
                baseExperience: dto.base_experience,
                genderRate: speciesDTO.gender_rate ?? -1,
                types: dto.types.sorted { $0.slot < $1.slot }.map { $0.type.name },
                baseStats: Dictionary(uniqueKeysWithValues: dto.stats.map { ($0.stat.name, $0.base_stat) }),
                abilities: dto.abilities.map {
                    PokemonAbilityOption(name: $0.ability.name, slot: $0.slot, isHidden: $0.is_hidden)
                }.sorted { $0.slot < $1.slot })
            detailsCache[varietyID] = details
            if let data = try? JSONEncoder().encode(DetailSnapshot(fetchedAt: Date(), details: details)) {
                try? data.write(to: file, options: .atomic)
            }
            return details
        } catch {
            if let disk {
                detailsCache[varietyID] = disk.details
                return disk.details
            }
            throw error
        }
    }

    /// Every flavor text row of `pokemon-species/{id}`, in API order (rides the cached species response).
    func pokedexEntries(speciesID: Int) async throws -> [FlavorText] {
        PokedexEntryText.rows(from: try await species(speciesID).flavor_text_entries)
    }

    func itemTexts(itemName: String) async throws -> [ItemText] {
        ItemTextRules.rows(from: try await get(base.appendingPathComponent("item/\(itemName)")))
    }

    func line(baseSpeciesID: Int) async throws -> EvoLine {
        if let cached = lineCache[baseSpeciesID] { return cached }
        let baseSpecies = try await species(baseSpeciesID)
        // PokéAPI 응답의 URL — 비정상/빈 값이면 force-unwrap 대신 throw(앱은 알 상태 유지).
        guard let chainURL = Self.validatedChainURL(baseSpecies.evolution_chain.url) else {
            throw URLError(.badURL)
        }
        let chainDTO: ChainDTO = try await get(chainURL)
        let tree = node(from: chainDTO.chain)
        let rarity = Rarity.from(captureRate: baseSpecies.capture_rate,
                                 isLegendary: baseSpecies.is_legendary,
                                 isMythical: baseSpecies.is_mythical)
        // Keep all API languages so later app-language additions can reuse persisted names.
        var names: [Int: [String: String]] = [:]
        for id in allIDs(tree) {
            let sp = try await species(id)
            names[id] = PokemonNameLocalization.collect(sp.names)
        }
        let line = EvoLine(baseID: baseSpeciesID, tree: tree, rarity: rarity, names: names)
        lineCache[baseSpeciesID] = line
        return line
    }

    // MARK: base 인덱스 (부화 후보)

    private var baseIndexCache: [BaseSpecies]?
    private var restBuildInFlight = false
    private var restBuildTried = false   // 세션당 1회 (GraphQL 다운 시 REST 인덱스 구축 트리거)
    private let baseIndexFile: URL
    /// `nil` = the real Application Support file; tests pass their own.
    init(baseIndexFile: URL? = nil) {
        self.baseIndexFile = baseIndexFile ?? Self.defaultBaseIndexFile
    }
    private static let defaultBaseIndexFile: URL = {
        AppStatePaths.directory().appendingPathComponent("base-index.json")
    }()
    /// `maxID` is the upper bound of the range the entries were fetched for. A file without it (written before
    /// the range grew past #649) or with another bound is not current: it is refetched, and only used offline.
    private struct BaseIndexSnapshot: Codable {
        let fetchedAt: Date
        let entries: [BaseSpecies]
        var maxID: Int?
        var coversCurrentRange: Bool { maxID == PokedexRegion.nationalRange.upperBound }
    }
    private struct GraphQLBaseResponse: Decodable {
        struct DataBox: Decodable { let pokemonspecies: [Row] }
        struct Row: Decodable { let id: Int; let capture_rate: Int }
        let data: DataBox
    }

    /// 전국도감 범위 base(진화라인 시작점) 전체 — PokéAPI GraphQL 1쿼리.
    /// 우선순위: 메모리 캐시 → 디스크 캐시(30일 TTL) → GraphQL fetch(성공 시 디스크 갱신)
    /// → TTL 지난 디스크라도 있으면 사용(오프라인 폴백). 전부 실패 시 throw(알 유지, 다음 틱 재시도).
    func baseSpeciesIndex() async throws -> [BaseSpecies] {
        if let c = baseIndexCache { return c }
        let disk = (try? Data(contentsOf: baseIndexFile))
            .flatMap { try? JSONDecoder().decode(BaseIndexSnapshot.self, from: $0) }
        if let disk, disk.coversCurrentRange, Date().timeIntervalSince(disk.fetchedAt) < 30 * 86400, !disk.entries.isEmpty {
            baseIndexCache = disk.entries
            return disk.entries
        }
        do {
            let entries = try await fetchBaseIndex()
            baseIndexCache = entries
            persistBaseIndex(entries)
            return entries
        } catch {
            if let disk, !disk.entries.isEmpty {   // 오프라인 — 오래된 인덱스라도 사용
                // 옛 범위의 캐시는 메모리에 고정하지 않는다 — 다음 호출이 다시 받기를 시도한다.
                if disk.coversCurrentRange { baseIndexCache = disk.entries }
                return disk.entries
            }
            // GraphQL 다운 + 캐시 없음 → REST 로 인덱스를 백그라운드 구축(세션 1회).
            // 이번 부화는 per-hatch REST 폴백(chooseBaseViaREST)이 즉시 처리하고,
            // 구축이 끝나면 디스크 캐시로 남아 이후 선택이 가중·수집반영·오프라인가능으로 복귀한다.
            if !restBuildTried {
                restBuildTried = true
                Task { await self.buildBaseIndexViaREST() }
            }
            AppLog.write("base index (GraphQL) failed, no cache — REST build triggered; per-hatch fallback handles now: \(error)")
            throw error
        }
    }

    private func persistBaseIndex(_ entries: [BaseSpecies]) {
        let snapshot = BaseIndexSnapshot(fetchedAt: Date(), entries: entries, maxID: PokedexRegion.nationalRange.upperBound)
        if let data = try? JSONEncoder().encode(snapshot) { try? data.write(to: baseIndexFile, options: .atomic) }
    }

    /// GraphQL base 인덱스 엔드포인트 장애 시 REST(pokemon-species/{id})로 base 인덱스를 직접 구축·영속.
    /// 한 번 성공하면 base-index.json(30일)으로 남아 이후 선택은 네트워크 없이 가중·수집반영으로 동작 →
    /// 부화가 특정 엔드포인트 생존에 영구히 묶이지 않게 하는 자가치유 캐시. PokéAPI 배려로 소규모 동시성.
    func buildBaseIndexViaREST() async {
        guard baseIndexCache == nil, !restBuildInFlight else { return }
        restBuildInFlight = true
        defer { restBuildInFlight = false }
        AppLog.write("base index: building via REST (GraphQL unavailable)…")
        var bases: [BaseSpecies] = []
        var anyFailed = false   // a thrown request, unlike a nil (evolved species) answer, means the index is incomplete
        let batchSize = 6
        var start = 1
        let maxID = PokedexRegion.nationalRange.upperBound
        while start <= maxID {
            let end = min(start + batchSize - 1, maxID)
            let (found, failed) = await withTaskGroup(of: (BaseSpecies?, Bool).self) { group -> ([BaseSpecies], Bool) in
                for id in start...end {
                    group.addTask {
                        do { return (try await self.baseSpecies(id: id), false) } catch { return (nil, true) }
                    }
                }
                var acc: [BaseSpecies] = []
                var anyThrew = false
                for await (r, threw) in group {
                    if let r { acc.append(r) }
                    anyThrew = anyThrew || threw
                }
                return (acc, anyThrew)
            }
            bases.append(contentsOf: found)
            anyFailed = anyFailed || failed
            start += batchSize
        }
        // 대부분 실패(네트워크 불안정)면 빈약한 인덱스를 세션에도 쓰지 않는다(per-hatch REST 폴백 유지). 하한 150은 세션 사용 하한.
        guard bases.count >= 150 else {
            AppLog.write("base index: REST build incomplete (\(bases.count)) — not cached, will retry next session")
            return
        }
        bases.sort { $0.id < $1.id }
        baseIndexCache = bases   // serves this session even when partial
        // A partial index must not be written: a later client would trust it as the complete range.
        guard !anyFailed else {
            AppLog.write("base index: REST build partial (\(bases.count)) — used this session, not persisted")
            return
        }
        persistBaseIndex(bases)
        AppLog.write("base index: REST build done — \(bases.count) bases persisted (offline-capable now)")
    }

    private func fetchBaseIndex() async throws -> [BaseSpecies] {
        guard AppEnv.allowsLiveContentFetch else { throw URLError(.notConnectedToInternet) }
        // 공식 GraphQL — evolves_from IS NULL(=base) + id ≤ 전국도감 상한
        guard let url = URL(string: "https://graphql.pokeapi.co/v1beta2") else { throw URLError(.badURL) }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 15
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        // 메타몽(#132)은 위장 리빌 전용 → 일반 부화 풀에서 제외(_neq).
        let maxID = PokedexRegion.nationalRange.upperBound
        let query = "{ pokemonspecies(where: {evolves_from_species_id: {_is_null: true}, id: {_lte: \(maxID), _neq: \(PokemonOdds.dittoSpeciesID)}}, order_by: {id: asc}) { id capture_rate } }"
        req.httpBody = try JSONSerialization.data(withJSONObject: ["query": query])
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        let decoded = try JSONDecoder().decode(GraphQLBaseResponse.self, from: data)
        let entries = decoded.data.pokemonspecies.map { BaseSpecies(id: $0.id, captureRate: $0.capture_rate) }
        guard !entries.isEmpty else { throw URLError(.cannotParseResponse) }
        return entries
    }

    private func species(_ id: Int) async throws -> SpeciesDTO {
        if let c = speciesCache[id] { return c }
        let dto: SpeciesDTO = try await get(base.appendingPathComponent("pokemon-species/\(id)"))
        speciesCache[id] = dto
        return dto
    }

    /// REST 폴백 — 단일 종 상세(pokemon-species/{id})로 base 여부·capture_rate 판정.
    /// GraphQL base 인덱스가 죽어도 REST(pokeapi.co/api/v2)는 별개 엔드포인트라 동작한다.
    func baseSpecies(id: Int) async throws -> BaseSpecies? {
        guard id != PokemonOdds.dittoSpeciesID else { return nil }   // 메타몽은 위장 리빌 전용 — 일반 부화 제외
        let dto = try await species(id)
        guard dto.evolves_from_species == nil else { return nil }   // 진화 중간체는 부화 후보 아님
        return BaseSpecies(id: id, captureRate: dto.capture_rate)
    }

    private func get<T: Decodable>(_ url: URL) async throws -> T {
        guard AppEnv.allowsLiveContentFetch else { throw URLError(.notConnectedToInternet) }
        var req = URLRequest(url: url)
        req.timeoutInterval = 15
        let (data, _) = try await URLSession.shared.data(for: req)
        return try JSONDecoder().decode(T.self, from: data)
    }

    private func node(from link: ChainLink) -> EvoNode {
        EvoNode(speciesID: Self.id(from: link.species.url ?? ""),
                children: link.evolves_to.map(node(from:)))
    }
    private func allIDs(_ n: EvoNode) -> [Int] { [n.speciesID] + n.children.flatMap(allIDs) }

    static func id(from speciesURL: String) -> Int {
        // ".../pokemon-species/{id}/"
        let parts = speciesURL.split(separator: "/").filter { !$0.isEmpty }
        return Int(parts.last ?? "0") ?? 0
    }

    /// PokéAPI evolution_chain URL 검증(SSRF 가드) — 서버 제어 문자열이므로 https + pokeapi.co 로 고정해
    /// 응답 변조 시 임의 호스트 fetch 를 막는다. 부적합하면 nil(호출부가 throw → 앱은 알 상태 유지).
    static func validatedChainURL(_ raw: String) -> URL? {
        guard let url = URL(string: raw), url.scheme == "https", url.host == "pokeapi.co" else { return nil }
        return url
    }
}

// MARK: - DTO (PokéAPI 응답 부분 디코드)

struct SpeciesDTO: Decodable, Sendable {
    let capture_rate: Int
    let is_legendary: Bool
    let is_mythical: Bool
    let names: [NameDTO]
    let evolution_chain: URLRef
    let evolves_from_species: NamedRef?   // nil = 진화라인 시작점(base)
    let gender_rate: Int?
    let flavor_text_entries: [FlavorTextDTO]?
}
struct FlavorTextDTO: Decodable, Sendable { let flavor_text: String; let language: NamedRef }
struct NameDTO: Decodable, Sendable { let name: String; let language: NamedRef }
struct NamedRef: Decodable, Sendable { let name: String; let url: String? }
struct URLRef: Decodable, Sendable { let url: String }
struct ChainDTO: Decodable, Sendable { let chain: ChainLink }
struct ChainLink: Decodable, Sendable {
    let species: NamedRef
    let evolves_to: [ChainLink]
}

struct PokemonDTO: Decodable, Sendable {
    let name: String
    let height: Int
    let weight: Int
    let base_experience: Int?
    let types: [PokemonTypeDTO]
    let abilities: [PokemonAbilityDTO]
    let stats: [PokemonStatDTO]
}
struct PokemonTypeDTO: Decodable, Sendable { let slot: Int; let type: NamedRef }
struct PokemonAbilityDTO: Decodable, Sendable {
    let is_hidden: Bool
    let slot: Int
    let ability: NamedRef
}
struct PokemonStatDTO: Decodable, Sendable { let base_stat: Int; let stat: NamedRef }
