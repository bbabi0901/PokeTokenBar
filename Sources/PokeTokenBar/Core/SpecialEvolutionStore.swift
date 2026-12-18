import Foundation

/// How far a revealed special condition has come: `current` of `goal` (the detail view shows "12/20").
struct EvolutionProgress: Equatable {
    let current: Int
    let goal: Int
}

/// Special evolutions (#70, D24 / D43): Bisharp (releases), Stantler and Primeape (five-hour segments as the representative),
/// Ursaring (Peat Block on a full-moon night).
extension CompanionStore {
    static let segmentLength: TimeInterval = 5 * 3600
    /// Tokens in one fallback segment (without limit info) that stand in for "half of the five-hour limit", at difficulty 1.0.
    static let heavySegmentTokens = 100_000_000

    func releasedCount(ofSpecies speciesID: Int) -> Int { state.releasedBySpecies[speciesID] ?? 0 }
    func usageSegments(of instanceID: String) -> Int { state.individual(id: instanceID)?.usageSegments ?? 0 }
    func heavySegments(of instanceID: String) -> Int { state.individual(id: instanceID)?.heavySegments ?? 0 }

    /// Progress toward a REVEALED special row of this individual's species; nil for a hidden row, the Peat Block, or no such row.
    func evolutionProgress(of instanceID: String, toward speciesID: Int) -> EvolutionProgress? {
        guard let mon = state.individual(id: instanceID), state.ownsSpecies(speciesID),
              let edge = HiddenEvolutions.edges(from: mon.currentID).first(where: { $0.to == speciesID }) else { return nil }
        let counter: (current: Int, goal: Int)
        if let n = edge.releasedCount { counter = (releasedCount(ofSpecies: mon.currentID), n) }
        else if let n = edge.usageSegments { counter = (mon.usageSegments, n) }
        else if let n = edge.heavySegments { counter = (mon.heavySegments, n) }
        else { return nil }
        return EvolutionProgress(current: min(counter.current, counter.goal), goal: counter.goal)
    }

    /// The session window the limit detection just saw (the first one with an epoch); a call without one keeps the earlier window.
    func recordSessionWindow(from windows: [CandyWindow]) {
        if let window = windows.first(where: { $0.kind == .session && $0.epoch != nil }) { latestSessionWindow = window }
    }

    /// Counts the segment this token update falls in for the representative. Called on every update that added tokens, before the
    /// level-up check. The segment is the latest session window (its epoch); without one, a fallback segment of 5 hours that starts
    /// at the first use and again at the first use after it ends.
    func countSegments(delta: Int) {
        let key: String
        let heavy: Bool
        if let window = latestSessionWindow {
            key = "window:\(window.epoch ?? window.key)"
            heavy = window.utilization >= 50
        } else {
            let at = now
            mutateState { s in
                let running = s.tokenSegmentStart.map { at < $0.addingTimeInterval(Self.segmentLength) } ?? false
                if !running {
                    s.tokenSegmentStart = at
                    s.tokenSegmentTokens = 0
                }
                s.tokenSegmentTokens = Self.saturatingAdd(s.tokenSegmentTokens, delta)
            }
            key = "fallback:\(state.tokenSegmentStart?.timeIntervalSince1970 ?? 0)"
            heavy = Double(state.tokenSegmentTokens) >= Double(Self.heavySegmentTokens) * growthDifficulty
        }
        guard var mon = state.active else { return }
        if mon.usageSegmentKey != key {
            mon.usageSegments = Self.saturatingAdd(mon.usageSegments, 1)
            mon.usageSegmentKey = key
        }
        if heavy, mon.heavySegmentKey != key {
            mon.heavySegments = Self.saturatingAdd(mon.heavySegments, 1)
            mon.heavySegmentKey = key
        }
        mutateState { $0.active = mon }
    }

    private static func saturatingAdd(_ value: Int, _ n: Int) -> Int {
        value > SaveTransfer.maxTokenValue - n ? SaveTransfer.maxTokenValue : value + n
    }

    /// The special parts of a hidden row hold for `mon` on a level-up. The Peat Block never evolves by level.
    func specialConditionsHold(_ edge: HiddenEvolution, for mon: MonState) -> Bool {
        if edge.peatBlock { return false }
        if let n = edge.releasedCount, releasedCount(ofSpecies: mon.currentID) < n { return false }
        if let n = edge.usageSegments, mon.usageSegments < n { return false }
        if let n = edge.heavySegments, mon.heavySegments < n { return false }
        return true
    }

    /// What the Peat Block turns `mon` into right now: its species has a Peat Block row and it is a full-moon night. Everstone and
    /// Ditto-disguise checks are the caller's.
    func peatBlockTarget(for mon: MonState) -> Int? {
        guard MoonPhase.isFullMoonNight(now) else { return nil }
        return HiddenEvolutions.edges(from: mon.currentID).first(where: \.peatBlock)?.to
    }
}
