import Foundation

/// What the floating pet shows (#41, D35). The menu bar always reads the representative.
enum PetDisplayMode: String, CaseIterable, Sendable { case representative, randomParty }

/// Pure decision: which party slot the floating pet shows. Clock and RNG are injected.
struct PetSubjectPicker {
    struct Slot: Equatable { let id: String; let isEgg: Bool }
    struct Shown: Equatable { let slotID: String; let switchedAt: Date }

    static let defaultPeriod: TimeInterval = 600

    /// `random(n)` returns an index in `0..<n` over the candidates; it is called only when a pick happens.
    static func pick(mode: PetDisplayMode, party: [Slot], representativeID: String, lastShown: Shown?,
                     now: Date, period: TimeInterval = defaultPeriod, random: (Int) -> Int) -> Shown {
        let individuals = party.filter { !$0.isEgg }
        guard mode == .randomParty, individuals.count > 1 else {
            return Shown(slotID: representativeID, switchedAt: lastShown?.switchedAt ?? now)
        }
        if let last = lastShown, individuals.contains(where: { $0.id == last.slotID }),
           now.timeIntervalSince(last.switchedAt) < period {
            return last
        }
        let candidates = individuals.filter { $0.id != lastShown?.slotID }
        return Shown(slotID: candidates[random(candidates.count)].id, switchedAt: now)
    }
}
