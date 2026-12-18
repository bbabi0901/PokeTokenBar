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
    /// level-up check. A segment is identified by its START TIME, not by a string that can drift or vanish on relaunch: the latest
    /// session window that has not reset yet gives `reset - 5h`; without one, a fallback segment of 5 hours starts at the first use
    /// and again at the first use after it ends. The individual keeps the start of its last counted segment ("t:<unix>"); a use counts
    /// when its segment starts at least 5h - 30min after that for a window start (slack for reset-time drift) or a full 5h for a fallback start. A window reset more than 5h ahead is ignored.
    func countSegments(delta: Int) {
        let at = now
        var start: Date?
        var fromWindow = false
        var heavy = false
        if let window = latestSessionWindow, let reset = Self.parseEpoch(window.epoch) {
            if reset <= at {
                latestSessionWindow = nil   // reset already passed: the token fallback takes over
            } else if reset <= at.addingTimeInterval(Self.segmentLength) {   // a reset more than 5h ahead is impossible: ignored
                start = reset.addingTimeInterval(-Self.segmentLength)
                fromWindow = true
                heavy = window.utilization >= 50
            }
        }
        if start == nil {
            mutateState { s in
                let running = s.tokenSegmentStart.map { $0 <= at && at < $0.addingTimeInterval(Self.segmentLength) } ?? false
                if !running {
                    s.tokenSegmentStart = at
                    s.tokenSegmentTokens = 0
                }
                s.tokenSegmentTokens = Self.saturatingAdd(s.tokenSegmentTokens, delta)
            }
            start = state.tokenSegmentStart ?? at
            heavy = Double(state.tokenSegmentTokens) >= Double(Self.heavySegmentTokens) * growthDifficulty
        }
        let segmentStart = start ?? at
        let key = "t:\(Int(segmentStart.timeIntervalSince1970))"
        guard var mon = state.active else { return }
        let usage = Self.advance(last: mon.usageSegmentKey, to: key, start: segmentStart, fromWindow: fromWindow, eligible: true)
        mon.usageSegmentKey = usage.key
        if usage.counted { mon.usageSegments = Self.saturatingAdd(mon.usageSegments, 1) }
        let heavyStep = Self.advance(last: mon.heavySegmentKey, to: key, start: segmentStart, fromWindow: fromWindow, eligible: heavy)
        mon.heavySegmentKey = heavyStep.key
        if heavyStep.counted { mon.heavySegments = Self.saturatingAdd(mon.heavySegments, 1) }
        mutateState { $0.active = mon }
    }

    /// Whether a segment `key` (starting at `start`) is a new one after `last`, and the key to remember. No remembered start means
    /// new. Only a window-derived start gets the tolerance; a fallback start must be a full 5h after the last counted start. A new but
    /// ineligible segment keeps `last`, so a later eligible update in it still counts. In the same segment a real window's start
    /// replaces the remembered one, so a fallback segment lines up with the window that later appears.
    private static func advance(last: String?, to key: String, start: Date, fromWindow: Bool, eligible: Bool) -> (key: String?, counted: Bool) {
        let slack = fromWindow ? segmentTolerance : 0
        let isNew = parseKeyStart(last).map { start >= $0.addingTimeInterval(segmentLength - slack) } ?? true
        if isNew { return eligible ? (key, true) : (last, false) }
        return (fromWindow ? key : last, false)
    }

    private static let segmentTolerance: TimeInterval = 30 * 60

    private static func parseKeyStart(_ key: String?) -> Date? {
        guard let key, key.hasPrefix("t:"), let t = TimeInterval(key.dropFirst(2)) else { return nil }
        return Date(timeIntervalSince1970: t)
    }

    private static func parseEpoch(_ epoch: String?) -> Date? {
        guard let epoch else { return nil }
        let f = ISO8601DateFormatter()
        if let d = f.date(from: epoch) { return d }
        f.formatOptions.insert(.withFractionalSeconds)
        return f.date(from: epoch)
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
