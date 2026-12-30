import Foundation

// Trade core (#94, D8 / D26 / D28 / D50, §5.4): apply an individual received from a trade partner. No transport here:
// the caller hands over the JSON of a `PartySlot` and the species the partner offered.

enum TradeRejection: String, Error, Equatable, Sendable, Codable { case duplicateID, boxFull, unknownSpecies, corrupt, lineUnavailable }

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
    /// Category D: the species the receiving side handed over in the same trade (the traded individual's partner).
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

/// A received individual after parsing and trade evolution, before it touches the save (session prepare step, D28).
struct PreparedTrade: Sendable {
    fileprivate let slot: PartySlot
    fileprivate let mon: MonState?
    fileprivate let evolvedTo: Int?
    fileprivate let isFinal: Bool
}

extension CompanionStore {
    /// True when some box has a free cell (individuals and eggs share the 30 cells). Ask before a trade starts.
    func canReceiveTrade() -> Bool { state.boxes.contains(where: \.hasRoom) }

    func receiveTraded(_ slot: Data, partnerSpeciesID: Int?) async -> TradeReceiveResult {
        switch await prepareReceive(slot, partnerSpeciesID: partnerSpeciesID) {
        case .failure(let rejection): return .rejected(rejection)
        case .success(let prepared): return placeReceived(prepared)
        }
    }

    /// Everything that can refuse, with no save write. `giving` = the boxed id this side hands over in the same trade:
    /// its cell counts as free and it is not a duplicate of the incoming one.
    /// `myDeviceID` = this Mac's trade device ID: an original trainer with that ID is me, so the record is cleared (#100).
    func prepareReceive(_ slot: Data, partnerSpeciesID: Int?, giving: String? = nil, myDeviceID: String? = nil) async -> Result<PreparedTrade, TradeRejection> {
        let received: PartySlot
        switch parseReceived(slot, giving: giving) {
        case .failure(let rejection): return .failure(rejection)
        case .success(let value): received = value
        }
        var mon = received.mon
        var evolvedTo: Int?
        var isFinal = false
        if var arriving = mon {
            arriving.friendship = 0
            arriving.mega = nil   // arrives switched off; the held stone and the fed state come along (D66)
            arriving.gmax = nil
            if let ot = arriving.originalTrainer {
                guard (1...128).contains(ot.id.utf8.count) else { return .failure(.corrupt) }
                arriving.originalTrainer = ot.id == myDeviceID ? nil : OriginalTrainer(id: ot.id, name: TrainerName.normalized(ot.name, fallback: ""))
            }
            mon = arriving
            if let target = TradeEvolutionCondition.target(for: arriving, partnerSpeciesID: partnerSpeciesID) {
                // A candidate whose line is unavailable is refused before the save is touched (D51): it must not arrive un-evolved.
                guard let line = try? await provider.line(baseSpeciesID: arriving.baseID),
                      let next = line.tree.node(withID: arriving.currentID)?.children.first(where: { $0.speciesID == target })
                else { return .failure(.lineUnavailable) }
                var evolved = evolvedByItem(arriving, to: next)
                if TradeEvolutionCondition.heldItem[target] != nil { evolved.heldItem = nil }   // consumed, not returned to the bag
                mon = evolved
                evolvedTo = target
                isFinal = next.children.isEmpty
                loadDetailsIfMissing(for: target)
            }
        }
        return .success(PreparedTrade(slot: received, mon: mon, evolvedTo: evolvedTo, isFinal: isFinal))
    }

    /// One save write: take out `giving` (when swapping), put the received one in, clear the trade journal.
    func placeReceived(_ prepared: PreparedTrade, giving: String? = nil) -> TradeReceiveResult {
        let received = prepared.slot, mon = prepared.mon
        // The line fetch may have taken a while: check the ids and the room again before touching the save.
        if let rejection = placementRejection(id: received.id, giving: giving) { return .rejected(rejection) }
        mutateState {
            if let giving {
                for b in $0.boxes.indices {
                    $0.boxes[b].mons.removeAll { $0.profile?.instanceID == giving }
                    $0.boxes[b].eggs.removeAll { $0.id == giving }
                }
                if let journal = $0.pendingTrade, journal.givenID == giving {   // an unrelated journal stays
                    $0.appliedTradeIDs = Array(($0.appliedTradeIDs + [journal.tradeID]).suffix(PendingTrade.appliedCapacity))
                    $0.pendingTrade = nil
                }
            }
            guard let box = $0.boxes.firstIndex(where: \.hasRoom) else { return }   // placementRejection ruled this out
            if let mon { $0.boxes[box].mons.append(mon) } else { $0.boxes[box].eggs.append(received) }
            if let mon, prepared.isFinal, (mon.profile?.level ?? 0) >= PokemonBalance.maxLevel {   // like useItem: a Lv.100 final counts as collected
                $0.collectedFinals.insert("\(mon.baseID):\(mon.currentID)")
            }
        }
        save()
        return .received(instanceID: received.id, evolvedTo: prepared.evolvedTo)
    }

    private func placementRejection(id: String, giving: String?) -> TradeRejection? {
        let owned = state.party.map(\.id) + state.boxes.flatMap { $0.mons.compactMap { $0.profile?.instanceID } + $0.eggs.map(\.id) }
        if owned.contains(where: { $0 == id && $0 != giving }) { return .duplicateID }
        let freesACell = giving.map { g in state.boxes.contains { $0.mons.contains { $0.profile?.instanceID == g } || $0.eggs.contains { $0.id == g } } } ?? false
        return canReceiveTrade() || freesACell ? nil : .boxFull
    }

    /// Decodes and normalizes received data through the import sanitizer (a trust boundary, like a save import).
    private func parseReceived(_ data: Data, giving: String?) -> Result<PartySlot, TradeRejection> {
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
        return placementRejection(id: slot.id, giving: giving).map { .failure($0) } ?? .success(slot)
    }
}
