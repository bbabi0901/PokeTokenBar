import Foundation

/// Pokérus (#115, D58): a status an individual carries. The JSON form is Swift's synthesized one
/// (`{"infected":{"strainDays":4,"daysLeft":2}}`, `{"cured":{}}`). An out-of-range status fails to decode, so every optional
/// read (`MonState`, in saves and trade payloads alike) turns it into "none" while the individual itself still decodes.
enum PokerusStatus: Equatable, Hashable, Sendable {
    case infected(strainDays: Int, daysLeft: Int)
    case cured

    static let strainRange = 1...4
}

extension PokerusStatus: Codable {
    private enum Synthesized: String, CodingKey { case infected, cured }
    private enum InfectedKeys: String, CodingKey { case strainDays, daysLeft }
    private enum CuredKeys: CodingKey {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Synthesized.self)
        if c.contains(.infected) {
            let i = try c.nestedContainer(keyedBy: InfectedKeys.self, forKey: .infected)
            let strain = try i.decode(Int.self, forKey: .strainDays), left = try i.decode(Int.self, forKey: .daysLeft)
            guard Self.strainRange.contains(strain), (1...strain).contains(left) else {
                throw DecodingError.dataCorruptedError(forKey: .infected, in: c, debugDescription: "pokerus out of range")
            }
            self = .infected(strainDays: strain, daysLeft: left)
        } else if c.contains(.cured) {
            self = .cured
        } else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "unknown pokerus status"))
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Synthesized.self)
        switch self {
        case .infected(let strain, let left):
            var i = c.nestedContainer(keyedBy: InfectedKeys.self, forKey: .infected)
            try i.encode(strain, forKey: .strainDays)
            try i.encode(left, forKey: .daysLeft)
        case .cured:
            _ = c.nestedContainer(keyedBy: CuredKeys.self, forKey: .cured)
        }
    }
}

enum PokerusEvent: Equatable, Hashable, Sendable {
    case onset(slotID: String)
    case spread(from: String, to: String)
    case cured(slotID: String)
}

/// The dice of a Pokérus day, so a test can script them.
protocol PokerusRandom {
    /// One roll per (infected, neighbour) pair.
    mutating func spreads(fromIndex: Int, toIndex: Int) -> Bool
    /// Asked only when an onset is possible.
    mutating func onsetHits() -> Bool
    /// 1...4.
    mutating func strainDays() -> Int
}

struct SystemPokerusRandom: PokerusRandom {
    init() {}
    func spreads(fromIndex: Int, toIndex: Int) -> Bool { Int.random(in: 0..<3) == 0 }
    func onsetHits() -> Bool { Int.random(in: 0..<64) == 0 }
    func strainDays() -> Int { Int.random(in: PokerusStatus.strainRange) }
}

/// The day being accumulated ("yyyy-MM-dd") and whether tokens were used on it so far. A day is judged only once it is over.
struct PokerusAccumulation: Equatable, Sendable {
    var day: String
    var tokensUsed: Bool
}

enum Pokerus {
    /// Days processed at most in one `advance`, the most recent ones.
    static let maxCatchUpDays = 7

