import Foundation

// Trade core (#94, D8 / D26 / D28 / D50, §5.4): apply an individual received from a trade partner. No transport here:
// the caller hands over the JSON of a `PartySlot` and the species the partner offered.

enum TradeRejection: Error, Equatable, Sendable { case duplicateID, boxFull, unknownSpecies, corrupt, lineUnavailable }

enum TradeReceiveResult: Equatable, Sendable {
    /// `evolvedTo` = the species it became on arrival, nil = no trade evolution (eggs too).
    case received(instanceID: String, evolvedTo: Int?)
    case rejected(TradeRejection)
}

/// What a trade evolution asks besides the trade itself, keyed by the evolved species (unique across the table).
/// A target in none of the three groups does not evolve here.
enum TradeEvolutionCondition {
    /// Category B: the trade alone.
    static let plain: Set<Int> = [65, 68, 76, 94, 526, 534, 709, 711]
    /// Category C: the item held through the trade.
    static let heldItem: [Int: EvolutionItem] = [
        186: .kingsRock, 199: .kingsRock, 208: .metalCoat, 464: .protector, 230: .dragonScale, 212: .metalCoat, 466: .electirizer,
        467: .magmarizer, 233: .upGrade, 474: .dubiousDisc, 350: .prismScale, 477: .reaperCloth, 367: .deepSeaTooth, 368: .deepSeaScale, 683: .sachet, 685: .whippedDream,
    ]
    /// Category D: the species the partner offered.
    static let partner: [Int: Int] = [589: 616, 617: 588]

    /// The target `mon` takes on arrival, nil when none. An Everstone blocks them all.
    static func target(for mon: MonState, partnerSpeciesID: Int?) -> Int? {
        guard mon.heldItem != .everstone else { return nil }
        return RegionalEvolutions.rules(for: mon).trades.first { to in
            if let item = heldItem[to] { return mon.heldItem == item }
            if let species = partner[to] { return partnerSpeciesID == species }
            return plain.contains(to)
        }
    }
}

extension CompanionStore {
    /// True when some box has a free cell (individuals and eggs share the 30 cells). Ask before a trade starts.
    func canReceiveTrade() -> Bool { state.boxes.contains(where: \.hasRoom) }

    func receiveTraded(_ slot: Data, partnerSpeciesID: Int?) async -> TradeReceiveResult {
        let received: PartySlot
        switch parseReceived(slot) {
        case .failure(let rejection): return .rejected(rejection)
        case .success(let value): received = value
        }
        var mon = received.mon
        var evolvedTo: Int?
        var isFinal = false
        if var arriving = mon {
            arriving.friendship = 0
            arriving.mega = nil   // the stone and the soup stay with the sender (D28)
            arriving.gmax = nil
            mon = arriving
            if let target = TradeEvolutionCondition.target(for: arriving, partnerSpeciesID: partnerSpeciesID) {
                // A candidate whose line is unavailable is refused before the save is touched (D51): it must not arrive un-evolved.
                guard let line = try? await provider.line(baseSpeciesID: arriving.baseID),
                      let next = line.tree.node(withID: arriving.currentID)?.children.first(where: { $0.speciesID == target })
                else { return .rejected(.lineUnavailable) }
                var evolved = evolvedByItem(arriving, to: next)
                if TradeEvolutionCondition.heldItem[target] != nil { evolved.heldItem = nil }   // consumed, not returned to the bag
                mon = evolved
                evolvedTo = target
                isFinal = next.children.isEmpty
                loadDetailsIfMissing(for: target)
            }
        }
        // The line fetch may have taken a while: check the ids and the room again before touching the save.
        if let rejection = placementRejection(id: received.id) { return .rejected(rejection) }
        guard let box = state.boxes.firstIndex(where: \.hasRoom) else { return .rejected(.boxFull) }
        mutateState {
            if let mon { $0.boxes[box].mons.append(mon) } else { $0.boxes[box].eggs.append(received) }
            if let mon, isFinal, (mon.profile?.level ?? 0) >= PokemonBalance.maxLevel {   // like useItem: a Lv.100 final counts as collected
                $0.collectedFinals.insert("\(mon.baseID):\(mon.currentID)")
            }
        }
        save()
        return .received(instanceID: received.id, evolvedTo: evolvedTo)
    }

    private func placementRejection(id: String) -> TradeRejection? {
        let owned = state.party.map(\.id) + state.boxes.flatMap { $0.mons.compactMap { $0.profile?.instanceID } + $0.eggs.map(\.id) }
        if owned.contains(id) { return .duplicateID }
        return canReceiveTrade() ? nil : .boxFull
    }

    /// Decodes and normalizes received data through the import sanitizer (a trust boundary, like a save import).
    private func parseReceived(_ data: Data) -> Result<PartySlot, TradeRejection> {
        guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              object["mon"] != nil || object["egg"] != nil,
              let decoded = try? JSONDecoder().decode(PartySlot.self, from: data) else { return .failure(.corrupt) }
        if let mon = decoded.mon {
            guard let instanceID = mon.profile?.instanceID, !instanceID.isEmpty, instanceID == decoded.id else { return .failure(.corrupt) }
            let species = [mon.baseID] + mon.pathIDs + mon.plannedPathIDs
            guard species.allSatisfy({ PokedexRegion.nationalRange.contains($0) }) else { return .failure(.unknownSpecies) }
        } else if let hatch = decoded.egg?.pendingHatchID, !PokedexRegion.nationalRange.contains(hatch) {
            return .failure(.unknownSpecies)
        }
        var scratch = CompanionState()
        scratch.party = [decoded]
        guard let clean = SaveTransfer.sanitized(scratch).party.first else { return .failure(.corrupt) }
        let slot = PartySlot(id: clean.mon?.profile?.instanceID ?? clean.id, mon: clean.mon, egg: clean.egg)
        return placementRejection(id: slot.id).map { .failure($0) } ?? .success(slot)
    }
}
