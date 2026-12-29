import Foundation

/// One card or row of the Home party menu. Pure data: the view only draws it.
struct HomePartyRow: Equatable {
    enum Kind: Equatable { case mon, egg, empty }
    /// nil = an empty row (never selectable).
    let slotID: String?
    let kind: Kind
    /// A mon's own saved name, the egg label for an egg, "" for an empty row.
    let name: String
    /// What the Pokédex detail shows (`profile.level`, 5 before a profile exists); nil for an egg or an empty row.
    let level: Int?
    /// Mon: growth bar. Egg: hatch bar. Empty: 0.
    let progress: Double
    /// `PokemonDetails.types` as loaded; [] while not loaded and for eggs / empty rows.
    let types: [String]
    /// First type `PokemonType` knows; nil = neutral stripe.
    let stripeType: PokemonType?
    let isShiny: Bool
    /// What the sprite draws (nil for an egg or an empty row).
    let speciesID: Int?
    let form: PokemonForm?
    /// The valid `MonState.megaEntry` value; nil = its usual look. `speciesID` stays the base species (#86).
    var mega: String? = nil
    /// The valid `MonState.gmaxEntry` value; nil = its usual look (#88).
    var gmax: String? = nil
    var pokerusMark: PokerusMark? = nil
    var heldItem: ShopEntry? = nil
}

/// Frames of the lead card and the five side rows (empty rows included, in order), in the menu's own top-left space.
struct HomePartyLayout: Equatable {
    var lead: CGRect
    var rows: [CGRect]
}

/// The Home's party menu: the representative's lead card and a fixed five-row list of everyone else.
@MainActor
enum HomePartyMenu {
    static let listSize = CompanionState.maxPartySize - 1

    /// The lead card's small caption: the nature name only; "" without one.
    static func leadCaption(store: CompanionStore) -> String {
        store.currentNature?.name(store.language) ?? ""
    }

    /// The lead's "Original Trainer <name>" line (#105); nil for an egg or no lead. `myName` = my own trainer name for my own individuals.
    static func originalTrainerLine(store: CompanionStore, myName: @autoclosure () -> String) -> String? {
        guard let mon = store.state.party.first(where: { $0.id == store.state.representativeID })?.mon else { return nil }
        return OriginalTrainerText.line(for: mon.originalTrainer, myName: mon.originalTrainer == nil ? myName() : "", l: store.l)
    }

    /// `originalTrainerLine` split into label and name; nil for an egg or no lead.
    static func originalTrainerParts(store: CompanionStore, myName: @autoclosure () -> String) -> (label: String, name: String)? {
        guard let mon = store.state.party.first(where: { $0.id == store.state.representativeID })?.mon else { return nil }
        return OriginalTrainerText.parts(for: mon.originalTrainer, myName: mon.originalTrainer == nil ? myName() : "", l: store.l)
    }

    static func lead(store: CompanionStore) -> HomePartyRow {
        row(store.state.party.first { $0.id == store.state.representativeID }, store: store, isLead: true)
    }

    /// Non-representatives in party order, padded with empty rows to `listSize`.
    static func rows(store: CompanionStore) -> [HomePartyRow] {
        let others = Array(store.state.party.filter { $0.id != store.state.representativeID }.prefix(listSize))
        return (0..<listSize).map { row($0 < others.count ? others[$0] : nil, store: store, isLead: false) }
    }

    private static func row(_ slot: PartySlot?, store: CompanionStore, isLead: Bool) -> HomePartyRow {
        guard let slot else {
            return HomePartyRow(slotID: nil, kind: .empty, name: "", level: nil, progress: 0, types: [],
                                stripeType: nil, isShiny: false, speciesID: nil, form: nil)
        }
        guard let mon = slot.mon else {
            let hatch = Double(slot.egg?.usage ?? 0) / Double(store.eggHatchThreshold)
            return HomePartyRow(slotID: slot.id, kind: .egg, name: store.l.partyEgg, level: nil,
                                progress: min(1, max(0, hatch)), types: [], stripeType: nil, isShiny: false,
                                speciesID: nil, form: nil)
        }
        let megaEntry = mon.megaEntry
        let gmaxEntry = mon.gmaxEntry
        let types = megaEntry.map { store.megaDetails($0)?.types ?? [] }
            ?? gmaxEntry.map { store.gigantamaxDetails($0)?.types ?? [] }
            ?? store.pokemonDetails(speciesID: mon.currentID, form: mon.form)?.types ?? []
        // The lead's line may not be loaded yet (`displayName` then reads "Token Egg"): fall back to the saved name.
        let name = isLead && store.currentLine != nil ? store.displayName
                                                       : PartyStrip.displayName(for: slot, language: store.language)
        return HomePartyRow(slotID: slot.id, kind: .mon, name: name, level: mon.profile?.level ?? 5,
                            progress: store.growthProgress(of: mon), types: types,
                            stripeType: types.lazy.compactMap(PokemonType.init(apiName:)).first,
                            isShiny: mon.displaysShiny, speciesID: mon.currentID,
                            form: PokemonForm.resolved(speciesID: mon.currentID, form: mon.form), mega: megaEntry?.value,
                            gmax: gmaxEntry?.value, pokerusMark: PokerusMark.of(mon.pokerus), heldItem: mon.heldEntry)
    }
}