    /// One finished day on the party: spread (token day), countdown, onset (token day).
    static func processDay<R: PokerusRandom>(party: [PartySlot], representativeIndex: Int?, tokensUsed: Bool,
                                            random: inout R) -> (party: [PartySlot], events: [PokerusEvent]) {
        var party = party
        var events: [PokerusEvent] = []
        func status(_ i: Int) -> PokerusStatus? { party.indices.contains(i) ? party[i].mon?.pokerus : nil }
        // Neighbours are the Home's display order: the representative first, then the others in party order.
        let order = displayOrder(count: party.count, representativeIndex: representativeIndex)
        let before = order.filter { if case .infected = status($0) { return true } else { return false } }

        if tokensUsed {
            for i in before {
                guard case .infected(let strain, _)? = status(i), let p = order.firstIndex(of: i) else { continue }
                for q in [p - 1, p + 1] where order.indices.contains(q) {
                    let j = order[q]
                    guard party[j].mon != nil, status(j) == nil, random.spreads(fromIndex: p, toIndex: q) else { continue }
                    party[j].mon?.pokerus = .infected(strainDays: strain, daysLeft: strain)
                    events.append(.spread(from: party[i].id, to: party[j].id))
                }
            }
        }

        for i in before {
            guard case .infected(let strain, let left)? = status(i) else { continue }
            if left <= 1 {
                party[i].mon?.pokerus = .cured
                events.append(.cured(slotID: party[i].id))
            } else {
                party[i].mon?.pokerus = .infected(strainDays: strain, daysLeft: left - 1)
            }
        }

        let anyInfected = party.indices.contains { if case .infected = status($0) { return true } else { return false } }
        if tokensUsed, !anyInfected, let r = representativeIndex, party.indices.contains(r),
           party[r].mon != nil, status(r) != .cured, random.onsetHits() {
            let strain = random.strainDays()
            party[r].mon?.pokerus = .infected(strainDays: strain, daysLeft: strain)
            events.append(.onset(slotID: party[r].id))
        }
        return (party, events)
    }

    /// Accumulate today's tokens flag; judge the days that ended since the last call (see `PokerusAccumulation`).
    /// Anything that is not a "yyyy-MM-dd" day as `today` changes nothing.
    static func advance<R: PokerusRandom>(party: [PartySlot], representativeIndex: Int?, accumulating: PokerusAccumulation?,
                                          today: String, tokensUsedNow: Bool, random: inout R)
        -> (party: [PartySlot], events: [PokerusEvent], accumulating: PokerusAccumulation) {
        let fresh = PokerusAccumulation(day: today, tokensUsed: tokensUsedNow)
        guard let todayNumber = dayNumber(today) else {
            return (party, [], accumulating ?? fresh)   // the store never calls with one (`isDay`)
        }
        guard let accumulating, let accumulatedNumber = dayNumber(accumulating.day) else { return (party, [], fresh) }
        if todayNumber == accumulatedNumber {
            return (party, [], PokerusAccumulation(day: accumulating.day, tokensUsed: accumulating.tokensUsed || tokensUsedNow))
        }
        if todayNumber < accumulatedNumber { return (party, [], accumulating) }

        // The accumulated day (with its flag) and every day between it and today (without): keep the most recent days.
        let ended = todayNumber - accumulatedNumber
        let processed = min(ended, maxCatchUpDays)
        var party = party, events: [PokerusEvent] = []
        for k in 0..<processed {
            let isAccumulatedDay = k == 0 && ended <= maxCatchUpDays
            let day = processDay(party: party, representativeIndex: representativeIndex,
                                 tokensUsed: isAccumulatedDay && accumulating.tokensUsed, random: &random)
            party = day.party
            events += day.events
        }
        return (party, events, fresh)
    }

    /// Party array indices in the Home's display order (`HomePartyMenu.lead` + `rows`): the representative, then the rest in array order.
    static func displayOrder(count: Int, representativeIndex: Int?) -> [Int] {
        let all = Array(0..<count)
        guard let r = representativeIndex, all.contains(r) else { return all }
        return [r] + all.filter { $0 != r }
    }

    static func isDay(_ key: String) -> Bool { dayNumber(key) != nil }

    /// Days since 1970-01-01 of a "yyyy-MM-dd" key, nil for anything else (including a date that does not exist).
    private static func dayNumber(_ key: String) -> Int? {
        let parts = key.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
              let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let components = DateComponents(year: y, month: m, day: d)
        guard let date = calendar.date(from: components),
              calendar.dateComponents([.year, .month, .day], from: date) == components else { return nil }
        return Int((date.timeIntervalSince1970 / 86_400).rounded(.down))
    }
}

extension MonState {
    /// Experience this individual takes for `delta` tokens: doubled while infected (Pokérus). The doubling is on the tokens
    /// received, not on tokens-per-level, so earned experience is never re-read when an infection starts or ends.
    func pokerusExperience(_ delta: Int) -> Int {
        guard case .infected? = pokerus else { return delta }
        return min(delta, SaveTransfer.maxTokenValue) * 2
    }
}
